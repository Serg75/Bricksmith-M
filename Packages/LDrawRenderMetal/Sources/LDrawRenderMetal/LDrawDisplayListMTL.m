//==============================================================================
//
//  File:       LDrawDisplayListMTL.m
//  Package:    LDrawRenderMetal
//
//  Created by bsupnik on 11/12/12.
//  Copyright 2012 __MyCompanyName__. All rights reserved.
//
//==============================================================================

@import MetalKit;
@import simd;

#include <LDrawRenderMetal/MetalCommonDefinitions.h>

#import <LDrawRenderCore/LDrawDisplayList.h>
#import <LDrawRenderCore/LDrawDisplayListBuilder.h>
#import <LDrawCore/LDrawCoreRenderer.h>
#import <LDrawRenderCore/LDrawPoolAllocator.h>
#import <LDrawRenderCore/LDrawShaderRenderer.h>
#import <LDrawRenderCore/LDrawRowMesh.h>
#import <LDrawRenderCore/MeshSmooth.h>
#import <LDrawRenderMetal/MetalGPU.h>
#import "LDrawDisplayListMTL.h"
#import "MetalUtilities.h"
#import <LDrawCore/MatrixMath.h>

// The shaders' material values must match the ones a color's alpha carries.
_Static_assert(MaterialPlain			== LDrawRenderMaterialPlain,			"material values differ");
_Static_assert(MaterialChrome			== LDrawRenderMaterialChrome,			"material values differ");
_Static_assert(MaterialPearlescent		== LDrawRenderMaterialPearlescent,		"material values differ");
_Static_assert(MaterialSatinMetallic	== LDrawRenderMaterialSatinMetallic,	"material values differ");
_Static_assert(MaterialMatteMetallic	== LDrawRenderMaterialMatteMetallic,	"material values differ");
_Static_assert(MaterialMetal			== LDrawRenderMaterialMetal,			"material values differ");

// This turns on normal smoothing.
#define WANT_SMOOTH 1

// This times smoothing of parts.
#define TIME_SMOOTHING 0

// Number of samples for multisample anti-aliasing (MSAA)
const int MSAASampleCount = 4;

const MTLPixelFormat DepthStencilPixelFormat = MTLPixelFormatDepth32Float_Stencil8;


/*

	INSTANCING IMPLEMENTATION NOTES

	Instancing is just fancy talk for drawing one thing many times in some efficient way.  Instancing is a good fit for
	BrickSmith because we draw the same bricks over and over and over again.

	When we instance, we identify the 'per instance' data - that is, data that is different for every instance.  In the
	case of BrickSmith, the current/complement color and transform are per instance data; the mesh and non-meta colors
	of the mesh are invariant.

	(As an example, when drawing the plate with red wheels, the red color of the wheels and the shape of the part are
	invariant; the current color used for the plate and the location of the whole part are per-instance data.)

	"Immediate" instancing means changing per-instance data on the fly for every instance draw.

	"Hardware" instancing implies using instancing API. In this case, we put our instance attributes into their own
	buffer (of consecutive interleaved "instances"), give Metal the base pointer and tell it to draw N copies of our
	mesh, using the instanced data from the buffer.

	When hardware instancing works right, it can lead to much higher throughput than immediate mode, which are faster in
	turn than uniforms. In practice, this is hugely dependent on what driver we're running on.

	DEFERRING DRAWING FOR INSTANCING

	When a DL can be drawn via hardware instancing, it is not drawn - it is saved on the session; when the session is
	destroyed we draw out every DL we have deferred, in order (e.g. all instances of one DL).

	During that deferred draw-out we either build a hardware instance list or simply draw.

	DEFERRED DRAWING FOR TRANSPARENCY

	When a DL has translucency, we always save it to the transparent list.

	Then when the session is destroyed, every fragment of these DLs goes into a per-pixel list, and a pass over the
	whole surface blends each pixel's list in depth order. Without the lists, the DLs are sorted by their local origin
	and drawn back to front.

*/

#define WANT_STATS 0

#define INST_CUTOFF 0					// Minimum instances to use hardware case, which has higher overhead to set up.
#define INST_MAX_COUNT (1024 * 512)		// Maximum instances to write per draw before going to immediate mode - avoids
										// unbounded VRAM use.

// Previously, using several buffers (one per view) helped avoid rendering artifacts when rapidly selecting
// or deselecting parts on slow computers — this was before the shader address space was fixed.
// With the shader fix in place, this buffer rotation is likely no longer necessary.
#define INST_RING_BUFFER_COUNT 3		// Number of buffers to rotate (aligned with MaxBuffersInFlight)

#define INST_BUFFER_SIZE (1024 * 1024)	// 1MB initial size for instance buffers

struct TexturePlaneData _noTexPlaneData = {.plane_s = {0}, .plane_t = {0}};

id<MTLTexture>	_clearTexture;


static id<MTLBuffer>	inst_vbo_ring[INST_RING_BUFFER_COUNT]		= { nil };		// GPU buffers (private)
static id<MTLBuffer>	inst_vbo_ring_st[INST_RING_BUFFER_COUNT]	= { nil };		// Staging buffers (shared)
static NSUInteger		inst_vbo_sizes[INST_RING_BUFFER_COUNT]		= { 0 };
static int				inst_ring_last								= 0;
static id<MTLCommandQueue>	_blitCommandQueue						= nil;			// Command queue for blit operations

//========== DISPLAY LIST DATA STRUCTURES ========================================

// Per-texture mesh info. Texture spec plus the offset/count into a single buffer for the lines and tris to draw.
// This is used in a finished DL.
struct LDrawDLPerTex {
	struct LDrawTextureSpec	spec;
	uint32_t				line_off;
	uint32_t				line_count;
	uint32_t				cond_line_off;
	uint32_t				cond_line_count;
	uint32_t				cond_quad_off;		// Conditional lines with their control points, in condIndexBuffer.
	uint32_t				cond_quad_count;
	uint32_t				tri_off;
	uint32_t				tri_count;
};

// DL draw instance: this stores one request to draw an un-textured DL for instancing.
// current color/complement color, transform, and a next ptr to build a linked list.
struct LDrawDLInstance {
	struct LDrawDLInstance *next;
	float					color[4];
	float					comp[4];
	float					transform[16];
	float					mark[4];
	BOOL					is_wireframe;
};

// A single DL. A few notes on book-keeping:
// DLs that are drawn deferred+instanced in a session sit in a linked list attached to the session - that's what
// next_dl is for.
// Such DLs also have an instance linked list (instance head/tail/count) for each place they should be drawn.
// All of those get cleared out when DL is not being used in a session.
struct LDrawDL {
	struct LDrawDL *		next_dl;			// Session "linked list of active dLs."
	struct LDrawDLInstance *instance_head;		// Linked list of instances to draw.
	struct LDrawDLInstance *instance_tail;
	int						instance_count;
	int						deferred_count;		// Links in the session's transparent and ghost lists that draw it.
	int						flags;				// See flags defs above.
	id<MTLBuffer> 			vertexBuffer;		// Single buffer containing all geometry in the DL.
#if WANT_SMOOTH
	id<MTLBuffer> 			indexBuffer;		// Single buffer containing all mesh indices.
	id<MTLBuffer>			condIndexBuffer;	// Conditional lines with their two control points, or nil.
	id<MTLBuffer>			rowBuffers[3];		// The same three buffers for the CPU to read, kept only for a piece
												// that can be part of a row. Otherwise nil.
#endif
	float					bounds[6];			// Least and greatest x, y and z of its vertices; unknown when the
												// least x is above the greatest.
	struct LDrawDL *		solid;				// When only some faces have a transparent color of their own, all but
	struct LDrawDL *		clear;				// those faces, and those faces, in the same buffers. Otherwise NULL.
	int						tex_count;			// Number of per-textures; untex case is always first if present.
	#if WANT_STATS
	int						vrt_count;
#if WANT_SMOOTH
	int						idx_count;
#endif
	#endif
	struct LDrawDLPerTex	texes[0];			// Variable size array of textures - DL is allocated larger as needed.

};

//==========  SESSION DATA STRUCTURES ========================================

// We write all instancing info into a single huge buffer. This avoids the need
// to constantly map/unmap our buffers. As we draw we use a variable sized array
// of "Segments" to track the instancing lists of each brick within the single
// huge instancing data buffer. (The name is taken from "segment buffering" in
// GPU Gems 2.)
struct LDrawDLSegment {
	id<MTLBuffer> 			vertexBuffer;		// Vertex buffer of the brick we are going to draw - contains the actual
												// brick mesh.
#if WANT_SMOOTH
	id<MTLBuffer> 			indexBuffer;
	// Not retained: the DL keeps it, and the session's pool would never release it.
	__unsafe_unretained id<MTLBuffer> condIndexBuffer;
#endif
	struct LDrawDLPerTex *	dl;					// Ptr to the per-tex info for that brick - only untexed bricks get
												// instanced, so we only have one "per tex", by definition.
	float *					inst_base;			// Buffer-relative ptr to the instance data base in the instance buffer.
	int						inst_count;			// Number of instances starting at that offset.
	BOOL					is_wireframe;		// Flag whether this segment should be drawn in wireframe mode
};


// The sorted instance link is a 'full' instance (DL, color/comp, transform and texture) used for drawing DLs that are
// going to be Z sorted. Unlike the faster harder instancing, we keep tex state around because we might draw ANY DL
// (even a multitextured one) to get the Z sort right.
struct LDrawDLSortedInstanceLink {
	union {
		struct LDrawDLSortedInstanceLink *	next;			// DURING draw, we keep a linked list of these guys off of
															// the session as we go.
		float								eval;			// At the end of draw, when we need to sort, we copy to a
															// fixed size array and sort.
	};														// Maybe someday we could merge-sort the linked list, but
															// use qsort for now to get shipped.
	struct	LDrawDL *						dl;
	struct LDrawTextureSpec					spec;
	float									color[4];
	float									comp[4];
	float									transform[16];
	float									ghost_alpha;		// Alpha scale for a ghost; 1 for a transparent part.
	float									mark[4];			// RGB and style; zero for no mark.
};


// A DL drawn under a highlight, and where.
struct LDrawDLHighlightItem {
	struct LDrawDL *				dl;
	float							transform[16];
	int								highlight;			// an LDrawRenderHighlight, not none
	int								alert;				// 1 for a band in the alert color
};

// The session's list of them, as it draws.
struct LDrawDLHighlightLink {
	struct LDrawDLHighlightLink *	next;
	struct LDrawDLHighlightItem		item;
};

// The highlighted DLs a session hands over. Each one counts as a deferred use
// of its DL until the list is destroyed.
struct LDrawDLHighlightList {
	int								count;
	struct LDrawDLHighlightItem		items[];
};


// One drawing session.
struct LDrawDLSession {
	#if WANT_STATS
	struct {
		int								num_btch_imm;		// Immediate drawing batches and verts
		int								num_vert_imm;
		int								num_btch_srt;		// Sorted drawin batches and verts.
		int								num_vert_srt;
		int								num_btch_att;		// Attribute instancing: batches, verts, instances
		int								num_vert_att;
		int								num_inst_att;
		int								num_work_att;
		int								num_btch_ins;		// Hardare instancing: batches, verts, instances
		int								num_vert_ins;
		int								num_inst_ins;
		int								num_work_ins;
	} stats;
	#endif
	struct LDrawPool *					alloc;					// Pool allocator for the session to rapidly save linked
																// lists of 'stuff'.
	struct LDrawDL *					dl_head;				// Linked list of all DLs that will be instance-drawn,
																// with count.
	int									dl_count;
	int									total_instance_count;	// Used in calculation the size of instance buffer

	struct LDrawDLSortedInstanceLink *	sorted_head;			// Linked list + count for DLs being drawn later to Z
																// sort.
	int									sort_count;

	struct LDrawDLSortedInstanceLink *	faded_head;				// Ghosts in a transparent color, with count: drawn
	int									faded_count;			// with the transparent parts, after the other ghosts.

	struct LDrawDLSortedInstanceLink *	ghost_head;				// Linked list of ghosted DLs, drawn last with a depth
																// prepass so their interiors do not show through.

	float								model_view[16];			// Model-view matrix, used to Z sort translucent
																// objects.
	unsigned int						inst_ring;				// If using more than one instancing buffer, this tells
																// which one we use.

	float								view_projection[16];	// Takes where a part is to clip coordinates.
	vector_float2						view_reach;				// How far the view goes each way; 0 leaves nothing out.

	struct LDrawDLWideLines				wide_lines;				// Edge and conditional lines as quads, when asked for.

	struct LDrawDLHighlightLink *		highlight_head;			// What was drawn under a highlight, and where
	struct LDrawDLHighlightList **		highlight_list;			// to hand it over; NULL keeps nothing.

	// Gets lists ready for the transparent parts, when the GPU can keep them.
	__unsafe_unretained LDrawDLPrepareTransparentLists	prepare_lists;
	BOOL								transparent_bias;		// Transparent faces get more depth bias.

	// Without lists, a transparent part's faces go in two passes by which way
	// they face, through the first pipeline; the second is put back after.
	__unsafe_unretained id<MTLRenderPipelineState>	facing_pipeline;
	__unsafe_unretained id<MTLRenderPipelineState>	face_pipeline;

	// The opaque parts are drawn through this one when it is set, and the face
	// pipeline put back after them.
	__unsafe_unretained id<MTLRenderPipelineState>	opaque_pipeline;

	// The ghosts' depth prepass without the lists, drawing only depth and
	// stencil.
	__unsafe_unretained id<MTLRenderPipelineState>	ghost_depth_pipeline;
	__unsafe_unretained id<MTLRenderPipelineState>	ghost_depth_wide_line_pipeline;

	id<MTLTexture>						current_bound_texture;
};



// MARK: - Internal functions -

//========== setInstanceTransform ================================================
//
// Purpose:	Puts a column-major transform into an instance's rows.
//
//================================================================================
static void setInstanceTransform(struct InstanceInput * inst, const float t[16])
{
	inst->transform_x = simd_make_float4(t[0], t[4], t[8],  t[12]);
	inst->transform_y = simd_make_float4(t[1], t[5], t[9],  t[13]);
	inst->transform_z = simd_make_float4(t[2], t[6], t[10], t[14]);
	inst->transform_w = simd_make_float4(t[3], t[7], t[11], t[15]);

} // end setInstanceTransform


//========== getInstanceBuffer ===================================================
//
// Purpose:	Get or create an instance buffer of appropriate size for hardware
//			instancing.
//
// Notes:	We create a new buffer with double the required size or minimum size.
//			This helps reduce reallocations and improves performance by reusing
//			buffers when possible.
//
//			PERFORMANCE OPTIMIZATION: Uses private storage for GPU buffers with
//			staging buffers for CPU writes to eliminate CPU-GPU synchronization overhead.
//
//================================================================================
static id<MTLBuffer> getInstanceBuffer(NSUInteger requiredSize, int ringIndex)
{
	// If we don't have a buffer or it's too small, create a new one
	if (inst_vbo_ring[ringIndex] == nil || inst_vbo_sizes[ringIndex] < requiredSize)
	{
		NSUInteger newSize = MAX(INST_BUFFER_SIZE, requiredSize * 2);
		id<MTLDevice> device = MetalGPU.device;

		// Create staging buffer (shared) for CPU writes
		id<MTLBuffer> stagingBuffer = [device newBufferWithLength:newSize
														  options:MTLResourceStorageModeShared];
		stagingBuffer.label = [NSString stringWithFormat:@"Staging instance buffer %d", ringIndex];

		// Create GPU buffer (private) for optimal GPU access
		id<MTLBuffer> gpuBuffer = [device newBufferWithLength:newSize
													  options:MTLResourceStorageModePrivate];
		gpuBuffer.label = [NSString stringWithFormat:@"Instance buffer %d", ringIndex];

		// Store both buffers and size
		inst_vbo_ring_st[ringIndex] = stagingBuffer;
		inst_vbo_ring[ringIndex] = gpuBuffer;
		inst_vbo_sizes[ringIndex] = newSize;
	}
	return inst_vbo_ring_st[ringIndex];  // Return staging buffer for writing

} // end getInstanceBuffer


//========== setup_tex_spec ======================================================
//
// Purpose:	Set up the Metal with texturing info.
//
// Notes:	DL implementation uses object-plane coordinate generation; when a
//			sub-DL inherits a projection, that projection is transformed with the
//			sub-DL to keep things in sync.
//
//			The attr_texture_mix attribute controls whether the texture is visible
//			or not - a temporary hack until we can get a clear texture.
//
//================================================================================
static void setup_tex_spec(struct LDrawTextureSpec * spec,
						   struct LDrawDLSession * session,
						   id<MTLRenderCommandEncoder> encoder)
{
	if (spec && spec->tex_obj)
	{
		struct TexturePlaneData texPlaneData;
		texPlaneData.plane_s = simd_make_float4(spec->plane_s[0], spec->plane_s[1], spec->plane_s[2], spec->plane_s[3]);
		texPlaneData.plane_t = simd_make_float4(spec->plane_t[0], spec->plane_t[1], spec->plane_t[2], spec->plane_t[3]);

		[encoder setVertexBytes:&texPlaneData length:64 atIndex:BufferIndexTexturePlane];

		id<MTLTexture> tex = (__bridge id<MTLTexture>)spec->tex_obj;
		if (session->current_bound_texture != tex)
		{
			[encoder setFragmentTexture:tex atIndex:0];
			session->current_bound_texture = tex;
		}
	}
	else
	{
		if (_clearTexture == nil)
		{
			MTLTextureDescriptor *textureDescriptor = [[MTLTextureDescriptor alloc] init];
			textureDescriptor.pixelFormat = MTLPixelFormatRGBA8Unorm;
			textureDescriptor.width = 1;
			textureDescriptor.height = 1;
			textureDescriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;

			_clearTexture = [MetalGPU.device newTextureWithDescriptor:textureDescriptor];

			uint8_t zeroData[4] = {0, 0, 0, 0};  // RGBA (0, 0, 0, 0)
			MTLRegion region = MTLRegionMake2D(0, 0, 1, 1);
			[_clearTexture replaceRegion:region mipmapLevel:0 withBytes:zeroData bytesPerRow:4];
		}

		[encoder setVertexBytes:&_noTexPlaneData length:64 atIndex:BufferIndexTexturePlane];

		if (session->current_bound_texture != _clearTexture)
		{
			[encoder setFragmentTexture:_clearTexture atIndex:0];
			session->current_bound_texture = _clearTexture;
		}
	}

} // end setup_tex_spec


//========== compare_sorted_link =================================================
//
// Purpose:	Functor to compare two sorted instances by their "eval" value, which
//			is eye space Z right now. API fits C qsort.
//
// Notes:	Compared, not subtracted: the difference would be cut to an int,
//			and parts less than 1 apart would not sort.
//
//================================================================================
static int compare_sorted_link(const void * lhs, const void * rhs)
{
	const struct LDrawDLSortedInstanceLink * a = (const struct LDrawDLSortedInstanceLink *) lhs;
	const struct LDrawDLSortedInstanceLink * b = (const struct LDrawDLSortedInstanceLink *) rhs;

	return (a->eval < b->eval) ? -1 : ((a->eval > b->eval) ? 1 : 0);

} // end compare_sorted_link


//========== newDepthState =======================================================
//
// Purpose:	A depth state that compares with this function and writes depth or
//			not. The states below each keep one.
//
//================================================================================
static id<MTLDepthStencilState> newDepthState(MTLCompareFunction compare, BOOL writes)
{
	MTLDepthStencilDescriptor *descriptor = [[MTLDepthStencilDescriptor alloc] init];

	descriptor.depthCompareFunction = compare;
	descriptor.depthWriteEnabled = writes;

	return [MetalGPU.device newDepthStencilStateWithDescriptor:descriptor];

} // end newDepthState


//========== defaultDepthState ===================================================
//
// Purpose:	The renderer's normal depth behavior, rebuilt here for the ghost
//			depth prepass and for restoring the encoder afterwards.
//
//================================================================================
static id<MTLDepthStencilState> defaultDepthState(void)
{
	static id<MTLDepthStencilState> state = nil;
	if (state == nil)
		state = newDepthState(MTLCompareFunctionLess, YES);
	return state;

} // end defaultDepthState


//========== transparentDepthState ===============================================
//
// Purpose:	Depth state for transparent parts: what is opaque hides them, but
//			they hide nothing, not even their own faces.
//
//================================================================================
static id<MTLDepthStencilState> transparentDepthState(void)
{
	static id<MTLDepthStencilState> state = nil;
	if (state == nil)
		state = newDepthState(MTLCompareFunctionLess, NO);
	return state;

} // end transparentDepthState


//========== transparentResolveDepthState ========================================
//
// Purpose:	Depth state for blending the transparent lists, which covers the
//			whole surface.
//
//================================================================================
static id<MTLDepthStencilState> transparentResolveDepthState(void)
{
	static id<MTLDepthStencilState> state = nil;
	if (state == nil)
		state = newDepthState(MTLCompareFunctionAlways, NO);
	return state;

} // end transparentResolveDepthState


//========== ghostBlendDepthState ================================================
//
// Purpose:	Depth state for the ghost blend pass: only fragments at exactly the
//			depth the prepass wrote survive, so each ghost blends once.
//
//================================================================================
static id<MTLDepthStencilState> ghostBlendDepthState(void)
{
	static id<MTLDepthStencilState> state = nil;
	if (state == nil)
		state = newDepthState(MTLCompareFunctionEqual, NO);
	return state;

} // end ghostBlendDepthState


// The stencil while ghosts and transparent parts blend one at a time. The top
// bit marks a ghost in front of what is opaque. The other bits count the
// transparent fragments an opaque part hides.
static const uint32_t GHOST_STENCIL_MARK		= 0x80;
static const uint32_t HIDDEN_STENCIL_COUNT_BITS	= 0x7F;

//========== newStencilDepthState ================================================
//
// Purpose:	A depth state that compares and writes depth as newDepthState's
//			does, with this stencil test for faces turned either way.
//
//================================================================================
static id<MTLDepthStencilState> newStencilDepthState(MTLCompareFunction		compare,
													 BOOL					writes,
													 MTLStencilDescriptor *	stencil)
{
	MTLDepthStencilDescriptor *descriptor = [[MTLDepthStencilDescriptor alloc] init];

	descriptor.depthCompareFunction	= compare;
	descriptor.depthWriteEnabled	= writes;
	descriptor.frontFaceStencil		= stencil;
	descriptor.backFaceStencil		= stencil;

	return [MetalGPU.device newDepthStencilStateWithDescriptor:descriptor];

} // end newStencilDepthState


//========== hiddenTransparentCountDepthState ====================================
//
// Purpose:	Depth state that counts in the stencil the transparent fragments
//			an opaque part hides. Used with HIDDEN_STENCIL_COUNT_BITS as the
//			reference value, so a full count fails the test and stays full.
//
//================================================================================
static id<MTLDepthStencilState> hiddenTransparentCountDepthState(void)
{
	static id<MTLDepthStencilState> state = nil;
	if (state == nil)
	{
		MTLStencilDescriptor *stencil = [[MTLStencilDescriptor alloc] init];

		stencil.stencilCompareFunction	= MTLCompareFunctionNotEqual;
		stencil.depthFailureOperation	= MTLStencilOperationIncrementClamp;
		stencil.readMask				= HIDDEN_STENCIL_COUNT_BITS;
		stencil.writeMask				= HIDDEN_STENCIL_COUNT_BITS;

		state = newStencilDepthState(MTLCompareFunctionLess, NO, stencil);
	}
	return state;

} // end hiddenTransparentCountDepthState


//========== ghostMarkingPrepassDepthState =======================================
//
// Purpose:	Depth state for the ghost prepass when transparent parts blend one
//			at a time: it also marks the stencil where a ghost is in front.
//			Used with GHOST_STENCIL_MARK as the reference value.
//
//================================================================================
static id<MTLDepthStencilState> ghostMarkingPrepassDepthState(void)
{
	static id<MTLDepthStencilState> state = nil;
	if (state == nil)
	{
		MTLStencilDescriptor *stencil = [[MTLStencilDescriptor alloc] init];

		stencil.depthStencilPassOperation	= MTLStencilOperationReplace;
		stencil.writeMask					= GHOST_STENCIL_MARK;

		state = newStencilDepthState(MTLCompareFunctionLess, YES, stencil);
	}
	return state;

} // end ghostMarkingPrepassDepthState


//========== transparentBehindGhostDepthState ====================================
//
// Purpose:	Depth state for the transparent faces behind a ghost. Where the
//			stencil marks a ghost in front, it skips one fragment for each
//			hidden one counted, then blends those at the ghost's depth or
//			behind. Used with GHOST_STENCIL_MARK as the reference value.
//
//================================================================================
static id<MTLDepthStencilState> transparentBehindGhostDepthState(void)
{
	static id<MTLDepthStencilState> state = nil;
	if (state == nil)
	{
		MTLStencilDescriptor *stencil = [[MTLStencilDescriptor alloc] init];

		stencil.stencilCompareFunction		= MTLCompareFunctionEqual;
		stencil.stencilFailureOperation		= MTLStencilOperationDecrementClamp;
		stencil.writeMask					= HIDDEN_STENCIL_COUNT_BITS;

		state = newStencilDepthState(MTLCompareFunctionGreaterEqual, NO, stencil);
	}
	return state;

} // end transparentBehindGhostDepthState


// The part of the faces' depth bias that does not depend on their slope, in
// the depth buffer's smallest steps. It keeps a line on a face turned straight
// to the eye in front of that face.
static const float FACE_DEPTH_BIAS = 2.0f;

// How much further back transparent faces go than opaque ones, in the depth
// buffer's smallest steps. One that lies on an opaque face, such as the inside
// of a plate on the studs below it, is then hidden by it everywhere rather
// than in a speckle. None of it scales with slope: a face seen almost edge on
// would go behind what is close behind it. Metal biases only triangles, so
// thin lines drawn with it keep their depth.
static const float TRANSPARENT_FACE_DEPTH_BIAS = 16.0f;

// The largest of the depth buffer's smallest steps, between depths of 0.5 and
// 1, as a depth.
static const float DEPTH_LARGEST_STEP = 1.0f / 16777216.0f;

//========== setFaceDepthBias ====================================================
//
// Purpose:	With wide lines, pushes the faces back by the depth they cover
//			across half a line, so the lines on their edges stay whole. A face
//			turned toward the eye moves least, so it still hides the lines
//			behind it. Transparent faces go a little further.
//
// Notes:	No more than half a line: two faces that meet at different slopes
//			can swap places within that distance, and there the line covers
//			them. A face seen almost edge on is pushed back only as far as the
//			clamp lets it, so it cannot slip behind what it touches.
//
//			The clamp is a depth, and a steep face reaches it by its slope
//			alone. So it goes up with the transparent faces' extra bias, or
//			they would get no more than opaque faces there.
//
//================================================================================
static void setFaceDepthBias(id<MTLRenderCommandEncoder> renderEncoder, struct LDrawDLSession * session)
{
	float	bias	= 0.0f;
	float	slope	= 0.0f;
	float	clamp	= 0.0f;

	if (session->wide_lines.line_pipeline)
	{
		bias	= FACE_DEPTH_BIAS;
		slope	= session->wide_lines.width * 0.5f;
		clamp	= session->wide_lines.face_bias_clamp;
	}

	if (session->transparent_bias)
	{
		bias += TRANSPARENT_FACE_DEPTH_BIAS;

		// A clamp of 0 is no limit.
		if (clamp > 0.0f)
			clamp += TRANSPARENT_FACE_DEPTH_BIAS * DEPTH_LARGEST_STEP;
	}

	[renderEncoder setDepthBias:bias slopeScale:slope clamp:clamp];

} // end setFaceDepthBias


//========== setThinLines ========================================================
//
// Purpose:	While transparent parts draw, tells the lists whether thin lines
//			come next. Their vertices do not tell them from faces.
//
//================================================================================
static void setThinLines(id<MTLRenderCommandEncoder>	renderEncoder,
						 struct LDrawDLSession *		session,
						 uint32_t						thinLines)
{
	if (session->transparent_bias)
		[renderEncoder setFragmentBytes:&thinLines length:sizeof(thinLines) atIndex:BufferIndexTransparentThinLines];

} // end setThinLines


#if WANT_SMOOTH

//========== beginWideLines ======================================================
//
// Purpose:	Switches the encoder from faces to wide lines, which are drawn at
//			their own depth.
//
//================================================================================
static void beginWideLines(id<MTLRenderCommandEncoder> renderEncoder, struct LDrawDLSession * session)
{
	[renderEncoder setRenderPipelineState:session->wide_lines.line_pipeline];
	[renderEncoder setDepthBias:0.0f slopeScale:0.0f clamp:0.0f];

} // end beginWideLines


//========== endWideLines ========================================================
//
// Purpose:	Switches the encoder back to faces after wide lines.
//
//================================================================================
static void endWideLines(id<MTLRenderCommandEncoder> renderEncoder, struct LDrawDLSession * session)
{
	[renderEncoder setRenderPipelineState:session->wide_lines.face_pipeline];
	setFaceDepthBias(renderEncoder, session);

} // end endWideLines


//========== wideLineQuadIndices =================================================
//
// Purpose:	Returns indices for the two triangles of each of this many lines'
//			quads. Line i uses corners 4i to 4i + 3.
//
// Notes:	The triangles share two corners, so the GPU runs the line vertex
//			shader four times a line, not six. The buffer only grows.
//
//================================================================================
static id<MTLBuffer> wideLineQuadIndices(NSUInteger lineCount)
{
	static id<MTLBuffer>	buffer		= nil;
	static NSUInteger		capacity	= 0;

	if (lineCount > capacity)
	{
		NSUInteger		newCapacity	= MAX(capacity, 4096);

		while (newCapacity < lineCount)
			newCapacity *= 2;

		NSUInteger		length		= newCapacity * 6 * sizeof(uint32_t);
		id<MTLDevice>	device		= MetalGPU.device;
		id<MTLBuffer>	newBuffer	= [device newBufferWithLength:length options:MTLResourceStorageModeShared];
		uint32_t *		index		= (uint32_t *)newBuffer.contents;
		uint32_t		corner		= 0;
		NSUInteger		i;

		for (i = 0; i < newCapacity; ++i, corner += 4, index += 6)
		{
			index[0] = corner;
			index[1] = corner + 1;
			index[2] = corner + 2;
			index[3] = corner + 2;
			index[4] = corner + 1;
			index[5] = corner + 3;
		}

		newBuffer.label	= @"Wide Line Quads";
		buffer			= newBuffer;
		capacity		= newCapacity;
	}

	return buffer;

} // end wideLineQuadIndices


//========== drawWideLines =======================================================
//
// Purpose:	Draws a mesh's edge and conditional lines as quads.
//
// Notes:	The caller sets the line pipeline. Four vertices make one line's
//			quad.
//
//================================================================================
static void drawWideLines(id<MTLRenderCommandEncoder>	renderEncoder,
						  struct LDrawDLSession *		session,
						  id<MTLBuffer>					indexBuffer,
						  id<MTLBuffer>					condIndexBuffer,
						  struct LDrawDLPerTex *		tptr,
						  NSUInteger					instanceCount)
{
	struct LDrawDLWideLines *	wide		= &session->wide_lines;
	struct LineUniform			line		= { .viewport_size	= wide->viewport_size,
												.width			= wide->width,
												.conditional	= 0,
												.edge_colors	= (wide->edge_colors != 0) };
	NSUInteger					edgeCount	= tptr->line_count / 2;
	NSUInteger					condCount	= wide->edge_colors ? 0 : tptr->cond_quad_count / 4;
	id<MTLBuffer>				quads		= wideLineQuadIndices(MAX(edgeCount, condCount));

	if (edgeCount)
	{
		[renderEncoder setVertexBytes:&line length:sizeof(line) atIndex:BufferIndexLineUniforms];
		[renderEncoder setVertexBuffer:indexBuffer
								offset:tptr->line_off * sizeof(uint32_t)
							   atIndex:BufferIndexLineIndices];
		[renderEncoder drawIndexedPrimitives:MTLPrimitiveTypeTriangle
								  indexCount:edgeCount * 6
								   indexType:MTLIndexTypeUInt32
								 indexBuffer:quads
						   indexBufferOffset:0
							   instanceCount:instanceCount];
	}

	if (condCount)
	{
		line.conditional = 1;

		[renderEncoder setVertexBytes:&line length:sizeof(line) atIndex:BufferIndexLineUniforms];
		[renderEncoder setVertexBuffer:condIndexBuffer
								offset:tptr->cond_quad_off * sizeof(uint32_t)
							   atIndex:BufferIndexLineIndices];
		[renderEncoder drawIndexedPrimitives:MTLPrimitiveTypeTriangle
								  indexCount:condCount * 6
								   indexType:MTLIndexTypeUInt32
								 indexBuffer:quads
						   indexBufferOffset:0
							   instanceCount:instanceCount];
	}

} // end drawWideLines


//========== drawLines ===========================================================
//
// Purpose:	Draws a mesh's edge lines a pixel wide, or its edge and conditional
//			lines as quads when the session asks for wide lines.
//
//================================================================================
static void drawLines(id<MTLRenderCommandEncoder>	renderEncoder,
					  struct LDrawDLSession *		session,
					  struct LDrawDL *				dl,
					  struct LDrawDLPerTex *		tptr,
					  NSUInteger					instanceCount)
{
	struct LDrawDLWideLines * wide = &session->wide_lines;

	if (wide->hidden)
	{
		return;
	}
	else if (wide->line_pipeline == nil)
	{
		if (tptr->line_count)
		{
			setThinLines(renderEncoder, session, 1);
			[renderEncoder drawIndexedPrimitives:MTLPrimitiveTypeLine
									  indexCount:tptr->line_count
									   indexType:MTLIndexTypeUInt32
									 indexBuffer:dl->indexBuffer
							   indexBufferOffset:tptr->line_off * sizeof(uint32_t)
								   instanceCount:instanceCount];
			setThinLines(renderEncoder, session, 0);
		}
	}
	else if (tptr->line_count || tptr->cond_quad_count)
	{
		beginWideLines(renderEncoder, session);
		drawWideLines(renderEncoder, session, dl->indexBuffer, dl->condIndexBuffer, tptr, instanceCount);
		endWideLines(renderEncoder, session);
	}

} // end drawLines

#endif


//========== setDeferredInstance =================================================
//
// Purpose:	Sets one deferred instance's transform, colors, alpha scale and
//			mesh for the draws that follow.
//
//================================================================================
static void setDeferredInstance(id<MTLRenderCommandEncoder>			renderEncoder,
								struct LDrawDLSortedInstanceLink *	l,
								float								alpha_scale)
{
	struct InstanceInput instData;

	setInstanceTransform(&instData, l->transform);
	copy_vec4((float *)&instData.color_current, l->color);
	copy_vec4((float *)&instData.color_complement, l->comp);
	copy_vec4((float *)&instData.mark, l->mark);

	[renderEncoder setVertexBytes:&alpha_scale
						   length:sizeof(alpha_scale)
						  atIndex:BufferIndexGhostAlpha];

	[renderEncoder setVertexBytes:&instData
						   length:sizeof(instData)
						  atIndex:BufferIndexPerInstanceData];

	[renderEncoder setVertexBuffer:l->dl->vertexBuffer offset:0 atIndex:BufferIndexInstanceInvariantData];

} // end setDeferredInstance


// What drawDeferredTexture draws.
enum { DeferredLines = 1, DeferredFaces = 2 };


//========== drawDeferredTexture =================================================
//
// Purpose:	Draws the lines, the faces or both of the part of a deferred
//			instance's mesh that has this texture.
//
//================================================================================
static void drawDeferredTexture(id<MTLRenderCommandEncoder>			renderEncoder,
								struct LDrawDLSession *				session,
								struct LDrawDLSortedInstanceLink *	l,
								struct LDrawDLPerTex *				tptr,
								int									what)
{
	struct LDrawDL * dl = l->dl;

	if (tptr->spec.tex_obj)
		setup_tex_spec(&tptr->spec, session, renderEncoder);
	else
		setup_tex_spec(&l->spec, session, renderEncoder);

	#if WANT_SMOOTH
	if (what & DeferredLines)
		drawLines(renderEncoder, session, dl, tptr, 1);

	if ((what & DeferredFaces) && tptr->tri_count)
		[renderEncoder drawIndexedPrimitives:MTLPrimitiveTypeTriangle
								  indexCount:tptr->tri_count
								   indexType:MTLIndexTypeUInt32
								 indexBuffer:dl->indexBuffer
						   indexBufferOffset:tptr->tri_off * sizeof(uint32_t)
							   instanceCount:1];
	#else
	if ((what & DeferredLines) && tptr->line_count)
		[renderEncoder drawPrimitives:MTLPrimitiveTypeLine
						  vertexStart:tptr->line_off
						  vertexCount:tptr->line_count];

	if ((what & DeferredFaces) && tptr->tri_count)
		[renderEncoder drawPrimitives:MTLPrimitiveTypeTriangle
						  vertexStart:tptr->tri_off
						  vertexCount:tptr->tri_count];
	#endif

} // end drawDeferredTexture


//========== drawDeferredInstance =================================================
//
// Purpose:	Draw one deferred instance -- a transparent part or a ghost -- one
//			at a time, rather than through the instancing fast path.
//
// Notes:	The alpha scale goes to the shader rather than into the colors here,
//			because a mesh can carry colors of its own that color_current never
//			reaches -- printed parts, stickers, anything multi-colored in the
//			part file. See the vertex shader.
//
//			depthOnly is for a pass that draws no color, such as the ghost
//			depth prepass: scaling to zero makes the fragment add nothing to
//			the color buffer -- the blend is src*0 + dst*1 -- while the depth
//			and stencil still work, so the pass can use a pipeline that
//			blends. It reaches every fragment, baked colors included, so
//			nothing leaks through.
//
//================================================================================
static void drawDeferredInstance(id<MTLRenderCommandEncoder>			renderEncoder,
								 struct LDrawDLSession *				session,
								 struct LDrawDLSortedInstanceLink *		l,
								 BOOL									depthOnly)
{
	struct LDrawDL *	dl	= l->dl;
	int					t;

	setDeferredInstance(renderEncoder, l, depthOnly ? 0.0f : l->ghost_alpha);

	for (t = 0; t < dl->tex_count; ++t)
		drawDeferredTexture(renderEncoder, session, l, dl->texes + t, DeferredLines | DeferredFaces);

} // end drawDeferredInstance


//========== drawInFacingPasses ===================================================
//
// Purpose:	Draws one transparent part without the lists: the faces turned away
//			from the eye, then its lines, then the faces turned toward it. Its
//			near surface then blends over its far one, as in the lists, and a
//			line in front lies under one layer of faces, not all of them.
//
//================================================================================
static void drawInFacingPasses(id<MTLRenderCommandEncoder>			renderEncoder,
							   struct LDrawDLSession *				session,
							   struct LDrawDLSortedInstanceLink *	l)
{
	struct LDrawDL *	dl	= l->dl;
	uint32_t			towardEye;
	int					t;

	setDeferredInstance(renderEncoder, l, l->ghost_alpha);

	for (towardEye = 0; towardEye < 2; ++towardEye)
	{
		[renderEncoder setRenderPipelineState:session->facing_pipeline];
		[renderEncoder setFragmentBytes:&towardEye length:sizeof(towardEye) atIndex:BufferIndexTransparentFacing];

		for (t = 0; t < dl->tex_count; ++t)
			drawDeferredTexture(renderEncoder, session, l, dl->texes + t, DeferredFaces);

		[renderEncoder setRenderPipelineState:session->face_pipeline];

		if (towardEye == 0)
		{
			for (t = 0; t < dl->tex_count; ++t)
				drawDeferredTexture(renderEncoder, session, l, dl->texes + t, DeferredLines);
		}
	}

} // end drawInFacingPasses


//========== copyWithEyeDepth ====================================================
//
// Purpose:	Copies a list of deferred instances into an array from p on,
//			each with the eye-space Z of its origin as its eval, for sorting.
//			Returns where the copies end.
//
// Notes:	The copy carries everything across; only eval, which shares
//			storage with the list pointer, is new.
//
//================================================================================
static struct LDrawDLSortedInstanceLink * copyWithEyeDepth(struct LDrawDLSession *				session,
														   struct LDrawDLSortedInstanceLink *	head,
														   struct LDrawDLSortedInstanceLink *	p)
{
	simd_float4x4						modelView	= simd_matrix4x4_from_array(session->model_view);
	struct LDrawDLSortedInstanceLink *	l;

	for (l = head; l; l = l->next, ++p)
	{
		simd_float4 origin = simd_make_float4(l->transform[12], l->transform[13], l->transform[14], 1.0f);

		memcpy(p, l, sizeof(*p));
		p->eval = simd_mul(modelView, origin).z;
	}

	return p;

} // end copyWithEyeDepth


//========== fillTransparentLists ================================================
//
// Purpose:	Puts every fragment of these transparent parts into its pixel's
//			list. resolveTransparentLists blends them. The first fill empties
//			the lists; a later one adds to them.
//
// Notes:	The parts can go in any order, and a part's faces show through
//			each other whichever is drawn first.
//
//================================================================================
static void fillTransparentLists(id<MTLRenderCommandEncoder>			renderEncoder,
								 struct LDrawDLSession *				session,
								 const struct LDrawDLTransparentLists *	lists,
								 struct LDrawDLSortedInstanceLink *		head,
								 BOOL									empties)
{
	struct LDrawDLWideLines				wideLines	= session->wide_lines;
	struct LDrawDLSortedInstanceLink *	l;

	// Each tile empties its lists before its first fragment goes in.
	if (empties)
	{
		[renderEncoder setRenderPipelineState:lists->clear_pipeline];
		[renderEncoder setTileBuffer:lists->heads offset:0 atIndex:BufferIndexTransparentHeads];
		[renderEncoder setTileBytes:&lists->uniform
							 length:sizeof(lists->uniform)
							atIndex:BufferIndexTransparencyUniforms];
		[renderEncoder dispatchThreadsPerTile:MTLSizeMake(renderEncoder.tileWidth, renderEncoder.tileHeight, 1)];
	}

	[renderEncoder setRenderPipelineState:lists->list_pipeline];
	[renderEncoder setDepthStencilState:transparentDepthState()];
	[renderEncoder setFragmentBuffer:lists->heads offset:0 atIndex:BufferIndexTransparentHeads];
	[renderEncoder setFragmentBuffer:lists->fragments offset:0 atIndex:BufferIndexTransparentFragments];
	[renderEncoder setFragmentBuffer:lists->counters offset:0 atIndex:BufferIndexTransparentCounters];
	[renderEncoder setFragmentBytes:&lists->uniform
							 length:sizeof(lists->uniform)
							atIndex:BufferIndexTransparencyUniforms];

	// Their lines go into the lists too.
	if (session->wide_lines.line_pipeline)
		session->wide_lines.line_pipeline = lists->list_wide_line_pipeline;
	session->wide_lines.face_pipeline = lists->list_pipeline;

	session->transparent_bias = YES;
	setFaceDepthBias(renderEncoder, session);
	setThinLines(renderEncoder, session, 0);

	for (l = head; l; l = l->next)
		drawDeferredInstance(renderEncoder, session, l, NO);

	session->wide_lines = wideLines;
	session->transparent_bias = NO;
	setFaceDepthBias(renderEncoder, session);

	[renderEncoder setRenderPipelineState:lists->face_pipeline];
	[renderEncoder setDepthStencilState:defaultDepthState()];

} // end fillTransparentLists


//========== resolveTransparentLists =============================================
//
// Purpose:	Blends each pixel's list over what is drawn, in depth order.
//
//================================================================================
static void resolveTransparentLists(id<MTLRenderCommandEncoder>				renderEncoder,
									const struct LDrawDLTransparentLists *	lists)
{
	[renderEncoder setRenderPipelineState:lists->resolve_pipeline];
	[renderEncoder setDepthStencilState:transparentResolveDepthState()];
	[renderEncoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];

	[renderEncoder setRenderPipelineState:lists->face_pipeline];
	[renderEncoder setDepthStencilState:defaultDepthState()];

} // end resolveTransparentLists


//========== sortedTransparentParts ==============================================
//
// Purpose:	The session's transparent parts as an array, far to near by their
//			origins, and with withFaded the ghosts in a transparent color among
//			them. NULL when there are none.
//
//================================================================================
static struct LDrawDLSortedInstanceLink * sortedTransparentParts(struct LDrawDLSession *	session,
																 BOOL						withFaded,
																 int *						count)
{
	*count = session->sort_count + (withFaded ? session->faded_count : 0);

	if (*count == 0)
		return NULL;

	struct LDrawDLSortedInstanceLink * arr = LDrawPoolAllocate(session->alloc, sizeof(*arr) * *count);
	struct LDrawDLSortedInstanceLink * end = copyWithEyeDepth(session, session->sorted_head, arr);

	if (withFaded)
		copyWithEyeDepth(session, session->faded_head, end);

	// Ascending eye-space Z is far to near.
	qsort(arr, *count, sizeof(struct LDrawDLSortedInstanceLink), compare_sorted_link);

	return arr;

} // end sortedTransparentParts


//========== drawTransparentSorted ===============================================
//
// Purpose:	Draws count transparent parts one at a time, in the order of
//			this array from sortedTransparentParts. For a GPU without the lists.
//			The depth state picks which of their fragments blend. With
//			depthOnly none do, and the draw only runs the depth state.
//
// Notes:	They do not write depth, so a part hides neither its own faces nor
//			the parts behind it. Parts that overlap can blend in the wrong
//			order, and lines that lie on each other blend twice. Lines that
//			wrote depth would hide the faces drawn after them, which shows as
//			a light seam along every line. With the facing pipelines, a
//			part's far faces blend before its near ones.
//
//================================================================================
static void drawTransparentSorted(id<MTLRenderCommandEncoder>			renderEncoder,
								  struct LDrawDLSession *				session,
								  struct LDrawDLSortedInstanceLink *	sorted,
								  int									count,
								  id<MTLDepthStencilState>				depthState,
								  BOOL									depthOnly)
{
	[renderEncoder setDepthStencilState:depthState];
	session->transparent_bias = YES;
	setFaceDepthBias(renderEncoder, session);

	int lc;
	for (lc = 0; lc < count; ++lc)
	{
		if (depthOnly == NO && session->facing_pipeline != nil)
			drawInFacingPasses(renderEncoder, session, sorted + lc);
		else
			drawDeferredInstance(renderEncoder, session, sorted + lc, depthOnly);
	}

	[renderEncoder setDepthStencilState:defaultDepthState()];
	session->transparent_bias = NO;
	setFaceDepthBias(renderEncoder, session);

} // end drawTransparentSorted


//========== setGhostPipelines ===================================================
//
// Purpose:	Has the ghosts draw their faces and thin lines, and their wide
//			lines, with these pipelines.
//
//================================================================================
static void setGhostPipelines(id<MTLRenderCommandEncoder>	renderEncoder,
							  struct LDrawDLSession *		session,
							  id<MTLRenderPipelineState>	facePipeline,
							  id<MTLRenderPipelineState>	wideLinePipeline)
{
	if (session->wide_lines.line_pipeline)
		session->wide_lines.line_pipeline = wideLinePipeline;
	session->wide_lines.face_pipeline = facePipeline;

	[renderEncoder setRenderPipelineState:facePipeline];

} // end setGhostPipelines


//========== drawGhosts ==========================================================
//
// Purpose:	Draws the ghosted parts after the opaque ones: a depth prepass of
//			every ghost, then a blend of the fragments at that depth, so only
//			their front surface shows. With lists, a ghost goes into them
//			where a transparent part is. Without, sortedTransparent is the
//			transparent parts: the ones behind the ghosts blend in here, and
//			the caller blends the rest after.
//
// Notes:	Without lists the prepass replaces the opaque depth under a ghost,
//			so the transparent fragments an opaque part hides are counted
//			first and skipped there.
//
//================================================================================
static void drawGhosts(id<MTLRenderCommandEncoder>				renderEncoder,
					   struct LDrawDLSession *					session,
					   const struct LDrawDLTransparentLists *	lists,
					   struct LDrawDLSortedInstanceLink *		sortedTransparent,
					   int										sortedCount)
{
	struct LDrawDLWideLines				wideLines	= session->wide_lines;
	struct LDrawDLSortedInstanceLink *	l;

	if (sortedTransparent)
	{
		[renderEncoder setStencilReferenceValue:HIDDEN_STENCIL_COUNT_BITS];
		drawTransparentSorted(renderEncoder, session, sortedTransparent, sortedCount,
							  hiddenTransparentCountDepthState(), YES);

		[renderEncoder setStencilReferenceValue:GHOST_STENCIL_MARK];
		[renderEncoder setDepthStencilState:ghostMarkingPrepassDepthState()];
	}
	else
	{
		[renderEncoder setDepthStencilState:defaultDepthState()];
	}

	// Without the lists, the prepass has pipelines of its own only when the
	// face pipeline can be put back after it.
	BOOL depthPipelines = (!lists && session->ghost_depth_pipeline && session->face_pipeline);

	// The lists are still bound from filling them.
	if (lists)
		setGhostPipelines(renderEncoder, session, lists->ghost_prepass_pipeline,
						  lists->ghost_prepass_wide_line_pipeline);
	else if (depthPipelines)
		setGhostPipelines(renderEncoder, session, session->ghost_depth_pipeline,
						  session->ghost_depth_wide_line_pipeline);

	for (l = session->ghost_head; l; l = l->next)
		drawDeferredInstance(renderEncoder, session, l, YES);

	if (depthPipelines)
	{
		session->wide_lines = wideLines;
		[renderEncoder setRenderPipelineState:session->face_pipeline];
	}

	if (sortedTransparent)
	{
		drawTransparentSorted(renderEncoder, session, sortedTransparent, sortedCount,
							  transparentBehindGhostDepthState(), NO);
		[renderEncoder setStencilReferenceValue:0];
	}

	if (lists)
		setGhostPipelines(renderEncoder, session, lists->ghost_pipeline, lists->ghost_wide_line_pipeline);

	[renderEncoder setDepthStencilState:ghostBlendDepthState()];

	for (l = session->ghost_head; l; l = l->next)
		drawDeferredInstance(renderEncoder, session, l, NO);

	// Hand the encoder back the way we found it.
	session->wide_lines = wideLines;
	[renderEncoder setDepthStencilState:defaultDepthState()];

	if (lists)
		[renderEncoder setRenderPipelineState:lists->face_pipeline];

	float noGhost = 1.0f;
	[renderEncoder setVertexBytes:&noGhost length:sizeof(noGhost) atIndex:BufferIndexGhostAlpha];

} // end drawGhosts


//========== saveForDeferredDraw =================================================
//
// Purpose:	Save a DL to be drawn one-at-a-time later, rather than through the
//			instancing fast path.
//
//			A ghost is deferred to the ghost pass; anything else goes to the
//			Z-sorted pass used for transparent parts. Both carry the same
//			payload -- DL, colors, transform and texture -- so they share a
//			link type and this function.
//
//================================================================================
// Where saveForDeferredDraw keeps a part: with the transparent parts, the
// ghosts, or the ghosts in a transparent color.
enum DeferredList { DeferredSorted, DeferredGhost, DeferredFaded };

static void saveForDeferredDraw(struct LDrawDLSession *		session,
								struct LDrawDL *			dl,
								struct LDrawTextureSpec *	spec,
								const float 				cur_color[4],
								const float 				cmp_color[4],
								const float					transform[16],
								enum DeferredList			list,
								float						ghost_alpha,
								const float					mark[4])
{
	struct LDrawDLSortedInstanceLink * link = LDrawPoolAllocate(session->alloc,
																sizeof(struct LDrawDLSortedInstanceLink));

	if (list == DeferredGhost)
	{
		link->next = session->ghost_head;
		session->ghost_head = link;
	}
	else if (list == DeferredFaded)
	{
		link->next = session->faded_head;
		session->faded_head = link;
		session->faded_count++;
	}
	else
	{
		#if WANT_STATS
			session->stats.num_btch_srt++;
			session->stats.num_vert_srt += dl->vrt_count;
		#endif

		link->next = session->sorted_head;
		session->sorted_head = link;
		session->sort_count++;
	}

	link->dl = dl;
	++dl->deferred_count;
	link->ghost_alpha = ghost_alpha;
	memcpy(link->color,cur_color,sizeof(float)*4);
	memcpy(link->comp,cmp_color,sizeof(float)*4);
	memcpy(link->transform,transform,sizeof(float)*16);
	memcpy(link->mark,mark,sizeof(float)*4);

	if (spec)
		memcpy((void*)&link->spec, (void*)spec, sizeof(struct LDrawTextureSpec));
	else
		memset((void*)&link->spec, 0, sizeof(struct LDrawTextureSpec));

} // end saveForDeferredDraw


//========== endDeferredUse ======================================================
//
// Purpose:	Notes that the transparent or ghost pass is done with a DL. One its
//			owner destroyed while it was queued goes on the list to destroy,
//			once nothing draws it any more.
//
//================================================================================
static void endDeferredUse(struct LDrawDL * dl, struct LDrawDL ** doomed_head)
{
	if (--dl->deferred_count == 0 && (dl->flags & dl_needs_destroy))
	{
		dl->next_dl = *doomed_head;
		*doomed_head = dl;
	}

} // end endDeferredUse


//========== destroyDoomed =======================================================
//
// Purpose:	Destroys the DLs on a list endDeferredUse made. The encoder keeps
//			the buffers it was given until the GPU is done.
//
//================================================================================
static void destroyDoomed(struct LDrawDL * doomed_head)
{
	while (doomed_head)
	{
		struct LDrawDL * dl = doomed_head;

		doomed_head = dl->next_dl;
		LDrawDLDestroy(dl);
	}

} // end destroyDoomed


//========== saveForInstanceDraw =================================================
//
// Purpose:	Save DL for later instance drawing.
//
//================================================================================
static void saveForInstanceDraw(struct LDrawDLSession *	session,
								struct LDrawDL *		dl,
								const float 			cur_color[4],
								const float 			cmp_color[4],
								const float				transform[16],
								const float				mark[4],
								BOOL					is_wireframe)
{
	// assert(dl->next_dl == NULL || session->dl_head != NULL);

	// This is the first deferred instance for this DL - link this DL into our session so that we can find it later.
	if (dl->instance_head == NULL)
	{
		session->dl_count++;
		dl->next_dl = session->dl_head;
		session->dl_head = dl;
	}
	// Copy our instance data into a LDrawDLInstance and link that into the DL for later use.
	struct LDrawDLInstance * inst = (struct LDrawDLInstance *) LDrawPoolAllocate(session->alloc,
																				 sizeof(struct LDrawDLInstance));
	{
		if (dl->instance_head == NULL)
		{
			dl->instance_head = inst;
			dl->instance_tail = inst;
		}
		else
		{
			dl->instance_tail->next = inst;
			dl->instance_tail = inst;
		}
		inst->next = NULL;
		++dl->instance_count;
		++session->total_instance_count;

		memcpy(inst->color,cur_color,sizeof(float)*4);
		memcpy(inst->comp,cmp_color,sizeof(float)*4);
		memcpy(inst->transform,transform,sizeof(float)*16);
		memcpy(inst->mark,mark,sizeof(float)*4);
		inst->is_wireframe = is_wireframe;
	}

} // end saveForInstanceDraw


//========== immediateDraw =======================================================
//
// Purpose:	IMMEDIATE MODE DRAW CASE!
//          We are going to draw this DL right now at this position.
//
//================================================================================
static void immediateDraw(id<MTLRenderCommandEncoder>	renderEncoder,
						  struct LDrawDLSession *		session,
						  struct LDrawDL *				dl,
						  struct LDrawTextureSpec *		spec,
						  const float	 				cur_color[4],
						  const float 					cmp_color[4],
						  const float					transform[16],
						  const float					mark[4],
						  BOOL							is_wire_frame)
{
	#if WANT_STATS
		session->stats.num_btch_imm++;
		session->stats.num_vert_imm += dl->vrt_count;
	#endif

	struct InstanceInput instData;
	setInstanceTransform(&instData, transform);
	copy_vec4((float *)&instData.color_current, cur_color);
	copy_vec4((float *)&instData.color_complement, cmp_color);
	copy_vec4((float *)&instData.mark, mark);

	[renderEncoder setVertexBytes:&instData
						   length:sizeof(instData)
						  atIndex:BufferIndexPerInstanceData];

	assert(dl->tex_count > 0);

	// Bind our DL buffer and set up ptrs.
	[renderEncoder setVertexBuffer:dl->vertexBuffer offset:0 atIndex:BufferIndexInstanceInvariantData];

	struct LDrawDLPerTex * tptr = dl->texes;

	if (is_wire_frame || (dl->tex_count == 1 && tptr->spec.tex_obj == NULL && (spec == NULL || spec->tex_obj == NULL)))
	{
		// Special case: wireframe or one untextured mesh - just draw.

		setup_tex_spec(NULL, session, renderEncoder);

		#if WANT_SMOOTH
		BOOL lines = (is_wire_frame || session->wide_lines.hidden == 0);

		if (lines && tptr->line_count)
			[renderEncoder drawIndexedPrimitives:MTLPrimitiveTypeLine
									  indexCount:tptr->line_count
									   indexType:MTLIndexTypeUInt32
									 indexBuffer:dl->indexBuffer
							   indexBufferOffset:tptr->line_off * sizeof(uint32_t)
								   instanceCount:1];

		if (lines && tptr->cond_line_count)
			[renderEncoder drawIndexedPrimitives:MTLPrimitiveTypeLine
									  indexCount:tptr->cond_line_count
									   indexType:MTLIndexTypeUInt32
									 indexBuffer:dl->indexBuffer
							   indexBufferOffset:tptr->cond_line_off * sizeof(uint32_t)
								   instanceCount:1];
		#else
		if (tptr->line_count)
			[renderEncoder drawPrimitives:MTLPrimitiveTypeLine
							  vertexStart:tptr->line_off
							  vertexCount:tptr->line_count];
		#endif
	}
	else
	{
		// Textured case - for each texture set up the DL texture (or current
		// texture if none), then draw.
		int t;
		for (t = 0; t < dl->tex_count; ++t, ++tptr)
		{
			if (tptr->spec.tex_obj)
			{
				setup_tex_spec(&tptr->spec, session, renderEncoder);
			}
			else
				setup_tex_spec(spec, session, renderEncoder);

			#if WANT_SMOOTH
			drawLines(renderEncoder, session, dl, tptr, 1);

			if (tptr->tri_count)
				[renderEncoder drawIndexedPrimitives:MTLPrimitiveTypeTriangle
										  indexCount:tptr->tri_count
										   indexType:MTLIndexTypeUInt32
										 indexBuffer:dl->indexBuffer
								   indexBufferOffset:tptr->tri_off * sizeof(uint32_t)];
			#else
			if (tptr->line_count)
				[renderEncoder drawPrimitives:MTLPrimitiveTypeLine
								  vertexStart:tptr->line_off
								  vertexCount:tptr->line_count];

			if (tptr->tri_count)
				[renderEncoder drawPrimitives:MTLPrimitiveTypeTriangle
								  vertexStart:tptr->tri_off
								  vertexCount:tptr->tri_count];
			#endif
		}

		setup_tex_spec(spec, session, renderEncoder);
	}
} // end immediateDraw


//========== isOutOfView =========================================================
//
// Purpose:	Whether a DL drawn at the transform is known to have nothing in the
//			session's view.
//
//================================================================================
static BOOL isOutOfView(const struct LDrawDLSession *	session,
						const struct LDrawDL *			dl,
						const float						transform[16])
{
	float to_clip[16];

	if (session->view_reach.x <= 0.0f || dl->bounds[0] > dl->bounds[3])
		return NO;

	multMatrices(to_clip, session->view_projection, transform);

	return aabbIsOutOfView(dl->bounds, to_clip, session->view_reach.x, session->view_reach.y);

} // end isOutOfView


//========== writeHardwareInstanceData ===========================================
//
// Purpose:	Write per-instance transform and color data for a DL into the
//			instance buffer for use with hardware instancing.
//
// Notes:	Instances out of view are left out only here. The DLs are already in
//			order, so faces at the same depth look the same whatever is in view.
//
//================================================================================
static void writeHardwareInstanceData(const struct LDrawDLSession *	session,
									  struct LDrawDLSegment	*	segment,
									  struct LDrawDL *			dl,
									  const float *				inst_base,
									  float *					inst_data,
									  BOOL 						is_wireframe)
{
	struct LDrawDLInstance *inst;
	int inst_count = 0;

	segment->is_wireframe = is_wireframe;
	segment->inst_base = NULL;
	segment->inst_base += (inst_data - inst_base);

	// Now walk the instance list, copying the instances into the instance buffer one by one.

	for (inst = dl->instance_head; inst != NULL; inst = inst->next)
	{
		if (inst->is_wireframe != is_wireframe || isOutOfView(session, dl, inst->transform)) {
			continue;
		}
		// Copy on transpose to get matrix into right form!
		copy_matrix_transposed(inst_data, inst->transform);
		copy_vec4(inst_data + 16, inst->color);
		copy_vec4(inst_data + 20, inst->comp);
		copy_vec4(inst_data + 24, inst->mark);
		inst_data += InstanceInputLength;
		++inst_count;
	}
	segment->inst_count = inst_count;

	if (inst_count > 0) {
		if (segment->vertexBuffer != dl->vertexBuffer) segment->vertexBuffer = dl->vertexBuffer;
#if WANT_SMOOTH
		segment->indexBuffer = dl->indexBuffer;
		segment->condIndexBuffer = dl->condIndexBuffer;
#endif
		segment->dl = &dl->texes[0];
	}

} // end writeHardwareInstanceData


// MARK: - Display list creation API -


//========== LDrawDLSupportedPrimitives ==========================================
//
// Purpose:	Tell the shared builder what our display lists carry.
//
// Notes:	Metal has no quad primitive, so we take quads pre-split into tris and
//			never read the builder's quad lists below.  Conditional lines we do
//			draw, so we ask for them.
//
//================================================================================
int LDrawDLSupportedPrimitives(void)
{
	return dl_supports_conditional_lines;

} // end LDrawDLSupportedPrimitives


#if WANT_SMOOTH

//========== hasTransparentColor =================================================
//
// Purpose:	Whether a vertex of a mesh being built has a transparent color of
//			its own. A meta color has an alpha of 0 there.
//
//================================================================================
static BOOL hasTransparentColor(const volatile float * vertex)
{
	float alpha = vertex[VERT_STRIDE - 1];

	return alpha != 0.0f && LDrawRenderColorIsTranslucent(alpha);

} // end hasTransparentColor


//========== moveTransparentTrianglesLast ========================================
//
// Purpose:	Puts the triangles with a transparent color of their own after the
//			others, and keeps the order within each kind. Returns the number of
//			their indices.
//
//================================================================================
static int moveTransparentTrianglesLast(const volatile float *	vertices,
										volatile uint32_t *		indices,
										int						index_count,
										struct LDrawPool *		pool)
{
	uint32_t *	moved		= (uint32_t *) LDrawPoolAllocate(pool, sizeof(uint32_t) * MAX(index_count, 1));
	int			moved_count	= 0;
	int			kept_count	= 0;

	for (int i = 0; i < index_count; i += 3)
	{
		BOOL transparent = hasTransparentColor(vertices + indices[i] * VERT_STRIDE);

		for (int corner = 0; corner < 3; ++corner)
		{
			if (transparent)
				moved[moved_count++] = indices[i + corner];
			else
				indices[kept_count++] = indices[i + corner];
		}
	}

	for (int i = 0; i < moved_count; ++i)
		indices[kept_count + i] = moved[i];

	return moved_count;

} // end moveTransparentTrianglesLast


//========== newPartOfDL =========================================================
//
// Purpose:	A DL that draws from the buffers of another: only its last
//			clear_count indices of each texture's triangles, or everything else.
//
//================================================================================
static struct LDrawDL * newPartOfDL(const struct LDrawDL * dl, const int * clear_count, BOOL clear)
{
	struct LDrawDL * part = (struct LDrawDL *) calloc(1, sizeof(*dl) + sizeof(struct LDrawDLPerTex) * dl->tex_count);

	part->flags				= clear ? dl->flags : (dl->flags & ~dl_has_alpha);
	part->vertexBuffer		= dl->vertexBuffer;
	part->indexBuffer		= dl->indexBuffer;
	part->condIndexBuffer	= dl->condIndexBuffer;
	part->tex_count			= dl->tex_count;
	memcpy(part->bounds, dl->bounds, sizeof(part->bounds));

	for (int t = 0; t < dl->tex_count; ++t)
	{
		struct LDrawDLPerTex * tex = part->texes + t;

		memcpy((void *)tex, (const void *)(dl->texes + t), sizeof(*tex));

		if (clear)
		{
			tex->tri_off			+= tex->tri_count - clear_count[t];
			tex->tri_count			= clear_count[t];
			tex->line_count			= 0;
			tex->cond_line_count	= 0;
			tex->cond_quad_count	= 0;
		}
		else
		{
			tex->tri_count -= clear_count[t];
		}
	}

	return part;

} // end newPartOfDL

#endif // WANT_SMOOTH


//========== LDrawDLBuilderFinish ================================================
//
// Purpose:	Take all of the accumulated data in a DL and bake it down to one
//			final form.
//
// Notes:	The DL is, while being built, a series of linked lists in a BDP for
//			speed. The finished DL is a malloc'd block of memory, pre-sized to
//			fit the DL perfectly, and one buffer. So this routine does the counting,
//			final allocations, and copying.
//
//================================================================================
struct LDrawDL * LDrawDLBuilderFinish(struct LDrawDLBuilder * ctx)
{
#if WANT_SMOOTH
	MeshSmoothSetHasQuads(LDrawDLSupportedPrimitives() & dl_supports_quads);

	#if TIME_SMOOTHING
	NSTimeInterval startTime = [NSDate timeIntervalSinceReferenceDate];
	#endif

	int total_texes = 0;
	int total_tris = 0;
	int total_quads = 0;
	int total_lines = 0;
	int total_cond_lines = 0;


	struct LDrawDLBuilderVertexLink * l;
	struct LDrawDLBuilderPerTex * s;

	// Count up the total vertices we will need, for buffer space, as well
	// as the total distinct non-empty textures.
	for (s = ctx->head; s; s = s->next)
	{
		if (s->tri_head || s->line_head || s->cond_line_head)
			++total_texes;

		for (l = s->tri_head; l; l = l->next)
		{
			total_tris++;
		}
		for (l = s->line_head; l; l = l->next)
		{
			total_lines++;
		}
		for (l = s->cond_line_head; l; l = l->next)
		{
			total_cond_lines++;
		}
	}

	// No non-empty textures?  Bail out early - nuke our
	// context and get out.  Client code knows we get NO DL, rather than
	// an empty one.
	if (total_texes == 0)
	{
		LDrawPoolDestroy(ctx->alloc);
		return NULL;
	}

	// Alloc DL structure with extra storage for variable-sized tex array.
	// Use calloc to prevent undefined values and EXC_BAD_ACCESS issue.
	size_t dl_size = sizeof(struct LDrawDL) + sizeof(struct LDrawDLPerTex) * total_texes;
	struct LDrawDL * dl = (struct LDrawDL *) calloc(1, dl_size);

	// All per-session linked list ptrs start null.
	dl->next_dl = NULL;
	dl->instance_head = NULL;
	dl->instance_tail = NULL;
	dl->instance_count = 0;
	dl->deferred_count = 0;

	dl->tex_count = total_texes;

	struct LDrawDLPerTex * cur_tex = dl->texes;
	dl->flags = ctx->flags;

	// We use one mesh for the entire DL, even if it has multiple textures.  We have to
	// do this because we want smoothing across triangles that do not share the same
	// texture.  (Key use case: minifig faces are part textured, part untextured.)
	//
	// So instead each face gets a texture ID (tid), which is an index that we will tie
	// to our texture list.  The mesh smoother remembers this and dumps out the tris in
	// tid order later.

	struct Mesh * M = create_mesh(total_tris, total_quads, total_lines, total_cond_lines);


	// Now: walk our building textures - for each non-empty one, we will copy it into
	// the tex array and push its vertices.
	int ti = 0;
	for (s = ctx->head; s; s = s->next)
	{
		if (s->tri_head == NULL && s->line_head == NULL && s->cond_line_head == NULL)
			continue;

		if (s->spec.tex_obj != NULL)
			dl->flags |= dl_has_tex;

		for (l = s->tri_head; l; l = l->next)
		{
			add_face(M,
				l->data, l->data+10,l->data+20,NULL,
				l->data+6,ti);
		}

		++ti;
	}

	ti = 0;
	for (s = ctx->head; s; s = s->next)
	{
		if (s->tri_head == NULL && s->line_head == NULL && s->cond_line_head == NULL)
			continue;

		if (s->spec.tex_obj != NULL)
			dl->flags |= dl_has_tex;

		for (l = s->line_head; l; l = l->next)
		{
			add_face(M,l->data,l->data+10,NULL,NULL,l->data+6,ti);
		}

		for (l = s->cond_line_head; l; l = l->next)
		{
			add_face(M,l->data,l->data+10,l->data+20,l->data+30,l->data+6,ti);
		}

		++ti;
	}


	finish_faces_and_sort(M);
	add_creases(M);
	find_and_remove_t_junctions(M);
	finish_creases_and_join(M);
	smooth_vertices(M);
	merge_vertices(M);

	int total_vertices, total_indices;
	get_final_mesh_counts(M,&total_vertices,&total_indices);

	id<MTLDevice> device = MetalGPU.device;

	// PERFORMANCE OPTIMIZATION: Use private storage for GPU buffers with staging buffers for CPU writes
	// This eliminates CPU-GPU synchronization overhead and improves cache performance.

	// Create staging buffers (shared) for CPU writes

	NSUInteger vertexBufferSize	= total_vertices * sizeof(float) * VERT_STRIDE;
	NSUInteger indexBufferSize	= total_indices * sizeof(uint32_t);

	id<MTLBuffer> stagingVertexBuffer = [device newBufferWithLength:vertexBufferSize
															options:MTLResourceStorageModeShared];
	stagingVertexBuffer.label = @"Staging vertex buffer";

	id<MTLBuffer> stagingIndexBuffer = [device newBufferWithLength:indexBufferSize
														   options:MTLResourceStorageModeShared];
	stagingIndexBuffer.label = @"Staging index buffer";


	// Create GPU buffers (private) for optimal GPU access

	id<MTLBuffer> vertexBuffer = [device newBufferWithLength:vertexBufferSize
													 options:MTLResourceStorageModePrivate];
	vertexBuffer.label = @"Vertex buffer";

	id<MTLBuffer> indexBuffer = [device newBufferWithLength:indexBufferSize
													options:MTLResourceStorageModePrivate];
	indexBuffer.label = @"Index buffer";

	dl->vertexBuffer = vertexBuffer;
	dl->indexBuffer = indexBuffer;


	// Write data to staging buffers

	volatile float		*vertex_ptr	= (volatile float *)[stagingVertexBuffer contents];
	volatile uint32_t	*index_ptr	= (volatile uint32_t *)[stagingIndexBuffer contents];


	// Grab variable size arrays for the start/offsets of each sub-part of our big pile-o-mesh...
	// the mesher will give us back our tris sorted by texture.

	int * line_start	= (int *) LDrawPoolAllocate(ctx->alloc, sizeof(int) * total_texes);
	int * line_count	= (int *) LDrawPoolAllocate(ctx->alloc, sizeof(int) * total_texes);
	int * cond_line_start = (int *) LDrawPoolAllocate(ctx->alloc, sizeof(int) * total_texes);
	int * cond_line_count = (int *) LDrawPoolAllocate(ctx->alloc, sizeof(int) * total_texes);
	int * tri_start		= (int *) LDrawPoolAllocate(ctx->alloc, sizeof(int) * total_texes);
	int * tri_count		= (int *) LDrawPoolAllocate(ctx->alloc, sizeof(int) * total_texes);
	int * quad_start	= (int *) LDrawPoolAllocate(ctx->alloc, sizeof(int) * total_texes);
	int * quad_count	= (int *) LDrawPoolAllocate(ctx->alloc, sizeof(int) * total_texes);

	write_indexed_mesh(
		M,
		total_vertices,
		vertex_ptr,
		total_indices,
		index_ptr,
		0,
		line_start,
		line_count,
		cond_line_start,
		cond_line_count,
		tri_start,
		tri_count,
		quad_start,
		quad_count);

	// Faces with a transparent color of their own go last, so they can be drawn
	// apart from the others. A mesh with such lines stays whole.
	int *	clear_count		= (int *) LDrawPoolAllocate(ctx->alloc, sizeof(int) * total_texes);
	int		all_clear_count	= 0;
	int		all_tri_count	= 0;
	BOOL	clear_lines		= NO;

	if (dl->flags & dl_has_alpha)
	{
		for (s = ctx->head; s; s = s->next)
		{
			for (l = s->line_head; l; l = l->next)
				clear_lines = clear_lines || hasTransparentColor(l->data);

			for (l = s->cond_line_head; l; l = l->next)
				clear_lines = clear_lines || hasTransparentColor(l->data);
		}

		for (ti = 0; ti < total_texes && clear_lines == NO; ++ti)
		{
			clear_count[ti] = moveTransparentTrianglesLast(vertex_ptr, index_ptr + tri_start[ti], tri_count[ti],
														   ctx->alloc);
			all_clear_count	+= clear_count[ti];
			all_tri_count	+= tri_count[ti];
		}
	}

	// The box around the vertices, to tell where on the screen a highlighted
	// part is.
	const float * vertices = (const float *)vertex_ptr;

	dl->bounds[0] = dl->bounds[1] = dl->bounds[2] = FLT_MAX;
	dl->bounds[3] = dl->bounds[4] = dl->bounds[5] = -FLT_MAX;

	for (int vi = 0; vi < total_vertices; ++vi)
	{
		for (int axis = 0; axis < 3; ++axis)
		{
			float value = vertices[vi * VERT_STRIDE + axis];

			dl->bounds[axis]		= MIN(dl->bounds[axis], value);
			dl->bounds[axis + 3]	= MAX(dl->bounds[axis + 3], value);
		}
	}

	// Wide conditional lines need their control points, so they keep all four
	// indices in a buffer of their own. Below, the index buffer keeps only the
	// ends, for a wireframe.
	int *			cond_quad_start			= (int *) LDrawPoolAllocate(ctx->alloc, sizeof(int) * total_texes);
	int *			cond_quad_count			= (int *) LDrawPoolAllocate(ctx->alloc, sizeof(int) * total_texes);
	int				total_cond_indices		= 0;
	id<MTLBuffer>	stagingCondIndexBuffer	= nil;

	for (ti = 0; ti < total_texes; ++ti)
	{
		cond_quad_start[ti] = total_cond_indices;
		cond_quad_count[ti] = cond_line_count[ti];
		total_cond_indices += cond_line_count[ti];
	}

	if (total_cond_indices > 0)
	{
		NSUInteger condIndexBufferSize = total_cond_indices * sizeof(uint32_t);

		stagingCondIndexBuffer = [device newBufferWithLength:condIndexBufferSize
													 options:MTLResourceStorageModeShared];
		stagingCondIndexBuffer.label = @"Staging conditional line index buffer";

		uint32_t * cond_ptr = (uint32_t *)[stagingCondIndexBuffer contents];

		for (ti = 0; ti < total_texes; ++ti)
		{
			for (int i = 0; i < cond_line_count[ti]; ++i)
				*cond_ptr++ = index_ptr[cond_line_start[ti] + i];
		}

		dl->condIndexBuffer = [device newBufferWithLength:condIndexBufferSize
												  options:MTLResourceStorageModePrivate];
		dl->condIndexBuffer.label = @"Conditional line index buffer";
	}

	if (*cond_line_count > 0) {
		volatile uint32_t * in_ptr = index_ptr + *cond_line_start;
		volatile uint32_t * out_ptr = in_ptr;
		for (int i = 0; i < *cond_line_count; i += 4) {
			*out_ptr++ = *in_ptr++;
			*out_ptr++ = *in_ptr++;
			in_ptr++;
			in_ptr++;
		}
		*cond_line_count /= 2;
	}

	// PERFORMANCE OPTIMIZATION: Copy data from staging buffers to GPU buffers using blit encoder
	// This ensures data is in GPU-optimal memory (private storage) for fast access.
	// Reuse existing blit command queue instead of creating a new one each time.
	if (_blitCommandQueue == nil) {
		_blitCommandQueue = [device newCommandQueue];
		_blitCommandQueue.label = @"Blit Command Queue";
	}

	id<MTLCommandBuffer> copyCommandBuffer = [_blitCommandQueue commandBuffer];
	copyCommandBuffer.label = @"DL Buffer Copy";

	id<MTLBlitCommandEncoder> blitEncoder	= [copyCommandBuffer blitCommandEncoder];
	blitEncoder.label = @"DL Buffer Blit";

	// Copy vertex data from staging to GPU buffer
	[blitEncoder copyFromBuffer:stagingVertexBuffer
				   sourceOffset:0
					   toBuffer:vertexBuffer
			  destinationOffset:0
						   size:vertexBufferSize];

	// Copy index data from staging to GPU buffer
	[blitEncoder copyFromBuffer:stagingIndexBuffer
				   sourceOffset:0
					   toBuffer:indexBuffer
			  destinationOffset:0
						   size:indexBufferSize];

	if (stagingCondIndexBuffer != nil)
		[blitEncoder copyFromBuffer:stagingCondIndexBuffer
					   sourceOffset:0
						   toBuffer:dl->condIndexBuffer
				  destinationOffset:0
							   size:stagingCondIndexBuffer.length];

	[blitEncoder endEncoding];
	[copyCommandBuffer commit];
	[copyCommandBuffer waitUntilCompleted];

	if (total_texes == 1 && (dl->flags & dl_has_tex) == 0 && LDrawRowMeshFits(vertices, total_vertices))
	{
		dl->rowBuffers[0] = stagingVertexBuffer;
		dl->rowBuffers[1] = stagingIndexBuffer;
		dl->rowBuffers[2] = stagingCondIndexBuffer;
	}

	// Other staging buffers will be released when they go out of scope

	ti = 0;

	for (s = ctx->head; s; s = s->next)
	{
		if (s->tri_head == NULL && s->line_head == NULL && s->cond_line_head == NULL)
			continue;

		memcpy((void*)&cur_tex->spec, (void*)&s->spec, sizeof(struct LDrawTextureSpec));

		cur_tex->line_off			= line_start[ti];
		cur_tex->cond_line_off		= cond_line_start[ti];
		cur_tex->tri_off			= tri_start[ti];
		cur_tex->line_count			= line_count[ti];
		cur_tex->cond_line_count	= cond_line_count[ti];
		cur_tex->cond_quad_off		= cond_quad_start[ti];
		cur_tex->cond_quad_count	= cond_quad_count[ti];
		cur_tex->tri_count			= tri_count[ti];

		++ti;
		++cur_tex;
	}

	if (all_clear_count > 0 && all_clear_count < all_tri_count)
	{
		dl->solid = newPartOfDL(dl, clear_count, NO);
		dl->clear = newPartOfDL(dl, clear_count, YES);
	}

	destroy_mesh(M);

	#if WANT_STATS
	dl->vrt_count = total_vertices;
	dl->idx_count = total_indices;
	#endif

	// Release the BDP that contains all of the build-related junk.
	LDrawPoolDestroy(ctx->alloc);

	#if TIME_SMOOTHING
	NSTimeInterval endTime = [NSDate timeIntervalSinceReferenceDate];
	#if WANT_STATS
	printf("Optimize took %f seconds for %d indices, %d vertices.\n", endTime - startTime, dl->idx_count,
		   dl->vrt_count);
	#else
	printf("Optimize took %f seconds.\n",  endTime - startTime);
	#endif
	#endif

	return dl;
#else
	int total_texes = 0;
	int total_vertices = 0;

	struct LDrawDLBuilderVertexLink * l;
	struct LDrawDLBuilderPerTex * s;

	// Count up the total vertices we will need, for buffer space, as well
	// as the total distinct non-empty textures.
	for (s = ctx->head; s; s = s->next)
	{
		if (s->tri_head || s->line_head)
			++total_texes;
		for (l = s->tri_head; l; l = l->next)
			total_vertices += l->vcount;
		for (l = s->line_head; l; l = l->next)
			total_vertices += l->vcount;
	}

	// No non-empty textures?  Bail out early - nuke our
	// context and get out.  Client code knows we get NO DL, rather than
	// an empty one.
	if (total_texes == 0)
	{
		LDrawPoolDestroy(ctx->alloc);
		return NULL;
	}

	// Malloc DL structure with extra storage for variable-sized tex array.
	size_t dl_size = sizeof(struct LDrawDL) + sizeof(struct LDrawDLPerTex) * total_texes;
	struct LDrawDL * dl = (struct LDrawDL *) malloc(dl_size);

	// All per-session linked list ptrs start null.
	dl->next_dl = NULL;
	dl->instance_head = NULL;
	dl->instance_tail = NULL;
	dl->instance_count = 0;
	dl->deferred_count = 0;
	dl->bounds[0] = 1.0f;		// unknown
	dl->bounds[3] = 0.0f;
	dl->solid = NULL;
	dl->clear = NULL;

	dl->tex_count = total_texes;

	#if WANT_STATS
	dl->vrt_count = total_vertices;
	#endif

	// Generate and map a buffer for our mesh data.
	// PERFORMANCE OPTIMIZATION: Use private storage for GPU buffers with staging buffers for CPU writes

	id<MTLDevice> device		= MetalGPU.device;
	NSUInteger vertexBufferSize	= total_vertices * sizeof(float) * VERT_STRIDE;

	// Create staging buffer (shared) for CPU writes
	id<MTLBuffer> stagingVertexBuffer = [device newBufferWithLength:vertexBufferSize
															options:MTLResourceStorageModeShared];
	stagingVertexBuffer.label = @"Staging vertex buffer";

	// Create GPU buffer (private) for optimal GPU access
	id<MTLBuffer> vertexBuffer = [device newBufferWithLength:vertexBufferSize
													 options:MTLResourceStorageModePrivate];
	vertexBuffer.label = @"Vertex buffer";

	dl->vertexBuffer = vertexBuffer;

	// Write data to staging buffer

	volatile float * buf_ptr = (volatile float *)[stagingVertexBuffer contents];

	int cur_v = 0;
	struct LDrawDLPerTex * cur_tex = dl->texes;
	dl->flags = ctx->flags;

	// Now: walk our building textures - for each non-empty one, we will copy it into
	// the tex array and push its vertices.
	for (s = ctx->head; s; s = s->next)
	{
		if (s->tri_head == NULL && s->line_head == NULL)
			continue;
		if (s->spec.tex_obj != NULL)
			dl->flags |= dl_has_tex;
		memcpy(&cur_tex->spec, &s->spec, sizeof(struct LDrawTextureSpec));
		cur_tex->line_off = cur_v;
		cur_tex->line_count = 0;

		// These loops copy the actual geometry (in linked lists of data) into the buffer.

		for (l = s->line_head; l; l = l->next)
		{
			memcpy(buf_ptr,l->data,VERT_STRIDE * sizeof(float) * l->vcount);
			cur_tex->line_count += l->vcount;
			cur_v += l->vcount;
			buf_ptr += (VERT_STRIDE * l->vcount);
		}

		cur_tex->tri_off = cur_v;
		cur_tex->tri_count = 0;

		for (l = s->tri_head; l; l = l->next)
		{
			memcpy(buf_ptr,l->data,VERT_STRIDE * sizeof(float) * l->vcount);
			cur_tex->tri_count += l->vcount;
			cur_v += l->vcount;
			buf_ptr += (VERT_STRIDE * l->vcount);
		}

		++cur_tex;
	}

	// PERFORMANCE OPTIMIZATION: Copy data from staging buffer to GPU buffer using blit encoder
	// This ensures data is in GPU-optimal memory (private storage) for fast access.
	// Reuse existing blit command queue instead of creating a new one each time.
	if (_blitCommandQueue == nil) {
		_blitCommandQueue = [device newCommandQueue];
		_blitCommandQueue.label = @"Blit Command Queue";
	}

	id<MTLCommandBuffer> copyCommandBuffer = [_blitCommandQueue commandBuffer];
	copyCommandBuffer.label = @"DL Buffer Copy";

	id<MTLBlitCommandEncoder> blitEncoder	= [copyCommandBuffer blitCommandEncoder];
	blitEncoder.label = @"DL Buffer Blit";

	// Copy vertex data from staging to GPU buffer
	[blitEncoder copyFromBuffer:stagingVertexBuffer
				   sourceOffset:0
					   toBuffer:vertexBuffer
			  destinationOffset:0
						   size:vertexBufferSize];

	[blitEncoder endEncoding];
	[copyCommandBuffer commit];
	[copyCommandBuffer waitUntilCompleted];

	// Staging buffer will be released when it goes out of scope

	// Release the BDP that contains all of the build-related junk.
	LDrawPoolDestroy(ctx->alloc);

	return dl;

#endif
} // end LDrawDLBuilderFinish



//========== LDrawDLCreateRow ====================================================
//
// Purpose:	Makes one DL of a row of pieces, each stretched between its two ends.
//			NULL when a piece cannot be part of a row.
//
// Notes:	The buffers stay in shared memory: a hose being bent makes a new row
//			for each frame, and must not wait for a copy.
//
//================================================================================
struct LDrawDL * LDrawDLCreateRow(const struct LDrawRowPiece * pieces, NSUInteger count)
{
#if WANT_SMOOTH
	NSUInteger	vertex_count	= 0;
	NSUInteger	index_count		= 0;
	NSUInteger	cond_count		= 0;

	for (NSUInteger i = 0; i < count; ++i)
	{
		const struct LDrawDL * piece = (const struct LDrawDL *)pieces[i].mesh;

		if (piece == NULL || piece->rowBuffers[0] == nil || piece->solid != NULL)
			return NULL;

		vertex_count	+= piece->rowBuffers[0].length / (sizeof(float) * VERT_STRIDE);
		index_count		+= piece->rowBuffers[1].length / sizeof(uint32_t);
		cond_count		+= piece->rowBuffers[2].length / sizeof(uint32_t);
	}
	if (vertex_count == 0 || index_count == 0 || vertex_count > UINT32_MAX)
		return NULL;

	id<MTLDevice>			device	= MetalGPU.device;
	MTLResourceOptions		shared	= MTLResourceStorageModeShared;
	size_t					size	= sizeof(struct LDrawDL) + sizeof(struct LDrawDLPerTex);
	struct LDrawDL *		dl		= (struct LDrawDL *) calloc(1, size);
	struct LDrawDLPerTex *	tex		= dl->texes;

	dl->tex_count			= 1;
	dl->vertexBuffer		= [device newBufferWithLength:vertex_count * VERT_STRIDE * sizeof(float) options:shared];
	dl->vertexBuffer.label	= @"Row vertex buffer";
	dl->indexBuffer			= [device newBufferWithLength:index_count * sizeof(uint32_t) options:shared];
	dl->indexBuffer.label	= @"Row index buffer";

	if (cond_count > 0)
	{
		dl->condIndexBuffer			= [device newBufferWithLength:cond_count * sizeof(uint32_t) options:shared];
		dl->condIndexBuffer.label	= @"Row conditional line index buffer";
	}
	memcpy((void *)&tex->spec, (const void *)&((const struct LDrawDL *)pieces[0].mesh)->texes[0].spec,
		   sizeof(struct LDrawTextureSpec));

	// The vertices, and the box around them.
	float *		vertices	= (float *)dl->vertexBuffer.contents;
	uint32_t *	indices		= (uint32_t *)dl->indexBuffer.contents;
	uint32_t	base		= 0;

	for (NSUInteger i = 0; i < count; ++i)
	{
		const struct LDrawDL *	piece		= (const struct LDrawDL *)pieces[i].mesh;
		int						piece_count	= (int)(piece->rowBuffers[0].length / (sizeof(float) * VERT_STRIDE));

		dl->flags |= piece->flags & ~dl_needs_destroy;
		LDrawRowMeshPlaceVertices((const float *)piece->rowBuffers[0].contents, piece_count, pieces[i].ends,
								  vertices + base * VERT_STRIDE);
		base += piece_count;
	}

	dl->bounds[0] = dl->bounds[1] = dl->bounds[2] = FLT_MAX;
	dl->bounds[3] = dl->bounds[4] = dl->bounds[5] = -FLT_MAX;

	for (uint32_t vi = 0; vi < base; ++vi)
	{
		for (int axis = 0; axis < 3; ++axis)
		{
			float value = vertices[vi * VERT_STRIDE + axis];

			dl->bounds[axis]		= MIN(dl->bounds[axis], value);
			dl->bounds[axis + 3]	= MAX(dl->bounds[axis + 3], value);
		}
	}

	// Triangles, lines and the ends of conditional lines follow one another in one buffer. The last kind, with the
	// control points, has a buffer of its own.
	uint32_t made = 0;

	for (int kind = 0; kind < 4; ++kind)
	{
		uint32_t *	to		= (kind == 3) ? (uint32_t *)dl->condIndexBuffer.contents : indices;
		uint32_t	start	= (kind == 3) ? 0 : made;

		made	= start;
		base	= 0;

		for (NSUInteger i = 0; i < count && to != NULL; ++i)
		{
			const struct LDrawDL *		piece	= (const struct LDrawDL *)pieces[i].mesh;
			const struct LDrawDLPerTex * from	= piece->texes;
			const float *				places	= (const float *)piece->rowBuffers[0].contents;
			const uint32_t *			lists	= (const uint32_t *)piece->rowBuffers[(kind == 3) ? 2 : 1].contents;
			uint32_t					offs[4]	= { from->tri_off, from->line_off, from->cond_line_off,
													from->cond_quad_off };
			uint32_t					nums[4]	= { from->tri_count, from->line_count, from->cond_line_count,
													from->cond_quad_count };
			static const int			corners[4] = { 3, 2, 2, 4 };

			if (nums[kind] > 0)
				made += LDrawRowMeshCopyIndices(places, lists + offs[kind], (int)nums[kind], corners[kind],
												pieces[i].ends, base, to + made);

			base += (uint32_t)(piece->rowBuffers[0].length / (sizeof(float) * VERT_STRIDE));
		}

		uint32_t kind_count = made - start;

		switch (kind)
		{
			case 0:	tex->tri_off		= start;	tex->tri_count			= kind_count;	break;
			case 1:	tex->line_off		= start;	tex->line_count			= kind_count;	break;
			case 2:	tex->cond_line_off	= start;	tex->cond_line_count	= kind_count;	break;
			case 3:	tex->cond_quad_off	= start;	tex->cond_quad_count	= kind_count;	break;
		}
	}
	return dl;
#else
	return NULL;
#endif

} // end LDrawDLCreateRow


//========== LDrawDLDestroy ======================================================
//
// Purpose: free a display list - release GL and system memory.
//
//================================================================================
void LDrawDLDestroy(struct LDrawDL * dl)
{
	if (dl->instance_head != NULL || dl->deferred_count > 0)
	{
		// Special case: if our DL is destroyed WHILE a session is using it for
		// deferred drawing, we do NOT destroy it - we mark it for destruction
		// later and the session nukes it.  This is needed for the case where
		// client code creates a DL, draws it, and immediately destroys it, as
		// a silly way to get 'immediate' drawing.  In this case, the session
		// may have intentionally deferred the DL, for instancing or for the
		// transparent or ghost pass.
		dl->flags |= dl_needs_destroy;
		return;
	}
	// Make sure that no instances from a session are queued to this list; if we
	// are in Q and run now, we'll cause seg faults later.  This assert hits
	// when: (1) we build a temp DL and don't mark it as temp or (2) we for some
	// reason inval a DL mid-draw, which is usually a sign of coding error.
	assert(dl->instance_head == NULL);

	if (dl->solid)
		LDrawDLDestroy(dl->solid);
	if (dl->clear)
		LDrawDLDestroy(dl->clear);

	// free() does not release the buffers.
	dl->vertexBuffer = nil;
#if WANT_SMOOTH
	dl->indexBuffer = nil;
	dl->condIndexBuffer = nil;
	dl->rowBuffers[0] = dl->rowBuffers[1] = dl->rowBuffers[2] = nil;
#endif

	free(dl);

} // end LDrawDLDestroy


// MARK: - Display list mesh accumulation APIs -


// MARK: - Session/drawing APIs -


//========== LDrawDLSessionCreate ================================================
//
// Purpose:	Create a new drawing session.  Drawing sessions sit entirely in a BDP
//			for speed - most of our linked lists are just NULL.
//
//================================================================================
struct LDrawDLSession * LDrawDLSessionCreate(const float model_view[16])
{
	struct LDrawPool * alloc = LDrawPoolCreate();
	struct LDrawDLSession * session = (struct LDrawDLSession *) LDrawPoolAllocate(alloc,sizeof(struct LDrawDLSession));
	session->alloc = alloc;
	session->dl_head = NULL;
	session->dl_count = 0;
	session->total_instance_count = 0;
	session->sorted_head = NULL;
	session->ghost_head = NULL;
	session->faded_head = NULL;
	session->faded_count = 0;
	session->sort_count = 0;
	#if WANT_STATS
	memset(&session->stats,0,sizeof(session->stats));
	#endif
	memcpy(session->model_view,model_view,sizeof(float)*16);
	memset(&session->wide_lines, 0, sizeof(session->wide_lines));
	session->view_reach = simd_make_float2(0.0f, 0.0f);
	session->highlight_head = NULL;
	session->highlight_list = NULL;
	session->prepare_lists = nil;
	session->transparent_bias = NO;
	session->facing_pipeline = nil;
	session->face_pipeline = nil;
	session->inst_ring = inst_ring_last;
	// each session picks up a new buffer in the ring of instance buffers.
	inst_ring_last = (inst_ring_last+1)%INST_RING_BUFFER_COUNT;
	return session;
} // end LDrawDLSessionCreate


//========== LDrawDLSessionSetWideLines ==========================================
//
// Purpose:	Draws the session's edge and conditional lines as quads, so they
//			can be wider than a pixel. A nil line pipeline goes back to edge
//			lines a pixel wide and no conditional lines.
//
// Notes:	Call it before anything is drawn: a textured part draws its faces
//			at once, and they need the face depth bias.
//
//================================================================================
void LDrawDLSessionSetWideLines(id<MTLRenderCommandEncoder>		renderEncoder,
								struct LDrawDLSession *			session,
								const struct LDrawDLWideLines *	lines)
{
	session->wide_lines = *lines;

	#if WANT_SMOOTH
	if (lines->line_pipeline)
		setFaceDepthBias(renderEncoder, session);
	#endif

} // end LDrawDLSessionSetWideLines


//========== LDrawDLSessionSetPrepareTransparentLists ============================
//
// Purpose:	Has the session put its transparent parts into the per-pixel lists
//			prepare gets ready. Without it, or when it returns NO, they are
//			sorted and blended one at a time.
//
// Notes:	The block must stay alive until the session is destroyed.
//
//================================================================================
void LDrawDLSessionSetPrepareTransparentLists(struct LDrawDLSession *			session,
											  LDrawDLPrepareTransparentLists	prepare)
{
	session->prepare_lists = prepare;

} // end LDrawDLSessionSetPrepareTransparentLists


//========== LDrawDLSessionSetFacingPipelines ====================================
//
// Purpose:	Has transparent parts blended without the lists draw their faces
//			in two passes by which way they face, through facing, and put
//			face back after. Without them a part's faces blend in the order
//			its mesh has them.
//
//================================================================================
void LDrawDLSessionSetFacingPipelines(struct LDrawDLSession *		session,
									  id<MTLRenderPipelineState>	facing,
									  id<MTLRenderPipelineState>	face)
{
	session->facing_pipeline	= facing;
	session->face_pipeline		= face;

} // end LDrawDLSessionSetFacingPipelines


//========== LDrawDLSessionSetOpaquePipeline =====================================
//
// Purpose:	Has the opaque parts drawn through this pipeline, which blends
//			nothing, so a tile-based GPU shades only their nearest faces.
//
//================================================================================
void LDrawDLSessionSetOpaquePipeline(struct LDrawDLSession *		session,
									 id<MTLRenderPipelineState>		opaque)
{
	session->opaque_pipeline = opaque;

} // end LDrawDLSessionSetOpaquePipeline


//========== LDrawDLSessionSetView ===============================================
//
// Purpose:	Has the instanced parts and ghosts with nothing in view left out.
//
//================================================================================
void LDrawDLSessionSetView(struct LDrawDLSession *	session,
						   const float				view_projection[16],
						   vector_float2			reach)
{
	memcpy(session->view_projection, view_projection, sizeof(float) * 16);
	session->view_reach = reach;

} // end LDrawDLSessionSetView


//========== LDrawDLSessionSetGhostDepthPipelines ================================
//
// Purpose:	Has the ghosts' depth prepass without the lists drawn through
//			these, which draw only depth and stencil.
//
//================================================================================
void LDrawDLSessionSetGhostDepthPipelines(struct LDrawDLSession *		session,
										  id<MTLRenderPipelineState>	face,
										  id<MTLRenderPipelineState>	wideLine)
{
	session->ghost_depth_pipeline			= face;
	session->ghost_depth_wide_line_pipeline	= wideLine;

} // end LDrawDLSessionSetGhostDepthPipelines


//========== LDrawDLSessionSetHighlightList ======================================
//
// Purpose:	Has the session hand over its highlighted DLs as it finishes.
//
//================================================================================
void LDrawDLSessionSetHighlightList(struct LDrawDLSession *			session,
									struct LDrawDLHighlightList **	list)
{
	session->highlight_list = list;
	if (list)
		*list = NULL;

} // end LDrawDLSessionSetHighlightList


//========== LDrawDLSessionDrawAndDestroy ========================================
//
// Purpose:	Draw any DLs that were deferred during drawing, then nuke the
//			session object.
//
//================================================================================
void LDrawDLSessionDrawAndDestroy(id<MTLRenderCommandEncoder> renderEncoder, struct LDrawDLSession * session)
{
	struct LDrawDLInstance * inst;
	struct LDrawDL * dl;

	// DLs their owner destroyed while they were queued. The segments, the
	// transparent pass and the ghost pass still read them, so they go last.
	struct LDrawDL * doomed_head = NULL;

	// INSTANCED DRAWING CASE

	// Only with a face pipeline to put back: the passes after need blending.
	BOOL opaqueSwitched = (session->dl_head && session->opaque_pipeline && session->face_pipeline);

	if (opaqueSwitched)
		[renderEncoder setRenderPipelineState:session->opaque_pipeline];

	if (session->dl_head)
	{
		// Build a var-sized array of segments to record our instances for hardware instancing.  We may not need it for
		// every DL but that's okay.  We need twice the space because each DL can have both wireframe and non-wireframe
		// instances that need to be drawn separately.
		size_t segmentsSize = sizeof(struct LDrawDLSegment) * session->dl_count * 2;
		struct LDrawDLSegment * segments = (struct LDrawDLSegment *) LDrawPoolAllocate(session->alloc, segmentsSize);
		struct LDrawDLSegment * cur_segment = segments;

		// Get or create an instance buffer of appropriate size
		NSUInteger requiredSize = session->total_instance_count * InstanceInputStructSize;
		id<MTLBuffer> stagingInstanceBuffer = getInstanceBuffer(requiredSize, session->inst_ring);
		id<MTLBuffer> gpuInstanceBuffer = inst_vbo_ring[session->inst_ring];

		// Map our staging instance buffer so we can write instancing data.
		float * inst_base = (float *) [stagingInstanceBuffer contents];
		float * inst_data = inst_base;
		int 	inst_count = 0;
		int		inst_remain = INST_MAX_COUNT;

		// Main loop 1: we will walk every instanced DL and either accumulate its instances (for hardware instancing)
		// or just draw now (for immediate instancing).
		while (session->dl_head)
		{
			dl = session->dl_head;

			if (dl->instance_count >= INST_CUTOFF && inst_remain >= dl->instance_count)
			{
				// If we have capacity for hw instancing and this DL is used enough, create a segment record and fill it
				// out.

				#if WANT_STATS
					session->stats.num_btch_ins++;
					session->stats.num_inst_ins += (dl->instance_count);
					session->stats.num_vert_ins += (dl->instance_count * dl->vrt_count);
					session->stats.num_work_ins += dl->vrt_count;
				#endif

				writeHardwareInstanceData(session, cur_segment, dl, inst_base, inst_data, NO);
				inst_count += cur_segment->inst_count;
				inst_data += InstanceInputLength * cur_segment->inst_count;
				if (cur_segment->inst_count > 0) ++cur_segment;

				writeHardwareInstanceData(session, cur_segment, dl, inst_base, inst_data, YES);
				inst_count += cur_segment->inst_count;
				inst_data += InstanceInputLength * cur_segment->inst_count;
				if (cur_segment->inst_count > 0) ++cur_segment;

				// Those out of view count too, so the same DLs are instanced whatever is in view.
				inst_remain -= dl->instance_count;
			}
			else
			{
				#if WANT_STATS
					session->stats.num_btch_att++;
					session->stats.num_inst_att += (dl->instance_count);
					session->stats.num_vert_att += (dl->instance_count * dl->vrt_count);
					session->stats.num_work_att += dl->vrt_count;
				#endif

				// Immediate mode instancing - we draw now!  So bind up the mesh of this DL.
				[renderEncoder setVertexBuffer:dl->vertexBuffer offset:0 atIndex:BufferIndexInstanceInvariantData];

				// Now walk the instance list...push instance data as set of bytes (which is faster than setting a real
				// buffer) and draw.
				for (inst = dl->instance_head; inst; inst = inst->next)
				{
					struct InstanceInput instData;
					setInstanceTransform(&instData, inst->transform);
					copy_vec4((float *)&instData.color_current, inst->color);
					copy_vec4((float *)&instData.color_complement, inst->comp);
					copy_vec4((float *)&instData.mark, inst->mark);

					[renderEncoder setVertexBytes:&instData
										   length:sizeof(instData)
										  atIndex:BufferIndexPerInstanceData];

					struct LDrawDLPerTex * tptr = dl->texes;

					setup_tex_spec(NULL, session, renderEncoder);

					#if WANT_SMOOTH
					drawLines(renderEncoder, session, dl, tptr, 1);

					if (tptr->tri_count)
						[renderEncoder drawIndexedPrimitives:MTLPrimitiveTypeTriangle
												  indexCount:tptr->tri_count
												   indexType:MTLIndexTypeUInt32
												 indexBuffer:dl->indexBuffer
										   indexBufferOffset:tptr->tri_off * sizeof(uint32_t)
											   instanceCount:1];
					#else
					if (tptr->line_count)
						[renderEncoder drawPrimitives:MTLPrimitiveTypeLine
										  vertexStart:tptr->line_off
										  vertexCount:tptr->line_count];

					if (tptr->tri_count)
						[renderEncoder drawPrimitives:MTLPrimitiveTypeTriangle
										  vertexStart:tptr->tri_off
										  vertexCount:tptr->tri_count];
					#endif
				}
			}

			dl->instance_head = dl->instance_tail = NULL;
			dl->instance_count = 0;
			// Bug fix: bump the list head FIRST (pop front) before we blow things up, lest we use freed memory.
			session->dl_head = dl->next_dl;
			// One the transparent or ghost pass still draws waits for it.
			if ((dl->flags & dl_needs_destroy) && dl->deferred_count == 0)
			{
				dl->next_dl = doomed_head;
				doomed_head = dl;
			}
			else
			{
				dl->next_dl = NULL;
			}
		}

		// PERFORMANCE OPTIMIZATION: Copy data from staging buffer to GPU buffer using blit encoder
		// This ensures data is in GPU-optimal memory (private storage) for fast access.
		// Note: We use a separate command buffer because we can't create a blit encoder
		// while a render encoder is active.

		if (inst_count > 0)
		{
			// Create blit command queue if needed (reused across frames)
			if (_blitCommandQueue == nil)
			{
				_blitCommandQueue = [MetalGPU.device newCommandQueue];
				_blitCommandQueue.label = @"Blit Command Queue";
			}

			id<MTLCommandBuffer> blitCommandBuffer = [_blitCommandQueue commandBuffer];
			blitCommandBuffer.label = @"Instance Buffer Copy";

			id<MTLBlitCommandEncoder> blitEncoder = [blitCommandBuffer blitCommandEncoder];
			blitEncoder.label = @"Instance Buffer Blit";

			[blitEncoder copyFromBuffer:stagingInstanceBuffer
						   sourceOffset:0
							   toBuffer:gpuInstanceBuffer
					  destinationOffset:0
								   size:inst_count * InstanceInputStructSize];

			[blitEncoder endEncoding];
			[blitCommandBuffer commit];
			[blitCommandBuffer waitUntilCompleted];
		}

		// Hardware instancing

		if (segments != cur_segment)
		{
			// Main loop 2 over DLs - for each DL that had hw-instances we built a segment
			// in our array.  Bind the DL itself, as well as the instance pointers, and do an instanced-draw.

			setup_tex_spec(NULL, session, renderEncoder);

			[renderEncoder setVertexBuffer:gpuInstanceBuffer offset:0 atIndex:BufferIndexPerInstanceData];

			struct LDrawDLSegment * s;
			for (s = segments; s < cur_segment; ++s)
			{
				[renderEncoder setVertexBuffer:s->vertexBuffer offset:0 atIndex:BufferIndexInstanceInvariantData];
				[renderEncoder setVertexBufferOffset:(NSUInteger)s->inst_base atIndex:BufferIndexPerInstanceData];

				#if WANT_SMOOTH
				// Wide lines are drawn after every segment's faces, below.
				if (s->dl->line_count && (s->is_wireframe
										  || (session->wide_lines.line_pipeline == nil
											  && session->wide_lines.hidden == 0)))
					[renderEncoder drawIndexedPrimitives:MTLPrimitiveTypeLine
											  indexCount:s->dl->line_count
											   indexType:MTLIndexTypeUInt32
											 indexBuffer:s->indexBuffer
									   indexBufferOffset:s->dl->line_off * sizeof(uint32_t)
										   instanceCount:s->inst_count];

				if (s->dl->cond_line_count && s->is_wireframe)
					[renderEncoder drawIndexedPrimitives:MTLPrimitiveTypeLine
											  indexCount:s->dl->cond_line_count
											   indexType:MTLIndexTypeUInt32
											 indexBuffer:s->indexBuffer
									   indexBufferOffset:s->dl->cond_line_off * sizeof(uint32_t)
										   instanceCount:s->inst_count];

				if (s->dl->tri_count && !s->is_wireframe)
					[renderEncoder drawIndexedPrimitives:MTLPrimitiveTypeTriangle
											  indexCount:s->dl->tri_count
											   indexType:MTLIndexTypeUInt32
											 indexBuffer:s->indexBuffer
									   indexBufferOffset:s->dl->tri_off * sizeof(uint32_t)
										   instanceCount:s->inst_count];
				#else
				if (s->dl->line_count)
				   [renderEncoder drawPrimitives:MTLPrimitiveTypeLine
									 vertexStart:s->dl->line_off
									 vertexCount:s->dl->line_count
								   instanceCount:s->inst_count];

				if (s->dl->tri_count)
					[renderEncoder drawPrimitives:MTLPrimitiveTypeTriangle
									  vertexStart:s->dl->tri_off
									  vertexCount:s->dl->tri_count
									instanceCount:s->inst_count];
				#endif
			}

			#if WANT_SMOOTH
			// One switch to the line pipeline for all of them. A wireframe
			// keeps its thin lines.
			if (session->wide_lines.line_pipeline)
			{
				beginWideLines(renderEncoder, session);

				for (s = segments; s < cur_segment; ++s)
				{
					if (s->is_wireframe)
						continue;

					[renderEncoder setVertexBuffer:s->vertexBuffer offset:0 atIndex:BufferIndexInstanceInvariantData];
					[renderEncoder setVertexBufferOffset:(NSUInteger)s->inst_base atIndex:BufferIndexPerInstanceData];

					drawWideLines(renderEncoder, session, s->indexBuffer, s->condIndexBuffer, s->dl, s->inst_count);
				}

				endWideLines(renderEncoder, session);
			}
			#endif
		}
	}

	if (opaqueSwitched)
		[renderEncoder setRenderPipelineState:session->face_pipeline];

	// MAIN LOOP 3: transparent and ghosted parts. A transparent part may be in
	// front of a ghost or behind it, and blends in its place. With lists,
	// ghosts go in between filling them and blending them.

	// Ghosts in a transparent color come after the other ghosts, so a ghost in
	// front hides them as it hides other ghosts, and they do not hide the
	// ghosts behind them.

	struct LDrawDLSortedInstanceLink *	l;
	struct LDrawDLSortedInstanceLink *	sorted		= NULL;		// the transparent parts
	struct LDrawDLSortedInstanceLink *	sortedAll	= NULL;		// and the faded ghosts
	int									sortedCount	= 0;
	int									allCount	= 0;
	struct LDrawDLTransparentLists		lists;
	BOOL								hasLists	= NO;

	if (session->sorted_head || session->faded_head)
	{
		hasLists = session->prepare_lists && session->prepare_lists(&lists);

		if (hasLists == NO)
		{
			sorted		= sortedTransparentParts(session, NO, &sortedCount);
			sortedAll	= session->faded_head ? sortedTransparentParts(session, YES, &allCount) : sorted;
			allCount	= session->faded_head ? allCount : sortedCount;
		}
	}

	if (hasLists)
		fillTransparentLists(renderEncoder, session, &lists, session->sorted_head, YES);

	if (session->ghost_head)
		drawGhosts(renderEncoder, session, hasLists ? &lists : NULL, sorted, sortedCount);

	if (hasLists && session->faded_head)
		fillTransparentLists(renderEncoder, session, &lists, session->faded_head, NO);

	// What drawGhosts left: the transparent faces in front of the ghosts and
	// where there is no ghost.
	if (sortedAll)
		drawTransparentSorted(renderEncoder, session, sortedAll, allCount, transparentDepthState(), NO);

	if (hasLists)
		resolveTransparentLists(renderEncoder, &lists);

	for (l = session->sorted_head; l; l = l->next)
		endDeferredUse(l->dl, &doomed_head);

	for (l = session->faded_head; l; l = l->next)
		endDeferredUse(l->dl, &doomed_head);

	for (l = session->ghost_head; l; l = l->next)
		endDeferredUse(l->dl, &doomed_head);

	// The highlighted DLs go to the list, which keeps them alive.
	if (session->highlight_head)
	{
		struct LDrawDLHighlightLink *	h;
		int								count	= 0;

		for (h = session->highlight_head; h; h = h->next)
			++count;

		struct LDrawDLHighlightList * list = malloc(sizeof(struct LDrawDLHighlightList)
													+ sizeof(struct LDrawDLHighlightItem) * count);

		list->count = 0;
		for (h = session->highlight_head; h; h = h->next)
			list->items[list->count++] = h->item;

		*session->highlight_list = list;
	}

	destroyDoomed(doomed_head);

	#if WANT_STATS
		printf("Immediate drawing: %d batches, %d vertices.\n", session->stats.num_btch_imm,
			   session->stats.num_vert_imm);
		printf("Sorted drawing: %d batches, %d vertices.\n",session->stats.num_btch_srt, session->stats.num_vert_srt);
		printf("Attribute instancing: %d batches, %d instances, %d (%d) vertices.\n", session->stats.num_btch_att,
			   session->stats.num_inst_att, session->stats.num_work_att, session->stats.num_vert_att);
		printf("Hardware instancing: %d batches, %d instances, %d (%d) vertices.\n", session->stats.num_btch_ins,
			   session->stats.num_inst_ins, session->stats.num_work_ins, session->stats.num_vert_ins);
		printf("Working set estimate (MB): %zd\n",
					(session->stats.num_vert_srt +
					 session->stats.num_vert_imm +
					 session->stats.num_work_ins +
					 session->stats.num_work_att) * VERT_STRIDE * sizeof(float) / (1024 * 1024));
	#endif

	// What is drawn after the session, such as drag handles, has no bias.
	if (session->wide_lines.line_pipeline)
		[renderEncoder setDepthBias:0.0f slopeScale:0.0f clamp:0.0f];

	// Finally done - all allocations for session (including our own obj) come from a BDP, so cleanup is quick.
	// Instance buffer remains to be reused.
	// DLs themselves live on beyond session.
	LDrawPoolDestroy(session->alloc);

} // end LDrawDLSessionDrawAndDestroy


//========== LDrawDLDraw =========================================================
//
// Purpose:	Draw a DL, or save it for later drawing.
//
// Notes:	This routine takes all of the current 'state' and draws or records
//			an instance.
//
//			Passing is_wire_frame as true will FORCE immediate drawing and disable
//			all of the instancing/sorting stuff.
//
// Parameters:
//          - ghost_id = non-zero when this DL belongs to a ghost.  Which ghost
//			does not matter here: drawGhosts draws them all as one.
//			- ghost_alpha = scales the alpha of every fragment the DL produces,
//			baked-in mesh colors included.  1 for everything that is not a ghost.
//			- mark = red, green, blue and an LDrawRenderMarkStyle, for a part that
//			breaks the parts limit.  All zeros for no mark.
//
//================================================================================
void LDrawDLDraw(id<MTLRenderCommandEncoder>	renderEncoder,
				 struct LDrawDLSession *		session,
				 struct LDrawDL *				dl,
				 struct LDrawTextureSpec *		spec,
				 const float 					cur_color[4],
				 const float 					cmp_color[4],
				 const float					transform[16],
				 BOOL							is_wire_frame,
				 int							ghost_id,
				 float							ghost_alpha,
				 const float					mark[4])
{
	// A ghost gets its own pass: it is drawn like an ordinary part and blended
	// as a whole, so its interior does not show through the way a transparent
	// brick's does. Wireframe wins, since that is the selection cue -- and it
	// draws at full strength, because a faint cue is no cue.
	//
	// A ghost in a transparent color goes with the transparent parts instead,
	// fainter. In the ghost pass it would hide the ghosts behind it, and look
	// like a solid part.
	if (ghost_id != 0 && !is_wire_frame)
	{
		// A ghost with nothing in view is left out, as the instanced parts are.
		// Each ghost is drawn twice, so it costs more than they do.
		if (isOutOfView(session, dl, transform))
			return;

		BOOL transparentColor =		(dl->flags & dl_has_meta)
								&&	(	LDrawRenderColorIsTranslucent(cur_color[3])
									 ||	LDrawRenderColorIsTranslucent(cmp_color[3]));

		saveForDeferredDraw(session, dl, spec, cur_color, cmp_color, transform,
							transparentColor ? DeferredFaded : DeferredGhost, ghost_alpha, mark);
		return;
	}

	if (!is_wire_frame)
	{
		int meta_alpha = LDrawRenderColorIsTranslucent(cur_color[3]) || LDrawRenderColorIsTranslucent(cmp_color[3]);
		int want_sort = (dl->flags & dl_has_alpha) || ((dl->flags & dl_has_meta) && meta_alpha);
		if (want_sort)
		{
			// Sort case.  We want sort if:
			// 1. There is alpha baked into our meshes permanently or
			// 2. Our mesh uses meta colors and the current meta colors have alpha.
			// In a solid color, only the faces with alpha baked in are sorted. The rest draws as a solid part.

			BOOL splits = (dl->clear != NULL && !meta_alpha);

			saveForDeferredDraw(session, splits ? dl->clear : dl, spec, cur_color, cmp_color, transform,
								DeferredSorted, 1.0f, mark);
			if (splits == NO)
				return;

			dl = dl->solid;
		}

		if ((spec == NULL || spec->tex_obj == NULL) && (dl->flags & dl_has_tex) == 0)
		{
			// We can instance if:
			// 1. No texture is being applied to us AND
			// 2. There isn't any texturing baked into the DL.

			saveForInstanceDraw(session, dl, cur_color, cmp_color, transform, mark, NO);
			return;
		}
	}

	if (is_wire_frame) {
		saveForInstanceDraw(session, dl, cur_color, cmp_color, transform, mark, YES);
	} else {
		immediateDraw(renderEncoder, session, dl, spec, cur_color, cmp_color, transform, mark, NO);
	}

} // end LDrawDLDraw


//========== LDrawDLHighlight ====================================================
//
// Purpose:	Keeps a DL drawn at the transform under a highlight, to hand over
//			when the session finishes.
//
//================================================================================
void LDrawDLHighlight(struct LDrawDLSession *	session,
					  struct LDrawDL *			dl,
					  const float				transform[16],
					  int						highlight,
					  BOOL						alert)
{
	if (	session->highlight_list == NULL
		||	highlight < LDrawRenderHighlightPrimary || highlight > LDrawRenderHighlightPrimaryAmongSecondary)
		return;

	struct LDrawDLHighlightLink * link = LDrawPoolAllocate(session->alloc, sizeof(struct LDrawDLHighlightLink));

	link->next				= session->highlight_head;
	link->item.dl			= dl;
	link->item.highlight	= highlight;
	link->item.alert		= alert ? 1 : 0;
	session->highlight_head	= link;
	++dl->deferred_count;
	memcpy(link->item.transform, transform, sizeof(float) * 16);

} // end LDrawDLHighlight


// MARK: - Highlight list APIs -

//========== LDrawDLHighlightListHas =============================================
//
// Purpose:	Whether any DL in the list has this highlight's band.
//
//================================================================================
BOOL LDrawDLHighlightListHas(const struct LDrawDLHighlightList * list, int highlight)
{
	for (int i = 0; i < list->count; ++i)
	{
		int has = list->items[i].highlight;

		if (	has == highlight
			||	(has == LDrawRenderHighlightPrimaryAmongSecondary && highlight == LDrawRenderHighlightPrimary))
			return YES;
	}

	return NO;

} // end LDrawDLHighlightListHas


//========== LDrawDLHighlightListBounds ==========================================
//
// Purpose:	The pixel rectangle, from the top left, that the corners of the
//			DLs' boxes cover. The whole surface when a corner is behind the
//			eye or a box is unknown.
//
//================================================================================
CGRect LDrawDLHighlightListBounds(const struct LDrawDLHighlightList *	list,
								  simd_float4x4							viewProjection,
								  CGSize								pixelSize)
{
	CGRect	whole	= CGRectMake(0.0, 0.0, pixelSize.width, pixelSize.height);
	CGRect	covered	= CGRectNull;

	for (int i = 0; i < list->count; ++i)
	{
		const struct LDrawDLHighlightItem *	item	= &list->items[i];
		const float *						box		= item->dl->bounds;
		simd_float4x4						toClip	= simd_mul(viewProjection,
															   simd_matrix4x4_from_array_transposed(item->transform));

		if (box[0] > box[3])
			return whole;

		for (int corner = 0; corner < 8; ++corner)
		{
			simd_float4 clip = simd_mul(toClip, simd_make_float4(box[(corner & 1) ? 3 : 0],
																  box[(corner & 2) ? 4 : 1],
																  box[(corner & 4) ? 5 : 2], 1.0f));

			if (clip.w <= 1e-6f)
				return whole;

			CGPoint pixel = CGPointMake((clip.x / clip.w * 0.5 + 0.5) * pixelSize.width,
										(0.5 - clip.y / clip.w * 0.5) * pixelSize.height);

			covered = CGRectUnion(covered, CGRectMake(pixel.x, pixel.y, 0.0, 0.0));
		}
	}
	return CGRectIsNull(covered) ? CGRectZero : covered;

} // end LDrawDLHighlightListBounds


//========== LDrawDLHighlightListDrawTriangles ===================================
//
// Purpose:	Draws the triangles of the DLs with this highlight, each where it
//			was drawn, and tells the fragments whether its band is an alert.
//			The caller sets the pipeline and the uniforms.
//
// Notes:	A primary DL among the secondary ones is drawn for both. Its alert
//			is for its own band only.
//
//================================================================================
void LDrawDLHighlightListDrawTriangles(id<MTLRenderCommandEncoder>			renderEncoder,
									   const struct LDrawDLHighlightList *	list,
									   int									highlight)
{
	for (int i = 0; i < list->count; ++i)
	{
		const struct LDrawDLHighlightItem *	item	= &list->items[i];
		struct LDrawDL *					dl		= item->dl;
		struct LDrawDLPerTex *				tptr	= dl->texes;
		struct InstanceInput				instData;
		BOOL								among	= (item->highlight == LDrawRenderHighlightPrimaryAmongSecondary);
		int									alert	= (among && highlight == LDrawRenderHighlightSecondary)
													? 0 : item->alert;

		if (	item->highlight != highlight
			&&	(	among == NO
				 ||	(highlight != LDrawRenderHighlightPrimary && highlight != LDrawRenderHighlightSecondary)))
			continue;

		memset(&instData, 0, sizeof(instData));
		setInstanceTransform(&instData, item->transform);

		[renderEncoder setVertexBytes:&instData length:sizeof(instData) atIndex:BufferIndexPerInstanceData];
		[renderEncoder setVertexBuffer:dl->vertexBuffer offset:0 atIndex:BufferIndexInstanceInvariantData];
		[renderEncoder setFragmentBytes:&alert length:sizeof(alert) atIndex:BufferIndexHighlightAlert];

		for (int ti = 0; ti < dl->tex_count; ++ti, ++tptr)
		{
			if (tptr->tri_count == 0)
				continue;

			#if WANT_SMOOTH
			[renderEncoder drawIndexedPrimitives:MTLPrimitiveTypeTriangle
									  indexCount:tptr->tri_count
									   indexType:MTLIndexTypeUInt32
									 indexBuffer:dl->indexBuffer
							   indexBufferOffset:tptr->tri_off * sizeof(uint32_t)
								   instanceCount:1];
			#else
			[renderEncoder drawPrimitives:MTLPrimitiveTypeTriangle
							  vertexStart:tptr->tri_off
							  vertexCount:tptr->tri_count];
			#endif
		}
	}

} // end LDrawDLHighlightListDrawTriangles


//========== LDrawDLHighlightListDestroy =========================================
//
// Purpose:	Lets go of the DLs, destroying those their owner gave up while the
//			list kept them.
//
//================================================================================
void LDrawDLHighlightListDestroy(struct LDrawDLHighlightList * list)
{
	struct LDrawDL * doomed_head = NULL;

	for (int i = 0; i < list->count; ++i)
		endDeferredUse(list->items[i].dl, &doomed_head);

	destroyDoomed(doomed_head);
	free(list);

} // end LDrawDLHighlightListDestroy

//==============================================================================
//
//  File:       MetalCommonDefinitions.h
//  Package:    LDrawRenderMetal
//
//  Purpose:    Header that contains types and enumeration constants shared
//              between Metal shaders and C/Objective-C source.
//
//  Info:       This is the single source of truth for CPU/GPU struct layouts.
//              shaders.metal includes this file via a relative path. Do not
//              add a second copy under Shaders/.
//
//  Created by Sergey Slobodenyuk on 2024-04-24.
//
//==============================================================================

#ifndef MetalCommonDefinitions_h
#define MetalCommonDefinitions_h

#include <simd/simd.h>


// MARK: - Constants -

// The number of float values in InstanceInput struct
#define InstanceInputLength 28
// The size in bytes of InstanceInput struct
#define InstanceInputStructSize (InstanceInputLength * sizeof(float))


// MARK: - Indices -

// Buffer index values shared between shader and CPU code to ensure Metal shader buffer inputs
// match Metal API buffer set calls.
typedef enum BufferIndex {
	BufferIndexInstanceInvariantData	= 0,
	BufferIndexPerInstanceData  		= 1,
	BufferIndexVertexUniforms      		= 2,
	BufferIndexTexturePlane      		= 3,
	// A lone float scaling the alpha of everything the draw call produces, baked-in mesh
	// colors included.  1 for everything that is not a ghost.
	BufferIndexGhostAlpha				= 4,
	// The index buffer a wide line reads its ends from, and how it is drawn.
	BufferIndexLineIndices				= 5,
	BufferIndexLineUniforms				= 6,
	// The lights, for wide lines lit as thin lines are.
	BufferIndexLineLights				= 7,
	BufferIndexFragmentUniforms 		= 0,
	// The per-pixel lists of transparent fragments, in the fragment stage.
	BufferIndexTransparentHeads			= 1,
	BufferIndexTransparentFragments		= 2,
	BufferIndexTransparentCounters		= 3,
	BufferIndexTransparencyUniforms		= 4,
	// A lone uint: 1 while thin lines go into the lists, whose vertices do not
	// tell them from faces.
	BufferIndexTransparentThinLines		= 5,
	// A lone uint in the fragment stage: 1 while a transparent part blended
	// without the lists draws its faces turned toward the eye, 0 for the rest.
	BufferIndexTransparentFacing		= 6,
	// The band around highlighted parts: its uniforms, the arguments of its
	// draw, the tiles it covers, what each tile of its area holds, the
	// arguments of the search's dispatch and the tiles it searches, and
	// whether a part's band is an alert. Free in every stage.
	BufferIndexHighlightUniforms		= 7,
	BufferIndexHighlightDraw			= 8,
	BufferIndexHighlightTiles			= 9,
	BufferIndexHighlightClasses			= 10,
	BufferIndexHighlightSearch			= 11,
	BufferIndexHighlightSearchTiles		= 12,
	BufferIndexHighlightAlert			= 13,
	// A reference picture's corners in the vertex stage, and how it is drawn
	// in the fragment stage.
	BufferIndexReferencePicture			= 14
} BufferIndex;

// Attribute index values shared between shader and CPU code to ensure Metal shader vertex attribute indices
// match Metal API vertex descriptor attribute indices.
typedef enum VertexAttribute {
	VertexAttributePosition	= 0,
	VertexAttributeNormal  	= 1,
	VertexAttributeColor	= 2,
} VertexAttribute;


// MARK: - Vertex shader -

// Note: each column in matrix_float3x3 is aligned to 16 bytes
typedef struct VertexUniform {
	matrix_float4x4 model_view_matrix;
	matrix_float4x4 projection_matrix;
	matrix_float3x3 normal_matrix;
	float			ghost_lightening;	// how far a ghost's color moves toward light gray, 0 to 1
} VertexUniform;

// How a mark draws a part, in the w of InstanceInput.mark. The values match
// LDrawRenderMarkStyle, which this header cannot include.
#define MarkStyleStripes		1
#define MarkStyleStripesBack	2
#define MarkStyleTint			3
#define MarkStyleOutline		4

// The finish a color's alpha carries: the alpha is 2 * material + alpha. The
// values match LDrawRenderMaterial, which this header cannot include. A static
// assert checks them.
#define MaterialPlain			0
#define MaterialChrome			1
#define MaterialPearlescent		2
#define MaterialSatinMetallic	3
#define MaterialMatteMetallic	4
#define MaterialMetal			5

// Instance data shared between CPU and GPU for hardware instancing
typedef struct InstanceInput {
	vector_float4	transform_x;
	vector_float4	transform_y;
	vector_float4	transform_z;
	vector_float4	transform_w;
	vector_float4	color_current;
	vector_float4	color_complement;
	vector_float4	mark;				// RGB and a MarkStyle; all zero for no mark
} InstanceInput;

// Texture plane generation data for automatic texture coordinate generation
typedef struct TexturePlaneData {
	vector_float4	plane_s;
	vector_float4	plane_t;
} TexturePlaneData;

// How a wide line is drawn. Each line is a quad of two triangles on four
// shared corners.
typedef struct LineUniform {
	vector_float2	viewport_size;		// in pixels
	float			width;				// in pixels
	unsigned int	conditional;		// nonzero: four indices per line, and drawn only where
										// both control points are on one side
	unsigned int	edge_colors;		// nonzero: lines keep the part's edge color and are lit,
										// as thin lines are
} LineUniform;


// MARK: - Fragment shader -

typedef struct LightSourceParameters {
	vector_float4 diffuse;
	vector_float4 position;
} LightSourceParameters;

typedef struct LightModelParameters {
	vector_float4 ambient;
} LightModelParameters;

typedef struct FragmentUniform {
	LightSourceParameters light_source[2];
	LightModelParameters light_model;
} FragmentUniform;


// MARK: - Transparency -

// Transparent fragments go into one list per pixel and are blended in depth
// order. Several counters hand out room for them, each from its own slice of
// the fragment buffer, so the fragments do not all wait on one counter.
#define TransparentListEnd			0xFFFFFFFFu
#define TransparentCounterCount		32
// In uints. Each counter has 64 bytes to itself.
#define TransparentCounterStride	16
// Color, depth with samples, and the next fragment's index.
#define TransparentFragmentSize		12

typedef struct TransparencyUniform {
	unsigned int	width;			// pixels in a row of list heads
	unsigned int	height;			// rows of list heads
	unsigned int	slice;			// fragments each counter can hand out
} TransparencyUniform;


// MARK: - Highlights -

// The band around highlighted parts is worked out on an area of the surface
// around them, a square tile of this many pixels at a time. A tile looks this
// many pixels past its edges at most for the nearest part.
#define HighlightTileSide	16
#define HighlightReachMost	10

// The tiles to search are picked by groups of threads this many tiles a side.
#define HighlightSelectSide	8

// The band around highlighted parts. Index 0 of each array is the primary
// highlight, 1 the secondary and 2 the tertiary.
typedef struct HighlightUniform {
	vector_float4	color[3];			// of the band where the part is in front
	vector_float4	alert_color;		// of a band that is an alert, instead
	float			radius[3];			// of the band, in pixels
	float			hidden_alpha[3];	// of the band where something hides the part
	float			depth_offset[3];	// how far the band comes toward the eye, as a depth
	int				has[3];				// 0 when no part has that highlight
	vector_float2	viewport;			// the surface's size, in pixels
	vector_int2		origin;				// of the area on the surface, in pixels
	vector_int2		size;				// of the area, in pixels
	int				reach;				// pixels looked at each way for the nearest part
	int				level;				// the highlight a draw is for, 0 to 2
	int				shown;				// 1 for the band in front, 0 for the one behind
	int				crosses;			// 1 when the secondary band is drawn across primary parts
} HighlightUniform;


// MARK: - Reference pictures -

// A corner of a reference picture: where it is in the model, and where in the
// texture.
typedef struct ReferencePictureVertex {
	vector_float4	position;			// w is 1
	vector_float2	uv;
} ReferencePictureVertex;

// How a reference picture is drawn.
typedef struct ReferencePictureUniform {
	vector_float3	paper_color;
	vector_float3	line_color;
	float			opacity;
	unsigned int	lines_only;			// nonzero: only the lines, in line_color
} ReferencePictureUniform;


#endif /* MetalCommonDefinitions_h */

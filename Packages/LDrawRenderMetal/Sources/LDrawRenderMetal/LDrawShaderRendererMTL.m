//==============================================================================
//
//  File:       LDrawShaderRendererMTL.m
//  Package:    LDrawRenderMetal
//
//  Purpose:    an implementation of the LDrawCoreRenderer API using Metal
//              shaders.
//
//              The renderer maintains a stack view of GPU state; as
//              directives push their info to the renderer, containing LDraw
//              parts push and pop state to affect the child parts that are
//              drawn via the depth-first traversal.
//
//  Info:       This category contains Metal-related code.
//
//  Created by Sergey Slobodenyuk on 2023-06-07.
//
//==============================================================================

#import <LDrawRenderMetal/LDrawShaderRendererMTL.h>

@import MetalKit;
@import simd;

#import <LDrawRenderCore/LDrawPoolAllocator.h>
#import <LDrawRenderCore/LDrawDisplayList.h>
#import "LDrawDisplayListMTL.h"
#import "LDrawRenderMetalResources.h"
#import <LDrawCore/LDrawColorLibrary.h>
#import <LDrawCore/MatrixMath.h>
#import <LDrawRenderMetal/MetalGPU.h>
#import "MetalUtilities.h"
#import <LDrawRenderMetal/MetalCommonDefinitions.h>


@implementation LDrawShaderRenderer (Metal)

static id<MTLRenderPipelineState>	_dragHandlePipelineState	= nil;
static id<MTLBuffer>				_dragHandleVertexBuffer		= nil;
static NSUInteger					_dragHandleVertexCount		= 0;

//========== init: ===============================================================
//
// Purpose: initialize our renderer, and grab all basic Metal state we need.
//
//================================================================================
- (instancetype)initWithEncoder:(id<MTLRenderCommandEncoder>)renderEncoder
						  scale:(float)initial_scale
					  modelView:(float *)mv_matrix
					 projection:(float *)proj_matrix
{
	pool = LDrawPoolCreate();

	self = [super init];

	_renderEncoder = renderEncoder;

	self->scale = initial_scale;
	boundsOnlyDrawing = NO;

	[[[LDrawColorLibrary sharedColorLibrary] colorForCode:LDrawCurrentColor] getColorRGBA:color_now];
	complementColor(color_now, compl_now);

	// Set up the basic transform to be identity - our transform is on top of the MVP matrix.
	memset(transform_now,0,sizeof(transform_now));
	transform_now[0] = transform_now[5] = transform_now[10] = transform_now[15] = 1.0f;

	// We use this for culling.
	multMatrices(mvp, proj_matrix, mv_matrix);
	memcpy(cull_now, mvp, sizeof(mvp));

	// Create a DL session to match our lifetime.
	session = LDrawDLSessionCreate(mv_matrix);

	// Create drag handle pipeline state if not already created
	if (_dragHandlePipelineState == nil) {
		id<MTLDevice> device = MetalGPU.device;
		id<MTLLibrary> defaultLibrary = [LDrawRenderMetalResources defaultLibraryForDevice:device];
		if (defaultLibrary != nil) {
			id<MTLFunction> vertexFunction = [defaultLibrary newFunctionWithName:@"vertexDragHandle"];
			id<MTLFunction> fragmentFunction = [defaultLibrary newFunctionWithName:@"fragmentDragHandle"];

			MTLRenderPipelineDescriptor *handlesDesc = [[MTLRenderPipelineDescriptor alloc] init];
			handlesDesc.vertexFunction = vertexFunction;
			handlesDesc.fragmentFunction = fragmentFunction;
			handlesDesc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
			handlesDesc.depthAttachmentPixelFormat = DepthStencilPixelFormat;
			handlesDesc.stencilAttachmentPixelFormat = DepthStencilPixelFormat;
			handlesDesc.sampleCount = MSAASampleCount;

			NSError *error = nil;
			_dragHandlePipelineState = [device newRenderPipelineStateWithDescriptor:handlesDesc error:&error];
			if (!_dragHandlePipelineState) {
				NSLog(@"Error occurred when creating render pipeline state: %@", error);
			}
		}
	}

	if (_dragHandleVertexBuffer == nil)
	{
		// Bail if we've already done it.

		int		latitudeSections	= 8;
		int		longitudeSections	= 8;

		float	latitudeRadians		= 1 * M_PI / latitudeSections;	// lat. wraps halfway around sphere
		float	longitudeRadians	= 2 * M_PI / longitudeSections;	// long. wraps all the way
		int		latitudeCount		= 0;
		int		longitudeCount		= 0;
		float	latitude			= 0;
		float	longitude			= 0;
		int		counter = 0;

		//---------- Generate Sphere -----------------------------------------------

		// Each latitude strip begins with two vertexes at the prime meridian, then
		// has two more vertexes per segment thereafter.
		_dragHandleVertexCount = (2 + longitudeSections * 2) * latitudeSections;

		NSMutableData *vertexData = [NSMutableData dataWithLength:_dragHandleVertexCount * sizeof(vector_float3)];
		vector_float3 *vertices = (vector_float3 *)vertexData.mutableBytes;

		// Calculate vertexes for each strip of latitude.
		for (latitudeCount = 0; latitudeCount < latitudeSections; latitudeCount += 1)
		{
			latitude = (latitudeCount * latitudeRadians);

			// Include the prime meridian twice; once to start the strip and once to
			// complete the last triangle of the -1 meridian.
			for (longitudeCount = 0; longitudeCount <= longitudeSections; longitudeCount += 1 )
			{
				longitude = longitudeCount * longitudeRadians;

				// Top vertex
				vertices[counter++] = (vector_float3) {
					cos(longitude) * sin(latitude),
					sin(longitude) * sin(latitude),
					cos(latitude)
				};

				// Bottom vertex
				vertices[counter++] = (vector_float3) {
					cos(longitude) * sin(latitude + latitudeRadians),
					sin(longitude) * sin(latitude + latitudeRadians),
					cos(latitude + latitudeRadians)
				};
			}
		}

		// PERFORMANCE OPTIMIZATION: Use private storage for GPU buffers
		// Create staging buffer (shared) for initial data
		id<MTLDevice> device = MetalGPU.device;
		id<MTLBuffer> stagingBuffer = [device newBufferWithBytes:vertexData.bytes
														  length:vertexData.length
														 options:MTLResourceStorageModeShared];
		stagingBuffer.label = @"Staging drag handle vertex buffer";

		// Create GPU buffer (private) for optimal GPU access
		_dragHandleVertexBuffer = [device newBufferWithLength:vertexData.length
													  options:MTLResourceStorageModePrivate];
		_dragHandleVertexBuffer.label = @"Drag handle vertex buffer";

		// Copy from staging to GPU buffer using blit encoder
		id<MTLCommandQueue> commandQueue = [device newCommandQueue];
		id<MTLCommandBuffer> copyCommandBuffer = [commandQueue commandBuffer];
		copyCommandBuffer.label = @"Drag Handle Buffer Copy";

		id<MTLBlitCommandEncoder> blitEncoder = [copyCommandBuffer blitCommandEncoder];
		blitEncoder.label = @"Drag Handle Buffer Blit";

		[blitEncoder copyFromBuffer:stagingBuffer
					   sourceOffset:0
						   toBuffer:_dragHandleVertexBuffer
				  destinationOffset:0
							   size:vertexData.length];

		[blitEncoder endEncoding];
		[copyCommandBuffer commit];
		[copyCommandBuffer waitUntilCompleted];

		// Staging buffer will be released when it goes out of scope
	}

	return self;

} // end init:


// Suppress warning "Category is implementing a method which will also be implemented by its primary class."
// These two methods have declaration only without implementation in the primary class.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"

//========== pushWireFrame: ======================================================
//
// Purpose: push a change to wire frame mode.  This is nested - when the last
//			"wire frame" is popped, we are no longer wire frame.
//
//================================================================================
- (void)pushWireFrame
{
	wire_frame_count++;

} // end pushWireFrame:


//========== popWireFrame: =======================================================
//
// Purpose: undo a previous wire frame command - the push and pops must be
//			balanced.
//
//================================================================================
- (void)popWireFrame
{
	wire_frame_count--;

} // end popWireFrame:

#pragma clang diagnostic pop


//========== drawDragHandles =====================================================
//
// Purpose:	Draw a drag handles
//
// Notes:	The vertex format for the sphere handle is just pure vertices - since
//			the draw routine sets up its own internal format,
//			there's no need to depend on or conform to vertex formats for the rest
//			of the drawing system.
//
//================================================================================
- (void)drawDragHandles
{
	static id<MTLBuffer>	instanceBuffer	= nil;

	struct LDrawDragHandleInstance * dh;
	vector_float4			color			= {0.50, 0.53, 1.00, 1.00};	// Nice lavendar color for the whole sphere.
	int						instanceCount	= 0;

	// Go through and draw the drag handles...

	for (dh = drag_handles; dh != NULL; dh = dh->next) {
		instanceCount++;
	}

	if (instanceCount == 0) {
		return;
	}

	int instanceBufferLength = InstanceInputStructSize * instanceCount;
	if (instanceBuffer == nil || instanceBuffer.length < instanceBufferLength) {
#if TARGET_OS_OSX
		instanceBuffer = [MetalGPU.device newBufferWithLength:instanceBufferLength
													  options:MTLResourceStorageModeManaged];
#else
		instanceBuffer = [MetalGPU.device newBufferWithLength:instanceBufferLength
													  options:MTLResourceStorageModeShared];
#endif
		instanceBuffer.label = @"Drag handle instance buffer";
	}

	// Map our instance buffer so we can write instancing data.
	float * inst_data = (float *)instanceBuffer.contents;

	for (dh = drag_handles; dh != NULL; dh = dh->next)
	{
		float s = dh->size / self->scale;
		float m[16] = {
			s, 0, 0, 0,
			0, s, 0, 0,
			0, 0, s, 0,
			dh->xyz[0], dh->xyz[1], dh->xyz[2], 1.0
		};

		[self pushMatrix:m];

		// Copy on transpose to get matrix into right form!
		copy_matrix_transposed(inst_data, transform_now);
		// Clears the colors and the mark, so a handle never keeps a part's mark.
		memset(inst_data + 16, 0, sizeof(float) * (InstanceInputLength - 16));

		[self popMatrix];

		inst_data += InstanceInputLength;
	}

#if TARGET_OS_OSX
	[instanceBuffer didModifyRange:NSMakeRange(0, instanceBufferLength)];
#endif
	[_renderEncoder setVertexBuffer:instanceBuffer
							 offset:0
							atIndex:BufferIndexPerInstanceData];

	[_renderEncoder setRenderPipelineState:_dragHandlePipelineState];
	[_renderEncoder setVertexBuffer:_dragHandleVertexBuffer offset:0 atIndex:0];
	[_renderEncoder setFragmentBytes:&color length:sizeof(color) atIndex:0];

	[_renderEncoder drawPrimitives:MTLPrimitiveTypeTriangleStrip
					   vertexStart:0
					   vertexCount:_dragHandleVertexCount
					 instanceCount:instanceCount];

} // end drawDragHandles


//========== builderFinish: ===================================================
//
// Purpose:		Finish the display-list builder and return a GPU display list
//				handle. Implemented by the Metal renderer category.
//
//==============================================================================
- (struct LDrawDL *)builderFinish:(struct LDrawDLBuilder *)ctx
{
	return LDrawDLBuilderFinish(ctx);
}


//========== makeRowOfPieces:count:mesh:cleanupFunc: ===========================
//
// Purpose:		Make one display list of a row of pieces.
//
//==============================================================================
- (void)makeRowOfPieces:(const struct LDrawRowPiece *)pieces
				  count:(NSUInteger)count
				   mesh:(LDrawMeshHandle *)outHandle
			cleanupFunc:(LDrawMeshCleanup_f *)func
{
	*outHandle	= (LDrawMeshHandle)LDrawDLCreateRow(pieces, count);
	*func		= (LDrawMeshCleanup_f)LDrawDLDestroy;
}


//========== finishDraw: =========================================================
//
// Purpose: "Triggers" the draw from our display list session that has stored up
//			some of our draw calls.
//
//================================================================================
- (void)finishDraw
{
	LDrawDLSessionDrawAndDestroy(_renderEncoder, session);
	session = nil;

	[self drawDragHandles];

	LDrawPoolDestroy(pool);

} // end finishDraw:


@end


@implementation LDrawShaderRenderer (MetalWideLines)

//========== setWideLines: =======================================================
//
// Purpose:	Draws this drawing's edge and conditional lines as quads of the
//			given width.
//
//================================================================================
- (void)setWideLines:(const struct LDrawDLWideLines *)lines
{
	LDrawDLSessionSetWideLines(_renderEncoder, session, lines);

} // end setWideLines:

@end


@implementation LDrawShaderRenderer (MetalView)

//========== setViewReach: =======================================================
//
// Purpose:	Leaves out the instanced parts and ghosts with nothing in view.
//
//================================================================================
- (void)setViewReach:(vector_float2)reach
{
	LDrawDLSessionSetView(session, mvp, reach);

} // end setViewReach:

@end


@implementation LDrawShaderRenderer (MetalHighlights)

//========== setHighlightList: ===================================================
//
// Purpose:	Keeps this drawing's highlighted parts in *list when it finishes.
//
//================================================================================
- (void)setHighlightList:(struct LDrawDLHighlightList **)list
{
	LDrawDLSessionSetHighlightList(session, list);

} // end setHighlightList:

@end


@implementation LDrawShaderRenderer (MetalTransparency)

//========== setPrepareTransparentLists: =========================================
//
// Purpose:	Puts this drawing's transparent parts into per-pixel lists, so
//			each pixel blends them in depth order.
//
//================================================================================
- (void)setPrepareTransparentLists:(LDrawDLPrepareTransparentLists)prepare
{
	LDrawDLSessionSetPrepareTransparentLists(session, prepare);

} // end setPrepareTransparentLists:


//========== setFacingPipeline:facePipeline: =====================================
//
// Purpose:	Without the lists, draws each transparent part's far faces before
//			its near ones.
//
//================================================================================
- (void)setFacingPipeline:(id<MTLRenderPipelineState>)facing facePipeline:(id<MTLRenderPipelineState>)face
{
	LDrawDLSessionSetFacingPipelines(session, facing, face);

} // end setFacingPipeline:facePipeline:


//========== setOpaquePipeline: ==================================================
//
// Purpose:	Draws the opaque parts through this pipeline.
//
//================================================================================
- (void)setOpaquePipeline:(id<MTLRenderPipelineState>)opaque
{
	LDrawDLSessionSetOpaquePipeline(session, opaque);

} // end setOpaquePipeline:


//========== setGhostDepthPipeline:wideLinePipeline: =============================
//
// Purpose:	Draws the ghosts' depth prepass without the lists through these.
//
//================================================================================
- (void)setGhostDepthPipeline:(id<MTLRenderPipelineState>)face
			 wideLinePipeline:(id<MTLRenderPipelineState>)wideLine
{
	LDrawDLSessionSetGhostDepthPipelines(session, face, wideLine);

} // end setGhostDepthPipeline:wideLinePipeline:

@end

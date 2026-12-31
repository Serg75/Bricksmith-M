//==============================================================================
//
//  File:       LDrawRendererMTL.m
//  Package:    LDrawRenderMetal
//
//  Purpose:    Draws an LDrawFile with Metal.
//
//              This class is responsible for all platform-independent logic,
//              including math and Metal operations. It also contains a number
//              of methods which would be called in response to events; it is
//              the responsibility of the platform layer to receive and
//              interpret those events and pass them to us.
//
//              The "event" type methods here take high-level parameters. For
//              example, we don't check -- or want to know! -- if the option key
//              is down. The platform layer figures out stuff like that, and
//              more importantly, figures out what it *means*. The *meaning* is
//              what the renderer's methods care about.
//
//  Info:       This category contains Metal-related code.
//
//  Created by Sergey Slobodenyuk on 2023-06-07.
//
//==============================================================================

#import <LDrawRenderMetal/LDrawRendererMTL.h>

#import <TargetConditionals.h>
#include <LDrawRenderMetal/MetalCommonDefinitions.h>
#import <LDrawRenderCore/LDrawDisplayListBuilder.h>	// VERT_STRIDE - our vertex descriptor has to match what the DL
													// builder writes.

#import "LDrawDisplayListMTL.h"
#import "LDrawReferencePicture+Texture.h"
#import "LDrawRenderMetalResources.h"
#import <LDrawRenderMetal/LDrawShaderRendererMTL.h>
#import "LDrawTransparentListsMTL.h"
#import <LDrawRenderMetal/MetalGPU.h>
#import "MetalUtilities.h"
#import <objc/runtime.h>


#pragma mark -
#pragma mark LDrawPictureScroller
#pragma mark -


//========== LDrawPictureScroller ==============================================
//
// Purpose:		Stands in for a view when a picture is drawn off screen. A
//				camera does nothing until it has a scroller, and here there are
//				no scroll bars to update.
//
//==============================================================================
@interface LDrawPictureScroller : NSObject <LDrawCameraScroller>
@end

@implementation LDrawPictureScroller

- (void)reflectLogicalDocumentRect:(Box2)newDocumentRect visibleRect:(Box2)visibleRect
{
}

- (void)reflectScaleFactor:(CGFloat)newScaleFactor
{
}

@end


#pragma mark -
#pragma mark LDrawRendererMetalDrawState
#pragma mark -


//========== LDrawRendererMetalDrawState =======================================
//
// Purpose:        Metal draw resources for one renderer instance.
//
// Notes:        Kept off LDrawRenderer via an associated object so RenderCore
//                does not need Metal buffer or multisample texture ivars.
//
//==============================================================================
@interface LDrawRendererMetalDrawState : NSObject

@property (nonatomic, strong) id<MTLBuffer>        fragmentUniformBuffer;
@property (nonatomic, strong) id<MTLTexture>    msaaColorTexture;
@property (nonatomic, strong) id<MTLTexture>    depthTexture;
@property (nonatomic, assign) CGSize            lastDrawableSize;
@property (nonatomic, strong) id<MTLTexture>    offscreenColorTexture;
@property (nonatomic, strong) id<MTLTexture>    offscreenDepthTexture;
@property (nonatomic, assign) CGSize            offscreenSize;

// Set once the GPU had too much geometry for targets only in tile memory, on a
// Metal completion thread, and cleared by -resetTargetStorage. While set, the
// targets are kept in memory too.
@property (atomic, assign) BOOL					targetsInMemory;

// Lists for transparent parts, made when a frame finds some.
@property (nonatomic, strong) LDrawTransparentLists	*transparentLists;
@property (nonatomic, strong) LDrawTransparentLists	*offscreenTransparentLists;

// How frames drawn in a view blend transparent parts. Without the lists, the
// lists keep their buffers for when they are used again.
@property (nonatomic, assign) LDrawTransparencySorting	viewSorting;

// Every part drawn as itself: none faint, banded or marked.
@property (nonatomic, assign) BOOL						partsPlain;

// A view clears to nothing, in place of the background color.
@property (nonatomic, assign) BOOL						backgroundClear;

// How far a faint part's color moves toward light gray, 0 to 1.
@property (nonatomic, assign) float						ghostLightening;

// Called with each frame's GPU times, on a Metal completion thread.
@property (nonatomic, copy) void (^frameGPUTimesHandler)(LDrawFrameGPUTimes times);

// The color of the band around highlighted parts, and of the secondary band
// when it has one of its own, of the tertiary band, and of a band that is an
// alert.
@property (nonatomic, assign) vector_float3			highlightColor;
@property (nonatomic, assign) vector_float3			secondaryHighlightColor;
@property (nonatomic, assign) BOOL					hasSecondaryHighlightColor;
// The secondary band's alpha where something hides the part, when it has one
// of its own.
@property (nonatomic, assign) float					secondaryHighlightHiddenAlpha;
@property (nonatomic, assign) BOOL					hasSecondaryHighlightHiddenAlpha;
@property (nonatomic, assign) BOOL					secondaryHighlightCrossesPrimary;
@property (nonatomic, assign) vector_float3			tertiaryHighlightColor;
@property (nonatomic, assign) vector_float3			alertHighlightColor;

// What the band is worked out in: a depth mask for each highlight, its depth
// target, what each tile of the area holds, the tiles to search and the
// arguments of the dispatch over those, the distance to the nearest masked
// pixel, the tiles with band in them and the arguments of the draw over those.
// They only grow.
@property (nonatomic, strong) NSArray<id<MTLTexture>>	*highlightMasks;
@property (nonatomic, strong) id<MTLTexture>			highlightMaskDepth;
@property (nonatomic, strong) id<MTLTexture>			highlightNearest;
@property (nonatomic, strong) id<MTLTexture>			highlightNearestMore;	// the tertiary highlight's
@property (nonatomic, strong) id<MTLBuffer>				highlightClasses;
@property (nonatomic, strong) id<MTLBuffer>				highlightSearchTiles;
@property (nonatomic, strong) id<MTLBuffer>				highlightSearch;
@property (nonatomic, strong) id<MTLBuffer>				highlightTiles;
@property (nonatomic, strong) id<MTLBuffer>				highlightDraw;

// The command buffer that works out the frame's band, until the frame is
// committed.
@property (nonatomic, strong) id<MTLCommandBuffer>		highlightCommands;

// The frame's depth, kept by its render pass for the band's pass. Made once a
// frame has a highlight, so a view that never has one does not hold it.
@property (nonatomic, strong) id<MTLTexture>			highlightFrameDepth;

// Whether the last frame had a highlight, with the band's pipelines made.
@property (nonatomic, assign) BOOL						highlightsDrawn;

// Flat pictures drawn with the model, under or over the parts.
@property (nonatomic, copy) NSArray<LDrawReferencePicture *>	*referencePictures;

// Frames drawn on screen, and whether a check that the view is idle waits.
@property (nonatomic, assign) NSUInteger			framesDrawn;
@property (nonatomic, assign) BOOL					listRoomCheckPending;

@end

@implementation LDrawRendererMetalDrawState
@end


#pragma mark -
#pragma mark LDrawRenderer
#pragma mark -


#define WANT_TWOPASS_BOXTEST		0	// this enables the two-pass box-test.  It is actually faster to _not_ do this
										// now that hit testing is optimized.

// Keep at 0 in normal builds so slow interactive frames can drop to bounds-only.
// Set to 1 only when debugging: logs FPS and forces full-detail draws.
#define DEBUG_DRAWING				0
#define SIMPLIFICATION_THRESHOLD	0.3 // seconds

NSErrorDomain const LDrawRendererErrorDomain = @"LDrawRendererErrorDomain";

static id<MTLCommandQueue>			_commandQueue;
// Read and written on the main thread only.
static void							(^_gpuErrorHandler)(NSError *error, BOOL picture);
static id<MTLRenderPipelineState>	_pipelineState;
// The same with blending off, for the opaque parts.
static id<MTLRenderPipelineState>	_opaquePipelineState;
// Faces and thin lines, and wide lines, drawing only depth and stencil: the
// ghosts' depth prepass without the lists.
static id<MTLRenderPipelineState>	_ghostDepthPipelineState;
static id<MTLRenderPipelineState>	_ghostDepthWideLinePipelineState;
// Transparent faces blended without the lists, in two passes by which way they face.
static id<MTLRenderPipelineState>	_transparentFacingPipelineState;
static id<MTLRenderPipelineState>	_wideLinePipelineState;
static id<MTLRenderPipelineState>	_marqueePipelineState;
static id<MTLRenderPipelineState>	_referencePipelineState;
static id<MTLDepthStencilState>		_referenceDepthState;	// tests and writes no depth
// Empty per-pixel lists, put transparent parts into them, and blend them. Nil
// on a GPU that cannot keep the lists.
static id<MTLRenderPipelineState>	_transparentClearPipelineState;
static id<MTLRenderPipelineState>	_transparentPipelineState;
static id<MTLRenderPipelineState>	_transparentWideLinePipelineState;
static id<MTLRenderPipelineState>	_ghostPrepassPipelineState;
static id<MTLRenderPipelineState>	_ghostPrepassWideLinePipelineState;
static id<MTLRenderPipelineState>	_ghostListPipelineState;
static id<MTLRenderPipelineState>	_ghostListWideLinePipelineState;
static id<MTLRenderPipelineState>	_transparentResolvePipelineState;
static id<MTLRenderPipelineState>	_transparentResolveFastPipelineState;
static id<MTLRenderPipelineState>	_highlightMaskPipelineState;
static id<MTLComputePipelineState>	_highlightResetPipelineState;
static id<MTLComputePipelineState>	_highlightClassifyPipelineState;
static id<MTLComputePipelineState>	_highlightSelectPipelineState;
static id<MTLComputePipelineState>	_highlightNearestPipelineState;
static id<MTLRenderPipelineState>	_highlightBandPipelineState;
static id<MTLDepthStencilState>		_highlightMaskDepthState;
static id<MTLDepthStencilState>		_highlightShownDepthState;
static id<MTLDepthStencilState>		_highlightHiddenDepthState;
// Set once making the band's pipelines has started, so it is started only once, made or not.
static BOOL							_highlightSetupTried;
static id<MTLDepthStencilState>		_depthStencilState;
static dispatch_semaphore_t			_inFlightSemaphore;

// Controls the number uniform buffers in flight to prevent the CPU from overwriting GPU resources still in use.
// This is essential for avoiding rendering artifacts, especially on slower systems.
enum : NSUInteger { MaxBuffersInFlight = 3 };					// The maximum number of command buffers in flight

static id<MTLBuffer>				_vertexUniformBuffers[MaxBuffersInFlight];
static NSUInteger					_currentUniformBufferIndex = 0;

// Renderers share the state above, and parts share their meshes, so only one
// thread at a time sets a renderer up or encodes a drawing.
static NSRecursiveLock *drawingLock(void)
{
	static NSRecursiveLock	*lock	= nil;
	static dispatch_once_t	once;

	dispatch_once(&once, ^{
		lock = [[NSRecursiveLock alloc] init];
	});
	return lock;
}

// The widest and tallest texture Metal makes on a Mac.
enum : NSUInteger { MaxTextureSize = 16384 };

// The most times a picture is drawn while its transparent lists grow.
enum : NSUInteger { MaxPictureDraws = 24 };

// The most memory a picture's transparent lists keep for the next picture.
enum : NSUInteger { PictureListsKeptBytes = 64 * 1024 * 1024 };

// Seconds without a frame before a view's lists let go of room they do not
// need.
static const NSTimeInterval ListRoomIdleSeconds = 2.0;

// The band around highlighted parts, indexed by highlight minus one: its width
// in points and its alpha where something hides the part. Where the part is in
// front the band is opaque. The color is the host's, or this orange. The
// secondary band has its own, or a darker shade of that, and the tertiary band
// its own, or this teal. A band that is an alert has the alert color, the
// host's or this red, at any level.
enum : int { HighlightLevelCount = 3 };
static const CGFloat		HighlightWidths[HighlightLevelCount]		= { 3.0, 2.0, 2.0 };
static const float			HighlightHiddenAlphas[HighlightLevelCount]	= { 0.35f, 0.25f, 0.25f };
static const float			SecondaryHighlightShade						= 0.75f;
static const vector_float3	HighlightDefaultColor						= { 1.0f, 0.55f, 0.0f };
static const vector_float3	TertiaryHighlightDefaultColor				= { 0.2f, 0.75f, 0.8f };
static const vector_float3	AlertHighlightDefaultColor					= { 1.0f, 0.2f, 0.2f };



//---------- rendererError() --------------------------------------------------
//
// Purpose:		An error in the renderer's own domain.
//
//------------------------------------------------------------------------------
static NSError *rendererError(LDrawRendererError code, NSString *description)
{
	return [NSError errorWithDomain:LDrawRendererErrorDomain
							   code:code
						   userInfo:@{NSLocalizedDescriptionKey: description}];

} // end rendererError


//---------- reportGPUError() -------------------------------------------------
//
// Purpose:		Passes a failure to the handler on the main thread. A failure
//				without an error from Metal gets one of the renderer's own.
//
//------------------------------------------------------------------------------
static void reportGPUError(NSError *error, BOOL picture)
{
	NSError *reported = error ?: rendererError(LDrawRendererErrorGPUFailed, @"The GPU failed.");

	dispatch_async(dispatch_get_main_queue(), ^{
		if (_gpuErrorHandler != nil) {
			_gpuErrorHandler(reported, picture);
		}
	});

} // end reportGPUError


static const void * kLDrawRendererMetalDrawStateKey = &kLDrawRendererMetalDrawStateKey;

static LDrawRendererMetalDrawState * metalDrawState(LDrawRenderer * renderer)
{
	LDrawRendererMetalDrawState * state = objc_getAssociatedObject(renderer, kLDrawRendererMetalDrawStateKey);
	if (state == nil)
	{
		state = [LDrawRendererMetalDrawState new];
		state.highlightColor = HighlightDefaultColor;
		state.tertiaryHighlightColor = TertiaryHighlightDefaultColor;
		state.alertHighlightColor = AlertHighlightDefaultColor;
		objc_setAssociatedObject(renderer, kLDrawRendererMetalDrawStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	}
	return state;
}

// The lists the frames on screen, or the pictures, put transparent parts in,
// made the first time. Nil on a GPU that cannot keep them.
static LDrawTransparentLists * transparentListsOfState(LDrawRendererMetalDrawState * state, BOOL offscreen)
{
	if (_transparentResolvePipelineState == nil) {
		return nil;
	}

	if (offscreen)
	{
		if (state.offscreenTransparentLists == nil) {
			state.offscreenTransparentLists = [LDrawTransparentLists new];
		}
		return state.offscreenTransparentLists;
	}

	if (state.transparentLists == nil) {
		state.transparentLists = [LDrawTransparentLists new];
	}
	return state.transparentLists;
}

// A pipeline with the descriptor's vertex shader that draws only depth and
// stencil, so the GPU shades nothing. The descriptor is left as it was.
static id<MTLRenderPipelineState> newDepthOnlyPipeline(id<MTLDevice>					device,
													   id<MTLLibrary>					library,
													   MTLRenderPipelineDescriptor		*descriptor)
{
	id<MTLFunction>								fragment		= descriptor.fragmentFunction;
	MTLRenderPipelineColorAttachmentDescriptor	*color			= descriptor.colorAttachments[0];
	MTLColorWriteMask							writeMask		= color.writeMask;
	BOOL										blending		= color.blendingEnabled;
	NSError										*error			= nil;

	descriptor.fragmentFunction = [library newFunctionWithName:@"ghostPrepassFragmentShader"];
	color.writeMask = MTLColorWriteMaskNone;
	color.blendingEnabled = NO;

	id<MTLRenderPipelineState> pipeline = [device newRenderPipelineStateWithDescriptor:descriptor error:&error];
	if (!pipeline) {
		NSLog(@"Error occurred when creating render pipeline state: %@", error);
	}

	descriptor.fragmentFunction = fragment;
	color.writeMask = writeMask;
	color.blendingEnabled = blending;

	return pipeline;
}

// How parts and ghosts blend onto what is drawn: the color by its alpha, and
// the alpha as it is.
static void setPartBlending(MTLRenderPipelineColorAttachmentDescriptor *colorAttachment)
{
	colorAttachment.writeMask = MTLColorWriteMaskAll;
	colorAttachment.blendingEnabled = YES;
	colorAttachment.rgbBlendOperation = MTLBlendOperationAdd;
	colorAttachment.alphaBlendOperation = MTLBlendOperationAdd;
	colorAttachment.sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
	colorAttachment.sourceAlphaBlendFactor = MTLBlendFactorOne;
	colorAttachment.destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
	colorAttachment.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
}

// How a part's vertices are laid out: position, normal and color.
static MTLVertexDescriptor *newPartVertexDescriptor(void)
{
	MTLVertexDescriptor *vertexDescriptor = [MTLVertexDescriptor new];

	vertexDescriptor.attributes[VertexAttributePosition].format = MTLVertexFormatFloat3;
	vertexDescriptor.attributes[VertexAttributePosition].offset = 0;
	vertexDescriptor.attributes[VertexAttributePosition].bufferIndex = BufferIndexInstanceInvariantData;

	vertexDescriptor.attributes[VertexAttributeNormal].format = MTLVertexFormatFloat3;
	vertexDescriptor.attributes[VertexAttributeNormal].offset = sizeof(float) * 3;
	vertexDescriptor.attributes[VertexAttributeNormal].bufferIndex = BufferIndexInstanceInvariantData;

	vertexDescriptor.attributes[VertexAttributeColor].format = MTLVertexFormatFloat4;
	vertexDescriptor.attributes[VertexAttributeColor].offset = sizeof(float) * 6;
	vertexDescriptor.attributes[VertexAttributeColor].bufferIndex = BufferIndexInstanceInvariantData;

	vertexDescriptor.layouts[BufferIndexInstanceInvariantData].stride = VERT_STRIDE * sizeof(float);
	vertexDescriptor.layouts[BufferIndexInstanceInvariantData].stepRate = 1;
	vertexDescriptor.layouts[BufferIndexInstanceInvariantData].stepFunction = MTLVertexStepFunctionPerVertex;

	return vertexDescriptor;
}

// Whether the GPU draws the band around highlighted parts. On an Apple GPU
// before the A11, making the band's kernels can stall the app until the system
// ends it. A GPU that is not an Apple one, as in an Intel Mac, draws it. So
// does the simulator, which draws with the Mac's GPU.
static BOOL bandsSupported(id<MTLDevice> device)
{
#if TARGET_OS_SIMULATOR
	return YES;
#else
	return [device supportsFamily:MTLGPUFamilyApple4] || [device supportsFamily:MTLGPUFamilyApple1] == NO;
#endif
}

static BOOL makeHighlightStates(void);


@implementation LDrawRenderer (Metal)

#pragma mark -
#pragma mark INITIALIZATION
#pragma mark -

//========== prepareMetal ======================================================
//
// Purpose:		Set up Metal for rendering.
//
//==============================================================================
- (void)prepareMetal
{
	// The pipelines and uniform buffers made here are shared with every renderer.
	[drawingLock() lock];

	camera.usesZeroToOneDepth = YES;
	id<MTLDevice> device = MetalGPU.device;
	// One queue, and one count of frames in flight, for every renderer: the
	// uniform buffers are shared by them all.
	if (_commandQueue == nil) {
		_commandQueue = [device newCommandQueue];
		_commandQueue.label = @"Main Command Queue";
		_inFlightSemaphore = dispatch_semaphore_create(MaxBuffersInFlight);
	}

	// Load the shader library from the LDrawRenderMetal package bundle.
	id<MTLLibrary> defaultLibrary = [LDrawRenderMetalResources defaultLibraryForDevice:device];
	if (defaultLibrary == nil) {
		[drawingLock() unlock];
		return;
	}

	// Create pipeline state
	MTLRenderPipelineDescriptor *pipelineDescriptor = [MTLRenderPipelineDescriptor new];
	pipelineDescriptor.vertexFunction = [defaultLibrary newFunctionWithName:@"vertexShader"];
	pipelineDescriptor.fragmentFunction = [defaultLibrary newFunctionWithName:@"fragmentShader"];

	MTLVertexDescriptor *vertexDescriptor = newPartVertexDescriptor();

	pipelineDescriptor.vertexDescriptor = vertexDescriptor;
	pipelineDescriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
	pipelineDescriptor.depthAttachmentPixelFormat = DepthStencilPixelFormat;
	pipelineDescriptor.stencilAttachmentPixelFormat = DepthStencilPixelFormat;
	pipelineDescriptor.sampleCount = MSAASampleCount;

	// Blending. The passes that draw no color lean on this: at an alpha of 0
	// the source contributes nothing, so they can write depth and stencil
	// through the same pipeline state. That is also why alpha-to-coverage stays
	// off here and the fragment shader never discards on alpha -- see
	// drawDeferredInstance.
	//
	// Alpha takes the source's own alpha, not its square. A picture drawn on a
	// clear background is then read as premultiplied, and a ghost in it is as
	// faint as in a view.
	setPartBlending(pipelineDescriptor.colorAttachments[0]);

	NSError *error = nil;
	_pipelineState = [device newRenderPipelineStateWithDescriptor:pipelineDescriptor error:&error];
	if (!_pipelineState) {
		NSLog(@"Error occurred when creating render pipeline state: %@", error);
	}

	// The same with blending off, for the opaque parts. A tile-based GPU then
	// shades only the nearest face at each pixel, however many are drawn.
	pipelineDescriptor.colorAttachments[0].blendingEnabled = NO;
	_opaquePipelineState = [device newRenderPipelineStateWithDescriptor:pipelineDescriptor error:&error];
	if (!_opaquePipelineState) {
		NSLog(@"Error occurred when creating render pipeline state: %@", error);
	}
	setPartBlending(pipelineDescriptor.colorAttachments[0]);

	_ghostDepthPipelineState = newDepthOnlyPipeline(device, defaultLibrary, pipelineDescriptor);

	// The same, keeping only the faces turned one way. Nil leaves the faces in
	// the order their mesh has them.
	pipelineDescriptor.fragmentFunction = [defaultLibrary newFunctionWithName:@"transparentFacingFragmentShader"];
	_transparentFacingPipelineState = [device newRenderPipelineStateWithDescriptor:pipelineDescriptor error:&error];
	if (!_transparentFacingPipelineState) {
		NSLog(@"Error occurred when creating render pipeline state: %@", error);
	}

	// Wide lines blend the same way and draw to the same targets. Their shader
	// reads the vertices itself, so there is no vertex descriptor.
	pipelineDescriptor.vertexFunction = [defaultLibrary newFunctionWithName:@"wideLineVertexShader"];
	pipelineDescriptor.fragmentFunction = [defaultLibrary newFunctionWithName:@"wideLineFragmentShader"];
	pipelineDescriptor.vertexDescriptor = nil;

	_wideLinePipelineState = [device newRenderPipelineStateWithDescriptor:pipelineDescriptor error:&error];
	if (!_wideLinePipelineState) {
		NSLog(@"Error occurred when creating render pipeline state: %@", error);
	}

	_ghostDepthWideLinePipelineState = newDepthOnlyPipeline(device, defaultLibrary, pipelineDescriptor);

	// Create a depth stencil state
	MTLDepthStencilDescriptor *depthStencilDescriptor = [[MTLDepthStencilDescriptor alloc] init];
	depthStencilDescriptor.depthCompareFunction = MTLCompareFunctionLess;
	depthStencilDescriptor.depthWriteEnabled = YES;
	_depthStencilState = [device newDepthStencilStateWithDescriptor:depthStencilDescriptor];

	for (NSUInteger i = 0; i < MaxBuffersInFlight; ++i) {
		_vertexUniformBuffers[i] = [device newBufferWithLength:sizeof(struct VertexUniform)
													   options:MTLResourceStorageModeShared];
		_vertexUniformBuffers[i].label = [NSString stringWithFormat:@"Uniform buffer %lu", (unsigned long)i];
	}


	//---------- Light Model ---------------------------------------------------

	// The overall scene has ambient light to make the lighting less harsh. But
	// too much ambient light makes everything washed out.
	Tuple4 lightModelAmbient = { 0.3, 0.3, 0.3, 0.0 };

	//---------- Lights --------------------------------------------------------

	// We are going to have two lights, one in a standard position (LIGHT0) and
	// another pointing opposite to it (LIGHT1). The second light will
	// illuminate any inverted normals or backwards polygons.
	Tuple4 position0 = { 0, -0.0, -1.0, 0 };
	Tuple4 position1 = { 0,  0.0,  1.0, 0 };

	// Lessening the diffuseness also makes lighting less extreme.
	Tuple4 lightDiffuse = { 0.8, 0.8, 0.8, 1.0 };

	struct LightSourceParameters light_source0;
	light_source0.position			= tuple4_to_float4(position0);
	light_source0.diffuse			= tuple4_to_float4(lightDiffuse);
	struct LightSourceParameters light_source1;
	light_source1.position			= tuple4_to_float4(position1);
	light_source1.diffuse			= tuple4_to_float4(lightDiffuse);
	struct LightModelParameters lightModel;
	lightModel.ambient				= tuple4_to_float4(lightModelAmbient);
	struct FragmentUniform fragmentUniform;
	fragmentUniform.light_source[0]	= light_source0;
	fragmentUniform.light_source[1]	= light_source1;
	fragmentUniform.light_model		= lightModel;

	metalDrawState(self).fragmentUniformBuffer = [device newBufferWithBytes:&fragmentUniform
																	 length:sizeof(fragmentUniform)
																	options:MTLResourceStorageModeShared];

	[self setupMarquee: defaultLibrary];
	[self setupReferencePictures:defaultLibrary];
	[self setupTransparency:defaultLibrary vertexDescriptor:vertexDescriptor];

	[drawingLock() unlock];

} // end prepareMetal


//========== setupMarquee: =====================================================
//
// Purpose:		Prepare everything for drawing marquee.
//
//==============================================================================
- (void)setupMarquee:(id<MTLLibrary>)library
{
	if (_marqueePipelineState) { return; }

	MTLRenderPipelineDescriptor *marqueeDesc = [[MTLRenderPipelineDescriptor alloc] init];
	marqueeDesc.vertexFunction = [library newFunctionWithName:@"vertex_shader_2D"];
	marqueeDesc.fragmentFunction = [library newFunctionWithName:@"fragment_shader_2D"];
	marqueeDesc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm; // TODO: view.colorPixelFormat;
	marqueeDesc.depthAttachmentPixelFormat = DepthStencilPixelFormat;
	marqueeDesc.stencilAttachmentPixelFormat = DepthStencilPixelFormat;
	marqueeDesc.sampleCount = MSAASampleCount;

	// Enable blending for transparency
	marqueeDesc.colorAttachments[0].blendingEnabled = YES;
	marqueeDesc.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
	marqueeDesc.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
	marqueeDesc.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
	marqueeDesc.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;

	NSError *error = nil;
	_marqueePipelineState = [MetalGPU.device newRenderPipelineStateWithDescriptor:marqueeDesc error:&error];
	if (!_marqueePipelineState) {
		NSLog(@"Error occurred when creating render pipeline state: %@", error);
	}
} // end setupMarquee:


//========== setupReferencePictures: ===========================================
//
// Purpose:		Prepares the pipeline that draws reference pictures. It blends
//				as the marquee does, and depth plays no part.
//
//==============================================================================
- (void)setupReferencePictures:(id<MTLLibrary>)library
{
	if (_referencePipelineState) { return; }

	MTLRenderPipelineDescriptor *descriptor = [[MTLRenderPipelineDescriptor alloc] init];
	descriptor.label = @"Reference pictures";
	descriptor.vertexFunction = [library newFunctionWithName:@"referencePictureVertexShader"];
	descriptor.fragmentFunction = [library newFunctionWithName:@"referencePictureFragmentShader"];
	descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
	descriptor.depthAttachmentPixelFormat = DepthStencilPixelFormat;
	descriptor.stencilAttachmentPixelFormat = DepthStencilPixelFormat;
	descriptor.sampleCount = MSAASampleCount;
	setPartBlending(descriptor.colorAttachments[0]);

	NSError *error = nil;
	_referencePipelineState = [MetalGPU.device newRenderPipelineStateWithDescriptor:descriptor error:&error];
	if (!_referencePipelineState) {
		NSLog(@"Error occurred when creating render pipeline state: %@", error);
	}

	MTLDepthStencilDescriptor *depth = [[MTLDepthStencilDescriptor alloc] init];
	depth.depthCompareFunction = MTLCompareFunctionAlways;
	depth.depthWriteEnabled = NO;
	_referenceDepthState = [MetalGPU.device newDepthStencilStateWithDescriptor:depth];

} // end setupReferencePictures:


//========== setupTransparency:vertexDescriptor: ===============================
//
// Purpose:		Makes the pipelines that empty per-pixel lists, put transparent
//				parts into them, and blend them. A GPU that cannot keep the
//				lists gets none, and blends the parts one at a time.
//
//==============================================================================
- (void)setupTransparency:(id<MTLLibrary>)library vertexDescriptor:(MTLVertexDescriptor *)vertexDescriptor
{
	if (_transparentResolvePipelineState || [LDrawTransparentLists isSupported] == NO) { return; }

	// A fragment keeps the samples it covers in 4 bits, and line bits beside them.
	if (MSAASampleCount > 4) { return; }

	id<MTLDevice>					device			= MetalGPU.device;
	MTLRenderPipelineDescriptor		*descriptor		= [MTLRenderPipelineDescriptor new];
	MTLTileRenderPipelineDescriptor	*tileDescriptor	= [MTLTileRenderPipelineDescriptor new];
	NSError							*error			= nil;

	tileDescriptor.tileFunction = [library newFunctionWithName:@"clearTransparentLists"];
	tileDescriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
	tileDescriptor.rasterSampleCount = MSAASampleCount;
	tileDescriptor.threadgroupSizeMatchesTileSize = YES;

	id<MTLRenderPipelineState> clearPipeline = [device newRenderPipelineStateWithTileDescriptor:tileDescriptor
																						options:MTLPipelineOptionNone
																					 reflection:nil
																						  error:&error];

	descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
	descriptor.depthAttachmentPixelFormat = DepthStencilPixelFormat;
	descriptor.stencilAttachmentPixelFormat = DepthStencilPixelFormat;
	descriptor.sampleCount = MSAASampleCount;

	// The lists take the fragments, so the color is left alone.
	descriptor.colorAttachments[0].writeMask = MTLColorWriteMaskNone;
	descriptor.vertexFunction = [library newFunctionWithName:@"transparentVertexShader"];
	descriptor.fragmentFunction = [library newFunctionWithName:@"transparentFragmentShader"];
	descriptor.vertexDescriptor = vertexDescriptor;

	id<MTLRenderPipelineState> listPipeline = [device newRenderPipelineStateWithDescriptor:descriptor error:&error];

	descriptor.vertexFunction = [library newFunctionWithName:@"transparentWideLineVertexShader"];
	descriptor.fragmentFunction = [library newFunctionWithName:@"transparentWideLineFragmentShader"];
	descriptor.vertexDescriptor = nil;

	id<MTLRenderPipelineState> wideLinePipeline = [device newRenderPipelineStateWithDescriptor:descriptor error:&error];

	// The ghosts' depth prepass has the vertex shaders of their blend pass, so
	// the blend finds the depths it tests for.
	id<MTLFunction> ghostVertex			= [library newFunctionWithName:@"transparentVertexShader"];
	id<MTLFunction> ghostWideLineVertex	= [library newFunctionWithName:@"transparentWideLineVertexShader"];

	descriptor.vertexFunction = ghostVertex;
	descriptor.fragmentFunction = [library newFunctionWithName:@"ghostPrepassFragmentShader"];
	descriptor.vertexDescriptor = vertexDescriptor;

	id<MTLRenderPipelineState> ghostPrepassPipeline = [device newRenderPipelineStateWithDescriptor:descriptor
																							 error:&error];

	descriptor.vertexFunction = ghostWideLineVertex;
	descriptor.vertexDescriptor = nil;

	id<MTLRenderPipelineState> ghostPrepassWideLinePipeline = [device newRenderPipelineStateWithDescriptor:descriptor
																									 error:&error];

	// Where no transparent part is, ghosts blend as other parts do.
	setPartBlending(descriptor.colorAttachments[0]);
	descriptor.vertexFunction = ghostVertex;
	descriptor.fragmentFunction = [library newFunctionWithName:@"ghostFragmentShader"];
	descriptor.vertexDescriptor = vertexDescriptor;

	id<MTLRenderPipelineState> ghostPipeline = [device newRenderPipelineStateWithDescriptor:descriptor error:&error];

	descriptor.vertexFunction = ghostWideLineVertex;
	descriptor.fragmentFunction = [library newFunctionWithName:@"ghostWideLineFragmentShader"];
	descriptor.vertexDescriptor = nil;

	id<MTLRenderPipelineState> ghostWideLinePipeline = [device newRenderPipelineStateWithDescriptor:descriptor
																							  error:&error];

	// The blend gets premultiplied colors.
	MTLRenderPipelineColorAttachmentDescriptor *colorAttachment = descriptor.colorAttachments[0];
	colorAttachment.writeMask = MTLColorWriteMaskAll;
	colorAttachment.blendingEnabled = YES;
	colorAttachment.rgbBlendOperation = MTLBlendOperationAdd;
	colorAttachment.alphaBlendOperation = MTLBlendOperationAdd;
	colorAttachment.sourceRGBBlendFactor = MTLBlendFactorOne;
	colorAttachment.sourceAlphaBlendFactor = MTLBlendFactorOne;
	colorAttachment.destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
	colorAttachment.destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
	descriptor.vertexFunction = [library newFunctionWithName:@"transparencyResolveVertexShader"];
	descriptor.fragmentFunction = [library newFunctionWithName:@"transparencyResolveFragmentShader"];

	id<MTLRenderPipelineState> resolvePipeline = [device newRenderPipelineStateWithDescriptor:descriptor error:&error];

	descriptor.fragmentFunction = [library newFunctionWithName:@"transparencyResolveFastFragmentShader"];

	id<MTLRenderPipelineState> resolveFastPipeline = [device newRenderPipelineStateWithDescriptor:descriptor
																							error:&error];

	if (	clearPipeline == nil || listPipeline == nil || wideLinePipeline == nil
		||	ghostPrepassPipeline == nil || ghostPrepassWideLinePipeline == nil
		||	ghostPipeline == nil || ghostWideLinePipeline == nil || resolvePipeline == nil
		||	resolveFastPipeline == nil) {
		NSLog(@"Error occurred when creating transparency pipeline states: %@", error);
		return;
	}

	_transparentClearPipelineState = clearPipeline;
	_transparentPipelineState = listPipeline;
	_transparentWideLinePipelineState = wideLinePipeline;
	_ghostPrepassPipelineState = ghostPrepassPipeline;
	_ghostPrepassWideLinePipelineState = ghostPrepassWideLinePipeline;
	_ghostListPipelineState = ghostPipeline;
	_ghostListWideLinePipelineState = ghostWideLinePipeline;
	_transparentResolvePipelineState = resolvePipeline;
	_transparentResolveFastPipelineState = resolveFastPipeline;

} // end setupTransparency:vertexDescriptor:


//========== setupHighlights ===================================================
//
// Purpose:		Starts making what draws the band around highlighted parts, on
//				another thread, and draws again once it is made.
//
// Notes:		Runs when a frame first has a highlighted part, so a host that
//				never highlights a part makes none of it. Only the first call
//				does anything. Making the band's kernels can take many seconds
//				on older GPUs, so it must not hold up the drawing thread.
//
//==============================================================================
- (void)setupHighlights
{
	if (_highlightSetupTried) { return; }
	_highlightSetupTried = YES;

	if (bandsSupported(MetalGPU.device) == NO) { return; }

	__weak LDrawRenderer *weakSelf = self;

	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		if (makeHighlightStates()) {
			[weakSelf requestRedisplayLater];
		}
	});

} // end setupHighlights


//========== makeHighlightStates ===============================================
//
// Purpose:		Makes what draws the band around highlighted parts: a pipeline
//				that draws a highlight's mask, four that find the nearest pixel
//				of each part and the tiles with band in them, and one that
//				draws the band on those tiles over the finished frame, with the
//				depth tests for the band in front and behind. Returns whether
//				all of it was made.
//
// Notes:		Frames read these under the drawing lock, so they are set under
//				it too, all at once.
//
//==============================================================================
static BOOL makeHighlightStates(void)
{
	id<MTLDevice>				device				= MetalGPU.device;
	id<MTLLibrary>				library				= [LDrawRenderMetalResources defaultLibraryForDevice:device];
	MTLVertexDescriptor			*vertexDescriptor	= newPartVertexDescriptor();
	MTLRenderPipelineDescriptor	*descriptor			= [MTLRenderPipelineDescriptor new];
	NSError						*error				= nil;

	descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatR32Float;
	descriptor.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
	descriptor.vertexFunction = [library newFunctionWithName:@"highlightMaskVertexShader"];
	descriptor.fragmentFunction = [library newFunctionWithName:@"highlightMaskFragmentShader"];
	descriptor.vertexDescriptor = vertexDescriptor;

	id<MTLRenderPipelineState> maskPipeline = [device newRenderPipelineStateWithDescriptor:descriptor error:&error];

	id<MTLComputePipelineState> resetPipeline =
		[device newComputePipelineStateWithFunction:[library newFunctionWithName:@"highlightResetKernel"]
											  error:&error];
	id<MTLComputePipelineState> classifyPipeline =
		[device newComputePipelineStateWithFunction:[library newFunctionWithName:@"highlightClassifyKernel"]
											  error:&error];
	id<MTLComputePipelineState> selectPipeline =
		[device newComputePipelineStateWithFunction:[library newFunctionWithName:@"highlightSelectKernel"]
											  error:&error];
	id<MTLComputePipelineState> nearestPipeline =
		[device newComputePipelineStateWithFunction:[library newFunctionWithName:@"highlightNearestKernel"]
											  error:&error];

	// The band draws over the resolved frame, one sample a pixel.
	descriptor = [MTLRenderPipelineDescriptor new];
	descriptor.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
	descriptor.depthAttachmentPixelFormat = DepthStencilPixelFormat;
	descriptor.stencilAttachmentPixelFormat = DepthStencilPixelFormat;
	descriptor.vertexFunction = [library newFunctionWithName:@"highlightBandVertexShader"];
	descriptor.fragmentFunction = [library newFunctionWithName:@"highlightBandFragmentShader"];
	setPartBlending(descriptor.colorAttachments[0]);

	id<MTLRenderPipelineState> bandPipeline = [device newRenderPipelineStateWithDescriptor:descriptor error:&error];

	// A whole tile runs in one group of threads.
	if (maskPipeline == nil || resetPipeline == nil || classifyPipeline == nil || selectPipeline == nil
		|| nearestPipeline == nil || bandPipeline == nil
		|| classifyPipeline.maxTotalThreadsPerThreadgroup < HighlightTileSide * HighlightTileSide
		|| selectPipeline.maxTotalThreadsPerThreadgroup < HighlightSelectSide * HighlightSelectSide
		|| nearestPipeline.maxTotalThreadsPerThreadgroup < HighlightTileSide * HighlightTileSide) {
		NSLog(@"Error occurred when creating highlight pipeline states: %@", error);
		return NO;
	}

	MTLDepthStencilDescriptor *depthDescriptor = [MTLDepthStencilDescriptor new];

	depthDescriptor.depthCompareFunction = MTLCompareFunctionLess;
	depthDescriptor.depthWriteEnabled = YES;
	id<MTLDepthStencilState> maskDepth = [device newDepthStencilStateWithDescriptor:depthDescriptor];

	depthDescriptor.depthCompareFunction = MTLCompareFunctionLessEqual;
	depthDescriptor.depthWriteEnabled = NO;
	id<MTLDepthStencilState> shownDepth = [device newDepthStencilStateWithDescriptor:depthDescriptor];

	depthDescriptor.depthCompareFunction = MTLCompareFunctionGreater;
	id<MTLDepthStencilState> hiddenDepth = [device newDepthStencilStateWithDescriptor:depthDescriptor];

	[drawingLock() lock];
	_highlightMaskDepthState = maskDepth;
	_highlightShownDepthState = shownDepth;
	_highlightHiddenDepthState = hiddenDepth;
	_highlightMaskPipelineState = maskPipeline;
	_highlightResetPipelineState = resetPipeline;
	_highlightClassifyPipelineState = classifyPipeline;
	_highlightSelectPipelineState = selectPipeline;
	_highlightNearestPipelineState = nearestPipeline;
	_highlightBandPipelineState = bandPipeline;
	[drawingLock() unlock];

	return YES;

} // end makeHighlightStates


//========== tileStorageMode ===================================================
//
// Purpose:		The storage for a render target its pass never stores: only in
//				tile memory on Apple GPUs, until the renderer's targets are kept
//				in memory.
//
//==============================================================================
static MTLStorageMode tileStorageMode(id<MTLDevice> device, LDrawRendererMetalDrawState *state)
{
	if (state.targetsInMemory) {
		return MTLStorageModePrivate;
	}
	if (@available(macOS 11.0, *)) {
		if ([device supportsFamily:MTLGPUFamilyApple1]) {
			return MTLStorageModeMemoryless;
		}
	}
	return MTLStorageModePrivate;
}


//========== hadTooMuchGeometry ================================================
//
// Purpose:		Whether a command buffer failed because its geometry did not fit
//				the GPU's room for targets only in tile memory. With the targets
//				in memory too, the same drawing works.
//
//==============================================================================
static BOOL hadTooMuchGeometry(id<MTLCommandBuffer> buffer)
{
	return	buffer.status == MTLCommandBufferStatusError
		&&	[buffer.error.domain isEqualToString:MTLCommandBufferErrorDomain]
		&&	buffer.error.code == MTLCommandBufferErrorMemoryless;
}


//========== newMultisampleTexture ============================================
//
// Purpose:		Makes a multisample render target in the storage given.
//
//==============================================================================
static id<MTLTexture> newMultisampleTexture(MTLPixelFormat format, CGSize size, MTLStorageMode storage,
											NSString *label)
{
	id<MTLDevice>			device		= MetalGPU.device;
	MTLTextureDescriptor	*descriptor	= nil;

	descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format
																	width:size.width
																   height:size.height
																mipmapped:NO];

	descriptor.sampleCount = MSAASampleCount;
	descriptor.textureType = MTLTextureType2DMultisample;
	descriptor.usage = MTLTextureUsageRenderTarget;
	descriptor.storageMode = storage;

	id<MTLTexture> texture = [device newTextureWithDescriptor:descriptor];
	[texture setLabel:label];
	return texture;
}


//========== createTexturesForSize: ============================================
//
// Purpose:		Create or update MSAA color and depth textures for the given
//				size, and again once the targets are kept in memory.
//
//==============================================================================
- (void)createTexturesForSize:(CGSize)size
{
	LDrawRendererMetalDrawState	*state		= metalDrawState(self);
	MTLStorageMode				storage		= tileStorageMode(MetalGPU.device, state);

	if (CGSizeEqualToSize(size, state.lastDrawableSize) && state.msaaColorTexture.storageMode == storage) {
		return;
	}

	state.msaaColorTexture = newMultisampleTexture(MTLPixelFormatBGRA8Unorm, size, storage, @"MSAA Color Texture");
	state.depthTexture = newMultisampleTexture(DepthStencilPixelFormat, size, storage, @"Depth Texture");
	state.lastDrawableSize = size;
}


//========== createOffscreenTexturesForSize: ===================================
//
// Purpose:		Create or update the MSAA textures for pictures. Kept apart from
//				the view's, so a picture of another size does not rebuild them.
//
//==============================================================================
- (void)createOffscreenTexturesForSize:(CGSize)size
{
	LDrawRendererMetalDrawState	*state		= metalDrawState(self);
	MTLStorageMode				storage		= tileStorageMode(MetalGPU.device, state);

	if (CGSizeEqualToSize(size, state.offscreenSize) && state.offscreenColorTexture.storageMode == storage) {
		return;
	}

	state.offscreenColorTexture = newMultisampleTexture(MTLPixelFormatBGRA8Unorm, size, storage,
														@"Offscreen Color Texture");
	state.offscreenDepthTexture = newMultisampleTexture(DepthStencilPixelFormat, size, storage,
														@"Offscreen Depth Texture");
	state.offscreenSize = size;
}


//========== newMaskDepthTexture ===============================================
//
// Purpose:		Makes the depth target of the band's masks.
//
//==============================================================================
static id<MTLTexture> newMaskDepthTexture(NSUInteger width, NSUInteger height, MTLStorageMode storage)
{
	MTLTextureDescriptor	*descriptor	= nil;

	descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float
																	width:width
																   height:height
																mipmapped:NO];
	descriptor.usage		= MTLTextureUsageRenderTarget;
	descriptor.storageMode	= storage;

	return [MetalGPU.device newTextureWithDescriptor:descriptor];
}


//========== prepareHighlightTexturesForWidth:height: ==========================
//
// Purpose:		Makes sure the band's textures and tiles hold an area this many
//				pixels wide and high. They only grow, a little past what is
//				asked, so a part that moves does not make them again each frame.
//
//==============================================================================
- (void)prepareHighlightTexturesForWidth:(NSUInteger)width height:(NSUInteger)height
{
	LDrawRendererMetalDrawState	*state		= metalDrawState(self);
	id<MTLTexture>				nearest		= state.highlightNearest;
	id<MTLDevice>				device		= MetalGPU.device;
	MTLStorageMode				storage		= tileStorageMode(device, state);
	MTLTextureDescriptor		*descriptor	= nil;

	if (nearest != nil && nearest.width >= width && nearest.height >= height) {
		if (state.highlightMaskDepth.storageMode != storage) {
			state.highlightMaskDepth = newMaskDepthTexture(nearest.width, nearest.height, storage);
		}
		return;
	}
	width	= MAX(width, nearest.width) + 64;
	height	= MAX(height, nearest.height) + 64;

	descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR32Float
																	width:width
																   height:height
																mipmapped:NO];
	descriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
	descriptor.storageMode = MTLStorageModePrivate;
	state.highlightMasks = @[ [device newTextureWithDescriptor:descriptor],
							  [device newTextureWithDescriptor:descriptor],
							  [device newTextureWithDescriptor:descriptor] ];

	state.highlightMaskDepth = newMaskDepthTexture(width, height, storage);

	descriptor.pixelFormat = MTLPixelFormatRGBA32Float;
	descriptor.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
	descriptor.storageMode = MTLStorageModePrivate;
	state.highlightNearest = [device newTextureWithDescriptor:descriptor];
	descriptor.pixelFormat = MTLPixelFormatRG32Float;
	state.highlightNearestMore = [device newTextureWithDescriptor:descriptor];

	NSUInteger tiles = ((width + HighlightTileSide - 1) / HighlightTileSide)
					 * ((height + HighlightTileSide - 1) / HighlightTileSide);

	state.highlightClasses = [device newBufferWithLength:tiles * sizeof(uint32_t)
												 options:MTLResourceStorageModePrivate];
	state.highlightTiles = [device newBufferWithLength:tiles * sizeof(vector_uint2)
											   options:MTLResourceStorageModePrivate];
	// A packed_ushort3 for each tile.
	state.highlightSearchTiles = [device newBufferWithLength:tiles * 3 * sizeof(uint16_t)
													 options:MTLResourceStorageModePrivate];
	if (state.highlightDraw == nil) {
		state.highlightDraw = [device newBufferWithLength:sizeof(MTLDrawPrimitivesIndirectArguments)
												  options:MTLResourceStorageModePrivate];
		state.highlightSearch = [device newBufferWithLength:sizeof(MTLDispatchThreadgroupsIndirectArguments)
													options:MTLResourceStorageModePrivate];
	}

} // end prepareHighlightTexturesForWidth:height:


//========== highlightFrameDepthForSize: =======================================
//
// Purpose:		The texture the frame's render pass keeps its depth in, for the
//				band's pass, this many pixels wide and high. Nil unless the
//				last frame had a highlight.
//
//==============================================================================
- (id<MTLTexture>)highlightFrameDepthForSize:(CGSize)size
{
	LDrawRendererMetalDrawState	*state	= metalDrawState(self);
	id<MTLTexture>				depth	= state.highlightFrameDepth;

	if (state.highlightsDrawn == NO) {
		return nil;
	}
	if (depth == nil || depth.width != size.width || depth.height != size.height)
	{
		MTLTextureDescriptor *descriptor =
			[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:DepthStencilPixelFormat
															   width:size.width
															  height:size.height
														   mipmapped:NO];
		descriptor.usage = MTLTextureUsageRenderTarget;
		descriptor.storageMode = MTLStorageModePrivate;
		depth = [MetalGPU.device newTextureWithDescriptor:descriptor];
		state.highlightFrameDepth = depth;
	}
	return depth;

} // end highlightFrameDepthForSize:


//========== mtkView:drawableSizeWillChange: ===================================
//
// Purpose:		Called whenever the view orientation, layout, or size changes.
//
//==============================================================================
- (void)mtkView:(nonnull MTKView *)view drawableSizeWillChange:(CGSize)size
{
	// Use bounds, not visibleRect: the surface covers the whole view.
	CGSize surfaceSize = view.bounds.size;

	if (surfaceSize.width > 0 && surfaceSize.height > 0)
	{
		[self setGraphicsSurfaceSize:V2MakeSize(surfaceSize.width, surfaceSize.height)];
	}

} // end mtkView:drawableSizeWillChange:


#pragma mark -
#pragma mark DRAWING
#pragma mark -

//========== drawInMTKView: ====================================================
//
// Purpose:		Draw the LDraw content of the view.
//
//==============================================================================
- (void)drawInMTKView:(nonnull MTKView *)view
{
	NSDate			*startTime			= nil;
	NSTimeInterval	drawTime			= 0;
	BOOL			considerFastDraw	= NO;
	BOOL			boundsOnly			= NO;

	// Metal cannot make the textures for a view this big, so it is not drawn.
	if (view.drawableSize.width > MaxTextureSize || view.drawableSize.height > MaxTextureSize) {
		return;
	}

	// Wait to ensure only a maximum of `MaxBuffersInFlight` frames are being processed by the GPU at any time.
	// This prevents the CPU from overwriting buffer data still in use by the GPU, avoiding rendering artifacts.
	dispatch_semaphore_wait(_inFlightSemaphore, DISPATCH_TIME_FOREVER);

	startTime	= [NSDate date];

	// We may need to simplify large models during interactive manipulation.
	considerFastDraw =		self->isTrackingDrag
						||	self->isGesturing
						||	(	[self->fileBeingDrawn respondsToSelector:@selector(draggingDirectives)]
							 &&	[(id)self->fileBeingDrawn draggingDirectives] != nil
							);
#if DEBUG_DRAWING == 0
	if (considerFastDraw && self->detailMode == LDrawDetailFast)
	{
		boundsOnly = YES;
	}
#endif //DEBUG_DRAWING

	id<MTLCommandBuffer> commandBuffer = [_commandQueue commandBuffer];
	commandBuffer.label = @"Drawable Command Buffer";
	if (!commandBuffer) {
		dispatch_semaphore_signal(_inFlightSemaphore);
		return;
	}

	id<CAMetalDrawable> currentDrawable = view.currentDrawable;
	if (!currentDrawable) {
		dispatch_semaphore_signal(_inFlightSemaphore);
		return;
	}

	// Create or update textures if needed
	[self createTexturesForSize:view.drawableSize];

	LDrawRendererMetalDrawState	*state	= metalDrawState(self);
	BOOL						usesLists	= state.viewSorting != LDrawTransparencySortingOff;
	LDrawTransparentLists		*lists		= usesLists ? transparentListsOfState(state, NO) : nil;

	lists.sortsFewerLayers = state.viewSorting == LDrawTransparencySortingFast;

	if ([self encodeDrawWithCommandBuffer:commandBuffer
					   multisampleTexture:state.msaaColorTexture
							 depthTexture:state.depthTexture
						   resolveTexture:currentDrawable.texture
							   clearColor:[self clearColor]
							   boundsOnly:boundsOnly
						 transparentLists:lists
							   highlights:YES] == NO)
	{
		dispatch_semaphore_signal(_inFlightSemaphore);
		return;
	}

	// Lists a frame did not need let go of their buffers.
	if (lists.frameHasTransparentParts == NO) {
		[lists releaseBuffers];
	}

	// present the drawable and buffer, unless the view presents with its transaction
	if (view.presentsWithTransaction == NO) {
		[commandBuffer presentDrawable:currentDrawable];
	}

	// Add a completion handler that signals the semaphore when the GPU is done with this frame.
	// This indicates that we can change the buffer contents without corrupting any rendering.
	// IMPORTANT: This must be added BEFORE commit, not after!
	__block dispatch_semaphore_t block_sema = _inFlightSemaphore;
	__weak LDrawRenderer		*weakSelf	= self;
	id<MTLBuffer>				counters	= lists.frameUsesLists ? lists.counters : nil;
	struct TransparencyUniform	uniform		= lists.uniform;
	void						(^timed)(LDrawFrameGPUTimes) = state.frameGPUTimesHandler;
	id<MTLCommandBuffer>		bandCommands = state.highlightCommands;

	state.highlightCommands = nil;
	[commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> buffer) {
		// A frame or band with too much geometry for targets only in tile
		// memory is drawn again with the targets in memory too. Set before
		// the error goes out, so its handler sees the change.
		if (	(hadTooMuchGeometry(buffer) || hadTooMuchGeometry(bandCommands))
			&&	state.targetsInMemory == NO)
		{
			state.targetsInMemory = YES;
			[weakSelf requestRedisplayLater];
		}
		if (buffer.status == MTLCommandBufferStatusError) {
			reportGPUError(buffer.error, NO);
		}
		// A failed frame has no real times.
		if (	timed != nil
			&&	buffer.status == MTLCommandBufferStatusCompleted
			&&	buffer.GPUEndTime > buffer.GPUStartTime)
		{
			LDrawFrameGPUTimes times = { buffer.GPUStartTime, buffer.GPUEndTime, 0.0, 0.0 };

			// The frame waits for the band's work, so that is done by now
			// unless it failed.
			if (bandCommands.status == MTLCommandBufferStatusCompleted) {
				times.bandStart	= bandCommands.GPUStartTime;
				times.bandEnd	= bandCommands.GPUEndTime;
			}
			timed(times);
		}

		// A frame that ran out of room for transparent fragments is drawn
		// again with more, unless the lists already have the most room they
		// can.
		if (	counters != nil
			&&	[lists finishFrameWithCounters:counters uniform:uniform]
			&&	[LDrawTransparentLists canGrowBeyondUniform:uniform])
		{
			[weakSelf requestRedisplayLater];
		}
		dispatch_semaphore_signal(block_sema);
	}];

	// send the commands to the GPU
	[commandBuffer commit];

	state.framesDrawn += 1;
	if (lists.memoryLength > 0) {
		[self releaseUnneededListRoomWhenIdle];
	}

	// Presenting after the commands are scheduled is what puts the picture in
	// the same transaction as the drawing over it.
	if (view.presentsWithTransaction) {
		[commandBuffer waitUntilScheduled];
		[currentDrawable present];
	}

	// If we just did a full draw, see whether interactive manipulation should
	// drop to bounds-only on the next frame.
	drawTime = -[startTime timeIntervalSinceNow];
	if (considerFastDraw == NO)
	{
		if ( drawTime > SIMPLIFICATION_THRESHOLD )
			detailMode = LDrawDetailFast;
		else
			detailMode = LDrawDetailNormal;
	}

	// Timing info
	framesSinceStartTime++;
#if DEBUG_DRAWING
	NSTimeInterval timeSinceMark = [NSDate timeIntervalSinceReferenceDate] - fpsStartTime;
	if (timeSinceMark > 5)
	{	// reset periodically
		fpsStartTime = [NSDate timeIntervalSinceReferenceDate];
		framesSinceStartTime = 0;
		NSLog(@"fps = ????????, period = ????????, draw time: %f", drawTime);
	}
	else
	{
		CGFloat framesPerSecond = framesSinceStartTime / timeSinceMark;
		CGFloat period = timeSinceMark / framesSinceStartTime;
		NSLog(@"fps = %f, period = %f, draw time: %f", framesPerSecond, period, drawTime);
	}
#endif //DEBUG_DRAWING

} // end drawInMTKView:


//========== requestRedisplayLater =============================================
//
// Purpose:		Asks the delegate for another frame, from the main queue, so it
//				is safe while drawing and on any thread.
//
//==============================================================================
- (void)requestRedisplayLater
{
	__weak LDrawRenderer *weakSelf = self;

	dispatch_async(dispatch_get_main_queue(), ^{
		LDrawRenderer *renderer = weakSelf;

		if (renderer != nil) {
			[renderer->delegate LDrawRendererNeedsRedisplay:renderer];
		}
	});

} // end requestRedisplayLater


//========== releaseUnneededListRoomWhenIdle ===================================
//
// Purpose:		Once the view has drawn no frame for a while, its lists let go
//				of fragment room the last frame did not need. A close-up can
//				make a lot of it, and the frames that would shrink it may never
//				come.
//
// Notes:		Only one check waits at a time. One that finds new frames waits
//				again.
//
//==============================================================================
- (void)releaseUnneededListRoomWhenIdle
{
	LDrawRendererMetalDrawState	*state		= metalDrawState(self);
	NSUInteger					frame		= state.framesDrawn;
	__weak LDrawRenderer		*weakSelf	= self;

	if (state.listRoomCheckPending) {
		return;
	}

	state.listRoomCheckPending = YES;

	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(ListRoomIdleSeconds * NSEC_PER_SEC)),
				   dispatch_get_main_queue(), ^{
		LDrawRenderer *renderer = weakSelf;

		if (renderer == nil) {
			return;
		}

		LDrawRendererMetalDrawState *drawState = metalDrawState(renderer);

		drawState.listRoomCheckPending = NO;

		if (drawState.framesDrawn == frame) {
			[drawState.transparentLists releaseUnneededRoom];
		}
		else {
			[renderer releaseUnneededListRoomWhenIdle];
		}
	});

} // end releaseUnneededListRoomWhenIdle


//========== clearColor ========================================================
//
// Purpose:		The background color the view clears to.
//
//==============================================================================
- (MTLClearColor)clearColor
{
	float bgColor[4];
	if (metalDrawState(self).backgroundClear) {
		return MTLClearColorMake(0, 0, 0, 0);
	}
	if (backgroundColor[3] == 0.0) {
		// Default color. The host view sets the explicit RGBA via
		// `-setBackgroundColorRGBA:` (Phase 2g). Until that fires we
		// fall back to mid-gray so the renderer never reaches into
		// AppKit for `NSColor.controlBackgroundColor`.
		bgColor[0] = 0.93f;
		bgColor[1] = 0.93f;
		bgColor[2] = 0.93f;
		bgColor[3] = 1.0;
	} else {
		bgColor[0] = backgroundColor[0];
		bgColor[1] = backgroundColor[1];
		bgColor[2] = backgroundColor[2];
		bgColor[3] = backgroundColor[3];
	}

	return MTLClearColorMake(bgColor[0], bgColor[1], bgColor[2], bgColor[3]);

} // end clearColor


//========== encodeDrawWithCommandBuffer:... ===================================
//
// Purpose:		Encodes one frame of the directive into a render pass that
//				resolves into resolveTexture. Returns NO if there is no pass.
//
// Notes:		Transparent parts go into the lists, made ready when the
//				drawing finds some, or are blended one at a time without them.
//				Afterwards the lists tell whether there were any, and whether
//				they went into the lists.
//
//==============================================================================
- (BOOL)encodeDrawWithCommandBuffer:(id<MTLCommandBuffer>)commandBuffer
				 multisampleTexture:(id<MTLTexture>)multisampleTexture
					   depthTexture:(id<MTLTexture>)depthTexture
					 resolveTexture:(id<MTLTexture>)resolveTexture
						 clearColor:(MTLClearColor)clearColor
						 boundsOnly:(BOOL)boundsOnly
				   transparentLists:(LDrawTransparentLists *)lists
						 highlights:(BOOL)highlights
{
	MTLRenderPassDescriptor *renderPassDescriptor = MTLRenderPassDescriptor.renderPassDescriptor;
	if (renderPassDescriptor == nil) {
		return NO;
	}

	// Held until the drawing is encoded: it uses the shared state and builds
	// and draws the parts' shared meshes.
	[drawingLock() lock];

	// Until making the band's pipelines starts, a frame looks for highlighted parts, so the first one can start it.
	// A GPU without bands tints highlighted parts instead.
	CGSize			pixelSize	= CGSizeMake(multisampleTexture.width, multisampleTexture.height);
	BOOL			tinted		= highlights && bandsSupported(MetalGPU.device) == NO;
	BOOL			banded		= highlights && tinted == NO
								  && (_highlightBandPipelineState != nil || _highlightSetupTried == NO);
	id<MTLTexture>	frameDepth	= banded ? [self highlightFrameDepthForSize:pixelSize] : nil;

	renderPassDescriptor.colorAttachments[0].texture = multisampleTexture;
	renderPassDescriptor.colorAttachments[0].resolveTexture = resolveTexture;
	renderPassDescriptor.colorAttachments[0].loadAction = MTLLoadActionClear;
	renderPassDescriptor.colorAttachments[0].storeAction = MTLStoreActionMultisampleResolve;
	renderPassDescriptor.colorAttachments[0].clearColor = clearColor;

	renderPassDescriptor.depthAttachment.texture = depthTexture;
	renderPassDescriptor.depthAttachment.loadAction = MTLLoadActionClear;
	renderPassDescriptor.depthAttachment.storeAction = MTLStoreActionDontCare;
	renderPassDescriptor.depthAttachment.clearDepth = 1.0;

	// Whether this frame has a highlight is known only once the parts are drawn,
	// too late to leave the texture out, and with it the depth must be resolved.
	if (frameDepth != nil) {
		renderPassDescriptor.depthAttachment.resolveTexture = frameDepth;
		renderPassDescriptor.depthAttachment.storeAction = MTLStoreActionMultisampleResolve;
	}

	renderPassDescriptor.stencilAttachment.texture = depthTexture;
	renderPassDescriptor.stencilAttachment.loadAction = MTLLoadActionClear;
	renderPassDescriptor.stencilAttachment.storeAction = MTLStoreActionDontCare;
	renderPassDescriptor.stencilAttachment.clearStencil = 0;

	id<MTLRenderCommandEncoder> renderEncoder = [commandBuffer renderCommandEncoderWithDescriptor:renderPassDescriptor];
	renderEncoder.label = @"Drawable Render Encoder";

	[renderEncoder setRenderPipelineState:_pipelineState];
	[renderEncoder setDepthStencilState:_depthStencilState];

	// Advance the buffer index for multiple buffering
	_currentUniformBufferIndex = (_currentUniformBufferIndex + 1) % MaxBuffersInFlight;
	id<MTLBuffer> vertexUniformBuffer = _vertexUniformBuffers[_currentUniformBufferIndex];

	struct VertexUniform vertexUniform;
	vertexUniform.model_view_matrix	= simd_matrix4x4_from_array_transposed([camera modelView]);
	vertexUniform.projection_matrix	= simd_matrix4x4_from_array_transposed([camera projection]);
	vertexUniform.normal_matrix		= simd_normal_matrix_from_matrix4x4(vertexUniform.model_view_matrix);
	vertexUniform.ghost_lightening	= metalDrawState(self).ghostLightening;

	void *vertexUniformBufferPointer = [vertexUniformBuffer contents];
	memcpy(vertexUniformBufferPointer, &vertexUniform, sizeof(vertexUniform));

	[renderEncoder setVertexBuffer:vertexUniformBuffer offset:0 atIndex:BufferIndexVertexUniforms];

	// Nothing is a ghost until the ghost pass says so; it restores this when it
	// is done. The vertex shader declares the binding, so it has to be present
	// for every draw in the pass.
	float ghostAlpha = 1.0f;
	[renderEncoder setVertexBytes:&ghostAlpha length:sizeof(ghostAlpha) atIndex:BufferIndexGhostAlpha];

	[renderEncoder setFragmentBuffer:metalDrawState(self).fragmentUniformBuffer
							  offset:0
							 atIndex:BufferIndexFragmentUniforms];
	[renderEncoder setVertexBuffer:metalDrawState(self).fragmentUniformBuffer
							offset:0
						   atIndex:BufferIndexLineLights];

	// DRAW!

	LDrawShaderRenderer *ren = [[LDrawShaderRenderer alloc] initWithEncoder:renderEncoder
																	  scale:[self zoomPercentageForViewport] / 100.
																  modelView:[camera modelView]
																 projection:[camera projection]];

	[lists beginFrame];

	// Kept here until the drawing is finished, since the session does not retain
	// it. Without the attribute ARC may let it go right after its last use here.
	NS_VALID_UNTIL_END_OF_SCOPE
	LDrawDLPrepareTransparentLists prepareLists = [self prepareTransparentLists:lists pixelSize:pixelSize];

	struct LDrawDLHighlightList *highlightList = NULL;

	[ren setBoundsOnlyDrawing:boundsOnly];
	[ren setDrawsPartsPlain:metalDrawState(self).partsPlain];
	[self applyHighlightTintsToShaderRenderer:ren tinted:tinted];
	[self applyOutlineToShaderRenderer:ren pixelSize:pixelSize];
	[self applyViewToShaderRenderer:ren pixelSize:pixelSize];
	[ren setPrepareTransparentLists:prepareLists];
	[self drawReferencePicturesInLayer:LDrawReferenceLayerBehind encoder:renderEncoder];
	[ren setFacingPipeline:_transparentFacingPipelineState facePipeline:_pipelineState];
	[ren setOpaquePipeline:_opaquePipelineState];
	[ren setGhostDepthPipeline:_ghostDepthPipelineState wideLinePipeline:_ghostDepthWideLinePipelineState];
	if (banded) {
		[ren setHighlightList:&highlightList];
	}
	[self->fileBeingDrawn drawSelf:ren];

	[ren finishDraw];

	[self drawReferencePicturesInLayer:LDrawReferenceLayerOver encoder:renderEncoder];
	[self drawMarqueeWithEncoder:renderEncoder];

	[renderEncoder endEncoding];

	// The first frame with a highlight has no depth kept for its band, so it asks
	// for another frame, which draws the band. The very first one also starts
	// making the band's pipelines, and those ask for a frame once they are made.
	if (banded) {
		BOOL drawn = highlightList != NULL && _highlightBandPipelineState != nil;

		if (drawn && metalDrawState(self).highlightsDrawn == NO) {
			[self requestRedisplayLater];
		}
		metalDrawState(self).highlightsDrawn = drawn;
	}
	if (highlightList != NULL)
	{
		if (frameDepth != nil) {
			[self drawHighlightBands:highlightList
					   commandBuffer:commandBuffer
						colorTexture:resolveTexture
						depthTexture:frameDepth];
		}
		else {
			[self setupHighlights];
		}
		LDrawDLHighlightListDestroy(highlightList);
	}

	[drawingLock() unlock];

	return YES;

} // end encodeDrawWithCommandBuffer:...


//========== drawHighlightBands:commandBuffer:colorTexture:depthTexture: =======
//
// Purpose:		Draws the band around the highlighted parts over the frame, its
//				color and the depth its render pass kept, in a pass of its own
//				at the end of the frame's command buffer.
//
// Notes:		A command buffer of its own, committed now and so run before
//				the frame's, draws each highlight's mask on the area around the
//				parts, finds the nearest pixel of each part in the tiles where a
//				band can be and lists those with band in them. The frame's
//				render pass does not wait for any of it: the masks come before
//				it, and the rest runs beside it.
//
//==============================================================================
- (void)drawHighlightBands:(struct LDrawDLHighlightList *)highlights
			 commandBuffer:(id<MTLCommandBuffer>)frameBuffer
			  colorTexture:(id<MTLTexture>)colorTexture
			  depthTexture:(id<MTLTexture>)depthTexture
{
	LDrawRendererMetalDrawState	*state			= metalDrawState(self);
	CGSize						pixelSize		= CGSizeMake(colorTexture.width, colorTexture.height);
	Size2						surfaceSize		= [self viewport].size;
	simd_float4x4				modelView		= simd_matrix4x4_from_array_transposed([camera modelView]);
	simd_float4x4				projection		= simd_matrix4x4_from_array_transposed([camera projection]);
	vector_float3				colors[HighlightLevelCount];
	BOOL						has[HighlightLevelCount];
	struct HighlightUniform		uniform;
	int							index;

	if (surfaceSize.width <= 0.0) {
		return;
	}
	memset(&uniform, 0, sizeof(uniform));
	colors[0] = state.highlightColor;
	colors[1] = state.hasSecondaryHighlightColor ? state.secondaryHighlightColor
												 : state.highlightColor * SecondaryHighlightShade;
	colors[2] = state.tertiaryHighlightColor;

	// A band reaches no farther than the tiles look.
	for (index = 0; index < HighlightLevelCount; ++index)
	{
		has[index]					= LDrawDLHighlightListHas(highlights, LDrawRenderHighlightPrimary + index);
		uniform.radius[index]		= MIN(HighlightWidths[index] * pixelSize.width / surfaceSize.width,
										  HighlightReachMost - 1);
		uniform.hidden_alpha[index]	= [self hiddenAlphaOfHighlight:LDrawRenderHighlightPrimary + index];
		uniform.depth_offset[index]	= [self depthOfFaceAt45DegreesAcross:uniform.radius[index]
															  pixelWidth:pixelSize.width];
		uniform.color[index]		= simd_make_float4(colors[index], 1.0f);
		uniform.has[index]			= has[index];
	}
	uniform.alert_color	= simd_make_float4(state.alertHighlightColor, 1.0f);
	uniform.crosses		= state.secondaryHighlightCrossesPrimary;
	uniform.reach		= (int)ceilf(MAX(uniform.radius[0], MAX(uniform.radius[1], uniform.radius[2]))) + 1;

	// The parts and the band around them, on the surface.
	CGRect area = LDrawDLHighlightListBounds(highlights, simd_mul(projection, modelView), pixelSize);

	area = CGRectIntersection(CGRectInset(CGRectIntegral(area), -(uniform.reach + 1), -(uniform.reach + 1)),
							  CGRectMake(0.0, 0.0, pixelSize.width, pixelSize.height));
	if (CGRectIsEmpty(area)) {
		return;
	}
	uniform.viewport	= simd_make_float2(pixelSize.width, pixelSize.height);
	uniform.origin		= simd_make_int2((int)area.origin.x, (int)area.origin.y);
	uniform.size		= simd_make_int2((int)area.size.width, (int)area.size.height);

	[self prepareHighlightTexturesForWidth:(NSUInteger)uniform.size.x height:(NSUInteger)uniform.size.y];

	// The same view, scaled so the area fills the mask.
	float			scaleX		= pixelSize.width / area.size.width;
	float			scaleY		= pixelSize.height / area.size.height;
	float			middleX		= (CGRectGetMidX(area) / pixelSize.width) * 2.0f - 1.0f;
	float			middleY		= 1.0f - (CGRectGetMidY(area) / pixelSize.height) * 2.0f;
	simd_float4x4	onArea		= simd_matrix(simd_make_float4(scaleX, 0.0f, 0.0f, 0.0f),
											  simd_make_float4(0.0f, scaleY, 0.0f, 0.0f),
											  simd_make_float4(0.0f, 0.0f, 1.0f, 0.0f),
											  simd_make_float4(-middleX * scaleX, -middleY * scaleY, 0.0f, 1.0f));
	struct VertexUniform maskView;

	memset(&maskView, 0, sizeof(maskView));
	maskView.model_view_matrix	= modelView;
	maskView.projection_matrix	= simd_mul(onArea, projection);

	id<MTLCommandBuffer>	commandBuffer	= [_commandQueue commandBuffer];
	MTLViewport				viewport		= { 0.0, 0.0, area.size.width, area.size.height, 0.0, 1.0 };
	MTLScissorRect			scissor			= { 0, 0, (NSUInteger)area.size.width, (NSUInteger)area.size.height };

	commandBuffer.label = @"Highlight Command Buffer";

	for (index = 0; index < HighlightLevelCount; ++index)
	{
		if (has[index] == NO) {
			continue;
		}
		MTLRenderPassDescriptor *maskPass = [MTLRenderPassDescriptor renderPassDescriptor];

		// Only the area, though the textures may be larger.
		maskPass.renderTargetWidth					= (NSUInteger)area.size.width;
		maskPass.renderTargetHeight					= (NSUInteger)area.size.height;
		maskPass.colorAttachments[0].texture		= state.highlightMasks[index];
		maskPass.colorAttachments[0].loadAction		= MTLLoadActionClear;
		maskPass.colorAttachments[0].storeAction	= MTLStoreActionStore;
		maskPass.colorAttachments[0].clearColor		= MTLClearColorMake(2.0, 0.0, 0.0, 0.0);
		maskPass.depthAttachment.texture			= state.highlightMaskDepth;
		maskPass.depthAttachment.loadAction			= MTLLoadActionClear;
		maskPass.depthAttachment.storeAction		= MTLStoreActionDontCare;
		maskPass.depthAttachment.clearDepth			= 1.0;

		id<MTLRenderCommandEncoder> maskEncoder = [commandBuffer renderCommandEncoderWithDescriptor:maskPass];

		maskEncoder.label = @"Highlight Mask Encoder";
		[maskEncoder setRenderPipelineState:_highlightMaskPipelineState];
		[maskEncoder setDepthStencilState:_highlightMaskDepthState];
		[maskEncoder setViewport:viewport];
		[maskEncoder setScissorRect:scissor];
		[maskEncoder setVertexBytes:&maskView length:sizeof(maskView) atIndex:BufferIndexVertexUniforms];
		LDrawDLHighlightListDrawTriangles(maskEncoder, highlights, LDrawRenderHighlightPrimary + index);
		[maskEncoder endEncoding];
	}

	// A mask with no part in it is not drawn this frame, so the kernels read
	// it only for the highlights the uniform says are there.
	id<MTLTexture>				primary		= state.highlightMasks[0];
	id<MTLTexture>				secondary	= state.highlightMasks[1];
	id<MTLTexture>				tertiary	= state.highlightMasks[2];
	MTLSize						one			= MTLSizeMake(1, 1, 1);
	MTLSize						tile		= MTLSizeMake(HighlightTileSide, HighlightTileSide, 1);
	MTLSize						grid		= MTLSizeMake((uniform.size.x + HighlightTileSide - 1) / HighlightTileSide,
														  (uniform.size.y + HighlightTileSide - 1) / HighlightTileSide,
														  1);
	MTLSize						selectGrid	= MTLSizeMake((grid.width + HighlightSelectSide - 1) / HighlightSelectSide,
														  (grid.height + HighlightSelectSide - 1) / HighlightSelectSide,
														  1);
	id<MTLComputeCommandEncoder> nearestEncoder = [commandBuffer computeCommandEncoder];

	nearestEncoder.label = @"Highlight Nearest Encoder";
	[nearestEncoder setBuffer:state.highlightDraw offset:0 atIndex:BufferIndexHighlightDraw];
	[nearestEncoder setBuffer:state.highlightSearch offset:0 atIndex:BufferIndexHighlightSearch];
	[nearestEncoder setComputePipelineState:_highlightResetPipelineState];
	[nearestEncoder dispatchThreadgroups:one threadsPerThreadgroup:one];
	[nearestEncoder setBytes:&uniform length:sizeof(uniform) atIndex:BufferIndexHighlightUniforms];
	[nearestEncoder setBuffer:state.highlightClasses offset:0 atIndex:BufferIndexHighlightClasses];
	[nearestEncoder setBuffer:state.highlightTiles offset:0 atIndex:BufferIndexHighlightTiles];
	[nearestEncoder setBuffer:state.highlightSearchTiles offset:0 atIndex:BufferIndexHighlightSearchTiles];
	[nearestEncoder setTexture:primary atIndex:0];
	[nearestEncoder setTexture:secondary atIndex:1];
	[nearestEncoder setTexture:tertiary atIndex:2];
	[nearestEncoder setComputePipelineState:_highlightClassifyPipelineState];
	[nearestEncoder dispatchThreadgroups:grid threadsPerThreadgroup:tile];
	[nearestEncoder setComputePipelineState:_highlightSelectPipelineState];
	[nearestEncoder dispatchThreadgroups:selectGrid
				   threadsPerThreadgroup:MTLSizeMake(HighlightSelectSide, HighlightSelectSide, 1)];
	[nearestEncoder setTexture:state.highlightNearest atIndex:2];
	[nearestEncoder setTexture:tertiary atIndex:3];
	[nearestEncoder setTexture:state.highlightNearestMore atIndex:4];
	[nearestEncoder setComputePipelineState:_highlightNearestPipelineState];
	[nearestEncoder dispatchThreadgroupsWithIndirectBuffer:state.highlightSearch
									  indirectBufferOffset:0
									 threadsPerThreadgroup:tile];
	[nearestEncoder endEncoding];
	[commandBuffer commit];
	state.highlightCommands = commandBuffer;

	// The bands, the tertiary one first and the primary last so each lies
	// over the ones below it, each in front of what is drawn and behind it.
	MTLRenderPassDescriptor *bandPass = [MTLRenderPassDescriptor renderPassDescriptor];

	bandPass.colorAttachments[0].texture		= colorTexture;
	bandPass.colorAttachments[0].loadAction		= MTLLoadActionLoad;
	bandPass.colorAttachments[0].storeAction	= MTLStoreActionStore;
	bandPass.depthAttachment.texture			= depthTexture;
	bandPass.depthAttachment.loadAction			= MTLLoadActionLoad;
	bandPass.depthAttachment.storeAction		= MTLStoreActionDontCare;
	bandPass.stencilAttachment.texture			= depthTexture;
	bandPass.stencilAttachment.loadAction		= MTLLoadActionDontCare;
	bandPass.stencilAttachment.storeAction		= MTLStoreActionDontCare;

	id<MTLRenderCommandEncoder> renderEncoder = [frameBuffer renderCommandEncoderWithDescriptor:bandPass];

	renderEncoder.label = @"Highlight Band Encoder";
	[renderEncoder setRenderPipelineState:_highlightBandPipelineState];
	[renderEncoder setVertexBuffer:state.highlightTiles offset:0 atIndex:BufferIndexHighlightTiles];
	[renderEncoder setFragmentTexture:state.highlightNearest atIndex:0];
	[renderEncoder setFragmentTexture:state.highlightNearestMore atIndex:1];

	for (index = HighlightLevelCount - 1; index >= 0; --index)
	{
		if (has[index] == NO) {
			continue;
		}
		for (int shown = 1; shown >= 0; --shown)
		{
			uniform.level = index;
			uniform.shown = shown;
			[renderEncoder setDepthStencilState:shown ? _highlightShownDepthState : _highlightHiddenDepthState];
			[renderEncoder setVertexBytes:&uniform length:sizeof(uniform) atIndex:BufferIndexHighlightUniforms];
			[renderEncoder setFragmentBytes:&uniform length:sizeof(uniform) atIndex:BufferIndexHighlightUniforms];
			[renderEncoder drawPrimitives:MTLPrimitiveTypeTriangleStrip
						   indirectBuffer:state.highlightDraw
					 indirectBufferOffset:0];
		}
	}
	[renderEncoder endEncoding];

} // end drawHighlightBands:commandBuffer:colorTexture:depthTexture:


//========== hiddenAlphaOfHighlight: ============================================
//
// Purpose:		The alpha of a highlight's band where something hides the part.
//
//==============================================================================
- (float)hiddenAlphaOfHighlight:(LDrawRenderHighlight)highlight
{
	LDrawRendererMetalDrawState *state = metalDrawState(self);

	if (highlight == LDrawRenderHighlightNone) {
		return 0.0f;
	}
	if (highlight == LDrawRenderHighlightSecondary && state.hasSecondaryHighlightHiddenAlpha) {
		return state.secondaryHighlightHiddenAlpha;
	}
	return HighlightHiddenAlphas[highlight - LDrawRenderHighlightPrimary];

} // end hiddenAlphaOfHighlight:


//========== applyHighlightTintsToShaderRenderer:tinted: ========================
//
// Purpose:		Gives the shader renderer the colors to tint highlighted parts
//				in, the bands' own, or none when it draws bands.
//
//==============================================================================
- (void)applyHighlightTintsToShaderRenderer:(LDrawShaderRenderer *)ren tinted:(BOOL)tinted
{
	LDrawRendererMetalDrawState	*state	= metalDrawState(self);
	vector_float3				colors[4];
	float						tints[4 * 3];

	if (tinted == NO) {
		[ren setHighlightTints:NULL];
		return;
	}
	colors[0] = state.highlightColor;
	colors[1] = state.hasSecondaryHighlightColor ? state.secondaryHighlightColor
												 : state.highlightColor * SecondaryHighlightShade;
	colors[2] = state.tertiaryHighlightColor;
	colors[3] = state.alertHighlightColor;
	for (int index = 0; index < 4; ++index)
	{
		tints[index * 3 + 0] = colors[index].x;
		tints[index * 3 + 1] = colors[index].y;
		tints[index * 3 + 2] = colors[index].z;
	}
	[ren setHighlightTints:tints];

} // end applyHighlightTintsToShaderRenderer:tinted:


//========== applyOutlineToShaderRenderer:pixelSize: ===========================
//
// Purpose:		Has the drawing outline its parts -outlineWidth points wide, on
//				a surface of this many pixels, or draw its edge lines
//				-edgeLineWidth points wide. With both 0 it does nothing, and
//				the usual edge lines are drawn, unless -edgeLinesHidden leaves
//				them out.
//
//==============================================================================
- (void)applyOutlineToShaderRenderer:(LDrawShaderRenderer *)ren pixelSize:(CGSize)pixelSize
{
	CGFloat	width		= [self outlineWidth];
	BOOL	edgeColors	= NO;
	Size2	surfaceSize	= [self viewport].size;

	if (width <= 0.0 && [self edgeLinesHidden]) {
		struct LDrawDLWideLines none = { .hidden = 1 };

		[ren setWideLines:&none];
		return;
	}
	if (width <= 0.0) {
		width		= [self edgeLineWidth];
		edgeColors	= YES;
	}
	if (width <= 0.0 || surfaceSize.width <= 0.0 || _wideLinePipelineState == nil) {
		return;
	}

	struct LDrawDLWideLines lines = { 0 };

	lines.line_pipeline		= _wideLinePipelineState;
	lines.face_pipeline		= _pipelineState;
	// Never thinner than the lines it replaces.
	lines.width				= MAX(width * pixelSize.width / surfaceSize.width, 1.0);
	lines.viewport_size		= simd_make_float2(pixelSize.width, pixelSize.height);
	lines.face_bias_clamp	= [self depthOfFaceAt45DegreesAcross:lines.width * 0.5f
													  pixelWidth:pixelSize.width];
	lines.edge_colors		= edgeColors;

	[ren setWideLines:&lines];

} // end applyOutlineToShaderRenderer:pixelSize:


//========== applyViewToShaderRenderer:pixelSize: ==============================
//
// Purpose:		Has the drawing leave out the instanced parts and ghosts with
//				nothing in view, on a surface of this many pixels.
//
// Notes:		A line on the edge of a part reaches past the part's box, by
//				less than its width. Parts that near the view are still drawn.
//
//==============================================================================
- (void)applyViewToShaderRenderer:(LDrawShaderRenderer *)ren pixelSize:(CGSize)pixelSize
{
	Size2	surfaceSize	= [self viewport].size;
	CGFloat	lineWidth	= 1.0;		// in pixels

	if (surfaceSize.width > 0.0) {
		CGFloat widest = MAX([self outlineWidth], [self edgeLineWidth]);

		lineWidth = MAX(widest * pixelSize.width / surfaceSize.width, lineWidth);
	}

	CGFloat	margin = lineWidth + 1.0;

	[ren setViewReach:simd_make_float2(1.0 + 2.0 * margin / pixelSize.width,
									   1.0 + 2.0 * margin / pixelSize.height)];

} // end applyViewToShaderRenderer:pixelSize:


//========== prepareTransparentLists:pixelSize: =================================
//
// Purpose:		What a drawing calls when it finds transparent parts: it gets
//				these lists ready for a surface of this many pixels. Without
//				lists, nil, and the parts are blended one at a time.
//
//==============================================================================
- (LDrawDLPrepareTransparentLists)prepareTransparentLists:(LDrawTransparentLists *)lists pixelSize:(CGSize)pixelSize
{
	if (lists == nil || _transparentResolvePipelineState == nil) {
		return nil;
	}

	id<MTLRenderPipelineState> facePipeline = _pipelineState;

	return ^BOOL(struct LDrawDLTransparentLists *settings) {
		if ([lists prepareForPixelSize:pixelSize] == NO) {
			return NO;
		}

		settings->clear_pipeline					= _transparentClearPipelineState;
		settings->list_pipeline						= _transparentPipelineState;
		settings->list_wide_line_pipeline			= _transparentWideLinePipelineState;
		settings->ghost_prepass_pipeline			= _ghostPrepassPipelineState;
		settings->ghost_prepass_wide_line_pipeline	= _ghostPrepassWideLinePipelineState;
		settings->ghost_pipeline					= _ghostListPipelineState;
		settings->ghost_wide_line_pipeline			= _ghostListWideLinePipelineState;
		settings->resolve_pipeline					= lists.sortsFewerLayers ? _transparentResolveFastPipelineState
																			 : _transparentResolvePipelineState;
		settings->face_pipeline						= facePipeline;
		settings->heads								= lists.heads;
		settings->fragments							= lists.fragments;
		settings->counters							= lists.counters;
		settings->uniform							= lists.uniform;

		return YES;
	};

} // end prepareTransparentLists:pixelSize:


//========== depthOfFaceAt45DegreesAcross:pixelWidth: ==========================
//
// Purpose:		How much depth a face at 45 degrees to the eye covers across
//				this many pixels, on a surface this many pixels wide. Measured
//				at the rotation center, near the middle of the model.
//
// Notes:		0, which means no limit, when the camera gives nothing to
//				measure.
//
//==============================================================================
- (float)depthOfFaceAt45DegreesAcross:(float)pixels pixelWidth:(CGFloat)pixelWidth
{
	simd_float4x4	projection	= simd_matrix4x4_from_array_transposed([camera projection]);
	simd_float4x4	modelView	= simd_matrix4x4_from_array_transposed([camera modelView]);
	Point3			center		= [camera rotationCenter];
	simd_float4		eye			= simd_mul(modelView, simd_make_float4(center.x, center.y, center.z, 1.0f));

	// One unit across the screen, and one unit further from the eye.
	simd_float4		middle		= simd_mul(projection, eye);
	simd_float4		across		= simd_mul(projection, eye + simd_make_float4(1.0f, 0.0f, 0.0f, 0.0f));
	simd_float4		deeper		= simd_mul(projection, eye - simd_make_float4(0.0f, 0.0f, 1.0f, 0.0f));
	float			unitPixels	= fabsf(across.x / across.w - middle.x / middle.w) * pixelWidth * 0.5f;
	float			unitDepth	= fabsf(deeper.z / deeper.w - middle.z / middle.w);
	float			depth		= pixels / unitPixels * unitDepth;

	return (isfinite(depth) && depth > 0.0f) ? depth : 0.0f;

} // end depthOfFaceAt45DegreesAcross:pixelWidth:


//========== newImageWithPixelSize:transparent: ================================
//
// Purpose:		Draws the directive once, off screen, and returns the picture.
//
// Notes:		The camera must already be set up for a surface of the same
//				shape. Waits for the GPU. The pixels are premultiplied BGRA.
//
//==============================================================================
- (CGImageRef)newImageWithPixelSize:(CGSize)pixelSize transparent:(BOOL)transparent
{
	NSUInteger	width		= (NSUInteger)pixelSize.width;
	NSUInteger	height		= (NSUInteger)pixelSize.height;
	NSUInteger	bytesPerRow	= width * 4;

	if (width == 0 || height == 0 || width > MaxTextureSize || height > MaxTextureSize || _commandQueue == nil) {
		return NULL;
	}

	id<MTLDevice>			device		= MetalGPU.device;
	MTLTextureDescriptor	*descriptor	= nil;

	descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
																	width:width
																   height:height
																mipmapped:NO];
	descriptor.usage = MTLTextureUsageRenderTarget;
	descriptor.storageMode = MTLStorageModePrivate;

	id<MTLTexture>	resolveTexture	= [device newTextureWithDescriptor:descriptor];
	// A shared buffer can be read on every GPU; a shared texture cannot.
	id<MTLBuffer>	pixels			= [device newBufferWithLength:bytesPerRow * height
														  options:MTLResourceStorageModeShared];
	MTLClearColor	clearColor		= transparent ? MTLClearColorMake(0, 0, 0, 0) : [self clearColor];

	if (resolveTexture == nil || pixels == nil) {
		reportGPUError(rendererError(LDrawRendererErrorPictureMemory, @"No memory for the picture."), YES);
		return NULL;
	}

	[self createOffscreenTexturesForSize:pixelSize];
	LDrawRendererMetalDrawState * state = metalDrawState(self);

	// Drawn again while its transparent fragments do not fit in the lists.
	// When they cannot grow any more, it is drawn once more with the parts
	// blended one at a time, rather than with some missing.
	BOOL withoutLists = NO;

	for (NSUInteger attempt = 0; ; ++attempt)
	{
		LDrawTransparentLists *lists = withoutLists ? nil : transparentListsOfState(state, YES);

		dispatch_semaphore_wait(_inFlightSemaphore, DISPATCH_TIME_FOREVER);

		id<MTLCommandBuffer> commandBuffer = [_commandQueue commandBuffer];
		commandBuffer.label = @"Offscreen Command Buffer";

		// A picture shows the model, with no band around picked parts.
		BOOL encoded = commandBuffer != nil
					&& [self encodeDrawWithCommandBuffer:commandBuffer
									  multisampleTexture:state.offscreenColorTexture
											depthTexture:state.offscreenDepthTexture
										  resolveTexture:resolveTexture
											  clearColor:clearColor
											  boundsOnly:NO
										transparentLists:lists
											  highlights:NO];
		if (encoded == NO) {
			dispatch_semaphore_signal(_inFlightSemaphore);
			reportGPUError(rendererError(LDrawRendererErrorPictureNotEncoded, @"The picture was not encoded."), YES);
			return NULL;
		}

		id<MTLBlitCommandEncoder> blit = [commandBuffer blitCommandEncoder];
		[blit copyFromTexture:resolveTexture
				  sourceSlice:0
				  sourceLevel:0
				 sourceOrigin:MTLOriginMake(0, 0, 0)
				   sourceSize:MTLSizeMake(width, height, 1)
					 toBuffer:pixels
			destinationOffset:0
	   destinationBytesPerRow:bytesPerRow
	 destinationBytesPerImage:bytesPerRow * height];
		[blit endEncoding];

		__block dispatch_semaphore_t block_sema = _inFlightSemaphore;
		[commandBuffer addCompletedHandler:^(id<MTLCommandBuffer> buffer) {
			dispatch_semaphore_signal(block_sema);
		}];
		[commandBuffer commit];
		[commandBuffer waitUntilCompleted];

		if (commandBuffer.status != MTLCommandBufferStatusCompleted) {
			// Drawn again with the targets in memory too, which happens at most once.
			if (	hadTooMuchGeometry(commandBuffer)
				&&	state.offscreenColorTexture.storageMode == MTLStorageModeMemoryless)
			{
				state.targetsInMemory = YES;
				[self createOffscreenTexturesForSize:pixelSize];
				continue;
			}
			reportGPUError(commandBuffer.error, YES);
			return NULL;
		}

		if (lists.frameUsesLists == NO || [lists finishFrameWithCounters:lists.counters uniform:lists.uniform] == NO) {
			break;
		}

		// The lists grow on every try, so they reach their most room. The
		// count of tries is only a guard.
		if ([LDrawTransparentLists canGrowBeyondUniform:lists.uniform] == NO || attempt >= MaxPictureDraws) {
			withoutLists = YES;
		}
	}

	// The next picture keeps small lists, so pictures in a row do not make
	// them anew. Big ones let go of their buffers. The lists still tell about
	// the last draw that used them.
	LDrawTransparentLists *pictureLists = state.offscreenTransparentLists;

	if (pictureLists.frameHasTransparentParts == NO || pictureLists.memoryLength > PictureListsKeptBytes) {
		[pictureLists releaseBuffers];
	}

	NSData				*data		= [NSData dataWithBytes:pixels.contents length:bytesPerRow * height];
	CGDataProviderRef	provider	= CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
	CGColorSpaceRef		colorSpace	= CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGBitmapInfo		bitmapInfo	= kCGBitmapByteOrder32Little
									| (transparent ? kCGImageAlphaPremultipliedFirst : kCGImageAlphaNoneSkipFirst);
	CGImageRef			image		= CGImageCreate(width, height, 8, 32, bytesPerRow, colorSpace, bitmapInfo,
												provider, NULL, false, kCGRenderingIntentDefault);

	CGColorSpaceRelease(colorSpace);
	CGDataProviderRelease(provider);

	return image;

} // end newImageWithPixelSize:transparent:


//---------- newImageOfDirective:...cameraBounds:... -----------------[static]--
//
// Purpose:		A picture of a directive on a clear background. With camera
//				bounds it is in perspective, and centered on the box around
//				where the centered points are drawn.
//
// Notes:		One renderer is kept for every picture, because making one is
//				not cheap. It lets go of the directive afterwards.
//
//------------------------------------------------------------------------------
+ (CGImageRef)newImageOfDirective:(LDrawDirective *)directive
						   center:(Point3)center
				   zoomPercentage:(CGFloat)zoomPercentage
							 size:(CGSize)size
							scale:(CGFloat)scale
					 outlineWidth:(CGFloat)outlineWidth
					 cameraBounds:(Box3)cameraBounds
				   rotationCenter:(Point3)rotationCenter
				   centeredPoints:(nullable NSData *)centeredPoints
{
	static LDrawRenderer		*renderer	= nil;
	static LDrawPictureScroller	*scroller	= nil;

	BOOL		 isPerspective	= (V3EqualBoxes(cameraBounds, InvalidBox) == NO);
	NSUInteger	 pointCount		= centeredPoints.length / sizeof(Point3);

	if (directive == nil || size.width < 1.0 || size.height < 1.0 || scale <= 0.0) {
		return NULL;
	}

	// A picture bigger than a texture can be is drawn at a lower resolution.
	scale = MIN(scale, MaxTextureSize / MAX(size.width, size.height));

	if (renderer == nil) {
		scroller = [[LDrawPictureScroller alloc] init];
		renderer = [[LDrawRenderer alloc] initWithBounds:size];

		[renderer setDelegate:nil withScroller:scroller];
		[renderer setLDrawColor:[[LDrawColorLibrary sharedColorLibrary] colorForCode:LDrawCurrentColor]];
		[renderer prepareMetal];
	}

	// The renderer is shared, so each picture sets its own camera. The bounds
	// go before the directive, which places the camera from them.
	[renderer setProjectionMode:(isPerspective ? LDrawProjectionModePerspective : LDrawProjectionModeOrthographic)];
	[renderer setCameraBounds:cameraBounds];

	// The size first: the zoom and the scroll are worked out against it.
	[renderer setGraphicsSurfaceSize:V2MakeSize(size.width, size.height)];
	[renderer setLDrawDirective:directive];

	if (isPerspective) {
		[[renderer camera] setRotationCenter:rotationCenter];
	}

	[renderer setViewingAngle:ZeroPoint3];
	[renderer setZoomPercentage:zoomPercentage];
	[renderer scrollCenterToModelPoint:center];

	// In perspective the middle of the points is not drawn in the middle of
	// where they are drawn. A scroll moves them all alike, so center that.
	if (isPerspective && pointCount > 0) {
		Box2	drawn	= [renderer viewBoxForModelPoints:centeredPoints.bytes count:pointCount];
		Point3	middle	= [renderer modelPointForPoint:V2BoxMid(drawn) depthReferencePoint:center];

		[renderer scrollCenterToModelPoint:middle];
	}

	[renderer setOutlineWidth:outlineWidth];

	CGSize		pixelSize	= CGSizeMake(ceil(size.width * scale), ceil(size.height * scale));
	CGImageRef	picture		= [renderer newImageWithPixelSize:pixelSize transparent:YES];

	[renderer setLDrawDirective:nil];

	return picture;

} // end newImageOfDirective:...cameraBounds:...


//---------- newImageOfDirective:center:zoomPercentage:size:... ------[static]--
//
// Purpose:		A picture of a directive seen straight on with no perspective,
//				on a clear background.
//
//------------------------------------------------------------------------------
+ (CGImageRef)newImageOfDirective:(LDrawDirective *)directive
						   center:(Point3)center
				   zoomPercentage:(CGFloat)zoomPercentage
							 size:(CGSize)size
							scale:(CGFloat)scale
					 outlineWidth:(CGFloat)outlineWidth
{
	return [self newImageOfDirective:directive
							  center:center
					  zoomPercentage:zoomPercentage
								size:size
							   scale:scale
						outlineWidth:outlineWidth
						cameraBounds:InvalidBox
					  rotationCenter:ZeroPoint3
					  centeredPoints:nil];

} // end newImageOfDirective:center:zoomPercentage:size:scale:outlineWidth:


//---------- newPerspectiveImageOfDirective:center:... ---------------[static]--
//
// Purpose:		A picture of a directive in perspective, as a view draws it, on
//				a clear background.
//
//------------------------------------------------------------------------------
+ (CGImageRef)newPerspectiveImageOfDirective:(LDrawDirective *)directive
									  center:(Point3)center
							  zoomPercentage:(CGFloat)zoomPercentage
										size:(CGSize)size
									   scale:(CGFloat)scale
								outlineWidth:(CGFloat)outlineWidth
								cameraBounds:(Box3)cameraBounds
							  rotationCenter:(Point3)rotationCenter
							  centeredPoints:(NSData *)centeredPoints
{
	if (V3EqualBoxes(cameraBounds, InvalidBox)) {
		return NULL;
	}

	return [self newImageOfDirective:directive
							  center:center
					  zoomPercentage:zoomPercentage
								size:size
							   scale:scale
						outlineWidth:outlineWidth
						cameraBounds:cameraBounds
					  rotationCenter:rotationCenter
					  centeredPoints:centeredPoints];

} // end newPerspectiveImageOfDirective:center:...


//---------- prepareDrawingOfDirective: ------------------------------[static]--
//
// Purpose:		Draws a directive once off screen, so the meshes it draws with
//				are built now and views only reuse them.
//
//------------------------------------------------------------------------------
+ (void)prepareDrawingOfDirective:(LDrawDirective *)directive
{
	Box3		bounds	= [directive boundingBox3];
	CGImageRef	picture	= NULL;

	if (V3EqualBoxes(bounds, InvalidBox))
		return;

	// Big enough on screen that the renderer draws it in full, not as a box.
	picture = [self newImageOfDirective:directive
								 center:V3CenterOfBox(bounds)
						 zoomPercentage:100
								   size:CGSizeMake(128, 128)
								  scale:1
						   outlineWidth:0];
	if (picture != NULL)
		CGImageRelease(picture);

} // end prepareDrawingOfDirective:


//========== drawMarqueeWithEncoder: ===========================================
//
// Purpose:		Draws marquee selection box.
//
//==============================================================================
- (void)drawMarqueeWithEncoder:(id<MTLRenderCommandEncoder>)renderEncoder
{
	static id<MTLBuffer> vertexBuffer = nil;

	if (self->selectionMarquee.size.width != 0 &&
		self->selectionMarquee.size.height != 0)
	{
		Point2	from	= self->selectionMarquee.origin;
		Point2	to		= V2Make(V2BoxMaxX(self->selectionMarquee), V2BoxMaxY(self->selectionMarquee));
		Point2	p1		= [self convertPointToViewport:from];
		Point2	p2		= [self convertPointToViewport:to];
		Size2	vpSize	= self.viewport.size;

		float vertices[] = {
			p1.x, p1.y,
			p2.x, p1.y,
			p2.x, p2.y,
			p1.x, p2.y,
			p1.x, p1.y
		};

		// Setup only once
		if (vertexBuffer == nil)
		{
			vertexBuffer = [MetalGPU.device newBufferWithBytes:vertices
														length:sizeof(vertices)
													   options:MTLResourceStorageModeShared];
			vertexBuffer.label = @"Marquee vertex buffer";
		}

		float * vert_data = (float *)vertexBuffer.contents;
		memcpy(vert_data, &vertices, sizeof(vertices));

		[renderEncoder setRenderPipelineState:_marqueePipelineState];

		[renderEncoder setVertexBuffer:vertexBuffer offset:0 atIndex:0];
		[renderEncoder setVertexBytes:&vpSize length:sizeof(vpSize) atIndex:1];

		[renderEncoder drawPrimitives:MTLPrimitiveTypeLineStrip vertexStart:0 vertexCount:5];
	}

} // end drawMarqueeWithEncoder:


//========== drawReferencePicturesInLayer:encoder: =============================
//
// Purpose:		Draws the reference pictures of one layer, each as a quad, then
//				gives the encoder back the parts' pipeline and depth state.
//
//==============================================================================
- (void)drawReferencePicturesInLayer:(LDrawReferenceLayer)layer
							 encoder:(id<MTLRenderCommandEncoder>)renderEncoder
{
	NSArray<LDrawReferencePicture *>	*pictures	= metalDrawState(self).referencePictures;
	BOOL								drew		= NO;

	if (pictures.count == 0 || _referencePipelineState == nil) {
		return;
	}
	for (LDrawReferencePicture *picture in pictures) {
		id<MTLTexture>	texture	= (picture.layer == layer && picture.opacity > 0.0f) ? [picture texture] : nil;
		CGRect			source	= picture.sourceRect;

		if (texture == nil || CGRectIsEmpty(source)) {
			continue;
		}
		Point3	o		= picture.origin;
		Vector3	across	= picture.across;
		Vector3	down	= picture.down;
		double	width	= CGImageGetWidth(picture.image);
		double	height	= CGImageGetHeight(picture.image);
		float	u0		= CGRectGetMinX(source) / width;
		float	u1		= CGRectGetMaxX(source) / width;
		float	v0		= CGRectGetMinY(source) / height;
		float	v1		= CGRectGetMaxY(source) / height;

		// Top left, top right, bottom left, bottom right, as a strip.
		ReferencePictureVertex corners[4] = {
			{ simd_make_float4(o.x, o.y, o.z, 1.0f), simd_make_float2(u0, v0) },
			{ simd_make_float4(o.x + across.x, o.y + across.y, o.z + across.z, 1.0f), simd_make_float2(u1, v0) },
			{ simd_make_float4(o.x + down.x, o.y + down.y, o.z + down.z, 1.0f), simd_make_float2(u0, v1) },
			{ simd_make_float4(o.x + across.x + down.x, o.y + across.y + down.y, o.z + across.z + down.z, 1.0f),
			  simd_make_float2(u1, v1) },
		};
		ReferencePictureUniform uniform = {
			.paper_color	= picture.paperColor,
			.line_color		= picture.lineColor,
			.opacity		= MIN(MAX(picture.opacity, 0.0f), 1.0f),
			.lines_only		= picture.linesOnly ? 1u : 0u,
		};

		if (drew == NO) {
			[renderEncoder setRenderPipelineState:_referencePipelineState];
			[renderEncoder setDepthStencilState:_referenceDepthState];
			drew = YES;
		}
		[renderEncoder setVertexBytes:corners length:sizeof(corners) atIndex:BufferIndexReferencePicture];
		[renderEncoder setFragmentBytes:&uniform length:sizeof(uniform) atIndex:BufferIndexReferencePicture];
		[renderEncoder setFragmentTexture:texture atIndex:0];
		[renderEncoder drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
	}
	if (drew) {
		[renderEncoder setRenderPipelineState:_pipelineState];
		[renderEncoder setDepthStencilState:_depthStencilState];
	}

} // end drawReferencePicturesInLayer:encoder:


#pragma mark -
#pragma mark ACCESSORS
#pragma mark -

//========== setBackgroundColorRed:green:blue: =================================
//
// Purpose:		Sets the canvas background color.
//
//==============================================================================
- (void)setBackgroundColorRed:(float)red green:(float)green blue:(float)blue
{
	backgroundColor[0] = red;
	backgroundColor[1] = green;
	backgroundColor[2] = blue;
	backgroundColor[3] = 1.0;

	[self->delegate LDrawRendererNeedsRedisplay:self];
}


//========== setHighlightColorRed:green:blue: ==================================
//
// Purpose:		Sets the color of the band around highlighted parts.
//
//==============================================================================
- (void)setHighlightColorRed:(float)red green:(float)green blue:(float)blue
{
	metalDrawState(self).highlightColor = simd_make_float3(red, green, blue);

	[self->delegate LDrawRendererNeedsRedisplay:self];

} // end setHighlightColorRed:green:blue:


//========== setSecondaryHighlightColorRed:green:blue: =========================
//
// Purpose:		Gives the band around parts with the secondary highlight a color
//				of its own, used as it is.
//
//==============================================================================
- (void)setSecondaryHighlightColorRed:(float)red green:(float)green blue:(float)blue
{
	LDrawRendererMetalDrawState *state = metalDrawState(self);

	state.secondaryHighlightColor		= simd_make_float3(red, green, blue);
	state.hasSecondaryHighlightColor	= YES;

	[self->delegate LDrawRendererNeedsRedisplay:self];

} // end setSecondaryHighlightColorRed:green:blue:


//========== clearSecondaryHighlightColor ======================================
//
// Purpose:		Draws the secondary band in a darker shade of the highlight
//				color again.
//
//==============================================================================
- (void)clearSecondaryHighlightColor
{
	metalDrawState(self).hasSecondaryHighlightColor = NO;

	[self->delegate LDrawRendererNeedsRedisplay:self];

} // end clearSecondaryHighlightColor


//========== setSecondaryHighlightHiddenAlpha: =================================
//
// Purpose:		Gives the secondary band an alpha of its own where something
//				hides the part.
//
//==============================================================================
- (void)setSecondaryHighlightHiddenAlpha:(float)alpha
{
	LDrawRendererMetalDrawState *state = metalDrawState(self);

	state.secondaryHighlightHiddenAlpha		= MIN(MAX(alpha, 0.0f), 1.0f);
	state.hasSecondaryHighlightHiddenAlpha	= YES;

	[self->delegate LDrawRendererNeedsRedisplay:self];

} // end setSecondaryHighlightHiddenAlpha:


//========== clearSecondaryHighlightHiddenAlpha ================================
//
// Purpose:		Draws the hidden part of the secondary band as faint as usual
//				again.
//
//==============================================================================
- (void)clearSecondaryHighlightHiddenAlpha
{
	metalDrawState(self).hasSecondaryHighlightHiddenAlpha = NO;

	[self->delegate LDrawRendererNeedsRedisplay:self];

} // end clearSecondaryHighlightHiddenAlpha


//========== setSecondaryHighlightCrossesPrimary: ==============================
//
// Purpose:		Draws the secondary band across parts with the primary
//				highlight, or keeps it off them again.
//
//==============================================================================
- (void)setSecondaryHighlightCrossesPrimary:(BOOL)crosses
{
	metalDrawState(self).secondaryHighlightCrossesPrimary = crosses;

	[self->delegate LDrawRendererNeedsRedisplay:self];

} // end setSecondaryHighlightCrossesPrimary:


//========== setTertiaryHighlightColorRed:green:blue: ==========================
//
// Purpose:		Sets the color of the band around parts with the tertiary
//				highlight.
//
//==============================================================================
- (void)setTertiaryHighlightColorRed:(float)red green:(float)green blue:(float)blue
{
	metalDrawState(self).tertiaryHighlightColor = simd_make_float3(red, green, blue);

	[self->delegate LDrawRendererNeedsRedisplay:self];

} // end setTertiaryHighlightColorRed:green:blue:


//========== setAlertHighlightColorRed:green:blue: =============================
//
// Purpose:		Sets the color of the band around parts whose band is an alert,
//				at any level.
//
//==============================================================================
- (void)setAlertHighlightColorRed:(float)red green:(float)green blue:(float)blue
{
	metalDrawState(self).alertHighlightColor = simd_make_float3(red, green, blue);

	[self->delegate LDrawRendererNeedsRedisplay:self];

} // end setAlertHighlightColorRed:green:blue:


//========== setFrameGPUTimesHandler: ==========================================
//
// Purpose:		Has each frame drawn in a view report when the GPU worked on it
//				and on its band. The handler runs on a Metal completion thread.
//
//==============================================================================
- (void)setFrameGPUTimesHandler:(void (^)(LDrawFrameGPUTimes times))handler
{
	metalDrawState(self).frameGPUTimesHandler = handler;

} // end setFrameGPUTimesHandler:


//========== setDrawsPartsPlain: ===============================================
//
// Purpose:		Draws every part as itself: none faint, banded or marked. Off
//				until it is set.
//
//==============================================================================
- (void)setDrawsPartsPlain:(BOOL)plain
{
	metalDrawState(self).partsPlain = plain;

} // end setDrawsPartsPlain:


//========== setBackgroundClear: ===============================================
//
// Purpose:		Clears a view to nothing instead of the background color, so
//				what is behind the view shows where no part is drawn. Off until
//				it is set.
//
//==============================================================================
- (void)setBackgroundClear:(BOOL)clear
{
	metalDrawState(self).backgroundClear = clear;
	[self->delegate LDrawRendererNeedsRedisplay:self];

} // end setBackgroundClear:


//========== setGhostLightening: ===============================================
//
// Purpose:		Sets how far a faint part's color moves toward light gray, from
//				0 to 1. 0 until it is set.
//
//==============================================================================
- (void)setGhostLightening:(float)lightening
{
	metalDrawState(self).ghostLightening = MAX(0.0f, MIN(1.0f, lightening));

	[self->delegate LDrawRendererNeedsRedisplay:self];

} // end setGhostLightening:


//========== referencePictures =================================================
//
// Purpose:		Flat pictures drawn with the model.
//
//==============================================================================
- (NSArray<LDrawReferencePicture *> *)referencePictures
{
	return metalDrawState(self).referencePictures;

} // end referencePictures


//========== setReferencePictures: =============================================
//
// Purpose:		Sets the pictures drawn with the model, and asks for a frame.
//
//==============================================================================
- (void)setReferencePictures:(NSArray<LDrawReferencePicture *> *)pictures
{
	metalDrawState(self).referencePictures = pictures;

	[self->delegate LDrawRendererNeedsRedisplay:self];

} // end setReferencePictures:


//========== setTransparencySorting: ===========================================
//
// Purpose:		How frames drawn in a view blend transparent parts: sorted per
//				pixel in the lists, the same with fewer layers sorted, or one
//				part at a time. Full until it is set. A GPU that cannot keep the
//				lists always blends one part at a time.
//
//==============================================================================
- (void)setTransparencySorting:(LDrawTransparencySorting)sorting
{
	LDrawRendererMetalDrawState *state = metalDrawState(self);

	if (state.viewSorting == sorting) {
		return;
	}
	state.viewSorting = sorting;

	[self->delegate LDrawRendererNeedsRedisplay:self];

} // end setTransparencySorting:


//========== keepsTargetsInMemory ==============================================
//
// Purpose:		Whether the multisample targets are kept in memory, not only in
//				tile memory.
//
//==============================================================================
- (BOOL)keepsTargetsInMemory
{
	return tileStorageMode(MetalGPU.device, metalDrawState(self)) != MTLStorageModeMemoryless;

} // end keepsTargetsInMemory


//========== resetTargetStorage ================================================
//
// Purpose:		Puts the multisample targets back in tile memory only. The
//				targets in memory go when the next frame or picture makes new
//				ones.
//
//==============================================================================
- (void)resetTargetStorage
{
	metalDrawState(self).targetsInMemory = NO;

} // end resetTargetStorage



//---------- setGPUErrorHandler: ------------------------------------[static]--
//
// Purpose:		Sets the handler every renderer calls when the GPU fails a
//				frame or a picture. Call it on the main thread.
//
//------------------------------------------------------------------------------
+ (void)setGPUErrorHandler:(void (^)(NSError *error, BOOL picture))handler
{
	_gpuErrorHandler = [handler copy];

} // end setGPUErrorHandler:


//---------- drawsTransparentPartsWithLists -------------------------[static]--
//
// Purpose:		Whether transparent parts go into per-pixel lists on this
//				device, or are blended one at a time.
//
//------------------------------------------------------------------------------
+ (BOOL)drawsTransparentPartsWithLists
{
	return [LDrawTransparentLists isSupported];

} // end drawsTransparentPartsWithLists


@end

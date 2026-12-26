//==============================================================================
//
//  File:       LDrawRenderer.h
//  Package:    LDrawRenderCore
//
//  Purpose:    Viewport camera and drawing coordinator for LDraw models.
//
//  Modified:   4/17/05 Allen Smith. Creation Date.
//
//==============================================================================

#import <Foundation/Foundation.h>

#import <LDrawCore/LDrawColorLibrary.h>
#import <LDrawCore/LDrawKeys.h>
#import <LDrawCore/MatrixMath.h>
#import <LDrawRenderCore/LDrawCamera.h>
#import <LDrawCore/LDrawUtilities.h>

// Forward declarations
@class LDrawDirective;
@class LDrawDragHandle;
@protocol LDrawRendererDelegate;
@protocol LDrawCameraScroller;

NS_ASSUME_NONNULL_BEGIN

////////////////////////////////////////////////////////////////////////////////
//
//		Types
//
////////////////////////////////////////////////////////////////////////////////


// Level of geometric detail while the user is interactively moving the camera
// or dragging parts. When full-detail frames are too slow, the renderer drops
// to bounds-only until interaction ends.
typedef NS_ENUM(NSInteger, LDrawDetailMode)
{
	LDrawDetailNormal			= 0,	// full draw
	LDrawDetailFast				= 1		// bounds only
};


//------------------------------------------------------------------------------
///
/// @class      LDrawRenderer
///
/// @abstract   Viewport camera and drawing coordinator for LDraw models.
///
//------------------------------------------------------------------------------
@interface LDrawRenderer : NSObject <LDrawColorable>
{
	__weak id<LDrawRendererDelegate> _Nullable delegate;	// the host owns the renderer, so this is weak

	LDrawDirective	* _Nullable fileBeingDrawn;	// Should only be an LDrawFile or LDrawModel.
												// if you want to do anything else, you must
												// tweak the selection code in LDrawDrawableElement
												// and here in -mouseUp: to handle such cases.

	LDrawCamera			*camera;

	float				backgroundColor[4];
	Box2				selectionMarquee;		// in view coordinates. ZeroBox2 means no marquee.
	LDrawDetailMode		detailMode;				// full geometry vs bounds-only during interaction
	LDrawViewOrientation viewOrientation;		// our orientation
	NSInteger			framesSinceStartTime;
	NSTimeInterval		fpsStartTime;

	// Event Tracking
	BOOL				isGesturing;			// true if performing a multitouch trackpad gesture.
	BOOL				isTrackingDrag;			// true if the last mousedown was followed by a drag, and we're tracking
												// it (drag-and-drop doesn't count)
}

// Initialization
- (instancetype)initWithBounds:(CGSize)boundsIn;

// Accessors
- (BOOL)isTrackingDrag;
- (Matrix4)getMatrix;
- (nullable LDrawDirective *)LDrawDirective;
- (LDrawCamera *)camera;
- (LDrawProjectionMode)projectionMode;
- (LDrawLocationMode)locationMode;
- (Box2)selectionMarquee;
- (Tuple3)viewingAngle;
- (LDrawViewOrientation)viewOrientation;
- (Box2)viewport;
- (CGFloat)zoomPercentage;
- (CGFloat)zoomPercentageForViewport;

- (void)setAllowsEditing:(BOOL)flag;
- (BOOL)allowsEditing;
- (TransformComponents)preferredPartTransform;
- (void)wantsToSelectDirective:(nullable LDrawDirective *)directive byExtendingSelection:(BOOL)shouldExtend;
- (void)wantsToSelectDirectives:(NSArray *)directives selectionMode:(LDrawSelectionMode)selectionMode;
- (void)willBeginDraggingHandle:(LDrawDragHandle *)handle;
- (void)dragHandleDidMove:(LDrawDragHandle *)handle;
- (void)noteNeedsDisplay;
- (void)setDelegate:(nullable id<LDrawRendererDelegate>)object withScroller:(nullable id<LDrawCameraScroller>)scroller;
- (void)setGridSpacing:(float)newValue;
- (float)gridSpacing;
- (void)setLDrawDirective:(nullable LDrawDirective *) newFile;
- (void)setGraphicsSurfaceSize:(Size2)size;						// This is how we find out that the visible frame of our
																// window is bigger or smaller
- (void)setProjectionMode:(LDrawProjectionMode) newProjectionMode;
- (void)setLocationMode:(LDrawLocationMode) newLocationMode;
- (void)setSelectionMarquee:(Box2)newBox;
- (void)setTarget:(nullable id)target;
- (void)setViewingAngle:(Tuple3)newAngle;
- (void)setViewOrientation:(LDrawViewOrientation) newAngle;
- (void)setZoomPercentage:(CGFloat) newPercentage;

/// The box the camera stands back from, in place of the bounds of what is
/// drawn. InvalidBox goes back to those. A host that shows one step at a time
/// gives the whole model, so every step is seen from the same distance.
- (Box3)cameraBounds;
- (void)setCameraBounds:(Box3)bounds;

/// How wide parts are outlined, in points, as on a printed page: edge lines
/// this wide, and the conditional lines that outline curved surfaces, all
/// unlit and in a shade of the part's color. 0 draws edge lines a pixel wide
/// and leaves conditional lines out. The OpenGL renderer always does that.
- (CGFloat)outlineWidth;
- (void)setOutlineWidth:(CGFloat)width;

/// How wide edge lines are drawn, in points, in their usual colors and with
/// no conditional lines, so a large picture looks as the screen does. 0 draws
/// them a pixel wide. An outline width wins over it. The OpenGL renderer
/// always draws them a pixel wide.
- (CGFloat)edgeLineWidth;
- (void)setEdgeLineWidth:(CGFloat)width;

/// Leaves the edge lines out, so only the faces are drawn. A wireframe keeps
/// its lines, and an outline width wins over it.
- (BOOL)edgeLinesHidden;
- (void)setEdgeLinesHidden:(BOOL)hidden;

@end


//------------------------------------------------------------------------------
///
/// @category   LDrawRenderer (Camera)
///
/// @abstract   Camera zoom and scroll commands.
///
//------------------------------------------------------------------------------
@interface LDrawRenderer (Camera)

- (void)moveCamera:(Vector3)delta;

// Actions
- (IBAction)zoomIn:(nullable id)sender;
- (IBAction)zoomOut:(nullable id)sender;
- (IBAction)zoomToFit:(nullable id)sender;

// Utilities
- (BOOL)autoscrollPoint:(Point2)point_view relativeToRect:(Box2)viewRect;
// This and setZoomPercentage are how we zoom.
- (void)setZoomPercentage:(CGFloat)newPercentage preservePoint:(Point2)viewPoint;
- (void)scrollBy:(Vector2)scrollDelta;
- (void)scrollCameraVisibleRectToPoint:(Point2)visibleRectOrigin;
// These two are how we do gesture-based scrolls
- (void)scrollCenterToModelPoint:(Point3)modelPoint;
- (void)scrollModelPoint:(Point3)modelPoint toViewportProportionalPoint:(Point2)viewportPoint;
- (void)updateRotationCenter;															// A camera "property change"

@end


//------------------------------------------------------------------------------
///
/// @category   LDrawRenderer (Events)
///
/// @abstract   Mouse, gesture and notification handling.
///
//------------------------------------------------------------------------------
@interface LDrawRenderer (Events)

- (void)mouseMoved:(Point2)point_view;
- (void)mouseDown;
- (void)mouseDragged;
- (void)mouseUp;

- (void)mouseCenterClick:(Point2)viewClickedPoint;
- (void)mouseZoomInClick:(Point2)viewClickedPoint;
- (void)mouseZoomOutClick:(Point2)viewClickedPoint;

- (void)panDragged:(Vector2)viewDirection location:(Point2)point_view;
// This is how we get track-balled
- (void)rotationDragged:(Vector2)viewDirection;
- (void)zoomDragged:(Vector2)viewDirection;
- (void)beginGesture;
- (void)endGesture;
// Track-pad twist gesture
- (void)rotateByDegrees:(float)angle;

// Notifications
- (void)displayNeedsUpdating:(NSNotification *)notification;

@end


//------------------------------------------------------------------------------
///
/// @category   LDrawRenderer (HitTesting)
///
/// @abstract   Finding the directives and model points under the mouse.
///
//------------------------------------------------------------------------------
@interface LDrawRenderer (HitTesting)

/// Depth of the nearest object under a view point, from 0 to 1. Returns 1.0
/// when there is no object under the point.
- (float)getDepthUnderPoint:(Point2)point_view;
- (NSArray *)getDirectivesUnderRect:(Box2)rect_view amongDirectives:(NSArray *)directives fastDraw:(BOOL)fastDraw;
- (void)publishMouseOverPoint:(Point2)viewPoint;

@end


//------------------------------------------------------------------------------
///
/// @category   LDrawRenderer (Geometry)
///
/// @abstract   Conversions between view, viewport and model coordinates.
///
//------------------------------------------------------------------------------
@interface LDrawRenderer (Geometry)

- (Point2)convertPointFromViewport:(Point2)viewportPoint;
- (Point2)convertPointToViewport:(Point2)point_view;
- (void)getModelAxesForViewX:(Vector3 * _Nullable)outModelX
						   Y:(Vector3 * _Nullable)outModelY
						   Z:(Vector3 * _Nullable)outModelZ;
/// How many points one LDU covers on screen beside this model point, measured
/// across the screen. In perspective it depends on how deep the point is.
- (double)pointsPerLDUAtModelPoint:(Point3)modelPoint;
/// Where a model point lands on screen, in view coordinates (y down). The
/// inverse of -modelPointForPoint:. Use it to draw something that must stay
/// put against the model while it is panned and zoomed.
- (Point2)viewPointForModelPoint:(Point3)modelPoint;
/// The box around where these model points land on screen, in view
/// coordinates. Empty with no points.
- (Box2)viewBoxForModelPoints:(const Point3 *)points count:(NSUInteger)count;
- (void)getViewPoints:(Point2 *)outPoints forModelPoints:(const Point3 *)points count:(NSUInteger)count;

- (Point3)modelPointForPoint:(Point2)viewPoint;
- (Point3)modelPointForPoint:(Point2)viewPoint depthReferencePoint:(Point3)depthPoint;

@end


//------------------------------------------------------------------------------
///
/// @protocol   LDrawRendererDelegate
///
/// @abstract   Redisplay, selection, and drag-handle callbacks from
///             LDrawRenderer to the host view.
///
//------------------------------------------------------------------------------
@protocol LDrawRendererDelegate <NSObject>

@required
- (void)LDrawRendererNeedsRedisplay:(LDrawRenderer*)renderer;

@optional
// Only needed for renderers that require an explicit flush (e.g. OpenGL).
- (void)LDrawRendererNeedsFlush:(LDrawRenderer*)renderer;
- (void)LDrawRenderer:(LDrawRenderer*)renderer mouseIsOverPoint:(Point3)modelPoint confidence:(Tuple3)confidence;
- (void)LDrawRendererMouseNotPositioning:(LDrawRenderer*)renderer;

- (TransformComponents)LDrawRendererPreferredPartTransform:(LDrawRenderer*)renderer;

- (void)   LDrawRenderer:(LDrawRenderer*)renderer
  wantsToSelectDirective:(nullable LDrawDirective *)directiveToSelect
	byExtendingSelection:(BOOL) shouldExtend;
- (void)    LDrawRenderer:(LDrawRenderer*)renderer
  wantsToSelectDirectives:(NSArray *)directivesToSelect
			selectionMode:(LDrawSelectionMode) selectionMode;
- (void)LDrawRenderer:(LDrawRenderer*)renderer willBeginDraggingHandle:(LDrawDragHandle *)dragHandle;
- (void)LDrawRenderer:(LDrawRenderer*)renderer dragHandleDidMove:(LDrawDragHandle *)dragHandle;

- (void)markPreviousSelection:(LDrawRenderer*)renderer;
- (void)unmarkPreviousSelection:(LDrawRenderer*)renderer;


@end

NS_ASSUME_NONNULL_END

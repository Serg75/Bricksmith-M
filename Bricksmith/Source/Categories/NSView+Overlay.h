//==============================================================================
//
// File:		NSView+Overlay.h
//
// Purpose:		Provides methods to add or remove "overlay" views to
//				hardware-accelerated views such as NSOpenGLView. The overlay is
//				visually indistinguishable from a subview, except that it has
//				major performance advantages.
//
// Modified:	11/22/2009 Allen Smith. Creation Date.
//
//==============================================================================
#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN


////////////////////////////////////////////////////////////////////////////////
//
// category NSView+Overlay
//
////////////////////////////////////////////////////////////////////////////////
@interface NSView (Overlay)

// Add/remove
- (void)addOverlayView:(NSView *)theView;
- (void)removeOverlayView:(NSView *)theView;

@end


// Optional methods an overlay view can implement. Nothing here implements them.
@interface NSView (OverlayEvents)

- (void)viewWillBecomeOverlay;
- (void)viewDidBecomeOverlay;
- (void)viewWillResignOverlay;
- (void)viewDidResignOverlay;

@end

NS_ASSUME_NONNULL_END

//==============================================================================
//
// File:		OverlayHelperWindow.h
//
// Purpose:		This child window helps create the illusion that a
//				hardware-accelerated surface has a subview.
//
// Modified:	11/22/2009 Allen Smith. Creation Date.
//
//==============================================================================
#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN


////////////////////////////////////////////////////////////////////////////////
//
// class OverlayHelperWindow
//
////////////////////////////////////////////////////////////////////////////////
@interface OverlayHelperWindow : NSWindow
{
	__weak NSView           *parentView;
	NSWindowOrderingMode    order;
}

// Initialization
- (instancetype) initWithContentRect:(NSRect)contentRect styleMask:(unsigned int)aStyle
							 backing:(NSBackingStoreType)bufferingType defer:(BOOL)flag
							 ordered:(NSWindowOrderingMode)place;

// Accessors
- (nullable NSView *) parentView;
- (void) setParentView:(nullable NSView *)parentViewIn;

// Notifications
- (void) parentViewWillMoveToWindow:(nullable NSWindow *)window;
- (void) parentViewDidMoveToWindow;

// Utilities
- (void) registerNotifications;
- (void) updateFrameToMatchParentView;

@end

NS_ASSUME_NONNULL_END

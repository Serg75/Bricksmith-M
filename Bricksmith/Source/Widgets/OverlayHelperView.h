//==============================================================================
//
// File:		OverlayHelperView.h
//
// Purpose:		Manages a "subview" which is painted over a hardware-accelerated
//				surface such as OpenGL.
//
// Modified:	11/22/2009 Allen Smith. Creation Date.
//
//==============================================================================
#import <Cocoa/Cocoa.h>

@class OverlayHelperWindow;

NS_ASSUME_NONNULL_BEGIN

////////////////////////////////////////////////////////////////////////////////
//
// class OverlayHelperView
//
////////////////////////////////////////////////////////////////////////////////
@interface OverlayHelperView : NSView
{
	OverlayHelperWindow *helperWindow;
}

// Initialization
- (instancetype) initWithOverlayView:(NSView *)overlayView;

// Accessors
- (nullable NSView *) overlayView;

@end

NS_ASSUME_NONNULL_END

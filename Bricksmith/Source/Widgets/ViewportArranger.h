//==============================================================================
//
// File:		ViewportArranger.h
//
// Purpose:		Displays a configurable grid of viewports. The user can add or
//				remove viewports by clicking buttons embedded in the scrollers
//				of each viewport.
//
// Modified:	10/03/2009 Allen Smith. Creation Date.
//
//==============================================================================

#import <Cocoa/Cocoa.h>

#import "ExtendedSplitView.h"

@class LDrawViewerContainer;
@protocol ViewportArrangerDelegate;

NS_ASSUME_NONNULL_BEGIN

////////////////////////////////////////////////////////////////////////////////
//
// class ViewportArranger
//
////////////////////////////////////////////////////////////////////////////////
@interface ViewportArranger : ExtendedSplitView <NSSplitViewDelegate>
{
	id<ViewportArrangerDelegate>    delegate;
}

// Accessors
- (NSArray<LDrawViewerContainer*> *) allViewports;
- (nullable id<ViewportArrangerDelegate>) delegate;

- (void) setDelegate:(nullable id<ViewportArrangerDelegate>)delegate;

@end


////////////////////////////////////////////////////////////////////////////////
//
// ViewportArrangerDelegate
//
////////////////////////////////////////////////////////////////////////////////
@protocol ViewportArrangerDelegate <NSObject>

@optional
- (void) viewportArranger:(ViewportArranger *)viewportArranger
		   didAddViewport:(LDrawViewerContainer *)newViewport
		   sourceViewport:(nullable LDrawViewerContainer *)sourceViewport;
- (void) viewportArranger:(ViewportArranger *)viewportArranger
	  willRemoveViewports:(NSSet<LDrawViewerContainer*> *)removingViewports;
- (void) viewportArrangerDidRemoveViewports:(ViewportArranger *)viewportArranger;
/// Sent when a divider drag changes the viewport sizes. It arrives after
/// every move, so coalesce any slow work.
- (void) viewportArrangerDidResizeViewports:(ViewportArranger *)viewportArranger;

@end

NS_ASSUME_NONNULL_END

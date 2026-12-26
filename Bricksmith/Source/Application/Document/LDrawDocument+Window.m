//==============================================================================
//
// File:		LDrawDocument+Window.m
//
// Purpose:		The document's window: sizing its split views, and becoming main,
//				resizing and closing.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+Window.h"

#import <LDrawCore/LDrawFile.h>
#import <LDrawFeatures/LDrawHostKeys.h>

#import "ExtendedSplitView.h"
#import "Inspector.h"
#import "LDrawApplication.h"
#import "LDrawDocument+LPubPage.h"
#import "LDrawDocument+Menus.h"
#import "LDrawDocument+Selection.h"
#import "LDrawDocumentInternal.h"
#import "LDrawHostChrome.h"
#import "StepPartListController.h"
#import "ViewportArranger.h"


@implementation LDrawDocument (Window)

// MARK: - SPLIT VIEW -

//**** NSSplitView ****
//========== splitView:canCollapseSubview: =====================================
//
// Purpose:		Collapsing is good if we don't like this multipane view deal.
//
//==============================================================================
- (BOOL)splitView:(NSSplitView *)sender canCollapseSubview:(NSView *)subview
{
	return YES;

}//end splitView:canCollapseSubview:


//**** NSSplitView ****
//========== splitView:shouldCollapseSubview:forDoubleClickOnDividerAtIndex: ===
//
// Purpose:		Allow split views to collapse when their divider is
//				double-clicked.
//
//==============================================================================
- (BOOL)				splitView:(NSSplitView *)splitView
			shouldCollapseSubview:(NSView *)subview
   forDoubleClickOnDividerAtIndex:(NSInteger)dividerIndex
{
	return YES;

}//end splitView:shouldCollapseSubview:forDoubleClickOnDividerAtIndex:


//**** NSSplitView ****
//========== splitView:constrainMinCoordinate:ofSubviewAt: =====================
//
// Purpose:		Allow the file Contents split view to collapse by giving it a
//				minimum size.
//
//==============================================================================
- (CGFloat)   splitView:(NSSplitView *)sender
 constrainMinCoordinate:(CGFloat)proposedMin
			ofSubviewAt:(NSInteger)offset
{
	return [LDrawHostChrome constrainedSplitMinCoordinate:proposedMin
										  forFileContents:(sender == self->fileContentsSplitView)
											subviewOffset:offset];

}//end splitView:constrainMinCoordinate:ofSubviewAt:


//**** NSSplitView ****
//========== splitView:constrainMaxCoordinate:ofSubviewAt: =====================
//
// Purpose:		Allow the graphics detail view to collapse by defining a maximum
//				extent for the the main graphic view. (It's counter-intuitive!)
//
//==============================================================================
- (CGFloat)   splitView:(NSSplitView *)sender
 constrainMaxCoordinate:(CGFloat)proposedMax
			ofSubviewAt:(NSInteger)offset
{
	return [LDrawHostChrome constrainedSplitMaxCoordinate:proposedMax
									  forViewportArranger:(sender == self->viewportArranger)
											subviewOffset:offset
											containerMaxX:NSMaxX([sender frame])];

}//end splitView:constrainMinCoordinate:ofSubviewAt:


//**** NSSplitView ****
//========== splitView:resizeSubviewsWithOldSize: ==============================
//
// Purpose:		Do yucky MANUAL resizing of the split view subviews.
//
//				We use this method to make sure that the size of the File
//				Contents sidebar remains CONSTANT while the window is being
//				resized. This is how all Apple applications with sidebars
//				behave, and it is good.
//
//==============================================================================
- (void) splitView:(NSSplitView *)sender resizeSubviewsWithOldSize:(NSSize)oldSize
{
	BOOL inLiveResize = [[[sender window] contentView] inLiveResize];

	// Make sure the width of the File Contents column remains constant during
	// live window resize.
	if(		sender == self->fileContentsSplitView
		&&	inLiveResize )
	{
		NSView	*fileContentsPane	= [sender subviews][0];
		NSView	*graphicPane		= [sender subviews][1];
		NSSize	totalSize			= [sender frame].size;
		NSSize	graphicPaneSize		= [graphicPane frame].size;

		// The graphic pane absorbs ALL width changes.
		graphicPaneSize.width		=	totalSize.width
									 -	[sender dividerThickness]
									 -	NSWidth([fileContentsPane frame]);

		[graphicPane setFrameSize:graphicPaneSize];
	}

	// If there are only two view columns configured, make sure the rightmost
	// column remains constant during live window resize. This fit's Allen's
	// Preferred Viewport Layout, in which there is a set of detail views on the
	// right. People who prefer otherwise are up a creek.
	if(		sender == self->viewportArranger
		&&	inLiveResize
		&&	[[sender subviews] count] == 2 )
	{
		NSView	*mainViewPane		= [sender subviews][0];
		NSView	*detailViewsPane	= [sender subviews][1];
		NSSize	totalSize			= [sender frame].size;
		NSSize	mainViewPaneSize	= [mainViewPane frame].size;

		// The graphic pane absorbs ALL width changes.
		mainViewPaneSize.width		=	totalSize.width
									 -	[sender dividerThickness]
									 -	NSWidth([detailViewsPane frame]);

		[mainViewPane setFrameSize:mainViewPaneSize];
	}

	// Allow the split view to finish normal calculations. For the File Contents
	// split view, this does height resizing for us. For all other split views,
	// it just does behavior as normal.
	[sender adjustSubviews];

}//end splitView:resizeSubviewsWithOldSize:


// MARK: - WINDOW -

//**** NSWindow ****
//========== windowDidBecomeMain: ==============================================
//
// Purpose:		The window has come to the foreground.
//
//==============================================================================
- (void) windowDidBecomeMain:(NSNotification *)aNotification
{
	[self updateInspector];

	[self addModelsToMenus];
	[self buildRelatedPartsMenus];

}//end windowDidBecomeMain:


//**** NSWindow ****
//========== windowDidResize: ==================================================
//
// Purpose:		As the window changes size, we must record the new dimensions
//				for autosaving purposes.
//
// Notes:		Snow Leopard adds windowDidEndLiveResize which may be more
//				appropriate.
//
//==============================================================================
- (void) windowDidResize:(NSNotification *)notification
{
	NSUserDefaults	*userDefaults	= [NSUserDefaults standardUserDefaults];
	NSWindow		*window			= [notification object];

	// Don't do anything for the resizing that happens during awakeFromNib.
	if([window isVisible])
	{
		// In Leopard, we don't have any control over split view autosaving. It
		// is saved every time the split view resizes. Since the split view size
		// is dependent on the window size, we must save it at the same time.
		// Otherwise, we could open a new document after resizing another one
		// and the split views would not match the window size.

		[userDefaults setObject:NSStringFromSize([window frame].size)
						 forKey:DOCUMENT_WINDOW_SIZE];
	}

}//end windowDidResize:


//**** NSWindow ****
//========== windowWillReturnUndoManager: ======================================
//
// Purpose:		The undo manager the window's Undo and Redo use: while
//				arranging, one whose only action cancels arranging, else the
//				document's.
//
//==============================================================================
- (NSUndoManager *) windowWillReturnUndoManager:(NSWindow *)window
{
	if([self->stepPartListController isArranging] && self->arrangeUndoManager != nil)
		return self->arrangeUndoManager;

	return [self undoManager];

}//end windowWillReturnUndoManager:


//========== windowWillClose: ==================================================
//
// Purpose:		The window is about to close; let's save some state info.
//
//==============================================================================
- (void) windowWillClose:(NSNotification *)notification
{
	NSWindow		*window			= [notification object];

	//Un-inspect everything
	[[LDrawApplication sharedInspector] inspectObjects:nil];

	// Bug: if this document isn't the foremost window, this will botch up the
	//		menu! Remember, we can close windows in the background.
	if([window isMainWindow]){
		[self clearModelMenus];
	}

	[self->bindingsController setContent:nil];

	// The overlay is a window of its own. It is taken down here, on the main
	// thread: the document may be released on another one.
	[self->stepPartListController detach];
	[self watchViewportForPageFit:nil];

}//end windowWillClose:


@end

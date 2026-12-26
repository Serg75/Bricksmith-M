//==============================================================================
//
// File:		LDrawDocument+Viewports.m
//
// Purpose:		The document's 3D viewports: finding them, connecting a new one,
//				and following the viewport arranger as they come and go.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+Viewports.h"

#import <LDrawCore/LDrawFile.h>
#import <LDrawEditing/LDrawViewportPolicy.h>
#import <LDrawFeatures/LDrawPreferences.h>

#import "LDrawDocument+Arranging.h"
#import "LDrawDocument+LPubPage.h"
#import "LDrawDocument+StepPartList.h"
#import "LDrawDocumentInternal.h"
#import "LDrawViewerContainer.h"
#import "PartReplacementMenu.h"
#import "ViewportArranger.h"


@implementation LDrawDocument (Viewports)

//========== all3DViewports ====================================================
//
// Purpose:		Returns an array of all the LDrawViews managed by the
//				document and displaying the document contents.
//
//==============================================================================
- (NSArray<LDrawView*> *) all3DViewports
{
	NSArray<LDrawViewerContainer*>* viewerContainers	= [self->viewportArranger allViewports];
	NSMutableArray<LDrawView*>*	viewports			= [NSMutableArray array];

	// Count up all the GL views in each column
	for(LDrawViewerContainer* currentViewer in viewerContainers)
	{
		LDrawView* currentGLView = currentViewer.glView;

		[viewports addObject:currentGLView];
	}

	return viewports;

}//end all3DViewports


//========== connectLDrawView: =================================================
//
// Purpose:		Associates the given LDrawView with this document.
//
//==============================================================================
- (void) connectLDrawView:(LDrawView *)glView
{
	[glView setLDrawDelegate:self];

	[glView setTarget:self];
	[glView setForwardAction:@selector(advanceOneStep:)];
	[glView setBackAction:@selector(backOneStep:)];
	[glView setNudgeAction:@selector(nudge:)];

	[glView setGridSpacingMode:[self gridSpacingMode]];

	// The view's contextual menu gets Replace With once.
	NSMenu		*menu			= [glView menu];
	NSMenuItem	*replaceWith	= [[self partReplacementMenu] replaceWithItem];

	if(menu != nil && [menu itemWithTitle:[replaceWith title]] == nil)
	{
		[menu addItem:[NSMenuItem separatorItem]];
		[menu addItem:replaceWith];
	}

}//end connectLDrawView:


//========== main3DViewport ====================================================
//
// Purpose:		This is the viewport anointed "main", where we reflect things
//				like the current step orientation.
//
//==============================================================================
- (LDrawView *) main3DViewport
{
	NSArray<LDrawView*>*	allViewports	= [self all3DViewports];
	NSMutableArray			*areas			= [NSMutableArray arrayWithCapacity:[allViewports count]];

	// Find the largest viewport. We'll assume that's the one the user wants to
	// be the main one.
	for(LDrawView *currentViewport in allViewports)
	{
		NSSize currentSize = currentViewport.frame.size;
		[areas addObject:[NSNumber numberWithDouble:currentSize.width * currentSize.height]];
	}

	NSUInteger largestIndex = [LDrawViewportPolicy indexOfLargestViewportAmongAreas:areas];
	if(largestIndex == NSNotFound)
		return nil;
	return allViewports[largestIndex];

}//end main3DViewport


//========== updateViewportAutosaveNamesAndRestore: ============================
//
// Purpose:		Sets the autosave names for all the viewports. Call this after
//				the viewport configuration changes.
//
// Parameters:	shouldRestore	- pass YES to also read settings from prefs.
//
//==============================================================================
- (void) updateViewportAutosaveNamesAndRestore:(BOOL)shouldRestore
{
	NSArray<LDrawView*>*	viewports		= [self all3DViewports];
	LDrawView*				glView			= nil;
	NSUInteger				viewportCount	= [viewports count];
	NSUInteger				counter 		= 0;

	// Recreate whatever was in use last
	for(counter = 0; counter < viewportCount; counter++)
	{
		glView          = viewports[counter];

		[glView setAutosaveName:[LDrawPreferences documentViewportAutosaveNameAtIndex:counter]];

		if(shouldRestore)
			[glView restoreConfiguration];
	}

}//end updateViewportAutosaveNamesAndRestore:


//========== viewportArranger:didAddViewport: ==================================
//
// Purpose:		A new viewport has been added. Time to update the world!
//
// Parameters:	sourceView	- the view the newViewport is being split from. Will
//				be nil if this is called during restoring the viewports from
//				preferences.
//
//==============================================================================
- (void) viewportArranger:(ViewportArranger *)viewportArrangerIn
		   didAddViewport:(LDrawViewerContainer *)newViewport
		   sourceViewport:(LDrawViewerContainer *)sourceView
{
	LDrawView *glView         = newViewport.glView;
	LDrawView *sourceGLView   = nil;

	[self connectLDrawView:glView];

	[self loadDataIntoDocumentUI];

	// This doesn't work during viewport restoration. Didn't attempt to debug
	// it; just moved the code to -windowControllerDidLoadNib:
//	[glView scrollCenterToPoint:NSMakePoint( NSMidX([glView frame]), NSMidY([glView frame]) )];

	// Opening zoom level
	// Note: The zoom level when first opening the document is set to default
	//		 values. But we aren't able to determine which views get what values
	//		 until *all* the views have been fully restored. So we can't do it
	//		 here.
	if(sourceView != nil)
	{
		// Make the new view look like the old one.
		sourceGLView = [sourceView glView];

		[glView setViewOrientation:[sourceGLView viewOrientation]];
		[glView setProjectionMode:[sourceGLView projectionMode]];
		[glView setZoomPercentage:[sourceGLView zoomPercentage]];
		[glView setLocationMode:[sourceGLView locationMode]];
	}

	[self updateViewportAutosaveNamesAndRestore:NO];

	// "Main" means "largest", so adding a viewport can move it.
	[self updateStepPartList];

}//end viewportArranger:didAddViewport:


//========== viewportArranger:willRemoveViewports: =============================
//
// Purpose:		3D viewports are about to be removed (but they haven't been
//				quite yet).
//
//==============================================================================
- (void) viewportArranger:(ViewportArranger *)viewportArranger
	  willRemoveViewports:(NSSet<LDrawViewerContainer*> *)removingViewports
{
	NSArray<LDrawViewerContainer*>* allViewports			= [self->viewportArranger allViewports];
	BOOL							removingMostRecentView	= NO;

	// Are we removing the most recently-used view?
	for(LDrawViewerContainer* container in removingViewports)
	{
		if(container.glView == self->mostRecentLDrawView)
		{
			removingMostRecentView = YES;
			break;
		}
	}

	// If the current most-recent viewport is being removed, we need to make a
	// new viewport "most-recent." That's because we have bindings observers
	// watching the most recent view, and we'll crash if they're still observing
	// when the view deallocates.
	if(removingMostRecentView)
	{
		// Make the first viewport not being removed the most recent.
		for(LDrawViewerContainer* container in allViewports)
		{
			if([removingViewports containsObject:container] == NO)
			{
				[self setMostRecentLDrawView:[container glView]];
				break;
			}
		}
	}

	// Only a removed host takes the overlay down. A surviving host stays
	// watched, so it refits as it grows.
	for(LDrawViewerContainer* container in removingViewports)
	{
		if(	container.glView == [self->stepPartListController hostView]
		   || container.glView == self->pageFitViewport )
		{
			[self->stepPartListController detach];
			[self watchViewportForPageFit:nil];
			break;
		}
	}

}//end viewportArranger:willRemoveViewports:


//========== viewportArrangerDidRemoveViewports: ===============================
//
// Purpose:		A viewport (or maybe a whole bunch of them) has been removed. We
//				don't get told which one, but that's because we don't need to
//				know.
//
//==============================================================================
- (void) viewportArrangerDidRemoveViewports:(ViewportArranger *)viewportArranger
{
	[self updateViewportAutosaveNamesAndRestore:NO];

	// -willRemoveViewports: may have detached the overlay. The arrangement has
	// settled, so put it back on whichever viewport is largest.
	[self updateStepPartList];

}//end viewportArrangerDidRemoveViewports:


//========== viewportArrangerDidResizeViewports: ===============================
//
// Purpose:		A divider moved. The parts list sits on the largest viewport, and
//				that may now be a different one.
//
// Notes:		Coalesced: dragging a divider sends a run of these, and moving
//				the overlay is not cheap.
//
//==============================================================================
- (void) viewportArrangerDidResizeViewports:(ViewportArranger *)viewportArranger
{
	[NSObject cancelPreviousPerformRequestsWithTarget:self
											 selector:@selector(moveStepPartListToMainViewportIfNeeded)
											   object:nil];

	[self performSelector:@selector(moveStepPartListToMainViewportIfNeeded) withObject:nil afterDelay:0.0];

}//end viewportArrangerDidResizeViewports:


@end

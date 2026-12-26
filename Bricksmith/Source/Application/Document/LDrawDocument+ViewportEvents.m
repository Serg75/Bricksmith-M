//==============================================================================
//
// File:		LDrawDocument+ViewportEvents.m
//
// Purpose:		What the document does when a viewport reports the mouse, a drop,
//				a drag, a zoom or a selection.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+ViewportEvents.h"

#import <LDrawCore/LDrawDirective.h>
#import <LDrawCore/LDrawDragHandle.h>
#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawCore/LDrawUtilities.h>
#import <LDrawEditing/LDrawClipboard.h>
#import <LDrawEditing/LDrawInsertion.h>
#import <LDrawEditing/LDrawSelection.h>
#import <LDrawEditing/LDrawViewportDrop.h>

#import "LDrawDocument+LPubPage.h"
#import "LDrawDocument+Pasteboard.h"
#import "LDrawDocument+Selection.h"
#import "LDrawDocument+UndoableEdits.h"
#import "LDrawDocument+Viewports.h"
#import "LDrawDocumentInternal.h"


/// The zooms the toolbar's zoom field takes, in percent.
static const CGFloat ZOOM_MINIMUM_PERCENT = 1.0;
static const CGFloat ZOOM_MAXIMUM_PERCENT = 10000.0;


@implementation LDrawDocument (ViewportEvents)

// MARK: - MOUSE COORDINATES -

//========== LDrawView:mouseIsOverPoint:confidence: ============================
//
// Purpose:		Display the 3D world coordinates of the mouse as it hovers over
//				the model.
//
//==============================================================================
- (void) LDrawView:(LDrawView *)glView mouseIsOverPoint:(Point3)modelPoint confidence:(Tuple3)confidence
{
	[self->coordinateFieldX setFloatValue:modelPoint.x];
	[self->coordinateFieldY setFloatValue:modelPoint.y];
	[self->coordinateFieldZ setFloatValue:modelPoint.z];

	NSColor *questionableColor	= [NSColor colorWithCalibratedWhite:0.3 alpha:1.0];
	NSColor *confidentColor 	= [NSColor colorWithCalibratedWhite:0.1 alpha:1.0];

	BOOL questionableX = [LDrawUtilities hoverCoordinateAxisIsQuestionable:confidence.x];
	BOOL questionableY = [LDrawUtilities hoverCoordinateAxisIsQuestionable:confidence.y];
	BOOL questionableZ = [LDrawUtilities hoverCoordinateAxisIsQuestionable:confidence.z];

	[self->coordinateFieldX setTextColor:questionableX ? questionableColor : confidentColor];
	[self->coordinateFieldY setTextColor:questionableY ? questionableColor : confidentColor];
	[self->coordinateFieldZ setTextColor:questionableZ ? questionableColor : confidentColor];
	[self->coordinateLabelX setTextColor:questionableX ? questionableColor : confidentColor];
	[self->coordinateLabelY setTextColor:questionableY ? questionableColor : confidentColor];
	[self->coordinateLabelZ setTextColor:questionableZ ? questionableColor : confidentColor];

	[self->coordinateFieldX setHidden:NO];
	[self->coordinateFieldY setHidden:NO];
	[self->coordinateFieldZ setHidden:NO];
	[self->coordinateLabelX setHidden:NO];
	[self->coordinateLabelY setHidden:NO];
	[self->coordinateLabelZ setHidden:NO];
}


//========== LDrawViewMouseExited: =============================================
//
// Purpose:		The mouse location is no longer relevant to coordinate display.
//				This could be because the mouse exited the view, or because it
//				is controlling a tool which is not coordinate sensitive.
//
//==============================================================================
- (void) LDrawViewMouseNotPositioning:(LDrawView *)glView
{
	[self->coordinateFieldX setHidden:YES];
	[self->coordinateFieldY setHidden:YES];
	[self->coordinateFieldZ setHidden:YES];
	[self->coordinateLabelX setHidden:YES];
	[self->coordinateLabelY setHidden:YES];
	[self->coordinateLabelZ setHidden:YES];
}


// MARK: - LDRAW GL VIEW -

//**** LDrawView ****
//========== LDrawView:acceptDrop: =============================================
//
// Purpose:		The user has deposited some drag-and-drop parts into an
//			    LDrawView. Now they need to be imported into the model.
//
// Notes:		Just like in -duplicate: and
//				-outlineView:acceptDrop:item:childIndex:, we appropriate the
//				pasting architecture to simplify importing the parts.
//
//==============================================================================
- (void) LDrawView:(LDrawView *)glView
		acceptDrop:(id < NSDraggingInfo >)info
		directives:(NSArray *)directives
{
	NSPasteboard    *pasteboard         = [NSPasteboard pasteboardWithName:[LDrawClipboard viewportDropPasteboardName]];
	NSUndoManager   *undoManager        = [self undoManager];
	id               sourceFile         = nil;

	if([[info draggingSource] respondsToSelector:@selector(LDrawDirective)])
		sourceFile = [[info draggingSource] LDrawDirective];

	if([LDrawViewportDrop viewportDropIsSameDocumentMoveFromSource:sourceFile
														toDocument:[self documentContents]
													selectionCount:[self->selectedDirectives count]])
	{
		NSArray *moves = [LDrawViewportDrop viewportDropMovesForSelection:self->selectedDirectives
															droppedCopies:directives];

		for(LDrawViewportDropMove *move in moves)
		{
			[self moveDirective:move.directive inDirection:move.displacement];
		}
		[LDrawViewportDrop unhideDirectivesInViewportDropMoves:moves];
	}
	else
	{
		[self writeDirectives:directives toPasteboard:pasteboard];
		[self pasteFromPasteboard:pasteboard
			preventNameCollisions:YES
						   parent:nil
							index:NSNotFound
					nextToSimilar:NO];

		[undoManager setActionName:NSLocalizedString([LDrawViewportDrop viewportDropPasteUndoActionKey], nil)];
	}

}//end LDrawView:acceptDrop:


//**** LDrawView ****
//========== LDrawViewZoomToFit: ===============================================
//
// Purpose:		Zoom to Fit for a document drawn on its LPub3D page: fits the
//				whole page in the viewport instead of the model.
//
// Notes:		Only for the viewport the page is drawn in. Any other viewport,
//				or a document that does not measure its page, fits the model as
//				usual.
//
//==============================================================================
- (BOOL) LDrawViewZoomToFit:(LDrawView *)view
{
	if([self drawsLPubPageInViewport:view] == NO)
		return NO;

	[self fitLPubPageInViewport:view keepingMagnification:NO];
	return YES;

}//end LDrawViewZoomToFit:


//**** LDrawView ****
//========== LDrawView:zoomByFactor: ===========================================
//
// Purpose:		Zoom In and Zoom Out: the view zooms by the square root of the
//				view's factor, a finer step. On LPub3D's page it is the page's
//				zoom, and a step being arranged keeps its size on the page.
//
//==============================================================================
- (BOOL) LDrawView:(LDrawView *)view zoomByFactor:(CGFloat)factor
{
	CGFloat zoom = [self zoomPercentageInViewport:view] * sqrt(factor);

	// Kept to what the zoom field takes, since the field sets its own value
	// back when it ends editing.
	zoom = MIN(MAX(zoom, ZOOM_MINIMUM_PERCENT), ZOOM_MAXIMUM_PERCENT);

	[self setZoomPercentage:zoom inViewport:view];
	return YES;

}//end LDrawView:zoomByFactor:


//**** LDrawView ****
//========== LDrawViewBecameFirstResponder: ====================================
//
// Purpose:		One of our model views just became active, so we need to update
//				our display to represent that view's characteristics.
//
//==============================================================================
- (void) LDrawViewBecameFirstResponder:(LDrawView *)glView
{
	// We used bindings to sync up the ever-in-limbo zoom control.
	[self setMostRecentLDrawView:glView];

}//end LDrawViewBecameFirstResponder:


//========== LDrawView:dragHandleDidMove: ======================================
//
// Purpose:		A primitive's geometry is being directly manipulated.
//
//==============================================================================
- (void) LDrawView:(LDrawView *)glView dragHandleDidMove:(LDrawDragHandle *)dragHandle
{
	// Ben says: this call is unnecessary for now because the GL renderer tickles the document
	// too.  Some day ideally directives would signal their change to their parents and observers;
	// if we're looking at a triangle, the drag handles would single through the drag handle.
	[self updateInspector];
}


//========== LDrawViewPartDragEnded: ===========================================
//
// Purpose:		Part drag has ended, successfully or unsuccessfully. This is our
//				opportunity to clean up.
//
//==============================================================================
- (void) LDrawViewPartDragEnded:(LDrawView*)glView
{
	self->selectedDirectivesBeforeCopyDrag = nil;
}


//========== LDrawViewPartsWereDraggedIntoOblivion: ============================
//
// Purpose:		The parts which originated the most recent drag operation have
//				apparently been dragged clear out of the document. Maybe they
//				went into another document. Maybe they got dragged into empty
//				space. Wherever they went, they are gone now.
//
//				The trouble is that when we started dragging them, we just *hid*
//				them, in anticipation of their landing back within the document.
//				(It was too much trouble to delete them at the beginning,
//				because then we might have to reconstruct where they were in the
//				model hierarchy if they did stay in the same document.) Now that
//				we know they are really truly gone, we need to delete their
//				hidden ghosts.
//
//==============================================================================
- (void) LDrawViewPartsWereDraggedIntoOblivion:(LDrawView *)glView
{
	NSArray *directivesToDelete = [LDrawViewportDrop
								   viewportDragOblivionDirectivesFromSelection:self->selectedDirectives];

	[LDrawViewportDrop restoreVisibilityBeforeDeletingViewportDragOblivionDirectives:directivesToDelete];

	for(id currentDirective in directivesToDelete)
	{
		[self deleteDirective:currentDirective];
	}

}//end LDrawViewPartsWereDraggedIntoOblivion:


//========== LDrawViewPreferredPartTransform: ==================================
//
// Purpose:		Returns the part transform which would be nice applied to new
//			    parts. This is used during Drag-and-Drop to unpack directives
//			    and show them in the right place.
//
//==============================================================================
- (TransformComponents) LDrawViewPreferredPartTransform:(LDrawView *)glView
{
	return [LDrawInsertion preferredPartTransformFromPart:self->lastSelectedPart];

}//end LDrawViewPreferredPartTransform:


//**** LDrawView ****

//============ markPreviousSelection ============================================
//
// Purpose:		This function marks the current selection - each time
//				wantsToSelectDirectives is called the new selection is calculated
//				relative to this marked one.  This sets the baseline for when the
//				marquee constantly rebuilds the selection.
//
//==============================================================================
- (void) markPreviousSelection
{
	if(self->markedSelection)
	{
		markedSelection = NULL;
	}

	markedSelection = [self selectedObjects];
}//end markPreviousSelection


//============ unmarkPreviousSelection ============================================
//
// Purpose:		This function purges the saved selection - it is called when the
//				marquee drag finishes to save memory.
//
//==============================================================================
- (void) unmarkPreviousSelection
{
	if(markedSelection)
	{
		markedSelection = NULL;
	}
}//end unmarkPreviousSelection


//========== LDrawView:wantsToSelectDirectives:selectionMode: ========
//
// Purpose:		The given LDrawView has decided some directives should be
//				selected, probably because the user marquee selected.
//				If the array is empty, the old selection is still preserved if
//				"extension" is used.
//
//==============================================================================
- (void)	   LDrawView:(LDrawView *)glView
 wantsToSelectDirectives:(NSArray *)directivesToSelect
		   selectionMode:(LDrawSelectionMode) selectionMode
 {
	if(markedSelection)
	{
		NSArray *sel = [LDrawSelection mergedSelectionWithMarked:markedSelection
												   newDirectives:directivesToSelect
															mode:selectionMode];

		if([sel count])
		{
			[self selectDirectives:sel];
		}
		else
		{
			[self selectDirective:nil byExtendingSelection:NO];
		}

	}

}//end LDrawView:wantsToSelectDirectives:selectionMode:


//========== LDrawView:wantsToSelectDirective:byExtendingSelection: ============
//
// Purpose:		The given LDrawView has decided some directive should be
//				selected, probably because the user clicked on it.
//				Pass nil to mean deselect.
//
//==============================================================================
- (void)	  LDrawView:(LDrawView *)glView
 wantsToSelectDirective:(LDrawDirective *)directiveToSelect
   byExtendingSelection:(BOOL) shouldExtend
{
	[self selectDirective:directiveToSelect byExtendingSelection:shouldExtend];

}//end LDrawView:wantsToSelectDirective:byExtendingSelection:


//========== LDrawView:willBeginDraggingHandle: ================================
//
// Purpose:		The view is about to begin direct primitive geometry
//				manipulation. We need to record the object state for undo.
//
//==============================================================================
- (void) LDrawView:(LDrawView *)glView willBeginDraggingHandle:(LDrawDragHandle *)dragHandle
{
	LDrawDirective *primitive = [dragHandle target];

	[self preserveDirectiveState:primitive];
}


//========== LDrawView:writeDirectivesToPasteboard:asCopy: =====================
//
// Purpose:		Begin a drag-and-drop part insertion initiated in the directive
//				view.
//
// Notes:		The parts you see being dragged around are always copies of the
//				originals. When we aren't actually doing a copy drag, we just
//				hide the originals. At the end of the drag, we update the
//				originals with the new dragged positions, unhide them, and
//				discard the stuff on the pasteboard. This frees us from having
//				to remember what step each dragged element belonged to.
//
//==============================================================================
- (BOOL)		   LDrawView:(LDrawView *)glView
 writeDirectivesToPasteboard:(NSPasteboard *)pasteboard
					  asCopy:(BOOL)copyFlag
{
	NSArray *drawables     = nil;
	NSArray *archivedParts = [LDrawClipboard archivedDraggingDataFromSelection:self->selectedDirectives
															 drawableOriginals:&drawables];

	[LDrawSelection prepareViewDragOriginals:drawables asCopy:copyFlag];
	if(copyFlag)
	{
		// If copying, DESELECT all current directives as a visual indicator that
		// the originals will stay put.
		self->selectedDirectivesBeforeCopyDrag = [self->selectedDirectives copy];
		[self selectDirective:nil byExtendingSelection:NO];
	}

	// Set up pasteboard
	if([archivedParts count] > 0)
	{
		[pasteboard declareTypes:[LDrawClipboard viewportRegisteredDragTypes] owner:self];
		[pasteboard setPropertyList:archivedParts forType:LDrawDraggingPboardType];
		return YES;
	}

	return NO;

}//end LDrawView:writeDirectivesToPasteboard:asCopy:


@end

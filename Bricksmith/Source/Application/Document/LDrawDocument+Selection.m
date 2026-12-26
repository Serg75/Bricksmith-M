//==============================================================================
//
// File:		LDrawDocument+Selection.m
//
// Purpose:		The selection: changing it, reading it, and moving, rotating or
//				hiding what is selected.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+Selection.h"

#import <LDrawCore/LDrawContainer.h>
#import <LDrawCore/LDrawDirective.h>
#import <LDrawCore/LDrawDrawableElement.h>
#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawEditing/LDrawOutline.h>
#import <LDrawEditing/LDrawSelection.h>
#import <LDrawFeatures/LDrawGrid.h>

#import "Inspector.h"
#import "LDrawApplication.h"
#import "LDrawColorPanelController.h"
#import "LDrawDocument+UndoableEdits.h"
#import "LDrawDocumentInternal.h"
#import "LDrawFileOutlineView.h"


@implementation LDrawDocument (Selection)

// MARK: - SELECTING -

//========== selectDirective:byExtendingSelection:==============================
//
// Purpose:		Selects the specified directive.
//				Pass nil to deselect all.
//
//				If shouldExtend is YES, this method toggles the selection of the
//				given directive. Otherwise, the given directive is made the
//				exclusive selection in the document.
//
//				if withScrolling is true, the outliner is auto-scrolled to
//				reveal the new selection.  This can be turned off for
//				performance: when "select-all" is invoked on a huge model,
//				scrolling time can take tens of seconds.
//
//==============================================================================
- (void) selectDirective:(LDrawDirective *) directiveToSelect
	byExtendingSelection:(BOOL) shouldExtend
{
	NSArray     *ancestors      = [directiveToSelect ancestors];
	NSInteger   indexToSelect   = 0;
	NSInteger   counter         = 0;

	if(directiveToSelect == nil)
		[fileContentsOutline deselectAll:nil];
	else
	{
		//Expand the hierarchy all the way down to the directive we are about to
		// select.
		for(counter = 0; counter < [ancestors count]; counter++)
			[fileContentsOutline expandItem:ancestors[counter]];

		//Now we can safely select the directive. It is guaranteed to be visible,
		// since we expanded all its ancestors.
		indexToSelect = [fileContentsOutline rowForItem:directiveToSelect];

		//If we are doing multiple selection (shift-click), we want to deselect
		// already-selected parts.
		if(		[[fileContentsOutline selectedRowIndexes] containsIndex:indexToSelect]
			&&	shouldExtend )
		{
			[fileContentsOutline deselectRow:indexToSelect];
		}
		else
		{
			[fileContentsOutline selectRowIndexes:[NSIndexSet indexSetWithIndex:indexToSelect]
							 byExtendingSelection:shouldExtend];
		}

		[fileContentsOutline scrollRowToVisible:indexToSelect];
	}

}//end selectDirective:byExtendingSelection:


//========== selectDirectives: ================================================
//
// Purpose:		Selects an array of directives.  This function changes the
//				selection to be these and only these directives, deselecting
//				all others in the process.
//
//				This is used for marquee selection - when changing a lot of
//				selection it's more CPU efficient to change them all at once.
//
// Notes:		This routine will perform multiple disclosures of items in the
//				hierarchy as needed to make the selection.  It does not attempt
//				to scroll to the selected items, as they could be spread all
//				over the place.
//
//==============================================================================
- (void) selectDirectives:(NSArray *) directivesToSelect
{
	NSInteger   indexToSelect   = 0;
	NSInteger   counter         = 0;
	NSInteger	d				= 0;
	NSInteger	total			= [directivesToSelect count];

	if(total == 0)
		[fileContentsOutline deselectAll:nil];
	else
	{
		// Optimization: Track which ancestors we've already expanded to avoid redundant
		// expansions. With 100,000+ parts, many directives share the same ancestors
		// (e.g., all parts in the same step share that step), so we can expand each
		// ancestor only once. This dramatically reduces the number of expand operations.
		NSMutableSet *expandedAncestors = [NSMutableSet setWithCapacity:total];

		for (d = 0; d < total; ++d)
		{
			LDrawDirective 	*directive = directivesToSelect[d];
			NSArray 		*ancestors = [directive ancestors];

			//Expand the hierarchy all the way down to the directive we are about to
			// select. Only expand each ancestor once.
			for (counter = 0; counter < [ancestors count]; counter++)
			{
				LDrawDirective *ancestor = ancestors[counter];
				if (![expandedAncestors containsObject:ancestor])
				{
					[fileContentsOutline expandItem:ancestor];
					[expandedAncestors addObject:ancestor];
				}
			}
		}

		NSMutableIndexSet * indices = [NSMutableIndexSet indexSet];

		for (d = 0; d < total; ++d)
		{
			LDrawDirective * directive = directivesToSelect[d];

			indexToSelect = [fileContentsOutline rowForItem:directive];
			[indices addIndex:indexToSelect];
		}
		[fileContentsOutline selectRowIndexes:indices byExtendingSelection:NO];
	}

}//end selectDirectives:


//========== selectStep: =======================================================
//
// Purpose:		Selects the single step. This function deselects all other
//				steps/directives.
//
//==============================================================================
- (void) selectStep:(NSInteger)step
{
	LDrawModel  *activeModel    = [[self documentContents] activeModel];
	NSArray *allSteps = activeModel.subdirectives;
	if (step < allSteps.count)
	{
		LDrawDirective *directiveToSelect = allSteps[step];
		NSInteger indexToSelect = 0;

		if(directiveToSelect == nil)
			[fileContentsOutline deselectAll:nil];
		else
		{
			indexToSelect = [fileContentsOutline rowForItem:directiveToSelect];

			[fileContentsOutline selectRowIndexes:[NSIndexSet indexSetWithIndex:indexToSelect]
							 byExtendingSelection:NO];

			[fileContentsOutline scrollRowToVisible:indexToSelect];
		}
	}
}//end selectStep:


//========== flushDocChangesAndSelect: =========================================
//
// Purpose:		This routine does two tasks that are almost always done
//				together in most UI code:
//
//				(1) it "flushes" pending asynchronous UI updates by
//					directly posting a directive change (on our doc's file)
//					synchronously with coalescing. When this finishes, the
//					outliner, model menu, etc. are all "synced up".
//
//				(2) it then completely changes the selection to a new set
//					of directives.  That could be 0, 1 or many directives.
//
// Notes:		This routine should be done once at the end of an editing
//				function; the sync and selection change are quite affordable
//				performance wise if they are done once per user edit.
//
//				This function should _not_ be done in lower level utility
//				functions, undoable methods, or inside an iteration loop.
//
//				Typical use will be to make a series of low level directive
//				changes (all which post async doc updates) and then flush and
//				select once when all editing work is finished.
//==============================================================================
- (void) flushDocChangesAndSelect:(NSArray*)directives
{
	LDrawFile *docContents = [self documentContents];

	// Post a notification that our doc changed; LDrawView needs this
	// to refresh drawing, and we ned it to redo our menus.
	NSNotification * doc_notification =
		[NSNotification notificationWithName:LDrawDirectiveDidChangeNotification
									  object:docContents];

	// Notification is queued and coalesced;
	[[NSNotificationQueue defaultQueue]
			enqueueNotification:doc_notification
				   postingStyle:NSPostNow
				   coalesceMask:NSNotificationCoalescingOnName|NSNotificationCoalescingOnSender
					   forModes:NULL];

	[self selectDirectives:directives];
}//end flushDocChangesAndSelect:


// MARK: - WHAT IS SELECTED -

//========== selectedContainer =================================================
//
// Purpose:		Returns the step that encloses (or is) the current selection, or
//				nil if there is no step in the selection chain.
//
//==============================================================================
- (LDrawContainer *) selectedContainer
{
	NSInteger		selectedRow 		= [fileContentsOutline selectedRow];
	id				selectedItem		= [fileContentsOutline itemAtRow:selectedRow];

	// Hack alert!
	// If we are doing a copy-drag operation, remember the original selection
	// and use it. (We can't use the current selection during copy drag because
	// we clear it when the drag begins.)
	selectedItem = [LDrawSelection
					outlineItemForCopyDragContainerLookupWithCurrentItem:selectedItem
												  selectedBeforeCopyDrag:self->selectedDirectivesBeforeCopyDrag];

	return [LDrawOutline containerEnclosingOutlineItem:selectedItem];

}//end selectedContainer


//========== selectedObjects ===================================================
//
// Purpose:		Returns the LDraw objects currently selected in the file.
//
//==============================================================================
- (NSArray *) selectedObjects
{
	NSIndexSet      *selectedIndexes    = [fileContentsOutline selectedRowIndexes];
	NSUInteger      currentIndex        = [selectedIndexes firstIndex];
	NSMutableArray  *selectedObjects    = [NSMutableArray arrayWithCapacity:[selectedIndexes count]];
	id              currentObject       = nil;

	//Search through all the indexes and get the objects associated with them.
	while(currentIndex != NSNotFound){

		currentObject = [fileContentsOutline itemAtRow:currentIndex];
		if (currentObject != nil) {
			[selectedObjects addObject:currentObject];
		}

		currentIndex = [selectedIndexes indexGreaterThanIndex:currentIndex];
	}

	return selectedObjects;

}//end selectedObjects


//========== selectedModel =====================================================
//
// Purpose:		Returns the model that encloses the current selection, or nil
//				if there is no selection.
//
// Note:		If you intend to use this method's output to figure out which
//				model to display, then you need to convert a nil case into the
//				active model.
//
//==============================================================================
- (LDrawMPDModel *) selectedModel
{
	NSInteger   selectedRow     = [fileContentsOutline selectedRow];
	id          selectedItem    = [fileContentsOutline itemAtRow:selectedRow];

	return (LDrawMPDModel*)[selectedItem enclosingModel];

}//end selectedModel


//========== selectedModel =====================================================
//
// Purpose:		Returns the step that encloses (or is) the current selection, or
//				nil if there is no step in the selection chain.
//
//==============================================================================
- (LDrawStep *) selectedStep
{
	NSInteger   selectedRow     = [fileContentsOutline selectedRow];
	id          selectedItem    = [fileContentsOutline itemAtRow:selectedRow];

	return [selectedItem enclosingStep];

}//end selectedStep


//========== selectedStepComponent =============================================
//
// Purpose:		Returns the drawable LDraw element that is currently selected.
//				(e.g., Part, Quadrilateral, Triangle, etc.)
//
//				Returns nil if the selection is not one of these atomic LDraw
//				commands.
//
//==============================================================================
- (LDrawDirective *) selectedStepComponent
{
	NSInteger   selectedRow     = [fileContentsOutline selectedRow];
	id          selectedItem    = [fileContentsOutline itemAtRow:selectedRow];

	return [LDrawOutline stepComponentFromOutlineItem:selectedItem];
}//end selectedStep


//========== selectedPart ======================================================
//
// Purpose:		Returns the first part that is currently selected, or nil if no
//				part is selected.
//
//==============================================================================
- (LDrawPart *) selectedPart
{
	return [LDrawSelection firstPartInSelection:[self selectedObjects]];
}//end


//========== updateInspector ===================================================
//
// Purpose:		Updates the Inspector to display the currently-selected objects.
//				This should be called in response to any potentially state-
//				changing actions on a directive.
//
//==============================================================================
- (void) updateInspector
{
	NSArray *selectedObjects = [self selectedObjects];

	[[LDrawApplication sharedInspector] inspectObjects:selectedObjects];
	[[LDrawColorPanelController sharedColorPanel] updateSelectionWithObjects:selectedObjects];

}//end updateInspector


//========== showStepOfSelection ===============================================
//
// Purpose:		Changes the current step so that it holds the selection.
//
//==============================================================================
- (void) showStepOfSelection
{
	NSUserDefaults	*userDefaults		= [NSUserDefaults standardUserDefaults];
	NSArray			*selectedObjects	= [self selectedObjects];
	LDrawMPDModel	*selectedModel		= [self selectedModel];
	LDrawStep		*selectedStep		= [self selectedStep];
	NSInteger		 selectedStepIndex	= 0;
	NSInteger		 currentStepIndex	= 0;
	BOOL			 onlyStepSelected	= NO;
	BOOL			 goesBack			= NO;

	if(selectedModel == nil || selectedStep == nil)
		return;

	selectedStepIndex	= [selectedModel indexOfDirective:selectedStep];
	currentStepIndex	= [selectedModel maxStepIndexToOutput];
	onlyStepSelected	= [selectedObjects count] == 1
						  && [[selectedObjects firstObject] isKindOfClass:[LDrawStep class]];
	goesBack			= onlyStepSelected && [userDefaults boolForKey:STEP_SELECTION_GOES_BACK_KEY];

	// Go forward for any selection, so it is drawn. Go back only for a step
	// selected by itself, so a click on a part in the view keeps the step.
	if(selectedStepIndex > currentStepIndex || (goesBack && selectedStepIndex < currentStepIndex))
	{
		[self setCurrentStep:selectedStepIndex];
	}

}//end showStepOfSelection


// MARK: - MOVING AND ROTATING -

//========== moveSelectionBy: ==================================================
//
// Purpose:		Moves all selected (and moveable) directives in the direction
//				indicated by movementVector.
//
//==============================================================================
- (void) moveSelectionBy:(Vector3) movementVector
{
	for(id currentObject in [LDrawSelection movableDirectivesInSelection:[self selectedObjects]])
	{
		[self moveDirective: (LDrawDrawableElement*)currentObject
				inDirection: movementVector];
	}

}//end moveSelectionBy:


//========== nudgeSelectionBy: =================================================
//
// Purpose:		Nudges all selected (and nudgeable) directives in the direction
//				indicated by nudgeVector, which should be normalized. The exact
//				amount nudged is dependent on the directives themselves, but we
//				give them our best estimate based on the grid granularity.
//
//==============================================================================
- (void) nudgeSelectionBy:(Vector3)nudgeVector
{
	Vector3 worldNudge = ZeroPoint3;
	if([LDrawSelection worldNudge:&worldNudge
				  fromScreenNudge:nudgeVector
					  gridSpacing:[LDrawGrid spacingForMode:self->gridMode
										   fromUserDefaults:[NSUserDefaults standardUserDefaults]]
						selection:[self selectedObjects]] == NO)
	{
		return;
	}

	[self moveSelectionBy:worldNudge];
}//end nudgeSelectionBy:


//========== rotateSelectionAround:extraFine:aroundOrigin: =====================
//
// Purpose:		Rotates all selected parts in a clockwise direction around the
//				specified axis. The rotationAxis should be either
//				+/- i, +/- j or +/- k.
//
//				If extraFine is YES, the rotation angle is reduced in 5 times.
//
//				If aroundOrigin is YES, the rotation center is the origin of
//				the model, otherwize - the center of the selected directives.
//
//				This method is used by the rotate toolbar methods. It chooses
//				the actual number of degrees based on the current grid mode.
//
//==============================================================================
- (void) rotateSelectionAround:(Vector3)rotationAxis
					 extraFine:(BOOL)extraFine
				  aroundOrigin:(BOOL)aroundOrigin
{
	NSArray			*selectedObjects	= [self selectedObjects];
	float			 degreesToRotate	= [LDrawGrid rotationDegreesForMode:[self gridSpacingMode]
																	   kind:LDrawGridRotationAxis
																  extraFine:extraFine];
	Tuple3			 rotation			= [LDrawSelection rotationForAxis:rotationAxis degrees:degreesToRotate];

	rotation = [LDrawSelection partRelativeRotation:rotation
									   forSelection:selectedObjects
									   partRelative:(self->gridOrientation == LDrawGridOrientationPart)];

	LDrawRotationMode rotationMode = [LDrawSelection rotationModeForSelectionCount:[selectedObjects count]
																	  aroundOrigin:aroundOrigin];
	Point3 origin = {0};
	Point3 *fixedCenter = (rotationMode == LDrawRotateAroundFixedPoint) ? &origin : NULL;

	[self rotateSelection:rotation mode:rotationMode fixedCenter:fixedCenter];

}//end rotateSelectionAround:extraFine:aroundOrigin:


//========== rotateSelection:mode:fixedCenter: =================================
//
// Purpose:		Rotates the selected parts according to the specified mode.
//
// Parameters:	rotation	= degrees x,y,z to rotate
//				mode		= how to derive the rotation centerpoint
//				fixedCenter	= explicit centerpoint, or NULL if mode not equal to
//							  LDrawRotateAroundFixedPoint
//
//==============================================================================
- (void) rotateSelection:(Tuple3)rotation
					mode:(LDrawRotationMode)mode
			 fixedCenter:(Point3 *)fixedCenter
{
	NSArray     *selectedObjects    = [self selectedObjects]; //array of LDrawDirectives.
	Point3      rotationCenter      = [LDrawSelection rotationCenterForDirectives:selectedObjects
																			 mode:mode
																	  fixedCenter:fixedCenter];

	//rotate everything that can be rotated. That would be parts and only parts.
	for(LDrawPart *currentObject in [LDrawSelection partsInSelection:selectedObjects])
	{
		Point3 center = rotationCenter;
		if(mode == LDrawRotateAroundPartPositions)
			center = [currentObject position];

		[self rotatePart:currentObject
			   byDegrees:rotation
			 aroundPoint:center ];
	}

}//end rotateSelection:mode:fixedCenter:


//========== setSelectionToHidden: =============================================
//
// Purpose:		Hides or shows all the hideable selected elements.
//
//==============================================================================
- (void) setSelectionToHidden:(BOOL)hideFlag
{
	for(id currentObject in [LDrawSelection hideableDirectivesInSelection:[self selectedObjects]])
	{
		[self setElement:currentObject toHidden:hideFlag]; //undoable hook.
	}

}//end setSelectionToHidden:


@end

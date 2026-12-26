//==============================================================================
//
// File:		LDrawDocument+StepPartList.m
//
// Purpose:		The step parts list overlay on the main viewport: putting it on,
//				the edits it asks for, and following a callout into its submodel.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+StepPartList.h"

#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawCore/LPubPliConstrain.h>
#import <LDrawFeatures/LDrawStepCallout.h>
#import <LDrawFeatures/LDrawStepPartList.h>
#import <LDrawFeatures/LDrawStepPartListEdit.h>
#import <LDrawFeatures/LDrawStepPartListPolicy.h>
#import <LDrawStepEditing/LDrawStepCalloutEdit.h>
#import <LDrawStepRendering/LDrawStepCalloutPath.h>

#import "LDrawDocument+Arranging.h"
#import "LDrawDocument+LPubPage.h"
#import "LDrawDocument+Selection.h"
#import "LDrawDocument+UndoableEdits.h"
#import "LDrawDocument+Viewports.h"
#import "LDrawDocumentInternal.h"
#import "LDrawFileOutlineView.h"
#import "StepPartListController.h"


@implementation LDrawDocument (StepPartList)

//========== updateStepPartList ================================================
//
// Purpose:		Puts the step parts list overlay on the main viewport, or takes
//				it away.
//
//==============================================================================
- (void) updateStepPartList
{
	LDrawMPDModel *activeModel = [[self documentContents] activeModel];

	// What was arranged is written before the page goes, or moves to another
	// viewport, which would end arranging without writing it. The page is not
	// drawn for arranging once the main viewport is not the one it is on.
	if([self->stepPartListController isArranging] && [self canArrangeAssembly] == NO)
		[self finishArrangingAssembly];

	[self updateLPubPageCamera];

	if([self wantsStepPartList] == NO)
	{
		[self->stepPartListController detach];
		[self watchViewportForPageFit:nil];
		[self updateArrangeControls];
		return;
	}

	if(self->stepPartListController == nil)
	{
		// Created on first use, so a document that never shows the list does
		// not pay for the extra GPU surface.
		self->stepPartListController = [[StepPartListController alloc] init];
		[self->stepPartListController setDelegate:self];
		[self->stepPartListController setPageAnchor:self->pageAnchor];
	}

	[self watchViewportForPageFit:[self main3DViewport]];

	[self->stepPartListController setModel:activeModel];
	[self->stepPartListController setReturnTitle:[self calloutReturnTitle]];
	[self->stepPartListController attachToView:[self main3DViewport]];

	[self updateArrangeControls];

}//end updateStepPartList


//========== wantsStepPartList =================================================
//
// Purpose:		Whether the overlay is needed: for the step's list, its page or
//				its callouts, or for the button that leads back from a
//				called-out submodel.
//
//==============================================================================
- (BOOL) wantsStepPartList
{
	LDrawMPDModel *activeModel = [[self documentContents] activeModel];

	if([LDrawStepPartListPolicy showsAnythingInModel:activeModel])
		return YES;

	return [activeModel stepDisplay] && [LDrawStepPartList isEnabled] && [self->calloutPath isEmpty] == NO;

}//end wantsStepPartList


//========== stepPartListController:applyEdit:toStep: ==========================
//
// Purpose:		Performs the document change a finished frame resize asks for,
//				through the undoable path.
//
//==============================================================================
- (void) stepPartListController:(StepPartListController *)controller
					  applyEdit:(LDrawStepPartListEdit *)edit
						 toStep:(LDrawStep *)step
{
	NSUndoManager	*undoManager	= [self undoManager];
	LPubPliConstrain *existing		= [edit existingDirective];

	switch([edit kind])
	{
		case LDrawStepPartListEditKindNone:
			// The document already says this. Recording it would put a no-op in
			// the undo menu on every mouse-up.
			return;

		case LDrawStepPartListEditKindInsert:
			if(step == nil || [edit directiveToInsert] == nil)
				return;
			[self addDirective:[edit directiveToInsert] toParent:step atIndex:[edit insertIndex]];
			break;

		case LDrawStepPartListEditKindUpdate:
			if(existing == nil)
				return;

			// Before the setters: it records the old values, and it redraws on
			// undo and redo.
			[self preserveDirectiveState:existing];
			[existing setScope:LPubMetaScopeLocal];
			[existing setMode:[edit targetMode]];
			[existing setInches:[edit targetInches]];
			break;

		case LDrawStepPartListEditKindRemove:
			if(existing == nil)
				return;
			[self deleteDirective:existing];
			break;
	}

	[undoManager setActionName:NSLocalizedString([edit undoActionKey], nil)];

	[[self documentContents] noteNeedsDisplay];

}//end stepPartListController:applyEdit:toStep:


//========== stepPartListController:applyCalloutEdit:toStep: ===================
//
// Purpose:		Performs the document change a callout edit asks for, through
//				the undoable path, and selects the parts a conversion makes.
//
//==============================================================================
- (void) stepPartListController:(StepPartListController *)controller
			   applyCalloutEdit:(LDrawStepCalloutEdit *)edit
						 toStep:(LDrawStep *)step
{
	// First, as for Delete: a line that goes may be selected.
	if([edit kind] == LDrawStepCalloutEditKindRewrite)
		[fileContentsOutline deselectAll:self];

	NSUndoManager	*undoManager	= [self undoManager];
	BOOL			 changed		= NO;

	[undoManager beginUndoGrouping];
	changed = [edit applyToStep:step host:self];
	if(changed)
		[undoManager setActionName:NSLocalizedString([edit undoActionKey], nil)];
	[undoManager endUndoGrouping];

	if(changed == NO)
		return;

	if([[edit resultParts] count] > 0)
		[self flushDocChangesAndSelect:[edit resultParts]];
	[[self documentContents] noteNeedsDisplay];

}//end stepPartListController:applyCalloutEdit:toStep:


//========== stepPartListController:didChooseCallout:submodel: =================
//
// Purpose:		Shows the steps of a submodel a callout holds, and remembers
//				the step it was called out in.
//
// Notes:		Only a submodel of this file can be put on display. It is the
//				one that was clicked, when that can be shown.
//
//==============================================================================
- (void) stepPartListController:(StepPartListController *)controller
			   didChooseCallout:(LDrawStepCallout *)callout
					   submodel:(LDrawModel *)clicked
{
	LDrawMPDModel	*parent		= [[self documentContents] activeModel];
	NSArray			*submodels	= [[self documentContents] submodels];
	LDrawModel		*submodel	= [LDrawStepCalloutPath submodelOfCallout:callout
															   preferring:clicked
															  amongModels:submodels
																otherThan:parent];

	if(submodel == nil)
		return;

	[self->calloutPath leaveModel:parent atStepIndex:[parent maximumStepIndexForStepDisplay]];

	[self showModel:(LDrawMPDModel *)submodel atStepIndexOnCalloutPath:0];

}//end stepPartListController:didChooseCallout:submodel:


//========== stepPartListControllerDidChooseReturn: ============================
//
// Purpose:		Goes back to the step the model on display was called out in.
//
//==============================================================================
- (void) stepPartListControllerDidChooseReturn:(StepPartListController *)controller
{
	LDrawModel	*model		= nil;
	NSInteger	 stepIndex	= 0;
	BOOL		 isFound	= [self->calloutPath takeReturnModel:&model
													   stepIndex:&stepIndex
													 amongModels:[[self documentContents] submodels]];

	// The way back is gone, and its button goes with it.
	if(isFound == NO)
	{
		[self updateStepPartList];
		return;
	}

	[self showModel:(LDrawMPDModel *)model atStepIndexOnCalloutPath:stepIndex];

}//end stepPartListControllerDidChooseReturn:


//========== stepPartListControllerDidFinishArranging: =========================
//
// Purpose:		Return was pressed while arranging: Done.
//
//==============================================================================
- (void) stepPartListControllerDidFinishArranging:(StepPartListController *)controller
{
	[self doneArrangingAssembly];

}//end stepPartListControllerDidFinishArranging:


//========== stepPartListControllerDidCancelArranging: =========================
//
// Purpose:		Escape was pressed while arranging: Cancel.
//
//==============================================================================
- (void) stepPartListControllerDidCancelArranging:(StepPartListController *)controller
{
	[self cancelArrangingAssembly];

}//end stepPartListControllerDidCancelArranging:


//========== stepPartListControllerDidAskToArrange: ============================
//
// Purpose:		The page was Command-clicked: start arranging the step.
//
//==============================================================================
- (void) stepPartListControllerDidAskToArrange:(StepPartListController *)controller
{
	[self startArrangingAssembly];

}//end stepPartListControllerDidAskToArrange:


//========== stepPartListController:applyAssemblyEdit: =========================
//
// Purpose:		Writes the parts list's new place, dragged or chosen from its
//				menu, or the angle of a turned view, as one undoable edit.
//
//==============================================================================
- (void) stepPartListController:(StepPartListController *)controller
			  applyAssemblyEdit:(LDrawStepAssemblyEdit *)edit
{
	if([edit applyWithHost:self] == NO)
		return;

	[[self undoManager] setActionName:NSLocalizedString([edit undoActionKey], nil)];
	[[self documentContents] noteNeedsDisplay];

}//end stepPartListController:applyAssemblyEdit:


//========== stepPartListControllerDidAskForStepAngle: =========================
//
// Purpose:		The turned view's strip asked to turn back: the step is seen at
//				the angle LPub3D prints it at again, with the page held.
//
//==============================================================================
- (void) stepPartListControllerDidAskForStepAngle:(StepPartListController *)controller
{
	[self holdLPubPageDuringChange:^{
		[self updateViewingAngleToMatchStep];
	}];

}//end stepPartListControllerDidAskForStepAngle:


//========== stepPartListControllerDidArrange: =================================
//
// Purpose:		The step was laid out while arranging: the scope bar's fields
//				show the angle, size and offset as they are now.
//
//==============================================================================
- (void) stepPartListControllerDidArrange:(StepPartListController *)controller
{
	[self updateArrangeFields];

}//end stepPartListControllerDidArrange:


//========== stepPartListController:didStopArrangingWithPageScale: =============
//
// Purpose:		An edit put another step on display while arranging, so
//				arranging ended. What was arranged was for a step no longer
//				shown, and is dropped. As Cancel does, the page keeps the size
//				it had while arranging, the view goes back to the step's angle,
//				and the scope bar to its View controls.
//
//==============================================================================
- (void) stepPartListController:(StepPartListController *)controller
  didStopArrangingWithPageScale:(double)pageScale
{
	[self endArrangeFieldEditing];
	[self showStepAfterArrangingWithPageScale:pageScale];

}//end stepPartListController:didStopArrangingWithPageScale:


//========== showModel:atStepIndexOnCalloutPath: ===============================
//
// Purpose:		Puts a model on display at one of its steps, as a move along the
//				path of callouts followed.
//
// Notes:		The flag is up while the model changes, so the change is not
//				taken for the user choosing another model, which clears the
//				path.
//
//==============================================================================
- (void) showModel:(LDrawMPDModel *)model atStepIndexOnCalloutPath:(NSInteger)stepIndex
{
	// One hold for the model and the step, so the page ends where it began.
	[self holdLPubPageDuringModelChange:^{
		self->isFollowingCallout = YES;
		[self setActiveModel:model];
		self->isFollowingCallout = NO;

		[self setStepDisplay:YES];
		[self setCurrentStep:stepIndex];

		// The step is selected in the outline here: its model may be closed
		// there, and a step that did not change is not selected again.
		[self->fileContentsOutline expandItem:model];
		[self selectStep:stepIndex];

		// Off the page a step with no rotation of its own leaves the camera
		// where it is, which here is at the first step's angle.
		[self updateViewingAngleToMatchStep];

		// The step may not have changed, and then nothing else refreshes the
		// button.
		[self updateStepPartList];
	}];

}//end showModel:atStepIndexOnCalloutPath:


//========== calloutReturnTitle ================================================
//
// Purpose:		What the button that leads back says: the step and the model the
//				one on display was called out in. Nil when it was not reached
//				through a callout.
//
//==============================================================================
- (NSString *) calloutReturnTitle
{
	LDrawModel *model = [self->calloutPath returnModel];

	if(model == nil)
		return nil;

	return [NSString stringWithFormat:NSLocalizedString(@"StepCalloutReturn", nil),
			(long)[self->calloutPath returnStepNumber], [model browsingDescription]];

}//end calloutReturnTitle


//========== moveStepPartListToMainViewportIfNeeded ============================
//
// Purpose:		Puts the overlay on the largest viewport, if it is on another.
//
//==============================================================================
- (void) moveStepPartListToMainViewportIfNeeded
{
	LDrawView *host = [self->stepPartListController hostView];

	if(host != nil && host != [self main3DViewport])
		[self updateStepPartList];

}//end moveStepPartListToMainViewportIfNeeded


@end

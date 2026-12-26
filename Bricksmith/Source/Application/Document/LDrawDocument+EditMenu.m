//==============================================================================
//
// File:		LDrawDocument+EditMenu.m
//
// Purpose:		The Edit menu's actions: the clipboard, selecting, duplicating,
//				splitting steps and models, callouts, and rotating.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+EditMenu.h"

#import <LDrawCore/LDrawContainer.h>
#import <LDrawCore/LDrawDirective.h>
#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawEditing/LDrawClipboard.h>
#import <LDrawEditing/LDrawPaste.h>
#import <LDrawEditing/LDrawSelection.h>
#import <LDrawEditing/LDrawStructure.h>
#import <LDrawFeatures/LDrawColorPanelModel.h>
#import <LDrawFeatures/LDrawStepCallout.h>
#import <LDrawStepEditing/LDrawStepCalloutEdit.h>

#import "LDrawDocument+Arranging.h"
#import "LDrawDocument+Inserting.h"
#import "LDrawDocument+LPubPage.h"
#import "LDrawDocument+ModelsMenu.h"
#import "LDrawDocument+Pasteboard.h"
#import "LDrawDocument+PieceMenu.h"
#import "LDrawDocument+Selection.h"
#import "LDrawDocument+StepPartList.h"
#import "LDrawDocument+ToolsMenu.h"
#import "LDrawDocument+UndoableEdits.h"
#import "LDrawDocument+ViewMenu.h"
#import "LDrawDocument+Viewports.h"
#import "LDrawDocumentInternal.h"
#import "LDrawFileOutlineView.h"
#import "MovePanel.h"
#import "PartsLimitController.h"
#import "RotationPanelController.h"
#import "SearchPanelController.h"
#import "StepPartListController.h"


@implementation LDrawDocument (EditMenu)

//========== cut: ==============================================================
//
// Purpose:		Respond to an Edit->Cut action.
//
//==============================================================================
- (IBAction) cut:(id)sender {

	NSUndoManager	*undoManager		= [self undoManager];

	[self copy:sender];
	[self delete:sender]; //that was easy.

	[undoManager setActionName:NSLocalizedString(@"", nil)];

}//end cut:


//========== copy: =============================================================
//
// Purpose:		Respond to an Edit->Copy action.
//
//==============================================================================
- (IBAction) copy:(id)sender {

	NSPasteboard	*pasteboard			= [NSPasteboard generalPasteboard];
	NSArray			*selectedObjects	= [self selectedObjects];

	[self writeDirectives:selectedObjects
			 toPasteboard:pasteboard];

}//end copy:


//========== paste: ============================================================
//
// Purpose:		Respond to an Edit->Paste action, pasting the contents off the
//				standard copy/paste pasteboard.
//
//==============================================================================
- (IBAction) paste:(id)sender
{
	NSPasteboard	*pasteboard			= [NSPasteboard generalPasteboard];
	NSUndoManager	*undoManager		= [self undoManager];

	[self pasteFromPasteboard:pasteboard
		preventNameCollisions:YES
					   parent:[self selectedStep]
						index:NSNotFound
				nextToSimilar:NO];

	[undoManager setActionName:NSLocalizedString(@"", nil)];

}//end paste:


//========== delete: ===========================================================
//
// Purpose:		A delete request has arrived from somplace--it could be the
//				menus, the window, the outline view, etc. Our job is to delete
//				the current selection now.
//
// Notes:		This method conveniently has the same name as one in NSText;
//				that allows us to use the same menu item for both textual and
//				part delete.
//
//==============================================================================
- (IBAction) delete:(id)sender
{
	NSArray *selectedObjects = [self selectedObjects];

	// Clear the selection FIRST.  We already have a copy of the doomed objects;
	// if we don't clear the selection, deleting the objs OUT of the selection
	// will cause massive thrash of the outliner.
	[fileContentsOutline deselectAll:sender];

	for(LDrawDirective *currentObject in [LDrawStructure directivesInReverseDeletionOrder:selectedObjects])
	{
		if([self canDeleteDirective:currentObject displayErrors:YES])
		{	//above method will display an error if the directive can't be deleted.
			[self deleteDirective:currentObject];
		}
	}

	[[self documentContents] noteNeedsDisplay];

}//end delete:


//========== selectAll: ========================================================
//
// Purpose:		Selects all the visible LDraw elements in the active model. This
//				does not select the steps or model--only the contained elements
//				themselves. Hidden elements are also ignored.
//
//==============================================================================
- (IBAction) selectAll:(id)sender
{
	LDrawModel *activeModel = [[self documentContents] activeModel];
	NSArray    *visibleElements = [LDrawSelection visibleDirectivesIn:[activeModel allEnclosedElements]];

	// Use bulk directive set rather than calling selectDirective over and over.
	// selectDirective 4000 times is too slow - too much notification traffic.
	[self selectDirectives:visibleElements];

}//end selectAll:


//========== selectPartsWithLimitProblems: =====================================
//
// Purpose:		Selects the parts that break the parts limit, or beeps when
//				there are none.
//
//==============================================================================
- (IBAction) selectPartsWithLimitProblems:(id)sender
{
	if([self->partsLimitController selectProblemParts] == NO)
		NSBeep();

}//end selectPartsWithLimitProblems:


//========== duplicate: ========================================================
//
// Purpose:		Makes a copy of the selected object.
//
//==============================================================================
- (IBAction) duplicate:(id)sender
{
	// To take advantage of all the exceptionally cool copy/paste code we
	// already have, -duplicate: simply "copies" the selection onto a private
	// pasteboard then "pastes" it right back in. This avoids destroying the
	// general pasteboard, but allows us some fabulous code reuse. (In case you
	// haven't noticed, I'm proud of this!)
	NSPasteboard	*pasteboard			= [NSPasteboard pasteboardWithName:[LDrawClipboard duplicationPasteboardName]];
	NSArray			*selectedObjects	= [self selectedObjects];
	NSUndoManager	*undoManager		= [self undoManager];
	NSInteger 		indexOfObject		= NSNotFound;

	[[undoManager prepareWithInvocationTarget:self] selectDirectives:selectedObjects];

	indexOfObject = [LDrawPaste duplicatePasteIndexForSelection:selectedObjects
										  defaultNextModelIndex:[self nextModelIndex]];
	[self writeDirectives:selectedObjects toPasteboard:pasteboard];
	[self pasteFromPasteboard:pasteboard
		preventNameCollisions:YES
					   parent:nil
						index:indexOfObject
				nextToSimilar:YES];

	[undoManager setActionName:NSLocalizedString([LDrawPaste duplicateUndoActionKey], nil)];

}//end duplicate:

//========== find: ========================================================
//
// Purpose:		Opens the Find Parts dialog
//
//==============================================================================
- (IBAction) find:(id)sender
{
	SearchPanelController *searchPanel = [SearchPanelController searchPanel];
	[[searchPanel window] makeKeyAndOrderFront:sender];
} // end find:

//========== splitStep: ========================================================
//
// Purpose:		splitStep splits the selected directives out of their current
//				steps and puts them into a newly created step; the newly
//				created step is inserted directly BEFORE the last parent step of
//				the selection.  (Users can use this to rapidly 'break down' a
//				monolithic pile of bricks into sane steps.)
//
// Notes:		The function will only move selection directives that are
//				children of steps from a single model.
//
//==============================================================================
- (IBAction) splitStep:(id)sender
{
	NSUndoManager   *undoManager      = [self undoManager];
	LDrawContainer  *containingModel  = nil;
	LDrawStep       *highestStep      = nil;
	NSInteger        highestIndex     = 0;
	NSArray         *movedDirectives  = [LDrawStructure splitStepDirectivesFromSelection:[self selectedObjects]
																		 containingModel:&containingModel
																			  sourceStep:&highestStep
																			 insertIndex:&highestIndex];

	if([movedDirectives count] == 0)
		return;

	[fileContentsOutline deselectAll:sender];

	for(id child in movedDirectives)
	{
		[self deleteDirective:child];
	}

	LDrawStep *newStep = [LDrawStep emptyStep];

	// Do undo stuff before changing rotation
	[self preserveDirectiveState:highestStep];
	[LDrawStructure transferRotationFromStep:highestStep toStep:newStep];

	[self addDirective:newStep toParent:containingModel atIndex:highestIndex];

	for(id child in movedDirectives)
	{
		[self addDirective:child toParent:newStep];
	}

	[undoManager setActionName:NSLocalizedString([LDrawStructure splitStepUndoActionKey], nil)];

	[self flushDocChangesAndSelect:movedDirectives];

}//end splitStep:


//========== convertSelectionToCallout: =======================================
//
// Purpose:		Puts the selected parts into a new callout.
//
//==============================================================================
- (IBAction) convertSelectionToCallout:(id)sender
{
	LDrawStepCalloutEdit *edit = [LDrawStepCalloutEdit editConvertingSelection:[self selectedObjects]];

	[self stepPartListController:self->stepPartListController
				applyCalloutEdit:edit
						  toStep:[edit targetStep]];

}//end convertSelectionToCallout:


//========== convertCalloutToParts: ============================================
//
// Purpose:		Replaces the selected callout with the parts of its submodels.
//
//==============================================================================
- (IBAction) convertCalloutToParts:(id)sender
{
	LDrawStepCallout *callout = [LDrawStepCalloutEdit calloutInSelection:[self selectedObjects]];

	if(callout == nil)
		return;

	[self stepPartListController:self->stepPartListController
				applyCalloutEdit:[LDrawStepCalloutEdit editExpandingCallout:callout]
						  toStep:[callout step]];

}//end convertCalloutToParts:


//========== splitModel: =======================================================
//
// Purpose:		Deletes each split-able selected part and inserts the expanded
//				bricks (undo). The host still localizes the undo name.
//
//==============================================================================
- (IBAction) splitModel:(id)sender
{
	NSUndoManager  *undoManager = [self undoManager];
	NSMutableArray *addedParts  = [NSMutableArray arrayWithCapacity:10];

	for(LDrawSplitExpansion *expansion in [LDrawStructure splitExpansionsInSelection:[self selectedObjects]])
	{
		LDrawContainer *anchorParent = [expansion.anchor enclosingDirective];
		[self deleteDirective:expansion.anchor];

		for(LDrawPart *newPart in expansion.expandedParts)
		{
			[self addStepComponent:newPart parent:anchorParent index:NSNotFound];
			[addedParts addObject:newPart];
		}
	}

	[undoManager setActionName:NSLocalizedString([LDrawStructure splitModelUndoActionKey], nil)];

	[self flushDocChangesAndSelect:addedParts];
}//end splitModel:


//========== moveToParentModel: ================================================
//
// Purpose:		Move selected directives from submodel to the parent model(s)
//				where this submodel is inserted as a part.
//				This also works if selected directives are located in different
//				submodels.
//
// Notes:		If we get empty submodels or empty steps after moving stuff then
//				they will be deleted.
//
//==============================================================================
- (IBAction) moveToParentModel:(id)sender
{
	LDrawFile     *docContents = [self documentContents];
	NSUndoManager *undoManager = [self undoManager];
	NSArray       *directives  = [self selectedObjects];

	if (directives.count == 0) {
		return;
	}

	[fileContentsOutline deselectAll:sender];

	NSDictionary<NSString *, NSArray<LDrawDirective *> *> *modelsWithDirectives =
		[LDrawStructure directivesGroupedByEnclosingModelName:directives];

	for (NSString *subModelName in modelsWithDirectives) {
		NSArray<LDrawPart *> *references = [docContents partsWithName:subModelName];
		for (LDrawDirective *directive in modelsWithDirectives[subModelName]) {
			for (LDrawPart *ref in references) {
				LDrawDirective *copy = [LDrawStructure copyOfDirective:directive placedAtReference:ref];
				[self addDirective:copy toParent:ref.enclosingStep];
			}

			LDrawModel *parentModel = directive.enclosingModel;
			LDrawStep  *parentStep  = directive.enclosingStep;
			[self deleteDirective:directive];

			LDrawMoveToParentCleanup cleanup =
				[LDrawStructure cleanupAfterRemovingFromModel:parentModel step:parentStep];
			if (cleanup == LDrawMoveToParentCleanupEmptyModel) {
				[self deleteDirective:parentModel];
				for (LDrawPart *instance in references) {
					[self deleteDirective:instance];
				}
			}
			else if (cleanup == LDrawMoveToParentCleanupEmptyStep) {
				[self deleteDirective:parentStep];
			}
		}
	}

	[undoManager setActionName:NSLocalizedString([LDrawStructure moveToParentModelUndoActionKey], nil)];
	[[self documentContents] noteNeedsDisplay];

}//end moveToParentModel:


//========== orderFrontMovePanel: ==============================================
//
// Purpose:		Opens the advanced rotation panel that provides fine part
//				rotation controls.
//
//==============================================================================
- (IBAction) orderFrontMovePanel:(id)sender
{
	MovePanel *panel = [MovePanel movePanel];

	[panel makeKeyAndOrderFront:self];

}//end orderFrontMovePanel:


//========== orderFrontRotationPanel: ==========================================
//
// Purpose:		Opens the advanced rotation panel that provides fine part
//				rotation controls.
//
//==============================================================================
- (IBAction) orderFrontRotationPanel:(id)sender
{
	RotationPanelController *rotateController = [RotationPanelController rotationPanel];

	[[rotateController window] makeKeyAndOrderFront:self];

}//end openRotationPanel:


// MARK: -

//========== quickRotateClicked: ===============================================
//
// Purpose:		One of the quick rotation shortcuts was clicked. Build a
//				rotation in the requested direction (deduced from the sender's
//				tag).
//
//==============================================================================
- (IBAction) quickRotateClicked:(id)sender
{
	Vector3 rotation = ZeroPoint3;

	if([LDrawSelection quickRotationAxis:&rotation forMenuTag:[sender tag]])
		[self rotateSelectionAround:rotation extraFine:NO aroundOrigin:NO];

}//end quickRotateClicked:


//========== quickRotateFineClicked: ===========================================
//
// Purpose:		One of the quick rotation shortcuts was clicked. Build a
//				rotation in the requested direction (deduced from the sender's
//				tag).
//				Extra fine modification.
//
//==============================================================================
- (IBAction) quickRotateFineClicked:(id)sender
{
	Vector3 rotation = ZeroPoint3;

	if([LDrawSelection quickRotationAxis:&rotation forMenuTag:[sender tag]])
		[self rotateSelectionAround:rotation extraFine:YES aroundOrigin:NO];

}//end quickRotateFineClicked:


//========== quickRotateAroundOriginClicked: ===================================
//
// Purpose:		One of the quick rotation shortcuts was clicked. Build a
//				rotation in the requested direction (deduced from the sender's
//				tag).
//				Around model origin modification.
//
//==============================================================================
- (IBAction) quickRotateAroundOriginClicked:(id)sender
{
	Vector3 rotation = ZeroPoint3;

	if([LDrawSelection quickRotationAxis:&rotation forMenuTag:[sender tag]])
		[self rotateSelectionAround:rotation extraFine:NO aroundOrigin:YES];

}//end quickRotateAroundOriginClicked:


//========== quickRotateFineAroundOriginClicked: ===============================
//
// Purpose:		One of the quick rotation shortcuts was clicked. Build a
//				rotation in the requested direction (deduced from the sender's
//				tag).
//				Around model origin with extra fine modification.
//
//==============================================================================
- (IBAction) quickRotateFineAroundOriginClicked:(id)sender
{
	Vector3 rotation = ZeroPoint3;

	if([LDrawSelection quickRotationAxis:&rotation forMenuTag:[sender tag]])
		[self rotateSelectionAround:rotation extraFine:YES aroundOrigin:YES];

}//end quickRotateFineAroundOriginClicked:


//========== randomizeLDrawColors: =============================================
//
// Purpose:		Randomizes every part in the selection to be one of the parts
//				found in the selection.
//
//				This is meant for a power tool, e.g. if you want to turn a big
//				pile of 1x1 plates into "gravel", you can color the entire set
//				gray and then change a few to the other colors (maybe black,
//				brown, etc.).  randomimzeLDrawColors will randomize the entire
//				set.
//
// Notes:		We try to avoid consecutive colors - if the underlying bricks
//				were built "in order", this gives an author a way to avoid
//				aestheticly ugly blocks of repeating colors that are present
//				in true random distributions.
//
//				This routine depends on LDrawColors hasing into sets with
//				deduplication.  This _does_ work for colors that come from
//				the palettte, but I have not tested it with models that use
//				custom colors in an LDraw directive in their MPD file.
//
//==============================================================================
- (void) randomizeLDrawColors:(id)sender
{
	NSArray				*colorable	= [LDrawSelection colorableDirectivesInSelection:[self selectedObjects]];
	LDrawPartLimitTable	*table		= [self->partsLimitController restrictingTable];
	NSArray				*colors		= nil;

	colors = [LDrawSelection randomizedColorsForDirectives:colorable
											 allowedColors:[LDrawColorPanelModel randomColorTestForTable:table]];

	NSUInteger count = [colors count];
	for(NSUInteger counter = 0; counter < count; ++counter)
	{
		// setObject:toColor builds undo steps; AppKit merges them into one.
		[self setObject:colorable[counter]
				toColor:colors[counter]];
	}
	if(count > 0)
	{
		[[self documentContents] noteNeedsDisplay];
	}
}//end randomizeLDrawColors:


//========== changeOrigin: =====================================================
//
// Purpose:		Applies origin-change matrices as one undoable action.
//
//==============================================================================
- (IBAction) changeOrigin:(NSButton *)sender
{
	LDrawOriginChangeKind kind = LDrawOriginChangeByPosition;

	if([LDrawStructure originChangeKind:&kind forMenuTag:[sender tag]] == NO)
		kind = LDrawOriginChangeByPosition;

	NSArray *updates = [LDrawStructure originPartUpdatesForSelection:[self selectedObjects]
																kind:kind];
	if([updates count] == 0) return;

	[self applyPartUpdates:updates
				actionName:NSLocalizedString([LDrawStructure changeOriginUndoActionKey], nil)];

}//end changeOrigin:


@end

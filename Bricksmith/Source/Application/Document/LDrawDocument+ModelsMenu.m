//==============================================================================
//
// File:		LDrawDocument+ModelsMenu.m
//
// Purpose:		The Models menu's actions: adding models, steps, parts and other
//				lines, and the LSynth submenu.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+ModelsMenu.h"

#import <LDrawCore/LDrawColor.h>
#import <LDrawCore/LDrawComment.h>
#import <LDrawCore/LDrawConditionalLine.h>
#import <LDrawCore/LDrawContainer.h>
#import <LDrawCore/LDrawDirective.h>
#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawHighResPrimitives.h>
#import <LDrawCore/LDrawLSynth.h>
#import <LDrawCore/LDrawLSynthDirective.h>
#import <LDrawCore/LDrawLine.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawCore/LDrawQuadrilateral.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawCore/LDrawTriangle.h>
#import <LDrawCore/LPubCommand.h>
#import <LDrawCore/LPubRemoveGroup.h>
#import <LDrawEditing/LDrawEditorStrings.h>
#import <LDrawEditing/LDrawInsertion.h>
#import <LDrawEditing/LDrawStructure.h>
#import <LDrawFeatures/LDrawGrid.h>
#import <LDrawFeatures/LDrawRelatedParts.h>
#import <LDrawFeatures/LSynthConfiguration.h>

#import "LDrawColorPanelController.h"
#import "LDrawDocument+Arranging.h"
#import "LDrawDocument+EditMenu.h"
#import "LDrawDocument+Inserting.h"
#import "LDrawDocument+LPubPage.h"
#import "LDrawDocument+PieceMenu.h"
#import "LDrawDocument+Selection.h"
#import "LDrawDocument+StepPartList.h"
#import "LDrawDocument+ToolsMenu.h"
#import "LDrawDocument+UndoableEdits.h"
#import "LDrawDocument+ViewMenu.h"
#import "LDrawDocument+Viewports.h"
#import "LDrawDocumentInternal.h"
#import "LDrawFileOutlineView.h"
#import "LDrawView.h"
#import "MinifigureDialogController.h"
#import "PartBrowserDataSource.h"
#import "PartBrowserPanelController.h"


@implementation LDrawDocument (ModelsMenu)

//========== addModelClicked: ==================================================
//
// Purpose:		Create a new model and add it to the current file.
//
//==============================================================================
- (IBAction) addModelClicked:(id)sender
{
	LDrawMPDModel	*newModel		= [LDrawMPDModel model];
	NSInteger 		index	 		= [self nextModelIndex];

	[self addModel:newModel atIndex:index preventNameCollisions:YES];
	[self setActiveModel:newModel];

}//end modelSelected


//========== addModelFromSelectionClicked: =====================================
//
// Purpose:		Creates a new sub-model whose contents are the currently
//				selected parts.  Parts are moved to the sub-model, using the
//				first selected part as the origin.
//
//				A new part is placed in the current model referencing the newly
//				made sub-mode.  This means the user sees the same contents, but
//				via a reference.
//
//==============================================================================
- (IBAction) addModelFromSelectionClicked:(id)sender
{
	NSUndoManager *undoManager = [self undoManager];
	NSArray       *directives  = [self selectedObjects];
	LDrawPart     *anchor      = [LDrawStructure anchorPartInSelection:directives];
	Matrix4        anchorMatrix;
	Matrix4        correction;

	if(anchor == nil)
		return;
	if([LDrawStructure modelFromSelectionAnchorMatrix:&anchorMatrix
										   correction:&correction
											forAnchor:anchor] == NO)
		return;

	LDrawContainer *anchorParent = [anchor enclosingDirective];
	[fileContentsOutline deselectAll:sender];

	LDrawMPDModel *newModel = [LDrawMPDModel model];
	[self addModel:newModel atIndex:NSNotFound preventNameCollisions:YES];

	for(LDrawOriginPartUpdate *update in [LDrawStructure rebasedPartUpdatesInSelection:directives
																			correction:correction])
	{
		[[undoManager prepareWithInvocationTarget:self]
			setTransformation:update.previousComponents forPart:update.part];

		Matrix4 matrix = update.matrix;
		[update.part setTransformationMatrix:&matrix];
	}

	LDrawStep *step = [LDrawStructure lastStepOfModel:newModel];
	for(LDrawDirective *d in directives)
	{
		[self deleteDirective:d];
		[self addDirective:d toParent:step atIndex:[[step subdirectives] count]];
	}

	LDrawColor *selectedColor = [[LDrawColorPanelController sharedColorPanel] LDrawColor];
	LDrawPart  *newPart       = [LDrawStructure referencePartForSubmodelName:[newModel modelName]
																anchorMatrix:anchorMatrix
																	   color:selectedColor];
	[self addStepComponent:newPart parent:anchorParent index:NSNotFound];

	[undoManager setActionName:NSLocalizedString([LDrawStructure modelFromSelectionUndoActionKey], nil)];

	[self flushDocChangesAndSelect:[NSArray arrayWithObject:newPart]];

}//end addModelFromSelectionClicked:


//========== addStepClicked: ===================================================
//
// Purpose:		Adds a new step wherever it belongs.
//
//==============================================================================
- (IBAction) addStepClicked:(id)sender
{
	LDrawStep		*newStep		= [LDrawStep emptyStep];
	LDrawMPDModel 	*model 			= [self selectedModel];
	NSInteger 		nextStepIdx 	= [LDrawInsertion indexAfterDirective:[self selectedStep]
																 inParent:model];

	[self addStep:newStep parent:model index:nextStepIdx];

}//end addStepClicked:


//========== addPartClicked: ===================================================
//
// Purpose:		Adds a new step to the currently-displayed model. If a part of
//				the model is already selected, the step will be added after
//				selection. Otherwise, the step appears at the end of the list.
//
//==============================================================================
- (IBAction) addPartClicked:(id)sender
{
	PartBrowserPanelController	*partBrowserController	= nil;

	partBrowserController = [PartBrowserPanelController sharedPartBrowserPanel];

	//is it open and foremost?
	if([[partBrowserController window] isKeyWindow])
		[[partBrowserController partBrowser] addPartClicked:sender];
	else
		[[partBrowserController window] makeKeyAndOrderFront:sender];

}//end addPartClicked:


//========== addSubmodelReferenceClicked: ======================================
//
// Purpose:		Add a reference in the current model to the MPD submodel
//				selected.
//
// Parameters:	sender: the NSMenuItem representing the submodel to add.
//
//==============================================================================
- (void) addSubmodelReferenceClicked:(id)sender
{
	NSString		*partName			= [[sender representedObject] modelName];
	LDrawMPDModel	*activeModel		= [[self documentContents] activeModel];
	LDrawMPDModel	*destinationModel	= [LDrawInsertion destinationModelPreferring:[self selectedModel]
																	   fallingBackTo:activeModel];
	BOOL			circularReference	= [LDrawInsertion insertingSubmodelNamed:partName
																		  inFile:[self documentContents]
													   wouldCycleWithDestination:destinationModel];

	//We got a part; let's add it!
	if([LDrawInsertion shouldInsertSubmodelNamed:partName whenCircularReference:circularReference])
	{
		[self addPartNamed:partName];
	}

	if(circularReference)
	{
		NSAlert *alert = [[NSAlert alloc] init];

		[alert setMessageText:NSLocalizedString([LDrawInsertion circularReferenceMessageKey], nil)];
		[alert setInformativeText:NSLocalizedString([LDrawInsertion circularReferenceInformativeKey], nil)];

		NSBeep();
		[alert beginSheetModalForWindow:[self windowForSheet] completionHandler:nil];
	}
}//end addSubmodelReferenceClicked:


//========== addLineClicked: ===================================================
//
// Purpose:		Adds a new line primitive to the currently-displayed model.
//
//==============================================================================
- (IBAction) addLineClicked:(id)sender
{
	LDrawColor      *selectedColor  = [[LDrawColorPanelController sharedColorPanel] LDrawColor];
	Point3           anchor         = [LDrawInsertion anchorPositionForPart:self->lastSelectedPart];
	LDrawLine       *newLine        = [LDrawInsertion lineAtAnchor:anchor color:selectedColor];
	NSUndoManager   *undoManager    = [self undoManager];

	[self addStepComponent:newLine parent:nil index:NSNotFound];

	[undoManager setActionName:NSLocalizedString([LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoLine], nil)];
	[self flushDocChangesAndSelect:[NSArray arrayWithObject:newLine]];

}//end addLineClicked:


//========== addTriangleClicked: ===============================================
//
// Purpose:		Adds a new triangle primitive to the currently-displayed model.
//
//==============================================================================
- (IBAction) addTriangleClicked:(id)sender
{
	LDrawColor      *selectedColor  = [[LDrawColorPanelController sharedColorPanel] LDrawColor];
	Point3           anchor         = [LDrawInsertion anchorPositionForPart:self->lastSelectedPart];
	LDrawTriangle	*newTriangle	= [LDrawInsertion triangleAtAnchor:anchor color:selectedColor];
	NSUndoManager	*undoManager	= [self undoManager];

	[self addStepComponent:newTriangle parent:nil index:NSNotFound];

	NSString *actionKey = [LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoTriangle];
	[undoManager setActionName:NSLocalizedString(actionKey, nil)];
	[self flushDocChangesAndSelect:[NSArray arrayWithObject:newTriangle]];

}//end addTriangleClicked:


//========== addQuadrilateralClicked: ==========================================
//
// Purpose:		Adds a new quadrilateral primitive to the currently-displayed
//				model.
//
//==============================================================================
- (IBAction) addQuadrilateralClicked:(id)sender
{
	LDrawColor          *selectedColor      = [[LDrawColorPanelController sharedColorPanel] LDrawColor];
	Point3               anchor             = [LDrawInsertion anchorPositionForPart:self->lastSelectedPart];
	LDrawQuadrilateral  *newQuadrilateral   = [LDrawInsertion quadrilateralAtAnchor:anchor color:selectedColor];
	NSUndoManager       *undoManager        = [self undoManager];

	[self addStepComponent:newQuadrilateral parent:nil index:NSNotFound];

	NSString *actionKey = [LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoQuadrilateral];
	[undoManager setActionName:NSLocalizedString(actionKey, nil)];
	[self flushDocChangesAndSelect:[NSArray arrayWithObject:newQuadrilateral]];

}//end addQuadrilateralClicked:


//========== addConditionalClicked: ============================================
//
// Purpose:		Adds a new conditional-line primitive to the currently-displayed
//				model.
//
//==============================================================================
- (IBAction) addConditionalClicked:(id)sender
{
	LDrawColor              *selectedColor  = [[LDrawColorPanelController sharedColorPanel] LDrawColor];
	Point3                   anchor         = [LDrawInsertion anchorPositionForPart:self->lastSelectedPart];
	LDrawConditionalLine    *newConditional = [LDrawInsertion conditionalLineAtAnchor:anchor color:selectedColor];
	NSUndoManager           *undoManager    = [self undoManager];

	[self addStepComponent:newConditional parent:nil index:NSNotFound];

	NSString *actionKey = [LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoConditionalLine];
	[undoManager setActionName:NSLocalizedString(actionKey, nil)];
	[self flushDocChangesAndSelect:[NSArray arrayWithObject:newConditional]];

}//end addConditionalClicked:


//========== addCommentClicked: ================================================
//
// Purpose:		Adds a new comment primitive to the currently-displayed model.
//
//==============================================================================
- (IBAction) addCommentClicked:(id)sender
{
	LDrawComment	*newComment		= [LDrawInsertion comment];
	NSUndoManager	*undoManager	= [self undoManager];

	[self addStepComponent:newComment parent:nil index:NSNotFound];

	NSString *actionKey = [LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoComment];
	[undoManager setActionName:NSLocalizedString(actionKey, nil)];
	[self flushDocChangesAndSelect:[NSArray arrayWithObject:newComment]];

}//end addCommentClicked:


//========== addRawCommandClicked: =============================================
//
// Purpose:		Adds a new raw command to the currently-displayed model.
//
//==============================================================================
- (IBAction) addRawCommandClicked:(id)sender
{
	LDrawMetaCommand	*newCommand		= [LDrawInsertion metaCommand];
	NSUndoManager		*undoManager	= [self undoManager];

	[self addStepComponent:newCommand parent:nil index:NSNotFound];

	NSString *actionKey = [LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoMetaCommand];
	[undoManager setActionName:NSLocalizedString(actionKey, nil)];
	[self flushDocChangesAndSelect:[NSArray arrayWithObject:newCommand]];

}//end addCommentClicked:


//========== addLPubCommandClicked: ============================================
//
// Purpose:		Adds a new generic LPub command to the currently-displayed model.
//
//==============================================================================
- (IBAction) addLPubCommandClicked:(id)sender
{
	LPubCommand		*newCommand		= [LDrawInsertion lpubCommand];
	NSUndoManager	*undoManager	= [self undoManager];

	[self addStepComponent:newCommand parent:nil index:NSNotFound];

	NSString *actionKey = [LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoLPubCommand];
	[undoManager setActionName:NSLocalizedString(actionKey, nil)];
	[self flushDocChangesAndSelect:[NSArray arrayWithObject:newCommand]];

}//end addLPubCommandClicked:


//========== addRemoveGroupClicked: ============================================
//
// Purpose:		Adds a new LPub Remove Group command to the currently-displayed
//				model.
//
//==============================================================================
- (IBAction) addRemoveGroupClicked:(id)sender
{
	LPubRemoveGroup	*newCommand		= [LDrawInsertion lpubRemoveGroup];
	NSUndoManager	*undoManager	= [self undoManager];

	[self addStepComponent:newCommand parent:nil index:NSNotFound];

	NSString *actionKey = [LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoRemoveGroup];
	[undoManager setActionName:NSLocalizedString(actionKey, nil)];
	[self flushDocChangesAndSelect:[NSArray arrayWithObject:newCommand]];

}//end addRemoveGroupClicked:


//========== addRelatedPartClicked: ============================================
//
// Purpose:		Adds the related child part for a selected parent part.
//
// Notes:		Right now we use the last selected part as a cheat for the
//				parent we need to insert.  Someday if I can figure out how to
//				insert multiple parts in a single undo, we can iterate on the
//				selection and add one part per selection.  This would speed up
//				adding the same glass to a whole pile of windows, for example.
//
//==============================================================================
- (IBAction) addRelatedPartClicked:(id)sender
{
	LDrawRelatedPart   *relatedPart		= [sender representedObject];
	NSUndoManager      *undoManager		= [self undoManager];
	LDrawColor         *selectedColor	= [[LDrawColorPanelController sharedColorPanel] LDrawColor];

	// Snapshot selection first — inserting parts would change it under us.
	NSArray *parentParts = [NSArray arrayWithArray:selectedDirectives];
	NSArray *newParts    = [relatedPart childPartsForSelection:parentParts color:selectedColor];

	for(LDrawPart *newPart in newParts)
	{
		[self addStepComponent:newPart parent:nil index:NSNotFound];
	}

	[self flushDocChangesAndSelect:newParts];
	NSString *actionKey = [LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoRelatedPart];
	[undoManager setActionName:NSLocalizedString(actionKey, nil)];
}//end addRelatedPartClicked


//========== addMinifigure: ====================================================
//
// Purpose:		Create a new minifigure with the amazing Minifigure Generator
//				and add it to the model.
//
//==============================================================================
- (void) addMinifigure:(id)sender
{
	MinifigureDialogController  *minifigDialog  = [MinifigureDialogController new];
	NSInteger                   result          = NSModalResponseCancel;
	LDrawMPDModel               *minifigure     = nil;

	result = [minifigDialog runModal];
	if(result == NSModalResponseOK)
	{
		minifigure = [minifigDialog minifigure];
		[self addModel:minifigure atIndex:NSNotFound preventNameCollisions:YES];
	}

}//end addMinifigure:


//========== modelSelected: ====================================================
//
// Purpose:		A new model from the Models menu was chosen to be the active
//				model.
//
// Parameters:	sender: an NSMenuItem representing the model to make active.
//
//==============================================================================
- (void) modelSelected:(id)sender
{
	LDrawMPDModel	*newActiveModel		= [sender representedObject];

	[self setActiveModel:newActiveModel];

}//end modelSelected


// MARK: - LSYNTH SUBMENU -

//========== insertSynthesizableDirective: =====================================
//
// Purpose:		Insert a synthesizable directive into the model.  This is a
//              hose, band or part.
//
// Parameters:	sender: an NSMenuItem representing the model to make active.
//
//==============================================================================
- (void) insertSynthesizableDirective:(id)sender
{
	NSDictionary	*synthEntry			= [sender representedObject];
	NSString		*type				= [synthEntry objectForKey:@"LSYNTH_TYPE"];
	LDrawColor		*selectedColor		= [[LDrawColorPanelController sharedColorPanel] LDrawColor];
	NSUndoManager	*undoManager		= [self undoManager];
	LDrawLSynth		*synthesizedObject	= [[LSynthConfiguration sharedInstance]
											synthesizableDirectiveWithType:type
																	 color:selectedColor];

	[self addStepComponent:synthesizedObject parent:nil index:NSNotFound];

	NSString *actionFormat = NSLocalizedString([LDrawInsertion undoActionFormatKeyForAddingLSynth], nil);
	[undoManager setActionName:[NSString stringWithFormat:actionFormat, [synthEntry objectForKey:@"title"]]];
	[self flushDocChangesAndSelect:[NSArray arrayWithObject:synthesizedObject]];

}//end insertSynthesizedDirective:


//========== insertLSynthConstraint: =======================================
//
// Purpose:		Insert a synthesizable directive constraint into the model.
//              We don't distinguish between hose or band constraints since
//              both types can be used for either synthesizable type.
//
// Parameters:	sender: an NSMenuItem representing the constraint to insert
//
//==============================================================================
-(void) insertLSynthConstraint:(id)sender
{
	NSUndoManager	*undoManager		= [self undoManager];
	LDrawContainer	*parent				= nil;
	NSInteger		 index				= NSNotFound;

	if(self->lastSelectedPart == nil)
	{
		return;
	}

	if([LDrawStructure lsynthInsertionParent:&parent
									   index:&index
							 forLastSelected:self->lastSelectedPart] == NO)
	{
		NSLog(@"BIG FAT CONSTRAINT ADDING ERROR");
		return;
	}

	LDrawColor *currentColor = [[LDrawColorLibrary sharedColorLibrary] colorForCode:LDrawCurrentColor];
	LDrawPart *constraint = [LDrawInsertion partNamed:[[sender representedObject] objectForKey:@"partName"]
												color:currentColor
								 copyingTransformFrom:lastSelectedPart];

	[self addDirective:constraint toParent:parent atIndex:index];
	[(LDrawLSynth *)parent synthesize];
	[parent noteNeedsDisplay];

	[self flushDocChangesAndSelect:[NSArray arrayWithObject:constraint]];
	NSString *actionKey = [LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoLSynthConstraint];
	[undoManager setActionName:NSLocalizedString(actionKey, nil)];

} // end insertLSynthConstraint

//========== surroundLSynthConstraints: ========================================
//
// Purpose:		Placeholder for a future Model → LSynth → Surround Selection
//				command. Would wrap the current selection in INSIDE/OUTSIDE
//				constraints. Menu wiring is still commented out in
//				-buildMainMenu.
//
//==============================================================================
-(void) surroundLSynthConstraints:(id)sender
{
	NSLog(@"surroundLSynthConstraints");
}

//========== invertLSynthConstraintSelection: ==================================
//
// Purpose:		Placeholder for a future Model → LSynth → Invert Selection
//				command. Would flip INSIDE/OUTSIDE on selected constraints.
//				Menu wiring is still commented out in -buildMainMenu.
//
//==============================================================================
-(void) invertLSynthConstraintSelection:(id)sender
{
	NSLog(@"invertLSynthConstraintSelection");
}

//========== insertINSIDEOUTSIDELSynthDirective: ===============================
//
// Purpose:		Insert an LSynth direction directive, INSIDE or OUTSIDE, which
//              causes a constraint to switch the side the band passes it.
//
//==============================================================================
-(void) insertINSIDEOUTSIDELSynthDirective:(id)sender
{
	NSUndoManager	*undoManager		= [self undoManager];
	LDrawContainer	*parent				= nil;
	NSInteger		 index				= NSNotFound;
	NSString		*command			= [LDrawStructure lsynthDirectionCommandForMenuTag:[(NSMenuItem *)sender tag]];
	NSString		*undoKey			= [LDrawStructure lsynthInsertUndoKeyForMenuTag:[(NSMenuItem *)sender tag]];

	if(self->lastSelectedPart == nil || command == nil)
	{
		return;
	}
	if([LDrawStructure lsynthInsertionParent:&parent
									   index:&index
							 forLastSelected:self->lastSelectedPart] == NO)
	{
		return;
	}

	LDrawLSynthDirective *direction = [[LDrawLSynthDirective alloc] init];
	[direction setCommandString:command];

	[self addDirective:direction toParent:parent atIndex:index];
	[(LDrawLSynth *)parent synthesize];
	[parent noteNeedsDisplay];

	[self flushDocChangesAndSelect:[NSArray arrayWithObject:direction]];
	[[self foremostWindow] makeFirstResponder:mostRecentLDrawView];
	[undoManager setActionName:NSLocalizedString(undoKey, nil)];

}//end insertINSIDEOUTSIDELSynthDirective:


//========== convertToHighResPrimitives: =======================================
//
// Purpose:		Changes low-res directives into high-res quality for "48" folder.
//
// Notes:		If nothing is selected, all directives are converted.
//
//==============================================================================
- (IBAction) convertToHighResPrimitives:(id)sender
{
	NSUndoManager  *undoManager  = [self undoManager];
	LDrawMPDModel *activeModel   = self.documentContents.activeModel;
	NSMutableArray *directives   = [[LDrawStructure highResSourceDirectivesFromSelection:[self selectedObjects]
																			 activeModel:activeModel] mutableCopy];
	NSMutableArray *unknownLines = [NSMutableArray array];

	[fileContentsOutline deselectAll:sender];

	for(int axis = 0; axis < 3; axis++)
	{
		NSArray<LDrawHighResReplacement *> *replacements =
			[LDrawHighResPrimitives replacementsForDirectives:directives
														 axis:(LDrawAxis)axis
												 unknownLines:unknownLines];

		for(LDrawHighResReplacement *replacement in replacements)
		{
			LDrawDirective *originalDirective = replacement.original;
			NSArray        *newDirectives     = replacement.highRes.primitives;
			LDrawContainer *parent            = [originalDirective enclosingDirective];
			if(parent)
			{
				NSInteger index = [parent indexOfDirective:originalDirective];
				[self deleteDirective:originalDirective];
				for(LDrawDirective *directive in newDirectives)
				{
					[self addDirective:directive toParent:parent atIndex:index++];
				}
			}
			[directives removeObjectIdenticalTo:originalDirective];
		}
	}

	[undoManager setActionName:NSLocalizedString([LDrawStructure convertPrimitivesUndoActionKey], nil)];
	[[self documentContents] noteNeedsDisplay];
}//end convertToHighResPrimitives:


//========== centerModel: ======================================================
//
// Purpose:		Moves the active model's bottom center to its origin, in steps
//				of the current grid. The parts that use the model move the other
//				way, so the models that use it look the same.
//
//==============================================================================
- (IBAction) centerModel:(id)sender
{
	LDrawMPDModel	*activeModel	= [[self documentContents] activeModel];
	float			gridSpacing		= [LDrawGrid spacingForMode:[self gridSpacingMode]
											   fromUserDefaults:[NSUserDefaults standardUserDefaults]];
	NSArray			*moves			= [LDrawStructure centeringMovesForModel:activeModel
																 gridSpacing:gridSpacing];
	NSString		*modelName		= [LDrawEditorStrings shortenedName:[activeModel browsingDescription]
														  maximumLength:30];
	NSString		*format			= NSLocalizedString([LDrawStructure centerModelUndoActionFormatKey], nil);

	if([moves count] == 0)
		return;

	[self applyMoves:moves actionName:[NSString stringWithFormat:format, modelName]];

}//end centerModel:


@end

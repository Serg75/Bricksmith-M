//==============================================================================
//
// File:		LDrawDocument+Inserting.m
//
// Purpose:		Adding models, steps, parts and other lines to the file, each in
//				the right place.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+Inserting.h"

#import <LDrawCore/LDrawColor.h>
#import <LDrawCore/LDrawContainer.h>
#import <LDrawCore/LDrawDirective.h>
#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawEditing/LDrawInsertion.h>
#import <LDrawEditing/LDrawPaste.h>
#import <LDrawEditing/LDrawStructure.h>

#import "LDrawColorPanelController.h"
#import "LDrawDocument+Selection.h"
#import "LDrawDocument+UndoableEdits.h"
#import "LDrawDocumentInternal.h"
#import "LDrawFileOutlineView.h"
#import "LDrawView.h"
#import "StringUtilities.h"


@implementation LDrawDocument (Inserting)

//========== addModel: =========================================================
//
// Purpose:		Add newModel to the current file.
//
// Notes:		Duplicate model names are verboten if renameModels is true, so
//				if newModel's name matches an existing model name, an approriate
//				"copy X" will be appended automatically.
//
//				There is a bug here in that if several models having references
//				to one another are pasted at once into a file with name
//				conflicts, the file reference structure of the pasted models
//				will point to the wrong names once this method does its renaming
//				magic. To this I respond, "don't do that."
//
//==============================================================================
- (void) addModel:(LDrawMPDModel *)newModel atIndex:(NSInteger)insertAtIndex preventNameCollisions:(BOOL)renameModels
{
	NSString        *proposedModelName  = [newModel modelName];
	NSUndoManager   *undoManager        = [self undoManager];
	NSInteger       rowForItem          = 0;

	// Derive a non-duplicating name for this new model
	if(renameModels)
	{
		while([[self documentContents] modelWithName:proposedModelName] != nil)
		{
			proposedModelName = [StringUtilities nextCopyPathForFilePath:proposedModelName];
		}
		[newModel setModelName:proposedModelName];
	}

	// Insert
	if(insertAtIndex == NSNotFound)
	{
		[self addDirective:newModel toParent:[self documentContents]];
	}
	else
	{
		[self addDirective:newModel toParent:[self documentContents] atIndex:insertAtIndex];
	}

	// Select the new model.
	// Ben says: why is it legal for us to directly synchronously select the mode? (This is one of the
	// only cases where we do?)  Adding a directive to the parent file (which is what adding a model
	// does) causes us to get a notification _directly_ off of the doc's file. Notifications off of
	// the doc's file are handled synchronously, so by the time we get here, we are totally UI-synced.
	//
	// This is good because we are also going to hierarchy-expand our new model to reveal its first
	// step, so we this code is going to have to talk to the outliner no matter what.
	[fileContentsOutline expandItem:newModel];
	rowForItem = [fileContentsOutline rowForItem:newModel];
	[fileContentsOutline selectRowIndexes:[NSIndexSet indexSetWithIndex:rowForItem]
					 byExtendingSelection:NO];

	NSString *actionKey = [LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoModel];
	[undoManager setActionName:NSLocalizedString(actionKey, nil)];

}//end addModel:


//========== addStep:parent:index: =============================================
//
// Purpose:		Adds newStep to the currently-displayed model. If you specify an
//				index, it will be inserted there. Otherwise, the step appears at
//				the end of the list.
//
//==============================================================================
- (void) addStep:(LDrawStep *)newStep parent:(LDrawMPDModel*)selectedModel index:(NSInteger)insertAtIndex
{
	NSUndoManager	*undoManager	= [self undoManager];

	// Synchronize our addition with the model currently active.
	if(selectedModel == nil)
		selectedModel = [[self documentContents] activeModel];
	else
		[[self documentContents] setActiveModel:selectedModel];

	// Insert
	if(insertAtIndex == NSNotFound)
	{
		[self addDirective:newStep toParent:selectedModel];
	}
	else
	{
		[self addDirective:newStep toParent:selectedModel atIndex:insertAtIndex];
	}

	[undoManager setActionName:NSLocalizedString([LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoStep], nil)];
	[self flushDocChangesAndSelect:[NSArray arrayWithObject:newStep]];

}//end addStep:


//========== addPartNamed: =====================================================
//
// Purpose:		Adds a part with the given name to the current step in the
//				currently-displayed model.
//
//==============================================================================
- (void) addPartNamed:(NSString *)partName
{
	[self addPartNamed:partName color:nil];

}//end addPartNamed:


//========== addPartNamed:color: ===============================================
//
// Purpose:		Adds a part in the color given, or in the Colors window's color
//				when none is.
//
//==============================================================================
- (void) addPartNamed:(NSString *)partName color:(LDrawColor *)color
{
	NSUndoManager       *undoManager    = [self undoManager];
	LDrawColor          *selectedColor  = color ?: [[LDrawColorPanelController sharedColorPanel] LDrawColor];
	LDrawPart           *newPart        = nil;

	//We got a part; let's add it!
	if(partName != nil)
	{
		newPart = [LDrawInsertion partNamed:partName
									  color:selectedColor
					   copyingTransformFrom:self->lastSelectedPart];

		[self addStepComponent:newPart parent:nil index:NSNotFound];

		NSString *actionKey = [LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoPart];
		[undoManager setActionName:NSLocalizedString(actionKey, nil)];
		[self flushDocChangesAndSelect:[NSArray arrayWithObject:newPart]];
	}
}//end addPartNamed:color:


//========== addStepComponent: =================================================
//
// Purpose:		Adds newDirective to the bottom of the current step, or after
//				the currently-selected element in the step if there is one.
//
// Parameters:	newDirective: a directive which can be added to a step. These
//						include parts, geometric primitives, and comments.
//				parent - requested target step; if nil, uses the default behavior
//				insertAtIndex - index in parent.
//
// Note:			This routine _no longer_ selects the added step component!  All
//				code that calls addStepComponent must manage selection on its
//				own.  Selection has been pulled out of addStepComponent because
//				many operations involve a large number of step components;
//				editing the selection per directive turns into a huge
//				performance problem.
//
//==============================================================================
- (void) addStepComponent:(LDrawDirective *)newDirective
				   parent:(LDrawContainer*)parent
					index:(NSInteger)insertAtIndex
{
	LDrawContainer	*targetContainer	= parent;
	LDrawMPDModel	*selectedModel		= [self selectedModel];

	// Synchronize our addition with the model currently active.
	if(selectedModel == nil)
		selectedModel = [[self documentContents] activeModel];
	else
		[[self documentContents] setActiveModel:selectedModel];

	// We may have the model itself selected, in which case we will add this new
	// element to the very bottom of the model.
	if(targetContainer == nil)
	{
		targetContainer = [LDrawStructure insertionParentForDirective:newDirective
													selectedContainer:[self selectedContainer]
														  visibleStep:[selectedModel visibleStep]];
	}
	if(insertAtIndex == NSNotFound)
	{
		// At a user's request, all new components are inserted in the last
		// visible step. That's how duplicating drag-and-drops work anyway.
		[self addDirective:newDirective toParent:targetContainer ];
	}
	else
	{
		[self addDirective:newDirective toParent:targetContainer atIndex:insertAtIndex ];
	}

	// This code used to do a synchronous doc update and select the part right here.
	// This has been removed and hoisted out to the calling code - pretty much anyone
	// calling this should call flushDocChangesAndSelect.

	// Allow us to immediately use the keyboard to move the new part.
	[[self foremostWindow] makeFirstResponder:mostRecentLDrawView];

}//end addStepComponent:


//========== nextModelIndex =====================================================
//
// Purpose:		Returns index of the next model that follows another one, which
//				encloses the current selection, or NSNotFound if there is no
//				selection.
//
//==============================================================================
- (NSInteger) nextModelIndex
{
	return [LDrawPaste insertIndexAfterModel:self.selectedModel inFile:self.documentContents];

}//end nextModelIndex


@end

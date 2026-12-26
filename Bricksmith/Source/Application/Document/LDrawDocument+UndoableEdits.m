//==============================================================================
//
// File:		LDrawDocument+UndoableEdits.m
//
// Purpose:		The changes to the file that can be undone: adding, deleting,
//				replacing, moving, rotating, hiding, coloring and grouping.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+UndoableEdits.h"

#import <LDrawCore/LDrawColor.h>
#import <LDrawCore/LDrawContainer.h>
#import <LDrawCore/LDrawDirective.h>
#import <LDrawCore/LDrawDrawableElement.h>
#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawGroupedObject.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawEditing/LDrawDirectiveMove.h>
#import <LDrawEditing/LDrawMLCadGroup.h>
#import <LDrawEditing/LDrawOriginPartUpdate.h>
#import <LDrawEditing/LDrawSelection.h>

#import "LDrawApplication.h"
#import "LDrawDocument+Selection.h"
#import "LDrawDocumentInternal.h"
#import "LDrawFileOutlineView.h"


@implementation LDrawDocument (UndoableEdits)

//these are *low-level* calls which provide support for the Undo architecture.
// all of these are wrapped by high-level calls, which are all application-level
// code should ever need to use.


//========== addDirective:toParent: ============================================
//
// Purpose:		Undo-aware call to add a directive to the specified parent.
//
//==============================================================================
- (void) addDirective:(LDrawDirective *)newDirective
			 toParent:(LDrawContainer * )parent
{
	NSInteger index = [[parent subdirectives] count];

	[self addDirective:newDirective
			  toParent:parent
			   atIndex:index];

}//end addDirective:toParent:


//========== addDirective:toParent:atIndex: ====================================
//
// Purpose:		Undo-aware call to add a directive to the specified parent.
//
//==============================================================================
- (void) addDirective:(LDrawDirective *)newDirective
			 toParent:(LDrawContainer * )parent
			  atIndex:(NSInteger)index
{
	NSUndoManager	*undoManager	= [self undoManager];

	{
		[[undoManager prepareWithInvocationTarget:self]
			deleteDirective:newDirective ];

		[parent insertDirective:newDirective atIndex:index];
	}
	[self lockContextAndExecute:^
	{
		[LDrawApplication makeCurrentSharedContext];
	}];

}//end addDirective:toParent:atIndex:


//========== deleteDirective: ==================================================
//
// Purpose:		Removes the specified doomedDirective from its enclosing
//				container.
//
// Notes:		If the doomed directive is selected, chaos breaks out.  (The
//				act of removing the directive triggers a rebuilding of the
//				outliner.  The outliner rebuild triggers a push of the cached
//				selection back to the outliner.  The cached selection will have
//				doomedDirective and the outliner won't, causing the push of the
//				selection to fail with an ObjC exception.
///
//==============================================================================
- (void) deleteDirective:(LDrawDirective *)doomedDirective
{
	NSUndoManager   *undoManager    = [self undoManager];
	LDrawContainer  *parent         = [doomedDirective enclosingDirective];
	NSInteger       index           = [[parent subdirectives] indexOfObject:doomedDirective];

	{
		[[undoManager prepareWithInvocationTarget:self]
				addDirective:doomedDirective
					toParent:parent
					 atIndex:index ];

		[parent removeDirective:doomedDirective];
	}

	// After a directive is deleted, we need to resynchronize our step field - maybe the current step changed.
	// There may be other places where we need this too.
	[self->stepField setIntegerValue:[[[self documentContents] activeModel] maximumStepIndexForStepDisplay] + 1];

}//end deleteDirective:


//========== replaceDirective:withDirective: ===================================
//
// Purpose:		Undo-aware call to put newDirective where oldDirective is. If
//				the old one was selected, the new one takes its place in the
//				selection.
//
// Returns:		NO when oldDirective is not in this document.
//
//==============================================================================
- (BOOL) replaceDirective:(LDrawDirective *)oldDirective
			withDirective:(LDrawDirective *)newDirective
{
	// Already replaced or deleted.
	if([oldDirective enclosingFile] != [self documentContents])
		return NO;

	LDrawContainer  *parent     = [oldDirective enclosingDirective];
	NSInteger       index       = [parent indexOfDirective:oldDirective];
	NSMutableArray  *selection  = [[self selectedObjects] mutableCopy];
	NSUInteger      slot        = [selection indexOfObjectIdenticalTo:oldDirective];

	[[[self undoManager] prepareWithInvocationTarget:self]
		replaceDirective:newDirective withDirective:oldDirective];

	// The outline must not keep a removed row selected.
	if(slot != NSNotFound)
		[fileContentsOutline deselectAll:nil];

	[parent removeDirective:oldDirective];
	[parent insertDirective:newDirective atIndex:index];

	// Select here, not in the caller, so undo and redo reselect it. The flush
	// reloads the outline before selecting.
	if(slot != NSNotFound)
	{
		[selection replaceObjectAtIndex:slot withObject:newDirective];
		[self flushDocChangesAndSelect:selection];
	}

	return YES;

}//end replaceDirective:withDirective:


//========== moveDirective:inDirection: ========================================
//
// Purpose:		Undo-aware call to move the object in the direction indicated.
//				The vector here should indicate the exact amount to move. It
//				should be adjusted to the grid mode already).
//
//==============================================================================
- (void) moveDirective:(LDrawDrawableElement *)object
		   inDirection:(Vector3)moveVector
{
	NSUndoManager	*undoManager	= [self undoManager];
	Vector3			 opposite		= V3Negate(moveVector);

	{
			[[undoManager prepareWithInvocationTarget:self]
				moveDirective: object
				  inDirection: opposite ];
		[undoManager setActionName:NSLocalizedString([LDrawSelection moveUndoActionKey], nil)];

		//Do the move.
		[object moveBy:moveVector];
	}

	//our part changed; notify!
	[object noteNeedsDisplay];

}//end moveDirective:inDirection:


//========== applyMoves:actionName: ============================================
//
// Purpose:		Undo-aware call to apply several moves as one action. It
//				registers the reverse moves through itself, so undo and redo
//				keep the action's name.
//
//==============================================================================
- (void) applyMoves:(NSArray<LDrawDirectiveMove *> *)moves
		 actionName:(NSString *)actionName
{
	NSUndoManager	*undoManager	= [self undoManager];
	NSMutableArray	*reverseMoves	= [NSMutableArray arrayWithCapacity:[moves count]];

	for(LDrawDirectiveMove *move in moves)
	{
		[move.directive moveBy:move.displacement];
		[move.directive noteNeedsDisplay];

		LDrawDirectiveMove *reverse = [[LDrawDirectiveMove alloc] initWithDirective:move.directive
																	   displacement:V3Negate(move.displacement)];
		[reverseMoves addObject:reverse];
	}

	[[undoManager prepareWithInvocationTarget:self] applyMoves:reverseMoves actionName:actionName];
	[undoManager setActionName:actionName];
	[[self documentContents] noteNeedsDisplay];

}//end applyMoves:actionName:


//========== applyPartUpdates:actionName: ======================================
//
// Purpose:		Undo-aware call to give several parts new matrices as one
//				action. It registers the old matrices through itself, so undo
//				and redo keep the action's name.
//
//==============================================================================
- (void) applyPartUpdates:(NSArray<LDrawOriginPartUpdate *> *)updates
			   actionName:(NSString *)actionName
{
	NSUndoManager	*undoManager	= [self undoManager];
	NSMutableArray	*reverseUpdates	= [NSMutableArray arrayWithCapacity:[updates count]];

	for(LDrawOriginPartUpdate *update in updates)
	{
		LDrawOriginPartUpdate	*reverse	= [LDrawOriginPartUpdate new];
		Matrix4					matrix		= update.matrix;

		reverse.part	= update.part;
		reverse.matrix	= [update.part transformationMatrix];
		// Undo runs the list backward, so a part listed twice ends where it started.
		[reverseUpdates insertObject:reverse atIndex:0];

		[update.part setTransformationMatrix:&matrix];
		[update.part noteNeedsDisplay];
	}

	[[undoManager prepareWithInvocationTarget:self] applyPartUpdates:reverseUpdates actionName:actionName];
	[undoManager setActionName:actionName];
	[[self documentContents] noteNeedsDisplay];

}//end applyPartUpdates:actionName:


//========== preserveDirectiveState: ===========================================
//
// Purpose:		Records the entire state of the object with the undo manager.
//
// Note:		Undo operations are stored on a *stack*, so the order of undo
//				registration in the code is the opposite from the order in
//				which the undo operations are executed.
//
//==============================================================================
- (void) preserveDirectiveState:(LDrawDirective *)directive
{
	NSUndoManager	*undoManager	= [self undoManager];

	{
		// ** Read code bottom-to-top ** //

		[[undoManager prepareWithInvocationTarget:directive] noteNeedsDisplay];
		[directive registerUndoActions:undoManager];

		[[undoManager prepareWithInvocationTarget:self]
								preserveDirectiveState:directive ];
	}

}//end preserveDirectiveState:


//========== replaceParts:withPartNamed:color: =================================
//
// Purpose:		Undo-aware swap of the parts for another part, as one edit. Each
//				part keeps where it is and how it is turned, and its color
//				unless a color is given.
//
//==============================================================================
- (void) replaceParts:(NSArray<LDrawPart *> *)parts withPartNamed:(NSString *)partName color:(LDrawColor *)color
{
	NSUndoManager *undoManager = [self undoManager];

	[undoManager beginUndoGrouping];

	for(LDrawPart *part in parts)
	{
		[self preserveDirectiveState:part];
		[part setDisplayName:partName];
		if(color != nil)
			[self setObject:part toColor:color];

		[part noteNeedsDisplay];
		[part sendMessageToObservers:LDrawObserverObservedChanged];
	}

	[undoManager setActionName:NSLocalizedString(@"Replace Part", nil)];
	[undoManager endUndoGrouping];

}//end replaceParts:withPartNamed:color:


//========== rotatePart:onAxis:byDegrees: ======================================
//
// Purpose:		Undo-aware call to rotate the object in the direction indicated.
//
// Notes:		This gets a little tricky because there is more than one way
//				to represent a single rotation when using three rotation angles.
//				Since we don't really know which one was intended, we can't just
//				blithely manipulate the rotation components.
//
//				Instead, we must generate a new transformation matrix that
//				rotates by degreesToRotate in the desired direction. Then we
//				multiply that matrix by the part's current transformation. This
//				way, we can rest assured that we rotated the part exactly the
//				direction the user intended, no matter what goofy representation
//				the components came up with.
//
//				Caveat: We have to zero out the translation components of the
//				part's transformation before we append our new rotation. Thus
//				the part will be rotated in place.
//
//==============================================================================
- (void) rotatePart:(LDrawPart *)part
		  byDegrees:(Tuple3)rotationDegrees
		aroundPoint:(Point3)rotationCenter
{

	NSUndoManager	*undoManager		= [self undoManager];
	Tuple3			 oppositeRotation	= V3AntiEuler(rotationDegrees);

	[[undoManager prepareWithInvocationTarget:self]
			rotatePart: part
			 byDegrees: oppositeRotation
		   aroundPoint: rotationCenter  ]; //undo: rotate backwards
	[undoManager setActionName:NSLocalizedString([LDrawSelection rotateUndoActionKey], nil)];


	{
		[part rotateByDegrees:rotationDegrees centerPoint:rotationCenter];
	}

	[part noteNeedsDisplay];

} //rotatePart:onAxis:byDegrees:


//========== setElement:toHidden: ==============================================
//
// Purpose:		Undo-aware call to change the visibility attribute of an element.
//
//==============================================================================
- (void) setElement:(LDrawDrawableElement *)element toHidden:(BOOL)hideFlag
{
	NSUndoManager	*undoManager	= [self undoManager];
	NSString		*actionName		= [LDrawSelection hideShowUndoActionKeyForHidden:hideFlag];

	{
			[[undoManager prepareWithInvocationTarget:self]
			setElement:element
			  toHidden:(!hideFlag) ];
		[undoManager setActionName:NSLocalizedString(actionName, nil)];

		[element setHidden:hideFlag];
	}
	[element noteNeedsDisplay];

}//end setElement:toHidden:


//========== setObject:toColor: ================================================
//
// Purpose:		Undo-aware call to change the color of an object.
//
//==============================================================================
- (void) setObject:(LDrawDirective <LDrawColorable>* )object toColor:(LDrawColor *)newColor
{
	NSUndoManager *undoManager = [self undoManager];

	[[undoManager prepareWithInvocationTarget:self]
												setObject:object
												  toColor:[object LDrawColor] ];
	[undoManager setActionName:NSLocalizedString([LDrawSelection colorUndoActionKey], nil)];

	{
		[object setLDrawColor:newColor];
	}
	[object noteNeedsDisplay];

}//end setObject:toColor:


//========== setTransformation:forPart: ========================================
//
// Purpose:		Undo-aware call to set the entire transformation for a part.
//				This is an important step in snapping a part to the grid.
//
//==============================================================================
- (void) setTransformation:(TransformComponents)newComponents
				   forPart:(LDrawPart *)part
{
	NSUndoManager		*undoManager		= [self undoManager];
	TransformComponents	 currentComponents	= [part transformComponents];

	{
		[part setTransformComponents:newComponents];

		//Be ready to restore the old components.
		[[undoManager prepareWithInvocationTarget:self]
				setTransformation:currentComponents
						  forPart:part ];

		[undoManager setActionName:NSLocalizedString([LDrawSelection snapToGridUndoActionKey], nil)];
	}
	[part noteNeedsDisplay];

}//end setTransformation:forPart:


//========== setGroupForDirectives: ============================================
//
// Purpose:		Undo-aware call to set the MLCAD group.
//
//==============================================================================
- (void) setGroupForDirectives:(NSArray *)directivesAndGroups
{
	NSUndoManager *undoManager = [self undoManager];

	if (directivesAndGroups.count == 0) {
		return;
	}

	NSArray *directivesAndOldGroups = [LDrawMLCadGroup invertedGroupChanges:directivesAndGroups];
	[LDrawMLCadGroup applyGroupChanges:directivesAndGroups];

	// Group membership decides whether an !LPUB REMOVE GROUP drops a part from
	// the visualization engine, so a regroup can change what is on screen.
	for (LDrawGroupedObject *pair in directivesAndGroups) {
		[(LDrawDirective *)pair.object noteNeedsDisplay];
	}

	[[undoManager prepareWithInvocationTarget:self] setGroupForDirectives:directivesAndOldGroups];
	[[undoManager prepareWithInvocationTarget:fileContentsOutline] reloadData];
	[undoManager setActionName:NSLocalizedString([LDrawSelection setGroupUndoActionKey], nil)];

}//end setGroupForDirectives:


@end

//==============================================================================
//
// File:		LDrawDocument+Outline.m
//
// Purpose:		The file contents outline: its rows, dragging and dropping in it,
//				and how a row is drawn.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+Outline.h"

#import <LDrawCore/LDrawDirective.h>
#import <LDrawCore/LDrawFile.h>
#import <LDrawEditing/LDrawClipboard.h>
#import <LDrawEditing/LDrawOutline.h>

#import "IconTextCell.h"
#import "LDrawDocument+Pasteboard.h"
#import "LDrawDocument+UndoableEdits.h"
#import "LDrawDocumentInternal.h"
#import "LDrawFileOutlineView.h"
#import "NSUserDefaults+Color.h"
#import "PartsLimitController.h"


@implementation LDrawDocument (Outline)

// MARK: - DATA SOURCE -

//**** NSOutlineViewDataSource ****
//========== outlineView:numberOfChildrenOfItem: ===============================
//
// Purpose:		Returns the number of items which should be displayed under an
//				expanded item.
//
//==============================================================================
- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item
{
	return [LDrawOutline outlineChildCountOfItem:item file:documentContents];

}//end outlineView:numberOfChildrenOfItem:


//**** NSOutlineViewDataSource ****
//========== outlineView:isItemExpandable: =====================================
//
// Purpose:		Returns the number of items which should be displayed under an
//				expanded item.
//
//==============================================================================
- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item
{
	return [LDrawOutline outlineItemIsExpandable:item];

}//end outlineView:isItemExpandable:


//**** NSOutlineViewDataSource ****
//========== outlineView:child:ofItem: =========================================
//
// Purpose:		Returns the child of item at the position index.
//
//==============================================================================
- (id)outlineView:(NSOutlineView *)outlineView
			child:(NSInteger)index
		   ofItem:(id)item
{
	return [LDrawOutline outlineChild:index ofItem:item file:documentContents];

}//end outlineView:child:ofItem:


//**** NSOutlineViewDataSource ****
//========== outlineView:objectValueForTableColumn:byItem: =====================
//
// Purpose:		Returns the representation of item given for the given table
//				column.
//
//==============================================================================
- (id)			outlineView:(NSOutlineView *)outlineView
  objectValueForTableColumn:(NSTableColumn *)tableColumn
					 byItem:(id)item
{
	id representation = [LDrawOutline outlineDescriptionForItem:item];

	if([item isKindOfClass:[LDrawDirective class]]) {
		//Apply formatting to our little string.
		representation = [self formatDirective:item
					  withStringRepresentation:representation];
	}

	return representation;

}//end outlineView:objectValueForTableColumn:byItem:


// MARK: - DRAG AND DROP -

//**** NSOutlineViewDataSource ****
//========== outlineView:writeItems:toPasteboard: ==============================
//
// Purpose:		Initiates a drag. We drag directives by copying them at the
//				outset. Upon the successful completion of the drag, we "paste"
//				the copied directives wherever they landed, then delete the
//				original objects.
//
//				We also drag a string representation of the objects for the
//				benefit of other applications.
//
//==============================================================================
- (BOOL)outlineView:(NSOutlineView *)outlineView
		 writeItems:(NSArray *)items
	   toPasteboard:(NSPasteboard *)pboard
{
	BOOL			disallow	= [LDrawOutline shouldDisallowDraggingItems:items];
	NSArray         *rowIndexes = nil;

	//Write the objects as data.
	[self writeDirectives:items toPasteboard:pboard];

	//Now write the row indexes out. We'll use them to delete the original
	// objects in the event of a successful drag.
	rowIndexes = [(LDrawFileOutlineView *)outlineView rowIndexesForItems:items];
	[pboard addTypes:[LDrawClipboard outlineDragSourcePasteboardTypes]
			   owner:nil];
	[pboard setPropertyList:rowIndexes forType:LDrawDragSourceRowsPboardType];

	[pboard setPropertyList:[LDrawClipboard outlineDragDisallowPropertyListForDisallow:disallow]
					forType:LDrawDisallowDragToSourcePboardType];

	return YES;

}//end outlineView:writeItems:toPasteboard:


//**** NSOutlineViewDataSource ****
//========== outlineView:validateDrop:proposedItem:proposedChildIndex: =========
//
// Purpose:		Returns the representation of item given for the given table
//				column.
//
//==============================================================================
- (NSDragOperation) outlineView:(NSOutlineView *)outlineView
				   validateDrop:(id <NSDraggingInfo>)info
				   proposedItem:(id)newParent
			 proposedChildIndex:(NSInteger)index
{
	NSPasteboard		*pasteboard		= [info draggingPasteboard];
	NSOutlineView		*sourceView		= [info draggingSource];
	NSArray             *types          = [pasteboard types];
	id                   disallowList   = [pasteboard propertyListForType:LDrawDisallowDragToSourcePboardType];
	BOOL                 disallow       = [LDrawClipboard outlinePasteboardDisallowsDragToSourceFromTypes:types
																					 disallowPropertyList:disallowList];

	//Fix our logic for handling drags to the root of the outline.
	newParent = [LDrawOutline outlineDropParent:newParent file:[self documentContents]];

	NSArray *archivedObjects = nil;
	if(index != NSOutlineViewDropOnItemIndex
	   && [types containsObject:LDrawDirectivePboardType])
	{
		archivedObjects = [pasteboard propertyListForType:LDrawDirectivePboardType];
	}

	BOOL dropOnItem = (index == NSOutlineViewDropOnItemIndex);
	BOOL sameOutline = (sourceView == outlineView);
	LDrawOutlineDropKind kind = [LDrawOutline outlineDropKindForValidateDropWithProposedParent:newParent
																						  file:[self documentContents]
																					dropOnItem:dropOnItem
																			   pasteboardTypes:types
																		  disallowDragToSource:disallow
																				   sameOutline:sameOutline
																	  archivedDirectiveObjects:archivedObjects];
	if(kind == LDrawOutlineDropMove)
	{
		return NSDragOperationMove;
	}
	if(kind == LDrawOutlineDropCopy)
	{
		return NSDragOperationCopy;
	}
	return NSDragOperationNone;

}//end outlineView:validateDrop:proposedItem:proposedChildIndex:


//**** NSOutlineViewDataSource ****
//========== outlineView:acceptDrop:item:childIndex: ===========================
//
// Purpose:		Finishes the current drop, depositing as near as possible to
//				the specified item.
//
// Notes:		Complexities lie within. Note them carefully.
//
//==============================================================================
- (BOOL)outlineView:(NSOutlineView *)outlineView
		 acceptDrop:(id <NSDraggingInfo>)info
			   item:(id)newParent
		 childIndex:(NSInteger)dropIndex
{
	//Identify the root object if needed.
	newParent = [LDrawOutline outlineDropParent:newParent file:[self documentContents]];

	NSPasteboard    *pasteboard             = [info draggingPasteboard];
	NSUndoManager   *undoManager            = [self undoManager];
	NSOutlineView   *sourceView             = [info draggingSource];
	BOOL            sameOutline             = (sourceView == outlineView);
	NSArray         *doomedObjects          = [NSArray array];
	NSArray         *pastedObjects          = nil;
	BOOL            renameDuplicateModels   = (sameOutline == NO);
	NSInteger       counter                 = 0;

	if(sameOutline)
	{
		//We dragged within the same table. That means we expect the original
		// objects dragged to "move" to the new position. Well, we can't
		// actually *move* them, since our drag is implemented as a copy-and-paste.
		// However, we can simply delete the original objects, which will
		// look the same anyway.
		//
		// Note we're doing this *before* moving, so that the indexes are
		// still correct.
		doomedObjects = [(LDrawFileOutlineView *)outlineView itemsAtRowIndexes:outlineView.selectedRowIndexes];
	}

	NSSet *donatingParents = [LDrawOutline donatingParentsFromMovedDirectives:doomedObjects];

	// Do The Move.
	pastedObjects = [self pasteFromPasteboard:pasteboard
						preventNameCollisions:renameDuplicateModels
									   parent:newParent
										index:dropIndex
								nextToSimilar:NO];

	if(sameOutline)
	{
		//Now that we've inserted the new objects, we need to delete the
		// old ones.
		for(counter = 0; counter < [doomedObjects count]; counter++)
			[self deleteDirective:doomedObjects[counter]];

		NSString *undoKey = [LDrawOutline outlineDropUndoActionKeyForSameOutline:sameOutline];
		if(undoKey != nil)
			[undoManager setActionName:NSLocalizedString(undoKey, nil)];
	}

	[LDrawOutline cleanupAfterOutlineDropDonors:donatingParents destination:newParent];

	//And lastly, select the dragged objects.
	[(LDrawFileOutlineView*)outlineView selectObjects:pastedObjects];

	return YES;

}//end outlineView:acceptDrop:item:childIndex:



// MARK: - DELEGATE -

//**** NSOutlineView ****
//========== outlineView:willDisplayCell:forTableColumn:item: ==================
//
// Purpose:		Returns the representation of item given for the given table
//				column.
//
//==============================================================================
- (void) outlineView:(NSOutlineView *)outlineView
	 willDisplayCell:(id)cell
	  forTableColumn:(NSTableColumn *)tableColumn
				item:(id)item
{
	NSString	*imageName = [LDrawOutline outlineIconNameForItem:item];
	NSImage		*theImage  = nil;

	if(imageName != nil)
	{
		theImage = [NSImage imageNamed:imageName];
	}

	[(IconTextCell *)cell setImage:theImage];
	[self->partsLimitController configureBadgeOfCell:cell forItem:item];

}//end outlineView:willDisplayCell:forTableColumn:item:


//**** NSOutlineView ****
//========== outlineView:toolTipForCell:rect:tableColumn:item:mouseLocation: ===
//
// Purpose:		Says how a part breaks the parts limit.
//
//==============================================================================
- (NSString *) outlineView:(NSOutlineView *)outlineView
			toolTipForCell:(NSCell *)cell
					  rect:(NSRectPointer)rect
			   tableColumn:(NSTableColumn *)tableColumn
					  item:(id)item
			 mouseLocation:(NSPoint)mouseLocation
{
	return [self->partsLimitController toolTipForItem:item];

}//end outlineView:toolTipForCell:rect:tableColumn:item:mouseLocation:


// MARK: - SYNTAX COLORING -

//========== formatDirective:withStringRepresentation: =========================
//
// Purpose:		Applies syntax coloring to the specified directive, which will
//				be displayed with the text representation.
//
//==============================================================================
- (NSAttributedString *) formatDirective:(LDrawDirective *)item
				withStringRepresentation:(NSString *)representation
{
	NSUserDefaults			*userDefaults	= [NSUserDefaults standardUserDefaults];
	NSString				*colorKey		= [LDrawOutline outlineSyntaxColorKeyForDirective:item];
	NSColor					*syntaxColor	= nil;
	NSNumber				*obliqueness	= @([LDrawOutline outlineObliquenessForDirective:item]);
	NSAttributedString		*styledString	= nil;
	NSMutableDictionary		*attributes		= [NSMutableDictionary dictionary];
	NSMutableParagraphStyle	*paragraphStyle = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];

	//We want the text to appear nicely truncated in its column.
	// By setting the column to wrap and then setting the paragraph wrapping to
	// truncate, we achieve the desired effect.
	[paragraphStyle setLineBreakMode:NSLineBreakByTruncatingTail];

	//We have the syntax coloring we want.
	syntaxColor = [userDefaults colorForKey:colorKey];

	if (syntaxColor == nil) {
		switch([LDrawOutline outlineSyntaxFallbackColorForKey:colorKey])
		{
			case LDrawOutlineSyntaxFallbackSystemGreen:
				syntaxColor = [NSColor systemGreenColor];
				break;
			case LDrawOutlineSyntaxFallbackSystemBlue:
				syntaxColor = [NSColor systemBlueColor];
				break;
			case LDrawOutlineSyntaxFallbackSystemOrange:
				syntaxColor = [NSColor systemOrangeColor];
				break;
			case LDrawOutlineSyntaxFallbackSystemPurple:
				syntaxColor = [NSColor systemPurpleColor];
				break;
			case LDrawOutlineSyntaxFallbackSystemYellow:
				syntaxColor = [NSColor systemYellowColor];
				break;
			case LDrawOutlineSyntaxFallbackSystemPink:
				syntaxColor = [NSColor systemPinkColor];
				break;
			case LDrawOutlineSyntaxFallbackSystemRed:
				syntaxColor = [NSColor systemRedColor];
				break;
			case LDrawOutlineSyntaxFallbackLabel:
				syntaxColor = [NSColor labelColor];
				break;
		}
	}

	//Assemble the attributes dictionary.
	[attributes setObject:paragraphStyle	forKey:NSParagraphStyleAttributeName];
	[attributes setObject:syntaxColor		forKey:NSForegroundColorAttributeName];
	[attributes setObject:obliqueness		forKey:NSObliquenessAttributeName];

	//Create the attributed string.
	styledString = [[NSAttributedString alloc]
							initWithString:representation
								attributes:attributes ];

	return styledString;

}//end formatDirective:withStringRepresentation:


@end

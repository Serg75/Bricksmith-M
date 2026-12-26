//==============================================================================
//
// File:		LDrawDocument+Pasteboard.m
//
// Purpose:		Copying lines of the file to a pasteboard, and pasting them from
//				one.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+Pasteboard.h"

#import <LDrawCore/LDrawContainer.h>
#import <LDrawCore/LDrawDirective.h>
#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawEditing/LDrawClipboard.h>
#import <LDrawEditing/LDrawPaste.h>

#import "LDrawDocument+Inserting.h"
#import "LDrawDocument+Selection.h"
#import "LDrawDocumentInternal.h"


@implementation LDrawDocument (Pasteboard)

//========== writeDirectives:toPasteboard: =====================================
//
// Purpose:		Writes objects to the given pasteboard, ensuring that each
//				directive is written only once.
//
//				This method places two arrays on the pasteboard for these types:
//				* LDrawDirectivePboardType: array of LDrawDirectives converted
//							to NSData objects.
//				* NSStringPboardType: array of strings representing the objects
//							in the format written to an LDraw file.
//
// Notes:		This method will clear the contents of the pasteboard.
//
//==============================================================================
- (void) writeDirectives:(NSArray *)directives
			toPasteboard:(NSPasteboard *)pasteboard
{
	//Pasteboard types.
	NSArray			*pboardTypes		= [LDrawClipboard
										   copyPasteboardTypesIncludingStringType:NSPasteboardTypeString];
	NSArray			*archivedObjects	= nil;
	NSString		*stringedObjects	= nil;

	[LDrawClipboard copyPayloadFromDirectives:directives
								 archivedData:&archivedObjects
									ldrString:&stringedObjects];

	//Set up our pasteboard.
	[pasteboard declareTypes:pboardTypes owner:nil];

	//Internally, Bricksmith uses archived LDrawDirectives to copy/paste.
	[pasteboard setPropertyList:archivedObjects forType:LDrawDirectivePboardType];

	//For other applications, however, we provide the LDraw file contents for
	// the objects. Note that these strings cannot be pasted back into the
	// program. (Not using CRLF here because any Mac program that knows enough
	// to do DOS line-endings will automatically add them to pasted content.)
	[pasteboard setString:stringedObjects forType:NSPasteboardTypeString];

}//end writeDirectives:toPasteboard:


//========== pasteFromPasteboard: ==============================================
//
// Purpose:		Paste the directives on the given pasteboard into the document.
//				The pasteboard must contain LDrawDirectivePboardType.
//
//				By generalizing the method in this way, we allow pasting off
//				private internal pasteboards too. This method is used by
//				-duplicate: in order to leverage the existing copy/paste code
//				without wantonly destroying the contents of the General
//				Pasteboard.
//
// Returns:		The objects added, or nil if nothing was on the pasteboard.
//
// Parameters:	pasteboard		- where the archived directives live
//				renameModels	- add "copy X" suffixes to pasted models as needed.
//				parent			- add objects to this component (pass nil for default behavior)
//				insertAtIndex	- child index within parent (pass NSNotFound for default behavior)
//				nextToSimilar	- for part duplication: if true, paste duplicated parts next to originals
//
//==============================================================================
- (NSArray *) pasteFromPasteboard:(NSPasteboard *) pasteboard
			preventNameCollisions:(BOOL)renameModels
						   parent:(LDrawContainer*)parent
							index:(NSInteger)insertAtIndex
					nextToSimilar:(BOOL)nextToSimilar
{
	NSArray				*objects			= nil;
	NSMutableArray		*addedObjects		= [NSMutableArray array];
	NSMutableArray		*models				= [NSMutableArray array];
	NSMutableArray		*steps				= [NSMutableArray array];
	NSMutableArray		*directives			= [NSMutableArray array];
	LDrawContainer		*parentStep			= nil;
	NSInteger			 real_index			= NSNotFound;
	NSArray				*selectedObjects	= self.selectedObjects; // initial selection

	//We must make sure we have the proper pasteboard type available.
	if([[pasteboard types] containsObject:LDrawDirectivePboardType])
	{
		//Unarchived everything and dump it into our file.
		objects = [LDrawClipboard unarchivedDirectivesFromDataArray:
				   [pasteboard propertyListForType:LDrawDirectivePboardType]];
		[LDrawPaste partitionPastedObjects:objects
									models:models
									 steps:steps
								directives:directives];

		//Now pop the data into our file.
		if (directives.count > 0) {
			real_index = insertAtIndex;
			for (LDrawDirective *directive in directives) {
				[LDrawPaste resolveStepPasteParent:&parentStep
											 index:&real_index
									  forDirective:directive
											parent:parent
									 insertAtIndex:insertAtIndex
									 nextToSimilar:nextToSimilar
									   inSelection:selectedObjects
								fallbackParentStep:[self selectedStep]];
				[self addStepComponent:directive parent:parentStep index:real_index];
				[addedObjects addObject:directive];
			}
		} else if (steps.count > 0) {
			for (LDrawStep *step in steps) {
				LDrawMPDModel * parentModel = [LDrawPaste pasteModelParentFromParent:parent];
				[self addStep:step parent:parentModel index:insertAtIndex];
				[addedObjects addObject:step];
			}
		} else {
			real_index = [LDrawPaste modelPasteStartIndexForInsertAtIndex:insertAtIndex
															 defaultIndex:[self nextModelIndex]];
			for (LDrawMPDModel *model in models) {
				[self addModel:model atIndex:real_index preventNameCollisions:renameModels];
				real_index = [LDrawPaste nextSequentialModelInsertIndexAfter:real_index];
				[addedObjects addObject:model];
			}
		}

		[self flushDocChangesAndSelect:addedObjects];

	}

	return addedObjects;

}//end pasteFromPasteboard:


@end

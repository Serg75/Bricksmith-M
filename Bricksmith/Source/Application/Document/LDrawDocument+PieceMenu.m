//==============================================================================
//
// File:		LDrawDocument+PieceMenu.m
//
// Purpose:		The Piece menu's actions: hiding and showing parts, going to a
//				part's model, snapping to the grid, mirroring and grouping.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+PieceMenu.h"

#import <LDrawCore/LDrawColor.h>
#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawEditing/LDrawMLCadGroup.h>
#import <LDrawEditing/LDrawSelection.h>
#import <LDrawEditing/LDrawStructure.h>
#import <LDrawFeatures/LDrawGrid.h>

#import "LDrawDocument+Arranging.h"
#import "LDrawDocument+EditMenu.h"
#import "LDrawDocument+LPubPage.h"
#import "LDrawDocument+ModelsMenu.h"
#import "LDrawDocument+Selection.h"
#import "LDrawDocument+StepPartList.h"
#import "LDrawDocument+ToolsMenu.h"
#import "LDrawDocument+UndoableEdits.h"
#import "LDrawDocument+ViewMenu.h"
#import "LDrawDocument+Viewports.h"
#import "LDrawDocumentInternal.h"
#import "PartComparisonController.h"


@implementation LDrawDocument (PieceMenu)

//========== showParts: ========================================================
//
// Purpose:		Un-hides all selected parts.
//
//==============================================================================
- (IBAction) showParts:(id)sender
{
	[self setSelectionToHidden:NO];	//unhide 'em

}//end showParts:


//========== hideParts: ========================================================
//
// Purpose:		Hides all selected parts so that they are not drawn.
//
//==============================================================================
- (IBAction) hideParts:(id)sender
{
	[self setSelectionToHidden:YES]; //hide 'em

}//end hideParts:


//========== showAllParts: =====================================================
//
// Purpose:		Unhides all hidden parts.
//
//==============================================================================
- (IBAction) showAllParts:(id)sender
{
	LDrawModel *activeModel = [[self documentContents] activeModel];
	NSArray    *hidden      = [LDrawSelection hiddenHideableDirectivesIn:[activeModel allEnclosedElements]];

	for(id currentElement in hidden)
	{
		[self setElement:currentElement toHidden:NO]; //undoable hook.
	}
}//end showAllParts:


//========== gotoModel: ========================================================
//
// Purpose:		If a single part is selected and the part is an MPD sub-model,
//				This changes the current edited submodel to the selected parts'
//				model.
//
//				If a single part is selected and it's a peer file on disk, this
//				opens the .ldr file in a new document.
//
//==============================================================================
- (IBAction) gotoModel:(id)sender
{
	NSArray     *selectedObjects    = [self selectedObjects];
	LDrawMPDModel *mpdModel         = [LDrawStructure mpdSubmodelToActivateFromSelection:selectedObjects];
	NSString    *peerPath           = nil;

	if(mpdModel != nil)
	{
		[self setActiveModel:mpdModel];
	}

	if([LDrawStructure peerFileFromSelection:selectedObjects path:&peerPath])
	{
		NSURL *peerURL = [NSURL fileURLWithPath:peerPath isDirectory:FALSE];
		NSDocumentController *documents = [NSDocumentController sharedDocumentController];
		[documents openDocumentWithContentsOfURL:peerURL
										 display:YES
							   completionHandler:^(NSDocument * _Nullable document,
												   BOOL documentWasAlreadyOpen,
												   NSError * _Nullable error) {}];
	}
}//end gotoModel:


//========== compareWithLibrary: ===============================================
//
// Purpose:		Shows the selected part from the overrides folder next to the
//				library's, or says the two are the same. A part that names a
//				model of this file draws that model, so it is not compared.
//
//==============================================================================
- (IBAction) compareWithLibrary:(id)sender
{
	LDrawPart	*part		= [self selectedPart];
	NSAlert		*alert		= nil;
	NSString	*message	= NSLocalizedString(@"%@ is the same in the overrides folder and the library.", nil);
	NSString	*reason		= NSLocalizedString(@"Neither the part nor any part it uses is in the overrides "
												@"folder.", nil);

	if(part == nil || [part referencedMPDSubmodel] != nil)
		return;

	if([[PartComparisonController sharedController] showPartNamed:[part referenceName] color:[part LDrawColor]])
		return;

	alert = [[NSAlert alloc] init];
	[alert setMessageText:[NSString stringWithFormat:message, [part displayName]]];
	[alert setInformativeText:reason];
	[alert beginSheetModalForWindow:[self windowForSheet] completionHandler:nil];

}//end compareWithLibrary:


//========== snapSelectionToGrid: ==============================================
//
// Purpose:		Aligns all selected parts to the current grid setting.
//
//==============================================================================
- (void) snapSelectionToGrid:(id)sender
{
	float gridSpacing     = [LDrawGrid spacingForMode:[self gridSpacingMode]
									 fromUserDefaults:[NSUserDefaults standardUserDefaults]];
	float degreesToRotate = [LDrawGrid rotationDegreesForMode:[self gridSpacingMode]
														 kind:LDrawGridRotationSnap];

	for(LDrawPartTransformUpdate *update in [LDrawSelection snappedTransformUpdatesForSelection:[self selectedObjects]
																					gridSpacing:gridSpacing
																				   minimumAngle:degreesToRotate])
	{
		[self setTransformation:update.components forPart:update.part];
	}

	[[self documentContents] noteNeedsDisplay];

}//end snapSelectionToGrid


//========== snapSelectionToGridX: =============================================
//
// Purpose:		Aligns by X all selected parts to the current grid setting.
//
//==============================================================================
- (void) snapSelectionToGridX:(id)sender
{
	[self snapSelectionByAxis:V3Make(1.0, 0.0, 0.0)];
}


//========== snapSelectionToGridY: =============================================
//
// Purpose:		Aligns by Y all selected parts to the current grid setting.
//
//==============================================================================
- (void) snapSelectionToGridY:(id)sender
{
	[self snapSelectionByAxis:V3Make(0.0, 1.0, 0.0)];
}


//========== snapSelectionToGridZ: =============================================
//
// Purpose:		Aligns by Z all selected parts to the current grid setting.
//
//==============================================================================
- (void) snapSelectionToGridZ:(id)sender
{
	[self snapSelectionByAxis:V3Make(0.0, 0.0, 1.0)];
}


//========== snapSelectionByAxis: =============================================
//
// Purpose:		Aligns by axis all selected parts to the current grid setting.
//
//==============================================================================
- (void) snapSelectionByAxis:(Vector3)axis
{
	float gridSpacing = [LDrawGrid spacingForMode:[self gridSpacingMode]
								 fromUserDefaults:[NSUserDefaults standardUserDefaults]];

	for(LDrawPartTransformUpdate *update in [LDrawSelection snappedTransformUpdatesForSelection:[self selectedObjects]
																					gridSpacing:gridSpacing
																						   axis:axis])
	{
		[self setTransformation:update.components forPart:update.part];
	}

	[[self documentContents] noteNeedsDisplay];
}//end snapSelectionByAxis


//========== mirroredSelectionByX: =============================================
//
// Purpose:		Move all selected parts simmetrically by X.
//
//==============================================================================
- (void) mirroredSelectionByX:(id)sender
{
	[self mirroredSelectionByAxis:V3Make(-1.0, 1.0, 1.0)];
}


//========== mirroredSelectionByAxis: ==========================================
//
// Purpose:		Move all selected parts simmetrically by axis.
//
//==============================================================================
- (void) mirroredSelectionByAxis:(Vector3)axis
{
	for(LDrawPartTransformUpdate *update in [LDrawSelection mirroredTransformUpdatesForSelection:[self selectedObjects]
																							axis:axis])
	{
		[self setTransformation:update.components forPart:update.part];
	}

	[[self documentContents] noteNeedsDisplay];

}//end mirroredSelectionByAxis:


//========== setGroup: =========================================================
//
// Purpose:		Set/edit MLCAD group
//
//==============================================================================
- (IBAction) setGroup:(id)sender
{
	NSArray						*selectedObjects		= [self selectedObjects];
	NSSet<NSString *>			*groups					= [LDrawMLCadGroup groupNamesInSelection:selectedObjects];

	if (groups == nil) {
		return;
	}

	NSAlert *alert = [NSAlert new];
	[alert addButtonWithTitle:NSLocalizedString([LDrawMLCadGroup mlcadGroupDialogSetButtonKey], nil)];
	[alert addButtonWithTitle:NSLocalizedString([LDrawMLCadGroup mlcadGroupDialogCancelButtonKey], nil)];
	alert.messageText = NSLocalizedString([LDrawMLCadGroup mlcadGroupDialogMessageKey], nil);
	alert.informativeText = NSLocalizedString([LDrawMLCadGroup mlcadGroupDialogInformativeKey], nil);
	if (groups.count <= 1) {
		NSTextField *txt = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 240, 24)];
		txt.stringValue = groups.anyObject;
		alert.accessoryView = txt;
	} else {
		NSComboBox *cmb = [[NSComboBox alloc] initWithFrame:NSMakeRect(0, 0, 240, 24)];
		[cmb addItemsWithObjectValues:[LDrawMLCadGroup nonEmptyGroupNamesFromSet:groups]];
		alert.accessoryView = cmb;
	}
	NSModalResponse responce = [alert runModal];
	if (responce == NSAlertFirstButtonReturn) {
		NSString *group = [LDrawMLCadGroup normalizedGroupName:[((id)alert.accessoryView) stringValue]];
		[self setGroupForDirectives:[LDrawMLCadGroup groupChangesInSelection:selectedObjects
																 toGroupName:group]];
	}

}//end setGroup:


@end

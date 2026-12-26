//==============================================================================
//
// File:		InspectionMPDModel.m
//
// Purpose:		Inspector Controller for an LDrawMPDModel.
//
//				This inspector panel is loaded by the main Inspector class.
//
//  Created by Allen Smith on 3/13/05.
//  Copyright 2005. All rights reserved.
//==============================================================================
#import "InspectionMPDModel.h"

#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawUtilities.h>
#import <LDrawEditing/LDrawStructure.h>

@implementation InspectionMPDModel

//========== init ==============================================================
//
// Purpose:		Load the interface for this inspector.
//
//==============================================================================
- (instancetype) init
{
	self = [super init];

	NSArray *nibObjects = nil;
	if ([[NSBundle mainBundle] loadNibNamed:@"InspectorMPDModel" owner:self topLevelObjects:&nibObjects]) {
		topLevelObjects = nibObjects;
	} else {
		NSLog(@"Couldn't load InspectorMPDModel.nib");
	}

	return self;

}//end init


#pragma mark -
#pragma mark ACTIONS
#pragma mark -

//========== finishedEditing: ==================================================
//
// Purpose:		Called in response to the conclusion of editing in the palette.
//
//==============================================================================
- (void) commitChanges:(id)sender
{
	LDrawMPDModel	*representedObject	= [self object];
	LDrawFile		*enclosingFile		= [representedObject enclosingFile];

	NSString				*oldName		= [representedObject modelName];
	NSString				*newName		= [modelNameField	stringValue];
	NSString				*newDescription	= [descriptionField	stringValue];
	NSString				*newAuthor		= [authorField		stringValue];

	// For the sake of simplicity, we group these similar fields of the MPD and
	// regular model together.
	[representedObject setFileName:newName];

	[representedObject setModelDescription:newDescription];
	[representedObject setAuthor:newAuthor];

	// When renaming the model, also update all references to this submodel
	// within the entire file (in an undo-friendly way).
	if([oldName isEqualToString:newName] == NO)
	{
		// The file object is the one responsible for coordinating model
		// renames, because it has to update references in other submodels.
		[enclosingFile renameModel:representedObject toName:newName];
	}

	[super commitChanges:sender];

}//end commitChanges:


//========== revert ============================================================
//
// Purpose:		Restores the palette to reflect the state of the object.
//				This method is called automatically when the object to inspect
//				is set. Subclasses should override this method to populate
//				the data in their inspector palettes.
//
//==============================================================================
- (IBAction) revert:(id)sender
{
	LDrawMPDModel *representedObject = [self object];

	[modelNameField			setStringValue:[representedObject modelName]		];
	[descriptionField		setStringValue:[representedObject modelDescription]	];
	[authorField			setStringValue:[representedObject author]			];

	[numberElementsField setIntegerValue:[representedObject numberElements]];
	[numberStepsField setIntegerValue:[[representedObject steps] count]];

	[super revert:sender];

}//end revert:


#pragma mark -

//========== modelNameFieldChanged: ============================================
//
// Purpose:		The user has changed the model name.
//
//				They may have tried to do something un-kosher with their
//				modelname too. Beware!
//
//==============================================================================
- (IBAction) modelNameFieldChanged:(id)sender
{
	NSString *newValue			= [sender stringValue];
	NSString *oldValue			= [[self object] modelName];
	NSString *compliantValue	= [LDrawMPDModel ldrawCompliantNameForName:newValue];

	//---------- Adding extension if user deleted it ---------------------------

	NSString *correctedValue = [self fixExtensionForName:newValue oldName:oldValue];
	if ([correctedValue isEqualToString:newValue] == NO) {
		newValue = correctedValue;
		[self->modelNameField setStringValue:newValue];
	}

	//---------- Error Checking ------------------------------------------------

	// They may have entered a name the spec claims is invalid. #@$!@%!
	// But life goes on, we will fix it for them.
	if([newValue isEqualToString:compliantValue] == NO)
	{
		// Use the compliant name, show it in the UI and beep to complain. (I'm
		// too lazy to write a dialog here.)
		newValue = compliantValue;
		[self->modelNameField setStringValue:newValue];
		NSBeep();
	}

	// Duplicate model names are not allowed, because they cause nasty things to
	// happen when automatically renaming references to them.
	BOOL nameExists = ([[[self object] enclosingFile] modelWithName:newValue] != nil);
	if([LDrawStructure shouldRejectDuplicateModelRenameFrom:oldValue
														 to:newValue
										whenModelNameExists:nameExists])
	{
		NSAlert		*alert		= [[NSAlert alloc] init];
		NSString	*message	= nil;

		NSString *messageFormat = NSLocalizedString([LDrawStructure duplicateModelNameMessageFormatKey], nil);
		message = [NSString stringWithFormat:messageFormat, newValue];

		[alert setMessageText:message];
		[alert setInformativeText:NSLocalizedString([LDrawStructure duplicateModelNameInformativeKey], nil)];

		[alert runModal];

		// Revert the change; it's not very nice to throw out the user's
		// changes, but that's what the Finder does! (And it's easy.)
		newValue = oldValue;
		[self->modelNameField setStringValue:newValue];
	}


	//---------- Apply Change --------------------------------------------------

	// If the values really *did* change, then update.
	if([newValue isEqualToString:oldValue] == NO)
	{
		NSString *oldDescription = [[self object] modelDescription];
		if ([oldDescription isEqualToString:[self nameWithoutCopyAndExtension:oldValue]]) {
			[self->descriptionField setStringValue:[newValue stringByDeletingPathExtension]];
		}

		[self finishedEditing:sender];
	}

}//end modelNameFieldChanged:


//========== descriptionFieldChanged: ==========================================
//
// Purpose:		The user has changed the model description.
//
//==============================================================================
- (IBAction) descriptionFieldChanged:(id)sender
{
	NSString *newValue	= [sender stringValue];
	NSString *oldValue	= [[self object] modelDescription];

	//If the values really did change, then update.
	if([newValue isEqualToString:oldValue] == NO)
		[self finishedEditing:sender];

}//end descriptionFieldChanged:


//========== authorFieldChanged: ===============================================
//
// Purpose:		The user has changed the author name.
//
//==============================================================================
- (IBAction) authorFieldChanged:(id)sender
{
	NSString *newValue	= [sender stringValue];
	NSString *oldValue	= [[self object] author];

	//If the values really did change, then update.
	if([newValue isEqualToString:oldValue] == NO)
		[self finishedEditing:sender];

}//end authorFieldChanged:


//========== fixExtensionForName:oldName: ======================================
//
// Purpose:		Returns name with extension if the old name had extension but
//				the new one - not.
//
//==============================================================================
- (NSString *) fixExtensionForName:(NSString *)newName oldName:(NSString *)oldName
{
	NSString *oldExt = [oldName pathExtension];
	if (oldExt.length == 0) {
		return newName;
	}

	NSString *newExt = [newName pathExtension];
	if (newExt.length > 0) {
		return newName;
	}

	return [newName stringByAppendingPathExtension:oldExt];
}

//========== nameWithoutCopyAndExtension: ======================================
//
// Purpose:		Returns name without extension as well without "copy" suffix.
//
//==============================================================================
- (NSString *) nameWithoutCopyAndExtension:(NSString *)fullName
{
	NSString *name = [fullName stringByDeletingPathExtension];
	return [name stringByReplacingOccurrencesOfString:@" copy" withString:@""];
}

//========== changeSameDescriptionFrom:to: =====================================
//
// Purpose:		Changes description if it is similar to the name.
//
//==============================================================================
- (void) changeSameDescriptionFrom:(NSString *)oldName to:(NSString *)newName
{
	NSString *description = [[self object] modelDescription];
	if ([oldName isEqualToString:description]) {
		[self->descriptionField setStringValue:newName];
		[[self object] setModelDescription:newName];
	}
}


#pragma mark -
#pragma mark DESTRUCTOR
#pragma mark -

//========== dealloc ===========================================================
//
// Purpose:		Clean up memory.
//
//==============================================================================
- (void) dealloc
{
	topLevelObjects = nil;

}//end dealloc

@end

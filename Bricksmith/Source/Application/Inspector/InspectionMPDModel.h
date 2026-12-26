//==============================================================================
//
// File:		InspectionMPDModel.h
//
// Purpose:		Inspector Controller for an LDrawMPDModel.
//
//  Created by Allen Smith on 3/13/05.
//  Copyright 2005. All rights reserved.
//==============================================================================
#import <Cocoa/Cocoa.h>

#import "ObjectInspectionController.h"

NS_ASSUME_NONNULL_BEGIN

@interface InspectionMPDModel : ObjectInspectionController
{
	__weak IBOutlet	NSTextField		*modelNameField;
	__weak IBOutlet	NSTextField		*descriptionField;
	__weak IBOutlet	NSTextField		*authorField;

	__weak IBOutlet	NSTextField		*numberStepsField;
	__weak IBOutlet	NSTextField		*numberElementsField;

	NSArray							*topLevelObjects;	// holds NIB objects
}

//Actions
- (IBAction) modelNameFieldChanged:(nullable id)sender;
- (IBAction) descriptionFieldChanged:(nullable id)sender;
- (IBAction) authorFieldChanged:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END

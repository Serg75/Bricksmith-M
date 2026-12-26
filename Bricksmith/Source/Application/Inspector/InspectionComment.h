//==============================================================================
//
// File:		InspectionComment.h
//
// Purpose:		Inspector Controller for an LDrawComment.
//
//  Created by Allen Smith on 3/13/05.
//  Copyright 2005. All rights reserved.
//==============================================================================
#import <Cocoa/Cocoa.h>

#import "ObjectInspectionController.h"

NS_ASSUME_NONNULL_BEGIN

@interface InspectionComment : ObjectInspectionController {

	__weak IBOutlet	NSTextField		*commandField;

	NSArray							*topLevelObjects;	// holds NIB objects
}

//Actions
- (IBAction) commandFieldChanged:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END

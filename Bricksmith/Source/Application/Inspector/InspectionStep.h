//==============================================================================
//
// File:		InspectionStep.h
//
// Purpose:		Inspector controller for LDrawSteps.
//
// Modified:	9/7/08 Allen Smith. Creation date.
//
//==============================================================================
#import <Cocoa/Cocoa.h>

#import "ObjectInspectionController.h"
#import <LDrawEditing/LDrawInspection.h>

NS_ASSUME_NONNULL_BEGIN


////////////////////////////////////////////////////////////////////////////////
//
// class InspectionStep
//
////////////////////////////////////////////////////////////////////////////////
@interface InspectionStep : ObjectInspectionController
{
	__weak IBOutlet NSMatrix		*rotationTypeRadioButtons;

	__weak IBOutlet NSPopUpButton	*relativeRotationPopUpMenu;
	__weak IBOutlet NSPopUpButton	*absoluteRotationPopUpMenu;

	__weak IBOutlet NSTextField		*rotationXField;
	__weak IBOutlet NSTextField		*rotationYField;
	__weak IBOutlet NSTextField		*rotationZField;
	__weak IBOutlet NSButton		*useCurrentAngleButton;

	NSArray							*topLevelObjects;		// holds NIB objects
}

// Constraints
- (void) updateConstraints;

// Actions
- (IBAction) rotationTypeRadioButtonsClicked:(nullable id)sender;
- (IBAction) relativeRotationPopUpMenuChanged:(nullable id)sender;
- (IBAction) absoluteRotationPopUpMenuChanged:(nullable id)sender;
- (IBAction) useCurrentViewingAngleClicked:(nullable id)sender;
- (IBAction) doHelp:(nullable id)sender;

// Utilities
- (void) setAngleUIAccordingToPopUp;

@end

NS_ASSUME_NONNULL_END

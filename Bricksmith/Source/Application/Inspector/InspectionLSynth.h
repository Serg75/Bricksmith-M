//==============================================================================
//
// File:		InspectionLSynth.h
//
// Purpose:		Inspector Controller for an LDraw LSynth Block
//
//  Created by Robin Macharg, sometime in deepest, darkest 2012
//
//==============================================================================
#import <Cocoa/Cocoa.h>

#import "ObjectInspectionController.h"
#import <LDrawFeatures/LSynthConfiguration.h>
#import "LDrawColorWell.h"

NS_ASSUME_NONNULL_BEGIN

@interface InspectionLSynth : ObjectInspectionController <NSTableViewDelegate, NSTableViewDataSource>
{
	__weak IBOutlet NSTextField    *lsynthPartLabel;
	__weak IBOutlet NSTextField    *synthesizedPartCount;
	__weak IBOutlet NSMatrix       *lsynthClassChooserMatrix;
	__weak IBOutlet NSTextField    *SynthTypeLabel;
	__weak IBOutlet NSPopUpButton  *typePopup;
	__weak IBOutlet NSPopUpButton  *constraintDefaultPopup;
	__weak IBOutlet NSPopUpButton  *defaultConstraints;
	__weak IBOutlet LDrawColorWell *colorWell;

	NSArray						   *topLevelObjects;	// holds NIB objects
}

//@property(nonatomic, retain) NSPopUpButton *typePopup;


//Actions
- (IBAction)                partTypeChanged:(nullable id)sender;
- (IBAction)               partClassChanged:(nullable id)sender;
- (IBAction) makeConstraintsDefaultForClass:(nullable id)sender;

- (void) populateTypes:(LDrawLSynthClass)lsynthClass;
- (void) populateDefaultConstraint:(LDrawLSynthClass)class;

- (void) updateSynthTypeLabel:(LDrawLSynthClass)tag;

@end

NS_ASSUME_NONNULL_END

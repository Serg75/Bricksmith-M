//==============================================================================
//
// File:		DonationDialogController.h
//
// Purpose:		Shamelessly ask for money.
//
// Modified:	07/23/2009 Allen Smith. Creation Date.
//
//==============================================================================
#import <Cocoa/Cocoa.h>

@class BackgroundColorView;

NS_ASSUME_NONNULL_BEGIN


////////////////////////////////////////////////////////////////////////////////
//
// class DonationDialogController
//
////////////////////////////////////////////////////////////////////////////////
@interface DonationDialogController : NSWindowController
{
	__weak IBOutlet BackgroundColorView	*mainBackground;
	__weak IBOutlet BackgroundColorView	*bottomBar;
	__weak IBOutlet NSButton			*suppressionCheckbox;
}

// Show dialog
- (void) runModal;
- (BOOL) shouldShowDialog;

// Actions
- (IBAction) laterButtonClicked:(nullable id)sender;
- (IBAction) donateButtonClicked:(nullable id)sender;
- (IBAction) suppressionCheckboxClicked:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END

//==============================================================================
//
// File:		LDrawApplication.h
//
// Purpose:		This is the "application controller." Here we find application-
//				wide instance variables and actions, as well as application
//				delegate code for startup and shutdown.
//
//  Created by Allen Smith on 2/14/05.
//  Copyright 2005. All rights reserved.
//==============================================================================
/* LDrawApplication */

#import <Cocoa/Cocoa.h>

@class Inspector;
@class LDrawPartLibrary;
@class PartLibraryController;
@class LSynthConfiguration;

NS_ASSUME_NONNULL_BEGIN


////////////////////////////////////////////////////////////////////////////////
//
// class LDrawApplication
//
////////////////////////////////////////////////////////////////////////////////
@interface LDrawApplication : NSObject<NSMenuItemValidation>
{
	PartLibraryController	*partLibraryController;	// centralized location for part information.
	LSynthConfiguration     *lsynthConfiguration;   // centralized location for LSynth configuration
	Inspector				*inspector;				// system for graphically inspecting classes.
	UInt16			        connexionClientID;		// The identifier of client to a 3Dconnexion controller, if there is
													// one.
}

//Actions
- (IBAction) doPreferences:(nullable id)sender;
- (IBAction) doDonate:(nullable id)sender;
- (IBAction) doHelp:(nullable id)sender;
- (IBAction) doKeyboardShortcutHelp:(nullable id)sender;
- (IBAction) doGettingNewPartsHelp:(nullable id)sender;
- (IBAction) showColors:(nullable id)sender;
- (IBAction) showInspector:(nullable id)sender;
- (IBAction) doPartBrowser:(nullable id)sender;
- (IBAction) showMouseTools:(nullable id)sender;
- (IBAction) hideMouseTools:(nullable id)sender;

//Accessors
+ (LDrawApplication *) shared;
+ (Inspector *) sharedInspector;
+ (PartLibraryController *) sharedPartLibraryController;
- (Inspector *) inspector;
- (PartLibraryController *) partLibraryController;
- (LSynthConfiguration *) lsynthConfiguration;

//Utilities
- (void) findLDrawPath;
- (void) openHelpAnchor:(NSString *)helpAnchor;
- (NSString *) userName;
- (void) populateLSynthModelMenus;

void connexionMessageHandler(io_connect_t connection, natural_t messageType, void * _Nullable messageArgument);

@end


@interface LDrawApplication (SharedGPUContext)
/// Activate the application-wide shared OpenGL context, or no-op on Metal.
+ (void)makeCurrentSharedContext;
/// Create the shared OpenGL context at launch, or no-op on Metal.
- (void)makeSharedContext;
@end

NS_ASSUME_NONNULL_END

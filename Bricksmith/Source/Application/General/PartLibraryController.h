//==============================================================================
//
// File:		PartLibraryController.h
//
// Purpose:		UI layerings on top of LDrawPartLibrary.
//
// Modified:	01/28/2009 Allen Smith. Creation Date.
//
//==============================================================================
#import <Cocoa/Cocoa.h>

#ifdef METAL
#import <LDrawRenderMetal/LDrawPartLibraryMTL.h>
#else
#import <LDrawRenderOpenGL/LDrawPartLibraryGL.h>
#endif

NS_ASSUME_NONNULL_BEGIN


////////////////////////////////////////////////////////////////////////////////
//
// class PartLibraryController
//
////////////////////////////////////////////////////////////////////////////////
@interface PartLibraryController : NSObject <LDrawPartLibraryDelegate>

// Actions
- (void) loadPartCatalog:(nullable void (^)(BOOL success))completionHandler;
- (void) reloadPartCatalog:(nullable void (^)(BOOL success))completionHandler;
- (BOOL) validateLDrawFolderWithMessage:(nullable NSString *) folderPath;

// Overrides
- (void) reportOutdatedPartOverrides;
- (IBAction) showPartOverridesFolder:(nullable id)sender;
- (void) changePartOverridesFolderPath:(nullable NSString *)folderPath;
- (IBAction) toggleUsesPartOverrides:(nullable id)sender;

// Resolution
- (IBAction) chooseResolution:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END

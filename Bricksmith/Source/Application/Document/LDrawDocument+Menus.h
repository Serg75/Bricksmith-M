//==============================================================================
//
// File:		LDrawDocument+Menus.h
//
// Purpose:		Enabling menu and toolbar items, and building the menus that list
//				the file's models and a part's related parts.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (Menus) <NSToolbarItemValidation, NSMenuDelegate>

- (void) addModelsToMenus;
- (void) clearModelMenus;
- (void) buildRelatedPartsMenus;

@end

NS_ASSUME_NONNULL_END

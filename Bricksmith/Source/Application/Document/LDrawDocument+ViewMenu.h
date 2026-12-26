//==============================================================================
//
// File:		LDrawDocument+ViewMenu.h
//
// Purpose:		The View menu's actions: zooming, viewing angles, stepping
//				through the steps, and the rotation center.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (ViewMenu)

- (IBAction) zoomActual:(nullable id)sender;
- (IBAction) zoomIn:(nullable id)sender;
- (IBAction) zoomOut:(nullable id)sender;
- (IBAction) zoomToFit:(nullable id)sender;
- (IBAction) toggleStepDisplay:(nullable id)sender;
- (IBAction) advanceOneStep:(nullable id)sender;
- (IBAction) backOneStep:(nullable id)sender;
- (IBAction) useSelectionForRotationCenter:(nullable id)sender;
- (IBAction) clearRotationCenter:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END

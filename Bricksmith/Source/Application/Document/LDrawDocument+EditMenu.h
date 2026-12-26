//==============================================================================
//
// File:		LDrawDocument+EditMenu.h
//
// Purpose:		The Edit menu's actions: the clipboard, selecting, duplicating,
//				splitting steps and models, callouts, and rotating.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (EditMenu)

- (IBAction) copy:(nullable id)sender;
- (IBAction) paste:(nullable id)sender;
- (IBAction) delete:(nullable id)sender;
- (IBAction) selectPartsWithLimitProblems:(nullable id)sender;
- (IBAction) duplicate:(nullable id)sender;
- (IBAction) splitStep:(nullable id)sender;
- (IBAction) splitModel:(nullable id)sender;
- (IBAction) convertSelectionToCallout:(nullable id)sender;
- (IBAction) convertCalloutToParts:(nullable id)sender;
- (IBAction) orderFrontRotationPanel:(nullable id)sender;
- (IBAction) quickRotateClicked:(nullable id)sender;
- (IBAction) quickRotateFineClicked:(nullable id)sender;
- (IBAction) quickRotateAroundOriginClicked:(nullable id)sender;
- (IBAction) quickRotateFineAroundOriginClicked:(nullable id)sender;
- (IBAction) randomizeLDrawColors:(nullable id)sender;
- (IBAction) find:(nullable id)sender;
- (IBAction) changeOrigin:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END

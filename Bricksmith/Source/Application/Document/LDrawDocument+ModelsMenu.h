//==============================================================================
//
// File:		LDrawDocument+ModelsMenu.h
//
// Purpose:		The Models menu's actions: adding models, steps, parts and other
//				lines, and the LSynth submenu.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (ModelsMenu)

- (IBAction) addModelClicked:(nullable id)sender;
- (IBAction) addStepClicked:(nullable id)sender;
- (IBAction) addPartClicked:(nullable id)sender;
- (void) addSubmodelReferenceClicked:(nullable id)sender;
- (IBAction) addLineClicked:(nullable id)sender;
- (IBAction) addTriangleClicked:(nullable id)sender;
- (IBAction) addQuadrilateralClicked:(nullable id)sender;
- (IBAction) addConditionalClicked:(nullable id)sender;
- (IBAction) addCommentClicked:(nullable id)sender;
- (IBAction) addRawCommandClicked:(nullable id)sender;
- (IBAction) addRelatedPartClicked:(nullable id)sender;
- (IBAction) centerModel:(nullable id)sender;
- (void) modelSelected:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END

//==============================================================================
//
// File:		LDrawDocument+Inserting.h
//
// Purpose:		Adding models, steps, parts and other lines to the file, each in
//				the right place.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (Inserting)

- (void) addModel:(LDrawMPDModel *)newModel atIndex:(NSInteger)insertAtIndex preventNameCollisions:(BOOL)renameModels;
- (void) addStep:(LDrawStep *)newStep parent:(nullable LDrawMPDModel*)selectedModel index:(NSInteger)insertAtIndex;
- (void) addPartNamed:(nullable NSString *)partName;
- (void) addPartNamed:(nullable NSString *)partName color:(nullable LDrawColor *)color;
- (void) addStepComponent:(LDrawDirective *)newDirective
				   parent:(nullable LDrawContainer*)parent
					index:(NSInteger)insertAtIndex;

// Where a new model goes: after the model the selection is in.
- (NSInteger) nextModelIndex;

@end

NS_ASSUME_NONNULL_END

//==============================================================================
//
// File:		LDrawDocument+StepPartList.h
//
// Purpose:		The step parts list overlay on the main viewport: putting it on,
//				the edits it asks for, and following a callout into its submodel.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

#import "StepPartListController.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (StepPartList) <StepPartListControllerDelegate>

// Puts the overlay on the main viewport, or takes it away.
- (void) updateStepPartList;
- (BOOL) wantsStepPartList;

// Moves the overlay when another viewport has become the main one.
- (void) moveStepPartListToMainViewportIfNeeded;

@end

NS_ASSUME_NONNULL_END

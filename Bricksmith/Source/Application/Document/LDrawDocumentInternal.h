//==============================================================================
//
// File:		LDrawDocumentInternal.h
//
// Purpose:		Methods of LDrawDocument.m that the document's category files
//				call.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

#import <LDrawFeatures/LDrawStepPartListPageFitter.h>
#import <LDrawStepEditing/LDrawStepCalloutEdit.h>

#import "LDrawView.h"
#import "StepPartListController.h"

NS_ASSUME_NONNULL_BEGIN

// LDrawView already has the camera calls the page fitter needs.
@interface LDrawView (StepPartListPageView) <LDrawStepPartListPageView>
@end


// The document already has the three changes a callout's edit is made of.
@interface LDrawDocument () <StepPartListControllerDelegate, LDrawStepCalloutEditHost, NSMenuDelegate>

// The zoom of a viewport, in percent.
- (CGFloat) zoomPercentageInViewport:(nullable LDrawView *)viewport;
- (void) setZoomPercentage:(CGFloat)newPercentage inViewport:(nullable LDrawView *)viewport;
- (void) noteZoomPercentageChanged;

// Puts the step parts list overlay on the main viewport, or takes it away.
- (void) updateStepPartList;

@end

NS_ASSUME_NONNULL_END

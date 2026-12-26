//==============================================================================
//
// File:		LDrawDocumentInternal.h
//
// Purpose:		What the document's own files share and other files do not
//				need.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

#import <LDrawFeatures/LDrawStepPartListPageFitter.h>

#import "LDrawView.h"

NS_ASSUME_NONNULL_BEGIN

// LDrawView already has the camera calls the page fitter needs.
@interface LDrawView (StepPartListPageView) <LDrawStepPartListPageView>
@end

NS_ASSUME_NONNULL_END

//==============================================================================
//
// File:		LDrawDocument+Viewports.h
//
// Purpose:		The document's 3D viewports: finding them, connecting a new one,
//				and following the viewport arranger as they come and go.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (Viewports)

// Every 3D view that shows the document, and the largest of them.
- (NSArray<LDrawView *> *) all3DViewports;
- (nullable LDrawView *) main3DViewport;

// Makes the document the view's delegate and gives it the model to draw.
- (void) connectLDrawView:(LDrawView *)view;

// Names the viewports for autosaving, and can restore what was saved.
- (void) updateViewportAutosaveNamesAndRestore:(BOOL)shouldRestore;

// The zoom the toolbar shows, in percent: that of the viewport last used.
- (CGFloat) zoomPercentage;
- (void) setZoomPercentage:(CGFloat)newPercentage;

// The zoom of a viewport, in percent.
- (CGFloat) zoomPercentageInViewport:(nullable LDrawView *)viewport;
- (void) setZoomPercentage:(CGFloat)newPercentage inViewport:(nullable LDrawView *)viewport;
- (void) noteZoomPercentageChanged;

@end

NS_ASSUME_NONNULL_END

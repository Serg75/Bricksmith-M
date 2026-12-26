//==============================================================================
//
// File:		LDrawDocument+LPubPage.h
//
// Purpose:		The document on LPub3D's page: fitting the page in a viewport,
//				holding it in place through a change, and the camera and angle
//				the page asks for.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (LPubPage)

// Whether the viewport shows the document on its page.
- (BOOL) drawsLPubPageInViewport:(nullable LDrawView *)view;

// How many points an inch of the page covers, or 0 where no page is drawn.
- (double) pointsPerPageInchInViewport:(nullable LDrawView *)viewport;
- (double) drawnLPubPageScale;

// Fits the whole page in the viewport. Keeping the magnification is for a
// resize.
- (void) fitLPubPageInViewport:(nullable LDrawView *)viewport keepingMagnification:(BOOL)keepsMagnification;
- (Size2) visibleSizeOfViewport:(LDrawView *)viewport;

// Keeps the page fitted to this viewport as its size changes.
- (void) watchViewportForPageFit:(nullable LDrawView *)viewport;

// Runs a change, then shows the page where it was on screen, at the same
// size. `pageScale` is the points an inch of the page covered before a change
// that has already moved to another step.
- (void) holdLPubPageDuringChange:(void (NS_NOESCAPE ^)(void))change;
- (void) holdLPubPageDuringChange:(void (NS_NOESCAPE ^)(void))change pageScale:(double)pageScale;
- (void) holdLPubPageDuringModelChange:(void (NS_NOESCAPE ^)(void))change;

// Puts the camera as far back as the page asks.
- (void) updateLPubPageCamera;

// Turns the main viewport to the angle the step asks for.
- (void) updateViewingAngleToMatchStep;
- (void) followLPubStepAngle;

@end

NS_ASSUME_NONNULL_END

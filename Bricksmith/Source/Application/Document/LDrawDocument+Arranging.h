//==============================================================================
//
// File:		LDrawDocument+Arranging.h
//
// Purpose:		Arranging a step's assembly on LPub3D's page: starting and ending
//				it, writing what was arranged, and the controls in the scope bar.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

#import <LDrawStepEditing/LDrawStepAssemblyEdit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (Arranging)

// Whether the step can be arranged, and whether it is being arranged in a
// viewport.
- (BOOL) canArrangeAssembly;
- (BOOL) isArrangingInViewport:(nullable LDrawView *)viewport;

// Starting and ending. Done writes for the scope the scope bar chose. Finish
// is for a step, model or mode change, and writes what it can.
- (void) startArrangingAssembly;
- (void) doneArrangingAssembly;
- (void) finishArrangingAssembly;
- (void) cancelArrangingAssembly;
- (void) showStepAfterArrangingWithPageScale:(double)pageScale;

// Turns the arranged step from where it is.
- (void) turnArrangedStep:(LDrawStepQuickTurn)turn;

// The arranging controls in the scope bar.
- (void) layoutArrangeControls;
- (void) updateArrangeFields;
- (void) endArrangeFieldEditing;
- (void) updateArrangeControls;

// The scope bar's arranging controls send these.
- (IBAction) arrangeAssembly:(nullable id)sender;
- (IBAction) arrangeDoneClicked:(nullable id)sender;
- (IBAction) arrangeCancelClicked:(nullable id)sender;
- (IBAction) arrangeScopeChosen:(nullable id)sender;
- (IBAction) arrangeResetChosen:(nullable id)sender;
- (IBAction) arrangeFieldChanged:(nullable id)sender;
- (IBAction) arrangePreviousStepClicked:(nullable id)sender;
- (IBAction) arrangeNamedViewChosen:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END

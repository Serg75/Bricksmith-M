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

NS_ASSUME_NONNULL_BEGIN

// LDrawView already has the camera calls the page fitter needs.
@interface LDrawView (StepPartListPageView) <LDrawStepPartListPageView>
@end


// The document already has the three changes a callout's edit is made of.
@interface LDrawDocument () <LDrawStepCalloutEditHost, NSMenuDelegate>

// The zoom of a viewport, in percent.
- (CGFloat) zoomPercentageInViewport:(nullable LDrawView *)viewport;
- (void) setZoomPercentage:(CGFloat)newPercentage inViewport:(nullable LDrawView *)viewport;
- (void) noteZoomPercentageChanged;

// Selects the step at an index of the active model, and nothing else.
- (void) selectStep:(NSInteger)step;

// Sets the MLCad group of directives, with undo.
- (void) setGroupForDirectives:(NSArray *)directivesAndGroups;

// Where a new model goes: after the model the selection is in.
- (NSInteger) nextModelIndex;

// Pastes the directives on a pasteboard and returns what was added, or nil.
// A nil parent and an index of NSNotFound paste in the default place.
- (nullable NSArray *) pasteFromPasteboard:(NSPasteboard *)pasteboard
					 preventNameCollisions:(BOOL)renameModels
									parent:(nullable LDrawContainer *)parent
									 index:(NSInteger)insertAtIndex
							 nextToSimilar:(BOOL)nextToSimilar;

@end

NS_ASSUME_NONNULL_END

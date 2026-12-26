//==============================================================================
//
// File:		LDrawDocument+Selection.h
//
// Purpose:		The selection: changing it, reading it, and moving, rotating or
//				hiding what is selected.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (Selection)

// Changing the selection.
- (void) selectDirective:(nullable LDrawDirective *)directiveToSelect byExtendingSelection:(BOOL)shouldExtend;
- (void) selectDirectives:(NSArray *)directivesToSelect;
- (void) flushDocChangesAndSelect:(NSArray*)directives;

// Selects the step at an index of the active model, and nothing else.
- (void) selectStep:(NSInteger)step;

// What is selected, and showing it.
- (nullable LDrawContainer *) selectedContainer;
- (NSArray *) selectedObjects;
- (nullable LDrawMPDModel *) selectedModel;
- (nullable LDrawStep *) selectedStep;
- (nullable LDrawDirective *) selectedStepComponent;
- (nullable LDrawPart *) selectedPart;
- (void) updateInspector;
- (void) showStepOfSelection;

// Changing what is selected.
- (void) moveSelectionBy:(Vector3) movementVector;
- (void) nudgeSelectionBy:(Vector3) nudgeVector;
- (void) rotateSelectionAround:(Vector3)rotationAxis extraFine:(BOOL)extraFine aroundOrigin:(BOOL)aroundOrigin;
- (void) rotateSelection:(Tuple3)rotation mode:(LDrawRotationMode)mode fixedCenter:(nullable Point3 *)fixedCenter;
- (void) setSelectionToHidden:(BOOL)hideFlag;

@end

NS_ASSUME_NONNULL_END

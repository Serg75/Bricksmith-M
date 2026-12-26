//==============================================================================
//
// File:		LDrawDocument+UndoableEdits.h
//
// Purpose:		The changes to the file that can be undone: adding, deleting,
//				replacing, moving, rotating, hiding, coloring and grouping.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

#import <LDrawStepEditing/LDrawStepCalloutEdit.h>

NS_ASSUME_NONNULL_BEGIN

// The document already has the three changes a callout's edit is made of.
@interface LDrawDocument (UndoableEdits) <LDrawStepCalloutEditHost>

- (void) addDirective:(LDrawDirective *)newDirective toParent:(LDrawContainer * )parent;
- (void) addDirective:(LDrawDirective *)newDirective toParent:(LDrawContainer * )parent atIndex:(NSInteger)index;
- (void) deleteDirective:(LDrawDirective *)doomedDirective;
- (BOOL) replaceDirective:(LDrawDirective *)oldDirective withDirective:(LDrawDirective *)newDirective;
- (void) moveDirective:(LDrawDrawableElement *)object inDirection:(Vector3)moveVector;
- (void) applyMoves:(NSArray<LDrawDirectiveMove *> *)moves actionName:(NSString *)actionName;
- (void) applyPartUpdates:(NSArray<LDrawOriginPartUpdate *> *)updates actionName:(NSString *)actionName;
- (void) preserveDirectiveState:(LDrawDirective *)directive;
- (void) replaceParts:(NSArray<LDrawPart *> *)parts
		withPartNamed:(NSString *)partName
				color:(nullable LDrawColor *)color;
- (void) rotatePart:(LDrawPart *)part byDegrees:(Tuple3)rotationDegrees aroundPoint:(Point3)rotationCenter;
- (void) setElement:(LDrawDrawableElement *)element toHidden:(BOOL)hideFlag;
- (void) setObject:(LDrawDirective <LDrawColorable>* )object toColor:(LDrawColor *)newColor;
- (void) setTransformation:(TransformComponents)newComponents forPart:(LDrawPart *)part;

// Sets the MLCad group of directives, with undo.
- (void) setGroupForDirectives:(NSArray *)directivesAndGroups;

@end

NS_ASSUME_NONNULL_END

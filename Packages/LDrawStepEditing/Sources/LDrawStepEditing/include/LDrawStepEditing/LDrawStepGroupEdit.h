//==============================================================================
//
//  File:       LDrawStepGroupEdit.h
//  Package:    LDrawStepEditing
//
//  Created by Sergey Slobodenyuk on 2026-12-23.
//
//==============================================================================

#import <Foundation/Foundation.h>

#import <LDrawStepEditing/LDrawStepCalloutEdit.h>

@class LDrawModel;
@class LDrawStepGroupPlan;

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawStepGroupEdit
///
/// @abstract   Writes which steps of a model are printed together on a page,
///             as LPub3D's `MULTI_STEP` lines.
///
/// @discussion A page of two steps or more gets a BEGIN line at the top of its
///             first step, and an END line after the STEP line of its last
///             one: at the top of the step that follows. A column that is not
///             the first starts after a DIVIDER line, written like an END.
///             A model whose last step ends a page gets an empty step after
///             it, to hold the END.
///
///             Only the pages that change are written. A page the plan
///             leaves as it is keeps its lines, where ever they stand.
///
//------------------------------------------------------------------------------
@interface LDrawStepGroupEdit : NSObject

- (instancetype) init NS_UNAVAILABLE;

/// The edit that puts a model's printed steps on the pages of a plan. The
/// plan must hold as many steps as the model prints.
+ (instancetype) editGivingModel:(LDrawModel *)model plan:(LDrawStepGroupPlan *)plan
	NS_SWIFT_NAME(edit(giving:plan:));

/// Nothing would change: the model has these pages already, or the plan is
/// for another number of steps.
@property (nonatomic, readonly) BOOL isEmpty;

/// Undo action key. The host localizes it.
@property (nonatomic, readonly, copy) NSString *undoActionKey;

/// Makes the change through a host: lines out first, then lines in. Returns
/// NO when nothing was changed.
- (BOOL) applyWithHost:(id<LDrawStepCalloutEditHost>)host NS_SWIFT_NAME(apply(host:));

@end

NS_ASSUME_NONNULL_END

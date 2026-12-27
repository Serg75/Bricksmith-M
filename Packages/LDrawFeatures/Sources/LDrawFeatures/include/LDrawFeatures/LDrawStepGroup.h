//==============================================================================
//
//  File:       LDrawStepGroup.h
//  Package:    LDrawFeatures
//
//  Created by Sergey Slobodenyuk on 2026-12-23.
//
//==============================================================================

#import <Foundation/Foundation.h>

@class LDrawModel;
@class LDrawStep;
@class LPubStepGroup;

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawStepGroup
///
/// @abstract   The steps of a model that LPub3D prints together on one page:
///             those from a `MULTI_STEP BEGIN` line to its `MULTI_STEP END`.
///
/// @discussion Only a step that holds a part, a hose or a band is printed. A
///             group that prints no step is not a group. A step after a
///             `MULTI_STEP DIVIDER` line starts a new column of the page.
///
///             The groups are read once: read them again after the model
///             changes.
///
//------------------------------------------------------------------------------
@interface LDrawStepGroup : NSObject

- (instancetype) init NS_UNAVAILABLE;

/// The groups of a model, in order.
+ (NSArray<LDrawStepGroup *> *) groupsOfModel:(nullable LDrawModel *)model NS_SWIFT_NAME(groups(of:));

/// The places of the steps a model prints, among all its steps, from 0.
+ (NSArray<NSNumber *> *) printedStepIndexesOfModel:(nullable LDrawModel *)model NS_SWIFT_NAME(printedStepIndexes(of:));

/// The place of the step printed before the one at an index, or NSNotFound.
+ (NSUInteger) printedStepIndexBeforeIndex:(NSUInteger)index inModel:(nullable LDrawModel *)model
	NS_SWIFT_NAME(printedStepIndex(before:in:));

/// Every printed step of a model as one group in one column. The file holds
/// no such group: it is for measuring the steps together.
+ (instancetype) groupOfPrintedStepsOfModel:(nullable LDrawModel *)model NS_SWIFT_NAME(groupOfPrintedSteps(of:));

/// The group a step is printed in, or nil for a step on a page of its own
/// and for a step that is not printed.
+ (nullable LDrawStepGroup *) groupOfStep:(nullable LDrawStep *)step NS_SWIFT_NAME(group(of:));

/// Where a step's own lines start: just after the last END or DIVIDER that
/// stands before the step's first part, or 0. Those lines are of the page
/// before, so a line of this step goes after them.
+ (NSUInteger) indexAfterPageBeforeInStep:(nullable LDrawStep *)step NS_SWIFT_NAME(indexAfterPageBefore(in:));

@property (nonatomic, readonly, weak, nullable) LDrawModel *model;

/// The steps the page prints, in order.
@property (nonatomic, readonly, copy) NSArray<LDrawStep *> *steps;

/// The same steps, as the columns of the page from left to right.
@property (nonatomic, readonly, copy) NSArray<NSArray<LDrawStep *> *> *columns;

/// The places of the first and the last printed step among all the steps of
/// the model, from 0.
@property (nonatomic, readonly) NSUInteger firstStepIndex;
@property (nonatomic, readonly) NSUInteger lastStepIndex;

/// The place of each printed step among all the steps of the model.
@property (nonatomic, readonly, copy) NSArray<NSNumber *> *stepIndexes;

/// The group's own lines in the file, in order: its BEGIN, its dividers and
/// its END.
@property (nonatomic, readonly, copy) NSArray<LPubStepGroup *> *lines;

@end

NS_ASSUME_NONNULL_END

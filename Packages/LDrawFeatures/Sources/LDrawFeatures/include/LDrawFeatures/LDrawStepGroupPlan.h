//==============================================================================
//
//  File:       LDrawStepGroupPlan.h
//  Package:    LDrawFeatures
//
//  Created by Sergey Slobodenyuk on 2026-12-23.
//
//==============================================================================

#import <Foundation/Foundation.h>

#import <LDrawFeatures/LDrawStepGroupLayout.h>

@class LDrawModel;

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawStepGroupPlan
///
/// @abstract   Which of a model's printed steps go on which page, and in
///             which column of it.
///
/// @discussion A plan is a value: each change gives a new plan, and none of
///             them touches the model. `LDrawStepGroupEdit` writes a plan to
///             the model's file.
///
///             Steps are counted as the model prints them, from 0. A step
///             that holds no part is not printed and is not counted.
///
//------------------------------------------------------------------------------
@interface LDrawStepGroupPlan : NSObject

- (instancetype) init NS_UNAVAILABLE;

/// The pages a model's steps are on now.
+ (instancetype) planOfModel:(nullable LDrawModel *)model NS_SWIFT_NAME(init(model:));

/// A plan of these pages. Each page is the number of steps in each of its
/// columns, from left to right. A column of no steps is left out.
+ (instancetype) planWithPages:(NSArray<NSArray<NSNumber *> *> *)pages NS_SWIFT_NAME(init(pages:));

/// The pages that hold as many steps as fit, for steps of these sizes. A page
/// gets `maximumColumns` columns at most, and one step at least.
+ (instancetype) planFillingPagesWithSlots:(NSArray<LDrawStepGroupSlot *> *)slots
								  measures:(LDrawStepGroupMeasures)measures
							maximumColumns:(NSUInteger)maximumColumns
	NS_SWIFT_NAME(init(fillingPagesWith:measures:maximumColumns:));

/// Whether steps of these sizes fit a page in these columns.
+ (BOOL) columns:(NSArray<NSNumber *> *)columns
	 fitForSlots:(NSArray<LDrawStepGroupSlot *> *)slots
		measures:(LDrawStepGroupMeasures)measures
	NS_SWIFT_NAME(columns(_:fitFor:measures:));

/// Each page as the number of steps in each of its columns.
@property (nonatomic, readonly, copy) NSArray<NSArray<NSNumber *> *> *pages;

/// How many steps the pages hold.
@property (nonatomic, readonly) NSUInteger stepCount;

/// The place of each printed step among all the steps of its model. Empty
/// for a plan that was not read from a model.
@property (nonatomic, readonly, copy) NSArray<NSNumber *> *stepIndexes;

/// The page a step is on, or NSNotFound.
- (NSUInteger) pageOfStep:(NSUInteger)step NS_SWIFT_NAME(page(ofStep:));

/// The printed step a step of the model is, or NSNotFound for one that is
/// not printed.
- (NSUInteger) stepAtModelIndex:(NSUInteger)modelIndex NS_SWIFT_NAME(step(atModelIndex:));

- (NSUInteger) firstStepOfPage:(NSUInteger)page NS_SWIFT_NAME(firstStep(ofPage:));
- (NSUInteger) stepCountOfPage:(NSUInteger)page NS_SWIFT_NAME(stepCount(ofPage:));
- (NSUInteger) columnCountOfPage:(NSUInteger)page NS_SWIFT_NAME(columnCount(ofPage:));

/// The same steps on other pages. The steps keep their places in the model.
- (instancetype) planWithPages:(NSArray<NSArray<NSNumber *> *> *)pages NS_SWIFT_NAME(plan(pages:));

/// The first step of the next page joins the last column of this one.
/// Nothing changes for the last page.
- (instancetype) planByBringingNextStepIntoPage:(NSUInteger)page NS_SWIFT_NAME(bringingNextStep(intoPage:));

/// The last step of a page gets a page of its own, after it. Nothing changes
/// for a page of one step.
- (instancetype) planByTakingLastStepOffPage:(NSUInteger)page NS_SWIFT_NAME(takingLastStep(offPage:));

/// The steps of a page are shared out over a number of columns, as evenly
/// as they go. There are never more columns than steps.
- (instancetype) planBySettingColumnCount:(NSUInteger)count ofPage:(NSUInteger)page
	NS_SWIFT_NAME(settingColumnCount(_:ofPage:));

/// Every step of a page gets a page of its own.
- (instancetype) planBySplittingPage:(NSUInteger)page NS_SWIFT_NAME(splitting(page:));

/// A step and the steps after it on its page go to a new page after it.
/// Nothing changes for the first step of a page.
- (instancetype) planByStartingPageAtStep:(NSUInteger)step NS_SWIFT_NAME(startingPage(atStep:));

/// A step gets a page of its own. The steps before it keep their page, and
/// the steps after it start the page after.
- (instancetype) planByGivingOwnPageToStep:(NSUInteger)step NS_SWIFT_NAME(givingOwnPage(toStep:));

/// Whether a step is the first of a column of its page.
- (BOOL) stepStartsColumn:(NSUInteger)step NS_SWIFT_NAME(stepStartsColumn(_:));

/// Each run of pages that hold one step is filled with as many steps as fit
/// a page. A page that holds more already stays as it is. `slots` are the
/// sizes of all the steps, in order.
- (instancetype) planByFillingSinglePagesWithSlots:(NSArray<LDrawStepGroupSlot *> *)slots
										  measures:(LDrawStepGroupMeasures)measures
									maximumColumns:(NSUInteger)maximumColumns
	NS_SWIFT_NAME(fillingSinglePages(with:measures:maximumColumns:));

/// A step and the steps after it in its column go to a new column after it.
/// For the first step of a column, the column joins the one before instead.
- (instancetype) planByTogglingColumnAtStep:(NSUInteger)step NS_SWIFT_NAME(togglingColumn(atStep:));

@end

NS_ASSUME_NONNULL_END

//==============================================================================
//
//  File:       LDrawStepPageOrder.h
//  Package:    LDrawFeatures
//
//  Created by Sergey Slobodenyuk on 2026-12-19.
//
//==============================================================================

#import <Foundation/Foundation.h>

@class LDrawColor;
@class LDrawFile;
@class LDrawModel;
@class LDrawStep;
@class LDrawStepGroup;

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawStepPage
///
/// @abstract   One page of the instructions: one step of one model, or the
///             steps the file groups on one page.
///
//------------------------------------------------------------------------------
@interface LDrawStepPage : NSObject

- (instancetype) init NS_UNAVAILABLE;

/// The model the step belongs to: the file's first model or a submodel.
@property (nonatomic, readonly) LDrawModel	*model;

/// The page's step, or the first of them when it prints a group.
@property (nonatomic, readonly) LDrawStep	*step;

/// The step's place among all the steps of its model, from 0. Steps with no
/// page are counted, so a step keeps its number.
@property (nonatomic, readonly) NSUInteger	 stepIndex;

/// Every step the page prints, in order. One, unless the page prints a group.
@property (nonatomic, readonly, copy) NSArray<LDrawStep *> *steps;

/// The place of the last of them among all the steps of its model. The page
/// shows the model as it is built up to this step.
@property (nonatomic, readonly) NSUInteger	 lastStepIndex;

/// The group the page prints, or nil for a page of one step.
@property (nonatomic, readonly, nullable) LDrawStepGroup *group;

/// How many copies of the model the whole file builds. 1 for the first model.
@property (nonatomic, readonly) NSUInteger	 buildCount;

/// The step the model is built for: the one that first places it. Nil for the
/// first model.
@property (nonatomic, readonly, nullable) LDrawStep *placingStep;

/// The color the model is first placed in, which its parts in the main color
/// have there. Nil for the first model, and when nothing gives a color. A host
/// that shows the model on its own gives it this as its `placedColor`.
@property (nonatomic, readonly, nullable) LDrawColor *placedColor;

@end


//------------------------------------------------------------------------------
///
/// @class      LDrawStepPageOrder
///
/// @abstract   The pages of a file's instructions, in the order they are read.
///
/// @discussion One page for each step that holds a part, a hose or a band,
///             and one for all the steps of a `MULTI_STEP` group. The pages of
///             a submodel come before the page that first places it, as LPub3D
///             orders them, and once only, however many times it is placed. A
///             called-out submodel gets pages like any other.
///
///             A submodel has pages when the file's part usage counts its
///             parts. So one that is really a part, one placed only inside a
///             `PART BEGIN IGN` range and one nothing places have none.
///
///             The order is worked out once: make a new one after the file
///             changes.
///
//------------------------------------------------------------------------------
@interface LDrawStepPageOrder : NSObject

- (instancetype) init NS_UNAVAILABLE;

+ (instancetype) pageOrderOfFile:(nullable LDrawFile *)file NS_SWIFT_NAME(init(file:));

/// The same order with NO for one page a step, whatever groups the file has:
/// for a host that draws each step by itself.
+ (instancetype) pageOrderOfFile:(nullable LDrawFile *)file groupsSteps:(BOOL)groupsSteps
	NS_SWIFT_NAME(init(file:groupsSteps:));

@property (nonatomic, readonly, copy) NSArray<LDrawStepPage *> *pages;

/// The place of the page that shows a step, or NSNotFound for a step with no
/// page.
- (NSUInteger) indexOfPageShowingStep:(nullable LDrawStep *)step NS_SWIFT_NAME(indexOfPage(showing:));

@end

NS_ASSUME_NONNULL_END

//==============================================================================
//
//  File:       LDrawPartUsageInternal.h
//  Package:    LDrawFeatures
//
//  Purpose:    What the walk learns about the models it builds, for the order
//              of the instruction pages.
//
//  Created by Sergey Slobodenyuk on 2026-12-19.
//
//==============================================================================

#import <LDrawFeatures/LDrawPartUsage.h>

@class LDrawColor;
@class LDrawStep;

NS_ASSUME_NONNULL_BEGIN

@interface LDrawPartUsage (Internal)

/// How many times a model is built: once for each time it is placed, in every
/// copy of the models that place it. 1 for the model the walk started at, and
/// 0 for a model nothing places.
- (NSUInteger) buildCountOfModel:(LDrawModel *)model;

/// The models a step is the first to place, in the order it places them. Only
/// models that are built: none that is really a part, and none placed inside a
/// `PART BEGIN IGN` range.
- (NSArray<LDrawModel *> *) modelsFirstBuiltInStep:(LDrawStep *)step;

/// The color a model is first placed in, taken from the models around it when
/// the part that places it is in the main color. Nil when nothing gives one.
- (nullable LDrawColor *) colorFirstBuiltInOfModel:(LDrawModel *)model;

@end

NS_ASSUME_NONNULL_END

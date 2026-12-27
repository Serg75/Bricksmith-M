//==============================================================================
//
//  File:       LDrawStepGroup.m
//  Package:    LDrawFeatures
//
//  Purpose:    The steps of a model that are printed together on one page.
//
//  Created by Sergey Slobodenyuk on 2026-12-23.
//
//==============================================================================

#import <LDrawFeatures/LDrawStepGroup.h>

#import <LDrawCore/LDrawLSynth.h>
#import <LDrawCore/LDrawModel.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawCore/LPubStepGroup.h>

#import "LDrawStepPartListInternal.h"


@implementation LDrawStepGroup
{
	NSMutableArray<LDrawStep *>						*printed;
	NSMutableArray<NSNumber *>						*printedIndexes;
	NSMutableArray<NSMutableArray<LDrawStep *> *>	*printedColumns;

	/// The next printed step starts a new column.
	BOOL											 breaksColumn;
	NSMutableArray<LPubStepGroup *>					*marks;
}

// MARK: - READING -


//---------- groupsOfModel: ------------------------------------------[static]--
///
/// @abstract	The groups of a model, in order.
///
/// @discussion	BEGIN stands in the group's first step. END and DIVIDER stand
/// 			after a step's STEP line, so they are read at the top of the
/// 			step that follows. One written after a step's parts counts
/// 			that step in.
///
//------------------------------------------------------------------------------
+ (NSArray<LDrawStepGroup *> *) groupsOfModel:(nullable LDrawModel *)model
{
	NSMutableArray<LDrawStepGroup *>	*groups		= [NSMutableArray array];
	LDrawStepGroup						*open		= nil;
	NSUInteger							 stepIndex	= 0;

	for (LDrawStep *step in [model steps]) {
		BOOL holdsSomething	= NO;
		BOOL isCounted		= NO;

		for (LDrawDirective *directive in [LDrawStepPartList flattenedDirectives:[step subdirectives]]) {
			if ([directive isKindOfClass:[LDrawPart class]] || [directive isKindOfClass:[LDrawLSynth class]]) {
				holdsSomething = YES;
				continue;
			}

			if ([directive isKindOfClass:[LPubStepGroup class]] == NO) {
				continue;
			}

			LPubStepGroupLine line = ((LPubStepGroup *)directive).line;

			// A divider or an END is a line of the group that is open.
			if (line != LPubStepGroupLineBegin) {
				[open addLine:(LPubStepGroup *)directive];
			}

			// The step's parts come before this line, so the step is in the
			// group the line ends or divides.
			if (line != LPubStepGroupLineBegin && holdsSomething && isCounted == NO) {
				[open addStep:step atIndex:stepIndex];
				isCounted = YES;
			}

			if (line == LPubStepGroupLineDivider) {
				if (open != nil) {
					open->breaksColumn = YES;
				}
				continue;
			}

			// A BEGIN with no END before it ends the group that is open.
			if (open != nil && open->printed.count > 0) {
				[groups addObject:open];
			}
			open = (line == LPubStepGroupLineBegin) ? [[LDrawStepGroup alloc] initWithModel:model] : nil;
			[open addLine:(LPubStepGroup *)directive];
		}

		if (holdsSomething && isCounted == NO) {
			[open addStep:step atIndex:stepIndex];
		}

		stepIndex += 1;
	}

	if (open != nil && open->printed.count > 0) {
		[groups addObject:open];
	}

	return groups;

}//end groupsOfModel:


//---------- printedStepIndexesOfModel: ------------------------------[static]--
///
/// @abstract	The places of the steps a model prints, among all its steps.
///
//------------------------------------------------------------------------------
+ (NSArray<NSNumber *> *) printedStepIndexesOfModel:(nullable LDrawModel *)model
{
	NSMutableArray<NSNumber *>	*indexes	= [NSMutableArray array];
	NSUInteger					 stepIndex	= 0;

	for (LDrawStep *step in [model steps]) {
		if ([self isPrintedStep:step]) {
			[indexes addObject:@(stepIndex)];
		}

		stepIndex += 1;
	}

	return indexes;

}//end printedStepIndexesOfModel:


//---------- printedStepIndexBeforeIndex:inModel: --------------------[static]--
+ (NSUInteger) printedStepIndexBeforeIndex:(NSUInteger)index inModel:(nullable LDrawModel *)model
{
	NSArray<LDrawStep *> *steps = [model steps];

	for (NSUInteger before = MIN(index, steps.count); before > 0; before--) {
		if ([self isPrintedStep:steps[before - 1]]) {
			return before - 1;
		}
	}

	return NSNotFound;

}//end printedStepIndexBeforeIndex:inModel:


//---------- isPrintedStep: ------------------------------------------[static]--
///
/// @abstract	Whether a step holds a part, a hose or a band.
///
//------------------------------------------------------------------------------
+ (BOOL) isPrintedStep:(LDrawStep *)step
{
	for (LDrawDirective *directive in [LDrawStepPartList flattenedDirectives:[step subdirectives]]) {
		if ([directive isKindOfClass:[LDrawPart class]] || [directive isKindOfClass:[LDrawLSynth class]]) {
			return YES;
		}
	}

	return NO;

}//end isPrintedStep:


//---------- groupOfPrintedStepsOfModel: -----------------------------[static]--
///
/// @abstract	Every printed step of a model as one group in one column, to
/// 			measure them together. The file holds no such group.
///
//------------------------------------------------------------------------------
+ (instancetype) groupOfPrintedStepsOfModel:(nullable LDrawModel *)model
{
	LDrawStepGroup			*group	= [[LDrawStepGroup alloc] initWithModel:model];
	NSArray<LDrawStep *>	*steps	= [model steps];

	for (NSNumber *index in [self printedStepIndexesOfModel:model]) {
		[group addStep:steps[index.unsignedIntegerValue] atIndex:index.unsignedIntegerValue];
	}

	return group;

}//end groupOfPrintedStepsOfModel:


//---------- groupOfStep: --------------------------------------------[static]--
+ (nullable LDrawStepGroup *) groupOfStep:(nullable LDrawStep *)step
{
	if (step == nil) {
		return nil;
	}

	for (LDrawStepGroup *group in [self groupsOfModel:[step enclosingModel]]) {
		if ([group->printed indexOfObjectIdenticalTo:step] != NSNotFound) {
			return group;
		}
	}

	return nil;

}//end groupOfStep:


//---------- indexAfterPageBeforeInStep: -----------------------------[static]--
+ (NSUInteger) indexAfterPageBeforeInStep:(nullable LDrawStep *)step
{
	NSUInteger after = 0;
	NSUInteger index = 0;

	for (LDrawDirective *directive in [step subdirectives]) {
		BOOL holdsPart = NO;

		for (LDrawDirective *inner in [LDrawStepPartList flattenedDirectives:@[directive]]) {
			if ([inner isKindOfClass:[LDrawPart class]] || [inner isKindOfClass:[LDrawLSynth class]]) {
				holdsPart = YES;
				break;
			}
		}

		// An END after the step's parts closes this step's own page.
		if (holdsPart) {
			break;
		}

		index += 1;

		if ([directive isKindOfClass:[LPubStepGroup class]]
			&& ((LPubStepGroup *)directive).line != LPubStepGroupLineBegin) {
			after = index;
		}
	}

	return after;

}//end indexAfterPageBeforeInStep:


//========== initWithModel: ====================================================
- (instancetype) initWithModel:(LDrawModel *)model
{
	self = [super init];
	if (self) {
		self->_model			= model;
		self->printed			= [NSMutableArray array];
		self->printedIndexes	= [NSMutableArray array];
		self->printedColumns	= [NSMutableArray array];
		self->marks				= [NSMutableArray array];
	}
	return self;

}//end initWithModel:


//========== addStep:atIndex: ==================================================
///
/// @abstract	Adds a step that is printed, in a new column after a divider.
///
//==============================================================================
- (void) addStep:(LDrawStep *)step atIndex:(NSUInteger)stepIndex
{
	if (self->breaksColumn || self->printedColumns.count == 0) {
		[self->printedColumns addObject:[NSMutableArray array]];
	}
	self->breaksColumn = NO;

	[self->printed addObject:step];
	[self->printedIndexes addObject:@(stepIndex)];
	[[self->printedColumns lastObject] addObject:step];

}//end addStep:atIndex:


//========== addLine: ==========================================================
- (void) addLine:(LPubStepGroup *)line
{
	[self->marks addObject:line];

}//end addLine:


// MARK: - ACCESSORS -


- (NSArray<LDrawStep *> *) steps
{
	return [self->printed copy];
}


- (NSArray<NSNumber *> *) stepIndexes
{
	return [self->printedIndexes copy];
}


- (NSArray<LPubStepGroup *> *) lines
{
	return [self->marks copy];
}


- (NSArray<NSArray<LDrawStep *> *> *) columns
{
	NSMutableArray<NSArray<LDrawStep *> *> *columns = [NSMutableArray array];

	for (NSArray<LDrawStep *> *column in self->printedColumns) {
		[columns addObject:[column copy]];
	}

	return columns;
}


- (NSUInteger) firstStepIndex
{
	return [self->printedIndexes.firstObject unsignedIntegerValue];
}


- (NSUInteger) lastStepIndex
{
	return [self->printedIndexes.lastObject unsignedIntegerValue];
}

@end

//==============================================================================
//
//  File:       LDrawStepPageOrder.m
//  Package:    LDrawFeatures
//
//  Purpose:    The pages of a file's instructions, in the order they are read.
//
//  Created by Sergey Slobodenyuk on 2026-12-19.
//
//==============================================================================

#import <LDrawFeatures/LDrawStepPageOrder.h>

#import <LDrawFeatures/LDrawStepGroup.h>

#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawLSynth.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawCore/LDrawStep.h>

#import "LDrawPartUsageInternal.h"
#import "LDrawStepPartListInternal.h"


@implementation LDrawStepPage

//========== initWithModel:step:stepIndex:buildCount:placingStep:placedColor: ==
//==============================================================================
- (instancetype) initWithModel:(LDrawModel *)model
						  step:(LDrawStep *)step
					 stepIndex:(NSUInteger)stepIndex
					buildCount:(NSUInteger)buildCount
				   placingStep:(nullable LDrawStep *)placingStep
				   placedColor:(nullable LDrawColor *)placedColor
{
	self = [super init];
	if (self) {
		self->_model			= model;
		self->_step				= step;
		self->_stepIndex		= stepIndex;
		self->_steps			= @[step];
		self->_lastStepIndex	= stepIndex;
		self->_buildCount		= buildCount;
		self->_placingStep		= placingStep;
		self->_placedColor		= placedColor;
	}
	return self;
}


//========== initWithModel:group:buildCount:placingStep:placedColor: ===========
//==============================================================================
- (instancetype) initWithModel:(LDrawModel *)model
						 group:(LDrawStepGroup *)group
					buildCount:(NSUInteger)buildCount
				   placingStep:(nullable LDrawStep *)placingStep
				   placedColor:(nullable LDrawColor *)placedColor
{
	self = [self initWithModel:model
						  step:group.steps.firstObject
					 stepIndex:group.firstStepIndex
					buildCount:buildCount
				   placingStep:placingStep
				   placedColor:placedColor];
	if (self) {
		self->_steps			= group.steps;
		self->_lastStepIndex	= group.lastStepIndex;
		self->_group			= group;
	}
	return self;
}

@end


// MARK: -

@implementation LDrawStepPageOrder
{
	NSMutableArray<LDrawStepPage *>			*collected;
	NSMapTable<LDrawStep *, NSNumber *>		*indexesOfSteps;
	LDrawPartUsage							*usage;
	BOOL									 groupsSteps;
}

//---------- pageOrderOfFile: ----------------------------------------[static]--
//------------------------------------------------------------------------------
+ (instancetype) pageOrderOfFile:(nullable LDrawFile *)file
{
	return [[self alloc] initWithFile:file groupsSteps:YES];
}


//---------- pageOrderOfFile:groupsSteps: ----------------------------[static]--
//------------------------------------------------------------------------------
+ (instancetype) pageOrderOfFile:(nullable LDrawFile *)file groupsSteps:(BOOL)groupsSteps
{
	return [[self alloc] initWithFile:file groupsSteps:groupsSteps];
}


//========== initWithFile:groupsSteps: =========================================
//==============================================================================
- (instancetype) initWithFile:(nullable LDrawFile *)file groupsSteps:(BOOL)groupsSteps
{
	self = [super init];
	if (self == nil) {
		return nil;
	}

	self->groupsSteps = groupsSteps;

	LDrawModel *main = ([[file submodels] count] > 0) ? [file firstModel] : nil;

	self->collected			= [NSMutableArray array];
	self->indexesOfSteps	= [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality
													valueOptions:NSPointerFunctionsStrongMemory];

	if (main != nil) {
		self->usage = [LDrawPartUsage usageOfFile:file];
		[self addPagesOfModel:main placingStep:nil];

		// Only needed while the pages are put in order.
		self->usage = nil;
	}
	self->_pages = [self->collected copy];

	return self;
}


//========== addPagesOfModel:placingStep: ======================================
///
/// @abstract	Adds a page for each step of the model that holds something,
/// 			and one for each group of steps, with the pages of a submodel
/// 			before the page that first places it.
///
//==============================================================================
- (void) addPagesOfModel:(LDrawModel *)model placingStep:(nullable LDrawStep *)placingStep
{
	NSUInteger	 buildCount		= [self->usage buildCountOfModel:model];
	LDrawColor	*placedColor	= [self->usage colorFirstBuiltInOfModel:model];
	NSUInteger	 stepIndex		= 0;

	NSMapTable<LDrawStep *, LDrawStepGroup *> *groupsOfSteps
		= [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality
								valueOptions:NSPointerFunctionsStrongMemory];

	for (LDrawStepGroup *group in (self->groupsSteps ? [LDrawStepGroup groupsOfModel:model] : @[])) {
		for (LDrawStep *step in group.steps) {
			[groupsOfSteps setObject:group forKey:step];
		}
	}

	for (LDrawStep *step in [model steps]) {
		// The usage names a model once, so its pages are added once.
		for (LDrawModel *submodel in [self->usage modelsFirstBuiltInStep:step]) {
			[self addPagesOfModel:submodel placingStep:step];
		}

		LDrawStepGroup *group = [groupsOfSteps objectForKey:step];

		// A group's page comes after the pages of every submodel its steps
		// place, so it is added at its last step.
		if (group != nil) {
			if (step == group.steps.lastObject) {
				LDrawStepPage *page = [[LDrawStepPage alloc] initWithModel:model
																	 group:group
																buildCount:buildCount
															   placingStep:placingStep
															   placedColor:placedColor];

				for (LDrawStep *printed in group.steps) {
					[self->indexesOfSteps setObject:@(self->collected.count) forKey:printed];
				}
				[self->collected addObject:page];
			}
		}
		else if ([LDrawStepPageOrder stepHoldsSomething:step]) {
			LDrawStepPage *page = [[LDrawStepPage alloc] initWithModel:model
																  step:step
															 stepIndex:stepIndex
															buildCount:buildCount
														   placingStep:placingStep
														   placedColor:placedColor];

			[self->indexesOfSteps setObject:@(self->collected.count) forKey:step];
			[self->collected addObject:page];
		}
		stepIndex += 1;
	}
}


//---------- stepHoldsSomething: -------------------------------------[static]--
///
/// @abstract	Whether a step holds a part, a hose or a band, also inside a
/// 			texture or a group.
///
//------------------------------------------------------------------------------
+ (BOOL) stepHoldsSomething:(LDrawStep *)step
{
	for (LDrawDirective *directive in [LDrawStepPartList flattenedDirectives:[step subdirectives]]) {
		if ([directive isKindOfClass:[LDrawPart class]] || [directive isKindOfClass:[LDrawLSynth class]]) {
			return YES;
		}
	}
	return NO;
}


// MARK: - QUESTIONS -

//========== indexOfPageShowingStep: ===========================================
//==============================================================================
- (NSUInteger) indexOfPageShowingStep:(nullable LDrawStep *)step
{
	NSNumber *index = (step != nil) ? [self->indexesOfSteps objectForKey:step] : nil;

	return (index != nil) ? [index unsignedIntegerValue] : NSNotFound;
}

@end

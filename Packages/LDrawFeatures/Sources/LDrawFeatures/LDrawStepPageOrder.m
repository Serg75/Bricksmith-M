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

#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawLSynth.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawCore/LDrawStep.h>

#import "LDrawPartUsageInternal.h"
#import "LDrawStepPartListInternal.h"


@implementation LDrawStepPage

//========== initWithModel:step:stepIndex:buildCount:placingStep: ==============
//==============================================================================
- (instancetype) initWithModel:(LDrawModel *)model
						  step:(LDrawStep *)step
					 stepIndex:(NSUInteger)stepIndex
					buildCount:(NSUInteger)buildCount
				   placingStep:(nullable LDrawStep *)placingStep
{
	self = [super init];
	if (self) {
		self->_model		= model;
		self->_step			= step;
		self->_stepIndex	= stepIndex;
		self->_buildCount	= buildCount;
		self->_placingStep	= placingStep;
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
}

//---------- pageOrderOfFile: ----------------------------------------[static]--
//------------------------------------------------------------------------------
+ (instancetype) pageOrderOfFile:(nullable LDrawFile *)file
{
	return [[self alloc] initWithFile:file];
}


//========== initWithFile: =====================================================
//==============================================================================
- (instancetype) initWithFile:(nullable LDrawFile *)file
{
	self = [super init];
	if (self == nil) {
		return nil;
	}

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
/// 			with the pages of a submodel before the step that first places
/// 			it.
///
//==============================================================================
- (void) addPagesOfModel:(LDrawModel *)model placingStep:(nullable LDrawStep *)placingStep
{
	NSUInteger buildCount	= [self->usage buildCountOfModel:model];
	NSUInteger stepIndex	= 0;

	for (LDrawStep *step in [model steps]) {
		// The usage names a model once, so its pages are added once.
		for (LDrawModel *submodel in [self->usage modelsFirstBuiltInStep:step]) {
			[self addPagesOfModel:submodel placingStep:step];
		}

		if ([LDrawStepPageOrder stepHoldsSomething:step]) {
			LDrawStepPage *page = [[LDrawStepPage alloc] initWithModel:model
																  step:step
															 stepIndex:stepIndex
															buildCount:buildCount
														   placingStep:placingStep];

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

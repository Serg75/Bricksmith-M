//==============================================================================
//
//  File:       LDrawStepGroupEdit.m
//  Package:    LDrawStepEditing
//
//  Purpose:    Decides which MULTI_STEP lines give a model the pages of a
//              plan, and writes them through a host.
//
//  Created by Sergey Slobodenyuk on 2026-12-23.
//
//==============================================================================

#import <LDrawStepEditing/LDrawStepGroupEdit.h>

#import <LDrawCore/LDrawKeywords.h>
#import <LDrawCore/LDrawModel.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawCore/LPubStepGroup.h>

#import <LDrawFeatures/LDrawStepGroup.h>
#import <LDrawFeatures/LDrawStepGroupPlan.h>


/// The scope word of a line that holds for every step.
static NSString * const GLOBAL_WORD = @"GLOBAL";


@implementation LDrawStepGroupEdit
{
	LDrawModel			*model;
	LDrawStepGroupPlan	*plan;
	LDrawStepGroupPlan	*planNow;
}

//---------- editGivingModel:plan: -----------------------------------[static]--
+ (instancetype) editGivingModel:(LDrawModel *)model plan:(LDrawStepGroupPlan *)plan
{
	LDrawStepGroupEdit *edit = [[self alloc] initPrivate];

	edit->model		= model;
	edit->plan		= plan;
	edit->planNow	= [LDrawStepGroupPlan planOfModel:model];

	return edit;

}//end editGivingModel:plan:


//========== initPrivate =======================================================
- (instancetype) initPrivate
{
	self = [super init];
	if (self) {
		self->_undoActionKey = @"UndoStepGroupChange";
	}
	return self;

}//end initPrivate


//========== isEmpty ===========================================================
- (BOOL) isEmpty
{
	return self->plan.stepCount != self->planNow.stepCount
		|| [self->plan.pages isEqualToArray:self->planNow.pages];

}//end isEmpty


// MARK: - PAGES -


//---------- pagesByFirstStepOfPlan: ---------------------------------[static]--
///
/// @abstract	The pages of a plan, each under the first step it holds.
///
//------------------------------------------------------------------------------
+ (NSDictionary<NSNumber *, NSArray<NSNumber *> *> *) pagesByFirstStepOfPlan:(LDrawStepGroupPlan *)plan
{
	NSMutableDictionary<NSNumber *, NSArray<NSNumber *> *>	*pages	= [NSMutableDictionary dictionary];
	NSUInteger												 first	= 0;

	for (NSUInteger page = 0; page < plan.pages.count; page++) {
		pages[@(first)] = plan.pages[page];
		first += [plan stepCountOfPage:page];
	}

	return pages;

}//end pagesByFirstStepOfPlan:


// MARK: - LINES -


//========== topIndexOfStep: ===================================================
///
/// @abstract	Where a line at the top of a step goes: after the last line
/// 			for every step that comes before the step's first part.
///
/// @discussion	The first step of a file opens with such lines, and a group
/// 			line among them would be read as one of them by a person.
///
//==============================================================================
- (NSUInteger) topIndexOfStep:(LDrawStep *)step
{
	NSUInteger top		= 0;
	NSUInteger index	= 0;

	for (LDrawDirective *directive in [step subdirectives]) {
		index += 1;

		NSString *line = [directive write];

		if ([line hasPrefix:@"0"] == NO) {
			break;
		}

		NSArray<NSString *> *words = [line componentsSeparatedByCharactersInSet:
									  [NSCharacterSet whitespaceAndNewlineCharacterSet]];

		if ([words containsObject:LPUB_COMMAND] && [words containsObject:GLOBAL_WORD]) {
			top = index;
		}
	}

	return top;

}//end topIndexOfStep:


//========== insertLine:atTopOfStep:host: ======================================
///
/// @abstract	Writes a group line at the top of a step. A BEGIN goes after
/// 			the END or the dividers there, which are of the page before.
///
//==============================================================================
- (void) insertLine:(LPubStepGroupLine)line atTopOfStep:(LDrawStep *)step host:(id<LDrawStepCalloutEditHost>)host
{
	NSUInteger					 index		= [self topIndexOfStep:step];
	NSArray<LDrawDirective *>	*directives	= [step subdirectives];

	if (line == LPubStepGroupLineBegin) {
		while (index < directives.count
			   && [directives[index] isKindOfClass:[LPubStepGroup class]]
			   && ((LPubStepGroup *)directives[index]).line != LPubStepGroupLineBegin) {
			index += 1;
		}
	}

	[host addDirective:[LPubStepGroup stepGroupWithLine:line] toParent:step atIndex:(NSInteger)index];

}//end insertLine:atTopOfStep:host:


//========== stepAfterModelIndex:host: =========================================
///
/// @abstract	The step that follows a step of the model. After the model's
/// 			last step, a new empty one.
///
//==============================================================================
- (LDrawStep *) stepAfterModelIndex:(NSUInteger)modelIndex host:(id<LDrawStepCalloutEditHost>)host
{
	NSArray<LDrawStep *> *steps = [self->model steps];

	if (modelIndex + 1 < steps.count) {
		return steps[modelIndex + 1];
	}

	LDrawStep *step = [LDrawStep emptyStep];

	[host addDirective:step toParent:self->model atIndex:(NSInteger)steps.count];

	return step;

}//end stepAfterModelIndex:host:


// MARK: - APPLYING -


//========== applyWithHost: ====================================================
///
/// @abstract	Takes the lines of the pages that change out, then writes the
/// 			lines of the pages that take their place.
///
//==============================================================================
- (BOOL) applyWithHost:(id<LDrawStepCalloutEditHost>)host
{
	if (self.isEmpty) {
		return NO;
	}

	NSDictionary<NSNumber *, NSArray<NSNumber *> *> *before	= [[self class] pagesByFirstStepOfPlan:self->planNow];
	NSDictionary<NSNumber *, NSArray<NSNumber *> *> *after	= [[self class] pagesByFirstStepOfPlan:self->plan];
	NSArray<NSNumber *>								*printed = self->planNow.stepIndexes;

	// A group whose page stays as it is keeps its lines.
	for (LDrawStepGroup *group in [LDrawStepGroup groupsOfModel:self->model]) {
		NSNumber *first = @([printed indexOfObject:@(group.firstStepIndex)]);

		if ([after[first] isEqualToArray:before[first]]) {
			continue;
		}
		for (LPubStepGroup *line in group.lines) {
			[host deleteDirective:line];
		}
	}

	NSUInteger first = 0;

	for (NSArray<NSNumber *> *page in self->plan.pages) {
		NSUInteger	count	= 0;
		NSNumber	*key	= @(first);

		for (NSNumber *column in page) {
			count += column.unsignedIntegerValue;
		}

		// A page of one step has no lines. One that is a group in the file
		// already was kept above.
		if (count >= 2 && [before[key] isEqualToArray:page] == NO) {
			NSUInteger step = first;

			[self insertLine:LPubStepGroupLineBegin
				 atTopOfStep:[self->model steps][printed[first].unsignedIntegerValue]
						host:host];

			for (NSUInteger column = 0; column < page.count; column++) {
				step += page[column].unsignedIntegerValue;

				// After the STEP line of the column's last step.
				LDrawStep *next = [self stepAfterModelIndex:printed[step - 1].unsignedIntegerValue host:host];

				[self insertLine:(column + 1 < page.count) ? LPubStepGroupLineDivider : LPubStepGroupLineEnd
					 atTopOfStep:next
							host:host];
			}
		}

		first += count;
	}

	return YES;

}//end applyWithHost:

@end

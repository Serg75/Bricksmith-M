//==============================================================================
//
//  File:       LDrawStepGroupPlan.m
//  Package:    LDrawFeatures
//
//  Purpose:    Which printed steps of a model go on which page.
//
//  Created by Sergey Slobodenyuk on 2026-12-23.
//
//==============================================================================

#import <LDrawFeatures/LDrawStepGroupPlan.h>

#import <LDrawCore/LDrawModel.h>

#import <LDrawFeatures/LDrawStepGroup.h>


typedef NSArray<NSArray<NSNumber *> *> PageList;


@implementation LDrawStepGroupPlan

// MARK: - MAKING -


//---------- planOfModel: --------------------------------------------[static]--
+ (instancetype) planOfModel:(nullable LDrawModel *)model
{
	NSArray<NSNumber *>					*printed	= [LDrawStepGroup printedStepIndexesOfModel:model];
	NSArray<LDrawStepGroup *>			*groups		= [LDrawStepGroup groupsOfModel:model];
	NSMutableArray<NSArray<NSNumber *> *> *pages	= [NSMutableArray array];
	NSUInteger							 nextGroup	= 0;
	NSUInteger							 step		= 0;

	while (step < printed.count) {
		LDrawStepGroup *group = (nextGroup < groups.count) ? groups[nextGroup] : nil;

		if (group != nil && group.firstStepIndex == printed[step].unsignedIntegerValue) {
			NSMutableArray<NSNumber *> *columns = [NSMutableArray array];

			for (NSArray *column in group.columns) {
				[columns addObject:@(column.count)];
			}
			[pages addObject:columns];

			step		+= group.steps.count;
			nextGroup	+= 1;
		}
		else {
			[pages addObject:@[@1]];
			step += 1;
		}
	}

	return [[self alloc] initWithPages:pages stepIndexes:printed];

}//end planOfModel:


//---------- planWithPages: ------------------------------------------[static]--
+ (instancetype) planWithPages:(PageList *)pages
{
	return [[self alloc] initWithPages:pages stepIndexes:@[]];

}//end planWithPages:


//========== initWithPages:stepIndexes: ========================================
///
/// @abstract	Keeps the pages that hold a step, and of each the columns that
/// 			do.
///
//==============================================================================
- (instancetype) initWithPages:(PageList *)pages stepIndexes:(NSArray<NSNumber *> *)stepIndexes
{
	self = [super init];
	if (self) {
		NSMutableArray<NSArray<NSNumber *> *>	*kept	= [NSMutableArray array];
		NSUInteger								 count	= 0;

		for (NSArray<NSNumber *> *page in pages) {
			NSMutableArray<NSNumber *> *columns = [NSMutableArray array];

			for (NSNumber *column in page) {
				if (column.unsignedIntegerValue > 0) {
					[columns addObject:column];
					count += column.unsignedIntegerValue;
				}
			}
			if (columns.count > 0) {
				[kept addObject:columns];
			}
		}

		self->_pages		= [kept copy];
		self->_stepCount	= count;
		self->_stepIndexes	= [stepIndexes copy];
	}
	return self;

}//end initWithPages:stepIndexes:


//========== planWithPages: ====================================================
- (instancetype) planWithPages:(PageList *)pages
{
	return [[[self class] alloc] initWithPages:pages stepIndexes:self.stepIndexes];

}//end planWithPages:


// MARK: - READING -


//========== stepCountOfPage: ==================================================
- (NSUInteger) stepCountOfPage:(NSUInteger)page
{
	NSUInteger count = 0;

	if (page < self.pages.count) {
		for (NSNumber *column in self.pages[page]) {
			count += column.unsignedIntegerValue;
		}
	}

	return count;

}//end stepCountOfPage:


//========== columnCountOfPage: ================================================
- (NSUInteger) columnCountOfPage:(NSUInteger)page
{
	return (page < self.pages.count) ? self.pages[page].count : 0;

}//end columnCountOfPage:


//========== firstStepOfPage: ==================================================
- (NSUInteger) firstStepOfPage:(NSUInteger)page
{
	NSUInteger first = 0;

	if (page >= self.pages.count) {
		return NSNotFound;
	}
	for (NSUInteger index = 0; index < page; index++) {
		first += [self stepCountOfPage:index];
	}

	return first;

}//end firstStepOfPage:


//========== pageOfStep: =======================================================
- (NSUInteger) pageOfStep:(NSUInteger)step
{
	NSUInteger after = 0;

	for (NSUInteger page = 0; page < self.pages.count; page++) {
		after += [self stepCountOfPage:page];
		if (step < after) {
			return page;
		}
	}

	return NSNotFound;

}//end pageOfStep:


//========== stepAtModelIndex: =================================================
- (NSUInteger) stepAtModelIndex:(NSUInteger)modelIndex
{
	return [self.stepIndexes indexOfObject:@(modelIndex)];

}//end stepAtModelIndex:


// MARK: - CHANGING -


//========== planByReplacingPage:withPages: ====================================
- (instancetype) planByReplacingPage:(NSUInteger)page withPages:(PageList *)pages
{
	NSMutableArray<NSArray<NSNumber *> *> *changed = [self.pages mutableCopy];

	[changed replaceObjectsInRange:NSMakeRange(page, 1) withObjectsFromArray:pages];

	return [self planWithPages:changed];

}//end planByReplacingPage:withPages:


//========== planByBringingNextStepIntoPage: ===================================
- (instancetype) planByBringingNextStepIntoPage:(NSUInteger)page
{
	if (page + 1 >= self.pages.count) {
		return self;
	}

	NSMutableArray<NSArray<NSNumber *> *>	*changed	= [self.pages mutableCopy];
	NSMutableArray<NSNumber *>				*taking		= [self.pages[page] mutableCopy];
	NSMutableArray<NSNumber *>				*giving		= [self.pages[page + 1] mutableCopy];

	taking[taking.count - 1]	= @(taking.lastObject.unsignedIntegerValue + 1);
	giving[0]					= @(giving.firstObject.unsignedIntegerValue - 1);

	changed[page]		= taking;
	changed[page + 1]	= giving;

	return [self planWithPages:changed];

}//end planByBringingNextStepIntoPage:


//========== planByTakingLastStepOffPage: ======================================
- (instancetype) planByTakingLastStepOffPage:(NSUInteger)page
{
	if ([self stepCountOfPage:page] < 2) {
		return self;
	}

	NSMutableArray<NSNumber *> *columns = [self.pages[page] mutableCopy];

	columns[columns.count - 1] = @(columns.lastObject.unsignedIntegerValue - 1);

	return [self planByReplacingPage:page withPages:@[columns, @[@1]]];

}//end planByTakingLastStepOffPage:


//========== planBySettingColumnCount:ofPage: ==================================
- (instancetype) planBySettingColumnCount:(NSUInteger)count ofPage:(NSUInteger)page
{
	NSUInteger steps	= [self stepCountOfPage:page];
	NSUInteger columns	= MAX(1, MIN(count, steps));

	if (steps == 0 || columns == [self columnCountOfPage:page]) {
		return self;
	}

	// The first columns take the steps left over.
	NSMutableArray<NSNumber *> *sizes = [NSMutableArray array];

	for (NSUInteger column = 0; column < columns; column++) {
		[sizes addObject:@(steps / columns + ((column < steps % columns) ? 1 : 0))];
	}

	return [self planByReplacingPage:page withPages:@[sizes]];

}//end planBySettingColumnCount:ofPage:


//========== planBySplittingPage: ==============================================
- (instancetype) planBySplittingPage:(NSUInteger)page
{
	NSUInteger steps = [self stepCountOfPage:page];

	if (steps < 2) {
		return self;
	}

	NSMutableArray<NSArray<NSNumber *> *> *singles = [NSMutableArray array];

	for (NSUInteger step = 0; step < steps; step++) {
		[singles addObject:@[@1]];
	}

	return [self planByReplacingPage:page withPages:singles];

}//end planBySplittingPage:


//========== getColumn:offset:ofStep:onPage: ===================================
///
/// @abstract	Finds the column a step of a page is in, and its place in it.
///
//==============================================================================
- (void) getColumn:(NSUInteger *)column offset:(NSUInteger *)offset ofStep:(NSUInteger)step onPage:(NSUInteger)page
{
	NSUInteger place = step - [self firstStepOfPage:page];

	*column = 0;

	for (NSNumber *size in self.pages[page]) {
		if (place < size.unsignedIntegerValue) {
			break;
		}
		place	-= size.unsignedIntegerValue;
		*column	+= 1;
	}

	*offset = place;

}//end getColumn:offset:ofStep:onPage:


//========== planByStartingPageAtStep: =========================================
- (instancetype) planByStartingPageAtStep:(NSUInteger)step
{
	NSUInteger page		= [self pageOfStep:step];
	NSUInteger column	= 0;
	NSUInteger offset	= 0;

	if (page == NSNotFound || step == [self firstStepOfPage:page]) {
		return self;
	}
	[self getColumn:&column offset:&offset ofStep:step onPage:page];

	NSArray<NSNumber *>			*columns	= self.pages[page];
	NSMutableArray<NSNumber *>	*before		= [[columns subarrayWithRange:NSMakeRange(0, column)] mutableCopy];
	NSMutableArray<NSNumber *>	*after		= [NSMutableArray array];

	[before addObject:@(offset)];
	[after addObject:@(columns[column].unsignedIntegerValue - offset)];
	[after addObjectsFromArray:[columns subarrayWithRange:NSMakeRange(column + 1, columns.count - column - 1)]];

	return [self planByReplacingPage:page withPages:@[before, after]];

}//end planByStartingPageAtStep:


//========== planByGivingOwnPageToStep: ========================================
- (instancetype) planByGivingOwnPageToStep:(NSUInteger)step
{
	LDrawStepGroupPlan *alone = [self planByStartingPageAtStep:step];

	// The steps after it start the page after.
	if (step + 1 < alone.stepCount && [alone pageOfStep:step + 1] == [alone pageOfStep:step]) {
		alone = [alone planByStartingPageAtStep:step + 1];
	}

	return alone;

}//end planByGivingOwnPageToStep:


//========== stepStartsColumn: =================================================
- (BOOL) stepStartsColumn:(NSUInteger)step
{
	NSUInteger page		= [self pageOfStep:step];
	NSUInteger column	= 0;
	NSUInteger offset	= 0;

	if (page == NSNotFound) {
		return NO;
	}
	[self getColumn:&column offset:&offset ofStep:step onPage:page];

	return (offset == 0);

}//end stepStartsColumn:


//========== planByTogglingColumnAtStep: =======================================
- (instancetype) planByTogglingColumnAtStep:(NSUInteger)step
{
	NSUInteger page		= [self pageOfStep:step];
	NSUInteger column	= 0;
	NSUInteger offset	= 0;

	if (page == NSNotFound) {
		return self;
	}
	[self getColumn:&column offset:&offset ofStep:step onPage:page];

	NSMutableArray<NSNumber *>	*columns	= [self.pages[page] mutableCopy];
	NSUInteger					 size		= columns[column].unsignedIntegerValue;

	if (offset > 0) {
		columns[column] = @(offset);
		[columns insertObject:@(size - offset) atIndex:column + 1];
	}
	else if (column > 0) {
		columns[column - 1] = @(columns[column - 1].unsignedIntegerValue + size);
		[columns removeObjectAtIndex:column];
	}
	else {
		return self;
	}

	return [self planByReplacingPage:page withPages:@[columns]];

}//end planByTogglingColumnAtStep:


// MARK: - FILLING -


//---------- columns:fitForSlots:measures: ---------------------------[static]--
///
/// @abstract	Whether steps of these sizes fit a page in these columns.
///
/// @discussion	Measured as the layout places them: a step is as tall as the
/// 			taller of its list and its assembly, and a column as wide as
/// 			its widest list and its widest assembly.
///
//------------------------------------------------------------------------------
+ (BOOL) columns:(NSArray<NSNumber *> *)columns
	 fitForSlots:(NSArray<LDrawStepGroupSlot *> *)slots
		measures:(LDrawStepGroupMeasures)measures
{
	double		width	= 0.0;
	NSUInteger	next	= 0;

	for (NSNumber *column in columns) {
		double		height	= 0.0;
		double		list	= 0.0;
		double		block	= 0.0;
		NSUInteger	count	= column.unsignedIntegerValue;

		if (next + count > slots.count) {
			return NO;
		}
		for (NSUInteger index = next; index < next + count; index++) {
			LDrawStepGroupSlot *slot = slots[index];

			height	+= MAX(slot.listSize.height, slot.blockSize.height) + ((index > next) ? measures.rowGap : 0.0);
			list	= MAX(list, slot.listSize.width);
			block	= MAX(block, slot.blockSize.width);
		}
		if (height > V2BoxHeight(measures.box) + 0.5) {
			return NO;
		}

		width	+= block + ((list > 0.0) ? list + measures.listGap : 0.0);
		next	+= count;
	}

	if (columns.count > 1) {
		width += (double)(columns.count - 1) * (2.0 * measures.separatorMargin + measures.separatorThickness);
	}

	return (width <= V2BoxWidth(measures.box) + 0.5);

}//end columns:fitForSlots:measures:


//---------- columnsHoldingSlots:measures:maximumColumns: ------------[static]--
///
/// @abstract	The columns that hold these steps on one page, or nil when
/// 			they do not fit. Each column takes steps until it is full.
///
//------------------------------------------------------------------------------
+ (nullable NSArray<NSNumber *> *) columnsHoldingSlots:(NSArray<LDrawStepGroupSlot *> *)slots
											  measures:(LDrawStepGroupMeasures)measures
										maximumColumns:(NSUInteger)maximumColumns
{
	NSMutableArray<NSNumber *>	*columns	= [NSMutableArray array];
	double						 height		= 0.0;
	NSUInteger					 count		= 0;

	for (LDrawStepGroupSlot *slot in slots) {
		double tall = MAX(slot.listSize.height, slot.blockSize.height);

		if (count > 0 && height + measures.rowGap + tall > V2BoxHeight(measures.box) + 0.5) {
			[columns addObject:@(count)];
			height	= 0.0;
			count	= 0;
		}

		height	+= tall + ((count > 0) ? measures.rowGap : 0.0);
		count	+= 1;
	}
	if (count > 0) {
		[columns addObject:@(count)];
	}

	if (columns.count > MAX(1, maximumColumns) || [self columns:columns fitForSlots:slots measures:measures] == NO) {
		return nil;
	}

	return columns;

}//end columnsHoldingSlots:measures:maximumColumns:


//---------- planFillingPagesWithSlots:measures:maximumColumns: ------[static]--
///
/// @abstract	The pages that hold as many steps as fit, in order.
///
/// @discussion	A page takes the next step while all its steps still fit. A
/// 			step too big for a page gets one to itself.
///
//------------------------------------------------------------------------------
+ (instancetype) planFillingPagesWithSlots:(NSArray<LDrawStepGroupSlot *> *)slots
								  measures:(LDrawStepGroupMeasures)measures
							maximumColumns:(NSUInteger)maximumColumns
{
	NSMutableArray<NSArray<NSNumber *> *>	*pages	= [NSMutableArray array];
	NSUInteger								 first	= 0;

	while (first < slots.count) {
		NSArray<NSNumber *>	*columns	= @[@1];
		NSUInteger			 count		= 1;

		while (first + count < slots.count) {
			NSArray<LDrawStepGroupSlot *>	*trying	= [slots subarrayWithRange:NSMakeRange(first, count + 1)];
			NSArray<NSNumber *>				*fitting = [self columnsHoldingSlots:trying
																		measures:measures
																  maximumColumns:maximumColumns];
			if (fitting == nil) {
				break;
			}
			columns	= fitting;
			count	+= 1;
		}

		[pages addObject:columns];
		first += count;
	}

	return [self planWithPages:pages];

}//end planFillingPagesWithSlots:measures:maximumColumns:


//========== planByFillingSinglePagesWithSlots:measures:maximumColumns: ========
///
/// @abstract	Fills each run of pages that hold one step, and keeps the pages
/// 			that hold more as they are.
///
//==============================================================================
- (instancetype) planByFillingSinglePagesWithSlots:(NSArray<LDrawStepGroupSlot *> *)slots
										  measures:(LDrawStepGroupMeasures)measures
									maximumColumns:(NSUInteger)maximumColumns
{
	if (slots.count != self.stepCount) {
		return self;
	}

	NSMutableArray<NSArray<NSNumber *> *>	*pages	= [NSMutableArray array];
	NSUInteger								 step	= 0;
	NSUInteger								 page	= 0;

	while (page < self.pages.count) {
		NSUInteger count = [self stepCountOfPage:page];

		if (count > 1) {
			[pages addObject:self.pages[page]];
			step += count;
			page += 1;
			continue;
		}

		NSUInteger run = 0;

		while (page + run < self.pages.count && [self stepCountOfPage:page + run] == 1) {
			run += 1;
		}

		LDrawStepGroupPlan *filled = [[self class] planFillingPagesWithSlots:[slots subarrayWithRange:
																			  NSMakeRange(step, run)]
																	measures:measures
															  maximumColumns:maximumColumns];
		[pages addObjectsFromArray:filled.pages];

		step += run;
		page += run;
	}

	return [self planWithPages:pages];

}//end planByFillingSinglePagesWithSlots:measures:maximumColumns:

@end

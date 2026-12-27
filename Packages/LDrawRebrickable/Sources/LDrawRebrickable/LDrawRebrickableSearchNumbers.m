//==============================================================================
//
//  File:       LDrawRebrickableSearchNumbers.m
//  Package:    LDrawRebrickable
//
//  Purpose:    Reads every BrickLink and LEGO number of parts and colors from
//              Rebrickable's downloads.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <LDrawRebrickable/LDrawRebrickableSearchNumbers.h>

#import <LDrawInventory/LDrawInventoryJSON.h>
#import <LDrawInventory/LDrawSearchNumbers.h>
#import <LDrawRebrickable/LDrawRebrickableCSVReader.h>
#import <LDrawRebrickable/LDrawRebrickableDownloads.h>

static NSString * const BrickLinkSystem	= @"BL";
static NSString * const LEGOSystem		= @"LE";
static NSString * const TrueText		= @"True";


//========== AddNumber =========================================================
///
/// @abstract	Adds a number to the key's list, once. A marked one goes first.
///
//==============================================================================
static void AddNumber(NSMutableDictionary *lists, id key, NSString *number, BOOL marked)
{
	NSMutableArray *list = lists[key];

	if (list == nil) {
		list = [NSMutableArray array];
		lists[key] = list;
	}
	if (marked) {
		[list removeObject:number];
		[list insertObject:number atIndex:0];
	} else if ([list containsObject:number] == NO) {
		[list addObject:number];
	}
}


@implementation LDrawRebrickableSearchNumbers


// MARK: - FILES -


//---------- fileNames -----------------------------------------------[static]--
//------------------------------------------------------------------------------
+ (NSArray<NSString *> *) fileNames
{
	return @[@"part_mappings", @"color_mappings", @"elements"];
}


//---------- stampOfDownloads: ---------------------------------------[static]--
//------------------------------------------------------------------------------
+ (NSString *) stampOfDownloads:(LDrawRebrickableDownloads *)downloads
{
	NSMutableArray *dates = [NSMutableArray array];

	for (NSString *name in [self fileNames]) {
		NSDate *date = [downloads dataDateForFileNamed:name];

		[dates addObject:(date != nil) ? LDrawJSONStringFromDate(date) : @"?"];
	}
	return [dates componentsJoinedByString:@" "];
}


// MARK: - READING -


//---------- searchNumbersFromDownloads:error: -----------------------[static]--
//------------------------------------------------------------------------------
+ (LDrawSearchNumbers *) searchNumbersFromDownloads:(LDrawRebrickableDownloads *)downloads error:(NSError **)error
{
	NSMutableDictionary *bricklink	= [NSMutableDictionary dictionary];
	NSMutableDictionary *designs	= [NSMutableDictionary dictionary];
	NSMutableDictionary *colors		= [NSMutableDictionary dictionary];
	NSMutableDictionary *elements	= [NSMutableDictionary dictionary];

	if ([self readMappingsFromFile:@"part_mappings" key:@"part_num" downloads:downloads error:error
							 block:^(NSString *part, NSString *system, NSString *number, BOOL marked) {
			if ([system isEqualToString:BrickLinkSystem])
				AddNumber(bricklink, part, number, marked);
			else if ([system isEqualToString:LEGOSystem])
				AddNumber(designs, part, number, marked);
		}] == NO)
		return nil;

	if ([self readMappingsFromFile:@"color_mappings" key:@"id" downloads:downloads error:error
							 block:^(NSString *color, NSString *system, NSString *number, BOOL marked) {
			NSInteger colorID = LDrawJSONInteger(color, -1);

			if ([system isEqualToString:LEGOSystem] && colorID >= 0)
				AddNumber(colors, @(colorID), number, marked);
		}] == NO)
		return nil;

	if ([self readElementsFromDownloads:downloads into:elements designs:designs error:error] == NO)
		return nil;

	return [[LDrawSearchNumbers alloc] initWithBrickLinkNumbers:bricklink
												  designNumbers:designs
											   legoColorNumbers:colors
													   elements:elements
														  stamp:[self stampOfDownloads:downloads]];
}


//---------- readMappingsFromFile:key:downloads:error:block: ---------[static]--
///
/// @abstract	Runs the block with each row of a mapping file, those with an
/// 			empty number left out.
///
//------------------------------------------------------------------------------
+ (BOOL) readMappingsFromFile:(NSString *)fileName
						  key:(NSString *)keyColumn
					downloads:(LDrawRebrickableDownloads *)downloads
						error:(NSError **)error
						block:(void (^)(NSString *key, NSString *system, NSString *number, BOOL marked))block
{
	NSURL						*url		= [downloads localURLForFileNamed:fileName];
	LDrawRebrickableCSVReader	*reader		= [[LDrawRebrickableCSVReader alloc] initWithURL:url error:error];
	NSArray						*columns	= [reader indexesOfColumns:@[keyColumn, @"ext_system", @"ext_id",
																		 @"is_export_id"]
																 error:error];
	NSUInteger					 last		= [LDrawRebrickableCSVReader lastIndexOfColumns:columns];
	NSUInteger					 key		= [columns[0] unsignedIntegerValue];
	NSUInteger					 system		= [columns[1] unsignedIntegerValue];
	NSUInteger					 number		= [columns[2] unsignedIntegerValue];
	NSUInteger					 export		= [columns[3] unsignedIntegerValue];

	if (columns == nil)
		return NO;

	return [reader enumerateRowsUsingBlock:^(NSArray<NSString *> *fields, BOOL *stop) {
		if ([fields count] <= last || [fields[key] length] == 0 || [fields[number] length] == 0)
			return;
		block(fields[key], fields[system], fields[number], [fields[export] isEqualToString:TrueText]);
	} error:error];

}//end readMappingsFromFile:key:downloads:error:block:


//---------- readElementsFromDownloads:into:designs:error: -----------[static]--
///
/// @abstract	Every element with its part and color, and the design numbers
/// 			the elements have.
///
//------------------------------------------------------------------------------
+ (BOOL) readElementsFromDownloads:(LDrawRebrickableDownloads *)downloads
							  into:(NSMutableDictionary<NSString *, NSString *> *)elements
						   designs:(NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *)designs
							 error:(NSError **)error
{
	NSURL						*url		= [downloads localURLForFileNamed:@"elements"];
	LDrawRebrickableCSVReader	*reader		= [[LDrawRebrickableCSVReader alloc] initWithURL:url error:error];
	NSArray						*columns	= [reader indexesOfColumns:@[@"element_id", @"part_num", @"color_id",
																		 @"design_id"]
																 error:error];
	NSUInteger					 last		= [LDrawRebrickableCSVReader lastIndexOfColumns:columns];
	NSUInteger					 element	= [columns[0] unsignedIntegerValue];
	NSUInteger					 part		= [columns[1] unsignedIntegerValue];
	NSUInteger					 color		= [columns[2] unsignedIntegerValue];
	NSUInteger					 design		= [columns[3] unsignedIntegerValue];

	if (columns == nil)
		return NO;

	return [reader enumerateRowsUsingBlock:^(NSArray<NSString *> *fields, BOOL *stop) {
		if ([fields count] <= last || [fields[element] length] == 0 || [fields[part] length] == 0)
			return;
		if (LDrawJSONInteger(fields[color], -1) >= 0)
			elements[fields[element]] = [NSString stringWithFormat:@"%@ %@", fields[part], fields[color]];
		if ([fields[design] length] > 0)
			AddNumber(designs, fields[part], fields[design], NO);
	} error:error];

}//end readElementsFromDownloads:into:designs:error:

@end

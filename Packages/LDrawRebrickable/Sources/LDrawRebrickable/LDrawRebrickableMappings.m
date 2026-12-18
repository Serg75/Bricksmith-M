//==============================================================================
//
//  File:       LDrawRebrickableMappings.m
//  Package:    LDrawRebrickable
//
//  Purpose:    Reads Rebrickable's mapping downloads into the numbers shops
//              use.
//
//  Created by Sergey Slobodenyuk on 2026-12-18.
//
//==============================================================================

#import <LDrawRebrickable/LDrawRebrickableMappings.h>

#import <LDrawInventory/LDrawExportNumbers.h>
#import <LDrawInventory/LDrawInventoryJSON.h>
#import <LDrawRebrickable/LDrawRebrickableCSVReader.h>
#import <LDrawRebrickable/LDrawRebrickableDownloads.h>

static NSString * const BrickLinkSystem	= @"BL";
static NSString * const TrueText		= @"True";


//========== CompareNumbers ====================================================
///
/// @abstract	Compares ids as people read them, so "99" comes before "100".
///
//==============================================================================
static NSComparisonResult CompareNumbers(NSString *first, NSString *second)
{
	return [first compare:second options:NSNumericSearch | NSCaseInsensitiveSearch];
}


//========== KeepBest ==========================================================
///
/// @abstract	Keeps the candidate in `best` when it is marked, or when neither
/// 			is marked and it is lower.
///
/// @discussion	`best` maps a key to @[number, marked].
///
//==============================================================================
static void KeepBest(NSMutableDictionary *best, id key, NSString *number, BOOL marked)
{
	NSArray	*current		= best[key];
	BOOL	 currentMarked	= [current[1] boolValue];

	if (	current == nil
		||	(marked && currentMarked == NO)
		||	(marked == currentMarked && CompareNumbers(number, current[0]) == NSOrderedAscending) )
	{
		best[key] = @[number, @(marked)];
	}
}


//========== FirstNumbers ======================================================
//==============================================================================
static NSDictionary *FirstNumbers(NSDictionary *best)
{
	NSMutableDictionary *numbers = [NSMutableDictionary dictionaryWithCapacity:[best count]];

	[best enumerateKeysAndObjectsUsingBlock:^(id key, NSArray *candidate, BOOL *stop) {
		numbers[key] = candidate[0];
	}];
	return numbers;
}


//========== ColorName =========================================================
///
/// @abstract	The first name in `ext_descr`, which Rebrickable writes as a
/// 			JSON list such as ["Light Bluish Gray"].
///
//==============================================================================
static NSString *ColorName(NSString *description)
{
	NSData	*data	= [description dataUsingEncoding:NSUTF8StringEncoding];
	id		 list	= (data != nil) ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
	NSString *name	= LDrawJSONString([LDrawJSONArray(list) firstObject]);

	if (name == nil && [description length] > 0 && [description hasPrefix:@"["] == NO)
		name = description;
	return name;
}


@interface LDrawRebrickableMappings ()

@property (nonatomic, readwrite) LDrawExportNumbers *exportNumbers;

@end


@implementation LDrawRebrickableMappings


// MARK: - READING -


//---------- mappingsFromDownloads:error: ----------------------------[static]--
//------------------------------------------------------------------------------
+ (instancetype) mappingsFromDownloads:(LDrawRebrickableDownloads *)downloads error:(NSError **)error
{
	LDrawRebrickableMappings	*mappings	= [[self alloc] init];
	NSDictionary				*parts		= nil;
	NSDictionary				*colors		= nil;
	NSDictionary				*names		= nil;
	NSDictionary				*elements	= nil;

	if ([self readPartsFromDownloads:downloads bricklink:&parts error:error] == NO)
		return nil;
	if ([self readColorsFromDownloads:downloads bricklink:&colors names:&names error:error] == NO)
		return nil;
	elements = [self readElementsFromDownloads:downloads error:error];
	if (elements == nil)
		return nil;

	mappings.exportNumbers = [[LDrawExportNumbers alloc]
							  initWithBrickLinkParts:parts
									 bricklinkColors:colors
								 bricklinkColorNames:names
											elements:elements
												date:[downloads dataDateForFileNamed:@"part_mappings"]];
	return mappings;

}//end mappingsFromDownloads:error:


//---------- readPartsFromDownloads:bricklink:error: -----------------[static]--
///
/// @abstract	BrickLink's number for each part.
///
//------------------------------------------------------------------------------
+ (BOOL) readPartsFromDownloads:(LDrawRebrickableDownloads *)downloads
					  bricklink:(NSDictionary **)bricklinkOut
						  error:(NSError **)error
{
	NSURL						*url		= [downloads localURLForFileNamed:@"part_mappings"];
	LDrawRebrickableCSVReader	*reader		= [[LDrawRebrickableCSVReader alloc] initWithURL:url error:error];
	NSArray						*columns	= [reader indexesOfColumns:@[@"part_num", @"ext_system", @"ext_id",
																		 @"is_export_id"]
																 error:error];
	NSUInteger					 last		= [LDrawRebrickableCSVReader lastIndexOfColumns:columns];
	NSUInteger					 part		= [columns[0] unsignedIntegerValue];
	NSUInteger					 system		= [columns[1] unsignedIntegerValue];
	NSUInteger					 number		= [columns[2] unsignedIntegerValue];
	NSUInteger					 export		= [columns[3] unsignedIntegerValue];
	NSMutableDictionary			*bricklink	= [NSMutableDictionary dictionary];

	if (columns == nil)
		return NO;

	if ([reader enumerateRowsUsingBlock:^(NSArray<NSString *> *fields, BOOL *stop) {
			if (	[fields count] <= last
				||	[fields[system] isEqualToString:BrickLinkSystem] == NO
				||	[fields[part] length] == 0
				||	[fields[number] length] == 0 )
				return;
			KeepBest(bricklink, fields[part], fields[number], [fields[export] isEqualToString:TrueText]);
		} error:error] == NO)
		return NO;

	*bricklinkOut = FirstNumbers(bricklink);
	return YES;

}//end readPartsFromDownloads:bricklink:error:


//---------- readColorsFromDownloads:bricklink:names:error: ----------[static]--
//------------------------------------------------------------------------------
+ (BOOL) readColorsFromDownloads:(LDrawRebrickableDownloads *)downloads
					   bricklink:(NSDictionary **)bricklinkOut
						   names:(NSDictionary **)namesOut
						   error:(NSError **)error
{
	NSURL						*url		= [downloads localURLForFileNamed:@"color_mappings"];
	LDrawRebrickableCSVReader	*reader		= [[LDrawRebrickableCSVReader alloc] initWithURL:url error:error];
	NSArray						*columns	= [reader indexesOfColumns:@[@"id", @"ext_system", @"ext_id",
																		 @"is_export_id"]
																 error:error];
	NSUInteger					 last		= [LDrawRebrickableCSVReader lastIndexOfColumns:columns];
	NSUInteger					 color		= [columns[0] unsignedIntegerValue];
	NSUInteger					 system		= [columns[1] unsignedIntegerValue];
	NSUInteger					 number		= [columns[2] unsignedIntegerValue];
	NSUInteger					 export		= [columns[3] unsignedIntegerValue];
	NSUInteger					 descr		= [reader indexOfColumn:@"ext_descr"];
	NSMutableDictionary			*best		= [NSMutableDictionary dictionary];
	NSMutableDictionary			*names		= [NSMutableDictionary dictionary];	// BrickLink id → name
	NSMutableDictionary			*colors		= [NSMutableDictionary dictionary];
	NSMutableDictionary			*colorNames	= [NSMutableDictionary dictionary];

	if (columns == nil)
		return NO;

	if ([reader enumerateRowsUsingBlock:^(NSArray<NSString *> *fields, BOOL *stop) {
			NSInteger colorID	= 0;
			NSInteger linked	= 0;

			if ([fields count] <= last || [fields[system] isEqualToString:BrickLinkSystem] == NO)
				return;
			colorID	= LDrawJSONInteger(fields[color], LDrawExportColorNone);
			linked	= LDrawJSONInteger(fields[number], LDrawExportColorNone);
			if (colorID < 0 || linked < 0)
				return;

			KeepBest(best, @(colorID), fields[number], [fields[export] isEqualToString:TrueText]);
			if (descr < [fields count] && names[@(linked)] == nil && ColorName(fields[descr]) != nil)
				names[@(linked)] = ColorName(fields[descr]);
		} error:error] == NO)
		return NO;

	[best enumerateKeysAndObjectsUsingBlock:^(NSNumber *colorID, NSArray *candidate, BOOL *stop) {
		NSNumber *linked = @([candidate[0] integerValue]);

		colors[colorID] = linked;
		if (names[linked] != nil)
			colorNames[colorID] = names[linked];
	}];

	*bricklinkOut	= colors;
	*namesOut		= colorNames;
	return YES;

}//end readColorsFromDownloads:bricklink:names:error:


//---------- readElementsFromDownloads:error: ------------------------[static]--
///
/// @abstract	The highest element of each part and color.
///
//------------------------------------------------------------------------------
+ (NSDictionary *) readElementsFromDownloads:(LDrawRebrickableDownloads *)downloads error:(NSError **)error
{
	NSURL						*url		= [downloads localURLForFileNamed:@"elements"];
	LDrawRebrickableCSVReader	*reader		= [[LDrawRebrickableCSVReader alloc] initWithURL:url error:error];
	NSArray						*columns	= [reader indexesOfColumns:@[@"element_id", @"part_num", @"color_id"]
																 error:error];
	NSUInteger					 last		= [LDrawRebrickableCSVReader lastIndexOfColumns:columns];
	NSUInteger					 element	= [columns[0] unsignedIntegerValue];
	NSUInteger					 part		= [columns[1] unsignedIntegerValue];
	NSUInteger					 color		= [columns[2] unsignedIntegerValue];
	NSMutableDictionary			*elements	= [NSMutableDictionary dictionary];

	if (columns == nil)
		return nil;

	if ([reader enumerateRowsUsingBlock:^(NSArray<NSString *> *fields, BOOL *stop) {
			NSInteger				 colorID	= 0;
			NSMutableDictionary		*byColor	= nil;
			NSString				*current	= nil;

			if ([fields count] <= last || [fields[element] length] == 0 || [fields[part] length] == 0)
				return;
			colorID = LDrawJSONInteger(fields[color], LDrawExportColorNone);
			if (colorID < 0)
				return;

			byColor = elements[fields[part]];
			if (byColor == nil)
			{
				byColor = [NSMutableDictionary dictionary];
				elements[fields[part]] = byColor;
			}
			current = byColor[@(colorID)];
			if (current == nil || CompareNumbers(fields[element], current) == NSOrderedDescending)
				byColor[@(colorID)] = fields[element];
		} error:error] == NO)
		return nil;

	return elements;

}//end readElementsFromDownloads:error:

@end

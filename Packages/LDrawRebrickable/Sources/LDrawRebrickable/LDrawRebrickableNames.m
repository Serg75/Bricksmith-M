//==============================================================================
//
//  File:       LDrawRebrickableNames.m
//  Package:    LDrawRebrickable
//
//  Purpose:    Reads the names of parts and colors, and LEGO's design numbers,
//              from Rebrickable's downloads.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <LDrawRebrickable/LDrawRebrickableNames.h>

#import <LDrawInventory/LDrawCatalogNames.h>
#import <LDrawInventory/LDrawInventoryJSON.h>
#import <LDrawRebrickable/LDrawRebrickableCSVReader.h>
#import <LDrawRebrickable/LDrawRebrickableDownloads.h>

static NSString * const LEGOSystem	= @"LE";
static NSString * const TrueText	= @"True";


//========== InTitleCase =======================================================
///
/// @abstract	The name with a capital at the start of each word but "with" and
/// 			its short forms. Rebrickable has both "Bright red" and
/// 			"Earth Green".
///
//==============================================================================
static NSString *InTitleCase(NSString *name)
{
	NSMutableArray<NSString *> *words = [NSMutableArray array];

	for (NSString *word in [name componentsSeparatedByString:@" "]) {
		if ([word length] == 0 || [@[@"with", @"w.", @"w/"] containsObject:[word lowercaseString]]) {
			[words addObject:[word lowercaseString]];
		} else {
			[words addObject:[[[word substringToIndex:1] uppercaseString]
							  stringByAppendingString:[word substringFromIndex:1]]];
		}
	}
	return [words componentsJoinedByString:@" "];
}


//========== NameInWords =======================================================
///
/// @abstract	The first name with small letters in `ext_descr`, which
/// 			Rebrickable writes as a JSON list such as ["Bright red",
/// 			"BR.RED"]. Nil when there is none.
///
//==============================================================================
static NSString *NameInWords(NSString *description)
{
	NSData	*data	= [description dataUsingEncoding:NSUTF8StringEncoding];
	id		 list	= (data != nil) ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;

	for (id entry in LDrawJSONArray(list)) {
		NSString *name = LDrawJSONString(entry);

		if ([name rangeOfCharacterFromSet:[NSCharacterSet lowercaseLetterCharacterSet]].location != NSNotFound)
			return InTitleCase(name);
	}
	return nil;
}


@implementation LDrawRebrickableNames


// MARK: - FILES -


//---------- fileNames -----------------------------------------------[static]--
//------------------------------------------------------------------------------
+ (NSArray<NSString *> *) fileNames
{
	return @[@"parts", @"colors", @"color_mappings", @"elements"];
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


//---------- catalogNamesFromDownloads:error: ------------------------[static]--
//------------------------------------------------------------------------------
+ (LDrawCatalogNames *) catalogNamesFromDownloads:(LDrawRebrickableDownloads *)downloads error:(NSError **)error
{
	NSDictionary *partNames		= [self readNamesFromFile:@"parts" key:@"part_num" downloads:downloads error:error];
	NSDictionary *colorsByID	= nil;
	NSDictionary *legoColors	= nil;
	NSDictionary *designs		= nil;

	if (partNames == nil)
		return nil;
	colorsByID = [self readNamesFromFile:@"colors" key:@"id" downloads:downloads error:error];
	if (colorsByID == nil)
		return nil;
	legoColors = [self readLEGOColorNamesFromDownloads:downloads error:error];
	if (legoColors == nil)
		return nil;
	designs = [self readDesignNumbersFromDownloads:downloads error:error];
	if (designs == nil)
		return nil;

	NSMutableDictionary *colorNames = [NSMutableDictionary dictionary];

	[colorsByID enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *name, BOOL *stop) {
		NSInteger colorID = LDrawJSONInteger(key, -1);

		if (colorID >= 0)
			colorNames[@(colorID)] = name;
	}];
	return [[LDrawCatalogNames alloc] initWithPartNames:partNames
										  designNumbers:designs
											 colorNames:colorNames
										 legoColorNames:legoColors
												  stamp:[self stampOfDownloads:downloads]];
}


//---------- readNamesFromFile:key:downloads:error: ------------------[static]--
///
/// @abstract	The file's `name` column by its key column.
///
//------------------------------------------------------------------------------
+ (NSDictionary<NSString *, NSString *> *) readNamesFromFile:(NSString *)fileName
														 key:(NSString *)keyColumn
												   downloads:(LDrawRebrickableDownloads *)downloads
													   error:(NSError **)error
{
	NSURL						*url		= [downloads localURLForFileNamed:fileName];
	LDrawRebrickableCSVReader	*reader		= [[LDrawRebrickableCSVReader alloc] initWithURL:url error:error];
	NSArray						*columns	= [reader indexesOfColumns:@[keyColumn, @"name"] error:error];
	NSUInteger					 last		= [LDrawRebrickableCSVReader lastIndexOfColumns:columns];
	NSUInteger					 key		= [columns[0] unsignedIntegerValue];
	NSUInteger					 name		= [columns[1] unsignedIntegerValue];
	NSMutableDictionary			*names		= [NSMutableDictionary dictionary];

	if (columns == nil)
		return nil;

	if ([reader enumerateRowsUsingBlock:^(NSArray<NSString *> *fields, BOOL *stop) {
			if ([fields count] <= last || [fields[key] length] == 0 || [fields[name] length] == 0)
				return;
			names[fields[key]] = fields[name];
		} error:error] == NO)
		return nil;

	return names;
}


//---------- readLEGOColorNamesFromDownloads:error: ------------------[static]--
//------------------------------------------------------------------------------
+ (NSDictionary<NSNumber *, NSString *> *) readLEGOColorNamesFromDownloads:(LDrawRebrickableDownloads *)downloads
																	 error:(NSError **)error
{
	NSURL						*url		= [downloads localURLForFileNamed:@"color_mappings"];
	LDrawRebrickableCSVReader	*reader		= [[LDrawRebrickableCSVReader alloc] initWithURL:url error:error];
	NSArray						*columns	= [reader indexesOfColumns:@[@"id", @"ext_system", @"ext_id",
																		 @"is_export_id", @"ext_descr"]
																 error:error];
	NSUInteger					 last		= [LDrawRebrickableCSVReader lastIndexOfColumns:columns];
	NSUInteger					 color		= [columns[0] unsignedIntegerValue];
	NSUInteger					 system		= [columns[1] unsignedIntegerValue];
	NSUInteger					 number		= [columns[2] unsignedIntegerValue];
	NSUInteger					 export		= [columns[3] unsignedIntegerValue];
	NSUInteger					 descr		= [columns[4] unsignedIntegerValue];
	NSMutableDictionary			*names		= [NSMutableDictionary dictionary];
	NSMutableDictionary			*ranks		= [NSMutableDictionary dictionary];	// lower is better

	if (columns == nil)
		return nil;

	if ([reader enumerateRowsUsingBlock:^(NSArray<NSString *> *fields, BOOL *stop) {
			NSInteger	 colorID	= 0;
			NSInteger	 legoID		= 0;
			NSInteger	 rank		= 0;
			NSString	*name		= nil;

			if ([fields count] <= last || [fields[system] isEqualToString:LEGOSystem] == NO)
				return;
			colorID	= LDrawJSONInteger(fields[color], -1);
			legoID	= LDrawJSONInteger(fields[number], -1);
			name	= NameInWords(fields[descr]);
			if (colorID < 0 || legoID < 0 || name == nil)
				return;

			rank = legoID + ([fields[export] isEqualToString:TrueText] ? 0 : 1000000);
			if (ranks[@(colorID)] == nil || rank < [ranks[@(colorID)] integerValue]) {
				ranks[@(colorID)] = @(rank);
				names[@(colorID)] = name;
			}
		} error:error] == NO)
		return nil;

	return names;

}//end readLEGOColorNamesFromDownloads:error:


//---------- readDesignNumbersFromDownloads:error: -------------------[static]--
///
/// @abstract	The design number of each part's highest element that has one.
///
//------------------------------------------------------------------------------
+ (NSDictionary<NSString *, NSString *> *) readDesignNumbersFromDownloads:(LDrawRebrickableDownloads *)downloads
																	error:(NSError **)error
{
	NSURL						*url		= [downloads localURLForFileNamed:@"elements"];
	LDrawRebrickableCSVReader	*reader		= [[LDrawRebrickableCSVReader alloc] initWithURL:url error:error];
	NSArray						*columns	= [reader indexesOfColumns:@[@"element_id", @"part_num", @"design_id"]
																 error:error];
	NSUInteger					 last		= [LDrawRebrickableCSVReader lastIndexOfColumns:columns];
	NSUInteger					 element	= [columns[0] unsignedIntegerValue];
	NSUInteger					 part		= [columns[1] unsignedIntegerValue];
	NSUInteger					 design		= [columns[2] unsignedIntegerValue];
	NSMutableDictionary			*designs	= [NSMutableDictionary dictionary];
	NSMutableDictionary			*newest		= [NSMutableDictionary dictionary];

	if (columns == nil)
		return nil;

	if ([reader enumerateRowsUsingBlock:^(NSArray<NSString *> *fields, BOOL *stop) {
			NSNumber *elementID = nil;

			if ([fields count] <= last || [fields[part] length] == 0 || [fields[design] length] == 0)
				return;
			elementID = @([fields[element] longLongValue]);
			if (newest[fields[part]] == nil || [elementID compare:newest[fields[part]]] == NSOrderedDescending) {
				newest[fields[part]]	= elementID;
				designs[fields[part]]	= fields[design];
			}
		} error:error] == NO)
		return nil;

	return designs;
}

@end

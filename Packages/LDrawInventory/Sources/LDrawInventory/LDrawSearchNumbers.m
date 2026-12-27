//==============================================================================
//
//  File:       LDrawSearchNumbers.m
//  Package:    LDrawInventory
//
//  Purpose:    Every number BrickLink and LEGO have for Rebrickable's parts.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <LDrawInventory/LDrawSearchNumbers.h>

#import <LDrawInventory/LDrawInventoryJSON.h>

static NSString * const VersionKey			= @"version";
static NSString * const StampKey			= @"stamp";
static NSString * const BrickLinkKey		= @"bricklinkNumbers";
static NSString * const DesignsKey			= @"designNumbers";
static NSString * const LEGOColorsKey		= @"legoColorNumbers";
static NSString * const ElementsKey			= @"elements";


//========== JoinedLists =======================================================
///
/// @abstract	Each list as one text with spaces, which numbers never have. It
/// 			takes less room, in memory and in the file.
///
//==============================================================================
static NSDictionary *JoinedLists(NSDictionary<id, NSArray<NSString *> *> *lists)
{
	NSMutableDictionary *joined = [NSMutableDictionary dictionaryWithCapacity:[lists count]];

	[lists enumerateKeysAndObjectsUsingBlock:^(id key, NSArray<NSString *> *list, BOOL *stop) {
		if ([list count] > 0)
			joined[key] = [list componentsJoinedByString:@" "];
	}];
	return joined;
}


//========== ReadTexts =========================================================
///
/// @abstract	The entries of a JSON dictionary whose values are texts.
///
//==============================================================================
static NSDictionary<NSString *, NSString *> *ReadTexts(id object)
{
	NSDictionary		*texts	= LDrawJSONDictionary(object);
	NSMutableDictionary	*read	= [NSMutableDictionary dictionaryWithCapacity:[texts count]];

	[texts enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *stop) {
		if (LDrawJSONString(key) != nil && [LDrawJSONString(value) length] > 0)
			read[key] = value;
	}];
	return read;
}


@implementation LDrawSearchNumbers
{
	NSDictionary<NSString *, NSString *>	*bricklinkNumbers;	// numbers with spaces between them
	NSDictionary<NSString *, NSString *>	*designNumbers;
	NSDictionary<NSString *, NSString *>	*legoColorNumbers;	// by color id as text, as JSON has it
	NSDictionary<NSString *, NSString *>	*elements;
}


// MARK: - INITIALIZATION -


//========== initWithBrickLinkNumbers:... ======================================
//==============================================================================
- (instancetype) initWithBrickLinkNumbers:(NSDictionary<NSString *, NSArray<NSString *> *> *)bricklink
							designNumbers:(NSDictionary<NSString *, NSArray<NSString *> *> *)designs
						 legoColorNumbers:(NSDictionary<NSNumber *, NSArray<NSString *> *> *)legoColors
								 elements:(NSDictionary<NSString *, NSString *> *)elementParts
									stamp:(NSString *)stamp
{
	self = [super init];
	if (self) {
		NSMutableDictionary *colors = [NSMutableDictionary dictionaryWithCapacity:[legoColors count]];

		[legoColors enumerateKeysAndObjectsUsingBlock:^(NSNumber *colorID, NSArray *list, BOOL *stop) {
			colors[[colorID stringValue]] = list;
		}];
		self->bricklinkNumbers	= JoinedLists(bricklink);
		self->designNumbers		= JoinedLists(designs);
		self->legoColorNumbers	= JoinedLists(colors);
		self->elements			= [elementParts copy];
		self->_stamp			= [stamp copy];
	}
	return self;
}


//---------- searchNumbersWithDictionary: ----------------------------[static]--
//------------------------------------------------------------------------------
+ (instancetype) searchNumbersWithDictionary:(NSDictionary<NSString *, id> *)dictionary
{
	LDrawSearchNumbers *numbers = nil;

	if (LDrawJSONDictionary(dictionary[ElementsKey]) == nil)
		return nil;

	numbers = [[self alloc] initWithBrickLinkNumbers:@{} designNumbers:@{} legoColorNumbers:@{}
											elements:ReadTexts(dictionary[ElementsKey])
											   stamp:LDrawJSONString(dictionary[StampKey])];
	numbers->bricklinkNumbers	= ReadTexts(dictionary[BrickLinkKey]);
	numbers->designNumbers		= ReadTexts(dictionary[DesignsKey]);
	numbers->legoColorNumbers	= ReadTexts(dictionary[LEGOColorsKey]);
	return numbers;
}


// MARK: - ACCESSORS -


//========== elementCount ======================================================
//==============================================================================
- (NSUInteger) elementCount
{
	return [self->elements count];
}


//========== bricklinkNumbersForPartNumber: ====================================
//==============================================================================
- (NSArray<NSString *> *) bricklinkNumbersForPartNumber:(NSString *)partNumber
{
	return [self->bricklinkNumbers[partNumber] componentsSeparatedByString:@" "] ?: @[];
}


//========== designNumbersForPartNumber: =======================================
//==============================================================================
- (NSArray<NSString *> *) designNumbersForPartNumber:(NSString *)partNumber
{
	return [self->designNumbers[partNumber] componentsSeparatedByString:@" "] ?: @[];
}


//========== legoColorNumbersForColorID: =======================================
//==============================================================================
- (NSArray<NSString *> *) legoColorNumbersForColorID:(NSInteger)colorID
{
	return [self->legoColorNumbers[[@(colorID) stringValue]] componentsSeparatedByString:@" "] ?: @[];
}


//========== partNumberForElementID:colorID: ===================================
//==============================================================================
- (NSString *) partNumberForElementID:(NSString *)elementID colorID:(NSInteger *)colorIDOut
{
	NSString	*text	= self->elements[elementID];
	NSRange		 space	= (text != nil) ? [text rangeOfString:@" "] : NSMakeRange(NSNotFound, 0);

	if (space.location == NSNotFound)
		return nil;
	if (colorIDOut != NULL)
		*colorIDOut = [[text substringFromIndex:NSMaxRange(space)] integerValue];
	return [text substringToIndex:space.location];
}


//========== dictionaryRepresentation ==========================================
//==============================================================================
- (NSDictionary<NSString *, id> *) dictionaryRepresentation
{
	NSMutableDictionary *file = [NSMutableDictionary dictionary];

	file[VersionKey]	= @(LDrawInventoryFileVersion);
	file[BrickLinkKey]	= self->bricklinkNumbers;
	file[DesignsKey]	= self->designNumbers;
	file[LEGOColorsKey]	= self->legoColorNumbers;
	file[ElementsKey]	= self->elements;
	file[StampKey]		= self.stamp;
	return file;
}

@end

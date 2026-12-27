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
static NSString * const SharedKey			= @"sharedBrickLinkNumbers";
static NSString * const ByColorKey			= @"numbersDecidedByColor";
static NSString * const BrickLinkColorsKey	= @"bricklinkColors";


//========== JoinedLists =======================================================
///
/// @abstract	Each list as one text with spaces, which numbers never have. It
/// 			takes less room, in memory and in the file.
///
//==============================================================================
static NSDictionary *JoinedLists(NSDictionary<NSString *, NSArray *> *lists)
{
	NSMutableDictionary *joined = [NSMutableDictionary dictionaryWithCapacity:[lists count]];

	[lists enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSArray *list, BOOL *stop) {
		if ([list count] > 0)
			joined[key] = [list componentsJoinedByString:@" "];
	}];
	return joined;
}


//========== KeysAsTexts =======================================================
///
/// @abstract	The dictionary with its numbers as keys turned to text, as JSON
/// 			has them.
///
//==============================================================================
static NSDictionary<NSString *, id> *KeysAsTexts(NSDictionary<NSNumber *, id> *dictionary)
{
	NSMutableDictionary *texts = [NSMutableDictionary dictionaryWithCapacity:[dictionary count]];

	[dictionary enumerateKeysAndObjectsUsingBlock:^(NSNumber *key, id value, BOOL *stop) {
		texts[[key stringValue]] = value;
	}];
	return texts;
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
	NSDictionary<NSString *, NSString *>	*sharedNumbers;		// BrickLink's, with the parts that have each
	NSSet<NSString *>						*numbersByColor;	// those of them the color decides, in small letters
	NSDictionary<NSString *, NSString *>	*bricklinkColors;	// BrickLink's, with the colors that have each
	NSDictionary<NSString *, NSString *>	*partsByNumber;		// by BrickLink number in small letters; nil until asked
}


// MARK: - INITIALIZATION -


//========== initWithBrickLinkNumbers:... ======================================
//==============================================================================
- (instancetype) initWithBrickLinkNumbers:(NSDictionary<NSString *, NSArray<NSString *> *> *)bricklink
							designNumbers:(NSDictionary<NSString *, NSArray<NSString *> *> *)designs
						 legoColorNumbers:(NSDictionary<NSNumber *, NSArray<NSString *> *> *)legoColors
								 elements:(NSDictionary<NSString *, NSString *> *)elementParts
				   sharedBrickLinkNumbers:(NSDictionary<NSString *, NSArray<NSString *> *> *)shared
					numbersDecidedByColor:(NSSet<NSString *> *)byColor
						  bricklinkColors:(NSDictionary<NSNumber *, NSArray<NSNumber *> *> *)colorsByBrickLink
									stamp:(NSString *)stamp
{
	self = [super init];
	if (self) {
		self->bricklinkNumbers	= JoinedLists(bricklink);
		self->designNumbers		= JoinedLists(designs);
		self->legoColorNumbers	= JoinedLists(KeysAsTexts(legoColors));
		self->elements			= [elementParts copy];
		self->sharedNumbers		= JoinedLists(shared);
		self->numbersByColor	= [byColor valueForKey:@"lowercaseString"];
		self->bricklinkColors	= JoinedLists(KeysAsTexts(colorsByBrickLink));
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
							  sharedBrickLinkNumbers:@{} numbersDecidedByColor:[NSSet set] bricklinkColors:@{}
											   stamp:LDrawJSONString(dictionary[StampKey])];
	numbers->bricklinkNumbers	= ReadTexts(dictionary[BrickLinkKey]);
	numbers->designNumbers		= ReadTexts(dictionary[DesignsKey]);
	numbers->legoColorNumbers	= ReadTexts(dictionary[LEGOColorsKey]);
	numbers->sharedNumbers		= ReadTexts(dictionary[SharedKey]);
	numbers->bricklinkColors	= ReadTexts(dictionary[BrickLinkColorsKey]);
	numbers->numbersByColor		= [NSSet setWithArray:LDrawJSONArray(dictionary[ByColorKey]) ?: @[]];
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


//========== partNumbersForBrickLinkNumber: ====================================
///
/// @abstract	The parts are listed by BrickLink's numbers the first time.
///
//==============================================================================
- (NSArray<NSString *> *) partNumbersForBrickLinkNumber:(NSString *)bricklinkNumber
{
	@synchronized (self) {
		if (self->partsByNumber == nil) {
			NSMutableDictionary *parts = [NSMutableDictionary dictionaryWithCapacity:[self->bricklinkNumbers count]];

			[self->bricklinkNumbers enumerateKeysAndObjectsUsingBlock:^(NSString *part, NSString *list, BOOL *stop) {
				for (NSString *number in [list componentsSeparatedByString:@" "])
					parts[[number lowercaseString]] = part;
			}];
			[self->sharedNumbers enumerateKeysAndObjectsUsingBlock:^(NSString *number, NSString *list, BOOL *stop) {
				parts[[number lowercaseString]] = list;
			}];
			self->partsByNumber = parts;
		}
	}
	return [self->partsByNumber[[bricklinkNumber lowercaseString]] componentsSeparatedByString:@" "] ?: @[];
}


//========== colorDecidesPartForBrickLinkNumber: ===============================
//==============================================================================
- (BOOL) colorDecidesPartForBrickLinkNumber:(NSString *)bricklinkNumber
{
	return [self->numbersByColor containsObject:[bricklinkNumber lowercaseString]];
}


//========== colorIDsForBrickLinkColorID: ======================================
//==============================================================================
- (NSArray<NSNumber *> *) colorIDsForBrickLinkColorID:(NSInteger)bricklinkColorID
{
	NSString		*list	= self->bricklinkColors[[@(bricklinkColorID) stringValue]];
	NSMutableArray	*colors	= [NSMutableArray array];

	for (NSString *color in [list componentsSeparatedByString:@" "])
		[colors addObject:@([color integerValue])];
	return colors;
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
	file[SharedKey]		= self->sharedNumbers;
	file[ByColorKey]	= [self->numbersByColor allObjects];
	file[StampKey]		= self.stamp;

	file[BrickLinkColorsKey] = self->bricklinkColors;
	return file;
}

@end

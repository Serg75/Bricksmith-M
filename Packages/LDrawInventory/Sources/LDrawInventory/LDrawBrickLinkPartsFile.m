//==============================================================================
//
//  File:       LDrawBrickLinkPartsFile.m
//  Package:    LDrawInventory
//
//  Purpose:    Reads loose parts from BrickLink's XML.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <LDrawInventory/LDrawBrickLinkPartsFile.h>

#import <LDrawCore/LDrawColor.h>
#import <LDrawInventory/LDrawInventoryItem.h>
#import <LDrawInventory/LDrawInventoryPartsFile.h>
#import <LDrawInventory/LDrawPartAvailability.h>
#import <LDrawInventory/LDrawPartIdentity.h>
#import <LDrawInventory/LDrawSearchNumbers.h>

static NSString * const ItemTag			= @"ITEM";
static NSString * const TypeTag			= @"ITEMTYPE";
static NSString * const NumberTag		= @"ITEMID";
static NSString * const ColorTag		= @"COLOR";
static NSString * const WantedCountTag	= @"MINQTY";
static NSString * const CountTag		= @"QTY";
static NSString * const ExtraTag		= @"EXTRA";
static NSString * const AlternateTag	= @"ALTERNATE";
static NSString * const CounterpartTag	= @"COUNTERPART";

static NSString * const PartType		= @"P";
static NSString * const YesText			= @"Y";


//========== CountInFields =====================================================
///
/// @abstract	How many the item stands for: 1 when it does not say, and 0 when
/// 			it says no whole number above 0.
///
//==============================================================================
static NSUInteger CountInFields(NSDictionary<NSString *, NSString *> *fields)
{
	NSString	*text		= [fields[WantedCountTag] length] > 0 ? fields[WantedCountTag] : fields[CountTag];
	NSScanner	*scanner	= nil;
	NSInteger	 count		= 0;

	if ([text length] == 0)
		return 1;

	scanner = [NSScanner scannerWithString:[text stringByReplacingOccurrencesOfString:@"," withString:@""]];
	if ([scanner scanInteger:&count] == NO || [scanner isAtEnd] == NO || count < 0)
		return 0;
	return count;
}


//------------------------------------------------------------------------------
///
/// @class      LDrawBrickLinkLot
///
/// @abstract   One part of the file, with BrickLink's numbers.
///
//------------------------------------------------------------------------------
@interface LDrawBrickLinkLot : NSObject

@property (nonatomic, copy) NSString *number;
@property (nonatomic) NSInteger colorID;
@property (nonatomic) NSUInteger count;
@property (nonatomic) BOOL isSpare;

@end


@implementation LDrawBrickLinkLot
@end


@interface LDrawBrickLinkPartsFile () <NSXMLParserDelegate>
@end


@implementation LDrawBrickLinkPartsFile
{
	NSMutableArray<LDrawBrickLinkLot *>				*lots;
	NSMutableDictionary<NSString *, NSString *>		*fields;	// of the item being read, else nil
	NSMutableString									*text;		// of the field being read, else nil
	BOOL											 hasItems;	// an item with a number was read
}


// MARK: - READING -


//---------- isXMLData: ----------------------------------------------[static]--
///
/// @abstract	Looks for a "<" past spaces, the marks a text file can start
/// 			with, and the empty bytes of UTF-16.
///
//------------------------------------------------------------------------------
+ (BOOL) isXMLData:(NSData *)data
{
	const uint8_t	*bytes	= [data bytes];
	NSUInteger		 length	= [data length];

	for (NSUInteger index = 0; index < length; index++) {
		uint8_t byte = bytes[index];

		if (byte == '<')
			return YES;
		if (byte > ' ' && byte != 0xEF && byte != 0xBB && byte != 0xBF && byte != 0xFE && byte != 0xFF)
			return NO;
	}
	return NO;
}


//========== initWithData:error: ===============================================
//==============================================================================
- (instancetype) initWithData:(NSData *)data error:(NSError **)error
{
	self = [super init];
	if (self) {
		NSXMLParser	*parser	= [[NSXMLParser alloc] initWithData:data];
		NSString	*reason	= nil;

		self->lots		= [NSMutableArray array];
		parser.delegate	= self;

		if ([parser parse] == NO)
			reason = [NSString stringWithFormat:NSLocalizedString(@"The XML has a mistake in line %ld.", nil),
					  (long)[parser lineNumber]];
		else if (self->hasItems == NO)
			reason = NSLocalizedString(@"The file is not a BrickLink list.", nil);
		else if ([self->lots count] == 0)
			reason = NSLocalizedString(@"The file lists no parts.", nil);

		if (reason != nil) {
			if (error != NULL)
				*error = LDrawInventoryMakeError(LDrawInventoryErrorUnknownFormat, reason);
			return nil;
		}
	}
	return self;
}


//========== addItem ===========================================================
///
/// @abstract	Keeps the item just read, if it is a part.
///
//==============================================================================
- (void) addItem
{
	NSString			*type	= self->fields[TypeTag];
	NSUInteger			 count	= CountInFields(self->fields);
	LDrawBrickLinkLot	*lot	= nil;

	if ([self->fields[NumberTag] length] == 0)
		return;
	self->hasItems = YES;

	if ([type length] > 0 && [type caseInsensitiveCompare:PartType] != NSOrderedSame) {
		self->_otherItemCount++;
		return;
	}
	if (count == 0 || [self->fields[AlternateTag] isEqualToString:YesText]
		|| [self->fields[CounterpartTag] isEqualToString:YesText])
		return;

	lot			= [[LDrawBrickLinkLot alloc] init];
	lot.number	= self->fields[NumberTag];
	lot.colorID	= [self->fields[ColorTag] integerValue];	// none is 0, as for a part with no color
	lot.count	= count;
	lot.isSpare	= [self->fields[ExtraTag] isEqualToString:YesText];
	[self->lots addObject:lot];
}


// MARK: - XML PARSER DELEGATE -


//========== parser:didStartElement:... ========================================
//==============================================================================
- (void) parser:(NSXMLParser *)parser
didStartElement:(NSString *)elementName
   namespaceURI:(NSString *)namespaceURI
  qualifiedName:(NSString *)qualifiedName
	 attributes:(NSDictionary<NSString *, NSString *> *)attributes
{
	if ([elementName isEqualToString:ItemTag])
		self->fields = [NSMutableDictionary dictionary];
	else if (self->fields != nil)
		self->text = [NSMutableString string];
}


//========== parser:foundCharacters: ===========================================
//==============================================================================
- (void) parser:(NSXMLParser *)parser foundCharacters:(NSString *)string
{
	[self->text appendString:string];
}


//========== parser:didEndElement:... ==========================================
//==============================================================================
- (void) parser:(NSXMLParser *)parser
  didEndElement:(NSString *)elementName
   namespaceURI:(NSString *)namespaceURI
  qualifiedName:(NSString *)qualifiedName
{
	if ([elementName isEqualToString:ItemTag]) {
		[self addItem];
		self->fields = nil;
	}
	else if (self->text != nil)
		self->fields[elementName] = [self->text stringByTrimmingCharactersInSet:
									 [NSCharacterSet whitespaceAndNewlineCharacterSet]];
	self->text = nil;
}


// MARK: - MATCHING -


//========== itemsWithIdentity:... =============================================
//==============================================================================
- (NSArray<LDrawInventoryItem *> *) itemsWithIdentity:(LDrawPartIdentity *)identity
										searchNumbers:(LDrawSearchNumbers *)searchNumbers
										 availability:(LDrawPartAvailability *)availability
											overrides:(NSDictionary<NSString *, NSString *> *)overrides
										   libraryHas:(BOOL (NS_NOESCAPE ^)(NSString *partName))libraryHas
									   unknownNumbers:(NSArray<NSString *> **)unknownNumbers
{
	NSMutableArray		*items		= [NSMutableArray arrayWithCapacity:[self->lots count]];
	NSMutableOrderedSet	*unknown	= [NSMutableOrderedSet orderedSet];
	NSMutableDictionary	*typed		= [NSMutableDictionary dictionary];	// BrickLink number → LDraw part

	for (NSString *part in [[overrides allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
		NSString *number	= [overrides[part] lowercaseString];
		NSString *partName	= [LDrawPartIdentity libraryPartName:part];

		if (typed[number] == nil && partName != nil && libraryHas(partName))
			typed[number] = partName;
	}

	for (LDrawBrickLinkLot *lot in self->lots) {
		NSArray<NSString *>	*parts		= [searchNumbers partNumbersForBrickLinkNumber:lot.number];
		NSInteger			 colorID	= [self colorIDOfLot:lot identity:identity searchNumbers:searchNumbers];
		LDrawColorT			 colorCode	= LDrawColorBogus;
		NSString			*partNumber	= nil;
		NSString			*partName	= nil;

		if ([searchNumbers colorDecidesPartForBrickLinkNumber:lot.number])
			parts = [self partOfParts:parts inColorID:colorID availability:availability];

		// Most parts have one number in both catalogs, and some of those are
		// not in the table.
		for (NSString *part in ([parts count] > 0) ? parts : @[lot.number]) {
			if (libraryHas([identity partNameForRebrickablePartNumber:part])) {
				partNumber = part;
				break;
			}
		}
		if (partNumber == nil)
			partName = typed[[lot.number lowercaseString]];
		if (partNumber == nil && partName == nil) {
			partNumber = [parts firstObject] ?: lot.number;
			if ([parts count] == 0)
				[unknown addObject:lot.number];
		}
		if (partName != nil)
			colorCode = [identity colorCodeForRebrickableColorID:colorID];

		[items addObject:[[LDrawInventoryItem alloc] initWithRebrickablePartNumber:partNumber
																rebrickableColorID:colorID
																	 ldrawPartName:partName
																	ldrawColorCode:colorCode
																		  quantity:lot.isSpare ? 0 : lot.count
																	 spareQuantity:lot.isSpare ? lot.count : 0]];
	}

	if (unknownNumbers != NULL)
		*unknownNumbers = [unknown array];
	return items;

}//end itemsWithIdentity:searchNumbers:availability:overrides:libraryHas:unknownNumbers:


//========== partOfParts:inColorID:availability: ===============================
///
/// @abstract	The part that came in most sets in the color, in a list of its
/// 			own. Empty when none came in it.
///
//==============================================================================
- (NSArray<NSString *> *) partOfParts:(NSArray<NSString *> *)parts
							inColorID:(NSInteger)colorID
						 availability:(LDrawPartAvailability *)availability
{
	NSUInteger	 most	= 0;
	NSString	*found	= nil;

	for (NSString *part in parts) {
		LDrawPartAvailabilityRecord record;

		if ([availability getRecord:&record forPartNumber:part colorID:colorID] && record.setCount > most) {
			most	= record.setCount;
			found	= part;
		}
	}
	return (found != nil) ? @[found] : @[];
}


//========== colorIDOfLot:identity:searchNumbers: ==============================
///
/// @abstract	Rebrickable's color for the lot's, one LDraw has if it can be.
///
//==============================================================================
- (NSInteger) colorIDOfLot:(LDrawBrickLinkLot *)lot
				  identity:(LDrawPartIdentity *)identity
			 searchNumbers:(LDrawSearchNumbers *)searchNumbers
{
	NSArray<NSNumber *> *colors = [searchNumbers colorIDsForBrickLinkColorID:lot.colorID];

	for (NSNumber *color in colors) {
		if ([identity colorCodeForRebrickableColorID:[color integerValue]] != LDrawColorBogus)
			return [color integerValue];
	}
	if ([colors count] > 0)
		return [[colors firstObject] integerValue];
	return (lot.colorID == 0) ? LDrawRebrickableColorAny : LDrawRebrickableColorUnknown;
}

@end

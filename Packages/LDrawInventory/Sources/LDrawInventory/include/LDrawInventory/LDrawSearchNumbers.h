//==============================================================================
//
//  File:       LDrawSearchNumbers.h
//  Package:    LDrawInventory
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawSearchNumbers
///
/// @abstract   Every number BrickLink and LEGO have for Rebrickable's parts
///             and colors, to find a part or color by any of them.
///
/// @discussion Immutable, and keyed by Rebrickable's part numbers and color
///             ids. LDrawExportNumbers and LDrawCatalogNames have the one
///             number to show or sell by; old and second numbers are only here.
///             A list starts with the number Rebrickable marks for export.
///
//------------------------------------------------------------------------------
@interface LDrawSearchNumbers : NSObject

/// Tells which data this was built from, or nil when it is not known.
@property (nonatomic, readonly, copy, nullable) NSString *stamp;

/// How many LEGO elements are known.
@property (nonatomic, readonly) NSUInteger elementCount;

/// `bricklinkNumbers`: Rebrickable part → its BrickLink numbers.
/// `designNumbers`: Rebrickable part → its LEGO design numbers.
/// `legoColorNumbers`: Rebrickable color id → LEGO's numbers for the color.
/// `elements`: LEGO element id → Rebrickable part, a space, and the
/// Rebrickable color id, as in "3001 4".
/// `sharedBrickLinkNumbers`: a BrickLink number that several Rebrickable parts
/// have → those parts, the one Rebrickable reads it as first.
/// `numbersDecidedByColor`: those of them that Rebrickable reads as no one
/// part. Plain legs are such, being a part for each color.
/// `bricklinkColors`: BrickLink color id → the Rebrickable colors that have it,
/// the one Rebrickable reads it as first.
- (instancetype) initWithBrickLinkNumbers:(NSDictionary<NSString *, NSArray<NSString *> *> *)bricklinkNumbers
							designNumbers:(NSDictionary<NSString *, NSArray<NSString *> *> *)designNumbers
						 legoColorNumbers:(NSDictionary<NSNumber *, NSArray<NSString *> *> *)legoColorNumbers
								 elements:(NSDictionary<NSString *, NSString *> *)elements
				   sharedBrickLinkNumbers:(NSDictionary<NSString *, NSArray<NSString *> *> *)sharedBrickLinkNumbers
					numbersDecidedByColor:(NSSet<NSString *> *)numbersDecidedByColor
						  bricklinkColors:(NSDictionary<NSNumber *, NSArray<NSNumber *> *> *)bricklinkColors
									stamp:(nullable NSString *)stamp
	NS_DESIGNATED_INITIALIZER;
- (instancetype) init NS_UNAVAILABLE;

/// BrickLink's numbers for a Rebrickable part.
- (NSArray<NSString *> *) bricklinkNumbersForPartNumber:(NSString *)partNumber
	NS_SWIFT_NAME(bricklinkNumbers(forPartNumber:));

/// The Rebrickable parts that have a BrickLink number, the one Rebrickable
/// reads it as first. Small and capital letters are the same. Empty when none
/// has it. The first call takes a while, and can be made on any thread.
- (NSArray<NSString *> *) partNumbersForBrickLinkNumber:(NSString *)bricklinkNumber
	NS_SWIFT_NAME(partNumbers(forBrickLinkNumber:));

/// Whether the color tells which of the parts a BrickLink number is, as
/// Rebrickable reads it as no one part. Their order says nothing then.
- (BOOL) colorDecidesPartForBrickLinkNumber:(NSString *)bricklinkNumber
	NS_SWIFT_NAME(colorDecidesPart(forBrickLinkNumber:));

/// The Rebrickable colors that have a BrickLink color id, the one Rebrickable
/// reads it as first. Empty when none has it.
- (NSArray<NSNumber *> *) colorIDsForBrickLinkColorID:(NSInteger)bricklinkColorID
	NS_SWIFT_NAME(colorIDs(forBrickLinkColorID:));

/// LEGO's design numbers for a Rebrickable part.
- (NSArray<NSString *> *) designNumbersForPartNumber:(NSString *)partNumber
	NS_SWIFT_NAME(designNumbers(forPartNumber:));

/// LEGO's numbers for a Rebrickable color.
- (NSArray<NSString *> *) legoColorNumbersForColorID:(NSInteger)colorID
	NS_SWIFT_NAME(legoColorNumbers(forColorID:));

/// The Rebrickable part a LEGO element is, and its Rebrickable color. Nil when
/// the element is not known.
- (nullable NSString *) partNumberForElementID:(NSString *)elementID colorID:(nullable NSInteger *)colorIDOut;

/// What the store writes.
- (NSDictionary<NSString *, id> *) dictionaryRepresentation;

/// Nil when the dictionary holds no elements. Entries that do not read are
/// skipped.
+ (nullable instancetype) searchNumbersWithDictionary:(nullable NSDictionary<NSString *, id> *)dictionary;

@end

NS_ASSUME_NONNULL_END

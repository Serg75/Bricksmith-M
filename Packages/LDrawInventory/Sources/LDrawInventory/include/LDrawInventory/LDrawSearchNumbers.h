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
/// @abstract   Every number BrickLink and LEGO have for Rebrickable's parts,
///             and LEGO's for its colors, to find a part or color by any of
///             them.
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
- (instancetype) initWithBrickLinkNumbers:(NSDictionary<NSString *, NSArray<NSString *> *> *)bricklinkNumbers
							designNumbers:(NSDictionary<NSString *, NSArray<NSString *> *> *)designNumbers
						 legoColorNumbers:(NSDictionary<NSNumber *, NSArray<NSString *> *> *)legoColorNumbers
								 elements:(NSDictionary<NSString *, NSString *> *)elements
									stamp:(nullable NSString *)stamp
	NS_SWIFT_NAME(init(bricklinkNumbers:designNumbers:legoColorNumbers:elements:stamp:)) NS_DESIGNATED_INITIALIZER;
- (instancetype) init NS_UNAVAILABLE;

/// BrickLink's numbers for a Rebrickable part.
- (NSArray<NSString *> *) bricklinkNumbersForPartNumber:(NSString *)partNumber
	NS_SWIFT_NAME(bricklinkNumbers(forPartNumber:));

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

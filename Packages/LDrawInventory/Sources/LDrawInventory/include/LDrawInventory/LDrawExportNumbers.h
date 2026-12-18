//==============================================================================
//
//  File:       LDrawExportNumbers.h
//  Package:    LDrawInventory
//
//  Created by Sergey Slobodenyuk on 2026-12-18.
//
//==============================================================================

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// No BrickLink color for a Rebrickable color.
extern const NSInteger LDrawExportColorNone;


//------------------------------------------------------------------------------
///
/// @class      LDrawExportNumbers
///
/// @abstract   The numbers shops use for Rebrickable's parts and colors:
///             BrickLink's part numbers and color ids, and LEGO's element ids.
///
/// @discussion Immutable, and keyed by Rebrickable's part numbers and color
///             ids, one answer each. The reader that builds it chooses when
///             Rebrickable gives several.
///
//------------------------------------------------------------------------------
@interface LDrawExportNumbers : NSObject

/// When the data this was built from was made, or nil when it is not known.
@property (nonatomic, readonly, copy, nullable) NSDate *date;

/// How many parts have a BrickLink number.
@property (nonatomic, readonly) NSUInteger bricklinkPartCount;

/// How many parts have at least one LEGO element.
@property (nonatomic, readonly) NSUInteger elementPartCount;

/// `bricklinkParts`: Rebrickable part → BrickLink part.
/// `bricklinkColors`: Rebrickable color id → BrickLink color id.
/// `bricklinkColorNames`: Rebrickable color id → BrickLink's name for it.
/// `elements`: Rebrickable part → Rebrickable color id → LEGO element id.
- (instancetype) initWithBrickLinkParts:(NSDictionary<NSString *, NSString *> *)bricklinkParts
						bricklinkColors:(NSDictionary<NSNumber *, NSNumber *> *)bricklinkColors
					bricklinkColorNames:(NSDictionary<NSNumber *, NSString *> *)bricklinkColorNames
							   elements:(NSDictionary<NSString *, NSDictionary<NSNumber *, NSString *> *> *)elements
								   date:(nullable NSDate *)date
	NS_SWIFT_NAME(init(bricklinkParts:bricklinkColors:bricklinkColorNames:elements:date:)) NS_DESIGNATED_INITIALIZER;
- (instancetype) init NS_UNAVAILABLE;

/// BrickLink's number for a Rebrickable part, or nil.
- (nullable NSString *) bricklinkPartNumberForPartNumber:(NSString *)partNumber
	NS_SWIFT_NAME(bricklinkPartNumber(forPartNumber:));

/// BrickLink's color id for a Rebrickable color, or `LDrawExportColorNone`.
- (NSInteger) bricklinkColorIDForColorID:(NSInteger)colorID
	NS_SWIFT_NAME(bricklinkColorID(forColorID:));

/// BrickLink's name for a Rebrickable color, or nil.
- (nullable NSString *) bricklinkColorNameForColorID:(NSInteger)colorID
	NS_SWIFT_NAME(bricklinkColorName(forColorID:));

/// LEGO's element id for a Rebrickable part in a Rebrickable color, or nil.
- (nullable NSString *) elementIDForPartNumber:(NSString *)partNumber colorID:(NSInteger)colorID
	NS_SWIFT_NAME(elementID(forPartNumber:colorID:));

/// What the store writes.
- (NSDictionary<NSString *, id> *) dictionaryRepresentation;

/// Nil when the dictionary holds no parts table. Entries that do not read are
/// skipped.
+ (nullable instancetype) exportNumbersWithDictionary:(nullable NSDictionary<NSString *, id> *)dictionary;

@end

NS_ASSUME_NONNULL_END

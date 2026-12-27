//==============================================================================
//
//  File:       LDrawCatalogNames.h
//  Package:    LDrawInventory
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawCatalogNames
///
/// @abstract   What Rebrickable and LEGO call Rebrickable's parts and colors:
///             Rebrickable's names, LEGO's design numbers and color names.
///
/// @discussion Immutable, and keyed by Rebrickable's part numbers and color
///             ids, one answer each. The numbers shops sell by are in
///             LDrawExportNumbers.
///
//------------------------------------------------------------------------------
@interface LDrawCatalogNames : NSObject

/// Tells which data this was built from, or nil when it is not known. Data
/// with another stamp may hold other names.
@property (nonatomic, readonly, copy, nullable) NSString *stamp;

/// How many parts have a name.
@property (nonatomic, readonly) NSUInteger partCount;

/// `partNames`: Rebrickable part → Rebrickable's name for it.
/// `designNumbers`: Rebrickable part → LEGO design number.
/// `colorNames`: Rebrickable color id → Rebrickable's name for it.
/// `legoColorNames`: Rebrickable color id → LEGO's name for it.
- (instancetype) initWithPartNames:(NSDictionary<NSString *, NSString *> *)partNames
					 designNumbers:(NSDictionary<NSString *, NSString *> *)designNumbers
						colorNames:(NSDictionary<NSNumber *, NSString *> *)colorNames
					legoColorNames:(NSDictionary<NSNumber *, NSString *> *)legoColorNames
							 stamp:(nullable NSString *)stamp
	NS_SWIFT_NAME(init(partNames:designNumbers:colorNames:legoColorNames:stamp:)) NS_DESIGNATED_INITIALIZER;
- (instancetype) init NS_UNAVAILABLE;

/// Rebrickable's name for its part, or nil.
- (nullable NSString *) partNameForPartNumber:(NSString *)partNumber
	NS_SWIFT_NAME(partName(forPartNumber:));

/// LEGO's design number for a Rebrickable part, or nil.
- (nullable NSString *) designNumberForPartNumber:(NSString *)partNumber
	NS_SWIFT_NAME(designNumber(forPartNumber:));

/// Rebrickable's name for its color, or nil.
- (nullable NSString *) colorNameForColorID:(NSInteger)colorID
	NS_SWIFT_NAME(colorName(forColorID:));

/// LEGO's name for a Rebrickable color, or nil.
- (nullable NSString *) legoColorNameForColorID:(NSInteger)colorID
	NS_SWIFT_NAME(legoColorName(forColorID:));

/// What the store writes.
- (NSDictionary<NSString *, id> *) dictionaryRepresentation;

/// Nil when the dictionary holds no part names. Entries that do not read are
/// skipped.
+ (nullable instancetype) catalogNamesWithDictionary:(nullable NSDictionary<NSString *, id> *)dictionary;

@end

NS_ASSUME_NONNULL_END

//==============================================================================
//
//  File:       LDrawBrickLinkPartsFile.h
//  Package:    LDrawInventory
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <Foundation/Foundation.h>

@class LDrawInventoryItem;
@class LDrawPartAvailability;
@class LDrawPartIdentity;
@class LDrawSearchNumbers;

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawBrickLinkPartsFile
///
/// @abstract   Reads loose parts from BrickLink's XML: a wanted list, a set's
///             inventory, a store's stock or an order.
///
/// @discussion The file is read first, and its numbers are matched after, as
///             that needs Rebrickable's tables.
///
///             MINQTY or QTY is the count, and an item with neither counts as
///             one. An item marked EXTRA is a spare. Those marked ALTERNATE or
///             COUNTERPART are other versions of parts listed already, so they
///             are skipped.
///
//------------------------------------------------------------------------------
@interface LDrawBrickLinkPartsFile : NSObject

/// How many of the file's items are not parts, such as sets and minifigures.
@property (nonatomic, readonly) NSUInteger otherItemCount;

/// Whether the data starts as XML does. It may still be another kind of XML.
+ (BOOL) isXMLData:(NSData *)data;

/// Nil, with an error, when the data cannot be read, is not BrickLink's, or
/// lists no parts.
- (nullable instancetype) initWithData:(NSData *)data error:(NSError **)error NS_DESIGNATED_INITIALIZER;
- (instancetype) init NS_UNAVAILABLE;

/// The file's parts, in its order. One can be there twice.
///
/// Where several of Rebrickable's parts or colors have the number, the first
/// one LDraw has too is taken. Where the color decides the part, it is the one
/// that came in most sets in that color, by `availability`. A part LDraw lacks
/// can be one the user typed a BrickLink number for, in `overrides`, as the
/// store keeps them.
///
/// `libraryHas` tells whether the part library has a part. `unknownNumbers`
/// gets the part numbers that match nothing, each once. Their items keep the
/// number as if it were Rebrickable's.
- (NSArray<LDrawInventoryItem *> *) itemsWithIdentity:(LDrawPartIdentity *)identity
										searchNumbers:(LDrawSearchNumbers *)searchNumbers
										 availability:(nullable LDrawPartAvailability *)availability
											overrides:(nullable NSDictionary<NSString *, NSString *> *)overrides
										   libraryHas:(BOOL (NS_NOESCAPE ^)(NSString *partName))libraryHas
									   unknownNumbers:(NSArray<NSString *> *_Nullable *_Nullable)unknownNumbers;

@end

NS_ASSUME_NONNULL_END

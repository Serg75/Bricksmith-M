//==============================================================================
//
//  File:       LDrawRebrickableMappings.h
//  Package:    LDrawRebrickable
//
//  Created by Sergey Slobodenyuk on 2026-12-18.
//
//==============================================================================

#import <Foundation/Foundation.h>

@class LDrawExportNumbers;
@class LDrawRebrickableDownloads;

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawRebrickableMappings
///
/// @abstract   Reads Rebrickable's `part_mappings`, `color_mappings` and
///             `elements` downloads into the numbers shops use.
///
/// @discussion Only BrickLink's rows of the mappings are kept. When a part or
///             color has several BrickLink numbers, the one Rebrickable marks
///             for export wins, then the lowest. When a part has several LEGO
///             elements in one color, the highest wins, since newer elements
///             have higher numbers and are the ones still sold.
///
//------------------------------------------------------------------------------
@interface LDrawRebrickableMappings : NSObject

/// Reads the three files. Nil, with an error, when a file is missing, cannot
/// be read, or lacks a column it needs.
+ (nullable instancetype) mappingsFromDownloads:(LDrawRebrickableDownloads *)downloads
										  error:(NSError **)error NS_SWIFT_NAME(init(downloads:));

/// The numbers for the store.
@property (nonatomic, readonly) LDrawExportNumbers *exportNumbers;

@end

NS_ASSUME_NONNULL_END

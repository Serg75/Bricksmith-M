//==============================================================================
//
//  File:       LDrawRebrickableSearchNumbers.h
//  Package:    LDrawRebrickable
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <Foundation/Foundation.h>

@class LDrawRebrickableDownloads;
@class LDrawSearchNumbers;

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawRebrickableSearchNumbers
///
/// @abstract   Reads every BrickLink and LEGO number of parts, and LEGO's of
///             colors, from Rebrickable's `part_mappings`, `color_mappings`
///             and `elements` downloads.
///
/// @discussion LEGO's design numbers are in both `part_mappings` and
///             `elements`, and neither has them all. A number Rebrickable
///             marks for export goes first in its list.
///
//------------------------------------------------------------------------------
@interface LDrawRebrickableSearchNumbers : NSObject

/// The downloads the numbers are read from.
+ (NSArray<NSString *> *) fileNames;

/// Tells these files from earlier or later ones by the dates of their data.
+ (NSString *) stampOfDownloads:(LDrawRebrickableDownloads *)downloads NS_SWIFT_NAME(stamp(of:));

/// Reads the files. Nil, with an error, when a file is missing, cannot be
/// read, or lacks a column it needs.
+ (nullable LDrawSearchNumbers *) searchNumbersFromDownloads:(LDrawRebrickableDownloads *)downloads
													   error:(NSError **)error NS_SWIFT_NAME(searchNumbers(from:));

- (instancetype) init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END

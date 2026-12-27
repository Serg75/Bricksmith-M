//==============================================================================
//
//  File:       LDrawRebrickableNames.h
//  Package:    LDrawRebrickable
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <Foundation/Foundation.h>

@class LDrawCatalogNames;
@class LDrawRebrickableDownloads;

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawRebrickableNames
///
/// @abstract   Reads the names of parts and colors, and LEGO's design numbers,
///             from Rebrickable's `parts`, `colors`, `color_mappings` and
///             `elements` downloads.
///
/// @discussion A part's design number is the one of its newest LEGO element
///             that has one. When a color has several LEGO colors, the one
///             Rebrickable marks for export wins, then the lowest. LEGO's
///             short codes in capitals, such as "BR.RED", are left out, and
///             each word of its names starts with a capital.
///
//------------------------------------------------------------------------------
@interface LDrawRebrickableNames : NSObject

/// The downloads the names are read from.
+ (NSArray<NSString *> *) fileNames;

/// Tells these files from earlier or later ones by the dates of their data.
+ (NSString *) stampOfDownloads:(LDrawRebrickableDownloads *)downloads NS_SWIFT_NAME(stamp(of:));

/// Reads the files. Nil, with an error, when a file is missing, cannot be
/// read, or lacks a column it needs.
+ (nullable LDrawCatalogNames *) catalogNamesFromDownloads:(LDrawRebrickableDownloads *)downloads
													 error:(NSError **)error NS_SWIFT_NAME(catalogNames(from:));

- (instancetype) init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END

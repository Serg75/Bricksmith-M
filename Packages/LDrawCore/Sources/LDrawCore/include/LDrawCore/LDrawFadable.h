//==============================================================================
//
//  File:       LDrawFadable.h
//  Package:    LDrawCore
//
//  Purpose:    Directives that a host can draw faint.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @protocol   LDrawFadable
///
/// @abstract   A part, or a hose or band, that a host can draw faint.
///
//------------------------------------------------------------------------------
@protocol LDrawFadable <NSObject>

/// Whether the directive draws faint, at the ghost alpha, as the host chooses:
/// for example to set back what lies outside the part of a model being worked
/// on. All it draws fades with it. The model never changes it, and its bounds
/// and picking stay as they are. Neither saved nor copied.
@property (nonatomic, getter=isFaded) BOOL faded;

@end

NS_ASSUME_NONNULL_END

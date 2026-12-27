//==============================================================================
//
//  File:       LDrawHighlightable.h
//  Package:    LDrawCore
//
//  Purpose:    Directives that can have a band drawn around them.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <Foundation/Foundation.h>

#import <LDrawCore/LDrawCoreRenderer.h>

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @protocol   LDrawHighlightable
///
/// @abstract   A part, or a hose or band, that a host can put a band around.
///
//------------------------------------------------------------------------------
@protocol LDrawHighlightable <NSObject>

/// The band drawn around the directive, apart from its selection. Neither
/// saved nor copied.
@property (nonatomic) LDrawRenderHighlight highlight;

@end

NS_ASSUME_NONNULL_END

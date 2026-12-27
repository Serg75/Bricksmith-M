//==============================================================================
//
//  File:       LDrawPartRow.h
//  Package:    LDrawCore
//
//  Purpose:    Draws the pieces of a hose or band as one mesh.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <LDrawCore/LDrawCoreRenderer.h>

@class LDrawDirective;

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawPartRow
///
/// @abstract   Draws parts that follow one another, each starting where the
///             last one leads. Where two meet they share an end, so a bend or
///             a twist shows no steps. Parts that do not follow on, or are no
///             straight pieces 1 LDU long, draw as they always do.
///
//------------------------------------------------------------------------------
@interface LDrawPartRow : NSObject

/// Draws the parts. The mesh is kept until one of them moves or changes.
- (void)drawParts:(NSArray<LDrawDirective *> *)parts withRenderer:(id<LDrawCoreRenderer>)renderer;

@end

NS_ASSUME_NONNULL_END

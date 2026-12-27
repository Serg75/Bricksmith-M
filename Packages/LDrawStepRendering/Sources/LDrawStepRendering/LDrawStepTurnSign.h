//==============================================================================
//
//  File:       LDrawStepTurnSign.h
//  Package:    LDrawStepRendering
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Draws the sign of a turned step in a square: the two crossed rings with
/// arrows that building instructions use. The sign has a white ground of its
/// own, so it reads on a page of any color.
extern void LDrawStepDrawTurnSign(CGContextRef context, CGRect rect);

NS_ASSUME_NONNULL_END

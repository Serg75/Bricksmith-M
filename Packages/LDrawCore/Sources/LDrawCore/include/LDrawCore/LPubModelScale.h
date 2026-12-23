//==============================================================================
//
//  File:       LPubModelScale.h
//  Package:    LDrawCore
//
//  Created by Sergey Slobodenyuk on 2026-09-12.
//
//==============================================================================

#import <LDrawCore/LPubCommand.h>

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @enum       LPubModelScaleBranch
///
/// @abstract   Which picture a MODEL_SCALE sizes.
///
//------------------------------------------------------------------------------
typedef NS_ENUM(NSInteger, LPubModelScaleBranch) {
	/// The parts list's icons.
	LPubModelScaleBranchPli			= 0,
	/// The step's assembly picture.
	LPubModelScaleBranchAssembly	= 1,
	/// The bill of materials' icons. Parsed and written back only.
	LPubModelScaleBranchBom			= 2
};


//------------------------------------------------------------------------------
///
/// @class      LPubModelScale
///
/// @abstract   LPub MODEL_SCALE command: how big a picture is drawn.
///
/// @discussion The value multiplies life size, where one LDU covers 1/64 inch.
///
///             The properties are read from the line. Set lPubCommandString
///             to change them.
///
//------------------------------------------------------------------------------
@interface LPubModelScale : LPubCommand

@property (nonatomic, readonly) LPubModelScaleBranch	branch;
@property (nonatomic, readonly) LPubMetaScope			scope;
/// A multiplier on life size. LPub3D's default is 1.0.
@property (nonatomic, readonly) double					scale;

/// Inches one LDU covers at a scale of 1.0: 1/64 times `rendererScale`.
+ (double) inchesPerLDU;

/// How big the renderer a file's pages were printed with draws a model,
/// against LPub3D's standard of 1/64 inch to the LDU. 1 to begin with.
///
/// LPub3D's standard holds for LDGLite. Its other renderers set their cameras
/// their own way, and a book printed with one of them has every assembly and
/// part smaller or larger by one factor, on pages laid out for that size. A
/// host that shows such books sets the factor once, before any page is laid
/// out. Values that are not above zero are ignored.
+ (double) rendererScale;
+ (void) setRendererScale:(double)scale NS_SWIFT_NAME(setRendererScale(_:));

@end

NS_ASSUME_NONNULL_END

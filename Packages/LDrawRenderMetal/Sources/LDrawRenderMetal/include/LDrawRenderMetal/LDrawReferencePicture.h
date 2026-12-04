//==============================================================================
//
//  File:       LDrawReferencePicture.h
//  Package:    LDrawRenderMetal
//
//  Purpose:    A flat picture drawn with the model, such as a drawing to build
//              from.
//
//==============================================================================

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <simd/simd.h>

#import <LDrawCore/MatrixMath.h>

NS_ASSUME_NONNULL_BEGIN

/// Whether a reference picture is drawn under the parts or over them.
typedef NS_ENUM(NSInteger, LDrawReferenceLayer) {
	/// Over the background, under the parts.
	LDrawReferenceLayerBehind,
	/// Over the parts.
	LDrawReferenceLayerOver,
};


/// A flat picture that lies at a place in the model and moves with it. Depth
/// plays no part: parts never cut it, and nor do the camera's near and far
/// planes. It is meant for views without perspective.
@interface LDrawReferencePicture : NSObject

/// Keeps the image. Its texture is made when it is first drawn.
- (instancetype)initWithImage:(CGImageRef)image NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) CGImageRef image;

/// The part of the image shown, in its pixels from the top left. The whole
/// image until set.
@property (nonatomic) CGRect sourceRect;

/// Where the part shown lies in the model: its top left corner, and the ways
/// along its top edge and down its left edge, each as long as that edge.
@property (nonatomic) Point3	origin;
@property (nonatomic) Vector3	across;
@property (nonatomic) Vector3	down;

/// How strongly it is drawn, from 0 to 1. 1 until set.
@property (nonatomic) float opacity;

/// Behind until set.
@property (nonatomic) LDrawReferenceLayer layer;

/// Draws only the lines of a drawing: each pixel in lineColor, as strongly as
/// it differs from paperColor. Colors go from 0 to 1. Off until set.
@property (nonatomic) BOOL			linesOnly;
@property (nonatomic) vector_float3	paperColor;
@property (nonatomic) vector_float3	lineColor;

@end

NS_ASSUME_NONNULL_END

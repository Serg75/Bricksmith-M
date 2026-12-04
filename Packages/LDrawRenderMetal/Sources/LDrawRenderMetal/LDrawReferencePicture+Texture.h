//==============================================================================
//
//  File:       LDrawReferencePicture+Texture.h
//  Package:    LDrawRenderMetal
//
//  Purpose:    The texture a renderer draws a reference picture with.
//
//==============================================================================

#import <LDrawRenderMetal/LDrawReferencePicture.h>

@import Metal;

NS_ASSUME_NONNULL_BEGIN

@interface LDrawReferencePicture (Texture)

/// The image as a texture with mipmaps, made the first time it is asked for.
/// Nil if it cannot be made.
- (nullable id<MTLTexture>)texture;

@end

NS_ASSUME_NONNULL_END

//==============================================================================
//
//  File:       LDrawReferencePicture.m
//  Package:    LDrawRenderMetal
//
//==============================================================================

#import "LDrawReferencePicture+Texture.h"

#import <LDrawRenderMetal/MetalGPU.h>

@import MetalKit;


@implementation LDrawReferencePicture
{
	CGImageRef		_image;
	id<MTLTexture>	_texture;
	BOOL			_textureFailed;
}


- (instancetype)initWithImage:(CGImageRef)image
{
	self = [super init];
	if (self != nil) {
		_image		= CGImageRetain(image);
		_sourceRect	= CGRectMake(0, 0, CGImageGetWidth(image), CGImageGetHeight(image));
		_opacity	= 1.0f;
		_layer		= LDrawReferenceLayerBehind;
		_paperColor	= simd_make_float3(1.0f, 1.0f, 1.0f);
		_lineColor	= simd_make_float3(0.0f, 0.0f, 0.0f);
	}
	return self;
}


- (void)dealloc
{
	CGImageRelease(_image);
}


- (CGImageRef)image
{
	return _image;
}


- (nullable id<MTLTexture>)texture
{
	if (_texture == nil && _textureFailed == NO) {
		MTKTextureLoader	*loader		= [[MTKTextureLoader alloc] initWithDevice:MetalGPU.device];
		NSError				*error		= nil;
		NSDictionary		*options	= @{
			MTKTextureLoaderOptionSRGB:					@NO,
			MTKTextureLoaderOptionGenerateMipmaps:		@YES,
			MTKTextureLoaderOptionTextureStorageMode:	@(MTLStorageModePrivate),
			MTKTextureLoaderOptionTextureUsage:			@(MTLTextureUsageShaderRead),
		};

		_texture = [loader newTextureWithCGImage:_image options:options error:&error];
		if (_texture == nil) {
			// Tried once, so a bad image does not cost every frame.
			_textureFailed = YES;
			NSLog(@"Reference picture has no texture: %@", error);
		}
	}
	return _texture;
}

@end

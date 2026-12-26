//==============================================================================
//
// File:		IconTextCell.h
//
// Purpose:		Shows both text and an icon in a cell.
//
//  Created by Allen Smith on 2/24/05.
//  Copyright 2005. All rights reserved.
//==============================================================================
#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN


////////////////////////////////////////////////////////////////////////////////
//
// class IconTextCell
//
////////////////////////////////////////////////////////////////////////////////
@interface IconTextCell : NSTextFieldCell
{
	@private
		NSImage *image;
		CGFloat imagePadding; //amount of space to the left and right of the image.
		BOOL	verticallyCentersTitle;
}

// A badge at the end of the row: an image, and text after it in the given
// color, such as a count. The title gives up the room.
@property (nonatomic, strong, nullable) NSImage *badgeImage;
@property (nonatomic, copy, nullable) NSString *badgeText;
@property (nonatomic, strong, nullable) NSColor *badgeColor;

//Accessors
- (nullable NSImage *)image;
- (CGFloat) imagePadding;
- (BOOL) verticallyCentersTitle;

- (void) setImage:(nullable NSImage *)newImage;
- (void) setImagePadding:(CGFloat)newAmount;
- (void) setVerticallyCentersTitle:(BOOL)flag;

@end

NS_ASSUME_NONNULL_END

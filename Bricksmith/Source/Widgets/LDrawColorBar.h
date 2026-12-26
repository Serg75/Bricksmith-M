//==============================================================================
//
// File:		LDrawColorBar.m
//
// Purpose:		Color view used to display an LDraw color. It's just a big
//				rectangle; that's it. You can view the one and only specimen of
//				this widget in the LDrawColorPanelController (the big thing at
//				the top).
//
//  Created by Allen Smith on 2/27/05.
//  Copyright (c) 2005. All rights reserved.
//==============================================================================
#import <Cocoa/Cocoa.h>

#import <LDrawCore/LDrawColorLibrary.h>

NS_ASSUME_NONNULL_BEGIN

////////////////////////////////////////////////////////////////////////////////
//
// Closs:		LDrawColorBar
//
////////////////////////////////////////////////////////////////////////////////
@interface LDrawColorBar : NSView <LDrawColorable>
{
	LDrawColor  *color;
	NSColor     *nsColor;
}

@end

NS_ASSUME_NONNULL_END

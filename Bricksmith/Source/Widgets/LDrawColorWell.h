//==============================================================================
//
// File:		LDrawColorWell.h
//
// Purpose:		Provides a means of choosing an LDraw color for an element.
//
//  Created by Allen Smith on 2/27/05.
//  Copyright 2005. All rights reserved.
//==============================================================================
#import <Cocoa/Cocoa.h>

#import <LDrawCore/LDrawColorLibrary.h>

NS_ASSUME_NONNULL_BEGIN

////////////////////////////////////////////////////////////////////////////////
//
// Class:		LDrawColorWell
//
////////////////////////////////////////////////////////////////////////////////
@interface LDrawColorWell : NSButton <LDrawColorable>
{
	LDrawColor  *color;
	NSColor     *nsColor;
}

//Active color well
+ (nullable LDrawColorWell *) activeColorWell;
+ (void) setActiveColorWell:(nullable LDrawColorWell *)newWell;

//Actions
- (void) changeLDrawColorWell:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END

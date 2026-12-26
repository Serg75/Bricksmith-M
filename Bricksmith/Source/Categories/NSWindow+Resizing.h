//==============================================================================
//
// Category: NSWindow+Resizing.h
//
//		Convenient window utility methods.
//
//  Created by Allen Smith on 3/12/05.
//  Copyright 2005. All rights reserved.
//==============================================================================
#import <Cocoa/Cocoa.h>


@interface NSWindow (Resizing)

- (NSRect) frameRectForContentSize:(NSSize)newSize;
- (void) resizeToSize:(NSSize)newSize animate:(BOOL)animate;

@end

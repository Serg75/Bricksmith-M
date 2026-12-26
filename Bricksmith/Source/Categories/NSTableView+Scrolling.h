//==============================================================================
//
// File:		NSTableView+Scrolling.h
//
// Purpose:		NSTableView added functionality.
//
// Modified:	04/01/2012 Allen Smith. Creation Date.
//
//==============================================================================
#import <Cocoa/Cocoa.h>


@interface NSTableView (Scrolling)

- (void) scrollRowToCenter:(NSInteger)rowIndex;

@end

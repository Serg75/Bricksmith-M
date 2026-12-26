//
//  SearchPanel.h
//  Bricksmith
//
//  Created by Robin Macharg on 06/02/2014.
//

#import <Cocoa/Cocoa.h>
#import "LDrawColorWell.h"
#import <LDrawEditing/LDrawSearch.h>

NS_ASSUME_NONNULL_BEGIN

@interface SearchPanelController : NSWindowController <NSWindowDelegate, NSDraggingDestination>
{
	__weak IBOutlet NSMatrix		*scopeMatrix;
	__weak IBOutlet NSMatrix		*colorMatrix;
	__weak IBOutlet LDrawColorWell	*colorWell;
	__weak IBOutlet NSMatrix		*findTypeMatrix;
	__weak IBOutlet NSButton		*searchInsideLSynthContainers;
	__weak IBOutlet NSButton		*searchHiddenParts;
	__weak IBOutlet NSTextField		*partName;
	__weak IBOutlet NSTextField		*warningText;
}

//Initialization
+ (SearchPanelController *) searchPanel;

// Accessors
+ (BOOL) isVisible;

// Actions
- (IBAction)doSearchAndSelect:(nullable id)sender;
- (IBAction)scopeChanged:(nullable id)sender;
- (IBAction)colorOptionChanged:(nullable id)sender;
- (IBAction)findTypeOptionChanged:(nullable id)sender;

// Utility
- (void) updateInterfaceForSelection:(nullable NSArray *)selectedObjects;

@end

NS_ASSUME_NONNULL_END

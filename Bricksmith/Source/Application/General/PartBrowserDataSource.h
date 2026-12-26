//==============================================================================
//
// File:		PartBrowserDataSource.h
//
// Purpose:		Provides a standardized data source for part browser interface.
//
//  Created by Allen Smith on 2/17/05.
//  Copyright 2005. All rights reserved.
//==============================================================================
#import <Cocoa/Cocoa.h>

#import <LDrawFeatures/LDrawPartBrowserModel.h>

#import "LDrawView.h"

@class LDrawColor;
@class LDrawDocument;
@class LDrawViewerContainer;
@class LDrawPartLibrary;
@class PartBrowserLimitBar;
@class PartColorStripView;

NS_ASSUME_NONNULL_BEGIN

// Posted when a browser's selected part changes. Object is the browser.
extern NSString * const PartBrowserSelectionDidChangeNotification;

////////////////////////////////////////////////////////////////////////////////
//
// class PartBrowserDataSource
//
////////////////////////////////////////////////////////////////////////////////
@interface PartBrowserDataSource : NSObject <NSOutlineViewDelegate, NSOutlineViewDataSource, NSTableViewDelegate,
											 NSMenuDelegate>
{
	__weak IBOutlet NSButton		*searchAllCategoriesButton;
	__weak IBOutlet NSButton		*searchSelectedCategoryButton;
	__weak IBOutlet NSSearchField	*searchField;

	__weak IBOutlet NSOutlineView	*categoryTable;
	__weak IBOutlet NSTableView		*partsTable;
	__weak IBOutlet LDrawView		*partPreview;
	__weak IBOutlet LDrawViewerContainer	*partPreviewViewport;
	__weak IBOutlet NSButton		*zoomInButton;
	__weak IBOutlet NSButton		*zoomOutButton;
	__weak IBOutlet NSButton		*addRemoveFavoriteButton;
	__weak IBOutlet NSButton		*insertButton;
	__weak IBOutlet NSMenu			*contextualMenu;

	NSArray				*topLevelObjects;	// holds NIB objects

	__weak LDrawPartLibrary	*partLibrary; //weak reference to the shared part catalog.
	NSString				*selectedCategory;
	NSArray 				*categoryList;
	NSMutableArray  		*tableDataSource;
	LDrawPartBrowserSearchMode	searchMode;
	LDrawPartBrowserModel	*browserModel;

	// Parts limit
	PartBrowserLimitBar		*limitBar;			// over the list while a limit or a set is shown
	PartColorStripView		*colorStrip;		// under the preview
	NSPopUpButton			*colorFilterButton;	// in the bottom bar
	BOOL					 showsAllParts;		// the bar's Show All
	BOOL					 filtersByCurrentColor;	// the color filter follows the Colors window
	NSMutableDictionary		*swatches;			// images by color code
}

// The model whose window holds this browser, or nil for the shared panel.
@property (nonatomic, weak, nullable) LDrawDocument *document;

//Accessors
- (NSString *) category;
- (nullable NSString *) selectedPartName;
- (LDrawColor *) insertionColor;

- (void) setPartLibrary:(LDrawPartLibrary *)partLibraryIn;
- (BOOL) loadCategory:(NSString *)newCategory;
- (void) setCategoryList:(NSArray *)categoryList;
- (void) setTableDataSource:(NSMutableArray *) partsInCategory;

//Actions
- (IBAction) searchAllCategoriesButtonClicked:(nullable id)sender;
- (IBAction) searchSelectedCategoryButtonClicked:(nullable id)sender;
- (IBAction) addPartClicked:(nullable id)sender;
- (IBAction) addFavoriteClicked:(nullable id)sender;
- (void) doubleClickedInPartTable:(nullable id)sender;
- (IBAction) removeFavoriteClicked:(nullable id)sender;
- (IBAction) searchFieldChanged:(nullable id)sender;

//Notifications
- (void) sharedPartCatalogDidChange:(NSNotification *)notification;

//Utilities
- (NSUInteger) indexOfPartNamed:(nullable NSString *)searchName;
- (void) performSearch;
- (void) setConstraints;
- (void) scrollSelectedCategoryToCenter;
- (void) syncSelectionAndCategoryDisplayed;
- (void) syncSelectionAndPartDisplayed;
- (BOOL) writeSelectedPartToPasteboard:(NSPasteboard *)pasteboard;

@end

NS_ASSUME_NONNULL_END

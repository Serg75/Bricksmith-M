//==============================================================================
//
// File:		PreferencesDialogController.m
//
// Purpose:		Handles the user interface between the application and its
//				preferences file.
//
// Notes:		The window lists its panes in a sidebar on the left and shows
//				the selected pane on the right. Each pane is built in code by a
//				make...Pane method. To add a pane, add its identifier to
//				-init and build it there, give it an icon in SymbolNameForPane,
//				and name it in Localizable.strings under its identifier.
//
//				Preference keys live in LDrawKeys.h. Give a new key a default
//				in +ensureDefaults or in LDrawPreferences.
//
//  Created by Allen Smith on 2/14/05.
//  Copyright 2005. All rights reserved.
//==============================================================================
#import "PreferencesDialogController.h"

#import <LDrawCore/LDrawCoreRenderer.h>
#import <LDrawCore/LDrawGroupable.h>
#import <LDrawCore/LDrawKeys.h>
#import <LDrawCore/LDrawLSynthConfigSource.h>
#import <LDrawCore/LDrawModel.h>
#import <LDrawCore/LDrawPartLibrary.h>
#import <LDrawCore/LDrawPartOverride.h>
#import <LDrawCore/LDrawPaths.h>
#import <LDrawCore/LDrawRegex.h>

#import <LDrawFeatures/LDrawGrid.h>
#import <LDrawFeatures/LDrawLSynthPanelModel.h>
#import <LDrawFeatures/LDrawPartListOrientations.h>
#import <LDrawFeatures/LDrawPartOverridePresentation.h>
#import <LDrawFeatures/LDrawPreferences.h>
#import <LDrawFeatures/LDrawStepPartList.h>
#import <LDrawFeatures/LSynthConfiguration.h>
#import <LDrawLibraryUpdate/LDrawLibraryUpdatePolicy.h>
#import <LDrawRebrickable/LDrawRebrickableUpdater.h>

#import "LDrawApplication.h"
#import "LDrawHostChrome.h"
#import "PartLibraryController.h"
#import "PartsLimitManager.h"
#import "PartsUpdateController.h"
#import "PreferencesForm.h"
#import "UserDefaultsCategory.h"

// Pane identifiers. They are also the Localizable.strings keys of the pane
// names, and the value saved under PREFERENCES_LAST_TAB_DISPLAYED.
static NSString * const PreferencesPaneGeneral	= @"PreferencesTabGeneral";
static NSString * const PreferencesPaneMouse	= @"PreferencesTabMouse";
static NSString * const PreferencesPaneSteps	= @"PreferencesTabSteps";
static NSString * const PreferencesPaneParts	= @"PreferencesTabParts";
static NSString * const PreferencesPaneColors	= @"PreferencesTabStyles";
static NSString * const PreferencesPaneLSynth	= @"PreferencesTabLSynth";

#define PREFERENCES_WINDOW_AUTOSAVE_NAME	@"PreferencesWindow"

static const CGFloat kSidebarWidth		= 180;
static const CGFloat kMinWindowHeight	= 320;

// Where the parts list reads its part orientations, as stored under
// STEP_PART_LIST_ORIENTATIONS_SOURCE_KEY and used as menu tags.
typedef NS_ENUM(NSInteger, StepPartListOrientationsSource)
{
	StepPartListOrientationsBricksmith	= 0,
	StepPartListOrientationsLPub		= 1,
	StepPartListOrientationsFile		= 2
};

// The tag of the menu item that opens a file chooser. Never stored.
static const NSInteger kStepPartListOrientationsChooseTag = -1;

static inline NSData *archivedData(id object) {
	return [NSKeyedArchiver archivedDataWithRootObject:object requiringSecureCoding:NO error:nil];
}

/// Maps LDrawHostChrome colorFallbackForPreferenceKey: to NSColor.
static NSColor *FallbackColorForPreferenceKey(NSString *key)
{
	switch([LDrawHostChrome colorFallbackForPreferenceKey:key])
	{
		case LDrawHostColorFallbackControlBackground:
			return [NSColor controlBackgroundColor];
		case LDrawHostColorFallbackText:
			return [NSColor textColor];
		case LDrawHostColorFallbackSystemBlue:
			return [NSColor systemBlueColor];
		case LDrawHostColorFallbackTeal:
		{
			float rgba[4];
			[LDrawHostChrome getTealSyntaxColorRGBA:rgba];
			return [NSColor colorWithDeviceRed:rgba[0] green:rgba[1] blue:rgba[2] alpha:rgba[3]];
		}
		case LDrawHostColorFallbackSystemGreen:
			return [NSColor systemGreenColor];
		case LDrawHostColorFallbackSystemGray:
			return [NSColor systemGrayColor];
		case LDrawHostColorFallbackSystemRed:
			return [NSColor systemRedColor];
	}
	return [NSColor textColor];
}


//========== SymbolNameForPane =================================================
//
// Purpose:		The small sidebar icon of a pane.
//
//==============================================================================
static NSString *SymbolNameForPane(NSString *identifier)
{
	NSDictionary<NSString *, NSString *> *names = @{
		PreferencesPaneGeneral	: @"gearshape",
		PreferencesPaneMouse	: @"computermouse",
		PreferencesPaneSteps	: @"square.stack.3d.up",
		PreferencesPaneParts	: @"shippingbox",
		PreferencesPaneColors	: @"paintpalette",
		PreferencesPaneLSynth	: @"scribble.variable",
	};

	return names[identifier];

}//end SymbolNameForPane


//========== GhostTransparencyMinPercent =======================================
//
// Purpose:		The lowest ghost transparency LDrawModel accepts.
//
//==============================================================================
static NSInteger GhostTransparencyMinPercent(void)
{
	return lroundf((1.0f - LDRAW_MAX_GHOST_ALPHA) * 100.0f);

}//end GhostTransparencyMinPercent


//========== GhostTransparencyMaxPercent =======================================
//
// Purpose:		The highest ghost transparency LDrawModel accepts.
//
//==============================================================================
static NSInteger GhostTransparencyMaxPercent(void)
{
	return lroundf((1.0f - LDRAW_MIN_GHOST_ALPHA) * 100.0f);

}//end GhostTransparencyMaxPercent


//========== PercentFormatter ==================================================
//
// Purpose:		Accepts whole numbers in a percentage field.
//
//==============================================================================
static NSNumberFormatter *PercentFormatter(void)
{
	NSNumberFormatter *formatter = [[NSNumberFormatter alloc] init];

	[formatter setNumberStyle:NSNumberFormatterDecimalStyle];
	[formatter setMaximumFractionDigits:0];

	return formatter;

}//end PercentFormatter


//========== MouseDraggingNote =================================================
//
// Purpose:		Explains a choice of when parts start to drag.
//
//==============================================================================
static NSString *MouseDraggingNote(LDrawMouseDragBehavior behavior)
{
	switch(behavior)
	{
		case LDrawMouseDraggingOff:
			return NSLocalizedString(@"Parts move only with the keyboard. Dragging spins the model.", nil);
		case LDrawMouseDraggingBeginImmediately:
			return NSLocalizedString(@"To spin the model instead, hold ⌘ and drag.", nil);
		case LDrawMouseDraggingBeginAfterDelay:
			return NSLocalizedString(@"To spin the model, drag right away. Works like Bricksmith 1.x.", nil);
		case LDrawMouseDraggingImmediatelyInOrthoNeverInPerspective:
			return NSLocalizedString(@"Parts never drag in the 3D perspective view. Works like MLCad.", nil);
	}
	return @"";

}//end MouseDraggingNote


//========== RightButtonNote ===================================================
//
// Purpose:		Explains a choice of what the right mouse button does.
//
//==============================================================================
static NSString *RightButtonNote(LDrawRightButtonBehavior behavior)
{
	switch(behavior)
	{
		case LDrawRightButtonContextual:
			return NSLocalizedString(@"Hold ⌘ and drag to rotate the view.", nil);
		case LDrawRightButtonRotates:
			return NSLocalizedString(@"The context menu is not available.", nil);
	}
	return @"";

}//end RightButtonNote


//========== MouseWheelNote ====================================================
//
// Purpose:		Explains a choice of what the scroll wheel does.
//
//==============================================================================
static NSString *MouseWheelNote(LDrawMouseWheelBehavior behavior)
{
	switch(behavior)
	{
		case LDrawMouseWheelScrolls:
			return NSLocalizedString(@"Hold Option to zoom.", nil);
		case LDrawMouseWheelZooms:
			return NSLocalizedString(@"The wheel always zooms instead of scrolling.", nil);
	}
	return @"";

}//end MouseWheelNote


//========== RotateStyleNote ===================================================
//
// Purpose:		Explains a choice of how dragging rotates the camera.
//
//==============================================================================
static NSString *RotateStyleNote(LDrawRotateStyle style)
{
	switch(style)
	{
		case LDrawRotateStyleTrackball:
			return NSLocalizedString(@"Dragging spins the model like a trackball. "
									 @"The model can turn to any angle.", nil);
		case LDrawRotateStyleTurntable:
			return NSLocalizedString(@"The model's base never turns to face left or right, "
									 @"as if the model stood on a turntable.", nil);
	}
	return @"";

}//end RotateStyleNote


//========== MarkColorComponents ===============================================
//
// Purpose:		The sRGB red, green and blue of a color well's color, as the
//				mark color keys keep them.
//
//==============================================================================
static NSArray<NSNumber *> *MarkColorComponents(NSColor *color)
{
	NSColor *rgb = [color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: color;

	return @[@([rgb redComponent]), @([rgb greenComponent]), @([rgb blueComponent])];
}


@interface PreferencesDialogController () <NSWindowDelegate, NSToolbarDelegate,
										   NSTableViewDataSource, NSTableViewDelegate,
										   NSTextFieldDelegate>
{
	NSWindow										*preferencesWindow;
	NSTableView										*sidebarTable;
	NSView											*detailView;
	NSArray<NSString *>								*paneIdentifiers;
	NSDictionary<NSString *, NSScrollView *>		*panes;
	NSString										*selectedPaneIdentifier;

	// General Pane
	NSTextField		*LDrawPathTextField;
	NSTextField		*libraryUpdateNote;
	NSButton		*libraryUpdateButton;
	NSPopUpButton	*libraryUpdateModePopUp;
	NSTextField		*partOverridesPathField;
	NSTextField		*partOverridesNote;
	NSButton		*partOverridesClearButton;
	NSButton		*partOverridesShowButton;
	NSTextField		*gridSpacingFineField;
	NSTextField		*gridSpacingMediumField;
	NSTextField		*gridSpacingCoarseField;

	// Mouse Pane
	NSPopUpButton	*mouseDraggingPopUp;
	NSPopUpButton	*rightButtonPopUp;
	NSPopUpButton	*mouseWheelPopUp;
	NSPopUpButton	*rotateModePopUp;
	NSTextField		*mouseDraggingNote;
	NSTextField		*rightButtonNote;
	NSTextField		*mouseWheelNote;
	NSTextField		*rotateModeNote;

	// Steps Pane
	NSSwitch		*stepSelectionGoesBackSwitch;
	NSSwitch		*hideRemovedGroupsInStepsSwitch;
	NSSwitch		*ghostRemovedGroupsSwitch;
	NSSwitch		*ghostPreviousStepsSwitch;
	NSSlider		*ghostTransparencySlider;
	NSTextField		*ghostTransparencyText;
	NSSwitch		*stepPartListShowSwitch;
	NSSwitch		*stepPartListSubmodelsSwitch;
	NSSwitch		*stepPartListFollowsStepSwitch;
	NSSwitch		*stepPartListLPubScaleSwitch;
	NSSwitch		*stepPageBoldOutlinesSwitch;
	NSSwitch		*stepCalloutsAutomaticSwitch;
	NSPopUpButton	*stepPartListOrientationsPopUp;
	NSTextField		*stepPartListOrientationsField;

	// Parts Pane
	NSPopUpButton	*partsLimitBrowserPopUp;
	NSSwitch		*partsLimitMarksSwitch;
	NSPopUpButton	*partsLimitMarkStylePopUp;
	NSColorWell		*partsLimitNotAvailableWell;
	NSColorWell		*partsLimitTooManyWell;
	NSSwitch		*partsLimitDimsSwitch;
	NSTextField		*partsDataNote;
	NSButton		*partsDataButton;
	NSPopUpButton	*partsDataIntervalPopUp;

	// Colors Pane
	NSColorWell		*backgroundColorWell;
	NSColorWell		*modelsColorWell;
	NSColorWell		*stepsColorWell;
	NSColorWell		*partsColorWell;
	NSColorWell		*primitivesColorWell;
	NSColorWell		*colorsColorWell;
	NSColorWell		*commentsColorWell;
	NSColorWell		*unknownColorWell;

	// LSynth Pane
	NSTextField		*lsynthExecutablePath;
	NSTextField		*lsynthConfigurationPath;
	NSSwitch		*lsynthShowBasicPartsList;
	NSPopUpButton	*lsynthSelectionModePopUp;
	NSSlider		*lsynthTransparencySlider;
	NSTextField		*lsynthTransparencyText;
	NSColorWell		*lsynthSelectionColorWell;
	NSSwitch		*lsynthSaveSynthesizedParts;
}

@end


@implementation PreferencesDialogController

//The shared preferences window. We need to store this reference here so that
// we can simply bring the window to the front when it is already onscreen,
// rather than accidentally creating a whole new one.
PreferencesDialogController *preferencesDialog = nil;


#pragma mark -
#pragma mark INITIALIZATION
#pragma mark -

//---------- doPreferences -------------------------------------------[static]--
//
// Purpose:		Show the preferences window.
//
//------------------------------------------------------------------------------
+ (void) doPreferences
{
	if(preferencesDialog == nil)
		preferencesDialog = [[PreferencesDialogController alloc] init];

	[preferencesDialog showPreferencesWindow];

}//end doPreferences


//========== init ==============================================================
//
// Purpose:		Builds the panes and the window, and shows the pane last seen.
//
//==============================================================================
- (instancetype) init
{
	self = [super init];
	if(self == nil)
		return nil;

	NSString *lastIdentifier = [[NSUserDefaults standardUserDefaults] stringForKey:PREFERENCES_LAST_TAB_DISPLAYED];

	paneIdentifiers = @[PreferencesPaneGeneral,
						PreferencesPaneMouse,
						PreferencesPaneSteps,
						PreferencesPaneParts,
						PreferencesPaneColors,
						PreferencesPaneLSynth];

	panes = @{
		PreferencesPaneGeneral	: [self makeGeneralPane],
		PreferencesPaneMouse	: [self makeMousePane],
		PreferencesPaneSteps	: [self makeStepsPane],
		PreferencesPaneParts	: [self makePartsPane],
		PreferencesPaneColors	: [self makeColorsPane],
		PreferencesPaneLSynth	: [self makeLSynthPane],
	};

	[self makeWindow];

	if([paneIdentifiers containsObject:lastIdentifier] == NO)
		lastIdentifier = PreferencesPaneGeneral;

	if([preferencesWindow setFrameUsingName:PREFERENCES_WINDOW_AUTOSAVE_NAME] == NO)
		[preferencesWindow center];

	[self selectPaneWithIdentifier:lastIdentifier];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(stepPartListDidChange:)
												 name:LDrawStepPartListDidChangeNotification
											   object:nil];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(partsLimitMarksDidChange:)
												 name:PartsLimitMarksDidChangeNotification
											   object:nil];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(partsDataUpdateDidEnd:)
												 name:PartsDataUpdateDidEndNotification
											   object:nil];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(setLibraryUpdateValues)
												 name:PartsUpdateStateDidChangeNotification
											   object:nil];

	return self;

}//end init


//========== makeWindow ========================================================
//
// Purpose:		Makes the window: the pane list on the left, the pane on the
//				right.
//
// Notes:		The empty toolbar puts the pane name in the title bar, to the
//				right of the sidebar.
//
//==============================================================================
- (void) makeWindow
{
	NSSplitViewController	*splitController	= [[NSSplitViewController alloc] init];
	NSViewController		*sidebarController	= [[NSViewController alloc] init];
	NSViewController		*detailController	= [[NSViewController alloc] init];
	NSSplitViewItem			*sidebarItem		= nil;
	NSSplitViewItem			*detailItem			= nil;
	NSToolbar				*toolbar			= [[NSToolbar alloc] initWithIdentifier:@"Preferences"];
	NSWindowStyleMask		 styleMask			= (  NSWindowStyleMaskTitled
												   | NSWindowStyleMaskClosable
												   | NSWindowStyleMaskFullSizeContentView);
	CGFloat					 windowWidth		= 0;

	detailView = [[NSView alloc] init];
	[sidebarController setView:[self makeSidebar]];
	[detailController setView:detailView];

	sidebarItem = [NSSplitViewItem sidebarWithViewController:sidebarController];
	[sidebarItem setCanCollapse:NO];
	[sidebarItem setMinimumThickness:kSidebarWidth];
	[sidebarItem setMaximumThickness:kSidebarWidth];

	detailItem = [NSSplitViewItem splitViewItemWithViewController:detailController];
	[detailItem setMinimumThickness:PreferencesFormPaneWidth];

	[splitController addSplitViewItem:sidebarItem];
	[splitController addSplitViewItem:detailItem];
	windowWidth = kSidebarWidth + [[splitController splitView] dividerThickness] + PreferencesFormPaneWidth;

	preferencesWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, windowWidth, 480)
													styleMask:styleMask
													  backing:NSBackingStoreBuffered
														defer:YES];
	[preferencesWindow setReleasedWhenClosed:NO];
	[preferencesWindow setTabbingMode:NSWindowTabbingModeDisallowed];
	[preferencesWindow setDelegate:self];
	[preferencesWindow setContentViewController:splitController];
	[preferencesWindow setContentSize:NSMakeSize(windowWidth, 480)];
	[preferencesWindow setAutorecalculatesKeyViewLoop:YES];

	[toolbar setDelegate:self];
	[toolbar setAllowsUserCustomization:NO];
	[toolbar setDisplayMode:NSToolbarDisplayModeIconOnly];
	[preferencesWindow setToolbar:toolbar];
	[preferencesWindow setToolbarStyle:NSWindowToolbarStyleUnified];

}//end makeWindow


//========== makeSidebar =======================================================
//
// Purpose:		Makes the list of panes.
//
//==============================================================================
- (NSView *) makeSidebar
{
	NSScrollView	*scrollView	= [[NSScrollView alloc] init];
	NSTableColumn	*column		= [[NSTableColumn alloc] initWithIdentifier:@"Pane"];

	sidebarTable = [[NSTableView alloc] init];
	[sidebarTable setStyle:NSTableViewStyleSourceList];
	[sidebarTable setRowSizeStyle:NSTableViewRowSizeStyleMedium];
	[sidebarTable setHeaderView:nil];
	[sidebarTable addTableColumn:column];
	[sidebarTable setColumnAutoresizingStyle:NSTableViewLastColumnOnlyAutoresizingStyle];
	[sidebarTable setAllowsEmptySelection:NO];
	[sidebarTable setDataSource:self];
	[sidebarTable setDelegate:self];

	[scrollView setDocumentView:sidebarTable];
	[scrollView setDrawsBackground:NO];
	[scrollView setHasVerticalScroller:YES];
	[scrollView setAutohidesScrollers:YES];

	return scrollView;

}//end makeSidebar


//========== makeGeneralPane ===================================================
//
// Purpose:		The LDraw folder and the grid spacing.
//
//==============================================================================
- (NSScrollView *) makeGeneralPane
{
	NSString	*folderNote		= NSLocalizedString(@"The folder holds the LDraw part definitions in its \"p\" "
													@"and \"parts\" folders. Download it from www.ldraw.org. "
													@"Parts updates come from library.ldraw.org.", nil);
	NSString	*reloadNote		= NSLocalizedString(@"Read the folder again after you add parts to it.", nil);
	NSString	*gridNote		= NSLocalizedString(@"How far parts move along the studs. A 1 × 1 brick is "
													@"20 units wide and 24 units tall.", nil);
	SEL			 gridAction		= @selector(gridSpacingChanged:);
	NSButton	*chooseButton	= nil;
	NSButton	*reloadButton	= nil;
	NSView		*folderRow		= nil;
	NSView		*reloadRow		= nil;
	NSArray		*folderRows		= nil;
	NSView		*folderSection	= nil;
	NSView		*gridSection	= nil;

	LDrawPathTextField = [PreferencesForm pathFieldWithPlaceholder:nil];
	[LDrawPathTextField setTarget:self];
	[LDrawPathTextField setAction:@selector(pathTextFieldChanged:)];

	// Only Return sets a typed path, since that reloads every part.
	[[LDrawPathTextField cell] setSendsActionOnEndEditing:NO];

	chooseButton = [PreferencesForm buttonWithTitle:NSLocalizedString(@"Choose…", nil)
											 target:self
											 action:@selector(chooseLDrawFolder:)];
	reloadButton = [PreferencesForm buttonWithTitle:NSLocalizedString(@"Reload Parts", nil)
											 target:self
											 action:@selector(reloadParts:)];

	folderRow = [PreferencesForm rowWithContent:[PreferencesForm controlGroup:@[LDrawPathTextField, chooseButton]]];
	reloadRow = [PreferencesForm rowWithTitle:NSLocalizedString(@"Part catalog", nil)
										 note:reloadNote
									  control:reloadButton
									noteField:NULL];

	folderRows		= [@[folderRow, reloadRow] arrayByAddingObjectsFromArray:[self makeLibraryUpdateRows]];
	folderSection	= [PreferencesForm sectionWithTitle:NSLocalizedString(@"LDraw Folder", nil)
												   rows:folderRows
												 footer:folderNote];

	gridSpacingFineField	= [PreferencesForm numberFieldWithWidth:60 target:self action:gridAction];
	gridSpacingMediumField	= [PreferencesForm numberFieldWithWidth:60 target:self action:gridAction];
	gridSpacingCoarseField	= [PreferencesForm numberFieldWithWidth:60 target:self action:gridAction];

	gridSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"Grid Spacing", nil)
											   rows:@[[self gridRowWithTitle:NSLocalizedString(@"Fine", nil)
																	   field:gridSpacingFineField],
													  [self gridRowWithTitle:NSLocalizedString(@"Medium", nil)
																	   field:gridSpacingMediumField],
													  [self gridRowWithTitle:NSLocalizedString(@"Coarse", nil)
																	   field:gridSpacingCoarseField]]
											 footer:gridNote];

	return [PreferencesForm paneWithSections:@[folderSection, [self makePartOverridesSection], gridSection]];

}//end makeGeneralPane


//========== makeLibraryUpdateRows =============================================
//
// Purpose:		The update the LDraw folder holds, and whether a launch looks
//				for a newer one.
//
//==============================================================================
- (NSArray<NSView *> *) makeLibraryUpdateRows
{
	NSArray<NSString *>	*modeTitles	= @[NSLocalizedString(@"Never", nil),
										NSLocalizedString(@"Ask before installing", nil),
										NSLocalizedString(@"Install without asking", nil)];
	NSArray<NSNumber *>	*modeTags	= @[@(LDrawLibraryUpdateModeNever),
										@(LDrawLibraryUpdateModeAsk),
										@(LDrawLibraryUpdateModeInstall)];
	NSTextField			*note		= nil;
	NSView				*updateRow	= nil;
	NSView				*modeRow	= nil;

	libraryUpdateButton = [PreferencesForm buttonWithTitle:NSLocalizedString(@"Check Now", nil)
													target:[PartsUpdateController sharedController]
													action:@selector(checkForPartsUpdate:)];

	libraryUpdateModePopUp = [PreferencesForm popUpWithTitles:modeTitles
														 tags:modeTags
													   target:self
													   action:@selector(libraryUpdateModeChanged:)];

	updateRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Parts update", nil)
										   note:nil
										control:libraryUpdateButton
									  noteField:&note];
	modeRow		= [PreferencesForm rowWithTitle:NSLocalizedString(@"Look for updates at launch", nil)
										control:libraryUpdateModePopUp];

	libraryUpdateNote = note;
	return @[updateRow, modeRow];

}//end makeLibraryUpdateRows


//========== makePartOverridesSection ==========================================
//
// Purpose:		The folder of parts that replace library parts.
//
//==============================================================================
- (NSView *) makePartOverridesSection
{
	NSString	*footer			= NSLocalizedString(@"Bricksmith uses a part in this folder instead of the library "
													@"part of the same name. Lay it out like the LDraw folder, with "
													@"parts and p folders. High versions go in parts/48 and p/48, "
													@"low ones in parts/8 and p/8. To see a file you changed, turn "
													@"View > Use Part Overrides off and on.", nil);
	NSButton	*chooseButton	= nil;
	NSView		*folderRow		= nil;
	NSView		*partsRow		= nil;
	NSTextField	*note			= nil;

	partOverridesPathField = [PreferencesForm pathFieldWithPlaceholder:NSLocalizedString(@"None", nil)];
	[partOverridesPathField setTarget:self];
	[partOverridesPathField setAction:@selector(partOverridesPathFieldChanged:)];

	// Only Return sets a typed path, since that reloads every part.
	[[partOverridesPathField cell] setSendsActionOnEndEditing:NO];

	chooseButton = [PreferencesForm buttonWithTitle:NSLocalizedString(@"Choose…", nil)
											 target:self
											 action:@selector(choosePartOverridesFolder:)];
	partOverridesClearButton = [PreferencesForm buttonWithTitle:NSLocalizedString(@"Clear", nil)
														 target:self
														 action:@selector(clearPartOverridesFolder:)];
	partOverridesShowButton = [PreferencesForm buttonWithTitle:NSLocalizedString(@"Show in Finder", nil)
														target:[LDrawApplication sharedPartLibraryController]
														action:@selector(showPartOverridesFolder:)];

	folderRow = [PreferencesForm rowWithContent:[PreferencesForm controlGroup:@[partOverridesPathField, chooseButton,
																				partOverridesClearButton]]];
	partsRow = [PreferencesForm rowWithTitle:NSLocalizedString(@"Parts", nil)
										note:nil
									 control:partOverridesShowButton
								   noteField:&note];
	partOverridesNote = note;

	return [PreferencesForm sectionWithTitle:NSLocalizedString(@"Part Overrides", nil)
										rows:@[folderRow, partsRow]
									  footer:footer];

}//end makePartOverridesSection


//========== gridRowWithTitle:field: ===========================================
//
// Purpose:		A grid spacing row: the field and its unit.
//
//==============================================================================
- (NSView *) gridRowWithTitle:(NSString *)title field:(NSTextField *)field
{
	NSTextField *unit = [PreferencesForm unitLabelWithString:NSLocalizedString(@"LDU", nil)];

	return [PreferencesForm rowWithTitle:title control:[PreferencesForm controlGroup:@[field, unit]]];

}//end gridRowWithTitle:field:


//========== makeMousePane =====================================================
//
// Purpose:		How the mouse drags parts and moves the view.
//
//==============================================================================
- (NSScrollView *) makeMousePane
{
	NSString	*orthoNote		= NSLocalizedString(@"Front, Top and the other flat views are orthographic.", nil);
	NSTextField	*draggingNote	= nil;
	NSTextField	*buttonNote		= nil;
	NSTextField	*wheelNote		= nil;
	NSTextField	*rotateNote		= nil;
	NSView		*draggingRow	= nil;
	NSView		*buttonRow		= nil;
	NSView		*wheelRow		= nil;
	NSView		*rotateRow		= nil;
	NSView		*partsSection	= nil;
	NSView		*viewSection	= nil;

	mouseDraggingPopUp = [PreferencesForm popUpWithTitles:@[NSLocalizedString(@"Immediately", nil),
															NSLocalizedString(@"After a short delay", nil),
															NSLocalizedString(@"In orthographic views only", nil),
															NSLocalizedString(@"Never", nil)]
													 tags:@[@(LDrawMouseDraggingBeginImmediately),
															@(LDrawMouseDraggingBeginAfterDelay),
															@(LDrawMouseDraggingImmediatelyInOrthoNeverInPerspective),
															@(LDrawMouseDraggingOff)]
												   target:self
												   action:@selector(mouseDraggingChanged:)];

	rightButtonPopUp = [PreferencesForm popUpWithTitles:@[NSLocalizedString(@"Shows the context menu", nil),
														  NSLocalizedString(@"Rotates the view", nil)]
												   tags:@[@(LDrawRightButtonContextual),
														  @(LDrawRightButtonRotates)]
												 target:self
												 action:@selector(rightButtonChanged:)];

	mouseWheelPopUp = [PreferencesForm popUpWithTitles:@[NSLocalizedString(@"Scrolls", nil),
														 NSLocalizedString(@"Zooms", nil)]
												  tags:@[@(LDrawMouseWheelScrolls),
														 @(LDrawMouseWheelZooms)]
												target:self
												action:@selector(mouseWheelChanged:)];

	rotateModePopUp = [PreferencesForm popUpWithTitles:@[NSLocalizedString(@"Turntable", nil),
														 NSLocalizedString(@"Trackball", nil)]
												  tags:@[@(LDrawRotateStyleTurntable),
														 @(LDrawRotateStyleTrackball)]
												target:self
												action:@selector(rotateModeChanged:)];

	draggingRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Start dragging parts", nil)
										   note:nil
										control:mouseDraggingPopUp
									  noteField:&draggingNote];
	buttonRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Right button", nil)
										   note:nil
										control:rightButtonPopUp
									  noteField:&buttonNote];
	wheelRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Scroll wheel", nil)
										   note:nil
										control:mouseWheelPopUp
									  noteField:&wheelNote];
	rotateRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Camera rotation", nil)
										   note:nil
										control:rotateModePopUp
									  noteField:&rotateNote];

	mouseDraggingNote	= draggingNote;
	rightButtonNote		= buttonNote;
	mouseWheelNote		= wheelNote;
	rotateModeNote		= rotateNote;

	partsSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"Parts", nil)
												rows:@[draggingRow]
											  footer:orthoNote];
	viewSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"3D View", nil)
											   rows:@[buttonRow, wheelRow, rotateRow]
											 footer:nil];

	return [PreferencesForm paneWithSections:@[partsSection, viewSection]];

}//end makeMousePane


//========== makeStepsPane =====================================================
//
// Purpose:		Step selection, removed groups, ghosts and the step parts list.
//
//==============================================================================
- (NSScrollView *) makeStepsPane
{
	NSString	*selectionNote		= NSLocalizedString(@"Selecting a later step in the file contents always moves "
														@"forward to it. With this off, selecting an earlier step "
														@"leaves the step on display as it is.", nil);
	NSString	*goesBackTitle		= NSLocalizedString(@"Go back to an earlier step when it is selected", nil);
	NSString	*groupsNote			= NSLocalizedString(@"Parts in an MLCAD group disappear once you reach a step "
														@"that removes the group. The All view always applies every "
														@"removal; a ghost draws the group see-through there instead "
														@"of dropping it, and you can still select it.", nil);
	NSString	*previousNote		= NSLocalizedString(@"Only the current step draws solid. Everything built before "
														@"it stays on screen see-through, so the new parts stand out. "
														@"You can still select the ghosts.", nil);
	NSString	*ghostsNote			= NSLocalizedString(@"How see-through a ghost draws, whether it is a removed "
														@"group or a previous step. Higher is fainter.", nil);
	NSString	*partListNote		= NSLocalizedString(@"A framed list of the parts the current step adds. With "
														@"Draw on LPub3D's page on, it is packed like LPub3D, and "
														@"dragging its edge sizes it for each step. Bold outlines "
														@"draw the parts on the page as printed instructions do.", nil);
	NSString	*calloutsNote		= NSLocalizedString(@"Puts each callout in a free spot near its submodel on "
														@"LPub3D's page. Positions saved in the file are ignored, "
														@"and callouts cannot be dragged.", nil);
	NSString	*showListTitle		= NSLocalizedString(@"Show the step's parts list in Steps view mode", nil);
	NSTextField	*percentLabel		= [PreferencesForm unitLabelWithString:@"%"];
	NSTextField	*orientationsNote	= nil;
	CGFloat		 orientationsWidth	= 0;
	NSView		*transparencyGroup	= nil;
	NSView		*goesBackRow		= nil;
	NSView		*hideRow			= nil;
	NSView		*ghostGroupsRow		= nil;
	NSView		*ghostStepsRow		= nil;
	NSView		*transparencyRow	= nil;
	NSView		*showListRow		= nil;
	NSView		*submodelsRow		= nil;
	NSView		*followsStepRow		= nil;
	NSView		*lpubScaleRow		= nil;
	NSView		*boldOutlinesRow	= nil;
	NSView		*calloutsRow		= nil;
	NSView		*orientationsRow	= nil;
	NSView		*selectionSection	= nil;
	NSView		*groupsSection		= nil;
	NSView		*previousSection	= nil;
	NSView		*ghostsSection		= nil;
	NSView		*partListSection	= nil;
	NSView		*calloutsSection	= nil;

	stepSelectionGoesBackSwitch = [PreferencesForm switchWithTarget:self
															 action:@selector(stepSelectionGoesBackChanged:)];
	hideRemovedGroupsInStepsSwitch = [PreferencesForm switchWithTarget:self
																action:@selector(hideRemovedGroupsInStepsChanged:)];
	ghostRemovedGroupsSwitch = [PreferencesForm switchWithTarget:self
														  action:@selector(ghostRemovedGroupsChanged:)];
	ghostPreviousStepsSwitch = [PreferencesForm switchWithTarget:self
														  action:@selector(ghostPreviousStepsChanged:)];

	ghostTransparencySlider = [PreferencesForm sliderWithMinValue:GhostTransparencyMinPercent()
														 maxValue:GhostTransparencyMaxPercent()
														   target:self
														   action:@selector(ghostTransparencySliderChanged:)];
	ghostTransparencyText = [PreferencesForm numberFieldWithWidth:44
														   target:self
														   action:@selector(ghostTransparencyTextChanged:)];
	[ghostTransparencyText setFormatter:PercentFormatter()];
	transparencyGroup = [PreferencesForm controlGroup:@[ghostTransparencySlider, ghostTransparencyText, percentLabel]];

	stepPartListShowSwitch = [PreferencesForm switchWithTarget:self
														action:@selector(stepPartListShowChanged:)];
	stepPartListSubmodelsSwitch = [PreferencesForm switchWithTarget:self
															 action:@selector(stepPartListSubmodelsChanged:)];
	stepPartListFollowsStepSwitch = [PreferencesForm switchWithTarget:self
															   action:@selector(stepPartListFollowsStepChanged:)];
	stepPartListLPubScaleSwitch = [PreferencesForm switchWithTarget:self
															 action:@selector(stepPartListLPubScaleChanged:)];
	stepPageBoldOutlinesSwitch = [PreferencesForm switchWithTarget:self
															action:@selector(stepPageBoldOutlinesChanged:)];
	stepCalloutsAutomaticSwitch = [PreferencesForm switchWithTarget:self
															 action:@selector(stepCalloutsAutomaticChanged:)];

	// The chosen file is added when the values are shown.
	stepPartListOrientationsPopUp = [PreferencesForm popUpWithTitles:@[NSLocalizedString(@"Bricksmith", nil),
																	   NSLocalizedString(@"LPub3D", nil),
																	   NSLocalizedString(@"Choose File…", nil)]
																tags:@[@(StepPartListOrientationsBricksmith),
																	   @(StepPartListOrientationsLPub),
																	   @(kStepPartListOrientationsChooseTag)]
															  target:self
															  action:@selector(stepPartListOrientationsChanged:)];
	[stepPartListOrientationsPopUp setAutoenablesItems:NO];
	// A fixed width, so a long file name is cut short instead of squeezing the
	// note, whose wrap width is set from the menu's width.
	[[stepPartListOrientationsPopUp cell] setLineBreakMode:NSLineBreakByTruncatingMiddle];
	orientationsWidth = [stepPartListOrientationsPopUp fittingSize].width;
	[[[stepPartListOrientationsPopUp widthAnchor] constraintEqualToConstant:orientationsWidth] setActive:YES];
	orientationsRow = [PreferencesForm rowWithTitle:NSLocalizedString(@"Part orientations", nil)
											   note:nil
											control:stepPartListOrientationsPopUp
										  noteField:&orientationsNote];
	stepPartListOrientationsField = orientationsNote;
	[stepPartListOrientationsField setSelectable:YES];

	goesBackRow		= [PreferencesForm rowWithTitle:goesBackTitle control:stepSelectionGoesBackSwitch];
	hideRow			= [PreferencesForm rowWithTitle:NSLocalizedString(@"Hide in Steps view mode", nil)
											control:hideRemovedGroupsInStepsSwitch];
	ghostGroupsRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Show as ghosts in All view mode", nil)
											control:ghostRemovedGroupsSwitch];
	ghostStepsRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Show as ghosts in Steps view mode", nil)
											control:ghostPreviousStepsSwitch];
	transparencyRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Transparency", nil)
											control:transparencyGroup];
	showListRow		= [PreferencesForm rowWithTitle:showListTitle control:stepPartListShowSwitch];
	submodelsRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Include submodel references", nil)
											control:stepPartListSubmodelsSwitch];
	followsStepRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Draw the icons at the step's own rotation", nil)
											control:stepPartListFollowsStepSwitch];
	lpubScaleRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Draw on LPub3D's page", nil)
											control:stepPartListLPubScaleSwitch];
	boldOutlinesRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Draw bold part outlines on the page", nil)
											control:stepPageBoldOutlinesSwitch];
	calloutsRow		= [PreferencesForm rowWithTitle:NSLocalizedString(@"Place callouts automatically", nil)
											control:stepCalloutsAutomaticSwitch];

	selectionSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"Step Selection", nil)
													rows:@[goesBackRow]
												  footer:selectionNote];
	groupsSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"Removed Groups", nil)
												 rows:@[hideRow, ghostGroupsRow]
											   footer:groupsNote];
	previousSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"Previous Steps", nil)
												   rows:@[ghostStepsRow]
												 footer:previousNote];
	ghostsSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"Ghosts", nil)
												 rows:@[transparencyRow]
											   footer:ghostsNote];
	partListSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"Parts List", nil)
												   rows:@[showListRow, submodelsRow, followsStepRow,
														  lpubScaleRow, boldOutlinesRow, orientationsRow]
												 footer:partListNote];
	calloutsSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"Callouts", nil)
												   rows:@[calloutsRow]
												 footer:calloutsNote];

	return [PreferencesForm paneWithSections:@[selectionSection, groupsSection, previousSection, ghostsSection,
											   partListSection, calloutsSection]];

}//end makeStepsPane


//========== makePartsPane =====================================================
//
// Purpose:		How the Part Browser lists the parts the limit does not allow,
//				the inventories, how the model's parts are marked, and the
//				Rebrickable data.
//
//==============================================================================
- (NSScrollView *) makePartsPane
{
	NSString	*limitNote		= NSLocalizedString(@"Choose the limit in the Parts menu of a model's window, or in "
													@"View > Parts Limit. Only the parts it allows show in the Part "
													@"Browser, and the model's other parts are marked.", nil);
	NSString	*dataNote		= NSLocalizedString(@"Data from Rebrickable.com: which sets were made when, and the "
													@"parts of each. It is kept in Application Support.", nil);
	NSButton	*manageButton	= nil;
	NSView		*browserRow		= nil;
	NSView		*manageRow		= nil;
	NSView		*dataRow		= nil;
	NSView		*intervalRow	= nil;
	NSView		*limitSection	= nil;
	NSView		*marksSection	= nil;
	NSView		*dataSection	= nil;
	NSTextField	*dataNoteField	= nil;

	manageButton = [PreferencesForm buttonWithTitle:NSLocalizedString(@"Manage Inventories…", nil)
											 target:[PartsLimitManager sharedManager]
											 action:@selector(showInventories:)];
	partsDataButton = [PreferencesForm buttonWithTitle:NSLocalizedString(@"Update Now", nil)
												target:self
												action:@selector(updatePartsData:)];

	partsDataIntervalPopUp = [PreferencesForm popUpWithTitles:@[NSLocalizedString(@"Never", nil),
																NSLocalizedString(@"Every week", nil),
																NSLocalizedString(@"Every month", nil)]
														 tags:@[@0, @7, @30]
													   target:self
													   action:@selector(partsDataIntervalChanged:)];

	partsLimitBrowserPopUp = [PreferencesForm popUpWithTitles:@[NSLocalizedString(@"Hide them", nil),
																NSLocalizedString(@"Show them dimmed", nil)]
														 tags:@[@0, @1]
													   target:self
													   action:@selector(partsLimitBrowserChanged:)];

	browserRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Parts not allowed", nil)
										   note:NSLocalizedString(@"How the Part Browser lists them.", nil)
										control:partsLimitBrowserPopUp
									  noteField:NULL];
	manageRow	= [PreferencesForm rowWithContent:[PreferencesForm controlGroup:@[manageButton]]];
	dataRow		= [PreferencesForm rowWithTitle:NSLocalizedString(@"Parts data", nil)
										   note:nil
										control:partsDataButton
									  noteField:&dataNoteField];
	intervalRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Update automatically", nil)
										control:partsDataIntervalPopUp];

	partsDataNote = dataNoteField;

	limitSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"Parts Limit", nil)
												rows:@[browserRow, manageRow]
											  footer:limitNote];
	marksSection = [self makePartsMarksSection];
	dataSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"Rebrickable", nil)
											   rows:@[dataRow, intervalRow]
											 footer:dataNote];

	return [PreferencesForm paneWithSections:@[limitSection, marksSection, dataSection]];

}//end makePartsPane


//========== makePartsMarksSection =============================================
//
// Purpose:		How the parts that break the limit are marked in the model.
//
//==============================================================================
- (NSView *) makePartsMarksSection
{
	NSString	*marksNote	= NSLocalizedString(@"Parts not available or not made in their color are marked in "
												@"one color, parts past what the inventory holds in the other. "
												@"Parts with no data are not marked.", nil);
	NSString	*dimNote	= NSLocalizedString(@"Draws every other part see-through, so the marked ones stand "
												@"out in a big model.", nil);
	SEL			 changed	= @selector(partsLimitMarksChanged:);
	NSView		*marksRow	= nil;
	NSView		*styleRow	= nil;
	NSView		*notRow		= nil;
	NSView		*manyRow	= nil;
	NSView		*dimRow		= nil;

	partsLimitMarksSwitch		= [PreferencesForm switchWithTarget:self action:changed];
	partsLimitDimsSwitch		= [PreferencesForm switchWithTarget:self action:changed];
	partsLimitNotAvailableWell	= [PreferencesForm colorWellWithTarget:self action:changed];
	partsLimitTooManyWell		= [PreferencesForm colorWellWithTarget:self action:changed];
	partsLimitMarkStylePopUp	= [PreferencesForm popUpWithTitles:@[NSLocalizedString(@"Stripes", nil),
																	 NSLocalizedString(@"Tint", nil),
																	 NSLocalizedString(@"Outline", nil)]
															  tags:@[@(LDrawRenderMarkStripes),
																	 @(LDrawRenderMarkTint),
																	 @(LDrawRenderMarkOutline)]
															target:self
															action:changed];

	marksRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Mark parts that break the limit", nil)
										control:partsLimitMarksSwitch];
	styleRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Highlight with", nil)
										control:partsLimitMarkStylePopUp];
	notRow		= [PreferencesForm rowWithTitle:NSLocalizedString(@"Not available", nil)
										control:partsLimitNotAvailableWell];
	manyRow		= [PreferencesForm rowWithTitle:NSLocalizedString(@"Too many", nil)
										control:partsLimitTooManyWell];
	dimRow		= [PreferencesForm rowWithTitle:NSLocalizedString(@"Dim other parts", nil)
										   note:dimNote
										control:partsLimitDimsSwitch
									  noteField:NULL];

	return [PreferencesForm sectionWithTitle:NSLocalizedString(@"Marks", nil)
										rows:@[marksRow, styleRow, notRow, manyRow, dimRow]
									  footer:marksNote];

}//end makePartsMarksSection


//========== makeColorsPane ====================================================
//
// Purpose:		The view background and the file contents colors.
//
//==============================================================================
- (NSScrollView *) makeColorsPane
{
	NSString					*contentsNote		= NSLocalizedString(@"The text color of each kind of line in "
																		@"the file contents list.", nil);
	NSArray<NSString *>			*contentsTitles		= @[NSLocalizedString(@"Models", nil),
														NSLocalizedString(@"Steps", nil),
														NSLocalizedString(@"Parts", nil),
														NSLocalizedString(@"Primitives", nil),
														NSLocalizedString(@"Colors", nil),
														NSLocalizedString(@"Comments", nil),
														NSLocalizedString(@"Unknown", nil)];
	NSMutableArray<NSView *>	*contentsRows		= [NSMutableArray array];
	NSArray<NSColorWell *>		*contentsWells		= nil;
	NSView						*backgroundRow		= nil;
	NSView						*viewSection		= nil;
	NSView						*contentsSection	= nil;

	backgroundColorWell	= [PreferencesForm colorWellWithTarget:self action:@selector(backgroundColorWellChanged:)];
	modelsColorWell		= [PreferencesForm colorWellWithTarget:self action:@selector(modelsColorWellChanged:)];
	stepsColorWell		= [PreferencesForm colorWellWithTarget:self action:@selector(stepsColorWellChanged:)];
	partsColorWell		= [PreferencesForm colorWellWithTarget:self action:@selector(partsColorWellChanged:)];
	primitivesColorWell	= [PreferencesForm colorWellWithTarget:self action:@selector(primitivesColorWellChanged:)];
	colorsColorWell		= [PreferencesForm colorWellWithTarget:self action:@selector(colorsColorWellChanged:)];
	commentsColorWell	= [PreferencesForm colorWellWithTarget:self action:@selector(commentsColorWellChanged:)];
	unknownColorWell	= [PreferencesForm colorWellWithTarget:self action:@selector(unknownColorWellChanged:)];

	contentsWells = @[modelsColorWell, stepsColorWell, partsColorWell, primitivesColorWell,
					  colorsColorWell, commentsColorWell, unknownColorWell];

	for(NSUInteger index = 0; index < [contentsWells count]; index++)
	{
		[contentsRows addObject:[PreferencesForm rowWithTitle:contentsTitles[index]
													  control:contentsWells[index]]];
	}

	backgroundRow = [PreferencesForm rowWithTitle:NSLocalizedString(@"Background", nil)
										  control:backgroundColorWell];

	viewSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"3D View", nil)
											   rows:@[backgroundRow]
											 footer:nil];
	contentsSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"File Contents", nil)
												   rows:contentsRows
												 footer:contentsNote];

	return [PreferencesForm paneWithSections:@[viewSection, contentsSection]];

}//end makeColorsPane


//========== makeLSynthPane ====================================================
//
// Purpose:		The LSynth program, its configuration, and how synthesized
//				parts are selected and saved.
//
//==============================================================================
- (NSScrollView *) makeLSynthPane
{
	NSString	*programNote			= NSLocalizedString(@"Leave blank to use the built-in version, or choose your "
															@"own. LSynth must take a \"-\" argument to mean \"use "
															@"STDIN/OUT\".", nil);
	NSString	*configurationNote		= NSLocalizedString(@"Leave blank to use the built-in configuration, or choose "
															@"your own. LSynth must take a \"-c <CONFIG FILE>\" "
															@"argument.", nil);
	NSString	*simpleListNote			= NSLocalizedString(@"Leave out nonstandard and old part types from the LSynth "
															@"menus. Turn this off if you use your own configuration "
															@"file.", nil);
	NSString	*selectionNote			= NSLocalizedString(@"How a selected LSynth part or constraint is drawn. 0% is "
															@"fully transparent and 100% is fully opaque.", nil);
	NSString	*saveNote				= NSLocalizedString(@"Synthesis can add many parts to a file. Bricksmith makes "
															@"them again when it opens the file, so you may turn this "
															@"off for big models. Other LDraw programs probably need "
															@"them saved.", nil);
	NSString	*builtIn				= NSLocalizedString(@"Built-in", nil);
	NSTextField	*percentLabel			= [PreferencesForm unitLabelWithString:@"%"];
	NSButton	*chooseExecutable		= nil;
	NSButton	*chooseConfiguration	= nil;
	NSView		*executableGroup		= nil;
	NSView		*configurationGroup		= nil;
	NSView		*transparencyGroup		= nil;
	NSView		*simpleListRow			= nil;
	NSView		*modeRow				= nil;
	NSView		*transparencyRow		= nil;
	NSView		*colorRow				= nil;
	NSView		*saveRow				= nil;
	NSView		*programSection			= nil;
	NSView		*configurationSection	= nil;
	NSView		*selectionSection		= nil;
	NSView		*savingSection			= nil;

	lsynthExecutablePath	= [PreferencesForm pathFieldWithPlaceholder:builtIn];
	lsynthConfigurationPath	= [PreferencesForm pathFieldWithPlaceholder:builtIn];
	[lsynthExecutablePath setDelegate:self];
	[lsynthConfigurationPath setDelegate:self];

	chooseExecutable = [PreferencesForm buttonWithTitle:NSLocalizedString(@"Choose…", nil)
												 target:self
												 action:@selector(lsynthChooseExecutable:)];
	chooseConfiguration = [PreferencesForm buttonWithTitle:NSLocalizedString(@"Choose…", nil)
													target:self
													action:@selector(lsynthChooseConfiguration:)];
	executableGroup		= [PreferencesForm controlGroup:@[lsynthExecutablePath, chooseExecutable]];
	configurationGroup	= [PreferencesForm controlGroup:@[lsynthConfigurationPath, chooseConfiguration]];

	lsynthShowBasicPartsList = [PreferencesForm switchWithTarget:self
														  action:@selector(lsynthShowBasicPartsListChanged:)];
	lsynthSaveSynthesizedParts = [PreferencesForm switchWithTarget:self
															action:@selector(lsynthSaveSynthesizedPartsChanged:)];

	lsynthSelectionModePopUp = [PreferencesForm popUpWithTitles:@[NSLocalizedString(@"Transparency", nil),
																  NSLocalizedString(@"Custom color", nil),
																  NSLocalizedString(@"Transparency and color", nil)]
														   tags:@[@(LDrawLSynthSelectionTransparent),
																  @(LDrawLSynthSelectionColored),
																  @(LDrawLSynthSelectionTransparentColored)]
														 target:self
														 action:@selector(lsynthSelectionModeChanged:)];

	lsynthTransparencySlider = [PreferencesForm sliderWithMinValue:0
														  maxValue:100
															target:self
															action:@selector(lsynthTransparencySliderChanged:)];
	[lsynthTransparencySlider setContinuous:NO];
	lsynthTransparencyText = [PreferencesForm numberFieldWithWidth:44
															target:self
															action:@selector(lsynthTransparencyTextChanged:)];
	[lsynthTransparencyText setFormatter:PercentFormatter()];
	transparencyGroup = [PreferencesForm controlGroup:@[lsynthTransparencySlider,
														lsynthTransparencyText,
														percentLabel]];

	lsynthSelectionColorWell = [PreferencesForm colorWellWithTarget:self
															 action:@selector(lsynthSelectionColorWellClicked:)];

	simpleListRow = [PreferencesForm rowWithTitle:NSLocalizedString(@"Show simple parts list", nil)
											 note:simpleListNote
										  control:lsynthShowBasicPartsList
										noteField:NULL];
	modeRow			= [PreferencesForm rowWithTitle:NSLocalizedString(@"Highlight with", nil)
											control:lsynthSelectionModePopUp];
	transparencyRow	= [PreferencesForm rowWithTitle:NSLocalizedString(@"Transparency", nil)
											control:transparencyGroup];
	colorRow		= [PreferencesForm rowWithTitle:NSLocalizedString(@"Color", nil)
											control:lsynthSelectionColorWell];
	saveRow = [PreferencesForm rowWithTitle:NSLocalizedString(@"Save synthesized parts", nil)
									   note:saveNote
									control:lsynthSaveSynthesizedParts
								  noteField:NULL];

	programSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"LSynth Program", nil)
												  rows:@[[PreferencesForm rowWithContent:executableGroup]]
												footer:programNote];

	configurationSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"Configuration File", nil)
														rows:@[[PreferencesForm rowWithContent:configurationGroup],
															   simpleListRow]
													  footer:configurationNote];

	selectionSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"Selection", nil)
													rows:@[modeRow, transparencyRow, colorRow]
												  footer:selectionNote];

	savingSection = [PreferencesForm sectionWithTitle:NSLocalizedString(@"Synthesized Parts", nil)
												 rows:@[saveRow]
											   footer:nil];

	return [PreferencesForm paneWithSections:@[programSection, configurationSection, selectionSection, savingSection]];

}//end makeLSynthPane


//========== showPreferencesWindow =============================================
//
// Purpose:		Brings the window on screen.
//
//==============================================================================
- (void) showPreferencesWindow
{
	[self setDialogValues];
	[preferencesWindow makeKeyAndOrderFront:nil];

}//end showPreferencesWindow


#pragma mark -

//========== setDialogValues ===================================================
//
// Purpose:		Makes every pane show what is stored in preferences.
//
//==============================================================================
- (void) setDialogValues
{
	//Make sure there are actually preferences to read before attempting to
	// retrieve them.
	[PreferencesDialogController ensureDefaults];

	[self setGeneralPaneValues];
	[self setMousePaneValues];
	[self setStepsPaneValues];
	[self setPartsPaneValues];
	[self setColorsPaneValues];
	[self setLSynthPaneValues];

}//end setDialogValues


//========== setGeneralPaneValues ==============================================
//
// Purpose:		Updates the General pane to match what is on the disk.
//
// Notes:		With no LDraw folder set yet, asks for one.
//
//==============================================================================
- (void) setGeneralPaneValues
{
	NSUserDefaults	*userDefaults	= [NSUserDefaults standardUserDefaults];
	NSString		*ldrawPath		= [userDefaults stringForKey:LDRAW_PATH_KEY];

	[gridSpacingFineField	setFloatValue:[userDefaults floatForKey:GRID_SPACING_FINE]];
	[gridSpacingMediumField	setFloatValue:[userDefaults floatForKey:GRID_SPACING_MEDIUM]];
	[gridSpacingCoarseField	setFloatValue:[userDefaults floatForKey:GRID_SPACING_COARSE]];

	if(ldrawPath != nil)
		[LDrawPathTextField setStringValue:ldrawPath];
	else
		[self chooseLDrawFolder:self];

	[partOverridesPathField setStringValue:[[LDrawPaths sharedPaths] overridesPath] ?: @""];
	[self showPartOverrides];
	[self setLibraryUpdateValues];

}//end setGeneralPaneValues


//========== setLibraryUpdateValues ============================================
//
// Purpose:		Shows which update the LDraw folder holds, when LDraw's server
//				was last asked, and what a launch does about updates.
//
//==============================================================================
- (void) setLibraryUpdateValues
{
	PartsUpdateController	*controller	= [PartsUpdateController sharedController];
	NSString				*release	= [controller installedRelease];
	NSDate					*checked	= [controller lastCheckDate];
	NSInteger				 mode		= [[NSUserDefaults standardUserDefaults] integerForKey:LIBRARY_UPDATE_MODE_KEY];
	NSString				*holds		= nil;
	NSString				*when		= nil;

	if(release != nil)
		holds = [NSString stringWithFormat:NSLocalizedString(@"The folder holds update %@.", nil), release];
	else
		holds = NSLocalizedString(@"The folder does not say which update it holds.", nil);

	if(checked != nil)
	{
		NSString *date = [NSDateFormatter localizedStringFromDate:checked
														dateStyle:NSDateFormatterMediumStyle
														timeStyle:NSDateFormatterShortStyle];
		when = [NSString stringWithFormat:NSLocalizedString(@"Checked %@", nil), date];
	}
	else
		when = NSLocalizedString(@"Not checked yet", nil);

	[libraryUpdateNote setStringValue:[NSString stringWithFormat:@"%@ %@", holds, when]];
	[libraryUpdateButton setEnabled:([controller isBusy] == NO)];

	// A value saved by hand that the menu lacks shows as asking.
	if([libraryUpdateModePopUp selectItemWithTag:mode] == NO)
		[libraryUpdateModePopUp selectItemWithTag:LDrawLibraryUpdateModeAsk];

}//end setLibraryUpdateValues


//========== setMousePaneValues ================================================
//
// Purpose:		Updates the Mouse pane to match what is on the disk.
//
//==============================================================================
- (void) setMousePaneValues
{
	NSUserDefaults *userDefaults = [NSUserDefaults standardUserDefaults];

	[mouseDraggingPopUp	selectItemWithTag:[userDefaults integerForKey:MOUSE_DRAGGING_BEHAVIOR_KEY]];
	[rightButtonPopUp	selectItemWithTag:[userDefaults integerForKey:RIGHT_BUTTON_BEHAVIOR_KEY]];
	[mouseWheelPopUp	selectItemWithTag:[userDefaults integerForKey:MOUSE_WHEEL_BEHAVIOR_KEY]];
	[rotateModePopUp	selectItemWithTag:[userDefaults integerForKey:ROTATE_MODE_KEY]];

	[self showMouseNotes];

}//end setMousePaneValues


//========== showMouseNotes ====================================================
//
// Purpose:		Explains each mouse choice under its pop-up menu.
//
//==============================================================================
- (void) showMouseNotes
{
	[mouseDraggingNote	setStringValue:MouseDraggingNote([mouseDraggingPopUp selectedTag])];
	[rightButtonNote	setStringValue:RightButtonNote([rightButtonPopUp selectedTag])];
	[mouseWheelNote		setStringValue:MouseWheelNote([mouseWheelPopUp selectedTag])];
	[rotateModeNote		setStringValue:RotateStyleNote([rotateModePopUp selectedTag])];

}//end showMouseNotes


//========== setStepsPaneValues ================================================
//
// Purpose:		Updates the Steps pane to match what is on the disk.
//
//==============================================================================
- (void) setStepsPaneValues
{
	NSUserDefaults	*userDefaults		= [NSUserDefaults standardUserDefaults];
	BOOL			 selectionGoesBack	= [userDefaults boolForKey:STEP_SELECTION_GOES_BACK_KEY];
	BOOL			 hideRemovedGroups	= [userDefaults boolForKey:HIDE_REMOVED_GROUPS_IN_STEPS_KEY];
	BOOL			 ghostRemovedGroups	= [userDefaults boolForKey:GHOST_REMOVED_GROUPS_KEY];
	BOOL			 ghostPreviousSteps	= [userDefaults boolForKey:GHOST_PREVIOUS_STEPS_KEY];
	NSInteger		 ghostTransparency	= [userDefaults integerForKey:GHOST_TRANSPARENCY_KEY];

	[stepSelectionGoesBackSwitch setState:(selectionGoesBack ? NSControlStateValueOn : NSControlStateValueOff)];
	[hideRemovedGroupsInStepsSwitch setState:(hideRemovedGroups ? NSControlStateValueOn : NSControlStateValueOff)];
	[ghostRemovedGroupsSwitch setState:(ghostRemovedGroups ? NSControlStateValueOn : NSControlStateValueOff)];
	[ghostPreviousStepsSwitch setState:(ghostPreviousSteps ? NSControlStateValueOn : NSControlStateValueOff)];

	// Routed through the setter rather than pushed into the two controls, so a
	// stored value outside the slider's travel is pulled into range instead of
	// leaving the slider and the field disagreeing. Re-pushing an unchanged
	// value to LDrawModel is free -- it only notifies on a change.
	[self setGhostTransparency:ghostTransparency];

	[self setStepPartListSwitch:stepPartListShowSwitch			fromKey:SHOW_STEP_PART_LIST_KEY];
	[self setStepPartListSwitch:stepPartListSubmodelsSwitch		fromKey:STEP_PART_LIST_SUBMODELS_KEY];
	[self setStepPartListSwitch:stepPartListFollowsStepSwitch	fromKey:STEP_PART_LIST_FOLLOWS_STEP_KEY];
	[self setStepPartListSwitch:stepPartListLPubScaleSwitch		fromKey:STEP_PART_LIST_LPUB_SCALE_KEY];
	[self setStepPartListSwitch:stepPageBoldOutlinesSwitch		fromKey:STEP_PAGE_BOLD_OUTLINES_KEY];
	[self setStepPartListSwitch:stepCalloutsAutomaticSwitch		fromKey:STEP_CALLOUTS_PLACED_AUTOMATICALLY_KEY];

	[self showStepPartListOrientations];

}//end setStepsPaneValues


//========== setPartsPaneValues ================================================
//
// Purpose:		Shows the parts pane's settings, the data's age and the update
//				interval.
//
//==============================================================================
- (void) setPartsPaneValues
{
	NSUserDefaults		*defaults	= [NSUserDefaults standardUserDefaults];
	PartsLimitManager	*manager	= [PartsLimitManager sharedManager];
	NSDate				*dataDate	= [manager dataDate];
	NSInteger			 interval	= [defaults integerForKey:PARTS_DATA_UPDATE_INTERVAL_KEY];
	NSString			*note		= nil;

	if(dataDate != nil)
	{
		NSString *date = [NSDateFormatter localizedStringFromDate:dataDate
														dateStyle:NSDateFormatterMediumStyle
														timeStyle:NSDateFormatterShortStyle];
		note = [NSString stringWithFormat:NSLocalizedString(@"Checked %@", nil), date];
	}
	else
		note = NSLocalizedString(@"Not downloaded yet", nil);

	[partsDataNote setStringValue:note];
	[partsLimitBrowserPopUp selectItemWithTag:[defaults boolForKey:PARTS_LIMIT_BROWSER_SHOWS_ALL_KEY] ? 1 : 0];
	[self setPartsMarksValues];
	[partsDataButton setTitle:(dataDate != nil) ? NSLocalizedString(@"Update Now", nil)
												: NSLocalizedString(@"Download", nil)];
	[partsDataButton setEnabled:([[manager updater] isUpdating] == NO)];

	// A value saved by hand that the menu lacks shows as the next longer choice,
	// or as Every month.
	if([partsDataIntervalPopUp selectItemWithTag:interval] == NO)
		[partsDataIntervalPopUp selectItemWithTag:(interval <= 0) ? 0 : (interval <= 7) ? 7 : 30];

}//end setPartsPaneValues


//========== setPartsMarksValues ===============================================
//
// Purpose:		Shows the marks' settings. The other marks controls work only
//				while the marks are on.
//
//==============================================================================
- (void) setPartsMarksValues
{
	NSUserDefaults	*defaults		= [NSUserDefaults standardUserDefaults];
	BOOL			 marks			= [defaults boolForKey:PARTS_LIMIT_MARKS_KEY];
	BOOL			 dims			= [defaults boolForKey:PARTS_LIMIT_DIMS_OTHER_PARTS_KEY];
	NSColor			*notAvailable	= [PartsLimitManager markColorForKey:PARTS_LIMIT_NOT_AVAILABLE_COLOR_KEY];
	NSColor			*tooMany		= [PartsLimitManager markColorForKey:PARTS_LIMIT_TOO_MANY_COLOR_KEY];

	[partsLimitMarksSwitch setState:(marks ? NSControlStateValueOn : NSControlStateValueOff)];
	[partsLimitDimsSwitch setState:(dims ? NSControlStateValueOn : NSControlStateValueOff)];
	[partsLimitMarkStylePopUp selectItemWithTag:[LDrawPreferences partsLimitMarkStyleInDefaults:defaults]];
	[partsLimitNotAvailableWell setColor:notAvailable];
	[partsLimitTooManyWell setColor:tooMany];

	for(NSControl *control in @[partsLimitMarkStylePopUp, partsLimitNotAvailableWell, partsLimitTooManyWell,
								partsLimitDimsSwitch])
		[control setEnabled:marks];

}//end setPartsMarksValues


//========== setColorsPaneValues ===============================================
//
// Purpose:		Updates the Colors pane to match what is on the disk.
//
//==============================================================================
- (void) setColorsPaneValues
{
	[self setColorWell:backgroundColorWell	fromKey:LDRAW_VIEWER_BACKGROUND_COLOR_KEY];
	[self setColorWell:modelsColorWell		fromKey:SYNTAX_COLOR_MODELS_KEY];
	[self setColorWell:stepsColorWell		fromKey:SYNTAX_COLOR_STEPS_KEY];
	[self setColorWell:partsColorWell		fromKey:SYNTAX_COLOR_PARTS_KEY];
	[self setColorWell:primitivesColorWell	fromKey:SYNTAX_COLOR_PRIMITIVES_KEY];
	[self setColorWell:colorsColorWell		fromKey:SYNTAX_COLOR_COLORS_KEY];
	[self setColorWell:commentsColorWell	fromKey:SYNTAX_COLOR_COMMENTS_KEY];
	[self setColorWell:unknownColorWell		fromKey:SYNTAX_COLOR_UNKNOWN_KEY];

}//end setColorsPaneValues


//========== setColorWell:fromKey: =============================================
//
// Purpose:		Shows a stored color, or its default if it cannot be read.
//
//==============================================================================
- (void) setColorWell:(NSColorWell *)colorWell fromKey:(NSString *)key
{
	NSColor *color = [[NSUserDefaults standardUserDefaults] colorForKey:key] ?: FallbackColorForPreferenceKey(key);

	[colorWell setColor:color];

}//end setColorWell:fromKey:


//========== setLSynthPaneValues ===============================================
//
// Purpose:		Updates the LSynth pane to match what is on the disk.
//
//==============================================================================
- (void) setLSynthPaneValues
{
	NSUserDefaults		*userDefaults			= [NSUserDefaults standardUserDefaults];
	NSString			*executablePath			= [userDefaults stringForKey:LSYNTH_EXECUTABLE_PATH_KEY];
	NSString			*configurationPath		= [userDefaults stringForKey:LSYNTH_CONFIGURATION_PATH_KEY];
	NSInteger			 selectionTransparency	= [userDefaults integerForKey:LSYNTH_SELECTION_TRANSPARENCY_KEY];
	BOOL				 saveSynthesizedParts	= [userDefaults boolForKey:LSYNTH_SAVE_SYNTHESIZED_PARTS_KEY];
	BOOL				 showBasicPartsList		= [userDefaults boolForKey:LSYNTH_SHOW_BASIC_PARTS_LIST_KEY];
	NSInteger			 selectionMode			= [userDefaults integerForKey:LSYNTH_SELECTION_MODE_KEY];
	LSynthSelectionControlEnablement enablement;

	enablement = [LDrawLSynthPanelModel selectionControlEnablementForMode:selectionMode];

	[lsynthExecutablePath		setStringValue:executablePath ?: @""];
	[lsynthConfigurationPath	setStringValue:configurationPath ?: @""];
	[lsynthSelectionModePopUp	selectItemWithTag:selectionMode];
	[lsynthTransparencySlider	setIntegerValue:selectionTransparency];
	[lsynthTransparencyText		setIntegerValue:selectionTransparency];
	[self setColorWell:lsynthSelectionColorWell fromKey:LSYNTH_SELECTION_COLOR_KEY];
	[lsynthSaveSynthesizedParts	setState:(saveSynthesizedParts ? NSControlStateValueOn : NSControlStateValueOff)];
	[lsynthShowBasicPartsList	setState:(showBasicPartsList ? NSControlStateValueOn : NSControlStateValueOff)];

	[lsynthTransparencySlider	setEnabled:enablement.transparencyEnabled];
	[lsynthTransparencyText		setEnabled:enablement.transparencyEnabled];
	[lsynthSelectionColorWell	setEnabled:enablement.colorWellEnabled];

}//end setLSynthPaneValues


#pragma mark -
#pragma mark ACTIONS
#pragma mark -

#pragma mark -
#pragma mark General Pane

//========== gridSpacingChanged: ===============================================
//
// Purpose:		User updated the amounts by which parts are shifted in different
//				grid modes.
//
//==============================================================================
- (IBAction) gridSpacingChanged:(id)sender
{
	NSUserDefaults *userDefaults = [NSUserDefaults standardUserDefaults];

	[userDefaults setFloat:[gridSpacingFineField floatValue]	forKey:GRID_SPACING_FINE];
	[userDefaults setFloat:[gridSpacingMediumField floatValue]	forKey:GRID_SPACING_MEDIUM];
	[userDefaults setFloat:[gridSpacingCoarseField floatValue]	forKey:GRID_SPACING_COARSE];

}//end gridSpacingChanged:


//========== chooseLDrawFolder =================================================
//
// Purpose:		Present a folder choose dialog to find the LDraw folder.
//
//==============================================================================
- (IBAction) chooseLDrawFolder:(id)sender
{
	NSOpenPanel	*folderChooser	= [NSOpenPanel openPanel];
	NSString	*accessoryText	= NSLocalizedString(@"Download the LDraw parts library from www.ldraw.org. "
												   @"The LDraw folder holds the \"p\" and \"parts\" folders.", nil);

	[folderChooser setCanChooseFiles:NO];
	[folderChooser setCanChooseDirectories:YES];
	[folderChooser setTitle:NSLocalizedString([LDrawHostChrome chooseLDrawFolderTitleKey], nil)];
	[folderChooser setMessage:NSLocalizedString([LDrawHostChrome ldrawFolderChooserMessageKey], nil)];
	[folderChooser setAccessoryView:[PreferencesForm chooserAccessoryViewWithText:accessoryText]];
	[folderChooser setAccessoryViewDisclosed:YES];
	[folderChooser setPrompt:NSLocalizedString([LDrawHostChrome choosePromptKey], nil)];

	if([folderChooser runModal] == NSModalResponseOK)
	{
		NSURL *folderURL = [[folderChooser URLs] objectAtIndex:0];

		if([folderURL isFileURL])
			[self changeLDrawFolderPath:[folderURL path]];
		else
			NSBeep(); // sanity check
	}

}//end chooseLDrawFolder:


//========== pathTextFieldChanged: =============================================
//
// Purpose:		The user typed a new LDraw folder path.
//
//==============================================================================
- (IBAction) pathTextFieldChanged:(id)sender
{
	[self changeLDrawFolderPath:[LDrawPathTextField stringValue]];

}//end pathTextFieldChanged:


//========== reloadParts: ======================================================
//
// Purpose:		Scans the contents of the LDraw/Parts folder and produces a
//				Mac-friendly index of parts.
//
//==============================================================================
- (IBAction) reloadParts:(id)sender
{
	PartLibraryController *libraryController = [LDrawApplication sharedPartLibraryController];

	// A new library can have newer versions of the overridden parts.
	[libraryController reloadPartCatalog:^(BOOL success) {
		[self showPartOverrides];
		[self setLibraryUpdateValues];
	}];

}//end reloadParts:


//========== libraryUpdateModeChanged: =========================================
//==============================================================================
- (IBAction) libraryUpdateModeChanged:(id)sender
{
	[[NSUserDefaults standardUserDefaults] setInteger:[[sender selectedItem] tag] forKey:LIBRARY_UPDATE_MODE_KEY];
}


//========== choosePartOverridesFolder: ========================================
//
// Purpose:		Present a folder choose dialog to find the overrides folder.
//
//==============================================================================
- (IBAction) choosePartOverridesFolder:(id)sender
{
	NSOpenPanel	*folderChooser	= [NSOpenPanel openPanel];
	NSString	*current		= [[LDrawPaths sharedPaths] overridesPath];

	[folderChooser setCanChooseFiles:NO];
	[folderChooser setCanChooseDirectories:YES];
	[folderChooser setMessage:NSLocalizedString(@"Choose a folder of parts to use instead of the library's. "
												@"It holds \"parts\" and \"p\" folders, like the LDraw folder.", nil)];
	[folderChooser setPrompt:NSLocalizedString([LDrawHostChrome choosePromptKey], nil)];

	if(current != nil)
		[folderChooser setDirectoryURL:[NSURL fileURLWithPath:current isDirectory:YES]];

	if([folderChooser runModal] == NSModalResponseOK)
		[self applyPartOverridesFolderPath:[[[folderChooser URLs] objectAtIndex:0] path]];

}//end choosePartOverridesFolder:


//========== partOverridesPathFieldChanged: ====================================
//
// Purpose:		The user typed a new overrides folder path.
//
//==============================================================================
- (IBAction) partOverridesPathFieldChanged:(id)sender
{
	[self applyPartOverridesFolderPath:[partOverridesPathField stringValue]];

}//end partOverridesPathFieldChanged:


//========== clearPartOverridesFolder: =========================================
//
// Purpose:		Goes back to the library's parts only.
//
//==============================================================================
- (IBAction) clearPartOverridesFolder:(id)sender
{
	[self applyPartOverridesFolderPath:nil];

}//end clearPartOverridesFolder:


//========== applyPartOverridesFolderPath: =====================================
//
// Purpose:		Uses a new overrides folder, or none for an empty path. The part
//				library controller reads the catalog and the changed parts
//				again.
//
//==============================================================================
- (void) applyPartOverridesFolderPath:(NSString *)folderPath
{
	NSCharacterSet	*whitespace		= [NSCharacterSet whitespaceAndNewlineCharacterSet];
	NSString		*current		= [[LDrawPaths sharedPaths] overridesPath];
	NSString		*path			= [[folderPath stringByTrimmingCharactersInSet:whitespace]
									   stringByExpandingTildeInPath];

	if([path length] == 0)
		path = nil;

	[partOverridesPathField setStringValue:path ?: @""];
	if(path == current || [path isEqualToString:current])
		return;

	[[LDrawApplication sharedPartLibraryController] changePartOverridesFolderPath:path];
	[self showPartOverrides];

}//end applyPartOverridesFolderPath:


//========== showPartOverrides =================================================
//
// Purpose:		Says how many parts the overrides folder has, and which of them
//				the library has newer versions of.
//
// Notes:		It does not mark them as reported. It names only a few, so the
//				launch alert still lists them all.
//
//==============================================================================
- (void) showPartOverrides
{
	NSString *folder = [[LDrawPaths sharedPaths] overridesPath];

	[partOverridesClearButton setEnabled:(folder != nil)];
	[partOverridesShowButton setEnabled:(folder != nil)];
	[partOverridesNote setToolTip:nil];

	if(folder == nil)
	{
		[partOverridesNote setStringValue:NSLocalizedString(@"No folder is chosen.", nil)];
		return;
	}

	[partOverridesNote setStringValue:NSLocalizedString(@"Reading…", nil)];
	[LDrawPartOverride readOverridesWithPaths:[LDrawPaths sharedPaths]
							completionHandler:^(NSArray<LDrawPartOverride *> *overrides) {
		NSString *summary = [LDrawPartOverridePresentation summaryOfOverrides:overrides];

		// Another folder may have been chosen while this one was read.
		if([folder isEqualToString:[[LDrawPaths sharedPaths] overridesPath]] == NO)
			return;

		if([[LDrawPaths sharedPaths] overridesEnabled] == NO)
			summary = [summary stringByAppendingFormat:@" %@",
					   NSLocalizedString(@"Turned off in View > Use Part Overrides.", nil)];

		[self->partOverridesNote setStringValue:summary];
		[self->partOverridesNote setToolTip:[LDrawPartOverridePresentation detailsOfOverrides:overrides]];
	}];

}//end showPartOverrides


#pragma mark -
#pragma mark Mouse Pane

//========== mouseDraggingChanged: =============================================
//
// Purpose:		Mouse drag-and-drop behavior was changed.
//
//==============================================================================
- (IBAction) mouseDraggingChanged:(id)sender
{
	[[NSUserDefaults standardUserDefaults] setInteger:[mouseDraggingPopUp selectedTag]
											   forKey:MOUSE_DRAGGING_BEHAVIOR_KEY];
	[self showMouseNotes];

}//end mouseDraggingChanged:


//========== rightButtonChanged: ===============================================
//
// Purpose:		Right-button behavior in the 3D view was changed.
//
//==============================================================================
- (IBAction) rightButtonChanged:(id)sender
{
	[[NSUserDefaults standardUserDefaults] setInteger:[rightButtonPopUp selectedTag]
											   forKey:RIGHT_BUTTON_BEHAVIOR_KEY];
	[self showMouseNotes];

}//end rightButtonChanged:


//========== rotateModeChanged: ================================================
//
// Purpose:		Rotation mode (trackball vs turntable) was changed.
//
//==============================================================================
- (IBAction) rotateModeChanged:(id)sender
{
	[[NSUserDefaults standardUserDefaults] setInteger:[rotateModePopUp selectedTag]
											   forKey:ROTATE_MODE_KEY];
	[self showMouseNotes];

}//end rotateModeChanged:


//========== mouseWheelChanged: ================================================
//
// Purpose:		Mouse-wheel behavior (scroll vs zoom) was changed.
//
//==============================================================================
- (IBAction) mouseWheelChanged:(id)sender
{
	[[NSUserDefaults standardUserDefaults] setInteger:[mouseWheelPopUp selectedTag]
											   forKey:MOUSE_WHEEL_BEHAVIOR_KEY];
	[self showMouseNotes];

}//end mouseWheelChanged:


#pragma mark -
#pragma mark Steps Pane

//========== stepSelectionGoesBackChanged: =====================================
//
// Purpose:		The user toggled whether selecting an earlier step goes back to
//				it.
//
//==============================================================================
- (IBAction) stepSelectionGoesBackChanged:(id)sender
{
	NSUserDefaults	*userDefaults	= [NSUserDefaults standardUserDefaults];
	BOOL			 goesBack		= ([stepSelectionGoesBackSwitch state] == NSControlStateValueOn);

	[userDefaults setBool:goesBack forKey:STEP_SELECTION_GOES_BACK_KEY];

}//end stepSelectionGoesBackChanged:


//========== hideRemovedGroupsInStepsChanged: ==================================
//
// Purpose:		The user toggled whether the Steps view mode honors
//				0 !LPUB REMOVE GROUP commands.
//
//				Turning it off keeps a removed group on screen while stepping
//				through the build, which is what you want when the group is
//				what you are editing. The All view mode always honors removals.
//
//==============================================================================
- (IBAction) hideRemovedGroupsInStepsChanged:(id)sender
{
	NSUserDefaults	*userDefaults	= [NSUserDefaults standardUserDefaults];
	BOOL			 hideThem		= ([hideRemovedGroupsInStepsSwitch state] == NSControlStateValueOn);

	[userDefaults setBool:hideThem forKey:HIDE_REMOVED_GROUPS_IN_STEPS_KEY];

	// LDrawCore is defaults-free, so push the value; the setter notifies open
	// documents for us.
	[LDrawModel setHidesRemovedGroupsInStepDisplay:hideThem];

}//end hideRemovedGroupsInStepsChanged:


//========== ghostRemovedGroupsChanged: ========================================
//
// Purpose:		The user toggled whether the All view mode draws a removed group
//				translucent instead of dropping it.
//
//				A ghost stays selectable, so it can be clicked and edited while
//				the rest of the model reads normally. The Steps view mode is
//				unaffected -- there a group is either fully drawn or gone.
//
//==============================================================================
- (IBAction) ghostRemovedGroupsChanged:(id)sender
{
	NSUserDefaults	*userDefaults	= [NSUserDefaults standardUserDefaults];
	BOOL			 ghostThem		= ([ghostRemovedGroupsSwitch state] == NSControlStateValueOn);

	[userDefaults setBool:ghostThem forKey:GHOST_REMOVED_GROUPS_KEY];

	// LDrawCore is defaults-free, so push the value; the setter notifies open
	// documents for us.
	[LDrawModel setShowsRemovedGroupsAsGhosts:ghostThem];

}//end ghostRemovedGroupsChanged:


//========== ghostPreviousStepsChanged: ========================================
//
// Purpose:		The user toggled whether the Steps view mode draws everything
//				built before the current step as translucent ghosts.
//
//				It makes the parts a step adds stand out against the assembly
//				they go onto, which stays on screen for context. The ghosts stay
//				selectable, and the All view mode is unaffected.
//
//==============================================================================
- (IBAction) ghostPreviousStepsChanged:(id)sender
{
	NSUserDefaults	*userDefaults	= [NSUserDefaults standardUserDefaults];
	BOOL			 ghostThem		= ([ghostPreviousStepsSwitch state] == NSControlStateValueOn);

	[userDefaults setBool:ghostThem forKey:GHOST_PREVIOUS_STEPS_KEY];

	// LDrawCore is defaults-free, so push the value; the setter notifies open
	// documents for us.
	[LDrawModel setGhostsPreviousSteps:ghostThem];

}//end ghostPreviousStepsChanged:


//========== ghostTransparencySliderChanged: ===================================
//
// Purpose:		The user dragged the ghost transparency slider.
//
//==============================================================================
- (IBAction) ghostTransparencySliderChanged:(id)sender
{
	[self setGhostTransparency:[sender integerValue]];

}//end ghostTransparencySliderChanged:


//========== ghostTransparencyTextChanged: =====================================
//
// Purpose:		The user typed a ghost transparency.
//
//==============================================================================
- (IBAction) ghostTransparencyTextChanged:(id)sender
{
	[self setGhostTransparency:[sender integerValue]];

}//end ghostTransparencyTextChanged:


//========== setGhostTransparency: =============================================
//
// Purpose:		Stores how see-through a ghost draws and gets it onto the
//				screen.
//
//				One value covers both kinds of ghost -- a removed MLCAD group
//				and, in the Steps view mode, a step already built.
//
// Notes:		Shared by the slider and the text field, which are two ways of
//				saying the same thing and have to agree afterwards.
//
//==============================================================================
- (void) setGhostTransparency:(NSInteger)percent
{
	NSUserDefaults	*userDefaults	= [NSUserDefaults standardUserDefaults];

	// LDrawModel clamps the alpha it is handed, so clamp to the same band here:
	// what the controls show then always matches what took effect.
	NSInteger		 clamped		= MAX(GhostTransparencyMinPercent(), MIN(GhostTransparencyMaxPercent(), percent));

	[userDefaults setInteger:clamped forKey:GHOST_TRANSPARENCY_KEY];
	[ghostTransparencySlider setIntegerValue:clamped];
	[ghostTransparencyText setIntegerValue:clamped];

	// LDrawCore is defaults-free, so push the value; the setter notifies open
	// documents for us.
	[LDrawModel setGhostAlpha:LDrawGhostAlphaForTransparencyPercent(clamped)];

}//end setGhostTransparency:


//========== stepPartListShowChanged: ==========================================
//
// Purpose:		The user toggled the step parts list.
//
// Notes:		Off by default. The list only shows in Steps view mode.
//
//==============================================================================
- (IBAction) stepPartListShowChanged:(id)sender
{
	[self storeStepPartListFlagFromSwitch:stepPartListShowSwitch forKey:SHOW_STEP_PART_LIST_KEY];

}//end stepPartListShowChanged:


//========== stepPartListSubmodelsChanged: =====================================
//
// Purpose:		The user chose whether submodel references get a row.
//
//==============================================================================
- (IBAction) stepPartListSubmodelsChanged:(id)sender
{
	[self storeStepPartListFlagFromSwitch:stepPartListSubmodelsSwitch forKey:STEP_PART_LIST_SUBMODELS_KEY];

}//end stepPartListSubmodelsChanged:


//========== stepPartListFollowsStepChanged: ===================================
//
// Purpose:		The user chose whether the icons follow the step's rotation.
//
// Notes:		Following the step draws the icons at the same angle as the
//				assembly next to them. The other choice is LPub3D's way: one
//				fixed angle for the whole document.
//
//==============================================================================
- (IBAction) stepPartListFollowsStepChanged:(id)sender
{
	[self storeStepPartListFlagFromSwitch:stepPartListFollowsStepSwitch
								   forKey:STEP_PART_LIST_FOLLOWS_STEP_KEY];

}//end stepPartListFollowsStepChanged:


//========== stepPartListLPubScaleChanged: =====================================
//
// Purpose:		The user chose whether the list is drawn on LPub3D's page, at
//				the size LPub3D would print it.
//
//==============================================================================
- (IBAction) stepPartListLPubScaleChanged:(id)sender
{
	[self storeStepPartListFlagFromSwitch:stepPartListLPubScaleSwitch forKey:STEP_PART_LIST_LPUB_SCALE_KEY];

}//end stepPartListLPubScaleChanged:


//========== stepPageBoldOutlinesChanged: ======================================
//
// Purpose:		The user chose whether the parts on LPub3D's page are outlined
//				boldly, as printed instructions draw them.
//
//==============================================================================
- (IBAction) stepPageBoldOutlinesChanged:(id)sender
{
	[self storeStepPartListFlagFromSwitch:stepPageBoldOutlinesSwitch forKey:STEP_PAGE_BOLD_OUTLINES_KEY];

}//end stepPageBoldOutlinesChanged:


//========== stepCalloutsAutomaticChanged: =====================================
//
// Purpose:		The user chose whether the callouts are put on the page by
//				themselves, with the file's placement of them left unread.
//
//==============================================================================
- (IBAction) stepCalloutsAutomaticChanged:(id)sender
{
	[self storeStepPartListFlagFromSwitch:stepCalloutsAutomaticSwitch
								   forKey:STEP_CALLOUTS_PLACED_AUTOMATICALLY_KEY];

}//end stepCalloutsAutomaticChanged:


//========== stepPartListOrientationsChanged: ==================================
//
// Purpose:		Switches the file the parts list orients its parts by, or opens
//				a chooser for one.
//
//==============================================================================
- (IBAction) stepPartListOrientationsChanged:(id)sender
{
	NSInteger tag = [[stepPartListOrientationsPopUp selectedItem] tag];

	if(tag == kStepPartListOrientationsChooseTag)
	{
		[self chooseStepPartListOrientations];
		return;
	}

	[[NSUserDefaults standardUserDefaults] setInteger:tag forKey:STEP_PART_LIST_ORIENTATIONS_SOURCE_KEY];

	[[self class] loadStepPartListOrientations];
	[self showStepPartListOrientations];
	[self postStepPartListDidChange];

}//end stepPartListOrientationsChanged:


//========== chooseStepPartListOrientations ====================================
//
// Purpose:		Picks a PLI control file and uses it. A cancel puts the menu
//				back on the file in use.
//
//==============================================================================
- (void) chooseStepPartListOrientations
{
	NSUserDefaults	*userDefaults	= [NSUserDefaults standardUserDefaults];
	NSOpenPanel		*chooser		= [NSOpenPanel openPanel];
	NSString		*current		= [[self class] stepPartListOrientationsPath];

	[chooser setCanChooseFiles:YES];
	[chooser setCanChooseDirectories:NO];
	[chooser setAllowsMultipleSelection:NO];
	[chooser setMessage:NSLocalizedString(@"StepPartListOrientationsChooserMessage", nil)];

	if(current != nil)
		[chooser setDirectoryURL:[NSURL fileURLWithPath:[current stringByDeletingLastPathComponent]]];

	if([chooser runModal] != NSModalResponseOK || [[chooser URLs] count] == 0)
	{
		[self showStepPartListOrientations];
		return;
	}

	[userDefaults setObject:[[[chooser URLs] objectAtIndex:0] path] forKey:STEP_PART_LIST_ORIENTATIONS_FILE_KEY];
	[userDefaults setInteger:StepPartListOrientationsFile forKey:STEP_PART_LIST_ORIENTATIONS_SOURCE_KEY];

	[[self class] loadStepPartListOrientations];
	[self showStepPartListOrientations];
	[self postStepPartListDidChange];

}//end chooseStepPartListOrientations


//========== showStepPartListOrientations ======================================
//
// Purpose:		Fills the menu, selects the file in use, and shows its path and
//				how many parts it orients, or why it gives none.
//
//==============================================================================
- (void) showStepPartListOrientations
{
	NSUserDefaults					*defaults		= [NSUserDefaults standardUserDefaults];
	NSPopUpButton					*popUp			= stepPartListOrientationsPopUp;
	NSMenu							*menu			= [popUp menu];
	NSString						*chosenPath		= [defaults stringForKey:STEP_PART_LIST_ORIENTATIONS_FILE_KEY];
	NSString						*lpubPath		= [LDrawPartListOrientations lpubDefaultFilePath];
	StepPartListOrientationsSource	 source			= [[self class] stepPartListOrientationsSource];
	NSString						*path			= [[self class] stepPartListOrientationsPath];
	LDrawPartListOrientations		*orientations	= [LDrawStepPartList partOrientations];
	NSMenuItem						*lpubItem		= [menu itemWithTag:StepPartListOrientationsLPub];
	NSMenuItem						*item			= nil;
	NSString						*text			= nil;

	// Items are added to the menu, not the button, which would drop one that
	// has the same title as another.
	while([popUp numberOfItems] > 2)
		[popUp removeItemAtIndex:2];
	[menu addItem:[NSMenuItem separatorItem]];

	if([chosenPath length] > 0)
	{
		item = [menu addItemWithTitle:[chosenPath lastPathComponent] action:NULL keyEquivalent:@""];
		[item setTag:StepPartListOrientationsFile];
		[item setToolTip:chosenPath];
	}

	item = [menu addItemWithTitle:NSLocalizedString(@"Choose File…", nil) action:NULL keyEquivalent:@""];
	[item setTag:kStepPartListOrientationsChooseTag];

	[lpubItem setEnabled:(lpubPath != nil)];
	[lpubItem setToolTip:lpubPath];
	[popUp selectItemWithTag:source];

	if(path == nil)
		text = NSLocalizedString(@"StepPartListOrientationsNone", nil);
	else if(orientations == nil)
		text = [NSString stringWithFormat:NSLocalizedString(@"StepPartListOrientationsUnreadableFormat", nil),
				[path stringByAbbreviatingWithTildeInPath]];
	else
		text = [NSString stringWithFormat:NSLocalizedString(@"StepPartListOrientationsCountFormat", nil),
				(unsigned long)[orientations count], [path stringByAbbreviatingWithTildeInPath]];

	[stepPartListOrientationsField setStringValue:text];
	[stepPartListOrientationsField setToolTip:path];

}//end showStepPartListOrientations


//========== storeStepPartListFlagFromSwitch:forKey: ===========================
//
// Purpose:		Stores a parts list switch and tells the open documents.
//
//==============================================================================
- (void) storeStepPartListFlagFromSwitch:(NSSwitch *)toggle forKey:(NSString *)key
{
	BOOL on = ([toggle state] == NSControlStateValueOn);

	[[self class] storeStepPartListFlag:on forKey:key];

}//end storeStepPartListFlagFromSwitch:forKey:


//---------- storeStepPartListFlag:forKey: ---------------------------[static]--
//
// Purpose:		Stores a parts list flag and tells the open documents and the
//				preferences window.
//
//------------------------------------------------------------------------------
+ (void) storeStepPartListFlag:(BOOL)on forKey:(NSString *)key
{
	[[NSUserDefaults standardUserDefaults] setBool:on forKey:key];

	[self pushStepPartListDefaults];
	[[NSNotificationCenter defaultCenter] postNotificationName:LDrawStepPartListDidChangeNotification
														object:nil];

}//end storeStepPartListFlag:forKey:


//========== stepPartListDidChange: ============================================
//
// Purpose:		Shows a parts list flag that a document window switched.
//
//==============================================================================
- (void) stepPartListDidChange:(NSNotification *)notification
{
	[self setStepPartListSwitch:stepPartListLPubScaleSwitch fromKey:STEP_PART_LIST_LPUB_SCALE_KEY];

}//end stepPartListDidChange:


//========== setStepPartListSwitch:fromKey: ====================================
//
// Purpose:		Shows what a stored parts list flag says.
//
//==============================================================================
- (void) setStepPartListSwitch:(NSSwitch *)toggle fromKey:(NSString *)key
{
	BOOL on = [[NSUserDefaults standardUserDefaults] boolForKey:key];

	[toggle setState:(on ? NSControlStateValueOn : NSControlStateValueOff)];

}//end setStepPartListSwitch:fromKey:


//========== postStepPartListDidChange =========================================
//
// Purpose:		Tells the open documents to re-evaluate their overlays.
//
//==============================================================================
- (void) postStepPartListDidChange
{
	[[NSNotificationCenter defaultCenter] postNotificationName:LDrawStepPartListDidChangeNotification
														object:nil];

}//end postStepPartListDidChange


#pragma mark -
#pragma mark Parts Pane

//========== partsLimitBrowserChanged: =========================================
//
// Purpose:		Whether the Part Browser hides the parts the limit does not
//				allow, or lists them dimmed.
//
//==============================================================================
- (IBAction) partsLimitBrowserChanged:(id)sender
{
	[[NSUserDefaults standardUserDefaults] setBool:([[sender selectedItem] tag] == 1)
											forKey:PARTS_LIMIT_BROWSER_SHOWS_ALL_KEY];
	[[NSNotificationCenter defaultCenter] postNotificationName:PartsLimitBrowserSettingDidChangeNotification
														object:nil];
}


//========== partsLimitMarksChanged: ===========================================
//
// Purpose:		Keeps the marks' settings and redraws the models with them.
//
//==============================================================================
- (IBAction) partsLimitMarksChanged:(id)sender
{
	NSUserDefaults	*defaults	= [NSUserDefaults standardUserDefaults];
	BOOL			 marks		= ([partsLimitMarksSwitch state] == NSControlStateValueOn);
	BOOL			 dims		= ([partsLimitDimsSwitch state] == NSControlStateValueOn);
	NSInteger		 style		= [[partsLimitMarkStylePopUp selectedItem] tag];

	[defaults setBool:marks forKey:PARTS_LIMIT_MARKS_KEY];
	[defaults setBool:dims forKey:PARTS_LIMIT_DIMS_OTHER_PARTS_KEY];
	[defaults setInteger:style forKey:PARTS_LIMIT_MARK_STYLE_KEY];
	[defaults setObject:MarkColorComponents([partsLimitNotAvailableWell color])
				 forKey:PARTS_LIMIT_NOT_AVAILABLE_COLOR_KEY];
	[defaults setObject:MarkColorComponents([partsLimitTooManyWell color]) forKey:PARTS_LIMIT_TOO_MANY_COLOR_KEY];

	[[PartsLimitManager sharedManager] applyMarkSettings];
	[self setPartsMarksValues];

}//end partsLimitMarksChanged:


//========== partsLimitMarksDidChange: =========================================
//
// Purpose:		View > Parts Limit turned the marks on or off.
//
//==============================================================================
- (void) partsLimitMarksDidChange:(NSNotification *)notification
{
	[self setPartsMarksValues];
}


//========== updatePartsData: ==================================================
//
// Purpose:		Downloads what changed since the last check, even within a day.
//
//==============================================================================
- (IBAction) updatePartsData:(id)sender
{
	[[PartsLimitManager sharedManager] updateDataForcing:YES window:preferencesWindow completion:nil];

	// The button stays off while the update runs. Its end notification turns
	// the button back on.
	[self setPartsPaneValues];

}//end updatePartsData:


//========== partsDataIntervalChanged: =========================================
//==============================================================================
- (IBAction) partsDataIntervalChanged:(id)sender
{
	[[NSUserDefaults standardUserDefaults] setInteger:[[sender selectedItem] tag]
											   forKey:PARTS_DATA_UPDATE_INTERVAL_KEY];
}


//========== partsDataUpdateDidEnd: ============================================
//
// Purpose:		Shows the data's new age, and turns the button back on.
//
//==============================================================================
- (void) partsDataUpdateDidEnd:(NSNotification *)notification
{
	[self setPartsPaneValues];
}


#pragma mark -
#pragma mark Colors Pane

//========== backgroundColorWellChanged: =======================================
//
// Purpose:		The color for the LDraw views' background has been changed.
//				Update the value in the preferences.
//
//==============================================================================
- (IBAction) backgroundColorWellChanged:(NSColorWell *)sender
{
	NSColor *newColor = [sender color];

	[[NSUserDefaults standardUserDefaults] setColor:newColor forKey:LDRAW_VIEWER_BACKGROUND_COLOR_KEY];

	[[NSNotificationCenter defaultCenter] postNotificationName:LDrawViewBackgroundColorDidChangeNotification
														object:newColor];

}//end backgroundColorWellChanged:


//========== modelsColorWellChanged: ===========================================
//
// Purpose:		This syntax-color well changed. Update the value in preferences.
//
//==============================================================================
- (IBAction) modelsColorWellChanged:(NSColorWell *)sender
{
	[self storeSyntaxColor:[sender color] forKey:SYNTAX_COLOR_MODELS_KEY];

}//end modelsColorWellChanged:


//========== stepsColorWellChanged: ============================================
//
// Purpose:		This syntax-color well changed. Update the value in preferences.
//
//==============================================================================
- (IBAction) stepsColorWellChanged:(NSColorWell *)sender
{
	[self storeSyntaxColor:[sender color] forKey:SYNTAX_COLOR_STEPS_KEY];

}//end stepsColorWellChanged:


//========== partsColorWellChanged: ============================================
//
// Purpose:		This syntax-color well changed. Update the value in preferences.
//
//==============================================================================
- (IBAction) partsColorWellChanged:(NSColorWell *)sender
{
	[self storeSyntaxColor:[sender color] forKey:SYNTAX_COLOR_PARTS_KEY];

}//end partsColorWellChanged:


//========== primitivesColorWellChanged: =======================================
//
// Purpose:		This syntax-color well changed. Update the value in preferences.
//
//==============================================================================
- (IBAction) primitivesColorWellChanged:(NSColorWell *)sender
{
	[self storeSyntaxColor:[sender color] forKey:SYNTAX_COLOR_PRIMITIVES_KEY];

}//end primitivesColorWellChanged:


//========== colorsColorWellChanged: ===========================================
//
// Purpose:		This syntax-color well changed. Update the value in preferences.
//
//==============================================================================
- (IBAction) colorsColorWellChanged:(NSColorWell *)sender
{
	[self storeSyntaxColor:[sender color] forKey:SYNTAX_COLOR_COLORS_KEY];

}//end colorsColorWellChanged:


//========== commentsColorWellChanged: =========================================
//
// Purpose:		This syntax-color well changed. Update the value in preferences.
//
//==============================================================================
- (IBAction) commentsColorWellChanged:(NSColorWell *)sender
{
	[self storeSyntaxColor:[sender color] forKey:SYNTAX_COLOR_COMMENTS_KEY];

}//end commentsColorWellChanged:


//========== unknownColorWellChanged: ==========================================
//
// Purpose:		This syntax-color well changed. Update the value in preferences.
//
//==============================================================================
- (IBAction) unknownColorWellChanged:(NSColorWell *)sender
{
	[self storeSyntaxColor:[sender color] forKey:SYNTAX_COLOR_UNKNOWN_KEY];

}//end unknownColorWellChanged:


//========== storeSyntaxColor:forKey: ==========================================
//
// Purpose:		Stores a file contents color and tells the open documents.
//
//==============================================================================
- (void) storeSyntaxColor:(NSColor *)color forKey:(NSString *)key
{
	[[NSUserDefaults standardUserDefaults] setColor:color forKey:key];

	[[NSNotificationCenter defaultCenter] postNotificationName:LDrawSyntaxColorsDidChangeNotification
														object:NSApp];

}//end storeSyntaxColor:forKey:


#pragma mark -
#pragma mark LSynth Pane

//========== lsynthChooseExecutable: ===========================================
//
// Purpose:		The user wishes to choose their own LSynth executable.
//
//==============================================================================
- (IBAction) lsynthChooseExecutable:(id)sender
{
	NSOpenPanel	*chooser		= [NSOpenPanel openPanel];
	NSString	*accessoryText	= NSLocalizedString(@"LSynth source and ready-built programs are at "
												   @"http://lsynth.sourceforge.net/. The Bricksmith sources "
												   @"also hold a version changed to work with Bricksmith.", nil);

	[chooser setCanChooseFiles:YES];
	[chooser setCanChooseDirectories:NO];
	[chooser setTitle:NSLocalizedString([LDrawHostChrome chooseLSynthExecutableTitleKey], nil)];
	[chooser setMessage:NSLocalizedString([LDrawHostChrome lsynthExecutableChooserMessageKey], nil)];
	[chooser setAccessoryView:[PreferencesForm chooserAccessoryViewWithText:accessoryText]];
	[chooser setAccessoryViewDisclosed:YES];
	[chooser setPrompt:NSLocalizedString([LDrawHostChrome choosePromptKey], nil)];

	if([chooser runModal] == NSModalResponseOK)
	{
		NSURL *executableURL = [[chooser URLs] objectAtIndex:0];

		// TODO: validation?
		if([executableURL isFileURL])
		{
			[lsynthExecutablePath setStringValue:[executableURL path]];
			[[NSUserDefaults standardUserDefaults] setObject:[executableURL path] forKey:LSYNTH_EXECUTABLE_PATH_KEY];
		}
		else
			NSBeep(); // sanity check
	}

}//end lsynthChooseExecutable:


//========== lsynthChooseConfiguration: ========================================
//
// Purpose:		The user wishes to choose their own LSynth configuration file.
//
//==============================================================================
- (IBAction) lsynthChooseConfiguration:(id)sender
{
	NSUserDefaults	*userDefaults			= [NSUserDefaults standardUserDefaults];
	NSString		*currentConfiguration	= [userDefaults stringForKey:LSYNTH_CONFIGURATION_PATH_KEY];
	NSOpenPanel		*chooser				= [NSOpenPanel openPanel];
	NSString		*accessoryText			= NSLocalizedString(@"Bricksmith comes with a default LSynth configuration "
															   @"file. It defines the common flexible parts such as "
															   @"bands, chains and tubes. You may use your own "
															   @"version of the file to customize them.", nil);

	[chooser setCanChooseFiles:YES];
	[chooser setCanChooseDirectories:NO];
	[chooser setTitle:NSLocalizedString([LDrawHostChrome chooseLSynthConfigurationTitleKey], nil)];
	[chooser setMessage:NSLocalizedString([LDrawHostChrome lsynthConfigurationChooserMessageKey], nil)];
	[chooser setAccessoryView:[PreferencesForm chooserAccessoryViewWithText:accessoryText]];
	[chooser setAccessoryViewDisclosed:YES];
	[chooser setPrompt:NSLocalizedString([LDrawHostChrome choosePromptKey], nil)];

	if([chooser runModal] == NSModalResponseOK)
	{
		NSURL *configurationURL = [[chooser URLs] objectAtIndex:0];

		// TODO: validation?
		if([configurationURL isFileURL])
		{
			[lsynthConfigurationPath setStringValue:[configurationURL path]];
			[userDefaults setObject:[configurationURL path] forKey:LSYNTH_CONFIGURATION_PATH_KEY];

			// reload config if changed
			if([currentConfiguration isEqualToString:[configurationURL path]])
				[[LSynthConfiguration sharedInstance] parseLsynthConfig:[configurationURL path]];
		}
		else
			NSBeep(); // sanity check
	}

}//end lsynthChooseConfiguration:


//========== lsynthTransparencySliderChanged: ==================================
//
// Purpose:		The user has changed the LSynth selection transparency
//
//==============================================================================
- (IBAction) lsynthTransparencySliderChanged:(id)sender
{
	[[NSUserDefaults standardUserDefaults] setInteger:[sender integerValue] forKey:LSYNTH_SELECTION_TRANSPARENCY_KEY];
	[lsynthTransparencyText setIntegerValue:[sender integerValue]];
	[self lsynthRequiresRedisplay];

}//end lsynthTransparencySliderChanged:


//========== lsynthTransparencyTextChanged: ====================================
//
// Purpose:		The user has changed the LSynth selection transparency
//
//==============================================================================
- (IBAction) lsynthTransparencyTextChanged:(id)sender
{
	[[NSUserDefaults standardUserDefaults] setInteger:[sender integerValue] forKey:LSYNTH_SELECTION_TRANSPARENCY_KEY];
	[lsynthTransparencySlider setIntegerValue:[sender integerValue]];
	[self lsynthRequiresRedisplay];

}//end lsynthTransparencyTextChanged:


//========== lsynthSelectionColorWellClicked: ==================================
//
// Purpose:		The user has changed the LSynth selection color
//
//==============================================================================
- (IBAction) lsynthSelectionColorWellClicked:(NSColorWell *)sender
{
	NSColor			*newColor		= [sender color];
	NSUserDefaults	*userDefaults	= [NSUserDefaults standardUserDefaults];
	NSColor			*rgba			= [newColor colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: newColor;

	[userDefaults setColor:newColor forKey:LSYNTH_SELECTION_COLOR_KEY];

	// Mirror into the Foundation-only RGBA key so LDrawCore can read the
	// current selection color without depending on NSColor.
	[userDefaults setObject:@[ @([rgba redComponent]),
							   @([rgba greenComponent]),
							   @([rgba blueComponent]),
							   @([rgba alphaComponent]) ]
					 forKey:LSYNTH_SELECTION_COLOR_RGBA_KEY];
	[self lsynthRequiresRedisplay];

}//end lsynthSelectionColorWellClicked:


//========== lsynthSelectionModeChanged: =======================================
//
// Purpose:		User has chosen between transparency, color or both
//
//==============================================================================
- (IBAction) lsynthSelectionModeChanged:(id)sender
{
	[[NSUserDefaults standardUserDefaults] setInteger:[lsynthSelectionModePopUp selectedTag]
											   forKey:LSYNTH_SELECTION_MODE_KEY];

	[self setLSynthPaneValues];
	[self lsynthRequiresRedisplay];

}//end lsynthSelectionModeChanged:


//========== lsynthSaveSynthesizedPartsChanged: ================================
//
// Purpose:		User has toggled the 'Save synthesized parts' switch
//
//==============================================================================
- (IBAction) lsynthSaveSynthesizedPartsChanged:(id)sender
{
	BOOL on = ([lsynthSaveSynthesizedParts state] == NSControlStateValueOn);

	[[NSUserDefaults standardUserDefaults] setBool:on forKey:LSYNTH_SAVE_SYNTHESIZED_PARTS_KEY];

}//end lsynthSaveSynthesizedPartsChanged:


//========== lsynthShowBasicPartsListChanged: ==================================
//
// Purpose:		User has toggled the 'Show simple parts list' switch
//
//==============================================================================
- (IBAction) lsynthShowBasicPartsListChanged:(id)sender
{
	BOOL on = ([lsynthShowBasicPartsList state] == NSControlStateValueOn);

	[[NSUserDefaults standardUserDefaults] setBool:on forKey:LSYNTH_SHOW_BASIC_PARTS_LIST_KEY];

	// Regenerate LSynth part menus
	[[LDrawApplication shared] populateLSynthModelMenus];

}//end lsynthShowBasicPartsListChanged:


//========== lsynthRequiresRedisplay ===========================================
//
// Purpose:		Tells LSynth parts to redraw, since the selection highlight
//				changed.
//
//==============================================================================
- (void) lsynthRequiresRedisplay
{
	[[NSNotificationCenter defaultCenter] postNotificationName:LSynthSelectionDisplayDidChangeNotification
														object:NSApp];

}//end lsynthRequiresRedisplay


//========== lsynthRequiresResynthesis =========================================
//
// Purpose:		Tells LSynth parts to synthesize again, since the executable or
//				the configuration file changed.
//
//==============================================================================
- (void) lsynthRequiresResynthesis
{
	[[NSNotificationCenter defaultCenter] postNotificationName:LSynthResynthesisRequiredNotification
														object:NSApp];

}//end lsynthRequiresResynthesis


#pragma mark -
#pragma mark SIDEBAR
#pragma mark -

//**** NSTableViewDataSource ****
//========== numberOfRowsInTableView: ==========================================
//
// Purpose:		One row per pane.
//
//==============================================================================
- (NSInteger) numberOfRowsInTableView:(NSTableView *)tableView
{
	return [paneIdentifiers count];

}//end numberOfRowsInTableView:


//**** NSTableViewDelegate ****
//========== tableView:viewForTableColumn:row: =================================
//
// Purpose:		A pane's small icon and name.
//
//==============================================================================
- (NSView *) tableView:(NSTableView *)tableView
	viewForTableColumn:(NSTableColumn *)tableColumn
				   row:(NSInteger)row
{
	NSString		*identifier	= paneIdentifiers[row];
	NSTableCellView	*cell		= [tableView makeViewWithIdentifier:@"PaneCell" owner:self];

	if(cell == nil)
	{
		NSImageView	*imageView	= [[NSImageView alloc] init];
		NSTextField	*textField	= [NSTextField labelWithString:@""];

		cell = [[NSTableCellView alloc] init];
		[cell setIdentifier:@"PaneCell"];

		[imageView setTranslatesAutoresizingMaskIntoConstraints:NO];
		[textField setTranslatesAutoresizingMaskIntoConstraints:NO];
		[textField setLineBreakMode:NSLineBreakByTruncatingTail];
		[cell addSubview:imageView];
		[cell addSubview:textField];
		[cell setImageView:imageView];
		[cell setTextField:textField];

		[NSLayoutConstraint activateConstraints:@[
			[[imageView leadingAnchor] constraintEqualToAnchor:[cell leadingAnchor] constant:2],
			[[imageView centerYAnchor] constraintEqualToAnchor:[cell centerYAnchor]],
			[[imageView widthAnchor] constraintEqualToConstant:20],
			[[textField leadingAnchor] constraintEqualToAnchor:[imageView trailingAnchor] constant:6],
			[[textField trailingAnchor] constraintLessThanOrEqualToAnchor:[cell trailingAnchor] constant:-2],
			[[textField centerYAnchor] constraintEqualToAnchor:[cell centerYAnchor]],
		]];
	}

	[[cell textField] setStringValue:NSLocalizedString(identifier, nil)];
	[[cell imageView] setImage:[NSImage imageWithSystemSymbolName:SymbolNameForPane(identifier)
										 accessibilityDescription:nil]];

	return cell;

}//end tableView:viewForTableColumn:row:


//**** NSTableViewDelegate ****
//========== tableViewSelectionDidChange: ======================================
//
// Purpose:		Shows the pane picked in the sidebar.
//
//==============================================================================
- (void) tableViewSelectionDidChange:(NSNotification *)notification
{
	NSInteger row = [sidebarTable selectedRow];

	if(row >= 0)
		[self showPaneWithIdentifier:paneIdentifiers[row]];

}//end tableViewSelectionDidChange:


//========== selectPaneWithIdentifier: =========================================
//
// Purpose:		Selects a pane in the sidebar and shows it.
//
//==============================================================================
- (void) selectPaneWithIdentifier:(NSString *)identifier
{
	NSUInteger row = [paneIdentifiers indexOfObject:identifier];

	if(row == NSNotFound)
		return;

	[sidebarTable selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
	[self showPaneWithIdentifier:identifier];

}//end selectPaneWithIdentifier:


//========== showPaneWithIdentifier: ===========================================
//
// Purpose:		Puts a pane on the right and fits the window to it.
//
//==============================================================================
- (void) showPaneWithIdentifier:(NSString *)identifier
{
	NSScrollView *pane = panes[identifier];

	if(pane == nil || [identifier isEqualToString:selectedPaneIdentifier])
		return;

	[[detailView subviews] makeObjectsPerformSelector:@selector(removeFromSuperview)];
	[detailView addSubview:pane];
	[NSLayoutConstraint activateConstraints:@[
		[[pane leadingAnchor] constraintEqualToAnchor:[detailView leadingAnchor]],
		[[pane trailingAnchor] constraintEqualToAnchor:[detailView trailingAnchor]],
		[[pane topAnchor] constraintEqualToAnchor:[detailView topAnchor]],
		[[pane bottomAnchor] constraintEqualToAnchor:[detailView bottomAnchor]],
	]];

	selectedPaneIdentifier = identifier;
	[preferencesWindow setTitle:NSLocalizedString(identifier, nil)];
	[self fitWindowToPane:pane];

}//end showPaneWithIdentifier:


//========== fitWindowToPane: ==================================================
//
// Purpose:		Makes the window as tall as the pane, keeping its top edge in
//				place. A pane taller than the screen scrolls.
//
//==============================================================================
- (void) fitWindowToPane:(NSScrollView *)pane
{
	NSScreen	*screen			= [preferencesWindow screen] ?: [NSScreen mainScreen];
	NSRect		 frame			= [preferencesWindow frame];
	CGFloat		 barsHeight		= NSHeight(frame) - NSHeight([preferencesWindow contentLayoutRect]);
	CGFloat		 paneHeight		= [[pane documentView] fittingSize].height;
	CGFloat		 newHeight		= MAX(kMinWindowHeight, paneHeight + barsHeight);

	newHeight			= MIN(newHeight, NSHeight([screen visibleFrame]));
	frame.origin.y		+= NSHeight(frame) - newHeight;
	frame.size.height	= newHeight;

	[preferencesWindow setFrame:frame display:YES animate:[preferencesWindow isVisible]];

}//end fitWindowToPane:


#pragma mark -
#pragma mark TOOLBAR DELEGATE
#pragma mark -

//**** NSToolbarDelegate ****
//========== toolbarAllowedItemIdentifiers: ====================================
//
// Purpose:		Only a separator that follows the sidebar edge.
//
//==============================================================================
- (NSArray<NSToolbarItemIdentifier> *) toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
	return @[NSToolbarSidebarTrackingSeparatorItemIdentifier];

}//end toolbarAllowedItemIdentifiers:


//**** NSToolbarDelegate ****
//========== toolbarDefaultItemIdentifiers: ====================================
//
// Purpose:		Only a separator that follows the sidebar edge.
//
//==============================================================================
- (NSArray<NSToolbarItemIdentifier> *) toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
	return [self toolbarAllowedItemIdentifiers:toolbar];

}//end toolbarDefaultItemIdentifiers:


//**** NSToolbarDelegate ****
//========== toolbar:itemForItemIdentifier:willBeInsertedIntoToolbar: ==========
//
// Purpose:		The toolbar has no items of its own.
//
//==============================================================================
- (NSToolbarItem *) toolbar:(NSToolbar *)toolbar
	  itemForItemIdentifier:(NSToolbarItemIdentifier)itemIdentifier
  willBeInsertedIntoToolbar:(BOOL)flag
{
	return nil;

}//end toolbar:itemForItemIdentifier:willBeInsertedIntoToolbar:


#pragma mark -
#pragma mark WINDOW DELEGATE
#pragma mark -

//**** NSWindowDelegate ****
//========== windowWillClose: ==================================================
//
// Purpose:		Remembers the pane and the window position for next time.
//
//==============================================================================
- (void) windowWillClose:(NSNotification *)notification
{
	[[NSUserDefaults standardUserDefaults] setObject:selectedPaneIdentifier
											  forKey:PREFERENCES_LAST_TAB_DISPLAYED];

	// Cocoa autosaving doesn't necessarily get restored when we need it to, so
	// we have to track in manually.
	[preferencesWindow saveFrameUsingName:PREFERENCES_WINDOW_AUTOSAVE_NAME];

}//end windowWillClose:


#pragma mark -
#pragma mark UTILITIES
#pragma mark -

//---------- ensureDefaults ------------------------------------------[static]--
//
// Purpose:		Verifies that all expected settings exist in preferences. If a
//				setting is not found, it is restored to its default value.
//
//				This method should be called upon program launch, so that the
//				rest of the program need not worry about preference
//				error-checking.
//
//------------------------------------------------------------------------------
+ (void) ensureDefaults
{
	[LDrawPreferences ensureDefaults:[NSUserDefaults standardUserDefaults]
				previousPartCategory:NSLocalizedString(@"Brick", nil)];

	NSUserDefaults		*userDefaults		= [NSUserDefaults standardUserDefaults];
	NSMutableDictionary	*initialDefaults	= [NSMutableDictionary dictionary];

	NSColor				*backgroundColor	= FallbackColorForPreferenceKey(LDRAW_VIEWER_BACKGROUND_COLOR_KEY);
	NSColor				*modelsColor		= FallbackColorForPreferenceKey(SYNTAX_COLOR_MODELS_KEY);
	NSColor				*stepsColor			= FallbackColorForPreferenceKey(SYNTAX_COLOR_STEPS_KEY);
	NSColor				*partsColor			= FallbackColorForPreferenceKey(SYNTAX_COLOR_PARTS_KEY);
	NSColor				*primitivesColor	= FallbackColorForPreferenceKey(SYNTAX_COLOR_PRIMITIVES_KEY);
	NSColor				*colorsColor		= FallbackColorForPreferenceKey(SYNTAX_COLOR_COLORS_KEY);
	NSColor				*commentsColor		= FallbackColorForPreferenceKey(SYNTAX_COLOR_COMMENTS_KEY);
	NSColor				*removeGroupColor	= FallbackColorForPreferenceKey(SYNTAX_COLOR_REMOVE_GROUP_KEY);
	NSColor				*unknownColor		= FallbackColorForPreferenceKey(SYNTAX_COLOR_UNKNOWN_KEY);

	// AppKit-only color defaults. Numeric/string keys are registered by
	// LDrawPreferences so other hosts can seed them without NSColor.
	[initialDefaults setObject:archivedData(backgroundColor)	forKey:LDRAW_VIEWER_BACKGROUND_COLOR_KEY];
	[initialDefaults setObject:archivedData(modelsColor)		forKey:SYNTAX_COLOR_MODELS_KEY];
	[initialDefaults setObject:archivedData(stepsColor)			forKey:SYNTAX_COLOR_STEPS_KEY];
	[initialDefaults setObject:archivedData(partsColor)			forKey:SYNTAX_COLOR_PARTS_KEY];
	[initialDefaults setObject:archivedData(primitivesColor)	forKey:SYNTAX_COLOR_PRIMITIVES_KEY];
	[initialDefaults setObject:archivedData(commentsColor)		forKey:SYNTAX_COLOR_COMMENTS_KEY];
	[initialDefaults setObject:archivedData(removeGroupColor)	forKey:SYNTAX_COLOR_REMOVE_GROUP_KEY];
	[initialDefaults setObject:archivedData(colorsColor)		forKey:SYNTAX_COLOR_COLORS_KEY];
	[initialDefaults setObject:archivedData(unknownColor)		forKey:SYNTAX_COLOR_UNKNOWN_KEY];

	NSColor *lsynthSelectionColor = FallbackColorForPreferenceKey(LSYNTH_SELECTION_COLOR_KEY);
	[initialDefaults setObject:archivedData(lsynthSelectionColor) forKey:LSYNTH_SELECTION_COLOR_KEY];
	{
		NSColor *rgbaColor = [lsynthSelectionColor colorUsingColorSpace:[NSColorSpace sRGBColorSpace]]
							 ?: lsynthSelectionColor;
		[initialDefaults setObject:@[ @([rgbaColor redComponent]),
									  @([rgbaColor greenComponent]),
									  @([rgbaColor blueComponent]),
									  @([rgbaColor alphaComponent]) ]
							forKey:LSYNTH_SELECTION_COLOR_RGBA_KEY];
	}

	[userDefaults registerDefaults:initialDefaults];

}//end ensureDefaults


//---------- stepPartListOrientationsSource --------------------------[static]--
//
// Purpose:		Which control file is in use. Bricksmith's own when nothing
//				valid is stored.
//
//------------------------------------------------------------------------------
+ (StepPartListOrientationsSource) stepPartListOrientationsSource
{
	NSUserDefaults	*userDefaults	= [NSUserDefaults standardUserDefaults];
	BOOL			 hasChosenFile	= ([[userDefaults stringForKey:STEP_PART_LIST_ORIENTATIONS_FILE_KEY] length] > 0);
	NSInteger		 source			= [userDefaults integerForKey:STEP_PART_LIST_ORIENTATIONS_SOURCE_KEY];

	// A file chosen before there was a source setting stays in use.
	if([userDefaults objectForKey:STEP_PART_LIST_ORIENTATIONS_SOURCE_KEY] == nil)
		return hasChosenFile ? StepPartListOrientationsFile : StepPartListOrientationsBricksmith;

	switch(source)
	{
		case StepPartListOrientationsLPub:
			return StepPartListOrientationsLPub;
		case StepPartListOrientationsFile:
			return hasChosenFile ? StepPartListOrientationsFile : StepPartListOrientationsBricksmith;
		default:
			return StepPartListOrientationsBricksmith;
	}

}//end stepPartListOrientationsSource


//---------- stepPartListOrientationsPath ----------------------------[static]--
//
// Purpose:		The control file in use, or nil when LPub3D's is picked but not
//				installed.
//
//------------------------------------------------------------------------------
+ (NSString *) stepPartListOrientationsPath
{
	NSUserDefaults *userDefaults = [NSUserDefaults standardUserDefaults];

	switch([self stepPartListOrientationsSource])
	{
		case StepPartListOrientationsLPub:
			return [LDrawPartListOrientations lpubDefaultFilePath];
		case StepPartListOrientationsFile:
			return [userDefaults stringForKey:STEP_PART_LIST_ORIENTATIONS_FILE_KEY];
		default:
			return [[NSBundle mainBundle] pathForResource:@"pli" ofType:@"mpd"];
	}

}//end stepPartListOrientationsPath


//---------- loadStepPartListOrientations ----------------------------[static]--
//
// Purpose:		Reads the control file into the parts list, or clears it.
//
// Notes:		Read once here, not every time a list is packed, because the
//				file is large and rarely changes.
//
//------------------------------------------------------------------------------
+ (void) loadStepPartListOrientations
{
	NSString					*path			= [self stepPartListOrientationsPath];
	LDrawPartListOrientations	*orientations	= nil;

	if(path != nil)
		orientations = [LDrawPartListOrientations orientationsWithContentsOfFile:path error:NULL];

	[LDrawStepPartList setPartOrientations:orientations];

}//end loadStepPartListOrientations


//---------- pushStepPartListDefaults --------------------------------[static]--
//
// Purpose:		Copies the parts list preferences into LDrawStepPartList, which
//				does not read user defaults.
//
//------------------------------------------------------------------------------
+ (void) pushStepPartListDefaults
{
	NSUserDefaults *userDefaults = [NSUserDefaults standardUserDefaults];

	[LDrawStepPartList setEnabled:[userDefaults boolForKey:SHOW_STEP_PART_LIST_KEY]];
	[LDrawStepPartList setIncludesSubmodels:[userDefaults boolForKey:STEP_PART_LIST_SUBMODELS_KEY]];
	[LDrawStepPartList setFollowsStepRotation:[userDefaults boolForKey:STEP_PART_LIST_FOLLOWS_STEP_KEY]];
	[LDrawStepPartList setUsesLPubScale:[userDefaults boolForKey:STEP_PART_LIST_LPUB_SCALE_KEY]];
	[LDrawStepPartList setDrawsBoldOutlines:[userDefaults boolForKey:STEP_PAGE_BOLD_OUTLINES_KEY]];
	[LDrawStepPartList setPlacesCalloutsAutomatically:[userDefaults boolForKey:STEP_CALLOUTS_PLACED_AUTOMATICALLY_KEY]];

	// Not a preference: the page shows its number whenever the file does.
	[LDrawStepPartList setShowsPageNumber:YES];

}//end pushStepPartListDefaults


//========== changeLDrawFolderPath: ============================================
//
// Purpose:		A new folder path has been chose as the LDraw folder. We need to
//				check it out and reload the parts from it.
//
//==============================================================================
- (void) changeLDrawFolderPath:(NSString *)folderPath
{
	PartLibraryController	*libraryController	= [LDrawApplication sharedPartLibraryController];
	NSUserDefaults			*userDefaults		= [NSUserDefaults standardUserDefaults];

	[LDrawPathTextField setStringValue:folderPath];

	// Record this new folder in preferences whether it's right or not. We'll
	// let them sink their own ship here.
	[userDefaults setObject:folderPath forKey:LDRAW_PATH_KEY];
	[[LDrawPaths sharedPaths] setPreferredLDrawPath:folderPath];

	if([libraryController validateLDrawFolderWithMessage:folderPath])
		[self reloadParts:self];
	//else we displayed an error message already.

}//end changeLDrawFolderPath:


#pragma mark -
#pragma mark <NSTextFieldDelegate>
#pragma mark -

//========== controlTextDidEndEditing: =========================================
//
// Purpose:		The user finished editing a text field.  Used specifically by
//              the LSynth pane to validate and resynthesize in a timely fashion.
//
//==============================================================================
- (void) controlTextDidEndEditing:(NSNotification *)aNotification
{
	NSTextField		*textField				= [aNotification object];
	NSUserDefaults	*userDefaults			= [NSUserDefaults standardUserDefaults];
	NSString		*currentExecutable		= [userDefaults stringForKey:LSYNTH_EXECUTABLE_PATH_KEY];
	NSString		*currentConfiguration	= [userDefaults stringForKey:LSYNTH_CONFIGURATION_PATH_KEY];

	// The user manually changed the LSynth executable path
	// TODO: run validating synthesis
	if(textField == lsynthExecutablePath)
	{
		NSURL *executablePathAsURL = [NSURL fileURLWithPath:[lsynthExecutablePath stringValue]];

		if([executablePathAsURL isFileURL] && ![currentExecutable isEqualToString:[executablePathAsURL path]])
		{
			[userDefaults setObject:[executablePathAsURL path] forKey:LSYNTH_EXECUTABLE_PATH_KEY];
			[self lsynthRequiresResynthesis];
		}
		// No path - it's been deleted
		else if(   ([[executablePathAsURL path] length] == 0 || [[executablePathAsURL path] isMatchedByRegex:@"^\\s+$"])
				&& executablePathAsURL
				&& ![currentExecutable isEqualToString:[executablePathAsURL path]])
		{
			[userDefaults setObject:@"" forKey:LSYNTH_EXECUTABLE_PATH_KEY];
			[self lsynthRequiresResynthesis];
		}
		else if(executablePathAsURL)
			NSBeep(); // sanity check
	}

	// The user manually changed the LSynth config path
	// TODO: run validating synthesis
	else if(textField == lsynthConfigurationPath)
	{
		NSURL *configPathAsURL = [NSURL fileURLWithPath:[lsynthConfigurationPath stringValue]];

		if([configPathAsURL isFileURL])
		{
			[userDefaults setObject:[configPathAsURL path] forKey:LSYNTH_CONFIGURATION_PATH_KEY];

			// reload config if changed
			if(![currentConfiguration isEqualToString:[configPathAsURL path]])
			{
				[[LSynthConfiguration sharedInstance] parseLsynthConfig:[configPathAsURL path]];
				[[LDrawApplication shared] populateLSynthModelMenus];
				[self lsynthRequiresResynthesis];
			}
		}
		// No path - it's been deleted
		else if(!configPathAsURL || [[configPathAsURL path] length] == 0)
		{
			[userDefaults setObject:@"" forKey:LSYNTH_CONFIGURATION_PATH_KEY];
			NSString *bundledConfigPath = [LDrawLSynthPanelModel configPathInBundle:[NSBundle mainBundle]];
			[[LSynthConfiguration sharedInstance] parseLsynthConfig:bundledConfigPath];
			[[LDrawApplication shared] populateLSynthModelMenus];
			[self lsynthRequiresResynthesis];
		}
		else
			NSBeep(); // sanity check
	}

}//end controlTextDidEndEditing:

@end

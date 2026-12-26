//==============================================================================
//
// File:		LDrawDocument.m
//
// Purpose:		Document controller for an LDraw document.
//
//				Opens the document and manages its editor and viewer. This is
//				the central class of the application's user interface.
//
// Threading:	The LDrawFile encapsulated in this class is a shared resource.
//				We must take care not to edit it while it is being drawn in
//				another thread. As such, all the calls in the "Undoable
//				Activities" section are bracketed with the appropriate locking
//				calls. (ANY edit of the document should be undoable.)
//
//  Created by Allen Smith on 2/14/05.
//  Copyright (c) 2005. All rights reserved.
//==============================================================================
#import "LDrawDocument.h"

#import <AMSProgressBar/AMSProgressBar.h>

#import <LDrawCore/LDrawColor.h>
#import <LDrawCore/LDrawComment.h>
#import <LDrawCore/LDrawConditionalLine.h>
#import <LDrawCore/LDrawContainer.h>
#import <LDrawCore/LDrawDirective.h>
#import <LDrawCore/LDrawDragHandle.h>
#import <LDrawCore/LDrawDrawableElement.h>
#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawGroupedObject.h>
#import <LDrawCore/LDrawHighResPrimitives.h>
#import <LDrawCore/LDrawKeys.h>
#import <LDrawCore/LDrawLine.h>
#import <LDrawCore/LDrawModelManager.h>
#import <LDrawCore/LDrawLSynth.h>
#import <LDrawCore/LDrawLSynthDirective.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawCore/LDrawPartLibrary.h>
#import <LDrawCore/LDrawPartReport.h>
#import <LDrawCore/LDrawPaths.h>
#import <LDrawCore/LDrawQuadrilateral.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawCore/LDrawTriangle.h>
#import <LDrawCore/LDrawUtilities.h>
#import <LDrawCore/LPubCommand.h>
#import <LDrawCore/LPubPliCameraAngles.h>
#import <LDrawCore/LPubPliConstrain.h>
#import <LDrawCore/LPubRemoveGroup.h>

#import <LDrawEditing/LDrawClipboard.h>
#import <LDrawEditing/LDrawEditorStrings.h>
#import <LDrawEditing/LDrawInsertion.h>
#import <LDrawEditing/LDrawMLCadGroup.h>
#import <LDrawEditing/LDrawOutline.h>
#import <LDrawEditing/LDrawPaste.h>
#import <LDrawEditing/LDrawSearch.h>
#import <LDrawEditing/LDrawSelection.h>
#import <LDrawEditing/LDrawStructure.h>
#import <LDrawEditing/LDrawViewportPolicy.h>
#import <LDrawEditing/LDrawViewportDrop.h>

#import <LDrawFeatures/LDrawColorPanelModel.h>
#import <LDrawFeatures/LDrawGrid.h>
#import <LDrawFeatures/LDrawPartLimitSession.h>
#import <LDrawFeatures/LDrawPreferences.h>
#import <LDrawFeatures/LDrawRelatedParts.h>
#import <LDrawFeatures/LDrawStepPartList.h>
#import <LDrawFeatures/LDrawStepPartListEdit.h>
#import <LDrawFeatures/LDrawStepPartListPageAnchor.h>
#import <LDrawFeatures/LDrawStepPartListPageFitter.h>
#import <LDrawFeatures/LDrawStepPartListPolicy.h>
#import <LDrawFeatures/LSynthConfiguration.h>

#import <LDrawFeatures/LDrawStepCallout.h>
#import <LDrawStepEditing/LDrawStepCalloutEdit.h>
#import <LDrawStepRendering/LDrawStepCalloutPath.h>

#import "DimensionsPanel.h"
#import "DocumentToolbarController.h"
#import "ExtendedSplitView.h"
#import "IconTextCell.h"
#import "Inspector.h"
#import "LDrawApplication.h"
#import "LDrawColorPanelController.h"
#import "LDrawDocument+Arranging.h"
#import "LDrawDocument+EditMenu.h"
#import "LDrawDocument+Inserting.h"
#import "LDrawDocument+LPubPage.h"
#import "LDrawDocument+Menus.h"
#import "LDrawDocument+ModelsMenu.h"
#import "LDrawDocument+Notifications.h"
#import "LDrawDocument+Outline.h"
#import "LDrawDocument+Pasteboard.h"
#import "LDrawDocument+PieceMenu.h"
#import "LDrawDocument+Selection.h"
#import "LDrawDocument+StepPartList.h"
#import "LDrawDocument+ToolsMenu.h"
#import "LDrawDocument+UndoableEdits.h"
#import "LDrawDocument+ViewMenu.h"
#import "LDrawDocument+ViewportEvents.h"
#import "LDrawDocument+Viewports.h"
#import "LDrawDocument+Window.h"
#import "LDrawDocumentInternal.h"
#import "LDrawDocumentWindow.h"
#import "LDrawFileOutlineView.h"
#import "LDrawHostChrome.h"
#import "LDrawViewerContainer.h"
#import "MinifigureDialogController.h"
#import "MovePanel.h"
#import "PartBrowserDataSource.h"
#import "PartBrowserPanelController.h"
#import "PartComparisonController.h"
#import "PartReplacementMenu.h"
#import "PartsLimitController.h"
#import "PartsLimitManager.h"
#import "PieceCountPanel.h"
#import "PreferencesDialogController.h"
#import "RotationPanelController.h"
#import "SearchPanelController.h"
#import "StepPartListController.h"
#import "StringUtilities.h"
#import "NSUserDefaults+Color.h"
#import "ViewportArranger.h"
#import "NSWindow+Resizing.h"


// LDrawView already has the camera calls the page fitter needs.
@implementation LDrawView (StepPartListPageView)
@end


@implementation LDrawDocument

//========== init ==============================================================
//
// Purpose:		Sets up a new untitled document.
//
//==============================================================================
- (instancetype) init
{
//	NSString *databasePath = [LDrawRelatedParts databasePathInBundle:[NSBundle mainBundle]];
//	[[LDrawRelatedParts sharedRelatedPartsWithFilePath:databasePath] dump];
	self = [super init];
	if (self)
	{
		self->pageAnchor = [[LDrawStepPartListPageAnchor alloc] init];
		self->pageFitter = [[LDrawStepPartListPageFitter alloc] initWithPageAnchor:self->pageAnchor];
		self->calloutPath = [[LDrawStepCalloutPath alloc] init];
		[self setDocumentContents:[LDrawFile file]];
		[self setGridSpacingMode:LDrawGridModeMedium];
	}
	markedSelection = NULL;
	return self;

}//end init


#pragma mark -
#pragma mark DOCUMENT
#pragma mark -

//========== windowNibName =====================================================
//
// Purpose:		Returns the name of the Nib file used to display this document.
//
//==============================================================================
- (NSString *) windowNibName
{
	// If you need to use a subclass of NSWindowController or if your document
	// supports multiple NSWindowControllers, you should remove this method and
	// override -makeWindowControllers instead.
	return @"LDrawDocument";

}//end windowNibName


//========== windowControllerDidLoadNib: =======================================
//
// Purpose:		awakeFromNib for document-based programs.
//
//==============================================================================
- (void) windowControllerDidLoadNib:(NSWindowController *) aController
{
	NSNotificationCenter	*notificationCenter 	= [NSNotificationCenter defaultCenter];
	NSUserDefaults			*userDefaults			= [NSUserDefaults standardUserDefaults];
	NSWindow				*window 				= [aController window];
	NSToolbar				*toolbar				= nil;
	NSString				*savedSizeString		= nil;
	NSUInteger				counter 				= 0;
	NSNumberFormatter		*coordinateFormatter	= [[NSNumberFormatter alloc] init];

	[super windowControllerDidLoadNib:aController];

	// Create the toolbar.
	toolbar = [[NSToolbar alloc] initWithIdentifier:[LDrawHostChrome documentToolbarIdentifier]];
	[toolbar setAutosavesConfiguration:YES];
	[toolbar setAllowsUserCustomization:YES];
	[toolbar setDelegate:self->toolbarController];
	[window setToolbar:toolbar];


	// Set our size to whatever it was last time. (We don't do the whole frame
	// because we want the origin to be nicely staggered as documents open; that
	// normally happens automatically.)
	savedSizeString = [userDefaults objectForKey:DOCUMENT_WINDOW_SIZE];
	if(savedSizeString != nil)
	{
		NSSize	size	= NSSizeFromString(savedSizeString);
		[window resizeToSize:size animate:NO];
	}


	// File Contents Outline setup
	NSMenu		*conversionMenu	= [[NSMenu alloc] initWithTitle:@""];
	NSMenuItem	*toCallout		= [conversionMenu addItemWithTitle:NSLocalizedString(@"SelectionToCallout", nil)
															action:@selector(convertSelectionToCallout:)
													 keyEquivalent:@""];
	NSMenuItem	*toParts		= [conversionMenu addItemWithTitle:NSLocalizedString(@"StepCalloutToParts", nil)
															action:@selector(convertCalloutToParts:)
													 keyEquivalent:@""];
	[toCallout setTarget:self];
	[toCallout setToolTip:NSLocalizedString(@"CalloutConversionScope", nil)];
	[toParts setTarget:self];
	[toParts setToolTip:NSLocalizedString(@"CalloutFlattenScope", nil)];
	[conversionMenu addItem:[NSMenuItem separatorItem]];
	[conversionMenu addItem:[[self partReplacementMenu] replaceWithItem]];
	[fileContentsOutline setMenu:conversionMenu];
	[fileContentsOutline setDoubleAction:@selector(showInspector:)];
	[fileContentsOutline setVerticalMotionCanBeginDrag:YES];
	[fileContentsOutline registerForDraggedTypes:[LDrawClipboard outlineRegisteredDragTypes]];


	// We have to do the splitview saving manually. C'mon Apple, get with it!
	// Note: They did in Leopard. These calls will use the system function
	//		 there.
	[fileContentsSplitView	setAutosaveName:[LDrawHostChrome fileContentsSplitAutosaveName]];
	[viewportArranger		setAutosaveName:[LDrawHostChrome documentViewportArrangerAutosaveName]];
	[self updateViewportAutosaveNamesAndRestore:YES];

	// Mouse hover coordinates
	[coordinateFormatter setFormatterBehavior:NSNumberFormatterBehavior10_4];
	[coordinateFormatter setNumberStyle:NSNumberFormatterDecimalStyle];
	[coordinateFormatter setMaximumFractionDigits:0];
	[coordinateFormatter setMinimumFractionDigits:0];

	[self->coordinateFieldX setFormatter:coordinateFormatter];
	[self->coordinateFieldY setFormatter:coordinateFormatter];
	[self->coordinateFieldZ setFormatter:coordinateFormatter];


	// The Parts menu goes in before the scope bar is first laid out.
	self->partsLimitController = [[PartsLimitController alloc] initWithDocument:self];
	[self->partsLimitController installAfterView:self->submodelPopUpMenu beforeView:self->scopeStepControlsContainer];

	// The window's Part Browser follows this model's limit and counts its parts.
	[self->partsBrowser setDocument:self];

	// From macOS 26 the small switch draws wider than its frame and runs into
	// its label. The mini one is the size the small one was before.
	if(@available(macOS 26.0, *))
		[self->lpubPageSwitch setControlSize:NSControlSizeMini];

	// update scope step display controls
	[self setStepDisplay:NO];

	//Display our model.
	[self loadDataIntoDocumentUI];

	// Set opening zoom percentages
	[[self foremostWindow] layoutIfNeeded]; // zoomToFit needs view sizes
	LDrawView	*mainViewport = [self main3DViewport];
	{
		NSArray<LDrawView*>	*allViewports		= [self all3DViewports];
		LDrawView 			*currentViewport	= nil;

		for(counter = 0; counter < [allViewports count]; counter++)
		{
			currentViewport = allViewports[counter];

			// For brand new viewports which are not yet displaying a model, set
			// the default zoom factor.
			BOOL isMain = (currentViewport == mainViewport);
			[currentViewport setZoomPercentage:[LDrawViewportPolicy openingZoomPercentageForMainViewport:isMain]];

			// Scrolling to center doesn't seem to work at restoration time, so
			// do it again here.
			[currentViewport scrollCenterToModelPoint:ZeroPoint3];

			// For views which are displaying a model, we'll fit the model onscreen
			// (This has no effect for empty models)
			CGFloat unfitZoom	= [currentViewport zoomPercentage];
			CGFloat fitZoom 	= 0.0;

			[currentViewport zoomToFit:nil];
			fitZoom = [currentViewport zoomPercentage];

			// Zoom out a little from the fit, so there is room around the model.
			// Steps mode is off here, so this fits the model, not a page.
			CGFloat adjustedZoom = [LDrawViewportPolicy fittedZoomPercentageAfterFit:fitZoom previousZoom:unfitZoom];
			if(adjustedZoom != unfitZoom)
			{
				[currentViewport setZoomPercentage:adjustedZoom];
			}
		}
	}
	[[self foremostWindow] makeFirstResponder:mainViewport]; //so we can move it immediately.

	//Notifications we want.
	[notificationCenter addObserver:self
						   selector:@selector(syntaxColorChanged:)
							   name:LDrawSyntaxColorsDidChangeNotification
							 object:nil ];

	[notificationCenter addObserver:self
						   selector:@selector(groupSuppressionChanged:)
							   name:LDrawGroupSuppressionDidChangeNotification
							 object:nil ];

	[notificationCenter addObserver:self
						   selector:@selector(stepGhostingChanged:)
							   name:LDrawStepGhostingDidChangeNotification
							 object:nil ];

	[notificationCenter addObserver:self
						   selector:@selector(ghostAlphaChanged:)
							   name:LDrawGhostAlphaDidChangeNotification
							 object:nil ];

	[notificationCenter addObserver:self
						   selector:@selector(stepPartListPreferenceChanged:)
							   name:LDrawStepPartListDidChangeNotification
							 object:nil ];

	// The page preference as it is now, so only a later switch fits the page.
	self->usedLPubScale = [LDrawStepPartList usesLPubScale];

	[notificationCenter addObserver:self
						   selector:@selector(docChanged:)
							   name:LDrawDirectiveDidChangeNotification
							 object:[self documentContents] ];

	[notificationCenter addObserver:self
						   selector:@selector(partChanged:)
							   name:LDrawDirectiveDidChangeNotification
							 object:nil ];

	[notificationCenter addObserver:self
						   selector:@selector(stepChanged:)
							   name:LDrawStepDidChangeNotification
							 object:nil ];

	[notificationCenter addObserver:self
						   selector:@selector(activeModelChanged:)
							   name:LDrawFileActiveModelDidChangeNotification
							 object:[self documentContents] ];

	[notificationCenter addObserver:self
						   selector:@selector(libraryReloaded:)
							   name:LDrawPartLibraryReloaded
							 object:nil];

}//end windowControllerDidLoadNib:


//========== updateChangeCount: ================================================
//
// Purpose:		Every edit, undo and redo reaches the document here, so the
//				parts limit checks the model again. A redraw for a selection or
//				a step does not.
//
//==============================================================================
- (void) updateChangeCount:(NSDocumentChangeType)change
{
	NSDocumentChangeType kind = change & ~NSChangeDiscardable;

	[super updateChangeCount:change];

	// A save changes nothing in the model.
	if(kind != NSChangeCleared && kind != NSChangeAutosaved)
		[self->partsLimitController setNeedsCheck];

}//end updateChangeCount:


#pragma mark -
#pragma mark Reading

//========== readFromURL:ofType:error: =========================================
//
// Purpose:		Reads the file off of disk. We are overriding this NSDocument
//				method to grab the path; the actual data-collection is done
//				elsewhere.
//
//==============================================================================
- (BOOL) readFromURL:(NSURL *)absoluteURL
			  ofType:(NSString *)typeName
			   error:(NSError **)outError
{
	AMSProgressPanel    *progressPanel  = [AMSProgressPanel progressPanel];
	NSString            *openMessage    = nil;
	BOOL                success         = NO;

	openMessage = [NSString stringWithFormat:	NSLocalizedString([LDrawEditorStrings openingFileFormatKey], nil),
		[self displayName] ];

	//This might take a while. Show that we're doing something!
	[progressPanel setMessage:openMessage];
	[progressPanel setIndeterminate:YES];
	[progressPanel showProgressPanel];

	//do the actual loading.
	success = [super readFromURL:absoluteURL ofType:typeName error:outError];

	[progressPanel close];

	if(success)
	{
		// Track the path. I'm not sure what a non-file URL means, and I'm basically
		// hoping we never encounter one.
		if([absoluteURL isFileURL])
		{
			[[self documentContents] setPath:[absoluteURL path]];
			[[LDrawModelManager sharedModelManager] documentSignIn:[absoluteURL path] withFile:documentContents];
		}
		else
			[[self documentContents] setPath:nil];

		//Postflight: find missing and moved parts.
		[self doMovedPiecesCheck:self];
		[self doMissingModelnameExtensionCheck:self];

		[self doMissingPiecesCheck:self];

		// Now that all the parts are at their final name, we can optimize.
//		[[LDrawApplication sharedOpenGLContext] makeCurrentContext];
	}

	return success;

}//end readFromFile:ofType:


//========== showWindows =======================================================
//
// Purpose:		Overrides NSDocument method to fix a bug whereby the window is
//				not main once opened. This bug is some sort of odd interplay
//				with the progress panel; if you don't show the progress panel,
//				the bug goes away.
//
//==============================================================================
- (void) showWindows
{
	[super showWindows];
	[[self windowForSheet] makeKeyAndOrderFront:self]; // manually force what is normally automatic behavior.
}


//========== revertToContentsOfURL:ofType:error: ===============================
//
// Purpose:		Called by NSDocument when it reverts the document to its most
//				recently saved state.
//
//==============================================================================
- (BOOL) revertToContentsOfURL:(NSURL *)absoluteURL
						ofType:(NSString *)typeName
						 error:(NSError **)outError
{
	BOOL success = NO;

	//Causes loadDataRepresentation:ofType: to be invoked.
	success = [super revertToContentsOfURL:absoluteURL ofType:typeName error:outError];
	if(success)
	{
		//Display the new document contents.
		//		(Alas. This doesn't happen automatically.)
		[self loadDataIntoDocumentUI];
	}

	return success;

}//end revertToSavedFromFile:ofType:


//========== readFromData:ofType:error: ========================================
//
// Purpose:		Read a logical document structure from data. This is the "open"
//				method.
//
//==============================================================================
- (BOOL) readFromData:(NSData *)data
			   ofType:(NSString *)typeName
				error:(NSError **)outError
{
	NSString    	   *fileContents    = [LDrawUtilities stringFromFileData:data];
	__block	LDrawFile  *newFile         = nil;
	__block	BOOL        success         = NO;
	__block NSError    *blockError      = nil;

	//Parse the model.
	// - optimizing models can result in GPU calls, so to be ultra-safe we
	//   set a context and lock on it. We can't use any of the documents GPU
	//   views because the Nib may not have been loaded yet.
	[self lockContextAndExecute:^
	{
		[LDrawApplication makeCurrentSharedContext];

		@try
		{
			CFAbsoluteTime  startTime   = CFAbsoluteTimeGetCurrent();
			CFTimeInterval  parseTime   = 0;

			newFile     = [LDrawFile parseFromFileContents:fileContents];
			parseTime   = CFAbsoluteTimeGetCurrent() - startTime;

#if DEBUG
			NSLog(@"parse time = %f", parseTime);
#endif

			if(newFile != nil)
			{
				[self setDocumentContents:newFile];
				success = YES;
			}
		}
		@catch(NSException * e)
		{
			blockError = [NSError errorWithDomain:NSCocoaErrorDomain
											 code:NSFileReadCorruptFileError
										 userInfo:nil];
		}
	}];

	if (outError != NULL) {
		*outError = blockError;
	}

	return success;

}//end loadDataRepresentation:ofType:


//**** NSFilePresenter ****
//========== presentedItemDidChange ============================================
//
// Purpose:		Tells that the presented item’s contents or attributes changed.
//				Use this to inform user that someone ouside Bricksmith changed
//				the opened file.
//
//==============================================================================
- (void)presentedItemDidChange
{
	static BOOL alertIsPresenting = NO;

	if (alertIsPresenting) {
		return;
	}

	// last known by this app modification date
	NSDate *innerDate = self.fileModificationDate;

	// file's real modification date
	NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:self.fileURL.path error:nil];
	NSDate *outerDate = attributes.fileModificationDate;

	if ([outerDate compare:innerDate] == NSOrderedDescending) {
		BOOL fileNewer = YES;

		if ([LDrawEditorStrings shouldPromptUnsavedExternalChangeWhenDocumentEdited:self.isDocumentEdited
																 fileNewerThanKnown:fileNewer]) {
			alertIsPresenting = YES;
			dispatch_async(dispatch_get_main_queue(), ^{
				NSAlert *alert = [NSAlert new];
				NSString *messageFormat = NSLocalizedString([LDrawEditorStrings unsavedDocumentMessageFormatKey], nil);
				alert.messageText = [NSString stringWithFormat:messageFormat, [self displayName]];
				alert.informativeText = NSLocalizedString([LDrawEditorStrings unsavedDocumentInformativeKey], nil);
				[alert addButtonWithTitle:NSLocalizedString([LDrawEditorStrings unsavedDocumentRevertButtonKey], nil)];
				[alert addButtonWithTitle:NSLocalizedString([LDrawEditorStrings unsavedDocumentKeepButtonKey], nil)];

				NSInteger buttonReturned = [alert runModal];
				if (buttonReturned == NSAlertFirstButtonReturn)
				{
					[self revertToContentsOfURL:self.fileURL ofType:self.fileType error:nil];
				}
				alertIsPresenting = NO;
			});
		} else if ([LDrawEditorStrings shouldSilentRevertExternalChangeWhenDocumentEdited:self.isDocumentEdited
																	   fileNewerThanKnown:fileNewer]) {
			// reload without any prompt
			dispatch_async(dispatch_get_main_queue(), ^{
				[self revertToContentsOfURL:self.fileURL ofType:self.fileType error:nil];
			});
		}
	}
}//end presentedItemDidChange


#pragma mark -
#pragma mark Writing


//========== saveToURL:ofType:forSaveOperation:delegate:didSaveSelector:contextInfo:
//
// Purpose:		Saves the file out. We are overriding this NSDocument method to
//				grab the path; the actual data-collection is done elsewhere.
//
//==============================================================================
- (void)saveToURL:(NSURL *)absoluteURL
		   ofType:(NSString *)typeName
 forSaveOperation:(NSSaveOperationType)saveOperation
		 delegate:(id)delegate
  didSaveSelector:(SEL)didSaveSelector
	  contextInfo:(void *)contextInfo
{
	[super saveToURL:absoluteURL
			  ofType:typeName
	forSaveOperation:saveOperation
			delegate:delegate
	 didSaveSelector:didSaveSelector
		 contextInfo:contextInfo];

	//track the path.
	if([absoluteURL isFileURL])
	{
		[[self documentContents] setPath:[absoluteURL path]];
		[[LDrawModelManager sharedModelManager] documentSignIn:[absoluteURL path] withFile:documentContents];
	}
	else
		[[self documentContents] setPath:nil];
}//end saveToURL:ofType:forSaveOperation:delegate:didSaveSelector:contextInfo:


//========== writeSafelyToURL:ofType:forSaveOperation:error: ===================
//
// Purpose:		Writes the file, then keeps the model's parts limit with it,
//				since a safe save replaces the file.
//
//==============================================================================
- (BOOL) writeSafelyToURL:(NSURL *)url
				   ofType:(NSString *)typeName
		 forSaveOperation:(NSSaveOperationType)saveOperation
					error:(NSError **)outError
{
	if([super writeSafelyToURL:url ofType:typeName forSaveOperation:saveOperation error:outError] == NO)
		return NO;

	[self->partsLimitController keepLimitWithFileAtURL:url];
	return YES;

}//end writeSafelyToURL:ofType:forSaveOperation:error:


//========== dataOfType:error: =================================================
//
// Purpose:		Converts this document into a data object that can be written
//				to disk. This is where a document gets saved.
//
//==============================================================================
- (NSData *)dataOfType:(NSString *)typeName
				 error:(NSError **)outError
{
	NSString *modelOutput = [[self documentContents] write];

	return [modelOutput dataUsingEncoding:NSUTF8StringEncoding];

}//end dataOfType:error:


#pragma mark -
#pragma mark ACCESSORS
#pragma mark -

//========== documentContents ==================================================
//
// Purpose:		Returns the logical representation of the LDraw file this
//				document represents.
//
//==============================================================================
- (LDrawFile *) documentContents
{
	return documentContents;

}//end documentContents


//========== partsLimitController ==============================================
//==============================================================================
- (PartsLimitController *) partsLimitController
{
	return self->partsLimitController;

}//end partsLimitController


//========== partReplacementMenu ===============================================
//==============================================================================
- (PartReplacementMenu *) partReplacementMenu
{
	if(self->partReplacementMenu == nil)
		self->partReplacementMenu = [[PartReplacementMenu alloc] initWithDocument:self];
	return self->partReplacementMenu;

}//end partReplacementMenu


//========== foremostWindow ====================================================
//
// Purpose:		Returns the main editing window.
//
//==============================================================================
- (NSWindow *) foremostWindow
{
	return [[self windowControllers][0] window];

}//end foremostWindow


//========== gridSpacingMode ===================================================
//
// Purpose:		Returns the current granularity of the positioning grid being
//				used in this document.
//
//==============================================================================
- (LDrawGridSpacingMode) gridSpacingMode
{
	return gridMode;

}//end gridSpacingMode


//========== gridOrientationMode ===============================================
//
// Purpose:		Returns the current grid orientation of the positioning grid
//				being used in this document.
//
//==============================================================================
- (LDrawGridOrientationMode) gridOrientationMode
{
	return gridOrientation;

}//end gridOrientationMode


//========== viewingAngle ======================================================
//
// Purpose:		Returns the modelview rotation for the focused LDrawView.
//
//==============================================================================
- (Tuple3) viewingAngle
{
	Tuple3	angle	= [self->mostRecentLDrawView viewingAngle];

	return angle;

}//end viewingAngle


#pragma mark -


//========== setActiveModel: ===================================================
//
// Purpose:		Changes the current active (displayed) submodel, preserving as
//				much of the viewing state as is appropriate.
//
// Notes:		You should call this rather than setting the active model
//				directly on the LDrawFile.
//
//==============================================================================
- (void) setActiveModel:(LDrawMPDModel *)newActiveModel
{
	LDrawMPDModel	*oldActiveModel		= [[self documentContents] activeModel];
	BOOL			stepDisplayMode		= [oldActiveModel stepDisplay];

	if(newActiveModel != oldActiveModel)
	{
		[self finishArrangingAssembly];

		// The new model's page goes where the old one's was.
		[self holdLPubPageDuringModelChange:^{
			// Allow the old model to draw in its entirety if it is referenced by the
			// new model.
			[oldActiveModel setStepDisplay:NO];

			// Set the new model and make sure its step display state matches the
			// previous step display state.
			[[self documentContents] setActiveModel:newActiveModel];
			[self setStepDisplay:stepDisplayMode];;
		}];

		//A notification will be generated that updates the models menu.
	}
}//end setActiveModel:


//========== setCurrentStep: ===================================================
//
// Purpose:		Sets the current maximum step displayed in step display mode and
//				updates the UI.
//
// Notes:		This does not activate step display if it isn't on.
//				This also does not do anything if the step is not changing.
//				While arranging, what was arranged is written, and the new
//				step is arranged next.
//
// Parameters:	requestedStep	- the 0-relative step number. Does not do
//								  bounds-checking.
//
//==============================================================================
- (void) setCurrentStep:(NSInteger)requestedStepIndex
{
	LDrawMPDModel	*activeModel		= [[self documentContents] activeModel];
	NSInteger		currentStepIndex	= [activeModel maximumStepIndexForStepDisplay];
	LDrawStep		*requestedStep		= [activeModel steps][requestedStepIndex];

	if(currentStepIndex != requestedStepIndex)
	{
		// What was arranged belongs to the step being left. Arranging goes on
		// with the new step.
		BOOL wasArranging = [self->stepPartListController isArranging];

		[self finishArrangingAssembly];

		// Read on the old step, so leaving a step with a page holds too.
		double pageScale = [self drawnLPubPageScale];

		[activeModel setMaximumStepIndexForStepDisplay:requestedStepIndex];

		// One hold: the row selection redraws, and the turn and the new step's
		// size both move the camera.
		[self holdLPubPageDuringChange:^{
			// Update UI

			[self selectStep:requestedStepIndex];

			[self->stepField setIntegerValue:(requestedStepIndex + 1)]; // make 1-relative

			if([activeModel stepDisplay])
			{
				// On the page every step is laid out at its own angle. A
				// camera left turned would be taken for that angle.
				if(		[requestedStep stepRotationType] != LDrawStepRotationNone
				   ||	[LDrawStepPartListPolicy drawsPageInModel:activeModel] )
				{
					[self updateViewingAngleToMatchStep];
				}

				[[self documentContents] noteNeedsDisplay];
			}
		} pageScale:pageScale];

		// After the hold, so the new step's list is laid out for the final
		// camera.
		[self updateStepPartList];

		if(wasArranging)
			[self startArrangingAssembly];
	}

}//end setCurrentStep:


//========== setDocumentContents: ==============================================
//
// Purpose:		Sets the logical representation of the LDraw file this
//				document represents to newContents. This method should be called
//				when the document is first created.
//
// Notes:		This method intentionally avoids making the user interface aware
//				of the new contents. This is because this method is generally
//				called prior to loading the Nib file. (It also gets called when
//				reverting.) There is a separate method, -loadDataIntoDocumentUI,
//				to sync the UI.
//
//==============================================================================
- (void) setDocumentContents:(LDrawFile *)newContents
{
	// This is going to be an editable container now, so we need to know when it
	// changes.
	[newContents setPostsNotifications:YES];

	documentContents = newContents;

	[LDrawApplication makeCurrentSharedContext];

}//end setDocumentContents:


//========== setGridSpacingMode: ===============================================
//
// Purpose:		Sets the current granularity of the positioning grid being used
//				in this document.
//
//==============================================================================
- (void) setGridSpacingMode:(LDrawGridSpacingMode)newMode
{
	NSArray<LDrawView*>*	graphicViews	= [self all3DViewports];
	NSUInteger				counter 		= 0;

	self->gridMode = newMode;

	// Update bits of UI
	[self->toolbarController setGridSpacingMode:newMode];

	for(counter = 0; counter < [graphicViews count]; counter++)
	{
		[graphicViews[counter] setGridSpacingMode:newMode];
	}

}//end setGridSpacingMode:


//========== setGridOrientationMode: ===========================================
//
// Purpose:		Sets the current grid orientation of the positioning grid being
//				used in this document.
//
//==============================================================================
- (void) setGridOrientationMode:(LDrawGridOrientationMode)newMode
{
	self->gridOrientation = newMode;
	[self->toolbarController setGridOrientationMode:newMode];

}//end setGridOrientationMode:


//========== setLastSelectedPart: ==============================================
//
// Purpose:		The document keeps track of the part most recently selected in
//				the file contents outline. This method is called each time a new
//				part is selected. The transformation matrix of the previously
//				selected part is then used when new parts are added.
//
//==============================================================================
- (void) setLastSelectedPart:(LDrawPart *)newPart
{
	lastSelectedPart = newPart;

}//end setLastSelectedPart:


//========== setMostRecentLDrawView: ===========================================
//
// Purpose:		Sets the 3D view with which we interacted the most recently.
//
// Note:		This accessor method is mainly here to provide KVO compliance so
//				Cocoa will automatically generate the necessary change messages
//				for binding which observe the most recent view.
//
//==============================================================================
- (void) setMostRecentLDrawView:(LDrawView *)viewIn
{
	self->mostRecentLDrawView = viewIn;

}//end setMostRecentLDrawView:


//========== setStepDisplay: ===================================================
//
// Purpose:		Turns step display (like Lego instructions) on or off for the
//				active model.
//
//==============================================================================
- (void) setStepDisplay:(BOOL)showStepsFlag
{
	LDrawMPDModel	*activeModel	= [[self documentContents] activeModel];
	BOOL			 startsSteps	= (showStepsFlag && [activeModel stepDisplay] == NO);

	if(showStepsFlag != [activeModel stepDisplay])
	{
		[self finishArrangingAssembly];

		// Each Steps session measures the model again.
		[self->pageAnchor invalidate];

		if(showStepsFlag)
		{
			[activeModel setStepDisplay:YES];
			[self setCurrentStep:0];

			// Measured now, at step 0, whatever the preferences, so no later
			// REMOVE GROUP is in scope.
			[self->pageAnchor anchorForModel:activeModel];

			// Force viewing angle update when turning on step display.
			// -setCurrentStep only does this if the step has actually changed.
			[self holdLPubPageDuringChange:^{
				[self updateViewingAngleToMatchStep];
			}];
		}
		else // turn it off now
		{
			[activeModel setStepDisplay:NO];
		}

		[[self documentContents] noteNeedsDisplay];
	}

	// The list belongs to Steps mode, so it comes and goes with it.
	[self updateStepPartList];

	// Steps starts with the whole page in view, as the Page View switch does.
	// A change of model keeps the page where it was.
	if(		startsSteps
	   &&	self->isHoldingPageForModel == NO
	   &&	[self drawsLPubPageInViewport:[self main3DViewport]] )
		[self fitLPubPageInViewport:[self main3DViewport] keepingMagnification:NO];

	// Set scope button state no matter what. The scope buttons are really
	// toggle buttons which call this method; if you click "Steps" and step
	// display is already on, you want the button to *stay* selected. This makes
	// sure that happens.
	[self->viewAllButton   setState:(showStepsFlag == NO)];
	[self->viewStepsButton setState:(showStepsFlag ? NSControlStateValueOn : NSControlStateValueOff)];

	// The step controls and the Page View switch are shown by
	// -updateStepPartList.
	[self->lpubPageSwitch setState:[LDrawStepPartList usesLPubScale]];
	[self->stepField setIntegerValue:[activeModel maximumStepIndexForStepDisplay] + 1];

}//end setStepDisplay:


#pragma mark -
#pragma mark ACTIONS
#pragma mark -
//traditional -(void)action:(id)sender type action methods.
// Generally called directly by User Interface controls.


//========== changeLDrawColor: =================================================
//
// Purpose:		Responds to color-change messages sent down the responder chain
//				by the LDrawColorPanelController. Upon the receipt of this
//				message, the window should change the color of all the selected
//				objects to the new color specified in the panel.
//
//==============================================================================
- (void) changeLDrawColor:(id)sender
{
	NSArray    *selectedObjects = [self selectedObjects];
	LDrawColor *newColor        = [sender LDrawColor];

	for(id currentObject in [LDrawSelection colorableDirectivesInSelection:selectedObjects])
	{
		[self setObject:currentObject toColor:newColor];
	}
	if([selectedObjects count] > 0)
		[[self documentContents] noteNeedsDisplay];

}//end changeLDrawColor:




//========== insertLDrawPart: ==================================================
//
// Purpose:		We are being prompted to insert a new part into the model.
//
// Parameters:	sender = PartBrowserDataSource generating the insert request.
//
//==============================================================================
- (void) insertLDrawPart:(id)sender
{
	NSString	*partName	= [sender selectedPartName];
	LDrawColor	*color		= [sender insertionColor];	// an inventory row has its own color

	//We got a part; let's add it!
	if(partName != nil)
		[self addPartNamed:partName color:color];

	// part-insertion may have been generated by a Part Browser panel which was
	// in the foreground. Now that the part is inserted, we want the editor
	// window in the foreground.
	[[self foremostWindow] makeKeyAndOrderFront:sender];

}//end insertLDrawPart:


//========== nudge: ============================================================
//
// Purpose:		Called by LDrawView when it wants to nudge the selection.
//
//==============================================================================
- (void) nudge:(id)sender
{
	LDrawView *glView     = sender;
	BOOL partRelative = (self->gridOrientation == LDrawGridOrientationPart);
	Matrix4 xform = [LDrawSelection nudgeOrientationMatrixForSelection:[self selectedObjects]
														  partRelative:partRelative];
	Vector3     nudgeVector = [glView nudgeVectorForMatrix:xform];

	[self nudgeSelectionBy:nudgeVector];

}//end nudge:


//========== panelMoveParts: ===================================================
//
// Purpose:		The move panel wants to move parts.
//
// Parameters:	sender = MovePanel generating the move request.
//
//==============================================================================
- (void) panelMoveParts:(id)sender
{
	Vector3			movement		= [sender movementVector];

	[self moveSelectionBy:movement];

}//end panelMoveParts


//========== panelRotateParts: =================================================
//
// Purpose:		The rotation panel wants to rotate! It's up to us to interrogate
//				the rotation panel to figure out how exactly this rotation is
//				supposed to be done.
//
// Parameters:	sender = RotationPanel generating the rotation request.
//
//==============================================================================
- (void) panelRotateParts:(id)sender
{
	Tuple3				angles			= [sender angles];
	LDrawRotationMode	rotationMode	= [sender rotationMode];
	Point3				centerPoint		= [sender fixedPoint];

	//the center may not be valid, but that will get taken care of by the
	// rotation mode.

	[self rotateSelection:angles
					 mode:rotationMode
			  fixedCenter:&centerPoint];

}//end panelRotateParts


#pragma mark -

//========== doMissingModelnameExtensionCheck: =================================
//
// Purpose:		Ensures that the names of all submodels in the current model end
//				in a recognized LDraw extension (.ldr, .dat), renaming models
//				and updating references as needed.
//
// Notes:		Previous versions of Bricksmith did not force submodel names to
//				end in a file extension, and this was a seemingly sensible,
//				Maclike thing to do. Alas, MLCad will NOT RECOGNIZE submodels
//				whose names do not have an extension. (Why...?!) Furthermore,
//				according to the LDraw File Specification, a type 1 MUST point
//				ot a "valid LDraw filename," which MUST include the extension.
//				http://www.ldraw.org/Article218.html#lt1 Sigh...
//
//				This action is not undoable. Why would you want to?
//
//==============================================================================
- (void) doMissingModelnameExtensionCheck:(id)sender
{
	NSArray *submodels = [[self documentContents] submodels];

	for(LDrawCompliantNameChange *change in [LDrawStructure compliantNameChangesForSubmodels:submodels])
	{
		if(change.renameInPlace)
		{
			[change.model setModelName:change.compliantName];
		}
		else
		{
			[[self documentContents] renameModel:change.model toName:change.compliantName];
			[self updateChangeCount:NSChangeDone];
		}
	}

}//end doMissingModelnameExtensionCheck:


//========== doMissingPiecesCheck: =============================================
//
// Purpose:		Searches the current model for any missing parts, and displays a
//				warning if there are some.
//
//==============================================================================
- (void) doMissingPiecesCheck:(id)sender
{
	CFAbsoluteTime  startTime       = CFAbsoluteTimeGetCurrent();
	CFTimeInterval  partReportTime    = 0;

	// Until we load neighbor files as part of the async-GCD-friendly file load, neighboring files show
	// up here - the part report is the first thing that triggers the lazy load.  So until we fix this,
	// "resolve" time contains the time to figure out what each part points to, and the dominant cost
	// is loading neighbor files when they are in use.

	LDrawPartReport		*partReport		= [LDrawPartReport partReportForContainer:[self documentContents]];
	NSArray				*missingParts	= [partReport missingParts];

	partReportTime = CFAbsoluteTimeGetCurrent() - startTime;
#if DEBUG
	NSLog(@"resolve time = %f", partReportTime);
#endif

	NSString		*missingNames		= nil;
	NSMutableString	*informativeString	= nil;

	if([missingParts count] > 0)
	{
		//Build a string listing all the missing parts.
		missingNames = [LDrawSearch newlineSeparatedDisplayNamesFromDirectives:missingParts];

		NSString *informative = NSLocalizedString([LDrawEditorStrings missingPiecesInformativeKey], nil);
		informativeString = [NSMutableString stringWithString:informative];
		[informativeString appendString:@"\n\n"];
		[informativeString appendString:missingNames];

		//Alert! Alert!
		NSAlert *alert = [[NSAlert alloc] init];

		[alert     setMessageText:NSLocalizedString([LDrawEditorStrings missingPiecesMessageKey], nil)];
		[alert setInformativeText:informativeString];
		[alert addButtonWithTitle:NSLocalizedString([LDrawEditorStrings okButtonNameKey], nil)];

		[alert runModal];

		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			for (LDrawDirective *part in missingParts) {
				[self selectDirective:part byExtendingSelection:YES];
			}
		});
	}

}//end doMissingPiecesCheck:


//========== doMovedPiecesCheck: ===============================================
//
// Purpose:		Searches the current model for any ~Moved parts, and displays a
//				warning if there are some.
//
//==============================================================================
- (void) doMovedPiecesCheck:(id)sender
{
	LDrawPartReport	*partReport 	= [LDrawPartReport partReportForContainer:[self documentContents]];
	NSArray     	*movedParts     = [partReport movedParts];
	NSInteger   	buttonReturned  = 0;

	if([movedParts count] > 0)
	{
		//Alert! Alert! What should we do?
		NSAlert *alert = [[NSAlert alloc] init];

		[alert     setMessageText:NSLocalizedString([LDrawEditorStrings movedPiecesMessageKey], nil)];
		[alert setInformativeText:NSLocalizedString([LDrawEditorStrings movedPiecesInformativeKey], nil)];
		[alert addButtonWithTitle:NSLocalizedString([LDrawEditorStrings okButtonNameKey], nil)];
		[alert addButtonWithTitle:NSLocalizedString([LDrawEditorStrings cancelButtonNameKey], nil)];

		buttonReturned = [alert runModal];

		//They want us to update the ~Moved parts.
		if(buttonReturned == NSAlertFirstButtonReturn)
		{
			[LDrawUtilities updateNamesForMovedParts:movedParts];

			//mark document as modified.
			[self updateChangeCount:NSChangeDone];
		}
	}

}//end doMovedPiecesCheck:


#pragma mark -
#pragma mark Scope Bar

//========== viewAll: ==========================================================
//
// Purpose:		Turn off Step Display.
//
//==============================================================================
- (IBAction) viewAll:(id)sender
{
	// Call the simple method. This also takes care of button state for us.
	[self setStepDisplay:NO];

}//end viewAll:


//========== viewSteps: ========================================================
//
// Purpose:		Turn on Step Display.
//
//==============================================================================
- (IBAction) viewSteps:(id)sender
{
	// Call the simple method. This also takes care of button state for us.
	[self setStepDisplay:YES];

}//end viewSteps:


//========== lpubPageSwitchClicked: ============================================
//
// Purpose:		The Page View switch sets the Draw on LPub3D's page preference.
//
//==============================================================================
- (IBAction) lpubPageSwitchClicked:(id)sender
{
	BOOL on = ([sender state] == NSControlStateValueOn);

	[PreferencesDialogController storeStepPartListFlag:on forKey:STEP_PART_LIST_LPUB_SCALE_KEY];

}//end lpubPageSwitchClicked:


//========== stepFieldChanged: =================================================
//
// Purpose:		This allows you to type in a specific step and go to it.
//
//==============================================================================
- (IBAction) stepFieldChanged:(id)sender
{
	LDrawMPDModel   *activeModel    = [[self documentContents] activeModel];
	NSInteger       numberSteps     = [[activeModel steps] count];
	NSInteger       requestedStep   = [sender integerValue]; // 1-relative
	NSInteger       actualStep      = 0; // 1-relative

	// The user's number may have been out of range.
	actualStep = CLAMP(requestedStep, 1, numberSteps);

	[self setCurrentStep:(actualStep - 1)]; // convert to 0-relative

	// If we had to clamp, that is a user error. Tell him.
	if(actualStep != requestedStep)
		NSBeep();

}//end stepFieldChanged:


//========== stepNavigatorClicked: =============================================
//
// Purpose:		The step navigator is a segmented control that presents a back
//				and forward button.
//
//==============================================================================
- (IBAction) stepNavigatorClicked:(id)sender
{
	// Back == 0; Forward == 1
	if([sender selectedSegment] == 0)
		[self backOneStep:sender];
	else
		[self advanceOneStep:sender];

}//end stepNavigatorClicked:


#pragma mark -
#pragma mark File Menu

//========== exportSteps: ======================================================
//
// Purpose:		Presents a save dialog allowing the user to export his model
//				as a series of files, one for each progressive step.
//
//==============================================================================
- (IBAction) exportSteps:(id)sender
{
	NSSavePanel *exportPanel	= [NSSavePanel savePanel];
	NSString	*activeName		= [[[self documentContents] activeModel] modelName];
	NSString	*nameFormat		= NSLocalizedString([LDrawStructure exportedStepsFolderFormatKey], nil);

	[exportPanel setDirectoryURL:nil];
	[exportPanel setNameFieldStringValue:[NSString stringWithFormat:nameFormat, activeName]];

	[exportPanel beginSheetModalForWindow:[self windowForSheet]
						completionHandler:
	 ^(NSInteger returnCode)
	 {
		 if(returnCode != NSModalResponseOK) return;

		 NSFileManager *fileManager = [[NSFileManager alloc] init];
		 NSURL         *saveURL     = [exportPanel URL];
		 NSString      *saveName    = ([saveURL isFileURL] ? [saveURL path] : nil);

		 // If we got this far, we need to replace any prexisting file.
		 if([fileManager fileExistsAtPath:saveName isDirectory:NULL])
		 {
			 [fileManager removeItemAtPath:saveName error:NULL];
		 }

		 [fileManager createDirectoryAtPath:saveName withIntermediateDirectories:YES attributes:nil error:NULL];

		 NSString *folderFormat = NSLocalizedString([LDrawStructure exportedStepsFolderFormatKey], nil);
		 NSString *fileFormat = NSLocalizedString([LDrawStructure exportedStepsFileFormatKey], nil);
		 NSArray *exports = [LDrawStructure stepExportFilesFromFile:[self documentContents]
												   folderNameFormat:folderFormat
													 fileNameFormat:fileFormat];
		 for(LDrawStepExportFile *item in exports)
		 {
			 NSString *folderName = [saveName stringByAppendingPathComponent:item.folderName];
			 [fileManager createDirectoryAtPath:folderName withIntermediateDirectories:YES attributes:nil error:NULL];

			 NSString *outputPath = [folderName stringByAppendingPathComponent:item.fileName];
			 NSData   *fileOutputData = [item.ldrString dataUsingEncoding:NSUTF8StringEncoding];
			 [fileManager createFileAtPath:outputPath
								  contents:fileOutputData
								attributes:nil];
		 }
	 }];

}//end exportSteps:


//========== revealInFinder: ===================================================
//
// Purpose:             Open a Finder window with the current file selected.
//
//==============================================================================
- (IBAction) revealInFinder:(id)sender
{
	// Cribbed directly from
	// http://stackoverflow.com/questions/7652928/launch-osx-finder-window-with-specific-files-selected
	NSArray *fileURLs = [NSArray arrayWithObjects:[self fileURL], nil];
	[[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:fileURLs];

}//end revealInFinder:

#pragma mark -
#pragma mark UTILITIES
#pragma mark -

//========== canDeleteDirective:displayErrors: =================================
//
// Purpose:		Tests whether the specified directive should be allowed to be
//				deleted. If errorFlag is YES, also displays an appropriate error
//				sheet explaining the reasons why directive cannot be deleted.
//
//==============================================================================
- (BOOL) canDeleteDirective:(LDrawDirective *)directive
			  displayErrors:(BOOL)errorFlag
{
	LDrawDeleteRefusal	refusal			= [LDrawStructure deleteRefusalForDirective:directive];
	BOOL				 canDelete		= (refusal == LDrawDeleteAllowed);
	NSString			*informativeKey	= [LDrawStructure deleteRefusalInformativeKey:refusal];
	NSAlert				*alert			= nil;
	NSString			*message		= nil;
	NSString			*informative	= nil;

	if(informativeKey != nil && errorFlag)
	{
		informative = NSLocalizedString(informativeKey, nil);

		message = NSLocalizedString([LDrawStructure deleteDirectiveErrorMessageKey], nil);
		message = [NSString stringWithFormat:message, [directive browsingDescription]];

		alert = [[NSAlert alloc] init];
		[alert setMessageText:message];
		[alert setInformativeText:informative];

		[alert addButtonWithTitle:NSLocalizedString([LDrawEditorStrings okButtonNameKey], nil)];

		[alert beginSheetModalForWindow:[self windowForSheet]
					  completionHandler:nil];
	}


	return canDelete;

}//end canDeleteDirective:displayErrors:


//========== loadDataIntoDocumentUI ============================================
//
// Purpose:		Informs the document's user interface widgets about the contents
//				of the document they are supposed to be representing.
//
//				There are two occasions when this method must be called:
//					1) immediately after the document UI has first been loaded
//						(in windowControllerDidLoadNib:)
//					2) when reverting the document.
//						(in revertToSavedFromFile:ofType:)
//
//==============================================================================
- (void) loadDataIntoDocumentUI
{
	NSArray<LDrawView*>*	graphicViews	= [self all3DViewports];
	NSUInteger				counter 		= 0;

	for(counter = 0; counter < [graphicViews count]; counter++)
	{
		[graphicViews[counter] setLDrawDirective:[self documentContents]];
	}
	[self->fileContentsOutline	reloadData];

	[self addModelsToMenus];

	[self buildRelatedPartsMenus];

	[self updateStepPartList];

	[self->partsLimitController setNeedsCheck];

}//end loadDataIntoDocumentUI


#pragma mark -
#pragma mark DESTRUCTOR
#pragma mark -

//========== dealloc ===========================================================
//
// Purpose:		We're crossing over Jordan; we're heading to that mansion just
//				over the hilltop (the gold one that's silver-lined).
//
// Note:		We DO NOT RELEASE TOP-LEVEL NIB OBJECTS HERE! NSWindowController
//				does that automagically.
//
//==============================================================================
- (void) dealloc
{
	if ([NSThread isMainThread])
	{
		[[LDrawModelManager sharedModelManager] documentSignOut:documentContents];
	}
	else
	{
		// This punt to the main thread tries to ensure that in the case when
		// our doc is dropped from a worker dispatch Q.  This happens on Sierra
		// and newer when we quit and save during the quit.

		// I think if we use documentContents we capture self - which takes a ref
		// from inside dealloc which blows up the obj-C runtime.
		LDrawFile * doc = documentContents;
		dispatch_async(dispatch_get_main_queue(),^{
			[[LDrawModelManager sharedModelManager] documentSignOut:doc];
		});
	}

	[[NSNotificationCenter defaultCenter] removeObserver:self];

}//end dealloc

@end

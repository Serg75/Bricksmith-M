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
#import "LDrawDocument+LPubPage.h"
#import "LDrawDocument+Menus.h"
#import "LDrawDocument+ModelsMenu.h"
#import "LDrawDocument+Outline.h"
#import "LDrawDocument+PieceMenu.h"
#import "LDrawDocument+StepPartList.h"
#import "LDrawDocument+ToolsMenu.h"
#import "LDrawDocument+UndoableEdits.h"
#import "LDrawDocument+ViewMenu.h"
#import "LDrawDocument+ViewportEvents.h"
#import "LDrawDocument+Viewports.h"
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


/// How many points an inch of the screen covers: the size an inch of LPub3D's
/// page is drawn at 100%, the size it prints.
static const CGFloat SCREEN_POINTS_PER_INCH = 72.0;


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
#pragma mark ACTIVITIES
#pragma mark -
//These are *high-level* calls to modify the structure of the model. They call
// down to appropriate low-level calls (in the "Undoable Activities" section).


//========== moveSelectionBy: ==================================================
//
// Purpose:		Moves all selected (and moveable) directives in the direction
//				indicated by movementVector.
//
//==============================================================================
- (void) moveSelectionBy:(Vector3) movementVector
{
	for(id currentObject in [LDrawSelection movableDirectivesInSelection:[self selectedObjects]])
	{
		[self moveDirective: (LDrawDrawableElement*)currentObject
				inDirection: movementVector];
	}

}//end moveSelectionBy:


//========== nudgeSelectionBy: =================================================
//
// Purpose:		Nudges all selected (and nudgeable) directives in the direction
//				indicated by nudgeVector, which should be normalized. The exact
//				amount nudged is dependent on the directives themselves, but we
//				give them our best estimate based on the grid granularity.
//
//==============================================================================
- (void) nudgeSelectionBy:(Vector3)nudgeVector
{
	Vector3 worldNudge = ZeroPoint3;
	if([LDrawSelection worldNudge:&worldNudge
				  fromScreenNudge:nudgeVector
					  gridSpacing:[LDrawGrid spacingForMode:self->gridMode
										   fromUserDefaults:[NSUserDefaults standardUserDefaults]]
						selection:[self selectedObjects]] == NO)
	{
		return;
	}

	[self moveSelectionBy:worldNudge];
}//end nudgeSelectionBy:


//========== rotateSelectionAround:extraFine:aroundOrigin: =====================
//
// Purpose:		Rotates all selected parts in a clockwise direction around the
//				specified axis. The rotationAxis should be either
//				+/- i, +/- j or +/- k.
//
//				If extraFine is YES, the rotation angle is reduced in 5 times.
//
//				If aroundOrigin is YES, the rotation center is the origin of
//				the model, otherwize - the center of the selected directives.
//
//				This method is used by the rotate toolbar methods. It chooses
//				the actual number of degrees based on the current grid mode.
//
//==============================================================================
- (void) rotateSelectionAround:(Vector3)rotationAxis
					 extraFine:(BOOL)extraFine
				  aroundOrigin:(BOOL)aroundOrigin
{
	NSArray			*selectedObjects	= [self selectedObjects];
	float			 degreesToRotate	= [LDrawGrid rotationDegreesForMode:[self gridSpacingMode]
																	   kind:LDrawGridRotationAxis
																  extraFine:extraFine];
	Tuple3			 rotation			= [LDrawSelection rotationForAxis:rotationAxis degrees:degreesToRotate];

	rotation = [LDrawSelection partRelativeRotation:rotation
									   forSelection:selectedObjects
									   partRelative:(self->gridOrientation == LDrawGridOrientationPart)];

	LDrawRotationMode rotationMode = [LDrawSelection rotationModeForSelectionCount:[selectedObjects count]
																	  aroundOrigin:aroundOrigin];
	Point3 origin = {0};
	Point3 *fixedCenter = (rotationMode == LDrawRotateAroundFixedPoint) ? &origin : NULL;

	[self rotateSelection:rotation mode:rotationMode fixedCenter:fixedCenter];

}//end rotateSelectionAround:extraFine:aroundOrigin:


//========== rotateSelection:mode:fixedCenter: =================================
//
// Purpose:		Rotates the selected parts according to the specified mode.
//
// Parameters:	rotation	= degrees x,y,z to rotate
//				mode		= how to derive the rotation centerpoint
//				fixedCenter	= explicit centerpoint, or NULL if mode not equal to
//							  LDrawRotateAroundFixedPoint
//
//==============================================================================
- (void) rotateSelection:(Tuple3)rotation
					mode:(LDrawRotationMode)mode
			 fixedCenter:(Point3 *)fixedCenter
{
	NSArray     *selectedObjects    = [self selectedObjects]; //array of LDrawDirectives.
	Point3      rotationCenter      = [LDrawSelection rotationCenterForDirectives:selectedObjects
																			 mode:mode
																	  fixedCenter:fixedCenter];

	//rotate everything that can be rotated. That would be parts and only parts.
	for(LDrawPart *currentObject in [LDrawSelection partsInSelection:selectedObjects])
	{
		Point3 center = rotationCenter;
		if(mode == LDrawRotateAroundPartPositions)
			center = [currentObject position];

		[self rotatePart:currentObject
			   byDegrees:rotation
			 aroundPoint:center ];
	}

}//end rotateSelection:mode:fixedCenter:


//========== selectDirective:byExtendingSelection:==============================
//
// Purpose:		Selects the specified directive.
//				Pass nil to deselect all.
//
//				If shouldExtend is YES, this method toggles the selection of the
//				given directive. Otherwise, the given directive is made the
//				exclusive selection in the document.
//
//				if withScrolling is true, the outliner is auto-scrolled to
//				reveal the new selection.  This can be turned off for
//				performance: when "select-all" is invoked on a huge model,
//				scrolling time can take tens of seconds.
//
//==============================================================================
- (void) selectDirective:(LDrawDirective *) directiveToSelect
	byExtendingSelection:(BOOL) shouldExtend
{
	NSArray     *ancestors      = [directiveToSelect ancestors];
	NSInteger   indexToSelect   = 0;
	NSInteger   counter         = 0;

	if(directiveToSelect == nil)
		[fileContentsOutline deselectAll:nil];
	else
	{
		//Expand the hierarchy all the way down to the directive we are about to
		// select.
		for(counter = 0; counter < [ancestors count]; counter++)
			[fileContentsOutline expandItem:ancestors[counter]];

		//Now we can safely select the directive. It is guaranteed to be visible,
		// since we expanded all its ancestors.
		indexToSelect = [fileContentsOutline rowForItem:directiveToSelect];

		//If we are doing multiple selection (shift-click), we want to deselect
		// already-selected parts.
		if(		[[fileContentsOutline selectedRowIndexes] containsIndex:indexToSelect]
			&&	shouldExtend )
		{
			[fileContentsOutline deselectRow:indexToSelect];
		}
		else
		{
			[fileContentsOutline selectRowIndexes:[NSIndexSet indexSetWithIndex:indexToSelect]
							 byExtendingSelection:shouldExtend];
		}

		[fileContentsOutline scrollRowToVisible:indexToSelect];
	}

}//end selectDirective:byExtendingSelection:

//========== selectDirectives: ================================================
//
// Purpose:		Selects an array of directives.  This function changes the
//				selection to be these and only these directives, deselecting
//				all others in the process.
//
//				This is used for marquee selection - when changing a lot of
//				selection it's more CPU efficient to change them all at once.
//
// Notes:		This routine will perform multiple disclosures of items in the
//				hierarchy as needed to make the selection.  It does not attempt
//				to scroll to the selected items, as they could be spread all
//				over the place.
//
//==============================================================================
- (void) selectDirectives:(NSArray *) directivesToSelect
{
	NSInteger   indexToSelect   = 0;
	NSInteger   counter         = 0;
	NSInteger	d				= 0;
	NSInteger	total			= [directivesToSelect count];

	if(total == 0)
		[fileContentsOutline deselectAll:nil];
	else
	{
		// Optimization: Track which ancestors we've already expanded to avoid redundant
		// expansions. With 100,000+ parts, many directives share the same ancestors
		// (e.g., all parts in the same step share that step), so we can expand each
		// ancestor only once. This dramatically reduces the number of expand operations.
		NSMutableSet *expandedAncestors = [NSMutableSet setWithCapacity:total];

		for (d = 0; d < total; ++d)
		{
			LDrawDirective 	*directive = directivesToSelect[d];
			NSArray 		*ancestors = [directive ancestors];

			//Expand the hierarchy all the way down to the directive we are about to
			// select. Only expand each ancestor once.
			for (counter = 0; counter < [ancestors count]; counter++)
			{
				LDrawDirective *ancestor = ancestors[counter];
				if (![expandedAncestors containsObject:ancestor])
				{
					[fileContentsOutline expandItem:ancestor];
					[expandedAncestors addObject:ancestor];
				}
			}
		}

		NSMutableIndexSet * indices = [NSMutableIndexSet indexSet];

		for (d = 0; d < total; ++d)
		{
			LDrawDirective * directive = directivesToSelect[d];

			indexToSelect = [fileContentsOutline rowForItem:directive];
			[indices addIndex:indexToSelect];
		}
		[fileContentsOutline selectRowIndexes:indices byExtendingSelection:NO];
	}

}//end selectDirectives:


//========== selectStep: =======================================================
//
// Purpose:		Selects the single step. This function deselects all other
//				steps/directives.
//
//==============================================================================
- (void) selectStep:(NSInteger)step
{
	LDrawModel  *activeModel    = [[self documentContents] activeModel];
	NSArray *allSteps = activeModel.subdirectives;
	if (step < allSteps.count)
	{
		LDrawDirective *directiveToSelect = allSteps[step];
		NSInteger indexToSelect = 0;

		if(directiveToSelect == nil)
			[fileContentsOutline deselectAll:nil];
		else
		{
			indexToSelect = [fileContentsOutline rowForItem:directiveToSelect];

			[fileContentsOutline selectRowIndexes:[NSIndexSet indexSetWithIndex:indexToSelect]
							 byExtendingSelection:NO];

			[fileContentsOutline scrollRowToVisible:indexToSelect];
		}
	}
}//end selectStep:


//========== setSelectionToHidden: =============================================
//
// Purpose:		Hides or shows all the hideable selected elements.
//
//==============================================================================
- (void) setSelectionToHidden:(BOOL)hideFlag
{
	for(id currentObject in [LDrawSelection hideableDirectivesInSelection:[self selectedObjects]])
	{
		[self setElement:currentObject toHidden:hideFlag]; //undoable hook.
	}

}//end setSelectionToHidden:


//========== zoomPercentage ====================================================
//
// Purpose:		The zoom the toolbar shows for the selected view. On LPub3D's
//				page it is the page's: at 100% an inch of the page is an inch of
//				the screen, the size it prints.
//
//==============================================================================
- (CGFloat) zoomPercentage
{
	return [self zoomPercentageInViewport:self->mostRecentLDrawView];

}//end zoomPercentage


//========== zoomPercentageInViewport: =========================================
- (CGFloat) zoomPercentageInViewport:(LDrawView *)viewport
{
	double pageInch = [self pointsPerPageInchInViewport:viewport];

	if(pageInch > 0.0)
		return pageInch / SCREEN_POINTS_PER_INCH * 100.0;

	return [viewport zoomPercentage];

}//end zoomPercentageInViewport:


//========== keyPathsForValuesAffectingZoomPercentage ==========================
+ (NSSet<NSString *> *) keyPathsForValuesAffectingZoomPercentage
{
	return [NSSet setWithObject:@"mostRecentLDrawView.zoomPercentage"];

}//end keyPathsForValuesAffectingZoomPercentage


//========== setZoomPercentage: ================================================
//
// Purpose:		Zooms the selected view to the zoom the toolbar shows. On the
//				page the view zooms by as much as the page's zoom changes.
//
//==============================================================================
- (void) setZoomPercentage:(CGFloat)newPercentage
{
	[self setZoomPercentage:newPercentage inViewport:self->mostRecentLDrawView];

}//end setZoomPercentage:


//========== setZoomPercentage:inViewport: =====================================
- (void) setZoomPercentage:(CGFloat)newPercentage inViewport:(LDrawView *)viewport
{
	double pageInch = [self pointsPerPageInchInViewport:viewport];

	if(pageInch > 0.0)
		newPercentage = [viewport zoomPercentage] * newPercentage / 100.0 * SCREEN_POINTS_PER_INCH / pageInch;

	[viewport setZoomPercentage:newPercentage];

	// While arranging the page and the model grow together.
	if([self isArrangingInViewport:viewport])
	{
		[self->stepPartListController holdArrangedPage];
		[self noteZoomPercentageChanged];
	}

}//end setZoomPercentage:inViewport:


//========== noteZoomPercentageChanged =========================================
//
// Purpose:		Tells the toolbar to show the zoom again. While arranging the
//				page's inch is held after the view zooms, so the view's own
//				change comes too early.
//
//==============================================================================
- (void) noteZoomPercentageChanged
{
	[self willChangeValueForKey:@"zoomPercentage"];
	[self didChangeValueForKey:@"zoomPercentage"];

}//end noteZoomPercentageChanged


//========== showStepOfSelection ===============================================
//
// Purpose:		Changes the current step so that it holds the selection.
//
//==============================================================================
- (void) showStepOfSelection
{
	NSUserDefaults	*userDefaults		= [NSUserDefaults standardUserDefaults];
	NSArray			*selectedObjects	= [self selectedObjects];
	LDrawMPDModel	*selectedModel		= [self selectedModel];
	LDrawStep		*selectedStep		= [self selectedStep];
	NSInteger		 selectedStepIndex	= 0;
	NSInteger		 currentStepIndex	= 0;
	BOOL			 onlyStepSelected	= NO;
	BOOL			 goesBack			= NO;

	if(selectedModel == nil || selectedStep == nil)
		return;

	selectedStepIndex	= [selectedModel indexOfDirective:selectedStep];
	currentStepIndex	= [selectedModel maxStepIndexToOutput];
	onlyStepSelected	= [selectedObjects count] == 1
						  && [[selectedObjects firstObject] isKindOfClass:[LDrawStep class]];
	goesBack			= onlyStepSelected && [userDefaults boolForKey:STEP_SELECTION_GOES_BACK_KEY];

	// Go forward for any selection, so it is drawn. Go back only for a step
	// selected by itself, so a click on a part in the view keeps the step.
	if(selectedStepIndex > currentStepIndex || (goesBack && selectedStepIndex < currentStepIndex))
	{
		[self setCurrentStep:selectedStepIndex];
	}

}//end showStepOfSelection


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
#pragma mark SPLIT VIEW
#pragma mark -

//**** NSSplitView ****
//========== splitView:canCollapseSubview: =====================================
//
// Purpose:		Collapsing is good if we don't like this multipane view deal.
//
//==============================================================================
- (BOOL)splitView:(NSSplitView *)sender canCollapseSubview:(NSView *)subview
{
	return YES;

}//end splitView:canCollapseSubview:


//**** NSSplitView ****
//========== splitView:shouldCollapseSubview:forDoubleClickOnDividerAtIndex: ===
//
// Purpose:		Allow split views to collapse when their divider is
//				double-clicked.
//
//==============================================================================
- (BOOL)				splitView:(NSSplitView *)splitView
			shouldCollapseSubview:(NSView *)subview
   forDoubleClickOnDividerAtIndex:(NSInteger)dividerIndex
{
	return YES;

}//end splitView:shouldCollapseSubview:forDoubleClickOnDividerAtIndex:


//**** NSSplitView ****
//========== splitView:constrainMinCoordinate:ofSubviewAt: =====================
//
// Purpose:		Allow the file Contents split view to collapse by giving it a
//				minimum size.
//
//==============================================================================
- (CGFloat)   splitView:(NSSplitView *)sender
 constrainMinCoordinate:(CGFloat)proposedMin
			ofSubviewAt:(NSInteger)offset
{
	return [LDrawHostChrome constrainedSplitMinCoordinate:proposedMin
										  forFileContents:(sender == self->fileContentsSplitView)
											subviewOffset:offset];

}//end splitView:constrainMinCoordinate:ofSubviewAt:


//**** NSSplitView ****
//========== splitView:constrainMaxCoordinate:ofSubviewAt: =====================
//
// Purpose:		Allow the graphics detail view to collapse by defining a maximum
//				extent for the the main graphic view. (It's counter-intuitive!)
//
//==============================================================================
- (CGFloat)   splitView:(NSSplitView *)sender
 constrainMaxCoordinate:(CGFloat)proposedMax
			ofSubviewAt:(NSInteger)offset
{
	return [LDrawHostChrome constrainedSplitMaxCoordinate:proposedMax
									  forViewportArranger:(sender == self->viewportArranger)
											subviewOffset:offset
											containerMaxX:NSMaxX([sender frame])];

}//end splitView:constrainMinCoordinate:ofSubviewAt:


//**** NSSplitView ****
//========== splitView:resizeSubviewsWithOldSize: ==============================
//
// Purpose:		Do yucky MANUAL resizing of the split view subviews.
//
//				We use this method to make sure that the size of the File
//				Contents sidebar remains CONSTANT while the window is being
//				resized. This is how all Apple applications with sidebars
//				behave, and it is good.
//
//==============================================================================
- (void) splitView:(NSSplitView *)sender resizeSubviewsWithOldSize:(NSSize)oldSize
{
	BOOL inLiveResize = [[[sender window] contentView] inLiveResize];

	// Make sure the width of the File Contents column remains constant during
	// live window resize.
	if(		sender == self->fileContentsSplitView
		&&	inLiveResize )
	{
		NSView	*fileContentsPane	= [sender subviews][0];
		NSView	*graphicPane		= [sender subviews][1];
		NSSize	totalSize			= [sender frame].size;
		NSSize	graphicPaneSize		= [graphicPane frame].size;

		// The graphic pane absorbs ALL width changes.
		graphicPaneSize.width		=	totalSize.width
									 -	[sender dividerThickness]
									 -	NSWidth([fileContentsPane frame]);

		[graphicPane setFrameSize:graphicPaneSize];
	}

	// If there are only two view columns configured, make sure the rightmost
	// column remains constant during live window resize. This fit's Allen's
	// Preferred Viewport Layout, in which there is a set of detail views on the
	// right. People who prefer otherwise are up a creek.
	if(		sender == self->viewportArranger
		&&	inLiveResize
		&&	[[sender subviews] count] == 2 )
	{
		NSView	*mainViewPane		= [sender subviews][0];
		NSView	*detailViewsPane	= [sender subviews][1];
		NSSize	totalSize			= [sender frame].size;
		NSSize	mainViewPaneSize	= [mainViewPane frame].size;

		// The graphic pane absorbs ALL width changes.
		mainViewPaneSize.width		=	totalSize.width
									 -	[sender dividerThickness]
									 -	NSWidth([detailViewsPane frame]);

		[mainViewPane setFrameSize:mainViewPaneSize];
	}

	// Allow the split view to finish normal calculations. For the File Contents
	// split view, this does height resizing for us. For all other split views,
	// it just does behavior as normal.
	[sender adjustSubviews];

}//end splitView:resizeSubviewsWithOldSize:


#pragma mark -
#pragma mark NOTIFICATIONS
#pragma mark -


//========== libraryReloaded: ==================================================
//
// Purpose:		The library has been reloaded.  We need to notify our entire
//				set of directives that the library parts might have changed.
//				The directives don't do this themselves to avoid overhead.
//
//==============================================================================
- (void)libraryReloaded:(NSNotification *)notification
{
	[LDrawUtilities unresolveLibraryParts:documentContents];
	[documentContents noteNeedsDisplay];
}//end libraryReloaded


//========== activeModelChanged: ===============================================
//
// Purpose:		The file we are displaying has changed its active model.
//
//==============================================================================
- (void)activeModelChanged:(NSNotification *)notification
{
	//[fileContentsOutline reloadData];

	//Update the models menu.
	[self addModelsToMenus];

	[self setLastSelectedPart:nil];

	// Choosing a model any other way leaves the path the callouts were
	// followed along, so there is no way back along it.
	if(self->isFollowingCallout == NO)
		[self->calloutPath removeAll];

	// A different submodel has its own steps, and may not be in Steps mode
	// at all.
	[self updateStepPartList];

}//end activeModelDidChange:


//========== partChanged: ======================================================
//
// Purpose:		Somewhere, somehow, a part (or some other LDrawDirective) was
//				changed.  This method handles updating the UI.
//
// Notes:		partChanged is called for -any- part being changed; as a result
//				it gets called a lot.  To keep things fast, partChanged does
//				basically no work directly.  Instead it reposts a notification
//				on the top level LDrawFile for this document.
//
//				The reposted notification is queued and coalesced with
//				NSNotificationQueue; the result is that we get one big change
//				notification on our document after many change notifications
//				on parts.  See docChanged for more.
//
//==============================================================================
- (void) partChanged:(NSNotification *)notification
{
	LDrawDirective *changedDirective = [notification object];
	LDrawFile *docContents = [self documentContents];

	// Since the document sends out part changes too, make sure it isn't the doc
	// itself sending - if it is, we'd get into an endless loop.  (Because we
	// listen to ALL LDrawDirectiveDidChangeNotification notifications, posting
	// calls us again, with changedDirective == docContents).
	if(changedDirective != docContents)
	{
		// Since we listen to all parts, we have to check whether this part is
		// from our document or some other document.
		if([[changedDirective ancestors] containsObject:docContents])
		{
			// Post a notification that our doc changed; LDrawView needs this
			// to refresh drawing, and we ned it to redo our menus.
			NSNotification * doc_notification =
				[NSNotification notificationWithName:LDrawDirectiveDidChangeNotification
											  object:docContents];

			// Notification is queued and coalesced;
			[[NSNotificationQueue defaultQueue]
				   enqueueNotification:doc_notification
						  postingStyle:NSPostASAP
						  coalesceMask:NSNotificationCoalescingOnName|NSNotificationCoalescingOnSender
							  forModes:NULL];
		}
	}
}//end partChanged:


//========== docChanged: =======================================================
//
// Purpose:		This notification is sent to us when something in our document
//				has changed; it's the asynchronous coalesced result of
//				partChanged being called within our document.
//
// Notes:		This notification is always asynchronous and coalesced; the
//				result is that it happens about once for an entire edit or undo
//				operation.  This is where we do the expensive stuff like
//				resync the hierarchy and update the menus.
//
//==============================================================================
- (void)docChanged:(NSNotification *)notification
{
	// This functionality was in partChanged through Bricksmith 3.0.
	[fileContentsOutline selectObjects:selectedDirectives];
	[fileContentsOutline reloadData];

	[self updateInspector];

	// Technically we don't need to redo the model menu on every UI edit.  In the
	// future we should add specific notifications or directive observations to
	// detect this case. But 3.0 and earlier ran this once for every edit (when
	// part changes were escalated to doc changes) and then twice on real model
	// changes (because we'd hit the case on the model and again on the doc).
	//
	// In practice it doesn't matter - for now, for the test cases we have,
	// rebuilding the menus is relatively cheap.  A user can only add so many
	// MPD parts to a file without going completely insane.
	[self addModelsToMenus];

	// On the page the camera stands back from the whole model, which an edit
	// may grow or shrink.
	[self updateLPubPageCamera];

	[self followLPubStepAngle];

	// A PLI SHOW or PAGE SIZE added or removed can add or remove the overlay.
	// Other edits reach the list through its own observers.
	if([self wantsStepPartList] != ([self->stepPartListController hostView] != nil))
		[self updateStepPartList];

}//end docChanged:


//========== stepChanged: ======================================================
//
// Purpose:		A step changed its numeric attributes, e.g. the viewing angle,
//				typically by the inspector editing.  We get a direct
//				notification from the step and can resync our viewing angles
//				if needed.
//
//==============================================================================
- (void)stepChanged:(NSNotification *)notification
{
	LDrawDirective *changedDirective = [notification object];
	LDrawFile *docContents = [self documentContents];

	if([[changedDirective ancestors] containsObject:docContents])
	if([[docContents activeModel] stepDisplay])
	{
		// TODO: new notification for this to get out of hot path?!?
		[self holdLPubPageDuringChange:^{
			[self updateViewingAngleToMatchStep];
		}];
	}
}//end stepChanged:


//========== syntaxColorChanged: ===============================================
//
// Purpose:		The preferences have been updated; we need to refresh our data
//				display.
//
//==============================================================================
- (void) syntaxColorChanged:(NSNotification *)notification
{
	[fileContentsOutline reloadData];

}//end syntaxColorChanged:


//========== groupSuppressionChanged: ==========================================
//
// Purpose:		The user changed whether the Steps view mode honors
//				0 !LPUB REMOVE GROUP commands.
//
//				Each model re-derives which parts are dropped on its own, but
//				nothing repaints by itself, so ask for a redraw.
//
//==============================================================================
- (void) groupSuppressionChanged:(NSNotification *)notification
{
	// The redraw can change the camera's distance, which moves the page.
	[self holdLPubPageDuringChange:^{
		[[self documentContents] noteNeedsDisplay];
	}];

}//end groupSuppressionChanged:


//========== stepGhostingChanged: ==============================================
//
// Purpose:		The user changed whether the Steps view mode fades the steps
//				already built.
//
//				Ghosting is applied while drawing rather than stored anywhere,
//				so a redraw is the whole of the update.
//
//==============================================================================
- (void) stepGhostingChanged:(NSNotification *)notification
{
	[[self documentContents] noteNeedsDisplay];

}//end stepGhostingChanged:


//========== stepPartListPreferenceChanged: ====================================
//
// Purpose:		The user changed one of the step parts list preferences.
//
//				Covers switching the overlay on and off as well as settings that
//				only change what it says: -updateStepPartList does both.
//
//==============================================================================
- (void) stepPartListPreferenceChanged:(NSNotification *)notification
{
	BOOL usesLPubScale		= [LDrawStepPartList usesLPubScale];
	BOOL pageWasSwitchedOn	= (usesLPubScale && usesLPubScale != self->usedLPubScale);

	self->usedLPubScale = usesLPubScale;
	[self->lpubPageSwitch setState:usesLPubScale];

	// First, so the overlay and its page exist before anything asks for
	// them.
	[self updateStepPartList];

	[self followLPubStepAngle];

	// Fit the page only when it is switched on. Every parts list preference
	// posts this, and refitting each time would lose the user's zoom.
	if(pageWasSwitchedOn && [self drawsLPubPageInViewport:[self main3DViewport]])
		[self fitLPubPageInViewport:[self main3DViewport] keepingMagnification:NO];

}//end stepPartListPreferenceChanged:


//========== ghostAlphaChanged: ================================================
//
// Purpose:		The user changed how see-through a ghost draws.
//
//				Posted while the slider is being dragged, so this is what makes
//				the change readable as it happens.
//
//==============================================================================
- (void) ghostAlphaChanged:(NSNotification *)notification
{
	[[self documentContents] noteNeedsDisplay];

}//end ghostAlphaChanged:


//**** NSWindow ****
//========== windowDidBecomeMain: ==============================================
//
// Purpose:		The window has come to the foreground.
//
//==============================================================================
- (void) windowDidBecomeMain:(NSNotification *)aNotification
{
	[self updateInspector];

	[self addModelsToMenus];
	[self buildRelatedPartsMenus];

}//end windowDidBecomeMain:


//**** NSWindow ****
//========== windowDidResize: ==================================================
//
// Purpose:		As the window changes size, we must record the new dimensions
//				for autosaving purposes.
//
// Notes:		Snow Leopard adds windowDidEndLiveResize which may be more
//				appropriate.
//
//==============================================================================
- (void) windowDidResize:(NSNotification *)notification
{
	NSUserDefaults	*userDefaults	= [NSUserDefaults standardUserDefaults];
	NSWindow		*window			= [notification object];

	// Don't do anything for the resizing that happens during awakeFromNib.
	if([window isVisible])
	{
		// In Leopard, we don't have any control over split view autosaving. It
		// is saved every time the split view resizes. Since the split view size
		// is dependent on the window size, we must save it at the same time.
		// Otherwise, we could open a new document after resizing another one
		// and the split views would not match the window size.

		[userDefaults setObject:NSStringFromSize([window frame].size)
						 forKey:DOCUMENT_WINDOW_SIZE];
	}

}//end windowDidResize:


//**** NSWindow ****
//========== windowWillReturnUndoManager: ======================================
//
// Purpose:		The undo manager the window's Undo and Redo use: while
//				arranging, one whose only action cancels arranging, else the
//				document's.
//
//==============================================================================
- (NSUndoManager *) windowWillReturnUndoManager:(NSWindow *)window
{
	if([self->stepPartListController isArranging] && self->arrangeUndoManager != nil)
		return self->arrangeUndoManager;

	return [self undoManager];

}//end windowWillReturnUndoManager:


//========== windowWillClose: ==================================================
//
// Purpose:		The window is about to close; let's save some state info.
//
//==============================================================================
- (void) windowWillClose:(NSNotification *)notification
{
	NSWindow		*window			= [notification object];

	//Un-inspect everything
	[[LDrawApplication sharedInspector] inspectObjects:nil];

	// Bug: if this document isn't the foremost window, this will botch up the
	//		menu! Remember, we can close windows in the background.
	if([window isMainWindow]){
		[self clearModelMenus];
	}

	[self->bindingsController setContent:nil];

	// The overlay is a window of its own. It is taken down here, on the main
	// thread: the document may be released on another one.
	[self->stepPartListController detach];
	[self watchViewportForPageFit:nil];

}//end windowWillClose:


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
#pragma mark UTILITIES
#pragma mark -

//========== addModel: =========================================================
//
// Purpose:		Add newModel to the current file.
//
// Notes:		Duplicate model names are verboten if renameModels is true, so
//				if newModel's name matches an existing model name, an approriate
//				"copy X" will be appended automatically.
//
//				There is a bug here in that if several models having references
//				to one another are pasted at once into a file with name
//				conflicts, the file reference structure of the pasted models
//				will point to the wrong names once this method does its renaming
//				magic. To this I respond, "don't do that."
//
//==============================================================================
- (void) addModel:(LDrawMPDModel *)newModel atIndex:(NSInteger)insertAtIndex preventNameCollisions:(BOOL)renameModels
{
	NSString        *proposedModelName  = [newModel modelName];
	NSUndoManager   *undoManager        = [self undoManager];
	NSInteger       rowForItem          = 0;

	// Derive a non-duplicating name for this new model
	if(renameModels)
	{
		while([[self documentContents] modelWithName:proposedModelName] != nil)
		{
			proposedModelName = [StringUtilities nextCopyPathForFilePath:proposedModelName];
		}
		[newModel setModelName:proposedModelName];
	}

	// Insert
	if(insertAtIndex == NSNotFound)
	{
		[self addDirective:newModel toParent:[self documentContents]];
	}
	else
	{
		[self addDirective:newModel toParent:[self documentContents] atIndex:insertAtIndex];
	}

	// Select the new model.
	// Ben says: why is it legal for us to directly synchronously select the mode? (This is one of the
	// only cases where we do?)  Adding a directive to the parent file (which is what adding a model
	// does) causes us to get a notification _directly_ off of the doc's file. Notifications off of
	// the doc's file are handled synchronously, so by the time we get here, we are totally UI-synced.
	//
	// This is good because we are also going to hierarchy-expand our new model to reveal its first
	// step, so we this code is going to have to talk to the outliner no matter what.
	[fileContentsOutline expandItem:newModel];
	rowForItem = [fileContentsOutline rowForItem:newModel];
	[fileContentsOutline selectRowIndexes:[NSIndexSet indexSetWithIndex:rowForItem]
					 byExtendingSelection:NO];

	NSString *actionKey = [LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoModel];
	[undoManager setActionName:NSLocalizedString(actionKey, nil)];

}//end addModel:


//========== addStep:parent:index: =============================================
//
// Purpose:		Adds newStep to the currently-displayed model. If you specify an
//				index, it will be inserted there. Otherwise, the step appears at
//				the end of the list.
//
//==============================================================================
- (void) addStep:(LDrawStep *)newStep parent:(LDrawMPDModel*)selectedModel index:(NSInteger)insertAtIndex
{
	NSUndoManager	*undoManager	= [self undoManager];

	// Synchronize our addition with the model currently active.
	if(selectedModel == nil)
		selectedModel = [[self documentContents] activeModel];
	else
		[[self documentContents] setActiveModel:selectedModel];

	// Insert
	if(insertAtIndex == NSNotFound)
	{
		[self addDirective:newStep toParent:selectedModel];
	}
	else
	{
		[self addDirective:newStep toParent:selectedModel atIndex:insertAtIndex];
	}

	[undoManager setActionName:NSLocalizedString([LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoStep], nil)];
	[self flushDocChangesAndSelect:[NSArray arrayWithObject:newStep]];

}//end addStep:


//========== addPartNamed: =====================================================
//
// Purpose:		Adds a part with the given name to the current step in the
//				currently-displayed model.
//
//==============================================================================
- (void) addPartNamed:(NSString *)partName
{
	[self addPartNamed:partName color:nil];

}//end addPartNamed:


//========== addPartNamed:color: ===============================================
//
// Purpose:		Adds a part in the color given, or in the Colors window's color
//				when none is.
//
//==============================================================================
- (void) addPartNamed:(NSString *)partName color:(LDrawColor *)color
{
	NSUndoManager       *undoManager    = [self undoManager];
	LDrawColor          *selectedColor  = color ?: [[LDrawColorPanelController sharedColorPanel] LDrawColor];
	LDrawPart           *newPart        = nil;

	//We got a part; let's add it!
	if(partName != nil)
	{
		newPart = [LDrawInsertion partNamed:partName
									  color:selectedColor
					   copyingTransformFrom:self->lastSelectedPart];

		[self addStepComponent:newPart parent:nil index:NSNotFound];

		NSString *actionKey = [LDrawInsertion undoActionKeyForInsertKind:LDrawInsertUndoPart];
		[undoManager setActionName:NSLocalizedString(actionKey, nil)];
		[self flushDocChangesAndSelect:[NSArray arrayWithObject:newPart]];
	}
}//end addPartNamed:color:


//========== addStepComponent: =================================================
//
// Purpose:		Adds newDirective to the bottom of the current step, or after
//				the currently-selected element in the step if there is one.
//
// Parameters:	newDirective: a directive which can be added to a step. These
//						include parts, geometric primitives, and comments.
//				parent - requested target step; if nil, uses the default behavior
//				insertAtIndex - index in parent.
//
// Note:			This routine _no longer_ selects the added step component!  All
//				code that calls addStepComponent must manage selection on its
//				own.  Selection has been pulled out of addStepComponent because
//				many operations involve a large number of step components;
//				editing the selection per directive turns into a huge
//				performance problem.
//
//==============================================================================
- (void) addStepComponent:(LDrawDirective *)newDirective
				   parent:(LDrawContainer*)parent
					index:(NSInteger)insertAtIndex
{
	LDrawContainer	*targetContainer	= parent;
	LDrawMPDModel	*selectedModel		= [self selectedModel];

	// Synchronize our addition with the model currently active.
	if(selectedModel == nil)
		selectedModel = [[self documentContents] activeModel];
	else
		[[self documentContents] setActiveModel:selectedModel];

	// We may have the model itself selected, in which case we will add this new
	// element to the very bottom of the model.
	if(targetContainer == nil)
	{
		targetContainer = [LDrawStructure insertionParentForDirective:newDirective
													selectedContainer:[self selectedContainer]
														  visibleStep:[selectedModel visibleStep]];
	}
	if(insertAtIndex == NSNotFound)
	{
		// At a user's request, all new components are inserted in the last
		// visible step. That's how duplicating drag-and-drops work anyway.
		[self addDirective:newDirective toParent:targetContainer ];
	}
	else
	{
		[self addDirective:newDirective toParent:targetContainer atIndex:insertAtIndex ];
	}

	// This code used to do a synchronous doc update and select the part right here.
	// This has been removed and hoisted out to the calling code - pretty much anyone
	// calling this should call flushDocChangesAndSelect.

	// Allow us to immediately use the keyboard to move the new part.
	[[self foremostWindow] makeFirstResponder:mostRecentLDrawView];

}//end addStepComponent:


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


//========== formatDirective:withStringRepresentation: =========================
//
// Purpose:		Applies syntax coloring to the specified directive, which will
//				be displayed with the text representation.
//
//==============================================================================
- (NSAttributedString *) formatDirective:(LDrawDirective *)item
				withStringRepresentation:(NSString *)representation
{
	NSUserDefaults			*userDefaults	= [NSUserDefaults standardUserDefaults];
	NSString				*colorKey		= [LDrawOutline outlineSyntaxColorKeyForDirective:item];
	NSColor					*syntaxColor	= nil;
	NSNumber				*obliqueness	= @([LDrawOutline outlineObliquenessForDirective:item]);
	NSAttributedString		*styledString	= nil;
	NSMutableDictionary		*attributes		= [NSMutableDictionary dictionary];
	NSMutableParagraphStyle	*paragraphStyle = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];

	//We want the text to appear nicely truncated in its column.
	// By setting the column to wrap and then setting the paragraph wrapping to
	// truncate, we achieve the desired effect.
	[paragraphStyle setLineBreakMode:NSLineBreakByTruncatingTail];

	//We have the syntax coloring we want.
	syntaxColor = [userDefaults colorForKey:colorKey];

	if (syntaxColor == nil) {
		switch([LDrawOutline outlineSyntaxFallbackColorForKey:colorKey])
		{
			case LDrawOutlineSyntaxFallbackSystemGreen:
				syntaxColor = [NSColor systemGreenColor];
				break;
			case LDrawOutlineSyntaxFallbackSystemBlue:
				syntaxColor = [NSColor systemBlueColor];
				break;
			case LDrawOutlineSyntaxFallbackSystemOrange:
				syntaxColor = [NSColor systemOrangeColor];
				break;
			case LDrawOutlineSyntaxFallbackSystemPurple:
				syntaxColor = [NSColor systemPurpleColor];
				break;
			case LDrawOutlineSyntaxFallbackSystemYellow:
				syntaxColor = [NSColor systemYellowColor];
				break;
			case LDrawOutlineSyntaxFallbackSystemPink:
				syntaxColor = [NSColor systemPinkColor];
				break;
			case LDrawOutlineSyntaxFallbackSystemRed:
				syntaxColor = [NSColor systemRedColor];
				break;
			case LDrawOutlineSyntaxFallbackLabel:
				syntaxColor = [NSColor labelColor];
				break;
		}
	}

	//Assemble the attributes dictionary.
	[attributes setObject:paragraphStyle	forKey:NSParagraphStyleAttributeName];
	[attributes setObject:syntaxColor		forKey:NSForegroundColorAttributeName];
	[attributes setObject:obliqueness		forKey:NSObliquenessAttributeName];

	//Create the attributed string.
	styledString = [[NSAttributedString alloc]
							initWithString:representation
								attributes:attributes ];

	return styledString;

}//end formatDirective:withStringRepresentation:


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


//========== selectedContainer =================================================
//
// Purpose:		Returns the step that encloses (or is) the current selection, or
//				nil if there is no step in the selection chain.
//
//==============================================================================
- (LDrawContainer *) selectedContainer
{
	NSInteger		selectedRow 		= [fileContentsOutline selectedRow];
	id				selectedItem		= [fileContentsOutline itemAtRow:selectedRow];

	// Hack alert!
	// If we are doing a copy-drag operation, remember the original selection
	// and use it. (We can't use the current selection during copy drag because
	// we clear it when the drag begins.)
	selectedItem = [LDrawSelection
					outlineItemForCopyDragContainerLookupWithCurrentItem:selectedItem
												  selectedBeforeCopyDrag:self->selectedDirectivesBeforeCopyDrag];

	return [LDrawOutline containerEnclosingOutlineItem:selectedItem];

}//end selectedContainer


//========== selectedObjects ===================================================
//
// Purpose:		Returns the LDraw objects currently selected in the file.
//
//==============================================================================
- (NSArray *) selectedObjects
{
	NSIndexSet      *selectedIndexes    = [fileContentsOutline selectedRowIndexes];
	NSUInteger      currentIndex        = [selectedIndexes firstIndex];
	NSMutableArray  *selectedObjects    = [NSMutableArray arrayWithCapacity:[selectedIndexes count]];
	id              currentObject       = nil;

	//Search through all the indexes and get the objects associated with them.
	while(currentIndex != NSNotFound){

		currentObject = [fileContentsOutline itemAtRow:currentIndex];
		if (currentObject != nil) {
			[selectedObjects addObject:currentObject];
		}

		currentIndex = [selectedIndexes indexGreaterThanIndex:currentIndex];
	}

	return selectedObjects;

}//end selectedObjects


//========== selectedModel =====================================================
//
// Purpose:		Returns the model that encloses the current selection, or nil
//				if there is no selection.
//
// Note:		If you intend to use this method's output to figure out which
//				model to display, then you need to convert a nil case into the
//				active model.
//
//==============================================================================
- (LDrawMPDModel *) selectedModel
{
	NSInteger   selectedRow     = [fileContentsOutline selectedRow];
	id          selectedItem    = [fileContentsOutline itemAtRow:selectedRow];

	return (LDrawMPDModel*)[selectedItem enclosingModel];

}//end selectedModel


//========== selectedModel =====================================================
//
// Purpose:		Returns the step that encloses (or is) the current selection, or
//				nil if there is no step in the selection chain.
//
//==============================================================================
- (LDrawStep *) selectedStep
{
	NSInteger   selectedRow     = [fileContentsOutline selectedRow];
	id          selectedItem    = [fileContentsOutline itemAtRow:selectedRow];

	return [selectedItem enclosingStep];

}//end selectedStep


//========== selectedStepComponent =============================================
//
// Purpose:		Returns the drawable LDraw element that is currently selected.
//				(e.g., Part, Quadrilateral, Triangle, etc.)
//
//				Returns nil if the selection is not one of these atomic LDraw
//				commands.
//
//==============================================================================
- (LDrawDirective *) selectedStepComponent
{
	NSInteger   selectedRow     = [fileContentsOutline selectedRow];
	id          selectedItem    = [fileContentsOutline itemAtRow:selectedRow];

	return [LDrawOutline stepComponentFromOutlineItem:selectedItem];
}//end selectedStep


//========== selectedPart ======================================================
//
// Purpose:		Returns the first part that is currently selected, or nil if no
//				part is selected.
//
//==============================================================================
- (LDrawPart *) selectedPart
{
	return [LDrawSelection firstPartInSelection:[self selectedObjects]];
}//end


//========== nextModelIndex =====================================================
//
// Purpose:		Returns index of the next model that follows another one, which
//				encloses the current selection, or NSNotFound if there is no
//				selection.
//
//==============================================================================
- (NSInteger) nextModelIndex
{
	return [LDrawPaste insertIndexAfterModel:self.selectedModel inFile:self.documentContents];

}//end nextModelIndex


//========== updateInspector ===================================================
//
// Purpose:		Updates the Inspector to display the currently-selected objects.
//				This should be called in response to any potentially state-
//				changing actions on a directive.
//
//==============================================================================
- (void) updateInspector
{
	NSArray *selectedObjects = [self selectedObjects];

	[[LDrawApplication sharedInspector] inspectObjects:selectedObjects];
	[[LDrawColorPanelController sharedColorPanel] updateSelectionWithObjects:selectedObjects];

}//end updateInspector


#pragma mark -

//========== writeDirectives:toPasteboard: =====================================
//
// Purpose:		Writes objects to the given pasteboard, ensuring that each
//				directive is written only once.
//
//				This method places two arrays on the pasteboard for these types:
//				* LDrawDirectivePboardType: array of LDrawDirectives converted
//							to NSData objects.
//				* NSStringPboardType: array of strings representing the objects
//							in the format written to an LDraw file.
//
// Notes:		This method will clear the contents of the pasteboard.
//
//==============================================================================
- (void) writeDirectives:(NSArray *)directives
			toPasteboard:(NSPasteboard *)pasteboard
{
	//Pasteboard types.
	NSArray			*pboardTypes		= [LDrawClipboard
										   copyPasteboardTypesIncludingStringType:NSPasteboardTypeString];
	NSArray			*archivedObjects	= nil;
	NSString		*stringedObjects	= nil;

	[LDrawClipboard copyPayloadFromDirectives:directives
								 archivedData:&archivedObjects
									ldrString:&stringedObjects];

	//Set up our pasteboard.
	[pasteboard declareTypes:pboardTypes owner:nil];

	//Internally, Bricksmith uses archived LDrawDirectives to copy/paste.
	[pasteboard setPropertyList:archivedObjects forType:LDrawDirectivePboardType];

	//For other applications, however, we provide the LDraw file contents for
	// the objects. Note that these strings cannot be pasted back into the
	// program. (Not using CRLF here because any Mac program that knows enough
	// to do DOS line-endings will automatically add them to pasted content.)
	[pasteboard setString:stringedObjects forType:NSPasteboardTypeString];

}//end writeDirectives:toPasteboard:


//========== pasteFromPasteboard: ==============================================
//
// Purpose:		Paste the directives on the given pasteboard into the document.
//				The pasteboard must contain LDrawDirectivePboardType.
//
//				By generalizing the method in this way, we allow pasting off
//				private internal pasteboards too. This method is used by
//				-duplicate: in order to leverage the existing copy/paste code
//				without wantonly destroying the contents of the General
//				Pasteboard.
//
// Returns:		The objects added, or nil if nothing was on the pasteboard.
//
// Parameters:	pasteboard		- where the archived directives live
//				renameModels	- add "copy X" suffixes to pasted models as needed.
//				parent			- add objects to this component (pass nil for default behavior)
//				insertAtIndex	- child index within parent (pass NSNotFound for default behavior)
//				nextToSimilar	- for part duplication: if true, paste duplicated parts next to originals
//
//==============================================================================
- (NSArray *) pasteFromPasteboard:(NSPasteboard *) pasteboard
			preventNameCollisions:(BOOL)renameModels
						   parent:(LDrawContainer*)parent
							index:(NSInteger)insertAtIndex
					nextToSimilar:(BOOL)nextToSimilar
{
	NSArray				*objects			= nil;
	NSMutableArray		*addedObjects		= [NSMutableArray array];
	NSMutableArray		*models				= [NSMutableArray array];
	NSMutableArray		*steps				= [NSMutableArray array];
	NSMutableArray		*directives			= [NSMutableArray array];
	LDrawContainer		*parentStep			= nil;
	NSInteger			 real_index			= NSNotFound;
	NSArray				*selectedObjects	= self.selectedObjects; // initial selection

	//We must make sure we have the proper pasteboard type available.
	if([[pasteboard types] containsObject:LDrawDirectivePboardType])
	{
		//Unarchived everything and dump it into our file.
		objects = [LDrawClipboard unarchivedDirectivesFromDataArray:
				   [pasteboard propertyListForType:LDrawDirectivePboardType]];
		[LDrawPaste partitionPastedObjects:objects
									models:models
									 steps:steps
								directives:directives];

		//Now pop the data into our file.
		if (directives.count > 0) {
			real_index = insertAtIndex;
			for (LDrawDirective *directive in directives) {
				[LDrawPaste resolveStepPasteParent:&parentStep
											 index:&real_index
									  forDirective:directive
											parent:parent
									 insertAtIndex:insertAtIndex
									 nextToSimilar:nextToSimilar
									   inSelection:selectedObjects
								fallbackParentStep:[self selectedStep]];
				[self addStepComponent:directive parent:parentStep index:real_index];
				[addedObjects addObject:directive];
			}
		} else if (steps.count > 0) {
			for (LDrawStep *step in steps) {
				LDrawMPDModel * parentModel = [LDrawPaste pasteModelParentFromParent:parent];
				[self addStep:step parent:parentModel index:insertAtIndex];
				[addedObjects addObject:step];
			}
		} else {
			real_index = [LDrawPaste modelPasteStartIndexForInsertAtIndex:insertAtIndex
															 defaultIndex:[self nextModelIndex]];
			for (LDrawMPDModel *model in models) {
				[self addModel:model atIndex:real_index preventNameCollisions:renameModels];
				real_index = [LDrawPaste nextSequentialModelInsertIndexAfter:real_index];
				[addedObjects addObject:model];
			}
		}

		[self flushDocChangesAndSelect:addedObjects];

	}

	return addedObjects;

}//end pasteFromPasteboard:


//========== flushDocChangesAndSelect: =========================================
//
// Purpose:		This routine does two tasks that are almost always done
//				together in most UI code:
//
//				(1) it "flushes" pending asynchronous UI updates by
//					directly posting a directive change (on our doc's file)
//					synchronously with coalescing. When this finishes, the
//					outliner, model menu, etc. are all "synced up".
//
//				(2) it then completely changes the selection to a new set
//					of directives.  That could be 0, 1 or many directives.
//
// Notes:		This routine should be done once at the end of an editing
//				function; the sync and selection change are quite affordable
//				performance wise if they are done once per user edit.
//
//				This function should _not_ be done in lower level utility
//				functions, undoable methods, or inside an iteration loop.
//
//				Typical use will be to make a series of low level directive
//				changes (all which post async doc updates) and then flush and
//				select once when all editing work is finished.
//==============================================================================
- (void) flushDocChangesAndSelect:(NSArray*)directives
{
	LDrawFile *docContents = [self documentContents];

	// Post a notification that our doc changed; LDrawView needs this
	// to refresh drawing, and we ned it to redo our menus.
	NSNotification * doc_notification =
		[NSNotification notificationWithName:LDrawDirectiveDidChangeNotification
									  object:docContents];

	// Notification is queued and coalesced;
	[[NSNotificationQueue defaultQueue]
			enqueueNotification:doc_notification
				   postingStyle:NSPostNow
				   coalesceMask:NSNotificationCoalescingOnName|NSNotificationCoalescingOnSender
					   forModes:NULL];

	[self selectDirectives:directives];
}//end flushDocChangesAndSelect:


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

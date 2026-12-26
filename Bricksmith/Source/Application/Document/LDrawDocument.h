//==============================================================================
//
// File:		LDrawDocument.h
//
// Purpose:		Document controller for an LDraw document.
//
//				Opens the document and manages its editor and viewer.
//
//              To use elsewhere, do something like:
//
//                   #import "LDrawDocument.h"
//                   NSDocumentController *documentController = [NSDocumentController sharedDocumentController];
//                   LDrawDocument *currentDocument = [documentController currentDocument];
//
//  Created by Allen Smith on 2/14/05.
//  Copyright (c) 2005. All rights reserved.
//==============================================================================
#import <Cocoa/Cocoa.h>

#import <LDrawCore/LDrawColorLibrary.h>
#import <LDrawCore/LDrawUtilities.h>
#import <LDrawCore/MatrixMath.h>

#import <LDrawEditing/LDrawSelection.h>
#import <LDrawFeatures/LDrawGrid.h>

#import "ViewportArranger.h"

@class DocumentToolbarController;
@class ExtendedSplitView;
@class LDrawContainer;
@class LDrawDirective;
@class LDrawDirectiveMove;
@class LDrawDrawableElement;
@class LDrawFile;
@class LDrawFileOutlineView;
@class LDrawView;
@class LDrawModel;
@class LDrawMPDModel;
@class LDrawOriginPartUpdate;
@class LDrawPart;
@class LDrawStep;
@class LDrawStepCalloutPath;
@class LDrawStepPartListPageAnchor;
@class LDrawStepPartListPageFitter;
@class PartBrowserDataSource;
@class PartReplacementMenu;
@class PartsLimitController;
@class StepPartListController;

NS_ASSUME_NONNULL_BEGIN


////////////////////////////////////////////////////////////////////////////////
//
// class LDrawDocument
//
////////////////////////////////////////////////////////////////////////////////
@interface LDrawDocument : NSDocument <ViewportArrangerDelegate, NSToolbarItemValidation>
{
	__weak IBOutlet DocumentToolbarController	*toolbarController;
	__weak IBOutlet NSObjectController			*bindingsController;

	// Window satellites
	__weak IBOutlet PartBrowserDataSource		*partsBrowser;

	// Scope bar
	__weak IBOutlet NSButton					*viewAllButton;
	__weak IBOutlet NSButton					*viewStepsButton;
	__weak IBOutlet NSTextField					*viewLabel;
	__weak IBOutlet NSTextField					*arrangeScopeLabel;
	__weak IBOutlet NSSwitch					*lpubPageSwitch;
	__weak IBOutlet NSTextField					*lpubPageLabel;
	__weak IBOutlet NSButton					*arrangeButton;
	__weak IBOutlet NSPopUpButton				*arrangeScopePopUp;
	__weak IBOutlet NSPopUpButton				*arrangeResetPopUp;
	__weak IBOutlet NSView						*arrangeFieldsContainer;
	__weak IBOutlet NSPopUpButton				*arrangeNamedViewPopUp;
	__weak IBOutlet NSTextField					*arrangeSizeLabel;
	__weak IBOutlet NSTextField					*arrangeOffsetLabel;
	__weak IBOutlet NSButton					*arrangePreviousStepCheckbox;
	__weak IBOutlet NSButton					*arrangeCancelButton;
	__weak IBOutlet NSButton					*arrangeDoneButton;
	__weak IBOutlet NSTextField					*arrangeRotationXField;
	__weak IBOutlet NSTextField					*arrangeRotationYField;
	__weak IBOutlet NSTextField					*arrangeRotationZField;
	__weak IBOutlet NSTextField					*arrangeScaleField;
	__weak IBOutlet NSTextField					*arrangeOffsetXField;
	__weak IBOutlet NSTextField					*arrangeOffsetYField;
	__weak IBOutlet NSPopUpButton				*submodelPopUpMenu;
	__weak IBOutlet NSView						*scopeStepControlsContainer;
	__weak IBOutlet NSTextField					*stepField;
	__weak IBOutlet NSSegmentedControl			*stepNavigator;

	// Window contents
	__weak IBOutlet ExtendedSplitView			*fileContentsSplitView;
	__weak IBOutlet LDrawFileOutlineView		*fileContentsOutline;
	__weak IBOutlet NSPopUpButton				*addReferenceButton;

	// LDraw graphic view
	__weak IBOutlet ViewportArranger			*viewportArranger;
	__weak IBOutlet NSTextField					*coordinateLabelX;
	__weak IBOutlet NSTextField					*coordinateLabelY;
	__weak IBOutlet NSTextField					*coordinateLabelZ;
	__weak IBOutlet NSTextField					*coordinateFieldX;
	__weak IBOutlet NSTextField					*coordinateFieldY;
	__weak IBOutlet NSTextField					*coordinateFieldZ;

	@private
		LDrawView			*mostRecentLDrawView; 	//file graphic view which most recently had focus. Weak link.
		__weak LDrawView *pageFitViewport;			// viewport whose size the page is kept against. Weak link.
		StepPartListController *stepPartListController;	// owns the parts list overlay, or nil until one is wanted
		PartsLimitController *partsLimitController;	// the Parts menu in the scope bar, and the check of the model
		PartReplacementMenu *partReplacementMenu;	// the Replace With menus; use -partReplacementMenu
		LDrawStepPartListPageAnchor *pageAnchor;	// the model point the page is pinned to
		LDrawStepPartListPageFitter *pageFitter;	// fits the page to pageFitViewport, and keeps the size it fitted
		LDrawStepCalloutPath *calloutPath;			// the steps left through callouts, to lead back to
		BOOL				isFollowingCallout;		// the active model is being changed along that path
		BOOL				isHoldingPageForModel;	// a change of model is under way that will put the page back
		LDrawFile			*documentContents;
		LDrawPart			*lastSelectedPart; 		//the part in the file which was most recently selected in the
													//contents. (retained)
		NSArray				*selectedDirectives; 	//mirrors the selection of the file contents outline.
		NSArray				*selectedDirectivesBeforeCopyDrag;
		LDrawGridSpacingMode gridMode;
		LDrawGridOrientationMode gridOrientation;
		NSArray				*markedSelection;		// if we are mid-marquee selection, this is an array of the
													// previously selected directives before drag started
		BOOL				usedLPubScale;			// last seen state of the LPub3D page preference, to catch it being
													// switched on
		Tuple3				stepViewingAngle;		// the angle the step on display was last turned to
		NSInteger			arrangeScope;			// the steps arranging writes for, an LDrawStepAssemblyScope
		NSUndoManager		*arrangeUndoManager;	// the window's while arranging: its one action cancels
		CGFloat				arrangeBarWidth;		// the scope bar's width the arranging controls fit
}

// Accessors
- (LDrawFile *) documentContents;
- (PartsLimitController *) partsLimitController;
- (PartReplacementMenu *) partReplacementMenu;
- (nullable NSWindow *)foremostWindow;
- (LDrawGridSpacingMode) gridSpacingMode;
- (LDrawGridOrientationMode) gridOrientationMode;
- (Tuple3) viewingAngle;

- (void) setActiveModel:(LDrawMPDModel *)newActiveModel;
- (void) setCurrentStep:(NSInteger)requestedStep;
- (void) setDocumentContents:(LDrawFile *)newContents;
- (void) setGridSpacingMode:(LDrawGridSpacingMode)newMode;
- (void) setGridOrientationMode:(LDrawGridOrientationMode)newMode;
- (void) setLastSelectedPart:(nullable LDrawPart *)newPart;
- (void) setMostRecentLDrawView:(LDrawView *)viewIn;
- (void) setStepDisplay:(BOOL)showStepsFlag;

// Activities
- (void) moveSelectionBy:(Vector3) movementVector;
- (void) nudgeSelectionBy:(Vector3) nudgeVector;
- (void) rotateSelectionAround:(Vector3)rotationAxis extraFine:(BOOL)extraFine aroundOrigin:(BOOL)aroundOrigin;
- (void) rotateSelection:(Tuple3)rotation mode:(LDrawRotationMode)mode fixedCenter:(nullable Point3 *)fixedCenter;
- (void) selectDirective:(nullable LDrawDirective *)directiveToSelect byExtendingSelection:(BOOL)shouldExtend;
- (void) selectDirectives:(NSArray *)directivesToSelect;
- (void) setSelectionToHidden:(BOOL)hideFlag;
- (CGFloat) zoomPercentage;
- (void) setZoomPercentage:(CGFloat)newPercentage;
- (void) showStepOfSelection;

// Actions
- (void) changeLDrawColor:(nullable id)sender;
- (void) insertLDrawPart:(nullable id)sender;
- (void) panelMoveParts:(nullable id)sender;
- (void) panelRotateParts:(nullable id)sender;

// - miscellaneous
- (void) doMissingModelnameExtensionCheck:(nullable id)sender;
- (void) doMissingPiecesCheck:(nullable id)sender;
- (void) doMovedPiecesCheck:(nullable id)sender;

// - Scope bar
- (IBAction) viewAll:(nullable id)sender;
- (IBAction) viewSteps:(nullable id)sender;
- (IBAction) lpubPageSwitchClicked:(nullable id)sender;
- (IBAction) arrangeAssembly:(nullable id)sender;
- (IBAction) arrangeDoneClicked:(nullable id)sender;
- (IBAction) arrangeCancelClicked:(nullable id)sender;
- (IBAction) arrangeScopeChosen:(nullable id)sender;
- (IBAction) arrangeResetChosen:(nullable id)sender;
- (IBAction) arrangeFieldChanged:(nullable id)sender;
- (IBAction) arrangePreviousStepClicked:(nullable id)sender;
- (IBAction) arrangeNamedViewChosen:(nullable id)sender;
- (IBAction) stepFieldChanged:(nullable id)sender;
- (IBAction) stepNavigatorClicked:(nullable id)sender;

// - File menu
- (IBAction) exportSteps:(nullable id)sender;
- (IBAction) revealInFinder:(nullable id)sender;

// - Edit menu
- (IBAction) copy:(nullable id)sender;
- (IBAction) paste:(nullable id)sender;
- (IBAction) delete:(nullable id)sender;
- (IBAction) selectPartsWithLimitProblems:(nullable id)sender;
- (IBAction) duplicate:(nullable id)sender;
- (IBAction) splitStep:(nullable id)sender;
- (IBAction) splitModel:(nullable id)sender;
- (IBAction) convertSelectionToCallout:(nullable id)sender;
- (IBAction) convertCalloutToParts:(nullable id)sender;
- (IBAction) orderFrontRotationPanel:(nullable id)sender;
- (IBAction) quickRotateClicked:(nullable id)sender;
- (IBAction) quickRotateFineClicked:(nullable id)sender;
- (IBAction) quickRotateAroundOriginClicked:(nullable id)sender;
- (IBAction) quickRotateFineAroundOriginClicked:(nullable id)sender;
- (IBAction) randomizeLDrawColors:(nullable id)sender;
- (IBAction) find:(nullable id)sender;
- (IBAction) changeOrigin:(nullable id)sender;

// - Tools menu
- (IBAction) showInspector:(nullable id)sender;
- (IBAction) toggleFileContents:(nullable id)sender;
- (IBAction) gridGranularityMenuChanged:(nullable id)sender;
- (IBAction) gridOrientationModeChanged:(nullable id)sender;
- (IBAction) showDimensions:(nullable id)sender;
- (IBAction) showPieceCount:(nullable id)sender;

// - View menu
- (IBAction) zoomActual:(nullable id)sender;
- (IBAction) zoomIn:(nullable id)sender;
- (IBAction) zoomOut:(nullable id)sender;
- (IBAction) zoomToFit:(nullable id)sender;
- (IBAction) toggleStepDisplay:(nullable id)sender;
- (IBAction) advanceOneStep:(nullable id)sender;
- (IBAction) backOneStep:(nullable id)sender;
- (IBAction) useSelectionForRotationCenter:(nullable id)sender;
- (IBAction) clearRotationCenter:(nullable id)sender;

// - Piece menu
- (IBAction) showParts:(nullable id)sender;
- (IBAction) hideParts:(nullable id)sender;
- (IBAction) showAllParts:(nullable id)sender;
- (IBAction) gotoModel:(nullable id)sender;
- (IBAction) compareWithLibrary:(nullable id)sender;
- (IBAction) snapSelectionToGrid:(nullable id)sender;
- (IBAction) snapSelectionToGridX:(nullable id)sender;
- (IBAction) snapSelectionToGridY:(nullable id)sender;
- (IBAction) snapSelectionToGridZ:(nullable id)sender;
- (IBAction) mirroredSelectionByX:(nullable id)sender;
- (IBAction) setGroup:(nullable id)sender;

// - Models menu
- (IBAction) addModelClicked:(nullable id)sender;
- (IBAction) addStepClicked:(nullable id)sender;
- (IBAction) addPartClicked:(nullable id)sender;
- (void) addSubmodelReferenceClicked:(nullable id)sender;
- (IBAction) addLineClicked:(nullable id)sender;
- (IBAction) addTriangleClicked:(nullable id)sender;
- (IBAction) addQuadrilateralClicked:(nullable id)sender;
- (IBAction) addConditionalClicked:(nullable id)sender;
- (IBAction) addCommentClicked:(nullable id)sender;
- (IBAction) addRawCommandClicked:(nullable id)sender;
- (IBAction) addRelatedPartClicked:(nullable id)sender;
- (IBAction) centerModel:(nullable id)sender;
- (void) modelSelected:(nullable id)sender;

// Undoable Activities
- (void) addDirective:(LDrawDirective *)newDirective toParent:(LDrawContainer * )parent;
- (void) addDirective:(LDrawDirective *)newDirective toParent:(LDrawContainer * )parent atIndex:(NSInteger)index;
- (void) deleteDirective:(LDrawDirective *)doomedDirective;
- (BOOL) replaceDirective:(LDrawDirective *)oldDirective withDirective:(LDrawDirective *)newDirective;
- (void) moveDirective:(LDrawDrawableElement *)object inDirection:(Vector3)moveVector;
- (void) applyMoves:(NSArray<LDrawDirectiveMove *> *)moves actionName:(NSString *)actionName;
- (void) applyPartUpdates:(NSArray<LDrawOriginPartUpdate *> *)updates actionName:(NSString *)actionName;
- (void) preserveDirectiveState:(LDrawDirective *)directive;
- (void) replaceParts:(NSArray<LDrawPart *> *)parts
		withPartNamed:(NSString *)partName
				color:(nullable LDrawColor *)color;
- (void) rotatePart:(LDrawPart *)part byDegrees:(Tuple3)rotationDegrees aroundPoint:(Point3)rotationCenter;
- (void) setElement:(LDrawDrawableElement *)element toHidden:(BOOL)hideFlag;
- (void) setObject:(LDrawDirective <LDrawColorable>* )object toColor:(LDrawColor *)newColor;
- (void) setTransformation:(TransformComponents)newComponents forPart:(LDrawPart *)part;

//Notifications
- (void)partChanged:(NSNotification *)notification;
- (void)docChanged:(NSNotification *)notification;
- (void)stepChanged:(NSNotification *)notification;
- (void)syntaxColorChanged:(NSNotification *)notification;
- (void)groupSuppressionChanged:(NSNotification *)notification;
- (void)stepGhostingChanged:(NSNotification *)notification;
- (void)ghostAlphaChanged:(NSNotification *)notification;

//Menus
- (void) addModelsToMenus;
- (void) clearModelMenus;
- (void) buildRelatedPartsMenus;

// Viewport Management
- (void) connectLDrawView:(LDrawView *)view;
- (nullable LDrawView *) main3DViewport;
- (void) updateViewportAutosaveNamesAndRestore:(BOOL)shouldRestore;

// Utilities
- (void) addModel:(LDrawMPDModel *)newModel atIndex:(NSInteger)insertAtIndex preventNameCollisions:(BOOL)renameModels;
- (void) addStep:(LDrawStep *)newStep parent:(nullable LDrawMPDModel*)selectedModel index:(NSInteger)insertAtIndex;
- (void) addPartNamed:(nullable NSString *)partName;
- (void) addPartNamed:(nullable NSString *)partName color:(nullable LDrawColor *)color;
- (void) addStepComponent:(LDrawDirective *)newDirective
				   parent:(nullable LDrawContainer*)parent
					index:(NSInteger)insertAtIndex;

- (BOOL) canDeleteDirective:(LDrawDirective *)directive displayErrors:(BOOL)errorFlag;
- (NSAttributedString *) formatDirective:(LDrawDirective *)item withStringRepresentation:(NSString *)representation;
- (void) loadDataIntoDocumentUI;
- (nullable LDrawContainer *) selectedContainer;
- (NSArray *) selectedObjects;
- (nullable LDrawMPDModel *) selectedModel;
- (nullable LDrawStep *) selectedStep;
- (nullable LDrawDirective *) selectedStepComponent;
- (nullable LDrawPart *) selectedPart;
- (void) updateInspector;
- (void) updateViewingAngleToMatchStep;
- (void) writeDirectives:(NSArray *)directives toPasteboard:(NSPasteboard *)pasteboard;

- (void) flushDocChangesAndSelect:(NSArray*)directives;

@end


@interface LDrawDocument (SharedGPUContext)
/// Bracket an undoable edit with the shared OpenGL context lock, or run immediately on Metal.
- (void)lockContextAndExecute:(void (NS_NOESCAPE ^)(void))block;
@end

NS_ASSUME_NONNULL_END

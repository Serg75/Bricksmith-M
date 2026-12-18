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
- (NSWindow *)foremostWindow;
- (LDrawGridSpacingMode) gridSpacingMode;
- (LDrawGridOrientationMode) gridOrientationMode;
- (Tuple3) viewingAngle;

- (void) setActiveModel:(LDrawMPDModel *)newActiveModel;
- (void) setCurrentStep:(NSInteger)requestedStep;
- (void) setDocumentContents:(LDrawFile *)newContents;
- (void) setGridSpacingMode:(LDrawGridSpacingMode)newMode;
- (void) setGridOrientationMode:(LDrawGridOrientationMode)newMode;
- (void) setLastSelectedPart:(LDrawPart *)newPart;
- (void) setMostRecentLDrawView:(LDrawView *)viewIn;
- (void) setStepDisplay:(BOOL)showStepsFlag;

// Activities
- (void) moveSelectionBy:(Vector3) movementVector;
- (void) nudgeSelectionBy:(Vector3) nudgeVector;
- (void) rotateSelectionAround:(Vector3)rotationAxis extraFine:(BOOL)extraFine aroundOrigin:(BOOL)aroundOrigin;
- (void) rotateSelection:(Tuple3)rotation mode:(LDrawRotationMode)mode fixedCenter:(Point3 *)fixedCenter;
- (void) selectDirective:(LDrawDirective *)directiveToSelect byExtendingSelection:(BOOL)shouldExtend;
- (void) selectDirectives:(NSArray *)directivesToSelect;
- (void) setSelectionToHidden:(BOOL)hideFlag;
- (CGFloat) zoomPercentage;
- (void) setZoomPercentage:(CGFloat)newPercentage;
- (void) showStepOfSelection;

// Actions
- (void) changeLDrawColor:(id)sender;
- (void) insertLDrawPart:(id)sender;
- (void) panelMoveParts:(id)sender;
- (void) panelRotateParts:(id)sender;

// - miscellaneous
- (void) doMissingModelnameExtensionCheck:(id)sender;
- (void) doMissingPiecesCheck:(id)sender;
- (void) doMovedPiecesCheck:(id)sender;

// - Scope bar
- (IBAction) viewAll:(id)sender;
- (IBAction) viewSteps:(id)sender;
- (IBAction) lpubPageSwitchClicked:(id)sender;
- (IBAction) arrangeAssembly:(id)sender;
- (IBAction) arrangeDoneClicked:(id)sender;
- (IBAction) arrangeCancelClicked:(id)sender;
- (IBAction) arrangeScopeChosen:(id)sender;
- (IBAction) arrangeResetChosen:(id)sender;
- (IBAction) arrangeFieldChanged:(id)sender;
- (IBAction) arrangePreviousStepClicked:(id)sender;
- (IBAction) arrangeNamedViewChosen:(id)sender;
- (IBAction) stepFieldChanged:(id)sender;
- (IBAction) stepNavigatorClicked:(id)sender;

// - File menu
- (IBAction) exportSteps:(id)sender;
- (IBAction) revealInFinder:(id)sender;

// - Edit menu
- (IBAction) copy:(id)sender;
- (IBAction) paste:(id)sender;
- (IBAction) delete:(id)sender;
- (IBAction) selectPartsWithLimitProblems:(id)sender;
- (IBAction) duplicate:(id)sender;
- (IBAction) splitStep:(id)sender;
- (IBAction) splitModel:(id)sender;
- (IBAction) convertSelectionToCallout:(id)sender;
- (IBAction) convertCalloutToParts:(id)sender;
- (IBAction) orderFrontRotationPanel:(id)sender;
- (IBAction) quickRotateClicked:(id)sender;
- (IBAction) quickRotateFineClicked:(id)sender;
- (IBAction) quickRotateAroundOriginClicked:(id)sender;
- (IBAction) quickRotateFineAroundOriginClicked:(id)sender;
- (IBAction) randomizeLDrawColors:(id)sender;
- (IBAction) find:(id)sender;
- (IBAction) changeOrigin:(id)sender;

// - Tools menu
- (IBAction) showInspector:(id)sender;
- (IBAction) toggleFileContents:(id)sender;
- (IBAction) gridGranularityMenuChanged:(id)sender;
- (IBAction) gridOrientationModeChanged:(id)sender;
- (IBAction) showDimensions:(id)sender;
- (IBAction) showPieceCount:(id)sender;

// - View menu
- (IBAction) zoomActual:(id)sender;
- (IBAction) zoomIn:(id)sender;
- (IBAction) zoomOut:(id)sender;
- (IBAction) zoomToFit:(id)sender;
- (IBAction) toggleStepDisplay:(id)sender;
- (IBAction) advanceOneStep:(id)sender;
- (IBAction) backOneStep:(id)sender;
- (IBAction) useSelectionForRotationCenter:(id)sender;
- (IBAction) clearRotationCenter:(id)sender;

// - Piece menu
- (IBAction) showParts:(id)sender;
- (IBAction) hideParts:(id)sender;
- (IBAction) showAllParts:(id)sender;
- (IBAction) gotoModel:(id)sender;
- (IBAction) compareWithLibrary:(id)sender;
- (IBAction) snapSelectionToGrid:(id)sender;
- (IBAction) snapSelectionToGridX:(id)sender;
- (IBAction) snapSelectionToGridY:(id)sender;
- (IBAction) snapSelectionToGridZ:(id)sender;
- (IBAction) mirroredSelectionByX:(id)sender;
- (IBAction) setGroup:(id)sender;

// - Models menu
- (IBAction) addModelClicked:(id)sender;
- (IBAction) addStepClicked:(id)sender;
- (IBAction) addPartClicked:(id)sender;
- (void) addSubmodelReferenceClicked:(id)sender;
- (IBAction) addLineClicked:(id)sender;
- (IBAction) addTriangleClicked:(id)sender;
- (IBAction) addQuadrilateralClicked:(id)sender;
- (IBAction) addConditionalClicked:(id)sender;
- (IBAction) addCommentClicked:(id)sender;
- (IBAction) addRawCommandClicked:(id)sender;
- (IBAction) addRelatedPartClicked:(id)sender;
- (IBAction) centerModel:(id)sender;
- (void) modelSelected:(id)sender;

// Undoable Activities
- (void) addDirective:(LDrawDirective *)newDirective toParent:(LDrawContainer * )parent;
- (void) addDirective:(LDrawDirective *)newDirective toParent:(LDrawContainer * )parent atIndex:(NSInteger)index;
- (void) deleteDirective:(LDrawDirective *)doomedDirective;
- (BOOL) replaceDirective:(LDrawDirective *)oldDirective withDirective:(LDrawDirective *)newDirective;
- (void) moveDirective:(LDrawDrawableElement *)object inDirection:(Vector3)moveVector;
- (void) applyMoves:(NSArray<LDrawDirectiveMove *> *)moves actionName:(NSString *)actionName;
- (void) applyPartUpdates:(NSArray<LDrawOriginPartUpdate *> *)updates actionName:(NSString *)actionName;
- (void) preserveDirectiveState:(LDrawDirective *)directive;
- (void) replaceParts:(NSArray<LDrawPart *> *)parts withPartNamed:(NSString *)partName color:(LDrawColor *)color;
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
- (LDrawView *) main3DViewport;
- (void) updateViewportAutosaveNamesAndRestore:(BOOL)shouldRestore;

// Utilities
- (void) addModel:(LDrawMPDModel *)newModel atIndex:(NSInteger)insertAtIndex preventNameCollisions:(BOOL)renameModels;
- (void) addStep:(LDrawStep *)newStep parent:(LDrawMPDModel*)selectedModel index:(NSInteger)insertAtIndex;
- (void) addPartNamed:(NSString *)partName;
- (void) addPartNamed:(NSString *)partName color:(LDrawColor *)color;
- (void) addStepComponent:(LDrawDirective *)newDirective parent:(LDrawContainer*)parent index:(NSInteger)insertAtIndex;

- (BOOL) canDeleteDirective:(LDrawDirective *)directive displayErrors:(BOOL)errorFlag;
- (NSAttributedString *) formatDirective:(LDrawDirective *)item withStringRepresentation:(NSString *)representation;
- (void) loadDataIntoDocumentUI;
- (LDrawContainer *) selectedContainer;
- (NSArray *) selectedObjects;
- (LDrawMPDModel *) selectedModel;
- (LDrawStep *) selectedStep;
- (LDrawDirective *) selectedStepComponent;
- (LDrawPart *) selectedPart;
- (void) updateInspector;
- (void) updateViewingAngleToMatchStep;
- (void) writeDirectives:(NSArray *)directives toPasteboard:(NSPasteboard *)pasteboard;

- (void) flushDocChangesAndSelect:(NSArray*)directives;

@end


@interface LDrawDocument (SharedGPUContext)
/// Bracket an undoable edit with the shared OpenGL context lock, or run immediately on Metal.
- (void)lockContextAndExecute:(void (NS_NOESCAPE ^)(void))block;
@end

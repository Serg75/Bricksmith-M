//==============================================================================
//
// File:		LDrawDocument+ToolsMenu.m
//
// Purpose:		The Tools menu's actions: the inspector, the file contents, the
//				grid, and the dimensions and piece count panels.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+ToolsMenu.h"

#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawFeatures/LDrawGrid.h>

#import "DimensionsPanel.h"
#import "ExtendedSplitView.h"
#import "LDrawApplication.h"
#import "Inspector.h"
#import "LDrawDocument+Arranging.h"
#import "LDrawDocument+EditMenu.h"
#import "LDrawDocument+LPubPage.h"
#import "LDrawDocument+ModelsMenu.h"
#import "LDrawDocument+PieceMenu.h"
#import "LDrawDocument+StepPartList.h"
#import "LDrawDocument+ViewMenu.h"
#import "LDrawDocument+Viewports.h"
#import "LDrawDocumentInternal.h"
#import "PartsLimitController.h"
#import "PieceCountPanel.h"


@implementation LDrawDocument (ToolsMenu)

//========== showInspector: ====================================================
//
// Purpose:		Opens the inspector window. It may have something in it; it may
//				not. That's up to the document.
//
//				I presume this method will take precedence over the one in
//				LDrawApplication when a document is opened. This is not
//				necessarily a good thing, but oh well.
//
//==============================================================================
- (IBAction) showInspector:(id)sender
{
	[[LDrawApplication sharedInspector] show:sender];

}//end showInspector:


//========== toggleFileContents: ===============================================
//
// Purpose:		Either open or close the file contents outline.
//
// Notes:		Now that the file contents is part of the main window, this has
//				gotten quite a bit more complicated.
//
//==============================================================================
- (IBAction) toggleFileContents:(id)sender
{
	NSView	*firstSubview	= [self->fileContentsSplitView subviews][0];
	CGFloat	maxPosition		= 0.0;

	// We collapse or un-collapse the split view.
	if([self->fileContentsSplitView isSubviewCollapsed:firstSubview])
	{
		// Un-collapse the view
		maxPosition = [[self->fileContentsSplitView delegate] splitView:self->fileContentsSplitView
												 constrainMinCoordinate:0.0
															ofSubviewAt:0];

		[self->fileContentsSplitView setPosition:maxPosition ofDividerAtIndex:0];
	}
	else
	{
		// Collapse the view
		[self->fileContentsSplitView setPosition:0.0 ofDividerAtIndex:0];
	}

}//end toggleFileContents:


//========== gridGranularityMenuChanged: =======================================
//
// Purpose:		We just used the menubar to change the granularity of the grid.
//				This is rather irritating because we need to manage the other
//				visual indicators of the selection:
//				1) the checkmark in the menu itself
//				2) the selection in the toolbar's grid widget.
//				The menu we will handle in -validateMenuItem:.
//				The toolbar is trickier.
//
//==============================================================================
- (IBAction) gridGranularityMenuChanged:(id)sender
{
	LDrawGridSpacingMode newGridMode = LDrawGridModeFine;

	if([LDrawGrid gridSpacingMode:&newGridMode forMenuTag:[sender tag]] == NO)
		return;

	[self setGridSpacingMode:newGridMode];

}//end gridGranularityMenuChanged:


//========== gridOrientationModeChanged: =======================================
//
// Purpose:		We just used the menubar to change the orientation of the grid.
//				This is rather irritating because we need to manage the other
//				visual indicators of the selection:
//				1) the checkmark in the menu itself
//				2) the selection in the toolbar's grid widget.
//				The menu we will handle in -validateMenuItem:.
//				The toolbar is trickier.
//
//==============================================================================
- (IBAction) gridOrientationModeChanged:(id)sender
{
	LDrawGridOrientationMode newMode = LDrawGridOrientationModel;

	if([LDrawGrid gridOrientationMode:&newMode forMenuTag:[sender tag]] == NO)
		return;

	[self setGridOrientationMode:newMode];

}//end gridOrientationModeChanged:


//========== showDimensions: ===================================================
//
// Purpose:		Shows the dimensions window for this model.
//
//==============================================================================
- (IBAction) showDimensions:(id)sender
{
	DimensionsPanel *dimensions = nil;

	dimensions = [DimensionsPanel dimensionPanelForFile:[self documentContents]];

	[[self windowForSheet] beginSheet:dimensions
					completionHandler:nil];

}//end showDimensions


//========== showPieceCount: ===================================================
//
// Purpose:		Shows the dimensions window for this model.
//
//==============================================================================
- (IBAction) showPieceCount:(id)sender
{
	PieceCountPanel *pieceCount = nil;

	pieceCount = [PieceCountPanel pieceCountPanelForFile:[self documentContents]];
	[pieceCount setLimitReport:[self->partsLimitController report]];

	[[self windowForSheet] beginSheet:pieceCount
					completionHandler:nil];

}//end showPieceCount:


@end

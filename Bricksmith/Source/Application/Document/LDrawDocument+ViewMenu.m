//==============================================================================
//
// File:		LDrawDocument+ViewMenu.m
//
// Purpose:		The View menu's actions: zooming, viewing angles, stepping
//				through the steps, and the rotation center.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+ViewMenu.h"

#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawEditing/LDrawSelection.h>
#import <LDrawEditing/LDrawStructure.h>
#import <LDrawEditing/LDrawViewportDrop.h>

#import "LDrawDocument+Arranging.h"
#import "LDrawDocument+EditMenu.h"
#import "LDrawDocument+LPubPage.h"
#import "LDrawDocument+ModelsMenu.h"
#import "LDrawDocument+PieceMenu.h"
#import "LDrawDocument+StepPartList.h"
#import "LDrawDocument+ToolsMenu.h"
#import "LDrawDocument+Viewports.h"
#import "LDrawDocumentInternal.h"
#import "LDrawView.h"


@implementation LDrawDocument (ViewMenu)

//========== zoomActual: =======================================================
//
// Purpose:		Zoom to 100%. On LPub3D's page that shows the page at the size
//				it prints.
//
//==============================================================================
- (IBAction) zoomActual:(id)sender
{
	[self setZoomPercentage:100];

}//end zoomActual:


//========== zoomIn: ===========================================================
//
// Purpose:		Enlarge the scale of the current LDraw view.
//
//==============================================================================
- (IBAction) zoomIn:(id)sender
{
	[mostRecentLDrawView zoomIn:sender];

}//end zoomIn:


//========== zoomOut: ==========================================================
//
// Purpose:		Shrink the scale of the current LDraw view.
//
//==============================================================================
- (IBAction) zoomOut:(id)sender
{
	[mostRecentLDrawView zoomOut:sender];

}//end zoomOut:


//========== zoomToFit: ========================================================
//
// Purpose:		Fit the current LDraw view's contents on screen.
//
// Notes:		Here so the command still works when the viewport does not have
//				the focus.
//
//==============================================================================
- (IBAction) zoomToFit:(id)sender
{
	[mostRecentLDrawView zoomToFit:sender];

}//end zoomToFit:


//========== viewOrientationSelected: ==========================================
//
// Purpose:		The user has chosen a new viewing angle from a menu.
//				sender is the menu item, whose tag is the viewing angle. We'll
//				just pass this off to the appropriate view.
//
// Note:		This method will get skipped entirely if an LDrawView is the
//				first responder; the message will instead go directly there
//				because this method has the same name as the one in LDrawView.
//
//==============================================================================
- (IBAction) viewOrientationSelected:(id)sender
{
	[self->mostRecentLDrawView viewOrientationSelected:sender];

}//end viewOrientationSelected:


//========== toggleStepDisplay: ================================================
//
// Purpose:		Turns step display (like Lego instructions) on or off for the
//				active model.
//
//==============================================================================
- (IBAction) toggleStepDisplay:(id)sender
{
	LDrawMPDModel	*activeModel	= [[self documentContents] activeModel];
	BOOL			 stepDisplay	= [activeModel stepDisplay];

	if(stepDisplay == NO) //was off; so turn it on.
		[self setStepDisplay:YES];
	else //on; turn it off now
		[self setStepDisplay:NO];

}//end toggleStepDisplay:


//========== advanceOneStep: ===================================================
//
// Purpose:		Moves the step display forward one step.
//
//==============================================================================
- (IBAction) advanceOneStep:(id)sender
{
	LDrawMPDModel   *activeModel    = [[self documentContents] activeModel];
	NSInteger       currentStep     = [activeModel maximumStepIndexForStepDisplay];
	NSInteger       numberSteps     = [[activeModel steps] count];

	[self setCurrentStep:[LDrawStructure wrappedStepIndex:currentStep
												  byDelta:1
												stepCount:numberSteps]];

}//end advanceOneStep:


//========== backOneStep: ======================================================
//
// Purpose:		Displays the previous step.
//
//==============================================================================
- (IBAction) backOneStep:(id)sender
{
	LDrawMPDModel   *activeModel    = [[self documentContents] activeModel];
	NSInteger       currentStep     = [activeModel maximumStepIndexForStepDisplay];
	NSInteger       numberSteps     = [[activeModel steps] count];

	[self setCurrentStep:[LDrawStructure wrappedStepIndex:currentStep
												  byDelta:-1
												stepCount:numberSteps]];

}//end backOneStep:


//========== useSelectionForRotationCenter: ====================================
//
// Purpose:		Defines the model's rotation center.
//
//==============================================================================
- (IBAction) useSelectionForRotationCenter:(id)sender
{
	NSArray *selectedDrawables = [LDrawViewportDrop drawableDirectivesInSelection:self->selectedDirectives];
	Point3   center            = [LDrawSelection rotationCenterFromFirstDrawable:selectedDrawables];

	[[self->documentContents activeModel] setRotationCenter:center];

}//end useSelectionForRotationCenter:


//========== clearRotationCenter: ==============================================
//
// Purpose:		Resets rotation center to the origin.
//
//==============================================================================
- (IBAction) clearRotationCenter:(id)sender
{
	[[self->documentContents activeModel] setRotationCenter:ZeroPoint3];

}//end clearRotationCenter:


@end

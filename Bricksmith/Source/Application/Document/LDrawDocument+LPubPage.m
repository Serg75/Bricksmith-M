//==============================================================================
//
// File:		LDrawDocument+LPubPage.m
//
// Purpose:		The document on LPub3D's page: fitting the page in a viewport,
//				holding it in place through a change, and the camera and angle
//				the page asks for.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+LPubPage.h"

#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawUtilities.h>
#import <LDrawEditing/LDrawViewportPolicy.h>
#import <LDrawFeatures/LDrawStepPartListPageAnchor.h>
#import <LDrawFeatures/LDrawStepPartListPageFitter.h>
#import <LDrawFeatures/LDrawStepPartListPolicy.h>

#import "LDrawDocument+Arranging.h"
#import "LDrawDocument+StepPartList.h"
#import "LDrawDocument+Viewports.h"
#import "LDrawDocumentInternal.h"


@implementation LDrawDocument (LPubPage)

//========== drawsLPubPageInViewport: =========================================
//
// Purpose:		Whether this viewport is showing the document on its page.
//
// Notes:		The parts list overlay draws the page, so only the viewport it is
//				on can show one. The overlay stays for the page on a step that
//				hides its list.
//
//==============================================================================
- (BOOL) drawsLPubPageInViewport:(LDrawView *)view
{
	return view != nil
		&& view == self->pageFitViewport
		&& [LDrawStepPartListPolicy drawsPageInModel:[[self documentContents] activeModel]];

}//end drawsLPubPageInViewport:


//========== pointsPerPageInchInViewport: ======================================
//
// Purpose:		How many points an inch of LPub3D's page covers in a viewport,
//				or 0 when the page is not drawn there. While arranging it is
//				the inch the page is held at.
//
//==============================================================================
- (double) pointsPerPageInchInViewport:(LDrawView *)viewport
{
	LDrawMPDModel *activeModel = [[self documentContents] activeModel];

	if([self isArrangingInViewport:viewport])
		return [self->stepPartListController arrangedPointsPerPageInch];

	if([self drawsLPubPageInViewport:viewport] == NO)
		return 0.0;

	return [self->pageFitter pointsPerPageInchOfModel:activeModel inView:viewport];

}//end pointsPerPageInchInViewport:


//========== fitLPubPageInViewport:keepingMagnification: =======================
//
// Purpose:		Fits the whole page in the viewport, with the page's middle in
//				the viewport's.
//
// Notes:		Keeping the magnification is for a resize: everything stays
//				where it was on the page.
//
//==============================================================================
- (void) fitLPubPageInViewport:(LDrawView *)viewport keepingMagnification:(BOOL)keepsMagnification
{
	if(viewport == nil)
		return;

	// While arranging the page is fitted as it is arranged, so nothing that
	// was arranged changes.
	if([self isArrangingInViewport:viewport] && keepsMagnification == NO)
	{
		[self->stepPartListController fitArrangedPage];
		[self noteZoomPercentageChanged];
		return;
	}

	// The camera's distance decides how big perspective draws the anchor.
	[self updateLPubPageCamera];

	LDrawMPDModel	*activeModel	= [[self documentContents] activeModel];
	BOOL			isFitted		= [self->pageFitter fitPageOfModel:activeModel
																inView:viewport
															  viewSize:[self visibleSizeOfViewport:viewport]
												  keepingMagnification:keepsMagnification];

	// A fit measures the model again, so the step is put in its place on the
	// page again before the page goes in the middle.
	if(isFitted && keepsMagnification == NO)
	{
		[self centerLPubPageOnStepOfModel:activeModel];
		[viewport scrollCenterToModelPoint:[self->pageAnchor pageCenterForModel:activeModel]];
	}

	// A refit after a resize grows the page and the model together.
	if(isFitted && [self isArrangingInViewport:viewport])
	{
		[self->stepPartListController holdArrangedPage];
		[self noteZoomPercentageChanged];
	}

}//end fitLPubPageInViewport:keepingMagnification:


//========== centerLPubPageOnStepOfModel: ======================================
//
// Purpose:		Puts the model's visible step in its place on the page again.
//
// Notes:		The overlay measures the step, so nothing happens while it is
//				showing another model.
//
//==============================================================================
- (void) centerLPubPageOnStepOfModel:(LDrawModel *)model
{
	if([self->stepPartListController model] == model)
		[self->stepPartListController centerPageOnStep];

}//end centerLPubPageOnStepOfModel:


//========== visibleSizeOfViewport: ============================================
//
// Purpose:		The part of the viewport on screen, as the page fitter measures
//				it.
//
//==============================================================================
- (Size2) visibleSizeOfViewport:(LDrawView *)viewport
{
	NSSize size = [viewport visibleRect].size;

	return V2MakeSize(size.width, size.height);

}//end visibleSizeOfViewport:


//========== holdLPubPageDuringChange: =========================================
//
// Purpose:		Runs a change that moves the camera or changes what the step
//				shows, then puts the step in its place on the page again and
//				shows the page where it was on screen, at the same size.
//
// Notes:		Decided by the page rules, not by whether the overlay is on, so
//				a step that hides its list is held too.
//
//==============================================================================
- (void) holdLPubPageDuringChange:(void (NS_NOESCAPE ^)(void))change
{
	[self holdLPubPageDuringChange:change pageScale:[self drawnLPubPageScale]];

}//end holdLPubPageDuringChange:


//========== holdLPubPageDuringChange:pageScale: ===============================
//
// Purpose:		The same, for a change that has already moved to another step.
//				`pageScale` is how many points an inch of the page covered
//				before the change, or 0 when the step before had no page.
//
// Notes:		Held when the page is drawn before or after the change, so
//				stepping into or out of a step without a page does not move it.
//				Its size is held when it is drawn both times.
//
//==============================================================================
- (void) holdLPubPageDuringChange:(void (NS_NOESCAPE ^)(void))change pageScale:(double)pageScale
{
	LDrawMPDModel	*activeModel	= [[self documentContents] activeModel];
	LDrawView		*viewport		= [self main3DViewport];

	if(viewport == nil || [activeModel stepDisplay] == NO)
	{
		change();
		return;
	}

	Point3	pageCenter		= [self->pageAnchor pageCenterForModel:activeModel];
	NSPoint	heldViewPoint	= [viewport viewPointForModelPoint:pageCenter];

	change();

	// The paper does not move or change size. The step is centered on it as
	// LPub3D prints it, so the model moves instead, and the zoom makes up for
	// how big the step's angle and scale draw it.
	if(pageScale > 0.0 || [LDrawStepPartListPolicy drawsPageInModel:activeModel])
	{
		// Zoom first: the step is put in its place on the page at the size
		// the page will have.
		[self showLPubPageAtScale:pageScale];
		[self centerLPubPageOnStepOfModel:activeModel];

		pageCenter = [self->pageAnchor pageCenterForModel:activeModel];
		[viewport scrollModelPoint:pageCenter toViewPoint:heldViewPoint];
	}

}//end holdLPubPageDuringChange:pageScale:


//========== drawnLPubPageScale ================================================
//
// Purpose:		How many points an inch of the page covers in the main viewport,
//				or 0 when the step on display has no page.
//
//==============================================================================
- (double) drawnLPubPageScale
{
	LDrawMPDModel	*activeModel	= [[self documentContents] activeModel];
	LDrawView		*viewport		= [self main3DViewport];

	if(viewport == nil || [LDrawStepPartListPolicy drawsPageInModel:activeModel] == NO)
		return 0.0;

	return [self->pageFitter pointsPerPageInchOfModel:activeModel inView:viewport];

}//end drawnLPubPageScale


//========== lpubPageCameraBounds ==============================================
//
// Purpose:		The box the camera stands back from: on LPub3D's page the whole
//				model, so each step is drawn with the perspective of the
//				finished model. InvalidBox elsewhere, for what is on display.
//
//==============================================================================
- (Box3) lpubPageCameraBounds
{
	LDrawMPDModel *activeModel = [[self documentContents] activeModel];

	if([LDrawStepPartListPolicy drawsPageInModel:activeModel] == NO)
		return InvalidBox;

	return [LDrawStepPartListPolicy boundsOfAllStepsInModel:activeModel];

}//end lpubPageCameraBounds


//========== updateLPubPageCamera ==============================================
//
// Purpose:		Puts the camera as far back as the page asks, after anything
//				that may have changed the box it stands back from.
//
// Notes:		Another distance draws the model at another scale beside the
//				anchor, so that scale is measured again, and the zoom keeps the
//				paper where it was and at its size.
//
//==============================================================================
- (void) updateLPubPageCamera
{
	LDrawMPDModel	*activeModel	= [[self documentContents] activeModel];
	LDrawView		*viewport		= [self main3DViewport];

	if(viewport == nil || V3EqualBoxes([self lpubPageCameraBounds], [viewport cameraBounds]))
		return;

	double	pageScale		= [self drawnLPubPageScale];
	Point3	pageCenter		= [self->pageAnchor pageCenterForModel:activeModel];
	NSPoint	heldViewPoint	= [viewport viewPointForModelPoint:pageCenter];

	[self showLPubPageAtScale:pageScale];
	[viewport scrollModelPoint:pageCenter toViewPoint:heldViewPoint];

}//end updateLPubPageCamera


//========== showLPubPageAtScale: ==============================================
//
// Purpose:		Puts the camera as far back as the page asks, measures the
//				scale beside the anchor again, and zooms so an inch of the page
//				covers `pageScale` points.
//
// Notes:		0, or a step with no page, leaves the zoom alone.
//
//==============================================================================
- (void) showLPubPageAtScale:(double)pageScale
{
	LDrawMPDModel	*activeModel	= [[self documentContents] activeModel];
	LDrawView		*viewport		= [self main3DViewport];

	[viewport setCameraBounds:[self lpubPageCameraBounds]];
	[self->pageAnchor forgetDrawnScale];

	if(pageScale > 0.0 && [LDrawStepPartListPolicy drawsPageInModel:activeModel])
		[self->pageFitter showPageOfModel:activeModel inView:viewport atPointsPerPageInch:pageScale];

}//end showLPubPageAtScale:


//========== holdLPubPageDuringModelChange: ====================================
//
// Purpose:		Runs a change that puts another model on display, then zooms
//				and scrolls so the new model's page is drawn where the old
//				one's was, at the same size.
//
// Notes:		Only when both models are drawn on a page. A change made inside
//				another one is left to the outer one, which sees the end of
//				both.
//
//==============================================================================
- (void) holdLPubPageDuringModelChange:(void (NS_NOESCAPE ^)(void))change
{
	LDrawMPDModel	*activeModel	= [[self documentContents] activeModel];
	LDrawView		*viewport		= [self main3DViewport];

	if(self->isHoldingPageForModel || [self drawsLPubPageInViewport:viewport] == NO)
	{
		change();
		return;
	}

	Point3	pageCenter	= [self->pageAnchor pageCenterForModel:activeModel];
	NSPoint	heldMiddle	= [viewport viewPointForModelPoint:pageCenter];
	double	heldScale	= [self->pageFitter pointsPerPageInchOfModel:activeModel inView:viewport];

	self->isHoldingPageForModel = YES;
	change();
	self->isHoldingPageForModel = NO;

	activeModel = [[self documentContents] activeModel];

	if([self drawsLPubPageInViewport:viewport] == NO)
		return;

	// Zoom first: the step is put in its place on the page at the size the
	// page will have.
	[self showLPubPageAtScale:heldScale];
	[self centerLPubPageOnStepOfModel:activeModel];

	pageCenter = [self->pageAnchor pageCenterForModel:activeModel];
	[viewport scrollModelPoint:pageCenter toViewPoint:heldMiddle];

	// The overlay was laid out before the camera moved.
	[self updateStepPartList];

}//end holdLPubPageDuringModelChange:


//========== updateViewingAngleToMatchStep =====================================
//
// Purpose:		Sets the viewing angle of the main viewport to the angle
//				requested by the current step for Step Display mode.
//
//==============================================================================
- (void) updateViewingAngleToMatchStep
{
	LDrawMPDModel        *activeModel        = [[self documentContents] activeModel];
	Tuple3               viewingAngle        = [LDrawStepPartListPolicy viewingAngleForVisibleStepOfModel:activeModel];
	LDrawViewOrientation viewOrientation     = [LDrawUtilities viewOrientationForAngle:viewingAngle];
	LDrawView            *affectedViewport   = [self main3DViewport];

	self->stepViewingAngle = viewingAngle;

	// Set the Viewing angle
	[affectedViewport setProjectionMode:[LDrawViewportPolicy projectionModeForViewOrientation:viewOrientation]];

	[affectedViewport setViewOrientation:viewOrientation];
	[affectedViewport setViewingAngle:viewingAngle];
	[affectedViewport setLocationMode:LDrawLocationModeModel];

}//end updateViewingAngleToMatchStep


//========== followLPubStepAngle ===============================================
//
// Purpose:		Turns the step on LPub3D's page to its angle again when that
//				angle changed: an ASSEM CAMERA_ANGLES line was edited, or the
//				page came on.
//
// Notes:		A turn the user made by hand is kept while the angle the file
//				asks for stays the same.
//
//==============================================================================
- (void) followLPubStepAngle
{
	LDrawMPDModel	*activeModel	= [[self documentContents] activeModel];
	Tuple3			 angle			= ZeroPoint3;

	if([LDrawStepPartListPolicy drawsPageInModel:activeModel] == NO)
		return;

	angle = [LDrawStepPartListPolicy viewingAngleForVisibleStepOfModel:activeModel];

	if(V3PointsWithinTolerance(angle, self->stepViewingAngle))
		return;

	[self holdLPubPageDuringChange:^{
		[self updateViewingAngleToMatchStep];
	}];

}//end followLPubStepAngle


//========== watchViewportForPageFit: ==========================================
//
// Purpose:		Keeps the page fitted to whichever viewport the overlay is on.
//
//==============================================================================
- (void) watchViewportForPageFit:(LDrawView *)viewport
{
	NSNotificationCenter *center = [NSNotificationCenter defaultCenter];

	if(viewport == self->pageFitViewport)
		return;

	if(self->pageFitViewport != nil)
		[center removeObserver:self name:NSViewFrameDidChangeNotification object:self->pageFitViewport];

	self->pageFitViewport			= viewport;
	self->pageFitter.fittedViewSize	= ZeroSize2;

	if(viewport != nil)
	{
		// The reference size for a later resize, so a saved zoom that was
		// never fitted still scales with the window.
		if([self drawsLPubPageInViewport:viewport])
			self->pageFitter.fittedViewSize = [self visibleSizeOfViewport:viewport];

		[viewport setPostsFrameChangedNotifications:YES];
		[center addObserver:self
				   selector:@selector(viewportFrameDidChange:)
					   name:NSViewFrameDidChangeNotification
					 object:viewport];
	}

}//end watchViewportForPageFit:


//========== viewportFrameDidChange: ===========================================
//
// Purpose:		The viewport changed size, so the page is fitted to the new
//				size.
//
// Notes:		Only while the document is drawn on its page. Coalesced, because
//				dragging the window's edge sends a run of these.
//
//==============================================================================
- (void) viewportFrameDidChange:(NSNotification *)notification
{
	if([self drawsLPubPageInViewport:self->pageFitViewport] == NO)
		return;

	// The first real size after the window is laid out becomes the reference,
	// and the saved zoom is left alone.
	Size2 fitted = self->pageFitter.fittedViewSize;

	if(fitted.width <= 0.0 || fitted.height <= 0.0)
	{
		self->pageFitter.fittedViewSize = [self visibleSizeOfViewport:self->pageFitViewport];
		return;
	}

	[NSObject cancelPreviousPerformRequestsWithTarget:self
											 selector:@selector(refitLPubPage)
											   object:nil];

	[self performSelector:@selector(refitLPubPage) withObject:nil afterDelay:0.0];

}//end viewportFrameDidChange:


//========== refitLPubPage =====================================================
- (void) refitLPubPage
{
	[self fitLPubPageInViewport:self->pageFitViewport keepingMagnification:YES];

}//end refitLPubPage


@end

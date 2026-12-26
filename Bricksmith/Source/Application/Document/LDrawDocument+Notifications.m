//==============================================================================
//
// File:		LDrawDocument+Notifications.m
//
// Purpose:		What the document does when the file, the part library or a
//				preference changes.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+Notifications.h"

#import <LDrawCore/LDrawDirective.h>
#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawUtilities.h>
#import <LDrawFeatures/LDrawStepPartList.h>
#import <LDrawStepRendering/LDrawStepCalloutPath.h>

#import "LDrawDocument+LPubPage.h"
#import "LDrawDocument+Menus.h"
#import "LDrawDocument+Selection.h"
#import "LDrawDocument+StepPartList.h"
#import "LDrawDocument+Viewports.h"
#import "LDrawDocumentInternal.h"
#import "LDrawFileOutlineView.h"
#import "LDrawView.h"
#import "StepPartListController.h"


@implementation LDrawDocument (Notifications)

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


@end

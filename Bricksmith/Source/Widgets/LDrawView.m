//==============================================================================
//
// File:		LDrawView.m
//
// Purpose:		This is the intermediary between the operating system (events
//				and view hierarchy) and the LDrawRenderer (responsible for all
//				platform-independent drawing logic).
//
//				Certain interactions must be handed off to an LDrawDocument in
//				order for them to effect the object being drawn.
//
//				This class also provides for a number of mouse-based viewing
//				tools triggered by hotkeys. However, we don't track them here!
//				(We want *all* LDrawViews to respond to hotkeys at once.) So
//				there is a symbiotic relationship with ToolPalette to track
//				which tool mode we're in; we get notifications when it changes.
//
//  Created by Allen Smith on 4/17/05.
//  Copyright 2005. All rights reserved.
//==============================================================================
#import "LDrawView.h"

#import <LDrawCore/LDrawColor.h>
#import <LDrawCore/LDrawDirective.h>
#import <LDrawCore/LDrawDragHandle.h>
#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawModel.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawCore/LDrawUtilities.h>
#import <LDrawCore/LDrawKeys.h>

#import <LDrawEditing/LDrawClipboard.h>
#import <LDrawEditing/LDrawSceneController.h>
#import <LDrawEditing/LDrawSelection.h>
#import <LDrawEditing/LDrawViewportPolicy.h>

#import <LDrawFeatures/LDrawGrid.h>
#import <LDrawFeatures/LDrawPreferences.h>

#import "BricksmithUtilities.h"
#import "FocusRingView.h"
#import "LDrawApplication.h"
#import "LDrawDocument.h"
#import "LDrawHostChrome.h"
#import "LDrawViewerContainer.h"
#import "OverlayViewCategory.h"
#import "UserDefaultsCategory.h"

// Macros for pref-based UI tricks.
#define USE_TURNTABLE \
	([[NSUserDefaults standardUserDefaults] integerForKey:ROTATE_MODE_KEY] == LDrawRotateStyleTurntable)
#define USE_RIGHT_SPIN \
	([[NSUserDefaults standardUserDefaults] integerForKey:RIGHT_BUTTON_BEHAVIOR_KEY] == LDrawRightButtonRotates)
#define USE_ZOOM_WHEEL \
	([[NSUserDefaults standardUserDefaults] integerForKey:MOUSE_WHEEL_BEHAVIOR_KEY] == LDrawMouseWheelZooms)


//========== NSRectToBox2 ======================================================
///
/// @abstract	Convert Cocoa rects to our internal format.
///
//==============================================================================
static Box2 NSRectToBox2(NSRect rect)
{
	return V2MakeBox(rect.origin.x, rect.origin.y, rect.size.width, rect.size.height);
}


NSString * const LDrawViewCameraDidChangeNotification = @"LDrawViewCameraDidChangeNotification";


@implementation LDrawView

#pragma mark -
#pragma mark DRAWING
#pragma mark -

//========== isFlipped =========================================================
//
// Purpose:		This lets us appear in the upper-left of scroll views rather
//				than the bottom. The view should draw just fine whether or not
//				it is flipped, though.
//
//==============================================================================
- (BOOL) isFlipped
{
	return YES;

}//end isFlipped


//========== isOpaque ==========================================================
//
// Note:		Our content completely covers this view. (This is just here as a
//				reminder; NSOpenGLViews are opaque by default.)
//
//==============================================================================
- (BOOL) isOpaque
{
	return YES;
}


#pragma mark -
#pragma mark ACCESSORS
#pragma mark -

//========== acceptsFirstResponder =============================================
//
// Purpose:		Allows us to pick up key events.
//
//==============================================================================
- (BOOL)acceptsFirstResponder
{
	return self->acceptsFirstResponder;

}//end acceptsFirstResponder


//========== LDrawColor ========================================================
//
// Purpose:		Returns the LDraw color code of the receiver.
//
//==============================================================================
-(LDrawColor *) LDrawColor
{
	[self makeCurrentContext];
	return [self->renderer LDrawColor];

}//end color


//========== LDrawDirective ====================================================
//
// Purpose:		Returns the file or model being drawn by this view.
//
//==============================================================================
- (LDrawDirective *) LDrawDirective
{
	return [self->renderer LDrawDirective];

}//end LDrawDirective


//========== nudgeVectorForMatrix: =============================================
//
// Purpose:		Returns the direction of a keyboard part nudge. The target of
//				our nudgeAction queries this method to find how to nudge the
//				selection.
//
// Notes:		the nudge is aligned to the axes of the partMatrix passed in.
//				This lets us nudge in part space; the client can pass the
//				identity matrix to disable this.
//
//==============================================================================
- (Vector3) nudgeVectorForMatrix:(Matrix4)partMatrix
{
	return [LDrawSelection nudgeVector:self->nudgeVector
							partMatrix:partMatrix
						  cameraMatrix:[self->renderer getMatrix]
						  orthographic:([self projectionMode] == LDrawProjectionModeOrthographic)
						  useTurntable:USE_TURNTABLE];

}//end nudgeVectorForMatrix:


//========== projectionMode ====================================================
//==============================================================================
- (LDrawProjectionMode) projectionMode
{
	[self makeCurrentContext];
	return [self->renderer projectionMode];

}//end projectionMode


//========== locationMode ====================================================
//==============================================================================
- (LDrawLocationMode) locationMode
{
	[self makeCurrentContext];
	return [self->renderer locationMode];

}//end locationMode


//========== viewingAngle ======================================================
//==============================================================================
- (Tuple3) viewingAngle
{
	[self makeCurrentContext];

	Tuple3	angle	= [self->renderer viewingAngle];

	return angle;

}//end viewingAngle


//========== viewOrientation ===================================================
//
// Purpose:		Returns the current camera orientation for this view.
//
//==============================================================================
- (LDrawViewOrientation) viewOrientation
{
	[self makeCurrentContext];
	return [self->renderer viewOrientation];

}//end viewOrientation


//========== zoomPercentage ====================================================
//
// Purpose:		Returns the percentage magnification being applied to the
//				receiver.
//
//==============================================================================
- (CGFloat) zoomPercentage
{
	[self makeCurrentContext];
	return [self->renderer zoomPercentage];

}//end zoomPercentage


#pragma mark -

//========== setAcceptsFirstResponder: =========================================
//
// Purpose:		Do we want to pick up key events?
//
//==============================================================================
- (void) setAcceptsFirstResponder:(BOOL)flag
{
	self->acceptsFirstResponder = flag;
}//end


//========== setAutosaveName: ==================================================
//
// Purpose:		Sets the name under which this view saves its viewing
//				configuration. Pass nil for no saving.
//
//==============================================================================
- (void) setAutosaveName:(NSString *)newName
{
	self->autosaveName = newName;

}//end setAutosaveName:


//========== setLDrawDelegate: =================================================
//
// Purpose:		Sets the object that acts as the delegate for the receiver.
//
// Notes:		This object acts in tandem with two different "delegate"
//				concepts: the delegate and the document. The delegate is
//				responsible for more high-level, general activity, as described
//				in the LDrawGLViewDelegate category. The document is an actual
//				LDrawDocument, used for the nitty-gritty manipulation of the
//				model this view supports.
//
//==============================================================================
- (void) setLDrawDelegate:(id)object
{
	// TODO: split delegate and document

	// weak link.
	self->ldrawDelegate = object;

	// Drag and Drop support. We only accept drags if we have a document to add
	// them to.
	if([self->ldrawDelegate respondsToSelector:@selector(LDrawView:acceptDrop:directives:)])
		[self registerForDraggedTypes:[LDrawClipboard viewportRegisteredDragTypes]];
	else
		[self unregisterDraggedTypes];

	if([self->ldrawDelegate respondsToSelector:@selector(LDrawView:wantsToSelectDirective:byExtendingSelection:)])
	{
		[self->renderer setAllowsEditing:YES];
	}
	else
	{
		[self->renderer setAllowsEditing:NO];
	}

}//end setLDrawDelegate:


//========== setBackAction: ====================================================
//
// Purpose:		Sets the method called on the target when a backward swipe is
//				received.
//
//==============================================================================
- (void) setBackAction:(SEL)newAction
{
	self->backAction = newAction;

}//end setBackAction:


//========== setDragEndedInOurDocument: ========================================
//
// Purpose:		When a dragging operation we initiated ends outside the
//				originating document, we need to know about it so that we can
//				tell the document to completely delete the directives it started
//				dragging. (They are merely hidden during the drag.) However,
//				each document can be represented by multiple views, so it is
//				insufficient to simply test whether the drag ended within this
//				view.
//
//				So, when a drag ends in any LDrawView, it inspects the
//				dragging source to see if it represents the same document. If it
//				does, it sends the source this message. If this message hasn't
//				been received by the time the drag ends, this view will
//				automatically instruct its document to purge the source
//				directives, since the directives were actually dragged out of
//				their document.
//
//==============================================================================
- (void) setDragEndedInOurDocument:(BOOL)flag
{
	self->dragEndedInOurDocument = flag;

}//end setDragEndedInOurDocument:


//========== setForwardAction: =================================================
//
// Purpose:		Sets the method called on the target when a forward swipe is
//				received.
//
//==============================================================================
- (void) setForwardAction:(SEL)newAction
{
	self->forwardAction = newAction;

}//end setForwardAction:


//========== setFrame: =========================================================
//
// Purpose:		Frame size is being changed.
//
//==============================================================================
- (void)setFrame:(NSRect)frameRect
{
	assert(!isnan(frameRect.origin.x));
	assert(!isnan(frameRect.origin.y));
	assert(!isnan(frameRect.size.width));
	assert(!isnan(frameRect.size.height));
	[self makeCurrentContext];
	[super setFrame:frameRect];
}


//========== setGridSpacingMode: ===============================================
//
// Purpose:		Sets the current granularity of the positioning grid being used
//				in this document.
//
//==============================================================================
- (void) setGridSpacingMode:(LDrawGridSpacingMode)newMode
{
	[self makeCurrentContext];
	[self->renderer setGridSpacing:[LDrawGrid spacingForMode:newMode
											fromUserDefaults:[NSUserDefaults standardUserDefaults]]];

}//end setGridSpacingMode:


//========== setLDrawColor: ====================================================
//
// Purpose:		Sets the base color for parts drawn by this view which have no
//				color themselves.
//
//==============================================================================
-(void) setLDrawColor:(LDrawColor *)newColor
{
	[self makeCurrentContext];
	[self->renderer setLDrawColor:newColor];

}//end setColor


//========== LDrawDirective: ===================================================
//
// Purpose:		Sets the file being drawn in this view.
//
//				We also do other housekeeping here associated with tracking the
//				model. We also automatically center the model in the view.
//
//==============================================================================
- (void) setLDrawDirective:(LDrawDirective *) newFile
{
	// We lock around the drawing context in case the current directive is being
	// drawn right now. We certainly wouldn't want to release what we're
	// drawing!
	[self lockContextAndExecute:^
	{
		[self makeCurrentContext];
		[self->renderer setLDrawDirective:newFile];

		[self setNeedsDisplay:YES];
	}];

}//end setLDrawDirective:


//========== setNeedsDisplay: ==================================================
//
// Purpose:		Request redraw. This is here for debugging to track down extra
//				draws.
//
//==============================================================================
- (void) setNeedsDisplay:(BOOL)flag
{
	[super setNeedsDisplay:flag];
}


//========== setNudgeAction: ===================================================
//
// Purpose:		Sets the action sent when the GLView wants to nudge a part.
//
//				You get the nudge vector by calling -nudgeVector within the body
//				of the action method.
//
//==============================================================================
- (void) setNudgeAction:(SEL)newAction
{
	self->nudgeAction = newAction;

}//end setNudgeAction:


//========== setProjectionMode: ================================================
//
// Purpose:		Sets the projection used when drawing the receiver:
//					- orthographic is like a Mercator map; it distorts deeper
//									objects.
//					- perspective draws deeper objects toward a vanishing point;
//									this is how humans see the world.
//
//==============================================================================
- (void) setProjectionMode:(LDrawProjectionMode)newProjectionMode
{
	[self lockContextAndExecute:^
	{
		[self makeCurrentContext];

		[self->renderer setProjectionMode:newProjectionMode];

		[self setNeedsDisplay:YES];
	}];

	[self saveConfiguration];

} //end setProjectionMode:


//========== setLocationMode: ================================================
//
// Purpose:		Sets the location mode used when drawing the receiver.
//
//==============================================================================
- (void) setLocationMode:(LDrawLocationMode)newLocationMode
{
	[self lockContextAndExecute:^
	{
		[self makeCurrentContext];

		[self->renderer setLocationMode:newLocationMode];

		[self setNeedsDisplay:YES];
	}];

	[self saveConfiguration];

} //end setLocationMode:



//========== setTarget: ========================================================
//
// Purpose:		Sets the object which is the receiver of this view's action
//				methods.
//
//==============================================================================
- (void) setTarget:(id)newTarget
{
	self->target = newTarget;

}//end setTarget:


//========== setViewOrientation: ===============================================
//
// Purpose:		Changes the camera position from which we view the model.
//				i.e., LDrawViewOrientationFront means we see the model head-on.
//
//==============================================================================
- (void) setViewOrientation:(LDrawViewOrientation)newOrientation
{
	[self makeCurrentContext];
	[self->renderer setViewOrientation:newOrientation];

	[self saveConfiguration];
	[self postCameraDidChange];

}//end setViewOrientation:


//========== setZoomPercentage: ================================================
//
// Purpose:		Enlarges (or reduces) the magnification on this view. The center
//				point of the original magnification remains the center point of
//				the new magnification. Does absolutely nothing if this view
//				isn't contained within a scroll view.
//
// Parameters:	newPercentage: new zoom; pass 100 for 100%, etc. Automatically
//				constrained to a minimum of 1%.
//
//==============================================================================
- (void) setZoomPercentage:(CGFloat) newPercentage
{
	[self makeCurrentContext];
	[self->renderer setZoomPercentage:newPercentage];

}//end setZoomPercentage


//========== setFocusRingVisible: ==============================================
///
/// @abstract	Setup the focus ring view.
///
/// @discussion	In Minifigure Generator the focus ring view prevents that window
/// 			to deinitialize correctly (macOS 14 issue). On the other hand
/// 			there is only one GLView in that window, so we don't need to
/// 			have focus ring there.
/// 			Why we have this extra method?
/// 			Bec we set view property in Interface Builder, it is visible only
///				after initialization.
///
//==============================================================================
- (void) setFocusRingVisible:(BOOL)isVisible
{
	if (!isVisible) {
		[focusRingView setFocusSource:nil];
		[self removeOverlayView:focusRingView];
	}
}


#pragma mark -
#pragma mark ACTIONS
#pragma mark -

//========== viewOrientationSelected: ==========================================
//
// Purpose:		The user has chosen a new viewing angle from a menu.
//				sender is the menu item, whose tag is the viewing angle.
//
//==============================================================================
- (IBAction) viewOrientationSelected:(id)sender
{
	LDrawViewOrientation newAngle = (LDrawViewOrientation)[sender tag];

	if(self.locksTurning)
		return;

	[self makeCurrentContext];

	[self->renderer setViewOrientation:newAngle];

	//We treat 3D as a request for perspective, but any straight-on view can
	// logically be expected to be displayed orthographically.
	[self->renderer setProjectionMode:[LDrawViewportPolicy projectionModeForViewOrientation:newAngle]];
	[self->renderer setLocationMode:[LDrawViewportPolicy locationModeForViewOrientation:newAngle]];

	[self saveConfiguration];
	[self postCameraDidChange];

}//end viewOrientationSelected:


//========== zoomIn: ===========================================================
//
// Purpose:		Enlarge the scale of the current LDraw view.
//
//==============================================================================
- (IBAction) zoomIn:(id)sender
{
	if([self delegateZoomsByFactor:2.0])
		return;

	[self makeCurrentContext];
	[self->renderer zoomIn:sender];

}//end zoomIn:


//========== zoomOut: ==========================================================
//
// Purpose:		Shrink the scale of the current LDraw view.
//
//==============================================================================
- (IBAction) zoomOut:(id)sender
{
	if([self delegateZoomsByFactor:0.5])
		return;

	[self makeCurrentContext];
	[self->renderer zoomOut:sender];

}//end zoomOut:


//========== delegateZoomsByFactor: ============================================
//
// Purpose:		Lets the delegate zoom in its own way, as a document does.
//
//==============================================================================
- (BOOL) delegateZoomsByFactor:(CGFloat)factor
{
	return [self->ldrawDelegate respondsToSelector:@selector(LDrawView:zoomByFactor:)]
		&& [self->ldrawDelegate LDrawView:self zoomByFactor:factor];

}//end delegateZoomsByFactor:


//========== zoomToFit: ========================================================
//
// Purpose:		Enlarge or shrink the zoom and scroll the model such that its
//				image perfectly fills the visible area of the view
//
//==============================================================================
- (IBAction) zoomToFit:(id)sender
{
	// Let the delegate fit in its own way. A document drawn on a printed page
	// fits the page, not the model.
	if([self->ldrawDelegate respondsToSelector:@selector(LDrawViewZoomToFit:)]
	   && [self->ldrawDelegate LDrawViewZoomToFit:self])
	{
		return;
	}

	[self lockContextAndExecute:^
	{
		[self makeCurrentContext];
		[self->renderer zoomToFit:sender];
	}];

}//end zoomToFit:



#pragma mark -
#pragma mark EVENTS
#pragma mark -

//========== becomeFirstResponder ==============================================
//
// Purpose:		This view is to become the first responder; we need to inform
//				the rest of the file's views about this event.
//
//==============================================================================
- (BOOL) becomeFirstResponder
{
	BOOL success = [super becomeFirstResponder];

	if(success == YES)
	{
		if(self->ldrawDelegate != nil
		   && [self->ldrawDelegate respondsToSelector:@selector(LDrawViewBecameFirstResponder:)])
		{
			[self->ldrawDelegate LDrawViewBecameFirstResponder:self];
		}

		//need to draw the focus ring now
		[self->focusRingView setNeedsDisplay:YES];
	}

	return success;
}//end becomeFirstResponder


//========== resignFirstResponder ==============================================
//
// Purpose:		We are losing key status.
//
//==============================================================================
- (BOOL) resignFirstResponder
{
	BOOL success = [super resignFirstResponder];

	if(success == YES)
	{
		//need to lose the focus ring
		[self->focusRingView setNeedsDisplay:YES];
	}

	return success;

}//end resignFirstResponder


//========== resetCursor =======================================================
//
// Purpose:		Force a mouse-cursor update. We call this whenever a significant
//				event occurs, such as a click or keypress.
//
//==============================================================================
- (void) resetCursor
{
	//It seems -invalidateCursorRectsForView: only causes -resetCursorRects to
	// get called if there is currently a cursor in force. So we oblige it.
	[self addCursorRect:[self visibleRect] cursor:[NSCursor arrowCursor]];

	[[self window] invalidateCursorRectsForView:self];

}//end resetCursor


//========== resetCursorRects ==================================================
//
// Purpose:		Update the document cursor to reflect the current state of
//				events.
//
//				To simplify, we set a single cursor for the entire view.
//				Whenever the mouse enters our frame, the AppKit automatically
//				takes care of adjusting the cursor. This method itself is called
//				by the AppKit when necessary. We also coax it into happening
//				more frequently by invalidating. See -resetCursor.
//
//==============================================================================
- (void) resetCursorRects
{
	[super resetCursorRects];

	NSRect		 visibleRect	= [self visibleRect];
	//not enough; overwhelmed by repeating key events
	BOOL		 isClicked		= NO; /*[[NSApp currentEvent] type] == NSLeftMouseDown;*/
	NSCursor	*cursor			= nil;
	NSImage		*cursorImage	= nil;
	LDrawToolMode toolMode		= [self effectiveToolMode];

	switch(toolMode)
	{
		case LDrawToolModeRotateSelect:
			//just use the standard arrow cursor.
			if(self->selectionIsMarquee)
			{
				switch(self->marqueeSelectionMode) {
				case LDrawSelectionIntersection:
					cursorImage = [NSImage imageNamed:@"CrosshairTimes"];
					break;
				case LDrawSelectionExtend:
					cursorImage = [NSImage imageNamed:@"CrosshairPlus"];
					break;
				case LDrawSelectionSubtract:
					cursorImage = [NSImage imageNamed:@"CrosshairMinus"];
					break;
				case LDrawSelectionReplace:
					cursorImage = [NSImage imageNamed:@"Crosshair"];
					break;
				}
				cursor = [[NSCursor alloc] initWithImage:cursorImage
												 hotSpot:NSMakePoint(8, 8)];
			}
			else
				cursor = [NSCursor arrowCursor];
			break;

		case LDrawToolModePanScroll:
			if([self->renderer isTrackingDrag] == YES || isClicked == YES)
				cursor = [NSCursor closedHandCursor];
			else
				cursor = [NSCursor openHandCursor];
			break;

		case LDrawToolModeSmoothZoom:
			if([self->renderer isTrackingDrag] == YES)
			{
				cursorImage = [NSImage imageNamed:@"ZoomCursor"];
				cursor = [[NSCursor alloc] initWithImage:cursorImage
												 hotSpot:NSMakePoint(7, 10)];
			}
			else
				cursor = [NSCursor crosshairCursor];
			break;

		case LDrawToolModeZoomIn:
			cursorImage = [NSImage imageNamed:@"ZoomInCursor"];
			cursor = [[NSCursor alloc] initWithImage:cursorImage
											 hotSpot:NSMakePoint(7, 10)];
			break;

		case LDrawToolModeZoomOut:
			cursorImage = [NSImage imageNamed:@"ZoomOutCursor"];
			cursor = [[NSCursor alloc] initWithImage:cursorImage
											 hotSpot:NSMakePoint(7, 10)];
			break;

		case LDrawToolModeSpin:
			if(self.locksTurning)
			{
				[self addLockedTurnCursorRectsIn:visibleRect];
				break;
			}
			cursorImage = [NSImage imageNamed:@"Spin"];
			cursor = [[NSCursor alloc] initWithImage:cursorImage
											 hotSpot:NSMakePoint(7, 10)];
			break;

		case LDrawToolModeEraser:
			//just use the standard arrow cursor.
			cursor = [NSCursor arrowCursor];
			break;
	}

	//update the cursor based on the tool mode.
	if(cursor != nil)
	{
		//Make this cursor active over the entire document.
		[self addCursorRect:visibleRect cursor:cursor];
	}

}//end resetCursorRects


//========== addLockedTurnCursorRectsIn: =======================================
//
// Purpose:		The cursors of the Spin tool while turning is locked: the locked
//				turn cursor over its rect, and the arrow around it. The rects do
//				not overlap, so each part of the view has one cursor.
//
//==============================================================================
- (void) addLockedTurnCursorRectsIn:(NSRect)visibleRect
{
	NSCursor	*arrow	= [NSCursor arrowCursor];
	NSRect		 shown	= NSIntersectionRect(self.lockedTurnCursorRect, visibleRect);

	if(self.lockedTurnCursor == nil || NSIsEmptyRect(shown))
	{
		[self addCursorRect:visibleRect cursor:arrow];
		return;
	}

	NSRect around[] = {
		NSMakeRect(NSMinX(visibleRect), NSMinY(visibleRect), NSWidth(visibleRect), NSMinY(shown) - NSMinY(visibleRect)),
		NSMakeRect(NSMinX(visibleRect), NSMaxY(shown), NSWidth(visibleRect), NSMaxY(visibleRect) - NSMaxY(shown)),
		NSMakeRect(NSMinX(visibleRect), NSMinY(shown), NSMinX(shown) - NSMinX(visibleRect), NSHeight(shown)),
		NSMakeRect(NSMaxX(shown), NSMinY(shown), NSMaxX(visibleRect) - NSMaxX(shown), NSHeight(shown)) };

	for(NSUInteger index = 0; index < 4; index++)
	{
		if(NSIsEmptyRect(around[index]) == NO)
			[self addCursorRect:around[index] cursor:arrow];
	}

	[self addCursorRect:shown cursor:self.lockedTurnCursor];

}//end addLockedTurnCursorRectsIn:


//========== worksWhenModal ====================================================
//
// Purpose:		Due to buggy or at least undocumented behavior in Cocoa, this
//				method must be implemented in order for objects of this class to
//				be the target of menu actions when the instance resides in a
//				modal dialog.
//
//				This was discovered experimentally by some enterprising soul on
//				Cocoa-dev.
//
//==============================================================================
- (BOOL) worksWhenModal
{
	return YES;

}//end worksWhenModal


#pragma mark -
#pragma mark Keyboard

//========== keyDown: ==========================================================
//
// Purpose:		Certain key event have editorial significance. Like arrow keys,
//				for instance. We need to assemble a sensible move request based
//				on the arrow key pressed.
//
//==============================================================================
- (void)keyDown:(NSEvent *)theEvent
{
	NSString		*characters	= [theEvent charactersIgnoringModifiers];

//		[self interpretKeyEvents:[NSArray arrayWithObject:theEvent]];
	//We are circumventing the AppKit's key processing system here, because we
	// may want to extend our keys to mean different things with different
	// modifiers. It is easier to do that here than to pass it off to
	// -interpretKeyEvent:. But beware of no-character keypresses like deadkeys.
	if([characters length] > 0)
	{
		unichar firstCharacter	= [characters characterAtIndex:0]; //the key pressed

		switch(firstCharacter)
		{
			//brick movements
			case NSUpArrowFunctionKey:
			case NSDownArrowFunctionKey:
			case NSLeftArrowFunctionKey:
			case NSRightArrowFunctionKey:
				if(self.locksParts == NO)
					[self nudgeKeyDown:theEvent];
				break;

			// handled by menu item
//			case NSDeleteCharacter: //regular delete character, apparently.
//			case NSDeleteFunctionKey: //forward delete--documented! My gosh!
//				[NSApp sendAction:@selector(delete:)
//							   to:nil //just send it somewhere!
//							 from:self];

//			case '\\':
//				[self setNeedsDisplay:YES];
//				break;
//
//			case 'f':
//			{
//				[[self openGLContext] makeCurrentContext];
//				glReadBuffer(GL_FRONT);
//
//				NSArray *searchPaths = NSSearchPathForDirectoriesInDomains(NSDesktopDirectory, NSUserDomainMask, YES);
//				NSString *path = [searchPaths objectAtIndex:0];
//
//				path = [path stringByAppendingPathComponent:@"Front"];
//				path = [path stringByAppendingPathExtension:@"tiff"];
//				[self saveImageToPath:path];
//			}
//				break;
//
//			case 'b':
//			{
//				[[self openGLContext] makeCurrentContext];
//				glReadBuffer(GL_BACK);
//
//				NSArray *searchPaths = NSSearchPathForDirectoriesInDomains(NSDesktopDirectory, NSUserDomainMask, YES);
//				NSString *path = [searchPaths objectAtIndex:0];
//
//				path = [path stringByAppendingPathComponent:@"Back"];
//				path = [path stringByAppendingPathExtension:@"tiff"];
//				[self saveImageToPath:path];
//			}
//				break;

			case ' ':
				// Swallow the spacebar, since it is a special tool-palette key.
				// If we pass it up to super, it will cause a beep.
				break;

			//viewing angle
			case '4':
			case '6':
			case '2':
			case '8':
			case '5':
			case '7':
			case '9':
			case '0':
			{
				LDrawViewOrientation orientation = LDrawViewOrientation3D;
				if(		self.locksTurning == NO
				   &&	[LDrawViewportPolicy viewOrientation:&orientation fromHotkeyCharacter:firstCharacter])
				{
					[self setProjectionMode:[LDrawViewportPolicy projectionModeForViewOrientation:orientation]];
					[self setViewOrientation:orientation];
					[self setLocationMode:[LDrawViewportPolicy locationModeForViewOrientation:orientation]];
				}
				break;
			}

			default:
				[super keyDown:theEvent];
				break;
		}

	}

}//end keyDown:


//========== nudgeKeyDown: =====================================================
//
// Purpose:		We have received a keypress intended to move bricks. We need to
//				figure out which direction to move them with respect to how the
//				model is currently oriented.
//
//==============================================================================
- (void) nudgeKeyDown:(NSEvent *)theEvent
{
	__block NSString	*characters		= [theEvent characters];

	[self lockContextAndExecute:^
	{
		[self makeCurrentContext];

		if([characters length] == 0)
		{
			return;
		}

		unichar firstCharacter = [characters characterAtIndex:0];
		LDrawArrowNudge arrow = LDrawArrowNudgeNone;
		switch(firstCharacter)
		{
			case NSUpArrowFunctionKey:    arrow = LDrawArrowNudgeUp;    break;
			case NSDownArrowFunctionKey:  arrow = LDrawArrowNudgeDown;  break;
			case NSLeftArrowFunctionKey:  arrow = LDrawArrowNudgeLeft;  break;
			case NSRightArrowFunctionKey: arrow = LDrawArrowNudgeRight; break;
			default: break;
		}

		Vector3 actualNudge = ZeroPoint3;
		if([LDrawSelection screenNudge:&actualNudge
							  forArrow:arrow
							 modifiers:[theEvent modifierFlags]] == NO)
		{
			return;
		}

		self->nudgeVector = actualNudge;

		if([self locationMode] == LDrawLocationModeWalkthrough)
			[renderer moveCamera:actualNudge];
		else
			[NSApp sendAction:self->nudgeAction to:self->target from:self];
		self->nudgeVector = ZeroPoint3;
	}];

}//end nudgeKeyDown:


#pragma mark -
#pragma mark Mouse

//========== mouseMoved: =======================================================
//
// Purpose:		Mouse is hovering in the view.
//
//==============================================================================
- (void) mouseMoved:(NSEvent *)theEvent
{
	NSPoint     windowClickedPoint  = [theEvent locationInWindow];
	NSPoint     viewClickedPoint    = [self convertPoint:windowClickedPoint fromView:nil ];
	Point2      view_point          = V2Make(viewClickedPoint.x, viewClickedPoint.y);

	[self makeCurrentContext];

	if(self->sceneController != nil)
	{
		[self->sceneController hoverAtPoint:view_point];
	}
	else
	{
		[self->renderer mouseMoved:view_point];
	}
}


//========== mouseExited: ======================================================
//
// Purpose:		Mouse left the view.
//
//==============================================================================
- (void) mouseExited:(NSEvent *)theEvent
{
	if([self->ldrawDelegate respondsToSelector:@selector(LDrawViewMouseNotPositioning:)])
	{
		[self->ldrawDelegate LDrawViewMouseNotPositioning:self];
	}
}
//========== mouseDown: ========================================================
//
// Purpose:		We received a mouseDown before a mouseDragged. Handy thought.
//
//==============================================================================
- (void) mouseDown:(NSEvent *)theEvent
{
	NSUserDefaults			*userDefaults		= [NSUserDefaults standardUserDefaults];
	NSInteger				draggingSetting		= [userDefaults integerForKey:MOUSE_DRAGGING_BEHAVIOR_KEY];
	LDrawMouseDragBehavior	draggingBehavior	= (LDrawMouseDragBehavior)draggingSetting;
	LDrawToolMode			toolMode			= [self effectiveToolMode];

	if([theEvent buttonNumber] == 1)
		toolMode = LDrawToolModeSpin;

	[self makeCurrentContext];

	// Forward normalized view-space events to the portable scene controller.
	if(self->sceneController != nil)
	{
		NSPoint pointInWindow = [theEvent locationInWindow];
		NSPoint pointInView = [self convertPoint:pointInWindow fromView:nil];
		[self->sceneController beginTrackingAtPoint:V2Make(pointInView.x, pointInView.y)];
	}

	// Reset event tracking flags.

	selectionIsMarquee = NO;
	marqueeSelectionMode = LDrawSelectionReplace;

	[self->renderer mouseDown];

	[self resetCursor];

	if(toolMode == LDrawToolModeSmoothZoom)
	{
		NSPoint windowClickedPoint  = [theEvent locationInWindow]; //window coordinates
		NSPoint	viewClickedPoint	= [self convertPoint:windowClickedPoint fromView:nil ];

		[self->renderer mouseCenterClick:V2Make(viewClickedPoint.x, viewClickedPoint.y)];
	}
	else if( toolMode == LDrawToolModeEraser )
	{
		[self mousePartSelection:theEvent];

		// Request delete using the standard responder message. Hopefully
		// someone out there will listen.
		[NSApp sendAction:@selector(delete:)
					   to:nil
					 from:self];
	}
	else if(toolMode == LDrawToolModeRotateSelect)
	{
		BOOL isOrthographic = ([self->renderer projectionMode] == LDrawProjectionModeOrthographic);

		if(draggingBehavior == LDrawMouseDraggingBeginAfterDelay)
		{
			[self cancelClickAndHoldTimer]; // just in case

			// Try waiting for a click-and-hold; that means "begin
			// drag-and-drop"
			NSTimeInterval holdDelay = [LDrawViewportPolicy clickAndHoldDelayInterval];
			self->mouseDownTimer = [NSTimer scheduledTimerWithTimeInterval:holdDelay
																	target:self
																  selector:@selector(clickAndHoldTimerFired:)
																  userInfo:theEvent
																   repeats:NO ];
		}
		else if([LDrawViewportPolicy shouldSelectPartsOnPointerDownForDraggingBehavior:draggingBehavior
																		isOrthographic:isOrthographic])
		{
			[self mousePartSelection:theEvent];
		}
		// LDrawMouseDraggingOff: no-op. During a drag we'll actually start the marquee.
	}

}//end mouseDown:


//========== mouseDragged: =====================================================
//
// Purpose:		The user has dragged the mouse after clicking it.
//
//==============================================================================
- (void) mouseDragged:(NSEvent *)theEvent
{
	NSUserDefaults         *userDefaults       = [NSUserDefaults standardUserDefaults];
	NSInteger              draggingSetting     = [userDefaults integerForKey:MOUSE_DRAGGING_BEHAVIOR_KEY];
	LDrawMouseDragBehavior draggingBehavior    = (LDrawMouseDragBehavior)draggingSetting;
	LDrawToolMode          toolMode            = [self effectiveToolMode];
	Vector2                dragDelta           = V2Make([theEvent deltaX], [theEvent deltaY]);

	if([theEvent buttonNumber] == 1)
		toolMode = LDrawToolModeSpin;

	[self makeCurrentContext];

	[[self->renderer camera] setUseTurntable:USE_TURNTABLE];

	if(self->sceneController != nil)
	{
		NSPoint pointInWindow = [theEvent locationInWindow];
		NSPoint pointInView = [self convertPoint:pointInWindow fromView:nil];
		[self->sceneController continueTrackingAtPoint:V2Make(pointInView.x, pointInView.y)];
	}

	[self->renderer mouseDragged];
	[self resetCursor];

	//What to do?

	if(toolMode == LDrawToolModePanScroll)
	{
		NSPoint point_window	= [theEvent locationInWindow];
		NSPoint point_view		= [self convertPoint:point_window fromView:nil ];

		[self->renderer panDragged:dragDelta location:V2Make(point_view.x, point_view.y)];
	}
	else if(toolMode == LDrawToolModeSpin)
	{
		[self turnByDrag:dragDelta];
	}
	else if(toolMode == LDrawToolModeSmoothZoom)
	{
		[self->renderer zoomDragged:dragDelta];
	}
	else if(toolMode == LDrawToolModeRotateSelect)
	{
		BOOL isPerspective = ([self->renderer projectionMode] == LDrawProjectionModePerspective);
		LDrawRotateSelectDragAction dragAction =
			[LDrawViewportPolicy rotateSelectDragActionForBehavior:draggingBehavior
											   canBeginDragAndDrop:self->canBeginDragAndDrop
												selectionIsMarquee:selectionIsMarquee
													 isPerspective:isPerspective];
		switch(dragAction)
		{
			case LDrawRotateSelectDragRotateCamera:
				[self turnByDrag:dragDelta];
				break;
			case LDrawRotateSelectDragDirectInteraction:
				if(self.locksParts == NO)
					[self directInteractionDragged:theEvent];
				break;
			case LDrawRotateSelectDragMarqueeSelection:
				[self mousePartSelection:theEvent];
				break;
		}
	}

	// Don't wait for drag-and-drop anymore. We need to do this after we process
	// the drag, because it clears the can-drag flag.
	[self cancelClickAndHoldTimer];

}//end mouseDragged


//========== mouseUp: ==========================================================
//
// Purpose:		The mouse has been released. Figure out exactly what that means
//				in the wider context of what the mouse did before now.
//
//==============================================================================
- (void) mouseUp:(NSEvent *)theEvent
{
	LDrawToolMode	toolMode = [self effectiveToolMode];
	if([theEvent buttonNumber] == 1)
		toolMode = LDrawToolModeSpin;

	[self makeCurrentContext];

	// Snapshot editor drag before endTrackingAtPoint, which clears isTrackingDrag.
	// Renderer tracking stays set until renderer mouseUp so camera tools can
	// still read it for cursors and fast-draw. The marquee stays until
	// renderer mouseUp so that method can still see it and request a redraw.
	BOOL wasEditorTrackingDrag = [self->renderer isTrackingDrag];
	BOOL didPartSelection      = NO;
	if(self->sceneController != nil)
	{
		wasEditorTrackingDrag = [self->sceneController isTrackingDrag];
		didPartSelection      = [self->sceneController didPartSelection];
		NSPoint pointInWindow = [theEvent locationInWindow];
		NSPoint pointInView = [self convertPoint:pointInWindow fromView:nil];
		[self->sceneController endTrackingAtPoint:V2Make(pointInView.x, pointInView.y)];
	}

	[self cancelClickAndHoldTimer];

	if( toolMode == LDrawToolModeRotateSelect )
	{
		//We only want to select a part if this was NOT part of a mouseDrag event.
		// Otherwise, the selection should remain intact.
		if(wasEditorTrackingDrag == NO && didPartSelection == NO)
		{
			[self mousePartSelection:theEvent];
		}
	}
	else if(	toolMode == LDrawToolModeZoomIn
			||	toolMode == LDrawToolModeZoomOut )
	{
		[self mouseZoomClick:theEvent];
	}

	[self->renderer mouseUp];
	// Renderer mouseUp zeros its marquee after the redisplay check. Mirror
	// that onto the scene controller so the two copies cannot drift.
	if(self->sceneController != nil)
	{
		[self->sceneController setSelectionMarquee:ZeroBox2];
	}
	[self resetCursor];

	selectionIsMarquee = NO;
	marqueeSelectionMode = LDrawSelectionReplace;

	if(self->autoscrollTimer)
	{
		[self->autoscrollTimer invalidate];
		self->autoscrollTimer = nil;
	}

}//end mouseUp:


//========== rightMouseDown: ===================================================
//
// Purpose:		Secondary mouse button clicked.
//
// Notes:		Control-click does not come through here.
//
//==============================================================================
- (void) rightMouseDown:(NSEvent *)theEvent
{
	if(!USE_RIGHT_SPIN)
	{
		[super rightMouseDown:theEvent];
	}
	else
	{
		[self makeCurrentContext];
		[self->renderer mouseDown];
	}

}


//========== rightMouseDragged: ================================================
//
// Purpose:		Secondary mouse button dragged.
//
//==============================================================================
- (void) rightMouseDragged:(NSEvent *)theEvent
{
	if(!USE_RIGHT_SPIN)
		[super rightMouseDragged:theEvent];
	else
	{
		Vector2	dragDelta	= V2Make([theEvent deltaX], [theEvent deltaY]);

		[self makeCurrentContext];

		[[self->renderer camera] setUseTurntable:USE_TURNTABLE];
		[self->renderer mouseDragged];
		[self turnByDrag:dragDelta];
	}
}


//========== rightMouseUp: =====================================================
//
// Purpose:		Secondary mouse button released.
//
//==============================================================================
- (void) rightMouseUp:(NSEvent *)theEvent
{
	if(!USE_RIGHT_SPIN)
	{
		[super rightMouseUp:theEvent];
	}
	else
	{
		[self makeCurrentContext];
		[self->renderer mouseUp];
	}
}


//========== menuForEvent: =====================================================
//
// Purpose:		Customize the contextual menu for the given mouse-down event.
//
//				Calls to this method are filtered by the events the system
//				considers acceptible for invoking a contextual menu; namely,
//				right-clicks and control-clicks.
//
//==============================================================================
- (NSMenu *) menuForEvent:(NSEvent *)theEvent
{
	NSEventModifierFlags modifiers = [theEvent modifierFlags] & NSEventModifierFlagDeviceIndependentFlagsMask;

	// Only display contextual menus for pure control- or right-clicks. By
	// default, the system permits control+<any other modifiers> to trigger
	// contextual menus. We want to use control/modifier combos to activate
	// other mouse tools, so we filter out those events.
	if ((modifiers == NSEventModifierFlagControl) // and nothing else!
		|| ([theEvent type] == NSEventTypeRightMouseDown))
		return [self menu];
	else
		return nil;

}//end menuForEvent:


//========== otherMouseDown: ===================================================
//
// Purpose:		A mouse button other than left or right was clicked. My, the
//				things Mighty Mice make possible.
//
//				We use the middle mouse button as a more convenient way to
//				activate the spin tool.
//
//==============================================================================
- (void) otherMouseDown:(NSEvent *)theEvent
{
	// button 3
	if([theEvent buttonNumber] == 2)
	{
		// The Tool Palette is responsible for assessing the current mode based
		// on event state.
		[[ToolPalette sharedToolPalette] mouseButton3DidChange:theEvent];

		[self mouseDown:theEvent];
	}

}//end otherMouseDown:


//========== otherMouseDragged: ================================================
//
// Purpose:		A mouse button other than left or right was dragged. My, the
//				things Mighty Mice make possible.
//
//==============================================================================
- (void) otherMouseDragged:(NSEvent *)theEvent
{
	// button 3
	if([theEvent buttonNumber] == 2)
	{
		// our mouseDragged method will do the right thing based on tool mode
		[self mouseDragged:theEvent];
	}

}//end otherMouseDragged:


//========== otherMouseUp: =====================================================
//
// Purpose:		Third or higher mouse button released.
//
//==============================================================================
- (void) otherMouseUp:(NSEvent *)theEvent
{
	// button 3
	if([theEvent buttonNumber] == 2)
	{
		// reset normal state while the tool mode is still LDrawToolModeSpin
		[self mouseUp:theEvent];

		// The Tool Palette is responsible for assessing the current mode based on
		// event state.
		[[ToolPalette sharedToolPalette] mouseButton3DidChange:theEvent];
	}

}//end otherMouseUp:


//========== scrollWheel: ======================================================
//
// Purpose:		Scrolling. We intercept option-scroll to zoom.
//
//==============================================================================
- (void)scrollWheel:(NSEvent *)theEvent
{
	NSEventModifierFlags modifiers = [theEvent modifierFlags];
	BOOL optionDown = (modifiers & NSEventModifierFlagOption) != 0;

	if(optionDown || USE_ZOOM_WHEEL)
	{
		// Zoom in
		[self makeCurrentContext];

		NSPoint windowPoint     = [theEvent locationInWindow];
		NSPoint viewPoint       = [self convertPoint:windowPoint fromView:nil];
		CGFloat scrollDelta		= [theEvent deltaY];
		CGFloat zoomChange      = [LDrawViewportPolicy zoomChangeFactorFromScrollDeltaY:(float)scrollDelta];
		CGFloat currentZoom     = [self->renderer zoomPercentage];

		[self->renderer setZoomPercentage:(currentZoom * zoomChange)
							preservePoint:V2Make(viewPoint.x, viewPoint.y)];
	}
	else
	{
		// Regular scrolling

		Vector2 scrollDelta = V2Make(theEvent.scrollingDeltaX, theEvent.scrollingDeltaY);
		scrollDelta = V2MulScalar(scrollDelta,
			[LDrawViewportPolicy scrollDeltaScaleForPreciseScrolling:theEvent.hasPreciseScrollingDeltas]);

		Vector2 scrollDelta_viewport =
			[LDrawViewportPolicy scrollDeltaViewportFromEventDelta:scrollDelta
													   viewFlipped:[self isFlipped]];

		[self->renderer scrollBy:scrollDelta_viewport];
	}
}

#pragma mark - Dragging

//========== turnByDrag: =======================================================
//
// Purpose:		Turns the view by a drag, unless turning is locked.
//
//==============================================================================
- (void) turnByDrag:(Vector2)dragDelta
{
	if(self.locksTurning)
		return;

	[self->renderer rotationDragged:dragDelta];
	[self postCameraDidChange];

}//end turnByDrag:


//========== directInteractionDragged: =========================================
//
// Purpose:		This is a mouseDragged intended to directly modify onscreen
//				objects, by moving, deforming, or transforming them.
//
//==============================================================================
- (void) directInteractionDragged:(NSEvent *)theEvent
{
	if([self->sceneController activeDragHandle])
	{
		// move drag handle
		[self dragHandleDragged:theEvent];
	}
	else
	{
		[self dragAndDropDragged:theEvent];
	}

}//end directInteractionDragged:


//========== dragAndDropDragged: ===============================================
//
// Purpose:		This is a special mouseDragged which means to begin a Mac OS
//				drag-and-drop operation. The originating drag dies here; once we
//				start drag-and-drop, the OS machinery takes over and we don't
//				track mouseDraggeds anymore.
//
//==============================================================================
- (void) dragAndDropDragged:(NSEvent *)theEvent
{
	NSPasteboard			*pasteboard			= nil;
	NSPoint					 imageLocation		= NSZeroPoint;
	BOOL					 beginCopy			= NO;
	BOOL					 okayToDrag			= NO;
	NSPoint					 offset				= NSZeroPoint;
	NSArray					*archivedDirectives	= nil;
	LDrawDrawableElement	*firstDirective		= nil;
	NSPoint					 viewPoint			= [self convertPoint:[theEvent locationInWindow] fromView:nil];
	Point3					 modelPoint			= ZeroPoint3;
	Point3					 firstPosition		= ZeroPoint3;
	Vector3					 displacement		= ZeroPoint3;
	NSImage					*dragImage			= nil;

	if(		self->ldrawDelegate != nil
	   &&	[self->ldrawDelegate respondsToSelector:@selector(LDrawView:writeDirectivesToPasteboard:asCopy:)] )
	{
		pasteboard		= [NSPasteboard pasteboardWithName:NSPasteboardNameDrag];
		beginCopy		= ([theEvent modifierFlags] & NSEventModifierFlagOption) != 0;

		okayToDrag		= [self->ldrawDelegate LDrawView:self writeDirectivesToPasteboard:pasteboard asCopy:beginCopy];

		[self makeCurrentContext];

		if(okayToDrag == YES)
		{
			archivedDirectives	= [pasteboard propertyListForType:LDrawDraggingPboardType];
			firstDirective		= [LDrawClipboard unarchivedDirectiveFromData:[archivedDirectives objectAtIndex:0]];
			firstPosition		= [firstDirective position];
			modelPoint			= [self->renderer modelPointForPoint:V2Make(viewPoint.x, viewPoint.y)
												 depthReferencePoint:firstPosition];
			displacement		= [LDrawClipboard draggingOffsetFromModelPoint:modelPoint
																 firstPosition:firstPosition];

			// write displacement to private pasteboard.
			[pasteboard addTypes:[LDrawClipboard viewportDragOffsetPasteboardTypes] owner:self];
			[pasteboard setData:[NSData dataWithBytes:&displacement length:sizeof(Vector3)]
						forType:LDrawDraggingInitialOffsetPboardType];


			//---------- Reset event tracking flags ----------------------------

			//NSLog(@"DO UPDATE IN dragAndDropDragged");
			for (LDrawDirective *directive in [ldrawDelegate selectedObjects]) {
				//NSLog(@"directive: %@", directive);
				[directive sendMessageToObservers:LDrawObserverObservedChanged];
			}

			[self->sceneController setDraggingOffset:displacement];

			// reset drop destination flag.
			[self setDragEndedInOurDocument:NO];

			// Once we give control to drag-and-drop, we no longer receive
			// mouseDragged events.
//			self->isTrackingDrag = NO;
			[self->renderer mouseUp]; // this is hacky. It makes sure the isTrackingDrag flag is NO.


			//---------- Start drag-and-drop ----------------------------------

			imageLocation	= viewPoint;
			dragImage		= [BricksmithUtilities dragImageWithOffset:&offset];

			// Offset the image location so that the drag image appears to the
			// lower-right of the arrow like a dragging badge.
			imageLocation.x +=  offset.x;
			imageLocation.y += -offset.y; // Invert y because this view is flipped.

			// Initiate Drag.

			// Modern drag-and-drop API (macOS 10.7+)
			NSPasteboardItem *pbItem = [[NSPasteboardItem alloc] init];
			// Copy all types/data from the old pasteboard to the new item
			for (NSString *type in [pasteboard types]) {
				NSData *data = [pasteboard dataForType:type];
				if (data) {
					[pbItem setData:data forType:type];
				} else {
					NSString *string = [pasteboard stringForType:type];
					if (string) {
						[pbItem setString:string forType:type];
					}
				}
			}
			NSDraggingItem *dragItem = [[NSDraggingItem alloc] initWithPasteboardWriter:pbItem];
			// Set the drag image and its frame (centered at imageLocation with offset)
			NSRect dragFrame = NSMakeRect(imageLocation.x - dragImage.size.width / 2,
										 imageLocation.y - dragImage.size.height / 2,
										 dragImage.size.width,
										 dragImage.size.height);
			[dragItem setDraggingFrame:dragFrame contents:dragImage];
			// Begin the drag session
			[self beginDraggingSessionWithItems:@[dragItem] event:theEvent source:self];

			// **** -dragImage: BLOCKS until drag is complete. ****
		}
	}

}//end dragAndDropDragged:


//========== dragHandleDragged: ================================================
//
// Purpose:		Move the active drag handle
//
//==============================================================================
- (void) dragHandleDragged:(NSEvent *)theEvent
{
	NSPoint dragPointInWindow	= [theEvent locationInWindow];
	NSPoint viewPoint			= [self convertPoint:dragPointInWindow fromView:nil];
	BOOL	constrainDragAxis	= NO;

	constrainDragAxis   = ([theEvent modifierFlags] & NSEventModifierFlagShift) != 0;

	[self makeCurrentContext];

	[self->sceneController dragHandleDraggedToPoint:V2Make(viewPoint.x, viewPoint.y)
								  constrainDragAxis:constrainDragAxis];

}//end dragHandleDragged:


#pragma mark - Clicking

//========== mousePartSelection: ===============================================
//
// Purpose:		This routine handles clicks and drags for the purpose of
//				selection.  it is called in an odd pattern:
//
//				It is _always_ called on mouse-down, whether this is a marquee
//				drag or selection click.  This is true because we have to click
//				once (and hit test) to even know if we hit an obj or will marquee.
//
//				It is _only_ called during drag if it is a marquee drag.  If we
//				hit a part before, client code will call directInteractionDragged
//				instead to move the part around.
//
//==============================================================================
- (void) mousePartSelection:(NSEvent *)theEvent
{
	NSPoint windowPoint     = [theEvent locationInWindow];
	NSPoint viewPoint       = [self convertPoint:windowPoint fromView:nil];
	LDrawSelectionMode selectionMode;

	[self makeCurrentContext];

	if([theEvent type] == NSEventTypeLeftMouseDragged)
	{

		[self->sceneController selectionDragToPoint:V2Make(viewPoint.x, viewPoint.y)
									  selectionMode:marqueeSelectionMode];

		[self setNeedsDisplay:YES];
	}
	else
	{

	// Per the AHIG, both command and shift are used for multiple selection. In
	// Bricksmith, there is no difference between contiguous and non-contiguous
	// selection, so both keys do the same thing.
	// -- We desperately need simple modifiers for rotating the view. Otherwise,
	// I doubt people would discover it.

		selectionMode = [LDrawSelection selectionModeFromModifiers:[theEvent modifierFlags]];

		// This click is a click down to see what we hit - record whether we hit something so
		// we can then marquee or drag and drop.
		selectionIsMarquee = ![self->sceneController selectionClickAtPoint:V2Make(viewPoint.x, viewPoint.y)
															 selectionMode:selectionMode]
						&& [self->ldrawDelegate respondsToSelector:@selector(markPreviousSelection)];
		if(selectionIsMarquee)
		{
			// We are starting a marquee select.  We can do this because our part selection is known to have missed
			// a part and thus is a click in free space.  Start a timer to fire...if the user parks the mouse in the
			// auto scroll zone this will continuously scroll.  I do _not_ know what the correct scrolling interval
			// should be... auto-scroll seems jerky.
			self->marqueeSelectionMode = selectionMode;
			NSTimeInterval scrollInterval = [LDrawViewportPolicy marqueeAutoscrollInterval];
			self->autoscrollTimer = [NSTimer scheduledTimerWithTimeInterval:scrollInterval
																	 target:self
																   selector:@selector(autoscrollTimerFired:)
																   userInfo:self
																	repeats:YES ];
		}
	}
}//end mousePartSelection:


//========== mouseZoomClick: ===================================================
//
// Purpose:		Depending on the tool mode, we want to zoom in or out. We also
//				want to center the view on whatever we clicked on.
//
//==============================================================================
- (void) mouseZoomClick:(NSEvent*)theEvent
{
	LDrawToolMode toolMode          = [ToolPalette toolMode];
	NSPoint     windowClickedPoint  = [theEvent locationInWindow];
	NSPoint     viewClickedPoint    = [self convertPoint:windowClickedPoint fromView:nil ];
	Point2      view_point          = V2Make(viewClickedPoint.x, viewClickedPoint.y);

	[self makeCurrentContext];

	// New zoom percentage
	if(	toolMode == LDrawToolModeZoomIn )
	{
		[self->renderer mouseZoomInClick:view_point];
	}
	else if( toolMode == LDrawToolModeZoomOut )
	{
		[self->renderer mouseZoomOutClick:view_point];
	}

}//end mouseZoomClick:


#pragma mark -

//========== cancelClickAndHoldTimer ===========================================
//
// Purpose:		Something has happened which interrupts a click-and-hold, such
//				as maybe a mouseUp.
//
//==============================================================================
- (void) cancelClickAndHoldTimer
{
	if(self->mouseDownTimer != nil)
	{
		[self->mouseDownTimer invalidate];
		self->mouseDownTimer = nil;
	}
	self->canBeginDragAndDrop	= NO;

}//end cancelClickAndHoldTimer


//========== autoscroll: =======================================================
///
/// @abstract	If the event is outside the view, this will scroll the view by
/// 			the amount the event is outside.
///
///				This is an override of an AppKit method. But since we have no
/// 			enclosing clip view, we must re-implement the logic ourselves.
///
//==============================================================================
- (BOOL)autoscroll:(NSEvent *)event
{
	NSPoint location_view	= [self convertPoint:[[self window] mouseLocationOutsideOfEventStream] fromView:nil];
	Box2	bounds			= NSRectToBox2(self.bounds);
	Point2	location		= V2Make(location_view.x, location_view.y);
	BOOL	didScroll		= [self->renderer autoscrollPoint:location relativeToRect:bounds];

	return didScroll;
}


//========== autoscrollTimerFired: ===========================================
//
// Purpose:		If we got here, it means the user has successfully executed a
//				click-and-hold, which means that the mouse button was clicked,
//				held down, and not moved for a certain period of time.
//
//==============================================================================
- (void) autoscrollTimerFired:(NSTimer*)theTimer
{
	NSView * view = self;
	NSEvent * event = [NSApp currentEvent];
	if ([event type] == NSEventTypeLeftMouseDragged )
	{
		[view autoscroll:event];
	}
}



//========== clickAndHoldTimerFired: ===========================================
//
// Purpose:		If we got here, it means the user has successfully executed a
//				click-and-hold, which means that the mouse button was clicked,
//				held down, and not moved for a certain period of time.
//
//				We use this action to initiate a drag-and-drop.
//
//==============================================================================
- (void) clickAndHoldTimerFired:(NSTimer*)theTimer
{
	NSEvent	*clickEvent	= [theTimer userInfo];

	// the timer has expired; nil it out so nobody tries to message it after
	// it's been released.
	self->mouseDownTimer = nil;

	[self mousePartSelection:clickEvent];

	// Actual Mac Drag-and-Drop can only be initiated upon a mouseDown or
	// mouseDragged. So we wait until one of those actually happens to do
	// anything, and set this flag to tell us what to do when the moment comes.
	self->canBeginDragAndDrop	= YES;

}//end clickAndHoldTimerFired:


#pragma mark -
#pragma mark Gestures

//========== trackGesturePhase: ================================================
//
// Purpose:		Notes where a pinch or twist starts and ends. One trackpad
//				gesture can send both, and the one that starts first is what
//				the user meant. The renderer is told a gesture is going on from
//				the first start to the last end.
//
// Notes:		Each event's phase tells this. AppKit no longer sends the
//				events that began and ended a gesture.
//
//==============================================================================
- (void) trackGesturePhase:(NSEvent *)theEvent
{
	NSEventMask	gesture		= NSEventMaskFromType([theEvent type]);
	NSEventMask	wasActive	= self->activeGestures;

	if ([theEvent phase] == NSEventPhaseBegan) {
		self->activeGestures |= gesture;
	}
	else if ([theEvent phase] & (NSEventPhaseEnded | NSEventPhaseCancelled)) {
		self->activeGestures &= ~gesture;
	}

	if (wasActive == 0 && self->activeGestures != 0)
	{
		self->startingGestureType = [theEvent type];
		[self->renderer beginGesture];
	}
	else if (wasActive != 0 && self->activeGestures == 0)
	{
		[self->renderer endGesture];
	}

}//end trackGesturePhase:


//========== magnifyWithEvent: =================================================
//
// Purpose:		User is doing the pinch (zoom) trackpad gesture.
//
//==============================================================================
- (void) magnifyWithEvent:(NSEvent *)theEvent
{
	[self makeCurrentContext];
	[self trackGesturePhase:theEvent];

	NSPoint windowPoint     = [theEvent locationInWindow];
	NSPoint viewPoint       = [self convertPoint:windowPoint fromView:nil];
	CGFloat magnification   = [theEvent magnification]; // 1 = increase 100%; -1 = decrease 100%
	CGFloat zoomChange      = [LDrawViewportPolicy zoomChangeFactorFromMagnification:magnification];
	CGFloat currentZoom     = [self->renderer zoomPercentage];

	//Negative means down
	[self->renderer setZoomPercentage:(currentZoom * zoomChange)
						preservePoint:V2Make(viewPoint.x, viewPoint.y)];

}//end magnifyWithEvent:


//========== rotateWithEvent: ==================================================
//
// Purpose:		User is doing the twist (rotate) trackpad gesture.
//
//				I have decided to interpret this as spinning the "baseplate"
//				plane of the model (that is, spinning around -y).
//
//==============================================================================
- (void) rotateWithEvent:(NSEvent *)theEvent
{
	CGFloat	angle = [theEvent rotation]; // degrees counterclockwise

	[self makeCurrentContext];
	[self trackGesturePhase:theEvent];

	if(self.locksTurning)
		return;

	// Twisting a straight-on view turns it into a 3D view in perspective. Not
	// when the gesture started as a pinch: a zoom should not do that.
	if(		([self->renderer projectionMode] == LDrawProjectionModePerspective)
		||	([self->renderer viewOrientation] == LDrawViewOrientation3D)
		||	(self->startingGestureType == NSEventTypeRotate))
	{
		[self lockContextAndExecute:^
		{
			[self makeCurrentContext];

			[self->renderer rotateByDegrees:angle];
		}];

		[self postCameraDidChange];
	}

}//end rotateWithEvent:


//========== swipeWithEvent: ===================================================
//
// Purpose:		User is doing the three-finger swipe (forward and back) trackpad
//				gesture.
//
//==============================================================================
- (void) swipeWithEvent:(NSEvent *)theEvent
{
	switch([LDrawViewportPolicy stepActionForSwipeDeltaX:[theEvent deltaX]])
	{
		case LDrawSwipeStepNone:
			// vertical swipe; we don't recognize them.
			break;
		case LDrawSwipeStepForward:
			// On the MacBook Air (1st generation), -1 means forward. That seems
			// wrong and contradictory to a certain release note *ahem*; I guess I'm
			// going with actual behavior right now.
			[NSApp sendAction:self->forwardAction to:self->target from:self];
			break;
		case LDrawSwipeStepBack:
			[NSApp sendAction:self->backAction to:self->target from:self];
			break;
	}

}//end swipeWithEvent:


#pragma mark -
#pragma mark DRAG AND DROP
#pragma mark -

//========== draggingEntered: ==================================================
//
// Purpose:		A drag-and-drop part operation entered this view. We need to
//			    initiate interactive dragging.
//
//==============================================================================
- (NSDragOperation) draggingEntered:(id <NSDraggingInfo>)info
{
	[self makeCurrentContext];

	NSPasteboard			*pasteboard 		= [info draggingPasteboard];
	id						sourceView			= [info draggingSource];
	NSDragOperation 		dragOperation		= NSDragOperationNone;
	BOOL					setTransform		= NO;
	NSArray 				*archivedDirectives = nil;
	NSMutableArray			*directives 		= nil;
	NSPoint 				dragPointInWindow	= [info draggingLocation];
	NSPoint 				viewPoint			= [self convertPoint:dragPointInWindow fromView:nil];
	BOOL					originatedLocally	= [LDrawClipboard dragOriginatedLocallyFromSource:sourceView
																					  destination:self];

	if([LDrawClipboard viewportDragKindFromSource:sourceView destination:self] == LDrawViewportDragKindMove)
		dragOperation = NSDragOperationMove;
	else
		dragOperation = NSDragOperationCopy;


	//---------- unarchive the directives --------------------------------------

	archivedDirectives	= [pasteboard propertyListForType:LDrawDraggingPboardType];
	directives			= [[LDrawClipboard unarchivedDirectivesFromDataArray:archivedDirectives] mutableCopy];
	[LDrawSelection setSelected:YES forDirectives:directives];

	setTransform = [[pasteboard propertyListForType:LDrawDraggingIsUninitializedPboardType] boolValue];

	//---------- Find Location -------------------------------------------------

	[self->sceneController draggingEnteredAtPoint:V2Make(viewPoint.x, viewPoint.y)
									   directives:directives
									 setTransform:setTransform
								originatedLocally:originatedLocally];

	return dragOperation;

}//end draggingEntered:


//========== draggingUpdated: ==================================================
//
// Purpose:		As the mouse moves around the screen, we need to update the
//			    location of the parts being drug.
//
//==============================================================================
- (NSDragOperation) draggingUpdated:(id <NSDraggingInfo>)info
{
	[self makeCurrentContext];

	id				sourceView			= [info draggingSource];
	NSPoint 		dragPointInWindow	= [info draggingLocation];
	NSPoint 		viewPoint			= [self convertPoint:dragPointInWindow fromView:nil];
	BOOL			constrainDragAxis	= NO;
	NSDragOperation dragOperation		= NSDragOperationNone;

	// Autoscroll?
	// Drag point is always inside view. But if it's close to the edges, we
	// autoscroll. This matches the out-of-box behavior provided by AppKit for
	// views within an NSScrollView.
	float autoscrollInset = [LDrawViewportPolicy autoscrollInset];
	NSRect noAutoscrollZone = NSInsetRect(self.bounds, autoscrollInset, autoscrollInset);
	BOOL needsAutoscroll = NSPointInRect(viewPoint, noAutoscrollZone) == NO; // implies we are in the margin
	if(needsAutoscroll)
	{
		[self->renderer autoscrollPoint:V2Make(viewPoint.x, viewPoint.y) relativeToRect:NSRectToBox2(noAutoscrollZone)];
	}

	// local drag?
	if([LDrawClipboard viewportDragKindFromSource:sourceView destination:self] == LDrawViewportDragKindMove)
		dragOperation = NSDragOperationMove;
	else
		dragOperation = NSDragOperationCopy;

	// If the shift key is down, only allow dragging along one axis as is
	// conventional in graphics programs. Cocoa gives us no way to get at
	// the event that initiated this call, so we have to hack.
	constrainDragAxis = ([[NSApp currentEvent] modifierFlags] & NSEventModifierFlagShift) != 0;

	[self->sceneController updateDragWithPosition:V2Make(viewPoint.x, viewPoint.y)
									constrainAxis:constrainDragAxis];

	// this doesn't cause a redraw.  Would be nice if it did.
	for (LDrawDirective *directive in [ldrawDelegate selectedObjects]) {
//        NSLog(@"directive: %@", directive);
		[directive sendMessageToObservers:LDrawObserverObservedChanged];
	}

	return dragOperation;

}//end draggingUpdated:


//========== draggingExited: ===================================================
//
// Purpose:		The drag has left the building.
//
//==============================================================================
- (void)draggingExited:(id <NSDraggingInfo>)sender
{
	[self concludeDragOperation:sender];

}//end draggingExited:


//========== performDragOperation: =============================================
//
// Purpose:		Okay, we're done. It's time to import the directives which are
//			    on the dragging pasteboard into the model itself.
//
// Notes:		Fortunately, we have already unpacked all the directives when
//			    dragging first entered the view, so all we need to do is move
//			    those directives from the file's drag list and dump them in the
//			    main model.
//
//==============================================================================
- (BOOL) performDragOperation:(id <NSDraggingInfo>)sender
{
	[self makeCurrentContext];

	id				file				= [self->renderer LDrawDirective];
	NSArray 		*directives 		= nil;
	LDrawView		*senderView 		= nil;
	LDrawDirective	*senderDirective	= nil;

	if([file respondsToSelector:@selector(draggingDirectives)])
	{
		directives = [file draggingDirectives];

		if([self->ldrawDelegate respondsToSelector:@selector(LDrawView:acceptDrop:directives:)])
		   [self->ldrawDelegate LDrawView:self acceptDrop:sender directives:directives];
	}

	if([[sender draggingSource] respondsToSelector:@selector(LDrawDirective)])
	{
		senderView      = [sender draggingSource];
		senderDirective = [senderView LDrawDirective];

		if(senderDirective == [self LDrawDirective])
			[senderView setDragEndedInOurDocument:YES];
	}

	return YES;

}//end performDragOperation:


//========== concludeDragOperation: ============================================
//
// Purpose:		The drag is accepted, imported, and over with. Clean up the
//			    display to remove the dragging directives from the display.
//
//==============================================================================
- (void)concludeDragOperation:(id <NSDraggingInfo>)sender
{
	[self makeCurrentContext];

	[self->sceneController endDragging];

}//end concludeDragOperation:


//========== draggingSession:sourceOperationMaskForDraggingContext: ============
//
// Purpose:     Required by NSDraggingSource protocol in modern macOS. Returns
//              the allowed drag operations for the given context.
//
//===============================================================================
- (NSDragOperation)		  draggingSession:(NSDraggingSession *)session
	sourceOperationMaskForDraggingContext:(NSDraggingContext)context
{
	if(context == NSDraggingContextWithinApplication)
		return NSDragOperationEvery;	// Allow all operations for local drags
	else
		return NSDragOperationCopy;		// Only allow copy for external drags

}//end draggingSession:sourceOperationMaskForDraggingContext:


//========== draggingSession:endedAtPoint:operation: ===========================
//
// Purpose:		The drag ended somewhere. Maybe it was here, maybe it wasn't.
//
//				If it ended in some other file, we need to instruct our delegate
//				to actually delete the dragged directives. When they are written
//				to the pasteboard, they are only hidden so that they can be
//				modified when the drag ends.
//
//==============================================================================
- (void)draggingSession:(NSDraggingSession *)session
		   endedAtPoint:(NSPoint)screenPoint
			  operation:(NSDragOperation)operation
{
	if([self->ldrawDelegate respondsToSelector:@selector(LDrawViewPartDragEnded:)])
	{
		[self->ldrawDelegate LDrawViewPartDragEnded:self];
	}

	// If the drag didn't wind up in one of the GPU views belonging to this
	// document, then we need to delete the part's ghost from our model.
	if(self->dragEndedInOurDocument == NO)
	{
		if([self->ldrawDelegate respondsToSelector:@selector(LDrawViewPartsWereDraggedIntoOblivion:)])
			[self->ldrawDelegate LDrawViewPartsWereDraggedIntoOblivion:self];
	}

	// When nobody else received the drag and nobody cares, the part is just
	// deleted and is gone forever. We bring the solemnity of this sad and
	// otherwise obscure passing to the user's attention by running that cute
	// little poof animation.
	if (	operation == NSDragOperationNone
		&&	[self->ldrawDelegate respondsToSelector:@selector(LDrawViewPartsWereDraggedIntoOblivion:)] )
	{
		NSShowAnimationEffect(NSAnimationEffectDisappearingItemDefault,
							  screenPoint, NSZeroSize, nil, NULL, NULL);
	}
}//end draggingSession:endedAtPoint:operation:


//========== wantsPeriodicDraggingUpdates ======================================
//
// Purpose:		By default, Cocoa gives us dragging updates even when nothing
//				updates. We don't want that.
//
//				By refusing periodic updates, we achieve deterministic dragging
//				behavior. Otherwise, parts can oscillate between two positions
//				when the mouse is held exactly halfway between two grid
//				positions.
//
//==============================================================================
- (BOOL) wantsPeriodicDraggingUpdates
{
	return NO;

}//end wantsPeriodicDraggingUpdates


#pragma mark -
#pragma mark MENUS
#pragma mark -

//========== validateMenuItem: =================================================
//
// Purpose:		We control our own contextual menu. Since all its actions point
//				into this class, this is where we manage the menu items.
//
//==============================================================================
- (BOOL) validateMenuItem:(NSMenuItem *)menuItem
{
	[self makeCurrentContext];

	// Check the appropriate item for the viewing angle. We have to check the
	// action selector here so as not to start checking other items like zoomIn:
	// that happen to have a tag which matches one of the viewing angles.)
	if([menuItem action] == @selector(viewOrientationSelected:))
	{
		if([menuItem tag] == [self->renderer viewOrientation])
			[menuItem setState:NSControlStateValueOff];
		else
			[menuItem setState:NSControlStateValueOff];

		return (self.locksTurning == NO);
	}

	return YES;
}//end validateMenuItem:


#pragma mark -
#pragma mark RENDERER DELEGATE
#pragma mark -


//========== LDrawRendererNeedsRedisplay: ====================================
//
// Purpose:		Request a redraw.
//
//==============================================================================
- (void) LDrawRendererNeedsRedisplay:(LDrawRenderer*)renderer
{
	[self setNeedsDisplay:YES];
}

//========== LDrawRenderer:mouseIsOverPoint:confidence: ========================
//
// Purpose:		Reflect the mouse coordinates in the UI.
//
//==============================================================================
- (void) LDrawRenderer:(LDrawRenderer*)renderer mouseIsOverPoint:(Point3)modelPoint confidence:(Tuple3)confidence
{
	if([self->ldrawDelegate respondsToSelector:@selector(LDrawView:mouseIsOverPoint:confidence:)])
	{
		[self->ldrawDelegate LDrawView:self mouseIsOverPoint:modelPoint confidence:confidence];
	}
}


//========== LDrawRendererMouseNotPositioning: =================================
//
// Purpose:		The mouse is no longer reflecting coordinates.
//
//==============================================================================
- (void) LDrawRendererMouseNotPositioning:(LDrawRenderer *)renderer
{
	if([self->ldrawDelegate respondsToSelector:@selector(LDrawViewMouseNotPositioning:)])
	{
		[self->ldrawDelegate LDrawViewMouseNotPositioning:self];
	}
}


//========== LDrawRendererPreferredPartTransform: ==============================
//
// Purpose:		Returns a preferred transform for new parts.
//
// Notes:		Returns the identity if we don't have a supporting delegate. Our
//				renderer won't be aware if our delegate doesn't support this
//				message. Double-delegate indirection is not a directly-supported
//				feature!
//
//==============================================================================
- (TransformComponents) LDrawRendererPreferredPartTransform:(LDrawRenderer*)renderer
{
	TransformComponents components = IdentityComponents;

	if([self->ldrawDelegate respondsToSelector:@selector(LDrawViewPreferredPartTransform:)])
	{
		components = [self->ldrawDelegate LDrawViewPreferredPartTransform:self];
	}

	return components;
}


//========== LDrawRenderer:wantsToSelectDirective:byExtendingSelection: ========
//
// Purpose:		Pass a selection notification on to our delegate.
//
//==============================================================================
- (void)   LDrawRenderer:(LDrawRenderer*)renderer
  wantsToSelectDirective:(LDrawDirective *)directiveToSelect
	byExtendingSelection:(BOOL)shouldExtend
{
	if([self->ldrawDelegate respondsToSelector:@selector(LDrawView:wantsToSelectDirective:byExtendingSelection:)])
	{
		[self->ldrawDelegate LDrawView:self wantsToSelectDirective:directiveToSelect byExtendingSelection:shouldExtend];
	}
}

//========== LDrawRenderer:wantsToSelectDirectives:selectMode ==================
//
// Purpose:		Pass a multi-selection notification on to our delegate.
//
//==============================================================================
- (void)    LDrawRenderer:(LDrawRenderer*)renderer
  wantsToSelectDirectives:(NSArray *)directivesToSelect
			selectionMode:(LDrawSelectionMode) selectionMode
{
	if([self->ldrawDelegate respondsToSelector:@selector(LDrawView:wantsToSelectDirectives:selectionMode:)])
	{
		[self->ldrawDelegate LDrawView:self wantsToSelectDirectives:directivesToSelect selectionMode:selectionMode];
	}
}

//========== markPreviousSelection ============================================
//
// Purpose:		Pass the start of multi-selection to our delegate.
//
//==============================================================================
- (void) markPreviousSelection:(LDrawRenderer*)renderer
{
	if([self->ldrawDelegate respondsToSelector:@selector(markPreviousSelection)])
		[self->ldrawDelegate markPreviousSelection];
}

//========== unmarkPreviousSelection ============================================
//
// Purpose:		Pass the end start of multi-selection to our delegate.
//
//==============================================================================
- (void) unmarkPreviousSelection:(LDrawRenderer*)renderer
{
	if([self->ldrawDelegate respondsToSelector:@selector(unmarkPreviousSelection)])
		[self->ldrawDelegate unmarkPreviousSelection];
}

//========== LDrawRenderer:willBeginDraggingHandle: ============================
//
// Purpose:		Pass the drag-begin notification on to the operating system
//				interface that can do something with it.
//
//==============================================================================
- (void)   LDrawRenderer:(LDrawRenderer*)renderer
 willBeginDraggingHandle:(LDrawDragHandle *)dragHandle
{
	if([self->ldrawDelegate respondsToSelector:@selector(LDrawView:willBeginDraggingHandle:)])
	{
		[self->ldrawDelegate LDrawView:self willBeginDraggingHandle:dragHandle];
	}
}


//========== LDrawRenderer:dragHandleDidMove: ==================================
//
// Purpose:		Pass the drag notification on to the operating system interface
//				that can do something with it.
//
//==============================================================================
- (void) LDrawRenderer:(LDrawRenderer*)renderer
	 dragHandleDidMove:(LDrawDragHandle *)dragHandle
{
	if([self->ldrawDelegate respondsToSelector:@selector(LDrawView:dragHandleDidMove:)])
	{
		[self->ldrawDelegate LDrawView:self dragHandleDidMove:dragHandle];
	}
}


#pragma mark -
#pragma mark NOTIFICATIONS
#pragma mark -


//========== backgroundColorDidChange: =========================================
//
// Purpose:		The global preference for the LDraw views' background color has
//				been changed. We need to update our display accordingly.
//
//==============================================================================
- (void) backgroundColorDidChange:(NSNotification *)notification
{
	[self takeBackgroundColorFromUserDefaults];

}//end backgroundColorDidChange:


//========== mouseToolDidChange: ===============================================
//
// Purpose:		Someone (likely our file) has notified us that it has changed,
//				and thus we need to redraw.
//
//				We also use this opportunity to grow the canvas if necessary.
//
//==============================================================================
- (void) mouseToolDidChange:(NSNotification *)notification
{
	[self resetCursor];

}//end mouseToolDidChange



#pragma mark -
#pragma mark UTILITIES
#pragma mark -

//========== restoreConfiguration ==============================================
//
// Purpose:		Restores the viewing configuration (such as camera location and
//				projection mode) based on data found in persistent storage. Only
//				has effect if an autosave name has been specified.
//
//==============================================================================
- (void) restoreConfiguration
{
	if(self->autosaveName != nil)
	{
		NSUserDefaults      *userDefaults       = [NSUserDefaults standardUserDefaults];
		NSString            *viewingAngleKey    = [LDrawPreferences
												   viewingAnglePreferenceKeyForAutosaveName:self->autosaveName];
		NSString            *projectionModeKey  = [LDrawPreferences
												   projectionModePreferenceKeyForAutosaveName:self->autosaveName];
		LDrawViewOrientation    orientation     = (LDrawViewOrientation)[userDefaults integerForKey:viewingAngleKey];
		LDrawProjectionMode projection          = (LDrawProjectionMode)[userDefaults integerForKey:projectionModeKey];

		// It's imperative to read the modes from defaults prior to calling this
		// methods, since -setViewOrientation automatically saves current values
		// back into defaults!
		[self setViewOrientation:orientation];
		[self setProjectionMode:projection];
	}

}//end restoreConfiguration


//========== saveConfiguration =================================================
//
// Purpose:		Saves the viewing configuration (such as camera location and
//				projection mode) into persistent storage. Only has effect if an
//				autosave name has been specified.
//
//==============================================================================
- (void) saveConfiguration
{
	[self makeCurrentContext];

	if(self->autosaveName != nil)
	{
		NSUserDefaults	*userDefaults		= [NSUserDefaults standardUserDefaults];
		NSString		*viewingAngleKey	= [LDrawPreferences
											   viewingAnglePreferenceKeyForAutosaveName:self->autosaveName];
		NSString		*projectionModeKey	= [LDrawPreferences
											   projectionModePreferenceKeyForAutosaveName:self->autosaveName];

		[userDefaults setInteger:[self->renderer viewOrientation]	forKey:viewingAngleKey];
		[userDefaults setInteger:[self->renderer projectionMode]	forKey:projectionModeKey];

		[userDefaults synchronize]; //because we may be quitting, we have to force this here.
	}

}//end saveConfiguration


//========== scrollCameraVisibleRectToPoint: ===================================
///
/// @abstract	Scrolls so the given point is the origin of the camera's
/// 			visibleRect. This is in the coordinate system of the boxes
/// 			passed to -reflectLogicalDocumentRect:visibleRect:.
///
//==============================================================================
- (void) scrollCameraVisibleRectToPoint:(Point2)visibleRectOrigin
{
	[self makeCurrentContext];
	[self->renderer scrollCameraVisibleRectToPoint:visibleRectOrigin];
}


//========== viewPointForModelPoint: ===========================================
//
// Purpose:		Where a model point lands in this view, in its own coordinates.
//
// Notes:		Used by overlays that have to stay put against the model rather
//				than the window, like the LPub3D page.
//
//==============================================================================
- (NSPoint) viewPointForModelPoint:(Point3)modelPoint
{
	[self makeCurrentContext];

	Point2 viewPoint = [self->renderer viewPointForModelPoint:modelPoint];

	return NSMakePoint(viewPoint.x, viewPoint.y);

}//end viewPointForModelPoint:


//========== modelPointForViewPoint:depthReferencePoint: =======================
//
// Purpose:		The model point drawn at a point of this view, as deep in the
//				model as the reference point.
//
// Notes:		Used to keep the place of something an overlay has put on
//				screen, like the middle of the LPub3D page.
//
//==============================================================================
- (Point3) modelPointForViewPoint:(NSPoint)viewPoint depthReferencePoint:(Point3)depthPoint
{
	[self makeCurrentContext];

	return [self->renderer modelPointForPoint:V2Make(viewPoint.x, viewPoint.y) depthReferencePoint:depthPoint];

}//end modelPointForViewPoint:depthReferencePoint:


//========== viewRectForModelPoints: ===========================================
//
// Purpose:		The rectangle around where these model points land in this
//				view. The points are Point3 values.
//
// Notes:		Used to find where an assembly is drawn, from the points its
//				parts reach furthest out to.
//
//==============================================================================
- (NSRect) viewRectForModelPoints:(NSData *)points
{
	[self makeCurrentContext];

	Box2 box = [self->renderer viewBoxForModelPoints:points.bytes count:points.length / sizeof(Point3)];

	return NSMakeRect(box.origin.x, box.origin.y, box.size.width, box.size.height);

}//end viewRectForModelPoints:


//========== viewPointsForModelPoints: =========================================
//
// Purpose:		Where each of these model points lands in this view. The points
//				are Point3 values, and the answer holds a Point2 for each.
//
// Notes:		Used to find the outline of what an arrow points at.
//
//==============================================================================
- (NSData *) viewPointsForModelPoints:(NSData *)points
{
	NSUInteger		 count		= points.length / sizeof(Point3);
	NSMutableData	*viewPoints	= [NSMutableData dataWithLength:count * sizeof(Point2)];

	[self makeCurrentContext];
	[self->renderer getViewPoints:viewPoints.mutableBytes forModelPoints:points.bytes count:count];

	return viewPoints;

}//end viewPointsForModelPoints:


//========== pointsPerLDUAtModelPoint: =========================================
//
// Purpose:		How many points one LDU covers on screen beside this model
//				point.
//
//==============================================================================
- (double) pointsPerLDUAtModelPoint:(Point3)modelPoint
{
	[self makeCurrentContext];

	return [self->renderer pointsPerLDUAtModelPoint:modelPoint];

}//end pointsPerLDUAtModelPoint:


//========== cameraBounds ======================================================
//
// Purpose:		The box the camera stands back from in place of what is drawn,
//				or InvalidBox.
//
//==============================================================================
- (Box3) cameraBounds
{
	return [self->renderer cameraBounds];

}//end cameraBounds


//========== setCameraBounds: ==================================================
//
// Purpose:		Has the camera stand back from this box instead of from what is
//				drawn. InvalidBox goes back to what is drawn.
//
//==============================================================================
- (void) setCameraBounds:(Box3)bounds
{
	[self makeCurrentContext];
	[self->renderer setCameraBounds:bounds];

}//end setCameraBounds:


//========== rotationCenter ====================================================
//
// Purpose:		The model point the camera turns around.
//
//==============================================================================
- (Point3) rotationCenter
{
	return [[self->renderer camera] rotationCenter];

}//end rotationCenter


//========== scrollModelPoint:toViewPoint: =====================================
//
// Purpose:		Scrolls so that the given model point lands on the given point
//				of this view.
//
// Notes:		For drawing that has to stay where it is while the camera turns
//				under it, like the LPub3D page.
//
//==============================================================================
- (void) scrollModelPoint:(Point3)modelPoint toViewPoint:(NSPoint)viewPoint
{
	Box2	viewport	= ZeroBox2;
	Point2	inViewport	= ZeroPoint2;

	[self makeCurrentContext];

	viewport = [self->renderer viewport];

	if(V2BoxWidth(viewport) <= 0.0 || V2BoxHeight(viewport) <= 0.0)
		return;

	// Uses the renderer's conversion, which flips y.
	inViewport = [self->renderer convertPointToViewport:V2Make(viewPoint.x, viewPoint.y)];

	[self->renderer scrollModelPoint:modelPoint
		 toViewportProportionalPoint:V2Make((inViewport.x - V2BoxMinX(viewport)) / V2BoxWidth(viewport),
											(inViewport.y - V2BoxMinY(viewport)) / V2BoxHeight(viewport))];

}//end scrollModelPoint:toViewPoint:


//========== scrollCenterToModelPoint: =========================================
//
// Purpose:		Scrolls the receiver (if it is inside a scroll view) so that
//				newCenter is at the center of the viewing area. newCenter is
//				given in LDraw model coordinates.
//
//==============================================================================
- (void) scrollCenterToModelPoint:(Point3)modelPoint
{
	[self makeCurrentContext];
	[self->renderer scrollCenterToModelPoint:modelPoint];
}


//========== backgroundColorFromUserDefaults ===================================
//
// Purpose:		The background color the user chose for the 3D views, or the
//				fallback when there is none.
//
//==============================================================================
+ (NSColor *) backgroundColorFromUserDefaults
{
	NSUserDefaults	*userDefaults	= [NSUserDefaults standardUserDefaults];
	NSColor			*newColor		= [userDefaults colorForKey:LDRAW_VIEWER_BACKGROUND_COLOR_KEY];

	if(newColor == nil)
	{
		switch([LDrawHostChrome colorFallbackForPreferenceKey:LDRAW_VIEWER_BACKGROUND_COLOR_KEY])
		{
			case LDrawHostColorFallbackControlBackground:
			default:
				newColor = [NSColor controlBackgroundColor];
				break;
		}
	}

	return newColor;

}//end backgroundColorFromUserDefaults


//========== takeBackgroundColorFromUserDefaults ===============================
//
// Purpose:		The user gets to choose a background color used throughout the
//				application. Read and use it here, unless a page color is set.
//
//==============================================================================
- (void) takeBackgroundColorFromUserDefaults
{
	[self setBackgroundColor:self.pageBackgroundColor ?: [LDrawView backgroundColorFromUserDefaults]];

}//end takeBackgroundColorFromUserDefaults


//========== setPageBackgroundColor: ===========================================
///
/// @abstract	Clears the view to this color instead of the user's, or to the
///				user's again for nil.
///
//==============================================================================
- (void) setPageBackgroundColor:(nullable NSColor *)color
{
	if (color == self->_pageBackgroundColor || [color isEqual:self->_pageBackgroundColor]) {
		return;
	}

	self->_pageBackgroundColor = [color copy];
	[self takeBackgroundColorFromUserDefaults];

}//end setPageBackgroundColor:


//========== outlineWidth ======================================================
- (CGFloat) outlineWidth
{
	return [self->renderer outlineWidth];

}//end outlineWidth


//========== setOutlineWidth: ==================================================
///
/// @abstract	Outlines the parts this many points wide, as on a printed page.
///				0 goes back to the usual edge lines.
///
//==============================================================================
- (void) setOutlineWidth:(CGFloat)width
{
	[self makeCurrentContext];
	[self->renderer setOutlineWidth:width];

}//end setOutlineWidth:


//========== setPlainDragPans: =================================================
///
/// @abstract	Has a plain drag pan, or select and move parts again. The
///				cursor shows which.
///
//==============================================================================
- (void) setPlainDragPans:(BOOL)flag
{
	if (flag == self->_plainDragPans) {
		return;
	}

	self->_plainDragPans = flag;
	[self resetCursor];

}//end setPlainDragPans:


//========== setLocksTurning: ==================================================
- (void) setLocksTurning:(BOOL)flag
{
	if (flag == self->_locksTurning) {
		return;
	}

	self->_locksTurning = flag;
	[self resetCursor];

}//end setLocksTurning:


//========== setLockedTurnCursor:inRect: =======================================
///
/// @abstract	Sets the cursor the Spin tool shows over a rect while turning is
///				locked. The cursor rects are made again only when the Spin tool
///				shows it now. A change of tool makes them again anyway.
///
//==============================================================================
- (void) setLockedTurnCursor:(NSCursor *)cursor inRect:(NSRect)rect
{
	if (cursor == self->_lockedTurnCursor && NSEqualRects(rect, self->_lockedTurnCursorRect)) {
		return;
	}

	self->_lockedTurnCursor		= cursor;
	self->_lockedTurnCursorRect	= rect;

	if (self.locksTurning && [self effectiveToolMode] == LDrawToolModeSpin) {
		[self resetCursor];
	}

}//end setLockedTurnCursor:inRect:


//========== effectiveToolMode =================================================
///
/// @abstract	The tool the mouse acts as: the palette's, but the hand where a
///				plain drag pans. The eraser pans too, so no part is deleted.
///
//==============================================================================
- (LDrawToolMode) effectiveToolMode
{
	LDrawToolMode toolMode = [ToolPalette toolMode];

	if (self.plainDragPans
		&& (toolMode == LDrawToolModeRotateSelect || toolMode == LDrawToolModeEraser)) {
		return LDrawToolModePanScroll;
	}

	return toolMode;

}//end effectiveToolMode


//========== postCameraDidChange ===============================================
//
// Purpose:		Tells overlays the camera turned.
//
// Notes:		A turn keeps the visible rect, so
//				-reflectLogicalDocumentRect:visibleRect: does not post for it.
//
//==============================================================================
- (void) postCameraDidChange
{
	[[NSNotificationCenter defaultCenter] postNotificationName:LDrawViewCameraDidChangeNotification
														object:self];

}//end postCameraDidChange


#pragma mark -
#pragma mark LDrawGLCameraScroller
#pragma mark -


//========== reflectLogicalDocumentSize:viewportRect: ==========================
//
// Purpose:		Changes the size of the document.
//
// Notes:		The camera calls this to request that the document size change;
//				the change in document size by NS will adjust scroll bars, etc.
//
//==============================================================================
- (void) reflectLogicalDocumentRect:(Box2)newDocumentRect visibleRect:(Box2)visibleRect
{
	// Every zoom and scroll comes through here, so tell overlays the camera
	// moved. Observers must defer their work: this runs inside a camera
	// update.
	if(V2EqualBoxes(visibleRect, self->lastReportedVisibleRect) == NO)
	{
		self->lastReportedVisibleRect = visibleRect;

		[[NSNotificationCenter defaultCenter] postNotificationName:LDrawViewCameraDidChangeNotification
															object:self];
	}

	LDrawViewerContainer* enclosingContainer = nil;

	NSView* superview = self.superview;
	while(superview != nil)
	{
		if([superview isKindOfClass:[LDrawViewerContainer class]])
		{
			enclosingContainer = (LDrawViewerContainer*)superview;
			break;
		}
		superview = superview.superview;
	}

	// The container has the opportunity to display scroll bars to reflect our
	// document position. This should not result in ANY changes to the viewport.
	[enclosingContainer reflectLogicalDocumentRect:newDocumentRect visibleRect:visibleRect];
}


//========== setScaleFactor: ===================================================
//
// Purpose:		This sets the scaling factor on our scrolling view.
//
// NoteS:		The camera calls this to request that a scaling factor be
//				induced in NS's view system.  This makes the scale of the
//				parent view and the document different; the scroll bars adjust
//				appropriately.
//
//				(For all pratical purposes, scaling down the doc makes the size
//				of our scrolled content smaller - but the frame of the actual
//				GL view does not change because it is always in model
//				coordinates.)
//
//==============================================================================
- (void)	reflectScaleFactor:(CGFloat)newScaleFactor
{
	assert(newScaleFactor > 0.0);
	assert(!isnan(newScaleFactor));

	// update KVO
	[self willChangeValueForKey:@"zoomPercentage"];
	[self didChangeValueForKey:@"zoomPercentage"];
}


#pragma mark -
#pragma mark DESTRUCTOR
#pragma mark -

//========== dealloc ===========================================================
//
// Purpose:		glFinishForever();
//
//==============================================================================
- (void) dealloc
{
	[self saveConfiguration];

	[[NSNotificationCenter defaultCenter] removeObserver:self];

	[focusRingView	setFocusSource:nil];

	topLevelObjects = nil;

}//end dealloc


@end

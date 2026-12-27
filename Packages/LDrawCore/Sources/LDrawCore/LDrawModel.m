//==============================================================================
//
//  File:       LDrawModel.m
//  Package:    LDrawCore
//
//  Purpose:    Represents a collection of Lego bricks that form a single model.
//
//              LDrawCore imposes an arbitrary requirement that a model be
//              composed of a series of steps. Each model must have at least one
//              step in it, and only LDrawSteps can be put into the model's
//              subdirective array. Each LDraw model contains at least one step
//              even if it contains no 0 STEP commands, since the final step in
//              the model is not required to have step marker.
//
//  Created by Allen Smith on 2/19/05.
//  Copyright (c) 2005. All rights reserved.
//
//==============================================================================

#import <LDrawCore/LDrawModel.h>

#import <string.h>

#import <LDrawCore/LDrawColorLibrary.h>
#import <LDrawCore/LDrawColor.h>
#import <LDrawCore/LDrawConditionalLine.h>
#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawGroupable.h>
#import <LDrawCore/LDrawKeys.h>
#import <LDrawCore/LDrawKeywords.h>
#import <LDrawCore/LDrawLine.h>
#import <LDrawCore/LDrawMetaCommand.h>
#import <LDrawCore/LDrawLocalization.h>
#import <LDrawCore/LDrawLSynthDirective.h>
#import <LDrawCore/LDrawQuadrilateral.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawCore/LDrawTriangle.h>
#import <LDrawCore/LDrawUtilities.h>
#import <LDrawCore/NSString+LDraw.h>

// This disables culling and box approximations for small bricks.  Normally
// we want this on, but for the purpose of measuring heads-up video card
// performance we don't want small bricks to get lost...if we do, the exact
// window size is going to change the rendering load, making it difficult to
// get good metrics on laptops with small screens.
// (If we zoom in to avoid culling by size, the large model will be offscreen
// and the off-screen bricks are culled!

#define NO_CULL_SMALL_BRICKS 1

// Host-injected; see +setHidesRemovedGroupsInStepDisplay:. Hiding is the
// default so that a file which removes a group looks the same in Bricksmith as
// it does in LPub before the host has pushed anything.
static BOOL HidesRemovedGroupsInStepDisplay = YES;

// Host-injected; see +setShowsRemovedGroupsAsGhosts:. Off by default, because
// dropping a removed group outright is what LPub does.
static BOOL ShowsRemovedGroupsAsGhosts = NO;

// Host-injected; see +setGhostsPreviousSteps:. Off by default: a step display
// that shows the assembly solid is what Bricksmith has always done.
static BOOL GhostsPreviousSteps = NO;

// Host-injected; see +setGhostAlpha:. Shared by both kinds of ghost, so that
// "how faint a ghost is" is one answer rather than one per feature.
static float GhostAlpha = LDRAW_DEFAULT_GHOST_ALPHA;


@implementation LDrawModel


#pragma mark -
#pragma mark CONFIGURATION
#pragma mark -

//---------- hidesRemovedGroupsInStepDisplay -------------------------[static]--
///
/// @abstract	Whether step display honors `0 !LPUB REMOVE GROUP`.
///
//------------------------------------------------------------------------------
+ (BOOL) hidesRemovedGroupsInStepDisplay
{
	return HidesRemovedGroupsInStepDisplay;

}//end hidesRemovedGroupsInStepDisplay


//---------- setHidesRemovedGroupsInStepDisplay: ---------------------[static]--
///
/// @abstract	Sets whether step display honors `0 !LPUB REMOVE GROUP`. All
///				mode honors them either way.
///
///				Turning this off keeps a removed group on screen while stepping
///				through the build, which is what you want when the group is
///				what you are editing.
///
/// @discussion	Models notice the change on their own -- each remembers which
///				setting it last derived under -- but nothing repaints by
///				itself, hence the notification for open documents.
///
//------------------------------------------------------------------------------
+ (void) setHidesRemovedGroupsInStepDisplay:(BOOL)flag
{
	if(HidesRemovedGroupsInStepDisplay != flag)
	{
		HidesRemovedGroupsInStepDisplay = flag;

		[[NSNotificationCenter defaultCenter] postNotificationName:LDrawGroupSuppressionDidChangeNotification
															object:nil];
	}

}//end setHidesRemovedGroupsInStepDisplay:


//---------- showsRemovedGroupsAsGhosts ------------------------------[static]--
///
/// @abstract	Whether All mode draws a removed group translucent instead of
///				dropping it.
///
//------------------------------------------------------------------------------
+ (BOOL) showsRemovedGroupsAsGhosts
{
	return ShowsRemovedGroupsAsGhosts;

}//end showsRemovedGroupsAsGhosts


//---------- setShowsRemovedGroupsAsGhosts: --------------------------[static]--
///
/// @abstract	Sets whether All mode draws a removed group translucent instead
///				of dropping it. Step display is unaffected -- there the group
///				is either fully drawn or gone, per
///				+setHidesRemovedGroupsInStepDisplay:.
///
///				A ghost still counts for bounds and picking, so it can be
///				clicked and edited while the rest of the model reads normally.
///
//------------------------------------------------------------------------------
+ (void) setShowsRemovedGroupsAsGhosts:(BOOL)flag
{
	if(ShowsRemovedGroupsAsGhosts != flag)
	{
		ShowsRemovedGroupsAsGhosts = flag;

		[[NSNotificationCenter defaultCenter] postNotificationName:LDrawGroupSuppressionDidChangeNotification
															object:nil];
	}

}//end setShowsRemovedGroupsAsGhosts:


//---------- ghostsPreviousSteps -------------------------------------[static]--
///
/// @abstract	Whether step display draws the steps already built as
///				translucent ghosts.
///
//------------------------------------------------------------------------------
+ (BOOL) ghostsPreviousSteps
{
	return GhostsPreviousSteps;

}//end ghostsPreviousSteps


//---------- setGhostsPreviousSteps: ---------------------------------[static]--
///
/// @abstract	Sets whether step display fades everything built before the step
///				on display, leaving that step the only solid thing on screen.
///
///				This is a reading aid for following a build: the parts the
///				current step adds stand out against the assembly they go onto,
///				which stays on screen for context rather than disappearing.
///
///				All mode is unaffected -- it has no "current" step to single
///				out.
///
/// @discussion	A ghosted step is faded at draw time only. It still counts for
///				bounds and picking, so earlier parts stay clickable and
///				editable; nothing about the model changes.
///
//------------------------------------------------------------------------------
+ (void) setGhostsPreviousSteps:(BOOL)flag
{
	if(GhostsPreviousSteps != flag)
	{
		GhostsPreviousSteps = flag;

		[[NSNotificationCenter defaultCenter] postNotificationName:LDrawStepGhostingDidChangeNotification
															object:nil];
	}

}//end setGhostsPreviousSteps:


//---------- ghostAlpha ----------------------------------------------[static]--
///
/// @abstract	How solid a ghost draws, for both kinds -- a removed MLCAD group
///				and a step already built.
///
//------------------------------------------------------------------------------
+ (float) ghostAlpha
{
	return GhostAlpha;

}//end ghostAlpha


//---------- setGhostAlpha: ------------------------------------------[static]--
///
/// @abstract	Sets how solid a ghost draws. One value covers both kinds of
///				ghost: how faint a see-through part should be is a matter of
///				taste about the display, not about why the part is ghosted.
///
/// @discussion	Clamped to LDRAW_MIN_GHOST_ALPHA...LDRAW_MAX_GHOST_ALPHA. The
///				renderers scale a ghost's alpha by this, so 0 would leave
///				nothing on screen at all and 1 would defeat the point -- and
///				neither is something a stored preference should be able to
///				produce.
///
//------------------------------------------------------------------------------
+ (void) setGhostAlpha:(float)alpha
{
	float	clamped	= MAX(LDRAW_MIN_GHOST_ALPHA, MIN(LDRAW_MAX_GHOST_ALPHA, alpha));

	if(GhostAlpha != clamped)
	{
		GhostAlpha = clamped;

		[[NSNotificationCenter defaultCenter] postNotificationName:LDrawGhostAlphaDidChangeNotification
															object:nil];
	}

}//end setGhostAlpha:


#pragma mark -
#pragma mark INITIALIZATION
#pragma mark -

//---------- model ---------------------------------------------------[static]--
//
// Purpose:		Creates a new model ready to be edited.
//
//------------------------------------------------------------------------------
+ (id) model
{
	LDrawModel *newModel = [[[self class] alloc] init];

	//Then fill it up with useful initial attributes
	[newModel setModelDescription:[LDrawLocalization stringForKey:@"UntitledModel"]];
	[newModel setFileName:@""];

	[newModel setAuthor:[LDrawUtilities defaultAuthor]];

	//Need to create a blank step.
	[newModel addStep];

	return newModel;

}//end model


//========== init ==============================================================
//
// Purpose:		Creates a new, completely blank model file.
//
//==============================================================================
- (instancetype) init
{
	self = [super init];

	self->colorLibrary  = [[LDrawColorLibrary alloc] init];
	self->cachedBounds = InvalidBox;
	[self setModelDescription:@""];
	[self setFileName:@""];
	[self setAuthor:@""];

	[self setStepDisplay:NO];

	return self;

}//end init


//========== initWithLines:inRange:parentGroup: ================================
//
// Purpose:		Creates a new model file based on the lines from a file.
//				These lines of strings should only describe one model, not
//				multiple ones.
//
//				This method divides the model into steps. A step may be ended
//				by:
//					* a 0 STEP line
//					* a 0 ROTSTEP line
//					* the end of the file
//
//				A STEP or ROTSTEP command is part of the step they end, so they
//				are the last line IN the step.
//
//				The final step marker is optional. Thus a file that has no step
//				markers still has one step.
//
//==============================================================================
- (instancetype) initWithLines:(NSArray *)lines
					   inRange:(NSRange)range
				   parentGroup:(dispatch_group_t)parentGroup
{
	NSUInteger			contentStartIndex	= 0;
	NSRange				stepRange			= range;
	NSUInteger			maxLineIndex		= 0;
	NSUInteger			insertIndex			= 0;
	__strong LDrawStep	**substeps			= NULL;

	//Start with a nice blank model.
	self = [super initWithLines:lines inRange:range parentGroup:parentGroup];
	self->cachedBounds = InvalidBox;

	// Creation a C array of retained pointers under ARC
	// (see Transitioning to ARC Release Notes for details)
	substeps = (__strong LDrawStep **)calloc(range.length, sizeof(LDrawStep *));

	//Try and get the header out of the file. If it's there, the lines returned
	// will not contain it.
	contentStartIndex   = [self parseHeaderFromLines:lines beginningAtIndex:range.location];
	maxLineIndex        = NSMaxRange(range) - 1;

	// Parse out steps. Each time we run into a new 0 STEP command, we finish
	// the current step.
	do
	{
		stepRange   = [LDrawStep rangeOfDirectiveBeginningAtIndex:contentStartIndex
														  inLines:lines
														 maxIndex:maxLineIndex];
		LDrawStep * newStep   = [[LDrawStep alloc] initWithLines:lines inRange:stepRange parentGroup:NULL];
		substeps[insertIndex] = newStep;
		++insertIndex;

		contentStartIndex = NSMaxRange(stepRange);

	}
	while(contentStartIndex < NSMaxRange(range));

	NSUInteger      counter				= 0;
	for(counter = 0; counter < insertIndex; counter++)
	{
		LDrawStep * step = substeps[counter];

		[self addStep:step];

		// Tell ARC to release the object
		substeps[counter] = nil;
	}

	free(substeps);

	// Degenerate case: utterly empty file. Create one empty step, because it is
	// illegal to have a 0-step model here.
	if([[self steps] count] == 0)
	{
		[self addStep];
	}
	return self;

}//end initWithLines:inRange:


//========== initWithCoder: ====================================================
//
// Purpose:		Reads a representation of this object from the given coder,
//				which is assumed to always be a keyed decoder. This allows us to
//				read and write LDraw objects as NSData.
//
//==============================================================================
- (instancetype) initWithCoder:(NSCoder *)decoder
{
	self = [super initWithCoder:decoder];
	self->cachedBounds = InvalidBox;
	[self invalCache:CacheFlagBounds];

	modelDescription	= [decoder decodeObjectForKey:@"modelDescription"];
	fileName			= [decoder decodeObjectForKey:@"fileName"];
	author				= [decoder decodeObjectForKey:@"author"];

	return self;

}//end initWithCoder:


//========== encodeWithCoder: ==================================================
//
// Purpose:		Writes a representation of this object to the given coder,
//				which is assumed to always be a keyed decoder. This allows us to
//				read and write LDraw objects as NSData.
//
//==============================================================================
- (void)encodeWithCoder:(NSCoder *)encoder
{
	[super encodeWithCoder:encoder];

	[encoder encodeObject:modelDescription	forKey:@"modelDescription"];
	[encoder encodeObject:fileName			forKey:@"fileName"];
	[encoder encodeObject:author			forKey:@"author"];

}//end encodeWithCoder:


//========== copyWithZone: =====================================================
//
// Purpose:		Returns a duplicate of this file.
//
//==============================================================================
- (id) copyWithZone:(NSZone *)zone
{
	LDrawModel *copied = (LDrawModel *)[super copyWithZone:zone];
	copied->cachedBounds = cachedBounds;

	[copied setModelDescription:[self modelDescription]];
	[copied setFileName:[self fileName]];
	[copied setAuthor:[self author]];

	[copied setStepDisplay:[self stepDisplay]];
	[copied setMaximumStepIndexForStepDisplay:[self maximumStepIndexForStepDisplay]];

	//I don't think we care about the cached bounds.

	return copied;

}//end copyWithZone:


#pragma mark -
#pragma mark DIRECTIVES
#pragma mark -

//========== meshWithRenderer: =================================================
//
// Purpose:		The display list of the model's own primitives, made now if
//				there is none or it is out of date. NULL if it has none.
//
//==============================================================================
- (LDrawMeshHandle) meshWithRenderer:(id<LDrawCoreRenderer>)renderer
{
	// DL cache control: we may have to throw out our old DL if it has gone
	// stale. EITHER WAY we mark our DL bit as validated per the rules of
	// the observable protocol.
	if(dl)
	{
		if([self revalCache:DisplayList] == DisplayList)
		{
			dl_dtor(dl);
			dl_dtor = NULL;
			dl = NULL;
		}
	} else
		[self revalCache:DisplayList];

	// Now: if we do not have a DL (no DL or we threw it out because it
	// was invalid) build one now: get a collector and call "collect" on
	// ourselves, which will walk our tree picking up primitives.
	if(!dl)
	{
		id<LDrawCollector> collector = [renderer beginDL];
		[self collectSelf:collector];
		[renderer endDL:&dl cleanupFunc:&dl_dtor];
	}

	return dl;

}//end meshWithRenderer:


//========== drawSelf: ===========================================================
//
// Purpose:		Draw this directive and its subdirectives by calling APIs on
//				the passed in renderer, then calling drawSelf on children.
//
// Notes:		The LDrawModel serves as the display-list holder for all
//				primitives directly "underneath" it.  Thus when we hit drawSelf
//				We revalidate our DL and then just draw it.
//
//				"Our" DL is a DL containing only the mesh primtiives DIRECTLY
//				underneath us.  Triangles that are part of a model that is
//				referenced by a PART underneath us are not collected - that is,
//				collection is not recursive.  We count on the library being
//				flattened to ensure one VBO per library part.
//
//================================================================================
- (void) drawSelf:(id<LDrawCoreRenderer>)renderer
{
	// Before anything else: settle which MLCAD groups an !LPUB REMOVE GROUP
	// drops. This may dirty our bounds and display list, so it has to happen
	// ahead of the cull check and the DL revalidation below.
	[self updateGroupSuppressionIfNeeded];

	// First: cull check!  In my last perf look, draw time was bottlenecked
	// on the GPU not eating data fast enough, _not_ on CPU.  So burning a
	// tiny bit of CPU time per part to cull draw calls is a win!

	#if !NO_CULL_SMALL_BRICKS

	Box3	my_bounds = [self boundingBox3];

	float	minxyz[3] = { my_bounds.min.x, my_bounds.min.y, my_bounds.min.z };
	float	maxxyz[3] = { my_bounds.max.x, my_bounds.max.y, my_bounds.max.z };

	int cull_result = [renderer checkCull:minxyz to:maxxyz];

	if(cull_result == cull_skip)
		return;

	if(cull_result == cull_box)
	{
		[renderer drawBoxFrom:minxyz to:maxxyz];
		return;
	}

	#endif

	[self meshWithRenderer:renderer];

	// Finally: if we have a DL (cached or brand new, draw it!!)
	if(dl)
		[renderer drawDL:dl];

	if (!isOptimized)
	{
		// Slow stuff part 1, skipped on library parts for speed.

		// First: recurse the 'drawSelf message.  This is needed for:
		// - Parts, which draw, not collect and
		// - Drag handles for selected primitives.
		// Library parts are guaranteed to be only steps of primitives,
		// so there is no need for this.

		NSArray     *steps              = [self subdirectives];
		NSUInteger  maxIndex            = [self maxStepIndexToOutput];
		LDrawStep   *currentDirective   = nil;
		NSUInteger  counter             = 0;

		// Step display can fade everything already built so that only the step
		// on display reads as solid; see +setGhostsPreviousSteps:. One push
		// spans every earlier step rather than one per step, so the assembly
		// blends as a single translucent mass instead of each step showing
		// through the next.
		//
		// This fades the parts a step places, which is what a step is made of.
		// Raw primitives written straight into a step -- authoring a part file
		// that has steps in it -- go into the model's own display list above,
		// which is one mesh for every step on display and is shared by every
		// reference to this model, so there is nothing to fade them separately
		// by.
		BOOL		ghostEarlierSteps	= [self drawsPreviousStepsAsGhosts];

		if(ghostEarlierSteps)
			[renderer pushAlphaModulation:[self alphaOfPreviousSteps]];

		for(counter = 0; counter <= maxIndex; counter++)
		{
			// The step on display is the last one output, and it draws at full
			// strength.
			if(ghostEarlierSteps && counter == maxIndex)
				[renderer popAlphaModulation];

			currentDirective = steps[counter];
			[currentDirective drawSelf:renderer];
		}

		// And: if we are currently dragging directives, those
		// directives were skipped in the cases above.  So we
		// do something a little scary.  We build a temporary
		// DL for those directives, draw the DL and nuke them.
		// We ALSO pass drawSelf message.
		//
		// This isn't terrible unless we are dragging a huge
		// number of raw primitives.

		if(self->draggingDirectives != nil)
		{
			LDrawMeshHandle			drag_dl = NULL;
			LDrawMeshCleanup_f		drag_dl_dtor = NULL;

			id<LDrawCollector> collector = [renderer beginDL];
			[self->draggingDirectives collectSelf:collector];
			[renderer endDL:&drag_dl cleanupFunc:&drag_dl_dtor];

			if(drag_dl)
			{
				[renderer drawDL:drag_dl];
				drag_dl_dtor(drag_dl);
			}

			[self->draggingDirectives drawSelf:renderer];
		}

	}
}//drawSelf:


//========== collectSelf: ========================================================
//
// Purpose:		Collect self is called on each directive by its parents to
//				accumulate _mesh_ data into a display list for later drawing.
//				The collector protocol passed in is some object capable of
//				remembering the collectable data.
//
//				Models simply recurse to their steps.
//
// Notes:		We do NOT revalidate our display list, because we do not expect
//				to hit this case from a 'parent'.  Rather, we expect a part to
//				call "draw" on us (a model) and then we bulid our OWN DL.
//
//				See drawSelf: implementation above for cached DL handling!
//
//================================================================================
- (void) collectSelf:(id<LDrawCollector>)renderer
{
	[self updateGroupSuppressionIfNeeded];

	NSArray     *steps              = [self subdirectives];
	NSUInteger  maxIndex            = [self maxStepIndexToOutput];
	LDrawStep   *currentDirective   = nil;
	NSUInteger  counter             = 0;

	// Draw all the steps in the model
	for(counter = 0; counter <= maxIndex; counter++)
	{
		currentDirective = steps[counter];
		[currentDirective collectSelf:renderer];
	}
}//end collectSelf:


//========== debugDrawBoundingBox ==============================================
//
// Purpose:		Draw a translucent visualization of our bounding box to test
//				bounding box caching.
//
//==============================================================================
- (void) debugDrawBoundingBox
{
	[self updateGroupSuppressionIfNeeded];

	NSArray     *steps              = [self subdirectives];
	NSUInteger  maxIndex            = [self maxStepIndexToOutput];
	LDrawStep   *currentDirective   = nil;
	NSUInteger  counter             = 0;

	// Draw all the steps in the model
	for(counter = 0; counter <= maxIndex; counter++)
	{
		currentDirective = steps[counter];
		[currentDirective debugDrawBoundingBox];
	}

	[super debugDrawBoundingBox];
}//end debugDrawBoundingBox


//========== hitTest:transform:viewScale:boundsOnly:creditObject:hits: =======
//
// Purpose:		Hit-test the geometry.
//
//==============================================================================
- (void) hitTest:(Ray3)pickRay
	   transform:(Matrix4)transform
	   viewScale:(float)scaleFactor
	  boundsOnly:(BOOL)boundsOnly
	creditObject:(id)creditObject
			hits:(NSMutableDictionary *)hits
{
	[self updateGroupSuppressionIfNeeded];

	NSArray     *steps              = [self subdirectives];
	NSUInteger  maxIndex            = [self maxStepIndexToOutput];
	LDrawStep   *currentDirective   = nil;
	NSUInteger  counter             = 0;

	// Draw all the steps in the model
	for(counter = 0; counter <= maxIndex; counter++)
	{
		currentDirective = steps[counter];
		[currentDirective hitTest:pickRay
						transform:transform
						viewScale:scaleFactor
					   boundsOnly:boundsOnly
					 creditObject:creditObject
							 hits:hits];
	}
}//end hitTest:transform:viewScale:boundsOnly:creditObject:hits:


//========== boxTest:transform:boundsOnly:creditObject:hits: ===================
//
// Purpose:		Check for intersections with screen-space geometry.
//
//==============================================================================
- (BOOL)    boxTest:(Box2)bounds
		  transform:(Matrix4)transform
		 boundsOnly:(BOOL)boundsOnly
	   creditObject:(id)creditObject
			   hits:(NSMutableSet *)hits
{
	[self updateGroupSuppressionIfNeeded];

	if(!VolumeCanIntersectBox(
						[self boundingBox3],
						transform,
						bounds))
	{
		return FALSE;
	}

	NSArray     *steps              = [self subdirectives];
	NSUInteger  maxIndex            = [self maxStepIndexToOutput];
	LDrawStep   *currentDirective   = nil;
	NSUInteger  counter             = 0;

	// Draw all the steps in the model
	for(counter = 0; counter <= maxIndex; counter++)
	{
		currentDirective = steps[counter];
		if([currentDirective boxTest:bounds
						   transform:transform
						  boundsOnly:boundsOnly
						creditObject:creditObject
								hits:hits])
			if(creditObject != nil)
				return TRUE;
	}
	return FALSE;
}//end boxTest:transform:boundsOnly:creditObject:hits:


//========== depthTest:inBox:transform:creditObject:bestObject:bestDepth:=======
//
// Purpose:		depthTest finds the closest primitive (in screen space)
//				overlapping a given point, as well as its device coordinate
//				depth.
//
//==============================================================================
- (void)	depthTest:(Point2) pt
				inBox:(Box2)bounds
			transform:(Matrix4)transform
		 creditObject:(id)creditObject
		   bestObject:(id *)bestObject
			bestDepth:(float *)bestDepth
{
	[self updateGroupSuppressionIfNeeded];

	if(!VolumeCanIntersectPoint([self boundingBox3], transform, bounds, *bestDepth)) {
		return;
	}

	NSArray     *steps              = [self subdirectives];
	NSUInteger  maxIndex            = [self maxStepIndexToOutput];
	LDrawStep   *currentDirective   = nil;
	NSUInteger  counter             = 0;

	// Draw all the steps in the model
	for(counter = 0; counter <= maxIndex; counter++)
	{
		currentDirective = steps[counter];
		[currentDirective depthTest:pt
							  inBox:bounds
						  transform:transform
					   creditObject:creditObject
						 bestObject:bestObject
						  bestDepth:bestDepth];
	}
}//end depthTest:inBox:transform:creditObject:bestObject:bestDepth:


//========== write =============================================================
//
// Purpose:		Writes out the MPD submodel, wrapped in the MPD file commands.
//
//==============================================================================
- (NSString *) write
{
	NSString        *CRLF           = [NSString CRLF]; //we need a DOS line-end marker, because
														//LDraw is predominantly DOS-based.
	NSMutableString *written        = [NSMutableString string];
	NSArray         *steps          = [self subdirectives];
	NSUInteger      numberSteps     = [steps count];
	LDrawStep       *currentStep    = nil;
	NSString        *stepOutput     = nil;
	NSUInteger      counter         = 0;

	//Write out the file header in all of its irritating glory.
	[written appendFormat:@"0 %@%@", [self modelDescription], CRLF];
	[written appendFormat:@"0 %@ %@%@", LDRAW_HEADER_NAME, [self fileName], CRLF];
	[written appendFormat:@"0 %@ %@%@", LDRAW_HEADER_AUTHOR, [self author], CRLF];

	//Write out all the steps in the file.
	for(counter = 0; counter < numberSteps; counter++)
	{
		currentStep = steps[counter];

		// Omit the 0 STEP command for 1-step models, which probably aren't
		// being built with steps in mind anyway.
		if(numberSteps == 1)
			stepOutput = [currentStep writeWithStepCommand:NO];
		else
			stepOutput = [currentStep write];

		[written appendFormat:@"%@%@", stepOutput, CRLF];
	}

	//Now remove that last CRLF.
	[written deleteCharactersInRange:NSMakeRange([written length] - [CRLF length], [CRLF length])];

	return written;

}//end write


#pragma mark -
#pragma mark DISPLAY
#pragma mark -

//========== browsingDescription ===============================================
//
// Purpose:		Returns a representation of the directive as a short string
//				which can be presented to the user.
//
//==============================================================================
- (NSString *) browsingDescription
{
	return [self modelDescription];

}//end browsingDescription


//========== iconName ==========================================================
//
// Purpose:		Returns the name of image file used to display this kind of
//				object, or nil if there is no icon.
//
//==============================================================================
- (NSString *) iconName
{
	return @"Document";

}//end iconName


#pragma mark -
#pragma mark ACCESSORS
#pragma mark -

//========== boundingBox3 ======================================================
//
// Purpose:		Returns the minimum and maximum points of the box which
//				perfectly contains this object.
//
//				We optimize this calculation on models whose dimensions are
//				known to be constant--parts from the library, for instance.
//
//==============================================================================
- (Box3) boundingBox3
{
	Box3 totalBounds	= InvalidBox;
	Box3 draggingBounds	= InvalidBox;

	// Suppressed elements report no bounds, so settle suppression before we
	// decide whether the cached bounds are still good.
	[self updateGroupSuppressionIfNeeded];

	if([self revalCache:CacheFlagBounds] == CacheFlagBounds)
	{
		cachedBounds = InvalidBox;

		NSArray     *steps              = [self subdirectives];
		NSUInteger  maxIndex            = [self maxStepIndexToOutput];
		LDrawStep   *currentDirective   = nil;
		NSUInteger  counter             = 0;
		// Draw all the steps in the model
		for(counter = 0; counter <= maxIndex; counter++)
		{
			currentDirective = steps[counter];
			cachedBounds = V3UnionBox(cachedBounds, [currentDirective boundingBox3]);
		}
	}
	totalBounds = cachedBounds;

	// If drag-and-drop objects are present, add them into the bounds.
	if(self->draggingDirectives != nil)
	{
		draggingBounds	= [LDrawUtilities boundingBox3ForDirectives:[self->draggingDirectives subdirectives]];
		totalBounds		= V3UnionBox(draggingBounds, totalBounds);
	}

	return totalBounds;

}//end boundingBox3


//========== projectedBoundingBoxWithModelView:projection:view: ================
//
// Purpose:		Returns the 2D projection (ignore the z) of the bounds of the
//				steps on display, the same steps -boundingBox3 counts. Zoom to
//				fit uses it.
//
//==============================================================================
- (Box3) projectedBoundingBoxWithModelView:(Matrix4)modelView
								projection:(Matrix4)projection
									  view:(Box2)viewport
{
	Box3		bounds		= InvalidBox;
	Box3		stepBounds	= InvalidBox;
	NSArray		*steps		= [self subdirectives];
	NSUInteger	maxIndex	= [self maxStepIndexToOutput];
	NSUInteger	counter		= 0;

	// Suppressed elements report no bounds, as in -boundingBox3.
	[self updateGroupSuppressionIfNeeded];

	for(counter = 0; counter <= maxIndex && counter < [steps count]; counter++)
	{
		stepBounds	= [steps[counter] projectedBoundingBoxWithModelView:modelView
															 projection:projection
																   view:viewport];
		bounds		= V3UnionBox(bounds, stepBounds);
	}

	return bounds;

}//end projectedBoundingBoxWithModelView:projection:view:


//========== isInlinePart ======================================================
//
// Purpose:		Whether the header marks this submodel as a part, not a
//				model.
//
// Notes:		Only the meta commands at the start of the first step are
//				searched.
//
//==============================================================================
- (BOOL) isInlinePart
{
	static NSRegularExpression *typeLine = nil;
	static dispatch_once_t		onceToken;

	dispatch_once(&onceToken, ^{
		typeLine = [NSRegularExpression regularExpressionWithPattern:
				@"^!?(?:LDRAW_ORG\\s+)?UNOFFICIAL[_ ](?:PART|SUBPART|PRIMITIVE|8_PRIMITIVE|48_PRIMITIVE|SHORTCUT)\\b"
				@"|^!LDCAD\\s+GENERATED\\b"
															 options:NSRegularExpressionCaseInsensitive
															   error:NULL];
	});

	LDrawStep *header = [[self steps] firstObject];

	for (LDrawDirective *directive in [header subdirectives])
	{
		if([directive isKindOfClass:[LDrawMetaCommand class]] == NO)
			break;

		NSString *command = [[(LDrawMetaCommand *)directive commandString]
							 stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];

		// The length check also skips a nil command, which the match would throw on.
		if(command.length > 0
		   && [typeLine firstMatchInString:command options:0 range:NSMakeRange(0, command.length)] != nil)
		{
			return YES;
		}
	}

	return NO;

}//end isInlinePart


//========== category ==========================================================
//
// Purpose:		Returns the category to which this model belongs. This is
//				determined from the description field, which is the first line
//				of the file for non-MPD documents. For instance:
//
//				0 Brick  2 x  4
//
//				This part would be in the category "Brick", and has the
//				description "Brick  2 x  4".
//
//==============================================================================
- (NSString *) category
{
	NSString	*category	= nil;
	NSRange		 firstSpace;	//range of the category string in the first line.

	//The category name is the first word in the description.
	firstSpace = [(self->modelDescription) rangeOfString:@" "];
	if(firstSpace.location != NSNotFound)
		category = [modelDescription substringToIndex:firstSpace.location];
	else
		category = [NSString stringWithString:modelDescription];

	//Clean category name of any weird notational marks
	if([category hasPrefix:@"_"] || [category hasPrefix:@"~"])
		category = [category substringFromIndex:1];

	return category;

}//end category


//========== colorLibrary ======================================================
//
// Purpose:		Returns the color library object which accumulates the !COLOURS
//				defined locally within the model.
//
// Notes:		According to the LDraw color spec, local colors having scoping:
//				they become active at the point of definition and fall out of
//				scope at the end of the model. As a convenience,
//				the color library will still contain all the local model colors
//				after a draw is complete--the library will not be purged just
//				for scoping's sake. It may be purged at the beginning of
//				drawing, however.
//
//==============================================================================
- (LDrawColorLibrary *) colorLibrary
{
	return self->colorLibrary;

}//end colorLibrary


//========== draggingDirectives ================================================
//
// Purpose:		Returns the objects that are currently being displayed as part
//			    of drag-and-drop.
//
//==============================================================================
- (NSArray *) draggingDirectives
{
	return [self->draggingDirectives subdirectives];

}//end draggingDirectives


//========== enclosingFile =====================================================
//
// Purpose:		Returns the file in which this model is stored.
//
//==============================================================================
- (LDrawFile *) enclosingFile
{
	return (LDrawFile *)[self enclosingDirective];

}//end enclosingFile


//========== modelDescription ==================================================
//
// Purpose:		Returns the model description, which is the first line of the
//				model. (i.e., Brick 2 x 4)
//
//==============================================================================
- (NSString *)modelDescription
{
	return modelDescription;

}//end modelDescription


//========== fileName ==========================================================
//
// Purpose:		Returns the name the model is ostensibly saved under in the
//				file system.
//
//==============================================================================
- (NSString *)fileName
{
	return fileName;

}//end fileName


//========== author ============================================================
//
// Purpose:		Returns the person who created the document.
//
//==============================================================================
- (NSString *)author
{
	return author;

}//end author


//========== maximumStepIndexDisplayed =========================================
//
// Purpose:		Returns the index of the last step which will be drawn. The
//				value only has meaning if the model is in step-display mode.
//
//==============================================================================
- (NSUInteger) maximumStepIndexForStepDisplay
{
	return self->currentStepDisplayed;

}//end maximumStepIndexDisplayed


//========== rotationAngleForStepAtIndex: ======================================
//
// Purpose:		Returns the viewing angle which should be used when displaying
//				the given step in Step Display mode.
//
// Notes:		Rotations are NOT built up in a stack. One would think End
//				Rotation removes an item from the stack, but actually it
//				restores the default view. Each step rotation completely
//				replaces the previous rotation, although computing the new value
//				may require consulting the value about to be replaced.
//
//				The actual rotation to use is whatever we get by calculating all
//				the rotations up to and including the specified step.
//
//				Neither the step, the model, nor any other data-level class is
//				responsible for enforcing this angle when drawing. It is up to
//				the document to enforce or ignore the step rotation angle. The
//				host document typically sets it only when in
//				Step Display mode, when the step being viewed is changed.
//
//==============================================================================
- (Tuple3) rotationAngleForStepAtIndex:(NSUInteger)stepNumber
{
	NSArray             *steps              = [self steps];
	LDrawStep           *currentStep        = nil;
	LDrawStepRotationT  rotationType        = LDrawStepRotationNone;
	Tuple3              stepRotationAngle   = ZeroPoint3;
	Tuple3              previousRotation    = ZeroPoint3;
	Tuple3              newRotation         = ZeroPoint3;
	Tuple3              totalRotation       = ZeroPoint3;
	Matrix4             rotationMatrix      = IdentityMatrix4;
	NSUInteger          counter             = 0;

	// Start with the default 3D angle onto the stack. If no rotation is ever
	// specified, that is the one we use.
	newRotation		= [LDrawUtilities angleForViewOrientation:LDrawViewOrientation3D];
	totalRotation	= newRotation;

	// Build the rotation stack
	for(counter = 0; counter <= stepNumber && counter < [steps count]; counter++)
	{
		currentStep			= steps[counter];
		rotationType		= [currentStep stepRotationType];
		stepRotationAngle	= [currentStep rotationAngle];

		switch(rotationType)
		{
			case LDrawStepRotationNone:
				// Nothing to do here. This means "use whatever was on the stack
				// last."
				newRotation = totalRotation;
				break;

			case LDrawStepRotationRelative:

				// Start with the default 3D rotation
				previousRotation	= [LDrawUtilities angleForViewOrientation:LDrawViewOrientation3D];

				// Add the new value to it.
				rotationMatrix	= Matrix4Rotate(IdentityMatrix4, stepRotationAngle);
				rotationMatrix	= Matrix4Rotate(rotationMatrix,  previousRotation);
				newRotation		= Matrix4DecomposeXZYRotation(rotationMatrix);

				// convert from radians to degrees
				newRotation.x	= degrees(newRotation.x);
				newRotation.y	= degrees(newRotation.y);
				newRotation.z	= degrees(newRotation.z);
				break;

			case LDrawStepRotationAbsolute:

				// Use the step's angle directly
				newRotation		= stepRotationAngle;
				break;

			case LDrawStepRotationAdditive:

				// Peek at the previous rotation on the stack
				previousRotation = totalRotation;

				// Add the new value to it.
				rotationMatrix	= Matrix4Rotate(IdentityMatrix4, stepRotationAngle);
				rotationMatrix	= Matrix4Rotate(rotationMatrix,  previousRotation);
				newRotation		= Matrix4DecomposeXZYRotation(rotationMatrix);

				// convert from radians to degrees
				newRotation.x	= degrees(newRotation.x);
				newRotation.y	= degrees(newRotation.y);
				newRotation.z	= degrees(newRotation.z);
				break;

			case LDrawStepRotationEnd:

				// This means end all rotations and restore the default angle.
				// It's not a stack. Bizarre.
				newRotation		= [LDrawUtilities angleForViewOrientation:LDrawViewOrientation3D];
				break;
		}

		// Replace the cumulative rotation with the newly-computed one
		totalRotation	= newRotation;
	}

	// Return the final calculated angle. This is the absolute rotation to which
	// we are to set the view.

	return totalRotation;

}//end rotationAngleForStepAtIndex:


//========== rotationCenter ====================================================
//==============================================================================
- (Point3) rotationCenter
{
	return self->rotationCenter;
}


//========== stepDisplay =======================================================
//
// Purpose:		Returns YES if the receiver only displays the steps through
//				the index of the currentStepDisplayed instance variable.
//
//==============================================================================
- (BOOL) stepDisplay
{
	return self->stepDisplayActive;

}//end stepDisplay


//========== steps =============================================================
//
// Purpose:		Returns the steps which constitute this model.
//
//==============================================================================
- (NSArray *) steps
{
	return [self subdirectives];

}//end steps


//========== visibleStep =======================================================
//
// Purpose:		Returns the last step which would be drawn if this model were
//				drawn right now.
//
//==============================================================================
- (LDrawStep *) visibleStep
{
	NSArray		*steps		= [self steps];
	LDrawStep	*lastStep	= nil;

	if([self stepDisplay])
		lastStep = steps[[self maxStepIndexToOutput]];
	else
		lastStep = [steps lastObject];

	return lastStep;

}//end visibleStep


#pragma mark -

//========== setDraggingDirectives: ============================================
//
// Purpose:		Sets the parts which are being manipulated in the model via
//			    drag-and-drop.
//
//==============================================================================
- (void) setDraggingDirectives:(NSArray *)directives
{
	LDrawStep       *dragStep           = nil;
	LDrawDirective  *currentDirective   = nil;
	NSUInteger      counter             = 0;

	// Remove primitives from the previous dragging directives from the
	// optimized vertexes
	if(self->draggingDirectives)
	{
		NSMutableArray  *lines              = [NSMutableArray array];
		NSMutableArray  *conditionalLines   = [NSMutableArray array];
		NSMutableArray  *triangles          = [NSMutableArray array];
		NSMutableArray  *quadrilaterals     = [NSMutableArray array];
		LDrawColor      *currentColor       = [[LDrawColorLibrary sharedColorLibrary] colorForCode:LDrawCurrentColor];

		[self->draggingDirectives flattenIntoLines:lines
								  conditionalLines:conditionalLines
										 triangles:triangles
									quadrilaterals:quadrilaterals
											 other:nil
									  currentColor:currentColor
								  currentTransform:IdentityMatrix4
								   normalTransform:IdentityMatrix3
										 recursive:NO];
	}

	// When we get sent nil directives, nil out the drag step.
	if(directives != nil)
	{
		dragStep	= [LDrawStep emptyStep];

		// The rule here is that all parts in a model must be enclosed in a
		// step. Resistance is futile.
		for(counter = 0; counter < [directives count]; counter++)
		{
			currentDirective = directives[counter];
			[dragStep addDirective:currentDirective];
		}

		// Tell the element that it lives in us now. This is important for
		// submodel references being dragged; without it, they have no way of
		// resolving their part reference, and thus can't draw during their
		// drag.
		[dragStep setEnclosingDirective:self];


		//---------- Optimize primitives ---------------------------------------

		NSMutableArray  *lines              = [NSMutableArray array];
		NSMutableArray  *conditionalLines   = [NSMutableArray array];
		NSMutableArray  *triangles          = [NSMutableArray array];
		NSMutableArray  *quadrilaterals     = [NSMutableArray array];

		[dragStep flattenIntoLines:lines
				  conditionalLines:conditionalLines
						 triangles:triangles
					quadrilaterals:quadrilaterals
							 other:nil
					  currentColor:[[LDrawColorLibrary sharedColorLibrary] colorForCode:LDrawCurrentColor]
				  currentTransform:IdentityMatrix4
				   normalTransform:IdentityMatrix3
						 recursive:NO];
	}

	self->draggingDirectives = dragStep;

}//end setDraggingDirectives:


//========== setModelDescription: ==============================================
//
// Purpose:		Sets a new model description.
//
//==============================================================================
- (void) setModelDescription:(NSString *)newDescription
{
	modelDescription = newDescription;

}//end setModelDescription:


//========== setFileName: ======================================================
//
// Purpose:		Sets the name the model is ostensibly saved under in the
//				file system. This may take on a rather different meaning in
//				multi-part documents. It also has no real connection with the
//				actual filesystem name.
//
//==============================================================================
- (void) setFileName:(NSString *)newName
{
	fileName = newName;

}//end setFileName:


//========== setAuthor: ========================================================
//
// Purpose:		Changes the name of the person who created the model.
//
//==============================================================================
- (void) setAuthor:(NSString *)newAuthor
{
	// LLW - Don't allow author to be set to nil, as this causes funky
	// behavior in the inspector
	if (newAuthor == nil)
		newAuthor = @"";

	author = newAuthor;

}//end setAuthor:


//========== setMaximumStepIndexForStepDisplay: ================================
//
// Purpose:		Sets the index of the last step drawn. If the model is not
//				currently in step-display mode, this call will NOT cause it to
//				enter step display.
//
//==============================================================================
- (void) setMaximumStepIndexForStepDisplay:(NSUInteger)stepIndex
{
	//Need to check and make sure this step number is not overflowing the bounds.
	NSInteger maximumIndex = [[self steps] count]-1;

	if(stepIndex > maximumIndex)
		[NSException raise:NSRangeException
					format:@"index (%ld) beyond maximum step index %ld", (long)stepIndex, (long)maximumIndex];
	else
	{
		// GroupSuppression: which !LPUB REMOVE GROUP commands are in scope
		// depends on how far the step display has advanced.
		[self invalCache:CacheFlagBounds|DisplayList|GroupSuppression];
		self->currentStepDisplayed = stepIndex;
	}

}//end setMaximumStepIndexForStepDisplay:


//========== setRotationCenter: ================================================
//
// Purpose:		Returns the point around which the model should be spun while
//				being viewed.
//
//==============================================================================
- (void) setRotationCenter:(Point3)newPoint
{
	Point3 oldPoint = self->rotationCenter;

	self->rotationCenter = newPoint;

	NSDictionary *info = @{ @"oldRotationCenter": [NSValue valueWithBytes:&oldPoint objCType:@encode(Point3)] };
	[[NSNotificationCenter defaultCenter] postNotificationName:LDrawModelRotationCenterDidChangeNotification
														object:[self enclosingFile]
													  userInfo:info];
}


//========== stepGhosting ======================================================
///
/// @abstract	This model's own answer to +ghostsPreviousSteps.
///
//==============================================================================
- (LDrawStepGhosting) stepGhosting
{
	return self->stepGhosting;

}//end stepGhosting


//========== setStepGhosting: ==================================================
///
/// @abstract	Sets whether this model draws its earlier steps as ghosts,
///				whatever +ghostsPreviousSteps says.
///
/// @discussion	For a copy drawn apart from the host's views. The host's own
///				setting can change while such a copy is drawn.
///
//==============================================================================
- (void) setStepGhosting:(LDrawStepGhosting)ghosting
{
	if(self->stepGhosting != ghosting)
	{
		self->stepGhosting = ghosting;
		[self noteNeedsDisplay];
	}

}//end setStepGhosting:


//========== stepGhostAlpha ====================================================
///
/// @abstract	This model's own answer to +ghostAlpha, or 0 when it has none.
///
//==============================================================================
- (float) stepGhostAlpha
{
	return self->stepGhostAlpha;

}//end stepGhostAlpha


//========== setStepGhostAlpha: ================================================
///
/// @abstract	Sets how solid this model's earlier steps draw as ghosts. 0
///				follows +ghostAlpha again. Any other value is clamped as
///				+setGhostAlpha: clamps.
///
//==============================================================================
- (void) setStepGhostAlpha:(float)alpha
{
	float	clamped	= (alpha > 0.0f) ? MAX(LDRAW_MIN_GHOST_ALPHA, MIN(LDRAW_MAX_GHOST_ALPHA, alpha)) : 0.0f;

	if(self->stepGhostAlpha != clamped)
	{
		self->stepGhostAlpha = clamped;
		[self noteNeedsDisplay];
	}

}//end setStepGhostAlpha:


//========== placedColor =======================================================
///
/// @abstract	The color the model is placed in, or nil when it has none.
///
//==============================================================================
- (LDrawColor *) placedColor
{
	return self->placedColor;

}//end placedColor


//========== setPlacedColor: ===================================================
///
/// @abstract	Sets the color the model's parts in the main color take when the
///				model is shown on its own. The main color itself counts as none.
///
//==============================================================================
- (void) setPlacedColor:(LDrawColor *)color
{
	LDrawColor	*placed	= ([color colorCode] != LDrawCurrentColor) ? color : nil;

	if(self->placedColor != placed)
	{
		self->placedColor = placed;
		[self noteNeedsDisplay];
	}

}//end setPlacedColor:


//========== setStepDisplay ====================================================
//
// Purpose:		Sets whether the receiver only displays the steps through
//				the index of the currentStepDisplayed instance variable.
//
//==============================================================================
- (void) setStepDisplay:(BOOL)flag
{
	// GroupSuppression: leaving step display brings every !LPUB REMOVE GROUP
	// in the model into scope; entering it narrows scope to the current step.
	[self invalCache:CacheFlagBounds|DisplayList|GroupSuppression];
	self->stepDisplayActive = flag;

}//end setStepDisplay:


#pragma mark -
#pragma mark ACTIONS
#pragma mark -

//========== addStep ===========================================================
//
// Purpose:		Creates a new blank step at the end of the model. Returns the
//				new step created.
//
//==============================================================================
- (LDrawStep *) addStep
{
	LDrawStep *newStep = [LDrawStep emptyStep];

	[self addDirective:newStep]; //adds the step and tells it who it belongs to.

	return newStep;

}//end addStep


//========== addStep: ==========================================================
//
// Purpose:		Adds newStep at the end of the model.
//
//==============================================================================
- (void) addStep:(LDrawStep *)newStep
{
	[self addDirective:newStep];

}//end addStep:


//========== makeStepVisible: ==================================================
//
// Purpose:		Guarantees that the given step is visible in this model.
//
//==============================================================================
- (void) makeStepVisible:(LDrawStep *)step
{
	NSUInteger stepIndex = [self indexOfDirective:step];

	// If we're in step display, but below this step, make it visible.
	if(		stepIndex != NSNotFound
		&&	stepIndex > [self maxStepIndexToOutput])
	{
		[self setMaximumStepIndexForStepDisplay:stepIndex];
	}
	// Otherwise, we see everything, so by definition this step is visible.

}//end makeStepVisible


//========== removeDirectiveAtIndex: ===========================================
//
// Purpose:		Removes one directive from our container.  We override this
//				to find out our directive index _before_ the removal so we can
//				keep our current step in sync!
//
//==============================================================================
- (void) removeDirectiveAtIndex:(NSInteger)idx
{
	// GroupSuppression: removing a step drops whatever removals it declared,
	// and shifts which steps follow the surviving ones.
	[self invalCache:CacheFlagBounds|DisplayList|GroupSuppression];
	if(idx <= currentStepDisplayed && currentStepDisplayed > 0)
		--currentStepDisplayed;

	[super removeDirectiveAtIndex:idx];
}


//========== insertDirective:atIndex: =========================================
//
// Purpose:		Adds directive into the collection at position index.
//
//				Also invalidates bounds and display-list caches so the model
//				redraws after a structural change.
//
//==============================================================================
- (void) insertDirective:(LDrawDirective *)directive atIndex:(NSInteger)index;
{
	[self invalCache:CacheFlagBounds|DisplayList|GroupSuppression];
	[super insertDirective:directive atIndex:index];
}

#pragma mark -
#pragma mark UTILITIES
#pragma mark -

//========== acceptsDroppedDirective: ==========================================
//
// Purpose:		Returns YES if this container will accept a directive dropped on
//              it.  Explicitly excludes LDrawLSynthDirectives such as INSIDE/OUTSIDE
//              and self-referencing model "parts"
//
//==============================================================================
-(BOOL)acceptsDroppedDirective:(LDrawDirective *)directive
{
	// explicitly disregard LSynth directives
	if ([directive isKindOfClass:[LDrawLSynthDirective class]]) {
		return NO;
	}

	// explicitly disregard self-references if the dropped directive is a model "part"
	else if ([directive isKindOfClass:[LDrawPart class]]) {
		NSString *referenceName = [((LDrawPart *)directive) referenceName];
		NSString *enclosingModelName = @"";
		if ([[self enclosingModel] respondsToSelector:@selector(modelName)]) {
			enclosingModelName = [[self enclosingModel] performSelector:@selector(modelName)];
		}

		if ([enclosingModelName isEqualToString:referenceName]) {
			return NO;
		}
	}

	return YES;
}


//========== maxStepIndexToOutput ==============================================
//
// Purpose:		Returns the index of the last step which should be displayed.
//
// Notes:		This is always supposed to return an index >= 0, simply because
//				it is illegal for a model to have no steps.
//
//==============================================================================
- (NSUInteger) maxStepIndexToOutput
{
	NSArray     *steps  = [self subdirectives];
	NSUInteger  maxStep = 0;

	// If step display is active, we want to display only as far as the
	// specified step, or the maximum step if the one specified exceeds the
	// number of steps.
	if(self->stepDisplayActive)
	{
		maxStep = MIN( [steps count] -1 , //subtract one to get last step index in model.
					   self->currentStepDisplayed);
	}
	else
	{
		maxStep = [steps count] - 1;
	}

	return maxStep;

}//end maxStepIndexToOutput


//========== drawsPreviousStepsAsGhosts ========================================
///
/// @abstract	Whether the steps built before the one on display draw as
///				translucent ghosts; see +setGhostsPreviousSteps:.
///
///				Only step display has a "current" step to single out, and only
///				once there is something behind it -- on the first step there is
///				nothing built yet, and fading nothing would just cost a pass.
///
/// @discussion	Read fresh at every draw rather than cached: the answer is a
///				draw-time appearance, so nothing downstream of it -- bounds,
///				picking, display lists -- depends on it, and there is no cache
///				to invalidate when the preference flips.
///
//==============================================================================
- (BOOL) drawsPreviousStepsAsGhosts
{
	BOOL	ghosts	= (self->stepGhosting == LDrawStepGhostingShared)
					? GhostsPreviousSteps
					: (self->stepGhosting == LDrawStepGhostingAlways);

	return	ghosts
		&&	self->stepDisplayActive
		&&	[self maxStepIndexToOutput] > 0;

}//end drawsPreviousStepsAsGhosts


//========== alphaOfPreviousSteps ==============================================
///
/// @abstract	How solid the steps before the one on display draw as ghosts:
///				this model's own alpha, or +ghostAlpha when it has none.
///
//==============================================================================
- (float) alphaOfPreviousSteps
{
	return (self->stepGhostAlpha > 0.0f) ? self->stepGhostAlpha : GhostAlpha;

}//end alphaOfPreviousSteps


//========== updateGroupSuppressionIfNeeded ====================================
///
/// @abstract	Re-derives which subdirectives an `0 !LPUB REMOVE GROUP` drops
///				from the visualization engine, if that derivation has gone
///				stale.
///
///				A removal is in scope once the step declaring it is on display,
///				and it then drops that group's members wherever they sit --
///				including the steps that placed them earlier on. That backwards
///				reach is the point of the command: a model swaps a placeholder
///				out for the real thing by grouping the placeholder, building on
///				top of it for a while, and removing the group at the step where
///				the real part goes in.
///
///				Both view modes run the same rule; only the set of steps on
///				display differs. All mode has every removal in scope, so it
///				shows the finished assembly. Step display accumulates them as
///				the user advances, so a group stays visible -- and selectable,
///				for editing -- right up to the step that removes it.
///
///				+hidesRemovedGroupsInStepDisplay can opt step display out of
///				the rule entirely, for editing a group that a later step
///				removes. All mode always honors removals, but
///				+showsRemovedGroupsAsGhosts can make it draw them translucent
///				rather than dropping them.
///
/// @discussion	Visibility is pushed onto the elements rather than passed down
///				the traversal because the elements already gate drawing, bounds
///				and picking on their own Hide/Show flag -- see LDrawGroupable.
///				Setting it invalidates their bounds and display list, which is
///				what gets the change onto the screen.
///
//==============================================================================
- (void) updateGroupSuppressionIfNeeded
{
	BOOL            hidesInSteps    = HidesRemovedGroupsInStepDisplay;
	BOOL            ghostsInAll     = ShowsRemovedGroupsAsGhosts;
	BOOL            settingChanged  = (hidesInSteps != self->derivedWithGroupHiding)
									||	(ghostsInAll != self->derivedWithGhosting);

	// Note the revalCache: call has to happen either way, to re-arm the flag.
	// The preferences are process-wide globals, so a model cannot be told they
	// changed -- it compares against what it last derived under instead.
	if([self revalCache:GroupSuppression] != GroupSuppression && settingChanged == NO)
		return;

	self->derivedWithGroupHiding = hidesInSteps;
	self->derivedWithGhosting    = ghostsInAll;

	// Library parts are flattened primitives with no MLCAD groups in them, and
	// there are thousands of them. Don't walk them.
	if(self->isOptimized)
		return;

	NSArray         *steps          = [self subdirectives];
	NSUInteger      maxIndex        = [self maxStepIndexToOutput];
	NSMutableSet    *removedGroups  = [NSMutableSet set];
	NSUInteger      counter         = 0;

	// Which removals are in scope: those declared by the steps on display.
	// Step display can be opted out of honoring them at all.
	if(self->stepDisplayActive == NO || hidesInSteps)
	{
		for(counter = 0; counter <= maxIndex; counter++)
		{
			[steps[counter] addRemovedGroupNamesToSet:removedGroups];
		}
	}

	// What a removal does to its members. Ghosting is an All-mode reading aid:
	// step display keeps the plain in-or-out answer, so that stepping through
	// the build shows what the builder actually has in front of them.
	LDrawGroupVisibilityT	removedVisibility	= LDrawGroupVisibilityHidden;

	if(ghostsInAll && self->stepDisplayActive == NO) {
		removedVisibility = LDrawGroupVisibilityGhosted;
	}

	// Nothing in scope and nothing left over from a previous derivation, so
	// there is no state to set and none to clear.
	if([removedGroups count] == 0 && self->anyGroupSuppressed == NO) {
		return;
	}

	BOOL anySuppressed = NO;

	// Apply to every step, not just the ones on display: a removal reaches the
	// members that earlier steps placed, which is the whole point.
	for(LDrawStep *currentStep in steps)
	{
		for(LDrawDirective *currentDirective in [currentStep subdirectives])
		{
			if([currentDirective conformsToProtocol:@protocol(LDrawGroupable)] == NO) {
				continue;
			}

			id <LDrawGroupable> groupable    = (id <LDrawGroupable>)currentDirective;
			NSString            *group       = [groupable group];
			BOOL                removed      = [group length] > 0
											&& [removedGroups containsObject:group];

			[groupable setGroupVisibility:(removed ? removedVisibility
													: LDrawGroupVisibilityVisible)];
			anySuppressed = anySuppressed || removed;
		}
	}

	self->anyGroupSuppressed = anySuppressed;

}//end updateGroupSuppressionIfNeeded


//========== numberElements ====================================================
//
// Purpose:		Returns the number of elements found in this model. Currently
//				this does not recurse into MPD submodels which have been
//				included.
//
//==============================================================================
- (NSUInteger) numberElements
{
	NSArray     *steps          = [self steps];
	LDrawStep   *currentStep    = nil;
	NSUInteger  numberElements  = 0;
	NSUInteger  counter         = 0;

	for(counter = 0; counter < [steps count]; counter++)
	{
		currentStep     = steps[counter];
		numberElements  += [[currentStep subdirectives] count];
	}

	return numberElements;

}//end numberElements


//========== optimizeStructure =================================================
//
// Purpose:		Arranges the directives in such a way that the file will be
//				drawn faster. This method should *never* be called on files
//				which the user has created himself, since it reorganizes the
//				file contents. It is intended only for parts read from the part
//				library.
//
//				To optimize, we flatten all the primitives referenced by a part
//				into a non-nested structure, then separate all the directives
//				out by the type: all triangles go in a step, all quadrilaterals
//				go in their own step, etc.
//
//				Then when drawing, we need not call glBegin() each time. The
//				result is a speed increase of over 1000%.
//
//				1000%. That is not a typo.
//
//==============================================================================
- (void) optimizeStructure
{
	NSArray         *steps              = [self subdirectives];

	NSMutableArray  *lines              = [NSMutableArray array];
	NSMutableArray  *conditionalLines   = [NSMutableArray array];
	NSMutableArray  *triangles          = [NSMutableArray array];
	NSMutableArray  *quadrilaterals     = [NSMutableArray array];
	NSMutableArray  *everythingElse     = [NSMutableArray array];

	LDrawStep       *linesStep          = [LDrawStep emptyStepWithFlavor:LDrawStepLines];
	LDrawStep       *trianglesStep      = [LDrawStep emptyStepWithFlavor:LDrawStepTriangles];
	LDrawStep       *quadrilateralsStep = [LDrawStep emptyStepWithFlavor:LDrawStepQuadrilaterals];
	LDrawStep       *everythingElseStep = [LDrawStep emptyStepWithFlavor:LDrawStepAnyDirectives];

	NSUInteger      directiveCount      = 0;
	NSInteger       counter             = 0;

	// Traverse the entire hiearchy of part references and sort out each
	// primitive type into a flat list. This allows staggering speed increases.
	//
	// If we were to only sort without flattening, we would get a 100% speed
	// increase. But flattening and sorting yields over 1000%.
	[self flattenIntoLines:lines
		  conditionalLines:conditionalLines
				 triangles:triangles
			quadrilaterals:quadrilaterals
					 other:everythingElse
			  currentColor:[[LDrawColorLibrary sharedColorLibrary] colorForCode:LDrawCurrentColor]
		  currentTransform:IdentityMatrix4
		   normalTransform:IdentityMatrix3
				 recursive:YES];

	// Now that we have everything separated, remove the main step (it's the one
	// that has the entire model in it) and .
	directiveCount = [steps count];
	for(counter = (directiveCount - 1); counter >= 0; counter--)
	{
		[self removeDirectiveAtIndex:counter];
	}

	// Replace the original directives with the categorized steps we've created
	if([lines count] > 0 || [conditionalLines count] > 0)
	{
		for(id directive in lines)
		{
			[linesStep addDirective:directive];
		}
		for(id directive in conditionalLines)
		{
			[linesStep addDirective:directive];
		}
		[self addDirective:linesStep];
	}

	if([triangles count] > 0)
	{
		for(id directive in triangles)
		{
			[trianglesStep addDirective:directive];
		}
		[self addDirective:trianglesStep];
	}
	if([quadrilaterals count] > 0)
	{
		for(id directive in quadrilaterals)
		{
			[quadrilateralsStep addDirective:directive];
		}
		[self addDirective:quadrilateralsStep];
	}
	if([everythingElse count] > 0 || [[self subdirectives] count] == 0)
	{								// Make sure there is at least one step in the model!
		for(id directive in everythingElse)
		{
			[everythingElseStep addDirective:directive];
		}
		[self addDirective:everythingElseStep];
	}

	isOptimized = TRUE;

}//end optimizeStructure


//========== parseHeaderFromLines:beginningAtIndex: ============================
//
// Purpose:		Given lines from an LDraw document, fill in the model header
//				info. It should be of the following format:
//
//				0 7140 X-Wing Fighter
//				0 Name: main.ldr
//				0 Author: Tim Courtney <tim@zacktron.com>
//				0 LDraw.org Official Model Repository
//				0 http://www.ldraw.org/repository/official/
//
//				Note, however, that this information is *not* required, so it
//				may not be there. Consequently, the code below is a nightmarish
//				unmaintainable mess.
//
//				Returns the line index of the first non-header line.
//
//==============================================================================
- (NSUInteger) parseHeaderFromLines:(NSArray *)lines
				   beginningAtIndex:(NSUInteger)index
{
	NSString	*currentLine		= nil;
	NSUInteger	counter 			= 0;
	BOOL		lineValidForHeader	= NO;
	NSUInteger	firstNonHeaderIndex = index;
	NSString	*payload			= nil;

	@try
	{
		//First line. Should be a description of the model.
		currentLine = lines[index];
		if([self line:currentLine isValidForHeader:@"" info:&payload])
		{
			[self setModelDescription:payload];
			firstNonHeaderIndex++;
		}

		//There are at least three more lines in a valid header.
		// Read the first four lines, and try to get the model info out of
		// them.
		lineValidForHeader	= YES;
		for(counter = firstNonHeaderIndex; counter < firstNonHeaderIndex + 3 && lineValidForHeader; counter++)
		{
			currentLine         = lines[counter];
			lineValidForHeader  = NO; // assume not, then disprove
			payload				= nil;

			//Second line. Should be file name.
			if([self line:currentLine isValidForHeader:LDRAW_HEADER_NAME info:&payload])
			{
				[self setFileName:payload];
				lineValidForHeader = YES;
			}
			//Third line. Should be author name.
			else if([self line:currentLine isValidForHeader:LDRAW_HEADER_AUTHOR info:&payload])
			{
				[self setAuthor:payload];
				lineValidForHeader = YES;
			}
			//Fourth line. MLCad used it as a nonstandard way of indicating
			//official status. Since it was nonstandard, nobody used it.
			else if([self line:currentLine isValidForHeader:@"" info:&payload])
			{
				if(		[payload isEqualToString:@"LDraw.org Official Model Repository"]
				   ||	[payload isEqualToString:@"Unofficial Model"] )
				{
					// Older releases followed MLCad in spewing out this garbage for
					// years. It is unnecessary. Now I am just stripping it out
					// of any file I encounter.
					lineValidForHeader = YES;
				}
			}

			if(lineValidForHeader)
			{
				firstNonHeaderIndex++;
			}
		}
	}
	@catch(NSException *exception)
	{
		//Ran out of lines in the file. Oh well. We got what we got.
	}

	return firstNonHeaderIndex;

}//end parseHeaderFromLines


//========== line:isValidForHeader: ============================================
//
// Purpose:		Determines if the given line of LDraw is formatted to be the
//				the specified field in a model header.
//
//==============================================================================
- (BOOL)		line:(NSString *)line
	isValidForHeader:(NSString *)headerKey
				info:(NSString**)infoPtr
{
	NSString	*parsedField	= nil;
	NSString	*workingLine	= line;
	BOOL		isValid	= NO;

	parsedField = [LDrawUtilities readNextField:  line
									  remainder: &workingLine ];
	if([parsedField isEqualToString:@"0"])
	{
		if([headerKey length] > 0)
		{
			parsedField = [LDrawUtilities readNextField:workingLine remainder:&workingLine];
			isValid = [parsedField isEqualToString:headerKey];
		}
		else
		{
			isValid = YES;
		}


		if(isValid)
		{
			if(infoPtr)
				*infoPtr = [workingLine stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
		}
	}

	return isValid;

}//end line:isValidForHeader:


//========== registerUndoActions ===============================================
//
// Purpose:		Registers the undo actions that are unique to this subclass,
//				not to any superclass.
//
//==============================================================================
- (void) registerUndoActions:(NSUndoManager *)undoManager
{
	[super registerUndoActions:undoManager];

	[[undoManager prepareWithInvocationTarget:self] setAuthor:[self author]];
	[[undoManager prepareWithInvocationTarget:self] setFileName:[self fileName]];
	[[undoManager prepareWithInvocationTarget:self] setModelDescription:[self modelDescription]];

	[undoManager setActionName:[LDrawLocalization stringForKey:@"UndoAttributesModel"]];

}//end registerUndoActions:


//- (void) invalCache:(CacheFlagsT) flags
//{
//	if(dl)
//		printf("WARNING: will inval later butmy dl is: %p\n",dl);
//	[super invalCache:flags];
//}


@end

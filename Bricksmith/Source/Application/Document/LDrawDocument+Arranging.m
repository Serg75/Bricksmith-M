//==============================================================================
//
// File:		LDrawDocument+Arranging.m
//
// Purpose:		Arranging a step's assembly on LPub3D's page: starting and ending
//				it, writing what was arranged, and the controls in the scope bar.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+Arranging.h"

#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LPubPliCameraAngles.h>
#import <LDrawEditing/LDrawEditorStrings.h>
#import <LDrawFeatures/LDrawStepPartListPolicy.h>

#import "LDrawDocument+LPubPage.h"
#import "LDrawDocument+StepPartList.h"
#import "LDrawDocument+UndoableEdits.h"
#import "LDrawDocument+Viewports.h"
#import "LDrawDocumentInternal.h"
#import "PartsLimitController.h"
#import "StepPartListController.h"


// The arranging controls in the scope bar, in points.
static const CGFloat ARRANGE_SWITCH_GAP		= 6.0;	// after the Page View switch
static const CGFloat ARRANGE_LABEL_GAP		= 4.0;	// after the Scope label
static const CGFloat ARRANGE_ROW_GAP		= 2.0;	// between the controls of a group
static const CGFloat ARRANGE_GROUP_GAP		= 14.0;	// between groups of the bar's controls
static const CGFloat ARRANGE_DONE_GAP		= 6.0;	// between Cancel and Done
static const CGFloat ARRANGE_POPUP_PADDING	= 26.0;	// the scope pop-up beyond its title

// Each control of the arranging row in order, by how long it stays as the
// room runs out: the labels (0) first, then the named views, the rotation and
// the offset. The size stays. And the group of each: angle, size or offset.
static const NSInteger ARRANGE_ROW_STAYS[]	= { 1, 2, 2, 2, 0, 4, 0, 3, 3 };
static const NSInteger ARRANGE_ROW_GROUPS[]	= { 0, 0, 0, 0, 1, 1, 2, 2, 2 };
static const NSInteger ARRANGE_LAST_LEVEL	= 4;


@implementation LDrawDocument (Arranging)

//========== canArrangeAssembly ================================================
//
// Purpose:		Whether the step's assembly can be arranged: in Steps mode, on
//				LPub3D's page in the main viewport.
//
//==============================================================================
- (BOOL) canArrangeAssembly
{
	LDrawMPDModel *activeModel = [[self documentContents] activeModel];

	return [activeModel stepDisplay]
		&& [self->stepPartListController hostView] != nil
		&& [self drawsLPubPageInViewport:[self main3DViewport]];

}//end canArrangeAssembly


//========== isArrangingInViewport: ============================================
//
// Purpose:		Whether the step is being arranged on the page in this viewport.
//
//==============================================================================
- (BOOL) isArrangingInViewport:(LDrawView *)viewport
{
	StepPartListController *controller = self->stepPartListController;

	return viewport != nil && [controller isArranging] && [controller hostView] == viewport;

}//end isArrangingInViewport:


//========== startArrangingAssembly ============================================
//
// Purpose:		From now on a turn, a zoom and a pan change the step's assembly
//				on the page, which stays where it is.
//
//==============================================================================
- (void) startArrangingAssembly
{
	if([self canArrangeAssembly] == NO)
		return;

	if([self->stepPartListController beginArranging] == NO)
		return;

	// Command-Z and Edit > Undo cancel. Nothing goes on the document's own
	// stack, so its edited state does not change.
	NSUndoManager *undoManager = [[NSUndoManager alloc] init];

	[undoManager setGroupsByEvent:NO];
	[undoManager beginUndoGrouping];
	[undoManager registerUndoWithTarget:self handler:^(LDrawDocument *document) {
		[document cancelArrangingAssembly];
	}];
	[undoManager setActionName:NSLocalizedString(@"UndoStepAssemblyArrange", nil)];
	[undoManager endUndoGrouping];

	self->arrangeUndoManager = undoManager;

	[self updateArrangeControls];

}//end startArrangingAssembly


//========== finishArrangingAssembly ===========================================
//
// Purpose:		Ends arranging because the step, the model or the mode is
//				changing, and writes what was arranged.
//
// Notes:		The change cannot wait for another choice of scope, so what
//				the whole model cannot take is written for this step.
//
//==============================================================================
- (void) finishArrangingAssembly
{
	LDrawStepAssemblyScope scope = self->arrangeScope;

	if([self->stepPartListController isArranging] == NO)
		return;

	[self endArrangeFieldEditing];

	if([self->stepPartListController canWriteArrangedScope:scope] == NO)
		scope = LDrawStepAssemblyScopeStep;

	[self finishArrangingAssemblyInScope:scope];

}//end finishArrangingAssembly


//========== doneArrangingAssembly =============================================
//
// Purpose:		Done: writes what was arranged for the steps the scope bar
//				chose, and ends arranging.
//
// Notes:		The whole model cannot take a new angle, since a turn is a
//				ROTSTEP. An alert says so and arranging goes on, so another
//				scope can be chosen or the angle reset.
//
//==============================================================================
- (void) doneArrangingAssembly
{
	LDrawStepAssemblyScope scope = self->arrangeScope;

	if([self->stepPartListController isArranging] == NO)
		return;

	[self endArrangeFieldEditing];

	if([self->stepPartListController canWriteArrangedScope:scope] == NO)
	{
		NSAlert *alert = [[NSAlert alloc] init];

		[alert     setMessageText:NSLocalizedString(@"ArrangeModelScopeMessage", nil)];
		[alert setInformativeText:NSLocalizedString(@"ArrangeModelScopeInformative", nil)];
		[alert addButtonWithTitle:NSLocalizedString([LDrawEditorStrings okButtonNameKey], nil)];

		[alert beginSheetModalForWindow:[self windowForSheet] completionHandler:nil];
		return;
	}

	[self finishArrangingAssemblyInScope:scope];

}//end doneArrangingAssembly


//========== finishArrangingAssemblyInScope: ===================================
//
// Purpose:		Ends arranging, and writes the assembly's scale, place and
//				angle as one undoable edit, for the steps of the scope.
//
// Notes:		Arranging ends first, so the step is laid out from the lines
//				the edit writes. The page is held at the size it had while
//				arranging: its inch then came from the arranged scale, not the
//				file's.
//
//==============================================================================
- (void) finishArrangingAssemblyInScope:(LDrawStepAssemblyScope)scope
{
	StepPartListController	*controller		= self->stepPartListController;
	LDrawMPDModel			*activeModel	= [[self documentContents] activeModel];

	if([controller isArranging] == NO)
		return;

	LDrawStepAssemblyEdit	*edit		= [controller arrangedEditWithScope:scope];
	double					 pageScale	= [controller arrangedPointsPerPageInch];

	[controller endArranging];

	if(edit != nil && [edit isEmpty] == NO)
	{
		if([LDrawStepPartListPolicy drawsPageInModel:activeModel])
		{
			[self holdLPubPageDuringChange:^{
				[edit applyWithHost:self];
			} pageScale:pageScale];
		}
		else
			[edit applyWithHost:self];

		[[self undoManager] setActionName:NSLocalizedString([edit undoActionKey], nil)];
		[[self documentContents] noteNeedsDisplay];
	}

	[self updateArrangeControls];

}//end finishArrangingAssemblyInScope:


//========== cancelArrangingAssembly ===========================================
//
// Purpose:		Ends arranging and writes nothing. The step goes back to the
//				angle, size and place its lines give it, on the page as it is
//				drawn.
//
// Notes:		The page is held at the size it had while arranging, and the
//				zoom then follows the file's scale, so the model shrinks or
//				grows back on the paper.
//
//==============================================================================
- (void) cancelArrangingAssembly
{
	StepPartListController *controller = self->stepPartListController;

	if([controller isArranging] == NO)
		return;

	[self endArrangeFieldEditing];

	double pageScale = [controller arrangedPointsPerPageInch];

	[controller endArranging];
	[self showStepAfterArrangingWithPageScale:pageScale];

}//end cancelArrangingAssembly


//========== showStepAfterArrangingWithPageScale: ==============================
//
// Purpose:		After arranging ended with nothing written, turns the view back
//				to the step's angle and puts the View controls back. The page
//				keeps the size it had while arranging.
//
//==============================================================================
- (void) showStepAfterArrangingWithPageScale:(double)pageScale
{
	[self holdLPubPageDuringChange:^{
		[self updateViewingAngleToMatchStep];
	} pageScale:pageScale];

	[self updateArrangeControls];

}//end showStepAfterArrangingWithPageScale:


//========== turnArrangedStep: =================================================
//
// Purpose:		Turns the arranged step from where it is, as an instruction's
//				arrow shows: a quarter turn either way, a half turn, or over.
//
//==============================================================================
- (void) turnArrangedStep:(LDrawStepQuickTurn)turn
{
	StepPartListController *controller = self->stepPartListController;

	[controller setArrangedViewingAngle:[LDrawStepAssemblyEdit viewingAngle:[controller arrangedViewingAngle]
																  afterTurn:turn]];

}//end turnArrangedStep:


//========== layoutArrangeControls =============================================
//
// Purpose:		Fits the arranging controls into the scope bar before the step
//				controls: the scope, after its label, since every value is
//				written for it, then the row of fields, Reset, Cancel and Done,
//				and the Previous Step checkbox.
//
// Notes:		As the room runs out the row gives up its least needed controls
//				first: the labels, then the named views, the angles and the
//				offset. The size stays. A field's tooltip still says what it is.
//
//==============================================================================
- (void) layoutArrangeControls
{
	NSPopUpButton	*scopePopUp	= self->arrangeScopePopUp;
	NSTextField		*scopeLabel	= self->arrangeScopeLabel;
	NSView			*bar		= [self->arrangeFieldsContainer superview];
	NSRect			 scope		= [scopePopUp frame];
	NSRect			 reset		= [self->arrangeResetPopUp frame];
	NSDictionary	*attributes	= @{NSFontAttributeName: [scopePopUp font]};
	NSString		*title		= [[scopePopUp selectedItem] title] ?: @"";

	// The labels are as wide as their text, so the gaps before them show.
	for(NSTextField *label in @[scopeLabel, self->arrangeSizeLabel, self->arrangeOffsetLabel])
		[label setFrameSize:NSMakeSize(ceil([[label cell] cellSize].width), NSHeight([label frame]))];

	// The scope pop-up is as wide as its choice.
	scope.size.width	= ceil([title sizeWithAttributes:attributes].width) + ARRANGE_POPUP_PADDING;
	scope.origin.x		= NSMaxX([scopeLabel frame]) + ARRANGE_LABEL_GAP;
	[scopePopUp setFrame:scope];

	NSArray<NSView *>	*row		= @[self->arrangeNamedViewPopUp, self->arrangeRotationXField,
										self->arrangeRotationYField, self->arrangeRotationZField,
										self->arrangeSizeLabel, self->arrangeScaleField,
										self->arrangeOffsetLabel, self->arrangeOffsetXField,
										self->arrangeOffsetYField];
	NSRect				 container	= [self->arrangeFieldsContainer frame];
	NSRect				 previous	= [self->arrangePreviousStepCheckbox frame];
	NSRect				 cancel		= [self->arrangeCancelButton frame];
	NSRect				 done		= [self->arrangeDoneButton frame];
	CGFloat				 after		= ARRANGE_GROUP_GAP + NSWidth(reset)
									+ ARRANGE_GROUP_GAP + NSWidth(cancel) + ARRANGE_DONE_GAP + NSWidth(done)
									+ ARRANGE_GROUP_GAP + NSWidth(previous);
	CGFloat				 room		= 0.0;
	NSInteger			 level		= 0;

	// The step controls stay at the bar's end, since a step change goes on
	// arranging.
	container.origin.x	= NSMaxX(scope) + ARRANGE_GROUP_GAP;
	room				= NSMinX([self->scopeStepControlsContainer frame]) - ARRANGE_GROUP_GAP - after
						- NSMinX(container);

	// The first level whose row fits, or the last one.
	while(level < ARRANGE_LAST_LEVEL && [self layOutArrangeRow:row atLevel:level placing:NO] > room)
		level++;

	container.size.width = [self layOutArrangeRow:row atLevel:level placing:YES];
	[self->arrangeFieldsContainer setFrame:container];

	// Reset, Cancel and Done, and the Previous Step checkbox follow the row.
	reset.origin.x		= NSMaxX(container) + ARRANGE_GROUP_GAP;
	cancel.origin.x		= NSMaxX(reset) + ARRANGE_GROUP_GAP;
	done.origin.x		= NSMaxX(cancel) + ARRANGE_DONE_GAP;
	previous.origin.x	= NSMaxX(done) + ARRANGE_GROUP_GAP;

	[self->arrangeResetPopUp setFrame:reset];
	[self->arrangePreviousStepCheckbox setFrame:previous];
	[self->arrangeCancelButton setFrame:cancel];
	[self->arrangeDoneButton setFrame:done];

	self->arrangeBarWidth = NSWidth([bar bounds]);

}//end layoutArrangeControls


//========== layOutArrangeRow:atLevel:placing: =================================
//
// Purpose:		How wide the arranging row is with the controls that stay at
//				this level, and with `placing`, puts them there and hides the
//				rest. A narrow gap comes before a control of the same group,
//				and a wider one before the next group.
//
//==============================================================================
- (CGFloat) layOutArrangeRow:(NSArray<NSView *> *)row atLevel:(NSInteger)level placing:(BOOL)placing
{
	CGFloat		x		= 0.0;
	NSInteger	last	= -1;

	for(NSUInteger index = 0; index < row.count; index++)
	{
		NSView	*view		= row[index];
		BOOL	 isShown	= (ARRANGE_ROW_STAYS[index] >= level);

		if(placing)
			[view setHidden:(isShown == NO)];

		if(isShown == NO)
			continue;

		if(last >= 0)
			x += (ARRANGE_ROW_GROUPS[index] == ARRANGE_ROW_GROUPS[last]) ? ARRANGE_ROW_GAP : ARRANGE_GROUP_GAP;

		if(placing)
			[view setFrameOrigin:NSMakePoint(x, NSMinY([view frame]))];

		x		+= NSWidth([view frame]);
		last	= index;
	}

	return x;

}//end layOutArrangeRow:atLevel:placing:


//========== updateArrangeFields ===============================================
//
// Purpose:		Shows the arranged angle, as the step's REL ROTSTEP, the size
//				and the offset in the scope bar. A value that differs from what
//				the step inherits is bold, as it is what Done writes.
//
// Notes:		A field that is being typed in is left alone.
//
//==============================================================================
- (void) updateArrangeFields
{
	StepPartListController	*controller	= self->stepPartListController;
	Vector2					 inherited	= ZeroPoint2;

	[self->arrangeFieldsContainer setHidden:([controller isArranging] == NO)];

	if([controller isArranging] == NO)
		return;

	// A change of scope or of mode lays the bar out itself.
	if(NSWidth([[self->arrangeFieldsContainer superview] bounds]) != self->arrangeBarWidth)
		[self layoutArrangeControls];

	// Checked while P is held, too. The first step has no step before it, so
	// the box is off there, and the setting waits for the next step.
	BOOL hasPrevious = [controller hasPreviousStep];

	[self->arrangePreviousStepCheckbox setEnabled:hasPrevious];
	[self->arrangePreviousStepCheckbox setState:(hasPrevious && [controller isShowingPreviousStep])];

	double	scale			= [controller arrangedScale];
	double	inheritedScale	= [controller inheritedScale];
	Vector2	offset			= [controller arrangedOffsetInches];
	Tuple3	rotation		= [controller arrangedRotation];
	BOOL	inheritsOffset	= [controller getInheritedOffsetInches:&inherited];

	// The rotation is the step's own when Reset Angle would turn it.
	BOOL isTurned = [controller canResetArrangedViewingAngleForScope:LDrawStepAssemblyScopeStep];

	BOOL	isScaled	= fabs(scale - inheritedScale) >= 0.0005;
	BOOL	isMovedX	= inheritsOffset == NO || fabs(offset.x - inherited.x) >= 0.005;
	BOOL	isMovedY	= inheritsOffset == NO || fabs(offset.y - inherited.y) >= 0.005;

	[self showArrangeValue:rotation.x inField:self->arrangeRotationXField decimals:1 isChanged:isTurned];
	[self showArrangeValue:rotation.y inField:self->arrangeRotationYField decimals:1 isChanged:isTurned];
	[self showArrangeValue:rotation.z inField:self->arrangeRotationZField decimals:1 isChanged:isTurned];
	[self showArrangeValue:scale inField:self->arrangeScaleField decimals:3 isChanged:isScaled];
	[self showArrangeValue:offset.x inField:self->arrangeOffsetXField decimals:2 isChanged:isMovedX];
	[self showArrangeValue:offset.y inField:self->arrangeOffsetYField decimals:2 isChanged:isMovedY];

}//end updateArrangeFields


//========== endArrangeFieldEditing ============================================
//
// Purpose:		Ends typing in one of the scope bar's fields, which takes the
//				typed value, before arranging ends and the fields go.
//
//==============================================================================
- (void) endArrangeFieldEditing
{
	NSWindow	*window		= [self windowForSheet];
	NSResponder	*responder	= [window firstResponder];
	id			 edited		= [responder isKindOfClass:[NSText class]] ? [(NSText *)responder delegate] : nil;

	if([edited isKindOfClass:[NSView class]] && [(NSView *)edited isDescendantOf:self->arrangeFieldsContainer])
		[window makeFirstResponder:[self main3DViewport]];

}//end endArrangeFieldEditing


//========== showArrangeValue:inField:decimals:isChanged: ======================
//
// Purpose:		Writes one value into a field of the scope bar, rounded to the
//				decimals it shows, and bold when it is the step's own. A value
//				that rounds to zero has no minus sign.
//
//==============================================================================
- (void) showArrangeValue:(double)value
				  inField:(NSTextField *)field
				 decimals:(int)decimals
				isChanged:(BOOL)isChanged
{
	CGFloat		 size	= [NSFont smallSystemFontSize];
	double		 scale	= pow(10.0, decimals);
	NSString	*text	= [NSString stringWithFormat:@"%.*f", decimals, round(value * scale) / scale + 0.0];
	NSFont		*font	= isChanged ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size];

	// Not while it is typed in. Each layout calls this, so a field is only
	// touched when what it shows changes.
	if([field currentEditor] != nil)
		return;

	if([[field stringValue] isEqualToString:text] == NO)
		[field setStringValue:text];

	if([[field font] isEqual:font] == NO)
		[field setFont:font];

}//end showArrangeValue:inField:decimals:isChanged:


//========== updateArrangeControls =============================================
//
// Purpose:		Shows the Arrange button where the step can be arranged, and
//				Cancel and Done in its place while it is. While arranging, the
//				scope takes the View choice's place, and the fields the model
//				menu's. The step controls stay.
//
//==============================================================================
- (void) updateArrangeControls
{
	BOOL isArranging = [self->stepPartListController isArranging];
	BOOL stepDisplay = [[[self documentContents] activeModel] stepDisplay];

	[self->arrangeButton setHidden:([self canArrangeAssembly] == NO || isArranging)];
	[self->arrangeCancelButton setHidden:(isArranging == NO)];
	[self->arrangeDoneButton setHidden:(isArranging == NO)];

	// While arranging the scope, with its label, takes the View choice's
	// place.
	[self->arrangeScopeLabel setHidden:(isArranging == NO)];
	[self->viewLabel setHidden:isArranging];
	[self->viewAllButton setHidden:isArranging];
	[self->viewStepsButton setHidden:isArranging];

	// The zoom shown is the page's while it is drawn, so it changes with the
	// page and with arranging, even with the view's zoom the same.
	[self noteZoomPercentageChanged];

	// The button follows the Page View switch.
	NSRect button = [self->arrangeButton frame];

	button.origin.x = NSMaxX([self->lpubPageSwitch frame]) + ARRANGE_SWITCH_GAP;
	[self->arrangeButton setFrame:button];

	// The fields take the model menu's place. The Page View switch hides, but
	// the page stays shown.
	BOOL hidesPageSwitch = (stepDisplay == NO || isArranging);

	[self->submodelPopUpMenu setHidden:isArranging];
	[self->partsLimitController setHidden:isArranging];
	[self->lpubPageLabel setHidden:hidesPageSwitch];
	[self->lpubPageSwitch setHidden:hidesPageSwitch];

	// The scope is chosen first, since the layout fits the pop-up to it.
	[self->arrangeScopePopUp selectItemWithTag:LDrawArrangeScopeStepMenuTag + self->arrangeScope];
	[self layoutArrangeControls];
	[self updateArrangeFields];
	[self->arrangeScopePopUp setHidden:(isArranging == NO)];
	[self->arrangeResetPopUp setHidden:(isArranging == NO)];
	[self->arrangePreviousStepCheckbox setHidden:(isArranging == NO)];
	[self->scopeStepControlsContainer setHidden:(stepDisplay == NO)];

}//end updateArrangeControls


//========== arrangeAssembly: ==================================================
//
// Purpose:		Starts arranging the step's assembly on LPub3D's page. The
//				Arrange button and the View menu's item send it. Cancel and
//				Done end it.
//
//==============================================================================
- (IBAction) arrangeAssembly:(id)sender
{
	if([self->stepPartListController isArranging])
		return;

	[self startArrangingAssembly];

}//end arrangeAssembly:


//========== arrangeDoneClicked: ===============================================
//
// Purpose:		The scope bar's Done: writes what was arranged and ends
//				arranging, as Return does.
//
//==============================================================================
- (IBAction) arrangeDoneClicked:(id)sender
{
	[self doneArrangingAssembly];

}//end arrangeDoneClicked:


//========== arrangeCancelClicked: =============================================
//
// Purpose:		The scope bar's Cancel: ends arranging and drops what was
//				arranged, as Escape does.
//
//==============================================================================
- (IBAction) arrangeCancelClicked:(id)sender
{
	[self cancelArrangingAssembly];

}//end arrangeCancelClicked:


//========== arrangeScopeChosen: ===============================================
//
// Purpose:		The scope bar's pop-up chose which steps arranging writes for:
//				this step, this and later steps, or the whole model. Kept for
//				the document.
//
//==============================================================================
- (IBAction) arrangeScopeChosen:(id)sender
{
	NSInteger scope = [[sender selectedItem] tag] - LDrawArrangeScopeStepMenuTag;

	self->arrangeScope = MAX(LDrawStepAssemblyScopeStep, MIN(LDrawStepAssemblyScopeModel, scope));

	// The pop-up is as wide as the choice it shows.
	[self layoutArrangeControls];

}//end arrangeScopeChosen:


//========== arrangePreviousStepClicked: =======================================
//
// Purpose:		Shows or hides the previous step faintly while arranging.
//
//==============================================================================
- (IBAction) arrangePreviousStepClicked:(id)sender
{
	[self->stepPartListController setShowsPreviousStep:([sender state] == NSControlStateValueOn)];

}//end arrangePreviousStepClicked:


//========== arrangeFieldChanged: ==============================================
//
// Purpose:		A value was typed into one of the scope bar's fields while
//				arranging: the angle, the size or the offset. The model moves
//				to it at once. A value that cannot be used is put back.
//
//==============================================================================
- (IBAction) arrangeFieldChanged:(id)sender
{
	StepPartListController	*controller	= self->stepPartListController;
	double					 value		= [sender doubleValue];

	// An emptied field shows its value again.
	if([[sender stringValue] length] == 0)
	{
		[self updateArrangeFields];
		return;
	}

	// Only the typed axis changes, so the others keep all their digits.
	if(	sender == self->arrangeRotationXField
	   || sender == self->arrangeRotationYField
	   || sender == self->arrangeRotationZField )
	{
		Tuple3 rotation = [controller arrangedRotation];

		if(sender == self->arrangeRotationXField)
			rotation.x = value;
		else if(sender == self->arrangeRotationYField)
			rotation.y = value;
		else
			rotation.z = value;

		[controller setArrangedRotation:rotation];
	}
	else if(sender == self->arrangeScaleField)
	{
		if(value > 0.0)
			[controller setArrangedScale:value];
	}
	else if(sender == self->arrangeOffsetXField || sender == self->arrangeOffsetYField)
	{
		Vector2 offset = [controller arrangedOffsetInches];

		if(sender == self->arrangeOffsetXField)
			offset.x = value;
		else
			offset.y = value;

		[controller setArrangedOffsetInches:offset];
	}

	[self updateArrangeFields];

}//end arrangeFieldChanged:


//========== arrangeNamedViewChosen: ===========================================
//
// Purpose:		The Angle pull-down turns the arranged step to a view used in
//				instructions: a corner seen from LPub3D's default height, a
//				quick turn from where it is, or one of LPub3D's named views
//				straight on. Done writes it as a ROTSTEP.
//
//==============================================================================
- (IBAction) arrangeNamedViewChosen:(id)sender
{
	NSString	*name		= nil;
	double		 latitude	= 0.0;
	double		 longitude	= 0.0;

	// The corners are LPub3D's default view, mirrored or turned around.
	[LPubPliCameraAngles getLatitude:&latitude
						   longitude:&longitude
						 ofNamedView:@"LAT_LON"
							  branch:LPubCameraAnglesBranchAssembly];

	switch([[sender selectedItem] tag])
	{
		case LDrawArrangeViewDefaultMenuTag:											break;
		case LDrawArrangeViewFrontRightMenuTag:	longitude = -longitude;					break;
		case LDrawArrangeViewBackLeftMenuTag:	longitude = 180.0 - longitude;			break;
		case LDrawArrangeViewBackRightMenuTag:	longitude = longitude - 180.0;			break;
		case LDrawArrangeViewFrontMenuTag:		name = @"FRONT";						break;
		case LDrawArrangeViewBackMenuTag:		name = @"BACK";							break;
		case LDrawArrangeViewLeftMenuTag:		name = @"LEFT";							break;
		case LDrawArrangeViewRightMenuTag:		name = @"RIGHT";						break;
		case LDrawArrangeViewTopMenuTag:		name = @"TOP";							break;
		case LDrawArrangeViewBottomMenuTag:		name = @"BOTTOM";						break;
		case LDrawArrangeTurnLeftMenuTag:		[self turnArrangedStep:LDrawStepQuickTurnLeft];			return;
		case LDrawArrangeTurnRightMenuTag:		[self turnArrangedStep:LDrawStepQuickTurnRight];		return;
		case LDrawArrangeTurnAroundMenuTag:		[self turnArrangedStep:LDrawStepQuickTurnAround];		return;
		case LDrawArrangeTurnUpsideDownMenuTag:	[self turnArrangedStep:LDrawStepQuickTurnUpsideDown];	return;
		default:																		return;
	}

	if(		name != nil
	   &&	[LPubPliCameraAngles getLatitude:&latitude
								   longitude:&longitude
								 ofNamedView:name
									  branch:LPubCameraAnglesBranchAssembly] == NO)
		return;

	[self->stepPartListController setArrangedViewingAngle:[LDrawStepAssemblyEdit viewingAngleForLatitude:latitude
																							   longitude:longitude]];

}//end arrangeNamedViewChosen:


//========== arrangeResetChosen: ===============================================
//
// Purpose:		The scope bar's Reset pull-down puts back the step's angle,
//				size, place, or all three: for one step or later steps what it
//				has without its own lines, which Done then takes out, and for
//				the whole model what it had when arranging started. Below
//				those, it lines the step up with the previous step, or centers
//				it on the page.
//
//==============================================================================
- (IBAction) arrangeResetChosen:(id)sender
{
	StepPartListController	*controller	= self->stepPartListController;
	NSInteger				 tag		= [[sender selectedItem] tag];

	if(tag == LDrawArrangeResetAngleMenuTag || tag == LDrawArrangeResetAllMenuTag)
		[controller resetArrangedViewingAngleForScope:self->arrangeScope];

	if(tag == LDrawArrangeResetScaleMenuTag || tag == LDrawArrangeResetAllMenuTag)
		[controller resetArrangedScaleForScope:self->arrangeScope];

	if(tag == LDrawArrangeResetPositionMenuTag || tag == LDrawArrangeResetAllMenuTag)
		[controller resetArrangedOffsetForScope:self->arrangeScope];

	if(tag == LDrawArrangeAlignPreviousMenuTag)
		[controller alignArrangedStepWithPreviousStep];

	if(tag == LDrawArrangeCenterOnPageMenuTag)
		[controller centerArrangedStepOnPage];

}//end arrangeResetChosen:


@end

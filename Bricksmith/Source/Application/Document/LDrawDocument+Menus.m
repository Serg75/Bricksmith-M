//==============================================================================
//
// File:		LDrawDocument+Menus.m
//
// Purpose:		Enabling menu and toolbar items, and building the menus that list
//				the file's models and a part's related parts.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument+Menus.h"

#import <LDrawCore/LDrawDirective.h>
#import <LDrawCore/LDrawFile.h>
#import <LDrawCore/LDrawKeys.h>
#import <LDrawCore/LDrawLSynth.h>
#import <LDrawCore/LDrawMPDModel.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawCore/LDrawPaths.h>
#import <LDrawEditing/LDrawInsertion.h>
#import <LDrawEditing/LDrawMLCadGroup.h>
#import <LDrawEditing/LDrawPasteboard.h>
#import <LDrawEditing/LDrawSelection.h>
#import <LDrawEditing/LDrawStructure.h>
#import <LDrawFeatures/LDrawGrid.h>
#import <LDrawFeatures/LDrawRelatedParts.h>
#import <LDrawFeatures/LDrawStepCallout.h>
#import <LDrawStepEditing/LDrawStepCalloutEdit.h>

#import "DocumentToolbarController.h"
#import "LDrawDocument+Arranging.h"
#import "LDrawDocument+Selection.h"
#import "LDrawDocumentInternal.h"
#import "LDrawFileOutlineView.h"
#import "StepPartListController.h"


//---------- AppendChoicesToNewItem --------------------------------------------
//
// Purpose:		Appends related-part choices to a parent menu. The host still
//				builds NSMenuItems.
//
//------------------------------------------------------------------------------
void AppendChoicesToNewItem(
					NSMenu *	parent_menu,	// Menu we append to
					LDrawRelatedPartsMenuGroup * group)
{
	NSUInteger i, counter;
	NSMenuItem * my_item = nil;
	NSMenu * choices_menu = nil;

	if(group.style != LDrawRelatedPartsMenuMerged)
	{
		my_item = [[NSMenuItem alloc] initWithTitle:group.title action:NULL keyEquivalent:@""];
		[parent_menu addItem:my_item];

		choices_menu = [[NSMenu alloc] initWithTitle:[LDrawRelatedParts relatedPartsChoicesSubmenuTitle]];
		[my_item setSubmenu:choices_menu];
	}
	else
		choices_menu = parent_menu;

	counter = [group.choices count];
	for(i = 0; i < counter; ++i)
	{
		LDrawRelatedPart * ps = group.choices[i];

		NSMenuItem * ps_item = [[NSMenuItem alloc] initWithTitle:[group titleForChoice:ps]
														  action:@selector(addRelatedPartClicked:)
												   keyEquivalent:@""];
		[choices_menu addItem:ps_item];
		[ps_item setRepresentedObject:ps];
	}

}//end AppendChoicesToNewItem


@implementation LDrawDocument (Menus)

//========== validateMenuItem: =================================================
//
// Purpose:		Determines whether the given menu item should be available.
//				This method is called automatically each time a menu is opened.
//				We identify the menu item by its tag, which is defined in
//				LDrawKeys.h.
//
//==============================================================================
- (BOOL) validateMenuItem:(NSMenuItem *)menuItem
{
	if([menuItem action] == @selector(convertSelectionToCallout:))
		return [LDrawStepCalloutEdit canConvertSelection:[self selectedObjects]];

	if([menuItem action] == @selector(convertCalloutToParts:))
	{
		LDrawStepCallout *callout = [LDrawStepCalloutEdit calloutInSelection:[self selectedObjects]];
		return callout != nil && [LDrawStepCalloutEdit canExpandCallout:callout];
	}

	NSInteger       tag             = [menuItem tag];
	NSArray         *selectedItems  = [self selectedObjects];
	LDrawPart       *selectedPart   = [self selectedPart];
	NSPasteboard    *pasteboard     = [NSPasteboard generalPasteboard];
	LDrawMPDModel   *activeModel    = [[self documentContents] activeModel];
	BOOL            enable          = NO;

	switch(tag)
	{
		////////////////////////////////////////
		//
		// File Menu
		//
		////////////////////////////////////////

		case LDrawRevealInFinderTag:
			enable = ([self fileURL] != nil);
			break;

		////////////////////////////////////////
		//
		// Edit Menu
		//
		////////////////////////////////////////

		case LDrawCutMenuTag:
		case LDrawCopyMenuTag:
		case LDrawDeleteMenuTag:
		case LDrawDuplicateMenuTag:
		case LDrawRotatePositiveXTag:
		case LDrawRotateNegativeXTag:
		case LDrawRotatePositiveYTag:
		case LDrawRotateNegativeYTag:
		case LDrawRotatePositiveZTag:
		case LDrawRotateNegativeZTag:
			enable = [selectedItems count] > 0;
			break;

		case LDrawChangeOriginMenuTag:
		case LDrawAxesByPartRotationMenuTag:
			enable = [LDrawStructure selectionCanChangeOrigin:selectedItems];
			break;

		case LDrawChangeOriginByRotationMenuTag:
			enable = [LDrawStructure selectionCanChangeOriginByRotation:selectedItems];
			break;

		case LDrawSplitModelMenuTag:
			enable = [LDrawStructure selectionCanSplitModel:selectedItems];
			break;

		case LDrawMoveToParentMenuTag:
			enable = [LDrawStructure selectionCanMoveToParentModel:selectedItems];
			break;

		case LDrawSplitStepMenuTag:
			// Direct children of steps, all from the same model.
			enable = [LDrawStructure selectionCanSplitStep:selectedItems];
			break;


		case LDrawPasteMenuTag:
			enable = [[pasteboard types] containsObject:LDrawDirectivePboardType];
			break;


		////////////////////////////////////////
		//
		// Tools Menu
		//
		////////////////////////////////////////

		//The grid menus are always enabled, but this is a fine place to keep
		// track of their state.
		case LDrawGridFineMenuTag:
		case LDrawGridMediumMenuTag:
		case LDrawGridCoarseMenuTag:
			[menuItem setState:[LDrawGrid menuItemShouldBeSelectedForGridModeTag:tag
																	 currentMode:self->gridMode]];
			enable = YES;
			break;

		case LDrawCoordModelMenuTag:
		case LDrawCoordPartMenuTag:
			[menuItem setState:[LDrawGrid menuItemShouldBeSelectedForGridOrientationTag:tag
																	 currentOrientation:self->gridOrientation]];
			enable = YES;
			break;

		////////////////////////////////////////
		//
		// View Menu
		//
		////////////////////////////////////////

		case LDrawUseSelectionForSpinCenterMenuTag:
			enable = [selectedItems count] > 0;
			break;

		case LDrawResetSpinCenterMenuTag:
			enable = (V3EqualPoints(ZeroPoint3, [[self->documentContents activeModel] rotationCenter]) == NO);
			break;

		case LDrawStepDisplayMenuTag:
			[menuItem setState:([activeModel stepDisplay])];
			enable = YES;
			break;

		case LDrawNextStepMenuTag:
		case LDrawPreviousStepMenuTag:
			enable = [activeModel stepDisplay];
			break;

		case LDrawArrangeAssemblyMenuTag:
			enable = [self canArrangeAssembly] && [self->stepPartListController isArranging] == NO;
			break;


		////////////////////////////////////////
		//
		// Piece Menu
		//
		////////////////////////////////////////

		case LDrawHidePieceMenuTag:
			enable = [LDrawSelection selection:selectedItems containsVisibility:YES];
			break;

		case LDrawShowPieceMenuTag:
			enable = [LDrawSelection selection:selectedItems containsVisibility:NO];
			break;

		case LDrawSnapToGridMenuTag:
			enable = (selectedPart != nil);
			break;

		case LDrawGotoModelMenuTag:
			enable = (selectedPart != nil && [selectedItems count] == 1);
			break;

		case LDrawCompareWithLibraryMenuTag:
			enable = (	selectedPart != nil
					  &&	[selectedItems count] == 1
					  &&	[selectedPart referencedMPDSubmodel] == nil
					  &&	[[LDrawPaths sharedPaths] overridesPath] != nil );
			break;

		case LDrawSetGroupMenuTag:
			enable = [LDrawMLCadGroup selectionCanSetGroup:selectedItems];
			break;

		////////////////////////////////////////
		//
		// Model Menu
		//
		////////////////////////////////////////

		case LDrawAddModelSelectionMenuTag:
			enable = [LDrawStructure selectionCanSplitModel:selectedItems];
			break;

		case LDrawCenterModelMenuTag:
		{
			float gridSpacing = [LDrawGrid spacingForMode:self->gridMode
										 fromUserDefaults:[NSUserDefaults standardUserDefaults]];
			enable = [LDrawStructure canCenterModel:activeModel gridSpacing:gridSpacing];
			break;
		}

		case LDrawSubmodelReferenceMenuTag:
			//we can't insert a reference to the active model into itself.
			// That would be an inifinite loop.
			enable = [LDrawInsertion canInsertSubmodel:[menuItem representedObject]
									   intoActiveModel:activeModel];
			break;

		case LDrawRelatedPartMenuTag:
			enable = [menuItem submenu] != nil;
			break;

		case LDrawLSynthHoseMenuTag:
		case LDrawLSynthBandMenuTag:
			// This is just like inserting a part
			enable = YES;
			break;

		case LDrawLSynthHoseConstraintMenuTag:
		case LDrawLSynthBandConstraintMenuTag:
			// We can only insert a constraint into an LDrawLSynth part.
			// Ensure it (or a constraint) is selected
			enable = [LDrawInsertion canInsertLSynthConstraintForPart:selectedPart];
			break;

// TODO: add these in later
//        case LDrawLSynthSurroundInsideOutsideTag:
//            // INSIDE/OUTSIDE pairs can only surround constraints under a single LSynth part
//            // Valid selections are therefore an LSynth part, a single constraint or multiple
//            // contiguous constraints.
//            enable = NO;
//
//            // Single object selected, and is constraint or LSynth part
//            if ([selectedItems count] == 1) {
//                if ([[selectedItems objectAtIndex:0] isKindOfClass:[LDrawLSynth class]] ||
//                    [[fileContentsOutline parentForItem:[selectedItems objectAtIndex:0]]
//                        isKindOfClass:[LDrawLSynth class]]) {
//                    enable = YES;
//                }
//            }
//
//            // More than one thing selected.  Check they are direct siblings and contiguous
//            else {
//                NSMutableSet *parents = [[NSMutableSet alloc] init];
//                for (LDrawDirective *directive in selectedItems) {
//                    [parents addObject:[fileContentsOutline parent]];
//
//                }
//            }
//
//            break;
//
//        case LDrawLSynthInvertInsideOutsideTag:
//            enable = YES;
//            break;

		case LDrawLSynthInsertInsideTag:
			enable = YES;
			break;

		case LDrawLSynthInsertOutsideTag:
			enable = YES;
			break;



		////////////////////////////////////////
		//
		// Something else.
		//
		////////////////////////////////////////

		default:
			//We are an NSDocument; it has its own validator to track certain
			// items.
			enable = [super validateMenuItem:menuItem];
			break;
	}

	return enable;

}//end validateMenuItem:


//========== validateToolbarItem: ==============================================
//
// Purpose:		Toolbar validation: eye candy that probably slows everything to
//				a crawl.
//
//==============================================================================
- (BOOL)validateToolbarItem:(NSToolbarItem *)item
{
	LDrawPart		*selectedPart	= [self selectedPart];
//	NSArray			*selectedItems	= [self selectedObjects];
	NSString		*identifier		= [item itemIdentifier];
	BOOL			 enabled		= NO;

	//Must have something selected.
	//Must have a part selected.
	if([identifier isEqualToString:TOOLBAR_SNAP_TO_GRID]  )
	{
		enabled = (selectedPart != nil);
	}

	//We don't have special conditions for it; give it a pass.
	else
		enabled = YES;

	return enabled;

}//end validateToolbarItem:


//**** NSMenu ****
//========== menuNeedsUpdate: ==================================================
//
// Purpose:		Just before the scope pop-up opens, Whole Model is offered only
//				when the whole model can take the arranged angle. Before the
//				Reset pull-down opens, Angle is offered only when it would turn
//				the step, Position only when an offset can put the step back,
//				and Align with Previous Step only when where the previous step
//				sat is known.
//
//==============================================================================
- (void) menuNeedsUpdate:(NSMenu *)menu
{
	StepPartListController *controller = self->stepPartListController;

	if(menu == [self->arrangeScopePopUp menu])
	{
		BOOL canWrite = [controller canWriteArrangedScope:LDrawStepAssemblyScopeModel];

		[[menu itemWithTag:LDrawArrangeScopeModelMenuTag] setEnabled:canWrite];
	}
	else if(menu == [self->arrangeResetPopUp menu])
	{
		BOOL canAlign = [controller canAlignArrangedStepWithPreviousStep];
		BOOL canTurn  = [controller canResetArrangedViewingAngleForScope:self->arrangeScope];
		BOOL canMove  = [controller canResetArrangedOffsetForScope:self->arrangeScope];

		[[menu itemWithTag:LDrawArrangeResetAngleMenuTag] setEnabled:canTurn];
		[[menu itemWithTag:LDrawArrangeResetPositionMenuTag] setEnabled:canMove];
		[[menu itemWithTag:LDrawArrangeAlignPreviousMenuTag] setEnabled:canAlign];
	}

}//end menuNeedsUpdate:


// MARK: -

//========== addModelsToMenus ==================================================
//
// Purpose:		Creates a menu used to switch the active model. A list of all
//				the models in the document is inserted into the Models menu in
//				the application's menu bar; the active model gets a check next
//				to it.
//
//				We also regenerate the Insert Reference submenu (for inserting
//				MPD submodels as parts in a different model). They require
//				additional validation which occurs in validateMenuItem.
//
//==============================================================================
- (void) addModelsToMenus
{
	NSMenu          *mainMenu           = [NSApp mainMenu];
	NSMenu          *modelMenu          = [[mainMenu itemWithTag:LDrawModelsMenuTag] submenu];
	NSMenu          *referenceMenu      = [[modelMenu itemWithTag:LDrawInsertReferenceMenuTag] submenu];
	NSInteger       separatorIndex      = [modelMenu indexOfItemWithTag:LDrawModelsSeparatorMenuTag];
	NSMenuItem      *modelItem          = nil;
	NSMenuItem      *referenceItem      = nil;
	NSArray         *models             = [[self documentContents] submodels];
	LDrawMPDModel   *currentModel       = nil;
	NSString        *modelDescription   = nil;
	NSInteger       counter             = 0;

	[self clearModelMenus];

	//Create menu items for each model.
	for(counter = 0; counter < [models count]; counter++)
	{
		currentModel		= models[counter];
		modelDescription	= [currentModel browsingDescription];

		//
		// Active Model menu items
		//
		modelItem = [[NSMenuItem alloc] init];
		[modelItem setTitle:modelDescription];
		[modelItem setRepresentedObject:currentModel];
		[modelItem setTarget:self];
		[modelItem setAction:@selector(modelSelected:)];

		//
		// MPD reference menu items
		//
		referenceItem = [[NSMenuItem alloc] init];
		[referenceItem setTitle:modelDescription];
		[referenceItem setRepresentedObject:currentModel];
		//We set the same tag for all items in the reference menu.
		// Validation will distinguish them with their represented objects.
		[referenceItem setTag:LDrawSubmodelReferenceMenuTag];
		[referenceItem setTarget:self];
		[referenceItem setAction:@selector(addSubmodelReferenceClicked:)];

		//
		// Insert the new item at the end.
		//
		[modelMenu insertItem:modelItem atIndex:separatorIndex+counter+1];
		[referenceMenu addItem:referenceItem];
		[[addReferenceButton menu] addItem:[referenceItem copy]];
		[[self->submodelPopUpMenu menu] addItem:[modelItem copy]];

		//
		// Set (or re-set) the selected state
		//
		if([[self documentContents] activeModel] == currentModel)
		{
			[modelItem setState:NSControlStateValueOn];
			[self->submodelPopUpMenu selectItemAtIndex:counter];
		}
	}

}//end addModelsToMenus


//========== clearModelMenus ===================================================
//
// Purpose:		Removes all submodels from the menus. There are two places we
//				track the submodels: in the Model menu (for selecting the active
//				model, and in the references submenu (for inserting submodels as
//				parts).
//
//==============================================================================
- (void) clearModelMenus
{
	NSMenu      *mainMenu       = [NSApp mainMenu];
	NSMenu      *modelMenu      = [[mainMenu itemWithTag:LDrawModelsMenuTag] submenu];
	NSMenu      *referenceMenu  = [[modelMenu itemWithTag:LDrawInsertReferenceMenuTag] submenu];
	NSInteger   separatorIndex  = [modelMenu indexOfItemWithTag:LDrawModelsSeparatorMenuTag];
	NSInteger   counter         = 0;

	//Kill all model menu items.
	for(counter = [modelMenu numberOfItems]-1; counter > separatorIndex; counter--)
		[modelMenu removeItemAtIndex: counter];

	for(counter = [referenceMenu numberOfItems]-1; counter >= 0; counter--)
		[referenceMenu removeItemAtIndex:counter];

	for(counter = [addReferenceButton numberOfItems]-1; counter > 0; counter--)
		[self->addReferenceButton removeItemAtIndex:counter];

	[self->submodelPopUpMenu removeAllItems];

}//end clearModelMenus


//========== buildRelatedPartsMenus ============================================
//
// Purpose:		This kills and rebuilds the related-parts menu.
//
//==============================================================================
- (void) buildRelatedPartsMenus
{
	NSMenu      *mainMenu       = [NSApp mainMenu];
	NSMenu      *modelMenu      = [[mainMenu itemWithTag:LDrawModelsMenuTag] submenu];
	NSMenuItem	*relatedItem	= [modelMenu itemWithTag:LDrawRelatedPartMenuTag];


	if ([relatedItem hasSubmenu])
	{
		[relatedItem setSubmenu:nil];
	}

	// Shared part-type among selected parts, or nil if none or mixed types.
	NSString *parentName = [LDrawSelection sharedReferenceNameInSelection:selectedDirectives];

	if(parentName != nil)
	{
		NSString *relatedPath = [LDrawRelatedParts databasePathInBundle:[NSBundle mainBundle]];
		LDrawRelatedPartsMenuPlan *plan = [[LDrawRelatedParts sharedRelatedPartsWithFilePath:relatedPath]
											menuPlanForParentName:parentName];

		if(plan != nil)
		{
			NSMenu * kids_and_roles = [[NSMenu alloc] initWithTitle:[LDrawRelatedParts relatedPartsMenuTitle]];

			[relatedItem setSubmenu:kids_and_roles];
			[relatedItem setEnabled:TRUE];

			for(LDrawRelatedPartsMenuGroup *group in plan.childGroups)
			{
				AppendChoicesToNewItem(kids_and_roles, group);
			}

			if([plan.roleGroups count] > 0)
			{
				[kids_and_roles addItem:[NSMenuItem separatorItem]];

				for(LDrawRelatedPartsMenuGroup *group in plan.roleGroups)
				{
					AppendChoicesToNewItem(kids_and_roles, group);
				}
			}
		}
	}


}//end buildRelatedPartsMenus


@end

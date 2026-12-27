//==============================================================================
//
//  File:       LDrawModel.h
//  Package:    LDrawCore
//
//  Purpose:    Represents a collection of Lego bricks that form a single model.
//
//  Created by Allen Smith on 2/19/05.
//  Copyright (c) 2005. All rights reserved.
//
//==============================================================================

#import <Foundation/Foundation.h>

#import <LDrawCore/LDrawContainer.h>
#import <LDrawCore/LDrawCoreRenderer.h>
@class LDrawColor;
@class LDrawColorLibrary;
@class LDrawFile;
@class LDrawStep;

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @enum       LDrawStepGhosting
///
/// @abstract   Whether one model draws the steps before the one on display as
///             ghosts.
///
//------------------------------------------------------------------------------
typedef NS_ENUM(NSInteger, LDrawStepGhosting) {
	/// As +ghostsPreviousSteps says.
	LDrawStepGhostingShared	= 0,
	LDrawStepGhostingNever	= 1,
	LDrawStepGhostingAlways	= 2
};


//------------------------------------------------------------------------------
///
/// @class      LDrawModel
///
/// @abstract   Represents a collection of Lego bricks that form a single model.
///
//------------------------------------------------------------------------------
@interface LDrawModel : LDrawContainer <NSCoding>
{
	NSString				*modelDescription;
	NSString				*fileName;
	NSString				*author;
	Point3					rotationCenter;

	LDrawColorLibrary		*colorLibrary;			// in-scope !COLOURS local to the model
	BOOL					 stepDisplayActive;		// YES if we are only display steps 1-currentStepDisplayed
	NSUInteger				 currentStepDisplayed;	// display up to and including this step index
	LDrawStepGhosting		 stepGhosting;			// this model's own answer to +ghostsPreviousSteps
	float					 stepGhostAlpha;		// and to +ghostAlpha; 0 follows it
	LDrawColor				*placedColor;			// the main color's hue when the model is shown on its own

	BOOL					 anyGroupSuppressed;	// YES if any subdirective is currently dropped or ghosted
													// by an !LPUB REMOVE GROUP, so a clearing pass is owed
	BOOL					 derivedWithGroupHiding;// values of +hidesRemovedGroupsInStepDisplay and
	BOOL					 derivedWithGhosting;	// +showsRemovedGroupsAsGhosts the last derivation ran
													// under, so a preference change re-derives

	Box3					cachedBounds;			// bounds of the model - only covers steps that are showing

	//steps are stored in the superclass.

	// Drag and Drop
	LDrawStep				*draggingDirectives;

	BOOL					isOptimized;			// Were we ever structure-optimized - used to optimize out
													// some drawing on library parts.
	LDrawMeshHandle			dl;						// Cached DL if we have one.
	LDrawMeshCleanup_f		dl_dtor;
}

//Initialization
+ (id) model;

// Host-injected: whether step display honors `0 !LPUB REMOVE GROUP`. All mode
// always does. Defaults to YES; the host pushes the user's preference at
// launch and whenever it changes. This class does not read
// standardUserDefaults.
+ (BOOL) hidesRemovedGroupsInStepDisplay;
+ (void) setHidesRemovedGroupsInStepDisplay:(BOOL)flag;

// Host-injected: whether All mode draws a removed group translucent instead of
// dropping it. Step display is unaffected. Defaults to NO.
+ (BOOL) showsRemovedGroupsAsGhosts;
+ (void) setShowsRemovedGroupsAsGhosts:(BOOL)flag;

// Host-injected: whether step display draws everything built before the step on
// display as translucent ghosts, leaving only that step solid. All mode is
// unaffected. Defaults to NO.
+ (BOOL) ghostsPreviousSteps;
+ (void) setGhostsPreviousSteps:(BOOL)flag;

// Host-injected: how solid a ghost draws, for both kinds -- removed groups and
// previous steps. Clamped to LDRAW_MIN_GHOST_ALPHA...LDRAW_MAX_GHOST_ALPHA.
// Defaults to LDRAW_DEFAULT_GHOST_ALPHA.
+ (float) ghostAlpha;
+ (void) setGhostAlpha:(float)alpha;

// One model's own answers to the two above, for a copy that is drawn apart
// from the host's views, such as the pages of a printed book. They are not
// saved or copied with the model. An alpha of 0, the default, follows
// +ghostAlpha; any other is clamped as it is.
- (LDrawStepGhosting) stepGhosting;
- (void) setStepGhosting:(LDrawStepGhosting)ghosting;
- (float) stepGhostAlpha;
- (void) setStepGhostAlpha:(float)alpha;

// The color this model is placed in, for a host that shows it on its own, such
// as on its own pages of a printed book. When it is the file's active model,
// its parts in the main color are drawn in it. A part that places the model
// still gives it its own color. Not saved or copied with the model. Nil, the
// default, leaves the main color as it is.
- (nullable LDrawColor *) placedColor;
- (void) setPlacedColor:(nullable LDrawColor *)color;

/// The display list of the model's own primitives, made now if there is none
/// or it is out of date. NULL if it has none. The model keeps it.
- (LDrawMeshHandle) meshWithRenderer:(id<LDrawCoreRenderer>)renderer;

//Accessors
- (NSString *) category;

/// Whether a type line in the header, such as `0 !LDRAW_ORG Unofficial_Part`, marks this model as a part.
- (BOOL) isInlinePart;

- (LDrawColorLibrary *) colorLibrary;
- (nullable NSArray *) draggingDirectives;
- (nullable LDrawFile *)enclosingFile;
- (NSString *)modelDescription;
- (NSString *)fileName;
- (NSString *)author;
- (NSUInteger) maximumStepIndexForStepDisplay;
- (Tuple3) rotationAngleForStepAtIndex:(NSUInteger)stepNumber;
- (Point3) rotationCenter;
- (BOOL) stepDisplay;
- (NSArray *) steps;
- (nullable LDrawStep *) visibleStep;

- (void) setDraggingDirectives:(nullable NSArray *)directives;
- (void) setModelDescription:(NSString *)newDescription;
- (void) setFileName:(NSString *)newName;
- (void) setAuthor:(NSString *)newAuthor;
- (void) setRotationCenter:(Point3)newPoint;
- (void) setStepDisplay:(BOOL)flag;
- (void) setMaximumStepIndexForStepDisplay:(NSUInteger)stepIndex;

//Actions
- (LDrawStep *) addStep;
- (void) addStep:(LDrawStep *)newStep;
- (void) makeStepVisible:(LDrawStep *)step;

//Utilities
- (NSUInteger) maxStepIndexToOutput;
/// Brings the derived MLCAD group visibility up to date if it has gone stale.
/// Every drawing, bounds and picking entry point calls this first; it is
/// exposed so that a test can drive the derivation without a part library.
- (void) updateGroupSuppressionIfNeeded;
/// Whether the steps built before the one on display draw as translucent
/// ghosts, and how solid. Exposed so a test can check the rule without a
/// renderer.
- (BOOL) drawsPreviousStepsAsGhosts;
- (float) alphaOfPreviousSteps;
- (NSUInteger) numberElements;
- (void) optimizeStructure;
- (NSUInteger) parseHeaderFromLines:(NSArray *)lines beginningAtIndex:(NSUInteger)index;
- (BOOL) line:(NSString *)line isValidForHeader:(NSString *)headerKey info:(NSString * _Nullable * _Nullable)infoPtr;

@end

NS_ASSUME_NONNULL_END

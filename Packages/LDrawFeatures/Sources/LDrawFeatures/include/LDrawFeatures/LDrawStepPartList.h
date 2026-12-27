//==============================================================================
//
//  File:       LDrawStepPartList.h
//  Package:    LDrawFeatures
//
//  Created by Sergey Slobodenyuk on 2026-09-09.
//
//==============================================================================

#import <Foundation/Foundation.h>

@class LDrawModel;
@class LDrawStep;
@class LDrawStepPartListEntry;

@class LDrawPartListOrientations;

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawStepPartList
///
/// @abstract   Collects the parts a single step consumes, grouped by design and
///             color.
///
/// @discussion The list says what the step uses, not what is drawn. A hidden
///             part is listed. A part dropped by `REMOVE GROUP` or inside a
///             `PLI BEGIN IGN` range is not. A reference that does not resolve
///             is listed and flagged `isMissing`. Earlier steps are not walked.
///
//------------------------------------------------------------------------------
@interface LDrawStepPartList : NSObject

/// Entries for the given step, in display order. Empty when `step` is nil.
+ (NSArray<LDrawStepPartListEntry *> *) entriesForStep:(nullable LDrawStep *)step
	NS_SWIFT_NAME(entries(forStep:));

/// Entries for the step the model has on display, or for its last step when
/// the model is not in Steps mode. Empty when `model` is nil.
///
/// Works out group suppression first, so a `REMOVE GROUP` that just came into
/// scope is honored.
+ (NSArray<LDrawStepPartListEntry *> *) entriesForVisibleStepOfModel:(nullable LDrawModel *)model
	NS_SWIFT_NAME(entries(forVisibleStepOf:));

/// The step a layout or an edit is made for: the one the model has on
/// display, unless +performShowingStep:ofModel:block: names another.
+ (nullable LDrawStep *) shownStepOfModel:(nullable LDrawModel *)model NS_SWIFT_NAME(shownStep(of:));

/// Gives that step's place among the model's steps, when another step than
/// the one on display is named. NO, and `outIndex` as it was, when none is.
+ (BOOL) getShownStepIndex:(NSUInteger *)outIndex ofModel:(nullable LDrawModel *)model;

/// Runs the block with `step` standing for the step `model` has on display,
/// in every layout and every page edit made while it runs. The model itself
/// is not changed. One block can run inside another.
+ (void) performShowingStep:(LDrawStep *)step
					ofModel:(LDrawModel *)model
					  block:(void (NS_NOESCAPE ^)(void))block
	NS_SWIFT_NAME(performShowing(_:of:block:));

/// Whether a list should be shown for the model's visible step. The preference
/// must be on. A `PLI SHOW FALSE` in force for the step then hides it, read
/// with the same scope rules as every other LPub meta. Steps view mode is not
/// checked.
+ (BOOL) isShownForVisibleStepOfModel:(nullable LDrawModel *)model
	NS_SWIFT_NAME(isShown(forVisibleStepOf:));


// MARK: - Host-injected preferences
//
// LDrawFeatures never reads NSUserDefaults. The host pushes these values in.

/// Whether the parts list is shown at all. Default NO.
+ (BOOL) isEnabled;
+ (void) setEnabled:(BOOL)flag;

/// Whether a reference to a submodel or peer file gets a row of its own, never
/// its contents. Default NO. A part-like submodel always gets a row.
+ (BOOL) includesSubmodels;
+ (void) setIncludesSubmodels:(BOOL)flag;

/// Whether a submodel a callout shows the steps of is listed like any other
/// placement: by a row of its own when submodels have rows, never by its
/// parts. Default NO. For a host that builds a called-out submodel on pages
/// of its own. The step on display then shows no box for a callout.
+ (BOOL) listsCalledOutSubmodels;
+ (void) setListsCalledOutSubmodels:(BOOL)flag;

/// Whether a model is a part rather than an assembly. True when its header
/// says so, or when it holds nothing but primitives, subparts, raw geometry,
/// LSynth hoses and bands, and submodels that are themselves part-like. One
/// catalog part makes it an assembly. An empty model and nil are not parts.
+ (BOOL) isPartLikeModel:(nullable LDrawModel *)model NS_SWIFT_NAME(isPartLike(_:));

/// The catalog part a model says it is, such as "32580.dat", or nil. A part
/// bent along an LDCad path names the part it was made from in its
/// `!LDCAD PATH_LENGTH` line, among the lines before its first piece. Such a
/// model is part-like, and is counted and listed as that part.
+ (nullable NSString *) catalogPartNameOfModel:(nullable LDrawModel *)model NS_SWIFT_NAME(catalogPartName(of:));

/// Whether the icons follow the step's own rotation, so they match the
/// assembly beside them. When NO they hold one fixed angle for the whole
/// document, like LPub3D's `PLI VIEW_ANGLE`. Default YES.
+ (BOOL) followsStepRotation;
+ (void) setFollowsStepRotation:(BOOL)flag;

/// Whether the viewport shows LPub3D's printed page. Default NO. When on, the
/// zoom sets how many points a page inch covers, and the list is sized in
/// those. When off, the icons keep a fixed size.
+ (BOOL) usesLPubScale;
+ (void) setUsesLPubScale:(BOOL)flag;

/// Whether the callouts' boxes are put on LPub3D's page by themselves. Default
/// NO. When on, a callout's PLACEMENT line and its offset are not read: each
/// box goes beside the step's assembly, on the side nearest what it calls
/// out, where there is room. A box then cannot be dragged, since the line a
/// drag writes would not be read.
+ (BOOL) placesCalloutsAutomatically;
+ (void) setPlacesCalloutsAutomatically:(BOOL)flag;

/// Whether a callout's box that the file gives no place is put on LPub3D's
/// page by itself. Default NO. When on, a callout with no PLACEMENT line of
/// its own goes beside the step's assembly, clear of the parts list and of
/// the other boxes, where LPub3D puts every such box on the same spot. A box
/// the file places stays where the file puts it. A box put by itself can
/// still be dragged: the drag writes its PLACEMENT line, and the file places
/// it from then on.
+ (BOOL) placesUnplacedCalloutsAutomatically;
+ (void) setPlacesUnplacedCalloutsAutomatically:(BOOL)flag;

/// Whether LPub3D's page takes the shape of the view it is shown in. Default
/// NO. When on, the page keeps the file's measurements and grows on one side
/// until it has the view's shape: taller in a tall view, wider in a wide one.
/// It fits the view at the same scale, and what is placed on it has the room
/// the view has.
+ (BOOL) pageFollowsHostShape;
+ (void) setPageFollowsHostShape:(BOOL)flag;

/// Whether LPub3D's page shows its number, as the file prints it. Default NO,
/// for a host that shows the number its own way.
+ (BOOL) showsPageNumber;
+ (void) setShowsPageNumber:(BOOL)flag;

/// Whether LPub3D's page shows the number of its step in its top left
/// corner, with the parts list beside it. Default NO. It is the host's own
/// switch: the file's SHOW_STEP_NUMBER line is not asked, and the number is
/// drawn like the page's number. The steps in a callout's box are numbered
/// as the file says.
+ (BOOL) showsStepNumbers;
+ (void) setShowsStepNumbers:(BOOL)flag;

/// Whether LPub3D's page shows a sign when the model is seen turned from the
/// step before, in the free space beside the assembly. Default NO. It is the
/// host's own switch: the file's ROTATE_ICON DISPLAY line is not asked.
/// A callout's box has no such sign.
+ (BOOL) showsTurnSigns;
+ (void) setShowsTurnSigns:(BOOL)flag;

/// The numbers a host gives the steps of a model, one for each step in the
/// steps' order. Nil, the default, counts the model's steps from 1. A host
/// whose book prints a submodel's steps on pages between the steps of the
/// model that uses it can number the steps of the whole book in one run this
/// way. A step given no number, or 0, keeps its place in the model. The
/// numbers are kept until the model goes away.
+ (nullable NSArray<NSNumber *> *) stepNumbersOfModel:(nullable LDrawModel *)model
	NS_SWIFT_NAME(stepNumbers(of:));
+ (void) setStepNumbers:(nullable NSArray<NSNumber *> *)numbers ofModel:(LDrawModel *)model
	NS_SWIFT_NAME(setStepNumbers(_:of:));

/// The number a page shows for the step at a place among the model's steps:
/// the host's, or else the place counted from 1.
+ (NSUInteger) numberOfStepAtIndex:(NSUInteger)index inModel:(nullable LDrawModel *)model
	NS_SWIFT_NAME(numberOfStep(at:in:));

/// Whether the parts on LPub3D's page are outlined boldly, as printed
/// instructions draw them. Default NO, for the usual thin edge lines.
+ (BOOL) drawsBoldOutlines;
+ (void) setDrawsBoldOutlines:(BOOL)flag;

/// The base orientation of each part, from LPub3D's PLI control file, or nil.
/// Default nil. Used only when the icons do not follow the step's rotation.
+ (nullable LDrawPartListOrientations *) partOrientations;
+ (void) setPartOrientations:(nullable LDrawPartListOrientations *)orientations
	NS_SWIFT_NAME(setPartOrientations(_:));

/// The range a dragged width is clamped to. Below the minimum an icon is too
/// small to read; above the maximum the frame fills the view.
+ (double) minimumWidthInInches;
+ (double) maximumWidthInInches;

/// The least a pinned height may be dragged to. Lower than the width's minimum,
/// because LPub3D files pin heights well under an inch. The most is
/// `maximumWidthInInches`.
+ (double) minimumHeightInInches;

@end

NS_ASSUME_NONNULL_END

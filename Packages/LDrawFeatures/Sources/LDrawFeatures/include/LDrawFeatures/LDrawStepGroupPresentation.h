//==============================================================================
//
//  File:       LDrawStepGroupPresentation.h
//  Package:    LDrawFeatures
//
//  Created by Sergey Slobodenyuk on 2026-12-23.
//
//==============================================================================

#import <Foundation/Foundation.h>

#import <LDrawCore/LPubColor.h>
#import <LDrawCore/MatrixMath.h>

@class LDrawModel;
@class LDrawStep;
@class LDrawStepCalloutBox;
@class LDrawStepCalloutPicture;
@class LDrawStepCalloutText;
@class LDrawStepGroup;
@class LDrawStepGroupPlan;
@class LDrawStepPageNumbers;
@class LDrawStepPartListPresentation;

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @struct     LDrawStepGroupHostState
///
/// @abstract   Where the host draws the page of a group of steps.
///
//------------------------------------------------------------------------------
typedef struct LDrawStepGroupHostState {
	/// The view the page is drawn in, in points.
	Size2	viewSize;
	/// Points one page inch covers in the view.
	double	pointsPerPageInch;
	/// Where the middle of the page is drawn in the view, y down.
	Point2	pageCenterInView;
} LDrawStepGroupHostState;


//------------------------------------------------------------------------------
///
/// @class      LDrawStepGroupCell
///
/// @abstract   One step of a group's page: its parts list, the picture of the
///             model as the step leaves it, and its callouts.
///
//------------------------------------------------------------------------------
@interface LDrawStepGroupCell : NSObject

- (instancetype) init NS_UNAVAILABLE;

@property (nonatomic, readonly) LDrawStep	*step;

/// The step's place among all the steps of its model, from 0.
@property (nonatomic, readonly) NSUInteger	 stepIndex;

/// The room the step has to itself on the page, in the view.
@property (nonatomic, readonly) Box2		 rect;

/// The step laid out by itself, and put where the page has it: the frame of
/// its parts list, the list's chrome and text, its callouts' boxes, and its
/// number when the host shows step numbers. Its page, page color and page
/// number are the page's own.
@property (nonatomic, readonly) LDrawStepPartListPresentation *presentation;

/// The model as built up to this step, seen straight on from the step's
/// angle, at the size the file's `ASSEM MODEL_SCALE` gives it.
@property (nonatomic, readonly) LDrawStepCalloutPicture *assemblyPicture;

/// The parts of the step's list, or nil for a step that shows none. Their
/// counts are text the host draws.
@property (nonatomic, readonly, nullable) LDrawStepCalloutPicture *listPicture;

/// The arrows of each of the step's callout boxes, as LDrawStepCalloutArrow
/// values.
@property (nonatomic, readonly, copy) NSArray<NSData *> *calloutArrows;

/// Where a point of the step's model is drawn in the view.
- (Point2) viewPointForModelPoint:(Point3)point NS_SWIFT_NAME(viewPoint(forModelPoint:));

@end


//------------------------------------------------------------------------------
///
/// @class      LDrawStepGroupPresentation
///
/// @abstract   Everything a host draws for the page of a group of steps.
///
/// @discussion Each step is laid out as a page of one step is, and the steps
///             are then placed as LDrawStepGroupLayout says. The room they
///             fill is the page less the larger of its `PAGE MARGINS` and
///             half the group's `MULTI_STEP MARGINS`. A list and its assembly
///             are the group's parts list and assembly margins apart, and two
///             steps at least the larger of those two. The line between two
///             columns is the file's `MULTI_STEP SEPARATOR`.
///
///             A callout is placed against its own step's assembly, and the
///             step is given room for it.
///
///             Nothing here is live: the host draws the pictures, and lays
///             the page out again when the view or the file changes.
///
//------------------------------------------------------------------------------
@interface LDrawStepGroupPresentation : NSObject

- (instancetype) init NS_UNAVAILABLE;

/// Lays out the group's page. Nil when the file draws no page, such as with
/// the parts list or LPub3D's scale switched off. `pageNumbers` is the count
/// a host keeps for the file, or nil to count again.
+ (nullable instancetype) presentationForGroup:(LDrawStepGroup *)group
										  host:(LDrawStepGroupHostState)host
								   pageNumbers:(nullable LDrawStepPageNumbers *)pageNumbers
	NS_SWIFT_NAME(init(group:host:pageNumbers:));

@property (nonatomic, readonly) LDrawStepGroup *group;

/// The pages of a model's printed steps when its pages of one step are
/// filled with as many steps as fit, in `maximumColumns` columns at most.
/// Pages that hold several steps already are kept. Nil when the model has
/// no page to measure the steps on: it must show its steps. Nothing is
/// written: see `LDrawStepGroupEdit`.
+ (nullable LDrawStepGroupPlan *) planFillingPagesOfModel:(nullable LDrawModel *)model
													 host:(LDrawStepGroupHostState)host
										   maximumColumns:(NSUInteger)maximumColumns
	NS_SWIFT_NAME(planFillingPages(of:host:maximumColumns:));

/// Whether the steps are no bigger than the room the page has for them.
@property (nonatomic, readonly) BOOL fitsPage;

/// The page in the view, and the points one of its inches covers.
@property (nonatomic, readonly) Box2	pageRect;
@property (nonatomic, readonly) double	pointsPerPageInch;

/// The room the steps fill, in the view.
@property (nonatomic, readonly) Box2	contentRect;

/// The page's color from the file. NO for a file that gives none.
@property (nonatomic, readonly) BOOL				hasPageColor;
@property (nonatomic, readonly) LPubColorComponents	pageColor;

/// The page's number as the file prints it, where it is drawn, and its font
/// and color. Nil when the file or the host hides it.
@property (nonatomic, readonly, nullable) NSString				*pageNumber;
@property (nonatomic, readonly) Box2							 pageNumberRect;
@property (nonatomic, readonly, nullable) LDrawStepCalloutText	*pageNumberText;

/// Prints another number in place of the one counted, at the same side of the
/// page: for a host that counts its pages its own way. Does nothing on a page
/// that shows no number.
- (void) showPageNumber:(NSString *)number;

/// How wide the parts are outlined on the page, in points. 0 when bold
/// outlines are off.
@property (nonatomic, readonly) double	outlineWidth;

/// The steps, in order.
@property (nonatomic, readonly, copy) NSArray<LDrawStepGroupCell *> *cells;

/// The lines between the columns, as Box2 values in the view, and their
/// color.
@property (nonatomic, readonly, copy) NSData		*separatorRects;
@property (nonatomic, readonly) LPubColorComponents	 separatorColor;

/// Every picture the page shows: the assemblies, the lists and the pictures
/// in the callouts' boxes.
@property (nonatomic, readonly, copy) NSArray<LDrawStepCalloutPicture *> *pictures;

/// Every callout box of the page.
@property (nonatomic, readonly, copy) NSArray<LDrawStepCalloutBox *> *calloutBoxes;

/// The step whose room a point of the view is in, or nil.
- (nullable LDrawStepGroupCell *) cellAtPoint:(Point2)point NS_SWIFT_NAME(cell(at:));

/// The cell of a step, or nil for a step the page does not print.
- (nullable LDrawStepGroupCell *) cellOfStep:(nullable LDrawStep *)step NS_SWIFT_NAME(cell(of:));

@end

NS_ASSUME_NONNULL_END

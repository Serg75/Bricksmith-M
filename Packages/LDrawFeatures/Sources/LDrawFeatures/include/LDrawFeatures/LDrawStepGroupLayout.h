//==============================================================================
//
//  File:       LDrawStepGroupLayout.h
//  Package:    LDrawFeatures
//
//  Created by Sergey Slobodenyuk on 2026-12-23.
//
//==============================================================================

#import <Foundation/Foundation.h>

#import <LDrawCore/MatrixMath.h>

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @struct     LDrawStepGroupMeasures
///
/// @abstract   The room a page gives the steps of a group, in the view's
///             points.
///
//------------------------------------------------------------------------------
typedef struct LDrawStepGroupMeasures {
	/// What the steps fill: the page less its margins.
	Box2	box;
	/// Between a parts list and the assembly beside it.
	double	listGap;
	/// The least room between two steps of a column.
	double	rowGap;
	/// The room on each side of the line between two columns, and how thick
	/// the line is.
	double	separatorMargin;
	double	separatorThickness;
} LDrawStepGroupMeasures;


//------------------------------------------------------------------------------
///
/// @class      LDrawStepGroupSlot
///
/// @abstract   The room one step of a group takes, and where the layout puts
///             it.
///
//------------------------------------------------------------------------------
@interface LDrawStepGroupSlot : NSObject

- (instancetype) init NS_UNAVAILABLE;

/// `listSize` is the frame of the step's parts list, zero for a step that
/// shows none. `blockSize` is the box around its assembly and what is drawn
/// against it.
+ (instancetype) slotWithListSize:(Size2)listSize blockSize:(Size2)blockSize NS_SWIFT_NAME(init(listSize:blockSize:));

@property (nonatomic, readonly) Size2	listSize;
@property (nonatomic, readonly) Size2	blockSize;

/// The top left corners, once the slot is placed.
@property (nonatomic, readonly) Point2	listOrigin;
@property (nonatomic, readonly) Point2	blockOrigin;

/// The room the step has to itself, once the slot is placed.
@property (nonatomic, readonly) Box2	rect;

@end


//------------------------------------------------------------------------------
///
/// @class      LDrawStepGroupLayout
///
/// @abstract   Where the steps of a group go on their page.
///
/// @discussion As LPub3D prints them. The steps of a column run down the page,
///             each with its parts list at the left and its assembly beside
///             it. The lists of a column are left aligned and share a width.
///             A step is as tall as the taller of its list and its assembly:
///             the list is at the top, the assembly in the middle.
///
///             The steps fill the box. Down the page the spare room is shared
///             out: above, between and below one or two steps, and only
///             between three or more. Across the page it is shared equally
///             by the columns, and each assembly is centered in what its
///             column has beside the lists. Steps that need more than the box
///             keep their least gaps and are centered over it.
///
//------------------------------------------------------------------------------
@interface LDrawStepGroupLayout : NSObject

/// Places every slot. Returns the lines between the columns as Box2 values:
/// one less than there are columns.
+ (NSData *) placeColumns:(NSArray<NSArray<LDrawStepGroupSlot *> *> *)columns
				 measures:(LDrawStepGroupMeasures)measures
	NS_SWIFT_NAME(place(columns:measures:));

@end

NS_ASSUME_NONNULL_END

//==============================================================================
//
//  File:       LPubStepGroup.h
//  Package:    LDrawCore
//
//  Created by Sergey Slobodenyuk on 2026-12-23.
//
//==============================================================================

#import <LDrawCore/LPubCommand.h>

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @enum       LPubStepGroupLine
///
/// @abstract   Which line of a group of steps this is.
///
//------------------------------------------------------------------------------
typedef NS_ENUM(NSInteger, LPubStepGroupLine) {
	/// 0 !LPUB MULTI_STEP BEGIN
	LPubStepGroupLineBegin		= 0,
	/// 0 !LPUB MULTI_STEP DIVIDER
	LPubStepGroupLineDivider	= 1,
	/// 0 !LPUB MULTI_STEP END
	LPubStepGroupLineEnd		= 2
};


//------------------------------------------------------------------------------
///
/// @class      LPubStepGroup
///
/// @abstract   The lines that mark out the steps LPub3D prints on one page:
///             0 !LPUB MULTI_STEP BEGIN … 0 !LPUB MULTI_STEP END,
///             and 0 !LPUB MULTI_STEP DIVIDER
///
/// @discussion BEGIN stands in the first step of the group, before its parts.
///             END stands after the last step's STEP line. DIVIDER stands
///             after a step's STEP line too, and the step after it starts a
///             new column of the page.
///
///             The property is read from the line. Set lPubCommandString to
///             change it.
///
//------------------------------------------------------------------------------
@interface LPubStepGroup : LPubCommand

@property (nonatomic, readonly) LPubStepGroupLine line;

/// A new line of that kind.
+ (instancetype) stepGroupWithLine:(LPubStepGroupLine)line NS_SWIFT_NAME(init(line:));

@end

NS_ASSUME_NONNULL_END

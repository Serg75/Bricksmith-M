//==============================================================================
//
//  File:       LDrawStepTurn.h
//  Package:    LDrawFeatures
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <Foundation/Foundation.h>

#import <LDrawCore/MatrixMath.h>

@class LDrawModel;

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawStepTurn
///
/// @abstract   Finds the steps whose reader has to turn the model in their
///             hands before going on, and where the sign that says so goes.
///
/// @discussion A step is compared with the step of its model printed before
///             it. The whole view counts: the ROTSTEP, and the ASSEM
///             CAMERA_ANGLES line in force. A turn of less than about 60
///             degrees is easily seen, so it does not count. One that brings
///             the model's underside into view, or takes it out, counts from
///             about 30.
///
///             LPub3D itself only marks a step that holds an INSERT
///             ROTATE_ICON line. Such a step counts at any turn.
///
//------------------------------------------------------------------------------
@interface LDrawStepTurn : NSObject

- (instancetype) init NS_UNAVAILABLE;

/// Whether the step at a place among the model's steps is seen turned from the
/// step printed before it. The model's first printed step is not.
+ (BOOL) isStepTurnedAtIndex:(NSUInteger)stepIndex inModel:(nullable LDrawModel *)model
	NS_SWIFT_NAME(isStepTurned(at:in:));

/// A square for the sign in the free space beside a step's assembly.
///
/// `assemblyRect` is the box around the assembly, and `outline` the points it
/// reaches furthest out to, as Point2 values, or nil. The sign goes near the
/// assembly's lower right corner where it can, or else near another corner. It
/// stays inside the room and `gap` away from the assembly and from each of the
/// obstacles, which are Point2 values too. Where there is no such place the
/// sign is made smaller, down to `leastSide`, and the gap with it. If that is
/// not enough, it covers as little as it can, and rather the assembly than an
/// obstacle.
+ (Box2) signRectWithSide:(double)side
				leastSide:(double)leastSide
		   besideAssembly:(Box2)assemblyRect
				  outline:(nullable NSData *)outline
				obstacles:(NSArray<NSData *> *)obstacles
				   inRoom:(Box2)room
					  gap:(double)gap
	NS_SWIFT_NAME(signRect(side:leastSide:besideAssembly:outline:obstacles:inRoom:gap:));

@end

NS_ASSUME_NONNULL_END

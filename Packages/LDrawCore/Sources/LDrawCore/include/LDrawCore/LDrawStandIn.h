//==============================================================================
//
//  File:       LDrawStandIn.h
//  Package:    LDrawCore
//
//  Purpose:    A plain shape drawn in the place of a part that cannot be found.
//
//  Created by Sergey Slobodenyuk on 2027-01-02.
//
//==============================================================================

#import <Foundation/Foundation.h>

#import <LDrawCore/LDrawCoreRenderer.h>
#import <LDrawCore/MatrixMath.h>

@class LDrawModel;

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawStandIn
///
/// @abstract   A convex shape, drawn see-through with a dashed outline, in the
///				color of the part it stands for.
///
/// @discussion One stand-in may be shared by many parts.
///
//------------------------------------------------------------------------------
@interface LDrawStandIn : NSObject

/// Makes the shape from its corners. Each face lists the indexes of its
/// corners in order round the face.
- (instancetype) initWithCorners:(const Point3 *)corners
						   faces:(NSArray<NSArray<NSNumber *> *> *)faces NS_DESIGNATED_INITIALIZER;

- (instancetype) init NS_UNAVAILABLE;

/// The faces and their edges. Gives the part its bounds and takes its hits.
@property (nonatomic, readonly) LDrawModel *solid;

/// The dashes along the edges.
@property (nonatomic, readonly) LDrawModel *outline;

/// Lines round each corner as far out as the dashes reach. For measuring how
/// much room the stand-in takes; it is not drawn.
@property (nonatomic, readonly) LDrawModel *extent;

/// Draws the solid see-through and the outline in full.
- (void) drawSelf:(id<LDrawCoreRenderer>)renderer;

@end

NS_ASSUME_NONNULL_END

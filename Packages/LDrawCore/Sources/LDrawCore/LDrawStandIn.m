//==============================================================================
//
//  File:       LDrawStandIn.m
//  Package:    LDrawCore
//
//  Created by Sergey Slobodenyuk on 2027-01-02.
//
//==============================================================================

#import <LDrawCore/LDrawStandIn.h>

#import <LDrawCore/LDrawColor.h>
#import <LDrawCore/LDrawColorLibrary.h>
#import <LDrawCore/LDrawLine.h>
#import <LDrawCore/LDrawModel.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawCore/LDrawTriangle.h>

static const float	SolidAlpha		= 0.30f;
static const double	DashWidth		= 0.012;	// of the distance across the shape
static const double	LeastWidth		= 0.6;		// LDU
static const double	MostWidth		= 2.5;		// LDU
static const double	DashLength		= 5.0;		// widths, about; the gaps are as long
static const int	MostPieces		= 41;		// dashes and gaps along one edge


@implementation LDrawStandIn


// MARK: - INITIALIZATION -

//========== initWithCorners:faces: ============================================
///
/// @abstract	Makes the solid, the outline and the extent.
///
//==============================================================================
- (instancetype) initWithCorners:(const Point3 *)corners
						   faces:(NSArray<NSArray<NSNumber *> *> *)faces
{
	self = [super init];
	if (self != nil) {
		NSMutableSet<NSString *>	*edges			= [NSMutableSet set];
		NSMutableArray				*solidParts		= [NSMutableArray array];
		NSMutableArray				*outlineParts	= [NSMutableArray array];
		NSMutableArray				*extentParts	= [NSMutableArray array];
		NSMutableIndexSet			*used			= [NSMutableIndexSet indexSet];
		Box3						bounds			= InvalidBox;
		double						width			= 0.0;

		for (NSArray<NSNumber *> *face in faces) {
			for (NSNumber *corner in face) {
				bounds = V3UnionBoxAndPoint(bounds, corners[corner.unsignedIntegerValue]);
				[used addIndex:corner.unsignedIntegerValue];
			}
		}
		width = MIN(MostWidth, MAX(LeastWidth, V3Length(V3Sub(bounds.max, bounds.min)) * DashWidth));

		for (NSArray<NSNumber *> *face in faces) {
			for (NSUInteger index = 0; index < face.count; index++) {
				NSUInteger	from	= face[index].unsignedIntegerValue;
				NSUInteger	to		= face[(index + 1) % face.count].unsignedIntegerValue;
				NSString	*edge	= [NSString stringWithFormat:@"%lu %lu", (unsigned long)MIN(from, to),
									   (unsigned long)MAX(from, to)];

				if (index >= 1 && index + 1 < face.count) {
					[solidParts addObject:[[self class] triangleFrom:corners[face[0].unsignedIntegerValue]
																 via:corners[from] to:corners[to]
															   color:LDrawCurrentColor]];
				}
				// Two faces share each edge.
				if ([edges containsObject:edge] == NO) {
					[edges addObject:edge];
					[solidParts addObject:[[self class] lineFrom:corners[from] to:corners[to]]];
					[outlineParts addObjectsFromArray:[[self class] dashesFrom:corners[from] to:corners[to]
																		 width:width]];
				}
			}
		}
		[used enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
			[extentParts addObjectsFromArray:[[self class] linesRound:corners[index] reach:width / 2.0]];
		}];
		_solid		= [[self class] modelOfDirectives:solidParts];
		_outline	= [[self class] modelOfDirectives:outlineParts];
		_extent		= [[self class] modelOfDirectives:extentParts];
	}
	return self;
}


//---------- modelOfDirectives: --------------------------------------[static]--
///
/// @abstract	A model that draws as a part of the library does.
///
//------------------------------------------------------------------------------
+ (LDrawModel *) modelOfDirectives:(NSArray<LDrawDirective *> *)directives
{
	LDrawModel	*model	= [[LDrawModel alloc] init];
	LDrawStep	*step	= [model addStep];

	for (LDrawDirective *directive in directives) {
		[step addDirective:directive];
	}
	[model optimizeStructure];
	return model;
}


//---------- triangleFrom:via:to:color: ------------------------------[static]--
//------------------------------------------------------------------------------
+ (LDrawTriangle *) triangleFrom:(Point3)from via:(Point3)via to:(Point3)to color:(LDrawColorT)color
{
	LDrawTriangle *triangle = [[LDrawTriangle alloc] init];

	[triangle setLDrawColor:[[LDrawColorLibrary sharedColorLibrary] colorForCode:color]];
	[triangle setVertex1:from];
	[triangle setVertex2:via];
	[triangle setVertex3:to];
	return triangle;
}


//---------- lineFrom:to: --------------------------------------------[static]--
//------------------------------------------------------------------------------
+ (LDrawLine *) lineFrom:(Point3)from to:(Point3)to
{
	LDrawLine *line = [[LDrawLine alloc] init];

	[line setLDrawColor:[[LDrawColorLibrary sharedColorLibrary] colorForCode:LDrawEdgeColor]];
	[line setVertex1:from];
	[line setVertex2:to];
	return line;
}


//---------- linesRound:reach: ---------------------------------------[static]--
///
/// @abstract	The four lines between opposite corners of a cube about a point.
///
//------------------------------------------------------------------------------
+ (NSArray<LDrawLine *> *) linesRound:(Point3)point reach:(double)reach
{
	NSMutableArray<LDrawLine *> *lines = [NSMutableArray array];

	for (int line = 0; line < 4; line++) {
		Vector3 out = V3Make(reach, (line & 1) ? -reach : reach, (line & 2) ? -reach : reach);

		[lines addObject:[self lineFrom:V3Add(point, out) to:V3Sub(point, out)]];
	}
	return lines;
}


//---------- dashesFrom:to:width: ------------------------------------[static]--
///
/// @abstract	The dashes along an edge: bars with three sides. One starts at
///				each end, so the corners of the shape are always drawn. Each has
///				a line in it, for when the bar is too far away to see.
///
//------------------------------------------------------------------------------
+ (NSArray<LDrawDirective *> *) dashesFrom:(Point3)from to:(Point3)to width:(double)width
{
	NSMutableArray<LDrawDirective *>	*dashes	= [NSMutableArray array];
	Vector3		along	= V3Sub(to, from);
	Vector3		aside	= V3Normalize(V3Cross(along, (fabs(along.y) < 0.9 * V3Length(along)) ? V3Make(0, 1, 0)
																							: V3Make(1, 0, 0)));
	Vector3		up		= V3Normalize(V3Cross(aside, along));
	int			pieces	= MIN(MostPieces, (int)(V3Length(along) / (DashLength * width))) | 1;
	Vector3		rims[3];

	for (int side = 0; side < 3; side++) {
		double angle = side * 2.0 * M_PI / 3.0;

		rims[side] = V3Add(V3MulScalar(aside, cos(angle) * width / 2.0), V3MulScalar(up, sin(angle) * width / 2.0));
	}
	for (int piece = 0; piece < pieces; piece += 2) {
		Point3	start	= V3Add(from, V3MulScalar(along, (double)piece / pieces));
		Point3	end		= V3Add(from, V3MulScalar(along, (double)(piece + 1) / pieces));

		[dashes addObject:[self lineFrom:start to:end]];
		for (int side = 0; side < 3; side++) {
			Vector3 one		= rims[side];
			Vector3 next	= rims[(side + 1) % 3];

			[dashes addObject:[self triangleFrom:V3Add(start, one) via:V3Add(start, next) to:V3Add(end, next)
										   color:LDrawEdgeColor]];
			[dashes addObject:[self triangleFrom:V3Add(start, one) via:V3Add(end, next) to:V3Add(end, one)
										   color:LDrawEdgeColor]];
		}
	}
	return dashes;
}


// MARK: - DRAWING -

//========== drawSelf: =========================================================
//==============================================================================
- (void) drawSelf:(id<LDrawCoreRenderer>)renderer
{
	[renderer pushSeeThrough:SolidAlpha];
	[self.solid drawSelf:renderer];
	[renderer popAlphaModulation];

	[self.outline drawSelf:renderer];
}

@end

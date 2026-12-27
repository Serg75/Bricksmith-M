//==============================================================================
//
//  File:       LDrawStepTurn.m
//  Package:    LDrawFeatures
//
//  Purpose:    Which steps are seen turned from the step before, and where
//              their sign goes.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <LDrawFeatures/LDrawStepTurn.h>

#import <LDrawCore/LDrawMetaCommand.h>
#import <LDrawCore/LDrawModel.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawCore/MatrixMath.h>

#import <LDrawFeatures/LDrawStepGroup.h>
#import <LDrawFeatures/LDrawStepPartListLayout.h>
#import <LDrawFeatures/LDrawStepPartListPolicy.h>


/// The least turn that counts, in degrees, and the least when the other side
/// of the model comes into view. A little under 60 and 30, so that those
/// turns count however they are rounded.
static const double LEAST_TURN		= 59.5;
static const double LEAST_TURN_OVER	= 29.5;

/// The underside is in view when the model's top points away from the reader
/// by more than this, of 1. A model seen level from the side shows neither.
static const double AWAY_FROM_READER = 0.1;

/// What is in the way is measured by how far it reaches in this many
/// directions. The first four are along the page's edges.
#define REACH_DIRECTIONS 36

/// How far apart the places tried are, in sides of the sign: first over all of
/// the room, then around the best of them.
static const double COARSE_STEP	= 0.25;
static const double FINE_STEP	= 0.05;

/// How much smaller the sign gets each time it finds no free place.
static const double SMALLER = 0.9;

/// What a place costs, in sides of the sign. Near the assembly counts most,
/// then near a corner of it.
static const double CORNER_WEIGHT			= 0.25;
static const double ASSEMBLY_COVERED_COST	= 100.0;
static const double OBSTACLE_COVERED_COST	= 1000.0;
static const double COVERED_WEIGHT			= 20.0;

/// What each corner costs: lower right, lower left, upper right, upper left.
static const double CORNER_COSTS[4] = { 0.0, 0.5, 0.75, 1.0 };


/// How far something reaches in each direction.
typedef struct Reach {
	double	distances[REACH_DIRECTIONS];
} Reach;


//========== DirectionAtIndex() ================================================
static Point2 DirectionAtIndex(NSUInteger index)
{
	static Point2			directions[REACH_DIRECTIONS];
	static dispatch_once_t	once;

	dispatch_once(&once, ^{
		for (NSUInteger number = 0; number < REACH_DIRECTIONS; number++) {
			double angle = 2.0 * M_PI * (double)(number / 4) / REACH_DIRECTIONS + M_PI_2 * (double)(number % 4);

			directions[number] = V2Make(cos(angle), sin(angle));
		}
	});

	return directions[index];
}


//========== ReachOfPoints() ===================================================
static Reach ReachOfPoints(const Point2 *points, NSUInteger count)
{
	Reach reach;

	for (NSUInteger index = 0; index < REACH_DIRECTIONS; index++) {
		Point2	direction	= DirectionAtIndex(index);
		double	furthest	= -INFINITY;

		for (NSUInteger point = 0; point < count; point++) {
			furthest = MAX(furthest, points[point].x * direction.x + points[point].y * direction.y);
		}
		reach.distances[index] = furthest;
	}

	return reach;
}


//========== ClearanceOfSquare() ===============================================
///
/// @abstract	How far a square is from what reaches that far, or how deep it is
/// 			in it, as a number below 0.
///
//==============================================================================
static double ClearanceOfSquare(Point2 middle, double side, const Reach *reach)
{
	double clearance = -INFINITY;

	for (NSUInteger index = 0; index < REACH_DIRECTIONS; index++) {
		Point2	direction	= DirectionAtIndex(index);
		double	nearest		= middle.x * direction.x + middle.y * direction.y
							- (fabs(direction.x) + fabs(direction.y)) * side / 2.0;

		clearance = MAX(clearance, nearest - reach->distances[index]);
	}

	return clearance;
}


//========== CostOfPlace() =====================================================
///
/// @abstract	How bad a place is for the sign. The assembly's reach comes first
/// 			in `reaches`, then those of the obstacles. Stops at a cost of
/// 			`limit`, since such a place is not taken.
///
//==============================================================================
static double CostOfPlace(Point2 middle, double side, double gap, Box2 assembly, const Reach *reaches, NSUInteger count,
						  double limit)
{
	double	half		= side / 2.0;
	double	left		= V2BoxMinX(assembly) + half;
	double	right		= V2BoxMaxX(assembly) - half;
	double	top			= V2BoxMinY(assembly) + half;
	double	bottom		= V2BoxMaxY(assembly) - half;
	Point2	corners[4]	= { V2Make(right, bottom), V2Make(left, bottom), V2Make(right, top), V2Make(left, top) };
	double	cost		= INFINITY;

	for (NSUInteger index = 0; index < 4; index++) {
		double distance = hypot(middle.x - corners[index].x, middle.y - corners[index].y) / side;

		cost = MIN(cost, distance * CORNER_WEIGHT + CORNER_COSTS[index]);
	}

	for (NSUInteger index = 0; index < count && cost < limit; index++) {
		double	room		= (ClearanceOfSquare(middle, side, &reaches[index]) - gap) / side;
		BOOL	isAssembly	= (index == 0);

		if (room < -0.001) {
			cost += (isAssembly ? ASSEMBLY_COVERED_COST : OBSTACLE_COVERED_COST) - room * COVERED_WEIGHT;
		}
		else if (isAssembly) {
			cost += room;
		}
	}

	return cost;
}


@implementation LDrawStepTurn

// MARK: - TURNS -

//---------- isStepTurnedAtIndex:inModel: ----------------------------[static]--
+ (BOOL) isStepTurnedAtIndex:(NSUInteger)stepIndex inModel:(nullable LDrawModel *)model
{
	NSUInteger before = [LDrawStepGroup printedStepIndexBeforeIndex:stepIndex inModel:model];

	if (before == NSNotFound || stepIndex >= [model steps].count) {
		return NO;
	}

	if ([self isMarkedStep:[model steps][stepIndex]]) {
		return YES;
	}

	Matrix4	seenBefore	= [self viewOfStepAtIndex:before inModel:model];
	Matrix4	seen		= [self viewOfStepAtIndex:stepIndex inModel:model];
	double	trace		= 0.0;

	for (NSUInteger row = 0; row < 3; row++) {
		for (NSUInteger column = 0; column < 3; column++) {
			trace += seenBefore.element[row][column] * seen.element[row][column];
		}
	}

	double	turn	= degrees(acos(MAX(-1.0, MIN(1.0, (trace - 1.0) / 2.0))));
	BOOL	isOver	= ([self showsUndersideInView:seenBefore] != [self showsUndersideInView:seen]);

	return turn >= (isOver ? LEAST_TURN_OVER : LEAST_TURN);
}


//---------- showsUndersideInView: -----------------------------------[static]--
+ (BOOL) showsUndersideInView:(Matrix4)view
{
	// The model's top is at the low end of its y axis, and the reader at the
	// low end of the view's z axis.
	return view.element[1][2] < -AWAY_FROM_READER;
}


//---------- viewOfStepAtIndex:inModel: ------------------------------[static]--
///
/// @abstract	How the page shows a step's assembly.
///
//------------------------------------------------------------------------------
+ (Matrix4) viewOfStepAtIndex:(NSUInteger)stepIndex inModel:(nullable LDrawModel *)model
{
	Tuple3 angle = [LDrawStepPartListPolicy assemblyViewingAngleForStepAtIndex:stepIndex inModel:model];

	return [LDrawStepPartListLayout viewTransformForAngle:angle];
}


//---------- isMarkedStep: -------------------------------------------[static]--
///
/// @abstract	Whether the step holds LPub3D's own line for the sign:
/// 			0 !LPUB INSERT ROTATE_ICON
///
//------------------------------------------------------------------------------
+ (BOOL) isMarkedStep:(LDrawStep *)step
{
	NSCharacterSet *spaces = [NSCharacterSet whitespaceCharacterSet];

	for (LDrawDirective *directive in [step subdirectives]) {
		if ([directive isKindOfClass:[LDrawMetaCommand class]] == NO) {
			continue;
		}

		NSMutableArray<NSString *> *words = [NSMutableArray array];

		for (NSString *word in [[directive write] componentsSeparatedByCharactersInSet:spaces]) {
			if (word.length > 0) {
				[words addObject:word];
			}
		}

		if (words.count >= 4 && [words[1] hasSuffix:@"LPUB"]
			&& [words[2] isEqualToString:@"INSERT"] && [words[3] isEqualToString:@"ROTATE_ICON"]) {
			return YES;
		}
	}

	return NO;
}


// MARK: - THE SIGN'S PLACE -

//---------- signRectWithSide:leastSide:besideAssembly:outline:... ---[static]--
+ (Box2) signRectWithSide:(double)side
				leastSide:(double)leastSide
		   besideAssembly:(Box2)assemblyRect
				  outline:(nullable NSData *)outline
				obstacles:(NSArray<NSData *> *)obstacles
				   inRoom:(Box2)room
					  gap:(double)gap
{
	if (side <= 0.0) {
		return ZeroBox2;
	}

	NSMutableData	*reaches	= [NSMutableData data];
	Point2			 corners[4]	= {
		V2Make(V2BoxMinX(assemblyRect), V2BoxMinY(assemblyRect)),
		V2Make(V2BoxMaxX(assemblyRect), V2BoxMinY(assemblyRect)),
		V2Make(V2BoxMaxX(assemblyRect), V2BoxMaxY(assemblyRect)),
		V2Make(V2BoxMinX(assemblyRect), V2BoxMaxY(assemblyRect)),
	};
	Reach			 reach		= (outline.length > 0)
								? ReachOfPoints(outline.bytes, outline.length / sizeof(Point2))
								: ReachOfPoints(corners, 4);

	[reaches appendBytes:&reach length:sizeof(Reach)];

	for (NSData *obstacle in obstacles) {
		if (obstacle.length > 0) {
			reach = ReachOfPoints(obstacle.bytes, obstacle.length / sizeof(Point2));
			[reaches appendBytes:&reach length:sizeof(Reach)];
		}
	}

	double	tried	= side;
	double	cost	= 0.0;
	Point2	middle	= [self bestPlaceForSide:tried gap:gap assembly:assemblyRect reaches:reaches
									  inRoom:room cost:&cost];

	while (cost >= ASSEMBLY_COVERED_COST && tried > leastSide) {
		tried	= MAX(tried * SMALLER, leastSide);
		middle	= [self bestPlaceForSide:tried gap:gap * tried / side assembly:assemblyRect reaches:reaches
								  inRoom:room cost:&cost];
	}

	return V2MakeBox(middle.x - tried / 2.0, middle.y - tried / 2.0, tried, tried);
}


//---------- bestPlaceForSide:gap:assembly:reaches:inRoom:cost: ------[static]--
///
/// @abstract	Where the middle of a sign of this size goes in the room, and
/// 			what the place costs.
///
//------------------------------------------------------------------------------
+ (Point2) bestPlaceForSide:(double)side gap:(double)gap assembly:(Box2)assemblyRect reaches:(NSData *)reaches
					 inRoom:(Box2)room cost:(double *)cost
{
	// Where the sign's middle can be. A room too small for it has one place.
	double	half	= side / 2.0;
	double	near	= side * COARSE_STEP;
	Point2	least	= V2Make(MIN(V2BoxMinX(room) + half, V2BoxMidX(room)),
							 MIN(V2BoxMinY(room) + half, V2BoxMidY(room)));
	Point2	most	= V2Make(MAX(V2BoxMaxX(room) - half, least.x), MAX(V2BoxMaxY(room) - half, least.y));
	Point2	best	= [self bestPlaceFrom:least to:most step:side * COARSE_STEP side:side gap:gap
								 assembly:assemblyRect reaches:reaches cost:cost];

	least	= V2Make(MAX(least.x, best.x - near), MAX(least.y, best.y - near));
	most	= V2Make(MIN(most.x, best.x + near), MIN(most.y, best.y + near));

	return [self bestPlaceFrom:least to:most step:side * FINE_STEP side:side gap:gap
					  assembly:assemblyRect reaches:reaches cost:cost];
}


//---------- bestPlaceFrom:to:step:side:gap:assembly:reaches:cost: ---[static]--
///
/// @abstract	The place that costs least, of a grid of them, and what it costs.
///
//------------------------------------------------------------------------------
+ (Point2) bestPlaceFrom:(Point2)least to:(Point2)most step:(double)step side:(double)side gap:(double)gap
				assembly:(Box2)assemblyRect reaches:(NSData *)reaches cost:(double *)lowestCost
{
	NSUInteger	count	= reaches.length / sizeof(Reach);
	NSUInteger	columns	= (NSUInteger)ceil((most.x - least.x) / step);
	NSUInteger	rows	= (NSUInteger)ceil((most.y - least.y) / step);
	Point2		best	= least;
	double		lowest	= INFINITY;

	for (NSUInteger row = 0; row <= rows; row++) {
		for (NSUInteger column = 0; column <= columns; column++) {
			Point2	middle	= V2Make(MIN(least.x + (double)column * step, most.x),
									 MIN(least.y + (double)row * step, most.y));
			double	cost	= CostOfPlace(middle, side, gap, assemblyRect, reaches.bytes, count, lowest);

			if (cost < lowest) {
				lowest	= cost;
				best	= middle;
			}
		}
	}

	*lowestCost = lowest;
	return best;
}

@end

//==============================================================================
//
//  File:       LDrawPartRow.m
//  Package:    LDrawCore
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import "LDrawPartRow.h"

#import <LDrawCore/LDrawModel.h>
#import <LDrawCore/LDrawPart.h>
#import <LDrawCore/MatrixMath.h>

NS_ASSUME_NONNULL_BEGIN

// A piece follows the one before it when it starts this near that one's line, and no further past its end.
static const double	MostAside		= 0.5;
static const double	MostGap			= 1.0;

// Two pieces share an end when neither their ways nor their sides turn further than this, as a cosine: 45 degrees.
static const double	LeastAlike		= 0.7071;

// How far a piece's own ends may be from 0 and 1 along y.
static const double	EndNear			= 1.0e-3;

// Pieces next to each other draw as one longer piece when that moves no point further than this, in LDU, and turns
// no side further than this, as a cosine: 10 degrees.
static const double	MostMoved		= 0.02;
static const double	LeastAsOne		= 0.9848;
static const int	MostAsOne		= 32;


/// What a piece is drawn from.
typedef struct
{
	Matrix4			place;
	LDrawMeshHandle	mesh;			// NULL for one that cannot be in a row
	double			reachX;			// how far the piece goes from its line, along its own x and z
	double			reachZ;
} PieceState;


/// A piece as the row runs, which may be against its own y axis.
typedef struct
{
	Point3	start;
	Vector3	way;					// from its start to its end
	Vector3	x;
	Vector3	z;
	BOOL	turned;					// its y axis runs against the row
	double	signX;					// -1 when the axis points away from that of the piece before it
	double	signZ;
} PieceLine;


/// Where one piece ends and the next starts.
typedef struct
{
	Point3	place;
	Vector3	x;
	Vector3	z;
	double	along;					// from the start of the row
} RowRing;


/// Parts next to each other that draw as one mesh, or one by one when there is none.
@interface LDrawPartRowRun : NSObject
{
@public
	NSRange				range;
	LDrawMeshHandle		mesh;
	LDrawMeshCleanup_f	cleanup;
	float				place[16];		// where the mesh's origin is
	float				least[3];
	float				greatest[3];
}
@end


@implementation LDrawPartRowRun

- (void)dealloc
{
	if (mesh != NULL && cleanup != NULL)
	{
		cleanup(mesh);
	}
}

@end


static double Alike(Vector3 one, Vector3 other)
{
	return V3Dot(V3Normalize(one), V3Normalize(other));
}


/// Half way between two axes, in both direction and length.
static Vector3 Between(Vector3 one, Vector3 other)
{
	double length = (V3Length(one) + V3Length(other)) / 2.0;

	return V3MulScalar(V3Normalize(V3Add(V3Normalize(one), V3Normalize(other))), length);
}


static void CopyFloats(float *to, Vector3 from)
{
	to[0] = (float)from.x;
	to[1] = (float)from.y;
	to[2] = (float)from.z;
}


/// How far a piece goes from the middle of its ring along each axis.
static Vector3 ReachOfRing(const RowRing *ring, const PieceState *state)
{
	return V3Make(fabs(ring->x.x) * state->reachX + fabs(ring->z.x) * state->reachZ,
				  fabs(ring->x.y) * state->reachX + fabs(ring->z.y) * state->reachZ,
				  fabs(ring->x.z) * state->reachX + fabs(ring->z.z) * state->reachZ);
}


static Vector3 RowOfMatrix(const Matrix4 *matrix, int row)
{
	return V3Make(matrix->element[row][0], matrix->element[row][1], matrix->element[row][2]);
}


/// Reads a piece's place. The one before it, if any, tells which way the row runs and which sides match.
static PieceLine LineOfPiece(const Matrix4 *place, const PieceLine *_Nullable before)
{
	PieceLine line = {
		.start	= RowOfMatrix(place, 3),
		.way	= RowOfMatrix(place, 1),
		.x		= RowOfMatrix(place, 0),
		.z		= RowOfMatrix(place, 2),
		.signX	= 1.0,
		.signZ	= 1.0
	};

	if (before != NULL)
	{
		if (V3Dot(line.way, before->way) < 0.0)
		{
			line.turned	= YES;
			line.start	= V3Add(line.start, line.way);
			line.way	= V3Negate(line.way);
		}
		line.signX	= (V3Dot(line.x, before->x) < 0.0) ? -1.0 : 1.0;
		line.signZ	= (V3Dot(line.z, before->z) < 0.0) ? -1.0 : 1.0;
		line.x		= V3MulScalar(line.x, line.signX);
		line.z		= V3MulScalar(line.z, line.signZ);
	}
	return line;
}


/// Whether a piece goes on from the one before it.
static BOOL Follows(const PieceLine *piece, const PieceLine *before)
{
	Vector3	step	= V3Sub(piece->start, before->start);
	double	length	= V3Length(before->way);
	double	along	= V3Dot(step, V3Normalize(before->way));
	double	aside	= sqrt(MAX(0.0, V3Dot(step, step) - along * along));

	return along > 0.0 && along <= length + MostGap && aside <= MostAside
		&& Alike(piece->way, before->way) >= LeastAlike
		&& Alike(piece->x, before->x) >= LeastAlike
		&& Alike(piece->z, before->z) >= LeastAlike;
}


/// How far a point is from the one that lies this part of the way between two others.
static double OffLine(Vector3 point, Vector3 from, Vector3 to, double part)
{
	return V3Length(V3Sub(point, V3Add(from, V3MulScalar(V3Sub(to, from), part))));
}


/// Whether the rings between two others are where one straight piece between those two would have them.
static BOOL CanDrawAsOne(const RowRing *rings, NSUInteger first, NSUInteger last, const PieceState *state)
{
	const RowRing	*from	= &rings[first];
	const RowRing	*to		= &rings[last];
	double			length	= to->along - from->along;

	if (Alike(from->x, to->x) < LeastAsOne || Alike(from->z, to->z) < LeastAsOne)
	{
		return NO;
	}
	for (NSUInteger index = first + 1; index < last; index++)
	{
		const RowRing	*ring	= &rings[index];
		double			part	= (length > 0.0) ? (ring->along - from->along) / length : 0.0;
		double			place	= OffLine(ring->place, from->place, to->place, part);
		double			x		= OffLine(ring->x, from->x, to->x, part);
		double			z		= OffLine(ring->z, from->z, to->z, part);

		if (place + x * state->reachX + z * state->reachZ > MostMoved)
		{
			return NO;
		}
	}
	return YES;
}


@implementation LDrawPartRow
{
	NSData						*_drawnFrom;	// a PieceState for each part
	NSArray<LDrawPartRowRun *>	*_runs;
}

//========== statesOfParts:withRenderer: =======================================
//
// Purpose:		What the parts draw from now, to tell when to make the meshes
//				anew.
//
//==============================================================================
- (NSData *)statesOfParts:(NSArray<LDrawDirective *> *)parts withRenderer:(id<LDrawCoreRenderer>)renderer
{
	NSMutableData	*data		= [NSMutableData dataWithLength:parts.count * sizeof(PieceState)];
	PieceState		*state		= data.mutableBytes;
	LDrawModel		*lastModel	= nil;
	PieceState		last		= { .mesh = NULL };

	for (LDrawDirective *directive in parts)
	{
		if ([directive isKindOfClass:[LDrawPart class]])
		{
			LDrawPart	*part	= (LDrawPart *)directive;
			LDrawModel	*model	= [part libraryModel];

			if (model != nil && model != lastModel)
			{
				Box3	box		= [model boundingBox3];
				BOOL	fits	= (fabs(box.min.y) < EndNear && fabs(box.max.y - 1.0) < EndNear);

				lastModel	= model;
				last.mesh	= fits ? [model meshWithRenderer:renderer] : NULL;
				last.reachX	= MAX(fabs(box.min.x), fabs(box.max.x));
				last.reachZ	= MAX(fabs(box.min.z), fabs(box.max.z));
			}
			if (model != nil && last.mesh != NULL)
			{
				*state			= last;
				state->place	= [part transformationMatrix];
			}
		}
		state += 1;
	}
	return data;
}


//========== ringsOfLines:count:center: ========================================
//
// Purpose:		The ends of the pieces along the row. One that two pieces share
//				is where the later piece starts, turned half way between both.
//
//==============================================================================
- (NSData *)ringsOfLines:(const PieceLine *)lines count:(NSUInteger)count center:(Point3)center
{
	NSMutableData	*data	= [NSMutableData dataWithLength:(count + 1) * sizeof(RowRing)];
	RowRing			*rings	= data.mutableBytes;

	for (NSUInteger index = 0; index <= count; index++)
	{
		const PieceLine	*piece	= &lines[MIN(index, count - 1)];
		RowRing			*ring	= &rings[index];

		ring->place	= V3Sub((index < count) ? piece->start : V3Add(piece->start, piece->way), center);
		ring->x		= piece->x;
		ring->z		= piece->z;

		if (index > 0)
		{
			ring->along = ring[-1].along + V3Length(V3Sub(ring->place, ring[-1].place));
		}
		if (index > 0 && index < count)
		{
			ring->x	= Between(piece->x, piece[-1].x);
			ring->z	= Between(piece->z, piece[-1].z);
		}
	}
	return data;
}


//========== runFrom:count:states:lines:withRenderer: ==========================
//
// Purpose:		Makes the mesh of pieces that follow one another.
//
//==============================================================================
- (LDrawPartRowRun *)runFrom:(NSUInteger)first count:(NSUInteger)count states:(const PieceState *)allStates
					   lines:(const PieceLine *)allLines withRenderer:(id<LDrawCoreRenderer>)renderer
{
	LDrawPartRowRun *run = [[LDrawPartRowRun alloc] init];

	run->range = NSMakeRange(first, count);
	if (count < 2)
	{
		return run;
	}

	const PieceState		*states	= allStates + first;
	const PieceLine			*lines	= allLines + first;
	Point3					center	= lines[count / 2].start;
	NSData					*rings	= [self ringsOfLines:lines count:count center:center];
	const RowRing			*ring	= rings.bytes;
	NSMutableData			*data	= [NSMutableData dataWithLength:count * sizeof(struct LDrawRowPiece)];
	struct LDrawRowPiece	*pieces	= data.mutableBytes;
	NSUInteger				made	= 0;
	Matrix4					place	= IdentityMatrix4;
	Box3					box		= InvalidBox;

	for (NSUInteger start = 0; start < count; made++)
	{
		const PieceLine	*line	= &lines[start];
		NSUInteger		end		= start + 1;

		while (end < count && end - start < MostAsOne
			   && states[end].mesh == states[start].mesh && lines[end].turned == line->turned
			   && lines[end].signX == line->signX && lines[end].signZ == line->signZ
			   && CanDrawAsOne(ring, start, end + 1, &states[start]))
		{
			end += 1;
		}

		pieces[made].mesh = states[start].mesh;
		for (int side = 0; side < 2; side++)
		{
			const RowRing		*at		= &ring[(side == 0) ? start : end];
			struct LDrawRowEnd	*rowEnd	= &pieces[made].ends[(side == 0) == line->turned ? 1 : 0];
			Vector3				reach	= ReachOfRing(at, &states[start]);

			CopyFloats(rowEnd->place, at->place);
			CopyFloats(rowEnd->x, V3MulScalar(at->x, line->signX));
			CopyFloats(rowEnd->z, V3MulScalar(at->z, line->signZ));
			rowEnd->joined = (side == 0) ? (start > 0) : (end < count);

			box = V3UnionBoxAndPoint(V3UnionBoxAndPoint(box, V3Sub(at->place, reach)), V3Add(at->place, reach));
		}
		start = end;
	}
	[renderer makeRowOfPieces:pieces count:made mesh:&run->mesh cleanupFunc:&run->cleanup];

	place.element[3][0] = center.x;
	place.element[3][1] = center.y;
	place.element[3][2] = center.z;
	Matrix4GetFloats(place, run->place);
	CopyFloats(run->least, box.min);
	CopyFloats(run->greatest, box.max);
	return run;
}


//========== runsOfStates:withRenderer: ========================================
//
// Purpose:		Splits the parts where one does not go on from the one before,
//				and makes the mesh of each stretch.
//
//==============================================================================
- (NSArray<LDrawPartRowRun *> *)runsOfStates:(NSData *)data withRenderer:(id<LDrawCoreRenderer>)renderer
{
	NSMutableArray<LDrawPartRowRun *>	*runs		= [NSMutableArray array];
	const PieceState					*states		= data.bytes;
	NSUInteger							count		= data.length / sizeof(PieceState);
	NSMutableData						*lineData	= [NSMutableData dataWithLength:count * sizeof(PieceLine)];
	PieceLine							*lines		= lineData.mutableBytes;
	NSUInteger							first		= 0;

	for (NSUInteger index = 0; index < count; index++)
	{
		BOOL goesOn = (index > first && states[index].mesh != NULL && states[index - 1].mesh != NULL);

		if (goesOn)
		{
			lines[index]	= LineOfPiece(&states[index].place, &lines[index - 1]);
			goesOn			= Follows(&lines[index], &lines[index - 1]);
		}
		if (goesOn == NO)
		{
			if (index > first)
			{
				[runs addObject:[self runFrom:first count:index - first states:states lines:lines
								 withRenderer:renderer]];
			}
			first			= index;
			lines[index]	= LineOfPiece(&states[index].place, NULL);
		}
	}
	if (count > first)
	{
		[runs addObject:[self runFrom:first count:count - first states:states lines:lines withRenderer:renderer]];
	}
	return runs;
}


//========== drawParts:withRenderer: ===========================================
//
// Purpose:		Draws each stretch with the color, band and mark of its first
//				part. Where its parts differ in those, they draw one by one.
//
//==============================================================================
- (void)drawParts:(NSArray<LDrawDirective *> *)parts withRenderer:(id<LDrawCoreRenderer>)renderer
{
	if ([renderer respondsToSelector:@selector(makeRowOfPieces:count:mesh:cleanupFunc:)] == NO)
	{
		for (LDrawDirective *part in parts)
		{
			[part drawSelf:renderer];
		}
		return;
	}

	NSData *states = [self statesOfParts:parts withRenderer:renderer];

	if (_runs == nil || [states isEqualToData:_drawnFrom] == NO)
	{
		_runs		= [self runsOfStates:states withRenderer:renderer];
		_drawnFrom	= states;
	}

	for (LDrawPartRowRun *run in _runs)
	{
		LDrawPart	*first	= (LDrawPart *)parts[run->range.location];
		BOOL		asOne	= (run->mesh != NULL);

		if (asOne)
		{
			[renderer pushMatrix:run->place];
			int cull = [renderer checkCull:run->least to:run->greatest];
			[renderer popMatrix];

			if (cull == cull_skip)
			{
				continue;
			}
			// Only boxes are wanted: one for each part shows more than one around them all.
			asOne = (cull != cull_box);
		}
		for (NSUInteger index = 1; asOne && index < run->range.length; index++)
		{
			asOne = [first drawsLikePart:(LDrawPart *)parts[run->range.location + index]];
		}

		if (asOne)
		{
			[first drawMesh:^{
				[renderer pushMatrix:run->place];
				[renderer drawDL:run->mesh];
				[renderer popMatrix];
			} withRenderer:renderer];
		}
		else
		{
			for (NSUInteger index = 0; index < run->range.length; index++)
			{
				[parts[run->range.location + index] drawSelf:renderer];
			}
		}
	}
}

@end

NS_ASSUME_NONNULL_END

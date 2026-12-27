//==============================================================================
//
//  File:       LDrawRowMesh.m
//  Package:    LDrawRenderCore
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import <LDrawRenderCore/LDrawRowMesh.h>

@import simd;
#import <LDrawRenderCore/LDrawDisplayListBuilder.h>

// How far from y = 0 or y = 1 a vertex may be.
static const float EndNear = 1.0e-3f;


/// Where the points and normals of one end go.
typedef struct
{
	simd_float3	place;
	simd_float3	x;
	simd_float3	z;
	simd_float3	normalX;
	simd_float3	normalY;
	simd_float3	normalZ;
} EndFrame;


static simd_float3 Vector(const float *from)
{
	return simd_make_float3(from[0], from[1], from[2]);
}


static int EndOfVertex(const float *vertex)
{
	return (vertex[1] > 0.5f) ? 1 : 0;
}


/// Reads an end. The normals take the inverse transpose of its axes, with `along` telling which side y is on.
static EndFrame FrameOfEnd(const struct LDrawRowEnd *end, simd_float3 along)
{
	EndFrame	frame	= { .place = Vector(end->place), .x = Vector(end->x), .z = Vector(end->z) };
	simd_float3	across	= simd_cross(frame.z, frame.x);
	float		size	= simd_length(across);

	if (size > 0.0f)
	{
		simd_float3 way = across / size;

		frame.normalX	= simd_cross(way, frame.z);
		frame.normalY	= (simd_dot(across, along) < 0.0f) ? -across : across;
		frame.normalZ	= simd_cross(frame.x, way);
	}
	return frame;
}


bool LDrawRowMeshFits(const float *vertices, int count)
{
	for (int index = 0; index < count; index++)
	{
		float y = vertices[index * VERT_STRIDE + 1];

		if (fabsf(y) > EndNear && fabsf(y - 1.0f) > EndNear)
		{
			return false;
		}
	}
	return count > 0;
}


void LDrawRowMeshPlaceVertices(const float *vertices, int count, const struct LDrawRowEnd ends[2], float *placed)
{
	simd_float3	along		= Vector(ends[1].place) - Vector(ends[0].place);
	EndFrame	frames[2]	= { FrameOfEnd(&ends[0], along), FrameOfEnd(&ends[1], along) };

	for (int index = 0; index < count; index++)
	{
		const float		*from	= vertices + index * VERT_STRIDE;
		float			*to		= placed + index * VERT_STRIDE;
		const EndFrame	*frame	= &frames[EndOfVertex(from)];
		simd_float3		place	= frame->place + from[0] * frame->x + from[2] * frame->z;
		simd_float3		normal	= from[3] * frame->normalX + from[4] * frame->normalY + from[5] * frame->normalZ;
		float			length	= simd_length(normal);

		if (length > 0.0f)
		{
			normal /= length;
		}
		for (int axis = 0; axis < 3; axis++)
		{
			to[axis]		= place[axis];
			to[axis + 3]	= normal[axis];
		}
		memcpy(to + 6, from + 6, (VERT_STRIDE - 6) * sizeof(float));
	}
}


int LDrawRowMeshCopyIndices(const float *vertices, const uint32_t *indices, int count, int corners,
							const struct LDrawRowEnd ends[2], uint32_t base, uint32_t *copied)
{
	int made = 0;

	for (int first = 0; first + corners <= count; first += corners)
	{
		// A conditional line's last two corners are its control points.
		int		shape	= (corners == 4) ? 2 : corners;
		int		end		= EndOfVertex(vertices + indices[first] * VERT_STRIDE);
		bool	flat	= true;

		for (int corner = 1; corner < shape; corner++)
		{
			flat = flat && EndOfVertex(vertices + indices[first + corner] * VERT_STRIDE) == end;
		}
		if (flat && ends[end].joined)
		{
			continue;
		}
		for (int corner = 0; corner < corners; corner++)
		{
			copied[made++] = indices[first + corner] + base;
		}
	}
	return made;
}

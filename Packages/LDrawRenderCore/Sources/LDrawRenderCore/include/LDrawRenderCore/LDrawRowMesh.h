//==============================================================================
//
//  File:       LDrawRowMesh.h
//  Package:    LDrawRenderCore
//
//  Purpose:    Copies the finished mesh of a straight piece into a mesh of a
//              whole row of them, each stretched between its two ends.
//
//  Info:       Vertices are VERT_STRIDE floats each, as in a finished display
//              list: place, normal, color. A piece's vertices all lie at y = 0
//              or y = 1, so each belongs to one of its ends.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#ifndef LDrawRowMesh_h
#define LDrawRowMesh_h

#include <stdbool.h>
#include <stdint.h>
#import <LDrawCore/LDrawCoreRenderer.h>

/// Whether every vertex lies at one of the two ends of a piece.
bool LDrawRowMeshFits(const float *vertices, int count);

/// Copies a piece's vertices to where its two ends go. Pieces that share an end get the same places and normals there.
void LDrawRowMeshPlaceVertices(const float *vertices, int count, const struct LDrawRowEnd ends[2], float *placed);

/// Copies the indices of a piece's triangles or lines, each of `corners` indices, and adds `base` to them. Those that
/// lie flat in a joined end are left out. Returns how many indices were copied.
int LDrawRowMeshCopyIndices(const float *vertices, const uint32_t *indices, int count, int corners,
							const struct LDrawRowEnd ends[2], uint32_t base, uint32_t *copied);

#endif /* LDrawRowMesh_h */

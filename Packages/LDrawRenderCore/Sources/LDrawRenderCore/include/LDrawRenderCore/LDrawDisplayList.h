//==============================================================================
//
//  File:       LDrawDisplayList.h
//  Package:    LDrawRenderCore
//
//  Purpose:    Shared display-list C API consumed by LDrawShaderRenderer.
//
//  Info:       Concrete mesh building and GPU upload live in LDrawRenderMetal
//              and LDrawRenderOpenGL; the host app links whichever renderer it
//              needs.
//
//  Created by Sergey Slobodenyuk on 2026-05-26.
//
//==============================================================================

#ifndef LDrawDisplayList_h
#define LDrawDisplayList_h

#import <Foundation/Foundation.h>
#import <LDrawRenderCore/LDrawRenderTypes.h>
#import <LDrawCore/LDrawCoreRenderer.h>

/*

	LDrawDisplayList - THEORY OF OPERATION

	This API provides display-list-like capabilities for a GL 2.0 shader/VBO-based renderer.
	Our display lists consist of a mesh of lines, quads, and tris, some of which may be textured,
	and all of which have normals and colors.  The colors are straight RGBA tuples - the color stack
	behavior that we get in the shader renderer comes from the higher level code.

	Unlike the GL, we can open more than one display list for construction at a time - a
	struct LDrawDLBuilder * opaque ptr gives us a context for DL creation.  When we close the
	builder we get a DL, or null if the DL would have been empty.

	SESSIONS

	We draw one or more DLs using a drawing 'session', which is also an opaque struct ptr (just
	like the rest of the API).  The session accumulates requests to draw with given color/transform
	texture state and performs optimizations to improve drawing performance.  When the session is
	destroyed, any 'deferred' drawing takes place.

	Besides attempting to use hw instancing, the session will also draw translucent DLs last in
	back-to-front order to improve transparency performance.

	FEATURES

	The DL API will draw translucent geometry back-to-front ordered (the DLs are reordered, not the
	geometry in the DLs).  The API dynamically detects translucency from passed in colors, including
	meta-colors  (Meta colors are assumed to have alpha=0.0f).

	The API will draw non-textured, non-translucent geometry via instancing, either
	attribute-instancing for small count or hardware instancing with attrib-array-divisor for large
	numbers of bricks.

 */

// Opaque structures we use as "handles".
struct LDrawDL;
struct LDrawDLBuilder;
struct LDrawDLSession;

// Display list creation API.
struct LDrawDLBuilder *	LDrawDLBuilderCreate(void);
struct LDrawDL *		LDrawDLBuilderFinish(struct LDrawDLBuilder *ctx);
void					LDrawDLDestroy(struct LDrawDL *dl);

// Display list mesh accumulation APIs.
void					LDrawDLBuilderSetTex(struct LDrawDLBuilder *ctx, struct LDrawTextureSpec *spec);
void					LDrawDLBuilderAddTri(struct LDrawDLBuilder *ctx, const float v[9], float n[3], float c[4]);
void					LDrawDLBuilderAddQuad(struct LDrawDLBuilder *ctx, const float v[12], float n[3], float c[4]);
void					LDrawDLBuilderAddLine(struct LDrawDLBuilder *ctx, const float v[6], float n[3], float c[4]);
void					LDrawDLBuilderAddCondLine(struct LDrawDLBuilder *ctx, const float v[12], float n[3],
												  float c[4]);

// Session/drawing APIs
struct LDrawDLSession *	LDrawDLSessionCreate(const float model_view[16]);
void					LDrawDLSessionDrawAndDestroy(LDrawRenderEncoder renderEncoder, struct LDrawDLSession *session);
void					LDrawDLDraw(
									LDrawRenderEncoder			renderEncoder,
									struct LDrawDLSession *		session,
									struct LDrawDL *			dl,
									struct LDrawTextureSpec *	spec,
									const float					cur_color[4],
									const float					cmp_color[4],
									const float					transform[16],
									BOOL						is_wire_frame,
									int							ghost_id,
									float						ghost_alpha,
									const float					mark[4]);

// Notes a DL drawn at the transform under an LDrawRenderHighlight, to draw one
// band around all the DLs of each highlight, in the alert color where alert is
// set. A backend without bands ignores it.
void					LDrawDLHighlight(
									struct LDrawDLSession *		session,
									struct LDrawDL *			dl,
									const float					transform[16],
									int							highlight,
									BOOL						alert);

#endif /* LDrawDisplayList_h */

//==============================================================================
//
//  File:       LDrawShaderRendererGL.h
//  Package:    LDrawRenderOpenGL
//
//  Purpose:    an implementation of the LDrawCoreRenderer API using GL shaders.
//              The renderer maintains a stack view of OpenGL state; as
//              directives push their info to the renderer, containing LDraw
//              parts push and pop state to affect the child parts that are
//              drawn via the depth-first traversal.
//
//  Info:       This category contains OpenGL-related code.
//
//  Created by Sergey Slobodenyuk on 2023-05-10.
//
//==============================================================================

#import <OpenGL/gl.h>
#import <LDrawRenderCore/LDrawShaderRenderer.h>

NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @category   LDrawShaderRenderer (OpenGL)
///
/// @abstract   an implementation of the LDrawCoreRenderer API using GL shaders.
///             The renderer maintains a stack view of OpenGL state; as
///             directives push their info to the renderer, containing LDraw
///             parts push and pop state to affect the child parts that are
///             drawn via the depth-first traversal.
///
//------------------------------------------------------------------------------
@interface LDrawShaderRenderer (OpenGL)

- (instancetype)initWithScale:(float)scale modelView:(GLfloat *)mv_matrix projection:(GLfloat *)proj_matrix;

- (nullable struct LDrawDL *)builderFinish:(struct LDrawDLBuilder *)ctx;

- (void)drawDragHandleImm:(GLfloat*)xyz withSize:(GLfloat)size;

@end

NS_ASSUME_NONNULL_END

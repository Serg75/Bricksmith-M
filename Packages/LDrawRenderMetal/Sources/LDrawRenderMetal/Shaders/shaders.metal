//
//	shaders.metal
//	LDrawRenderMetal
//
//	Created by Sergey Slobodenyuk on 2023-06-19.
//

#include <metal_stdlib>

using namespace metal;

// Include header shared between C code and .metal files. Canonical copy lives
// in the package public headers so CPU and GPU cannot drift apart.
#import "../include/LDrawRenderMetal/MetalCommonDefinitions.h"

// MARK: - Metallic finishes -


// Takes the material out of a color's alpha, which carries both as
// 2 * material + alpha.
static float takeMaterial(thread float4& color)
{
	float material = floor(color.a * 0.5);

	color.a -= 2.0 * material;
	return material;
}

// How far the direction to the eye leans, as a tangent, at the ends of the
// longer side of a view with no perspective.
constant float FLAT_VIEW_SPREAD = 0.15;

// The flakes of a metal paint sit in a grid of cubes fixed to the part. The
// grid is turned, so that a part's flat faces do not lie in its planes, where
// a face would flicker between two cubes.
constant float3x3 FLAKE_GRID = float3x3(float3(2.0, 3.0, 6.0) / 7.0,
										float3(3.0, -6.0, 2.0) / 7.0,
										float3(6.0, 2.0, -3.0) / 7.0);

// How wide a flake is drawn, in pixels.
constant float FLAKE_PIXELS = 1.5;

// A value from 0 to 1 for a cube of the flake grid.
static float cubeNoise(float3 cube)
{
	float3 mixed = fract(cube * 0.1031);

	mixed += dot(mixed, mixed.zyx + 31.32);
	return fract((mixed.x + mixed.y) * mixed.z);
}

// A value from 0 to 1 that differs from flake to flake, with flakes about
// FLAKE_PIXELS wide. across and down are how the place changes over one pixel.
static float flakeNoise(float3 position, float3 across, float3 down)
{
	// Cube sizes are powers of 2. Two sizes blend, so a zoom fades flakes in
	// and out and none appears at once.
	float	pixelSize	= sqrt(length(across) * length(down));
	float	level		= log2(max(pixelSize, 1e-6) * FLAKE_PIXELS);
	float	perUnit		= exp2(-floor(level));		// cubes along one unit of the grid
	float	blend		= fract(level);
	float	noise		= 0.0;

	// The mean of four places in the pixel, so a flake slides from pixel to
	// pixel when the model moves, and does not jump.
	for (int i = 0; i < 4; i++) {
		float3	place	= position + ((i & 1) ? 0.25 : -0.25) * across + ((i & 2) ? 0.25 : -0.25) * down;
		float3	small	= floor(place * perUnit);
		float3	large	= floor(small * 0.5);

		noise += 0.25 * mix(cubeNoise(small), cubeNoise(large), blend);
	}

	// A blend of two values is nearer the middle, so it is spread out again.
	float	spread	= rsqrt(blend * blend + (1.0 - blend) * (1.0 - blend));

	return saturate(0.5 + (noise - 0.5) * spread);
}

// The studio that metallic parts reflect is bright above. Its floor is dark far
// away and lighter below.
constant float	STUDIO_FLOOR_FAR	= 0.20;
constant float	STUDIO_FLOOR		= 0.60;
constant float	STUDIO_WALL			= 0.75;
constant float	STUDIO_CEILING		= 0.25;		// added to the wall, straight up

// A round lamp up and to the left. Its size is 1 less the cosine of its angle.
constant float3	STUDIO_KEY_DIRECTION	= float3(-0.503, 0.704, 0.503);
constant float	STUDIO_KEY_SIZE			= 0.2;
constant float	STUDIO_KEY_LIGHT		= 0.8;

// A narrow band of light to the right. It draws a bright line down a chrome
// cylinder.
constant float	STUDIO_STRIP_X			= 0.85;
constant float	STUDIO_STRIP_HALF_WIDTH	= 0.07;
constant float	STUDIO_STRIP_LIGHT		= 1.2;

// A wide lamp behind the eye, so a face toward the eye is lit as plain parts
// are.
constant float	STUDIO_FILL_LIGHT		= 0.5;
constant float	STUDIO_FILL_SHARPNESS	= 3.0;

// How soft a mirror's reflection is, and how much softer the roughest surface's
// is. The blur grows with the square of the roughness.
constant float	MIRROR_BLUR	= 0.015;
constant float	ROUGH_BLUR	= 1.4142;

// How much of a lamp shows this far inside its edge. A blurred lamp is wider
// and dimmer.
static float lampLight(float inside, float size, float blur)
{
	return smoothstep(-blur, blur, inside) * size / (size + blur);
}

// The light the studio sends from a direction, as soft as the blur.
static float studioLight(float3 direction, float blur)
{
	float	above		= smoothstep(-blur, blur, direction.y);
	float	floorLight	= mix(STUDIO_FLOOR, STUDIO_FLOOR_FAR, exp(4.0 * min(0.0, direction.y)));
	float	light		= mix(floorLight, STUDIO_WALL, above) + STUDIO_CEILING * max(0.0, direction.y);

	float	inKey		= dot(direction, STUDIO_KEY_DIRECTION) - (1.0 - STUDIO_KEY_SIZE);
	float	inStrip		= STUDIO_STRIP_HALF_WIDTH - abs(direction.x - STUDIO_STRIP_X);

	light += STUDIO_KEY_LIGHT * lampLight(inKey, STUDIO_KEY_SIZE, blur);
	light += STUDIO_STRIP_LIGHT * lampLight(inStrip, STUDIO_STRIP_HALF_WIDTH, blur);
	light += STUDIO_FILL_LIGHT * exp(STUDIO_FILL_SHARPNESS * (direction.z - 1.0));

	return light;
}

// How much of a finish is metal, how rough it is, and how much the flakes in
// it make the reflection differ from place to place.
static float3 metalRoughnessAndFlakes(float material)
{
	int finish = int(material);

	if (finish == MaterialChrome)			return float3(1.0, 0.05, 0.0);
	if (finish == MaterialMetal)			return float3(0.9, 0.30, 0.17);
	if (finish == MaterialPearlescent)		return float3(0.8, 0.28, 0.0);
	if (finish == MaterialSatinMetallic)	return float3(0.6, 0.55, 0.10);
	if (finish == MaterialMatteMetallic)	return float3(0.6, 0.65, 0.17);

	return float3(0.0, 1.0, 0.0);
}

// A lit face of a metallic finish: less of the plain lit color, and the studio
// reflected in the finish's own color.
static float3 metallicColor(float3 color, float3 lit, float3 normal, float3 view_eye, float3 finish, float flake)
{
	float	metal	= finish.x;
	float	rough	= finish.y;
	float	flakes	= 1.0 + finish.z * (2.0 * flake - 1.0);
	float3	view	= normalize(view_eye);

	// Both sides of a face reflect.
	normal = (dot(normal, view) < 0.0) ? -normal : normal;

	float	facing		= saturate(dot(normal, view));
	float3	mirrored	= reflect(-view, normal);
	float	blur		= MIRROR_BLUR + ROUGH_BLUR * rough * rough;

	// Metal reflects in its own color, and anything reflects more at a
	// glancing angle.
	float3	straight	= mix(float3(0.04), color, metal);
	float3	glancing	= max(float3(1.0 - rough), straight);
	float3	reflectance	= mix(straight, glancing, pow(1.0 - facing, 5.0));

	return lit * (1.0 - metal) + reflectance * studioLight(mirrored, blur) * flakes;
}


// MARK: - Parts -


// Vertex shader

struct VertexInput {
	float4	position	[[attribute(VertexAttributePosition)]];
	float3	normal		[[attribute(VertexAttributeNormal)]];
	float4	color		[[attribute(VertexAttributeColor)]];
};

struct VertexOutput {
	float4	position [[position]];
	float4	color;
	float3	normal_eye;
	float3	view_eye;
	float3	flake_position;
	float2	tex_coord;
	float4	mark [[flat]];
	float	material [[flat]];
};

// The color of a marked part's edges: the mark's, at the edge's alpha.
static float4 markedEdgeColor(float4 color, float4 mark)
{
	return (mark.w > 0.0) ? float4(mark.rgb, color.a) : color;
}

// The light gray a ghost's color moves toward.
constant float GHOST_LIGHT_GRAY = 0.85;

// A ghost's color, moved toward light gray so a dark ghost still looks faint
// on a dark background. Anything that is not a ghost keeps its color.
static float3 lightenedGhost(float3 rgb, float ghost_alpha, constant VertexUniform& uni)
{
	return (ghost_alpha < 1.0) ? mix(rgb, float3(GHOST_LIGHT_GRAY), uni.ghost_lightening) : rgb;
}

// A vertex of a part's face or thin line, placed and colored.
static VertexOutput partVertex(VertexInput					in,
							   device const InstanceInput	*inst,
							   constant VertexUniform&		uni,
							   constant TexturePlaneData&	texGen,
							   float						ghost_alpha,
							   uint							iid)
{
	VertexOutput out;

	float4 pos_obj;
	pos_obj.x = dot(in.position, inst[iid].transform_x);
	pos_obj.y = dot(in.position, inst[iid].transform_y);
	pos_obj.z = dot(in.position, inst[iid].transform_z);
	pos_obj.w = dot(in.position, inst[iid].transform_w);

	float3 norm_obj;
	norm_obj.x = dot(in.normal, inst[iid].transform_x.xyz);
	norm_obj.y = dot(in.normal, inst[iid].transform_y.xyz);
	norm_obj.z = dot(in.normal, inst[iid].transform_z.xyz);

	out.normal_eye = normalize(uni.normal_matrix * norm_obj);
	float4 eye_pos = uni.model_view_matrix * pos_obj;

	out.position = uni.projection_matrix * eye_pos;

	// In the part's own coordinates, which stay small enough for cubeNoise.
	out.flake_position = FLAKE_GRID * in.position.xyz;

	// Toward the eye, for reflections. With no perspective the eye is taken to
	// be near the middle of the view, so a flat mirror is not one flat color.
	bool	perspective	= (uni.projection_matrix[3][3] == 0.0);
	float2	halfView	= 1.0 / float2(uni.projection_matrix[0][0], uni.projection_matrix[1][1]);
	float2	lean		= out.position.xy * halfView / max(abs(halfView.x), abs(halfView.y));

	out.view_eye = perspective ? -eye_pos.xyz : float3(-FLAT_VIEW_SPREAD * lean, 1.0);

	float4 col = in.color;
	if (in.color.a == 0.0) {
		col = mix(inst[iid].color_current, inst[iid].color_complement, in.color.r);
	};

	out.material = takeMaterial(col);

	// Green = 1 in a meta color marks a line in the part's color, or the edge
	// color. Neither has a finish.
	if (in.color.a == 0.0 && in.color.g == 1.0) {
		out.material = MaterialPlain;
	}

	// A face with no normal has nothing to reflect.
	if (in.normal.x == 0.0 && in.normal.y == 0.0 && in.normal.z == 0.0) {
		out.material = MaterialPlain;
	}

	// A vertex in the edge color is on an edge line.
	if (in.color.a == 0.0 && in.color.r == 1.0) {
		col = markedEdgeColor(col, inst[iid].mark);
	}

	// The ghost scale goes on here rather than on color_current, so that it
	// reaches a color baked into the mesh as well as a meta one.
	col.a *= ghost_alpha;
	col.rgb = lightenedGhost(col.rgb, ghost_alpha, uni);

	out.color = col;
	out.mark = inst[iid].mark;

	float2 tex_coord;
	tex_coord.x = dot(texGen.plane_s, in.position);
	tex_coord.y = dot(texGen.plane_t, in.position);
	out.tex_coord = float2(tex_coord.x, 1.0 - tex_coord.y);

	return out;
}

vertex VertexOutput vertexShader(VertexInput				in		    [[stage_in]],
								 device const InstanceInput	*inst	    [[buffer(BufferIndexPerInstanceData)]],
								 constant VertexUniform&	uni		    [[buffer(BufferIndexVertexUniforms)]],
								 constant TexturePlaneData&	texGen	    [[buffer(BufferIndexTexturePlane)]],
								 constant float&			ghost_alpha [[buffer(BufferIndexGhostAlpha)]],
								 uint						iid		    [[instance_id]])
{
	return partVertex(in, inst, uni, texGen, ghost_alpha, iid);
}


// Fragment shader

struct FragmentInput {
	float4	position [[position]];
	float4	color;
	float2	tex_coord;
	float3	normal_eye;
	float3	view_eye;
	float3	flake_position;
	float4	mark [[flat]];
	float	material [[flat]];
};

struct FragmentOutput {
	float4	frag_color;
};

// The color of a face or line lit by the two lights, under its texture. A
// metallic finish also reflects the studio.
static float4 shadedColor(float4 color, float3 normal_eye, float3 view_eye, float material, float2 tex_coord,
						  float3 flake_position, constant FragmentUniform& uni, texture2d<float> tex)
{
	float3 normal = normalize(normal_eye);

	// How the place in the flake grid changes over one pixel. Taken here, for
	// every fragment, because that is not known inside a branch.
	float3 flake_across	= dfdx(flake_position);
	float3 flake_down	= dfdy(flake_position);

	float4 final_color = color;
	float light_source_0_k = dot(normal, uni.light_source[0].position.xyz);
	float light_source_1_k = dot(normal, uni.light_source[1].position.xyz);
	final_color.rgb *=
		(uni.light_source[0].diffuse.rgb * max(0.0, light_source_0_k) +
		 uni.light_source[1].diffuse.rgb * max(0.0, light_source_1_k) +
		 uni.light_model.ambient.rgb);

	if (material != MaterialPlain) {
		float3	finish	= metalRoughnessAndFlakes(material);
		float	flake	= 0.5;

		// A finish with no flakes skips the noise, which is the costly part.
		if (finish.z > 0.0) {
			flake = flakeNoise(flake_position, flake_across, flake_down);
		}

		final_color.rgb = metallicColor(color.rgb, final_color.rgb, normal, view_eye, finish, flake);
	}

	constexpr sampler linear_sampler(mip_filter::linear,
									 mag_filter::linear,
									 min_filter::linear,
									 s_address::clamp_to_edge,
									 t_address::clamp_to_edge);

	float4 tex_color = tex.sample(linear_sampler, tex_coord);

	float4 frag_color;
	frag_color.rgb = ((float3)mix(final_color.rgb, (float3)tex_color.rgb, (float)tex_color.a));
	frag_color.a = color.a;

	return frag_color;
}

// How marked faces look. The stripes are in pixels, across the screen, so they
// read the same at every zoom.
constant float MARK_STRIPE_PERIOD	= 14.0;
constant float MARK_STRIPE_WIDTH	= 5.0;
constant float MARK_STRIPE_STRENGTH	= 0.8;
constant float MARK_TINT_STRENGTH	= 0.55;

// A marked face at this pixel: in a stripe, or tinted, in the mark's color.
// An outline mark leaves faces alone.
static float4 markedColor(float4 color, float4 mark, float2 pixel)
{
	int style = int(mark.w + 0.5);

	if (style == MarkStyleStripes || style == MarkStyleStripesBack) {
		float along	= (style == MarkStyleStripes) ? pixel.x + pixel.y : pixel.x - pixel.y;
		float phase	= along - MARK_STRIPE_PERIOD * floor(along / MARK_STRIPE_PERIOD);

		if (phase < MARK_STRIPE_WIDTH) {
			color.rgb = mix(color.rgb, mark.rgb, MARK_STRIPE_STRENGTH);
		}
	}
	else if (style == MarkStyleTint) {
		color.rgb = mix(color.rgb, mark.rgb, MARK_TINT_STRENGTH);
	}

	return color;
}

// The color of a part's face or thin line at a fragment: lit, then marked.
template <typename Fragment>
static float4 partColor(Fragment in, constant FragmentUniform& uni, texture2d<float> tex)
{
	float4 shaded = shadedColor(in.color, in.normal_eye, in.view_eye, in.material, in.tex_coord,
								in.flake_position, uni, tex);

	return markedColor(shaded, in.mark, in.position.xy);
}

fragment FragmentOutput fragmentShader(FragmentInput in [[stage_in]],
									   constant FragmentUniform& uni [[buffer(BufferIndexFragmentUniforms)]],
									   texture2d<float> tex [[texture(0)]])
{
	FragmentOutput out;

	out.frag_color = partColor(in, uni, tex);

	return out;
}

// A face of a transparent part blended without the lists, in one of two
// passes: the fragments turned away from the eye, then the ones turned toward
// it. The normal decides, as it does for the light, so a part's near surface
// blends over its far one whichever way its triangles wind. Its own pipeline,
// so the discard does not slow the opaque parts.
fragment FragmentOutput transparentFacingFragmentShader(
	FragmentInput				in			[[stage_in]],
	constant FragmentUniform&	uni			[[buffer(BufferIndexFragmentUniforms)]],
	constant uint&				towardEye	[[buffer(BufferIndexTransparentFacing)]],
	texture2d<float>			tex			[[texture(0)]])
{
	if ((dot(in.normal_eye, in.view_eye) > 0.0) != (towardEye != 0))
		discard_fragment();

	FragmentOutput out;

	out.frag_color = partColor(in, uni, tex);

	return out;
}



// MARK: - Outlines -


// One vertex as the display list stores it.
struct PackedVertex {
	packed_float3	position;
	packed_float3	normal;
	packed_float4	color;
};

struct LineVertexOutput {
	float4	position [[position]];
	float4	color;
};

// The four corners of a line's quad: x picks the end, y the side.
constant float2 wideLineCorners[4] = {
	float2(0, -1), float2(0, 1), float2(1, -1), float2(1, 1)
};

// Where a vertex of the part is, in clip space.
static float4 clipPosition(float4 p, device const InstanceInput& inst, constant VertexUniform& uni)
{
	float4 pos_obj = float4(dot(p, inst.transform_x), dot(p, inst.transform_y),
							dot(p, inst.transform_z), dot(p, inst.transform_w));

	return uni.projection_matrix * (uni.model_view_matrix * pos_obj);
}

static float4 clipPosition(PackedVertex point, device const InstanceInput& inst, constant VertexUniform& uni)
{
	return clipPosition(float4(float3(point.position), 1.0), inst, uni);
}

// A conditional line shows when its control points fall on the same side of
// it on screen. Worked out without dividing by w, so it also holds for a
// control point behind the eye.
static bool controlPointsOnOneSide(float4 end0, float4 end1, float4 control0, float4 control1)
{
	float3 plane = cross(end0.xyw, end1.xyw);

	return dot(plane, control0.xyw) * dot(plane, control1.xyw) > 0.0;
}

// A color darker than this gets a lighter outline. Black, blue, red and dark
// gray do; light gray, yellow and white do not.
constant float OUTLINE_DARK_BRIGHTNESS	= 0.5;

// How much of the color a darker outline keeps, from a color of no brightness
// to white. A lighter color keeps more, so white gets a mid gray outline and
// light gray a darker one.
constant float OUTLINE_KEEP_DARK		= 0.4;
constant float OUTLINE_KEEP_LIGHT		= 0.7;

// How far a lighter outline goes toward white, from a color of no brightness
// to one just under OUTLINE_DARK_BRIGHTNESS. Black needs it to show at all,
// while dark gray with much of it would look like light gray.
constant float OUTLINE_LIGHTEN_DARK		= 0.26;
constant float OUTLINE_LIGHTEN_LIGHT	= 0.15;

// The outline of a part of this color, as printed instructions draw it: a
// darker shade of it, or a lighter one for dark colors.
static float3 outlineColor(float3 color)
{
	float brightness = dot(color, float3(0.30, 0.59, 0.11));

	if (brightness < OUTLINE_DARK_BRIGHTNESS) {
		float lighten = mix(OUTLINE_LIGHTEN_DARK, OUTLINE_LIGHTEN_LIGHT, brightness / OUTLINE_DARK_BRIGHTNESS);

		return mix(color, float3(1.0), lighten);
	}

	return color * mix(OUTLINE_KEEP_DARK, OUTLINE_KEEP_LIGHT, brightness);
}

// A line's color lit by the two lights, as the fragment shader lights a thin
// line. A line's normal is the same at both ends, so this is the same at every
// fragment.
static float3 litAsThinLine(float3 color, float3 normal, device const InstanceInput& part,
							constant VertexUniform& uni, constant FragmentUniform& lights)
{
	float3 normalObj	= float3(dot(normal, part.transform_x.xyz),
								 dot(normal, part.transform_y.xyz),
								 dot(normal, part.transform_z.xyz));
	float3 normalEye	= normalize(uni.normal_matrix * normalObj);
	float  light0		= dot(normalEye, lights.light_source[0].position.xyz);
	float  light1		= dot(normalEye, lights.light_source[1].position.xyz);

	return color * (lights.light_source[0].diffuse.rgb * max(0.0, light0) +
					lights.light_source[1].diffuse.rgb * max(0.0, light1) +
					lights.light_model.ambient.rgb);
}

// A corner of a line's quad, so the line can be wider than a pixel. A line
// takes four vertices, and reads its ends through the index buffer. The part's
// edge color becomes its outline color, unless the line keeps edge colors.
// depthAcrossWidth is how much the depth changes along the line over one line
// width.
static LineVertexOutput wideLineVertex(device const PackedVertex	*verts,
									   device const InstanceInput	*inst,
									   constant VertexUniform&		uni,
									   constant FragmentUniform&	lights,
									   float						ghost_alpha,
									   device const uint			*indices,
									   constant LineUniform&		line,
									   uint							vid,
									   uint							iid,
									   thread float&				depthAcrossWidth)
{
	LineVertexOutput out;

	depthAcrossWidth = 0.0;

	device const InstanceInput&	part	= inst[iid];
	uint						first	= (vid / 4) * (line.conditional ? 4 : 2);
	float2						corner	= wideLineCorners[vid % 4];
	PackedVertex				end0	= verts[indices[first]];
	PackedVertex				end1	= verts[indices[first + 1]];
	float4						color	= float4(end0.color);
	bool						isEdge	= (color.a == 0.0 && color.r == 1.0);

	// The same meta colors as a face: 0 is the part's own color, 1 its edge.
	if (color.a == 0.0) {
		float4 current = part.color_current;

		if (line.edge_colors) {
			color = mix(current, part.color_complement, color.r);
		} else {
			color = float4(mix(current.rgb, outlineColor(current.rgb), color.r), current.a);
		}
	}

	// A line has no finish.
	takeMaterial(color);

	// Only lines in the edge color take the mark; others keep their color.
	color.a		*= ghost_alpha;
	color.rgb	 = lightenedGhost(color.rgb, ghost_alpha, uni);
	out.color	 = isEdge ? markedEdgeColor(color, part.mark) : color;

	if (line.edge_colors) {
		out.color.rgb = litAsThinLine(out.color.rgb, float3(end0.normal), part, uni, lights);
	}

	float4	clip0	= clipPosition(end0, part, uni);
	float4	clip1	= clipPosition(end1, part, uni);
	bool	shows	= clip0.z >= 0.0 || clip1.z >= 0.0;

	if (shows && line.conditional) {
		shows = controlPointsOnOneSide(clip0, clip1,
									   clipPosition(verts[indices[first + 2]], part, uni),
									   clipPosition(verts[indices[first + 3]], part, uni));
	}

	// All four corners on one point draw nothing.
	if (shows == false) {
		out.position = float4(0.0, 0.0, 0.0, 1.0);
		return out;
	}

	// The line is cut at the near plane. Clipping drops what is in front of it
	// anyway, and an end behind the eye cannot be divided by its w.
	if (clip0.z < 0.0) {
		clip0 = mix(clip0, clip1, clip0.z / (clip0.z - clip1.z));
	}
	if (clip1.z < 0.0) {
		clip1 = mix(clip1, clip0, clip1.z / (clip1.z - clip0.z));
	}

	float2	halfViewport	= line.viewport_size * 0.5;
	float2	along			= (clip1.xy / clip1.w - clip0.xy / clip0.w) * halfViewport;
	float	depthChange		= abs(clip1.z / clip1.w - clip0.z / clip0.w);

	depthAcrossWidth = depthChange / max(length(along), 1e-6) * line.width;

	along = (length(along) > 1e-6) ? normalize(along) : float2(1.0, 0.0);

	// Square ends, so the lines at a corner meet without a notch. The faces
	// beside the line are pushed back by a depth bias, so they do not cover
	// half of it.
	float2	across	= float2(-along.y, along.x);
	float2	offset	= (across * corner.y + along * (corner.x * 2.0 - 1.0)) * line.width * 0.5;
	float4	clip	= (corner.x == 0.0) ? clip0 : clip1;

	clip.xy		+= offset / halfViewport * clip.w;
	out.position = clip;

	return out;
}

vertex LineVertexOutput wideLineVertexShader(
	device const PackedVertex	*verts		[[buffer(BufferIndexInstanceInvariantData)]],
	device const InstanceInput	*inst		[[buffer(BufferIndexPerInstanceData)]],
	constant VertexUniform&		uni			[[buffer(BufferIndexVertexUniforms)]],
	constant float&				ghost_alpha	[[buffer(BufferIndexGhostAlpha)]],
	device const uint			*indices	[[buffer(BufferIndexLineIndices)]],
	constant LineUniform&		line		[[buffer(BufferIndexLineUniforms)]],
	constant FragmentUniform&	lights		[[buffer(BufferIndexLineLights)]],
	uint						vid			[[vertex_id]],
	uint						iid			[[instance_id]])
{
	float depthAcrossWidth;

	return wideLineVertex(verts, inst, uni, lights, ghost_alpha, indices, line, vid, iid, depthAcrossWidth);
}

// Outlines are not lit, so they look the same from every side. Lines in edge
// colors were lit in the vertex shader.
fragment float4 wideLineFragmentShader(LineVertexOutput in [[stage_in]])
{
	return in.color;
}


// MARK: - Transparency -


// One transparent fragment in its pixel's list.
struct TransparentFragment {
	uint		color;			// RGBA, 8 bits each
	atomic_uint	depth_mask;		// depth in the top 24 bits, line bits and samples below
	uint		next;			// the pixel's next fragment, or TransparentListEnd
};

static_assert(sizeof(TransparentFragment) == TransparentFragmentSize, "the renderer sizes the buffer by this");

// Where transparent fragments go.
struct TransparentLists {
	device atomic_uint				*heads;
	device TransparentFragment		*fragments;
	device atomic_uint				*counters;
	constant TransparencyUniform	*uniform;
};

constant float TRANSPARENT_DEPTH_STEPS	= 16777215.0;

// Fragments that follow each other this close in depth, in steps, are taken
// as one surface, such as the faces where two parts touch. They are ordered by
// color, so the surface does not speckle.
constant uint TRANSPARENT_DEPTH_TIE		= 16;

// The byte below the depth holds the samples a fragment covers in its low 4
// bits. A line marks itself in the top bit, so the blend can tell lines that
// lie on each other from faces that do, and keeps in the 3 bits below it how
// far apart in depth another line on it may be. A ghost has the lowest of
// those 3 bits and no line bit.
constant uint TRANSPARENT_SAMPLE_BITS	= 0x0Fu;
constant uint TRANSPARENT_FLAG_BITS		= 0xF0u;
constant uint TRANSPARENT_LINE_BIT		= 0x80u;
constant uint TRANSPARENT_GHOST_BITS	= 0x10u;
constant uint TRANSPARENT_LEEWAY_SHIFT	= 4;
constant uint TRANSPARENT_LEEWAY_MAX	= 7;

// The line bits for a line that another line may be this many depth steps
// from and still lie on it. The leeway is kept as a tie times a power of 4, at
// least as much as asked.
static uint lineBits(float leewaySteps)
{
	float	ties	= clamp(leewaySteps / TRANSPARENT_DEPTH_TIE, 1.0, 65536.0);
	uint	power	= min(uint(ceil(log2(ties) * 0.5)), TRANSPARENT_LEEWAY_MAX);

	return TRANSPARENT_LINE_BIT | (power << TRANSPARENT_LEEWAY_SHIFT);
}

// The depth steps another line may be from a line with these bits.
static uint lineLeeway(uint bits)
{
	return TRANSPARENT_DEPTH_TIE << (2 * ((bits >> TRANSPARENT_LEEWAY_SHIFT) & TRANSPARENT_LEEWAY_MAX));
}

// Adds a transparent color at one sample to its pixel's list, with the flag
// bits of a line or a ghost, or 0 for a face. The shader runs once for each
// sample of a face that nothing opaque hides, and those runs get the same
// color and depth, so they share one fragment and each adds its sample to it.
static void addTransparentFragment(TransparentLists lists, float4 color, uint flags, float depth, float2 position,
								   uint sample)
{
	uint2	pixel		= uint2(position);
	uint	headIndex	= pixel.y * lists.uniform->width + pixel.x;
	uint	packed		= pack_float_to_unorm4x8(saturate(color));
	uint	steps		= uint(saturate(depth) * TRANSPARENT_DEPTH_STEPS);
	uint	depthBits	= steps << 8;
	uint	sampleBit	= 1u << sample;
	uint	head		= atomic_load_explicit(&lists.heads[headIndex], memory_order_relaxed);
	uint	mine		= TransparentListEnd;

	// Another sample of the same face may have just put its fragment first.
	// Their depths can round one step apart. A fragment that already has this
	// sample is another face, even one of the same color touching this one.
	for (int attempt = 0; attempt < 16; ++attempt)
	{
		if (head != TransparentListEnd)
		{
			device TransparentFragment	&first		= lists.fragments[head];
			uint						firstDepth	= atomic_load_explicit(&first.depth_mask, memory_order_relaxed);
			uint						firstSteps	= firstDepth >> 8;

			if (	first.color == packed
				&&	(firstDepth & TRANSPARENT_FLAG_BITS) == flags
				&&	(firstDepth & sampleBit) == 0
				&&	max(firstSteps, steps) - min(firstSteps, steps) <= 1)
			{
				atomic_fetch_or_explicit(&first.depth_mask, sampleBit, memory_order_relaxed);
				return;
			}
		}

		if (mine == TransparentListEnd)
		{
			// Neighboring tiles of 8 pixels use different counters.
			uint2	tile	= pixel / 8;
			uint	counter	= (tile.x * 7 + tile.y * 13) % TransparentCounterCount;
			uint	taken	= atomic_fetch_add_explicit(&lists.counters[counter * TransparentCounterStride], 1,
														memory_order_relaxed);

			// Out of room. The renderer reads the counters and makes more for
			// the next frame.
			if (taken >= lists.uniform->slice)
				return;

			mine = counter * lists.uniform->slice + taken;
			lists.fragments[mine].color = packed;
			atomic_store_explicit(&lists.fragments[mine].depth_mask, depthBits | flags | sampleBit,
								  memory_order_relaxed);
		}

		lists.fragments[mine].next = head;

		if (atomic_compare_exchange_weak_explicit(&lists.heads[headIndex], &head, mine,
												  memory_order_relaxed, memory_order_relaxed))
			return;
	}

	// Out of tries, which a compare and exchange may run into for no reason.
	// An exchange cannot fail, so the fragment still goes in at the head.
	lists.fragments[mine].next = atomic_exchange_explicit(&lists.heads[headIndex], mine, memory_order_relaxed);
}

// A face or thin line of a transparent part, with what the lists need too.
struct TransparentVertexOutput {
	float4	position [[position]];
	float4	color;
	float2	tex_coord;
	float3	normal_eye;
	float3	view_eye;
	float3	flake_position;
	float2	clip_zw [[center_perspective]];		// for the depth at the pixel's center
	float4	mark [[flat]];
	float	material [[flat]];
};

vertex TransparentVertexOutput transparentVertexShader(
	VertexInput					in			[[stage_in]],
	device const InstanceInput	*inst		[[buffer(BufferIndexPerInstanceData)]],
	constant VertexUniform&		uni			[[buffer(BufferIndexVertexUniforms)]],
	constant TexturePlaneData&	texGen		[[buffer(BufferIndexTexturePlane)]],
	constant float&				ghost_alpha	[[buffer(BufferIndexGhostAlpha)]],
	uint						iid			[[instance_id]])
{
	VertexOutput			part	= partVertex(in, inst, uni, texGen, ghost_alpha, iid);
	TransparentVertexOutput	out;

	out.position		= part.position;
	out.color			= part.color;
	out.tex_coord		= part.tex_coord;
	out.normal_eye		= part.normal_eye;
	out.view_eye		= part.view_eye;
	out.flake_position	= part.flake_position;
	out.clip_zw			= part.position.zw;
	out.mark			= part.mark;
	out.material		= part.material;

	return out;
}

// A wide line of a transparent part, with its depth for the lists.
struct TransparentLineVertexOutput {
	float4	position [[position]];
	float4	color;
	float2	clip_zw [[center_perspective]];		// for the depth at the pixel's center
	uint	line_flags [[flat]];
};

// How many line widths along a line another line at a corner may reach, where
// the ends of their quads overlap. More than one for corners sharper than
// square.
constant float TRANSPARENT_CORNER_WIDTHS = 2.0;

vertex TransparentLineVertexOutput transparentWideLineVertexShader(
	device const PackedVertex	*verts		[[buffer(BufferIndexInstanceInvariantData)]],
	device const InstanceInput	*inst		[[buffer(BufferIndexPerInstanceData)]],
	constant VertexUniform&		uni			[[buffer(BufferIndexVertexUniforms)]],
	constant float&				ghost_alpha	[[buffer(BufferIndexGhostAlpha)]],
	device const uint			*indices	[[buffer(BufferIndexLineIndices)]],
	constant LineUniform&		line		[[buffer(BufferIndexLineUniforms)]],
	constant FragmentUniform&	lights		[[buffer(BufferIndexLineLights)]],
	uint						vid			[[vertex_id]],
	uint						iid			[[instance_id]])
{
	float						depthAcrossWidth;
	LineVertexOutput			corner	= wideLineVertex(verts, inst, uni, lights, ghost_alpha, indices, line,
														 vid, iid, depthAcrossWidth);
	TransparentLineVertexOutput	out;
	float						leeway	= depthAcrossWidth * TRANSPARENT_CORNER_WIDTHS * TRANSPARENT_DEPTH_STEPS;

	out.position	= corner.position;
	out.color		= corner.color;
	out.clip_zw		= corner.position.zw;
	out.line_flags	= lineBits(leeway);

	return out;
}

// How far a face sorts behind the lines on its edges. More than a tie.
constant float TRANSPARENT_FACE_DEPTH_OFFSET = 2.0 * TRANSPARENT_DEPTH_TIE / TRANSPARENT_DEPTH_STEPS;

// The depth at the pixel's center, from the clip position the rasterizer
// interpolates there. z and w are both perspective-correct, so z / w is what
// [[position]].z is at the center. The runs for the samples of one face then
// get the same depth, wherever the GPU puts their position. Derivatives would
// not do: where an opaque edge culls part of a pixel's quad, they are not
// defined.
static float depthAtPixelCenter(float2 clipZW)
{
	return clipZW.x / clipZW.y;
}

// Puts a transparent face or thin line into the lists instead of blending it.
// It runs per sample, and only where nothing opaque is in front.
[[early_fragment_tests]]
fragment void transparentFragmentShader(
	TransparentVertexOutput			in			[[stage_in]],
	uint							sample		[[sample_id]],
	constant FragmentUniform&		uni			[[buffer(BufferIndexFragmentUniforms)]],
	device atomic_uint				*heads		[[buffer(BufferIndexTransparentHeads), raster_order_group(0)]],
	device TransparentFragment		*fragments	[[buffer(BufferIndexTransparentFragments), raster_order_group(0)]],
	device atomic_uint				*counters	[[buffer(BufferIndexTransparentCounters)]],
	constant TransparencyUniform&	uniform		[[buffer(BufferIndexTransparencyUniforms)]],
	constant uint&					thinLines	[[buffer(BufferIndexTransparentThinLines)]],
	texture2d<float>				tex			[[texture(0)]])
{
	TransparentLists	lists	= { heads, fragments, counters, &uniform };
	float4				color	= partColor(in, uni, tex);
	bool				isLine	= thinLines != 0;
	float				behind	= isLine ? 0.0 : TRANSPARENT_FACE_DEPTH_OFFSET;
	uint				flags	= isLine ? lineBits(0.0) : 0u;		// a thin line gets the least leeway

	addTransparentFragment(lists, color, flags, depthAtPixelCenter(in.clip_zw) + behind, in.position.xy, sample);
}

// Puts a transparent wide line into the lists instead of blending it.
[[early_fragment_tests]]
fragment void transparentWideLineFragmentShader(
	TransparentLineVertexOutput		in			[[stage_in]],
	uint							sample		[[sample_id]],
	device atomic_uint				*heads		[[buffer(BufferIndexTransparentHeads), raster_order_group(0)]],
	device TransparentFragment		*fragments	[[buffer(BufferIndexTransparentFragments), raster_order_group(0)]],
	device atomic_uint				*counters	[[buffer(BufferIndexTransparentCounters)]],
	constant TransparencyUniform&	uniform		[[buffer(BufferIndexTransparencyUniforms)]])
{
	TransparentLists lists = { heads, fragments, counters, &uniform };

	addTransparentFragment(lists, in.color, in.line_flags, depthAtPixelCenter(in.clip_zw), in.position.xy, sample);
}

// Where a ghost's pixel has transparent fragments, puts the ghost's color into
// the list, so the two blend in depth order, and returns no color. Elsewhere
// it returns the color to blend at once. Ghosts never start a list, so every
// ghost in a pixel takes the same way.
static float4 addGhostFragment(TransparentLists lists, float4 color, float depth, float2 position, uint sample)
{
	uint2	pixel	= uint2(position);
	uint	head	= atomic_load_explicit(&lists.heads[pixel.y * lists.uniform->width + pixel.x],
										   memory_order_relaxed);

	if (head == TransparentListEnd)
		return color;

	addTransparentFragment(lists, color, TRANSPARENT_GHOST_BITS, depth, position, sample);

	return float4(0.0);
}

// The ghosts' depth prepass. It draws no color, and runs once for a pixel,
// not for each sample.
fragment void ghostPrepassFragmentShader()
{
}

// Blends a ghost's face or thin line in a frame with lists.
[[early_fragment_tests]]
fragment float4 ghostFragmentShader(
	TransparentVertexOutput			in			[[stage_in]],
	uint							sample		[[sample_id]],
	constant FragmentUniform&		uni			[[buffer(BufferIndexFragmentUniforms)]],
	device atomic_uint				*heads		[[buffer(BufferIndexTransparentHeads), raster_order_group(0)]],
	device TransparentFragment		*fragments	[[buffer(BufferIndexTransparentFragments), raster_order_group(0)]],
	device atomic_uint				*counters	[[buffer(BufferIndexTransparentCounters)]],
	constant TransparencyUniform&	uniform		[[buffer(BufferIndexTransparencyUniforms)]],
	texture2d<float>				tex			[[texture(0)]])
{
	TransparentLists	lists	= { heads, fragments, counters, &uniform };
	float4				color	= partColor(in, uni, tex);

	return addGhostFragment(lists, color, depthAtPixelCenter(in.clip_zw), in.position.xy, sample);
}

// Blends a ghost's wide line in a frame with lists, as the shader above
// blends its faces.
[[early_fragment_tests]]
fragment float4 ghostWideLineFragmentShader(
	TransparentLineVertexOutput		in			[[stage_in]],
	uint							sample		[[sample_id]],
	device atomic_uint				*heads		[[buffer(BufferIndexTransparentHeads), raster_order_group(0)]],
	device TransparentFragment		*fragments	[[buffer(BufferIndexTransparentFragments), raster_order_group(0)]],
	device atomic_uint				*counters	[[buffer(BufferIndexTransparentCounters)]],
	constant TransparencyUniform&	uniform		[[buffer(BufferIndexTransparencyUniforms)]])
{
	TransparentLists lists = { heads, fragments, counters, &uniform };

	return addGhostFragment(lists, in.color, depthAtPixelCenter(in.clip_zw), in.position.xy, sample);
}

// Empties the lists of the pixels in one tile, in the render pass before the
// transparent parts are drawn. A tile's later fragments come after it. In a
// tile dispatch the grid position is the pixel in the render target.
kernel void clearTransparentLists(
	ushort2							position	[[thread_position_in_grid]],
	device uint						*heads		[[buffer(BufferIndexTransparentHeads)]],
	constant TransparencyUniform&	uniform		[[buffer(BufferIndexTransparencyUniforms)]])
{
	if (position.x < uniform.width && position.y < uniform.height)
		heads[position.y * uniform.width + position.x] = TransparentListEnd;
}

struct ResolveVertexOutput {
	float4	position [[position]];
};

// A triangle over the whole surface.
vertex ResolveVertexOutput transparencyResolveVertexShader(uint vid [[vertex_id]])
{
	ResolveVertexOutput	out;
	float2				corner	= float2((vid << 1) & 2, vid & 2);

	out.position = float4(corner * 2.0 - 1.0, 0.0, 1.0);

	return out;
}

// The most fragments a sample sorts by depth, and fewer for the fast blend.
// They stay in registers. The ones behind them are blended as one layer of
// their average color.
constant uint TRANSPARENT_SORTED_MAX	= 16;
constant uint TRANSPARENT_SORTED_FAST	= 4;
// The hues a sample keeps apart, one in each component of a float4. Layers
// of further hues go in depth order.
constant uint TRANSPARENT_HUE_MAX		= 4;
// Marks a free place among the sorted fragments. A depth and line bits
// without the samples are never this.
constant uint TRANSPARENT_SORTED_FREE	= 0xFFFFFFFFu;
// A list is not followed further, so a broken one cannot hang the GPU.
constant uint TRANSPARENT_LIST_MAX		= 4096;
// The lines last blended that a line is checked against, to blend a line
// lying on one of them only once.
constant uint TRANSPARENT_RECENT_LINES	= 4;

// Whether fragment a goes before fragment b: nearer, or as near and of a
// smaller color. x is the depth, y the color.
static bool isBefore(uint2 a, uint2 b)
{
	return a.x < b.x || (a.x == b.x && a.y < b.y);
}

// Whether two sorted fragments are lines of one color that lie on each other:
// no further apart in depth than the leeway of either.
static bool isSameLine(uint2 a, uint2 b)
{
	uint aDepth = a.x >> 8;
	uint bDepth = b.x >> 8;

	return (	a.y == b.y
			&&	(a.x & b.x & TRANSPARENT_LINE_BIT) != 0
			&&	max(aDepth, bDepth) - min(aDepth, bDepth) <= max(lineLeeway(a.x), lineLeeway(b.x)));
}

// Whether a color is a gray, such as trans-clear, which has no hue.
static bool isGray(float3 c)
{
	return all(abs(c - c.gbr) <= 1.0 / 255.0);
}

// Half a step of a color rounded to 8 bits.
constant float TRANSPARENT_COLOR_ROUNDING = 0.5 / 255.0;

// Whether b is a scaled up to s, cut off at full brightness. The scale comes
// from the channel where a is brightest and b is not cut off. A cut-off
// channel of b only has to be at least as bright as the scale makes it. With
// no such channel, as for two lit yellows (1, 1, 0), both must be cut off in
// the same channels and dark in the others.
static bool isScaledColor(float3 a, float3 b)
{
	float3	known	= select(float3(0.0), a, b < 1.0);
	float	base	= max3(known.r, known.g, known.b);

	if (base == 0.0)
		return all(select(b <= TRANSPARENT_COLOR_ROUNDING, a >= 1.0, b >= 1.0));

	float	target	= known.r == base ? b.r : known.g == base ? b.g : b.b;
	float	s		= target / base;
	float	spread	= 1.0 / base + 1.0 / max(target, TRANSPARENT_COLOR_ROUNDING);	// how rounding moves s
	float3	tie		= TRANSPARENT_COLOR_ROUNDING * (1.0 + s + s * a * spread);
	float3	scaled	= s * a;

	return all(select(abs(min(scaled, 1.0) - b) <= tie, scaled >= 1.0 - tie, b >= 1.0));
}

// Whether two colors have one hue: each pair of their channels is in the same
// proportion. A channel at full brightness may have been cut off, so a pair
// with one is left out. When that leaves no pair, one color must be the other
// scaled. Rounding a color to 8 bits moves a proportion by up to the tie.
static bool isSameHue(float3 a, float3 b)
{
	float3	cross	= a * b.gbr - a.gbr * b;
	float3	tie		= TRANSPARENT_COLOR_ROUNDING * (a + a.gbr + b + b.gbr + 2.0 * TRANSPARENT_COLOR_ROUNDING);
	float3	top		= max(max(a, b), max(a.gbr, b.gbr));
	float3	miss	= select(float3(0.0), abs(cross) - tie, top < 1.0);

	if (any(top < 1.0))
		return all(miss <= 0.0);

	return isScaledColor(a, b) || isScaledColor(b, a);
}

// Blends the transparent fragments over one sample onto what is drawn there,
// as a premultiplied color. A channel stands for a band of colors, and plastic
// lets some of the band through and stops the rest. So in each channel the
// layers blend front to back, but where their hues differ, the one with less
// of the channel goes first: what it stops cannot come back, and red behind
// blue looks dark. Layers of one hue blend as plain blending does. It runs per
// sample, so a sample a fragment does not cover keeps what is drawn there.
// Lines that lie on each other count once. A ghost blends in depth order with
// every layer. It sorts SortedMax fragments in registers; the ones behind them
// blend as one layer of their average color.
template <uint SortedMax>
static float4 resolveTransparentSample(uint2							pixel,
									   uint								sampleBit,
									   device atomic_uint				*heads,
									   device TransparentFragment		*fragments,
									   constant TransparencyUniform&	uniform)
{
	// The layers a sample blends: the sorted fragments and the one behind them.
	constexpr uint LayerMax = SortedMax + 1;

	uint index = atomic_load_explicit(&heads[pixel.y * uniform.width + pixel.x], memory_order_relaxed);

	if (index == TransparentListEnd)
		return float4(0.0);

	// The nearest fragments, nearest first, and free places after them. x is
	// the depth, y the color.
	uint2	sorted[SortedMax];

	// The layer behind them: the colors times their alphas with the alphas in
	// w, and how much light gets through it.
	float4	far			= float4(0.0);
	float	farLight	= 1.0;

	for (uint i = 0; i < SortedMax; ++i)
		sorted[i] = uint2(TRANSPARENT_SORTED_FREE, 0);

	for (uint visited = 0; index != TransparentListEnd && visited < TRANSPARENT_LIST_MAX; ++visited)
	{
		uint2 entry = uint2(atomic_load_explicit(&fragments[index].depth_mask, memory_order_relaxed),
							fragments[index].color);

		index = fragments[index].next;

		if ((entry.x & sampleBit) == 0)
			continue;

		entry.x &= ~TRANSPARENT_SAMPLE_BITS;

		// The fragment takes its place and the ones behind it move back one.
		// Every place is visited, so the array stays in registers.
		#pragma unroll
		for (uint i = 0; i < SortedMax; ++i)
		{
			bool	inFront	= sorted[i].x == TRANSPARENT_SORTED_FREE || isBefore(entry, sorted[i]);
			uint2	kept	= inFront ? entry : sorted[i];

			entry		= inFront ? sorted[i] : entry;
			sorted[i]	= kept;
		}

		// The one pushed off the end goes behind.
		if (entry.x != TRANSPARENT_SORTED_FREE)
		{
			float4 farColor = unpack_unorm4x8_to_float(entry.y);

			far			+= float4(farColor.rgb * farColor.a, farColor.a);
			farLight	*= 1.0 - farColor.a;
		}
	}

	// Fragments within a tie of the first one of their run are one surface, and
	// go by color. A run spans no more than a tie, so a chain of close surfaces
	// does not become one. Which run each is in is worked out from the depths
	// first, so the order does not depend on the order the fragments came in.
	uint run[SortedMax];
	uint runDepth = sorted[0].x >> 8;

	run[0] = 0;

	#pragma unroll
	for (uint i = 1; i < SortedMax; ++i)
	{
		uint	depth	= sorted[i].x >> 8;
		bool	tied	= (	sorted[i].x != TRANSPARENT_SORTED_FREE
						 &&	depth - runDepth <= TRANSPARENT_DEPTH_TIE);

		run[i]		= tied ? run[i - 1] : run[i - 1] + 1;
		runDepth	= tied ? runDepth : depth;
	}

	for (uint pass = 1; pass < SortedMax; ++pass)
	{
		bool swapped = false;

		#pragma unroll
		for (uint i = 1; i < SortedMax; ++i)
		{
			if (run[i] == run[i - 1] && sorted[i].y < sorted[i - 1].y)
			{
				uint2 later = sorted[i];

				sorted[i]		= sorted[i - 1];
				sorted[i - 1]	= later;
				swapped			= true;
			}
		}

		if (swapped == false)
			break;
	}

	uint2	recentLines[TRANSPARENT_RECENT_LINES];
	uint	inPlace	= 0;				// a bit for each layer that keeps its place in depth
	uint	ghosts	= 0;				// a bit for each ghost's layer
	float4	surface	= float4(0.0);		// an opaque face that hides the layers behind it

	for (uint k = 0; k < TRANSPARENT_RECENT_LINES; ++k)
		recentLines[k] = uint2(0);

	// A fragment that does not blend loses its color, which has an alpha of 0.
	#pragma unroll
	for (uint i = 0; i < SortedMax; ++i)
	{
		if (sorted[i].x == TRANSPARENT_SORTED_FREE)
			break;

		if (surface.a > 0.0)
		{
			sorted[i].y = 0;
			continue;
		}

		// A line on a nearer line of the same color, such as where the ends
		// of two wide lines overlap at a corner, is blended once, as the depth
		// test does for opaque lines. It is checked against the lines last
		// blended, so faces between them do not matter. Faces never match.
		if ((sorted[i].x & TRANSPARENT_LINE_BIT) != 0)
		{
			bool repeated = false;

			#pragma unroll
			for (uint k = 0; k < TRANSPARENT_RECENT_LINES; ++k)
				repeated = repeated || isSameLine(sorted[i], recentLines[k]);

			if (repeated)
			{
				sorted[i].y = 0;
				continue;
			}

			#pragma unroll
			for (uint k = TRANSPARENT_RECENT_LINES - 1; k > 0; --k)
				recentLines[k] = recentLines[k - 1];

			// A line keeps its place: it is drawn on the faces and is not
			// plastic of its own.
			recentLines[0]	= sorted[i];
			inPlace			|= 1u << i;
		}
		else if ((sorted[i].x & TRANSPARENT_FLAG_BITS) == TRANSPARENT_GHOST_BITS)
		{
			ghosts |= 1u << i;
		}

		// An opaque face, such as one of a part that is also transparent,
		// blends last, as what is drawn behind the layers does.
		float4 fragmentColor = unpack_unorm4x8_to_float(sorted[i].y);

		if (fragmentColor.a == 1.0)
		{
			surface		= fragmentColor;
			sorted[i].y	= 0;
		}
	}

	float4 layers[LayerMax];

	#pragma unroll
	for (uint i = 0; i < SortedMax; ++i)
		layers[i] = unpack_unorm4x8_to_float(sorted[i].y);

	layers[SortedMax] = float4(0.0);

	if (far.w > 0.0 && surface.a == 0.0)
	{
		float4 farLayer = float4(far.rgb / far.w, 1.0 - farLight);

		if (farLayer.a == 1.0)
		{
			surface = farLayer;
		}
		else
		{
			// An average has no one hue, so it keeps its place.
			layers[SortedMax]	= farLayer;
			inPlace							|= 1u << SortedMax;
		}
	}

	// Each layer's hue, as a number from 1. A layer is compared only with the
	// first layer of each hue found so far. 0 is for a layer that goes in
	// depth order with every layer: a gray, a ghost, which is not plastic, the
	// average behind the sorted ones, or one past the last hue kept. Lines get
	// a hue below. For each hue, its brightest value in each channel.
	uint	hue[LayerMax];
	float3	hueColors[TRANSPARENT_HUE_MAX];
	float3	hueTop[TRANSPARENT_HUE_MAX];
	uint	hueCount	= 0;

	#pragma unroll
	for (uint h = 0; h < TRANSPARENT_HUE_MAX; ++h)
	{
		hueColors[h]	= float3(0.0);
		hueTop[h]		= float3(0.0);
	}

	#pragma unroll
	for (uint k = 0; k < LayerMax; ++k)
	{
		hue[k] = 0;

		if (	layers[k].a == 0.0
			||	(((inPlace | ghosts) >> k) & 1u) != 0
			||	isGray(layers[k].rgb))
			continue;

		#pragma unroll
		for (uint h = 0; h < TRANSPARENT_HUE_MAX; ++h)
		{
			if (hue[k] == 0 && h < hueCount && isSameHue(hueColors[h], layers[k].rgb))
				hue[k] = h + 1;
		}

		if (hue[k] == 0 && hueCount < TRANSPARENT_HUE_MAX)
		{
			#pragma unroll
			for (uint h = 0; h < TRANSPARENT_HUE_MAX; ++h)
			{
				if (h == hueCount)
					hueColors[h] = layers[k].rgb;
			}

			hue[k] = ++hueCount;
		}

		#pragma unroll
		for (uint h = 0; h < TRANSPARENT_HUE_MAX; ++h)
		{
			if (hue[k] == h + 1)
				hueTop[h] = max(hueTop[h], layers[k].rgb);
		}
	}

	// A line takes the hue of the face behind it, which it is drawn on, so it
	// moves with that face. Behind a gray or a ghost it stays at 0.
	uint below = 0;		// the hue of the nearest face behind

	#pragma unroll
	for (int k = SortedMax - 1; k >= 0; --k)
	{
		if (layers[k].a == 0.0)
			continue;

		if (((inPlace >> k) & 1u) != 0)
			hue[k] = below;
		else
			below = hue[k];
	}

	// The layers of hue 0 split the sample into stretches, and a hue goes
	// before another only within its stretch. Otherwise a hue could jump over
	// a layer that stays in place, and the orders would go round in a circle.
	float3	color			= float3(0.0);
	float	light			= 1.0;			// how much of what is behind gets through
	float	stretchLight	= 1.0;			// the same for the layers before this stretch
	float4	nearLight		= float4(1.0);	// the same for the nearer layers of each hue in it
	float4	wholeLight		= float4(1.0);	// the same for all the layers of each hue in it
	bool	newStretch		= true;

	// Each layer adds its color by its alpha, less what the layers that go
	// before it in that channel stop. Layers of its hue, and those of hue 0,
	// go before it when nearer. In its stretch, another hue goes before it,
	// all of its layers there together, when that hue's brightest value in
	// the channel is smaller. With one hue, that is plain blending.
	#pragma unroll
	for (uint k = 0; k < LayerMax; ++k)
	{
		if (layers[k].a == 0.0)
			continue;

		bool4	mine	= uint4(1, 2, 3, 4) == hue[k];
		float3	passed	= float3(light);

		// At the start of a stretch, look ahead to its end for the light of
		// each hue in it.
		if (newStretch && hue[k] != 0)
		{
			bool open = true;

			wholeLight = float4(1.0);
			newStretch = false;

			#pragma unroll
			for (uint j = k; j < LayerMax; ++j)
			{
				if (open && layers[j].a > 0.0)
				{
					open		= hue[j] != 0;
					wholeLight	= select(wholeLight, wholeLight * (1.0 - layers[j].a), uint4(1, 2, 3, 4) == hue[j]);
				}
			}
		}

		if (hue[k] != 0)
		{
			float3 top = float3(0.0);		// this layer's hue's brightest values

			#pragma unroll
			for (uint h = 0; h < TRANSPARENT_HUE_MAX; ++h)
			{
				if (hue[k] == h + 1)
					top = hueTop[h];
			}

			passed = float3(stretchLight * dot(select(float4(0.0), nearLight, mine), float4(1.0)));

			#pragma unroll
			for (uint h = 0; h < TRANSPARENT_HUE_MAX; ++h)
			{
				if (hue[k] == h + 1)
					continue;

				// A tie goes to the hue found first.
				bool3 first = h + 1 < hue[k] ? hueTop[h] <= top : hueTop[h] < top;

				passed *= select(float3(1.0), float3(wholeLight[h]), first);
			}
		}

		color += layers[k].a * layers[k].rgb * passed;
		light *= 1.0 - layers[k].a;

		if (hue[k] == 0)
		{
			stretchLight	= light;
			nearLight		= float4(1.0);
			newStretch		= true;
		}
		else
		{
			nearLight = select(nearLight, nearLight * (1.0 - layers[k].a), mine);
		}
	}

	color += light * surface.a * surface.rgb;
	light *= 1.0 - surface.a;

	return float4(color, 1.0 - light);
}

fragment float4 transparencyResolveFragmentShader(
	ResolveVertexOutput				in			[[stage_in]],
	uint							sample		[[sample_id]],
	device atomic_uint				*heads		[[buffer(BufferIndexTransparentHeads), raster_order_group(0)]],
	device TransparentFragment		*fragments	[[buffer(BufferIndexTransparentFragments), raster_order_group(0)]],
	constant TransparencyUniform&	uniform		[[buffer(BufferIndexTransparencyUniforms)]])
{
	return resolveTransparentSample<TRANSPARENT_SORTED_MAX>(uint2(in.position.xy), 1u << sample, heads, fragments,
															 uniform);
}

// The same with fewer fragments sorted, for frames drawn while the camera
// moves. It costs about half as much, and looks the same where a sample has no
// more layers than it sorts.
fragment float4 transparencyResolveFastFragmentShader(
	ResolveVertexOutput				in			[[stage_in]],
	uint							sample		[[sample_id]],
	device atomic_uint				*heads		[[buffer(BufferIndexTransparentHeads), raster_order_group(0)]],
	device TransparentFragment		*fragments	[[buffer(BufferIndexTransparentFragments), raster_order_group(0)]],
	constant TransparencyUniform&	uniform		[[buffer(BufferIndexTransparencyUniforms)]])
{
	return resolveTransparentSample<TRANSPARENT_SORTED_FAST>(uint2(in.position.xy), 1u << sample, heads, fragments,
															  uniform);
}


// MARK: - Drag Handle -


struct DragHandleVertexOutput {
	float4	position [[position]];
	float3	normal;
};

vertex DragHandleVertexOutput vertexDragHandle(const device float3 *vertices [[buffer(0)]],
											   constant InstanceInput *inst [[buffer(BufferIndexPerInstanceData)]],
											   constant VertexUniform& uni [[buffer(BufferIndexVertexUniforms)]],
											   unsigned int vid [[vertex_id]],
											   uint iid [[instance_id]])
{
	DragHandleVertexOutput out;

	float4 position = float4(vertices[vid], 1.0);
	float4 pos_obj;
	pos_obj.x = dot(position, inst[iid].transform_x);
	pos_obj.y = dot(position, inst[iid].transform_y);
	pos_obj.z = dot(position, inst[iid].transform_z);
	pos_obj.w = dot(position, inst[iid].transform_w);

	float4 eye_pos = uni.model_view_matrix * pos_obj;
	out.position = uni.projection_matrix * eye_pos;
	out.normal = normalize((uni.model_view_matrix * float4(vertices[vid], 0.0)).xyz);
	return out;
}

fragment float4 fragmentDragHandle(const DragHandleVertexOutput in [[stage_in]],
								   constant float4 &color [[buffer(0)]]) {
	return color;
}


// MARK: - Marquee selection box -


struct VertexOut2D {
	float4 position [[position]];
};

vertex VertexOut2D vertex_shader_2D(const device float2 *in [[buffer(0)]],
									constant float2 &viewportSize [[buffer(1)]],
									unsigned int vid [[vertex_id]]) {
	VertexOut2D out;
	out.position = float4(in[vid] / (viewportSize * 0.5) - 1.0, 0.0, 1.0);
	return out;
}


fragment float4 fragment_shader_2D() {
	return float4(0.0, 1.0, 0.5, 0.5);
}


// MARK: - Reference pictures -


struct ReferencePictureOut {
	float4	position [[position]];
	float2	uv;
};

// A corner of a reference picture, placed halfway into the depth range so the
// near and far planes never cut it.
vertex ReferencePictureOut referencePictureVertexShader(
	constant ReferencePictureVertex	*corners	[[buffer(BufferIndexReferencePicture)]],
	constant VertexUniform			&uniform	[[buffer(BufferIndexVertexUniforms)]],
	uint							vid			[[vertex_id]])
{
	ReferencePictureOut out;

	out.position	= uniform.projection_matrix * (uniform.model_view_matrix * corners[vid].position);
	out.position.z	= 0.5 * out.position.w;
	out.uv			= corners[vid].uv;
	return out;
}

// The picture, or only its lines: as strong as each pixel differs from the
// paper.
fragment float4 referencePictureFragmentShader(
	ReferencePictureOut					in		[[stage_in]],
	texture2d<float>					picture	[[texture(0)]],
	constant ReferencePictureUniform	&uniform [[buffer(BufferIndexReferencePicture)]])
{
	constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);

	float4 color = picture.sample(smooth, in.uv);

	if (uniform.lines_only != 0) {
		float ink = saturate((distance(color.rgb, uniform.paper_color) - 0.16) / 0.47);

		return float4(uniform.line_color, ink * color.a * uniform.opacity);
	}
	return float4(color.rgb, color.a * uniform.opacity);
}


// MARK: - Highlights -


// The mask value where no part is. A mask holds the depth of the nearest
// highlighted surface at each pixel of the area. Where that part's band is an
// alert it holds -1 minus the depth instead, below zero, so the band can tell.
constant float HIGHLIGHT_NONE	= 2.0;

// The distance used past the reach.
constant float HIGHLIGHT_FAR	= 1000.0;

// Depths no farther apart than this are of one surface, in two masks.
constant float HIGHLIGHT_SAME_DEPTH	= 1e-6;

struct HighlightMaskOutput {
	float4	position [[position]];
};

// A vertex of a highlighted part, placed on the area its mask covers.
vertex HighlightMaskOutput highlightMaskVertexShader(
	VertexInput					in		[[stage_in]],
	device const InstanceInput	*inst	[[buffer(BufferIndexPerInstanceData)]],
	constant VertexUniform&		uni		[[buffer(BufferIndexVertexUniforms)]])
{
	HighlightMaskOutput out;

	out.position = clipPosition(in.position, inst[0], uni);

	return out;
}

// The depth of a highlighted surface, as the mask holds it. The depth test
// keeps the nearest.
fragment float highlightMaskFragmentShader(
	HighlightMaskOutput	in		[[stage_in]],
	constant int&		alert	[[buffer(BufferIndexHighlightAlert)]])
{
	return alert ? -1.0 - in.position.z : in.position.z;
}

// The arguments of the band's draw, as MTLDrawPrimitivesIndirectArguments
// lays them out: a quad for each tile with band in it.
struct HighlightBandDraw {
	uint		vertexCount;
	atomic_uint	instanceCount;
	uint		vertexStart;
	uint		baseInstance;
};

// The arguments of the search's dispatch, as
// MTLDispatchThreadgroupsIndirectArguments lays them out: a group for each
// tile to search.
struct HighlightSearch {
	atomic_uint	groups;
	uint		rows;
	uint		layers;
};

// Starts the band's draw and the search with no tiles.
kernel void highlightResetKernel(
	device HighlightBandDraw	*draw	[[buffer(BufferIndexHighlightDraw)]],
	device HighlightSearch		*search	[[buffer(BufferIndexHighlightSearch)]])
{
	draw->vertexCount	= 4;
	draw->vertexStart	= 0;
	draw->baseInstance	= 0;
	atomic_store_explicit(&draw->instanceCount, 0, memory_order_relaxed);

	search->rows	= 1;
	search->layers	= 1;
	atomic_store_explicit(&search->groups, 0, memory_order_relaxed);
}

// What a tile of the area holds, one bit each: pixels of the primary part, and
// pixels outside it, then the same for the secondary and the tertiary part. A
// highlight no part has is outside everywhere.
constant uint HIGHLIGHT_PRIMARY_IN		= 1;
constant uint HIGHLIGHT_PRIMARY_OUT		= 2;
constant uint HIGHLIGHT_SECONDARY_IN	= 4;
constant uint HIGHLIGHT_SECONDARY_OUT	= 8;
constant uint HIGHLIGHT_TERTIARY_IN		= 16;
constant uint HIGHLIGHT_TERTIARY_OUT	= 32;

// What each tile of the area holds, so the nearest pixels are looked for only
// where a band can be.
kernel void highlightClassifyKernel(
	texture2d<float, access::read>	primary		[[texture(0)]],
	texture2d<float, access::read>	secondary	[[texture(1)]],
	texture2d<float, access::read>	tertiary	[[texture(2)]],
	constant HighlightUniform&		uni			[[buffer(BufferIndexHighlightUniforms)]],
	device uint						*classes	[[buffer(BufferIndexHighlightClasses)]],
	uint2							tile		[[threadgroup_position_in_grid]],
	uint2							grid		[[threadgroups_per_grid]],
	uint2							at			[[thread_position_in_grid]],
	uint							index		[[thread_index_in_threadgroup]])
{
	threadgroup bool	held[6];

	if (index < 6) {
		held[index] = false;
	}
	threadgroup_barrier(mem_flags::mem_threadgroup);

	if (at.x < uint(uni.size.x) && at.y < uint(uni.size.y)) {
		held[(uni.has[0] && primary.read(at).r < HIGHLIGHT_NONE) ? 0 : 1] = true;
		held[(uni.has[1] && secondary.read(at).r < HIGHLIGHT_NONE) ? 2 : 3] = true;
		held[(uni.has[2] && tertiary.read(at).r < HIGHLIGHT_NONE) ? 4 : 5] = true;
	}
	threadgroup_barrier(mem_flags::mem_threadgroup);

	if (index == 0) {
		classes[tile.y * grid.x + tile.x] = (held[0] ? HIGHLIGHT_PRIMARY_IN : 0)
										  | (held[1] ? HIGHLIGHT_PRIMARY_OUT : 0)
										  | (held[2] ? HIGHLIGHT_SECONDARY_IN : 0)
										  | (held[3] ? HIGHLIGHT_SECONDARY_OUT : 0)
										  | (held[4] ? HIGHLIGHT_TERTIARY_IN : 0)
										  | (held[5] ? HIGHLIGHT_TERTIARY_OUT : 0);
	}
}

// The bands a tile to search can have, one bit each.
constant uint HIGHLIGHT_LOOK_PRIMARY	= 1;
constant uint HIGHLIGHT_LOOK_SECONDARY	= 2;
constant uint HIGHLIGHT_LOOK_TERTIARY	= 4;

// Lists the tiles where a band can be, each with the bands it can have, so
// only those are searched. A tile can have a part's band when it has pixels
// outside the part, and it or a tile next to it has pixels of the part. The
// reach is less than a tile, so no other tile can hold the nearest pixel. A
// tile inside a primary part has the secondary band only when that crosses it.
kernel void highlightSelectKernel(
	constant HighlightUniform&	uni			[[buffer(BufferIndexHighlightUniforms)]],
	device const uint			*classes	[[buffer(BufferIndexHighlightClasses)]],
	device HighlightSearch		*search		[[buffer(BufferIndexHighlightSearch)]],
	device packed_ushort3		*tiles		[[buffer(BufferIndexHighlightSearchTiles)]],
	uint2						tile		[[thread_position_in_grid]])
{
	uint2 grid = (uint2(uni.size) + HighlightTileSide - 1) / HighlightTileSide;

	// The groups of threads can reach past the last tiles.
	if (tile.x >= grid.x || tile.y >= grid.y) {
		return;
	}
	uint own	= classes[tile.y * grid.x + tile.x];
	uint around	= 0;
	uint look	= 0;

	for (int y = max(int(tile.y) - 1, 0); y <= min(int(tile.y) + 1, int(grid.y) - 1); y++) {
		for (int x = max(int(tile.x) - 1, 0); x <= min(int(tile.x) + 1, int(grid.x) - 1); x++) {
			around |= classes[y * grid.x + x];
		}
	}
	if ((own & HIGHLIGHT_PRIMARY_OUT) && (around & HIGHLIGHT_PRIMARY_IN)) {
		look |= HIGHLIGHT_LOOK_PRIMARY;
	}
	if ((uni.crosses || (own & HIGHLIGHT_PRIMARY_OUT)) && (own & HIGHLIGHT_SECONDARY_OUT)
		&& (around & HIGHLIGHT_SECONDARY_IN)) {
		look |= HIGHLIGHT_LOOK_SECONDARY;
	}
	if ((own & HIGHLIGHT_PRIMARY_OUT) && (own & HIGHLIGHT_SECONDARY_OUT) && (own & HIGHLIGHT_TERTIARY_OUT)
		&& (around & HIGHLIGHT_TERTIARY_IN)) {
		look |= HIGHLIGHT_LOOK_TERTIARY;
	}
	if (look != 0) {
		uint place = atomic_fetch_add_explicit(&search->groups, 1, memory_order_relaxed);

		tiles[place] = packed_ushort3(ushort3(tile.x, tile.y, look));
	}
}

// The side of what a tile reads of the masks: itself and the reach on every side.
constant int HIGHLIGHT_SPAN = HighlightTileSide + 2 * HighlightReachMost;

// The step where a row has no pixel of the part within the reach.
constant char HIGHLIGHT_NO_STEP = 127;

// For each pixel of a tile to search, and each highlight: how far the nearest
// pixel of the part is, and that pixel's depth. Which pixels around the tile
// are of a part is read once into the threadgroup. The step to each row's
// nearest pixel comes first, then the nearest of those over the rows above and
// below, which gives the exact distance within the reach. A tile with band in
// it goes on the list the band is drawn from.
//
// Depths would take more threadgroup memory than some GPUs have, so only the
// nearest pixel's is read.
kernel void highlightNearestKernel(
	texture2d<float, access::read>	primary		[[texture(0)]],
	texture2d<float, access::read>	secondary	[[texture(1)]],
	texture2d<float, access::write>	nearest		[[texture(2)]],
	texture2d<float, access::read>	tertiary	[[texture(3)]],
	texture2d<float, access::write>	nearestMore	[[texture(4)]],
	constant HighlightUniform&		uni			[[buffer(BufferIndexHighlightUniforms)]],
	device HighlightBandDraw		*draw		[[buffer(BufferIndexHighlightDraw)]],
	device uint2					*tiles		[[buffer(BufferIndexHighlightTiles)]],
	device const packed_ushort3		*searched	[[buffer(BufferIndexHighlightSearchTiles)]],
	uint2							group		[[threadgroup_position_in_grid]],
	uint2							local		[[thread_position_in_threadgroup]],
	uint							index		[[thread_index_in_threadgroup]])
{
	threadgroup uchar	parts[HIGHLIGHT_SPAN][HIGHLIGHT_SPAN];			// the HIGHLIGHT_LOOK bits of the parts there
	threadgroup char	steps[3][HIGHLIGHT_SPAN][HighlightTileSide];	// to each row's nearest pixel
	threadgroup bool	banded;

	uint3	entry	= uint3(ushort3(searched[group.x]));
	uint2	tile	= entry.xy;
	uint	look	= entry.z;
	int		reach	= uni.reach;
	int		span	= HighlightTileSide + 2 * reach;
	int2	corner	= int2(tile) * HighlightTileSide - reach;
	uint	threads	= HighlightTileSide * HighlightTileSide;

	if (index == 0) {
		banded = false;
	}
	for (uint cell = index; cell < uint(span * span); cell += threads) {
		int2	at		= corner + int2(cell % span, cell / span);
		uint	here	= 0;

		if (at.x >= 0 && at.y >= 0 && at.x < uni.size.x && at.y < uni.size.y) {
			if ((look & HIGHLIGHT_LOOK_PRIMARY) && primary.read(uint2(at)).r < HIGHLIGHT_NONE) {
				here |= HIGHLIGHT_LOOK_PRIMARY;
			}
			if ((look & HIGHLIGHT_LOOK_SECONDARY) && secondary.read(uint2(at)).r < HIGHLIGHT_NONE) {
				here |= HIGHLIGHT_LOOK_SECONDARY;
			}
			if ((look & HIGHLIGHT_LOOK_TERTIARY) && tertiary.read(uint2(at)).r < HIGHLIGHT_NONE) {
				here |= HIGHLIGHT_LOOK_TERTIARY;
			}
		}
		parts[cell / span][cell % span] = uchar(here);
	}
	threadgroup_barrier(mem_flags::mem_threadgroup);

	// A level's HIGHLIGHT_LOOK bit is 1 << level.
	for (uint cell = index; cell < uint(span * HighlightTileSide); cell += threads) {
		int	row		= cell / HighlightTileSide;
		int	column	= cell % HighlightTileSide;

		for (int level = 0; level < 3; level++) {
			uint	bit		= 1u << level;
			int		least	= reach + 1;
			char	nearby	= HIGHLIGHT_NO_STEP;

			if ((look & bit) == 0) {
				continue;
			}
			for (int step = -reach; step <= reach; step++) {
				if (abs(step) < least && (parts[row][reach + column + step] & bit)) {
					least	= abs(step);
					nearby	= char(step);
				}
			}
			steps[level][row][column] = nearby;
		}
	}
	threadgroup_barrier(mem_flags::mem_threadgroup);

	int2	at		= int2(tile) * HighlightTileSide + int2(local);
	float3	square	= float3(HIGHLIGHT_FAR * HIGHLIGHT_FAR);
	float3	depth	= float3(HIGHLIGHT_NONE);

	for (int level = 0; level < 3; level++) {
		int		least	= INT_MAX;
		int2	offset	= int2(0);		// to the nearest pixel

		if ((look & (1u << level)) == 0) {
			continue;
		}
		for (int down = -reach; down <= reach; down++) {
			int step = steps[level][reach + int(local.y) + down][local.x];

			if (step != HIGHLIGHT_NO_STEP && step * step + down * down < least) {
				least	= step * step + down * down;
				offset	= int2(step, down);
			}
		}
		if (least < INT_MAX) {
			uint2 from = uint2(at + offset);

			square[level]	= float(least);
			depth[level]	= (level == 0) ? primary.read(from).r
							: (level == 1) ? secondary.read(from).r
							: tertiary.read(from).r;
		}
	}
	float3 away = sqrt(square);

	if (at.x < uni.size.x && at.y < uni.size.y) {
		// Without their bands here, the primary and secondary parts still
		// keep the bands below theirs off themselves.
		if ((look & HIGHLIGHT_LOOK_PRIMARY) == 0 && uni.has[0] && primary.read(uint2(at)).r < HIGHLIGHT_NONE) {
			away.x = 0.0;
		}
		if ((look & HIGHLIGHT_LOOK_SECONDARY) == 0 && uni.has[1] && secondary.read(uint2(at)).r < HIGHLIGHT_NONE) {
			away.y = 0.0;
		}
		nearest.write(float4(away.x, depth.x, away.y, depth.y), uint2(at));
		nearestMore.write(float4(away.z, depth.z, 0.0, 0.0), uint2(at));

		// Any band at all, whatever hides it.
		if ((away.x > 0.5 && away.x <= uni.radius[0] + 0.5)
			|| (away.y > 0.5 && away.y <= uni.radius[1] + 0.5 && (uni.crosses || away.x > 0.5))
			|| (away.z > 0.5 && away.z <= uni.radius[2] + 0.5 && away.x > 0.5 && away.y > 0.5)) {
			banded = true;
		}
	}
	threadgroup_barrier(mem_flags::mem_threadgroup);

	if (index == 0 && banded) {
		tiles[atomic_fetch_add_explicit(&draw->instanceCount, 1, memory_order_relaxed)] = tile;
	}
}

// A corner of a tile with band in it, on the surface.
vertex ResolveVertexOutput highlightBandVertexShader(
	constant HighlightUniform&	uni		[[buffer(BufferIndexHighlightUniforms)]],
	device const uint2			*tiles	[[buffer(BufferIndexHighlightTiles)]],
	uint						vid		[[vertex_id]],
	uint						iid		[[instance_id]])
{
	ResolveVertexOutput	out;
	float2				corner	= float2(tiles[iid] + uint2(vid & 1, vid >> 1)) * HighlightTileSide;
	float2				pixel	= float2(uni.origin) + min(corner, float2(uni.size));

	out.position = float4(pixel.x / uni.viewport.x * 2.0 - 1.0, 1.0 - pixel.y / uni.viewport.y * 2.0, 0.0, 1.0);

	return out;
}

struct HighlightBandOutput {
	float4	color [[color(0)]];
	float	depth [[depth(any)]];
};

// A pixel of a highlight's band, drawn over everything else on the tiles with
// band in them. It takes the depth of the nearest pixel of the part, brought
// toward the eye, so the depth test tells whether the part's edge is in front
// of what is drawn there.
fragment HighlightBandOutput highlightBandFragmentShader(
	ResolveVertexOutput				in			[[stage_in]],
	texture2d<float, access::read>	nearest		[[texture(0)]],
	texture2d<float, access::read>	nearestMore	[[texture(1)]],
	constant HighlightUniform&		uni			[[buffer(BufferIndexHighlightUniforms)]])
{
	HighlightBandOutput	out;
	uint2				pixel	= uint2(int2(in.position.xy) - uni.origin);
	float4				near	= nearest.read(pixel);
	float2				more	= nearestMore.read(pixel).xy;
	float				away	= (uni.level == 0) ? near.x : (uni.level == 1) ? near.z : more.x;
	float				radius	= uni.radius[uni.level];

	// Inside the part, or past the band. Each band stays off the parts of the
	// bands above it, unless the secondary one crosses them.
	bool crosses = uni.level == 1 && uni.crosses;

	if (away < 0.5 || away > radius + 0.5 || (uni.level >= 1 && near.x < 0.5 && !crosses)
		|| (uni.level == 2 && near.z < 0.5)) {
		discard_fragment();
	}
	// The nearest pixel is of a part with both highlights, whose band here is
	// the primary one.
	if (crosses && near.x == near.z && abs((near.y < 0.0 ? -1.0 - near.y : near.y) - near.w) < HIGHLIGHT_SAME_DEPTH) {
		discard_fragment();
	}
	float alpha = saturate(radius + 0.5 - away) * (uni.shown ? 1.0 : uni.hidden_alpha[uni.level]);
	float depth = (uni.level == 0) ? near.y : (uni.level == 1) ? near.w : more.y;
	bool  alert = depth < 0.0;

	if (alert) {
		depth = -1.0 - depth;
	}
	out.color = float4(alert ? uni.alert_color.rgb : uni.color[uni.level].rgb, alpha);
	out.depth = max(depth - uni.depth_offset[uni.level], 0.0);

	return out;
}

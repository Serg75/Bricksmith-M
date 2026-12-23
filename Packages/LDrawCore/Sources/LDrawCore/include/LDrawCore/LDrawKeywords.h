//==============================================================================
//
//  File:       LDrawKeywords.h
//  Package:    LDrawCore
//
//  Purpose:    Strings which are absolute syntax of LDraw commands.
//
//  Modified:   04/30/2011 Allen Smith. Creation Date.
//
//==============================================================================

#ifndef LDrawKeywords_h
#define LDrawKeywords_h

#import <Foundation/Foundation.h>

// MPD
#define LDRAW_MPD_SUBMODEL_START				@"FILE"
#define LDRAW_MPD_SUBMODEL_END					@"NOFILE"

//Comment markers
#define LDRAW_COMMENT_WRITE						@"WRITE"
#define LDRAW_COMMENT_PRINT						@"PRINT"
#define LDRAW_COMMENT_SLASH						@"//"

// Color definition
#define LDRAW_COLOR_DEFINITION					@"!COLOUR"
#define LDRAW_COLOR_DEF_CODE					@"CODE"
#define LDRAW_COLOR_DEF_VALUE					@"VALUE"
#define LDRAW_COLOR_DEF_EDGE					@"EDGE"
#define LDRAW_COLOR_DEF_ALPHA					@"ALPHA"
#define LDRAW_COLOR_DEF_LUMINANCE				@"LUMINANCE"
#define LDRAW_COLOR_DEF_MATERIAL_CHROME			@"CHROME"
#define LDRAW_COLOR_DEF_MATERIAL_PEARLESCENT	@"PEARLESCENT"
#define LDRAW_COLOR_DEF_MATERIAL_RUBBER			@"RUBBER"
#define LDRAW_COLOR_DEF_MATERIAL_MATTE_METALLIC	@"MATTE_METALLIC"
#define LDRAW_COLOR_DEF_MATERIAL_METAL			@"METAL"
#define LDRAW_COLOR_DEF_MATERIAL_CUSTOM			@"MATERIAL"

// Model header
#define LDRAW_HEADER_NAME						@"Name:"
#define LDRAW_HEADER_AUTHOR						@"Author:"
#define LDRAW_CATEGORY							@"!CATEGORY"
#define LDRAW_KEYWORDS							@"!KEYWORDS"
#define LDRAW_ORG								@"!LDRAW_ORG"

// Steps and Rotation Steps
#define LDRAW_STEP_TERMINATOR					@"STEP"
#define LDRAW_ROTATION_STEP_TERMINATOR			@"ROTSTEP"
#define LDRAW_ROTATION_END						@"END"
#define LDRAW_ROTATION_RELATIVE					@"REL"
#define LDRAW_ROTATION_ABSOLUTE					@"ABS"
#define LDRAW_ROTATION_ADDITIVE					@"ADD"

// Textures
#define LDRAW_TEXTURE							@"!TEXMAP"
#define LDRAW_TEXTURE_GEOMETRY					@"!:"
#define LDRAW_TEXTURE_METHOD_PLANAR				@"PLANAR"
#define LDRAW_TEXTURE_START						@"START"
#define LDRAW_TEXTURE_NEXT						@"NEXT"
#define LDRAW_TEXTURE_FALLBACK					@"FALLBACK"
#define LDRAW_TEXTURE_END						@"END"
#define LDRAW_TEXTURE_GLOSSMAP					@"GLOSSMAP"

// Important Categories
#define LDRAW_MOVED_CATEGORY					@"Moved"
#define LDRAW_MOVED_DESCRIPTION_PREFIX			@"~Moved to"

// LSynth
#define LSYNTH_COMMAND                          @"SYNTH"
#define LSYNTH_SHOW                             @"SHOW"
#define LSYNTH_BEGIN                            @"BEGIN"
#define LSYNTH_END                              @"END"
#define LSYNTH_SYNTHESIZED                      @"SYNTHESIZED"


// LPub
static NSString * const	LPUB_COMMAND			= @"!LPUB";
static NSString * const	LPUB_REMOVE_GROUP_1		= @"REMOVE";
static NSString * const	LPUB_REMOVE_GROUP_2		= @"GROUP";

// Scope keywords most LPub metas accept between the command and its value.
static NSString * const	LPUB_SCOPE_GLOBAL		= @"GLOBAL";
static NSString * const	LPUB_SCOPE_LOCAL		= @"LOCAL";

static NSString * const	LPUB_BOOLEAN_TRUE		= @"TRUE";
static NSString * const	LPUB_BOOLEAN_FALSE		= @"FALSE";

// LPub PLI (parts list image)
static NSString * const	LPUB_PLI					= @"PLI";
static NSString * const	LPUB_PLI_CONSTRAIN			= @"CONSTRAIN";
static NSString * const	LPUB_PLI_SHOW				= @"SHOW";
static NSString * const	LPUB_PLI_BEGIN				= @"BEGIN";
static NSString * const	LPUB_PLI_END				= @"END";
static NSString * const	LPUB_PLI_IGNORE				= @"IGN";
static NSString * const	LPUB_PLI_ANNOTATE			= @"ANNOTATE";
/// The branch of `0 !LPUB PART BEGIN IGN` and `0 !LPUB PART END`.
static NSString * const	LPUB_PART					= @"PART";
static NSString * const	LPUB_PLI_CONSTRAIN_AREA		= @"AREA";
static NSString * const	LPUB_PLI_CONSTRAIN_SQUARE	= @"SQUARE";
static NSString * const	LPUB_PLI_CONSTRAIN_WIDTH	= @"WIDTH";
static NSString * const	LPUB_PLI_CONSTRAIN_HEIGHT	= @"HEIGHT";
static NSString * const	LPUB_PLI_CONSTRAIN_COLS		= @"COLS";

// LPub MODEL_SCALE, shared by three branches, and RESOLUTION.
static NSString * const	LPUB_ASSEM					= @"ASSEM";
static NSString * const	LPUB_BOM					= @"BOM";
static NSString * const	LPUB_MODEL_SCALE			= @"MODEL_SCALE";
static NSString * const	LPUB_SHOW_STEP_NUMBER		= @"SHOW_STEP_NUMBER";
static NSString * const	LPUB_PLACEMENT				= @"PLACEMENT";
static NSString * const	LPUB_PLACEMENT_INSIDE		= @"INSIDE";
static NSString * const	LPUB_PLACEMENT_OUTSIDE		= @"OUTSIDE";
static NSString * const	LPUB_PLACEMENT_OFFSET		= @"OFFSET";
static NSString * const	LPUB_CAMERA_ANGLES			= @"CAMERA_ANGLES";
static NSString * const	LPUB_VIEW_ANGLE				= @"VIEW_ANGLE";
static NSString * const	LPUB_RESOLUTION				= @"RESOLUTION";
static NSString * const	LPUB_RESOLUTION_DPI			= @"DPI";
static NSString * const	LPUB_RESOLUTION_DPCM		= @"DPCM";

// LPub PAGE.
static NSString * const	LPUB_PAGE					= @"PAGE";
static NSString * const	LPUB_PAGE_SIZE				= @"SIZE";
static NSString * const	LPUB_PAGE_ORIENTATION		= @"ORIENTATION";
static NSString * const	LPUB_PAGE_PORTRAIT			= @"PORTRAIT";
static NSString * const	LPUB_PAGE_LANDSCAPE			= @"LANDSCAPE";
static NSString * const	LPUB_PAGE_NUMBER			= @"NUMBER";
static NSString * const	LPUB_PAGE_DISPLAY_NUMBER	= @"DISPLAY_PAGE_NUMBER";
static NSString * const	LPUB_PAGE_TOGGLE_NUMBER		= @"TOGGLE_PAGE_NUMBER_PLACEMENT";

// LPub MULTI_STEP. Its BEGIN, END and DIVIDER are the callout's words.
static NSString * const	LPUB_MULTI_STEP				= @"MULTI_STEP";

// LPub CALLOUT.
static NSString * const	LPUB_CALLOUT				= @"CALLOUT";
static NSString * const	LPUB_CALLOUT_BEGIN			= @"BEGIN";
static NSString * const	LPUB_CALLOUT_END			= @"END";
static NSString * const	LPUB_CALLOUT_DIVIDER		= @"DIVIDER";
static NSString * const	LPUB_CALLOUT_DIVIDER_POINTER	= @"DIVIDER_POINTER";
static NSString * const	LPUB_CALLOUT_ASSEMBLED		= @"ASSEMBLED";
static NSString * const	LPUB_CALLOUT_ROTATED		= @"ROTATED";
static NSString * const	LPUB_CALLOUT_POINTER		= @"POINTER";
static NSString * const	LPUB_CALLOUT_ALLOC			= @"ALLOC";
static NSString * const	LPUB_CALLOUT_HORIZONTAL		= @"HORIZONTAL";
static NSString * const	LPUB_CALLOUT_VERTICAL		= @"VERTICAL";
static NSString * const	LPUB_CALLOUT_PER_STEP		= @"PER_STEP";
static NSString * const	LPUB_CALLOUT_BORDER			= @"BORDER";
static NSString * const	LPUB_CALLOUT_BACKGROUND		= @"BACKGROUND";
static NSString * const	LPUB_CALLOUT_SUBMODEL_COLOR	= @"SUBMODEL_BACKGROUND_COLOR";
static NSString * const	LPUB_CALLOUT_MARGINS		= @"MARGINS";
static NSString * const	LPUB_CALLOUT_SEPARATOR		= @"SEPARATOR";
static NSString * const	LPUB_CALLOUT_STEP_NUMBER	= @"STEP_NUMBER";
static NSString * const	LPUB_CALLOUT_INSTANCE_COUNT	= @"INSTANCE_COUNT";
static NSString * const	LPUB_CALLOUT_FONT			= @"FONT";
static NSString * const	LPUB_CALLOUT_FONT_COLOR		= @"FONT_COLOR";

#endif

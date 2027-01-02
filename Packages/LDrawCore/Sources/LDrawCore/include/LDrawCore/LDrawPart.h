//==============================================================================
//
//  File:       LDrawPart.h
//  Package:    LDrawCore
//
//  Purpose:    Part command. Inserts a part defined in another LDraw file.
//
//  Created by Allen Smith on 2/19/05.
//  Copyright (c) 2005. All rights reserved.
//
//==============================================================================

#import <Foundation/Foundation.h>

#import <LDrawCore/LDrawColorLibrary.h>
#import <LDrawCore/LDrawCoreRenderer.h>
#import <LDrawCore/LDrawDirective.h>
#import <LDrawCore/LDrawDrawableElement.h>
#import <LDrawCore/LDrawFadable.h>
#import <LDrawCore/LDrawGroupable.h>
#import <LDrawCore/LDrawHighlightable.h>
#import <LDrawCore/LDrawPartLimitStatus.h>
#import <LDrawCore/MatrixMath.h>

@class LDrawFile;
@class LDrawModel;
@class LDrawStandIn;
@class LDrawStep;
@class LDrawPartReport;

/// Gives what to draw for a part no library has, by its lowercase name.
typedef LDrawStandIn * _Nullable (^LDrawStandInSource)(NSString * _Nonnull partName);

typedef NS_ENUM(NSInteger, LDrawPartType) {
	LDrawPartTypeUnresolved = 0,// We have not yet tried to figure out what we have.
	LDrawPartTypeNotFound,		// We went looking and the part is missing.  This keeps us from retrying on every query
								// until someone tells us to try again.
	LDrawPartTypeLibrary,		// Part is in the library.
	LDrawPartTypeSubmodel,		// Part is an MPD submodel from our parent LDrawFile
	LDrawPartTypePeerFile		// Part is the first model in another file in the same directory as us.
};


NS_ASSUME_NONNULL_BEGIN

//------------------------------------------------------------------------------
///
/// @class      LDrawPart
///
/// @abstract   Part command. Inserts a part defined in another LDraw file.
///
//------------------------------------------------------------------------------
@interface LDrawPart : LDrawDrawableElement <NSCoding, LDrawObserver, LDrawGroupable, LDrawHighlightable, LDrawFadable>
{
@private
	NSString		*displayName;
	NSString		*referenceName; 		//lower-case version of display name

	// Column-major, double precision. A coordinate read from a file has to
	// survive being written back out, and float32 spacing at coordinate 1024 is
	// ~1.2e-4 -- coarser than the six decimals we print. Narrowed to float only
	// at the renderer boundary.
	double			transformation[16];

	LDrawDirective	*cacheDrawable;			// The drawable is the model we link to OR a VBO that represents it from the
											// part library -- a drawable proxy.
	LDrawModel		*cacheModel;			// The model is the real model we link to.
	LDrawStandIn	*standIn;				// Drawn for a missing part, whose cacheModel is then the stand-in's solid.
	LDrawPartType	cacheType;
	NSLock			*drawLock;

	Box3			cacheBounds;			// Cached bonuding box of resolved parts, in part's coordinate (that is,
											// _not_ in the coordinates of the underlying model.
}

@property (nonatomic, strong, nullable) NSString * group;		// MLCAD group name or nil
@property (nonatomic) LDrawGroupVisibilityT groupVisibility;	// see LDrawGroupable

/// How the part stands against the editor's parts limit, as the last check
/// found it. Neither saved nor copied.
@property (nonatomic) LDrawPartLimitStatus limitStatus;

/// Whether a check under a limit set `limitStatus`. Only checked parts dim, so
/// a part drawn outside a model, such as in a preview, never dims.
@property (nonatomic) BOOL isLimitChecked;

/// The band drawn around the part, apart from its selection. A submodel gets
/// one band around all of it. Neither saved nor copied.
@property (nonatomic) LDrawRenderHighlight highlight;

/// Whether the part's band is in the renderer's alert color rather than its
/// highlight's, to show something is wrong with it. Neither saved nor copied.
@property (nonatomic) BOOL highlightAlert;

/// Whether the part draws faint. A submodel fades with all its parts. See
/// LDrawFadable.
@property (nonatomic, getter=isFaded) BOOL faded;

/// The style of the parts limit's marks. The host sets it from its settings,
/// then redraws. With LDrawRenderMarkNone no part is marked.
+ (LDrawRenderMarkStyle) limitMarkStyle;
+ (void) setLimitMarkStyle:(LDrawRenderMarkStyle)style;

/// The mark's color, RGB, for a status: the not-available color also marks a
/// part not made in its color. No data has no mark.
+ (void) setLimitMarkColor:(const float *)rgb forStatus:(LDrawPartLimitStatus)status;

/// Whether the checked parts without a mark draw as ghosts, so the marked ones
/// stand out in a big model.
+ (void) setDimsAllowedParts:(BOOL)dims;

/// Where missing parts get their stand-ins. Without a source they are not
/// drawn. Parts looked up before keep what they have. The source is called on
/// any thread that looks up parts.
+ (void) setStandInSource:(nullable LDrawStandInSource)source;

/// The stand-in a missing part of this name would have.
+ (nullable LDrawStandIn *) standInForPartName:(nullable NSString *)partName;

//Directives
- (void) drawBoundsWithColor:(LDrawColor *)drawingColor;

/// Calls the block that draws a mesh, with this part's color, band, mark and
/// faintness pushed. The block places the mesh. Not called when the part is
/// not drawn.
- (void) drawMesh:(void (NS_NOESCAPE ^)(void))mesh withRenderer:(id<LDrawCoreRenderer>)renderer;

/// Whether `drawMesh:withRenderer:` does the same for another part.
- (BOOL) drawsLikePart:(LDrawPart *)other;

- (NSString *) write;

//Accessors
- (NSString *) displayName;
- (Point3) position;
- (NSString *) referenceName;
- (nullable LDrawModel *) referencedMPDSubmodel;
- (nullable LDrawModel *) referencedPeerFile;
- (nullable LDrawModel *) libraryModel;
- (TransformComponents) transformComponents;
- (Matrix4) transformationMatrix;
- (void) setDisplayName:(NSString *)newPartName;
- (void) setDisplayName:(NSString *)newPartName parse:(BOOL)shouldParse inGroup:(nullable dispatch_group_t)parentGroup;
- (void) setTransformComponents:(TransformComponents)newComponents;
- (void) setTransformationMatrix:(Matrix4 *)newMatrix;

//Actions
- (void) collectPartReport:(LDrawPartReport *)report;
- (void) applyToAllParts:(LDrawPartVisitor) visitor;

/// The grid step along a part's up axis, for a grid of gridSpacing along stud widths.
+ (float) verticalGridSpacing:(float)gridSpacing;
- (TransformComponents) componentsSnappedToGrid:(float) gridSpacing minimumAngle:(float)degrees;
- (TransformComponents) componentsSnappedToGrid:(float) gridSpacing byAxis:(Vector3)axis;
- (TransformComponents) components:(TransformComponents)components
					 snappedToGrid:(float)gridSpacing
					  minimumAngle:(float)degrees;
- (TransformComponents) componentsMirroredByAxis:(Vector3)axis;
- (void) rotateByDegrees:(Tuple3)degreesToRotate;
- (void) rotateByDegrees:(Tuple3)degreesToRotate centerPoint:(Point3)center;

//Utilities
- (BOOL) partIsMissing;

- (void) resolvePart;
- (void) unresolvePart;
- (void) unresolvePartIfPartLibrary;
- (void) followRedirectionAndUpdate;


@end

NS_ASSUME_NONNULL_END

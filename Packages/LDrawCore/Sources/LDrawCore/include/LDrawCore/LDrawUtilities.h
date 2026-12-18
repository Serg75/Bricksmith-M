//==============================================================================
//
//  File:       LDrawUtilities.h
//  Package:    LDrawCore
//
//  Purpose:    Convenience routines for managing LDraw directives: their
//              syntax, manipulation, or display.
//
//  Created by Allen Smith on 2/28/06.
//  Copyright 2006. All rights reserved.
//
//==============================================================================

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

#import <LDrawCore/LDrawColorLibrary.h>
#import <LDrawCore/MatrixMath.h>

@class LDrawDirective;
@class LDrawPart;

NS_ASSUME_NONNULL_BEGIN

static NSString * const		GROUP_WRITE_PATTERN		= @"0 MLCAD BTG %@%@";
static NSString * const		GROUP_REGEX_PATTERN		= @"0\\s+MLCAD\\s+BTG\\s+(\\S+)";

// Viewing Angle
typedef NS_ENUM(NSInteger, LDrawViewOrientation)
{
	LDrawViewOrientation3D			= 0,
	LDrawViewOrientationFront		= 1,
	LDrawViewOrientationBack		= 2,
	LDrawViewOrientationLeft		= 3,
	LDrawViewOrientationRight		= 4,
	LDrawViewOrientationTop			= 5,
	LDrawViewOrientationBottom		= 6,
	LDrawViewOrientationWalkThrough	= 7

};

/// Dimension-panel unit rows. Height uses vertical studs (1/24 LDU);
/// other axes use horizontal studs (1/20 LDU).
typedef NS_ENUM(NSInteger, LDrawDimensionUnitT) {
	LDrawDimensionUnitStuds        = 0,
	LDrawDimensionUnitInches       = 1,
	LDrawDimensionUnitCentimeters  = 2,
	LDrawDimensionUnitLegonianFeet = 3,
	LDrawDimensionUnitLDU          = 4
};

enum {
	LDrawDimensionUnitCount = 5
};


//------------------------------------------------------------------------------
///
/// @class      LDrawUtilities
///
/// @abstract   Convenience routines for managing LDraw directives: their
///             syntax, manipulation, or display.
///
//------------------------------------------------------------------------------
@interface LDrawUtilities : NSObject

// Configuration
+ (NSString *)defaultAuthor;

+ (void)setColumnizesOutput:(BOOL)flag;
+ (void)setDefaultAuthor:(NSString *)nameIn;

/// The angle of the 3D view, as angleForViewOrientation: gives it and as
/// steps with no ROTSTEP, ROTSTEP END and ROTSTEP REL start from. It starts at
/// MLCad's default; an app may set its own.
@property (class, nonatomic) Tuple3 default3DAngle;

// Parsing
/// Nil when the line's type code is not one the parser knows (anything but
/// 0-5). Callers must check: messaging the returned Nil yields zeroed structs,
/// which has silently broken parse loops that assumed a class came back.
+ (nullable Class)classForDirectiveBeginningWithLine:(NSString *)line;
+ (LDrawColor *)parseColorFromField:(NSString *)colorField;
+ (NSString *)readNextField:(NSString *) partialDirective
				  remainder:(NSString * _Nullable * _Nullable) remainder;
+ (NSString *)scanQuotableToken:(NSScanner *)scanner;
+ (NSString *)stringFromFile:(NSString *)path;
+ (NSString *)stringFromFileData:(NSData *)fileData;
+ (NSString *)parseGroup:(NSString *)line;

// Writing
+ (NSString *)outputStringForColor:(LDrawColor *)color;
+ (NSString *)outputStringForFloat:(double)number;

// Hit Detection
+ (void)registerHitForObject:(id)hitObject
					   depth:(float)depth
				creditObject:(nullable id)creditObject
						hits:(NSMutableDictionary *)hits;

+ (void)registerHitForObject:(id)hitObject
				creditObject:(nullable id)creditObject
						hits:(NSMutableSet *)hits;

// Images
+ (nullable CGImageRef)imageAtPath:(NSString *)imagePath CF_RETURNS_NOT_RETAINED;

// Miscellaneous
+ (Tuple3)angleForViewOrientation:(LDrawViewOrientation)orientation;
+ (Box3)boundingBox3ForDirectives:(NSArray *)directives;
+ (BOOL)isLDrawFilenameValid:(NSString *)fileName;
+ (void)updateNameForMovedPart:(LDrawPart *)movedPart;
+ (void)updateNamesForMovedParts:(NSArray *)movedParts;
+ (LDrawViewOrientation)viewOrientationForAngle:(Tuple3)rotationAngle;
+ (void)unresolveLibraryParts:(LDrawDirective *)directive;
/// The names of the library parts the directive uses, at any depth. Parts that
/// name one of its submodels are left out.
+ (NSSet<NSString *> *)libraryPartNamesInDirective:(LDrawDirective *)directive
	NS_SWIFT_NAME(libraryPartNames(in:));

/// Hover-coordinate axis: confidence 0 means the axis is unknown /
/// questionable. The host still maps that to NSColor.
+ (BOOL)hoverCoordinateAxisIsQuestionable:(float)confidence;

/// Converts an LDU length to the display unit. Height uses vertical studs.
/// The host still formats and localizes.
+ (double)dimensionFromLDU:(double)ldu
					  unit:(LDrawDimensionUnitT)unit
				  isHeight:(BOOL)isHeight;

/// Localization key for the unit column label (Studs, Inches, …).
+ (nullable NSString *)dimensionUnitNameKey:(LDrawDimensionUnitT)unit;

/// Localization format key for Legonian feet+inches display.
+ (NSString *)feetAndInchesFormatKey;

/// Legonian Imperial: 12 of those inches to the foot.
+ (void)legonianFeet:(NSInteger * _Nonnull)outFeet
			  inches:(NSInteger * _Nonnull)outInches
		   fromValue:(double)legonianInches;

/// Formats a bounds length (LDU) for the dimensions table. Host localizes the
/// feet+inches format string first. Returns nil only for an unknown unit.
+ (nullable NSString *)formattedDimensionDisplayFromLDU:(double)ldu
												   unit:(LDrawDimensionUnitT)unit
											   isHeight:(BOOL)isHeight
							  feetAndInchesFormatString:(NSString *)localizedFormat;

/// Localization key for the "copy" token in duplicate names.
+ (NSString *)copySuffixLocalizationKey;

/// Next name in sequence for a copy. Host localizes the copy token first.
/// Does not check existence — that is the caller's responsibility.
+ (NSString *)nextCopyNameForString:(NSString *)originalString
						  copyToken:(NSString *)copyToken;

/// Next path/file name in sequence; handles extensions. Host localizes the
/// copy token first.
+ (NSString *)nextCopyPathForFilePath:(NSString *)basePath
							copyToken:(NSString *)copyToken;

@end

NS_ASSUME_NONNULL_END

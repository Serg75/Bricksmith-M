//==============================================================================
//
//  File:       LDrawStepBookletPage.h
//  Package:    LDrawStepRendering
//
//  Purpose:    The pages of a printed booklet of building steps: the cover,
//              the pages of steps, and the pages of parts at the back.
//
//              A page only lays out and draws what the host gives it. The
//              host makes the pictures, at the size the page asks for.
//
//              In a context the paper's top left corner is the origin and y
//              runs down. Sizes are in points.
//
//  Created by Sergey Slobodenyuk on 2026-12-19.
//
//==============================================================================

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The color of the box the parts are shown in: red, green and blue. The host
/// draws a part's picture on it.
extern const CGFloat LDrawStepBookletBoxRGB[3];

//------------------------------------------------------------------------------
///
/// @class      LDrawStepBookletPart
///
/// @abstract   A part as a booklet shows it: its picture, how many there are,
///             and its name or number.
///
//------------------------------------------------------------------------------
@interface LDrawStepBookletPart : NSObject

- (instancetype) initWithPicture:(nullable CGImageRef)picture count:(NSString *)count name:(NSString *)name;
- (instancetype) init NS_UNAVAILABLE;

/// Drawn on the box's color. A part with none shows its name there.
@property (nonatomic, readonly, nullable) CGImageRef picture;

/// As it is written, such as "2×".
@property (nonatomic, readonly, copy) NSString *count;

@property (nonatomic, readonly, copy) NSString *name;

@end


//------------------------------------------------------------------------------
///
/// @class      LDrawStepBookletStep
///
/// @abstract   One step on a page: its number, the parts to pick up, and the
///             picture of the model.
///
//------------------------------------------------------------------------------
@interface LDrawStepBookletStep : NSObject

/// As it is written, such as "76".
@property (nonatomic, copy) NSString *number;

@property (nonatomic, copy) NSArray<LDrawStepBookletPart *> *parts;

/// Drawn in the step's picture rectangle. NULL leaves it empty.
@property (nonatomic, nullable) CGImageRef picture;

/// YES keeps the picture below the step's parts and number, smaller if it
/// must be. For a step whose picture they would cover.
@property (nonatomic) BOOL keepsPictureClear;

@end


//------------------------------------------------------------------------------
///
/// @class      LDrawStepBookletPage
///
/// @abstract   A page of steps: one step, or up to four in two rows.
///
/// @discussion A step's picture has the same rectangle on every page of one
///             paper size, so a model keeps its size from step to step. Where
///             a step's room is taller than wide, the parts and the number
///             have a band of their own above the picture. In a wider room
///             the picture takes all of it, and they lie over its top
///             corners. A box with more parts than one row holds grows down.
///             A step whose picture they would cover can keep it clear.
///
//------------------------------------------------------------------------------
@interface LDrawStepBookletPage : NSObject

/// `capacity` is how many steps a full page holds: 1 or 4.
- (instancetype) initWithPaperSize:(CGSize)paperSize stepsOnAPage:(NSUInteger)capacity;
- (instancetype) init NS_UNAVAILABLE;

@property (nonatomic, readonly) CGSize paperSize;
@property (nonatomic, readonly) NSUInteger capacity;

/// The steps on this page, at most `capacity`.
@property (nonatomic, copy) NSArray<LDrawStepBookletStep *> *steps;

/// The name of the submodel the steps build, and a note such as "build 2".
/// Nil for the main model.
@property (nonatomic, copy, nullable) NSString *modelName;
@property (nonatomic, copy, nullable) NSString *buildNote;

@property (nonatomic, copy, nullable) NSString *pageNumber;

/// Where the picture of a step goes on the paper. The host draws the model to
/// fit a picture of this size.
+ (CGRect) pictureRectOfStepAtIndex:(NSUInteger)index
					   stepsOnAPage:(NSUInteger)capacity
						  paperSize:(CGSize)paperSize
	NS_SWIFT_NAME(pictureRect(ofStepAt:stepsOnAPage:paperSize:));

/// Where the box of a step's parts is on this page. Empty for a step with no
/// parts.
- (CGRect) partsRectOfStepAtIndex:(NSUInteger)index NS_SWIFT_NAME(partsRect(ofStepAt:));

/// Where a step's number is written on this page.
- (CGRect) numberRectOfStepAtIndex:(NSUInteger)index NS_SWIFT_NAME(numberRect(ofStepAt:));

/// The room this page has for a step's picture: its picture rectangle, or
/// what is left of it below the parts and the number for a step that keeps
/// its picture clear. A picture of another shape is fitted inside, centered.
- (CGRect) pictureRectOfStepAtIndex:(NSUInteger)index NS_SWIFT_NAME(pictureRect(ofStepAt:));

- (void) drawInContext:(CGContextRef)context NS_SWIFT_NAME(draw(in:));

@end


//------------------------------------------------------------------------------
///
/// @class      LDrawStepBookletPartsPage
///
/// @abstract   A page of the parts list at the back: each part's picture with
///             its count and its name under it.
///
//------------------------------------------------------------------------------
@interface LDrawStepBookletPartsPage : NSObject

/// How many parts one page of this size holds.
+ (NSUInteger) partsOnAPageOfSize:(CGSize)paperSize NS_SWIFT_NAME(partsOnAPage(ofSize:));

- (instancetype) initWithPaperSize:(CGSize)paperSize;
- (instancetype) init NS_UNAVAILABLE;

@property (nonatomic, readonly) CGSize paperSize;

/// The heading at the top, such as "Parts".
@property (nonatomic, copy, nullable) NSString *title;

/// The parts on this page. Those past what a page holds are not drawn.
@property (nonatomic, copy) NSArray<LDrawStepBookletPart *> *parts;

@property (nonatomic, copy, nullable) NSString *pageNumber;

/// A line in small print at the bottom, such as a license.
@property (nonatomic, copy, nullable) NSString *footnote;

- (void) drawInContext:(CGContextRef)context NS_SWIFT_NAME(draw(in:));

@end


//------------------------------------------------------------------------------
///
/// @class      LDrawStepBookletCover
///
/// @abstract   The first page: the model's name, a line under it, and the
///             whole model.
///
//------------------------------------------------------------------------------
@interface LDrawStepBookletCover : NSObject

/// Where the picture goes on the paper.
+ (CGRect) pictureRectForPaperSize:(CGSize)paperSize NS_SWIFT_NAME(pictureRect(forPaperSize:));

- (instancetype) initWithPaperSize:(CGSize)paperSize;
- (instancetype) init NS_UNAVAILABLE;

@property (nonatomic, readonly) CGSize paperSize;

@property (nonatomic, copy, nullable) NSString *title;
@property (nonatomic, copy, nullable) NSString *subtitle;
@property (nonatomic, nullable) CGImageRef picture;

- (void) drawInContext:(CGContextRef)context NS_SWIFT_NAME(draw(in:));

@end

NS_ASSUME_NONNULL_END

//==============================================================================
//
//  File:       LDrawStepBookletPage.m
//  Package:    LDrawStepRendering
//
//  Purpose:    Lays out and draws the pages of a printed booklet of steps.
//
//  Created by Sergey Slobodenyuk on 2026-12-19.
//
//==============================================================================

#import <LDrawStepRendering/LDrawStepBookletPage.h>

#import "LDrawStepDrawing.h"


const CGFloat LDrawStepBookletBoxRGB[3] = { 0.93, 0.95, 0.97 };

/// From the paper's edges to what is printed.
static const CGFloat MARGIN = 36.0;

/// Between the box, the number and the picture of a step.
static const CGFloat BAND_GAP = 6.0;

/// Between the steps of a page of four, and the strip above them that names
/// the model.
static const CGFloat GUTTER = 16.0;
static const CGFloat HEADING_HEIGHT = 18.0;

static const CGFloat BOX_RADIUS = 6.0;
static const CGFloat HAIRLINE = 0.5;

/// A line of text is this many times as tall as its font's size.
static const CGFloat LINE_FACTOR = 1.2;

/// A picture this near the shape of its rectangle is drawn for it.
static const CGFloat SAME_SHAPE_SLACK = 0.005;

static const CGFloat HEADING_SIZE = 9.0;
static const CGFloat NOTE_SIZE = 11.0;
static const CGFloat FOLIO_SIZE = 10.0;
static const CGFloat FOOTNOTE_SIZE = 7.0;

// A page of parts
static const CGFloat LIST_TITLE_SIZE = 20.0;
static const CGFloat LIST_TITLE_HEIGHT = 34.0;
static const CGFloat LIST_PICTURE = 56.0;
static const CGFloat LIST_TILE_INSET = 3.0;
static const CGFloat LIST_CELL_WIDTH = 72.0;
static const CGFloat LIST_CELL_GAP = 12.0;
static const CGFloat LIST_COUNT_SIZE = 9.0;
static const CGFloat LIST_NAME_SIZE = 7.5;

// The cover
static const CGFloat COVER_TITLE_SIZE = 30.0;
static const CGFloat COVER_SUBTITLE_SIZE = 12.0;
static const CGFloat COVER_TITLE_TOP = 0.08;
static const CGFloat COVER_PICTURE_TOP = 0.24;
static const CGFloat COVER_PICTURE_HEIGHT = 0.64;

static const double BLACK[4] = { 0.0, 0.0, 0.0, 1.0 };
static const double GRAY[4] = { 0.45, 0.45, 0.45, 1.0 };
static const double BOX_EDGE[4] = { 0.62, 0.65, 0.70, 1.0 };
static const double DIVIDER[4] = { 0.85, 0.85, 0.85, 1.0 };


//------------------------------------------------------------------------------
///
/// @struct		BookletMetrics
///
/// @abstract	The sizes a step is drawn with. A page of four draws smaller.
///
//------------------------------------------------------------------------------
typedef struct BookletMetrics
{
	CGFloat	cell;			// a part's picture
	CGFloat	gap;			// between parts
	CGFloat	padding;		// inside the box
	CGFloat	countSize;
	CGFloat	numberSize;

} BookletMetrics;


// MARK: - GEOMETRY -

//========== MetricsForCapacity ================================================
static BookletMetrics MetricsForCapacity(NSUInteger capacity)
{
	if (capacity > 1) {
		return (BookletMetrics){ 30.0, 5.0, 5.0, 7.0, 20.0 };
	}
	return (BookletMetrics){ 44.0, 6.0, 8.0, 8.0, 34.0 };
}


//========== LineHeightForSize =================================================
static CGFloat LineHeightForSize(CGFloat size)
{
	return ceil(size * LINE_FACTOR);
}


//========== RowHeight =========================================================
///
/// @abstract	How tall one row of parts is: the picture and the count under
///				it.
///
//==============================================================================
static CGFloat RowHeight(BookletMetrics metrics)
{
	return metrics.cell + LineHeightForSize(metrics.countSize);
}


//========== BandHeight ========================================================
///
/// @abstract	How much of a step's room is kept above its picture: a box of
///				one row, and on a page of one step the number under it.
///
//==============================================================================
static CGFloat BandHeight(NSUInteger capacity)
{
	BookletMetrics	metrics	= MetricsForCapacity(capacity);
	CGFloat			box		= RowHeight(metrics) + 2.0 * metrics.padding;

	if (capacity > 1) {
		return box + BAND_GAP;
	}
	return box + BAND_GAP + LineHeightForSize(metrics.numberSize) + BAND_GAP;
}


//========== RoomOfStep ========================================================
///
/// @abstract	The part of the paper one step has: all inside the margins, or
///				one of four with a strip above them.
///
//==============================================================================
static CGRect RoomOfStep(NSUInteger index, NSUInteger capacity, CGSize paper)
{
	CGRect content = CGRectMake(MARGIN, MARGIN, paper.width - 2.0 * MARGIN, paper.height - 2.0 * MARGIN);

	if (capacity <= 1) {
		return content;
	}

	CGFloat	top		= CGRectGetMinY(content) + HEADING_HEIGHT;
	CGFloat	width	= (CGRectGetWidth(content) - GUTTER) / 2.0;
	CGFloat	height	= (CGRectGetMaxY(content) - top - GUTTER) / 2.0;

	return CGRectMake(CGRectGetMinX(content) + (index % 2) * (width + GUTTER),
					  top + ((index / 2) % 2) * (height + GUTTER),
					  width, height);

}//end RoomOfStep


//========== RectOfPictureFittedIn =============================================
///
/// @abstract	The largest rectangle of a picture's shape inside another,
///				centered.
///
/// @discussion	A picture drawn for the rectangle differs from it by a part of
///				a pixel, and is given all of it.
///
//==============================================================================
static CGRect RectOfPictureFittedIn(CGImageRef picture, CGRect rect)
{
	CGFloat	width	= CGImageGetWidth(picture);
	CGFloat	height	= CGImageGetHeight(picture);

	if (width <= 0.0 || height <= 0.0 || CGRectIsEmpty(rect)) {
		return rect;
	}

	CGFloat	across	= CGRectGetWidth(rect) / width;
	CGFloat	down	= CGRectGetHeight(rect) / height;
	CGFloat	scale	= MIN(across, down);

	if (fabs(across - down) <= SAME_SHAPE_SLACK * scale) {
		return rect;
	}
	return CGRectMake(CGRectGetMidX(rect) - width * scale / 2.0, CGRectGetMidY(rect) - height * scale / 2.0,
					  width * scale, height * scale);

}//end RectOfPictureFittedIn


//========== DrawFolio =========================================================
///
/// @abstract	Writes the page's number under the bottom right corner of what
///				is printed.
///
//==============================================================================
static void DrawFolio(CGContextRef context, NSString * _Nullable number, CGSize paper)
{
	if (number.length == 0) {
		return;
	}

	LDrawStepFont	font	= LDrawStepFontCreateSystem(FOLIO_SIZE, LDrawStepFontWeightRegular);
	CGSize			size	= LDrawStepTextSize(number, font);
	CGPoint			point	= CGPointMake(paper.width - MARGIN - size.width, paper.height - MARGIN + BAND_GAP);

	LDrawStepDrawTextAtPoint(context, number, point, font, GRAY);
	LDrawStepFontRelease(font);

}//end DrawFolio


//========== FillBox ===========================================================
///
/// @abstract	Fills a rectangle with round corners in the box's color.
///
//==============================================================================
static void FillBox(CGContextRef context, CGRect rect, CGFloat radius)
{
	CGContextSetRGBFillColor(context, LDrawStepBookletBoxRGB[0], LDrawStepBookletBoxRGB[1],
							 LDrawStepBookletBoxRGB[2], 1.0);
	LDrawStepAddRoundedRect(context, rect, radius);
	CGContextFillPath(context);
}


// MARK: - PARTS AND STEPS -

@implementation LDrawStepBookletPart

//========== initWithPicture:count:name: =======================================
- (instancetype) initWithPicture:(nullable CGImageRef)picture count:(NSString *)count name:(NSString *)name
{
	self = [super init];
	if (self) {
		self->_picture	= CGImageRetain(picture);
		self->_count	= [count copy];
		self->_name		= [name copy];
	}
	return self;
}


//========== dealloc ===========================================================
- (void) dealloc
{
	CGImageRelease(self->_picture);
}

@end


@implementation LDrawStepBookletStep

//========== init ==============================================================
- (instancetype) init
{
	self = [super init];
	if (self) {
		self->_number	= @"";
		self->_parts	= @[];
	}
	return self;
}


//========== dealloc ===========================================================
- (void) dealloc
{
	CGImageRelease(self->_picture);
}


//========== setPicture: =======================================================
- (void) setPicture:(nullable CGImageRef)picture
{
	CGImageRetain(picture);
	CGImageRelease(self->_picture);
	self->_picture = picture;
}

@end


// MARK: - A PAGE OF STEPS -

@implementation LDrawStepBookletPage

//========== initWithPaperSize:stepsOnAPage: ===================================
- (instancetype) initWithPaperSize:(CGSize)paperSize stepsOnAPage:(NSUInteger)capacity
{
	self = [super init];
	if (self) {
		self->_paperSize	= paperSize;
		self->_capacity		= (capacity > 1) ? 4 : 1;
		self->_steps		= @[];
	}
	return self;
}


//---------- pictureRectOfStepAtIndex:stepsOnAPage:paperSize: --------[static]--
+ (CGRect) pictureRectOfStepAtIndex:(NSUInteger)index
					   stepsOnAPage:(NSUInteger)capacity
						  paperSize:(CGSize)paperSize
{
	CGRect	room	= RoomOfStep(index, capacity, paperSize);
	CGFloat	band	= BandHeight(capacity);

	if (CGRectGetHeight(room) <= band || CGRectGetWidth(room) <= 0.0) {
		return CGRectZero;
	}
	// A room wider than it is tall has no height to spare. The picture takes
	// all of it, and the box and the number lie over its top corners.
	if (CGRectGetWidth(room) > CGRectGetHeight(room)) {
		return room;
	}
	return CGRectMake(CGRectGetMinX(room), CGRectGetMinY(room) + band,
					  CGRectGetWidth(room), CGRectGetHeight(room) - band);
}


//========== numberWidthOfStepAtIndex: =========================================
///
/// @abstract	How wide a step's number is written.
///
//==============================================================================
- (CGFloat) numberWidthOfStepAtIndex:(NSUInteger)index
{
	BookletMetrics	metrics	= MetricsForCapacity(self.capacity);
	LDrawStepFont	font	= LDrawStepFontCreateSystem(metrics.numberSize, LDrawStepFontWeightBold);
	CGFloat			width	= LDrawStepTextSize(self.steps[index].number, font).width;

	LDrawStepFontRelease(font);

	return width;
}


//========== partsRectOfStepAtIndex: ===========================================
///
/// @abstract	The box of a step's parts: as many in a row as its room holds,
///				and more rows under it.
///
/// @discussion	On a page of one step the box starts at the room's left. On a
///				page of four it ends at the room's right, and leaves the
///				number its place on the left.
///
//==============================================================================
- (CGRect) partsRectOfStepAtIndex:(NSUInteger)index
{
	if (index >= self.steps.count || self.steps[index].parts.count == 0) {
		return CGRectZero;
	}

	BookletMetrics	metrics	= MetricsForCapacity(self.capacity);
	CGRect			room	= RoomOfStep(index, self.capacity, self.paperSize);
	NSUInteger		count	= self.steps[index].parts.count;
	CGFloat			width	= CGRectGetWidth(room) - 2.0 * metrics.padding;

	if (self.capacity > 1) {
		width -= [self numberWidthOfStepAtIndex:index] + metrics.padding;
	}

	NSUInteger	across	= (NSUInteger)MAX(floor((width + metrics.gap) / (metrics.cell + metrics.gap)), 1.0);
	NSUInteger	columns	= MIN(count, across);
	NSUInteger	rows	= (count + across - 1) / across;
	CGSize		size	= CGSizeMake(columns * (metrics.cell + metrics.gap) - metrics.gap + 2.0 * metrics.padding,
									 rows * (RowHeight(metrics) + metrics.gap) - metrics.gap + 2.0 * metrics.padding);
	CGFloat		x		= (self.capacity > 1) ? CGRectGetMaxX(room) - size.width : CGRectGetMinX(room);

	return CGRectMake(x, CGRectGetMinY(room), size.width, size.height);

}//end partsRectOfStepAtIndex:


//========== drawPartsOfStepAtIndex:inContext: =================================
///
/// @abstract	Draws the box and, in it, each part's picture with its count
///				under it. A part with no picture has its name there.
///
//==============================================================================
- (void) drawPartsOfStepAtIndex:(NSUInteger)index inContext:(CGContextRef)context
{
	CGRect box = [self partsRectOfStepAtIndex:index];

	if (CGRectIsEmpty(box)) {
		return;
	}

	BookletMetrics					 metrics	= MetricsForCapacity(self.capacity);
	NSArray<LDrawStepBookletPart *>	*parts		= self.steps[index].parts;
	CGFloat							 pitch		= metrics.cell + metrics.gap;
	NSUInteger						 across		= (NSUInteger)MAX(round((CGRectGetWidth(box) - 2.0 * metrics.padding
																		 + metrics.gap) / pitch), 1.0);
	LDrawStepFont					 countFont	= LDrawStepFontCreateSystem(metrics.countSize, LDrawStepFontWeightBold);
	LDrawStepFont					 nameFont	= LDrawStepFontCreateSystem(metrics.countSize,
																			LDrawStepFontWeightRegular);

	FillBox(context, box, BOX_RADIUS);
	LDrawStepSetRGBA(context, BOX_EDGE);
	CGContextSetLineWidth(context, HAIRLINE);
	LDrawStepAddRoundedRect(context, box, BOX_RADIUS);
	CGContextStrokePath(context);

	for (NSUInteger at = 0; at < parts.count; at++) {
		LDrawStepBookletPart	*part	= parts[at];
		CGRect					 cell	= CGRectMake(CGRectGetMinX(box) + metrics.padding + (at % across) * pitch,
													 CGRectGetMinY(box) + metrics.padding
													 + (at / across) * (RowHeight(metrics) + metrics.gap),
													 metrics.cell, metrics.cell);

		if (part.picture != NULL) {
			LDrawStepDrawImage(context, part.picture, cell);
		}
		else {
			LDrawStepDrawTextInRect(context, part.name, cell, nameFont, GRAY);
		}
		LDrawStepDrawTextAtPoint(context, part.count, CGPointMake(CGRectGetMinX(cell) + 2.0, CGRectGetMaxY(cell)),
								 countFont, BLACK);
	}

	LDrawStepFontRelease(countFont);
	LDrawStepFontRelease(nameFont);

}//end drawPartsOfStepAtIndex:inContext:


//========== numberRectOfStepAtIndex: ==========================================
///
/// @abstract	The room a step's number takes: under its box on a page of one
///				step, left of it on a page of four.
///
//==============================================================================
- (CGRect) numberRectOfStepAtIndex:(NSUInteger)index
{
	if (index >= self.steps.count) {
		return CGRectZero;
	}

	BookletMetrics	metrics	= MetricsForCapacity(self.capacity);
	CGRect			room	= RoomOfStep(index, self.capacity, self.paperSize);
	CGRect			box		= [self partsRectOfStepAtIndex:index];
	CGFloat			height	= LineHeightForSize(metrics.numberSize);
	CGPoint			point	= room.origin;

	if (self.capacity > 1) {
		point.y += (BandHeight(self.capacity) - BAND_GAP - height) / 2.0;
	}
	else if (CGRectIsEmpty(box) == NO) {
		point.y = CGRectGetMaxY(box) + BAND_GAP;
	}

	return CGRectMake(point.x, point.y, [self numberWidthOfStepAtIndex:index], height);

}//end numberRectOfStepAtIndex:


//========== pictureRectOfStepAtIndex: =========================================
- (CGRect) pictureRectOfStepAtIndex:(NSUInteger)index
{
	CGRect rect = [LDrawStepBookletPage pictureRectOfStepAtIndex:index
													stepsOnAPage:self.capacity
													   paperSize:self.paperSize];

	if (index >= self.steps.count || self.steps[index].keepsPictureClear == NO || CGRectIsEmpty(rect)) {
		return rect;
	}

	CGFloat	labels	= MAX(CGRectGetMaxY([self partsRectOfStepAtIndex:index]),
						  CGRectGetMaxY([self numberRectOfStepAtIndex:index]));
	CGFloat	top		= MAX(CGRectGetMinY(rect), labels + BAND_GAP);

	if (top >= CGRectGetMaxY(rect)) {
		return CGRectZero;
	}
	return CGRectMake(CGRectGetMinX(rect), top, CGRectGetWidth(rect), CGRectGetMaxY(rect) - top);

}//end pictureRectOfStepAtIndex:


//========== drawNumberOfStepAtIndex:inContext: ================================
- (void) drawNumberOfStepAtIndex:(NSUInteger)index inContext:(CGContextRef)context
{
	BookletMetrics	metrics	= MetricsForCapacity(self.capacity);
	LDrawStepFont	font	= LDrawStepFontCreateSystem(metrics.numberSize, LDrawStepFontWeightBold);
	CGRect			rect	= [self numberRectOfStepAtIndex:index];

	LDrawStepDrawTextAtPoint(context, self.steps[index].number, rect.origin, font, BLACK);
	LDrawStepFontRelease(font);

}//end drawNumberOfStepAtIndex:inContext:


//========== drawHeadingInContext: =============================================
///
/// @abstract	Names the submodel the steps build. A page of one step has the
///				name and the note at its top right. A page of four has them in
///				one line in the strip above the steps.
///
//==============================================================================
- (void) drawHeadingInContext:(CGContextRef)context
{
	NSString		*name		= self.modelName ?: @"";
	NSString		*note		= self.buildNote ?: @"";
	LDrawStepFont	 nameFont	= LDrawStepFontCreateSystem(HEADING_SIZE, LDrawStepFontWeightRegular);
	CGFloat			 right		= self.paperSize.width - MARGIN;

	if (self.capacity > 1) {
		LDrawStepFont	noteFont	= LDrawStepFontCreateSystem(HEADING_SIZE, LDrawStepFontWeightBold);
		BOOL			 hasBoth	= (name.length > 0 && note.length > 0);
		NSString		*lead		= hasBoth ? [name stringByAppendingString:@" · "] : name;
		CGFloat			 x			= MARGIN;

		if (lead.length > 0) {
			LDrawStepDrawTextAtPoint(context, lead, CGPointMake(x, MARGIN), nameFont, GRAY);
			x += LDrawStepTextSize(lead, nameFont).width;
		}
		if (note.length > 0) {
			LDrawStepDrawTextAtPoint(context, note, CGPointMake(x, MARGIN), noteFont, BLACK);
		}
		LDrawStepFontRelease(noteFont);
	}
	else {
		LDrawStepFont noteFont = LDrawStepFontCreateSystem(NOTE_SIZE, LDrawStepFontWeightBold);

		if (name.length > 0) {
			CGFloat width = LDrawStepTextSize(name, nameFont).width;

			LDrawStepDrawTextAtPoint(context, name, CGPointMake(right - width, MARGIN), nameFont, GRAY);
		}
		if (note.length > 0) {
			CGFloat width = LDrawStepTextSize(note, noteFont).width;

			LDrawStepDrawTextAtPoint(context, note,
									 CGPointMake(right - width, MARGIN + LineHeightForSize(HEADING_SIZE) + 1.0),
									 noteFont, BLACK);
		}
		LDrawStepFontRelease(noteFont);
	}

	LDrawStepFontRelease(nameFont);

}//end drawHeadingInContext:


//========== drawDividersInContext: ============================================
///
/// @abstract	On a page of four, draws a thin line between the steps.
///
//==============================================================================
- (void) drawDividersInContext:(CGContextRef)context
{
	if (self.capacity <= 1) {
		return;
	}

	CGRect	first	= RoomOfStep(0, self.capacity, self.paperSize);
	CGRect	last	= RoomOfStep(3, self.capacity, self.paperSize);
	CGFloat	x		= CGRectGetMaxX(first) + GUTTER / 2.0;
	CGFloat	y		= CGRectGetMaxY(first) + GUTTER / 2.0;

	LDrawStepSetRGBA(context, DIVIDER);
	CGContextSetLineWidth(context, HAIRLINE);
	CGContextMoveToPoint(context, x, CGRectGetMinY(first));
	CGContextAddLineToPoint(context, x, CGRectGetMaxY(last));
	CGContextMoveToPoint(context, CGRectGetMinX(first), y);
	CGContextAddLineToPoint(context, CGRectGetMaxX(last), y);
	CGContextStrokePath(context);
}


//========== drawInContext: ====================================================
///
/// @abstract	Draws the page. The pictures go first, since a box with many
///				parts may lie over its step's picture.
///
//==============================================================================
- (void) drawInContext:(CGContextRef)context
{
	NSUInteger count = MIN(self.steps.count, self.capacity);

	CGContextSaveGState(context);

	for (NSUInteger index = 0; index < count; index++) {
		CGImageRef	picture	= self.steps[index].picture;
		CGRect		rect	= [self pictureRectOfStepAtIndex:index];

		if (picture != NULL && CGRectIsEmpty(rect) == NO) {
			LDrawStepDrawImage(context, picture, RectOfPictureFittedIn(picture, rect));
		}
	}

	[self drawDividersInContext:context];

	for (NSUInteger index = 0; index < count; index++) {
		[self drawPartsOfStepAtIndex:index inContext:context];
		[self drawNumberOfStepAtIndex:index inContext:context];
	}

	[self drawHeadingInContext:context];
	DrawFolio(context, self.pageNumber, self.paperSize);

	CGContextRestoreGState(context);

}//end drawInContext:

@end


// MARK: - A PAGE OF PARTS -

@implementation LDrawStepBookletPartsPage

//---------- columnsForPaperSize: ------------------------------------[static]--
+ (NSUInteger) columnsForPaperSize:(CGSize)paperSize
{
	CGFloat width = paperSize.width - 2.0 * MARGIN;

	return (NSUInteger)MAX(floor((width + LIST_CELL_GAP) / (LIST_CELL_WIDTH + LIST_CELL_GAP)), 0.0);
}


//---------- rowHeight -----------------------------------------------[static]--
+ (CGFloat) rowHeight
{
	return LIST_PICTURE + LineHeightForSize(LIST_COUNT_SIZE) + LineHeightForSize(LIST_NAME_SIZE);
}


//---------- rowsForPaperSize: ---------------------------------------[static]--
+ (NSUInteger) rowsForPaperSize:(CGSize)paperSize
{
	CGFloat height = paperSize.height - 2.0 * MARGIN - LIST_TITLE_HEIGHT;

	return (NSUInteger)MAX(floor((height + LIST_CELL_GAP) / ([self rowHeight] + LIST_CELL_GAP)), 0.0);
}


//---------- partsOnAPageOfSize: -------------------------------------[static]--
+ (NSUInteger) partsOnAPageOfSize:(CGSize)paperSize
{
	return [self columnsForPaperSize:paperSize] * [self rowsForPaperSize:paperSize];
}


//========== initWithPaperSize: ================================================
- (instancetype) initWithPaperSize:(CGSize)paperSize
{
	self = [super init];
	if (self) {
		self->_paperSize	= paperSize;
		self->_parts		= @[];
	}
	return self;
}


//========== drawInContext: ====================================================
///
/// @abstract	Draws the heading, then the parts in rows: each on a tile of
///				the box's color, with its count and its name under it.
///
//==============================================================================
- (void) drawInContext:(CGContextRef)context
{
	NSUInteger		columns		= [LDrawStepBookletPartsPage columnsForPaperSize:self.paperSize];
	NSUInteger		count		= MIN(self.parts.count, [LDrawStepBookletPartsPage partsOnAPageOfSize:self.paperSize]);
	CGFloat			pitch		= (columns > 0) ? (self.paperSize.width - 2.0 * MARGIN + LIST_CELL_GAP) / columns : 0.0;
	CGFloat			top			= MARGIN + LIST_TITLE_HEIGHT;
	LDrawStepFont	titleFont	= LDrawStepFontCreateSystem(LIST_TITLE_SIZE, LDrawStepFontWeightBold);
	LDrawStepFont	countFont	= LDrawStepFontCreateSystem(LIST_COUNT_SIZE, LDrawStepFontWeightBold);
	LDrawStepFont	nameFont	= LDrawStepFontCreateSystem(LIST_NAME_SIZE, LDrawStepFontWeightRegular);

	CGContextSaveGState(context);

	if (self.title.length > 0) {
		LDrawStepDrawTextAtPoint(context, self.title, CGPointMake(MARGIN, MARGIN), titleFont, BLACK);
	}

	CGFloat rowPitch = [LDrawStepBookletPartsPage rowHeight] + LIST_CELL_GAP;

	for (NSUInteger at = 0; at < count; at++) {
		LDrawStepBookletPart	*part		= self.parts[at];
		CGFloat					 left		= MARGIN + (at % columns) * pitch;
		CGFloat					 y			= top + (at / columns) * rowPitch;
		CGRect					 picture	= CGRectMake(left + LIST_TILE_INSET, y, LIST_PICTURE, LIST_PICTURE);
		CGRect					 tile		= CGRectInset(picture, -LIST_TILE_INSET, 0.0);
		CGFloat					 width		= LIST_CELL_WIDTH - LIST_TILE_INSET;
		CGFloat					 line		= CGRectGetMaxY(picture) + 1.0;

		FillBox(context, tile, LIST_TILE_INSET);
		if (part.picture != NULL) {
			LDrawStepDrawImage(context, part.picture, picture);
		}
		LDrawStepDrawTextAtPoint(context, part.count, CGPointMake(left + LIST_TILE_INSET, line), countFont, BLACK);

		// The name starts where the count does. A long one is cut short.
		NSString	*name	= part.name;
		CGRect		 room	= CGRectMake(left + LIST_TILE_INSET, line + LineHeightForSize(LIST_COUNT_SIZE) - 1.0,
										 width, LineHeightForSize(LIST_NAME_SIZE));
		CGFloat		 wide	= LDrawStepTextSize(name, nameFont).width;

		if (wide <= width) {
			LDrawStepDrawTextAtPoint(context, name, room.origin, nameFont, GRAY);
		}
		else {
			LDrawStepDrawTextInRect(context, name, room, nameFont, GRAY);
		}
	}

	if (self.footnote.length > 0) {
		LDrawStepFont font = LDrawStepFontCreateSystem(FOOTNOTE_SIZE, LDrawStepFontWeightRegular);

		LDrawStepDrawTextAtPoint(context, self.footnote,
								 CGPointMake(MARGIN, self.paperSize.height - MARGIN + BAND_GAP + 2.0), font, GRAY);
		LDrawStepFontRelease(font);
	}
	DrawFolio(context, self.pageNumber, self.paperSize);

	CGContextRestoreGState(context);

	LDrawStepFontRelease(titleFont);
	LDrawStepFontRelease(countFont);
	LDrawStepFontRelease(nameFont);

}//end drawInContext:

@end


// MARK: - THE COVER -

@implementation LDrawStepBookletCover

//---------- pictureRectForPaperSize: --------------------------------[static]--
+ (CGRect) pictureRectForPaperSize:(CGSize)paperSize
{
	if (paperSize.width <= 2.0 * MARGIN || paperSize.height <= 0.0) {
		return CGRectZero;
	}
	return CGRectMake(MARGIN, round(paperSize.height * COVER_PICTURE_TOP),
					  paperSize.width - 2.0 * MARGIN, round(paperSize.height * COVER_PICTURE_HEIGHT));
}


//========== initWithPaperSize: ================================================
- (instancetype) initWithPaperSize:(CGSize)paperSize
{
	self = [super init];
	if (self) {
		self->_paperSize = paperSize;
	}
	return self;
}


//========== dealloc ===========================================================
- (void) dealloc
{
	CGImageRelease(self->_picture);
}


//========== setPicture: =======================================================
- (void) setPicture:(nullable CGImageRef)picture
{
	CGImageRetain(picture);
	CGImageRelease(self->_picture);
	self->_picture = picture;
}


//========== drawInContext: ====================================================
///
/// @abstract	Draws the picture, then the title and the line under it, both
///				in the middle of the paper's width.
///
//==============================================================================
- (void) drawInContext:(CGContextRef)context
{
	CGFloat			top				= round(self.paperSize.height * COVER_TITLE_TOP);
	CGRect			line			= CGRectMake(MARGIN, top, self.paperSize.width - 2.0 * MARGIN,
												 LineHeightForSize(COVER_TITLE_SIZE));
	LDrawStepFont	titleFont		= LDrawStepFontCreateSystem(COVER_TITLE_SIZE, LDrawStepFontWeightBold);
	LDrawStepFont	subtitleFont	= LDrawStepFontCreateSystem(COVER_SUBTITLE_SIZE, LDrawStepFontWeightRegular);

	CGContextSaveGState(context);

	if (self.picture != NULL) {
		LDrawStepDrawImage(context, self.picture, [LDrawStepBookletCover pictureRectForPaperSize:self.paperSize]);
	}
	if (self.title.length > 0) {
		LDrawStepDrawTextInRect(context, self.title, line, titleFont, BLACK);
	}
	if (self.subtitle.length > 0) {
		line.origin.y		+= CGRectGetHeight(line) + BAND_GAP;
		line.size.height	 = LineHeightForSize(COVER_SUBTITLE_SIZE);
		LDrawStepDrawTextInRect(context, self.subtitle, line, subtitleFont, GRAY);
	}

	CGContextRestoreGState(context);

	LDrawStepFontRelease(titleFont);
	LDrawStepFontRelease(subtitleFont);

}//end drawInContext:

@end

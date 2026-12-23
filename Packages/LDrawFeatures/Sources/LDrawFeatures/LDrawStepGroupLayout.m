//==============================================================================
//
//  File:       LDrawStepGroupLayout.m
//  Package:    LDrawFeatures
//
//  Purpose:    Where the steps of a group go on their page.
//
//  Created by Sergey Slobodenyuk on 2026-12-23.
//
//==============================================================================

#import <LDrawFeatures/LDrawStepGroupLayout.h>


/// From this many steps on, a column's spare room goes between its steps
/// only.
static const NSUInteger STEPS_SPREAD_EDGE_TO_EDGE = 3;


@interface LDrawStepGroupSlot ()

@property (nonatomic, readwrite) Point2	listOrigin;
@property (nonatomic, readwrite) Point2	blockOrigin;
@property (nonatomic, readwrite) Box2	rect;

@end


@implementation LDrawStepGroupSlot

//---------- slotWithListSize:blockSize: -----------------------------[static]--
+ (instancetype) slotWithListSize:(Size2)listSize blockSize:(Size2)blockSize
{
	LDrawStepGroupSlot *slot = [[self alloc] initPrivate];

	slot->_listSize		= listSize;
	slot->_blockSize	= blockSize;

	return slot;

}//end slotWithListSize:blockSize:


//========== initPrivate =======================================================
- (instancetype) initPrivate
{
	return [super init];

}//end initPrivate


//========== height ============================================================
- (double) height
{
	return MAX(self.listSize.height, self.blockSize.height);

}//end height

@end


// MARK: -

@implementation LDrawStepGroupLayout

//---------- placeColumns:measures: ----------------------------------[static]--
+ (NSData *) placeColumns:(NSArray<NSArray<LDrawStepGroupSlot *> *> *)columns
				 measures:(LDrawStepGroupMeasures)measures
{
	NSMutableData	*lines		= [NSMutableData data];
	NSUInteger		 count		= columns.count;
	Box2			 box		= measures.box;
	double			 between	= 2.0 * measures.separatorMargin + measures.separatorThickness;
	double			 needed		= between * MAX((double)count - 1.0, 0.0);

	if (count == 0) {
		return lines;
	}

	for (NSArray<LDrawStepGroupSlot *> *column in columns) {
		needed += [self listWidthOfColumn:column gap:measures.listGap] + [self blockWidthOfColumn:column];
	}

	// Spare width goes to the assemblies, the same to each column. With none,
	// the columns are centered over the box.
	double spare	= V2BoxWidth(box) - needed;
	double share	= MAX(spare, 0.0) / (double)count;
	double x		= box.origin.x + MIN(spare, 0.0) / 2.0;

	for (NSUInteger index = 0; index < count; index++) {
		NSArray<LDrawStepGroupSlot *>	*column		= columns[index];
		double							 listWidth	= [self listWidthOfColumn:column gap:measures.listGap];
		double							 blockWidth	= [self blockWidthOfColumn:column] + share;

		[self placeColumn:column
					  atX:x
				listWidth:listWidth
			   blockWidth:blockWidth
				 measures:measures];

		x += listWidth + blockWidth;

		if (index + 1 < count) {
			Box2 line = V2MakeBox(x + measures.separatorMargin, box.origin.y,
								  measures.separatorThickness, V2BoxHeight(box));

			[lines appendBytes:&line length:sizeof(Box2)];
			x += between;
		}
	}

	return lines;

}//end placeColumns:measures:


//---------- placeColumn:atX:listWidth:blockWidth:measures: ----------[static]--
///
/// @abstract	Places the steps of one column down the box.
///
/// @discussion	`listWidth` has the gap beside the lists in it.
///
//------------------------------------------------------------------------------
+ (void) placeColumn:(NSArray<LDrawStepGroupSlot *> *)column
				 atX:(double)x
		   listWidth:(double)listWidth
		  blockWidth:(double)blockWidth
			measures:(LDrawStepGroupMeasures)measures
{
	NSUInteger	count	= column.count;
	Box2		box		= measures.box;
	double		needed	= measures.rowGap * MAX((double)count - 1.0, 0.0);

	for (LDrawStepGroupSlot *slot in column) {
		needed += [slot height];
	}

	double spare	= V2BoxHeight(box) - needed;
	double gap		= measures.rowGap;
	double y		= box.origin.y;

	if (spare <= 0.0) {
		y += spare / 2.0;
	}
	else if (count >= STEPS_SPREAD_EDGE_TO_EDGE) {
		gap += spare / ((double)count - 1.0);
	}
	else {
		double room = spare / ((double)count + 1.0);

		y	+= room;
		gap	+= room;
	}

	for (LDrawStepGroupSlot *slot in column) {
		double height = [slot height];

		slot.rect			= V2MakeBox(x, y, listWidth + blockWidth, height);
		slot.listOrigin		= V2Make(x, y);
		slot.blockOrigin	= V2Make(x + listWidth + (blockWidth - slot.blockSize.width) / 2.0,
									 y + (height - slot.blockSize.height) / 2.0);

		y += height + gap;
	}

}//end placeColumn:atX:listWidth:blockWidth:measures:


//---------- listWidthOfColumn:gap: ----------------------------------[static]--
///
/// @abstract	The width of the widest list of a column with the gap beside
/// 			it, or 0 for a column that shows no list.
///
//------------------------------------------------------------------------------
+ (double) listWidthOfColumn:(NSArray<LDrawStepGroupSlot *> *)column gap:(double)gap
{
	double width = 0.0;

	for (LDrawStepGroupSlot *slot in column) {
		width = MAX(width, slot.listSize.width);
	}

	return (width > 0.0) ? width + gap : 0.0;

}//end listWidthOfColumn:gap:


//---------- blockWidthOfColumn: -------------------------------------[static]--
+ (double) blockWidthOfColumn:(NSArray<LDrawStepGroupSlot *> *)column
{
	double width = 0.0;

	for (LDrawStepGroupSlot *slot in column) {
		width = MAX(width, slot.blockSize.width);
	}

	return width;

}//end blockWidthOfColumn:

@end

//==============================================================================
//
//  File:       LDrawStepTurnSign.m
//  Package:    LDrawStepRendering
//
//  Purpose:    The sign that asks the reader to turn the model.
//
//              Everything is drawn in a square one unit wide, y down, and
//              scaled to the room the page gives the sign.
//
//  Created by Sergey Slobodenyuk on 2026-12-27.
//
//==============================================================================

#import "LDrawStepTurnSign.h"

#import "LDrawStepDrawing.h"


static const double GROUND_RGBA[4]	= { 1.0, 1.0, 1.0, 1.0 };
static const double INK_RGBA[4]		= { 0.0, 0.0, 0.0, 1.0 };

/// The frame round the sign.
static const CGFloat BORDER_WIDTH	= 0.024;
static const CGFloat CORNER_RADIUS	= 0.12;

/// A ring's line, and an arrow's head along the ring and across it.
static const CGFloat RING_WIDTH			= 0.062;
static const CGFloat ARROW_HEAD_LENGTH	= 0.147;
static const CGFloat ARROW_HEAD_WIDTH	= 0.2;


//========== DrawRing() ========================================================
///
/// @abstract	Draws a ring that is open in one place, with an arrow's head at
/// 			the end of it.
///
/// @discussion	The angles grow clockwise from the ring's right end, and the ring
/// 			runs the other way. `along` is the way the arrow points.
///
//==============================================================================
static void DrawRing(CGContextRef context, CGPoint middle, CGSize radii, CGFloat from, CGFloat to,
					 CGPoint tip, CGVector along)
{
	CGMutablePathRef	ring	= CGPathCreateMutable();
	CGAffineTransform	oval	= CGAffineTransformMake(radii.width, 0.0, 0.0, radii.height, middle.x, middle.y);
	CGPoint				base	= CGPointMake(tip.x - along.dx * ARROW_HEAD_LENGTH,
											  tip.y - along.dy * ARROW_HEAD_LENGTH);
	CGFloat				half	= ARROW_HEAD_WIDTH / 2.0;

	CGPathAddArc(ring, &oval, 0.0, 0.0, 1.0, from * M_PI / 180.0, to * M_PI / 180.0, true);
	CGContextBeginPath(context);
	CGContextAddPath(context, ring);
	CGContextSetLineWidth(context, RING_WIDTH);
	CGContextStrokePath(context);
	CGPathRelease(ring);

	CGContextBeginPath(context);
	CGContextMoveToPoint(context, tip.x, tip.y);
	CGContextAddLineToPoint(context, base.x - along.dy * half, base.y + along.dx * half);
	CGContextAddLineToPoint(context, base.x + along.dy * half, base.y - along.dx * half);
	CGContextClosePath(context);
	CGContextFillPath(context);
}


//========== LDrawStepDrawTurnSign() ===========================================
void LDrawStepDrawTurnSign(CGContextRef context, CGRect rect)
{
	if (CGRectIsEmpty(rect)) {
		return;
	}

	CGRect ground = CGRectInset(CGRectMake(0.0, 0.0, 1.0, 1.0), BORDER_WIDTH / 2.0, BORDER_WIDTH / 2.0);

	CGContextSaveGState(context);
	CGContextTranslateCTM(context, CGRectGetMinX(rect), CGRectGetMinY(rect));
	CGContextScaleCTM(context, CGRectGetWidth(rect), CGRectGetHeight(rect));
	CGContextSetLineCap(context, kCGLineCapButt);

	LDrawStepSetRGBA(context, GROUND_RGBA);
	LDrawStepAddRoundedRect(context, ground, CORNER_RADIUS);
	CGContextFillPath(context);
	LDrawStepSetRGBA(context, INK_RGBA);
	LDrawStepAddRoundedRect(context, ground, CORNER_RADIUS);
	CGContextSetLineWidth(context, BORDER_WIDTH);
	CGContextStrokePath(context);

	// The tall ring ends in an arrow down, the wide one in an arrow to the
	// right.
	DrawRing(context, CGPointMake(0.482, 0.496), CGSizeMake(0.144, 0.416), 152.0, -171.0,
			 CGPointMake(0.338, 0.567), CGVectorMake(0.0, 1.0));
	DrawRing(context, CGPointMake(0.497, 0.481), CGSizeMake(0.395, 0.152), 62.0, -262.0,
			 CGPointMake(0.565, 0.635), CGVectorMake(1.0, 0.0));

	CGContextRestoreGState(context);
}

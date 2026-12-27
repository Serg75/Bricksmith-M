//==============================================================================
//
//  File:       LDrawStepGroupPresentation.m
//  Package:    LDrawFeatures
//
//  Purpose:    Everything a host draws for the page of a group of steps.
//
//  Created by Sergey Slobodenyuk on 2026-12-23.
//
//==============================================================================

#import <LDrawFeatures/LDrawStepGroupPresentation.h>

#import <LDrawFeatures/LDrawStepGroupPlan.h>

#import <LDrawCore/LDrawModel.h>
#import <LDrawCore/LDrawStep.h>
#import <LDrawCore/LDrawUtilities.h>
#import <LDrawCore/LPubCalloutMargins.h>
#import <LDrawCore/LPubCalloutSeparator.h>
#import <LDrawCore/LPubModelScale.h>
#import <LDrawCore/LPubPliConstrain.h>

#import <LDrawFeatures/LDrawStepCalloutBox.h>
#import <LDrawFeatures/LDrawStepGroup.h>
#import <LDrawFeatures/LDrawStepGroupLayout.h>
#import <LDrawFeatures/LDrawStepPartListLayout.h>
#import <LDrawFeatures/LDrawStepPartListPolicy.h>
#import <LDrawFeatures/LDrawStepPartListPresentation.h>

#import "LDrawStepCalloutContent.h"
#import "LDrawStepPartListInternal.h"
#import "LDrawStepStyleInternal.h"


/// The size of a picture with nothing to measure, in LDU.
static const double FALLBACK_EXTENT_LDU = 40.0;

/// How many times the lists of a page too wide for its paper are packed
/// narrower.
static const NSUInteger	NARROWING_ROUNDS		= 4;

/// How many heights are tried for one list, from the one it has to the one
/// that stacks its parts, until it is narrow enough.
static const NSUInteger	NARROWING_TRIES			= 4;

/// The room a callout's box has past each side of its step's assembly, more
/// than its own size, in page inches. It is enough for an arrow.
static const double CALLOUT_ROOM_INCHES = 1.0;


@interface LDrawStepGroupCell ()
{
@public
	/// The step's view of the model, and how big it draws it.
	Matrix4		 view;
	double		 pointsPerLDU;

	/// The picture's size, and the point of the turned model in its middle.
	Size2		 pictureSize;
	Point3		 pictureCenter;

	/// The points the assembly reaches furthest out to, as Point3 values of the
	/// model. Kept until the page is laid out.
	NSData		*assemblyPoints;

	/// Where the assembly sits in the box around it and its callouts.
	Point2		 assemblyOffset;
	Box2		 assemblyRect;

	/// The height the list is packed to, in inches. 0 packs it as the file
	/// says.
	double		 listInches;

	/// Where each callout's box is from the assembly's corner, as Point2
	/// values, once the boxes the file gives no place are put. Nil before.
	NSData		*calloutOffsets;

	LDrawStepGroupSlot *slot;
}

@property (nonatomic, readwrite) Box2							 rect;
@property (nonatomic, readwrite) LDrawStepPartListPresentation	*presentation;
@property (nonatomic, readwrite) LDrawStepCalloutPicture		*assemblyPicture;
@property (nonatomic, readwrite, nullable) LDrawStepCalloutPicture *listPicture;
@property (nonatomic, readwrite, copy) NSArray<NSData *>		*calloutArrows;

@end


@implementation LDrawStepGroupCell

//========== initWithStep:stepIndex: ===========================================
- (instancetype) initWithStep:(LDrawStep *)step stepIndex:(NSUInteger)stepIndex
{
	self = [super init];
	if (self) {
		self->_step				= step;
		self->_stepIndex		= stepIndex;
		self->_calloutArrows	= @[];
		self->view				= IdentityMatrix4;
	}
	return self;

}//end initWithStep:stepIndex:


//========== viewPointForModelPoint: ===========================================
///
/// @abstract	Where a point of the step's model is drawn in the view.
///
/// @discussion	The picture shows the turned model with `pictureCenter` in its
/// 			middle.
///
//==============================================================================
- (Point2) viewPointForModelPoint:(Point3)point
{
	Point3 turned = V3MulPointByProjMatrix(point, self->view);
	Point2 middle = V2BoxMid(self->assemblyRect);

	return V2Make(middle.x + (turned.x - self->pictureCenter.x) * self->pointsPerLDU,
				  middle.y + (turned.y - self->pictureCenter.y) * self->pointsPerLDU);

}//end viewPointForModelPoint:

@end


// MARK: -

@implementation LDrawStepGroupPresentation
{
	/// The room the page gives the steps.
	LDrawStepGroupMeasures measures;

	/// The room a step's number takes, as wide as the widest of the page's,
	/// and the room between it and the step's list. The size is zero when
	/// the host shows no step numbers.
	Size2	numberSize;
	double	numberGap;
}

//---------- presentationForGroup:host:pageNumbers: ------------------[static]--
+ (nullable instancetype) presentationForGroup:(LDrawStepGroup *)group
										  host:(LDrawStepGroupHostState)host
								   pageNumbers:(nullable LDrawStepPageNumbers *)pageNumbers
{
	LDrawModel *model = group.model;

	if (model == nil || group.steps.count == 0 || host.pointsPerPageInch <= 0.0) {
		return nil;
	}

	__block LDrawStepGroupPresentation *presentation = nil;

	// The many lookups of one layout walk the file once.
	[LDrawStepPartListPolicy performWithCachedLookups:^{
		presentation = [[self alloc] initWithGroup:group model:model host:host pageNumbers:pageNumbers
									 measuringOnly:NO];
	}];

	return presentation;

}//end presentationForGroup:host:pageNumbers:


//---------- planFillingPagesOfModel:host:maximumColumns: ------------[static]--
///
/// @abstract	The pages of a model's steps when its pages of one step are
/// 			filled with as many steps as fit.
///
/// @discussion	Every printed step is measured as a step of one group, with
/// 			its list packed as the file says. A page that holds several
/// 			steps already is kept.
///
//------------------------------------------------------------------------------
+ (nullable LDrawStepGroupPlan *) planFillingPagesOfModel:(nullable LDrawModel *)model
													 host:(LDrawStepGroupHostState)host
										   maximumColumns:(NSUInteger)maximumColumns
{
	LDrawStepGroup *group = [LDrawStepGroup groupOfPrintedStepsOfModel:model];

	if (model == nil || group.steps.count == 0 || host.pointsPerPageInch <= 0.0) {
		return nil;
	}

	__block LDrawStepGroupPresentation *measured = nil;

	[LDrawStepPartListPolicy performWithCachedLookups:^{
		measured = [[self alloc] initWithGroup:group model:model host:host pageNumbers:nil measuringOnly:YES];
	}];

	if (measured == nil) {
		return nil;
	}

	NSMutableArray<LDrawStepGroupSlot *> *slots = [NSMutableArray array];

	for (LDrawStepGroupCell *cell in measured.cells) {
		[slots addObject:cell->slot];
	}

	return [[LDrawStepGroupPlan planOfModel:model] planByFillingSinglePagesWithSlots:slots
																			measures:measured->measures
																	  maximumColumns:maximumColumns];

}//end planFillingPagesOfModel:host:maximumColumns:


//========== initWithGroup:model:host:pageNumbers:measuringOnly: ===============
///
/// @abstract	Lays the steps of a group out on their page. When only
/// 			measuring, the steps get their sizes and no places.
///
//==============================================================================
- (nullable instancetype) initWithGroup:(LDrawStepGroup *)group
								  model:(LDrawModel *)model
								   host:(LDrawStepGroupHostState)host
							pageNumbers:(nullable LDrawStepPageNumbers *)pageNumbers
						  measuringOnly:(BOOL)measuringOnly
{
	self = [super init];
	if (self == nil) {
		return nil;
	}

	self->_group				= group;
	self->_pointsPerPageInch	= host.pointsPerPageInch;
	self->_separatorRects		= [NSData data];
	self->_separatorColor		= LPubColorBlack;

	NSMutableArray<LDrawStepGroupCell *>	*cells		= [NSMutableArray array];
	NSArray<LDrawStep *>					*steps		= group.steps;
	NSArray<NSNumber *>						*indexes	= group.stepIndexes;

	for (NSUInteger index = 0; index < steps.count; index++) {
		LDrawStepGroupCell *cell = [[LDrawStepGroupCell alloc] initWithStep:steps[index]
																  stepIndex:indexes[index].unsignedIntegerValue];

		// First with the assembly anywhere, to learn the sizes.
		[self measureCell:cell inModel:model host:host];
		[self layOutCell:cell inModel:model host:host pageNumbers:pageNumbers];
		[cells addObject:cell];
	}

	self->_cells = cells;

	LDrawStepPartListPresentation *first = cells.firstObject.presentation;

	if (first.isOnPage == NO) {
		return nil;
	}

	// The numbers of a page share a width, so its lists start in line.
	for (LDrawStepGroupCell *cell in cells) {
		if (cell.presentation.stepNumber != nil) {
			Size2 size = cell.presentation.stepNumberRect.size;

			self->numberSize = V2MakeSize(MAX(self->numberSize.width, size.width),
										  MAX(self->numberSize.height, size.height));
		}
	}

	self->_pageRect			= first.pageRect;
	self->_hasPageColor		= first.hasPageColor;
	self->_pageColor		= first.pageColor;
	self->_pageNumber		= first.pageNumber;
	self->_pageNumberRect	= first.pageNumberRect;
	self->_pageNumberText	= first.pageNumberText;
	self->_outlineWidth		= first.outlineWidth;

	[self readMeasuresWithPageMargins:[first pageMargins] inModel:model];

	if (measuringOnly) {
		for (LDrawStepGroupCell *cell in cells) {
			[self measureBlockOfCell:cell];
		}
		return self;
	}

	[self placeCellsInModel:model host:host pageNumbers:pageNumbers];

	// Then with every piece where the page has it.
	for (LDrawStepGroupCell *cell in cells) {
		cell->assemblyRect	= V2MakeBox(cell->slot.blockOrigin.x + cell->assemblyOffset.x,
										cell->slot.blockOrigin.y + cell->assemblyOffset.y,
										cell->pictureSize.width, cell->pictureSize.height);
		cell.rect			= cell->slot.rect;

		[self layOutCell:cell inModel:model host:host pageNumbers:pageNumbers];
		[self makePicturesOfCell:cell inModel:model];
	}

	[self placeTurnSigns];

	return self;

}//end initWithGroup:model:host:pageNumbers:measuringOnly:


// MARK: - THE STEPS -


//========== measureCell:inModel:host: =========================================
///
/// @abstract	Finds the step's view of the model, and how big its picture is.
///
/// @discussion	Measured by the points the parts reach furthest out to, as the
/// 			view sees them.
///
//==============================================================================
- (void) measureCell:(LDrawStepGroupCell *)cell inModel:(LDrawModel *)model host:(LDrawStepGroupHostState)host
{
	__block NSData *outline = nil;

	[LDrawStepPartList performShowingStep:cell.step ofModel:model block:^{
		double modelScale = [LDrawStepPartListPolicy modelScaleForBranch:LPubModelScaleBranchAssembly
																 inModel:model];

		cell->pointsPerLDU	= host.pointsPerPageInch * [LPubModelScale inchesPerLDU] * modelScale;
		// The angle the step is printed at, which is not the list's.
		cell->view			= [LDrawStepPartListLayout viewTransformForAngle:
							   [LDrawStepPartListPolicy viewingAngleForVisibleStepOfModel:model]];
		outline				= [LDrawStepPartListPolicy assemblyOutlinePointsInModel:model];
	}];

	const Point3	*points	= outline.bytes;
	NSUInteger		 count	= outline.length / sizeof(Point3);
	Box3			 box	= InvalidBox;

	for (NSUInteger index = 0; index < count; index++) {
		box = V3UnionBoxAndPoint(box, V3MulPointByProjMatrix(points[index], cell->view));
	}

	if (count == 0) {
		double half = FALLBACK_EXTENT_LDU / 2.0;

		box.min = V3Make(-half, -half, -half);
		box.max = V3Make(half, half, half);
	}

	cell->assemblyPoints	= outline;
	cell->pictureCenter	= V3Midpoint(box.min, box.max);
	cell->pictureSize	= V2MakeSize(MAX(box.max.x - box.min.x, 1.0) * cell->pointsPerLDU,
									 MAX(box.max.y - box.min.y, 1.0) * cell->pointsPerLDU);
	cell->assemblyRect	= V2MakeBox(0.0, 0.0, cell->pictureSize.width, cell->pictureSize.height);

}//end measureCell:inModel:host:


//========== layOutCell:inModel:host:pageNumbers: ==============================
///
/// @abstract	Lays the step out as a page of one step is, with its assembly
/// 			and its list where the cell has them.
///
//==============================================================================
- (void) layOutCell:(LDrawStepGroupCell *)cell
			inModel:(LDrawModel *)model
			   host:(LDrawStepGroupHostState)host
		pageNumbers:(nullable LDrawStepPageNumbers *)pageNumbers
{
	LDrawStepPartListHostState state = {0};

	state.viewSize			= host.viewSize;
	state.assemblyScale		= cell->pointsPerLDU;
	state.pageCenterInView	= host.pageCenterInView;
	state.assemblyRect		= cell->assemblyRect;
	state.pageNumberRect	= ZeroBox2;

	// The list is held where the page puts it, not where the file's own
	// line would. The step's number stands at its left.
	Point2 corner = (cell->slot != nil) ? cell->slot.listOrigin : ZeroPoint2;

	state.hasListPreview	= YES;
	state.listPreviewOrigin	= V2Make(corner.x + [self numberRoom], corner.y);

	if (self->numberSize.width > 0.0) {
		state.hasStepNumberRect	= YES;
		state.stepNumberRect	= V2MakeBox(corner.x, corner.y, self->numberSize.width, self->numberSize.height);
	}

	if (cell->listInches > 0.0) {
		state.hasPreview	= YES;
		state.previewAxis	= LPubPliAxisHeight;
		state.previewInches	= cell->listInches;
	}

	[LDrawStepPartList performShowingStep:cell.step ofModel:model block:^{
		cell.presentation = [LDrawStepPartListPresentation presentationForModel:model
																		   host:state
																	pageNumbers:pageNumbers];
	}];

	[self placeUnplacedCalloutsOfCell:cell];

}//end layOutCell:inModel:host:pageNumbers:


//========== placeUnplacedCalloutsOfCell: ======================================
///
/// @abstract	Puts the callouts the file gives no place beside the cell's
/// 			assembly, where the host places such boxes.
///
/// @discussion	They are put once, with room on every side of the assembly.
/// 			Every later layout of the cell keeps them that far from the
/// 			assembly's corner, so the box around the step stays the size
/// 			it was measured at.
///
//==============================================================================
- (void) placeUnplacedCalloutsOfCell:(LDrawStepGroupCell *)cell
{
	LDrawStepPartListPresentation	*presentation	= cell.presentation;
	NSArray<LDrawStepCalloutBox *>	*boxes			= presentation.calloutBoxes;
	Point2							 corner			= cell->assemblyRect.origin;

	if (presentation.hasCalloutBoxesPlacedAutomatically == NO) {
		return;
	}

	const Point2	*offsets	= cell->calloutOffsets.bytes;
	NSUInteger		 kept		= cell->calloutOffsets.length / sizeof(Point2);

	if (kept == boxes.count) {
		for (NSUInteger index = 0; index < boxes.count; index++) {
			if (boxes[index].isPlacedAutomatically) {
				[boxes[index] followTo:V2Add(corner, offsets[index]) submodelShift:ZeroPoint2];
			}
		}
		return;
	}

	NSMutableArray<NSData *>	*places	= [NSMutableArray array];
	double						 reach	= 0.0;

	for (LDrawStepCalloutBox *box in boxes) {
		NSMutableData	*drawn	= [NSMutableData data];
		Point2			 middle	= [cell viewPointForModelPoint:box.placementsMiddle];
		Box2			 place	= V2MakeBox(middle.x, middle.y, 0.0, 0.0);

		[drawn appendBytes:&place length:sizeof(Box2)];

		for (NSUInteger index = 0; index < box.tipCount; index++) {
			Point2 tip = [cell viewPointForModelPoint:[box tipModelPointAtIndex:index]];

			place = V2MakeBox(tip.x, tip.y, 0.0, 0.0);
			[drawn appendBytes:&place length:sizeof(Box2)];
		}
		[places addObject:drawn];

		if (box.isPlacedAutomatically) {
			reach = MAX(reach, MAX(V2BoxWidth(box.frameRect), V2BoxHeight(box.frameRect)));
		}
	}

	reach += CALLOUT_ROOM_INCHES * presentation.pointsPerPageInch;

	[presentation placeCalloutBoxesAroundAssembly:cell->assemblyRect
										  outline:nil
											 from:places
											   to:places
										   inRoom:V2BoxInset(cell->assemblyRect, -reach, -reach)
										listFrame:ZeroBox2
								  pageNumberFrame:ZeroBox2
									  arrangement:nil];

	NSMutableData *found = [NSMutableData data];

	for (LDrawStepCalloutBox *box in boxes) {
		Point2 offset = V2Sub(box.frameRect.origin, corner);

		[found appendBytes:&offset length:sizeof(Point2)];
	}

	cell->calloutOffsets = found;

}//end placeUnplacedCalloutsOfCell:


//========== readMeasuresWithPageMargins:inModel: ==============================
///
/// @abstract	Reads the room the page gives the steps, and the line between
/// 			its columns.
///
//==============================================================================
- (void) readMeasuresWithPageMargins:(Size2)pageMargins inModel:(LDrawModel *)model
{
	LDrawStep	*firstStep	= self->_cells.firstObject.step;
	double		 unit		= [LDrawStepPartListPolicy inchesPerUnitInModel:model];
	double		 scale		= self->_pointsPerPageInch;

	LDrawStepStyleLookup lookup = ^id (BOOL (NS_NOESCAPE ^matching)(LDrawDirective *)) {
		return [LDrawStepPartListPolicy directiveInForceForStep:firstStep excluding:nil matching:matching];
	};

	Size2 margins	= LDrawStepReadMargins(lookup, LPubStyleBranchStepGroup, LPubCalloutPartBox, unit);
	Size2 list		= LDrawStepReadMargins(lookup, LPubStyleBranchStepGroup, LPubCalloutPartPartsList, unit);
	Size2 assembly	= LDrawStepReadMargins(lookup, LPubStyleBranchStepGroup, LPubCalloutPartAssembly, unit);

	LPubCalloutSeparator *separator = lookup(^BOOL(LDrawDirective *directive) {
		return [directive isKindOfClass:[LPubCalloutSeparator class]]
			&& ((LPubCalloutSeparator *)directive).branch == LPubStyleBranchStepGroup;
	});

	// LPub3D's own line is in inches whatever unit the file is in.
	double lineUnit = (separator != nil) ? unit : 1.0;

	separator = separator ?: [LPubCalloutSeparator new];

	self->measures.box					= V2BoxInset(self->_pageRect,
													 MAX(pageMargins.width, margins.width / 2.0) * scale,
													 MAX(pageMargins.height, margins.height / 2.0) * scale);
	self->measures.listGap				= (list.width + assembly.width) * scale;
	self->numberGap						= list.width * scale;
	self->measures.rowGap				= MAX(list.height, assembly.height) * scale;
	self->measures.separatorMargin		= separator.margins.width * lineUnit * scale;
	self->measures.separatorThickness	= separator.thickness * lineUnit * scale;

	self->_contentRect		= self->measures.box;
	self->_separatorColor	= separator.color;

}//end readMeasuresWithPageMargins:inModel:


//========== placeCellsInModel:host:pageNumbers: ===============================
///
/// @abstract	Gives each step its place on the page.
///
/// @discussion	Columns wider than the paper have their widest lists packed
/// 			taller and narrower first. LPub3D packs a list taller than this
/// 			package does, and its pages are laid out for lists that narrow.
///
//==============================================================================
- (void) placeCellsInModel:(LDrawModel *)model
					  host:(LDrawStepGroupHostState)host
			   pageNumbers:(nullable LDrawStepPageNumbers *)pageNumbers
{
	NSMutableArray<NSArray<LDrawStepGroupCell *> *> *cellColumns = [NSMutableArray array];

	for (NSArray<LDrawStep *> *column in self->_group.columns) {
		NSMutableArray<LDrawStepGroupCell *> *cells = [NSMutableArray array];

		for (LDrawStep *step in column) {
			LDrawStepGroupCell *cell = [self cellOfStep:step];

			if (cell != nil) {
				[self measureBlockOfCell:cell];
				[cells addObject:cell];
			}
		}
		if (cells.count > 0) {
			[cellColumns addObject:cells];
		}
	}

	for (NSUInteger round = 0; round < NARROWING_ROUNDS; round++) {
		if ([self narrowListsOfColumns:cellColumns measures:self->measures inModel:model host:host
						   pageNumbers:pageNumbers] == NO) {
			break;
		}
	}

	NSMutableArray<NSMutableArray<LDrawStepGroupSlot *> *> *columns = [NSMutableArray array];

	for (NSArray<LDrawStepGroupCell *> *cells in cellColumns) {
		NSMutableArray<LDrawStepGroupSlot *> *slots = [NSMutableArray array];

		for (LDrawStepGroupCell *cell in cells) {
			[slots addObject:cell->slot];
		}
		[columns addObject:slots];
	}

	self->_separatorRects	= [LDrawStepGroupLayout placeColumns:columns measures:self->measures];

	NSMutableArray<LDrawStepGroupSlot *>	*slots	= [NSMutableArray array];
	NSMutableArray<NSNumber *>				*sizes	= [NSMutableArray array];

	for (NSArray<LDrawStepGroupSlot *> *column in columns) {
		[slots addObjectsFromArray:column];
		[sizes addObject:@(column.count)];
	}

	self->_fitsPage = [LDrawStepGroupPlan columns:sizes fitForSlots:slots measures:self->measures];

}//end placeCellsInModel:host:pageNumbers:


//========== narrowListsOfColumns:measures:inModel:host:pageNumbers: ===========
///
/// @abstract	Packs the lists of the column with the widest ones narrower,
/// 			when the columns are wider than the room they have. YES when a
/// 			list became narrower.
///
//==============================================================================
- (BOOL) narrowListsOfColumns:(NSArray<NSArray<LDrawStepGroupCell *> *> *)columns
					 measures:(LDrawStepGroupMeasures)measures
					  inModel:(LDrawModel *)model
						 host:(LDrawStepGroupHostState)host
				  pageNumbers:(nullable LDrawStepPageNumbers *)pageNumbers
{
	double								 needed		= 0.0;
	double								 widest		= 0.0;
	NSArray<LDrawStepGroupCell *>		*crowded	= nil;

	for (NSArray<LDrawStepGroupCell *> *cells in columns) {
		double list		= 0.0;
		double block	= 0.0;

		for (LDrawStepGroupCell *cell in cells) {
			list	= MAX(list, cell->slot.listSize.width);
			block	= MAX(block, cell->slot.blockSize.width);
		}

		needed += block + ((list > 0.0) ? list + measures.listGap : 0.0);

		if (list > widest) {
			widest	= list;
			crowded	= cells;
		}
	}

	if (columns.count > 1) {
		needed += (double)(columns.count - 1) * (2.0 * measures.separatorMargin + measures.separatorThickness);
	}

	double excess = needed - V2BoxWidth(measures.box);

	if (excess <= 0.5 || crowded == nil) {
		return NO;
	}

	double	target		= widest - excess;
	BOOL	narrowed	= NO;

	for (LDrawStepGroupCell *cell in crowded) {
		Size2	before	= cell->slot.listSize;
		Size2	frame	= cell.presentation.frameRect.size;
		double	tallest	= cell.presentation.layout.tallestFrameHeight;

		// A list as tall as it can be has its parts in one stack already.
		if (before.width <= target || tallest <= frame.height + 0.5) {
			continue;
		}

		// A taller list packs its parts in fewer columns, at their full size.
		for (NSUInteger attempt = 1; attempt <= NARROWING_TRIES; attempt++) {
			// A point over, so rounding does not leave the height just short.
			double height = frame.height + (tallest - frame.height) * (double)attempt / (double)NARROWING_TRIES
							+ 1.0;

			// Measured as the first time: with the assembly anywhere.
			cell->listInches	= height / self->_pointsPerPageInch;
			cell->slot			= nil;

			[self layOutCell:cell inModel:model host:host pageNumbers:pageNumbers];

			if (V2BoxWidth(cell.presentation.frameRect) + [self numberRoom] <= target + 0.5) {
				break;
			}
		}

		[self measureBlockOfCell:cell];

		narrowed = narrowed || (cell->slot.listSize.width < before.width - 0.5);
	}

	return narrowed;

}//end narrowListsOfColumns:measures:inModel:host:pageNumbers:


//========== measureBlockOfCell: ===============================================
///
/// @abstract	Makes the cell's slot: the size of its list, and of the box
/// 			around its assembly and the callouts placed against it.
///
//==============================================================================
- (void) measureBlockOfCell:(LDrawStepGroupCell *)cell
{
	Box2	assembly	= cell->assemblyRect;
	Point2	minimum		= assembly.origin;
	Point2	maximum		= V2Make(V2BoxMaxX(assembly), V2BoxMaxY(assembly));

	for (LDrawStepCalloutBox *box in cell.presentation.calloutBoxes) {
		Box2 frame = box.frameRect;

		if (box.isPlacedAgainstAssembly) {
			minimum = V2Make(MIN(minimum.x, V2BoxMinX(frame)), MIN(minimum.y, V2BoxMinY(frame)));
			maximum = V2Make(MAX(maximum.x, V2BoxMaxX(frame)), MAX(maximum.y, V2BoxMaxY(frame)));
		}
	}

	Size2 block	= V2MakeSize(maximum.x - minimum.x, maximum.y - minimum.y);
	Size2 list	= cell.presentation.frameRect.size;

	// The step's number stands at the left of its list, or alone.
	if (self->numberSize.width > 0.0) {
		list.width	= (list.width > 0.0) ? [self numberRoom] + list.width : self->numberSize.width;
		list.height	= MAX(list.height, self->numberSize.height);
	}

	cell->assemblyOffset	= V2Make(assembly.origin.x - minimum.x, assembly.origin.y - minimum.y);
	cell->slot				= [LDrawStepGroupSlot slotWithListSize:list blockSize:block];

}//end measureBlockOfCell:


//========== numberRoom ========================================================
///
/// @abstract	The room a step's number takes at the left of its list, with
/// 			the gap between them. 0 when the host shows no step numbers.
///
//==============================================================================
- (double) numberRoom
{
	return (self->numberSize.width > 0.0) ? self->numberSize.width + self->numberGap : 0.0;

}//end numberRoom


//========== makePicturesOfCell:inModel: =======================================
///
/// @abstract	Makes the cell's pictures and its callouts' arrows, once it is
/// 			laid out in place.
///
//==============================================================================
- (void) makePicturesOfCell:(LDrawStepGroupCell *)cell inModel:(LDrawModel *)model
{
	LDrawColor		*color	= [model placedColor];
	NSMutableString	*key	= [NSMutableString stringWithFormat:@"group|%p|%lu",
							   model, (unsigned long)cell.stepIndex];

	if (color != nil) {
		[key appendFormat:@"|%@", [LDrawUtilities outputStringForColor:color]];
	}

	LDrawStepCalloutAppendRotation(key, cell->view);

	cell.assemblyPicture = [[LDrawStepCalloutPicture alloc] initWithRect:cell->assemblyRect
																assembly:model
															 throughStep:cell.stepIndex
													  ghostsEarlierSteps:YES
														   viewTransform:cell->view
																   color:color
														  zoomPercentage:cell->pointsPerLDU * 100.0
																  center:cell->pictureCenter
															  subjectKey:key];
	cell.listPicture = cell.presentation.listPicture;

	NSMutableArray<NSData *> *arrowsByBox = [NSMutableArray array];

	for (LDrawStepCalloutBox *box in cell.presentation.calloutBoxes) {
		NSMutableData				*middles	= [NSMutableData data];
		NSMutableArray<NSData *>	*outlines	= [NSMutableArray array];

		for (NSUInteger index = 0; index < box.tipCount; index++) {
			Point2			 middle		= [cell viewPointForModelPoint:[box tipModelPointAtIndex:index]];
			NSData			*reached	= [box tipOutlinePointsAtIndex:index];
			const Point3	*points		= reached.bytes;
			NSUInteger		 count		= reached.length / sizeof(Point3);
			NSMutableData	*outline	= [NSMutableData dataWithCapacity:count * sizeof(Point2)];

			for (NSUInteger pointIndex = 0; pointIndex < count; pointIndex++) {
				Point2 point = [cell viewPointForModelPoint:points[pointIndex]];

				[outline appendBytes:&point length:sizeof(Point2)];
			}

			[middles appendBytes:&middle length:sizeof(Point2)];
			[outlines addObject:outline];
		}
		[arrowsByBox addObject:[box arrowsToMiddles:middles outlines:outlines]];
	}

	cell.calloutArrows = arrowsByBox;

}//end makePicturesOfCell:inModel:


// MARK: - THE SIGNS OF TURNED STEPS -


//========== placeTurnSigns ====================================================
///
/// @abstract	Puts the sign of each turned step beside its assembly. It stays in
/// 			the step's own room, which goes halfway to the steps above and
/// 			below, or to the end of the page's room.
///
//==============================================================================
- (void) placeTurnSigns
{
	Box2 page = self->measures.box;

	for (NSArray<LDrawStep *> *column in self->_group.columns) {
		NSMutableArray<LDrawStepGroupCell *> *cells = [NSMutableArray array];

		for (LDrawStep *step in column) {
			LDrawStepGroupCell *cell = [self cellOfStep:step];

			if (cell != nil) {
				[cells addObject:cell];
			}
		}

		for (NSUInteger index = 0; index < cells.count; index++) {
			LDrawStepGroupCell	*cell	= cells[index];
			double				 top	= V2BoxMinY(page);
			double				 bottom	= V2BoxMaxY(page);

			if (cell.presentation.hasTurnSign == NO) {
				continue;
			}
			if (index > 0) {
				top = MAX(top, (V2BoxMaxY(cells[index - 1].rect) + V2BoxMinY(cell.rect)) / 2.0);
			}
			if (index + 1 < cells.count) {
				bottom = MIN(bottom, (V2BoxMaxY(cell.rect) + V2BoxMinY(cells[index + 1].rect)) / 2.0);
			}

			double			 left	= MAX(V2BoxMinX(cell.rect), V2BoxMinX(page));
			double			 right	= MIN(V2BoxMaxX(cell.rect), V2BoxMaxX(page));
			const Point3	*points	= cell->assemblyPoints.bytes;
			NSUInteger		 count	= cell->assemblyPoints.length / sizeof(Point3);
			NSMutableData	*drawn	= [NSMutableData dataWithCapacity:count * sizeof(Point2)];

			for (NSUInteger pointIndex = 0; pointIndex < count; pointIndex++) {
				Point2 point = [cell viewPointForModelPoint:points[pointIndex]];

				[drawn appendBytes:&point length:sizeof(Point2)];
			}

			[cell.presentation placeTurnSignBesideAssembly:cell->assemblyRect
												   outline:drawn
													arrows:cell.calloutArrows
													inRoom:V2MakeBox(left, top, right - left, bottom - top)];
		}
	}

	for (LDrawStepGroupCell *cell in self->_cells) {
		cell->assemblyPoints = nil;
	}

}//end placeTurnSigns


// MARK: - THE PAGE'S NUMBER -


//========== showPageNumber: ===================================================
///
/// @abstract	Prints another number in place of the one counted.
///
/// @discussion	Its box is as wide as this number needs, and keeps the side of
/// 			the page the counted one was on.
///
//==============================================================================
- (void) showPageNumber:(NSString *)number
{
	if (self->_pageNumber == nil || number.length == 0) {
		return;
	}

	Box2		box		= self->_pageNumberRect;
	NSUInteger	was		= MAX(self->_pageNumber.length, (NSUInteger)1);
	double		width	= V2BoxWidth(box) * (double)number.length / (double)was;
	BOOL		atRight	= (V2BoxMidX(box) > V2BoxMidX(self->_pageRect));

	self->_pageNumber		= [number copy];
	self->_pageNumberRect	= V2MakeBox(atRight ? V2BoxMaxX(box) - width : V2BoxMinX(box), V2BoxMinY(box),
										width, V2BoxHeight(box));

}//end showPageNumber:


// MARK: - QUESTIONS -


//========== pictures ==========================================================
- (NSArray<LDrawStepCalloutPicture *> *) pictures
{
	NSMutableArray<LDrawStepCalloutPicture *> *pictures = [NSMutableArray array];

	for (LDrawStepGroupCell *cell in self->_cells) {
		[pictures addObject:cell.assemblyPicture];

		if (cell.listPicture != nil) {
			[pictures addObject:cell.listPicture];
		}
		for (LDrawStepCalloutBox *box in cell.presentation.calloutBoxes) {
			[pictures addObjectsFromArray:box.pictures];
		}
	}

	return pictures;

}//end pictures


//========== calloutBoxes ======================================================
- (NSArray<LDrawStepCalloutBox *> *) calloutBoxes
{
	NSMutableArray<LDrawStepCalloutBox *> *boxes = [NSMutableArray array];

	for (LDrawStepGroupCell *cell in self->_cells) {
		[boxes addObjectsFromArray:cell.presentation.calloutBoxes];
	}

	return boxes;

}//end calloutBoxes


//========== cellAtPoint: ======================================================
- (nullable LDrawStepGroupCell *) cellAtPoint:(Point2)point
{
	for (LDrawStepGroupCell *cell in self->_cells) {
		if (V2BoxContains(cell.rect, point)) {
			return cell;
		}
	}

	return nil;

}//end cellAtPoint:


//========== cellOfStep: =======================================================
- (nullable LDrawStepGroupCell *) cellOfStep:(nullable LDrawStep *)step
{
	for (LDrawStepGroupCell *cell in self->_cells) {
		if (cell.step == step) {
			return cell;
		}
	}

	return nil;

}//end cellOfStep:

@end

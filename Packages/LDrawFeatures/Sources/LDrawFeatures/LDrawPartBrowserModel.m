//==============================================================================
//
//  File:       LDrawPartBrowserModel.m
//  Package:    LDrawFeatures
//
//  Purpose:    Category and search filtering for the part browser.
//
//  Created by Sergey Slobodenyuk on 2026-05-26.
//
//==============================================================================

#import <LDrawFeatures/LDrawPartBrowserModel.h>

#import <LDrawCore/LDrawLocalization.h>
#import <LDrawCore/NSString+LDraw.h>
#import <LDrawFeatures/LDrawPartLimitCheck.h>
#import <LDrawFeatures/LDrawPartLimitPresentation.h>
#import <LDrawFeatures/LDrawPartLimitSession.h>
#import <LDrawInventory/LDrawInventoryItem.h>
#import <LDrawInventory/LDrawInventoryStore.h>
#import <LDrawInventory/LDrawPartLimit.h>
#import <LDrawInventory/LDrawPartLimitTable.h>
#import <LDrawInventory/LDrawShortcutMap.h>

NSString * const LDrawPartBrowserColorCodeKey	= @"LDrawPartBrowserColorCode";
NSString * const LDrawPartBrowserLEGONumberKey	= @"LDrawPartBrowserLEGONumber";
NSString * const LDrawPartBrowserOwnedKey		= @"LDrawPartBrowserOwned";
NSString * const LDrawPartBrowserSparesKey		= @"LDrawPartBrowserSpares";
NSString * const LDrawPartBrowserLeftKey		= @"LDrawPartBrowserLeft";
NSString * const LDrawPartBrowserCountTextKey	= @"LDrawPartBrowserCountText";
NSString * const LDrawPartBrowserPiecesKey		= @"LDrawPartBrowserPieces";

// A set or inventory under Sets is shown by a category of this prefix and its
// identifier.
static NSString * const InventoryCategoryPrefix	= @"Inventory:";
static NSString * const SetsGroupName			= @"Sets";


@interface LDrawPartBrowserColorChip ()

- (instancetype)initWithColorCode:(LDrawColorT)colorCode
						leftCount:(NSInteger)leftCount
						   record:(nullable NSDictionary *)record;

@end


@implementation LDrawPartBrowserColorChip

//========== initWithColorCode:leftCount:record: ===============================
//==============================================================================
- (instancetype)initWithColorCode:(LDrawColorT)colorCode
						leftCount:(NSInteger)leftCount
						   record:(NSDictionary *)record
{
	self = [super init];
	if (self)
	{
		_colorCode	= colorCode;
		_leftCount	= leftCount;
		_record		= record;
	}
	return self;
}


//========== hasCount ==========================================================
//==============================================================================
- (BOOL)hasCount
{
	return self.record != nil;
}

@end


@interface LDrawPartBrowserModel ()
@property (nonatomic, strong, readwrite) NSArray *filteredParts;
@property (nonatomic, strong, readwrite, nullable) LDrawPartLimitTable *activeTable;
@end


@implementation LDrawPartBrowserModel
{
	NSArray<NSDictionary *> *inventoryRows;		// every row of the inventory shown, before any filter
}


//========== initWithPartLibrary: =============================================
//
// Purpose:		Create a part-browser data model backed by the given library,
//				starting in the All category with an empty search.
//
//==============================================================================
- (instancetype)initWithPartLibrary:(LDrawPartLibrary *)library
{
	self = [super init];
	if (self)
	{
		_partLibrary          = library;
		_currentCategory      = Category_All;
		_searchString         = @"";
		_searchMode           = LDrawPartBrowserSearchAllCategories;
		_filteredParts        = @[];
		_hidesDisallowedParts = YES;
	}
	return self;
}


// MARK: - FILTERING -


//========== reloadFilter ======================================================
//
// Purpose:		Lists the parts of the category, or of the search, as the limit
//				allows them.
//
//==============================================================================
- (void)reloadFilter
{
	NSString			*search			= self.searchString ?: @"";
	BOOL				 searchesAll	= ([search length] > 0
										   && self.searchMode == LDrawPartBrowserSearchAllCategories);
	NSString			*inventoryID	= [[self class] inventoryIdentifierForCategory:self.currentCategory];
	NSString			*category		= self.currentCategory;
	LDrawPartLimit		*limit			= self.limit ?: self.limitSession.limit;
	LDrawPartLimitTable	*limitTable		= nil;
	NSArray				*records		= nil;
	NSSet				*excluded		= nil;

	// A search of every category, or the library's parts while a set is chosen.
	if (searchesAll || inventoryID != nil)
		category = Category_All;

	if (limit != nil)
		limitTable = [self.limitSession restrictingTableForLimit:limit];
	self.activeTable	= limitTable;
	self->inventoryRows	= nil;

	if (inventoryID != nil && searchesAll == NO)
	{
		self.activeTable	= [self.limitSession tableForInventoryIdentifier:inventoryID withOptionsOf:limit];
		records				= [self inventoryRowsInCategory:Category_All];
	}
	else if (	limitTable.limit.kind == LDrawPartLimitKindInventory
			 &&	self.hidesDisallowedParts
			 &&	[self isUnfilteredCategory:category] == NO )
	{
		records = [self inventoryRowsInCategory:category];
	}
	else
	{
		records = [self.partLibrary partCatalogRecordsInCategory:category];
		records = [self recordsAllowedFrom:records inCategory:category];
		if (searchesAll)
		{
			NSArray *aliases = [self.partLibrary partCatalogRecordsInCategory:Category_Alias];

			excluded = [NSSet setWithArray:[aliases valueForKey:PART_NUMBER_KEY]];
		}
	}

	self.filteredParts = [self filterPartRecords:records
								  bySearchString:search
									excludeParts:excluded];
}


//========== recordsAllowedFrom:inCategory: ====================================
//
// Purpose:		Leaves out the library's parts the limit does not allow, and
//				with a color filter, those it does not allow in that color.
//
// Notes:		Listing every part still applies the color filter.
//
//==============================================================================
- (NSArray *)recordsAllowedFrom:(NSArray *)records inCategory:(NSString *)category
{
	LDrawPartLimitTable	*table		= self.activeTable;
	NSNumber			*color		= self.colorFilter;
	NSMutableArray		*allowed	= nil;

	if (	table == nil
		||	[self isUnfilteredCategory:category]
		||	(self.hidesDisallowedParts == NO && color == nil) )
		return records;

	allowed = [NSMutableArray arrayWithCapacity:[records count]];
	for (NSDictionary *record in records)
	{
		NSString *partName = [record objectForKey:PART_NUMBER_KEY];

		if (color != nil
			? [table allowsPartNamed:partName colorCode:(LDrawColorT)[color intValue]]
			: [table allowsPartNamed:partName])
			[allowed addObject:record];
	}
	return allowed;
}


//========== isUnfilteredCategory: =============================================
//
// Purpose:		Primitives and subparts are for making parts, not models, so
//				the limit does not apply to them.
//
//==============================================================================
- (BOOL)isUnfilteredCategory:(NSString *)category
{
	return [category isEqualToString:Category_Primitives] || [category isEqualToString:Category_Subparts];
}


//========== inventoryRowsInCategory: ==========================================
//
// Purpose:		The active table's inventory as rows, those of the category and
//				the color filter. Every row is kept in inventoryRows.
//
//==============================================================================
- (NSArray *)inventoryRowsInCategory:(NSString *)category
{
	NSNumber		*color		= self.colorFilter;
	NSMutableArray	*rows		= [NSMutableArray array];
	NSSet			*listed		= nil;	// the parts Favorites or the last update lists, else nil

	if ([category isEqualToString:Category_Favorites])
		listed = [NSSet setWithArray:[self.partLibrary favoritePartNames]];
	else if ([category isEqualToString:Category_LastUpdate])
		listed = [NSSet setWithArray:[[self.partLibrary partCatalogRecordsFromLastUpdate] valueForKey:PART_NUMBER_KEY]];

	self->inventoryRows = [self buildInventoryRows];

	for (NSDictionary *row in self->inventoryRows)
	{
		NSString *partName = row[PART_NUMBER_KEY];

		if (color != nil && [row[LDrawPartBrowserColorCodeKey] isEqual:color] == NO)
			continue;
		if (listed != nil && [listed containsObject:partName] == NO)
			continue;
		if (	listed == nil
			&&	[category isEqualToString:Category_All] == NO
			&&	[row[PART_CATEGORY_KEY] isEqualToString:category] == NO )
			continue;

		[rows addObject:row];
	}
	return rows;
}


//========== buildInventoryRows ================================================
//
// Purpose:		One row per part and color of the active table's inventory,
//				with the library's record of the part, and how many the model
//				uses and the inventory holds.
//
// Notes:		A part the library lacks cannot be inserted, so its row has no
//				PART_NUMBER_KEY.
//
//==============================================================================
- (NSArray *)buildInventoryRows
{
	LDrawPartLimitTable		*table		= self.activeTable;
	LDrawPartLimitReport	*report		= nil;
	NSMutableArray			*rows		= [NSMutableArray array];
	NSArray					*items		= nil;
	NSArray<NSNumber *>		*usedCounts	= nil;		// with assemblies whole, how many of each item are used
	BOOL					 spares		= table.limit.includesSpares;

	if (table == nil)
		return @[];

	if (self.partUsage != nil)
		report = [LDrawPartLimitCheck reportForUsage:self.partUsage table:table];

	if (self.keepsAssembliesWhole)
	{
		items		= [table listedItems];
		usedCounts	= (report != nil) ? [self usedCountsOfItems:items inReport:report] : nil;
	}
	else
		items = [[table items] arrayByAddingObjectsFromArray:[table unmatchedItems]];

	for (NSUInteger index = 0; index < [items count]; index++)
	{
		LDrawInventoryItem	*item		= items[index];
		NSString			*partName	= item.ldrawPartName;
		NSMutableDictionary	*row		= [NSMutableDictionary dictionary];
		NSDictionary		*record		= (partName != nil) ? [self.partLibrary partCatalogRecordForPartName:partName]
														   : nil;
		BOOL				 hasColor	= (item.ldrawColorCode != LDrawColorBogus);
		NSUInteger			 owned		= item.quantity + (spares ? item.spareQuantity : 0);
		NSUInteger			 used		= 0;
		NSArray				*pieces		= nil;

		if (self.keepsAssembliesWhole && record != nil)
			pieces = [table countedPiecesOfPartNamed:partName];

		if (record != nil)
			[row addEntriesFromDictionary:record];
		else
			row[PART_NAME_KEY] = item.rebrickablePartNumber ?: item.ldrawPartName ?: @"";

		if (usedCounts != nil)
			used = [usedCounts[index] unsignedIntegerValue];
		else if (record != nil && hasColor && report != nil)
			used = [report usedCountForPartNamed:partName colorCode:item.ldrawColorCode];

		if (hasColor)
			row[LDrawPartBrowserColorCodeKey] = @(item.ldrawColorCode);
		if (item.rebrickablePartNumber != nil)
			row[LDrawPartBrowserLEGONumberKey] = item.rebrickablePartNumber;
		if (pieces != nil)
			row[LDrawPartBrowserPiecesKey] = pieces;

		row[LDrawPartBrowserOwnedKey]		= @(owned);
		row[LDrawPartBrowserSparesKey]		= @(spares ? item.spareQuantity : 0);
		row[LDrawPartBrowserLeftKey]		= @((NSInteger)owned - (NSInteger)used);
		row[LDrawPartBrowserCountTextKey]	= [NSString stringWithFormat:@"%lu / %lu",
											   (unsigned long)used, (unsigned long)owned];
		[rows addObject:row];
	}
	return rows;
}


//========== usedCountsOfItems:inReport: =======================================
//
// Purpose:		How many of each item the model uses, when an assembly is one
//				item. An assembly is used as often as the model needs it for any
//				one of its pieces, so a hinge with one half placed is used.
//
// Notes:		A piece the inventory also holds on its own is taken from there
//				first, unless the assembly is needed for another piece anyway.
//
//==============================================================================
- (NSArray<NSNumber *> *)usedCountsOfItems:(NSArray<LDrawInventoryItem *> *)items
								  inReport:(LDrawPartLimitReport *)report
{
	NSMutableArray<NSCountedSet *>	*needs		= [NSMutableArray array];		// the count keys of each item's pieces
	NSMutableDictionary				*left		= [NSMutableDictionary dictionary];	// count key → copies not yet taken
	NSCountedSet					*holders	= [NSCountedSet set];			// how many items hold each key
	NSMutableArray<NSNumber *>		*used		= [NSMutableArray array];
	BOOL							 spares		= report.table.limit.includesSpares;

	for (LDrawInventoryItem *item in items)
	{
		NSCountedSet *keys = [self countKeysOfItem:item inReport:report left:left];

		[needs addObject:keys];
		[used addObject:@0];
		for (NSString *key in keys)
			[holders addObject:key];
	}

	// First the pieces no other item holds, then what each item has left, parts
	// before assemblies, and last the copies the inventory does not hold.
	for (NSInteger pass = 0; pass < 5; pass++)
	{
		for (NSUInteger index = 0; index < [items count]; index++)
		{
			LDrawInventoryItem	*item		= items[index];
			NSCountedSet		*keys		= needs[index];
			BOOL				 isPart		= ([keys count] == 1 && [keys countForObject:[keys anyObject]] == 1);
			NSUInteger			 owned		= item.quantity + (spares ? item.spareQuantity : 0);
			NSUInteger			 taken		= [used[index] unsignedIntegerValue];
			NSUInteger			 wanted		= 0;

			if ((pass == 1 || pass == 3) && isPart == NO)
				continue;
			if ((pass == 2 || pass == 4) && isPart)
				continue;

			for (NSString *key in keys)
			{
				NSUInteger each = [keys countForObject:key];

				if (pass == 0 && [holders countForObject:key] > 1)
					continue;
				wanted = MAX(wanted, ([left[key] unsignedIntegerValue] + each - 1) / each);
			}
			if (pass == 1 || pass == 2)
				wanted = MIN(wanted, (owned > taken) ? owned - taken : 0);

			for (NSString *key in keys)
			{
				NSUInteger copies = [left[key] unsignedIntegerValue];

				left[key] = @(copies - MIN(copies, wanted * [keys countForObject:key]));
			}
			used[index] = @(taken + wanted);
		}
	}
	return used;
}


//========== countKeysOfItem:inReport:left: ====================================
//
// Purpose:		What the item's pieces are counted under, once for each copy of
//				a piece it holds. How many the model uses goes into left.
//
// Notes:		Empty for an item with no color or no part in the library.
//
//==============================================================================
- (NSCountedSet *)countKeysOfItem:(LDrawInventoryItem *)item
						 inReport:(LDrawPartLimitReport *)report
							 left:(NSMutableDictionary<NSString *, NSNumber *> *)left
{
	LDrawPartLimitTable	*table		= report.table;
	NSString			*partName	= item.ldrawPartName;
	NSCountedSet		*keys		= [NSCountedSet set];
	NSMutableArray		*names		= [NSMutableArray array];
	NSMutableArray		*colors		= [NSMutableArray array];

	if (	partName == nil
		||	item.ldrawColorCode == LDrawColorBogus
		||	[self.partLibrary partCatalogRecordForPartName:partName] == nil )
		return keys;

	for (LDrawShortcutPiece *piece in [table countedPiecesOfPartNamed:partName])
	{
		[names addObject:piece.partName];
		[colors addObject:@([piece colorCodeInAssemblyColor:item.ldrawColorCode])];
	}
	if ([names count] == 0)
	{
		[names addObject:partName];
		[colors addObject:@(item.ldrawColorCode)];
	}

	for (NSUInteger index = 0; index < [names count]; index++)
	{
		LDrawColorT	 color	= (LDrawColorT)[colors[index] intValue];
		NSString	*key	= [table countKeyForPartNamed:names[index] colorCode:color];

		if (key == nil)
			key = [NSString stringWithFormat:@"?\n%@\n%d", names[index], (int)color];
		[keys addObject:key];
		left[key] = @([report usedCountForPartNamed:names[index] colorCode:color]);
	}
	return keys;
}


//========== filterPartRecords:bySearchString: =================================
//
// Purpose:		Searches partRecords for all records containing searchString;
//				returns the matching records. The search will be conducted on
//				both the part numbers and descriptions.
//
// Returns:		An array with all matching parts, or an empty array if no parts
//				match.
//
// Notes:		The nasty problem is that LDraw names are formed so that they
//				line up nicely in a monospaced font. Thus we have names like
//				"Brick  2 x  4" (note extra spaces!). I sidestep the problem by
//				stripping all the spaces from the search and find strings. It's
//				still lame, but probably okay for most uses.
//
//				Tiger has fantabulous search predicates that would reduce a
//				hefty hunk of this code to a 1-liner AND be whitespace neutral
//				too. But I don't have Tiger, so instead I'm going for the
//				cheeseball approach.
//
//==============================================================================
- (NSArray *)filterPartRecords:(NSArray *)partRecords
				bySearchString:(NSString *)searchString
				  excludeParts:(NSSet *)excludedParts
{
	if ([searchString length] == 0)
	{
		// Everybody's a winner here.
		return partRecords ?: @[];
	}

	NSMutableArray *matchingParts        = [NSMutableArray array];
	NSString       *searchSansWhitespace = [searchString ldraw_stringByRemovingWhitespace];
	NSArray        *searchWords          = [searchString componentsSeparatedByCharactersInSet:
											[NSCharacterSet whitespaceCharacterSet]];

	// Search through all the given records and try to find matches on the
	// search string. But search part names whitespace-neutral so as not to
	// be thrown off by goofy name spacing.
	for (NSDictionary *record in partRecords)
	{
		NSString *partNumber        = [record objectForKey:PART_NUMBER_KEY];
		NSString *partDescription   = [record objectForKey:PART_NAME_KEY];
		NSString *partSansWhitespace = [partDescription ldraw_stringByRemovingWhitespace];

		if ([excludedParts containsObject:partNumber])
		{
			continue;
		}

		// LLW - Change to treat each word in a search string as an item in a list, and
		// a match happens only if each word can be found in the either the part number or
		// the name. This is independent of order, so a search like "2x2 plate" and "plate 2x2"
		// will return the same results.
		//
		// Some examples of results that are returned with this change that would _not_
		// be returned with the original code:
		//  Search          Sample result
		//  "2x2 plate"     "Plate 2 x 2"
		//  "tile clip"     "Tile 1x1 with clip"
		//  "four studs"    "Brick 1 x 1 with Studs on Four Sides"
		//  "offset plate"  "Plate 1 x 4 Offset"
		//  "axle pin 2x2"  "Brick 2 x 2 with Pin and Axlehole"

		NSString *legoNumber = [record objectForKey:LDrawPartBrowserLEGONumberKey];

		// An assembly is found by the numbers of its pieces too.
		NSArray  *pieceNames   = [[record objectForKey:LDrawPartBrowserPiecesKey] valueForKey:@"partName"];
		NSString *pieceNumbers = [pieceNames componentsJoinedByString:@" "];

		BOOL matches = YES;
		for (NSString *word in searchWords)
		{
			if (!([partNumber ldraw_containsString:word options:NSCaseInsensitiveSearch] ||
				 [partSansWhitespace ldraw_containsString:word options:NSCaseInsensitiveSearch] ||
				 [legoNumber ldraw_containsString:word options:NSCaseInsensitiveSearch] ||
				 [pieceNumbers ldraw_containsString:word options:NSCaseInsensitiveSearch]))
			{
				matches = NO;
				break;
			}
		}

		if (matches)
		{
			[matchingParts addObject:record];
			continue;
		}

		for (NSString *keyword in [record objectForKey:PART_KEYWORDS_KEY])
		{
			if ([[keyword ldraw_stringByRemovingWhitespace] ldraw_containsString:searchSansWhitespace
																		 options:NSCaseInsensitiveSearch])
			{
				matches = YES;
				break;
			}
		}

		if (matches || (self.alsoFinds != nil && self.alsoFinds(record, searchString)))
			[matchingParts addObject:record];
	}

	return matchingParts;
}


//========== clearUnofferedColorFilter =========================================
//==============================================================================
- (BOOL)clearUnofferedColorFilter
{
	if (self.colorFilter == nil || [[self filterColorCodes] containsObject:self.colorFilter])
		return NO;

	self.colorFilter = nil;
	return YES;
}


// MARK: - FINDING PARTS -


//========== indexOfPartNamed: =================================================
//
// Purpose:		Returns the index of the part with the given name in the current
//				found set.
//
//				Returns NSNotFound if the part is not a member of the
//				currently-displayed part list.
//
//==============================================================================
- (NSUInteger)indexOfPartNamed:(NSString *)partName
{
	return [[self class] indexOfPartNamed:partName inRecords:self.filteredParts];
}


//========== indexOfPartNamed:inRecords: =======================================
//
// Purpose:		Returns the index of the part with the given name in the current
//				found set.
//
//				Returns NSNotFound if the part is not a member of the
//				currently-displayed part list.
//
//==============================================================================
+ (NSUInteger)indexOfPartNamed:(NSString *)searchName inRecords:(NSArray *)records
{
	NSUInteger currentIndex = 0;

	for (NSDictionary *partRecord in records)
	{
		NSString *partName = [partRecord objectForKey:PART_NUMBER_KEY];
		if ([partName isEqualToString:searchName])
		{
			return currentIndex;
		}
		currentIndex++;
	}
	return NSNotFound;
}


//========== indexOfRecord:inRecords: ==========================================
//
// Purpose:		The row for the same part and color, else the part's first row.
//
//==============================================================================
+ (NSUInteger)indexOfRecord:(NSDictionary *)record inRecords:(NSArray *)records
{
	NSString	*partName	= [record objectForKey:PART_NUMBER_KEY];
	NSNumber	*color		= [record objectForKey:LDrawPartBrowserColorCodeKey];

	if (partName != nil && color != nil)
	{
		NSUInteger index = [records indexOfObjectPassingTest:^BOOL(NSDictionary *row, NSUInteger idx, BOOL *stop) {
			return	[[row objectForKey:PART_NUMBER_KEY] isEqual:partName]
				&&	[[row objectForKey:LDrawPartBrowserColorCodeKey] isEqual:color];
		}];
		if (index != NSNotFound)
			return index;
	}
	return [self indexOfPartNamed:partName inRecords:records];
}


// MARK: - CATEGORIES -


//========== categoryHierarchy =================================================
//
// Purpose:		The library's categories, and the store's sets and inventories
//				in a Sets group after Part Categories.
//
//==============================================================================
- (NSArray *)categoryHierarchy
{
	NSMutableArray			*hierarchy	= [[self.partLibrary categoryHierarchy] mutableCopy] ?: [NSMutableArray array];
	LDrawInventoryStore		*store		= self.limitSession.store;
	NSMutableArray			*children	= [NSMutableArray array];

	for (NSString *identifier in [store inventoryIdentifiers])
	{
		[children addObject:@{
			CategoryNameKey: [[self class] categoryForInventoryIdentifier:identifier],
			CategoryDisplayNameKey: [self titleOfInventory:identifier],
		}];
	}

	if ([children count] > 0)
	{
		[hierarchy insertObject:@{
			CategoryNameKey: SetsGroupName,
			CategoryDisplayNameKey: [LDrawLocalization stringForKey:@"CategoryGroup_Sets"],
			CategoryChildrenKey: children,
		} atIndex:MIN((NSUInteger)2, [hierarchy count])];
	}
	return hierarchy;
}


//========== hasCategory: ======================================================
//==============================================================================
- (BOOL)hasCategory:(NSString *)category
{
	NSString *identifier = [[self class] inventoryIdentifierForCategory:category];

	if (category == nil)
		return NO;
	if (identifier != nil)
		return [self.limitSession.store titleForInventoryIdentifier:identifier] != nil;
	return [self.partLibrary partCatalogRecordsInCategory:category] != nil;
}


//========== displayNameForCategory: ===========================================
//==============================================================================
- (NSString *)displayNameForCategory:(NSString *)category
{
	NSString *identifier = [[self class] inventoryIdentifierForCategory:category];

	if (identifier != nil)
		return [self titleOfInventory:identifier];
	return [self.partLibrary displayNameForCategory:category];
}


//========== titleOfInventory: =================================================
//
// Purpose:		A set's or inventory's title, or its identifier when the store
//				has none.
//
//==============================================================================
- (NSString *)titleOfInventory:(NSString *)identifier
{
	return [self.limitSession.store titleForInventoryIdentifier:identifier] ?: identifier;
}


//---------- categoryForInventoryIdentifier: -------------------------[static]--
//------------------------------------------------------------------------------
+ (NSString *)categoryForInventoryIdentifier:(NSString *)identifier
{
	return [InventoryCategoryPrefix stringByAppendingString:identifier];
}


//---------- inventoryIdentifierForCategory: -------------------------[static]--
//------------------------------------------------------------------------------
+ (NSString *)inventoryIdentifierForCategory:(NSString *)category
{
	if ([category hasPrefix:InventoryCategoryPrefix] == NO)
		return nil;
	return [category substringFromIndex:[InventoryCategoryPrefix length]];
}


// MARK: - ROWS UNDER A LIMIT -


//========== showsInventoryRows ================================================
//==============================================================================
- (BOOL)showsInventoryRows
{
	return self->inventoryRows != nil;
}


//========== stateForRecord: ===================================================
//
// Purpose:		How a row is drawn: an inventory row by its count, a library
//				part by whether the active table allows it.
//
//==============================================================================
- (LDrawPartBrowserRowState)stateForRecord:(NSDictionary *)record
{
	NSString	*partName	= [record objectForKey:PART_NUMBER_KEY];
	NSString	*category	= [record objectForKey:PART_CATEGORY_KEY];

	if ([record objectForKey:LDrawPartBrowserCountTextKey] != nil)
	{
		NSInteger	left	= [[record objectForKey:LDrawPartBrowserLeftKey] integerValue];
		NSUInteger	owned	= [[record objectForKey:LDrawPartBrowserOwnedKey] unsignedIntegerValue];

		if (partName == nil)
			return LDrawPartBrowserRowNoPart;
		if (left < 0)
			return LDrawPartBrowserRowOver;
		if (left == 0 && owned > 0)
			return LDrawPartBrowserRowAllUsed;
		return LDrawPartBrowserRowNormal;
	}

	if (self.activeTable == nil || partName == nil || [self isUnfilteredCategory:category])
		return LDrawPartBrowserRowNormal;
	return [self.activeTable allowsPartNamed:partName] ? LDrawPartBrowserRowNormal : LDrawPartBrowserRowDimmed;
}


//========== toolTipForRecord:inCountColumn: ===================================
//==============================================================================
- (NSString *)toolTipForRecord:(NSDictionary *)record inCountColumn:(BOOL)isCountColumn
{
	NSUInteger spares	= [[record objectForKey:LDrawPartBrowserSparesKey] unsignedIntegerValue];
	NSUInteger owned	= [[record objectForKey:LDrawPartBrowserOwnedKey] unsignedIntegerValue];

	if (record == nil)
		return nil;

	if ([self stateForRecord:record] == LDrawPartBrowserRowNoPart)
		return [NSString stringWithFormat:[LDrawLocalization stringForKey:@"No LDraw part matches LEGO %@."],
				[record objectForKey:LDrawPartBrowserLEGONumberKey]];

	if (isCountColumn && spares > 0)
		return [NSString stringWithFormat:[LDrawLocalization stringForKey:@"%lu + %lu spare"],
				(unsigned long)(owned - spares), (unsigned long)spares];
	return nil;
}


//---------- colorCodeForRecord:currentColorCode: --------------------[static]--
//------------------------------------------------------------------------------
+ (LDrawColorT)colorCodeForRecord:(NSDictionary *)record currentColorCode:(LDrawColorT)currentColorCode
{
	NSNumber *rowColor = [record objectForKey:LDrawPartBrowserColorCodeKey];

	return (rowColor != nil) ? (LDrawColorT)[rowColor intValue] : currentColorCode;
}


//========== insertionProblemForRecord:currentColor: ===========================
//==============================================================================
- (NSString *)insertionProblemForRecord:(NSDictionary *)record currentColor:(LDrawColor *)color
{
	NSString			*partName	= [record objectForKey:PART_NUMBER_KEY];
	LDrawPartLimitTable	*table		= self.activeTable;
	NSString			*key		= nil;

	if (	partName == nil
		||	[record objectForKey:LDrawPartBrowserColorCodeKey] != nil
		||	table == nil
		||	[table allowsPickingColorCode:[color colorCode] forPartNamed:partName] )
		return nil;

	key = (table.limit.kind == LDrawPartLimitKindAvailableNow) ? @"Not made in %@ now. Pick a color below."
															   : @"The inventory has none in %@. Pick a color below.";
	return [NSString stringWithFormat:[LDrawLocalization stringForKey:key], [color localizedName]];
}


//========== statusForPartNamed:colorCode: =====================================
//==============================================================================
- (LDrawPartLimitStatus)statusForPartNamed:(NSString *)partName colorCode:(LDrawColorT)colorCode
{
	if (self.activeTable == nil)
		return LDrawPartLimitStatusAllowed;
	return [self.activeTable statusForPartNamed:partName colorCode:colorCode];
}


//========== filterColorCodes ==================================================
//==============================================================================
- (NSArray<NSNumber *> *)filterColorCodes
{
	if (self.showsInventoryRows)
	{
		NSArray			*rowCodes	= [self->inventoryRows valueForKey:LDrawPartBrowserColorCodeKey];
		NSMutableSet	*codes		= [NSMutableSet setWithArray:rowCodes];

		// A row with no LDraw color gives NSNull.
		[codes removeObject:[NSNull null]];
		return [[codes allObjects] sortedArrayUsingSelector:@selector(compare:)];
	}
	return [self.activeTable allowedColorCodes];
}


//========== colorChipsForPartNamed: ===========================================
//==============================================================================
- (NSArray<LDrawPartBrowserColorChip *> *)colorChipsForPartNamed:(NSString *)partName
{
	NSMutableArray *chips = [NSMutableArray array];

	if (partName == nil)
		return chips;

	if (self.showsInventoryRows)
	{
		for (NSDictionary *row in self->inventoryRows)
		{
			NSNumber	*color	= row[LDrawPartBrowserColorCodeKey];
			NSInteger	 left	= [row[LDrawPartBrowserLeftKey] integerValue];

			if (color == nil || [row[PART_NUMBER_KEY] isEqualToString:partName] == NO)
				continue;
			[chips addObject:[[LDrawPartBrowserColorChip alloc] initWithColorCode:(LDrawColorT)[color intValue]
																		leftCount:left
																		   record:row]];
		}
		[chips sortUsingComparator:^NSComparisonResult(LDrawPartBrowserColorChip *a, LDrawPartBrowserColorChip *b) {
			return [@(a.colorCode) compare:@(b.colorCode)];
		}];
		return chips;
	}

	for (NSNumber *color in [self.activeTable colorCodesForPartNamed:partName])
	{
		[chips addObject:[[LDrawPartBrowserColorChip alloc] initWithColorCode:(LDrawColorT)[color intValue]
																	leftCount:0
																	   record:nil]];
	}
	return chips;
}


//========== limitBarTextForCategory: ==========================================
//==============================================================================
- (NSString *)limitBarTextForCategory:(NSString *)category
{
	LDrawPartLimit	*limit		= self.activeTable.limit;
	NSInteger		 year		= self.limitSession.currentYear;
	NSInteger		 firstYear	= [limit firstYearForCurrentYear:year];
	NSString		*of			= [LDrawLocalization stringForKey:@"Parts of %@"];

	if (self.activeTable == nil)
		return nil;

	if ([[self class] inventoryIdentifierForCategory:category] != nil && self.showsInventoryRows)
		return [NSString stringWithFormat:of, [self displayNameForCategory:category]];

	if (limit.kind != LDrawPartLimitKindAvailableNow)
		return [NSString stringWithFormat:of, [LDrawPartLimitPresentation titleForLimit:limit
																				  store:self.limitSession.store]];
	if (firstYear == NSIntegerMin)
		return [LDrawLocalization stringForKey:@"Parts in the colors they were made in"];
	if (firstYear == year)
		return [NSString stringWithFormat:[LDrawLocalization stringForKey:@"Parts made in %ld"], (long)year];
	return [NSString stringWithFormat:[LDrawLocalization stringForKey:@"Parts made in %ld–%ld"],
			(long)firstYear, (long)year];
}


//---------- limitBarButtonTitleShowingAll: --------------------------[static]--
//------------------------------------------------------------------------------
+ (NSString *)limitBarButtonTitleShowingAll:(BOOL)showsAll
{
	return [LDrawLocalization stringForKey:showsAll ? @"Hide Others" : @"Show All"];
}


// MARK: - HOST HELPERS -


//---------- categoryItemNamed:inHierarchy: --------------------------[static]--
//
// Purpose:		Selects the current category in the category table. Walks group
//				Children for a Name match. The host still asks the outline for
//				the row.
//
//------------------------------------------------------------------------------
+ (id)categoryItemNamed:(NSString *)name inHierarchy:(NSArray *)categoryList
{
	if (name == nil) return nil;
	for (NSDictionary *group in categoryList)
	{
		NSArray *children = [group objectForKey:CategoryChildrenKey];
		for (NSDictionary *category in children)
		{
			if ([[category objectForKey:CategoryNameKey] isEqualToString:name])
			{
				return category;
			}
		}
	}
	return nil;
}


//---------- partNamed:isInFavorites: --------------------------------[static]--
//
// Purpose:		Sets the enabled or disabled state of controls in the part
//				browser. Favorites Add/Remove depends on this.
//
//------------------------------------------------------------------------------
+ (BOOL)partNamed:(NSString *)partName isInFavorites:(NSArray *)favorites
{
	if (partName == nil) return NO;
	return [favorites containsObject:partName];
}


//---------- shouldShowSearchScopeButtonsForSearchString:category: ---[static]--
//
// Purpose:		Search-scope buttons appear when there is a search string and
//				the category is not All.
//
//------------------------------------------------------------------------------
+ (BOOL)shouldShowSearchScopeButtonsForSearchString:(NSString *)searchString
										   category:(NSString *)category
{
	return [searchString length] > 0
		&& [category isEqualToString:Category_All] == NO;
}


//---------- tableSelectionIndexPreferring: --------------------------[static]--
//
// Purpose:		Attempt to restore the original selection (happens especially
//				if clearing the search field). If the previous part is no longer
//				in the list, select the first row.
//
//------------------------------------------------------------------------------
+ (NSUInteger)tableSelectionIndexPreferring:(NSUInteger)preferredIndex
{
	if (preferredIndex == NSNotFound)
		return 0;
	return preferredIndex;
}





//---------- noRecentSearchesLocalizationKey -------------------------[static]--
//
// Purpose:		Recent-searches empty menu title. The host still localizes.
//
//------------------------------------------------------------------------------
+ (NSString *)noRecentSearchesLocalizationKey
{
	return @"NoRecentSearches";
}


//---------- zoomInTooltipLocalizationKey ----------------------------[static]--
//
// Purpose:		Part-browser toolbar button tooltips. The host still localizes.
//
//------------------------------------------------------------------------------
+ (NSString *)zoomInTooltipLocalizationKey
{
	return @"ZoomInTooltip";
}


//---------- zoomOutTooltipLocalizationKey --------------------------[static]--
//
// Purpose:		Localization key for the part-browser zoom-out button tooltip.
//				The host still localizes.
//
//------------------------------------------------------------------------------
+ (NSString *)zoomOutTooltipLocalizationKey
{
	return @"ZoomOutTooltip";
}


//---------- addRemoveFavoritesTooltipLocalizationKey ---------------[static]--
//
// Purpose:		Localization key for the add/remove-favorites button tooltip.
//				The host still localizes.
//
//------------------------------------------------------------------------------
+ (NSString *)addRemoveFavoritesTooltipLocalizationKey
{
	return @"AddRemoveFavoritesTooltip";
}


//---------- categoryChildrenOfItem:inHierarchy: ---------------------[static]--
//
// Purpose:		Root is the category list; a group’s children are
//				CategoryChildrenKey. The host still asks the outline.
//
//------------------------------------------------------------------------------
+ (NSArray *)categoryChildrenOfItem:(id)item inHierarchy:(NSArray *)categoryList
{
	if (item == nil)
		return categoryList;
	return [item objectForKey:CategoryChildrenKey];
}




//---------- favoriteButtonImageNameWhenShowingAdd: ------------------[static]--
//
// Purpose:		Favorite Add/Remove button image name from show-add policy.
//
//------------------------------------------------------------------------------
+ (NSString *)favoriteButtonImageNameWhenShowingAdd:(BOOL)showAdd
{
	if (showAdd)
		return @"FavoriteAdd";
	return @"FavoriteRemove";
}

@end

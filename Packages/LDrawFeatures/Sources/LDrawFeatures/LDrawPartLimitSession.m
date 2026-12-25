//==============================================================================
//
//  File:       LDrawPartLimitSession.m
//  Package:    LDrawFeatures
//
//  Purpose:    The editor's one parts limit, and the table built for it.
//
//  Created by Sergey Slobodenyuk on 2026-10-26.
//
//==============================================================================

#import <LDrawFeatures/LDrawPartLimitSession.h>

#import <LDrawCore/LDrawPartLibrary.h>
#import <LDrawCore/LDrawPaths.h>
#import <LDrawInventory/LDrawInventoryStore.h>
#import <LDrawInventory/LDrawPartAvailability.h>
#import <LDrawInventory/LDrawPartIdentity.h>
#import <LDrawInventory/LDrawPartLimit.h>
#import <LDrawInventory/LDrawPartLimitTable.h>
#import <LDrawInventory/LDrawShortcutMap.h>

NSString * const LDrawPartLimitDidChangeNotification = @"LDrawPartLimitDidChangeNotification";


@interface LDrawPartLimitSession ()

@property (nonatomic, readwrite) LDrawPartLimitTable *table;
@property (nonatomic, readwrite, nullable) LDrawShortcutMap *shortcuts;

@end


@implementation LDrawPartLimitSession
{
	LDrawPaths												*paths;
	NSArray<NSDictionary *>									*catalogRecords;
	NSSet<NSNumber *>										*rubberColorCodes;
	NSMutableDictionary										*limitTables;			// other limits', until data changes
	// one more each time limitTables is emptied
	NSUInteger												 tablesGeneration;
	NSMutableDictionary<LDrawPartLimit *, NSMutableArray *>	*tableHandlers;			// waiting for a build, by limit
	BOOL													 hasRestrictingLimits;	// a model's limit restricts

	// The identity map, and the store's data it was built from.
	LDrawPartIdentity										*builtIdentity;
	NSDictionary											*identityData;
	NSDictionary											*identityOverrides;
	NSMutableArray<void (^)(void)>							*identityHandlers;		// waiting for a build, or nil

	NSUInteger												 shortcutsGeneration;	// the newest read of shortcuts
	BOOL													 shortcutsAreCurrent;	// a read of the records was started
}


// MARK: - INITIALIZATION -


//========== initWithStore: ====================================================
//==============================================================================
- (instancetype) initWithStore:(LDrawInventoryStore *)store
{
	return [self initWithStore:store paths:[LDrawPaths sharedPaths]];
}


//========== initWithStore:paths: ==============================================
///
/// @abstract	No limit until the host sets one. Follows the store's changes.
///
//==============================================================================
- (instancetype) initWithStore:(LDrawInventoryStore *)store paths:(LDrawPaths *)libraryPaths
{
	self = [super init];
	if (self) {
		self->_store		= store;
		self->paths			= libraryPaths;
		self->_limit		= [LDrawPartLimit noLimit];
		self->_currentYear	= [[NSCalendar currentCalendar] component:NSCalendarUnitYear fromDate:[NSDate date]];

		[self rebuildTable];

		[[NSNotificationCenter defaultCenter] addObserver:self
												 selector:@selector(storeDidChange:)
													 name:LDrawInventoryStoreDidChangeNotification
												   object:store];
	}
	return self;

}//end initWithStore:paths:


//========== dealloc ===========================================================
//==============================================================================
- (void) dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}


// MARK: - ACCESSORS -


//========== identity ==========================================================
///
/// @abstract	Built when first asked, and again when the records or the
/// 			store's data change. The store keeps what it read, so the same
/// 			objects mean the same data.
///
//==============================================================================
- (LDrawPartIdentity *) identity
{
	NSDictionary *data		= [self.store rebrickableIdentityData];
	NSDictionary *overrides	= [self.store identityOverrides];

	if ([self preparedIdentity] == nil)
	{
		self->identityData		= data;
		self->identityOverrides	= overrides;
		self->builtIdentity		= [LDrawPartIdentity identityWithCatalogRecords:self->catalogRecords
																rebrickableData:data
																	  overrides:overrides
															   rubberColorCodes:self->rubberColorCodes];
	}
	return self->builtIdentity;

}//end identity


//========== preparedIdentity ==================================================
//==============================================================================
- (LDrawPartIdentity *) preparedIdentity
{
	if (	self->builtIdentity == nil
		||	[self.store rebrickableIdentityData] != self->identityData
		||	[self.store identityOverrides] != self->identityOverrides )
		return nil;

	return self->builtIdentity;
}


//========== prepareIdentityThen: ==============================================
///
/// @abstract	Builds the identity map on another thread, since it takes a
/// 			while. A map built from data that changed meanwhile is dropped.
/// 			Callers that come during a build wait for it.
///
//==============================================================================
- (void) prepareIdentityThen:(void (^)(void))handler
{
	NSArray			*records	= self->catalogRecords;
	NSSet			*rubber		= self->rubberColorCodes;
	NSDictionary	*data		= [self.store rebrickableIdentityData];
	NSDictionary	*overrides	= [self.store identityOverrides];

	if ([self preparedIdentity] != nil)
	{
		handler();
		return;
	}
	if (self->identityHandlers != nil)
	{
		[self->identityHandlers addObject:handler];
		return;
	}
	self->identityHandlers = [NSMutableArray arrayWithObject:handler];

	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		LDrawPartIdentity *identity = [LDrawPartIdentity identityWithCatalogRecords:records
																	rebrickableData:data
																		  overrides:overrides
																   rubberColorCodes:rubber];
		dispatch_async(dispatch_get_main_queue(), ^{
			NSArray *waiting = self->identityHandlers;

			self->identityHandlers = nil;
			if (	[self preparedIdentity] == nil
				&&	records == self->catalogRecords
				&&	rubber == self->rubberColorCodes
				&&	data == [self.store rebrickableIdentityData]
				&&	overrides == [self.store identityOverrides] )
			{
				self->identityData		= data;
				self->identityOverrides	= overrides;
				self->builtIdentity		= identity;
			}
			for (void (^each)(void) in waiting)
				each();
		});
	});

}//end prepareIdentityThen:


//========== needsPartsData ====================================================
//==============================================================================
- (BOOL) needsPartsData
{
	return		self.limit.kind != LDrawPartLimitKindNone
			||	self->hasRestrictingLimits
			||	[[self.store setNumbers] count] > 0
			||	[[self.store combinedInventories] count] > 0;
}


//========== awaitsShortcuts ===================================================
//==============================================================================
- (BOOL) awaitsShortcuts
{
	return self.shortcuts == nil && [self needsPartsData];
}


//========== setLimit: =========================================================
//==============================================================================
- (void) setLimit:(LDrawPartLimit *)limit
{
	if ([limit isEqual:self->_limit])
		return;

	self->_limit = [limit copy];
	[self reload];
}


//========== setCurrentYear: ===================================================
//==============================================================================
- (void) setCurrentYear:(NSInteger)currentYear
{
	if (currentYear == self->_currentYear)
		return;

	self->_currentYear = currentYear;
	[self reload];
}


//========== setShortcuts: =====================================================
//==============================================================================
- (void) setShortcuts:(LDrawShortcutMap *)shortcuts
{
	if (shortcuts == self->_shortcuts)
		return;

	self->_shortcuts = shortcuts;
	[self reload];
}


//========== setCatalogRecords:rubberColorCodes: ===============================
//==============================================================================
- (void) setCatalogRecords:(NSArray<NSDictionary *> *)records rubberColorCodes:(NSSet<NSNumber *> *)codes
{
	BOOL sameRecords	= (records == self->catalogRecords || [records isEqualToArray:self->catalogRecords]);
	BOOL sameCodes		= (codes == self->rubberColorCodes || [codes isEqualToSet:self->rubberColorCodes]);

	if (sameRecords && sameCodes)
		return;

	self->catalogRecords		= [records copy];
	self->rubberColorCodes		= [codes copy];
	self->builtIdentity			= nil;
	self->shortcutsAreCurrent	= (sameRecords && self->shortcutsAreCurrent);
	[self reload];
}


// MARK: - INVENTORIES -


//========== choosableLimitsWithOptionsOf: =====================================
//==============================================================================
- (NSArray<LDrawPartLimit *> *) choosableLimitsWithOptionsOf:(LDrawPartLimit *)current
{
	NSMutableArray *limits = [NSMutableArray array];

	[limits addObject:[current limitWithKind:LDrawPartLimitKindNone inventoryIdentifier:nil]];
	[limits addObject:[current limitWithKind:LDrawPartLimitKindAvailableNow inventoryIdentifier:nil]];
	for (NSString *identifier in [self.store inventoryIdentifiers])
		[limits addObject:[current limitWithKind:LDrawPartLimitKindInventory inventoryIdentifier:identifier]];
	return limits;

}//end choosableLimitsWithOptionsOf:


//========== tableForInventoryIdentifier:withOptionsOf: ========================
//==============================================================================
- (LDrawPartLimitTable *) tableForInventoryIdentifier:(NSString *)identifier withOptionsOf:(LDrawPartLimit *)limit
{
	LDrawPartLimit		*inventory	= [limit limitWithKind:LDrawPartLimitKindInventory inventoryIdentifier:identifier];
	LDrawPartLimitTable	*table		= [self tableForLimit:inventory];

	return (table.limit.kind == LDrawPartLimitKindInventory) ? table : nil;

}//end tableForInventoryIdentifier:withOptionsOf:


//========== tableForLimit: ====================================================
///
/// @abstract	The default limit's table is always built; others when first
/// 			asked for. No limit needs no identity map, so a user who never
/// 			limits parts never builds one.
///
//==============================================================================
- (LDrawPartLimitTable *) tableForLimit:(LDrawPartLimit *)limit
{
	LDrawPartLimitTable	*table		= nil;
	LDrawPartIdentity	*identity	= nil;

	if ([limit isEqual:self.limit])
		return self.table;

	table = self->limitTables[limit];
	if (table != nil)
		return table;

	if (limit.isRestricting && self->hasRestrictingLimits == NO)
	{
		// A model's limit needs the parts data even when the default does not.
		self->hasRestrictingLimits = YES;
		[self readShortcutsIfNeeded];
	}

	identity	= limit.isRestricting ? self.identity : [LDrawPartIdentity emptyIdentity];
	table		= [self.store tableForLimit:limit identity:identity shortcuts:self.shortcuts year:self.currentYear];
	if (self->limitTables == nil)
		self->limitTables = [NSMutableDictionary dictionary];
	self->limitTables[limit] = table;
	return table;

}//end tableForLimit:


//========== prepareTableForLimit:then: ========================================
///
/// @abstract	Callers that come during a build wait for it. A restricting
/// 			limit waits for the identity map first.
///
//==============================================================================
- (void) prepareTableForLimit:(LDrawPartLimit *)limit then:(void (^)(LDrawPartLimitTable *table))handler
{
	LDrawPartLimit		*key	= [limit copy];
	LDrawPartLimitTable	*kept	= [key isEqual:self.limit] ? self.table : self->limitTables[key];

	if (kept != nil)
	{
		handler(kept);
		return;
	}
	if (self->tableHandlers[key] != nil)
	{
		[self->tableHandlers[key] addObject:handler];
		return;
	}
	if (self->tableHandlers == nil)
		self->tableHandlers = [NSMutableDictionary dictionary];
	self->tableHandlers[key] = [NSMutableArray arrayWithObject:handler];

	if (key.isRestricting && self->hasRestrictingLimits == NO)
	{
		self->hasRestrictingLimits = YES;
		[self readShortcutsIfNeeded];
	}
	if (key.isRestricting)
		[self prepareIdentityThen:^{ [self buildTableForLimit:key]; }];
	else
		[self buildTableForLimit:key];

}//end prepareTableForLimit:then:


//========== buildTableForLimit: ===============================================
///
/// @abstract	Builds as the store's tableForLimit: does. The inventory's
/// 			items are read here; the catalog is read on the other thread,
/// 			which the store allows. A table built from data that changed
/// 			meanwhile is handed over but not kept.
///
//==============================================================================
- (void) buildTableForLimit:(LDrawPartLimit *)limit
{
	LDrawInventoryStore	*store		= self.store;
	LDrawPartIdentity	*identity	= limit.isRestricting ? (self.preparedIdentity ?: self.identity)
														  : [LDrawPartIdentity emptyIdentity];
	LDrawShortcutMap	*shortcuts	= self.shortcuts;
	NSInteger			 year		= self.currentYear;
	NSUInteger			 generation	= self->tablesGeneration;
	LDrawPartLimit		*resolved	= limit;
	NSArray				*items		= nil;

	if (limit.kind == LDrawPartLimitKindInventory)
	{
		items = [store itemsForInventoryIdentifier:limit.inventoryIdentifier];
		if (items == nil)
			resolved = [limit limitWithKind:LDrawPartLimitKindNone inventoryIdentifier:nil];
	}

	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		LDrawPartAvailability	*availability	= (resolved.kind == LDrawPartLimitKindAvailableNow)
												  ? [store availability] : nil;
		LDrawPartLimitTable		*table			= [LDrawPartLimitTable tableForLimit:resolved
																		availability:availability
																			   items:items
																			identity:identity
																		   shortcuts:shortcuts
																				year:year];
		dispatch_async(dispatch_get_main_queue(), ^{
			NSArray *waiting = self->tableHandlers[limit];

			[self->tableHandlers removeObjectForKey:limit];
			if (	generation == self->tablesGeneration
				&&	[limit isEqual:self.limit] == NO
				&&	self->limitTables[limit] == nil )
			{
				if (self->limitTables == nil)
					self->limitTables = [NSMutableDictionary dictionary];
				self->limitTables[limit] = table;
			}
			for (void (^each)(LDrawPartLimitTable *) in waiting)
				each(table);
		});
	});

}//end buildTableForLimit:


//========== restrictingTableForLimit: =========================================
//==============================================================================
- (LDrawPartLimitTable *) restrictingTableForLimit:(LDrawPartLimit *)limit
{
	LDrawPartLimitTable *table = [self tableForLimit:limit];

	return (table.limit.isRestricting && table.hasData) ? table : nil;
}


// MARK: - BUILDING -


//========== storeDidChange: ===================================================
///
/// @abstract	A set, an inventory, the catalog or the identity data was
/// 			saved, any of which can change what the limit allows.
///
//==============================================================================
- (void) storeDidChange:(NSNotification *)notification
{
	[self reload];
}


//========== reload ============================================================
///
/// @abstract	Builds the table again and posts the notification.
///
//==============================================================================
- (void) reload
{
	[self rebuildTable];
	[[NSNotificationCenter defaultCenter] postNotificationName:LDrawPartLimitDidChangeNotification object:self];
	[self readShortcutsIfNeeded];
}


//========== rebuildTable ======================================================
///
/// @abstract	The table for the limit. No limit needs no identity map, so a
/// 			user who never limits parts never builds one.
///
//==============================================================================
- (void) rebuildTable
{
	BOOL				 limits		= (self.limit.kind != LDrawPartLimitKindNone);
	LDrawPartIdentity	*identity	= limits ? self.identity : [LDrawPartIdentity emptyIdentity];

	self->limitTables		= nil;
	self->tablesGeneration	+= 1;
	self.table				= [self.store tableForLimit:self.limit
											   identity:identity
											  shortcuts:self.shortcuts
												   year:self.currentYear];
}


//========== readShortcutsIfNeeded =============================================
///
/// @abstract	Gets the records' shortcuts once the parts data is needed: the
/// 			saved ones when they are this library's, else from every part
/// 			file, which takes long and can wait for other work.
///
//==============================================================================
- (void) readShortcutsIfNeeded
{
	NSArray				*records		= self->catalogRecords;
	LDrawInventoryStore	*store			= self.store;
	LDrawPaths			*libraryPaths	= self->paths;
	NSUInteger			 generation		= 0;
	NSString			*stamp			= nil;

	if (self->shortcutsAreCurrent || [records count] == 0 || [self needsPartsData] == NO)
		return;

	self->shortcutsAreCurrent	= YES;
	generation					= ++self->shortcutsGeneration;
	stamp						= [LDrawShortcutMap libraryStampWithPartCount:[records count] paths:libraryPaths];

	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		LDrawShortcutMap *saved = (stamp != nil) ? [store shortcutsForLibraryStamp:stamp] : nil;

		if (saved != nil)
		{
			dispatch_async(dispatch_get_main_queue(), ^{
				[self takeShortcuts:saved generation:generation];
			});
			return;
		}

		dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
			NSSet				*partNames	= [NSSet setWithArray:[records valueForKey:PART_NUMBER_KEY]];
			LDrawShortcutMap	*map		= [LDrawShortcutMap libraryMapWithPartNames:partNames
																				  paths:libraryPaths];

			[map readPartsNamed:partNames];
			dispatch_async(dispatch_get_main_queue(), ^{
				if ([self takeShortcuts:map generation:generation])
					[self saveShortcuts:map partCount:[records count] stamp:stamp];
			});
		});
	});

}//end readShortcutsIfNeeded


//========== takeShortcuts:generation: =========================================
///
/// @abstract	Sets the shortcuts, or drops those of older records and returns
/// 			NO.
///
//==============================================================================
- (BOOL) takeShortcuts:(LDrawShortcutMap *)map generation:(NSUInteger)generation
{
	if (generation != self->shortcutsGeneration)
		return NO;

	[self setShortcuts:map];
	return YES;
}


//========== saveShortcuts:partCount:stamp: ====================================
///
/// @abstract	Saves the shortcuts for the next launch, unless the library was
/// 			written again while they were read.
///
//==============================================================================
- (void) saveShortcuts:(LDrawShortcutMap *)map partCount:(NSUInteger)partCount stamp:(NSString *)stamp
{
	LDrawInventoryStore	*store	= self.store;
	NSString			*now	= [LDrawShortcutMap libraryStampWithPartCount:partCount paths:self->paths];

	if (stamp == nil || [stamp isEqualToString:now] == NO)
		return;

	dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
		NSError *error = nil;

		if ([store saveShortcuts:map libraryStamp:stamp error:&error] == NO)
			NSLog(@"Could not save the library's shortcuts: %@", [error localizedDescription]);
	});
}

@end

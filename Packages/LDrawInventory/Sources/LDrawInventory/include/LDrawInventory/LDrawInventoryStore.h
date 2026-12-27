//==============================================================================
//
//  File:       LDrawInventoryStore.h
//  Package:    LDrawInventory
//
//  Created by Sergey Slobodenyuk on 2026-10-26.
//
//==============================================================================

#import <Foundation/Foundation.h>

@class LDrawCatalogNames;
@class LDrawCombinedInventory;
@class LDrawExportNumbers;
@class LDrawSearchNumbers;
@class LDrawInventoryItem;
@class LDrawPartAvailability;
@class LDrawPartIdentity;
@class LDrawPartLimit;
@class LDrawPartLimitTable;
@class LDrawShortcutMap;
@class LDrawSetInventory;

NS_ASSUME_NONNULL_BEGIN

/// Something in the store was saved or removed. Object is the store. No
/// userInfo.
extern NSString * const LDrawInventoryStoreDidChangeNotification;


//------------------------------------------------------------------------------
///
/// @class      LDrawInventoryStore
///
/// @abstract   The imported sets, the user's inventories, the catalog and the
///             identity data, kept as JSON files in one folder.
///
/// @discussion The host names the folder. Each file has a version, and a
///             reader skips what it does not know:
///
///             - `inventories.json`: the combined inventories.
///             - `sets/<set number>.json`: one imported set each.
///             - `catalog.json`: the availability catalog.
///             - `identity.json`: what Rebrickable tells about parts and colors.
///             - `identity-overrides.json`: matches the user made by hand.
///             - `export-numbers.json`: BrickLink's numbers and LEGO's
///               elements for Rebrickable's parts and colors.
///             - `bricklink-overrides.json`: BrickLink numbers the user typed.
///             - `search-numbers.json`: every BrickLink and LEGO number of
///               Rebrickable's parts and colors, to search by.
///             - `shortcuts.json`: the part library's shortcuts, saved since
///               reading them opens every part file.
///
///             Read and written on one thread. What is read is kept in memory,
///             and a save changes the file and the memory together.
///
///             A file of the user's own that cannot be read is renamed
///             to `<name>.unreadable.json`, so a save cannot write over it.
///
//------------------------------------------------------------------------------
@interface LDrawInventoryStore : NSObject

@property (nonatomic, readonly, copy) NSURL *folderURL;

/// The folder need not exist yet; the first save makes it.
- (instancetype) initWithFolderURL:(NSURL *)folderURL NS_DESIGNATED_INITIALIZER;
- (instancetype) init NS_UNAVAILABLE;


// MARK: - Combined inventories

/// Sorted by name.
- (NSArray<LDrawCombinedInventory *> *) combinedInventories;

/// Nil when the store has no inventory with the identifier.
- (nullable LDrawCombinedInventory *) combinedInventoryWithIdentifier:(NSString *)identifier;

/// Adds the inventory, or replaces the one with its identifier.
- (BOOL) saveCombinedInventory:(LDrawCombinedInventory *)inventory error:(NSError **)error
	NS_SWIFT_NAME(saveCombinedInventory(_:));

/// YES, changing nothing, when the store has no such inventory.
- (BOOL) removeCombinedInventoryWithIdentifier:(NSString *)identifier error:(NSError **)error
	NS_SWIFT_NAME(removeCombinedInventory(withIdentifier:));


// MARK: - Sets

/// Sorted.
- (NSArray<NSString *> *) setNumbers;

/// The set, its number normalized first, so "42115" finds "42115-1". Nil
/// when the store does not have it.
- (nullable LDrawSetInventory *) setInventoryForNumber:(NSString *)setNumber
	NS_SWIFT_NAME(setInventory(forNumber:));

/// Adds the set, or replaces the one with its number.
- (BOOL) saveSetInventory:(LDrawSetInventory *)setInventory error:(NSError **)error
	NS_SWIFT_NAME(saveSetInventory(_:));

/// Inventories that name the set keep its number, and leave it out until it
/// is imported again. YES, changing nothing, when the store has no such set.
- (BOOL) removeSetInventoryForNumber:(NSString *)setNumber error:(NSError **)error
	NS_SWIFT_NAME(removeSetInventory(forNumber:));


// MARK: - What a limit reads

/// Every set's number, then every combined inventory's identifier, in the
/// order lists show them.
- (NSArray<NSString *> *) inventoryIdentifiers;

/// The name of a combined inventory, or a set's number and name. Nil when the
/// store has neither.
- (nullable NSString *) titleForInventoryIdentifier:(NSString *)identifier;

/// Every item of a combined inventory, its sets counted as many times as it
/// says, or of one set. Sets the store does not have are left out. Nil when
/// the identifier names neither.
- (nullable NSArray<LDrawInventoryItem *> *) itemsForInventoryIdentifier:(NSString *)identifier;

/// The limit, or no limit when it names an inventory the store does not
/// have. The options stay as they were.
- (LDrawPartLimit *) resolvedLimit:(LDrawPartLimit *)limit;

/// The table for a limit, from what the store has.
- (LDrawPartLimitTable *) tableForLimit:(LDrawPartLimit *)limit
							   identity:(LDrawPartIdentity *)identity
								   year:(NSInteger)currentYear
	NS_SWIFT_NAME(table(for:identity:year:));

/// The same, splitting assemblies into their pieces through `shortcuts`.
- (LDrawPartLimitTable *) tableForLimit:(LDrawPartLimit *)limit
							   identity:(LDrawPartIdentity *)identity
							  shortcuts:(nullable LDrawShortcutMap *)shortcuts
								   year:(NSInteger)currentYear
	NS_SWIFT_NAME(table(for:identity:shortcuts:year:));


// MARK: - Catalog and identity

/// Nil until a catalog is saved. Safe on any thread.
- (nullable LDrawPartAvailability *) availability;

/// Whether a catalog is saved. Cheap, since it does not read the catalog.
- (BOOL) hasAvailability;

/// Replaces the catalog.
- (BOOL) saveAvailability:(LDrawPartAvailability *)availability error:(NSError **)error
	NS_SWIFT_NAME(saveAvailability(_:));

/// What `+[LDrawPartIdentity rebrickableDataWithPartLinks:...]` made, or nil.
- (nullable NSDictionary *) rebrickableIdentityData;

/// Replaces the identity data.
- (BOOL) saveRebrickableIdentityData:(NSDictionary *)data error:(NSError **)error
	NS_SWIFT_NAME(saveRebrickableIdentityData(_:));

/// LDraw part name → Rebrickable number.
- (NSDictionary<NSString *, NSString *> *) identityOverrides;

/// Replaces every match made by hand.
- (BOOL) saveIdentityOverrides:(NSDictionary<NSString *, NSString *> *)overrides error:(NSError **)error
	NS_SWIFT_NAME(saveIdentityOverrides(_:));

/// The identity map from the store's data and the part library's records.
- (LDrawPartIdentity *) identityWithCatalogRecords:(nullable NSArray<NSDictionary *> *)catalogRecords;

/// The saved shortcuts of the library with this stamp, which
/// `+[LDrawShortcutMap libraryStampWithPartCount:paths:]` gives. Nil when none
/// are saved, or those of another library. Read from the file at each call.
/// Safe on any thread.
- (nullable LDrawShortcutMap *) shortcutsForLibraryStamp:(NSString *)stamp
	NS_SWIFT_NAME(shortcuts(forLibraryStamp:));

/// Replaces the saved shortcuts. Posts no change, since the store's data stays
/// as it was. Safe on any thread.
- (BOOL) saveShortcuts:(LDrawShortcutMap *)shortcuts libraryStamp:(NSString *)stamp error:(NSError **)error
	NS_SWIFT_NAME(saveShortcuts(_:libraryStamp:));


// MARK: - Numbers for shops

/// Nil until export numbers are saved, or when they cannot be read.
- (nullable LDrawExportNumbers *) exportNumbers;

/// Whether export numbers are saved. Cheap, since it does not read them.
- (BOOL) hasExportNumbers;

/// Replaces the export numbers.
- (BOOL) saveExportNumbers:(LDrawExportNumbers *)numbers error:(NSError **)error
	NS_SWIFT_NAME(saveExportNumbers(_:));

/// LDraw part name, as `+[LDrawPartIdentity normalizedPartName:]` gives it,
/// → a BrickLink number the user typed.
- (NSDictionary<NSString *, NSString *> *) bricklinkOverrides;

/// Replaces every BrickLink number typed by hand.
- (BOOL) saveBrickLinkOverrides:(NSDictionary<NSString *, NSString *> *)overrides error:(NSError **)error
	NS_SWIFT_NAME(saveBrickLinkOverrides(_:));


// MARK: - Names of other catalogs

/// Nil until catalog names are saved, or when they cannot be read.
- (nullable LDrawCatalogNames *) catalogNames;

/// Whether catalog names are saved. Cheap, since it does not read them.
- (BOOL) hasCatalogNames;

/// Replaces the catalog names.
- (BOOL) saveCatalogNames:(LDrawCatalogNames *)names error:(NSError **)error
	NS_SWIFT_NAME(saveCatalogNames(_:));

/// Reads the export numbers and the catalog names on a background queue, when
/// they are not read yet, so asking for them later does not wait. Call it on
/// the main queue, where the completion runs too.
- (void) loadNamesWithCompletion:(void (^)(void))completion NS_SWIFT_NAME(loadNames(completion:));


// MARK: - Numbers to search by

/// Nil until search numbers are saved, or when they cannot be read.
- (nullable LDrawSearchNumbers *) searchNumbers;

/// Replaces the search numbers. No change is posted, as only a search uses
/// them.
- (BOOL) saveSearchNumbers:(LDrawSearchNumbers *)numbers error:(NSError **)error
	NS_SWIFT_NAME(saveSearchNumbers(_:));

/// Reads the search numbers on a background queue, when they are not read yet.
/// Call it on the main queue, where the completion runs too.
- (void) loadSearchNumbersWithCompletion:(void (^)(void))completion NS_SWIFT_NAME(loadSearchNumbers(completion:));


// MARK: - Changes

/// Runs saves that belong together, posting one change at the end.
- (void) performChanges:(void (^NS_NOESCAPE)(void))changes;

@end

NS_ASSUME_NONNULL_END

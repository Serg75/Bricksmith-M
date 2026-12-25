//==============================================================================
//
//  File:       LDrawPartLimitSession.h
//  Package:    LDrawFeatures
//
//  Created by Sergey Slobodenyuk on 2026-10-26.
//
//==============================================================================

#import <Foundation/Foundation.h>

@class LDrawInventoryStore;
@class LDrawPaths;
@class LDrawPartIdentity;
@class LDrawPartLimit;
@class LDrawPartLimitTable;
@class LDrawShortcutMap;

NS_ASSUME_NONNULL_BEGIN

/// What the limits allow may have changed: a new default limit, new data in
/// the store, or a reloaded part library. Object is the session. No userInfo.
extern NSString * const LDrawPartLimitDidChangeNotification;


//------------------------------------------------------------------------------
///
/// @class      LDrawPartLimitSession
///
/// @abstract   The editor's parts limits and the tables built for them.
///
/// @discussion A host makes one, gives it the store and the part library's
///             records, and sets the default limit it keeps in its own
///             settings. Each model may have a limit of its own; the session
///             builds a table for any limit asked for, and keeps it until the
///             data changes. Then it posts
///             `LDrawPartLimitDidChangeNotification`, and every document checks
///             itself again. The identity map is built when first needed. Used
///             on the main thread.
///
//------------------------------------------------------------------------------
@interface LDrawPartLimitSession : NSObject

/// `paths` finds the part library's files.
- (instancetype) initWithStore:(LDrawInventoryStore *)store paths:(LDrawPaths *)paths NS_DESIGNATED_INITIALIZER;

/// A session with the shared paths.
- (instancetype) initWithStore:(LDrawInventoryStore *)store;
- (instancetype) init NS_UNAVAILABLE;

/// Where the sets, inventories and parts data come from.
@property (nonatomic, readonly) LDrawInventoryStore *store;

/// The default limit, for models with none of their own. Setting it builds
/// the table again and posts the notification, unless it is the same limit.
@property (nonatomic, copy) LDrawPartLimit *limit;

/// What the default limit allows, as `tableForLimit:` gives it.
@property (nonatomic, readonly) LDrawPartLimitTable *table;

/// How LDraw parts and colors match Rebrickable's. Built when first asked.
@property (nonatomic, readonly) LDrawPartIdentity *identity;

/// The identity map when it is built for the current data, else nil.
@property (nonatomic, readonly, nullable) LDrawPartIdentity *preparedIdentity;

/// Builds the identity map off the main thread, then calls the handler on the
/// main thread. Calls it at once when the map is ready. Without this, the map
/// is built on first use, which can stall the caller.
- (void) prepareIdentityThen:(void (^)(void))handler NS_SWIFT_NAME(prepareIdentity(then:));

/// The year Available now counts back from. Default the current year.
@property (nonatomic) NSInteger currentYear;

/// What a limit allows. A limit on an inventory the store does not have is in
/// force as no limit. Kept until the data changes.
- (LDrawPartLimitTable *) tableForLimit:(LDrawPartLimit *)limit NS_SWIFT_NAME(table(for:));

/// Builds a limit's table off the main thread, then calls the handler on the
/// main thread with it. Calls it at once when the table is kept. The first
/// table that reads the catalog takes a while, so this keeps the caller free.
- (void) prepareTableForLimit:(LDrawPartLimit *)limit
						 then:(void (^)(LDrawPartLimitTable *table))handler
	NS_SWIFT_NAME(prepareTable(for:then:));

/// The limit's table when it restricts and has the data it needs, else nil.
/// Only such a table narrows what the editor offers.
- (nullable LDrawPartLimitTable *) restrictingTableForLimit:(LDrawPartLimit *)limit
	NS_SWIFT_NAME(restrictingTable(for:));

/// The limits a menu offers: All Parts and Available Now, then each set and
/// combined inventory in the store. Each keeps the options of `limit`.
- (NSArray<LDrawPartLimit *> *) choosableLimitsWithOptionsOf:(LDrawPartLimit *)limit
	NS_SWIFT_NAME(choosableLimits(withOptionsOf:));

/// A table for one set or combined inventory, with the options of `limit`,
/// for browsing it whatever the limit is. Nil when the store does not have
/// it.
- (nullable LDrawPartLimitTable *) tableForInventoryIdentifier:(NSString *)identifier
												 withOptionsOf:(LDrawPartLimit *)limit
	NS_SWIFT_NAME(table(forInventoryIdentifier:withOptionsOf:));

/// The part library's records, for the keywords that name Rebrickable parts
/// and for moved parts, and the LDraw colors that are rubber, such as rubber
/// black, which only rubber parts are offered. Setting them builds everything
/// again; records equal to the last ones change nothing.
///
/// Once the parts data is needed, the session reads which of the records'
/// parts are shortcuts and then sets shortcuts. The read opens every part
/// file, so it runs on a background queue, and never for a user who never
/// limits parts. The store keeps what was read, so the files are read again
/// only when the library changes.
- (void) setCatalogRecords:(nullable NSArray<NSDictionary *> *)catalogRecords
		  rubberColorCodes:(nullable NSSet<NSNumber *> *)rubberColorCodes;

/// Whether anything uses the parts data: a limit, a set or an inventory.
@property (nonatomic, readonly) BOOL needsPartsData;

/// The part library's shortcuts, so assemblies and their pieces count alike.
/// When the read of them ends, the tables are built again and the notification
/// posts.
@property (nonatomic, readonly, nullable) LDrawShortcutMap *shortcuts;

/// Whether the parts data is needed and the shortcuts are not here yet. Until
/// they are, a part that sets only have inside an assembly, such as half of a
/// hinge, looks as if no set had it. The notification posts when they come.
@property (nonatomic, readonly) BOOL awaitsShortcuts;

@end

NS_ASSUME_NONNULL_END

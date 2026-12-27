//==============================================================================
//
//  File:       LDrawRebrickableUpdater.m
//  Package:    LDrawRebrickable
//
//  Purpose:    Keeps a store's Rebrickable data up to date: the downloads, the
//              catalog built from them, and imported sets.
//
//  Created by Sergey Slobodenyuk on 2026-10-26.
//
//==============================================================================

#import <LDrawRebrickable/LDrawRebrickableUpdater.h>

#import <LDrawInventory/LDrawCatalogNames.h>
#import <LDrawInventory/LDrawInventoryStore.h>
#import <LDrawInventory/LDrawPartIdentity.h>
#import <LDrawInventory/LDrawSearchNumbers.h>
#import <LDrawInventory/LDrawSetInventory.h>
#import <LDrawRebrickable/LDrawRebrickableCatalog.h>
#import <LDrawRebrickable/LDrawRebrickableColors.h>
#import <LDrawRebrickable/LDrawRebrickableDownloads.h>
#import <LDrawRebrickable/LDrawRebrickableMappings.h>
#import <LDrawRebrickable/LDrawRebrickableNames.h>
#import <LDrawRebrickable/LDrawRebrickableSearchNumbers.h>
#import <LDrawRebrickable/LDrawRebrickableSetImporter.h>
#import <LDrawRebrickable/LDrawRebrickableSetList.h>


@interface LDrawRebrickableUpdater ()

@property (nonatomic, readwrite) BOOL isUpdating;

@end


@implementation LDrawRebrickableUpdater
{
	LDrawRebrickableSetList	*setList;	// read once; replaced when the catalog is built
	dispatch_queue_t		 workQueue;
}


// MARK: - INITIALIZATION -


//========== initWithDownloads:store: ==========================================
//==============================================================================
- (instancetype) initWithDownloads:(LDrawRebrickableDownloads *)downloads store:(LDrawInventoryStore *)store
{
	self = [super init];
	if (self) {
		self->_downloads	= downloads;
		self->_store		= store;
		self->workQueue		= dispatch_queue_create("LDrawRebrickableUpdater", DISPATCH_QUEUE_SERIAL);
	}
	return self;
}


// MARK: - ACCESSORS -


//========== hasCatalog ========================================================
//==============================================================================
- (BOOL) hasCatalog
{
	return [self.store hasAvailability];
}


//========== lastCheckDate =====================================================
///
/// @abstract	Every update checks the inventory parts file, so its check date
/// 			stands for all the data.
///
//==============================================================================
- (NSDate *) lastCheckDate
{
	return [self hasCatalog] ? [self.downloads checkDateForFileNamed:@"inventory_parts"] : nil;
}


//========== isUpdateDueAfterDays: =============================================
//==============================================================================
- (BOOL) isUpdateDueAfterDays:(NSInteger)days
{
	NSDate *checked = [self lastCheckDate];

	if (days <= 0 || [self hasCatalog] == NO)
		return NO;
	return checked == nil || -[checked timeIntervalSinceNow] > days * 24 * 60 * 60;
}


// MARK: - CATALOG -


//========== updateCatalogForcing:completion: ==================================
///
/// @abstract	Downloads, then builds and saves the catalog when there is
/// 			something new.
///
//==============================================================================
- (NSProgress *) updateCatalogForcing:(BOOL)force completion:(void (^)(BOOL changed, NSError *error))completion
{
	NSArray *names = [LDrawRebrickableDownloads catalogFileNames];

	self.isUpdating = YES;

	return [self.downloads updateFilesNamed:names
									  force:force
							completionQueue:dispatch_get_main_queue()
								 completion:^(NSArray<NSString *> *changedNames, NSError *error) {
		// Files stored by an earlier run whose build failed count as new. A
		// catalog that cannot be read is built again too.
		BOOL needsCatalog = ([self.store availability] == nil || [self.downloads hasNewFilesNamed:names]);

		if (error != nil || needsCatalog == NO || [self.downloads hasFilesNamed:names] == NO)
		{
			self.isUpdating = NO;
			completion(NO, error);
			return;
		}

		dispatch_async(self->workQueue, ^{
			NSError					*buildError	= nil;
			LDrawRebrickableCatalog	*catalog	= [LDrawRebrickableCatalog catalogFromDownloads:self.downloads
																						  error:&buildError];
			dispatch_async(dispatch_get_main_queue(), ^{
				NSError	*saveError	= nil;
				BOOL	 saved		= NO;

				if (catalog != nil)
				{
					self->setList	= catalog.setList;
					saved			= [catalog saveIntoStore:self.store
												  colorLinks:[LDrawRebrickableColors builtInColorLinks]
													   error:&saveError];
				}
				if (saved)
					[self.downloads markFilesNamedAsUsed:names];
				self.isUpdating = NO;
				completion(saved, buildError ?: saveError);
			});
		});
	}];

}//end updateCatalogForcing:completion:


// MARK: - EXPORT NUMBERS -


//========== hasExportNumbers ==================================================
//==============================================================================
- (BOOL) hasExportNumbers
{
	return [self.store hasExportNumbers];
}


//========== updateExportNumbersForcing:completion: ============================
///
/// @abstract	Downloads the mapping files, then reads and saves the numbers
/// 			when there is something new.
///
//==============================================================================
- (NSProgress *) updateExportNumbersForcing:(BOOL)force completion:(void (^)(BOOL changed, NSError *error))completion
{
	NSArray *names = [LDrawRebrickableDownloads exportFileNames];

	return [self.downloads updateFilesNamed:names
									  force:force
							completionQueue:dispatch_get_main_queue()
								 completion:^(NSArray<NSString *> *changedNames, NSError *error) {
		BOOL needsNumbers = ([self.store exportNumbers] == nil || [self.downloads hasNewFilesNamed:names]);

		if (error != nil || needsNumbers == NO || [self.downloads hasFilesNamed:names] == NO)
		{
			completion(NO, error);
			return;
		}

		dispatch_async(self->workQueue, ^{
			NSError						*readError	= nil;
			LDrawRebrickableMappings	*mappings	= [LDrawRebrickableMappings mappingsFromDownloads:self.downloads
																								error:&readError];
			dispatch_async(dispatch_get_main_queue(), ^{
				NSError	*saveError	= nil;
				BOOL	 saved		= NO;

				if (mappings != nil)
					saved = [self.store saveExportNumbers:mappings.exportNumbers error:&saveError];
				if (saved)
					[self.downloads markFilesNamedAsUsed:names];
				completion(saved, readError ?: saveError);
			});
		});
	}];

}//end updateExportNumbersForcing:completion:


// MARK: - NAMES -


//========== updateCatalogNamesWithCompletion: =================================
///
/// @abstract	Reads the names again when the files are not the ones the saved
/// 			names were read from.
///
//==============================================================================
- (void) updateCatalogNamesWithCompletion:(void (^)(BOOL changed, NSError *error))completion
{
	[self.store loadNamesWithCompletion:^{
		NSString *stamp = [LDrawRebrickableNames stampOfDownloads:self.downloads];

		if (	[self.downloads hasFilesNamed:[LDrawRebrickableNames fileNames]] == NO
			||	[[[self.store catalogNames] stamp] isEqualToString:stamp] )
		{
			completion(NO, nil);
			return;
		}

		dispatch_async(self->workQueue, ^{
			NSError				*readError	= nil;
			LDrawCatalogNames	*names		= [LDrawRebrickableNames catalogNamesFromDownloads:self.downloads
																						 error:&readError];
			dispatch_async(dispatch_get_main_queue(), ^{
				NSError	*saveError	= nil;
				BOOL	 saved		= NO;

				if (names != nil)
					saved = [self.store saveCatalogNames:names error:&saveError];
				completion(saved, readError ?: saveError);
			});
		});
	}];

}//end updateCatalogNamesWithCompletion:


//========== updateSearchNumbersWithCompletion: ================================
///
/// @abstract	Reads the numbers again when the files are not the ones the
/// 			saved numbers were read from.
///
//==============================================================================
- (void) updateSearchNumbersWithCompletion:(void (^)(BOOL changed, NSError *error))completion
{
	[self.store loadSearchNumbersWithCompletion:^{
		NSString *stamp = [LDrawRebrickableSearchNumbers stampOfDownloads:self.downloads];

		if (	[self.downloads hasFilesNamed:[LDrawRebrickableSearchNumbers fileNames]] == NO
			||	[[[self.store searchNumbers] stamp] isEqualToString:stamp] )
		{
			completion(NO, nil);
			return;
		}

		dispatch_async(self->workQueue, ^{
			NSError				*readError	= nil;
			LDrawSearchNumbers	*numbers	= [LDrawRebrickableSearchNumbers searchNumbersFromDownloads:self.downloads
																								  error:&readError];
			dispatch_async(dispatch_get_main_queue(), ^{
				NSError	*saveError	= nil;
				BOOL	 saved		= NO;

				if (numbers != nil)
					saved = [self.store saveSearchNumbers:numbers error:&saveError];
				completion(saved, readError ?: saveError);
			});
		});
	}];

}//end updateSearchNumbersWithCompletion:


// MARK: - IDENTITY -


//========== updateIdentityData: ===============================================
///
/// @abstract	Saved data keeps the color links it was built with, so a newer
/// 			shipped table reaches it only through this. Data saved without
/// 			rubber parts gets them here.
///
//==============================================================================
- (BOOL) updateIdentityData:(NSError **)error
{
	NSDictionary	*data	= [self.store rebrickableIdentityData];
	NSDictionary	*links	= [LDrawRebrickableColors builtInColorLinks];
	NSSet			*rubber	= nil;

	if (data == nil)
		return YES;

	if (	[LDrawPartIdentity rubberPartNumbersInRebrickableData:data] == nil
		&&	[self.downloads hasFilesNamed:@[@"parts"]] )
	{
		rubber = [LDrawRebrickableCatalog rubberPartNumbersFromDownloads:self.downloads error:error];
		if (rubber == nil)
			return NO;
	}
	if (rubber == nil && [links isEqualToDictionary:[LDrawPartIdentity colorLinksInRebrickableData:data]])
		return YES;

	data = [LDrawPartIdentity rebrickableDataByUpdating:data
											  partLinks:nil
											 colorLinks:links
											  relations:nil
									   knownPartNumbers:nil
									  rubberPartNumbers:rubber];
	return [self.store saveRebrickableIdentityData:data error:error];

}//end updateIdentityData:


// MARK: - SETS -


//========== loadSetListWithCompletion: ========================================
//==============================================================================
- (void) loadSetListWithCompletion:(void (^)(LDrawRebrickableSetList *setList, NSError *error))completion
{
	if (self->setList != nil)
	{
		completion(self->setList, nil);
		return;
	}

	dispatch_async(self->workQueue, ^{
		NSError					*error	= nil;
		LDrawRebrickableSetList	*list	= [LDrawRebrickableSetList setListFromDownloads:self.downloads error:&error];

		dispatch_async(dispatch_get_main_queue(), ^{
			if (list != nil)
				self->setList = list;
			completion(list, error);
		});
	});

}//end loadSetListWithCompletion:


//========== importSetNumber:completion: =======================================
//==============================================================================
- (void) importSetNumber:(NSString *)setNumber
			  completion:(void (^)(LDrawSetInventory *setInventory, NSError *error))completion
{
	[self loadSetListWithCompletion:^(LDrawRebrickableSetList *list, NSError *listError) {
		if (list == nil)
		{
			completion(nil, listError);
			return;
		}

		dispatch_async(self->workQueue, ^{
			NSError				*error	= nil;
			LDrawSetInventory	*set	= [LDrawRebrickableSetImporter setInventoryForNumber:setNumber
																			   fromDownloads:self.downloads
																					 setList:list
																					   error:&error];
			dispatch_async(dispatch_get_main_queue(), ^{
				NSError *saveError = nil;

				if (set != nil)
					[self.store saveSetInventory:set error:&saveError];
				completion(saveError == nil ? set : nil, error ?: saveError);
			});
		});
	}];

}//end importSetNumber:completion:

@end

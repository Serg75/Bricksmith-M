//==============================================================================
//
// File:		PieceCountPanel.h
//
// Purpose:		Dialog to display the dimensions for a model.
//
//  Created by Allen Smith on 8/21/05.
//  Copyright 2005. All rights reserved.
//==============================================================================
#import <Cocoa/Cocoa.h>

#import "DialogPanel.h"

@class LDrawFile;
@class LDrawMPDModel;
@class LDrawPartLimitReport;
@class LDrawPartReport;

NS_ASSUME_NONNULL_BEGIN

@interface PieceCountPanel : DialogPanel
{
	__weak LDrawFile		*file;
	__weak LDrawMPDModel	*activeModel;
	LDrawPartReport			*partReport;
	NSMutableArray			*flattenedReport;
	LDrawPartLimitReport	*limitReport;		// the document's last check, or nil
	NSButton				*problemsOnlyCheckbox;
}

//Initialization
+ (PieceCountPanel *) pieceCountPanelForFile:(LDrawFile *)fileIn;
- (instancetype) initWithFile:(LDrawFile *)file;

//Accessors
- (nullable LDrawMPDModel *) activeModel;
- (LDrawFile *) file;
- (LDrawPartReport *) partReport;

- (void) setActiveModel:(nullable LDrawMPDModel *)newModel;
- (void) setFile:(LDrawFile *)newFile;
- (void) setPartReport:(LDrawPartReport *)newPartReport;
- (void) setTableDataSource:(NSMutableArray *) newReport;

// With a limit on, adds Owned and Status columns and Problems Only, and lists
// the problems first.
- (void) setLimitReport:(nullable LDrawPartLimitReport *)report;

//Actions
- (IBAction) exportButtonClicked:(nullable id)sender;

//Utilities
- (void) syncSelectionAndPartDisplayed;

@end

NS_ASSUME_NONNULL_END

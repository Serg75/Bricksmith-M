//==============================================================================
//
// File:		DimensionsPanel.h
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

NS_ASSUME_NONNULL_BEGIN

@interface DimensionsPanel : DialogPanel
{
	LDrawFile		*file;
	LDrawMPDModel	*activeModel;

	__weak IBOutlet NSTableView		*dimensionsTable;
}

//Initialization
+ (DimensionsPanel *) dimensionPanelForFile:(LDrawFile *)fileIn;
- (instancetype) initWithFile:(LDrawFile *)file;

//Accessors
- (nullable LDrawMPDModel *) activeModel;
- (LDrawFile *) file;
- (void) setActiveModel:(nullable LDrawMPDModel *)newModel;
- (void) setFile:(LDrawFile *)newFile;

// Actions
- (IBAction) legonianRulerButtonClicked:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END

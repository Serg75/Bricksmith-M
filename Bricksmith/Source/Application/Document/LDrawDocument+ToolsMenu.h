//==============================================================================
//
// File:		LDrawDocument+ToolsMenu.h
//
// Purpose:		The Tools menu's actions: the inspector, the file contents, the
//				grid, and the dimensions and piece count panels.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (ToolsMenu)

- (IBAction) showInspector:(nullable id)sender;
- (IBAction) toggleFileContents:(nullable id)sender;
- (IBAction) gridGranularityMenuChanged:(nullable id)sender;
- (IBAction) gridOrientationModeChanged:(nullable id)sender;
- (IBAction) showDimensions:(nullable id)sender;
- (IBAction) showPieceCount:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END

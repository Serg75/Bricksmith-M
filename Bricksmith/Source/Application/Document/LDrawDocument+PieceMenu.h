//==============================================================================
//
// File:		LDrawDocument+PieceMenu.h
//
// Purpose:		The Piece menu's actions: hiding and showing parts, going to a
//				part's model, snapping to the grid, mirroring and grouping.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (PieceMenu)

- (IBAction) showParts:(nullable id)sender;
- (IBAction) hideParts:(nullable id)sender;
- (IBAction) showAllParts:(nullable id)sender;
- (IBAction) gotoModel:(nullable id)sender;
- (IBAction) compareWithLibrary:(nullable id)sender;
- (IBAction) snapSelectionToGrid:(nullable id)sender;
- (IBAction) snapSelectionToGridX:(nullable id)sender;
- (IBAction) snapSelectionToGridY:(nullable id)sender;
- (IBAction) snapSelectionToGridZ:(nullable id)sender;
- (IBAction) mirroredSelectionByX:(nullable id)sender;
- (IBAction) setGroup:(nullable id)sender;

@end

NS_ASSUME_NONNULL_END

//==============================================================================
//
// File:		LDrawDocument+Pasteboard.h
//
// Purpose:		Copying lines of the file to a pasteboard, and pasting them from
//				one.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (Pasteboard)

- (void) writeDirectives:(NSArray *)directives toPasteboard:(NSPasteboard *)pasteboard;

// Pastes the directives on a pasteboard and returns what was added, or nil.
// A nil parent and an index of NSNotFound paste in the default place.
- (nullable NSArray *) pasteFromPasteboard:(NSPasteboard *)pasteboard
					 preventNameCollisions:(BOOL)renameModels
									parent:(nullable LDrawContainer *)parent
									 index:(NSInteger)insertAtIndex
							 nextToSimilar:(BOOL)nextToSimilar;

@end

NS_ASSUME_NONNULL_END

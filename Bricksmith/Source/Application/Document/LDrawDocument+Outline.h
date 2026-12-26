//==============================================================================
//
// File:		LDrawDocument+Outline.h
//
// Purpose:		The file contents outline: its rows, dragging and dropping in it,
//				and how a row is drawn.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (Outline)

// A row's text in the color of its kind of line.
- (NSAttributedString *) formatDirective:(LDrawDirective *)item withStringRepresentation:(NSString *)representation;

// The outline view finds the other methods by name, so they are not declared.

@end

NS_ASSUME_NONNULL_END

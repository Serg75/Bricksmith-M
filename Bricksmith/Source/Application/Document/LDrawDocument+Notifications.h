//==============================================================================
//
// File:		LDrawDocument+Notifications.h
//
// Purpose:		What the document does when the file, the part library or a
//				preference changes.
//
//  Created by Sergey Slobodenyuk on 2026-12-26.
//==============================================================================
#import "LDrawDocument.h"

NS_ASSUME_NONNULL_BEGIN

@interface LDrawDocument (Notifications)

- (void)partChanged:(NSNotification *)notification;
- (void)docChanged:(NSNotification *)notification;
- (void)stepChanged:(NSNotification *)notification;
- (void)syntaxColorChanged:(NSNotification *)notification;
- (void)groupSuppressionChanged:(NSNotification *)notification;
- (void)stepGhostingChanged:(NSNotification *)notification;
- (void)ghostAlphaChanged:(NSNotification *)notification;

@end

NS_ASSUME_NONNULL_END

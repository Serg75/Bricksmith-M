//==============================================================================
//
// Category: NSUserDefaults+Color.h
//
//		Convenient window utility methods.
//
//  Created by Allen Smith on 3/12/05.
//  Copyright 2005. All rights reserved.
//==============================================================================
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN


@interface NSUserDefaults (Color)

- (void)setColor:(NSColor *)aColor forKey:(NSString *)aKey;
- (nullable NSColor *)colorForKey:(NSString *)aKey;

@end

NS_ASSUME_NONNULL_END

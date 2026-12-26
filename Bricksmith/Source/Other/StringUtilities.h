//==============================================================================
//
// File:		StringUtilities.h
//
// Purpose:		General string utility methods.
//
// Modified:	12/21/2008 Allen Smith. Creation Date.
//
//==============================================================================
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN


@interface StringUtilities : NSObject
{

}

+ (NSString *) nextCopyNameForString:(NSString *)originalString;
+ (NSString *) nextCopyPathForFilePath:(NSString *)basePath;

@end

NS_ASSUME_NONNULL_END

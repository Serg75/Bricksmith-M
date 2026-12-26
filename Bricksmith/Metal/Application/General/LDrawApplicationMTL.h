//==============================================================================
//
//	LDrawApplicationMTL.h
//	Bricksmith
//
//	Purpose:	This is the "application controller." Here we find application-
//				wide instance variables and actions, as well as application
//				delegate code for startup and shutdown.
//
//	Info:		This category contains Metal-related code. Shared GPU methods
//				(makeCurrentSharedContext, makeSharedContext) are declared on
//				LDrawApplication.
//
//	Created by Sergey Slobodenyuk on 2023-06-07.
//
//==============================================================================

#import "LDrawApplication.h"

NS_ASSUME_NONNULL_BEGIN


@interface LDrawApplication (Metal)
@end

NS_ASSUME_NONNULL_END

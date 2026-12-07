#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Swift cannot catch an Objective-C exception: it ends the process. Some
/// AVFoundation calls raise one instead of returning an error.
@interface ZMObjCException : NSObject

/// Runs `block`; an exception it raises comes back as an error.
+ (BOOL)catchException:(NS_NOESCAPE void (^)(void))block error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Runs the embedded Node.js (nodejs-mobile). Node can run only once per process.
@interface NodeEngine : NSObject
+ (int)runWithArguments:(NSArray<NSString *> *)arguments;
@end

NS_ASSUME_NONNULL_END

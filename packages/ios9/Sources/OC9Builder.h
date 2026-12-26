#import <Foundation/Foundation.h>
@class OC9Workspace;
@interface OC9Builder : NSObject
@property(atomic) BOOL cancelled;
+ (NSDictionary *)capabilities;
- (NSDictionary *)build:(OC9Workspace *)workspace;
- (NSDictionary *)install:(OC9Workspace *)workspace;
@end

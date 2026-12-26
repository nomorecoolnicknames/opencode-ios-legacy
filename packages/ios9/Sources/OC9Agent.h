#import <Foundation/Foundation.h>
@class OC9Workspace;
@interface OC9Agent : NSObject
@property(nonatomic, strong) OC9Workspace *workspace;
@property(nonatomic, copy) void (^event)(NSDictionary *);
@property(nonatomic, copy) void (^finished)(NSDictionary *);
- (void)start:(NSDictionary *)task;
- (void)answer:(NSString *)identifier allow:(BOOL)allow;
- (void)stop;
@end

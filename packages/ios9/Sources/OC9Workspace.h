#import <Foundation/Foundation.h>

NSString *OC9String(id value);
NSString *OC9JSON(id obj);
NSString *OC9Resource(NSString *file);

@interface OC9Workspace : NSObject
@property(nonatomic, readonly) NSString *directory;
@property(nonatomic, readonly) NSString *projectID;
@property(nonatomic, readonly) NSString *projectName;
@property(nonatomic, readonly) NSString *sources;
@property(nonatomic, readonly) NSString *selected;
@property(nonatomic, readonly) NSString *sessionID;
@property(nonatomic, readonly) NSArray *history;
@property(nonatomic, readonly) NSArray *files;
@property(nonatomic, readonly) NSString *archive;
@property(nonatomic, readonly) NSString *bundleID;
- (NSDictionary *)snapshot;
- (NSDictionary *)createProject:(NSString *)name;
- (NSDictionary *)selectProject:(NSString *)identifier;
- (NSDictionary *)selectSession:(NSString *)identifier;
- (NSDictionary *)openFile:(NSString *)path;
- (NSDictionary *)saveFile:(NSString *)path text:(NSString *)text;
- (NSDictionary *)undo:(NSString *)path;
- (NSString *)readFile:(NSString *)path;
- (NSArray *)matches:(NSString *)query;
- (void)append:(NSDictionary *)message;
@end

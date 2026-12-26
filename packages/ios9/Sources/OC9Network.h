#import <Foundation/Foundation.h>

BOOL OC9EndpointAllowed(NSURL *url, BOOL keyed);
NSString *OC9CredentialAccount(NSDictionary *provider);
NSString *OC9Credential(NSString *account);
BOOL OC9SetCredential(NSString *account, NSString *value);

@interface OC9Network : NSObject
- (NSDictionary *)open:(NSDictionary *)request base:(NSString *)base;
- (NSDictionary *)receive;
- (void)cancel;
@end

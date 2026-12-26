#import "OC9Network.h"
#import "OC9Workspace.h"
#import <Security/Security.h>
#include <arpa/inet.h>
#include <curl/curl.h>
#include <mach/mach_time.h>
#include <mbedtls/platform_time.h>

BOOL OC9EndpointAllowed(NSURL *url, BOOL keyed) {
    if (!url.host.length || url.user || url.password || url.fragment) return NO;
    if ([url.scheme.lowercaseString isEqual:@"https"]) return YES;
    if (![url.scheme.lowercaseString isEqual:@"http"]) return NO;
    if ([url.host isEqual:@"localhost"] || [url.host isEqual:@"::1"] || [url.host isEqual:@"[::1]"]) return YES;
    struct in_addr address;
    if (inet_pton(AF_INET,url.host.UTF8String,&address) != 1) return NO;
    uint32_t ip = ntohl(address.s_addr);
    if ((ip >> 24) == 127) return YES;
    if (keyed) return NO;
    return (ip >> 24) == 10 || (ip >> 20) == 0xac1 || (ip >> 16) == 0xc0a8;
}

NSString *OC9CredentialAccount(NSDictionary *provider) {
    NSURL *url = [NSURL URLWithString:OC9String(provider[@"base"])];
    if (!url.host.length) return nil;
    return [NSString stringWithFormat:@"%@|%@",provider[@"provider"],url.absoluteString];
}

static NSDictionary *query(NSString *account) {
    return @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService:@"org.opencode9.api",
             (__bridge id)kSecAttrAccount:account};
}

static NSMutableDictionary *memoryKeys(void) {
    static NSMutableDictionary *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ keys = [NSMutableDictionary dictionary]; });
    return keys;
}

NSString *OC9Credential(NSString *account) {
    if (!account.length) return nil;
    @synchronized(memoryKeys()) {
        if (memoryKeys()[account]) return memoryKeys()[account];
        NSMutableDictionary *fields = [query(account) mutableCopy];
        fields[(__bridge id)kSecReturnData] = @YES;
        CFTypeRef data = NULL;
        if (SecItemCopyMatching((__bridge CFDictionaryRef)fields, &data) != errSecSuccess) return nil;
        return [[NSString alloc] initWithData:CFBridgingRelease(data) encoding:NSUTF8StringEncoding];
    }
}

BOOL OC9SetCredential(NSString *account, NSString *value) {
    if (!account.length) return NO;
    @synchronized(memoryKeys()) {
        NSDictionary *criteria = query(account);
        if (!value.length) {
            OSStatus status = SecItemDelete((__bridge CFDictionaryRef)criteria);
            [memoryKeys() removeObjectForKey:account];
            return status == errSecSuccess || status == errSecItemNotFound;
        }
        NSDictionary *fields = @{(__bridge id)kSecValueData:[value dataUsingEncoding:NSUTF8StringEncoding],
                                  (__bridge id)kSecAttrAccessible:(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly};
        OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)criteria,(__bridge CFDictionaryRef)fields);
        if (status == errSecItemNotFound) {
            NSMutableDictionary *item = [criteria mutableCopy];
            [item addEntriesFromDictionary:fields];
            status = SecItemAdd((__bridge CFDictionaryRef)item,NULL);
        }
        if (status == errSecSuccess) [memoryKeys() removeObjectForKey:account];
        else memoryKeys()[account] = value;
        return status == errSecSuccess;
    }
}

// Old iOS SDKs lack clock_gettime. Mbed TLS asks for elapsed milliseconds.
mbedtls_ms_time_t mbedtls_ms_time(void) {
    mach_timebase_info_data_t info;
    mach_timebase_info(&info);
    uint64_t ticks = mach_absolute_time();
    return (mbedtls_ms_time_t)((double)ticks * info.numer / info.denom / 1000000.0);
}

@interface OC9Network ()
@property(nonatomic,strong) NSCondition *lock;
@property(nonatomic,strong) NSMutableData *buffer;
@property(nonatomic,strong) NSDictionary *response;
@property(nonatomic,copy) NSString *failure;
@property(atomic) BOOL done;
@property(nonatomic) NSUInteger received;
@property(nonatomic) NSUInteger readable;
@property(nonatomic) CURL *transfer;
@property(nonatomic,copy) NSString *url;
- (void)finish:(NSString *)failure;
- (BOOL)publishHeaders;
@end

@implementation OC9Network

- (instancetype)init {
    if ((self = [super init])) {
        self.lock = [NSCondition new];
        self.buffer = [NSMutableData data];
    }
    return self;
}

// The transfer and its handle belong to the network thread. The QuickJS worker
// waits only for response metadata, then consumes complete UTF-8 lines.
- (BOOL)publishHeaders {
    if (self.done) return NO;
    if (self.response) return YES;
    long status = 0;
    if (curl_easy_getinfo(self.transfer,CURLINFO_RESPONSE_CODE,&status) != CURLE_OK || !status) {
        [self finish:@"Нет ответа от провайдера."];
        return NO;
    }
    if (status >= 300 && status < 400) {
        [self finish:@"Провайдер вернул перенаправление. Укажите конечный адрес API."];
        return NO;
    }
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    struct curl_header *h = NULL;
    while ((h = curl_easy_nextheader(self.transfer, CURLH_HEADER, -1, h))) {
        NSString *name = [NSString stringWithUTF8String:h->name];
        NSString *value = [NSString stringWithUTF8String:h->value];
        if (name.length && value) headers[name] = value;
    }
    [self.lock lock];
    if (!self.done) self.response = @{@"status":@(status),@"headers":headers,@"url":self.url};
    [self.lock broadcast];
    [self.lock unlock];
    return !self.done;
}

static int stopped(void *ctx, curl_off_t total, curl_off_t read, curl_off_t sending, curl_off_t sent) {
    return ((__bridge OC9Network *)ctx).done;
}

static size_t incoming(char *bytes, size_t size, size_t count, void *ctx) {
    @autoreleasepool {
        OC9Network *client = (__bridge OC9Network *)ctx;
        if (![client publishHeaders]) return 0;
        size_t length = size * count;
        [client.lock lock];
        client.received += length;
        if (client.received > 12*1024*1024) {
            client.failure = @"Ответ провайдера больше 12 МиБ.";
            client.done = YES;
        } else if (!client.done) {
            size_t end = length;
            while (end && bytes[end-1] != '\n') --end;
            if (end) client.readable = client.buffer.length + end;
            [client.buffer appendBytes:bytes length:length];
        }
        [client.lock broadcast];
        [client.lock unlock];
        return client.done ? 0 : length;
    }
}

- (void)send:(NSDictionary *)request {
    static dispatch_once_t once;
    static CURLcode ready;
    dispatch_once(&once, ^{ ready = curl_global_init(CURL_GLOBAL_DEFAULT); });
    if (self.done) return;
    CURL *handle = ready == CURLE_OK ? curl_easy_init() : NULL;
    if (!handle) { [self finish:@"Не удалось создать клиент HTTP."]; return; }
    self.transfer = handle;
    struct curl_slist *fields = NULL;
    NSData *body = [OC9String(request[@"body"]) dataUsingEncoding:NSUTF8StringEncoding];
    NSString *ca = OC9Resource(@"cacert.generated.pem");
    CURLcode code = CURLE_OK;
    NSDictionary *given = request[@"headers"];
    for (NSString *name in given) {
        NSString *value = OC9String(given[name]);
        if ([@[@"content-length",@"host",@"transfer-encoding",@"connection",@"expect"] containsObject:name.lowercaseString]) continue;
        NSString *line = [NSString stringWithFormat:@"%@: %@",name,value];
        if ([line rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound) {
            [self finish:@"Некорректный заголовок запроса."];
            break;
        }
        struct curl_slist *next = curl_slist_append(fields,line.UTF8String);
        if (!next) { [self finish:@"Не хватает памяти."]; break; }
        fields = next;
    }
    // Stop on any rejected option. Never retry a failed TLS exchange in plain text.
#define SET(option,value) if (code == CURLE_OK) code = curl_easy_setopt(handle,option,value)
    SET(CURLOPT_URL,self.url.UTF8String);
    SET(CURLOPT_PROTOCOLS_STR,"http,https");
    SET(CURLOPT_FOLLOWLOCATION,0L);
    SET(CURLOPT_SSL_VERIFYPEER,1L);
    SET(CURLOPT_SSL_VERIFYHOST,2L);
    SET(CURLOPT_CAINFO,ca.fileSystemRepresentation);
    SET(CURLOPT_SSLVERSION,(long)CURL_SSLVERSION_TLSv1_2);
    SET(CURLOPT_NOSIGNAL,1L);
    SET(CURLOPT_CONNECTTIMEOUT,30L);
    SET(CURLOPT_TIMEOUT,300L);
    SET(CURLOPT_HTTPHEADER,fields);
    SET(CURLOPT_POST,1L);
    SET(CURLOPT_POSTFIELDSIZE,(long)body.length);
    SET(CURLOPT_COPYPOSTFIELDS,body.bytes);
    SET(CURLOPT_WRITEFUNCTION,incoming);
    SET(CURLOPT_WRITEDATA,(__bridge void *)self);
    SET(CURLOPT_NOPROGRESS,0L);
    SET(CURLOPT_XFERINFOFUNCTION,stopped);
    SET(CURLOPT_XFERINFODATA,(__bridge void *)self);
#undef SET
    if (!self.done && code == CURLE_OK) code = curl_easy_perform(handle);
    if (!self.done) {
        if (code == CURLE_OK) {
            if ([self publishHeaders]) [self finish:nil];
        } else if (code == CURLE_PEER_FAILED_VERIFICATION || code == CURLE_SSL_CACERT_BADFILE) {
            [self finish:@"Не удалось проверить сертификат. Проверьте адрес сервера и дату на устройстве."];
        } else {
            [self finish:[NSString stringWithFormat:@"Ошибка сети (%d) · %s", (int)code,curl_easy_strerror(code)]];
        }
    }
    curl_easy_cleanup(handle);
    self.transfer = NULL;
    curl_slist_free_all(fields);
}

- (NSDictionary *)open:(NSDictionary *)request base:(NSString *)base {
    NSURL *url = [NSURL URLWithString:OC9String(request[@"url"])];
    NSURL *expected = [NSURL URLWithString:base];
    if (!url || ![url.host.lowercaseString isEqual:expected.host.lowercaseString] ||
        ![url.scheme isEqual:expected.scheme] || url.port.integerValue != expected.port.integerValue ||
        !OC9EndpointAllowed(url,NO) || ![request[@"method"] isEqual:@"POST"])
        return @{@"error":@"Недопустимый адрес провайдера."};
    self.url = url.absoluteString;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT,0), ^{
        @autoreleasepool { [self send:request]; }
    });
    [self.lock lock];
    while (!self.response && !self.done) [self waitForData];
    NSDictionary *reply = self.response ? @{@"data":self.response} : @{@"error":self.failure ?: @"Нет ответа."};
    [self.lock unlock];
    return reply;
}

- (void)waitForData {
    if (![self.lock waitUntilDate:[NSDate dateWithTimeIntervalSinceNow:125]]) {
        self.failure = @"Превышено время ожидания провайдера.";
        self.done = YES;
    }
}

- (NSDictionary *)receive {
    [self.lock lock];
    while (!self.readable && !self.done) [self waitForData];
    NSUInteger n = self.done ? self.buffer.length : self.readable;
    NSDictionary *result;
    if (self.failure) result = @{@"error":self.failure};
    else if (!n) result = @{@"data":NSNull.null};
    else {
        NSString *text = [[NSString alloc] initWithBytes:self.buffer.bytes length:n encoding:NSUTF8StringEncoding];
        [self.buffer replaceBytesInRange:NSMakeRange(0,n) withBytes:NULL length:0];
        self.readable = 0;
        result = text ? @{@"data":text} : @{@"error":@"Ответ не в UTF-8."};
    }
    [self.lock unlock];
    return result;
}

- (void)finish:(NSString *)failure {
    [self.lock lock];
    if (!self.done) self.failure = failure;
    self.done = YES;
    [self.lock broadcast];
    [self.lock unlock];
}

- (void)cancel {
    [self finish:@"Запрос отменён."];
}
@end

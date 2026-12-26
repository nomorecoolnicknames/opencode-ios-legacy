#import "OC9Agent.h"
#import "OC9Builder.h"
#import "OC9Runtime.h"
#import "OC9Network.h"
#import "OC9Workspace.h"

@interface OC9Agent ()
@property(atomic) BOOL cancelled;
@property(atomic,strong) OC9Network *network;
@property(nonatomic,strong) OC9Builder *builder;
@property(nonatomic,strong) NSCondition *approval;
@property(nonatomic,copy) NSString *pendingID;
@property(nonatomic) BOOL allowed;
@property(nonatomic,copy) NSString *base;
@property(nonatomic) BOOL plan;
@property(nonatomic) BOOL needsBuild;
@property(nonatomic) BOOL failedBuild;
@property(nonatomic,strong) NSMutableArray *trace;
@property(nonatomic,copy) NSString *buildStatus;
- (NSDictionary *)handle:(NSString *)action args:(NSDictionary *)args;
@end

static char *invoke(void *opaque, const char *action, const char *input) {
    @autoreleasepool {
        OC9Agent *agent = (__bridge OC9Agent *)opaque;
        NSData *bytes = [NSData dataWithBytesNoCopy:(void *)input length:strlen(input) freeWhenDone:NO];
        id args = [NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL];
        if (![args isKindOfClass:NSDictionary.class]) return NULL;
        NSString *json = OC9JSON([agent handle:[NSString stringWithUTF8String:action] args:args]);
        return json ? strdup(json.UTF8String) : NULL;
    }
}

static bool shouldStop(void *opaque) {
    return ((__bridge OC9Agent *)opaque).cancelled;
}

@implementation OC9Agent

- (instancetype)init {
    if ((self = [super init])) {
        self.approval = [NSCondition new];
        self.builder = [OC9Builder new];
        self.trace = [NSMutableArray array];
    }
    return self;
}

- (void)start:(NSDictionary *)task {
    NSThread *thread = [[NSThread alloc] initWithTarget:self selector:@selector(run:) object:task];
    thread.name = @"OpenCode worker";
    thread.stackSize = 4*1024*1024;
    [thread start];
}

- (void)stop {
    self.cancelled = YES;
    self.builder.cancelled = YES;
    [self.network cancel];
    [self.approval lock];
    [self.approval broadcast];
    [self.approval unlock];
}

- (void)emit:(NSDictionary *)event {
    dispatch_async(dispatch_get_main_queue(), ^{ if (self.event) self.event(event); });
}

- (BOOL)confirm:(NSDictionary *)event {
    [self.approval lock];
    self.pendingID = NSUUID.UUID.UUIDString;
    self.allowed = NO;
    NSMutableDictionary *notice = [event mutableCopy];
    notice[@"kind"] = @"approval";
    notice[@"id"] = self.pendingID;
    [self emit:notice];
    while (self.pendingID && !self.cancelled) [self.approval wait];
    BOOL result = self.allowed && !self.cancelled;
    [self.approval unlock];
    return result;
}

- (void)answer:(NSString *)identifier allow:(BOOL)allow {
    [self.approval lock];
    if ([self.pendingID isEqual:identifier]) {
        self.allowed = allow;
        self.pendingID = nil;
        [self.approval broadcast];
    }
    [self.approval unlock];
}

- (NSDictionary *)compile:(BOOL)launch {
    self.needsBuild = NO;
    [self emit:@{@"kind":@"build",@"log":@"Сборка armv7…",@"working":@YES}];
    NSDictionary *built = [self.builder build:self.workspace];
    self.failedBuild = ![built[@"success"] boolValue];
    self.buildStatus = !self.failedBuild ? @"IPA собран · без установки" : @"Сборка не прошла";
    [self emit:@{@"kind":@"build",@"log":built[@"log"],@"ok":built[@"success"],@"status":self.buildStatus}];
    if (!launch || ![built[@"success"] boolValue] || self.cancelled) return built;
    if (![OC9Builder.capabilities[@"installer"] boolValue])
        return @{@"success":@YES,@"installed":@NO,@"opened":@NO,
                 @"log":@"Studio.ipa готов. Установщик appinst недоступен. Используйте экспорт IPA."};
    if (![self confirm:@{@"name":@"run",@"project":self.workspace.projectName,
                         @"bundle":self.workspace.bundleID}]) return @{@"success":@NO,@"log":@"Установка отклонена."};
    NSDictionary *result = [self.builder install:self.workspace];
    self.buildStatus = [result[@"installed"] boolValue] ?
        ([result[@"opened"] boolValue] ? @"Установлено · запрошен запуск" : @"Установлено · откройте с рабочего стола") :
        @"IPA собран · ошибка установки";
    [self emit:@{@"kind":@"build",@"log":result[@"log"],@"ok":result[@"success"],@"status":self.buildStatus}];
    return result;
}

- (id)perform:(NSString *)name input:(NSDictionary *)input {
    NSString *path = OC9String(input[@"path"]);
    if ([name isEqual:@"list"]) return self.workspace.files;
    if ([name isEqual:@"grep"]) return [self.workspace matches:OC9String(input[@"query"])];
    if ([name isEqual:@"read"]) {
        NSString *text = [self.workspace readFile:path];
        if (!text) return @{@"error":@"File unavailable. Use list for project filenames."};
        return text.length <= 64000 ? text : @{@"error":@"File larger than 64000 characters. Use grep and edit."};
    }
    if (self.plan) return @{@"error":@"Planning is read-only."};
    if ([name isEqual:@"build"] || [name isEqual:@"run"]) return [self compile:[name isEqual:@"run"]];
    if (![name isEqual:@"write"] && ![name isEqual:@"edit"]) return @{@"error":@"Unknown tool."};
    NSString *before = [self.workspace readFile:path];
    NSString *after = input[@"content"];
    if ([name isEqual:@"edit"]) {
        NSString *target = OC9String(input[@"old"]);
        if (!before || !target.length || ![input[@"replacement"] isKindOfClass:NSString.class] ||
            [[before componentsSeparatedByString:target] count] != 2)
            return @{@"error":@"Expected exactly one occurrence of old text. Read the file and retry."};
        after = [before stringByReplacingOccurrencesOfString:target withString:input[@"replacement"]];
    }
    if (!path.length || ![after isKindOfClass:NSString.class]) return @{@"error":@"Invalid path or contents."};
    if ([before isEqual:after]) return @{@"success":@YES,@"changed":@NO};
    BOOL approved = [self confirm:@{@"name":name,@"path":path,@"before":before ?: @"",@"after":after}];
    if (!approved) return @{@"error":@"The user declined this change. Do not retry it.",@"declined":@YES};
    NSString *now = [self.workspace readFile:path];
    if ((now || before) && ![before isEqual:now]) return @{@"error":@"File changed. Read again before editing."};
    NSDictionary *saved = [self.workspace saveFile:path text:after];
    if (saved[@"error"]) return saved;
    self.needsBuild = YES;
    self.failedBuild = NO;
    self.buildStatus = nil;
    [self emit:@{@"kind":@"saved",@"file":path,@"source":after,@"files":saved[@"files"],@"canUndo":saved[@"canUndo"]}];
    return @{@"success":@YES,@"file":path,@"characters":@(after.length)};
}

- (NSDictionary *)handle:(NSString *)action args:(NSDictionary *)args {
    if ([action isEqual:@"cancelled"]) return @{@"data":@(self.cancelled)};
    if (self.cancelled) return @{@"error":@"Отменено."};
    if ([action isEqual:@"open"]) {
        [self.network cancel];
        self.network = [OC9Network new];
        if (self.cancelled) return @{@"error":@"Отменено."};
        return [self.network open:args base:self.base];
    }
    if ([action isEqual:@"receive"]) return [self.network receive];
    if ([action isEqual:@"event"]) {
        [self emit:args];
        return @{@"data":NSNull.null};
    }
    if ([action isEqual:@"tool"] && [args[@"input"] isKindOfClass:NSDictionary.class]) {
        NSString *name = OC9String(args[@"name"]);
        NSString *path = OC9String(args[@"input"][@"path"]);
        NSDictionary *event = @{@"kind":@"tool",@"name":name,@"path":path};
        [self emit:event];
        id result = [self perform:name input:args[@"input"]];
        NSMutableDictionary *step = [@{@"name":name,@"path":path} mutableCopy];
        if ([name isEqual:@"edit"] || [name isEqual:@"write"]) {
            step[@"outcome"] = result[@"declined"] ? @"declined" : result[@"error"] ? @"error"
                : [result[@"changed"] isEqual:@NO] ? @"unchanged" : @"saved";
        }
        [self.trace addObject:step];
        return @{@"data":result ?: NSNull.null};
    }
    return @{@"error":@"Недоступная операция."};
}

- (void)run:(NSDictionary *)task {
    @autoreleasepool {
        NSDictionary *end = nil;
        if (task[@"prompt"]) {
            self.plan = [task[@"mode"] isEqual:@"plan"];
            self.base = task[@"base"];
            [self.workspace append:@{@"role":@"user",@"text":task[@"prompt"]}];
            NSData *code = [NSData dataWithContentsOfFile:OC9Resource(@"agent.generated.bin")
                                                   options:NSDataReadingMappedIfSafe error:NULL];
            NSString *json = OC9JSON(task);
            if (code.length && json) {
                OC9Bridge bridge = {(__bridge void *)self,invoke,shouldStop};
                char *reply = OC9Run(code.bytes,code.length,json.UTF8String,&bridge);
                if (reply) {
                    NSData *bytes = [NSData dataWithBytesNoCopy:reply length:strlen(reply) freeWhenDone:YES];
                    end = [NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL];
                }
            }
            [self.network cancel];
            if (self.cancelled) end = @{@"error":@"Отменено."};
            if (![end isKindOfClass:NSDictionary.class]) end = @{@"error":@"Ошибка запуска движка OpenCode."};
            // The final model reply may omit the requested build or describe one that never ran.
            // Only a successful edit makes the current sources eligible for this fallback.
            NSString *answer = OC9String(end[@"text"]);
            if (self.needsBuild && !self.cancelled && !self.plan && !end[@"error"]) {
                [self.trace addObject:@{@"name":@"build",@"path":@""}];
                [self compile:NO];
                answer = @"Изменения сохранены.";
            }
            if (self.needsBuild) self.buildStatus = @"Изменения сохранены · сборка не запускалась";
            if (self.failedBuild) answer = @"Проверьте журнал сборки.";
            if (self.cancelled) end = @{@"error":@"Отменено."};
            NSMutableDictionary *message = [@{@"role":@"assistant",@"text":answer,@"tools":[self.trace copy]} mutableCopy];
            if (end[@"error"]) message[@"error"] = end[@"error"];
            if (self.buildStatus) message[@"status"] = self.buildStatus;
            [self.workspace append:message];
        } else {
            end = [self compile:[task[@"run"] boolValue]];
        }
        NSDictionary *result = @{@"result":end,@"state":self.workspace.snapshot};
        dispatch_async(dispatch_get_main_queue(), ^{ if (self.finished) self.finished(result); });
    }
}
@end

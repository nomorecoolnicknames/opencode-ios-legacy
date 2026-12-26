#import "OC9Workspace.h"

NSString *OC9String(id value) {
    return [value isKindOfClass:NSString.class] ? value : @"";
}

NSString *OC9JSON(id obj) {
    if (!obj || ![NSJSONSerialization isValidJSONObject:obj]) return nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:obj options:0 error:NULL];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
}

NSString *OC9Resource(NSString *file) {
    return [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:file];
}

static NSString *shortID(void) {
    NSString *uuid = [[NSUUID UUID].UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""];
    return [[uuid substringToIndex:16] lowercaseString];
}

static BOOL isID(NSString *value) {
    return value.length == 16 && [value rangeOfCharacterFromSet:
        [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"] invertedSet]].location == NSNotFound;
}

static BOOL sourceName(NSString *name) {
    if (!name.length || name.length > 100 || [name hasPrefix:@"."] || [name hasPrefix:@"-"]) return NO;
    if ([name rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:
           @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-."] invertedSet]].location != NSNotFound) return NO;
    return [@[@"m", @"h", @"c", @"md", @"txt", @"json"] containsObject:name.pathExtension];
}

static BOOL exists(NSString *path) {
    return [NSFileManager.defaultManager fileExistsAtPath:path];
}

static BOOL regular(NSString *path) {
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL];
    return [attrs[NSFileType] isEqual:NSFileTypeRegular] && [attrs[NSFileSize] unsignedLongLongValue] <= 262144;
}

static NSArray *names(NSString *dir) {
    return [[NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:NULL]
            sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)] ?: @[];
}

static id readJSON(NSString *path) {
    NSData *data = [NSData dataWithContentsOfFile:path];
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
}

static BOOL storeJSON(NSString *path, id obj) {
    NSString *text = OC9JSON(obj);
    return text && [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}

static BOOL mkdirs(NSString *path) {
    return [NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES
              attributes:@{NSFilePosixPermissions:@0700} error:NULL];
}

@interface OC9Workspace ()
@property(nonatomic, copy) NSString *root;
@property(nonatomic, copy, readwrite) NSString *projectID;
@property(nonatomic, copy, readwrite) NSString *projectName;
@property(nonatomic, copy, readwrite) NSString *selected;
@property(nonatomic, copy, readwrite) NSString *sessionID;
@property(nonatomic, strong) NSMutableArray *messages;
@property(nonatomic, strong) NSMutableArray *sessions;
@end

@implementation OC9Workspace

- (instancetype)init {
    if ((self = [super init])) {
        NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
        self.root = [docs stringByAppendingPathComponent:@"OpenCode9"];
        if (!mkdirs(self.root)) return nil;
        NSString *last = [NSUserDefaults.standardUserDefaults stringForKey:@"OC9ActiveProject"];
        if (!isID(last) || [self selectProject:last][@"error"]) {
            NSDictionary *first = self.projects.firstObject;
            if (first) [self selectProject:first[@"id"]];
            else if ([self createProject:@"Счётчик"][@"error"]) return nil;
        }
    }
    return self;
}

- (NSString *)directory { return [self.root stringByAppendingPathComponent:self.projectID]; }
- (NSString *)sources { return [self.directory stringByAppendingPathComponent:@"Sources"]; }
- (NSString *)archive { return [self.directory stringByAppendingPathComponent:@"Studio.ipa"]; }
- (NSString *)bundleID { return [@"org.opencode9.project.p" stringByAppendingString:self.projectID]; }
- (NSString *)metadata { return [self.directory stringByAppendingPathComponent:@"project.json"]; }
- (NSString *)threadFile { return [self.directory stringByAppendingPathComponent:[self.sessionID stringByAppendingString:@".json"]]; }
- (NSArray *)history { return [self.messages copy]; }

- (NSArray *)projects {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *identifier in names(self.root)) {
        if (!isID(identifier)) continue;
        NSString *folder = [self.root stringByAppendingPathComponent:identifier];
        NSDictionary *info = readJSON([folder stringByAppendingPathComponent:@"project.json"]);
        if (![info isKindOfClass:NSDictionary.class] || !OC9String(info[@"name"]).length) continue;
        [out addObject:@{@"name":info[@"name"],@"id":identifier}];
    }
    return out;
}

- (NSArray *)files {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *name in names(self.sources)) {
        if (sourceName(name) && regular([self.sources stringByAppendingPathComponent:name])) [out addObject:name];
    }
    return out;
}

- (void)saveState {
    storeJSON(self.metadata, @{@"name":self.projectName, @"selected":self.selected,
              @"sessions":self.sessions, @"sessionID":self.sessionID});
}

- (NSDictionary *)snapshot {
    return @{@"project":self.projectName, @"id":self.projectID, @"projects":self.projects,
             @"files":self.files, @"file":self.selected,
             @"sessionID":self.sessionID, @"sessions":[self.sessions copy], @"history":self.history,
             @"archive":@(exists(self.archive)), @"canUndo":@(regular([self backup:self.selected]))};
}

- (NSDictionary *)createProject:(NSString *)name {
    NSString *title = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!title.length || title.length > 42) return @{@"error":@"Имя проекта должно содержать от 1 до 42 символов."};
    NSString *identifier = shortID();
    NSString *folder = [self.root stringByAppendingPathComponent:identifier];
    NSString *src = [folder stringByAppendingPathComponent:@"Sources"];
    if (exists(folder) || !mkdirs(src) ||
        ![NSFileManager.defaultManager copyItemAtPath:OC9Resource(@"Starter.txt")
          toPath:[src stringByAppendingPathComponent:@"main.m"] error:NULL] ||
        !storeJSON([folder stringByAppendingPathComponent:@"project.json"], @{@"name":title})) {
        return @{@"error":@"Не удалось создать проект. Проверьте свободное место."};
    }
    return [self selectProject:identifier];
}

- (NSDictionary *)selectProject:(NSString *)identifier {
    if (!isID(identifier)) return @{@"error":@"Проект не найден."};
    NSString *folder = [self.root stringByAppendingPathComponent:identifier];
    NSDictionary *info = readJSON([folder stringByAppendingPathComponent:@"project.json"]);
    if (![info isKindOfClass:NSDictionary.class] || !OC9String(info[@"name"]).length)
        return @{@"error":@"Нет описания проекта."};
    self.projectID = identifier;
    self.projectName = info[@"name"];
    self.sessions = [info[@"sessions"] isKindOfClass:NSArray.class] ? [info[@"sessions"] mutableCopy] : [NSMutableArray array];
    self.selected = sourceName(OC9String(info[@"selected"])) ? info[@"selected"] : @"main.m";
    [NSUserDefaults.standardUserDefaults setObject:identifier forKey:@"OC9ActiveProject"];
    return [self selectSession:OC9String(info[@"sessionID"])];
}

- (NSDictionary *)selectSession:(NSString *)identifier {
    if (!identifier.length) {
        identifier = shortID();
        [self.sessions insertObject:@{@"name":@"Новая сессия", @"id":identifier} atIndex:0];
    }
    if (!isID(identifier) || ![[self.sessions valueForKey:@"id"] containsObject:identifier])
        return @{@"error":@"Задача не найдена."};
    self.sessionID = identifier;
    id data = readJSON(self.threadFile);
    self.messages = [data isKindOfClass:NSArray.class] ? [data mutableCopy] : [NSMutableArray array];
    [self saveState];
    return self.snapshot;
}

- (void)append:(NSDictionary *)message {
    if (self.messages.count == 0 && [message[@"role"] isEqual:@"user"]) {
        NSString *prompt = message[@"text"];
        NSString *title = [prompt substringToIndex:MIN((NSUInteger)42,prompt.length)];
        NSUInteger index = [[self.sessions valueForKey:@"id"] indexOfObject:self.sessionID];
        if (index != NSNotFound) self.sessions[index] = @{@"name":title,@"id":self.sessionID};
        [self saveState];
    }
    [self.messages addObject:message];
    while (self.messages.count > 64) [self.messages removeObjectAtIndex:0];
    storeJSON(self.threadFile, self.messages);
}

- (NSString *)backup:(NSString *)name {
    return [[self.directory stringByAppendingPathComponent:@"Previous"] stringByAppendingPathComponent:name];
}

- (NSString *)readFile:(NSString *)name {
    if (!sourceName(name)) return nil;
    NSString *path = [self.sources stringByAppendingPathComponent:name];
    return regular(path) ? [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL] : nil;
}

- (NSDictionary *)openFile:(NSString *)name {
    if (![self readFile:name]) return @{@"error":@"Файл недоступен или больше 256 КиБ."};
    self.selected = name;
    [self saveState];
    return self.snapshot;
}

- (NSDictionary *)saveFile:(NSString *)name text:(NSString *)text {
    if (!sourceName(name)) return @{@"error":@"Используйте латиницу, цифры и расширение .m, .c, .h, .json, .txt или .md."};
    if (![text isKindOfClass:NSString.class] || [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 262144)
        return @{@"error":@"Допустим текст UTF-8 до 256 КиБ."};
    NSString *path = [self.sources stringByAppendingPathComponent:name];
    NSString *old = [self readFile:name];
    if (exists(path) && !old) return @{@"error":@"Файл доступен только для чтения."};
    if (!old && self.files.count >= 100) return @{@"error":@"В проекте уже 100 файлов."};
    if (old && ![old isEqualToString:text]) {
        NSString *backup = [self backup:name];
        if (!mkdirs(backup.stringByDeletingLastPathComponent) ||
            ![old writeToFile:backup atomically:YES encoding:NSUTF8StringEncoding error:NULL])
            return @{@"error":@"Не удалось сохранить предыдущую версию."};
    }
    if (![text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL])
        return @{@"error":@"Ошибка записи."};
    return [self openFile:name];
}

- (NSDictionary *)undo:(NSString *)name {
    if (!sourceName(name)) return @{@"error":@"Нет файла."};
    NSString *text = [NSString stringWithContentsOfFile:[self backup:name] encoding:NSUTF8StringEncoding error:NULL];
    if (!text) return @{@"error":@"Нет предыдущей версии."};
    return [self saveFile:name text:text];
}

- (NSArray *)matches:(NSString *)query {
    NSMutableArray *found = [NSMutableArray array];
    if (!query.length) return found;
    for (NSString *path in self.files) {
        NSArray *lines = [[self readFile:path] componentsSeparatedByString:@"\n"];
        for (NSUInteger i=0; i<lines.count; ++i) {
            NSString *line = lines[i];
            if ([line rangeOfString:query options:NSCaseInsensitiveSearch].location == NSNotFound) continue;
            [found addObject:[NSString stringWithFormat:@"%@:%lu %@",path,(unsigned long)i+1,
                              [line substringToIndex:MIN((NSUInteger)260,line.length)]]];
            if (found.count >= 40) return found;
        }
    }
    return found;
}
@end

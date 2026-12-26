#import "OC9Builder.h"
#import "OC9Archive.h"
#import "OC9Workspace.h"
#import <UIKit/UIKit.h>
#include <sys/wait.h>
#include <fcntl.h>
#include <spawn.h>
#include <unistd.h>
#include <signal.h>
#include <errno.h>

#ifdef OC9_LEGACY_WEB
static NSString *const minimumOS = @"6.0";
#else
static NSString *const minimumOS = @"9.0";
#endif
static NSString *const installer = @"/usr/bin/appinst";

static BOOL executable(NSString *path) {
    return access(path.fileSystemRepresentation, X_OK) == 0;
}

static NSString *toolRoot(void) {
    NSString *root = [@"/var/mobile/Library/OpenCodeSDK" stringByAppendingPathComponent:minimumOS];
    if (executable([root stringByAppendingPathComponent:@"bin/cc"])) return root;
    return @"/var/mobile/toolchain";
}

static NSString *signerPath(NSString *root) {
    NSString *local = [root stringByAppendingPathComponent:@"bin/ldid"];
    return executable(local) ? local : @"/usr/bin/ldid";
}

static NSDictionary *failed(NSString *text) {
    return @{@"success":@NO,@"log":text ?: @"Ошибка сборки."};
}

// Render the project initial on the device so exported apps have distinct icons
// even when their projects contain only source files.
static BOOL writeProjectIcons(NSString *app, NSString *name) {
    NSString *initial = name.length ? [name substringWithRange:[name rangeOfComposedCharacterSequenceAtIndex:0]] : @"A";
    NSDictionary *sizes = @{@"Icon":@57,@"Icon-60":@60,@"Icon-72":@72,@"Icon-76":@76};
    for (NSString *base in sizes) for (int scale = 1; scale <= 2; scale++) {
        @autoreleasepool {
            CGFloat size = [sizes[base] floatValue] * scale;
            UIGraphicsBeginImageContextWithOptions(CGSizeMake(size,size),YES,1);
            if (!UIGraphicsGetCurrentContext()) { UIGraphicsEndImageContext(); return NO; }
            [[UIColor colorWithRed:0.08 green:0.10 blue:0.16 alpha:1] setFill];
            UIRectFill(CGRectMake(0,0,size,size));
            [[UIColor colorWithRed:0.41 green:0.90 blue:0.74 alpha:1] setFill];
            UIFont *font = [UIFont boldSystemFontOfSize:size * 0.63];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            CGSize dim = [initial sizeWithFont:font];
            [initial drawAtPoint:CGPointMake((size-dim.width)*0.5,(size-dim.height)*0.5) withFont:font];
#pragma clang diagnostic pop
            UIImage *icon = UIGraphicsGetImageFromCurrentImageContext();
            UIGraphicsEndImageContext();
            NSString *file = [base stringByAppendingString:scale==1 ? @".png" : @"@2x.png"];
            if (!icon || ![UIImagePNGRepresentation(icon) writeToFile:[app stringByAppendingPathComponent:file] atomically:YES])
                return NO;
        }
    }
    return YES;
}

@implementation OC9Builder

+ (NSDictionary *)capabilities {
    NSString *root = toolRoot();
    return @{@"compiler":@(executable([root stringByAppendingPathComponent:@"bin/cc"])),
             @"signer":@(executable(signerPath(root))),@"root":root,
             @"installer":@(executable(installer))};
}

- (NSDictionary *)execute:(NSArray *)argv logFile:(NSString *)log {
    size_t count = argv.count;
    char **args = calloc(count+1, sizeof(char *));
    if (!args) return failed(@"Недостаточно памяти.");
    for (NSUInteger i=0; i<count; i++) args[i] = (char *)[argv[i] fileSystemRepresentation];
    NSString *tmp = [@"TMPDIR=" stringByAppendingString:NSTemporaryDirectory()];
    NSString *root = toolRoot();
    NSString *path = [NSString stringWithFormat:@"PATH=%@/bin:%@/usr/bin:/usr/bin:/bin:/usr/sbin:/sbin",root,root];
    char *env[] = {(char *)path.UTF8String,
                   "HOME=/var/mobile", "LANG=C", (char *)tmp.UTF8String, NULL};
    posix_spawn_file_actions_t files;
    posix_spawn_file_actions_init(&files);
    posix_spawn_file_actions_addopen(&files, STDOUT_FILENO, log.fileSystemRepresentation,
                                     O_WRONLY|O_CREAT|O_TRUNC|O_NOFOLLOW, 0600);
    posix_spawn_file_actions_adddup2(&files, STDOUT_FILENO, STDERR_FILENO);
    posix_spawnattr_t attrs;
    posix_spawnattr_init(&attrs);
    posix_spawnattr_setflags(&attrs, POSIX_SPAWN_SETPGROUP);
    posix_spawnattr_setpgroup(&attrs, 0);
    pid_t pid = 0;
    int err = posix_spawn(&pid, args[0], &files, &attrs, args, env);
    posix_spawnattr_destroy(&attrs);
    posix_spawn_file_actions_destroy(&files);
    free(args);
    if (err) return failed([NSString stringWithFormat:@"Не удалось запустить %@ (%s)",argv[0],strerror(err)]);
    int status = 0;
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:120];
    for (;;) {
        pid_t waited = waitpid(pid, &status, WNOHANG);
        if (waited == pid) break;
        if (waited < 0 && errno != EINTR) return failed(@"Ошибка ожидания процесса.");
        if (self.cancelled || deadline.timeIntervalSinceNow < 0) {
            if (getpgid(pid) == pid) kill(-pid, SIGKILL);
            else kill(pid, SIGKILL);
            while (waitpid(pid, &status, 0)<0 && errno == EINTR) {}
            return failed(self.cancelled ? @"Отменено." : @"Сборка остановлена через 120 секунд.");
        }
        usleep(30000);
    }
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:log];
    NSData *data = [handle readDataOfLength:24000];
    [handle closeFile];
    NSString *message = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    BOOL ok = WIFEXITED(status) && WEXITSTATUS(status)==0;
    return @{@"success":@(ok),@"log":message.length ? message :
             [NSString stringWithFormat:@"Код завершения процесса %d",status]};
}

- (NSDictionary *)build:(OC9Workspace *)project {
    NSString *root = toolRoot();
    NSString *compiler = [root stringByAppendingPathComponent:@"bin/cc"];
    NSString *signer = signerPath(root);
    if (!executable(compiler)) {
        int error = errno;
        if (error == EACCES || error == EPERM)
            return failed(@"У приложения нет доступа к компилятору. Используйте сборку DEB для устройства разработки.");
        return failed([NSString stringWithFormat:@"Нет доступа к %@ (%s). Проверьте установку OpenCode tools для iOS %@.",compiler,strerror(error),minimumOS]);
    }
    if (!executable(signer)) return failed([NSString stringWithFormat:@"Не найден %@.",signer]);
    if (!project.files.count) return failed(@"Нет исходных файлов.");
    NSString *work = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *app = [work stringByAppendingPathComponent:@"Studio.app"];
    NSString *src = [work stringByAppendingPathComponent:@"Sources"];
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *folder in @[src,app]) {
        if (![fm createDirectoryAtPath:folder withIntermediateDirectories:YES
                            attributes:@{NSFilePosixPermissions:@0755} error:NULL])
            return failed(@"Не удалось создать каталог сборки.");
    }
    for (NSString *file in project.files) {
        NSString *text = [project readFile:file];
        if (![text writeToFile:[src stringByAppendingPathComponent:file] atomically:YES encoding:NSUTF8StringEncoding error:NULL])
            return failed(@"Не удалось подготовить исходники.");
    }
    if (!writeProjectIcons(app, project.projectName)) return failed(@"Не удалось сохранить значок проекта.");
    NSDictionary *info = @{@"CFBundleIconFiles":@[@"Icon",@"Icon-60",@"Icon-72",@"Icon-76"],@"UIPrerenderedIcon":@YES,
        @"CFBundleIdentifier":project.bundleID,@"CFBundleExecutable":@"Studio",
        @"CFBundleName":@"Studio",@"CFBundleDisplayName":project.projectName,@"CFBundlePackageType":@"APPL",
        @"CFBundleVersion":[NSString stringWithFormat:@"%lld",(long long)NSDate.date.timeIntervalSince1970],
        @"CFBundleShortVersionString":@"1.0",@"MinimumOSVersion":minimumOS,@"UIDeviceFamily":@[@1,@2],
        @"LSRequiresIPhoneOS":@YES,@"CFBundleURLTypes":@[@{@"CFBundleURLSchemes":@[[@"oc9" stringByAppendingString:project.projectID]]}],
        @"UISupportedInterfaceOrientations":@[@"UIInterfaceOrientationPortrait",@"UIInterfaceOrientationLandscapeLeft",
                                             @"UIInterfaceOrientationLandscapeRight",@"UIInterfaceOrientationPortraitUpsideDown"]};
    if (![info writeToFile:[app stringByAppendingPathComponent:@"Info.plist"] atomically:YES])
        return failed(@"Не удалось создать Info.plist.");
    NSDictionary *result = [self execute:@[@"/bin/sh",OC9Resource(@"BuildProject.sh"),src,app,compiler,signer]
                                  logFile:[work stringByAppendingPathComponent:@"build.log"]];
    if (![result[@"success"] boolValue] || self.cancelled) return result;
    NSString *ipa = [work stringByAppendingPathComponent:@"Studio.ipa"];
    if (OC9Archive(app.fileSystemRepresentation,ipa.fileSystemRepresentation) ||
        rename(ipa.fileSystemRepresentation,project.archive.fileSystemRepresentation))
        return failed(@"Ошибка упаковки. Предыдущий IPA сохранён.");
    return @{@"success":@YES,@"log":[result[@"log"] stringByAppendingString:@"Готово: Studio.ipa"],
             @"bundle":project.bundleID,@"installed":@NO,@"opened":@NO};
}

- (NSDictionary *)install:(OC9Workspace *)project {
    if (!executable(installer)) return failed(@"Studio.ipa готов. Для установки с устройства нужен appinst. Также можно открыть IPA через меню экспорта.");
    NSString *log = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSDictionary *result = [self execute:@[installer,project.archive] logFile:log];
    if (![result[@"success"] boolValue] || self.cancelled) return result;
    __block BOOL opened = NO;
    dispatch_sync(dispatch_get_main_queue(), ^{
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"oc9%@://launch", project.projectID]];
        opened = [UIApplication.sharedApplication openURL:url];
    });
    return @{@"success":@YES,@"installed":@YES,@"opened":@(opened),
             @"log":opened ? @"Установлено, отправлена команда открытия." : @"Установлено. Откройте приложение с рабочего стола."};
}
@end

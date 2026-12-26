#import <UIKit/UIKit.h>
#ifndef OC9_LEGACY_WEB
#import <WebKit/WebKit.h>
#endif
#import "OC9Agent.h"
#import "OC9Network.h"
#import "OC9Workspace.h"
#import "OC9Builder.h"

#ifdef OC9_LEGACY_WEB
@interface Studio : UIViewController <UIWebViewDelegate, UIAlertViewDelegate, UIDocumentInteractionControllerDelegate>
@property(nonatomic,strong) UIWebView *web;
@property(nonatomic,copy) void (^saveCredential)(NSString *);
#else
@interface Studio : UIViewController <WKScriptMessageHandler, WKNavigationDelegate, UIDocumentInteractionControllerDelegate>
@property(nonatomic,strong) WKWebView *web;
#endif
@property(nonatomic,strong) OC9Workspace *workspace;
@property(nonatomic,strong) OC9Agent *agent;
@property(nonatomic,strong) UIDocumentInteractionController *share;
@property(nonatomic,strong) NSArray *catalog;
@property(nonatomic,strong) NSDictionary *settings;
@property(nonatomic) CGFloat covered;
@property(nonatomic) BOOL loaded;
@property(nonatomic) BOOL recovering;
@property(nonatomic,copy) NSURL *importURL;
- (void)prepareImport:(NSURL *)url;
@end

@implementation Studio

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.063 alpha:1];
    self.workspace = [OC9Workspace new];
    NSData *catalog = [NSData dataWithContentsOfFile:OC9Resource(@"catalog.generated.json")];
    self.catalog = catalog ? [NSJSONSerialization JSONObjectWithData:catalog options:0 error:NULL] : nil;
    self.settings = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"OC9Settings"];
    if (![self profile:self.settings]) {
        self.settings = [self profile:@{@"provider":@"opencode",@"model":@"deepseek-v4.1-flash-free"}];
    }
#ifdef OC9_LEGACY_WEB
    self.web = [[UIWebView alloc] initWithFrame:self.view.bounds];
    self.web.delegate = self;
    self.web.dataDetectorTypes = UIDataDetectorTypeNone;
    self.web.keyboardDisplayRequiresUserAction = NO;
#else
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    [config.userContentController addScriptMessageHandler:self name:@"studio"];
    self.web = [[WKWebView alloc] initWithFrame:self.view.bounds configuration:config];
    self.web.navigationDelegate = self;
#endif
    self.web.scrollView.bounces = NO;
    self.web.scrollView.scrollEnabled = NO;
#ifdef OC9_LEGACY_WEB
    self.web.opaque = YES;
#else
    self.web.opaque = NO;
#endif
    self.web.backgroundColor = self.view.backgroundColor;
    [self.view addSubview:self.web];
#ifdef OC9_LEGACY_WEB
    NSString *keyboardEvent = UIKeyboardDidChangeFrameNotification;
#else
    NSString *keyboardEvent = UIKeyboardWillChangeFrameNotification;
#endif
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboard:) name:keyboardEvent object:nil];
    [self loadStudio];
}

- (void)loadStudio {
    NSString *html = [NSString stringWithContentsOfFile:OC9Resource(@"Studio.generated.html")
                                               encoding:NSUTF8StringEncoding error:NULL];
    if (!html || !self.workspace || !self.catalog.count) {
        UILabel *error = [[UILabel alloc] initWithFrame:self.view.bounds];
        error.textColor = UIColor.whiteColor;
        error.numberOfLines = 0;
        error.textAlignment = NSTextAlignmentCenter;
        error.text = @"Не удалось открыть OpenCode.\nПроверьте установку и место на устройстве.";
        [self.view addSubview:error];
        return;
    }
    self.loaded = NO;
    [self.web loadHTMLString:html baseURL:nil];
}

#ifdef OC9_LEGACY_WEB
- (BOOL)webView:(UIWebView *)web shouldStartLoadWithRequest:(NSURLRequest *)request navigationType:(UIWebViewNavigationType)type {
    if ([request.URL.scheme isEqual:@"oc9bridge"]) {
        [self performSelector:@selector(drainPage) withObject:nil afterDelay:0];
        return NO;
    }
    return !self.loaded && (!request.URL.scheme || [request.URL.scheme isEqual:@"about"] || [request.URL.scheme isEqual:@"applewebdata"]);
}

- (void)drainPage {
    NSString *raw = [self.web stringByEvaluatingJavaScriptFromString:@"window.oc9Take()"];
    if (!raw.length) return;
    id batch = [NSJSONSerialization JSONObjectWithData:[raw dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    if (![batch isKindOfClass:NSArray.class]) return;
    for (id item in batch) if ([item isKindOfClass:NSDictionary.class]) [self handleMessage:item];
}

- (void)alertView:(UIAlertView *)alert clickedButtonAtIndex:(NSInteger)index {
    if (self.saveCredential) self.saveCredential(index == alert.cancelButtonIndex ? nil : [alert textFieldAtIndex:0].text);
    self.saveCredential = nil;
}
#else
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    if (self.agent) {
        self.recovering = YES;
        [self.agent stop];
    } else {
        [self loadStudio];
    }
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action
 decisionHandler:(void (^)(WKNavigationActionPolicy))handler {
    BOOL allow = !self.loaded && [action.request.URL.absoluteString isEqual:@"about:blank"];
    handler(allow ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

#endif

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect rect = self.view.bounds;
    CGFloat inset = MAX(0,20-[self.view convertPoint:CGPointZero toView:nil].y);
    rect.origin.y += inset;
    rect.size.height = MAX(80, rect.size.height - inset - self.covered);
    self.web.frame = rect;
    self.web.scrollView.contentOffset = CGPointZero;
}

- (void)keyboard:(NSNotification *)note {
    CGRect kb = [self.view convertRect:[note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue] fromView:nil];
    self.covered = CGRectGetHeight(CGRectIntersection(self.view.bounds,kb));
    [self.view setNeedsLayout];
}

- (void)deliver:(NSDictionary *)packet {
    NSString *data = OC9JSON(packet);
    if (!data) return;
    data = [data stringByReplacingOccurrencesOfString:@"\u2028" withString:@"\\u2028"];
    data = [data stringByReplacingOccurrencesOfString:@"\u2029" withString:@"\\u2029"];
    NSString *script = [NSString stringWithFormat:@"window.deliver(%@)",data];
#ifdef OC9_LEGACY_WEB
    [self.web stringByEvaluatingJavaScriptFromString:script];
#else
    [self.web evaluateJavaScript:script completionHandler:nil];
#endif
}

- (NSDictionary *)profile:(NSDictionary *)input {
    NSString *providerID = OC9String(input[@"provider"]);
    NSString *modelID = OC9String(input[@"model"]);
    if (!modelID.length || modelID.length > 200) return nil;
    for (NSDictionary *entry in self.catalog) {
        if (![entry[@"id"] isEqual:providerID]) continue;
        NSDictionary *endpoint = nil;
        NSNumber *limit = @4096;
        NSString *base = nil;
        if ([entry[@"custom"] boolValue]) {
            endpoint = [entry[@"endpoints"] firstObject];
            base = [OC9String(input[@"base"]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        } else {
            for (NSArray *row in entry[@"rows"]) {
                if (![row[0] isEqual:modelID]) continue;
                endpoint = entry[@"endpoints"][[row[1] unsignedIntegerValue]];
                limit = row[2];
                base = endpoint[@"base"];
                break;
            }
        }
        NSURL *url = [NSURL URLWithString:base ?: @""];
        if (!endpoint || !OC9EndpointAllowed(url,NO) || url.query) return nil;
        return @{@"provider":providerID,@"base":base,@"model":modelID,@"maxTokens":limit,@"adapter":endpoint[@"adapter"]};
    }
    return nil;
}

- (NSDictionary *)visibleSettings {
    if (![self profile:self.settings]) return @{};
    NSString *account = OC9CredentialAccount(self.settings);
    return @{@"provider":self.settings[@"provider"],@"base":self.settings[@"base"],@"model":self.settings[@"model"],
             @"hasKey":@(OC9Credential(account).length != 0)};
}

- (void)saveProfile:(NSDictionary *)data reply:(void (^)(NSDictionary *))reply {
    NSDictionary *resolved = [self profile:data];
    if (!resolved) { reply(@{@"error":@"Выберите модель и укажите корректный базовый адрес API."}); return; }
    NSString *account = OC9CredentialAccount(resolved);
    void (^finish)(NSString *) = ^(NSString *note) {
        self.settings = resolved;
        [NSUserDefaults.standardUserDefaults setObject:resolved forKey:@"OC9Settings"];
        reply(@{@"settings":self.visibleSettings,@"note":note});
    };
    if ([data[@"removeKey"] boolValue]) {
        if (!OC9SetCredential(account,@"")) { reply(@{@"error":@"Не удалось удалить ключ."}); return; }
        finish(@"Ключ удалён.");
        return;
    }
    if (![data[@"enterKey"] boolValue]) {
        finish(@"Модель выбрана.");
        return;
    }
    if (!OC9EndpointAllowed([NSURL URLWithString:resolved[@"base"]],YES)) {
        reply(@{@"error":@"Для ключа требуется HTTPS или локальный адрес самого устройства."});
        return;
    }
#ifdef OC9_LEGACY_WEB
    self.saveCredential = ^(NSString *value) {
        if (!value) { reply(@{@"cancel":@YES}); return; }
        NSString *key = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!key.length) { reply(@{@"error":@"Ключ пуст."}); return; }
        BOOL stored = OC9SetCredential(account,key);
        finish(stored ? @"Ключ сохранён." : @"Ключ действует до закрытия приложения.");
    };
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"API-ключ" message:resolved[@"base"]
                                                   delegate:self cancelButtonTitle:@"Отмена" otherButtonTitles:@"Сохранить",nil];
    alert.alertViewStyle = UIAlertViewStyleSecureTextInput;
    [alert show];
#else
    UIAlertController *dialog = [UIAlertController alertControllerWithTitle:@"API-ключ" message:resolved[@"base"]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [dialog addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.secureTextEntry = YES;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.placeholder = @"Ключ провайдера";
    }];
    __weak UIAlertController *weakDialog = dialog;
    [dialog addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a){
        reply(@{@"cancel":@YES});
    }]];
    [dialog addAction:[UIAlertAction actionWithTitle:@"Сохранить" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
        NSString *key = [weakDialog.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!key.length) { reply(@{@"error":@"Ключ пуст."}); return; }
        BOOL stored = OC9SetCredential(account,key);
        finish(stored ? @"Ключ сохранён в связке ключей." : @"Связка ключей недоступна. Ключ действует до закрытия приложения.");
    }]];
    [self presentViewController:dialog animated:YES completion:nil];
#endif
}

- (void)start:(NSDictionary *)task {
    self.agent = [OC9Agent new];
    self.agent.workspace = self.workspace;
    __weak Studio *weak = self;
    self.agent.event = ^(NSDictionary *event){ [weak deliver:@{@"event":event}]; };
    self.agent.finished = ^(NSDictionary *result){
        weak.agent = nil;
        if (weak.recovering) {
            weak.recovering = NO;
            [weak loadStudio];
            return;
        }
        [weak deliver:@{@"done":result}];
    };
    [self.agent start:task];
}

- (void)prepareImport:(NSURL *)url {
    if (!self.loaded) { self.importURL = url; return; }
    NSString *name = url.lastPathComponent;
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:url.path error:NULL];
    if (!url.fileURL || ![attrs[NSFileType] isEqual:NSFileTypeRegular] ||
        [attrs[NSFileSize] unsignedIntegerValue] > 262144) {
        [self deliver:@{@"event":@{@"kind":@"notice",@"text":@"Откройте текстовый файл до 256 КиБ."}}];
        return;
    }
    NSString *source = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
    if (!source || self.agent) {
        [self deliver:@{@"event":@{@"kind":@"notice",@"text":self.agent ?
                      @"Дождитесь завершения задачи и повторите импорт." : @"Для импорта нужен текст UTF-8."}}];
        return;
    }
    [self deliver:@{@"event":@{@"kind":@"import",@"file":name,@"source":source}}];
}

#ifndef OC9_LEGACY_WEB
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    if (!message.frameInfo.mainFrame || ![message.body isKindOfClass:NSDictionary.class]) return;
    [self handleMessage:message.body];
}
#endif

- (void)handleMessage:(NSDictionary *)body {
    NSString *action = OC9String(body[@"action"]);
    NSDictionary *p = [body[@"data"] isKindOfClass:NSDictionary.class] ? body[@"data"] : @{};
    id rid = body[@"rid"];
    if (![rid isKindOfClass:NSNumber.class]) return;
    void (^reply)(NSDictionary *) = ^(NSDictionary *data){ [self deliver:@{@"rid":rid,@"data":data}]; };
    if ([action isEqual:@"stop"]) { [self.agent stop]; reply(@{}); return; }
    if ([action isEqual:@"decision"]) {
        [self.agent answer:OC9String(p[@"id"]) allow:[p[@"allow"] boolValue]];
        reply(@{});
        return;
    }
    if (self.agent) { reply(@{@"error":@"Дождитесь завершения задачи."}); return; }
    OC9Workspace *w = self.workspace;
    if ([action isEqual:@"boot"]) {
        self.loaded = YES;
        reply(@{@"state":w.snapshot,@"capabilities":OC9Builder.capabilities,@"catalog":self.catalog,
                @"settings":self.visibleSettings,@"os":UIDevice.currentDevice.systemVersion});
        if (self.importURL) {
            [self prepareImport:self.importURL];
            self.importURL = nil;
        }
    } else if ([action isEqual:@"profile"]) {
        [self saveProfile:p reply:reply];
    } else if ([action isEqual:@"save"]) {
        reply([w saveFile:OC9String(p[@"file"]) text:p[@"source"]]);
    } else if ([action isEqual:@"open"]) {
        reply([w openFile:OC9String(p[@"file"])]);
    } else if ([action isEqual:@"undo"]) {
        reply([w undo:OC9String(p[@"file"])]);
    } else if ([action isEqual:@"new"]) {
        reply([w createProject:OC9String(p[@"name"])]);
    } else if ([action isEqual:@"switch"]) {
        reply([w selectProject:OC9String(p[@"id"])]);
    } else if ([action isEqual:@"thread"]) {
        reply([w selectSession:OC9String(p[@"id"])]);
    } else if ([action isEqual:@"export"] && [NSFileManager.defaultManager fileExistsAtPath:w.archive]) {
        self.share = [UIDocumentInteractionController interactionControllerWithURL:[NSURL fileURLWithPath:w.archive]];
        self.share.delegate = self;
        BOOL ok = [self.share presentOptionsMenuFromRect:CGRectMake(self.view.bounds.size.width-60,36,32,28)
                                                inView:self.view animated:YES];
        reply(ok ? @{} : @{@"error":@"Не найдено приложение для экспорта IPA."});
    } else if ([action isEqual:@"build"] || [action isEqual:@"run"]) {
        reply(@{@"started":@YES});
        [self start:@{@"run":@([action isEqual:@"run"])}];
    } else if ([action isEqual:@"prompt"]) {
        NSDictionary *config = [self profile:self.settings];
        NSString *prompt = OC9String(p[@"text"]);
        if (!config || !prompt.length || prompt.length>12000) {
            reply(@{@"error":@"Проверьте модель и длину задачи (до 12 000 символов)."}); return;
        }
        NSString *key = OC9Credential(OC9CredentialAccount(config));
        BOOL freePool = [config[@"provider"] isEqual:@"opencode"] && [config[@"model"] hasSuffix:@"-free"];
        if (freePool) key = nil;
        if (!key.length && !freePool && ![config[@"provider"] hasPrefix:@"custom-"] && ![config[@"provider"] isEqual:@"local"]) {
            reply(@{@"error":@"Сначала добавьте API-ключ в настройках модели."}); return;
        }
        if (!OC9EndpointAllowed([NSURL URLWithString:config[@"base"]],key.length>0)) {
            reply(@{@"error":@"Проверьте адрес провайдера."}); return;
        }
        NSMutableDictionary *task = [config mutableCopy];
        [task addEntriesFromDictionary:@{@"key":key ?: @"",@"prompt":prompt,@"history":w.history,
            @"files":w.files,@"selected":w.selected,@"project":w.projectName,
            @"deployment":[NSBundle.mainBundle objectForInfoDictionaryKey:@"MinimumOSVersion"] ?: @"9.0",
            @"mode":[p[@"mode"] isEqual:@"plan"] ? @"plan" : @"build"}];
        NSString *selected = [w readFile:w.selected];
        if ([task[@"mode"] isEqual:@"build"] && selected.length && selected.length <= 12000)
            task[@"source"] = selected;
        reply(@{@"started":@YES});
        [self start:task];
    } else {
        reply(@{@"error":@"Действие недоступно."});
    }
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.backgroundColor = [UIColor colorWithWhite:0.063 alpha:1];
    self.window.rootViewController = [Studio new];
    [self.window makeKeyAndVisible];
    return YES;
}
- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url options:(NSDictionary *)options {
    if (!url.fileURL) return NO;
    NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    NSString *inbox = [[docs stringByAppendingPathComponent:@"Inbox"] stringByResolvingSymlinksInPath];
    NSString *dir = [url.path.stringByDeletingLastPathComponent stringByResolvingSymlinksInPath];
    if (![dir isEqualToString:inbox]) return NO;
    [(Studio *)self.window.rootViewController prepareImport:url];
    return YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(AppDelegate.class)); }
}

// SPDX-License-Identifier: MIT
#import "Guard.h"
#import <Carbon/Carbon.h>
#import <ServiceManagement/ServiceManagement.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <sys/wait.h>
#import <spawn.h>
#import <crt_externs.h>
#import <errno.h>

// macOS attaches this launch reason to the login item’s open event.
static BOOL loginEvent(NSAppleEventDescriptor *event) {
    if (!event || event.eventID != kAEOpenApplication)
        return NO;
    NSAppleEventDescriptor *prop = [event paramDescriptorForKeyword:keyAEPropData];
    return prop.enumCodeValue == keyAELaunchedAsLogInItem ||
           ([event paramDescriptorForKeyword:keyAELaunchedAsLogInItem] != nil);
}

static NSSet *acceptedSchemes(void) {
    return [NSSet setWithObjects:@"acrobat", @"acrobat2018", @"acrobat2019", @"acrobat2020", nil];
}

static BOOL existsUnconfirmedInstance(void) {
    if ([NSRunningApplication runningApplicationsWithBundleIdentifier:acroID].count)
        return YES;
    int count = proc_listallpids(NULL, 0);
    if (count < 1)
        return YES;
    int cap = count + 512;
    pid_t *pids = calloc(cap, sizeof(pid_t));
    if (!pids)
        return YES;
    int used = proc_listallpids(pids, (int)(sizeof(pid_t) * cap));
    BOOL busy = used <= 0 || used >= cap;
    for (int i = 0; i < used && !busy; i++)
        if (pids[i] > 1 && isAcro(pids[i]))
            busy = YES;
    free(pids);
    return busy;
}

static NSInteger deliver(NSArray<NSURL *> *urls, pid_t pid, uint64_t sec, uint64_t usec) {
    if (!verifiedTarget(pid, sec, usec))
        return -600;
    NSAppleEventDescriptor *dest = [NSAppleEventDescriptor descriptorWithProcessIdentifier:pid];
    if (!dest)
        return -600;
    BOOL files = urls.firstObject.isFileURL;
    NSAppleEventDescriptor *event =
        [NSAppleEventDescriptor appleEventWithEventClass:files ? kCoreEventClass : kInternetEventClass
                                                 eventID:files ? kAEOpenDocuments : kAEGetURL
                                        targetDescriptor:dest
                                                returnID:kAutoGenerateReturnID
                                           transactionID:kAnyTransactionID];
    if (files) {
        NSAppleEventDescriptor *list = [NSAppleEventDescriptor listDescriptor];
        for (NSURL *url in urls) {
            NSAppleEventDescriptor *entry = [NSAppleEventDescriptor descriptorWithFileURL:url];
            if (!entry)
                return -43;
            [list insertDescriptor:entry atIndex:0];
        }
        [event setParamDescriptor:list forKeyword:keyDirectObject];
    } else {
        [event
            setParamDescriptor:[NSAppleEventDescriptor descriptorWithString:urls.firstObject.absoluteString]
                    forKeyword:keyDirectObject];
    }
    NSError *error = nil;
    NSAppleEventDescriptor *reply =
        [event sendEventWithOptions:(NSAppleEventSendWaitForReply | NSAppleEventSendCanInteract |
                                     NSAppleEventSendDontRecord)
                            timeout:45
                              error:&error];
    if (!reply || error)
        return error.code ?: -600;
    return [reply paramDescriptorForKeyword:keyErrorNumber].int32Value;
}

@interface Handler : NSObject <NSApplicationDelegate>
@property(nonatomic, strong) NSMutableArray<NSArray<NSURL *> *> *pending;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) NSDate *limit;
@property(nonatomic) pid_t child;
@property(nonatomic) uint64_t sec, usec;
@property(nonatomic) BOOL sending, needFocus, alerting, closing;
@property(nonatomic) BOOL loginOnly, manualRequest;
@property(nonatomic, strong) NSTimer *startupVisibilityTimer;
@property(nonatomic, strong) NSDate *hideUntil;
@end

@implementation Handler
- (void)captureLogin:(NSNotification *)notice {
    NSAppleEventDescriptor *event = NSAppleEventManager.sharedAppleEventManager.currentAppleEvent;
    if (!self.manualRequest && loginEvent(event))
        self.loginOnly = YES;
}

- (void)stopHiding {
    [self.startupVisibilityTimer invalidate];
    self.startupVisibilityTimer = nil;
}

- (void)manualOpen {
    self.loginOnly = NO;
    self.limit = [NSDate dateWithTimeIntervalSinceNow:75];
    self.manualRequest = YES;
    self.needFocus = YES;
    [self stopHiding];
}

- (void)hideDuringLogin:(NSTimer *)timer {
    if (!self.loginOnly || self.closing || !self.child || self.limit.timeIntervalSinceNow <= 0) {
        [self stopHiding];
        return;
    }
    struct proc_bsdinfo info = {0};
    if (!infoFor(self.child, &info) || info.pbi_ppid != getpid() || !isAcro(self.child))
        return;
    NSRunningApplication *child = [NSRunningApplication runningApplicationWithProcessIdentifier:self.child];
    if (!child || ![child.bundleIdentifier isEqual:acroID] || ![child.bundleURL.path isEqual:appPath])
        return;
    if (self.hideUntil && self.hideUntil.timeIntervalSinceNow <= 0) {
        [self stopHiding];
        return;
    }
    if (!child.hidden)
        [child hide];
    if (child.finishedLaunching && !self.hideUntil)
        self.hideUntil = [NSDate dateWithTimeIntervalSinceNow:1.5];
}

- (void)applicationWillFinishLaunching:(NSNotification *)n {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    [self captureLogin:n];
    self.pending = [NSMutableArray array];
}

- (void)warn:(NSString *)title detail:(NSString *)message stop:(BOOL)stop {
    if (self.alerting || self.closing)
        return;
    if (self.loginOnly) {
        if (stop) {
            [self stopHiding];
            self.closing = YES;
            [self.timer invalidate];
            [NSApp terminate:nil];
        }
        return;
    }
    self.alerting = YES;
    if (stop) {
        [self.timer invalidate];
        self.closing = YES;
    }
    [NSApp activateIgnoringOtherApps:YES];
    NSAlert *alert = [NSAlert new];
    alert.messageText = title;
    alert.informativeText = message;
    [alert addButtonWithTitle:@"知道了"];
    [alert runModal];
    self.alerting = NO;
    if (stop)
        [NSApp terminate:nil];
}

- (void)busy {
    [self warn:@"请先退出普通模式的 Acrobat"
        detail:@"无法确认当前 Acrobat 已经限制联网。请保存文稿，按 ⌘Q 退出 Acrobat，再次打开 "
               @"PDF。此次没有把文件交给普通进程。"
          stop:YES];
}

- (void)startIfNeeded {
    if (self.child || self.closing)
        return;
    // Check the exact executable. Never use open -a as a fallback.
    if (![NSFileManager.defaultManager isExecutableFileAtPath:exePath] ||
        ![[NSBundle bundleWithPath:appPath].bundleIdentifier isEqualToString:acroID]) {
        [self warn:@"找不到 Adobe Acrobat"
            detail:@"请检查“应用程序”中 Adobe Acrobat DC 的安装。启动器不会改用其他应用打开文件。"
              stop:YES];
        return;
    }
    self.limit = [NSDate dateWithTimeIntervalSinceNow:75];
    if (existsUnconfirmedInstance()) {
        [self busy];
        return;
    }
    char *av[] = {"/usr/bin/sandbox-exec", "-p", (char *)offlinePolicy,
                  (char *)exePath.fileSystemRepresentation, NULL};
    pid_t pid = 0;
    if (posix_spawn(&pid, av[0], NULL, NULL, av, *_NSGetEnviron()) != 0) {
        [self warn:@"离线启动失败"
            detail:@"系统无法启动受限进程。为避免普通联网启动，已停止打开。"
              stop:YES];
        return;
    }
    self.child = pid;
    if (self.loginOnly) {
        self.startupVisibilityTimer = [NSTimer scheduledTimerWithTimeInterval:.04
                                                                       target:self
                                                                     selector:@selector(hideDuringLogin:)
                                                                     userInfo:nil
                                                                      repeats:YES];
        [self hideDuringLogin:nil];
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        int status = 0;
        pid_t waited;
        do {
            waited = waitpid(pid, &status, 0);
        } while (waited < 0 && errno == EINTR);
        dispatch_async(dispatch_get_main_queue(), ^{
            [self ended:waited != pid || !WIFEXITED(status) || WEXITSTATUS(status) != 0];
        });
    });
    self.timer = [NSTimer scheduledTimerWithTimeInterval:.18
                                                  target:self
                                                selector:@selector(tick:)
                                                userInfo:nil
                                                 repeats:YES];
    self.timer.tolerance = .05;
    [self tick:nil];
}

- (void)ended:(BOOL)bad {
    if (self.closing)
        return;
    if (self.alerting) {
        self.closing = YES;
        [NSApp terminate:nil];
        return;
    }
    // A normal exit can race the final Apple Event reply after a document opens.
    if (self.pending.count || (bad && (!self.sec || self.sending))) {
        [self warn:@"Acrobat 已退出"
            detail:@"未能确认文档已打开。请检查 Acrobat 是否可以正常使用。启动器未切换到普通联网模式。"
              stop:YES];
        return;
    }
    self.closing = YES;
    [self.timer invalidate];
    [NSApp terminate:nil];
}

- (void)tick:(NSTimer *)timer {
    if (self.closing || self.alerting || !self.child || self.sending)
        return;
    if (self.needFocus || self.pending.count)
        self.timer.fireDate = [NSDate dateWithTimeIntervalSinceNow:0.18];
    if (self.sec && !self.pending.count && !self.needFocus) {
        self.timer.fireDate = [NSDate distantFuture];
        return;
    }
    NSRunningApplication *a = [NSRunningApplication runningApplicationWithProcessIdentifier:self.child];
    if (!a || !a.finishedLaunching || ![a.bundleIdentifier isEqual:acroID] ||
        ![a.bundleURL.path isEqual:appPath] || !isAcro(self.child)) {
        if (self.limit.timeIntervalSinceNow < 0) {
            [self stopHiding];
            [self warn:@"Acrobat 还没有准备好"
                detail:@"请检查 Acrobat "
                       @"窗口中是否有待处理的提示。启动器不会另开普通进程。准备好后请重新打开文件。"
                  stop:NO];
            [self.pending removeAllObjects];
            self.needFocus = NO;
            self.timer.fireDate = [NSDate distantFuture];
        }
        return;
    }
    if (!self.sec) {
        struct proc_bsdinfo b = {0};
        if (!infoFor(self.child, &b))
            return;
        self.sec = b.pbi_start_tvsec;
        self.usec = b.pbi_start_tvusec;
        self.timer.fireDate = [NSDate dateWithTimeIntervalSinceNow:.1];
    }
    if (!verifiedTarget(self.child, self.sec, self.usec)) {
        [self busy];
        return;
    }
    if (self.needFocus) {
        self.needFocus = NO;
        if (a.hidden)
            [a unhide];
        [a activateWithOptions:NSApplicationActivateAllWindows | NSApplicationActivateIgnoringOtherApps];
    }
    if (!self.pending.count) {
        self.timer.fireDate = [NSDate distantFuture];
        return;
    }
    NSArray *batch = self.pending.firstObject;
    [self.pending removeObjectAtIndex:0];
    self.sending = YES;
    pid_t pid = self.child;
    uint64_t sec = self.sec, usec = self.usec;
    // Wait for the reply off the main thread. Keep PDF batches in arrival order.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSInteger err = deliver(batch, pid, sec, usec);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.sending = NO;
            if (self.closing)
                return;
            if (err && err != userCanceledErr) {
                NSString *message =
                    err == -1743
                        ? @"系统没有允许启动器把文档交给 Acrobat。请在“系统设置 → 隐私与安全性 → "
                          @"自动化”中检查权限。"
                        : [NSString
                              stringWithFormat:@"未收到 Acrobat 的成功确认（%ld）。请检查 Acrobat "
                                               @"是否在等待操作。为避免重复打开文件，启动器不会自动重试。",
                                               (long)err];
                [self warn:@"无法确认打开结果" detail:message stop:NO];
            }
            if (!err)
                [a activateWithOptions:NSApplicationActivateIgnoringOtherApps];
            [self tick:nil];
        });
    });
}

- (void)application:(NSApplication *)sender openURLs:(NSArray<NSURL *> *)urls {
    if (self.closing)
        return;
    NSUInteger originalCount = self.pending.count;
    NSMutableArray *files = [NSMutableArray array];
    for (NSURL *u in urls) {
        if (u.isFileURL && (!u.host.length || [u.host.lowercaseString isEqualToString:@"localhost"]) &&
            [u.pathExtension.lowercaseString isEqualToString:@"pdf"]) {
            [files addObject:u];
        } else if ([acceptedSchemes() containsObject:u.scheme.lowercaseString]) {
            if (files.count) {
                [self.pending addObject:files.copy];
                [files removeAllObjects];
            }
            [self.pending addObject:@[ u ]];
        }
    }
    if (files.count)
        [self.pending addObject:files.copy];
    if (self.pending.count == originalCount) {
        [sender replyToOpenOrPrint:NSApplicationDelegateReplyFailure];
        if (!self.child) {
            self.closing = YES;
            [NSApp terminate:nil];
        }
        return;
    }
    [self manualOpen];
    [self startIfNeeded];
    [self tick:nil];
    [sender replyToOpenOrPrint:self.closing ? NSApplicationDelegateReplyFailure
                                            : NSApplicationDelegateReplySuccess];
}

- (void)applicationDidFinishLaunching:(NSNotification *)n {
    [self captureLogin:n];
    self.needFocus = !self.loginOnly;
    [self startIfNeeded];
    [self tick:nil];
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)visible {
    [self manualOpen];
    [self startIfNeeded];
    [self tick:nil];
    return NO;
}
@end

// These operations run only when explicitly requested from Terminal.
static int loginControl(NSString *command) {
    SMAppService *service = SMAppService.mainAppService;
    NSError *error = nil;
    BOOL success = YES;
    if ([command isEqualToString:@"--register-login-item"] && service.status != SMAppServiceStatusEnabled &&
        service.status != SMAppServiceStatusRequiresApproval) {
        success = [service registerAndReturnError:&error];
    }
    if ([command isEqualToString:@"--unregister-login-item"] &&
        service.status != SMAppServiceStatusNotRegistered) {
        success = [service unregisterAndReturnError:&error];
    }
    if (!success)
        fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
    SMAppServiceStatus status = service.status;
    const char *state = status == SMAppServiceStatusEnabled            ? "enabled"
                        : status == SMAppServiceStatusRequiresApproval ? "requires approval"
                        : status == SMAppServiceStatusNotRegistered    ? "not registered"
                                                                       : "not found";
    printf("Login item: %s\n", state);
    if (!success)
        return 1;
    if ([command isEqualToString:@"--register-login-item"] && status != SMAppServiceStatusEnabled)
        return 2;
    return 0;
}

static int selectHandler(NSString *kind, BOOL restore) {
    BOOL pdf = [kind isEqualToString:@"pdf"];
    if (!pdf && ![acceptedSchemes() containsObject:kind])
        return 2;
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    NSURL *launcher = NSBundle.mainBundle.bundleURL;
    NSURL *acrobat = [NSURL fileURLWithPath:appPath isDirectory:YES];
    NSURL *target = restore ? acrobat : launcher;
    if (![launcher.pathExtension isEqualToString:@"app"] ||
        ![[NSBundle bundleWithURL:acrobat].bundleIdentifier isEqualToString:acroID]) {
        fprintf(stderr, "Check the installation of the launcher and Acrobat.\n");
        return 1;
    }
    if (!pdf) {
        NSURL *example = [NSURL URLWithString:[kind stringByAppendingString:@"://"]];
        NSURL *old = [workspace URLForApplicationToOpenURL:example];
        if ([old isEqual:target])
            return 0;
        // Never take over a third party's custom URL scheme handler.
        if (![old isEqual:(restore ? launcher : acrobat)]) {
            fprintf(stderr, "The current handler differs from the expected app. No changes made.\n");
            return 1;
        }
    }
    __block BOOL done = NO;
    __block int result = 1;
    void (^finished)(NSError *) = ^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error)
                fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
            else
                result = 0;
            done = YES;
        });
    };
    if (pdf)
        [workspace setDefaultApplicationAtURL:target
                            toOpenContentType:UTTypePDF
                            completionHandler:finished];
    else
        [workspace setDefaultApplicationAtURL:target toOpenURLsWithScheme:kind completionHandler:finished];
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:150];
    while (!done) {
        if (end.timeIntervalSinceNow <= 0) {
            fprintf(stderr, "Confirmation timed out. Check the current handler.\n");
            return 1;
        }
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
    return result;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1 && strncmp(argv[1], "--", 2) == 0) {
            NSString *command = @(argv[1]);
            if (argc == 2 &&
                [@[ @"--register-login-item", @"--login-item-status", @"--unregister-login-item" ]
                    containsObject:command])
                return loginControl(command);
            if (argc == 3 && [@[ @"--set-default", @"--use-acrobat" ] containsObject:command])
                return selectHandler(@(argv[2]), [command isEqualToString:@"--use-acrobat"]);
            fprintf(stderr,
                    "OfflinePDF --register-login-item | --unregister-login-item | --login-item-status\n"
                    "OfflinePDF --set-default | --use-acrobat  "
                    "{pdf|acrobat|acrobat2018|acrobat2019|acrobat2020}\n");
            return [command isEqualToString:@"--help"] ? 0 : 2;
        }
        [NSApplication sharedApplication];
        Handler *__attribute__((objc_precise_lifetime)) h = [Handler new];
        NSApp.delegate = h;
        [NSApp run];
    }
    return 0;
}

#import "UpdateController.h"

#import <CommonCrypto/CommonDigest.h>

#include <stdio.h>

namespace {
NSString *const repository = @"ludarao/tkey";
NSString *const releases = @"https://github.com/ludarao/tkey/releases";
NSString *const lastCheckKey = @"LastGitHubUpdateCheck";
NSString *const installedAppName = @"Tkey IMK.app";
const NSTimeInterval checkInterval = 6 * 60 * 60;

BOOL matches(NSString *value, NSString *pattern) {
    return [value isKindOfClass:NSString.class] &&
        [value rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound;
}

NSURL *gitHubCLI() {
    for (NSString *path in @[@"/opt/homebrew/bin/gh", @"/usr/local/bin/gh"]) {
        if ([NSFileManager.defaultManager isExecutableFileAtPath:path]) {
            return [NSURL fileURLWithPath:path];
        }
    }
    return nil;
}

NSData *runTool(NSURL *executable, NSArray<NSString *> *arguments) {
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = executable;
    task.arguments = arguments;
    NSMutableDictionary *environment = [NSProcessInfo.processInfo.environment mutableCopy];
    environment[@"GH_PROMPT_DISABLED"] = @"1";
    environment[@"GH_NO_UPDATE_NOTIFIER"] = @"1";
    [environment removeObjectForKey:@"GH_TOKEN"];
    [environment removeObjectForKey:@"GITHUB_TOKEN"];
    task.environment = environment;
    task.standardInput = NSFileHandle.fileHandleWithNullDevice;
    task.standardError = NSFileHandle.fileHandleWithNullDevice;
    NSPipe *output = [NSPipe pipe];
    task.standardOutput = output;
    if (![task launchAndReturnError:nil]) {
        return nil;
    }
    NSData *data = [output.fileHandleForReading readDataToEndOfFileAndReturnError:nil];
    [task waitUntilExit];
    return task.terminationStatus == 0 ? data : nil;
}

NSDictionary *newestUpdate(id pages, NSString *current) {
    if (![pages isKindOfClass:NSArray.class]) {
        return nil;
    }
    NSDictionary *newest = nil;
    NSString *newestVersion = current;
    for (id page in pages) {
        if (![page isKindOfClass:NSArray.class]) {
            continue;
        }
        for (id entry in page) {
            if (![entry isKindOfClass:NSDictionary.class] || [entry[@"draft"] isEqual:@YES]) {
                continue;
            }
            NSString *tag = entry[@"tag_name"];
            if (!matches(tag, @"^v[0-9]+[.][0-9]+[.][0-9]+$")) {
                continue;
            }
            NSString *version = [tag substringFromIndex:1];
            if ([version compare:newestVersion options:NSNumericSearch] != NSOrderedDescending) {
                continue;
            }
            NSString *name = [NSString stringWithFormat:@"Tkey-IMK-%@-macOS.zip", version];
            id assets = entry[@"assets"];
            if (![assets isKindOfClass:NSArray.class]) {
                continue;
            }
            for (id asset in assets) {
                if (![asset isKindOfClass:NSDictionary.class] ||
                    ![name isEqual:asset[@"name"]] || ![@"uploaded" isEqual:asset[@"state"]] ||
                    !matches(asset[@"digest"], @"^sha256:[0-9a-f]{64}$")) {
                    continue;
                }
                newest = @{@"version": version, @"tag": tag, @"name": name,
                           @"digest": asset[@"digest"]};
                newestVersion = version;
                break;
            }
        }
    }
    return newest;
}

NSString *archiveDigest(NSURL *archive) {
    NSInputStream *stream = [NSInputStream inputStreamWithURL:archive];
    [stream open];
    CC_SHA256_CTX context;
    CC_SHA256_Init(&context);
    unsigned char buffer[32768];
    NSInteger count;
    while ((count = [stream read:buffer maxLength:sizeof(buffer)]) > 0) {
        CC_SHA256_Update(&context, buffer, static_cast<CC_LONG>(count));
    }
    [stream close];
    if (count < 0) {
        return nil;
    }
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &context);
    NSMutableString *hex = [NSMutableString stringWithString:@"sha256:"];
    for (unsigned char byte : digest) {
        [hex appendFormat:@"%02x", static_cast<unsigned>(byte)];
    }
    return hex;
}

BOOL isUpdateCandidate(NSURL *candidate, NSString *version, NSString *bundleID) {
    NSBundle *bundle = [NSBundle bundleWithURL:candidate];
    if (![bundle.bundleIdentifier isEqualToString:bundleID] ||
        ![[bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] isEqual:version]) {
        return NO;
    }
    NSString *minimum = [bundle objectForInfoDictionaryKey:@"LSMinimumSystemVersion"];
    NSOperatingSystemVersion os = NSProcessInfo.processInfo.operatingSystemVersion;
    NSString *system = [NSString stringWithFormat:@"%ld.%ld.%ld", os.majorVersion,
                                                  os.minorVersion, os.patchVersion];
    if (!matches(minimum, @"^[0-9]+([.][0-9]+){0,2}$") ||
        [minimum compare:system options:NSNumericSearch] == NSOrderedDescending) {
        return NO;
    }
    return runTool([NSURL fileURLWithPath:@"/usr/bin/codesign"],
                   @[@"--verify", @"--deep", @"--strict", @"--all-architectures", candidate.path]) != nil;
}

NSString *installUpdate(NSDictionary *update, NSURL *executable, NSURL *destination, NSString *bundleID) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *stage = [files URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask
                       appropriateForURL:destination create:YES error:nil];
    if (!stage) {
        return @"Không tạo được thư mục cập nhật.";
    }
    @try {
        NSURL *archive = [stage URLByAppendingPathComponent:update[@"name"]];
        NSString *remote = [@"github.com/" stringByAppendingString:repository];
        if (!runTool(executable, @[@"release", @"download", update[@"tag"], @"--repo", remote,
                                   @"--pattern", update[@"name"], @"--dir", stage.path])) {
            return @"Không tải được gói cập nhật từ GitHub.";
        }
        if (![archiveDigest(archive) isEqualToString:update[@"digest"]]) {
            return @"Mã SHA-256 của gói tải về không khớp.";
        }
        if (!runTool([NSURL fileURLWithPath:@"/usr/bin/ditto"], @[@"-x", @"-k", archive.path, stage.path])) {
            return @"Không giải nén được gói cập nhật.";
        }
        NSURL *candidate = [stage URLByAppendingPathComponent:installedAppName];
        if (!isUpdateCandidate(candidate, update[@"version"], bundleID)) {
            return @"Phiên bản, chữ ký hoặc yêu cầu macOS của gói cập nhật không hợp lệ.";
        }

        NSURL *info = [destination URLByAppendingPathComponent:@"Contents/Info.plist"];
        NSDictionary *installedInfo = [NSDictionary dictionaryWithContentsOfURL:info];
        NSString *installedVersion = installedInfo[@"CFBundleShortVersionString"];
        if (![installedInfo[@"CFBundleIdentifier"] isEqual:bundleID] ||
            ![installedVersion isKindOfClass:NSString.class] ||
            [update[@"version"] compare:installedVersion options:NSNumericSearch] != NSOrderedDescending) {
            return @"Tkey đã được thay đổi hoặc có phiên bản mới hơn.";
        }
        // Swap complete bundles on the same volume. On failure the installed app stays intact.
        if (renamex_np(candidate.fileSystemRepresentation, destination.fileSystemRepresentation, RENAME_SWAP) != 0) {
            return @"Không thay được app trong thư mục Input Methods.";
        }
        return nil;
    } @finally {
        [files removeItemAtURL:stage error:nil];
    }
}

NSURL *installedDestination() {
    NSURL *destination = [NSURL fileURLWithPath:
        [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Input Methods/Tkey IMK.app"]
                                     isDirectory:YES];
    return [NSBundle.mainBundle.bundleURL.URLByResolvingSymlinksInPath isEqual:
            destination.URLByResolvingSymlinksInPath] ? destination : nil;
}
}

@implementation UpdateController {
    NSMenuItem *_item;
    NSDictionary *_available;
    BOOL _busy;
    NSTimer *_timer;
}

- (instancetype)initWithStatusItem:(NSStatusItem *)statusItem {
    self = [super init];
    if (!self) {
        return nil;
    }
    NSMenu *menu = [[NSMenu alloc] init];
    _item = [menu addItemWithTitle:@"Kiểm tra cập nhật…" action:@selector(checkManually:) keyEquivalent:@""];
    _item.target = self;
    statusItem.menu = menu;
    __weak UpdateController *weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:checkInterval repeats:YES
                                              block:^(NSTimer *) { [weakSelf checkInBackground]; }];
    [self checkInBackground];
    return self;
}

- (void)dealloc {
    [_timer invalidate];
}

- (void)checkInBackground {
    NSDate *last = [NSUserDefaults.standardUserDefaults objectForKey:lastCheckKey];
    if (!last || -last.timeIntervalSinceNow >= checkInterval) {
        [self check:NO];
    }
}

- (void)checkManually:(id)sender {
    if (_busy) {
        return;
    }
    if (_available) {
        [self offerUpdate:_available];
    } else {
        [self check:YES];
    }
}

- (void)check:(BOOL)manual {
    if (_busy) {
        return;
    }
    NSURL *executable = gitHubCLI();
    if (!executable) {
        if (manual) {
            [self showMessage:@"Cần GitHub CLI để kiểm tra bản mới"
                       detail:@"Cài GitHub CLI và chạy gh auth login để Tkey đọc bản phát hành riêng tư. Bạn cũng có thể mở GitHub Releases."
                       github:YES];
        }
        return;
    }

    _busy = YES;
    _item.title = @"Đang kiểm tra cập nhật…";
    [NSUserDefaults.standardUserDefaults setObject:NSDate.date forKey:lastCheckKey];
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *endpoint = [NSString stringWithFormat:@"repos/%@/releases?per_page=100", repository];
        NSData *data = runTool(executable, @[@"api", @"--hostname", @"github.com",
                                            @"--paginate", @"--slurp", endpoint]);
        id pages = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        BOOL available = [pages isKindOfClass:NSArray.class];
        NSDictionary *update = available ? newestUpdate(pages, version) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_busy = NO;
            self->_available = update;
            self->_item.title = update ? [NSString stringWithFormat:@"Có bản cập nhật %@…", update[@"version"]]
                                       : @"Kiểm tra cập nhật…";
            if (!manual) {
                return;
            }
            if (!available) {
                [self showMessage:@"Không kiểm tra được bản cập nhật"
                           detail:@"Kiểm tra kết nối và đăng nhập GitHub CLI bằng tài khoản có quyền vào ludarao/tkey."
                           github:YES];
            } else if (update) {
                [self offerUpdate:update];
            } else {
                [self showMessage:@"Tkey đã ở bản mới nhất"
                           detail:[NSString stringWithFormat:@"Phiên bản đang dùng là %@.", version]
                           github:NO];
            }
        });
    });
}

- (void)offerUpdate:(NSDictionary *)update {
    NSURL *destination = installedDestination();
    NSURL *executable = gitHubCLI();
    if (!destination || !executable) {
        [self showMessage:@"Có bản Tkey mới"
                   detail:@"Mở GitHub Releases để tải gói mới và cài vào ~/Library/Input Methods."
                   github:YES];
        return;
    }

    NSAlert *offer = [[NSAlert alloc] init];
    offer.messageText = [NSString stringWithFormat:@"Cập nhật lên Tkey %@", update[@"version"]];
    offer.informativeText = @"Tkey sẽ tải và kiểm tra gói phát hành trên GitHub rồi mở lại bộ gõ.";
    [offer addButtonWithTitle:@"Tải và cài"];
    [offer addButtonWithTitle:@"Để sau"];
    _busy = YES;
    if ([self runAlert:offer] != NSAlertFirstButtonReturn) {
        _busy = NO;
        return;
    }

    _item.title = @"Đang cài bản cập nhật…";
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *failure = installUpdate(update, executable, destination, bundleID);
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_busy = NO;
            if (failure) {
                self->_available = nil;
                self->_item.title = @"Kiểm tra cập nhật…";
                [self showMessage:@"Cập nhật chưa hoàn tất" detail:failure github:YES];
                return;
            }
            [self restartAfterUpdate:destination];
        });
    });
}

- (void)restartAfterUpdate:(NSURL *)destination {
    NSTask *restart = [[NSTask alloc] init];
    restart.executableURL = [NSURL fileURLWithPath:@"/bin/sh"];
    restart.arguments = @[@"-c",
        @"for i in 1 2 3 4 5 6 7 8 9 10; do kill -0 \"$1\" 2>/dev/null || exec /usr/bin/open -g \"$2\"; /bin/sleep 0.2; done",
        @"tkey-restart", @(NSProcessInfo.processInfo.processIdentifier).stringValue, destination.path];
    if (![restart launchAndReturnError:nil]) {
        [self showMessage:@"Đã cài bản cập nhật"
                   detail:@"Chuyển sang ABC rồi chọn lại Tkey IMK để nạp bản mới."
                   github:NO];
    }
    [NSApp terminate:nil];
}

- (NSModalResponse)runAlert:(NSAlert *)alert {
    if (@available(macOS 14.0, *)) {
        [NSApp activate];
    } else {
        [NSApp activateIgnoringOtherApps:YES];
    }
    alert.window.level = NSFloatingWindowLevel;
    return [alert runModal];
}

- (void)showMessage:(NSString *)message detail:(NSString *)detail github:(BOOL)github {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = message;
    alert.informativeText = detail;
    [alert addButtonWithTitle:@"Đóng"];
    if (github) {
        [alert addButtonWithTitle:@"Mở GitHub Releases"];
    }
    if ([self runAlert:alert] == NSAlertSecondButtonReturn) {
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:releases]];
    }
}
@end

#import "UpdateController.h"
#import "UpdateInternals.h"

#import <CommonCrypto/CommonDigest.h>
#import <Security/Security.h>

#include "SystemArchive.h"
#include "UpdateTrust.h"

#include <fcntl.h>
#include <memory>
#include <stdio.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

namespace TkeyUpdate {
NSString *const repository = @"ludarao/tkey";
NSString *const releases = @"https://github.com/ludarao/tkey/releases";
NSString *const lastCheckKey = @"LastGitHubUpdateCheck";
NSString *const installedAppName = @"Tkey IMK.app";
const NSTimeInterval checkInterval = 6 * 60 * 60;
const NSTimeInterval failureRetryInterval = 15 * 60;
constexpr NSUInteger maxArchiveBytes = 16 * 1024 * 1024;
constexpr NSUInteger maxExpandedBytes = 64 * 1024 * 1024;
constexpr NSUInteger maxSignatureBytes = 128;
constexpr NSUInteger maxReleaseMetadataBytes = 4 * 1024 * 1024;
constexpr NSUInteger maxArchiveEntries = 1024;

BOOL matches(NSString *value, NSString *pattern) {
    return [value isKindOfClass:NSString.class] &&
        [value rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound;
}

NSData *readBounded(NSFileHandle *input, NSUInteger limit) {
    NSMutableData *data = [NSMutableData data];
    while (true) {
        @autoreleasepool {
            const NSUInteger remaining = limit - data.length;
            NSData *chunk = [input readDataUpToLength:MIN(remaining + 1, 32768) error:nil];
            if (!chunk || chunk.length > remaining) {
                return nil;
            }
            if (chunk.length == 0) {
                return data;
            }
            [data appendData:chunk];
        }
    }
}

NSData *runTool(NSURL *executable, NSArray<NSString *> *arguments, NSUInteger limit) {
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = executable;
    task.arguments = arguments;
    task.standardInput = NSFileHandle.fileHandleWithNullDevice;
    task.standardError = NSFileHandle.fileHandleWithNullDevice;
    NSPipe *output = [NSPipe pipe];
    task.standardOutput = output;
    if (![task launchAndReturnError:nil]) {
        return nil;
    }
    NSFileHandle *reader = output.fileHandleForReading;
    NSData *data = readBounded(reader, limit);
    [reader closeFile];
    if (!data && task.isRunning) {
        [task terminate];
    }
    [task waitUntilExit];
    return task.terminationStatus == 0 ? data : nil;
}

NSData *fetchPublicReleaseData(NSString *url, NSUInteger limit) {
    NSArray *arguments = @[@"-q", @"--fail", @"--silent", @"--location",
        @"--proto", @"=https", @"--proto-redir", @"=https", @"--max-time", @"30",
        @"--max-filesize", @(limit).stringValue,
        @"--user-agent", @"Tkey IMK updater", @"--url", url];
    return runTool([NSURL fileURLWithPath:@"/usr/bin/curl"], arguments, limit);
}

NSDictionary *publicLatestRelease() {
    // This is the release GitHub designates latest, not the highest tag in
    // history. One request per check; never fall back to paginating the API.
    NSString *url = [NSString stringWithFormat:@"https://api.github.com/repos/%@/releases/latest", repository];
    NSData *data = fetchPublicReleaseData(url, maxReleaseMetadataBytes);
    id entry = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [entry isKindOfClass:NSDictionary.class] && [entry[@"tag_name"] isKindOfClass:NSString.class]
        ? entry : nil;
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
            if (![entry isKindOfClass:NSDictionary.class] || [entry[@"draft"] isEqual:@YES] ||
                [entry[@"prerelease"] isEqual:@YES]) {
                continue;
            }
            NSString *tag = entry[@"tag_name"];
            if (!matches(tag, @"\\Av[0-9]{1,9}[.][0-9]{1,9}[.][0-9]{1,9}\\z")) {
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
            NSString *signatureName = [name stringByAppendingString:@".sig"];
            NSString *digest = nil;
            BOOL hasSignature = NO;
            for (id asset in assets) {
                if (![asset isKindOfClass:NSDictionary.class] ||
                    ![@"uploaded" isEqual:asset[@"state"]]) {
                    continue;
                }
                if ([name isEqual:asset[@"name"]] &&
                    matches(asset[@"digest"], @"\\Asha256:[0-9a-f]{64}\\z")) {
                    digest = asset[@"digest"];
                }
                if ([signatureName isEqual:asset[@"name"]]) {
                    hasSignature = YES;
                }
            }
            if (digest && hasSignature) {
                newest = @{@"version": version, @"tag": tag, @"name": name,
                           @"digest": digest};
                newestVersion = version;
            }
        }
    }
    return newest;
}

NSString *archiveDigest(NSData *archive) {
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(archive.bytes, static_cast<CC_LONG>(archive.length), digest);
    NSMutableString *hex = [NSMutableString stringWithString:@"sha256:"];
    for (unsigned char byte : digest) {
        [hex appendFormat:@"%02x", static_cast<unsigned>(byte)];
    }
    return hex;
}

NSData *releaseManifest(NSDictionary *update) {
    NSString *manifest = [NSString stringWithFormat:@"Tkey IMK update v1\n%@\n%@\n%@\n",
                          update[@"tag"], update[@"name"], update[@"digest"]];
    return [manifest dataUsingEncoding:NSUTF8StringEncoding];
}

BOOL validReleaseSignature(NSDictionary *update, NSData *signature, NSData *publicKey) {
    if (signature.length == 0 || signature.length > maxSignatureBytes) {
        return NO;
    }
    NSDictionary *attributes = @{
        (__bridge NSString *)kSecAttrKeyType: (__bridge NSString *)kSecAttrKeyTypeECSECPrimeRandom,
        (__bridge NSString *)kSecAttrKeyClass: (__bridge NSString *)kSecAttrKeyClassPublic
    };
    SecKeyRef key = SecKeyCreateWithData((__bridge CFDataRef)publicKey,
                                        (__bridge CFDictionaryRef)attributes, nullptr);
    if (!key) {
        return NO;
    }
    BOOL valid = SecKeyVerifySignature(key, kSecKeyAlgorithmECDSASignatureMessageX962SHA256,
                                       (__bridge CFDataRef)releaseManifest(update),
                                       (__bridge CFDataRef)signature, nullptr);
    CFRelease(key);
    return valid;
}

BOOL extractEntry(struct archive *reader, FILE *output, NSUInteger &remaining) {
    unsigned char buffer[32768];
    ssize_t count;
    while ((count = archive_read_data(reader, buffer, MIN(sizeof(buffer), remaining + 1))) > 0) {
        const auto length = static_cast<NSUInteger>(count);
        if (length > remaining || !output || fwrite(buffer, 1, length, output) != length) {
            return NO;
        }
        remaining -= length;
    }
    return count == 0;
}

BOOL extractUpdate(NSData *zip, NSURL *stage, NSUInteger remaining) {
    std::unique_ptr<struct archive, decltype(&archive_read_free)> reader(archive_read_new(), archive_read_free);
    if (!reader || archive_read_support_format_zip_seekable(reader.get()) != ARCHIVE_OK ||
        archive_read_set_options(reader.get(), "zip:!mac-ext") != ARCHIVE_OK ||
        archive_read_open_memory(reader.get(), zip.bytes, zip.length) != ARCHIVE_OK) {
        return NO;
    }

    NSFileManager *files = NSFileManager.defaultManager;
    struct archive_entry *entry = nullptr;
    NSUInteger count = 0;
    int result;
    while ((result = archive_read_next_header(reader.get(), &entry)) == ARCHIVE_OK) {
        const mode_t kind = archive_entry_filetype(entry);
        const int64_t size = archive_entry_size(entry);
        const char *rawPath = archive_entry_pathname_utf8(entry);
        // Keep links forbidden. A future framework-based release needs a
        // compatibility plan for existing updaters before it ships.
        if (++count > maxArchiveEntries || !rawPath || archive_entry_is_encrypted(entry) ||
            archive_entry_hardlink(entry) || (kind != S_IFDIR && kind != S_IFREG) ||
            size < 0 || static_cast<uint64_t>(size) > remaining) {
            return NO;
        }
        NSString *path = [NSString stringWithUTF8String:rawPath];
        if (kind == S_IFDIR && [path hasSuffix:@"/"]) {
            path = [path substringToIndex:path.length - 1];
        }
        NSArray<NSString *> *parts = [path componentsSeparatedByString:@"/"];
        if (!path.length || path.length > 1024 || parts.count > 16 ||
            ![parts.firstObject isEqualToString:installedAppName] ||
            [parts containsObject:@""] || [parts containsObject:@"."] || [parts containsObject:@".."] ||
            (parts.count == 1 && kind != S_IFDIR)) {
            return NO;
        }

        NSURL *target = [stage URLByAppendingPathComponent:path isDirectory:kind == S_IFDIR];
        NSURL *directory = kind == S_IFDIR ? target : target.URLByDeletingLastPathComponent;
        if (![files createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:nil]) {
            return NO;
        }
        if (kind == S_IFDIR) {
            if (!extractEntry(reader.get(), nullptr, remaining)) {
                return NO;
            }
            continue;
        }

        const mode_t mode = archive_entry_perm(entry) & 0111 ? 0755 : 0644;
        int fd = open(target.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode);
        if (fd < 0) {
            return NO;
        }
        FILE *output = fdopen(fd, "wb");
        if (!output) {
            close(fd);
            return NO;
        }
        BOOL extracted = extractEntry(reader.get(), output, remaining);
        if (fclose(output) != 0 || !extracted) {
            return NO;
        }
    }
    return count > 0 && result == ARCHIVE_EOF;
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
    if (!matches(minimum, @"\\A[0-9]+([.][0-9]+){0,2}\\z") ||
        [minimum compare:system options:NSNumericSearch] == NSOrderedDescending) {
        return NO;
    }
    return runTool([NSURL fileURLWithPath:@"/usr/bin/codesign"],
                   @[@"--verify", @"--deep", @"--strict", @"--all-architectures", candidate.path], 4096) != nil;
}

NSString *installUpdate(NSDictionary *update, NSURL *destination, NSString *bundleID) {
    NSString *url = [NSString stringWithFormat:@"%@/download/%@/%@", releases,
                      update[@"tag"], update[@"name"]];
    NSData *signature = fetchPublicReleaseData([url stringByAppendingString:@".sig"], maxSignatureBytes);
    NSData *publicKey = [[NSData alloc] initWithBase64EncodedString:@TKEY_RELEASE_PUBLIC_KEY options:0];
    if (!validReleaseSignature(update, signature, publicKey)) {
        return @"Không xác thực được chữ ký phát hành của Tkey.";
    }
    NSData *archive = fetchPublicReleaseData(url, maxArchiveBytes);
    if (!archive) {
        return @"Không tải được gói cập nhật từ GitHub hoặc gói vượt quá 16 MB.";
    }
    if (![archiveDigest(archive) isEqualToString:update[@"digest"]]) {
        return @"Mã SHA-256 của gói tải về không khớp với bản đã ký.";
    }

    struct stat installedEntry{};
    if (lstat(destination.fileSystemRepresentation, &installedEntry) != 0 ||
        !S_ISDIR(installedEntry.st_mode)) {
        return @"Không tìm thấy bundle Tkey đã cài.";
    }

    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *stage = [files URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask
                       appropriateForURL:destination create:YES error:nil];
    if (!stage) {
        return @"Không tạo được thư mục cập nhật.";
    }
    int installLock = -1;
    @try {
        if (!extractUpdate(archive, stage, maxExpandedBytes)) {
            return @"Gói cập nhật không hợp lệ hoặc vượt giới hạn giải nén 64 MB.";
        }
        NSURL *candidate = [stage URLByAppendingPathComponent:installedAppName];
        if (!isUpdateCandidate(candidate, update[@"version"], bundleID)) {
            return @"Phiên bản, chữ ký hoặc yêu cầu macOS của gói cập nhật không hợp lệ.";
        }

        NSURL *directory = destination.URLByDeletingLastPathComponent;
        installLock = open(directory.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
        if (installLock < 0 || flock(installLock, LOCK_EX | LOCK_NB) != 0) {
            return @"Một trình cài khác đang thay đổi Tkey hoặc thư mục cài đặt không truy cập được.";
        }
        if (lstat(destination.fileSystemRepresentation, &installedEntry) != 0 ||
            !S_ISDIR(installedEntry.st_mode)) {
            return @"Tkey đã được thay đổi trong lúc cập nhật.";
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
        if (installLock >= 0) close(installLock);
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

using namespace TkeyUpdate;

NSDictionary<NSString *, NSString *> *TkeyFindUpdate(NSString *currentVersion, NSString **failure) {
    NSDictionary *release = publicLatestRelease();
    if (failure) {
        *failure = release ? nil : @"Không kiểm tra được bản cập nhật. Hãy kiểm tra kết nối mạng rồi thử lại.";
    }
    return release ? newestUpdate(@[@[release]], currentVersion) : nil;
}

NSString *TkeyInstallUpdate(NSDictionary<NSString *, NSString *> *update, NSURL *destination, NSString *bundleID) {
    return installUpdate(update, destination, bundleID);
}

@implementation UpdateController {
    NSMenuItem *_item;
    NSDictionary *_available;
    BOOL _busy;
    BOOL _checking;
    BOOL _reportCheckResult;
    NSDate *_retryAfter;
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
    // Poll locally once a minute; successful checks still require six hours.
    _timer = [NSTimer scheduledTimerWithTimeInterval:60 repeats:YES
                                              block:^(NSTimer *) { [weakSelf checkInBackground]; }];
    [self checkInBackground];
    return self;
}

- (void)dealloc {
    [_timer invalidate];
}

- (void)checkInBackground {
    if (_busy || _retryAfter.timeIntervalSinceNow > 0) return;
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:lastCheckKey];
    NSDate *last = [stored isKindOfClass:NSDate.class] ? stored : nil;
    if (!last || last.timeIntervalSinceNow > 0 || -last.timeIntervalSinceNow >= checkInterval) {
        [self check:NO];
    }
}

- (void)checkManually:(id)sender {
    if (_busy) {
        if (_checking) {
            _reportCheckResult = YES;
            _item.title = @"Đang kiểm tra… Kết quả sẽ hiện khi xong";
        }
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
    _busy = YES;
    _checking = YES;
    _reportCheckResult = manual;
    _item.title = @"Đang kiểm tra cập nhật…";
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *failure = nil;
        NSDictionary *update = TkeyFindUpdate(version, &failure);
        dispatch_async(dispatch_get_main_queue(), ^{
            const BOOL reportResult = self->_reportCheckResult;
            self->_busy = self->_checking = self->_reportCheckResult = NO;
            if (!failure) {
                [NSUserDefaults.standardUserDefaults setObject:NSDate.date forKey:lastCheckKey];
                self->_retryAfter = nil;
            } else {
                // Spread retries across users on a shared connection.
                self->_retryAfter = [NSDate dateWithTimeIntervalSinceNow:failureRetryInterval + arc4random_uniform(120)];
            }
            self->_available = update;
            self->_item.title = update ? [NSString stringWithFormat:@"Có bản cập nhật %@…", update[@"version"]]
                                       : @"Kiểm tra cập nhật…";
            if (!reportResult) {
                return;
            }
            if (failure) {
                [self showMessage:@"Không kiểm tra được bản cập nhật"
                           detail:failure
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
    if (!destination) {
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
        NSString *failure = TkeyInstallUpdate(update, destination, bundleID);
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

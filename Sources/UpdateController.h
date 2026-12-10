#import <AppKit/AppKit.h>

// These synchronous calls perform network and disk I/O. Use a background queue.
FOUNDATION_EXPORT NSDictionary<NSString *, NSString *> * _Nullable TkeyFindUpdate(
    NSString * _Nonnull currentVersion, NSString * _Nullable * _Nullable failure);
FOUNDATION_EXPORT NSString * _Nullable TkeyInstallUpdate(
    NSDictionary<NSString *, NSString *> * _Nonnull update, NSURL * _Nonnull destination,
    NSString * _Nonnull bundleID);

@interface UpdateController : NSObject
- (nullable instancetype)initWithStatusItem:(NSStatusItem * _Nonnull)statusItem;
@end

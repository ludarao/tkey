#import "SettingsWindow.h"

#import <ServiceManagement/ServiceManagement.h>

@implementation SettingsWindow {
    NSButton *_loginCheckbox;
    NSTextField *_loginMessage;
    NSButton *_loginSettingsButton;
}

- (instancetype)init {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 430, 175)
                                                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    self = [super initWithWindow:window];
    if (self == nil) {
        return nil;
    }

    window.title = @"Cài đặt Tkey";
    window.delegate = self;
    [window center];

    NSTextField *shortcut = [NSTextField labelWithString:@"Phím tắt chuyển Việt / Anh   ⌥Z"];
    _loginCheckbox = [NSButton checkboxWithTitle:@"Mở khi đăng nhập"
                                         target:self
                                         action:@selector(changeLoginItem:)];
    _loginMessage = [NSTextField wrappingLabelWithString:@""];
    _loginMessage.textColor = NSColor.secondaryLabelColor;
    _loginSettingsButton = [NSButton buttonWithTitle:@"Mở cài đặt mục đăng nhập…"
                                             target:self
                                             action:@selector(openLoginItems:)];

    NSStackView *content = [NSStackView stackViewWithViews:@[
        shortcut, _loginCheckbox, _loginMessage, _loginSettingsButton
    ]];
    content.orientation = NSUserInterfaceLayoutOrientationVertical;
    content.alignment = NSLayoutAttributeLeading;
    content.spacing = 10;
    content.detachesHiddenViews = YES;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [window.contentView addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:window.contentView.leadingAnchor constant:20],
        [content.trailingAnchor constraintEqualToAnchor:window.contentView.trailingAnchor constant:-20],
        [content.topAnchor constraintEqualToAnchor:window.contentView.topAnchor constant:20]
    ]];
    [self refreshLoginItem];
    return self;
}

- (void)showWindow:(id)sender {
    [self refreshLoginItem];
    if (@available(macOS 14.0, *)) {
        [NSApp activate];
    } else {
        [NSApp activateIgnoringOtherApps:YES];
    }
    [super showWindow:sender];
    [self.window makeKeyAndOrderFront:sender];
}

- (void)windowDidBecomeKey:(NSNotification *)notification {
    [self refreshLoginItem];
}

- (void)refreshLoginItem {
    SMAppServiceStatus status = SMAppService.mainAppService.status;
    BOOL needsApproval = status == SMAppServiceStatusRequiresApproval;
    BOOL available = status != SMAppServiceStatusNotFound;
    _loginCheckbox.state = (status == SMAppServiceStatusEnabled || needsApproval)
        ? NSControlStateValueOn : NSControlStateValueOff;
    _loginCheckbox.enabled = available;
    _loginSettingsButton.hidden = !needsApproval;
    _loginMessage.hidden = available && !needsApproval;
    _loginMessage.stringValue = needsApproval
        ? @"Cho phép Tkey trong Mục đăng nhập của macOS để hoàn tất."
        : @"macOS chưa nhận diện được Tkey. Hãy mở Tkey từ thư mục Ứng dụng.";
}

- (void)changeLoginItem:(NSButton *)sender {
    SMAppService *service = SMAppService.mainAppService;
    BOOL enable = sender.state == NSControlStateValueOn;
    NSError *error = nil;
    BOOL changed = enable ? [service registerAndReturnError:&error]
                          : [service unregisterAndReturnError:&error];
    [self refreshLoginItem];
    if (!changed && (enable != (_loginCheckbox.state == NSControlStateValueOn))) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = @"Không thể đổi tùy chọn mở khi đăng nhập";
        alert.informativeText = error.localizedDescription ?: @"Hãy thử lại.";
        [alert beginSheetModalForWindow:self.window completionHandler:nil];
    }
}

- (void)openLoginItems:(id)sender {
    [SMAppService openSystemSettingsLoginItems];
}

@end

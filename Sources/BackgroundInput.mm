#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>

#include <chrono>
#include <vector>

#include "Composition.hpp"
#import "SettingsWindow.h"

namespace {
using TapClock = std::chrono::steady_clock;
// The AX timeout applies to one IPC, not the whole event. Reserve time for
// selection verification and rollback before starting to change the editor.
constexpr float kAXTimeout = 0.015f;
constexpr auto kReadBudget = std::chrono::milliseconds(35);
constexpr int64_t kOwnEvent = 0x4754563033;
constexpr auto kCommandFlags = kCGEventFlagMaskCommand | kCGEventFlagMaskControl |
                               kCGEventFlagMaskAlternate;
constexpr auto kShortcutModifiers = kCommandFlags | kCGEventFlagMaskShift;

id attribute(AXUIElementRef element, CFStringRef name) {
    CFTypeRef result = nullptr;
    if (AXUIElementCopyAttributeValue(element, name, &result) != kAXErrorSuccess) {
        return nil;
    }
    return CFBridgingRelease(result);
}

bool isElement(id value) {
    return value != nil && CFGetTypeID((__bridge CFTypeRef)value) == AXUIElementGetTypeID();
}

id focusedElement(AXUIElementRef system) {
    id focused = attribute(system, kAXFocusedUIElementAttribute);
    return isElement(focused) ? focused : nil;
}

bool selection(AXUIElementRef element, CFRange &range) {
    id value = attribute(element, kAXSelectedTextRangeAttribute);
    return value != nil &&
           CFGetTypeID((__bridge CFTypeRef)value) == AXValueGetTypeID() &&
           AXValueGetValue((__bridge AXValueRef)value, kAXValueTypeCFRange, &range) &&
           range.location >= 0 && range.length >= 0;
}

bool selectRange(AXUIElementRef element, CFRange range) {
    AXValueRef value = AXValueCreate(kAXValueTypeCFRange, &range);
    if (value == nullptr) {
        return false;
    }
    AXError status = AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute,
                                                 value);
    CFRelease(value);
    return status == kAXErrorSuccess;
}

NSString *wordString(const std::string &word) {
    return [[NSString alloc] initWithBytes:word.data()
                                   length:word.size()
                                 encoding:NSUTF8StringEncoding];
}

bool isLetter(UniChar key) {
    return (key >= 'a' && key <= 'z') || (key >= 'A' && key <= 'Z');
}

NSString *stringForRange(AXUIElementRef element, CFRange range) {
    AXValueRef parameter = AXValueCreate(kAXValueTypeCFRange, &range);
    if (parameter == nullptr) {
        return nil;
    }
    CFTypeRef result = nullptr;
    const auto status = AXUIElementCopyParameterizedAttributeValue(
        element, kAXStringForRangeParameterizedAttribute, parameter, &result);
    CFRelease(parameter);
    if (status != kAXErrorSuccess) {
        return nil;
    }
    id value = CFBridgingRelease(result);
    return [value isKindOfClass:NSString.class] ? value : nil;
}

// Some rich text controls expose the requested text range without exposing a
// usable AXValue for the entire editor.
NSString *replaceWord(AXUIElementRef element, NSString *before, NSString *after,
                      CGEventTapProxy proxy, TapClock::time_point deadline) {
    CFRange selected{};
    if (TapClock::now() >= deadline || !selection(element, selected)) {
        return @"Ô nhập không cung cấp vị trí con trỏ";
    }
    const auto caret = static_cast<NSUInteger>(selected.location);
    const auto selectionLength = static_cast<NSUInteger>(selected.length);
    if (caret < before.length || selectionLength > static_cast<NSUInteger>(NSIntegerMax) - caret) {
        return @"Vị trí con trỏ không khớp";
    }

    const NSUInteger start = caret - before.length;
    if (TapClock::now() >= deadline) return @"Ô nhập phản hồi chậm";
    const NSRange word = NSMakeRange(start, before.length);
    NSString *rangeText = stringForRange(element, CFRangeMake(start, before.length + selectionLength));
    BOOL matches = rangeText != nil && rangeText.length == before.length + selectionLength &&
        [rangeText hasPrefix:before];
    if (!rangeText && TapClock::now() < deadline) {
        id value = attribute(element, kAXValueAttribute);
        NSString *text = [value isKindOfClass:NSAttributedString.class] ? [value string] : value;
        matches = [text isKindOfClass:NSString.class] && caret <= text.length &&
            selectionLength <= text.length - caret &&
            [[text substringWithRange:word] isEqualToString:before];
    }
    if (!matches) {
        return @"Không xác nhận được chữ trước con trỏ";
    }

    if (TapClock::now() >= deadline || IsSecureEventInputEnabled()) {
        return @"Không sửa chữ khi ô nhập phản hồi chậm hoặc được bảo vệ";
    }

    NSUInteger prefix = 0;
    while (prefix < before.length && prefix < after.length &&
           [before characterAtIndex:prefix] == [after characterAtIndex:prefix]) {
        ++prefix;
    }
    NSString *replacement = [after substringFromIndex:prefix];
    const CFRange target = CFRangeMake(start + prefix, before.length - prefix + selectionLength);

    // Prepare the replacement event before touching the user's selection.
    if (replacement.length == 0) {
        return @"Không có chữ thay thế";
    }
    CGEventRef keyDown = CGEventCreateKeyboardEvent(nullptr, kVK_ANSI_A, true);
    CGEventRef keyUp = CGEventCreateKeyboardEvent(nullptr, kVK_ANSI_A, false);
    if (keyDown == nullptr || keyUp == nullptr) {
        if (keyDown != nullptr) CFRelease(keyDown);
        if (keyUp != nullptr) CFRelease(keyUp);
        return @"Không tạo được sự kiện nhập chữ";
    }
    std::vector<UniChar> units(replacement.length);
    [replacement getCharacters:units.data()
                         range:NSMakeRange(0, replacement.length)];
    for (CGEventRef event : {keyDown, keyUp}) {
        CGEventSetIntegerValueField(event, kCGEventSourceUserData, kOwnEvent);
        CGEventSetFlags(event, 0);
        CGEventKeyboardSetUnicodeString(event, units.size(),
                                        units.data());
    }

    NSString *failure = nil;
    if (!selectRange(element, target)) {
        failure = @"Ô nhập không cho chọn vùng sửa";
    } else {
        CFRange actual{};
        if (!IsSecureEventInputEnabled() && selection(element, actual) &&
            actual.location == target.location && actual.length == target.length &&
            !IsSecureEventInputEnabled()) {
            // Send an ordinary text edit so search and address bars can rerun
            // their own completion against the changed query.
            CGEventTapPostEvent(proxy, keyDown);
            CGEventTapPostEvent(proxy, keyUp);
        } else {
            if (!IsSecureEventInputEnabled()) selectRange(element, selected);
            failure = @"Ô nhập chưa xác nhận vùng sửa";
        }
    }
    CFRelease(keyDown);
    CFRelease(keyUp);
    return failure;
}
}

@interface BackgroundInput : NSObject <NSApplicationDelegate>
- (CGEventRef)handleEvent:(CGEventRef)event type:(CGEventType)type proxy:(CGEventTapProxy)proxy;
@end

static CGEventRef intercept(CGEventTapProxy proxy, CGEventType type, CGEventRef event,
                            void *context) {
    @autoreleasepool {
        BackgroundInput *app = (__bridge BackgroundInput *)context;
        return [app handleEvent:event type:type proxy:proxy];
    }
}

@implementation BackgroundInput {
    Composition _composition;
    BOOL _vietnamese;
    AXUIElementRef _accessibility;
    id _wordOwner;
    BOOL _passThroughWord;
    CFMachPortRef _tap;
    CFRunLoopSourceRef _tapSource;
    NSTimer *_permissionTimer;
    NSStatusItem *_status;
    NSMenuItem *_permissionItem;
    NSMenuItem *_lastEdit;
    NSMenuItem *_startItem;
    SettingsWindow *_settings;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    _vietnamese = NO;
    _accessibility = AXUIElementCreateSystemWide();
    AXUIElementSetMessagingTimeout(_accessibility, kAXTimeout);

    _status = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    _status.button.title = @"EN…";
    _status.button.toolTip = @"Tkey · ⌥Z";
    NSMenu *menu = [[NSMenu alloc] init];
    _permissionItem = [menu addItemWithTitle:@"Mở cài đặt Trợ năng"
                                     action:@selector(openAccessibility:)
                              keyEquivalent:@""];
    _permissionItem.target = self;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *settings = [menu addItemWithTitle:@"Cài đặt…"
                                           action:@selector(openSettings:)
                                    keyEquivalent:@","];
    settings.target = self;
    NSMenuItem *quit = [menu addItemWithTitle:@"Thoát Tkey"
                                      action:@selector(terminate:)
                               keyEquivalent:@""];
    quit.target = NSApp;
    _lastEdit = [[NSMenuItem alloc] initWithTitle:@"Chưa có lần đổi dấu"
                                          action:nil keyEquivalent:@""];
    [menu insertItem:_lastEdit atIndex:0];
    _startItem = [[NSMenuItem alloc] initWithTitle:@"Bật lại nhận phím"
                                           action:@selector(resumeTap:) keyEquivalent:@""];
    _startItem.target = self;
    _startItem.hidden = YES;
    [menu insertItem:_startItem atIndex:1];
    _status.menu = menu;

    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{
        (__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES
    });
    [self startTap];
    if (_tap == nullptr) {
        _permissionTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self
                                                          selector:@selector(checkPermission:)
                                                          userInfo:nil repeats:YES];
    }
}

- (void)openSettings:(id)sender {
    if (_settings == nil) {
        _settings = [[SettingsWindow alloc] init];
    }
    [_settings showWindow:sender];
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)visible {
    [self openSettings:sender];
    return NO;
}

- (void)openAccessibility:(id)sender {
    NSURL *settings = [NSURL URLWithString:
        @"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    [NSWorkspace.sharedWorkspace openURL:settings];
}

- (void)checkPermission:(NSTimer *)timer {
    [self startTap];
    if (_tap != nullptr) {
        [_permissionTimer invalidate];
        _permissionTimer = nil;
    }
}

- (void)startTap {
    if (_tap != nullptr || !AXIsProcessTrusted()) {
        return;
    }
    const CGEventMask mask = CGEventMaskBit(kCGEventKeyDown) |
                             CGEventMaskBit(kCGEventLeftMouseDown) |
                             CGEventMaskBit(kCGEventRightMouseDown) |
                             CGEventMaskBit(kCGEventOtherMouseDown);
    _tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault,
                           mask, intercept, (__bridge void *)self);
    if (_tap == nullptr) {
        return;
    }
    _tapSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, _tap, 0);
    if (_tapSource == nullptr) {
        CFRelease(_tap);
        _tap = nullptr;
        return;
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), _tapSource, kCFRunLoopCommonModes);
    CGEventTapEnable(_tap, true);
    _status.button.title = @"EN";
    _permissionItem.hidden = YES;
}

- (void)resumeTap:(id)sender {
    if (_tap != nullptr && AXIsProcessTrusted()) {
        _vietnamese = NO;
        CGEventTapEnable(_tap, true);
        _startItem.hidden = YES;
        _status.button.title = @"EN";
    }
}

- (void)resetWord {
    _composition.reset();
    _wordOwner = nil;
    _passThroughWord = NO;
}

- (CGEventRef)handleEvent:(CGEventRef)event type:(CGEventType)type proxy:(CGEventTapProxy)proxy {
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        [self resetWord];
        _vietnamese = NO;
        _status.button.title = @"Tạm dừng";
        _lastEdit.title = @"macOS đã dừng nhận phím";
        _startItem.hidden = NO;
        return event;
    }
    if (type != kCGEventKeyDown) {
        [self resetWord];
        return event;
    }
    if (CGEventGetIntegerValueField(event, kCGEventSourceUserData) == kOwnEvent) {
        return event;
    }

    if (IsSecureEventInputEnabled()) {
        [self resetWord];
        return event;
    }
    const auto deadline = TapClock::now() + kReadBudget;
    const CGEventFlags flags = CGEventGetFlags(event);
    const auto keyCode = CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
    if (keyCode == kVK_ANSI_Z && (flags & kShortcutModifiers) == kCGEventFlagMaskAlternate) {
        if (!CGEventGetIntegerValueField(event, kCGKeyboardEventAutorepeat)) {
            [self resetWord];
            _vietnamese = !_vietnamese;
            _status.button.title = _vietnamese ? @"VI" : @"EN";
        }
        return nullptr;
    }

    if (!_vietnamese || (flags & kCommandFlags) != 0) {
        [self resetWord];
        return event;
    }

    UniChar keys[2]{};
    UniCharCount length = 0;
    CGEventKeyboardGetUnicodeString(event, 2, &length, keys);
    if (length != 1 || !isLetter(keys[0])) {
        [self resetWord];
        return event;
    }

    if (_passThroughWord) return event;
    const UniChar key = keys[0];
    const std::string before = _composition.text();
    _composition.type(static_cast<char>(key), (flags & kCGEventFlagMaskShift) != 0,
                      (flags & kCGEventFlagMaskAlphaShift) != 0);
    const std::string &after = _composition.text();
    const bool plain = after == before + static_cast<char>(key);
    if (plain && _wordOwner != nil) {
        return event;
    }

    id focused = focusedElement(_accessibility);
    if (!isElement(focused)) {
        _lastEdit.title = @"Không đọc được ô đang nhập";
        [self resetWord];
        _passThroughWord = YES;
        return event;
    }
    AXUIElementRef field = (__bridge AXUIElementRef)focused;
    if (_wordOwner != nil && !CFEqual((__bridge CFTypeRef)_wordOwner, field)) {
        _lastEdit.title = @"Ô nhập đã đổi khi đang gõ";
        [self resetWord];
        _passThroughWord = YES;
        return event;
    }
    if (_wordOwner == nil) {
        CFTypeRef rawSubrole = nullptr;
        const AXError subroleStatus = TapClock::now() < deadline
            ? AXUIElementCopyAttributeValue(field, kAXSubroleAttribute, &rawSubrole) : kAXErrorCannotComplete;
        id subrole = CFBridgingRelease(rawSubrole);
        if ((subroleStatus != kAXErrorSuccess && subroleStatus != kAXErrorNoValue &&
             subroleStatus != kAXErrorAttributeUnsupported) ||
            [subrole isEqual:(__bridge NSString *)kAXSecureTextFieldSubrole]) {
            [self resetWord];
            _passThroughWord = YES;
            return event;
        }
        _wordOwner = focused;
    }

    if (plain) {
        return event;
    }
    // A posted edit is not a confirmed one. If the next edit sees the old
    // selection/text, leave the original key alone and do not retry blindly.
    NSString *failure = replaceWord(field, wordString(before), wordString(after), proxy, deadline);
    _lastEdit.title = failure ?: @"Đã gửi chữ thay thế";
    if (failure == nil) {
        return nullptr;
    }
    [self resetWord];
    _passThroughWord = YES;
    return event;
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [_permissionTimer invalidate];
    if (_tapSource != nullptr) {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), _tapSource, kCFRunLoopCommonModes);
        CFRelease(_tapSource);
    }
    if (_tap != nullptr) {
        CFMachPortInvalidate(_tap);
        CFRelease(_tap);
    }
    if (_accessibility != nullptr) {
        CFRelease(_accessibility);
    }
}
@end

int main() {
    @autoreleasepool {
        NSApplication *application = NSApplication.sharedApplication;
        BackgroundInput *delegate __attribute__((objc_precise_lifetime)) = [[BackgroundInput alloc] init];
        application.delegate = delegate;
        [application run];
    }
    return 0;
}

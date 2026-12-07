#import "InputPreferences.h"

#import <Carbon/Carbon.h>

namespace {
struct ToggleShortcut {
    unsigned short keyCode;
    NSEventModifierFlags modifiers;
};

NSString *const inputMethodKey = @"TypingMethod";
NSString *const shortcutKey = @"LanguageToggleShortcut";
constexpr NSEventModifierFlags shortcutModifiers =
    NSEventModifierFlagControl | NSEventModifierFlagOption |
    NSEventModifierFlagShift | NSEventModifierFlagCommand;
constexpr ToggleShortcut defaultShortcut{kVK_ANSI_Z, NSEventModifierFlagOption};

UkInputMethod inputMethod = UkTelex;
ToggleShortcut shortcut = defaultShortcut;

NSString *keyLabel(unsigned short keyCode) {
    static const unsigned short letters[] = {
        kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F,
        kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L,
        kVK_ANSI_M, kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R,
        kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U, kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X,
        kVK_ANSI_Y, kVK_ANSI_Z
    };
    for (NSUInteger i = 0; i < sizeof(letters) / sizeof(*letters); ++i) {
        if (letters[i] == keyCode) return [NSString stringWithFormat:@"%c", static_cast<int>('A' + i)];
    }

    static const unsigned short digits[] = {
        kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4,
        kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9
    };
    for (NSUInteger i = 0; i < sizeof(digits) / sizeof(*digits); ++i) {
        if (digits[i] == keyCode) return [NSString stringWithFormat:@"%lu", static_cast<unsigned long>(i)];
    }
    return keyCode == kVK_Space ? @"Space" : nil;
}

bool validShortcut(ToggleShortcut value) {
    return (value.modifiers & (NSEventModifierFlagControl | NSEventModifierFlagOption)) &&
           !(value.modifiers & ~shortcutModifiers) && keyLabel(value.keyCode) != nil;
}

NSString *shortcutLabel(ToggleShortcut value) {
    NSMutableString *label = [NSMutableString string];
    if (value.modifiers & NSEventModifierFlagControl) [label appendString:@"⌃"];
    if (value.modifiers & NSEventModifierFlagOption) [label appendString:@"⌥"];
    if (value.modifiers & NSEventModifierFlagShift) [label appendString:@"⇧"];
    if (value.modifiers & NSEventModifierFlagCommand) [label appendString:@"⌘"];
    [label appendString:keyLabel(value.keyCode)];
    return label;
}
}

void loadInputPreferences(NSUserDefaults *defaults) {
    inputMethod = [[defaults stringForKey:inputMethodKey] isEqual:@"vni"] ? UkVni : UkTelex;
    shortcut = defaultShortcut;
    NSDictionary *saved = [defaults dictionaryForKey:shortcutKey];
    NSNumber *keyCode = saved[@"keyCode"];
    NSNumber *modifiers = saved[@"modifiers"];
    if (![keyCode isKindOfClass:NSNumber.class] || ![modifiers isKindOfClass:NSNumber.class] ||
        keyCode.unsignedIntegerValue > UINT16_MAX) {
        return;
    }
    ToggleShortcut candidate{keyCode.unsignedShortValue, modifiers.unsignedIntegerValue};
    if (validShortcut(candidate)) shortcut = candidate;
}

UkInputMethod preferredInputMethod() {
    return inputMethod;
}

bool toggleShortcutMatches(NSEvent *event) {
    return event.keyCode == shortcut.keyCode &&
           (event.modifierFlags & shortcutModifiers) == shortcut.modifiers;
}

NSString *toggleShortcutLabel() {
    return shortcutLabel(shortcut);
}

@implementation InputPreferencesMenu {
    NSMenuItem *_telex;
    NSMenuItem *_vni;
    NSMenuItem *_shortcut;
    void (^_onChange)(void);
}

- (instancetype)initWithMenu:(NSMenu *)menu onChange:(void (^)(void))onChange {
    self = [super init];
    if (!self) return nil;
    _onChange = [onChange copy];

    NSMenu *methods = [[NSMenu alloc] initWithTitle:@"Kiểu gõ"];
    _telex = [methods addItemWithTitle:@"Telex" action:@selector(selectMethod:) keyEquivalent:@""];
    _vni = [methods addItemWithTitle:@"VNI Windows" action:@selector(selectMethod:) keyEquivalent:@""];
    _telex.target = _vni.target = self;
    [menu insertItemWithTitle:@"Kiểu gõ" action:nil keyEquivalent:@"" atIndex:0].submenu = methods;

    NSMenu *shortcuts = [[NSMenu alloc] initWithTitle:@"Phím tắt chuyển Việt/Anh"];
    [shortcuts addItemWithTitle:@"Đổi phím tắt…" action:@selector(recordShortcut:)
                 keyEquivalent:@""].target = self;
    [shortcuts addItemWithTitle:@"Dùng lại ⌥Z" action:@selector(resetShortcut:)
                 keyEquivalent:@""].target = self;
    _shortcut = [menu insertItemWithTitle:@"" action:nil keyEquivalent:@"" atIndex:1];
    _shortcut.submenu = shortcuts;
    [menu insertItem:NSMenuItem.separatorItem atIndex:2];
    [self refreshMenu];
    return self;
}

- (void)refreshMenu {
    _telex.state = inputMethod == UkTelex ? NSControlStateValueOn : NSControlStateValueOff;
    _vni.state = inputMethod == UkVni ? NSControlStateValueOn : NSControlStateValueOff;
    _shortcut.title = [NSString stringWithFormat:@"Phím tắt chuyển Việt/Anh (%@)", toggleShortcutLabel()];
}

- (void)selectMethod:(NSMenuItem *)item {
    inputMethod = item == _vni ? UkVni : UkTelex;
    [NSUserDefaults.standardUserDefaults setObject:inputMethod == UkVni ? @"vni" : @"telex"
                                           forKey:inputMethodKey];
    [self refreshMenu];
    if (_onChange) _onChange();
}

- (void)saveShortcut:(ToggleShortcut)value {
    shortcut = value;
    [NSUserDefaults.standardUserDefaults setObject:@{@"keyCode": @(value.keyCode),
                                                      @"modifiers": @(value.modifiers)}
                                           forKey:shortcutKey];
    [self refreshMenu];
    if (_onChange) _onChange();
}

- (void)resetShortcut:(id)sender {
    [self saveShortcut:defaultShortcut];
}

- (void)recordShortcut:(id)sender {
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"Đổi phím tắt chuyển Việt/Anh";
    alert.informativeText = @"Giữ Option hoặc Control, rồi bấm một chữ cái, số hoặc Space. Một số tổ hợp được macOS hoặc app khác dành sẵn.";
    NSButton *save = [alert addButtonWithTitle:@"Lưu"];
    [alert addButtonWithTitle:@"Hủy"];
    save.enabled = NO;

    NSTextField *display = [NSTextField labelWithString:toggleShortcutLabel()];
    display.frame = NSMakeRect(0, 0, 260, 24);
    display.font = [NSFont monospacedSystemFontOfSize:17 weight:NSFontWeightMedium];
    alert.accessoryView = display;

    __block ToggleShortcut pending = shortcut;
    NSWindow *window = alert.window;
    window.level = NSFloatingWindowLevel;
    id monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown
        handler:^NSEvent *(NSEvent *event) {
            if (event.window != window || event.isARepeat) return event;
            const auto flags = event.modifierFlags & shortcutModifiers;
            if (!flags) return event;
            ToggleShortcut candidate{event.keyCode, flags};
            if (!validShortcut(candidate)) return event;
            pending = candidate;
            display.stringValue = shortcutLabel(candidate);
            save.enabled = YES;
            return nil;
        }];
    if (@available(macOS 14.0, *)) {
        [NSApp activate];
    } else {
        [NSApp activateIgnoringOtherApps:YES];
    }
    NSModalResponse response = [alert runModal];
    [NSEvent removeMonitor:monitor];
    if (response == NSAlertFirstButtonReturn && save.enabled) {
        [self saveShortcut:pending];
    }
}

@end

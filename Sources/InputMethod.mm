#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <InputMethodKit/InputMethodKit.h>

#include "Composition.hpp"
#import "InputPreferences.h"
#import "UpdateController.h"

@interface VietnameseInputController : IMKInputController
- (void)toggleModeForClient:(id)sender;
@end

namespace {
bool vietnamese = true;
NSStatusItem *modeIndicator = nil;
NSMenuItem *modeToggleItem = nil;
__weak VietnameseInputController *activeController = nil;
int inputSourceObserver;
char runningApplicationsObserver;

bool currentSourceIsTkey() {
    TISInputSourceRef source = TISCopyCurrentKeyboardInputSource();
    if (!source) {
        return false;
    }

    NSBundle *bundle = NSBundle.mainBundle;
    NSString *selectedBundle = (__bridge NSString *)TISGetInputSourceProperty(source, kTISPropertyBundleID);
    NSString *selectedID = (__bridge NSString *)TISGetInputSourceProperty(source, kTISPropertyInputSourceID);
    const bool active = [selectedBundle isEqualToString:bundle.bundleIdentifier] ||
        [selectedID isEqualToString:[bundle objectForInfoDictionaryKey:@"TISInputSourceID"]];
    CFRelease(source);
    return active;
}

void quitLegacyTkeyIfSelected() {
    NSArray<NSRunningApplication *> *legacy =
        [NSRunningApplication runningApplicationsWithBundleIdentifier:@"org.tkey.inputmethod"];
    if (legacy.count && currentSourceIsTkey()) {
        for (NSRunningApplication *app in legacy) {
            [app terminate];
        }
    }
}

void refreshModeIndicator() {
    if (!modeIndicator) {
        return;
    }

    NSStatusBarButton *button = modeIndicator.button;
    button.title = vietnamese ? @"VI" : @"EN";
    button.toolTip = [NSString stringWithFormat:@"Tkey · %@ (%@)",
                      vietnamese ? @"Tiếng Việt" : @"Tiếng Anh", toggleShortcutLabel()];
    button.accessibilityLabel = button.toolTip;
    modeToggleItem.title = vietnamese ? @"Chuyển sang tiếng Anh (EN)" : @"Chuyển sang tiếng Việt (VI)";
    modeIndicator.visible = activeController != nil || currentSourceIsTkey();
}

void toggleLanguageMode() {
    vietnamese = !vietnamese;
    refreshModeIndicator();
}

void scheduleModeIndicatorRefresh() {
    // InputMethodKit can activate a client before Carbon publishes the selected source.
    dispatch_async(dispatch_get_main_queue(), ^{ refreshModeIndicator(); });
}

void inputSourceChanged(CFNotificationCenterRef, void *, CFStringRef, const void *, CFDictionaryRef) {
    dispatch_async(dispatch_get_main_queue(), ^{
        refreshModeIndicator();
        quitLegacyTkeyIfSelected();
    });
}

bool isSpotlightClient(NSString *bundleID) {
    // Spotlight uses the Campo text-input client on newer macOS versions.
    return [bundleID isEqualToString:@"com.apple.Spotlight"] ||
           [bundleID isEqualToString:@"com.apple.campo"];
}

NSString *literalBracketForTelexKey(NSEvent *event, unichar character) {
    // Some keyboard layouts expose Telex horn letters on these physical keys.
    if (character != u'ơ' && character != u'Ơ' && character != u'ư' && character != u'Ư') {
        return nil;
    }
    const bool shifted = (event.modifierFlags & NSEventModifierFlagShift) != 0;
    if (event.keyCode == kVK_ANSI_LeftBracket) return shifted ? @"{" : @"[";
    if (event.keyCode == kVK_ANSI_RightBracket) return shifted ? @"}" : @"]";
    return nil;
}

bool isBrowserClient(NSString *bundleID) {
    return [bundleID isEqualToString:@"com.apple.Safari"] ||
           [bundleID isEqualToString:@"com.google.Chrome"];
}

constexpr NSTimeInterval toneCorrectionInterval = 2.0;
struct ToneCorrection {
    unichar deleted;
    NSUInteger originalTone;
    NSTimeInterval time;
    bool stopCoda;
};

NSUInteger toneForKey(UkInputMethod method, unichar key) {
    NSString *keys = method == UkVni ? @"12345" : @"sfrxj";
    NSString *character = [[NSString stringWithCharacters:&key length:1] lowercaseString];
    const NSUInteger index = [keys rangeOfString:character options:NSLiteralSearch].location;
    return index == NSNotFound ? 0 : index + 1;
}

NSUInteger toneOfWord(NSString *word) {
    NSString *decomposed = word.decomposedStringWithCanonicalMapping;
    NSString *tones = @"\u0301\u0300\u0309\u0303\u0323";
    for (NSUInteger index = 0; index < tones.length; ++index) {
        NSString *mark = [tones substringWithRange:NSMakeRange(index, 1)];
        if ([decomposed rangeOfString:mark options:NSLiteralSearch].location != NSNotFound) {
            return index + 1;
        }
    }
    return 0;
}

bool validSelection(NSRange selection) {
    return selection.location < NSNotFound &&
           selection.length <= NSIntegerMax - selection.location;
}

NSString *displayText(const Composition &composition) {
    return [[NSString alloc] initWithBytes:composition.text().data()
                                   length:composition.text().size()
                                 encoding:NSUTF8StringEncoding];
}
}

@interface LegacyTkeyObserver : NSObject
@end

@implementation LegacyTkeyObserver
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
                       change:(NSDictionary *)change context:(void *)context {
    if (context == &runningApplicationsObserver) {
        dispatch_async(dispatch_get_main_queue(), ^{ quitLegacyTkeyIfSelected(); });
        return;
    }
    [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
}
@end

@interface TkeyMenuActions : NSObject
- (instancetype)initWithMenu:(NSMenu *)menu;
- (void)quitTkey:(id)sender;
@end

@implementation TkeyMenuActions
- (instancetype)initWithMenu:(NSMenu *)menu {
    self = [super init];
    if (!self) return nil;
    modeToggleItem = [menu insertItemWithTitle:@"" action:@selector(toggleMode:)
                                keyEquivalent:@"" atIndex:0];
    modeToggleItem.target = self;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *quit = [menu addItemWithTitle:@"Thoát Tkey" action:@selector(quitTkey:)
                               keyEquivalent:@""];
    quit.target = self;
    refreshModeIndicator();
    return self;
}

- (void)toggleMode:(id)sender {
    VietnameseInputController *controller = activeController;
    if (controller) {
        [controller toggleModeForClient:controller.client];
    } else {
        toggleLanguageMode();
    }
}

- (void)quitTkey:(id)sender {
    if (currentSourceIsTkey()) {
        TISInputSourceRef layout = TISCopyCurrentASCIICapableKeyboardLayoutInputSource();
        const OSStatus result = layout ? TISSelectInputSource(layout) : paramErr;
        if (layout) {
            CFRelease(layout);
        }
        if (result != noErr) {
            NSAlert *alert = [[NSAlert alloc] init];
            alert.messageText = @"Chưa thoát được Tkey";
            alert.informativeText = @"Hãy chọn ABC hoặc một bố cục bàn phím khác trong menu nguồn nhập của macOS.";
            [alert addButtonWithTitle:@"Đóng"];
            [alert runModal];
            return;
        }
    }
    [NSApp terminate:sender];
}
@end

@implementation VietnameseInputController {
    Composition _composition;
    UkInputMethod _appliedMethod;
    NSUInteger _committedWordEnd;
    BOOL _usesMarkedText;
    NSString *_previousCommittedEditText;
    NSRange _previousCommittedEditRange;
    ToneCorrection _toneCorrection;
}

- (void)discardComposition {
    _toneCorrection = {};
    _composition.reset();
    _committedWordEnd = 0;
    _usesMarkedText = NO;
    _previousCommittedEditText = nil;
    _previousCommittedEditRange = NSMakeRange(NSNotFound, 0);
}

- (id)composedString:(id)sender {
    return displayText(_composition);
}

- (void)commitComposition:(id)sender {
    _toneCorrection = {};
    _previousCommittedEditText = nil;
    if (_composition.text().empty()) {
        return;
    }
    if (_usesMarkedText) {
        id<IMKTextInput> client = sender;
        NSString *text = displayText(_composition);
        [self discardComposition];
        [client insertText:text replacementRange:NSMakeRange(NSNotFound, 0)];
    } else {
        _composition.reset();
    }
}

- (BOOL)isVniDigit:(unichar)key {
    return _appliedMethod == UkVni && key >= '0' && key <= '9';
}

- (void)typeKey:(unichar)letter event:(NSEvent *)event {
    const auto correction = _toneCorrection;
    _toneCorrection = {};
    if (correction.deleted && !event.isARepeat &&
        event.timestamp >= correction.time && event.timestamp - correction.time <= toneCorrectionInterval) {
        const NSUInteger tone = toneForKey(_appliedMethod, letter);
        if (tone && tone != correction.originalTone && (!correction.stopCoda || tone == 1 || tone == 5)) {
            const char deleted = static_cast<char>(correction.deleted);
            _composition.type(deleted, deleted >= 'A' && deleted <= 'Z', false);
        }
    }

    const auto modifiers = event.modifierFlags;
    _composition.type(static_cast<char>(letter),
                      (modifiers & NSEventModifierFlagShift) != 0,
                      (modifiers & NSEventModifierFlagCapsLock) != 0);
}

- (void)backspaceWord:(NSString *)before event:(NSEvent *)event {
    const unichar last = [before characterAtIndex:before.length - 1];
    NSString *endingConsonants = @"cmnptghCMNPTGH";
    const NSUInteger tone = !event.isARepeat &&
        [endingConsonants rangeOfString:[before substringFromIndex:before.length - 1]
                               options:NSLiteralSearch].location != NSNotFound
        ? toneOfWord(before) : 0;
    _toneCorrection = {};
    if (tone) {
        NSString *word = before.lowercaseString;
        const bool stopCoda = [word hasSuffix:@"c"] || [word hasSuffix:@"ch"] ||
                              [word hasSuffix:@"p"] || [word hasSuffix:@"t"];
        _toneCorrection = {last, tone, event.timestamp, stopCoda};
    }
    _composition.backspace();
}

- (BOOL)handleMarkedKey:(unichar)letter backspace:(BOOL)backspace
                     event:(NSEvent *)event client:(id<IMKTextInput>)client {
    if (backspace) {
        if (_composition.text().empty()) {
            return NO;
        }
        [self backspaceWord:displayText(_composition) event:event];
        if (_composition.text().empty()) {
            _toneCorrection = {};
            [client insertText:@"" replacementRange:NSMakeRange(NSNotFound, 0)];
            return YES;
        }
    } else {
        const BOOL vniDigit = [self isVniDigit:letter];
        NSString *before = vniDigit ? displayText(_composition) : nil;
        [self typeKey:letter event:event];
        if (vniDigit && [displayText(_composition) isEqualToString:
                         [before stringByAppendingString:event.characters]]) {
            [self commitComposition:client];
            _usesMarkedText = NO;
            return YES;
        }
    }
    [self updateComposition];
    return YES;
}

- (BOOL)handleCommittedKey:(unichar)letter backspace:(BOOL)backspace
                        event:(NSEvent *)event client:(id<IMKTextInput>)client {
    NSString *bundleID = client.bundleIdentifier;
    const BOOL spotlight = isSpotlightClient(bundleID);
    const BOOL directOnly = spotlight || isBrowserClient(bundleID);
    const NSRange selection = [client selectedRange];
    NSString *before = displayText(_composition);
    NSString *verifiedPrefix = nil;
    if (!validSelection(selection)) {
        // An empty browser field may report its first range only after a native
        // key. Keep a provisional literal prefix without changing the field.
        if (directOnly && !spotlight && !backspace && ![self isVniDigit:letter] &&
            (!before.length || _committedWordEnd == NSNotFound)) {
            [self typeKey:letter event:event];
            if ([displayText(_composition) isEqualToString:
                    [before stringByAppendingString:event.characters]]) {
                _committedWordEnd = NSNotFound;
                return NO;
            }
        }
        [self discardComposition];
        if (directOnly) {
            return NO;
        }
        _usesMarkedText = YES;
        if (before.length) {
            return NO;
        }
        return [self handleMarkedKey:letter backspace:backspace event:event client:client];
    }
    if (before.length && _committedWordEnd == NSNotFound && selection.location >= before.length) {
        const NSRange prefix = NSMakeRange(selection.location - before.length, before.length);
        NSString *actual = [client attributedSubstringFromRange:prefix].string;
        if ([actual isEqualToString:before]) {
            verifiedPrefix = actual;
            _committedWordEnd = selection.location;
        }
    }
    if (before.length && (selection.location != _committedWordEnd ||
        selection.location < before.length || (selection.length && !directOnly))) {
        _toneCorrection = {};
        _previousCommittedEditText = nil;
        _composition.reset();
        before = @"";
    }
    if (!before.length && [self isVniDigit:letter]) {
        return NO;
    }
    if (!before.length && !backspace && !directOnly && selection.location == 0 && !selection.length &&
        ![client attributedSubstringFromRange:selection]) {
        // Some chat clients report a caret at zero but cannot expose its text
        // range. Start composing before the first letter goes to the client.
        _usesMarkedText = YES;
        return [self handleMarkedKey:letter backspace:NO event:event client:client];
    }
    if (backspace) {
        if (!before.length || selection.length) {
            [self discardComposition];
            return NO;
        }
        [self backspaceWord:before event:event];
    } else {
        // Keep an initial W literal so app names such as Word remain searchable.
        // The full Telex sequence "uw" can still produce "ư".
        if (spotlight && !before.length && (letter == 'w' || letter == 'W')) {
            return NO;
        }
        [self typeKey:letter event:event];
    }

    NSString *after = displayText(_composition);
    const NSUInteger start = selection.location - before.length;
    _committedWordEnd = start + after.length;
    NSString *nativeText = backspace ? [before substringToIndex:before.length - 1]
                                    : [before stringByAppendingString:event.characters];
    if ([after isEqualToString:nativeText]) {
        // Ordinary keys keep the client's own editing and suggestion behavior.
        _previousCommittedEditText = nil;
        if ([self isVniDigit:letter]) {
            [self discardComposition];
        }
        return NO;
    }

    NSRange wordRange = NSMakeRange(start, before.length);
    NSString *actual = before.length ? (verifiedPrefix ?: [client attributedSubstringFromRange:wordRange].string) : @"";
    // A client can still return the exact pre-edit text after a committed edit.
    // Accept that readback only for the same range on the immediately following key.
    const BOOL previousReadback = (!selection.length || spotlight) && _previousCommittedEditText != nil &&
        NSEqualRanges(wordRange, _previousCommittedEditRange) &&
        [actual isEqualToString:_previousCommittedEditText];
    if (before.length && ![actual isEqualToString:before] && !previousReadback) {
        // A committed word belongs to the client. Never reinsert it as marked text.
        [self discardComposition];
        _usesMarkedText = !directOnly;
        return NO;
    }
    // A browser can select the rest of its suggestion just after our word.
    // The verified prefix and the actual selection form a single replacement.
    const NSRange replacement = NSMakeRange(start, before.length + selection.length);
    _previousCommittedEditText = actual;
    _previousCommittedEditRange = wordRange;
    [client insertText:after replacementRange:replacement];
    return YES;
}

- (void)toggleModeForClient:(id)sender {
    [self commitComposition:sender];
    [self discardComposition];
    toggleLanguageMode();
}

- (void)activateServer:(id)sender {
    [super activateServer:sender];
    activeController = self;
    refreshModeIndicator();
}

- (void)deactivateServer:(id)sender {
    [self commitComposition:sender];
    _usesMarkedText = NO;
    if (activeController == self) {
        activeController = nil;
    }
    [super deactivateServer:sender];
    scheduleModeIndicatorRefresh();
}

- (BOOL)handleEvent:(NSEvent *)event client:(id)sender {
    // macOS routes IMK events to this client even when a different app has secure input active.
    if (event.type != NSEventTypeKeyDown) {
        return NO;
    }

    const auto modifiers = event.modifierFlags;
    if (toggleShortcutMatches(event)) {
        if (!event.isARepeat) {
            activeController = self;
            [self toggleModeForClient:sender];
        }
        return YES;
    }

    if (!vietnamese) {
        return NO;
    }

    const auto commandModifiers =
        NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption;
    if ((modifiers & commandModifiers) != 0) {
        [self commitComposition:sender];
        return NO;
    }

    const auto method = preferredInputMethod();
    if (_appliedMethod != method) {
        [self commitComposition:sender];
        [self discardComposition];
        _composition.setInputMethod(method);
        _appliedMethod = method;
    }

    id<IMKTextInput> client = sender;
    NSString *characters = event.characters;
    const unichar key = characters.length == 1 ? [characters characterAtIndex:0] : 0;
    if (NSString *bracket = literalBracketForTelexKey(event, key)) {
        [self commitComposition:client];
        [client insertText:bracket replacementRange:NSMakeRange(NSNotFound, 0)];
        return YES;
    }
    const BOOL letter = (key >= 'a' && key <= 'z') || (key >= 'A' && key <= 'Z');
    const BOOL backspace = event.keyCode == kVK_Delete;
    if (letter || ((backspace || [self isVniDigit:key]) && !_composition.text().empty())) {
        if (_usesMarkedText) {
            return [self handleMarkedKey:key backspace:backspace event:event client:client];
        }
        return [self handleCommittedKey:key backspace:backspace event:event client:client];
    }

    // Navigation, suggestion selection and punctuation stay with the client.
    [self commitComposition:sender];
    return NO;
}

@end

int main() {
    @autoreleasepool {
        NSApplication *application = [NSApplication sharedApplication];
        loadInputPreferences(NSUserDefaults.standardUserDefaults);
        NSBundle *bundle = NSBundle.mainBundle;
        NSString *connection = [bundle objectForInfoDictionaryKey:@"InputMethodConnectionName"];
        IMKServer *server __attribute__((objc_precise_lifetime)) =
            [[IMKServer alloc] initWithName:connection bundleIdentifier:bundle.bundleIdentifier];
        if (server == nil) {
            return 1;
        }
        modeIndicator = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
        UpdateController *updates __attribute__((objc_precise_lifetime)) =
            [[UpdateController alloc] initWithStatusItem:modeIndicator];
        InputPreferencesMenu *preferences __attribute__((objc_precise_lifetime)) =
            [[InputPreferencesMenu alloc] initWithMenu:modeIndicator.menu onChange:^{
                refreshModeIndicator();
            }];
        TkeyMenuActions *menuActions __attribute__((objc_precise_lifetime)) =
            [[TkeyMenuActions alloc] initWithMenu:modeIndicator.menu];
        CFNotificationCenterRef notifications = CFNotificationCenterGetDistributedCenter();
        CFNotificationCenterAddObserver(notifications, &inputSourceObserver, inputSourceChanged,
                                        kTISNotifySelectedKeyboardInputSourceChanged, nullptr,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
        // The legacy app is an LSUIElement agent, so workspace launch notifications omit it.
        NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
        LegacyTkeyObserver *legacyObserver = [[LegacyTkeyObserver alloc] init];
        [workspace addObserver:legacyObserver forKeyPath:@"runningApplications"
                       options:NSKeyValueObservingOptionInitial context:&runningApplicationsObserver];
        refreshModeIndicator();
        [application run];
        [workspace removeObserver:legacyObserver forKeyPath:@"runningApplications"
                          context:&runningApplicationsObserver];
        CFNotificationCenterRemoveObserver(notifications, &inputSourceObserver,
                                           kTISNotifySelectedKeyboardInputSourceChanged, nullptr);
        [NSStatusBar.systemStatusBar removeStatusItem:modeIndicator];
        modeIndicator = nil;
        modeToggleItem = nil;
        (void)updates;
        (void)preferences;
        (void)menuActions;
    }
    return 0;
}

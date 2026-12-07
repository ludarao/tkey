#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <InputMethodKit/InputMethodKit.h>

#include "Composition.hpp"
#import "InputPreferences.h"
#import "UpdateController.h"

namespace {
bool vietnamese = true;
NSStatusItem *modeIndicator = nil;
int inputSourceObserver;

void refreshModeIndicator() {
    if (!modeIndicator) {
        return;
    }

    TISInputSourceRef source = TISCopyCurrentKeyboardInputSource();
    NSBundle *bundle = NSBundle.mainBundle;
    BOOL active = NO;
    if (source) {
        NSString *selectedBundle = (__bridge NSString *)TISGetInputSourceProperty(source, kTISPropertyBundleID);
        NSString *selectedID = (__bridge NSString *)TISGetInputSourceProperty(source, kTISPropertyInputSourceID);
        active = [selectedBundle isEqualToString:bundle.bundleIdentifier] ||
                 [selectedID isEqualToString:[bundle objectForInfoDictionaryKey:@"TISInputSourceID"]];
        CFRelease(source);
    }

    NSStatusBarButton *button = modeIndicator.button;
    button.title = vietnamese ? @"VI" : @"EN";
    button.toolTip = [NSString stringWithFormat:@"Tkey · %@ (%@)",
                      vietnamese ? @"Tiếng Việt" : @"Tiếng Anh", toggleShortcutLabel()];
    button.accessibilityLabel = button.toolTip;
    modeIndicator.visible = active;
}

void scheduleModeIndicatorRefresh() {
    // InputMethodKit can activate a client before Carbon publishes the selected source.
    dispatch_async(dispatch_get_main_queue(), ^{ refreshModeIndicator(); });
}

void inputSourceChanged(CFNotificationCenterRef, void *, CFStringRef, const void *, CFDictionaryRef) {
    scheduleModeIndicatorRefresh();
}

bool isSpotlightClient(id<IMKTextInput> client) {
    NSString *bundleID = client.bundleIdentifier;
    // Spotlight uses the Campo text-input client on newer macOS versions.
    return [bundleID isEqualToString:@"com.apple.Spotlight"] ||
           [bundleID isEqualToString:@"com.apple.campo"];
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

@interface VietnameseInputController : IMKInputController
@end

@implementation VietnameseInputController {
    Composition _composition;
    UkInputMethod _appliedMethod;
    NSUInteger _committedWordEnd;
    BOOL _usesMarkedText;
    NSString *_previousCommittedEditText;
    NSRange _previousCommittedEditRange;
}

- (void)discardComposition {
    _composition.reset();
    _committedWordEnd = 0;
    _usesMarkedText = NO;
    _previousCommittedEditText = nil;
    _previousCommittedEditRange = NSMakeRange(NSNotFound, 0);
}

- (BOOL)bypassSecureInput {
    if (!IsSecureEventInputEnabled()) {
        return NO;
    }
    [self discardComposition];
    return YES;
}

- (id)composedString:(id)sender {
    return [self bypassSecureInput] ? @"" : displayText(_composition);
}

- (void)commitComposition:(id)sender {
    if ([self bypassSecureInput]) {
        return;
    }
    _previousCommittedEditText = nil;
    if (_composition.text().empty()) {
        return;
    }
    if (_usesMarkedText) {
        id<IMKTextInput> client = sender;
        NSString *text = displayText(_composition);
        _composition.reset();
        [client insertText:text replacementRange:NSMakeRange(NSNotFound, 0)];
    } else {
        _composition.reset();
    }
}

- (BOOL)isVniDigit:(unichar)key {
    return _appliedMethod == UkVni && key >= '0' && key <= '9';
}

- (void)typeKey:(unichar)letter modifiers:(NSEventModifierFlags)modifiers {
    _composition.type(static_cast<char>(letter),
                      (modifiers & NSEventModifierFlagShift) != 0,
                      (modifiers & NSEventModifierFlagCapsLock) != 0);
}

- (BOOL)handleMarkedKey:(unichar)letter backspace:(BOOL)backspace
                     event:(NSEvent *)event client:(id<IMKTextInput>)client {
    if (backspace) {
        if (_composition.text().empty()) {
            return NO;
        }
        _composition.backspace();
        if (_composition.text().empty()) {
            [client insertText:@"" replacementRange:NSMakeRange(NSNotFound, 0)];
            return YES;
        }
    } else {
        const BOOL vniDigit = [self isVniDigit:letter];
        NSString *before = vniDigit ? displayText(_composition) : nil;
        [self typeKey:letter modifiers:event.modifierFlags];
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
    const NSRange selection = [client selectedRange];
    NSString *before = displayText(_composition);
    if (!validSelection(selection)) {
        _previousCommittedEditText = nil;
        _composition.reset();
        _usesMarkedText = YES;
        if (before.length) {
            return NO;
        }
        return [self handleMarkedKey:letter backspace:backspace event:event client:client];
    }
    const BOOL spotlight = isSpotlightClient(client);
    if (before.length && (selection.location != _committedWordEnd ||
        selection.location < before.length || (selection.length && !spotlight))) {
        _previousCommittedEditText = nil;
        _composition.reset();
        before = @"";
    }
    if (!before.length && [self isVniDigit:letter]) {
        return NO;
    }
    if (backspace) {
        if (!before.length || selection.length) {
            _previousCommittedEditText = nil;
            _composition.reset();
            return NO;
        }
        _composition.backspace();
    } else {
        // Keep an initial W literal so app names such as Word remain searchable.
        // The full Telex sequence "uw" can still produce "ư".
        if (spotlight && !before.length && (letter == 'w' || letter == 'W')) {
            return NO;
        }
        [self typeKey:letter modifiers:event.modifierFlags];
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
    NSString *actual = before.length ? [client attributedSubstringFromRange:wordRange].string : @"";
    // A client can still return the exact pre-edit text after a committed edit.
    // Accept that readback only for the same range on the immediately following key.
    const BOOL previousReadback = _previousCommittedEditText != nil &&
        NSEqualRanges(wordRange, _previousCommittedEditRange) &&
        [actual isEqualToString:_previousCommittedEditText];
    if (before.length && ![actual isEqualToString:before] && !previousReadback) {
        // A committed word belongs to the client. Never reinsert it as marked text.
        _previousCommittedEditText = nil;
        _composition.reset();
        _usesMarkedText = !spotlight;
        return NO;
    }
    const NSRange replacement = NSMakeRange(start, before.length + selection.length);
    _previousCommittedEditText = actual;
    _previousCommittedEditRange = wordRange;
    [client insertText:after replacementRange:replacement];
    return YES;
}

- (void)activateServer:(id)sender {
    [super activateServer:sender];
    scheduleModeIndicatorRefresh();
}

- (void)deactivateServer:(id)sender {
    [self commitComposition:sender];
    _usesMarkedText = NO;
    [super deactivateServer:sender];
    scheduleModeIndicatorRefresh();
}

- (BOOL)handleEvent:(NSEvent *)event client:(id)sender {
    if ([self bypassSecureInput] || event.type != NSEventTypeKeyDown) {
        return NO;
    }

    const auto modifiers = event.modifierFlags;
    if (toggleShortcutMatches(event)) {
        if (!event.isARepeat) {
            [self commitComposition:sender];
            vietnamese = !vietnamese;
            refreshModeIndicator();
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
        CFNotificationCenterRef notifications = CFNotificationCenterGetDistributedCenter();
        CFNotificationCenterAddObserver(notifications, &inputSourceObserver, inputSourceChanged,
                                        kTISNotifySelectedKeyboardInputSourceChanged, nullptr,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
        refreshModeIndicator();
        [application run];
        CFNotificationCenterRemoveObserver(notifications, &inputSourceObserver,
                                           kTISNotifySelectedKeyboardInputSourceChanged, nullptr);
        [NSStatusBar.systemStatusBar removeStatusItem:modeIndicator];
        modeIndicator = nil;
        (void)updates;
        (void)preferences;
    }
    return 0;
}

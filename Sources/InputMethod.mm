#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import <InputMethodKit/InputMethodKit.h>

#include "Composition.hpp"
#import "UpdateController.h"

@class VietnameseInputController;

namespace {
bool vietnamese = true;
NSStatusItem *modeIndicator = nil;
int inputSourceObserver;
NSMenuItem *vietnameseItem = nil;
NSMenuItem *englishItem = nil;
__weak VietnameseInputController *activeController = nil;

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
    button.toolTip = vietnamese ? @"Tkey · Tiếng Việt (⌥Z)" : @"Tkey · Tiếng Anh (⌥Z)";
    vietnameseItem.state = vietnamese ? NSControlStateValueOn : NSControlStateValueOff;
    englishItem.state = vietnamese ? NSControlStateValueOff : NSControlStateValueOn;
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
- (void)setVietnameseMode:(BOOL)enabled client:(id)sender;
@end

@interface TkeyModeMenu : NSObject
- (void)chooseMode:(NSMenuItem *)item;
@end

@implementation TkeyModeMenu
- (void)chooseMode:(NSMenuItem *)item {
    if (IsSecureEventInputEnabled()) return;
    VietnameseInputController *controller = activeController;
    if (controller) {
        [controller setVietnameseMode:item.tag == 1 client:nil];
    } else {
        vietnamese = item.tag == 1;
        refreshModeIndicator();
    }
}
@end

@implementation VietnameseInputController {
    Composition _composition;
    NSUInteger _committedWordEnd;
    BOOL _usesMarkedText;
    BOOL _passThroughWord;
    NSString *_previousCommittedEditText;
    NSRange _previousCommittedEditRange;
    __weak id _activeClient;
}

- (void)discardComposition {
    _composition.reset();
    _committedWordEnd = 0;
    _usesMarkedText = NO;
    _passThroughWord = NO;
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
    const BOOL wasMarked = _usesMarkedText;
    _usesMarkedText = NO;
    _passThroughWord = NO;
    _previousCommittedEditText = nil;
    _committedWordEnd = 0;
    if (_composition.text().empty()) {
        return;
    }
    if (wasMarked) {
        id<IMKTextInput> client = sender;
        NSString *text = displayText(_composition);
        _composition.reset();
        [client insertText:text replacementRange:NSMakeRange(NSNotFound, 0)];
    } else {
        _composition.reset();
    }
}

- (void)typeLetter:(unichar)letter modifiers:(NSEventModifierFlags)modifiers {
    _composition.type(static_cast<char>(letter),
                      (modifiers & NSEventModifierFlagShift) != 0,
                      (modifiers & NSEventModifierFlagCapsLock) != 0);
}

- (BOOL)handleMarkedLetter:(unichar)letter backspace:(BOOL)backspace
                     event:(NSEvent *)event client:(id<IMKTextInput>)client {
    if (backspace) {
        if (_composition.text().empty()) {
            return NO;
        }
        _composition.backspace();
        if (_composition.text().empty()) {
            _usesMarkedText = NO;
            [client insertText:@"" replacementRange:NSMakeRange(NSNotFound, 0)];
            return YES;
        }
    } else {
        [self typeLetter:letter modifiers:event.modifierFlags];
    }
    [self updateComposition];
    return YES;
}

- (BOOL)handleCommittedLetter:(unichar)letter backspace:(BOOL)backspace
                        event:(NSEvent *)event client:(id<IMKTextInput>)client {
    const NSRange selection = [client selectedRange];
    NSString *before = displayText(_composition);
    if (!validSelection(selection)) {
        _previousCommittedEditText = nil;
        _composition.reset();
        if (before.length || isSpotlightClient(client)) {
            _passThroughWord = YES;
            return NO;
        }
        _usesMarkedText = YES;
        return [self handleMarkedLetter:letter backspace:backspace event:event client:client];
    }
    const BOOL spotlight = isSpotlightClient(client);
    if (before.length && (selection.location != _committedWordEnd ||
        selection.location < before.length || (selection.length && !spotlight))) {
        _previousCommittedEditText = nil;
        _composition.reset();
        before = @"";
    }
    // Probe capability before passing through the first letter. A zero-length
    // read must be non-nil; never read surrounding characters to test support.
    // Spotlight's direct path keeps application suggestions in the query field.
    if (!before.length && !backspace && !spotlight &&
        ![client attributedSubstringFromRange:NSMakeRange(selection.location, 0)]) {
        _usesMarkedText = YES;
        return [self handleMarkedLetter:letter backspace:NO event:event client:client];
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
        [self typeLetter:letter modifiers:event.modifierFlags];
    }

    NSString *after = displayText(_composition);
    const NSUInteger start = selection.location - before.length;
    _committedWordEnd = start + after.length;
    NSString *nativeText = backspace ? [before substringToIndex:before.length - 1]
                                    : [before stringByAppendingString:event.characters];
    if ([after isEqualToString:nativeText]) {
        // Ordinary keys keep the client's own editing and suggestion behavior.
        _previousCommittedEditText = nil;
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
        _passThroughWord = YES;
        return NO;
    }
    const NSRange replacement = NSMakeRange(start, before.length + selection.length);
    _previousCommittedEditText = actual;
    _previousCommittedEditRange = wordRange;
    [client insertText:after replacementRange:replacement];
    return YES;
}

- (void)setVietnameseMode:(BOOL)enabled client:(id)sender {
    if (vietnamese == enabled || [self bypassSecureInput]) return;
    [self commitComposition:sender ?: _activeClient];
    vietnamese = enabled;
    refreshModeIndicator();
}

- (void)activateServer:(id)sender {
    [super activateServer:sender];
    activeController = self;
    _activeClient = sender;
    scheduleModeIndicatorRefresh();
}

- (void)deactivateServer:(id)sender {
    [self commitComposition:sender];
    if (activeController == self) activeController = nil;
    _activeClient = nil;
    [super deactivateServer:sender];
    scheduleModeIndicatorRefresh();
}

- (BOOL)handleEvent:(NSEvent *)event client:(id)sender {
    if ([self bypassSecureInput] || event.type != NSEventTypeKeyDown) {
        return NO;
    }

    const auto modifiers = event.modifierFlags;
    const auto chordMask = NSEventModifierFlagControl | NSEventModifierFlagShift |
                           NSEventModifierFlagCommand | NSEventModifierFlagOption;
    if (event.keyCode == kVK_ANSI_Z && (modifiers & chordMask) == NSEventModifierFlagOption) {
        if (!event.isARepeat) {
            [self setVietnameseMode:!vietnamese client:sender];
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

    id<IMKTextInput> client = sender;
    NSString *characters = event.characters;
    const unichar key = characters.length == 1 ? [characters characterAtIndex:0] : 0;
    const BOOL letter = (key >= 'a' && key <= 'z') || (key >= 'A' && key <= 'Z');
    const BOOL backspace = event.keyCode == kVK_Delete;
    if (_passThroughWord && (letter || backspace)) return NO;
    if (letter || (backspace && !_composition.text().empty())) {
        if (_usesMarkedText) {
            return [self handleMarkedLetter:key backspace:backspace event:event client:client];
        }
        return [self handleCommittedLetter:key backspace:backspace event:event client:client];
    }

    // Navigation, suggestion selection and punctuation stay with the client.
    [self commitComposition:sender];
    return NO;
}

@end

int main() {
    @autoreleasepool {
        NSApplication *application = [NSApplication sharedApplication];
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
        TkeyModeMenu *modeMenu __attribute__((objc_precise_lifetime)) = [[TkeyModeMenu alloc] init];
        NSMenu *menu = modeIndicator.menu;
        vietnameseItem = [[NSMenuItem alloc] initWithTitle:@"Tiếng Việt (⌥Z)" action:@selector(chooseMode:) keyEquivalent:@""];
        englishItem = [[NSMenuItem alloc] initWithTitle:@"Tiếng Anh (⌥Z)" action:@selector(chooseMode:) keyEquivalent:@""];
        vietnameseItem.target = englishItem.target = modeMenu;
        vietnameseItem.tag = 1;
        [menu insertItem:vietnameseItem atIndex:0];
        [menu insertItem:englishItem atIndex:1];
        [menu insertItem:NSMenuItem.separatorItem atIndex:2];
        NSString *version = [bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
        [menu addItemWithTitle:[NSString stringWithFormat:@"Phiên bản %@", version ?: @"—"]
                        action:nil keyEquivalent:@""];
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
    }
    return 0;
}

#import <AppKit/AppKit.h>

#include <cassert>

#define main TkeyIMKEntryPoint
#import "InputMethod.mm"
#undef main

@interface TestEditor : NSObject
@property(nonatomic, copy) NSString *bundleIdentifier;
@property(nonatomic, copy) NSString *text;
@property(nonatomic) NSRange selectedRange;
@property(nonatomic) bool exposeText;
@property(nonatomic, copy) NSString *staleReadback;
@end

@implementation TestEditor
- (NSAttributedString *)attributedSubstringFromRange:(NSRange)range {
    if (!self.exposeText || NSMaxRange(range) > self.text.length) {
        return nil;
    }
    NSString *text = self.staleReadback ?: [self.text substringWithRange:range];
    self.staleReadback = nil;
    return [[NSAttributedString alloc] initWithString:text];
}
- (void)insertText:(NSString *)text replacementRange:(NSRange)range {
    if (range.location == NSNotFound) {
        range = self.selectedRange.location == NSNotFound ? NSMakeRange(self.text.length, 0)
                                                         : self.selectedRange;
    }
    self.text = [self.text stringByReplacingCharactersInRange:range withString:text];
    if (self.selectedRange.location != NSNotFound) {
        self.selectedRange = NSMakeRange(range.location + text.length, 0);
    }
}
@end

@interface TestController : VietnameseInputController
@property(nonatomic, copy) NSString *markedText;
@end

@implementation TestController
- (void)updateComposition {
    self.markedText = [self composedString:nil];
}
@end

static NSEvent *event(NSString *text, unsigned short keyCode = 0, NSEventModifierFlags modifiers = 0) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:modifiers timestamp:0 windowNumber:0 context:nil characters:text
        charactersIgnoringModifiers:text isARepeat:NO keyCode:keyCode];
}

static void type(TestController *controller, TestEditor *editor, NSString *keys) {
    for (NSUInteger index = 0; index < keys.length; ++index) {
        NSString *text = [keys substringWithRange:NSMakeRange(index, 1)];
        if (![controller handleEvent:event(text) client:editor]) {
            [editor insertText:text replacementRange:editor.selectedRange];
        }
    }
}

int main() {
    @autoreleasepool {
        [NSApplication sharedApplication];
        auto *editor = [[TestEditor alloc] init];
        editor.bundleIdentifier = @"com.example.editor";
        editor.text = @"";
        editor.exposeText = true;

        auto *controller = [[TestController alloc] init];
        type(controller, editor, @"ter");
        assert([editor.text isEqualToString:@"tẻ"]);
        editor.staleReadback = @"te";
        type(controller, editor, @"r");
        assert([editor.text isEqualToString:@"ter"]);
        assert(controller.markedText == nil);
        [controller commitComposition:editor];
        assert([editor.text isEqualToString:@"ter"]);

        editor.text = @"start end";
        editor.selectedRange = NSMakeRange(6, 3);
        type(controller, editor, @"ter");
        assert([editor.text isEqualToString:@"start tẻ"]);

        editor.text = @"";
        editor.selectedRange = NSMakeRange(0, 0);
        auto *fallback = [[TestController alloc] init];
        editor.exposeText = false;
        type(fallback, editor, @"ter");
        assert([editor.text isEqualToString:@"ter"]);
        [fallback commitComposition:editor];
        type(fallback, editor, @"Vieetj");
        assert([fallback.markedText isEqualToString:@"Việt"]);
        [fallback commitComposition:editor];
        assert([editor.text isEqualToString:@"terViệt"]);

        editor.text = @"";
        editor.selectedRange = NSMakeRange(NSNotFound, 0);
        auto *unknown = [[TestController alloc] init];
        type(unknown, editor, @"tieengs");
        assert([unknown.markedText isEqualToString:@"tiếng"]);
        [unknown commitComposition:editor];
        assert([editor.text isEqualToString:@"tiếng"]);

        editor.text = @"";
        editor.selectedRange = NSMakeRange(0, 0);
        editor.bundleIdentifier = @"com.apple.campo";
        editor.exposeText = true;
        auto *spotlight = [[TestController alloc] init];
        type(spotlight, editor, @"wo");
        assert([editor.text isEqualToString:@"wo"]);
        assert(spotlight.markedText == nil);

        modeIndicator = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
        refreshModeIndicator();
        assert([modeIndicator.button.title isEqualToString:@"VI"]);
        NSEvent *toggle = event(@"Ω", kVK_ANSI_Z, NSEventModifierFlagOption);
        assert([spotlight handleEvent:toggle client:editor]);
        assert([modeIndicator.button.title isEqualToString:@"EN"]);
        assert(![spotlight handleEvent:event(@"r") client:editor]);
        assert([spotlight handleEvent:toggle client:editor]);
        assert([modeIndicator.button.title isEqualToString:@"VI"]);

        editor.bundleIdentifier = @"com.example.editor";
        editor.text = @"";
        editor.selectedRange = NSMakeRange(NSNotFound, 0);
        auto *secure = [[TestController alloc] init];
        type(secure, editor, @"tieengs");
        assert([secure.markedText isEqualToString:@"tiếng"]);
        auto *pendingCommit = [[TestController alloc] init];
        type(pendingCommit, editor, @"Vieetj");
        assert([pendingCommit.markedText isEqualToString:@"Việt"]);
        assert(EnableSecureEventInput() == noErr);
        @try {
            assert(IsSecureEventInputEnabled());
            [pendingCommit commitComposition:editor];
            assert(editor.text.length == 0);
            assert(![secure handleEvent:event(@"r") client:editor]);
            assert(![secure handleEvent:toggle client:editor]);
            assert(vietnamese);
            assert([[secure composedString:nil] length] == 0);
        } @finally {
            DisableSecureEventInput();
        }
        [secure commitComposition:editor];
        [pendingCommit commitComposition:editor];
        assert(editor.text.length == 0);
        NSString *suite = [@"org.tkey.tests." stringByAppendingString:NSUUID.UUID.UUIDString];
        NSUserDefaults *prefs = [[NSUserDefaults alloc] initWithSuiteName:suite];
        [prefs setObject:@"vni" forKey:@"TypingMethod"];
        [prefs setObject:@{@"keyCode": @(kVK_ANSI_X),
                           @"modifiers": @(NSEventModifierFlagControl | NSEventModifierFlagShift)}
                   forKey:@"LanguageToggleShortcut"];
        loadInputPreferences(prefs);
        assert([toggleShortcutLabel() isEqualToString:@"⌃⇧X"]);

        editor.text = @"";
        editor.exposeText = true;
        editor.selectedRange = NSMakeRange(0, 0);
        auto *vni = [[TestController alloc] init];
        type(vni, editor, @"tie6ng1 Vie6t5 2026");
        assert([editor.text isEqualToString:@"tiếng Việt 2026"]);
        assert(vni.markedText == nil);
        assert(![vni handleEvent:toggle client:editor]);
        NSEvent *custom = event(@"X", kVK_ANSI_X, NSEventModifierFlagControl | NSEventModifierFlagShift);
        assert([vni handleEvent:custom client:editor]);
        assert(!vietnamese);
        assert([vni handleEvent:custom client:editor]);
        assert(vietnamese);

        editor.text = @"";
        editor.selectedRange = NSMakeRange(NSNotFound, 0);
        type(vni, editor, @"Vie6t5");
        assert([vni.markedText isEqualToString:@"Việt"]);
        [prefs removePersistentDomainForName:suite];
        loadInputPreferences(prefs);
        type(vni, editor, @" tieengs");
        [vni commitComposition:editor];
        assert([editor.text isEqualToString:@"Việt tiếng"]);
        assert([toggleShortcutLabel() isEqualToString:@"⌥Z"]);

        [NSStatusBar.systemStatusBar removeStatusItem:modeIndicator];
        modeIndicator = nil;
        puts("Tkey controller tests passed: committed text, caret, selection, fallback, Spotlight, VI/EN indicator, Secure Event Input, VNI and custom shortcut");
    }
}

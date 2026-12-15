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
@property(nonatomic, weak) TestEditor *testClient;
@end

@implementation TestController
- (id<IMKTextInput, NSObject>)client {
    return (id<IMKTextInput, NSObject>)self.testClient;
}
- (void)updateComposition {
    self.markedText = [self composedString:nil];
}
@end

static NSEvent *event(NSString *text, unsigned short keyCode = 0, NSEventModifierFlags modifiers = 0,
                      NSTimeInterval timestamp = 0) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:modifiers timestamp:timestamp windowNumber:0 context:nil characters:text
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

        editor.text = @"";
        editor.selectedRange = NSMakeRange(0, 0);
        auto *chat = [[TestController alloc] init];
        type(chat, editor, @"ddi nguwoif");
        assert([editor.text isEqualToString:@"đi người"]);
        assert(chat.markedText == nil);

        editor.text = @"start end";
        editor.selectedRange = NSMakeRange(6, 3);
        type(controller, editor, @"ter");
        assert([editor.text isEqualToString:@"start tẻ"]);

        editor.text = @"";
        editor.selectedRange = NSMakeRange(0, 0);
        auto *fallback = [[TestController alloc] init];
        editor.exposeText = false;
        type(fallback, editor, @"dd");
        assert([fallback.markedText isEqualToString:@"đ"]);
        [fallback commitComposition:editor];
        assert([editor.text isEqualToString:@"đ"]);
        editor.exposeText = true;
        type(fallback, editor, @" ddi");
        assert([editor.text isEqualToString:@"đ đi"]);
        assert([fallback.markedText isEqualToString:@"đ"]);

        editor.text = @"";
        editor.selectedRange = NSMakeRange(NSNotFound, 0);
        auto *unknown = [[TestController alloc] init];
        editor.exposeText = false;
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

        for (NSString *browser in @[@"com.apple.Safari", @"com.google.Chrome"]) {
            editor.bundleIdentifier = browser;
            editor.text = @"";
            editor.selectedRange = NSMakeRange(0, 0);
            auto *query = [[TestController alloc] init];
            type(query, editor, @"m");
            editor.text = @"mail.google.com";
            editor.selectedRange = NSMakeRange(1, editor.text.length - 1);
            type(query, editor, @"a");
            editor.text = @"mail.google.com";
            editor.selectedRange = NSMakeRange(2, editor.text.length - 2);
            type(query, editor, @"aux");
            assert([editor.text isEqualToString:@"mẫu"]);
            assert(query.markedText == nil);

            editor.text = @"";
            editor.selectedRange = NSMakeRange(0, 0);
            query = [[TestController alloc] init];
            type(query, editor, @"d");
            editor.text = @"drive.google.com";
            editor.selectedRange = NSMakeRange(1, editor.text.length - 1);
            type(query, editor, @"di");
            assert([editor.text isEqualToString:@"đi"]);
            assert(query.markedText == nil);

            editor.text = @"";
            editor.selectedRange = NSMakeRange(NSNotFound, NSNotFound);
            query = [[TestController alloc] init];
            type(query, editor, @"d");
            editor.selectedRange = NSMakeRange(1, 0);
            type(query, editor, @"d");
            assert([editor.text isEqualToString:@"đ"]);
            assert(query.markedText == nil);

            editor.text = @"";
            editor.selectedRange = NSMakeRange(NSNotFound, NSNotFound);
            query = [[TestController alloc] init];
            type(query, editor, @"d");
            editor.text = @"x";
            editor.selectedRange = NSMakeRange(1, 0);
            type(query, editor, @"d");
            assert([editor.text isEqualToString:@"xd"]);
            assert(query.markedText == nil);
        }

        editor.bundleIdentifier = @"com.example.editor";
        editor.text = @"";
        editor.selectedRange = NSMakeRange(0, 0);
        auto *punctuation = [[TestController alloc] init];
        type(punctuation, editor, @"a[]{}ddi");
        assert([editor.text isEqualToString:@"a[]{}đi"]);
        assert([punctuation handleEvent:event(@"ơ", kVK_ANSI_LeftBracket) client:editor]);
        assert([punctuation handleEvent:event(@"ư", kVK_ANSI_RightBracket) client:editor]);
        assert([punctuation handleEvent:event(@"Ơ", kVK_ANSI_LeftBracket, NSEventModifierFlagShift)
                                    client:editor]);
        assert([punctuation handleEvent:event(@"Ư", kVK_ANSI_RightBracket, NSEventModifierFlagShift)
                                    client:editor]);
        assert([editor.text isEqualToString:@"a[]{}đi[]{}"]);
        assert(punctuation.markedText == nil);
        type(punctuation, editor, @";'\x5c/,.!?");
        assert([editor.text isEqualToString:@"a[]{}đi[]{};'\x5c/,.!?"]);
        assert(![punctuation handleEvent:event(@"]", kVK_ANSI_RightBracket, NSEventModifierFlagCommand)
                                     client:editor]);

        for (NSString *bundleID in @[@"com.apple.Safari", @"com.google.Chrome", @"com.apple.campo"]) {
            editor.bundleIdentifier = bundleID;
            editor.text = @"";
            editor.selectedRange = NSMakeRange(NSNotFound, NSNotFound);
            auto *address = [[TestController alloc] init];
            type(address, editor, @"abc");
            assert([editor.text isEqualToString:@"abc"]);
            assert(address.markedText == nil);
            assert(![address handleEvent:event(@"\x7f", kVK_Delete) client:editor]);

            editor.text = @"";
            editor.selectedRange = NSMakeRange(0, 0);
            editor.exposeText = false;
            type(address, editor, @"ddi abc");
            assert([editor.text isEqualToString:@"ddi abc"]);
            assert(address.markedText == nil);

            editor.text = @"";
            editor.selectedRange = NSMakeRange(0, 0);
            editor.exposeText = true;
            [address commitComposition:editor];
            type(address, editor, @"ddi");
            assert([editor.text isEqualToString:@"đi"]);
        }
        editor.bundleIdentifier = @"com.example.editor";

        for (NSNumber *time in @[@11.0, @13.0]) {
            editor.text = @"";
            editor.selectedRange = NSMakeRange(0, 0);
            auto *correction = [[TestController alloc] init];
            type(correction, editor, @"heets");
            assert([editor.text isEqualToString:@"hết"]);
            if (![correction handleEvent:event(@"\x7f", kVK_Delete, 0, 10.0) client:editor]) {
                [editor insertText:@"" replacementRange:NSMakeRange(editor.text.length - 1, 1)];
            }
            assert([editor.text isEqualToString:@"hế"]);
            assert([correction handleEvent:event(@"j", kVK_ANSI_J, 0, time.doubleValue) client:editor]);
            assert([editor.text isEqualToString:time.doubleValue == 11.0 ? @"hệt" : @"hệ"]);
        }

        editor.text = @"";
        editor.selectedRange = NSMakeRange(NSNotFound, 0);
        auto *markedCorrection = [[TestController alloc] init];
        type(markedCorrection, editor, @"heets");
        assert([markedCorrection.markedText isEqualToString:@"hết"]);
        assert([markedCorrection handleEvent:event(@"\x7f", kVK_Delete, 0, 10.0) client:editor]);
        assert([markedCorrection.markedText isEqualToString:@"hế"]);
        assert([markedCorrection handleEvent:event(@"j", kVK_ANSI_J, 0, 11.0) client:editor]);
        assert([markedCorrection.markedText isEqualToString:@"hệt"]);

        modeIndicator = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
        modeIndicator.menu = [[NSMenu alloc] init];
        TkeyMenuActions *menuActions __attribute__((objc_precise_lifetime)) =
            [[TkeyMenuActions alloc] initWithMenu:modeIndicator.menu];

        auto *coldStart = [[TestController alloc] init];
        assert([modeIndicator.button.title isEqualToString:@"VI"]);
        assert([modeToggleItem.title isEqualToString:@"Chuyển sang tiếng Anh (EN)"]);
        NSEvent *toggle = event(@"Ω", kVK_ANSI_Z, NSEventModifierFlagOption);
        assert([coldStart handleEvent:toggle client:editor]);
        assert(modeIndicator.visible);
        assert([modeIndicator.button.title isEqualToString:@"EN"]);
        assert([modeToggleItem.title isEqualToString:@"Chuyển sang tiếng Việt (VI)"]);
        assert(![coldStart handleEvent:event(@"r") client:editor]);
        [modeIndicator.menu performActionForItemAtIndex:0];
        assert([modeIndicator.button.title isEqualToString:@"VI"]);

        editor.bundleIdentifier = @"com.example.editor";
        editor.text = @"";
        editor.selectedRange = NSMakeRange(NSNotFound, 0);
        auto *menuController = [[TestController alloc] init];
        menuController.testClient = editor;
        activeController = menuController;
        type(menuController, editor, @"tieengs");
        assert(editor.text.length == 0);
        [modeIndicator.menu performActionForItemAtIndex:0];
        assert([editor.text isEqualToString:@"tiếng"]);
        assert([modeIndicator.button.title isEqualToString:@"EN"]);
        assert([[menuController composedString:nil] length] == 0);

        activeController = nil;
        [modeIndicator.menu performActionForItemAtIndex:0];
        assert([modeIndicator.button.title isEqualToString:@"VI"]);
        (void)menuActions;

        editor.bundleIdentifier = @"com.example.editor";
        editor.text = @"";
        editor.selectedRange = NSMakeRange(0, 0);
        auto *ordinary = [[TestController alloc] init];
        // Simulate an unrelated Secure Event Input session. The controller
        // is passed events by an ordinary client, not by a keyboard tap.
        assert(EnableSecureEventInput() == noErr);
        @try {
            assert(IsSecureEventInputEnabled());
            type(ordinary, editor, @"tieengs");
            assert([editor.text isEqualToString:@"tiếng"]);
            assert([ordinary handleEvent:toggle client:editor]);
            assert(!vietnamese);
            assert([ordinary handleEvent:toggle client:editor]);
            assert(vietnamese);

            editor.selectedRange = NSMakeRange(NSNotFound, 0);
            auto *marked = [[TestController alloc] init];
            type(marked, editor, @"Vieetj");
            assert([marked.markedText isEqualToString:@"Việt"]);
            [marked commitComposition:editor];
            assert([editor.text isEqualToString:@"tiếngViệt"]);
        } @finally {
            DisableSecureEventInput();
        }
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
        type(vni, editor, @"[]{}");
        assert([editor.text isEqualToString:@"tiếng Việt 2026[]{}"]);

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
        puts("Tkey controller tests passed: committed text, caret, selection, first chat word, fallback, Spotlight, VI/EN indicator, ordinary IMK client with Secure Event Input active, VNI, custom shortcut, literal bracket, tone correction, browser autocomplete, native pass-through, cold-start shortcut and menu toggle");
    }
}

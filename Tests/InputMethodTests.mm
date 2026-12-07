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
        assert(editor.text.length == 0);
        assert([fallback.markedText isEqualToString:@"tẻ"]);
        type(fallback, editor, @" ");
        assert([editor.text isEqualToString:@"tẻ "]);
        editor.exposeText = true;
        fallback.markedText = nil;
        type(fallback, editor, @"Vieetj");
        assert(fallback.markedText == nil);
        assert([editor.text isEqualToString:@"tẻ Việt"]);

        editor.text = @"";
        editor.selectedRange = NSMakeRange(0, 0);
        auto *midWord = [[TestController alloc] init];
        type(midWord, editor, @"te");
        editor.exposeText = false;
        type(midWord, editor, @"r");
        assert([editor.text isEqualToString:@"ter"]);
        assert(midWord.markedText == nil);
        type(midWord, editor, @" ");
        type(midWord, editor, @"ter");
        assert([midWord.markedText isEqualToString:@"tẻ"]);
        assert([editor.text isEqualToString:@"ter "]);
        [midWord commitComposition:editor];
        assert([editor.text isEqualToString:@"ter tẻ"]);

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

        TkeyModeMenu *menu = [[TkeyModeMenu alloc] init];
        NSMenuItem *choice = [[NSMenuItem alloc] init];
        [menu chooseMode:choice];
        assert([modeIndicator.button.title isEqualToString:@"EN"]);
        choice.tag = 1;
        [menu chooseMode:choice];
        assert([modeIndicator.button.title isEqualToString:@"VI"]);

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

            editor.exposeText = false;
            auto *marked = [[TestController alloc] init];
            type(marked, editor, @"Vieetj");
            assert([marked.markedText isEqualToString:@"Việt"]);
            [marked commitComposition:editor];
            assert([editor.text isEqualToString:@"tiếngViệt"]);
        } @finally {
            DisableSecureEventInput();
        }
        [NSStatusBar.systemStatusBar removeStatusItem:modeIndicator];
        modeIndicator = nil;
        puts("Tkey controller tests passed: committed text, caret, selection, fallback, Spotlight, VI/EN indicator, ordinary IMK client with Secure Event Input active");
    }
}

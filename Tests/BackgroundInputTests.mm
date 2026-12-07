#include <cassert>
#include <cstdio>

#define main TkeyBackgroundEntryPoint
#import "BackgroundInput.mm"
#undef main

int main() {
    @autoreleasepool {
        auto *app = [[BackgroundInput alloc] init];
        CGEventRef shortcut = CGEventCreateKeyboardEvent(nullptr, kVK_ANSI_Z, true);
        assert(shortcut);
        CGEventSetFlags(shortcut, kCGEventFlagMaskAlternate);
        assert(EnableSecureEventInput() == noErr);
        @try {
            assert(IsSecureEventInputEnabled());
            assert([app handleEvent:shortcut type:kCGEventKeyDown proxy:nullptr] == shortcut);
        } @finally {
            DisableSecureEventInput();
        }
        if (!IsSecureEventInputEnabled()) {
            assert([app handleEvent:shortcut type:kCGEventKeyDown proxy:nullptr] == nullptr);
        }
        CFRelease(shortcut);
        puts("Tkey background checks passed: Option-Z passes through during Secure Event Input");
    }
}

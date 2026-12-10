#pragma once

#import <AppKit/AppKit.h>

#include "keycons.h"

void loadInputPreferences(NSUserDefaults *defaults);
UkInputMethod preferredInputMethod();
bool toggleShortcutMatches(NSEvent *event);
NSString *toggleShortcutLabel();

@interface InputPreferencesMenu : NSObject
- (instancetype)initWithMenu:(NSMenu *)menu onChange:(void (^)(void))onChange;
@end

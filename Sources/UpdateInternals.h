#pragma once

#import <Foundation/Foundation.h>

namespace TkeyUpdate {
extern NSString *const installedAppName;
BOOL matches(NSString *value, NSString *pattern);
NSData *runTool(NSURL *executable, NSArray<NSString *> *arguments, NSUInteger limit);
NSDictionary *newestUpdate(id pages, NSString *current);
NSString *archiveDigest(NSData *archive);
NSData *releaseManifest(NSDictionary *update);
BOOL validReleaseSignature(NSDictionary *update, NSData *signature, NSData *publicKey);
BOOL extractUpdate(NSData *zip, NSURL *stage, NSUInteger remaining);
}

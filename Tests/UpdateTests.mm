#include <cassert>

#import "UpdateInternals.h"
#include "UpdateTrust.h"
#import <Security/Security.h>
#include <cstdio>

using namespace TkeyUpdate;

static NSDictionary *release(NSString *version, BOOL draft, NSString *digest, BOOL signedRelease = YES, BOOL prerelease = NO) {
    NSString *name = [NSString stringWithFormat:@"Tkey-IMK-%@-macOS.zip", version];
    NSMutableArray *assets = [NSMutableArray arrayWithObject:
        @{@"name": name, @"state": @"uploaded", @"digest": digest}];
    if (signedRelease) {
        [assets addObject:@{@"name": [name stringByAppendingString:@".sig"], @"state": @"uploaded"}];
    }
    return @{
        @"tag_name": [@"v" stringByAppendingString:version],
        @"draft": @(draft),
        @"prerelease": @(prerelease),
        @"assets": assets
    };
}

int main() {
    @autoreleasepool {
        NSString *digest = [@"sha256:" stringByPaddingToLength:71 withString:@"a" startingAtIndex:0];
        NSArray *pages = @[
            @[release(@"0.4.11", YES, digest), release(@"0.4.12", NO, @"sha256:invalid"),
              release(@"0.4.9", NO, digest), release(@"0.4.3", NO, digest),
              release(@"0.4.13", NO, digest, NO), release(@"0.4.14", NO, digest, YES, YES)],
            @[release(@"0.4.10", NO, digest)]
        ];
        assert([newestUpdate(pages, @"0.4.4")[@"version"] isEqual:@"0.4.10"]);
        assert(newestUpdate(pages, @"0.4.10") == nil);
        assert(newestUpdate(NSNull.null, @"0.4.4") == nil);

        assert(!matches(@"13.0\n", @"\\A[0-9]+([.][0-9]+){0,2}\\z"));

        NSData *sample = [@"abc" dataUsingEncoding:NSUTF8StringEncoding];
        assert([archiveDigest(sample) isEqual:@"sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"]);
        NSURL *echo = [NSURL fileURLWithPath:@"/bin/echo"];
        assert(runTool(echo, @[@"test"], 5).length == 5);
        assert(runTool(echo, @[@"test"], 4) == nil);

        NSDictionary *keyAttributes = @{
            (__bridge NSString *)kSecAttrKeyType: (__bridge NSString *)kSecAttrKeyTypeECSECPrimeRandom,
            (__bridge NSString *)kSecAttrKeySizeInBits: @256
        };
        SecKeyRef privateKey = SecKeyCreateRandomKey((__bridge CFDictionaryRef)keyAttributes, nullptr);
        assert(privateKey);
        SecKeyRef publicKey = SecKeyCopyPublicKey(privateKey);
        NSData *publicBytes = CFBridgingRelease(SecKeyCopyExternalRepresentation(publicKey, nullptr));
        CFRelease(publicKey);
        NSDictionary *update = newestUpdate(pages, @"0.4.4");
        NSData *signature = CFBridgingRelease(SecKeyCreateSignature(
            privateKey, kSecKeyAlgorithmECDSASignatureMessageX962SHA256,
            (__bridge CFDataRef)releaseManifest(update), nullptr));
        CFRelease(privateKey);
        assert(validReleaseSignature(update, signature, publicBytes));
        assert(!validReleaseSignature(update, nil, publicBytes));
        NSData *publisherKey = [[NSData alloc] initWithBase64EncodedString:@TKEY_RELEASE_PUBLIC_KEY options:0];
        assert(!validReleaseSignature(update, signature, publisherKey));
        for (NSString *field in @[@"digest", @"tag", @"name"]) {
            NSMutableDictionary *changed = [update mutableCopy];
            changed[field] = [update[field] stringByAppendingString:@"0"];
            assert(!validReleaseSignature(changed, signature, publicBytes));
        }

        NSFileManager *files = NSFileManager.defaultManager;
        NSURL *scratch = [files.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSURL *source = [scratch URLByAppendingPathComponent:installedAppName];
        NSURL *fixture = [source URLByAppendingPathComponent:@"fixture"];
        NSURL *archive = [scratch URLByAppendingPathComponent:@"test.zip"];
        NSURL *output = [scratch URLByAppendingPathComponent:@"output"];
        NSURL *limited = [scratch URLByAppendingPathComponent:@"limited"];
        @try {
            assert([files createDirectoryAtURL:source withIntermediateDirectories:YES attributes:nil error:nil]);
            assert([sample writeToURL:fixture atomically:YES]);
            assert(runTool([NSURL fileURLWithPath:@"/usr/bin/ditto"],
                           @[@"-c", @"-k", @"--norsrc", @"--noextattr", @"--keepParent",
                             source.path, archive.path], 4096));
            NSData *zip = [NSData dataWithContentsOfURL:archive];
            assert(extractUpdate(zip, output, sample.length));
            assert([[NSData dataWithContentsOfURL:[output URLByAppendingPathComponent:
                 [installedAppName stringByAppendingPathComponent:@"fixture"]]] isEqual:sample]);
            assert(!extractUpdate(zip, limited, sample.length - 1));
        } @finally {
            [files removeItemAtURL:scratch error:nil];
        }
        puts("Tkey update checks passed: release selection, signature binding, SHA-256, download and extraction limits");
    }
}

#include <cassert>

#import "../Sources/UpdateController.mm"

static NSDictionary *release(NSString *version, BOOL draft, NSString *digest) {
    return @{
        @"tag_name": [@"v" stringByAppendingString:version],
        @"draft": @(draft),
        @"assets": @[@{@"name": [NSString stringWithFormat:@"Tkey-IMK-%@-macOS.zip", version],
                         @"state": @"uploaded", @"digest": digest}]
    };
}

int main() {
    @autoreleasepool {
        NSString *digest = [@"sha256:" stringByPaddingToLength:71 withString:@"a" startingAtIndex:0];
        NSArray *pages = @[
            @[release(@"0.4.11", YES, digest), release(@"0.4.12", NO, @"sha256:invalid"),
              release(@"0.4.9", NO, digest), release(@"0.4.3", NO, digest)],
            @[release(@"0.4.10", NO, digest)]
        ];
        assert([newestUpdate(pages, @"0.4.4")[@"version"] isEqual:@"0.4.10"]);
        assert(newestUpdate(pages, @"0.4.10") == nil);
        assert(newestUpdate(NSNull.null, @"0.4.4") == nil);

        NSURL *sample = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:
                         [NSUUID.UUID.UUIDString stringByAppendingString:@".sha256-fixture"]];
        assert([[@"abc" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:sample atomically:YES]);
        assert([archiveDigest(sample) isEqual:@"sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"]);
        [NSFileManager.defaultManager removeItemAtURL:sample error:nil];
        assert(archiveDigest(sample) == nil);
        puts("Tkey update checks passed: release selection and SHA-256");
    }
}

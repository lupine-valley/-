//
//  Hotd0gShimStub.m
//
//  Test-only no-op implementations of the hotd0g C entry points declared in
//  Core/Hotd0gShim.h. The unit-test target does not exercise the sandbox-escape
//  functionality, but Core/Hotd0gBridge.swift (pulled in via Core/*.swift) calls
//  these symbols, so the linker needs definitions.
//
//  The real Core/Hotd0gShim.m is written against the iOS SDK and uses private
//  APIs (sandbox_extension_consume, XPC to siriactionsd) that do not compile
//  cleanly under the macOS SDK used by `xcrun swiftc` in tools/test.sh. Stubbing
//  keeps the test build portable; the production iOS build still links the real
//  shim through project.yml.
//
#import "Hotd0gShim.h"

void hd_set_logger(void (^log)(NSString *line)) { (void)log; }
NSDictionary *hd_connect(void) { return @{}; }
NSDictionary *hd_grant(NSString *path) { (void)path; return @{}; }
NSDictionary *hd_status(NSString *path) { (void)path; return @{}; }
NSDictionary *hd_list(NSString *path) { (void)path; return @{}; }
NSDictionary *hd_read(NSString *path, unsigned long long offset, unsigned long long maxBytes) {
    (void)path; (void)offset; (void)maxBytes; return @{};
}
NSDictionary *hd_identity(void) { return @{}; }
NSDictionary *hd_fid_grant(NSString *path) { (void)path; return @{}; }
NSDictionary *hd_photos_grant(NSString *path) { (void)path; return @{}; }

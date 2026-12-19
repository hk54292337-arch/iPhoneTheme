//
//  GSAdapter.m
//  Dispatches to the GlassForSlabs store classes (ZB*Store) for apps not covered
//  by the existing LiquidGlassHelper integration.
//

#import "GSAdapter.h"
#import "ZBBackend.h"
#import "ZBStores.h"

static NSString *const kGSBiliCN = @"tv.danmaku.bilianime";
static NSString *const kGSBiliIntl = @"com.bilibili.inter";

static NSDictionary<NSString *, id> *GSPack(ZBResult *r, NSMutableString *log) {
    if (!r) return @{@"available": @NO, @"enabled": @NO, @"message": @"操作失败", @"log": [log copy] ?: @""};
    BOOL available = r.ok || (r.info[@"enabled"] != nil);
    BOOL enabled = [r.info[@"enabled"] boolValue];
    return @{
        @"available": @(available),
        @"enabled": @(enabled),
        @"message": r.message ?: @"",
        @"log": r.log.length ? r.log : ([log copy] ?: @""),
    };
}

NSDictionary<NSString *, id> *GSInspectApp(NSString *key) {
    NSMutableString *log = [NSMutableString string];
    ZBResult *r = nil;
    if ([key isEqualToString:@"wecom"]) {
        r = [ZBWeComStore inspectWithLog:log];
    } else if ([key isEqualToString:@"bili"]) {
        r = [ZBBiliStore inspectBundle:kGSBiliCN log:log];
    } else if ([key isEqualToString:@"biliIntl"]) {
        r = [ZBBiliStore inspectBundle:kGSBiliIntl log:log];
    } else if ([key isEqualToString:@"dp"]) {
        r = [ZBDPStore inspectLog:log];
    } else if ([key isEqualToString:@"jd"]) {
        r = [ZBJDStore inspectWithLog:log];
    } else if ([key isEqualToString:@"x"]) {
        r = [ZBXStore inspectWithLog:log];
    } else if ([key isEqualToString:@"tiktok"]) {
        r = [ZBTikTokStore inspectWithLog:log];
    }
    NSDictionary *out = GSPack(r, log);
    ZBDebugLog(@"inspect %@ available=%@ enabled=%@ msg=%@", key, out[@"available"], out[@"enabled"], out[@"message"]);
    return out;
}

NSDictionary<NSString *, id> *GSApplyApp(NSString *key, BOOL enabled) {
    NSMutableString *log = [NSMutableString string];
    ZBResult *r = nil;
    if ([key isEqualToString:@"wecom"]) {
        r = [ZBWeComStore setEnabled:enabled log:log];
    } else if ([key isEqualToString:@"bili"]) {
        r = [ZBBiliStore performBundle:kGSBiliCN restore:!enabled log:log];
    } else if ([key isEqualToString:@"biliIntl"]) {
        r = [ZBBiliStore performBundle:kGSBiliIntl restore:!enabled log:log];
    } else if ([key isEqualToString:@"dp"]) {
        r = enabled ? [ZBDPStore applyLog:log] : [ZBDPStore restoreLog:log];
    } else if ([key isEqualToString:@"jd"]) {
        r = [ZBJDStore setEnabled:enabled log:log];
    } else if ([key isEqualToString:@"x"]) {
        r = [ZBXStore setEnabled:enabled log:log];
    } else if ([key isEqualToString:@"tiktok"]) {
        r = [ZBTikTokStore inspectWithLog:log];
    }
    NSDictionary *out = GSPack(r, log);
    ZBDebugLog(@"apply %@ enabled=%d ok=%@ msg=%@", key, enabled, out[@"available"], out[@"message"]);
    return out;
}

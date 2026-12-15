//
//  WCStyleBridge.m
//

#import "WCStyleBridge.h"
#import "WCSandbox.h"
#import "WCLabExptEngine.h"

@implementation WCStyleBridge

+ (NSInteger)selectedChannel {
    return (NSInteger)WCEscaperMethodSelected();
}

+ (void)setChannel:(NSInteger)channel {
    WCEscaperMethod method = (channel == WCEscaperMethodWorseQuery)
        ? WCEscaperMethodWorseQuery
        : WCEscaperMethodHotd0g;
    WCSetEscaperMethod(method);
}

+ (NSArray<NSString *> *)findExperimentDirs {
    NSMutableArray<NSString *> *result = [NSMutableArray array];
    NSArray<WCWeChatApp *> *apps = WCWeChatApps();
    for (WCWeChatApp *app in apps) {
        NSString *diagnostic = nil;
        NSArray<NSString *> *dirs = WCExptDirectoriesInContainer(app.containerPath, &diagnostic);
        if (dirs.count > 0) {
            [result addObjectsFromArray:dirs];
        }
    }
    return result;
}

+ (int64_t)grant:(NSString *)path {
    NSString *method = nil;
    return WCGrantAccess(path, &method);
}

+ (void)release:(int64_t)handle {
    if (handle >= 0) {
        WCReleaseAccess(handle);
    }
}

+ (BOOL)setCacheLocked:(NSString *)dir locked:(BOOL)locked {
    return WCSetCacheFilesLocked(dir, locked);
}

+ (BOOL)isWeChatRunning {
    return WCProcessIsRunning(@"WeChat");
}

+ (NSDictionary<NSString *, id> *)stateForKey:(NSString *)key dir:(NSString *)dir {
    WCLabKeyState *state = [WCLabExptEngine stateForKey:key inDirectory:dir];
    NSMutableDictionary<NSString *, id> *dict = [NSMutableDictionary dictionary];
    if (!state) {
        dict[@"ok"] = @NO;
        return dict;
    }
    dict[@"exists"] = @(state.exists);
    dict[@"value"] = state.value ?: @"";
    dict[@"log"] = state.log ?: @"";
    if (state.exptId.length > 0) {
        dict[@"exptId"] = state.exptId;
    }
    if (state.itemBytes.length > 0) {
        dict[@"item"] = [state.itemBytes base64EncodedStringWithOptions:0];
    }
    return dict;
}

+ (NSDictionary<NSString *, id> *)writeKey:(NSString *)key value:(NSString *)value dir:(NSString *)dir {
    WCLabWriteResult *r = [WCLabExptEngine writeKey:key value:value inDirectory:dir];
    return @{
        @"ok": @(r.ok),
        @"log": r.log ?: @""
    };
}

+ (NSDictionary<NSString *, id> *)restoreKey:(NSString *)key
                                     exptId:(NSString *)exptId
                                 itemBase64:(NSString *)itemBase64
                                        dir:(NSString *)dir {
    NSData *itemBytes = nil;
    if (itemBase64.length > 0) {
        itemBytes = [[NSData alloc] initWithBase64EncodedString:itemBase64 options:0];
    }
    WCLabWriteResult *r = [WCLabExptEngine restoreKey:key
                                              exptId:exptId
                                            itemBytes:itemBytes
                                          inDirectory:dir];
    return @{
        @"ok": @(r.ok),
        @"log": r.log ?: @""
    };
}

@end

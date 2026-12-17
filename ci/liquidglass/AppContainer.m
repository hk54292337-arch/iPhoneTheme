//
//  AppContainer.m
//  Adapted from zhosix/LiquidGlassHelper (GPL-3.0).
//  Reuses the existing hotd0g / worse_query WCSandbox implementation already present in iPhoneTheme.
//

#import "AppContainer.h"
#import "WCSandbox.h"
#import "WCHotd0g.h"

static NSString *const kLGAppContainerRoot = @"/private/var/mobile/Containers/Data/Application";
static NSString *const kLGContainersRoot = @"/private/var/mobile/Containers";
static int64_t kLGContainerTreeGrant = -1;

/// Keep one container-tree grant alive for the whole process so every app container is reachable.
static void LGEnsureContainerTreeAccess(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        if ([fm contentsOfDirectoryAtPath:kLGAppContainerRoot error:NULL].count > 0) return;
        NSString *method = nil;
        kLGContainerTreeGrant = WCGrantAccess(kLGContainersRoot, &method);
        if (kLGContainerTreeGrant < 0) {
            // Fall back to a direct hotd0g grant if the selected route was worse_query without a group.
            kLGContainerTreeGrant = WCHotd0gGrant(kLGContainersRoot, &method);
        }
    });
}

NSArray<NSString *> *WCAllAppDataContainers(NSMutableString *log) {
    LGEnsureContainerTreeAccess();
    NSArray<NSString *> *dirs = [NSFileManager.defaultManager contentsOfDirectoryAtPath:kLGAppContainerRoot error:NULL];
    if (!dirs) {
        if (log) [log appendString:@"无法枚举 App Data 容器。\n"];
        return @[];
    }
    NSMutableArray<NSString *> *containers = [NSMutableArray arrayWithCapacity:dirs.count];
    for (NSString *dir in dirs) {
        NSString *path = [kLGAppContainerRoot stringByAppendingPathComponent:dir];
        BOOL isDir = NO;
        if ([NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&isDir] && isDir) {
            [containers addObject:path];
        }
    }
    return containers;
}

static BOOL LGContainerHasMarkers(NSString *container, NSArray<NSString *> *markers) {
    if (!markers.count) return NO;
    for (NSString *rel in markers) {
        if (!rel.length) return NO;
        NSString *path = [container stringByAppendingPathComponent:rel];
        if (![NSFileManager.defaultManager fileExistsAtPath:path]) return NO;
    }
    return YES;
}

static BOOL LGContainerMatchesAnyGroup(NSString *container, NSArray<NSArray<NSString *> *> *groups) {
    for (NSArray<NSString *> *group in groups) {
        if (LGContainerHasMarkers(container, group)) return YES;
    }
    return NO;
}

NSString *WCAppContainerFind(NSString *cacheKey,
                             NSArray<NSArray<NSString *> *> *markerGroups,
                             NSMutableString *log) {
    if (!markerGroups.count) return nil;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (cacheKey.length) {
        NSString *cached = [defaults stringForKey:cacheKey];
        if (cached.length && LGContainerMatchesAnyGroup(cached, markerGroups)) return cached;
        if (cached.length) [defaults removeObjectForKey:cacheKey];
    }
    NSArray<NSString *> *containers = WCAllAppDataContainers(log);
    for (NSArray<NSString *> *group in markerGroups) {
        for (NSString *container in containers) {
            if (!LGContainerHasMarkers(container, group)) continue;
            if (cacheKey.length) [defaults setObject:container forKey:cacheKey];
            return container;
        }
    }
    if (log) [log appendString:@"未找到匹配的应用数据容器。\n"];
    return nil;
}

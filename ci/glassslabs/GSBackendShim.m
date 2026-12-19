//
//  GSBackendShim.m
//  Compatibility layer that implements the GlassForSlabs ZBBackend API on top of
//  IOS工具's existing hotd0g / worse_query sandbox layer (WCSandbox + AppContainer).
//  Adapted from VincentGan260/GlassForSlabs (GPL-3.0-or-later).
//

#import "ZBBackend.h"
#import "ZBStores.h"
#import "Hotd0gShim.h"
#import "WCSandbox.h"
#import "WCHotd0g.h"
#import "AppContainer.h"

#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
#import <string.h>
#import <stdarg.h>
#import <time.h>

static NSString *ZBNorm(NSString *path) {
    if (![path isKindOfClass:NSString.class] || path.length == 0) return @"";
    if ([path isEqualToString:@"/var"]) return @"/private/var";
    if ([path hasPrefix:@"/var/"]) return [@"/private" stringByAppendingString:path];
    return path;
}

NSString *ZBNormalizePath(NSString *path) { return ZBNorm(path); }

NSString *ZBJoinLog(NSArray<NSString *> *lines) {
    return lines.count ? [lines componentsJoinedByString:@"\n"] : @"";
}

void ZBDebugLog(NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *line = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    static NSRecursiveLock *logLock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ logLock = [NSRecursiveLock new]; });
    [logLock lock];
    @autoreleasepool {
        NSDateFormatter *df = [NSDateFormatter new];
        df.dateFormat = @"HH:mm:ss.SSS";
        df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        NSString *prefix = [df stringFromDate:[NSDate date]];
        NSString *path = [[NSHomeDirectory() stringByAppendingPathComponent:@"Documents"] stringByAppendingPathComponent:@"gs_debug.log"];
        NSString *text = [NSString stringWithFormat:@"[%@] %@\n", prefix, line];
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
        if (!fh) {
            [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
            fh = [NSFileHandle fileHandleForWritingAtPath:path];
        }
        if (fh) {
            @try {
                [fh seekToEndOfFile];
                [fh writeData:[text dataUsingEncoding:NSUTF8StringEncoding]];
                [fh closeFile];
            } @catch (__unused NSException *e) { }
        }
    }
    [logLock unlock];
}

NSString *ZBTimestamp(void) {
    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"yyyyMMdd-HHmmss";
    df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    return [df stringFromDate:[NSDate date]];
}

NSData *ZBReadData(NSString *path, NSError **err) {
    int fd = open(ZBNorm(path).fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        if (err) *err = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:@{NSLocalizedDescriptionKey: @(strerror(errno))}];
        return nil;
    }
    struct stat st;
    if (fstat(fd, &st) != 0) { close(fd); return nil; }
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)MAX(st.st_size, 0)];
    uint8_t *buf = data.mutableBytes;
    NSUInteger want = data.length, got = 0;
    while (got < want) {
        ssize_t n = read(fd, buf + got, want - got);
        if (n <= 0) break;
        got += (NSUInteger)n;
    }
    close(fd);
    data.length = got;
    return data;
}

BOOL ZBWriteData(NSString *path, NSData *data, NSError **err) {
    NSString *p = ZBNorm(path);
    int fd = open(p.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    if (fd < 0) {
        if (err) *err = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:@{NSLocalizedDescriptionKey: @(strerror(errno))}];
        return NO;
    }
    const uint8_t *bytes = data.bytes;
    NSUInteger remaining = data.length;
    while (remaining > 0) {
        ssize_t w = write(fd, bytes, remaining);
        if (w < 0) {
            if (errno == EINTR) continue;
            close(fd);
            if (err) *err = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:@{NSLocalizedDescriptionKey: @(strerror(errno))}];
            return NO;
        }
        bytes += w; remaining -= (NSUInteger)w;
    }
    fsync(fd);
    close(fd);
    return YES;
}

BOOL ZBWriteDataAtomic(NSString *path, NSData *data, NSError **err) {
    NSString *p = ZBNorm(path);
    struct stat st;
    BOOL had = (lstat(p.fileSystemRepresentation, &st) == 0);
    if (had && st.st_uid != geteuid()) return ZBWriteData(p, data, err);
    mode_t mode = had ? (st.st_mode & 0777) : 0644;
    if ((mode & 0222) == 0) mode |= 0200;
    NSString *tmp = [[p stringByDeletingLastPathComponent] stringByAppendingPathComponent:
                     [NSString stringWithFormat:@".%@.zbtmp", p.lastPathComponent]];
    if (ZBWriteData(tmp, data, err)) {
        if (had) chmod(tmp.fileSystemRepresentation, mode);
        if (rename(tmp.fileSystemRepresentation, p.fileSystemRepresentation) == 0) return YES;
        unlink(tmp.fileSystemRepresentation);
    }
    return ZBWriteData(p, data, err);
}

BOOL ZBFileExists(NSString *path) {
    struct stat st;
    return lstat(ZBNorm(path).fileSystemRepresentation, &st) == 0;
}

BOOL ZBIsDirectory(NSString *path) {
    struct stat st;
    return stat(ZBNorm(path).fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode);
}

BOOL ZBIsFrozen(NSString *path) {
    struct stat st;
    if (lstat(ZBNorm(path).fileSystemRepresentation, &st) != 0) return NO;
    return (st.st_flags & UF_IMMUTABLE) != 0 || (st.st_mode & 0222) == 0;
}

BOOL ZBSetFrozen(NSString *path, BOOL frozen) {
    NSString *p = ZBNorm(path);
    struct stat st;
    if (lstat(p.fileSystemRepresentation, &st) != 0) return NO;
    if (frozen) {
        chmod(p.fileSystemRepresentation, st.st_mode & ~0222);
        int rc = chflags(p.fileSystemRepresentation, UF_IMMUTABLE);
        if (rc != 0) {
            int fd = open(p.fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
            if (fd >= 0) { fchflags(fd, UF_IMMUTABLE); close(fd); }
        }
        lstat(p.fileSystemRepresentation, &st);
        return (st.st_flags & UF_IMMUTABLE) != 0;
    } else {
        int rc = chflags(p.fileSystemRepresentation, 0);
        if (rc != 0) {
            int fd = open(p.fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
            if (fd >= 0) { fchflags(fd, 0); close(fd); }
        }
        chmod(p.fileSystemRepresentation, (st.st_mode & 0777) | 0200);
        lstat(p.fileSystemRepresentation, &st);
        return (st.st_flags & UF_IMMUTABLE) == 0 && (st.st_mode & 0222) != 0;
    }
}

@implementation ZBBackend {
    NSMutableDictionary<NSString *, NSNumber *> *_grantCache;
    NSMutableDictionary<NSString *, NSString *> *_containerCache;
    NSString *_lastRoute;
}

+ (instancetype)shared {
    static ZBBackend *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inst = [ZBBackend new]; });
    return inst;
}

- (instancetype)init {
    if ((self = [super init])) {
        _grantCache = [NSMutableDictionary dictionary];
        _containerCache = [NSMutableDictionary dictionary];
        _lastRoute = @"none";
    }
    return self;
}

- (int64_t)grantAccess:(NSString *)rawPath {
    NSString *p = ZBNorm(rawPath);
    if (p.length == 0) return -1;
    @synchronized (self) {
        for (NSString *k in _grantCache) {
            if ([p isEqualToString:k] || [p hasPrefix:[k stringByAppendingString:@"/"]]) {
                return _grantCache[k].longLongValue;
            }
        }
        NSString *method = nil;
        int64_t h = WCGrantAccess(p, &method);
        if (h < 0) {
            method = nil;
            h = WCHotd0gGrant(p, &method);
        }
        if (h < 0) return -1;
        _grantCache[p] = @(h);
        _lastRoute = method.length ? method : @"hotd0g";
        return h;
    }
}

- (void)releaseAccess:(int64_t)handle {
    // Keep the grant alive for the whole process (same as upstream behavior).
    (void)handle;
}

- (void)resetGrantCache {
    @synchronized (self) {
        [_grantCache removeAllObjects];
        [_containerCache removeAllObjects];
        _lastRoute = @"none";
    }
    WCHotd0gReset();
}

- (BOOL)isWorseQueryOnly {
    return WCEscaperMethodSelected() == WCEscaperMethodWorseQuery;
}

- (NSString *)lastRoute {
    @synchronized (self) { return _lastRoute ?: @"none"; }
}

- (NSArray<NSDictionary<NSString *, id> *> *)grantedEntries {
    NSMutableArray *out = [NSMutableArray array];
    @synchronized (self) {
        for (NSString *k in _grantCache) [out addObject:@{@"path": k, @"handle": _grantCache[k]}];
    }
    return out;
}

- (NSDictionary<NSString *, id> *)probeSandboxStatus {
    BOOL ok = WCEscaperMethodSelected() == WCEscaperMethodHotd0g ? WCHotd0gCanReach(@"/private/var/mobile/Containers") : YES;
    return @{@"ok": @(ok), @"route": self.lastRoute};
}

- (NSDictionary<NSString *, id> *)hotd0gPrereqStatus {
    return @{@"ok": @YES, @"detail": @"handled by WCSandbox"};
}

- (NSString *)debugLogPath {
    return [[NSHomeDirectory() stringByAppendingPathComponent:@"Documents"] stringByAppendingPathComponent:@"gs_debug.log"];
}

- (NSArray<NSString *> *)entitledAppGroups { return WCEntitledAppGroups(); }

- (NSDictionary<NSString *, id> *)signatureIdentityStatus { return @{}; }

- (NSString *)resolvedAppGroup { return WCResolvedAppGroup(); }

- (BOOL)container:(NSString *)container belongsToBundle:(NSString *)bundleID {
    if (!container.length || !bundleID.length) return NO;
    NSString *meta = [container stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"];
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:meta];
    id ident = dict[@"MCMMetadataIdentifier"];
    return [ident isKindOfClass:NSString.class] && [ident isEqualToString:bundleID];
}

- (NSString *)containerForBundle:(NSString *)bundleID log:(NSMutableString *)log {
    if (!bundleID.length) return nil;
    @synchronized (self) {
        NSString *cached = _containerCache[bundleID];
        if (cached.length && [self container:cached belongsToBundle:bundleID]) return cached;
    }
    NSArray<NSString *> *containers = WCAllAppDataContainers(log);
    for (NSString *c in containers) {
        if ([self container:c belongsToBundle:bundleID]) {
            @synchronized (self) { _containerCache[bundleID] = c; }
            return c;
        }
    }
    if (log) [log appendFormat:@"未找到 %@ 的数据容器。\n", bundleID];
    return nil;
}

- (NSString *)fastContainerForBundle:(NSString *)bundleID log:(NSMutableString *)log {
    return [self containerForBundle:bundleID log:log];
}

- (NSString *)diagnostic {
    return [NSString stringWithFormat:@"GS adapter over WCSandbox route=%@ handles=%lu",
            self.lastRoute, (unsigned long)self.grantedEntries.count];
}

@end
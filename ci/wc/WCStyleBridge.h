//
//  WCStyleBridge.h
//  微信风格开关：Swift 与底层沙盒/实验引擎之间的薄封装。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface WCStyleBridge : NSObject

/// 当前通道：0 = hotd0g 新通道（默认），1 = worse_query 兼容通道。
+ (NSInteger)selectedChannel NS_SWIFT_NAME(selectedChannel());
+ (void)setChannel:(NSInteger)channel NS_SWIFT_NAME(setChannel(_:));

/// 扫描本机所有微信容器中的 mmexpt 目录。
+ (NSArray<NSString *> *)findExperimentDirs NS_SWIFT_NAME(findExperimentDirs());

/// 为目标路径申请/释放沙盒扩展。
+ (int64_t)grant:(NSString *)path NS_SWIFT_NAME(grant(_:));
+ (void)release:(int64_t)handle NS_SWIFT_NAME(release(_:));

/// 锁定/解锁 mmexpt 缓存文件（UF_IMMUTABLE）。
+ (BOOL)setCacheLocked:(NSString *)dir locked:(BOOL)locked
    NS_SWIFT_NAME(setCacheLocked(_:locked:));

+ (BOOL)isWeChatRunning NS_SWIFT_NAME(isWeChatRunning());

/// 读取单个实验键的当前状态。返回字段：exists/value/exptId/item/log。
+ (NSDictionary<NSString *, id> *)stateForKey:(NSString *)key
                                          dir:(NSString *)dir
    NS_SWIFT_NAME(state(forKey:inDirectory:));

/// 写入一个实验键目标值。返回 ok/log。
+ (NSDictionary<NSString *, id> *)writeKey:(NSString *)key
                                     value:(NSString *)value
                                       dir:(NSString *)dir
    NS_SWIFT_NAME(write(key:value:inDirectory:));

/// 按原始快照还原；itemBase64 为空且 exptId 为空时移除该键。返回 ok/log。
+ (NSDictionary<NSString *, id> *)restoreKey:(NSString *)key
                                     exptId:(nullable NSString *)exptId
                                 itemBase64:(nullable NSString *)itemBase64
                                        dir:(NSString *)dir
    NS_SWIFT_NAME(restore(key:exptId:itemBase64:inDirectory:));

@end

NS_ASSUME_NONNULL_END

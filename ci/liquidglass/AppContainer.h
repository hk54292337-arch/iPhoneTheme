//
//  AppContainer.h
//  AppContainer for multi-app Liquid Glass switches.
//  Adapted from zhosix/LiquidGlassHelper (GPL-3.0) to reuse iPhoneTheme's existing hotd0g/WCSandbox layer.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Enumerate app data containers reachable through the existing hotd0g/WCSandbox layer.
NSArray<NSString *> *WCAllAppDataContainers(NSMutableString *_Nullable log);

/// Find and cache a container containing one of the marker groups.
NSString *_Nullable WCAppContainerFind(NSString *cacheKey,
                                       NSArray<NSArray<NSString *> *> *markerGroups,
                                       NSMutableString *_Nullable log);

NS_ASSUME_NONNULL_END

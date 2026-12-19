//
//  GSAdapter.h
//  Swift-facing bridge for the extra Liquid Glass app modules ported from GlassForSlabs.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Keys: "wecom", "bili", "biliIntl", "dp", "jd", "x", "tiktok".
/// Returns @{ @"available": NSNumber, @"enabled": NSNumber, @"message": NSString, @"log": NSString }.
NSDictionary<NSString *, id> *GSInspectApp(NSString *key);

/// Applies (enable/disable/restore) the switch for the given app key.
NSDictionary<NSString *, id> *GSApplyApp(NSString *key, BOOL enabled);

NS_ASSUME_NONNULL_END
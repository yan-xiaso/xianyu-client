#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Mirrors the reference mod's 「过异常」 module: an NSURLProtocol that cancels
/// the handful of client->server reporting endpoints whose responses make the
/// game flag the account ("数据异常"). Nothing in the game is modified.
@interface XYZRequestFilter : NSObject

/// Registers the protocol and patches the session configuration factories.
/// Safe to call more than once.
+ (void)install;

+ (BOOL)isEnabled;
+ (void)setEnabled:(BOOL)enabled;

/// How many requests have been cancelled since launch.
+ (NSUInteger)cancelCount;

+ (NSString *)statusSummary;

@end

NS_ASSUME_NONNULL_END
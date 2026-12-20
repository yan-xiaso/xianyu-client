#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Mirrors the reference mod's 「过异常」 module: an NSURLProtocol that cancels
/// the handful of client->server reporting endpoints whose responses make the
/// game flag the account ("数据异常"). Nothing in the game is modified.
@interface XYZRequestFilter : NSObject

/// Registers the protocol, patches the session configuration factories and
/// session creation entry points, and installs the read-only task observer.
/// Safe to call more than once.
+ (void)install;

+ (BOOL)isEnabled;
+ (void)setEnabled:(BOOL)enabled;

/// How many requests have been cancelled since launch.
+ (NSUInteger)cancelCount;

+ (NSString *)statusSummary;

/// v40.0.85/86 diagnostics: for the given window, append redacted lines
/// (method + host + redacted path, no query/headers/body) to the trace log for
/// every request seen by the injected protocol and every resumed NSURLSession
/// task. Resets the per-window line budget. No filtering change here.
+ (void)watchRequestsForSeconds:(NSTimeInterval)seconds;

/// v40.0.86 diagnostics: extend the current observation deadline (e.g. when the
/// mod panel closes and the game becomes visible) without starting a new window
/// or resetting the line budget unless the previous window had already expired.
+ (void)extendRequestWatchForSeconds:(NSTimeInterval)seconds;

@end

NS_ASSUME_NONNULL_END
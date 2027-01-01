//
//  XYZLicenseManager.h
//  Offline license + guest-trial gate for the ItemGrant mod.
//  Drop into your tweak/dylib target (ARC or add -fobjc-arc).
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, XYZLicenseMode) {
    XYZLicenseModeNone    = 0,  // no license, guest trial expired
    XYZLicenseModeGuest   = 1,  // local guest trial
    XYZLicenseModeOffline = 2,  // signed offline license in Keychain
    XYZLicenseModeOnline  = 3,  // verified by /api/activate this session
};

extern NSString *const XYZLicenseErrorDomain;

typedef NS_ENUM(NSInteger, XYZLicenseErrorCode) {
    XYZLicenseErrorBadFormat          = 1,
    XYZLicenseErrorPublicKeyMissing   = 2,
    XYZLicenseErrorBadSignature       = 3,
    XYZLicenseErrorWrongApp           = 4,
    XYZLicenseErrorWrongDevice        = 5,
    XYZLicenseErrorExpired            = 6,
};

@interface XYZLicenseManager : NSObject

+ (instancetype)shared;

/// Licensing endpoint (obfuscated in the binary).
+ (NSString *)serverURL;

/// Ephemeral NSURLSession with Root CA SPKI TLS pinning for all licensing & bundle APIs.
+ (NSURLSession *)pinnedSession;

/// YES when the last successful server check is within the 10-minute window.
/// Grants are refused when this is NO, even with a valid offline license.
- (BOOL)hasFreshOnlineCheck;

/// Force an immediate heartbeat (also runs automatically every few minutes
/// and when the app returns to the foreground).
- (void)refreshHeartbeat;

/// Current effective authorization level.
@property (nonatomic, readonly) XYZLicenseMode mode;

/// Stable install id used for device binding (Keychain-backed, survives reinstall).
@property (nonatomic, copy, readonly) NSString *stableDeviceID;

/// Feature gate used by the UI / GrantStandardAuth. Never trust a bare BOOL.
- (BOOL)hasFeature:(NSString *)feature;

/// Guest trial may only grant item 2 (gold). Licensed users may grant anything.
- (BOOL)canGrantItemID:(int)itemID;

/// Install a compact license token: base64url(payload).base64url(ECDSA-P256-DER).
- (BOOL)installOfflineLicense:(NSString *)token error:(NSError * _Nullable * _Nullable)error;

/// Called after a successful online /api/activate. Kept in memory for this session.
- (void)markOnlineVerifiedWithFeatures:(NSArray<NSString *> *)features;

/// Start (or resume) the local guest trial. Safe to call on every launch.
- (void)startGuestTrial;

/// Remove the offline license and online grant, fall back to guest state.
- (void)clearLicense;

/// Human-readable license validity: "永久有效", "剩余 12 天 3 小时",
/// "宽限期" or "已过期". Empty when there is no offline license.
@property (nonatomic, readonly, copy) NSString *licenseRemainingDescription;

/// Seconds left in the 2-hour guest trial (0 when expired).
@property (nonatomic, readonly) NSInteger guestSecondsRemaining;

/// Human-readable remaining time, e.g. "1 小时 23 分" or "8 分钟".
@property (nonatomic, readonly, copy) NSString *guestRemainingDescription;

/// Local trusted time: server offset + monotonic-clock anti-rollback.
@property (nonatomic, readonly) NSTimeInterval trustedNow;

/// Feed server_time - client_time from /api/init or /api/heartbeat.
- (void)setServerTimeOffset:(NSTimeInterval)offset;

/// Stored Keychain offline license token (nil in guest/unlicensed mode).
- (NSString * _Nullable)storedLicenseToken;

/// Handle server revocation/expiry/mismatch error codes uniformly.
- (void)handleServerInvalidationCode:(NSString * _Nullable)code;

/// Record a verified server timestamp from signed server responses.
- (void)noteVerifiedServerTime:(double)serverTime;

@end

NS_ASSUME_NONNULL_END

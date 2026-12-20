//
//  XYZLicenseManager.m
//

#import "XYZLicenseManager.h"
#import "XYZLicensePublicKey.h"
#import <Security/Security.h>
#import <UIKit/UIKit.h>
#import <math.h>

NSString *const XYZLicenseErrorDomain = @"XYZLicenseErrorDomain";

static NSString *const kXYZService     = @"com.joym.legendhero.ItemGrant.License";
static NSString *const kXYZAccLicense  = @"offline_license";
static NSString *const kXYZAccGuest    = @"guest_state";
static NSString *const kXYZAccDevice   = @"device_id";
static NSString *const kXYZAccClock    = @"clock_anchor";
static NSString *const kXYZAccOnlineAt = @"online_checked_at";

#ifndef kXYZLicenseAppID
#define kXYZLicenseAppID @"com.joym.legendhero.ox"
#endif
static NSString *const kXYZAppID       = kXYZLicenseAppID;
static const NSTimeInterval kXYZClockSkew  = 300;                 // 5 min
static const NSTimeInterval kXYZGuestTrial = 2 * 60 * 60;         // 2 hours
static const NSTimeInterval kXYZHeartbeat  = 180;                 // check every 3 min
static const NSTimeInterval kXYZOfflineMax = 10 * 60;             // hard stop after 10 min offline

static NSError *XYZMakeError(XYZLicenseErrorCode code, NSString *msg) {
    return [NSError errorWithDomain:XYZLicenseErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: msg ?: @"license error"}];
}

#pragma mark - Keychain

static NSData *XYZKCRead(NSString *account) {
    NSDictionary *query = @{
        (id)kSecClass:       (id)kSecClassGenericPassword,
        (id)kSecAttrService: kXYZService,
        (id)kSecAttrAccount: account,
        (id)kSecReturnData:  @YES,
        (id)kSecMatchLimit:  (id)kSecMatchLimitOne,
    };
    CFTypeRef result = NULL;
    OSStatus st = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (st != errSecSuccess || result == NULL) return nil;
    return CFBridgingRelease(result);
}

static BOOL XYZKCWrite(NSString *account, NSData *data) {
    if (!data) return NO;
    NSDictionary *base = @{
        (id)kSecClass:       (id)kSecClassGenericPassword,
        (id)kSecAttrService: kXYZService,
        (id)kSecAttrAccount: account,
    };
    SecItemDelete((__bridge CFDictionaryRef)base);

    NSMutableDictionary *add = [base mutableCopy];
    add[(id)kSecValueData]   = data;
    add[(id)kSecAttrAccessible] = (id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    return SecItemAdd((__bridge CFDictionaryRef)add, NULL) == errSecSuccess;
}

static void XYZKCDelete(NSString *account) {
    NSDictionary *query = @{
        (id)kSecClass:       (id)kSecClassGenericPassword,
        (id)kSecAttrService: kXYZService,
        (id)kSecAttrAccount: account,
    };
    SecItemDelete((__bridge CFDictionaryRef)query);
}

#pragma mark - Base64URL

static NSData *XYZBase64URLDecode(NSString *s) {
    if (s.length == 0) return nil;
    NSMutableString *m = [s mutableCopy];
    [m replaceOccurrencesOfString:@"-" withString:@"+" options:0 range:NSMakeRange(0, m.length)];
    [m replaceOccurrencesOfString:@"_" withString:@"/" options:0 range:NSMakeRange(0, m.length)];
    while (m.length % 4 != 0) [m appendString:@"="];
    return [[NSData alloc] initWithBase64EncodedString:m options:0];
}

#pragma mark -

@interface XYZLicenseManager ()
@property (nonatomic, copy)   NSDictionary *license;
@property (nonatomic, copy)   NSSet<NSString *> *onlineFeatures;
@property (nonatomic, copy)   NSDictionary *guestState;
@property (nonatomic)         BOOL guestActive;
@property (nonatomic)         NSTimeInterval serverOffset;
@property (nonatomic)         BOOL clockMigrationPending;
@property (nonatomic, strong) NSTimer *heartbeatTimer;
- (void)completeClockMigrationIfNeeded;
@end

@implementation XYZLicenseManager

+ (instancetype)shared {
    static XYZLicenseManager *manager;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        manager = [[XYZLicenseManager alloc] init];
    });
    return manager;
}

+ (NSString *)serverURL {
    static NSString *url;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        static const uint8_t enc[] = {
            0x35, 0x91, 0x26, 0xfd, 0xdb, 0x1c, 0x83, 0x3e, 0xca, 0xa5,
            0x04, 0xda, 0x3e, 0x66, 0xbd, 0x46, 0xd8, 0xfb, 0x41, 0xd3,
        };
        static const uint8_t key[] = { 0x5A, 0xC3, 0x17, 0xE9, 0x2B, 0x84, 0x6D, 0xF1 };
        uint8_t buf[sizeof(enc)];
        for (size_t i = 0; i < sizeof(enc); i++) {
            buf[i] = (uint8_t)(enc[i] ^ key[i % sizeof(key)] ^ (uint8_t)((i * 31 + 7) & 0xFF));
        }
        url = [[NSString alloc] initWithBytes:buf length:sizeof(buf) encoding:NSUTF8StringEncoding] ?: @"";
    });
    return url;
}

- (instancetype)init {
    if ((self = [super init])) {
        _onlineFeatures = [NSSet set];
        // Trigger legacy clock-anchor migration before reading the stored
        // license, so a polluted anchor can never be used for expiry checks.
        (void)[self trustedNow];
        [self loadStoredLicense];
        [self refreshGuestState];
        [self startHeartbeat];
    }
    return self;
}

#pragma mark - Public state

- (XYZLicenseMode)mode {
    @synchronized (self) {
        if (self.onlineFeatures.count > 0) return XYZLicenseModeOnline;
        if (self.license)                  return XYZLicenseModeOffline;
        if (self.guestActive)              return XYZLicenseModeGuest;
        return XYZLicenseModeNone;
    }
}

- (NSString *)stableDeviceID {
    @synchronized (self) {
        NSData *data = XYZKCRead(kXYZAccDevice);
        if (data.length > 0) {
            NSString *s = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            if (s.length > 0) return s;
        }
        NSString *idfv = [[[UIDevice currentDevice] identifierForVendor] UUIDString];
        NSString *device = idfv.length > 0 ? idfv : NSUUID.UUID.UUIDString;
        XYZKCWrite(kXYZAccDevice, [device dataUsingEncoding:NSUTF8StringEncoding]);
        return device;
    }
}

- (BOOL)hasFeature:(NSString *)feature {
    if (feature.length == 0) return NO;
    @synchronized (self) {
        if ([self.onlineFeatures containsObject:feature]) return YES;

        if (self.license) {
            NSArray *features = self.license[@"features"];
            if ([features isKindOfClass:[NSArray class]] && [features containsObject:feature]) {
                return YES;
            }
        }

        // Guest whitelist is intentionally narrow; batch grant stays paid.
        static NSSet *guestFeatures;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            guestFeatures = [NSSet setWithArray:@[@"itemgrant"]];
        });
        if (self.guestActive && [guestFeatures containsObject:feature]) return YES;
    }
    return NO;
}

- (BOOL)canGrantItemID:(int)itemID {
    // Hard requirement: the client must have reached the licensing server
    // within the last 10 minutes, regardless of license type.
    if (![self hasFreshOnlineCheck]) return NO;

    @synchronized (self) {
        if ([self.onlineFeatures containsObject:@"itemgrant"]) return YES;

        if (self.license) {
            NSArray *features = self.license[@"features"];
            if ([features isKindOfClass:[NSArray class]] && [features containsObject:@"itemgrant"]) {
                return YES;
            }
        }

        // Guest trial is deliberately narrow: gold only (item ID 2).
        if (self.guestActive) return itemID == 2;
    }
    return NO;
}

#pragma mark - Online heartbeat

- (BOOL)hasFreshOnlineCheck {
    if (self.clockMigrationPending) return NO;
    NSData *data = XYZKCRead(kXYZAccOnlineAt);
    if (data.length == 0) return NO;
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSTimeInterval at = text.doubleValue;
    if (at <= 0) return NO;

    NSTimeInterval elapsed = self.trustedNow - at;
    // A timestamp far in the future means the clock or server offset changed
    // across launches; require a fresh check instead of trusting it.
    if (elapsed < -kXYZClockSkew) return NO;
    return elapsed <= kXYZOfflineMax;
}

- (void)markOnlineCheckFresh {
    if (self.clockMigrationPending) return;
    NSString *text = [NSString stringWithFormat:@"%.0f", self.trustedNow];
    XYZKCWrite(kXYZAccOnlineAt, [text dataUsingEncoding:NSUTF8StringEncoding]);
}

- (void)startHeartbeat {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self startHeartbeat]; });
        return;
    }
    if (self.heartbeatTimer) return;

    __weak typeof(self) weakSelf = self;
    self.heartbeatTimer = [NSTimer scheduledTimerWithTimeInterval:kXYZHeartbeat
                                                         repeats:YES
                                                           block:^(NSTimer * _Nonnull timer) {
        [weakSelf refreshHeartbeat];
    }];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applicationDidBecomeActive:)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [weakSelf refreshHeartbeat]; });
}

- (void)applicationDidBecomeActive:(NSNotification *)notification {
    [self refreshHeartbeat];
}

- (void)refreshHeartbeat {
    NSString *base = [XYZLicenseManager serverURL];
    if (base.length == 0) return;

    NSURL *url = [[NSURL URLWithString:base] URLByAppendingPathComponent:@"api/heartbeat"];
    if (!url) return;

    NSData *licenseData = XYZKCRead(kXYZAccLicense);
    NSString *token = licenseData ? [[NSString alloc] initWithData:licenseData encoding:NSUTF8StringEncoding] : nil;

    NSMutableDictionary *body = [@{ @"device_id": self.stableDeviceID, @"version": @"1.0.0" } mutableCopy];
    if (token.length > 0) body[@"license"] = token;

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 8;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];

    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) return; // stay inside the existing 10-minute window

        NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;

        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;

            if (http.statusCode == 200) {
                double serverTime = [json[@"server_time"] doubleValue];
                if (serverTime > 0 && isfinite(serverTime)) {
                    [self setServerTimeOffset:serverTime - [[NSDate date] timeIntervalSince1970]];
                    [self completeClockMigrationIfNeeded];
                }
                [self markOnlineCheckFresh];
                return;
            }

            // Any HTTP response proves connectivity. Only drop the local
            // license when the server explicitly says it is invalid; a 404
            // NOT_FOUND can simply mean an older server without /heartbeat.
            NSString *code = json[@"code"];
            NSSet<NSString *> *invalidCodes = [NSSet setWithArray:@[
                @"INVALID_LICENSE", @"LICENSE_REVOKED",
                @"LICENSE_EXPIRED", @"DEVICE_MISMATCH",
            ]];
            if (code && [invalidCodes containsObject:code]) {
                [self clearLicense];
            }
            if (http.statusCode > 0) {
                [self markOnlineCheckFresh];
            }
        });
    }];
    [task resume];
}

- (void)markOnlineVerifiedWithFeatures:(NSArray<NSString *> *)features {
    @synchronized (self) {
        self.onlineFeatures = [NSSet setWithArray:features ?: @[]];
    }
    [self completeClockMigrationIfNeeded];
    [self markOnlineCheckFresh];
}

#pragma mark - Offline license

- (BOOL)installOfflineLicense:(NSString *)token error:(NSError **)error {
    if (self.clockMigrationPending) {
        if (error) *error = XYZMakeError(XYZLicenseErrorBadFormat, @"时间校准中，请先完成一次联网验证后再安装卡密");
        return NO;
    }
    NSDictionary *payload = [self verifyToken:token error:error];
    if (!payload) return NO;

    XYZKCWrite(kXYZAccLicense, [token dataUsingEncoding:NSUTF8StringEncoding]);
    @synchronized (self) {
        self.license = payload;
    }
    // Redeeming just proved connectivity; start the 10-minute window now.
    [self markOnlineCheckFresh];
    return YES;
}

- (void)loadStoredLicense {
    if (self.clockMigrationPending) return;
    NSData *data = XYZKCRead(kXYZAccLicense);
    if (data.length == 0) return;
    NSString *token = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSDictionary *payload = [self verifyToken:token error:NULL];
    if (payload) {
        self.license = payload;
    } else {
        XYZKCDelete(kXYZAccLicense); // expired/tampered/wrong device
    }
}

- (void)clearLicense {
    XYZKCDelete(kXYZAccLicense);
    @synchronized (self) {
        self.license = nil;
        self.onlineFeatures = [NSSet set];
    }
    [self refreshGuestState];
}

- (SecKeyRef)copyPublicKey CF_RETURNS_RETAINED {
#if !kXYZLicensePublicKeyConfigured
    return NULL;
#else
    NSData *keyData = [NSData dataWithBytes:kXYZLicensePublicKeyBytes
                                     length:sizeof(kXYZLicensePublicKeyBytes)];
    if (keyData.length != 65 || ((const uint8_t *)keyData.bytes)[0] != 0x04) return NULL;

    NSDictionary *attrs = @{
        (id)kSecAttrKeyType:       (id)kSecAttrKeyTypeECSECPrimeRandom,
        (id)kSecAttrKeyClass:      (id)kSecAttrKeyClassPublic,
        (id)kSecAttrKeySizeInBits: @256,
    };
    return SecKeyCreateWithData((__bridge CFDataRef)keyData,
                                (__bridge CFDictionaryRef)attrs,
                                NULL);
#endif
}

- (NSDictionary *)verifyToken:(NSString *)token error:(NSError **)error {
    NSArray<NSString *> *parts = [token componentsSeparatedByString:@"."];
    if (parts.count != 2 || parts[0].length == 0 || parts[1].length == 0) {
        if (error) *error = XYZMakeError(XYZLicenseErrorBadFormat, @"license must be payload.signature");
        return nil;
    }

    NSData *payloadData = XYZBase64URLDecode(parts[0]);
    NSData *signatureData = XYZBase64URLDecode(parts[1]);
    if (!payloadData || !signatureData) {
        if (error) *error = XYZMakeError(XYZLicenseErrorBadFormat, @"invalid base64url");
        return nil;
    }

    SecKeyRef publicKey = [self copyPublicKey];
    if (!publicKey) {
        if (error) *error = XYZMakeError(XYZLicenseErrorPublicKeyMissing,
                                         @"run license_tool.js keygen and rebuild");
        return nil;
    }

    BOOL ok = SecKeyVerifySignature(publicKey,
                                    kSecKeyAlgorithmECDSASignatureMessageX962SHA256,
                                    (__bridge CFDataRef)payloadData,
                                    (__bridge CFDataRef)signatureData,
                                    NULL);
    CFRelease(publicKey);
    if (!ok) {
        if (error) *error = XYZMakeError(XYZLicenseErrorBadSignature, @"signature mismatch");
        return nil;
    }

    NSDictionary *payload = [NSJSONSerialization JSONObjectWithData:payloadData options:0 error:NULL];
    if (![payload isKindOfClass:[NSDictionary class]]) {
        if (error) *error = XYZMakeError(XYZLicenseErrorBadFormat, @"payload is not JSON");
        return nil;
    }

    if ([payload[@"v"] integerValue] != 1 ||
        ![payload[@"app"] isEqual:kXYZAppID]) {
        if (error) *error = XYZMakeError(XYZLicenseErrorWrongApp, @"license belongs to another app");
        return nil;
    }

    NSString *device = payload[@"device"];
    if (![device isEqualToString:@"*"] && ![device isEqualToString:self.stableDeviceID]) {
        if (error) *error = XYZMakeError(XYZLicenseErrorWrongDevice, @"license bound to another device");
        return nil;
    }

    NSArray *features = payload[@"features"];
    if (![features isKindOfClass:[NSArray class]] || features.count == 0) {
        if (error) *error = XYZMakeError(XYZLicenseErrorBadFormat, @"missing features");
        return nil;
    }

    double issuedAt = [payload[@"iat"] doubleValue];
    if (issuedAt > self.trustedNow + 24 * 60 * 60) {
        if (error) *error = XYZMakeError(XYZLicenseErrorBadFormat, @"license issued in the future");
        return nil;
    }

    double expireAt = [payload[@"exp"] doubleValue];
    double grace = [payload[@"grace"] doubleValue];
    if (expireAt > 0 && self.trustedNow > expireAt + grace) {
        if (error) *error = XYZMakeError(XYZLicenseErrorExpired, @"license expired");
        return nil;
    }

    return payload;
}

#pragma mark - Guest trial

- (void)startGuestTrial {
    [self refreshGuestState];
}

- (void)refreshGuestState {
    if (self.clockMigrationPending) {
        @synchronized (self) {
            self.guestState = nil;
            self.guestActive = NO;
        }
        return;
    }
    NSTimeInterval now = self.trustedNow;

    NSData *data = XYZKCRead(kXYZAccGuest);
    NSMutableDictionary *g = nil;
    if (data.length > 0) {
        id obj = [NSJSONSerialization JSONObjectWithData:data
                                                 options:NSJSONReadingMutableContainers
                                                   error:NULL];
        if ([obj isKindOfClass:[NSMutableDictionary class]]) g = obj;
    }

    // State written under the old 3-day policy gets one fresh 2-hour trial.
    if (g && [g[@"policy"] integerValue] != 2) g = nil;

    if (!g) {
        g = [@{
            @"guest_id":  NSUUID.UUID.UUIDString,
            @"start":     @(now),
            @"end":       @(now + kXYZGuestTrial),
            @"last_seen": @(now),
            @"uses":      @0,
            @"policy":    @2,
        } mutableCopy];
    } else {
        NSTimeInterval lastSeen = [g[@"last_seen"] doubleValue];
        if (now + kXYZClockSkew < lastSeen) {
            // Clock rolled back: do not grant extra trial time.
            g[@"end"] = @(MIN([g[@"end"] doubleValue], now));
        }
        g[@"last_seen"] = @(MAX(now, lastSeen));
    }

    // Enforce the current 2-hour policy even for state written by older builds.
    NSTimeInterval start = [g[@"start"] doubleValue];
    if (start > 0) {
        g[@"end"] = @(MIN([g[@"end"] doubleValue], start + kXYZGuestTrial));
    }

    XYZKCWrite(kXYZAccGuest, [NSJSONSerialization dataWithJSONObject:g options:0 error:NULL]);
    @synchronized (self) {
        self.guestState = g;
        self.guestActive = (now < [g[@"end"] doubleValue]);
    }
}

- (NSString *)licenseRemainingDescription {
    @synchronized (self) {
        if (!self.license) return @"";

        double exp = [self.license[@"exp"] doubleValue];
        double grace = [self.license[@"grace"] doubleValue];
        if (exp <= 0) return @"永久有效";

        double now = self.trustedNow;
        double left = exp - now;
        if (left <= 0) {
            return (now <= exp + grace) ? @"宽限期" : @"已过期";
        }

        NSInteger seconds = (NSInteger)ceil(left);
        NSInteger days = seconds / 86400;
        NSInteger hours = (seconds % 86400) / 3600;
        NSInteger minutes = (seconds % 3600) / 60;
        if (days > 0) {
            return [NSString stringWithFormat:@"剩余 %ld 天 %ld 小时", (long)days, (long)hours];
        }
        if (hours > 0) {
            return [NSString stringWithFormat:@"剩余 %ld 小时 %ld 分", (long)hours, (long)minutes];
        }
        return [NSString stringWithFormat:@"剩余 %ld 分钟", (long)MAX(1, minutes)];
    }
}

- (NSInteger)guestSecondsRemaining {
    @synchronized (self) {
        if (!self.guestActive) return 0;
        NSTimeInterval left = [self.guestState[@"end"] doubleValue] - self.trustedNow;
        if (left <= 0) return 0;
        return (NSInteger)ceil(left);
    }
}

- (NSString *)guestRemainingDescription {
    NSInteger seconds = [self guestSecondsRemaining];
    if (seconds <= 0) return @"已结束";
    NSInteger hours = seconds / 3600;
    NSInteger minutes = (seconds % 3600) / 60;
    if (hours > 0) {
        return [NSString stringWithFormat:@"%ld 小时 %ld 分", (long)hours, (long)minutes];
    }
    return [NSString stringWithFormat:@"%ld 分钟", (long)MAX(1, minutes)];
}

#pragma mark - Trusted clock

- (NSTimeInterval)trustedNow {
    NSTimeInterval wall = [[NSDate date] timeIntervalSince1970];
    NSTimeInterval uptime = NSProcessInfo.processInfo.systemUptime;

    if (self.clockMigrationPending) {
        // Legacy anchor migration is waiting for a server-confirmed time.
        // Never expose the polluted anchor; use plain wall + known offset and
        // keep hasFreshOnlineCheck/features blocked until confirmation.
        return wall + self.serverOffset;
    }

    NSTimeInterval trusted = wall;
    NSData *data = XYZKCRead(kXYZAccClock);
    BOOL haveAnchor = NO;
    BOOL v2 = NO;
    NSTimeInterval anchorWall = 0;
    NSTimeInterval anchorUptime = 0;
    if (data.length > 0) {
        NSDictionary *anchor = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        if ([anchor isKindOfClass:[NSDictionary class]]) {
            haveAnchor = YES;
            v2 = ([anchor[@"v"] integerValue] == 2);
            anchorWall = [anchor[@"wall"] doubleValue];
            anchorUptime = [anchor[@"uptime"] doubleValue];
            if (!isfinite(anchorWall) || anchorWall <= 0 || !isfinite(anchorUptime) || anchorUptime < 0) {
                v2 = NO;
                anchorWall = 0;
                anchorUptime = 0;
            }
        }
    }

    if (v2) {
        if (uptime >= anchorUptime) {
            // Same boot: wall + elapsed monotonic time.
            trusted = MAX(wall, anchorWall + (uptime - anchorUptime));
        } else {
            // Rebooted: monotonic clock reset, never go below last seen wall time.
            trusted = MAX(wall, anchorWall);
        }
    } else if (haveAnchor) {
        // Legacy (pre-v2) anchor: its wall value contains compounded
        // serverOffset from the old formula. Always drop the possibly skewed
        // online timestamp. If the old anchor is ahead of wall, defer license
        // use until a server-confirmed heartbeat (no polluted value exposed).
        XYZKCDelete(kXYZAccOnlineAt);
        if (anchorWall > wall) {
            self.clockMigrationPending = YES;
            return wall + self.serverOffset;
        }
        trusted = wall;
    }

    NSTimeInterval result = trusted + self.serverOffset;
    if (!isfinite(result) || result < 0) result = wall;
    NSDictionary *next = @{
        @"v":      @2,
        @"wall":   @(MAX(wall, trusted)),
        @"uptime": @(uptime),
    };
    XYZKCWrite(kXYZAccClock, [NSJSONSerialization dataWithJSONObject:next options:0 error:NULL]);
    return result;
}

- (void)completeClockMigrationIfNeeded {
    if (!self.clockMigrationPending) return;
    self.clockMigrationPending = NO;
    NSTimeInterval wall = [[NSDate date] timeIntervalSince1970];
    NSTimeInterval uptime = NSProcessInfo.processInfo.systemUptime;
    NSDictionary *anchor = @{ @"v": @2, @"wall": @(wall), @"uptime": @(uptime) };
    XYZKCWrite(kXYZAccClock, [NSJSONSerialization dataWithJSONObject:anchor options:0 error:NULL]);
    [self loadStoredLicense];
    [self refreshGuestState];
}

- (void)setServerTimeOffset:(NSTimeInterval)offset {
    if (!isfinite(offset)) return;
    @synchronized (self) {
        self.serverOffset = offset;
    }
}

@end

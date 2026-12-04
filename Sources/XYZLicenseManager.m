//
//  XYZLicenseManager.m
//

#import "XYZLicenseManager.h"
#import "XYZLicensePublicKey.h"
#import <Security/Security.h>
#import <UIKit/UIKit.h>

NSString *const XYZLicenseErrorDomain = @"XYZLicenseErrorDomain";

static NSString *const kXYZService     = @"com.joym.legendhero.ItemGrant.License";
static NSString *const kXYZAccLicense  = @"offline_license";
static NSString *const kXYZAccGuest    = @"guest_state";
static NSString *const kXYZAccDevice   = @"device_id";
static NSString *const kXYZAccClock    = @"clock_anchor";

#ifndef kXYZLicenseAppID
#define kXYZLicenseAppID @"com.joym.legendhero.ox"
#endif
static NSString *const kXYZAppID       = kXYZLicenseAppID;
static const NSTimeInterval kXYZClockSkew  = 300;                 // 5 min
static const NSTimeInterval kXYZGuestTrial = 3 * 24 * 60 * 60;    // 3 days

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

- (instancetype)init {
    if ((self = [super init])) {
        _onlineFeatures = [NSSet set];
        [self loadStoredLicense];
        [self refreshGuestState];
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

- (void)markOnlineVerifiedWithFeatures:(NSArray<NSString *> *)features {
    @synchronized (self) {
        self.onlineFeatures = [NSSet setWithArray:features ?: @[]];
    }
}

#pragma mark - Offline license

- (BOOL)installOfflineLicense:(NSString *)token error:(NSError **)error {
    NSDictionary *payload = [self verifyToken:token error:error];
    if (!payload) return NO;

    XYZKCWrite(kXYZAccLicense, [token dataUsingEncoding:NSUTF8StringEncoding]);
    @synchronized (self) {
        self.license = payload;
    }
    return YES;
}

- (void)loadStoredLicense {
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
    NSTimeInterval now = self.trustedNow;

    NSData *data = XYZKCRead(kXYZAccGuest);
    NSMutableDictionary *g = nil;
    if (data.length > 0) {
        id obj = [NSJSONSerialization JSONObjectWithData:data
                                                 options:NSJSONReadingMutableContainers
                                                   error:NULL];
        if ([obj isKindOfClass:[NSMutableDictionary class]]) g = obj;
    }

    if (!g) {
        g = [@{
            @"guest_id":  NSUUID.UUID.UUIDString,
            @"start":     @(now),
            @"end":       @(now + kXYZGuestTrial),
            @"last_seen": @(now),
            @"uses":      @0,
        } mutableCopy];
    } else {
        NSTimeInterval lastSeen = [g[@"last_seen"] doubleValue];
        if (now + kXYZClockSkew < lastSeen) {
            // Clock rolled back: do not grant extra trial time.
            g[@"end"] = @(MIN([g[@"end"] doubleValue], now));
        }
        g[@"last_seen"] = @(MAX(now, lastSeen));
    }

    XYZKCWrite(kXYZAccGuest, [NSJSONSerialization dataWithJSONObject:g options:0 error:NULL]);
    @synchronized (self) {
        self.guestState = g;
        self.guestActive = (now < [g[@"end"] doubleValue]);
    }
}

- (NSInteger)guestDaysRemaining {
    @synchronized (self) {
        if (!self.guestActive) return 0;
        NSTimeInterval left = [self.guestState[@"end"] doubleValue] - self.trustedNow;
        if (left <= 0) return 0;
        return (NSInteger)ceil(left / 86400.0);
    }
}

#pragma mark - Trusted clock

- (NSTimeInterval)trustedNow {
    NSTimeInterval wall = [[NSDate date] timeIntervalSince1970];
    NSTimeInterval uptime = NSProcessInfo.processInfo.systemUptime;
    NSTimeInterval trusted = wall;

    NSData *data = XYZKCRead(kXYZAccClock);
    if (data.length > 0) {
        NSDictionary *anchor = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        if ([anchor isKindOfClass:[NSDictionary class]]) {
            NSTimeInterval anchorWall = [anchor[@"wall"] doubleValue];
            NSTimeInterval anchorUptime = [anchor[@"uptime"] doubleValue];
            if (uptime >= anchorUptime) {
                // Same boot: wall + elapsed monotonic time.
                trusted = MAX(wall, anchorWall + (uptime - anchorUptime));
            } else {
                // Rebooted: monotonic clock reset, never go below last seen wall time.
                trusted = MAX(wall, anchorWall);
            }
        }
    }

    trusted += self.serverOffset;

    NSDictionary *next = @{
        @"wall":   @(MAX(wall, trusted)),
        @"uptime": @(uptime),
    };
    XYZKCWrite(kXYZAccClock, [NSJSONSerialization dataWithJSONObject:next options:0 error:NULL]);
    return trusted;
}

- (void)setServerTimeOffset:(NSTimeInterval)offset {
    @synchronized (self) {
        self.serverOffset = offset;
    }
}

@end

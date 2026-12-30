//
//  XYZLicenseManager.m
//

#import "XYZLicenseManager.h"
#import "XYZLicensePublicKey.h"
#import "XYZConfigVault.h"
#import "XYZSecStr.h"
#import <Security/Security.h>
#import <CommonCrypto/CommonDigest.h>
#import <UIKit/UIKit.h>
#import <mach-o/loader.h>
#import <dlfcn.h>
#import <math.h>
#import <stdlib.h>

NSString *const XYZLicenseErrorDomain = @"ox.lic";

static const NSTimeInterval kXYZClockSkew  = 300;                 // 5 min
static const NSTimeInterval kXYZGuestTrial = 2 * 60 * 60;         // 2 hours
static const NSTimeInterval kXYZHeartbeat  = 180;                 // check every 3 min
static const NSTimeInterval kXYZOfflineMax = 10 * 60;             // hard stop after 10 min offline

static NSError *XYZMakeError(XYZLicenseErrorCode code, NSString *msg) {
    return [NSError errorWithDomain:XYZLicenseErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: msg ?: @"授权错误"}];
}

#pragma mark - Obfuscated C-level authorization state (anti-ObjC-hook)

#define OX_SEC_MAGIC 0x5A17C9D3u

typedef struct {
    uint8_t marker[8];
    uint8_t digestEnc[32];
} OXTextSeal;

// Post-build CI step computes SHA-256(__TEXT,__text), encrypts with seed 0x5E
// into digestEnc, and overwrites marker so no static tag remains in the binary.
static volatile OXTextSeal gOXTextSeal __attribute__((used)) = {
    { 0xD7, 0x4A, 0x91, 0xE3, 0x5C, 0x28, 0xB6, 0x0F },
    { 0 }
};

typedef struct {
    uint32_t mask;
    uint32_t featEnc;
    uint32_t guestEnc;
    uint32_t clockPendEnc;
    uint32_t sealEnc;
    uint32_t magicEnc;
} OXSecState;

static OXSecState gOXSec = {0};

static BOOL OXVerifyTextSealNow(void) {
    Dl_info info;
    if (dladdr((const void *)&OXVerifyTextSealNow, &info) == 0 || !info.dli_fbase) return NO;
    const struct mach_header_64 *mh = (const struct mach_header_64 *)info.dli_fbase;
    if (mh->magic != MH_MAGIC_64) return NO;

    static const uint8_t segEnc[]  = { 0x77, 0x1b, 0xa4, 0xd9, 0x60, 0x58 }; // __TEXT
    static const uint8_t sectEnc[] = { 0x62, 0x08, 0xf9, 0x16, 0x5d, 0x4b }; // __text
    char segWant[8], sectWant[8];
    _ox_dec_bytes((uint8_t *)segWant,  segEnc,  sizeof(segEnc),  0x23); segWant[6]  = '\0';
    _ox_dec_bytes((uint8_t *)sectWant, sectEnc, sizeof(sectEnc), 0x36); sectWant[6] = '\0';

    const uint8_t *textPtr = NULL;
    size_t textSize = 0;
    const uint8_t *cmdPtr = (const uint8_t *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cmdPtr;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            if (strncmp(seg->segname, segWant, 6) == 0 && seg->segname[6] == '\0') {
                intptr_t slide = (intptr_t)mh - (intptr_t)seg->vmaddr;
                const struct section_64 *secs = (const struct section_64 *)(seg + 1);
                for (uint32_t j = 0; j < seg->nsects; j++) {
                    if (strncmp(secs[j].sectname, sectWant, 6) == 0 && secs[j].sectname[6] == '\0') {
                        textPtr = (const uint8_t *)((intptr_t)secs[j].addr + slide);
                        textSize = (size_t)secs[j].size;
                        break;
                    }
                }
                break;
            }
        }
        cmdPtr += lc->cmdsize;
    }
    _ox_zero_mem(segWant, sizeof(segWant));
    _ox_zero_mem(sectWant, sizeof(sectWant));
    if (!textPtr || textSize == 0 || textSize > (64u * 1024u * 1024u)) return NO;

    uint8_t got[CC_SHA256_DIGEST_LENGTH];
    uint8_t want[CC_SHA256_DIGEST_LENGTH];
    uint8_t encCopy[CC_SHA256_DIGEST_LENGTH];
    for (size_t i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) encCopy[i] = gOXTextSeal.digestEnc[i];
    CC_SHA256(textPtr, (CC_LONG)textSize, got);
    _ox_dec_bytes(want, encCopy, sizeof(encCopy), 0x5E);
    _ox_zero_mem(encCopy, sizeof(encCopy));

    uint8_t diff = (uint8_t)_ox_op_zero((uint32_t)textSize);
    for (size_t i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        diff |= (uint8_t)(got[i] ^ want[i]);
    }
    _ox_zero_mem(got, sizeof(got));
    _ox_zero_mem(want, sizeof(want));
    return (diff == 0) && (_ox_op_one((uint32_t)textSize) == 1u);
}

static void OXSecInitOnce(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        BOOL sealOK = OXVerifyTextSealNow();
        uint32_t m = arc4random();
        if (m == 0) m = 0xA55A3C69u;
        gOXSec.mask = m;
        gOXSec.featEnc = m;
        gOXSec.guestEnc = m;
        gOXSec.clockPendEnc = m;
        gOXSec.sealEnc = (sealOK ? 1u : 0u) ^ m;
        gOXSec.magicEnc = OX_SEC_MAGIC ^ m;
    });
}

static void OXSecUpdate(uint32_t featBits, BOOL guestActive, BOOL clockPending) {
    OXSecInitOnce();
    uint32_t oldM = gOXSec.mask;
    uint32_t sealBit = (gOXSec.sealEnc ^ oldM) & 1u;
    uint32_t m = arc4random();
    if (m == 0) m = 0x6B31F20Du;
    gOXSec.mask = m;
    gOXSec.featEnc = featBits ^ m;
    gOXSec.guestEnc = (guestActive ? 1u : 0u) ^ m;
    gOXSec.clockPendEnc = (clockPending ? 1u : 0u) ^ m;
    gOXSec.sealEnc = sealBit ^ m;
    gOXSec.magicEnc = OX_SEC_MAGIC ^ m;
}

#pragma mark - Keychain

static NSData *XYZKCRead(NSString *account) {
    NSDictionary *query = @{
        (id)kSecClass:       (id)kSecClassGenericPassword,
        (id)kSecAttrService: OXS_SVC(),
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
        (id)kSecAttrService: OXS_SVC(),
        (id)kSecAttrAccount: account,
    };
    SecItemDelete((__bridge CFDictionaryRef)base);

    NSMutableDictionary *add = [base mutableCopy];
    add[(id)kSecValueData]      = data;
    add[(id)kSecAttrAccessible] = (id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    return SecItemAdd((__bridge CFDictionaryRef)add, NULL) == errSecSuccess;
}

static void XYZKCDelete(NSString *account) {
    NSDictionary *query = @{
        (id)kSecClass:       (id)kSecClassGenericPassword,
        (id)kSecAttrService: OXS_SVC(),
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
- (void)syncSecStateLocked;
- (SecKeyRef)copyPublicKey CF_RETURNS_RETAINED;
@end

static BOOL OXCheckOnlineFreshDirect(XYZLicenseManager *lm) {
    if (!lm) return NO;
    OXSecInitOnce();
    BOOL stateOK = NO;
    @synchronized (lm) {
        uint32_t m = gOXSec.mask;
        stateOK = ((gOXSec.magicEnc ^ m) == OX_SEC_MAGIC) &&
                  ((gOXSec.clockPendEnc ^ m) == 0) &&
                  ((gOXSec.sealEnc ^ m) == 1u);
    }
    if (!stateOK) return NO;
    NSData *data = XYZKCRead(OXS_ACC_ONL());
    if (data.length == 0) return NO;
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSTimeInterval at = text.doubleValue;
    if (at <= 0) return NO;
    NSTimeInterval elapsed = [lm trustedNow] - at;
    if (elapsed < -kXYZClockSkew) return NO;
    return elapsed <= kXYZOfflineMax;
}

uint32_t _ox_sec_gate_token(uint32_t requiredBits, uint32_t nonce) {
    OXSecInitOnce();
    XYZLicenseManager *lm = [XYZLicenseManager shared];
    if (!lm) return nonce ^ 0x13572468u;
    if (!OXCheckOnlineFreshDirect(lm)) return nonce ^ 0x46801357u;
    BOOL ok = NO;
    @synchronized (lm) {
        uint32_t m = gOXSec.mask;
        if ((gOXSec.magicEnc ^ m) == OX_SEC_MAGIC &&
            (gOXSec.clockPendEnc ^ m) == 0 &&
            (gOXSec.sealEnc ^ m) == 1u) {
            uint32_t bits = gOXSec.featEnc ^ m;
            ok = ((bits & requiredBits) == requiredBits);
        }
    }
    return (ok && _ox_op_one(nonce) == 1u) ? (nonce ^ OX_GATE_PASS_MAGIC) : (nonce ^ 0x35792468u);
}

uint32_t _ox_sec_grant_token(int itemID, uint32_t nonce) {
    OXSecInitOnce();
    XYZLicenseManager *lm = [XYZLicenseManager shared];
    if (!lm) return nonce ^ 0x11223344u;
    if (!OXCheckOnlineFreshDirect(lm)) return nonce ^ 0x33445566u;
    BOOL ok = NO;
    @synchronized (lm) {
        uint32_t m = gOXSec.mask;
        if ((gOXSec.magicEnc ^ m) == OX_SEC_MAGIC &&
            (gOXSec.clockPendEnc ^ m) == 0 &&
            (gOXSec.sealEnc ^ m) == 1u) {
            uint32_t bits = gOXSec.featEnc ^ m;
            uint32_t guest = gOXSec.guestEnc ^ m;
            ok = ((bits & OX_FEAT_ITEMGRANT) != 0) || (guest == 1u && itemID == 2);
        }
    }
    return (ok && _ox_op_one(nonce) == 1u) ? (nonce ^ OX_GATE_PASS_MAGIC) : (nonce ^ 0x44556677u);
}

uint32_t _ox_sec_text_seal_token(uint32_t nonce) {
    OXSecInitOnce();
    XYZLicenseManager *lm = [XYZLicenseManager shared];
    if (!lm) return nonce ^ 0x77665544u;
    BOOL ok = NO;
    @synchronized (lm) {
        uint32_t m = gOXSec.mask;
        ok = ((gOXSec.magicEnc ^ m) == OX_SEC_MAGIC) &&
             ((gOXSec.sealEnc ^ m) == 1u) &&
             (_ox_op_zero(nonce) == 0u);
    }
    return ok ? (nonce ^ OX_SEAL_PASS_MAGIC) : (nonce ^ 0x55443322u);
}

void _ox_sec_init_seal(void) {
    OXSecInitOnce();
}

void _ox_sec_deny_attach(void) {
    static const uint8_t enc[] = { 0x08, 0xe0, 0x32, 0x4d, 0x8b, 0x19 };
    char sym[16];
    _ox_dec_bytes((uint8_t *)sym, enc, sizeof(enc), 0x73);
    sym[sizeof(enc)] = '\0';
    typedef int (*pt_fn)(int, int, void *, int);
    pt_fn fn = (pt_fn)dlsym(RTLD_DEFAULT, sym);
    _ox_zero_mem(sym, sizeof(sym));
    if (fn) {
        fn(31 /* PT_DENY_ATTACH */, 0, NULL, 0);
    }
}

void *_ox_sec_copy_pubkey(void) {
    return (void *)[[XYZLicenseManager shared] copyPublicKey];
}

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
        _ox_zero_mem(buf, sizeof(buf));
    });
    return url;
}

- (instancetype)init {
    if ((self = [super init])) {
        OXSecInitOnce();
        _onlineFeatures = [NSSet set];
        (void)[self trustedNow];
        [self loadStoredLicense];
        [self refreshGuestState];
        [self startHeartbeat];
    }
    return self;
}

- (void)syncSecStateLocked {
    uint32_t bits = 0;
    NSString *fIG = OXS_F_IG();
    NSString *fAdv = OXS_F_ADV();
    if ([self.onlineFeatures containsObject:fIG]) bits |= OX_FEAT_ITEMGRANT;
    if ([self.onlineFeatures containsObject:fAdv]) bits |= OX_FEAT_ADVANCED;
    if (self.license) {
        NSArray *features = self.license[OXS_K_FEAT()];
        if ([features isKindOfClass:[NSArray class]]) {
            if ([features containsObject:fIG]) bits |= OX_FEAT_ITEMGRANT;
            if ([features containsObject:fAdv]) bits |= OX_FEAT_ADVANCED;
        }
    }
    OXSecUpdate(bits, self.guestActive, self.clockMigrationPending);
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
        NSString *accDev = OXS_ACC_DEV();
        NSData *data = XYZKCRead(accDev);
        if (data.length > 0) {
            NSString *s = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            if (s.length > 0) return s;
        }
        NSString *idfv = [[[UIDevice currentDevice] identifierForVendor] UUIDString];
        NSString *device = idfv.length > 0 ? idfv : NSUUID.UUID.UUIDString;
        XYZKCWrite(accDev, [device dataUsingEncoding:NSUTF8StringEncoding]);
        return device;
    }
}

- (BOOL)hasFeature:(NSString *)feature {
    if (feature.length == 0) return NO;
    @synchronized (self) {
        if ([self.onlineFeatures containsObject:feature]) return YES;

        if (self.license) {
            NSArray *features = self.license[OXS_K_FEAT()];
            if ([features isKindOfClass:[NSArray class]] && [features containsObject:feature]) {
                return YES;
            }
        }

        if (self.guestActive && [feature isEqualToString:OXS_F_IG()]) return YES;
    }
    return NO;
}

- (BOOL)canGrantItemID:(int)itemID {
    if (![self hasFreshOnlineCheck]) return NO;
    uint32_t nonce = arc4random();
    if ((_ox_sec_grant_token(itemID, nonce) ^ nonce) != OX_GATE_PASS_MAGIC) return NO;

    @synchronized (self) {
        NSString *fIG = OXS_F_IG();
        if ([self.onlineFeatures containsObject:fIG]) return YES;

        if (self.license) {
            NSArray *features = self.license[OXS_K_FEAT()];
            if ([features isKindOfClass:[NSArray class]] && [features containsObject:fIG]) {
                return YES;
            }
        }

        if (self.guestActive) return itemID == 2;
    }
    return NO;
}

#pragma mark - Online heartbeat

- (BOOL)hasFreshOnlineCheck {
    if (self.clockMigrationPending) return NO;
    NSData *data = XYZKCRead(OXS_ACC_ONL());
    if (data.length == 0) return NO;
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSTimeInterval at = text.doubleValue;
    if (at <= 0) return NO;

    NSTimeInterval elapsed = self.trustedNow - at;
    if (elapsed < -kXYZClockSkew) return NO;
    return elapsed <= kXYZOfflineMax;
}

- (void)markOnlineCheckFresh {
    if (self.clockMigrationPending) return;
    NSString *text = [NSString stringWithFormat:@"%.0f", self.trustedNow];
    XYZKCWrite(OXS_ACC_ONL(), [text dataUsingEncoding:NSUTF8StringEncoding]);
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
        [[XYZConfigVault shared] ensureFreshIfNeeded];
    }];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applicationDidBecomeActive:)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [[XYZConfigVault shared] ensureFreshIfNeeded];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [weakSelf refreshHeartbeat]; });
}

- (void)applicationDidBecomeActive:(NSNotification *)notification {
    [self refreshHeartbeat];
    [[XYZConfigVault shared] ensureFreshIfNeeded];
}

- (void)refreshHeartbeat {
    NSString *base = [XYZLicenseManager serverURL];
    if (base.length == 0) return;

    NSURL *url = [[NSURL URLWithString:base] URLByAppendingPathComponent:OXS_API_HBT()];
    if (!url) return;

    NSData *licenseData = XYZKCRead(OXS_ACC_LIC());
    NSString *token = licenseData ? [[NSString alloc] initWithData:licenseData encoding:NSUTF8StringEncoding] : nil;

    NSMutableDictionary *body = [@{ OXS_ACC_DEV(): self.stableDeviceID, @"version": @"1.0.0" } mutableCopy];
    if (token.length > 0) body[@"license"] = token;

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 8;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];

    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) return;

        NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;

        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;

            if (http.statusCode == 200) {
                double serverTime = [json[OXS_K_STIME()] doubleValue];
                if (serverTime > 0 && isfinite(serverTime)) {
                    [self setServerTimeOffset:serverTime - [[NSDate date] timeIntervalSince1970]];
                    [self completeClockMigrationIfNeeded];
                }
                [self markOnlineCheckFresh];
                return;
            }

            NSString *code = json[@"code"];
            [self handleServerInvalidationCode:code];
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
        [self syncSecStateLocked];
    }
    [self completeClockMigrationIfNeeded];
    [self markOnlineCheckFresh];
}

#pragma mark - Offline license

- (BOOL)installOfflineLicense:(NSString *)token error:(NSError **)error {
    if (self.clockMigrationPending) {
        if (error) *error = XYZMakeError(XYZLicenseErrorBadFormat, OXS_E_MIG());
        return NO;
    }
    NSDictionary *payload = [self verifyToken:token error:error];
    if (!payload) return NO;

    XYZKCWrite(OXS_ACC_LIC(), [token dataUsingEncoding:NSUTF8StringEncoding]);
    @synchronized (self) {
        self.license = payload;
        [self syncSecStateLocked];
    }
    [self markOnlineCheckFresh];
    [[XYZConfigVault shared] forceRefreshWithCompletion:nil];
    return YES;
}

- (void)loadStoredLicense {
    if (self.clockMigrationPending) return;
    NSString *accLic = OXS_ACC_LIC();
    NSData *data = XYZKCRead(accLic);
    if (data.length == 0) {
        @synchronized (self) { [self syncSecStateLocked]; }
        return;
    }
    NSString *token = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSDictionary *payload = [self verifyToken:token error:NULL];
    @synchronized (self) {
        if (payload) {
            self.license = payload;
        } else {
            self.license = nil;
            XYZKCDelete(accLic);
        }
        [self syncSecStateLocked];
    }
}

- (void)clearLicense {
    XYZKCDelete(OXS_ACC_LIC());
    @synchronized (self) {
        self.license = nil;
        self.onlineFeatures = [NSSet set];
        [self syncSecStateLocked];
    }
    [[XYZConfigVault shared] clearVault];
    [self refreshGuestState];
}

- (SecKeyRef)copyPublicKey CF_RETURNS_RETAINED {
#if !kXYZLicensePublicKeyConfigured
    return NULL;
#else
    uint8_t rawKey[65];
    _ox_dec_bytes(rawKey,      kXYZPubPart1, sizeof(kXYZPubPart1), 0x37);
    _ox_dec_bytes(rawKey + 22, kXYZPubPart2, sizeof(kXYZPubPart2), 0x9d);
    _ox_dec_bytes(rawKey + 44, kXYZPubPart3, sizeof(kXYZPubPart3), 0x65);

    uint8_t gotDigest[CC_SHA256_DIGEST_LENGTH];
    uint8_t wantDigest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(rawKey, (CC_LONG)sizeof(rawKey), gotDigest);
    _ox_dec_bytes(wantDigest, kXYZPubDigestEnc, sizeof(kXYZPubDigestEnc), 0xc4);

    uint8_t diff = 0;
    for (size_t i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        diff |= (uint8_t)(gotDigest[i] ^ wantDigest[i]);
    }
    _ox_zero_mem(gotDigest, sizeof(gotDigest));
    _ox_zero_mem(wantDigest, sizeof(wantDigest));

    if (diff != 0 || rawKey[0] != 0x04) {
        _ox_zero_mem(rawKey, sizeof(rawKey));
        return NULL;
    }

    NSData *keyData = [NSData dataWithBytes:rawKey length:sizeof(rawKey)];
    _ox_zero_mem(rawKey, sizeof(rawKey));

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
        if (error) *error = XYZMakeError(XYZLicenseErrorBadFormat, OXS_E_FMT());
        return nil;
    }

    NSData *payloadData = XYZBase64URLDecode(parts[0]);
    NSData *signatureData = XYZBase64URLDecode(parts[1]);
    if (!payloadData || !signatureData) {
        if (error) *error = XYZMakeError(XYZLicenseErrorBadFormat, OXS_E_FMT());
        return nil;
    }

    SecKeyRef publicKey = [self copyPublicKey];
    if (!publicKey) {
        if (error) *error = XYZMakeError(XYZLicenseErrorPublicKeyMissing, OXS_E_SIG());
        return nil;
    }

    BOOL ok = SecKeyVerifySignature(publicKey,
                                    kSecKeyAlgorithmECDSASignatureMessageX962SHA256,
                                    (__bridge CFDataRef)payloadData,
                                    (__bridge CFDataRef)signatureData,
                                    NULL);
    CFRelease(publicKey);
    if (!ok) {
        if (error) *error = XYZMakeError(XYZLicenseErrorBadSignature, OXS_E_SIG());
        return nil;
    }

    NSDictionary *payload = [NSJSONSerialization JSONObjectWithData:payloadData options:0 error:NULL];
    if (![payload isKindOfClass:[NSDictionary class]]) {
        if (error) *error = XYZMakeError(XYZLicenseErrorBadFormat, OXS_E_FMT());
        return nil;
    }

    if ([payload[@"v"] integerValue] != 1 ||
        ![payload[@"app"] isEqual:OXS_APP_ID()]) {
        if (error) *error = XYZMakeError(XYZLicenseErrorWrongApp, OXS_E_APP());
        return nil;
    }

    NSString *device = payload[@"device"];
    if (![device isEqualToString:@"*"] && ![device isEqualToString:self.stableDeviceID]) {
        if (error) *error = XYZMakeError(XYZLicenseErrorWrongDevice, OXS_E_DEV());
        return nil;
    }

    NSArray *features = payload[OXS_K_FEAT()];
    if (![features isKindOfClass:[NSArray class]] || features.count == 0) {
        if (error) *error = XYZMakeError(XYZLicenseErrorBadFormat, OXS_E_TIER());
        return nil;
    }

    double issuedAt = [payload[@"iat"] doubleValue];
    if (issuedAt > self.trustedNow + 24 * 60 * 60) {
        if (error) *error = XYZMakeError(XYZLicenseErrorBadFormat, OXS_E_TIME());
        return nil;
    }

    double expireAt = [payload[@"exp"] doubleValue];
    double grace = [payload[@"grace"] doubleValue];
    if (expireAt > 0 && self.trustedNow > expireAt + grace) {
        if (error) *error = XYZMakeError(XYZLicenseErrorExpired, OXS_E_EXP());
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
            [self syncSecStateLocked];
        }
        return;
    }
    NSTimeInterval now = self.trustedNow;
    NSString *accGuest = OXS_ACC_GST();

    NSData *data = XYZKCRead(accGuest);
    NSMutableDictionary *g = nil;
    if (data.length > 0) {
        id obj = [NSJSONSerialization JSONObjectWithData:data
                                                 options:NSJSONReadingMutableContainers
                                                   error:NULL];
        if ([obj isKindOfClass:[NSMutableDictionary class]]) g = obj;
    }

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
            g[@"end"] = @(MIN([g[@"end"] doubleValue], now));
        }
        g[@"last_seen"] = @(MAX(now, lastSeen));
    }

    NSTimeInterval start = [g[@"start"] doubleValue];
    if (start > 0) {
        g[@"end"] = @(MIN([g[@"end"] doubleValue], start + kXYZGuestTrial));
    }

    XYZKCWrite(accGuest, [NSJSONSerialization dataWithJSONObject:g options:0 error:NULL]);
    @synchronized (self) {
        self.guestState = g;
        self.guestActive = (now < [g[@"end"] doubleValue]);
        [self syncSecStateLocked];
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
        return wall + self.serverOffset;
    }

    NSTimeInterval trusted = wall;
    NSString *accClock = OXS_ACC_CLK();
    NSData *data = XYZKCRead(accClock);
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
            trusted = MAX(wall, anchorWall + (uptime - anchorUptime));
        } else {
            trusted = MAX(wall, anchorWall);
        }
    } else if (haveAnchor) {
        XYZKCDelete(OXS_ACC_ONL());
        if (anchorWall > wall) {
            @synchronized (self) {
                self.clockMigrationPending = YES;
                [self syncSecStateLocked];
            }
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
    XYZKCWrite(accClock, [NSJSONSerialization dataWithJSONObject:next options:0 error:NULL]);
    return result;
}

- (void)completeClockMigrationIfNeeded {
    @synchronized (self) {
        if (!self.clockMigrationPending) return;
        self.clockMigrationPending = NO;
        [self syncSecStateLocked];
    }
    NSTimeInterval wall = [[NSDate date] timeIntervalSince1970];
    NSTimeInterval uptime = NSProcessInfo.processInfo.systemUptime;
    NSDictionary *anchor = @{ @"v": @2, @"wall": @(wall), @"uptime": @(uptime) };
    XYZKCWrite(OXS_ACC_CLK(), [NSJSONSerialization dataWithJSONObject:anchor options:0 error:NULL]);
    [self loadStoredLicense];
    [self refreshGuestState];
}

- (void)setServerTimeOffset:(NSTimeInterval)offset {
    if (!isfinite(offset)) return;
    @synchronized (self) {
        self.serverOffset = offset;
    }
}

- (NSString *)storedLicenseToken {
    NSData *data = XYZKCRead(OXS_ACC_LIC());
    if (data.length == 0) return nil;
    NSString *token = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return token.length > 0 ? token : nil;
}

- (void)handleServerInvalidationCode:(NSString *)code {
    if (![code isKindOfClass:[NSString class]] || code.length == 0) return;
    NSSet<NSString *> *invalidCodes = [NSSet setWithArray:@[
        OXS_K_INV(), OXS_K_LINV(), OXS_K_REV(), OXS_K_EXP(), OXS_K_DEV(),
    ]];
    if ([invalidCodes containsObject:code]) {
        [self clearLicense];
    }
}

- (void)noteVerifiedServerTime:(double)serverTime {
    if (serverTime <= 0 || !isfinite(serverTime)) return;
    [self setServerTimeOffset:serverTime - [[NSDate date] timeIntervalSince1970]];
    [self completeClockMigrationIfNeeded];
    [self markOnlineCheckFresh];
}

@end

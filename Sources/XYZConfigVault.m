//
//  XYZConfigVault.m
//  RAM-only encrypted runtime payload vault (ox-bundle-v1).
//
//  Crypto contract (100% public iOS 15+ Security + CommonCrypto):
//    1. Client generates ephemeral P-256 keypair (kSecAttrIsPermanent=NO) + 32B CSPRNG nonce.
//    2. POST /api/bundle { device_id, [license], client_pub, nonce, client_ts, version }.
//    3. Verify ECDSA-P256-SHA256 `sig` over `metaBytes || 0x00 || mac32` FIRST via pinned pubkey.
//    4. Validate `meta`: v==1, enc=="json", nonce, device_id, tier, iat/exp (<=900s), SHA256(ct)==ct_sha256.
//    5. ECDH(ephPriv, server_pub_65) -> 32B Z; HKDF-SHA256(Z, SHA256(nonce||srvPub||cliPub), info, 64)
//       -> encKey[0..31], macKey[32..63].
//    6. Constant-time HMAC-SHA256(macKey, metaBytes || 0x00 || iv16 || ct) == mac32 BEFORE decrypt.
//    7. AES-256-CBC-PKCS7 decrypt into RAM, parse JSON, zero all key & plaintext buffers via _ox_zero_mem.
//

#import "XYZConfigVault.h"
#import "XYZLicenseManager.h"
#import "XYZSecStr.h"
#import "XYZVersion.h"
#import <Security/Security.h>
#import <CommonCrypto/CommonCryptor.h>
#import <CommonCrypto/CommonDigest.h>
#import <CommonCrypto/CommonHMAC.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>

static const double kOXBundleMaxTTL          = 900.0;
static const double kOXBundlePreRefreshLead  = 60.0;

#pragma mark - Base64URL helpers

static NSString *OXB64URLEncode(NSData *data) {
    if (data.length == 0) return @"";
    NSString *b64 = [data base64EncodedStringWithOptions:0];
    NSMutableString *m = [b64 mutableCopy];
    [m replaceOccurrencesOfString:@"+" withString:@"-" options:0 range:NSMakeRange(0, m.length)];
    [m replaceOccurrencesOfString:@"/" withString:@"_" options:0 range:NSMakeRange(0, m.length)];
    [m replaceOccurrencesOfString:@"=" withString:@""  options:0 range:NSMakeRange(0, m.length)];
    return m;
}

static NSData *OXB64URLDecode(NSString *s) {
    if (![s isKindOfClass:[NSString class]] || s.length == 0) return nil;
    NSMutableString *m = [s mutableCopy];
    [m replaceOccurrencesOfString:@"-" withString:@"+" options:0 range:NSMakeRange(0, m.length)];
    [m replaceOccurrencesOfString:@"_" withString:@"/" options:0 range:NSMakeRange(0, m.length)];
    while (m.length % 4 != 0) [m appendString:@"="];
    return [[NSData alloc] initWithBase64EncodedString:m options:0];
}

#pragma mark - Constant-time compare & RFC 5869 HKDF-SHA256

static BOOL _ox_cfg_ct_equal(const uint8_t *a, const uint8_t *b, size_t len) {
    if (!a || !b || len == 0) return NO;
    volatile uint8_t diff = 0;
    for (size_t i = 0; i < len; i++) {
        diff |= (uint8_t)(a[i] ^ b[i]);
    }
    return diff == 0;
}

static BOOL _ox_cfg_hkdf_sha256(const uint8_t *ikm, size_t ikmLen,
                                const uint8_t *salt, size_t saltLen,
                                const uint8_t *info, size_t infoLen,
                                uint8_t *okm, size_t okmLen) {
    if (!ikm || ikmLen == 0 || !okm || okmLen == 0 || okmLen > 255 * CC_SHA256_DIGEST_LENGTH) {
        return NO;
    }
    uint8_t zeroSalt[CC_SHA256_DIGEST_LENGTH];
    memset(zeroSalt, 0, sizeof(zeroSalt));
    const uint8_t *useSalt = (salt && saltLen > 0) ? salt : zeroSalt;
    size_t useSaltLen = (salt && saltLen > 0) ? saltLen : sizeof(zeroSalt);

    // Extract: PRK = HMAC-SHA256(salt, IKM)
    uint8_t prk[CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256, useSalt, useSaltLen, ikm, ikmLen, prk);

    // Expand: T(1) = HMAC(PRK, info || 0x01), T(i) = HMAC(PRK, T(i-1) || info || i)
    uint8_t prev[CC_SHA256_DIGEST_LENGTH];
    size_t prevLen = 0;
    size_t produced = 0;
    uint8_t counter = 1;

    while (produced < okmLen) {
        CCHmacContext ctx;
        CCHmacInit(&ctx, kCCHmacAlgSHA256, prk, sizeof(prk));
        if (prevLen > 0) CCHmacUpdate(&ctx, prev, prevLen);
        if (info && infoLen > 0) CCHmacUpdate(&ctx, info, infoLen);
        CCHmacUpdate(&ctx, &counter, 1);
        CCHmacFinal(&ctx, prev);
        _ox_zero_mem(&ctx, sizeof(ctx));

        prevLen = sizeof(prev);
        size_t take = okmLen - produced;
        if (take > sizeof(prev)) take = sizeof(prev);
        memcpy(okm + produced, prev, take);
        produced += take;
        counter++;
    }

    _ox_zero_mem(prk, sizeof(prk));
    _ox_zero_mem(prev, sizeof(prev));
    return YES;
}

#pragma mark - Vault implementation

@interface XYZConfigVault ()
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, assign) XYZConfigVaultState internalState;
@property (nonatomic, copy, nullable) NSString *lastErrorText;
@property (nonatomic, copy, nullable) NSString *tierValue;
@property (nonatomic, copy, nullable) NSData *lastFetchedTokenHash;
@property (nonatomic, strong, nullable) NSDictionary<NSString *, id> *payload;
@property (nonatomic, strong, nullable) NSArray<NSDictionary<NSString *, id> *> *itemsCache;
@property (nonatomic, strong, nullable) NSDictionary<NSNumber *, NSString *> *itemsByIDCache;
@property (nonatomic, assign) double fetchedMono;
@property (nonatomic, assign) double ttlSeconds;
@property (nonatomic, assign) NSTimeInterval expServerTime;
@property (nonatomic, assign) BOOL inFlight;
@property (nonatomic, assign) uint64_t generation;
@property (nonatomic, strong) NSMutableArray<void (^)(BOOL)> *pendingCompletions;
@end

@implementation XYZConfigVault

+ (instancetype)shared {
    static XYZConfigVault *inst;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        inst = [[XYZConfigVault alloc] init];
    });
    return inst;
}

+ (NSString *)changeNotificationName {
    return OXS_BND_NOTIF();
}

- (instancetype)init {
    if ((self = [super init])) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.URLCache = nil;
        cfg.HTTPCookieStorage = nil;
        cfg.HTTPCookieAcceptPolicy = NSHTTPCookieAcceptPolicyNever;
        cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalAndRemoteCacheData;
        cfg.timeoutIntervalForRequest = 12;
        cfg.timeoutIntervalForResource = 15;
        _session = [NSURLSession sessionWithConfiguration:cfg];
        _pendingCompletions = [NSMutableArray array];
        _internalState = XYZConfigVaultStateIdle;
    }
    return self;
}

- (void)postChangeOnMain {
    NSString *name = [XYZConfigVault changeNotificationName];
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:name object:self];
    });
}

- (void)wipeMemoryLocked {
    self.payload = nil;
    self.itemsCache = nil;
    self.itemsByIDCache = nil;
    self.tierValue = nil;
    self.lastFetchedTokenHash = nil;
    self.fetchedMono = 0;
    self.ttlSeconds = 0;
    self.expServerTime = 0;
}

static NSData *OXTokenSHA256(NSString * _Nullable token) {
    if (token.length == 0) return nil;
    NSData *d = [token dataUsingEncoding:NSUTF8StringEncoding];
    if (d.length == 0) return nil;
    uint8_t digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(d.bytes, (CC_LONG)d.length, digest);
    NSData *out = [NSData dataWithBytes:digest length:sizeof(digest)];
    _ox_zero_mem(digest, sizeof(digest));
    return out;
}

- (BOOL)isValidLocked {
    if (!self.payload || self.ttlSeconds <= 0) return NO;
    double monoElapsed = CACurrentMediaTime() - self.fetchedMono;
    if (!isfinite(monoElapsed) || monoElapsed < -1.0 || monoElapsed >= self.ttlSeconds) {
        return NO;
    }
    NSTimeInterval now = [XYZLicenseManager shared].trustedNow;
    if (!isfinite(now) || now > self.expServerTime) {
        return NO;
    }
    return YES;
}

- (BOOL)isExpiringSoonLocked {
    if (![self isValidLocked]) return YES;
    double monoElapsed = CACurrentMediaTime() - self.fetchedMono;
    if (monoElapsed >= (self.ttlSeconds - kOXBundlePreRefreshLead)) return YES;
    NSTimeInterval now = [XYZLicenseManager shared].trustedNow;
    if (now >= (self.expServerTime - kOXBundlePreRefreshLead)) return YES;
    return NO;
}

// Checks validity and automatically purges expired RAM data + schedules refresh.
- (BOOL)checkValidOrPurgeLocked:(BOOL *)needsNotifyOut {
    if (needsNotifyOut) *needsNotifyOut = NO;
    if (!self.payload) return NO;
    if ([self isValidLocked]) return YES;
    [self wipeMemoryLocked];
    if (self.internalState == XYZConfigVaultStateReady) {
        self.internalState = XYZConfigVaultStateIdle;
    }
    if (needsNotifyOut) *needsNotifyOut = YES;
    return NO;
}

- (XYZConfigVaultState)state {
    BOOL notify = NO;
    XYZConfigVaultState st;
    @synchronized (self) {
        (void)[self checkValidOrPurgeLocked:&notify];
        st = self.internalState;
    }
    if (notify) {
        [self postChangeOnMain];
        [self ensureFreshIfNeeded];
    }
    return st;
}

- (NSString *)statusDescription {
    XYZConfigVaultState st = self.state;
    if (st == XYZConfigVaultStateLoading) return OXS_S_CFG_SYNC();
    if (st == XYZConfigVaultStateReady) return @"";
    @synchronized (self) {
        if (self.lastErrorText.length > 0) return self.lastErrorText;
    }
    return OXS_S_CFG_OFF();
}

- (NSString *)currentTier {
    BOOL notify = NO;
    NSString *t = nil;
    @synchronized (self) {
        if ([self checkValidOrPurgeLocked:&notify]) {
            t = self.tierValue;
        }
    }
    if (notify) {
        [self postChangeOnMain];
        [self ensureFreshIfNeeded];
    }
    return t;
}

- (BOOL)hasValidBasePayload {
    BOOL notify = NO;
    BOOL ok = NO;
    @synchronized (self) {
        ok = [self checkValidOrPurgeLocked:&notify] && (self.payload != nil);
    }
    if (notify) {
        [self postChangeOnMain];
        [self ensureFreshIfNeeded];
    }
    return ok;
}

- (BOOL)hasAdvancedPayload {
    BOOL notify = NO;
    BOOL ok = NO;
    @synchronized (self) {
        if ([self checkValidOrPurgeLocked:&notify]) {
            id adv = self.payload[OXS_F_ADV()];
            ok = [self.tierValue isEqualToString:OXS_F_ADV()] && [adv isKindOfClass:[NSDictionary class]];
        }
    }
    if (notify) {
        [self postChangeOnMain];
        [self ensureFreshIfNeeded];
    }
    return ok;
}

- (void)clearVault {
    NSArray<void (^)(BOOL)> *cbs = nil;
    @synchronized (self) {
        self.generation += 1;
        self.inFlight = NO;
        [self wipeMemoryLocked];
        self.internalState = XYZConfigVaultStateIdle;
        self.lastErrorText = nil;
        if (self.pendingCompletions.count > 0) {
            cbs = [self.pendingCompletions copy];
            [self.pendingCompletions removeAllObjects];
        }
    }
    if (cbs.count > 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            for (void (^cb)(BOOL) in cbs) cb(NO);
        });
    }
    [self postChangeOnMain];
}

- (void)ensureFreshIfNeeded {
    BOOL shouldStart = NO;
    NSData *curHash = OXTokenSHA256([[XYZLicenseManager shared] storedLicenseToken]);
    @synchronized (self) {
        if (self.inFlight) return;
        BOOL tokenChanged = (curHash == nil) ? (self.lastFetchedTokenHash != nil)
                                             : ![curHash isEqualToData:self.lastFetchedTokenHash];
        if (tokenChanged || [self isExpiringSoonLocked]) {
            shouldStart = YES;
        }
    }
    if (shouldStart) {
        [self startFetchForce:NO completion:nil];
    }
}

- (void)forceRefreshWithCompletion:(void (^)(BOOL))completion {
    [self startFetchForce:YES completion:completion];
}

- (void)finishFetchForGeneration:(uint64_t)gen ok:(BOOL)ok errorText:(NSString * _Nullable)errText {
    NSArray<void (^)(BOOL)> *cbs = nil;
    BOOL changed = NO;
    @synchronized (self) {
        if (gen != self.generation) return;
        self.inFlight = NO;
        if (!ok) {
            if (![self isValidLocked]) {
                self.internalState = XYZConfigVaultStateError;
            }
            self.lastErrorText = errText ?: OXS_E_CFG_FAIL();
        } else {
            self.internalState = XYZConfigVaultStateReady;
            self.lastErrorText = nil;
        }
        changed = YES;
        if (self.pendingCompletions.count > 0) {
            cbs = [self.pendingCompletions copy];
            [self.pendingCompletions removeAllObjects];
        }
    }
    if (cbs.count > 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            for (void (^cb)(BOOL) in cbs) cb(ok);
        });
    }
    if (changed) [self postChangeOnMain];
}

- (void)startFetchForce:(BOOL)force completion:(void (^ _Nullable)(BOOL))completion {
    uint64_t myGen = 0;
    @synchronized (self) {
        if (completion) [self.pendingCompletions addObject:[completion copy]];
        if (self.inFlight && !force) return;
        if (force) {
            self.generation += 1;
        }
        myGen = self.generation;
        self.inFlight = YES;
        if (![self isValidLocked]) {
            self.internalState = XYZConfigVaultStateLoading;
            self.lastErrorText = nil;
        }
    }
    [self postChangeOnMain];

    NSString *base = [XYZLicenseManager serverURL];
    if (base.length == 0) {
        [self finishFetchForGeneration:myGen ok:NO errorText:OXS_E_CFG_MISS()];
        return;
    }
    NSString *normalized = [base hasSuffix:@"/"] ? base : [base stringByAppendingString:@"/"];
    NSURL *url = [[NSURL URLWithString:normalized] URLByAppendingPathComponent:OXS_API_BND()];
    if (!url) {
        [self finishFetchForGeneration:myGen ok:NO errorText:OXS_E_CFG_FAIL()];
        return;
    }

    // 1. Generate ephemeral P-256 keypair in memory only (kSecAttrIsPermanent = NO)
    NSDictionary *keyAttrs = @{
        (id)kSecAttrKeyType:       (id)kSecAttrKeyTypeECSECPrimeRandom,
        (id)kSecAttrKeySizeInBits: @256,
        (id)kSecAttrIsPermanent:   @NO,
    };
    CFErrorRef cfErr = NULL;
    SecKeyRef ephPriv = SecKeyCreateRandomKey((__bridge CFDictionaryRef)keyAttrs, &cfErr);
    if (cfErr) { CFRelease(cfErr); cfErr = NULL; }
    if (!ephPriv) {
        [self finishFetchForGeneration:myGen ok:NO errorText:OXS_E_CFG_FAIL()];
        return;
    }
    SecKeyRef ephPub = SecKeyCopyPublicKey(ephPriv);
    if (!ephPub) {
        CFRelease(ephPriv);
        [self finishFetchForGeneration:myGen ok:NO errorText:OXS_E_CFG_FAIL()];
        return;
    }
    NSData *clientPubData = CFBridgingRelease(SecKeyCopyExternalRepresentation(ephPub, &cfErr));
    CFRelease(ephPub);
    if (cfErr) { CFRelease(cfErr); cfErr = NULL; }
    if (clientPubData.length != 65 || ((const uint8_t *)clientPubData.bytes)[0] != 0x04) {
        CFRelease(ephPriv);
        [self finishFetchForGeneration:myGen ok:NO errorText:OXS_E_CFG_FAIL()];
        return;
    }

    // 2. Generate 32-byte CSPRNG nonce
    uint8_t nonceBuf[32];
    if (SecRandomCopyBytes(kSecRandomDefault, sizeof(nonceBuf), nonceBuf) != errSecSuccess) {
        _ox_zero_mem(nonceBuf, sizeof(nonceBuf));
        CFRelease(ephPriv);
        [self finishFetchForGeneration:myGen ok:NO errorText:OXS_E_CFG_FAIL()];
        return;
    }
    NSData *nonceRaw = [NSData dataWithBytes:nonceBuf length:sizeof(nonceBuf)];
    _ox_zero_mem(nonceBuf, sizeof(nonceBuf));
    NSString *nonceStr = OXB64URLEncode(nonceRaw);
    NSString *clientPubStr = OXB64URLEncode(clientPubData);

    XYZLicenseManager *lm = [XYZLicenseManager shared];
    NSString *deviceID = lm.stableDeviceID;
    NSString *licenseToken = [lm storedLicenseToken];
    NSInteger clientTS = (NSInteger)llround([[NSDate date] timeIntervalSince1970]);

    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    body[OXS_ACC_DEV()] = deviceID ?: @"";
    if (licenseToken.length > 0) {
        body[@"license"] = licenseToken;
    }
    body[OXS_BND_CPUB()] = clientPubStr;
    body[@"nonce"] = nonceStr;
    body[@"client_ts"] = @(clientTS);
    body[@"version"] = kOXVersionString ?: @"1.0.0";

    NSData *reqBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
    if (!reqBody) {
        CFRelease(ephPriv);
        [self finishFetchForGeneration:myGen ok:NO errorText:OXS_E_CFG_FAIL()];
        return;
    }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.cachePolicy = NSURLRequestReloadIgnoringLocalAndRemoteCacheData;
    req.timeoutInterval = 12;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:@"no-store" forHTTPHeaderField:@"Cache-Control"];
    req.HTTPBody = reqBody;

    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *task = [self.session dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) {
            CFRelease(ephPriv);
            return;
        }
        if (error) {
            CFRelease(ephPriv);
            [self finishFetchForGeneration:myGen ok:NO errorText:OXS_E_CFG_MISS()];
            return;
        }

        NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        if (![json isKindOfClass:[NSDictionary class]]) {
            CFRelease(ephPriv);
            [self finishFetchForGeneration:myGen ok:NO errorText:OXS_E_CFG_FAIL()];
            return;
        }

        if (http.statusCode != 200) {
            CFRelease(ephPriv);
            NSString *code = [json[@"code"] isKindOfClass:[NSString class]] ? json[@"code"] : nil;
            BOOL isCurrentGen = NO;
            @synchronized (self) {
                isCurrentGen = (myGen == self.generation);
            }
            if (isCurrentGen && code.length > 0 && licenseToken.length > 0) {
                NSString *sentTok = [licenseToken copy];
                dispatch_async(dispatch_get_main_queue(), ^{
                    BOOL stillCurrent = NO;
                    @synchronized (self) {
                        stillCurrent = (myGen == self.generation);
                    }
                    XYZLicenseManager *curLM = [XYZLicenseManager shared];
                    NSString *curTok = [curLM storedLicenseToken];
                    if (stillCurrent && curTok.length > 0 && [curTok isEqualToString:sentTok]) {
                        [curLM handleServerInvalidationCode:code];
                    }
                });
            }
            [self finishFetchForGeneration:myGen ok:NO errorText:OXS_E_CFG_FAIL()];
            return;
        }

        BOOL ok = [self verifyAndInstallResponse:json
                                      generation:myGen
                                         ephPriv:ephPriv
                                   clientPubData:clientPubData
                                        nonceRaw:nonceRaw
                                        nonceStr:nonceStr
                                        deviceID:deviceID
                                    licenseToken:licenseToken];
        CFRelease(ephPriv);
        [self finishFetchForGeneration:myGen ok:ok errorText:(ok ? nil : OXS_E_CFG_FAIL())];
    }];
    [task resume];
}

- (BOOL)verifyAndInstallResponse:(NSDictionary *)json
                      generation:(uint64_t)gen
                         ephPriv:(SecKeyRef)ephPriv
                   clientPubData:(NSData *)clientPubData
                        nonceRaw:(NSData *)nonceRaw
                        nonceStr:(NSString *)nonceStr
                        deviceID:(NSString *)deviceID
                    licenseToken:(NSString * _Nullable)licenseToken {
    BOOL hadLicense = (licenseToken.length > 0);
    if (![json[@"code"] isEqual:@"OK"]) return NO;

    NSData *metaBytes = OXB64URLDecode(json[@"meta"]);
    NSData *ctBytes   = OXB64URLDecode(json[@"ct"]);
    NSData *macBytes  = OXB64URLDecode(json[@"mac"]);
    NSData *sigBytes  = OXB64URLDecode(json[@"sig"]);
    if (metaBytes.length == 0 || ctBytes.length == 0 || macBytes.length != CC_SHA256_DIGEST_LENGTH || sigBytes.length == 0) {
        return NO;
    }

    // STEP 1: Verify server ECDSA signature over `metaBytes || 0x00 || mac32` FIRST.
    SecKeyRef pinnedPub = (SecKeyRef)_ox_sec_copy_pubkey();
    if (!pinnedPub) return NO;

    NSMutableData *sigInput = [NSMutableData dataWithCapacity:metaBytes.length + 1 + macBytes.length];
    [sigInput appendData:metaBytes];
    uint8_t sep = 0x00;
    [sigInput appendBytes:&sep length:1];
    [sigInput appendData:macBytes];

    BOOL sigOK = SecKeyVerifySignature(pinnedPub,
                                       kSecKeyAlgorithmECDSASignatureMessageX962SHA256,
                                       (__bridge CFDataRef)sigInput,
                                       (__bridge CFDataRef)sigBytes,
                                       NULL);
    CFRelease(pinnedPub);
    if (!sigOK) return NO;

    // STEP 2: Parse & validate signed `meta`.
    NSDictionary *meta = [NSJSONSerialization JSONObjectWithData:metaBytes options:0 error:NULL];
    if (![meta isKindOfClass:[NSDictionary class]]) return NO;

    if ([meta[@"v"] integerValue] != 1) return NO;
    if (![meta[@"enc"] isEqual:@"json"]) return NO;
    if (![meta[@"nonce"] isEqual:nonceStr]) return NO;
    if (![meta[OXS_ACC_DEV()] isEqual:deviceID]) return NO;

    NSString *tier = [meta[@"tier"] isKindOfClass:[NSString class]] ? meta[@"tier"] : nil;
    NSString *fAdv = OXS_F_ADV();
    BOOL validTier = ([tier isEqualToString:@"guest"] ||
                      [tier isEqualToString:@"base"] ||
                      [tier isEqualToString:fAdv]);
    if (!validTier) return NO;
    if (!hadLicense && ![tier isEqualToString:@"guest"]) return NO;
    if (hadLicense && [tier isEqualToString:@"guest"]) return NO;

    int64_t iat = [meta[@"iat"] longLongValue];
    int64_t exp = [meta[@"exp"] longLongValue];
    double ttl = (double)(exp - iat);
    if (iat <= 0 || exp <= iat || ttl <= 0 || ttl > kOXBundleMaxTTL) return NO;

    NSData *serverPubData = OXB64URLDecode(meta[OXS_BND_SPUB()]);
    NSData *ivData        = OXB64URLDecode(meta[@"iv"]);
    NSData *ctShaWant     = OXB64URLDecode(meta[OXS_BND_CTSHA()]);
    if (serverPubData.length != 65 || ((const uint8_t *)serverPubData.bytes)[0] != 0x04) return NO;
    if (ivData.length != kCCBlockSizeAES128) return NO;
    if (ctShaWant.length != CC_SHA256_DIGEST_LENGTH) return NO;

    uint8_t ctShaGot[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(ctBytes.bytes, (CC_LONG)ctBytes.length, ctShaGot);
    BOOL shaMatch = _ox_cfg_ct_equal(ctShaGot, (const uint8_t *)ctShaWant.bytes, sizeof(ctShaGot));
    _ox_zero_mem(ctShaGot, sizeof(ctShaGot));
    if (!shaMatch) return NO;

    // Guard against stale in-flight response before touching license clock/state.
    @synchronized (self) {
        if (gen != self.generation) return NO;
    }

    // Sync trusted clock from ECDSA-signed server_time first (also completes any
    // pending clock migration so stored license features are loaded in RAM),
    // then verify tier entitlement and non-expired exp.
    double serverTime = [meta[OXS_K_STIME()] doubleValue];
    if (serverTime > 0 && isfinite(serverTime)) {
        [[XYZLicenseManager shared] noteVerifiedServerTime:serverTime];
    }
    if ([tier isEqualToString:fAdv] && ![[XYZLicenseManager shared] hasFeature:fAdv]) return NO;
    NSTimeInterval nowTrusted = [XYZLicenseManager shared].trustedNow;
    if (!isfinite(nowTrusted) || nowTrusted > (NSTimeInterval)exp) return NO;

    // STEP 3: Ephemeral P-256 ECDH + HKDF-SHA256 -> encKey(32) || macKey(32).
    NSDictionary *srvPubAttrs = @{
        (id)kSecAttrKeyType:       (id)kSecAttrKeyTypeECSECPrimeRandom,
        (id)kSecAttrKeyClass:      (id)kSecAttrKeyClassPublic,
        (id)kSecAttrKeySizeInBits: @256,
    };
    SecKeyRef srvPubKey = SecKeyCreateWithData((__bridge CFDataRef)serverPubData,
                                               (__bridge CFDictionaryRef)srvPubAttrs,
                                               NULL);
    if (!srvPubKey) return NO;

    CFErrorRef kxErr = NULL;
    NSData *sharedData = CFBridgingRelease(
        SecKeyCopyKeyExchangeResult(ephPriv,
                                    kSecKeyAlgorithmECDHKeyExchangeStandard,
                                    srvPubKey,
                                    (__bridge CFDictionaryRef)@{},
                                    &kxErr));
    CFRelease(srvPubKey);
    if (kxErr) { CFRelease(kxErr); kxErr = NULL; }
    if (sharedData.length != 32) return NO;

    uint8_t sharedZ[32];
    memcpy(sharedZ, sharedData.bytes, 32);

    // salt = SHA256(nonce_raw || server_pub_65 || client_pub_65)
    uint8_t salt[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_CTX shaCtx;
    CC_SHA256_Init(&shaCtx);
    CC_SHA256_Update(&shaCtx, nonceRaw.bytes, (CC_LONG)nonceRaw.length);
    CC_SHA256_Update(&shaCtx, serverPubData.bytes, (CC_LONG)serverPubData.length);
    CC_SHA256_Update(&shaCtx, clientPubData.bytes, (CC_LONG)clientPubData.length);
    CC_SHA256_Final(salt, &shaCtx);
    _ox_zero_mem(&shaCtx, sizeof(shaCtx));

    // info = UTF8("ox-bundle-v1|" + tier + "|" + device_id + "|" + iat + "|" + exp)
    NSString *infoStr = [NSString stringWithFormat:@"%@%@|%@|%lld|%lld",
                         OXS_BND_PFX(), tier, deviceID, (long long)iat, (long long)exp];
    NSData *infoData = [infoStr dataUsingEncoding:NSUTF8StringEncoding];

    uint8_t okm[64];
    BOOL hkdfOK = _ox_cfg_hkdf_sha256(sharedZ, sizeof(sharedZ),
                                      salt, sizeof(salt),
                                      (const uint8_t *)infoData.bytes, infoData.length,
                                      okm, sizeof(okm));
    _ox_zero_mem(sharedZ, sizeof(sharedZ));
    _ox_zero_mem(salt, sizeof(salt));
    if (!hkdfOK) {
        _ox_zero_mem(okm, sizeof(okm));
        return NO;
    }

    uint8_t encKey[32], macKey[32];
    memcpy(encKey, okm, 32);
    memcpy(macKey, okm + 32, 32);
    _ox_zero_mem(okm, sizeof(okm));

    // STEP 4: Constant-time Encrypt-then-MAC verify BEFORE decrypt.
    uint8_t macGot[CC_SHA256_DIGEST_LENGTH];
    CCHmacContext macCtx;
    CCHmacInit(&macCtx, kCCHmacAlgSHA256, macKey, sizeof(macKey));
    CCHmacUpdate(&macCtx, metaBytes.bytes, metaBytes.length);
    CCHmacUpdate(&macCtx, &sep, 1);
    CCHmacUpdate(&macCtx, ivData.bytes, ivData.length);
    CCHmacUpdate(&macCtx, ctBytes.bytes, ctBytes.length);
    CCHmacFinal(&macCtx, macGot);
    _ox_zero_mem(&macCtx, sizeof(macCtx));
    _ox_zero_mem(macKey, sizeof(macKey));

    BOOL macMatch = _ox_cfg_ct_equal(macGot, (const uint8_t *)macBytes.bytes, sizeof(macGot));
    _ox_zero_mem(macGot, sizeof(macGot));
    if (!macMatch) {
        _ox_zero_mem(encKey, sizeof(encKey));
        return NO;
    }

    // STEP 5: AES-256-CBC-PKCS7 decrypt into RAM, parse JSON, zero plaintext immediately.
    size_t ptCap = ctBytes.length + kCCBlockSizeAES128;
    uint8_t *ptBuf = (uint8_t *)malloc(ptCap);
    if (!ptBuf) {
        _ox_zero_mem(encKey, sizeof(encKey));
        return NO;
    }
    size_t ptOutLen = 0;
    CCCryptorStatus cst = CCCrypt(kCCDecrypt,
                                  kCCAlgorithmAES,
                                  kCCOptionPKCS7Padding,
                                  encKey, sizeof(encKey),
                                  ivData.bytes,
                                  ctBytes.bytes, ctBytes.length,
                                  ptBuf, ptCap,
                                  &ptOutLen);
    _ox_zero_mem(encKey, sizeof(encKey));
    if (cst != kCCSuccess || ptOutLen == 0) {
        _ox_zero_mem(ptBuf, ptCap);
        free(ptBuf);
        return NO;
    }

    NSData *ptData = [NSData dataWithBytesNoCopy:ptBuf length:ptOutLen freeWhenDone:NO];
    id parsed = [NSJSONSerialization JSONObjectWithData:ptData options:0 error:NULL];
    _ox_zero_mem(ptBuf, ptCap);
    free(ptBuf);

    if (![parsed isKindOfClass:[NSDictionary class]]) return NO;
    NSDictionary *payload = (NSDictionary *)parsed;
    if ([payload[@"schema_ver"] integerValue] != 1) return NO;
    NSArray *rawItems = payload[@"items"];
    NSArray *cats = payload[@"categories"];
    NSDictionary *gm = payload[OXS_BND_GMETA()];
    if (![rawItems isKindOfClass:[NSArray class]] ||
        ![cats isKindOfClass:[NSArray class]] ||
        ![gm isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    if ([tier isEqualToString:fAdv] && ![payload[fAdv] isKindOfClass:[NSDictionary class]]) {
        return NO;
    }

    NSMutableArray<NSDictionary<NSString *, id> *> *itemsArr = [NSMutableArray arrayWithCapacity:rawItems.count];
    NSMutableDictionary<NSNumber *, NSString *> *byID = [NSMutableDictionary dictionaryWithCapacity:rawItems.count];
    for (id entry in rawItems) {
        if (![entry isKindOfClass:[NSArray class]]) continue;
        NSArray *pair = (NSArray *)entry;
        if (pair.count < 2) continue;
        int32_t itemID = [pair[0] intValue];
        NSString *name = [pair[1] isKindOfClass:[NSString class]] ? pair[1] : nil;
        if (itemID <= 0 || name.length == 0) continue;
        NSNumber *num = @(itemID);
        [itemsArr addObject:@{ @"id": num, @"name": name }];
        byID[num] = name;
    }

    NSData *tokenHash = OXTokenSHA256(licenseToken);
    @synchronized (self) {
        if (gen != self.generation) return NO;
        self.payload = payload;
        self.itemsCache = [itemsArr copy];
        self.itemsByIDCache = [byID copy];
        self.tierValue = tier;
        self.lastFetchedTokenHash = tokenHash;
        self.fetchedMono = CACurrentMediaTime();
        self.ttlSeconds = ttl;
        self.expServerTime = (NSTimeInterval)exp;
        self.internalState = XYZConfigVaultStateReady;
        self.lastErrorText = nil;
    }
    return YES;
}

#pragma mark - Base / Guest Accessors

- (NSArray<NSDictionary<NSString *, id> *> *)items {
    BOOL notify = NO;
    NSArray *res = @[];
    @synchronized (self) {
        if ([self checkValidOrPurgeLocked:&notify] && self.itemsCache) {
            res = self.itemsCache;
        }
    }
    if (notify) {
        [self postChangeOnMain];
        [self ensureFreshIfNeeded];
    }
    return res;
}

- (NSString *)itemNameForID:(int32_t)itemID {
    BOOL notify = NO;
    NSString *res = nil;
    @synchronized (self) {
        if ([self checkValidOrPurgeLocked:&notify] && self.itemsByIDCache) {
            res = self.itemsByIDCache[@(itemID)];
        }
    }
    if (notify) {
        [self postChangeOnMain];
        [self ensureFreshIfNeeded];
    }
    return res;
}

- (NSArray<NSDictionary<NSString *, id> *> *)categories {
    BOOL notify = NO;
    NSArray *res = @[];
    @synchronized (self) {
        if ([self checkValidOrPurgeLocked:&notify]) {
            id c = self.payload[@"categories"];
            if ([c isKindOfClass:[NSArray class]]) res = c;
        }
    }
    if (notify) {
        [self postChangeOnMain];
        [self ensureFreshIfNeeded];
    }
    return res;
}

- (NSDictionary<NSString *, id> *)grantMeta {
    BOOL notify = NO;
    NSDictionary *res = nil;
    @synchronized (self) {
        if ([self checkValidOrPurgeLocked:&notify]) {
            id gm = self.payload[OXS_BND_GMETA()];
            if ([gm isKindOfClass:[NSDictionary class]]) res = gm;
        }
    }
    if (notify) {
        [self postChangeOnMain];
        [self ensureFreshIfNeeded];
    }
    return res;
}

#pragma mark - Advanced Accessors

- (NSDictionary<NSString *, id> *)advancedRoot {
    BOOL notify = NO;
    NSDictionary *res = nil;
    @synchronized (self) {
        if ([self checkValidOrPurgeLocked:&notify] && [self.tierValue isEqualToString:OXS_F_ADV()]) {
            id adv = self.payload[OXS_F_ADV()];
            if ([adv isKindOfClass:[NSDictionary class]]) res = adv;
        }
    }
    if (notify) {
        [self postChangeOnMain];
        [self ensureFreshIfNeeded];
    }
    return res;
}

- (NSArray<NSString *> *)advArrayForKey:(NSString *)key {
    if (key.length == 0) return @[];
    id v = [self advancedRoot][key];
    return [v isKindOfClass:[NSArray class]] ? v : @[];
}

- (NSDictionary<NSString *, id> *)advDictForKey:(NSString *)key {
    if (key.length == 0) return nil;
    id v = [self advancedRoot][key];
    return [v isKindOfClass:[NSDictionary class]] ? v : nil;
}

- (NSString *)advClassForKey:(NSString *)key {
    NSDictionary *d = [self advDictForKey:@"classes"];
    id v = d[key];
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

- (NSArray<NSString *> *)advHoldersForKey:(NSString *)key {
    NSDictionary *d = [self advDictForKey:@"holders"];
    id v = d[key];
    return [v isKindOfClass:[NSArray class]] ? v : @[];
}

- (NSString *)advMethodForKey:(NSString *)key {
    NSDictionary *d = [self advDictForKey:@"methods"];
    id v = d[key];
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

- (NSString *)advFieldForKey:(NSString *)key {
    NSDictionary *d = [self advDictForKey:@"fields"];
    id v = d[key];
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

- (NSString *)advSkinNameForID:(int32_t)skinID {
    NSDictionary *d = [self advDictForKey:@"skin_names"];
    id v = d[[NSString stringWithFormat:@"%d", skinID]];
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

- (NSArray<NSString *> *)advGlobalHolders {
    return [self advArrayForKey:@"global_holders"];
}

- (NSDictionary<NSString *, NSString *> *)advEquipLabels {
    return [self advDictForKey:@"equip_labels"] ?: @{};
}

- (NSDictionary<NSString *, NSString *> *)advEslotLabels {
    return [self advDictForKey:@"eslot_labels"] ?: @{};
}

- (NSString *)advEslotPrefix {
    id v = [self advancedRoot][@"eslot_prefix"];
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

- (NSArray<NSNumber *> *)advCardPresetTargets {
    id v = [self advancedRoot][@"card_preset_targets"];
    return [v isKindOfClass:[NSArray class]] ? v : @[];
}

- (int32_t)advCardPresetPool3Offset {
    id v = [self advancedRoot][@"card_preset_pool3_offset"];
    return [v isKindOfClass:[NSNumber class]] ? [v intValue] : -1;
}

- (NSDictionary<NSString *, NSDictionary *> *)advCardPoolRules {
    return [self advDictForKey:@"card_pool_rules"] ?: @{};
}

- (NSArray<NSString *> *)advRoleFieldList:(NSString *)subKey {
    NSDictionary *d = [self advDictForKey:@"role_fields"];
    id v = d[subKey];
    return [v isKindOfClass:[NSArray class]] ? v : @[];
}

@end

//
//  XYZLicenseManager.m
//

#import "XYZLicenseManager.h"
#import "XYZLicensePublicKey.h"
#import "XYZConfigVault.h"
#import "XYZSecStr.h"
#import <Security/Security.h>
#import <CommonCrypto/CommonDigest.h>
#import <CommonCrypto/CommonCryptor.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <mach-o/loader.h>
#import <mach-o/dyld.h>
#import <sys/sysctl.h>
#import <unistd.h>
#import <dlfcn.h>
#import <math.h>
#import <stdlib.h>
#import <ctype.h>

NSString *const XYZLicenseErrorDomain = @"ox.lic";

static const NSTimeInterval kXYZClockSkew  = 300;                 // 5 min
static const NSTimeInterval kXYZGuestTrial = 2 * 60 * 60;         // 2 hours
static const NSTimeInterval kXYZHeartbeat  = 180;                 // check every 3 min
static const NSTimeInterval kXYZOfflineMax = 10 * 60;             // hard stop after 10 min offline

static NSError *XYZMakeError(XYZLicenseErrorCode code, NSString *msg) {
    return [NSError errorWithDomain:OXS_DOM_LIC()
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: msg ?: @"授权错误"}];
}

#pragma mark - Standalone inline SHA-256 (immune to CommonCrypto hooks)

static inline uint32_t _ox_rotr32(uint32_t x, uint32_t n) {
    return (x >> n) | (x << (32u - n));
}

static void _ox_sha256_transform(uint32_t state[8], const uint8_t block[64]) {
    static const uint32_t k[64] = {
        0x428a2f98u,0x71374491u,0xb5c0fbcfu,0xe9b5dba5u,0x3956c25bu,0x59f111f1u,0x923f82a4u,0xab1c5ed5u,
        0xd807aa98u,0x12835b01u,0x243185beu,0x550c7dc3u,0x72be5d74u,0x80deb1feu,0x9bdc06a7u,0xc19bf174u,
        0xe49b69c1u,0xefbe4786u,0x0fc19dc6u,0x240ca1ccu,0x2de92c6fu,0x4a7484aau,0x5cb0a9dcu,0x76f988dau,
        0x983e5152u,0xa831c66du,0xb00327c8u,0xbf597fc7u,0xc6e00bf3u,0xd5a79147u,0x06ca6351u,0x14292967u,
        0x27b70a85u,0x2e1b2138u,0x4d2c6dfcu,0x53380d13u,0x650a7354u,0x766a0abbu,0x81c2c92eu,0x92722c85u,
        0xa2bfe8a1u,0xa81a664bu,0xc24b8b70u,0xc76c51a3u,0xd192e819u,0xd6990624u,0xf40e3585u,0x106aa070u,
        0x19a4c116u,0x1e376c08u,0x2748774cu,0x34b0bcb5u,0x391c0cb3u,0x4ed8aa4au,0x5b9cca4fu,0x682e6ff3u,
        0x748f82eeu,0x78a5636fu,0x84c87814u,0x8cc70208u,0x90befffau,0xa4506cebu,0xbef9a3f7u,0xc67178f2u
    };
    uint32_t w[64];
    for (int i = 0; i < 16; i++) {
        w[i] = ((uint32_t)block[i * 4] << 24) |
               ((uint32_t)block[i * 4 + 1] << 16) |
               ((uint32_t)block[i * 4 + 2] << 8) |
               ((uint32_t)block[i * 4 + 3]);
    }
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = _ox_rotr32(w[i - 15], 7) ^ _ox_rotr32(w[i - 15], 18) ^ (w[i - 15] >> 3);
        uint32_t s1 = _ox_rotr32(w[i - 2], 17) ^ _ox_rotr32(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
    uint32_t a = state[0], b = state[1], c = state[2], d = state[3];
    uint32_t e = state[4], f = state[5], g = state[6], h = state[7];
    for (int i = 0; i < 64; i++) {
        uint32_t S1 = _ox_rotr32(e, 6) ^ _ox_rotr32(e, 11) ^ _ox_rotr32(e, 25);
        uint32_t ch = (e & f) ^ ((~e) & g);
        uint32_t t1 = h + S1 + ch + k[i] + w[i];
        uint32_t S0 = _ox_rotr32(a, 2) ^ _ox_rotr32(a, 13) ^ _ox_rotr32(a, 22);
        uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t t2 = S0 + maj;
        h = g; g = f; f = e; e = d + t1;
        d = c; c = b; b = a; a = t1 + t2;
    }
    state[0] += a; state[1] += b; state[2] += c; state[3] += d;
    state[4] += e; state[5] += f; state[6] += g; state[7] += h;
    _ox_zero_mem(w, sizeof(w));
}

void _ox_sha256_inline(const uint8_t *data, size_t len, uint8_t out32[32]) {
    uint32_t state[8] = {
        0x6a09e667u, 0xbb67ae85u, 0x3c6ef372u, 0xa54ff53au,
        0x510e527fu, 0x9b05688cu, 0x1f83d9abu, 0x5be0cd19u
    };
    size_t pos = 0;
    while (len - pos >= 64) {
        _ox_sha256_transform(state, data + pos);
        pos += 64;
    }
    uint8_t tail[128];
    memset(tail, 0, sizeof(tail));
    size_t rem = len - pos;
    if (rem > 0) memcpy(tail, data + pos, rem);
    tail[rem] = 0x80u;
    size_t padLen = (rem < 56) ? 64 : 128;
    uint64_t bitLen = (uint64_t)len * 8ULL;
    for (int i = 0; i < 8; i++) {
        tail[padLen - 1 - i] = (uint8_t)((bitLen >> (i * 8)) & 0xFFu);
    }
    _ox_sha256_transform(state, tail);
    if (padLen == 128) _ox_sha256_transform(state, tail + 64);
    for (int i = 0; i < 8; i++) {
        out32[i * 4]     = (uint8_t)((state[i] >> 24) & 0xFFu);
        out32[i * 4 + 1] = (uint8_t)((state[i] >> 16) & 0xFFu);
        out32[i * 4 + 2] = (uint8_t)((state[i] >> 8) & 0xFFu);
        out32[i * 4 + 3] = (uint8_t)(state[i] & 0xFFu);
    }
    _ox_zero_mem(state, sizeof(state));
    _ox_zero_mem(tail, sizeof(tail));
}

#pragma mark - Anti-debugger / anti-Frida / ARM64 inline-hook detection

static BOOL _ox_strcasestr_ascii(const char *haystack, const char *needle) {
    if (!haystack || !needle || !needle[0]) return NO;
    size_t nlen = strlen(needle);
    for (const char *p = haystack; *p; p++) {
        size_t j = 0;
        while (j < nlen && p[j] && tolower((unsigned char)p[j]) == tolower((unsigned char)needle[j])) {
            j++;
        }
        if (j == nlen) return YES;
    }
    return NO;
}

static BOOL _ox_is_arm64_hooked(const void *fnPtr) {
#if defined(__aarch64__)
    if (!fnPtr) return NO;
    const uint32_t *ins = (const uint32_t *)fnPtr;
    uint32_t w0 = ins[0];
    uint32_t w1 = ins[1];
    // Frida / Substrate / ElleKit / Dobby classic ARM64 trampoline:
    // LDR X16, #8 (0x58000050) + BR X16 (0xD61F0200) or LDR X17 + BR X17
    if ((w0 == 0x58000050u && w1 == 0xD61F0200u) ||
        (w0 == 0x58000051u && w1 == 0xD61F0220u)) {
        return YES;
    }
    // Direct unconditional branch B <imm26> at very first instruction of function
    if ((w0 & 0xFC000000u) == 0x14000000u) {
        return YES;
    }
    // ADRP X16/X17 + ADD + BR X16/X17 hook stub
    if (((w0 & 0x9F00001Fu) == 0x90000010u || (w0 & 0x9F00001Fu) == 0x90000011u) &&
        (ins[2] == 0xD61F0200u || ins[2] == 0xD61F0220u)) {
        return YES;
    }
#else
    (void)fnPtr;
#endif
    return NO;
}

static uint32_t _ox_scan_dyld_re_tools(void) {
    uint32_t hit = 0;
    uint32_t imgCount = _dyld_image_count();
    char needle[40];
    for (uint32_t i = 0; i < imgCount && !hit; i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name) continue;
        for (size_t k = 0; k < OX_ANTI_NEEDLE_COUNT; k++) {
            size_t nlen = _ox_dec_anti_needle(k, needle, sizeof(needle));
            if (nlen > 0 && _ox_strcasestr_ascii(name, needle)) {
                hit |= (1u << (k + 4));
                _ox_zero_mem(needle, sizeof(needle));
                break;
            }
            _ox_zero_mem(needle, sizeof(needle));
        }
    }
    return hit;
}

static uint32_t _ox_check_env_live(BOOL includeDyldScan) {
    uint32_t mask = 0;
    // 1. P_TRACED via sysctl
    struct kinfo_proc info;
    memset(&info, 0, sizeof(info));
    size_t sz = sizeof(info);
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid() };
    if (sysctl(mib, 4, &info, &sz, NULL, 0) == 0) {
        if ((info.kp_proc.p_flag & P_TRACED) != 0) {
            mask |= (1u << 0);
        }
    }
    // 2. Prologue inline-hook check on critical internal & crypto functions
    if (_ox_is_arm64_hooked((const void *)&_ox_sec_gate_token) ||
        _ox_is_arm64_hooked((const void *)&_ox_sec_grant_token) ||
        _ox_is_arm64_hooked((const void *)&_ox_sec_text_seal_token) ||
        _ox_is_arm64_hooked((const void *)&SecKeyVerifySignature) ||
        _ox_is_arm64_hooked((const void *)&CCCrypt)) {
        mask |= (1u << 1);
    }
    // 3. Active RE instrumentation dylibs only (never passive jailbreak)
    if (includeDyldScan) {
        mask |= _ox_scan_dyld_re_tools();
    }
    return mask;
}

uint32_t _ox_sec_env_mask(void) {
    static double lastScanMono = -100.0;
    static uint32_t cachedDyldMask = 0;
    double now = CACurrentMediaTime();
    if (now - lastScanMono >= 15.0 || lastScanMono < 0.0) {
        cachedDyldMask = _ox_scan_dyld_re_tools();
        lastScanMono = now;
    }
    return _ox_check_env_live(NO) | cachedDyldMask;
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

static BOOL OXComputeOwnTextDigestRaw(uint8_t out32[32]) {
    Dl_info info;
    if (dladdr((const void *)&OXComputeOwnTextDigestRaw, &info) == 0 || !info.dli_fbase) return NO;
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

    _ox_sha256_inline(textPtr, textSize, out32);
    return YES;
}

static BOOL OXVerifyTextSealNow(void) {
    uint8_t got[32];
    if (!OXComputeOwnTextDigestRaw(got)) return NO;

    uint8_t want[32];
    uint8_t encCopy[32];
    for (size_t i = 0; i < 32; i++) encCopy[i] = gOXTextSeal.digestEnc[i];
    _ox_dec_bytes(want, encCopy, sizeof(encCopy), 0x5E);
    _ox_zero_mem(encCopy, sizeof(encCopy));

    uint8_t diff = (uint8_t)_ox_op_zero((uint32_t)got[0]);
    for (size_t i = 0; i < 32; i++) {
        diff |= (uint8_t)(got[i] ^ want[i]);
    }
    _ox_zero_mem(got, sizeof(got));
    _ox_zero_mem(want, sizeof(want));
    return (diff == 0) && (_ox_op_one((uint32_t)diff) == 1u);
}

BOOL _ox_sec_live_text_digest(uint8_t out32[32]) {
    if (!out32) return NO;
    if (!OXComputeOwnTextDigestRaw(out32)) return NO;
    // Silent poisoning: if debugger, Frida/RE dylib, inline hook, or local seal
    // tampering is active, corrupt the digest quietly so ox-bundle-v2 HKDF fails
    // with zero forensic clues.
    uint32_t envBad = _ox_check_env_live(YES);
    if (envBad != 0u || !OXVerifyTextSealNow()) {
        out32[0]  ^= (uint8_t)(0xA5u ^ (envBad & 0xFFu));
        out32[15] ^= 0x3Cu;
        out32[31] ^= 0x5Au;
    }
    return YES;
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
#if defined(__aarch64__) && defined(__APPLE__)
    // Direct ARM64 syscall: SYS_ptrace(26) with PT_DENY_ATTACH(31) — immune to dlsym/ptrace hooks
    __asm__ volatile(
        "mov x0, #31\n"
        "mov x1, #0\n"
        "mov x2, #0\n"
        "mov x3, #0\n"
        "mov x16, #26\n"
        "svc #0x80\n"
        :
        :
        : "x0", "x1", "x2", "x3", "x16", "memory"
    );
#else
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
#endif
}

void *_ox_sec_copy_pubkey(void) {
    return (void *)[[XYZLicenseManager shared] copyPublicKey];
}

#pragma mark - TLS Root CA SPKI Pinning (Let's Encrypt ISRG Root X2 + X1)

static void OXAppendDERLength(NSMutableData *buf, size_t len) {
    if (len < 0x80) {
        uint8_t b = (uint8_t)len;
        [buf appendBytes:&b length:1];
    } else if (len <= 0xFF) {
        uint8_t b[2] = { 0x81, (uint8_t)len };
        [buf appendBytes:b length:2];
    } else if (len <= 0xFFFF) {
        uint8_t b[3] = { 0x82, (uint8_t)((len >> 8) & 0xFF), (uint8_t)(len & 0xFF) };
        [buf appendBytes:b length:3];
    } else {
        uint8_t b[4] = { 0x83, (uint8_t)((len >> 16) & 0xFF), (uint8_t)((len >> 8) & 0xFF), (uint8_t)(len & 0xFF) };
        [buf appendBytes:b length:4];
    }
}

static BOOL OXComputeCertSPKISHA256(SecCertificateRef cert, uint8_t out32[32]) {
    if (!cert || !out32) return NO;
    SecKeyRef pubKey = SecCertificateCopyKey(cert);
    if (!pubKey) return NO;
    NSDictionary *attrs = CFBridgingRelease(SecKeyCopyAttributes(pubKey));
    NSData *rawKey = CFBridgingRelease(SecKeyCopyExternalRepresentation(pubKey, NULL));
    CFRelease(pubKey);
    if (![attrs isKindOfClass:[NSDictionary class]] || rawKey.length == 0) return NO;

    id keyType = attrs[(id)kSecAttrKeyType];
    NSInteger keyBits = [attrs[(id)kSecAttrKeySizeInBits] integerValue];

    const uint8_t *algBytes = NULL;
    size_t algLen = 0;
    // AlgorithmIdentifier DER sequences:
    // RSA (rsaEncryption + NULL)
    static const uint8_t kAlgRSA[]  = { 0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00 };
    // ECDSA P-256 (id-ecPublicKey + prime256v1)
    static const uint8_t kAlgP256[] = { 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07 };
    // ECDSA P-384 (id-ecPublicKey + secp384r1)
    static const uint8_t kAlgP384[] = { 0x30, 0x10, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06, 0x05, 0x2b, 0x81, 0x04, 0x00, 0x22 };

    if ([keyType isEqual:(id)kSecAttrKeyTypeRSA]) {
        algBytes = kAlgRSA;
        algLen = sizeof(kAlgRSA);
    } else if ([keyType isEqual:(id)kSecAttrKeyTypeECSECPrimeRandom]) {
        if (keyBits == 256) {
            algBytes = kAlgP256;
            algLen = sizeof(kAlgP256);
        } else if (keyBits == 384) {
            algBytes = kAlgP384;
            algLen = sizeof(kAlgP384);
        } else {
            return NO;
        }
    } else {
        return NO;
    }

    NSMutableData *bitString = [NSMutableData dataWithCapacity:rawKey.length + 6];
    uint8_t bitTag = 0x03;
    uint8_t unusedBits = 0x00;
    [bitString appendBytes:&bitTag length:1];
    OXAppendDERLength(bitString, 1 + rawKey.length);
    [bitString appendBytes:&unusedBits length:1];
    [bitString appendData:rawKey];

    NSMutableData *spki = [NSMutableData dataWithCapacity:algLen + bitString.length + 5];
    uint8_t seqTag = 0x30;
    [spki appendBytes:&seqTag length:1];
    OXAppendDERLength(spki, algLen + bitString.length);
    [spki appendBytes:algBytes length:algLen];
    [spki appendData:bitString];

    _ox_sha256_inline((const uint8_t *)spki.bytes, spki.length, out32);
    return YES;
}

static BOOL OXMatchPinnedRootSPKI(const uint8_t got32[32]) {
    // Encrypted Root CA SPKI SHA-256 pins (ISRG Root X2 + ISRG Root X1).
    static const uint8_t kPin0Enc[32] = {
        0x3c, 0x83, 0x03, 0xbc, 0x3f, 0x6a, 0x20, 0x70, 0xba, 0xe1, 0x42, 0x78, 0x28, 0x62, 0xe3, 0xf3,
        0x45, 0xfc, 0x8a, 0xbf, 0x4c, 0x48, 0x77, 0x58, 0x67, 0xd3, 0x0f, 0xfd, 0xc6, 0x34, 0x3d, 0xa4
    };
    static const uint8_t kPin1Enc[32] = {
        0x8b, 0x63, 0xfd, 0xa1, 0x4e, 0x89, 0x89, 0x00, 0x06, 0xcd, 0x4a, 0xe8, 0xe1, 0xdf, 0x67, 0x02,
        0x04, 0xb1, 0xe0, 0x74, 0x71, 0xba, 0x4c, 0x8f, 0xda, 0x75, 0xd2, 0xf7, 0xb1, 0x41, 0xc7, 0x2f
    };
    uint8_t want[32];
    const uint8_t *encs[2] = { kPin0Enc, kPin1Enc };
    const uint8_t seeds[2] = { 0x41u, 0x8Bu };
    BOOL matched = NO;
    for (int p = 0; p < 2; p++) {
        _ox_dec_bytes(want, encs[p], sizeof(want), seeds[p]);
        volatile uint8_t diff = 0;
        for (size_t i = 0; i < 32; i++) {
            diff |= (uint8_t)(got32[i] ^ want[i]);
        }
        _ox_zero_mem(want, sizeof(want));
        if (diff == 0) matched = YES;
    }
    return matched;
}

@interface XYZTLSPinDelegate : NSObject <NSURLSessionDelegate>
@end

@implementation XYZTLSPinDelegate

- (void)URLSession:(NSURLSession *)session
didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge
 completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential * _Nullable))completionHandler {
    if (![challenge.protectionSpace.authenticationMethod isEqualToString:NSURLAuthenticationMethodServerTrust]) {
        completionHandler(NSURLSessionAuthChallengePerformDefaultHandling, nil);
        return;
    }
    SecTrustRef serverTrust = challenge.protectionSpace.serverTrust;
    if (!serverTrust) {
        completionHandler(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
        return;
    }
    NSURL *expectedURL = [NSURL URLWithString:[XYZLicenseManager serverURL]];
    NSString *expectedHost = expectedURL.host;
    NSString *gotHost = challenge.protectionSpace.host;
    if (expectedHost.length == 0 || gotHost.length == 0 ||
        ![gotHost.lowercaseString isEqualToString:expectedHost.lowercaseString]) {
        completionHandler(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
        return;
    }

    SecPolicyRef sslPolicy = SecPolicyCreateSSL(true, (__bridge CFStringRef)expectedHost);
    if (sslPolicy) {
        SecTrustSetPolicies(serverTrust, sslPolicy);
        CFRelease(sslPolicy);
    }

    CFErrorRef trustErr = NULL;
    BOOL trusted = SecTrustEvaluateWithError(serverTrust, &trustErr);
    if (trustErr) CFRelease(trustErr);
    if (!trusted) {
        completionHandler(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
        return;
    }

    CFArrayRef chain = SecTrustCopyCertificateChain(serverTrust);
    if (!chain) {
        completionHandler(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
        return;
    }
    CFIndex count = CFArrayGetCount(chain);
    BOOL pinOK = NO;
    // Walk non-leaf certificates (index >= 1) in the validated chain to match pinned Root CA SPKI.
    // Any user-installed MITM proxy root CA will never match ISRG Root X1 / X2.
    for (CFIndex i = 1; i < count && !pinOK; i++) {
        SecCertificateRef cert = (SecCertificateRef)CFArrayGetValueAtIndex(chain, i);
        uint8_t spkiHash[32];
        if (OXComputeCertSPKISHA256(cert, spkiHash)) {
            if (OXMatchPinnedRootSPKI(spkiHash)) {
                pinOK = YES;
            }
            _ox_zero_mem(spkiHash, sizeof(spkiHash));
        }
    }
    CFRelease(chain);

    if (!pinOK) {
        completionHandler(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
        return;
    }
    completionHandler(NSURLSessionAuthChallengeUseCredential,
                      [NSURLCredential credentialForTrust:serverTrust]);
}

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
    return OXS_SRV_URL();
}

+ (NSURLSession *)pinnedSession {
    static NSURLSession *session;
    static XYZTLSPinDelegate *pinDelegate;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.URLCache = nil;
        cfg.HTTPCookieStorage = nil;
        cfg.HTTPCookieAcceptPolicy = NSHTTPCookieAcceptPolicyNever;
        cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalAndRemoteCacheData;
        cfg.timeoutIntervalForRequest = 12;
        cfg.timeoutIntervalForResource = 15;
        pinDelegate = [[XYZTLSPinDelegate alloc] init];
        session = [NSURLSession sessionWithConfiguration:cfg delegate:pinDelegate delegateQueue:nil];
    });
    return session;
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
    NSURLSessionDataTask *task = [[XYZLicenseManager pinnedSession] dataTaskWithRequest:req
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

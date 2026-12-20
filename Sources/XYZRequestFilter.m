#import "XYZRequestFilter.h"
#import "XYZI2.h"
#import <objc/runtime.h>
#import <UIKit/UIKit.h>
#import <pthread.h>
#import <fcntl.h>
#import <unistd.h>
#import <stdio.h>
#import <string.h>

static BOOL gXYZFilterEnabled = YES;
static NSUInteger gXYZCancelled = 0;
static NSUInteger gXYZSeen = 0;

// v40.0.85 request observation (diagnostics only; does not alter filtering).
static pthread_mutex_t gXYZWatchLock = PTHREAD_MUTEX_INITIALIZER;
static double gXYZWatchUntil = 0;
static int gXYZWatchFileCount = 0;
static const int kXYZWatchMaxFileLines = 1000;
#define kXYZNetRingCap 300
#define kXYZNetLineMax 200
static char gXYZNetRing[kXYZNetRingCap][kXYZNetLineMax];
static int gXYZNetRingNext = 0;
static int gXYZNetRingCount = 0;

static BOOL XYZWatchIsActive(void) {
    pthread_mutex_lock(&gXYZWatchLock);
    double until = gXYZWatchUntil;
    pthread_mutex_unlock(&gXYZWatchLock);
    return until > 0 && [NSDate timeIntervalSinceReferenceDate] <= until;
}

// Keep only the first 3 non-empty path segments; redact long / credential-like
// segments. Never logs query, fragment, headers, body, cookies or tokens.
static NSString *XYZRedactPathForLog(NSString *path) {
    if (path.length == 0) return @"";
    NSArray<NSString *> *parts = [path componentsSeparatedByString:@"/"];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    int kept = 0;
    for (NSString *p in parts) {
        if (p.length == 0) continue;
        if (kept >= 3) break;
        NSString *seg = p;
        BOOL redact = (seg.length > 32) ||
                      ([seg rangeOfString:@"="].location != NSNotFound) ||
                      ([seg rangeOfString:@"@"].location != NSNotFound) ||
                      ([seg rangeOfString:@":"].location != NSNotFound);
        if (!redact && seg.length >= 20) {
            NSCharacterSet *inv = [[NSCharacterSet alphanumericCharacterSet] invertedSet];
            if ([seg rangeOfCharacterFromSet:inv].location == NSNotFound) redact = YES;
        }
        if (!redact && seg.length >= 6) {
            NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
            NSInteger digitCount = 0;
            for (NSUInteger i = 0; i < seg.length; i++) {
                if ([digits characterIsMember:[seg characterAtIndex:i]]) digitCount++;
            }
            if (digitCount * 2 >= (NSInteger)seg.length) redact = YES;
        }
        if (redact) {
            seg = @"<r>";
        } else if (seg.length > 24) {
            seg = [[seg substringToIndex:24] stringByAppendingString:@".."];
        }
        [out addObject:seg];
        kept++;
    }
    return [@"/" stringByAppendingString:[out componentsJoinedByString:@"/"]];
}

static void XYZRecordWatchedRequest(NSURLRequest *request, NSString *host, NSString *path, BOOL cancelled) {
    @autoreleasepool {
        NSString *method = request.HTTPMethod ?: @"?";
        if (method.length > 12) method = [method substringToIndex:12];
        NSString *safeHost = host.length > 64 ? [host substringToIndex:64] : (host ?: @"");
        NSString *safePath = XYZRedactPathForLog(path ?: @"");
        if (safePath.length > 100) safePath = [safePath substringToIndex:100];
        char line[256];
        snprintf(line, sizeof(line), "net: %s %s%s%s",
                 method.UTF8String ?: "?", safeHost.UTF8String ?: "",
                 safePath.UTF8String ?: "", cancelled ? " [cancel]" : "");
        pthread_mutex_lock(&gXYZWatchLock);
        double until = gXYZWatchUntil;
        BOOL active = (until > 0 && [NSDate timeIntervalSinceReferenceDate] <= until);
        BOOL toFile = NO;
        if (active) {
            char *slot = gXYZNetRing[gXYZNetRingNext];
            strncpy(slot, line, kXYZNetLineMax - 1);
            slot[kXYZNetLineMax - 1] = 0;
            gXYZNetRingNext = (gXYZNetRingNext + 1) % kXYZNetRingCap;
            if (gXYZNetRingCount < kXYZNetRingCap) gXYZNetRingCount++;
            if (gXYZWatchFileCount < kXYZWatchMaxFileLines) {
                gXYZWatchFileCount++;
                toFile = YES;
            }
        }
        pthread_mutex_unlock(&gXYZWatchLock);
        if (!active || !toFile) return;
        const char *tf = XYZTraceFilePath().fileSystemRepresentation;
        if (!tf) return;
        int fd = open(tf, O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (fd < 0) return;
        char out[300];
        int n = snprintf(out, sizeof(out), "[net] %s\n", line);
        if (n > 0) {
            size_t len = (size_t)n < sizeof(out) ? (size_t)n : sizeof(out) - 1;
            ssize_t w = write(fd, out, len);
            (void)w;
        }
        close(fd);
    }
}

// Host + path fragments taken from the reference dylib's cancel protocol.
static NSString *const kXYZFilterHostA = @"netapi.joyapi.com";
static NSString *const kXYZFilterPathA = @"/account2/spc";
static NSString *const kXYZFilterHostB = @"log-api.pangolin-sdk-toutiao-b.com";
static NSString *const kXYZFilterPathC = @"/service/2/app_log/";

#pragma mark - Protocol

@interface XYZCancelProtocol : NSURLProtocol
@end

@implementation XYZCancelProtocol

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    @autoreleasepool {
        NSURL *url = request.URL;
        NSString *host = url.host.lowercaseString ?: @"";
        NSString *path = url.path.lowercaseString ?: @"";
        NSString *abs = url.absoluteString.lowercaseString ?: @"";

        BOOL match = NO;
        if (gXYZFilterEnabled) {
            gXYZSeen++;
            if (host.length && [host containsString:kXYZFilterHostA] &&
                [abs containsString:kXYZFilterPathA]) match = YES;
            if (host.length && [host containsString:kXYZFilterHostB]) match = YES;
            if ([abs containsString:kXYZFilterPathC]) match = YES;
        }
        if (XYZWatchIsActive()) {
            XYZRecordWatchedRequest(request, host, path, match);
        }
        return match;
    }
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

+ (BOOL)requestIsCacheEquivalent:(NSURLRequest *)a toRequest:(NSURLRequest *)b {
    return [super requestIsCacheEquivalent:a toRequest:b];
}

- (void)startLoading {
    gXYZCancelled++;
    NSError *err = [NSError errorWithDomain:NSURLErrorDomain
                                       code:NSURLErrorCancelled
                                   userInfo:@{NSLocalizedDescriptionKey: @"cancelled"}];
    [self.client URLProtocol:self didFailWithError:err];
}

- (void)stopLoading {
    // nothing to tear down: the load was failed synchronously
}

@end

@interface XYZRequestFilter ()
+ (void)injectIntoConfiguration:(NSURLSessionConfiguration *)cfg;
@end

#pragma mark - Session configuration injection

// NSURLSession only consults protocolClasses, so +registerClass: alone is not
// enough for Unity's NSURLSession backend. The reference mod stores the
// original default/ephemeral configurations for the same reason; we inject the
// protocol class into every configuration that gets handed out instead.
@implementation NSURLSessionConfiguration (XYZFilter)

+ (NSURLSessionConfiguration *)xyz_defaultSessionConfiguration {
    NSURLSessionConfiguration *cfg = [self xyz_defaultSessionConfiguration];
    [XYZRequestFilter injectIntoConfiguration:cfg];
    return cfg;
}

+ (NSURLSessionConfiguration *)xyz_ephemeralSessionConfiguration {
    NSURLSessionConfiguration *cfg = [self xyz_ephemeralSessionConfiguration];
    [XYZRequestFilter injectIntoConfiguration:cfg];
    return cfg;
}

@end

@implementation XYZRequestFilter

+ (void)install {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSURLProtocol registerClass:[XYZCancelProtocol class]];

        Class cls = [NSURLSessionConfiguration class];
        Method origDefault = class_getClassMethod(cls, @selector(defaultSessionConfiguration));
        Method mineDefault = class_getClassMethod(cls, @selector(xyz_defaultSessionConfiguration));
        if (origDefault && mineDefault) method_exchangeImplementations(origDefault, mineDefault);

        Method origEphemeral = class_getClassMethod(cls, @selector(ephemeralSessionConfiguration));
        Method mineEphemeral = class_getClassMethod(cls, @selector(xyz_ephemeralSessionConfiguration));
        if (origEphemeral && mineEphemeral) method_exchangeImplementations(origEphemeral, mineEphemeral);

        // Existing shared session(s) were created before the swizzle.
        @try {
            [self injectIntoConfiguration:[NSURLSessionConfiguration defaultSessionConfiguration]];
            [self injectIntoConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration]];
        } @catch (__unused NSException *e) { }
    });
}

+ (void)injectIntoConfiguration:(NSURLSessionConfiguration *)cfg {
    if (!cfg) return;
    Class mine = [XYZCancelProtocol class];
    NSArray<Class> *current = cfg.protocolClasses;
    if (current && [current containsObject:mine]) return;
    NSMutableArray<Class> *list = [NSMutableArray arrayWithObject:mine];
    if (current) [list addObjectsFromArray:current];
    cfg.protocolClasses = list;
}

+ (BOOL)isEnabled { return gXYZFilterEnabled; }

+ (void)setEnabled:(BOOL)enabled { gXYZFilterEnabled = enabled; }

+ (NSUInteger)cancelCount { return gXYZCancelled; }

+ (void)watchRequestsForSeconds:(NSTimeInterval)seconds {
    double clamped = seconds;
    if (clamped > 600) clamped = 600;
    pthread_mutex_lock(&gXYZWatchLock);
    if (clamped <= 0) {
        gXYZWatchUntil = 0;
        gXYZWatchFileCount = 0;
    } else {
        gXYZWatchUntil = [NSDate timeIntervalSinceReferenceDate] + clamped;
        gXYZWatchFileCount = 0;
    }
    gXYZNetRingNext = 0;
    gXYZNetRingCount = 0;
    pthread_mutex_unlock(&gXYZWatchLock);
    if (clamped > 0) {
        XYZTraceC("netWatch: start %.0fs (host+path only, no query/body)", clamped);
    }
}

+ (NSString *)statusSummary {
    return [NSString stringWithFormat:@"%@　已拦截 %lu 次（共检查 %lu 个请求）",
            gXYZFilterEnabled ? @"已开启" : @"已关闭",
            (unsigned long)gXYZCancelled, (unsigned long)gXYZSeen];
}

@end
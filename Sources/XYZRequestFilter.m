#import "XYZRequestFilter.h"
#import "XYZI2.h"
#import <objc/runtime.h>
#import <UIKit/UIKit.h>
#import <pthread.h>
#import <fcntl.h>
#import <unistd.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>

static BOOL gXYZFilterEnabled = YES;

// Counters (protected by gXYZCountLock).
static pthread_mutex_t gXYZCountLock = PTHREAD_MUTEX_INITIALIZER;
static NSUInteger gXYZCancelled = 0;
static NSUInteger gXYZSeen = 0;
static NSUInteger gXYZTaskSeen = 0;
static NSUInteger gXYZTaskMatched = 0;

static void XYZCountCancelledInc(void) {
    pthread_mutex_lock(&gXYZCountLock);
    gXYZCancelled++;
    pthread_mutex_unlock(&gXYZCountLock);
}
static void XYZCountSeenInc(void) {
    pthread_mutex_lock(&gXYZCountLock);
    gXYZSeen++;
    pthread_mutex_unlock(&gXYZCountLock);
}
static void XYZCountTaskSeenInc(void) {
    pthread_mutex_lock(&gXYZCountLock);
    gXYZTaskSeen++;
    pthread_mutex_unlock(&gXYZCountLock);
}
static void XYZCountTaskMatchedInc(void) {
    pthread_mutex_lock(&gXYZCountLock);
    gXYZTaskMatched++;
    pthread_mutex_unlock(&gXYZCountLock);
}
static NSUInteger XYZCancelledCount(void) {
    pthread_mutex_lock(&gXYZCountLock);
    NSUInteger v = gXYZCancelled;
    pthread_mutex_unlock(&gXYZCountLock);
    return v;
}
static NSUInteger XYZSeenCount(void) {
    pthread_mutex_lock(&gXYZCountLock);
    NSUInteger v = gXYZSeen;
    pthread_mutex_unlock(&gXYZCountLock);
    return v;
}
static NSUInteger XYZTaskSeenCount(void) {
    pthread_mutex_lock(&gXYZCountLock);
    NSUInteger v = gXYZTaskSeen;
    pthread_mutex_unlock(&gXYZCountLock);
    return v;
}
static NSUInteger XYZTaskMatchedCount(void) {
    pthread_mutex_lock(&gXYZCountLock);
    NSUInteger v = gXYZTaskMatched;
    pthread_mutex_unlock(&gXYZCountLock);
    return v;
}

// v40.0.86 request observation (diagnostics only; does not alter filtering
// except for the protocol path, which uses the same match rules as before).
static pthread_mutex_t gXYZWatchLock = PTHREAD_MUTEX_INITIALIZER;
static double gXYZWatchUntil = 0;
static int gXYZWatchFileCount = 0;
static const int kXYZWatchMaxFileLines = 2000;

static BOOL XYZWatchIsActive(void) {
    pthread_mutex_lock(&gXYZWatchLock);
    double until = gXYZWatchUntil;
    pthread_mutex_unlock(&gXYZWatchLock);
    return until > 0 && [NSDate timeIntervalSinceReferenceDate] <= until;
}

// Host + path fragments taken from the reference dylib's cancel protocol.
static NSString *const kXYZFilterHostA = @"netapi.joyapi.com";
static NSString *const kXYZFilterPathA = @"/account2/spc";
static NSString *const kXYZFilterHostB = @"log-api.pangolin-sdk-toutiao-b.com";
static NSString *const kXYZFilterPathC = @"/service/2/app_log/";

/// 1 = game rule (netapi + /account2/spc), 2 = SDK rule, 0 = no match.
/// Evaluated regardless of the on/off switch so observation lines can label
/// which rule matched.
static int XYZFilterRuleForRequest(NSURLRequest *request) {
    NSURL *url = request.URL;
    if (!url) return 0;
    NSString *host = url.host.lowercaseString ?: @"";
    NSString *abs = url.absoluteString.lowercaseString ?: @"";
    if (host.length && [host containsString:kXYZFilterHostA] &&
        [abs containsString:kXYZFilterPathA]) return 1;
    if (host.length && [host containsString:kXYZFilterHostB]) return 2;
    if ([abs containsString:kXYZFilterPathC]) return 2;
    return 0;
}

#pragma mark - Redaction (method + host + redacted path only)

static NSString *XYZRedactedMethodForLog(NSString *method) {
    if (method.length == 0 || method.length > 8) return @"?";
    NSCharacterSet *upper = [NSCharacterSet characterSetWithCharactersInString:
                             @"ABCDEFGHIJKLMNOPQRSTUVWXYZ"];
    if ([method stringByTrimmingCharactersInSet:upper].length > 0) return @"?";
    return method;
}

static NSString *XYZRedactedHostForLog(NSString *host) {
    if (host.length == 0) return @"";
    NSString *lower = host.lowercaseString;
    if (lower.length > 64) return @"<host>";
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
                               @"abcdefghijklmnopqrstuvwxyz0123456789.-"];
    if ([lower stringByTrimmingCharactersInSet:allowed].length > 0) return @"<host>";
    return lower;
}

// Keep only the first 3 non-empty segments of the percent-encoded path.
// Segments that could carry ids/tokens/credentials are replaced with <r>.
static NSString *XYZRedactEncodedPathForLog(NSString *encodedPath) {
    if (encodedPath.length == 0) return @"/";
    NSArray<NSString *> *parts = [encodedPath componentsSeparatedByString:@"/"];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
                               @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_"];
    int kept = 0;
    for (NSString *p in parts) {
        if (p.length == 0) continue;
        if (kept >= 3) break;
        NSString *seg = p;
        BOOL bad = NO;
        if (seg.length > 16) bad = YES;
        if (!bad && [seg stringByTrimmingCharactersInSet:allowed].length > 0) bad = YES;
        if (!bad && seg.length >= 12) {
            BOOL hasLetter = NO, hasDigit = NO;
            for (NSUInteger i = 0; i < seg.length; i++) {
                unichar c = [seg characterAtIndex:i];
                if (c >= '0' && c <= '9') hasDigit = YES;
                else if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) hasLetter = YES;
            }
            if (hasLetter && hasDigit) bad = YES;
        }
        if (!bad && seg.length >= 6) {
            NSInteger digits = 0;
            for (NSUInteger i = 0; i < seg.length; i++) {
                unichar c = [seg characterAtIndex:i];
                if (c >= '0' && c <= '9') digits++;
            }
            if (digits * 2 >= (NSInteger)seg.length) bad = YES;
        }
        if (bad) seg = @"<r>";
        [out addObject:seg];
        kept++;
    }
    return [@"/" stringByAppendingString:[out componentsJoinedByString:@"/"]];
}

static void XYZWriteTraceLine(NSString *body) {
    if (body.length == 0) return;
    NSString *line = [NSString stringWithFormat:@"[%8.3f] %@\n", XYZTraceNow(), body];
    const char *utf8 = line.UTF8String;
    if (!utf8) return;
    const char *tf = XYZTraceFilePath().fileSystemRepresentation;
    if (!tf) return;
    int fd = open(tf, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd < 0) return;
    size_t len = strlen(utf8);
    if (len > 0) {
        ssize_t w = write(fd, utf8, len);
        (void)w;
    }
    close(fd);
}

/// tag: @"net" (protocol entry) or @"netTask" (resumed task observation).
/// cancelRule: nil, @"game" or @"sdk" (protocol only; means actually cancelled).
static void XYZRecordWatchedLine(NSString *tag, NSURLRequest *request, int rule, NSString *cancelRule) {
    @autoreleasepool {
        NSURL *url = request.URL;
        if (!url) return;
        NSString *method = XYZRedactedMethodForLog(request.HTTPMethod ?: @"?");
        NSString *host = XYZRedactedHostForLog(url.host ?: @"");
        NSString *encPath = @"";
        @try {
            NSURLComponents *comp = [NSURLComponents componentsWithURL:url
                                              resolvingAgainstBaseURL:NO];
            encPath = comp.percentEncodedPath ?: @"";
        } @catch (__unused NSException *e) {
            encPath = url.path ?: @"";
        }
        NSString *path = XYZRedactEncodedPathForLog(encPath);
        NSMutableString *body = [NSMutableString stringWithFormat:@"%@: %@ %@%@",
                                 tag, method, host, path];
        if ([tag isEqualToString:@"net"]) {
            if (cancelRule.length) [body appendFormat:@" [cancel:%@]", cancelRule];
        } else {
            if (rule == 1) [body appendString:@" [match:game]"];
            else if (rule == 2) [body appendString:@" [match:sdk]"];
        }
        pthread_mutex_lock(&gXYZWatchLock);
        double until = gXYZWatchUntil;
        BOOL active = (until > 0 && [NSDate timeIntervalSinceReferenceDate] <= until);
        BOOL toFile = NO;
        if (active && gXYZWatchFileCount < kXYZWatchMaxFileLines) {
            gXYZWatchFileCount++;
            toFile = YES;
        }
        pthread_mutex_unlock(&gXYZWatchLock);
        if (!active || !toFile) return;
        XYZWriteTraceLine(body);
    }
}

/// Called from the protocol entry points. Counts seen requests, records the
/// observation line, and returns whether the request must be cancelled.
static BOOL XYZProtocolShouldCancel(NSURLRequest *request) {
    if (!request) return NO;
    int rule = XYZFilterRuleForRequest(request);
    BOOL enabled = gXYZFilterEnabled;
    if (enabled) XYZCountSeenInc();
    BOOL match = enabled && rule != 0;
    if (XYZWatchIsActive()) {
        NSString *cancelRule = match ? (rule == 1 ? @"game" : @"sdk") : nil;
        XYZRecordWatchedLine(@"net", request, rule, cancelRule);
    }
    return match;
}

#pragma mark - Read-only NSURLSessionTask resume observation (extension)

// Each hooked class gets its own trampoline slot bound to that class's
// original -resume IMP, so a subclass override calling [super resume] simply
// dispatches to the base trampoline (which calls the base original) without
// any object-class lookup or recursion. The thread-local guard makes sure one
// resume dispatch is observed/counted only once across the super chain.
#define kXYZResumeMaxHooks 16
static IMP gXYZResumeOrig[kXYZResumeMaxHooks];
static int gXYZResumeHookCount = 0;
static __thread int tXYZInResume = 0;

static void XYZObserveTaskResume(id obj) {
    if (![obj isKindOfClass:[NSURLSessionTask class]]) return;
    NSURLSessionTask *task = (NSURLSessionTask *)obj;
    if (task.state != NSURLSessionTaskStateSuspended) return;
    if (gXYZFilterEnabled) XYZCountTaskSeenInc();
    if (!XYZWatchIsActive()) return;
    NSURLRequest *req = task.originalRequest ?: task.currentRequest;
    if (!req) return;
    int rule = XYZFilterRuleForRequest(req);
    if (gXYZFilterEnabled && rule != 0) XYZCountTaskMatchedInc();
    XYZRecordWatchedLine(@"netTask", req, rule, nil);
}

#define XYZ_DEFINE_RESUME_TRAMP(N) \
static void XYZResumeTramp##N(id self, SEL _cmd) { \
    BOOL outer = (tXYZInResume == 0); \
    @try { \
        if (outer) { \
            tXYZInResume = 1; \
            @autoreleasepool { XYZObserveTaskResume(self); } \
        } \
        IMP orig = gXYZResumeOrig[N]; \
        if (orig) ((void (*)(id, SEL))orig)(self, _cmd); \
    } @finally { \
        if (outer) tXYZInResume = 0; \
    } \
}

XYZ_DEFINE_RESUME_TRAMP(0)
XYZ_DEFINE_RESUME_TRAMP(1)
XYZ_DEFINE_RESUME_TRAMP(2)
XYZ_DEFINE_RESUME_TRAMP(3)
XYZ_DEFINE_RESUME_TRAMP(4)
XYZ_DEFINE_RESUME_TRAMP(5)
XYZ_DEFINE_RESUME_TRAMP(6)
XYZ_DEFINE_RESUME_TRAMP(7)
XYZ_DEFINE_RESUME_TRAMP(8)
XYZ_DEFINE_RESUME_TRAMP(9)
XYZ_DEFINE_RESUME_TRAMP(10)
XYZ_DEFINE_RESUME_TRAMP(11)
XYZ_DEFINE_RESUME_TRAMP(12)
XYZ_DEFINE_RESUME_TRAMP(13)
XYZ_DEFINE_RESUME_TRAMP(14)
XYZ_DEFINE_RESUME_TRAMP(15)

static const IMP gXYZResumeTrampIMPs[kXYZResumeMaxHooks] = {
    (IMP)XYZResumeTramp0, (IMP)XYZResumeTramp1, (IMP)XYZResumeTramp2, (IMP)XYZResumeTramp3,
    (IMP)XYZResumeTramp4, (IMP)XYZResumeTramp5, (IMP)XYZResumeTramp6, (IMP)XYZResumeTramp7,
    (IMP)XYZResumeTramp8, (IMP)XYZResumeTramp9, (IMP)XYZResumeTramp10, (IMP)XYZResumeTramp11,
    (IMP)XYZResumeTramp12, (IMP)XYZResumeTramp13, (IMP)XYZResumeTramp14, (IMP)XYZResumeTramp15,
};

static BOOL XYZIsResumeTrampolineIMP(IMP imp) {
    for (int i = 0; i < kXYZResumeMaxHooks; i++) {
        if (imp == gXYZResumeTrampIMPs[i]) return YES;
    }
    return NO;
}

static BOOL XYZClassIsSubclassOf(Class cls, Class base) {
    Class c = class_getSuperclass(cls);
    while (c) {
        if (c == base) return YES;
        c = class_getSuperclass(c);
    }
    return NO;
}

static int XYZInstallResumeHookOnClass(Class cls, IMP origIMP) {
    if (gXYZResumeHookCount >= kXYZResumeMaxHooks) return -1;
    Method m = class_getInstanceMethod(cls, @selector(resume));
    if (!m) return -1;
    const char *types = method_getTypeEncoding(m);
    if (!types) types = "v16@0:8";
    int slot = gXYZResumeHookCount++;
    gXYZResumeOrig[slot] = origIMP;
    class_replaceMethod(cls, @selector(resume), gXYZResumeTrampIMPs[slot], types);
    return slot;
}

static void XYZInstallResumeHooks(void) {
    Class base = [NSURLSessionTask class];
    if (!base) return;
    Method bm = class_getInstanceMethod(base, @selector(resume));
    if (!bm) return;
    IMP baseOrig = method_getImplementation(bm);
    if (XYZInstallResumeHookOnClass(base, baseOrig) < 0) return;

    NSMutableArray<NSString *> *names = [NSMutableArray array];
    int dropped = 0;
    int count = objc_getClassList(NULL, 0);
    if (count > 0) {
        Class *classes = (Class *)malloc(sizeof(Class) * (size_t)count);
        if (classes) {
            int got = objc_getClassList(classes, count);
            for (int i = 0; i < got; i++) {
                Class c = classes[i];
                if (!c || c == base) continue;
                if (class_isMetaClass(c)) continue;
                if (!XYZClassIsSubclassOf(c, base)) continue;
                // Only classes that declare their own -resume need a slot; a
                // class that merely inherits the (already hooked) base method
                // is covered by the base trampoline.
                Method own = NULL;
                unsigned int methodCount = 0;
                Method *methods = class_copyMethodList(c, &methodCount);
                if (methods) {
                    for (unsigned int j = 0; j < methodCount; j++) {
                        if (method_getName(methods[j]) == @selector(resume)) {
                            own = methods[j];
                            break;
                        }
                    }
                    free(methods);
                }
                if (!own) continue;
                IMP imp = method_getImplementation(own);
                if (XYZIsResumeTrampolineIMP(imp)) continue;
                int slot = XYZInstallResumeHookOnClass(c, imp);
                if (slot >= 0) [names addObject:NSStringFromClass(c) ?: @"?"];
                else dropped++;
            }
            free(classes);
        }
    }
    XYZTrace(@"filter: resumeHook base=1 subclasses=%lu dropped=%d %@",
             (unsigned long)names.count, dropped,
             names.count ? [names componentsJoinedByString:@","] : @"");
}

#pragma mark - Protocol

@interface XYZCancelProtocol : NSURLProtocol
@property (nonatomic, assign) BOOL xyzFinished;
@end

@implementation XYZCancelProtocol

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    @autoreleasepool {
        return XYZProtocolShouldCancel(request);
    }
}

+ (BOOL)canInitWithTask:(NSURLSessionTask *)task {
    @autoreleasepool {
        NSURLRequest *req = task.originalRequest ?: task.currentRequest;
        return XYZProtocolShouldCancel(req);
    }
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

- (instancetype)initWithTask:(NSURLSessionTask *)task
              cachedResponse:(NSCachedURLResponse *)cachedResponse
                      client:(id<NSURLProtocolClient>)client {
    return [super initWithTask:task cachedResponse:cachedResponse client:client];
}

+ (BOOL)requestIsCacheEquivalent:(NSURLRequest *)a toRequest:(NSURLRequest *)b {
    return [super requestIsCacheEquivalent:a toRequest:b];
}

- (void)xyz_failCancelledOnce {
    // Keep a strong reference across the callback so the instance cannot be
    // deallocated before objc_sync_exit if the client drops it synchronously.
    __strong typeof(self) keep = self;
    // @synchronized is recursive: a client callback that synchronously re-enters
    // stopLoading on the same thread will not deadlock, while another thread's
    // stopLoading waits until this callback has returned.
    @synchronized (keep) {
        if (keep.xyzFinished) return;
        keep.xyzFinished = YES;
        NSError *err = [NSError errorWithDomain:NSURLErrorDomain
                                           code:NSURLErrorCancelled
                                       userInfo:@{NSLocalizedDescriptionKey: @"cancelled"}];
        [keep.client URLProtocol:keep didFailWithError:err];
    }
}

- (void)startLoading {
    XYZCountCancelledInc();
    [self xyz_failCancelledOnce];
}

- (void)stopLoading {
    @synchronized (self) {
        self.xyzFinished = YES;
    }
}

@end

@interface XYZRequestFilter ()
+ (void)injectIntoConfiguration:(NSURLSessionConfiguration *)cfg;
+ (void)prepareConfigurationForSession:(NSURLSessionConfiguration *)cfg;
@end

#pragma mark - Session configuration / session creation injection (extension)

// NSURLSession only consults protocolClasses, so +registerClass: alone is not
// enough for Unity's NSURLSession backend. The reference mod aliases the
// default/ephemeral configuration factories; we keep that and additionally
// inject into every session created via +sessionWithConfiguration:... (a
// project extension, needed when a session is built from a stored/custom
// configuration). +sharedSession and background sessions cannot be injected
// after creation and are only observed by the read-only task logger.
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

@implementation NSURLSession (XYZFilter)

+ (NSURLSession *)xyz_sessionWithConfiguration:(NSURLSessionConfiguration *)configuration
                                      delegate:(id<NSURLSessionDelegate>)delegate
                                 delegateQueue:(NSOperationQueue *)delegateQueue {
    [XYZRequestFilter prepareConfigurationForSession:configuration];
    return [self xyz_sessionWithConfiguration:configuration delegate:delegate delegateQueue:delegateQueue];
}

+ (NSURLSession *)xyz_sessionWithConfiguration:(NSURLSessionConfiguration *)configuration {
    [XYZRequestFilter prepareConfigurationForSession:configuration];
    return [self xyz_sessionWithConfiguration:configuration];
}

@end

@implementation XYZRequestFilter

+ (void)install {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSURLProtocol registerClass:[XYZCancelProtocol class]];

        Class cfgCls = [NSURLSessionConfiguration class];
        Method origDefault = class_getClassMethod(cfgCls, @selector(defaultSessionConfiguration));
        Method mineDefault = class_getClassMethod(cfgCls, @selector(xyz_defaultSessionConfiguration));
        if (origDefault && mineDefault) method_exchangeImplementations(origDefault, mineDefault);

        Method origEphemeral = class_getClassMethod(cfgCls, @selector(ephemeralSessionConfiguration));
        Method mineEphemeral = class_getClassMethod(cfgCls, @selector(xyz_ephemeralSessionConfiguration));
        if (origEphemeral && mineEphemeral) method_exchangeImplementations(origEphemeral, mineEphemeral);

        Class sessCls = [NSURLSession class];
        Method origFull = class_getClassMethod(sessCls, @selector(sessionWithConfiguration:delegate:delegateQueue:));
        Method mineFull = class_getClassMethod(sessCls, @selector(xyz_sessionWithConfiguration:delegate:delegateQueue:));
        if (origFull && mineFull) method_exchangeImplementations(origFull, mineFull);

        Method origOne = class_getClassMethod(sessCls, @selector(sessionWithConfiguration:));
        Method mineOne = class_getClassMethod(sessCls, @selector(xyz_sessionWithConfiguration:));
        if (origOne && mineOne) method_exchangeImplementations(origOne, mineOne);

        @autoreleasepool {
            XYZInstallResumeHooks();
        }
    });
}

+ (void)injectIntoConfiguration:(NSURLSessionConfiguration *)cfg {
    if (!cfg) return;
    @try {
        Class mine = [XYZCancelProtocol class];
        NSArray<Class> *current = cfg.protocolClasses;
        if (current && [current containsObject:mine]) return;
        NSMutableArray<Class> *list = [NSMutableArray arrayWithObject:mine];
        if (current) [list addObjectsFromArray:current];
        cfg.protocolClasses = list;
    } @catch (__unused NSException *e) { }
}

+ (void)prepareConfigurationForSession:(NSURLSessionConfiguration *)cfg {
    if (!cfg) return;
    [self injectIntoConfiguration:cfg];
    if (!XYZWatchIsActive()) return;
    BOOL injected = NO;
    NSUInteger protocols = 0;
    @try {
        NSArray<Class> *current = cfg.protocolClasses;
        protocols = current.count;
        injected = [current containsObject:[XYZCancelProtocol class]];
    } @catch (__unused NSException *e) { }
    XYZTrace(@"filter: session cfg=%@ injected=%d protocols=%lu",
             NSStringFromClass([cfg class]) ?: @"?", injected ? 1 : 0,
             (unsigned long)protocols);
}

+ (BOOL)isEnabled { return gXYZFilterEnabled; }

+ (void)setEnabled:(BOOL)enabled { gXYZFilterEnabled = enabled; }

+ (NSUInteger)cancelCount { return XYZCancelledCount(); }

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
    pthread_mutex_unlock(&gXYZWatchLock);
    if (clamped > 0) {
        XYZTrace(@"netWatch: start %.0fs %@ taskSeen=%lu taskMatched=%lu",
                 clamped, [self statusSummary],
                 (unsigned long)XYZTaskSeenCount(), (unsigned long)XYZTaskMatchedCount());
    } else {
        XYZTraceC("netWatch: stop");
    }
}

+ (void)extendRequestWatchForSeconds:(NSTimeInterval)seconds {
    double clamped = seconds;
    if (clamped <= 0) return;
    if (clamped > 600) clamped = 600;
    double now = [NSDate timeIntervalSinceReferenceDate];
    pthread_mutex_lock(&gXYZWatchLock);
    BOOL expired = (gXYZWatchUntil <= now);
    gXYZWatchUntil = now + clamped;
    if (expired) gXYZWatchFileCount = 0;
    pthread_mutex_unlock(&gXYZWatchLock);
    XYZTrace(@"netWatch: extend %.0fs (panel close)", clamped);
}

+ (NSString *)statusSummary {
    return [NSString stringWithFormat:@"%@　已拦截 %lu 次（共检查 %lu 个请求）",
            gXYZFilterEnabled ? @"已开启" : @"已关闭",
            (unsigned long)XYZCancelledCount(), (unsigned long)XYZSeenCount()];
}

@end
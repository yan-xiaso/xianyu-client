#import "XYZRequestFilter.h"
#import <objc/runtime.h>
#import <UIKit/UIKit.h>

static BOOL gXYZFilterEnabled = YES;
static NSUInteger gXYZCancelled = 0;
static NSUInteger gXYZSeen = 0;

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
    if (!gXYZFilterEnabled) return NO;
    @autoreleasepool {
        gXYZSeen++;
        NSURL *url = request.URL;
        NSString *host = url.host.lowercaseString ?: @"";
        NSString *path = url.path.lowercaseString ?: @"";
        NSString *abs = url.absoluteString.lowercaseString ?: @"";

        BOOL match = NO;
        if (host.length && [host containsString:kXYZFilterHostA] &&
            [abs containsString:kXYZFilterPathA]) match = YES;
        if (host.length && [host containsString:kXYZFilterHostB]) match = YES;
        if ([abs containsString:kXYZFilterPathC]) match = YES;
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

+ (NSString *)statusSummary {
    return [NSString stringWithFormat:@"%@　已拦截 %lu 次（共检查 %lu 个请求）",
            gXYZFilterEnabled ? @"已开启" : @"已关闭",
            (unsigned long)gXYZCancelled, (unsigned long)gXYZSeen];
}

@end
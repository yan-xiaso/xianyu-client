#import "IL2CPPBridge.h"
#import <dlfcn.h>
#import <stdint.h>

static NSString *const kIL2CPPErrorDomain = @"IL2CPPError";

// ---- IL2CPP API (resolved at runtime from UnityFramework) ----
typedef void *Il2CppDomain;
typedef void *Il2CppAssembly;
typedef void *Il2CppImage;
typedef void *Il2CppClass;
typedef void *MethodInfo;
typedef void *Il2CppObject;
typedef void *Il2CppException;

static void *(*p_domain_get)(void) = NULL;
static void **(*p_domain_get_assemblies)(void *, size_t *) = NULL;
static void *(*p_assembly_get_image)(void *) = NULL;
static void *(*p_class_from_name)(void *, const char *, const char *) = NULL;
static void *(*p_class_get_method_from_name)(void *, const char *, int) = NULL;
static void *(*p_class_get_methods)(void *, void **) = NULL;
static const char *(*p_method_get_name)(void *) = NULL;
static uint32_t (*p_method_get_flags)(void *, uint32_t *) = NULL;
static void *(*p_runtime_invoke)(void *, void *, void **, void **) = NULL;
static void (*p_format_exception)(void *, char *, int) = NULL;
static const char *(*p_image_get_name)(void *) = NULL;

static void *XYZFindSymbol(const char *name) {
    return dlsym(RTLD_DEFAULT, name);
}

static void XYZLoadIL2CPP(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        p_domain_get                = (void *(*)(void))XYZFindSymbol("il2cpp_domain_get");
        p_domain_get_assemblies     = (void **(*)(void *, size_t *))XYZFindSymbol("il2cpp_domain_get_assemblies");
        p_assembly_get_image        = (void *(*)(void *))XYZFindSymbol("il2cpp_assembly_get_image");
        p_class_from_name           = (void *(*)(void *, const char *, const char *))XYZFindSymbol("il2cpp_class_from_name");
        p_class_get_method_from_name= (void *(*)(void *, const char *, int))XYZFindSymbol("il2cpp_class_get_method_from_name");
        p_class_get_methods         = (void *(*)(void *, void **))XYZFindSymbol("il2cpp_class_get_methods");
        p_method_get_name           = (const char *(*)(void *))XYZFindSymbol("il2cpp_method_get_name");
        p_method_get_flags          = (uint32_t (*)(void *, uint32_t *))XYZFindSymbol("il2cpp_method_get_flags");
        p_runtime_invoke            = (void *(*)(void *, void *, void **, void **))XYZFindSymbol("il2cpp_runtime_invoke");
        p_format_exception          = (void (*)(void *, char *, int))XYZFindSymbol("il2cpp_format_exception");
        p_image_get_name            = (const char *(*)(void *))XYZFindSymbol("il2cpp_image_get_name");
    });
}

static NSError *XYZError(NSString *msg) {
    return [NSError errorWithDomain:kIL2CPPErrorDomain
                               code:1
                           userInfo:@{NSLocalizedDescriptionKey: msg}];
}

@implementation IL2CPPBridge

+ (BOOL)isAvailable {
    XYZLoadIL2CPP();
    return p_domain_get && p_domain_get_assemblies && p_assembly_get_image &&
           p_class_from_name && p_class_get_method_from_name && p_runtime_invoke;
}

+ (void *)findClass:(const char *)name imageName:(NSString * _Nullable * _Nullable)outImage {
    if (![self isAvailable]) return NULL;
    void *domain = p_domain_get();
    if (!domain) return NULL;

    size_t count = 0;
    void **assemblies = p_domain_get_assemblies(domain, &count);
    if (!assemblies) return NULL;

    for (size_t i = 0; i < count; i++) {
        void *image = p_assembly_get_image(assemblies[i]);
        if (!image) continue;

        void *klass = p_class_from_name(image, "", name);
        if (!klass) klass = p_class_from_name(image, "UnityEngine", name);
        if (klass) {
            if (outImage && p_image_get_name) {
                const char *img = p_image_get_name(image);
                *outImage = img ? @(img) : @"?";
            }
            return klass;
        }
    }
    return NULL;
}

+ (NSString *)diagnostics {
    if (![self isAvailable]) {
        return @"IL2CPP symbols not found. Is UnityFramework loaded?";
    }

    NSMutableString *out = [NSMutableString string];
    void *domain = p_domain_get();
    size_t count = 0;
    void **assemblies = p_domain_get_assemblies(domain, &count);
    [out appendFormat:@"assemblies: %zu\n", count];

    void *klass = [self findClass:"UIGameManager" imageName:NULL];
    if (!klass) {
        [out appendString:@"UIGameManager: NOT FOUND\n"];
        for (size_t i = 0; i < count && i < 8; i++) {
            void *image = p_assembly_get_image(assemblies[i]);
            const char *img = (image && p_image_get_name) ? p_image_get_name(image) : "?";
            [out appendFormat:@"  image[%zu]=%s\n", i, img ? img : "?"];
        }
        return out;
    }

    [out appendString:@"UIGameManager: FOUND\nmethods:\n"];
    void *iter = NULL;
    int shown = 0;
    while (shown < 300) {
        void *method = p_class_get_methods(klass, &iter);
        if (!method) break;
        const char *name = p_method_get_name ? p_method_get_name(method) : "?";
        uint32_t flags = 0;
        if (p_method_get_flags) p_method_get_flags(method, &flags);
        [out appendFormat:@"  %s (flags=0x%x)\n", name ? name : "?", flags];
        shown++;
    }
    return out;
}

+ (BOOL)grantItemID:(int)itemID
             amount:(int)amount
            quality:(int)quality
         outputType:(int)outputType
              error:(NSError **)error {
    if (![self isAvailable]) {
        if (error) *error = XYZError(@"IL2CPP 未就绪（UnityFramework 未加载？）");
        return NO;
    }

    void *klass = [self findClass:"UIGameManager" imageName:NULL];
    if (!klass) {
        if (error) *error = XYZError(@"找不到 UIGameManager 类");
        return NO;
    }

    const char *methodNames[] = { "AddAllData", "AddData", "GrantItem", "AddItem" };
    const int argCounts[] = { 4, 3, 5, 2 };
    void *method = NULL;
    int usedArgc = 0;
    for (size_t i = 0; i < sizeof(methodNames) / sizeof(methodNames[0]) && !method; i++) {
        for (size_t j = 0; j < sizeof(argCounts) / sizeof(argCounts[0]); j++) {
            method = p_class_get_method_from_name(klass, methodNames[i], argCounts[j]);
            if (method) { usedArgc = argCounts[j]; break; }
        }
    }
    if (!method) {
        if (error) *error = XYZError(@"找不到 AddAllData/AddData（运行诊断查看方法表）");
        return NO;
    }

    uint32_t flags = 0;
    if (p_method_get_flags) p_method_get_flags(method, &flags);
    const uint32_t kStatic = 0x0010;
    if (!(flags & kStatic)) {
        if (error) *error = XYZError(@"目标方法不是静态方法，需要先取得实例（TODO）");
        return NO;
    }

    int32_t a = itemID, b = amount, c = quality, d = outputType;
    void *params[5] = { &a, &b, &c, &d, NULL };
    void *exc = NULL;
    p_runtime_invoke(method, NULL, params, &exc);
    (void)usedArgc;

    if (exc) {
        char buf[1024] = {0};
        if (p_format_exception) p_format_exception(exc, buf, sizeof(buf));
        if (error) *error = XYZError([NSString stringWithFormat:@"IL2CPP 异常: %s", buf]);
        return NO;
    }
    return YES;
}

@end

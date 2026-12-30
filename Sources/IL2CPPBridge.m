#import "IL2CPPBridge.h"
#import "XYZConfigVault.h"
#import "XYZSecStr.h"
#import <stdlib.h>
#import <dlfcn.h>
#import <stdint.h>

static NSString *const kIL2CPPErrorDomain = @"IL2CPPError";
static NSString *sLastGrantSummary = nil;

static NSDictionary<NSString *, id> *XYZGrantMeta(void) {
    return [[XYZConfigVault shared] grantMeta];
}

// ---- IL2CPP API (resolved at runtime from UnityFramework) ----
typedef void *Il2CppDomain;
typedef void *Il2CppAssembly;
typedef void *Il2CppImage;
typedef void *Il2CppClass;
typedef void *Il2CppType;
typedef void *MethodInfo;
typedef void *FieldInfo;
typedef void *PropertyInfo;
typedef void *Il2CppObject;
typedef void *Il2CppArray;
typedef void *Il2CppException;

static void *(*p_domain_get)(void) = NULL;
static void **(*p_domain_get_assemblies)(void *, size_t *) = NULL;
static void *(*p_assembly_get_image)(void *) = NULL;
static void *(*p_class_from_name)(void *, const char *, const char *) = NULL;
static void *(*p_class_get_method_from_name)(void *, const char *, int) = NULL;
static void *(*p_class_get_methods)(void *, void **) = NULL;
static const char *(*p_method_get_name)(void *) = NULL;
static uint32_t (*p_method_get_flags)(void *, uint32_t *) = NULL;
static void *(*p_method_get_param)(void *, uint32_t) = NULL;
static const char *(*p_method_get_param_name)(void *, uint32_t) = NULL;
static void *(*p_method_get_return_type)(void *) = NULL;
static const char *(*p_type_get_name)(void *) = NULL;
static void *(*p_class_get_type)(void *) = NULL;
static void *(*p_class_from_type)(void *) = NULL;
static void *(*p_type_get_object)(void *) = NULL;
static void (*p_runtime_class_init)(void *) = NULL;
static void *(*p_runtime_invoke)(void *, void *, void **, void **) = NULL;
static void (*p_format_exception)(void *, char *, int) = NULL;
static const char *(*p_image_get_name)(void *) = NULL;
static void *(*p_class_get_fields)(void *, void **) = NULL;
static const char *(*p_field_get_name)(void *) = NULL;
static void *(*p_field_get_type)(void *) = NULL;
static uint32_t (*p_field_get_flags)(void *) = NULL;
static void (*p_field_static_get_value)(void *, void *) = NULL;
static void (*p_field_get_value)(void *, void *, void *) = NULL;
static void *(*p_class_get_properties)(void *, void **) = NULL;
static const char *(*p_property_get_name)(void *) = NULL;
static uint32_t (*p_array_length)(void *) = NULL;
static size_t (*p_image_get_class_count)(void *) = NULL;
static void *(*p_image_get_class)(void *, size_t) = NULL;
static const char *(*p_class_get_name)(void *) = NULL;
static const char *(*p_class_get_namespace)(void *) = NULL;
static void *(*p_object_new)(void *) = NULL;
static void *(*p_string_new)(const char *) = NULL;
static void *(*p_thread_attach)(void *) = NULL;
static uint32_t (*p_gchandle_new)(void *, int) = NULL;
static void *(*p_gchandle_get_target)(uint32_t) = NULL;
static void (*p_gchandle_free)(uint32_t) = NULL;
static void *(*p_object_get_class)(void *) = NULL;
static void *(*p_object_unbox)(void *) = NULL;

static void *XYZFindSymbol(const char *name) {
    return dlsym(RTLD_DEFAULT, name);
}

#define XYZ_BIND(fn, name) do { if (!fn) fn = (void *)XYZFindSymbol(name); } while (0)

static void XYZLoadIL2CPP(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        XYZ_BIND(p_domain_get, "il2cpp_domain_get");
        XYZ_BIND(p_domain_get_assemblies, "il2cpp_domain_get_assemblies");
        XYZ_BIND(p_assembly_get_image, "il2cpp_assembly_get_image");
        XYZ_BIND(p_class_from_name, "il2cpp_class_from_name");
        XYZ_BIND(p_class_get_method_from_name, "il2cpp_class_get_method_from_name");
        XYZ_BIND(p_class_get_methods, "il2cpp_class_get_methods");
        XYZ_BIND(p_method_get_name, "il2cpp_method_get_name");
        XYZ_BIND(p_method_get_flags, "il2cpp_method_get_flags");
        XYZ_BIND(p_method_get_param, "il2cpp_method_get_param");
        XYZ_BIND(p_method_get_param_name, "il2cpp_method_get_param_name");
        XYZ_BIND(p_method_get_return_type, "il2cpp_method_get_return_type");
        XYZ_BIND(p_type_get_name, "il2cpp_type_get_name");
        XYZ_BIND(p_class_get_type, "il2cpp_class_get_type");
        XYZ_BIND(p_class_from_type, "il2cpp_class_from_type");
        XYZ_BIND(p_type_get_object, "il2cpp_type_get_object");
        XYZ_BIND(p_runtime_class_init, "il2cpp_runtime_class_init");
        XYZ_BIND(p_runtime_invoke, "il2cpp_runtime_invoke");
        XYZ_BIND(p_format_exception, "il2cpp_format_exception");
        XYZ_BIND(p_image_get_name, "il2cpp_image_get_name");
        XYZ_BIND(p_class_get_fields, "il2cpp_class_get_fields");
        XYZ_BIND(p_field_get_name, "il2cpp_field_get_name");
        XYZ_BIND(p_field_get_type, "il2cpp_field_get_type");
        XYZ_BIND(p_field_get_flags, "il2cpp_field_get_flags");
        XYZ_BIND(p_field_static_get_value, "il2cpp_field_static_get_value");
        XYZ_BIND(p_field_get_value, "il2cpp_field_get_value");
        XYZ_BIND(p_class_get_properties, "il2cpp_class_get_properties");
        XYZ_BIND(p_property_get_name, "il2cpp_property_get_name");
        XYZ_BIND(p_array_length, "il2cpp_array_length");
        XYZ_BIND(p_image_get_class_count, "il2cpp_image_get_class_count");
        XYZ_BIND(p_image_get_class, "il2cpp_image_get_class");
        XYZ_BIND(p_class_get_name, "il2cpp_class_get_name");
        XYZ_BIND(p_class_get_namespace, "il2cpp_class_get_namespace");
        XYZ_BIND(p_object_new, "il2cpp_object_new");
        XYZ_BIND(p_string_new, "il2cpp_string_new");
        XYZ_BIND(p_thread_attach, "il2cpp_thread_attach");
        XYZ_BIND(p_gchandle_new, "il2cpp_gchandle_new");
        XYZ_BIND(p_gchandle_get_target, "il2cpp_gchandle_get_target");
        XYZ_BIND(p_gchandle_free, "il2cpp_gchandle_free");
        XYZ_BIND(p_object_get_class, "il2cpp_object_get_class");
        XYZ_BIND(p_object_unbox, "il2cpp_object_unbox");
    });
}

// il2cpp_runtime_invoke requires the calling thread to belong to the IL2CPP
// domain. The UI runs on the app's main thread, but attach is idempotent and
// the original mod did the same before every invoke.
static void XYZAttachThread(void) {
    if (!p_thread_attach || !p_domain_get) return;
    void *domain = p_domain_get();
    if (domain) p_thread_attach(domain);
}

static NSError *XYZError(NSString *msg) {
    return [NSError errorWithDomain:kIL2CPPErrorDomain
                               code:1
                           userInfo:@{NSLocalizedDescriptionKey: msg}];
}

// il2cpp_method_get_flags returns the flags and writes invoker flags to the
// out parameter. The previous code checked the out parameter, which reported
// every method as non-static.
static uint32_t XYZMethodFlags(void *method) {
    if (!method || !p_method_get_flags) return 0;
    uint32_t invokerFlags = 0;
    return p_method_get_flags(method, &invokerFlags);
}

static BOOL XYZMethodIsStatic(void *method) {
    return (XYZMethodFlags(method) & 0x0010u) != 0; // METHOD_ATTRIBUTE_STATIC
}

static BOOL XYZFieldIsStatic(void *field) {
    if (!field || !p_field_get_flags) return NO;
    return (p_field_get_flags(field) & 0x0010u) != 0;
}

static void *XYZClassGetField(void *klass, const char *name) {
    typedef void *(*FieldFromNameFn)(void *, const char *);
    static FieldFromNameFn fieldFromName = NULL;
    if (!fieldFromName) fieldFromName = (FieldFromNameFn)XYZFindSymbol("il2cpp_class_get_field_from_name");
    if (!fieldFromName || !klass || !name) return NULL;
    return fieldFromName(klass, name);
}

static NSString *XYZTypeName(void *type) {
    if (!type || !p_type_get_name) return @"?";
    const char *name = p_type_get_name(type);
    return name ? @(name) : @"?";
}

static NSString *XYZParamList(void *method) {
    if (!method || !p_method_get_param) return @"()";
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (uint32_t i = 0; i < 12; i++) {
        void *type = p_method_get_param(method, i);
        if (!type) break;
        NSString *typeName = XYZTypeName(type);
        const char *pname = p_method_get_param_name ? p_method_get_param_name(method, i) : NULL;
        if (pname && pname[0]) {
            [parts addObject:[NSString stringWithFormat:@"%@ %s", typeName, pname]];
        } else {
            [parts addObject:typeName];
        }
    }
    NSString *ret = @"void";
    if (p_method_get_return_type) ret = XYZTypeName(p_method_get_return_type(method));
    return [NSString stringWithFormat:@"(%@) -> %@", [parts componentsJoinedByString:@", "], ret];
}

static void *XYZFindClass(const char *namespaceName, const char *name, NSString **outImage) {
    if (!p_domain_get || !p_domain_get_assemblies || !p_assembly_get_image || !p_class_from_name) {
        return NULL;
    }
    void *domain = p_domain_get();
    if (!domain) return NULL;
    size_t count = 0;
    void **assemblies = p_domain_get_assemblies(domain, &count);
    if (!assemblies) return NULL;

    for (size_t i = 0; i < count; i++) {
        void *image = p_assembly_get_image(assemblies[i]);
        if (!image) continue;
        void *klass = p_class_from_name(image, namespaceName, name);
        if (klass) {
            if (outImage) {
                const char *img = p_image_get_name ? p_image_get_name(image) : NULL;
                *outImage = img ? @(img) : @"?";
            }
            return klass;
        }
    }
    return NULL;
}

static BOOL XYZLooksLikePointer(void *ptr) {
    uintptr_t v = (uintptr_t)ptr;
    return v > 0x1000 && (v % 8) == 0;
}

// Il2CppArray on 64-bit: 16-byte object header + 8-byte bounds + 4-byte length
// + 4-byte padding, so element 0 starts at +32.
static void *XYZArrayObjectAt(Il2CppArray array, uint32_t index) {
    if (!array || !p_array_length || index >= p_array_length(array)) return NULL;
    void **data = (void **)((uint8_t *)array + 32);
    return data[index];
}

#pragma mark - Instance resolution

// The original mod obtained the manager from the live scene via
// UnityEngine.Object.FindObjectOfType(typeof(UIGameManager)). Calling AddAllData
// on a static/prefab reference instead can corrupt equipment creation, so the
// scene object must be tried first.
static void *XYZFindSceneInstance(void *klass, NSString **outHow) {
    if (!p_class_get_type || !p_type_get_object || !p_runtime_invoke) return NULL;
    void *objectClass = XYZFindClass("UnityEngine", "Object", NULL);
    if (!objectClass) return NULL;

    void *typeObj = p_type_get_object(p_class_get_type(klass));
    if (!typeObj) return NULL;

    static const char *finders[] = { "FindObjectOfType", "FindFirstObjectByType", "FindAnyObjectByType" };
    for (size_t i = 0; i < sizeof(finders) / sizeof(finders[0]); i++) {
        void *finder = p_class_get_method_from_name
            ? p_class_get_method_from_name(objectClass, finders[i], 1) : NULL;
        if (!finder || !XYZMethodIsStatic(finder)) continue;
        void *params[1] = { typeObj };
        void *exc = NULL;
        void *value = p_runtime_invoke(finder, NULL, params, &exc);
        if (!exc && XYZLooksLikePointer(value)) {
            if (outHow) *outHow = [NSString stringWithFormat:@"UnityEngine.Object.%s", finders[i]];
            return value;
        }
    }

    static const struct { const char *name; int argc; } arrayFinders[] = {
        { "FindObjectsOfType", 1 },
        { "FindObjectsOfType", 2 },      // (Type, bool includeInactive)
        { "FindObjectsOfTypeAll", 1 },   // includes inactive / loaded
    };
    for (size_t i = 0; i < sizeof(arrayFinders) / sizeof(arrayFinders[0]); i++) {
        void *finder = p_class_get_method_from_name
            ? p_class_get_method_from_name(objectClass, arrayFinders[i].name, arrayFinders[i].argc) : NULL;
        if (!finder || !XYZMethodIsStatic(finder)) continue;

        uint8_t includeInactive = 1;
        void *params[2] = { typeObj, &includeInactive };
        void *exc = NULL;
        void *array = p_runtime_invoke(finder, NULL, params, &exc);
        if (exc || !array) continue;
        void *value = XYZArrayObjectAt(array, 0);
        if (XYZLooksLikePointer(value)) {
            if (outHow) {
                *outHow = [NSString stringWithFormat:@"UnityEngine.Object.%s[0]",
                           arrayFinders[i].name];
            }
            return value;
        }
    }

    return NULL;
}

static void *XYZResolveInstance(void *klass, NSString **outHow) {
    if (!klass) return NULL;

    // 1. Live scene object (same as the original mod).
    void *scene = XYZFindSceneInstance(klass, outHow);
    if (scene) return scene;

    NSDictionary *gm = XYZGrantMeta();

    // 2. Static singleton field, fallback only.
    NSArray *fieldNames = [gm[@"singleton_fields"] isKindOfClass:[NSArray class]] ? gm[@"singleton_fields"] : @[];
    if (p_field_get_name && p_field_static_get_value) {
        for (NSString *fname in fieldNames) {
            if (![fname isKindOfClass:[NSString class]] || fname.length == 0) continue;
            void *field = XYZClassGetField(klass, fname.UTF8String);
            if (!field || !XYZFieldIsStatic(field)) continue;
            void *value = NULL;
            p_field_static_get_value(field, &value);
            if (XYZLooksLikePointer(value)) {
                if (outHow) *outHow = [NSString stringWithFormat:@"静态字段 %@", fname];
                return value;
            }
        }
    }

    // 3. Static property getter, fallback only.
    NSArray *getterNames = [gm[@"singleton_getters"] isKindOfClass:[NSArray class]] ? gm[@"singleton_getters"] : @[];
    if (p_class_get_method_from_name && p_runtime_invoke) {
        for (NSString *gname in getterNames) {
            if (![gname isKindOfClass:[NSString class]] || gname.length == 0) continue;
            void *getter = p_class_get_method_from_name(klass, gname.UTF8String, 0);
            if (!getter || !XYZMethodIsStatic(getter)) continue;
            void *exc = NULL;
            void *value = p_runtime_invoke(getter, NULL, NULL, &exc);
            if (!exc && XYZLooksLikePointer(value)) {
                if (outHow) *outHow = [NSString stringWithFormat:@"静态属性 %@", gname];
                return value;
            }
        }
    }

    if (outHow) *outHow = @"未找到实例";
    return NULL;
}

#pragma mark - Enums / System.Random

static NSArray<NSDictionary *> *XYZEnumFields(void *type) {
    if (!type || !p_class_from_type || !p_class_get_fields ||
        !p_field_get_name || !p_field_static_get_value) {
        return nil;
    }
    void *klass = p_class_from_type(type);
    if (!klass) return nil;

    NSMutableArray<NSDictionary *> *fields = [NSMutableArray array];
    void *iter = NULL;
    while (YES) {
        void *field = p_class_get_fields(klass, &iter);
        if (!field) break;
        if (!XYZFieldIsStatic(field)) continue;
        const char *name = p_field_get_name(field);
        int64_t raw = 0;
        p_field_static_get_value(field, &raw);
        [fields addObject:@{
            @"name": name ? @(name) : @"?",
            @"value": @((int32_t)raw),
        }];
    }
    return fields;
}

// OUTPUTTYPE is an enum. The original mod's panel defaulted to index 0
// ("不发送"), so honour the caller's value when it is a real enum member.
// Only fall back to a name-based guess when the value is not in the enum.
static int32_t XYZChooseEnumValue(void *type, int32_t preferred, NSString **outDetail) {
    NSArray<NSDictionary *> *fields = XYZEnumFields(type);
    if (fields.count == 0) {
        if (outDetail) *outDetail = @"枚举值不可读，使用传入值";
        return preferred;
    }

    NSMutableString *all = [NSMutableString string];
    for (NSDictionary *f in fields) {
        [all appendFormat:@"%@=%@ ", f[@"name"], f[@"value"]];
    }

    for (NSDictionary *f in fields) {
        if ([f[@"value"] intValue] == preferred) {
            if (outDetail) *outDetail = [NSString stringWithFormat:@"使用传入值 %d (%@)", preferred, all];
            return preferred;
        }
    }

    NSDictionary *gm = XYZGrantMeta();
    NSArray *preferredWords = [gm[@"enum_keywords"] isKindOfClass:[NSArray class]] ? gm[@"enum_keywords"] : @[];
    for (NSString *kw in preferredWords) {
        if (![kw isKindOfClass:[NSString class]] || kw.length == 0) continue;
        for (NSDictionary *f in fields) {
            NSString *lower = [f[@"name"] lowercaseString];
            if ([lower containsString:kw]) {
                if (outDetail) *outDetail = [NSString stringWithFormat:@"%@ (%@)", f[@"name"], all];
                return [f[@"value"] intValue];
            }
        }
    }

    NSDictionary *first = fields.firstObject;
    if (outDetail) *outDetail = [NSString stringWithFormat:@"%@ (%@)", first[@"name"], all];
    return [first[@"value"] intValue];
}

static void *XYZNewRandom(void) {
    void *randomClass = XYZFindClass("System", "Random", NULL);
    if (!randomClass) return NULL;
    if (p_runtime_class_init) p_runtime_class_init(randomClass);

    void *obj = p_object_new ? p_object_new(randomClass) : NULL;
    void *ctor = p_class_get_method_from_name
        ? p_class_get_method_from_name(randomClass, ".ctor", 0) : NULL;
    if (!obj || !ctor) return NULL;

    void *exc = NULL;
    p_runtime_invoke(ctor, obj, NULL, &exc);
    return exc ? NULL : obj;
}

static int32_t XYZListCount(void *list) {
    if (!list || !p_object_get_class || !p_class_get_method_from_name ||
        !p_runtime_invoke || !p_object_unbox) {
        return -1;
    }
    void *klass = p_object_get_class(list);
    void *getCount = p_class_get_method_from_name(klass, "get_Count", 0);
    if (!getCount) return -1;
    void *exc = NULL;
    void *boxed = p_runtime_invoke(getCount, list, NULL, &exc);
    if (exc || !boxed) return -1;
    void *raw = p_object_unbox(boxed);
    return raw ? *(int32_t *)raw : -1;
}

#pragma mark - Save API scan

static BOOL XYZNameHas(NSString *lowercaseName, NSArray<NSString *> *keys) {
    for (NSString *key in keys) {
        if ([lowercaseName containsString:key]) return YES;
    }
    return NO;
}

// Enumerates every loaded class and prints save/sync/upload style members.
// This is diagnostic only: it does not invoke anything.
static void XYZAppendSaveScan(NSMutableString *out) {
    if (!p_domain_get || !p_domain_get_assemblies || !p_assembly_get_image ||
        !p_image_get_class_count || !p_image_get_class) {
        [out appendString:@"(scan unavailable: il2cpp image APIs missing)\n"];
        return;
    }

    NSArray<NSString *> *classKeys = @[
        @"save", @"sync", @"upload", @"submit", @"flush", @"persist",
        @"playerdata", @"gamedata", @"datamanager", @"network",
        @"server", @"mail", @"bag", @"role",
    ];
    NSArray<NSString *> *methodKeys = @[
        @"save", @"sync", @"upload", @"submit", @"flush", @"persist",
        @"send", @"req", @"report", @"commit", @"dirty", @"update",
    ];

    size_t assemblyCount = 0;
    void **assemblies = p_domain_get_assemblies(p_domain_get(), &assemblyCount);
    if (!assemblies) {
        [out appendString:@"(no assemblies)\n"];
        return;
    }

    int matchedClasses = 0;
    int printed = 0;
    for (size_t a = 0; a < assemblyCount && matchedClasses < 40; a++) {
        void *image = p_assembly_get_image(assemblies[a]);
        if (!image) continue;

        size_t classCount = p_image_get_class_count(image);
        for (size_t i = 0; i < classCount && matchedClasses < 40; i++) {
            void *klass = p_image_get_class(image, i);
            if (!klass) continue;

            const char *cname = p_class_get_name ? p_class_get_name(klass) : NULL;
            const char *cns = p_class_get_namespace ? p_class_get_namespace(klass) : NULL;
            NSString *name = cname ? @(cname) : @"?";
            NSString *ns = cns ? @(cns) : @"";
            NSString *full = ns.length ? [NSString stringWithFormat:@"%@.%@", ns, name] : name;

            if (!XYZNameHas(full.lowercaseString, classKeys)) continue;
            matchedClasses++;

            [out appendFormat:@"\n== %@ ==\n", full];

            void *iter = NULL;
            int scanned = 0;
            while (scanned < 80 && printed < 300) {
                void *method = p_class_get_methods ? p_class_get_methods(klass, &iter) : NULL;
                if (!method) break;
                const char *mname = p_method_get_name ? p_method_get_name(method) : NULL;
                NSString *methodName = mname ? @(mname) : @"?";
                if (XYZNameHas(methodName.lowercaseString, methodKeys)) {
                    [out appendFormat:@"%@ :: %@ %@\n", full, methodName, XYZParamList(method)];
                    printed++;
                }
                scanned++;
            }
        }
    }

    NSDictionary *gm = XYZGrantMeta();
    NSString *mgrName = [gm[@"mgr_class"] isKindOfClass:[NSString class]] ? gm[@"mgr_class"] : nil;
    void *ugm = NULL;
    if (mgrName.length > 0) {
        NSArray *nss = [gm[@"namespaces"] isKindOfClass:[NSArray class]] ? gm[@"namespaces"] : @[@""];
        for (NSString *ns in nss) {
            if (![ns isKindOfClass:[NSString class]]) continue;
            ugm = XYZFindClass(ns.UTF8String, mgrName.UTF8String, NULL);
            if (ugm) break;
        }
    }
    if (ugm) {
        [out appendFormat:@"\n== %@ (save-like) ==\n", mgrName];
        void *iter = NULL;
        int scanned = 0;
        while (scanned < 400 && printed < 300) {
            void *method = p_class_get_methods ? p_class_get_methods(ugm, &iter) : NULL;
            if (!method) break;
            const char *mname = p_method_get_name ? p_method_get_name(method) : NULL;
            NSString *methodName = mname ? @(mname) : @"?";
            if (XYZNameHas(methodName.lowercaseString, methodKeys)) {
                [out appendFormat:@"%@ :: %@ %@\n", mgrName, methodName, XYZParamList(method)];
                printed++;
            }
            scanned++;
        }
    }

    [out appendFormat:@"\nsave-scan: classes=%d methods=%d%s\n",
        matchedClasses, printed,
        (matchedClasses >= 40 || printed >= 300) ? @" (truncated)" : @""];
}

#pragma mark -

@implementation IL2CPPBridge

+ (BOOL)isAvailable {
    XYZLoadIL2CPP();
    XYZAttachThread();
    return p_domain_get && p_domain_get_assemblies && p_assembly_get_image &&
           p_class_from_name && p_class_get_method_from_name && p_runtime_invoke;
}

+ (void *)findClass:(const char *)name imageName:(NSString * _Nullable * _Nullable)outImage {
    if (![self isAvailable] || !name || !name[0]) return NULL;
    NSDictionary *gm = XYZGrantMeta();
    NSArray *nss = [gm[@"namespaces"] isKindOfClass:[NSArray class]] ? gm[@"namespaces"] : @[@"", @"Game", @"UnityEngine"];
    for (NSString *ns in nss) {
        if (![ns isKindOfClass:[NSString class]]) continue;
        void *klass = XYZFindClass(ns.UTF8String, name, outImage);
        if (klass) return klass;
    }
    return NULL;
}

+ (NSString *)diagnostics {
    if (![self isAvailable]) {
        return @"IL2CPP symbols not found. Is UnityFramework loaded?";
    }
    NSDictionary *gm = XYZGrantMeta();
    NSString *mgrName = [gm[@"mgr_class"] isKindOfClass:[NSString class]] ? gm[@"mgr_class"] : nil;
    NSString *addName = [gm[@"add_method"] isKindOfClass:[NSString class]] ? gm[@"add_method"] : nil;
    if (mgrName.length == 0 || addName.length == 0) {
        return OXS_E_CFG_MISS();
    }

    NSMutableString *out = [NSMutableString string];
    void *domain = p_domain_get ? p_domain_get() : NULL;
    size_t count = 0;
    void **assemblies = (domain && p_domain_get_assemblies) ? p_domain_get_assemblies(domain, &count) : NULL;
    [out appendFormat:@"assemblies: %zu\n", count];

    NSString *imageName = nil;
    void *klass = [self findClass:mgrName.UTF8String imageName:&imageName];
    if (!klass) {
        [out appendFormat:@"%@: NOT FOUND（可能还没进入游戏主界面，或热更程序集未加载）\n", mgrName];
        for (size_t i = 0; i < count && i < 16; i++) {
            void *image = p_assembly_get_image ? p_assembly_get_image(assemblies[i]) : NULL;
            const char *img = (image && p_image_get_name) ? p_image_get_name(image) : "?";
            [out appendFormat:@"  image[%zu]=%s\n", i, img ? img : "?"];
        }
        return out;
    }

    [out appendFormat:@"%@: FOUND (image=%@)\n", mgrName, imageName ?: @"?"];
    NSString *how = nil;
    void *instance = XYZResolveInstance(klass, &how);
    [out appendFormat:@"instance: %p (%@)\n", instance, how ?: @"?"];

    // Methods (capped) with full parameter/return types.
    [out appendString:@"\n--- methods ---\n"];
    void *iter = NULL;
    int shown = 0;
    while (shown < 400) {
        void *method = p_class_get_methods ? p_class_get_methods(klass, &iter) : NULL;
        if (!method) break;
        const char *name = p_method_get_name ? p_method_get_name(method) : "?";
        uint32_t flags = XYZMethodFlags(method);
        [out appendFormat:@"%s%s flags=0x%x %@\n",
            name ? name : "?",
            (flags & 0x0010u) ? " [static]" : "",
            flags,
            XYZParamList(method)];
        shown++;
    }

    // Static fields (singleton candidates and useful state).
    if (p_class_get_fields) {
        [out appendString:@"\n--- static fields ---\n"];
        void *fiter = NULL;
        int fshown = 0;
        while (fshown < 200) {
            void *field = p_class_get_fields(klass, &fiter);
            if (!field) break;
            if (XYZFieldIsStatic(field)) {
                const char *fname = p_field_get_name ? p_field_get_name(field) : "?";
                void *ftype = p_field_get_type ? p_field_get_type(field) : NULL;
                [out appendFormat:@"%s : %@\n", fname ? fname : "?", XYZTypeName(ftype)];
            }
            fshown++;
        }
    }

    // Properties.
    if (p_class_get_properties) {
        [out appendString:@"\n--- properties ---\n"];
        void *piter = NULL;
        int pshown = 0;
        while (pshown < 200) {
            void *prop = p_class_get_properties(klass, &piter);
            if (!prop) break;
            const char *pname = p_property_get_name ? p_property_get_name(prop) : "?";
            [out appendFormat:@"%s\n", pname ? pname : "?"];
            pshown++;
        }
    }

    [out appendString:@"\n--- grant candidates ---\n"];
    NSArray *cands = [gm[@"diag_candidates"] isKindOfClass:[NSArray class]] ? gm[@"diag_candidates"] : @[];
    for (NSString *cname in cands) {
        if (![cname isKindOfClass:[NSString class]] || cname.length == 0) continue;
        for (int argc = 0; argc <= 8; argc++) {
            void *method = p_class_get_method_from_name
                ? p_class_get_method_from_name(klass, cname.UTF8String, argc) : NULL;
            if (!method) continue;
            uint32_t flags = XYZMethodFlags(method);
            [out appendFormat:@"%@/%d%s flags=0x%x %@\n",
                cname, argc,
                (flags & 0x0010u) ? " [static]" : " [instance]",
                flags,
                XYZParamList(method)];
        }
    }

    [out appendString:@"\n--- OUTPUTTYPE values ---\n"];
    void *grant6 = p_class_get_method_from_name
        ? p_class_get_method_from_name(klass, addName.UTF8String, 6) : NULL;
    if (grant6 && p_method_get_param) {
        NSArray<NSDictionary *> *fields = XYZEnumFields(p_method_get_param(grant6, 2));
        if (fields.count == 0) {
            [out appendString:@"(enum values unavailable)\n"];
        } else {
            for (NSDictionary *f in fields) {
                [out appendFormat:@"%@ = %@\n", f[@"name"], f[@"value"]];
            }
        }
    } else {
        [out appendString:@"primary grant/6 not found\n"];
    }
    [out appendFormat:@"System.Random: %@\n", XYZFindClass("System", "Random", NULL) ? @"FOUND" : @"NOT FOUND"];

    [out appendString:@"\n--- save API scan ---\n"];
    XYZAppendSaveScan(out);

    return out;
}

+ (BOOL)grantItemID:(int)itemID
             amount:(int)amount
            quality:(int)quality
         outputType:(int)outputType
              error:(NSError **)error {
    uint32_t nonce = arc4random() ^ 0x4F2A1189u;
    uint32_t n2 = (nonce * 2246822519u) ^ 0x7B19C305u;
    uint32_t g = _ox_sec_grant_token(itemID, nonce) ^ nonce;
    uint32_t s = _ox_sec_text_seal_token(n2) ^ n2;
    if (((g ^ OX_GATE_PASS_MAGIC) | (s ^ OX_SEAL_PASS_MAGIC) | _ox_op_zero(nonce)) != 0u) {
        if (error) *error = XYZError(OXS_E_AUTH_FAIL());
        return NO;
    }
    NSDictionary *gm = XYZGrantMeta();
    NSString *mgrName = [gm[@"mgr_class"] isKindOfClass:[NSString class]] ? gm[@"mgr_class"] : nil;
    NSString *addName = [gm[@"add_method"] isKindOfClass:[NSString class]] ? gm[@"add_method"] : nil;
    if (mgrName.length == 0 || addName.length == 0) {
        XYZConfigVault *vault = [XYZConfigVault shared];
        [vault ensureFreshIfNeeded];
        if (error) *error = XYZError(vault.state == XYZConfigVaultStateLoading ? OXS_E_CFG_LOAD() : OXS_E_CFG_MISS());
        return NO;
    }
    if (![self isAvailable]) {
        if (error) *error = XYZError(@"IL2CPP 未就绪（UnityFramework 未加载？）");
        return NO;
    }
    void *klass = [self findClass:mgrName.UTF8String imageName:NULL];
    if (!klass) {
        if (error) *error = XYZError(@"找不到游戏主管理器（请进入游戏主界面后再试；可先运行诊断）");
        return NO;
    }

    void *method = NULL;
    int usedArgc = 0;
    BOOL structured = NO;
    if (p_class_get_method_from_name) {
        NSArray *argcs = [gm[@"add_argcs"] isKindOfClass:[NSArray class]] ? gm[@"add_argcs"] : @[];
        for (NSNumber *ac in argcs) {
            int c = ac.intValue;
            method = p_class_get_method_from_name(klass, addName.UTF8String, c);
            if (method) {
                usedArgc = c;
                structured = YES;
                break;
            }
        }
    }

    if (!method && p_class_get_method_from_name) {
        NSArray *fallbacks = [gm[@"fallback_methods"] isKindOfClass:[NSArray class]] ? gm[@"fallback_methods"] : @[];
        for (id entry in fallbacks) {
            if (![entry isKindOfClass:[NSArray class]]) continue;
            NSArray *pair = (NSArray *)entry;
            if (pair.count < 2 || ![pair[0] isKindOfClass:[NSString class]]) continue;
            int c = [pair[1] intValue];
            method = p_class_get_method_from_name(klass, [pair[0] UTF8String], c);
            if (method) { usedArgc = c; break; }
        }
    }
    if (!method) {
        if (error) *error = XYZError(@"找不到物品发放目标方法（请先运行诊断）");
        return NO;
    }

    uint32_t flags = XYZMethodFlags(method);
    BOOL isStatic = (flags & 0x0010u) != 0;
    void *instance = NULL;
    NSString *instanceHow = nil;
    if (!isStatic) {
        instance = XYZResolveInstance(klass, &instanceHow);
        if (!instance) {
            if (error) *error = XYZError([NSString stringWithFormat:
                @"取得主管理器实例失败（%@）。请确认已进入游戏主界面后再试。", instanceHow ?: @"未知原因"]);
            return NO;
        }
    }

    // Pin the manager immediately: creating System.Random below allocates managed
    // memory, and an unrooted instance can be collected by the GC before invoke.
    uint32_t instanceHandle = 0;
    if (instance && p_gchandle_new && p_gchandle_get_target) {
        instanceHandle = p_gchandle_new(instance, 0);
        if (instanceHandle) {
            void *target = p_gchandle_get_target(instanceHandle);
            if (target) instance = target;
        }
    }

    int32_t ints[8] = { 0 };
    float floats[8] = { 0 };
    uint8_t bools[8] = { 0 };
    void *refs[8] = { NULL };
    void *params[9] = { NULL };

    if (structured) {
        NSString *typeDetail = nil;
        void *typeParam = p_method_get_param ? p_method_get_param(method, 2) : NULL;
        int32_t outputTypeValue = XYZChooseEnumValue(typeParam, outputType, &typeDetail);

        void *rng = XYZNewRandom();
        if (!rng) {
            if (instanceHandle && p_gchandle_free) p_gchandle_free(instanceHandle);
            if (error) *error = XYZError(@"创建随机数实例失败，无法发放物品");
            return NO;
        }

        // Pin the Random immediately; params below reference this slot.
        uint32_t rngHandle = 0;
        void *rngRef = rng;
        if (p_gchandle_new && p_gchandle_get_target) {
            rngHandle = p_gchandle_new(rng, 0);
            if (rngHandle) {
                void *target = p_gchandle_get_target(rngHandle);
                if (target) rngRef = target;
            }
        }

        int32_t itemValue = itemID;
        int32_t amountValue = amount;
        int32_t qualityValue = quality;
        uint8_t checkEqu = 0;              // false: don't block duplicate equipment
        uint8_t enforceUniqueBag = 0;      // only used by the 7-arg overload

        params[0] = &itemValue;
        params[1] = &amountValue;
        params[2] = &outputTypeValue;
        params[3] = &qualityValue;
        params[4] = &checkEqu;
        // Reference-type arguments are passed as the object pointer itself,
        // not a pointer to the pointer. Passing &rngRef makes the runtime treat
        // a stack address as the Random object; equipment creation then hangs.
        params[5] = rngRef;
        params[6] = &enforceUniqueBag;

        void *exc = NULL;
        void *result = p_runtime_invoke(method, instance, params, &exc);

        if (exc) {
            if (instanceHandle && p_gchandle_free) p_gchandle_free(instanceHandle);
            if (rngHandle && p_gchandle_free) p_gchandle_free(rngHandle);
            char buf[2048] = {0};
            if (p_format_exception) p_format_exception(exc, buf, sizeof(buf));
            if (error) *error = XYZError([NSString stringWithFormat:@"IL2CPP 异常: %s", buf]);
            return NO;
        }

        // Pin the returned List while we read Count, then release every handle.
        uint32_t resultHandle = 0;
        if (result && p_gchandle_new && p_gchandle_get_target) {
            resultHandle = p_gchandle_new(result, 0);
            if (resultHandle) {
                void *target = p_gchandle_get_target(resultHandle);
                if (target) result = target;
            }
        }
        int32_t count = XYZListCount(result);
        if (resultHandle && p_gchandle_free) p_gchandle_free(resultHandle);
        if (instanceHandle && p_gchandle_free) p_gchandle_free(instanceHandle);
        if (rngHandle && p_gchandle_free) p_gchandle_free(rngHandle);

        sLastGrantSummary = count >= 0
            ? [NSString stringWithFormat:@"grant/%d 已调用，type=%d（%@），返回 %d 个物品",
                                         usedArgc, outputTypeValue, typeDetail ?: @"?", count]
            : [NSString stringWithFormat:@"grant/%d 已调用，type=%d（%@）",
                                         usedArgc, outputTypeValue, typeDetail ?: @"?"];
        if (error) *error = nil;
        return YES;
    }

    for (int i = 0; i < usedArgc && i < 8; i++) {
        void *type = p_method_get_param ? p_method_get_param(method, (uint32_t)i) : NULL;
        NSString *typeName = XYZTypeName(type);

        int32_t intValue = (i == 0) ? itemID : (i == 1) ? amount : (i == 2) ? quality : outputType;
        if ([typeName containsString:@"Single"] || [typeName containsString:@"Float"]) {
            floats[i] = (float)intValue;
            params[i] = &floats[i];
        } else if ([typeName containsString:@"Boolean"] || [typeName containsString:@"Bool"]) {
            bools[i] = intValue != 0;
            params[i] = &bools[i];
        } else if ([typeName containsString:@"String"]) {
            refs[i] = p_string_new ? p_string_new("1") : NULL;
            params[i] = refs[i];
        } else if ([typeName containsString:@"Int"] || [typeName containsString:@"Long"] ||
                   [typeName containsString:@"Enum"] || typeName.length == 0 || [typeName isEqualToString:@"?"]) {
            ints[i] = intValue;
            params[i] = &ints[i];
        } else {
            // Reference type: pass the object pointer itself (may be NULL).
            params[i] = refs[i];
        }
    }

    void *exc = NULL;
    void *result = p_runtime_invoke(method, instance, params, &exc);

    if (exc) {
        if (instanceHandle && p_gchandle_free) p_gchandle_free(instanceHandle);
        char buf[2048] = {0};
        if (p_format_exception) p_format_exception(exc, buf, sizeof(buf));
        if (error) *error = XYZError([NSString stringWithFormat:@"IL2CPP 异常: %s", buf]);
        return NO;
    }

    uint32_t resultHandle = 0;
    if (result && p_gchandle_new && p_gchandle_get_target) {
        resultHandle = p_gchandle_new(result, 0);
        if (resultHandle) {
            void *target = p_gchandle_get_target(resultHandle);
            if (target) result = target;
        }
    }
    int32_t count = XYZListCount(result);
    if (resultHandle && p_gchandle_free) p_gchandle_free(resultHandle);
    if (instanceHandle && p_gchandle_free) p_gchandle_free(instanceHandle);
    sLastGrantSummary = count >= 0
        ? [NSString stringWithFormat:@"grant/%d 已调用，返回 %d 个物品", usedArgc, count]
        : [NSString stringWithFormat:@"grant/%d 已调用", usedArgc];

    if (error) {
        *error = nil;
    }
    return YES;
}

+ (void)grantItemID:(int)itemID
             amount:(int)amount
            quality:(int)quality
         outputType:(int)outputType
         completion:(void (^)(BOOL, NSError *))completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSError *error = nil;
        BOOL ok = [self grantItemID:itemID
                             amount:amount
                            quality:quality
                         outputType:outputType
                              error:&error];
        if (completion) completion(ok, error);
    });
}

+ (NSString *)lastGrantSummary {
    return sLastGrantSummary ?: @"方法已执行";
}

@end

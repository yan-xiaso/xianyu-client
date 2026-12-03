#import "IL2CPPBridge.h"
#import <dlfcn.h>
#import <stdint.h>

static NSString *const kIL2CPPErrorDomain = @"IL2CPPError";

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
static void *(*p_type_get_object)(void *) = NULL;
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
static void *(*p_object_new)(void *) = NULL;
static void *(*p_string_new)(const char *) = NULL;
static void *(*p_thread_attach)(void *) = NULL;
static uint32_t (*p_gchandle_new)(void *, int) = NULL;
static void *(*p_gchandle_get_target)(uint32_t) = NULL;
static void (*p_gchandle_free)(uint32_t) = NULL;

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
        XYZ_BIND(p_type_get_object, "il2cpp_type_get_object");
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
        XYZ_BIND(p_object_new, "il2cpp_object_new");
        XYZ_BIND(p_string_new, "il2cpp_string_new");
        XYZ_BIND(p_thread_attach, "il2cpp_thread_attach");
        XYZ_BIND(p_gchandle_new, "il2cpp_gchandle_new");
        XYZ_BIND(p_gchandle_get_target, "il2cpp_gchandle_get_target");
        XYZ_BIND(p_gchandle_free, "il2cpp_gchandle_free");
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

// The original mod obtained the manager via UnityEngine.Object.FindObjectOfType.
// UIGameManager is a MonoBehaviour, so its AddAllData is an instance method.
static void *XYZResolveInstance(void *klass, NSString **outHow) {
    if (!klass) return NULL;

    // 1. Static singleton field on the class itself.
    static const char *fieldNames[] = {
        "Instance", "instance", "_instance", "m_Instance", "s_Instance",
        "Singleton", "singleton", "_singleton", "s_Singleton",
        "Current", "_current", "s_current", "Main", "_main",
    };
    if (p_class_from_name && p_field_get_name && p_field_static_get_value) {
        for (size_t i = 0; i < sizeof(fieldNames) / sizeof(fieldNames[0]); i++) {
            if (!p_class_get_method_from_name) continue;
            void *field = XYZClassGetField(klass, fieldNames[i]);
            if (!field || !XYZFieldIsStatic(field)) continue;
            void *value = NULL;
            p_field_static_get_value(field, &value);
            if (XYZLooksLikePointer(value)) {
                if (outHow) *outHow = [NSString stringWithFormat:@"静态字段 %s", fieldNames[i]];
                return value;
            }
        }
    }

    // 2. Static property getter, e.g. get_Instance.
    static const char *getterNames[] = {
        "get_Instance", "get_instance", "get_Current", "get_current",
        "get_Singleton", "get_singleton", "get_Main",
    };
    if (p_class_get_method_from_name && p_runtime_invoke) {
        for (size_t i = 0; i < sizeof(getterNames) / sizeof(getterNames[0]); i++) {
            void *getter = p_class_get_method_from_name(klass, getterNames[i], 0);
            if (!getter || !XYZMethodIsStatic(getter)) continue;
            void *exc = NULL;
            void *value = p_runtime_invoke(getter, NULL, NULL, &exc);
            if (!exc && XYZLooksLikePointer(value)) {
                if (outHow) *outHow = [NSString stringWithFormat:@"静态属性 %s", getterNames[i]];
                return value;
            }
        }
    }

    // 3. UnityEngine.Object.FindObjectOfType(typeof(UIGameManager)) / FindObjectsOfType.
    if (p_class_get_type && p_type_get_object && p_runtime_invoke) {
        void *objectClass = XYZFindClass("UnityEngine", "Object", NULL);
        if (objectClass) {
            void *typeObj = p_type_get_object(p_class_get_type(klass));
            if (typeObj) {
                static const char *finders[] = { "FindObjectOfType", "FindFirstObjectByType", "FindAnyObjectByType" };
                for (size_t i = 0; i < sizeof(finders) / sizeof(finders[0]); i++) {
                    void *finder = p_class_get_method_from_name
                        ? p_class_get_method_from_name(objectClass, finders[i], 1) : NULL;
                    if (!finder || !XYZMethodIsStatic(finder)) continue;
                    void *params[1] = { typeObj };
                    void *exc = NULL;
                    void *value = p_runtime_invoke(finder, NULL, params, &exc);
                    if (!exc && XYZLooksLikePointer(value)) {
                        if (outHow) *outHow = [NSString stringWithFormat:@"UnityEngine.Object.%s(typeof(%s))", finders[i], "UIGameManager"];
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
                            *outHow = [NSString stringWithFormat:@"UnityEngine.Object.%s(typeof(UIGameManager))[0]",
                                       arrayFinders[i].name];
                        }
                        return value;
                    }
                }
            }
        }
    }

    if (outHow) *outHow = @"未找到实例";
    return NULL;
}

// Small helper kept out of the class to avoid exposing it in the header.
void *XYZClassGetField(void *klass, const char *name) {
    static void *(*fieldFromName)(void *, const char *) = NULL;
    if (!fieldFromName) fieldFromName = (void *)XYZFindSymbol("il2cpp_class_get_field_from_name");
    if (!fieldFromName || !klass || !name) return NULL;
    return fieldFromName(klass, name);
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
    if (![self isAvailable]) return NULL;
    void *klass = XYZFindClass("", name, outImage);
    if (!klass) klass = XYZFindClass("Game", name, outImage);
    if (!klass) klass = XYZFindClass("UnityEngine", name, outImage);
    return klass;
}

+ (NSString *)diagnostics {
    if (![self isAvailable]) {
        return @"IL2CPP symbols not found. Is UnityFramework loaded?";
    }

    NSMutableString *out = [NSMutableString string];
    void *domain = p_domain_get ? p_domain_get() : NULL;
    size_t count = 0;
    void **assemblies = (domain && p_domain_get_assemblies) ? p_domain_get_assemblies(domain, &count) : NULL;
    [out appendFormat:@"assemblies: %zu\n", count];

    NSString *imageName = nil;
    void *klass = [self findClass:"UIGameManager" imageName:&imageName];
    if (!klass) {
        [out appendString:@"UIGameManager: NOT FOUND（可能还没进入游戏主界面，或热更程序集未加载）\n"];
        for (size_t i = 0; i < count && i < 16; i++) {
            void *image = p_assembly_get_image ? p_assembly_get_image(assemblies[i]) : NULL;
            const char *img = (image && p_image_get_name) ? p_image_get_name(image) : "?";
            [out appendFormat:@"  image[%zu]=%s\n", i, img ? img : "?"];
        }
        return out;
    }

    [out appendFormat:@"UIGameManager: FOUND (image=%@)\n", imageName ?: @"?"];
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

    [out appendString:@"\n--- AddAllData candidates ---\n"];
    static const char *names[] = { "AddAllData", "AddData", "GrantItem", "AddItem", "AddProp" };
    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
        for (int argc = 0; argc <= 8; argc++) {
            void *method = p_class_get_method_from_name
                ? p_class_get_method_from_name(klass, names[i], argc) : NULL;
            if (!method) continue;
            uint32_t flags = XYZMethodFlags(method);
            [out appendFormat:@"%s/%d%s flags=0x%x %@\n",
                names[i], argc,
                (flags & 0x0010u) ? " [static]" : " [instance]",
                flags,
                XYZParamList(method)];
        }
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
        if (error) *error = XYZError(@"找不到 UIGameManager（请进入游戏主界面后再试；可先运行诊断）");
        return NO;
    }

    // Prefer the known 4-argument signature, then try nearby names/arities.
    static const struct { const char *name; int argc; } candidates[] = {
        { "AddAllData", 4 }, { "AddAllData", 3 }, { "AddAllData", 5 }, { "AddAllData", 2 },
        { "AddData", 4 }, { "AddData", 3 }, { "AddData", 5 },
        { "GrantItem", 5 }, { "AddItem", 2 }, { "AddProp", 3 },
    };
    void *method = NULL;
    int usedArgc = 0;
    const char *usedName = NULL;
    for (size_t i = 0; i < sizeof(candidates) / sizeof(candidates[0]) && !method; i++) {
        method = p_class_get_method_from_name(klass, candidates[i].name, candidates[i].argc);
        if (method) {
            usedArgc = candidates[i].argc;
            usedName = candidates[i].name;
        }
    }
    if (!method) {
        if (error) *error = XYZError(@"找不到 AddAllData/AddData（请点诊断，把方法表发我）");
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
                @"取得 UIGameManager 实例失败（%@）。请确认已进入游戏主界面后再试。", instanceHow ?: @"未知原因"]);
            return NO;
        }
    }

    int32_t ints[8] = { 0 };
    float floats[8] = { 0 };
    uint8_t bools[8] = { 0 };
    void *refs[8] = { NULL };
    void *params[9] = { NULL };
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
            params[i] = &refs[i];
        } else if ([typeName containsString:@"Int"] || [typeName containsString:@"Long"] ||
                   [typeName containsString:@"Enum"] || typeName.length == 0 || [typeName isEqualToString:@"?"]) {
            ints[i] = intValue;
            params[i] = &ints[i];
        } else {
            // Unknown reference/struct type: pass NULL rather than garbage.
            params[i] = &refs[i];
        }
    }

    // Keep the manager alive across the invoke; Unity may GC between calls.
    uint32_t handle = 0;
    if (instance && p_gchandle_new && p_gchandle_get_target) {
        handle = p_gchandle_new(instance, 0);
        if (handle) {
            void *target = p_gchandle_get_target(handle);
            if (target) instance = target;
        }
    }

    void *exc = NULL;
    p_runtime_invoke(method, instance, params, &exc);
    if (handle && p_gchandle_free) p_gchandle_free(handle);
    (void)usedName;

    if (exc) {
        char buf[2048] = {0};
        if (p_format_exception) p_format_exception(exc, buf, sizeof(buf));
        if (error) *error = XYZError([NSString stringWithFormat:@"IL2CPP 异常: %s", buf]);
        return NO;
    }

    if (error) {
        *error = nil;
    }
    return YES;
}

@end

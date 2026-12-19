#import "XYZI2.h"
#import <dlfcn.h>
#import <string.h>
#import <fcntl.h>
#import <unistd.h>
#import <stdarg.h>
#import <stdio.h>
#import <math.h>

// ---- IL2CPP runtime symbols ----
typedef void Il2CppDomain;
typedef void Il2CppAssembly;
typedef void Il2CppImage;
typedef void Il2CppClass;
typedef void Il2CppType;
typedef void MethodInfo;
typedef void FieldInfo;
typedef void Il2CppObject;
typedef void Il2CppString;
typedef void Il2CppArray;

static void *(*p_domain_get)(void);
static void **(*p_domain_get_assemblies)(void *, size_t *);
static void *(*p_assembly_get_image)(void *);
static void *(*p_class_from_name)(void *, const char *, const char *);
static void *(*p_class_get_field_from_name)(void *, const char *);
static void *(*p_class_get_method_from_name)(void *, const char *, int);
static void *(*p_class_get_methods)(void *, void **);
static const char *(*p_method_get_name)(void *);
static uint32_t (*p_method_get_flags)(void *, uint32_t *);
static uint32_t (*p_method_get_param_count)(void *);
static void *(*p_method_get_param)(void *, uint32_t);
static const char *(*p_method_get_param_name)(void *, uint32_t);
static void *(*p_method_get_return_type)(void *);
static void *(*p_class_from_type)(void *);
static void *(*p_class_get_type)(void *);
static void *(*p_type_get_object)(void *);
static const char *(*p_type_get_name)(void *);
static void (*p_runtime_class_init)(void *);
static void *(*p_runtime_invoke)(void *, void *, void **, void **);
static const char *(*p_image_get_name)(void *);
static void *(*p_class_get_fields)(void *, void **);
static const char *(*p_field_get_name)(void *);
static void *(*p_field_get_type)(void *);
static uint32_t (*p_field_get_flags)(void *);
static void *(*p_field_get_value_object)(void *, void *);
static void (*p_field_set_value)(void *, void *, void *);
static void (*p_field_get_value)(void *, void *, void *);
static void (*p_field_static_get_value)(void *, void *);
static void (*p_field_static_set_value)(void *, void *);
static void *(*p_object_new)(void *);
static void *(*p_object_get_class)(void *);
static void *(*p_object_unbox)(void *);
static void *(*p_value_box)(void *, void *);
static void *(*p_string_new)(const char *);
static uint32_t (*p_string_length)(void *);
static uint16_t *(*p_string_chars)(void *);
static uint32_t (*p_gchandle_new)(void *, int);
static void *(*p_gchandle_get_target)(uint32_t);
static void (*p_gchandle_free)(uint32_t);
static uint32_t (*p_array_length)(void *);
static void (*p_format_exception)(void *, char *, int);
static int (*p_class_is_valuetype)(void *);
static int (*p_class_is_enum)(void *);
static const char *(*p_class_get_name)(void *);
static uint32_t (*p_thread_attach)(void *);
static size_t (*p_image_get_class_count)(void *);
static void *(*p_image_get_class)(void *, size_t);
static uint32_t (*p_class_value_size)(void *, uint32_t *);
static uint32_t (*p_class_instance_size)(void *);
static size_t (*p_field_get_offset)(void *);
static const char *(*p_class_get_namespace)(void *);
static void *(*p_class_get_image)(void *);
static int (*p_class_is_assignable_from)(void *, void *);

static void XYZI2Bind(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        p_domain_get = dlsym(RTLD_DEFAULT, "il2cpp_domain_get");
        p_domain_get_assemblies = dlsym(RTLD_DEFAULT, "il2cpp_domain_get_assemblies");
        p_assembly_get_image = dlsym(RTLD_DEFAULT, "il2cpp_assembly_get_image");
        p_class_from_name = dlsym(RTLD_DEFAULT, "il2cpp_class_from_name");
        p_class_get_field_from_name = dlsym(RTLD_DEFAULT, "il2cpp_class_get_field_from_name");
        p_class_get_method_from_name = dlsym(RTLD_DEFAULT, "il2cpp_class_get_method_from_name");
        p_class_get_methods = dlsym(RTLD_DEFAULT, "il2cpp_class_get_methods");
        p_method_get_name = dlsym(RTLD_DEFAULT, "il2cpp_method_get_name");
        p_method_get_flags = dlsym(RTLD_DEFAULT, "il2cpp_method_get_flags");
        p_method_get_param_count = dlsym(RTLD_DEFAULT, "il2cpp_method_get_param_count");
        p_method_get_param = dlsym(RTLD_DEFAULT, "il2cpp_method_get_param");
        p_method_get_param_name = dlsym(RTLD_DEFAULT, "il2cpp_method_get_param_name");
        p_method_get_return_type = dlsym(RTLD_DEFAULT, "il2cpp_method_get_return_type");
        p_class_from_type = dlsym(RTLD_DEFAULT, "il2cpp_class_from_type");
        p_class_get_type = dlsym(RTLD_DEFAULT, "il2cpp_class_get_type");
        p_type_get_object = dlsym(RTLD_DEFAULT, "il2cpp_type_get_object");
        p_type_get_name = dlsym(RTLD_DEFAULT, "il2cpp_type_get_name");
        p_runtime_class_init = dlsym(RTLD_DEFAULT, "il2cpp_runtime_class_init");
        p_runtime_invoke = dlsym(RTLD_DEFAULT, "il2cpp_runtime_invoke");
        p_image_get_name = dlsym(RTLD_DEFAULT, "il2cpp_image_get_name");
        p_class_get_fields = dlsym(RTLD_DEFAULT, "il2cpp_class_get_fields");
        p_field_get_name = dlsym(RTLD_DEFAULT, "il2cpp_field_get_name");
        p_field_get_type = dlsym(RTLD_DEFAULT, "il2cpp_field_get_type");
        p_field_get_flags = dlsym(RTLD_DEFAULT, "il2cpp_field_get_flags");
        p_field_get_value_object = dlsym(RTLD_DEFAULT, "il2cpp_field_get_value_object");
        p_field_set_value = dlsym(RTLD_DEFAULT, "il2cpp_field_set_value");
        p_field_get_value = dlsym(RTLD_DEFAULT, "il2cpp_field_get_value");
        p_field_static_get_value = dlsym(RTLD_DEFAULT, "il2cpp_field_static_get_value");
        p_field_static_set_value = dlsym(RTLD_DEFAULT, "il2cpp_field_static_set_value");
        p_object_new = dlsym(RTLD_DEFAULT, "il2cpp_object_new");
        p_object_get_class = dlsym(RTLD_DEFAULT, "il2cpp_object_get_class");
        p_object_unbox = dlsym(RTLD_DEFAULT, "il2cpp_object_unbox");
        p_value_box = dlsym(RTLD_DEFAULT, "il2cpp_value_box");
        p_string_new = dlsym(RTLD_DEFAULT, "il2cpp_string_new");
        p_string_length = dlsym(RTLD_DEFAULT, "il2cpp_string_length");
        p_string_chars = dlsym(RTLD_DEFAULT, "il2cpp_string_chars");
        p_gchandle_new = dlsym(RTLD_DEFAULT, "il2cpp_gchandle_new");
        p_gchandle_get_target = dlsym(RTLD_DEFAULT, "il2cpp_gchandle_get_target");
        p_gchandle_free = dlsym(RTLD_DEFAULT, "il2cpp_gchandle_free");
        p_array_length = dlsym(RTLD_DEFAULT, "il2cpp_array_length");
        p_format_exception = dlsym(RTLD_DEFAULT, "il2cpp_format_exception");
        p_class_is_valuetype = dlsym(RTLD_DEFAULT, "il2cpp_class_is_valuetype");
        p_class_is_enum = dlsym(RTLD_DEFAULT, "il2cpp_class_is_enum");
        p_class_get_name = dlsym(RTLD_DEFAULT, "il2cpp_class_get_name");
        p_thread_attach = dlsym(RTLD_DEFAULT, "il2cpp_thread_attach");
        p_image_get_class_count = dlsym(RTLD_DEFAULT, "il2cpp_image_get_class_count");
        p_image_get_class = dlsym(RTLD_DEFAULT, "il2cpp_image_get_class");
        p_class_value_size = dlsym(RTLD_DEFAULT, "il2cpp_class_value_size");
        p_class_instance_size = dlsym(RTLD_DEFAULT, "il2cpp_class_instance_size");
        p_field_get_offset = dlsym(RTLD_DEFAULT, "il2cpp_field_get_offset");
        p_class_get_namespace = dlsym(RTLD_DEFAULT, "il2cpp_class_get_namespace");
        p_class_get_image = dlsym(RTLD_DEFAULT, "il2cpp_class_get_image");
        p_class_is_assignable_from = dlsym(RTLD_DEFAULT, "il2cpp_class_is_assignable_from");
    });
}

#pragma mark - Step trace

NSString *XYZTraceFilePath(void) {
    static NSString *path;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray<NSString *> *dirs =
            NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        NSString *dir = dirs.firstObject ?: NSTemporaryDirectory();
        path = [dir stringByAppendingPathComponent:@"ox_adv.log"];
    });
    return path;
}

static void XYZTraceWriteRaw(const char *utf8, size_t len) {
    int fd = open(XYZTraceFilePath().fileSystemRepresentation,
                  O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd < 0) return;
    ssize_t w = write(fd, utf8, len);
    (void)w;
    fsync(fd);
    close(fd);
}

void XYZTraceC(const char *fmt, ...) {
    static double t0;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t0 = CFAbsoluteTimeGetCurrent(); });

    char line[512];
    int n = snprintf(line, sizeof(line), "[%8.3f] ", CFAbsoluteTimeGetCurrent() - t0);
    if (n < 0) return;
    size_t used = (size_t)n < sizeof(line) ? (size_t)n : sizeof(line) - 1;

    va_list ap;
    va_start(ap, fmt);
    int m = vsnprintf(line + used, sizeof(line) - used - 2, fmt, ap);
    va_end(ap);
    if (m > 0) {
        used += (size_t)m < (sizeof(line) - used - 2) ? (size_t)m : (sizeof(line) - used - 2);
    }
    line[used++] = '\n';
    XYZTraceWriteRaw(line, used);
}

void XYZTrace(NSString *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);

    static double t0;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t0 = CFAbsoluteTimeGetCurrent(); });

    NSString *line = [NSString stringWithFormat:@"[%8.3f] %@\n",
                                                CFAbsoluteTimeGetCurrent() - t0, msg];
    const char *utf8 = line.UTF8String;
    if (!utf8) return;

    // open/write/fsync every line: when the game freezes, whatever was written
    // before the blocking call is already on disk.
    int fd = open(XYZTraceFilePath().fileSystemRepresentation,
                  O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd < 0) return;
    ssize_t wrote = write(fd, utf8, strlen(utf8));
    (void)wrote;
    fsync(fd);
    close(fd);
}

static void XYZI2Attach(void) {
    if (p_domain_get && p_thread_attach) {
        void *domain = p_domain_get();
        if (domain) p_thread_attach(domain);
    }
}

static NSString *XYZI2ClassName(void *klass) {
    if (!klass || !p_class_get_name) return @"?";
    const char *n = p_class_get_name(klass);
    return n ? @(n) : @"?";
}

static BOOL XYZI2IsValueType(void *klass) {
    return klass && p_class_is_valuetype && p_class_is_valuetype(klass);
}

static BOOL XYZI2MethodIsStatic(void *method) {
    if (!method || !p_method_get_flags) return NO;
    uint32_t inv = 0;
    return (p_method_get_flags(method, &inv) & 0x0010u) != 0;
}

static BOOL XYZI2FieldIsStatic(void *field) {
    if (!field || !p_field_get_flags) return NO;
    return (p_field_get_flags(field) & 0x0010u) != 0;
}

static BOOL XYZI2LooksLikePointer(void *p) {
    uintptr_t v = (uintptr_t)p;
    return v > 0x1000 && (v % 8) == 0;
}

static void *XYZI2ClassOfType(void *type) {
    if (!type || !p_class_from_type) return NULL;
    return p_class_from_type(type);
}

@interface XYZI2 ()
+ (void *)classInNamespace:(const char *)ns name:(const char *)name;
+ (void *)implicitOfClass:(void *)klass returning:(const char *)name;
+ (void *)implicitOfClass:(void *)klass returning:(const char *)name param:(const char *)paramName;
+ (int)methodCount:(void *)klass;
+ (BOOL)writeIntField:(void *)field obj:(void *)obj type:(void *)type value:(int32_t)value;
+ (BOOL)callStaticInt:(void *)klass name:(const char *)name argc:(int)argc
                    a:(int32_t)a b:(int32_t)b c:(int32_t)c out:(int32_t *)out;
+ (BOOL)callStaticEncryptFloat:(void *)klass value:(float)value key:(int32_t)key
                           out:(int32_t *)out reason:(NSString * _Nullable * _Nullable)reason;
+ (BOOL)callStaticDecryptInt:(void *)klass hidden:(int32_t)hidden key:(int32_t)key
                         out:(float *)out reason:(NSString * _Nullable * _Nullable)reason;
@end

#pragma mark - Public

@implementation XYZI2

+ (BOOL)ready {
    XYZI2Bind();
    XYZI2Attach();
    return p_domain_get && p_domain_get_assemblies && p_assembly_get_image &&
           p_class_from_name && p_class_get_method_from_name && p_runtime_invoke &&
           p_field_get_value_object && p_field_set_value;
}

+ (void *)classInNamespace:(const char *)ns name:(const char *)name {
    if (![self ready] || !ns || !name) return NULL;
    void *domain = p_domain_get();
    if (!domain) return NULL;
    size_t count = 0;
    void **assemblies = p_domain_get_assemblies(domain, &count);
    if (!assemblies) return NULL;
    for (size_t i = 0; i < count; i++) {
        void *image = p_assembly_get_image(assemblies[i]);
        if (!image) continue;
        void *klass = p_class_from_name(image, ns, name);
        if (klass) return klass;
    }
    return NULL;
}

+ (void *)classNamed:(const char *)name {
    if (![self ready] || !name) return NULL;
    // Positive-only cache: a class pointer is stable for the process lifetime.
    static NSMutableDictionary<NSString *, NSValue *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    NSString *key = [NSString stringWithUTF8String:name];
    if (key) {
        @synchronized (cache) {
            NSValue *hit = cache[key];
            if (hit) return hit.pointerValue;
        }
    }

    // Fast path: the namespaces this game is known to use.
    static const char *namespaces[] = { "", "Ultra", "Game", "AotemanLogic", "UnityEngine" };
    for (size_t n = 0; n < sizeof(namespaces) / sizeof(namespaces[0]); n++) {
        void *klass = [self classInNamespace:namespaces[n] name:name];
        if (klass) {
            if (key) { @synchronized (cache) { cache[key] = [NSValue valueWithPointer:klass]; } }
            return klass;
        }
    }
    // Slow path: scan every class in every image by short name.
    if (p_image_get_class_count && p_image_get_class && p_class_get_name) {
        void *domain = p_domain_get();
        if (!domain) return NULL;
        size_t count = 0;
        void **assemblies = p_domain_get_assemblies(domain, &count);
        if (!assemblies) return NULL;
        for (size_t i = 0; i < count; i++) {
            void *image = p_assembly_get_image(assemblies[i]);
            if (!image) continue;
            size_t classCount = p_image_get_class_count(image);
            for (size_t c = 0; c < classCount; c++) {
                void *klass = p_image_get_class(image, c);
                if (!klass) continue;
                const char *cn = p_class_get_name(klass);
                if (cn && strcmp(cn, name) == 0) {
                    if (key) { @synchronized (cache) { cache[key] = [NSValue valueWithPointer:klass]; } }
                    return klass;
                }
            }
        }
    }
    return NULL;
}

+ (void *)instanceOfClass:(void *)klass {
    if (!klass) return NULL;

    // 1) Live scene object via UnityEngine.Object.FindObjectOfType.
    if (p_class_get_type && p_type_get_object && p_runtime_invoke) {
        void *objectClass = [self classInNamespace:"UnityEngine" name:"Object"];
        if (objectClass) {
            void *typeObj = p_type_get_object(p_class_get_type(klass));
            if (typeObj) {
                static const char *finders[] = { "FindObjectOfType", "FindFirstObjectByType", "FindAnyObjectByType" };
                for (size_t i = 0; i < 3; i++) {
                    void *finder = p_class_get_method_from_name(objectClass, finders[i], 1);
                    if (!finder || !XYZI2MethodIsStatic(finder)) continue;
                    void *params[1] = { typeObj };
                    void *exc = NULL;
                    void *v = p_runtime_invoke(finder, NULL, params, &exc);
                    if (!exc && XYZI2LooksLikePointer(v)) return v;
                }
            }
        }
    }

    // 2) Static singleton field.
    static const char *fields[] = {
        "Instance", "instance", "_instance", "m_Instance", "s_Instance",
        "Singleton", "singleton", "_singleton", "Current", "_current", "Main",
    };
    for (size_t i = 0; i < sizeof(fields) / sizeof(fields[0]); i++) {
        void *f = p_class_get_field_from_name ? p_class_get_field_from_name(klass, fields[i]) : NULL;
        if (!f || !XYZI2FieldIsStatic(f)) continue;
        void *v = NULL;
        if (p_field_static_get_value) {
            p_field_static_get_value(f, &v);
            if (XYZI2LooksLikePointer(v)) return v;
        }
    }

    // 3) Static property getter.
    static const char *getters[] = {
        "get_Instance", "get_instance", "get_Current", "get_current", "get_Main", "get_Singleton",
    };
    for (size_t i = 0; i < sizeof(getters) / sizeof(getters[0]); i++) {
        void *m = p_class_get_method_from_name ? p_class_get_method_from_name(klass, getters[i], 0) : NULL;
        if (!m || !XYZI2MethodIsStatic(m)) continue;
        void *exc = NULL;
        void *v = p_runtime_invoke(m, NULL, NULL, &exc);
        if (!exc && XYZI2LooksLikePointer(v)) return v;
    }
    return NULL;
}

+ (NSString *)typeNameOfMemberNamed:(NSString *)name on:(void *)obj {
    if (!name || !obj || !p_object_get_class || !p_class_get_field_from_name ||
        !p_field_get_type || !p_type_get_name) return nil;
    void *klass = p_object_get_class(obj);
    if (!klass) return nil;
    void *field = p_class_get_field_from_name(klass, name.UTF8String);
    if (!field || XYZI2FieldIsStatic(field)) return nil;
    const char *tn = p_type_get_name(p_field_get_type(field));
    return tn ? [NSString stringWithUTF8String:tn] : nil;
}

+ (void *)getObjectMember:(void *)obj names:(NSArray<NSString *> *)names used:(NSString * _Nullable * _Nullable)used {
    if (!obj) return NULL;
    void *klass = p_object_get_class(obj);
    if (!klass) return NULL;

    for (NSString *name in names) {
        NSString *getterName = [@"get_" stringByAppendingString:name];
        void *getter = p_class_get_method_from_name(klass, getterName.UTF8String, 0);
        if (getter) {
            void *exc = NULL;
            void *v = p_runtime_invoke(getter, obj, NULL, &exc);
            if (!exc && v) {
                if (used) *used = name;
                return v;
            }
        }
        void *field = p_class_get_field_from_name(klass, name.UTF8String);
        if (field) {
            void *v = NULL;
            if (XYZI2FieldIsStatic(field)) {
                if (p_field_static_get_value) p_field_static_get_value(field, &v);
            } else if (p_field_get_value_object) {
                v = p_field_get_value_object(field, obj);
            }
            if (v) {
                if (used) *used = name;
                return v;
            }
        }
    }
    return NULL;
}

+ (BOOL)readIntMember:(void *)obj names:(NSArray<NSString *> *)names value:(int32_t *)value used:(NSString * _Nullable * _Nullable)used {
    if (value) *value = 0;
    void *klass = p_object_get_class(obj);
    if (!klass) return NO;

    for (NSString *name in names) {
        NSString *getterName = [@"get_" stringByAppendingString:name];
        void *getter = p_class_get_method_from_name(klass, getterName.UTF8String, 0);
        if (getter) {
            void *exc = NULL;
            void *v = p_runtime_invoke(getter, obj, NULL, &exc);
            if (!exc && v && [self readIntFromObject:v value:value]) {
                if (used) *used = [name stringByAppendingString:@"(get)"];
                return YES;
            }
        }
        void *field = p_class_get_field_from_name(klass, name.UTF8String);
        if (field && !XYZI2FieldIsStatic(field)) {
            void *v = p_field_get_value_object(field, obj);
            if (v && [self readIntFromObject:v value:value]) {
                if (used) *used = name;
                return YES;
            }
        }
    }
    return NO;
}

+ (BOOL)writeIntMember:(void *)obj names:(NSArray<NSString *> *)names value:(int32_t)value used:(NSString * _Nullable * _Nullable)used {
    void *klass = p_object_get_class(obj);
    if (!klass) return NO;

    for (NSString *name in names) {
        void *field = p_class_get_field_from_name(klass, name.UTF8String);
        if (field && !XYZI2FieldIsStatic(field)) {
            void *type = p_field_get_type(field);
            if ([self writeIntField:field obj:obj type:type value:value]) {
                if (used) *used = name;
                return YES;
            }
        }
        NSString *setterName = [@"set_" stringByAppendingString:name];
        void *setter = p_class_get_method_from_name(klass, setterName.UTF8String, 1);
        if (setter) {
            void *paramType = p_method_get_param ? p_method_get_param(setter, 0) : NULL;
            void *boxed = [self boxInt:value forFieldType:paramType];
            if (!boxed) continue;
            void *paramClass = XYZI2ClassOfType(paramType);
            void *arg = XYZI2IsValueType(paramClass) ? p_object_unbox(boxed) : boxed;
            if (!arg) arg = boxed;
            void *params[1] = { arg };
            void *exc = NULL;
            p_runtime_invoke(setter, obj, params, &exc);
            if (!exc) {
                if (used) *used = [name stringByAppendingString:@"(set)"];
                return YES;
            }
        }
    }
    return NO;
}

+ (BOOL)readStringMember:(void *)obj names:(NSArray<NSString *> *)names value:(NSString * _Nullable * _Nullable)value used:(NSString * _Nullable * _Nullable)used {
    if (value) *value = nil;
    void *klass = p_object_get_class(obj);
    if (!klass) return NO;

    for (NSString *name in names) {
        NSString *getterName = [@"get_" stringByAppendingString:name];
        void *getter = p_class_get_method_from_name(klass, getterName.UTF8String, 0);
        void *raw = NULL;
        if (getter) {
            void *exc = NULL;
            raw = p_runtime_invoke(getter, obj, NULL, &exc);
            if (exc) raw = NULL;
        }
        if (!raw) {
            void *field = p_class_get_field_from_name(klass, name.UTF8String);
            if (field && !XYZI2FieldIsStatic(field) && p_field_get_value_object) {
                raw = p_field_get_value_object(field, obj);
            }
        }
        if (raw && p_string_length && p_string_chars) {
            uint32_t len = p_string_length(raw);
            uint16_t *chars = p_string_chars(raw);
            if (chars) {
                NSString *s = [NSString stringWithCharacters:chars length:len];
                if (value) *value = s;
                if (used) *used = name;
                return YES;
            }
        }
    }
    return NO;
}

+ (BOOL)writeStringMember:(void *)obj names:(NSArray<NSString *> *)names value:(NSString *)value used:(NSString * _Nullable * _Nullable)used {
    void *klass = p_object_get_class(obj);
    if (!klass || !p_string_new) return NO;

    for (NSString *name in names) {
        void *field = p_class_get_field_from_name(klass, name.UTF8String);
        if (field && !XYZI2FieldIsStatic(field)) {
            void *str = p_string_new(value.UTF8String);
            if (!str) continue;
            void *ptr = str;
            p_field_set_value(field, obj, &ptr);
            if (used) *used = name;
            return YES;
        }
        NSString *setterName = [@"set_" stringByAppendingString:name];
        void *setter = p_class_get_method_from_name(klass, setterName.UTF8String, 1);
        if (setter) {
            void *str = p_string_new(value.UTF8String);
            if (!str) continue;
            void *params[1] = { str };
            void *exc = NULL;
            p_runtime_invoke(setter, obj, params, &exc);
            if (!exc) {
                if (used) *used = [name stringByAppendingString:@"(set)"];
                return YES;
            }
        }
    }
    return NO;
}

+ (NSString *)stringFromIl2Cpp:(void *)str {
    if (!str || !p_string_length || !p_string_chars) return nil;
    uint32_t len = p_string_length(str);
    uint16_t *chars = p_string_chars(str);
    if (!chars) return nil;
    return [NSString stringWithCharacters:chars length:len];
}

+ (uint32_t)lengthOfIl2CppString:(void *)str {
    if (!str || !p_string_length) return 0;
    return p_string_length(str);
}

+ (NSString *)stringPrefixOfIl2Cpp:(void *)str maxLength:(NSUInteger)maxLen {
    if (!str || !p_string_length || !p_string_chars) return nil;
    uint32_t len = p_string_length(str);
    uint16_t *chars = p_string_chars(str);
    if (!chars) return nil;
    uint32_t take = len;
    if (maxLen > 0 && take > (uint32_t)maxLen) take = (uint32_t)maxLen;
    return [NSString stringWithCharacters:chars length:take];
}

+ (NSString *)formatIl2CppException:(void *)exc maxLength:(NSUInteger)maxLen {
    if (!exc || !p_format_exception) return nil;
    char buf[512];
    buf[0] = 0;
    p_format_exception(exc, buf, (int)sizeof(buf));
    buf[sizeof(buf) - 1] = 0;
    NSString *s = [NSString stringWithUTF8String:buf] ?: @"";
    s = [s stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    s = [s stringByReplacingOccurrencesOfString:@"\r" withString:@" "];
    if (maxLen > 0 && s.length > maxLen) s = [s substringToIndex:maxLen];
    return s;
}

+ (void *)newString:(NSString *)s {
    if (!p_string_new || !s) return NULL;
    return p_string_new(s.UTF8String);
}

+ (BOOL)copyFieldNamed:(const char *)name from:(void *)src to:(void *)dst {
    if (!name || !src || !dst || !p_class_get_field_from_name ||
        !p_field_get_value_object || !p_field_set_value || !p_object_unbox) return NO;
    void *klass = p_object_get_class(dst);
    if (!klass) return NO;
    void *field = p_class_get_field_from_name(klass, name);
    if (!field || XYZI2FieldIsStatic(field)) return NO;
    void *boxed = p_field_get_value_object(field, src);
    if (!boxed) return NO;
    void *raw = p_object_unbox(boxed);
    if (!raw) return NO;
    p_field_set_value(field, dst, raw);
    return YES;
}

+ (BOOL)copyFieldNamed:(const char *)srcName from:(void *)src
          toFieldNamed:(const char *)dstName on:(void *)dst {
    if (!srcName || !dstName || !src || !dst || !p_class_get_field_from_name ||
        !p_field_set_value) return NO;
    void *srcKlass = p_object_get_class ? p_object_get_class(src) : NULL;
    void *dstKlass = p_object_get_class ? p_object_get_class(dst) : NULL;
    if (!srcKlass || !dstKlass) return NO;
    void *sf = p_class_get_field_from_name(srcKlass, srcName);
    void *df = p_class_get_field_from_name(dstKlass, dstName);
    if (!sf || !df || XYZI2FieldIsStatic(sf) || XYZI2FieldIsStatic(df)) return NO;

    // Copy the raw struct. Use exactly the sequence the save-record probe
    // already executed successfully on this same object: box the field with
    // field_get_value_object, then unbox. il2cpp_field_get_value is not used
    // any more - it was the only API in this path never exercised before.
    if (!p_field_get_value_object || !p_object_unbox) return NO;
    void *fldClass = XYZI2ClassOfType(p_field_get_type ? p_field_get_type(sf) : NULL);
    uint32_t vsize = 0;
    if (fldClass && p_class_value_size) vsize = p_class_value_size(fldClass, NULL);
    if (vsize == 0 || vsize > 128) vsize = 40;

    // Everything from here on logs with XYZTraceC: no Foundation allocation,
    // so if the process still stops we know the stop is in the runtime call
    // and not hidden inside the logger.
    XYZTraceC("  copy: begin src=%s dst=%s size=%u", srcName, dstName, vsize);
    void *boxed = p_field_get_value_object(sf, src);
    XYZTraceC("  copy: boxed=%p", boxed);
    if (!boxed) return NO;
    void *raw = p_object_unbox(boxed);
    XYZTraceC("  copy: raw=%p", raw);
    if (!raw) return NO;

    uint8_t buf[128];
    memset(buf, 0, sizeof(buf));
    memcpy(buf, raw, vsize);
    XYZTraceC("  copy: buf=%p df=%p dst=%p", buf, df, dst);
    p_field_set_value(df, dst, buf);
    XYZTraceC("  copy: set returned");
    return YES;
}

+ (int32_t)listCount:(void *)list {
    if (!list || !p_object_get_class || !p_runtime_invoke || !p_object_unbox) return -1;
    void *klass = p_object_get_class(list);
    void *getCount = p_class_get_method_from_name(klass, "get_Count", 0);
    if (!getCount) return -1;
    void *exc = NULL;
    void *boxed = p_runtime_invoke(getCount, list, NULL, &exc);
    if (exc || !boxed) return -1;
    void *raw = p_object_unbox(boxed);
    return raw ? *(int32_t *)raw : -1;
}

+ (int32_t)arrayLength:(void *)array {
    if (!array || !p_array_length) return -1;
    return (int32_t)p_array_length(array);
}

+ (BOOL)int32ArrayElement:(void *)array index:(int32_t)index value:(int32_t *)value {
    if (!array || !value) return NO;
    int32_t len = [self arrayLength:array];
    if (index < 0 || index >= len) return NO;
    // Il2CppArray: 16-byte object header + 8-byte bounds pointer + 4-byte
    // length + padding, so inline value-type elements start at +32.
    int32_t *data = (int32_t *)((uint8_t *)array + 32);
    *value = data[index];
    return YES;
}

+ (BOOL)floatArrayElement:(void *)array index:(int32_t)index value:(float *)value {
    if (!array || !value) return NO;
    int32_t len = [self arrayLength:array];
    if (index < 0 || index >= len) return NO;
    float *data = (float *)((uint8_t *)array + 32);
    *value = data[index];
    return YES;
}

+ (void *)listItem:(void *)list index:(int32_t)index {
    if (!list || !p_object_get_class) return NULL;
    void *klass = p_object_get_class(list);
    void *getItem = p_class_get_method_from_name(klass, "get_Item", 1);
    if (!getItem) return NULL;
    int32_t i = index;
    void *params[1] = { &i };
    void *exc = NULL;
    void *v = p_runtime_invoke(getItem, list, params, &exc);
    return exc ? NULL : v;
}

+ (void *)managerFromHolder:(NSArray<NSString *> *)getters managerClassName:(const char *)managerClassName {
    if (!getters || !managerClassName) return NULL;
    NSString *targetName = [NSString stringWithUTF8String:managerClassName];

    // 1. The game's global manager holder. Prefer the exact manager object over
    //    a getter that returns the underlying list.
    void *listFallback = NULL;
    static const char *holders[] = { "UtralMgrUtil", "UltraMgrUtil", "GameUtil", "DataManager", "GameManager" };
    for (size_t h = 0; h < sizeof(holders) / sizeof(holders[0]); h++) {
        void *holder = [self classNamed:holders[h]];
        if (!holder) continue;
        for (NSString *getter in getters) {
            void *m = p_class_get_method_from_name(holder, getter.UTF8String, 0);
            if (!m) continue;
            void *receiver = NULL;
            if (!XYZI2MethodIsStatic(m)) {
                receiver = [self instanceOfClass:holder];
                if (!receiver) continue;
            }
            void *exc = NULL;
            void *v = p_runtime_invoke(m, receiver, NULL, &exc);
            if (exc || !v) continue;
            void *vk = p_object_get_class ? p_object_get_class(v) : NULL;
            NSString *vn = XYZI2ClassName(vk);
            if ([vn isEqualToString:targetName] || [vn isEqualToString:@"PlayerData"]) return v;
            if ([vn containsString:@"List"]) listFallback = v;
        }
        // The holder class exists; further holder names would just rescan.
        break;
    }

    // 2. Scan every class for a matching 0-arg getter whose return type is the
    //    manager (mirrors the reference mod's manager resolver).
    void *targetClass = [self classNamed:managerClassName];
    if (targetClass && p_image_get_class_count && p_image_get_class &&
        p_class_get_method_from_name && p_method_get_return_type && p_class_from_type) {
        void *domain = p_domain_get();
        size_t count = 0;
        void **assemblies = domain ? p_domain_get_assemblies(domain, &count) : NULL;
        for (size_t i = 0; assemblies && i < count; i++) {
            void *image = p_assembly_get_image(assemblies[i]);
            if (!image) continue;
            size_t classCount = p_image_get_class_count(image);
            for (size_t c = 0; c < classCount; c++) {
                void *klass = p_image_get_class(image, c);
                if (!klass) continue;
                for (NSString *getter in getters) {
                    void *m = p_class_get_method_from_name(klass, getter.UTF8String, 0);
                    if (!m) continue;
                    void *retClass = XYZI2ClassOfType(p_method_get_return_type(m));
                    if (retClass != targetClass) continue;
                    void *receiver = NULL;
                    if (!XYZI2MethodIsStatic(m)) {
                        receiver = [self instanceOfClass:klass];
                        if (!receiver) continue;
                    }
                    void *exc = NULL;
                    void *v = p_runtime_invoke(m, receiver, NULL, &exc);
                    if (!exc && v) return v;
                }
            }
        }
    }

    if (listFallback) return listFallback;

    // 3. Fall back to the standard scene/singleton lookup.
    return targetClass ? [self instanceOfClass:targetClass] : NULL;
}

+ (void *)invokeAdaptiveOn:(void *)obj class:(void *)klass method:(const char *)method objArgument:(void *)objArg intArgument:(int32_t)intArg exception:(void **)exception {
    if (exception) *exception = NULL;
    void *target = klass ? klass : (obj && p_object_get_class ? p_object_get_class(obj) : NULL);
    if (!target || !method) return NULL;
    void *m = p_class_get_method_from_name(target, method, 1);
    if (!m) return NULL;

    void *paramType = p_method_get_param ? p_method_get_param(m, 0) : NULL;
    void *paramClass = XYZI2ClassOfType(paramType);
    NSString *pn = XYZI2ClassName(paramClass);
    void *params[1] = { NULL };
    int32_t iv = intArg;
    int64_t lv = (int64_t)intArg;
    if ([pn isEqualToString:@"Int32"]) {
        params[0] = &iv;
    } else if ([pn isEqualToString:@"Int64"]) {
        params[0] = &lv;
    } else if (pn.length == 0 || [pn isEqualToString:@"?"]) {
        return NULL;
    } else {
        params[0] = objArg;
    }

    void *exc = NULL;
    void *receiver = XYZI2MethodIsStatic(m) ? NULL : obj;
    void *v = p_runtime_invoke(m, receiver, params, &exc);
    if (exception) *exception = exc;
    return exc ? NULL : v;
}

+ (void *)invokeAdaptive2On:(void *)obj class:(void *)klass method:(const char *)method objArgument:(void *)objArg intArgument:(int32_t)intArg secondIntArgument:(int32_t)secondIntArg exception:(void **)exception {
    if (exception) *exception = NULL;
    void *target = klass ? klass : (obj && p_object_get_class ? p_object_get_class(obj) : NULL);
    if (!target || !method) return NULL;
    void *m = p_class_get_method_from_name(target, method, 2);
    if (!m) return NULL;

    int32_t iv1 = intArg, iv2 = secondIntArg;
    int64_t lv1 = (int64_t)intArg, lv2 = (int64_t)secondIntArg;
    void *params[2] = { NULL, NULL };

    for (int i = 0; i < 2; i++) {
        void *pt = p_method_get_param ? p_method_get_param(m, (uint32_t)i) : NULL;
        void *pc = XYZI2ClassOfType(pt);
        NSString *pn = XYZI2ClassName(pc);
        if ([pn isEqualToString:@"Int32"]) {
            params[i] = (i == 0) ? (void *)&iv1 : (void *)&iv2;
        } else if ([pn isEqualToString:@"Int64"]) {
            params[i] = (i == 0) ? (void *)&lv1 : (void *)&lv2;
        } else if (i == 0) {
            params[i] = objArg;
        } else {
            // Unsupported second parameter (e.g. Nullable<T>); refuse rather
            // than pass a wrong pointer into the runtime.
            return NULL;
        }
    }

    void *exc = NULL;
    void *receiver = XYZI2MethodIsStatic(m) ? NULL : obj;
    void *v = p_runtime_invoke(m, receiver, params, &exc);
    if (exception) *exception = exc;
    return exc ? NULL : v;
}

+ (void *)invokeObjectIntOn:(void *)obj class:(void *)klass method:(const char *)method objArgument:(void *)objArg intArgument:(int32_t)intArg exception:(void **)exception {
    if (exception) *exception = NULL;
    void *target = klass ? klass : (obj && p_object_get_class ? p_object_get_class(obj) : NULL);
    if (!target || !method || !objArg || !p_method_get_param) return NULL;
    void *m = p_class_get_method_from_name(target, method, 2);
    if (!m) return NULL;

    void *p0 = XYZI2ClassOfType(p_method_get_param(m, 0));
    void *p1 = XYZI2ClassOfType(p_method_get_param(m, 1));
    NSString *n0 = XYZI2ClassName(p0), *n1 = XYZI2ClassName(p1);
    // Parameter 0 must be the object; parameter 1 must be a plain Int32.
    if ([n0 isEqualToString:@"Int32"] || [n0 isEqualToString:@"Int64"] ||
        [n0 isEqualToString:@"?"] || n0.length == 0) return NULL;
    if (![n1 isEqualToString:@"Int32"]) return NULL;

    int32_t iv = intArg;
    void *params[2] = { objArg, &iv };
    void *exc = NULL;
    void *receiver = XYZI2MethodIsStatic(m) ? NULL : obj;
    void *v = p_runtime_invoke(m, receiver, params, &exc);
    if (exception) *exception = exc;
    return exc ? NULL : v;
}

+ (NSString *)signatureOf:(void *)klass method:(const char *)name argc:(int)argc {
    if (!klass || !name) return @"";
    void *m = p_class_get_method_from_name ? p_class_get_method_from_name(klass, name, argc) : NULL;
    if (!m) return [NSString stringWithFormat:@"%s missing", name];
    NSMutableArray *ps = [NSMutableArray array];
    for (int i = 0; i < argc; i++) {
        void *pt = p_method_get_param ? p_method_get_param(m, (uint32_t)i) : NULL;
        const char *tn = (pt && p_type_get_name) ? p_type_get_name(pt) : "?";
        [ps addObject:tn ? @(tn) : @"?"];
    }
    void *rt = p_method_get_return_type ? p_method_get_return_type(m) : NULL;
    const char *rn = (rt && p_type_get_name) ? p_type_get_name(rt) : "?";
    return [NSString stringWithFormat:@"%s(%@) -> %s", name, [ps componentsJoinedByString:@","], rn ? rn : "?"];
}

+ (NSString *)signatureWithNamesOf:(void *)klass method:(const char *)name argc:(int)argc {
    if (!klass || !name) return @"";
    void *m = p_class_get_method_from_name ? p_class_get_method_from_name(klass, name, argc) : NULL;
    if (!m) return [NSString stringWithFormat:@"%s missing", name];
    NSMutableArray *ps = [NSMutableArray array];
    for (int i = 0; i < argc; i++) {
        void *pt = p_method_get_param ? p_method_get_param(m, (uint32_t)i) : NULL;
        const char *tn = (pt && p_type_get_name) ? p_type_get_name(pt) : "?";
        const char *pn = p_method_get_param_name ? p_method_get_param_name(m, (uint32_t)i) : NULL;
        if (pn && pn[0]) [ps addObject:[NSString stringWithFormat:@"%s %s", tn ? tn : "?", pn]];
        else [ps addObject:tn ? @(tn) : @"?"];
    }
    void *rt = p_method_get_return_type ? p_method_get_return_type(m) : NULL;
    const char *rn = (rt && p_type_get_name) ? p_type_get_name(rt) : "?";
    return [NSString stringWithFormat:@"%s(%@) -> %s", name, [ps componentsJoinedByString:@", "], rn ? rn : "?"];
}

+ (BOOL)hasMethod:(void *)klass name:(const char *)name argc:(int)argc {
    if (!klass || !p_class_get_method_from_name || !name) return NO;
    return p_class_get_method_from_name(klass, name, argc) != NULL;
}

+ (NSArray<NSString *> *)paramClassNamesOf:(void *)klass method:(const char *)name argc:(int)argc {
    if (!klass || !name) return nil;
    void *m = p_class_get_method_from_name ? p_class_get_method_from_name(klass, name, argc) : NULL;
    if (!m) return nil;
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (int i = 0; i < argc; i++) {
        void *pt = p_method_get_param ? p_method_get_param(m, (uint32_t)i) : NULL;
        const char *tn = (pt && p_type_get_name) ? p_type_get_name(pt) : "?";
        [out addObject:tn ? @(tn) : @"?"];
    }
    return out;
}

+ (void *)paramClassOf:(void *)klass method:(const char *)name argc:(int)argc index:(int)index {
    if (!klass || !name || index < 0 || index >= argc) return NULL;
    void *m = p_class_get_method_from_name ? p_class_get_method_from_name(klass, name, argc) : NULL;
    if (!m || !p_method_get_param) return NULL;
    void *pt = p_method_get_param(m, (uint32_t)index);
    return XYZI2ClassOfType(pt);
}

+ (void *)newObjectOfClass:(void *)klass {
    if (!klass || !p_object_new) return NULL;
    if (p_runtime_class_init) p_runtime_class_init(klass);
    return p_object_new(klass);
}

+ (void *)classOfFieldNamed:(void *)klass name:(const char *)name {
    if (!klass || !name || !p_class_get_field_from_name) return NULL;
    void *field = p_class_get_field_from_name(klass, name);
    if (!field || !p_field_get_type) return NULL;
    return XYZI2ClassOfType(p_field_get_type(field));
}

+ (void *)firstListFieldInClass:(void *)klass name:(NSString **)outName {
    if (!klass || !p_class_get_fields) return NULL;
    void *iter = NULL;
    int n = 0;
    while (n++ < 200) {
        void *f = p_class_get_fields(klass, &iter);
        if (!f) break;
        if (XYZI2FieldIsStatic(f)) continue;
        void *ft = p_field_get_type ? p_field_get_type(f) : NULL;
        void *fc = XYZI2ClassOfType(ft);
        NSString *fn = XYZI2ClassName(fc);
        if ([fn containsString:@"List"]) {
            const char *name = p_field_get_name ? p_field_get_name(f) : NULL;
            if (outName) *outName = name ? @(name) : nil;
            return fc;
        }
    }
    return NULL;
}

+ (BOOL)listAdd:(void *)list object:(void *)object {
    if (!list || !object || !p_object_get_class || !p_class_get_method_from_name) return NO;
    void *klass = p_object_get_class(list);
    void *add = p_class_get_method_from_name(klass, "Add", 1);
    if (!add) return NO;
    void *params[1] = { object };
    void *exc = NULL;
    p_runtime_invoke(add, list, params, &exc);
    return exc == NULL;
}

+ (BOOL)listSetItem:(void *)list index:(int32_t)index object:(void *)object {
    if (!list || !object || !p_object_get_class || !p_class_get_method_from_name) return NO;
    void *klass = p_object_get_class(list);
    void *setItem = p_class_get_method_from_name(klass, "set_Item", 2);
    if (!setItem) return NO;
    int32_t i = index;
    void *params[2] = { &i, object };
    void *exc = NULL;
    p_runtime_invoke(setItem, list, params, &exc);
    return exc == NULL;
}

+ (BOOL)setIntListItem:(void *)list index:(int32_t)index value:(int32_t)value {
    if (!list || !p_object_get_class || !p_class_get_methods || !p_class_get_method_from_name ||
        !p_method_get_name || !p_method_get_param_count || !p_method_get_param ||
        !p_method_get_return_type || !p_runtime_invoke || !p_class_from_type) return NO;
    void *klass = p_object_get_class(list);
    NSString *cn = XYZI2ClassName(klass);
    if (![cn containsString:@"List"]) return NO;

    // Require exactly one set_Item overload with 2 parameters on the runtime class.
    void *iter = NULL;
    void *setItem = NULL;
    int matches = 0, guard = 0;
    while (guard++ < 500) {
        void *m = p_class_get_methods(klass, &iter);
        if (!m) break;
        const char *mn = p_method_get_name ? p_method_get_name(m) : NULL;
        if (!mn || strcmp(mn, "set_Item") != 0) continue;
        if (!p_method_get_param_count || p_method_get_param_count(m) != 2) continue;
        matches++;
        setItem = m;
    }
    if (matches != 1 || !setItem || XYZI2MethodIsStatic(setItem)) return NO;

    void *p0 = XYZI2ClassOfType(p_method_get_param(setItem, 0));
    void *p1 = XYZI2ClassOfType(p_method_get_param(setItem, 1));
    void *ret = XYZI2ClassOfType(p_method_get_return_type(setItem));
    if (!p0 || !p1 || !ret) return NO;
    if (![XYZI2ClassName(p0) isEqualToString:@"Int32"] ||
        ![XYZI2ClassName(p1) isEqualToString:@"Int32"] ||
        ![XYZI2ClassName(ret) isEqualToString:@"Void"]) return NO;

    // Also require a unique get_Item(Int32)->Int32 overload so the readback is
    // the typed boxed-integer getter, not an unrelated method.
    void *getItem = NULL;
    int gmatches = 0;
    guard = 0;
    iter = NULL;
    while (guard++ < 500) {
        void *m = p_class_get_methods(klass, &iter);
        if (!m) break;
        const char *mn = p_method_get_name ? p_method_get_name(m) : NULL;
        if (!mn || strcmp(mn, "get_Item") != 0) continue;
        if (!p_method_get_param_count || p_method_get_param_count(m) != 1) continue;
        gmatches++;
        getItem = m;
    }
    if (gmatches != 1 || !getItem || XYZI2MethodIsStatic(getItem)) return NO;
    void *gp0 = XYZI2ClassOfType(p_method_get_param(getItem, 0));
    void *gret = XYZI2ClassOfType(p_method_get_return_type(getItem));
    if (!gp0 || !gret ||
        ![XYZI2ClassName(gp0) isEqualToString:@"Int32"] ||
        ![XYZI2ClassName(gret) isEqualToString:@"Int32"]) return NO;
    (void)getItem;

    int32_t count = [self listCount:list];
    if (count < 0 || index < 0 || index >= count) return NO;
    int32_t idx = index, val = value;
    void *params[2] = { &idx, &val };
    void *exc = NULL;
    p_runtime_invoke(setItem, list, params, &exc);
    if (exc) return NO;

    void *got = [self listItem:list index:index];
    int32_t rb = 0;
    if (!got || ![self readIntFromObject:got value:&rb] || rb != value) return NO;
    return YES;
}

+ (BOOL)setObjectMember:(void *)obj names:(NSArray<NSString *> *)names value:(void *)value used:(NSString **)used {
    if (!obj) return NO;
    void *klass = p_object_get_class(obj);
    if (!klass) return NO;
    for (NSString *name in names) {
        void *field = p_class_get_field_from_name(klass, name.UTF8String);
        if (field && !XYZI2FieldIsStatic(field)) {
            void *ptr = value;
            p_field_set_value(field, obj, &ptr);
            if (used) *used = name;
            return YES;
        }
        NSString *setterName = [@"set_" stringByAppendingString:name];
        void *setter = p_class_get_method_from_name(klass, setterName.UTF8String, 1);
        if (setter) {
            void *params[1] = { value };
            void *exc = NULL;
            p_runtime_invoke(setter, obj, params, &exc);
            if (!exc) {
                if (used) *used = [name stringByAppendingString:@"(set)"];
                return YES;
            }
        }
    }
    return NO;
}

+ (void *)invokeOn:(void *)obj class:(void *)klass method:(const char *)method argc:(int)argc params:(void **)params exception:(void **)exception {
    if (exception) *exception = NULL;
    void *target = klass ? klass : (obj && p_object_get_class ? p_object_get_class(obj) : NULL);
    if (!target || !p_class_get_method_from_name) return NULL;
    void *m = p_class_get_method_from_name(target, method, argc);
    if (!m) return NULL;
    void *exc = NULL;
    void *receiver = XYZI2MethodIsStatic(m) ? NULL : obj;
    void *v = p_runtime_invoke(m, receiver, params, &exc);
    if (exception) *exception = exc;
    return exc ? NULL : v;
}

// Strict decode-only operator lookup for ObscuredFloat -> Single. Requires:
// static method, exactly 1 parameter whose class equals `klass`, return class
// equal to `returnName`, and exactly one such overload. Anything ambiguous or
// non-static returns NULL so callers refuse instead of invoking a wrong
// overload (the v40.0.46/48 freeze pattern).
+ (void *)strictDecodeOperatorOfClass:(void *)klass returning:(const char *)returnName {
    if (!klass || !returnName || !p_class_get_methods || !p_method_get_param_count ||
        !p_method_get_return_type || !p_method_get_param || !p_method_get_name) return NULL;
    NSString *want = [NSString stringWithUTF8String:returnName];
    NSString *selfName = XYZI2ClassName(klass);
    if (!want || !selfName) return NULL;
    void *found = NULL;
    int count = 0;
    void *iter = NULL;
    while (YES) {
        void *m = p_class_get_methods(klass, &iter);
        if (!m) break;
        const char *mn = p_method_get_name(m);
        if (!mn) continue;
        if (strcmp(mn, "op_Implicit") != 0 && strcmp(mn, "op_Explicit") != 0) continue;
        if (p_method_get_param_count(m) != 1) continue;
        if (!XYZI2MethodIsStatic(m)) continue;
        void *retClass = XYZI2ClassOfType(p_method_get_return_type(m));
        if (!retClass || ![XYZI2ClassName(retClass) isEqualToString:want]) continue;
        void *parClass = XYZI2ClassOfType(p_method_get_param(m, 0));
        if (!parClass || ![XYZI2ClassName(parClass) isEqualToString:selfName]) continue;
        count++;
        if (!found) found = m;
    }
    if (count != 1) return NULL;
    return found;
}

+ (BOOL)readFloatFromObject:(void *)boxed value:(float *)value {
    if (!boxed || !value || !p_object_get_class || !p_object_unbox) return NO;
    void *klass = p_object_get_class(boxed);
    NSString *name = XYZI2ClassName(klass);
    if ([name isEqualToString:@"Single"]) {
        void *raw = p_object_unbox(boxed);
        if (!raw) return NO;
        *value = *(float *)raw;
        return YES;
    }
    if ([name containsString:@"ObscuredFloat"]) {
        void *m = [self strictDecodeOperatorOfClass:klass returning:"Single"];
        if (!m) return NO;
        void *raw = p_object_unbox(boxed);
        if (!raw) return NO;
        void *params[1] = { raw };
        void *exc = NULL;
        void *res = p_runtime_invoke(m, NULL, params, &exc);
        if (exc || !res) return NO;
        void *rk = p_object_get_class(res);
        if (rk && [XYZI2ClassName(rk) isEqualToString:@"Single"]) {
            void *rr = p_object_unbox(res);
            if (!rr) return NO;
            *value = *(float *)rr;
            return YES;
        }
        return NO;
    }
    int32_t iv = 0;
    if ([self readIntFromObject:boxed value:&iv]) {
        *value = (float)iv;
        return YES;
    }
    return NO;
}

+ (BOOL)readFloatMember:(void *)obj
                  names:(NSArray<NSString *> *)names
                  value:(float *)value
                   used:(NSString * _Nullable * _Nullable)used {
    if (value) *value = 0.0f;
    void *klass = p_object_get_class(obj);
    if (!klass) return NO;
    for (NSString *name in names) {
        void *getter = p_class_get_method_from_name(klass, [@"get_" stringByAppendingString:name].UTF8String, 0);
        if (getter) {
            void *exc = NULL;
            void *v = p_runtime_invoke(getter, obj, NULL, &exc);
            if (!exc && v && [self readFloatFromObject:v value:value]) {
                if (used) *used = [name stringByAppendingString:@"(get)"];
                return YES;
            }
        }
        void *field = p_class_get_field_from_name(klass, name.UTF8String);
        if (field && !XYZI2FieldIsStatic(field)) {
            void *v = p_field_get_value_object ? p_field_get_value_object(field, obj) : NULL;
            if (v && [self readFloatFromObject:v value:value]) {
                if (used) *used = name;
                return YES;
            }
        }
    }
    return NO;
}

+ (BOOL)readIntFromObject:(void *)boxed value:(int32_t *)value {
    if (!boxed || !value || !p_object_get_class || !p_object_unbox) return NO;
    void *klass = p_object_get_class(boxed);
    NSString *name = XYZI2ClassName(klass);
    if ([name isEqualToString:@"Int32"]) {
        void *raw = p_object_unbox(boxed);
        if (!raw) return NO;
        *value = *(int32_t *)raw;
        return YES;
    }
    if ([name containsString:@"ObscuredBool"]) {
        void *m = [self implicitOfClass:klass returning:"Boolean"];
        if (!m) return NO;
        void *raw = p_object_unbox(boxed);
        void *params[1] = { raw ? raw : boxed };
        void *exc = NULL;
        void *res = p_runtime_invoke(m, NULL, params, &exc);
        if (exc || !res) return NO;
        void *rk = p_object_get_class(res);
        if (rk && [XYZI2ClassName(rk) isEqualToString:@"Boolean"]) {
            void *rr = p_object_unbox(res);
            if (!rr) return NO;
            *value = (*(uint8_t *)rr) ? 1 : 0;
            return YES;
        }
        return NO;
    }
    if ([name containsString:@"ObscuredInt"] ||
        (p_class_is_enum && p_class_is_enum(klass))) {
        if (p_class_is_enum && p_class_is_enum(klass)) {
            void *raw = p_object_unbox(boxed);
            if (!raw) return NO;
            *value = *(int32_t *)raw;
            return YES;
        }
        void *m = [self implicitOfClass:klass returning:"Int32"];
        if (!m) return NO;
        void *raw = p_object_unbox(boxed);
        void *params[1] = { raw ? raw : boxed };
        void *exc = NULL;
        void *res = p_runtime_invoke(m, NULL, params, &exc);
        if (exc || !res) return NO;
        void *rk = p_object_get_class(res);
        if (rk && [XYZI2ClassName(rk) isEqualToString:@"Int32"]) {
            void *rr = p_object_unbox(res);
            if (!rr) return NO;
            *value = *(int32_t *)rr;
            return YES;
        }
        return NO;
    }
    if ([name isEqualToString:@"Int64"]) {
        void *raw = p_object_unbox(boxed);
        if (!raw) return NO;
        *value = (int32_t)*(int64_t *)raw;
        return YES;
    }
    if ([name isEqualToString:@"Single"]) {
        void *raw = p_object_unbox(boxed);
        if (!raw) return NO;
        *value = (int32_t)*(float *)raw;
        return YES;
    }
    if ([name isEqualToString:@"Boolean"]) {
        void *raw = p_object_unbox(boxed);
        if (!raw) return NO;
        *value = (*(uint8_t *)raw) ? 1 : 0;
        return YES;
    }
    return NO;
}

// Calls a static method whose parameters are all Int32 and returns Int32.
+ (BOOL)callStaticInt:(void *)klass name:(const char *)name argc:(int)argc
                    a:(int32_t)a b:(int32_t)b c:(int32_t)c out:(int32_t *)out {
    if (!klass || !name || !out) return NO;
    int32_t vals[3] = { a, b, c };
    void *params[3] = { &vals[0], &vals[1], &vals[2] };
    void *exc = NULL;
    void *r = [self invokeOn:NULL class:klass method:name argc:argc params:params exception:&exc];
    if (exc || !r) return NO;
    return [self readIntFromObject:r value:out];
}

// Writes one integer-like field.
//
// ObscuredInt is patched in place instead of calling its encoding operator.
// The v40.0.46 trace showed the whole freeze sits between "write Level" and
// the next line, and the only step on that path that the working *decode*
// direction does not share is il2cpp_runtime_invoke(op_Implicit -> ObscuredInt).
// So we never invoke it: the structure is decoded from the live field, verified
// against the value we just read, patched, and written back as raw bytes.
+ (BOOL)writeIntField:(void *)field obj:(void *)obj type:(void *)type value:(int32_t)value {
    if (!field || !obj || !p_field_set_value) return NO;
    void *klass = XYZI2ClassOfType(type);
    if (!klass) return NO;
    NSString *cn = XYZI2ClassName(klass);

    if ([cn containsString:@"ObscuredInt"]) {
        XYZTrace(@"  obscured type=%s class=%@",
                 (p_type_get_name ? p_type_get_name(type) : "?"), cn);
        if (!p_field_get_value_object || !p_object_unbox) return NO;
        void *curBoxed = p_field_get_value_object(field, obj);
        if (!curBoxed) return NO;

        // Decode direction is proven safe (it is what every read uses).
        int32_t curVal = 0;
        if (![self readIntFromObject:curBoxed value:&curVal]) {
            XYZTrace(@"  obscured write: decode failed, skipped");
            return NO;
        }
        int32_t *s = (int32_t *)p_object_unbox(curBoxed);
        if (!s) return NO;

        uint32_t vsize = p_class_value_size ? p_class_value_size(klass, NULL) : 0;
        uint32_t isize = p_class_instance_size ? p_class_instance_size(klass) : 0;

        // Never guess the field order: ask the metadata for the real offsets.
        void *fKey = p_class_get_field_from_name(klass, "currentCryptoKey");
        void *fHid = p_class_get_field_from_name(klass, "hiddenValue");
        void *fFake = p_class_get_field_from_name(klass, "fakeValue");
        size_t oKey = (fKey && p_field_get_offset) ? p_field_get_offset(fKey) : (size_t)-1;
        size_t oHid = (fHid && p_field_get_offset) ? p_field_get_offset(fHid) : (size_t)-1;
        size_t oFake = (fFake && p_field_get_offset) ? p_field_get_offset(fFake) : (size_t)-1;

        int32_t *slots = (int32_t *)s;
        size_t alloc = isize ? isize : (vsize ? vsize : 64);
        if (alloc < 8) alloc = 8;

        // The game ships a hardened ObscuredInt (integrity salts, checksums,
        // honeypot, and a HandleTamper path). Patching its bytes by hand makes
        // ValidateInternalState fail, and the tamper handler is what froze the
        // game. For this type the only safe encoder is the struct's own
        // constructor: it produces a fully consistent value in one shot.
        BOOL hardened = (p_class_get_field_from_name(klass, "valueChecksum") != NULL) ||
                        (p_class_get_field_from_name(klass, "keyIntegrity") != NULL) ||
                        (p_class_get_field_from_name(klass, "honeypot") != NULL);
        if (hardened) {
            // Instance calls on this struct are unusable: il2cpp_runtime_invoke
            // on its value-type ctor produced a value that failed validation and
            // sent the game into HandleTamper. So nothing here is invoked on an
            // instance. Every integrity field is recomputed with the struct's
            // own static functions, and the formulas are first *calibrated*
            // against the existing valid struct, so a wrong assumption aborts
            // instead of writing a tampered value.
            // No operator and no byte patching: v40.0.46 and v40.0.51 both froze
            // on op_Implicit, and v40.0.48 froze on hand-patched bytes. The
            // reference mod never touches this struct either (it has no
            // hiddenValue/honeypot strings); it works through the role save
            // JSON. Only the fully calibrated static reconstruction below is
            // allowed to write.
            void *fFlags = p_class_get_field_from_name(klass, "flags");
            void *fFake = p_class_get_field_from_name(klass, "fakeValue");
            void *fMask = p_class_get_field_from_name(klass, "keyMask");
            void *fKInt = p_class_get_field_from_name(klass, "keyIntegrity");
            void *fSum = p_class_get_field_from_name(klass, "valueChecksum");
            void *fHon = p_class_get_field_from_name(klass, "honeypot");
            void *fMir = p_class_get_field_from_name(klass, "mirrorChecksum");
            void *fAcc = p_class_get_field_from_name(klass, "accessCounter");
            if (!p_field_get_offset || oHid == (size_t)-1 || !fFlags || !fFake || !fMask ||
                !fKInt || !fSum || !fHon || !fMir || !fAcc) {
                XYZTrace(@"  hardened obscured: metadata incomplete");
                return NO;
            }
            // hiddenValue is the first field of the value, so its offset is the
            // boxed-object header size; the rest are relative to it.
            size_t base = oHid;
            size_t oFake = p_field_get_offset(fFake), oMask = p_field_get_offset(fMask),
                   oKInt = p_field_get_offset(fKInt), oSum = p_field_get_offset(fSum),
                   oHon = p_field_get_offset(fHon), oMir = p_field_get_offset(fMir);
            if (oKey < base || oFake < base || oMask < base || oKInt < base ||
                oSum < base || oHon < base || oMir < base) {
                XYZTrace(@"  hardened obscured: offsets below base=%zu", base);
                return NO;
            }
            uint8_t *raw = (uint8_t *)s;
            int32_t *pHid = (int32_t *)raw;
            int32_t *pFake = (int32_t *)(raw + (oFake - base));
            int32_t *pKeyF = (int32_t *)(raw + (oKey - base));
            int32_t *pMask = (int32_t *)(raw + (oMask - base));
            int32_t *pKInt = (int32_t *)(raw + (oKInt - base));
            int32_t *pSum = (int32_t *)(raw + (oSum - base));
            int32_t *pHon = (int32_t *)(raw + (oHon - base));
            int32_t *pMir = (int32_t *)(raw + (oMir - base));

            int32_t hid = *pHid, keyField = *pKeyF, mask = *pMask;
            int32_t kint = *pKInt, sum = *pSum, honey = *pHon, mirror = *pMir, fake = *pFake;
            (void)fake;   // preserved byte-for-byte by the copy below

            // Recover the plain key from the existing struct. Decrypting the
            // stored hidden value must reproduce the value we already decoded.
            int32_t key = 0;
            BOOL keyOK = NO;
            int32_t cands[3] = { 0, 0, 0 };
            int nc = 0, t = 0;
            if ([self callStaticInt:klass name:"UnmaskCryptoKey" argc:2 a:keyField b:hid c:0 out:&t]) cands[nc++] = t;
            if ([self callStaticInt:klass name:"UnmaskCryptoKey" argc:2 a:keyField b:mask c:0 out:&t]) cands[nc++] = t;
            cands[nc++] = keyField;
            for (int i = 0; i < nc && !keyOK; i++) {
                int32_t dec = 0, ki = 0;
                BOOL okDec = [self callStaticInt:klass name:"Decrypt" argc:2 a:hid b:cands[i] c:0 out:&dec] && dec == curVal;
                BOOL okKi = [self callStaticInt:klass name:"ComputeKeyIntegrity" argc:2 a:cands[i] b:hid c:0 out:&ki] && ki == kint;
                if (okDec && okKi) { key = cands[i]; keyOK = YES; }
            }
            if (!keyOK) {
                XYZTrace(@"  hardened obscured: key derivation failed (cur=%d)", curVal);
                return NO;
            }

            // ---- 1. the value/checksum side is already proven --------------
            // On every live instance seen so far the game's stored
            // valueChecksum, honeypot, mirrorChecksum and keyIntegrity equal
            // these formulas exactly, so reproduce them and refuse if any one
            // of them stops matching (a silent model change must not write).
            int32_t cSum = 0, cHon = 0, cMv = 0, cMs = 0, cKi = 0;
            BOOL vSum = [self callStaticInt:klass name:"ComputeValueChecksum" argc:3 a:curVal b:key c:hid out:&cSum] && cSum == sum;
            BOOL vHon = [self callStaticInt:klass name:"ComputeHoneypot" argc:3 a:curVal b:key c:hid out:&cHon] && cHon == honey;
            BOOL vMv = [self callStaticInt:klass name:"ComputeMirrorValue" argc:3 a:curVal b:key c:hid out:&cMv];
            BOOL vMs = vMv && [self callStaticInt:klass name:"ComputeMirrorChecksum" argc:3 a:cMv b:key c:hid out:&cMs] && cMs == mirror;
            BOOL vKi = [self callStaticInt:klass name:"ComputeKeyIntegrity" argc:2 a:key b:hid c:0 out:&cKi] && cKi == kint;
            if (!(vSum && vHon && vMs && vKi)) {
                XYZTrace(@"  hardened obscured: checksum model mismatch sum=%d hon=%d mir=%d ki=%d", vSum, vHon, vMs, vKi);
                return NO;
            }

            // Encrypt must be the inverse of the Decrypt that already worked.
            int32_t encCur = 0;
            BOOL encFn = [self callStaticInt:klass name:"Encrypt" argc:2 a:curVal b:key c:0 out:&encCur] && encCur == hid;
            BOOL xorfn = (!encFn && (curVal ^ key) == hid);

            // ---- 2. currentCryptoKey / keyMask belong to the key, not the value ----
            // On device `MaskCryptoKey(key, keyMask)` reproduces the stored
            // currentCryptoKey exactly (trace: `currentKey=key,mask`). Both
            // fields describe the instance's key, so as long as the key is kept
            // they stay valid and must NOT be recomputed. Only the fields that
            // mix in the value are rewritten below.
            int32_t mKey = 0;
            BOOL keyOK2 = [self callStaticInt:klass name:"MaskCryptoKey" argc:2 a:key b:mask c:0 out:&mKey] && mKey == keyField;
            if (!keyOK2) {
                XYZTrace(@"  hardened obscured: MaskCryptoKey(key,mask)=%d stored=%d mismatch", mKey, keyField);
                return NO;
            }

            int32_t nHid = 0;
            if (xorfn) {
                nHid = value ^ key;
            } else if (![self callStaticInt:klass name:"Encrypt" argc:2 a:value b:key c:0 out:&nHid]) {
                return NO;
            }

            int32_t nSum = 0, nHon = 0, nKInt = 0, nMv = 0, nMir = 0;
            BOOL okc = YES;
            okc = okc && [self callStaticInt:klass name:"ComputeValueChecksum" argc:3 a:value b:key c:nHid out:&nSum];
            okc = okc && [self callStaticInt:klass name:"ComputeHoneypot" argc:3 a:value b:key c:nHid out:&nHon];
            okc = okc && [self callStaticInt:klass name:"ComputeKeyIntegrity" argc:2 a:key b:nHid c:0 out:&nKInt];
            okc = okc && [self callStaticInt:klass name:"ComputeMirrorValue" argc:3 a:value b:key c:nHid out:&nMv];
            okc = okc && [self callStaticInt:klass name:"ComputeMirrorChecksum" argc:3 a:nMv b:key c:nHid out:&nMir];
            if (!okc) {
                XYZTrace(@"  hardened obscured: encoder computation failed");
                return NO;
            }

            // ---- 3. write the struct in place ------------------------------
            // il2cpp_field_set_value never returns on this field (proved by the
            // v40.0.56 raw trace). The struct holds only int32/byte members, so
            // copying at the field's real offset is a plain memcpy with no GC
            // write barrier and no runtime call.
            if (!p_field_get_offset) return NO;
            size_t dstOff = p_field_get_offset(field);
            if (dstOff == (size_t)-1 || vsize == 0 || vsize > 128) {
                XYZTrace(@"  hardened obscured: bad dst offset=%zu vsize=%u", dstOff, vsize);
                return NO;
            }
            uint8_t nb[128];
            memcpy(nb, raw, vsize);
            *(int32_t *)(nb + 0) = nHid;
            *(int32_t *)(nb + (oKInt - base)) = nKInt;
            *(int32_t *)(nb + (oSum - base)) = nSum;
            *(int32_t *)(nb + (oHon - base)) = nHon;
            *(int32_t *)(nb + (oMir - base)) = nMir;
            // `obj` is a class instance everywhere this is used; if it ever is a
            // boxed struct, the field offset is relative to the unboxed data.
            uint8_t *boxData = (uint8_t *)obj;
            if (p_class_is_valuetype && p_object_get_class && p_object_unbox) {
                void *oc = p_object_get_class(obj);
                if (oc && p_class_is_valuetype(oc)) {
                    void *ub = p_object_unbox(obj);
                    if (ub) boxData = (uint8_t *)ub;
                }
            }
            memcpy(boxData + dstOff, nb, vsize);

            int32_t check = 0;
            void *b = p_field_get_value_object(field, obj);
            if (b && [self readIntFromObject:b value:&check] && check == value) {
                XYZTrace(@"  obscured write ok (hardened, key=%d enc=%d)", key, nHid);
                return YES;
            }

            memcpy(boxData + dstOff, raw, vsize);
            XYZTrace(@"  hardened readback=%d expected=%d (restored)", check, value);
            return NO;
        }

        // Plain ACTk-style struct: offsets come from the metadata, and the
        // decode is used to confirm the layout before anything is committed.
        static const size_t shifts[2] = { 0, 16 };
        if (oKey != (size_t)-1 && oHid != (size_t)-1) {
            for (int bi = 0; bi < 2; bi++) {
                size_t sh = shifts[bi];
                if (oKey < sh || oHid < sh) continue;
                size_t ko = oKey - sh, ho = oHid - sh;
                if ((ko % 4) || (ho % 4)) continue;
                if (ko + 4 > alloc || ho + 4 > alloc) continue;

                int32_t key = slots[ko / 4];
                int32_t hidden = slots[ho / 4];
                BOOL enc = (key != 0 && (hidden ^ key) == curVal);
                BOOL plain = (key == 0 && hidden == curVal);
                if (!enc && !plain) continue;

                XYZTrace(@"  obscured layout shift=%zu key@%zu hidden@%zu key=%d hidden=%d cur=%d vsize=%u isize=%u",
                         sh, ko, ho, key, hidden, curVal, vsize, isize);

                slots[ho / 4] = enc ? (value ^ key) : value;

                size_t fo = (size_t)-1;
                int32_t origFake = 0;
                BOOL syncFake = NO;
                if (oFake != (size_t)-1 && oFake >= sh && ((oFake - sh) % 4) == 0) {
                    size_t cand = (oFake - sh) / 4;
                    if (cand * 4 + 4 <= alloc) {
                        fo = cand;
                        origFake = slots[fo];
                        if (origFake == curVal) { slots[fo] = value; syncFake = YES; }
                    }
                }

                p_field_set_value(field, obj, s);
                int32_t check = 0;
                void *b = p_field_get_value_object(field, obj);
                if (b && [self readIntFromObject:b value:&check] && check == value) {
                    XYZTrace(@"  obscured write ok shift=%zu key=%d", sh, key);
                    return YES;
                }
                // Roll back to the exact bytes we found.
                slots[ho / 4] = hidden;
                if (syncFake) slots[fo] = origFake;
                p_field_set_value(field, obj, s);
                XYZTrace(@"  obscured read-back mismatch (%d) shift=%zu", check, sh);
            }
        }

        // Nothing verified: put the object back exactly as we found it.
        p_field_set_value(field, obj, s);

        // Layout not understood: dump everything so the next trace is decisive.
        XYZTrace(@"  obscured write unsupported decoded=%d vsize=%u isize=%u", curVal, vsize, isize);
        if (p_class_get_fields) {
            void *iter = NULL;
            int nf = 0;
            while (nf++ < 32) {
                void *f = p_class_get_fields(klass, &iter);
                if (!f) break;
                const char *fn = p_field_get_name ? p_field_get_name(f) : "?";
                size_t fo2 = p_field_get_offset ? p_field_get_offset(f) : (size_t)-1;
                const char *tn2 = (p_field_get_type && p_type_get_name)
                    ? p_type_get_name(p_field_get_type(f)) : "?";
                XYZTrace(@"    fld %s off=%zu type=%s", fn, fo2, tn2);
                // Print the raw int under both offset conventions so the next
                // trace is conclusive even if we still have to change approach.
                if (tn2 && strcmp(tn2, "System.Int32") == 0) {
                    if (fo2 != (size_t)-1 && fo2 + 4 <= alloc)
                        XYZTrace(@"      int@%zu = %d", fo2, slots[fo2 / 4]);
                    if (fo2 != (size_t)-1 && fo2 >= 16 && fo2 - 16 + 4 <= alloc)
                        XYZTrace(@"      int@%zu = %d (shift16)", fo2 - 16, slots[(fo2 - 16) / 4]);
                }
            }
        }
        int nslots = (int)((isize ? isize : (vsize ? vsize : 16)) / 4);
        if (nslots > 10) nslots = 10;
        if (nslots < 1) nslots = 1;
        for (int i = 0; i < nslots; i++) XYZTrace(@"    [%d]=%d", i, slots[i]);
        return NO;
    }

    // Field writes go through the running class. The reference mod calls
    // il2cpp_runtime_class_init before every write for the same reason: on this
    // build a field write into a type whose static constructor has not run yet
    // can stall inside the runtime, which is exactly the hang the earlier
    // versions hit. It is a no-op once the class is initialised.
    if (p_runtime_class_init && p_object_get_class) {
        void *ownerClass = p_object_get_class(obj);
        if (ownerClass) p_runtime_class_init(ownerClass);
    }

    void *boxed = [self boxInt:value forFieldType:type];
    if (!boxed) return NO;
    void *raw = p_object_unbox ? p_object_unbox(boxed) : NULL;
    if (raw) {
        p_field_set_value(field, obj, raw);
    } else {
        void *ptr = boxed;
        p_field_set_value(field, obj, &ptr);
    }
    return YES;
}

+ (void *)boxInt:(int32_t)value forFieldType:(void *)type {
    void *klass = XYZI2ClassOfType(type);
    if (!klass) return NULL;
    NSString *name = XYZI2ClassName(klass);
    int32_t v = value;
    if ([name isEqualToString:@"Int32"]) {
        return p_value_box ? p_value_box(klass, &v) : NULL;
    }
    if ([name containsString:@"ObscuredInt"]) {
        // Deliberately unsupported: invoking op_Implicit towards ObscuredInt is
        // what froze the game. ObscuredInt fields go through writeIntField,
        // which patches the live struct instead.
        return NULL;
    }
    if ([name isEqualToString:@"Single"]) {
        float f = (float)value;
        return p_value_box ? p_value_box(klass, &f) : NULL;
    }
    if ([name isEqualToString:@"Int64"]) {
        int64_t l = (int64_t)value;
        return p_value_box ? p_value_box(klass, &l) : NULL;
    }
    if ([name isEqualToString:@"Boolean"]) {
        uint8_t b = value ? 1 : 0;
        return p_value_box ? p_value_box(klass, &b) : NULL;
    }
    return NULL;
}

// Same, but the single parameter must also have the given class name. Needed
// because this game's ObscuredInt declares several op_Implicit overloads that
// all return ObscuredInt; invoking the wrong one feeds it a bogus pointer.
+ (void *)implicitOfClass:(void *)klass returning:(const char *)returnName param:(const char *)paramName {
    if (!klass || !p_class_get_methods || !returnName || !paramName) return NULL;
    NSString *wantRet = [NSString stringWithUTF8String:returnName];
    NSString *wantPar = [NSString stringWithUTF8String:paramName];
    void *iter = NULL;
    while (YES) {
        void *m = p_class_get_methods(klass, &iter);
        if (!m) break;
        const char *mn = p_method_get_name ? p_method_get_name(m) : NULL;
        if (!mn) continue;
        if (strcmp(mn, "op_Implicit") != 0 && strcmp(mn, "op_Explicit") != 0) continue;
        if (p_method_get_param_count && p_method_get_param_count(m) != 1) continue;
        void *retClass = XYZI2ClassOfType(p_method_get_return_type(m));
        if (!retClass || ![XYZI2ClassName(retClass) isEqualToString:wantRet]) continue;
        void *parClass = XYZI2ClassOfType(p_method_get_param(m, 0));
        if (!parClass || ![XYZI2ClassName(parClass) isEqualToString:wantPar]) continue;
        return m;
    }
    return NULL;
}

// Finds a static op_Implicit/op_Explicit on `klass` whose return class name
// equals `returnName` (e.g. "Int32" or "ObscuredInt").
+ (void *)implicitOfClass:(void *)klass returning:(const char *)returnName {
    if (!klass || !p_class_get_methods || !returnName) return NULL;
    NSString *want = [NSString stringWithUTF8String:returnName];
    void *iter = NULL;
    while (YES) {
        void *m = p_class_get_methods(klass, &iter);
        if (!m) break;
        const char *mn = p_method_get_name ? p_method_get_name(m) : NULL;
        if (!mn) continue;
        if (strcmp(mn, "op_Implicit") != 0 && strcmp(mn, "op_Explicit") != 0) continue;
        if (p_method_get_param_count && p_method_get_param_count(m) != 1) continue;
        void *retType = p_method_get_return_type ? p_method_get_return_type(m) : NULL;
        void *retClass = XYZI2ClassOfType(retType);
        if (retClass && [XYZI2ClassName(retClass) isEqualToString:want]) return m;
    }
    return NULL;
}

#pragma mark - Diagnostics

+ (NSString *)classNameOf:(void *)obj {
    if (!obj || !p_object_get_class) return @"";
    return XYZI2ClassName(p_object_get_class(obj));
}

+ (NSString *)classSummary:(void *)klass {
    if (!klass) return @"(class not found)\n";
    return [NSString stringWithFormat:@"class %@\nmethods=%d\n%@%@",
            XYZI2ClassName(klass),
            [self methodCount:klass],
            [self fieldsSummary:klass],
            [self methodsSummary:klass]];
}

+ (int)methodCount:(void *)klass {
    if (!klass || !p_class_get_methods) return 0;
    void *iter = NULL;
    int n = 0;
    while (p_class_get_methods(klass, &iter) && n < 2000) n++;
    return n;
}

+ (NSString *)fieldsSummary:(void *)klass {
    if (!klass || !p_class_get_fields) return @"  (no fields api)\n";
    NSMutableString *out = [NSMutableString stringWithString:@"  fields:\n"];
    void *iter = NULL;
    int n = 0;
    while (n < 300) {
        void *f = p_class_get_fields(klass, &iter);
        if (!f) break;
        const char *fn = p_field_get_name ? p_field_get_name(f) : "?";
        void *ft = p_field_get_type ? p_field_get_type(f) : NULL;
        const char *tn = (ft && p_type_get_name) ? p_type_get_name(ft) : "?";
        size_t off = (p_field_get_offset && !XYZI2FieldIsStatic(f)) ? p_field_get_offset(f) : 0;
        [out appendFormat:@"    %s%s @%zu : %s\n", fn,
                          XYZI2FieldIsStatic(f) ? " [static]" : "", off, tn];
        n++;
    }
    return out;
}

+ (NSString *)methodsSummary:(void *)klass {
    if (!klass || !p_class_get_methods) return @"  (no methods api)\n";
    NSMutableString *out = [NSMutableString stringWithString:@"  methods:\n"];
    void *iter = NULL;
    int n = 0;
    while (n < 400) {
        void *m = p_class_get_methods(klass, &iter);
        if (!m) break;
        const char *mn = p_method_get_name ? p_method_get_name(m) : "?";
        uint32_t argc = p_method_get_param_count ? p_method_get_param_count(m) : 0;
        void *rt = p_method_get_return_type ? p_method_get_return_type(m) : NULL;
        const char *rn = (rt && p_type_get_name) ? p_type_get_name(rt) : "?";
        [out appendFormat:@"    %s%s/%u -> %s\n", mn, XYZI2MethodIsStatic(m) ? " [static]" : "", argc, rn];
        n++;
    }
    return out;
}

+ (NSString *)valuesSummaryFor:(void *)obj class:(void *)klass {
    if (!obj || !klass || !p_class_get_fields) return @"  (no values)\n";
    NSMutableString *out = [NSMutableString string];
    void *iter = NULL;
    int n = 0;
    while (n < 300) {
        void *f = p_class_get_fields(klass, &iter);
        if (!f) break;
        if (XYZI2FieldIsStatic(f)) { n++; continue; }
        const char *fn = p_field_get_name ? p_field_get_name(f) : "?";
        void *v = p_field_get_value_object ? p_field_get_value_object(f, obj) : NULL;
        if (!v) { n++; continue; }
        int32_t iv = 0;
        if ([self readIntFromObject:v value:&iv]) {
            [out appendFormat:@"    %s = %d\n", fn, iv];
        } else {
            void *vk = p_object_get_class(v);
            NSString *vn = XYZI2ClassName(vk);
            if ([vn isEqualToString:@"String"] && p_string_length && p_string_chars) {
                uint32_t len = p_string_length(v);
                uint16_t *chars = p_string_chars(v);
                NSString *s = chars ? [NSString stringWithCharacters:chars length:len] : @"";
                [out appendFormat:@"    %s = \"%@\"\n", fn, s];
            } else {
                [out appendFormat:@"    %s : %@\n", fn, vn];
            }
        }
        n++;
    }
    return out;
}

#pragma mark - Diagnostics-only read helpers

+ (void *)fieldObjectNamed:(NSString *)name on:(void *)obj {
    if (!name || !obj || !p_object_get_class || !p_class_get_field_from_name) return NULL;
    void *klass = p_object_get_class(obj);
    if (!klass) return NULL;
    void *field = p_class_get_field_from_name(klass, name.UTF8String);
    if (!field || XYZI2FieldIsStatic(field)) return NULL;
    return p_field_get_value_object ? p_field_get_value_object(field, obj) : NULL;
}

+ (BOOL)isArrayObject:(void *)obj {
    if (!obj) return NO;
    NSString *cn = [self classNameOf:obj];
    return [cn hasSuffix:@"[]"];
}

+ (BOOL)readInt64FromObject:(void *)boxed value:(int64_t *)value {
    if (!boxed || !value || !p_object_get_class || !p_object_unbox) return NO;
    void *klass = p_object_get_class(boxed);
    NSString *name = XYZI2ClassName(klass);
    if ([name isEqualToString:@"Int64"]) {
        void *raw = p_object_unbox(boxed);
        if (!raw) return NO;
        *value = *(int64_t *)raw;
        return YES;
    }
    int32_t v = 0;
    if ([self readIntFromObject:boxed value:&v]) { *value = v; return YES; }
    return NO;
}

+ (BOOL)readInt64Member:(void *)obj names:(NSArray<NSString *> *)names value:(int64_t *)value used:(NSString * _Nullable * _Nullable)used {
    if (value) *value = 0;
    void *klass = p_object_get_class(obj);
    if (!klass) return NO;
    for (NSString *name in names) {
        void *getter = p_class_get_method_from_name(klass, [@"get_" stringByAppendingString:name].UTF8String, 0);
        if (getter) {
            void *exc = NULL;
            void *v = p_runtime_invoke(getter, obj, NULL, &exc);
            if (!exc && v && [self readInt64FromObject:v value:value]) {
                if (used) *used = [name stringByAppendingString:@"(get)"];
                return YES;
            }
        }
        void *field = p_class_get_field_from_name(klass, name.UTF8String);
        if (field && !XYZI2FieldIsStatic(field)) {
            void *v = p_field_get_value_object ? p_field_get_value_object(field, obj) : NULL;
            if (v && [self readInt64FromObject:v value:value]) {
                if (used) *used = name;
                return YES;
            }
        }
    }
    return NO;
}

+ (void *)staticMemberOfClass:(void *)klass names:(NSArray<NSString *> *)names used:(NSString * _Nullable * _Nullable)used {
    if (!klass) return NULL;
    for (NSString *name in names) {
        void *field = p_class_get_field_from_name(klass, name.UTF8String);
        if (field && XYZI2FieldIsStatic(field) && p_field_static_get_value) {
            void *v = NULL;
            p_field_static_get_value(field, &v);
            if (v) {
                if (used) *used = [name stringByAppendingString:@"(field)"];
                return v;
            }
        }
        void *getter = p_class_get_method_from_name(klass, [@"get_" stringByAppendingString:name].UTF8String, 0);
        if (getter && XYZI2MethodIsStatic(getter)) {
            void *exc = NULL;
            void *v = p_runtime_invoke(getter, NULL, NULL, &exc);
            if (!exc && v) {
                if (used) *used = [name stringByAppendingString:@"(getter)"];
                return v;
            }
        }
    }
    return NULL;
}

+ (BOOL)readStaticIntOfClass:(void *)klass names:(NSArray<NSString *> *)names value:(int32_t *)value used:(NSString * _Nullable * _Nullable)used {
    if (value) *value = 0;
    if (!klass) return NO;
    for (NSString *name in names) {
        void *field = p_class_get_field_from_name(klass, name.UTF8String);
        if (field && XYZI2FieldIsStatic(field) && p_field_static_get_value && p_field_get_type && p_type_get_name) {
            void *pt = p_field_get_type(field);
            const char *tn = p_type_get_name(pt);
            void *pk = XYZI2ClassOfType(pt);
            BOOL isInt = (tn && strstr(tn, "Int32") != NULL) ||
                         (pk && p_class_is_enum && p_class_is_enum(pk));
            if (isInt) {
                int32_t v = 0;
                p_field_static_get_value(field, &v);
                *value = v;
                if (used) *used = [name stringByAppendingString:@"(field)"];
                return YES;
            }
        }
        void *getter = p_class_get_method_from_name(klass, [@"get_" stringByAppendingString:name].UTF8String, 0);
        if (getter && XYZI2MethodIsStatic(getter)) {
            void *exc = NULL;
            void *res = p_runtime_invoke(getter, NULL, NULL, &exc);
            if (!exc && res && [self readIntFromObject:res value:value]) {
                if (used) *used = [name stringByAppendingString:@"(getter)"];
                return YES;
            }
        }
    }
    return NO;
}

+ (NSArray<NSString *> *)methodNamesOfClass:(void *)klass containing:(NSString * _Nullable)fragment {
    NSMutableArray<NSString *> *res = [NSMutableArray array];
    if (!klass || !p_class_get_methods) return res;
    void *iter = NULL;
    int n = 0;
    while (n < 2000) {
        void *m = p_class_get_methods(klass, &iter);
        if (!m) break;
        const char *mn = p_method_get_name ? p_method_get_name(m) : NULL;
        if (mn) {
            NSString *s = [NSString stringWithUTF8String:mn];
            if (s && (!fragment || [s localizedCaseInsensitiveContainsString:fragment])) [res addObject:s];
        }
        n++;
    }
    return res;
}

+ (uint32_t)valueSizeOfClass:(void *)klass {
    if (!klass || !p_class_value_size) return 0;
    uint32_t align = 0;
    uint32_t sz = p_class_value_size(klass, &align);
    if (sz == 0) sz = align;
    return sz;
}

+ (size_t)fieldOffsetNamed:(NSString *)name onClass:(void *)klass {
    if (!name || !klass || !p_class_get_field_from_name || !p_field_get_offset) return (size_t)-1;
    void *f = p_class_get_field_from_name(klass, name.UTF8String);
    if (!f) return (size_t)-1;
    return p_field_get_offset(f);
}

#pragma mark - M1b-0 probe helpers (read-only)

static NSString *XYZI2TypeLabel(void *type) {
    if (!type) return @"?";
    const char *tn = p_type_get_name ? p_type_get_name(type) : NULL;
    if (tn) return @(tn);
    void *c = XYZI2ClassOfType(type);
    return c ? XYZI2ClassName(c) : @"?";
}

static int XYZI2FieldWidthOfType(void *type) {
    if (!type) return 0;
    NSString *s = XYZI2TypeLabel(type);
    if (!s) return 0;
    if ([s containsString:@"&"] || [s containsString:@"*"]) return (int)sizeof(void *);
    if ([s hasSuffix:@"Boolean"] || [s hasSuffix:@"Byte"] || [s hasSuffix:@"SByte"]) return 1;
    if ([s hasSuffix:@"Int16"] || [s hasSuffix:@"UInt16"] || [s hasSuffix:@"Char"]) return 2;
    if ([s hasSuffix:@"Int32"] || [s hasSuffix:@"UInt32"] || [s hasSuffix:@"Single"]) return 4;
    if ([s hasSuffix:@"Int64"] || [s hasSuffix:@"UInt64"] || [s hasSuffix:@"Double"]) return 8;
    void *c = XYZI2ClassOfType(type);
    if (c && p_class_is_enum && p_class_is_enum(c)) return 4;
    return 0;
}

static NSString *XYZI2FormatMethod(void *m) {
    if (!m) return @"(null)";
    const char *mn = p_method_get_name ? p_method_get_name(m) : NULL;
    uint32_t argc = p_method_get_param_count ? p_method_get_param_count(m) : 0;
    NSMutableString *out = [NSMutableString stringWithFormat:@"%s%s/",
                            XYZI2MethodIsStatic(m) ? "[static] " : "", mn ? mn : "?"];
    [out appendFormat:@"%u(", argc];
    for (uint32_t i = 0; i < argc && i < 8; i++) {
        void *pt = p_method_get_param ? p_method_get_param(m, i) : NULL;
        const char *pn = p_method_get_param_name ? p_method_get_param_name(m, i) : NULL;
        if (i) [out appendString:@", "];
        [out appendString:XYZI2TypeLabel(pt)];
        if (pn && *pn) [out appendFormat:@" %s", pn];
    }
    [out appendString:@") -> "];
    void *rt = p_method_get_return_type ? p_method_get_return_type(m) : NULL;
    [out appendString:XYZI2TypeLabel(rt)];
    return out;
}

static BOOL XYZI2TypeIsExactInt32(void *type) {
    if (!type) return NO;
    const char *tn = p_type_get_name ? p_type_get_name(type) : NULL;
    if (tn) {
        NSString *s = @(tn);
        if ([s isEqualToString:@"System.Int32"] || [s isEqualToString:@"Int32"]) return YES;
        if ([s containsString:@"&"] || [s containsString:@"*"] || [s containsString:@"Nullable"] ||
            [s containsString:@"[]"]) return NO;
    }
    void *c = XYZI2ClassOfType(type);
    return c && [XYZI2ClassName(c) isEqualToString:@"Int32"] && (!tn || !strstr(tn, "&"));
}

+ (NSString *)qualifiedClassNameOfClass:(void *)klass {
    if (!klass) return @"?";
    const char *ns = p_class_get_namespace ? p_class_get_namespace(klass) : NULL;
    const char *nm = p_class_get_name ? p_class_get_name(klass) : NULL;
    if (nm && ns && *ns) return [NSString stringWithFormat:@"%s.%s", ns, nm];
    return nm ? @(nm) : @"?";
}

+ (NSString *)imageNameOfClass:(void *)klass {
    if (!klass || !p_class_get_image || !p_image_get_name) return @"?";
    void *img = p_class_get_image(klass);
    if (!img) return @"?";
    const char *n = p_image_get_name(img);
    return n ? @(n) : @"?";
}

+ (NSString *)typeNameOfFieldNamed:(NSString *)name onClass:(void *)klass {
    if (!name || !klass || !p_class_get_field_from_name || !p_field_get_type || !p_type_get_name) return nil;
    void *f = p_class_get_field_from_name(klass, name.UTF8String);
    if (!f) return nil;
    const char *tn = p_type_get_name(p_field_get_type(f));
    return tn ? @(tn) : nil;
}

+ (BOOL)methodIsStatic:(void *)klass name:(const char *)name argc:(int)argc {
    if (!klass || !name || !p_class_get_method_from_name) return NO;
    void *m = p_class_get_method_from_name(klass, name, argc);
    return m ? XYZI2MethodIsStatic(m) : NO;
}

+ (NSString *)fullSignatureOfMethodNamed:(const char *)name argc:(int)argc onClass:(void *)klass {
    if (!klass || !name || !p_class_get_method_from_name) return @"(class missing)";
    void *m = p_class_get_method_from_name(klass, name, argc);
    return m ? XYZI2FormatMethod(m) : @"(missing)";
}

+ (NSString *)returnTypeNameOfMethodNamed:(const char *)name argc:(int)argc onClass:(void *)klass {
    if (!klass || !name || !p_class_get_method_from_name) return @"(class missing)";
    void *m = p_class_get_method_from_name(klass, name, argc);
    if (!m) return @"(missing)";
    void *rt = p_method_get_return_type ? p_method_get_return_type(m) : NULL;
    return XYZI2TypeLabel(rt);
}

+ (NSArray<NSString *> *)signaturesOfMethodsOnClass:(void *)klass
                                         containing:(NSString *)fragment
                                              limit:(NSInteger)limit
                                              total:(NSInteger *)total {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    NSInteger totalN = 0;
    if (!klass || !p_class_get_methods || limit <= 0) {
        if (total) *total = 0;
        return out;
    }
    void *iter = NULL;
    int n = 0;
    while (n++ < 2000) {
        void *m = p_class_get_methods(klass, &iter);
        if (!m) break;
        const char *mn = p_method_get_name ? p_method_get_name(m) : NULL;
        if (!mn) continue;
        NSString *s = @(mn);
        if (fragment.length && ![s localizedCaseInsensitiveContainsString:fragment]) continue;
        totalN++;
        if ((NSInteger)out.count < limit) [out addObject:XYZI2FormatMethod(m)];
    }
    if (total) *total = totalN;
    return out;
}

+ (NSArray<NSString *> *)signaturesOfOverloadsNamed:(const char *)name onClass:(void *)klass {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    if (!klass || !name || !p_class_get_methods) return out;
    void *iter = NULL;
    int n = 0;
    while (n++ < 2000) {
        void *m = p_class_get_methods(klass, &iter);
        if (!m) break;
        const char *mn = p_method_get_name ? p_method_get_name(m) : NULL;
        if (mn && strcmp(mn, name) == 0) [out addObject:XYZI2FormatMethod(m)];
    }
    return out;
}

+ (BOOL)class:(void *)superClass isAssignableFrom:(void *)subClass {
    if (!superClass || !subClass) return NO;
    if (superClass == subClass) return YES;
    if (p_class_is_assignable_from) return p_class_is_assignable_from(superClass, subClass) != 0;
    return NO;
}

+ (NSData *)rawValueDataOfBoxed:(void *)boxed {
    if (!boxed || !p_object_get_class || !p_object_unbox || !p_class_value_size) return nil;
    void *klass = p_object_get_class(boxed);
    if (!klass || !p_class_is_valuetype || !p_class_is_valuetype(klass)) return nil;
    uint32_t sz = [self valueSizeOfClass:klass];
    if (sz == 0 || sz > 512) return nil;
    void *raw = p_object_unbox(boxed);
    if (!raw) return nil;
    return [NSData dataWithBytes:raw length:sz];
}

+ (size_t)valueBaseOffsetForClass:(void *)klass vsize:(uint32_t *)outVSize {
    if (!klass || !p_class_get_fields || !p_field_get_offset) return (size_t)-1;
    uint32_t vs = [self valueSizeOfClass:klass];
    if (outVSize) *outVSize = vs;
    if (vs == 0 || vs > 512) return (size_t)-1;
    size_t minOff = (size_t)-1;
    BOOL fits16 = YES, any = NO;
    void *iter = NULL;
    int n = 0;
    while (n++ < 300) {
        void *f = p_class_get_fields(klass, &iter);
        if (!f) break;
        if (XYZI2FieldIsStatic(f)) continue;
        size_t off = p_field_get_offset(f);
        if (off == (size_t)-1) continue;
        any = YES;
        if (off < minOff) minOff = off;
        int w = XYZI2FieldWidthOfType(p_field_get_type ? p_field_get_type(f) : NULL);
        if (w > 0 && (off < 16 || off - 16 + (size_t)w > vs)) fits16 = NO;
    }
    if (!any) return (size_t)-1;
    if (fits16) return 16;
    if (minOff != (size_t)-1 && minOff >= 8) {
        BOOL fits = YES;
        iter = NULL; n = 0;
        while (n++ < 300) {
            void *f = p_class_get_fields(klass, &iter);
            if (!f) break;
            if (XYZI2FieldIsStatic(f)) continue;
            size_t off = p_field_get_offset(f);
            int w = XYZI2FieldWidthOfType(p_field_get_type ? p_field_get_type(f) : NULL);
            if (w > 0 && (off < minOff || off - minOff + (size_t)w > vs)) { fits = NO; break; }
        }
        if (fits) return minOff;
    }
    return (size_t)-1;
}

+ (NSString *)layoutSummaryOfClass:(void *)klass {
    if (!klass || !p_class_get_fields) return @"  (no fields api)\n";
    uint32_t vs = 0;
    size_t base = [self valueBaseOffsetForClass:klass vsize:&vs];
    NSMutableString *out = [NSMutableString stringWithFormat:
        @"layout class=%@ (%@) ptr=%p vsize=%u base=%zd\n",
        [self qualifiedClassNameOfClass:klass], [self imageNameOfClass:klass],
        klass, vs, (ssize_t)base];
    void *iter = NULL;
    int n = 0;
    while (n++ < 300) {
        void *f = p_class_get_fields(klass, &iter);
        if (!f) break;
        const char *fn = p_field_get_name ? p_field_get_name(f) : "?";
        void *ft = p_field_get_type ? p_field_get_type(f) : NULL;
        size_t off = (p_field_get_offset && !XYZI2FieldIsStatic(f)) ? p_field_get_offset(f) : (size_t)-1;
        int w = XYZI2FieldWidthOfType(ft);
        [out appendFormat:@"  %s%s meta@%zd rel@%zd width=%d type=%@\n", fn,
                          XYZI2FieldIsStatic(f) ? " [static]" : "",
                          (ssize_t)off,
                          (off != (size_t)-1 && base != (size_t)-1) ? (ssize_t)(off - base) : (ssize_t)-1,
                          w, XYZI2TypeLabel(ft)];
    }
    return out;
}

+ (NSArray<NSString *> *)rawFieldsDecodedOfBoxed:(void *)boxed {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    if (!p_field_get_offset) return @[@"(no field offset api)"];
    NSData *data = [self rawValueDataOfBoxed:boxed];
    if (!data) return @[@"(raw data unavailable)"];
    void *klass = p_object_get_class(boxed);
    uint32_t vs = 0;
    size_t base = [self valueBaseOffsetForClass:klass vsize:&vs];
    if (base == (size_t)-1) return @[@"(value base offset unknown)"];
    const uint8_t *bytes = (const uint8_t *)data.bytes;
    void *iter = NULL;
    int n = 0;
    while (n++ < 300) {
        void *f = p_class_get_fields(klass, &iter);
        if (!f) break;
        if (XYZI2FieldIsStatic(f)) continue;
        const char *fn = p_field_get_name ? p_field_get_name(f) : "?";
        void *ft = p_field_get_type ? p_field_get_type(f) : NULL;
        size_t off = p_field_get_offset(f);
        if (off == (size_t)-1 || off < base) continue;
        size_t rel = off - base;
        int w = XYZI2FieldWidthOfType(ft);
        NSString *tl = XYZI2TypeLabel(ft);
        if (w <= 0 || rel + (size_t)w > data.length) {
            [out addObject:[NSString stringWithFormat:@"%s meta@%zu rel@%zu %@ (width %d out of range)",
                            fn, off, rel, tl, w]];
            continue;
        }
        const uint8_t *p = bytes + rel;
        if (w == 1) {
            [out addObject:[NSString stringWithFormat:@"%s meta@%zu rel@%zu %@ = %u",
                            fn, off, rel, tl, (unsigned)*p]];
        } else if (w == 2) {
            uint16_t v; memcpy(&v, p, 2);
            [out addObject:[NSString stringWithFormat:@"%s meta@%zu rel@%zu %@ = %u", fn, off, rel, tl, (unsigned)v]];
        } else if (w == 4) {
            if ([tl containsString:@"Single"]) {
                float v; memcpy(&v, p, 4);
                [out addObject:[NSString stringWithFormat:@"%s meta@%zu rel@%zu %@ = %.7g", fn, off, rel, tl, v]];
            } else if ([tl containsString:@"UInt32"]) {
                uint32_t v; memcpy(&v, p, 4);
                [out addObject:[NSString stringWithFormat:@"%s meta@%zu rel@%zu %@ = %u", fn, off, rel, tl, v]];
            } else {
                int32_t v; memcpy(&v, p, 4);
                [out addObject:[NSString stringWithFormat:@"%s meta@%zu rel@%zu %@ = %d", fn, off, rel, tl, v]];
            }
        } else if (w == 8) {
            if ([tl containsString:@"Double"]) {
                double v; memcpy(&v, p, 8);
                [out addObject:[NSString stringWithFormat:@"%s meta@%zu rel@%zu %@ = %.10g", fn, off, rel, tl, v]];
            } else {
                long long v; memcpy(&v, p, 8);
                [out addObject:[NSString stringWithFormat:@"%s meta@%zu rel@%zu %@ = %lld", fn, off, rel, tl, v]];
            }
        } else {
            NSMutableString *hx = [NSMutableString string];
            for (int i = 0; i < w && i < 16; i++) [hx appendFormat:@"%02x", p[i]];
            [out addObject:[NSString stringWithFormat:@"%s meta@%zu rel@%zu %@ hex=%s",
                            fn, off, rel, tl, hx.UTF8String]];
        }
    }
    return out;
}

+ (BOOL)callStaticIntStrict:(void *)klass
                       name:(const char *)name
                      argc:(int)argc
                         a:(int32_t)a
                         b:(int32_t)b
                         c:(int32_t)c
                       out:(int32_t *)out
                    reason:(NSString **)reason {
    if (reason) *reason = nil;
    if (!klass || !name || !out || !p_class_get_methods || !p_runtime_invoke) {
        if (reason) *reason = @"api missing";
        return NO;
    }
    static const char *kAllowed[] = {
        "Decrypt", "Encrypt", "MaskCryptoKey", "UnmaskCryptoKey", "ComputeKeyIntegrity",
        "ComputeValueChecksum", "ComputeHoneypot", "ComputeMirrorValue",
        "ComputeMirrorChecksum", "ComputeStorageMask", "EncodeFakeValue", NULL
    };
    BOOL allowed = NO;
    for (int i = 0; kAllowed[i]; i++) if (strcmp(kAllowed[i], name) == 0) { allowed = YES; break; }
    if (!allowed) {
        if (reason) *reason = @"not in whitelist";
        return NO;
    }
    if (argc < 1 || argc > 3) {
        if (reason) *reason = @"argc out of range";
        return NO;
    }
    void *iter = NULL;
    void *found = NULL;
    int matches = 0;
    int scanned = 0;
    while (scanned++ < 2000) {
        void *m = p_class_get_methods(klass, &iter);
        if (!m) break;
        const char *mn = p_method_get_name ? p_method_get_name(m) : NULL;
        if (!mn || strcmp(mn, name) != 0) continue;
        if (!p_method_get_param_count || p_method_get_param_count(m) != (uint32_t)argc) continue;
        matches++;
        if (matches == 1) found = m;
    }
    if (matches == 0) {
        if (reason) *reason = [NSString stringWithFormat:@"missing %s/%d", name, argc];
        XYZTraceC("probe: %s/%d missing", name, argc);
        return NO;
    }
    if (matches != 1) {
        if (reason) *reason = [NSString stringWithFormat:@"%s/%d overloads=%d", name, argc, matches];
        XYZTraceC("probe: %s/%d overloads=%d refuse", name, argc, matches);
        return NO;
    }
    if (!XYZI2MethodIsStatic(found)) {
        if (reason) *reason = [NSString stringWithFormat:@"%s/%d not static", name, argc];
        XYZTraceC("probe: %s/%d not static refuse", name, argc);
        return NO;
    }
    void *rt = p_method_get_return_type ? p_method_get_return_type(found) : NULL;
    if (!XYZI2TypeIsExactInt32(rt)) {
        if (reason) *reason = [NSString stringWithFormat:@"%s/%d return %@ not Int32",
                               name, argc, XYZI2TypeLabel(rt)];
        XYZTraceC("probe: %s/%d return not Int32 refuse", name, argc);
        return NO;
    }
    for (int i = 0; i < argc; i++) {
        void *pt = p_method_get_param ? p_method_get_param(found, (uint32_t)i) : NULL;
        if (!XYZI2TypeIsExactInt32(pt)) {
            if (reason) *reason = [NSString stringWithFormat:@"%s/%d param%d %@ not Int32",
                                   name, argc, i, XYZI2TypeLabel(pt)];
            XYZTraceC("probe: %s/%d param%d not Int32 refuse", name, argc, i);
            return NO;
        }
    }
    int32_t vals[3] = { a, b, c };
    void *params[3] = { &vals[0], &vals[1], &vals[2] };
    XYZTraceC("probe: call %s/%d(%d,%d,%d)", name, argc, a, b, c);
    void *exc = NULL;
    void *r = p_runtime_invoke(found, NULL, params, &exc);
    XYZTraceC("probe: ret %s/%d exc=%d r=%p", name, argc, exc ? 1 : 0, r);
    if (exc || !r) {
        if (reason) *reason = [NSString stringWithFormat:@"%s/%d invoke failed exc=%d",
                               name, argc, exc ? 1 : 0];
        return NO;
    }
    int32_t v = 0;
    if (![self readIntFromObject:r value:&v]) {
        if (reason) *reason = [NSString stringWithFormat:@"%s/%d return not readable", name, argc];
        return NO;
    }
    *out = v;
    return YES;
}

#pragma mark - M1b-1 ACTk ObscuredFloat write (calibrated)

static BOOL XYZI2TypeIsExactSingle(void *type) {
    if (!type) return NO;
    const char *tn = p_type_get_name ? p_type_get_name(type) : NULL;
    if (tn) {
        NSString *s = @(tn);
        if ([s isEqualToString:@"System.Single"] || [s isEqualToString:@"Single"]) return YES;
        if ([s containsString:@"&"] || [s containsString:@"*"] ||
            [s containsString:@"Nullable"] || [s containsString:@"[]"]) return NO;
    }
    void *c = XYZI2ClassOfType(type);
    return c && [XYZI2ClassName(c) isEqualToString:@"Single"] && (!tn || !strstr(tn, "&"));
}

static void *XYZI2FindUniqueStaticMethod(void *klass, const char *name, int argc) {
    if (!klass || !name || !p_class_get_methods) return NULL;
    void *found = NULL;
    int matches = 0;
    void *iter = NULL;
    int scanned = 0;
    while (scanned++ < 2000) {
        void *m = p_class_get_methods(klass, &iter);
        if (!m) break;
        const char *mn = p_method_get_name ? p_method_get_name(m) : NULL;
        if (!mn || strcmp(mn, name) != 0) continue;
        if (!p_method_get_param_count || p_method_get_param_count(m) != (uint32_t)argc) continue;
        matches++;
        if (matches == 1) found = m;
    }
    if (matches != 1) return NULL;
    return XYZI2MethodIsStatic(found) ? found : NULL;
}

+ (BOOL)callStaticEncryptFloat:(void *)klass value:(float)value key:(int32_t)key
                           out:(int32_t *)out reason:(NSString **)reason {
    if (reason) *reason = nil;
    if (!klass || !out || !p_runtime_invoke) {
        if (reason) *reason = @"API 不可用";
        return NO;
    }
    void *m = XYZI2FindUniqueStaticMethod(klass, "Encrypt", 2);
    if (!m) {
        if (reason) *reason = @"Encrypt/2 缺失或重载不唯一/非 static";
        XYZTraceC("float: Encrypt/2 unavailable");
        return NO;
    }
    if (!XYZI2TypeIsExactInt32(p_method_get_return_type ? p_method_get_return_type(m) : NULL)) {
        if (reason) *reason = @"Encrypt/2 返回类型不是 System.Int32";
        return NO;
    }
    if (!XYZI2TypeIsExactSingle(p_method_get_param ? p_method_get_param(m, 0) : NULL) ||
        !XYZI2TypeIsExactInt32(p_method_get_param ? p_method_get_param(m, 1) : NULL)) {
        if (reason) *reason = @"Encrypt/2 参数类型不是 (System.Single, System.Int32)";
        return NO;
    }
    float fv = value;
    int32_t kv = key;
    void *params[2] = { &fv, &kv };
    XYZTraceC("float: call Encrypt(%.6g, %d)", (double)value, key);
    void *exc = NULL;
    void *r = p_runtime_invoke(m, NULL, params, &exc);
    XYZTraceC("float: ret Encrypt exc=%d r=%p", exc ? 1 : 0, r);
    if (exc || !r) {
        if (reason) *reason = @"Encrypt 调用失败/抛异常";
        return NO;
    }
    int32_t v = 0;
    if (![self readIntFromObject:r value:&v]) {
        if (reason) *reason = @"Encrypt 返回值不可读";
        return NO;
    }
    *out = v;
    return YES;
}

+ (BOOL)callStaticDecryptInt:(void *)klass hidden:(int32_t)hidden key:(int32_t)key
                         out:(float *)out reason:(NSString **)reason {
    if (reason) *reason = nil;
    if (!klass || !out || !p_runtime_invoke) {
        if (reason) *reason = @"API 不可用";
        return NO;
    }
    void *m = XYZI2FindUniqueStaticMethod(klass, "Decrypt", 2);
    if (!m) {
        if (reason) *reason = @"Decrypt/2 缺失或重载不唯一/非 static";
        XYZTraceC("float: Decrypt/2 unavailable");
        return NO;
    }
    if (!XYZI2TypeIsExactSingle(p_method_get_return_type ? p_method_get_return_type(m) : NULL)) {
        if (reason) *reason = @"Decrypt/2 返回类型不是 System.Single";
        return NO;
    }
    if (!XYZI2TypeIsExactInt32(p_method_get_param ? p_method_get_param(m, 0) : NULL) ||
        !XYZI2TypeIsExactInt32(p_method_get_param ? p_method_get_param(m, 1) : NULL)) {
        if (reason) *reason = @"Decrypt/2 参数类型不是 (System.Int32, System.Int32)";
        return NO;
    }
    int32_t hv = hidden;
    int32_t kv = key;
    void *params[2] = { &hv, &kv };
    XYZTraceC("float: call Decrypt(%d, %d)", hidden, key);
    void *exc = NULL;
    void *r = p_runtime_invoke(m, NULL, params, &exc);
    XYZTraceC("float: ret Decrypt exc=%d r=%p", exc ? 1 : 0, r);
    if (exc || !r) {
        if (reason) *reason = @"Decrypt 调用失败/抛异常";
        return NO;
    }
    float v = 0;
    if (![self readFloatFromObject:r value:&v]) {
        if (reason) *reason = @"Decrypt 返回值不可读";
        return NO;
    }
    *out = v;
    return YES;
}

// Shared precheck + live calibration for an ACTk.Runtime.ObscuredFloat field.
static BOOL XYZI2FloatPrepare(void *obj, NSString *name, NSString **reason,
                              void **outField, void **outVClass, uint32_t *outVSize,
                              NSData **outRaw, size_t *outRelHid,
                              int32_t *outKey, int32_t *outHid, float *outCur) {
    if (reason) *reason = nil;
#define XYZ_FAIL(...) do { if (reason) *reason = (__VA_ARGS__); return NO; } while (0)
    if (!obj || !name) XYZ_FAIL(@"参数为空");
    if (!p_object_get_class || !p_class_get_field_from_name || !p_field_get_value_object ||
        !p_field_get_offset || !p_object_unbox) XYZ_FAIL(@"IL2CPP API 不完整");
    void *klass = p_object_get_class(obj);
    void *field = p_class_get_field_from_name(klass, name.UTF8String);
    if (!field || XYZI2FieldIsStatic(field))
        XYZ_FAIL([NSString stringWithFormat:@"字段 %@ 不存在", name]);
    void *ft = p_field_get_type ? p_field_get_type(field) : NULL;
    void *fklass = XYZI2ClassOfType(ft);
    NSString *fname = fklass ? XYZI2ClassName(fklass) : nil;
    if (![fname isEqualToString:@"ObscuredFloat"] ||
        ![[XYZI2 imageNameOfClass:fklass] isEqualToString:@"ACTk.Runtime.dll"])
        XYZ_FAIL([NSString stringWithFormat:@"字段 %@ 类型为 %@，非 ACTk.Runtime.ObscuredFloat", name, fname ?: @"?"]);
    if (p_class_get_field_from_name(fklass, "keyMask") ||
        p_class_get_field_from_name(fklass, "valueChecksum") ||
        p_class_get_field_from_name(fklass, "keyIntegrity") ||
        p_class_get_field_from_name(fklass, "honeypot") ||
        p_class_get_field_from_name(fklass, "mirrorChecksum") ||
        p_class_get_field_from_name(fklass, "accessCounter") ||
        p_class_get_field_from_name(fklass, "flags"))
        XYZ_FAIL(@"ObscuredFloat 为加固版，未取证，拒绝写入");
    const char *need[] = { "currentCryptoKey", "hiddenValue", "hiddenValueOldByte4",
                           "inited", "fakeValue", "fakeValueActive", NULL };
    for (int i = 0; need[i]; i++) {
        if (!p_class_get_field_from_name(fklass, need[i]))
            XYZ_FAIL(@"ObscuredFloat 字段不完整（布局与 D0 取证不符）");
    }
    uint32_t vs = 0;
    size_t base = [XYZI2 valueBaseOffsetForClass:fklass vsize:&vs];
    if (base == (size_t)-1 || vs != 24) XYZ_FAIL(@"ObscuredFloat 结构大小不是 D0 取证的 24 字节");
    size_t offKey = p_field_get_offset(p_class_get_field_from_name(fklass, "currentCryptoKey"));
    size_t offHid = p_field_get_offset(p_class_get_field_from_name(fklass, "hiddenValue"));
    size_t offOld = p_field_get_offset(p_class_get_field_from_name(fklass, "hiddenValueOldByte4"));
    size_t offInit = p_field_get_offset(p_class_get_field_from_name(fklass, "inited"));
    size_t offFake = p_field_get_offset(p_class_get_field_from_name(fklass, "fakeValue"));
    size_t offAct = p_field_get_offset(p_class_get_field_from_name(fklass, "fakeValueActive"));
    if (offKey < base || offHid < base || offOld < base || offInit < base ||
        offFake < base || offAct < base)
        XYZ_FAIL(@"ObscuredFloat 字段偏移异常");
    size_t relKey = offKey - base, relHid = offHid - base, relOld = offOld - base;
    size_t relInit = offInit - base, relFake = offFake - base, relAct = offAct - base;
    if (relKey + 4 > vs || relHid + 4 > vs || relOld + 4 > vs || relInit + 1 > vs ||
        relFake + 4 > vs || relAct + 1 > vs)
        XYZ_FAIL(@"ObscuredFloat 字段超出结构大小");
    // Read raw bytes and check the flag fields BEFORE any decode operator call:
// inited=0 / fakeValueActive=1 structs must be refused without invoking decode.
    void *boxed = p_field_get_value_object(field, obj);
    if (!boxed) XYZ_FAIL(@"读取当前值失败");
    NSData *raw = [XYZI2 rawValueDataOfBoxed:boxed];
    if (!raw || raw.length != vs) XYZ_FAIL(@"原始结构读取失败");
    const uint8_t *b = (const uint8_t *)raw.bytes;
    if (b[relInit] == 0) XYZ_FAIL(@"ObscuredFloat inited=0，拒绝写入");
    if (b[relAct] != 0) XYZ_FAIL(@"ObscuredFloat fakeValueActive=1，拒绝写入");
    if (b[relOld] || b[relOld + 1] || b[relOld + 2] || b[relOld + 3])
        XYZ_FAIL(@"ObscuredFloat hiddenValueOldByte4 非 0，拒绝写入");
    float cur = 0;
    if (![XYZI2 readFloatFromObject:boxed value:&cur]) XYZ_FAIL(@"当前值解码失败");
    int32_t key = 0, hid = 0;
    memcpy(&key, b + relKey, 4);
    memcpy(&hid, b + relHid, 4);
    int32_t encCur = 0;
    float decCur = 0;
    NSString *rsn = nil;
    if (![XYZI2 callStaticEncryptFloat:fklass value:cur key:key out:&encCur reason:&rsn])
        XYZ_FAIL([NSString stringWithFormat:@"Encrypt 标定失败：%@", rsn ?: @"?"]);
    if (encCur != hid)
        XYZ_FAIL([NSString stringWithFormat:@"Encrypt(当前值,key)=%d 与 hiddenValue=%d 不一致", encCur, hid]);
    if (![XYZI2 callStaticDecryptInt:fklass hidden:hid key:key out:&decCur reason:&rsn])
        XYZ_FAIL([NSString stringWithFormat:@"Decrypt 标定失败：%@", rsn ?: @"?"]);
    uint32_t cb = 0, db = 0;
    memcpy(&cb, &cur, 4);
    memcpy(&db, &decCur, 4);
    if (cb != db)
        XYZ_FAIL([NSString stringWithFormat:@"Decrypt(hidden,key) 与原值不一致（%08x vs %08x）", db, cb]);
    if (outField) *outField = field;
    if (outVClass) *outVClass = fklass;
    if (outVSize) *outVSize = vs;
    if (outRaw) *outRaw = raw;
    if (outRelHid) *outRelHid = relHid;
    if (outKey) *outKey = key;
    if (outHid) *outHid = hid;
    if (outCur) *outCur = cur;
    return YES;
#undef XYZ_FAIL
}

+ (BOOL)checkFloatWriteModel:(void *)obj name:(NSString *)name reason:(NSString **)reason {
    return XYZI2FloatPrepare(obj, name, reason, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
}

+ (BOOL)writeFloatMember:(void *)obj name:(NSString *)name value:(float)value reason:(NSString **)reason {
    if (reason) *reason = nil;
    if (!isfinite(value)) {
        if (reason) *reason = @"数值不是有限浮点（NaN/Inf）";
        return NO;
    }
    if (value < 0.0f || value > 1e9f) {
        if (reason) *reason = @"数值超出允许范围（0 到 1e9）";
        return NO;
    }
    void *field = NULL;
    void *vclass = NULL;
    uint32_t vs = 0;
    NSData *raw = nil;
    size_t relHid = 0;
    int32_t key = 0, hid = 0;
    float cur = 0;
    if (!XYZI2FloatPrepare(obj, name, reason, &field, &vclass, &vs, &raw, &relHid, &key, &hid, &cur))
        return NO;
    int32_t encNew = 0;
    float decNew = 0;
    NSString *rsn = nil;
    if (![self callStaticEncryptFloat:vclass value:value key:key out:&encNew reason:&rsn]) {
        if (reason) *reason = [NSString stringWithFormat:@"Encrypt 新值失败：%@", rsn ?: @"?"];
        return NO;
    }
    if (![self callStaticDecryptInt:vclass hidden:encNew key:key out:&decNew reason:&rsn]) {
        if (reason) *reason = [NSString stringWithFormat:@"Decrypt 新值失败：%@", rsn ?: @"?"];
        return NO;
    }
    uint32_t nb = 0, db = 0;
    memcpy(&nb, &value, 4);
    memcpy(&db, &decNew, 4);
    if (nb != db) {
        if (reason) *reason = [NSString stringWithFormat:@"新值编解码不一致（%08x vs %08x）", db, nb];
        return NO;
    }
    if (vs > 64) {
        if (reason) *reason = @"结构大小超过 64 字节";
        return NO;
    }
    uint8_t buf[64];
    memcpy(buf, raw.bytes, vs);
    memcpy(buf + relHid, &encNew, 4);
    size_t foff = p_field_get_offset(field);
    if (foff == (size_t)-1) {
        if (reason) *reason = @"字段偏移无效";
        return NO;
    }
    uint8_t *objBase = (uint8_t *)obj;
    void *oklass = p_object_get_class(obj);
    if (p_class_is_valuetype && p_class_is_valuetype(oklass)) {
        void *ub = p_object_unbox(obj);
        if (ub) objBase = (uint8_t *)ub;
    }
    uint8_t *dst = objBase + foff;
    memcpy(dst, buf, vs);
    void *boxed2 = p_field_get_value_object(field, obj);
    float chk = 0;
    BOOL ok = boxed2 && [self readFloatFromObject:boxed2 value:&chk];
    uint32_t chkB = 0;
    memcpy(&chkB, &chk, 4);
    if (ok && chkB == nb) {
        XYZTrace(@"float write ok field=%@ key=%d encNew=%d", name, key, encNew);
        return YES;
    }
    memcpy(dst, raw.bytes, vs);
    void *boxed3 = p_field_get_value_object(field, obj);
    NSData *chkRaw = boxed3 ? [self rawValueDataOfBoxed:boxed3] : nil;
    BOOL restored = chkRaw && chkRaw.length == raw.length &&
                    memcmp(chkRaw.bytes, raw.bytes, raw.length) == 0;
    if (reason) *reason = restored
        ? [NSString stringWithFormat:@"写入后回读不一致（%08x != %08x），已还原原字节", chkB, nb]
        : [NSString stringWithFormat:@"写入后回读不一致（%08x != %08x），原字节还原校验失败，请停止操作并重启核对", chkB, nb];
    XYZTrace(@"float write mismatch field=%@ restored=%d", name, restored);
    return NO;
}

+ (NSData *)rawBytesOfMember:(void *)obj name:(NSString *)name {
    if (!obj || !name || !p_object_get_class || !p_class_get_field_from_name ||
        !p_field_get_value_object) return nil;
    void *klass = p_object_get_class(obj);
    void *field = p_class_get_field_from_name(klass, name.UTF8String);
    if (!field || XYZI2FieldIsStatic(field)) return nil;
    void *boxed = p_field_get_value_object(field, obj);
    return boxed ? [self rawValueDataOfBoxed:boxed] : nil;
}

+ (BOOL)writeRawBytes:(void *)obj name:(NSString *)name data:(NSData *)data reason:(NSString **)reason {
    if (reason) *reason = nil;
    if (!obj || !name || !data || data.length == 0) {
        if (reason) *reason = @"参数为空";
        return NO;
    }
    if (!p_object_get_class || !p_class_get_field_from_name || !p_field_get_value_object ||
        !p_field_get_offset || !p_class_value_size) {
        if (reason) *reason = @"IL2CPP API 不完整";
        return NO;
    }
    void *klass = p_object_get_class(obj);
    void *field = p_class_get_field_from_name(klass, name.UTF8String);
    if (!field || XYZI2FieldIsStatic(field)) {
        if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 不存在", name];
        return NO;
    }
    void *ft = p_field_get_type ? p_field_get_type(field) : NULL;
    void *fklass = XYZI2ClassOfType(ft);
    uint32_t vs = fklass ? [self valueSizeOfClass:fklass] : 0;
    if (vs == 0 || vs > 128 || data.length != vs) {
        if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 大小不符（%lu vs %u）",
                               name, (unsigned long)data.length, vs];
        return NO;
    }
    size_t foff = p_field_get_offset(field);
    if (foff == (size_t)-1) {
        if (reason) *reason = @"字段偏移无效";
        return NO;
    }
    uint8_t *objBase = (uint8_t *)obj;
    if (p_class_is_valuetype && p_class_is_valuetype(klass)) {
        void *ub = p_object_unbox(obj);
        if (ub) objBase = (uint8_t *)ub;
    }
    memcpy(objBase + foff, data.bytes, vs);
    void *boxed = p_field_get_value_object(field, obj);
    NSData *chk = boxed ? [self rawValueDataOfBoxed:boxed] : nil;
    if (chk && chk.length == data.length && memcmp(chk.bytes, data.bytes, data.length) == 0) {
        XYZTrace(@"raw write ok field=%@ size=%u", name, vs);
        return YES;
    }
    if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 原始字节回读不一致", name];
    return NO;
}

@end
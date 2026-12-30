#import "XYZI2.h"
#import "XYZConfigVault.h"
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
static void *(*p_class_get_parent)(void *);
static void *(*p_method_get_class)(void *);
static int (*p_method_is_generic)(void *);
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
static void *(*p_field_get_parent)(void *);
static uint32_t (*p_field_get_flags)(void *);
static void *(*p_field_get_value_object)(void *, void *);
static void (*p_field_set_value)(void *, void *, void *);
static void (*p_field_set_value_object)(void *, void *, void *);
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
static void *(*p_array_new)(void *, size_t);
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
        p_class_get_parent = dlsym(RTLD_DEFAULT, "il2cpp_class_get_parent");
        p_method_get_class = dlsym(RTLD_DEFAULT, "il2cpp_method_get_class");
        p_method_is_generic = dlsym(RTLD_DEFAULT, "il2cpp_method_is_generic");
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
        p_field_get_parent = dlsym(RTLD_DEFAULT, "il2cpp_field_get_parent");
        p_field_get_flags = dlsym(RTLD_DEFAULT, "il2cpp_field_get_flags");
        p_field_get_value_object = dlsym(RTLD_DEFAULT, "il2cpp_field_get_value_object");
        p_field_set_value = dlsym(RTLD_DEFAULT, "il2cpp_field_set_value");
        p_field_set_value_object = dlsym(RTLD_DEFAULT, "il2cpp_field_set_value_object");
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
        p_array_new = dlsym(RTLD_DEFAULT, "il2cpp_array_new");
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

static double gXYZTraceT0 = 0;
static dispatch_once_t gXYZTraceT0Once;
static double XYZTraceElapsed(void) {
    dispatch_once(&gXYZTraceT0Once, ^{ gXYZTraceT0 = CFAbsoluteTimeGetCurrent(); });
    return CFAbsoluteTimeGetCurrent() - gXYZTraceT0;
}

double XYZTraceNow(void) {
    return XYZTraceElapsed();
}

void XYZTraceC(const char *fmt, ...) {
    char line[512];
    int n = snprintf(line, sizeof(line), "[%8.3f] ", XYZTraceElapsed());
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

    NSString *line = [NSString stringWithFormat:@"[%8.3f] %@\n",
                                                XYZTraceElapsed(), msg];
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
+ (void *)strictImplicitOfClass:(void *)klass returning:(const char *)name;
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
+ (BOOL)hardenedCallOnClass:(void *)klass name:(const char *)name argc:(int)argc
                          a:(int32_t)a b:(int32_t)b c:(int32_t)c strict:(BOOL)strict
                        out:(int32_t *)out reason:(NSString * _Nullable * _Nullable)reason;
+ (BOOL)rebuildHardenedObscuredIntClass:(void *)klass raw:(const uint8_t *)raw len:(uint32_t)len
                                 curVal:(int32_t)curVal newVal:(int32_t)newVal
                                    out:(uint8_t *)out strict:(BOOL)strict
                                    key:(int32_t * _Nullable)outKey
                                 reason:(NSString * _Nullable * _Nullable)reason;
+ (BOOL)locateObscuredIntListElement:(void *)list index:(int32_t)index
                             outKlass:(void ** _Nullable)outKlass
                               outPtr:(uint8_t ** _Nullable)outPtr
                              outCap:(int32_t * _Nullable)outCap
                               outVS:(uint32_t * _Nullable)outVS
                            outAlign:(uint32_t * _Nullable)outAlign
                           outStride:(size_t * _Nullable)outStride
                              outRaw:(uint8_t * _Nullable)outRaw
                              reason:(NSString * _Nullable * _Nullable)reason;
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
            // Verified against this build's exported il2cpp_field_set_value
            // (UnityFramework 0x2e6a6a0 -> 0x2e983c0): the ABI is
            // (void *obj, FieldInfo *field, void *value) and it calls
            // SetValueRaw with dereference=false. Reference-type fields take
            // the object pointer itself; value-type fields take a data pointer.
            // Reference _PAWrite 0x34d40 also passes (obj, field, value).
            p_field_set_value(obj, field, str);
            void *chk = p_field_get_value_object ? p_field_get_value_object(field, obj) : NULL;
            if (chk != str) return NO;   // fail-stop: the write already happened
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
    p_field_set_value(dst, field, raw);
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
    p_field_set_value(dst, df, buf);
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
    NSArray<NSString *> *holders = [[XYZConfigVault shared] advGlobalHolders];
    NSString *playerDataClass = [[XYZConfigVault shared] advClassForKey:@"player_data"];
    for (NSString *holderName in holders) {
        if (![holderName isKindOfClass:[NSString class]] || holderName.length == 0) continue;
        void *holder = [self classNamed:holderName.UTF8String];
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
            if ([vn isEqualToString:targetName] || (playerDataClass.length > 0 && [vn isEqualToString:playerDataClass])) return v;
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
    if (!klass || !name) return NO;
    if (p_class_get_method_from_name && p_class_get_method_from_name(klass, name, argc)) return YES;
    return [self resolveMethodLoose:name argc:argc onClassOrParents:klass] != NULL;
}

+ (NSArray<NSString *> *)paramClassNamesOf:(void *)klass method:(const char *)name argc:(int)argc {
    if (!klass || !name) return nil;
    void *m = p_class_get_method_from_name ? p_class_get_method_from_name(klass, name, argc) : NULL;
    if (!m) m = [self resolveMethodLoose:name argc:argc onClassOrParents:klass];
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

+ (BOOL)setObjectFieldExact:(void *)obj
                      field:(NSString *)field
               expectedType:(NSString *)typeFragment
                      value:(void *)value
                     reason:(NSString **)reason {
    if (reason) *reason = nil;
    if (!obj || field.length == 0) { if (reason) *reason = @"参数为空"; return NO; }
    if (!p_object_get_class || !p_class_get_field_from_name || !p_field_get_type ||
        !p_field_get_value_object) {
        if (reason) *reason = @"IL2CPP API 不完整";
        return NO;
    }
    void *klass = p_object_get_class(obj);
    void *f = p_class_get_field_from_name(klass, field.UTF8String);
    if (!f || XYZI2FieldIsStatic(f)) {
        if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 不存在或为静态", field];
        return NO;
    }
    void *ft = p_field_get_type(f);
    const char *rawTn = (ft && p_type_get_name) ? p_type_get_name(ft) : NULL;
    NSString *tn = (rawTn && *rawTn) ? [NSString stringWithUTF8String:rawTn] : nil;
    if (!tn) {
        void *fk = ft ? XYZI2ClassOfType(ft) : NULL;
        tn = fk ? XYZI2ClassName(fk) : nil;
    }
    if (typeFragment.length && (!tn || ![tn containsString:typeFragment])) {
        if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 类型不符（%@）", field, tn ?: @"?"];
        return NO;
    }
    if (p_field_set_value_object) {
        p_field_set_value_object(obj, f, value);
    } else if (value && p_field_set_value) {
        p_field_set_value(obj, f, value);
    } else {
        if (reason) *reason = @"il2cpp_field_set_value_object 缺失且目标为 NULL";
        return NO;
    }
    void *chk = p_field_get_value_object(f, obj);
    if (chk != value) {
        if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 回读指针不一致", field];
        return NO;
    }
    return YES;
}

+ (BOOL)setObjectMember:(void *)obj names:(NSArray<NSString *> *)names value:(void *)value used:(NSString **)used {
    if (!obj) return NO;
    void *klass = p_object_get_class(obj);
    if (!klass) return NO;
    for (NSString *name in names) {
        void *field = p_class_get_field_from_name(klass, name.UTF8String);
        if (field && !XYZI2FieldIsStatic(field)) {
            // ABI is (obj, field, value); reference-type fields take the
            // object pointer itself.
            p_field_set_value(obj, field, value);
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
    if (!target || !method) return NULL;
    void *m = p_class_get_method_from_name ? p_class_get_method_from_name(target, method, argc) : NULL;
    if (!m) m = [self resolveMethodLoose:method argc:argc onClassOrParents:target];
    if (!m) return NULL;
    void *exc = NULL;
    void *receiver = XYZI2MethodIsStatic(m) ? NULL : obj;
    void *v = p_runtime_invoke(m, receiver, params, &exc);
    if (exception) *exception = exc;
    return exc ? NULL : v;
}

// Reference 0x328bc + 0x32c34: exact-signature resolution followed by
// runtime_invoke on the resolved MethodInfo, with receiver class validation.
+ (void *)invokeExactOn:(void *)obj
                  class:(void *)klass
                 method:(const char *)name
                retType:(NSString *)ret
             paramTypes:(NSArray<NSString *> *)paramTypes
                 params:(void **)params
              exception:(void **)exception
                 reason:(NSString **)reason {
    if (exception) *exception = NULL;
    if (reason) *reason = nil;
    if (!p_runtime_invoke) { if (reason) *reason = @"缺少 il2cpp_runtime_invoke"; return NULL; }
    if (!name || !ret || !paramTypes) { if (reason) *reason = @"方法签名参数为空"; return NULL; }
    if (paramTypes.count > 16) { if (reason) *reason = @"参数数量超过16上限"; return NULL; }
    if ([ret rangeOfString:@"&"].location != NSNotFound) { if (reason) *reason = @"不支持byref返回类型"; return NULL; }
    for (NSString *pt in paramTypes) {
        if ([pt rangeOfString:@"&"].location != NSNotFound) { if (reason) *reason = @"不支持byref参数"; return NULL; }
    }
    BOOL wantStatic = (obj == NULL);
    void *objClass = NULL;
    if (!wantStatic) {
        if (!p_object_get_class) { if (reason) *reason = @"缺少 il2cpp_object_get_class"; return NULL; }
        objClass = p_object_get_class(obj);
        if (!objClass) { if (reason) *reason = @"实例对象类为空"; return NULL; }
    }
    // Reference _RM 0x3a47c resolves on the object's runtime class; never trust
    // an externally supplied class that differs from it (fail closed).
    void *targetClass = wantStatic ? klass : objClass;
    if (!targetClass) { if (reason) *reason = @"目标类为空"; return NULL; }
    if (!wantStatic && klass && klass != objClass) {
        if (reason) *reason = [NSString stringWithFormat:@"调用对象类型不符（传入类=%@，对象类=%@）",
                               XYZI2ClassName(klass), XYZI2ClassName(objClass)];
        return NULL;
    }
    NSString *why = nil;
    void *m = [self resolveMethodExact:name argc:(int)paramTypes.count onClassOrParents:targetClass
                            wantStatic:wantStatic retType:ret params:paramTypes reason:&why];
    if (!m) {
        // Distinguish "static method called with an object" from a missing
        // signature so the caller gets the reference's receiver-mismatch text.
        if (!wantStatic) {
            void *alt = [self resolveMethodExact:name argc:(int)paramTypes.count onClassOrParents:targetClass
                                      wantStatic:YES retType:ret params:paramTypes reason:NULL];
            if (alt) { if (reason) *reason = @"调用对象类型不符（静态方法不接受实例对象）"; return NULL; }
        }
        if (reason) *reason = why ?: @"找不到完整匹配方法";
        return NULL;
    }
    if (!wantStatic) {
        // Mirror 0x32cbc-0x32d44 fail-closed: all class APIs must exist and
        // the declaring class must be assignable from the object class.
        if (!p_method_get_class || !p_object_get_class || !p_class_is_assignable_from) {
            if (reason) *reason = @"缺少接收者类型校验 API（fail-closed）";
            return NULL;
        }
        void *decl = p_method_get_class(m);
        if (!decl || !p_class_is_assignable_from(decl, objClass)) {
            if (reason) *reason = [NSString stringWithFormat:@"调用对象类型不符（方法类=%@，对象类=%@）",
                                   decl ? XYZI2ClassName(decl) : @"?", XYZI2ClassName(objClass)];
            return NULL;
        }
    }
    void *exc = NULL;
    void *v = p_runtime_invoke(m, wantStatic ? NULL : obj, params, &exc);
    if (exc) {
        if (exception) *exception = exc;
        if (reason) *reason = [NSString stringWithFormat:@"游戏方法抛出异常：%@",
                               [self formatIl2CppException:exc maxLength:120] ?: @"?"];
        return NULL;
    }
    return v;
}

// Reference _FPMFind 0x328bc + _FPMCall 0x32c34 with an explicit declaring
// class (e.g. System.Array for a synthesized array class).
+ (void *)invokeExactOn:(void *)obj
          declaredClass:(void *)klass
                 method:(const char *)name
                retType:(NSString *)ret
             paramTypes:(NSArray<NSString *> *)paramTypes
                 params:(void **)params
              exception:(void **)exception
                 reason:(NSString **)reason {
    if (exception) *exception = NULL;
    if (reason) *reason = nil;
    if (!klass) { if (reason) *reason = @"声明类为空"; return NULL; }
    if (!p_runtime_invoke || !p_method_get_class || !p_class_is_assignable_from) {
        if (reason) *reason = @"缺少 IL2CPP 调用/类型校验 API";
        return NULL;
    }
    if (!name || !ret || !paramTypes) { if (reason) *reason = @"方法签名参数为空"; return NULL; }
    if (paramTypes.count > 16) { if (reason) *reason = @"参数数量超过16上限"; return NULL; }
    if ([ret rangeOfString:@"&"].location != NSNotFound) { if (reason) *reason = @"不支持byref返回类型"; return NULL; }
    for (NSString *pt in paramTypes) {
        if ([pt rangeOfString:@"&"].location != NSNotFound) { if (reason) *reason = @"不支持byref参数"; return NULL; }
    }
    BOOL wantStatic = (obj == NULL);
    void *objClass = NULL;
    if (!wantStatic) {
        if (!p_object_get_class) { if (reason) *reason = @"缺少 il2cpp_object_get_class"; return NULL; }
        objClass = p_object_get_class(obj);
        if (!objClass) { if (reason) *reason = @"实例对象类为空"; return NULL; }
    }
    NSString *why = nil;
    void *m = [self resolveMethodExact:name argc:(int)paramTypes.count onClassOrParents:klass
                            wantStatic:wantStatic retType:ret params:paramTypes reason:&why];
    if (!m) { if (reason) *reason = why ?: @"找不到完整匹配方法"; return NULL; }
    if (!wantStatic) {
        void *decl = p_method_get_class(m);
        if (!decl || !p_class_is_assignable_from(decl, objClass)) {
            if (reason) *reason = [NSString stringWithFormat:@"接收者类型不符（方法类=%@，对象类=%@）",
                                   decl ? XYZI2ClassName(decl) : @"?", XYZI2ClassName(objClass)];
            return NULL;
        }
    }
    void *exc = NULL;
    void *v = p_runtime_invoke(m, wantStatic ? NULL : obj, params, &exc);
    if (exc) {
        if (exception) *exception = exc;
        if (reason) *reason = [NSString stringWithFormat:@"游戏方法抛出异常：%@",
                               [self formatIl2CppException:exc maxLength:120] ?: @"?"];
        return NULL;
    }
    return v;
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
        // Reference 0x34a18/0x343d0 decodes via a strict static op_Implicit:
        // return type exactly the requested primitive, single parameter whose
        // class is the obscured class itself, unique match (resolveMethodExact
        // semantics). The loose implicitOfClass helper could pick another
        // overload.
        void *m = [self strictImplicitOfClass:klass returning:"Boolean"];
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
        void *m = [self strictImplicitOfClass:klass returning:"Int32"];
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
            // v40.0.84: shared calibrated rebuild (strict=NO keeps the proven
            // callStaticInt sequence used by the existing writeIntMember paths).
            if (vsize == 0 || vsize > 128 || !p_field_get_offset) {
                XYZTrace(@"  hardened obscured: bad size/offset vsize=%u", vsize);
                return NO;
            }
            uint8_t hNew[128];
            memset(hNew, 0, sizeof(hNew));
            int32_t hKey = 0;
            NSString *hWhy = nil;
            if (![self rebuildHardenedObscuredIntClass:klass raw:(const uint8_t *)s len:vsize
                                               curVal:curVal newVal:value out:hNew strict:NO
                                                  key:&hKey reason:&hWhy]) {
                XYZTrace(@"  hardened obscured: rebuild failed %@", hWhy ?: @"?");
                return NO;
            }
            size_t hDst = p_field_get_offset(field);
            if (hDst == (size_t)-1) {
                XYZTrace(@"  hardened obscured: bad dst offset=%zu", hDst);
                return NO;
            }
            uint8_t *hBase = (uint8_t *)obj;
            if (p_class_is_valuetype && p_object_get_class && p_object_unbox) {
                void *oc = p_object_get_class(obj);
                if (oc && p_class_is_valuetype(oc)) {
                    void *ub = p_object_unbox(obj);
                    if (ub) hBase = (uint8_t *)ub;
                }
            }
            uint8_t hOld[128];
            memcpy(hOld, hBase + hDst, vsize);
            memcpy(hBase + hDst, hNew, vsize);
            int32_t hCheck = 0;
            void *hBox = p_field_get_value_object(field, obj);
            if (hBox && [self readIntFromObject:hBox value:&hCheck] && hCheck == value) {
                XYZTrace(@"  obscured write ok (hardened, key=%d)", hKey);
                return YES;
            }
            memcpy(hBase + hDst, hOld, vsize);
            XYZTrace(@"  hardened readback=%d expected=%d (restored)", hCheck, value);
            return NO;
#if 0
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
#endif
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

                p_field_set_value(obj, field, s);
                int32_t check = 0;
                void *b = p_field_get_value_object(field, obj);
                if (b && [self readIntFromObject:b value:&check] && check == value) {
                    XYZTrace(@"  obscured write ok shift=%zu key=%d", sh, key);
                    return YES;
                }
                // Roll back to the exact bytes we found.
                slots[ho / 4] = hidden;
                if (syncFake) slots[fo] = origFake;
                p_field_set_value(obj, field, s);
                XYZTrace(@"  obscured read-back mismatch (%d) shift=%zu", check, sh);
            }
        }

        // Nothing verified: put the object back exactly as we found it.
        p_field_set_value(obj, field, s);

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
    if (!raw) return NO;
    // ABI is (obj, field, value); this branch handles value-like fields, so
    // `raw` is the unboxed data pointer. Never pass a stack address here.
    p_field_set_value(obj, field, raw);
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

// Reference 0x34b38-0x34b64: strict static op_Implicit on `klass` whose
// return type class name equals `name` and whose single parameter class is
// `klass` itself (not a base/other type); requires a unique match and the
// static flag. Returns NULL on any ambiguity or missing API.
+ (void *)strictImplicitOfClass:(void *)klass returning:(const char *)returnName {
    if (!klass || !returnName || !p_class_get_methods || !p_method_get_name ||
        !p_method_get_param_count || !p_method_get_param || !p_method_get_return_type ||
        !p_method_get_flags) return NULL;
    NSString *want = [NSString stringWithUTF8String:returnName];
    NSString *selfName = XYZI2ClassName(klass);
    if (!want || !selfName) return NULL;
    void *found = NULL;
    int count = 0;
    void *iter = NULL;
    int guard = 0;
    while (guard++ < 4096) {
        void *m = p_class_get_methods(klass, &iter);
        if (!m) break;
        const char *mn = p_method_get_name(m);
        if (!mn || strcmp(mn, "op_Implicit") != 0) continue;
        if (p_method_get_param_count(m) != 1) continue;
        if (!XYZI2MethodIsStatic(m)) continue;
        void *retClass = XYZI2ClassOfType(p_method_get_return_type(m));
        if (!retClass || ![XYZI2ClassName(retClass) isEqualToString:want]) continue;
        void *parClass = XYZI2ClassOfType(p_method_get_param(m, 0));
        if (!parClass || ![XYZI2ClassName(parClass) isEqualToString:selfName]) continue;
        count++;
        if (!found) found = m;
    }
    return count == 1 ? found : NULL;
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

+ (NSString *)typeNameOfClass:(void *)klass {
    if (!klass) return @"";
    if (p_class_get_type && p_type_get_name) {
        void *t = p_class_get_type(klass);
        const char *tn = t ? p_type_get_name(t) : NULL;
        if (tn && *tn) {
            NSString *s = [NSString stringWithUTF8String:tn];
            if (s.length) return s;
        }
    }
    return XYZI2ClassName(klass);
}

+ (NSString *)typeNameOf:(void *)obj {
    if (!obj || !p_object_get_class) return @"";
    return [self typeNameOfClass:p_object_get_class(obj)];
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
        // Reference _FPMGetStaticMember 0x33604 walks declaring classes (<=0x3f
        // levels); mirror that so inherited static fields are found.
        void *curK = klass;
        for (int depth = 0; depth < 64 && curK; depth++) {
            void *field = p_class_get_field_from_name(curK, name.UTF8String);
            if (field && XYZI2FieldIsStatic(field) && p_field_static_get_value) {
                void *v = NULL;
                p_field_static_get_value(field, &v);
                if (v) {
                    if (used) *used = [name stringByAppendingString:@"(field)"];
                    return v;
                }
            }
            void *getter = p_class_get_method_from_name(curK, [@"get_" stringByAppendingString:name].UTF8String, 0);
            if (getter && XYZI2MethodIsStatic(getter)) {
                void *exc = NULL;
                void *v = p_runtime_invoke(getter, NULL, NULL, &exc);
                if (!exc && v) {
                    if (used) *used = [name stringByAppendingString:@"(getter)"];
                    return v;
                }
            }
            curK = [self classParent:curK];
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
            BOOL isBool = (tn && strstr(tn, "Boolean") != NULL);
            BOOL isInt = (tn && strstr(tn, "Int32") != NULL) || isBool ||
                         (pk && p_class_is_enum && p_class_is_enum(pk));
            if (isInt) {
                if (isBool) {
                    uint8_t b = 0;
                    p_field_static_get_value(field, &b);
                    *value = b ? 1 : 0;
                } else {
                    int32_t v = 0;
                    p_field_static_get_value(field, &v);
                    *value = v;
                }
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

+ (BOOL)readStaticTypedIntOfClass:(void *)klass
                            field:(const char *)fieldName
                     expectedType:(NSString *)typeFragment
                            value:(int32_t *)value
                             used:(NSString * _Nullable * _Nullable)used {
    if (value) *value = 0;
    if (!klass || !fieldName || typeFragment.length == 0 || !value) return NO;
    if (!p_class_get_field_from_name || !p_field_get_type || !p_type_get_name || !p_field_static_get_value) return NO;
    void *field = p_class_get_field_from_name(klass, fieldName);
    if (!field || !XYZI2FieldIsStatic(field)) return NO;
    void *ft = p_field_get_type(field);
    const char *tn = ft ? p_type_get_name(ft) : NULL;
    if (!tn) return NO;
    NSString *typeName = [NSString stringWithUTF8String:tn];
    if (!typeName) return NO;
    BOOL typeOK = NO;
    if ([typeFragment isEqualToString:@"Int32"]) {
        typeOK = [typeName isEqualToString:@"System.Int32"] || [typeName isEqualToString:@"Int32"] ||
                 [typeName hasSuffix:@".Int32"];
    } else if ([typeFragment isEqualToString:@"Boolean"]) {
        typeOK = [typeName isEqualToString:@"System.Boolean"] || [typeName isEqualToString:@"Boolean"] ||
                 [typeName hasSuffix:@".Boolean"];
    } else {
        typeOK = [typeName rangeOfString:typeFragment].location != NSNotFound;
    }
    if (!typeOK) return NO;
    if ([typeName rangeOfString:@"Boolean"].location != NSNotFound) {
        uint8_t b = 0;
        p_field_static_get_value(field, &b);
        *value = b ? 1 : 0;
    } else {
        void *pk = XYZI2ClassOfType(ft);
        BOOL intLike = [typeName hasSuffix:@".Int32"] || [typeName isEqualToString:@"System.Int32"] ||
                       (pk && p_class_is_enum && p_class_is_enum(pk));
        if (!intLike) return NO;
        int32_t v = 0;
        p_field_static_get_value(field, &v);
        *value = v;
    }
    if (used) *used = [NSString stringWithFormat:@"%s(field:%@)", fieldName, typeName];
    return YES;
}

+ (BOOL)readIntFieldExactly:(void *)obj
                      field:(const char *)name
               expectedType:(NSString *)typeFragment
                      value:(int32_t *)value
                       used:(NSString * _Nullable * _Nullable)used {
    if (value) *value = 0;
    if (!obj || !name || typeFragment.length == 0 || !value) return NO;
    if (!p_object_get_class || !p_class_get_field_from_name || !p_field_get_type ||
        !p_type_get_name || !p_field_get_value_object) return NO;
    void *klass = p_object_get_class(obj);
    if (!klass) return NO;
    void *field = p_class_get_field_from_name(klass, name);
    if (!field || XYZI2FieldIsStatic(field)) return NO;
    void *ft = p_field_get_type(field);
    const char *tn = ft ? p_type_get_name(ft) : NULL;
    if (!tn) return NO;
    NSString *typeName = [NSString stringWithUTF8String:tn];
    if (!typeName || [typeName rangeOfString:typeFragment].location == NSNotFound) return NO;
    void *boxed = p_field_get_value_object(field, obj);
    if (!boxed || ![self readIntFromObject:boxed value:value]) return NO;
    if (used) *used = [NSString stringWithFormat:@"%s(field:%@)", name, typeName];
    return YES;
}

+ (BOOL)isActiveInHierarchy:(void *)obj {
    if (!obj || !p_object_get_class || !p_runtime_invoke) return NO;
    void *klass = p_object_get_class(obj);
    if (!klass) return NO;
    void *unityObjClass = [self classInNamespace:"UnityEngine" name:"Object"];
    BOOL isUnityObject = NO;
    if (unityObjClass) {
        if (klass == unityObjClass) isUnityObject = YES;
        else if (p_class_is_assignable_from) {
            isUnityObject = p_class_is_assignable_from(unityObjClass, klass) != 0;
        }
    }
    if (!isUnityObject) return NO;

    // Reference _BSActive@0x71da0: get_gameObject() then get_activeInHierarchy()
    // on the returned GameObject (Components/MonoBehaviours do not have
    // activeInHierarchy themselves). A GameObject returns itself here.
    void *mGo = p_class_get_method_from_name ? p_class_get_method_from_name(klass, "get_gameObject", 0) : NULL;
    if (mGo) {
        void *exc = NULL;
        void *go = p_runtime_invoke(mGo, obj, NULL, &exc);
        if (!exc && go) {
            void *goCls = p_object_get_class(go);
            BOOL goIsUnity = NO;
            if (goCls && unityObjClass) {
                if (goCls == unityObjClass) goIsUnity = YES;
                else if (p_class_is_assignable_from) {
                    goIsUnity = p_class_is_assignable_from(unityObjClass, goCls) != 0;
                }
            }
            if (goIsUnity) {
                void *mActive = p_class_get_method_from_name(goCls, "get_activeInHierarchy", 0);
                if (mActive) {
                    void *exc2 = NULL;
                    void *res = p_runtime_invoke(mActive, go, NULL, &exc2);
                    if (!exc2 && res) {
                        int32_t v = 0;
                        if ([self readIntFromObject:res value:&v]) return v != 0;
                    }
                }
            }
        }
    }
    // GameObject itself has get_activeInHierarchy directly.
    void *mActiveSelf = p_class_get_method_from_name
        ? p_class_get_method_from_name(klass, "get_activeInHierarchy", 0) : NULL;
    if (mActiveSelf) {
        void *exc = NULL;
        void *res = p_runtime_invoke(mActiveSelf, obj, NULL, &exc);
        if (!exc && res) {
            int32_t v = 0;
            if ([self readIntFromObject:res value:&v]) return v != 0;
        }
    }
    return NO;
}

static void *XYZI2ArrayObjectAt(void *array, uint32_t index) {
    if (!array || !p_array_length || index >= p_array_length(array)) return NULL;
    void **data = (void **)((uint8_t *)array + 32);
    return data[index];
}

+ (NSArray<NSValue *> *)activeSceneObjectsOfClass:(void *)klass {
    NSMutableArray<NSValue *> *out = [NSMutableArray array];
    if (!klass || ![self ready] || !p_class_get_type || !p_type_get_object || !p_runtime_invoke) return out;
    void *objectClass = [self classInNamespace:"UnityEngine" name:"Object"];
    if (!objectClass) return out;
    void *typeObj = p_type_get_object(p_class_get_type(klass));
    if (!typeObj) return out;

    void *array = NULL;
    void *finder = p_class_get_method_from_name(objectClass, "FindObjectsOfType", 1);
    if (finder && XYZI2MethodIsStatic(finder)) {
        void *params[1] = { typeObj };
        void *exc = NULL;
        array = p_runtime_invoke(finder, NULL, params, &exc);
        if (exc) array = NULL;
    }
    if (!array) {
        finder = p_class_get_method_from_name(objectClass, "FindObjectsByType", 2);
        if (finder && XYZI2MethodIsStatic(finder)) {
            int32_t sortMode = 0; // FindObjectsSortMode.None
            void *params[2] = { typeObj, &sortMode };
            void *exc = NULL;
            array = p_runtime_invoke(finder, NULL, params, &exc);
            if (exc) array = NULL;
        }
    }
    if (!array || !p_array_length) return out;
    uint32_t n = p_array_length(array);
    NSMutableSet<NSValue *> *seen = [NSMutableSet set];
    for (uint32_t i = 0; i < n && i < 4096; i++) {
        void *obj = XYZI2ArrayObjectAt(array, i);
        if (!obj) continue;
        NSValue *v = [NSValue valueWithPointer:obj];
        if ([seen containsObject:v]) continue;
        [seen addObject:v];
        if ([self isActiveInHierarchy:obj]) [out addObject:v];
    }
    return out;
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

#pragma mark - Popup guard IL2CPP accessors (fail-closed, read-only except static null)

+ (BOOL)fieldAccessAPIsAvailable {
    if (![self ready]) return NO;
    return p_class_get_field_from_name && p_field_get_parent && p_field_get_type &&
           p_field_get_flags && p_field_static_get_value && p_field_static_set_value &&
           p_object_get_class && p_type_get_name && p_method_get_flags &&
           p_class_get_method_from_name && p_runtime_invoke;
}

+ (void *)fieldNamed:(const char *)name onClass:(void *)klass {
    if (!name || !klass || !p_class_get_field_from_name) return NULL;
    return p_class_get_field_from_name(klass, name);
}

+ (void *)parentClassOfField:(void *)field {
    if (!field || !p_field_get_parent) return NULL;
    return p_field_get_parent(field);
}

+ (uint32_t)flagsOfField:(void *)field {
    if (!field || !p_field_get_flags) return 0;
    return p_field_get_flags(field);
}

+ (void *)classOfObject:(void *)obj {
    if (!obj || !p_object_get_class) return NULL;
    return p_object_get_class(obj);
}

+ (BOOL)staticGetObjectField:(void *)field outValue:(void **)outValue {
    if (!field || !outValue || !p_field_static_get_value) return NO;
    // Sentinel 1: if the runtime helper does not write the output buffer, a
    // plain zero-initialised buffer would be indistinguishable from a NULL field.
    void *v = (void *)(uintptr_t)1;
    p_field_static_get_value(field, &v);
    if (v == (void *)(uintptr_t)1) return NO;
    *outValue = v;
    return YES;
}

+ (BOOL)staticSetObjectFieldToNull:(void *)field {
    if (!field || !p_field_static_set_value) return NO;
    // For reference-type fields il2cpp_field_static_set_value stores the value
    // pointer itself (UnityFramework 0x2e984b8 -> 0x2e97a0c: w3=0, str x1,[x0]);
    // passing NULL therefore writes a null object reference.
    p_field_static_set_value(field, NULL);
    return YES;
}

+ (NSArray<NSValue *> *)classesMatchingNameFragment:(NSString *)fragment limit:(NSInteger)limit {
    NSMutableArray<NSValue *> *out = [NSMutableArray array];
    if (fragment.length == 0 || limit <= 0) return out;
    if (![self ready] || !p_image_get_class_count || !p_image_get_class || !p_class_get_name) return out;
    void *domain = p_domain_get();
    if (!domain) return out;
    size_t count = 0;
    void **assemblies = p_domain_get_assemblies(domain, &count);
    if (!assemblies) return out;
    NSString *needle = fragment.lowercaseString;
    NSMutableSet<NSValue *> *seen = [NSMutableSet set];
    for (size_t i = 0; i < count && (NSInteger)out.count < limit; i++) {
        void *image = p_assembly_get_image(assemblies[i]);
        if (!image) continue;
        size_t classCount = p_image_get_class_count(image);
        for (size_t c = 0; c < classCount && (NSInteger)out.count < limit; c++) {
            void *klass = p_image_get_class(image, c);
            if (!klass) continue;
            const char *cn = p_class_get_name(klass);
            if (!cn) continue;
            NSString *s = [NSString stringWithUTF8String:cn];
            if (!s || [s.lowercaseString rangeOfString:needle].location == NSNotFound) continue;
            NSValue *v = [NSValue valueWithPointer:klass];
            if ([seen containsObject:v]) continue;
            [seen addObject:v];
            [out addObject:v];
        }
    }
    return out;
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
    if (!klass || !name) return NO;
    void *m = p_class_get_method_from_name ? p_class_get_method_from_name(klass, name, argc) : NULL;
    if (!m) m = [self resolveMethodLoose:name argc:argc onClassOrParents:klass];
    return m ? XYZI2MethodIsStatic(m) : NO;
}

+ (NSString *)fullSignatureOfMethodNamed:(const char *)name argc:(int)argc onClass:(void *)klass {
    if (!klass || !name) return @"(class missing)";
    void *m = p_class_get_method_from_name ? p_class_get_method_from_name(klass, name, argc) : NULL;
    if (!m) m = [self resolveMethodLoose:name argc:argc onClassOrParents:klass];
    return m ? XYZI2FormatMethod(m) : @"(missing)";
}

+ (NSString *)returnTypeNameOfMethodNamed:(const char *)name argc:(int)argc onClass:(void *)klass {
    if (!klass || !name) return @"(class missing)";
    void *m = p_class_get_method_from_name ? p_class_get_method_from_name(klass, name, argc) : NULL;
    if (!m) m = [self resolveMethodLoose:name argc:argc onClassOrParents:klass];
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

#pragma mark - v40.0.93 hierarchy-aware method resolution

+ (void *)classParent:(void *)klass {
    if (!klass || !p_class_get_parent) return NULL;
    return p_class_get_parent(klass);
}

+ (void *)resolveMethodLoose:(const char *)name argc:(int)argc onClassOrParents:(void *)klass {
    if (!klass || !name || !p_class_get_methods || !p_method_get_name) return NULL;
    void *cur = klass;
    for (int depth = 0; depth < 64 && cur; depth++) {
        void *iter = NULL;
        int n = 0;
        void *first = NULL;
        while (n++ < 4096) {
            void *m = p_class_get_methods(cur, &iter);
            if (!m) break;
            if (p_method_get_class && p_method_get_class(m) != cur) continue;
            if (p_method_is_generic && p_method_is_generic(m)) continue;
            const char *mn = p_method_get_name(m);
            if (!mn || strcmp(mn, name) != 0) continue;
            if (p_method_get_param_count && (int)p_method_get_param_count(m) != argc) continue;
            if (!first) first = m;
        }
        if (first) return first;
        cur = [self classParent:cur];
    }
    return NULL;
}

+ (void *)resolveMethodExact:(const char *)name
                        argc:(int)argc
           onClassOrParents:(void *)klass
                  wantStatic:(BOOL)wantStatic
                     retType:(NSString *)ret
                      params:(NSArray<NSString *> *)params
                      reason:(NSString **)reason {
    if (reason) *reason = nil;
    if (!klass || !name) { if (reason) *reason = @"类或方法名为空"; return NULL; }
    if ((int)params.count != argc) { if (reason) *reason = @"参数类型数量不一致"; return NULL; }
    if (!p_class_get_methods || !p_method_get_name || !p_method_get_param_count ||
        !p_method_get_param || !p_method_get_return_type || !p_type_get_name) {
        if (reason) *reason = @"方法反射 API 不完整";
        return NULL;
    }
    void *cur = klass;
    for (int depth = 0; depth < 64 && cur; depth++) {
        void *iter = NULL;
        int n = 0;
        void *found = NULL;
        int fullMatches = 0;
        int levelCandidates = 0;
        while (n++ < 4096) {
            void *m = p_class_get_methods(cur, &iter);
            if (!m) break;
            if (p_method_get_class && p_method_get_class(m) != cur) continue;
            if (p_method_is_generic && p_method_is_generic(m)) continue;
            const char *mn = p_method_get_name(m);
            if (!mn || strcmp(mn, name) != 0) continue;
            if ((int)p_method_get_param_count(m) != argc) continue;
            levelCandidates++;
            if (XYZI2MethodIsStatic(m) != wantStatic) continue;
            const char *rtn = p_type_get_name(p_method_get_return_type(m));
            if (!rtn || !ret || ![ret isEqualToString:[NSString stringWithUTF8String:rtn]]) continue;
            BOOL pok = YES;
            for (int i = 0; i < argc; i++) {
                void *pt = p_method_get_param(m, (uint32_t)i);
                const char *ptn = pt ? p_type_get_name(pt) : NULL;
                if (!ptn || ![params[(NSUInteger)i] isEqualToString:[NSString stringWithUTF8String:ptn]]) {
                    pok = NO;
                    break;
                }
            }
            if (!pok) continue;
            if (!found) {
                found = m;
                fullMatches = 1;
            } else if (found != m) {
                fullMatches++;
                if (reason) *reason = [NSString stringWithFormat:@"%s/%d 在类层级第%d层有多个完整匹配", name, argc, depth];
                return NULL;
            }
        }
        if (found && fullMatches == 1) return found;
        if (fullMatches > 1) {
            if (reason) *reason = [NSString stringWithFormat:@"%s/%d 匹配不唯一(%d)", name, argc, fullMatches];
            return NULL;
        }
        if (levelCandidates > 0 && fullMatches == 0) {
            // Reference continues to the parent when the level has no full match.
        }
        cur = [self classParent:cur];
    }
    if (reason) {
        *reason = [NSString stringWithFormat:@"%s/%d 缺少完整匹配的方法签名", name, argc];
    }
    return NULL;
}

+ (NSArray<NSString *> *)signaturesOfMethodsNamed:(const char *)name
                                onClassAndParents:(void *)klass
                                            limit:(NSInteger)limit {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    if (!klass || !name || !p_class_get_methods || limit <= 0) return out;
    void *cur = klass;
    for (int depth = 0; depth < 64 && cur && (NSInteger)out.count < limit; depth++) {
        void *iter = NULL;
        int n = 0;
        while (n++ < 4096) {
            void *m = p_class_get_methods(cur, &iter);
            if (!m) break;
            const char *mn = p_method_get_name ? p_method_get_name(m) : NULL;
            if (!mn || strcmp(mn, name) != 0) continue;
            NSString *s = [NSString stringWithFormat:@"d%d:%@", depth, XYZI2FormatMethod(m)];
            [out addObject:s];
            if ((NSInteger)out.count >= limit) break;
        }
        cur = [self classParent:cur];
    }
    return out;
}

+ (NSString *)fieldTypeSummaryOfClass:(void *)klass limit:(NSInteger)limit {
    if (!klass || !p_class_get_fields || limit <= 0) return @"?";
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    void *cur = klass;
    for (int depth = 0; depth < 64 && cur && (NSInteger)parts.count < limit; depth++) {
        void *iter = NULL;
        int n = 0;
        while (n++ < 2048 && (NSInteger)parts.count < limit) {
            void *f = p_class_get_fields(cur, &iter);
            if (!f) break;
            const char *fn = p_field_get_name ? p_field_get_name(f) : NULL;
            if (!fn) continue;
            NSString *tn = XYZI2TypeLabel(p_field_get_type ? p_field_get_type(f) : NULL);
            NSInteger width = 0;
            if (p_class_value_size && p_field_get_type) {
                void *fc = XYZI2ClassOfType(p_field_get_type(f));
                if (fc && (!p_class_is_valuetype || p_class_is_valuetype(fc))) {
                    width = (NSInteger)p_class_value_size(fc, NULL);
                }
            }
            [parts addObject:[NSString stringWithFormat:@"%s:%@%@", fn, tn ?: @"?",
                              width > 0 ? [NSString stringWithFormat:@"(%ldB)", (long)width] : @""]];
        }
        cur = [self classParent:cur];
    }
    return parts.count ? [parts componentsJoinedByString:@","] : @"(no fields)";
}

+ (NSString *)fieldTypeSummaryOfObject:(void *)obj limit:(NSInteger)limit {
    void *k = (obj && p_object_get_class) ? p_object_get_class(obj) : NULL;
    return k ? [self fieldTypeSummaryOfClass:k limit:limit] : @"?";
}

+ (NSString *)typedFieldValuesOfObject:(void *)obj fieldNames:(NSArray<NSString *> *)names {
    if (!obj || names.count == 0) return @"";
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *f in names) {
        NSString *tn = [self typeNameOfFieldNamed:f onClass:(p_object_get_class ? p_object_get_class(obj) : NULL)];
        int32_t v = 0;
        void *boxed = [self fieldObjectNamed:f on:obj];
        BOOL ok = boxed && [self readIntFromObject:boxed value:&v];
        [parts addObject:[NSString stringWithFormat:@"%@:%@=%@", f, tn ?: @"?", ok ? @(v) : @"?"]];
    }
    return [parts componentsJoinedByString:@" "];
}

// Diagnostics-only: read enum literal members without invoking game methods.
+ (BOOL)enumClass:(void *)enumClass containsInt:(int32_t)value outMemberName:(NSString **)outName {
    if (outName) *outName = nil;
    if (!enumClass || !p_class_get_fields || !p_field_get_name || !p_field_get_flags ||
        !p_field_static_get_value || !p_field_get_type || !p_type_get_name) return NO;
    if (p_class_is_enum && !p_class_is_enum(enumClass)) return NO;
    NSString *cn = XYZI2ClassName(enumClass);
    void *iter = NULL;
    int guard = 0;
    while (guard++ < 4096) {
        void *f = p_class_get_fields(enumClass, &iter);
        if (!f) break;
        const char *fn = p_field_get_name(f);
        if (!fn || strcmp(fn, "value__") == 0) continue;
        if (!(p_field_get_flags(f) & 0x0010u)) continue; // static
        void *ft = p_field_get_type(f);
        const char *tn = ft ? p_type_get_name(ft) : NULL;
        if (!tn) continue;
        if (strcmp(tn, "System.Int32") != 0 && ![cn isEqualToString:@(tn)]) continue;
        int32_t v = 0;
        p_field_static_get_value(f, &v);
        if (v == value) { if (outName) *outName = @(fn); return YES; }
    }
    return NO;
}

+ (NSInteger)enumClassMemberCount:(void *)enumClass {
    if (!enumClass || !p_class_get_fields || !p_field_get_name || !p_field_get_flags) return 0;
    if (p_class_is_enum && !p_class_is_enum(enumClass)) return 0;
    NSInteger n = 0;
    void *iter = NULL;
    int guard = 0;
    while (guard++ < 4096) {
        void *f = p_class_get_fields(enumClass, &iter);
        if (!f) break;
        const char *fn = p_field_get_name(f);
        if (!fn || strcmp(fn, "value__") == 0) continue;
        if (p_field_get_flags(f) & 0x0010u) n++;
    }
    return n;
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
    if (value < -1e9f || value > 1e9f) {
        if (reason) *reason = @"数值超出允许范围（-1e9 到 1e9）";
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

// v41.0.2: float field writer that accepts ObscuredFloat (delegates to the
// calibrated writeFloatMember) or a plain System.Single field (type-checked
// field_set_value with readback and raw restore on mismatch).
+ (BOOL)writeSingleFieldExact:(void *)obj name:(NSString *)name value:(float)value reason:(NSString **)reason {
    if (reason) *reason = nil;
    if (!obj || name.length == 0) { if (reason) *reason = @"参数为空"; return NO; }
    if (!isfinite(value)) { if (reason) *reason = @"数值不是有限浮点（NaN/Inf）"; return NO; }
    if (!p_object_get_class || !p_class_get_field_from_name || !p_field_get_type || !p_type_get_name) {
        if (reason) *reason = @"IL2CPP API 不完整";
        return NO;
    }
    void *klass = p_object_get_class(obj);
    void *field = p_class_get_field_from_name(klass, name.UTF8String);
    if (!field || XYZI2FieldIsStatic(field)) {
        if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 不存在或为静态", name];
        return NO;
    }
    void *type = p_field_get_type(field);
    const char *tn = type ? p_type_get_name(type) : NULL;
    NSString *tns = tn ? [NSString stringWithUTF8String:tn] : @"";
    if ([tns containsString:@"ObscuredFloat"]) {
        return [self writeFloatMember:obj name:name value:value reason:reason];
    }
    if (![tns isEqualToString:@"System.Single"] && ![tns isEqualToString:@"Single"]) {
        if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 类型不是 Single/ObscuredFloat（%@）", name, tns];
        return NO;
    }
    if (!p_field_set_value || !p_field_get_value_object || !p_value_box || !p_object_unbox) {
        if (reason) *reason = @"Single 写入所需 API 缺失";
        return NO;
    }
    void *fklass = XYZI2ClassOfType(type);
    if (!fklass) { if (reason) *reason = @"字段类型不可解析"; return NO; }
    NSData *oldRaw = nil;
    void *oldBox = p_field_get_value_object(field, obj);
    if (oldBox) oldRaw = [self rawValueDataOfBoxed:oldBox];
    float oldVal = 0;
    BOOL hadOld = oldBox && [self readFloatFromObject:oldBox value:&oldVal];
    if (!hadOld) { if (reason) *reason = @"当前值解码失败"; return NO; }
    float v = value;
    void *boxed = p_value_box(fklass, &v);
    void *raw = boxed ? p_object_unbox(boxed) : NULL;
    if (!raw) { if (reason) *reason = @"Single 装箱失败"; return NO; }
    p_field_set_value(obj, field, raw);
    void *nb = p_field_get_value_object(field, obj);
    float chk = 0;
    BOOL rd = nb && [self readFloatFromObject:nb value:&chk];
    uint32_t wantB = 0, chkB = 0;
    memcpy(&wantB, &value, 4);
    memcpy(&chkB, &chk, 4);
    if (rd && wantB == chkB) return YES;
    // Restore the original bytes (or value) before reporting failure.
    if (oldRaw && [self writeRawBytes:obj name:name data:oldRaw reason:NULL]) {
        void *rb = p_field_get_value_object(field, obj);
        float rv = 0;
        BOOL rok = rb && [self readFloatFromObject:rb value:&rv];
        uint32_t oldB = 0, rvB = 0;
        memcpy(&oldB, &oldVal, 4);
        memcpy(&rvB, &rv, 4);
        if (reason) *reason = [NSString stringWithFormat:@"写入后回读不一致（%08x != %08x），已还原原值（%d）", chkB, wantB, rok && oldB == rvB];
        return NO;
    }
    if (reason) *reason = [NSString stringWithFormat:@"写入后回读不一致（%08x != %08x），原值还原失败", chkB, wantB];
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

#pragma mark - M1b-2 hardened ObscuredInt rebuild + List<ObscuredInt> helpers

+ (BOOL)hardenedCallOnClass:(void *)klass name:(const char *)name argc:(int)argc
                          a:(int32_t)a b:(int32_t)b c:(int32_t)c strict:(BOOL)strict
                        out:(int32_t *)out reason:(NSString **)reason {
    if (strict) {
        return [self callStaticIntStrict:klass name:name argc:argc a:a b:b c:c out:out reason:reason];
    }
    if (reason) *reason = nil;
    return [self callStaticInt:klass name:name argc:argc a:a b:b c:c out:out];
}

// Rebuilds the 40-byte hardened ObscuredInt struct for `newVal` after
// calibrating every formula against the live struct. strict=NO keeps the
// callStaticInt sequence already proven on device (writeIntField); strict=YES
// goes through callStaticIntStrict (used by the list-slot writer).
+ (BOOL)rebuildHardenedObscuredIntClass:(void *)klass raw:(const uint8_t *)raw len:(uint32_t)len
                                 curVal:(int32_t)curVal newVal:(int32_t)newVal
                                    out:(uint8_t *)out strict:(BOOL)strict
                                    key:(int32_t *)outKey
                                 reason:(NSString **)reason {
    if (reason) *reason = nil;
    if (!klass || !raw || !out || !p_class_get_field_from_name || !p_field_get_offset ||
        !p_class_is_valuetype || !p_class_value_size) {
        if (reason) *reason = @"加固重建参数/API 不完整";
        return NO;
    }
    NSString *cn = XYZI2ClassName(klass);
    if (!cn || ![cn containsString:@"ObscuredInt"] || !p_class_is_valuetype(klass)) {
        if (reason) *reason = @"不是 ObscuredInt 值类型";
        return NO;
    }
    uint32_t align = 0;
    uint32_t vsize = p_class_value_size(klass, &align);
    if (vsize != 40 || len != vsize) {
        if (reason) *reason = [NSString stringWithFormat:@"加固 ObscuredInt 大小异常（vsize=%u len=%u）", vsize, len];
        return NO;
    }
    void *fKey = p_class_get_field_from_name(klass, "currentCryptoKey");
    void *fHid = p_class_get_field_from_name(klass, "hiddenValue");
    void *fFake = p_class_get_field_from_name(klass, "fakeValue");
    void *fFlags = p_class_get_field_from_name(klass, "flags");
    void *fMask = p_class_get_field_from_name(klass, "keyMask");
    void *fKInt = p_class_get_field_from_name(klass, "keyIntegrity");
    void *fSum = p_class_get_field_from_name(klass, "valueChecksum");
    void *fHon = p_class_get_field_from_name(klass, "honeypot");
    void *fMir = p_class_get_field_from_name(klass, "mirrorChecksum");
    void *fAcc = p_class_get_field_from_name(klass, "accessCounter");
    if (!fKey || !fHid || !fFake || !fFlags || !fMask || !fKInt || !fSum || !fHon || !fMir || !fAcc) {
        if (reason) *reason = @"缺少加固 ObscuredInt 字段";
        return NO;
    }
    void *fields[10] = { fKey, fHid, fFake, fFlags, fMask, fKInt, fSum, fHon, fMir, fAcc };
    size_t offs[10];
    int widths[10];
    for (int i = 0; i < 10; i++) {
        if (XYZI2FieldIsStatic(fields[i])) {
            if (reason) *reason = @"加固字段为 static";
            return NO;
        }
        offs[i] = p_field_get_offset(fields[i]);
        widths[i] = XYZI2FieldWidthOfType(p_field_get_type ? p_field_get_type(fields[i]) : NULL);
        if (offs[i] == (size_t)-1) {
            if (reason) *reason = [NSString stringWithFormat:@"加固字段 #%d 偏移未知", i];
            return NO;
        }
        // Fields 0,1,4,5,6,7,8 are read/written as int32 and must be 4 bytes.
        BOOL mustInt = (i == 0 || i == 1 || i == 4 || i == 5 || i == 6 || i == 7 || i == 8);
        if (mustInt) {
            if (widths[i] != 4) {
                if (reason) *reason = [NSString stringWithFormat:@"加固字段 #%d 宽度异常(%d)", i, widths[i]];
                return NO;
            }
        } else if (widths[i] <= 0) {
            // Preserved-only fields (fakeValue/flags/accessCounter): the writer
            // never reads or modifies them, so an unknown declared width is
            // tolerated as long as the offset is in range and unique below.
            widths[i] = 0;
        }
    }
    size_t oKey = offs[0], oHid = offs[1], oMask = offs[4], oKInt = offs[5],
           oSum = offs[6], oHon = offs[7], oMir = offs[8];
    size_t base = [self valueBaseOffsetForClass:klass vsize:NULL];
    if (base == (size_t)-1 || base != oHid) {
        if (reason) *reason = [NSString stringWithFormat:@"加固 ObscuredInt base 异常（base=%zu hid=%zu）", base, oHid];
        return NO;
    }
    for (int i = 0; i < 10; i++) {
        if (offs[i] < base) {
            if (reason) *reason = [NSString stringWithFormat:@"加固字段 #%d 越界", i];
            return NO;
        }
        if (widths[i] > 0) {
            if ((offs[i] - base) + (size_t)widths[i] > vsize) {
                if (reason) *reason = [NSString stringWithFormat:@"加固字段 #%d 越界", i];
                return NO;
            }
        } else if ((offs[i] - base) >= vsize) {
            if (reason) *reason = [NSString stringWithFormat:@"加固字段 #%d 越界", i];
            return NO;
        }
    }
    for (int i = 0; i < 10; i++) {
        for (int j = i + 1; j < 10; j++) {
            if (offs[i] == offs[j]) {
                if (reason) *reason = [NSString stringWithFormat:@"加固字段偏移重复（#%d/#%d）", i, j];
                return NO;
            }
            if (widths[i] > 0 && widths[j] > 0) {
                size_t a0 = offs[i], a1 = a0 + (size_t)widths[i];
                size_t b0 = offs[j], b1 = b0 + (size_t)widths[j];
                if (a0 < b1 && b0 < a1) {
                    if (reason) *reason = [NSString stringWithFormat:@"加固字段区间重叠（#%d/#%d）", i, j];
                    return NO;
                }
            }
        }
    }
    int32_t hid = 0, keyField = 0, mask = 0, kint = 0, sum = 0, honey = 0, mirror = 0;
    memcpy(&hid, raw + (oHid - base), 4);
    memcpy(&keyField, raw + (oKey - base), 4);
    memcpy(&mask, raw + (oMask - base), 4);
    memcpy(&kint, raw + (oKInt - base), 4);
    memcpy(&sum, raw + (oSum - base), 4);
    memcpy(&honey, raw + (oHon - base), 4);
    memcpy(&mirror, raw + (oMir - base), 4);

    int32_t key = 0;
    BOOL keyOK = NO;
    int32_t cands[3] = { 0, 0, 0 };
    int nc = 0, t = 0;
    NSString *fr = nil;
    if ([self hardenedCallOnClass:klass name:"UnmaskCryptoKey" argc:2 a:keyField b:hid c:0 strict:strict out:&t reason:&fr]) cands[nc++] = t;
    if ([self hardenedCallOnClass:klass name:"UnmaskCryptoKey" argc:2 a:keyField b:mask c:0 strict:strict out:&t reason:&fr]) cands[nc++] = t;
    cands[nc++] = keyField;
    for (int i = 0; i < nc && !keyOK; i++) {
        int32_t dec = 0, ki = 0;
        NSString *r1 = nil, *r2 = nil;
        BOOL okDec = [self hardenedCallOnClass:klass name:"Decrypt" argc:2 a:hid b:cands[i] c:0 strict:strict out:&dec reason:&r1] && dec == curVal;
        BOOL okKi = [self hardenedCallOnClass:klass name:"ComputeKeyIntegrity" argc:2 a:cands[i] b:hid c:0 strict:strict out:&ki reason:&r2] && ki == kint;
        if (okDec && okKi) { key = cands[i]; keyOK = YES; }
        if (!fr) fr = r1 ?: r2;
    }
    if (!keyOK) {
        if (reason) *reason = [NSString stringWithFormat:@"key 标定失败（cur=%d）%@", curVal, fr ? [NSString stringWithFormat:@" %@", fr] : @""];
        return NO;
    }

    int32_t cSum = 0, cHon = 0, cMv = 0, cMs = 0, cKi = 0;
    BOOL vSum = [self hardenedCallOnClass:klass name:"ComputeValueChecksum" argc:3 a:curVal b:key c:hid strict:strict out:&cSum reason:NULL] && cSum == sum;
    BOOL vHon = [self hardenedCallOnClass:klass name:"ComputeHoneypot" argc:3 a:curVal b:key c:hid strict:strict out:&cHon reason:NULL] && cHon == honey;
    BOOL vMv = [self hardenedCallOnClass:klass name:"ComputeMirrorValue" argc:3 a:curVal b:key c:hid strict:strict out:&cMv reason:NULL];
    BOOL vMs = vMv && [self hardenedCallOnClass:klass name:"ComputeMirrorChecksum" argc:3 a:cMv b:key c:hid strict:strict out:&cMs reason:NULL] && cMs == mirror;
    BOOL vKi = [self hardenedCallOnClass:klass name:"ComputeKeyIntegrity" argc:2 a:key b:hid c:0 strict:strict out:&cKi reason:NULL] && cKi == kint;
    if (!(vSum && vHon && vMs && vKi)) {
        if (reason) *reason = [NSString stringWithFormat:@"校验模型不匹配 sum=%d hon=%d mir=%d ki=%d", vSum, vHon, vMs, vKi];
        return NO;
    }
    int32_t encCur = 0;
    BOOL encFn = [self hardenedCallOnClass:klass name:"Encrypt" argc:2 a:curVal b:key c:0 strict:strict out:&encCur reason:NULL] && encCur == hid;
    BOOL xorfn = (!encFn && (curVal ^ key) == hid);
    if (!encFn && !xorfn) {
        if (reason) *reason = @"Encrypt/异或模型不匹配";
        return NO;
    }
    int32_t mKey = 0;
    BOOL keyOK2 = [self hardenedCallOnClass:klass name:"MaskCryptoKey" argc:2 a:key b:mask c:0 strict:strict out:&mKey reason:NULL] && mKey == keyField;
    if (!keyOK2) {
        if (reason) *reason = [NSString stringWithFormat:@"MaskCryptoKey 不匹配（%d vs %d）", mKey, keyField];
        return NO;
    }
    int32_t nHid = 0;
    BOOL okEnc = YES;
    if (xorfn) {
        nHid = newVal ^ key;
    } else {
        okEnc = [self hardenedCallOnClass:klass name:"Encrypt" argc:2 a:newVal b:key c:0 strict:strict out:&nHid reason:NULL];
    }
    if (!okEnc) {
        if (reason) *reason = @"Encrypt 新值失败";
        return NO;
    }
    int32_t nSum = 0, nHon = 0, nKInt = 0, nMv = 0, nMir = 0;
    BOOL okc = YES;
    okc = okc && [self hardenedCallOnClass:klass name:"ComputeValueChecksum" argc:3 a:newVal b:key c:nHid strict:strict out:&nSum reason:NULL];
    okc = okc && [self hardenedCallOnClass:klass name:"ComputeHoneypot" argc:3 a:newVal b:key c:nHid strict:strict out:&nHon reason:NULL];
    okc = okc && [self hardenedCallOnClass:klass name:"ComputeKeyIntegrity" argc:2 a:key b:nHid c:0 strict:strict out:&nKInt reason:NULL];
    okc = okc && [self hardenedCallOnClass:klass name:"ComputeMirrorValue" argc:3 a:newVal b:key c:nHid strict:strict out:&nMv reason:NULL];
    okc = okc && [self hardenedCallOnClass:klass name:"ComputeMirrorChecksum" argc:3 a:nMv b:key c:nHid strict:strict out:&nMir reason:NULL];
    if (!okc) {
        if (reason) *reason = @"新值校验和计算失败";
        return NO;
    }
    // Pure static self-check (no boxing / no op_Implicit on the new struct).
    int32_t decNew = 0, encBack = 0;
    BOOL decOK = [self hardenedCallOnClass:klass name:"Decrypt" argc:2 a:nHid b:key c:0 strict:strict out:&decNew reason:NULL] && decNew == newVal;
    BOOL backOK = xorfn ? ((nHid ^ key) == newVal)
                        : ([self hardenedCallOnClass:klass name:"Encrypt" argc:2 a:newVal b:key c:0 strict:strict out:&encBack reason:NULL] && encBack == nHid);
    if (!decOK || !backOK) {
        if (reason) *reason = @"新结构静态自证失败";
        return NO;
    }
    memcpy(out, raw, vsize);
    memcpy(out + (oHid - base), &nHid, 4);
    memcpy(out + (oKInt - base), &nKInt, 4);
    memcpy(out + (oSum - base), &nSum, 4);
    memcpy(out + (oHon - base), &nHon, 4);
    memcpy(out + (oMir - base), &nMir, 4);
    if (outKey) *outKey = key;
    return YES;
}

+ (BOOL)locateObscuredIntListElement:(void *)list index:(int32_t)index
                             outKlass:(void **)outKlass outPtr:(uint8_t **)outPtr
                              outCap:(int32_t *)outCap outVS:(uint32_t *)outVS
                            outAlign:(uint32_t *)outAlign outStride:(size_t *)outStride
                              outRaw:(uint8_t *)outRaw reason:(NSString **)reason {
    if (reason) *reason = nil;
    if (!list || !p_object_get_class || !p_class_get_field_from_name || !p_field_get_value_object ||
        !p_array_length || !p_class_value_size || !p_object_unbox || !p_runtime_invoke) {
        if (reason) *reason = @"IL2CPP API 不完整";
        return NO;
    }
    void *lklass = p_object_get_class(list);
    NSString *lcn = XYZI2ClassName(lklass);
    if (!lcn || ![lcn containsString:@"List"]) {
        if (reason) *reason = @"不是 List 对象";
        return NO;
    }
    int32_t n = [self listCount:list];
    if (n <= 0 || n > 4096 || index < 0 || index >= n) {
        if (reason) *reason = [NSString stringWithFormat:@"Count/索引异常(n=%d idx=%d)", n, index];
        return NO;
    }
    void *el = [self listItem:list index:index];
    if (!el) { if (reason) *reason = @"get_Item 返回空"; return NO; }
    void *klass = p_object_get_class(el);
    NSString *cn = klass ? XYZI2ClassName(klass) : nil;
    if (!cn || ![cn containsString:@"ObscuredInt"]) {
        if (reason) *reason = [NSString stringWithFormat:@"元素类不是 ObscuredInt（%@）", cn ?: @"?"];
        return NO;
    }
    uint32_t align = 0;
    uint32_t vsize = p_class_value_size(klass, &align);
    if (vsize != 40) {
        if (reason) *reason = [NSString stringWithFormat:@"元素大小异常(%u)，期望 40", vsize];
        return NO;
    }
    size_t stride = vsize;
    if (align > 1) stride = ((vsize + align - 1) / align) * align;
    if (stride < vsize || stride > 64) {
        if (reason) *reason = [NSString stringWithFormat:@"元素步长异常(%zu align=%u)", stride, align];
        return NO;
    }
    void *ub0 = p_object_unbox(el);
    if (!ub0) { if (reason) *reason = @"unbox 失败"; return NO; }
    uint8_t raw0[64];
    memcpy(raw0, ub0, 40);
    void *itemsField = p_class_get_field_from_name(lklass, "_items");
    if (!itemsField || XYZI2FieldIsStatic(itemsField)) {
        if (reason) *reason = @"List 缺少 _items 字段";
        return NO;
    }
    if (p_field_get_type && p_type_get_name) {
        const char *itn = p_type_get_name(p_field_get_type(itemsField));
        if (itn) {
            NSString *its = @(itn);
            if (![its containsString:@"ObscuredInt"] || ![its containsString:@"[]"]) {
                if (reason) *reason = [NSString stringWithFormat:@"_items 声明类型异常(%@)", its];
                return NO;
            }
        }
    }
    void *arr = p_field_get_value_object(itemsField, list);
    if (!arr) { if (reason) *reason = @"_items 为空"; return NO; }
    void *aklass = p_object_get_class(arr);
    NSString *acn = aklass ? XYZI2ClassName(aklass) : nil;
    if (!acn || ![acn hasSuffix:@"[]"] || ![acn containsString:@"ObscuredInt"]) {
        if (reason) *reason = [NSString stringWithFormat:@"_items 对象异常(%@)", acn ?: @"?"];
        return NO;
    }
    int32_t cap = (int32_t)p_array_length(arr);
    if (cap < n) {
        if (reason) *reason = [NSString stringWithFormat:@"容量不足(cap=%d count=%d)", cap, n];
        return NO;
    }
    uint8_t *basePtr = (uint8_t *)arr + 32;
    for (int32_t i = 0; i < n; i++) {
        void *bi = [self listItem:list index:i];
        if (!bi) { if (reason) *reason = [NSString stringWithFormat:@"get_Item(%d) 返回空", i]; return NO; }
        void *ubi = p_object_unbox(bi);
        if (!ubi) { if (reason) *reason = [NSString stringWithFormat:@"unbox(%d) 失败", i]; return NO; }
        if (memcmp(basePtr + (size_t)i * stride, ubi, 40) != 0) {
            if (reason) *reason = [NSString stringWithFormat:@"数组元素定位校验失败(元素 %d 原始字节不匹配)", i];
            return NO;
        }
    }
    if (outKlass) *outKlass = klass;
    if (outPtr) *outPtr = basePtr + (size_t)index * stride;
    if (outCap) *outCap = cap;
    if (outVS) *outVS = vsize;
    if (outAlign) *outAlign = align;
    if (outStride) *outStride = stride;
    if (outRaw) memcpy(outRaw, raw0, 40);
    return YES;
}

+ (NSString *)layoutSummaryForObscuredIntList:(void *)list {
    if (!list) return @"(null)";
    NSString *lcn = [self classNameOf:list];
    int32_t n = [self listCount:list];
    if (!lcn || ![lcn containsString:@"List"] || n < 0)
        return [NSString stringWithFormat:@"class=%@ count=%d (not List)", lcn ?: @"?", n];
    void *lklass = p_object_get_class(list);
    void *itemsField = (lklass && p_class_get_field_from_name)
        ? p_class_get_field_from_name(lklass, "_items") : NULL;
    void *arr = (itemsField && !XYZI2FieldIsStatic(itemsField) && p_field_get_value_object)
        ? p_field_get_value_object(itemsField, list) : NULL;
    int32_t cap = (arr && p_array_length) ? (int32_t)p_array_length(arr) : -1;
    if (n == 0)
        return [NSString stringWithFormat:@"count=0 capacity=%d (no elements)", cap];
    void *klass = NULL;
    uint8_t *ptr = NULL;
    int32_t cap2 = 0;
    uint32_t vs = 0, al = 0;
    size_t stride = 0;
    uint8_t raw[64];
    memset(raw, 0, sizeof(raw));
    NSString *why = nil;
    BOOL ok = [self locateObscuredIntListElement:list index:0 outKlass:&klass outPtr:&ptr
                                          outCap:&cap2 outVS:&vs outAlign:&al outStride:&stride
                                          outRaw:raw reason:&why];
    size_t base = klass ? [self valueBaseOffsetForClass:klass vsize:NULL] : (size_t)-1;
    return [NSString stringWithFormat:@"count=%d capacity=%d elemClass=%@ vsize=%u align=%u stride=%zu base=%zu allMemcmp=%d%@",
            n, cap2 >= 0 ? cap2 : cap, klass ? XYZI2ClassName(klass) : @"?", vs, al, stride, base,
            ok ? 1 : 0, ok ? @"" : [NSString stringWithFormat:@" why=%@", why ?: @"?"]];
}

+ (BOOL)writeObscuredIntListItem:(void *)list index:(int32_t)index value:(int32_t)value
                      writtenRaw:(NSData **)writtenRaw didWrite:(BOOL *)outDidWrite
                          reason:(NSString **)reason {
    if (reason) *reason = nil;
    if (writtenRaw) *writtenRaw = nil;
    if (outDidWrite) *outDidWrite = NO;
    void *klass = NULL;
    uint8_t *ptr = NULL;
    int32_t cap = 0;
    uint32_t vs = 0, al = 0;
    size_t stride = 0;
    uint8_t rawOld[64];
    memset(rawOld, 0, sizeof(rawOld));
    NSString *why = nil;
    if (![self locateObscuredIntListElement:list index:index outKlass:&klass outPtr:&ptr
                                     outCap:&cap outVS:&vs outAlign:&al outStride:&stride
                                     outRaw:rawOld reason:&why]) {
        if (reason) *reason = why ?: @"布局自证失败";
        return NO;
    }
    void *el = [self listItem:list index:index];
    int32_t curVal = 0;
    if (!el || ![self readIntFromObject:el value:&curVal]) {
        if (reason) *reason = @"当前元素解码失败";
        return NO;
    }
    if (curVal == value) {
        if (writtenRaw) *writtenRaw = [NSData dataWithBytes:rawOld length:vs];
        return YES;
    }
    uint8_t nb[64];
    memset(nb, 0, sizeof(nb));
    int32_t key = 0;
    NSString *rwhy = nil;
    if (![self rebuildHardenedObscuredIntClass:klass raw:rawOld len:vs curVal:curVal
                                        newVal:value out:nb strict:YES key:&key reason:&rwhy]) {
        if (reason) *reason = rwhy ?: @"加固重建失败";
        return NO;
    }
    if (memcmp(ptr, rawOld, vs) != 0) {
        if (reason) *reason = @"写入前目标元素字节已变化";
        return NO;
    }
    XYZTraceC("obscuredList: write idx=%d %d->%d key=%d", index, curVal, value, key);
    if (outDidWrite) *outDidWrite = YES;
    memcpy(ptr, nb, vs);
    void *el2 = [self listItem:list index:index];
    int32_t rb = 0;
    void *ub2 = el2 ? p_object_unbox(el2) : NULL;
    BOOL readOK = el2 && [self readIntFromObject:el2 value:&rb] && rb == value;
    BOOL rawOK = ub2 && memcmp(ub2, nb, vs) == 0;
    if (readOK && rawOK) {
        if (writtenRaw) *writtenRaw = [NSData dataWithBytes:nb length:vs];
        XYZTraceC("obscuredList: write ok idx=%d val=%d", index, value);
        return YES;
    }
    memcpy(ptr, rawOld, vs);
    void *el3 = [self listItem:list index:index];
    int32_t rb3 = 0;
    void *ub3 = el3 ? p_object_unbox(el3) : NULL;
    BOOL restDec = el3 && [self readIntFromObject:el3 value:&rb3] && rb3 == curVal;
    BOOL restRaw = ub3 && memcmp(ub3, rawOld, vs) == 0;
    if (reason) *reason = [NSString stringWithFormat:@"写入回读不一致(rb=%d rawOK=%d restore=%d/%d)",
                           rb, rawOK ? 1 : 0, restDec ? 1 : 0, restRaw ? 1 : 0];
    return NO;
}

+ (BOOL)restoreObscuredIntListItem:(void *)list index:(int32_t)index
                              raw:(NSData *)raw reason:(NSString **)reason {
    if (reason) *reason = nil;
    if (!raw || raw.length != 40) {
        if (reason) *reason = @"原始字节长度不是 40";
        return NO;
    }
    void *klass = NULL;
    uint8_t *ptr = NULL;
    int32_t cap = 0;
    uint32_t vs = 0, al = 0;
    size_t stride = 0;
    uint8_t rawNow[64];
    memset(rawNow, 0, sizeof(rawNow));
    NSString *why = nil;
    if (![self locateObscuredIntListElement:list index:index outKlass:&klass outPtr:&ptr
                                     outCap:&cap outVS:&vs outAlign:&al outStride:&stride
                                     outRaw:rawNow reason:&why]) {
        if (reason) *reason = why ?: @"布局自证失败";
        return NO;
    }
    memcpy(ptr, raw.bytes, 40);
    void *el2 = [self listItem:list index:index];
    void *ub2 = el2 ? p_object_unbox(el2) : NULL;
    if (!ub2 || memcmp(ub2, raw.bytes, 40) != 0) {
        if (reason) *reason = @"恢复后原始字节回读不一致";
        return NO;
    }
    return YES;
}

+ (NSString *)strictSignatureSummaryForHardenedObscuredIntClass:(void *)klass {
    if (!klass || !p_class_get_methods) return @"(class missing)";
    static const struct { const char *name; int argc; } reqs[] = {
        {"Decrypt", 2}, {"Encrypt", 2}, {"MaskCryptoKey", 2}, {"UnmaskCryptoKey", 2},
        {"ComputeKeyIntegrity", 2}, {"ComputeValueChecksum", 3}, {"ComputeHoneypot", 3},
        {"ComputeMirrorValue", 3}, {"ComputeMirrorChecksum", 3},
    };
    NSMutableString *out = [NSMutableString string];
    for (size_t r = 0; r < sizeof(reqs) / sizeof(reqs[0]); r++) {
        int total = 0, match = 0, strictOK = 0;
        void *iter = NULL;
        int guard = 0;
        while (guard++ < 2000) {
            void *m = p_class_get_methods(klass, &iter);
            if (!m) break;
            const char *mn = p_method_get_name ? p_method_get_name(m) : NULL;
            if (!mn || strcmp(mn, reqs[r].name) != 0) continue;
            total++;
            if (!p_method_get_param_count || (int)p_method_get_param_count(m) != reqs[r].argc) continue;
            match++;
            BOOL st = XYZI2MethodIsStatic(m) ? YES : NO;
            void *rt = p_method_get_return_type ? p_method_get_return_type(m) : NULL;
            BOOL rtOK = XYZI2TypeIsExactInt32(rt);
            BOOL psOK = YES;
            for (int i = 0; i < reqs[r].argc; i++) {
                void *pt = p_method_get_param ? p_method_get_param(m, (uint32_t)i) : NULL;
                if (!XYZI2TypeIsExactInt32(pt)) psOK = NO;
            }
            if (st && rtOK && psOK) strictOK++;
        }
        if (r) [out appendString:@" "];
        [out appendFormat:@"%s/%d(t=%d,m=%d,s=%d)", reqs[r].name, reqs[r].argc,
                         total, match, (match == 1 && strictOK == 1) ? 1 : 0];
    }
    return out;
}

#pragma mark - v40.0.90 feature helpers

+ (void *)classInImage:(NSString *)imageName namespace:(const char *)ns name:(const char *)name {
    if (![self ready] || imageName.length == 0 || !name) return NULL;
    if (!p_domain_get || !p_domain_get_assemblies || !p_assembly_get_image ||
        !p_image_get_name || !p_class_from_name) return NULL;
    void *domain = p_domain_get();
    if (!domain) return NULL;
    size_t count = 0;
    void **assemblies = p_domain_get_assemblies(domain, &count);
    if (!assemblies) return NULL;
    for (size_t i = 0; i < count; i++) {
        void *image = p_assembly_get_image(assemblies[i]);
        if (!image) continue;
        const char *in = p_image_get_name(image);
        if (!in) continue;
        NSString *iname = [NSString stringWithUTF8String:in];
        if (![iname isEqualToString:imageName]) continue;
        return p_class_from_name(image, ns ? ns : "", name);
    }
    return NULL;
}

// Strict instance-method contract check used by the v40.0.90 helpers.
static BOOL XYZI2StrictInstance(void *klass, const char *name, NSArray<NSString *> *params, NSString *ret) {
    if (!klass || !name || !params || !ret) return NO;
    if (!p_class_get_method_from_name || !p_method_get_return_type || !p_type_get_name ||
        !p_method_get_param) return NO;
    void *m = p_class_get_method_from_name(klass, name, (int)params.count);
    if (!m || XYZI2MethodIsStatic(m)) return NO;
    const char *rt = p_type_get_name(p_method_get_return_type(m));
    if (!rt || ![ret isEqualToString:[NSString stringWithUTF8String:rt]]) return NO;
    for (NSUInteger i = 0; i < params.count; i++) {
        void *pt = p_method_get_param(m, (uint32_t)i);
        const char *pn = pt ? p_type_get_name(pt) : NULL;
        if (!pn || ![params[i] isEqualToString:[NSString stringWithUTF8String:pn]]) return NO;
    }
    return YES;
}

static void *XYZI2CoreClass(NSString *name) {
    if (name.length == 0) return NULL;
    void *c = [XYZI2 classInImage:@"mscorlib.dll" namespace:"System" name:name.UTF8String];
    if (!c) c = [XYZI2 classInImage:@"System.Private.CoreLib.dll" namespace:"System" name:name.UTF8String];
    if (!c) c = [XYZI2 classNamed:name.UTF8String];
    if (c && ![[XYZI2 qualifiedClassNameOfClass:c] isEqualToString:[@"System." stringByAppendingString:name]]) return NULL;
    return c;
}

+ (BOOL)dictionaryStringIntEntries:(void *)dict
                              keys:(NSArray<NSString *> **)outKeys
                            values:(NSArray<NSNumber *> **)outValues
                             error:(NSString **)error {
    if (outKeys) *outKeys = nil;
    if (outValues) *outValues = nil;
    if (!dict || !p_object_get_class || !p_runtime_invoke) {
        if (error) *error = @"字典对象为空";
        return NO;
    }
    void *klass = p_object_get_class(dict);
    NSString *cn = XYZI2ClassName(klass);
    if (![cn containsString:@"Dictionary"]) {
        if (error) *error = [NSString stringWithFormat:@"不是字典类型：%@", cn];
        return NO;
    }
    // Contract: get_Count()->Int32, get_Keys()->KeyCollection with
    // CopyTo(String[], Int32)->Void, get_Item(String)->Int32. This avoids
    // invoking instance methods on boxed value-type enumerators.
    if (!XYZI2StrictInstance(klass, "get_Count", @[], @"System.Int32") ||
        !XYZI2StrictInstance(klass, "get_Item", @[@"System.String"], @"System.Int32")) {
        if (error) *error = [NSString stringWithFormat:@"字典方法契约不符：%@", cn];
        return NO;
    }
    void *getKeysMi = p_class_get_method_from_name(klass, "get_Keys", 0);
    if (!getKeysMi || XYZI2MethodIsStatic(getKeysMi)) {
        if (error) *error = @"缺少实例方法 get_Keys/0";
        return NO;
    }
    int32_t count = [self listCount:dict];
    if (count < 0 || count > 4096) {
        if (error) *error = [NSString stringWithFormat:@"字典数量异常：%d", count];
        return NO;
    }
    NSMutableArray<NSString *> *ks = [NSMutableArray array];
    NSMutableArray<NSNumber *> *vs = [NSMutableArray array];
    if (count > 0) {
        void *exc = NULL;
        void *keysObj = p_runtime_invoke(getKeysMi, dict, NULL, &exc);
        if (exc || !keysObj) {
            if (error) *error = @"get_Keys 调用失败";
            return NO;
        }
        void *kk = p_object_get_class(keysObj);
        NSString *kcn = XYZI2ClassName(kk);
        if (!kcn || ![kcn containsString:@"KeyCollection"] ||
            !XYZI2StrictInstance(kk, "CopyTo", @[@"System.String[]", @"System.Int32"], @"System.Void")) {
            if (error) *error = [NSString stringWithFormat:@"KeyCollection 契约不符：%@", kcn ?: @"?"];
            return NO;
        }
        void *strClass = XYZI2CoreClass(@"String");
        if (!strClass) {
            if (error) *error = @"找不到 System.String 类";
            return NO;
        }
        if (!p_array_new) {
            if (error) *error = @"缺少 il2cpp_array_new";
            return NO;
        }
        void *arr = p_array_new(strClass, (size_t)count);
        if (!arr || [self arrayLength:arr] != count || ![XYZI2ClassName(p_object_get_class(arr)) containsString:@"String[]"]) {
            if (error) *error = @"String[] 分配失败";
            return NO;
        }
        int32_t zero = 0;
        void *copyParams[2] = { arr, &zero };
        exc = NULL;
        [self invokeOn:keysObj class:kk method:"CopyTo" argc:2 params:copyParams exception:&exc];
        if (exc) {
            if (error) *error = @"KeyCollection.CopyTo 抛异常";
            return NO;
        }
        NSMutableSet<NSString *> *seen = [NSMutableSet set];
        for (int32_t i = 0; i < count; i++) {
            void *keyObj = [self objectArrayElement:arr index:i];
            if (!keyObj) {
                if (error) *error = [NSString stringWithFormat:@"字典键[%d]为空", i];
                return NO;
            }
            NSString *k = [self stringFromIl2Cpp:keyObj];
            if (!k) {
                if (error) *error = [NSString stringWithFormat:@"字典键[%d]不是字符串", i];
                return NO;
            }
            if ([seen containsObject:k]) {
                if (error) *error = @"字典键重复";
                return NO;
            }
            [seen addObject:k];
            void *ip[1] = { keyObj };
            exc = NULL;
            void *valObj = [self invokeOn:dict class:klass method:"get_Item" argc:1 params:ip exception:&exc];
            int32_t v = 0;
            if (exc || !valObj || ![self readIntFromObject:valObj value:&v]) {
                if (error) *error = [NSString stringWithFormat:@"读取字典值失败：%@", k];
                return NO;
            }
            [ks addObject:k];
            [vs addObject:@(v)];
        }
    }
    int32_t count2 = [self listCount:dict];
    if (count2 != count || (int32_t)ks.count != count) {
        if (error) *error = @"字典在读取期间变化";
        return NO;
    }
    if (outKeys) *outKeys = ks;
    if (outValues) *outValues = vs;
    return YES;
}

+ (void *)newInt32ArrayWithValues:(const int32_t *)values count:(int32_t)count reason:(NSString **)reason {
    if (reason) *reason = nil;
    if (count < 0 || count > 4096) {
        if (reason) *reason = [NSString stringWithFormat:@"数组长度异常：%d", count];
        return NULL;
    }
    if (!p_array_new) {
        if (reason) *reason = @"缺少 il2cpp_array_new";
        return NULL;
    }
    void *i32 = XYZI2CoreClass(@"Int32");
    if (!i32 || !p_class_is_valuetype || !p_class_is_valuetype(i32)) {
        if (reason) *reason = @"找不到 System.Int32 值类型类";
        return NULL;
    }
    void *arr = p_array_new(i32, (size_t)count);
    if (!arr) {
        if (reason) *reason = @"il2cpp_array_new 返回空";
        return NULL;
    }
    void *ak = p_object_get_class ? p_object_get_class(arr) : NULL;
    NSString *an = ak ? XYZI2ClassName(ak) : nil;
    if ([self arrayLength:arr] != count || !an || ![an containsString:@"Int32[]"]) {
        if (reason) *reason = [NSString stringWithFormat:@"新数组类型/长度回读不符：%@", an ?: @"?"];
        return NULL;
    }
    int32_t *data = (int32_t *)((uint8_t *)arr + 32);
    for (int32_t i = 0; i < count; i++) data[i] = values ? values[i] : 0;
    return arr;
}

+ (void *)objectArrayElement:(void *)array index:(int32_t)index {
    int32_t len = [self arrayLength:array];
    if (len < 0 || index < 0 || index >= len) return NULL;
    void *ak = p_object_get_class ? p_object_get_class(array) : NULL;
    NSString *an = ak ? XYZI2ClassName(ak) : nil;
    if (!an || ![an containsString:@"[]"]) return NULL;
    if ([an containsString:@"Int32[]"] || [an containsString:@"Single[]"] ||
        [an containsString:@"Boolean[]"] || [an containsString:@"Byte[]"] || [an containsString:@"Int64[]"]) return NULL;
    void **data = (void **)((uint8_t *)array + 32);
    return data[index];
}

// Read-only helper: sample up to `limit` keys of a Dictionary<string, ...>
// via get_Keys -> KeyCollection.CopyTo(String[],0). Used by diagnostics and by
// the gated adaptive archive-key probe. No game method mutates state; any
// contract mismatch returns what was read and (when requested) the failed
// step. NOTE: CopyTo copies the ENTIRE collection, so the destination array
// must be allocated with `count` elements even when only `limit` keys are
// wanted — a smaller array makes CopyTo throw ArgumentException.
+ (NSArray<NSString *> *)stringKeysOfDictionary:(void *)dict limit:(NSInteger)limit error:(NSString **)error {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    if (error) *error = nil;
    if (!dict || limit <= 0 || !p_object_get_class || !p_runtime_invoke) {
        if (error) *error = @"参数或反射 API 缺失";
        return out;
    }
    void *klass = p_object_get_class(dict);
    NSString *cn = XYZI2ClassName(klass);
    if (!cn || ![cn containsString:@"Dictionary"]) {
        if (error) *error = [NSString stringWithFormat:@"非字典类型：%@", cn ?: @"?"];
        return out;
    }
    if (!XYZI2StrictInstance(klass, "get_Count", @[], @"System.Int32")) {
        if (error) *error = [NSString stringWithFormat:@"%@ get_Count 契约不符", cn];
        return out;
    }
    int32_t count = [self listCount:dict];
    if (count <= 0 || count > 4096) {
        if (error) *error = [NSString stringWithFormat:@"count=%d", count];
        return out;
    }
    void *getKeysMi = p_class_get_method_from_name(klass, "get_Keys", 0);
    if (!getKeysMi || XYZI2MethodIsStatic(getKeysMi)) {
        if (error) *error = @"缺少实例方法 get_Keys/0";
        return out;
    }
    void *exc = NULL;
    void *keysObj = p_runtime_invoke(getKeysMi, dict, NULL, &exc);
    if (exc || !keysObj) {
        if (error) *error = [NSString stringWithFormat:@"get_Keys 调用失败 exc=%p", exc];
        return out;
    }
    void *kk = p_object_get_class(keysObj);
    if (!kk || !XYZI2StrictInstance(kk, "CopyTo", @[@"System.String[]", @"System.Int32"], @"System.Void")) {
        if (error) *error = [NSString stringWithFormat:@"KeyCollection CopyTo 契约不符：%@", kk ? (XYZI2ClassName(kk) ?: @"?") : @"nil"];
        return out;
    }
    void *strClass = XYZI2CoreClass(@"String");
    if (!strClass || !p_array_new) {
        if (error) *error = [NSString stringWithFormat:@"String 类=%@ p_array_new=%d", strClass ? @"ok" : @"nil", p_array_new ? 1 : 0];
        return out;
    }
    int32_t want = MIN(count, (int32_t)limit);
    // CopyTo needs room for the whole collection; read only the first `want`.
    void *arr = p_array_new(strClass, (size_t)count);
    if (!arr || [self arrayLength:arr] != count) {
        if (error) *error = [NSString stringWithFormat:@"String[](%d) 分配失败", count];
        return out;
    }
    int32_t zero = 0;
    void *copyParams[2] = { arr, &zero };
    exc = NULL;
    [self invokeOn:keysObj class:kk method:"CopyTo" argc:2 params:copyParams exception:&exc];
    if (exc) {
        if (error) *error = [NSString stringWithFormat:@"CopyTo(arr=%d,0) 抛异常 exc=%p", count, exc];
        return out;
    }
    for (int32_t i = 0; i < want; i++) {
        void *keyObj = [self objectArrayElement:arr index:i];
        NSString *k = keyObj ? [self stringFromIl2Cpp:keyObj] : nil;
        if (!k) { if (error) *error = [NSString stringWithFormat:@"键[%d]无法解码", i]; break; }
        [out addObject:k];
    }
    return out;
}

+ (NSArray<NSString *> *)stringKeysOfDictionary:(void *)dict limit:(NSInteger)limit {
    return [self stringKeysOfDictionary:dict limit:limit error:NULL];
}

+ (BOOL)writeIntFieldRawExact:(void *)obj
                    fieldName:(NSString *)fieldName
                        value:(int32_t)value
                         kind:(NSString **)kindOut
                       reason:(NSString **)reason {
    if (kindOut) *kindOut = nil;
    if (reason) *reason = nil;
    if (!obj || fieldName.length == 0) {
        if (reason) *reason = @"参数为空";
        return NO;
    }
    if (!p_object_get_class || !p_class_get_field_from_name || !p_field_get_type ||
        !p_type_get_name || !p_class_from_type || !p_field_get_offset || !p_field_get_value_object) {
        if (reason) *reason = @"IL2CPP API 不完整";
        return NO;
    }
    void *klass = p_object_get_class(obj);
    void *field = p_class_get_field_from_name(klass, fieldName.UTF8String);
    if (!field || XYZI2FieldIsStatic(field)) {
        if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 不存在或为静态", fieldName];
        return NO;
    }
    void *type = p_field_get_type(field);
    const char *tn = type ? p_type_get_name(type) : NULL;
    NSString *tns = tn ? [NSString stringWithUTF8String:tn] : @"";
    void *fklass = type ? XYZI2ClassOfType(type) : NULL;
    if (!fklass) {
        if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 类型不可解析", fieldName];
        return NO;
    }
    size_t foff = p_field_get_offset(field);
    if (foff == (size_t)-1) {
        if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 偏移无效", fieldName];
        return NO;
    }
    uint8_t *base = (uint8_t *)obj;
    if (p_class_is_valuetype && p_class_is_valuetype(klass)) {
        void *ub = p_object_unbox(obj);
        if (ub) base = (uint8_t *)ub;
    }

    if ([tns containsString:@"ObscuredInt"]) {
        if (!p_class_value_size || !p_object_unbox || !p_field_get_value_object) {
            if (reason) *reason = @"ObscuredInt 所需 API 缺失";
            return NO;
        }
        BOOL hardened = p_class_get_field_from_name(fklass, "valueChecksum") != NULL ||
                        p_class_get_field_from_name(fklass, "keyIntegrity") != NULL ||
                        p_class_get_field_from_name(fklass, "honeypot") != NULL;
        if (!hardened) {
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 不是加固 ObscuredInt，拒绝", fieldName];
            return NO;
        }
        uint32_t vs = p_class_value_size(fklass, NULL);
        if (vs != 40) {
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 加固大小异常(%u)", fieldName, vs];
            return NO;
        }
        void *boxed = p_field_get_value_object(field, obj);
        int32_t cur = 0;
        if (!boxed || ![self readIntFromObject:boxed value:&cur]) {
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 当前值解码失败", fieldName];
            return NO;
        }
        uint8_t *raw = (uint8_t *)p_object_unbox(boxed);
        if (!raw) {
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 解箱失败", fieldName];
            return NO;
        }
        uint8_t oldBytes[40];
        memcpy(oldBytes, raw, 40);
        uint8_t dry[128];
        memset(dry, 0, sizeof(dry));
        int32_t dummyKey = 0;
        NSString *why = nil;
        if (![self rebuildHardenedObscuredIntClass:fklass raw:oldBytes len:40 curVal:cur newVal:cur
                                               out:dry strict:NO key:&dummyKey reason:&why]) {
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 加固标定失败：%@", fieldName, why ?: @"?"];
            return NO;
        }
        if (memcmp(dry, oldBytes, 40) != 0) {
            if (kindOut) *kindOut = @"obscured";
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 加固 dry-run 与原始字节不一致，拒绝", fieldName];
            return NO;
        }
        BOOL ok = [self writeIntField:field obj:obj type:type value:value];
        if (ok) {
            if (kindOut) *kindOut = @"obscured";
            return YES;
        }
        NSData *after = [self rawBytesOfMember:obj name:fieldName];
        if (after && after.length == 40 && memcmp(after.bytes, oldBytes, 40) == 0) {
            if (kindOut) *kindOut = @"obscured";
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 写入回读失败，已还原", fieldName];
            return NO;
        }
        NSString *rwhy = nil;
        BOOL restored = [self writeRawBytes:obj name:fieldName
                                       data:[NSData dataWithBytes:oldBytes length:40] reason:&rwhy];
        NSData *after2 = [self rawBytesOfMember:obj name:fieldName];
        BOOL same2 = after2 && after2.length == 40 && memcmp(after2.bytes, oldBytes, 40) == 0;
        BOOL fullyRestored = restored && same2;
        if (kindOut) *kindOut = fullyRestored ? @"obscured" : @"obscured-restore-failed";
        if (reason) *reason = fullyRestored
            ? [NSString stringWithFormat:@"字段 %@ 写入回读失败，已还原", fieldName]
            : [NSString stringWithFormat:@"字段 %@ 写入回读失败且还原原始字节未确认（%@）", fieldName, rwhy ?: @"-"];
        return NO;
    }

    if ([tns containsString:@"ObscuredBool"]) {
        if (!p_class_value_size || !p_object_unbox || !p_field_get_value_object) {
            if (reason) *reason = @"ObscuredBool 所需 API 缺失";
            return NO;
        }
        uint32_t vs = p_class_value_size(fklass, NULL);
        if (vs == 0 || vs > 16) {
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ ObscuredBool 大小异常(%u)", fieldName, vs];
            return NO;
        }
        // Fail closed on hardened ACTk variants (checksums we cannot recompute).
        if (p_class_get_field_from_name(fklass, "valueChecksum") != NULL ||
            p_class_get_field_from_name(fklass, "keyIntegrity") != NULL ||
            p_class_get_field_from_name(fklass, "honeypot") != NULL ||
            p_class_get_field_from_name(fklass, "mirrorChecksum") != NULL) {
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 为加固 ObscuredBool（暂不支持原始写入），拒绝", fieldName];
            return NO;
        }
        void *boxed = p_field_get_value_object(field, obj);
        int32_t cur = 0;
        if (!boxed || ![self readIntFromObject:boxed value:&cur]) {
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 当前 ObscuredBool 解码失败", fieldName];
            return NO;
        }
        uint8_t *raw = (uint8_t *)p_object_unbox(boxed);
        if (!raw) { if (reason) *reason = @"ObscuredBool 解箱失败"; return NO; }
        uint8_t oldB[16];
        memcpy(oldB, raw, vs);
        size_t base = [self valueBaseOffsetForClass:fklass vsize:NULL];
        void *fHid = p_class_get_field_from_name(fklass, "hiddenValue");
        if (!fHid) fHid = p_class_get_field_from_name(fklass, "hidden");
        void *fFake = p_class_get_field_from_name(fklass, "fakeValue");
        void *fActive = p_class_get_field_from_name(fklass, "fakeValueActive");
        void *fKey = p_class_get_field_from_name(fklass, "currentCryptoKey");
        if (!fKey) fKey = p_class_get_field_from_name(fklass, "cryptoKey");
        if (!fKey) fKey = p_class_get_field_from_name(fklass, "key");
        if (base == (size_t)-1 || !fHid) {
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ ObscuredBool 布局不可识别", fieldName];
            return NO;
        }
        size_t oH = p_field_get_offset(fHid);
        if (oH < base || (oH - base) >= vs) {
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ ObscuredBool hidden 偏移异常", fieldName];
            return NO;
        }
        size_t oHrel = oH - base;
        BOOL hasKey = NO;
        size_t oKrel = 0;
        uint8_t keyB = 0;
        if (fKey) {
            size_t oK = p_field_get_offset(fKey);
            if (oK >= base && (oK - base) < vs) {
                hasKey = YES;
                oKrel = oK - base;
                keyB = oldB[oKrel];
            }
        }
        (void)oKrel;
        int32_t hidVal = oldB[oHrel] ? 1 : 0;
        int32_t model = hasKey ? (hidVal ^ (keyB ? 1 : 0)) : hidVal;
        if (model != (cur ? 1 : 0)) {
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ ObscuredBool 标定不一致(model=%d cur=%d)", fieldName, model, cur ? 1 : 0];
            return NO;
        }
        uint8_t nb[16];
        memcpy(nb, oldB, vs);
        uint8_t k = hasKey ? (keyB ? 1 : 0) : 0;
        nb[oHrel] = (uint8_t)(((value != 0) ? 1 : 0) ^ k);
        if (fFake) {
            size_t oF = p_field_get_offset(fFake);
            if (oF >= base && (oF - base) < vs) nb[oF - base] = value ? 1 : 0;
        }
        if (fActive) {
            size_t oA = p_field_get_offset(fActive);
            if (oA >= base && (oA - base) < vs) nb[oA - base] = 1;
        }
        uint8_t *dstBase = (uint8_t *)obj;
        if (p_class_is_valuetype && p_class_is_valuetype(klass)) {
            void *ub = p_object_unbox(obj);
            if (ub) dstBase = (uint8_t *)ub;
        }
        memcpy(dstBase + foff, nb, vs);
        int32_t chk = -1;
        void *b2 = p_field_get_value_object(field, obj);
        BOOL decodedOK = b2 && [self readIntFromObject:b2 value:&chk] && ((chk != 0) ? 1 : 0) == ((value != 0) ? 1 : 0);
        NSData *after = [self rawBytesOfMember:obj name:fieldName];
        BOOL bytesOK = after && after.length == vs && memcmp(after.bytes, nb, vs) == 0;
        if (decodedOK && bytesOK) {
            if (kindOut) *kindOut = @"obscuredbool";
            return YES;
        }
        memcpy(dstBase + foff, oldB, vs);
        NSData *after2 = [self rawBytesOfMember:obj name:fieldName];
        BOOL restored = after2 && after2.length == vs && memcmp(after2.bytes, oldB, vs) == 0;
        if (kindOut) *kindOut = restored ? @"obscuredbool" : @"obscuredbool-restore-failed";
        if (reason) *reason = [NSString stringWithFormat:@"字段 %@ ObscuredBool 回读=%d(期望%d)，%@", fieldName, chk, value ? 1 : 0, restored ? @"已还原" : @"还原未确认"];
        return NO;
    }

    if ([tns isEqualToString:@"System.Int32"] || [tns isEqualToString:@"Int32"] ||
        (p_class_is_enum && p_class_is_enum(fklass))) {
        uint32_t vs = p_class_value_size ? p_class_value_size(fklass, NULL) : 0;
        if (vs != 4) {
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 整数大小异常(%u)", fieldName, vs];
            return NO;
        }
        int32_t old = 0;
        memcpy(&old, base + foff, 4);
        if (p_class_is_enum && p_class_is_enum(fklass)) {
            void *b = p_field_get_value_object(field, obj);
            int32_t dv = 0;
            if (!b || ![self readIntFromObject:b value:&dv] || dv != old) {
                if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 枚举读取校验失败", fieldName];
                return NO;
            }
        }
        memcpy(base + foff, &value, 4);
        int32_t now = 0;
        memcpy(&now, base + foff, 4);
        void *b2 = p_field_get_value_object(field, obj);
        int32_t dv2 = 0;
        BOOL ok = b2 && [self readIntFromObject:b2 value:&dv2] && dv2 == value && now == value;
        if (ok) {
            if (kindOut) *kindOut = (p_class_is_enum && p_class_is_enum(fklass)) ? @"enum" : @"int32";
            return YES;
        }
        memcpy(base + foff, &old, 4);
        int32_t chk = 0;
        memcpy(&chk, base + foff, 4);
        if (chk != old) {
            if (kindOut) *kindOut = @"int32-restore-failed";
            if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 回读=%d(期望%d)，原始值还原失败", fieldName, dv2, value];
            return NO;
        }
        if (kindOut) *kindOut = @"int32";
        if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 回读=%d(期望%d)，已还原", fieldName, dv2, value];
        return NO;
    }

    if ([tns isEqualToString:@"System.Boolean"] || [tns isEqualToString:@"Boolean"]) {
        uint8_t old = base[foff];
        base[foff] = value ? 1 : 0;
        void *b = p_field_get_value_object(field, obj);
        int32_t dv = 0;
        BOOL ok = b && [self readIntFromObject:b value:&dv] && dv == (value ? 1 : 0) && base[foff] == (value ? 1 : 0);
        if (ok) {
            if (kindOut) *kindOut = @"bool";
            return YES;
        }
        base[foff] = old;
        if (kindOut) *kindOut = @"bool";
        if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 布尔回读=%d(期望%d)，已还原", fieldName, dv, value ? 1 : 0];
        return NO;
    }

    if (reason) *reason = [NSString stringWithFormat:@"字段 %@ 声明类型不支持：%@", fieldName, tns];
    return NO;
}

#pragma mark - v41.0.9 ties helpers (GC handles & Int32 literal static fields)

+ (uint32_t)gcHandleNew:(void *)obj pinned:(BOOL)pinned {
    if (!obj || !p_gchandle_new) return 0;
    return p_gchandle_new(obj, pinned ? 1 : 0);
}

+ (void *)gcHandleTarget:(uint32_t)handle {
    if (handle == 0 || !p_gchandle_get_target) return NULL;
    return p_gchandle_get_target(handle);
}

+ (void)gcHandleFree:(uint32_t)handle {
    if (handle == 0 || !p_gchandle_free) return;
    p_gchandle_free(handle);
}

+ (BOOL)readStaticInt32LiteralOfClass:(void *)klass
                                field:(const char *)fieldName
                                value:(int32_t *)value {
    if (value) *value = 0;
    if (!klass || !fieldName || !value) return NO;
    if (!p_class_get_field_from_name || !p_field_get_flags ||
        !p_field_get_type || !p_type_get_name || !p_field_static_get_value) {
        return NO;
    }
    void *field = p_class_get_field_from_name(klass, fieldName);
    if (!field) return NO;
    uint32_t flags = p_field_get_flags(field);
    if ((flags & 0x40u) == 0) return NO;
    void *ft = p_field_get_type(field);
    const char *tn = ft ? p_type_get_name(ft) : NULL;
    if (!tn) return NO;
    NSString *tns = [NSString stringWithUTF8String:tn];
    if (!tns || ![tns isEqualToString:@"System.Int32"]) return NO;
    int32_t v = 0;
    p_field_static_get_value(field, &v);
    *value = v;
    return YES;
}

#pragma mark - v41.0.10 archive sync reflection helpers

+ (void *)invokeMethodInfo:(void *)method
                        on:(void *)obj
                    params:(void **)params
                 exception:(void **)exception
                    reason:(NSString **)reason {
    if (exception) *exception = NULL;
    if (reason) *reason = nil;
    if (![self ready]) { if (reason) *reason = @"IL2CPP 未就绪"; return NULL; }
    if (!method) { if (reason) *reason = @"方法指针为空"; return NULL; }
    if (!p_runtime_invoke || !p_method_get_class || !p_class_is_assignable_from || !p_method_get_flags) {
        if (reason) *reason = @"缺少 IL2CPP 调用 API";
        return NULL;
    }
    BOOL isStatic = XYZI2MethodIsStatic(method);
    if (obj == NULL && !isStatic) {
        if (reason) *reason = @"实例方法缺少接收者对象";
        return NULL;
    }
    if (obj != NULL && isStatic) {
        if (reason) *reason = @"静态方法不应传入实例对象";
        return NULL;
    }
    if (obj != NULL) {
        if (!p_object_get_class) { if (reason) *reason = @"缺少 il2cpp_object_get_class"; return NULL; }
        void *objClass = p_object_get_class(obj);
        void *decl = p_method_get_class(method);
        if (!objClass || !decl || !p_class_is_assignable_from(decl, objClass)) {
            if (reason) *reason = @"方法接收者类型不匹配";
            return NULL;
        }
    }
    void *exc = NULL;
    void *res = p_runtime_invoke(method, isStatic ? NULL : obj, params, &exc);
    if (exc) {
        if (exception) *exception = exc;
        if (reason) *reason = [NSString stringWithFormat:@"游戏方法抛出异常：%@",
                               [self formatIl2CppException:exc maxLength:120] ?: @"?"];
        return NULL;
    }
    return res;
}

+ (void *)paramClassOfMethodInfo:(void *)method index:(uint32_t)index {
    if (!method || !p_method_get_param_count || !p_method_get_param) return NULL;
    if (index >= p_method_get_param_count(method)) return NULL;
    void *pt = p_method_get_param(method, index);
    return pt ? XYZI2ClassOfType(pt) : NULL;
}

+ (NSString *)paramTypeNameOfMethodInfo:(void *)method index:(uint32_t)index {
    if (!method || !p_method_get_param_count || !p_method_get_param || !p_type_get_name) return nil;
    if (index >= p_method_get_param_count(method)) return nil;
    void *pt = p_method_get_param(method, index);
    const char *tn = pt ? p_type_get_name(pt) : NULL;
    return tn ? [NSString stringWithUTF8String:tn] : nil;
}

+ (void *)typeObjectOfClass:(void *)klass {
    if (!klass || !p_class_get_type || !p_type_get_object) return NULL;
    void *t = p_class_get_type(klass);
    return t ? p_type_get_object(t) : NULL;
}

+ (NSArray<NSValue *> *)methodsNamed:(const char *)name
                                argc:(int)argc
                             onClass:(void *)klass
                          wantStatic:(BOOL)wantStatic
                             retType:(NSString *)ret {
    NSMutableArray<NSValue *> *out = [NSMutableArray array];
    if (![self ready] || !klass || !name || !p_class_get_methods || !p_method_get_name ||
        !p_method_get_param_count || !p_method_get_flags) {
        return out;
    }
    void *cur = klass;
    for (int depth = 0; depth < 64 && cur; depth++) {
        void *iter = NULL;
        int guard = 0;
        while (guard++ < 4096) {
            void *m = p_class_get_methods(cur, &iter);
            if (!m) break;
            if (p_method_get_class && p_method_get_class(m) != cur) continue;
            if (p_method_is_generic && p_method_is_generic(m)) continue;
            const char *mn = p_method_get_name(m);
            if (!mn || strcmp(mn, name) != 0) continue;
            if ((int)p_method_get_param_count(m) != argc) continue;
            if (XYZI2MethodIsStatic(m) != wantStatic) continue;
            if (ret.length > 0) {
                if (!p_method_get_return_type || !p_type_get_name) continue;
                void *rt = p_method_get_return_type(m);
                const char *rtn = rt ? p_type_get_name(rt) : NULL;
                if (!rtn || ![ret isEqualToString:[NSString stringWithUTF8String:rtn]]) continue;
            }
            [out addObject:[NSValue valueWithPointer:m]];
        }
        if (out.count > 0) break;
        cur = [self classParent:cur];
    }
    return out;
}

@end
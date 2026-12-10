#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Low-level IL2CPP reflection helpers shared by the advanced feature layer.
/// Everything degrades to nil/NO when the runtime is not ready, so callers can
/// surface a readable error instead of crashing the game.
@interface XYZI2 : NSObject

+ (BOOL)ready;

/// Finds a class by short name across every loaded assembly.
+ (void * _Nullable)classNamed:(const char *)name;

/// Metadata / value inspection (diagnostics only).
+ (NSString *)classSummary:(void *)klass;
+ (NSString *)fieldsSummary:(void *)klass;
+ (NSString *)methodsSummary:(void *)klass;
+ (NSString *)valuesSummaryFor:(void *)obj class:(void *)klass;

/// Scene object first (like the original mod), then singleton field/getter.
+ (void * _Nullable)instanceOfClass:(void *)klass;

/// Member access by ordered candidate names. `used` reports which name matched.
+ (void * _Nullable)getObjectMember:(void *)obj
                              names:(NSArray<NSString *> *)names
                               used:(NSString * _Nullable * _Nullable)used;

+ (BOOL)readIntMember:(void *)obj
                names:(NSArray<NSString *> *)names
               value:(int32_t *)value
                 used:(NSString * _Nullable * _Nullable)used;

+ (BOOL)writeIntMember:(void *)obj
                 names:(NSArray<NSString *> *)names
                 value:(int32_t)value
                  used:(NSString * _Nullable * _Nullable)used;

+ (BOOL)readStringMember:(void *)obj
                   names:(NSArray<NSString *> *)names
                  value:(NSString * _Nullable * _Nullable)value
                    used:(NSString * _Nullable * _Nullable)used;

+ (BOOL)writeStringMember:(void *)obj
                    names:(NSArray<NSString *> *)names
                    value:(NSString *)value
                     used:(NSString * _Nullable * _Nullable)used;

/// Collection helpers (System.Collections.Generic.List<T>).
+ (int32_t)listCount:(void *)list;
+ (void * _Nullable)listItem:(void *)list index:(int32_t)index;

+ (BOOL)hasMethod:(void *)klass name:(const char *)name argc:(int)argc;

/// Invokes an instance/static method resolved by name + parameter count.
+ (void * _Nullable)invokeOn:(void *)obj
                      class:(void *)klass
                     method:(const char *)method
                        argc:(int)argc
                      params:(void * _Nullable * _Nullable)params
                   exception:(void ** _Nullable)exception;

/// Decodes/encodes an integer field value that may be plain Int32 or ACTk
/// ObscuredInt. Returns NO when the type is unsupported.
+ (BOOL)readIntFromObject:(void *)boxed value:(int32_t *)value;
+ (void * _Nullable)boxInt:(int32_t)value forFieldType:(void *)type;

@end

NS_ASSUME_NONNULL_END
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Step trace shared by the whole mod. Each call appends one line and fsyncs
/// before returning, so a freeze leaves the blocking call as the last line.
NSString *XYZTraceFilePath(void);
/// Seconds since the single shared trace clock started (first trace call).
/// Shared by XYZTrace/XYZTraceC and the request-filter observation lines so
/// every line in the log is comparable on one time base.
double XYZTraceNow(void);
void XYZTrace(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);

/// Same log, but formats into a C buffer and never allocates a Foundation
/// object. Used on paths where a corrupted heap would otherwise hide the hang
/// inside the logging call itself.
void XYZTraceC(const char *fmt, ...);

/// Low-level IL2CPP reflection helpers shared by the advanced feature layer.
/// Everything degrades to nil/NO when the runtime is not ready, so callers can
/// surface a readable error instead of crashing the game.
@interface XYZI2 : NSObject

+ (BOOL)ready;

/// Finds a class by short name across every loaded assembly.
+ (void * _Nullable)classNamed:(const char *)name;
+ (void * _Nullable)classInNamespace:(const char *)ns name:(const char *)name;

+ (NSString *)classNameOf:(void * _Nullable)obj;
+ (NSString *)typeNameOfClass:(void * _Nullable)klass;
+ (NSString *)typeNameOf:(void * _Nullable)obj;

/// Declared type name of a field on `obj` (e.g. "System.Int32", "ObscuredInt"),
/// or nil when the field does not exist. Used to refuse writes whose declared
/// type does not match what the caller expects.
+ (NSString * _Nullable)typeNameOfMemberNamed:(NSString *)name on:(void *)obj;

/// Metadata / value inspection (diagnostics only).
+ (NSString *)classSummary:(void *)klass;
+ (NSString *)fieldsSummary:(void *)klass;
+ (NSString *)methodsSummary:(void *)klass;
+ (NSString *)valuesSummaryFor:(void *)obj class:(void *)klass;

/// Scene object first (like the original mod), then singleton field/getter.
+ (void * _Nullable)instanceOfClass:(void *)klass;

/// Resolves a manager from the known global holder (e.g. UtralMgrUtil) by
/// trying each zero-argument property getter in order, then falls back to
/// instanceOfClass on `managerClassName`.
+ (void * _Nullable)managerFromHolder:(NSArray<NSString *> *)getters
                      managerClassName:(const char *)managerClassName;

/// Invokes a 1-argument method, matching the argument to its declared type:
/// Int32/Int64 receive `intArg`, reference/value-object params receive
/// `objArg`. Returns nil and leaves `handled` NO when the method is missing or
/// the signature cannot be matched.
+ (void * _Nullable)invokeAdaptiveOn:(void *)obj
                               class:(void *)klass
                              method:(const char *)method
                           objArgument:(void * _Nullable)objArg
                           intArgument:(int32_t)intArg
                             exception:(void ** _Nullable)exception;

/// 2-argument variant: (object, int) or (int, int) depending on signature.
+ (void * _Nullable)invokeAdaptive2On:(void *)obj
                                class:(void *)klass
                               method:(const char *)method
                            objArgument:(void * _Nullable)objArg
                            intArgument:(int32_t)intArg
                           secondIntArgument:(int32_t)secondIntArg
                              exception:(void ** _Nullable)exception;

/// Unambiguous 2-argument form: `method(objArg, intArg)` where parameter 0 is
/// a reference/value-object and parameter 1 is Int32. Refuses to call when the
/// declared signature is anything else, so a wrong pointer can never reach the
/// runtime.
+ (void * _Nullable)invokeObjectIntOn:(void *)obj
                                class:(void *)klass
                               method:(const char *)method
                          objArgument:(void * _Nullable)objArg
                          intArgument:(int32_t)intArg
                            exception:(void ** _Nullable)exception;

/// "name(T1,T2)->R" for diagnostics.
+ (NSString *)signatureOf:(void *)klass method:(const char *)name argc:(int)argc;

/// Same but includes parameter names when the metadata provides them.
+ (NSString *)signatureWithNamesOf:(void *)klass method:(const char *)name argc:(int)argc;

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

/// IL2CPP string <-> NSString.
+ (NSString *)stringFromIl2Cpp:(void * _Nullable)str;
+ (void * _Nullable)newString:(NSString *)s;
/// Length / bounded prefix of an IL2CPP string without copying the whole string.
+ (uint32_t)lengthOfIl2CppString:(void * _Nullable)str;
+ (NSString * _Nullable)stringPrefixOfIl2Cpp:(void * _Nullable)str maxLength:(NSUInteger)maxLen;
/// Bounded single-line summary of an il2cpp exception (diagnostics only).
+ (NSString * _Nullable)formatIl2CppException:(void * _Nullable)exc maxLength:(NSUInteger)maxLen;

/// Copies one field's raw value (including a hardened struct) between two
/// objects of the same class. Both sides are already-valid encodings, so no
/// encoding logic is involved.
+ (BOOL)copyFieldNamed:(const char *)name from:(void *)src to:(void *)dst;

/// Copies a field between two objects that need not be the same class, as long
/// as both fields hold the same value type. Raw memcpy, no boxing.
+ (BOOL)copyFieldNamed:(const char *)srcName from:(void *)src
          toFieldNamed:(const char *)dstName on:(void *)dst;

/// Collection helpers (System.Collections.Generic.List<T>).
+ (int32_t)listCount:(void *)list;
+ (void * _Nullable)listItem:(void *)list index:(int32_t)index;
+ (int32_t)arrayLength:(void *)array;
+ (BOOL)int32ArrayElement:(void *)array index:(int32_t)index value:(int32_t *)value;
+ (BOOL)floatArrayElement:(void *)array index:(int32_t)index value:(float *)value;

+ (BOOL)hasMethod:(void *)klass name:(const char *)name argc:(int)argc;

/// v40.0.93 reference-style method resolution (mirrors reference _FPMFind 0x328bc):
/// walk klass and its parents (<= 64 levels). At each level enumerate declared
/// methods named `name` with parameter count == argc. A full match requires the
/// static flag, return type name and every parameter type name to match too.
/// The first level with exactly one full match wins; >1 full match on a level is
/// ambiguous (NULL); a level with no full match falls through to the parent.
+ (void * _Nullable)resolveMethodExact:(const char *)name
                                  argc:(int)argc
                     onClassOrParents:(void *)klass
                            wantStatic:(BOOL)wantStatic
                               retType:(NSString *)ret
                                params:(NSArray<NSString *> *)params
                                reason:(NSString * _Nullable * _Nullable)reason;
/// Parent-aware lookup by name + parameter count only (first match found).
+ (void * _Nullable)resolveMethodLoose:(const char *)name
                                 argc:(int)argc
                    onClassOrParents:(void *)klass;
+ (void * _Nullable)classParent:(void *)klass;
/// Diagnostics: signatures of every method named `name` on the class and its parents.
+ (NSArray<NSString *> *)signaturesOfMethodsNamed:(const char *)name
                                 onClassAndParents:(void *)klass
                                             limit:(NSInteger)limit;
/// Diagnostics: "field:type field:type ..." for declared fields (including parents).
+ (NSString *)fieldTypeSummaryOfClass:(void *)klass limit:(NSInteger)limit;
+ (NSString *)fieldTypeSummaryOfObject:(void *)obj limit:(NSInteger)limit;
/// Diagnostics: "f1:Type=1 f2:Type=? ..." for the given field names on obj.
+ (NSString *)typedFieldValuesOfObject:(void *)obj fieldNames:(NSArray<NSString *> *)names;
/// Diagnostics-only: checks whether an enum class declares a static literal
/// field with the given Int32 value (e.g. AllItems). Pure reflection + static
/// field read; no game method invocation. Returns NO when reflection APIs are
/// missing or the class is not an Int32-backed enum.
+ (BOOL)enumClass:(void *)enumClass containsInt:(int32_t)value outMemberName:(NSString * _Nullable * _Nullable)outName;
+ (NSInteger)enumClassMemberCount:(void *)enumClass;

/// Declared parameter type names / classes for a method.
+ (NSArray<NSString *> * _Nullable)paramClassNamesOf:(void *)klass method:(const char *)name argc:(int)argc;
+ (void * _Nullable)paramClassOf:(void *)klass method:(const char *)name argc:(int)argc index:(int)index;

/// Object/field construction helpers used to rebuild server response objects.
+ (void * _Nullable)newObjectOfClass:(void *)klass;
+ (void * _Nullable)classOfFieldNamed:(void *)klass name:(const char *)name;
+ (void * _Nullable)firstListFieldInClass:(void *)klass name:(NSString * _Nullable * _Nullable)outName;
+ (BOOL)listAdd:(void *)list object:(void *)object;
+ (BOOL)listSetItem:(void *)list index:(int32_t)index object:(void *)object;
/// Strict in-place write for List<int>: requires a List class with a unique
/// non-static set_Item(Int32,Int32)->Void overload; reads the element back via
/// get_Item to verify the write before returning YES.
+ (BOOL)setIntListItem:(void *)list index:(int32_t)index value:(int32_t)value;
+ (BOOL)setObjectMember:(void *)obj names:(NSArray<NSString *> *)names value:(void *)value used:(NSString * _Nullable * _Nullable)used;
/// v41.0.2: strict reference-field write via il2cpp_field_set_value_object
/// (null-safe), checking the declared field type against typeFragment and
/// verifying the readback pointer equals value.
+ (BOOL)setObjectFieldExact:(void *)obj
                      field:(NSString *)field
               expectedType:(NSString * _Nullable)typeFragment
                      value:(void * _Nullable)value
                     reason:(NSString * _Nullable * _Nullable)reason;

/// Invokes an instance/static method resolved by name + parameter count.
/// NOTE: il2cpp_class_get_method_from_name matches name + argc only. When a
/// class has overloads with the same argc (e.g. UIGameManager.GetRoleSkinList
/// (HeroData) and (Int32)), this can select the wrong overload. Use
/// invokeExactOn:class:method:retType:paramTypes:params:exception:reason: for
/// any call whose signature is known (reference always resolves by full
/// signature via _FPMFind 0x328bc before invoking through 0x32c34).
+ (void * _Nullable)invokeOn:(void *)obj
                      class:(void *)klass
                     method:(const char *)method
                        argc:(int)argc
                      params:(void * _Nullable * _Nullable)params
                   exception:(void ** _Nullable)exception;

/// Reference 0x328bc + 0x32c34 exact invocation. Resolves the method by full
/// signature: name + argc + static flag (obj == NULL) + return type name +
/// every parameter type name (walking the class and its parents, <= 64
/// levels, unique full match on the first level that has one; argc > 16 and
/// byref/generic signatures are rejected like the reference). When obj != NULL
/// the target class is always object_get_class(obj) (a differing `klass` is
/// rejected) and the receiver check is fail-closed: il2cpp_method_get_class,
/// il2cpp_object_get_class and il2cpp_class_is_assignable_from must exist and
/// the method's declaring class must be assignable from the object's class
/// (mirrors 0x32cbc-0x32d44). Then calls il2cpp_runtime_invoke on the resolved
/// MethodInfo. Argument convention: reference types (String/arrays/objects) are
/// passed as the object pointer directly; value types (Int32/Boolean/enums)
/// as a pointer to the value storage. Void methods return NULL with *reason
/// nil on success, so callers MUST test *reason (and *exception), not the
/// NULL result. On any failure (resolve failure, receiver mismatch, game
/// exception) returns NULL and sets *reason; *exception is also set for a game
/// exception; *reason is nil only on success.
+ (void * _Nullable)invokeExactOn:(void * _Nullable)obj
                            class:(void * _Nullable)klass
                           method:(const char *)name
                          retType:(NSString *)ret
                       paramTypes:(NSArray<NSString *> *)paramTypes
                           params:(void * _Nullable * _Nullable)params
                        exception:(void ** _Nullable)exception
                           reason:(NSString * _Nullable * _Nullable)reason;

/// v40.0.101 reference _FPMFind 0x328bc + _FPMCall 0x32c34 with an explicit
/// declaring class. Unlike invokeExactOn:class:..., `declaredClass` may be a
/// base class of the object's runtime class (e.g. System.Array for a synthesized
/// array class): the method is resolved by full signature on `declaredClass`
/// and its parents, then the receiver check is
/// il2cpp_class_is_assignable_from(method->klass, object_get_class(obj))
/// (mirrors 0x32d14-0x32d44) instead of klass == objClass. `obj == NULL` means
/// a static method; a static method with a non-nil obj and an instance method
/// with a nil obj are both rejected (mirrors 0x32cbc-0x32d10). Fail-closed when
/// any required IL2CPP API is missing. Known differences from the reference:
/// the ctx busy flag and the 0x324d4 result-object/type post-check are not
/// ported (result decoding still verifies the returned object's class), and
/// type names are compared through il2cpp_type_get_name only.
+ (void * _Nullable)invokeExactOn:(void * _Nullable)obj
                    declaredClass:(void * _Nullable)klass
                           method:(const char *)name
                          retType:(NSString *)ret
                       paramTypes:(NSArray<NSString *> *)paramTypes
                           params:(void * _Nullable * _Nullable)params
                        exception:(void ** _Nullable)exception
                           reason:(NSString * _Nullable * _Nullable)reason;

/// Decodes/encodes an integer field value that may be plain Int32 or ACTk
/// ObscuredInt. Returns NO when the type is unsupported.
+ (BOOL)readIntFromObject:(void *)boxed value:(int32_t *)value;
+ (void * _Nullable)boxInt:(int32_t)value forFieldType:(void *)type;

/// Float members (Single / ObscuredFloat) for read-only display.
+ (BOOL)readFloatFromObject:(void *)boxed value:(float *)value;

/// Reads a field directly (no getter), returns boxed value or NULL.
+ (void * _Nullable)fieldObjectNamed:(NSString *)name on:(void *)obj;
+ (BOOL)readFloatMember:(void *)obj
                  names:(NSArray<NSString *> *)names
                  value:(float *)value
                   used:(NSString * _Nullable * _Nullable)used;

/// Diagnostics-only helpers. All are read-only.
+ (BOOL)isArrayObject:(void *)obj;
+ (BOOL)readInt64FromObject:(void *)boxed value:(int64_t *)value;
+ (BOOL)readInt64Member:(void *)obj names:(NSArray<NSString *> *)names value:(int64_t *)value used:(NSString * _Nullable * _Nullable)used;
+ (void * _Nullable)staticMemberOfClass:(void *)klass names:(NSArray<NSString *> *)names used:(NSString * _Nullable * _Nullable)used;
+ (BOOL)readStaticIntOfClass:(void *)klass names:(NSArray<NSString *> *)names value:(int32_t *)value used:(NSString * _Nullable * _Nullable)used;
+ (NSArray<NSString *> *)methodNamesOfClass:(void *)klass containing:(NSString * _Nullable)fragment;

/// Value-type metadata helpers (for building Nullable<T> arguments).
+ (uint32_t)valueSizeOfClass:(void *)klass;
+ (size_t)fieldOffsetNamed:(NSString *)name onClass:(void *)klass;

/// M1b-0 probe helpers (all read-only).
+ (NSString *)qualifiedClassNameOfClass:(void *)klass;
+ (NSString *)imageNameOfClass:(void *)klass;
+ (NSString * _Nullable)typeNameOfFieldNamed:(NSString *)name onClass:(void *)klass;
+ (BOOL)methodIsStatic:(void *)klass name:(const char *)name argc:(int)argc;
+ (NSString *)fullSignatureOfMethodNamed:(const char *)name argc:(int)argc onClass:(void *)klass;
+ (NSString *)returnTypeNameOfMethodNamed:(const char *)name argc:(int)argc onClass:(void *)klass;
+ (NSArray<NSString *> *)signaturesOfMethodsOnClass:(void *)klass
                                         containing:(NSString * _Nullable)fragment
                                              limit:(NSInteger)limit
                                              total:(NSInteger * _Nullable)total;
+ (NSArray<NSString *> *)signaturesOfOverloadsNamed:(const char *)name onClass:(void *)klass;
+ (BOOL)class:(void *)superClass isAssignableFrom:(void *)subClass;
/// Copy of the unboxed bytes of a boxed value-type object (<= 512 bytes).
+ (NSData * _Nullable)rawValueDataOfBoxed:(void *)boxed;
/// Object-header base offset for a value type (16 when it fits, else min field offset).
+ (size_t)valueBaseOffsetForClass:(void *)klass vsize:(uint32_t * _Nullable)outVSize;
+ (NSString *)layoutSummaryOfClass:(void *)klass;
+ (NSArray<NSString *> *)rawFieldsDecodedOfBoxed:(void *)boxed;
/// Strict static pure-function caller: unique overload, static, exact System.Int32
/// params and return, and name in the fixed whitelist (Decrypt/Encrypt/MaskCryptoKey/
/// UnmaskCryptoKey/Compute*/EncodeFakeValue). Traces before/after every call.
+ (BOOL)callStaticIntStrict:(void *)klass
                       name:(const char *)name
                      argc:(int)argc
                         a:(int32_t)a
                         b:(int32_t)b
                         c:(int32_t)c
                       out:(int32_t *)out
                    reason:(NSString * _Nullable * _Nullable)reason;

/// M1b-1 ACTk ObscuredFloat write helpers (calibrated with the game's own static
/// Encrypt(Single,Int32)->Int32 / Decrypt(Int32,Int32)->Single; never calls
/// op_Implicit encode, .ctor or field_set_value).
+ (BOOL)checkFloatWriteModel:(void *)obj name:(NSString *)name reason:(NSString * _Nullable * _Nullable)reason;
+ (BOOL)writeFloatMember:(void *)obj name:(NSString *)name value:(float)value reason:(NSString * _Nullable * _Nullable)reason;
/// v41.0.2: writes ObscuredFloat via writeFloatMember or plain System.Single via
/// a type-checked field_set_value with readback and raw restore on mismatch.
+ (BOOL)writeSingleFieldExact:(void *)obj name:(NSString *)name value:(float)value reason:(NSString * _Nullable * _Nullable)reason;

/// Raw copy of a non-static value-type field (e.g. the 24-byte ObscuredFloat or
/// the hardened ObscuredInt struct) and byte-exact restore with readback.
+ (NSData * _Nullable)rawBytesOfMember:(void *)obj name:(NSString *)name;
+ (BOOL)writeRawBytes:(void *)obj name:(NSString *)name data:(NSData *)data reason:(NSString * _Nullable * _Nullable)reason;

/// M1b-2 hardened ObscuredInt list helpers (List<ObscuredInt>, e.g. changeAttributeID).
/// All three fail closed: the backing array slot is proven by matching every
/// boxed element's raw bytes at the computed address before anything is written.
+ (NSString * _Nullable)layoutSummaryForObscuredIntList:(void * _Nullable)list;
+ (BOOL)writeObscuredIntListItem:(void *)list index:(int32_t)index value:(int32_t)value
                      writtenRaw:(NSData * _Nullable * _Nullable)writtenRaw
                        didWrite:(BOOL * _Nullable)outDidWrite
                          reason:(NSString * _Nullable * _Nullable)reason;
+ (BOOL)restoreObscuredIntListItem:(void *)list index:(int32_t)index
                              raw:(NSData *)raw reason:(NSString * _Nullable * _Nullable)reason;
/// Read-only signature check for the hardened ObscuredInt static helpers used
/// by buildStrict (no invocation).
+ (NSString * _Nullable)strictSignatureSummaryForHardenedObscuredIntClass:(void *)klass;

/// Popup guard IL2CPP accessors. Every call fails closed (NO/NULL) when the
/// required runtime symbol or metadata check is missing. Only
/// staticSetObjectFieldToNull writes (a static reference field -> NULL).
+ (BOOL)fieldAccessAPIsAvailable;
+ (void * _Nullable)fieldNamed:(const char *)name onClass:(void *)klass;
+ (void * _Nullable)parentClassOfField:(void *)field;
+ (uint32_t)flagsOfField:(void *)field;
+ (void * _Nullable)classOfObject:(void *)obj;
+ (BOOL)staticGetObjectField:(void *)field outValue:(void * _Nullable * _Nullable)outValue;
+ (BOOL)staticSetObjectFieldToNull:(void *)field;
+ (NSArray<NSValue *> *)classesMatchingNameFragment:(NSString *)fragment limit:(NSInteger)limit;

/// Direct-win support (v40.0.89, read-only): typed static/instance field readers
/// that verify the declared field type before decoding, unique active scene
/// object enumeration (UnityEngine.Object.FindObjectsOfType) and
/// activeInHierarchy checks. All fail closed.
+ (BOOL)readStaticTypedIntOfClass:(void *)klass
                            field:(const char *)fieldName
                     expectedType:(NSString *)typeFragment
                            value:(int32_t *)value
                             used:(NSString * _Nullable * _Nullable)used;
+ (BOOL)readIntFieldExactly:(void *)obj
                      field:(const char *)name
               expectedType:(NSString *)typeFragment
                      value:(int32_t *)value
                       used:(NSString * _Nullable * _Nullable)used;
+ (BOOL)isActiveInHierarchy:(void *)obj;
+ (NSArray<NSValue *> *)activeSceneObjectsOfClass:(void *)klass;

/// v40.0.90 feature helpers. All reads/type checks fail closed.
/// Exact-image class lookup (e.g. "IOSSDK.dll" + "" + "IOSSDK"); no classNamed fallback.
+ (void * _Nullable)classInImage:(NSString *)imageName
                       namespace:(const char *)ns
                            name:(const char *)name;
/// Reads a Dictionary<string,int> through get_Keys() -> KeyCollection.CopyTo(String[],0)
/// plus get_Item(String) -> Int32. Verifies those exact contracts, key uniqueness, count <= 4096 and count stability.
+ (BOOL)dictionaryStringIntEntries:(void *)dict
                              keys:(NSArray<NSString *> * _Nullable * _Nullable)outKeys
                            values:(NSArray<NSNumber *> * _Nullable * _Nullable)outValues
                             error:(NSString * _Nullable * _Nullable)error;
/// Allocates a System.Int32[] via il2cpp_array_new and fills it (data at +32).
+ (void * _Nullable)newInt32ArrayWithValues:(const int32_t * _Nullable)values
                                       count:(int32_t)count
                                      reason:(NSString * _Nullable * _Nullable)reason;
/// Reference-type array element (data at +32, 8-byte stride).
+ (void * _Nullable)objectArrayElement:(void *)array index:(int32_t)index;

/// Read-only: samples up to `limit` keys of a Dictionary<string, ...>.
/// `error` (optional) receives the first failed step when the result is empty.
+ (NSArray<NSString *> *)stringKeysOfDictionary:(void *)dict limit:(NSInteger)limit;
+ (NSArray<NSString *> *)stringKeysOfDictionary:(void *)dict
                                           limit:(NSInteger)limit
                                           error:(NSString * _Nullable * _Nullable)error;
/// Strict field writer for the v40.0.90 pipelines. It NEVER calls
/// il2cpp_field_set_value / property setters / op_Implicit. Supported declared
/// types: hardened ObscuredInt (dry-run rebuild byte-equal to the live 40B
/// struct, then raw memcpy, readback, byte-exact restore on failure), exact
/// System.Int32, Int32-backed enums and System.Boolean. Anything else fails
/// closed. `kind` reports obscured/int32/enum/bool or "obscured-restore-failed".
+ (BOOL)writeIntFieldRawExact:(void *)obj
                    fieldName:(NSString *)fieldName
                        value:(int32_t)value
                         kind:(NSString * _Nullable * _Nullable)kind
                       reason:(NSString * _Nullable * _Nullable)reason;

/// v41.0.9 ties helpers: fail-closed GC root management and strict Int32
/// literal/const static field reader (flags bit 0x40 + exact System.Int32).
+ (uint32_t)gcHandleNew:(void *)obj pinned:(BOOL)pinned;
+ (void * _Nullable)gcHandleTarget:(uint32_t)handle;
+ (void)gcHandleFree:(uint32_t)handle;
+ (BOOL)readStaticInt32LiteralOfClass:(void *)klass
                                field:(const char *)fieldName
                                value:(int32_t *)value;

/// v41.0.10 archive sync helpers: invoke a pre-resolved MethodInfo, inspect
/// parameter metadata on a MethodInfo, enumerate matching methods, and obtain
/// a managed System.Type object for a runtime class.
+ (void * _Nullable)invokeMethodInfo:(void *)method
                                  on:(void * _Nullable)obj
                              params:(void * _Nullable * _Nullable)params
                           exception:(void ** _Nullable)exception
                              reason:(NSString * _Nullable * _Nullable)reason;
+ (void * _Nullable)paramClassOfMethodInfo:(void *)method index:(uint32_t)index;
+ (NSString * _Nullable)paramTypeNameOfMethodInfo:(void *)method index:(uint32_t)index;
+ (void * _Nullable)typeObjectOfClass:(void *)klass;
+ (NSArray<NSValue *> *)methodsNamed:(const char *)name
                                argc:(int)argc
                             onClass:(void *)klass
                          wantStatic:(BOOL)wantStatic
                             retType:(NSString * _Nullable)ret;

@end

NS_ASSUME_NONNULL_END
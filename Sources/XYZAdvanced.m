#import "XYZAdvanced.h"
#import "XYZI2.h"
#import "XYZItemTable.h"
#import "XYZConfigVault.h"
#import "XYZVersion.h"
#import "XYZRequestFilter.h"
#import "XYZLicenseManager.h"
#import "XYZSecStr.h"
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>
#import <stdarg.h>
#import <string.h>
#import <math.h>
#import <stdlib.h>

static NSString *const kXYZAdvErrorDomain = @"ox.adv";

static NSError *XYZAdvError(NSString *msg) {
    return [NSError errorWithDomain:kXYZAdvErrorDomain
                               code:1
                           userInfo:@{NSLocalizedDescriptionKey: msg}];
}

// v40.0.84: process-static lock set when an equipment save outcome is
// unconfirmed (save exception / post-save readback mismatch). Memory only;
// cleared by restarting the app. Blocks every equipment write/save entry.
static BOOL XYZAdvSlotSaveUnconfirmed = NO;

// v40.0.96: process-static lock for account (宇宙警备队) writes when a
// post-save state cannot be confirmed. Memory only; cleared by restart.
static BOOL XYZAdvAccountDomainLocked = NO;

// v41.0.14: process-static lock for zecter (变身器) writes when a post-save
// state cannot be confirmed. Memory only; cleared by restart.
static BOOL XYZAdvZecterSaveUnconfirmed = NO;

static BOOL XYZAdvFlushLocalPlayerPrefs(const char *tag);

static NSError *XYZAdvUnconfirmedError(NSString *msg) {
    return [NSError errorWithDomain:kXYZAdvErrorDomain
                               code:2
                           userInfo:@{NSLocalizedDescriptionKey: msg ?: @"结果未确认",
                                      @"XYZUnconfirmed": @YES}];
}

static NSString *XYZAdvSlotLockMessage(void) {
    return @"上次保存结果未确认，本会话已锁定装备写入；请重启游戏核对";
}

static BOOL XYZAdvWriteBackup(NSString *key, id obj);
static void *XYZAdvSlotFindUniqueByUid(void *list, int64_t uid, int *outMatches, int32_t *outIdx);

#pragma mark - Step trace

// The implementation lives in XYZI2 so the low-level writer can log too; this
// replaces the old local copy. Every line is fsync'd before the call it
// describes, so a freeze leaves the blocking call as the last line.
#define XYZAdvTrace XYZTrace

static void *XYZAdvObjectClass(void *obj) {
    typedef void *(*Fn)(void *);
    static Fn fn = NULL;
    if (!fn) fn = (Fn)dlsym(RTLD_DEFAULT, "il2cpp_object_get_class");
    return (fn && obj) ? fn(obj) : NULL;
}


// Plan B runtime reflection metadata helpers (advanced tier, RAM-only, fail-closed).
// Retain returned NSString into the caller's autorelease pool before handing out
// its interior UTF8String pointer so background vault refreshes can never free it
// while the caller is still using the C string.
static inline const char *OXAdvRetainUTF8(NSString * _Nullable s) {
    if (s.length == 0) return "";
    CFAutorelease(CFBridgingRetain(s));
    return s.UTF8String ?: "";
}
static inline NSString *OXAdvClsName(NSString *key) {
    return [[XYZConfigVault shared] advClassForKey:key] ?: @"";
}
static inline const char *OXAdvClsC(NSString *key) {
    return OXAdvRetainUTF8([[XYZConfigVault shared] advClassForKey:key]);
}
static inline void *OXAdvCls(NSString *key) {
    NSString *s = [[XYZConfigVault shared] advClassForKey:key];
    return s.length ? [XYZI2 classNamed:s.UTF8String] : NULL;
}
static inline void *OXAdvMgr(NSString *holderKey, NSString *classKey) {
    NSString *cn = [[XYZConfigVault shared] advClassForKey:classKey];
    NSArray<NSString *> *hs = [[XYZConfigVault shared] advHoldersForKey:holderKey];
    if (cn.length == 0 || hs.count == 0) return NULL;
    return [XYZI2 managerFromHolder:hs managerClassName:cn.UTF8String];
}
static inline NSString *OXAdvMth(NSString *key) {
    return [[XYZConfigVault shared] advMethodForKey:key] ?: @"";
}
static inline const char *OXAdvMthC(NSString *key) {
    return OXAdvRetainUTF8([[XYZConfigVault shared] advMethodForKey:key]);
}
static inline NSString *OXAdvFld(NSString *key) {
    return [[XYZConfigVault shared] advFieldForKey:key] ?: @"";
}
static inline const char *OXAdvFldC(NSString *key) {
    return OXAdvRetainUTF8([[XYZConfigVault shared] advFieldForKey:key]);
}
static inline NSString *OXAdvListType(NSString *classKey) {
    NSString *cn = [[XYZConfigVault shared] advClassForKey:classKey];
    return cn.length ? [NSString stringWithFormat:@"System.Collections.Generic.List<%@>", cn] : @"";
}

// Candidate property/field names from Plan B advanced vault (zero static fallback).
static NSArray<NSString *> *XYZAdvIDNames(void) {
    return [[XYZConfigVault shared] advRoleFieldList:@"id"];
}
static NSArray<NSString *> *XYZAdvLevelNames(void) {
    return [[XYZConfigVault shared] advRoleFieldList:@"level"];
}
static NSArray<NSString *> *XYZAdvStarNames(void) {
    return [[XYZConfigVault shared] advRoleFieldList:@"star"];
}
static NSArray<NSString *> *XYZAdvNameNames(void) {
    return [[XYZConfigVault shared] advRoleFieldList:@"name"];
}

@interface XYZAdvanced ()
+ (void *)roleManager;
+ (void *)roleListFrom:(void *)manager klass:(void *)klass used:(NSString * _Nullable * _Nullable)used;
+ (BOOL)applyHero:(void *)hero manager:(void *)manager klass:(void *)klass level:(int)level star:(int)star error:(NSError **)error;
+ (BOOL)persistRole:(void *)hero roleID:(int32_t)roleID debug:(NSString * _Nullable * _Nullable)debug;
+ (BOOL)transplantRole:(void *)hero manager:(void *)manager roleID:(int32_t)roleID
                 level:(int)level star:(int)star exp:(int32_t)exp
               outHero:(void * _Nullable * _Nullable)outHero
                 debug:(NSString * _Nullable * _Nullable)debug;
+ (void *)playerManager;
+ (void *)playerDataFromManager:(void *)manager;
+ (BOOL)applyBadgeLevel:(int)level tableMax:(BOOL)tableMax error:(NSError **)error;
+ (BOOL)makePresetUID:(NSString *)uid target:(int)target value:(NSNumber * _Nullable)value
              preview:(NSDictionary *)preview error:(NSError * _Nullable * _Nullable)error;
+ (BOOL)makeFlashInternalUID:(NSString *)uid error:(NSError * _Nullable * _Nullable)error;
@end

@implementation XYZAdvanced

+ (BOOL)ready {
    return [XYZI2 ready];
}

#pragma mark - Role lookup

+ (void *)roleManager {
    // RoleDataManager is a plain class with no singleton; the game exposes it
    // through the global holder's get_RoleDatas property.
    return OXAdvMgr(@"role", @"role_mgr");
}

+ (void *)roleListFrom:(void *)manager klass:(void *)klass used:(NSString **)used {
    if (!manager) return NULL;
    (void)klass;
    NSString *cn = [XYZI2 classNameOf:manager];
    if ([cn containsString:@"List"]) return manager;
    // Prefer the backing field over the property: the getter can return display
// clones, and writing to a clone never reaches the real role.
    return [XYZI2 getObjectMember:manager
                            names:@[@"roleList", @"RoleList", @"Roles", @"RoleDatas"]
                             used:used];
}

+ (NSArray<NSDictionary *> *)loadRoles {
    if (![self ready]) return @[];
    void *klass = OXAdvCls(@"role_mgr");
    void *manager = [self roleManager];
    if (!klass || !manager) return @[];

    void *list = [self roleListFrom:manager klass:klass used:NULL];
    int32_t count = [XYZI2 listCount:list];
    if (count <= 0) return @[];

    NSMutableArray<NSDictionary *> *roles = [NSMutableArray array];
    for (int32_t i = 0; i < count && i < 512; i++) {
        void *hero = [XYZI2 listItem:list index:i];
        if (!hero) continue;

        // roleList may contain entries that are not owned; skip those.
        int32_t isOwn = 1;
        if ([XYZI2 readIntMember:hero names:@[@"isOwn"] value:&isOwn used:NULL] && isOwn == 0) continue;

        int32_t roleID = 0;
        [XYZI2 readIntMember:hero names:XYZAdvIDNames() value:&roleID used:NULL];

        int32_t level = 0;
        [XYZI2 readIntMember:hero names:XYZAdvLevelNames() value:&level used:NULL];

        int32_t star = 0;
        [XYZI2 readIntMember:hero names:XYZAdvStarNames() value:&star used:NULL];

        NSString *name = nil;
        [XYZI2 readStringMember:hero names:XYZAdvNameNames() value:&name used:NULL];
        if (name.length == 0) {
            name = XYZItemNameForID(5000 + roleID);
            if (!name && roleID > 5000) name = XYZItemNameForID(roleID);
            if (!name) name = [NSString stringWithFormat:@"角色 %d", roleID];
        }

        [roles addObject:@{
            @"index": @(i),
            @"id": @(roleID),
            @"name": name ?: @"",
            @"level": @(level),
            @"star": @(star),
        }];
    }
    return roles;
}

+ (BOOL)applyHero:(void *)hero manager:(void *)manager klass:(void *)klass level:(int)level star:(int)star error:(NSError **)error {
    (void)klass;
    level = MAX(1, MIN(level, 100));
    star = MAX(1, MIN(star, 6));
    // QualityUp/LevelUpTo/TestToMaxLevel live on RoleDataManager, not HeroData.
    void *managerClass = manager ? XYZAdvObjectClass(manager) : NULL;
    XYZAdvTrace(@"---- apply begin hero=%p manager=%p target=%d/%d", hero, manager, level, star);

    int32_t roleID = 0;
    [XYZI2 readIntMember:hero names:XYZAdvIDNames() value:&roleID used:NULL];

    // RoleList may hand out display clones. Resolve the canonical instance the
    // manager actually mutates.
    if (managerClass) {
        void *real = NULL;
        void *exc = NULL;
        if ([XYZI2 hasMethod:managerClass name:"FindRoleNotClone" argc:1]) {
            XYZAdvTrace(@"call FindRoleNotClone(%p)", hero);
            real = [XYZI2 invokeAdaptiveOn:manager class:managerClass method:"FindRoleNotClone"
                                objArgument:hero intArgument:roleID exception:&exc];
            XYZAdvTrace(@"FindRoleNotClone -> %p exc=%p", real, exc);
            if (exc) real = NULL;
        }
        if (!real && [XYZI2 hasMethod:managerClass name:"FindRoleInRolelist" argc:1]) {
            exc = NULL;
            XYZAdvTrace(@"call FindRoleInRolelist(%p)", hero);
            real = [XYZI2 invokeAdaptiveOn:manager class:managerClass method:"FindRoleInRolelist"
                                objArgument:hero intArgument:roleID exception:&exc];
            XYZAdvTrace(@"FindRoleInRolelist -> %p exc=%p", real, exc);
            if (exc) real = NULL;
        }
        if (real) hero = real;
    }

    // ---- Reference-mod style: mutate the fields directly, keeping the exp
    // fields consistent. Do NOT call QualityUp/LevelUpTo: they are UI/flow
    // methods and block when invoked outside the role screen.
    int32_t curStar = 0, curLevel = 0;
    BOOL haveStar = [XYZI2 readIntMember:hero names:XYZAdvStarNames() value:&curStar used:NULL];
    BOOL haveLevel = [XYZI2 readIntMember:hero names:XYZAdvLevelNames() value:&curLevel used:NULL];
    XYZAdvTrace(@"state roleID=%d level=%d(have=%d) star=%d(have=%d)",
                roleID, curLevel, haveLevel, curStar, haveStar);

    int32_t targetExp = 0;
    if (haveLevel && curLevel != level) {
        // Read the exp table *before* changing Level so the call sees the same
        // state the game would.
        void *exc = NULL;
        XYZAdvTrace(@"call CalcExpAddForAbsoluteLevel(%p,%d)", hero, level);
        void *boxed = [XYZI2 invokeObjectIntOn:manager class:managerClass
                                        method:"CalcExpAddForAbsoluteLevel"
                                   objArgument:hero intArgument:level exception:&exc];
        XYZAdvTrace(@"CalcExpAddForAbsoluteLevel -> %p exc=%p", boxed, exc);
        if (!exc && boxed) [XYZI2 readIntFromObject:boxed value:&targetExp];
        if (targetExp < 0 || targetExp > 100000000) targetExp = 0;
    }

    BOOL wroteLevel = NO, wroteStar = NO;
    if ((haveLevel && curLevel != level) || (haveStar && curStar != star)) {
        NSString *tdbg = nil;
        void *newHero = NULL;
        XYZAdvTrace(@"transplant from role save JSON");
        BOOL okT = [self transplantRole:hero manager:manager roleID:roleID
                                  level:level star:star exp:targetExp
                                outHero:&newHero debug:&tdbg];
        XYZAdvTrace(@"transplant -> %d (%@)", okT, tdbg ?: @"-");
        if (okT && newHero) hero = newHero;
        wroteLevel = okT;
        wroteStar = okT;
    }

    // Report what actually landed so the UI can show a real result.
    int32_t nowLevel = 0, nowStar = 0;
    [XYZI2 readIntMember:hero names:XYZAdvLevelNames() value:&nowLevel used:NULL];
    [XYZI2 readIntMember:hero names:XYZAdvStarNames() value:&nowStar used:NULL];
    XYZAdvTrace(@"readback level=%d star=%d", nowLevel, nowStar);

    BOOL applied = (nowLevel == level) && (nowStar == star);
    NSString *saveDebug = nil;
    BOOL saved = YES;
    if (wroteLevel || wroteStar) {
        if (applied) {
            saved = [self persistRole:hero roleID:roleID debug:&saveDebug];
        } else {
            saved = NO;
            saveDebug = @"内存回读与目标不一致，已跳过保存";
        }
    }
    XYZAdvTrace(@"---- apply end applied=%d saved=%d (%@)", applied, saved, saveDebug ?: @"-");

    if (error) {
        if (!applied) {
            *error = XYZAdvError([NSString stringWithFormat:
                @"未完全生效：当前 %d 级 / %d 星（目标 %d / %d）",
                nowLevel, nowStar, level, star]);
            return NO;
        }
        if (!saved) {
            *error = XYZAdvError([NSString stringWithFormat:
                @"已写入内存（%d 级 / %d 星），但保存失败：%@。请把操作日志发作者。",
                nowLevel, nowStar, saveDebug ?: @"未知原因"]);
            return NO;
        }
        *error = nil;
    }
    return YES;
}

// The role's Level/Quality are stored in a hardened ObscuredInt whose encoder
// cannot be driven from outside without tripping its tamper handler (see
// XYZI2). The reference mod never touches that struct — it works through the
// role save JSON. So we do the same: take the role's save JSON, change the
// numbers as text, let the game deserialize it into a fresh HeroData (which
// builds perfectly valid ObscuredInts with its own code), then copy those
// already-valid structs onto the live role.
+ (BOOL)transplantRole:(void *)hero manager:(void *)manager roleID:(int32_t)roleID
                 level:(int)level star:(int)star exp:(int32_t)exp
               outHero:(void **)outHero
                 debug:(NSString **)debug {
    void *saveMgr = OXAdvMgr(@"save", @"save_datas");
    if (!saveMgr) { if (debug) *debug = @"未找到 SaveDatas"; return NO; }
    void *sc = XYZAdvObjectClass(saveMgr);
    if (![XYZI2 hasMethod:sc name:"GetRoleSaveJson" argc:2]) {
        if (debug) *debug = @"缺少 GetRoleSaveJson"; return NO;
    }

    uint8_t setPower = 0;
    void *gp[2] = { hero, &setPower };
    void *exc = NULL;
    XYZAdvTrace(@"call GetRoleSaveJson");
    void *js = [XYZI2 invokeOn:saveMgr class:sc method:"GetRoleSaveJson" argc:2 params:gp exception:&exc];
    XYZAdvTrace(@"GetRoleSaveJson -> %p exc=%p", js, exc);
    if (exc || !js) { if (debug) *debug = @"GetRoleSaveJson 失败"; return NO; }

    NSString *json = [XYZI2 stringFromIl2Cpp:js];
    if (json.length == 0) { if (debug) *debug = @"存档 JSON 为空"; return NO; }
    (void)roleID;
    XYZAdvTrace(@"save[%lu] %@", (unsigned long)json.length,
                [json substringToIndex:MIN((NSUInteger)200, json.length)]);

    // The save record is not JSON: it is a custom "a_b_c_..." record whose first
    // segment is the scalar header. Rather than guess which token is Level, we
    // let the game parse probes: set one token to a sentinel, Parse (which
    // always yields a valid struct), and see which field reports the sentinel.
    NSRange semi = [json rangeOfString:@";"];
    NSString *head = (semi.location == NSNotFound) ? json : [json substringToIndex:semi.location];
    NSString *tail = (semi.location == NSNotFound) ? @"" : [json substringFromIndex:semi.location];
    NSArray<NSString *> *toks = [head componentsSeparatedByString:@"_"];
    XYZAdvTrace(@"header tokens=%lu", (unsigned long)toks.count);

    void *rsdClass = OXAdvCls(@"role_save");
    NSArray<NSString *> *pt = rsdClass ? [XYZI2 paramClassNamesOf:rsdClass method:"Parse" argc:1] : nil;
    if (!rsdClass || pt.count != 1 || ![pt[0] containsString:@"String"]) {
        if (debug) *debug = @"RoleSaveData.Parse 签名不符"; return NO;
    }

    NSInteger idxLevel = -1, idxQuality = -1, idxExp = -1, idxBreak = -1;
    NSInteger limit = MIN((NSInteger)toks.count, 16);
    int parsed = 0;
    for (NSInteger i = 0; i < limit; i++) {
        NSMutableArray<NSString *> *probeToks = [toks mutableCopy];
        probeToks[(NSUInteger)i] = @"1234";
        NSString *probe = [[probeToks componentsJoinedByString:@"_"] stringByAppendingString:tail];
        void *s2 = [XYZI2 newString:probe];
        void *a2[1] = { s2 };
        void *e = NULL;
        void *r = [XYZI2 invokeOn:NULL class:rsdClass method:"Parse" argc:1 params:a2 exception:&e];
        if (e || !r) continue;
        parsed++;
        int32_t lv = 0, qv = 0, ev = 0, bv = 0;
        [XYZI2 readIntMember:r names:@[@"Level"] value:&lv used:NULL];
        [XYZI2 readIntMember:r names:@[@"Quality"] value:&qv used:NULL];
        [XYZI2 readIntMember:r names:@[@"Exp"] value:&ev used:NULL];
        [XYZI2 readIntMember:r names:@[@"breakExp"] value:&bv used:NULL];
        if (lv == 1234) idxLevel = i;
        if (qv == 1234) idxQuality = i;
        if (ev == 1234) idxExp = i;
        if (bv == 1234) idxBreak = i;
    }
    XYZAdvTrace(@"probe parsed=%d idx level=%ld quality=%ld exp=%ld break=%ld",
                parsed, (long)idxLevel, (long)idxQuality, (long)idxExp, (long)idxBreak);
    if (idxLevel < 0 || idxQuality < 0) {
        if (debug) *debug = [NSString stringWithFormat:@"存档字段定位失败（L=%ld Q=%ld，已解析 %d 项）",
                             (long)idxLevel, (long)idxQuality, parsed];
        return NO;
    }

    // The record stores ownership too, and GetRoleSaveJson writes 0 there. A
    // parsed role with isOwn=false un-owns the character: it shows as not
    // obtained, drops out of ownRoleIdList, and the account/server disagree.
    // Locate the flag the same way as the numeric fields, using "1" as probe.
    NSInteger idxOwn = -1;
    for (NSInteger i = 0; i < limit; i++) {
        NSMutableArray<NSString *> *probeToks = [toks mutableCopy];
        probeToks[(NSUInteger)i] = @"1";
        NSString *probe = [[probeToks componentsJoinedByString:@"_"] stringByAppendingString:tail];
        void *s3 = [XYZI2 newString:probe];
        void *a3[1] = { s3 };
        void *e = NULL;
        void *r = [XYZI2 invokeOn:NULL class:rsdClass method:"Parse" argc:1 params:a3 exception:&e];
        if (e || !r) continue;
        int32_t isOwn = 0;
        if (idxOwn < 0 &&
            [XYZI2 readIntMember:r names:@[@"isOwn"] value:&isOwn used:NULL] && isOwn != 0) {
            idxOwn = i;
        }
    }
    XYZAdvTrace(@"probe isOwn index=%ld", (long)idxOwn);

    NSMutableArray<NSString *> *finalToks = [toks mutableCopy];
    finalToks[(NSUInteger)idxLevel] = [@(level) stringValue];
    finalToks[(NSUInteger)idxQuality] = [@(star) stringValue];
    if (idxExp >= 0) finalToks[(NSUInteger)idxExp] = [@(exp) stringValue];
    if (idxBreak >= 0) finalToks[(NSUInteger)idxBreak] = @"0";
    if (idxOwn >= 0) finalToks[(NSUInteger)idxOwn] = @"1";
    NSString *newText = [[finalToks componentsJoinedByString:@"_"] stringByAppendingString:tail];

    void *str = [XYZI2 newString:newText];
    void *pa[1] = { str };
    void *e2 = NULL;
    XYZAdvTrace(@"call RoleSaveData.Parse");
    void *rsd = [XYZI2 invokeOn:NULL class:rsdClass method:"Parse" argc:1 params:pa exception:&e2];
    XYZAdvTrace(@"Parse -> %p exc=%p", rsd, e2);
    if (e2 || !rsd) { if (debug) *debug = @"RoleSaveData.Parse 失败"; return NO; }

    int32_t rsdOwn = 0;
    [XYZI2 readIntMember:rsd names:@[@"isOwn"] value:&rsdOwn used:NULL];
    XYZTraceC("parsed isOwn=%d", rsdOwn);
    if (rsdOwn == 0) {
        if (debug) *debug = @"记录的 isOwn 仍为 0，放弃以免角色失去拥有状态";
        return NO;
    }

    // Writing into the live role's fields is not viable: il2cpp_field_set_value
    // never returns on this field (v40.0.56 proved it with allocation-free
    // logging). Instead ask the game to build a complete role from the patched
    // save record, then put that object into roleList.
    void *mc = manager ? XYZAdvObjectClass(manager) : NULL;
    NSArray<NSString *> *ct = mc ? [XYZI2 paramClassNamesOf:mc method:"CreatRoleFromRoleSave" argc:1] : nil;
    if (!mc || ct.count != 1 || ![ct[0] containsString:@"RoleSaveData"]) {
        if (debug) *debug = [NSString stringWithFormat:@"CreatRoleFromRoleSave 签名不符：%@", ct ?: @"-"];
        return NO;
    }
    void *ca[1] = { rsd };
    void *e3 = NULL;
    XYZTraceC("call CreatRoleFromRoleSave");
    void *fresh = [XYZI2 invokeOn:manager class:mc method:"CreatRoleFromRoleSave" argc:1 params:ca exception:&e3];
    XYZTraceC("CreatRole -> %p exc=%p", fresh, e3);
    if (e3 || !fresh) { if (debug) *debug = @"CreatRoleFromRoleSave 失败"; return NO; }

    // The game built it, so these reads are ordinary decodes.
    int32_t fl = 0, fq = 0, fown = 0;
    [XYZI2 readIntMember:fresh names:XYZAdvLevelNames() value:&fl used:NULL];
    [XYZI2 readIntMember:fresh names:XYZAdvStarNames() value:&fq used:NULL];
    [XYZI2 readIntMember:fresh names:@[@"isOwn"] value:&fown used:NULL];
    XYZTraceC("fresh level=%d star=%d isOwn=%d (want %d/%d)", fl, fq, fown, level, star);
    if (fl != level || fq != star) {
        if (debug) *debug = [NSString stringWithFormat:@"新角色值不符：%d/%d", fl, fq];
        return NO;
    }
    if (fown == 0) { if (debug) *debug = @"新角色 isOwn=0"; return NO; }

    // Swap it into roleList at the slot of the role being edited.
    void *list = [XYZI2 getObjectMember:manager
                                  names:@[@"roleList", @"RoleList", @"Roles"]
                                   used:NULL];
    int32_t count = [XYZI2 listCount:list];
    int32_t slot = -1;
    for (int32_t i = 0; i < count && i < 1024; i++) {
        void *it = [XYZI2 listItem:list index:i];
        if (!it) continue;
        int32_t rid = 0;
        [XYZI2 readIntMember:it names:XYZAdvIDNames() value:&rid used:NULL];
        if (rid == roleID) { slot = i; break; }
    }
    XYZTraceC("roleList count=%d slot=%d roleID=%d", count, slot, roleID);
    if (slot < 0) { if (debug) *debug = @"roleList 中找不到该角色"; return NO; }

    XYZTraceC("call set_Item(%d, fresh)", slot);
    BOOL swapped = [XYZI2 listSetItem:list index:slot object:fresh];
    XYZTraceC("set_Item -> %d", swapped);
    if (!swapped) { if (debug) *debug = @"替换角色对象失败"; return NO; }

    // The rebuilt role carries the record's cached power. Recompute it from the
    // new level/star so the client never sees "level changed, power did not",
    // which is what the anomaly check reacts to.
    void *fc = XYZAdvObjectClass(fresh);
    if ([XYZI2 hasMethod:fc name:"InvalidatePowerCache" argc:0]) {
        void *e = NULL;
        [XYZI2 invokeOn:fresh class:fc method:"InvalidatePowerCache" argc:0 params:NULL exception:&e];
        XYZTraceC("InvalidatePowerCache -> exc=%p", e);
    }
    if ([XYZI2 hasMethod:fc name:"CalculatePower" argc:0]) {
        void *e = NULL;
        void *v = [XYZI2 invokeOn:fresh class:fc method:"CalculatePower" argc:0 params:NULL exception:&e];
        int32_t pw = 0;
        if (v) [XYZI2 readIntFromObject:v value:&pw];
        XYZTraceC("CalculatePower -> power=%d exc=%p", pw, e);
    }
    if ([XYZI2 hasMethod:fc name:"SetLastPower" argc:0]) {
        void *e = NULL;
        [XYZI2 invokeOn:fresh class:fc method:"SetLastPower" argc:0 params:NULL exception:&e];
        XYZTraceC("SetLastPower -> exc=%p", e);
    }

    if (outHero) *outHero = fresh;
    if (debug) *debug = @"存档记录重建 + 角色替换";
    return YES;
}

// SaveDatas is the local save path the reference mod uses. Try the least
// invasive primitive first: SaveRoleInCache(hero,setPower=false) only rewrites
// this role's save record (no CalculatePower, no network), and
// SaveDataManager.SaveAll() flushes the cached records to disk.
// SaveRole(int,bool) is last because it re-resolves the role internally and is
// the most opaque entry point.
+ (BOOL)persistRole:(void *)hero roleID:(int32_t)roleID debug:(NSString **)debug {
    void *saveMgr = OXAdvMgr(@"save", @"save_datas");
    XYZAdvTrace(@"persist SaveDatas=%p", saveMgr);
    if (!saveMgr) {
        if (debug) *debug = @"未找到 SaveDatas 管理器";
        return NO;
    }
    void *mc = XYZAdvObjectClass(saveMgr);

    // Preferred: SaveRole(hero, setPower=false, send=false) below - an explicit
    // local save that never talks to the server. SaveRoleInCache + SaveAll is
    // only the fallback, because SaveAll flushes everything and the server
    // rejects a client whose role table it did not hand out ("数据异常").
    if (![XYZI2 hasMethod:mc name:"SaveRole" argc:3] &&
        [XYZI2 hasMethod:mc name:"SaveRoleInCache" argc:2]) {
        NSArray<NSString *> *types = [XYZI2 paramClassNamesOf:mc method:"SaveRoleInCache" argc:2];
        if (types.count == 2 && [types[0] containsString:@"HeroData"] &&
            [types[1] containsString:@"Boolean"]) {
            uint8_t setPower = 0;
            void *params[2] = { hero, &setPower };
            void *exc = NULL;
            XYZAdvTrace(@"call SaveRoleInCache(hero,false)");
            [XYZI2 invokeOn:saveMgr class:mc method:"SaveRoleInCache" argc:2 params:params exception:&exc];
            XYZAdvTrace(@"SaveRoleInCache -> exc=%p", exc);
            if (!exc) {
                void *sdm = OXAdvCls(@"save_data_mgr");
                if (sdm && [XYZI2 hasMethod:sdm name:"SaveAll" argc:0]) {
                    void *e2 = NULL;
                    XYZAdvTrace(@"call SaveDataManager.SaveAll()");
                    [XYZI2 invokeOn:NULL class:sdm method:"SaveAll" argc:0 params:NULL exception:&e2];
                    XYZAdvTrace(@"SaveDataManager.SaveAll -> exc=%p", e2);
                }
                if (debug) *debug = @"SaveRoleInCache + SaveAll";
                XYZAdvFlushLocalPlayerPrefs("role-cache");
                return YES;
            }
        }
    }

    // 2) SaveRole(HeroData, setPower, send) then the 2-arg SaveRole(int, send).
    static const int argcs[] = { 3, 2 };
    for (size_t ai = 0; ai < sizeof(argcs) / sizeof(argcs[0]); ai++) {
        int argc = argcs[ai];
        if (![XYZI2 hasMethod:mc name:"SaveRole" argc:argc]) continue;
        NSArray<NSString *> *types = [XYZI2 paramClassNamesOf:mc method:"SaveRole" argc:argc];
        if (!types || types.count != (NSUInteger)argc) continue;

        int32_t ints[3] = { roleID, 0, 0 };
        uint8_t bools[3] = { 0, 0, 0 };   // isCache = false: persist
        int64_t longs[3] = { 0, 0, 0 };
        void *params[3] = { NULL, NULL, NULL };
        BOOL ok = YES;
        for (int i = 0; i < argc; i++) {
            NSString *t = types[i];
            if ([t isEqualToString:@"System.Int32"] || [t isEqualToString:@"Int32"]) {
                params[i] = &ints[i];
            } else if ([t isEqualToString:@"System.Int64"] || [t isEqualToString:@"Int64"]) {
                params[i] = &longs[i];
            } else if ([t isEqualToString:@"System.Boolean"] || [t isEqualToString:@"Boolean"]) {
                params[i] = &bools[i];
            } else if ([t containsString:@"HeroData"]) {
                params[i] = hero;
            } else if (i == 0 && [t containsString:@"List"]) {
                void *lc = [XYZI2 paramClassOf:mc method:"SaveRole" argc:argc index:i];
                void *list = lc ? [XYZI2 newObjectOfClass:lc] : NULL;
                if (!list || ![XYZI2 listAdd:list object:hero]) { ok = NO; break; }
                params[i] = list;
            } else {
                ok = NO;
                break;
            }
        }
        if (!ok) continue;

        void *exc = NULL;
        XYZAdvTrace(@"call SaveRole/%d params=%p,%p,%p", argc, params[0], params[1], params[2]);
        [XYZI2 invokeOn:saveMgr class:mc method:"SaveRole" argc:argc params:params exception:&exc];
        XYZAdvTrace(@"SaveRole/%d -> exc=%p", argc, exc);
        if (!exc) {
            if (debug) *debug = [NSString stringWithFormat:@"SaveDatas.SaveRole/%d", argc];
            XYZAdvFlushLocalPlayerPrefs("role");
            return YES;
        }
        if (debug) *debug = [NSString stringWithFormat:@"SaveRole/%d 抛异常", argc];
    }
    if (debug) *debug = @"SaveDatas.SaveRole 签名不匹配";
    return NO;
}

+ (BOOL)applyRoleAtIndex:(NSInteger)index
              expectedID:(int)expectedID
                   level:(int)level
                    star:(int)star
                   error:(NSError **)error {
    if (!_ox_inline_adv_ok(0x11A3C501u)) {
        if (error) *error = XYZAdvError(OXS_E_AUTH_FAIL());
        return NO;
    }
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    void *klass = OXAdvCls(@"role_mgr");
    void *manager = [self roleManager];
    if (!klass || !manager) {
        if (error) *error = XYZAdvError(@"找不到 RoleMgr，请先进入游戏主界面");
        return NO;
    }
    void *list = [self roleListFrom:manager klass:klass used:NULL];
    int32_t count = [XYZI2 listCount:list];
    if (index < 0 || index >= count) {
        if (error) *error = XYZAdvError(@"角色列表已变化，请刷新后重试");
        return NO;
    }
    void *hero = [XYZI2 listItem:list index:(int32_t)index];
    if (!hero) {
        if (error) *error = XYZAdvError(@"读取角色对象失败");
        return NO;
    }

    int32_t roleID = 0;
    [XYZI2 readIntMember:hero names:XYZAdvIDNames() value:&roleID used:NULL];
    if (expectedID > 0 && roleID != 0 && roleID != expectedID) {
        if (error) *error = XYZAdvError(@"角色已变化，请刷新后重试");
        return NO;
    }
    return [self applyHero:hero manager:manager klass:klass level:level star:star error:error];
}

+ (BOOL)applyAllRolesLevel:(int)level star:(int)star error:(NSError **)error {
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    void *klass = OXAdvCls(@"role_mgr");
    void *manager = [self roleManager];
    if (!klass || !manager) {
        if (error) *error = XYZAdvError(@"找不到 RoleMgr，请先进入游戏主界面");
        return NO;
    }
    void *list = [self roleListFrom:manager klass:klass used:NULL];
    int32_t count = [XYZI2 listCount:list];
    if (count <= 0) {
        if (error) *error = XYZAdvError(@"没有读取到角色，请先进入游戏并刷新");
        return NO;
    }
    NSInteger ok = 0, skipped = 0;
    for (int32_t i = 0; i < count && i < 512; i++) {
        void *hero = [XYZI2 listItem:list index:i];
        if (!hero) continue;
        // roleList can contain entries the account does not own; writing those
        // is what produced the old "数据异常".
        int32_t isOwn = 1;
        if ([XYZI2 readIntMember:hero names:@[@"isOwn"] value:&isOwn used:NULL] && isOwn == 0) {
            skipped++;
            continue;
        }
        XYZAdvTrace(@"all-roles index=%d (owned=%ld skipped=%ld)", i, (long)ok, (long)skipped);
        NSError *e = nil;
        if ([self applyHero:hero manager:manager klass:klass level:level star:star error:&e]) ok++;
    }
    XYZAdvTrace(@"all-roles done ok=%ld skipped=%ld", (long)ok, (long)skipped);
    if (ok == 0) {
        if (error) *error = XYZAdvError(@"全部角色写入失败，请运行诊断检查字段");
        return NO;
    }
    if (error) *error = nil;
    return YES;
}

#pragma mark - Player

+ (void *)playerManager {
    // PlayerDataManager is exposed through the global holder's get_PlayDatas.
    return OXAdvMgr(@"player", @"player_mgr");
}

// v40.0.93: reference _BSCachedManager 0x71768 reads the static field
// UtralMgrUtil.<PlayDatas>k__BackingField and verifies its class name is
// PlayerDataManager. Fall back to the legacy managerFromHolder lookup only if
// the exact reference path fails.
static void *XYZAdvPlayerDataManagerRef(void) {
    void *holder = OXAdvCls(@"utral_mgr_util");
    if (holder) {
        void *v = [XYZI2 staticMemberOfClass:holder names:@[@"<PlayDatas>k__BackingField"] used:NULL];
        if (v && XYZAdvObjectClass(v) &&
            [[XYZI2 classNameOf:v] isEqualToString:@"PlayerDataManager"]) {
            return v;
        }
    }
    void *m = OXAdvMgr(@"player", @"player_mgr");
    return (m && [[XYZI2 classNameOf:m] isEqualToString:@"PlayerDataManager"]) ? m : NULL;
}

+ (void *)playerDataFromManager:(void *)manager {
    if (!manager) return NULL;
    NSString *cn = [XYZI2 classNameOf:manager];
    if ([cn isEqualToString:@"PlayerData"]) return manager;
    // Reference 0x6c15c: exact instance field "Player" on PlayerDataManager.
    void *pf = [XYZI2 fieldObjectNamed:@"Player" on:manager];
    if (pf && [[XYZI2 classNameOf:pf] isEqualToString:@"PlayerData"]) return pf;
    void *player = [XYZI2 getObjectMember:manager
                                    names:@[@"Player", @"player", @"PlayerData", @"PlayDatas"]
                                     used:NULL];
    if (player) return player;
    return [cn containsString:@"PlayerDataManager"] ? NULL : manager;
}

+ (BOOL)renamePlayer:(NSString *)name error:(NSError **)error {
    if (XYZAdvAccountDomainLocked) {
        if (error) *error = XYZAdvUnconfirmedError(@"账号/警备队数据域已锁定（上次写入结果未确认），请重启游戏后核对");
        return NO;
    }
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    if (name.length == 0 || name.length > 64) {
        if (error) *error = XYZAdvError(@"名字长度必须为 1..64");
        return NO;
    }
    void *klass = OXAdvCls(@"player_mgr");
    void *manager = [self playerManager];
    if (!manager) {
        if (error) *error = XYZAdvError(@"找不到 PlayerDataManager，请先进入游戏主界面");
        return NO;
    }
    void *playerData = [self playerDataFromManager:manager];
    if (!playerData) {
        if (error) *error = XYZAdvError(@"找不到 PlayerData");
        return NO;
    }

    BOOL wrote = [XYZI2 writeStringMember:playerData
                                    names:@[@"PlayerName", @"Name", @"playerName", @"nickName"]
                                     value:name
                                      used:NULL];
    if (!wrote) {
        if (error) *error = XYZAdvError(@"未能写入名字字段（请运行诊断）");
        return NO;
    }

    typedef void *(*StrNew)(const char *);
    static StrNew strNew = NULL;
    if (!strNew) strNew = (StrNew)dlsym(RTLD_DEFAULT, "il2cpp_string_new");
    void *str = strNew ? strNew(name.UTF8String) : NULL;
    void *params[1] = { str };

    void *managerClass = XYZAdvObjectClass(manager);
    void *playerClass = XYZAdvObjectClass(playerData);
    static const char *namedSavers[] = { "SavePlayerName", "SaveName", "SavePlayerData" };
    if (str) {
        for (size_t i = 0; i < sizeof(namedSavers) / sizeof(namedSavers[0]); i++) {
            if ([XYZI2 hasMethod:managerClass name:namedSavers[i] argc:1]) {
                void *exc = NULL;
                [XYZI2 invokeOn:manager class:managerClass method:namedSavers[i] argc:1 params:params exception:&exc];
                if (!exc) { XYZAdvFlushLocalPlayerPrefs("rename"); if (error) *error = nil; return YES; }
            }
            if ([XYZI2 hasMethod:playerClass name:namedSavers[i] argc:1]) {
                void *exc = NULL;
                [XYZI2 invokeOn:playerData class:playerClass method:namedSavers[i] argc:1 params:params exception:&exc];
                if (!exc) { XYZAdvFlushLocalPlayerPrefs("rename"); if (error) *error = nil; return YES; }
            }
        }
    }

    if ([XYZI2 hasMethod:managerClass name:"SavePlayerData" argc:0]) {
        void *exc = NULL;
        [XYZI2 invokeOn:manager class:managerClass method:"SavePlayerData" argc:0 params:NULL exception:&exc];
        if (!exc) XYZAdvFlushLocalPlayerPrefs("rename");
    }
    if (error) *error = nil;
    return YES;
}

// Builds a Nullable<T> value-type buffer for a method parameter (from the
// method's declared parameter class). `hasValue` false leaves all zeros.
static BOOL XYZAdvBuildNullableParam(void *managerClass, const char *method, int argc, int paramIndex,
                                     int32_t value, BOOL hasValue, uint8_t *buf, size_t bufSize) {
    if (!buf || bufSize < 32) return NO;
    memset(buf, 0, bufSize);
    void *pcls = [XYZI2 paramClassOf:managerClass method:method argc:argc index:paramIndex];
    if (!pcls) return NO;
    uint32_t vs = [XYZI2 valueSizeOfClass:pcls];
    if (vs == 0 || vs > bufSize) return NO;
    if (!hasValue) return YES;
    size_t oh = [XYZI2 fieldOffsetNamed:@"hasValue" onClass:pcls];
    size_t ov = [XYZI2 fieldOffsetNamed:@"value" onClass:pcls];
    if (oh != (size_t)-1 && oh >= 16) oh -= 16;
    if (ov != (size_t)-1 && ov >= 16) ov -= 16;
    if (oh == (size_t)-1 || ov == (size_t)-1 || oh >= bufSize || ov + 4 > bufSize) return NO;
    buf[oh] = 1;
    *(int32_t *)(buf + ov) = value;
    return YES;
}

+ (BOOL)unlockAllStagesWithError:(NSError **)error {
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    void *manager = [self playerManager];
    if (!manager) {
        if (error) *error = XYZAdvError(@"找不到 PlayerDataManager，请先进入游戏主界面");
        return NO;
    }
    void *playerData = [self playerDataFromManager:manager];
    if (!playerData) {
        if (error) *error = XYZAdvError(@"找不到 PlayerData");
        return NO;
    }
    void *managerClass = XYZAdvObjectClass(manager);
    const int32_t target = 9999;

    int32_t sceneBefore = 0, eliteBefore = 0, crazyBefore = 0, maxBefore = 0;
    [XYZI2 readIntMember:playerData names:@[@"Scene"] value:&sceneBefore used:NULL];
    [XYZI2 readIntMember:playerData names:@[@"EliteScene"] value:&eliteBefore used:NULL];
    [XYZI2 readIntMember:playerData names:@[@"CrazyScene"] value:&crazyBefore used:NULL];
    [XYZI2 readIntMember:playerData names:@[@"MaxScene", @"maxScene"] value:&maxBefore used:NULL];
    XYZTrace(@"stage before Scene=%d Elite=%d Crazy=%d MaxScene=%d",
             sceneBefore, eliteBefore, crazyBefore, maxBefore);

    NSDictionary *bk = @{ @"scene": @(sceneBefore), @"eliteScene": @(eliteBefore),
                          @"crazyScene": @(crazyBefore), @"maxScene": @(maxBefore), @"target": @(target) };
    BOOL backupOK = XYZAdvWriteBackup(@"battle-stage-v01128", bk);
    XYZTrace(@"stage backup=%d", backupOK);
    if (!backupOK) {
        if (error) *error = XYZAdvError(@"写前备份失败（Documents/OXBackups），已拒绝");
        return NO;
    }

    // 1) raise MaxScene cap first (reference: the game setter may clamp the
    //    target to PlayerData.MaxScene).
    BOOL wroteMax = [XYZI2 writeIntMember:playerData
                                     names:@[@"MaxScene", @"maxScene"]
                                     value:target
                                      used:NULL];
    int32_t maxAfterWrite = 0;
    [XYZI2 readIntMember:playerData names:@[@"MaxScene", @"maxScene"] value:&maxAfterWrite used:NULL];
    XYZTrace(@"stage MaxScene write=%d before=%d after=%d", wroteMax, maxBefore, maxAfterWrite);

    // 2) call the game's own setter setCurrentMaxLevel(int, Nullable<TOLLGATE_MODE>)
    if ([XYZI2 hasMethod:managerClass name:"setCurrentMaxLevel" argc:2]) {
        int32_t arg = target;
        uint8_t nbuf[32];
        memset(nbuf, 0, sizeof(nbuf));
        void *params[2] = { &arg, nbuf };
        void *exc = NULL;
        [XYZI2 invokeOn:manager class:managerClass method:"setCurrentMaxLevel" argc:2 params:params exception:&exc];
        XYZTrace(@"stage setCurrentMaxLevel(null) exc=%p", exc);

        int32_t sN = 0, eN = 0, cN = 0;
        [XYZI2 readIntMember:playerData names:@[@"Scene"] value:&sN used:NULL];
        [XYZI2 readIntMember:playerData names:@[@"EliteScene"] value:&eN used:NULL];
        [XYZI2 readIntMember:playerData names:@[@"CrazyScene"] value:&cN used:NULL];
        if (sN == sceneBefore && eN == eliteBefore && cN == crazyBefore) {
            for (int32_t mode = 0; mode <= 2; mode++) {
                if (!XYZAdvBuildNullableParam(managerClass, "setCurrentMaxLevel", 2, 1, mode, YES,
                                              nbuf, sizeof(nbuf))) {
                    XYZTrace(@"stage nullable build failed mode=%d", mode);
                    continue;
                }
                void *exc2 = NULL;
                [XYZI2 invokeOn:manager class:managerClass method:"setCurrentMaxLevel" argc:2 params:params exception:&exc2];
                XYZTrace(@"stage setCurrentMaxLevel(%d, mode=%d) exc=%p", target, mode, exc2);
                if (exc2) break;
            }
        }
    } else {
        XYZTrace(@"stage setCurrentMaxLevel/2 missing");
    }

    // 3) read back
    int32_t sceneAfter = 0, eliteAfter = 0, crazyAfter = 0, maxAfter = 0;
    [XYZI2 readIntMember:playerData names:@[@"Scene"] value:&sceneAfter used:NULL];
    [XYZI2 readIntMember:playerData names:@[@"EliteScene"] value:&eliteAfter used:NULL];
    [XYZI2 readIntMember:playerData names:@[@"CrazyScene"] value:&crazyAfter used:NULL];
    [XYZI2 readIntMember:playerData names:@[@"MaxScene", @"maxScene"] value:&maxAfter used:NULL];
    XYZTrace(@"stage after Scene=%d Elite=%d Crazy=%d MaxScene=%d",
             sceneAfter, eliteAfter, crazyAfter, maxAfter);

    BOOL changed = (sceneAfter != sceneBefore) || (eliteAfter != eliteBefore) ||
                   (crazyAfter != crazyBefore) || (maxAfter != maxBefore);

    BOOL saved = NO;
    if ([XYZI2 hasMethod:managerClass name:"SavePlayerData" argc:0]) {
        void *exc3 = NULL;
        [XYZI2 invokeOn:manager class:managerClass method:"SavePlayerData" argc:0 params:NULL exception:&exc3];
        XYZTrace(@"stage SavePlayerData exc=%p", exc3);
        saved = (exc3 == NULL);
        if (saved) XYZAdvFlushLocalPlayerPrefs("stage-unlock");
    }

    if (!changed) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:
            @"关卡进度没有变化（Scene=%d MaxScene=%d）；setter 可能被截断或没有生效",
            sceneAfter, maxAfter]);
        return NO;
    }
    if (!saved) {
        if (error) *error = XYZAdvError(@"关卡进度已改，但 SavePlayerData 失败");
        return NO;
    }
    if (error) *error = nil;
    return YES;
}

#pragma mark - Treasury / badge

+ (BOOL)maxTreasuryWithError:(NSError **)error {
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    void *manager = OXAdvMgr(@"plane", @"plane_mgr");
    if (!manager) {
        if (error) *error = XYZAdvError(@"找不到 PlaneMgr，请先进入游戏主界面");
        return NO;
    }
    void *list = [XYZI2 getObjectMember:manager names:@[@"PlaneDatas", @"PlaneSavedatas"] used:NULL];
    int32_t count = [XYZI2 listCount:list];
    if (count <= 0) {
        if (error) *error = XYZAdvError(@"未读取到宝库数据，请进入宝库页面后再试");
        return NO;
    }

    void *managerClass = XYZAdvObjectClass(manager);
    BOOL canUpgrade = [XYZI2 hasMethod:managerClass name:"QuiliUpPlane" argc:1];

    int changed = 0;
    for (int32_t i = 0; i < count && i < 512; i++) {
        void *plane = [XYZI2 listItem:list index:i];
        if (!plane) continue;

        int32_t planeID = 0;
        [XYZI2 readIntMember:plane names:@[@"ID"] value:&planeID used:NULL];

        if (canUpgrade) {
            // Let the game's own upgrade routine run so cost, derived
            // attributes and the save record all stay consistent.
            int guard = 0;
            while (guard++ < 50) {
                int32_t before = 0;
                if (![XYZI2 readIntMember:plane names:@[@"curLevel", @"CurLevel"] value:&before used:NULL]) break;
                void *exc = NULL;
                [XYZI2 invokeAdaptiveOn:manager class:managerClass method:"QuiliUpPlane"
                            objArgument:plane intArgument:planeID exception:&exc];
                int32_t after = before;
                if (![XYZI2 readIntMember:plane names:@[@"curLevel", @"CurLevel"] value:&after used:NULL]) break;
                if (after <= before) break;  // max reached or materials missing
                changed++;
            }
        } else {
            void *levelTable = [XYZI2 getObjectMember:plane names:@[@"Level"] used:NULL];
            int32_t levels = [XYZI2 arrayLength:levelTable];
            int32_t target = levels > 0 ? levels : 1;
            if ([XYZI2 writeIntMember:plane names:@[@"curLevel", @"CurLevel"] value:target used:NULL]) changed++;
        }
    }
    if (changed == 0) {
        if (error) *error = XYZAdvError(@"宝库已经是满级，或升级材料不足");
        return NO;
    }

    if ([XYZI2 hasMethod:managerClass name:"SaveData" argc:0]) {
        void *exc = NULL;
        [XYZI2 invokeOn:manager class:managerClass method:"SaveData" argc:0 params:NULL exception:&exc];
        if (!exc) XYZAdvFlushLocalPlayerPrefs("treasury");
    }
    if (error) *error = nil;
    return YES;
}

+ (BOOL)setBadgeLevel:(int)level error:(NSError **)error {
    return [self applyBadgeLevel:level tableMax:NO error:error];
}

+ (BOOL)maxBadgeLevelWithError:(NSError **)error {
    return [self applyBadgeLevel:12 tableMax:YES error:error];
}

// Reads a List<int> (used by BadgeDataManager.powerPos / speedPos / magicPos)
// into an NSArray of NSNumber. Returns empty when the list is missing.
static NSArray<NSNumber *> *XYZAdvReadIntList(void *list) {
    NSMutableArray<NSNumber *> *out = [NSMutableArray array];
    int32_t n = list ? [XYZI2 listCount:list] : -1;
    if (n <= 0 || n > 4096) return out;
    for (int32_t i = 0; i < n; i++) {
        void *it = [XYZI2 listItem:list index:i];
        int32_t v = 0;
        if (it && [XYZI2 readIntFromObject:it value:&v]) [out addObject:@(v)];
    }
    return out;
}

static BOOL XYZAdvWriteBackup(NSString *key, id obj) {
    @try {
        NSArray<NSString *> *dirs =
            NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        NSString *dir = [(dirs.firstObject ?: NSTemporaryDirectory())
                          stringByAppendingPathComponent:@"OXBackups"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:NULL];
        NSString *path = [dir stringByAppendingPathComponent:
                               [key stringByAppendingString:@".json"]];
        NSData *data = [NSJSONSerialization dataWithJSONObject:obj options:0 error:NULL];
        if (!data) return NO;
        return [data writeToFile:path atomically:YES];
    } @catch (__unused NSException *e) {
        return NO;
    }
}

static void XYZAdvRestoreBadgeLevels(void *list, NSString *fieldName,
                                     NSArray<NSNumber *> *originals,
                                     NSArray<NSNumber *> *touched) {
    for (NSNumber *idx in touched) {
        NSInteger i = idx.integerValue;
        if (i < 0 || i >= (NSInteger)originals.count) continue;
        int32_t before = originals[i].intValue;
        if (before < 0) continue;
        void *badge = [XYZI2 listItem:list index:(int32_t)i];
        if (badge) [XYZI2 writeIntMember:badge names:@[fieldName] value:before used:NULL];
    }
}

+ (BOOL)applyBadgeLevel:(int)level tableMax:(BOOL)tableMax error:(NSError **)error {
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    // User confirmed + reference _FPBadgeApply: badge level is fixed at 12.
    // (`Number` is an ObservedInt[12]; v40.0.65 diagnosis: all 100 badges at 11.)
    const int32_t kBadgeMax = 12;
    level = MAX(1, MIN(level, kBadgeMax));
    void *manager = OXAdvMgr(@"badge", @"badge_mgr");
    if (!manager) {
        if (error) *error = XYZAdvError(@"找不到 BadgeMgr，请先进入游戏主界面");
        return NO;
    }
    void *list = [XYZI2 getObjectMember:manager names:@[@"Badgedatas", @"BadgeDatas"] used:NULL];
    int32_t count = [XYZI2 listCount:list];
    if (count <= 0) {
        if (error) *error = XYZAdvError(@"未读取到徽章数据");
        return NO;
    }
    if (count > 2048) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"徽章数量异常（%d），已拒绝", count]);
        return NO;
    }

    // The reference mod refuses to touch an integer whose declared type it does
    // not recognise ("徽章整数与声明字段类型不一致"). Do the same: find the real
    // level member once, record its declared type, and only ever treat a badge
    // as written when the read-back equals the target.
    NSString *fieldName = nil;
    NSString *declared = nil;
    void *first = [XYZI2 listItem:list index:0];
    if (first) {
        for (NSString *n in @[@"level", @"Level", @"curLevel", @"CurLevel"]) {
            NSString *tn = [XYZI2 typeNameOfMemberNamed:n on:first];
            if (tn) { fieldName = n; declared = tn; break; }
        }
    }
    XYZTrace(@"badge begin count=%d field=%@ type=%@ target=%d",
             count, fieldName ?: @"(none)", declared ?: @"?", level);
    if (!fieldName) {
        if (error) *error = XYZAdvError(@"Badge 上没有 level 字段（请运行诊断查看 Badge 字段）");
        return NO;
    }

// powerPos / speedPos / magicPos live on BadgeDataManager (not on Badge):
    // v40.0.65 diagnosis showed them at BadgeDataManager @72/@80/@88.
    NSMutableDictionary<NSString *, NSArray<NSNumber *> *> *posBefore = [NSMutableDictionary dictionary];
    for (NSString *pn in @[@"powerPos", @"speedPos", @"magicPos"]) {
        void *pl = [XYZI2 getObjectMember:manager names:@[pn] used:NULL];
        if (pl) posBefore[pn] = XYZAdvReadIntList(pl);
    }
    if (posBefore.count != 3) {
        if (error) *error = XYZAdvError(@"BadgeMgr 缺少 powerPos/speedPos/magicPos，拒绝写入");
        return NO;
    }

    // Pre-scan every badge before touching any field.
    NSMutableArray<NSNumber *> *originals = [NSMutableArray array];
    NSMutableArray<NSNumber *> *ids = [NSMutableArray array];
    int toChange = 0;
    for (int32_t i = 0; i < count; i++) {
        void *badge = [XYZI2 listItem:list index:i];
        int32_t before = -1, bid = 0;
        BOOL hasLv = badge && [XYZI2 readIntMember:badge names:@[fieldName] value:&before used:NULL];
        if (!hasLv) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"第 %d 个徽章读取 level 失败，已拒绝写入", i]);
            return NO;
        }
        [XYZI2 readIntMember:badge names:@[@"ID", @"Id", @"id"] value:&bid used:NULL];
        [originals addObject:@(before)];
        [ids addObject:@(bid)];
        if (before != level) toChange++;
    }
    if (toChange == 0) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"全部徽章已是 %d 级，无需修改", level]);
        return NO;
    }

    void *managerClass = XYZAdvObjectClass(manager);
    if (![XYZI2 hasMethod:managerClass name:"SaveData" argc:0]) {
        if (error) *error = XYZAdvError(@"BadgeMgr 上没有 SaveData()，未写入");
        return NO;
    }

    // Backup original levels + position arrays before any write.
    NSMutableArray *backupBadges = [NSMutableArray array];
    for (int32_t i = 0; i < count && i < (int32_t)originals.count; i++) {
        [backupBadges addObject:@{@"index": @(i), @"id": ids[i], @"level": originals[i]}];
    }
    NSDictionary *backup = @{
        @"version": @1,
        @"field": fieldName,
        @"target": @(level),
        @"count": @(count),
        @"badges": backupBadges,
        @"powerPos": posBefore[@"powerPos"],
        @"speedPos": posBefore[@"speedPos"],
        @"magicPos": posBefore[@"magicPos"],
    };
    BOOL backedUp = XYZAdvWriteBackup(@"badge-level-v1", backup);
    XYZTrace(@"badge backup=%d toChange=%d", backedUp, toChange);
    if (!backedUp) {
        if (error) *error = XYZAdvError(@"写前备份失败（Documents/OXBackups），已拒绝写入");
        return NO;
    }

    int verified = 0, failed = 0;
    NSString *reason = nil;
    NSMutableArray<NSNumber *> *touched = [NSMutableArray array];
    for (int32_t i = 0; i < count; i++) {
        int32_t before = originals[i].intValue;
        if (before == level) continue;
        void *badge = [XYZI2 listItem:list index:i];
        if (!badge) {
            failed++;
            reason = [NSString stringWithFormat:@"第 %d 个徽章对象为空", i];
            break;
        }
        [touched addObject:@(i)];
        BOOL wrote = [XYZI2 writeIntMember:badge names:@[fieldName] value:level used:NULL];
        int32_t after = before;
        [XYZI2 readIntMember:badge names:@[fieldName] value:&after used:NULL];
        if (after == level) {
            verified++;
        } else {
            failed++;
            reason = wrote
                ? [NSString stringWithFormat:@"写入后回读仍是 %d（第 %d 个）", after, i]
                : [NSString stringWithFormat:@"写入被拒绝（第 %d 个，%@ %@）", i, fieldName, declared ?: @"?"];
            break;
        }
        if (i < 3) XYZTrace(@"badge[%d] %d -> %d", i, before, after);
    }
    XYZTrace(@"badge write done verified=%d failed=%d total=%d", verified, failed, count);

    if (failed || verified != toChange) {
        XYZAdvRestoreBadgeLevels(list, fieldName, originals, touched);
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"%@；已还原", reason ?: @"徽章写入失败"]);
        return NO;
    }

    void *exc = NULL;
    [XYZI2 invokeOn:manager class:managerClass method:"SaveData" argc:0 params:NULL exception:&exc];
    XYZTrace(@"badge SaveData exc=%p", exc);
    if (exc) {
        XYZAdvRestoreBadgeLevels(list, fieldName, originals, touched);
        if (error) *error = XYZAdvError(@"SaveData 抛出异常；已还原内存");
        return NO;
    }
    XYZAdvFlushLocalPlayerPrefs("badge");

    // Re-read after save: count unchanged, IDs/order identical, every badge at
    // the target, positions unchanged.
    void *list2 = [XYZI2 getObjectMember:manager names:@[@"Badgedatas", @"BadgeDatas"] used:NULL];
    int32_t count2 = list2 ? [XYZI2 listCount:list2] : -1;
    int bad = 0, idBad = 0;
    if (count2 == count) {
        for (int32_t i = 0; i < count2; i++) {
            void *b = [XYZI2 listItem:list2 index:i];
            int32_t lv = -1, bid = 0;
            BOOL okLv = b && [XYZI2 readIntMember:b names:@[fieldName] value:&lv used:NULL] && lv == level;
            if (!okLv) bad++;
            [XYZI2 readIntMember:b names:@[@"ID", @"Id", @"id"] value:&bid used:NULL];
            if (bid != ids[i].intValue) idBad++;
        }
    } else {
        bad = -1;
    }
    BOOL posOK = YES;
    for (NSString *pn in @[@"powerPos", @"speedPos", @"magicPos"]) {
        NSArray<NSNumber *> *beforeArr = posBefore[pn];
        void *pl = [XYZI2 getObjectMember:manager names:@[pn] used:NULL];
        NSArray<NSNumber *> *now = XYZAdvReadIntList(pl);
        if (![now isEqualToArray:beforeArr]) posOK = NO;
    }
    XYZTrace(@"badge saved reread count=%d bad=%d idBad=%d posOK=%d", count2, bad, idBad, posOK);
    if (count2 != count || bad > 0 || idBad > 0 || !posOK) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:
            @"保存后回读不一致（count2=%d bad=%d idBad=%d posOK=%d）；可能已写入但无法确认，请重启核对；备份 Documents/OXBackups/badge-level-v1.json",
            count2, bad, idBad, posOK]);
        return NO;
    }

    XYZTrace(@"badge done verified=%d failed=0 total=%d", verified, count);
    if (error) *error = nil;
    return YES;
}


#pragma mark - Equipment

// Equipment level-up through the game's own one-key entry point, exactly the
// way the reference mod does it: EquipmentLevelUpOneKey(hero) per role, then
// SaveAllEquipmentAndRoles(). Nothing is written by hand.
+ (BOOL)maxEquipmentWithError:(NSError **)error {
    if (XYZAdvSlotSaveUnconfirmed) {
        if (error) *error = XYZAdvUnconfirmedError(XYZAdvSlotLockMessage());
        return NO;
    }
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    void *manager = OXAdvMgr(@"equip_alt", @"equip_mgr");
    if (!manager) {
        if (error) *error = XYZAdvError(@"找不到 EquipMgr，请先进入游戏主界面");
        return NO;
    }
    void *managerClass = XYZAdvObjectClass(manager);
    BOOL hasOneKey = [XYZI2 hasMethod:managerClass name:OXAdvMthC(@"equip_lvl_one_key") argc:1];

    // The reference calls the one-key entry with a hero; fall back to a plain
    // zero-argument form when this build only exposes the parameterless one.
    void *rklass = OXAdvCls(@"role_mgr");
    void *rmgr = [self roleManager];
    void *list = [self roleListFrom:rmgr klass:rklass used:NULL];
    int32_t count = [XYZI2 listCount:list];

    int called = 0;
    if (hasOneKey && count > 0) {
        for (int32_t i = 0; i < count && i < 512; i++) {
            void *hero = [XYZI2 listItem:list index:i];
            if (!hero) continue;
            int32_t isOwn = 1;
            if ([XYZI2 readIntMember:hero names:@[@"isOwn"] value:&isOwn used:NULL] && isOwn == 0) continue;
            void *exc = NULL;
            [XYZI2 invokeAdaptiveOn:manager class:managerClass method:OXAdvMthC(@"equip_lvl_one_key")
                        objArgument:hero intArgument:0 exception:&exc];
            if (!exc) called++;
        }
    } else if ([XYZI2 hasMethod:managerClass name:OXAdvMthC(@"equip_lvl_one_key") argc:1]) {
        void *exc = NULL;
        [XYZI2 invokeAdaptiveOn:manager class:managerClass method:OXAdvMthC(@"equip_lvl_one_key")
                    objArgument:NULL intArgument:0 exception:&exc];
        if (!exc) called = 1;
    }
    XYZTrace(@"equipment one-key method=%d roles=%d called=%d", hasOneKey, count, called);

    if (called == 0) {
        if (error) *error = XYZAdvError(@"本版本没有可用的装备一键升级接口");
        return NO;
    }

    if ([XYZI2 hasMethod:managerClass name:OXAdvMthC(@"save_all_equip_roles") argc:0]) {
        void *exc = NULL;
        [XYZI2 invokeOn:manager class:managerClass method:OXAdvMthC(@"save_all_equip_roles")
                    argc:0 params:NULL exception:&exc];
        XYZTrace(@"equipment save exc=%p", exc);
        if (!exc) XYZAdvFlushLocalPlayerPrefs("equip-max");
    } else {
        void *exc = NULL;
        [XYZI2 invokeOn:manager class:managerClass method:"SaveAllEquipment"
                    argc:0 params:NULL exception:&exc];
        if (!exc) XYZAdvFlushLocalPlayerPrefs("equip-max");
    }
    if (error) *error = nil;
    return YES;
}

#pragma mark - Battle

// Direct win, following the reference mod's chain: only a single-player
// tollgate battle that is actually running (GameRun == 3) with GameType.Normal
// (3) may be settled, Rogue (19) is refused, and the level number must be
// readable. Everything is read first; GameWin is called at most once.

static BOOL XYZAdvDirectWinSubmitted = NO;

static void *XYZAdvDirectResolveUniqueActive(void *klass, NSString *name, NSString **whyOut) {
    if (whyOut) *whyOut = nil;
    if (!klass) {
        if (whyOut) *whyOut = [NSString stringWithFormat:@"找不到 %@ 类", name];
        return NULL;
    }
    NSArray<NSValue *> *active = [XYZI2 activeSceneObjectsOfClass:klass];
    if (active.count > 1) {
        if (whyOut) *whyOut = [NSString stringWithFormat:@"%@ 活动实例不唯一（%lu 个），拒绝猜测",
                               name, (unsigned long)active.count];
        return NULL;
    }
    if (active.count == 0) {
        if (whyOut) *whyOut = [NSString stringWithFormat:@"%@ 活动实例缺失；拒绝调用GameWin", name];
        return NULL;
    }
    void *obj = active.firstObject.pointerValue;
    void *cls = [XYZI2 classOfObject:obj];
    if (cls != klass) {
        if (whyOut) *whyOut = [NSString stringWithFormat:@"%@ 实例类型不符（%@）", name,
                               cls ? [XYZI2 qualifiedClassNameOfClass:cls] : @"?"];
        return NULL;
    }
    if (![XYZI2 isActiveInHierarchy:obj]) {
        if (whyOut) *whyOut = [NSString stringWithFormat:@"%@ 实例不在活动层级", name];
        return NULL;
    }
    return obj;
}

static void *XYZAdvDirectResolveGameManager(NSString **whyOut) {
    if (whyOut) *whyOut = nil;
    void *klass = OXAdvCls(@"game_mgr");
    if (!klass) {
        if (whyOut) *whyOut = @"找不到 GameManager 类";
        return NULL;
    }
    void *inst = [XYZI2 staticMemberOfClass:klass names:@[@"Instance", @"instance"] used:NULL];
    NSArray<NSValue *> *active = [XYZI2 activeSceneObjectsOfClass:klass];
    if (active.count > 1) {
        if (whyOut) *whyOut = [NSString stringWithFormat:@"GameManager 活动实例不唯一（%lu 个），拒绝猜测",
                               (unsigned long)active.count];
        return NULL;
    }
    if (active.count == 1) {
        void *obj = active.firstObject.pointerValue;
        if (inst && inst != obj) {
            if (whyOut) *whyOut = @"GameManager 静态 Instance 与活动实例冲突；拒绝猜测";
            return NULL;
        }
        if ([XYZI2 classOfObject:obj] != klass) {
            if (whyOut) *whyOut = @"GameManager 活动实例类型不符";
            return NULL;
        }
        if (![XYZI2 isActiveInHierarchy:obj]) {
            if (whyOut) *whyOut = @"GameManager 活动实例不在活动层级";
            return NULL;
        }
        return obj;
    }
    if (inst) {
        if ([XYZI2 classOfObject:inst] != klass) {
            if (whyOut) *whyOut = @"GameManager 静态 Instance 类型不符";
            return NULL;
        }
        if (![XYZI2 isActiveInHierarchy:inst]) {
            if (whyOut) *whyOut = @"GameManager 静态 Instance 不在活动层级";
            return NULL;
        }
        return inst;
    }
    if (whyOut) *whyOut = @"GameManager 活动实例缺失；拒绝调用GameWin";
    return NULL;
}

static BOOL XYZAdvDirectReadInstanceInt(void *obj, NSArray<NSString *> *names, NSString *frag,
                                        int32_t *value, NSString **usedOut) {
    if (!obj) return NO;
    for (NSString *n in names) {
        NSString *used = nil;
        if ([XYZI2 readIntFieldExactly:obj field:n.UTF8String expectedType:frag value:value used:&used]) {
            if (usedOut) *usedOut = used;
            return YES;
        }
    }
    return NO;
}

+ (BOOL)directWinWithError:(NSError **)error {
    if (error) *error = nil;
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    // The one-shot lock must be checked BEFORE any battle-state read: after a
    // confirmed win gamestate is 5, and a second click must still report the
    // lock message instead of "not in battle".
    if (XYZAdvDirectWinSubmitted) {
        if (error) *error = XYZAdvError(@"本进程已经提交过胜利请求；禁止重入与自动重试");
        return NO;
    }
    if (!XYZAdvCheckWriteGate(NULL)) {
        if (error) *error = XYZAdvError(@"主线程、前台或授权状态已变化；停止操作");
        return NO;
    }

    void *gmClass = OXAdvCls(@"game_mgr");
    void *lmClass = OXAdvCls(@"level_mgr");
    void *pmClass = OXAdvCls(@"player_mgr_alt");
    void *uiClass = OXAdvCls(@"ui_game_mgr");
    if (!gmClass || !lmClass || !pmClass || !uiClass) {
        if (error) *error = XYZAdvError(@"缺少战斗相关类（GameManager/LevelManger/PlayerManager/UIMgr）");
        return NO;
    }

    NSString *why = nil;
    void *gm = XYZAdvDirectResolveGameManager(&why);
    if (!gm) { if (error) *error = XYZAdvError(why ?: @"找不到 GameManager 实例"); return NO; }
    void *lm = XYZAdvDirectResolveUniqueActive(lmClass, @"LevelManger", &why);
    if (!lm) { if (error) *error = XYZAdvError(why ?: @"找不到 LevelManger 实例"); return NO; }
    void *pm = XYZAdvDirectResolveUniqueActive(pmClass, @"PlayerManager", &why);
    if (!pm) { if (error) *error = XYZAdvError(why ?: @"找不到 PlayerManager 实例"); return NO; }
    void *curPlayer = [XYZI2 staticMemberOfClass:pmClass names:@[@"curPlayer", @"CurPlayer"] used:NULL];
    if (!curPlayer) {
        if (error) *error = XYZAdvError(@"PlayerManager.curPlayer 为空，无法结算");
        return NO;
    }
    if (![XYZI2 isActiveInHierarchy:curPlayer]) {
        if (error) *error = XYZAdvError(@"PlayerManager.curPlayer 不在活动层级");
        return NO;
    }

    int32_t state = -1, loading = -1, inGame = -1, type = -1, mode = -1, level = -1;
    NSString *srcState = nil, *srcLoading = nil, *srcInGame = nil, *srcType = nil, *srcMode = nil, *srcLevel = nil;
    BOOL haveState = XYZAdvDirectReadInstanceInt(gm, @[@"gamestate", @"GameState", @"gameState"], @"GameState", &state, &srcState);
    BOOL haveLoading = XYZAdvDirectReadInstanceInt(gm, @[@"isLoading"], @"Boolean", &loading, &srcLoading);
    BOOL haveInGame = [XYZI2 readStaticTypedIntOfClass:uiClass field:"isInGame" expectedType:@"Boolean"
                                                 value:&inGame used:&srcInGame];
    BOOL haveType = [XYZI2 readStaticTypedIntOfClass:uiClass field:"gameType" expectedType:@"GameType"
                                               value:&type used:&srcType];
    BOOL haveMode = [XYZI2 readStaticTypedIntOfClass:uiClass field:"tollgateMode" expectedType:@"TOLLGATE_MODE"
                                               value:&mode used:&srcMode];
    BOOL haveLevel = [XYZI2 readStaticTypedIntOfClass:uiClass field:"CurrentLevel" expectedType:@"Int32"
                                                value:&level used:&srcLevel];

    if (!haveState) {
        if (error) *error = XYZAdvError(@"读不到 GameManager.gamestate（声明类型须为 GameState）");
        return NO;
    }
    if (state != 3) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"当前不在战斗中（GameRun=%d）", state]);
        return NO;
    }
    if (!haveLoading) {
        if (error) *error = XYZAdvError(@"读不到 GameManager.isLoading（bool）");
        return NO;
    }
    if (loading != 0) {
        if (error) *error = XYZAdvError(@"战斗仍在加载（isLoading=1）");
        return NO;
    }
    if (!haveInGame) {
        if (error) *error = XYZAdvError(@"读不到 UIMgr.isInGame（静态 bool）");
        return NO;
    }
    if (inGame != 1) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"当前不在游戏对局中（isInGame=%d）", inGame]);
        return NO;
    }
    if (!haveType) {
        if (error) *error = XYZAdvError(@"读不到 UIMgr.gameType（静态 GameType）");
        return NO;
    }
    if (type == 19) {
        if (error) *error = XYZAdvError(@"Rogue 战斗不支持直接胜利");
        return NO;
    }
    if (type != 3) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"只支持普通主线战斗（GameType=%d）", type]);
        return NO;
    }
    if (!haveMode) {
        if (error) *error = XYZAdvError(@"读不到 UIMgr.tollgateMode（静态 TOLLGATE_MODE）");
        return NO;
    }
    if (mode < 0 || mode > 2) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"当前难度不支持直接胜利（tollgateMode=%d）", mode]);
        return NO;
    }
    if (!haveLevel) {
        if (error) *error = XYZAdvError(@"读不到 UIMgr.CurrentLevel（静态 Int32）");
        return NO;
    }
    if (level <= 0) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"当前关卡号异常（CurrentLevel=%d）", level]);
        return NO;
    }

    int32_t netBattleStart = -1;
    NSString *srcNetStart = nil;
    if (!XYZAdvDirectReadInstanceInt(pm, @[@"netBattleStart", @"NetBattleStart"], @"Boolean",
                                     &netBattleStart, &srcNetStart)) {
        if (error) *error = XYZAdvError(@"读不到 PlayerManager.netBattleStart（bool）");
        return NO;
    }
    if (netBattleStart != 0) {
        if (error) *error = XYZAdvError(@"联机战斗不允许直接胜利（netBattleStart=1）");
        return NO;
    }
    void *netInfos = [XYZI2 fieldObjectNamed:@"netInfos" on:pm];
    if (!netInfos) netInfos = [XYZI2 fieldObjectNamed:@"NetInfos" on:pm];
    if (!netInfos) {
        if (error) *error = XYZAdvError(@"联网玩家列表不为空或不可核验；拒绝胜利请求");
        return NO;
    }
    NSString *netCls = [XYZI2 classNameOf:netInfos] ?: @"";
    int32_t netCount = -1;
    if ([netCls containsString:@"List"]) netCount = [XYZI2 listCount:netInfos];
    else if ([netCls hasSuffix:@"[]"]) netCount = [XYZI2 arrayLength:netInfos];
    if (netCount != 0) {
        if (error) *error = XYZAdvError(@"联网玩家列表不为空或不可核验；拒绝胜利请求");
        return NO;
    }

    void *playerManager = [self playerManager];
    void *playerData = [self playerDataFromManager:playerManager];
    if (!playerData) {
        if (error) *error = XYZAdvError(@"找不到 PlayerData");
        return NO;
    }
    NSString *pdCls = [XYZI2 classNameOf:playerData] ?: @"";
    if (![pdCls isEqualToString:@"PlayerData"]) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"PlayerData 类型不符（%@）", pdCls]);
        return NO;
    }
    int32_t maxScene = 0;
    if (![XYZI2 readIntMember:playerData names:@[@"MaxScene", @"maxScene"] value:&maxScene used:NULL]) {
        if (error) *error = XYZAdvError(@"读不到 PlayerData.MaxScene");
        return NO;
    }
    if (maxScene <= 0 || level > maxScene) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"当前关卡号异常（CurrentLevel=%d, MaxScene=%d）",
                                         level, maxScene]);
        return NO;
    }

    XYZTrace(@"direct-win check ident=1 state=%d(%@) loading=%d(%@) inGame=%d(%@) type=%d(%@) mode=%d(%@) level=%d(%@) maxScene=%d netStart=%d(%@) netInfos=%@(%d)",
             state, srcState ?: @"?", loading, srcLoading ?: @"?", inGame, srcInGame ?: @"?",
             type, srcType ?: @"?", mode, srcMode ?: @"?", level, srcLevel ?: @"?",
             maxScene, netBattleStart, srcNetStart ?: @"?", netCls, netCount);

    // GameWin must be a unique zero-argument System.Void method on LevelManger.
    NSArray<NSString *> *overloads = [XYZI2 signaturesOfOverloadsNamed:"GameWin" onClass:lmClass];
    NSInteger zeroArg = 0;
    for (NSString *s in overloads) {
        if ([s rangeOfString:@"GameWin/0("].location != NSNotFound) zeroArg++;
    }
    if (zeroArg != 1) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"LevelManger.GameWin/0 重载不唯一（%ld 个）",
                                         (long)zeroArg]);
        return NO;
    }
    NSString *retType = [XYZI2 returnTypeNameOfMethodNamed:"GameWin" argc:0 onClass:lmClass];
    if (![retType isEqualToString:@"System.Void"]) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"LevelManger.GameWin 返回类型不符（%@）", retType]);
        return NO;
    }

    // Last pre-call recheck: gate, object identities, battle state.
    if (!XYZAdvCheckWriteGate(NULL)) {
        if (error) *error = XYZAdvError(@"主线程、前台或授权状态已变化；停止操作");
        return NO;
    }
    void *gm2 = XYZAdvDirectResolveGameManager(NULL);
    void *lm2 = XYZAdvDirectResolveUniqueActive(lmClass, @"LevelManger", NULL);
    void *pm2 = XYZAdvDirectResolveUniqueActive(pmClass, @"PlayerManager", NULL);
    void *cur2 = [XYZI2 staticMemberOfClass:pmClass names:@[@"curPlayer", @"CurPlayer"] used:NULL];
    int32_t state2 = -1;
    BOOL state2OK = XYZAdvDirectReadInstanceInt(gm, @[@"gamestate", @"GameState", @"gameState"], @"GameState", &state2, NULL);
    if (gm2 != gm || lm2 != lm || pm2 != pm || cur2 != curPlayer || !state2OK || state2 != 3) {
        if (error) *error = XYZAdvError(@"战斗对象或状态已变化；停止操作");
        return NO;
    }

    // One-shot lock immediately before the call.
    XYZAdvDirectWinSubmitted = YES;
    XYZTrace(@"direct-win calling GameWin level=%d mode=%d", level, mode);
    void *exc = NULL;
    [XYZI2 invokeOn:lm class:lmClass method:"GameWin" argc:0 params:NULL exception:&exc];
    XYZTrace(@"direct-win GameWin exc=%d", exc ? 1 : 0);
    if (exc) {
        if (error) *error = XYZAdvError(@"GameWin 调用异常；本进程已经提交过胜利请求；禁止重入与自动重试");
        return NO;
    }

    // Post checks: gate, identities, gamestate==5 (Win), gameType==3, mode/level unchanged.
    BOOL postGate = XYZAdvCheckWriteGate(NULL);
    void *gm3 = XYZAdvDirectResolveGameManager(NULL);
    void *lm3 = XYZAdvDirectResolveUniqueActive(lmClass, @"LevelManger", NULL);
    void *pm3 = XYZAdvDirectResolveUniqueActive(pmClass, @"PlayerManager", NULL);
    void *cur3 = [XYZI2 staticMemberOfClass:pmClass names:[NSArray arrayWithObjects:@"curPlayer", @"CurPlayer", nil] used:NULL];
    BOOL idsOK = (gm3 == gm && lm3 == lm && pm3 == pm && cur3 == curPlayer);
    int32_t state3 = -1, type3 = -1, mode3 = -1, level3 = -1;
    BOOL stateRead = XYZAdvDirectReadInstanceInt(gm, @[@"gamestate", @"GameState", @"gameState"], @"GameState", &state3, NULL);
    BOOL typeRead = [XYZI2 readStaticTypedIntOfClass:uiClass field:"gameType" expectedType:@"GameType"
                                               value:&type3 used:NULL];
    BOOL modeRead = [XYZI2 readStaticTypedIntOfClass:uiClass field:"tollgateMode" expectedType:@"TOLLGATE_MODE"
                                               value:&mode3 used:NULL];
    BOOL levelRead = [XYZI2 readStaticTypedIntOfClass:uiClass field:"CurrentLevel" expectedType:@"Int32"
                                                value:&level3 used:NULL];
    BOOL ok = postGate && idsOK && stateRead && state3 == 5 &&
              typeRead && type3 == 3 && modeRead && mode3 == mode && levelRead && level3 == level;
    XYZTrace(@"direct-win post gate=%d ids=%d state=%d type=%d mode=%d/%d level=%d/%d ok=%d",
             postGate, idsOK, state3, type3, mode3, mode, level3, level, ok);
    if (!ok) {
        NSString *detail = !postGate ? @"主线程、前台或授权状态已变化"
                         : !idsOK ? @"战斗对象身份变化"
                         : (!stateRead || state3 != 5) ? [NSString stringWithFormat:@"gamestate=%d", state3]
                         : (!typeRead || type3 != 3) ? [NSString stringWithFormat:@"gameType=%d", type3]
                         : (!modeRead || mode3 != mode) ? [NSString stringWithFormat:@"tollgateMode=%d/%d", mode3, mode]
                         : [NSString stringWithFormat:@"CurrentLevel=%d/%d", level3, level];
        if (error) *error = XYZAdvError([NSString stringWithFormat:
            @"GameWin已经尝试调用，但Win状态未获可靠确认（%@）；禁止重复请求，奖励及外部副作用未知", detail]);
        return NO;
    }
    if (error) *error = nil;
    return YES;
}

#pragma mark - Equipment (M1a read-only)

+ (void *)equipmentManager {
    return OXAdvMgr(@"equip", @"equip_mgr");
}

+ (void *)equipmentListObject {
    void *mgr = [self equipmentManager];
    if (!mgr) return NULL;
    void *list = [XYZI2 fieldObjectNamed:@"equipmentList" on:mgr];
    if (!list) {
        list = [XYZI2 getObjectMember:mgr
                                 names:@[@"equipmentList", @"EquipmentList", @"equipments", @"Equipments"]
                                  used:NULL];
    }
    return list;
}

static NSArray<NSString *> *XYZAdvEquipAttrNames(void) {
    return [[XYZConfigVault shared] advArrayForKey:@"equip_attrs"];
}

static NSArray<NSString *> *XYZAdvEquipIncNames(void) {
    return [[XYZConfigVault shared] advArrayForKey:@"equip_incs"];
}

+ (NSArray<NSDictionary *> *)loadEquipments {
    if (![self ready]) return @[];
    void *mgr = [self equipmentManager];
    if (!mgr) return @[];
    void *list = [self equipmentListObject];
    int32_t count = [XYZI2 listCount:list];
    if (count <= 0) return @[];
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    for (int32_t i = 0; i < count && i < 2048; i++) {
        void *e = [XYZI2 listItem:list index:i];
        if (!e) continue;
        int64_t uid = 0;
        [XYZI2 readInt64Member:e names:@[@"UniqueId", @"uniqueId"] value:&uid used:NULL];
        int32_t itemId = 0, level = 0, levelMax = 0, quality = 0, part = 0, isEquip = 0, belongTo = 0;
        [XYZI2 readIntMember:e names:@[@"ID"] value:&itemId used:NULL];
        [XYZI2 readIntMember:e names:@[@"Level"] value:&level used:NULL];
        [XYZI2 readIntMember:e names:@[@"LevelMax"] value:&levelMax used:NULL];
        [XYZI2 readIntMember:e names:@[@"Quality"] value:&quality used:NULL];
        [XYZI2 readIntMember:e names:@[@"Part"] value:&part used:NULL];
        [XYZI2 readIntMember:e names:@[@"isEquip"] value:&isEquip used:NULL];
        [XYZI2 readIntMember:e names:@[@"belongTo"] value:&belongTo used:NULL];
        NSString *icon = nil, *rawName = nil;
        [XYZI2 readStringMember:e names:@[@"Icon"] value:&icon used:NULL];
        [XYZI2 readStringMember:e names:@[@"Name"] value:&rawName used:NULL];
        NSString *disp = nil;
        if (icon.length) disp = icon;
        else if (rawName.length) disp = rawName;
        else disp = [NSString stringWithFormat:@"装备 %d", itemId];
        [out addObject:@{
            @"index": @(i),
            @"uniqueId": @(uid),
            @"id": @(itemId),
            @"name": disp,
            @"rawName": rawName ?: @"",
            @"level": @(level),
            @"levelMax": @(levelMax),
            @"quality": @(quality),
            @"part": @(part),
            @"isEquip": @(isEquip),
            @"belongTo": @(belongTo),
        }];
    }
    return out;
}

+ (NSString *)equipmentDetailTextAtIndex:(NSInteger)index {
    void *mgr = [self equipmentManager];
    void *list = [self equipmentListObject];
    int32_t count = [XYZI2 listCount:list];
    if (!mgr || index < 0 || index >= count) return @"装备不存在（请返回重新打开列表）";
    void *e = [XYZI2 listItem:list index:(int32_t)index];
    if (!e) return @"装备对象为空";

    NSMutableString *out = [NSMutableString stringWithString:@"（只读，未修改任何数据）\n\n"];

    int64_t uid = 0;
    BOOL uidOK = [XYZI2 readInt64Member:e names:@[@"UniqueId", @"uniqueId"] value:&uid used:NULL];
    [out appendFormat:@"UniqueId = %@\n", uidOK ? [NSString stringWithFormat:@"%lld", (long long)uid] : @"(读取失败)"];

    NSArray<NSString *> *intFields = @[@"ID", @"Part", @"Quality", @"Price", @"Level", @"LevelMax",
                                       @"Race", @"Attribute1", @"Attribute2", @"UpPrice",
                                       @"AttributeId", @"AttributeValue", @"Clear", @"isEquip", @"belongTo"];
    for (NSString *fn in intFields) {
        int32_t v = 0;
        BOOL ok = [XYZI2 readIntMember:e names:@[fn] value:&v used:NULL];
        [out appendFormat:@"%@ = %@   (type %@)\n", fn,
                          ok ? [NSString stringWithFormat:@"%d", v] : @"(读取失败)",
                          [XYZI2 typeNameOfMemberNamed:fn on:e] ?: @"?"];
    }

    for (NSString *fn in @[@"Name", @"Icon", @"Describe"]) {
        NSString *s = nil;
        BOOL ok = [XYZI2 readStringMember:e names:@[fn] value:&s used:NULL];
        [out appendFormat:@"%@ = %@\n", fn, ok ? (s ?: @"") : @"(读取失败)"];
    }

    for (NSString *ln in @[@"changeAttributeID", @"specialClearAttribute"]) {
        void *lv = [XYZI2 getObjectMember:e names:@[ln] used:NULL];
        NSArray<NSNumber *> *arr = XYZAdvReadIntList(lv);
        [out appendFormat:@"%@ (count=%lu)", ln, (unsigned long)arr.count];
        NSInteger lim = MIN((NSInteger)arr.count, 12);
        if (lim > 0) {
            [out appendString:@" = ["];
            for (NSInteger i = 0; i < lim; i++) {
                [out appendFormat:@"%@%@", i ? @"," : @"", arr[i]];
            }
            if ((NSInteger)arr.count > lim) [out appendString:@",…"];
            [out appendString:@"]"];
        }
        [out appendString:@"\n"];
    }

    [out appendString:@"\n属性 (ObscuredFloat/Single):\n"];
    for (NSString *an in XYZAdvEquipAttrNames()) {
        float fv = 0.0f;
        BOOL ok = [XYZI2 readFloatMember:e names:@[an] value:&fv used:NULL];
        [out appendFormat:@"  %@ = %@   (type %@)\n", an,
                          ok ? [NSString stringWithFormat:@"%.4f", fv] : @"(解码失败)",
                          [XYZI2 typeNameOfMemberNamed:an on:e] ?: @"?"];
    }
    [out appendString:@"\nInc 属性:\n"];
    for (NSString *an in XYZAdvEquipIncNames()) {
        float fv = 0.0f;
        BOOL ok = [XYZI2 readFloatMember:e names:@[an] value:&fv used:NULL];
        [out appendFormat:@"  %@ = %@   (type %@)\n", an,
                          ok ? [NSString stringWithFormat:@"%.4f", fv] : @"(解码失败)",
                          [XYZI2 typeNameOfMemberNamed:an on:e] ?: @"?"];
    }
    return out;
}

#pragma mark - Equipment (M1b-1 single-item edit)

static NSArray<NSString *> *XYZAdvAllEquipAttrNames(void) {
    NSMutableArray<NSString *> *a = [NSMutableArray arrayWithArray:XYZAdvEquipAttrNames()];
    [a addObjectsFromArray:XYZAdvEquipIncNames()];
    return a;
}

static BOOL XYZAdvCheckWriteGate(NSString **why) {
    if (why) *why = nil;
    if (![NSThread isMainThread]) {
        if (why) *why = @"必须在主线程操作";
        return NO;
    }
    UIApplication *app = [UIApplication sharedApplication];
    if (!app || app.applicationState != UIApplicationStateActive) {
        if (why) *why = @"应用不在前台，已停止操作";
        return NO;
    }
    XYZLicenseManager *lm = [XYZLicenseManager shared];
    if (![lm hasFeature:OXS_F_ADV()]) {
        if (why) *why = OXS_E_TIER();
        return NO;
    }
    if (![lm hasFreshOnlineCheck]) {
        if (why) *why = OXS_E_OFFLINE();
        return NO;
    }
    if (![[XYZConfigVault shared] hasAdvancedPayload]) {
        [[XYZConfigVault shared] ensureFreshIfNeeded];
        if (why) *why = OXS_E_CFG_ADV();
        return NO;
    }
    if (!_ox_inline_adv_ok(0x29E7B314u)) {
        if (why) *why = OXS_E_AUTH_FAIL();
        return NO;
    }
    return YES;
}

static BOOL XYZAdvReadEquipAttrs(void *e, NSMutableDictionary<NSString *, NSNumber *> *vals,
                                 NSMutableDictionary<NSString *, NSNumber *> *bits,
                                 int32_t *failCount, NSString **firstFail) {
    if (failCount) *failCount = 0;
    if (firstFail) *firstFail = nil;
    if (!e) return NO;
    int32_t fails = 0;
    for (NSString *an in XYZAdvAllEquipAttrNames()) {
        float fv = 0;
        if (![XYZI2 readFloatMember:e names:@[an] value:&fv used:NULL] || !isfinite(fv)) {
            fails++;
            if (firstFail && !*firstFail)
                *firstFail = [NSString stringWithFormat:@"%@ 解码失败", an];
            continue;
        }
        int32_t b = 0;
        memcpy(&b, &fv, 4);
        if (vals) vals[an] = @(fv);
        if (bits) bits[an] = @(b);
    }
    if (failCount) *failCount = fails;
    return fails == 0;
}

static BOOL XYZAdvReadEquipInts(void *e, int32_t *level, int32_t *levelMax, int32_t *quality,
                                int32_t *isEquip, int32_t *belongTo, int64_t *uniqueId, int32_t *itemId) {
    if (!e) return NO;
    int32_t lv = 0, lmx = 0, q = 0, ie = -1, bt = 0, id = 0;
    int64_t uid = 0;
    if (![XYZI2 readIntMember:e names:@[@"Level"] value:&lv used:NULL]) return NO;
    if (![XYZI2 readIntMember:e names:@[@"LevelMax"] value:&lmx used:NULL]) return NO;
    if (![XYZI2 readIntMember:e names:@[@"Quality"] value:&q used:NULL]) return NO;
    if (![XYZI2 readIntMember:e names:@[@"isEquip"] value:&ie used:NULL]) return NO;
    if (![XYZI2 readIntMember:e names:@[@"belongTo"] value:&bt used:NULL]) return NO;
    if (![XYZI2 readInt64Member:e names:@[@"UniqueId"] value:&uid used:NULL]) return NO;
    if (![XYZI2 readIntMember:e names:@[@"ID"] value:&id used:NULL]) return NO;
    if (level) *level = lv;
    if (levelMax) *levelMax = lmx;
    if (quality) *quality = q;
    if (isEquip) *isEquip = ie;
    if (belongTo) *belongTo = bt;
    if (uniqueId) *uniqueId = uid;
    if (itemId) *itemId = id;
    return YES;
}

static NSString *XYZAdvDataHex(NSData *d) {
    if (!d) return @"";
    const uint8_t *b = (const uint8_t *)d.bytes;
    NSMutableString *s = [NSMutableString stringWithCapacity:d.length * 2];
    for (NSUInteger i = 0; i < d.length; i++) [s appendFormat:@"%02x", b[i]];
    return s;
}

static BOOL XYZAdvVerifyBackup(NSString *key, NSDictionary *expected) {
    @try {
        NSArray<NSString *> *dirs =
            NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        NSString *dir = [(dirs.firstObject ?: NSTemporaryDirectory())
                          stringByAppendingPathComponent:@"OXBackups"];
        NSString *path = [dir stringByAppendingPathComponent:
                               [key stringByAppendingString:@".json"]];
        NSData *data = [NSData dataWithContentsOfFile:path];
        if (data.length == 0) return NO;
        id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        if (![obj isKindOfClass:[NSDictionary class]]) return NO;
        NSDictionary *d = obj;
        NSDictionary *extra = d[@"extra"];
        BOOL extraOK = [extra isKindOfClass:[NSDictionary class]] &&
                       extra[@"Name"] && extra[@"Icon"] && extra[@"Describe"] &&
                       extra[@"UpId_len"] && extra[@"Part"] && extra[@"Price"];
        return [d[@"uniqueId"] isEqual:expected[@"uniqueId"]] &&
               [d[@"attrRawHex"] isKindOfClass:[NSDictionary class]] &&
               [(NSDictionary *)d[@"attrRawHex"] count] == 23 &&
               [d[@"levelRawHex"] isKindOfClass:[NSString class]] &&
               [(NSString *)d[@"levelRawHex"] length] > 0 &&
               extraOK;
    } @catch (__unused NSException *e) {
        return NO;
    }
}

static NSDictionary<NSString *, NSString *> *XYZAdvEquipRawHexMap(void *e) {
    NSMutableDictionary<NSString *, NSString *> *m = [NSMutableDictionary dictionary];
    if (!e) return m;
    for (NSString *an in XYZAdvAllEquipAttrNames()) {
        NSData *raw = [XYZI2 rawBytesOfMember:e name:an];
        m[an] = raw ? XYZAdvDataHex(raw) : @"x";
    }
    return m;
}

static NSDictionary *XYZAdvEquipExtraState(void *e) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *fn in @[@"Part", @"Price", @"Race", @"Attribute1", @"Attribute2",
                           @"AttributeId", @"AttributeValue", @"Clear", @"UpPrice"]) {
        int32_t v = 0;
        if ([XYZI2 readIntMember:e names:@[fn] value:&v used:NULL]) d[fn] = @(v);
        else d[fn] = @"x";
    }
    for (NSString *sn in @[@"Name", @"Icon", @"Describe"]) {
        NSString *s = nil;
        if ([XYZI2 readStringMember:e names:@[sn] value:&s used:NULL]) d[sn] = s ?: @"";
        else d[sn] = @"x";
    }
    for (NSString *ln in @[@"changeAttributeID", @"specialClearAttribute"]) {
        void *lv = [XYZI2 getObjectMember:e names:@[ln] used:NULL];
        d[ln] = lv ? XYZAdvReadIntList(lv) : @[];
    }
    void *upId = [XYZI2 getObjectMember:e names:@[@"UpId"] used:NULL];
    if (upId) {
        BOOL isArr = [XYZI2 isArrayObject:upId];
        int32_t len = isArr ? [XYZI2 arrayLength:upId] : [XYZI2 listCount:upId];
        d[@"UpId_len"] = @(len);
        d[@"UpId_ptr"] = [NSString stringWithFormat:@"0x%llx", (unsigned long long)(uintptr_t)upId];
    } else {
        d[@"UpId_len"] = @(-1);
    }
    return d;
}

static NSArray<NSDictionary *> *XYZAdvEquipSnapshot(void *list) {
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    int32_t count = [XYZI2 listCount:list];
    if (count < 0) count = 0;
    if (count > 2048) count = 2048;
    for (int32_t i = 0; i < count; i++) {
        void *e = [XYZI2 listItem:list index:i];
        if (!e) {
            [out addObject:@{@"index": @(i), @"missing": @1}];
            continue;
        }
        int32_t lv = 0, lmx = 0, q = 0, ie = -1, bt = 0, id = 0;
        int64_t uid = 0;
        BOOL ints = XYZAdvReadEquipInts(e, &lv, &lmx, &q, &ie, &bt, &uid, &id);
        NSMutableDictionary<NSString *, NSNumber *> *bits = [NSMutableDictionary dictionary];
        int32_t fails = 0;
        XYZAdvReadEquipAttrs(e, nil, bits, &fails, NULL);
        [out addObject:@{
            @"index": @(i),
            @"uid": @(uid),
            @"id": @(id),
            @"level": @(lv),
            @"levelMax": @(lmx),
            @"quality": @(q),
            @"isEquip": @(ie),
            @"belongTo": @(bt),
            @"attrBits": bits,
            @"attrFail": @(fails),
            @"attrRaw": XYZAdvEquipRawHexMap(e),
            @"intsOK": @(ints),
            @"extra": XYZAdvEquipExtraState(e),
        }];
    }
    return out;
}

// Serialise the 23 attribute bits in canonical order for reliable comparison.
static NSString *XYZAdvAttrBitsKey(NSDictionary<NSString *, NSNumber *> *bits) {
    NSMutableString *s = [NSMutableString string];
    for (NSString *an in XYZAdvAllEquipAttrNames()) {
        NSNumber *b = bits[an];
        if (!b) {
            [s appendString:@"x,"];
        } else {
            [s appendFormat:@"%d,", b.intValue];
        }
    }
    return s;
}

static BOOL XYZAdvRestoreEquipChanges(void *e, NSArray<NSDictionary *> *touchedAttrs,
                                      BOOL touchedLevel, int32_t origLevel, NSData *levelRaw) {
    BOOL ok = YES;
    for (NSDictionary *t in touchedAttrs) {
        NSString *an = t[@"name"];
        NSData *oldRaw = t[@"oldRaw"];
        NSString *rsn = nil;
        if (!oldRaw || ![XYZI2 writeRawBytes:e name:an data:oldRaw reason:&rsn]) {
            XYZTrace(@"equip rollback attr %@ raw restore failed: %@", an, rsn ?: @"?");
            ok = NO;
            continue;
        }
        float chk = 0;
        int32_t chkB = 0;
        int32_t wantB = [t[@"oldBits"] intValue];
        BOOL rd = [XYZI2 readFloatMember:e names:@[an] value:&chk used:NULL];
        memcpy(&chkB, &chk, 4);
        if (!rd || chkB != wantB) {
            XYZTrace(@"equip rollback attr %@ verify failed bits=%08x want=%08x", an, chkB, wantB);
            ok = NO;
        }
    }
    if (touchedLevel) {
        NSString *rsn = nil;
        if (!levelRaw || ![XYZI2 writeRawBytes:e name:@"Level" data:levelRaw reason:&rsn]) {
            XYZTrace(@"equip rollback Level raw restore failed: %@", rsn ?: @"?");
            ok = NO;
        } else {
            int32_t chk = 0;
            if (![XYZI2 readIntMember:e names:@[@"Level"] value:&chk used:NULL] || chk != origLevel) {
                XYZTrace(@"equip rollback Level verify failed chk=%d want=%d", chk, origLevel);
                ok = NO;
            }
        }
    }
    XYZTrace(@"equip rollback touchedAttrs=%lu touchedLevel=%d ok=%d",
             (unsigned long)touchedAttrs.count, touchedLevel, ok);
    return ok;
}

#pragma mark - M1b-2 slot config / slot info (persistent attribute slots)

static NSString *XYZAdvSlotVerifiedName(NSString *attrKey) {
    NSString *pfx = [[XYZConfigVault shared] advEslotPrefix];
    if (pfx.length == 0 || ![attrKey isKindOfClass:[NSString class]] || ![attrKey hasPrefix:pfx]) return nil;
    NSString *suf = [attrKey substringFromIndex:pfx.length];
    if ([suf isEqualToString:@"1"]) return @"Attack";
    if ([suf isEqualToString:@"2"]) return @"HP";
    if ([suf isEqualToString:@"3"]) return @"PhysicsDefense";
    if ([suf isEqualToString:@"11"]) return @"AntiCri";
    if ([suf isEqualToString:@"14"]) return @"AntiCriDmg";
    if ([suf isEqualToString:@"16"]) return @"AntiIgoD";
    return nil;
}

static NSString *XYZAdvSlotAttrLabel(NSString *attrKey) {
    if (![attrKey isKindOfClass:[NSString class]] || attrKey.length == 0) return @"（未知类型）";
    NSString *n = XYZAdvSlotVerifiedName(attrKey);
    if (n) return n;
    NSString *pfx = [[XYZConfigVault shared] advEslotPrefix];
    NSString *shortKey = (pfx.length > 0) ? [attrKey stringByReplacingOccurrencesOfString:pfx withString:@"A_"] : attrKey;
    return [NSString stringWithFormat:@"%@（名称未核验）", shortKey];
}

static BOOL XYZAdvSlotIntFieldRead(void *obj, NSString *name, int32_t *out) {
    if (out) *out = 0;
    NSString *used = nil;
    if (![XYZI2 readIntMember:obj names:@[name] value:out used:&used]) return NO;
    return [used isEqualToString:name] ||
           [used isEqualToString:[name stringByAppendingString:@"(get)"]];
}

// Fail-closed parser for DataManager.get_equipmentReset/0 (does NOT reuse the
// probe parser, which silently skips bad rows). Every row must expose all six
// fields, IDs must be unique, and (Attribute, Type, Color) must be unique.
static NSDictionary *XYZAdvSlotConfigStrict(NSString **why) {
    if (why) *why = nil;
    void *dmClass = OXAdvCls(@"data_mgr");
    if (!dmClass) { if (why) *why = @"no DataManager"; return nil; }
    BOOL dmStatic = [XYZI2 methodIsStatic:dmClass name:"get_equipmentReset" argc:0];
    void *dm = NULL;
    if (!dmStatic) {
        dm = OXAdvMgr(@"data", @"data_mgr");
        if (!dm) {
            dm = [XYZI2 staticMemberOfClass:dmClass
                                      names:@[@"Instance", @"instance", @"Self", @"_instance"]
                                       used:NULL];
        }
    }
    if (!dmStatic && !dm) { if (why) *why = @"no DataManager instance"; return nil; }
    void *exc = NULL;
    XYZTraceC("slotcfg: call get_equipmentReset");
    void *res = [XYZI2 invokeOn:(dmStatic ? NULL : dm)
                          class:(dmStatic ? dmClass : XYZAdvObjectClass(dm))
                         method:"get_equipmentReset" argc:0 params:NULL exception:&exc];
    XYZTraceC("slotcfg: ret get_equipmentReset exc=%d ptr=%p", exc ? 1 : 0, res);
    if (exc || !res) { if (why) *why = @"get_equipmentReset failed"; return nil; }
    NSString *rcn = [XYZI2 classNameOf:res];
    if (!rcn || ![rcn containsString:@"List"]) { if (why) *why = @"reset result not List"; return nil; }
    int32_t rc = [XYZI2 listCount:res];
    if (rc < 1 || rc > 512) {
        if (why) *why = [NSString stringWithFormat:@"reset count invalid(%d)", rc];
        return nil;
    }
    NSMutableArray<NSDictionary *> *rows = [NSMutableArray array];
    NSMutableDictionary<NSNumber *, NSDictionary *> *byId = [NSMutableDictionary dictionary];
    NSMutableSet<NSString *> *triples = [NSMutableSet set];
    for (int32_t i = 0; i < rc; i++) {
        void *it = [XYZI2 listItem:res index:i];
        if (!it) { if (why) *why = [NSString stringWithFormat:@"row %d null", i]; return nil; }
        NSString *ecn = [XYZI2 classNameOf:it];
        if (!ecn || ![ecn containsString:OXAdvClsName(@"equip_reset_attr")]) {
            if (why) *why = [NSString stringWithFormat:@"row %d class %@", i, ecn ?: @"?"];
            return nil;
        }
        int32_t rid = 0, val = 0, prob = 0, ty = 0, col = 0;
        if (!XYZAdvSlotIntFieldRead(it, @"ID", &rid)) {
            if (why) *why = [NSString stringWithFormat:@"row %d ID unreadable", i];
            return nil;
        }
        NSString *attr = nil;
        NSString *used = nil;
        if (![XYZI2 readStringMember:it names:@[@"Attribute"] value:&attr used:&used] ||
            ![used isEqualToString:@"Attribute"] || attr.length == 0) {
            if (why) *why = [NSString stringWithFormat:@"row %d Attribute unreadable", i];
            return nil;
        }
        if (!XYZAdvSlotIntFieldRead(it, @"Value", &val)) {
            if (why) *why = [NSString stringWithFormat:@"row %d Value unreadable", i];
            return nil;
        }
        if (!XYZAdvSlotIntFieldRead(it, @"Probability", &prob)) {
            if (why) *why = [NSString stringWithFormat:@"row %d Probability unreadable", i];
            return nil;
        }
        if (!XYZAdvSlotIntFieldRead(it, @"Type", &ty)) {
            if (why) *why = [NSString stringWithFormat:@"row %d Type unreadable", i];
            return nil;
        }
        if (!XYZAdvSlotIntFieldRead(it, @"Color", &col)) {
            if (why) *why = [NSString stringWithFormat:@"row %d Color unreadable", i];
            return nil;
        }
        if (byId[@(rid)]) {
            if (why) *why = [NSString stringWithFormat:@"duplicate row ID %d", rid];
            return nil;
        }
        NSString *triple = [NSString stringWithFormat:@"%@|%d|%d", attr, ty, col];
        if ([triples containsObject:triple]) {
            if (why) *why = [NSString stringWithFormat:@"duplicate (attr,type,color) at row %d", i];
            return nil;
        }
        [triples addObject:triple];
        NSDictionary *row = @{@"id": @(rid), @"attr": attr, @"val": @(val),
                              @"prob": @(prob), @"type": @(ty), @"color": @(col)};
        [rows addObject:row];
        byId[@(rid)] = row;
    }
    if ((int32_t)rows.count != rc || byId.count != (NSUInteger)rc) {
        if (why) *why = @"row/byId count mismatch";
        return nil;
    }
    return @{@"rows": rows, @"byId": byId};
}

// Read-only slot description for one equipment. outOK=YES only when the list
// has 0..64 decodable ObscuredInt slots and every current ID exists in byId.
// (Fengye 0.14.2 Panda supports 0..64 original slots; old UI was 6.)
static NSArray<NSDictionary *> *XYZAdvSlotInfoForEquipment(void *e, NSDictionary *byId,
                                                           BOOL *outOK, NSString **outWhy) {
    if (outOK) *outOK = NO;
    if (outWhy) *outWhy = nil;
    NSMutableArray<NSDictionary *> *slots = [NSMutableArray array];
    if (!e) { if (outWhy) *outWhy = @"装备对象为空"; return slots; }
    NSString *ct = [XYZI2 typeNameOfMemberNamed:@"changeAttributeID" on:e];
    if (!ct || ![ct containsString:@"List<ObscuredInt>"]) {
        if (outWhy) *outWhy = [NSString stringWithFormat:@"changeAttributeID 类型异常（%@）", ct ?: @"?"];
        return slots;
    }
    void *cl = [XYZI2 fieldObjectNamed:@"changeAttributeID" on:e];
    if (!cl) { if (outWhy) *outWhy = @"缺少 changeAttributeID 字段"; return slots; }
    NSString *lcn = [XYZI2 classNameOf:cl];
    if (!lcn || ![lcn containsString:@"List"]) {
        if (outWhy) *outWhy = @"changeAttributeID 不是 List";
        return slots;
    }
    int32_t n = [XYZI2 listCount:cl];
    if (n < 0 || n > 64) {
        if (outWhy) *outWhy = [NSString stringWithFormat:@"词条超过 64 槽（%d），拒绝修改", n];
        return slots;
    }
    if (n == 0) { if (outOK) *outOK = YES; return slots; }
    void *el0 = [XYZI2 listItem:cl index:0];
    NSString *ecn0 = el0 ? [XYZI2 classNameOf:el0] : nil;
    if (!ecn0 || ![ecn0 containsString:@"ObscuredInt"]) {
        if (outWhy) *outWhy = [NSString stringWithFormat:@"词条元素类型异常（%@）", ecn0 ?: @"?"];
        return slots;
    }
    // Element class check via the declared List<ObscuredInt> already passed;
    // verify every boxed element is ObscuredInt too (cheap, <=64).
    for (int32_t i = 0; i < n; i++) {
        void *bi = [XYZI2 listItem:cl index:i];
        NSString *bcn = bi ? [XYZI2 classNameOf:bi] : nil;
        if (!bcn || ![bcn containsString:@"ObscuredInt"]) {
            if (outWhy) *outWhy = [NSString stringWithFormat:@"词条[%d] 元素类型异常", i];
            return slots;
        }
    }
    NSArray<NSNumber *> *ids = XYZAdvReadIntList(cl);
    if ((int32_t)ids.count != n) { if (outWhy) *outWhy = @"词条 ID 解码失败"; return slots; }
    BOOL allValid = (byId != nil && byId.count > 0);
    for (int32_t i = 0; i < n; i++) {
        int32_t sid = ids[i].intValue;
        NSDictionary *row = byId[@(sid)];
        if (!row) allValid = NO;
        NSString *attr = row[@"attr"] ?: @"";
        [slots addObject:@{
            @"index": @(i),
            @"id": @(sid),
            @"attr": attr,
            @"attrName": XYZAdvSlotAttrLabel(attr),
            @"value": row[@"val"] ?: @(0),
            @"type": row[@"type"] ?: @(0),
            @"color": row[@"color"] ?: @(0),
            @"prob": row[@"prob"] ?: @(0),
            @"valid": @(row != nil),
        }];
    }
    if (!byId || byId.count == 0) {
        if (outWhy) *outWhy = @"词条配置表不可用";
        return slots;
    }
    if (!allValid) { if (outWhy) *outWhy = @"部分词条 ID 不在配置表中"; return slots; }
    if (outOK) *outOK = YES;
    return slots;
}

+ (NSDictionary *)equipmentEditInfoAtIndex:(NSInteger)index {
    if (![self ready]) return nil;
    void *list = [self equipmentListObject];
    int32_t count = [XYZI2 listCount:list];
    if (!list || index < 0 || index >= count) return nil;
    void *e = [XYZI2 listItem:list index:(int32_t)index];
    if (!e) return nil;
    int32_t level = 0, levelMax = 0, quality = 0, isEquip = -1, belongTo = 0, itemId = 0;
    int64_t uid = 0;
    if (!XYZAdvReadEquipInts(e, &level, &levelMax, &quality, &isEquip, &belongTo, &uid, &itemId))
        return nil;
    NSString *icon = nil, *rawName = nil;
    [XYZI2 readStringMember:e names:@[@"Icon"] value:&icon used:NULL];
    [XYZI2 readStringMember:e names:@[@"Name"] value:&rawName used:NULL];
    NSString *disp = nil;
    if (icon.length) disp = icon;
    else if (rawName.length) disp = rawName;
    else disp = [NSString stringWithFormat:@"装备 %d", itemId];

    NSMutableDictionary<NSString *, NSNumber *> *attrs = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSNumber *> *bits = [NSMutableDictionary dictionary];
    int32_t fails = 0;
    NSString *firstFail = nil;
    XYZAdvReadEquipAttrs(e, attrs, bits, &fails, &firstFail);
    BOOL editable = (isEquip == 0 && belongTo == 0);
    NSString *cfgWhy = nil;
    NSDictionary *cfg = XYZAdvSlotConfigStrict(&cfgWhy);
    NSDictionary<NSNumber *, NSDictionary *> *byId = cfg[@"byId"] ?: @{};
    BOOL slotsOK = NO;
    NSString *slotsWhy = nil;
    NSArray<NSDictionary *> *slots = XYZAdvSlotInfoForEquipment(e, byId, &slotsOK, &slotsWhy);
    if (!cfg) {
        slotsOK = NO;
        slotsWhy = [NSString stringWithFormat:@"词条配置读取失败：%@", cfgWhy ?: @"?"];
    }
    return @{
        @"index": @(index),
        @"uniqueId": @(uid),
        @"id": @(itemId),
        @"name": disp,
        @"rawName": rawName ?: @"",
        @"level": @(level),
        @"levelMax": @(levelMax),
        @"quality": @(quality),
        @"isEquip": @(isEquip),
        @"belongTo": @(belongTo),
        @"editable": @(editable),
        @"attrs": attrs,
        @"attrBits": bits,
        @"decodeFail": @(fails),
        @"slots": slots,
        @"slotsOK": @(slotsOK),
        @"slotsReason": slotsWhy ?: @"",
    };
}

+ (NSArray<NSDictionary *> *)equipmentSlotConfigRows {
    if (![self ready]) return @[];
    if (![NSThread isMainThread]) return @[];
    NSString *why = nil;
    NSDictionary *cfg = XYZAdvSlotConfigStrict(&why);
    NSArray<NSDictionary *> *rows = cfg[@"rows"];
    if (![rows isKindOfClass:[NSArray class]]) return @[];
    // Fengye 0.14.2 Panda: replacement ID range is 1..96 (24 x 4 grid).
    NSMutableArray<NSDictionary *> *kept = [NSMutableArray array];
    for (NSDictionary *r in rows) {
        int32_t rid = [r[@"id"] intValue];
        if (rid >= 1 && rid <= 96) [kept addObject:r];
    }
    return [kept sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        int32_t ia = [a[@"id"] intValue], ib = [b[@"id"] intValue];
        if (ia < ib) return NSOrderedAscending;
        if (ia > ib) return NSOrderedDescending;
        return NSOrderedSame;
    }];
}

+ (BOOL)applyEquipmentAtIndex:(NSInteger)index
               expectedUniqueId:(int64_t)uniqueId
                        changes:(NSDictionary<NSString *, NSNumber *> *)changes
                          error:(NSError **)error {
    if (error) *error = nil;
    if (XYZAdvSlotSaveUnconfirmed) {
        if (error) *error = XYZAdvUnconfirmedError(XYZAdvSlotLockMessage());
        return NO;
    }
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    NSString *gateWhy = nil;
    if (!XYZAdvCheckWriteGate(&gateWhy) || !_ox_inline_adv_ok(0x3B81D402u)) {
        if (error) *error = XYZAdvError(gateWhy ?: OXS_E_AUTH_FAIL());
        return NO;
    }
    if (![changes isKindOfClass:[NSDictionary class]] || changes.count == 0) {
        if (error) *error = XYZAdvError(@"没有要修改的内容");
        return NO;
    }
    NSArray<NSString *> *attrNames = XYZAdvAllEquipAttrNames();
    // Fengye 0.14.2 Panda Plan edits the 14 whole-equipment attribute totals
    // (HP..AntiCriDmg, not the *Inc fields) in addition to Level.
    NSArray<NSString *> *totalAttrNames = XYZAdvEquipAttrNames();
    for (NSString *k in changes) {
        if (![k isEqualToString:@"Level"] && ![totalAttrNames containsObject:k]) {
            if (error) *error = XYZAdvError(@"仅支持修改等级和 14 项整件属性总值（HP/Attack/PhysicsDefense/MagicDefense/Dodge/IgnoreDefense/CritChance/ColdDown/AntiPd/AntiMd/AntiCri/HitRate/AntiIgoD/AntiCriDmg）");
            return NO;
        }
    }
    void *mgr = [self equipmentManager];
    void *list = mgr ? [XYZI2 fieldObjectNamed:@"equipmentList" on:mgr] : NULL;
    int32_t count = [XYZI2 listCount:list];
    if (!mgr || !list || count <= 0) {
        if (error) *error = XYZAdvError(@"未读取到装备列表，请先进入游戏主界面");
        return NO;
    }
    if (count > 2048) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"装备数量异常（%d），已拒绝", count]);
        return NO;
    }
    {
        // Duplicate UniqueId or repeated object => ambiguous snapshot, refuse.
        NSMutableSet<NSNumber *> *seenUids = [NSMutableSet set];
        NSMutableSet<NSValue *> *seenObjs = [NSMutableSet set];
        for (int32_t i = 0; i < count; i++) {
            void *it = [XYZI2 listItem:list index:i];
            if (!it) continue;
            int64_t u = 0;
            if (![XYZI2 readInt64Member:it names:@[@"UniqueId"] value:&u used:NULL]) {
                if (error) *error = XYZAdvError([NSString stringWithFormat:@"装备[%d] UniqueId 读取失败，拒绝", i]);
                return NO;
            }
            NSNumber *uk = @(u);
            NSValue *ok = [NSValue valueWithPointer:it];
            if ([seenUids containsObject:uk] || [seenObjs containsObject:ok]) {
                if (error) *error = XYZAdvError(@"装备唯一标识重复，拒绝歧义快照");
                return NO;
            }
            [seenUids addObject:uk];
            [seenObjs addObject:ok];
        }
    }
    if (index < 0 || index >= count) {
        if (error) *error = XYZAdvError(@"装备索引无效，请刷新列表");
        return NO;
    }
    void *e = [XYZI2 listItem:list index:(int32_t)index];
    if (!e) {
        if (error) *error = XYZAdvError(@"装备对象为空");
        return NO;
    }
    int32_t level = 0, levelMax = 0, quality = 0, isEquip = -1, belongTo = 0, itemId = 0;
    int64_t uid = 0;
    if (!XYZAdvReadEquipInts(e, &level, &levelMax, &quality, &isEquip, &belongTo, &uid, &itemId)) {
        if (error) *error = XYZAdvError(@"装备基础字段读取失败，拒绝修改");
        return NO;
    }
    if (uid != uniqueId) {
        if (error) *error = XYZAdvError(@"装备已变化（UniqueId 不匹配），请刷新列表");
        return NO;
    }
    if (isEquip != 0) {
        if (error) *error = XYZAdvError(@"已穿戴装备不能修改，请先卸下");
        return NO;
    }
    if (belongTo != 0) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:
            @"装备归属状态异常（belongTo=%d），拒绝修改", belongTo]);
        return NO;
    }
    if (levelMax <= 0) {
        if (error) *error = XYZAdvError(@"装备等级上限异常，拒绝修改");
        return NO;
    }
    NSMutableDictionary<NSString *, NSNumber *> *curVals = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSNumber *> *curBits = [NSMutableDictionary dictionary];
    int32_t decodeFails = 0;
    NSString *firstFail = nil;
    XYZAdvReadEquipAttrs(e, curVals, curBits, &decodeFails, &firstFail);
    // Per-field policy: undecoded fields do not block editing other fields /
    // Level; only an attribute that is actually being changed must decode.
    // Type/layout precheck for Level (hardened ObscuredInt) and raw-byte capture
    // for byte-exact rollback / backup.
    NSString *levelType = [XYZI2 typeNameOfMemberNamed:@"Level" on:e] ?: @"";
    NSString *levelMaxType = [XYZI2 typeNameOfMemberNamed:@"LevelMax" on:e] ?: @"";
    if (![levelType containsString:@"ObscuredInt"] || ![levelMaxType containsString:@"ObscuredInt"]) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:
            @"Level/LevelMax 类型异常（%@ / %@），拒绝修改", levelType, levelMaxType]);
        return NO;
    }
    NSData *levelRaw = [XYZI2 rawBytesOfMember:e name:@"Level"];
    if (!levelRaw || levelRaw.length != 40) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:
            @"Level 原始结构异常（%lu 字节，期望加固 ObscuredInt 40 字节），拒绝修改",
            (unsigned long)levelRaw.length]);
        return NO;
    }
    NSMutableDictionary<NSString *, NSString *> *attrRawHex = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSData *> *attrRawData = [NSMutableDictionary dictionary];
    for (NSString *an in attrNames) {
        NSData *raw = [XYZI2 rawBytesOfMember:e name:an];
        if (!raw || raw.length != 24) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:
                @"属性 %@ 原始结构异常（%lu 字节），拒绝修改", an, (unsigned long)raw.length]);
            return NO;
        }
        attrRawData[an] = raw;
        attrRawHex[an] = XYZAdvDataHex(raw);
    }

    // Validate and normalise requested changes.
    NSMutableArray<NSDictionary *> *attrChanges = [NSMutableArray array];
    for (NSString *an in attrNames) {
        NSNumber *num = changes[an];
        if (!num) continue;
        if (!curVals[an] || !curBits[an]) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:
                @"属性 %@ 当前值解码失败，不能修改该属性", an]);
            return NO;
        }
        double d = num.doubleValue;
        // Fengye 0.14.2 _FPEEditDecimal allows values in -1e9..1e9 (optional sign).
        if (!isfinite(d) || d < -1e9 || d > 1e9) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:
                @"属性 %@ 数值非法（需 -1e9 到 1e9 的有限数）", an]);
            return NO;
        }
        float f = (float)d;
        if (!isfinite(f)) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"属性 %@ 超出浮点范围", an]);
            return NO;
        }
        if (f == 0.0f) f = 0.0f; // normalise -0.0 to +0.0
        int32_t nb = 0;
        memcpy(&nb, &f, 4);
        int32_t ob = curBits[an].intValue;
        if (nb == ob) continue;
        [attrChanges addObject:@{
            @"name": an,
            @"value": @(f),
            @"old": curVals[an],
            @"oldBits": @(ob),
            @"newBits": @(nb),
            @"oldRaw": attrRawData[an],
        }];
    }
    BOOL levelChanged = NO;
    int32_t newLevel = level;
    NSNumber *lvlNum = changes[@"Level"];
    if (lvlNum) {
        double dv = lvlNum.doubleValue;
        // Range-check in double BEFORE narrowing to int32 (avoid overflow wrap).
        if (!isfinite(dv) || dv != floor(dv) || dv < 1.0 || dv > (double)levelMax) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:
                @"等级需为 1 到 %d 之间的整数", levelMax]);
            return NO;
        }
        newLevel = (int32_t)dv;
        levelChanged = (newLevel != level);
    }
    if (attrChanges.count == 0 && !levelChanged) {
        if (error) *error = XYZAdvError(@"数值没有变化，无需修改");
        return NO;
    }
    // Pre-validate every attribute that will be written (calibration only, no write).
    for (NSDictionary *t in attrChanges) {
        NSString *an = t[@"name"];
        NSString *rsn = nil;
        if (![XYZI2 checkFloatWriteModel:e name:an reason:&rsn]) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:
                @"属性 %@ 写入模型标定失败：%@；未写入", an, rsn ?: @"?"]);
            return NO;
        }
    }

    XYZTrace(@"equip edit begin uid=%lld id=%d index=%ld attrs=%lu level=%d->%d",
             (long long)uid, itemId, (long)index, (unsigned long)attrChanges.count,
             level, levelChanged ? newLevel : level);

    // Precheck the save entry BEFORE writing anything: holder -> SaveDatas instance,
    // unique SaveEquipmentList/1 instance method taking List<EquipmentData> -> void.
    void *saveMgr = OXAdvMgr(@"save_alt", @"save_datas");
    void *saveClass = saveMgr ? XYZAdvObjectClass(saveMgr) : NULL;
    NSArray<NSString *> *saveOverloads = saveClass ?
        [XYZI2 signaturesOfOverloadsNamed:OXAdvMthC(@"save_equip_list") onClass:saveClass] : @[];
    NSString *saveSig = saveClass ?
        [XYZI2 fullSignatureOfMethodNamed:OXAdvMthC(@"save_equip_list") argc:1 onClass:saveClass] : @"(missing)";
    int argc1Overloads = 0;
    for (NSString *s in saveOverloads)
        if ([s rangeOfString:[OXAdvMth(@"save_equip_list") stringByAppendingString:@"/1("]].location != NSNotFound) argc1Overloads++;
    BOOL saveShapeOK = saveMgr && saveClass && argc1Overloads == 1 &&
        ![saveSig hasPrefix:@"[static]"] &&
        [saveSig rangeOfString:@"System.Collections.Generic.List"].location != NSNotFound &&
        [saveSig rangeOfString:@"EquipmentData"].location != NSNotFound &&
        [saveSig rangeOfString:@"System.Void"].location != NSNotFound;
    if (!saveShapeOK) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:
            @"预检失败：SaveDatas.SaveEqList/1 签名不符或重载不唯一（sig=%@ argc1=%d）；未写入",
            saveSig, argc1Overloads]);
        return NO;
    }
    void *eqSaveList0 = [XYZI2 fieldObjectNamed:@"EquipmentSaveList" on:saveMgr];
    if (!eqSaveList0) {
        if (error) *error = XYZAdvError(@"预检失败：SaveDatas 缺少 EquipmentSaveList 字段；未写入");
        return NO;
    }
    int32_t eqGoodsCount0 = [XYZI2 listCount:eqSaveList0];
    int eqMatches0 = 0;
    void *eqGoods0 = (eqGoodsCount0 > 0)
        ? XYZAdvSlotFindUniqueByUid(eqSaveList0, uniqueId, &eqMatches0, NULL) : NULL;
    int32_t eqGoodsID0 = 0, eqGoodsLevel0 = 0;
    if (eqGoods0) {
        [XYZI2 readIntMember:eqGoods0 names:@[@"ID"] value:&eqGoodsID0 used:NULL];
        [XYZI2 readIntMember:eqGoods0 names:@[@"Level"] value:&eqGoodsLevel0 used:NULL];
    }

    // Snapshot for backup and post-save verification.
    NSArray<NSDictionary *> *snapBefore = XYZAdvEquipSnapshot(list);
    NSDictionary *targetExtraBefore = XYZAdvEquipExtraState(e);
    NSMutableArray<NSNumber *> *orderUids = [NSMutableArray array];
    for (NSDictionary *s in snapBefore) [orderUids addObject:s[@"uid"] ?: @(-1)];
    NSDictionary *backup = @{
        @"version": @1,
        @"uniqueId": @(uid),
        @"id": @(itemId),
        @"index": @(index),
        @"objectIdentity": [NSString stringWithFormat:@"0x%llx", (unsigned long long)(uintptr_t)e],
        @"listIdentity": [NSString stringWithFormat:@"0x%llx", (unsigned long long)(uintptr_t)list],
        @"count": @(count),
        @"orderUids": orderUids,
        @"level": @(level),
        @"levelMax": @(levelMax),
        @"quality": @(quality),
        @"isEquip": @(isEquip),
        @"belongTo": @(belongTo),
        @"attrs": curVals,
        @"attrBits": curBits,
        @"attrRawHex": attrRawHex,
        @"levelRawHex": XYZAdvDataHex(levelRaw),
        @"extra": targetExtraBefore,
        @"allSnapshot": snapBefore,
    };
    BOOL backedUp = XYZAdvWriteBackup(@"equipment-edit-v0113", backup);
    BOOL backupOK = backedUp && XYZAdvVerifyBackup(@"equipment-edit-v0113", backup);
    XYZTrace(@"equip backup write=%d verify=%d", backedUp, backupOK);
    if (!backupOK) {
        if (error) *error = XYZAdvError(@"写前备份失败或回读校验失败（Documents/OXBackups），已拒绝写入");
        return NO;
    }

    // Write changed attributes then Level, verifying each readback.
    NSMutableArray<NSDictionary *> *touchedAttrs = [NSMutableArray array];
    BOOL touchedLevel = NO;
    NSString *failReason = nil;
    for (NSDictionary *t in attrChanges) {
        NSString *an = t[@"name"];
        float nv = [t[@"value"] floatValue];
        NSString *rsn = nil;
        XYZTrace(@"equip write attr %@ %.7g -> %.7g", an, [t[@"old"] floatValue], (double)nv);
        // Mark touched BEFORE writing: if writeFloatMember fails (including its
        // own restore-verify failure), the outer raw-byte rollback must cover it.
        [touchedAttrs addObject:t];
        if (![XYZI2 writeFloatMember:e name:an value:nv reason:&rsn]) {
            failReason = [NSString stringWithFormat:@"写入属性 %@ 失败：%@", an, rsn ?: @"?"];
            break;
        }
        float chk = 0;
        int32_t chkB = 0;
        BOOL rd = [XYZI2 readFloatMember:e names:@[an] value:&chk used:NULL];
        memcpy(&chkB, &chk, 4);
        if (!rd || chkB != [t[@"newBits"] intValue]) {
            failReason = [NSString stringWithFormat:@"属性 %@ 写入后回读不一致", an];
            break;
        }
    }
    if (!failReason && levelChanged) {
        touchedLevel = YES;
        XYZTrace(@"equip write Level %d -> %d", level, newLevel);
        if (![XYZI2 writeIntMember:e names:@[@"Level"] value:newLevel used:NULL]) {
            failReason = @"写入等级失败";
        } else {
            int32_t chk = 0;
            if (![XYZI2 readIntMember:e names:@[@"Level"] value:&chk used:NULL] || chk != newLevel)
                failReason = @"等级写入后回读不一致";
        }
    }
    if (failReason) {
        BOOL rb = XYZAdvRestoreEquipChanges(e, touchedAttrs, touchedLevel, level, levelRaw);
        XYZTrace(@"equip edit failed: %@ rollback=%d", failReason, rb);
        if (error) {
            if (rb) {
                *error = XYZAdvError([NSString stringWithFormat:@"%@；已还原内存，未保存", failReason]);
            } else {
                XYZAdvSlotSaveUnconfirmed = YES;
                *error = XYZAdvUnconfirmedError([NSString stringWithFormat:
                    @"%@；还原不完整，请重启核对；备份 Documents/OXBackups/equipment-edit-v0113.json；%@",
                    failReason, XYZAdvSlotLockMessage()]);
            }
        }
        return NO;
    }

    // Expected state after our writes.
    NSMutableDictionary<NSString *, NSNumber *> *expectedBits = [NSMutableDictionary dictionaryWithDictionary:curBits];
    for (NSDictionary *t in attrChanges) expectedBits[t[@"name"]] = t[@"newBits"];
    int32_t expectedLevel = levelChanged ? newLevel : level;

    // Pre-save gate + identity/state verification.
    NSString *gateWhy2 = nil;
    if (!XYZAdvCheckWriteGate(&gateWhy2)) {
        BOOL rb = XYZAdvRestoreEquipChanges(e, touchedAttrs, touchedLevel, level, levelRaw);
        XYZTrace(@"equip pre-save gate failed: %@ rollback=%d", gateWhy2, rb);
        if (error) {
            if (rb) {
                *error = XYZAdvError([NSString stringWithFormat:@"保存前授权/前台失效：%@；已还原内存，未保存",
                                      gateWhy2 ?: @"?"]);
            } else {
                XYZAdvSlotSaveUnconfirmed = YES;
                *error = XYZAdvUnconfirmedError([NSString stringWithFormat:
                    @"保存前授权/前台失效：%@；还原不完整，请重启核对；%@",
                    gateWhy2 ?: @"?", XYZAdvSlotLockMessage()]);
            }
        }
        return NO;
    }
    void *listFieldNow = [XYZI2 fieldObjectNamed:@"equipmentList" on:mgr];
    BOOL idOK = (listFieldNow == list && [XYZI2 listCount:list] == count &&
                 [XYZI2 listItem:list index:(int32_t)index] == e);
    int32_t lv2 = 0, lmx2 = 0, q2 = 0, ie2 = -1, bt2 = 0, id2 = 0;
    int64_t uid2 = 0;
    BOOL intsOK = idOK && XYZAdvReadEquipInts(e, &lv2, &lmx2, &q2, &ie2, &bt2, &uid2, &id2);
    NSMutableDictionary<NSString *, NSNumber *> *nowBits = [NSMutableDictionary dictionary];
    int32_t nowFails = 0;
    XYZAdvReadEquipAttrs(e, nil, nowBits, &nowFails, NULL);
    NSDictionary<NSString *, NSString *> *nowRaw = XYZAdvEquipRawHexMap(e);
    BOOL rawSameOK = YES;
    for (NSString *an in attrNames) {
        if (curBits[an]) continue; // decoded attrs checked via bits key
        if (![nowRaw[an] isEqual:attrRawHex[an]]) { rawSameOK = NO; break; }
    }
    BOOL stateOK = intsOK && uid2 == uniqueId && id2 == itemId && q2 == quality &&
                   ie2 == isEquip && bt2 == belongTo && lmx2 == levelMax &&
                   lv2 == expectedLevel && rawSameOK &&
                   [XYZAdvAttrBitsKey(nowBits) isEqualToString:XYZAdvAttrBitsKey(expectedBits)];
    BOOL snapOK = stateOK;
    if (snapOK) {
        NSArray<NSDictionary *> *snapNow = XYZAdvEquipSnapshot(list);
        if (snapNow.count != snapBefore.count) {
            snapOK = NO;
        } else {
            for (NSUInteger i = 0; i < snapNow.count; i++) {
                if ((NSInteger)i == index) continue;
                if (![snapNow[i] isEqualToDictionary:snapBefore[i]]) { snapOK = NO; break; }
            }
        }
        if (snapOK && ![XYZAdvEquipExtraState(e) isEqualToDictionary:targetExtraBefore]) snapOK = NO;
    }
    void *eqSaveListNow = [XYZI2 fieldObjectNamed:@"EquipmentSaveList" on:saveMgr];
    int32_t eqCountNow = eqSaveListNow ? [XYZI2 listCount:eqSaveListNow] : -1;
    int eqMatchesNow = 0;
    void *eqGoodsNow = (eqCountNow > 0)
        ? XYZAdvSlotFindUniqueByUid(eqSaveListNow, uniqueId, &eqMatchesNow, NULL) : NULL;
    int32_t eqIDNow = 0, eqLvNow = 0;
    BOOL eqTargetNowOK = eqMatchesNow == 1 && eqGoodsNow &&
        [XYZI2 readIntMember:eqGoodsNow names:@[@"ID"] value:&eqIDNow used:NULL] &&
        [XYZI2 readIntMember:eqGoodsNow names:@[@"Level"] value:&eqLvNow used:NULL];
    BOOL saveStillOK = (saveMgr != NULL && eqSaveList0 != NULL && eqSaveListNow == eqSaveList0 &&
                        eqCountNow == eqGoodsCount0 && eqMatches0 == 1 && eqTargetNowOK &&
                        eqIDNow == eqGoodsID0 && eqLvNow == eqGoodsLevel0);
    BOOL preOK = stateOK && snapOK && saveStillOK;
    XYZTrace(@"equip pre-save check idOK=%d stateOK=%d snapOK=%d saveOK=%d",
             idOK, stateOK, snapOK, saveStillOK);
    if (!preOK) {
        BOOL rb = XYZAdvRestoreEquipChanges(e, touchedAttrs, touchedLevel, level, levelRaw);
        if (error) {
            if (rb) {
                *error = XYZAdvError([NSString stringWithFormat:
                    @"保存前状态校验失败（idOK=%d stateOK=%d snapOK=%d saveOK=%d）；已还原内存，未保存",
                    idOK, stateOK, snapOK, saveStillOK]);
            } else {
                XYZAdvSlotSaveUnconfirmed = YES;
                *error = XYZAdvUnconfirmedError([NSString stringWithFormat:
                    @"保存前状态校验失败（idOK=%d stateOK=%d snapOK=%d saveOK=%d）；还原不完整，请重启核对；%@",
                    idOK, stateOK, snapOK, saveStillOK, XYZAdvSlotLockMessage()]);
            }
        }
        return NO;
    }

    // Save via SaveDatas.SaveEquipmentList(List<EquipmentData>) (entry prechecked).
    void *params[1] = { list };
    void *exc = NULL;
    XYZTrace(@"equip SaveEqList begin mgr=%p class=%p list=%p count=%d",
             saveMgr, saveClass, list, count);
    [XYZI2 invokeOn:saveMgr class:saveClass method:OXAdvMthC(@"save_equip_list") argc:1 params:params exception:&exc];
    XYZTrace(@"equip SaveEqList exc=%p", exc);
    if (exc) {
        XYZAdvSlotSaveUnconfirmed = YES;
        BOOL rb = XYZAdvRestoreEquipChanges(e, touchedAttrs, touchedLevel, level, levelRaw);
        if (error) *error = XYZAdvUnconfirmedError([NSString stringWithFormat:
            @"SaveEqList 抛出异常；%@；%@",
            rb ? @"已还原内存，但存档可能已部分写入，请重启核对（勿重复操作；备份 Documents/OXBackups/equipment-edit-v0113.json）"
               : @"还原不完整，存档可能已部分写入，请重启核对（勿重复操作；备份 Documents/OXBackups/equipment-edit-v0113.json）",
            XYZAdvSlotLockMessage()]);
        return NO;
    }

    // Post-save verification: pinned list + getter list (if available) + other items unchanged.
    XYZAdvFlushLocalPlayerPrefs("equip-attr");
    void *listAfter = list;
    int32_t countAfter = [XYZI2 listCount:listAfter];
    NSMutableString *why = [NSMutableString string];
    BOOL okAfter = (listAfter != NULL && countAfter == count);
    if (!okAfter) [why appendFormat:@"count=%d(期望 %d) ", countAfter, count];
    if (okAfter) {
        void *eAfter = [XYZI2 listItem:listAfter index:(int32_t)index];
        int32_t lvA = 0, lmxA = 0, qA = 0, ieA = -1, btA = 0, idA = 0;
        int64_t uidA = 0;
        BOOL intsA = eAfter && XYZAdvReadEquipInts(eAfter, &lvA, &lmxA, &qA, &ieA, &btA, &uidA, &idA);
        NSMutableDictionary<NSString *, NSNumber *> *bitsA = [NSMutableDictionary dictionary];
        int32_t failsA = 0;
        XYZAdvReadEquipAttrs(eAfter, nil, bitsA, &failsA, NULL);
        NSDictionary<NSString *, NSString *> *afterRaw = eAfter ? XYZAdvEquipRawHexMap(eAfter) : @{};
        BOOL rawAfterOK = YES;
        for (NSString *an in attrNames) {
            if (curBits[an]) continue;
            if (![afterRaw[an] isEqual:attrRawHex[an]]) { rawAfterOK = NO; break; }
        }
        if (!intsA || eAfter != e || uidA != uniqueId || idA != itemId || lvA != expectedLevel ||
            qA != quality || lmxA != levelMax || ieA != isEquip || btA != belongTo ||
            !rawAfterOK || ![XYZAdvAttrBitsKey(bitsA) isEqualToString:XYZAdvAttrBitsKey(expectedBits)]) {
            okAfter = NO;
            [why appendFormat:@"目标字段不一致(ints=%d samePtr=%d uid=%lld id=%d lv=%d fails=%d rawOK=%d) ",
                              intsA, eAfter == e, (long long)uidA, idA, lvA, failsA, rawAfterOK];
        } else if (![XYZAdvEquipExtraState(eAfter) isEqualToDictionary:targetExtraBefore]) {
            okAfter = NO;
            [why appendString:@"目标其它字段变化 "];
        }
    }
    if (okAfter) {
        NSArray<NSDictionary *> *snapAfter = XYZAdvEquipSnapshot(listAfter);
        if (snapAfter.count != snapBefore.count) {
            okAfter = NO;
            [why appendFormat:@"快照数量 %lu != %lu ", (unsigned long)snapAfter.count, (unsigned long)snapBefore.count];
        } else {
            for (NSUInteger i = 0; i < snapAfter.count; i++) {
                if ((NSInteger)i == index) continue;
                if (![snapAfter[i] isEqualToDictionary:snapBefore[i]]) {
                    okAfter = NO;
                    [why appendFormat:@"其它装备[%lu]变化 ", (unsigned long)i];
                    break;
                }
            }
        }
    }
    // Re-fetch through get_EquipmentList/0 when available.
    if (okAfter && [XYZI2 hasMethod:XYZAdvObjectClass(mgr) name:"get_EquipmentList" argc:0]) {
        void *excG = NULL;
        XYZTrace(@"equip get_EquipmentList begin");
        void *listG = [XYZI2 invokeOn:mgr class:XYZAdvObjectClass(mgr) method:"get_EquipmentList"
                                  argc:0 params:NULL exception:&excG];
        XYZTrace(@"equip get_EquipmentList exc=%p ptr=%p", excG, listG);
        if (!excG && listG && [XYZI2 listCount:listG] >= 0) {
            int32_t cg = [XYZI2 listCount:listG];
            if (cg != countAfter) {
                okAfter = NO;
                [why appendFormat:@"getter count=%d ", cg];
            } else {
                void *gItem = NULL;
                int32_t gIdx = -1;
                for (int32_t i = 0; i < cg; i++) {
                    void *it = [XYZI2 listItem:listG index:i];
                    int64_t u = 0;
                    if (it && [XYZI2 readInt64Member:it names:@[@"UniqueId"] value:&u used:NULL] && u == uniqueId) {
                        gItem = it; gIdx = i; break;
                    }
                }
                if (!gItem || gIdx != (int32_t)index) {
                    okAfter = NO;
                    [why appendFormat:@"getter 找不到 uid=%lld(gIdx=%d) ", (long long)uniqueId, gIdx];
                } else {
                    NSMutableDictionary<NSString *, NSNumber *> *bitsG = [NSMutableDictionary dictionary];
                    int32_t failsG = 0;
                    XYZAdvReadEquipAttrs(gItem, nil, bitsG, &failsG, NULL);
                    int32_t lvG = 0, lmxG = 0, qG = 0, ieG = -1, btG = 0, idG = 0;
                    int64_t uidG = 0;
                    BOOL intsG = XYZAdvReadEquipInts(gItem, &lvG, &lmxG, &qG, &ieG, &btG, &uidG, &idG);
                    if (!intsG || lvG != expectedLevel ||
                        ![XYZAdvAttrBitsKey(bitsG) isEqualToString:XYZAdvAttrBitsKey(expectedBits)]) {
                        okAfter = NO;
                        [why appendFormat:@"getter 目标字段不一致(lv=%d fails=%d) ", lvG, failsG];
                    }
                }
            }
        }
    }
    if (!okAfter) {
        XYZAdvSlotSaveUnconfirmed = YES;
        XYZTrace(@"equip edit post-save mismatch: %@", why);
        if (error) *error = XYZAdvUnconfirmedError([NSString stringWithFormat:
            @"保存后回读不一致（%@）；可能已写入但无法确认，请重启核对，勿重复操作；备份 Documents/OXBackups/equipment-edit-v0113.json；%@",
            why, XYZAdvSlotLockMessage()]);
        return NO;
    }
    XYZTrace(@"equip edit done uid=%lld attrs=%lu level=%d->%d",
             (long long)uniqueId, (unsigned long)attrChanges.count, level, expectedLevel);
    if (error) *error = nil;
    return YES;
}

#pragma mark - M1b-0 EquipWriteProbe (read-only)

static BOOL XYZAdvProbeRelOffset(NSData *data, void *vclass, NSString *fname,
                                 size_t width, size_t *outRel) {
    if (!data || !vclass || !fname || !outRel) return NO;
    size_t off = [XYZI2 fieldOffsetNamed:fname onClass:vclass];
    if (off == (size_t)-1) return NO;
    uint32_t vs = 0;
    size_t base = [XYZI2 valueBaseOffsetForClass:vclass vsize:&vs];
    if (base == (size_t)-1 || off < base) return NO;
    size_t rel = off - base;
    if (rel + width > data.length) return NO;
    *outRel = rel;
    return YES;
}

static BOOL XYZAdvProbeReadRawInt32(NSData *data, void *vclass, NSString *fname, int32_t *out) {
    size_t rel = 0;
    if (!XYZAdvProbeRelOffset(data, vclass, fname, 4, &rel)) return NO;
    int32_t v = 0;
    memcpy(&v, (const uint8_t *)data.bytes + rel, 4);
    if (out) *out = v;
    return YES;
}

static BOOL XYZAdvProbeReadRawByte(NSData *data, void *vclass, NSString *fname, uint8_t *out) {
    size_t rel = 0;
    if (!XYZAdvProbeRelOffset(data, vclass, fname, 1, &rel)) return NO;
    if (out) *out = ((const uint8_t *)data.bytes)[rel];
    return YES;
}

static BOOL XYZAdvProbeReadRawSingle(NSData *data, void *vclass, NSString *fname, float *out) {
    NSString *tn = [XYZI2 typeNameOfFieldNamed:fname onClass:vclass];
    if (!tn || ![tn containsString:@"Single"]) return NO;
    size_t rel = 0;
    if (!XYZAdvProbeRelOffset(data, vclass, fname, 4, &rel)) return NO;
    float v = 0;
    memcpy(&v, (const uint8_t *)data.bytes + rel, 4);
    if (out) *out = v;
    return YES;
}

static NSString *XYZAdvProbeHex(NSData *data, NSUInteger maxBytes, BOOL *truncated) {
    if (!data) return @"(null)";
    NSUInteger n = MIN(data.length, maxBytes);
    if (truncated) *truncated = data.length > maxBytes;
    const uint8_t *b = (const uint8_t *)data.bytes;
    NSMutableString *s = [NSMutableString stringWithCapacity:n * 2];
    for (NSUInteger i = 0; i < n; i++) [s appendFormat:@"%02x", b[i]];
    return s;
}

static NSString *XYZAdvTrimText(NSString *s, NSUInteger max) {
    if (!s) return @"";
    if (s.length <= max) return s;
    return [[s substringToIndex:max] stringByAppendingString:@"...(trimmed)"];
}

static NSString *XYZAdvDictSummary(NSDictionary *d, NSInteger maxKeys) {
    if (!d || d.count == 0) return @"{}";
    NSArray *keys = [d.allKeys sortedArrayUsingSelector:@selector(compare:)];
    NSMutableString *s = [NSMutableString stringWithString:@"{"];
    NSInteger lim = MIN((NSInteger)keys.count, maxKeys);
    for (NSInteger i = 0; i < lim; i++) {
        if (i) [s appendString:@", "];
        [s appendFormat:@"%@:%@", keys[i], d[keys[i]]];
    }
    if ((NSInteger)keys.count > lim) [s appendFormat:@", ...(+%ld)", (long)(keys.count - lim)];
    [s appendString:@"}"];
    return s;
}

static BOOL XYZAdvProbeHasStatic(void *vclass, const char *name, int argc) {
    NSString *sig = [XYZI2 fullSignatureOfMethodNamed:name argc:argc onClass:vclass];
    return ![sig isEqualToString:@"(missing)"];
}

static BOOL XYZAdvIsFloatTypeName(NSString *tn) {
    return tn && ([tn containsString:@"Single"] || [tn containsString:@"ObscuredFloat"] ||
                  [tn containsString:@"Double"]);
}

// Pure static Int32 functions only (whitelisted inside callStaticIntStrict).
// No setters, no encoding operators, no field writes.
static NSString *XYZAdvProbeCalibrate(void *vclass, NSData *data, BOOL decodeOK, float fv) {
    if (!vclass || !data) return @"calib=no-data";
    int32_t bits = 0;
    if (decodeOK) memcpy(&bits, &fv, sizeof(bits));

    int32_t hid = 0, keyF = 0, mask = 0, kint = 0, sum = 0, hone = 0, mir = 0, fakeBits = 0;
    BOOL hasHid = XYZAdvProbeReadRawInt32(data, vclass, @"hiddenValue", &hid);
    BOOL hasKey = XYZAdvProbeReadRawInt32(data, vclass, @"currentCryptoKey", &keyF);
    BOOL hasMask = XYZAdvProbeReadRawInt32(data, vclass, @"keyMask", &mask);
    BOOL hasKint = XYZAdvProbeReadRawInt32(data, vclass, @"keyIntegrity", &kint);
    BOOL hasSum = XYZAdvProbeReadRawInt32(data, vclass, @"valueChecksum", &sum);
    BOOL hasHone = XYZAdvProbeReadRawInt32(data, vclass, @"honeypot", &hone);
    BOOL hasMir = XYZAdvProbeReadRawInt32(data, vclass, @"mirrorChecksum", &mir);
    float fakeF = 0;
    BOOL hasFake = NO;
    if (XYZAdvProbeReadRawSingle(data, vclass, @"fakeValue", &fakeF)) {
        memcpy(&fakeBits, &fakeF, 4);
        hasFake = YES;
    } else if (XYZAdvProbeReadRawInt32(data, vclass, @"fakeValue", &fakeBits)) {
        hasFake = YES;
    }
    uint8_t flagsB = 0, accB = 0;
    BOOL hasFlags = XYZAdvProbeReadRawByte(data, vclass, @"flags", &flagsB);
    BOOL hasAcc = XYZAdvProbeReadRawByte(data, vclass, @"accessCounter", &accB);

    if (!decodeOK) return @"calib=skipped(decode fail)";

    BOOL hardened = hasHid && hasKey && hasMask && hasKint && hasSum && hasHone && hasMir;
    if (!hardened) {
        if (hasHid && hasKey) {
            int xorOk = ((hid ^ keyF) == bits);
            int plainOk = (hid == bits);
            return [NSString stringWithFormat:
                    @"layout=simple bits=%d hid=%d key=%d xor=%d plain=%d fakeBits=%d",
                    bits, hid, keyF, xorOk, plainOk, hasFake ? fakeBits : 0];
        }
        return [NSString stringWithFormat:
                @"layout=unknown hid=%d key=%d mask=%d kint=%d sum=%d hon=%d mir=%d",
                hasHid, hasKey, hasMask, hasKint, hasSum, hasHone, hasMir];
    }

    BOOL fDec = XYZAdvProbeHasStatic(vclass, "Decrypt", 2);
    BOOL fEnc = XYZAdvProbeHasStatic(vclass, "Encrypt", 2);
    BOOL fKi = XYZAdvProbeHasStatic(vclass, "ComputeKeyIntegrity", 2);
    BOOL fSum = XYZAdvProbeHasStatic(vclass, "ComputeValueChecksum", 3);
    BOOL fHon = XYZAdvProbeHasStatic(vclass, "ComputeHoneypot", 3);
    BOOL fMv = XYZAdvProbeHasStatic(vclass, "ComputeMirrorValue", 3);
    BOOL fMc = XYZAdvProbeHasStatic(vclass, "ComputeMirrorChecksum", 3);
    BOOL fMask = XYZAdvProbeHasStatic(vclass, "MaskCryptoKey", 2);
    BOOL fUnmask = XYZAdvProbeHasStatic(vclass, "UnmaskCryptoKey", 2);
    if (!fDec && !fKi) {
        return [NSString stringWithFormat:
                @"layout=hardened fields=1 staticFns=0 bits=%d hid=%d key=%d mask=%d kint=%d sum=%d hon=%d mir=%d",
                bits, hid, keyF, mask, kint, sum, hone, mir];
    }

    NSMutableArray<NSNumber *> *cands = [NSMutableArray array];
    int32_t t = 0;
    NSString *rsn = nil;
    if (fUnmask) {
        if ([XYZI2 callStaticIntStrict:vclass name:"UnmaskCryptoKey" argc:2 a:keyF b:hid c:0 out:&t reason:&rsn]) {
            if (![cands containsObject:@(t)]) [cands addObject:@(t)];
        }
        if ([XYZI2 callStaticIntStrict:vclass name:"UnmaskCryptoKey" argc:2 a:keyF b:mask c:0 out:&t reason:&rsn]) {
            if (![cands containsObject:@(t)]) [cands addObject:@(t)];
        }
    }
    if (![cands containsObject:@(keyF)]) [cands addObject:@(keyF)];

    NSMutableString *cl = [NSMutableString string];
    int32_t key = 0;
    BOOL gotKey = NO;
    for (NSNumber *cn in cands) {
        int32_t ck = cn.intValue, decVal = 0, decRevVal = 0, kiVal = 0;
        BOOL okDec = NO, okDecRev = NO, okKi = NO;
        if (fDec) {
            if ([XYZI2 callStaticIntStrict:vclass name:"Decrypt" argc:2 a:hid b:ck c:0 out:&decVal reason:&rsn])
                okDec = (decVal == bits);
            if ([XYZI2 callStaticIntStrict:vclass name:"Decrypt" argc:2 a:ck b:hid c:0 out:&decRevVal reason:&rsn])
                okDecRev = (decRevVal == bits);
        }
        if (fKi) {
            if ([XYZI2 callStaticIntStrict:vclass name:"ComputeKeyIntegrity" argc:2 a:ck b:hid c:0 out:&kiVal reason:&rsn])
                okKi = (kiVal == kint);
        }
        [cl appendFormat:@"%@[%d dec=%d rev=%d ki=%d]", cl.length ? @" " : @"",
                          ck, okDec, okDecRev, okKi];
        if (!gotKey && ((fDec ? (okDec || okDecRev) : YES) && (fKi ? okKi : YES))) {
            key = ck;
            gotKey = YES;
        }
    }
    if (!gotKey) {
        return [NSString stringWithFormat:
                @"layout=hardened key=none cands=%@ bits=%d hid=%d keyF=%d mask=%d kint=%d",
                cl, bits, hid, keyF, mask, kint];
    }

    int32_t encV = 0, encRevV = 0, sumV = 0, honV = 0, mvV = 0, mcV = 0, mkV = 0, efV = 0, st2V = 0, st3V = 0;
    BOOL okEnc = NO, okEncRev = NO, okSum = NO, okHon = NO, okMv = NO, okMc = NO, okMask = NO, okEf = NO;
    BOOL okSt2 = NO, okSt3 = NO;
    if (fEnc) {
        if ([XYZI2 callStaticIntStrict:vclass name:"Encrypt" argc:2 a:bits b:key c:0 out:&encV reason:&rsn])
            okEnc = (encV == hid);
        if ([XYZI2 callStaticIntStrict:vclass name:"Encrypt" argc:2 a:key b:bits c:0 out:&encRevV reason:&rsn])
            okEncRev = (encRevV == hid);
    }
    if (fSum &&
        [XYZI2 callStaticIntStrict:vclass name:"ComputeValueChecksum" argc:3 a:bits b:key c:hid out:&sumV reason:&rsn])
        okSum = (sumV == sum);
    if (fHon &&
        [XYZI2 callStaticIntStrict:vclass name:"ComputeHoneypot" argc:3 a:bits b:key c:hid out:&honV reason:&rsn])
        okHon = (honV == hone);
    if (fMv &&
        [XYZI2 callStaticIntStrict:vclass name:"ComputeMirrorValue" argc:3 a:bits b:key c:hid out:&mvV reason:&rsn]) {
        okMv = YES;
        if (fMc &&
            [XYZI2 callStaticIntStrict:vclass name:"ComputeMirrorChecksum" argc:3 a:mvV b:key c:hid out:&mcV reason:&rsn])
            okMc = (mcV == mir);
    }
    if (fMask &&
        [XYZI2 callStaticIntStrict:vclass name:"MaskCryptoKey" argc:2 a:key b:mask c:0 out:&mkV reason:&rsn])
        okMask = (mkV == keyF);

    BOOL fEf = XYZAdvProbeHasStatic(vclass, "EncodeFakeValue", 3);
    int32_t efOut = 0;
    if (fEf &&
        [XYZI2 callStaticIntStrict:vclass name:"EncodeFakeValue" argc:3 a:bits b:key c:hid out:&efOut reason:&rsn]) {
        efV = efOut;
        okEf = hasFake && (efOut == fakeBits);
    }
    if (XYZAdvProbeHasStatic(vclass, "ComputeStorageMask", 2) &&
        [XYZI2 callStaticIntStrict:vclass name:"ComputeStorageMask" argc:2 a:key b:mask c:0 out:&st2V reason:&rsn])
        okSt2 = YES;
    if (XYZAdvProbeHasStatic(vclass, "ComputeStorageMask", 3) &&
        [XYZI2 callStaticIntStrict:vclass name:"ComputeStorageMask" argc:3 a:bits b:key c:hid out:&st3V reason:&rsn])
        okSt3 = YES;

    int xorOk = ((bits ^ key) == hid);
    return [NSString stringWithFormat:
            @"layout=hardened key=%d cands=%@ bits=%d flags=%d acc=%d | enc=%d encRev=%d xor=%d sum=%d hon=%d mv=%d mc=%d mk=%d ef=%d(%d) call2=%d(%d) call3=%d(%d)",
            key, cl, bits, hasFlags ? (int)flagsB : -1, hasAcc ? (int)accB : -1,
            okEnc, okEncRev, xorOk, okSum, okHon, okMv, okMc, okMask,
            okEf, efV, okSt2, st2V, okSt3, st3V];
}

static NSDictionary *XYZAdvProbeSnapshot(void *list, NSArray<NSString *> *attrs) {
    NSMutableDictionary *snap = [NSMutableDictionary dictionary];
    if (!list) return snap;
    int32_t count = [XYZI2 listCount:list];
    int32_t lim = MIN(count, 8);
    for (int32_t i = 0; i < lim; i++) {
        void *e = [XYZI2 listItem:list index:i];
        if (!e) continue;
        for (NSString *an in attrs) {
            void *boxed = [XYZI2 fieldObjectNamed:an on:e];
            NSData *d = boxed ? [XYZI2 rawValueDataOfBoxed:boxed] : nil;
            if (d) snap[[NSString stringWithFormat:@"%d_%@", i, an]] = d;
        }
        for (NSString *fn in @[@"Level", @"LevelMax", @"Quality", @"isEquip", @"belongTo"]) {
            int32_t v = 0;
            if ([XYZI2 readIntMember:e names:@[fn] value:&v used:NULL])
                snap[[NSString stringWithFormat:@"%d_int_%@", i, fn]] = @(v);
        }
    }
    return snap;
}

static NSInteger XYZAdvProbeSnapshotDiff(NSDictionary *a, NSDictionary *b) {
    NSInteger diff = 0;
    NSMutableSet *keys = [NSMutableSet setWithArray:a.allKeys];
    [keys addObjectsFromArray:b.allKeys];
    for (NSString *k in keys) {
        id va = a[k], vb = b[k];
        if (!va || !vb) { diff++; continue; }
        if ([va isKindOfClass:[NSData class]]) {
            if (![vb isKindOfClass:[NSData class]] || ![(NSData *)va isEqualToData:(NSData *)vb]) diff++;
        } else if (![va isEqual:vb]) {
            diff++;
        }
    }
    return diff;
}

static void XYZAdvAppendEquipWriteProbe(NSMutableString *out, void *eqMgr, void *eqList,
                                        void *roleMgr, void *roleList) {
    NSArray<NSString *> *baseAttrs = XYZAdvEquipAttrNames();
    NSArray<NSString *> *incAttrs = XYZAdvEquipIncNames();
    NSMutableArray<NSString *> *allAttrs = [NSMutableArray arrayWithArray:baseAttrs];
    [allAttrs addObjectsFromArray:incAttrs];
    int32_t count = [XYZI2 listCount:eqList];
    [out appendFormat:@"manager=%p class=%@ list=%p count=%d\n",
                      eqMgr, [XYZI2 classNameOf:eqMgr], eqList, count];
    if (!eqMgr || count <= 0) {
        [out appendString:@"(no equipment list; probe skipped)\n"];
        return;
    }
    if (count > 2048) count = 2048;

    // Pick up to 2 samples: prefer unequipped (isEquip == 0).
    NSMutableArray<NSNumber *> *samples = [NSMutableArray array];
    for (int32_t i = 0; i < count && samples.count < 2; i++) {
        void *e = [XYZI2 listItem:eqList index:i];
        int32_t ie = -1;
        if (e && [XYZI2 readIntMember:e names:@[@"isEquip"] value:&ie used:NULL] && ie == 0)
            [samples addObject:@(i)];
    }
    for (int32_t i = 0; i < count && samples.count < 2; i++) {
        if (![samples containsObject:@(i)]) [samples addObject:@(i)];
    }
    [out appendFormat:@"samples(prefer unequipped)=%@\n", samples];

    NSDictionary *snapBefore = XYZAdvProbeSnapshot(eqList, allAttrs);

    void *e0 = [XYZI2 listItem:eqList index:samples.firstObject.intValue];
    void *eqObjClass = XYZAdvObjectClass(e0);
    if (!e0) {
        [out appendString:@"(sample0 missing; probe skipped)\n"];
        return;
    }

    // ---- 7.1 exact attribute types --------------------------------------
    XYZTraceC("diag: equipwrite item1 begin");
    [out appendString:@"\n-- 7.1 exact attr types --\n"];
    NSMutableArray<NSString *> *typeSigs = [NSMutableArray array];
    for (NSString *an in allAttrs) {
        NSString *declared = [XYZI2 typeNameOfMemberNamed:an on:e0];
        void *fieldClass = eqObjClass ? [XYZI2 classOfFieldNamed:eqObjClass name:an.UTF8String] : NULL;
        void *boxed = [XYZI2 fieldObjectNamed:an on:e0];
        void *boxClass = boxed ? XYZAdvObjectClass(boxed) : NULL;
        uint32_t vs = boxClass ? [XYZI2 valueSizeOfClass:boxClass] : 0;
        NSString *getterName = [@"get_" stringByAppendingString:an];
        BOOL hasGetter = eqObjClass && [XYZI2 hasMethod:eqObjClass name:getterName.UTF8String argc:0];
        NSString *sig = [NSString stringWithFormat:
            @"declared=%@ fieldClass=%@ boxClass=%@ qual=%@ image=%@ vsize=%u getter=%d",
            declared ?: @"(no field)", [XYZI2 qualifiedClassNameOfClass:fieldClass],
            boxClass ? [XYZI2 qualifiedClassNameOfClass:boxClass] : @"(no boxed)",
            boxClass ? [XYZI2 qualifiedClassNameOfClass:boxClass] : @"(none)",
            boxClass ? [XYZI2 imageNameOfClass:boxClass] : @"(none)", vs, hasGetter];
        if (![typeSigs containsObject:sig]) [typeSigs addObject:sig];
    }
    for (NSString *s in typeSigs) [out appendFormat:@"typeSig: %@\n", s];
    [out appendFormat:@"distinctTypeSigs=%lu attrs=%lu\n",
                      (unsigned long)typeSigs.count, (unsigned long)allAttrs.count];
    // Per-attr source summary (field/getter/setter) once for sample 0,
    // including Level/LevelMax/Quality.
    NSMutableArray<NSString *> *srcNames = [NSMutableArray arrayWithArray:allAttrs];
    [srcNames addObjectsFromArray:@[@"Level", @"LevelMax", @"Quality"]];
    for (NSString *an in srcNames) {
        void *boxed = [XYZI2 fieldObjectNamed:an on:e0];
        NSString *getterName = [@"get_" stringByAppendingString:an];
        NSString *setterName = [@"set_" stringByAppendingString:an];
        BOOL hasGetter = eqObjClass && [XYZI2 hasMethod:eqObjClass name:getterName.UTF8String argc:0];
        BOOL hasSetter = eqObjClass && [XYZI2 hasMethod:eqObjClass name:setterName.UTF8String argc:1];
        NSMutableString *extra = [NSMutableString string];
        if (hasGetter) [extra appendFormat:@" getter=%@",
                        [XYZI2 fullSignatureOfMethodNamed:getterName.UTF8String argc:0 onClass:eqObjClass]];
        if (hasSetter) [extra appendFormat:@" setter=%@",
                        [XYZI2 fullSignatureOfMethodNamed:setterName.UTF8String argc:1 onClass:eqObjClass]];
        [out appendFormat:@"  src %@: type=%@ field=%d g=%d s=%d%@\n", an,
                          [XYZI2 typeNameOfMemberNamed:an on:e0] ?: @"(no field)",
                          boxed != NULL, hasGetter, hasSetter, extra];
    }
    XYZTraceC("diag: equipwrite item1 done");

    // ---- 7.2 layout of the attribute value type -------------------------
    XYZTraceC("diag: equipwrite item2 begin");
    [out appendString:@"\n-- 7.2 value layout --\n"];
    void *vclass = NULL;
    {
        for (NSString *an in allAttrs) {
            void *boxed = [XYZI2 fieldObjectNamed:an on:e0];
            if (boxed) { vclass = XYZAdvObjectClass(boxed); break; }
        }
    }
    if (vclass) {
        [out appendString:[XYZI2 layoutSummaryOfClass:vclass]];
        void *boxed = [XYZI2 fieldObjectNamed:allAttrs.firstObject on:e0];
        if (!boxed) boxed = [XYZI2 fieldObjectNamed:baseAttrs[1] on:e0];
        if (boxed) {
            NSData *d = [XYZI2 rawValueDataOfBoxed:boxed];
            BOOL tr = NO;
            NSString *hex = XYZAdvProbeHex(d, 128, &tr);
            [out appendFormat:@"sample0 raw hex (%lu bytes%@): %@\n", (unsigned long)d.length,
                              tr ? @",trunc" : @"", hex];
            for (NSString *line in [XYZI2 rawFieldsDecodedOfBoxed:boxed])
                [out appendFormat:@"  decoded: %@\n", line];
        }
    } else {
        [out appendString:@"(no boxed attribute value; layout unavailable)\n"];
    }
    XYZTraceC("diag: equipwrite item2 done");

    // ---- 7.3 overload table ---------------------------------------------
    XYZTraceC("diag: equipwrite item3 begin");
    [out appendString:@"\n-- 7.3 value-type overloads (metadata only) --\n"];
    if (vclass) {
        const char *names[] = {
            "op_Implicit", "op_Explicit", ".ctor", "Decrypt", "Encrypt",
            "MaskCryptoKey", "UnmaskCryptoKey", "ComputeKeyIntegrity",
            "ComputeValueChecksum", "ComputeHoneypot", "ComputeMirrorValue",
            "ComputeMirrorChecksum", "ComputeStorageMask", "EncodeFakeValue",
            "ValidateInternalState", "HandleTamper", "RefreshIntegrity", NULL
        };
        for (int i = 0; names[i]; i++) {
            NSArray<NSString *> *sigs = [XYZI2 signaturesOfOverloadsNamed:names[i] onClass:vclass];
            if (sigs.count == 0) {
                [out appendFormat:@"  %s: (none)\n", names[i]];
            } else {
                for (NSString *s in sigs) [out appendFormat:@"  %@\n", s];
            }
        }
    } else {
        [out appendString:@"(no value class)\n"];
    }
    XYZTraceC("diag: equipwrite item3 done");

    // ---- 7.4 per-sample attribute values + calibration ------------------
    XYZTraceC("diag: equipwrite item4 begin");
    [out appendString:@"\n-- 7.4 attrs + calibration --\n"];
    for (NSNumber *si in samples) {
        int32_t idx = si.intValue;
        void *e = [XYZI2 listItem:eqList index:idx];
        if (!e) continue;
        // Full calibration only for representative fields (HP + first non-zero
        // base other than HP + first non-zero Inc). The remaining fields are
        // decoded to prove the same readable layout without hundreds of calls.
        NSMutableSet<NSString *> *reps = [NSMutableSet setWithObject:@"HP"];
        for (NSString *an in baseAttrs) {
            if ([reps containsObject:an]) continue;
            float v = 0;
            if ([XYZI2 readFloatMember:e names:@[an] value:&v used:NULL] &&
                isfinite(v) && v != 0.0f) {
                [reps addObject:an];
                break;
            }
        }
        for (NSString *an in incAttrs) {
            float v = 0;
            if ([XYZI2 readFloatMember:e names:@[an] value:&v used:NULL] &&
                isfinite(v) && v != 0.0f) {
                [reps addObject:an];
                break;
            }
        }
        [out appendFormat:@"sample[%d] ptr=%p repFields=%@\n", idx, e,
                          [[reps allObjects] sortedArrayUsingSelector:@selector(compare:)]];
        int nonZero = 0;
        for (NSString *an in allAttrs) {
            NSString *used = nil;
            float fv = 0;
            BOOL decOK = [XYZI2 readFloatMember:e names:@[an] value:&fv used:&used];
            if (decOK && isfinite(fv) && fv != 0.0f) nonZero++;
            NSString *typeN = [XYZI2 typeNameOfMemberNamed:an on:e] ?: @"(no field)";
            if (![reps containsObject:an]) {
                [out appendFormat:@"  %@: dec=%d val=%@ src=%@ type=%@ [compact]\n", an, decOK,
                                  decOK ? [NSString stringWithFormat:@"%.7g", fv] : @"?",
                                  used ?: @"(fail)", typeN];
                continue;
            }
            void *boxed = [XYZI2 fieldObjectNamed:an on:e];
            void *bc = boxed ? XYZAdvObjectClass(boxed) : NULL;
            NSData *d = boxed ? [XYZI2 rawValueDataOfBoxed:boxed] : nil;
            BOOL tr = NO;
            NSString *hex = d ? XYZAdvProbeHex(d, 32, &tr) : @"(no field)";
            NSString *calib = @"calib=skip(no field)";
            if (d && bc) calib = XYZAdvProbeCalibrate(bc, d, decOK, fv);
            [out appendFormat:@"  %@: dec=%d val=%@ src=%@ type=%@ hex=%lu%s:%@ | %@\n",
                              an, decOK,
                              decOK ? [NSString stringWithFormat:@"%.7g", fv] : @"?",
                              used ?: @"(fail)", typeN,
                              (unsigned long)(d ? d.length : 0), tr ? "!" : "", hex, calib];
        }
        [out appendFormat:@"  nonZeroFields=%d%s\n", nonZero,
                          nonZero == 0 ? " (all zero; calibration limited)" : ""];
    }
    XYZTraceC("diag: equipwrite item4 done");

    // ---- 7.5 EquipmentData methods / setters ----------------------------
    XYZTraceC("diag: equipwrite item5 begin");
    [out appendString:@"\n-- 7.5 EquipmentData methods --\n"];
    if (eqObjClass) {
        [out appendFormat:@"EquipmentData class=%@ (%@) fields:\n%@",
                          [XYZI2 qualifiedClassNameOfClass:eqObjClass],
                          [XYZI2 imageNameOfClass:eqObjClass],
                          XYZAdvTrimText([XYZI2 fieldsSummary:eqObjClass], 800)];
        NSInteger total = 0;
        NSArray<NSString *> *setters = [XYZI2 signaturesOfMethodsOnClass:eqObjClass
                                                                containing:@"set_" limit:12 total:&total];
        [out appendFormat:@"methods containing set_ (shown=%lu total=%ld):\n",
                          (unsigned long)setters.count, (long)total];
        for (NSString *s in setters) [out appendFormat:@"  %@\n", s];
        for (NSString *frag in @[@"Power", @"Attr", @"Calc", @"Refresh", @"Recalc", @"Level", @"Quality"]) {
            NSInteger t2 = 0;
            NSArray<NSString *> *ms = [XYZI2 signaturesOfMethodsOnClass:eqObjClass
                                                               containing:frag limit:5 total:&t2];
            [out appendFormat:@"methods containing %@ (shown=%lu total=%ld):\n",
                              frag, (unsigned long)ms.count, (long)t2];
            for (NSString *s in ms) [out appendFormat:@"  %@\n", s];
        }
    }
    void *eqMgrClass = XYZAdvObjectClass(eqMgr);
    const char *mgrSigs[][2] = {
        { "EquipmentLevleUp", "4" }, { OXAdvMthC(@"equip_lvl_one_key"), "1" },
        { "SetEquipNewAttribute", "2" }, { "SetRandomAttr", "3" },
        { "RemouldAttribute", "3" }, { OXAdvMthC(@"save_all_equip_roles"), "0" },
        { "SaveAllEquipInCache", "0" }, { "getRoleEquipmentList", "1" },
    };
    for (int i = 0; i < 8; i++) {
        int argc = mgrSigs[i][1][0] - '0';
        NSString *sig = [XYZI2 fullSignatureOfMethodNamed:mgrSigs[i][0] argc:argc onClass:eqMgrClass];
        [out appendFormat:@"manager %s/%d: %@\n", mgrSigs[i][0], argc, sig];
        if (![sig isEqualToString:@"(missing)"]) {
            for (NSString *s in [XYZI2 signaturesOfOverloadsNamed:mgrSigs[i][0] onClass:eqMgrClass])
                [out appendFormat:@"    overload: %@\n", s];
        }
    }
    for (NSString *frag in @[@"Power", @"Attr", @"Calc", @"Refresh", @"Recalc"]) {
        NSInteger t3 = 0;
        NSArray<NSString *> *ms3 = [XYZI2 signaturesOfMethodsOnClass:eqMgrClass
                                                            containing:frag limit:4 total:&t3];
        [out appendFormat:@"manager methods containing %@ (shown=%lu total=%ld):\n",
                          frag, (unsigned long)ms3.count, (long)t3];
        for (NSString *s in ms3) [out appendFormat:@"  %@\n", s];
    }
    XYZTraceC("diag: equipwrite item5 done");

    // ---- 7.6 config: get_equipmentReset ---------------------------------
    XYZTraceC("diag: equipwrite item6 begin");
    [out appendString:@"\n-- 7.6 DataManager.get_equipmentReset --\n"];
    void *dmClass = OXAdvCls(@"data_mgr");
    BOOL dmStatic = [XYZI2 methodIsStatic:dmClass name:"get_equipmentReset" argc:0];
    NSString *dmSig = [XYZI2 fullSignatureOfMethodNamed:"get_equipmentReset" argc:0 onClass:dmClass];
    [out appendFormat:@"DataManager=%p static=%d sig=%@\n", dmClass, dmStatic, dmSig];
    void *resetList = NULL;
    void *resetObj = NULL;
    void *resetClass = NULL;
    BOOL resetIsStatic = NO;
    if (dmClass && ![dmSig isEqualToString:@"(missing)"]) {
        if (dmStatic) {
            void *exc = NULL;
            resetClass = dmClass;
            resetIsStatic = YES;
            XYZTraceC("probe: call DataManager.get_equipmentReset static");
            resetList = [XYZI2 invokeOn:NULL class:dmClass method:"get_equipmentReset" argc:0 params:NULL exception:&exc];
            XYZTraceC("probe: ret get_equipmentReset exc=%d ptr=%p", exc ? 1 : 0, resetList);
            [out appendFormat:@"resolve=static exc=%d\n", exc ? 1 : 0];
        } else {
            void *dm = OXAdvMgr(@"data", @"data_mgr");
            if (!dm) dm = [XYZI2 staticMemberOfClass:dmClass names:@[@"Instance", @"instance", @"Self", @"_instance"] used:NULL];
            [out appendFormat:@"resolve=holder/staticField obj=%p class=%@\n", dm, [XYZI2 classNameOf:dm]];
            if (dm) {
                void *dk = XYZAdvObjectClass(dm);
                if ([XYZI2 hasMethod:dk name:"get_equipmentReset" argc:0]) {
                    void *exc = NULL;
                    resetObj = dm;
                    resetClass = dk;
                    XYZTraceC("probe: call DataManager.get_equipmentReset instance");
                    resetList = [XYZI2 invokeOn:dm class:dk method:"get_equipmentReset" argc:0 params:NULL exception:&exc];
                    XYZTraceC("probe: ret get_equipmentReset exc=%d ptr=%p", exc ? 1 : 0, resetList);
                    [out appendFormat:@"  invoke exc=%d\n", exc ? 1 : 0];
                } else {
                    [out appendString:@"  instance class has no get_equipmentReset/0\n"];
                }
            }
        }
    }
    int32_t resetCount = resetList ? [XYZI2 listCount:resetList] : -1;
    [out appendFormat:@"resetList=%p class=%@ count=%d\n",
                      resetList, [XYZI2 classNameOf:resetList], resetCount];
    if (resetList && resetClass) {
        void *exc2 = NULL;
        void *reset2 = [XYZI2 invokeOn:(resetIsStatic ? NULL : resetObj) class:resetClass
                                 method:"get_equipmentReset" argc:0 params:NULL exception:&exc2];
        [out appendFormat:@"secondCall ptr=%p same=%d count=%d exc=%d\n",
                          reset2, reset2 == resetList, reset2 ? [XYZI2 listCount:reset2] : -1,
                          exc2 ? 1 : 0];
    }
    if (resetCount > 0) {
        if (resetCount > 4096) resetCount = 4096;
        NSMutableDictionary<NSString *, NSNumber *> *attrFreq = [NSMutableDictionary dictionary];
        NSMutableSet *ids = [NSMutableSet set];
        int dupIds = 0;
        NSMutableDictionary *typeFreq = [NSMutableDictionary dictionary];
        NSMutableDictionary *colorFreq = [NSMutableDictionary dictionary];
        NSMutableDictionary *probFreq = [NSMutableDictionary dictionary];
        NSMutableDictionary *valueFreq = [NSMutableDictionary dictionary];
        NSMutableSet *probTypes = [NSMutableSet set];
        NSMutableSet *valueTypes = [NSMutableSet set];
        for (int32_t i = 0; i < resetCount; i++) {
            void *it = [XYZI2 listItem:resetList index:i];
            if (!it) continue;
            NSString *attrName = nil;
            if ([XYZI2 readStringMember:it names:@[@"Attribute"] value:&attrName used:NULL] && attrName)
                attrFreq[attrName] = @([attrFreq[attrName] integerValue] + 1);
            int32_t rid = 0;
            if ([XYZI2 readIntMember:it names:@[@"ID"] value:&rid used:NULL]) {
                NSNumber *k = @(rid);
                if ([ids containsObject:k]) dupIds++; else [ids addObject:k];
            }
            int32_t tv = 0, cv = 0;
            if ([XYZI2 readIntMember:it names:@[@"Type"] value:&tv used:NULL])
                typeFreq[@(tv)] = @([typeFreq[@(tv)] integerValue] + 1);
            if ([XYZI2 readIntMember:it names:@[@"Color"] value:&cv used:NULL])
                colorFreq[@(cv)] = @([colorFreq[@(cv)] integerValue] + 1);
            // Dispatch by declared type: plain Single/ObscuredFloat must not go
            // through readIntMember (which truncates Single to int).
            NSString *pType = [XYZI2 typeNameOfMemberNamed:@"Probability" on:it] ?: @"?";
            [probTypes addObject:pType];
            if (XYZAdvIsFloatTypeName(pType)) {
                float pf = 0;
                if ([XYZI2 readFloatMember:it names:@[@"Probability"] value:&pf used:NULL]) {
                    NSString *k = [NSString stringWithFormat:@"%.4g", pf];
                    probFreq[k] = @([probFreq[k] integerValue] + 1);
                }
            } else {
                int32_t pv = 0;
                if ([XYZI2 readIntMember:it names:@[@"Probability"] value:&pv used:NULL])
                    probFreq[@(pv)] = @([probFreq[@(pv)] integerValue] + 1);
            }
            NSString *vType = [XYZI2 typeNameOfMemberNamed:@"Value" on:it] ?: @"?";
            [valueTypes addObject:vType];
            if (XYZAdvIsFloatTypeName(vType)) {
                float vf = 0;
                if ([XYZI2 readFloatMember:it names:@[@"Value"] value:&vf used:NULL]) {
                    NSString *k = [NSString stringWithFormat:@"%.4g", vf];
                    valueFreq[k] = @([valueFreq[k] integerValue] + 1);
                }
            } else {
                int32_t vv = 0;
                if ([XYZI2 readIntMember:it names:@[@"Value"] value:&vv used:NULL])
                    valueFreq[@(vv)] = @([valueFreq[@(vv)] integerValue] + 1);
            }
        }
        [out appendFormat:@"distinctAttributes=%lu dupIDs=%d probType=%@ valueType=%@\n",
                          (unsigned long)attrFreq.count, dupIds, probTypes, valueTypes];
        NSArray *sortedKeys = [attrFreq.allKeys sortedArrayUsingSelector:@selector(compare:)];
        NSInteger lim = MIN((NSInteger)sortedKeys.count, 40);
        for (NSInteger i = 0; i < lim; i++) {
            NSString *k = sortedKeys[i];
            [out appendFormat:@"  attr[%@]=%@%@", k, attrFreq[k], (i + 1 < lim) ? @" " : @"\n"];
        }
        if ((NSInteger)sortedKeys.count > lim)
            [out appendFormat:@"  ...(%lu more)\n", (unsigned long)(sortedKeys.count - lim)];
        [out appendFormat:@"types=%@\ncolors=%@\nprobability=%@\nvalue=%@\n",
                          XYZAdvDictSummary(typeFreq, 20), XYZAdvDictSummary(colorFreq, 20),
                          XYZAdvDictSummary(probFreq, 20), XYZAdvDictSummary(valueFreq, 20)];
        void *first = [XYZI2 listItem:resetList index:0];
        if (first) {
            [out appendFormat:@"first entry fields:\n%@", [XYZI2 fieldsSummary:XYZAdvObjectClass(first)]];
            for (int32_t i = 0; i < resetCount && i < 5; i++) {
                void *it = [XYZI2 listItem:resetList index:i];
                [out appendFormat:@"  entry[%d] %@\n", i,
                                  [XYZI2 valuesSummaryFor:it class:XYZAdvObjectClass(it)]];
            }
        }
    }
    XYZTraceC("diag: equipwrite item6 done");

    // ---- 7.7 SaveDatas / holder -----------------------------------------
    XYZTraceC("diag: equipwrite item7 begin");
    [out appendString:@"\n-- 7.7 SaveDatas --\n"];
    void *saveMgr = OXAdvMgr(@"save_alt", @"save_datas");
    [out appendFormat:@"holder get_SaveDataMgr=%p class=%@\n", saveMgr, [XYZI2 classNameOf:saveMgr]];
    void *sdClass = OXAdvCls(@"save_datas");
    [out appendFormat:@"SaveDatas class=%p (%@) SaveEqList/1 static=%d sig=%@\n",
                      sdClass, [XYZI2 qualifiedClassNameOfClass:sdClass],
                      [XYZI2 methodIsStatic:sdClass name:OXAdvMthC(@"save_equip_list") argc:1],
                      [XYZI2 fullSignatureOfMethodNamed:OXAdvMthC(@"save_equip_list") argc:1 onClass:sdClass]];
    if (sdClass) {
        for (NSString *s in [XYZI2 signaturesOfOverloadsNamed:OXAdvMthC(@"save_equip_list") onClass:sdClass])
            [out appendFormat:@"  overload: %@\n", s];
        NSInteger total = 0;
        NSArray<NSString *> *ms = [XYZI2 signaturesOfMethodsOnClass:sdClass containing:@"Equip" limit:8 total:&total];
        [out appendFormat:@"SaveDatas methods containing Equip (shown=%lu total=%ld):\n",
                          (unsigned long)ms.count, (long)total];
        for (NSString *s in ms) [out appendFormat:@"  %@\n", s];
        for (NSString *frag in @[@"Save", @"Cache", @"All"]) {
            NSInteger t2 = 0;
            NSArray<NSString *> *ms2 = [XYZI2 signaturesOfMethodsOnClass:sdClass containing:frag limit:4 total:&t2];
            [out appendFormat:@"SaveDatas methods containing %@ (shown=%lu total=%ld):\n",
                              frag, (unsigned long)ms2.count, (long)t2];
            for (NSString *s in ms2) [out appendFormat:@"  %@\n", s];
        }
    }
    if (saveMgr) {
        void *smc = XYZAdvObjectClass(saveMgr);
        [out appendFormat:@"saveMgr class=%@ fields:\n%@",
                          [XYZI2 qualifiedClassNameOfClass:smc],
                          XYZAdvTrimText([XYZI2 fieldsSummary:smc], 600)];
        [out appendFormat:@"saveMgr.SaveEqList/1: %@\n",
                          [XYZI2 fullSignatureOfMethodNamed:OXAdvMthC(@"save_equip_list") argc:1 onClass:smc]];
    }
    XYZTraceC("diag: equipwrite item7 done");

    // ---- 7.8 eligibility + role cross-check -----------------------------
    XYZTraceC("diag: equipwrite item8 begin");
    [out appendString:@"\n-- 7.8 eligibility / roles --\n"];
    [out appendFormat:@"equipment total=%d (iterated=%d%@)\n",
                      [XYZI2 listCount:eqList], count, [XYZI2 listCount:eqList] > 20 ? @", shown<=20" : @""];
    NSMutableSet<NSNumber *> *unequippedUids = [NSMutableSet set];
    for (int32_t i = 0; i < count; i++) {
        void *e = [XYZI2 listItem:eqList index:i];
        if (!e) continue;
        int64_t uid = 0; int32_t id = 0, lv = 0, lmx = 0, q = 0, ie = -1, bt = 0;
        [XYZI2 readInt64Member:e names:@[@"UniqueId"] value:&uid used:NULL];
        [XYZI2 readIntMember:e names:@[@"ID"] value:&id used:NULL];
        [XYZI2 readIntMember:e names:@[@"Level"] value:&lv used:NULL];
        [XYZI2 readIntMember:e names:@[@"LevelMax"] value:&lmx used:NULL];
        [XYZI2 readIntMember:e names:@[@"Quality"] value:&q used:NULL];
        [XYZI2 readIntMember:e names:@[@"isEquip"] value:&ie used:NULL];
        [XYZI2 readIntMember:e names:@[@"belongTo"] value:&bt used:NULL];
        if (ie == 0) [unequippedUids addObject:@(uid)];
        if (i < 20) {
            [out appendFormat:@"  [%d] ptr=%p uid=%lld id=%d L=%d/%d Q=%d isEquip=%d(%@) belongTo=%d(%@)\n",
                              i, e, (long long)uid, id, lv, lmx, q, ie,
                              [XYZI2 typeNameOfMemberNamed:@"isEquip" on:e] ?: @"?",
                              bt, [XYZI2 typeNameOfMemberNamed:@"belongTo" on:e] ?: @"?"];
        }
    }
    [out appendFormat:@"unequippedUids=%lu\n", (unsigned long)unequippedUids.count];

    int32_t roleCount = roleList ? [XYZI2 listCount:roleList] : -1;
    [out appendFormat:@"roleList=%p count=%d\n", roleList, roleCount];
    if (eqMgrClass) {
        NSArray<NSString *> *pcn = [XYZI2 paramClassNamesOf:eqMgrClass method:"getRoleEquipmentList" argc:1];
        NSString *retType = [XYZI2 returnTypeNameOfMethodNamed:"getRoleEquipmentList" argc:1 onClass:eqMgrClass];
        [out appendFormat:@"getRoleEquipmentList/1 params=%@ ret=%@ sig=%@\n",
                          pcn.count ? [pcn componentsJoinedByString:@","] : @"(missing)", retType,
                          [XYZI2 fullSignatureOfMethodNamed:"getRoleEquipmentList" argc:1 onClass:eqMgrClass]];
        // v40.0.71 froze right after this getter returned; only traverse when the
        // declared return type is a List/array, and only then with traced calls.
        BOOL retIsList = [retType containsString:@"List"] || [retType hasSuffix:@"[]"];
        void *paramClass = [XYZI2 paramClassOf:eqMgrClass method:"getRoleEquipmentList" argc:1 index:0];
        NSString *p0 = pcn.count == 1 ? pcn[0] : @"";
        BOOL paramIsInt = pcn.count == 1 &&
            ([p0 isEqualToString:@"System.Int32"] || [p0 isEqualToString:@"Int32"]);
        if (roleCount > 0 && roleList && retIsList) {
            int32_t rolesShown = MIN(roleCount, 8);
            int calls = 0;
            const int kMaxRoleCalls = 2;
            for (int32_t ri = 0; ri < rolesShown; ri++) {
                void *hero = [XYZI2 listItem:roleList index:ri];
                if (!hero) continue;
                int32_t own = -1;
                BOOL hasOwn = [XYZI2 readIntMember:hero names:@[@"isOwn"] value:&own used:NULL];
                if (!hasOwn) {
                    [out appendFormat:@"  role[%d] isOwn unreadable; skipped\n", ri];
                    continue;
                }
                if (own == 0) continue;
                int32_t roleID = 0;
                [XYZI2 readIntMember:hero names:XYZAdvIDNames() value:&roleID used:NULL];
                if (paramIsInt && roleID <= 0) continue;
                if (calls >= kMaxRoleCalls) {
                    [out appendFormat:@"  ...(role calls capped at %d)\n", kMaxRoleCalls];
                    break;
                }
                void *heroClass = XYZAdvObjectClass(hero);
                BOOL paramIsHero = paramClass && heroClass &&
                    ([XYZI2 class:paramClass isAssignableFrom:heroClass] || paramClass == heroClass);
                if (!paramIsInt && !paramIsHero) {
                    if (ri == 0) {
                        [out appendFormat:@"  role[0] id=%d skipped(param %@ vs hero %@)\n",
                                          roleID, [XYZI2 qualifiedClassNameOfClass:paramClass],
                                          [XYZI2 qualifiedClassNameOfClass:heroClass]];
                    }
                    continue;
                }
                calls++;
                void *exc = NULL;
                void *listOut = NULL;
                if (paramIsHero) {
                    void *params[1] = { hero };
                    XYZTraceC("probe: call getRoleEquipmentList(hero roleID=%d)", roleID);
                    listOut = [XYZI2 invokeOn:eqMgr class:eqMgrClass method:"getRoleEquipmentList"
                                         argc:1 params:params exception:&exc];
                } else {
                    int32_t rid = roleID;
                    void *params[1] = { &rid };
                    XYZTraceC("probe: call getRoleEquipmentList(int roleID=%d)", roleID);
                    listOut = [XYZI2 invokeOn:eqMgr class:eqMgrClass method:"getRoleEquipmentList"
                                         argc:1 params:params exception:&exc];
                }
                NSString *retClass = [XYZI2 classNameOf:listOut];
                XYZTraceC("probe: ret getRoleEquipmentList exc=%d ptr=%p class=%s",
                          exc ? 1 : 0, listOut, retClass ? retClass.UTF8String : "?");
                if (!listOut || exc || ![retClass containsString:@"List"]) {
                    [out appendFormat:@"  role[%d] id=%d exc=%d ptr=%p class=%@ (not List; traversal skipped)\n",
                                      ri, roleID, exc ? 1 : 0, listOut, retClass ?: @"(null)"];
                    continue;
                }
                XYZTraceC("probe: roleListCount begin");
                int32_t lc = [XYZI2 listCount:listOut];
                XYZTraceC("probe: roleListCount=%d", lc);
                if (lc < 0 || lc > 256) {
                    [out appendFormat:@"  role[%d] id=%d list=%p count=%d (skipped: bad count)\n",
                                      ri, roleID, listOut, lc];
                    continue;
                }
                NSMutableString *uids = [NSMutableString string];
                int samePtr = 0;
                for (int32_t k = 0; k < lc && k < 8; k++) {
                    XYZTraceC("probe: roleItem k=%d begin", k);
                    void *it = [XYZI2 listItem:listOut index:k];
                    XYZTraceC("probe: roleItem k=%d ptr=%p", k, it);
                    if (!it) continue;
                    int64_t u = 0;
                    XYZTraceC("probe: roleItemRead k=%d begin", k);
                    [XYZI2 readInt64Member:it names:@[@"UniqueId"] value:&u used:NULL];
                    XYZTraceC("probe: roleItemRead k=%d uid=%lld", k, (long long)u);
                    if (k) [uids appendString:@","];
                    [uids appendFormat:@"%lld", (long long)u];
                    for (int32_t j = 0; j < count; j++) {
                        if ([XYZI2 listItem:eqList index:j] == it) { samePtr++; break; }
                    }
                }
                [out appendFormat:@"  role[%d] id=%d exc=%d list=%p count=%d samePtrWithEquipList=%d uids=[%@]\n",
                                  ri, roleID, exc ? 1 : 0, listOut, lc, samePtr, uids];
            }
            if (rolesShown < roleCount) [out appendFormat:@"  ...(%d more roles)\n", roleCount - rolesShown];
        } else if (!retIsList) {
            [out appendFormat:@"  (return type %@ is not List/array; getRoleEquipmentList traversal skipped)\n", retType];
        }
    }
    XYZTraceC("diag: equipwrite item8 done");

    // ---- 7.9 zero-write self-check --------------------------------------
    XYZTraceC("diag: equipwrite item9 begin");
    NSDictionary *snapAfter = XYZAdvProbeSnapshot(eqList, allAttrs);
    NSInteger snapDiff = XYZAdvProbeSnapshotDiff(snapBefore, snapAfter);
    [out appendString:@"\n-- 7.9 zero-write self-check --\n"];
    [out appendFormat:@"snapshotFields=%lu unchanged=%d diff=%ld\n",
                      (unsigned long)snapBefore.count, snapDiff == 0, (long)snapDiff];
    XYZTraceC("diag: equipwrite item9 done");
}

#pragma mark - M1b-1b EquipAttrProbe (read-only)

static NSString *XYZAdvFormatFloatArray(void *arr) {
    if (!arr) return @"(null)";
    BOOL isArr = [XYZI2 isArrayObject:arr];
    if (!isArr) return [NSString stringWithFormat:@"class=%@ (not array)", [XYZI2 classNameOf:arr]];
    int32_t len = [XYZI2 arrayLength:arr];
    NSMutableString *s = [NSMutableString stringWithFormat:@"len=%d [", len];
    int32_t lim = MIN(len, 40);
    for (int32_t i = 0; i < lim; i++) {
        float v = 0;
        if (i) [s appendString:@","];
        if ([XYZI2 floatArrayElement:arr index:i value:&v]) [s appendFormat:@"%.4g", v];
        else [s appendString:@"?"];
    }
    if (len > lim) [s appendString:@",…"];
    [s appendString:@"]"];
    return s;
}

static void XYZAdvAppendEquipAttrProbe(NSMutableString *out, void *eqMgr, void *eqList) {
    [out appendString:@"\n## 8. EquipAttrProbe\n(read-only: game's own attribute getters vs stored fields)\n"];
    int32_t count = [XYZI2 listCount:eqList];
    if (!eqMgr || !eqList || count <= 0) {
        [out appendString:@"(no equipment list)\n"];
        return;
    }
    if (count > 8) count = 8;
    void *e0 = [XYZI2 listItem:eqList index:0];
    void *eqClass = e0 ? XYZAdvObjectClass(e0) : NULL;
    void *mgrClass = XYZAdvObjectClass(eqMgr);
    [out appendFormat:@"mgrClass=%@ eqClass=%@\n",
                      [XYZI2 qualifiedClassNameOfClass:mgrClass],
                      [XYZI2 qualifiedClassNameOfClass:eqClass]];
    for (int argc = 0; argc <= 3; argc++) {
        [out appendFormat:@"  sig getEquipmentAttribute/%d: %@\n", argc,
                          [XYZI2 signatureWithNamesOf:mgrClass method:"getEquipmentAttribute" argc:argc]];
        [out appendFormat:@"  sig getAttrbuteOfPart/%d: %@\n", argc,
                          [XYZI2 signatureWithNamesOf:mgrClass method:"getAttrbuteOfPart" argc:argc]];
        [out appendFormat:@"  sig getAttribute/%d: %@\n", argc,
                          [XYZI2 signatureWithNamesOf:mgrClass method:"getAttribute" argc:argc]];
    }
    NSArray<NSString *> *gaParams = [XYZI2 paramClassNamesOf:mgrClass method:"getEquipmentAttribute" argc:1];
    void *gaParamClass = [XYZI2 paramClassOf:mgrClass method:"getEquipmentAttribute" argc:1 index:0];
    NSArray<NSString *> *gpParams = [XYZI2 paramClassNamesOf:mgrClass method:"getAttrbuteOfPart" argc:3];
    void *gpP0 = [XYZI2 paramClassOf:mgrClass method:"getAttrbuteOfPart" argc:3 index:0];
    [out appendFormat:@"ga/1 params=%@\ngp/3 params=%@\n", gaParams, gpParams];
    BOOL gaOK = gaParamClass && eqClass &&
                ([XYZI2 class:gaParamClass isAssignableFrom:eqClass] || gaParamClass == eqClass);
    BOOL gpOK = gpP0 && eqClass &&
                ([XYZI2 class:gpP0 isAssignableFrom:eqClass] || gpP0 == eqClass) &&
                gpParams.count == 3 &&
                [gpParams[1] containsString:@"Int32"] && [gpParams[2] containsString:@"Int32"];

    for (int32_t i = 0; i < count; i++) {
        void *e = [XYZI2 listItem:eqList index:i];
        if (!e) continue;
        int64_t uid = 0;
        int32_t id = 0, part = 0, q = 0, price = 0, lv = 0, lmx = 0, race = 0;
        int32_t a1 = 0, a2 = 0, aid = 0, av = 0, clr = 0, upPrice = 0, ie = -1, bt = 0;
        [XYZI2 readInt64Member:e names:@[@"UniqueId"] value:&uid used:NULL];
        [XYZI2 readIntMember:e names:@[@"ID"] value:&id used:NULL];
        [XYZI2 readIntMember:e names:@[@"Part"] value:&part used:NULL];
        [XYZI2 readIntMember:e names:@[@"Quality"] value:&q used:NULL];
        [XYZI2 readIntMember:e names:@[@"Price"] value:&price used:NULL];
        [XYZI2 readIntMember:e names:@[@"Level"] value:&lv used:NULL];
        [XYZI2 readIntMember:e names:@[@"LevelMax"] value:&lmx used:NULL];
        [XYZI2 readIntMember:e names:@[@"Race"] value:&race used:NULL];
        [XYZI2 readIntMember:e names:@[@"Attribute1"] value:&a1 used:NULL];
        [XYZI2 readIntMember:e names:@[@"Attribute2"] value:&a2 used:NULL];
        [XYZI2 readIntMember:e names:@[@"AttributeId"] value:&aid used:NULL];
        [XYZI2 readIntMember:e names:@[@"AttributeValue"] value:&av used:NULL];
        [XYZI2 readIntMember:e names:@[@"Clear"] value:&clr used:NULL];
        [XYZI2 readIntMember:e names:@[@"UpPrice"] value:&upPrice used:NULL];
        [XYZI2 readIntMember:e names:@[@"isEquip"] value:&ie used:NULL];
        [XYZI2 readIntMember:e names:@[@"belongTo"] value:&bt used:NULL];
        NSString *name = nil, *icon = nil, *desc = nil;
        [XYZI2 readStringMember:e names:@[@"Name"] value:&name used:NULL];
        [XYZI2 readStringMember:e names:@[@"Icon"] value:&icon used:NULL];
        [XYZI2 readStringMember:e names:@[@"Describe"] value:&desc used:NULL];
        void *chg = [XYZI2 getObjectMember:e names:@[@"changeAttributeID"] used:NULL];
        void *spc = [XYZI2 getObjectMember:e names:@[@"specialClearAttribute"] used:NULL];
        NSDictionary *extra = XYZAdvEquipExtraState(e);
        [out appendFormat:@"\n[equip %d] ptr=%p uid=%lld id=%d name=%@ icon=%@ part=%d q=%d price=%d L=%d/%d race=%d a1=%d a2=%d aid=%d av=%d clear=%d upPrice=%d ie=%d bt=%d\n",
                          i, e, (long long)uid, id, name ?: @"", icon ?: @"", part, q, price,
                          lv, lmx, race, a1, a2, aid, av, clr, upPrice, ie, bt];
        [out appendFormat:@"  changeAttributeID=%@ specialClearAttribute=%@ UpId_len=%@ UpId_ptr=%@\n",
                          XYZAdvReadIntList(chg), XYZAdvReadIntList(spc),
                          extra[@"UpId_len"] ?: @"?", extra[@"UpId_ptr"] ?: @"-"];
        [out appendFormat:@"  describe=%@\n", desc ?: @""];
        NSMutableString *sline = [NSMutableString stringWithString:@"  stored:"];
        for (NSString *an in XYZAdvAllEquipAttrNames()) {
            float v = 0;
            BOOL ok = [XYZI2 readFloatMember:e names:@[an] value:&v used:NULL];
            [sline appendFormat:@" %@=%@", an, ok ? [NSString stringWithFormat:@"%.4g", v] : @"?"];
        }
        [out appendString:sline];
        [out appendString:@"\n"];

        if (gaOK) {
            void *params[1] = { e };
            void *exc = NULL;
            XYZTraceC("attrprobe: call getEquipmentAttribute equ=%d", i);
            void *res = [XYZI2 invokeOn:eqMgr class:mgrClass method:"getEquipmentAttribute"
                                   argc:1 params:params exception:&exc];
            XYZTraceC("attrprobe: ret getEquipmentAttribute exc=%d ptr=%p", exc ? 1 : 0, res);
            if (exc || !res) {
                [out appendFormat:@"  getEquipmentAttribute: exc=%d res=%p\n", exc ? 1 : 0, res];
            } else {
                int32_t rc = [XYZI2 listCount:res];
                [out appendFormat:@"  getEquipmentAttribute: class=%@ count=%d\n",
                                  [XYZI2 classNameOf:res], rc];
                void *kv0 = rc > 0 ? [XYZI2 listItem:res index:0] : NULL;
                if (kv0) {
                    [out appendFormat:@"    elem0 class=%@ fields:\n%@",
                                      [XYZI2 qualifiedClassNameOfClass:XYZAdvObjectClass(kv0)],
                                      [XYZI2 fieldsSummary:XYZAdvObjectClass(kv0)]];
                }
                for (int32_t k = 0; k < rc && k < 30; k++) {
                    void *kv = [XYZI2 listItem:res index:k];
                    if (!kv) continue;
                    NSMutableString *ks = [NSMutableString stringWithFormat:@"elem[%d] %@", k, [XYZI2 classNameOf:kv]];
                    NSString *sk = nil;
                    float fk = 0;
                    int32_t ik = 0;
                    if ([XYZI2 readStringMember:kv names:@[@"Key", @"key", @"Name", @"name"] value:&sk used:NULL])
                        [ks appendFormat:@" Key=%@", sk ?: @""];
                    if ([XYZI2 readFloatMember:kv names:@[@"Value", @"value"] value:&fk used:NULL])
                        [ks appendFormat:@" Value(f)=%.4g", fk];
                    else if ([XYZI2 readIntMember:kv names:@[@"Value", @"value", @"Key", @"key"] value:&ik used:NULL])
                        [ks appendFormat:@" Value(i)=%d", ik];
                    else if ([XYZI2 readStringMember:kv names:@[@"Value", @"value"] value:&sk used:NULL])
                        [ks appendFormat:@" Value(s)=%@", sk ?: @""];
                    [out appendFormat:@"    %@\n", ks];
                }
            }
        } else {
            [out appendString:@"  getEquipmentAttribute: skipped (signature guard)\n"];
        }

        if (gpOK) {
            int32_t levels[3] = { lv, 1, lmx };
            int rtList[5] = { 0, 1, 2, 3, 4 };
            for (int li = 0; li < 3; li++) {
                if (li > 0 && levels[li] == levels[0]) continue;
                for (int ri = 0; ri < 5; ri++) {
                    int32_t lvl = levels[li], rt = rtList[ri];
                    void *params[3] = { e, &lvl, &rt };
                    void *exc = NULL;
                    XYZTraceC("attrprobe: call getAttrbuteOfPart equ=%d lv=%d rt=%d", i, lvl, rt);
                    void *res = [XYZI2 invokeOn:eqMgr class:mgrClass method:"getAttrbuteOfPart"
                                           argc:3 params:params exception:&exc];
                    XYZTraceC("attrprobe: ret getAttrbuteOfPart exc=%d ptr=%p", exc ? 1 : 0, res);
                    if (exc || !res) {
                        [out appendFormat:@"  getAttrbuteOfPart(L=%d,rt=%d): exc=%d res=%p\n",
                                          lvl, rt, exc ? 1 : 0, res];
                    } else {
                        [out appendFormat:@"  getAttrbuteOfPart(L=%d,rt=%d): %@\n",
                                          lvl, rt, XYZAdvFormatFloatArray(res)];
                    }
                }
            }
        } else {
            [out appendString:@"  getAttrbuteOfPart: skipped (signature guard)\n"];
        }
    }
}

#pragma mark - M1b-1c EquipAttrProbe2 (read-only config join)

static void XYZAdvAppendEquipAttrProbe2(NSMutableString *out, void *eqMgr, void *eqList) {
    [out appendString:@"\n## 9. EquipAttrProbe2\n(read-only: equipmentReset config rows + changeAttributeID join)\n"];
    void *dmClass = OXAdvCls(@"data_mgr");
    BOOL dmStatic = [XYZI2 methodIsStatic:dmClass name:"get_equipmentReset" argc:0];
    void *dm = NULL;
    if (dmClass && !dmStatic) {
        dm = OXAdvMgr(@"data", @"data_mgr");
        if (!dm) dm = [XYZI2 staticMemberOfClass:dmClass names:@[@"Instance", @"instance", @"Self", @"_instance"] used:NULL];
    }
    void *resetList = NULL;
    if (dmClass) {
        void *exc = NULL;
        XYZTraceC("attrprobe2: call get_equipmentReset static=%d", dmStatic);
        resetList = [XYZI2 invokeOn:(dmStatic ? NULL : dm) class:(dmStatic ? dmClass : XYZAdvObjectClass(dm))
                              method:"get_equipmentReset" argc:0 params:NULL exception:&exc];
        XYZTraceC("attrprobe2: ret get_equipmentReset exc=%d ptr=%p", exc ? 1 : 0, resetList);
    }
    int32_t rc = resetList ? [XYZI2 listCount:resetList] : -1;
    [out appendFormat:@"resetList=%p count=%d\n", resetList, rc];
    NSMutableDictionary<NSNumber *, NSDictionary *> *byId = [NSMutableDictionary dictionary];
    if (rc > 0) {
        if (rc > 512) rc = 512;
        for (int32_t i = 0; i < rc; i++) {
            void *it = [XYZI2 listItem:resetList index:i];
            if (!it) continue;
            int32_t rid = 0, val = 0, prob = 0, ty = 0, col = 0;
            NSString *attr = nil;
            [XYZI2 readIntMember:it names:@[@"ID"] value:&rid used:NULL];
            [XYZI2 readStringMember:it names:@[@"Attribute"] value:&attr used:NULL];
            [XYZI2 readIntMember:it names:@[@"Value"] value:&val used:NULL];
            [XYZI2 readIntMember:it names:@[@"Probability"] value:&prob used:NULL];
            [XYZI2 readIntMember:it names:@[@"Type"] value:&ty used:NULL];
            [XYZI2 readIntMember:it names:@[@"Color"] value:&col used:NULL];
            NSDictionary *row = @{@"id": @(rid), @"attr": attr ?: @"", @"val": @(val),
                                  @"prob": @(prob), @"type": @(ty), @"color": @(col)};
            byId[@(rid)] = row;
            [out appendFormat:@"  cfg ID=%d A=%@ V=%d P=%d T=%d C=%d\n", rid, attr ?: @"", val, prob, ty, col];
        }
    }
    // DataManager methods containing Equip (signatures, only to spot config APIs)
    NSInteger total = 0;
    NSArray<NSString *> *ms = dmClass ? [XYZI2 signaturesOfMethodsOnClass:dmClass containing:@"equip" limit:20 total:&total] : @[];
    [out appendFormat:@"DataManager equip methods (shown=%lu total=%ld):\n", (unsigned long)ms.count, (long)total];
    for (NSString *s in ms) [out appendFormat:@"  %@\n", s];

    int32_t count = [XYZI2 listCount:eqList];
    if (count > 4) count = 4;
    for (int32_t i = 0; i < count; i++) {
        void *e = [XYZI2 listItem:eqList index:i];
        if (!e) continue;
        int64_t uid = 0; int32_t id = 0, lv = 0, lmx = 0, q = 0, a1 = 0, a2 = 0;
        [XYZI2 readInt64Member:e names:@[@"UniqueId"] value:&uid used:NULL];
        [XYZI2 readIntMember:e names:@[@"ID"] value:&id used:NULL];
        [XYZI2 readIntMember:e names:@[@"Level"] value:&lv used:NULL];
        [XYZI2 readIntMember:e names:@[@"LevelMax"] value:&lmx used:NULL];
        [XYZI2 readIntMember:e names:@[@"Quality"] value:&q used:NULL];
        [XYZI2 readIntMember:e names:@[@"Attribute1"] value:&a1 used:NULL];
        [XYZI2 readIntMember:e names:@[@"Attribute2"] value:&a2 used:NULL];
        void *chg = [XYZI2 getObjectMember:e names:@[@"changeAttributeID"] used:NULL];
        NSArray<NSNumber *> *chgIds = XYZAdvReadIntList(chg);
        [out appendFormat:@"\n[equip %d] uid=%lld id=%d L=%d/%d Q=%d Attribute1=%d Attribute2=%d changeAttributeID=%@\n",
                          i, (long long)uid, id, lv, lmx, q, a1, a2, chgIds];
        [out appendFormat:@"  a1 row: %@\n", byId[@(a1)] ?: @"(no config row with this ID)"];
        [out appendFormat:@"  a2 row: %@\n", byId[@(a2)] ?: @"(no config row with this ID)"];
        for (NSNumber *n in chgIds) {
            NSDictionary *row = byId[n];
            if (row) {
                [out appendFormat:@"  chg ID=%@ -> A=%@ V=%@ P=%@ T=%@ C=%@\n", n,
                                  row[@"attr"], row[@"val"], row[@"prob"], row[@"type"], row[@"color"]];
            } else {
                [out appendFormat:@"  chg ID=%@ -> (no config row)\n", n];
            }
        }
    }
}

#pragma mark - M1b-1d EquipAttrExperiment (probe: in-memory dependency test, no Save)

static NSString *XYZAdvExpFormatKVList(void *res) {
    if (!res) return @"(null)";
    NSString *cn = [XYZI2 classNameOf:res];
    if (![cn containsString:@"List"])
        return [NSString stringWithFormat:@"class=%@ (not List)", cn ?: @"?"];
    int32_t rc = [XYZI2 listCount:res];
    if (rc < 0) return @"listCount<0";
    NSMutableString *s = [NSMutableString stringWithFormat:@"count=%d", rc];
    int32_t lim = MIN(rc, 16);
    for (int32_t k = 0; k < lim; k++) {
        void *kv = [XYZI2 listItem:res index:k];
        if (!kv) { [s appendString:@" [null]"]; continue; }
        NSString *kc = [XYZI2 classNameOf:kv];
        if (!kc || ![kc containsString:@"KeyValue"]) {
            [s appendFormat:@" [%d:%@]", k, kc ?: @"?"];
            continue;
        }
        NSString *key = nil;
        float v = 0;
        BOOL hasV = [XYZI2 readFloatMember:kv names:@[@"Value"] value:&v used:NULL];
        [XYZI2 readStringMember:kv names:@[@"Key"] value:&key used:NULL];
        [s appendFormat:@" [%d]Key=%@ Value=%@", k, key ?: @"?",
                          hasV ? [NSString stringWithFormat:@"%.6g", v] : @"?"];
    }
    if (rc > lim) [s appendFormat:@" …(+%d)", rc - lim];
    return s;
}

static NSString *XYZAdvExpCallGetEquipmentAttr(void *eqMgr, void *mgrClass, void *e) {
    if (!eqMgr || !mgrClass || !e) return @"(missing args)";
    if (![XYZI2 hasMethod:mgrClass name:"getEquipmentAttribute" argc:1])
        return @"(missing getEquipmentAttribute/1)";
    NSArray<NSString *> *ps = [XYZI2 paramClassNamesOf:mgrClass method:"getEquipmentAttribute" argc:1];
    void *pc = [XYZI2 paramClassOf:mgrClass method:"getEquipmentAttribute" argc:1 index:0];
    void *ec = XYZAdvObjectClass(e);
    if (!pc || !ec || ps.count != 1 ||
        (![XYZI2 class:pc isAssignableFrom:ec] && pc != ec))
        return @"(sig guard failed)";
    void *params[1] = { e };
    void *exc = NULL;
    XYZTraceC("exp: call getEquipmentAttribute");
    void *res = [XYZI2 invokeOn:eqMgr class:mgrClass method:"getEquipmentAttribute"
                           argc:1 params:params exception:&exc];
    XYZTraceC("exp: ret getEquipmentAttribute exc=%d ptr=%p", exc ? 1 : 0, res);
    if (exc || !res) return [NSString stringWithFormat:@"exc=%d res=%p", exc ? 1 : 0, res];
    return XYZAdvExpFormatKVList(res);
}

static NSString *XYZAdvExpCallPart(void *eqMgr, void *mgrClass, void *e,
                                   int32_t level, int32_t roleType) {
    if (!eqMgr || !mgrClass || !e) return @"(missing args)";
    if (![XYZI2 hasMethod:mgrClass name:"getAttrbuteOfPart" argc:3])
        return @"(missing getAttrbuteOfPart/3)";
    NSArray<NSString *> *ps = [XYZI2 paramClassNamesOf:mgrClass method:"getAttrbuteOfPart" argc:3];
    void *p0 = [XYZI2 paramClassOf:mgrClass method:"getAttrbuteOfPart" argc:3 index:0];
    void *ec = XYZAdvObjectClass(e);
    if (!p0 || !ec || ps.count != 3 || (![XYZI2 class:p0 isAssignableFrom:ec] && p0 != ec) ||
        ![ps[1] containsString:@"Int32"] || ![ps[2] containsString:@"Int32"])
        return @"(sig guard failed)";
    void *params[3] = { e, &level, &roleType };
    void *exc = NULL;
    XYZTraceC("exp: call getAttrbuteOfPart lv=%d", level);
    void *res = [XYZI2 invokeOn:eqMgr class:mgrClass method:"getAttrbuteOfPart"
                           argc:3 params:params exception:&exc];
    XYZTraceC("exp: ret getAttrbuteOfPart exc=%d ptr=%p", exc ? 1 : 0, res);
    if (exc || !res) return [NSString stringWithFormat:@"exc=%d res=%p", exc ? 1 : 0, res];
    if (![XYZI2 isArrayObject:res])
        return [NSString stringWithFormat:@"class=%@ (not array)", [XYZI2 classNameOf:res] ?: @"?"];
    return XYZAdvFormatFloatArray(res);
}

// Read-only DataManager.get_equipmentReset/0. Returns @{rows, byId} or nil+*why.
static NSDictionary *XYZAdvExpResetRows(NSString **why) {
    if (why) *why = nil;
    void *dmClass = OXAdvCls(@"data_mgr");
    if (!dmClass) { if (why) *why = @"no DataManager"; return nil; }
    BOOL dmStatic = [XYZI2 methodIsStatic:dmClass name:"get_equipmentReset" argc:0];
    void *dm = NULL;
    if (!dmStatic) {
        dm = OXAdvMgr(@"data", @"data_mgr");
        if (!dm) dm = [XYZI2 staticMemberOfClass:dmClass
                                          names:@[@"Instance", @"instance", @"Self", @"_instance"]
                                           used:NULL];
    }
    if (!dmStatic && !dm) { if (why) *why = @"no DataManager instance"; return nil; }
    void *exc = NULL;
    XYZTraceC("exp: call get_equipmentReset");
    void *res = [XYZI2 invokeOn:(dmStatic ? NULL : dm)
                          class:(dmStatic ? dmClass : XYZAdvObjectClass(dm))
                         method:"get_equipmentReset" argc:0 params:NULL exception:&exc];
    XYZTraceC("exp: ret get_equipmentReset exc=%d ptr=%p", exc ? 1 : 0, res);
    if (exc || !res) { if (why) *why = @"get_equipmentReset failed"; return nil; }
    if (![[XYZI2 classNameOf:res] containsString:@"List"]) {
        if (why) *why = @"reset result not List";
        return nil;
    }
    int32_t rc = [XYZI2 listCount:res];
    if (rc <= 0 || rc > 512) { if (why) *why = @"reset count invalid"; return nil; }
    NSMutableArray<NSDictionary *> *rows = [NSMutableArray array];
    NSMutableDictionary<NSNumber *, NSDictionary *> *byId = [NSMutableDictionary dictionary];
    for (int32_t i = 0; i < rc; i++) {
        void *it = [XYZI2 listItem:res index:i];
        if (!it) continue;
        int32_t rid = 0, val = 0, prob = 0, ty = 0, col = 0;
        NSString *attr = nil;
        if (![XYZI2 readIntMember:it names:@[@"ID"] value:&rid used:NULL]) continue;
        if (![XYZI2 readStringMember:it names:@[@"Attribute"] value:&attr used:NULL]) continue;
        [XYZI2 readIntMember:it names:@[@"Value"] value:&val used:NULL];
        [XYZI2 readIntMember:it names:@[@"Probability"] value:&prob used:NULL];
        [XYZI2 readIntMember:it names:@[@"Type"] value:&ty used:NULL];
        [XYZI2 readIntMember:it names:@[@"Color"] value:&col used:NULL];
        NSDictionary *row = @{@"id": @(rid), @"attr": attr ?: @"", @"val": @(val),
                              @"prob": @(prob), @"type": @(ty), @"color": @(col)};
        if (byId[@(rid)]) continue;
        [rows addObject:row];
        byId[@(rid)] = row;
    }
    return @{@"rows": rows, @"byId": byId};
}

static NSMutableDictionary<NSString *, NSData *> *XYZAdvExpRawMap(void *e) {
    NSMutableDictionary<NSString *, NSData *> *m = [NSMutableDictionary dictionary];
    if (!e) return m;
    for (NSString *an in XYZAdvAllEquipAttrNames()) {
        NSData *d = [XYZI2 rawBytesOfMember:e name:an];
        if (d) m[an] = d;
    }
    return m;
}

static BOOL XYZAdvExpRestoreFieldRaw(void *e, NSString *name, NSData *orig, NSString **why) {
    if (why) *why = nil;
    if (!e || !name || !orig) { if (why) *why = @"bad args"; return NO; }
    NSData *now = [XYZI2 rawBytesOfMember:e name:name];
    if (now && [now isEqualToData:orig]) return YES;
    NSString *rsn = nil;
    if (![XYZI2 writeRawBytes:e name:name data:orig reason:&rsn]) {
        if (why) *why = rsn ?: @"writeRawBytes failed";
        return NO;
    }
    NSData *chk = [XYZI2 rawBytesOfMember:e name:name];
    if (!chk || ![chk isEqualToData:orig]) {
        if (why) *why = @"raw verify mismatch";
        return NO;
    }
    return YES;
}

// Raw-byte diff over all 23 attr fields + Level raw; "none" when identical.
static NSString *XYZAdvExpAttrsLevelDiff(void *e, NSDictionary<NSString *, NSData *> *rawBefore,
                                         NSData *levelBefore) {
    if (!e) return @"(no target)";
    NSMutableString *d = [NSMutableString string];
    for (NSString *an in XYZAdvAllEquipAttrNames()) {
        NSData *orig = rawBefore[an];
        if (!orig) continue;
        NSData *now = [XYZI2 rawBytesOfMember:e name:an];
        if (!now || ![now isEqualToData:orig]) {
            if (d.length) [d appendString:@","];
            [d appendString:an];
        }
    }
    if (levelBefore) {
        NSData *now = [XYZI2 rawBytesOfMember:e name:@"Level"];
        if (!now || ![now isEqualToData:levelBefore]) {
            if (d.length) [d appendString:@","];
            [d appendString:@"Level"];
        }
    }
    return d.length ? d : @"none";
}

// Combined attrs/Level + changeAttributeID-list diff against an expected state.
static NSString *XYZAdvExpStateDiff(void *e, NSDictionary<NSString *, NSData *> *rawSnap,
                                    NSData *levelBefore, void *chgList,
                                    NSArray<NSNumber *> *chgExpected) {
    NSString *d = XYZAdvExpAttrsLevelDiff(e, rawSnap, levelBefore);
    BOOL listDiff = chgList && chgExpected &&
                    ![XYZAdvReadIntList(chgList) isEqualToArray:chgExpected];
    if (!listDiff) return d;
    if ([d isEqualToString:@"none"]) return @"changeAttributeID";
    return [NSString stringWithFormat:@"%@,changeAttributeID", d];
}

// Split a StateDiff string into the probe-written field and any other changes.
static void XYZAdvExpSplitSide(NSString *side, NSString *ownName,
                               BOOL *ownChanged, NSString **otherOut) {
    BOOL own = NO;
    NSMutableArray<NSString *> *rest = [NSMutableArray array];
    if (side.length && ![side isEqualToString:@"none"]) {
        for (NSString *tok in [side componentsSeparatedByString:@","]) {
            if ([tok isEqualToString:ownName]) own = YES;
            else if (tok.length) [rest addObject:tok];
        }
    }
    if (ownChanged) *ownChanged = own;
    if (otherOut) *otherOut = rest.count ? [rest componentsJoinedByString:@","] : @"none";
}

// Unconditional restore: all 23 attrs, Level raw and changeAttributeID slots.
static BOOL XYZAdvExpRestoreAll(void *e, NSDictionary<NSString *, NSData *> *rawBefore,
                                NSData *levelBefore, void *chgList,
                                NSArray<NSNumber *> *chgBefore, NSString **why) {
    if (why) *why = nil;
    BOOL ok = YES;
    NSMutableString *fails = [NSMutableString string];
    if (e) {
        for (NSString *an in XYZAdvAllEquipAttrNames()) {
            NSData *orig = rawBefore[an];
            if (!orig) continue;
            NSString *rwhy = nil;
            if (!XYZAdvExpRestoreFieldRaw(e, an, orig, &rwhy)) {
                ok = NO;
                if (fails.length) [fails appendString:@","];
                [fails appendFormat:@"%@(%@)", an, rwhy ?: @"?"];
            }
        }
        if (levelBefore) {
            NSString *rwhy = nil;
            if (!XYZAdvExpRestoreFieldRaw(e, @"Level", levelBefore, &rwhy)) {
                ok = NO;
                if (fails.length) [fails appendString:@","];
                [fails appendFormat:@"Level(%@)", rwhy ?: @"?"];
            }
        }
    }
    if (chgList && chgBefore) {
        NSArray<NSNumber *> *now = XYZAdvReadIntList(chgList);
        if (![now isEqualToArray:chgBefore]) {
            int32_t n = [XYZI2 listCount:chgList];
            if (n != (int32_t)chgBefore.count) {
                ok = NO;
                [fails appendFormat:@"%@changeAttributeID(count %d!=%lu)",
                                    fails.length ? @"," : @"", n, (unsigned long)chgBefore.count];
            } else {
                for (NSUInteger i = 0; i < chgBefore.count; i++) {
                    if (now.count > i && now[i].intValue == chgBefore[i].intValue) continue;
                    if (![XYZI2 setIntListItem:chgList index:(int32_t)i
                                         value:chgBefore[i].intValue]) {
                        ok = NO;
                        [fails appendFormat:@"%@changeAttributeID[%lu]",
                                            fails.length ? @"," : @"", (unsigned long)i];
                    }
                }
                if (![XYZAdvReadIntList(chgList) isEqualToArray:chgBefore]) {
                    ok = NO;
                    [fails appendFormat:@"%@changeAttributeID(verify)",
                                        fails.length ? @"," : @""];
                }
            }
        }
    }
    if (why && !ok) *why = fails.length ? fails : @"restore failed";
    return ok;
}

static void XYZAdvAppendEquipAttrExperiment(NSMutableString *out, void *eqMgr, void *eqList) {
    NSUInteger startLen = out.length;
    [out appendString:@"\n## 10. EquipAttrExperiment\n"];
    [out appendString:@"(disabled in formal build: read-only diagnostics; no temp writes)\n"];
    [out appendFormat:@"(experimentEnd chars=%lu)\n", (unsigned long)(out.length - startLen)];
    return;
    if (!eqMgr || !eqList) {
        [out appendString:@"(no equipment manager/list)\n"];
        [out appendFormat:@"(experimentEnd chars=%lu)\n", (unsigned long)(out.length - startLen)];
        return;
    }
    void *mgrClass = XYZAdvObjectClass(eqMgr);
    int32_t count = [XYZI2 listCount:eqList];
    [out appendFormat:@"mgr=%@ listCount=%d\n",
                      [XYZI2 qualifiedClassNameOfClass:mgrClass], count];

    NSString *rowsWhy = nil;
    NSDictionary *cfg = XYZAdvExpResetRows(&rowsWhy);
    NSArray<NSDictionary *> *rows = cfg[@"rows"];
    NSDictionary<NSNumber *, NSDictionary *> *byId = cfg[@"byId"];
    [out appendFormat:@"config: rows=%lu%@\n", (unsigned long)rows.count,
                      cfg ? @"" : [NSString stringWithFormat:@" (%@)", rowsWhy ?: @"?"]];

    // Unified target: unequipped, 23 attrs readable, HP/HPInc readable and
    // changeAttributeID has 1..6 slots (so A/B/C use the same baseline object).
    void *e = NULL, *chgList = NULL;
    int32_t eIdx = -1;
    int32_t scan = MIN(count, 64);
    for (int32_t i = 0; i < scan && !e; i++) {
        void *it = [XYZI2 listItem:eqList index:i];
        if (!it) continue;
        int32_t lv = 0, lmx = 0, q = 0, ie = -1, bt = 0, id = 0;
        int64_t uid = 0;
        if (!XYZAdvReadEquipInts(it, &lv, &lmx, &q, &ie, &bt, &uid, &id)) continue;
        if (ie != 0 || bt != 0) continue;
        int32_t fails = 0;
        if (!XYZAdvReadEquipAttrs(it, nil, nil, &fails, NULL) || fails != 0) continue;
        float h = 0, hi = 0;
        if (![XYZI2 readFloatMember:it names:@[@"HP"] value:&h used:NULL] ||
            ![XYZI2 readFloatMember:it names:@[@"HPInc"] value:&hi used:NULL]) continue;
        void *cl = [XYZI2 getObjectMember:it names:@[@"changeAttributeID"] used:NULL];
        if (!cl) continue;
        int32_t nslots = [XYZI2 listCount:cl];
        if (nslots < 1 || nslots > 6) continue;
        NSArray<NSNumber *> *tmpSlots = XYZAdvReadIntList(cl);
        if ((int32_t)tmpSlots.count != nslots) continue;
        e = it; eIdx = i; chgList = cl;
    }
    if (!e) {
        [out appendString:@"target: none (need unequipped, 23 attrs + HP/HPInc readable, changeAttributeID 1..6 slots)\n"];
        [out appendFormat:@"(experimentEnd chars=%lu)\n", (unsigned long)(out.length - startLen)];
        return;
    }
    int32_t eLevel = 0, eLevelMax = 0, eId = 0, eQual = 0, eIsEq = -1, eBelong = 0;
    int64_t eUid = 0;
    XYZAdvReadEquipInts(e, &eLevel, &eLevelMax, &eQual, &eIsEq, &eBelong, &eUid, &eId);
    NSArray<NSNumber *> *chgBefore = XYZAdvReadIntList(chgList);
    NSString *chgClass = [XYZI2 classNameOf:chgList];
    BOOL listShared = NO;
    int32_t allScan = MIN(count, 2048);
    for (int32_t i = 0; i < allScan && !listShared; i++) {
        if (i == eIdx) continue;
        void *it = [XYZI2 listItem:eqList index:i];
        if (!it) continue;
        void *cl = [XYZI2 getObjectMember:it names:@[@"changeAttributeID"] used:NULL];
        if (cl && cl == chgList) listShared = YES;
    }
    void *chgPtrBefore = [XYZI2 getObjectMember:e names:@[@"changeAttributeID"] used:NULL];
    [out appendFormat:@"target: idx=%d ptr=%p uid=%lld id=%d L=%d/%d Q=%d changeAttr=%@ listClass=%@ listShared=%d\n",
                      eIdx, e, (long long)eUid, eId, eLevel, eLevelMax, eQual,
                      chgBefore, chgClass ?: @"?", listShared];

    // Snapshot before any write.
    NSMutableDictionary<NSString *, NSData *> *rawBefore = XYZAdvExpRawMap(e);
    NSData *levelRawBefore = [XYZI2 rawBytesOfMember:e name:@"Level"];
    NSArray<NSDictionary *> *snapBefore = XYZAdvEquipSnapshot(eqList);
    [out appendFormat:@"snapshot: rawFields=%lu levelRaw=%luB snapItems=%lu\n",
                      (unsigned long)rawBefore.count, (unsigned long)levelRawBefore.length,
                      (unsigned long)snapBefore.count];

    NSString *gateWhy = nil;
    BOOL g5OK = XYZAdvCheckWriteGate(&gateWhy);
    BOOL snapOK = (rawBefore.count == (NSUInteger)XYZAdvAllEquipAttrNames().count) &&
                  (levelRawBefore.length == 40);
    BOOL writeGate = g5OK && snapOK;
    if (!snapOK) {
        gateWhy = gateWhy
            ? [NSString stringWithFormat:@"%@; snapshot incomplete", gateWhy]
            : @"snapshot incomplete (rawBefore!=23 or levelRaw!=40B)";
    }
    [out appendFormat:@"gate: writeGate=%d%@ (G5 full gate + snapshot 23x24B/Level40B)\n",
                      writeGate, gateWhy ? [NSString stringWithFormat:@" reason=%@", gateWhy] : @""];

    BOOL calHP = NO, calHPInc = NO;
    if (writeGate) {
        NSString *r1 = nil, *r2 = nil;
        calHP = [XYZI2 checkFloatWriteModel:e name:@"HP" reason:&r1];
        calHPInc = [XYZI2 checkFloatWriteModel:e name:@"HPInc" reason:&r2];
        [out appendFormat:@"calibration: HP=%d HPInc=%d%@%@\n", calHP, calHPInc,
                          r1 ? [NSString stringWithFormat:@" (HP:%@)", r1] : @"",
                          r2 ? [NSString stringWithFormat:@" (HPInc:%@)", r2] : @""];
    }

    // [10.1] Baseline.
    [out appendFormat:@"[10.1] baseline getEquipmentAttribute: %@\n",
                      XYZAdvExpCallGetEquipmentAttr(eqMgr, mgrClass, e)];
    {
        int32_t cand[3] = { 1, 15, eLevel };
        int32_t uniq[3], un = 0;
        for (int i = 0; i < 3; i++) {
            int32_t L = cand[i];
            if (L < 1 || (eLevelMax > 0 && L > eLevelMax)) continue;
            BOOL dup = NO;
            for (int j = 0; j < un; j++) if (uniq[j] == L) dup = YES;
            if (!dup) uniq[un++] = L;
        }
        NSMutableString *curve = [NSMutableString string];
        for (int i = 0; i < un; i++) {
            [curve appendFormat:@" L=%d:%@", uniq[i],
                                XYZAdvExpCallPart(eqMgr, mgrClass, e, uniq[i], 0)];
        }
        [out appendFormat:@"[10.1] partCurve:%@\n", curve];
    }

    BOOL aborted = NO;
    BOOL restoreAttemptFailed = NO;

    // [10.2] A: stored HP dependency + getter side-effect check.
    if (!aborted) {
        NSData *origRaw = rawBefore[@"HP"];
        float hp0 = 0;
        BOOL rd = [XYZI2 readFloatMember:e names:@[@"HP"] value:&hp0 used:NULL];
        if (!writeGate || !calHP || !origRaw || origRaw.length < 24 || !rd) {
            [out appendFormat:@"[10.2] storedHP: skipped (writeGate=%d cal=%d raw=%lu rd=%d)\n",
                              writeGate, calHP, (unsigned long)origRaw.length, rd];
        } else {
            float newHP = hp0 + 1000.0f;
            if (!isfinite(newHP) || newHP < 0 || newHP > 1e9f)
                newHP = (hp0 > 1000.0f ? hp0 - 1000.0f : 1000.0f);
            NSString *rsn = nil;
            XYZTraceC("exp: A write HP %.6g -> %.6g", hp0, newHP);
            BOOL wrote = [XYZI2 writeFloatMember:e name:@"HP" value:newHP reason:&rsn];
            XYZTraceC("exp: A write HP ret=%d", wrote);
            if (!wrote) {
                aborted = YES;
                [out appendFormat:@"[10.2] storedHP: write failed (abort further writes) reason=%@\n", rsn ?: @"?"];
            } else {
                float rb = 0;
                [XYZI2 readFloatMember:e names:@[@"HP"] value:&rb used:NULL];
                [out appendFormat:@"[10.2] storedHP: HP %.6g -> %.6g readback=%.6g\n", hp0, newHP, rb];
                NSDictionary<NSString *, NSData *> *postWrite = XYZAdvExpRawMap(e);
                NSString *ga = XYZAdvExpCallGetEquipmentAttr(eqMgr, mgrClass, e);
                NSString *side = XYZAdvExpStateDiff(e, postWrite, levelRawBefore, chgList, chgBefore);
                BOOL ownReverted = NO;
                NSString *otherChanged = @"none";
                XYZAdvExpSplitSide(side, @"HP", &ownReverted, &otherChanged);
                float hpAfterGetter = 0;
                [XYZI2 readFloatMember:e names:@[@"HP"] value:&hpAfterGetter used:NULL];
                XYZTraceC("exp: A getter sideEffect=%s ownReverted=%d other=%s",
                          side.UTF8String, ownReverted, otherChanged.UTF8String);
                [out appendFormat:@"[10.2] after storedHP write getEquipmentAttribute: %@\n", ga];
                [out appendFormat:@"[10.2] storedHPAfterGetter=%.6g ownWriteReverted=%d otherChanged=%@\n",
                                  hpAfterGetter, ownReverted, otherChanged];
                XYZTrace(@"exp: A getter %@", ga);
                NSString *rwhy = nil;
                BOOL rok = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore, chgList, chgBefore, &rwhy);
                [out appendFormat:@"[10.2] restoreAll ok=%d%@\n", rok,
                                  rwhy ? [NSString stringWithFormat:@" reason=%@", rwhy] : @""];
                if (!rok) {
                    aborted = YES;
                    restoreAttemptFailed = YES;
                    XYZTrace(@"exp: A restoreAll FAILED: %@", rwhy);
                } else {
                    [out appendFormat:@"[10.2] after restore getEquipmentAttribute: %@\n",
                                      XYZAdvExpCallGetEquipmentAttr(eqMgr, mgrClass, e)];
                    NSString *rSide = XYZAdvExpStateDiff(e, rawBefore, levelRawBefore, chgList, chgBefore);
                    [out appendFormat:@"[10.2] stateAfterRestoreGetter=%@\n", rSide];
                    if (![rSide isEqualToString:@"none"]) {
                        NSString *rwhy2 = nil;
                        BOOL rok2 = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore, chgList, chgBefore, &rwhy2);
                        [out appendFormat:@"[10.2] second restoreAll ok=%d%@\n", rok2,
                                          rwhy2 ? [NSString stringWithFormat:@" reason=%@", rwhy2] : @""];
                        if (!rok2) { aborted = YES; restoreAttemptFailed = YES; }
                    }
                }
            }
        }
    } else {
        [out appendString:@"[10.2] storedHP: skipped (previous abort)\n"];
    }

    // [10.3] B: Inc dependency (part first, then getter).
    if (!aborted) {
        NSData *origRaw = rawBefore[@"HPInc"];
        float inc0 = 0;
        BOOL rd = [XYZI2 readFloatMember:e names:@[@"HPInc"] value:&inc0 used:NULL];
        NSString *drift = XYZAdvExpStateDiff(e, rawBefore, levelRawBefore, chgList, chgBefore);
        if (!writeGate || !calHPInc || !origRaw || origRaw.length < 24 || !rd) {
            [out appendFormat:@"[10.3] incHP: skipped (writeGate=%d cal=%d raw=%lu rd=%d)\n",
                              writeGate, calHPInc, (unsigned long)origRaw.length, rd];
        } else if (![drift isEqualToString:@"none"]) {
            aborted = YES;
            [out appendFormat:@"[10.3] incHP: skipped (baseline drift=%@; abort writes)\n", drift];
        } else {
            float newInc = inc0 > 0 ? inc0 * 2.0f : 1.0f;
            if (!isfinite(newInc) || newInc > 1e9f) newInc = 1.0f;
            NSString *rsn = nil;
            XYZTraceC("exp: B write HPInc %.6g -> %.6g", inc0, newInc);
            BOOL wrote = [XYZI2 writeFloatMember:e name:@"HPInc" value:newInc reason:&rsn];
            XYZTraceC("exp: B write HPInc ret=%d", wrote);
            if (!wrote) {
                aborted = YES;
                [out appendFormat:@"[10.3] incHP: write failed (abort further writes) reason=%@\n", rsn ?: @"?"];
            } else {
                float rb = 0;
                [XYZI2 readFloatMember:e names:@[@"HPInc"] value:&rb used:NULL];
                [out appendFormat:@"[10.3] incHP: HPInc %.6g -> %.6g readback=%.6g\n", inc0, newInc, rb];
                NSDictionary<NSString *, NSData *> *postWrite = XYZAdvExpRawMap(e);
                // part first: getter could theoretically rewrite stored fields.
                [out appendFormat:@"[10.3] after Inc write part(L=%d): %@\n", eLevel,
                                  XYZAdvExpCallPart(eqMgr, mgrClass, e, eLevel, 0)];
                if (eLevel != 1)
                    [out appendFormat:@"[10.3] after Inc write part(L=1): %@\n",
                                      XYZAdvExpCallPart(eqMgr, mgrClass, e, 1, 0)];
                NSString *ga = XYZAdvExpCallGetEquipmentAttr(eqMgr, mgrClass, e);
                NSString *side = XYZAdvExpStateDiff(e, postWrite, levelRawBefore, chgList, chgBefore);
                BOOL ownReverted = NO;
                NSString *otherChanged = @"none";
                XYZAdvExpSplitSide(side, @"HPInc", &ownReverted, &otherChanged);
                float incAfterGetter = 0;
                [XYZI2 readFloatMember:e names:@[@"HPInc"] value:&incAfterGetter used:NULL];
                XYZTraceC("exp: B getter sideEffect=%s ownReverted=%d other=%s",
                          side.UTF8String, ownReverted, otherChanged.UTF8String);
                [out appendFormat:@"[10.3] after Inc write getEquipmentAttribute: %@\n", ga];
                [out appendFormat:@"[10.3] storedHPIncAfterGetter=%.6g ownWriteReverted=%d otherChanged=%@\n",
                                  incAfterGetter, ownReverted, otherChanged];
                XYZTrace(@"exp: B getter %@", ga);
                NSString *rwhy = nil;
                BOOL rok = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore, chgList, chgBefore, &rwhy);
                [out appendFormat:@"[10.3] restoreAll ok=%d%@\n", rok,
                                  rwhy ? [NSString stringWithFormat:@" reason=%@", rwhy] : @""];
                if (!rok) {
                    aborted = YES;
                    restoreAttemptFailed = YES;
                    XYZTrace(@"exp: B restoreAll FAILED: %@", rwhy);
                } else {
                    [out appendFormat:@"[10.3] after restore part(L=%d): %@\n", eLevel,
                                      XYZAdvExpCallPart(eqMgr, mgrClass, e, eLevel, 0)];
                    NSString *rSide = XYZAdvExpStateDiff(e, rawBefore, levelRawBefore, chgList, chgBefore);
                    [out appendFormat:@"[10.3] stateAfterRestorePart=%@\n", rSide];
                    if (![rSide isEqualToString:@"none"]) {
                        NSString *rwhy2 = nil;
                        BOOL rok2 = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore, chgList, chgBefore, &rwhy2);
                        [out appendFormat:@"[10.3] second restoreAll ok=%d%@\n", rok2,
                                          rwhy2 ? [NSString stringWithFormat:@" reason=%@", rwhy2] : @""];
                        if (!rok2) { aborted = YES; restoreAttemptFailed = YES; }
                    }
                }
            }
        }
    } else {
        [out appendString:@"[10.3] incHP: skipped (previous abort)\n"];
    }

    // [10.4] C: changeAttributeID slot dependency (same target e).
    if (!aborted) {
        NSArray<NSNumber *> *ids = XYZAdvReadIntList(chgList);
        int32_t nslots = (int32_t)ids.count;
        int32_t listN = [XYZI2 listCount:chgList];
        BOOL listOKClass = chgClass && [chgClass containsString:@"List"];
        int32_t pickedIdx = -1, pickedOld = -1, pickedNew = -1;
        NSDictionary *pickedOldRow = nil, *pickedNewRow = nil;
        if (writeGate && listOKClass && !listShared && listN == nslots &&
            nslots >= 1 && nslots <= 6 && rows.count > 0) {
            for (int32_t si = 0; si < nslots && pickedIdx < 0; si++) {
                int32_t curId = ids[si].intValue;
                NSDictionary *curRow = byId[@(curId)];
                if (!curRow) continue;
                NSString *esPfx = [[XYZConfigVault shared] advEslotPrefix] ?: @"";
                if (esPfx.length > 0 && [curRow[@"attr"] isEqualToString:[esPfx stringByAppendingString:@"1"]]) continue; // ID1 ambiguous; avoid
                NSDictionary *best = nil;
                for (NSDictionary *r in rows) {
                    if (![r[@"attr"] isEqualToString:curRow[@"attr"]]) continue;
                    if ([r[@"id"] intValue] == curId) continue;
                    if ([r[@"val"] intValue] == [curRow[@"val"] intValue]) continue;
                    if ([ids containsObject:r[@"id"]]) continue;
                    if (!best) { best = r; continue; }
                    BOOL rSame = [r[@"type"] isEqual:curRow[@"type"]];
                    BOOL bSame = [best[@"type"] isEqual:curRow[@"type"]];
                    if (rSame != bSame) { if (rSame) best = r; continue; }
                    if ([r[@"val"] intValue] > [best[@"val"] intValue]) best = r;
                }
                if (best) {
                    pickedIdx = si; pickedOld = curId; pickedNew = [best[@"id"] intValue];
                    pickedOldRow = curRow; pickedNewRow = best;
                }
            }
        }
        if (pickedIdx < 0) {
            [out appendFormat:@"[10.4] slotTest: skipped (writeGate=%d listClassOK=%d shared=%d listN=%d ids=%d rows=%lu)\n",
                              writeGate, listOKClass, listShared, listN, nslots, (unsigned long)rows.count];
        } else {
            NSDictionary *oldR = pickedOldRow, *newR = pickedNewRow;
            [out appendFormat:@"[10.4] slotTest: slot=%d ID %d(%@ V=%d T=%d C=%d) -> ID %d(%@ V=%d T=%d C=%d)\n",
                              pickedIdx, pickedOld, oldR[@"attr"], [oldR[@"val"] intValue],
                              [oldR[@"type"] intValue], [oldR[@"color"] intValue],
                              pickedNew, newR[@"attr"], [newR[@"val"] intValue],
                              [newR[@"type"] intValue], [newR[@"color"] intValue]];
            NSMutableArray<NSNumber *> *expected = [NSMutableArray arrayWithArray:ids];
            expected[pickedIdx] = @(pickedNew);
            NSString *preDiff = XYZAdvExpStateDiff(e, rawBefore, levelRawBefore, chgList, ids);
            if (![preDiff isEqualToString:@"none"]) {
                aborted = YES;
                [out appendFormat:@"[10.4] slotTest: skipped (baseline drift=%@; abort writes)\n", preDiff];
            } else {
                XYZTraceC("exp: C set_Item slot=%d id=%d -> %d", pickedIdx, pickedOld, pickedNew);
                BOOL setOK = [XYZI2 setIntListItem:chgList index:pickedIdx value:pickedNew];
                XYZTraceC("exp: C set_Item ret=%d", setOK);
                NSArray<NSNumber *> *after = XYZAdvReadIntList(chgList);
                int32_t nAfter = [XYZI2 listCount:chgList];
                BOOL expOK = [after isEqualToArray:expected] && nAfter == nslots;
                [out appendFormat:@"[10.4] set_Item ok=%d list=%@ listOK=%d count=%d\n",
                                  setOK, after, expOK, nAfter];
                if (!setOK || !expOK) {
                    aborted = YES;
                    BOOL listUnchanged = [after isEqualToArray:ids] && nAfter == nslots;
                    if (listUnchanged)
                        [out appendString:@"[10.4] slot write failed; list unchanged; abort writes\n"];
                    else
                        [out appendString:@"[10.4] slot write failed; list changed; abort writes; final check will restore\n"];
                } else {
                    NSString *ga = XYZAdvExpCallGetEquipmentAttr(eqMgr, mgrClass, e);
                    NSString *side = XYZAdvExpStateDiff(e, rawBefore, levelRawBefore,
                                                        chgList, expected);
                    XYZTraceC("exp: C getter sideEffect=%s", side.UTF8String);
                    [out appendFormat:@"[10.4] after slot write getEquipmentAttribute: %@\n", ga];
                    [out appendFormat:@"[10.4] sideEffectAfterGetter=%@\n", side];
                    XYZTrace(@"exp: C getter %@", ga);

                    XYZTraceC("exp: C restore slot=%d id=%d", pickedIdx, pickedOld);
                    BOOL backOK = [XYZI2 setIntListItem:chgList index:pickedIdx value:pickedOld];
                    XYZTraceC("exp: C restore slot ret=%d", backOK);
                    NSArray<NSNumber *> *restored = XYZAdvReadIntList(chgList);
                    int32_t nRestored = [XYZI2 listCount:chgList];
                    BOOL restoredOK = [restored isEqualToArray:ids] && nRestored == nslots;
                    void *chgPtrAfter = [XYZI2 getObjectMember:e names:@[@"changeAttributeID"] used:NULL];
                    [out appendFormat:@"[10.4] restore slot ok=%d list=%@ listOK=%d count=%d ptrSame=%d\n",
                                      backOK, restored, restoredOK, nRestored, (chgPtrAfter == chgPtrBefore)];
                    if (!backOK || !restoredOK || chgPtrAfter != chgPtrBefore) {
                        aborted = YES;
                        restoreAttemptFailed = YES;
                        XYZTrace(@"exp: slot restore FAILED");
                    } else {
                        [out appendFormat:@"[10.4] after slot restore getEquipmentAttribute: %@\n",
                                          XYZAdvExpCallGetEquipmentAttr(eqMgr, mgrClass, e)];
                        NSString *rSide = XYZAdvExpStateDiff(e, rawBefore, levelRawBefore,
                                                             chgList, chgBefore);
                        [out appendFormat:@"[10.4] stateAfterRestoreGetter=%@\n", rSide];
                        if (![rSide isEqualToString:@"none"]) {
                            NSString *rwhy2 = nil;
                            BOOL rok2 = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore,
                                                            chgList, chgBefore, &rwhy2);
                            [out appendFormat:@"[10.4] second restoreAll ok=%d%@\n", rok2,
                                              rwhy2 ? [NSString stringWithFormat:@" reason=%@", rwhy2] : @""];
                            if (!rok2) { aborted = YES; restoreAttemptFailed = YES; }
                        }
                    }
                }
            }
        }
    } else {
        [out appendString:@"[10.4] slotTest: skipped (previous abort)\n"];
    }

    // [10.5] Targeted read-only extras: all manager methods containing "Attr".
    {
        NSInteger total = 0;
        NSArray<NSString *> *ms = [XYZI2 signaturesOfMethodsOnClass:mgrClass containing:@"Attr"
                                                               limit:20 total:&total];
        [out appendFormat:@"[10.5] manager Attr methods (shown=%lu total=%ld):\n",
                          (unsigned long)ms.count, (long)total];
        for (NSString *s in ms) [out appendFormat:@"  %@\n", s];
    }

    // [10.6] Unconditional final restore + self-check.
    {
        NSString *rwhy = nil;
        BOOL rok = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore, chgList, chgBefore, &rwhy);
        if (!rok) {
            restoreAttemptFailed = YES;
            XYZTrace(@"exp: final restoreAll FAILED: %@", rwhy);
        }
        BOOL attrsSame = YES;
        NSString *firstDiff = @"";
        for (NSString *an in XYZAdvAllEquipAttrNames()) {
            NSData *orig = rawBefore[an];
            if (!orig) continue;
            NSData *now = [XYZI2 rawBytesOfMember:e name:an];
            if (!now || ![now isEqualToData:orig]) {
                attrsSame = NO;
                if (!firstDiff.length) firstDiff = an;
            }
        }
        BOOL levelSame = YES;
        if (levelRawBefore) {
            NSData *now = [XYZI2 rawBytesOfMember:e name:@"Level"];
            levelSame = now && [now isEqualToData:levelRawBefore];
        }
        BOOL listSame = [XYZAdvReadIntList(chgList) isEqualToArray:chgBefore];
        void *chgPtrAfter = [XYZI2 getObjectMember:e names:@[@"changeAttributeID"] used:NULL];
        BOOL ptrSame = (chgPtrAfter == chgPtrBefore);
        NSArray<NSDictionary *> *snapAfter = XYZAdvEquipSnapshot(eqList);
        BOOL snapSame = [snapAfter isEqualToArray:snapBefore];
        BOOL finalOK = attrsSame && levelSame && listSame && ptrSame && snapSame;
        BOOL restoreFailed = !finalOK;
        BOOL unchanged = finalOK;
        [out appendFormat:@"[10.6] final: aborted=%d restoreAttemptFailed=%d attrsRawSame=%d levelRawSame=%d listSame=%d listPtrSame=%d snapSame=%d restoreFailed=%d unchanged=%d%@%@\n",
                          aborted, restoreAttemptFailed, attrsSame, levelSame, listSame, ptrSame,
                          snapSame, restoreFailed, unchanged,
                          firstDiff.length ? @" firstDiff=" : @"", firstDiff.length ? firstDiff : @""];
        if (restoreFailed) {
            XYZTrace(@"exp: FINAL STATE MISMATCH unchanged=0");
            [out appendString:@"还原失败：请立即强制退出游戏，勿切换场景/保存！\n"];
        }
    }
    [out appendFormat:@"(experimentEnd chars=%lu)\n", (unsigned long)(out.length - startLen)];
}
#pragma mark - M1b-1e EquipPersistenceProbe (read-only + B2 L=17 Inc retest)

static NSString *XYZAdvPersistInvokePartSpecia(void *eqMgr, void *mgrClass, void *e,
                                               int32_t level, void *attrList) {
    if (!eqMgr || !mgrClass || !e || !attrList) return @"(missing args)";
    void *params[3] = { e, &level, attrList };
    void *exc = NULL;
    XYZTraceC("persist: call getAttrbuteOfPartWithSpeciaAttr lv=%d", level);
    void *res = [XYZI2 invokeOn:eqMgr class:mgrClass
                         method:"getAttrbuteOfPartWithSpeciaAttr"
                           argc:3 params:params exception:&exc];
    XYZTraceC("persist: ret getAttrbuteOfPartWithSpeciaAttr exc=%d ptr=%p", exc ? 1 : 0, res);
    if (exc || !res) {
        NSString *exs = exc ? [XYZI2 formatIl2CppException:exc maxLength:120] : nil;
        return [NSString stringWithFormat:@"exc=%d res=%p%@", exc ? 1 : 0, res,
                exs.length ? [NSString stringWithFormat:@" err=%@", exs] : @""];
    }
    if (![XYZI2 isArrayObject:res])
        return [NSString stringWithFormat:@"class=%@ (not array)", [XYZI2 classNameOf:res] ?: @"?"];
    return XYZAdvFormatFloatArray(res);
}

static NSString *XYZAdvPersistJoinInts(NSArray<NSNumber *> *a) {
    if (!a) return @"(nil)";
    NSMutableArray<NSString *> *s = [NSMutableArray arrayWithCapacity:a.count];
    for (NSNumber *n in a) [s addObject:[NSString stringWithFormat:@"%d", n.intValue]];
    return [s componentsJoinedByString:@","];
}

static BOOL XYZAdvPersistListLooksObscuredInt(void *list, NSString *declaredType) {
    if (!list) return NO;
    if (!declaredType || ![declaredType containsString:@"List<ObscuredInt>"]) return NO;
    NSString *cn = [XYZI2 classNameOf:list];
    if (!cn || ![cn containsString:@"List"]) return NO;
    int32_t n = [XYZI2 listCount:list];
    if (n < 0) return NO;
    if (n > 0) {
        void *el0 = [XYZI2 listItem:list index:0];
        NSString *ecn = el0 ? [XYZI2 classNameOf:el0] : nil;
        if (!ecn || ![ecn containsString:@"ObscuredInt"]) return NO;
    }
    return YES;
}

static void XYZAdvPersistAppendSaveReadback(NSMutableString *out, void *eqList) {
    void *saveMgr = OXAdvMgr(@"save", @"save_datas");
    if (!saveMgr) { [out appendString:@"[11.5] saveReadback: skipped (no SaveDatas)\n"]; return; }
    void *sc = XYZAdvObjectClass(saveMgr);
    NSArray<NSString *> *ov = [XYZI2 signaturesOfOverloadsNamed:OXAdvMthC(@"read_equip_list") onClass:sc];
    NSString *retTy = [XYZI2 returnTypeNameOfMethodNamed:OXAdvMthC(@"read_equip_list") argc:0 onClass:sc];
    BOOL isSt = [XYZI2 methodIsStatic:sc name:OXAdvMthC(@"read_equip_list") argc:0];
    if (ov.count != 1 || isSt ||
        ![retTy isEqualToString:@"System.Collections.Generic.List<EquipmentData>"]) {
        [out appendFormat:@"[11.5] saveReadback: skipped (overloads=%lu static=%d ret=%@)\n",
                          (unsigned long)ov.count, isSt, retTy ?: @"?"];
        return;
    }
    void *exc = NULL;
    XYZTraceC("persist: call ReadEqList");
    void *res = [XYZI2 invokeOn:saveMgr class:sc method:OXAdvMthC(@"read_equip_list")
                           argc:0 params:NULL exception:&exc];
    XYZTraceC("persist: ret ReadEqList exc=%d ptr=%p", exc ? 1 : 0, res);
    if (exc || !res) {
        [out appendFormat:@"[11.5] saveReadback: exc=%d res=%p\n", exc ? 1 : 0, res];
        return;
    }
    NSString *rcn = [XYZI2 classNameOf:res];
    if (!rcn || ![rcn containsString:@"List"]) {
        [out appendFormat:@"[11.5] saveReadback: class=%@ (not List)\n", rcn ?: @"?"];
        return;
    }
    int32_t scount = [XYZI2 listCount:res];
    if (scount < 0 || scount > 64) {
        [out appendFormat:@"[11.5] saveReadback: listCount=%d (invalid)\n", scount];
        return;
    }
    NSMutableDictionary<NSNumber *, NSValue *> *mgrByUid = [NSMutableDictionary dictionary];
    int32_t mcount = [XYZI2 listCount:eqList];
    if (mcount > 0 && mcount <= 2048) {
        for (int32_t i = 0; i < mcount; i++) {
            void *it = [XYZI2 listItem:eqList index:i];
            if (!it) continue;
            int32_t lv = 0, lmx = 0, q = 0, ie = 0, bt = 0, id = 0;
            int64_t uid = 0;
            if (XYZAdvReadEquipInts(it, &lv, &lmx, &q, &ie, &bt, &uid, &id))
                mgrByUid[@(uid)] = [NSValue valueWithPointer:it];
        }
    }
    [out appendFormat:@"[11.5] saveReadback: count=%d (read-only current persisted view; no Save in probe)\n", scount];
    int32_t lim = MIN(scount, 4);
    for (int32_t i = 0; i < lim; i++) {
        void *it = [XYZI2 listItem:res index:i];
        if (!it) { [out appendString:@"  [null]\n"]; continue; }
        NSString *icn = [XYZI2 classNameOf:it];
        if (!icn || ![icn containsString:@"EquipmentData"]) {
            [out appendFormat:@"  [%d] class=%@ (not EquipmentData)\n", i, icn ?: @"?"];
            continue;
        }
        int32_t lv = 0, lmx = 0, q = 0, ie = 0, bt = 0, id = 0;
        int64_t uid = 0;
        XYZAdvReadEquipInts(it, &lv, &lmx, &q, &ie, &bt, &uid, &id);
        void *chg = [XYZI2 getObjectMember:it names:@[@"changeAttributeID"] used:NULL];
        NSArray<NSNumber *> *ids = XYZAdvReadIntList(chg);
        NSMutableDictionary<NSString *, NSNumber *> *sv = [NSMutableDictionary dictionary];
        int32_t sfails = 0;
        XYZAdvReadEquipAttrs(it, sv, nil, &sfails, NULL);
        NSMutableString *attrs = [NSMutableString string];
        for (NSString *an in XYZAdvAllEquipAttrNames()) {
            if (attrs.length) [attrs appendString:@" "];
            NSNumber *v = sv[an];
            [attrs appendFormat:@"%@=%@", an, v ? [NSString stringWithFormat:@"%.6g", v.doubleValue] : @"?"];
        }
        NSValue *mv = mgrByUid[@(uid)];
        void *mit = mv ? mv.pointerValue : NULL;
        NSMutableString *diff = [NSMutableString string];
        if (mit) {
            NSMutableDictionary<NSString *, NSNumber *> *mvD = [NSMutableDictionary dictionary];
            int32_t mfails = 0;
            XYZAdvReadEquipAttrs(mit, mvD, nil, &mfails, NULL);
            for (NSString *an in XYZAdvAllEquipAttrNames()) {
                NSNumber *a = sv[an], *b = mvD[an];
                if (a && b && a.doubleValue != b.doubleValue) {
                    if (diff.length) [diff appendString:@","];
                    [diff appendFormat:@"%@:%.6g/%.6g", an, a.doubleValue, b.doubleValue];
                }
            }
        }
        NSString *line = [NSString stringWithFormat:
            @"  [%d] ptr=%p uid=%lld id=%d L=%d/%d changeAttr=%@ samePtrAsMgr=%d diffVsMgr=%@ attrs: %@\n",
            i, it, (long long)uid, id, lv, lmx, XYZAdvPersistJoinInts(ids), (mit == it),
            mit ? (diff.length ? diff : @"none") : @"(no same-uid in manager)", attrs];
        XYZTrace(@"persist: saveReadback %@", line);
        [out appendString:line];
    }
}

static void XYZAdvAppendEquipPersistenceProbe(NSMutableString *out, void *eqMgr, void *eqList) {
    NSUInteger startLen = out.length;
    [out appendString:@"\n## 11. EquipPersistenceProbe\n"];
    [out appendString:@"(disabled in formal build: read-only diagnostics; no HPInc/temp writes)\n"];
    [out appendFormat:@"(persistEnd chars=%lu)\n", (unsigned long)(out.length - startLen)];
    return;
    if (!eqMgr || !eqList) {
        [out appendString:@"(no equipment manager/list)\n"];
        [out appendFormat:@"(persistEnd chars=%lu)\n", (unsigned long)(out.length - startLen)];
        return;
    }
    void *mgrClass = XYZAdvObjectClass(eqMgr);
    int32_t count = [XYZI2 listCount:eqList];
    [out appendFormat:@"mgr=%@ listCount=%d\n",
                      [XYZI2 qualifiedClassNameOfClass:mgrClass], count];

    // Unified target: unequipped, 23 attrs readable, HP/HPInc readable,
    // changeAttributeID declared List<ObscuredInt> with 1..6 decodable slots.
    void *e = NULL, *chgList = NULL, *spcList = NULL;
    int32_t eIdx = -1;
    NSString *chgType = nil, *spcType = nil;
    int32_t scan = MIN(count, 64);
    for (int32_t i = 0; i < scan && !e; i++) {
        void *it = [XYZI2 listItem:eqList index:i];
        if (!it) continue;
        int32_t lv = 0, lmx = 0, q = 0, ie = -1, bt = 0, id = 0;
        int64_t uid = 0;
        if (!XYZAdvReadEquipInts(it, &lv, &lmx, &q, &ie, &bt, &uid, &id)) continue;
        if (ie != 0 || bt != 0) continue;
        int32_t fails = 0;
        if (!XYZAdvReadEquipAttrs(it, nil, nil, &fails, NULL) || fails != 0) continue;
        float h = 0, hi = 0;
        if (![XYZI2 readFloatMember:it names:@[@"HP"] value:&h used:NULL] ||
            ![XYZI2 readFloatMember:it names:@[@"HPInc"] value:&hi used:NULL]) continue;
        NSString *ct = [XYZI2 typeNameOfMemberNamed:@"changeAttributeID" on:it];
        void *cl = [XYZI2 getObjectMember:it names:@[@"changeAttributeID"] used:NULL];
        if (!cl || !XYZAdvPersistListLooksObscuredInt(cl, ct)) continue;
        int32_t nslots = [XYZI2 listCount:cl];
        if (nslots < 1 || nslots > 6) continue;
        NSArray<NSNumber *> *tmp = XYZAdvReadIntList(cl);
        if ((int32_t)tmp.count != nslots) continue;
        NSString *st = [XYZI2 typeNameOfMemberNamed:@"specialClearAttribute" on:it];
        void *sp = [XYZI2 getObjectMember:it names:@[@"specialClearAttribute"] used:NULL];
        e = it; eIdx = i; chgList = cl; spcList = sp; chgType = ct; spcType = st;
    }
    if (!e) {
        [out appendString:@"target: none (need unequipped, 23 attrs+HP/HPInc readable, changeAttributeID List<ObscuredInt> 1..6)\n"];
    }

    int32_t eLevel = 0, eLevelMax = 0, eId = 0;
    int64_t eUid = 0;
    NSMutableDictionary<NSString *, NSData *> *rawBefore = [NSMutableDictionary dictionary];
    NSData *levelRawBefore = nil;
    NSArray<NSDictionary *> *snapBefore = nil;
    NSArray<NSNumber *> *chgBefore = nil, *spcBefore = nil;
    void *chgPtrBefore = NULL;
    if (e) {
        int32_t q = 0, ie = 0, bt = 0;
        XYZAdvReadEquipInts(e, &eLevel, &eLevelMax, &q, &ie, &bt, &eUid, &eId);
        rawBefore = XYZAdvExpRawMap(e);
        levelRawBefore = [XYZI2 rawBytesOfMember:e name:@"Level"];
        snapBefore = XYZAdvEquipSnapshot(eqList);
        chgBefore = XYZAdvReadIntList(chgList);
        spcBefore = spcList ? XYZAdvReadIntList(spcList) : @[];
        chgPtrBefore = [XYZI2 getObjectMember:e names:@[@"changeAttributeID"] used:NULL];
        [out appendFormat:@"target: idx=%d ptr=%p uid=%lld id=%d L=%d/%d changeType=%@ changeAttr=%@ spcType=%@ spcList=%@\n",
                          eIdx, e, (long long)eUid, eId, eLevel, eLevelMax,
                          chgType ?: @"?", XYZAdvPersistJoinInts(chgBefore),
                          spcType ?: @"?", XYZAdvPersistJoinInts(spcBefore)];
        [out appendFormat:@"snapshot: rawFields=%lu levelRaw=%luB snapItems=%lu\n",
                          (unsigned long)rawBefore.count, (unsigned long)levelRawBefore.length,
                          (unsigned long)snapBefore.count];
    }

    BOOL aborted = NO;
    BOOL restoreAttemptFailed = NO;
    BOOL speciaBaseGuard = NO;

    // [11.1] getAttrbuteOfPartWithSpeciaAttr guard + calls (read-only).
    if (e) {
        BOOL hasS = [XYZI2 hasMethod:mgrClass name:"getAttrbuteOfPartWithSpeciaAttr" argc:3];
        NSString *sig = [XYZI2 signatureWithNamesOf:mgrClass method:"getAttrbuteOfPartWithSpeciaAttr" argc:3];
        NSArray<NSString *> *ps = [XYZI2 paramClassNamesOf:mgrClass method:"getAttrbuteOfPartWithSpeciaAttr" argc:3];
        void *p0 = [XYZI2 paramClassOf:mgrClass method:"getAttrbuteOfPartWithSpeciaAttr" argc:3 index:0];
        void *p1 = [XYZI2 paramClassOf:mgrClass method:"getAttrbuteOfPartWithSpeciaAttr" argc:3 index:1];
        void *p2 = [XYZI2 paramClassOf:mgrClass method:"getAttrbuteOfPartWithSpeciaAttr" argc:3 index:2];
        void *ec = XYZAdvObjectClass(e);
        void *cc = XYZAdvObjectClass(chgList);
        void *spcClass = spcList ? XYZAdvObjectClass(spcList) : NULL;
        BOOL baseGuard = hasS && ps.count == 3 && p0 && p1 && p2 && ec &&
                         ([XYZI2 class:p0 isAssignableFrom:ec] || p0 == ec) &&
                         [ps[1] containsString:@"Int32"] &&
                         [ps[2] containsString:@"ObscuredInt"] &&
                         p2 && cc && ([XYZI2 class:p2 isAssignableFrom:cc] || p2 == cc);
        speciaBaseGuard = baseGuard;
        BOOL ctlGuard = baseGuard && spcList && spcClass &&
                        ([XYZI2 class:p2 isAssignableFrom:spcClass] || p2 == spcClass);
        [out appendFormat:@"[11.1] specia sig=%@ params=%@ guard=%d ctlGuard=%d\n",
                          sig ?: @"(missing)", ps ?: @[], baseGuard, ctlGuard];
        if (baseGuard) {
            NSString *r1 = XYZAdvPersistInvokePartSpecia(eqMgr, mgrClass, e, eLevel, chgList);
            XYZTrace(@"persist: specia changeAttr L=%d -> %@", eLevel, r1);
            [out appendFormat:@"[11.1] specia(changeAttr, L=%d): %@\n", eLevel, r1];
            if (ctlGuard) {
                NSString *r2 = XYZAdvPersistInvokePartSpecia(eqMgr, mgrClass, e, eLevel, spcList);
                XYZTrace(@"persist: specia specialClear L=%d -> %@", eLevel, r2);
                [out appendFormat:@"[11.1] specia(specialClear, L=%d): %@\n", eLevel, r2];
            } else {
                [out appendString:@"[11.1] specia(specialClear): skipped (no list/guard)\n"];
            }
            NSString *partRef = XYZAdvExpCallPart(eqMgr, mgrClass, e, eLevel, 0);
            NSString *gaRef = XYZAdvExpCallGetEquipmentAttr(eqMgr, mgrClass, e);
            [out appendFormat:@"[11.1] ref part(L=%d): %@; getEquipmentAttribute: %@\n",
                              eLevel, partRef, gaRef];
            NSString *d1 = XYZAdvExpStateDiff(e, rawBefore, levelRawBefore, chgList, chgBefore);
            BOOL spcSame = YES;
            if (spcList && spcBefore)
                spcSame = [XYZAdvReadIntList(spcList) isEqualToArray:spcBefore];
            void *chgPtrNow = [XYZI2 getObjectMember:e names:@[@"changeAttributeID"] used:NULL];
            BOOL ptrSame = (chgPtrNow == chgPtrBefore);
            [out appendFormat:@"[11.1] stateAfter=%@ spcSame=%d chgPtrSame=%d\n", d1, spcSame, ptrSame];
            if (![d1 isEqualToString:@"none"] || !spcSame || !ptrSame) {
                NSString *rwhy = nil;
                BOOL rok = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore, chgList, chgBefore, &rwhy);
                [out appendFormat:@"[11.1] dirty -> restoreAll ok=%d%@; abort further writes\n", rok,
                                  rwhy ? [NSString stringWithFormat:@" reason=%@", rwhy] : @""];
                if (!rok) restoreAttemptFailed = YES;
                aborted = YES;
            }
        }
    }

    // [11.2] Save record structure (read-only metadata).
    {
        void *gsd = OXAdvCls(@"goods_save");
        if (!gsd) {
            [out appendString:@"[11.2] GoodsSaveData: class not found\n"];
        } else {
            NSString *qname = [XYZI2 qualifiedClassNameOfClass:gsd];
            NSString *img = [XYZI2 imageNameOfClass:gsd];
            NSString *fs = [XYZI2 fieldsSummary:gsd] ?: @"";
            NSArray<NSString *> *fl = [fs componentsSeparatedByString:@"\n"];
            NSArray<NSString *> *kws = @[@"HP", @"Attack", @"Attr", @"Level", @"change",
                                         @"Item", @"Quality", @"Part", @"Id", @"Unique",
                                         @"Equip", @"Value", @"Name"];
            NSMutableString *sel = [NSMutableString string];
            NSInteger total = 0, picked = 0;
            for (NSString *ln in fl) {
                if ([ln rangeOfString:@"@"].location == NSNotFound) continue;
                total++;
                BOOL hit = NO;
                for (NSString *kw in kws)
                    if ([ln localizedCaseInsensitiveContainsString:kw]) { hit = YES; break; }
                if (!hit) continue;
                if (sel.length + ln.length + 4 > 900) break;
                [sel appendFormat:@"  %@\n", ln];
                picked++;
            }
            [out appendFormat:@"[11.2] GoodsSaveData qname=%@ image=%@ fieldLines=%ld matched=%ld\n%@",
                              qname ?: @"?", img ?: @"?", (long)total, (long)picked,
                              sel.length ? sel : @"  (no keyword match)\n"];
            if (!sel.length) {
                NSString *tr = fs.length > 900 ? [fs substringToIndex:900] : fs;
                [out appendFormat:@"  fieldsSummary(head): %@\n", tr];
            }
        }
        void *saveMgr = OXAdvMgr(@"save", @"save_datas");
        void *sc = saveMgr ? XYZAdvObjectClass(saveMgr) : NULL;
        [out appendFormat:@"[11.2] SaveDatas=%p class=%@ ReadEquipment/1: %@ ReadEqList/0: %@ static=%d\n",
                          saveMgr, sc ? [XYZI2 qualifiedClassNameOfClass:sc] : @"?",
                          [XYZI2 signatureWithNamesOf:sc method:"ReadEquipment" argc:1] ?: @"(missing)",
                          [XYZI2 signatureWithNamesOf:sc method:OXAdvMthC(@"read_equip_list") argc:0] ?: @"(missing)",
                          sc ? [XYZI2 methodIsStatic:sc name:OXAdvMthC(@"read_equip_list") argc:0] : -1];
        NSInteger total = 0;
        NSArray<NSString *> *ms = sc ? [XYZI2 signaturesOfMethodsOnClass:sc containing:@"Equip"
                                                                    limit:8 total:&total] : @[];
        [out appendFormat:@"[11.2] SaveDatas Equip methods (shown=%lu total=%ld): %@\n",
                          (unsigned long)ms.count, (long)total,
                          [ms componentsJoinedByString:@" | "]];
    }

    // [11.3] B2: Inc retest at an unsampled level (L=17); minimal write + restore.
    if (e) {
        NSString *gateWhy = nil;
        BOOL g5 = XYZAdvCheckWriteGate(&gateWhy);
        BOOL snapOK = (rawBefore.count == (NSUInteger)XYZAdvAllEquipAttrNames().count) &&
                      (levelRawBefore.length == 40);
        BOOL writeGate = g5 && snapOK && !aborted;
        [out appendFormat:@"[11.3] gate: writeGate=%d aborted=%d snapOK=%d%@\n",
                          writeGate, aborted, snapOK,
                          gateWhy ? [NSString stringWithFormat:@" reason=%@", gateWhy] : @""];
        if (!writeGate) {
            [out appendString:@"[11.3] incHP@L17: skipped\n"];
        } else {
            NSString *drift = XYZAdvExpStateDiff(e, rawBefore, levelRawBefore, chgList, chgBefore);
            if (![drift isEqualToString:@"none"]) {
                NSString *rwhy = nil;
                BOOL rok = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore, chgList, chgBefore, &rwhy);
                [out appendFormat:@"[11.3] incHP@L17: skipped (pre-drift=%@; restoreAll ok=%d)\n", drift, rok];
                if (!rok) restoreAttemptFailed = YES;
                aborted = YES;
            } else {
                NSData *origRaw = rawBefore[@"HPInc"];
                float inc0 = 0;
                BOOL rd = [XYZI2 readFloatMember:e names:@[@"HPInc"] value:&inc0 used:NULL];
                NSString *calWhy = nil;
                BOOL calOK = rd && origRaw.length >= 24 &&
                             [XYZI2 checkFloatWriteModel:e name:@"HPInc" reason:&calWhy];
                if (!calOK) {
                    [out appendFormat:@"[11.3] incHP@L17: skipped (cal=%d %@)\n", calOK, calWhy ?: @""];
                } else {
                    float newInc = inc0 > 0 ? inc0 * 2.0f : 1.0f;
                    if (!isfinite(newInc) || newInc > 1e9f) newInc = 1.0f;
                    NSString *rsn = nil;
                    XYZTraceC("persist: B2 write HPInc %.6g -> %.6g", inc0, newInc);
                    BOOL wrote = [XYZI2 writeFloatMember:e name:@"HPInc" value:newInc reason:&rsn];
                    XYZTraceC("persist: B2 write HPInc ret=%d", wrote);
                    if (!wrote) {
                        aborted = YES;
                        [out appendFormat:@"[11.3] incHP@L17: write failed reason=%@ (abort)\n", rsn ?: @"?"];
                    } else {
                        float rb = 0;
                        [XYZI2 readFloatMember:e names:@[@"HPInc"] value:&rb used:NULL];
                        NSDictionary<NSString *, NSData *> *postWrite = XYZAdvExpRawMap(e);
                        NSString *p17 = XYZAdvExpCallPart(eqMgr, mgrClass, e, 17, 0);
                        NSString *s17 = speciaBaseGuard
                            ? XYZAdvPersistInvokePartSpecia(eqMgr, mgrClass, e, 17, chgList)
                            : @"(guard failed)";
                        NSString *side = XYZAdvExpStateDiff(e, postWrite, levelRawBefore, chgList, chgBefore);
                        XYZTrace(@"persist: B2 HPInc %.6g->%.6g part17=%@ specia17=%@ side=%@", inc0, newInc, p17, s17, side);
                        [out appendFormat:@"[11.3] incHP@L17: HPInc %.6g -> %.6g readback=%.6g\n", inc0, newInc, rb];
                        [out appendFormat:@"[11.3] part(L=17)=%@ specia(changeAttr,L=17)=%@\n", p17, s17];
                        [out appendFormat:@"[11.3] sideEffectAfterCalls=%@\n", side];
                        NSString *rwhy = nil;
                        BOOL rok = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore, chgList, chgBefore, &rwhy);
                        [out appendFormat:@"[11.3] restoreAll ok=%d%@\n", rok,
                                          rwhy ? [NSString stringWithFormat:@" reason=%@", rwhy] : @""];
                        if (!rok) { aborted = YES; restoreAttemptFailed = YES; }
                        else {
                            // Diagnostic only: re-call L=17 after restore; values do NOT set flags.
                            NSString *p17b = XYZAdvExpCallPart(eqMgr, mgrClass, e, 17, 0);
                            NSString *s17b = speciaBaseGuard
                                ? XYZAdvPersistInvokePartSpecia(eqMgr, mgrClass, e, 17, chgList)
                                : @"(guard failed)";
                            XYZTrace(@"persist: B2 afterRestore part17=%@ specia17=%@", p17b, s17b);
                            [out appendFormat:@"[11.3] afterRestore part(L=17)=%@ specia(L=17)=%@ (diagnostic only)\n",
                                              p17b, s17b];
                            NSString *rSide = XYZAdvExpStateDiff(e, rawBefore, levelRawBefore, chgList, chgBefore);
                            [out appendFormat:@"[11.3] stateAfterRestore=%@\n", rSide];
                            if (![rSide isEqualToString:@"none"]) {
                                NSString *rwhy2 = nil;
                                BOOL rok2 = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore, chgList, chgBefore, &rwhy2);
                                [out appendFormat:@"[11.3] second restoreAll ok=%d%@\n", rok2,
                                                  rwhy2 ? [NSString stringWithFormat:@" reason=%@", rwhy2] : @""];
                                if (!rok2) restoreAttemptFailed = YES;
                            }
                        }
                    }
                }
            }
        }
    }

    // [11.4] Method name inventories (compact).
    {
        NSArray<NSString *> *mnames = [XYZI2 methodNamesOfClass:mgrClass containing:nil];
        NSMutableString *s = [NSMutableString string];
        NSUInteger lim = MIN(mnames.count, (NSUInteger)120);
        for (NSUInteger i = 0; i < lim; i++) {
            NSString *nm = mnames[i];
            if (s.length + nm.length + 2 > 800) { [s appendFormat:@"…(+%lu)", (unsigned long)(mnames.count - i)]; break; }
            if (s.length) [s appendString:@", "];
            [s appendString:nm];
        }
        [out appendFormat:@"[11.4] EquipMgr methods total=%lu: %@\n",
                          (unsigned long)mnames.count, s];
        void *eqClass = XYZAdvObjectClass(e);
        if (eqClass) {
            NSArray<NSString *> *en = [XYZI2 methodNamesOfClass:eqClass containing:nil];
            NSMutableString *es = [NSMutableString string];
            NSUInteger elim = MIN(en.count, (NSUInteger)40);
            for (NSUInteger i = 0; i < elim; i++) {
                NSString *nm = en[i];
                if (es.length + nm.length + 2 > 400) { [es appendFormat:@"…(+%lu)", (unsigned long)(en.count - i)]; break; }
                if (es.length) [es appendString:@", "];
                [es appendString:nm];
            }
            [out appendFormat:@"[11.4] EquipmentData methods total=%lu: %@\n",
                              (unsigned long)en.count, es];
        }
    }

    // [11.5] Read-only persisted save view (tail of read-only part).
    XYZTraceC("persist: ReadEqList begin");
    XYZAdvPersistAppendSaveReadback(out, eqList);
    XYZTraceC("persist: ReadEqList done");

    // [11.6] Unconditional final restore + 5-item self-check.
    {
        NSString *rwhy = nil;
        BOOL rok = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore, chgList, chgBefore, &rwhy);
        if (!rok) { restoreAttemptFailed = YES; XYZTrace(@"persist: final restoreAll FAILED: %@", rwhy); }
        BOOL attrsSame = YES;
        NSString *firstDiff = @"";
        if (e) {
            for (NSString *an in XYZAdvAllEquipAttrNames()) {
                NSData *orig = rawBefore[an];
                if (!orig) continue;
                NSData *now = [XYZI2 rawBytesOfMember:e name:an];
                if (!now || ![now isEqualToData:orig]) {
                    attrsSame = NO;
                    if (!firstDiff.length) firstDiff = an;
                }
            }
        }
        BOOL levelSame = YES;
        if (e && levelRawBefore) {
            NSData *now = [XYZI2 rawBytesOfMember:e name:@"Level"];
            levelSame = now && [now isEqualToData:levelRawBefore];
        }
        BOOL listSame = YES, spcSame = YES, ptrSame = YES;
        if (e) {
            listSame = chgBefore ? [XYZAdvReadIntList(chgList) isEqualToArray:chgBefore] : YES;
            spcSame = (spcList && spcBefore) ? [XYZAdvReadIntList(spcList) isEqualToArray:spcBefore] : YES;
            void *chgPtrNow = [XYZI2 getObjectMember:e names:@[@"changeAttributeID"] used:NULL];
            ptrSame = (chgPtrNow == chgPtrBefore);
        }
        BOOL snapSame = YES;
        if (snapBefore) {
            NSArray<NSDictionary *> *snapAfter = XYZAdvEquipSnapshot(eqList);
            snapSame = [snapAfter isEqualToArray:snapBefore];
        }
        BOOL finalOK = attrsSame && levelSame && listSame && spcSame && ptrSame && snapSame;
        BOOL restoreFailed = !finalOK;
        [out appendFormat:@"[11.6] final: aborted=%d restoreAttemptFailed=%d attrsRawSame=%d levelRawSame=%d listSame=%d spcSame=%d listPtrSame=%d snapSame=%d restoreFailed=%d unchanged=%d%@%@\n",
                          aborted, restoreAttemptFailed, attrsSame, levelSame, listSame, spcSame,
                          ptrSame, snapSame, restoreFailed, finalOK,
                          firstDiff.length ? @" firstDiff=" : @"", firstDiff.length ? firstDiff : @""];
        if (restoreFailed) {
            XYZTrace(@"persist: FINAL STATE MISMATCH unchanged=0");
            [out appendString:@"还原失败：请立即强制退出游戏，勿切换场景/保存！\n"];
        }
    }
    [out appendFormat:@"(persistEnd chars=%lu)\n", (unsigned long)(out.length - startLen)];
}
#pragma mark - M1b-1f EquipDeepProbe (read-only: GoodsSaveData/AttributeSaveData/SaveDatas/specia/GetRange)

static NSArray<NSDictionary *> *XYZAdvDeepParseFields(void *klass, BOOL includeStatic) {
    NSMutableArray<NSDictionary *> *arr = [NSMutableArray array];
    if (!klass) return arr;
    NSString *fs = [XYZI2 fieldsSummary:klass] ?: @"";
    for (NSString *raw in [fs componentsSeparatedByString:@"\n"]) {
        if ([raw rangeOfString:@" @"].location == NSNotFound) continue;
        NSString *ln = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        BOOL isStatic = [ln containsString:@"[static]"];
        if (isStatic && !includeStatic) continue;
        NSRange atR = [ln rangeOfString:@" @"];
        if (atR.location == NSNotFound) continue;
        NSString *left = [ln substringToIndex:atR.location];
        NSRange br = [left rangeOfString:@" ["];
        if (br.location != NSNotFound) left = [left substringToIndex:br.location];
        left = [left stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSRange colon = [ln rangeOfString:@" : "];
        NSString *type = colon.location != NSNotFound ? [ln substringFromIndex:colon.location + 3] : @"?";
        if (left.length) [arr addObject:@{@"name": left, @"type": type, @"static": @(isStatic)}];
        if (arr.count >= 160) break;
    }
    return arr;
}

static NSString *XYZAdvDeepCapString(NSString *s, NSUInteger cap) {
    if (!s) return @"";
    NSString *t = [s stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    t = [t stringByReplacingOccurrencesOfString:@"\r" withString:@" "];
    return t.length > cap ? [t substringToIndex:cap] : t;
}

static NSString *XYZAdvDeepValueOfField(void *obj, NSDictionary *fd) {
    NSString *name = fd[@"name"], *type = fd[@"type"];
    if (!obj || !name) return @"(skip)";
    if ([type containsString:@"String"]) {
        void *sv = [XYZI2 fieldObjectNamed:name on:obj];
        if (!sv) return @"?";
        NSString *scn = [XYZI2 classNameOf:sv];
        if (!scn || ![scn containsString:@"String"]) return @"?";
        uint32_t len = [XYZI2 lengthOfIl2CppString:sv];
        NSString *pre = [XYZI2 stringPrefixOfIl2Cpp:sv maxLength:40] ?: @"";
        return [NSString stringWithFormat:@"\"%@\"(len=%u)", XYZAdvDeepCapString(pre, 40), len];
    }
    if ([type containsString:@"Single"] || [type containsString:@"Double"] || [type containsString:@"Float"]) {
        float f = 0;
        if ([XYZI2 readFloatMember:obj names:@[name] value:&f used:NULL])
            return [NSString stringWithFormat:@"%.6g", f];
        return @"?";
    }
    if ([type containsString:@"Int64"]) {
        int64_t v = 0;
        if ([XYZI2 readInt64Member:obj names:@[name] value:&v used:NULL])
            return [NSString stringWithFormat:@"%lld", (long long)v];
        return @"?";
    }
    if ([type containsString:@"Int"] || [type containsString:@"Boolean"] || [type containsString:@"Byte"]) {
        int32_t v = 0;
        if ([XYZI2 readIntMember:obj names:@[name] value:&v used:NULL])
            return [NSString stringWithFormat:@"%d", v];
        return @"?";
    }
    return @"(skip)";
}

static NSArray<NSDictionary *> *XYZAdvDeepAttrSaveFields(void *list) {
    if (!list) return @[];
    NSString *cn = [XYZI2 classNameOf:list];
    if (!cn || ![cn containsString:@"List"]) return @[];
    int32_t n = [XYZI2 listCount:list];
    if (n <= 0 || n > 1024) return @[];
    void *el = [XYZI2 listItem:list index:0];
    NSString *ecn = el ? [XYZI2 classNameOf:el] : nil;
    if (!ecn || ![ecn containsString:@"AttributeSaveData"]) return @[];
    return XYZAdvDeepParseFields(XYZAdvObjectClass(el), NO);
}

static void XYZAdvDeepAppendAttrList(NSMutableString *out, NSString *label, void *list,
                                     NSArray<NSDictionary *> *asdFields, NSUInteger *budget) {
    if (!list) {
        [out appendFormat:@"  %@=(null)\n", label];
        return;
    }
    NSString *cn = [XYZI2 classNameOf:list];
    if (!cn || ![cn containsString:@"List"]) {
        [out appendFormat:@"  %@: class=%@ (not List)\n", label, cn ?: @"?"];
        return;
    }
    int32_t n = [XYZI2 listCount:list];
    if (n < 0 || n > 1024) {
        [out appendFormat:@"  %@: listCount=%d (invalid)\n", label, n];
        return;
    }
    NSMutableString *s = [NSMutableString stringWithFormat:@"  %@: count=%d", label, n];
    int32_t lim = MIN(n, 4);
    for (int32_t i = 0; i < lim; i++) {
        void *el = [XYZI2 listItem:list index:i];
        XYZTraceC("deep: %s[%d] ptr=%p", label.UTF8String, i, el);
        if (!el) { [s appendFormat:@" [%d]=null", i]; continue; }
        NSString *ecn = [XYZI2 classNameOf:el];
        if (!ecn || ![ecn containsString:@"AttributeSaveData"]) {
            [s appendFormat:@" [%d]class=%@", i, ecn ?: @"?"];
            continue;
        }
        NSMutableString *es = [NSMutableString string];
        NSInteger fc = 0;
        for (NSDictionary *fd in asdFields) {
            if (fc >= 10) break;
            NSString *v = XYZAdvDeepValueOfField(el, fd);
            if ([v isEqualToString:@"(skip)"]) continue;
            if (es.length) [es appendString:@" "];
            [es appendFormat:@"%@=%@", fd[@"name"], v];
            fc++;
        }
        [s appendFormat:@" [%d]{%@}", i, es];
        if (budget && s.length > 500) break;
    }
    if (n > lim) [s appendFormat:@" …(+%d)", n - lim];
    NSString *line = [s stringByAppendingString:@"\n"];
    XYZTrace(@"deep: %@", line);
    [out appendString:line];
}

static void XYZAdvDeepDumpGoods(NSMutableString *out, void *g,
                                NSArray<NSDictionary *> *asdFields, NSUInteger *budget) {
    if (!g) return;
    int32_t id = 0, lv = 0, q = 0;
    int64_t uid = 0;
    [XYZI2 readIntMember:g names:@[@"ID"] value:&id used:NULL];
    [XYZI2 readIntMember:g names:@[@"Level"] value:&lv used:NULL];
    [XYZI2 readIntMember:g names:@[@"Quality"] value:&q used:NULL];
    [XYZI2 readInt64Member:g names:@[@"UniqueId"] value:&uid used:NULL];
    NSString *line = [NSString stringWithFormat:@"  Goods ID=%d Level=%d Quality=%d UniqueId=%lld\n",
                      id, lv, q, (long long)uid];
    XYZTrace(@"deep: %@", line);
    [out appendString:line];
    void *attr = [XYZI2 getObjectMember:g names:@[@"Attribute"] used:NULL];
    NSString *spFld = OXAdvFld(@"specia_attr");
    void *spca = spFld.length ? [XYZI2 getObjectMember:g names:@[spFld] used:NULL] : NULL;
    NSUInteger before = out.length;
    XYZAdvDeepAppendAttrList(out, @"Attribute", attr, asdFields, budget);
    if (out.length - before < 1400)
        XYZAdvDeepAppendAttrList(out, @"SpecAttr", spca, asdFields, budget);
    else
        [out appendString:@"  SpecAttr: skipped (budget)\n"];
}

static void *XYZAdvDeepGetRange(void *list, int32_t start, int32_t count, NSString **why) {
    if (why) *why = nil;
    if (!list || !why) return NULL;
    void *klass = XYZAdvObjectClass(list);
    NSArray<NSString *> *ov = [XYZI2 signaturesOfOverloadsNamed:"GetRange" onClass:klass];
    if (ov.count != 1 || [XYZI2 methodIsStatic:klass name:"GetRange" argc:2]) {
        *why = @"GetRange guard: overload";
        return NULL;
    }
    NSArray<NSString *> *ps = [XYZI2 paramClassNamesOf:klass method:"GetRange" argc:2];
    NSString *rt = [XYZI2 returnTypeNameOfMethodNamed:"GetRange" argc:2 onClass:klass];
    if (ps.count != 2 || ![ps[0] containsString:@"Int32"] || ![ps[1] containsString:@"Int32"] ||
        ![rt containsString:@"List"]) {
        *why = @"GetRange guard: sig";
        return NULL;
    }
    int32_t s = start, c = count;
    void *params[2] = { &s, &c };
    void *exc = NULL;
    XYZTraceC("deep: call GetRange(%d,%d)", start, count);
    void *sub = [XYZI2 invokeOn:list class:klass method:"GetRange" argc:2 params:params exception:&exc];
    XYZTraceC("deep: ret GetRange exc=%d ptr=%p", exc ? 1 : 0, sub);
    if (exc || !sub) {
        NSString *exs = exc ? [XYZI2 formatIl2CppException:exc maxLength:120] : nil;
        *why = [NSString stringWithFormat:@"exc=%d %@", exc ? 1 : 0, exs ?: @""];
        return NULL;
    }
    NSString *cn = [XYZI2 classNameOf:sub];
    if (!cn || ![cn containsString:@"List"]) { *why = @"GetRange result not List"; return NULL; }
    int32_t n = [XYZI2 listCount:sub];
    if (n != count) { *why = [NSString stringWithFormat:@"GetRange count=%d want=%d", n, count]; return NULL; }
    if (n > 0) {
        void *e0 = [XYZI2 listItem:sub index:0];
        NSString *ecn = e0 ? [XYZI2 classNameOf:e0] : nil;
        if (!ecn || ![ecn containsString:@"ObscuredInt"]) { *why = @"GetRange elem not ObscuredInt"; return NULL; }
    }
    return sub;
}

static void XYZAdvAppendEquipDeepProbe(NSMutableString *out, void *eqMgr, void *eqList) {
    NSUInteger startLen = out.length;
    [out appendString:@"\n## 12. EquipDeepProbe\n"];
    [out appendString:@"(M1b-1f read-only: GoodsSaveData/AttributeSaveData/SaveDatas fields, specia+GetRange, method signatures; no writes/Save)\n"];
    if (!eqMgr || !eqList) {
        [out appendString:@"(no equipment manager/list)\n"];
        [out appendFormat:@"(deepEnd chars=%lu)\n", (unsigned long)(out.length - startLen)];
        return;
    }
    void *mgrClass = XYZAdvObjectClass(eqMgr);
    int32_t count = [XYZI2 listCount:eqList];

    // Pick same unified target as ## 11 (unequipped, 23 attrs+HP/HPInc readable, List<ObscuredInt> 1..6).
    void *e = NULL, *chgList = NULL, *spcList = NULL;
    int32_t eIdx = -1;
    NSString *chgType = nil, *spcType = nil;
    int32_t scan = MIN(count, 64);
    for (int32_t i = 0; i < scan && !e; i++) {
        void *it = [XYZI2 listItem:eqList index:i];
        if (!it) continue;
        int32_t lv = 0, lmx = 0, q = 0, ie = -1, bt = 0, id = 0;
        int64_t uid = 0;
        if (!XYZAdvReadEquipInts(it, &lv, &lmx, &q, &ie, &bt, &uid, &id)) continue;
        if (ie != 0 || bt != 0) continue;
        int32_t fails = 0;
        if (!XYZAdvReadEquipAttrs(it, nil, nil, &fails, NULL) || fails != 0) continue;
        float h = 0, hi = 0;
        if (![XYZI2 readFloatMember:it names:@[@"HP"] value:&h used:NULL] ||
            ![XYZI2 readFloatMember:it names:@[@"HPInc"] value:&hi used:NULL]) continue;
        NSString *ct = [XYZI2 typeNameOfMemberNamed:@"changeAttributeID" on:it];
        void *cl = [XYZI2 getObjectMember:it names:@[@"changeAttributeID"] used:NULL];
        if (!cl || !XYZAdvPersistListLooksObscuredInt(cl, ct)) continue;
        int32_t nslots = [XYZI2 listCount:cl];
        if (nslots < 1 || nslots > 6) continue;
        NSArray<NSNumber *> *tmp = XYZAdvReadIntList(cl);
        if ((int32_t)tmp.count != nslots) continue;
        NSString *st = [XYZI2 typeNameOfMemberNamed:@"specialClearAttribute" on:it];
        void *sp = [XYZI2 getObjectMember:it names:@[@"specialClearAttribute"] used:NULL];
        e = it; eIdx = i; chgList = cl; spcList = sp; chgType = ct; spcType = st;
    }
    int32_t eLevel = 0, eLevelMax = 0, eId = 0;
    int64_t eUid = 0;
    NSMutableDictionary<NSString *, NSData *> *rawBefore = [NSMutableDictionary dictionary];
    NSData *levelRawBefore = nil;
    NSArray<NSDictionary *> *snapBefore = nil;
    NSArray<NSNumber *> *chgBefore = nil, *spcBefore = nil;
    void *chgPtrBefore = NULL;
    if (e) {
        int32_t q = 0, ie = 0, bt = 0;
        XYZAdvReadEquipInts(e, &eLevel, &eLevelMax, &q, &ie, &bt, &eUid, &eId);
        rawBefore = XYZAdvExpRawMap(e);
        levelRawBefore = [XYZI2 rawBytesOfMember:e name:@"Level"];
        snapBefore = XYZAdvEquipSnapshot(eqList);
        chgBefore = XYZAdvReadIntList(chgList);
        spcBefore = spcList ? XYZAdvReadIntList(spcList) : @[];
        chgPtrBefore = [XYZI2 getObjectMember:e names:@[@"changeAttributeID"] used:NULL];
        [out appendFormat:@"target: idx=%d uid=%lld id=%d L=%d/%d changeAttr=%@ spc=%@\n",
                          eIdx, (long long)eUid, eId, eLevel, eLevelMax,
                          XYZAdvPersistJoinInts(chgBefore), XYZAdvPersistJoinInts(spcBefore)];
    } else {
        [out appendString:@"target: none\n"];
    }

    // [12.1] Class structures.
    {
        void *gsd = OXAdvCls(@"goods_save");
        if (!gsd) {
            [out appendString:@"[12.1] GoodsSaveData class not found\n"];
        } else {
            NSString *fs = [XYZI2 fieldsSummary:gsd] ?: @"";
            NSString *line = [NSString stringWithFormat:@"[12.1] GoodsSaveData qname=%@ image=%@\n%@\n",
                              [XYZI2 qualifiedClassNameOfClass:gsd], [XYZI2 imageNameOfClass:gsd],
                              XYZAdvDeepCapString(fs, 700)];
            XYZTrace(@"deep: %@", line);
            [out appendString:line];
        }
        void *asd = OXAdvCls(@"attr_save");
        if (asd) {
            NSString *fs = [XYZI2 fieldsSummary:asd] ?: @"";
            NSString *line = [NSString stringWithFormat:@"[12.1] AttributeSaveData qname=%@ image=%@\n%@\n",
                              [XYZI2 qualifiedClassNameOfClass:asd], [XYZI2 imageNameOfClass:asd],
                              XYZAdvDeepCapString(fs, 700)];
            XYZTrace(@"deep: %@", line);
            [out appendString:line];
        } else {
            [out appendString:@"[12.1] AttributeSaveData class not found by short name (will report from instance)\n"];
        }
    }

    BOOL aborted = NO;
    BOOL restoreAttemptFailed = NO;

    // [12.2] SaveDatas instance/static fields: find real GoodsSaveData and its AttributeSaveData contents.
    {
        void *saveMgr = OXAdvMgr(@"save", @"save_datas");
        if (!saveMgr) {
            [out appendString:@"[12.2] SaveDatas not found\n"];
        } else {
            void *sc = XYZAdvObjectClass(saveMgr);
            NSArray<NSDictionary *> *fields = XYZAdvDeepParseFields(sc, NO);
            NSMutableString *fl = [NSMutableString string];
            NSUInteger flim = MIN(fields.count, (NSUInteger)60);
            for (NSUInteger i = 0; i < flim; i++) {
                NSDictionary *fd = fields[i];
                if (fl.length + [fd[@"name"] length] + [fd[@"type"] length] + 6 > 600) {
                    [fl appendFormat:@"…(+%lu)", (unsigned long)(fields.count - i)];
                    break;
                }
                if (fl.length) [fl appendString:@"; "];
                [fl appendFormat:@"%@:%@", fd[@"name"], fd[@"type"]];
            }
            [out appendFormat:@"[12.2] SaveDatas fields(non-static=%lu): %@\n",
                              (unsigned long)fields.count, fl];
            NSArray<NSString *> *mnames = [XYZI2 methodNamesOfClass:sc containing:nil];
            NSMutableString *mn = [NSMutableString string];
            NSUInteger ml = MIN(mnames.count, (NSUInteger)120);
            for (NSUInteger i = 0; i < ml; i++) {
                NSString *nm = mnames[i];
                if (mn.length + nm.length + 2 > 700) {
                    [mn appendFormat:@"…(+%lu)", (unsigned long)(mnames.count - i)];
                    break;
                }
                if (mn.length) [mn appendString:@","];
                [mn appendString:nm];
            }
            [out appendFormat:@"[12.2] SaveDatas methods(total=%lu): %@\n",
                              (unsigned long)mnames.count, mn];

            NSArray<NSDictionary *> *asdFields = nil;
            BOOL foundGoods = NO;
            NSInteger printedFields = 0;
            NSUInteger budget = 1800;
            for (NSDictionary *fd in fields) {
                if (printedFields >= 20 || budget == 0) break;
                NSString *name = fd[@"name"], *type = fd[@"type"];
                if ([type containsString:@"Int"] || [type containsString:@"Single"] ||
                    [type containsString:@"Double"] || [type containsString:@"Boolean"] ||
                    [type containsString:@"Byte"] || [type containsString:@"Char"]) continue;
                void *v = [XYZI2 fieldObjectNamed:name on:saveMgr];
                if (!v) continue;
                NSString *cn = [XYZI2 classNameOf:v];
                if (!cn) continue;
                printedFields++;
                NSMutableString *s = [NSMutableString stringWithFormat:@"  %@: %@ -> %@", name, type, cn];
                if ([cn containsString:@"String"]) {
                    uint32_t len = [XYZI2 lengthOfIl2CppString:v];
                    NSString *pre = [XYZI2 stringPrefixOfIl2Cpp:v maxLength:120] ?: @"";
                    [s appendFormat:@" len=%u text=%@", len, XYZAdvDeepCapString(pre, 120)];
                } else if ([cn containsString:@"List"]) {
                    int32_t n = [XYZI2 listCount:v];
                    [s appendFormat:@" count=%d", n];
                    if (n > 0 && n <= 1024) {
                        void *it0 = [XYZI2 listItem:v index:0];
                        NSString *ecn = it0 ? [XYZI2 classNameOf:it0] : nil;
                        [s appendFormat:@" item0=%@", ecn ?: @"?"];
                        if (ecn && [ecn containsString:@"GoodsSaveData"]) {
                            foundGoods = YES;
                            NSString *line = [s stringByAppendingString:@"\n"];
                            XYZTrace(@"deep: %@", line);
                            [out appendString:line];
                            if (!asdFields) {
                                void *attr = [XYZI2 getObjectMember:it0 names:@[@"Attribute"] used:NULL];
                                asdFields = XYZAdvDeepAttrSaveFields(attr);
                                if (asdFields.count == 0) {
                                    NSString *spFld = OXAdvFld(@"specia_attr");
                                    void *sp = spFld.length ? [XYZI2 getObjectMember:it0 names:@[spFld] used:NULL] : NULL;
                                    asdFields = XYZAdvDeepAttrSaveFields(sp);
                                }
                                if (asdFields.count) {
                                    NSMutableString *af = [NSMutableString string];
                                    for (NSDictionary *afd in asdFields)
                                        [af appendFormat:@" %@:%@", afd[@"name"], afd[@"type"]];
                                    [out appendFormat:@"  AttributeSaveData fields(%lu):%@\n",
                                                      (unsigned long)asdFields.count, af];
                                }
                            }
                            int32_t glim = MIN(n, 2);
                            for (int32_t gi = 0; gi < glim; gi++) {
                                void *g = [XYZI2 listItem:v index:gi];
                                XYZTraceC("deep: goods[%d] ptr=%p", gi, g);
                                if (!g || budget == 0) continue;
                                NSUInteger b0 = out.length;
                                XYZAdvDeepDumpGoods(out, g, asdFields, &budget);
                                NSUInteger used = out.length - b0;
                                budget = used >= budget ? 0 : budget - used;
                            }
                            continue;
                        }
                    }
                }
                NSString *line = [s stringByAppendingString:@"\n"];
                XYZTrace(@"deep: %@", line);
                [out appendString:line];
            }
            // One-layer wrapper scan if still not found (depth <= 1).
            if (!foundGoods) {
                NSInteger wrappers = 0;
                for (NSDictionary *fd in fields) {
                    if (wrappers >= 4 || foundGoods) break;
                    NSString *type = fd[@"type"];
                    if ([type containsString:@"String"] || [type containsString:@"List"] ||
                        [type containsString:@"Int"] || [type containsString:@"Single"] ||
                        [type containsString:@"Double"] || [type containsString:@"Boolean"] ||
                        [type containsString:@"Byte"] || [type containsString:@"Char"] ||
                        [type containsString:@"Dictionary"]) continue;
                    void *w = [XYZI2 fieldObjectNamed:fd[@"name"] on:saveMgr];
                    if (!w) continue;
                    NSString *wcn = [XYZI2 classNameOf:w];
                    if (!wcn || [wcn containsString:@"String"] || [wcn containsString:@"List"]) continue;
                    wrappers++;
                    NSArray<NSDictionary *> *wfields = XYZAdvDeepParseFields(XYZAdvObjectClass(w), NO);
                    NSInteger wc = 0;
                    for (NSDictionary *wfd in wfields) {
                        if (wc++ >= 20 || foundGoods) break;
                        NSString *wtype = wfd[@"type"];
                        if (![wtype containsString:@"List"] && ![wtype containsString:@"GoodsSaveData"]) continue;
                        void *v = [XYZI2 getObjectMember:w names:@[wfd[@"name"]] used:NULL];
                        if (!v) continue;
                        NSString *vcn = [XYZI2 classNameOf:v];
                        if (!vcn || ![vcn containsString:@"List"]) continue;
                        int32_t n = [XYZI2 listCount:v];
                        if (n <= 0 || n > 1024) continue;
                        void *it0 = [XYZI2 listItem:v index:0];
                        NSString *ecn = it0 ? [XYZI2 classNameOf:it0] : nil;
                        if (!ecn || ![ecn containsString:@"GoodsSaveData"]) continue;
                        foundGoods = YES;
                        NSString *line = [NSString stringWithFormat:@"  %@.%@ -> List count=%d item0=%@\n",
                                          fd[@"name"], wfd[@"name"], n, ecn];
                        XYZTrace(@"deep: %@", line);
                        [out appendString:line];
                        if (!asdFields) {
                            void *attr = [XYZI2 getObjectMember:it0 names:@[@"Attribute"] used:NULL];
                            asdFields = XYZAdvDeepAttrSaveFields(attr);
                        }
                        for (int32_t gi = 0; gi < MIN(n, 2); gi++) {
                            void *g = [XYZI2 listItem:v index:gi];
                            if (g) XYZAdvDeepDumpGoods(out, g, asdFields, &budget);
                        }
                    }
                }
            }
            // Fallback: static fields if no instance GoodsSaveData found.
            if (!foundGoods) {
                NSArray<NSDictionary *> *sfields = XYZAdvDeepParseFields(sc, YES);
                NSInteger tried = 0;
                for (NSDictionary *fd in sfields) {
                    if (![fd[@"static"] boolValue]) continue;
                    if (tried++ >= 40) break;
                    NSString *type = fd[@"type"];
                    if (![type containsString:@"List"] && ![type containsString:@"GoodsSaveData"]) continue;
                    void *v = [XYZI2 staticMemberOfClass:sc names:@[fd[@"name"]] used:NULL];
                    if (!v) continue;
                    NSString *cn = [XYZI2 classNameOf:v];
                    if (!cn || ![cn containsString:@"List"]) continue;
                    int32_t n = [XYZI2 listCount:v];
                    if (n <= 0 || n > 1024) continue;
                    void *it0 = [XYZI2 listItem:v index:0];
                    NSString *ecn = it0 ? [XYZI2 classNameOf:it0] : nil;
                    if (ecn && [ecn containsString:@"GoodsSaveData"]) {
                        foundGoods = YES;
                        NSString *line = [NSString stringWithFormat:@"  [static] %@: %@ count=%d item0=%@\n",
                                          fd[@"name"], cn, n, ecn];
                        XYZTrace(@"deep: %@", line);
                        [out appendString:line];
                        if (!asdFields) {
                            void *attr = [XYZI2 getObjectMember:it0 names:@[@"Attribute"] used:NULL];
                            asdFields = XYZAdvDeepAttrSaveFields(attr);
                        }
                        for (int32_t gi = 0; gi < MIN(n, 2); gi++) {
                            void *g = [XYZI2 listItem:v index:gi];
                            if (g) XYZAdvDeepDumpGoods(out, g, asdFields, &budget);
                        }
                        break;
                    }
                }
            }
            if (!foundGoods)
                [out appendString:@"  (no GoodsSaveData list found in SaveDatas instance fields or static fields)\n"];
            [out appendFormat:@"  [12.2] printedFields=%ld\n", (long)printedFields];
        }
    }

    // [12.3] specia + GetRange per-slot/single probing (read-only).
    if (e) {
        BOOL hasS = [XYZI2 hasMethod:mgrClass name:"getAttrbuteOfPartWithSpeciaAttr" argc:3];
        NSArray<NSString *> *ps = [XYZI2 paramClassNamesOf:mgrClass method:"getAttrbuteOfPartWithSpeciaAttr" argc:3];
        void *p0 = [XYZI2 paramClassOf:mgrClass method:"getAttrbuteOfPartWithSpeciaAttr" argc:3 index:0];
        void *p2 = [XYZI2 paramClassOf:mgrClass method:"getAttrbuteOfPartWithSpeciaAttr" argc:3 index:2];
        void *ec = XYZAdvObjectClass(e);
        void *cc = XYZAdvObjectClass(chgList);
        BOOL speciaGuard = hasS && ps.count == 3 && p0 && p2 && ec && cc &&
                           ([XYZI2 class:p0 isAssignableFrom:ec] || p0 == ec) &&
                           [ps[1] containsString:@"Int32"] && [ps[2] containsString:@"ObscuredInt"] &&
                           ([XYZI2 class:p2 isAssignableFrom:cc] || p2 == cc);
        void *lclass = XYZAdvObjectClass(chgList);
        NSArray<NSString *> *gov = [XYZI2 signaturesOfOverloadsNamed:"GetRange" onClass:lclass];
        NSString *grt = [XYZI2 returnTypeNameOfMethodNamed:"GetRange" argc:2 onClass:lclass];
        NSArray<NSString *> *gps = [XYZI2 paramClassNamesOf:lclass method:"GetRange" argc:2];
        BOOL rangeGuard = (gov.count == 1) && ![XYZI2 methodIsStatic:lclass name:"GetRange" argc:2] &&
                          gps.count == 2 && [gps[0] containsString:@"Int32"] &&
                          [gps[1] containsString:@"Int32"] && [grt containsString:@"List"];
        int32_t nslots = [XYZI2 listCount:chgList];
        [out appendFormat:@"[12.3] speciaGuard=%d rangeGuard=%d nslots=%d\n", speciaGuard, rangeGuard, nslots];
        if (speciaGuard && rangeGuard && nslots >= 1 && nslots <= 6) {
            int calls = 0;
            // singles first
            for (int32_t i = 0; i < nslots && calls < 12 && !aborted; i++) {
                NSString *why = nil;
                void *sub = XYZAdvDeepGetRange(chgList, i, 1, &why);
                if (!sub) {
                    NSString *line = [NSString stringWithFormat:@"  single[%d] GetRange failed: %@\n", i, why ?: @"?"];
                    XYZTrace(@"deep: %@", line);
                    [out appendString:line];
                    continue;
                }
                NSString *idStr = i < (int32_t)chgBefore.count
                    ? [NSString stringWithFormat:@"%d", chgBefore[i].intValue] : @"?";
                NSString *r = XYZAdvPersistInvokePartSpecia(eqMgr, mgrClass, e, eLevel, sub);
                calls++;
                NSString *line = [NSString stringWithFormat:@"  single[%d] id=%@ -> %@\n", i, idStr, r];
                XYZTrace(@"deep: %@", line);
                [out appendString:line];
                NSString *d = XYZAdvExpStateDiff(e, rawBefore, levelRawBefore, chgList, chgBefore);
                if (![d isEqualToString:@"none"]) {
                    NSString *rwhy = nil;
                    BOOL rok = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore, chgList, chgBefore, &rwhy);
                    [out appendFormat:@"  sideEffect=%@ -> restoreAll ok=%d; abort further calls\n", d, rok];
                    if (!rok) restoreAttemptFailed = YES;
                    aborted = YES;
                }
            }
            // prefixes if still clean
            for (int32_t k = 1; k <= nslots && calls < 12 && !aborted; k++) {
                NSString *why = nil;
                void *sub = XYZAdvDeepGetRange(chgList, 0, k, &why);
                if (!sub) {
                    NSString *line = [NSString stringWithFormat:@"  prefix[0,%d] GetRange failed: %@\n", k, why ?: @"?"];
                    XYZTrace(@"deep: %@", line);
                    [out appendString:line];
                    continue;
                }
                NSString *r = XYZAdvPersistInvokePartSpecia(eqMgr, mgrClass, e, eLevel, sub);
                calls++;
                NSString *line = [NSString stringWithFormat:@"  prefix[0,%d] -> %@\n", k, r];
                XYZTrace(@"deep: %@", line);
                [out appendString:line];
                NSString *d = XYZAdvExpStateDiff(e, rawBefore, levelRawBefore, chgList, chgBefore);
                if (![d isEqualToString:@"none"]) {
                    NSString *rwhy = nil;
                    BOOL rok = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore, chgList, chgBefore, &rwhy);
                    [out appendFormat:@"  sideEffect=%@ -> restoreAll ok=%d; abort further calls\n", d, rok];
                    if (!rok) restoreAttemptFailed = YES;
                    aborted = YES;
                }
            }
            [out appendFormat:@"  totalSpeciaCalls=%d\n", calls];
        }
    }

    // [12.4] Manager method names (all 70) + signatures for interesting names (<=30 lines).
    {
        NSArray<NSString *> *mnames = [XYZI2 methodNamesOfClass:mgrClass containing:nil];
        NSMutableString *s = [NSMutableString string];
        for (NSUInteger i = 0; i < mnames.count; i++) {
            NSString *nm = mnames[i];
            if (s.length + nm.length + 2 > 1200) {
                [s appendFormat:@"…(+%lu)", (unsigned long)(mnames.count - i)];
                break;
            }
            if (s.length) [s appendString:@","];
            [s appendString:nm];
        }
        [out appendFormat:@"[12.4] EquipMgr methods total=%lu: %@\n",
                          (unsigned long)mnames.count, s];
        NSArray<NSString *> *primary = @[@"Init", @"CreateEquipment", @"CreateEquipmentInCache",
                                         @"SetEquipmentList", @"getEquipmentData", @"AddAttribute",
                                         @"SetEquipNewAttribute", @"RemouldAttribute", @"SetRandomAttr",
                                         @"EquipmentLevleUp", @"EquipOneKey", @"SelectAttribute",
                                         @"GetAttributeShowList", @"GetEquipPartAttribute",
                                         @"ValidateExtendedEquipmentConfig", @"ValidateExtendedEquipmentRow"];
        NSMutableSet<NSString *> *done = [NSMutableSet set];
        NSInteger sigLines = 0;
        for (NSString *nm in primary) {
            if (sigLines >= 24) break;
            NSArray<NSString *> *ov = [XYZI2 signaturesOfOverloadsNamed:nm.UTF8String onClass:mgrClass];
            for (NSString *sig in ov) {
                if (sigLines >= 24) break;
                NSString *line = [NSString stringWithFormat:@"  %@\n", XYZAdvDeepCapString(sig, 170)];
                XYZTrace(@"deep: sig %@", line);
                [out appendString:line];
                sigLines++;
            }
            [done addObject:nm];
        }
        NSArray<NSString *> *kws = @[@"attr", @"equip", @"save", @"load", @"read", @"init",
                                     @"create", @"update", @"refresh", @"reset", @"data", @"validate"];
        for (NSString *nm in mnames) {
            if (sigLines >= 30) break;
            if ([done containsObject:nm]) continue;
            NSString *low = [nm lowercaseString];
            BOOL hit = NO;
            for (NSString *kw in kws) if ([low containsString:kw]) { hit = YES; break; }
            if (!hit) continue;
            NSArray<NSString *> *ov = [XYZI2 signaturesOfOverloadsNamed:nm.UTF8String onClass:mgrClass];
            for (NSString *sig in ov) {
                if (sigLines >= 30) break;
                NSString *line = [NSString stringWithFormat:@"  %@\n", XYZAdvDeepCapString(sig, 170)];
                XYZTrace(@"deep: sig %@", line);
                [out appendString:line];
                sigLines++;
            }
        }
        [out appendFormat:@"[12.4] signatures shown=%ld\n", (long)sigLines];
    }

    // [12.5] Final read-only self-check.
    {
        if (e) {
            NSString *d = XYZAdvExpStateDiff(e, rawBefore, levelRawBefore, chgList, chgBefore);
            if (![d isEqualToString:@"none"]) {
                NSString *rwhy = nil;
                BOOL rok = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore, chgList, chgBefore, &rwhy);
                [out appendFormat:@"[12.5] state drift=%@ -> restoreAll ok=%d%@\n", d, rok,
                                  rwhy ? [NSString stringWithFormat:@" reason=%@", rwhy] : @""];
                if (!rok) restoreAttemptFailed = YES;
            }
        }
        BOOL attrsSame = YES, levelSame = YES, listSame = YES, spcSame = YES, ptrSame = YES, snapSame = YES;
        NSString *firstDiff = @"";
        if (e) {
            for (NSString *an in XYZAdvAllEquipAttrNames()) {
                NSData *orig = rawBefore[an];
                if (!orig) continue;
                NSData *now = [XYZI2 rawBytesOfMember:e name:an];
                if (!now || ![now isEqualToData:orig]) {
                    attrsSame = NO;
                    if (!firstDiff.length) firstDiff = an;
                }
            }
            if (levelRawBefore) {
                NSData *now = [XYZI2 rawBytesOfMember:e name:@"Level"];
                levelSame = now && [now isEqualToData:levelRawBefore];
            }
            listSame = chgBefore ? [XYZAdvReadIntList(chgList) isEqualToArray:chgBefore] : YES;
            spcSame = (spcList && spcBefore) ? [XYZAdvReadIntList(spcList) isEqualToArray:spcBefore] : YES;
            void *pnow = [XYZI2 getObjectMember:e names:@[@"changeAttributeID"] used:NULL];
            ptrSame = (pnow == chgPtrBefore);
        }
        if (snapBefore) {
            NSArray<NSDictionary *> *sa = XYZAdvEquipSnapshot(eqList);
            snapSame = [sa isEqualToArray:snapBefore];
        }
        BOOL finalOK = attrsSame && levelSame && listSame && spcSame && ptrSame && snapSame;
        [out appendFormat:@"[12.5] final: aborted=%d restoreAttemptFailed=%d attrsRawSame=%d levelRawSame=%d listSame=%d spcSame=%d listPtrSame=%d snapSame=%d unchanged=%d%@%@\n",
                          aborted, restoreAttemptFailed, attrsSame, levelSame, listSame, spcSame,
                          ptrSame, snapSame, finalOK,
                          firstDiff.length ? @" firstDiff=" : @"", firstDiff.length ? firstDiff : @""];
        if (!finalOK) {
            XYZTrace(@"deep: FINAL STATE MISMATCH");
            [out appendString:@"状态不一致：请立即强制退出游戏，勿切换场景/保存！\n"];
        }
    }
    [out appendFormat:@"(deepEnd chars=%lu)\n", (unsigned long)(out.length - startLen)];
}
#pragma mark - M1b-1g EquipSaveProbe (read-only + controlled SaveEquipmentList roundtrip; user-approved)

static NSString *XYZAdvSaveAttrFieldForConfig(NSString *cfgAttr) {
    return XYZAdvSlotVerifiedName(cfgAttr); // verified mappings only; nil otherwise
}

static void XYZAdvSaveAppendAttrEntries(NSMutableString *s, void *list, NSString *label,
                                        NSUInteger maxItems) {
    if (!list) { [s appendFormat:@" %@=(null)", label]; return; }
    NSString *cn = [XYZI2 classNameOf:list];
    if (!cn || ![cn containsString:@"List"]) {
        [s appendFormat:@" %@=(class %@ not List)", label, cn ?: @"?"];
        return;
    }
    int32_t n = [XYZI2 listCount:list];
    if (n < 0 || n > 1024) { [s appendFormat:@" %@=count(%d invalid)", label, n]; return; }
    [s appendFormat:@" %@:count=%d", label, n];
    NSUInteger lim = MIN((NSUInteger)n, maxItems);
    for (NSUInteger i = 0; i < lim; i++) {
        void *el = [XYZI2 listItem:list index:(int32_t)i];
        XYZTraceC("save: %s[%lu] ptr=%p", label.UTF8String, (unsigned long)i, el);
        if (!el) { [s appendFormat:@" [%lu]=null", (unsigned long)i]; continue; }
        NSString *ecn = [XYZI2 classNameOf:el];
        if (!ecn || ![ecn containsString:@"AttributeSaveData"]) {
            [s appendFormat:@" [%lu]=class(%@)", (unsigned long)i, ecn ?: @"?"];
            continue;
        }
        int32_t aid = 0;
        float aval = 0;
        BOOL okI = [XYZI2 readIntMember:el names:@[@"ID"] value:&aid used:NULL];
        BOOL okV = [XYZI2 readFloatMember:el names:@[@"Value"] value:&aval used:NULL];
        [s appendFormat:@" [%lu]{ID=%@ Value=%@}", (unsigned long)i,
                          okI ? [NSString stringWithFormat:@"%d", aid] : @"?",
                          okV ? [NSString stringWithFormat:@"%.6g", aval] : @"?"];
    }
    if ((NSUInteger)n > lim) [s appendFormat:@" …(+%d)", n - (int32_t)lim];
}

static NSString *XYZAdvSaveDescribeGoods(void *g, BOOL withPtr) {
    if (!g) return @"(null)";
    NSString *cn = [XYZI2 classNameOf:g];
    if (!cn || ![cn containsString:@"GoodsSaveData"])
        return [NSString stringWithFormat:@"class(%@)", cn ?: @"?"];
    int32_t id = 0, num = 0, lv = 0, q = 0, ex = 0, bv = 0;
    int64_t uid = 0;
    [XYZI2 readIntMember:g names:@[@"ID"] value:&id used:NULL];
    [XYZI2 readIntMember:g names:@[@"Num"] value:&num used:NULL];
    [XYZI2 readIntMember:g names:@[@"Level"] value:&lv used:NULL];
    [XYZI2 readIntMember:g names:@[@"Quality"] value:&q used:NULL];
    [XYZI2 readIntMember:g names:@[@"exp"] value:&ex used:NULL];
    [XYZI2 readIntMember:g names:@[@"BoolValue"] value:&bv used:NULL];
    [XYZI2 readInt64Member:g names:@[@"UniqueId"] value:&uid used:NULL];
    NSMutableString *s = [NSMutableString string];
    if (withPtr) [s appendFormat:@"ptr=%p ", g];
    [s appendFormat:@"ID=%d Num=%d Level=%d Quality=%d exp=%d Bool=%d UniqueId=%lld",
                      id, num, lv, q, ex, bv, (long long)uid];
    void *attr = [XYZI2 getObjectMember:g names:@[@"Attribute"] used:NULL];
    NSString *spFld = OXAdvFld(@"specia_attr");
    void *spca = spFld.length ? [XYZI2 getObjectMember:g names:@[spFld] used:NULL] : NULL;
    XYZAdvSaveAppendAttrEntries(s, attr, @"Attribute", 16);
    XYZAdvSaveAppendAttrEntries(s, spca, @"SpecAttr", 16);
    return s;
}

// Snapshot ALL GoodsSaveData entries in SaveDatas.EquipmentSaveList (content only).
static NSArray<NSString *> *XYZAdvSaveSnapshotEquipmentSaveList(void *saveMgr, void **outList,
                                                                 NSString **why) {
    if (outList) *outList = NULL;
    if (why) *why = nil;
    NSMutableArray<NSString *> *arr = [NSMutableArray array];
    if (!saveMgr) { if (why) *why = @"no SaveDatas"; return nil; }
    void *list = [XYZI2 fieldObjectNamed:@"EquipmentSaveList" on:saveMgr];
    if (!list) list = [XYZI2 getObjectMember:saveMgr names:@[@"EquipmentSaveList"] used:NULL];
    if (!list) { if (why) *why = @"no EquipmentSaveList"; return nil; }
    NSString *cn = [XYZI2 classNameOf:list];
    if (!cn || ![cn containsString:@"List"]) { if (why) *why = @"EquipmentSaveList not List"; return nil; }
    int32_t n = [XYZI2 listCount:list];
    if (n < 0 || n > 2048) { if (why) *why = @"EquipmentSaveList count invalid"; return nil; }
    if (outList) *outList = list;
    for (int32_t i = 0; i < n; i++) {
        void *g = [XYZI2 listItem:list index:i];
        XYZTraceC("save: goodsSnap[%d] ptr=%p", i, g);
        [arr addObject:XYZAdvSaveDescribeGoods(g, NO)];
    }
    return arr;
}

static BOOL XYZAdvSavePrecheckSaveEq(void *saveMgr, NSString **why) {
    if (why) *why = nil;
    if (!saveMgr) { if (why) *why = @"no SaveDatas"; return NO; }
    void *sc = XYZAdvObjectClass(saveMgr);
    NSArray<NSString *> *ov = [XYZI2 signaturesOfOverloadsNamed:OXAdvMthC(@"save_equip_list") onClass:sc];
    if (ov.count != 1 || [XYZI2 methodIsStatic:sc name:OXAdvMthC(@"save_equip_list") argc:1]) {
        if (why) *why = @"SaveEqList overload guard";
        return NO;
    }
    NSArray<NSString *> *ps = [XYZI2 paramClassNamesOf:sc method:OXAdvMthC(@"save_equip_list") argc:1];
    NSString *rt = [XYZI2 returnTypeNameOfMethodNamed:OXAdvMthC(@"save_equip_list") argc:1 onClass:sc];
    if (ps.count != 1 || ![ps[0] containsString:@"List<EquipmentData>"] || ![rt containsString:@"Void"]) {
        if (why) *why = @"SaveEqList signature guard";
        return NO;
    }
    return YES;
}

static BOOL XYZAdvSaveCallSaveEq(void *saveMgr, void *eqList, NSString **why) {
    if (why) *why = nil;
    if (!saveMgr || !eqList) { if (why) *why = @"bad args"; return NO; }
    void *sc = XYZAdvObjectClass(saveMgr);
    void *params[1] = { eqList };
    void *exc = NULL;
    XYZTraceC("save: call SaveEqList");
    [XYZI2 invokeOn:saveMgr class:sc method:OXAdvMthC(@"save_equip_list") argc:1 params:params exception:&exc];
    XYZTraceC("save: ret SaveEqList exc=%p", exc);
    if (exc) {
        NSString *exs = [XYZI2 formatIl2CppException:exc maxLength:120];
        if (why) *why = [NSString stringWithFormat:@"exc=1 %@", exs ?: @""];
        return NO;
    }
    return YES;
}

static void *XYZAdvSaveReadEquipmentFromGoods(void *goods, void *saveMgr, NSString **why) {
    if (why) *why = nil;
    if (!goods || !saveMgr) { if (why) *why = @"bad args"; return NULL; }
    void *sc = XYZAdvObjectClass(saveMgr);
    NSArray<NSString *> *ov = [XYZI2 signaturesOfOverloadsNamed:"ReadEquipment" onClass:sc];
    BOOL isSt = [XYZI2 methodIsStatic:sc name:"ReadEquipment" argc:1];
    NSArray<NSString *> *ps = [XYZI2 paramClassNamesOf:sc method:"ReadEquipment" argc:1];
    NSString *rt = [XYZI2 returnTypeNameOfMethodNamed:"ReadEquipment" argc:1 onClass:sc];
    void *pc = [XYZI2 paramClassOf:sc method:"ReadEquipment" argc:1 index:0];
    void *gc = XYZAdvObjectClass(goods);
    if (ov.count != 1 || !isSt || ps.count != 1 || ![ps[0] containsString:@"GoodsSaveData"] ||
        ![rt containsString:@"EquipmentData"] || !pc || !gc ||
        (![XYZI2 class:pc isAssignableFrom:gc] && pc != gc)) {
        if (why) *why = @"ReadEquipment guard failed";
        return NULL;
    }
    void *params[1] = { goods };
    void *exc = NULL;
    XYZTraceC("save: call ReadEquipment");
    void *res = [XYZI2 invokeOn:NULL class:sc method:"ReadEquipment" argc:1 params:params exception:&exc];
    XYZTraceC("save: ret ReadEquipment exc=%p ptr=%p", exc, res);
    if (exc || !res) {
        NSString *exs = exc ? [XYZI2 formatIl2CppException:exc maxLength:120] : nil;
        if (why) *why = [NSString stringWithFormat:@"exc=%d %@", exc ? 1 : 0, exs ?: @""];
        return NULL;
    }
    NSString *rcn = [XYZI2 classNameOf:res];
    if (!rcn || ![rcn containsString:@"EquipmentData"]) {
        if (why) *why = [NSString stringWithFormat:@"return class=%@", rcn ?: @"?"];
        return NULL;
    }
    return res;
}

static NSString *XYZAdvSaveDescribeEquipment(void *eq) {
    if (!eq) return @"(null)";
    int32_t id = 0, lv = 0, q = 0, lmx = 0;
    int64_t uid = 0;
    [XYZI2 readIntMember:eq names:@[@"ID"] value:&id used:NULL];
    [XYZI2 readIntMember:eq names:@[@"Level"] value:&lv used:NULL];
    [XYZI2 readIntMember:eq names:@[@"Quality"] value:&q used:NULL];
    [XYZI2 readIntMember:eq names:@[@"LevelMax"] value:&lmx used:NULL];
    [XYZI2 readInt64Member:eq names:@[@"UniqueId"] value:&uid used:NULL];
    void *chg = [XYZI2 getObjectMember:eq names:@[@"changeAttributeID"] used:NULL];
    NSMutableString *s = [NSMutableString stringWithFormat:
        @"ID=%d Level=%d/%d Quality=%d UniqueId=%lld changeAttr=%@",
        id, lv, lmx, q, (long long)uid, XYZAdvPersistJoinInts(XYZAdvReadIntList(chg))];
    NSMutableDictionary<NSString *, NSNumber *> *vals = [NSMutableDictionary dictionary];
    int32_t fails = 0;
    XYZAdvReadEquipAttrs(eq, vals, nil, &fails, NULL);
    [s appendString:@" attrs:"];
    for (NSString *an in XYZAdvAllEquipAttrNames()) {
        NSNumber *v = vals[an];
        [s appendFormat:@" %@=%@", an, v ? [NSString stringWithFormat:@"%.6g", v.doubleValue] : @"?"];
    }
    return s;
}

static void *XYZAdvSaveFindEquipmentByUid(void *list, int64_t uid) {
    if (!list) return NULL;
    NSString *cn = [XYZI2 classNameOf:list];
    if (!cn || ![cn containsString:@"List"]) return NULL;
    int32_t n = [XYZI2 listCount:list];
    if (n <= 0 || n > 2048) return NULL;
    for (int32_t i = 0; i < n; i++) {
        void *it = [XYZI2 listItem:list index:i];
        if (!it) continue;
        NSString *icn = [XYZI2 classNameOf:it];
        if (!icn || ![icn containsString:@"EquipmentData"]) continue;
        int64_t v = 0;
        if ([XYZI2 readInt64Member:it names:@[@"UniqueId"] value:&v used:NULL] && v == uid)
            return it;
    }
    return NULL;
}

static void *XYZAdvSaveCallReadListWithMgr(void *saveMgr, NSString **why) {
    if (why) *why = nil;
    if (!saveMgr) { if (why) *why = @"no SaveDatas"; return NULL; }
    void *sc = XYZAdvObjectClass(saveMgr);
    NSArray<NSString *> *ov = [XYZI2 signaturesOfOverloadsNamed:OXAdvMthC(@"read_equip_list") onClass:sc];
    NSString *rt = [XYZI2 returnTypeNameOfMethodNamed:OXAdvMthC(@"read_equip_list") argc:0 onClass:sc];
    if (ov.count != 1 || [XYZI2 methodIsStatic:sc name:OXAdvMthC(@"read_equip_list") argc:0] ||
        ![rt isEqualToString:@"System.Collections.Generic.List<EquipmentData>"]) {
        if (why) *why = @"ReadEqList guard";
        return NULL;
    }
    void *exc = NULL;
    XYZTraceC("save: call ReadEqList");
    void *res = [XYZI2 invokeOn:saveMgr class:sc method:OXAdvMthC(@"read_equip_list")
                           argc:0 params:NULL exception:&exc];
    XYZTraceC("save: ret ReadEqList exc=%p ptr=%p", exc, res);
    if (exc || !res) {
        NSString *exs = exc ? [XYZI2 formatIl2CppException:exc maxLength:120] : nil;
        if (why) *why = [NSString stringWithFormat:@"exc=%d %@", exc ? 1 : 0, exs ?: @""];
        return NULL;
    }
    NSString *cn = [XYZI2 classNameOf:res];
    if (!cn || ![cn containsString:@"List"]) { if (why) *why = @"ReadEqList result not List"; return NULL; }
    return res;
}

static void *XYZAdvSaveCallReadList(NSString **why) {
    if (why) *why = nil;
    void *saveMgr = OXAdvMgr(@"save", @"save_datas");
    if (!saveMgr) { if (why) *why = @"no SaveDatas"; return NULL; }
    return XYZAdvSaveCallReadListWithMgr(saveMgr, why);
}

static void XYZAdvSaveAppendReadListCompare(NSMutableString *out, int64_t uid, float mgrHP,
                                            float mgrAtk, float mgrPD, NSString *label,
                                            float *outHP, BOOL *outDiffNone) {
    if (outHP) *outHP = -1.0f;
    if (outDiffNone) *outDiffNone = NO;
    NSString *why = nil;
    void *res = XYZAdvSaveCallReadList(&why);
    if (!res) {
        [out appendFormat:@"  %@ ReadEqList: failed (%@)\n", label, why ?: @"?"];
        return;
    }
    void *it = XYZAdvSaveFindEquipmentByUid(res, uid);
    if (!it) {
        [out appendFormat:@"  %@ ReadEqList: uid=%lld not found\n", label, (long long)uid];
        return;
    }
    float hp = 0, atk = 0, pd = 0;
    [XYZI2 readFloatMember:it names:@[@"HP"] value:&hp used:NULL];
    [XYZI2 readFloatMember:it names:@[@"Attack"] value:&atk used:NULL];
    [XYZI2 readFloatMember:it names:@[@"PhysicsDefense"] value:&pd used:NULL];
    NSMutableString *d = [NSMutableString string];
    if (hp != mgrHP) [d appendFormat:@"HP:%.6g/%.6g", hp, mgrHP];
    if (atk != mgrAtk) { if (d.length) [d appendString:@","]; [d appendFormat:@"Attack:%.6g/%.6g", atk, mgrAtk]; }
    if (pd != mgrPD) { if (d.length) [d appendString:@","]; [d appendFormat:@"PD:%.6g/%.6g", pd, mgrPD]; }
    if (outHP) *outHP = hp;
    if (outDiffNone) *outDiffNone = (d.length == 0);
    NSString *line = [NSString stringWithFormat:
        @"  %@ ReadEqList: uid=%lld HP=%.6g Attack=%.6g PD=%.6g diffVsMgr=%@\n",
        label, (long long)uid, hp, atk, pd, d.length ? d : @"none"];
    XYZTrace(@"save: %@", line);
    [out appendString:line];
}

static void XYZAdvSaveAppendGoodsDetail(NSMutableString *out, void *saveMgr, int64_t uid,
                                        NSDictionary *byId, void *targetEq,
                                        NSString *label) {
    void *list = NULL;
    NSString *why = nil;
    NSArray<NSString *> *snap = XYZAdvSaveSnapshotEquipmentSaveList(saveMgr, &list, &why);
    if (!snap) {
        [out appendFormat:@"  %@ EquipmentSaveList: failed (%@)\n", label, why ?: @"?"];
        return;
    }
    [out appendFormat:@"  %@ EquipmentSaveList ptr=%p count=%lu\n", label, list, (unsigned long)snap.count];
    int32_t n = [XYZI2 listCount:list];
    for (int32_t i = 0; i < MIN(n, 4); i++) {
        void *g = [XYZI2 listItem:list index:i];
        int64_t guid = 0;
        [XYZI2 readInt64Member:g names:@[@"UniqueId"] value:&guid used:NULL];
        if (guid != uid) continue;
        NSString *desc = XYZAdvSaveDescribeGoods(g, YES);
        NSMutableString *line = [NSMutableString stringWithFormat:@"    %@", desc];
        // side-by-side detail for uid1 Attribute entries: ID / AttrSave.Value / config Value / stored field
        void *attr = [XYZI2 getObjectMember:g names:@[@"Attribute"] used:NULL];
        if (attr && [[XYZI2 classNameOf:attr] containsString:@"List"]) {
            int32_t ac = [XYZI2 listCount:attr];
            [line appendFormat:@"\n    detail(%d):", ac];
            for (int32_t k = 0; k < MIN(ac, 8); k++) {
                void *el = [XYZI2 listItem:attr index:k];
                if (!el || ![[XYZI2 classNameOf:el] containsString:@"AttributeSaveData"]) continue;
                int32_t aid = 0;
                float av = 0;
                [XYZI2 readIntMember:el names:@[@"ID"] value:&aid used:NULL];
                [XYZI2 readFloatMember:el names:@[@"Value"] value:&av used:NULL];
                NSDictionary *row = byId[@(aid)];
                NSString *cfgAttr = row[@"attr"];
                NSNumber *cfgVal = row[@"val"];
                NSString *field = cfgAttr ? XYZAdvSaveAttrFieldForConfig(cfgAttr) : nil;
                NSString *stored = @"?";
                if (field && targetEq) {
                    float sv = 0;
                    if ([XYZI2 readFloatMember:targetEq names:@[field] value:&sv used:NULL])
                        stored = [NSString stringWithFormat:@"%.6g", sv];
                }
                [line appendFormat:@" [%d]ID=%d AttrVal=%.6g cfg(%@=%d) stored(%@=%@)",
                    k, aid, av, cfgAttr ?: @"?", cfgVal ? cfgVal.intValue : -1, field ?: @"?", stored];
            }
        }
        XYZTrace(@"save: %@", line);
        [out appendString:line];
        [out appendString:@"\n"];
    }
}

static void XYZAdvAppendEquipSaveProbe(NSMutableString *out, void *eqMgr, void *eqList) {
    NSUInteger startLen = out.length;
    [out appendString:@"\n## 13. EquipSaveProbe\n"];
    [out appendString:@"(M1b-1g: read-only AttributeSaveData + user-approved 2x SaveEqList roundtrip; backup+restore; no SaveAll/remote)\n"];
    if (!eqMgr || !eqList) {
        [out appendString:@"(no equipment manager/list)\n"];
        [out appendFormat:@"(saveProbeEnd chars=%lu)\n", (unsigned long)(out.length - startLen)];
        return;
    }
    void *mgrClass = XYZAdvObjectClass(eqMgr);
    int32_t count = [XYZI2 listCount:eqList];

    // Target: same unified equipment as ## 11/12.
    void *e = NULL;
    int32_t eIdx = -1;
    int32_t scan = MIN(count, 64);
    for (int32_t i = 0; i < scan && !e; i++) {
        void *it = [XYZI2 listItem:eqList index:i];
        if (!it) continue;
        int32_t lv = 0, lmx = 0, q = 0, ie = -1, bt = 0, id = 0;
        int64_t uid = 0;
        if (!XYZAdvReadEquipInts(it, &lv, &lmx, &q, &ie, &bt, &uid, &id)) continue;
        if (ie != 0 || bt != 0) continue;
        int32_t fails = 0;
        if (!XYZAdvReadEquipAttrs(it, nil, nil, &fails, NULL) || fails != 0) continue;
        float h = 0, hi = 0;
        if (![XYZI2 readFloatMember:it names:@[@"HP"] value:&h used:NULL] ||
            ![XYZI2 readFloatMember:it names:@[@"HPInc"] value:&hi used:NULL]) continue;
        NSString *ct = [XYZI2 typeNameOfMemberNamed:@"changeAttributeID" on:it];
        void *cl = [XYZI2 getObjectMember:it names:@[@"changeAttributeID"] used:NULL];
        if (!cl || !XYZAdvPersistListLooksObscuredInt(cl, ct)) continue;
        int32_t nslots = [XYZI2 listCount:cl];
        if (nslots < 1 || nslots > 6) continue;
        if ((int32_t)XYZAdvReadIntList(cl).count != nslots) continue;
        e = it; eIdx = i;
    }
    if (!e) {
        [out appendString:@"target: none (need uid with 23 attrs readable + changeAttributeID List<ObscuredInt> 1..6)\n"];
        [out appendFormat:@"(saveProbeEnd chars=%lu)\n", (unsigned long)(out.length - startLen)];
        return;
    }
    int32_t eLevel = 0, eLevelMax = 0, eId = 0, eQual = 0, eIsEq = -1, eBelong = 0;
    int64_t eUid = 0;
    XYZAdvReadEquipInts(e, &eLevel, &eLevelMax, &eQual, &eIsEq, &eBelong, &eUid, &eId);
    void *chgList = [XYZI2 getObjectMember:e names:@[@"changeAttributeID"] used:NULL];
    NSArray<NSNumber *> *chgBefore = XYZAdvReadIntList(chgList);
    NSMutableDictionary<NSString *, NSData *> *rawBefore = XYZAdvExpRawMap(e);
    NSData *levelRawBefore = [XYZI2 rawBytesOfMember:e name:@"Level"];
    NSArray<NSDictionary *> *snapBefore = XYZAdvEquipSnapshot(eqList);
    float hp0 = 0;
    [XYZI2 readFloatMember:e names:@[@"HP"] value:&hp0 used:NULL];
    [out appendFormat:@"target: idx=%d uid=%lld id=%d L=%d/%d changeAttr=%@ HP=%.6g\n",
                      eIdx, (long long)eUid, eId, eLevel, eLevelMax,
                      XYZAdvPersistJoinInts(chgBefore), hp0];

    NSString *rowsWhy = nil;
    NSDictionary *cfg = XYZAdvExpResetRows(&rowsWhy);
    NSDictionary<NSNumber *, NSDictionary *> *byId = cfg[@"byId"] ?: @{};
    void *saveMgr = OXAdvMgr(@"save", @"save_datas");
    void *eqSaveList = NULL;
    NSString *listWhy = nil;
    NSArray<NSString *> *goodsSnapBefore = XYZAdvSaveSnapshotEquipmentSaveList(saveMgr, &eqSaveList, &listWhy);
    void *g0 = NULL;
    [out appendFormat:@"[13.1] EquipmentSaveList ptr=%p count=%lu%@\n", eqSaveList,
                      (unsigned long)goodsSnapBefore.count,
                      goodsSnapBefore ? @"" : [NSString stringWithFormat:@" (err=%@)", listWhy ?: @"?"]];
    if (goodsSnapBefore) {
        for (NSUInteger i = 0; i < goodsSnapBefore.count && i < 6; i++) {
            XYZTrace(@"save: goodsSnapBefore[%lu] %@", (unsigned long)i, goodsSnapBefore[i]);
            [out appendFormat:@"  goods[%lu] %@\n", (unsigned long)i, goodsSnapBefore[i]];
        }
        if (eqSaveList) {
            int32_t gn = [XYZI2 listCount:eqSaveList];
            for (int32_t i = 0; i < MIN(gn, 64); i++) {
                void *g = [XYZI2 listItem:eqSaveList index:i];
                int64_t guid = 0;
                if ([XYZI2 readInt64Member:g names:@[@"UniqueId"] value:&guid used:NULL] && guid == eUid) {
                    g0 = g; break;
                }
            }
        }
        [out appendFormat:@"  uid1 goods ptr=%p\n", g0];
        // Baseline reconstruction from current save record (read-only).
        if (g0 && saveMgr) {
            NSString *rwhy = nil;
            void *req = XYZAdvSaveReadEquipmentFromGoods(g0, saveMgr, &rwhy);
            if (req) {
                NSString *line = [NSString stringWithFormat:@"[13.1] baseline ReadEquipment(uid1 goods): %@",
                                  XYZAdvSaveDescribeEquipment(req)];
                XYZTrace(@"save: %@", line);
                [out appendFormat:@"%@\n", line];
            } else {
                [out appendFormat:@"[13.1] baseline ReadEquipment failed: %@\n", rwhy ?: @"?"];
            }
        }
        XYZAdvSaveAppendGoodsDetail(out, saveMgr, eUid, byId, e, @"[13.1]");
    }

    // v40.0.84 formal build: all experimental writes are disabled. Keep the
    // read-only [13.1] output above and append a zero-write self-check.
    [out appendString:@"[13.2] read-only self-check (no writes; formal build)\n"];
    {
        for (int s = 0; s < 3; s++) {
            void *em = OXAdvMgr(@"equip", @"equip_mgr");
            void *el = em ? [XYZI2 fieldObjectNamed:@"equipmentList" on:em] : NULL;
            void *sm = OXAdvMgr(@"save", @"save_datas");
            void *sl = sm ? [XYZI2 fieldObjectNamed:@"EquipmentSaveList" on:sm] : NULL;
            [out appendFormat:@"  [13.2] resolve#%d eqMgr=%p(%@) eqList=%p saveMgr=%p(%@) saveList=%p\n",
                              s + 1, em, [XYZI2 classNameOf:em], el, sm, [XYZI2 classNameOf:sm], sl];
        }
        void *chgFieldDiag = [XYZI2 fieldObjectNamed:@"changeAttributeID" on:e];
        void *chgDiag = chgFieldDiag ?: chgList;
        [out appendFormat:@"  [13.2] chgList layout (field=%d): %@\n", chgFieldDiag ? 1 : 0,
                          [XYZI2 layoutSummaryForObscuredIntList:chgDiag] ?: @"(null)"];
        void *el0 = (chgDiag && [XYZI2 listCount:chgDiag] > 0)
            ? [XYZI2 listItem:chgDiag index:0] : NULL;
        void *oiClass = el0 ? XYZAdvObjectClass(el0) : NULL;
        if (oiClass) {
            [out appendFormat:@"  [13.2] ObscuredInt elem class=%@ strictSig: %@\n",
                              [XYZI2 qualifiedClassNameOfClass:oiClass],
                              [XYZI2 strictSignatureSummaryForHardenedObscuredIntClass:oiClass] ?: @"(null)"];
        }
        NSString *scWhy = nil;
        NSDictionary *sc = XYZAdvSlotConfigStrict(&scWhy);
        NSArray *scRows = sc[@"rows"];
        [out appendFormat:@"  [13.2] slotConfig rows=%lu ok=%d%@\n",
                          (unsigned long)scRows.count, sc ? 1 : 0,
                          sc ? @"" : [NSString stringWithFormat:@" why=%@", scWhy ?: @"?"]];
    }
    [out appendFormat:@"(saveProbeEnd chars=%lu)\n", (unsigned long)(out.length - startLen)];
    return;

    BOOL aborted = NO;
    BOOL restoreAttemptFailed = NO;
    BOOL save1Exc = NO, save2Exc = NO;
    BOOL save2Ran = NO, save2OK = NO;
    BOOL savedAttrChanged = NO;
    float readEquipAfterSave1HP = -1.0f;
    float readListAfterSave1HP = -1.0f;

    // [13.2] gate before backup (G5 #1) + backup.
    BOOL oneShotDone = [[NSUserDefaults standardUserDefaults] boolForKey:@"OXEquipSaveProbeDone_v0183"];
    NSString *gateWhy = nil;
    BOOL gate0 = XYZAdvCheckWriteGate(&gateWhy);
    BOOL snapOK = (rawBefore.count == (NSUInteger)XYZAdvAllEquipAttrNames().count) &&
                  (levelRawBefore.length == 40) && goodsSnapBefore != nil && g0 != NULL;
    [out appendFormat:@"[13.2] gate0(backup)=%d snapOK=%d uid1GoodsFound=%d oneShotAlready=%d%@\n",
                      gate0, snapOK, (g0 != NULL), oneShotDone,
                      gateWhy ? [NSString stringWithFormat:@" reason=%@", gateWhy] : @""];
    if (!gate0 || !snapOK || oneShotDone) {
        aborted = YES;
        [out appendString:@"[13.2] write/save skipped (gate/snapshot precheck failed or one-shot already executed); aborted=1\n"];
    } else {
        NSDictionary *bk = @{@"uniqueId": @(eUid), @"id": @(eId), @"level": @(eLevel),
                             @"attrRawHex": XYZAdvEquipRawHexMap(e),
                             @"changeAttr": chgBefore,
                             @"hp": @(hp0),
                             @"goodsSnap": goodsSnapBefore};
        NSString *bkey = @"equipment-saveprobe-v0182";
        BOOL bw = XYZAdvWriteBackup(bkey, bk);
        NSArray<NSString *> *dirs =
            NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        NSString *bpath = [[(dirs.firstObject ?: NSTemporaryDirectory())
                            stringByAppendingPathComponent:@"OXBackups"]
                           stringByAppendingPathComponent:[bkey stringByAppendingString:@".json"]];
        NSData *bdata = [NSData dataWithContentsOfFile:bpath];
        id bobj = bdata.length ? [NSJSONSerialization JSONObjectWithData:bdata options:0 error:NULL] : nil;
        NSDictionary *bd = [bobj isKindOfClass:[NSDictionary class]] ? (NSDictionary *)bobj : nil;
        id arHex = bd ? bd[@"attrRawHex"] : nil;
        id gsnap = bd ? bd[@"goodsSnap"] : nil;
        BOOL bverify = bd != nil && [arHex isKindOfClass:[NSDictionary class]] &&
                       [(NSDictionary *)arHex count] == 23 &&
                       [gsnap isKindOfClass:[NSArray class]];
        NSString *bline = [NSString stringWithFormat:@"[13.2] backup write=%d verify=%d path=%@",
                           bw, bverify, bpath];
        XYZTrace(@"save: %@", bline);
        [out appendFormat:@"%@\n", bline];
        if (!bw || !bverify) {
            aborted = YES;
            [out appendString:@"[13.2] backup failed -> abort (no write, no Save)\n"];
        } else {
            // T1/T2 in-memory experiments on the live GoodsSaveData.Attribute entries (restored immediately, no Save).
            void *attrList = [XYZI2 getObjectMember:g0 names:@[@"Attribute"] used:NULL];
            void *el0 = NULL;
            if (attrList && [[XYZI2 classNameOf:attrList] containsString:@"List"] &&
                [XYZI2 listCount:attrList] > 0)
                el0 = [XYZI2 listItem:attrList index:0];
            NSString *elcn = el0 ? [XYZI2 classNameOf:el0] : nil;
            if (!el0 || !elcn || ![elcn containsString:@"AttributeSaveData"]) {
                [out appendString:@"[13.2b] attr-entry tests skipped (no AttributeSaveData element)\n"];
            } else {
                int32_t aid0 = 0;
                float aval0 = 0;
                [XYZI2 readIntMember:el0 names:@[@"ID"] value:&aid0 used:NULL];
                [XYZI2 readFloatMember:el0 names:@[@"Value"] value:&aval0 used:NULL];
                [out appendFormat:@"[13.2b] attr[0] before: ID=%d Value=%.6g\n", aid0, aval0];
                // T1: Value 0 -> +1000 (float field write model calibrated), read back via ReadEquipment, restore.
                NSData *valRaw = [XYZI2 rawBytesOfMember:el0 name:@"Value"];
                NSString *vwhy = nil;
                BOOL vcal = [XYZI2 checkFloatWriteModel:el0 name:@"Value" reason:&vwhy];
                [out appendFormat:@"[13.2b] T1 Value model cal=%d%@\n", vcal,
                                  vwhy ? [NSString stringWithFormat:@" %@", vwhy] : @""];
                if (vcal && valRaw.length >= 24) {
                    float newVal = aval0 + 1000.0f;
                    NSString *rsn = nil;
                    BOOL vw = [XYZI2 writeFloatMember:el0 name:@"Value" value:newVal reason:&rsn];
                    [out appendFormat:@"[13.2b] T1 set Value=%.6g ok=%d%@\n", newVal, vw,
                                      rsn ? [NSString stringWithFormat:@" %@", rsn] : @""];
                    if (vw) {
                        NSString *rwhy = nil;
                        void *req = XYZAdvSaveReadEquipmentFromGoods(g0, saveMgr, &rwhy);
                        if (req) {
                            NSString *d = XYZAdvSaveDescribeEquipment(req);
                            XYZTrace(@"save: T1 ReadEquipment %@", d);
                            [out appendFormat:@"[13.2b] T1 ReadEquipment(Value=%.6g): %@\n", newVal, d];
                        } else {
                            [out appendFormat:@"[13.2b] T1 ReadEquipment failed: %@\n", rwhy ?: @"?"];
                        }
                    }
                    NSString *r2 = nil;
                    BOOL rv = XYZAdvExpRestoreFieldRaw(el0, @"Value", valRaw, &r2);
                    [out appendFormat:@"[13.2b] T1 restore Value ok=%d%@\n", rv,
                                      r2 ? [NSString stringWithFormat:@" %@", r2] : @""];
                    if (!rv) aborted = YES;
                }
                if (!aborted) {
                    void *req = XYZAdvSaveReadEquipmentFromGoods(g0, saveMgr, NULL);
                    if (req) {
                        NSString *d = XYZAdvSaveDescribeEquipment(req);
                        XYZTrace(@"save: T1 restored ReadEquipment %@", d);
                        [out appendFormat:@"[13.2b] T1 ReadEquipment(after restore): %@\n", d];
                    }
                }
                // T2: ID 8 <-> 7 (ObscuredInt), read back via ReadEquipment, restore raw.
                if (!aborted) {
                    NSData *idRaw = [XYZI2 rawBytesOfMember:el0 name:@"ID"];
                    int32_t newID = (aid0 == 8) ? 7 : 8;
                    NSString *iw = nil;
                    BOOL wok = [XYZI2 writeIntMember:el0 names:@[@"ID"] value:newID used:&iw];
                    int32_t rbID = 0;
                    [XYZI2 readIntMember:el0 names:@[@"ID"] value:&rbID used:NULL];
                    [out appendFormat:@"[13.2b] T2 set ID=%d ok=%d readback=%d used=%@\n",
                                      newID, wok, rbID, iw ?: @"?"];
                    if (wok && rbID == newID) {
                        NSString *rwhy = nil;
                        void *req = XYZAdvSaveReadEquipmentFromGoods(g0, saveMgr, &rwhy);
                        if (req) {
                            NSString *d = XYZAdvSaveDescribeEquipment(req);
                            XYZTrace(@"save: T2 ReadEquipment %@", d);
                            [out appendFormat:@"[13.2b] T2 ReadEquipment(ID=%d): %@\n", newID, d];
                        } else {
                            [out appendFormat:@"[13.2b] T2 ReadEquipment failed: %@\n", rwhy ?: @"?"];
                        }
                    }
                    NSString *r2 = nil;
                    BOOL rid = idRaw ? XYZAdvExpRestoreFieldRaw(el0, @"ID", idRaw, &r2) : NO;
                    int32_t rbID2 = 0;
                    [XYZI2 readIntMember:el0 names:@[@"ID"] value:&rbID2 used:NULL];
                    [out appendFormat:@"[13.2b] T2 restore ID ok=%d readback=%d%@\n", rid, rbID2,
                                      r2 ? [NSString stringWithFormat:@" %@", r2] : @""];
                    if (!rid || rbID2 != aid0) aborted = YES;
                }
                if (!aborted) {
                    void *req = XYZAdvSaveReadEquipmentFromGoods(g0, saveMgr, NULL);
                    if (req) {
                        NSString *d = XYZAdvSaveDescribeEquipment(req);
                        XYZTrace(@"save: T2 restored ReadEquipment %@", d);
                        [out appendFormat:@"[13.2b] T2 ReadEquipment(after restore): %@\n", d];
                    }
                    NSString *gwhy = nil;
                    void *gl = NULL;
                    NSArray<NSString *> *gnow = XYZAdvSaveSnapshotEquipmentSaveList(saveMgr, &gl, &gwhy);
                    BOOL same = gnow && goodsSnapBefore && [gnow isEqualToArray:goodsSnapBefore];
                    [out appendFormat:@"[13.2b] goodsSnapshotSameAfterT=%d\n", same];
                    if (!same) aborted = YES;
                }
            }
        }
    }

    // [13.3] gate #2 + write HP+1000.
    if (!aborted) {
        NSString *w2 = nil;
        BOOL gate1 = XYZAdvCheckWriteGate(&w2);
        [out appendFormat:@"[13.3] gate1(writeHP)=%d%@\n", gate1,
                          w2 ? [NSString stringWithFormat:@" reason=%@", w2] : @""];
        if (!gate1) { aborted = YES; }
        else {
            NSString *r1 = nil, *r2 = nil;
            BOOL cal = [XYZI2 checkFloatWriteModel:e name:@"HP" reason:&r1];
            BOOL cal2 = [XYZI2 checkFloatWriteModel:e name:@"HPInc" reason:&r2];
            if (!cal) {
                aborted = YES;
                [out appendFormat:@"[13.3] write skipped (cal HP=%d %@)\n", cal, r1 ?: @""];
            } else {
                float newHP = hp0 + 1000.0f;
                if (!isfinite(newHP) || newHP > 1e9f || newHP < 0) newHP = 1000.0f;
                NSString *rsn = nil;
                XYZTraceC("save: write HP %.6g -> %.6g", hp0, newHP);
                BOOL wrote = [XYZI2 writeFloatMember:e name:@"HP" value:newHP reason:&rsn];
                XYZTraceC("save: write HP ret=%d", wrote);
                if (!wrote) {
                    aborted = YES;
                    [out appendFormat:@"[13.3] write HP failed reason=%@ (abort)\n", rsn ?: @"?"];
                } else {
                    float rb = 0;
                    [XYZI2 readFloatMember:e names:@[@"HP"] value:&rb used:NULL];
                    [out appendFormat:@"[13.3] write HP %.6g -> %.6g readback=%.6g calHPInc=%d\n",
                                      hp0, newHP, rb, cal2];
                }
            }
        }
    }

    // [13.4] gate #3 + Save#1.
    if (!aborted) {
        NSString *w3 = nil;
        BOOL gate2 = XYZAdvCheckWriteGate(&w3);
        NSString *pcWhy = nil;
        BOOL preOK = gate2 && XYZAdvSavePrecheckSaveEq(saveMgr, &pcWhy);
        void *curSave = OXAdvMgr(@"save", @"save_datas");
        void *listField = [XYZI2 getObjectMember:eqMgr names:@[@"equipmentList"] used:NULL];
        int32_t curCount = [XYZI2 listCount:eqList];
        int32_t lv2 = 0, lmx2 = 0, q2 = 0, ie2 = -1, bt2 = -1, id2 = 0;
        int64_t uid2 = 0;
        BOOL intsOK = XYZAdvReadEquipInts(e, &lv2, &lmx2, &q2, &ie2, &bt2, &uid2, &id2) &&
                      uid2 == eUid && id2 == eId && ie2 == 0 && bt2 == 0;
        BOOL saveSame = (curSave == saveMgr);
        BOOL idxOK = ([XYZI2 listItem:eqList index:eIdx] == e);
        BOOL countOK = (curCount == count);
        BOOL listFieldOK = (listField == eqList);
        BOOL idsOK = saveSame && idxOK && countOK && intsOK;
        float curHP = 0;
        [XYZI2 readFloatMember:e names:@[@"HP"] value:&curHP used:NULL];
        BOOL hpOK = curHP == hp0 + 1000.0f;
        [out appendFormat:@"[13.4] Save#1 gate=%d precheck=%d idsOK=%d(save=%d idx=%d count=%d ints=%d listField=%d) hpOK=%d%@%@\n",
                          gate2, preOK, idsOK, saveSame, idxOK, countOK, intsOK, listFieldOK, hpOK,
                          w3 ? [NSString stringWithFormat:@" reason=%@", w3] : @"",
                          pcWhy ? [NSString stringWithFormat:@" why=%@", pcWhy] : @""];
        if (!gate2 || !preOK || !idsOK || !hpOK) {
            aborted = YES;
            [out appendString:@"[13.4] Save#1 skipped (precondition failed)\n"];
        } else {
            [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"OXEquipSaveProbeDone_v0183"];
            [[NSUserDefaults standardUserDefaults] synchronize];
            XYZTraceC("save: one-shot flag set before Save#1");
            NSString *se = nil;
            BOOL sok = XYZAdvSaveCallSaveEq(saveMgr, eqList, &se);
            save1Exc = !sok;
            NSString *line = [NSString stringWithFormat:@"[13.4] Save#1 ok=%d%@", sok,
                              se ? [NSString stringWithFormat:@" err=%@", se] : @""];
            XYZTrace(@"save: %@", line);
            [out appendFormat:@"%@\n", line];
            if (!sok) {
                aborted = YES;
                [out appendString:@"[13.4] Save#1 异常：存档可能已部分写入；不调用 Save#2、不重试；请重启核对。\n"];
            }
        }
    }

    // [13.5] After Save#1 readbacks (only if Save#1 ok).
    if (!aborted) {
        float mgrHP = 0, mgrAtk = 0, mgrPD = 0;
        [XYZI2 readFloatMember:e names:@[@"HP"] value:&mgrHP used:NULL];
        [XYZI2 readFloatMember:e names:@[@"Attack"] value:&mgrAtk used:NULL];
        [XYZI2 readFloatMember:e names:@[@"PhysicsDefense"] value:&mgrPD used:NULL];
        void *gAfter = NULL;
        void *listAfter = NULL;
        NSArray<NSString *> *snapAfterSave = XYZAdvSaveSnapshotEquipmentSaveList(saveMgr, &listAfter, NULL);
        NSString *whyFind = nil;
        int32_t nAfter = listAfter ? [XYZI2 listCount:listAfter] : -1;
        for (int32_t i = 0; i < MIN(nAfter, 64); i++) {
            void *g = [XYZI2 listItem:listAfter index:i];
            int64_t guid = 0;
            if ([XYZI2 readInt64Member:g names:@[@"UniqueId"] value:&guid used:NULL] && guid == eUid) {
                gAfter = g; break;
            }
        }
        if (!gAfter) whyFind = @"uid1 goods not found";
        [out appendFormat:@"[13.5] after Save#1: managerHP=%.6g managerAttack=%.6g managerPD=%.6g listPtrBefore=%p listPtrAfter=%p\n",
                          mgrHP, mgrAtk, mgrPD, eqSaveList, listAfter];
        if (snapAfterSave && goodsSnapBefore)
            savedAttrChanged = ![snapAfterSave isEqualToArray:goodsSnapBefore];
        [out appendFormat:@"[13.5] savedSnapshotChanged=%d goodsPtrAfter=%p\n",
                          savedAttrChanged, gAfter];
        XYZAdvSaveAppendGoodsDetail(out, saveMgr, eUid, byId, e, @"[13.5]");
        if (gAfter) {
            NSString *rwhy = nil;
            void *req = XYZAdvSaveReadEquipmentFromGoods(gAfter, saveMgr, &rwhy);
            if (req) {
                NSString *line = [NSString stringWithFormat:@"[13.5] ReadEquipment(afterSave1): %@",
                                  XYZAdvSaveDescribeEquipment(req)];
                XYZTrace(@"save: %@", line);
                [out appendFormat:@"%@\n", line];
                [XYZI2 readFloatMember:req names:@[@"HP"] value:&readEquipAfterSave1HP used:NULL];
            } else {
                [out appendFormat:@"[13.5] ReadEquipment(afterSave1) failed: %@\n", rwhy ?: @"?"];
            }
        } else if (whyFind) {
            [out appendFormat:@"[13.5] ReadEquipment skipped (%@)\n", whyFind];
        }
        XYZAdvSaveAppendReadListCompare(out, eUid, mgrHP, mgrAtk, mgrPD, @"[13.5]", &readListAfterSave1HP, NULL);
    }

    // [13.6] Restore memory (unconditional if anything was written), verify fully restored BEFORE Save#2.
    BOOL memRestoredOK = NO;
    {
        NSString *rwhy = nil;
        BOOL rok = XYZAdvExpRestoreAll(e, rawBefore, levelRawBefore, chgList, chgBefore, &rwhy);
        [out appendFormat:@"[13.6] restoreAll ok=%d%@\n", rok,
                          rwhy ? [NSString stringWithFormat:@" reason=%@", rwhy] : @""];
        if (!rok) restoreAttemptFailed = YES;
        NSArray<NSDictionary *> *snapNow = XYZAdvEquipSnapshot(eqList);
        BOOL snapSame = snapBefore && [snapNow isEqualToArray:snapBefore];
        float curHP = 0;
        [XYZI2 readFloatMember:e names:@[@"HP"] value:&curHP used:NULL];
        BOOL hpSame = (curHP == hp0);
        NSString *d = XYZAdvExpStateDiff(e, rawBefore, levelRawBefore, chgList, chgBefore);
        memRestoredOK = rok && snapSame && hpSame && [d isEqualToString:@"none"];
        [out appendFormat:@"[13.6] memoryRestored: diff=%@ snapSame=%d hpSame=%d (%0.6g vs %0.6g) -> memRestoredOK=%d\n",
                          d, snapSame, hpSame, curHP, hp0, memRestoredOK];
    }

    // [13.7] gate #4 + Save#2 (only if Save#1 was attempted and memory restored; also if Save#1 skipped we never wrote save, skip).
    if (save1Exc) {
        [out appendString:@"[13.7] Save#2 skipped (Save#1 exception path)\n"];
    } else if (!aborted && memRestoredOK) {
        NSString *w4 = nil;
        BOOL gate3 = XYZAdvCheckWriteGate(&w4);
        NSString *pcWhy = nil;
        BOOL preOK = gate3 && XYZAdvSavePrecheckSaveEq(saveMgr, &pcWhy);
        void *curSave = OXAdvMgr(@"save", @"save_datas");
        void *listField = [XYZI2 getObjectMember:eqMgr names:@[@"equipmentList"] used:NULL];
        int32_t curCount = [XYZI2 listCount:eqList];
        int32_t lv2 = 0, lmx2 = 0, q2 = 0, ie2 = -1, bt2 = -1, id2 = 0;
        int64_t uid2 = 0;
        BOOL intsOK = XYZAdvReadEquipInts(e, &lv2, &lmx2, &q2, &ie2, &bt2, &uid2, &id2) &&
                      uid2 == eUid && id2 == eId && ie2 == 0 && bt2 == 0;
        BOOL saveSame = (curSave == saveMgr);
        BOOL idxOK = ([XYZI2 listItem:eqList index:eIdx] == e);
        BOOL countOK = (curCount == count);
        BOOL listFieldOK = (listField == eqList);
        BOOL idsOK = saveSame && idxOK && countOK && intsOK;
        float curHP = 0;
        [XYZI2 readFloatMember:e names:@[@"HP"] value:&curHP used:NULL];
        BOOL hpOK = (curHP == hp0);
        [out appendFormat:@"[13.7] Save#2 gate=%d precheck=%d idsOK=%d(save=%d idx=%d count=%d ints=%d listField=%d) hpOK=%d memRestoredOK=%d%@%@\n",
                          gate3, preOK, idsOK, saveSame, idxOK, countOK, intsOK, listFieldOK, hpOK, memRestoredOK,
                          w4 ? [NSString stringWithFormat:@" reason=%@", w4] : @"",
                          pcWhy ? [NSString stringWithFormat:@" why=%@", pcWhy] : @""];
        if (!gate3 || !preOK || !idsOK || !hpOK) {
            restoreAttemptFailed = YES;
            [out appendString:@"[13.7] Save#2 skipped：授权/状态校验失败；存档可能仍为临时值，请重启核对，勿重复操作/勿重试。\n"];
        } else {
            save2Ran = YES;
            NSString *se = nil;
            BOOL sok = XYZAdvSaveCallSaveEq(saveMgr, eqList, &se);
            save2OK = sok;
            save2Exc = !sok;
            NSString *line = [NSString stringWithFormat:@"[13.7] Save#2 ok=%d%@", sok,
                              se ? [NSString stringWithFormat:@" err=%@", se] : @""];
            XYZTrace(@"save: %@", line);
            [out appendFormat:@"%@\n", line];
            if (!sok) {
                restoreAttemptFailed = YES;
                [out appendString:@"[13.7] Save#2 异常：写回存档结果未确认，请重启核对，勿重复操作/勿重试。\n"];
            }
        }
    } else if (!aborted) {
        restoreAttemptFailed = YES;
        [out appendString:@"[13.7] Save#2 skipped：内存未完全还原，禁止写回；请重启核对存档，勿重复操作。\n"];
    } else {
        [out appendString:@"[13.7] Save#2 skipped (Save#1 not executed/aborted)\n"];
    }

    // [13.8] After Save#2 readbacks + full snapshot compare.
    BOOL goodsSnapSame = NO;
    BOOL managerSnapSame = NO;
    BOOL readListAfterSave2OK = NO;
    {
        void *listNow = NULL;
        NSArray<NSString *> *snapNow = XYZAdvSaveSnapshotEquipmentSaveList(saveMgr, &listNow, NULL);
        goodsSnapSame = goodsSnapBefore && snapNow && [snapNow isEqualToArray:goodsSnapBefore];
        [out appendFormat:@"[13.8] EquipmentSaveList ptrAfter=%p snapSameAsBefore=%d\n",
                          listNow, goodsSnapSame];
        if (snapNow) {
            for (NSUInteger i = 0; i < snapNow.count && i < 6; i++) {
                XYZTrace(@"save: goodsSnapAfter[%lu] %@", (unsigned long)i, snapNow[i]);
                [out appendFormat:@"  goods[%lu] %@\n", (unsigned long)i, snapNow[i]];
            }
        }
        XYZAdvSaveAppendGoodsDetail(out, saveMgr, eUid, byId, e, @"[13.8]");
        float mgrHP = 0, mgrAtk = 0, mgrPD = 0;
        [XYZI2 readFloatMember:e names:@[@"HP"] value:&mgrHP used:NULL];
        [XYZI2 readFloatMember:e names:@[@"Attack"] value:&mgrAtk used:NULL];
        [XYZI2 readFloatMember:e names:@[@"PhysicsDefense"] value:&mgrPD used:NULL];
        XYZAdvSaveAppendReadListCompare(out, eUid, mgrHP, mgrAtk, mgrPD, @"[13.8]", NULL, &readListAfterSave2OK);
        NSArray<NSDictionary *> *ms = XYZAdvEquipSnapshot(eqList);
        managerSnapSame = snapBefore && [ms isEqualToArray:snapBefore];
        [out appendFormat:@"[13.8] managerSnapshotSame=%d managerHP=%.6g\n",
                          managerSnapSame, mgrHP];
    }

    // [13.9] Final summary.
    {
        BOOL stateOK = managerSnapSame && goodsSnapSame && readListAfterSave2OK && !restoreAttemptFailed;
        BOOL experimentDone = !aborted && !save1Exc && save2Ran && save2OK;
        [out appendFormat:@"[13.9] summary: aborted=%d save1Exc=%d save2Exc=%d restoreAttemptFailed=%d experimentDone=%d savedSnapshotChanged=%d readEquipmentHPAfterSave1=%.6g readListHPAfterSave1=%.6g goodsSnapSame=%d managerSnapSame=%d save2Ran=%d save2OK=%d readListSave2OK=%d unchanged=%d\n",
                          aborted, save1Exc, save2Exc, restoreAttemptFailed, experimentDone, savedAttrChanged,
                          readEquipAfterSave1HP, readListAfterSave1HP, goodsSnapSame,
                          managerSnapSame, save2Ran, save2OK, readListAfterSave2OK, stateOK];
        BOOL finalOK = stateOK;
        if (!finalOK) {
            XYZTrace(@"save: FINAL MISMATCH");
            [out appendString:@"终态不一致：请重启核对存档，勿重复操作。\n"];
        }
    }
    [out appendFormat:@"(saveProbeEnd chars=%lu)\n", (unsigned long)(out.length - startLen)];
}
#pragma mark - M1b-2 Equipment slot edit (persistent attribute slots; v1 single slot)

static NSData *XYZAdvDataFromHex(NSString *hex) {
    if (![hex isKindOfClass:[NSString class]] || hex.length == 0 || (hex.length % 2) != 0) return nil;
    NSMutableData *d = [NSMutableData dataWithCapacity:hex.length / 2];
    for (NSUInteger i = 0; i < hex.length; i += 2) {
        NSString *b = [hex substringWithRange:NSMakeRange(i, 2)];
        unsigned int v = 0;
        if (![[NSScanner scannerWithString:b] scanHexInt:&v]) return nil;
        uint8_t c = (uint8_t)v;
        [d appendBytes:&c length:1];
    }
    return d;
}

static NSString *XYZAdvSlotBackupDir(void) {
    NSArray<NSString *> *dirs =
        NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    return [(dirs.firstObject ?: NSTemporaryDirectory()) stringByAppendingPathComponent:@"OXBackups"];
}

static NSString *XYZAdvSlotBackupPath(NSString *key) {
    return [XYZAdvSlotBackupDir() stringByAppendingPathComponent:[key stringByAppendingString:@".json"]];
}

static NSString *XYZAdvSlotMakeBackupKey(int64_t uid) {
    NSDateFormatter *df = [NSDateFormatter new];
    df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    df.dateFormat = @"yyyyMMdd-HHmmss-SSS";
    NSString *base = [NSString stringWithFormat:@"equipment-slotedit-u%lld-%@",
                      (long long)uid, [df stringFromDate:[NSDate date]]];
    NSString *key = base;
    int n = 2;
    while ([[NSFileManager defaultManager] fileExistsAtPath:XYZAdvSlotBackupPath(key)] && n < 100) {
        key = [NSString stringWithFormat:@"%@-%d", base, n++];
    }
    return key;
}

static void XYZAdvSlotPruneBackups(int64_t uid) {
    NSString *dir = XYZAdvSlotBackupDir();
    NSString *prefix = [NSString stringWithFormat:@"equipment-slotedit-u%lld-", (long long)uid];
    NSArray<NSString *> *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL];
    NSMutableArray<NSString *> *mine = [NSMutableArray array];
    for (NSString *f in files) {
        if ([f hasPrefix:prefix] && [f hasSuffix:@".json"]) [mine addObject:f];
    }
    [mine sortUsingSelector:@selector(compare:)];
    while (mine.count > 8) {
        NSString *old = mine.firstObject;
        [mine removeObjectAtIndex:0];
        [[NSFileManager defaultManager] removeItemAtPath:[dir stringByAppendingPathComponent:old] error:NULL];
    }
}

static BOOL XYZAdvSlotVerifyBackup(NSString *key, int64_t uid, NSInteger slotCount) {
    @try {
        NSData *data = [NSData dataWithContentsOfFile:XYZAdvSlotBackupPath(key)];
        if (data.length == 0) return NO;
        id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        if (![obj isKindOfClass:[NSDictionary class]]) return NO;
        NSDictionary *d = obj;
        id u = d[@"uniqueId"];
        BOOL uidOK = [u isKindOfClass:[NSNumber class]] && [u longLongValue] == uid;
        id sc = d[@"slotCount"];
        BOOL scOK = [sc isKindOfClass:[NSNumber class]] && [sc integerValue] == slotCount;
        id cb = d[@"chgBefore"];
        BOOL cbOK = [cb isKindOfClass:[NSArray class]] && [(NSArray *)cb count] == (NSUInteger)slotCount;
        id ca = d[@"chgAfter"];
        BOOL caOK = [ca isKindOfClass:[NSArray class]] && [(NSArray *)ca count] == (NSUInteger)slotCount;
        id cr = d[@"chgRawHex"];
        BOOL crOK = [cr isKindOfClass:[NSArray class]] && [(NSArray *)cr count] == (NSUInteger)slotCount;
        id ou = d[@"orderUids"];
        BOOL ouOK = [ou isKindOfClass:[NSArray class]] && [(NSArray *)ou count] > 0;
        BOOL hexOK = YES;
        for (id s in (crOK ? (NSArray *)cr : @[])) {
            if (![s isKindOfClass:[NSString class]] || [(NSString *)s length] != 80) hexOK = NO;
        }
        return uidOK && scOK && cbOK && caOK && crOK && ouOK && hexOK;
    } @catch (__unused NSException *e) {
        return NO;
    }
}

static void *XYZAdvSlotFindUniqueByUid(void *list, int64_t uid, int *outMatches, int32_t *outIdx) {
    if (outMatches) *outMatches = 0;
    if (outIdx) *outIdx = -1;
    if (!list) return NULL;
    NSString *cn = [XYZI2 classNameOf:list];
    if (!cn || ![cn containsString:@"List"]) return NULL;
    int32_t n = [XYZI2 listCount:list];
    if (n <= 0 || n > 2048) return NULL;
    void *found = NULL;
    int m = 0;
    int32_t idx = -1;
    for (int32_t i = 0; i < n; i++) {
        void *it = [XYZI2 listItem:list index:i];
        int64_t v = 0;
        if (it && [XYZI2 readInt64Member:it names:@[@"UniqueId"] value:&v used:NULL] && v == uid) {
            m++;
            found = it;
            idx = i;
        }
    }
    if (outMatches) *outMatches = m;
    if (outIdx) *outIdx = idx;
    return (m == 1) ? found : NULL;
}

static BOOL XYZAdvSlotRestoreChangeList(void *chgPtr,
                                        NSArray<NSNumber *> *touchedSlots,
                                        NSArray<NSNumber *> *idsBefore,
                                        NSArray<NSString *> *chgRawHex,
                                        NSString **why) {
    if (why) *why = nil;
    if (!chgPtr) { if (why) *why = @"changeAttributeID 列表为空"; return NO; }
    NSString *firstErr = nil;
    for (NSNumber *sNum in touchedSlots) {
        int32_t s = sNum.intValue;
        if (s < 0 || (NSUInteger)s >= chgRawHex.count) continue;
        NSData *orig = XYZAdvDataFromHex(chgRawHex[(NSUInteger)s]);
        if (!orig || orig.length != 40) {
            if (!firstErr) firstErr = [NSString stringWithFormat:@"槽位 %d 原始备份缺失", s];
            continue;
        }
        NSString *rr = nil;
        if (![XYZI2 restoreObscuredIntListItem:chgPtr index:s raw:orig reason:&rr]) {
            if (!firstErr) firstErr = [NSString stringWithFormat:@"槽位 %d 还原失败：%@", s, rr ?: @"?"];
        }
    }
    if (firstErr) {
        if (why) *why = firstErr;
        return NO;
    }
    NSArray<NSNumber *> *nowIDs = XYZAdvReadIntList(chgPtr);
    if (![nowIDs isEqualToArray:idsBefore]) {
        if (why) *why = @"还原后词条 ID 列表仍不一致";
        return NO;
    }
    for (NSUInteger i = 0; i < chgRawHex.count; i++) {
        void *bi = [XYZI2 listItem:chgPtr index:(int32_t)i];
        NSData *raw = bi ? [XYZI2 rawValueDataOfBoxed:bi] : nil;
        NSData *orig = XYZAdvDataFromHex(chgRawHex[i]);
        if (!raw || !orig || ![raw isEqualToData:orig]) {
            if (why) *why = [NSString stringWithFormat:@"还原后槽位 %lu 原始字节不一致", (unsigned long)i];
            return NO;
        }
    }
    return YES;
}

__attribute__((unused))
static BOOL XYZAdvSlotRollbackState(void *chgPtr, BOOL slotTouched, NSInteger slot,
                                    NSArray<NSNumber *> *idsBefore, NSArray<NSString *> *chgRawHex,
                                    void *saveMgr, int64_t uid,
                                    BOOL goodsTouched, BOOL goodsIDTouched,
                                    NSArray<NSData *> *goodsAttrIDRaw,
                                    NSArray<NSData *> *goodsAttrValueRaw,
                                    void *e, void *list,
                                    NSDictionary<NSString *, NSData *> *rawBefore,
                                    NSData *levelRawBefore, NSDictionary *extraBefore,
                                    NSArray<NSDictionary *> *snapBefore,
                                    NSArray<NSString *> *goodsSnapBefore, NSString **why) {
    if (why) *why = nil;
    NSMutableString *fails = [NSMutableString string];
    NSInteger slotCount = (NSInteger)idsBefore.count;
    if (slotTouched && chgPtr && slot >= 0 && slot < slotCount) {
        NSData *origRaw = (slot < (NSInteger)chgRawHex.count) ? XYZAdvDataFromHex(chgRawHex[slot]) : nil;
        void *el0 = [XYZI2 listItem:chgPtr index:(int32_t)slot];
        NSData *nowRaw0 = el0 ? [XYZI2 rawValueDataOfBoxed:el0] : nil;
        // If the target already holds the original bytes (e.g. a zero-write
        // failure), there is nothing to restore and we must not require the
        // layout locator to succeed here. Compare raw bytes only: decoding an
        // unknown/partially written struct could trip its tamper checks.
        BOOL already = origRaw && el0 && nowRaw0 && [nowRaw0 isEqualToData:origRaw];
        if (!already) {
            NSString *rsn = nil;
            BOOL ok = origRaw && [XYZI2 restoreObscuredIntListItem:chgPtr index:(int32_t)slot
                                                               raw:origRaw reason:&rsn];
            void *el = [XYZI2 listItem:chgPtr index:(int32_t)slot];
            int32_t v = 0;
            NSData *nowRaw = el ? [XYZI2 rawValueDataOfBoxed:el] : nil;
            if (!ok || !el || ![XYZI2 readIntFromObject:el value:&v] ||
                v != idsBefore[slot].intValue || !nowRaw || ![nowRaw isEqualToData:origRaw]) {
                [fails appendFormat:@"slotRestore(%@) ", rsn ?: @"?"];
            }
        }
    }
    if (goodsTouched && saveMgr) {
        void *eqSaveListNow = [XYZI2 fieldObjectNamed:@"EquipmentSaveList" on:saveMgr];
        NSString *lcn = eqSaveListNow ? [XYZI2 classNameOf:eqSaveListNow] : nil;
        if (!eqSaveListNow || !lcn || ![lcn containsString:@"List"]) {
            [fails appendString:@"goodsListUnreadable "];
        } else {
            int matches = 0;
            void *g = XYZAdvSlotFindUniqueByUid(eqSaveListNow, uid, &matches, NULL);
            if (matches != 1 || !g) {
                [fails appendFormat:@"goodsUid(matches=%d) ", matches];
            } else {
                void *ga = [XYZI2 fieldObjectNamed:@"Attribute" on:g];
                NSString *gac = ga ? [XYZI2 classNameOf:ga] : nil;
                if (!ga || !gac || ![gac containsString:@"List"] ||
                    [XYZI2 listCount:ga] != (int32_t)slotCount) {
                    [fails appendString:@"goodsAttributeUnavailable "];
                } else {
                    if (goodsIDTouched && slot >= 0 && slot < (NSInteger)goodsAttrIDRaw.count) {
                        void *el = [XYZI2 listItem:ga index:(int32_t)slot];
                        NSString *rsn = nil;
                        BOOL ok = el && [XYZI2 writeRawBytes:el name:@"ID" data:goodsAttrIDRaw[slot] reason:&rsn];
                        int32_t v = 0;
                        NSData *nowRaw = el ? [XYZI2 rawBytesOfMember:el name:@"ID"] : nil;
                        if (!ok || !el || ![XYZI2 readIntMember:el names:@[@"ID"] value:&v used:NULL] ||
                            v != idsBefore[slot].intValue || !nowRaw ||
                            ![nowRaw isEqualToData:goodsAttrIDRaw[slot]]) {
                            [fails appendFormat:@"goodsRestore(%@) ", rsn ?: @"?"];
                        }
                    }
                    for (int32_t i = 0; i < (int32_t)slotCount; i++) {
                        void *el = [XYZI2 listItem:ga index:i];
                        int32_t v = 0;
                        NSData *vr = el ? [XYZI2 rawBytesOfMember:el name:@"Value"] : nil;
                        if (!el || ![XYZI2 readIntMember:el names:@[@"ID"] value:&v used:NULL] ||
                            v != idsBefore[i].intValue || !vr ||
                            ![vr isEqualToData:goodsAttrValueRaw[i]]) {
                            [fails appendFormat:@"goodsVerify[%d] ", i];
                        }
                    }
                }
            }
        }
    }
    if (chgPtr) {
        if (![XYZAdvReadIntList(chgPtr) isEqualToArray:idsBefore]) [fails appendString:@"chgValues "];
    }
    if (e) {
        for (NSString *an in XYZAdvAllEquipAttrNames()) {
            NSData *orig = rawBefore[an];
            NSData *now = [XYZI2 rawBytesOfMember:e name:an];
            if (orig && (!now || ![now isEqualToData:orig])) [fails appendFormat:@"%@ ", an];
        }
        NSData *lnow = [XYZI2 rawBytesOfMember:e name:@"Level"];
        if (levelRawBefore && (!lnow || ![lnow isEqualToData:levelRawBefore])) [fails appendString:@"Level "];
        if (extraBefore && ![XYZAdvEquipExtraState(e) isEqualToDictionary:extraBefore]) [fails appendString:@"extra "];
    }
    if (list && snapBefore) {
        NSArray<NSDictionary *> *snapNow = XYZAdvEquipSnapshot(list);
        if (![snapNow isEqualToArray:snapBefore]) [fails appendString:@"managerSnap "];
    }
    if (saveMgr && goodsSnapBefore) {
        NSArray<NSString *> *gsNow = XYZAdvSaveSnapshotEquipmentSaveList(saveMgr, NULL, NULL);
        if (!gsNow || ![gsNow isEqualToArray:goodsSnapBefore]) [fails appendString:@"goodsSnap "];
    }
    if (fails.length) {
        if (why) *why = fails;
        return NO;
    }
    return YES;
}

#define XYZ_SLOT_FAIL(...) do { \
    if (error) *error = XYZAdvError([NSString stringWithFormat:__VA_ARGS__]); \
    return NO; \
} while (0)

+ (BOOL)applyEquipmentSlotEditAtIndex:(NSInteger)index
                     expectedUniqueId:(int64_t)uniqueId
                      expectedSlotIDs:(NSArray<NSNumber *> *)expectedSlotIDs
                         replacements:(NSDictionary<NSNumber *, NSNumber *> *)replacements
                                error:(NSError **)error
                               result:(NSDictionary **)outResult {
    if (error) *error = nil;
    if (outResult) *outResult = nil;
    if (XYZAdvSlotSaveUnconfirmed) {
        if (error) *error = XYZAdvUnconfirmedError(XYZAdvSlotLockMessage());
        return NO;
    }
    if (![self ready]) { if (error) *error = XYZAdvError(@"游戏运行时尚未就绪"); return NO; }
    NSString *gateWhy = nil;
    if (!XYZAdvCheckWriteGate(&gateWhy) || !_ox_inline_adv_ok(0x4C92E503u)) {
        if (error) *error = XYZAdvError(gateWhy ?: OXS_E_AUTH_FAIL());
        return NO;
    }

    // 1. Parameter validation (aligned with Fengye v0.14.3 _FPEquipmentApplyAll:
    // supports 1..64 slot replacements, slot index 0..63, attr ID 1..96, duplicates allowed).
    if (![replacements isKindOfClass:[NSDictionary class]] ||
        replacements.count == 0 || replacements.count > 64) {
        XYZ_SLOT_FAIL(@"词条替换参数无效");
    }
    NSMutableDictionary<NSNumber *, NSNumber *> *cleanRep = [NSMutableDictionary dictionary];
    for (id keyObj in replacements) {
        id valObj = replacements[keyObj];
        if (![keyObj isKindOfClass:[NSNumber class]] || ![valObj isKindOfClass:[NSNumber class]]) {
            XYZ_SLOT_FAIL(@"词条槽位/新 ID 参数无效");
        }
        double kd = [keyObj doubleValue], vd = [valObj doubleValue];
        if (!isfinite(kd) || kd != floor(kd) || kd < 0 || kd > 63) {
            XYZ_SLOT_FAIL(@"词条槽位索引无效（0..63）");
        }
        if (!isfinite(vd) || vd != floor(vd) || vd < 1 || vd > 96) {
            XYZ_SLOT_FAIL(@"新词条 ID 无效（1..96）");
        }
        cleanRep[@((NSInteger)kd)] = @((int32_t)vd);
    }

    // v40.0.86 diagnostics: observe NSURLSession traffic around edit/Save.
    [XYZRequestFilter watchRequestsForSeconds:180];

    // 2. Resolve EquipmentDataManager + equipmentList (aligned with _WLoad / _FPEquipmentSaveEquipmentList).
    void *mgr = [self equipmentManager];
    void *list = mgr ? [XYZI2 fieldObjectNamed:@"equipmentList" on:mgr] : NULL;
    int32_t count = [XYZI2 listCount:list];
    if (!mgr || !list || count <= 0) {
        XYZ_SLOT_FAIL(@"未读取到装备列表，请先进入游戏主界面");
    }
    if (count > 2048) {
        XYZ_SLOT_FAIL(@"装备数量异常（%d），已拒绝", count);
    }
    {
        NSMutableSet<NSNumber *> *seenUids = [NSMutableSet set];
        NSMutableSet<NSValue *> *seenObjs = [NSMutableSet set];
        for (int32_t i = 0; i < count; i++) {
            void *it = [XYZI2 listItem:list index:i];
            if (!it) continue;
            NSString *ecn = [XYZI2 classNameOf:it] ?: @"";
            if (![ecn isEqualToString:@"EquipmentData"]) {
                XYZ_SLOT_FAIL(@"装备列表项[%d]类型异常（%@）", i, ecn);
            }
            int64_t u = 0;
            if (![XYZI2 readInt64Member:it names:@[@"UniqueId"] value:&u used:NULL]) {
                XYZ_SLOT_FAIL(@"装备[%d] UniqueId 读取失败，拒绝", i);
            }
            NSNumber *uk = @(u);
            NSValue *ok = [NSValue valueWithPointer:it];
            if ([seenUids containsObject:uk] || [seenObjs containsObject:ok]) {
                XYZ_SLOT_FAIL(@"装备唯一标识重复，拒绝歧义快照");
            }
            [seenUids addObject:uk];
            [seenObjs addObject:ok];
        }
    }
    if (index < 0 || index >= count) XYZ_SLOT_FAIL(@"装备索引无效，请刷新列表");
    void *e = [XYZI2 listItem:list index:(int32_t)index];
    if (!e) XYZ_SLOT_FAIL(@"装备对象为空");
    int32_t level = 0, levelMax = 0, quality = 0, isEquip = -1, belongTo = 0, itemId = 0;
    int64_t uid = 0;
    if (!XYZAdvReadEquipInts(e, &level, &levelMax, &quality, &isEquip, &belongTo, &uid, &itemId)) {
        XYZ_SLOT_FAIL(@"装备基础字段读取失败，拒绝修改");
    }
    if (uid != uniqueId) XYZ_SLOT_FAIL(@"装备已变化（UniqueId 不匹配），请刷新列表");
    if (isEquip != 0) XYZ_SLOT_FAIL(@"已穿戴装备不能修改，请先卸下");
    if (belongTo != 0) XYZ_SLOT_FAIL(@"装备归属状态异常（belongTo=%d），拒绝修改", belongTo);
    if (levelMax <= 0) XYZ_SLOT_FAIL(@"装备等级上限异常，拒绝修改");

    // 3. Read changeAttributeID (List<ObscuredInt>) and verify expected slots.
    NSString *chgType = [XYZI2 typeNameOfMemberNamed:@"changeAttributeID" on:e];
    void *chgPtr = [XYZI2 fieldObjectNamed:@"changeAttributeID" on:e];
    if (!chgPtr || !XYZAdvPersistListLooksObscuredInt(chgPtr, chgType)) {
        XYZ_SLOT_FAIL(@"changeAttributeID 结构异常（%@），拒绝修改", chgType ?: @"?");
    }
    int32_t slotCount = [XYZI2 listCount:chgPtr];
    if (slotCount < 1 || slotCount > 64) {
        XYZ_SLOT_FAIL(@"词条槽位数量异常（%d），拒绝修改（空槽不可添加，超过 64 槽拒绝）", slotCount);
    }
    NSArray<NSNumber *> *idsBefore = XYZAdvReadIntList(chgPtr);
    if ((int32_t)idsBefore.count != slotCount) XYZ_SLOT_FAIL(@"当前词条 ID 解码失败");
    if (![expectedSlotIDs isKindOfClass:[NSArray class]] ||
        expectedSlotIDs.count != idsBefore.count) {
        XYZ_SLOT_FAIL(@"装备词条已变化，请刷新后重试");
    }
    for (NSUInteger i = 0; i < idsBefore.count; i++) {
        id en = expectedSlotIDs[i];
        if (![en isKindOfClass:[NSNumber class]] ||
            [en intValue] != idsBefore[i].intValue) {
            XYZ_SLOT_FAIL(@"装备词条已变化，请刷新后重试");
        }
    }

    // 4. Validate target IDs against runtime equipmentReset table (no duplicate-attr ban,
    // matching Fengye v0.14.3 _FPEquipmentApplyAll / _FPESReplace).
    NSString *cfgWhy = nil;
    NSDictionary *cfg = XYZAdvSlotConfigStrict(&cfgWhy);
    NSDictionary<NSNumber *, NSDictionary *> *byId = cfg[@"byId"];
    if (!cfg || ![byId isKindOfClass:[NSDictionary class]] || byId.count == 0) {
        XYZ_SLOT_FAIL(@"词条配置表解析失败：%@", cfgWhy ?: @"?");
    }
    NSMutableArray<NSNumber *> *idsExpected = [NSMutableArray arrayWithArray:idsBefore];
    NSArray<NSNumber *> *sortedSlots = [cleanRep.allKeys sortedArrayUsingSelector:@selector(compare:)];
    BOOL anyChange = NO;
    for (NSNumber *sKey in sortedSlots) {
        NSInteger s = sKey.integerValue;
        int32_t targetID = cleanRep[sKey].intValue;
        if (s < 0 || s >= slotCount) XYZ_SLOT_FAIL(@"词条槽位不存在（0..%d）", slotCount - 1);
        if (!byId[@(targetID)]) XYZ_SLOT_FAIL(@"新词条 ID %d 不在配置表中", targetID);
        if (idsBefore[(NSUInteger)s].intValue != targetID) anyChange = YES;
        idsExpected[(NSUInteger)s] = @(targetID);
    }
    if (!anyChange) XYZ_SLOT_FAIL(@"词条未变化，无需修改");

    NSInteger firstSlot = sortedSlots.firstObject.integerValue;
    int32_t oldID = idsBefore[(NSUInteger)firstSlot].intValue;
    int32_t newID = idsExpected[(NSUInteger)firstSlot].intValue;
    NSDictionary *newRow = byId[@(newID)] ?: @{};

    // 5. Precheck SaveDatas.SaveEquipmentList(List<EquipmentData>) and capture backup snapshot.
    void *saveMgr = OXAdvMgr(@"save", @"save_datas");
    NSString *pcWhy = nil;
    if (!saveMgr || !XYZAdvSavePrecheckSaveEq(saveMgr, &pcWhy)) {
        XYZ_SLOT_FAIL(@"SaveDatas/SaveEqList 预检失败：%@", pcWhy ?: @"?");
    }
    NSArray<NSDictionary *> *snapBefore = XYZAdvEquipSnapshot(list);
    NSMutableArray<NSString *> *chgRawHex = [NSMutableArray array];
    for (int32_t i = 0; i < slotCount; i++) {
        void *bi = [XYZI2 listItem:chgPtr index:i];
        NSData *raw = bi ? [XYZI2 rawValueDataOfBoxed:bi] : nil;
        if (!raw || raw.length != 40) {
            XYZ_SLOT_FAIL(@"槽位 %d 原始结构读取失败", i);
        }
        [chgRawHex addObject:XYZAdvDataHex(raw)];
    }

    // 6. Backup before write (verified by readback).
    NSMutableArray<NSNumber *> *orderUids = [NSMutableArray array];
    for (NSDictionary *s in snapBefore) [orderUids addObject:s[@"uid"] ?: @(-1)];
    NSDictionary *backup = @{
        @"version": @3,
        @"kind": @"equipment-gear",
        @"uniqueId": @(uid),
        @"id": @(itemId),
        @"index": @(index),
        @"level": @(level),
        @"levelMax": @(levelMax),
        @"quality": @(quality),
        @"chgBefore": idsBefore,
        @"chgAfter": idsExpected,
        @"chgRawHex": chgRawHex,
        @"slotCount": @(slotCount),
        @"orderUids": orderUids,
        @"backupAt": @((long long)[[NSDate date] timeIntervalSince1970]),
    };
    NSString *backupKey = XYZAdvSlotMakeBackupKey(uid);
    BOOL bw = XYZAdvWriteBackup(backupKey, backup);
    BOOL bverify = bw && XYZAdvSlotVerifyBackup(backupKey, uid, slotCount);
    NSString *backupPath = XYZAdvSlotBackupPath(backupKey);
    XYZTrace(@"slot edit backup write=%d verify=%d file=%@", bw, bverify, backupKey);
    if (!bverify) {
        XYZ_SLOT_FAIL(@"写前备份失败或回读校验失败，已拒绝写入");
    }
    XYZAdvSlotPruneBackups(uid);

    // 7. Write EquipmentData.changeAttributeID only (aligned with Fengye v0.14.3 _WWriteAttrIDs).
    // Does NOT touch SaveDatas.EquipmentSaveList / GoodsSaveData / SpeciaAttribute.
    NSMutableArray<NSNumber *> *touchedSlots = [NSMutableArray array];
    NSMutableDictionary<NSNumber *, NSData *> *writtenRawBySlot = [NSMutableDictionary dictionary];
    XYZTrace(@"slot edit begin (v0.14.3) uid=%lld before=%@ after=%@",
             (long long)uid, [idsBefore componentsJoinedByString:@","],
             [idsExpected componentsJoinedByString:@","]);
    for (NSNumber *sKey in sortedSlots) {
        int32_t s = sKey.intValue;
        int32_t targetID = idsExpected[(NSUInteger)s].intValue;
        if (idsBefore[(NSUInteger)s].intValue == targetID) continue;
        NSData *slotRawNew = nil;
        NSString *rsn = nil;
        BOOL didWriteSlot = NO;
        BOOL wok = [XYZI2 writeObscuredIntListItem:chgPtr index:s value:targetID
                                        writtenRaw:&slotRawNew didWrite:&didWriteSlot reason:&rsn];
        if (didWriteSlot) [touchedSlots addObject:@(s)];
        int32_t rbSlot = 0;
        void *rbEl = [XYZI2 listItem:chgPtr index:s];
        BOOL rbDec = rbEl && [XYZI2 readIntFromObject:rbEl value:&rbSlot] && rbSlot == targetID;
        NSData *rbRaw = rbEl ? [XYZI2 rawValueDataOfBoxed:rbEl] : nil;
        BOOL rbRawOK = slotRawNew && rbRaw && [rbRaw isEqualToData:slotRawNew];
        if (!wok || !rbDec || !rbRawOK) {
            NSString *f = [NSString stringWithFormat:@"写入词条槽 %d 失败（%@，回读=%d raw=%d）",
                           s + 1, rsn ?: @"?", rbDec ? 1 : 0, rbRawOK ? 1 : 0];
            if (touchedSlots.count == 0) {
                XYZ_SLOT_FAIL(@"%@；未写入，未保存", f);
            }
            NSString *rbWhy = nil;
            if (XYZAdvSlotRestoreChangeList(chgPtr, touchedSlots, idsBefore, chgRawHex, &rbWhy)) {
                XYZ_SLOT_FAIL(@"%@；已还原内存，未保存", f);
            }
            XYZAdvSlotSaveUnconfirmed = YES;
            if (error) *error = XYZAdvUnconfirmedError([NSString stringWithFormat:
                @"%@；还原不完整（%@），请重启核对；%@", f, rbWhy ?: @"?", XYZAdvSlotLockMessage()]);
            return NO;
        }
        writtenRawBySlot[@(s)] = slotRawNew;
    }

    // 8. Verify full changeAttributeID list + untouched slots + equipmentList stability before Save.
    NSString *gate2Why = nil;
    NSString *pcWhy2 = nil;
    BOOL gate2OK = XYZAdvCheckWriteGate(&gate2Why);
    BOOL precheck2 = gate2OK && XYZAdvSavePrecheckSaveEq(saveMgr, &pcWhy2);
    void *chgPtrNow = [XYZI2 fieldObjectNamed:@"changeAttributeID" on:e];
    BOOL chgOK = (chgPtrNow == chgPtr) && [XYZI2 listCount:chgPtrNow] == slotCount &&
                 [XYZAdvReadIntList(chgPtrNow) isEqualToArray:idsExpected];
    if (chgOK) {
        for (int32_t i = 0; i < slotCount; i++) {
            void *bi = [XYZI2 listItem:chgPtrNow index:i];
            NSData *raw = bi ? [XYZI2 rawValueDataOfBoxed:bi] : nil;
            NSData *want = writtenRawBySlot[@(i)] ?: XYZAdvDataFromHex(chgRawHex[(NSUInteger)i]);
            if (!raw || !want || ![raw isEqualToData:want]) { chgOK = NO; break; }
        }
    }
    void *listFieldNow = [XYZI2 fieldObjectNamed:@"equipmentList" on:mgr];
    BOOL liveIdOK = (listFieldNow == list && [XYZI2 listCount:list] == count &&
                     [XYZI2 listItem:list index:(int32_t)index] == e);
    if (!precheck2 || !chgOK || !liveIdOK) {
        NSString *f = !gate2OK
            ? [NSString stringWithFormat:@"保存前授权/前台失效：%@", gate2Why ?: @"?"]
            : [NSString stringWithFormat:@"保存前校验失败（precheck=%d chg=%d live=%d %@）",
               precheck2, chgOK, liveIdOK, pcWhy2 ?: @""];
        NSString *rbWhy = nil;
        BOOL canRestore = (chgPtrNow == chgPtr && liveIdOK);
        if (canRestore && XYZAdvSlotRestoreChangeList(chgPtr, touchedSlots, idsBefore, chgRawHex, &rbWhy)) {
            XYZ_SLOT_FAIL(@"%@；已还原内存，未保存", f);
        }
        if (!canRestore && !rbWhy) rbWhy = @"对象或列表身份已变化";
        XYZAdvSlotSaveUnconfirmed = YES;
        if (error) *error = XYZAdvUnconfirmedError([NSString stringWithFormat:
            @"%@；还原不完整（%@），请重启核对；%@", f, rbWhy ?: @"?", XYZAdvSlotLockMessage()]);
        return NO;
    }

    // 9. Call SaveDatas.SaveEquipmentList(equipmentList) (aligned with _FPEquipmentSaveEquipmentList).
    NSString *saveWhy = nil;
    BOOL saveOK = XYZAdvSaveCallSaveEq(saveMgr, list, &saveWhy);
    XYZTrace(@"slot edit SaveEqList ok=%d %@", saveOK, saveWhy ?: @"");
    if (!saveOK) {
        XYZAdvSlotSaveUnconfirmed = YES;
        NSString *rbWhy = nil;
        BOOL rb = XYZAdvSlotRestoreChangeList(chgPtr, touchedSlots, idsBefore, chgRawHex, &rbWhy);
        if (error) *error = XYZAdvUnconfirmedError([NSString stringWithFormat:
            @"保存失败（%@）；%@；%@",
            saveWhy ?: @"?",
            rb ? @"已还原内存，但存档可能已部分写入，请重启核对"
               : [NSString stringWithFormat:@"还原不完整（%@），请重启核对", rbWhy ?: @"?"],
            XYZAdvSlotLockMessage()]);
        return NO;
    }

    // 10. Post-save stability & readback verification (aligned with _FPEquipmentSaveEquipmentList).
    XYZAdvFlushLocalPlayerPrefs("equip-slot");
    void *listFieldAfter = [XYZI2 fieldObjectNamed:@"equipmentList" on:mgr];
    BOOL liveAfterOK = (listFieldAfter == list && [XYZI2 listCount:list] == count &&
                        [XYZI2 listItem:list index:(int32_t)index] == e);
    int32_t lvA = 0, lmxA = 0, qA = 0, ieA = -1, btA = 0, idA = 0;
    int64_t uidA = 0;
    BOOL intsA = liveAfterOK &&
                 XYZAdvReadEquipInts(e, &lvA, &lmxA, &qA, &ieA, &btA, &uidA, &idA) &&
                 uidA == uid && idA == itemId && lvA == level && lmxA == levelMax &&
                 qA == quality && ieA == isEquip && btA == belongTo;
    void *chgPtrAfter = liveAfterOK ? [XYZI2 fieldObjectNamed:@"changeAttributeID" on:e] : NULL;
    NSArray<NSNumber *> *idsAfter = chgPtrAfter ? XYZAdvReadIntList(chgPtrAfter) : @[];
    BOOL chgAfterOK = (chgPtrAfter == chgPtr) && [idsAfter isEqualToArray:idsExpected];
    BOOL othersAfterOK = YES;
    if (liveAfterOK) {
        NSArray<NSDictionary *> *snapNow = XYZAdvEquipSnapshot(list);
        if (snapNow.count != snapBefore.count) {
            othersAfterOK = NO;
        } else {
            for (NSUInteger i = 0; i < snapNow.count; i++) {
                if ((NSInteger)i == index) continue;
                if (![snapNow[i] isEqualToDictionary:snapBefore[i]]) { othersAfterOK = NO; break; }
            }
        }
    }
    if (!(liveAfterOK && intsA && chgAfterOK && othersAfterOK)) {
        XYZAdvSlotSaveUnconfirmed = YES;
        if (error) *error = XYZAdvUnconfirmedError([NSString stringWithFormat:
            @"已调用保存，但保存后状态核对异常（live=%d ints=%d chg=%d others=%d）；请重启核对，勿重复操作；%@",
            liveAfterOK, intsA, chgAfterOK, othersAfterOK, XYZAdvSlotLockMessage()]);
        return NO;
    }

    if (outResult) {
        NSDictionary *oldRow = byId[@(oldID)] ?: @{};
        *outResult = @{
            @"beforeIDs": idsBefore,
            @"afterIDs": idsAfter,
            @"slot": @(firstSlot),
            @"targetSlots": sortedSlots,
            @"changedCount": @(touchedSlots.count),
            @"oldID": @(oldID),
            @"newID": @(newID),
            @"oldAttr": oldRow[@"attr"] ?: @"",
            @"oldVal": oldRow[@"val"] ?: @(0),
            @"newAttr": newRow[@"attr"] ?: @"",
            @"newVal": newRow[@"val"] ?: @(0),
            @"newType": newRow[@"type"] ?: @(0),
            @"newColor": newRow[@"color"] ?: @(0),
            @"backupFile": backupKey,
            @"backupPath": backupPath,
        };
    }
    XYZTrace(@"slot edit done (v0.14.3) uid=%lld slot=%ld id=%d -> %d",
             (long long)uid, (long)firstSlot, oldID, newID);
    if (error) *error = nil;
    return YES;
}

#undef XYZ_SLOT_FAIL

#pragma mark - Popup guard (v40.0.88, mirror of reference FPPopupGuard*)

static BOOL gXYZPopupGuardEnabled = NO;
static NSTimer *gXYZPopupGuardTimer = nil;
static uint64_t gXYZPopupGuardGeneration = 0;
static void *gXYZPopupTipsClass = NULL;
static void *gXYZPopupSureField = NULL;
static void *gXYZPopupCancelField = NULL;
static void *gXYZPopupMgrClass = NULL;
static NSString *gXYZPopupGuardStatus = nil;
static NSString *gXYZPopupGuardLastFailure = nil;
static NSUInteger gXYZPopupGuardClearEvents = 0;
static NSUInteger gXYZPopupGuardClearedFields = 0;
static double gXYZPopupGuardLastGateCheck = 0;
static BOOL gXYZPopupGuardLastGateOK = NO;
static dispatch_once_t gXYZPopupGuardObserverOnce;

static NSString *XYZPopupGuardClassLabel(void *klass) {
    if (!klass) return @"?";
    return [XYZI2 qualifiedClassNameOfClass:klass] ?: @"?";
}

static NSString *XYZPopupGuardDiagForClass(void *klass) {
    if (!klass) return @"?";
    NSString *q = XYZPopupGuardClassLabel(klass);
    NSString *img = [XYZI2 imageNameOfClass:klass] ?: @"?";
    NSMutableString *s = [NSMutableString stringWithFormat:@"%@ [%@]", q, img];
    void *sf = [XYZI2 fieldNamed:"Sure" onClass:klass];
    void *cf = [XYZI2 fieldNamed:"Cancel" onClass:klass];
    if (sf || cf) {
        void *sp = sf ? [XYZI2 parentClassOfField:sf] : NULL;
        void *cp = cf ? [XYZI2 parentClassOfField:cf] : NULL;
        [s appendFormat:@" Sure=%@(flags=0x%x,parent=%@) Cancel=%@(flags=0x%x,parent=%@)",
         sf ? ([XYZI2 typeNameOfFieldNamed:@"Sure" onClass:klass] ?: @"?") : @"-",
         sf ? [XYZI2 flagsOfField:sf] : 0u,
         sp ? XYZPopupGuardClassLabel(sp) : @"-",
         cf ? ([XYZI2 typeNameOfFieldNamed:@"Cancel" onClass:klass] ?: @"?") : @"-",
         cf ? [XYZI2 flagsOfField:cf] : 0u,
         cp ? XYZPopupGuardClassLabel(cp) : @"-"];
    }
    return s;
}

// Read-only diagnostics for a failed Prepare: candidate classes / fields /
// get_TipMgr methods. Never prints object pointers or delegate values.
static NSString *XYZPopupGuardCandidateDiagnostics(void) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSMutableSet<NSValue *> *seen = [NSMutableSet set];
    int emitted = 0;
    for (NSString *frag in @[@"Tip", @"Window", @"Popup"]) {
        NSArray<NSValue *> *ptrs = [XYZI2 classesMatchingNameFragment:frag limit:20];
        for (NSValue *v in ptrs) {
            if (emitted >= 30) break;
            if ([seen containsObject:v]) continue;
            [seen addObject:v];
            [parts addObject:XYZPopupGuardDiagForClass(v.pointerValue)];
            emitted++;
        }
        if (emitted >= 30) break;
    }
    NSString *merged = parts.count ? [parts componentsJoinedByString:@"; "] : @"(无匹配类)";
    if (merged.length > 1400) merged = [[merged substringToIndex:1400] stringByAppendingString:@"…"];
    return merged;
}

static NSString *XYZPopupGuardMgrDiag(void *mgr) {
    if (!mgr) return @"MgrUtil=未找到";
    NSMutableArray<NSString *> *sigs = [NSMutableArray array];
    for (NSString *frag in @[@"Tip", @"Popup", @"Window"]) {
        NSArray<NSString *> *s = [XYZI2 signaturesOfMethodsOnClass:mgr containing:frag limit:10 total:NULL];
        [sigs addObjectsFromArray:s ?: @[]];
    }
    NSString *sig = [XYZI2 fullSignatureOfMethodNamed:"get_TipMgr" argc:0 onClass:mgr] ?: @"?";
    NSString *out = [NSString stringWithFormat:
        @"MgrUtil=%@ [%@] static0=%d sig=%@ candidates=[%@]",
        XYZPopupGuardClassLabel(mgr), [XYZI2 imageNameOfClass:mgr] ?: @"?",
        [XYZI2 methodIsStatic:mgr name:"get_TipMgr" argc:0] ? 1 : 0,
        sig, [sigs componentsJoinedByString:@" | "]];
    if (out.length > 900) out = [[out substringToIndex:900] stringByAppendingString:@"…"];
    return out;
}

static void XYZPopupGuardResetCache(void) {
    gXYZPopupTipsClass = NULL;
    gXYZPopupSureField = NULL;
    gXYZPopupCancelField = NULL;
    gXYZPopupMgrClass = NULL;
    gXYZPopupGuardLastGateCheck = 0;
    gXYZPopupGuardLastGateOK = NO;
}

static BOOL XYZPopupGuardPrepare(NSString **whyOut) {
    if (whyOut) *whyOut = nil;
    if (![XYZI2 ready]) {
        if (whyOut) *whyOut = @"游戏运行时尚未就绪";
        return NO;
    }
    if (![XYZI2 fieldAccessAPIsAvailable]) {
        if (whyOut) *whyOut = @"缺少安全字段访问接口，未使用原始偏移回退";
        return NO;
    }
    void *tips = OXAdvCls(@"tips_window");
    if (!tips) {
        if (whyOut) *whyOut = [NSString stringWithFormat:@"未找到 PopupWin 类；候选：%@",
                               XYZPopupGuardCandidateDiagnostics()];
        return NO;
    }
    void *sure = [XYZI2 fieldNamed:"Sure" onClass:tips];
    void *cancel = [XYZI2 fieldNamed:"Cancel" onClass:tips];
    NSString *sureType = [XYZI2 typeNameOfFieldNamed:@"Sure" onClass:tips];
    NSString *cancelType = [XYZI2 typeNameOfFieldNamed:@"Cancel" onClass:tips];
    void *sureParent = sure ? [XYZI2 parentClassOfField:sure] : NULL;
    void *cancelParent = cancel ? [XYZI2 parentClassOfField:cancel] : NULL;
    uint32_t sureFlags = sure ? [XYZI2 flagsOfField:sure] : 0;
    uint32_t cancelFlags = cancel ? [XYZI2 flagsOfField:cancel] : 0;
    BOOL fieldsOK = sure && cancel &&
        sureParent == tips && cancelParent == tips &&
        (sureFlags & 0x70u) == 0x10u && (cancelFlags & 0x70u) == 0x10u &&
        [sureType isEqualToString:@"UnityEngine.Events.UnityAction"] &&
        [cancelType isEqualToString:@"UnityEngine.Events.UnityAction"];
    if (!fieldsOK) {
        if (whyOut) *whyOut = [NSString stringWithFormat:
            @"Sure/Cancel 字段类型或静态属性不匹配（PopupWin=%@；Sure type=%@ flags=0x%x parent=%@；Cancel type=%@ flags=0x%x parent=%@）",
            XYZPopupGuardDiagForClass(tips),
            sureType ?: @"(missing)", sureFlags, sureParent ? XYZPopupGuardClassLabel(sureParent) : @"-",
            cancelType ?: @"(missing)", cancelFlags, cancelParent ? XYZPopupGuardClassLabel(cancelParent) : @"-"];
        return NO;
    }
    void *mgr = OXAdvCls(@"utral_mgr_util");
    if (!mgr || ![XYZI2 methodIsStatic:mgr name:"get_TipMgr" argc:0]) {
        if (whyOut) *whyOut = [NSString stringWithFormat:@"活动弹窗管理器入口不匹配（%@）",
                               XYZPopupGuardMgrDiag(mgr)];
        return NO;
    }
    gXYZPopupTipsClass = tips;
    gXYZPopupSureField = sure;
    gXYZPopupCancelField = cancel;
    gXYZPopupMgrClass = mgr;
    return YES;
}

// Pure read-only state check: gate + get_TipMgr + object class + sentinel reads
// of Sure/Cancel. Writes nothing; shared by the enable probe and ApplyOnce.
static BOOL XYZPopupGuardReadFields(void **outSure, void **outCancel, NSString **whyOut) {
    if (outSure) *outSure = NULL;
    if (outCancel) *outCancel = NULL;
    if (whyOut) *whyOut = nil;
    if (![NSThread isMainThread]) {
        if (whyOut) *whyOut = @"必须在主线程运行";
        return NO;
    }
    UIApplication *app = [UIApplication sharedApplication];
    if (!app || app.applicationState != UIApplicationStateActive) {
        if (whyOut) *whyOut = @"应用不在前台";
        return NO;
    }
    double now = CFAbsoluteTimeGetCurrent();
    if (!gXYZPopupGuardLastGateOK || now - gXYZPopupGuardLastGateCheck >= 5.0) {
        XYZLicenseManager *lm = [XYZLicenseManager shared];
        BOOL ok = lm && [lm hasFeature:OXS_F_ADV()] && [lm hasFreshOnlineCheck] &&
                  _ox_inline_adv_ok(0x5DA3F604u);
        gXYZPopupGuardLastGateCheck = now;
        gXYZPopupGuardLastGateOK = ok;
        if (!ok) {
            if (whyOut) *whyOut = OXS_E_OFFLINE();
            return NO;
        }
    }
    if (!gXYZPopupTipsClass || !gXYZPopupSureField || !gXYZPopupCancelField || !gXYZPopupMgrClass) {
        if (whyOut) *whyOut = @"弹窗处理尚未准备好";
        return NO;
    }
    if (![XYZI2 hasMethod:gXYZPopupMgrClass name:"get_TipMgr" argc:0] ||
        ![XYZI2 methodIsStatic:gXYZPopupMgrClass name:"get_TipMgr" argc:0]) {
        if (whyOut) *whyOut = @"活动弹窗管理器入口不匹配";
        return NO;
    }
    void *exc = NULL;
    void *obj = [XYZI2 invokeOn:NULL class:gXYZPopupMgrClass method:"get_TipMgr"
                           argc:0 params:NULL exception:&exc];
    if (exc) {
        NSString *es = [XYZI2 formatIl2CppException:exc maxLength:160];
        if (whyOut) *whyOut = [NSString stringWithFormat:@"get_TipMgr 调用异常（%@）", es ?: @"?"];
        return NO;
    }
    if (!obj) {
        if (whyOut) *whyOut = @"请先进入游戏大厅，弹窗管理器尚未就绪";
        return NO;
    }
    void *objCls = [XYZI2 classOfObject:obj];
    if (objCls != gXYZPopupTipsClass) {
        if (whyOut) *whyOut = [NSString stringWithFormat:@"活动弹窗对象类型不匹配（实际=%@ [%@]）",
                               objCls ? XYZPopupGuardClassLabel(objCls) : @"?",
                               objCls ? ([XYZI2 imageNameOfClass:objCls] ?: @"?") : @"?"];
        return NO;
    }
    void *sureVal = NULL, *cancelVal = NULL;
    if (![XYZI2 staticGetObjectField:gXYZPopupSureField outValue:&sureVal] ||
        ![XYZI2 staticGetObjectField:gXYZPopupCancelField outValue:&cancelVal]) {
        if (whyOut) *whyOut = @"读取 Sure/Cancel 静态字段失败";
        return NO;
    }
    if (outSure) *outSure = sureVal;
    if (outCancel) *outCancel = cancelVal;
    return YES;
}

static BOOL XYZPopupGuardApplyOnce(NSString **whyOut) {
    void *sureVal = NULL, *cancelVal = NULL;
    if (!XYZPopupGuardReadFields(&sureVal, &cancelVal, whyOut)) return NO;
    BOOL clearSure = (sureVal != NULL);
    BOOL clearCancel = (cancelVal != NULL);
    if (clearSure && ![XYZI2 staticSetObjectFieldToNull:gXYZPopupSureField]) {
        if (whyOut) *whyOut = @"清空 Sure 字段失败";
        return NO;
    }
    if (clearCancel && ![XYZI2 staticSetObjectFieldToNull:gXYZPopupCancelField]) {
        if (whyOut) *whyOut = @"清空 Cancel 字段失败";
        return NO;
    }
    // Always sentinel-read both fields after the (optional) clear, matching the
    // reference: this also proves the getter path works when nothing was set.
    void *sureAfter = NULL, *cancelAfter = NULL;
    if (![XYZI2 staticGetObjectField:gXYZPopupSureField outValue:&sureAfter] ||
        ![XYZI2 staticGetObjectField:gXYZPopupCancelField outValue:&cancelAfter] ||
        sureAfter != NULL || cancelAfter != NULL) {
        if (whyOut) *whyOut = @"清空后校验失败，已停止持续处理";
        return NO;
    }
    if (clearSure || clearCancel) {
        gXYZPopupGuardClearEvents++;
        if (clearSure) gXYZPopupGuardClearedFields++;
        if (clearCancel) gXYZPopupGuardClearedFields++;
        gXYZPopupGuardStatus = [NSString stringWithFormat:@"已开启（已清空 %lu 次，共 %lu 字段）",
                                (unsigned long)gXYZPopupGuardClearEvents,
                                (unsigned long)gXYZPopupGuardClearedFields];
        XYZTrace(@"popupGuard: cleared Sure=%d Cancel=%d events=%lu fields=%lu",
                 clearSure ? 1 : 0, clearCancel ? 1 : 0,
                 (unsigned long)gXYZPopupGuardClearEvents,
                 (unsigned long)gXYZPopupGuardClearedFields);
    }
    return YES;
}

static void XYZPopupGuardStop(NSString *reason, BOOL userInitiated) {
    gXYZPopupGuardGeneration++;
    if (gXYZPopupGuardTimer) {
        [gXYZPopupGuardTimer invalidate];
        gXYZPopupGuardTimer = nil;
    }
    BOOL wasEnabled = gXYZPopupGuardEnabled;
    gXYZPopupGuardEnabled = NO;
    XYZPopupGuardResetCache();
    if (userInitiated) {
        gXYZPopupGuardStatus = @"已关闭";
    } else {
        gXYZPopupGuardStatus = [NSString stringWithFormat:@"已关闭（%@；需手动重新开启）", reason ?: @"弹窗处理失败"];
    }
    if (wasEnabled) XYZTrace(@"popupGuard: off reason=%@", userInitiated ? @"user" : (reason ?: @"?"));
}

static void XYZPopupGuardTimerFired(uint64_t gen) {
    if (!gXYZPopupGuardEnabled || gen != gXYZPopupGuardGeneration) return;
    NSString *why = nil;
    if (!XYZPopupGuardApplyOnce(&why)) {
        gXYZPopupGuardLastFailure = why;
        XYZPopupGuardStop(why ?: @"弹窗处理失败", NO);
    }
}

static void XYZPopupGuardInstallObserver(void) {
    dispatch_once(&gXYZPopupGuardObserverOnce, ^{
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationWillResignActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(__unused NSNotification *note) {
            if (gXYZPopupGuardEnabled) {
                XYZPopupGuardStop(@"应用不在前台", NO);
            }
        }];
    });
}

+ (BOOL)isPopupGuardEnabled { return gXYZPopupGuardEnabled; }

+ (NSString *)popupGuardStatusSummary {
    if (gXYZPopupGuardStatus.length) return gXYZPopupGuardStatus;
    return gXYZPopupGuardEnabled ? @"已开启（等待弹窗）" : @"已关闭";
}

+ (BOOL)setPopupGuardEnabled:(BOOL)enabled error:(NSError **)error {
    if (error) *error = nil;
    if (![NSThread isMainThread]) {
        if (error) *error = XYZAdvError(@"必须在主线程操作");
        return NO;
    }
    if (!enabled) {
        XYZPopupGuardStop(@"", YES);
        return YES;
    }
    if (gXYZPopupGuardEnabled) return YES;
    UIApplication *app = [UIApplication sharedApplication];
    if (!app || app.applicationState != UIApplicationStateActive) {
        if (error) *error = XYZAdvError(@"应用不在前台，无法开启弹窗处理");
        return NO;
    }
    XYZLicenseManager *lm = [XYZLicenseManager shared];
    if (![lm hasFeature:OXS_F_ADV()]) {
        if (error) *error = XYZAdvError(OXS_E_TIER());
        return NO;
    }
    if (![lm hasFreshOnlineCheck]) {
        if (error) *error = XYZAdvError(OXS_E_OFFLINE());
        return NO;
    }
    if (!_ox_inline_adv_ok(0x6EB40705u)) {
        if (error) *error = XYZAdvError(OXS_E_AUTH_FAIL());
        return NO;
    }
    XYZPopupGuardResetCache();
    gXYZPopupGuardClearEvents = 0;
    gXYZPopupGuardClearedFields = 0;
    gXYZPopupGuardStatus = nil;
    gXYZPopupGuardLastFailure = nil;
    gXYZPopupGuardLastGateCheck = CFAbsoluteTimeGetCurrent();
    gXYZPopupGuardLastGateOK = YES;
    NSString *why = nil;
    if (!XYZPopupGuardPrepare(&why)) {
        gXYZPopupGuardLastFailure = why;
        gXYZPopupGuardStatus = [NSString stringWithFormat:@"已关闭（%@）", why ?: @"准备失败"];
        XYZTrace(@"popupGuard: prepare fail %@", why ?: @"?");
        if (error) *error = XYZAdvError(why ?: @"弹窗处理准备失败");
        return NO;
    }
    // Read-only probe first (gate + get_TipMgr + class + sentinel reads): zero
    // writes if the manager is not ready or any precondition mismatch.
    if (!XYZPopupGuardReadFields(NULL, NULL, &why)) {
        gXYZPopupGuardLastFailure = why;
        gXYZPopupGuardStatus = [NSString stringWithFormat:@"已关闭（%@）", why ?: @"弹窗处理启动检查失败"];
        XYZTrace(@"popupGuard: probe fail %@", why ?: @"?");
        XYZPopupGuardResetCache();
        if (error) *error = XYZAdvError(why ?: @"弹窗处理启动检查失败");
        return NO;
    }
    gXYZPopupGuardEnabled = YES;
    gXYZPopupGuardGeneration++;
    uint64_t gen = gXYZPopupGuardGeneration;
    gXYZPopupGuardStatus = @"已开启（等待弹窗）";
    XYZPopupGuardInstallObserver();
    gXYZPopupGuardTimer = [NSTimer timerWithTimeInterval:0.25 repeats:YES
                                                   block:^(NSTimer * _Nonnull timer) {
        (void)timer;
        XYZPopupGuardTimerFired(gen);
    }];
    [[NSRunLoop mainRunLoop] addTimer:gXYZPopupGuardTimer forMode:NSRunLoopCommonModes];
    XYZTrace(@"popupGuard: enabled");
    // Immediate first tick mirrors the reference (enable, then Apply): it may
    // clear an already-visible popup callback; a failure stops the guard.
    if (!XYZPopupGuardApplyOnce(&why)) {
        gXYZPopupGuardLastFailure = why;
        XYZPopupGuardStop(why ?: @"弹窗处理失败", NO);
        if (error) *error = XYZAdvError(why ?: @"弹窗处理首次执行失败");
        return NO;
    }
    return YES;
}

#pragma mark - v40.0.90 remaining features

// Session locks only (cleared by process restart). They isolate write domains
// when a post-save / post-call state cannot be confirmed.
static BOOL XYZAdvRoleDomainLocked = NO;   // role + skin shared domain
static BOOL XYZAdvStageDomainLocked = NO;
static BOOL XYZAdvPVPSubmitted = NO;
static NSMutableSet<NSNumber *> *XYZAdvSkinPendingIDs = nil;
// v41.0.11: session registry of forced-wear skin patches (keyed by family baseId).
// Preserved across GameArchiveManager.SaveData / SaveDatas.SaveRole during
// local flush & cloud upload so SaveRole does not overwrite token7 back to 0.
static NSMutableDictionary<NSNumber *, NSDictionary *> *gOXForcedWearMap = nil;

static void XYZAdvForcedWearRecord(int32_t baseId, int32_t skinId, int32_t roleId,
                                   int64_t uid, NSString *apiKey, NSString *rawKey, BOOL adaptive) {
    if (baseId <= 0 || skinId <= 0 || skinId == baseId || apiKey.length == 0) return;
    if (!gOXForcedWearMap) gOXForcedWearMap = [NSMutableDictionary dictionary];
    gOXForcedWearMap[@(baseId)] = @{
        @"baseId": @(baseId),
        @"skinId": @(skinId),
        @"roleId": @(roleId),
        @"uid": @(uid),
        @"apiKey": [apiKey copy],
        @"rawKey": rawKey ? [rawKey copy] : @"",
        @"adaptive": @(adaptive ? 1 : 0),
    };
    XYZTrace(@"[forced-wear] registered base=%d skin=%d role=%d uid=%lld key=%@ total=%lu",
             baseId, skinId, roleId, (long long)uid, apiKey, (unsigned long)gOXForcedWearMap.count);
}

static void XYZAdvForcedWearClearSkin(int32_t skinId) {
    if (!gOXForcedWearMap.count || skinId <= 0) return;
    NSMutableArray<NSNumber *> *drop = [NSMutableArray array];
    for (NSNumber *k in gOXForcedWearMap) {
        NSDictionary *entry = gOXForcedWearMap[k];
        if ([entry[@"skinId"] intValue] == skinId) [drop addObject:k];
    }
    for (NSNumber *k in drop) {
        [gOXForcedWearMap removeObjectForKey:k];
        XYZTrace(@"[forced-wear] cleared base=%@ skin=%d", k, skinId);
    }
}

static NSString *XYZAdvTimestamp(void) {
    static NSDateFormatter *f = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        f = [[NSDateFormatter alloc] init];
        f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        f.dateFormat = @"yyyyMMdd-HHmmss-SSS";
    });
    return [f stringFromDate:[NSDate date]];
}

static BOOL XYZAdvWriteBackupVerified(NSString *key, NSDictionary *obj, NSString **why) {
    if (why) *why = nil;
    if (key.length == 0 || ![obj isKindOfClass:[NSDictionary class]]) {
        if (why) *why = @"备份参数无效";
        return NO;
    }
    if (!XYZAdvWriteBackup(key, obj)) {
        if (why) *why = @"写入备份文件失败";
        return NO;
    }
    @try {
        NSArray<NSString *> *dirs =
            NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
        NSString *dir = [(dirs.firstObject ?: NSTemporaryDirectory())
                          stringByAppendingPathComponent:@"OXBackups"];
        NSString *path = [dir stringByAppendingPathComponent:
                               [key stringByAppendingString:@".json"]];
        NSData *data = [NSData dataWithContentsOfFile:path];
        if (data.length == 0) {
            if (why) *why = @"备份回读为空";
            return NO;
        }
        id o = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        if (![o isKindOfClass:[NSDictionary class]] || ![o isEqual:obj]) {
            if (why) *why = @"备份回读不一致";
            return NO;
        }
    } @catch (__unused NSException *e) {
        if (why) *why = @"备份回读异常";
        return NO;
    }
    return YES;
}

static NSError *XYZAdvUnconfirmedErr(NSString *msg) {
    return [NSError errorWithDomain:kXYZAdvErrorDomain code:1
                           userInfo:@{NSLocalizedDescriptionKey: msg ?: @"结果未确认",
                                      @"XYZUnconfirmed": @YES}];
}

// Exact-name field reads (never property getters).
static BOOL XYZAdvReadFieldInt(void *obj, NSString *field, int32_t *out) {
    if (out) *out = 0;
    if (!obj || field.length == 0) return NO;
    void *v = [XYZI2 fieldObjectNamed:field on:obj];
    return v && [XYZI2 readIntFromObject:v value:out];
}

static NSString *XYZAdvReadFieldString(void *obj, NSString *field) {
    void *v = [XYZI2 fieldObjectNamed:field on:obj];
    return v ? [XYZI2 stringFromIl2Cpp:v] : nil;
}

static BOOL XYZAdvMethodContract(void *klass, const char *name, NSArray<NSString *> *params,
                                 NSString *ret, BOOL wantStatic) {
    if (!klass || !name || !params || !ret) return NO;
    return [XYZI2 resolveMethodExact:name argc:(int)params.count onClassOrParents:klass
                          wantStatic:wantStatic retType:ret params:params reason:NULL] != NULL;
}

// Reference 0x328bc + 0x32c34 exact invocation. obj == NULL means a static
// method on `klass`; obj != NULL means an instance method on `obj` (klass is
// its class). Returns the raw invoke result, or NULL with *whyOut set on any
// failure (resolve failure, receiver mismatch or game exception). *excOut gets
// the il2cpp exception pointer when the game method threw.
static void *XYZAdvInvokeExact(void *obj, void *klass, const char *name,
                               NSString *ret, NSArray<NSString *> *ptypes,
                               void **params,
                               void **excOut, NSString **whyOut) {
    void *exc = NULL;
    NSString *why = nil;
    void *r = [XYZI2 invokeExactOn:obj class:klass method:name retType:ret
                        paramTypes:ptypes params:params exception:&exc reason:&why];
    if (excOut) *excOut = exc;
    if (whyOut) *whyOut = why;
    return r;
}

// Diagnostics-only: human-readable breakdown of a contract check.
static NSString *XYZAdvContractBreakdown(void *klass, const char *name, NSArray<NSString *> *params,
                                         NSString *ret, BOOL wantStatic) {
    if (!klass || !name) return @"no-class";
    void *m = [XYZI2 resolveMethodExact:name argc:(int)params.count onClassOrParents:klass
                             wantStatic:wantStatic retType:ret params:params reason:NULL];
    if (m) return @"OK";
    NSString *why = nil;
    [XYZI2 resolveMethodExact:name argc:(int)params.count onClassOrParents:klass
                   wantStatic:wantStatic retType:ret params:params reason:&why];
    NSString *rt = [XYZI2 returnTypeNameOfMethodNamed:name argc:(int)params.count onClass:klass];
    NSArray<NSString *> *pt = [XYZI2 paramClassNamesOf:klass method:name argc:(int)params.count];
    NSArray<NSString *> *sigs = [XYZI2 signaturesOfMethodsNamed:name onClassAndParents:klass limit:6];
    return [NSString stringWithFormat:@"FAIL(%@) has=%d static=%d ret=%@ params=%@ sigs=[%@]",
            why ?: @"?", [XYZI2 hasMethod:klass name:name argc:(int)params.count] ? 1 : 0,
            [XYZI2 methodIsStatic:klass name:name argc:(int)params.count] ? 1 : 0,
            rt ?: @"?", [pt componentsJoinedByString:@","] ?: @"?",
            [sigs componentsJoinedByString:@" ; "]];
}

// Safe field write: refuses plain ObscuredInt (would take the field_set_value
// path), supports hardened ObscuredInt / Int32 / enum / Boolean only.
static BOOL XYZAdvWriteFieldSafe(void *obj, NSString *field, int32_t value,
                                 BOOL *restoreFailed, NSString **why) {
    if (restoreFailed) *restoreFailed = NO;
    if (why) *why = nil;
    NSString *kind = nil;
    NSString *reason = nil;
    BOOL ok = [XYZI2 writeIntFieldRawExact:obj fieldName:field value:value kind:&kind reason:&reason];
    if (!ok) {
        if (restoreFailed && [kind containsString:@"restore-failed"]) *restoreFailed = YES;
        if (why) *why = reason ?: [NSString stringWithFormat:@"字段 %@ 写入失败", field];
    }
    return ok;
}

static BOOL XYZAdvRestoreRawField(void *obj, NSString *field, NSData *raw, int32_t oldVal,
                                  NSString **why) {
    if (why) *why = nil;
    if (!raw || raw.length == 0) {
        if (why) *why = [NSString stringWithFormat:@"字段 %@ 缺少原始字节备份", field];
        return NO;
    }
    NSString *rwhy = nil;
    BOOL w = [XYZI2 writeRawBytes:obj name:field data:raw reason:&rwhy];
    NSData *after = [XYZI2 rawBytesOfMember:obj name:field];
    BOOL same = after && after.length == raw.length &&
                memcmp(after.bytes, raw.bytes, raw.length) == 0;
    int32_t now = 0;
    BOOL valOK = XYZAdvReadFieldInt(obj, field, &now) && now == oldVal;
    if (w && same && valOK) return YES;
    if (why) *why = [NSString stringWithFormat:@"字段 %@ 还原失败（%@，字节一致=%d，值=%d）",
                     field, rwhy ?: @"-", same, now];
    return NO;
}

#pragma mark - Role helpers (v40.0.90)

static void *__attribute__((unused)) XYZAdvResolveRealHero(void *manager, void *hero, int32_t roleID) {
    void *mc = manager ? XYZAdvObjectClass(manager) : NULL;
    if (!mc || !hero) return hero;
    void *real = NULL;
    void *exc = NULL;
    if ([XYZI2 hasMethod:mc name:"FindRoleNotClone" argc:1]) {
        real = [XYZI2 invokeAdaptiveOn:manager class:mc method:"FindRoleNotClone"
                           objArgument:hero intArgument:roleID exception:&exc];
        if (exc) real = NULL;
    }
    if (!real && [XYZI2 hasMethod:mc name:"FindRoleInRolelist" argc:1]) {
        exc = NULL;
        real = [XYZI2 invokeAdaptiveOn:manager class:mc method:"FindRoleInRolelist"
                           objArgument:hero intArgument:roleID exception:&exc];
        if (exc) real = NULL;
    }
    return real ?: hero;
}

static void *XYZAdvRoleManagerRef(void) {
    // Reference 0x37c24: get_RoleDatas on UtralMgrUtil first.
    return OXAdvMgr(@"role_alt", @"role_mgr");
}

static void *XYZAdvRoleListOf(void *manager) {
    if (!manager) return NULL;
    if ([[XYZI2 classNameOf:manager] containsString:@"List"]) return manager;
    void *l = [XYZI2 fieldObjectNamed:@"roleList" on:manager];
    if (l) return l;
    return [XYZI2 getObjectMember:manager
                            names:@[@"roleList", @"RoleList", @"Roles", @"RoleDatas"]
                             used:NULL];
}

// Reference _FPRoleLoad list source: RoleDataManager.get_RoleList() (instance,
// 0 args, List<HeroData>); every element must be an exact HeroData with a
// positive, unique RoleID (reference 0x37bcc/0x37e98-0x38060).
static void *__attribute__((unused)) XYZAdvRoleListRef(NSString **why) {
    if (why) *why = nil;
    void *manager = XYZAdvRoleManagerRef();
    void *mc = XYZAdvObjectClass(manager);
    if (!manager || !mc) { if (why) *why = @"RoleMgr 不可用"; return NULL; }
    if (!XYZAdvMethodContract(mc, "get_RoleList", @[], @"System.Collections.Generic.List<HeroData>", NO)) {
        if (why) *why = [NSString stringWithFormat:@"get_RoleList 契约不符：%@",
                         XYZAdvContractBreakdown(mc, "get_RoleList", @[], @"System.Collections.Generic.List<HeroData>", NO)];
        return NULL;
    }
    void *exc = NULL;
    void *list = [XYZI2 invokeOn:manager class:mc method:"get_RoleList" argc:0 params:NULL exception:&exc];
    if (exc || !list) { if (why) *why = @"get_RoleList 调用失败"; return NULL; }
    int32_t n = [XYZI2 listCount:list];
    if (n < 0 || n > 4096) { if (why) *why = [NSString stringWithFormat:@"RoleList 数量异常(%d)", n]; return NULL; }
    void *heroClass = OXAdvCls(@"hero_data");
    if (!heroClass) { if (why) *why = @"HeroData 类缺失"; return NULL; }
    NSMutableSet<NSNumber *> *ids = [NSMutableSet set];
    for (int32_t i = 0; i < n; i++) {
        void *it = [XYZI2 listItem:list index:i];
        if (!it || XYZAdvObjectClass(it) != heroClass) {
            if (why) *why = [NSString stringWithFormat:@"RoleList[%d] 不是 HeroData", i];
            return NULL;
        }
        int32_t rid = 0;
        if (!XYZAdvReadFieldInt(it, @"RoleID", &rid) || rid <= 0) {
            if (why) *why = [NSString stringWithFormat:@"RoleList[%d] RoleID 不可读或非正", i];
            return NULL;
        }
        if ([ids containsObject:@(rid)]) {
            if (why) *why = [NSString stringWithFormat:@"RoleList RoleID 重复(%d)", rid];
            return NULL;
        }
        [ids addObject:@(rid)];
    }
    return list;
}

static void *__attribute__((unused)) XYZAdvRoleFindUnique(void *list, int32_t roleID, int *outCount, NSString **why) {
    if (outCount) *outCount = 0;
    if (!list || roleID <= 0) { if (why) *why = @"角色ID无效"; return NULL; }
    int32_t n = [XYZI2 listCount:list];
    if (n < 0 || n > 4096) { if (why) *why = @"RoleList 数量异常"; return NULL; }
    int count = 0;
    void *found = NULL;
    for (int32_t i = 0; i < n; i++) {
        void *it = [XYZI2 listItem:list index:i];
        int32_t rid = 0;
        if (it && XYZAdvReadFieldInt(it, @"RoleID", &rid) && rid == roleID) {
            count++;
            found = it;
        }
    }
    if (outCount) *outCount = count;
    if (count != 1) {
        if (why) *why = [NSString stringWithFormat:@"RoleList 中 RoleID=%d 匹配数=%d", roleID, count];
        return NULL;
    }
    return found;
}

static void *__attribute__((unused)) XYZAdvRoleFindInRolelist(void *manager, int32_t roleID, NSString **why) {
    if (why) *why = nil;
    void *mc = XYZAdvObjectClass(manager);
    if (!manager || !mc || !XYZAdvMethodContract(mc, "FindRoleInRolelist", @[@"System.Int32"], @"HeroData", NO)) {
        if (why) *why = @"FindRoleInRolelist(Int32)->HeroData 契约不符";
        return NULL;
    }
    int32_t r = roleID;
    void *params[1] = { &r };
    void *exc = NULL;
    void *h = [XYZI2 invokeOn:manager class:mc method:"FindRoleInRolelist" argc:1 params:params exception:&exc];
    if (exc) {
        if (why) *why = [NSString stringWithFormat:@"FindRoleInRolelist 异常：%@",
                         [XYZI2 formatIl2CppException:exc maxLength:80] ?: @"?"];
        return NULL;
    }
    return h;
}

// Reference _ROwned 0x3aea0: isOwn (ObscuredBool -> Boolean) == true AND
// RoleDataManager.CheckRoleOwnOrNot(HeroData) -> Boolean == true.
static BOOL __attribute__((unused)) XYZAdvRoleOwnedRef(void *manager, void *hero, NSString **why) {
    if (why) *why = nil;
    int32_t own = -1;
    BOOL isOwnOK = hero && XYZAdvReadFieldInt(hero, @"isOwn", &own);
    if (!isOwnOK || own != 1) {
        if (why) *why = [NSString stringWithFormat:@"isOwn 读取%@ 值=%d",
                         isOwnOK ? @"成功" : @"失败", own];
        return NO;
    }
    void *mc = XYZAdvObjectClass(manager);
    if (!manager || !mc || !XYZAdvMethodContract(mc, "CheckRoleOwnOrNot", @[@"HeroData"], @"System.Boolean", NO)) {
        if (why) *why = [NSString stringWithFormat:@"CheckRoleOwnOrNot(HeroData)->Boolean 契约不符：%@",
                         mc ? XYZAdvContractBreakdown(mc, "CheckRoleOwnOrNot", @[@"HeroData"], @"System.Boolean", NO) : @"no-class"];
        return NO;
    }
    void *params[1] = { hero };
    void *exc = NULL;
    void *rv = [XYZI2 invokeOn:manager class:mc method:"CheckRoleOwnOrNot" argc:1 params:params exception:&exc];
    int32_t okb = 0;
    if (exc || !rv || ![XYZI2 readIntFromObject:rv value:&okb] || okb == 0) {
        if (why) *why = [NSString stringWithFormat:@"CheckRoleOwnOrNot 结果=%d exc=%@",
                         okb, exc ? ([XYZI2 formatIl2CppException:exc maxLength:80] ?: @"?") : @"none"];
        return NO;
    }
    return YES;
}

// v40.0.94: slot-based stability on the field roleList used by the UI and the
// verified old pipeline. Avoids the unverified get_RoleList / FindRoleInRolelist
// / CheckRoleOwnOrNot invocations that coincided with freezes on device.
static BOOL XYZAdvRoleListStable(void *manager, void *list, NSInteger index, void *hero) {
    if (!manager || !list || !hero || index < 0) return NO;
    if (XYZAdvRoleManagerRef() != manager) return NO;
    if (XYZAdvRoleListOf(manager) != list) return NO;
    int32_t n = [XYZI2 listCount:list];
    if (index >= n) return NO;
    if ([XYZI2 listItem:list index:(int32_t)index] != hero) return NO;
    int32_t rid = 0, own = -1;
    if (!XYZAdvReadFieldInt(hero, @"RoleID", &rid) || rid <= 0) return NO;
    return XYZAdvReadFieldInt(hero, @"isOwn", &own) && own == 1;
}

// Optional singleton identity check (only compares managers that were captured).
static BOOL XYZAdvRoleManagersStable(void *degMgr, void *saveMgr) {
    if (degMgr) {
        void *d = OXAdvMgr(@"degree", @"degree_mgr");
        if (d != degMgr) return NO;
    }
    if (saveMgr) {
        void *s = OXAdvMgr(@"save", @"save_datas");
        if (s != saveMgr) return NO;
    }
    return YES;
}

// Reference _RFields 0xd7b20: 19 protected fields (delivered via Plan B advanced vault).
static NSArray<NSString *> *XYZAdvRoleProtectedFields(void) {
    return [[XYZConfigVault shared] advRoleFieldList:@"protected"];
}

// Reference _RExpected exempts the two cached power values from comparison
// ("power"/"powerFrame" keys at 0xe2c00/0xe2c20) because the game recomputes
// them; they are still required to be readable and are backed up.
static BOOL XYZAdvRolePowerFieldExempt(NSString *f) {
    return [f isEqualToString:@"currentPower"] || [f isEqualToString:@"powerCacheFrame"];
}

// Reads the 17 mandatory protected fields plus the two cached-power fields when
// readable (they are exempt from comparison).
static NSDictionary<NSString *, NSNumber *> *XYZAdvReadRoleProtected(void *hero) {
    if (!hero) return nil;
    NSMutableDictionary<NSString *, NSNumber *> *d = [NSMutableDictionary dictionary];
    for (NSString *f in XYZAdvRoleProtectedFields()) {
        int32_t v = 0;
        if (XYZAdvReadFieldInt(hero, f, &v)) {
            d[f] = @(v);
        } else if (!XYZAdvRolePowerFieldExempt(f)) {
            return nil;
        }
    }
    return d;
}

static BOOL XYZAdvCompareRoleProtected(void *hero, NSDictionary<NSString *, NSNumber *> *expected,
                                       NSString *skipField, NSString *label, NSString **why) {
    for (NSString *f in XYZAdvRoleProtectedFields()) {
        if (skipField && [f isEqualToString:skipField]) continue;
        if (XYZAdvRolePowerFieldExempt(f)) continue;
        int32_t now = 0;
        if (!XYZAdvReadFieldInt(hero, f, &now)) {
            if (why) *why = [NSString stringWithFormat:@"%@：字段 %@ 不可读", label, f];
            return NO;
        }
        NSNumber *want = expected[f];
        if (want && now != want.intValue) {
            if (why) *why = [NSString stringWithFormat:@"%@：字段 %@ 变为 %d（期望 %d）",
                             label, f, now, want.intValue];
            return NO;
        }
    }
    return YES;
}

// Safe typed string field reader: only decodes declared System.String; any
// other declared type (e.g. ObscuredString) returns nil instead of treating a
// non-string object as an Il2CppString.
static NSString *XYZAdvReadStringFieldTyped(void *obj, NSString *field) {
    if (!obj || field.length == 0) return nil;
    NSString *tn = [XYZI2 typeNameOfMemberNamed:field on:obj];
    if (!tn) return nil;
    if (![tn isEqualToString:@"System.String"] && ![tn isEqualToString:@"String"]) return nil;
    return XYZAdvReadFieldString(obj, field);
}

static BOOL XYZAdvReadSkillIDs(void *hero, NSArray<NSNumber *> **outIDs, void **outList) {
    if (outIDs) *outIDs = nil;
    if (outList) *outList = NULL;
    if (!hero) return NO;
    void *list = [XYZI2 fieldObjectNamed:@"awakeSkillIds" on:hero];
    if (!list) {
        if (outIDs) *outIDs = @[];
        if (outList) *outList = NULL;
        return YES;
    }
    NSString *cn = [XYZI2 classNameOf:list];
    if (![cn containsString:@"List"]) return NO;
    int32_t n = [XYZI2 listCount:list];
    if (n < 0 || n > 64) return NO;
    NSMutableArray<NSNumber *> *ids = [NSMutableArray array];
    for (int32_t i = 0; i < n; i++) {
        void *it = [XYZI2 listItem:list index:i];
        int32_t v = 0;
        if (!it || ![XYZI2 readIntFromObject:it value:&v]) return NO;
        [ids addObject:@(v)];
    }
    if (outIDs) *outIDs = ids;
    if (outList) *outList = list;
    return YES;
}

static BOOL XYZAdvCloneList(void *list, void **outClone, NSString **why) {
    if (outClone) *outClone = NULL;
    if (why) *why = nil;
    if (!list) { if (why) *why = @"列表为空"; return NO; }
    int32_t n = [XYZI2 listCount:list];
    if (n < 0 || n > 64) { if (why) *why = @"列表数量异常"; return NO; }
    void *cls = XYZAdvObjectClass(list);
    if (![XYZI2 hasMethod:cls name:"GetRange" argc:2]) {
        if (why) *why = @"缺少 GetRange/2";
        return NO;
    }
    int32_t start = 0, count = n;
    void *params[2] = { &start, &count };
    void *exc = NULL;
    NSString *iwhy = nil;
    // Reference _RCloneSkills 0x3a5d0 resolves GetRange(Int32,Int32) by exact
    // signature before invoking; read the exact return type first.
    NSString *rt = [XYZI2 returnTypeNameOfMethodNamed:"GetRange" argc:2 onClass:cls];
    if (!rt || [rt hasPrefix:@"("]) { if (why) *why = @"GetRange 返回类型不可读"; return NO; }
    void *clone = XYZAdvInvokeExact(list, cls, "GetRange", rt,
                                    @[@"System.Int32", @"System.Int32"], params, &exc, &iwhy);
    if (iwhy || exc || !clone || clone == list) {
        if (why) *why = [NSString stringWithFormat:@"GetRange 未返回独立副本（%@）", iwhy ?: @"?"];
        return NO;
    }
    if ([XYZI2 listCount:clone] != n) {
        if (why) *why = @"副本长度不一致";
        return NO;
    }
    for (int32_t i = 0; i < n; i++) {
        void *a = [XYZI2 listItem:list index:i];
        void *b = [XYZI2 listItem:clone index:i];
        int32_t va = 0, vb = 0;
        if (!a || !b || ![XYZI2 readIntFromObject:a value:&va] ||
            ![XYZI2 readIntFromObject:b value:&vb] || va != vb) {
            if (why) *why = @"副本元素不一致";
            return NO;
        }
    }
    if (outClone) *outClone = clone;
    return YES;
}

static BOOL XYZAdvAwakeConstants(int32_t *war, int32_t *guard, int32_t *light) {
    void *cls = OXAdvCls(@"awake_skill_mgr");
    if (!cls) return NO;
    int32_t w = 0, g = 0, l = 0;
    NSString *used = nil;
    if (![XYZI2 readStaticTypedIntOfClass:cls field:"RouteWar" expectedType:@"Int32" value:&w used:&used]) return NO;
    used = nil;
    if (![XYZI2 readStaticTypedIntOfClass:cls field:"RouteGuard" expectedType:@"Int32" value:&g used:&used]) return NO;
    used = nil;
    if (![XYZI2 readStaticTypedIntOfClass:cls field:"RouteLight" expectedType:@"Int32" value:&l used:&used]) return NO;
    if (w < 0 || g < 0 || l < 0) return NO;
    if (w == g || w == l || g == l) return NO;
    if (war) *war = w;
    if (guard) *guard = g;
    if (light) *light = l;
    return YES;
}

static void *XYZAdvAwakeManager(void) {
    return OXAdvMgr(@"awake_skill", @"awake_skill_mgr");
}

static BOOL XYZAdvAwakeContracts(void *mgrClass, NSString **why) {
    if (why) *why = nil;
    BOOL ok =
        XYZAdvMethodContract(mgrClass, "SetAwakeRouteType", @[@"HeroData", @"System.Int32"], @"System.Void", NO) &&
        XYZAdvMethodContract(mgrClass, "SyncSuperAwakeSkillsWithStarLevel", @[@"HeroData"], @"System.Boolean", NO) &&
        XYZAdvMethodContract(mgrClass, "RerollSuperAwakeSkillsForRoute", @[@"HeroData", @"System.Int32"], @"System.Void", NO) &&
        XYZAdvMethodContract(mgrClass, "GetSuperStarCount", @[@"HeroData"], @"System.Int32", NO) &&
        XYZAdvMethodContract(mgrClass, "GetSuperAwakeSkillIdAtSlot", @[@"HeroData", @"System.Int32"], @"System.Int32", NO) &&
        XYZAdvMethodContract(mgrClass, "IsSuperAwakeSkillSlotUnlocked", @[@"HeroData", @"System.Int32"], @"System.Boolean", NO) &&
        XYZAdvMethodContract(mgrClass, "FindAwakeSkillBySkillId", @[@"System.Int32"], @"AwakeSkill", NO);
    if (!ok && why) *why = @"超觉醒路线/同步/槽位/技能Type接口契约不完整";
    void *sk = OXAdvCls(@"awake_skill");
    void *typeClass = sk ? [XYZI2 classOfFieldNamed:sk name:"Type"] : NULL;
    if (!sk || !typeClass) {
        if (why) *why = @"AwakeSkill/Type 字段缺失";
        return NO;
    }
    return ok;
}

static BOOL XYZAdvAwakeVerifySlots(void *mgr, void *mgrClass, void *hero, int32_t route, NSString **why) {
    void *exc = NULL;
    NSString *iwhy = nil;
    void *p1[1] = { hero };
    void *cnt = XYZAdvInvokeExact(mgr, mgrClass, "GetSuperStarCount", @"System.Int32",
                                  @[@"HeroData"], p1, &exc, &iwhy);
    int32_t stars = 0;
    if (iwhy || exc || !cnt || ![XYZI2 readIntFromObject:cnt value:&stars] || stars != 6) {
        if (why) *why = [NSString stringWithFormat:@"GetSuperStarCount 读回不是6（%d，%@）", stars, iwhy ?: @"ok"];
        return NO;
    }
    void *skillClass = OXAdvCls(@"awake_skill");
    for (int32_t slot = 0; slot < 6; slot++) {
        int32_t s = slot;
        void *p2[2] = { hero, &s };
        exc = NULL; iwhy = nil;
        void *ub = XYZAdvInvokeExact(mgr, mgrClass, "IsSuperAwakeSkillSlotUnlocked", @"System.Boolean",
                                     @[@"HeroData", @"System.Int32"], p2, &exc, &iwhy);
        int32_t unlocked = 0;
        if (iwhy || exc || !ub || ![XYZI2 readIntFromObject:ub value:&unlocked] || unlocked == 0) {
            if (why) *why = [NSString stringWithFormat:@"超觉醒槽 %d 未解锁（%@）", slot, iwhy ?: @"0"];
            return NO;
        }
        exc = NULL; iwhy = nil;
        void *ib = XYZAdvInvokeExact(mgr, mgrClass, "GetSuperAwakeSkillIdAtSlot", @"System.Int32",
                                     @[@"HeroData", @"System.Int32"], p2, &exc, &iwhy);
        int32_t sid = 0;
        if (iwhy || exc || !ib || ![XYZI2 readIntFromObject:ib value:&sid] || sid <= 0) {
            if (why) *why = [NSString stringWithFormat:@"超觉醒槽 %d 技能ID非正（%@）", slot, iwhy ?: @"0"];
            return NO;
        }
        int32_t arg = sid;
        void *p3[1] = { &arg };
        exc = NULL; iwhy = nil;
        void *skill = XYZAdvInvokeExact(mgr, mgrClass, "FindAwakeSkillBySkillId", @"AwakeSkill",
                                        @[@"System.Int32"], p3, &exc, &iwhy);
        if (iwhy || exc || !skill || ![[XYZI2 classNameOf:skill] isEqualToString:@"AwakeSkill"]) {
            if (why) *why = [NSString stringWithFormat:@"槽 %d 技能配置缺失（ID=%d，%@）", slot, sid, iwhy ?: @"?"];
            return NO;
        }
        int32_t type = 0;
        if (!XYZAdvReadFieldInt(skill, @"Type", &type) || type != route) {
            if (why) *why = [NSString stringWithFormat:@"槽 %d 技能Type=%d 不等于路线 %d", slot, type, route];
            return NO;
        }
        (void)skillClass;
    }
    return YES;
}

static BOOL XYZAdvDegreeLevelForExp(int32_t exp, int32_t *outLevel, NSString **why) {
    if (why) *why = nil;
    if (outLevel) *outLevel = -1;
    void *dm = OXAdvMgr(@"degree", @"degree_mgr");
    if (!dm) { if (why) *why = @"未找到 DegreeMgr"; return NO; }
    void *c = XYZAdvObjectClass(dm);
    if (!XYZAdvMethodContract(c, "GetDegreeData", @[@"System.Int32"], @"DegreeData", NO)) {
        if (why) *why = @"GetDegreeData 签名不符";
        return NO;
    }
    int32_t e = exp;
    void *params[1] = { &e };
    void *exc = NULL;
    NSString *iwhy = nil;
    void *dd = XYZAdvInvokeExact(dm, c, "GetDegreeData", @"DegreeData",
                                 @[@"System.Int32"], params, &exc, &iwhy);
    if (iwhy || exc || !dd || ![[XYZI2 classNameOf:dd] isEqualToString:@"DegreeData"]) {
        if (why) *why = [NSString stringWithFormat:@"GetDegreeData 调用失败或返回类型不符（%@）", iwhy ?: @"?"];
        return NO;
    }
    int32_t lv = -1;
    if (!XYZAdvReadFieldInt(dd, @"Level", &lv) || lv < 0) {
        if (why) *why = @"DegreeData.Level 不可读";
        return NO;
    }
    if (outLevel) *outLevel = lv;
    return YES;
}

static BOOL XYZAdvTrainingTargetExp(int32_t *outExp, NSString **why) {
    if (why) *why = nil;
    if (outExp) *outExp = 0;
    void *dm = OXAdvMgr(@"configs", @"data_mgr");
    if (!dm) { if (why) *why = @"未找到 DataManager（get_configs）"; return NO; }
    void *c = XYZAdvObjectClass(dm);
    if (![XYZI2 hasMethod:c name:"get_DegreeDatas" argc:0] ||
        [XYZI2 methodIsStatic:c name:"get_DegreeDatas" argc:0]) {
        if (why) *why = @"DataManager.get_DegreeDatas 缺失或为静态";
        return NO;
    }
    NSString *rt = [XYZI2 returnTypeNameOfMethodNamed:"get_DegreeDatas" argc:0 onClass:c];
    if (!rt || ![rt containsString:@"DegreeData"]) {
        if (why) *why = [NSString stringWithFormat:@"get_DegreeDatas 返回类型不符：%@", rt ?: @"?"];
        return NO;
    }
    void *exc = NULL;
    NSString *iwhy = nil;
    void *list = XYZAdvInvokeExact(dm, c, "get_DegreeDatas", rt, @[], NULL, &exc, &iwhy);
    if (iwhy || exc || !list || ![[XYZI2 classNameOf:list] containsString:@"List"]) {
        if (why) *why = [NSString stringWithFormat:@"get_DegreeDatas 调用失败（%@）", iwhy ?: @"?"];
        return NO;
    }
    int32_t n = [XYZI2 listCount:list];
    if (n <= 0 || n > 4096) { if (why) *why = @"训练配置列表不可用或超过4096"; return NO; }
    int matches = 0;
    int32_t exp = 0;
    for (int32_t i = 0; i < n; i++) {
        void *it = [XYZI2 listItem:list index:i];
        if (!it || ![[XYZI2 classNameOf:it] isEqualToString:@"DegreeData"]) {
            if (why) *why = @"训练配置元素类不是 DegreeData";
            return NO;
        }
        int32_t lv = -1, ex = -1;
        if (!XYZAdvReadFieldInt(it, @"Level", &lv) || !XYZAdvReadFieldInt(it, @"Exp", &ex) ||
            lv < 0 || ex < 0) {
            if (why) *why = @"训练配置字段异常";
            return NO;
        }
        if (lv == 20) { matches++; exp = ex; }
    }
    if (matches != 1) { if (why) *why = @"训练20级配置不唯一或缺失"; return NO; }
    int32_t mapped = -1;
    if (!XYZAdvDegreeLevelForExp(exp, &mapped, why)) return NO;
    if (mapped != 20) {
        if (why) *why = [NSString stringWithFormat:@"训练20级配置经验回映射不是20（实际 %d）", mapped];
        return NO;
    }
    if (outExp) *outExp = exp;
    return YES;
}

// Reference SaveRole(hero, true, false): exact 3-arg contract, no fallback.
static BOOL XYZAdvPersistRoleRef(void *hero, NSString **why) {
    if (why) *why = nil;
    if (!hero) { if (why) *why = @"角色对象为空"; return NO; }
    void *saveMgr = OXAdvMgr(@"save", @"save_datas");
    if (!saveMgr) { if (why) *why = @"未找到 SaveDatas 管理器"; return NO; }
    void *sc = XYZAdvObjectClass(saveMgr);
    if (!XYZAdvMethodContract(sc, "SaveRole", @[@"HeroData", @"System.Boolean", @"System.Boolean"], @"System.Void", NO)) {
        if (why) *why = @"SaveDatas.SaveRole/3 精确签名不匹配";
        return NO;
    }
    uint8_t yes = 1, no = 0;
    void *params[3] = { hero, &yes, &no };
    void *exc = NULL;
    NSString *iwhy = nil;
    XYZAdvInvokeExact(saveMgr, sc, "SaveRole", @"System.Void",
                      @[@"HeroData", @"System.Boolean", @"System.Boolean"], params, &exc, &iwhy);
    if (iwhy || exc) {
        if (why) *why = [NSString stringWithFormat:@"SaveRole 失败：%@", iwhy ?: @"?"];
        return NO;
    }
    XYZAdvFlushLocalPlayerPrefs("role-ref");
    return YES;
}

static BOOL XYZAdvRoleSaveJson(void *hero, NSString **outJson, NSString **why) {
    if (outJson) *outJson = nil;
    if (why) *why = nil;
    void *saveMgr = OXAdvMgr(@"save", @"save_datas");
    if (!saveMgr) { if (why) *why = @"未找到 SaveDatas"; return NO; }
    void *sc = XYZAdvObjectClass(saveMgr);
    if (!XYZAdvMethodContract(sc, "GetRoleSaveJson", @[@"HeroData", @"System.Boolean"], @"System.String", NO)) {
        if (why) *why = @"GetRoleSaveJson/2 签名不符";
        return NO;
    }
    uint8_t no = 0;
    void *params[2] = { hero, &no };
    void *exc = NULL;
    NSString *iwhy = nil;
    void *js = XYZAdvInvokeExact(saveMgr, sc, "GetRoleSaveJson", @"System.String",
                                 @[@"HeroData", @"System.Boolean"], params, &exc, &iwhy);
    if (iwhy || exc || !js) { if (why) *why = [NSString stringWithFormat:@"GetRoleSaveJson 调用失败（%@）", iwhy ?: @"?"]; return NO; }
    NSString *s = [XYZI2 stringFromIl2Cpp:js];
    if (s.length == 0) { if (why) *why = @"角色保存JSON为空"; return NO; }
    if (outJson) *outJson = s;
    return YES;
}
#pragma mark - Stage stars (v40.0.90)

static BOOL XYZAdvReadStageDict(void *dict, NSArray<NSString *> **keys,
                                NSArray<NSNumber *> **vals, NSString **why) {
    NSString *e = nil;
    if (![XYZI2 dictionaryStringIntEntries:dict keys:keys values:vals error:&e]) {
        if (why) *why = e ?: @"字典读取失败";
        return NO;
    }
    return YES;
}

static BOOL XYZAdvStageRestoreKeys(void *manager, void *mc, void *dict, int32_t mode,
                                   NSArray<NSString *> *keys, NSArray<NSNumber *> *oldVals,
                                   NSArray<NSNumber *> *indices, NSString **why) {
    if (why) *why = nil;
    for (NSNumber *idxN in indices) {
        NSInteger i = idxN.integerValue;
        if (i < 0 || i >= (NSInteger)keys.count) continue;
        void *kstr = [XYZI2 newString:keys[(NSUInteger)i]];
        if (!kstr) { if (why) *why = @"回滚创建键字符串失败"; return NO; }
        int32_t v = oldVals[(NSUInteger)i].intValue;
        int32_t m = mode;
        void *params[3] = { kstr, &v, &m };
        void *exc = NULL;
        [XYZI2 invokeOn:manager class:mc method:"setLevelStar" argc:3 params:params exception:&exc];
        if (exc) {
            if (why) *why = [NSString stringWithFormat:@"回滚 setLevelStar(%@) 异常", keys[(NSUInteger)i]];
            return NO;
        }
    }
    NSArray<NSString *> *k2 = nil;
    NSArray<NSNumber *> *v2 = nil;
    if (!XYZAdvReadStageDict(dict, &k2, &v2, why) || k2.count != keys.count) {
        if (why && !*why) *why = @"回滚后字典数量不符";
        return NO;
    }
    NSDictionary<NSString *, NSNumber *> *now = [NSDictionary dictionaryWithObjects:v2 forKeys:k2];
    if (now.count != keys.count) {
        if (why) *why = @"回滚后字典键集合不符";
        return NO;
    }
    // Full verification: every original key must be back at its original value.
    for (NSUInteger i = 0; i < keys.count; i++) {
        NSNumber *got = now[keys[i]];
        if (!got || got.intValue != oldVals[i].intValue) {
            if (why) *why = [NSString stringWithFormat:@"回滚后 %@ 仍为 %@（期望 %@）",
                             keys[i], got, oldVals[i]];
            return NO;
        }
    }
    (void)indices;
    return YES;
}

+ (BOOL)maxStageStarsWithError:(NSError **)error {
    if (error) *error = nil;
    if (XYZAdvStageDomainLocked) {
        if (error) *error = XYZAdvUnconfirmedErr(@"关卡写入结果未确认：本进程已锁定，请重启游戏后核对");
        return NO;
    }
    NSString *why = nil;
    if (!XYZAdvCheckWriteGate(&why)) { if (error) *error = XYZAdvError(why ?: @"写入门控未通过"); return NO; }
    if (![self ready]) { if (error) *error = XYZAdvError(@"游戏运行时尚未就绪"); return NO; }

    void *uiClass = OXAdvCls(@"ui_game_mgr");
    int32_t mode = -1;
    NSString *used = nil;
    if (!uiClass ||
        ![XYZI2 readStaticTypedIntOfClass:uiClass field:"tollgateMode" expectedType:@"TOLLGATE_MODE"
                                    value:&mode used:&used] || mode < 0 || mode > 2) {
        if (error) *error = XYZAdvError(@"无法读取当前主线难度（UIMgr.tollgateMode）；请先进入选关页");
        return NO;
    }
    void *manager = XYZAdvPlayerDataManagerRef();
    if (!manager) {
        if (error) *error = XYZAdvError(@"找不到 PlayerDataManager（MgrUtil.<PlayDatas>k__BackingField），请先进入游戏主界面");
        return NO;
    }
    if (![[XYZI2 classNameOf:manager] isEqualToString:@"PlayerDataManager"]) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"关卡管理器类型不符：%@", [XYZI2 classNameOf:manager] ?: @"?"]);
        return NO;
    }
    void *playerData = [self playerDataFromManager:manager];
    if (!playerData || ![[XYZI2 classNameOf:playerData] isEqualToString:@"PlayerData"]) {
        if (error) *error = XYZAdvError(@"找不到 PlayerData（PlayerDataManager.Player 字段）");
        return NO;
    }
    // Reference 0x6c1d4-0x6c270: Scene/EliteScene/CrazyScene/MaxScene on PlayerData >= 0.
    NSArray<NSString *> *sceneFields = @[@"Scene", @"EliteScene", @"CrazyScene", @"MaxScene"];
    for (NSString *sf in sceneFields) {
        int32_t sv = -1;
        if (!XYZAdvReadFieldInt(playerData, sf, &sv) || sv < 0) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"PlayerData.%@ 不可读或为负（%d）", sf, sv]);
            return NO;
        }
    }
    NSString *dictName = mode == 0 ? @"LevelStars" : (mode == 1 ? @"EliteLevelStars" : @"CrazyLevelStars");
    // Reference 0x6c28c reads the star dictionary from PlayerDataManager (not PlayerData).
    void *dict = [XYZI2 fieldObjectNamed:dictName on:manager];
    if (!dict) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"PlayerDataManager.%@ 字段不存在", dictName]);
        return NO;
    }
    NSArray<NSString *> *keys = nil;
    NSArray<NSNumber *> *vals = nil;
    NSString *derr = nil;
    if (!XYZAdvReadStageDict(dict, &keys, &vals, &derr)) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"%@ 读取失败：%@", dictName, derr ?: @"?"]);
        return NO;
    }
    if (keys.count == 0 || keys.count > 4096) {
        if (error) *error = XYZAdvError(@"当前难度没有可写章节（请先打开对应的主线选关页）");
        return NO;
    }
    NSInteger toWrite = 0;
    for (NSUInteger i = 0; i < keys.count; i++) {
        if (keys[i].length == 0) {
            if (error) *error = XYZAdvError(@"星级字典存在空章节键");
            return NO;
        }
        int v = vals[i].intValue;
        if (v < 0 || v > 3) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"章节 %@ 星级异常：%d", keys[i], v]);
            return NO;
        }
        if (v < 3) toWrite++;
    }
    void *mc = XYZAdvObjectClass(manager);
    if (!XYZAdvMethodContract(mc, "setLevelStar",
                              @[@"System.String", @"System.Int32", @"TOLLGATE_MODE"], @"System.Void", NO) ||
        !XYZAdvMethodContract(mc, "SaveLevelStars", @[@"TOLLGATE_MODE"], @"System.Void", NO) ||
        !XYZAdvMethodContract(mc, "SavePlayerData", @[], @"System.Void", NO)) {
        if (error) *error = XYZAdvError(@"PlayerDataManager 关卡方法签名不符（setLevelStar/SaveLevelStars/SavePlayerData）");
        return NO;
    }
    if (toWrite == 0) {
        if (error) *error = XYZAdvError(@"当前难度已有章节都已 3 星，未写入");
        return NO;
    }

    NSMutableDictionary<NSString *, NSNumber *> *bkEntries = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < keys.count; i++) bkEntries[keys[i]] = vals[i];
    NSMutableDictionary *bk = [NSMutableDictionary dictionary];
    bk[@"mode"] = @(mode);
    bk[@"dict"] = dictName;
    bk[@"entries"] = bkEntries;
    bk[@"ts"] = XYZAdvTimestamp();
    NSString *bkKey = [NSString stringWithFormat:@"battle-stage-stars-%d-%@", mode, XYZAdvTimestamp()];
    NSString *bwhy = nil;
    if (!XYZAdvWriteBackupVerified(bkKey, bk, &bwhy)) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"写前备份失败（%@），已拒绝", bwhy ?: @"?"]);
        return NO;
    }
    XYZTrace(@"stage stars begin mode=%d dict=%@ count=%lu toWrite=%ld backup=%@",
             mode, dictName, (unsigned long)keys.count, (long)toWrite, bkKey);
    // Reference re-validates the preview objects after backup before writing.
    {
        void *mNow = XYZAdvPlayerDataManagerRef();
        int32_t modeNow = -1;
        NSString *uNow = nil;
        BOOL mOK = uiClass && [XYZI2 readStaticTypedIntOfClass:uiClass field:"tollgateMode"
                                                 expectedType:@"TOLLGATE_MODE" value:&modeNow used:&uNow];
        void *pdNow = [self playerDataFromManager:manager];
        void *dictNow = [XYZI2 fieldObjectNamed:dictName on:manager];
        if (mNow != manager || !mOK || modeNow != mode || pdNow != playerData || dictNow != dict) {
            if (error) *error = XYZAdvError(@"备份后关卡管理器/PlayerData/字典/难度已变化，未修改");
            return NO;
        }
    }

    NSMutableArray<NSNumber *> *currentVals = [vals mutableCopy];
    NSMutableArray<NSNumber *> *written = [NSMutableArray array];
    NSMutableArray<NSNumber *> *attempted = [NSMutableArray array];
    BOOL failed = NO;
    NSString *failWhy = nil;
    for (NSUInteger i = 0; i < keys.count && !failed; i++) {
        int oldVal = vals[i].intValue;
        if (oldVal >= 3) continue;
        void *kstr = [XYZI2 newString:keys[i]];
        if (!kstr) { failed = YES; failWhy = @"创建键字符串失败"; break; }
        int32_t three = 3, m = mode;
        void *params[3] = { kstr, &three, &m };
        void *exc = NULL;
        [attempted addObject:@(i)];
        XYZTrace(@"stage setLevelStar idx=%lu old=%d mode=%d", (unsigned long)i, oldVal, mode);
        [XYZI2 invokeOn:manager class:mc method:"setLevelStar" argc:3 params:params exception:&exc];
        if (exc) {
            failed = YES;
            failWhy = [NSString stringWithFormat:@"setLevelStar 异常（idx=%lu）：%@", (unsigned long)i,
                       [XYZI2 formatIl2CppException:exc maxLength:100] ?: @"?"];
            break;
        }
        NSArray<NSString *> *k2 = nil;
        NSArray<NSNumber *> *v2 = nil;
        NSString *e2 = nil;
        if ([XYZI2 fieldObjectNamed:dictName on:manager] != dict) {
            failed = YES;
            failWhy = [NSString stringWithFormat:@"setLevelStar 后字典对象被替换（idx=%lu）", (unsigned long)i];
            break;
        }
        if (!XYZAdvReadStageDict(dict, &k2, &v2, &e2) || k2.count != keys.count) {
            failed = YES;
            failWhy = [NSString stringWithFormat:@"写入后字典读取失败（idx=%lu）：%@", (unsigned long)i, e2 ?: @"数量变化"];
            break;
        }
        NSDictionary<NSString *, NSNumber *> *now = [NSDictionary dictionaryWithObjects:v2 forKeys:k2];
        for (NSUInteger j = 0; j < keys.count; j++) {
            NSNumber *got = now[keys[j]];
            int want = (j == i) ? 3 : currentVals[j].intValue;
            if (!got || got.intValue != want) {
                failed = YES;
                failWhy = [NSString stringWithFormat:@"写入后回读不符（idx=%lu key=%@ got=%@ want=%d）",
                           (unsigned long)i, keys[j], got, want];
                break;
            }
        }
        if (failed) break;
        currentVals[i] = @(3);
        [written addObject:@(i)];
    }
    if (failed) {
        NSString *rwhy = nil;
        BOOL restored = XYZAdvStageRestoreKeys(manager, mc, dict, mode, keys, vals, attempted, &rwhy);
        XYZTrace(@"stage stars failed (%@) restored=%d (%@)", failWhy ?: @"?", restored, rwhy ?: @"-");
        if (restored) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"关卡三星未完成：%@（已还原已写章节）", failWhy ?: @"未知"]);
        } else {
            XYZAdvStageDomainLocked = YES;
            if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"关卡三星失败且回滚未确认：%@；%@", failWhy ?: @"?", rwhy ?: @"?"]);
        }
        return NO;
    }
    // Final full-dict check before saving.
    {
        NSArray<NSString *> *k2 = nil;
        NSArray<NSNumber *> *v2 = nil;
        NSString *e2 = nil;
        BOOL ok = [XYZI2 fieldObjectNamed:dictName on:manager] == dict &&
                  XYZAdvReadStageDict(dict, &k2, &v2, &e2) && k2.count == keys.count;
        if (ok) {
            NSDictionary<NSString *, NSNumber *> *now = [NSDictionary dictionaryWithObjects:v2 forKeys:k2];
            for (NSString *k in keys) {
                NSNumber *got = now[k];
                if (!got || got.intValue != 3) { ok = NO; break; }
            }
        }
        if (!ok) {
            NSString *rwhy = nil;
            BOOL restored = XYZAdvStageRestoreKeys(manager, mc, dict, mode, keys, vals, attempted, &rwhy);
            if (restored) {
                if (error) *error = XYZAdvError(@"关卡三星保存前整本回读不一致，已还原");
            } else {
                XYZAdvStageDomainLocked = YES;
                if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"保存前回读不一致且还原未确认：%@；%@", e2 ?: @"?", rwhy ?: @"?"]);
            }
            return NO;
        }
    }
    if (!XYZAdvCheckWriteGate(&why)) {
        NSString *rwhy = nil;
        BOOL restored = XYZAdvStageRestoreKeys(manager, mc, dict, mode, keys, vals, attempted, &rwhy);
        if (restored) { if (error) *error = XYZAdvError(why ?: @"写入门控失效，已还原"); }
        else { XYZAdvStageDomainLocked = YES; if (error) *error = XYZAdvUnconfirmedErr(@"门控失效且还原未确认"); }
        return NO;
    }
    // Save: SaveLevelStars(mode) then SavePlayerData().
    int32_t m = mode;
    void *sp[1] = { &m };
    void *exc = NULL;
    XYZTrace(@"stage SaveLevelStars mode=%d", mode);
    [XYZI2 invokeOn:manager class:mc method:"SaveLevelStars" argc:1 params:sp exception:&exc];
    if (exc) {
        NSString *rwhy = nil, *s2 = nil;
        BOOL r1 = XYZAdvStageRestoreKeys(manager, mc, dict, mode, keys, vals, attempted, &rwhy);
        void *e1 = NULL;
        [XYZI2 invokeOn:manager class:mc method:"SaveLevelStars" argc:1 params:sp exception:&e1];
        void *e2 = NULL;
        [XYZI2 invokeOn:manager class:mc method:"SavePlayerData" argc:0 params:NULL exception:&e2];
        BOOL restored = r1 && !e1 && !e2;
        XYZTrace(@"stage SaveLevelStars exc restored=%d (%@)", restored, rwhy ?: @"-");
        if (restored) {
            if (error) *error = XYZAdvError(@"SaveLevelStars 异常，已还原星级并重新保存");
        } else {
            XYZAdvStageDomainLocked = YES;
            if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"SaveLevelStars 异常且还原/重存未确认：%@ %@ %@",
                                                   s2 ?: @"", rwhy ?: @"", [XYZI2 formatIl2CppException:exc maxLength:80] ?: @""]);
        }
        return NO;
    }
    exc = NULL;
    XYZTrace(@"stage SavePlayerData");
    [XYZI2 invokeOn:manager class:mc method:"SavePlayerData" argc:0 params:NULL exception:&exc];
    if (exc) {
        NSString *rwhy = nil;
        BOOL r1 = XYZAdvStageRestoreKeys(manager, mc, dict, mode, keys, vals, attempted, &rwhy);
        void *e1 = NULL, *e2 = NULL;
        [XYZI2 invokeOn:manager class:mc method:"SaveLevelStars" argc:1 params:sp exception:&e1];
        [XYZI2 invokeOn:manager class:mc method:"SavePlayerData" argc:0 params:NULL exception:&e2];
        BOOL restored = r1 && !e1 && !e2;
        if (restored) {
            if (error) *error = XYZAdvError(@"SavePlayerData 异常，已还原星级并重新保存");
        } else {
            XYZAdvStageDomainLocked = YES;
            if (error) *error = XYZAdvUnconfirmedErr(@"SavePlayerData 异常且还原/重存未确认；请重启核对星级");
        }
        return NO;
    }
    XYZAdvFlushLocalPlayerPrefs("stage-stars");
    // Post-save verify.
    {
        NSArray<NSString *> *k2 = nil;
        NSArray<NSNumber *> *v2 = nil;
        NSString *e2 = nil;
        BOOL ok = [XYZI2 fieldObjectNamed:dictName on:manager] == dict &&
                  XYZAdvReadStageDict(dict, &k2, &v2, &e2) && k2.count == keys.count;
        if (ok) {
            NSDictionary<NSString *, NSNumber *> *now = [NSDictionary dictionaryWithObjects:v2 forKeys:k2];
            for (NSString *k in keys) {
                NSNumber *got = now[k];
                if (!got || got.intValue != 3) { ok = NO; break; }
            }
        }
        if (!ok) {
            NSString *rwhy = nil;
            BOOL r1 = XYZAdvStageRestoreKeys(manager, mc, dict, mode, keys, vals, attempted, &rwhy);
            void *e1 = NULL, *e2b = NULL;
            [XYZI2 invokeOn:manager class:mc method:"SaveLevelStars" argc:1 params:sp exception:&e1];
            [XYZI2 invokeOn:manager class:mc method:"SavePlayerData" argc:0 params:NULL exception:&e2b];
            BOOL restored = r1 && !e1 && !e2b;
            if (restored) {
                if (error) *error = XYZAdvError(@"保存后星级回读不一致，已还原并重新保存");
            } else {
                XYZAdvStageDomainLocked = YES;
                if (error) *error = XYZAdvUnconfirmedErr(@"保存后星级回读不一致且还原未确认；请重启核对");
            }
            return NO;
        }
    }
    XYZTrace(@"stage stars done mode=%d count=%lu wrote=%ld", mode, (unsigned long)keys.count, (long)written.count);
    return YES;
}

#pragma mark - Role actions (v40.0.90)

+ (NSDictionary *)roleActionInfoAtIndex:(NSInteger)index {
    NSMutableDictionary *m = [NSMutableDictionary dictionary];
    if (![self ready]) return m;
    void *manager = XYZAdvRoleManagerRef();
    void *list = XYZAdvRoleListOf(manager);
    int32_t count = [XYZI2 listCount:list];
    if (!manager || !list || index < 0 || index >= count) return m;
    void *hero0 = [XYZI2 listItem:list index:(int32_t)index];
    if (!hero0) return m;
    int32_t roleID = 0;
    if (!XYZAdvReadFieldInt(hero0, @"RoleID", &roleID)) return m;
    // v40.0.94: read the field roleList slot object directly (same object the
    // write path mutates).
    void *hero = hero0;
    int32_t v = 0;
    if (XYZAdvReadFieldInt(hero, @"Level", &v)) m[@"level"] = @(v);
    if (XYZAdvReadFieldInt(hero, @"Quality", &v)) m[@"star"] = @(v);
    if (XYZAdvReadFieldInt(hero, @"curAwakenLv", &v)) m[@"awaken"] = @(v);
    if (XYZAdvReadFieldInt(hero, @"curSuperAwakeLv", &v)) m[@"super"] = @(v);
    if (XYZAdvReadFieldInt(hero, @"awakeRouteType", &v)) m[@"route"] = @(v);
    int32_t dexp = 0;
    if (XYZAdvReadFieldInt(hero, @"DegreeExp", &dexp)) {
        m[@"degreeExp"] = @(dexp);
        int32_t lv = -1;
        if (XYZAdvDegreeLevelForExp(dexp, &lv, NULL)) m[@"training"] = @(lv);
    }
    int32_t war = 0, guard = 0, light = 0;
    if (XYZAdvAwakeConstants(&war, &guard, &light)) {
        m[@"routeWar"] = @(war);
        m[@"routeGuard"] = @(guard);
        m[@"routeLight"] = @(light);
    }
    return m;
}

// Best-effort restore of role scalar fields after a late failure.
static BOOL XYZAdvRestoreRoleFields(void *hero, NSArray<NSString *> *written,
                                    NSDictionary<NSString *, NSNumber *> *oldVals,
                                    NSDictionary<NSString *, NSString *> *oldRawHex,
                                    NSString **why) {
    if (why) *why = nil;
    for (NSString *f in written) {
        NSData *raw = XYZAdvDataFromHex(oldRawHex[f]);
        NSString *rwhy = nil;
        if (!XYZAdvRestoreRawField(hero, f, raw, oldVals[f].intValue, &rwhy)) {
            if (why) *why = rwhy ?: [NSString stringWithFormat:@"字段 %@ 还原失败", f];
            return NO;
        }
    }
    return YES;
}

+ (BOOL)applyRoleActionAtIndex:(NSInteger)index
                    expectedID:(int)expectedID
                        action:(NSString *)action
                         route:(int)route
                         error:(NSError **)error {
    if (error) *error = nil;
    if (XYZAdvRoleDomainLocked) {
        if (error) *error = XYZAdvUnconfirmedErr(@"角色/皮肤写入结果未确认：本进程该数据域已锁定，请重启游戏后核对");
        return NO;
    }
    NSString *why = nil;
    if (!XYZAdvCheckWriteGate(&why) || !_ox_inline_adv_ok(0x7FC51806u)) { if (error) *error = XYZAdvError(why ?: OXS_E_AUTH_FAIL()); return NO; }
    if (![self ready]) { if (error) *error = XYZAdvError(@"游戏运行时尚未就绪"); return NO; }
    if (![action isKindOfClass:[NSString class]] || action.length == 0) {
        if (error) *error = XYZAdvError(@"角色操作参数无效");
        return NO;
    }
    BOOL isStar6 = [action isEqualToString:@"star6"];
    BOOL isStar12 = [action isEqualToString:@"star12"];
    BOOL isStar18 = [action isEqualToString:@"star18"];
    BOOL isTraining = [action isEqualToString:@"training20"];
    if (!isStar6 && !isStar12 && !isStar18 && !isTraining) {
        if (error) *error = XYZAdvError(@"不支持的角色操作");
        return NO;
    }
    if (!isStar18 && route != -1) {
        if (error) *error = XYZAdvError(@"只有18星觉醒可指定路线");
        return NO;
    }
    if (isStar18 && !(route == -1 || route == 0 || route == 1 || route == 2)) {
        if (error) *error = XYZAdvError(@"路线参数无效（仅 -1/0/1/2）");
        return NO;
    }

    void *manager = XYZAdvRoleManagerRef();
    void *klass = XYZAdvObjectClass(manager);
    if (!manager || !klass) {
        if (error) *error = XYZAdvError(@"找不到 RoleMgr，请先进入游戏主界面");
        return NO;
    }
    XYZTrace(@"role action start idx=%ld expected=%d op=%@", (long)index, expectedID, action);
    void *degMgrStart = OXAdvMgr(@"degree", @"degree_mgr");
    void *saveMgrStart = OXAdvMgr(@"save", @"save_datas");
    void *uiList = XYZAdvRoleListOf(manager);
    int32_t uiCount = [XYZI2 listCount:uiList];
    if (!uiList || index < 0 || index >= uiCount) {
        if (error) *error = XYZAdvError(@"角色列表已变化，请刷新后重试");
        return NO;
    }
    void *hero0 = [XYZI2 listItem:uiList index:(int32_t)index];
    if (!hero0) { if (error) *error = XYZAdvError(@"读取角色对象失败"); return NO; }
    int32_t roleID = 0;
    if (!XYZAdvReadFieldInt(hero0, @"RoleID", &roleID) || roleID <= 0) {
        if (error) *error = XYZAdvError(@"角色ID不可读");
        return NO;
    }
    if (expectedID > 0 && roleID != expectedID) {
        if (error) *error = XYZAdvError(@"角色已变化，请刷新后重试");
        return NO;
    }
    {
        int dupCount = 0;
        for (int32_t i = 0; i < uiCount; i++) {
            void *it = [XYZI2 listItem:uiList index:i];
            int32_t r = 0;
            if (it && XYZAdvReadFieldInt(it, @"RoleID", &r) && r == roleID) dupCount++;
        }
        if (dupCount != 1) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"角色列表 RoleID=%d 不唯一(%d)，拒绝写入", roleID, dupCount]);
            return NO;
        }
    }
    // v40.0.94: operate on the field roleList slot object itself (device-proven
    // list used by loadRoles and the verified old pipeline). Avoid the
    // unverified get_RoleList/FindRoleInRolelist/CheckRoleOwnOrNot invocations
    // that coincided with freezes on device.
    void *hero = hero0;
    int32_t own = -1;
    if (!XYZAdvReadFieldInt(hero, @"isOwn", &own) || own != 1) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"角色未拥有（isOwn=%d，class=%@）",
                                          own, [XYZI2 classNameOf:hero] ?: @"?"]);
        return NO;
    }
    XYZTrace(@"role target ptr=%p class=%@ roleID=%d isOwn=1", hero, [XYZI2 classNameOf:hero] ?: @"?", roleID);
    NSString *roleName = XYZAdvReadStringFieldTyped(hero, @"RoleName") ?: @"";
    // 17 core protected fields are mandatory; currentPower/powerCacheFrame are
    // backed up and compared only when readable (they are exempted anyway).
    NSDictionary<NSString *, NSNumber *> *before = XYZAdvReadRoleProtected(hero);
    if (!before) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:
            @"角色字段不完整（保护字段不可读）：%@",
            [XYZI2 typedFieldValuesOfObject:hero fieldNames:XYZAdvRoleProtectedFields()]]);
        return NO;
    }
    int32_t quality = before[@"Quality"].intValue;
    int32_t awaken = before[@"curAwakenLv"].intValue;
    int32_t superAw = before[@"curSuperAwakeLv"].intValue;
    int32_t oldRoute = before[@"awakeRouteType"].intValue;
    int32_t oldDegreeExp = before[@"DegreeExp"].intValue;
    XYZTrace(@"role fields Level=%d Quality=%d awaken=%d super=%d route=%d degreeExp=%d",
             before[@"Level"].intValue, quality, awaken, superAw, oldRoute, oldDegreeExp);

    NSArray<NSNumber *> *skillsBefore = nil;
    void *skillsList = NULL;
    if (!XYZAdvReadSkillIDs(hero, &skillsBefore, &skillsList)) {
        if (error) *error = XYZAdvError(@"awakeSkillIds 不可读，拒绝写入");
        return NO;
    }

    NSMutableDictionary<NSString *, NSNumber *> *targets = [NSMutableDictionary dictionary];
    int32_t chosenRoute = -1;
    void *awMgr = NULL;
    NSString *awWhy = nil;

    if (isStar6) {
        if (quality > 5) { if (error) *error = XYZAdvError(@"当前星级已不低于 6 星，无需写入"); return NO; }
        targets[@"Quality"] = @6;
    } else if (isStar12) {
        if (quality > 6 || awaken > 6) {
            if (error) *error = XYZAdvError(@"当前状态高于 12 星目标，拒绝降低");
            return NO;
        }
        if (quality == 6 && awaken == 6) {
            if (error) *error = XYZAdvError(@"当前已达 12 星目标，无需写入");
            return NO;
        }
        targets[@"Quality"] = @6;
        targets[@"curAwakenLv"] = @6;
    } else if (isStar18) {
        if (quality > 6 || awaken > 6 || superAw > 6) {
            if (error) *error = XYZAdvError(@"当前状态高于 18 星目标，拒绝降低");
            return NO;
        }
        int32_t war = 0, guard = 0, light = 0;
        if (!XYZAdvAwakeConstants(&war, &guard, &light)) {
            if (error) *error = XYZAdvError(@"AwakeMgr 路线常量不可读或重复（RouteWar/RouteGuard/RouteLight）");
            return NO;
        }
        int32_t rconsts[3] = { war, guard, light };
        chosenRoute = (route < 0) ? oldRoute : rconsts[route];
        if (chosenRoute != war && chosenRoute != guard && chosenRoute != light) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:
                @"当前没有合法超觉醒路线，必须明确选择路线（RouteWar=%d RouteGuard=%d RouteLight=%d，当前=%d）",
                war, guard, light, oldRoute]);
            return NO;
        }
        awMgr = XYZAdvAwakeManager();
        if (!awMgr || ![[XYZI2 classNameOf:awMgr] isEqualToString:OXAdvClsName(@"awake_skill_mgr")]) {
            if (error) *error = XYZAdvError(@"未找到 AwakeMgr（get_AwakeSkillMgr）");
            return NO;
        }
        if (!XYZAdvAwakeContracts(XYZAdvObjectClass(awMgr), &awWhy)) {
            if (error) *error = XYZAdvError(awWhy ?: @"超觉醒接口契约不完整");
            return NO;
        }
        targets[@"Quality"] = @6;
        targets[@"curAwakenLv"] = @6;
        targets[@"curSuperAwakeLv"] = @6;
    } else if (isTraining) {
        int32_t targetExp = 0;
        NSString *twhy = nil;
        if (!XYZAdvTrainingTargetExp(&targetExp, &twhy)) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"训练配置核验失败：%@", twhy ?: @"?"]);
            return NO;
        }
        int32_t curTrain = -1;
        if (!XYZAdvDegreeLevelForExp(oldDegreeExp, &curTrain, &twhy)) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"当前训练经验映射失败：%@", twhy ?: @"?"]);
            return NO;
        }
        if (curTrain > 19) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"当前训练等级已达到 20 级（映射=%d），无需写入", curTrain]);
            return NO;
        }
        if (oldDegreeExp > targetExp) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"当前训练经验(%d)高于 20 级目标(%d)，拒绝降低", oldDegreeExp, targetExp]);
            return NO;
        }
        if (oldDegreeExp == targetExp) {
            if (error) *error = XYZAdvError(@"当前训练经验已等于 20 级目标，无需写入");
            return NO;
        }
        targets[@"DegreeExp"] = @(targetExp);
    }

    if (isStar6 || isStar12 || isStar18) {
        if (!XYZAdvMethodContract(klass, "getRoleQualityData", @[@"System.Int32"], @"RoleQuality", NO)) {
            if (error) *error = XYZAdvError(@"RoleMgr.getRoleQualityData/1 签名不符");
            return NO;
        }
        int32_t six = 6;
        void *qp[1] = { &six };
        void *exc = NULL;
        NSString *qwhy = nil;
        // Reference 0x39188-0x39220: _RM resolves getRoleQualityData(Int32)->
        // RoleQuality on the RoleDataManager class, invokes on the instance
        // with {6}, then reads field Level and requires 6. No class-name check
        // is imposed by the reference (only the returned object's field).
        void *qd = XYZAdvInvokeExact(manager, klass, "getRoleQualityData", @"RoleQuality",
                                     @[@"System.Int32"], qp, &exc, &qwhy);
        if (qwhy || exc || !qd) {
            XYZTrace(@"role quality invoke failed: %@", qwhy ?: @"返回空");
            if (error) *error = XYZAdvError([NSString stringWithFormat:
                @"普通6星配置缺失或Level不是6（getRoleQualityData(6) 失败：%@）", qwhy ?: @"返回空"]);
            return NO;
        }
        int32_t qlv = 0;
        BOOL qok = XYZAdvReadFieldInt(qd, @"Level", &qlv);
        NSString *qcls = [XYZI2 classNameOf:qd] ?: @"?";
        NSString *qltype = [XYZI2 typeNameOfMemberNamed:@"Level" on:qd];
        XYZTrace(@"role quality cfg(6): class=%@ Level:%@=%@%d", qcls, qltype ?: @"?", qok ? @"" : @"不可读:", qlv);
        if (!qok || qlv != 6) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:
                @"普通6星配置缺失或Level不是6（返回类=%@，Level字段类型=%@，读取=%@，值=%d）",
                qcls, qltype ?: @"缺失", qok ? @"成功" : @"失败", qlv]);
            return NO;
        }
    }

    // Precheck save contract + save JSON before taking raw backups / writing.
    void *saveMgr = OXAdvMgr(@"save", @"save_datas");
    if (!saveMgr) { if (error) *error = XYZAdvError(@"未找到 SaveDatas 管理器"); return NO; }
    void *sc = XYZAdvObjectClass(saveMgr);
    if (!XYZAdvMethodContract(sc, "SaveRole", @[@"HeroData", @"System.Boolean", @"System.Boolean"],
                              @"System.Void", NO)) {
        if (error) *error = XYZAdvError(@"SaveDatas.SaveRole/3 精确签名不匹配");
        return NO;
    }
    NSString *saveJson = nil;
    if (!XYZAdvRoleSaveJson(hero, &saveJson, &why)) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"角色保存JSON不可用（%@），拒绝无备份写入", why ?: @"?"]);
        return NO;
    }

    void *skillsClone = NULL;
    if (isStar18 && skillsList) {
        NSString *cwhy = nil;
        if (!XYZAdvCloneList(skillsList, &skillsClone, &cwhy)) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"觉醒技能值列表无法独立复制，拒绝可能无法恢复的写入（%@）", cwhy ?: @"?"]);
            return NO;
        }
    }
    (void)skillsClone;

    NSArray<NSString *> *order = @[@"Quality", @"curAwakenLv", @"curSuperAwakeLv", @"DegreeExp"];
    NSMutableDictionary<NSString *, NSNumber *> *oldVals = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *oldRawHex = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *toWrite = [NSMutableArray array];
    for (NSString *f in order) {
        NSNumber *t = targets[f];
        if (!t) continue;
        NSData *raw = [XYZI2 rawBytesOfMember:hero name:f];
        if (!raw || raw.length == 0) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"字段 %@ 原始字节备份失败，拒绝写入", f]);
            return NO;
        }
        oldVals[f] = before[f] ?: @0;
        oldRawHex[f] = XYZAdvDataHex(raw);
        [toWrite addObject:f];
    }
    if (toWrite.count == 0) { if (error) *error = XYZAdvError(@"没有需要写入的字段"); return NO; }

    NSMutableArray *fieldsArr = [NSMutableArray array];
    for (NSString *f in toWrite) {
        [fieldsArr addObject:@{@"name": f, @"old": oldVals[f], @"new": targets[f], @"raw": oldRawHex[f]}];
    }
    NSMutableDictionary *bk = [NSMutableDictionary dictionary];
    bk[@"roleID"] = @(roleID);
    bk[@"action"] = action;
    bk[@"routeParam"] = @(route);
    bk[@"chosenRoute"] = @(chosenRoute);
    bk[@"roleName"] = roleName ?: @"";
    bk[@"saveJsonHex"] = XYZAdvDataHex([saveJson dataUsingEncoding:NSUTF8StringEncoding]);
    bk[@"fields"] = fieldsArr;
    bk[@"skillsBefore"] = skillsBefore ?: @[];
    bk[@"ts"] = XYZAdvTimestamp();
    NSString *bkKey = [NSString stringWithFormat:@"role-action-%d-%@-%@", roleID, action, XYZAdvTimestamp()];
    NSString *bwhy = nil;
    if (!XYZAdvWriteBackupVerified(bkKey, bk, &bwhy)) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"写前备份失败（%@），已拒绝", bwhy ?: @"?"]);
        return NO;
    }
    XYZTrace(@"role action begin id=%d op=%@ route=%d chosen=%d fields=%@ backup=%@",
             roleID, action, route, chosenRoute, [toWrite componentsJoinedByString:@","], bkKey);
    if (!XYZAdvCheckWriteGate(&why)) {
        if (error) *error = XYZAdvError(why ?: @"写入门控失效");
        return NO;
    }

    NSMutableArray<NSString *> *written = [NSMutableArray array];
    BOOL failed = NO, restoreFailed = NO;
    NSString *failWhy = nil;
    for (NSString *f in toWrite) {
        BOOL rf = NO;
        NSString *wWhy = nil;
        XYZTrace(@"role write field=%@ old=%@ new=%@", f, oldVals[f], targets[f]);
        if (!XYZAdvWriteFieldSafe(hero, f, targets[f].intValue, &rf, &wWhy)) {
            failed = YES;
            restoreFailed = rf;
            failWhy = wWhy;
            break;
        }
        int32_t chk = 0;
        if (!XYZAdvReadFieldInt(hero, f, &chk) || chk != targets[f].intValue) {
            failed = YES;
            failWhy = [NSString stringWithFormat:@"字段 %@ 回读不符", f];
            break;
        }
        [written addObject:f];
    }
    if (failed) {
        NSString *rwhy = nil;
        BOOL restored = XYZAdvRestoreRoleFields(hero, written, oldVals, oldRawHex, &rwhy);
        XYZTrace(@"role scalar write failed (%@) restored=%d (%@)", failWhy ?: @"?", restored, rwhy ?: @"-");
        if (restored && !restoreFailed) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"角色字段写入失败（%@），未保存", failWhy ?: @"?"]);
        } else {
            XYZAdvRoleDomainLocked = YES;
            if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"角色字段写入失败且还原未确认（%@）；%@", failWhy ?: @"?", rwhy ?: @"?"]);
        }
        return NO;
    }

    // Mirror of reference RSuperInit calls for star18.
    if (isStar18) {
        void *awMc = XYZAdvObjectClass(awMgr);
        int32_t r = chosenRoute;
        void *ep[2] = { hero, &r };
        void *exc = NULL;
        NSString *iwhy = nil;
        XYZTrace(@"role star18 SetAwakeRouteType route=%d", chosenRoute);
        XYZAdvInvokeExact(awMgr, awMc, "SetAwakeRouteType", @"System.Void",
                          @[@"HeroData", @"System.Int32"], ep, &exc, &iwhy);
        if (iwhy || exc) {
            failed = YES;
            failWhy = [NSString stringWithFormat:@"SetAwakeRouteType 失败：%@", iwhy ?: @"?"];
        }
        if (!failed) {
            void *sp1[1] = { hero };
            exc = NULL; iwhy = nil;
            XYZTrace(@"role star18 SyncSuperAwakeSkillsWithStarLevel");
            void *sv = XYZAdvInvokeExact(awMgr, awMc, "SyncSuperAwakeSkillsWithStarLevel",
                                         @"System.Boolean", @[@"HeroData"], sp1, &exc, &iwhy);
            int32_t sync = 0;
            if (iwhy || exc || !sv || ![XYZI2 readIntFromObject:sv value:&sync]) {
                failed = YES;
                failWhy = [NSString stringWithFormat:@"SyncSuperAwakeSkillsWithStarLevel 调用失败（%@）", iwhy ?: @"?"];
            } else if (sync == 0) {
                failed = YES;
                failWhy = @"SyncSuperAwakeSkillsWithStarLevel 返回 false";
            }
        }
        if (!failed && chosenRoute != oldRoute) {
            exc = NULL; iwhy = nil;
            XYZTrace(@"role star18 RerollSuperAwakeSkillsForRoute route=%d old=%d", chosenRoute, oldRoute);
            XYZAdvInvokeExact(awMgr, awMc, "RerollSuperAwakeSkillsForRoute", @"System.Void",
                              @[@"HeroData", @"System.Int32"], ep, &exc, &iwhy);
            if (iwhy || exc) {
                failed = YES;
                failWhy = [NSString stringWithFormat:@"RerollSuperAwakeSkillsForRoute 失败：%@", iwhy ?: @"?"];
            }
        }
        if (!failed) {
            NSString *vwhy = nil;
            if (!XYZAdvAwakeVerifySlots(awMgr, awMc, hero, chosenRoute, &vwhy)) {
                failed = YES;
                failWhy = [NSString stringWithFormat:@"超觉醒后验失败：%@", vwhy ?: @"?"];
            }
        }
        if (failed) {
            // Route/skills may have changed. Try to restore the old route and
            // confirm awakeSkillIds are exactly what they were; only save a
            // restore when every piece is confirmed.
            void *e0 = NULL;
            NSString *er0 = nil;
            int32_t orr = oldRoute;
            void *rp[2] = { hero, &orr };
            XYZAdvInvokeExact(awMgr, awMc, "SetAwakeRouteType", @"System.Void",
                              @[@"HeroData", @"System.Int32"], rp, &e0, &er0);
            int32_t rnow = -1;
            BOOL routeOK = (e0 == NULL && er0 == nil) && XYZAdvReadFieldInt(hero, @"awakeRouteType", &rnow) && rnow == oldRoute;
            NSArray<NSNumber *> *skillsNow = nil;
            BOOL skillsSame = XYZAdvReadSkillIDs(hero, &skillsNow, NULL) &&
                              [skillsNow isEqualToArray:skillsBefore];
            NSString *rwhy = nil;
            BOOL fieldsOK = XYZAdvRestoreRoleFields(hero, written, oldVals, oldRawHex, &rwhy);
            XYZTrace(@"role star18 failed (%@) routeRestoreExc=%p routeOK=%d skillsSame=%d fieldsOK=%d (%@)",
                     failWhy ?: @"?", e0, routeOK, skillsSame, fieldsOK, rwhy ?: @"-");
            if (routeOK && skillsSame && fieldsOK) {
                NSString *swhy = nil;
                if (XYZAdvPersistRoleRef(hero, &swhy)) {
                    if (error) *error = XYZAdvError([NSString stringWithFormat:@"18星觉醒未完成并已还原：%@", failWhy ?: @"?"]);
                } else {
                    XYZAdvRoleDomainLocked = YES;
                    if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"18星觉醒失败，字段已还原但保存还原失败：%@；%@", failWhy ?: @"?", swhy ?: @"?"]);
                }
            } else {
                XYZAdvRoleDomainLocked = YES;
                if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"18星觉醒失败，路线或技能可能已改变且未确认还原：%@", failWhy ?: @"?"]);
            }
            return NO;
        }
    }

    // Save-time helpers.
    NSMutableDictionary<NSString *, NSNumber *> *expected = [before mutableCopy];
    for (NSString *f in targets) expected[f] = targets[f];
    if (isStar18) expected[@"awakeRouteType"] = @(chosenRoute);

    // Common failure handler: returns YES when the in-memory state was fully
    // restored (normal failure), NO when it could not be confirmed (locked).
    // Called for pre-save postcheck, gate, save and post-save failures.
    __block BOOL (^recoverLate)(NSString *, BOOL) = ^BOOL(NSString *reason, BOOL saveWasAttempted) {
        NSString *rwhy = nil;
        BOOL fieldsOK = XYZAdvRestoreRoleFields(hero, written, oldVals, oldRawHex, &rwhy);
        BOOL skillsSame = YES;
        BOOL routeOK = YES;
        if (isStar18) {
            void *awMc = XYZAdvObjectClass(awMgr);
            int32_t orr = oldRoute;
            void *rp[2] = { hero, &orr };
            void *e0 = NULL;
            NSString *er0 = nil;
            XYZAdvInvokeExact(awMgr, awMc, "SetAwakeRouteType", @"System.Void",
                              @[@"HeroData", @"System.Int32"], rp, &e0, &er0);
            int32_t rnow = -1;
            routeOK = (e0 == NULL && er0 == nil) && XYZAdvReadFieldInt(hero, @"awakeRouteType", &rnow) && rnow == oldRoute;
            NSArray<NSNumber *> *skillsNow = nil;
            skillsSame = XYZAdvReadSkillIDs(hero, &skillsNow, NULL) &&
                         [skillsNow isEqualToArray:skillsBefore];
        }
        BOOL fullyRestored = fieldsOK && skillsSame && routeOK;
        XYZTrace(@"role recover reason=%@ saveAttempted=%d fieldsOK=%d skillsSame=%d routeOK=%d",
                 reason ?: @"?", saveWasAttempted, fieldsOK, skillsSame, routeOK);
        if (!fullyRestored) {
            XYZAdvRoleDomainLocked = YES;
            if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"%@；字段/路线/技能还原未确认，请重启游戏后核对", reason ?: @"操作失败"]);
            return NO;
        }
        if (saveWasAttempted) {
            NSString *swhy = nil;
            if (!XYZAdvPersistRoleRef(hero, &swhy)) {
                XYZAdvRoleDomainLocked = YES;
                if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"%@；还原后保存失败（%@），请重启核对", reason ?: @"操作失败", swhy ?: @"?"]);
                return NO;
            }
        }
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"%@（已还原）", reason ?: @"操作失败"]);
        return YES;
    };

    // Pre-save postcheck + gate + list stability.
    NSString *pwhy = nil;
    if (!XYZAdvCompareRoleProtected(hero, expected, nil, @"写入后", &pwhy) ||
        ![(XYZAdvReadStringFieldTyped(hero, @"RoleName") ?: @"") isEqualToString:roleName] ||
        !XYZAdvRoleManagersStable(degMgrStart, saveMgrStart) ||
        !XYZAdvRoleListStable(manager, uiList, index, hero)) {
        recoverLate(pwhy ?: @"写入后身份/字段校验失败", NO);
        return NO;
    }
    if (!isStar18) {
        NSArray<NSNumber *> *skillsNow = nil;
        if (!XYZAdvReadSkillIDs(hero, &skillsNow, NULL) ||
            ![skillsNow isEqualToArray:skillsBefore]) {
            recoverLate(@"不应改变的觉醒技能被改变", NO);
            return NO;
        }
    }
    if (!XYZAdvCheckWriteGate(&why)) {
        recoverLate(why ?: @"写入门控失效", NO);
        return NO;
    }
    XYZTrace(@"role save roleID=%d action=%@", roleID, action);
    NSString *swhy = nil;
    if (!XYZAdvPersistRoleRef(hero, &swhy)) {
        recoverLate([NSString stringWithFormat:@"SaveRole 失败（%@）", swhy ?: @"?"], YES);
        return NO;
    }

    // Post-save verification.
    NSDictionary<NSString *, NSNumber *> *after = XYZAdvReadRoleProtected(hero);
    NSString *vwhy = nil;
    BOOL ok = after != nil;
    if (ok) {
        for (NSString *f in XYZAdvRoleProtectedFields()) {
            if (XYZAdvRolePowerFieldExempt(f)) continue;
            if (after[f].intValue != expected[f].intValue) {
                ok = NO;
                vwhy = [NSString stringWithFormat:@"保存后字段 %@=%d（期望 %d）", f, after[f].intValue, expected[f].intValue];
                break;
            }
        }
    } else {
        vwhy = @"保存后角色字段不可读";
    }
    int32_t own2 = -1;
    if (ok && (!XYZAdvReadFieldInt(hero, @"isOwn", &own2) || own2 != 1)) {
        ok = NO; vwhy = @"保存后 isOwn 变化";
    }
    if (ok && ![(XYZAdvReadStringFieldTyped(hero, @"RoleName") ?: @"") isEqualToString:roleName]) {
        ok = NO; vwhy = @"保存后 RoleName 变化";
    }
    if (ok && (!XYZAdvRoleManagersStable(degMgrStart, saveMgrStart) ||
               !XYZAdvRoleListStable(manager, uiList, index, hero))) {
        ok = NO; vwhy = @"保存后角色列表/对象/管理器身份变化";
    }
    if (ok && isStar18) {
        NSString *awV = nil;
        if (!XYZAdvAwakeVerifySlots(awMgr, XYZAdvObjectClass(awMgr), hero, chosenRoute, &awV)) {
            ok = NO; vwhy = [NSString stringWithFormat:@"保存后超觉醒校验失败：%@", awV ?: @"?"];
        }
    }
    if (ok && isTraining) {
        int32_t dexp = 0, lv = -1;
        if (!XYZAdvReadFieldInt(hero, @"DegreeExp", &dexp) || dexp != targets[@"DegreeExp"].intValue ||
            !XYZAdvDegreeLevelForExp(dexp, &lv, NULL) || lv != 20) {
            ok = NO; vwhy = @"保存后训练目标未映射 20 级";
        }
    }
    if (ok && !isStar18) {
        // Skills must remain unchanged for star6/star12.
        NSArray<NSNumber *> *skillsNow = nil;
        if (!XYZAdvReadSkillIDs(hero, &skillsNow, NULL) ||
            ![skillsNow isEqualToArray:skillsBefore]) {
            ok = NO; vwhy = @"保存后觉醒技能发生变化";
        }
    }
    if (!ok) {
        recoverLate([NSString stringWithFormat:@"保存后校验失败：%@", vwhy ?: @"?"], YES);
        return NO;
    }
    XYZTrace(@"role action done id=%d op=%@ written=%@", roleID, action, [toWrite componentsJoinedByString:@","]);
    return YES;
}

#pragma mark - Skin (v40.0.90)

static void *XYZAdvSkinMgr(void) {
    return OXAdvMgr(@"skin", @"skin_mgr");
}
static void *XYZAdvUIMgr(void) {
    return OXAdvMgr(@"ui_mgr", @"ui_game_mgr");
}
static void *XYZAdvSaveMgr(void) {
    return OXAdvMgr(@"save", @"save_datas");
}

static void *XYZAdvFindRoleByID(void *list, int32_t roleID, int32_t *outIndex) {
    if (!list || roleID <= 0) return NULL;
    int32_t n = [XYZI2 listCount:list];
    if (n <= 0 || n > 4096) return NULL;
    for (int32_t i = 0; i < n; i++) {
        void *h = [XYZI2 listItem:list index:i];
        int32_t rid = 0;
        if (h && XYZAdvReadFieldInt(h, @"RoleID", &rid) && rid == roleID) {
            if (outIndex) *outIndex = i;
            return h;
        }
    }
    return NULL;
}

static BOOL XYZAdvSkinOwned(void *hero) {
    int32_t own = -1;
    // Reference _FPSReadValues 0x41438-0x41458: isOwn is a Boolean flag tested
    // against zero (nonzero means owned), not an exact ==1 comparison.
    return hero && XYZAdvReadFieldInt(hero, @"isOwn", &own) && own != 0;
}

#pragma mark - HeroData.skins family identity (reference _FPSkinResolveIdentity 0x3b294)

// Reference _FPSkinResolveIdentity 0x3b294: HeroData.skins is an array of
// positive unique ints; skins[0] is the stable family/base id used as the
// archive key (RoleList entry +0x34, passed as baseId to
// _FPRoleArchiveWrite), and the requested RoleID must appear in that array.
// Reference 0x3b3fc-0x3b46c: resolve System.Array by namespace+name, then
// FPMFind exact signatures get_Length()->System.Int32 and
// GetValue(System.Int32)->System.Object on that class; FPMCall 0x32c34
// validates il2cpp_class_is_assignable_from(declaring class, object class)
// before il2cpp_runtime_invoke (a synthesized array class is a subclass of
// System.Array). Elements are decoded by _FPMDecodeInt 0x343d0: ObscuredInt
// strict op_Implicit (or plain Int32).
static BOOL XYZAdvReadSkinsArrayOnce(void *hero, NSArray<NSNumber *> **outVals, NSString **why) {
    if (outVals) *outVals = nil;
    if (why) *why = nil;
    if (!hero) { if (why) *why = @"角色对象为空"; return NO; }
    NSString *hcn = [XYZI2 classNameOf:hero] ?: @"";
    if (![hcn isEqualToString:@"HeroData"]) {
        if (why) *why = [NSString stringWithFormat:@"对象类不是 HeroData：%@", hcn];
        return NO;
    }
    void *box = [XYZI2 fieldObjectNamed:@"skins" on:hero];
    if (!box) { if (why) *why = @"skins 字段缺失或为空"; return NO; }
    NSString *bcn = [XYZI2 classNameOf:box] ?: @"";
    // Positive-only cache: a class pointer is stable for the process lifetime.
    static void *ac = NULL;
    if (!ac) ac = [XYZI2 classInNamespace:"System" name:"Array"];
    if (!ac) {
        if (why) *why = [NSString stringWithFormat:@"System.Array 未找到（skins 类=%@）", bcn];
        return NO;
    }
    void *exc = NULL;
    NSString *rwhy = nil;
    void *lenBox = [XYZI2 invokeExactOn:box declaredClass:ac method:"get_Length"
                               retType:@"System.Int32" paramTypes:@[] params:NULL
                             exception:&exc reason:&rwhy];
    int32_t n = -1;
    BOOL lenOK = !exc && !rwhy && lenBox && [XYZI2 readIntFromObject:lenBox value:&n];
    if (!lenOK || n < 1 || n > 128) {
        if (why) *why = [NSString stringWithFormat:@"skins get_Length 失败或超出 1..128（skins 类=%@ n=%d why=%@ exc=%@）",
                         bcn, n, rwhy ?: @"-",
                         exc ? ([XYZI2 formatIl2CppException:exc maxLength:80] ?: @"?") : @"-"];
        return NO;
    }
    NSMutableArray<NSNumber *> *vals = [NSMutableArray array];
    NSMutableSet<NSNumber *> *seen = [NSMutableSet set];
    for (int32_t i = 0; i < n; i++) {
        int32_t idx = i;
        void *params[1] = { &idx };
        exc = NULL; rwhy = nil;
        void *v = [XYZI2 invokeExactOn:box declaredClass:ac method:"GetValue"
                               retType:@"System.Object" paramTypes:@[@"System.Int32"] params:params
                             exception:&exc reason:&rwhy];
        int32_t iv = 0;
        BOOL ok = !exc && !rwhy && v && [XYZI2 readIntFromObject:v value:&iv] && iv >= 1;
        if (!ok) {
            NSString *vcn = v ? ([XYZI2 classNameOf:v] ?: @"?") : @"nil";
            if (why) *why = [NSString stringWithFormat:@"skins[%d] 不可解码或非正（skins 类=%@ v=%@ why=%@ exc=%@）",
                             i, bcn, vcn, rwhy ?: @"-",
                             exc ? ([XYZI2 formatIl2CppException:exc maxLength:80] ?: @"?") : @"-"];
            return NO;
        }
        if ([seen containsObject:@(iv)]) {
            if (why) *why = [NSString stringWithFormat:@"skins 含重复值 %d", iv];
            return NO;
        }
        [seen addObject:@(iv)];
        [vals addObject:@(iv)];
    }
    if (outVals) *outVals = vals;
    return YES;
}

// Two stable reads + RoleID membership check (reference 0x3b544-0x3b6a0).
static BOOL XYZAdvResolveFamilyIdentity(void *hero, int32_t wantId, int32_t *outBaseId,
                                       int32_t *outIndex, int32_t *outCount,
                                       NSArray<NSNumber *> **outSkins, NSString **why) {
    if (outBaseId) *outBaseId = 0;
    if (outIndex) *outIndex = -1;
    if (outCount) *outCount = 0;
    if (outSkins) *outSkins = nil;
    if (why) *why = nil;
    NSArray<NSNumber *> *a = nil, *b = nil;
    NSString *w = nil;
    if (!XYZAdvReadSkinsArrayOnce(hero, &a, &w) || a.count == 0) {
        if (why) *why = w ?: @"skins 读取失败";
        return NO;
    }
    if (!XYZAdvReadSkinsArrayOnce(hero, &b, &w) || ![a isEqualToArray:b]) {
        if (why) *why = w ?: @"skins 两次读取不一致";
        return NO;
    }
    NSInteger idx = [a indexOfObject:@(wantId)];
    if (idx == NSNotFound) {
        if (why) *why = [NSString stringWithFormat:@"skins 不含目标 id %d", wantId];
        return NO;
    }
    if (outBaseId) *outBaseId = a[0].intValue;
    if (outIndex) *outIndex = (int32_t)idx;
    if (outCount) *outCount = (int32_t)a.count;
    if (outSkins) *outSkins = a;
    return YES;
}

// Reference _RAMapping / _RAExpected: find the unique owned RoleList entry
// whose resolved family id (skins[0]) == baseId and whose skins[] contains
// skinId. Returns that HeroData and its actual RoleID (for runtime curSkin).
static BOOL XYZAdvFindRoleByFamilyAndSkin(void *roleList, int32_t familyId, int32_t skinId,
                                          void **outHero, int32_t *outRoleId,
                                          int32_t *outSkinIndex, int32_t *outSkinCount,
                                          NSString **why) {
    if (outHero) *outHero = NULL;
    if (outRoleId) *outRoleId = 0;
    if (outSkinIndex) *outSkinIndex = -1;
    if (outSkinCount) *outSkinCount = 0;
    if (why) *why = nil;
    int32_t n = roleList ? [XYZI2 listCount:roleList] : -1;
    if (n <= 0 || n > 4096) { if (why) *why = @"RoleList 数量异常"; return NO; }
    void *match = NULL; int32_t matchRole = 0, matchIdx = -1, matchCnt = 0;
    int32_t matches = 0, ownedMatches = 0;
    for (int32_t i = 0; i < n; i++) {
        void *h = [XYZI2 listItem:roleList index:i];
        if (!h) continue;
        int32_t rid = 0, own = 0;
        if (!XYZAdvReadFieldInt(h, @"RoleID", &rid) || rid <= 0) continue;
        (void)XYZAdvReadFieldInt(h, @"isOwn", &own);
        int32_t fam = 0, idx = -1, cnt = 0;
        NSArray<NSNumber *> *skins = nil;
        if (!XYZAdvResolveFamilyIdentity(h, rid, &fam, &idx, &cnt, &skins, NULL)) continue;
        if (fam != familyId) continue;
        if (![skins containsObject:@(skinId)]) continue;
        matches++;
        if (own != 0) {
            ownedMatches++;
            match = h; matchRole = rid; matchIdx = idx; matchCnt = cnt;
        }
    }
    if (matches != 1 || ownedMatches != 1 || !match) {
        if (why) *why = [NSString stringWithFormat:@"未能唯一确定 family=%d skin=%d 的已拥有本体（matches=%d owned=%d）",
                         familyId, skinId, matches, ownedMatches];
        return NO;
    }
    if (outHero) *outHero = match;
    if (outRoleId) *outRoleId = matchRole;
    if (outSkinIndex) *outSkinIndex = matchIdx;
    if (outSkinCount) *outSkinCount = matchCnt;
    return YES;
}

static BOOL XYZAdvIsSkinPending(int32_t skinId) {
    return XYZAdvSkinPendingIDs && [XYZAdvSkinPendingIDs containsObject:@(skinId)];
}

static void XYZAdvSetSkinPending(int32_t skinId, BOOL pending) {
    if (!XYZAdvSkinPendingIDs) XYZAdvSkinPendingIDs = [NSMutableSet set];
    if (pending) [XYZAdvSkinPendingIDs addObject:@(skinId)];
    else [XYZAdvSkinPendingIDs removeObject:@(skinId)];
}

static BOOL XYZAdvGetRoleSkinList(void *ui, void *uiClass, int32_t baseId, NSArray<NSNumber *> **outIDs) {
    if (outIDs) *outIDs = nil;
    int32_t b = baseId;
    void *params[1] = { &b };
    void *exc = NULL;
    NSString *why = nil;
    // Reference FPSOpen 0x3bb00-0x3bb38 resolves GetRoleSkinList by full
    // signature (Int32)->List<Int32>. UIGameManager also has a
    // GetRoleSkinList(HeroData) overload, so name+argc lookup is unsafe.
    void *list = XYZAdvInvokeExact(ui, uiClass, "GetRoleSkinList",
                                   @"System.Collections.Generic.List<System.Int32>",
                                   @[@"System.Int32"], params, &exc, &why);
    if (why || exc || !list || ![[XYZI2 classNameOf:list] containsString:@"List"]) {
        XYZTrace(@"GetRoleSkinList(%d) failed: %@", baseId, why ?: @"返回空或类型不符");
        return NO;
    }
    int32_t n = [XYZI2 listCount:list];
    if (n < 0 || n > 128) return NO;
    NSMutableArray<NSNumber *> *ids = [NSMutableArray array];
    NSMutableSet<NSNumber *> *seen = [NSMutableSet set];
    for (int32_t i = 0; i < n; i++) {
        void *it = [XYZI2 listItem:list index:i];
        int32_t v = 0;
        // Reference _FPSRows 0x3c17c skips id<1 at the row layer (instead of
        // failing the catalog read); keep every readable int so the second
        // stability read compares the full catalog, and let loadSkins skip <1.
        if (!it || ![XYZI2 readIntFromObject:it value:&v]) return NO;
        if ([seen containsObject:@(v)]) return NO;
        [seen addObject:@(v)];
        [ids addObject:@(v)];
    }
    // Reference _FPSRows 0x3c1bc-0x3c28c: re-read count and every item; the
    // catalog must be identical across the two reads.
    if ([XYZI2 listCount:list] != n) { XYZTrace(@"GetRoleSkinList(%d) changed count", baseId); return NO; }
    for (int32_t i = 0; i < n; i++) {
        void *it = [XYZI2 listItem:list index:i];
        int32_t v = 0;
        if (!it || ![XYZI2 readIntFromObject:it value:&v] || v != ids[(NSUInteger)i].intValue) {
            XYZTrace(@"GetRoleSkinList(%d) changed item %d", baseId, i);
            return NO;
        }
    }
    if (outIDs) *outIDs = ids;
    return YES;
}

// Reference _FPSKnownName.names (79 entries delivered via Plan B advanced vault).
static NSString *XYZAdvSkinKnownNameForID(int32_t skinId) {
    return [[XYZConfigVault shared] advSkinNameForID:skinId];
}

// Reference _FPSName 0x41e80: get_LRoleName() -> RoleName field -> known
// table -> "ID %d（名称未知）". Deviation (extension): missing method / call
// failure / decode failure degrade to the next source instead of returning nil.
static NSString *XYZAdvSkinNameForObject(void *obj, int32_t itemID) {
    if (obj) {
        void *cls = XYZAdvObjectClass(obj);
        if (cls && XYZAdvMethodContract(cls, "get_LRoleName", @[], @"System.String", NO)) {
            void *exc = NULL;
            NSString *why = nil;
            void *r = XYZAdvInvokeExact(obj, cls, "get_LRoleName", @"System.String", @[], NULL, &exc, &why);
            if (!exc && !why && r) {
                NSString *s = [XYZI2 stringFromIl2Cpp:r];
                if (s.length > 0) return s;
            } else {
                XYZTrace(@"skin name get_LRoleName fallback id=%d (%@)", itemID, why ?: @"exception");
            }
        }
        NSString *rn = XYZAdvReadStringFieldTyped(obj, @"RoleName");
        if (rn.length > 0) return rn;
    }
    NSString *known = XYZAdvSkinKnownNameForID(itemID);
    if (known) return known;
    return [NSString stringWithFormat:@"ID %d（名称未知）", itemID];
}

// Reference _FPSAppendRow 0x418b8 / 0x41860: the object passed to _FPSName
// comes from RoleDataManager.FindSkinInfo(Int32) -> HeroData; resolved lazily
// per displayed id and cached (not for the full 177-entry catalog).
static NSString *XYZAdvSkinDisplayName(int32_t itemID, void *fallbackObj, void *rm, void *rc,
                                       NSMutableDictionary<NSNumber *, NSString *> *cache) {
    if (itemID <= 0) return [NSString stringWithFormat:@"ID %d（名称未知）", itemID];
    NSString *cached = cache[@(itemID)];
    if (cached) return cached;
    NSString *name = nil;
    if (rm && rc && XYZAdvMethodContract(rc, "FindSkinInfo", @[@"System.Int32"], @"HeroData", NO)) {
        int32_t arg = itemID;
        void *params[1] = { &arg };
        void *exc = NULL;
        NSString *why = nil;
        void *obj = XYZAdvInvokeExact(rm, rc, "FindSkinInfo", @"HeroData",
                                      @[@"System.Int32"], params, &exc, &why);
        if (!exc && !why && obj) name = XYZAdvSkinNameForObject(obj, itemID);
    }
    if (name.length == 0 && fallbackObj) name = XYZAdvSkinNameForObject(fallbackObj, itemID);
    if (name.length == 0) name = XYZAdvSkinKnownNameForID(itemID);
    if (name.length == 0) name = [NSString stringWithFormat:@"ID %d（名称未知）", itemID];
    cache[@(itemID)] = name;
    return name;
}

// Reads the 11-field FPS snapshot on a base hero. Fields that do not exist are
// skipped; RoleID/Level/Quality/curSkin/isOwn are mandatory.
static NSDictionary<NSString *, NSNumber *> *XYZAdvReadSkinBaseSnapshot(void *hero) {
    NSArray<NSString *> *fields = @[@"RoleID", @"SkinLevel", @"curSkin", @"Level", @"Quality",
                                    @"RoleExp", @"curAttributeLv", @"curAwakenLv", @"curSuperAwakeLv",
                                    @"isOwn", @"IsNewRole"];
    NSArray<NSString *> *req = @[@"RoleID", @"curSkin", @"Level", @"Quality", @"isOwn"];
    NSMutableDictionary<NSString *, NSNumber *> *d = [NSMutableDictionary dictionary];
    for (NSString *f in fields) {
        int32_t v = 0;
        if (XYZAdvReadFieldInt(hero, f, &v)) {
            d[f] = @(v);
        } else if ([req containsObject:f]) {
            return nil;
        }
    }
    return d;
}

+ (NSArray<NSDictionary *> *)loadSkins {
    if (![self ready]) return @[];
    XYZTrace(@"skin load begin");
    void *rm = XYZAdvRoleManagerRef();
    void *rc = XYZAdvObjectClass(rm);
    void *ui = XYZAdvUIMgr();
    void *uic = XYZAdvObjectClass(ui);
    void *sm = XYZAdvSkinMgr();
    void *smc = XYZAdvObjectClass(sm);
    if (!rm || !ui || !sm) { XYZTrace(@"skin load: managers missing"); return @[]; }
    if (!XYZAdvMethodContract(rc, "get_RoleList", @[], @"System.Collections.Generic.List<HeroData>", NO) ||
        !XYZAdvMethodContract(rc, "get_SkinList", @[], @"System.Collections.Generic.List<HeroData>", NO) ||
        !XYZAdvMethodContract(rc, "get_SkinLevelList", @[], @"System.Collections.Generic.List<HeroData>", NO) ||
        !XYZAdvMethodContract(rc, "FindSkinInfo", @[@"System.Int32"], @"HeroData", NO) ||
        !XYZAdvMethodContract(uic, "GetRoleSkinList", @[@"System.Int32"], @"System.Collections.Generic.List<System.Int32>", NO) ||
        !XYZAdvMethodContract(smc, "getSkinLevel", @[@"System.Int32"], @"System.Int32", NO)) {
        XYZTrace(@"skin load: contracts failed");
        return @[];
    }
    // v40.0.94: use the field roleList (proven) instead of invoking get_RoleList().
    void *roleList = XYZAdvRoleListOf(rm);
    void *exc = NULL;
    NSString *iwhy = nil;
    void *skinList = XYZAdvInvokeExact(rm, rc, "get_SkinList",
                                       @"System.Collections.Generic.List<HeroData>",
                                       @[], NULL, &exc, &iwhy);
    if (iwhy || exc || !skinList) { XYZTrace(@"skin load: get_SkinList failed (%@)", iwhy ?: @"?"); return @[]; }
    exc = NULL; iwhy = nil;
    void *levelList = XYZAdvInvokeExact(rm, rc, "get_SkinLevelList",
                                        @"System.Collections.Generic.List<HeroData>",
                                        @[], NULL, &exc, &iwhy);
    if (iwhy || exc || !levelList) { XYZTrace(@"skin load: get_SkinLevelList failed (%@)", iwhy ?: @"?"); return @[]; }
    if (!roleList || skinList == roleList || levelList == roleList || skinList == levelList) {
        XYZTrace(@"skin load: list identity invalid"); return @[];
    }
    int32_t count = [XYZI2 listCount:roleList];
    int32_t skinCount = [XYZI2 listCount:skinList];
    if (count <= 0 || count > 4096 || skinCount < 0 || skinCount > 4096) {
        XYZTrace(@"skin load: list counts invalid %d/%d", count, skinCount); return @[];
    }
    // One pass over each list: RoleID -> record/owned (avoids O(skins*roles)).
    // Names are resolved lazily per displayed id through FindSkinInfo + _FPSName.
    NSMutableDictionary<NSNumber *, NSValue *> *skinRecords = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSNumber *> *skinOwned = [NSMutableDictionary dictionary];
    for (int32_t i = 0; i < skinCount; i++) {
        void *h = [XYZI2 listItem:skinList index:i];
        int32_t rid = 0;
        if (!h || !XYZAdvReadFieldInt(h, @"RoleID", &rid) || rid <= 0) {
            XYZTrace(@"skin load: SkinList[%d] RoleID unreadable", i); return @[];
        }
        if (skinRecords[@(rid)]) { XYZTrace(@"skin load: SkinList RoleID duplicate %d", rid); return @[]; }
        skinRecords[@(rid)] = [NSValue valueWithPointer:h];
        skinOwned[@(rid)] = @(XYZAdvSkinOwned(h) ? 1 : 0);
    }
    NSMutableDictionary<NSNumber *, NSValue *> *roleRecords = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSNumber *> *roleCurSkin = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSNumber *> *roleFamily = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSArray<NSNumber *> *> *roleSkins = [NSMutableDictionary dictionary];
    NSMutableArray<NSNumber *> *fallbackOwned = [NSMutableArray array];
    int32_t nonOwnedFail = 0;
    NSString *nonOwnedSample = nil;
    for (int32_t i = 0; i < count; i++) {
        void *base = [XYZI2 listItem:roleList index:i];
        int32_t baseId = 0;
        if (!base || !XYZAdvReadFieldInt(base, @"RoleID", &baseId) || baseId <= 0) continue;
        if (roleRecords[@(baseId)]) { XYZTrace(@"skin load: RoleList RoleID duplicate %d", baseId); return @[]; }
        BOOL owned = XYZAdvSkinOwned(base);
        roleRecords[@(baseId)] = [NSValue valueWithPointer:base];
        // Reference _FPSkinResolveIdentity 0x3b294: resolve family/base id =
        // HeroData.skins[0] (RoleList entry +0x34); RoleID must be in skins[].
        int32_t fam = 0, fidx = -1, fcnt = 0;
        NSArray<NSNumber *> *skins = nil; NSString *fwhy = nil;
        if (XYZAdvResolveFamilyIdentity(base, baseId, &fam, &fidx, &fcnt, &skins, &fwhy)) {
            roleFamily[@(baseId)] = @(fam);
            roleSkins[@(baseId)] = skins ?: @[];
            if (owned) {
                XYZTrace(@"skin load: role id=%d family=%d skins=[%@] idx=%d n=%d",
                         baseId, fam, [skins componentsJoinedByString:@","], fidx, fcnt);
            }
        } else {
            if (owned) {
                XYZTrace(@"skin load: role identity fail id=%d own=1 (%@)", baseId, fwhy ?: @"?");
            } else {
                nonOwnedFail++;
                if (!nonOwnedSample) nonOwnedSample = fwhy;
            }
        }
        if (owned) {
            [fallbackOwned addObject:@(baseId)];
        }
        int32_t cs = 0;
        roleCurSkin[@(baseId)] = @(XYZAdvReadFieldInt(base, @"curSkin", &cs) ? cs : 0);
    }
    if (nonOwnedFail > 0) {
        XYZTrace(@"skin load: non-owned identity fail count=%d sample=%@", nonOwnedFail, nonOwnedSample ?: @"?");
    }
    // Reference _FPSRows 0x3bf9c-0x3c008 builds base rows from RoleList rows
    // whose owned flag (entry+0x2c, decoded as Boolean = HeroData.isOwn) is
    // nonzero. SaveDatas.ownRoleIdList is NOT the row gate; reference only
    // snapshots it (_FPSOwnIDs 0x40e00: Count<=4096, each item decodable int,
    // two identical reads) for stability/restore checks. Use the RoleList
    // isOwn scan for rows and read ownRoleIdList separately, without the
    // invented positivity/unique/membership constraints.
    NSMutableArray<NSNumber *> *ownedBaseIDs = fallbackOwned;
    {
        void *saveMgr = XYZAdvSaveMgr();
        void *ownField = saveMgr ? [XYZI2 fieldObjectNamed:@"ownRoleIdList" on:saveMgr] : NULL;
        NSString *ownCls = ownField ? ([XYZI2 classNameOf:ownField] ?: @"?") : @"nil";
        int32_t on = (ownField && [ownCls containsString:@"List"]) ? [XYZI2 listCount:ownField] : -1;
        NSMutableString *items = [NSMutableString string];
        BOOL stable = NO;
        if (on >= 0 && on <= 4096) {
            NSMutableArray<NSNumber *> *vals = [NSMutableArray array];
            BOOL ok = YES;
            for (int32_t i = 0; i < on; i++) {
                void *it = [XYZI2 listItem:ownField index:i];
                int32_t v = 0;
                NSString *icn = it ? ([XYZI2 classNameOf:it] ?: @"?") : @"nil";
                BOOL rok = it && [XYZI2 readIntFromObject:it value:&v];
                if (!rok) ok = NO;
                if (i) [items appendString:@","];
                [items appendFormat:@"%d:%@:%@%d", i, icn, rok ? @"" : @"!", v];
                [vals addObject:@(v)];
            }
            if (ok && [XYZI2 listCount:ownField] == on) {
                BOOL same = YES;
                for (int32_t i = 0; i < on; i++) {
                    void *it = [XYZI2 listItem:ownField index:i];
                    int32_t v = 0;
                    if (!it || ![XYZI2 readIntFromObject:it value:&v] || v != vals[(NSUInteger)i].intValue) { same = NO; break; }
                }
                stable = same;
            }
        }
        XYZTrace(@"skin load: ownRoleIdList field=%p cls=%@ n=%d items=[%@] stable=%d (rows from RoleList isOwn)",
                 ownField, ownCls, on, items, stable ? 1 : 0);
    }
    XYZTrace(@"skin load: roleList=%d ownedBases=%lu skinList=%d", count, (unsigned long)ownedBaseIDs.count, skinCount);
    NSMutableArray<NSDictionary *> *rows = [NSMutableArray array];
    NSMutableDictionary<NSNumber *, NSString *> *nameCache = [NSMutableDictionary dictionary];
    NSUInteger baseDone = 0, levelFail = 0;
    NSMutableSet<NSNumber *> *seenFamilies = [NSMutableSet set];
    BOOL findBaseOK = XYZAdvMethodContract(rc, "FindBaseHeroBySkinId", @[@"System.Int32"], @"HeroData", NO);
    if (!findBaseOK) XYZTrace(@"skin load: FindBaseHeroBySkinId contract missing; findBase=0");
    int fbFail = 0;
    for (NSNumber *bidN in ownedBaseIDs) {
        int32_t roleId = bidN.intValue;
        NSNumber *famN = roleFamily[bidN];
        if (!famN) {
            XYZTrace(@"skin load: base role=%d has no family identity -> skipped", roleId);
            continue;
        }
        // Reference _FPSRows: baseId = resolved family id (skins[0]);
        // GetRoleSkinList is invoked with that family id. Reference aborts the
        // whole page on duplicate family ids (0x3bdbc-0x3bde8); this simplified
        // loader skips the duplicate instead (known deviation, not observed on
        // this account).
        int32_t baseId = famN.intValue;
        if ([seenFamilies containsObject:@(baseId)]) {
            XYZTrace(@"skin load: duplicate family=%d role=%d -> skipped", baseId, roleId);
            continue;
        }
        [seenFamilies addObject:@(baseId)];
        NSArray<NSNumber *> *ids = nil;
        if (!XYZAdvGetRoleSkinList(ui, uic, baseId, &ids)) {
            XYZTrace(@"skin load: GetRoleSkinList failed base=%d role=%d -> skipped", baseId, roleId);
            continue;
        }
        if (baseDone == 0) {
            XYZTrace(@"skin load: first GetRoleSkinList base=%d(role=%d) n=%lu", baseId, roleId, (unsigned long)ids.count);
        }
        baseDone++;
        int32_t curSkin = roleCurSkin[bidN].intValue;
        void *baseObj = [roleRecords[bidN] pointerValue];
        // Reference _FPSAppendRow 0x41860-0x418a4: baseName is resolved from
        // FindSkinInfo(baseId = skins[0]), not from the slot's RoleID.
        NSString *baseName = XYZAdvSkinDisplayName(baseId, NULL, rm, rc, nameCache);
        NSArray<NSNumber *> *baseSkins = roleSkins[bidN] ?: @[];
        // Reference _FPSRows 0x54554-0x54588 + _FPSAppendRow 0x5a48c-0x5a4e0:
        // append the owned base (default) skin row BEFORE the catalog loop so
        // base skins can be selected for 0..25 skin star upgrades.
        {
            int32_t baseLv = 0;
            int32_t barg = baseId;
            void *blp[1] = { &barg };
            void *bexc = NULL;
            NSString *blwhy = nil;
            void *blvBox = XYZAdvInvokeExact(sm, smc, "getSkinLevel", @"System.Int32",
                                             @[@"System.Int32"], blp, &bexc, &blwhy);
            int32_t bgot = -1;
            if (blwhy || bexc || !blvBox || ![XYZI2 readIntFromObject:blvBox value:&bgot] || bgot < 0 || bgot > 25) {
                levelFail++;
                if (levelFail <= 3) XYZTrace(@"skin load: getSkinLevel failed base=%d (%@)", baseId, blwhy ?: @"值异常");
            } else {
                baseLv = bgot;
            }
            BOOL baseWorn = (curSkin == baseId) || (curSkin == 0 && roleId == baseId);
            XYZTrace(@"skin row base=%d role=%d skin=%d isBase=1 owned=1 level=%d worn=%d",
                     baseId, roleId, baseId, baseLv, baseWorn ? 1 : 0);
            [rows addObject:@{@"baseId": @(baseId), @"roleId": @(roleId), @"baseName": baseName ?: @"",
                              @"skinId": @(baseId), @"skinName": baseName ?: @"",
                              @"level": @(baseLv), @"owned": @(1), @"isBase": @(1),
                              @"worn": @(baseWorn ? 1 : 0)}];
            if (rows.count > 4096) return @[];
        }
        for (NSNumber *idn in ids) {
            int32_t skinId = idn.intValue;
            if (skinId < 1) continue;
            // Reference _FPSRows 0x3c184-0x3c18c: skip the base id itself (its
            // base row was appended before the catalog loop).
            if (skinId == baseId) continue;
            // Reference _FPSRows 0x3c190-0x3c1b8 + 0x3c0e4-0x3c0e8: scan the
            // RoleList snapshot for an entry whose RoleID == skinId; only if
            // that entry pointer x9 != the current entry pointer x24 does the
            // reference abort with 0xa634c (皮肤目录ID同时属于本体列表). A hit
            // on the current entry itself (skinId == roleId, e.g. an owned
            // variant slot 5165 whose RoleID is one of its own family skins)
            // is allowed and still appends a row. RoleIDs are unique in
            // RoleList (duplicate RoleID aborts above), so the pointer test is
            // equivalent to skinId != roleId; the pointer form is used here
            // exactly like the reference (x9 != x24).
            void *conflictEntry = [roleRecords[@(skinId)] pointerValue];
            if (conflictEntry && conflictEntry != baseObj) {
                int32_t conflictRoleId = 0;
                (void)XYZAdvReadFieldInt(conflictEntry, @"RoleID", &conflictRoleId);
                XYZTrace(@"skin load: skinId %d conflicts with RoleList entry RoleID=%d (current role=%d base=%d) -> abort rows",
                         skinId, conflictRoleId, roleId, baseId);
                return @[];
            }
            // Reference _FPSAppendRow: _FPSkinResolveIdentity must find skinId
            // in the base HeroData's skins[] (out[1] >= 0).
            if (![baseSkins containsObject:@(skinId)]) {
                XYZTrace(@"skin load: skin=%d not in role=%d family=%d skins=%lu -> skipped",
                         skinId, roleId, baseId, (unsigned long)baseSkins.count);
                continue;
            }
            int32_t lv = 0;
            int32_t sarg = skinId;
            void *lp[1] = { &sarg };
            void *exc2 = NULL;
            NSString *lwhy = nil;
            void *lvBox = XYZAdvInvokeExact(sm, smc, "getSkinLevel", @"System.Int32",
                                            @[@"System.Int32"], lp, &exc2, &lwhy);
            int32_t got = -1;
            if (lwhy || exc2 || !lvBox || ![XYZI2 readIntFromObject:lvBox value:&got] || got < 0 || got > 25) {
                levelFail++;
                if (levelFail <= 3) XYZTrace(@"skin load: getSkinLevel failed skin=%d (%@)", skinId, lwhy ?: @"值异常");
            } else {
                lv = got;
            }
            // Reference _FPSAppendRow 0x41780-0x417a8 / 0x4181c-0x41830: for a
            // non-base row owned comes ONLY from the SkinList entry whose
            // RoleID == id; the RoleList entry's isOwn is used for the base row
            // only. Do NOT OR the RoleList entry's isOwn here (a variant slot's
            // isOwn does not mean its skin is owned).
            BOOL owned = [skinOwned[@(skinId)] boolValue];
            void *skinObj = [skinRecords[@(skinId)] pointerValue];
            NSString *skinName = XYZAdvSkinDisplayName(skinId, skinObj, rm, rc, nameCache);
            // v40.0.100 diagnostic: compare the catalog base with the base that
            // the game's own FindBaseHeroBySkinId resolves for this skin.
            int32_t resolvedBase = 0;
            if (findBaseOK) {
                int32_t sarg2 = skinId;
                void *rp[1] = { &sarg2 };
                void *re = NULL; NSString *rwhy = nil;
                void *rbh = XYZAdvInvokeExact(rm, rc, "FindBaseHeroBySkinId", @"HeroData",
                                              @[@"System.Int32"], rp, &re, &rwhy);
                int32_t rid = 0;
                BOOL ridOK = !re && !rwhy && rbh && XYZAdvReadFieldInt(rbh, @"RoleID", &rid);
                if (ridOK) resolvedBase = rid;
                if (!ridOK && fbFail < 3) {
                    fbFail++;
                    NSString *whyF = re ? [NSString stringWithFormat:@"exc=%@", [XYZI2 formatIl2CppException:re maxLength:60] ?: @"?"]
                                        : (rwhy ? [NSString stringWithFormat:@"why=%@", rwhy]
                                                : (rbh ? [NSString stringWithFormat:@"rbhCls=%@ rid=%d", [XYZI2 classNameOf:rbh] ?: @"?", rid]
                                                       : @"rbh=nil"));
                    XYZTrace(@"skin load: findBase probe skin=%d %@", skinId, whyF);
                }
            }
            XYZTrace(@"skin row base=%d role=%d skin=%d owned=%d level=%d worn=%d findBase=%d",
                     baseId, roleId, skinId, owned ? 1 : 0, lv, curSkin == skinId ? 1 : 0, resolvedBase);
            [rows addObject:@{@"baseId": @(baseId), @"roleId": @(roleId), @"baseName": baseName ?: @"",
                              @"skinId": @(skinId), @"skinName": skinName,
                              @"level": @(lv), @"owned": @(owned ? 1 : 0), @"isBase": @(0),
                              @"worn": @(curSkin == skinId ? 1 : 0)}];
            if (rows.count > 4096) return @[];
        }
    }
    if (levelFail > 3) XYZTrace(@"skin load: getSkinLevel failures total=%lu", (unsigned long)levelFail);
    XYZTrace(@"skin load done rows=%lu bases=%lu", (unsigned long)rows.count, (unsigned long)baseDone);
    return rows;
}

+ (BOOL)acquireSkin:(int)skinId baseId:(int)baseId error:(NSError **)error {
    if (error) *error = nil;
    if (XYZAdvRoleDomainLocked) { if (error) *error = XYZAdvUnconfirmedErr(@"角色/皮肤数据域已锁定，请重启游戏后核对"); return NO; }
    NSString *why = nil;
    if (!XYZAdvCheckWriteGate(&why) || !_ox_inline_adv_ok(0x80D62907u)) { if (error) *error = XYZAdvError(why ?: OXS_E_AUTH_FAIL()); return NO; }
    if (![self ready]) { if (error) *error = XYZAdvError(@"游戏运行时尚未就绪"); return NO; }
    if (baseId <= 0) { if (error) *error = XYZAdvError(@"皮肤所属本体未知，拒绝猜测或修改"); return NO; }
    if (skinId <= 0) { if (error) *error = XYZAdvError(@"皮肤ID无效"); return NO; }
    if (skinId == baseId) { if (error) *error = XYZAdvError(@"禁止修改本体；此入口不删除角色"); return NO; }
    if (XYZAdvIsSkinPending(skinId)) {
        if (error) *error = XYZAdvError(@"此皮肤上次获取结果尚未确认，已防止重复获取；请重启游戏核对");
        return NO;
    }
    void *rm = XYZAdvRoleManagerRef();
    void *rc = XYZAdvObjectClass(rm);
    void *ui = XYZAdvUIMgr();
    void *uic = XYZAdvObjectClass(ui);
    void *sm = XYZAdvSkinMgr();
    void *smc = XYZAdvObjectClass(sm);
    void *saveMgr = XYZAdvSaveMgr();
    void *saveC = XYZAdvObjectClass(saveMgr);
    if (!rm || !ui || !sm || !saveMgr) { if (error) *error = XYZAdvError(@"皮肤管理器缺失，请先进入游戏主界面"); return NO; }
    if (!XYZAdvMethodContract(rc, "get_RoleList", @[], @"System.Collections.Generic.List<HeroData>", NO) ||
        !XYZAdvMethodContract(rc, "get_SkinList", @[], @"System.Collections.Generic.List<HeroData>", NO) ||
        !XYZAdvMethodContract(rc, "set_SkinList", @[@"System.Collections.Generic.List<HeroData>"], @"System.Void", NO) ||
        !XYZAdvMethodContract(rc, "set_SkinLevelList", @[@"System.Collections.Generic.List<HeroData>"], @"System.Void", NO) ||
        !XYZAdvMethodContract(rc, "BuySkin", @[@"System.Int32"], @"HeroData", NO) ||
        !XYZAdvMethodContract(uic, "GetRoleSkinList", @[@"System.Int32"], @"System.Collections.Generic.List<System.Int32>", NO) ||
        !XYZAdvMethodContract(smc, "getSkinLevel", @[@"System.Int32"], @"System.Int32", NO) ||
        !XYZAdvMethodContract(saveC, "SaveSkinList", @[@"System.Collections.Generic.List<HeroData>"], @"System.Void", NO)) {
        if (error) *error = XYZAdvError(@"皮肤接口契约不符（BuySkin/get_SkinList/SaveSkinList/GetRoleSkinList）");
        return NO;
    }
    void *exc = NULL;
    void *roleList = XYZAdvRoleListOf(rm);
    if (exc || !roleList) { if (error) *error = XYZAdvError(@"读取 RoleList 失败"); return NO; }
    void *base = XYZAdvFindRoleByID(roleList, baseId, NULL);
    if (!XYZAdvSkinOwned(base)) { if (error) *error = XYZAdvError(@"目标皮肤的本体未确认已拥有，拒绝获取、撤销或升星"); return NO; }
    NSString *iwhy = nil;
    void *skinList = XYZAdvInvokeExact(rm, rc, "get_SkinList",
                                       @"System.Collections.Generic.List<HeroData>",
                                       @[], NULL, &exc, &iwhy);
    if (iwhy || exc || !skinList || skinList == roleList) { if (error) *error = XYZAdvError(@"读取 SkinList 失败或与 RoleList 共用集合"); return NO; }
    void *rec = XYZAdvFindRoleByID(skinList, skinId, NULL);
    void *roleRec = XYZAdvFindRoleByID(roleList, skinId, NULL);
    if (!rec) { if (error) *error = XYZAdvError(@"目标缺少独立皮肤背包记录，拒绝对默认对象调用获取"); return NO; }
    if (XYZAdvSkinOwned(rec) || XYZAdvSkinOwned(roleRec)) { if (error) *error = XYZAdvError(@"已拥有该皮肤，无需获取"); return NO; }
    if (roleRec && roleRec != rec) { if (error) *error = XYZAdvError(@"皮肤记录与 RoleList 槽位对象不一致，拒绝获取"); return NO; }
    NSArray<NSNumber *> *ids = nil;
    if (!XYZAdvGetRoleSkinList(ui, uic, baseId, &ids) || ![ids containsObject:@(skinId)]) {
        if (error) *error = XYZAdvError(@"皮肤不属于该本体目录，拒绝获取");
        return NO;
    }
    NSMutableDictionary *bk = [NSMutableDictionary dictionary];
    bk[@"baseId"] = @(baseId); bk[@"skinId"] = @(skinId);
    bk[@"roleCount"] = @([XYZI2 listCount:roleList]);
    bk[@"skinListCount"] = @([XYZI2 listCount:skinList]);
    bk[@"ts"] = XYZAdvTimestamp();
    NSString *bkKey = [NSString stringWithFormat:@"skin-acquire-%d-%@", skinId, XYZAdvTimestamp()];
    NSString *bwhy = nil;
    if (!XYZAdvWriteBackupVerified(bkKey, bk, &bwhy)) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"写前备份失败（%@），已拒绝", bwhy ?: @"?"]);
        return NO;
    }
    if (!XYZAdvCheckWriteGate(&why)) { if (error) *error = XYZAdvError(why ?: @"写入门控失效"); return NO; }
    XYZAdvSetSkinPending(skinId, YES);
    int32_t sid = skinId;
    void *bp[1] = { &sid };
    exc = NULL; iwhy = nil;
    XYZTrace(@"skin acquire BuySkin(%d) base=%d backup=%@", skinId, baseId, bkKey);
    void *ret = XYZAdvInvokeExact(rm, rc, "BuySkin", @"HeroData", @[@"System.Int32"], bp, &exc, &iwhy);
    int32_t retRid = 0;
    if (iwhy || exc || !ret || ![[XYZI2 classNameOf:ret] isEqualToString:@"HeroData"] ||
        !XYZAdvReadFieldInt(ret, @"RoleID", &retRid) || retRid != skinId || !XYZAdvSkinOwned(ret)) {
        if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"BuySkin 调用异常或返回不符（%@）；此皮肤ID已暂停再次获取，请核对游戏内状态", iwhy ?: @"?"]);
        return NO;
    }
    // Re-read role list: the returned owned HeroData must be the real slot object.
    if (!XYZAdvSkinOwned(ret)) {
        if (error) *error = XYZAdvUnconfirmedErr(@"BuySkin返回对象失去拥有状态；此皮肤ID已暂停再次获取");
        return NO;
    }
    if (!XYZAdvCheckWriteGate(&why)) { if (error) *error = XYZAdvUnconfirmedErr(why ?: @"门控失效，皮肤获取结果未确认"); return NO; }
    exc = NULL; iwhy = nil;
    void *skinList2 = XYZAdvInvokeExact(rm, rc, "get_SkinList",
                                        @"System.Collections.Generic.List<HeroData>",
                                        @[], NULL, &exc, &iwhy);
    void *rec3 = (iwhy || exc || !skinList2) ? NULL : XYZAdvFindRoleByID(skinList2, skinId, NULL);
    if (!rec3 || !XYZAdvSkinOwned(rec3)) {
        if (error) *error = XYZAdvUnconfirmedErr(@"BuySkin后 SkinList 中未出现拥有的皮肤记录，结果未确认");
        return NO;
    }
    void *sp[1] = { skinList2 };
    exc = NULL; iwhy = nil;
    XYZTrace(@"skin acquire SaveSkinList");
    XYZAdvInvokeExact(saveMgr, saveC, "SaveSkinList", @"System.Void",
                      @[@"System.Collections.Generic.List<HeroData>"], sp, &exc, &iwhy);
    if (iwhy || exc) {
        XYZAdvRoleDomainLocked = YES;
        if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"SaveSkinList 失败（%@），皮肤获取结果未确认；请重启核对", iwhy ?: @"?"]);
        return NO;
    }
    XYZAdvFlushLocalPlayerPrefs("skin-acquire");
    // Post: re-read lists.
    exc = NULL; iwhy = nil;
    void *skinList3 = XYZAdvInvokeExact(rm, rc, "get_SkinList",
                                        @"System.Collections.Generic.List<HeroData>",
                                        @[], NULL, &exc, &iwhy);
    void *rec4 = (iwhy || exc || !skinList3) ? NULL : XYZAdvFindRoleByID(skinList3, skinId, NULL);
    if (!rec4 || !XYZAdvSkinOwned(rec4)) {
        XYZAdvRoleDomainLocked = YES;
        if (error) *error = XYZAdvUnconfirmedErr(@"保存后 SkinList 回读缺少已拥有皮肤，结果未确认");
        return NO;
    }
    XYZAdvSetSkinPending(skinId, NO);
    XYZAdvForcedWearClearSkin(skinId);
    XYZTrace(@"skin acquire done skin=%d", skinId);
    return YES;
}

+ (BOOL)setSkinLevel:(int)skinId baseId:(int)baseId level:(int)level error:(NSError **)error {
    if (error) *error = nil;
    if (XYZAdvRoleDomainLocked) { if (error) *error = XYZAdvUnconfirmedErr(@"角色/皮肤数据域已锁定，请重启游戏后核对"); return NO; }
    NSString *why = nil;
    if (!XYZAdvCheckWriteGate(&why) || !_ox_inline_adv_ok(0x91E73A08u)) { if (error) *error = XYZAdvError(why ?: OXS_E_AUTH_FAIL()); return NO; }
    if (![self ready]) { if (error) *error = XYZAdvError(@"游戏运行时尚未就绪"); return NO; }
    // Fengye 0.14.2/0.14.3 _FPSPolicy (stars mode == 3): baseId must be valid
    // and level 0..25; base/default skins (skinId == baseId) ARE explicitly
    // allowed for 0..25 skin stars (only acquire/revoke/wear reject base).
    if (baseId <= 0) { if (error) *error = XYZAdvError(@"皮肤所属本体未知，拒绝猜测或修改"); return NO; }
    if (skinId <= 0) { if (error) *error = XYZAdvError(@"皮肤ID无效"); return NO; }
    if (level < 0 || level > 25) { if (error) *error = XYZAdvError(@"皮肤星级仅支持0..25"); return NO; }
    BOOL isBase = (skinId == baseId);
    if (XYZAdvIsSkinPending(skinId)) {
        if (error) *error = XYZAdvError(@"此皮肤上次获取结果尚未确认，已阻止升星；请重启游戏核对");
        return NO;
    }
    void *rm = XYZAdvRoleManagerRef();
    void *rc = XYZAdvObjectClass(rm);
    void *ui = XYZAdvUIMgr();
    void *uic = XYZAdvObjectClass(ui);
    void *sm = XYZAdvSkinMgr();
    void *smc = XYZAdvObjectClass(sm);
    void *saveMgr = XYZAdvSaveMgr();
    void *saveC = XYZAdvObjectClass(saveMgr);
    if (!rm || !ui || !sm || !saveMgr) { if (error) *error = XYZAdvError(@"皮肤管理器缺失"); return NO; }
    if (!XYZAdvMethodContract(rc, "get_RoleList", @[], @"System.Collections.Generic.List<HeroData>", NO) ||
        !XYZAdvMethodContract(rc, "get_SkinList", @[], @"System.Collections.Generic.List<HeroData>", NO) ||
        !XYZAdvMethodContract(rc, "get_SkinLevelList", @[], @"System.Collections.Generic.List<HeroData>", NO) ||
        !XYZAdvMethodContract(rc, "set_SkinList", @[@"System.Collections.Generic.List<HeroData>"], @"System.Void", NO) ||
        !XYZAdvMethodContract(rc, "set_SkinLevelList", @[@"System.Collections.Generic.List<HeroData>"], @"System.Void", NO) ||
        !XYZAdvMethodContract(rc, "UpgradeSkin", @[@"System.Int32", @"System.Int32"], @"System.Void", NO) ||
        !XYZAdvMethodContract(uic, "GetRoleSkinList", @[@"System.Int32"], @"System.Collections.Generic.List<System.Int32>", NO) ||
        !XYZAdvMethodContract(smc, "getSkinLevel", @[@"System.Int32"], @"System.Int32", NO) ||
        !XYZAdvMethodContract(saveC, OXAdvMthC(@"save_skin_level_list"), @[@"System.Collections.Generic.List<HeroData>"], @"System.Void", NO)) {
        if (error) *error = XYZAdvError(@"皮肤升星接口契约不符（UpgradeSkin/getSkinLevel/SaveSkLvList）");
        return NO;
    }
    void *exc = NULL;
    NSString *iwhy = nil;
    void *roleList = XYZAdvRoleListOf(rm);
    void *skinList = XYZAdvInvokeExact(rm, rc, "get_SkinList",
                                       @"System.Collections.Generic.List<HeroData>",
                                       @[], NULL, &exc, &iwhy);
    if (iwhy || exc) skinList = NULL;
    exc = NULL; iwhy = nil;
    void *levelList = XYZAdvInvokeExact(rm, rc, "get_SkinLevelList",
                                        @"System.Collections.Generic.List<HeroData>",
                                        @[], NULL, &exc, &iwhy);
    if (iwhy || exc || !roleList || !skinList || !levelList || skinList == roleList || levelList == roleList || skinList == levelList) {
        if (error) *error = XYZAdvError(@"皮肤相关列表读取失败或共用集合");
        return NO;
    }
    // Fengye 0.14.2 _FPSStarBase (0x56950): count RoleList entries whose family
    // identity (HeroData.skins[0], entry+0x34) equals baseId. Must be unique and owned.
    int32_t roleN = [XYZI2 listCount:roleList];
    if (roleN < 0 || roleN > 4096) {
        if (error) *error = XYZAdvError(@"角色列表数量异常，拒绝升星");
        return NO;
    }
    int famMatches = 0;
    BOOL famOwned = NO;
    for (int32_t i = 0; i < roleN; i++) {
        void *h = [XYZI2 listItem:roleList index:i];
        if (!h) continue;
        int32_t rid = 0;
        if (!XYZAdvReadFieldInt(h, @"RoleID", &rid) || rid <= 0) continue;
        int32_t fam = 0, fidx = -1, fcnt = 0;
        NSArray<NSNumber *> *fskins = nil;
        NSString *fwhy = nil;
        if (!XYZAdvResolveFamilyIdentity(h, rid, &fam, &fidx, &fcnt, &fskins, &fwhy)) continue;
        if (fam != baseId) continue;
        famMatches++;
        if (XYZAdvSkinOwned(h)) famOwned = YES;
    }
    if (famMatches == 0) { if (error) *error = XYZAdvError(@"皮肤星级所属家族无效，未写入"); return NO; }
    if (famMatches > 1) { if (error) *error = XYZAdvError(@"皮肤星级所属家族不唯一，未写入"); return NO; }
    if (!famOwned) { if (error) *error = XYZAdvError(@"皮肤星级所属本体未确认拥有，未写入"); return NO; }
    // Policy (stars mode): for a base skin (skinId == baseId), ownership comes
    // from the owned RoleList base entry verified by _FPSStarBase above
    // (reference _FPSAppendRow 0x5a4a4-0x5a4d8); for a non-base skin, owned
    // comes only from its SkinList entry.
    if (!isBase) {
        void *skinRec = XYZAdvFindRoleByID(skinList, skinId, NULL);
        if (!skinRec || !XYZAdvSkinOwned(skinRec)) {
            if (error) *error = XYZAdvError(@"未拥有此皮肤，请先获取");
            return NO;
        }
    }
    // Fengye 0.14.2 _FPSStarIsolation (0x56a64): a skin star record must not
    // share its object pointer with any RoleList body entry.
    {
        void *lists[2] = { skinList, levelList };
        for (int li = 0; li < 2; li++) {
            void *L = lists[li];
            int32_t n = [XYZI2 listCount:L];
            for (int32_t i = 0; i < n && i < 4096; i++) {
                void *it = [XYZI2 listItem:L index:i];
                if (!it) continue;
                int32_t rid = 0;
                if (!XYZAdvReadFieldInt(it, @"RoleID", &rid) || rid != skinId) continue;
                for (int32_t j = 0; j < roleN; j++) {
                    void *rh = [XYZI2 listItem:roleList index:j];
                    if (rh && rh == it) {
                        if (error) *error = XYZAdvError(@"皮肤星级记录与角色本体共用对象，未调用升星；需进一步核对，未改角色品质或觉醒");
                        return NO;
                    }
                }
            }
        }
    }
    if (!isBase) {
        NSArray<NSNumber *> *ids = nil;
        if (!XYZAdvGetRoleSkinList(ui, uic, baseId, &ids) || ![ids containsObject:@(skinId)]) {
            if (error) *error = XYZAdvError(@"皮肤不属于该本体目录，拒绝升星");
            return NO;
        }
    }
    int32_t sid = skinId;
    void *gp[1] = { &sid };
    exc = NULL; iwhy = nil;
    void *curBox = XYZAdvInvokeExact(sm, smc, "getSkinLevel", @"System.Int32",
                                     @[@"System.Int32"], gp, &exc, &iwhy);
    int32_t cur = -1;
    if (iwhy || exc || !curBox || ![XYZI2 readIntFromObject:curBox value:&cur] || cur < 0 || cur > 25) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"读取当前皮肤星级失败（%@）", iwhy ?: @"?"]);
        return NO;
    }
    if (cur == level) { if (error) *error = XYZAdvError(@"已是该星级，未写入"); return NO; }
    NSMutableDictionary *bk = [NSMutableDictionary dictionary];
    bk[@"baseId"] = @(baseId); bk[@"skinId"] = @(skinId);
    bk[@"oldLevel"] = @(cur); bk[@"targetLevel"] = @(level); bk[@"ts"] = XYZAdvTimestamp();
    NSString *bkKey = [NSString stringWithFormat:@"skin-level-%d-%@", skinId, XYZAdvTimestamp()];
    NSString *bwhy = nil;
    if (!XYZAdvWriteBackupVerified(bkKey, bk, &bwhy)) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"写前备份失败（%@），已拒绝", bwhy ?: @"?"]);
        return NO;
    }
    if (!XYZAdvCheckWriteGate(&why)) { if (error) *error = XYZAdvError(why ?: @"写入门控失效"); return NO; }
    int32_t lvl = level;
    void *up[2] = { &sid, &lvl };
    exc = NULL; iwhy = nil;
    XYZTrace(@"skin level UpgradeSkin(%d,%d) old=%d backup=%@", skinId, level, cur, bkKey);
    XYZAdvInvokeExact(rm, rc, "UpgradeSkin", @"System.Void",
                      @[@"System.Int32", @"System.Int32"], up, &exc, &iwhy);
    NSString *upFail = nil;
    if (iwhy || exc) {
        upFail = iwhy ?: @"UpgradeSkin 异常";
    } else {
        exc = NULL; iwhy = nil;
        void *nb = XYZAdvInvokeExact(sm, smc, "getSkinLevel", @"System.Int32",
                                     @[@"System.Int32"], gp, &exc, &iwhy);
        int32_t now = -1;
        if (iwhy || exc || !nb || ![XYZI2 readIntFromObject:nb value:&now] || now != level) {
            upFail = [NSString stringWithFormat:@"UpgradeSkin 后回读不符（now=%d want=%d %@）", now, level, iwhy ?: @"?"];
        }
    }
    if (upFail) {
        // Attempt level restore.
        int32_t old = cur;
        void *rp[2] = { &sid, &old };
        void *e0 = NULL; NSString *w0 = nil;
        XYZAdvInvokeExact(rm, rc, "UpgradeSkin", @"System.Void",
                          @[@"System.Int32", @"System.Int32"], rp, &e0, &w0);
        void *e1 = NULL; NSString *w1 = nil;
        void *nb = XYZAdvInvokeExact(sm, smc, "getSkinLevel", @"System.Int32",
                                     @[@"System.Int32"], gp, &e1, &w1);
        int32_t now = -1;
        if (!w0 && !e0 && !w1 && !e1 && nb && [XYZI2 readIntFromObject:nb value:&now] && now == cur) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"UpgradeSkin 调用失败或回读不符（%@），已还原原星级", upFail]);
        } else {
            XYZAdvRoleDomainLocked = YES;
            if (error) *error = XYZAdvUnconfirmedErr(@"UpgradeSkin 调用异常且星级还原未确认；请重启核对");
        }
        return NO;
    }
    if (!XYZAdvCheckWriteGate(&why)) {
        int32_t old = cur;
        void *rp[2] = { &sid, &old };
        void *e0 = NULL; NSString *w0 = nil;
        XYZAdvInvokeExact(rm, rc, "UpgradeSkin", @"System.Void",
                          @[@"System.Int32", @"System.Int32"], rp, &e0, &w0);
        void *e1 = NULL; NSString *w1 = nil;
        void *nb = XYZAdvInvokeExact(sm, smc, "getSkinLevel", @"System.Int32",
                                     @[@"System.Int32"], gp, &e1, &w1);
        int32_t now = -1;
        BOOL restored = !w0 && !e0 && !w1 && !e1 && nb && [XYZI2 readIntFromObject:nb value:&now] && now == cur;
        if (restored) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"%@（已还原原星级）", why ?: @"写入门控失效"]);
        } else {
            XYZAdvRoleDomainLocked = YES;
            if (error) *error = XYZAdvUnconfirmedErr(why ?: @"门控失效，星级可能已改变，未确认");
        }
        return NO;
    }
    exc = NULL; iwhy = nil;
    void *levelList2 = XYZAdvInvokeExact(rm, rc, "get_SkinLevelList",
                                         @"System.Collections.Generic.List<HeroData>",
                                         @[], NULL, &exc, &iwhy);
    if (iwhy || exc || !levelList2) {
        int32_t old = cur;
        void *rp[2] = { &sid, &old };
        void *e0 = NULL; NSString *w0 = nil;
        XYZAdvInvokeExact(rm, rc, "UpgradeSkin", @"System.Void",
                          @[@"System.Int32", @"System.Int32"], rp, &e0, &w0);
        void *e1 = NULL; NSString *w1 = nil;
        void *nb = XYZAdvInvokeExact(sm, smc, "getSkinLevel", @"System.Int32",
                                     @[@"System.Int32"], gp, &e1, &w1);
        int32_t now = -1;
        BOOL restored = !w0 && !e0 && !w1 && !e1 && nb && [XYZI2 readIntFromObject:nb value:&now] && now == cur;
        if (restored) {
            if (error) *error = XYZAdvError(@"读取 SkinLevelList 失败，已还原原星级");
        } else {
            XYZAdvRoleDomainLocked = YES;
            if (error) *error = XYZAdvUnconfirmedErr(@"读取 SkinLevelList 失败且星级还原未确认");
        }
        return NO;
    }
    void *sp[1] = { levelList2 };
    exc = NULL; iwhy = nil;
    XYZTrace(@"skin level SaveSkLvList");
    XYZAdvInvokeExact(saveMgr, saveC, OXAdvMthC(@"save_skin_level_list"), @"System.Void",
                      @[@"System.Collections.Generic.List<HeroData>"], sp, &exc, &iwhy);
    if (iwhy || exc) {
        // Try to restore level and save again.
        int32_t old = cur;
        void *rp[2] = { &sid, &old };
        void *e0 = NULL; NSString *w0 = nil;
        XYZAdvInvokeExact(rm, rc, "UpgradeSkin", @"System.Void",
                          @[@"System.Int32", @"System.Int32"], rp, &e0, &w0);
        void *e1 = NULL; NSString *w1 = nil;
        void *ll = XYZAdvInvokeExact(rm, rc, "get_SkinLevelList",
                                     @"System.Collections.Generic.List<HeroData>",
                                     @[], NULL, &e1, &w1);
        void *e2 = NULL; NSString *w2 = nil;
        if (ll && !w1 && !e1) {
            void *lp2[1] = { ll };
            XYZAdvInvokeExact(saveMgr, saveC, OXAdvMthC(@"save_skin_level_list"), @"System.Void",
                              @[@"System.Collections.Generic.List<HeroData>"], lp2, &e2, &w2);
        }
        void *e3 = NULL; NSString *w3 = nil;
        void *nb = XYZAdvInvokeExact(sm, smc, "getSkinLevel", @"System.Int32",
                                     @[@"System.Int32"], gp, &e3, &w3);
        int32_t now = -1;
        BOOL restored = !w0 && !e0 && !w1 && !e1 && !w2 && !e2 && !w3 && !e3 && nb &&
                        [XYZI2 readIntFromObject:nb value:&now] && now == cur;
        if (restored) {
            if (error) *error = XYZAdvError(@"SaveSkLvList 异常，已还原原星级并重存");
        } else {
            XYZAdvRoleDomainLocked = YES;
            if (error) *error = XYZAdvUnconfirmedErr(@"SaveSkLvList 异常且还原/重存未确认；请重启核对星级");
        }
        return NO;
    }
    // Post-save verify level.
    exc = NULL; iwhy = nil;
    void *nb2 = XYZAdvInvokeExact(sm, smc, "getSkinLevel", @"System.Int32",
                                  @[@"System.Int32"], gp, &exc, &iwhy);
    int32_t now2 = -1;
    if (iwhy || exc || !nb2 || ![XYZI2 readIntFromObject:nb2 value:&now2] || now2 != level) {
        XYZAdvRoleDomainLocked = YES;
        if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"保存后星级回读异常（%d，期望 %d，%@）", now2, level, iwhy ?: @"?"]);
        return NO;
    }
    XYZTrace(@"skin level done skin=%d level=%d", skinId, level);
    XYZAdvFlushLocalPlayerPrefs("skin-level");
    return YES;
}

// Reference _FPSWearRestore 0x40268: restore curSkin to the pre-write raw
// bytes, re-check the memory snapshot and gate.
static BOOL XYZAdvWearRestoreMemory(void *rm, int32_t baseId, NSData *rawCur, int32_t oldCur,
                                    NSDictionary<NSString *, NSNumber *> *snap, NSString **why) {
    if (why) *why = nil;
    if (!XYZAdvCheckWriteGate(why)) return NO;
    void *listNow = XYZAdvRoleListOf(rm);
    void *baseNow = XYZAdvFindRoleByID(listNow, baseId, NULL);
    if (!baseNow) { if (why) *why = @"还原时找不到本体槽位"; return NO; }
    NSString *rwhy = nil;
    if (!XYZAdvRestoreRawField(baseNow, @"curSkin", rawCur, oldCur, &rwhy)) {
        if (why) *why = rwhy ?: @"curSkin 还原失败";
        return NO;
    }
    NSDictionary<NSString *, NSNumber *> *now = XYZAdvReadSkinBaseSnapshot(baseNow);
    if (!now || ![now isEqualToDictionary:snap]) {
        if (why) *why = @"还原后内存快照不一致";
        return NO;
    }
    return YES;
}

#pragma mark - Role archive wear (v40.0.97, reference _FPRoleArchiveWrite 0x43500 / _FPRAPLocate 0x49fa8)

typedef struct {
    NSUInteger f7Start;   // byte offset of field 7 token in raw UTF-8 data (full token incl. blanks)
    NSUInteger f7Len;
    int64_t oldSkin;
    NSUInteger semiCount;
    NSUInteger headerLen; // byte offset of first ';'
} XYZAdvArchiveHeader;

static BOOL XYZAdvArchiveParseHeaderBytes(const uint8_t *b, NSUInteger n, int32_t baseId,
                                          XYZAdvArchiveHeader *out, NSString **why) {
    if (why) *why = nil;
    if (!b || n == 0 || !out) { if (why) *why = @"归档原文为空"; return NO; }
    if (n > 0x200000u) { if (why) *why = [NSString stringWithFormat:@"归档原文过长（%lu）", (unsigned long)n]; return NO; }
    NSUInteger semiCount = 0, firstSemi = NSNotFound;
    for (NSUInteger i = 0; i < n; i++) {
        if (b[i] == 0) { if (why) *why = @"归档原文含 NUL"; return NO; }
        if (b[i] == ';') { semiCount++; if (firstSemi == NSNotFound) firstSemi = i; }
    }
    if (firstSemi == NSNotFound || firstSemi == 0) { if (why) *why = @"归档缺少 ';' 分节"; return NO; }
    if (semiCount < 5) {
        if (why) *why = [NSString stringWithFormat:@"归档分节数不足（;=%lu，参考要求≥5）", (unsigned long)semiCount];
        return NO;
    }
    int fieldIdx = 0;
    NSUInteger tokStart = 0;
    int64_t f0 = -1, f7 = -1;
    NSUInteger f7Start = 0, f7Len = 0;
    BOOL sawF7 = NO, f5True = NO;
    for (NSUInteger i = 0; i <= firstSemi; i++) {
        BOOL atSep = (i == firstSemi) || (b[i] == '_');
        if (!atSep) continue;
        NSUInteger s = tokStart, e = i;
        if (e <= s) { if (why) *why = [NSString stringWithFormat:@"归档头第 %d 个字段为空", fieldIdx]; return NO; }
        if (fieldIdx == 5 || fieldIdx == 6) {
            // Reference 0x4a0ec/0x4a1a0: raw length 1 must be '0'/'1'; otherwise
            // trim (0x09..0x0d + space) and require case-insensitive true/false.
            BOOL okBool = NO, isTrue = NO;
            if (e - s == 1 && (b[s] == '0' || b[s] == '1')) {
                okBool = YES; isTrue = (b[s] == '1');
            } else {
                NSUInteger ts = s, te = e;
                while (ts < te && (b[ts] == ' ' || (b[ts] >= 0x09 && b[ts] <= 0x0d))) ts++;
                while (te > ts && (b[te-1] == ' ' || (b[te-1] >= 0x09 && b[te-1] <= 0x0d))) te--;
                if (te - ts == 4) {
                    char c[4] = { (char)b[ts], (char)b[ts+1], (char)b[ts+2], (char)b[ts+3] };
                    for (int k = 0; k < 4; k++) if (c[k] >= 'A' && c[k] <= 'Z') c[k] = (char)(c[k] - 'A' + 'a');
                    if (c[0]=='t' && c[1]=='r' && c[2]=='u' && c[3]=='e') { okBool = YES; isTrue = YES; }
                } else if (te - ts == 5) {
                    char c[5] = { (char)b[ts], (char)b[ts+1], (char)b[ts+2], (char)b[ts+3], (char)b[ts+4] };
                    for (int k = 0; k < 5; k++) if (c[k] >= 'A' && c[k] <= 'Z') c[k] = (char)(c[k] - 'A' + 'a');
                    if (c[0]=='f' && c[1]=='a' && c[2]=='l' && c[3]=='s' && c[4]=='e') { okBool = YES; isTrue = NO; }
                }
            }
            if (!okBool) { if (why) *why = [NSString stringWithFormat:@"归档头第 %d 字段不是布尔", fieldIdx]; return NO; }
            if (fieldIdx == 5) f5True = isTrue;
        } else {
            NSUInteger ts = s, te = e;
            while (ts < te && (b[ts] == ' ' || (b[ts] >= 0x09 && b[ts] <= 0x0d))) ts++;
            while (te > ts && (b[te-1] == ' ' || (b[te-1] >= 0x09 && b[te-1] <= 0x0d))) te--;
            if (ts >= te) { if (why) *why = [NSString stringWithFormat:@"归档头第 %d 字段为空数字", fieldIdx]; return NO; }
            NSUInteger k = ts;
            BOOL neg = NO, anyDigit = NO;
            if (k < te && (b[k] == '+' || b[k] == '-')) { neg = (b[k] == '-'); k++; }
            int64_t v = 0;
            for (; k < te; k++) {
                if (b[k] < '0' || b[k] > '9') {
                    if (why) *why = [NSString stringWithFormat:@"归档头第 %d 字段不是十进制整数", fieldIdx];
                    return NO;
                }
                anyDigit = YES;
                int d = b[k] - '0';
                if (v > (INT64_MAX - d) / 10) {
                    if (why) *why = [NSString stringWithFormat:@"归档头第 %d 字段溢出", fieldIdx];
                    return NO;
                }
                v = v * 10 + d;
            }
            if (!anyDigit) { if (why) *why = [NSString stringWithFormat:@"归档头第 %d 字段为空数字", fieldIdx]; return NO; }
            if (neg) v = -v;
            if (v < INT32_MIN || v > INT32_MAX) {
                if (why) *why = [NSString stringWithFormat:@"归档头第 %d 字段超出 int32", fieldIdx];
                return NO;
            }
            if (fieldIdx == 0) f0 = v;
            if (fieldIdx == 7) { f7 = v; f7Start = s; f7Len = e - s; sawF7 = YES; }
        }
        fieldIdx++;
        tokStart = i + 1;
    }
    if (fieldIdx != 16) {
        if (why) *why = [NSString stringWithFormat:@"归档头不是严格 16 标量（实际 %d）", fieldIdx];
        return NO;
    }
    if (!f5True) { if (why) *why = @"归档头 isOwn(5) 不为真，拒绝写入"; return NO; }
    if (!sawF7 || f7 < 0) { if (why) *why = @"归档头第 7 字段（穿戴皮肤）无效"; return NO; }
    if (f0 < 1 || f0 != (int64_t)baseId) {
        if (why) *why = [NSString stringWithFormat:@"归档头 ID=%lld 与本体 %d 不一致", (long long)f0, baseId];
        return NO;
    }
    out->f7Start = f7Start; out->f7Len = f7Len; out->oldSkin = f7;
    out->semiCount = semiCount; out->headerLen = firstSemi;
    return YES;
}

static BOOL XYZAdvArchiveBuildPatched(NSString *raw, int32_t baseId, int32_t skinId,
                                      NSString **outPatched, BOOL *outAlready,
                                      int64_t *outOldSkin, NSString **why) {
    if (why) *why = nil;
    if (outPatched) *outPatched = nil;
    if (outAlready) *outAlready = NO;
    if (outOldSkin) *outOldSkin = -1;
    if (skinId <= 0) { if (why) *why = @"皮肤ID无效"; return NO; }
    NSData *rawD = [raw dataUsingEncoding:NSUTF8StringEncoding];
    if (!rawD.length) { if (why) *why = @"归档原文不是有效 UTF-8"; return NO; }
    XYZAdvArchiveHeader h;
    if (!XYZAdvArchiveParseHeaderBytes((const uint8_t *)rawD.bytes, rawD.length, baseId, &h, why)) return NO;
    if (outOldSkin) *outOldSkin = h.oldSkin;
    if (h.oldSkin == (int64_t)skinId) {
        if (outPatched) *outPatched = raw;
        if (outAlready) *outAlready = YES;
        return YES;
    }
    NSString *num = [NSString stringWithFormat:@"%d", skinId];
    NSData *numD = [num dataUsingEncoding:NSASCIIStringEncoding];
    if (!numD.length) { if (why) *why = @"皮肤ID转十进制失败"; return NO; }
    if (h.f7Start > rawD.length || h.f7Start + h.f7Len > rawD.length) { if (why) *why = @"归档字段区间越界"; return NO; }
    NSMutableData *p = [NSMutableData dataWithCapacity:rawD.length - h.f7Len + numD.length];
    [p appendBytes:(const uint8_t *)rawD.bytes length:h.f7Start];
    [p appendData:numD];
    [p appendBytes:(const uint8_t *)rawD.bytes + h.f7Start + h.f7Len
            length:rawD.length - h.f7Start - h.f7Len];
    NSString *patched = [[NSString alloc] initWithData:p encoding:NSUTF8StringEncoding];
    if (!patched) { if (why) *why = @"补丁归档 UTF-8 转换失败"; return NO; }
    NSData *patchedD = [patched dataUsingEncoding:NSUTF8StringEncoding];
    XYZAdvArchiveHeader h2;
    if (!XYZAdvArchiveParseHeaderBytes((const uint8_t *)patchedD.bytes, patchedD.length, baseId, &h2, why)) return NO;
    if (h2.oldSkin != (int64_t)skinId) { if (why) *why = @"补丁后字段7回读不符"; return NO; }
    if (h2.semiCount != h.semiCount) { if (why) *why = @"补丁后分节数变化"; return NO; }
    NSUInteger prefixLen = h.f7Start, suffixLen = rawD.length - (h.f7Start + h.f7Len);
    if (patchedD.length != prefixLen + numD.length + suffixLen ||
        memcmp(rawD.bytes, patchedD.bytes, prefixLen) != 0 ||
        memcmp((const uint8_t *)rawD.bytes + h.f7Start + h.f7Len,
               (const uint8_t *)patchedD.bytes + prefixLen + numD.length, suffixLen) != 0) {
        if (why) *why = @"补丁不是单区间修改";
        return NO;
    }
    if (outPatched) *outPatched = patched;
    return YES;
}

typedef struct {
    void *cppClass;       // ChannelPlayerPrefs
    void *sdmClass;       // SaveDataManager
    void *ssmClass;       // ServerSaveManager
    void *uiClass;        // UIGameManager (isTry guard)
    void *ppClass;        // UnityEngine.PlayerPrefs
    void *gameArchiveDic;
    void *sendDataCache;
    void *caches;
    void *roleMgr;        // UtralMgrUtil.get_RoleDatas -> RoleDataManager
    void *dataMgr;        // UtralMgrUtil.get_configs -> DataManager
    void *saveMgr;        // UtralMgrUtil.get_SaveDataMgr -> SaveDatas
    int64_t uid;
} XYZAdvArchiveCtx;

// Reference _FPMGetManager 0x32e98: static 0-arg getter on UtralMgrUtil whose
// declared/actual return class must match returnClassName.
static BOOL XYZAdvArchiveHolderGetter(void *holder, const char *getterName, const char *returnClassName,
                                      void **outObj, NSString **why) {
    if (outObj) *outObj = NULL;
    void *retClass = [XYZI2 classNamed:returnClassName];
    if (!holder || !retClass) {
        if (why) *why = [NSString stringWithFormat:@"MgrUtil/%s 类缺失", returnClassName];
        return NO;
    }
    NSString *rt = [XYZI2 returnTypeNameOfMethodNamed:getterName argc:0 onClass:holder];
    if (rt.length == 0 || ![rt containsString:[NSString stringWithUTF8String:returnClassName]] ||
        !XYZAdvMethodContract(holder, getterName, @[], rt, YES)) {
        if (why) *why = [NSString stringWithFormat:@"MgrUtil.%s -> %s 契约不符（ret=%@）",
                         getterName, returnClassName, rt ?: @"?"];
        return NO;
    }
    void *exc = NULL; NSString *iwhy = nil;
    void *obj = XYZAdvInvokeExact(NULL, holder, getterName, rt, @[], NULL, &exc, &iwhy);
    if (iwhy || exc || !obj || XYZAdvObjectClass(obj) != retClass) {
        if (why) *why = [NSString stringWithFormat:@"%s 调用失败或返回类不符（%@）", getterName, iwhy ?: @"?"];
        return NO;
    }
    if (outObj) *outObj = obj;
    return YES;
}

static BOOL XYZAdvArchiveReadUid(int64_t *outUid, NSString **why) {
    if (outUid) *outUid = 0;
    if (why) *why = nil;
    void *holder = OXAdvCls(@"utral_mgr_util");
    void *login = NULL;
    if (!XYZAdvArchiveHolderGetter(holder, "get_LoginUtil", "PlayerLoad", &login, why)) return NO;
    NSString *u1 = nil, *u2 = nil, *u3 = nil;
    void *save = [XYZI2 getObjectMember:login names:@[@"logResultSave"] used:&u1];
    void *user = save ? [XYZI2 getObjectMember:save names:@[@"User"] used:&u2] : NULL;
    void *uidObj = user ? [XYZI2 getObjectMember:user names:@[@"Uid"] used:&u3] : NULL;
    if (!save || !user || !uidObj) {
        if (why) *why = [NSString stringWithFormat:@"登录UID链不可读（logResultSave=%@ User=%@ Uid=%@）",
                         save ? @"ok" : @"nil", user ? @"ok" : @"nil", uidObj ? @"ok" : @"nil"];
        return NO;
    }
    int64_t uid = 0; BOOL got = NO;
    NSString *cn = [XYZI2 classNameOf:uidObj] ?: @"";
    if ([cn isEqualToString:@"String"]) {
        NSString *s = [XYZI2 stringFromIl2Cpp:uidObj];
        if (s.length > 0 && s.length <= 15) {
            BOOL digits = YES; int64_t v = 0;
            for (NSUInteger i = 0; i < s.length; i++) {
                unichar c = [s characterAtIndex:i];
                if (c < '0' || c > '9') { digits = NO; break; }
                v = v * 10 + (c - '0');
            }
            if (digits && v > 0) { uid = v; got = YES; }
        }
    } else {
        if ([XYZI2 readInt64FromObject:uidObj value:&uid] && uid > 0) got = YES;
        else {
            int32_t iv = 0;
            if ([XYZI2 readIntFromObject:uidObj value:&iv] && iv > 0) { uid = iv; got = YES; }
        }
    }
    if (!got || uid <= 0) {
        if (why) *why = [NSString stringWithFormat:@"登录 UID 无效或不可解码（class=%@）", cn];
        return NO;
    }
    NSString *us = [NSString stringWithFormat:@"%lld", (long long)uid];
    if (us.length == 0 || us.length > 15) { if (why) *why = @"登录 UID 十进制位数超过 15"; return NO; }
    if (outUid) *outUid = uid;
    return YES;
}

static BOOL XYZAdvArchiveContracts(XYZAdvArchiveCtx *ctx, NSString **why) {
    if (why) *why = nil;
    if (!XYZAdvMethodContract(ctx->cppClass, "GetString", @[@"System.String"], @"System.String", YES) ||
        !XYZAdvMethodContract(ctx->cppClass, "SetString", @[@"System.String", @"System.String"], @"System.Void", YES)) {
        if (why) *why = @"ChannelPlayerPrefs.GetString/SetString 静态契约不符";
        return NO;
    }
    if (!XYZAdvMethodContract(ctx->sdmClass, "GetGameArchiveDic", @[@"System.String", @"System.String"], @"System.String", YES) ||
        !XYZAdvMethodContract(ctx->sdmClass, "SetGameArchiveDic", @[@"System.String", @"System.String"], @"System.Void", YES)) {
        if (why) *why = @"SaveDataManager.GetGameArchiveDic/SetGameArchiveDic 静态契约不符";
        return NO;
    }
    if (!XYZAdvMethodContract(ctx->ppClass, "GetString", @[@"System.String"], @"System.String", YES) ||
        !XYZAdvMethodContract(ctx->ppClass, "Save", @[], @"System.Void", YES)) {
        if (why) *why = @"UnityEngine.PlayerPrefs.GetString/Save 静态契约不符";
        return NO;
    }
    return YES;
}

static BOOL XYZAdvArchiveOpen(XYZAdvArchiveCtx *out, int32_t baseId,
                              NSString **outLogicalKey, NSString **outRawKey, NSString **why) {
    if (outLogicalKey) *outLogicalKey = nil;
    if (outRawKey) *outRawKey = nil;
    if (why) *why = nil;
    if (!out) { if (why) *why = @"内部错误"; return NO; }
    memset(out, 0, sizeof(*out));
    out->cppClass = OXAdvCls(@"channel_prefs");
    out->sdmClass = OXAdvCls(@"save_data_mgr");
    out->ssmClass = OXAdvCls(@"server_save_mgr");
    out->uiClass = OXAdvCls(@"ui_game_mgr");
    out->ppClass = [XYZI2 classInImage:@"UnityEngine.CoreModule.dll" namespace:"UnityEngine" name:"PlayerPrefs"];
    if (!out->ppClass) out->ppClass = [XYZI2 classNamed:"PlayerPrefs"];
    if (!out->cppClass) { if (why) *why = @"ChannelPlayerPrefs 类缺失"; return NO; }
    if (!out->sdmClass) { if (why) *why = @"SaveDataManager 类缺失"; return NO; }
    if (!out->ssmClass) { if (why) *why = @"ServerMgr 类缺失"; return NO; }
    if (!out->uiClass) { if (why) *why = @"UIMgr 类缺失"; return NO; }
    if (!out->ppClass || ![[XYZI2 qualifiedClassNameOfClass:out->ppClass] containsString:@"PlayerPrefs"]) {
        if (why) *why = @"UnityEngine.PlayerPrefs 类缺失"; return NO;
    }
    void *saveDatasClass = OXAdvCls(@"save_datas");
    if (!saveDatasClass) { if (why) *why = @"SaveDatas 类缺失"; return NO; }
    NSString *sused = nil;
    void *rsObj = [XYZI2 staticMemberOfClass:saveDatasClass names:@[@"RoleSaving"] used:&sused];
    NSString *rsCls = rsObj ? ([XYZI2 classNameOf:rsObj] ?: @"") : @"";
    NSString *roleSaving = ([rsCls isEqualToString:@"String"] && rsObj) ? [XYZI2 stringFromIl2Cpp:rsObj] : nil;
    if (!rsObj || !roleSaving || ![roleSaving isEqualToString:@""]) {
        if (why) *why = [NSString stringWithFormat:@"SaveDatas.RoleSaving 静态常量不是已验证空串（class=%@）", rsCls ?: @"?"];
        return NO;
    }
    if (!XYZAdvArchiveContracts(out, why)) return NO;
    int64_t uid = 0;
    if (!XYZAdvArchiveReadUid(&uid, why)) return NO;
    out->uid = uid;
    void *holder = OXAdvCls(@"utral_mgr_util");
    if (!XYZAdvArchiveHolderGetter(holder, "get_RoleDatas", OXAdvClsC(@"role_mgr"), &out->roleMgr, why) ||
        !XYZAdvArchiveHolderGetter(holder, "get_configs", "DataManager", &out->dataMgr, why) ||
        !XYZAdvArchiveHolderGetter(holder, "get_SaveDataMgr", "SaveDatas", &out->saveMgr, why)) return NO;
    NSString *gused = nil, *sused2 = nil, *cused = nil;
    out->gameArchiveDic = [XYZI2 staticMemberOfClass:out->sdmClass names:@[@"gameArchiveDic"] used:&gused];
    out->sendDataCache = [XYZI2 staticMemberOfClass:out->ssmClass names:@[@"SendDataCache"] used:&sused2];
    out->caches = [XYZI2 staticMemberOfClass:out->cppClass names:@[@"caches"] used:&cused];
    if (!out->gameArchiveDic || !out->sendDataCache || !out->caches) {
        if (why) *why = [NSString stringWithFormat:@"归档静态字典缺失（gameArchiveDic=%p SendDataCache=%p caches=%p）",
                         out->gameArchiveDic, out->sendDataCache, out->caches];
        return NO;
    }
    NSString *logicalKey = [NSString stringWithFormat:@"%@%d", roleSaving, baseId];
    NSString *rawKey = [NSString stringWithFormat:@"%lld%@", (long long)uid, logicalKey];
    if (outLogicalKey) *outLogicalKey = logicalKey;
    if (outRawKey) *outRawKey = rawKey;
    return YES;
}

static BOOL XYZAdvArchiveStaticStringCall(void *cls, const char *meth,
                                          NSArray<NSString *> *args, NSString **outStr, NSString **why) {
    if (outStr) *outStr = nil;
    if (why) *why = nil;
    NSMutableArray<NSString *> *ptypes = [NSMutableArray array];
    void *params[2] = { NULL, NULL };
    for (NSUInteger i = 0; i < args.count && i < 2; i++) {
        [ptypes addObject:@"System.String"];
        void *s = [XYZI2 newString:args[i]];
        if (!s) { if (why) *why = @"参数字符串分配失败"; return NO; }
        params[i] = s;
    }
    void *exc = NULL; NSString *iwhy = nil;
    void *r = XYZAdvInvokeExact(NULL, cls, meth, @"System.String", ptypes, params, &exc, &iwhy);
    if (iwhy || exc || !r) {
        if (why) *why = [NSString stringWithFormat:@"%s 调用失败（%@）", meth, iwhy ?: (exc ? @"异常" : @"返回空")];
        return NO;
    }
    if (outStr) *outStr = [XYZI2 stringFromIl2Cpp:r] ?: @"";
    return YES;
}

static BOOL XYZAdvArchiveStaticVoidCall(void *cls, const char *meth,
                                        NSArray<NSString *> *args, NSString **why) {
    if (why) *why = nil;
    NSMutableArray<NSString *> *ptypes = [NSMutableArray array];
    void *params[2] = { NULL, NULL };
    for (NSUInteger i = 0; i < args.count && i < 2; i++) {
        [ptypes addObject:@"System.String"];
        void *s = [XYZI2 newString:args[i]];
        if (!s) { if (why) *why = @"参数字符串分配失败"; return NO; }
        params[i] = s;
    }
    void *exc = NULL; NSString *iwhy = nil;
    XYZAdvInvokeExact(NULL, cls, meth, @"System.Void", ptypes, params, &exc, &iwhy);
    if (iwhy || exc) {
        if (why) *why = [NSString stringWithFormat:@"%s 调用失败（%@）", meth, iwhy ?: @"异常"];
        return NO;
    }
    return YES;
}

static BOOL XYZAdvArchivePPSave(XYZAdvArchiveCtx *ctx, NSString **why) {
    void *exc = NULL; NSString *iwhy = nil;
    XYZAdvInvokeExact(NULL, ctx->ppClass, "Save", @"System.Void", @[], NULL, &exc, &iwhy);
    if (iwhy || exc) {
        if (why) *why = [NSString stringWithFormat:@"PlayerPrefs.Save 失败（%@）", iwhy ?: @"异常"];
        return NO;
    }
    return YES;
}

static BOOL XYZAdvDictContainsKey(void *dict, NSString *key, BOOL *out, NSString **why) {
    if (out) *out = NO;
    if (why) *why = nil;
    void *dc = XYZAdvObjectClass(dict);
    if (!dict || !dc || !XYZAdvMethodContract(dc, "ContainsKey", @[@"System.String"], @"System.Boolean", NO)) {
        if (why) *why = @"归档字典 ContainsKey(String)->Boolean 契约不符";
        return NO;
    }
    void *ks = [XYZI2 newString:key];
    if (!ks) { if (why) *why = @"键字符串分配失败"; return NO; }
    void *params[1] = { ks };
    void *exc = NULL; NSString *iwhy = nil;
    void *r = XYZAdvInvokeExact(dict, dc, "ContainsKey", @"System.Boolean", @[@"System.String"], params, &exc, &iwhy);
    int32_t b = 0;
    if (iwhy || exc || !r || ![XYZI2 readIntFromObject:r value:&b]) {
        if (why) *why = [NSString stringWithFormat:@"ContainsKey 调用失败（%@）", iwhy ?: @"?"];
        return NO;
    }
    if (out) *out = (b != 0);
    return YES;
}

static BOOL XYZAdvArchiveReadFlag(void *cls, NSString *name, int32_t expected, NSString **why) {
    if (!cls) { if (why) *why = [NSString stringWithFormat:@"护栏字段 %@ 的宿主类缺失", name]; return NO; }
    int32_t v = 0; NSString *used = nil;
    // Field-only typed read (Boolean or Int32; no getter fallback, no unsafe
    // staticMemberOfClass on possibly-struct static fields).
    BOOL ok = [XYZI2 readStaticTypedIntOfClass:cls field:name.UTF8String expectedType:@"Boolean" value:&v used:&used];
    if (!ok) ok = [XYZI2 readStaticTypedIntOfClass:cls field:name.UTF8String expectedType:@"Int32" value:&v used:&used];
    if (!ok) {
        if (why) *why = [NSString stringWithFormat:@"护栏字段 %@ 不可读或类型不是 Boolean/Int32，拒绝归档写入", name];
        return NO;
    }
    if (v != expected) {
        if (why) *why = [NSString stringWithFormat:@"归档护栏 %@=%d（要求 %d），拒绝写入", name, v, expected];
        return NO;
    }
    return YES;
}

static NSString *const kXYZAdvGuardMissingKey = @"归档缓存 gameArchiveDic 缺少目标键，拒绝归档写入";

static BOOL XYZAdvArchiveCheckFlags(XYZAdvArchiveCtx *ctx, NSString **why) {
    if (why) *why = nil;
    // Reference _RAGuards 0x46924: isStop on ChannelPlayerPrefs; canSave /
    // isDownArchive / isCache on SaveDataManager; isTry on UIGameManager.
    return XYZAdvArchiveReadFlag(ctx->cppClass, @"isStop", 0, why) &&
           XYZAdvArchiveReadFlag(ctx->sdmClass, @"canSave", 1, why) &&
           XYZAdvArchiveReadFlag(ctx->sdmClass, @"isDownArchive", 0, why) &&
           XYZAdvArchiveReadFlag(ctx->sdmClass, @"isCache", 1, why) &&
           XYZAdvArchiveReadFlag(ctx->uiClass, @"isTry", 0, why);
}

static BOOL XYZAdvArchiveCheckGuards(XYZAdvArchiveCtx *ctx, NSString *logicalKey, NSString **why) {
    if (why) *why = nil;
    if (!XYZAdvArchiveCheckFlags(ctx, why)) return NO;
    BOOL has = NO;
    if (!XYZAdvDictContainsKey(ctx->gameArchiveDic, logicalKey, &has, why)) return NO;
    if (!has) { if (why) *why = kXYZAdvGuardMissingKey; return NO; }
    if (!XYZAdvDictContainsKey(ctx->sendDataCache, logicalKey, &has, why)) return NO;
    if (has) { if (why) *why = @"SendDataCache 含待同步/待提交目标键，拒绝归档写入"; return NO; }
    if (!XYZAdvDictContainsKey(ctx->caches, logicalKey, &has, why)) return NO;
    if (has) { if (why) *why = @"ChannelPlayerPrefs 缓存 caches 含目标键，拒绝归档写入"; return NO; }
    return YES;
}

// v40.0.99 adaptive guard (only used when the reference guard's only failure
// is gameArchiveDic missing the logical key): flags must still match, and
// SendDataCache/caches must not contain any candidate key form.
static BOOL XYZAdvArchiveCheckAdaptiveGuards(XYZAdvArchiveCtx *ctx, NSArray<NSString *> *keys, NSString **why) {
    if (why) *why = nil;
    if (!XYZAdvArchiveCheckFlags(ctx, why)) return NO;
    for (NSString *k in keys) {
        BOOL has = NO;
        if (!XYZAdvDictContainsKey(ctx->sendDataCache, k, &has, why)) return NO;
        if (has) { if (why) *why = @"SendDataCache 含待同步/待提交目标键，拒绝归档写入"; return NO; }
        if (!XYZAdvDictContainsKey(ctx->caches, k, &has, why)) return NO;
        if (has) { if (why) *why = @"ChannelPlayerPrefs 缓存 caches 含目标键，拒绝归档写入"; return NO; }
    }
    return YES;
}

static NSArray<NSString *> *XYZAdvArchiveKeyForms(NSString *logicalKey, NSString *rawKey, NSString *apiKey) {
    NSMutableArray<NSString *> *a = [NSMutableArray array];
    if (logicalKey) [a addObject:logicalKey];
    if (rawKey && ![a containsObject:rawKey]) [a addObject:rawKey];
    if (apiKey && ![a containsObject:apiKey]) [a addObject:apiKey];
    return a;
}

// Reference _RASet 0x4706c re-runs _RAGuards before every setter, and
// _FPRoleArchiveWrite re-runs _RAGuards/_RAStable before PlayerPrefs.Save
// (0x44168-0x44194). Re-apply the same guard predicate here.
static BOOL XYZAdvArchiveRecheckGuards(XYZAdvArchiveCtx *ctx, BOOL adaptive, NSString *logicalKey,
                                       NSString *rawKey, NSString *apiKey, NSString **why) {
    if (why) *why = nil;
    if (adaptive) {
        if (!XYZAdvArchiveCheckAdaptiveGuards(ctx, XYZAdvArchiveKeyForms(logicalKey, rawKey, apiKey), why)) return NO;
        BOOL inGad = NO;
        if (!XYZAdvDictContainsKey(ctx->gameArchiveDic, apiKey, &inGad, why)) return NO;
        if (!inGad) { if (why) *why = @"候选键已不在 gameArchiveDic"; return NO; }
        return YES;
    }
    return XYZAdvArchiveCheckGuards(ctx, logicalKey, why);
}

static BOOL XYZAdvArchiveReadLayers(XYZAdvArchiveCtx *ctx, NSString *logicalKey, NSString *rawKey,
                                    NSString **outRaw1, NSString **outRaw2, NSString **outRawPrefs,
                                    NSString **why) {
    if (outRaw1) *outRaw1 = nil;
    if (outRaw2) *outRaw2 = nil;
    if (outRawPrefs) *outRawPrefs = nil;
    NSString *a = nil, *b = nil, *p = nil, *w = nil;
    if (!XYZAdvArchiveStaticStringCall(ctx->cppClass, "GetString", @[logicalKey], &a, &w)) {
        if (why) *why = [NSString stringWithFormat:@"ChannelPlayerPrefs.GetString 失败：%@", w ?: @"?"];
        return NO;
    }
    if (!XYZAdvArchiveStaticStringCall(ctx->sdmClass, "GetGameArchiveDic", @[logicalKey, @""], &b, &w)) {
        if (why) *why = [NSString stringWithFormat:@"GetGameArchiveDic 失败：%@", w ?: @"?"];
        return NO;
    }
    if (!XYZAdvArchiveStaticStringCall(ctx->ppClass, "GetString", @[rawKey], &p, &w)) {
        if (why) *why = [NSString stringWithFormat:@"PlayerPrefs.GetString 失败：%@", w ?: @"?"];
        return NO;
    }
    if (outRaw1) *outRaw1 = a;
    if (outRaw2) *outRaw2 = b;
    if (outRawPrefs) *outRawPrefs = p;
    return YES;
}

// Restore archive to raw1. Returns YES only when both layers read back raw1
// and PlayerPrefs.Save succeeded. Never overwrites a third value.
static BOOL XYZAdvArchiveRestore(XYZAdvArchiveCtx *ctx, NSString *logicalKey, NSString *rawKey,
                                 NSString *raw1, NSString *patched, NSString **why) {
    if (why) *why = nil;
    NSString *w = nil;
    if (!XYZAdvCheckWriteGate(why)) return NO;
    if (!XYZAdvArchiveStaticVoidCall(ctx->cppClass, "SetString", @[logicalKey, raw1], &w)) {
        if (why) *why = [NSString stringWithFormat:@"还原 ChannelPlayerPrefs.SetString 失败：%@", w ?: @"?"];
        return NO;
    }
    NSString *chk = nil;
    if (!XYZAdvArchiveStaticStringCall(ctx->cppClass, "GetString", @[logicalKey], &chk, &w) ||
        ![chk isEqualToString:raw1]) {
        if (why) *why = @"还原后 ChannelPlayerPrefs 回读不等于原文";
        return NO;
    }
    NSString *cache = nil;
    if (!XYZAdvArchiveStaticStringCall(ctx->sdmClass, "GetGameArchiveDic", @[logicalKey, @""], &cache, &w)) {
        if (why) *why = [NSString stringWithFormat:@"还原读取归档缓存失败：%@", w ?: @"?"];
        return NO;
    }
    if (![cache isEqualToString:raw1]) {
        if (![cache isEqualToString:patched]) {
            if (why) *why = @"还原时归档缓存出现第三值，不覆盖";
            return NO;
        }
        if (!XYZAdvCheckWriteGate(why)) return NO;
        if (!XYZAdvArchiveStaticVoidCall(ctx->sdmClass, "SetGameArchiveDic", @[logicalKey, raw1], &w)) {
            if (why) *why = [NSString stringWithFormat:@"还原 SetGameArchiveDic 失败：%@", w ?: @"?"];
            return NO;
        }
        cache = nil;
        if (!XYZAdvArchiveStaticStringCall(ctx->sdmClass, "GetGameArchiveDic", @[logicalKey, @""], &cache, &w) ||
            ![cache isEqualToString:raw1]) {
            if (why) *why = @"还原后归档缓存回读不等于原文";
            return NO;
        }
    }
    if (!XYZAdvCheckWriteGate(why)) return NO;
    if (!XYZAdvArchivePPSave(ctx, &w)) {
        if (why) *why = w ?: @"还原 PlayerPrefs.Save 失败";
        return NO;
    }
    NSString *c2 = nil, *s2 = nil, *p2 = nil;
    if (!XYZAdvArchiveStaticStringCall(ctx->cppClass, "GetString", @[logicalKey], &c2, &w) ||
        ![c2 isEqualToString:raw1]) {
        if (why) *why = @"还原保存后 ChannelPlayerPrefs 回读不符";
        return NO;
    }
    if (!XYZAdvArchiveStaticStringCall(ctx->sdmClass, "GetGameArchiveDic", @[logicalKey, @""], &s2, &w) ||
        ![s2 isEqualToString:raw1]) {
        if (why) *why = @"还原保存后归档缓存回读不符";
        return NO;
    }
    if (!XYZAdvArchiveStaticStringCall(ctx->ppClass, "GetString", @[rawKey], &p2, &w) || p2.length == 0) {
        if (why) *why = @"还原后原始 PlayerPrefs 层不可读";
        return NO;
    }
    return YES;
}

// v40.0.99 adaptive candidate check: the raw archive must be a valid 16-token
// header for this same baseId before we accept its key.
static BOOL XYZAdvArchiveRawMatchesBase(NSString *raw, int32_t baseId) {
    if (raw.length == 0) return NO;
    NSData *d = [raw dataUsingEncoding:NSUTF8StringEncoding];
    if (!d.length) return NO;
    XYZAdvArchiveHeader h;
    return XYZAdvArchiveParseHeaderBytes((const uint8_t *)d.bytes, d.length, baseId, &h, NULL);
}

+ (BOOL)wearSkin:(int)skinId baseId:(int)baseId error:(NSError **)error {
    if (error) *error = nil;
    if (!_ox_inline_adv_ok(0xA2F84B09u)) {
        if (error) *error = XYZAdvError(OXS_E_AUTH_FAIL());
        return NO;
    }
    if (XYZAdvRoleDomainLocked) {
        XYZTrace(@"skin wear fail: role/skin domain locked");
        if (error) *error = XYZAdvUnconfirmedErr(@"角色/皮肤数据域已锁定，请重启游戏后核对");
        return NO;
    }
    if (baseId <= 0 || skinId <= 0 || skinId == baseId) {
        XYZTrace(@"skin wear fail: bad ids %d/%d", skinId, baseId);
        NSString *m = baseId <= 0 ? @"皮肤所属本体未知，拒绝猜测或修改"
                    : skinId <= 0 ? @"皮肤ID无效"
                    : @"禁止修改本体；此入口不删除角色";
        if (error) *error = XYZAdvError(m);
        return NO;
    }
    NSString *why = nil;
    if (!XYZAdvCheckWriteGate(&why)) {
        XYZTrace(@"skin wear fail: gate (%@)", why ?: @"?");
        if (error) *error = XYZAdvError(why ?: @"写入门控未通过");
        return NO;
    }
    if (![self ready]) { XYZTrace(@"skin wear fail: not ready"); if (error) *error = XYZAdvError(@"游戏运行时尚未就绪"); return NO; }
    if (XYZAdvIsSkinPending(skinId)) {
        XYZTrace(@"skin wear fail: pending skin=%d", skinId);
        if (error) *error = XYZAdvError(@"此皮肤上次获取结果尚未确认，已阻断强制上阵；请重启游戏核对");
        return NO;
    }
    void *rm = XYZAdvRoleManagerRef();
    void *rc = XYZAdvObjectClass(rm);
    void *ui = XYZAdvUIMgr();
    void *uic = XYZAdvObjectClass(ui);
    if (!rm || !ui || !rc || !uic) { XYZTrace(@"skin wear fail: managers missing"); if (error) *error = XYZAdvError(@"管理器缺失"); return NO; }
    if (!XYZAdvMethodContract(rc, "get_RoleList", @[], @"System.Collections.Generic.List<HeroData>", NO) ||
        !XYZAdvMethodContract(rc, "get_SkinList", @[], @"System.Collections.Generic.List<HeroData>", NO) ||
        !XYZAdvMethodContract(uic, "GetRoleSkinList", @[@"System.Int32"], @"System.Collections.Generic.List<System.Int32>", NO)) {
        XYZTrace(@"skin wear fail: contracts");
        if (error) *error = XYZAdvError(@"皮肤上阵接口契约不符");
        return NO;
    }
    void *exc = NULL;
    void *roleList = XYZAdvRoleListOf(rm);
    if (exc || !roleList) { XYZTrace(@"skin wear fail: roleList missing"); if (error) *error = XYZAdvError(@"读取 RoleList 失败"); return NO; }
    // Reference _RAMapping/_RAExpected: baseId is the resolved family id
    // (HeroData.skins[0]); locate the unique owned RoleList entry whose
    // skins[0]==baseId and whose skins[] contains skinId. Its actual RoleID is
    // used only for runtime memory writes; archive keys use baseId.
    void *base = NULL; int32_t roleId = 0; int32_t roleSkinIdx = -1, roleSkinCnt = 0;
    NSString *fwhy = nil;
    if (!XYZAdvFindRoleByFamilyAndSkin(roleList, baseId, skinId, &base, &roleId,
                                       &roleSkinIdx, &roleSkinCnt, &fwhy) ||
        !XYZAdvSkinOwned(base)) {
        XYZTrace(@"skin wear fail: base=%d skin=%d role resolve (%@)", baseId, skinId, fwhy ?: @"未拥有");
        if (error) *error = XYZAdvError(@"目标皮肤的本体未确认已拥有，拒绝获取、撤销或升星");
        return NO;
    }
    XYZTrace(@"skin wear resolve base=%d role=%d skin=%d skinIdx=%d skinCnt=%d",
             baseId, roleId, skinId, roleSkinIdx, roleSkinCnt);
    NSArray<NSNumber *> *ids = nil;
    if (!XYZAdvGetRoleSkinList(ui, uic, baseId, &ids) || ![ids containsObject:@(skinId)]) {
        XYZTrace(@"skin wear fail: skin=%d not in base=%d catalog", skinId, baseId);
        if (error) *error = XYZAdvError(@"皮肤不属于该本体目录，拒绝上阵");
        return NO;
    }
    NSString *iwhy = nil;
    void *skinList = XYZAdvInvokeExact(rm, rc, "get_SkinList",
                                       @"System.Collections.Generic.List<HeroData>",
                                       @[], NULL, &exc, &iwhy);
    if (iwhy || exc || !skinList) {
        XYZTrace(@"skin wear fail: get_SkinList %@", iwhy ?: @"?");
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"读取 SkinList 失败（%@）", iwhy ?: @"?"]);
        return NO;
    }
    void *rec = XYZAdvFindRoleByID(skinList, skinId, NULL);
    // Reference row owned (for a non-base skin) comes only from the SkinList
    // entry whose RoleID == skinId (0x41780-0x417a8 / 0x4181c-0x41830). A
    // RoleList entry with RoleID == skinId is the owned base slot itself (e.g.
    // slot 5165 of family 5004) and must not be mistaken for "the skin is
    // owned"; the v40.0.101 roleRecOwned check wrongly rejected that slot.
    BOOL recOwned = rec ? XYZAdvSkinOwned(rec) : NO;
    if (recOwned) {
        XYZTrace(@"skin wear fail: skin=%d owned in SkinList (rec=%p)", skinId, rec);
        if (error) *error = XYZAdvError(@"强制上阵仅用于未拥有皮肤；已拥有皮肤请使用游戏原生换装");
        return NO;
    }
    if (!rec) XYZTrace(@"skin wear: skin=%d has no SkinList record, treated as unowned", skinId);
    NSDictionary<NSString *, NSNumber *> *snap = XYZAdvReadSkinBaseSnapshot(base);
    if (!snap) {
        XYZTrace(@"skin wear fail: base=%d snapshot unreadable", baseId);
        if (error) *error = XYZAdvError(@"本体保护字段不可读，拒绝上阵");
        return NO;
    }
    int32_t curSkin = snap[@"curSkin"].intValue;
    NSData *rawCur = [XYZI2 rawBytesOfMember:base name:@"curSkin"];
    if (!rawCur || rawCur.length == 0) {
        XYZTrace(@"skin wear fail: base=%d curSkin raw backup failed", baseId);
        if (error) *error = XYZAdvError(@"curSkin 原始字节备份失败");
        return NO;
    }

    // Reference _RAOpen / _RARawRead / _FPRAPLocate / _RAPatched.
    XYZAdvArchiveCtx ctx;
    NSString *logicalKey = nil, *rawKey = nil, *awhy = nil;
    if (!XYZAdvArchiveOpen(&ctx, baseId, &logicalKey, &rawKey, &awhy)) {
        XYZTrace(@"skin wear fail: archive open (%@)", awhy ?: @"?");
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"归档上下文不可用（%@），未写入", awhy ?: @"?"]);
        return NO;
    }
    NSString *apiKey = logicalKey;
    NSString *logicalRawKey = rawKey;
    BOOL strictGuard = XYZAdvArchiveCheckGuards(&ctx, logicalKey, &awhy);
    NSString *guardWhy = awhy;
    BOOL adaptEligible = !strictGuard && [guardWhy isEqualToString:kXYZAdvGuardMissingKey];
    NSString *raw1 = nil, *raw2 = nil, *rawPrefs = nil, *rw = nil;
    BOOL readOK = NO;
    if (strictGuard || adaptEligible) {
        readOK = XYZAdvArchiveReadLayers(&ctx, logicalKey, rawKey, &raw1, &raw2, &rawPrefs, &rw);
    }
    if (strictGuard && !readOK) {
        XYZTrace(@"skin wear fail: archive read (%@)", rw ?: @"?");
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"归档读取失败（%@），未写入", rw ?: @"?"]);
        return NO;
    }
    BOOL adaptive = NO;
    if (!strictGuard) {
        if (adaptEligible) {
            // Reference _RAGuards 0x46cb8-0x46cd8 requires
            // ContainsKey(gameArchiveDic, key) before ANY setter (_RASet
            // re-runs _RAGuards). Therefore the adaptive path may only pick a
            // key that is itself present in gameArchiveDic (and whose
            // ChannelPlayerPrefs + GetGameArchiveDic layers agree, and whose
            // header token0 matches this baseId). It never accepts the logical
            // key when gameArchiveDic lacks it.
            NSMutableArray<NSString *> *cands = [NSMutableArray array];
            NSMutableArray<NSString *> *subCands = [NSMutableArray array];
            NSString *kErr = nil;
            NSArray<NSString *> *dk = ctx.gameArchiveDic ? [XYZI2 stringKeysOfDictionary:ctx.gameArchiveDic limit:128 error:&kErr] : @[];
            NSString *lk = logicalKey ?: @"";
            for (NSString *k in dk) {
                if (!k.length || [k isEqualToString:logicalKey] ||
                    [cands containsObject:k] || [subCands containsObject:k]) continue;
                if ([k isEqualToString:rawKey] || [k hasSuffix:lk]) [cands addObject:k];
                else if (lk.length && [k rangeOfString:lk].location != NSNotFound) [subCands addObject:k];
            }
            // Keep probing limited to key forms that name the target base
            // (rawKey / suffix / substring matches) to avoid calling
            // GetGameArchiveDic on unrelated keys (possible lazy side effects).
            [cands addObjectsFromArray:subCands];
            BOOL layersOK = NO;
            for (NSString *cand in cands) {
                BOOL inG = NO;
                if (!XYZAdvDictContainsKey(ctx.gameArchiveDic, cand, &inG, NULL) || !inG) continue;
                NSString *a = nil, *b = nil, *w = nil;
                if (!XYZAdvArchiveStaticStringCall(ctx.cppClass, "GetString", @[cand], &a, &w)) continue;
                if (!XYZAdvArchiveStaticStringCall(ctx.sdmClass, "GetGameArchiveDic", @[cand, @""], &b, &w)) continue;
                if (a.length == 0 || b.length == 0 || ![a isEqualToString:b]) continue;
                if (!XYZAdvArchiveRawMatchesBase(a, baseId)) continue;
                apiKey = cand; raw1 = a; raw2 = b; layersOK = YES; break;
            }
            XYZTrace(@"skin wear archive probe base=%d dictN=%lu keyErr=%@ keys=[%@] cands=[%@] hit=%@",
                     baseId, (unsigned long)dk.count, kErr ?: @"-",
                     [dk componentsJoinedByString:@","], [cands componentsJoinedByString:@","],
                     layersOK ? (apiKey ?: @"?") : @"none");
            if (layersOK) {
                if (![apiKey isEqualToString:logicalKey]) {
                    // Keep the persisted-layer key consistent with the chosen
                    // archive key: uid + apiKey.
                    rawKey = [NSString stringWithFormat:@"%lld%@", (long long)ctx.uid, apiKey ?: @""];
                    rawPrefs = nil;
                }
                if (rawPrefs.length == 0) {
                    NSString *pw = nil;
                    (void)XYZAdvArchiveStaticStringCall(ctx.ppClass, "GetString", @[rawKey], &rawPrefs, &pw);
                }
                NSArray<NSString *> *keyForms = XYZAdvArchiveKeyForms(logicalKey, rawKey, apiKey);
                BOOL inGad = NO;
                (void)XYZAdvDictContainsKey(ctx.gameArchiveDic, apiKey, &inGad, NULL);
                NSString *aw2 = nil;
                BOOL adaptGuard = inGad && XYZAdvArchiveCheckAdaptiveGuards(&ctx, keyForms, &aw2);
                if (adaptGuard && rawPrefs.length > 0) {
                    adaptive = YES;
                    XYZTrace(@"skin wear adaptive key base=%d apiKey=%@ logical=%@ raw=%@ inGad=%d layerLen=%lu",
                             baseId, apiKey, logicalKey, rawKey, inGad ? 1 : 0, (unsigned long)raw1.length);
                } else {
                    NSString *why2 = aw2 ?: (inGad ? @"写前原始PlayerPrefs层密文为空"
                                                    : @"候选键不在 gameArchiveDic");
                    NSString *ksErr = nil;
                    NSArray<NSString *> *ks2 = ctx.gameArchiveDic ? [XYZI2 stringKeysOfDictionary:ctx.gameArchiveDic limit:64 error:&ksErr] : @[];
                    XYZTrace(@"skin wear fail: archive adaptive guard (%@) rawPrefsLen=%lu apiKey=%@ keys=[%@] keysErr=%@",
                             why2, (unsigned long)rawPrefs.length, apiKey ?: @"?",
                             [ks2 componentsJoinedByString:@","], ksErr ?: @"-");
                    if (error) *error = XYZAdvError([NSString stringWithFormat:@"归档护栏未通过（%@），未写入", why2]);
                    return NO;
                }
            }
        }
        if (!adaptive) {
            int32_t gCount = ctx.gameArchiveDic ? [XYZI2 listCount:ctx.gameArchiveDic] : -1;
            NSString *gCls = ctx.gameArchiveDic ? ([XYZI2 qualifiedClassNameOfClass:XYZAdvObjectClass(ctx.gameArchiveDic)] ?: @"?") : @"nil";
            BOOL keyInGad = NO, keyInRaw = NO;
            (void)XYZAdvDictContainsKey(ctx.gameArchiveDic, logicalKey, &keyInGad, NULL);
            NSString *rk = [NSString stringWithFormat:@"%lld%@", (long long)ctx.uid, logicalKey ?: @""];
            (void)XYZAdvDictContainsKey(ctx.gameArchiveDic, rk, &keyInRaw, NULL);
            NSString *ksErr = nil;
            NSArray<NSString *> *kSamples = ctx.gameArchiveDic ? [XYZI2 stringKeysOfDictionary:ctx.gameArchiveDic limit:64 error:&ksErr] : @[];
            NSString *pa = nil, *pb = nil, *pc = nil, *pw = nil;
            (void)XYZAdvArchiveStaticStringCall(ctx.cppClass, "GetString", @[logicalKey], &pa, &pw);
            (void)XYZAdvArchiveStaticStringCall(ctx.sdmClass, "GetGameArchiveDic", @[logicalKey, @""], &pb, &pw);
            (void)XYZAdvArchiveStaticStringCall(ctx.ppClass, "GetString", @[rk], &pc, &pw);
            NSString *gClsFull = ctx.gameArchiveDic ? ([XYZI2 classNameOf:ctx.gameArchiveDic] ?: @"?") : @"nil";
            int32_t resolvedBase = 0;
            {
                int32_t sa = skinId;
                void *rp2[1] = { &sa };
                void *re2 = NULL; NSString *rw2 = nil;
                void *rbh = XYZAdvInvokeExact(rm, rc, "FindBaseHeroBySkinId", @"HeroData",
                                              @[@"System.Int32"], rp2, &re2, &rw2);
                int32_t rid = 0;
                if (!re2 && !rw2 && rbh && XYZAdvReadFieldInt(rbh, @"RoleID", &rid)) resolvedBase = rid;
            }
            XYZTrace(@"skin wear fail: archive guards (%@) skin=%d base=%d role=%d findBase=%d key=%@ rawKey=%@ uid=%lld dictCls=%@(%@) count=%d inDict(logical=%d raw=%d) keys=[%@] keysErr=%@ cppLen=%lu cacheLen=%lu rawLen=%lu",
                     guardWhy ?: @"?", skinId, baseId, roleId, resolvedBase, logicalKey ?: @"?", rk, (long long)ctx.uid, gCls, gClsFull, gCount, keyInGad ? 1 : 0, keyInRaw ? 1 : 0,
                     [kSamples componentsJoinedByString:@","], ksErr ?: @"-",
                     (unsigned long)pa.length, (unsigned long)pb.length, (unsigned long)pc.length);
            if (error) {
                if ([guardWhy isEqualToString:kXYZAdvGuardMissingKey]) {
                    *error = XYZAdvError([NSString stringWithFormat:@"归档护栏未通过：游戏归档缓存 gameArchiveDic 中没有该本体的角色存档键“%@”（参考示例同样会拒绝，未写入任何数据）。可能原因是该本体尚未由游戏生成/加载存档：可先在游戏内打开或使用该本体、或重新登录后再试（此项未由本版验证）。", logicalKey ?: @"?"]);
                } else {
                    *error = XYZAdvError([NSString stringWithFormat:@"归档护栏未通过（%@），未写入", guardWhy ?: @"?"]);
                }
            }
            return NO;
        }
    }
    if (raw1.length == 0 || raw2.length == 0 || ![raw1 isEqualToString:raw2]) {
        XYZTrace(@"skin wear fail: archive layers mismatch raw1Len=%lu raw2Len=%lu equal=%d",
                 (unsigned long)raw1.length, (unsigned long)raw2.length, [raw1 isEqualToString:raw2] ? 1 : 0);
        if (error) *error = XYZAdvError(@"Prefs与已有归档缓存原文必须非空且完全相等，未写入");
        return NO;
    }
    if (rawPrefs.length == 0) {
        XYZTrace(@"skin wear fail: raw PlayerPrefs empty");
        if (error) *error = XYZAdvError(@"写前原始PlayerPrefs层密文为空，持久层证据基线缺失；没有调用setter");
        return NO;
    }
    NSString *patched = nil; BOOL archiveAlready = NO; int64_t oldSkin = -1;
    if (!XYZAdvArchiveBuildPatched(raw1, baseId, skinId, &patched, &archiveAlready, &oldSkin, &awhy)) {
        XYZTrace(@"skin wear fail: archive parse/patch (%@)", awhy ?: @"?");
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"角色归档格式/补丁校验失败（%@），未写入", awhy ?: @"?"]);
        return NO;
    }
    XYZTrace(@"skin wear archive parsed base=%d oldSkin=%lld target=%d archiveAlready=%d len=%lu rawPrefsLen=%lu uid=%lld key=%@ adaptive=%d",
             baseId, (long long)oldSkin, skinId, archiveAlready ? 1 : 0,
             (unsigned long)raw1.length, (unsigned long)rawPrefs.length, (long long)ctx.uid, apiKey ?: @"?", adaptive ? 1 : 0);

    BOOL memoryAlready = (curSkin == skinId);
    if (memoryAlready && archiveAlready) {
        [[NSUserDefaults standardUserDefaults] synchronize];
        XYZAdvForcedWearRecord(baseId, skinId, roleId, ctx.uid, apiKey, rawKey, adaptive);
        XYZTrace(@"skin wear already target base=%d skin=%d", baseId, skinId);
        return YES;
    }

    NSString *ts = XYZAdvTimestamp();
    NSString *bkKey = [NSString stringWithFormat:@"skin-wear-%d-%@", baseId, ts];
    NSMutableDictionary *bk = [NSMutableDictionary dictionary];
    bk[@"baseId"] = @(baseId); bk[@"roleId"] = @(roleId); bk[@"skinId"] = @(skinId);
    bk[@"oldCurSkin"] = @(curSkin); bk[@"curSkinRawHex"] = XYZAdvDataHex(rawCur);
    bk[@"snapshot"] = snap; bk[@"uid"] = @(ctx.uid);
    bk[@"logicalKey"] = logicalKey ?: @""; bk[@"rawKey"] = rawKey ?: @"";
    bk[@"apiKey"] = apiKey ?: @""; bk[@"adaptive"] = @(adaptive ? 1 : 0);
    bk[@"archiveKey"] = apiKey ?: @"";
    bk[@"oldRaw"] = raw1 ?: @""; bk[@"patchedRaw"] = patched ?: @"";
    bk[@"oldSkin"] = @(oldSkin); bk[@"rawPrefs"] = rawPrefs ?: @"";
    bk[@"rawPrefsLen"] = @(rawPrefs.length); bk[@"ts"] = ts;
    NSString *bwhy = nil;
    if (!XYZAdvWriteBackupVerified(bkKey, bk, &bwhy)) {
        XYZTrace(@"skin wear fail: backup failed (%@)", bwhy ?: @"?");
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"写前备份失败（%@），已拒绝", bwhy ?: @"?"]);
        return NO;
    }
    if (!XYZAdvCheckWriteGate(&why)) {
        XYZTrace(@"skin wear fail: gate after backup (%@)", why ?: @"?");
        if (error) *error = XYZAdvError(why ?: @"写入门控失效");
        return NO;
    }
    // Re-open context after backup: uid/keys/singletons/dictionaries/raw layers stable.
    {
        XYZAdvArchiveCtx ctx2; NSString *lk2 = nil, *rk2 = nil, *w2 = nil;
        if (!XYZAdvArchiveOpen(&ctx2, baseId, &lk2, &rk2, &w2) ||
            memcmp(&ctx, &ctx2, sizeof(ctx)) != 0 ||
            ![lk2 isEqualToString:logicalKey] || ![rk2 isEqualToString:logicalRawKey]) {
            XYZTrace(@"skin wear fail: archive context changed after backup (%@)", w2 ?: @"?");
            if (error) *error = XYZAdvError(@"备份后写前状态或原文已变化；没有调用setter");
            return NO;
        }
        BOOL g2ok = adaptive
            ? XYZAdvArchiveCheckAdaptiveGuards(&ctx2, XYZAdvArchiveKeyForms(logicalKey, rawKey, apiKey), &w2)
            : XYZAdvArchiveCheckGuards(&ctx2, logicalKey, &w2);
        if (g2ok && adaptive && ![apiKey isEqualToString:logicalKey]) {
            BOOL inGad2 = NO;
            g2ok = XYZAdvDictContainsKey(ctx2.gameArchiveDic, apiKey, &inGad2, &w2) && inGad2;
            if (!g2ok && !w2) w2 = @"候选键已不在 gameArchiveDic";
        }
        if (!g2ok) {
            XYZTrace(@"skin wear fail: archive guards after backup (%@)", w2 ?: @"?");
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"备份后护栏已变化（%@）；没有调用setter", w2 ?: @"?"]);
            return NO;
        }
        NSString *r1b = nil, *r2b = nil, *rpb = nil;
        if (!XYZAdvArchiveReadLayers(&ctx2, apiKey, rawKey, &r1b, &r2b, &rpb, &w2) ||
            ![r1b isEqualToString:raw1] || ![r2b isEqualToString:raw2] || ![rpb isEqualToString:rawPrefs]) {
            XYZTrace(@"skin wear fail: archive layers changed after backup (%@)", w2 ?: @"?");
            if (error) *error = XYZAdvError(@"备份后写前状态或原文已变化；没有调用setter");
            return NO;
        }
    }

    // Extension (reference runtimeApplied=false): write runtime memory curSkin
    // first, without SaveRole. Failures restore memory only.
    BOOL didMemoryWrite = NO;
    if (!memoryAlready) {
        if (!XYZAdvCheckWriteGate(&why)) {
            XYZTrace(@"skin wear fail: gate before memory write (%@)", why ?: @"?");
            if (error) *error = XYZAdvError(why ?: @"写入门控失效");
            return NO;
        }
        BOOL rf = NO; NSString *wWhy = nil;
        if (!XYZAdvWriteFieldSafe(base, @"curSkin", skinId, &rf, &wWhy)) {
            XYZTrace(@"skin wear fail: write curSkin rf=%d (%@)", rf ? 1 : 0, wWhy ?: @"?");
            if (rf) {
                XYZAdvRoleDomainLocked = YES;
                if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"curSkin 写入失败且还原未确认：%@", wWhy ?: @"?"]);
            } else {
                if (error) *error = XYZAdvError([NSString stringWithFormat:@"curSkin 未写入：%@", wWhy ?: @"?"]);
            }
            return NO;
        }
        didMemoryWrite = YES;
        int32_t chk = 0;
        NSDictionary<NSString *, NSNumber *> *nowSnap = XYZAdvReadSkinBaseSnapshot(base);
        BOOL snapOK = nowSnap && XYZAdvReadFieldInt(base, @"curSkin", &chk) && chk == skinId;
        NSString *sWhy = nil;
        if (snapOK) {
            for (NSString *f in snap) {
                if ([f isEqualToString:@"curSkin"]) continue;
                if (!nowSnap[f] || nowSnap[f].intValue != snap[f].intValue) {
                    snapOK = NO; sWhy = [NSString stringWithFormat:@"保护字段 %@ 变化", f]; break;
                }
            }
        } else if (!sWhy) {
            sWhy = @"curSkin 即时回读不符";
        }
        if (!snapOK) {
            XYZTrace(@"skin wear fail: memory snapshot (%@)", sWhy ?: @"?");
            NSString *rwhy = nil;
            BOOL restored = XYZAdvWearRestoreMemory(rm, roleId, rawCur, curSkin, snap, &rwhy);
            if (restored) {
                if (error) *error = XYZAdvError([NSString stringWithFormat:@"内存写入校验失败（%@），已还原", sWhy ?: @"?"]);
            } else {
                XYZAdvRoleDomainLocked = YES;
                if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"内存写入校验失败且 curSkin 还原未确认（%@）", rwhy ?: @"?"]);
            }
            return NO;
        }
    }

    // Reference re-checks guards/stability before each setter; re-verify full
    // archive state after the memory layer write and before any archive setter.
    if (!archiveAlready) {
        NSString *rwhy = nil;
        XYZAdvArchiveCtx ctx3; NSString *lk3 = nil, *rk3 = nil, *w3 = nil;
        BOOL okRe = XYZAdvCheckWriteGate(&rwhy) &&
            XYZAdvArchiveOpen(&ctx3, baseId, &lk3, &rk3, &w3) &&
            memcmp(&ctx, &ctx3, sizeof(ctx)) == 0 &&
            [lk3 isEqualToString:logicalKey] && [rk3 isEqualToString:logicalRawKey] &&
            (adaptive
                ? XYZAdvArchiveCheckAdaptiveGuards(&ctx3, XYZAdvArchiveKeyForms(logicalKey, rawKey, apiKey), &w3)
                : XYZAdvArchiveCheckGuards(&ctx3, logicalKey, &w3));
        if (okRe && adaptive && ![apiKey isEqualToString:logicalKey]) {
            BOOL inGad3 = NO;
            okRe = XYZAdvDictContainsKey(ctx3.gameArchiveDic, apiKey, &inGad3, &w3) && inGad3;
            if (!okRe && !w3) w3 = @"候选键已不在 gameArchiveDic";
        }
        NSString *r1c = nil, *r2c = nil, *rpc = nil;
        if (okRe && (!XYZAdvArchiveReadLayers(&ctx3, apiKey, rawKey, &r1c, &r2c, &rpc, &w3) ||
                     ![r1c isEqualToString:raw1] || ![r2c isEqualToString:raw2] ||
                     ![rpc isEqualToString:rawPrefs])) okRe = NO;
        if (!okRe) {
            NSString *reason = rwhy ?: w3 ?: @"归档状态变化";
            XYZTrace(@"skin wear fail: archive recheck before setter (%@)", reason);
            BOOL memRestored = YES; NSString *mrWhy = nil;
            if (didMemoryWrite) memRestored = XYZAdvWearRestoreMemory(rm, roleId, rawCur, curSkin, snap, &mrWhy);
            if (memRestored) {
                if (error) *error = XYZAdvError([NSString stringWithFormat:@"内存写入后归档护栏/状态变化（%@），已还原内存，未调用归档 setter", reason]);
            } else {
                XYZAdvRoleDomainLocked = YES;
                if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"内存写入后归档护栏/状态变化（%@），且内存 curSkin 还原未确认（%@），请重启核对", reason, mrWhy ?: @"?"]);
            }
            return NO;
        }
    }

    NSString *failWhy = nil, *failW = nil;
    BOOL thirdConflict = NO;
    BOOL archiveAttempted = NO;

    if (!archiveAlready) {
        if (!XYZAdvCheckWriteGate(&why)) {
            failWhy = @"前台授权已失效；停止归档写入"; failW = why;
        } else {
            XYZTrace(@"skin wear archive SetString base=%d key=%@ old=%lld new=%d backup=%@",
                     baseId, apiKey, (long long)oldSkin, skinId, bkKey);
            archiveAttempted = YES;
            if (!XYZAdvArchiveStaticVoidCall(ctx.cppClass, "SetString", @[apiKey, patched], &failW)) {
                failWhy = [NSString stringWithFormat:@"ChannelPlayerPrefs.SetString 失败（%@）", failW ?: @"?"];
            } else {
                NSString *chk = nil;
                if (!XYZAdvArchiveStaticStringCall(ctx.cppClass, "GetString", @[apiKey], &chk, &failW) ||
                    ![chk isEqualToString:patched]) {
                    failWhy = @"Prefs写后解密回读不等于拟写值";
                } else {
                    NSString *cacheNow = nil;
                    if (!XYZAdvArchiveStaticStringCall(ctx.sdmClass, "GetGameArchiveDic", @[apiKey, @""], &cacheNow, &failW)) {
                        failWhy = [NSString stringWithFormat:@"读取归档缓存失败（%@）", failW ?: @"?"];
                    } else if (![cacheNow isEqualToString:raw1]) {
                        // Reference 0x4413c: only raw1 is acceptable before the
                        // second setter; ==patched or anything else is a third value.
                        thirdConflict = YES;
                        failWhy = @"第二setter前归档缓存出现第三值；禁止覆盖";
                    } else if (!XYZAdvCheckWriteGate(&why)) {
                        failWhy = @"前台授权已失效；停止归档写入"; failW = why;
                    } else if (!XYZAdvArchiveRecheckGuards(&ctx, adaptive, logicalKey, rawKey, apiKey, &failW)) {
                        failWhy = [NSString stringWithFormat:@"第二setter前护栏复核失败（%@）；未覆盖", failW ?: @"?"];
                    } else if (!XYZAdvArchiveStaticVoidCall(ctx.sdmClass, "SetGameArchiveDic", @[apiKey, patched], &failW)) {
                        failWhy = [NSString stringWithFormat:@"SetGameArchiveDic 失败（%@）", failW ?: @"?"];
                    } else {
                        cacheNow = nil;
                        if (!XYZAdvArchiveStaticStringCall(ctx.sdmClass, "GetGameArchiveDic", @[apiKey, @""], &cacheNow, &failW) ||
                            ![cacheNow isEqualToString:patched]) {
                            failWhy = @"归档缓存写后回读不等于补丁原文";
                        } else if (!XYZAdvCheckWriteGate(&why)) {
                            failWhy = @"前台授权已失效；未调用保存"; failW = why;
                        } else if (!XYZAdvArchiveRecheckGuards(&ctx, adaptive, logicalKey, rawKey, apiKey, &failW)) {
                            failWhy = [NSString stringWithFormat:@"保存前护栏复核失败（%@）；未调用保存", failW ?: @"?"];
                        } else if (!XYZAdvArchivePPSave(&ctx, &failW)) {
                            failWhy = [NSString stringWithFormat:@"PlayerPrefs.Save 失败（%@）", failW ?: @"?"];
                        } else {
                            NSString *c2 = nil, *s2 = nil, *p2 = nil, *p3 = nil;
                            if (!XYZAdvArchiveStaticStringCall(ctx.cppClass, "GetString", @[apiKey], &c2, &failW) ||
                                ![c2 isEqualToString:patched]) {
                                failWhy = @"保存后 ChannelPlayerPrefs 回读不符";
                            } else if (!XYZAdvArchiveStaticStringCall(ctx.sdmClass, "GetGameArchiveDic", @[apiKey, @""], &s2, &failW) ||
                                       ![s2 isEqualToString:patched]) {
                                failWhy = @"保存后归档缓存回读不符";
                            } else if (!XYZAdvArchiveStaticStringCall(ctx.ppClass, "GetString", @[rawKey], &p2, &failW) ||
                                       p2.length == 0) {
                                failWhy = @"保存后原始PlayerPrefs层不可读";
                            } else if ([p2 isEqualToString:rawPrefs]) {
                                failWhy = @"保存后原始PlayerPrefs层未变化（持久层未写入）";
                            } else if (!XYZAdvArchiveStaticStringCall(ctx.ppClass, "GetString", @[rawKey], &p3, &failW) ||
                                       ![p3 isEqualToString:p2]) {
                                failWhy = @"保存后原始PlayerPrefs层再次读取不稳定";
                            }
                        }
                    }
                }
            }
        }
    }
    if (!failWhy) {
        [[NSUserDefaults standardUserDefaults] synchronize];
        XYZAdvForcedWearRecord(baseId, skinId, roleId, ctx.uid, apiKey, rawKey, adaptive);
        XYZTrace(@"skin wear archive done base=%d skin=%d memWritten=%d archiveAlready=%d adaptive=%d key=%@",
                 baseId, skinId, didMemoryWrite ? 1 : 0, archiveAlready ? 1 : 0, adaptive ? 1 : 0, apiKey ?: @"?");
        return YES;
    }

    XYZTrace(@"skin wear fail: archive stage (%@)%@", failWhy ?: @"?",
             failW ? [NSString stringWithFormat:@" [%@]", failW] : @"");
    if (thirdConflict) {
        // Reference 0xa6ef5: never overwrite a third value; lock domain.
        XYZAdvRoleDomainLocked = YES;
        BOOL memRestored = YES; NSString *mrWhy = nil;
        if (didMemoryWrite) memRestored = XYZAdvWearRestoreMemory(rm, roleId, rawCur, curSkin, snap, &mrWhy);
        XYZTrace(@"skin wear fail: third-value lock memRestored=%d (%@)", memRestored ? 1 : 0, mrWhy ?: @"-");
        if (error) *error = XYZAdvUnconfirmedErr(memRestored
            ? @"第二setter前归档缓存出现第三值；未强行覆盖；已锁定角色/皮肤共享写域"
            : [NSString stringWithFormat:@"第二setter前归档缓存出现第三值；未覆盖；内存 curSkin 还原未确认（%@）；已锁定角色/皮肤数据域", mrWhy ?: @"?"]);
        return NO;
    }
    // Restore archive first (only if Setter1 was attempted), then memory.
    BOOL archRestored = YES; NSString *arWhy = nil;
    if (archiveAttempted) {
        archRestored = XYZAdvArchiveRestore(&ctx, apiKey, rawKey, raw1, patched, &arWhy);
    }
    BOOL memRestored = YES; NSString *mrWhy = nil;
    if (didMemoryWrite) memRestored = XYZAdvWearRestoreMemory(rm, roleId, rawCur, curSkin, snap, &mrWhy);
    XYZTrace(@"skin wear recover archiveRestored=%d (%@) memRestored=%d (%@)",
             archRestored ? 1 : 0, arWhy ?: @"-", memRestored ? 1 : 0, mrWhy ?: @"-");
    if (archRestored && memRestored) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"%@；已尝试还原归档与内存", failWhy ?: @"上阵失败"]);
    } else {
        XYZAdvRoleDomainLocked = YES;
        if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"%@；自动恢复未完成（归档:%@ 内存:%@），请保留备份并勿继续写入",
                                                 failWhy ?: @"上阵失败", arWhy ?: @"-", mrWhy ?: @"-"]);
    }
    return NO;
}
#pragma mark - 宇宙警备队 (v40.0.96, reference _PAApply guard 0x4ab80)

typedef NS_ENUM(NSInteger, XYZAdvAccountOp) {
    XYZAdvAccountOpGuard = 2,
};

// Reference _PARow 0x4a764: UtralMgrUtil.get_PlayDatas -> class must be
// exactly PlayerDataManager; field "Player" -> class must be exactly
// PlayerData. No loose fallback here (fail closed).
static BOOL XYZAdvAccountResolve(void **outMgr, void **outPd, BOOL allowInvoke, NSString **why) {
    if (outMgr) *outMgr = NULL;
    if (outPd) *outPd = NULL;
    if (why) *why = nil;
    void *holder = OXAdvCls(@"utral_mgr_util");
    if (!holder) { if (why) *why = @"MgrUtil 类缺失"; return NO; }
    // Reference _PARow 0x4a794 -> 0x32e98: static getter get_PlayDatas() on
    // UtralMgrUtil returns the PlayerDataManager singleton. Try the exact
    // static getter first; the backing static field is the proven fallback.
    void *mgr = NULL;
    NSString *rt = [XYZI2 returnTypeNameOfMethodNamed:"get_PlayDatas" argc:0 onClass:holder];
    if (allowInvoke && rt.length > 0 && ![rt hasPrefix:@"("]) {
        void *exc = NULL;
        NSString *iwhy = nil;
        void *v = XYZAdvInvokeExact(NULL, holder, "get_PlayDatas", rt, @[], NULL, &exc, &iwhy);
        if (!exc && !iwhy && v && [[XYZI2 classNameOf:v] isEqualToString:@"PlayerDataManager"]) {
            mgr = v;
        } else if (iwhy) {
            XYZTrace(@"account get_PlayDatas exact fallback: %@", iwhy);
        }
    }
    if (!mgr) {
        void *v = [XYZI2 staticMemberOfClass:holder names:@[@"<PlayDatas>k__BackingField"] used:NULL];
        if (v && [[XYZI2 classNameOf:v] isEqualToString:@"PlayerDataManager"]) mgr = v;
    }
    if (!mgr || ![[XYZI2 classNameOf:mgr] isEqualToString:@"PlayerDataManager"]) {
        if (why) *why = @"找不到 PlayerDataManager（get_PlayDatas）";
        return NO;
    }
    void *pd = [XYZI2 fieldObjectNamed:@"Player" on:mgr];
    if (!pd || ![[XYZI2 classNameOf:pd] isEqualToString:@"PlayerData"]) {
        if (why) *why = @"当前Player字段不是已验证的PlayerData类型";
        return NO;
    }
    if (outMgr) *outMgr = mgr;
    if (outPd) *outPd = pd;
    return YES;
}

// Reference _PARow snapshot dict: {name, level, vip, degreeLevel, degreeNumber}.
static NSDictionary<NSString *, id> *XYZAdvAccountSnapshot(void *pd, NSString **why) {
    if (why) *why = nil;
    if (!pd) { if (why) *why = @"PlayerData 为空"; return nil; }
    NSString *name = XYZAdvReadStringFieldTyped(pd, @"PlayerName");
    if (!name) { if (why) *why = @"PlayerName 字段不可读"; return nil; }
    NSArray<NSString *> *snapFields = @[@"Level", @"vipLevel", @"DegreeLevel", @"DegreeNumber"];
    NSArray<NSString *> *snapKeys = @[@"level", @"vip", @"degreeLevel", @"degreeNumber"];
    NSMutableDictionary<NSString *, id> *d = [NSMutableDictionary dictionary];
    d[@"name"] = name;
    for (NSUInteger i = 0; i < snapFields.count; i++) {
        int32_t v = 0;
        if (!XYZAdvReadFieldInt(pd, snapFields[i], &v)) {
            if (why) *why = [NSString stringWithFormat:@"%@ 字段不可读", snapFields[i]];
            return nil;
        }
        d[snapKeys[i]] = @(v);
    }
    return d;
}

static NSArray<NSString *> *XYZAdvAccountFields(XYZAdvAccountOp op) {
    (void)op;
    return @[@"DegreeLevel", @"DegreeNumber"];
}
static NSArray<NSString *> *XYZAdvAccountSnapKeys(XYZAdvAccountOp op) {
    (void)op;
    return @[@"degreeLevel", @"degreeNumber"];
}
static NSString *XYZAdvAccountOpName(XYZAdvAccountOp op) {
    (void)op;
    return @"guard";
}

// Reference _PASave 0x4caa4: invoke SavePlayerData() on PlayerDataManager
// (instance, 0 params, System.Void), any failure reason is fatal.
static BOOL XYZAdvAccountSave(void *mgr, NSString **why) {
    if (why) *why = nil;
    if (!mgr) { if (why) *why = @"PlayerDataManager 为空"; return NO; }
    void *pmc = XYZAdvObjectClass(mgr);
    if (!XYZAdvMethodContract(pmc, "SavePlayerData", @[], @"System.Void", NO)) {
        if (why) *why = @"PlayerDataManager.SavePlayerData/0 精确契约不符";
        return NO;
    }
    void *exc = NULL;
    NSString *iwhy = nil;
    XYZAdvInvokeExact(mgr, pmc, "SavePlayerData", @"System.Void", @[], NULL, &exc, &iwhy);
    if (iwhy || exc) {
        if (why) *why = [NSString stringWithFormat:@"SavePlayerData 失败：%@", iwhy ?: @"异常"];
        return NO;
    }
    XYZAdvFlushLocalPlayerPrefs("player-data");
    return YES;
}

// Reference recovery 0x4ae18-0x4b104: re-open manager/PlayerData, restore the
// backed-up fields, re-read all 5 snapshot fields, SavePlayerData again and
// verify the whole snapshot equals the pre-write snapshot.
static BOOL XYZAdvAccountRestore(XYZAdvAccountOp op, void *mgrS1, NSDictionary *S1,
                                 NSDictionary<NSString *, NSData *> *raws, NSString **why) {
    if (why) *why = nil;
    if (!XYZAdvCheckWriteGate(why)) return NO;
    void *mgrNow = NULL, *pdNow = NULL;
    NSString *rwhy = nil;
    if (!XYZAdvAccountResolve(&mgrNow, &pdNow, YES, &rwhy)) { if (why) *why = rwhy; return NO; }
    if (mgrNow != mgrS1) { if (why) *why = @"还原前 PlayerDataManager 已变化"; return NO; }
    NSArray<NSString *> *fields = XYZAdvAccountFields(op);
    NSArray<NSString *> *keys = XYZAdvAccountSnapKeys(op);
    for (NSUInteger i = 0; i < fields.count; i++) {
        if (!XYZAdvCheckWriteGate(why)) return NO;
        NSData *raw = raws[fields[i]];
        if (!raw.length) { if (why) *why = [NSString stringWithFormat:@"缺少 %@ 原始字节备份", fields[i]]; return NO; }
        int32_t oldVal = [S1[keys[i]] intValue];
        if (!XYZAdvRestoreRawField(pdNow, fields[i], raw, oldVal, why)) return NO;
    }
    NSDictionary *S2 = XYZAdvAccountSnapshot(pdNow, &rwhy);
    if (!S2 || ![S2 isEqualToDictionary:S1]) {
        if (why) *why = [NSString stringWithFormat:@"还原后快照不一致（%@）", rwhy ?: @"字段变化"];
        return NO;
    }
    if (!XYZAdvCheckWriteGate(why)) return NO;
    void *mgrA = NULL, *pdA = NULL;
    if (!XYZAdvAccountResolve(&mgrA, &pdA, YES, &rwhy) || mgrA != mgrS1 || pdA != pdNow) {
        if (why) *why = @"还原保存前玩家对象已变化";
        return NO;
    }
    if (!XYZAdvAccountSave(mgrA, why)) return NO;
    void *mgr3 = NULL, *pd3 = NULL;
    if (!XYZAdvAccountResolve(&mgr3, &pd3, YES, &rwhy) || mgr3 != mgrS1) {
        if (why) *why = @"还原保存后管理器不可确认";
        return NO;
    }
    NSDictionary *S3 = XYZAdvAccountSnapshot(pd3, &rwhy);
    if (!S3 || ![S3 isEqualToDictionary:S1]) {
        if (why) *why = @"还原保存后快照不一致";
        return NO;
    }
    return YES;
}

static NSError *XYZAdvAccountRecoveryError(NSString *baseMsg, BOOL recovered, NSString *recoverWhy) {
    if (recovered) {
        return XYZAdvError([NSString stringWithFormat:
            @"账号操作失败：%@；仅已备份账号字段已恢复并重新保存核验（改名标记、事件及共享逻辑副作用未核验）",
            baseMsg ?: @"?"]);
    }
    XYZAdvAccountDomainLocked = YES;
    return XYZAdvUnconfirmedErr([NSString stringWithFormat:
        @"账号操作失败：%@；自动恢复未完成（%@），请保留备份且勿继续写入（仅覆盖已备份字段，改名及其他副作用未知）",
        baseMsg ?: @"?", recoverWhy ?: @"?"]);
}

static BOOL XYZAdvAccountApply(XYZAdvAccountOp op, int32_t a, int32_t b,
                               BOOL *outAlreadyTarget, NSError **error) {
    if (outAlreadyTarget) *outAlreadyTarget = NO;
    if (error) *error = nil;
    if (XYZAdvAccountDomainLocked) {
        if (error) *error = XYZAdvUnconfirmedErr(@"账号/警备队数据域已锁定（上次写入结果未确认），请重启游戏后核对");
        return NO;
    }
    if (op == XYZAdvAccountOpGuard) {
        if (a < 1 || b < 0) {
            if (error) *error = XYZAdvError(@"警备队等级或贡献目标无效");
            return NO;
        }
    } else {
        if (error) *error = XYZAdvError(@"不支持的账号操作");
        return NO;
    }
    NSString *why = nil;
    if (!XYZAdvCheckWriteGate(&why)) { if (error) *error = XYZAdvError(why ?: @"写入门控未通过"); return NO; }
    if (![XYZI2 ready]) { if (error) *error = XYZAdvError(@"游戏运行时尚未就绪"); return NO; }

    void *mgr = NULL, *pd = NULL;
    if (!XYZAdvAccountResolve(&mgr, &pd, YES, &why)) {
        if (error) *error = XYZAdvError(why ?: @"玩家数据不可用");
        return NO;
    }
    NSDictionary *S1 = XYZAdvAccountSnapshot(pd, &why);
    if (!S1) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"玩家快照读取失败（%@）", why ?: @"?"]);
        return NO;
    }
    NSArray<NSString *> *fields = XYZAdvAccountFields(op);
    NSArray<NSString *> *keys = XYZAdvAccountSnapKeys(op);
    NSArray<NSNumber *> *values = (op == XYZAdvAccountOpGuard) ? @[@(a), @(b)] : @[@(a)];
    NSMutableDictionary *target = [S1 mutableCopy];
    for (NSUInteger i = 0; i < fields.count; i++) target[keys[i]] = values[i];
    if ([target isEqualToDictionary:S1]) {
        XYZTrace(@"account %@ already target; no write", XYZAdvAccountOpName(op));
        if (outAlreadyTarget) *outAlreadyTarget = YES;
        return YES;
    }

    NSMutableDictionary<NSString *, NSData *> *raws = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *rawHex = [NSMutableDictionary dictionary];
    for (NSString *f in fields) {
        NSData *raw = [XYZI2 rawBytesOfMember:pd name:f];
        if (!raw.length) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"字段 %@ 原始字节备份失败，未写入", f]);
            return NO;
        }
        raws[f] = raw;
        rawHex[f] = XYZAdvDataHex(raw);
    }
    NSString *ts = XYZAdvTimestamp();
    NSString *bkKey = [NSString stringWithFormat:@"account-%@-%@", XYZAdvAccountOpName(op), ts];
    NSDictionary *bk = @{@"op": XYZAdvAccountOpName(op), @"snapshot": S1, @"target": target,
                         @"rawHex": rawHex, @"ts": ts};
    NSString *bwhy = nil;
    if (!XYZAdvWriteBackupVerified(bkKey, bk, &bwhy)) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"写前备份失败（%@），已拒绝", bwhy ?: @"?"]);
        return NO;
    }

    // Reference 0x4bf94-0x4c05c: after backup, re-read full snapshot and
    // verify manager + PlayerData pointers unchanged before any write.
    if (!XYZAdvCheckWriteGate(&why)) {
        if (error) *error = XYZAdvError(@"写入前前台授权已失效");
        return NO;
    }
    void *mgrB = NULL, *pdB = NULL;
    if (!XYZAdvAccountResolve(&mgrB, &pdB, YES, &why) || mgrB != mgr || pdB != pd) {
        if (error) *error = XYZAdvError(@"备份期间玩家状态已变化；未写入");
        return NO;
    }
    NSDictionary *S2 = XYZAdvAccountSnapshot(pdB, &why);
    if (!S2 || ![S2 isEqualToDictionary:S1]) {
        if (error) *error = XYZAdvError(@"备份期间玩家状态已变化；未写入");
        return NO;
    }

    BOOL (^recoverAndFail)(NSString *) = ^BOOL(NSString *base) {
        NSString *rwhy = nil;
        BOOL rec = XYZAdvAccountRestore(op, mgr, S1, raws, &rwhy);
        if (error) *error = XYZAdvAccountRecoveryError(base, rec, rwhy);
        return NO;
    };

    XYZTrace(@"account %@ write begin key=%@", XYZAdvAccountOpName(op), bkKey);
    BOOL wroteAny = NO;
    for (NSUInteger i = 0; i < fields.count; i++) {
        if (!XYZAdvCheckWriteGate(&why)) {
            // Reference 0x4c05c -> 0x4c230: gate loss before any write does
            // not enter the restore/attempted path (attempted=0).
            if (!wroteAny) {
                if (error) *error = XYZAdvError(@"写入前前台授权已失效；停止账号写入");
                return NO;
            }
            return recoverAndFail(@"写入前前台授权已失效；停止账号写入");
        }
        BOOL rf = NO;
        NSString *wWhy = nil;
        wroteAny = YES;
        if (!XYZAdvWriteFieldSafe(pd, fields[i], values[i].intValue, &rf, &wWhy)) {
            return recoverAndFail([NSString stringWithFormat:@"写入 %@ 失败（%@）", fields[i], wWhy ?: @"?"]);
        }
    }
    NSDictionary *S3 = XYZAdvAccountSnapshot(pd, &why);
    if (!S3 || ![S3 isEqualToDictionary:target]) {
        return recoverAndFail([NSString stringWithFormat:@"写入后回读不一致（%@）", why ?: @"字段变化"]);
    }
    if (!XYZAdvCheckWriteGate(&why)) {
        return recoverAndFail(@"前台授权已失效；未调用保存");
    }
    void *mgrC = NULL, *pdC = NULL;
    if (!XYZAdvAccountResolve(&mgrC, &pdC, YES, &why) || mgrC != mgr || pdC != pd) {
        return recoverAndFail(@"保存前玩家对象已变化");
    }
    if (!XYZAdvAccountSave(mgr, &why)) {
        return recoverAndFail([NSString stringWithFormat:@"SavePlayerData 失败（%@）", why ?: @"?"]);
    }
    void *mgr4 = NULL, *pd4 = NULL;
    if (!XYZAdvAccountResolve(&mgr4, &pd4, YES, &why) || mgr4 != mgr) {
        return recoverAndFail(@"保存后 PlayerDataManager 身份变化");
    }
    NSDictionary *S4 = XYZAdvAccountSnapshot(pd4, &why);
    if (!S4 || ![S4 isEqualToDictionary:target]) {
        return recoverAndFail(@"保存后回读与目标不一致");
    }
    XYZTrace(@"account %@ done level=%d b=%d", XYZAdvAccountOpName(op), a, b);
    return YES;
}

+ (BOOL)setGuardLevel:(int)level contribution:(int)contribution
         alreadyTarget:(BOOL *)alreadyTarget error:(NSError **)error {
    return XYZAdvAccountApply(XYZAdvAccountOpGuard, (int32_t)level, (int32_t)contribution,
                              alreadyTarget, error);
}

#pragma mark - PVP direct (v40.0.90)

// PVP score feature permanently removed/disabled.
static const BOOL XYZAdvPVPDisabled = YES;

+ (BOOL)isPVPDisabled {
    return XYZAdvPVPDisabled;
}

+ (BOOL)pvpDirectWithChannel:(int)channel
                     myScore:(int)myScore
                  rivalScore:(int)rivalScore
                       error:(NSError **)error {
    (void)channel; (void)myScore; (void)rivalScore;
    if (error) *error = XYZAdvError(@"PVP 加分功能已暂时下架（保留选项，暂不可用）");
    return NO;
}

#pragma mark - v40.0.90 compact diagnostics (read-only)

static NSString *XYZAdvChainSignatures(void *klass, NSString *fragment, NSInteger limit) {
    if (!klass || fragment.length == 0 || limit <= 0) return @"-";
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    void *cur = klass;
    for (int depth = 0; depth < 12 && cur && (NSInteger)parts.count < limit; depth++) {
        NSArray<NSString *> *a = [XYZI2 signaturesOfMethodsOnClass:cur containing:fragment limit:limit total:NULL];
        for (NSString *s in a) {
            [parts addObject:[NSString stringWithFormat:@"d%d:%@", depth, s]];
            if ((NSInteger)parts.count >= limit) break;
        }
        cur = [XYZI2 classParent:cur];
    }
    return parts.count ? [parts componentsJoinedByString:@" ; "] : @"(none)";
}

// v40.0.94/100: reflection + field reads + read-only BCL/game getters
// (ContainsKey / GetString / GetGameArchiveDic) only; this function and the
// archive diagnostics perform no writes. Feature calls are diagnosed through
// ox_adv.log traces instead.
+ (NSString *)featureDiagnostics {
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"===== OX 新功能诊断 %@ (只读：仅调用只读 getter/ContainsKey，无任何写入) =====\n", kOXVersionString];
    XYZTrace(@"diag begin");

    // 1) stage
    @try {
        void *uiClass = OXAdvCls(@"ui_game_mgr");
        int32_t mode = -1;
        NSString *used = nil;
        BOOL modeOK = uiClass && [XYZI2 readStaticTypedIntOfClass:uiClass field:"tollgateMode"
                                                    expectedType:@"TOLLGATE_MODE" value:&mode used:&used];
        void *holder = OXAdvCls(@"utral_mgr_util");
        void *backing = holder ? [XYZI2 staticMemberOfClass:holder names:@[@"<PlayDatas>k__BackingField"] used:NULL] : NULL;
        void *pm = XYZAdvPlayerDataManagerRef();
        void *pd = pm ? [self playerDataFromManager:pm] : NULL;
        void *playerField = pm ? [XYZI2 fieldObjectNamed:@"Player" on:pm] : NULL;
        NSString *bCls = backing ? ([XYZI2 qualifiedClassNameOfClass:XYZAdvObjectClass(backing)] ?: @"?") : @"nil";
        NSString *pmCls = pm ? ([XYZI2 qualifiedClassNameOfClass:XYZAdvObjectClass(pm)] ?: @"?") : @"nil";
        NSString *pfCls = playerField ? ([XYZI2 classNameOf:playerField] ?: @"?") : @"nil";
        NSString *pdCls = pd ? ([XYZI2 classNameOf:pd] ?: @"?") : @"nil";
        [out appendFormat:@"stage2: holder=%d backing=%p(%@) pm=%p(%@) playerField=%p(%@) pd=%p(%@)\n",
         holder != NULL, backing, bCls, pm, pmCls, playerField, pfCls, pd, pdCls];
        NSArray<NSString *> *sceneNames = @[@"Scene", @"EliteScene", @"CrazyScene", @"MaxScene"];
        [out appendFormat:@"stage3: scenes=[%@]\n",
         pd ? [XYZI2 typedFieldValuesOfObject:pd fieldNames:sceneNames] : @"(no PlayerData)"];
        NSString *dn = (mode == 0) ? @"LevelStars" : (mode == 1 ? @"EliteLevelStars" : (mode == 2 ? @"CrazyLevelStars" : @"?"));
        void *mdict = pm ? [XYZI2 fieldObjectNamed:dn on:pm] : NULL;
        void *pddict = pd ? [XYZI2 fieldObjectNamed:dn on:pd] : NULL;
        [out appendFormat:@"stage: mode=%d(ok=%d) dict=%@ mgrDict=%p(%@) count=%d pdDict=%p(%@)\n",
         mode, modeOK ? 1 : 0, dn, mdict,
         mdict ? ([XYZI2 classNameOf:mdict] ?: @"?") : @"nil", mdict ? [XYZI2 listCount:mdict] : -1,
         pddict, pddict ? ([XYZI2 classNameOf:pddict] ?: @"?") : @"nil"];
        [out appendFormat:@"stage5: pmFields=[%@]\n", pm ? [XYZI2 fieldTypeSummaryOfObject:pm limit:40] : @"-"];
        [out appendFormat:@"stage6: pdFields=[%@]\n", pd ? [XYZI2 fieldTypeSummaryOfObject:pd limit:40] : @"-"];
    } @catch (__unused NSException *e) { [out appendString:@"stage: exception\n"]; }

    // 2) role (field roleList only; no game method invocation)
    @try {
        void *rm = XYZAdvRoleManagerRef();
        void *rmc = XYZAdvObjectClass(rm);
        void *list = XYZAdvRoleListOf(rm);
        int32_t n = [XYZI2 listCount:list];
        NSString *rmCls = rm ? ([XYZI2 classNameOf:rm] ?: @"?") : @"nil";
        [out appendFormat:@"role list(field): mgr=%p(%@) list=%p count=%d\n", rm, rmCls, list, n];
        if (rmc) {
            [out appendFormat:@"role contracts: get_RoleList=%@\n", XYZAdvContractBreakdown(rmc, "get_RoleList", @[], @"System.Collections.Generic.List<HeroData>", NO)];
            [out appendFormat:@"role contracts: CheckRoleOwnOrNot=%@\n", XYZAdvContractBreakdown(rmc, "CheckRoleOwnOrNot", @[@"HeroData"], @"System.Boolean", NO)];
            [out appendFormat:@"role contracts: FindRoleInRolelist=%@\n", XYZAdvContractBreakdown(rmc, "FindRoleInRolelist", @[@"System.Int32"], @"HeroData", NO)];
            [out appendFormat:@"role contracts: getRoleQualityData=%@\n", XYZAdvContractBreakdown(rmc, "getRoleQualityData", @[@"System.Int32"], @"RoleQuality", NO)];
            [out appendFormat:@"role overloads getRoleQualityData=[%@]\n",
             [XYZI2 signaturesOfMethodsNamed:"getRoleQualityData" onClassAndParents:rmc limit:6]];
            void *rqc = OXAdvCls(@"role_quality");
            [out appendFormat:@"role RoleQuality class=%p(%@) fields=[%@]\n",
             rqc, rqc ? ([XYZI2 qualifiedClassNameOfClass:rqc] ?: @"?") : @"nil",
             rqc ? [XYZI2 fieldTypeSummaryOfClass:rqc limit:24] : @"-"];
        }
        NSMutableArray<NSString *> *first = [NSMutableArray array];
        for (int32_t i = 0; i < n && i < 5; i++) {
            void *h = [XYZI2 listItem:list index:i];
            int32_t rid = 0, own = -1;
            BOOL rok = h && XYZAdvReadFieldInt(h, @"RoleID", &rid);
            BOOL ook = h && XYZAdvReadFieldInt(h, @"isOwn", &own);
            NSString *hc = h ? ([XYZI2 classNameOf:h] ?: @"?") : @"nil";
            [first addObject:[NSString stringWithFormat:@"#%d %p(%@) id=%@%d own=%@%d",
                              i, h, hc, rok ? @"" : @"?", rid, ook ? @"" : @"?", own]];
        }
        [out appendFormat:@"role first5: [%@]\n", [first componentsJoinedByString:@" | "]];
        void *hero = NULL;
        for (int32_t i = 0; i < n && i < 512; i++) {
            void *h = [XYZI2 listItem:list index:i];
            if (XYZAdvSkinOwned(h)) { hero = h; break; }
        }
        if (hero) {
            int32_t rid = 0;
            XYZAdvReadFieldInt(hero, @"RoleID", &rid);
            NSArray<NSString *> *f19 = XYZAdvRoleProtectedFields();
            NSString *rnType = [XYZI2 typeNameOfMemberNamed:@"RoleName" on:hero];
            NSString *rnVal = XYZAdvReadStringFieldTyped(hero, @"RoleName");
            NSString *lrType = [XYZI2 typeNameOfMemberNamed:@"LRoleName" on:hero];
            NSString *lrVal = XYZAdvReadStringFieldTyped(hero, @"LRoleName");
            [out appendFormat:@"role target: %p(%@) roleID=%d\n", hero, [XYZI2 classNameOf:hero] ?: @"?", rid];
            [out appendFormat:@"role fields(%@): %@\n", [XYZI2 classNameOf:hero],
             [XYZI2 typedFieldValuesOfObject:hero fieldNames:f19]];
            [out appendFormat:@"role names: RoleName(%@)=%@ LRoleName(%@)=%@\n",
             rnType ?: @"?", rnVal ?: @"<nil>", lrType ?: @"?", lrVal ?: @"<nil>"];
            void *degMgr = OXAdvMgr(@"degree", @"degree_mgr");
            void *saveMgr = OXAdvMgr(@"save", @"save_datas");
            [out appendFormat:@"role managers: DegreeMgr=%p SaveDatas=%p\n", degMgr, saveMgr];
        } else {
            [out appendString:@"role fields: no owned role\n"];
        }
        int32_t war = 0, guard = 0, light = 0;
        BOOL cok = XYZAdvAwakeConstants(&war, &guard, &light);
        void *awMgr = XYZAdvAwakeManager();
        BOOL aok = awMgr && XYZAdvAwakeContracts(XYZAdvObjectClass(awMgr), NULL);
        [out appendFormat:@"awake: mgr=%d contracts=%d routeWar=%d routeGuard=%d routeLight=%d\n",
         awMgr != NULL, aok ? 1 : 0, war, guard, light];
        int32_t texp = 0;
        NSString *dwhy = nil;
        BOOL dok = XYZAdvTrainingTargetExp(&texp, &dwhy);
        int32_t curLevel = -1;
        int32_t dexp = 0;
        if (hero && XYZAdvReadFieldInt(hero, @"DegreeExp", &dexp)) (void)XYZAdvDegreeLevelForExp(dexp, &curLevel, NULL);
        [out appendFormat:@"degree: targetOK=%d exp20=%d firstRoleDegreeExp=%d mappedLevel=%d why=%@\n",
         dok ? 1 : 0, texp, dexp, curLevel, dwhy ?: @"-"];
        (void)cok;
    } @catch (__unused NSException *e) { [out appendString:@"role: exception\n"]; }
    XYZTrace(@"diag role done");

    // 2b) account (宇宙警备队; reflection + field reads only)
    @try {
        void *pm = NULL, *pd = NULL;
        NSString *awy = nil;
        BOOL aok = XYZAdvAccountResolve(&pm, &pd, NO, &awy);
        void *pmc = pm ? XYZAdvObjectClass(pm) : NULL;
        void *pdc = pd ? XYZAdvObjectClass(pd) : NULL;
        NSString *saveC = pmc ? XYZAdvContractBreakdown(pmc, "SavePlayerData", @[], @"System.Void", NO) : @"-";
        void *holder = OXAdvCls(@"utral_mgr_util");
        NSString *getterC = holder ? XYZAdvContractBreakdown(holder, "get_PlayDatas", @[], @"PlayerDataManager", YES) : @"no-holder";
        NSString *vals = pd ? [XYZI2 typedFieldValuesOfObject:pd
                                                   fieldNames:@[@"PlayerName", @"Level", @"DegreeLevel", @"DegreeNumber"]] : @"-";
        NSString *pn = pd ? XYZAdvReadStringFieldTyped(pd, @"PlayerName") : nil;
        NSString *ftypes = pd ? [XYZI2 fieldTypeSummaryOfObject:pd limit:24] : @"-";
        NSData *rawL = pd ? [XYZI2 rawBytesOfMember:pd name:@"DegreeLevel"] : nil;
        NSData *rawN = pd ? [XYZI2 rawBytesOfMember:pd name:@"DegreeNumber"] : nil;
        [out appendFormat:@"account: ok=%d why=%@ pm=%p(%@) pd=%p(%@) get_PlayDatas=%@ SavePlayerData=%@\n",
         aok ? 1 : 0, awy ?: @"-", pm, pm ? ([XYZI2 classNameOf:pm] ?: @"?") : @"nil",
         pd, pd ? ([XYZI2 classNameOf:pd] ?: @"?") : @"nil", getterC, saveC];
        [out appendFormat:@"account fields=[%@] values=[%@] name=%@ rawLens(degL/degN)=%ld/%ld\n",
         ftypes, vals, pn ?: @"<nil>", (long)rawL.length, (long)rawN.length];
    } @catch (__unused NSException *e) { [out appendString:@"account: exception\n"]; }

    // 3) skin (reflection; only proven get_SkinList/get_SkinLevelList counts)
    @try {
        void *rm = XYZAdvRoleManagerRef();
        void *rc = XYZAdvObjectClass(rm);
        void *ui = XYZAdvUIMgr();
        void *uic = XYZAdvObjectClass(ui);
        void *sm = XYZAdvSkinMgr();
        void *smc = XYZAdvObjectClass(sm);
        void *save = XYZAdvSaveMgr();
        void *sc = XYZAdvObjectClass(save);
        BOOL b1 = XYZAdvMethodContract(rc, "get_RoleList", @[], @"System.Collections.Generic.List<HeroData>", NO);
        BOOL b2 = XYZAdvMethodContract(rc, "get_SkinList", @[], @"System.Collections.Generic.List<HeroData>", NO);
        BOOL b3 = XYZAdvMethodContract(rc, "get_SkinLevelList", @[], @"System.Collections.Generic.List<HeroData>", NO);
        BOOL b4 = XYZAdvMethodContract(rc, "BuySkin", @[@"System.Int32"], @"HeroData", NO);
        BOOL b5 = XYZAdvMethodContract(rc, "UpgradeSkin", @[@"System.Int32", @"System.Int32"], @"System.Void", NO);
        BOOL b6 = XYZAdvMethodContract(uic, "GetRoleSkinList", @[@"System.Int32"], @"System.Collections.Generic.List<System.Int32>", NO);
        BOOL b7 = XYZAdvMethodContract(smc, "getSkinLevel", @[@"System.Int32"], @"System.Int32", NO);
        BOOL b8 = XYZAdvMethodContract(sc, "SaveSkinList", @[@"System.Collections.Generic.List<HeroData>"], @"System.Void", NO);
        BOOL b9 = XYZAdvMethodContract(sc, OXAdvMthC(@"save_skin_level_list"), @[@"System.Collections.Generic.List<HeroData>"], @"System.Void", NO);
        int32_t skc = -1, lvc = -1;
        void *diagSkinList = NULL;
        if (b2) { void *e = nil; NSString *ew = nil; void *l = XYZAdvInvokeExact(rm, rc, "get_SkinList", @"System.Collections.Generic.List<HeroData>", @[], NULL, &e, &ew); if (!e && !ew) { diagSkinList = l; skc = [XYZI2 listCount:l]; } }
        if (b3) { void *e = nil; NSString *ew = nil; void *l = XYZAdvInvokeExact(rm, rc, "get_SkinLevelList", @"System.Collections.Generic.List<HeroData>", @[], NULL, &e, &ew); if (!e && !ew) lvc = [XYZI2 listCount:l]; }
        [out appendFormat:@"skin: roleMgr=%d uiMgr=%d skinMgr=%d saveMgr=%d contracts roleList=%d skinList=%d levelList=%d buy=%d upg=%d getRoleSkins=%d getLevel=%d saveList=%d saveLeve=%d counts=%d/%d\n",
         rm != NULL, ui != NULL, sm != NULL, save != NULL, b1 ? 1 : 0, b2 ? 1 : 0, b3 ? 1 : 0,
         b4 ? 1 : 0, b5 ? 1 : 0, b6 ? 1 : 0, b7 ? 1 : 0, b8 ? 1 : 0, b9 ? 1 : 0, skc, lvc];
        BOOL b10 = XYZAdvMethodContract(rc, "FindBaseHeroBySkinId", @[@"System.Int32"], @"HeroData", NO);
        BOOL b11 = XYZAdvMethodContract(rc, "FindSkinInfo", @[@"System.Int32"], @"HeroData", NO);
        BOOL b12 = XYZAdvMethodContract(rc, "set_SkinList", @[@"System.Collections.Generic.List<HeroData>"], @"System.Void", NO);
        BOOL b13 = XYZAdvMethodContract(rc, "set_SkinLevelList", @[@"System.Collections.Generic.List<HeroData>"], @"System.Void", NO);
        BOOL b14 = XYZAdvMethodContract(sc, "ReadSkinList", @[], @"System.Collections.Generic.List<HeroData>", NO);
        BOOL b15 = XYZAdvMethodContract(sc, "ReadSkinLevelList", @[], @"System.Collections.Generic.List<HeroData>", NO);
        [out appendFormat:@"skin2: findBase=%d findSkinInfo=%d setSkinList=%d setSkinLevel=%d readSkinList=%d readSkinLevel=%d\n",
         b10 ? 1 : 0, b11 ? 1 : 0, b12 ? 1 : 0, b13 ? 1 : 0, b14 ? 1 : 0, b15 ? 1 : 0];
        [out appendFormat:@"skin3: GetRoleSkinList: %@\n",
         XYZAdvContractBreakdown(uic, "GetRoleSkinList", @[@"System.Int32"], @"System.Collections.Generic.List<System.Int32>", NO)];
        [out appendFormat:@"skin4: uicChain(RoleSkin)=[%@]\n", XYZAdvChainSignatures(uic, @"RoleSkin", 8)];
        [out appendFormat:@"skin5: rcChain(Skin)=[%@]\n", XYZAdvChainSignatures(rc, @"Skin", 10)];
        void *own1 = rm ? [XYZI2 fieldObjectNamed:@"ownRoleIdList" on:rm] : NULL;
        void *own2 = save ? [XYZI2 fieldObjectNamed:@"ownRoleIdList" on:save] : NULL;
        void *roleFieldList = XYZAdvRoleListOf(rm);
        [out appendFormat:@"skin6: ownRoleIdList rm=%p(%@,n=%d) save=%p(%@,n=%d) fieldRoleList=%p(n=%d)\n",
         own1, own1 ? ([XYZI2 classNameOf:own1] ?: @"?") : @"nil", own1 ? [XYZI2 listCount:own1] : -1,
         own2, own2 ? ([XYZI2 classNameOf:own2] ?: @"?") : @"nil", own2 ? [XYZI2 listCount:own2] : -1,
         roleFieldList, roleFieldList ? [XYZI2 listCount:roleFieldList] : -1];
        NSMutableArray<NSString *> *skFirst = [NSMutableArray array];
        if (diagSkinList && skc > 0) {
            for (int32_t i = 0; i < skc && i < 3; i++) {
                void *h = [XYZI2 listItem:diagSkinList index:i];
                if (!h) continue;
                NSString *rn = XYZAdvReadStringFieldTyped(h, @"RoleName");
                [skFirst addObject:[NSString stringWithFormat:@"#%d %@ RoleName=%@",
                                    i, [XYZI2 typedFieldValuesOfObject:h fieldNames:@[@"RoleID", @"isOwn"]],
                                    rn ?: @"<nil>"]];
            }
        }
        [out appendFormat:@"skin7: skinListFirst3=[%@]\n", [skFirst componentsJoinedByString:@" | "]];
        void *heroCls = OXAdvCls(@"hero_data");
        [out appendFormat:@"skin8: get_LRoleName=%@ FindSkinInfo=%@ ReadRoleList=%@\n",
         heroCls ? XYZAdvContractBreakdown(heroCls, "get_LRoleName", @[], @"System.String", NO) : @"no-HeroData",
         XYZAdvContractBreakdown(rc, "FindSkinInfo", @[@"System.Int32"], @"HeroData", NO),
         XYZAdvContractBreakdown(sc, "ReadRoleList", @[], @"System.Collections.Generic.List<HeroData>", NO)];
    } @catch (__unused NSException *e) { [out appendString:@"skin: exception\n"]; }
    XYZTrace(@"diag skin done");


    // 5) pvp (disabled)
    [out appendFormat:@"pvp: disabled=%d submitted=%d\n", XYZAdvPVPDisabled ? 1 : 0, XYZAdvPVPSubmitted ? 1 : 0];

    // 6) archive wear (v40.0.100, read-only reflection/static reads plus read-only getter/ContainsKey calls; no writes)
    @try {
        void *cpp = OXAdvCls(@"channel_prefs");
        void *sdm = OXAdvCls(@"save_data_mgr");
        void *ssm = OXAdvCls(@"server_save_mgr");
        void *uic2 = OXAdvCls(@"ui_game_mgr");
        void *holder2 = OXAdvCls(@"utral_mgr_util");
        void *pp = [XYZI2 classInImage:@"UnityEngine.CoreModule.dll" namespace:"UnityEngine" name:"PlayerPrefs"];
        if (!pp) pp = [XYZI2 classNamed:"PlayerPrefs"];
        void *sdc = OXAdvCls(@"save_datas");
        NSString *rsVal = @"<nil>";
        NSString *rsUsed = nil;
        if (sdc) {
            void *rs = [XYZI2 staticMemberOfClass:sdc names:@[@"RoleSaving"] used:&rsUsed];
            rsVal = rs ? ([XYZI2 stringFromIl2Cpp:rs] ?: @"<conv-nil>") : @"<field-nil>";
        }
        int32_t fStop = -9, fSave = -9, fDown = -9, fCache = -9, fTry = -9;
        NSString *fu = nil;
        BOOL okStop = cpp && ([XYZI2 readStaticTypedIntOfClass:cpp field:"isStop" expectedType:@"Boolean" value:&fStop used:&fu] ||
                              [XYZI2 readStaticTypedIntOfClass:cpp field:"isStop" expectedType:@"Int32" value:&fStop used:&fu]);
        BOOL okSave = sdm && ([XYZI2 readStaticTypedIntOfClass:sdm field:"canSave" expectedType:@"Boolean" value:&fSave used:&fu] ||
                              [XYZI2 readStaticTypedIntOfClass:sdm field:"canSave" expectedType:@"Int32" value:&fSave used:&fu]);
        BOOL okDown = sdm && ([XYZI2 readStaticTypedIntOfClass:sdm field:"isDownArchive" expectedType:@"Boolean" value:&fDown used:&fu] ||
                              [XYZI2 readStaticTypedIntOfClass:sdm field:"isDownArchive" expectedType:@"Int32" value:&fDown used:&fu]);
        BOOL okCache = sdm && ([XYZI2 readStaticTypedIntOfClass:sdm field:"isCache" expectedType:@"Boolean" value:&fCache used:&fu] ||
                               [XYZI2 readStaticTypedIntOfClass:sdm field:"isCache" expectedType:@"Int32" value:&fCache used:&fu]);
        BOOL okTry = uic2 && ([XYZI2 readStaticTypedIntOfClass:uic2 field:"isTry" expectedType:@"Boolean" value:&fTry used:&fu] ||
                              [XYZI2 readStaticTypedIntOfClass:uic2 field:"isTry" expectedType:@"Int32" value:&fTry used:&fu]);
        NSString *gUsed = nil, *sUsed = nil, *cUsed = nil;
        void *gad = sdm ? [XYZI2 staticMemberOfClass:sdm names:@[@"gameArchiveDic"] used:&gUsed] : NULL;
        void *sdcache = ssm ? [XYZI2 staticMemberOfClass:ssm names:@[@"SendDataCache"] used:&sUsed] : NULL;
        void *caches = cpp ? [XYZI2 staticMemberOfClass:cpp names:@[@"caches"] used:&cUsed] : NULL;
        NSString *lr = holder2 ? [XYZI2 returnTypeNameOfMethodNamed:@"get_LoginUtil" argc:0 onClass:holder2] : nil;
        [out appendFormat:@"archive: cls cpp=%d sdm=%d ssm=%d ui=%d pp=%@ saveDatas=%d roleSaving=%@(used=%@)\n",
         cpp != NULL, sdm != NULL, ssm != NULL, uic2 != NULL,
         pp ? ([XYZI2 qualifiedClassNameOfClass:pp] ?: @"?") : @"nil",
         sdc != NULL, rsVal, rsUsed ?: @"-"];
        NSString *a2 = [NSString stringWithFormat:@"archive2: flags isStop=%d(%d) canSave=%d(%d) isDownArchive=%d(%d) isCache=%d(%d) isTry=%d(%d) dicts gameArchiveDic=%p(n=%d,%@,%@) SendDataCache=%p(n=%d,%@) caches=%p(n=%d,%@)",
                        fStop, okStop ? 1 : 0, fSave, okSave ? 1 : 0, fDown, okDown ? 1 : 0, fCache, okCache ? 1 : 0, fTry, okTry ? 1 : 0,
                        gad, gad ? [XYZI2 listCount:gad] : -1, gUsed ?: @"-",
                        gad ? ([XYZI2 qualifiedClassNameOfClass:XYZAdvObjectClass(gad)] ?: @"?") : @"nil",
                        sdcache, sdcache ? [XYZI2 listCount:sdcache] : -1, sUsed ?: @"-",
                        caches, caches ? [XYZI2 listCount:caches] : -1, cUsed ?: @"-"];
        [out appendFormat:@"%@\n", a2];
        XYZTrace(@"diag %@", a2);
        [out appendFormat:@"archive6: img sdm=%@ ssm=%@ cpp=%@ ui=%@ saveDatas=%@\n",
         sdm ? [XYZI2 imageNameOfClass:sdm] : @"nil", ssm ? [XYZI2 imageNameOfClass:ssm] : @"nil",
         cpp ? [XYZI2 imageNameOfClass:cpp] : @"nil", uic2 ? [XYZI2 imageNameOfClass:uic2] : @"nil",
         sdc ? [XYZI2 imageNameOfClass:sdc] : @"nil"];
        [out appendFormat:@"archive3: contracts cppGet=%@ cppSet=%@ sdmGet=%@ sdmSet=%@ ppGet=%@ ppSave=%@ loginUtil=%@\n",
         cpp ? XYZAdvContractBreakdown(cpp, "GetString", @[@"System.String"], @"System.String", YES) : @"no-cpp",
         cpp ? XYZAdvContractBreakdown(cpp, "SetString", @[@"System.String", @"System.String"], @"System.Void", YES) : @"no-cpp",
         sdm ? XYZAdvContractBreakdown(sdm, "GetGameArchiveDic", @[@"System.String", @"System.String"], @"System.String", YES) : @"no-sdm",
         sdm ? XYZAdvContractBreakdown(sdm, "SetGameArchiveDic", @[@"System.String", @"System.String"], @"System.Void", YES) : @"no-sdm",
         pp ? XYZAdvContractBreakdown(pp, "GetString", @[@"System.String"], @"System.String", YES) : @"no-pp",
         pp ? XYZAdvContractBreakdown(pp, "Save", @[], @"System.Void", YES) : @"no-pp",
         (holder2 && lr.length) ? XYZAdvContractBreakdown(holder2, "get_LoginUtil", @[], lr, YES) : @"no-loginUtil"];
        // v40.0.98/100 read-only key probes: which key form does gameArchiveDic
        // actually contain, and do the game read APIs return archive data?
        if (gad) {
            NSString *kErr = nil;
            NSArray<NSString *> *kAll = [XYZI2 stringKeysOfDictionary:gad limit:64 error:&kErr];
            int64_t dgUid = 0; NSString *duWhy = nil;
            BOOL duOK = XYZAdvArchiveReadUid(&dgUid, &duWhy);
            void *rlD = XYZAdvRoleListOf(XYZAdvRoleManagerRef());
            int32_t nR = rlD ? [XYZI2 listCount:rlD] : -1;
            NSMutableArray<NSString *> *owned = [NSMutableArray array];
            NSMutableArray<NSString *> *lens = [NSMutableArray array];
            int lCount = 0, rCount = 0, nOwn = 0;
            for (int32_t i = 0; i < nR && i < 200 && nOwn < 12; i++) {
                void *h = [XYZI2 listItem:rlD index:i];
                int32_t rid = 0, ownv = 0;
                if (!h || !XYZAdvReadFieldInt(h, @"RoleID", &rid) || rid <= 0) continue;
                if (!XYZAdvReadFieldInt(h, @"isOwn", &ownv) || ownv == 0) continue;
                nOwn++;
                NSString *lk = [NSString stringWithFormat:@"%d", rid];
                BOOL hasL = NO, hasR = NO;
                (void)XYZAdvDictContainsKey(gad, lk, &hasL, NULL);
                if (hasL) lCount++;
                NSString *rk = duOK ? [NSString stringWithFormat:@"%lld%@", (long long)dgUid, lk] : nil;
                if (rk) {
                    (void)XYZAdvDictContainsKey(gad, rk, &hasR, NULL);
                    if (hasR) rCount++;
                }
                [owned addObject:[NSString stringWithFormat:@"%d(lk=%@ rawKey=%@ inGAD=%d rawKeyInGAD=%d)",
                                  rid, lk, rk ?: @"?", hasL ? 1 : 0, hasR ? 1 : 0]];
                // v40.0.100: layer lengths for every owned base (calibrates
                // rawKey/ChannelPlayerPrefs against a base that has an archive).
                {
                    NSString *ca = nil, *cb = nil, *pc = nil, *pw = nil;
                    (void)XYZAdvArchiveStaticStringCall(cpp, "GetString", @[lk], &ca, &pw);
                    (void)XYZAdvArchiveStaticStringCall(sdm, "GetGameArchiveDic", @[lk, @""], &cb, &pw);
                    if (rk) (void)XYZAdvArchiveStaticStringCall(pp, "GetString", @[rk], &pc, &pw);
                    [lens addObject:[NSString stringWithFormat:@"%d(cpp=%lu cache=%lu eq=%d rawKey=%@ raw=%lu)",
                                     rid, (unsigned long)ca.length, (unsigned long)cb.length,
                                     (ca.length > 0 && cb.length > 0 && [ca isEqualToString:cb]) ? 1 : 0,
                                     rk ?: @"?", (unsigned long)pc.length]];
                }
                if (owned.count >= 6) break;
            }
            NSString *a4 = [NSString stringWithFormat:@"archive4: uid=%lld(ok=%d) roles=%d ownedScanned=%d logicalInDict=%d rawInDict=%d keyErr=%@ keys=[%@]",
                            (long long)dgUid, duOK ? 1 : 0, nR, (int)owned.count, lCount, rCount,
                            kErr ?: @"-", [kAll componentsJoinedByString:@","]];
            NSString *a5 = [NSString stringWithFormat:@"archive5: owned(checked)=[%@]", [owned componentsJoinedByString:@" | "]];
            NSString *a7 = [NSString stringWithFormat:@"archive7: layers=[%@]", [lens componentsJoinedByString:@" | "]];
            [out appendFormat:@"%@\n%@\n%@\n", a4, a5, a7];
            XYZTrace(@"diag %@", a4);
            XYZTrace(@"diag %@", a5);
            XYZTrace(@"diag %@", a7);
            // archive8: raw SaveDatas.ownRoleIdList contents (reference _FPSOwnIDs
            // reads the same field without positivity/uniqueness/membership checks).
            {
                void *saveD = XYZAdvSaveMgr();
                void *ownD = saveD ? [XYZI2 fieldObjectNamed:@"ownRoleIdList" on:saveD] : NULL;
                NSString *ownCl = ownD ? ([XYZI2 classNameOf:ownD] ?: @"?") : @"nil";
                int32_t on = (ownD && [ownCl containsString:@"List"]) ? [XYZI2 listCount:ownD] : -1;
                NSMutableArray<NSString *> *its = [NSMutableArray array];
                if (on >= 0 && on <= 64) {
                    for (int32_t i = 0; i < on; i++) {
                        void *it = [XYZI2 listItem:ownD index:i];
                        int32_t v = 0;
                        NSString *icn = it ? ([XYZI2 classNameOf:it] ?: @"?") : @"nil";
                        BOOL rok = it && [XYZI2 readIntFromObject:it value:&v];
                        [its addObject:[NSString stringWithFormat:@"%d:%@:%@%d", i, icn, rok ? @"" : @"!", v]];
                    }
                }
                NSString *a8 = [NSString stringWithFormat:@"archive8: ownRoleIdList field=%p cls=%@ n=%d items=[%@]",
                                ownD, ownCl, on, [its componentsJoinedByString:@","]];
                [out appendFormat:@"%@\n", a8];
                XYZTrace(@"diag %@", a8);
            }
            // archive11: HeroData.skins family identity for owned roles
            // (reference _FPSkinResolveIdentity 0x3b294: baseId = skins[0]).
            {
                void *rlF = XYZAdvRoleListOf(XYZAdvRoleManagerRef());
                int32_t nF = rlF ? [XYZI2 listCount:rlF] : -1;
                NSMutableArray<NSString *> *ids = [NSMutableArray array];
                int shown = 0;
                for (int32_t i = 0; i < nF && i < 200 && shown < 8; i++) {
                    void *h = [XYZI2 listItem:rlF index:i];
                    int32_t rid = 0, ownv = 0;
                    if (!h || !XYZAdvReadFieldInt(h, @"RoleID", &rid) || rid <= 0) continue;
                    (void)XYZAdvReadFieldInt(h, @"isOwn", &ownv);
                    int32_t fam = 0, fidx = -1, fcnt = 0;
                    NSArray<NSNumber *> *skins = nil; NSString *fwhy = nil;
                    BOOL okF = XYZAdvResolveFamilyIdentity(h, rid, &fam, &fidx, &fcnt, &skins, &fwhy);
                    [ids addObject:[NSString stringWithFormat:@"%d(own=%d,ok=%d,family=%d,idx=%d,n=%d,skins=[%@]%@)",
                                    rid, ownv, okF ? 1 : 0, fam, fidx, fcnt,
                                    [skins componentsJoinedByString:@","],
                                    okF ? @"" : [NSString stringWithFormat:@",why=%@", fwhy ?: @"?"]]];
                    shown++;
                }
                NSString *a11 = [NSString stringWithFormat:@"archive11: roles=[%@]", [ids componentsJoinedByString:@" | "]];
                [out appendFormat:@"%@\n", a11];
                XYZTrace(@"diag %@", a11);
            }
            // archive12 (v40.0.102): probe archive layers with the family key
            // (baseId = skins[0], the reference RoleSaving+baseId key). archive5/7
            // above only checked RoleID keys, which do not exist for a variant
            // slot (e.g. 5165) whose archive key is its family id (5004).
            {
                void *rlFam = XYZAdvRoleListOf(XYZAdvRoleManagerRef());
                int32_t nFam = rlFam ? [XYZI2 listCount:rlFam] : -1;
                NSMutableArray<NSString *> *famLens = [NSMutableArray array];
                int shownFam = 0;
                for (int32_t i = 0; i < nFam && i < 200 && shownFam < 6; i++) {
                    void *h = [XYZI2 listItem:rlFam index:i];
                    int32_t rid = 0, ownv = 0;
                    if (!h || !XYZAdvReadFieldInt(h, @"RoleID", &rid) || rid <= 0) continue;
                    if (!XYZAdvReadFieldInt(h, @"isOwn", &ownv) || ownv == 0) continue;
                    int32_t fam = 0, fidx = -1, fcnt = 0;
                    NSArray<NSNumber *> *skins = nil; NSString *fwhy = nil;
                    if (!XYZAdvResolveFamilyIdentity(h, rid, &fam, &fidx, &fcnt, &skins, &fwhy) || fam <= 0) {
                        [famLens addObject:[NSString stringWithFormat:@"role=%d(family=? why=%@)", rid, fwhy ?: @"?"]];
                        shownFam++;
                        continue;
                    }
                    NSString *lk = [NSString stringWithFormat:@"%d", fam];
                    BOOL hasL = NO, inSDC = NO, inCaches = NO;
                    (void)XYZAdvDictContainsKey(gad, lk, &hasL, NULL);
                    if (sdcache) (void)XYZAdvDictContainsKey(sdcache, lk, &inSDC, NULL);
                    if (caches) (void)XYZAdvDictContainsKey(caches, lk, &inCaches, NULL);
                    NSString *ca = nil, *cb = nil, *pc = nil, *pw = nil;
                    (void)XYZAdvArchiveStaticStringCall(cpp, "GetString", @[lk], &ca, &pw);
                    (void)XYZAdvArchiveStaticStringCall(sdm, "GetGameArchiveDic", @[lk, @""], &cb, &pw);
                    NSString *rk = duOK ? [NSString stringWithFormat:@"%lld%@", (long long)dgUid, lk] : nil;
                    if (rk) (void)XYZAdvArchiveStaticStringCall(pp, "GetString", @[rk], &pc, &pw);
                    NSString *hdr = @"-";
                    NSString *src = ca.length ? ca : (cb.length ? cb : nil);
                    if (src.length) {
                        NSData *sd = [src dataUsingEncoding:NSUTF8StringEncoding];
                        XYZAdvArchiveHeader hh;
                        NSString *hw = nil;
                        if (sd.length && XYZAdvArchiveParseHeaderBytes((const uint8_t *)sd.bytes, sd.length, fam, &hh, &hw)) {
                            hdr = [NSString stringWithFormat:@"OK(old7=%lld;semi=%lu)", (long long)hh.oldSkin, (unsigned long)hh.semiCount];
                        } else {
                            hdr = [NSString stringWithFormat:@"FAIL(%@)", hw ?: @"?"];
                        }
                    }
                    [famLens addObject:[NSString stringWithFormat:@"role=%d(family=%d inGAD=%d inSDC=%d inCaches=%d cpp=%lu cache=%lu eq=%d rawKey=%@ raw=%lu hdr=%@)",
                                        rid, fam, hasL ? 1 : 0, inSDC ? 1 : 0, inCaches ? 1 : 0,
                                        (unsigned long)ca.length, (unsigned long)cb.length,
                                        (ca.length > 0 && cb.length > 0 && [ca isEqualToString:cb]) ? 1 : 0,
                                        rk ?: @"?", (unsigned long)pc.length, hdr]];
                    shownFam++;
                }
                NSString *a12 = [NSString stringWithFormat:@"archive12: familyLayers=[%@]", [famLens componentsJoinedByString:@" | "]];
                [out appendFormat:@"%@\n", a12];
                XYZTrace(@"diag %@", a12);
            }
            // archive13/14 (v40.0.102): owned RoleList slot fields, SkinList
            // existence/isOwn for every owned family id + its skins, and the
            // FindBaseHeroBySkinId result (nil / exception / RoleList slot).
            {
                void *rmD = XYZAdvRoleManagerRef();
                void *rcD = XYZAdvObjectClass(rmD);
                void *rlD2 = XYZAdvRoleListOf(rmD);
                int32_t nR2 = rlD2 ? [XYZI2 listCount:rlD2] : -1;
                NSMutableArray<NSString *> *slots = [NSMutableArray array];
                NSMutableArray<NSNumber *> *probeIDs = [NSMutableArray array];
                int shownS = 0;
                for (int32_t i = 0; i < nR2 && i < 200 && shownS < 6; i++) {
                    void *h = [XYZI2 listItem:rlD2 index:i];
                    int32_t rid = 0, ownv = 0, cur = -1, lvl = -1, q = -1;
                    if (!h || !XYZAdvReadFieldInt(h, @"RoleID", &rid) || rid <= 0) continue;
                    if (!XYZAdvReadFieldInt(h, @"isOwn", &ownv) || ownv == 0) continue;
                    (void)XYZAdvReadFieldInt(h, @"curSkin", &cur);
                    (void)XYZAdvReadFieldInt(h, @"Level", &lvl);
                    (void)XYZAdvReadFieldInt(h, @"Quality", &q);
                    [slots addObject:[NSString stringWithFormat:@"%d(curSkin=%d Level=%d Quality=%d)", rid, cur, lvl, q]];
                    if (![probeIDs containsObject:@(rid)]) [probeIDs addObject:@(rid)];
                    int32_t fam = 0, fidx = -1, fcnt = 0;
                    NSArray<NSNumber *> *skins = nil;
                    if (XYZAdvResolveFamilyIdentity(h, rid, &fam, &fidx, &fcnt, &skins, NULL)) {
                        if (fam > 0 && ![probeIDs containsObject:@(fam)]) [probeIDs addObject:@(fam)];
                        for (NSNumber *s in skins) {
                            if (probeIDs.count >= 16) break;
                            if (![probeIDs containsObject:s]) [probeIDs addObject:s];
                        }
                    }
                    shownS++;
                }
                void *skinListD = NULL;
                if (rmD && rcD) {
                    void *excD = NULL; NSString *iwhyD = nil;
                    skinListD = XYZAdvInvokeExact(rmD, rcD, "get_SkinList",
                                                  @"System.Collections.Generic.List<HeroData>",
                                                  @[], NULL, &excD, &iwhyD);
                    if (iwhyD || excD) skinListD = NULL;
                }
                NSMutableArray<NSString *> *skinProbe = [NSMutableArray array];
                NSUInteger pcap = probeIDs.count < 14 ? probeIDs.count : 14;
                for (NSUInteger pi = 0; pi < pcap; pi++) {
                    int32_t sid = probeIDs[pi].intValue;
                    void *rec = skinListD ? XYZAdvFindRoleByID(skinListD, sid, NULL) : NULL;
                    int32_t ownv = -1;
                    if (rec) (void)XYZAdvReadFieldInt(rec, @"isOwn", &ownv);
                    NSString *nm = rec ? XYZAdvReadStringFieldTyped(rec, @"RoleName") : nil;
                    [skinProbe addObject:[NSString stringWithFormat:@"%d(%@ own=%d %@)", sid,
                                          rec ? @"present" : @"absent", ownv, nm ?: @"-"]];
                }
                NSString *a13 = [NSString stringWithFormat:@"archive13: ownedSlots=[%@] skinList=[%@]",
                                 [slots componentsJoinedByString:@","],
                                 [skinProbe componentsJoinedByString:@","]];
                [out appendFormat:@"%@\n", a13];
                XYZTrace(@"diag %@", a13);
                // archive14: FindBaseHeroBySkinId result for the probe ids.
                NSMutableArray<NSString *> *fb = [NSMutableArray array];
                if (rmD && rcD) {
                    for (NSUInteger pi = 0; pi < pcap; pi++) {
                        int32_t sid = probeIDs[pi].intValue;
                        int32_t arg = sid;
                        void *rp[1] = { &arg };
                        void *rexc = NULL; NSString *rwhy = nil;
                        void *rbh = XYZAdvInvokeExact(rmD, rcD, "FindBaseHeroBySkinId", @"HeroData",
                                                      @[@"System.Int32"], rp, &rexc, &rwhy);
                        int32_t ridF = -1;
                        if (rbh) (void)XYZAdvReadFieldInt(rbh, @"RoleID", &ridF);
                        BOOL inSlot = NO;
                        for (int32_t j = 0; j < nR2 && j < 512; j++) {
                            if ([XYZI2 listItem:rlD2 index:j] == rbh) { inSlot = YES; break; }
                        }
                        [fb addObject:[NSString stringWithFormat:@"%d(rbh=%p cls=%@ rid=%d inRoleList=%d why=%@ exc=%@)",
                                       sid, rbh, rbh ? ([XYZI2 classNameOf:rbh] ?: @"?") : @"nil", ridF,
                                       inSlot ? 1 : 0, rwhy ?: @"-",
                                       rexc ? ([XYZI2 formatIl2CppException:rexc maxLength:50] ?: @"?") : @"-"]];
                    }
                }
                NSString *a14 = [NSString stringWithFormat:@"archive14: findBase=[%@]", [fb componentsJoinedByString:@" | "]];
                [out appendFormat:@"%@\n", a14];
                XYZTrace(@"diag %@", a14);
            }
            // archive9: PlayerData.teamList + SelectheroID (invocation-free), to
            // see whether gameArchiveDic entries track the current team.
            {
                void *holderU = OXAdvCls(@"utral_mgr_util");
                void *pmD = holderU ? [XYZI2 staticMemberOfClass:holderU names:@[@"<PlayDatas>k__BackingField"] used:NULL] : NULL;
                void *pdD = pmD ? [XYZI2 fieldObjectNamed:@"Player" on:pmD] : NULL;
                void *tl = pdD ? [XYZI2 fieldObjectNamed:@"teamList" on:pdD] : NULL;
                int32_t tn = tl ? [XYZI2 listCount:tl] : -1;
                NSMutableArray<NSString *> *tv = [NSMutableArray array];
                for (int32_t i = 0; i < tn && i < 16; i++) {
                    void *it = [XYZI2 listItem:tl index:i];
                    int32_t v = 0;
                    if (it && [XYZI2 readIntFromObject:it value:&v]) [tv addObject:[NSString stringWithFormat:@"%d", v]];
                }
                int32_t sel = -1; if (pdD) (void)XYZAdvReadFieldInt(pdD, @"SelectheroID", &sel);
                NSString *a9 = [NSString stringWithFormat:@"archive9: pd=%p teamList(n=%d)=[%@] SelectheroID=%d",
                                pdD, tn, [tv componentsJoinedByString:@","], sel];
                [out appendFormat:@"%@\n", a9];
                XYZTrace(@"diag %@", a9);
            }
            // archive10: NSUserDefaults keys touching the UID/role/skin IDs (only
            // names and value lengths) to verify the raw PlayerPrefs key format.
            {
                NSMutableArray<NSString *> *hits = [NSMutableArray array];
                NSDictionary *ud = [[NSUserDefaults standardUserDefaults] dictionaryRepresentation];
                NSString *uidStr = duOK ? [NSString stringWithFormat:@"%lld", (long long)dgUid] : @"";
                for (id k in ud) {
                    if (![k isKindOfClass:[NSString class]]) continue;
                    NSString *ks = (NSString *)k;
                    BOOL hit = [ks containsString:@"5002"] || [ks containsString:@"5015"] ||
                               [ks containsString:@"5104"] || [ks containsString:@"5165"] ||
                               (uidStr.length > 0 && [ks containsString:uidStr]);
                    if (!hit) continue;
                    id v = ud[k];
                    NSUInteger vl = [v isKindOfClass:[NSString class]] ? [(NSString *)v length] : 0;
                    [hits addObject:[NSString stringWithFormat:@"%@(len=%lu)", ks, (unsigned long)vl]];
                    if (hits.count >= 16) break;
                }
                NSString *a10 = [NSString stringWithFormat:@"archive10: NSUserDefaults total=%lu hits=[%@]",
                                 (unsigned long)ud.count, [hits componentsJoinedByString:@","]];
                [out appendFormat:@"%@\n", a10];
                XYZTrace(@"diag %@", a10);
            }
        } else {
            [out appendString:@"archive4: gameArchiveDic=nil\n"];
        }
    } @catch (__unused NSException *e) { [out appendString:@"archive: exception\n"]; }

    [out appendFormat:@"locks: roleSkin=%d stage=%d account=%d\n",
     XYZAdvRoleDomainLocked ? 1 : 0, XYZAdvStageDomainLocked ? 1 : 0, XYZAdvAccountDomainLocked ? 1 : 0];
    XYZTrace(@"diag done");
    return out;
}

// Compact, invocation-free summary appended to the main diagnostics (## 40).
+ (NSString *)featureDiagnosticsCompact {
    NSMutableString *out = [NSMutableString string];
    @try {
        void *uiClass = OXAdvCls(@"ui_game_mgr");
        int32_t mode = -1;
        NSString *used = nil;
        BOOL modeOK = uiClass && [XYZI2 readStaticTypedIntOfClass:uiClass field:"tollgateMode"
                                                    expectedType:@"TOLLGATE_MODE" value:&mode used:&used];
        void *pm = XYZAdvPlayerDataManagerRef();
        void *pd = pm ? [self playerDataFromManager:pm] : NULL;
        NSString *dn = (mode == 0) ? @"LevelStars" : (mode == 1 ? @"EliteLevelStars" : (mode == 2 ? @"CrazyLevelStars" : @"?"));
        void *mdict = pm ? [XYZI2 fieldObjectNamed:dn on:pm] : NULL;
        void *pddict = pd ? [XYZI2 fieldObjectNamed:dn on:pd] : NULL;
        [out appendFormat:@"stage: mode=%d(ok=%d) pm=%@ pd=%@ mgrDict=%@(n=%d) pdDict=%@\n",
         mode, modeOK ? 1 : 0,
         pm ? ([XYZI2 classNameOf:pm] ?: @"?") : @"nil",
         pd ? ([XYZI2 classNameOf:pd] ?: @"?") : @"nil",
         mdict ? ([XYZI2 classNameOf:mdict] ?: @"?") : @"nil", mdict ? [XYZI2 listCount:mdict] : -1,
         pddict ? ([XYZI2 classNameOf:pddict] ?: @"?") : @"nil"];
        void *rm = XYZAdvRoleManagerRef();
        void *rmc = XYZAdvObjectClass(rm);
        void *list = XYZAdvRoleListOf(rm);
        int32_t n = [XYZI2 listCount:list];
        [out appendFormat:@"role: list=%@(n=%d) get_RoleList=%d CheckRoleOwnOrNot=%d FindRoleInRolelist=%d getRoleQualityData=%d SaveRole3=%d GetRoleSaveJson2=%d\n",
         list ? ([XYZI2 classNameOf:list] ?: @"?") : @"nil", n,
         XYZAdvMethodContract(rmc, "get_RoleList", @[], @"System.Collections.Generic.List<HeroData>", NO) ? 1 : 0,
         XYZAdvMethodContract(rmc, "CheckRoleOwnOrNot", @[@"HeroData"], @"System.Boolean", NO) ? 1 : 0,
         XYZAdvMethodContract(rmc, "FindRoleInRolelist", @[@"System.Int32"], @"HeroData", NO) ? 1 : 0,
         XYZAdvMethodContract(rmc, "getRoleQualityData", @[@"System.Int32"], @"RoleQuality", NO) ? 1 : 0,
         XYZAdvMethodContract(XYZAdvObjectClass(XYZAdvSaveMgr()), "SaveRole", @[@"HeroData", @"System.Boolean", @"System.Boolean"], @"System.Void", NO) ? 1 : 0,
         XYZAdvMethodContract(XYZAdvObjectClass(XYZAdvSaveMgr()), "GetRoleSaveJson", @[@"HeroData", @"System.Boolean"], @"System.String", NO) ? 1 : 0];
        void *hero = NULL;
        for (int32_t i = 0; i < n && i < 512; i++) {
            void *h = [XYZI2 listItem:list index:i];
            if (XYZAdvSkinOwned(h)) { hero = h; break; }
        }
        if (hero) {
            NSArray<NSString *> *f = @[@"RoleID", @"Level", @"Quality", @"curAwakenLv", @"curSuperAwakeLv",
                                       @"awakeRouteType", @"DegreeExp", @"curSkin", @"isOwn"];
            [out appendFormat:@"role sample: %@\n", [XYZI2 typedFieldValuesOfObject:hero fieldNames:f]];
        }
        void *ui = XYZAdvUIMgr();
        void *uic = XYZAdvObjectClass(ui);
        void *sm = XYZAdvSkinMgr();
        void *smc = XYZAdvObjectClass(sm);
        void *save = XYZAdvSaveMgr();
        void *sc = XYZAdvObjectClass(save);
        [out appendFormat:@"skin: GetRoleSkinList=%d getSkinLevel=%d BuySkin=%d UpgradeSkin=%d SaveSkinList=%d SaveSkLvList=%d\n",
         XYZAdvMethodContract(uic, "GetRoleSkinList", @[@"System.Int32"], @"System.Collections.Generic.List<System.Int32>", NO) ? 1 : 0,
         XYZAdvMethodContract(smc, "getSkinLevel", @[@"System.Int32"], @"System.Int32", NO) ? 1 : 0,
         XYZAdvMethodContract(rmc, "BuySkin", @[@"System.Int32"], @"HeroData", NO) ? 1 : 0,
         XYZAdvMethodContract(rmc, "UpgradeSkin", @[@"System.Int32", @"System.Int32"], @"System.Void", NO) ? 1 : 0,
         XYZAdvMethodContract(sc, "SaveSkinList", @[@"System.Collections.Generic.List<HeroData>"], @"System.Void", NO) ? 1 : 0,
         XYZAdvMethodContract(sc, OXAdvMthC(@"save_skin_level_list"), @[@"System.Collections.Generic.List<HeroData>"], @"System.Void", NO) ? 1 : 0];
        void *apm = NULL, *apd = NULL;
        NSString *awy = nil;
        BOOL aok = XYZAdvAccountResolve(&apm, &apd, NO, &awy);
        void *apmc = apm ? XYZAdvObjectClass(apm) : NULL;
        [out appendFormat:@"account: ok=%d pm=%@ pd=%@ SavePlayerData=%d values=[%@] name=%@\n",
         aok ? 1 : 0,
         apm ? ([XYZI2 classNameOf:apm] ?: @"?") : @"nil",
         apd ? ([XYZI2 classNameOf:apd] ?: @"?") : @"nil",
         XYZAdvMethodContract(apmc, "SavePlayerData", @[], @"System.Void", NO) ? 1 : 0,
         apd ? [XYZI2 typedFieldValuesOfObject:apd
                                    fieldNames:@[@"PlayerName", @"Level", @"DegreeLevel", @"DegreeNumber"]] : @"-",
         apd ? (XYZAdvReadStringFieldTyped(apd, @"PlayerName") ?: @"<nil>") : @"-"];
        [out appendFormat:@"locks: roleSkin=%d stage=%d account=%d\n",
         XYZAdvRoleDomainLocked ? 1 : 0, XYZAdvStageDomainLocked ? 1 : 0, XYZAdvAccountDomainLocked ? 1 : 0];
    } @catch (__unused NSException *e) { [out appendString:@"compact: exception\n"]; }
    return out;
}

static BOOL XYZAdvRevokeRollback(void *rm, void *rc, void *saveMgr, void *saveC, void *rec,
                                 NSData *rawOwn, int32_t skinId, int32_t idx, NSInteger listCountBefore,
                                 NSString **why) {
    if (why) *why = nil;
    void *exc = NULL;
    NSString *iwhy = nil;
    void *list = XYZAdvInvokeExact(rm, rc, "get_SkinList",
                                   @"System.Collections.Generic.List<HeroData>",
                                   @[], NULL, &exc, &iwhy);
    if (iwhy || exc || !list) { if (why) *why = @"回滚读取 SkinList 失败"; return NO; }
    void *lc = XYZAdvObjectClass(list);
    if (XYZAdvFindRoleByID(list, skinId, NULL) != rec) {
        int32_t at = idx;
        int32_t cnt = [XYZI2 listCount:list];
        if (at < 0 || at > cnt) at = cnt;
        if (!XYZAdvMethodContract(lc, "Insert", @[@"System.Int32", @"HeroData"], @"System.Void", NO)) {
            if (why) *why = @"回滚缺少 Insert 契约"; return NO;
        }
        void *eIns = NULL; iwhy = nil;
        void *ip[2] = { &at, rec };
        XYZAdvInvokeExact(list, lc, "Insert", @"System.Void",
                          @[@"System.Int32", @"HeroData"], ip, &eIns, &iwhy);
        if (iwhy || eIns || XYZAdvFindRoleByID(list, skinId, NULL) != rec) { if (why) *why = @"回滚 Insert 失败"; return NO; }
    }
    void *sp[1] = { list };
    void *eSet = NULL; iwhy = nil;
    XYZAdvInvokeExact(rm, rc, "set_SkinList", @"System.Void",
                      @[@"System.Collections.Generic.List<HeroData>"], sp, &eSet, &iwhy);
    if (iwhy || eSet) { if (why) *why = @"回滚 set_SkinList 失败"; return NO; }
    NSString *rwhy = nil;
    if (!XYZAdvRestoreRawField(rec, @"isOwn", rawOwn, 1, &rwhy)) { if (why) *why = rwhy ?: @"回滚 isOwn 失败"; return NO; }
    void *eSave = NULL; iwhy = nil;
    XYZAdvInvokeExact(saveMgr, saveC, "SaveSkinList", @"System.Void",
                      @[@"System.Collections.Generic.List<HeroData>"], sp, &eSave, &iwhy);
    if (iwhy || eSave) { if (why) *why = @"回滚 SaveSkinList 失败"; return NO; }
    exc = NULL; iwhy = nil;
    void *l2 = XYZAdvInvokeExact(rm, rc, "get_SkinList",
                                 @"System.Collections.Generic.List<HeroData>",
                                 @[], NULL, &exc, &iwhy);
    int32_t own = 0;
    if (iwhy || exc || !l2 || [XYZI2 listCount:l2] != listCountBefore ||
        XYZAdvFindRoleByID(l2, skinId, NULL) != rec ||
        !XYZAdvReadFieldInt(rec, @"isOwn", &own) || own != 1) {
        if (why) *why = @"回滚后回读不一致";
        return NO;
    }
    return YES;
}

+ (BOOL)revokeSkin:(int)skinId baseId:(int)baseId error:(NSError **)error {
    if (error) *error = nil;
    if (XYZAdvRoleDomainLocked) { if (error) *error = XYZAdvUnconfirmedErr(@"角色/皮肤数据域已锁定，请重启游戏后核对"); return NO; }
    NSString *why = nil;
    if (!XYZAdvCheckWriteGate(&why) || !_ox_inline_adv_ok(0xB3095C0Au)) { if (error) *error = XYZAdvError(why ?: OXS_E_AUTH_FAIL()); return NO; }
    if (![self ready]) { if (error) *error = XYZAdvError(@"游戏运行时尚未就绪"); return NO; }
    // Fengye 0.14.2 _FPSPolicy (revoke mode): valid baseId; base body rejected.
    if (baseId <= 0) { if (error) *error = XYZAdvError(@"皮肤所属本体未知，拒绝猜测或修改"); return NO; }
    if (skinId <= 0) { if (error) *error = XYZAdvError(@"皮肤ID无效"); return NO; }
    if (skinId == baseId) { if (error) *error = XYZAdvError(@"禁止修改本体；此入口不删除角色"); return NO; }
    if (XYZAdvIsSkinPending(skinId)) {
        if (error) *error = XYZAdvError(@"此皮肤上次获取结果尚未确认，已阻止撤销；请重启游戏核对");
        return NO;
    }
    void *rm = XYZAdvRoleManagerRef();
    void *rc = XYZAdvObjectClass(rm);
    void *ui = XYZAdvUIMgr();
    void *uic = XYZAdvObjectClass(ui);
    void *saveMgr = XYZAdvSaveMgr();
    void *saveC = XYZAdvObjectClass(saveMgr);
    if (!rm || !ui || !saveMgr) { if (error) *error = XYZAdvError(@"皮肤管理器缺失"); return NO; }
    if (!XYZAdvMethodContract(rc, "get_RoleList", @[], @"System.Collections.Generic.List<HeroData>", NO) ||
        !XYZAdvMethodContract(rc, "get_SkinList", @[], @"System.Collections.Generic.List<HeroData>", NO) ||
        !XYZAdvMethodContract(rc, "set_SkinList", @[@"System.Collections.Generic.List<HeroData>"], @"System.Void", NO) ||
        !XYZAdvMethodContract(uic, "GetRoleSkinList", @[@"System.Int32"], @"System.Collections.Generic.List<System.Int32>", NO) ||
        !XYZAdvMethodContract(saveC, "SaveSkinList", @[@"System.Collections.Generic.List<HeroData>"], @"System.Void", NO)) {
        if (error) *error = XYZAdvError(@"皮肤撤销接口契约不符（get_SkinList/set_SkinList/SaveSkinList）");
        return NO;
    }
    void *exc = NULL;
    NSString *iwhy = nil;
    void *roleList = XYZAdvRoleListOf(rm);
    void *skinList = XYZAdvInvokeExact(rm, rc, "get_SkinList",
                                       @"System.Collections.Generic.List<HeroData>",
                                       @[], NULL, &exc, &iwhy);
    if (iwhy || exc || !roleList || !skinList || skinList == roleList) {
        if (error) *error = XYZAdvError(@"读取 RoleList/SkinList 失败或共用集合");
        return NO;
    }
    void *base = XYZAdvFindRoleByID(roleList, baseId, NULL);
    if (!XYZAdvSkinOwned(base)) { if (error) *error = XYZAdvError(@"目标皮肤的本体未确认已拥有，拒绝获取、撤销或升星"); return NO; }
    NSArray<NSNumber *> *ids = nil;
    if (!XYZAdvGetRoleSkinList(ui, uic, baseId, &ids) || ![ids containsObject:@(skinId)]) {
        if (error) *error = XYZAdvError(@"皮肤不属于该本体目录，拒绝撤销");
        return NO;
    }
    int32_t listIdx = -1;
    void *rec = XYZAdvFindRoleByID(skinList, skinId, &listIdx);
    if (!rec || !XYZAdvSkinOwned(rec)) {
        if (error) *error = XYZAdvError(@"未拥有此皮肤，请先获取");
        return NO;
    }
    int32_t listCount = [XYZI2 listCount:skinList];
    // Fengye 0.14.2 _FPSPolicy: a currently worn skin cannot be revoked.
    int32_t rn = [XYZI2 listCount:roleList];
    for (int32_t i = 0; i < rn && i < 4096; i++) {
        void *h = [XYZI2 listItem:roleList index:i];
        if (!XYZAdvSkinOwned(h)) continue;
        int32_t cs = 0, rid = 0;
        BOOL curWear = XYZAdvReadFieldInt(h, @"curSkin", &cs) && cs == skinId;
        // Fengye 0.14.2 _FPSAppendRow "current" / _FPSPolicy rule 4: a row whose
        // RoleList entry RoleID == skinId (or whose curSkin == skinId) is current.
        BOOL curRow = XYZAdvReadFieldInt(h, @"RoleID", &rid) && rid == skinId;
        if (curWear || curRow) {
            if (error) *error = XYZAdvError(@"当前正在穿戴此皮肤，请先在游戏内换回其他已拥有皮肤");
            return NO;
        }
    }
    NSData *rawOwn = [XYZI2 rawBytesOfMember:rec name:@"isOwn"];
    if (!rawOwn || rawOwn.length == 0) { if (error) *error = XYZAdvError(@"isOwn 原始字节备份失败"); return NO; }
    void *lc = XYZAdvObjectClass(skinList);
    if (!XYZAdvMethodContract(lc, "RemoveAt", @[@"System.Int32"], @"System.Void", NO) ||
        !XYZAdvMethodContract(lc, "Insert", @[@"System.Int32", @"HeroData"], @"System.Void", NO)) {
        if (error) *error = XYZAdvError(@"List<HeroData> 缺少 RemoveAt/Insert 契约");
        return NO;
    }
    NSMutableDictionary *bk = [NSMutableDictionary dictionary];
    bk[@"baseId"] = @(baseId); bk[@"skinId"] = @(skinId);
    bk[@"listIndex"] = @(listIdx); bk[@"listCount"] = @(listCount);
    bk[@"isOwnRawHex"] = XYZAdvDataHex(rawOwn); bk[@"ts"] = XYZAdvTimestamp();
    NSString *bkKey = [NSString stringWithFormat:@"skin-revoke-%d-%@", skinId, XYZAdvTimestamp()];
    NSString *bwhy = nil;
    if (!XYZAdvWriteBackupVerified(bkKey, bk, &bwhy)) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"写前备份失败（%@），已拒绝", bwhy ?: @"?"]);
        return NO;
    }
    if (!XYZAdvCheckWriteGate(&why)) { if (error) *error = XYZAdvError(why ?: @"写入门控失效"); return NO; }
    BOOL rf = NO;
    NSString *wWhy = nil;
    XYZTrace(@"skin revoke isOwn=0 skin=%d backup=%@", skinId, bkKey);
    if (!XYZAdvWriteFieldSafe(rec, @"isOwn", 0, &rf, &wWhy)) {
        if (rf) { XYZAdvRoleDomainLocked = YES; if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"isOwn 写入失败且还原未确认：%@", wWhy ?: @"?"]); }
        else { if (error) *error = XYZAdvError([NSString stringWithFormat:@"isOwn 未写入：%@", wWhy ?: @"?"]); }
        return NO;
    }
    int32_t ownNow = 1;
    if (!XYZAdvReadFieldInt(rec, @"isOwn", &ownNow) || ownNow != 0) {
        NSString *rwhy = nil;
        BOOL ok = XYZAdvRestoreRawField(rec, @"isOwn", rawOwn, 1, &rwhy);
        if (ok) { if (error) *error = XYZAdvError(@"isOwn 回读不符，已还原"); }
        else { XYZAdvRoleDomainLocked = YES; if (error) *error = XYZAdvUnconfirmedErr(@"isOwn 回读不符且还原未确认"); }
        return NO;
    }
    // Remove from SkinList, set_SkinList, then save.
    exc = NULL; iwhy = nil;
    void *sl2 = XYZAdvInvokeExact(rm, rc, "get_SkinList",
                                  @"System.Collections.Generic.List<HeroData>",
                                  @[], NULL, &exc, &iwhy);
    int32_t idx2 = -1;
    if (iwhy || exc || !sl2 || [XYZI2 listCount:sl2] != listCount ||
        XYZAdvFindRoleByID(sl2, skinId, &idx2) != rec || idx2 < 0) {
        NSString *rwhy = nil;
        BOOL ok = XYZAdvRestoreRawField(rec, @"isOwn", rawOwn, 1, &rwhy);
        if (ok) { if (error) *error = XYZAdvError(@"撤销前 SkinList 已变化，已还原 isOwn"); }
        else { XYZAdvRoleDomainLocked = YES; if (error) *error = XYZAdvUnconfirmedErr(@"SkinList 变化且 isOwn 还原未确认"); }
        return NO;
    }
    void *slc = XYZAdvObjectClass(sl2);
    int32_t ridx = idx2;
    void *rp[1] = { &ridx };
    void *eRm = NULL; iwhy = nil;
    XYZAdvInvokeExact(sl2, slc, "RemoveAt", @"System.Void",
                      @[@"System.Int32"], rp, &eRm, &iwhy);
    BOOL removedOK = !iwhy && !eRm && [XYZI2 listCount:sl2] == listCount - 1 &&
                     XYZAdvFindRoleByID(sl2, skinId, NULL) == NULL;
    if (removedOK) {
        void *sp[1] = { sl2 };
        void *eSet = NULL; iwhy = nil;
        XYZAdvInvokeExact(rm, rc, "set_SkinList", @"System.Void",
                          @[@"System.Collections.Generic.List<HeroData>"], sp, &eSet, &iwhy);
        if (iwhy || eSet) removedOK = NO;
    }
    if (!removedOK) {
        NSString *rwhy = nil;
        BOOL restored = XYZAdvRevokeRollback(rm, rc, saveMgr, saveC, rec, rawOwn, skinId, idx2, listCount, &rwhy);
        if (restored) {
            if (error) *error = XYZAdvError(@"撤销 RemoveAt/set_SkinList 失败，已还原皮肤状态");
        } else {
            XYZAdvRoleDomainLocked = YES;
            if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"撤销 RemoveAt/set_SkinList 失败且还原未确认：%@", rwhy ?: @"?"]);
        }
        return NO;
    }
    if (!XYZAdvCheckWriteGate(&why)) {
        NSString *rwhy = nil;
        BOOL restored = XYZAdvRevokeRollback(rm, rc, saveMgr, saveC, rec, rawOwn, skinId, idx2, listCount, &rwhy);
        if (restored) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"%@（已还原皮肤状态）", why ?: @"写入后门控失效"]);
        } else {
            XYZAdvRoleDomainLocked = YES;
            if (error) *error = XYZAdvUnconfirmedErr(why ?: @"写入后门控失效，撤销结果未确认");
        }
        return NO;
    }
    exc = NULL; iwhy = nil;
    XYZTrace(@"skin revoke SaveSkinList");
    void *sp2[1] = { sl2 };
    XYZAdvInvokeExact(saveMgr, saveC, "SaveSkinList", @"System.Void",
                      @[@"System.Collections.Generic.List<HeroData>"], sp2, &exc, &iwhy);
    if (iwhy || exc) {
        NSString *rwhy = nil;
        BOOL restored = XYZAdvRevokeRollback(rm, rc, saveMgr, saveC, rec, rawOwn, skinId, idx2, listCount, &rwhy);
        if (restored) {
            if (error) *error = XYZAdvError(@"SaveSkinList 异常，已还原皮肤状态");
        } else {
            XYZAdvRoleDomainLocked = YES;
            if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"SaveSkinList 抛异常且还原未确认：%@", rwhy ?: @"?"]);
        }
        return NO;
    }
    XYZAdvFlushLocalPlayerPrefs("skin-revoke");
    exc = NULL; iwhy = nil;
    void *sl3 = XYZAdvInvokeExact(rm, rc, "get_SkinList",
                                  @"System.Collections.Generic.List<HeroData>",
                                  @[], NULL, &exc, &iwhy);
    int32_t own3 = 1;
    if (iwhy || exc || !sl3 || [XYZI2 listCount:sl3] != listCount - 1 ||
        XYZAdvFindRoleByID(sl3, skinId, NULL) != NULL ||
        !XYZAdvReadFieldInt(rec, @"isOwn", &own3) || own3 != 0) {
        NSString *rwhy = nil;
        BOOL restored = XYZAdvRevokeRollback(rm, rc, saveMgr, saveC, rec, rawOwn, skinId, idx2, listCount, &rwhy);
        if (restored) {
            if (error) *error = XYZAdvError(@"保存后撤销校验失败，已还原皮肤状态");
        } else {
            XYZAdvRoleDomainLocked = YES;
            if (error) *error = XYZAdvUnconfirmedErr([NSString stringWithFormat:@"保存后撤销校验失败且还原未确认：%@", rwhy ?: @"?"]);
        }
        return NO;
    }
    XYZAdvForcedWearClearSkin(skinId);
    XYZTrace(@"skin revoke done skin=%d", skinId);
    return YES;
}

#pragma mark - Diagnostics

+ (NSString *)diagnostics {
    if (![self ready]) {
        return @"IL2CPP 未就绪（请进入游戏主界面后重试）\n";
    }
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"===== OX 功能诊断 %@ =====\n", kOXVersionString];
    [out appendString:@"（正式版：所有诊断段只读，不执行任何临时写入；## 13 仅保留只读快照与 [13.2] 只读自检；把整段内容发给作者即可）\n"];

    XYZTraceC("diag: begin");

    // ---- 0. managers through the global holder -----------------------------
    void *roleMgr = [self roleManager];
    void *playerMgr = [self playerManager];
    void *eqMgr = OXAdvMgr(@"equip", @"equip_mgr");
    void *badgeMgr = OXAdvMgr(@"badge", @"badge_mgr");
    [out appendFormat:@"\n## managers\nrole=%p(%@) player=%p(%@) equipment=%p(%@) badge=%p(%@)\n",
                      roleMgr, [XYZI2 classNameOf:roleMgr],
                      playerMgr, [XYZI2 classNameOf:playerMgr],
                      eqMgr, [XYZI2 classNameOf:eqMgr],
                      badgeMgr, [XYZI2 classNameOf:badgeMgr]];

    // ---- 1. Equipment ------------------------------------------------------
    XYZTraceC("diag: equipment begin");
    [out appendString:@"\n## 1. Equipment\n"];
    void *eqClass = OXAdvCls(@"equip_mgr");
    [out appendFormat:@"EquipMgr class=%p\n%@", eqClass, [XYZI2 classSummary:eqClass]];
    void *eqList = NULL;
    NSString *eqListVia = nil;
    if (eqMgr) {
        eqList = [XYZI2 getObjectMember:eqMgr
                                   names:@[@"equipments", @"Equipments", @"equipmentList", @"EquipmentList"]
                                    used:&eqListVia];
    }
    int32_t eqCount = [XYZI2 listCount:eqList];
    [out appendFormat:@"equipment list via=%@ class=%@ count=%d\n",
                      eqListVia ?: @"?", [XYZI2 classNameOf:eqList], eqCount];
    if (eqCount > 0) {
        void *e0 = [XYZI2 listItem:eqList index:0];
        void *e0c = XYZAdvObjectClass(e0);
        [out appendFormat:@"\n-- equipment[0] class=%@ --\n%@", [XYZI2 classNameOf:e0],
                          [XYZI2 valuesSummaryFor:e0 class:e0c]];
        int64_t uid = 0;
        NSString *used64 = nil;
        BOOL ok64 = [XYZI2 readInt64Member:e0 names:@[@"UniqueId", @"uniqueId"] value:&uid used:&used64];
        [out appendFormat:@"UniqueId via=%@ value=%lld ok=%d\n", used64 ?: @"?", (long long)uid, ok64];
        NSString *usedAttr = nil;
        void *attrs = [XYZI2 getObjectMember:e0 names:@[@"attributes", @"Attributes"] used:&usedAttr];
        int32_t attrCount = [XYZI2 listCount:attrs];
        [out appendFormat:@"attributes via=%@ class=%@ count=%d\n",
                          usedAttr ?: @"?", [XYZI2 classNameOf:attrs], attrCount];
        if (attrCount > 0) {
            for (int32_t i = 0; i < attrCount && i < 8; i++) {
                void *a = [XYZI2 listItem:attrs index:i];
                [out appendFormat:@"  attr[%d] class=%@\n%@", i, [XYZI2 classNameOf:a],
                                  [XYZI2 valuesSummaryFor:a class:XYZAdvObjectClass(a)]];
            }
        }
    }
    void *era = OXAdvCls(@"equip_reset_attr");
    [out appendFormat:@"\n## EquipResetAttr class=%p\n%@", era, [XYZI2 classSummary:era]];
    void *dmClass = OXAdvCls(@"data_mgr");
    [out appendFormat:@"\nDataManager class=%p\n", dmClass];
    for (int argc = 0; argc <= 3; argc++) {
        [out appendFormat:@"  get_configs/%d: %@\n", argc,
                          [XYZI2 signatureWithNamesOf:dmClass method:"get_configs" argc:argc]];
    }
    for (int argc = 0; argc <= 3; argc++) {
        [out appendFormat:@"  get_equipmentReset/%d: %@\n", argc,
                          [XYZI2 signatureWithNamesOf:dmClass method:"get_equipmentReset" argc:argc]];
    }
    void *sdClass = OXAdvCls(@"save_datas");
    [out appendFormat:@"  SaveDatas.SaveEqList/1: %@\n",
                      [XYZI2 signatureWithNamesOf:sdClass method:OXAdvMthC(@"save_equip_list") argc:1]];
    [out appendFormat:@"  EquipMgr.get_EquipmentList/0: %@\n",
                      [XYZI2 signatureOf:eqClass method:"get_EquipmentList" argc:0]];
    [out appendFormat:@"  EquipMgr.get_Equipments/0: %@\n",
                      [XYZI2 signatureOf:eqClass method:"get_Equipments" argc:0]];
    XYZTraceC("diag: equipment done");

    // ---- 2. Badge ----------------------------------------------------------
    XYZTraceC("diag: badge begin");
    [out appendString:@"\n## 2. Badge\n"];
    void *badgeClass = OXAdvCls(@"badge_mgr");
    [out appendFormat:@"BadgeMgr class=%p\n%@", badgeClass, [XYZI2 classSummary:badgeClass]];
    void *badgeObjClass = OXAdvCls(@"badge");
    [out appendFormat:@"\nBadge class=%p fields:\n%@", badgeObjClass, [XYZI2 fieldsSummary:badgeObjClass]];
    if (badgeMgr) {
        NSString *blUsed = nil;
        void *bl = [XYZI2 getObjectMember:badgeMgr names:@[@"Badgedatas", @"BadgeDatas"] used:&blUsed];
        int32_t bc = [XYZI2 listCount:bl];
        [out appendFormat:@"badge list via=%@ class=%@ count=%d\n",
                          blUsed ?: @"?", [XYZI2 classNameOf:bl], bc];
        for (NSString *pn in @[@"powerPos", @"speedPos", @"magicPos"]) {
            void *pl = [XYZI2 getObjectMember:badgeMgr names:@[pn] used:NULL];
            NSArray<NSNumber *> *pa = XYZAdvReadIntList(pl);
            [out appendFormat:@"  manager %@ class=%@ count=%lu\n",
                              pn, [XYZI2 classNameOf:pl], (unsigned long)pa.count];
        }
        int32_t mn = INT32_MAX, mx = INT32_MIN, nzero = 0, n12 = 0, nover = 0, nread = 0;
        NSMutableSet *ids = [NSMutableSet set];
        int dup = 0;
        for (int32_t i = 0; i < bc && i < 2048; i++) {
            void *b = [XYZI2 listItem:bl index:i];
            if (!b) continue;
            int32_t lv = -9999, id = 0;
            BOOL hasLv = [XYZI2 readIntMember:b names:@[@"level", @"Level"] value:&lv used:NULL];
            [XYZI2 readIntMember:b names:@[@"ID", @"Id", @"id"] value:&id used:NULL];
            if (hasLv) {
                nread++;
                if (lv < mn) mn = lv;
                if (lv > mx) mx = lv;
                if (lv == 0) nzero++;
                if (lv == 12) n12++;
                if (lv > 12) nover++;
            }
            if (id != 0) {
                NSNumber *k = @(id);
                if ([ids containsObject:k]) dup++;
                else [ids addObject:k];
            }
            if (i < 3) {
                [out appendFormat:@"  badge[%d] id=%d level=%d type=%@\n", i, id, lv,
                                  [XYZI2 typeNameOfMemberNamed:@"level" on:b] ?: @"?"];
                for (NSString *tn in @[@"Number", @"Value", @"Add"]) {
                    void *t = [XYZI2 getObjectMember:b names:@[tn] used:NULL];
                    if (!t) {
                        [out appendFormat:@"    %@ = (null)\n", tn];
                        continue;
                    }
                    NSString *tcn = [XYZI2 classNameOf:t];
                    BOOL isArr = [XYZI2 isArrayObject:t];
                    int32_t alen = isArr ? [XYZI2 arrayLength:t] : -1;
                    [out appendFormat:@"    %@ class=%@ isArray=%d len=%d", tn, tcn, isArr, alen];
                    if (isArr && alen > 0 && [tcn containsString:@"Int32[]"]) {
                        int32_t v0 = 0, v1 = 0;
                        [XYZI2 int32ArrayElement:t index:0 value:&v0];
                        if (alen > 1) [XYZI2 int32ArrayElement:t index:1 value:&v1];
                        [out appendFormat:@" first=[%d,%d]", v0, v1];
                    }
                    [out appendString:@"\n"];
                }
                }
        }
        [out appendFormat:@"badge stats: count=%d read=%d min=%d max=%d zero=%d twelve=%d over12=%d dupIDs=%d\n",
                          bc, nread, nread ? mn : 0, nread ? mx : 0, nzero, n12, nover, dup];
    }
    XYZTraceC("diag: badge done");

    // ---- 3. Battle ---------------------------------------------------------
    XYZTraceC("diag: battle begin");
    [out appendString:@"\n## 3. Battle\n"];
    void *gmClass = OXAdvCls(@"game_mgr");
    [out appendFormat:@"GameManager class=%p\n%@", gmClass, [XYZI2 classSummary:gmClass]];
    NSString *stUsed = nil;
    void *gm = [XYZI2 staticMemberOfClass:gmClass
                                    names:@[@"Self", @"self", @"Instance", @"instance"]
                                     used:&stUsed];
    [out appendFormat:@"GameManager static via=%@ obj=%p\n", stUsed ?: @"(none)", gm];
    if (!gm) {
        void *gm2 = [XYZI2 instanceOfClass:gmClass];
        [out appendFormat:@"GameManager instanceOfClass=%p\n", gm2];
        gm = gm2;
    }
    void *holderClass = OXAdvCls(@"utral_mgr_util");
    NSString *uiUsed = nil;
    void *uiMgr = [XYZI2 staticMemberOfClass:holderClass
                                       names:@[@"UImanagerMgr", @"UIManagerMgr", @"UIManager"]
                                        used:&uiUsed];
    [out appendFormat:@"MgrUtil.UImanagerMgr via=%@ obj=%p class=%@\n",
                      uiUsed ?: @"(none)", uiMgr, [XYZI2 classNameOf:uiMgr]];
    if (gm) {
        int32_t gs = 0, gt = 0, tm = 0, cl = 0, iig = 0, il = 0, nbs = 0;
        NSString *u1 = nil;
        [XYZI2 readIntMember:gm names:@[@"gamestate", @"GameState", @"gameState"] value:&gs used:&u1];
        [XYZI2 readIntMember:gm names:@[@"gameType", @"GameType"] value:&gt used:NULL];
        [XYZI2 readIntMember:gm names:@[@"tollgateMode", @"TollgateMode", @"mode"] value:&tm used:NULL];
        [XYZI2 readIntMember:gm names:@[@"CurrentLevel", @"levelId"] value:&cl used:NULL];
        [XYZI2 readIntMember:gm names:@[@"isInGame", @"IsInGame"] value:&iig used:NULL];
        [XYZI2 readIntMember:gm names:@[@"isLoading", @"IsLoading"] value:&il used:NULL];
        [XYZI2 readIntMember:gm names:@[@"netBattleStart", @"NetBattleStart"] value:&nbs used:NULL];
        [out appendFormat:@"gm fields: gamestate=%d(%@) gameType=%d tollgateMode=%d CurrentLevel=%d isInGame=%d isLoading=%d netBattleStart=%d\n",
                          gs, u1 ?: @"?", gt, tm, cl, iig, il, nbs];
        void *ni = [XYZI2 getObjectMember:gm names:@[@"netInfos", @"NetInfos"] used:NULL];
        [out appendFormat:@"gm netInfos=%p class=%@ count=%d\n", ni,
                          [XYZI2 classNameOf:ni], [XYZI2 listCount:ni]];
        void *cp1 = [XYZI2 getObjectMember:gm names:@[@"curPlayer", @"CurPlayer"] used:NULL];
        [out appendFormat:@"gm curPlayer=%p class=%@\n", cp1, [XYZI2 classNameOf:cp1]];
        void *lm1 = [XYZI2 getObjectMember:gm names:@[@"LevelManger", @"LevelManager"] used:NULL];
        [out appendFormat:@"gm LevelManger=%p class=%@\n", lm1, [XYZI2 classNameOf:lm1]];
    }
    void *pmClass = OXAdvCls(@"player_mgr_alt");
    NSString *pmUsed = nil;
    void *pmSelf = [XYZI2 staticMemberOfClass:pmClass
                                        names:@[@"Self", @"self", @"Instance", @"instance"]
                                         used:&pmUsed];
    int32_t pmState = 0, pmTypes = 0;
    [XYZI2 readStaticIntOfClass:pmClass names:@[@"gamestate", @"GameState"] value:&pmState used:NULL];
    [XYZI2 readStaticIntOfClass:pmClass names:@[@"gameType", @"GameType"] value:&pmTypes used:NULL];
    [out appendFormat:@"PlayerManager class=%p staticSelf=%p via=%@ gamestate=%d gameType=%d\n",
                      pmClass, pmSelf, pmUsed ?: @"(none)", pmState, pmTypes];
    if (pmSelf) {
        void *cp2 = [XYZI2 getObjectMember:pmSelf names:@[@"curPlayer", @"CurPlayer"] used:NULL];
        [out appendFormat:@"  PlayerManager.curPlayer=%p class=%@\n", cp2, [XYZI2 classNameOf:cp2]];
    }
    NSString *cpUsed = nil;
    void *pmCur = [XYZI2 staticMemberOfClass:pmClass names:@[@"curPlayer", @"CurPlayer"] used:&cpUsed];
    [out appendFormat:@"PlayerManager.curPlayer static via=%@ obj=%p class=%@\n",
                      cpUsed ?: @"(none)", pmCur, [XYZI2 classNameOf:pmCur]];
    void *lmClass = OXAdvCls(@"level_mgr");
    NSString *lmUsed = nil;
    void *lmSelf = [XYZI2 staticMemberOfClass:lmClass
                                        names:@[@"Self", @"self", @"Instance", @"instance"]
                                         used:&lmUsed];
    [out appendFormat:@"LevelManger class=%p staticSelf=%p via=%@\n",
                      lmClass, lmSelf, lmUsed ?: @"(none)"];
    void *pd = [self playerDataFromManager:playerMgr];
    int32_t maxScene = 0;
    [XYZI2 readIntMember:pd names:@[@"MaxScene", @"maxScene"] value:&maxScene used:NULL];
    [out appendFormat:@"PlayerData.MaxScene=%d\n", maxScene];
    [out appendFormat:@"GameManager.GameWin/0: %@\n", [XYZI2 signatureOf:gmClass method:"GameWin" argc:0]];
    [out appendFormat:@"LevelManger.GameWin/0: %@\n", [XYZI2 signatureOf:lmClass method:"GameWin" argc:0]];
    XYZTraceC("diag: battle done");

    // ---- 4. PlayerData / Degree --------------------------------------------
    XYZTraceC("diag: degree begin");
    [out appendString:@"\n## 4. PlayerData / Degree\n"];
    void *pdClass = OXAdvCls(@"player_data");
    [out appendFormat:@"PlayerData class=%p\n%@", pdClass, [XYZI2 fieldsSummary:pdClass]];
    if (pd) {
        [out appendFormat:@"PlayerData object=%p class=%@\n%@", pd, [XYZI2 classNameOf:pd],
                          [XYZI2 valuesSummaryFor:pd class:XYZAdvObjectClass(pd)]];
        for (NSString *fn in @[@"DegreeLevel", @"DegreeNumber", @"PlayerName", @"MaxScene", @"MaxLevel"]) {
            [out appendFormat:@"  PlayerData.%@ type=%@\n", fn,
                              [XYZI2 typeNameOfMemberNamed:fn on:pd] ?: @"(none)"];
        }
    }
    void *pdmClass = OXAdvCls(@"player_mgr");
    [out appendFormat:@"\nPlayerDataManager class=%p\n", pdmClass];
    [out appendFormat:@"  SavePlayerData on PlayerDataManager/0: %@\n",
                      [XYZI2 signatureWithNamesOf:pdmClass method:"SavePlayerData" argc:0]];
    [out appendFormat:@"  SavePlayerData on PlayerData/0: %@\n",
                      [XYZI2 signatureWithNamesOf:pdClass method:"SavePlayerData" argc:0]];
    for (NSString *frag in @[@"Degree", @"Reward", @"Claim"]) {
        NSArray<NSString *> *ns = [XYZI2 methodNamesOfClass:pdmClass containing:frag];
        [out appendFormat:@"  PlayerDataManager methods containing %@ (%lu):\n",
                          frag, (unsigned long)ns.count];
        NSInteger lim = MIN((NSInteger)ns.count, 40);
        for (NSInteger i = 0; i < lim; i++) [out appendFormat:@"    %@\n", ns[i]];
    }
    XYZTraceC("diag: degree done");

    // ---- 5. Stage / 关卡 ---------------------------------------------------
    XYZTraceC("diag: stage begin");
    [out appendString:@"\n## 5. Stage(关卡)\n"];
    int32_t sceneV = 0, eliteV = 0, crazyV = 0, maxSceneV = 0, maxLevelV = 0;
    if (pd) {
        [XYZI2 readIntMember:pd names:@[@"Scene"] value:&sceneV used:NULL];
        [XYZI2 readIntMember:pd names:@[@"EliteScene"] value:&eliteV used:NULL];
        [XYZI2 readIntMember:pd names:@[@"CrazyScene"] value:&crazyV used:NULL];
        [XYZI2 readIntMember:pd names:@[@"MaxScene"] value:&maxSceneV used:NULL];
        [XYZI2 readIntMember:pd names:@[@"MaxLevel"] value:&maxLevelV used:NULL];
    }
    [out appendFormat:@"PlayerData Scene=%d EliteScene=%d CrazyScene=%d MaxScene=%d MaxLevel=%d\n",
                      sceneV, eliteV, crazyV, maxSceneV, maxLevelV];
    [out appendFormat:@"PlayerDataManager fields:\n%@", [XYZI2 fieldsSummary:pdmClass]];
    for (int argc = 0; argc <= 3; argc++) {
        [out appendFormat:@"  setCurrentMaxLevel/%d: %@\n", argc,
                          [XYZI2 signatureWithNamesOf:pdmClass method:"setCurrentMaxLevel" argc:argc]];
        [out appendFormat:@"  setLevelStar/%d: %@\n", argc,
                          [XYZI2 signatureWithNamesOf:pdmClass method:"setLevelStar" argc:argc]];
    }
    for (int argc = 0; argc <= 1; argc++) {
        [out appendFormat:@"  SaveLevelStars/%d: %@\n", argc,
                          [XYZI2 signatureWithNamesOf:pdmClass method:"SaveLevelStars" argc:argc]];
        [out appendFormat:@"  ResetGateInfo/%d: %@\n", argc,
                          [XYZI2 signatureWithNamesOf:pdmClass method:"ResetGateInfo" argc:argc]];
    }
    for (NSString *frag in @[@"LevelStar", @"Scene", @"Gate", @"Tollgate"]) {
        NSArray<NSString *> *ns = [XYZI2 methodNamesOfClass:pdmClass containing:frag];
        [out appendFormat:@"  PlayerDataManager methods containing %@ (%lu):\n", frag, (unsigned long)ns.count];
        NSInteger lim = MIN((NSInteger)ns.count, 40);
        for (NSInteger i = 0; i < lim; i++) [out appendFormat:@"    %@\n", ns[i]];
    }
    void *mapClass = OXAdvCls(@"map_mgr");
    [out appendFormat:@"\nMapDataManager class=%p\n%@", mapClass, [XYZI2 classSummary:mapClass]];
    void *mapMgr = OXAdvMgr(@"map", @"map_mgr");
    [out appendFormat:@"MapDataManager object=%p class=%@\n", mapMgr, [XYZI2 classNameOf:mapMgr]];
    if (mapMgr) {
        void *md = [XYZI2 getObjectMember:mapMgr names:@[@"MapDatas", @"mapDatas"] used:NULL];
        [out appendFormat:@"MapDatas class=%@ count=%d\n", [XYZI2 classNameOf:md], [XYZI2 listCount:md]];
    }
    XYZTraceC("diag: stage done");

    // ---- 6. Request filter -------------------------------------------------
    [out appendString:@"\n## 6. RequestFilter\n"];
    [out appendFormat:@"enabled=%d\n%@\n", [XYZRequestFilter isEnabled], [XYZRequestFilter statusSummary]];

    // ---- 7. EquipWriteProbe (M1b-0, zero-write) ---------------------------
    {
        [out appendString:@"\n## 7. EquipWriteProbe\n"];
        [out appendString:@"(M1b-0 零写入探针：只读元数据/内存 + 白名单静态纯函数)\n"];
        NSMutableString *probe = [NSMutableString string];
        void *probeMgr = [self equipmentManager];
        void *probeList = [self equipmentListObject];
        void *probeRoleList = [self roleListFrom:roleMgr
                                            klass:OXAdvCls(@"role_mgr")
                                             used:NULL];
        XYZAdvAppendEquipWriteProbe(probe, probeMgr, probeList, roleMgr, probeRoleList);
        if (probe.length > 18000) {
            [out appendFormat:@"(probe chars=%lu, truncated middle)\n", (unsigned long)probe.length];
            [out appendString:[probe substringToIndex:15000]];
            [out appendString:@"\n...(## 7 middle truncated)...\n"];
            [out appendString:[probe substringFromIndex:probe.length - 2700]];
        } else {
            [out appendString:probe];
        }
        [out appendFormat:@"(probeEnd chars=%lu)\n", (unsigned long)probe.length];
    }

    // ---- 8. EquipAttrProbe (extra read-only stats-source probe) ------------
    XYZTraceC("diag: attrprobe begin");
    {
        NSMutableString *ap = [NSMutableString string];
        XYZAdvAppendEquipAttrProbe(ap, [self equipmentManager], [self equipmentListObject]);
        if (ap.length > 16000) {
            [out appendString:[ap substringToIndex:13000]];
            [out appendString:@"\n...(## 8 middle truncated)...\n"];
            [out appendString:[ap substringFromIndex:ap.length - 2800]];
        } else {
            [out appendString:ap];
        }
        [out appendFormat:@"(attrEnd chars=%lu)\n", (unsigned long)ap.length];
    }
    XYZTraceC("diag: attrprobe done");

    XYZTraceC("diag: attrprobe2 begin");
    {
        NSMutableString *ap2 = [NSMutableString string];
        XYZAdvAppendEquipAttrProbe2(ap2, [self equipmentManager], [self equipmentListObject]);
        [out appendString:ap2];
    }
    XYZTraceC("diag: attrprobe2 done");

    XYZTraceC("diag: attrexp begin");
    {
        NSMutableString *ex = [NSMutableString string];
        XYZAdvAppendEquipAttrExperiment(ex, [self equipmentManager], [self equipmentListObject]);
        if (ex.length > 11000) {
            [out appendFormat:@"(experiment chars=%lu, truncated middle)\n", (unsigned long)ex.length];
            [out appendString:[ex substringToIndex:7500]];
            [out appendString:@"\n...(## 10 middle truncated)...\n"];
            [out appendString:[ex substringFromIndex:ex.length - 3000]];
        } else {
            [out appendString:ex];
        }
    }
    XYZTraceC("diag: attrexp done");

    XYZTraceC("diag: persist begin");
    {
        NSMutableString *pp = [NSMutableString string];
        XYZAdvAppendEquipPersistenceProbe(pp, [self equipmentManager], [self equipmentListObject]);
        if (pp.length > 10000) {
            [out appendFormat:@"(persist chars=%lu, truncated middle)\n", (unsigned long)pp.length];
            [out appendString:[pp substringToIndex:7000]];
            [out appendString:@"\n...(## 11 middle truncated)...\n"];
            [out appendString:[pp substringFromIndex:pp.length - 3000]];
        } else {
            [out appendString:pp];
        }
    }
    XYZTraceC("diag: persist done");

    XYZTraceC("diag: deep begin");
    {
        NSMutableString *dp = [NSMutableString string];
        XYZAdvAppendEquipDeepProbe(dp, [self equipmentManager], [self equipmentListObject]);
        if (dp.length > 14000) {
            [out appendFormat:@"(deep chars=%lu, truncated middle)\n", (unsigned long)dp.length];
            [out appendString:[dp substringToIndex:10000]];
            [out appendString:@"\n...(## 12 middle truncated)...\n"];
            [out appendString:[dp substringFromIndex:dp.length - 3000]];
        } else {
            [out appendString:dp];
        }
    }
    XYZTraceC("diag: deep done");

    XYZTraceC("diag: saveprobe begin");
    {
        NSMutableString *sp = [NSMutableString string];
        XYZAdvAppendEquipSaveProbe(sp, [self equipmentManager], [self equipmentListObject]);
        if (sp.length > 14000) {
            [out appendFormat:@"(saveProbe chars=%lu, truncated middle)\n", (unsigned long)sp.length];
            [out appendString:[sp substringToIndex:10000]];
            [out appendString:@"\n...(## 13 middle truncated)...\n"];
            [out appendString:[sp substringFromIndex:sp.length - 3000]];
        } else {
            [out appendString:sp];
        }
    }
    XYZTraceC("diag: saveprobe done");

    [out appendString:@"\n## 40. v40.0.94 feature api (compact)\n"];
    @try { [out appendString:[self featureDiagnosticsCompact]]; } @catch (__unused NSException *e) { [out appendString:@"feature diagnostics exception\n"]; }

    [out appendFormat:@"popupGuard: enabled=%d status=%@\n",
                      gXYZPopupGuardEnabled ? 1 : 0, [self popupGuardStatusSummary]];
    if (gXYZPopupGuardLastFailure.length) {
        [out appendFormat:@"popupGuardLastFailure: %@\n", gXYZPopupGuardLastFailure];
    }

    XYZTraceC("diag: end");
    return out;
}
#pragma mark - Card backend (v41.0.2, mirrors 升级.dylib DMGCard module)

// Process-local card state. Mirrors the reference DMGCard static flags:
// _CardWriting / _CBatchRunning / _CSaveUncertain are sticky until restart
// (SaveUncertain is never cleared), CardError is the last failure message.
static NSString *XYZAdvCardLastError = nil;
static BOOL XYZAdvCardWriting = NO;
static BOOL XYZAdvCardBatchRunning = NO;
static BOOL XYZAdvCardBatchCancelled = NO;
static BOOL XYZAdvCardSaveUncertain = NO;
static NSUInteger XYZAdvCardBatchIndex = 0;
static NSArray<NSString *> *XYZAdvCardBatchUIDs = nil;
static NSMutableArray<NSDictionary *> *XYZAdvCardBatchResults = nil;
static void (^XYZAdvCardBatchProgress)(NSDictionary *) = nil;
static void (^XYZAdvCardBatchCompletion)(NSDictionary *) = nil;

static NSError *XYZAdvCardFail(NSString *msg) {
    NSString *m = msg.length ? msg : @"卡牌操作未完成";
    XYZAdvCardLastError = [m copy];
    XYZTrace(@"[card] FAIL %@", m);
    return XYZAdvError(m);
}

static void XYZAdvCardClearError(void) {
    XYZAdvCardLastError = nil;
}

static NSArray<NSString *> *XYZAdvCardStatNames(void) {
    // Delivered via Plan B advanced vault; index i maps to catalog attr ID i+1.
    return [[XYZConfigVault shared] advArrayForKey:@"card_stats"];
}

static BOOL XYZAdvCardIsDecimalDigits(NSString *s) {
    if (![s isKindOfClass:[NSString class]] || s.length == 0) return NO;
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (c < '0' || c > '9') return NO;
    }
    return YES;
}

static void *XYZAdvCardClass(void) {
    return OXAdvCls(@"card_mgr");
}

static void *XYZAdvCardManagerRef(void) {
    return OXAdvMgr(@"card", @"card_mgr");
}

static void *XYZAdvCardSaveManagerRef(void) {
    return OXAdvMgr(@"save", @"save_datas");
}

static void *XYZAdvCardSkillManagerRef(void) {
    return OXAdvMgr(@"skill", @"skill_mgr");
}

static void *XYZAdvCardDataManagerRef(void) {
    return OXAdvMgr(@"data", @"data_mgr");
}

static BOOL XYZAdvCardReadIntField(void *obj, NSString *field, int32_t *out) {
    if (out) *out = 0;
    if (!obj || field.length == 0) return NO;
    return [XYZI2 readIntMember:obj names:@[field] value:out used:NULL];
}

static BOOL XYZAdvCardReadFloatField(void *obj, NSString *field, float *out) {
    if (out) *out = 0;
    if (!obj || field.length == 0) return NO;
    return [XYZI2 readFloatMember:obj names:@[field] value:out used:NULL];
}

static NSString *XYZAdvCardStringField(void *obj, NSString *field) {
    if (!obj || field.length == 0) return nil;
    if (![XYZI2 fieldNamed:field.UTF8String onClass:XYZAdvObjectClass(obj)]) return nil;
    void *v = [XYZI2 fieldObjectNamed:field on:obj];
    if (!v) return @"";
    return [XYZI2 stringFromIl2Cpp:v] ?: @"";
}

static void *XYZAdvCardListField(void *obj, NSString *field, NSString *classFrag) {
    if (!obj || field.length == 0) return NULL;
    void *v = [XYZI2 fieldObjectNamed:field on:obj];
    if (!v) return NULL;
    NSString *cn = [XYZI2 typeNameOf:v] ?: @"";
    if (![cn containsString:@"List"] || (classFrag.length && ![cn containsString:classFrag])) return NULL;
    return v;
}

static BOOL XYZAdvCardListItemsValidEx(void *list, NSString *elementClass, NSString *listFrag,
                                       BOOL allowEmpty, int32_t maxCount, int32_t *outCount,
                                       NSString **why) {
    if (outCount) *outCount = 0;
    if (why) *why = nil;
    if (!list) { if (why) *why = @"列表为空"; return NO; }
    NSString *cn = [XYZI2 typeNameOf:list] ?: @"";
    if (![cn containsString:@"List"] || (listFrag.length && ![cn containsString:listFrag])) {
        if (why) *why = [NSString stringWithFormat:@"列表类型不符（%@）", cn];
        return NO;
    }
    int32_t n = [XYZI2 listCount:list];
    if (n < 0 || n > maxCount) {
        if (why) *why = [NSString stringWithFormat:@"列表数量异常（%d）", n];
        return NO;
    }
    for (int32_t i = 0; i < n; i++) {
        void *it = [XYZI2 listItem:list index:i];
        if (!it) {
            if (allowEmpty) continue;
            if (why) *why = [NSString stringWithFormat:@"列表项 %d 为空", i];
            return NO;
        }
        NSString *en = [XYZI2 classNameOf:it] ?: @"";
        if (![en isEqualToString:elementClass]) {
            if (why) *why = [NSString stringWithFormat:@"列表项 %d 类型不符（%@）", i, en];
            return NO;
        }
    }
    if (outCount) *outCount = n;
    return YES;
}

static BOOL XYZAdvCardListItemsValid(void *list, NSString *elementClass, NSString *listFrag,
                                     int32_t maxCount, int32_t *outCount, NSString **why) {
    return XYZAdvCardListItemsValidEx(list, elementClass, listFrag, NO, maxCount, outCount, why);
}

static NSArray<NSNumber *> *XYZAdvCardWrapPtr(void *ptr) {
    return ptr ? @[@((unsigned long long)(uintptr_t)ptr)] : @[];
}

static BOOL XYZAdvCardPtrInNumbers(void *ptr, NSArray<NSNumber *> *nums) {
    if (!ptr) return NO;
    for (NSNumber *n in nums) {
        if ((void *)(uintptr_t)n.unsignedLongLongValue == ptr) return YES;
    }
    return NO;
}

static NSString *XYZAdvCardUidOf(void *card, NSString **why) {
    if (why) *why = nil;
    if (!card) { if (why) *why = @"对象为空"; return nil; }
    int64_t uid = 0;
    if (![XYZI2 readInt64Member:card names:@[@"UniqueId"] value:&uid used:NULL] || uid <= 0) {
        if (why) *why = @"UniqueId 读取失败或非正";
        return nil;
    }
    return [NSString stringWithFormat:@"%lld", uid];
}

static void *XYZAdvCardInvokeInstance(void *obj, const char *method, NSString *ret,
                                      NSArray<NSString *> *ptypes, void **params,
                                      NSString **why) {
    if (why) *why = nil;
    void *klass = XYZAdvObjectClass(obj);
    if (!obj || !klass) { if (why) *why = @"对象或类为空"; return NULL; }
    void *exc = NULL;
    NSString *w = nil;
    void *r = XYZAdvInvokeExact(obj, klass, method, ret, ptypes, params, &exc, &w);
    if (exc || w) {
        if (why) *why = w ?: @"游戏方法抛出异常";
        return NULL;
    }
    return r;
}

// Returns a validated CardAttribute snapshot dict with the exact reference keys
// ID, Type, Value, Probability, ValueMax, key, name.
static NSDictionary *XYZAdvCardAttributeDict(void *attr, NSString **why) {
    if (why) *why = nil;
    if (!attr) { if (why) *why = @"词条对象为空"; return nil; }
    int32_t aid = 0, type = 0, prob = 0;
    float value = 0, valueMax = 0;
    if (!XYZAdvCardReadIntField(attr, @"ID", &aid)) { if (why) *why = @"ID 读取失败"; return nil; }
    if (!XYZAdvCardReadIntField(attr, @"Type", &type)) { if (why) *why = @"Type 读取失败"; return nil; }
    if (!XYZAdvCardReadFloatField(attr, @"Value", &value)) { if (why) *why = @"Value 读取失败"; return nil; }
    if (!XYZAdvCardReadIntField(attr, @"Probability", &prob)) { if (why) *why = @"Probability 读取失败"; return nil; }
    if (!XYZAdvCardReadFloatField(attr, @"ValueMax", &valueMax)) { if (why) *why = @"ValueMax 读取失败"; return nil; }
    NSString *key = XYZAdvCardStringField(attr, @"Attribute");
    if (key.length == 0) { if (why) *why = @"属性 key 读取失败"; return nil; }
    NSString *name = nil;
    void *cls = XYZAdvObjectClass(attr);
    if (cls && XYZAdvMethodContract(cls, "get_LAttribute", @[], @"System.String", NO)) {
        NSString *w = nil;
        void *r = XYZAdvCardInvokeInstance(attr, "get_LAttribute", @"System.String", @[], NULL, &w);
        if (!w && r) name = [XYZI2 stringFromIl2Cpp:r];
    }
    if (name.length == 0) name = key;
    if (name.length == 0) { if (why) *why = @"属性名称读取失败"; return nil; }
    return @{
        @"ID": @(aid),
        @"Type": @(type),
        @"Value": @(value),
        @"Probability": @(prob),
        @"ValueMax": @(valueMax),
        @"key": key,
        @"name": name,
    };
}

static NSString *XYZAdvCardAttributeNameForID(NSDictionary *catalog, int32_t aid) {
    NSDictionary *d = catalog[@(aid)];
    NSString *n = d[@"name"];
    return n.length ? n : [NSString stringWithFormat:@"ID %d", aid];
}

// Reads DataManager.CardAttributes (List<CardAttribute>) into ID -> snapshot dict.
// Keeps the managed object pointers in outPtrs (NSNumber) for identity checks.
static NSMutableDictionary *XYZAdvCardCatalog(NSString **why, NSMutableArray<NSNumber *> * _Nullable * _Nullable outPtrs) {
    if (why) *why = nil;
    if (outPtrs) *outPtrs = nil;
    NSMutableDictionary *catalog = [NSMutableDictionary dictionary];
    NSMutableArray<NSNumber *> *ptrs = [NSMutableArray array];

    void *list = NULL;
    void *dm = XYZAdvCardDataManagerRef();
    if (dm) list = [XYZI2 getObjectMember:dm names:@[@"CardAttributes"] used:NULL];
    if (!list) {
        void *dmClass = OXAdvCls(@"data_mgr");
        if (dmClass) list = [XYZI2 staticMemberOfClass:dmClass names:@[@"CardAttributes"] used:NULL];
    }
    NSString *cn = list ? ([XYZI2 typeNameOf:list] ?: @"") : @"";
    if (!list || ![cn containsString:@"List"] || ![cn containsString:@"CardAttribute"]) {
        if (why) {
            *why = list
                ? [NSString stringWithFormat:@"DataManager.CardAttributes 类型不符（%@）", cn]
                : @"DataManager.CardAttributes 真实配置不可用";
        }
        return nil;
    }
    int32_t n = [XYZI2 listCount:list];
    if (n <= 0 || n > 50000) {
        if (why) *why = @"DataManager.CardAttributes 数量异常";
        return nil;
    }
    for (int32_t i = 0; i < n; i++) {
        void *it = [XYZI2 listItem:list index:i];
        if (!it || ![[XYZI2 classNameOf:it] isEqualToString:@"CardAttribute"]) {
            if (why) *why = [NSString stringWithFormat:@"CardAttributes[%d] 类型不符", i];
            return nil;
        }
        NSString *w = nil;
        NSDictionary *d = XYZAdvCardAttributeDict(it, &w);
        if (!d) {
            if (why) *why = [NSString stringWithFormat:@"配置行读取失败：%@", w ?: @"?"];
            return nil;
        }
        int32_t aid = [d[@"ID"] intValue];
        if (aid <= 0 || catalog[@(aid)]) {
            if (why) *why = @"配置行 ID 无效或重复";
            return nil;
        }
        catalog[@(aid)] = d;
        [ptrs addObject:@((unsigned long long)(uintptr_t)it)];
    }
    if (outPtrs) *outPtrs = ptrs;
    return catalog;
}

static void *XYZAdvCardTemplates(NSString **why) {
    if (why) *why = nil;
    void *dmClass = OXAdvCls(@"data_mgr");
    if (!dmClass) { if (why) *why = @"DataManager 类缺失"; return NULL; }
    void *list = [XYZI2 staticMemberOfClass:dmClass names:@[@"Cards"] used:NULL];
    if (!list) {
        void *dm = XYZAdvCardDataManagerRef();
        if (dm) list = [XYZI2 getObjectMember:dm names:@[@"Cards"] used:NULL];
    }
    int32_t n = 0;
    if (!XYZAdvCardListItemsValid(list, @"CardData", @"CardData", 50000, &n, why)) return NULL;
    if (n <= 0) { if (why) *why = @"模板列表为空"; return NULL; }
    return list;
}

static NSArray<NSNumber *> *XYZAdvCardTemplatesAttrPtrs(void *templates, NSString **why) {
    if (why) *why = nil;
    NSMutableArray<NSNumber *> *ptrs = [NSMutableArray array];
    int32_t n = [XYZI2 listCount:templates];
    for (int32_t i = 0; i < n; i++) {
        void *tpl = [XYZI2 listItem:templates index:i];
        void *attrs = XYZAdvCardListField(tpl, @"Attribute", @"CardAttribute");
        if (!attrs) {
            if (why) *why = @"模板属性引用不可读";
            return nil;
        }
        int32_t an = [XYZI2 listCount:attrs];
        if (an < 0 || an > 50000) {
            if (why) *why = @"模板属性列表数量异常";
            return nil;
        }
        for (int32_t k = 0; k < an; k++) {
            void *a = [XYZI2 listItem:attrs index:k];
            if (a) [ptrs addObject:@((unsigned long long)(uintptr_t)a)];
        }
    }
    return ptrs;
}

static NSArray<NSNumber *> *XYZAdvCardAttrPtrs(void *attrList) {
    NSMutableArray<NSNumber *> *ptrs = [NSMutableArray array];
    int32_t n = [XYZI2 listCount:attrList];
    for (int32_t i = 0; i < n; i++) {
        void *a = [XYZI2 listItem:attrList index:i];
        if (a) [ptrs addObject:@((unsigned long long)(uintptr_t)a)];
    }
    return ptrs;
}

static NSArray<NSDictionary *> *XYZAdvCardAttrSnapshot(void *card, NSString **why) {
    if (why) *why = nil;
    void *list = XYZAdvCardListField(card, @"Attribute", @"CardAttribute");
    if (!list) { if (why) *why = @"Attribute 列表不可用"; return nil; }
    int32_t n = [XYZI2 listCount:list];
    if (n < 0 || n > 50000) { if (why) *why = @"Attribute 列表数量异常"; return nil; }
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    for (int32_t i = 0; i < n; i++) {
        void *a = [XYZI2 listItem:list index:i];
        if (!a || ![[XYZI2 classNameOf:a] isEqualToString:@"CardAttribute"]) {
            if (why) *why = [NSString stringWithFormat:@"词条 %d 类型不符", i];
            return nil;
        }
        NSString *w = nil;
        NSDictionary *d = XYZAdvCardAttributeDict(a, &w);
        if (!d) {
            if (why) *why = [NSString stringWithFormat:@"词条 %d 解码失败：%@", i, w ?: @"?"];
            return nil;
        }
        [out addObject:d];
    }
    return out;
}

// Full card state dictionary (reference _CQualityState keys).
static NSMutableDictionary *XYZAdvCardQualityState(void *card) {
    if (!card) return nil;
    NSString *uid = XYZAdvCardUidOf(card, NULL);
    if (uid.length == 0) return nil;
    NSArray<NSDictionary *> *attrs = XYZAdvCardAttrSnapshot(card, NULL);
    if (!attrs) return nil;
    NSString *name = XYZAdvCardStringField(card, @"name");
    NSString *icon = XYZAdvCardStringField(card, @"icon");
    if (!name) return nil;
    if (!icon) return nil;
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"uid"] = uid;
    d[@"name"] = name;
    d[@"icon"] = icon;
    d[@"attributes"] = attrs;
    NSArray<NSString *> *intKeys = @[@"id", @"HeroId", @"Quality", @"Skill", @"ExclusiveSkill"];
    for (NSString *k in intKeys) {
        int32_t v = 0;
        if (!XYZAdvCardReadIntField(card, k, &v)) return nil;
        d[k] = @(v);
    }
    for (NSString *k in XYZAdvCardStatNames()) {
        float v = 0;
        if (!XYZAdvCardReadFloatField(card, k, &v) || !isfinite(v)) return nil;
        d[k] = @((double)v);
    }
    if (![d[@"name"] isKindOfClass:[NSString class]]) return nil;
    return d;
}

static NSDictionary *XYZAdvCardLiveIdentity(void *card) {
    if (!card) return nil;
    int32_t idx = 0;
    if (!XYZAdvCardReadIntField(card, @"index", &idx)) return nil;
    void *attrList = XYZAdvCardListField(card, @"Attribute", @"CardAttribute");
    if (!attrList) return nil;
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"index"] = @(idx);
    d[@"Attribute"] = @((unsigned long long)(uintptr_t)attrList);
    for (NSString *key in @[@"cardSkill", @"exclusiveCardSkill"]) {
        void *v = [XYZI2 fieldObjectNamed:key on:card];
        if (v) {
            if (![[XYZI2 classNameOf:v] isEqualToString:@"SkillData"]) return nil;
            d[key] = @((unsigned long long)(uintptr_t)v);
        } else {
            d[key] = @0;
        }
    }
    return d;
}

static BOOL XYZAdvCardSkillsValid(void *card, NSDictionary *state) {
    if (!card || !state) return NO;
    for (NSString *field in @[@"cardSkill", @"exclusiveCardSkill"]) {
        NSString *tn = [XYZI2 typeNameOfMemberNamed:field on:card];
        if (!tn || ![tn containsString:@"SkillData"]) {
            // Missing declared field is tolerated only when the template skill
            // id is 0 and the object is nil.
            void *raw = [XYZI2 fieldObjectNamed:field on:card];
            NSString *stateKey = [field isEqualToString:@"cardSkill"] ? @"Skill" : @"ExclusiveSkill";
            int32_t want = [state[stateKey] intValue];
            if (want > 0) return NO;
            if (raw) return NO;
            continue;
        }
        void *raw = [XYZI2 fieldObjectNamed:field on:card];
        NSString *stateKey = [field isEqualToString:@"cardSkill"] ? @"Skill" : @"ExclusiveSkill";
        int32_t want = [state[stateKey] intValue];
        if (want <= 0) {
            if (raw) return NO;
            continue;
        }
        if (!raw) return NO;
        if (![[XYZI2 classNameOf:raw] isEqualToString:@"SkillData"]) return NO;
        int32_t sid = 0;
        if (!XYZAdvCardReadIntField(raw, @"ID", &sid) || sid != want) return NO;
        float lvl = 0;
        if (!XYZAdvCardReadFloatField(raw, @"Level", &lvl) || lvl != 1.0f) return NO;
    }
    return YES;
}

static BOOL XYZAdvCardPresetSkillsSame(void *oldCard, void *newCard) {
    if (!oldCard || !newCard) return NO;
    for (NSString *field in @[@"cardSkill", @"exclusiveCardSkill"]) {
        void *a = [XYZI2 fieldObjectNamed:field on:oldCard];
        void *b = [XYZI2 fieldObjectNamed:field on:newCard];
        if (a != b) return NO;
    }
    return YES;
}

static BOOL XYZAdvCardPresetSavedSkills(void *readCard, NSDictionary *expected) {
    if (!readCard || !expected) return NO;
    int32_t q = [expected[@"Quality"] intValue];
    if (q == 6) return XYZAdvCardSkillsValid(readCard, expected);
    for (NSString *field in @[@"cardSkill", @"exclusiveCardSkill"]) {
        if ([XYZI2 fieldObjectNamed:field on:readCard] != NULL) return NO;
    }
    return YES;
}

// Reference _CEquippedCards + _CUnequipped on get_CardEquipList.
static BOOL XYZAdvCardIsUnequipped(void *manager, void *card, NSString *uid, NSString **why) {
    if (why) *why = nil;
    if (!manager) { if (why) *why = @"装备卡牌列表读取失败（详见列表槽位日志）"; return NO; }
    void *list = XYZAdvCardInvokeInstance(manager, "get_CardEquipList",
                                          @"System.Collections.Generic.List<CardData>", @[], NULL, why);
    if (!list) {
        if (why && !*why) *why = @"装备卡牌列表读取失败（详见列表槽位日志）";
        return NO;
    }
    int32_t n = 0;
    NSString *w = nil;
    if (!XYZAdvCardListItemsValidEx(list, @"CardData", @"CardData", YES, 50000, &n, &w)) {
        if (why) *why = [NSString stringWithFormat:@"装备卡牌列表读取失败（%@）", w ?: @"?"];
        return NO;
    }
    for (int32_t i = 0; i < n; i++) {
        void *it = [XYZI2 listItem:list index:i];
        if (!it) continue; // empty slot allowed
        NSString *ituid = XYZAdvCardUidOf(it, NULL);
        if (ituid.length == 0) {
            if (why) *why = @"装备卡牌身份不明";
            return NO;
        }
        if ([ituid isEqualToString:uid] || it == card) {
            if (why) *why = @"请先卸下卡牌；此后端只保存背包卡牌";
            return NO;
        }
    }
    return YES;
}

// Reference _CFlashPool/_DMGFlashPool (rules delivered via Plan B advanced vault).
static int32_t XYZAdvCardFlashPool(int32_t cardId, int32_t heroId) {
    NSDictionary<NSString *, NSDictionary *> *rules = [[XYZConfigVault shared] advCardPoolRules];
    for (int32_t p = 1; p <= 3; p++) {
        NSDictionary *r = rules[[NSString stringWithFormat:@"%d", p]];
        if (![r isKindOfClass:[NSDictionary class]]) continue;
        int32_t cmin = [r[@"card_min"] intValue];
        int32_t cmax = [r[@"card_max"] intValue];
        BOOL needHero = [r[@"need_hero"] boolValue];
        if (cardId >= cmin && cardId <= cmax && (needHero ? (heroId > 0) : (heroId == 0))) {
            return p;
        }
    }
    return 0;
}

static BOOL XYZAdvCardFlashAllowed(int32_t pool, int32_t attrID) {
    NSDictionary<NSString *, NSDictionary *> *rules = [[XYZConfigVault shared] advCardPoolRules];
    NSDictionary *r = rules[[NSString stringWithFormat:@"%d", pool]];
    if (![r isKindOfClass:[NSDictionary class]]) return NO;
    return attrID >= [r[@"min_id"] intValue] && attrID <= [r[@"max_id"] intValue];
}

static BOOL XYZAdvCardFlashValue(double value, double minV, double maxV) {
    if (!isfinite(value) || !isfinite(minV) || !isfinite(maxV)) return NO;
    if (minV > maxV) return NO;
    if (value < minV) return NO;
    return value <= maxV;
}

static NSDictionary *XYZAdvCardFlashWire(void *card) {
    if (!card) return nil;
    void *gsClass = OXAdvCls(@"goods_save");
    if (!gsClass) return nil;
    if (!XYZAdvMethodContract(gsClass, ".ctor", @[], @"System.Void", NO)) return nil;
    void *gs = [XYZI2 newObjectOfClass:gsClass];
    if (!gs) return nil;
    void *exc = NULL;
    NSString *why = nil;
    XYZAdvInvokeExact(gs, gsClass, ".ctor", @"System.Void", @[], NULL, &exc, &why);
    if (exc || why) return nil;
    void *wireClass = OXAdvCls(@"wire_state");
    if (!wireClass) return nil;
    if (!XYZAdvMethodContract(wireClass, "Apply", @[@"System.Object", @"GoodsSaveData"], @"System.Void", YES)) return nil;
    void *params[2] = { card, gs };
    exc = NULL; why = nil;
    XYZAdvInvokeExact(NULL, wireClass, "Apply", @"System.Void",
                      @[@"System.Object", @"GoodsSaveData"], params, &exc, &why);
    if (exc || why) return nil;
    int32_t num = 0, level = 0;
    if (!XYZAdvCardReadIntField(gs, @"Num", &num)) return nil;
    if (!XYZAdvCardReadIntField(gs, @"Level", &level)) return nil;
    return @{@"Num": @(num), @"Level": @(level)};
}

static BOOL XYZAdvCardFlashRegisterWire(void *card, NSDictionary *wire, NSString **why) {
    if (why) *why = nil;
    if (!card || ![wire isKindOfClass:[NSDictionary class]]) {
        if (why) *why = @"缺少线状态";
        return NO;
    }
    void *wireClass = OXAdvCls(@"wire_state");
    if (!wireClass) { if (why) *why = @"WireState 缺失"; return NO; }
    if (!XYZAdvMethodContract(wireClass, "Register",
                              @[@"System.Object", @"System.Int32", @"System.Int32"],
                              @"System.Void", YES)) {
        if (why) *why = @"Register 精确签名缺失";
        return NO;
    }
    int32_t num = [wire[@"Num"] intValue];
    int32_t level = [wire[@"Level"] intValue];
    void *params[3] = { card, &num, &level };
    void *exc = NULL;
    NSString *w = nil;
    XYZAdvInvokeExact(NULL, wireClass, "Register", @"System.Void",
                      @[@"System.Object", @"System.Int32", @"System.Int32"], params, &exc, &w);
    if (exc || w) { if (why) *why = w ?: @"Register 异常"; return NO; }
    NSDictionary *after = XYZAdvCardFlashWire(card);
    if (![after isEqual:wire]) { if (why) *why = @"线状态回读不一致"; return NO; }
    return YES;
}

// Reference _CFlashClone: CardData.MemberwiseClone -> class-checked CardData.
static void *XYZAdvCardClone(void *card, NSString **why) {
    if (why) *why = nil;
    if (!card) { if (why) *why = @"卡牌为空"; return NULL; }
    NSString *w = nil;
    void *clone = XYZAdvCardInvokeInstance(card, "MemberwiseClone", @"System.Object", @[], NULL, &w);
    if (!clone || w) { if (why) *why = w ?: @"MemberwiseClone 失败"; return NULL; }
    if (![[XYZI2 classNameOf:clone] isEqualToString:@"CardData"] || clone == card) {
        if (why) *why = @"克隆类型不符或与原对象相同";
        return NULL;
    }
    return clone;
}

static NSString *XYZAdvCardBackupsDirectory(void) {
    NSArray<NSString *> *dirs =
        NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *base = dirs.firstObject ?: NSTemporaryDirectory();
    return [base stringByAppendingPathComponent:@"DMGCardBackups"];
}

static NSString *XYZAdvCardWriteBackup(NSString *prefix, NSString *uid, NSDictionary *payload, NSError **errOut) {
    NSString *dir = XYZAdvCardBackupsDirectory();
    NSError *err = nil;
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:&err]) {
        if (errOut) *errOut = err;
        return nil;
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:payload ?: @{}
                                                   options:NSJSONWritingPrettyPrinted error:&err];
    if (!data) { if (errOut) *errOut = err; return nil; }
    NSString *uuid = [[NSUUID UUID] UUIDString];
    NSString *name = prefix.length
        ? [NSString stringWithFormat:@"%@-%@-%@.json", prefix, uid, uuid]
        : [NSString stringWithFormat:@"%@-%@.json", uid, uuid];
    NSString *path = [dir stringByAppendingPathComponent:name];
    if (![data writeToFile:path options:NSDataWritingAtomic error:&err]) {
        if (errOut) *errOut = err;
        return nil;
    }
    XYZTrace(@"[card] backup uid=%@ ok=1 path=%@", uid, path);
    return path;
}

static BOOL XYZAdvCardWriteInt(void *obj, NSString *field, int32_t value, NSString **why) {
    if (why) *why = nil;
    if (!obj || field.length == 0) { if (why) *why = @"参数为空"; return NO; }
    NSString *tn = [XYZI2 typeNameOfMemberNamed:field on:obj];
    if (tn.length == 0) { if (why) *why = [NSString stringWithFormat:@"字段 %@ 不存在", field]; return NO; }
    NSString *kind = nil, *rsn = nil;
    BOOL ok = NO;
    if ([tn containsString:@"ObscuredInt"]) {
        ok = [XYZI2 writeIntFieldRawExact:obj fieldName:field value:value kind:&kind reason:&rsn];
        if (!ok && ![kind containsString:@"restore-failed"]) {
            rsn = nil;
            ok = [XYZI2 writeIntMember:obj names:@[field] value:value used:NULL];
        }
    } else if ([tn containsString:@"Int32"] || [tn containsString:@"Boolean"]) {
        ok = [XYZI2 writeIntMember:obj names:@[field] value:value used:NULL];
    } else {
        rsn = [NSString stringWithFormat:@"字段 %@ 类型不支持（%@）", field, tn];
    }
    int32_t chk = 0;
    BOOL rd = ok && XYZAdvCardReadIntField(obj, field, &chk) && chk == value;
    if (!rd) {
        if (why) *why = rsn ?: [NSString stringWithFormat:@"字段 %@ 写入回读失败", field];
        return NO;
    }
    return YES;
}

static BOOL XYZAdvCardWriteFloat(void *obj, NSString *field, float value, NSString **why) {
    if (why) *why = nil;
    NSString *rsn = nil;
    if (![XYZI2 writeSingleFieldExact:obj name:field value:value reason:&rsn]) {
        if (why) *why = rsn ?: [NSString stringWithFormat:@"字段 %@ 写入失败", field];
        return NO;
    }
    return YES;
}

static BOOL XYZAdvCardSetAttributeList(void *card, void *newList, NSString **why) {
    if (why) *why = nil;
    if (!card || !newList) { if (why) *why = @"参数为空"; return NO; }
    void *cls = XYZAdvObjectClass(card);
    void *field = [XYZI2 fieldNamed:"Attribute" onClass:cls];
    if (!field) { if (why) *why = @"Attribute 字段不存在"; return NO; }
    if (([XYZI2 flagsOfField:field] & 0x10) != 0) { if (why) *why = @"Attribute 为静态字段"; return NO; }
    NSString *ftn = [XYZI2 typeNameOfFieldNamed:@"Attribute" onClass:cls] ?: @"";
    if (![ftn containsString:@"List"] || ![ftn containsString:@"CardAttribute"]) {
        if (why) *why = [NSString stringWithFormat:@"Attribute 字段类型不符（%@）", ftn];
        return NO;
    }
    if (![XYZI2 setObjectFieldExact:card field:@"Attribute" expectedType:@"List<CardAttribute>"
                               value:newList reason:why]) {
        return NO;
    }
    void *now = [XYZI2 fieldObjectNamed:@"Attribute" on:card];
    if (now != newList) { if (why) *why = @"Attribute 字段回读指针不一致"; return NO; }
    return YES;
}

static NSInteger XYZAdvCardListIndexOfPtr(void *list, void *ptr) {
    if (!list || !ptr) return -1;
    int32_t n = [XYZI2 listCount:list];
    for (int32_t i = 0; i < n; i++) {
        if ([XYZI2 listItem:list index:i] == ptr) return i;
    }
    return -1;
}

static void *XYZAdvCardFindInListByUID(void *list, NSString *uid, int32_t *outIndex, NSString **why) {
    if (why) *why = nil;
    if (outIndex) *outIndex = -1;
    int32_t n = [XYZI2 listCount:list];
    if (n < 0 || n > 50000) { if (why) *why = @"列表数量异常"; return NULL; }
    int matches = 0;
    void *found = NULL;
    int32_t foundIdx = -1;
    for (int32_t i = 0; i < n; i++) {
        void *it = [XYZI2 listItem:list index:i];
        if (!it) continue;
        NSString *u = XYZAdvCardUidOf(it, NULL);
        if (u.length == 0) { if (why) *why = @"UID 读取失败"; return NULL; }
        if ([u isEqualToString:uid]) {
            matches++;
            found = it;
            foundIdx = i;
        }
    }
    if (matches != 1) {
        if (why) *why = matches == 0 ? @"UID 不存在" : @"UID 不唯一";
        return NULL;
    }
    if (outIndex) *outIndex = foundIdx;
    return found;
}

static void *XYZAdvCardNewListCopyClass(void *oldList, NSString **why) {
    if (why) *why = nil;
    if (!oldList) { if (why) *why = @"旧列表为空"; return NULL; }
    void *listClass = XYZAdvObjectClass(oldList);
    NSString *cn = [XYZI2 typeNameOf:oldList] ?: @"";
    if (!listClass || ![cn containsString:@"List"] || ![cn containsString:@"CardAttribute"]) {
        if (why) *why = @"旧列表类型不符";
        return NULL;
    }
    if (!XYZAdvMethodContract(listClass, ".ctor", @[], @"System.Void", NO) ||
        !XYZAdvMethodContract(listClass, "Add", @[@"CardAttribute"], @"System.Void", NO)) {
        if (why) *why = @"原词条列表闭合泛型构造方法不可用";
        return NULL;
    }
    void *newList = [XYZI2 newObjectOfClass:listClass];
    if (!newList || newList == oldList) { if (why) *why = @"新列表对象构造失败"; return NULL; }
    void *exc = NULL;
    NSString *w = nil;
    XYZAdvInvokeExact(newList, listClass, ".ctor", @"System.Void", @[], NULL, &exc, &w);
    if (exc || w) { if (why) *why = w ?: @"列表 .ctor 异常"; return NULL; }
    return newList;
}

static BOOL XYZAdvCardListAddAttr(void *list, void *attr, NSString **why) {
    if (why) *why = nil;
    void *cls = XYZAdvObjectClass(list);
    void *params[1] = { attr };
    void *exc = NULL;
    NSString *w = nil;
    XYZAdvInvokeExact(list, cls, "Add", @"System.Void", @[@"CardAttribute"], params, &exc, &w);
    if (exc || w) { if (why) *why = w ?: @"Add 异常"; return NO; }
    return YES;
}

static void *XYZAdvCardCreateAttribute(void *manager, int32_t attrID, NSString **why) {
    if (why) *why = nil;
    void *mgrClass = XYZAdvObjectClass(manager);
    if (!manager || !mgrClass) { if (why) *why = @"CardMgr 不可用"; return NULL; }
    int32_t aid = attrID;
    void *params[1] = { &aid };
    void *exc = NULL;
    NSString *w = nil;
    void *r = XYZAdvInvokeExact(manager, mgrClass, "CreateCardAttribute", @"CardAttribute",
                                @[@"System.Int32"], params, &exc, &w);
    if (exc || w || !r || ![[XYZI2 classNameOf:r] isEqualToString:@"CardAttribute"]) {
        if (why) *why = w ?: @"CreateCardAttribute 失败或类型不符";
        return NULL;
    }
    return r;
}

static BOOL XYZAdvCardResolveListSetItem(void *cardsList, NSString **why) {
    if (why) *why = nil;
    void *cls = XYZAdvObjectClass(cardsList);
    if (!cls || !XYZAdvMethodContract(cls, "set_Item",
                                      @[@"System.Int32", @"CardData"], @"System.Void", NO)) {
        if (why) *why = @"列表 set_Item(Int32,CardData) 精确签名缺失";
        return NO;
    }
    return YES;
}

static BOOL XYZAdvCardResolveSaveMethods(void *saveMgr, NSString **why) {
    if (why) *why = nil;
    void *sc = XYZAdvObjectClass(saveMgr);
    if (!saveMgr || !sc) { if (why) *why = @"SaveDatas 不可用"; return NO; }
    if (!XYZAdvMethodContract(sc, OXAdvMthC(@"save_card_list"), @[@"System.Collections.Generic.List<CardData>"], @"System.Void", NO)) {
        if (why) *why = @"SaveDatas.SaveCdList 精确签名缺失";
        return NO;
    }
    if (!XYZAdvMethodContract(sc, OXAdvMthC(@"read_card_list"), @[], @"System.Collections.Generic.List<CardData>", NO)) {
        if (why) *why = @"SaveDatas.ReadCdList 精确签名缺失";
        return NO;
    }
    return YES;
}

static BOOL XYZAdvCardSaveCardList(void *saveMgr, void *cardsList, NSString **why) {
    if (why) *why = nil;
    void *sc = XYZAdvObjectClass(saveMgr);
    void *params[1] = { cardsList };
    void *exc = NULL;
    NSString *w = nil;
    XYZAdvInvokeExact(saveMgr, sc, OXAdvMthC(@"save_card_list"), @"System.Void",
                      @[@"System.Collections.Generic.List<CardData>"], params, &exc, &w);
    if (exc || w) { if (why) *why = w ?: @"SaveCdList 异常"; return NO; }
    XYZAdvFlushLocalPlayerPrefs("card");
    return YES;
}

static void *XYZAdvCardReadCardList(void *saveMgr, NSString **why) {
    if (why) *why = nil;
    void *sc = XYZAdvObjectClass(saveMgr);
    void *exc = NULL;
    NSString *w = nil;
    void *r = XYZAdvInvokeExact(saveMgr, sc, OXAdvMthC(@"read_card_list"),
                                @"System.Collections.Generic.List<CardData>", @[], NULL, &exc, &w);
    if (exc || w || !r) { if (why) *why = w ?: @"ReadCdList 失败"; return NULL; }
    return r;
}

// Reads CardDataManager.get_CardList + validates every item is CardData.
static void *XYZAdvCardCardsList(void *manager, NSString **why) {
    if (why) *why = nil;
    if (!manager) { if (why) *why = @"CardMgr 不可用"; return NULL; }
    void *list = XYZAdvCardInvokeInstance(manager, "get_CardList",
                                          @"System.Collections.Generic.List<CardData>", @[], NULL, why);
    if (!list) {
        if (why && !*why) *why = @"get_CardList 调用失败";
        return NULL;
    }
    int32_t n = 0;
    NSString *w = nil;
    if (!XYZAdvCardListItemsValid(list, @"CardData", @"CardData", 50000, &n, &w)) {
        if (why) *why = w ?: @"get_CardList 返回类型不符";
        return NULL;
    }
    return list;
}

// Reference _CFlashRoll: returns an attribute ID from the allowed list.
static int32_t XYZAdvCardFlashRoll(NSArray<NSDictionary *> *allowed, int32_t pool) {
    if (allowed.count == 0) return 0;
    if (pool == 3) {
        uint64_t total = 0;
        for (NSDictionary *e in allowed) total += (uint64_t)[e[@"Probability"] intValue];
        if (total == 0 || total > 0xffffffffULL) return 0;
        uint32_t r = arc4random_uniform((uint32_t)total);
        for (NSDictionary *e in allowed) {
            int32_t p = [e[@"Probability"] intValue];
            if (p <= 0) continue;
            if (r < (uint32_t)p) return [e[@"ID"] intValue];
            r -= (uint32_t)p;
        }
        return 0;
    }
    uint32_t r = arc4random_uniform(100);
    for (NSDictionary *e in allowed) {
        int32_t p = [e[@"Probability"] intValue];
        if ((int32_t)r < p) return [e[@"ID"] intValue];
    }
    return 0;
}

// Builds the validated allowed pool for a card's pool type. Implements the
// reference allowed-pool rules (count 9/6/15, Type 1/2, probability chain).
static NSArray<NSDictionary *> *XYZAdvCardAllowedPool(NSDictionary *catalog, int32_t pool, NSString **why) {
    if (why) *why = nil;
    NSDictionary<NSString *, NSDictionary *> *rules = [[XYZConfigVault shared] advCardPoolRules];
    NSDictionary *rule = rules[[NSString stringWithFormat:@"%d", pool]];
    if (![rule isKindOfClass:[NSDictionary class]]) {
        if (why) *why = OXS_E_CFG_ADV();
        return nil;
    }
    int32_t expectedType = [rule[@"type"] intValue];
    int32_t expectCount = [rule[@"count"] intValue];
    if (expectedType <= 0 || expectCount <= 0) {
        if (why) *why = OXS_E_CFG_ADV();
        return nil;
    }
    NSMutableArray<NSDictionary *> *allowed = [NSMutableArray array];
    NSArray<NSNumber *> *keys = [[catalog allKeys] sortedArrayUsingSelector:@selector(compare:)];
    for (NSNumber *key in keys) {
        int32_t aid = key.intValue;
        if (!XYZAdvCardFlashAllowed(pool, aid)) continue;
        NSDictionary *cfg = catalog[key];
        if (!cfg) { if (why) *why = @"允许池类型/范围/概率不可读"; return nil; }
        if ([cfg[@"Type"] intValue] != expectedType) {
            if (why) *why = @"允许池类型/范围/概率不可读";
            return nil;
        }
        double v = [cfg[@"Value"] doubleValue];
        double vm = [cfg[@"ValueMax"] doubleValue];
        if (!XYZAdvCardFlashValue(v, v, vm)) {
            if (why) *why = @"允许池类型/范围/概率不可读";
            return nil;
        }
        if ([cfg[@"Probability"] intValue] <= 0) {
            if (why) *why = @"允许池类型/范围/概率不可读";
            return nil;
        }
        [allowed addObject:cfg];
    }
    if ((int32_t)allowed.count != expectCount) {
        if (why) *why = @"真实池不完整；不猜测补槽";
        return nil;
    }
    int32_t prev = 0;
    uint64_t sum = 0;
    for (NSDictionary *e in allowed) {
        int32_t p = [e[@"Probability"] intValue];
        sum += (uint64_t)p;
        if (pool != 3) {
            if (!(p > prev && p <= 100)) {
                if (why) *why = @"真实池概率阈值/权重异常；拒绝猜测抽样";
                return nil;
            }
            prev = p;
        } else if (sum > 0xffffffffULL) {
            if (why) *why = @"真实池概率阈值/权重异常；拒绝猜测抽样";
            return nil;
        }
    }
    if (pool != 3 && prev != 100) {
        if (why) *why = @"普通池概率阈值链未覆盖100；拒绝补槽";
        return nil;
    }
    return allowed;
}

static NSDictionary *XYZAdvCardPresetAttrForTarget(NSDictionary *catalog, int32_t pool, int32_t target, NSString **why) {
    if (why) *why = nil;
    XYZConfigVault *vault = [XYZConfigVault shared];
    NSArray<NSNumber *> *targets = [vault advCardPresetTargets];
    int32_t pool3Offset = [vault advCardPresetPool3Offset];
    if (target < 0 || target >= (int)targets.count || pool3Offset < 0) {
        if (why) *why = @"预设目标无效";
        return nil;
    }
    int32_t aid = [targets[(NSUInteger)target] intValue] + (pool == 3 ? pool3Offset : 0);
    if (!XYZAdvCardFlashAllowed(pool, aid)) {
        if (why) *why = @"该卡真实允许池不支持所选词条（暴击率/物防/能防）；不绕池";
        return nil;
    }
    NSDictionary *cfg = catalog[@(aid)];
    if (!cfg) {
        if (why) *why = @"该卡真实允许池不支持所选词条（暴击率/物防/能防）；不绕池";
        return nil;
    }
    return cfg;
}

// Shared template-consistency check used by preset and flash plans.
static BOOL XYZAdvCardCheckTemplateFields(void *card, void *template, NSDictionary *state, NSString **why) {
    if (why) *why = nil;
    for (NSString *key in state) {
        if ([key isEqualToString:@"uid"] || [key isEqualToString:@"attributes"] || [key isEqualToString:@"Quality"]) continue;
        if ([key isEqualToString:@"name"] || [key isEqualToString:@"icon"]) {
            NSString *tv = XYZAdvCardStringField(template, key);
            NSString *cv = state[key];
            if (!tv || ![tv isEqualToString:cv]) {
                if (why) *why = @"卡牌名称/图标与模板冲突";
                return NO;
            }
            continue;
        }
        if ([key isEqualToString:@"id"] || [key isEqualToString:@"HeroId"] ||
            [key isEqualToString:@"Skill"] || [key isEqualToString:@"ExclusiveSkill"]) {
            int32_t tv = 0;
            if (!XYZAdvCardReadIntField(template, key, &tv) || (double)tv != [state[key] doubleValue]) {
                if (why) *why = [NSString stringWithFormat:
                    @"卡牌字段 %@ 与真实模板冲突（当前 %@，模板 %g）；旧仅品质卡也须满足基础一致，不自动重写",
                    key, state[key], (double)tv];
                return NO;
            }
            continue;
        }
        if ([XYZAdvCardStatNames() containsObject:key]) {
            float tv = 0;
            if (!XYZAdvCardReadFloatField(template, key, &tv) || !isfinite(tv) ||
                (double)tv != [state[key] doubleValue]) {
                if (why) *why = [NSString stringWithFormat:
                    @"卡牌字段 %@ 与真实模板冲突（当前 %@，模板 %g）；旧仅品质卡也须满足基础一致，不自动重写",
                    key, state[key], (double)tv];
                return NO;
            }
            continue;
        }
        // Unknown state keys cannot exist; fail closed.
        if (why) *why = [NSString stringWithFormat:@"卡牌字段 %@ 无法核对", key];
        return NO;
    }
    return YES;
}

#pragma mark - Card public API

+ (NSString *)cardLastError {
    return XYZAdvCardLastError;
}

+ (NSArray<NSDictionary *> *)loadCards {
    if (![self ready]) return @[];
    if (![NSThread isMainThread]) return @[];
    XYZAdvCardClearError();
    void *manager = XYZAdvCardManagerRef();
    if (!manager) return @[];
    NSString *why = nil;
    void *cards = XYZAdvCardCardsList(manager, &why);
    if (!cards) {
        XYZAdvCardFail([NSString stringWithFormat:@"CardMgr.get_CardList 不可用或库存遍历失败（%@）", why ?: @"?"]);
        return @[];
    }
    int32_t count = [XYZI2 listCount:cards];
    if (count < 0) return @[];

    BOOL equippedKnown = NO;
    NSMutableSet<NSString *> *equippedUIDs = [NSMutableSet set];
    NSString *eqWhy = nil;
    void *eqList = XYZAdvCardInvokeInstance(manager, "get_CardEquipList",
                                            @"System.Collections.Generic.List<CardData>", @[], NULL, &eqWhy);
    if (eqList) {
        int32_t eqN = 0;
        NSString *w = nil;
        if (XYZAdvCardListItemsValidEx(eqList, @"CardData", @"CardData", YES, 50000, &eqN, &w)) {
            equippedKnown = YES;
            for (int32_t i = 0; i < eqN; i++) {
                void *it = [XYZI2 listItem:eqList index:i];
                if (!it) continue;
                NSString *u = XYZAdvCardUidOf(it, NULL);
                if (u.length == 0) { equippedKnown = NO; continue; }
                [equippedUIDs addObject:u];
            }
        }
    }

    NSMutableArray<NSDictionary *> *rows = [NSMutableArray arrayWithCapacity:(NSUInteger)count];
    void *cardMgrClass = XYZAdvObjectClass(manager);
    BOOL lockContract = cardMgrClass &&
        XYZAdvMethodContract(cardMgrClass, "IsExclusiveLockedAttribute",
                             @[@"CardData", @"System.Int32"], @"System.Boolean", NO);
    for (int32_t i = 0; i < count; i++) {
        void *card = [XYZI2 listItem:cards index:i];
        if (!card || ![[XYZI2 classNameOf:card] isEqualToString:@"CardData"]) {
            XYZAdvCardFail(@"实时库存卡牌身份读取失败");
            return @[];
        }
        NSString *uid = XYZAdvCardUidOf(card, NULL);
        if (uid.length == 0) {
            XYZAdvCardFail(@"实时库存UID不存在/重复/身份不可读");
            return @[];
        }
        int32_t cardID = 0;
        if (!XYZAdvCardReadIntField(card, @"id", &cardID) || cardID <= 0) {
            XYZAdvCardFail([NSString stringWithFormat:@"卡牌模板ID读取失败（uid=%@）", uid]);
            return @[];
        }
        int32_t quality = 0;
        BOOL qualityKnown = XYZAdvCardReadIntField(card, @"Quality", &quality) && quality >= 0 && quality <= 6;
        if (!qualityKnown) quality = 0;
        NSString *name = nil;
        [XYZI2 readStringMember:card names:@[@"LName", @"name"] value:&name used:NULL];

        void *attrList = XYZAdvCardListField(card, @"Attribute", @"CardAttribute");
        if (!attrList) {
            XYZAdvCardFail([NSString stringWithFormat:@"卡牌词条列表不可用（uid=%@）", uid]);
            return @[];
        }
        int32_t an = [XYZI2 listCount:attrList];
        if (an < 0 || an > 50000) {
            XYZAdvCardFail([NSString stringWithFormat:@"卡牌词条数量异常（uid=%@）", uid]);
            return @[];
        }
        NSMutableArray<NSDictionary *> *attrs = [NSMutableArray array];
        for (int32_t s = 0; s < an; s++) {
            void *attr = [XYZI2 listItem:attrList index:s];
            NSString *aw = nil;
            NSDictionary *ad = XYZAdvCardAttributeDict(attr, &aw);
            if (!ad) {
                XYZAdvCardFail([NSString stringWithFormat:@"卡牌词条解码失败（uid=%@ 槽 %d：%@）", uid, s, aw ?: @"?"]);
                return @[];
            }
            BOOL locked = YES;
            if (lockContract) {
                int32_t slot = s;
                void *params[2] = { card, &slot };
                void *exc = NULL;
                NSString *lw = nil;
                void *r = XYZAdvInvokeExact(manager, cardMgrClass, "IsExclusiveLockedAttribute",
                                            @"System.Boolean", @[@"CardData", @"System.Int32"],
                                            params, &exc, &lw);
                int32_t v = 0;
                if (!exc && !lw && r && [XYZI2 readIntFromObject:r value:&v]) locked = (v != 0);
            }
            [attrs addObject:@{
                @"slot": @(s),
                @"ID": ad[@"ID"],
                @"name": ad[@"name"],
                @"Value": ad[@"Value"],
                @"locked": @(locked),
            }];
        }
        BOOL equipped = [equippedUIDs containsObject:uid];
        BOOL batchEligible = qualityKnown && !equipped;
        [rows addObject:@{
            @"uid": uid,
            @"name": name ?: @"",
            @"id": @(cardID),
            @"quality": @(quality),
            @"qualityKnown": @(qualityKnown),
            @"batchEligible": @(batchEligible),
            @"equippedKnown": @(equippedKnown),
            @"equipped": @(equipped),
            @"attributes": attrs,
        }];
    }
    XYZAdvCardClearError();
    XYZTrace(@"[card] cards read=%lu", (unsigned long)rows.count);
    return rows;
}

+ (NSArray<NSDictionary *> *)cardAttributeOptions {
    if (![self ready]) return @[];
    XYZAdvCardClearError();
    NSString *why = nil;
    NSMutableDictionary *catalog = XYZAdvCardCatalog(&why, NULL);
    if (!catalog) {
        XYZAdvCardFail([NSString stringWithFormat:@"卡牌属性配置不可用（%@）", why ?: @"?"]);
        return @[];
    }
    NSArray<NSNumber *> *keys = [[catalog allKeys] sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray<NSDictionary *> *out = [NSMutableArray arrayWithCapacity:keys.count];
    for (NSNumber *k in keys) {
        NSDictionary *d = catalog[k];
        if (!d) continue;
        [out addObject:@{
            @"id": d[@"ID"],
            @"name": d[@"name"],
            @"key": d[@"key"],
            @"type": d[@"Type"],
            @"value": d[@"Value"],
            @"valueMax": d[@"ValueMax"],
            @"probability": d[@"Probability"],
        }];
    }
    XYZTrace(@"[card] attributeOptions read=%lu", (unsigned long)out.count);
    return out;
}

+ (BOOL)setCardUID:(NSString *)uid
              slot:(NSInteger)slot
       attributeID:(int)attributeID
             value:(float)value
             error:(NSError **)error {
    if (error) *error = nil;
    if (!_ox_inline_adv_ok(0xC41A6D0Bu)) {
        if (error) *error = XYZAdvCardFail(OXS_E_AUTH_FAIL());
        return NO;
    }
    if (![NSThread isMainThread]) {
        if (error) *error = XYZAdvCardFail(@"卡牌后端仅允许主线程调用；未访问游戏对象");
        return NO;
    }
    if (XYZAdvCardWriting || XYZAdvCardBatchRunning) {
        if (error) *error = XYZAdvCardFail(@"卡牌修改重入或批量进行中；拒绝并发修改");
        return NO;
    }
    if (XYZAdvCardSaveUncertain) {
        if (error) *error = XYZAdvCardFail(@"此前保存结果不确定；重启游戏并检查存档后才可再次修改");
        return NO;
    }
    NSString *gateWhy = nil;
    if (!XYZAdvCheckWriteGate(&gateWhy)) {
        if (error) *error = XYZAdvCardFail(gateWhy ?: @"写入门控未通过");
        return NO;
    }
    if (![self ready]) {
        if (error) *error = XYZAdvCardFail(@"游戏运行时尚未就绪");
        return NO;
    }
    if (!XYZAdvCardIsDecimalDigits(uid) ||
        slot < 2 || slot > INT32_MAX ||
        attributeID <= 0 || !isfinite(value)) {
        if (error) *error = XYZAdvCardFail(@"UID/随机槽位/属性ID/数值无效；前2模板基础槽保留锁定");
        return NO;
    }
    if (uid.length > 19) {
        if (error) *error = XYZAdvCardFail(@"UID必须为十进制字符串");
        return NO;
    }

    void *manager = XYZAdvCardManagerRef();
    if (!manager) {
        if (error) *error = XYZAdvCardFail(@"实时库存中UID不存在/不唯一/身份读取失败");
        return NO;
    }
    NSString *why = nil;
    void *cards = XYZAdvCardCardsList(manager, &why);
    if (!cards) {
        if (error) *error = XYZAdvCardFail([NSString stringWithFormat:@"实时库存中UID不存在/不唯一/身份读取失败（%@）", why ?: @"?"]);
        return NO;
    }
    void *card = XYZAdvCardFindInListByUID(cards, uid, NULL, &why);
    if (!card) {
        if (error) *error = XYZAdvCardFail([NSString stringWithFormat:@"实时库存中UID不存在/不唯一/身份读取失败（%@）", why ?: @"?"]);
        return NO;
    }
    int32_t cardID = 0;
    if (!XYZAdvCardReadIntField(card, @"id", &cardID) || cardID <= 0) {
        if (error) *error = XYZAdvCardFail(@"卡牌模板ID读取失败");
        return NO;
    }
    NSString *tplWhy = nil;
    void *templates = XYZAdvCardTemplates(&tplWhy);
    if (!templates) {
        if (error) *error = XYZAdvCardFail([NSString stringWithFormat:@"DataManager.Cards 模板隔离校验不可用（%@）", tplWhy ?: @"?"]);
        return NO;
    }
    {
        int32_t tn = [XYZI2 listCount:templates];
        for (int32_t i = 0; i < tn; i++) {
            if ([XYZI2 listItem:templates index:i] == card) {
                if (error) *error = XYZAdvCardFail(@"库存对象与卡牌模板共享，拒绝修改");
                return NO;
            }
        }
    }
    {
        NSString *eqWhy = nil;
        if (!XYZAdvCardIsUnequipped(manager, card, uid, &eqWhy)) {
            if (error) *error = XYZAdvCardFail(eqWhy ?: @"请先卸下卡牌；此后端只保存背包卡牌");
            return NO;
        }
    }
    void *oldAttrList = XYZAdvCardListField(card, @"Attribute", @"CardAttribute");
    if (!oldAttrList) {
        if (error) *error = XYZAdvCardFail(@"原词条列表不可用或槽位不存在；不新增槽");
        return NO;
    }
    NSArray<NSDictionary *> *originalSnapshot = XYZAdvCardAttrSnapshot(card, &why);
    if (!originalSnapshot) {
        if (error) *error = XYZAdvCardFail([NSString stringWithFormat:@"原词条列表不可用或槽位不存在；不新增槽（%@）", why ?: @"?"]);
        return NO;
    }
    int32_t oldCount = (int32_t)originalSnapshot.count;
    if (slot >= oldCount) {
        if (error) *error = XYZAdvCardFail(@"原词条列表不可用或槽位不存在；不新增槽");
        return NO;
    }
    {
        void *mgrClass = XYZAdvObjectClass(manager);
        if (!mgrClass || !XYZAdvMethodContract(mgrClass, "IsExclusiveLockedAttribute",
                                               @[@"CardData", @"System.Int32"], @"System.Boolean", NO)) {
            if (error) *error = XYZAdvCardFail(@"专属锁定槽或无法读取游戏锁规则，拒绝修改");
            return NO;
        }
        int32_t s32 = (int32_t)slot;
        void *params[2] = { card, &s32 };
        void *exc = NULL;
        NSString *w = nil;
        void *r = XYZAdvInvokeExact(manager, mgrClass, "IsExclusiveLockedAttribute",
                                    @"System.Boolean", @[@"CardData", @"System.Int32"],
                                    params, &exc, &w);
        int32_t locked = 1;
        if (exc || w || !r || ![XYZI2 readIntFromObject:r value:&locked] || locked != 0) {
            if (error) *error = XYZAdvCardFail(@"专属锁定槽或无法读取游戏锁规则，拒绝修改");
            return NO;
        }
    }

    NSMutableDictionary *catalog = nil;
    {
        NSString *cw = nil;
        catalog = XYZAdvCardCatalog(&cw, NULL);
        if (!catalog) {
            if (error) *error = XYZAdvCardFail([NSString stringWithFormat:@"目标属性不在真实CardAttributes配置中（%@）", cw ?: @"?"]);
            return NO;
        }
    }
    NSDictionary *catalogDict = catalog[@(attributeID)];
    if (!catalogDict) {
        if (error) *error = XYZAdvCardFail(@"目标属性不在真实CardAttributes配置中");
        return NO;
    }
    int32_t poolType = 0;
    {
        void *mgrClass = XYZAdvObjectClass(manager);
        void *params[1] = { card };
        void *exc = NULL;
        NSString *w = nil;
        void *r = XYZAdvInvokeExact(manager, mgrClass, "GetCardAttributePoolType", @"System.Int32",
                                    @[@"CardData"], params, &exc, &w);
        if (exc || w || !r || ![XYZI2 readIntFromObject:r value:&poolType]) {
            if (error) *error = XYZAdvCardFail(@"卡牌专属属性池类型无法解析");
            return NO;
        }
    }
    void *poolList = NULL;
    {
        int32_t pt = poolType;
        void *params[1] = { &pt };
        NSString *w = nil;
        poolList = XYZAdvCardInvokeInstance(manager, "GetCardAttributePool",
                                            @"System.Collections.Generic.List<CardAttribute>",
                                            @[@"System.Int32"], params, &w);
        if (!poolList) {
            if (error) *error = XYZAdvCardFail(@"真实卡牌词条池不可用");
            return NO;
        }
    }
    int32_t poolCount = 0;
    if (!XYZAdvCardListItemsValid(poolList, @"CardAttribute", @"CardAttribute", 50000, &poolCount, &why)) {
        if (error) *error = XYZAdvCardFail(@"真实卡牌词条池遍历失败");
        return NO;
    }
    {
        int matches = 0;
        for (int32_t i = 0; i < poolCount; i++) {
            void *pa = [XYZI2 listItem:poolList index:i];
            NSString *w = nil;
            NSDictionary *pd = XYZAdvCardAttributeDict(pa, &w);
            if (!pd) {
                if (error) *error = XYZAdvCardFail([NSString stringWithFormat:@"属性池解码失败（%@）", w ?: @"?"]);
                return NO;
            }
            if ([pd[@"ID"] intValue] == attributeID && [pd isEqual:catalogDict]) matches++;
        }
        if (matches != 1) {
            if (error) *error = XYZAdvCardFail(@"目标属性不属于该卡牌真实属性池或配置不一致");
            return NO;
        }
    }
    {
        double minV = [catalogDict[@"Value"] doubleValue];
        double maxV = [catalogDict[@"ValueMax"] doubleValue];
        double dv = (double)value;
        if (!(maxV >= minV) || dv < minV || dv > maxV) {
            if (error) *error = XYZAdvCardFail([NSString stringWithFormat:@"目标值不在游戏配置范围 [%g, %g]", minV, maxV]);
            return NO;
        }
    }

    void *saveMgr = XYZAdvCardSaveManagerRef();
    if (!saveMgr || !XYZAdvCardResolveSaveMethods(saveMgr, &why)) {
        if (error) *error = XYZAdvCardFail(@"SaveDatas.SaveCdList/ReadCdList精确签名不可用；尚未修改");
        return NO;
    }
    void *newAttr = XYZAdvCardCreateAttribute(manager, attributeID, &why);
    if (!newAttr) {
        if (error) *error = XYZAdvCardFail(@"游戏CreateCardAttribute失败");
        return NO;
    }
    {
        NSMutableArray<NSNumber *> *catPtrs = nil;
        NSString *cw = nil;
        XYZAdvCardCatalog(&cw, &catPtrs);
        if (XYZAdvCardPtrInNumbers(newAttr, catPtrs)) {
            if (error) *error = XYZAdvCardFail(@"CreateCardAttribute返回配置共享对象，拒绝写入");
            return NO;
        }
        NSArray<NSNumber *> *existingPtrs = XYZAdvCardAttrPtrs(oldAttrList);
        if (XYZAdvCardPtrInNumbers(newAttr, existingPtrs)) {
            if (error) *error = XYZAdvCardFail(@"CreateCardAttribute返回原有词条对象，拒绝写入");
            return NO;
        }
    }
    {
        NSString *w = nil;
        NSDictionary *nd = XYZAdvCardAttributeDict(newAttr, &w);
        if (!nd) {
            if (error) *error = XYZAdvCardFail(@"新词条解码失败");
            return NO;
        }
        if ([nd[@"ID"] intValue] != attributeID ||
            ![nd[@"Type"] isEqual:catalogDict[@"Type"]] ||
            ![nd[@"key"] isEqual:catalogDict[@"key"]]) {
            if (error) *error = XYZAdvCardFail(@"构造属性ID/Type/名称与真实配置不一致");
            return NO;
        }
    }
    {
        NSString *w = nil;
        if (!XYZAdvCardWriteFloat(newAttr, @"Value", value, &w)) {
            if (error) *error = XYZAdvCardFail(@"新词条Value官方ObscuredFloat转换/写入回读失败；库存尚未修改");
            return NO;
        }
    }
    NSDictionary *newDict = nil;
    {
        NSString *w = nil;
        newDict = XYZAdvCardAttributeDict(newAttr, &w);
        if (!newDict) {
            if (error) *error = XYZAdvCardFail(@"新词条解码失败");
            return NO;
        }
    }
    NSMutableArray<NSDictionary *> *expectedSnapshot = [originalSnapshot mutableCopy];
    expectedSnapshot[(NSUInteger)slot] = newDict;
    if ([expectedSnapshot isEqualToArray:originalSnapshot]) {
        if (error) *error = XYZAdvCardFail(@"目标与当前词条相同；未调用保存");
        return NO;
    }
    void *newList = XYZAdvCardNewListCopyClass(oldAttrList, &why);
    if (!newList) {
        if (error) *error = XYZAdvCardFail(@"原词条闭合泛型列表构造方法不可用");
        return NO;
    }
    for (int32_t i = 0; i < oldCount; i++) {
        void *element = (i == (int32_t)slot) ? newAttr : [XYZI2 listItem:oldAttrList index:i];
        if (!element || !XYZAdvCardListAddAttr(newList, element, &why)) {
            if (error) *error = XYZAdvCardFail(@"新词条列表复制失败");
            return NO;
        }
    }
    {
        NSArray<NSDictionary *> *listSnap = nil;
        int32_t nc = [XYZI2 listCount:newList];
        if (nc != oldCount) {
            if (error) *error = XYZAdvCardFail(@"新词条列表数量回读失败");
            return NO;
        }
        NSMutableArray<NSDictionary *> *check = [NSMutableArray array];
        for (int32_t i = 0; i < nc; i++) {
            void *el = [XYZI2 listItem:newList index:i];
            NSString *w = nil;
            NSDictionary *d = XYZAdvCardAttributeDict(el, &w);
            if (!d) { check = nil; break; }
            [check addObject:d];
        }
        listSnap = check;
        if (!listSnap || ![listSnap isEqualToArray:expectedSnapshot]) {
            if (error) *error = XYZAdvCardFail(@"新词条列表逐槽校验失败");
            return NO;
        }
    }
    // Backup before touching live inventory.
    {
        NSError *berr = nil;
        NSDictionary *payload = @{@"uid": uid, @"attributes": originalSnapshot, @"version": @1};
        NSString *path = XYZAdvCardWriteBackup(nil, uid, payload, &berr);
        if (!path) {
            if (error) *error = XYZAdvCardFail(@"修改前本地备份失败；尚未修改库存");
            return NO;
        }
    }
    // Post-backup revalidation: manager/list/card/attribute list identity and
    // snapshot must be unchanged; the slot lock must still be open.
    {
        void *m2 = XYZAdvCardManagerRef();
        void *l2 = m2 ? XYZAdvCardCardsList(m2, NULL) : NULL;
        void *c2 = l2 ? XYZAdvCardFindInListByUID(l2, uid, NULL, NULL) : NULL;
        NSArray<NSDictionary *> *s2 = c2 ? XYZAdvCardAttrSnapshot(c2, NULL) : nil;
        void *a2 = c2 ? XYZAdvCardListField(c2, @"Attribute", @"CardAttribute") : NULL;
        BOOL ok = (m2 == manager) && (l2 == cards) && (c2 == card) &&
                  (a2 == oldAttrList) && s2 && [s2 isEqualToArray:originalSnapshot];
        if (ok) {
            void *mgrClass = XYZAdvObjectClass(manager);
            int32_t s32 = (int32_t)slot;
            void *params[2] = { c2, &s32 };
            void *exc = NULL;
            NSString *w = nil;
            void *r = XYZAdvInvokeExact(manager, mgrClass, "IsExclusiveLockedAttribute",
                                        @"System.Boolean", @[@"CardData", @"System.Int32"],
                                        params, &exc, &w);
            int32_t locked = 1;
            if (exc || w || !r || ![XYZI2 readIntFromObject:r value:&locked] || locked != 0) ok = NO;
        }
        if (!ok) {
            if (error) *error = XYZAdvCardFail(@"备份期间库存/UID/原词条/专属锁变化，尚未修改");
            return NO;
        }
    }
    {
        NSString *eqWhy = nil;
        if (!XYZAdvCardIsUnequipped(manager, card, uid, &eqWhy)) {
            if (error) *error = XYZAdvCardFail(eqWhy ?: @"写入前装备身份变化或目标已装备；尚未修改");
            return NO;
        }
    }
    if (!XYZAdvCheckWriteGate(&gateWhy)) {
        if (error) *error = XYZAdvCardFail(gateWhy ?: @"写入门控失效；尚未修改");
        return NO;
    }
    XYZTrace(@"[card] mutate BEFORE uid=%@ slot=%ld aid=%d value=%g", uid, (long)slot, attributeID, (double)value);
    {
        NSString *w = nil;
        BOOL swapped = XYZAdvCardSetAttributeList(card, newList, &w);
        NSArray<NSDictionary *> *afterSnap = XYZAdvCardAttrSnapshot(card, NULL);
        BOOL memOK = swapped && afterSnap && [afterSnap isEqualToArray:expectedSnapshot];
        if (!memOK) {
            BOOL restored = NO;
            if (XYZAdvCardSetAttributeList(card, oldAttrList, NULL)) {
                NSArray<NSDictionary *> *rs = XYZAdvCardAttrSnapshot(card, NULL);
                restored = rs && [rs isEqualToArray:originalSnapshot];
            }
            if (!restored) XYZAdvCardSaveUncertain = YES;
            if (error) *error = XYZAdvCardFail([NSString stringWithFormat:
                @"内存写入校验失败；恢复=%d；未调用保存", restored ? 1 : 0]);
            return NO;
        }
    }
    BOOL saveInvoked = NO;
    BOOL verified = NO;
    {
        XYZTrace(@"[card] SaveDatas.SaveCdList BEFORE uid=%@", uid);
        saveInvoked = XYZAdvCardSaveCardList(saveMgr, cards, NULL);
        XYZTrace(@"[card] SaveDatas.SaveCdList AFTER invoked=%d uid=%@", saveInvoked ? 1 : 0, uid);
        if (saveInvoked) {
            void *readList = XYZAdvCardReadCardList(saveMgr, NULL);
            if (readList) {
                int32_t rn = 0;
                if (XYZAdvCardListItemsValid(readList, @"CardData", @"CardData", 50000, &rn, NULL)) {
                    void *readCard = XYZAdvCardFindInListByUID(readList, uid, NULL, NULL);
                    NSArray<NSDictionary *> *rs = readCard ? XYZAdvCardAttrSnapshot(readCard, NULL) : nil;
                    int32_t rid = 0;
                    BOOL idOK = readCard && XYZAdvCardReadIntField(readCard, @"id", &rid) && rid == cardID;
                    BOOL aliasOK = (readList != cards) && (readCard != card);
                    BOOL contentOK = rs && [rs isEqualToArray:expectedSnapshot];
                    if (readCard && idOK && aliasOK && contentOK) {
                        void *m3 = XYZAdvCardManagerRef();
                        void *l3 = m3 ? XYZAdvCardCardsList(m3, NULL) : NULL;
                        void *c3 = l3 ? XYZAdvCardFindInListByUID(l3, uid, NULL, NULL) : NULL;
                        NSArray<NSDictionary *> *s3 = c3 ? XYZAdvCardAttrSnapshot(c3, NULL) : nil;
                        if (m3 == manager && l3 == cards && c3 == card && s3 && [s3 isEqualToArray:expectedSnapshot]) {
                            verified = YES;
                        }
                    }
                }
            }
        }
    }
    if (verified) {
        XYZAdvCardClearError();
        XYZTrace(@"[card] SUCCESS uid=%@ slot=%ld aid=%d archive-readback=verified", uid, (long)slot, attributeID);
        return YES;
    }
    XYZAdvCardSaveUncertain = YES;
    BOOL restored = NO;
    if (XYZAdvCardSetAttributeList(card, oldAttrList, NULL)) {
        NSArray<NSDictionary *> *rs = XYZAdvCardAttrSnapshot(card, NULL);
        restored = rs && [rs isEqualToArray:originalSnapshot];
    }
    if (error) *error = XYZAdvCardFail([NSString stringWithFormat:
        @"保存调用/独立存档回读未确认；内存恢复=%d，磁盘可能已部分写入。已禁止后续修改，请重启检查存档",
        restored ? 1 : 0]);
    return NO;
}

#pragma mark - Card preset / flash shared commit

static BOOL XYZAdvCardCommitAndVerify(void *manager, void *cardsList, void *originalCard, void *clone,
                                      NSDictionary *before, NSDictionary *expected, NSDictionary *identity0,
                                      NSDictionary *wire0, void *newAttrList, NSArray<NSNumber *> *newAttrPtrs,
                                      NSDictionary *liveIdentity, BOOL flashMode, NSError **errorOut) {
    if (errorOut) *errorOut = nil;
    void *saveMgr = XYZAdvCardSaveManagerRef();
    NSString *uid = before[@"uid"];
    NSInteger idx = XYZAdvCardListIndexOfPtr(cardsList, originalCard);
    if (idx < 0 || idx > INT32_MAX || !saveMgr) {
        if (errorOut) *errorOut = XYZAdvCardFail(@"写前UID定位索引失败");
        return NO;
    }
    XYZTrace(@"[card-flash] commit begin uid=%@", uid);
    void *listClass = XYZAdvObjectClass(cardsList);
    int32_t idx32 = (int32_t)idx;
    void *sp[2] = { &idx32, clone };
    void *exc = NULL;
    NSString *why = nil;
    XYZAdvInvokeExact(cardsList, listClass, "set_Item", @"System.Void",
                      @[@"System.Int32", @"CardData"], sp, &exc, &why);
    BOOL committed = !exc && !why;
    BOOL postOK = NO;
    if (committed) {
        void *found = XYZAdvCardFindInListByUID(cardsList, uid, NULL, NULL);
        NSDictionary *foundState = found ? XYZAdvCardQualityState(found) : nil;
        NSDictionary *foundIdentity = found ? XYZAdvCardLiveIdentity(found) : nil;
        BOOL skillsOK = found && (flashMode ? XYZAdvCardSkillsValid(found, expected)
                                            : XYZAdvCardPresetSkillsSame(originalCard, found));
        postOK = (found == clone) && foundState && [foundState isEqual:expected] &&
                 foundIdentity && [foundIdentity isEqual:liveIdentity] && skillsOK;
    }
    BOOL saveInvoked = NO;
    BOOL readbackOK = NO;
    if (committed && postOK) {
        XYZTrace(@"[card-flash] save begin uid=%@", uid);
        saveInvoked = XYZAdvCardSaveCardList(saveMgr, cardsList, NULL);
        XYZTrace(@"[card-flash] save returned uid=%@ invoked=%d", uid, saveInvoked ? 1 : 0);
        if (saveInvoked) {
            void *readList = XYZAdvCardReadCardList(saveMgr, NULL);
            XYZTrace(@"[card-flash] readback returned uid=%@ invoked=%d", uid, readList ? 1 : 0);
            if (readList) {
                int32_t rn = 0;
                if (XYZAdvCardListItemsValid(readList, @"CardData", @"CardData", 50000, &rn, NULL)) {
                    void *readCard = XYZAdvCardFindInListByUID(readList, uid, NULL, NULL);
                    if (readCard) {
                        NSDictionary *rstate = XYZAdvCardQualityState(readCard);
                        BOOL skillsOK = flashMode ? XYZAdvCardSkillsValid(readCard, expected)
                                                  : XYZAdvCardPresetSavedSkills(readCard, expected);
                        NSDictionary *rwire = XYZAdvCardFlashWire(readCard);
                        void *readAttrList = XYZAdvCardListField(readCard, @"Attribute", @"CardAttribute");
                        NSArray<NSNumber *> *readAttrPtrs = readAttrList ? XYZAdvCardAttrPtrs(readAttrList) : nil;
                        BOOL attrIsolated = readAttrList && readAttrList != newAttrList && readAttrPtrs &&
                            !(readAttrPtrs.count && newAttrPtrs.count &&
                              [readAttrPtrs.firstObject isEqual:newAttrPtrs.firstObject]);
                        // Explicit pointer-set check (no shared objects).
                        for (NSNumber *p in readAttrPtrs ?: @[]) {
                            if (XYZAdvCardPtrInNumbers((void *)(uintptr_t)p.unsignedLongLongValue, newAttrPtrs)) {
                                attrIsolated = NO;
                                break;
                            }
                        }
                        BOOL countOK = readAttrList &&
                            [XYZI2 listCount:readAttrList] == (int32_t)[expected[@"attributes"] count];
                        BOOL skillIsolated = YES;
                        for (NSString *key in @[@"cardSkill", @"exclusiveCardSkill"]) {
                            void *rr = [XYZI2 fieldObjectNamed:key on:readCard];
                            void *cr = [XYZI2 fieldObjectNamed:key on:clone];
                            if (rr && rr == cr) skillIsolated = NO;
                        }
                        readbackOK = (readList != cardsList) && (readCard != clone) && (readCard != originalCard) &&
                                     rstate && [rstate isEqual:expected] && skillsOK &&
                                     rwire && [rwire isEqual:wire0] &&
                                     attrIsolated && countOK && skillIsolated;
                        if (readbackOK) {
                            void *m2 = XYZAdvCardManagerRef();
                            void *l2 = m2 ? XYZAdvCardCardsList(m2, NULL) : NULL;
                            void *c2 = l2 ? XYZAdvCardFindInListByUID(l2, uid, NULL, NULL) : NULL;
                            NSDictionary *s2 = c2 ? XYZAdvCardQualityState(c2) : nil;
                            NSDictionary *i2 = c2 ? XYZAdvCardLiveIdentity(c2) : nil;
                            NSDictionary *w2 = c2 ? XYZAdvCardFlashWire(c2) : nil;
                            BOOL liveOK = (m2 == manager) && (l2 == cardsList) && (c2 == clone) &&
                                          s2 && [s2 isEqual:expected] && i2 && [i2 isEqual:liveIdentity] &&
                                          w2 && [w2 isEqual:wire0];
                            if (liveOK) liveOK = XYZAdvCardIsUnequipped(m2, c2, uid, NULL);
                            readbackOK = liveOK;
                        }
                    }
                }
            }
        }
    }
    if (committed && postOK && saveInvoked && readbackOK) {
        XYZAdvCardClearError();
        if (flashMode) {
            XYZTrace(@"[card-flash] uid=%@ local save/readback confirmed Q6 six slots and official skill IDs; battle/server untested", uid);
        } else {
            XYZTrace(@"[card-flash] uid=%@ local save/readback confirmed six preset slots; quality and skill identity preserved; native behavior not guaranteed; battle/server untested", uid);
        }
        return YES;
    }
    XYZTrace(@"[card-flash] verify failed uid=%@ stage=%s committed=%d save=%d",
             uid, "verify", committed ? 1 : 0, saveInvoked ? 1 : 0);
    XYZAdvCardSaveUncertain = YES;
    BOOL restored = NO;
    void *m2 = XYZAdvCardManagerRef();
    void *l2 = m2 ? XYZAdvCardCardsList(m2, NULL) : NULL;
    void *c2 = l2 ? XYZAdvCardFindInListByUID(l2, uid, NULL, NULL) : NULL;
    if (l2 && c2 == originalCard && XYZAdvCardIsUnequipped(m2, c2, uid, NULL)) {
        NSInteger ri = XYZAdvCardListIndexOfPtr(l2, c2);
        if (ri >= 0 && ri <= INT32_MAX) {
            int32_t r32 = (int32_t)ri;
            void *rp[2] = { &r32, originalCard };
            void *e2 = NULL;
            NSString *w2 = nil;
            XYZAdvInvokeExact(l2, XYZAdvObjectClass(l2), "set_Item", @"System.Void",
                              @[@"System.Int32", @"CardData"], rp, &e2, &w2);
            if (!e2 && !w2) {
                void *c3 = XYZAdvCardFindInListByUID(l2, uid, NULL, NULL);
                NSDictionary *s3 = c3 ? XYZAdvCardQualityState(c3) : nil;
                NSDictionary *i3 = c3 ? XYZAdvCardLiveIdentity(c3) : nil;
                NSDictionary *w3 = c3 ? XYZAdvCardFlashWire(c3) : nil;
                restored = (c3 == originalCard) && s3 && [s3 isEqual:before] &&
                           i3 && [i3 isEqual:identity0] && w3 && [w3 isEqual:wire0];
            }
        }
    }
    if (errorOut) *errorOut = XYZAdvCardFail([NSString stringWithFormat:
        @"本地提交/保存/独立回读未确认；内存恢复=%d，保存调用返回=%d，磁盘可能已写入。禁止后续卡写入，请重启核查",
        restored ? 1 : 0, saveInvoked ? 1 : 0]);
    return NO;
}

#pragma mark - Card preset

static NSDictionary *XYZAdvCardPresetPlan(void *manager, void *card, NSString *uid,
                                          int32_t target, NSNumber *valueObj, NSString **whyOut) {
    if (whyOut) *whyOut = nil;
    if (!card || ![XYZAdvCardUidOf(card, NULL) isEqualToString:uid]) {
        if (whyOut) *whyOut = @"仅允许实时库存中UID唯一的未装备背包卡，或装备身份不可读";
        return nil;
    }
    if (!XYZAdvCardIsUnequipped(manager, card, uid, NULL)) {
        if (whyOut) *whyOut = @"仅允许实时库存中UID唯一的未装备背包卡，或装备身份不可读";
        return nil;
    }
    NSMutableDictionary *state = XYZAdvCardQualityState(card);
    if (!state) {
        if (whyOut) *whyOut = @"未知卡牌/品质/池或超过6槽；拒绝删除多余词条";
        return nil;
    }
    int32_t cardId = [state[@"id"] intValue];
    int32_t heroId = [state[@"HeroId"] intValue];
    int32_t pool = XYZAdvCardFlashPool(cardId, heroId);
    int32_t quality = [state[@"Quality"] intValue];
    NSArray *stateAttrs = state[@"attributes"];
    if (quality < 0 || quality > 6 || stateAttrs.count > 6 || pool == 0) {
        if (whyOut) *whyOut = @"未知卡牌/品质/池或超过6槽；拒绝删除多余词条";
        return nil;
    }
    NSString *w = nil;
    void *templates = XYZAdvCardTemplates(&w);
    NSMutableArray<NSNumber *> *catPtrs = nil;
    NSMutableDictionary *catalog = XYZAdvCardCatalog(&w, &catPtrs);
    if (!templates || !catalog || catalog.count == 0) {
        if (whyOut) *whyOut = @"模板或真实属性配置不可读";
        return nil;
    }
    void *cardAttrList = XYZAdvCardListField(card, @"Attribute", @"CardAttribute");
    NSArray<NSDictionary *> *cardAttrSnap = cardAttrList ? XYZAdvCardAttrSnapshot(card, NULL) : nil;
    if (!cardAttrList || !cardAttrSnap || cardAttrSnap.count != stateAttrs.count) {
        if (whyOut) *whyOut = @"原属性列表读取不一致";
        return nil;
    }
    NSArray<NSNumber *> *cardAttrPtrs = XYZAdvCardAttrPtrs(cardAttrList);

    int32_t tn = [XYZI2 listCount:templates];
    void *matchedTemplate = NULL;
    int matches = 0;
    for (int32_t i = 0; i < tn; i++) {
        void *tpl = [XYZI2 listItem:templates index:i];
        if (!tpl) continue;
        if (tpl == card) {
            if (whyOut) *whyOut = @"背包与配置模板共享对象/列表，拒绝修改";
            return nil;
        }
        void *tplAttrList = XYZAdvCardListField(tpl, @"Attribute", @"CardAttribute");
        if (tplAttrList && tplAttrList == cardAttrList) {
            if (whyOut) *whyOut = @"背包与配置模板共享对象/列表，拒绝修改";
            return nil;
        }
        int32_t tplId = 0;
        if (!XYZAdvCardReadIntField(tpl, @"id", &tplId)) {
            if (whyOut) *whyOut = @"模板ID不可读";
            return nil;
        }
        if (tplId != cardId) continue;
        matches++;
        matchedTemplate = tpl;
        if (!tplAttrList) {
            if (whyOut) *whyOut = @"模板属性引用不可读";
            return nil;
        }
        int32_t an = [XYZI2 listCount:tplAttrList];
        for (int32_t k = 0; k < an; k++) {
            void *ta = [XYZI2 listItem:tplAttrList index:k];
            if (XYZAdvCardPtrInNumbers(ta, cardAttrPtrs)) {
                if (whyOut) *whyOut = @"背包词条与模板共享对象";
                return nil;
            }
        }
    }
    if (matches != 1 || !matchedTemplate) {
        if (whyOut) *whyOut = @"卡牌模板缺失或重复";
        return nil;
    }
    if (!XYZAdvCardCheckTemplateFields(card, matchedTemplate, state, &w)) {
        if (whyOut) *whyOut = w ?: @"卡牌字段与真实模板冲突";
        return nil;
    }
    for (NSNumber *p in cardAttrPtrs) {
        if (XYZAdvCardPtrInNumbers((void *)(uintptr_t)p.unsignedLongLongValue, catPtrs)) {
            if (whyOut) *whyOut = @"背包与属性配置共享实例";
            return nil;
        }
    }
    NSArray<NSDictionary *> *allowed = XYZAdvCardAllowedPool(catalog, pool, &w);
    if (!allowed) {
        if (whyOut) *whyOut = w ?: @"允许池类型/范围/概率不可读";
        return nil;
    }
    NSDictionary *chosenCfg = XYZAdvCardPresetAttrForTarget(catalog, pool, target, &w);
    if (!chosenCfg) {
        if (whyOut) *whyOut = w ?: @"该卡真实允许池不支持所选词条（暴击率/物防/能防）；不绕池";
        return nil;
    }
    // Ensure the chosen cfg is part of the validated allowed pool.
    BOOL inAllowed = NO;
    for (NSDictionary *e in allowed) {
        if ([e[@"ID"] intValue] == [chosenCfg[@"ID"] intValue]) { inAllowed = YES; break; }
    }
    if (!inAllowed) {
        if (whyOut) *whyOut = @"该卡真实允许池不支持所选词条（暴击率/物防/能防）；不绕池";
        return nil;
    }
    double minV = [chosenCfg[@"Value"] doubleValue];
    double maxV = [chosenCfg[@"ValueMax"] doubleValue];
    double chosen = valueObj ? [valueObj doubleValue] : minV;
    if (!XYZAdvCardFlashValue(chosen, minV, maxV)) {
        if (whyOut) *whyOut = @"每槽数值非有限或不在当前配置默认值至上限范围内，或授权/保存状态已变化";
        return nil;
    }
    float roundedF = (float)chosen;
    double rounded = (double)roundedF;
    if (!XYZAdvCardFlashValue(rounded, minV, maxV)) {
        if (whyOut) *whyOut = @"单精度数值舍入超出配置范围；未写入";
        return nil;
    }
    if (quality == 6) {
        if (!XYZAdvCardSkillsValid(card, state)) {
            if (whyOut) *whyOut = @"Q6运行时技能与回读规则不符；拒绝改变技能身份";
            return nil;
        }
    } else {
        if ([XYZI2 fieldObjectNamed:@"cardSkill" on:card] || [XYZI2 fieldObjectNamed:@"exclusiveCardSkill" on:card]) {
            if (whyOut) *whyOut = @"非Q6技能缓存异常，不能保证独立回读一致";
            return nil;
        }
    }
    NSMutableDictionary *slotCfg = [chosenCfg mutableCopy];
    slotCfg[@"Value"] = @(rounded);
    NSMutableArray<NSDictionary *> *six = [NSMutableArray arrayWithCapacity:6];
    for (int i = 0; i < 6; i++) [six addObject:slotCfg];
    return @{
        @"before": state,
        @"pool": @(pool),
        @"allowed": allowed,
        @"six": six,
        @"default": chosenCfg[@"Value"],
        @"max": chosenCfg[@"ValueMax"],
        @"target": @(target),
    };
}

+ (NSDictionary *)previewCardPresetUID:(NSString *)uid target:(int)target value:(NSNumber *)value {
    XYZAdvCardClearError();
    if (![NSThread isMainThread] || XYZAdvCardWriting || XYZAdvCardBatchRunning) {
        XYZAdvCardFail(@"卡牌写入/批量运行中，或不在主线程");
        return nil;
    }
    if (XYZAdvCardSaveUncertain) {
        XYZAdvCardFail(@"此前保存不确定，禁止后续卡写入，请重启检查存档");
        return nil;
    }
    NSString *gateWhy = nil;
    if (!XYZAdvCheckWriteGate(&gateWhy)) {
        XYZAdvCardFail(gateWhy ?: @"授权不可用");
        return nil;
    }
    if (![self ready]) {
        XYZAdvCardFail(@"游戏运行时尚未就绪");
        return nil;
    }
    if (![uid isKindOfClass:[NSString class]] || uid.length == 0 || target < 0 || target > 2) {
        XYZAdvCardFail(@"UID/预设目标无效");
        return nil;
    }
    if (value && ![value isKindOfClass:[NSNumber class]]) {
        XYZAdvCardFail(@"每槽数值非有限或不在当前配置默认值至上限范围内，或授权/保存状态已变化");
        return nil;
    }
    @try {
        void *manager = XYZAdvCardManagerRef();
        void *cards = manager ? XYZAdvCardCardsList(manager, NULL) : NULL;
        void *card = cards ? XYZAdvCardFindInListByUID(cards, uid, NULL, NULL) : NULL;
        if (!manager || !card) {
            XYZAdvCardFail(@"仅允许实时库存中UID唯一的未装备背包卡，或装备身份不可读");
            return nil;
        }
        NSString *why = nil;
        NSDictionary *plan = XYZAdvCardPresetPlan(manager, card, uid, target, value, &why);
        if (!plan) {
            XYZAdvCardFail(why ?: @"预设检查失败，未写入");
            return nil;
        }
        XYZTrace(@"[card-preset] preview uid=%@ target=%d ok=1", uid, target);
        XYZAdvCardClearError();
        return plan;
    } @catch (NSException *e) {
        XYZAdvCardFail([NSString stringWithFormat:@"预设预览异常 %@；未写入", e.name ?: @"?"]);
        return nil;
    }
}

+ (BOOL)applyCardPresetUID:(NSString *)uid target:(int)target value:(NSNumber *)value
                   preview:(NSDictionary *)preview error:(NSError **)error {
    if (error) *error = nil;
    if (!_ox_inline_adv_ok(0xD52B7E0Cu)) {
        if (error) *error = XYZAdvCardFail(OXS_E_AUTH_FAIL());
        return NO;
    }
    if (![NSThread isMainThread] || XYZAdvCardWriting || XYZAdvCardBatchRunning) {
        if (error) *error = XYZAdvCardFail(@"仅主线程且无其它卡牌写入时允许预设");
        return NO;
    }
    XYZAdvCardWriting = YES;
    XYZAdvCardClearError();
    BOOL ok = NO;
    @try {
        ok = [self makePresetUID:uid target:target value:value preview:preview error:error];
    } @catch (NSException *e) {
        XYZAdvCardSaveUncertain = YES;
        if (error) *error = XYZAdvCardFail([NSString stringWithFormat:@"预设异常 %@；保存不确定，禁止后续卡写入", e.name ?: @"?"]);
        ok = NO;
    }
    XYZAdvCardWriting = NO;
    if (error && !ok) *error = XYZAdvError(XYZAdvCardLastError ?: @"预设失败，请查看日志");
    XYZTrace(@"[card-preset] result uid=%@ ok=%d uncertain=%d reason=%@",
             uid ?: @"?", ok ? 1 : 0, XYZAdvCardSaveUncertain ? 1 : 0, XYZAdvCardLastError ?: @"none");
    return ok;
}

+ (BOOL)makePresetUID:(NSString *)uid target:(int)target value:(NSNumber *)value
              preview:(NSDictionary *)expectedPlan error:(NSError **)error {
    if (XYZAdvCardSaveUncertain) {
        if (error) *error = XYZAdvCardFail(@"此前保存不确定，禁止后续卡写入，请重启检查存档");
        return NO;
    }
    NSString *gateWhy = nil;
    if (!XYZAdvCheckWriteGate(&gateWhy)) {
        if (error) *error = XYZAdvCardFail(gateWhy ?: @"授权不可用");
        return NO;
    }
    if (![self ready] || ![uid isKindOfClass:[NSString class]] || uid.length == 0 || target < 0 || target > 2) {
        if (error) *error = XYZAdvCardFail(@"UID/预设目标无效");
        return NO;
    }
    void *manager = XYZAdvCardManagerRef();
    void *cards = manager ? XYZAdvCardCardsList(manager, NULL) : NULL;
    void *card = cards ? XYZAdvCardFindInListByUID(cards, uid, NULL, NULL) : NULL;
    if (!manager || !cards || !card) {
        if (error) *error = XYZAdvCardFail(@"仅允许实时库存中UID唯一的未装备背包卡，或装备身份不可读");
        return NO;
    }
    NSString *why = nil;
    NSDictionary *plan = XYZAdvCardPresetPlan(manager, card, uid, target, value, &why);
    if (!plan) {
        if (error) *error = XYZAdvCardFail(why ?: @"预设检查失败，未写入");
        return NO;
    }
    if (![expectedPlan isKindOfClass:[NSDictionary class]] || ![expectedPlan isEqual:plan]) {
        if (error) *error = XYZAdvCardFail(@"预览后卡牌/配置/目标发生变化，请重新预览；未提交");
        return NO;
    }
    NSDictionary *before = plan[@"before"];
    NSDictionary *identity0 = XYZAdvCardLiveIdentity(card);
    NSDictionary *wire0 = XYZAdvCardFlashWire(card);
    if (!identity0 || !wire0) {
        if (error) *error = XYZAdvCardFail(@"卡牌瞬态身份读取失败；未修改");
        return NO;
    }
    void *cardAttrList = XYZAdvCardListField(card, @"Attribute", @"CardAttribute");
    void *saveMgr = XYZAdvCardSaveManagerRef();
    if (!cardAttrList || !saveMgr || !XYZAdvCardResolveSaveMethods(saveMgr, NULL) ||
        !XYZAdvCardResolveListSetItem(cards, NULL)) {
        if (error) *error = XYZAdvCardFail(@"保存/独立回读/列表提交/现存技能管理器精确方法不可用；未修改");
        return NO;
    }
    void *clone = XYZAdvCardClone(card, &why);
    if (!clone) {
        if (error) *error = XYZAdvCardFail(@"独立卡牌克隆失败；未修改");
        return NO;
    }
    NSDictionary *cloneState = XYZAdvCardQualityState(clone);
    NSDictionary *cloneIdentity = XYZAdvCardLiveIdentity(clone);
    if (!cloneState || ![cloneState isEqual:before] ||
        !cloneIdentity || ![cloneIdentity isEqual:identity0]) {
        if (error) *error = XYZAdvCardFail(@"克隆语义/UID/索引不一致");
        return NO;
    }
    void *newList = XYZAdvCardNewListCopyClass(cardAttrList, &why);
    if (!newList) {
        if (error) *error = XYZAdvCardFail(@"独立属性列表构造失败");
        return NO;
    }
    NSArray<NSNumber *> *catPtrs = nil;
    NSMutableDictionary *catalog = XYZAdvCardCatalog(&why, &catPtrs);
    int32_t cardAttrCount = [XYZI2 listCount:cardAttrList];
    if (!catalog || cardAttrCount != (int32_t)[before[@"attributes"] count]) {
        if (error) *error = XYZAdvCardFail(@"候选构造期间配置/原词条失效");
        return NO;
    }
    void *templates = XYZAdvCardTemplates(&why);
    if (!templates) {
        if (error) *error = XYZAdvCardFail(@"候选构造期间模板不可读");
        return NO;
    }
    NSArray<NSNumber *> *tplAttrPtrs = XYZAdvCardTemplatesAttrPtrs(templates, &why);
    if (!tplAttrPtrs) {
        if (error) *error = XYZAdvCardFail(@"候选构造期间模板词条不可读");
        return NO;
    }
    NSArray<NSNumber *> *existingPtrs = XYZAdvCardAttrPtrs(cardAttrList);
    NSArray<NSDictionary *> *six = plan[@"six"];
    NSMutableArray<NSNumber *> *createdPtrs = [NSMutableArray array];
    for (NSDictionary *slotCfg in six) {
        int32_t aid = [slotCfg[@"ID"] intValue];
        void *attr = XYZAdvCardCreateAttribute(manager, aid, &why);
        if (!attr) {
            if (error) *error = XYZAdvCardFail(@"官方属性克隆失败");
            return NO;
        }
        NSNumber *pp = @((unsigned long long)(uintptr_t)attr);
        if (XYZAdvCardPtrInNumbers(attr, catPtrs)) {
            if (error) *error = XYZAdvCardFail(@"属性构造返回配置共享对象");
            return NO;
        }
        if (XYZAdvCardPtrInNumbers(attr, existingPtrs)) {
            if (error) *error = XYZAdvCardFail(@"属性构造返回已有背包词条对象");
            return NO;
        }
        if (XYZAdvCardPtrInNumbers(attr, tplAttrPtrs)) {
            if (error) *error = XYZAdvCardFail(@"候选属性与模板共享对象；未提交");
            return NO;
        }
        if (XYZAdvCardPtrInNumbers(attr, createdPtrs)) {
            if (error) *error = XYZAdvCardFail(@"属性构造返回重复共享对象");
            return NO;
        }
        double dv = [slotCfg[@"Value"] doubleValue];
        if (!isfinite(dv) || !XYZAdvCardWriteFloat(attr, @"Value", (float)dv, &why)) {
            if (error) *error = XYZAdvCardFail(@"属性克隆完整字段/Obscured值不一致；未改库存");
            return NO;
        }
        NSDictionary *decoded = XYZAdvCardAttributeDict(attr, &why);
        if (!decoded || ![decoded isEqual:slotCfg]) {
            if (error) *error = XYZAdvCardFail(@"属性克隆完整字段/Obscured值不一致；未改库存");
            return NO;
        }
        if (!XYZAdvCardListAddAttr(newList, attr, &why)) {
            if (error) *error = XYZAdvCardFail(@"候选六槽列表添加失败");
            return NO;
        }
        [createdPtrs addObject:pp];
    }
    if (!XYZAdvCardSetAttributeList(clone, newList, &why)) {
        if (error) *error = XYZAdvCardFail(@"候选独立属性列表绑定失败");
        return NO;
    }
    NSMutableDictionary *expected = [before mutableCopy];
    expected[@"attributes"] = six;
    NSDictionary *liveIdentity = XYZAdvCardLiveIdentity(clone);
    NSDictionary *cloneState2 = XYZAdvCardQualityState(clone);
    BOOL candOK = liveIdentity && [liveIdentity[@"index"] isEqual:identity0[@"index"]] &&
                  cloneState2 && [cloneState2 isEqual:expected] &&
                  XYZAdvCardPresetSkillsSame(card, clone);
    if (!candOK) {
        if (error) *error = XYZAdvCardFail(@"候选六槽/身份/技能完整校验失败");
        return NO;
    }
    NSMutableDictionary *backupDict = [before mutableCopy];
    backupDict[@"wire"] = wire0;
    if (!XYZAdvCardFlashRegisterWire(clone, wire0, &why)) {
        if (error) *error = XYZAdvCardFail(@"候选Num/Level对象映射保留失败；未提交");
        return NO;
    }
    {
        NSDictionary *payload = @{
            @"version": @3,
            @"operation": @"local-preset-overwrite-all-six",
            @"before": backupDict,
            @"index": identity0[@"index"] ?: @(-1),
            @"warning": @"Semantic backup; no automated disk rollback. Save may participate in original sync.",
        };
        if (!XYZAdvCardWriteBackup(@"preset", uid, payload, NULL)) {
            if (error) *error = XYZAdvCardFail(@"写前逐卡语义备份失败；未修改库存");
            return NO;
        }
    }
    // Revalidate lookup + live state + recomputed plan before commit.
    {
        void *m2 = XYZAdvCardManagerRef();
        void *l2 = m2 ? XYZAdvCardCardsList(m2, NULL) : NULL;
        void *c2 = l2 ? XYZAdvCardFindInListByUID(l2, uid, NULL, NULL) : NULL;
        NSDictionary *s2 = c2 ? XYZAdvCardQualityState(c2) : nil;
        NSDictionary *i2 = c2 ? XYZAdvCardLiveIdentity(c2) : nil;
        NSDictionary *w2 = c2 ? XYZAdvCardFlashWire(c2) : nil;
        BOOL ok = (m2 == manager) && (l2 == cards) && (c2 == card) &&
                  s2 && [s2 isEqual:before] && i2 && [i2 isEqual:identity0] &&
                  w2 && [w2 isEqual:wire0] && XYZAdvCardIsUnequipped(m2, c2, uid, NULL);
        if (!ok) {
            if (error) *error = XYZAdvCardFail(@"写前UID/模板/装备/授权/语义状态发生变化；尚未提交");
            return NO;
        }
        NSDictionary *plan2 = XYZAdvCardPresetPlan(m2, c2, uid, target, value, NULL);
        if (!plan2 || ![plan2 isEqual:plan]) {
            if (error) *error = XYZAdvCardFail(@"写前预设计划已变化，未提交");
            return NO;
        }
    }
    if (XYZAdvCardSaveUncertain || !XYZAdvCheckWriteGate(NULL)) {
        if (error) *error = XYZAdvCardFail(@"授权失效或保存状态不确定；未提交");
        return NO;
    }
    return XYZAdvCardCommitAndVerify(manager, cards, card, clone, before, expected, identity0,
                                     wire0, newList, createdPtrs, liveIdentity, NO, error);
}

#pragma mark - Card flash

static BOOL XYZAdvCardSetSkill(void *card, NSString *field, int32_t skillId, void *skillObj, NSString **why) {
    if (why) *why = nil;
    void *cls = XYZAdvObjectClass(card);
    void *f = [XYZI2 fieldNamed:field.UTF8String onClass:cls];
    if (!f || ([XYZI2 flagsOfField:f] & 0x10) != 0) {
        if (why) *why = [NSString stringWithFormat:@"技能字段 %@ 不存在或为静态", field];
        return NO;
    }
    NSString *tn = [XYZI2 typeNameOfFieldNamed:field onClass:cls] ?: @"";
    if (![tn isEqualToString:@"SkillData"]) {
        if (why) *why = [NSString stringWithFormat:@"技能字段 %@ 类型不符（%@）", field, tn];
        return NO;
    }
    if (skillId > 0) {
        if (!skillObj || ![[XYZI2 classNameOf:skillObj] isEqualToString:@"SkillData"]) {
            if (why) *why = @"技能对象类型不符";
            return NO;
        }
        int32_t sid = 0;
        if (!XYZAdvCardReadIntField(skillObj, @"ID", &sid) || sid != skillId) {
            if (why) *why = @"技能 ID 与模板不一致";
            return NO;
        }
        float lvl = 0;
        if (!XYZAdvCardReadFloatField(skillObj, @"Level", &lvl) || lvl != 1.0f) {
            if (why) *why = @"技能 Level 不是 1.0";
            return NO;
        }
    } else if (skillObj) {
        if (why) *why = @"模板技能为空但构造返回了对象";
        return NO;
    }
    if (![XYZI2 setObjectFieldExact:card field:field expectedType:@"SkillData" value:skillObj reason:why]) {
        return NO;
    }
    if ([XYZI2 fieldObjectNamed:field on:card] != skillObj) {
        if (why) *why = @"技能字段回读指针不一致";
        return NO;
    }
    return YES;
}

static BOOL XYZAdvCardCreateSkillContract(void *skillMgr, NSString **why) {
    if (why) *why = nil;
    void *cls = skillMgr ? XYZAdvObjectClass(skillMgr) : NULL;
    if (!cls) { if (why) *why = @"SkillDataManager 不可用"; return NO; }
    BOOL inst = XYZAdvMethodContract(cls, "CreateSkill", @[@"System.Int32"], @"SkillData", NO);
    BOOL stat = XYZAdvMethodContract(cls, "CreateSkill", @[@"System.Int32"], @"SkillData", YES);
    if (!inst && !stat) {
        if (why) *why = @"CreateSkill(Int32)->SkillData 精确签名缺失";
        return NO;
    }
    return YES;
}

static void *XYZAdvCardCreateSkill(void *skillMgr, int32_t skillId, NSString **why) {
    if (why) *why = nil;
    void *cls = skillMgr ? XYZAdvObjectClass(skillMgr) : NULL;
    if (!cls) { if (why) *why = @"SkillDataManager 不可用"; return NULL; }
    int32_t sid = skillId;
    void *params[1] = { &sid };
    BOOL inst = XYZAdvMethodContract(cls, "CreateSkill", @[@"System.Int32"], @"SkillData", NO);
    BOOL stat = XYZAdvMethodContract(cls, "CreateSkill", @[@"System.Int32"], @"SkillData", YES);
    void *r = NULL;
    void *exc = NULL;
    NSString *w = nil;
    if (inst) {
        r = XYZAdvInvokeExact(skillMgr, cls, "CreateSkill", @"SkillData", @[@"System.Int32"], params, &exc, &w);
    }
    if ((!inst || exc || w) && stat) {
        exc = NULL; w = nil;
        r = XYZAdvInvokeExact(NULL, cls, "CreateSkill", @"SkillData", @[@"System.Int32"], params, &exc, &w);
    }
    if (exc || w || !r || ![[XYZI2 classNameOf:r] isEqualToString:@"SkillData"]) {
        if (why) *why = w ?: @"CreateSkill 失败或返回类型不符";
        return NULL;
    }
    return r;
}

static NSDictionary *XYZAdvCardFlashPlan(void *manager, void *card, NSString *uid, NSString **whyOut) {
    if (whyOut) *whyOut = nil;
    if (!card || ![XYZAdvCardUidOf(card, NULL) isEqualToString:uid]) {
        if (whyOut) *whyOut = @"仅允许实时库存中UID唯一的未装备背包卡，或装备身份不可读";
        return nil;
    }
    if (!XYZAdvCardIsUnequipped(manager, card, uid, NULL)) {
        if (whyOut) *whyOut = @"仅允许实时库存中UID唯一的未装备背包卡，或装备身份不可读";
        return nil;
    }
    NSMutableDictionary *state = XYZAdvCardQualityState(card);
    if (!state) {
        if (whyOut) *whyOut = @"未知卡牌/品质/池，或词条不足2、超过6槽；不会删除或覆盖用户词条";
        return nil;
    }
    int32_t cardId = [state[@"id"] intValue];
    int32_t heroId = [state[@"HeroId"] intValue];
    int32_t pool = XYZAdvCardFlashPool(cardId, heroId);
    int32_t quality = [state[@"Quality"] intValue];
    NSArray<NSDictionary *> *stateAttrs = state[@"attributes"];
    if (quality < 0 || quality > 6 || stateAttrs.count < 2 || stateAttrs.count > 6 || pool == 0) {
        if (whyOut) *whyOut = @"未知卡牌/品质/池，或词条不足2、超过6槽；不会删除或覆盖用户词条";
        return nil;
    }
    NSString *w = nil;
    void *templates = XYZAdvCardTemplates(&w);
    NSMutableArray<NSNumber *> *catPtrs = nil;
    NSMutableDictionary *catalog = XYZAdvCardCatalog(&w, &catPtrs);
    if (!templates || !catalog || catalog.count == 0) {
        if (whyOut) *whyOut = @"模板或真实属性配置不可读";
        return nil;
    }
    void *cardAttrList = XYZAdvCardListField(card, @"Attribute", @"CardAttribute");
    NSArray<NSDictionary *> *cardAttrSnap = cardAttrList ? XYZAdvCardAttrSnapshot(card, NULL) : nil;
    if (!cardAttrList || !cardAttrSnap || cardAttrSnap.count != stateAttrs.count) {
        if (whyOut) *whyOut = @"原属性列表读取不一致";
        return nil;
    }
    NSArray<NSNumber *> *cardAttrPtrs = XYZAdvCardAttrPtrs(cardAttrList);

    int32_t tn = [XYZI2 listCount:templates];
    void *matchedTemplate = NULL;
    int matches = 0;
    for (int32_t i = 0; i < tn; i++) {
        void *tpl = [XYZI2 listItem:templates index:i];
        if (!tpl) continue;
        if (tpl == card) {
            if (whyOut) *whyOut = @"背包与配置模板共享对象/列表，拒绝修改";
            return nil;
        }
        void *tplAttrList = XYZAdvCardListField(tpl, @"Attribute", @"CardAttribute");
        if (tplAttrList && tplAttrList == cardAttrList) {
            if (whyOut) *whyOut = @"背包与配置模板共享对象/列表，拒绝修改";
            return nil;
        }
        int32_t tplId = 0;
        if (!XYZAdvCardReadIntField(tpl, @"id", &tplId)) {
            if (whyOut) *whyOut = @"模板ID不可读";
            return nil;
        }
        if (tplId != cardId) continue;
        matches++;
        matchedTemplate = tpl;
        if (!tplAttrList) {
            if (whyOut) *whyOut = @"模板属性引用不可读";
            return nil;
        }
        int32_t an = [XYZI2 listCount:tplAttrList];
        for (int32_t k = 0; k < an; k++) {
            void *ta = [XYZI2 listItem:tplAttrList index:k];
            if (XYZAdvCardPtrInNumbers(ta, cardAttrPtrs)) {
                if (whyOut) *whyOut = @"背包词条与模板共享对象";
                return nil;
            }
        }
    }
    if (matches != 1 || !matchedTemplate) {
        if (whyOut) *whyOut = @"卡牌模板缺失或重复";
        return nil;
    }
    if (!XYZAdvCardCheckTemplateFields(card, matchedTemplate, state, &w)) {
        if (whyOut) *whyOut = w ?: @"卡牌字段与真实模板冲突";
        return nil;
    }
    for (NSNumber *p in cardAttrPtrs) {
        if (XYZAdvCardPtrInNumbers((void *)(uintptr_t)p.unsignedLongLongValue, catPtrs)) {
            if (whyOut) *whyOut = @"背包与属性配置共享实例";
            return nil;
        }
    }
    NSArray<NSDictionary *> *allowed = XYZAdvCardAllowedPool(catalog, pool, &w);
    if (!allowed) {
        if (whyOut) *whyOut = w ?: @"允许池类型/范围/概率不可读";
        return nil;
    }
    // Base slots: 15 stat fields -> catalog attribute ID i+1 for positive stats.
    NSArray<NSString *> *statNames = XYZAdvCardStatNames();
    NSMutableArray<NSDictionary *> *templateBase = [NSMutableArray array];
    for (NSUInteger i = 0; i < statNames.count; i++) {
        NSString *sn = statNames[i];
        double sv = [state[sn] doubleValue];
        if (!(sv > 0)) continue;
        NSDictionary *cfg = catalog[@((int32_t)i + 1)];
        if (!cfg) {
            if (whyOut) *whyOut = @"基础属性配置缺失";
            return nil;
        }
        NSMutableDictionary *d = [cfg mutableCopy];
        d[@"Value"] = state[sn];
        [templateBase addObject:d];
    }
    BOOL baseOK = templateBase.count == 2 && stateAttrs.count >= 2 &&
                  [stateAttrs[0] isEqual:templateBase[0]] &&
                  [stateAttrs[1] isEqual:templateBase[1]];
    if (!baseOK) {
        NSArray *cur = stateAttrs.count >= 2 ? [stateAttrs subarrayWithRange:NSMakeRange(0, 2)] : stateAttrs;
        if (whyOut) *whyOut = [NSString stringWithFormat:
            @"前2槽与模板基础词条/数值冲突（当前 %@；模板 %@）；旧Quality-only卡也不自动修复基础槽",
            cur, templateBase];
        return nil;
    }
    // Existing random slots (index >= 2) must exactly match a real config row
    // and keep a value within [config Value, config ValueMax].
    for (NSUInteger idx = 2; idx < stateAttrs.count; idx++) {
        NSDictionary *d = stateAttrs[idx];
        int32_t aid = [d[@"ID"] intValue];
        NSDictionary *cfg = catalog[@(aid)];
        BOOL ok = XYZAdvCardFlashAllowed(pool, aid) && cfg != nil;
        if (ok) {
            NSMutableDictionary *copy = [d mutableCopy];
            if (!copy[@"Value"]) copy[@"Value"] = @(0);
            if (![copy isEqual:cfg]) ok = NO;
            else if (!XYZAdvCardFlashValue([d[@"Value"] doubleValue],
                                            [cfg[@"Value"] doubleValue],
                                            [cfg[@"ValueMax"] doubleValue])) ok = NO;
        }
        if (!ok) {
            if (whyOut) *whyOut = [NSString stringWithFormat:
                @"随机槽 %lu 不属于该卡真实允许池或数值不合法；保留并拒绝转换",
                (unsigned long)(idx + 1)];
            return nil;
        }
    }
    XYZTrace(@"[card-flash] plan pass uid=%@ slots=%lu pool=%d", uid,
             (unsigned long)stateAttrs.count, pool);
    return @{@"before": state, @"pool": @(pool), @"allowed": allowed};
}

+ (NSString *)cardFlashReasonUID:(NSString *)uid {
    XYZAdvCardClearError();
    if (![NSThread isMainThread]) return @"卡牌后端仅允许主线程调用；未访问游戏对象";
    if (XYZAdvCardWriting || XYZAdvCardBatchRunning) return @"卡牌写入/批量正在运行";
    if (XYZAdvCardSaveUncertain) return @"此前保存不确定，禁止后续卡写入，请重启检查存档";
    NSString *gateWhy = nil;
    if (!XYZAdvCheckWriteGate(&gateWhy)) return gateWhy ?: @"授权不可用";
    if (![self ready]) return @"游戏运行时尚未就绪";
    if (![uid isKindOfClass:[NSString class]] || uid.length == 0) return @"UID 无效";
    XYZTrace(@"[card-flash] preflight begin uid=%@ main=1", uid);
    void *manager = XYZAdvCardManagerRef();
    void *cards = manager ? XYZAdvCardCardsList(manager, NULL) : NULL;
    void *card = cards ? XYZAdvCardFindInListByUID(cards, uid, NULL, NULL) : NULL;
    NSString *reason = nil;
    if (!manager || !card) {
        reason = @"仅允许实时库存中UID唯一的未装备背包卡，或装备身份不可读";
    } else {
        NSString *why = nil;
        NSDictionary *plan = XYZAdvCardFlashPlan(manager, card, uid, &why);
        if (!plan) reason = why ?: @"转换条件不可读";
    }
    XYZTrace(@"[card-flash] preflight end uid=%@ eligible=%d reason=%@", uid, reason ? 0 : 1, reason ?: @"none");
    if (reason) XYZAdvCardLastError = [reason copy];
    return reason;
}

+ (BOOL)makeFlashInternalUID:(NSString *)uid error:(NSError **)error {
    if (error) *error = nil;
    if (XYZAdvCardSaveUncertain) {
        if (error) *error = XYZAdvCardFail(@"此前保存不确定，禁止后续卡写入，请重启检查存档");
        return NO;
    }
    NSString *gateWhy = nil;
    if (!XYZAdvCheckWriteGate(&gateWhy)) {
        if (error) *error = XYZAdvCardFail(gateWhy ?: @"授权不可用");
        return NO;
    }
    if (![self ready] || ![uid isKindOfClass:[NSString class]] || uid.length == 0) {
        if (error) *error = XYZAdvCardFail(@"UID 无效");
        return NO;
    }
    void *manager = XYZAdvCardManagerRef();
    void *cards = manager ? XYZAdvCardCardsList(manager, NULL) : NULL;
    void *card = cards ? XYZAdvCardFindInListByUID(cards, uid, NULL, NULL) : NULL;
    if (!manager || !cards || !card) {
        if (error) *error = XYZAdvCardFail(@"仅允许实时库存中UID唯一的未装备背包卡，或装备身份不可读");
        return NO;
    }
    NSString *why = nil;
    NSDictionary *plan = XYZAdvCardFlashPlan(manager, card, uid, &why);
    if (!plan) {
        if (error) *error = XYZAdvCardFail(why ?: @"转换条件不可读");
        return NO;
    }
    NSDictionary *before = plan[@"before"];
    NSDictionary *identity0 = XYZAdvCardLiveIdentity(card);
    NSDictionary *wire0 = XYZAdvCardFlashWire(card);
    if (!identity0 || !wire0) {
        if (error) *error = XYZAdvCardFail(@"卡牌瞬态身份读取失败；未修改");
        return NO;
    }
    void *cardAttrList = XYZAdvCardListField(card, @"Attribute", @"CardAttribute");
    void *saveMgr = XYZAdvCardSaveManagerRef();
    void *skillMgr = XYZAdvCardSkillManagerRef();
    if (!cardAttrList || !saveMgr || !XYZAdvCardResolveSaveMethods(saveMgr, NULL) ||
        !XYZAdvCardResolveListSetItem(cards, NULL) || !XYZAdvCardCreateSkillContract(skillMgr, NULL)) {
        if (error) *error = XYZAdvCardFail(@"保存/独立回读/列表提交/现存技能管理器精确方法不可用；未修改");
        return NO;
    }
    void *clone = XYZAdvCardClone(card, &why);
    if (!clone) {
        if (error) *error = XYZAdvCardFail(@"独立卡牌克隆失败；未修改");
        return NO;
    }
    NSDictionary *cloneState0 = XYZAdvCardQualityState(clone);
    NSDictionary *cloneIdentity0 = XYZAdvCardLiveIdentity(clone);
    if (!cloneState0 || ![cloneState0 isEqual:before] ||
        !cloneIdentity0 || ![cloneIdentity0 isEqual:identity0]) {
        if (error) *error = XYZAdvCardFail(@"克隆语义/UID/索引不一致");
        return NO;
    }
    NSArray *beforeAttrs = before[@"attributes"];
    NSMutableArray<NSDictionary *> *targetAttrs =
        [beforeAttrs isKindOfClass:[NSArray class]] ? [beforeAttrs mutableCopy] : [NSMutableArray array];
    NSArray<NSDictionary *> *allowed = plan[@"allowed"];
    int32_t pool = [plan[@"pool"] intValue];
    while (targetAttrs.count < 6) {
        int32_t roll = XYZAdvCardFlashRoll(allowed, pool);
        NSDictionary *pick = nil;
        for (NSDictionary *e in allowed) {
            if ([e[@"ID"] intValue] == roll) { pick = e; break; }
        }
        if (!pick) {
            if (error) *error = XYZAdvCardFail(@"真实允许池随机选择失败");
            return NO;
        }
        [targetAttrs addObject:pick];
    }
    if (targetAttrs.count != 6) {
        if (error) *error = XYZAdvCardFail(@"未知卡牌/品质/池，或词条不足2、超过6槽；不会删除或覆盖用户词条");
        return NO;
    }
    void *newList = XYZAdvCardNewListCopyClass(cardAttrList, &why);
    if (!newList) {
        if (error) *error = XYZAdvCardFail(@"独立属性列表构造失败");
        return NO;
    }
    NSArray<NSNumber *> *catPtrs = nil;
    NSMutableDictionary *catalog = XYZAdvCardCatalog(&why, &catPtrs);
    int32_t cardAttrCount = [XYZI2 listCount:cardAttrList];
    if (!catalog || cardAttrCount != (int32_t)[before[@"attributes"] count]) {
        if (error) *error = XYZAdvCardFail(@"候选构造期间配置/原词条失效");
        return NO;
    }
    void *templates = XYZAdvCardTemplates(&why);
    if (!templates) {
        if (error) *error = XYZAdvCardFail(@"候选构造期间模板不可读");
        return NO;
    }
    NSArray<NSNumber *> *tplAttrPtrs = XYZAdvCardTemplatesAttrPtrs(templates, &why);
    if (!tplAttrPtrs) {
        if (error) *error = XYZAdvCardFail(@"候选构造期间模板词条不可读");
        return NO;
    }
    NSArray<NSNumber *> *existingPtrs = XYZAdvCardAttrPtrs(cardAttrList);
    NSMutableArray<NSNumber *> *createdPtrs = [NSMutableArray array];
    for (NSDictionary *slotCfg in targetAttrs) {
        int32_t aid = [slotCfg[@"ID"] intValue];
        void *attr = XYZAdvCardCreateAttribute(manager, aid, &why);
        if (!attr) {
            if (error) *error = XYZAdvCardFail(@"官方属性克隆失败");
            return NO;
        }
        NSNumber *pp = @((unsigned long long)(uintptr_t)attr);
        if (XYZAdvCardPtrInNumbers(attr, catPtrs)) {
            if (error) *error = XYZAdvCardFail(@"属性构造返回配置共享对象");
            return NO;
        }
        if (XYZAdvCardPtrInNumbers(attr, existingPtrs)) {
            if (error) *error = XYZAdvCardFail(@"属性构造返回已有背包词条对象");
            return NO;
        }
        if (XYZAdvCardPtrInNumbers(attr, tplAttrPtrs)) {
            if (error) *error = XYZAdvCardFail(@"候选属性与模板共享对象；未提交");
            return NO;
        }
        if (XYZAdvCardPtrInNumbers(attr, createdPtrs)) {
            if (error) *error = XYZAdvCardFail(@"属性构造返回重复共享对象");
            return NO;
        }
        double dv = [slotCfg[@"Value"] doubleValue];
        if (!isfinite(dv) || !XYZAdvCardWriteFloat(attr, @"Value", (float)dv, &why)) {
            if (error) *error = XYZAdvCardFail(@"属性克隆完整字段/Obscured值不一致；未改库存");
            return NO;
        }
        NSDictionary *decoded = XYZAdvCardAttributeDict(attr, &why);
        if (!decoded || ![decoded isEqual:slotCfg]) {
            if (error) *error = XYZAdvCardFail(@"属性克隆完整字段/Obscured值不一致；未改库存");
            return NO;
        }
        if (!XYZAdvCardListAddAttr(newList, attr, &why)) {
            if (error) *error = XYZAdvCardFail(@"候选六槽列表添加失败");
            return NO;
        }
        [createdPtrs addObject:pp];
    }
    if (!XYZAdvCardSetAttributeList(clone, newList, &why)) {
        if (error) *error = XYZAdvCardFail(@"候选独立属性列表绑定失败");
        return NO;
    }
    if (!XYZAdvCardWriteInt(clone, @"Quality", 6, &why)) {
        if (error) *error = XYZAdvCardFail(@"候选Quality官方ObscuredInt构造失败");
        return NO;
    }
    // Skills: create official SkillData for positive template skill IDs, else
    // require/set nil. Reject old-card or duplicate shared instances.
    NSMutableArray<NSNumber *> *createdSkillPtrs = [NSMutableArray array];
    for (NSString *key in @[@"Skill", @"ExclusiveSkill"]) {
        NSString *field = [key isEqualToString:@"Skill"] ? @"cardSkill" : @"exclusiveCardSkill";
        int32_t skillId = [before[key] intValue];
        void *newSkill = NULL;
        if (skillId > 0) {
            newSkill = XYZAdvCardCreateSkill(skillMgr, skillId, &why);
            if (!newSkill) {
                if (error) *error = XYZAdvCardFail(@"官方CreateSkill失败；未修改库存");
                return NO;
            }
            for (NSString *oldField in @[@"cardSkill", @"exclusiveCardSkill"]) {
                void *oldSkill = [XYZI2 fieldObjectNamed:oldField on:card];
                if (newSkill == oldSkill) {
                    if (error) *error = XYZAdvCardFail(@"官方技能构造返回旧卡技能对象");
                    return NO;
                }
            }
            if (XYZAdvCardPtrInNumbers(newSkill, createdSkillPtrs)) {
                if (error) *error = XYZAdvCardFail(@"技能构造返回共享实例");
                return NO;
            }
            [createdSkillPtrs addObject:@((unsigned long long)(uintptr_t)newSkill)];
        }
        if (!XYZAdvCardSetSkill(clone, field, skillId, newSkill, &why)) {
            if (error) *error = XYZAdvCardFail(@"官方技能ID/Level/类型与模板不一致");
            return NO;
        }
    }
    NSMutableDictionary *expected = [before mutableCopy];
    expected[@"Quality"] = @6;
    expected[@"attributes"] = targetAttrs;
    NSDictionary *liveIdentity = XYZAdvCardLiveIdentity(clone);
    NSDictionary *cloneState = XYZAdvCardQualityState(clone);
    BOOL candOK = liveIdentity && [liveIdentity[@"index"] isEqual:identity0[@"index"]] &&
                  cloneState && [cloneState isEqual:expected] &&
                  XYZAdvCardSkillsValid(clone, expected);
    if (!candOK) {
        if (error) *error = XYZAdvCardFail(@"候选六槽/身份/技能完整校验失败");
        return NO;
    }
    NSMutableDictionary *backupDict = [before mutableCopy];
    backupDict[@"wire"] = wire0;
    if (!XYZAdvCardFlashRegisterWire(clone, wire0, &why)) {
        if (error) *error = XYZAdvCardFail(@"候选Num/Level对象映射保留失败；未提交");
        return NO;
    }
    {
        NSDictionary *payload = @{
            @"version": @3,
            @"operation": @"local-flash-six-slots",
            @"before": backupDict,
            @"index": identity0[@"index"] ?: @(-1),
            @"warning": @"Semantic backup; no automated disk rollback. Save may participate in original sync.",
        };
        if (!XYZAdvCardWriteBackup(@"flash", uid, payload, NULL)) {
            if (error) *error = XYZAdvCardFail(@"写前逐卡语义备份失败；未修改库存");
            return NO;
        }
    }
    {
        void *m2 = XYZAdvCardManagerRef();
        void *l2 = m2 ? XYZAdvCardCardsList(m2, NULL) : NULL;
        void *c2 = l2 ? XYZAdvCardFindInListByUID(l2, uid, NULL, NULL) : NULL;
        NSDictionary *s2 = c2 ? XYZAdvCardQualityState(c2) : nil;
        NSDictionary *i2 = c2 ? XYZAdvCardLiveIdentity(c2) : nil;
        NSDictionary *w2 = c2 ? XYZAdvCardFlashWire(c2) : nil;
        BOOL ok = (m2 == manager) && (l2 == cards) && (c2 == card) &&
                  s2 && [s2 isEqual:before] && i2 && [i2 isEqual:identity0] &&
                  w2 && [w2 isEqual:wire0] && XYZAdvCardIsUnequipped(m2, c2, uid, NULL);
        if (!ok) {
            if (error) *error = XYZAdvCardFail(@"写前UID/模板/装备/授权/语义状态发生变化；尚未提交");
            return NO;
        }
        NSDictionary *plan2 = XYZAdvCardFlashPlan(m2, c2, uid, NULL);
        if (!plan2 || ![plan2 isEqual:plan]) {
            if (error) *error = XYZAdvCardFail(@"写前预设计划已变化，未提交");
            return NO;
        }
    }
    if (XYZAdvCardSaveUncertain || !XYZAdvCheckWriteGate(NULL)) {
        if (error) *error = XYZAdvCardFail(@"授权失效或保存状态不确定；未提交");
        return NO;
    }
    return XYZAdvCardCommitAndVerify(manager, cards, card, clone, before, expected, identity0,
                                     wire0, newList, createdPtrs, liveIdentity, YES, error);
}

+ (BOOL)makeCardFlashUID:(NSString *)uid error:(NSError **)error {
    if (error) *error = nil;
    if (!_ox_inline_adv_ok(0xE63C8F0Du)) {
        if (error) *error = XYZAdvCardFail(OXS_E_AUTH_FAIL());
        return NO;
    }
    if (![NSThread isMainThread] || XYZAdvCardWriting || XYZAdvCardBatchRunning) {
        if (error) *error = XYZAdvCardFail(@"仅主线程且无其他卡牌写入时允许转换");
        return NO;
    }
    XYZAdvCardWriting = YES;
    XYZAdvCardClearError();
    BOOL ok = NO;
    @try {
        ok = [self makeFlashInternalUID:uid error:error];
    } @catch (NSException *e) {
        XYZAdvCardSaveUncertain = YES;
        if (error) *error = XYZAdvCardFail([NSString stringWithFormat:
            @"转换异常 %@；禁止后续卡写入，重启检查", e.name ?: @"?"]);
        ok = NO;
    }
    XYZAdvCardWriting = NO;
    if (error && !ok) *error = XYZAdvError(XYZAdvCardLastError ?: @"本地转换未完成");
    XYZTrace(@"[card-flash] write end uid=%@ ok=%d uncertain=%d reason=%@",
             uid ?: @"?", ok ? 1 : 0, XYZAdvCardSaveUncertain ? 1 : 0, XYZAdvCardLastError ?: @"none");
    return ok;
}

#pragma mark - Card red batch

static int32_t XYZAdvCardRedDecision(int32_t quality) {
    if (quality < 0 || quality > 6) return -1;
    return (quality >= 5) ? 0 : 1; // >=5 skip (red/UR), <5 apply Quality=5
}

static NSDictionary *XYZAdvCardArchiveState(void *card) {
    if (!card) return nil;
    NSString *uid = XYZAdvCardUidOf(card, NULL);
    if (uid.length == 0) return nil;
    int32_t cid = 0, q = 0;
    if (!XYZAdvCardReadIntField(card, @"id", &cid)) return nil;
    if (!XYZAdvCardReadIntField(card, @"Quality", &q)) return nil;
    NSArray<NSDictionary *> *attrs = XYZAdvCardAttrSnapshot(card, NULL);
    if (!attrs) return nil;
    return @{@"uid": uid, @"id": @(cid), @"Quality": @(q), @"attributes": attrs};
}

static NSDictionary *XYZAdvCardBatchSummary(void) {
    NSUInteger changed = 0, skipped = 0, failed = 0;
    for (NSDictionary *r in XYZAdvCardBatchResults ?: @[]) {
        NSString *s = r[@"status"];
        if ([s isEqualToString:@"changed"]) changed++;
        else if ([s isEqualToString:@"skipped"]) skipped++;
        else if ([s isEqualToString:@"failed"]) failed++;
    }
    NSUInteger total = XYZAdvCardBatchUIDs.count;
    NSUInteger processed = XYZAdvCardBatchResults.count;
    NSString *stopReason = nil;
    if (XYZAdvCardSaveUncertain) stopReason = @"保存状态不确定，禁止后续写";
    else if (XYZAdvCardBatchCancelled) stopReason = @"用户取消/离开卡牌页";
    else if (!XYZAdvCheckWriteGate(NULL)) stopReason = @"授权已失效";
    else stopReason = (XYZAdvCardBatchIndex >= total) ? @"全部处理完成" : @"处理中";
    return @{
        @"total": @(total),
        @"processed": @(processed),
        @"changed": @(changed),
        @"skipped": @(skipped),
        @"failed": @(failed),
        @"cancelled": @(total > processed ? total - processed : 0),
        @"results": [XYZAdvCardBatchResults copy] ?: @[],
        @"saveUncertain": @(XYZAdvCardSaveUncertain),
        @"stopReason": stopReason ?: @"处理中",
    };
}

+ (BOOL)cardRedBatchRunning {
    return XYZAdvCardBatchRunning;
}

+ (void)cancelCardRedBatch {
    if (XYZAdvCardBatchRunning) XYZAdvCardBatchCancelled = YES;
}

static void XYZAdvCardBatchStep(void);

static NSString *XYZAdvCardMakeRed(NSString *uid) {
    if (XYZAdvCardSaveUncertain) {
        XYZAdvCardFail(@"此前保存不确定；禁止修改，请重启并检查存档");
        return @"failed";
    }
    NSString *gateWhy = nil;
    if (!XYZAdvCheckWriteGate(&gateWhy)) {
        XYZAdvCardFail(gateWhy ?: @"授权不可用");
        return @"failed";
    }
    void *manager = XYZAdvCardManagerRef();
    void *cards = manager ? XYZAdvCardCardsList(manager, NULL) : NULL;
    void *card = cards ? XYZAdvCardFindInListByUID(cards, uid, NULL, NULL) : NULL;
    if (!manager || !cards || !card) {
        XYZAdvCardFail(@"实时库存UID不存在/重复/身份不可读");
        return @"failed";
    }
    {
        NSString *eqWhy = nil;
        if (!XYZAdvCardIsUnequipped(manager, card, uid, &eqWhy)) {
            XYZAdvCardFail(@"目标已装备或装备列表/身份不可读；仅允许背包卡");
            return @"failed";
        }
    }
    {
        NSString *tw = nil;
        void *templates = XYZAdvCardTemplates(&tw);
        if (!templates) {
            XYZAdvCardFail(@"精确静态卡牌模板不可用");
            return @"failed";
        }
        int32_t tn = [XYZI2 listCount:templates];
        for (int32_t i = 0; i < tn; i++) {
            if ([XYZI2 listItem:templates index:i] == card) {
                XYZAdvCardFail(@"库存与静态模板共享对象，拒绝修改");
                return @"failed";
            }
        }
    }
    NSDictionary *before = XYZAdvCardQualityState(card);
    if (!before) {
        XYZAdvCardFail(@"卡牌全字段/品质读取失败或出现未知品质，拒绝修改");
        return @"failed";
    }
    int32_t quality = [before[@"Quality"] intValue];
    int32_t decision = XYZAdvCardRedDecision(quality);
    if (decision < 0) {
        XYZAdvCardFail(@"卡牌全字段/品质读取失败或出现未知品质，拒绝修改");
        return @"failed";
    }
    if (decision == 0) {
        XYZAdvCardClearError();
        return @"skipped";
    }
    void *saveMgr = XYZAdvCardSaveManagerRef();
    if (!saveMgr || !XYZAdvCardResolveSaveMethods(saveMgr, NULL)) {
        XYZAdvCardFail(@"保存/独立回读精确签名不可用；尚未修改");
        return @"failed";
    }
    void *attrList = XYZAdvCardListField(card, @"Attribute", @"CardAttribute");
    NSDictionary *identity0 = XYZAdvCardLiveIdentity(card);
    if (!attrList || !identity0) {
        XYZAdvCardFail(@"瞬态索引/技能缓存身份读取失败；尚未修改");
        return @"failed";
    }
    {
        NSDictionary *payload = @{
            @"version": @2,
            @"operation": @"Quality-only red=5",
            @"before": before,
        };
        if (!XYZAdvCardWriteBackup(@"red", uid, payload, NULL)) {
            XYZAdvCardFail(@"品质修改前本地备份失败；尚未修改");
            return @"failed";
        }
    }
    // Post-backup state revalidation.
    {
        void *m2 = XYZAdvCardManagerRef();
        void *l2 = m2 ? XYZAdvCardCardsList(m2, NULL) : NULL;
        void *c2 = l2 ? XYZAdvCardFindInListByUID(l2, uid, NULL, NULL) : NULL;
        NSDictionary *s2 = c2 ? XYZAdvCardQualityState(c2) : nil;
        NSDictionary *i2 = c2 ? XYZAdvCardLiveIdentity(c2) : nil;
        void *a2 = c2 ? XYZAdvCardListField(c2, @"Attribute", @"CardAttribute") : NULL;
        BOOL ok = (m2 == manager) && (l2 == cards) && (c2 == card) &&
                  s2 && [s2 isEqual:before] && i2 && [i2 isEqual:identity0] &&
                  (a2 == attrList) && XYZAdvCardIsUnequipped(m2, c2, uid, NULL);
        if (!ok) {
            XYZAdvCardFail(@"备份期间库存/UID/字段/装备状态变化；尚未修改");
            return @"failed";
        }
    }
    if (XYZAdvCardBatchCancelled || !XYZAdvCheckWriteGate(NULL)) {
        XYZAdvCardFail(@"批量已取消或授权失效；尚未修改");
        return @"failed";
    }
    NSMutableDictionary *expected = [before mutableCopy];
    expected[@"Quality"] = @5;
    NSDictionary *archiveBefore = XYZAdvCardArchiveState(card);
    if (!archiveBefore) {
        XYZAdvCardFail(@"持久化字段快照失败；尚未修改");
        return @"failed";
    }
    NSMutableDictionary *expectedArchive = [archiveBefore mutableCopy];
    expectedArchive[@"Quality"] = @5;
    XYZTrace(@"[card-red] mutate BEFORE uid=%@ quality=%d -> 5 Quality-only", uid, quality);
    {
        NSString *w = nil;
        BOOL wrote = XYZAdvCardWriteInt(card, @"Quality", 5, &w);
        NSDictionary *sNow = XYZAdvCardQualityState(card);
        NSDictionary *iNow = XYZAdvCardLiveIdentity(card);
        void *aNow = XYZAdvCardListField(card, @"Attribute", @"CardAttribute");
        BOOL memOK = wrote && sNow && [sNow isEqual:expected] && iNow && [iNow isEqual:identity0] && (aNow == attrList);
        if (!memOK) {
            BOOL restored = NO;
            if (XYZAdvCardWriteInt(card, @"Quality", quality, NULL)) {
                NSDictionary *rs = XYZAdvCardQualityState(card);
                restored = rs && [rs isEqual:before];
            }
            if (!restored) XYZAdvCardSaveUncertain = YES;
            XYZAdvCardFail([NSString stringWithFormat:@"品质内存写入校验失败；恢复=%d；未保存", restored ? 1 : 0]);
            return @"failed";
        }
    }
    BOOL saveInvoked = NO;
    BOOL independentVerified = NO;
    {
        XYZTrace(@"[card-red] SaveCdList BEFORE uid=%@", uid);
        saveInvoked = XYZAdvCardSaveCardList(saveMgr, cards, NULL);
        if (saveInvoked) {
            void *readList = XYZAdvCardReadCardList(saveMgr, NULL);
            if (readList) {
                int32_t rn = 0;
                if (XYZAdvCardListItemsValid(readList, @"CardData", @"CardData", 50000, &rn, NULL)) {
                    void *readCard = XYZAdvCardFindInListByUID(readList, uid, NULL, NULL);
                    NSDictionary *rArch = readCard ? XYZAdvCardArchiveState(readCard) : nil;
                    if (readCard && (readList != cards) && (readCard != card) &&
                        rArch && [rArch isEqual:expectedArchive]) {
                        void *m3 = XYZAdvCardManagerRef();
                        void *l3 = m3 ? XYZAdvCardCardsList(m3, NULL) : NULL;
                        void *c3 = l3 ? XYZAdvCardFindInListByUID(l3, uid, NULL, NULL) : NULL;
                        NSDictionary *a3 = c3 ? XYZAdvCardArchiveState(c3) : nil;
                        if (m3 == manager && l3 == cards && c3 == card &&
                            a3 && [a3 isEqual:expectedArchive]) {
                            independentVerified = YES;
                        }
                    }
                }
            }
        }
        XYZTrace(@"[card-red] SaveCdList AFTER uid=%@ invoked=%d independent-verified=%d",
                 uid, saveInvoked ? 1 : 0, independentVerified ? 1 : 0);
    }
    if (saveInvoked && independentVerified) {
        XYZAdvCardClearError();
        return @"changed";
    }
    XYZAdvCardSaveUncertain = YES;
    BOOL restored = NO;
    if (XYZAdvCardWriteInt(card, @"Quality", quality, NULL)) {
        NSDictionary *rs = XYZAdvCardQualityState(card);
        restored = rs && [rs isEqual:before];
    }
    XYZAdvCardFail([NSString stringWithFormat:
        @"保存/独立回读未确认；内存恢复=%d，磁盘可能已写入；禁止后续写，请重启检查", restored ? 1 : 0]);
    return @"failed";
}

+ (BOOL)startCardRedBatchUIDs:(NSArray<NSString *> *)uids
                     progress:(void (^)(NSDictionary *summary))progress
                   completion:(void (^)(NSDictionary *summary))completion {
    XYZAdvCardClearError();
    if (![NSThread isMainThread]) {
        XYZAdvCardFail(@"卡牌后端仅允许主线程调用；未访问游戏对象");
        return NO;
    }
    if (XYZAdvCardWriting || XYZAdvCardBatchRunning) {
        XYZAdvCardFail(@"卡牌写入/批量正在运行，拒绝重入");
        return NO;
    }
    if (XYZAdvCardSaveUncertain) {
        XYZAdvCardFail(@"此前保存不确定；重启游戏并检查存档后才可修改");
        return NO;
    }
    if (!XYZAdvCheckWriteGate(NULL) || !_ox_inline_adv_ok(0xF74D900Eu)) {
        XYZAdvCardFail(@"授权不可用，操作已停止");
        return NO;
    }
    if (![uids isKindOfClass:[NSArray class]] || uids.count < 1 || uids.count > 50000) {
        XYZAdvCardFail(@"请勾选1至50000张卡牌");
        return NO;
    }
    NSMutableArray<NSString *> *clean = [NSMutableArray arrayWithCapacity:uids.count];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (id obj in uids) {
        if (![obj isKindOfClass:[NSString class]]) {
            XYZAdvCardFail(@"UID必须为不重复的正十进制字符串");
            return NO;
        }
        NSString *s = (NSString *)obj;
        if (s.length == 0 || s.length > 19 || [s hasPrefix:@"0"] || [seen containsObject:s]) {
            XYZAdvCardFail(@"UID必须为不重复的正十进制字符串");
            return NO;
        }
        if (!XYZAdvCardIsDecimalDigits(s)) {
            XYZAdvCardFail(@"UID不是十进制字符串");
            return NO;
        }
        [seen addObject:s];
        [clean addObject:[s copy]];
    }
    XYZAdvCardClearError();
    XYZAdvCardBatchUIDs = [clean copy];
    XYZAdvCardBatchResults = [NSMutableArray array];
    XYZAdvCardBatchIndex = 0;
    XYZAdvCardBatchCancelled = NO;
    XYZAdvCardBatchRunning = YES;
    XYZAdvCardBatchProgress = [progress copy];
    XYZAdvCardBatchCompletion = [completion copy];
    dispatch_async(dispatch_get_main_queue(), ^{ XYZAdvCardBatchStep(); });
    return YES;
}

static void XYZAdvCardBatchStep(void) {
    if (!XYZAdvCardBatchRunning) return;
    BOOL mustStop = (XYZAdvCardBatchIndex >= XYZAdvCardBatchUIDs.count) ||
                    XYZAdvCardBatchCancelled || XYZAdvCardSaveUncertain ||
                    !XYZAdvCheckWriteGate(NULL);
    if (mustStop) {
        NSDictionary *summary = XYZAdvCardBatchSummary();
        void (^done)(NSDictionary *) = XYZAdvCardBatchCompletion;
        void (^prog)(NSDictionary *) = XYZAdvCardBatchProgress;
        XYZAdvCardBatchRunning = NO;
        XYZAdvCardBatchUIDs = nil;
        XYZAdvCardBatchResults = nil;
        XYZAdvCardBatchProgress = nil;
        XYZAdvCardBatchCompletion = nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (prog) prog(summary);
            if (done) done(summary);
        });
        return;
    }
    NSString *uid = XYZAdvCardBatchUIDs[XYZAdvCardBatchIndex];
    XYZAdvCardBatchIndex++;
    XYZAdvCardWriting = YES;
    XYZAdvCardClearError();
    NSString *status = @"failed";
    @try {
        status = XYZAdvCardMakeRed(uid) ?: @"failed";
    } @catch (NSException *e) {
        XYZAdvCardSaveUncertain = YES;
        XYZAdvCardFail([NSString stringWithFormat:@"品质操作异常 %@；状态不确定，禁止后续写", e.name ?: @"?"]);
        status = @"failed";
    }
    XYZAdvCardWriting = NO;
    NSString *message = nil;
    if ([status isEqualToString:@"changed"]) {
        message = @"Quality=5 已保存并独立回读；其它字段保持";
    } else if ([status isEqualToString:@"skipped"]) {
        message = @"已红/UR，跳过不降级";
    } else {
        message = XYZAdvCardLastError ?: @"品质操作失败";
        status = @"failed";
    }
    NSDictionary *result = @{@"uid": uid, @"status": status, @"message": message ?: @""};
    [XYZAdvCardBatchResults addObject:result];
    XYZTrace(@"[card-red] result %@", result);
    if (XYZAdvCardBatchProgress) {
        NSDictionary *summary = XYZAdvCardBatchSummary();
        XYZAdvCardBatchProgress(summary);
    }
    dispatch_async(dispatch_get_main_queue(), ^{ XYZAdvCardBatchStep(); });
}

#pragma mark - Card diagnostics

+ (NSString *)cardDiagnostics {
    NSMutableString *out = [NSMutableString string];
    @try {
        [out appendFormat:@"cardModule: error=%@ writing=%d batchRunning=%d saveUncertain=%d\n",
         XYZAdvCardLastError ?: @"none", XYZAdvCardWriting ? 1 : 0,
         XYZAdvCardBatchRunning ? 1 : 0, XYZAdvCardSaveUncertain ? 1 : 0];
        void *mgr = XYZAdvCardManagerRef();
        void *mgrClass = mgr ? XYZAdvObjectClass(mgr) : NULL;
        const char *mgrName = mgrClass ? [[XYZI2 classNameOf:mgr] UTF8String] : "-";
        [out appendFormat:@"CardMgr: %s manager=%p class=%s\n",
         mgr ? "OK" : "MISSING", mgr, mgrName ?: "?"];
        if (mgrClass) {
            [out appendFormat:@"  get_CardList: %@\n",
             XYZAdvContractBreakdown(mgrClass, "get_CardList", @[], @"System.Collections.Generic.List<CardData>", NO)];
            [out appendFormat:@"  get_CardEquipList: %@\n",
             XYZAdvContractBreakdown(mgrClass, "get_CardEquipList", @[], @"System.Collections.Generic.List<CardData>", NO)];
            [out appendFormat:@"  GetCardAttributePoolType: %@\n",
             XYZAdvContractBreakdown(mgrClass, "GetCardAttributePoolType", @[@"CardData"], @"System.Int32", NO)];
            [out appendFormat:@"  GetCardAttributePool: %@\n",
             XYZAdvContractBreakdown(mgrClass, "GetCardAttributePool", @[@"System.Int32"],
                                     @"System.Collections.Generic.List<CardAttribute>", NO)];
            [out appendFormat:@"  CreateCardAttribute: %@\n",
             XYZAdvContractBreakdown(mgrClass, "CreateCardAttribute", @[@"System.Int32"], @"CardAttribute", NO)];
            [out appendFormat:@"  IsExclusiveLockedAttribute: %@\n",
             XYZAdvContractBreakdown(mgrClass, "IsExclusiveLockedAttribute",
                                     @[@"CardData", @"System.Int32"], @"System.Boolean", NO)];
        }
        NSString *cardsWhy = nil;
        void *cards = mgr ? XYZAdvCardCardsList(mgr, &cardsWhy) : NULL;
        [out appendFormat:@"  get_CardList count=%d%@\n",
         cards ? [XYZI2 listCount:cards] : -1,
         (!cards && cardsWhy.length) ? [NSString stringWithFormat:@" why=%@", cardsWhy] : @""];
        if (cards) {
            int32_t n = [XYZI2 listCount:cards];
            int32_t shown = 0;
            for (int32_t i = 0; i < n && shown < 3; i++) {
                void *card = [XYZI2 listItem:cards index:i];
                NSString *uid = XYZAdvCardUidOf(card, NULL);
                int32_t cid = 0, q = 0, poolType = -99;
                XYZAdvCardReadIntField(card, @"id", &cid);
                BOOL haveQ = XYZAdvCardReadIntField(card, @"Quality", &q);
                NSString *name = XYZAdvCardStringField(card, @"name");
                if (mgrClass) {
                    void *params[1] = { card };
                    void *exc = NULL; NSString *w = nil;
                    void *r = XYZAdvInvokeExact(mgr, mgrClass, "GetCardAttributePoolType", @"System.Int32",
                                                @[@"CardData"], params, &exc, &w);
                    int32_t pt = 0;
                    if (!exc && !w && r && [XYZI2 readIntFromObject:r value:&pt]) poolType = pt;
                }
                void *attrList = XYZAdvCardListField(card, @"Attribute", @"CardAttribute");
                [out appendFormat:@"  card[%d]: uid=%@ id=%d quality=%d%s name=%@ attrs=%d poolType=%d\n",
                 i, uid ?: @"?", cid, haveQ ? q : -1, haveQ ? "" : "(unknown)", name ?: @"?",
                 attrList ? [XYZI2 listCount:attrList] : -1, poolType];
                shown++;
            }
        }
        void *dmClass = OXAdvCls(@"data_mgr");
        void *dmObj = XYZAdvCardDataManagerRef();
        NSString *tplWhy = nil;
        void *tplList = XYZAdvCardTemplates(&tplWhy);
        NSString *catalogWhy = nil;
        NSMutableDictionary *catalog = XYZAdvCardCatalog(&catalogWhy, NULL);
        [out appendFormat:@"DataManager: class=%s dm=%p Cards=%p(%d%@) CardAttributes=%p(%d) catalogWhy=%@\n",
         dmClass ? "OK" : "MISSING", dmObj, tplList, tplList ? [XYZI2 listCount:tplList] : -1,
         (!tplList && tplWhy.length) ? [NSString stringWithFormat:@":%@", tplWhy] : @"",
         catalog, catalog ? (int)catalog.count : -1, catalogWhy ?: @"none"];
        void *saveMgr = XYZAdvCardSaveManagerRef();
        void *saveClass = saveMgr ? XYZAdvObjectClass(saveMgr) : NULL;
        [out appendFormat:@"SaveDatas: %s SaveCdList=%@ ReadCdList=%@\n",
         saveMgr ? "OK" : "MISSING",
         saveClass ? XYZAdvContractBreakdown(saveClass, OXAdvMthC(@"save_card_list"),
                                             @[@"System.Collections.Generic.List<CardData>"], @"System.Void", NO) : @"-",
         saveClass ? XYZAdvContractBreakdown(saveClass, OXAdvMthC(@"read_card_list"), @[],
                                             @"System.Collections.Generic.List<CardData>", NO) : @"-"];
        void *skillMgr = XYZAdvCardSkillManagerRef();
        void *skillClass = skillMgr ? XYZAdvObjectClass(skillMgr) : NULL;
        const char *skillName = skillClass ? [[XYZI2 classNameOf:skillMgr] UTF8String] : "-";
        [out appendFormat:@"SkillDataManager: %s class=%s CreateSkill(inst)=%@ CreateSkill(static)=%@\n",
         skillMgr ? "OK" : "MISSING", skillName ?: "?",
         skillClass ? XYZAdvContractBreakdown(skillClass, "CreateSkill", @[@"System.Int32"], @"SkillData", NO) : @"-",
         skillClass ? XYZAdvContractBreakdown(skillClass, "CreateSkill", @[@"System.Int32"], @"SkillData", YES) : @"-"];
        void *gsClass = OXAdvCls(@"goods_save");
        void *wireClass = OXAdvCls(@"wire_state");
        [out appendFormat:@"Wire: GoodsSaveData=%s ctor=%@ WireState=%s Apply=%@ Register=%@\n",
         gsClass ? "OK" : "MISSING",
         gsClass ? XYZAdvContractBreakdown(gsClass, ".ctor", @[], @"System.Void", NO) : @"-",
         wireClass ? "OK" : "MISSING",
         wireClass ? XYZAdvContractBreakdown(wireClass, "Apply", @[@"System.Object", @"GoodsSaveData"], @"System.Void", YES) : @"-",
         wireClass ? XYZAdvContractBreakdown(wireClass, "Register",
                                             @[@"System.Object", @"System.Int32", @"System.Int32"], @"System.Void", YES) : @"-"];
        NSArray<NSDictionary *> *opts = [self cardAttributeOptions];
        [out appendFormat:@"attributeOptions count=%lu", (unsigned long)opts.count];
        for (NSUInteger i = 0; i < opts.count && i < 5; i++) {
            NSDictionary *d = opts[i];
            [out appendFormat:@" | %@=%@(%@, type=%@, val=%@, max=%@)", d[@"id"], d[@"name"], d[@"key"],
             d[@"type"], d[@"value"], d[@"valueMax"]];
        }
        [out appendString:@"\n"];
    } @catch (NSException *e) {
        [out appendFormat:@"cardDiagnostics exception: %@\n", e.name ?: @"?"];
    }
    return out;
}

#pragma mark - Skin batch star (v41.0.2)

+ (NSDictionary *)skinBatchSnapshot {
    if (![self ready] || !XYZAdvSkinMgr() || !XYZAdvRoleManagerRef()) return nil;
    void *rm = XYZAdvRoleManagerRef();
    void *rc = XYZAdvObjectClass(rm);
    void *ui = XYZAdvUIMgr();
    void *uic = XYZAdvObjectClass(ui);
    void *sm = XYZAdvSkinMgr();
    void *smc = XYZAdvObjectClass(sm);
    if (!rm || !rc || !ui || !uic || !sm || !smc) return nil;
    if (!XYZAdvMethodContract(rc, "get_SkinList", @[], @"System.Collections.Generic.List<HeroData>", NO) ||
        !XYZAdvMethodContract(rc, "get_SkinLevelList", @[], @"System.Collections.Generic.List<HeroData>", NO) ||
        !XYZAdvMethodContract(uic, "GetRoleSkinList", @[@"System.Int32"], @"System.Collections.Generic.List<System.Int32>", NO) ||
        !XYZAdvMethodContract(smc, "getSkinLevel", @[@"System.Int32"], @"System.Int32", NO)) {
        return nil;
    }
    void *roleList = XYZAdvRoleListOf(rm);
    void *exc = NULL;
    NSString *why = nil;
    void *skinList = XYZAdvInvokeExact(rm, rc, "get_SkinList", @"System.Collections.Generic.List<HeroData>",
                                       @[], NULL, &exc, &why);
    if (exc || why) skinList = NULL;
    exc = NULL; why = nil;
    void *levelList = XYZAdvInvokeExact(rm, rc, "get_SkinLevelList", @"System.Collections.Generic.List<HeroData>",
                                        @[], NULL, &exc, &why);
    if (exc || why) levelList = NULL;
    if (!roleList || !skinList || !levelList ||
        skinList == roleList || levelList == roleList || skinList == levelList) return nil;
    int32_t roleN = [XYZI2 listCount:roleList];
    if (roleN < 0 || roleN > 4096) return nil;
    NSMutableArray<NSDictionary *> *roles = [NSMutableArray arrayWithCapacity:(NSUInteger)roleN];
    NSMutableSet<NSNumber *> *ids = [NSMutableSet set];
    for (int32_t i = 0; i < roleN; i++) {
        void *h = [XYZI2 listItem:roleList index:i];
        int32_t rid = 0, own = 0, cur = 0;
        if (!h || !XYZAdvReadFieldInt(h, @"RoleID", &rid)) return nil;
        if (!XYZAdvReadFieldInt(h, @"isOwn", &own)) own = -1;
        if (!XYZAdvReadFieldInt(h, @"curSkin", &cur)) cur = -1;
        [roles addObject:@{@"id": @(rid), @"isOwn": @(own), @"curSkin": @(cur)}];
        if (own > 0 && rid > 0) {
            int32_t fam = 0, fidx = -1, fcnt = 0;
            if (XYZAdvResolveFamilyIdentity(h, rid, &fam, &fidx, &fcnt, NULL, NULL) && fam > 0) {
                [ids addObject:@(fam)];
            }
        }
    }
    NSMutableArray<NSDictionary *> *skinRecords = [NSMutableArray array];
    int32_t skinN = [XYZI2 listCount:skinList];
    if (skinN < 0 || skinN > 4096) return nil;
    for (int32_t i = 0; i < skinN; i++) {
        void *h = [XYZI2 listItem:skinList index:i];
        int32_t rid = 0, own = 0;
        if (!h || !XYZAdvReadFieldInt(h, @"RoleID", &rid) || rid <= 0) return nil;
        if (!XYZAdvReadFieldInt(h, @"isOwn", &own)) own = -1;
        [skinRecords addObject:@{@"id": @(rid), @"isOwn": @(own)}];
        [ids addObject:@(rid)];
    }
    NSMutableArray<NSDictionary *> *levelRecords = [NSMutableArray array];
    int32_t levelN = [XYZI2 listCount:levelList];
    if (levelN < 0 || levelN > 4096) return nil;
    for (int32_t i = 0; i < levelN; i++) {
        void *h = [XYZI2 listItem:levelList index:i];
        int32_t rid = 0, own = 0;
        if (!h || !XYZAdvReadFieldInt(h, @"RoleID", &rid) || rid <= 0) return nil;
        if (!XYZAdvReadFieldInt(h, @"isOwn", &own)) own = -1;
        [levelRecords addObject:@{@"id": @(rid), @"isOwn": @(own)}];
        [ids addObject:@(rid)];
    }
    if (ids.count > 4096) return nil;
    NSMutableDictionary<NSString *, NSNumber *> *levels = [NSMutableDictionary dictionary];
    for (NSNumber *sidN in ids) {
        int32_t sid = sidN.intValue;
        void *gp[1] = { &sid };
        exc = NULL; why = nil;
        void *box = XYZAdvInvokeExact(sm, smc, "getSkinLevel", @"System.Int32",
                                      @[@"System.Int32"], gp, &exc, &why);
        int32_t lv = 0;
        if (exc || why || !box || ![XYZI2 readIntFromObject:box value:&lv]) return nil;
        levels[[NSString stringWithFormat:@"%d", sid]] = @(lv);
    }
    return @{
        @"roles": roles,
        @"skinRecords": skinRecords,
        @"skinLevelRecords": levelRecords,
        @"levels": levels,
    };
}

+ (BOOL)skinBatchSetSkin:(NSDictionary *)item
             targetLevel:(int)targetLevel
        expectedSnapshot:(NSDictionary *)expectedSnapshot
           afterSnapshot:(NSDictionary **)afterSnapshot
                   error:(NSError **)error {
    if (error) *error = nil;
    if (afterSnapshot) *afterSnapshot = nil;
    if (![item isKindOfClass:[NSDictionary class]]) {
        if (error) *error = XYZAdvError(@"目标皮肤参数无效");
        return NO;
    }
    int skinId = [item[@"skinId"] intValue];
    int baseId = [item[@"baseId"] intValue];
    int current = [item[@"level"] intValue];
    if (skinId <= 0 || baseId <= 0 ||
        targetLevel < 0 || targetLevel > 25) {
        if (error) *error = XYZAdvError(@"目标皮肤参数无效");
        return NO;
    }
    NSDictionary *pre = [self skinBatchSnapshot];
    if (!pre) {
        if (error) *error = XYZAdvError(@"皮肤快照读取失败，已停止批次");
        return NO;
    }
    if (expectedSnapshot && ![pre isEqual:expectedSnapshot]) {
        if (error) *error = XYZAdvError(@"批次快照已变化，已停止；请刷新后重试");
        return NO;
    }
    NSString *key = [NSString stringWithFormat:@"%d", skinId];
    NSDictionary *preLevels = pre[@"levels"];
    NSNumber *curN = [preLevels isKindOfClass:[NSDictionary class]] ? preLevels[key] : nil;
    if (!curN) {
        if (error) *error = XYZAdvError(@"目标皮肤未拥有或记录缺失");
        return NO;
    }
    if (curN.intValue == targetLevel) {
        if (afterSnapshot) *afterSnapshot = pre;
        return YES;
    }
    if (curN.intValue != current) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"当前星级已变化（%d，读取为 %d），请刷新后重试",
                                          curN.intValue, current]);
        return NO;
    }
    NSError *e = nil;
    if (![self setSkinLevel:skinId baseId:baseId level:targetLevel error:&e]) {
        if (error) *error = e ?: XYZAdvError(@"皮肤升星失败");
        return NO;
    }
    NSDictionary *post = [self skinBatchSnapshot];
    if (!post) {
        if (error) *error = XYZAdvError(@"升星后快照读取失败；请重启核对");
        return NO;
    }
    // Transition check: RoleList/SkinList unchanged; SkinLevelList records
    // unchanged except the target skin may be added; only the target skin's
    // level value may change and must equal targetLevel.
    BOOL ok = [pre[@"roles"] isEqualToArray:post[@"roles"]] &&
              [pre[@"skinRecords"] isEqualToArray:post[@"skinRecords"]];
    if (ok) {
        NSMutableArray *a = [NSMutableArray array];
        NSMutableArray *b = [NSMutableArray array];
        for (NSDictionary *r in pre[@"skinLevelRecords"] ?: @[]) {
            if ([r[@"id"] intValue] != skinId) [a addObject:r];
        }
        for (NSDictionary *r in post[@"skinLevelRecords"] ?: @[]) {
            if ([r[@"id"] intValue] != skinId) [b addObject:r];
        }
        ok = [a isEqualToArray:b];
    }
    if (ok) {
        NSDictionary *lvA = pre[@"levels"];
        NSDictionary *lvB = post[@"levels"];
        NSMutableSet<NSString *> *allKeys = [NSMutableSet setWithArray:lvA.allKeys];
        [allKeys addObjectsFromArray:lvB.allKeys];
        for (NSString *k in allKeys) {
            if ([k isEqualToString:key]) {
                if (!lvB[k] || [lvB[k] intValue] != targetLevel) { ok = NO; break; }
            } else if (!lvA[k] || !lvB[k] || ![lvA[k] isEqual:lvB[k]]) {
                ok = NO; break;
            }
        }
    }
    if (!ok) {
        if (error) *error = XYZAdvError(@"升星后快照校验失败：仅目标皮肤星级应变化；已停止批次，请核对");
        return NO;
    }
    if (afterSnapshot) *afterSnapshot = post;
    return YES;
}

#pragma mark - Hero ties module (v41.0.9)

static BOOL XYZAdvTiesWriting = NO;
static BOOL XYZAdvTiesSaveUncertain = NO;

static void *XYZAdvTiesObscuredIntClass(void) {
    void *cls = [XYZI2 classInNamespace:"" name:"ObscuredInt"];
    if (cls && [[XYZI2 typeNameOfClass:cls] isEqualToString:@"ObscuredInt"]) return cls;
    void *cls2 = [XYZI2 classNamed:"ObscuredInt"];
    if (cls2 && [[XYZI2 typeNameOfClass:cls2] isEqualToString:@"ObscuredInt"]) return cls2;
    return NULL;
}

static BOOL XYZAdvTiesReadLimit(const char *fieldName, int32_t *outValue) {
    if (outValue) *outValue = 0;
    if (!fieldName || !outValue) return NO;
    void *klass = [XYZI2 classInNamespace:OXAdvClsC(@"ties_ns") name:OXAdvClsC(@"ties_action")];
    if (!klass) return NO;
    return [XYZI2 readStaticInt32LiteralOfClass:klass field:fieldName value:outValue];
}

static void *XYZAdvTiesArrayOf(void *hero) {
    if (!hero) return NULL;
    void *hc = XYZAdvObjectClass(hero);
    if (!hc) return NULL;
    NSString *tn = [XYZI2 typeNameOfFieldNamed:OXAdvFld(@"ties_level") onClass:hc];
    if (!tn || ![tn isEqualToString:@"ObscuredInt[]"]) return NULL;
    return [XYZI2 fieldObjectNamed:OXAdvFld(@"ties_level") on:hero];
}

static NSString *XYZAdvTiesCheckOwnRetType(void *mgrClass) {
    if (!mgrClass) return nil;
    NSArray<NSString *> *cands = @[
        @"System.Boolean",
        @"CodeStage.AntiCheat.ObscuredTypes.ObscuredBool",
        @"ObscuredBool",
    ];
    for (NSString *rt in cands) {
        if ([XYZI2 resolveMethodExact:"CheckRoleOwnOrNot" argc:1 onClassOrParents:mgrClass
                           wantStatic:NO retType:rt params:@[@"HeroData"] reason:NULL]) {
            return rt;
        }
    }
    return nil;
}

static BOOL XYZAdvTiesCheckHeroOwned(void *mgr, void *hero) {
    if (!mgr || !hero) return NO;
    int32_t ownField = -1;
    if (XYZAdvReadFieldInt(hero, @"isOwn", &ownField) && ownField == 0) return NO;
    void *mc = XYZAdvObjectClass(mgr);
    NSString *retType = XYZAdvTiesCheckOwnRetType(mc);
    if (!retType) return NO;
    void *params[1] = { hero };
    void *exc = NULL;
    NSString *why = nil;
    void *rv = XYZAdvInvokeExact(mgr, mc, "CheckRoleOwnOrNot", retType, @[@"HeroData"], params, &exc, &why);
    int32_t okb = 0;
    if (exc || why || !rv || ![XYZI2 readIntFromObject:rv value:&okb]) return NO;
    return okb != 0;
}

static void *XYZAdvTiesFindRoleInList(void *mgr, int32_t roleID) {
    if (!mgr || roleID <= 0) return NULL;
    void *mc = XYZAdvObjectClass(mgr);
    if (!mc) return NULL;
    int32_t rid = roleID;
    void *params[1] = { &rid };
    void *exc = NULL;
    NSString *why = nil;
    void *h = XYZAdvInvokeExact(mgr, mc, "FindRoleInRolelist", @"HeroData", @[@"System.Int32"], params, &exc, &why);
    if (exc || why) return NULL;
    return h;
}

static BOOL XYZAdvTiesInspectRole(int32_t roleID, void *mgr, void **outHero, BOOL *outOwned) {
    if (outHero) *outHero = NULL;
    if (outOwned) *outOwned = NO;
    if (!mgr || roleID <= 0) return NO;
    void *mc = XYZAdvObjectClass(mgr);
    if (!mc) return NO;
    void *exc = NULL;
    NSString *why = nil;
    void *list = XYZAdvInvokeExact(mgr, mc, "get_RoleList", @"System.Collections.Generic.List<HeroData>",
                                   @[], NULL, &exc, &why);
    if (exc || why || !list) return NO;
    int32_t n = [XYZI2 listCount:list];
    if (n <= 0 || n > 4096) return NO;
    void *heroClass = OXAdvCls(@"hero_data");
    if (!heroClass) return NO;
    void *found = NULL;
    int matches = 0;
    for (int32_t i = 0; i < n; i++) {
        void *it = [XYZI2 listItem:list index:i];
        if (!it || XYZAdvObjectClass(it) != heroClass) continue;
        int32_t rid = 0;
        if (!XYZAdvReadFieldInt(it, @"RoleID", &rid)) return NO;
        if (rid == roleID) {
            matches++;
            found = it;
            if (matches > 1) return NO;
        }
    }
    if (matches != 1 || !found) return NO;
    BOOL owned = XYZAdvTiesCheckHeroOwned(mgr, found);
    if (outHero) *outHero = found;
    if (outOwned) *outOwned = owned;
    return YES;
}

static void XYZAdvTiesFreeHandles(NSMutableArray<NSNumber *> *handles) {
    if (!handles.count) return;
    for (NSNumber *hn in handles) {
        uint32_t h = hn.unsignedIntValue;
        if (h != 0) [XYZI2 gcHandleFree:h];
    }
    [handles removeAllObjects];
}

static NSArray<NSNumber *> *XYZAdvTiesReadArray(void *array,
                                                NSMutableArray<NSNumber *> *handlesOut,
                                                BOOL traceCalls) {
    if (!array) return nil;
    int32_t n = [XYZI2 arrayLength:array];
    if (n <= 0 || n > 32) return nil;
    void *arrClass = XYZAdvObjectClass(array);
    void *obscuredCls = XYZAdvTiesObscuredIntClass();
    if (!arrClass || !obscuredCls) return nil;
    NSMutableArray<NSNumber *> *vals = [NSMutableArray arrayWithCapacity:(NSUInteger)n];
    NSMutableArray<NSNumber *> *localHandles = handlesOut ? [NSMutableArray arrayWithCapacity:(NSUInteger)n] : nil;
    for (int32_t i = 0; i < n; i++) {
        int32_t idx = i;
        void *gp[1] = { &idx };
        void *exc = NULL;
        NSString *why = nil;
        if (traceCalls) XYZTrace(@"[role-v12-ties] BEFORE array.GetValue");
        void *el = [XYZI2 invokeExactOn:array declaredClass:arrClass method:"GetValue"
                                retType:@"System.Object" paramTypes:@[@"System.Int32"]
                                 params:gp exception:&exc reason:&why];
        BOOL callOK = (!exc && !why && el != NULL);
        if (traceCalls) XYZTrace(@"[role-v12-ties] AFTER array.GetValue ok=%d", callOK ? 1 : 0);
        if (!callOK || XYZAdvObjectClass(el) != obscuredCls) {
            XYZAdvTiesFreeHandles(localHandles);
            return nil;
        }
        uint32_t h = [XYZI2 gcHandleNew:el pinned:YES];
        if (h == 0) {
            XYZAdvTiesFreeHandles(localHandles);
            return nil;
        }
        void *target = [XYZI2 gcHandleTarget:h];
        int32_t val = 0;
        if (traceCalls) XYZTrace(@"[role-v12-ties] BEFORE ObscuredInt->Int32");
        BOOL decOK = (target != NULL && [XYZI2 readIntFromObject:target value:&val]);
        if (traceCalls) XYZTrace(@"[role-v12-ties] AFTER ObscuredInt->Int32 ok=%d", decOK ? 1 : 0);
        if (localHandles) {
            [localHandles addObject:@(h)];
        } else {
            [XYZI2 gcHandleFree:h];
        }
        if (!decOK) {
            XYZAdvTiesFreeHandles(localHandles);
            return nil;
        }
        [vals addObject:@(val)];
    }
    if (handlesOut && localHandles) [handlesOut addObjectsFromArray:localHandles];
    return vals;
}

static int XYZAdvTiesComputePlan(const int32_t *before, int32_t *after, int32_t count,
                                 int32_t slot, int32_t target, int32_t cap, BOOL direct) {
    if (!before || !after) return -1;
    if (cap != 10) return -1;
    if (count < 1 || count > 32) return -1;
    if (slot < -1 || slot >= count) return -1;
    if (target < 1 || target > cap) return -1;
    for (int32_t i = 0; i < count; i++) {
        if (before[i] < 0 || before[i] > cap) return -1;
        after[i] = before[i];
    }
    int changed = 0;
    for (int32_t i = 0; i < count; i++) {
        if (slot >= 0 && i != slot) continue;
        int32_t v = before[i];
        if (direct) {
            if (v != target) {
                after[i] = target;
                changed++;
            }
        } else {
            if (v > 0 && v != target) {
                after[i] = target;
                changed++;
            }
        }
    }
    return changed;
}

static NSString *XYZAdvTiesFormatLevels(NSArray<NSNumber *> *arr) {
    if (!arr) return @"[]";
    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:arr.count];
    for (NSNumber *n in arr) [parts addObject:[NSString stringWithFormat:@"%d", n.intValue]];
    return [NSString stringWithFormat:@"[%@]", [parts componentsJoinedByString:@","]];
}

static NSDictionary *XYZAdvTiesResult(NSString *status, NSString *detail,
                                      NSUInteger newlyUnlocked, NSUInteger updated,
                                      NSUInteger skippedSlots, BOOL saveUncertain) {
    return @{
        @"status": status ?: @"failed",
        @"detail": detail ?: @"",
        @"newlyUnlocked": @(newlyUnlocked),
        @"updated": @(updated),
        @"skippedSlots": @(skippedSlots),
        @"saveUncertain": @(saveUncertain),
    };
}

+ (BOOL)tiesSaveUncertain {
    return XYZAdvTiesSaveUncertain;
}

+ (BOOL)checkTiesAuthWithReason:(NSString **)why {
    if (why) *why = nil;
    NSString *w = nil;
    if (!XYZAdvCheckWriteGate(&w) || !_ox_inline_adv_ok(0xD7EB64C5u)) {
        if (why) *why = w ?: OXS_E_AUTH_FAIL();
        return NO;
    }
    return YES;
}

+ (NSArray<NSNumber *> *)tiesLevelsForRoleID:(int)roleID {
    if (![self ready] || ![NSThread isMainThread] || roleID <= 0) return nil;
    void *mgr = XYZAdvRoleManagerRef();
    void *hero = NULL;
    BOOL owned = NO;
    if (!XYZAdvTiesInspectRole(roleID, mgr, &hero, &owned) || !owned || !hero) return nil;
    void *arr = XYZAdvTiesArrayOf(hero);
    if (!arr) return nil;
    return XYZAdvTiesReadArray(arr, NULL, NO);
}

+ (NSDictionary *)applyTiesRole:(int)roleID
                           slot:(int)slot
                         target:(int)target
                         direct:(BOOL)direct {
    // 0. Session save-uncertain lock & re-entrancy guard & decentralized auth gate.
    if (XYZAdvTiesSaveUncertain) {
        return XYZAdvTiesResult(@"failed", @"此前羁绊保存状态不确定，已锁定后续羁绊写入，请重启游戏核对存档", 0, 0, 0, YES);
    }
    if (XYZAdvTiesWriting) {
        return XYZAdvTiesResult(@"failed", @"羁绊写入正在进行中，拒绝并发调用", 0, 0, 0, NO);
    }
    NSString *gateWhy = nil;
    if (!XYZAdvCheckWriteGate(&gateWhy) || !_ox_inline_adv_ok(0xA4B83192u)) {
        return XYZAdvTiesResult(@"failed", gateWhy ?: OXS_E_AUTH_FAIL(), 0, 0, 0, NO);
    }
    // 1. Preflight parameters & thread (matches spec §5.1 step 2 -> status=skipped).
    if (![NSThread isMainThread] || roleID <= 0 || slot < -1 || slot > 31 || target < 1 || target > 10) {
        XYZTrace(@"[role-v12-ties] outcome role=%d slot=%d target=%d status=skipped reason=invalid parameters/thread; target requires 1..10",
                 roleID, slot, target);
        return XYZAdvTiesResult(@"skipped", @"preflight unavailable", 0, 0, 0, NO);
    }

    XYZAdvTiesWriting = YES;
    NSString *status = @"failed";
    NSString *detail = @"";
    NSArray<NSNumber *> *before = nil;
    NSArray<NSNumber *> *afterArr = nil;
    int32_t beforeC[32] = {0};
    int32_t afterC[32] = {0};
    int32_t slotCount = 0;
    uint32_t heroHandle = 0;
    uint32_t arrayHandle = 0;
    uint32_t saveHandle = 0;
    NSMutableArray<NSNumber *> *origHandles = [NSMutableArray array];
    NSMutableArray<NSNumber *> *newHandles = [NSMutableArray array];
    NSMutableArray<NSNumber *> *mutatedIndices = [NSMutableArray array];
    BOOL didMutate = NO;
    BOOL savedAttempted = NO;
    BOOL needRollback = NO;
    void *saveMgr = NULL;
    void *saveClass = NULL;
    void *array = NULL;
    void *arrClass = NULL;
    void *hero = NULL;
    NSString *backupPath = nil;

    @try {
        do {
            // 2. Runtime limits (MaxTiesLevel / TiesSlotCount).
            int32_t maxLevel = 0;
            int32_t sc = 0;
            BOOL maxOK = XYZAdvTiesReadLimit(OXAdvFldC(@"max_ties_level"), &maxLevel);
            BOOL slotOK = XYZAdvTiesReadLimit(OXAdvFldC(@"ties_slot_count"), &sc);
            BOOL condA = (maxOK && maxLevel == 10);
            BOOL condB = (slotOK && sc >= 1 && sc <= 32);
            if ((!condA && !condB) || (!direct && !(condA && condB))) {
                detail = @"runtime constraint incompatible/unavailable for legacy action";
                break;
            }
            int32_t cap = maxOK ? maxLevel : 10;
            XYZTrace(@"[role-v14-ties-direct] cap=%d source=%@ slotsLiteral=%d",
                     cap, maxOK ? @"runtime" : @"fixed supported cap", slotOK ? 1 : 0);

            // 3. Role identity & ownership verification (canonical HeroData, no activation).
            void *mgr = XYZAdvRoleManagerRef();
            BOOL owned = NO;
            if (!XYZAdvTiesInspectRole(roleID, mgr, &hero, &owned) || !owned || !hero) {
                detail = @"unowned/template/noncanonical/ownership unknown; no activation";
                break;
            }
            void *foundByID = XYZAdvTiesFindRoleInList(mgr, roleID);
            if (!foundByID || foundByID != hero) {
                detail = @"unowned/template/noncanonical/ownership unknown; no activation";
                break;
            }
            heroHandle = [XYZI2 gcHandleNew:hero pinned:YES];
            if (heroHandle == 0) {
                detail = @"hero GC root failed";
                break;
            }

            // 4. Read current tiesLevel ObscuredInt[].
            array = XYZAdvTiesArrayOf(hero);
            if (!array) {
                detail = @"tiesLv is null, not ObscuredInt[], or GC root failed; no initialization";
                break;
            }
            arrayHandle = [XYZI2 gcHandleNew:array pinned:YES];
            if (arrayHandle == 0) {
                detail = @"tiesLv is null, not ObscuredInt[], or GC root failed; no initialization";
                break;
            }
            before = XYZAdvTiesReadArray(array, NULL, YES);
            if (!before) {
                detail = @"tiesLv is null, not ObscuredInt[], or GC root failed; no initialization";
                break;
            }
            slotCount = (direct && !slotOK) ? (int32_t)before.count : sc;
            if ((int32_t)before.count != slotCount || (slot >= 0 && slot >= (int32_t)before.count)) {
                detail = @"array count/read differs from runtime slot constraint";
                break;
            }

            // 5. Plan & per-slot diagnostics.
            int32_t n = (int32_t)before.count;
            for (int32_t i = 0; i < n; i++) beforeC[i] = before[(NSUInteger)i].intValue;
            int changed = XYZAdvTiesComputePlan(beforeC, afterC, n, slot, target, cap, direct);
            if (changed < 0) {
                detail = @"existing level or requested slot outside verified constraints";
                break;
            }
            NSMutableArray<NSNumber *> *tmpAfter = [NSMutableArray arrayWithCapacity:(NSUInteger)n];
            for (int32_t i = 0; i < n; i++) [tmpAfter addObject:@(afterC[i])];
            afterArr = [tmpAfter copy];

            NSMutableArray<NSString *> *preDiags = [NSMutableArray array];
            NSUInteger locked0Count = 0;
            NSUInteger alreadyTargetCount = 0;
            for (int32_t i = 0; i < n; i++) {
                if (slot >= 0 && i != slot) continue;
                int32_t v = beforeC[i];
                NSString *reasonStr = nil;
                if (v == 0) {
                    locked0Count++;
                    reasonStr = direct ? @"locked0: direct data unlock planned" : @"locked0: original=0; not opened";
                } else if (v == target) {
                    alreadyTargetCount++;
                    reasonStr = @"alreadytarget";
                } else {
                    reasonStr = @"planned existing-unlocked edit";
                }
                NSString *entry = [NSString stringWithFormat:@"slot%lu original=%d target=%d %@",
                                   (unsigned long)(i + 1), v, target, reasonStr];
                [preDiags addObject:entry];
                XYZTrace(@"[role-v14-ties-direct] edit BEFORE role=%d slotUI=%lu arrayIndex=%lu original=%d target=%d reason=%@",
                         roleID, (unsigned long)(i + 1), (unsigned long)i, v, target, reasonStr);
            }
            NSString *diagJoined = [preDiags componentsJoinedByString:@"; "];
            XYZTrace(@"[role-v14-ties-direct] edit selected role=%d before=%@ diagnostics=%@",
                     roleID, XYZAdvTiesFormatLevels(before), diagJoined);

            if (changed == 0) {
                status = @"failed";
                detail = [NSString stringWithFormat:@"before=%@; locked0=%lu alreadytarget=%lu; %@; no writes",
                          XYZAdvTiesFormatLevels(before), (unsigned long)locked0Count,
                          (unsigned long)alreadyTargetCount, diagJoined];
                break;
            }

            // 6. Resolve SaveDatas / exact signatures.
            saveMgr = OXAdvMgr(@"save", @"save_datas");
            saveClass = saveMgr ? XYZAdvObjectClass(saveMgr) : NULL;
            if (!saveMgr || !saveClass) {
                detail = @"SaveDatas GC root unavailable";
                break;
            }
            saveHandle = [XYZI2 gcHandleNew:saveMgr pinned:YES];
            if (saveHandle == 0) {
                detail = @"SaveDatas GC root unavailable";
                break;
            }
            arrClass = XYZAdvObjectClass(array);
            void *obscuredCls = XYZAdvTiesObscuredIntClass();
            BOOL sigSave = [XYZI2 resolveMethodExact:"SaveRole" argc:3 onClassOrParents:saveClass
                                          wantStatic:NO retType:@"System.Void"
                                              params:@[@"HeroData", @"System.Boolean", @"System.Boolean"]
                                              reason:NULL] != NULL;
            BOOL sigJson = [XYZI2 resolveMethodExact:"GetRoleSaveJson" argc:2 onClassOrParents:saveClass
                                          wantStatic:NO retType:@"System.String"
                                              params:@[@"HeroData", @"System.Boolean"]
                                              reason:NULL] != NULL;
            BOOL sigSet = (arrClass && [XYZI2 resolveMethodExact:"SetValue" argc:2 onClassOrParents:arrClass
                                                      wantStatic:NO retType:@"System.Void"
                                                          params:@[@"System.Object", @"System.Int32"]
                                                          reason:NULL] != NULL);
            BOOL sigBox = (obscuredCls && [XYZI2 resolveMethodExact:"op_Implicit" argc:1 onClassOrParents:obscuredCls
                                                         wantStatic:YES retType:@"ObscuredInt"
                                                             params:@[@"System.Int32"]
                                                             reason:NULL] != NULL);
            if (!sigSave || !sigJson || !sigSet || !sigBox) {
                detail = @"exact save/json/array/conversion signature missing";
                break;
            }

            // 7. Full role snapshot backup before any mutation.
            uint8_t bFalse = 0;
            void *jp[2] = { hero, &bFalse };
            void *jexc = NULL;
            NSString *jwhy = nil;
            XYZTrace(@"[role-v12-ties] BEFORE snapshot.GetRoleSaveJson(false)");
            void *jsonObj = XYZAdvInvokeExact(saveMgr, saveClass, "GetRoleSaveJson", @"System.String",
                                              @[@"HeroData", @"System.Boolean"], jp, &jexc, &jwhy);
            BOOL jsonOK = (!jexc && !jwhy && jsonObj != NULL);
            XYZTrace(@"[role-v12-ties] AFTER snapshot.GetRoleSaveJson(false) ok=%d", jsonOK ? 1 : 0);
            if (!jsonOK) {
                detail = @"full role snapshot failed";
                break;
            }
            NSString *roleSaveJson = [XYZI2 stringFromIl2Cpp:jsonObj];
            if (roleSaveJson.length == 0) {
                detail = @"empty full role snapshot";
                break;
            }
            NSArray<NSString *> *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
            NSString *baseDir = docs.firstObject ?: NSTemporaryDirectory();
            NSString *backupDir = [baseDir stringByAppendingPathComponent:@"DMGRoleTiesBackups"];
            NSError *fsErr = nil;
            [[NSFileManager defaultManager] createDirectoryAtPath:backupDir
                                      withIntermediateDirectories:YES
                                                       attributes:nil
                                                            error:&fsErr];
            backupPath = [backupDir stringByAppendingPathComponent:
                          [NSString stringWithFormat:@"role-%d-%@.json", roleID, NSUUID.UUID.UUIDString]];
            NSDictionary *backupDict = @{
                @"roleID": @(roleID),
                @"before": before,
                @"diagnostics": preDiags,
                @"roleSaveJson": roleSaveJson,
                @"note": @"local snapshot, not automatic server rollback",
            };
            NSData *backupData = [NSJSONSerialization dataWithJSONObject:backupDict
                                                                 options:NSJSONWritingPrettyPrinted
                                                                   error:&fsErr];
            XYZTrace(@"[role-v12-ties] BEFORE backup path=%@", backupPath);
            BOOL wroteBackup = (backupData != nil && [backupData writeToFile:backupPath options:NSDataWritingAtomic error:&fsErr]);
            if (!wroteBackup) {
                detail = @"backup write failed; no mutation";
                break;
            }
            XYZTrace(@"[role-v12-ties] AFTER backup written=1");

            // 8. Pre-write TOCTOU re-check + capture pinned original boxed elements for exact rollback.
            if (XYZAdvTiesArrayOf(hero) != array) {
                detail = @"identity/ownership/snapshot changed before write";
                break;
            }
            NSArray<NSNumber *> *recheckBefore = XYZAdvTiesReadArray(array, origHandles, NO);
            if (!recheckBefore || ![recheckBefore isEqualToArray:before] ||
                (int32_t)origHandles.count != n ||
                XYZAdvTiesFindRoleInList(mgr, roleID) != hero ||
                !XYZAdvTiesCheckHeroOwned(mgr, hero)) {
                detail = @"identity/ownership/snapshot changed before write";
                break;
            }

            // 9. Write changed slots via exact ObscuredInt.op_Implicit(Int32) + System.Array.SetValue.
            BOOL writeLoopFailed = NO;
            for (int32_t i = 0; i < n; i++) {
                if (afterC[i] == beforeC[i]) continue;
                NSString *wGateWhy = nil;
                if (!XYZAdvCheckWriteGate(&wGateWhy) || !_ox_inline_adv_ok(0xB5C942A3u)) {
                    detail = wGateWhy ?: OXS_E_AUTH_FAIL();
                    writeLoopFailed = YES;
                    needRollback = didMutate;
                    break;
                }
                int32_t newVal = afterC[i];
                void *bp[1] = { &newVal };
                void *bexc = NULL;
                NSString *bwhy = nil;
                XYZTrace(@"[role-v12-ties] BEFORE Int32->ObscuredInt");
                void *boxed = [XYZI2 invokeExactOn:NULL class:obscuredCls method:"op_Implicit"
                                           retType:@"ObscuredInt" paramTypes:@[@"System.Int32"]
                                            params:bp exception:&bexc reason:&bwhy];
                BOOL boxOK = (!bexc && !bwhy && boxed != NULL && XYZAdvObjectClass(boxed) == obscuredCls);
                XYZTrace(@"[role-v12-ties] AFTER Int32->ObscuredInt ok=%d", boxOK ? 1 : 0);
                if (!boxOK) {
                    detail = bwhy ?: @"Int32->ObscuredInt failed";
                    writeLoopFailed = YES;
                    needRollback = didMutate;
                    break;
                }
                uint32_t nh = [XYZI2 gcHandleNew:boxed pinned:YES];
                if (nh == 0) {
                    detail = @"boxed ObscuredInt GC root failed";
                    writeLoopFailed = YES;
                    needRollback = didMutate;
                    break;
                }
                [newHandles addObject:@(nh)];
                void *pinnedBoxed = [XYZI2 gcHandleTarget:nh];
                int32_t decChk = -1;
                if (!pinnedBoxed || ![XYZI2 readIntFromObject:pinnedBoxed value:&decChk] || decChk != newVal) {
                    detail = @"boxed ObscuredInt decode verification failed";
                    writeLoopFailed = YES;
                    needRollback = didMutate;
                    break;
                }
                int32_t sidx = i;
                void *sp[2] = { pinnedBoxed, &sidx };
                void *sexc = NULL;
                NSString *swhy = nil;
                XYZTrace(@"[role-v12-ties] BEFORE array.SetValue(boxed ObscuredInt)");
                [XYZI2 invokeExactOn:array declaredClass:arrClass method:"SetValue"
                             retType:@"System.Void" paramTypes:@[@"System.Object", @"System.Int32"]
                              params:sp exception:&sexc reason:&swhy];
                BOOL setOK = (!sexc && !swhy);
                XYZTrace(@"[role-v12-ties] AFTER array.SetValue(boxed ObscuredInt) ok=%d", setOK ? 1 : 0);
                if (!setOK) {
                    detail = swhy ?: @"array.SetValue failed";
                    writeLoopFailed = YES;
                    needRollback = didMutate;
                    break;
                }
                didMutate = YES;
                [mutatedIndices addObject:@(i)];
            }
            if (writeLoopFailed) break;

            // 10. Pre-save readback.
            NSArray<NSNumber *> *preSave = XYZAdvTiesReadArray(array, NULL, NO);
            if (!preSave || ![preSave isEqualToArray:afterArr]) {
                detail = @"pre-save readback mismatch";
                needRollback = YES;
                break;
            }

            // 11. Save via SaveDatas.SaveRole(hero, true, false).
            NSString *sGateWhy = nil;
            if (!XYZAdvCheckWriteGate(&sGateWhy) || !_ox_inline_adv_ok(0xC6DA53B4u)) {
                detail = sGateWhy ?: OXS_E_AUTH_FAIL();
                needRollback = YES;
                break;
            }
            uint8_t sTrue = 1, sFalse = 0;
            void *svp[3] = { hero, &sTrue, &sFalse };
            void *svexc = NULL;
            NSString *svwhy = nil;
            savedAttempted = YES;
            XYZTrace(@"[role-v12-ties] BEFORE SaveRole(HeroData,true,false)");
            XYZAdvInvokeExact(saveMgr, saveClass, "SaveRole", @"System.Void",
                              @[@"HeroData", @"System.Boolean", @"System.Boolean"], svp, &svexc, &svwhy);
            BOOL saveOK = (!svexc && !svwhy);
            XYZTrace(@"[role-v12-ties] AFTER SaveRole(HeroData,true,false) ok=%d", saveOK ? 1 : 0);
            if (!saveOK) {
                XYZAdvTiesSaveUncertain = YES;
                detail = @"save exception; may have persisted partial changes";
                needRollback = YES;
                break;
            }

            // 12. Post-save identity & readback verification.
            void *h2 = NULL;
            BOOL owned2 = NO;
            BOOL inspect2 = XYZAdvTiesInspectRole(roleID, mgr, &h2, &owned2);
            void *a2 = (inspect2 && owned2 && h2 == hero) ? XYZAdvTiesArrayOf(h2) : NULL;
            void *f2 = (a2 == array) ? XYZAdvTiesFindRoleInList(mgr, roleID) : NULL;
            NSArray<NSNumber *> *postSave = (f2 == h2) ? XYZAdvTiesReadArray(a2, NULL, NO) : nil;
            if (!postSave || ![postSave isEqualToArray:afterArr]) {
                XYZAdvTiesSaveUncertain = YES;
                detail = @"post-save identity/array/readback mismatch";
                needRollback = YES;
                break;
            }
            XYZAdvFlushLocalPlayerPrefs("ties");

            status = @"updated";
            detail = [NSString stringWithFormat:@"数据%@保存回读通过：%@ -> %@; changed=%d; restart/server unverified; backup %@",
                      direct ? @"解锁" : @"修改", XYZAdvTiesFormatLevels(before),
                      XYZAdvTiesFormatLevels(afterArr), changed, backupPath ?: @"-"];
        } while (0);

        if (needRollback && didMutate && array && arrClass) {
            BOOL restoreOK = YES;
            for (NSNumber *idxN in mutatedIndices) {
                int32_t idx = idxN.intValue;
                if (idx < 0 || (NSUInteger)idx >= origHandles.count) { restoreOK = NO; break; }
                void *origObj = [XYZI2 gcHandleTarget:origHandles[(NSUInteger)idx].unsignedIntValue];
                if (!origObj) { restoreOK = NO; break; }
                void *rp[2] = { origObj, &idx };
                void *rexc = NULL;
                NSString *rwhy = nil;
                XYZTrace(@"[role-v12-ties] BEFORE restore original boxed slot");
                [XYZI2 invokeExactOn:array declaredClass:arrClass method:"SetValue"
                             retType:@"System.Void" paramTypes:@[@"System.Object", @"System.Int32"]
                              params:rp exception:&rexc reason:&rwhy];
                BOOL okR = (!rexc && !rwhy);
                XYZTrace(@"[role-v12-ties] AFTER restore original boxed slot ok=%d", okR ? 1 : 0);
                if (!okR) { restoreOK = NO; break; }
            }
            if (restoreOK) {
                NSArray<NSNumber *> *rb = XYZAdvTiesReadArray(array, NULL, NO);
                restoreOK = (rb != nil && [rb isEqualToArray:before]);
            }
            if (restoreOK && savedAttempted && saveMgr && saveClass && hero) {
                uint8_t rTrue = 1, rFalse = 0;
                void *rsvp[3] = { hero, &rTrue, &rFalse };
                void *rsexc = NULL;
                NSString *rswhy = nil;
                XYZTrace(@"[role-v12-ties] BEFORE restore.SaveRole(true,false)");
                XYZAdvInvokeExact(saveMgr, saveClass, "SaveRole", @"System.Void",
                                  @[@"HeroData", @"System.Boolean", @"System.Boolean"], rsvp, &rsexc, &rswhy);
                BOOL rsaveOK = (!rsexc && !rswhy);
                XYZTrace(@"[role-v12-ties] AFTER restore.SaveRole(true,false) ok=%d", rsaveOK ? 1 : 0);
                if (rsaveOK) {
                    XYZAdvFlushLocalPlayerPrefs("ties-restore");
                    NSArray<NSNumber *> *rb2 = XYZAdvTiesReadArray(array, NULL, NO);
                    restoreOK = (rb2 != nil && [rb2 isEqualToArray:before]);
                } else {
                    restoreOK = NO;
                }
            }
            if (!restoreOK) XYZAdvTiesSaveUncertain = YES;
            detail = [detail stringByAppendingFormat:@"; best-effort original-array restore=%d; disk/server rollback NOT guaranteed",
                      restoreOK ? 1 : 0];
        }
    } @catch (NSException *ex) {
        status = @"failed";
        detail = [NSString stringWithFormat:@"Objective-C exception %@; partial changes possible", ex.name ?: @"?"];
        if (didMutate || savedAttempted) {
            XYZAdvTiesSaveUncertain = YES;
            BOOL restoreOK = NO;
            if (array && arrClass && origHandles.count > 0) {
                restoreOK = YES;
                for (NSNumber *idxN in mutatedIndices) {
                    int32_t idx = idxN.intValue;
                    if (idx < 0 || (NSUInteger)idx >= origHandles.count) { restoreOK = NO; break; }
                    void *origObj = [XYZI2 gcHandleTarget:origHandles[(NSUInteger)idx].unsignedIntValue];
                    if (!origObj) { restoreOK = NO; break; }
                    void *rp[2] = { origObj, &idx };
                    void *rexc = NULL; NSString *rwhy = nil;
                    [XYZI2 invokeExactOn:array declaredClass:arrClass method:"SetValue"
                                 retType:@"System.Void" paramTypes:@[@"System.Object", @"System.Int32"]
                                  params:rp exception:&rexc reason:&rwhy];
                    if (rexc || rwhy) { restoreOK = NO; break; }
                }
                if (restoreOK && savedAttempted && saveMgr && saveClass && hero) {
                    uint8_t rTrue = 1, rFalse = 0;
                    void *rsvp[3] = { hero, &rTrue, &rFalse };
                    void *rsexc = NULL; NSString *rswhy = nil;
                    XYZAdvInvokeExact(saveMgr, saveClass, "SaveRole", @"System.Void",
                                      @[@"HeroData", @"System.Boolean", @"System.Boolean"], rsvp, &rsexc, &rswhy);
                    if (rsexc || rswhy) restoreOK = NO;
                }
            }
            detail = [detail stringByAppendingFormat:@"; best-effort original-array restore=%d; disk/server rollback NOT guaranteed",
                      restoreOK ? 1 : 0];
        }
    } @finally {
        XYZAdvTiesFreeHandles(newHandles);
        XYZAdvTiesFreeHandles(origHandles);
        if (saveHandle) [XYZI2 gcHandleFree:saveHandle];
        if (arrayHandle) [XYZI2 gcHandleFree:arrayHandle];
        if (heroHandle) [XYZI2 gcHandleFree:heroHandle];
        XYZAdvTiesWriting = NO;
    }

    // 13. Post-release canonical re-fetch & counts (spec §5.17-5.19).
    NSArray<NSNumber *> *finalArr = nil;
    if (before.count > 0) {
        void *mgr3 = XYZAdvRoleManagerRef();
        void *h3 = NULL;
        BOOL owned3 = NO;
        if (XYZAdvTiesInspectRole(roleID, mgr3, &h3, &owned3) && owned3 && h3 &&
            XYZAdvTiesFindRoleInList(mgr3, roleID) == h3) {
            void *a3 = XYZAdvTiesArrayOf(h3);
            if (a3) finalArr = XYZAdvTiesReadArray(a3, NULL, NO);
        }
        BOOL expectedMatch = (finalArr != nil && finalArr.count == before.count);
        if (expectedMatch) {
            NSArray<NSNumber *> *expArr = ([status isEqualToString:@"updated"] && afterArr) ? afterArr : before;
            for (NSUInteger i = 0; i < before.count; i++) {
                if (finalArr[i].intValue != expArr[i].intValue) { expectedMatch = NO; break; }
            }
        }
        if (!expectedMatch && (didMutate || [status isEqualToString:@"updated"])) {
            XYZAdvTiesSaveUncertain = YES;
            status = [status isEqualToString:@"updated"] ? @"skipped" : @"failed";
            detail = [detail stringByAppendingString:@"; FINAL canonical re-fetch mismatch after root release; no further rollback attempted, save side effects possible"];
        }
    }

    NSUInteger updatedSlots = 0;
    NSUInteger newlyUnlockedSlots = 0;
    NSUInteger skippedSlots = 0;
    NSMutableArray<NSString *> *afterDiags = [NSMutableArray array];
    if (before.count > 0) {
        BOOL isUpdated = [status isEqualToString:@"updated"];
        for (NSUInteger i = 0; i < before.count; i++) {
            if (slot >= 0 && (int)i != slot) continue;
            int32_t origV = before[i].intValue;
            BOOL haveAct = (finalArr != nil && i < finalArr.count);
            int32_t actV = haveAct ? finalArr[i].intValue : -1;
            NSString *origStr = [NSString stringWithFormat:@"%d", origV];
            NSString *actStr = haveAct ? [NSString stringWithFormat:@"%d", actV] : @"unavailable";
            if (isUpdated && haveAct) {
                if (actV == target) updatedSlots++;
                if (origV == 0 && actV > 0) newlyUnlockedSlots++;
            } else if (!isUpdated && haveAct) {
                if (actV == origV) skippedSlots++;
            }
            NSString *slotState = isUpdated ? @"updated" : status;
            NSString *dLine = [NSString stringWithFormat:@"slotUI=%lu arrayIndex=%lu original=%@ actual=%@ target=%d %@",
                               (unsigned long)(i + 1), (unsigned long)i, origStr, actStr, target, slotState];
            [afterDiags addObject:dLine];
            XYZTrace(@"[role-v14-ties-direct] edit AFTER role=%d slotUI=%lu arrayIndex=%lu original=%@ actual=%@ target=%d status=%@",
                     roleID, (unsigned long)(i + 1), (unsigned long)i, origStr, actStr, target, status);
        }
    }
    if (afterDiags.count > 0) {
        detail = [detail stringByAppendingFormat:@"; %@", [afterDiags componentsJoinedByString:@"; "]];
    }
    XYZTrace(@"[role-v12-ties] outcome role=%d slot=%d target=%d status=%@ reason=%@",
             roleID, slot, target, status, detail);
    return XYZAdvTiesResult(status, detail, newlyUnlockedSlots, updatedSlots, skippedSlots, XYZAdvTiesSaveUncertain);
}

+ (NSString *)tiesDiagnostics {
    NSMutableString *out = [NSMutableString string];
    @try {
        [out appendFormat:@"===== OX 羁绊诊断（只读）%s =====\n", kOXVersionString.UTF8String ?: ""];
        [out appendFormat:@"tiesModule: writing=%d saveUncertain=%d bundle=%@\n",
         XYZAdvTiesWriting ? 1 : 0, XYZAdvTiesSaveUncertain ? 1 : 0,
         NSBundle.mainBundle.bundleIdentifier ?: @"?"];

        void *actCls = [XYZI2 classInNamespace:OXAdvClsC(@"ties_ns") name:OXAdvClsC(@"ties_action")];
        void *actClsFallback = actCls ?: OXAdvCls(@"ties_action");
        [out appendFormat:@"TiesAction: exactNS=%s fallback=%s qual=%@\n",
         actCls ? "OK" : "MISSING", actClsFallback ? "OK" : "MISSING",
         actClsFallback ? [XYZI2 qualifiedClassNameOfClass:actClsFallback] : @"-"];
        if (actClsFallback) {
            int32_t ml = 0, sc = 0;
            BOOL mlLit = [XYZI2 readStaticInt32LiteralOfClass:actClsFallback field:OXAdvFldC(@"max_ties_level") value:&ml];
            BOOL scLit = [XYZI2 readStaticInt32LiteralOfClass:actClsFallback field:OXAdvFldC(@"ties_slot_count") value:&sc];
            void *fML = [XYZI2 fieldNamed:OXAdvFldC(@"max_ties_level") onClass:actClsFallback];
            void *fSC = [XYZI2 fieldNamed:OXAdvFldC(@"ties_slot_count") onClass:actClsFallback];
            [out appendFormat:@"  TiesMaxLv: literalOK=%d val=%d field=%s flags=0x%x type=%@\n",
             mlLit ? 1 : 0, ml, fML ? "OK" : "MISSING",
             fML ? [XYZI2 flagsOfField:fML] : 0u,
             [XYZI2 typeNameOfFieldNamed:OXAdvFld(@"max_ties_level") onClass:actClsFallback] ?: @"-"];
            [out appendFormat:@"  TiesCount: literalOK=%d val=%d field=%s flags=0x%x type=%@\n",
             scLit ? 1 : 0, sc, fSC ? "OK" : "MISSING",
             fSC ? [XYZI2 flagsOfField:fSC] : 0u,
             [XYZI2 typeNameOfFieldNamed:OXAdvFld(@"ties_slot_count") onClass:actClsFallback] ?: @"-"];
        }

        void *rm = XYZAdvRoleManagerRef();
        void *rc = rm ? XYZAdvObjectClass(rm) : NULL;
        [out appendFormat:@"RoleMgr: %s ptr=%p\n", rm ? "OK" : "MISSING", rm];
        if (rc) {
            [out appendFormat:@"  get_RoleList: %@\n",
             XYZAdvContractBreakdown(rc, "get_RoleList", @[], @"System.Collections.Generic.List<HeroData>", NO)];
            NSString *ownRet = XYZAdvTiesCheckOwnRetType(rc);
            [out appendFormat:@"  CheckRoleOwnOrNot: resolvedRet=%@ detail=%@\n",
             ownRet ?: @"MISSING",
             XYZAdvContractBreakdown(rc, "CheckRoleOwnOrNot", @[@"HeroData"], ownRet ?: @"System.Boolean", NO)];
            [out appendFormat:@"  FindRoleInRolelist: %@\n",
             XYZAdvContractBreakdown(rc, "FindRoleInRolelist", @[@"System.Int32"], @"HeroData", NO)];
        }

        void *sm = OXAdvMgr(@"save", @"save_datas");
        void *scCls = sm ? XYZAdvObjectClass(sm) : NULL;
        [out appendFormat:@"SaveDatas: %s ptr=%p\n", sm ? "OK" : "MISSING", sm];
        if (scCls) {
            [out appendFormat:@"  SaveRole/3(HeroData,bool,bool): %@\n",
             XYZAdvContractBreakdown(scCls, "SaveRole", @[@"HeroData", @"System.Boolean", @"System.Boolean"], @"System.Void", NO)];
            [out appendFormat:@"  GetRoleSaveJson/2(HeroData,bool): %@\n",
             XYZAdvContractBreakdown(scCls, "GetRoleSaveJson", @[@"HeroData", @"System.Boolean"], @"System.String", NO)];
        }

        void *obsCls = XYZAdvTiesObscuredIntClass();
        [out appendFormat:@"ObscuredInt: %s qual=%@\n",
         obsCls ? "OK" : "MISSING", obsCls ? [XYZI2 qualifiedClassNameOfClass:obsCls] : @"-"];
        if (obsCls) {
            [out appendFormat:@"  op_Implicit(Int32->ObscuredInt): %@\n",
             XYZAdvContractBreakdown(obsCls, "op_Implicit", @[@"System.Int32"], @"ObscuredInt", YES)];
            [out appendFormat:@"  op_Implicit(ObscuredInt->Int32): %@\n",
             XYZAdvContractBreakdown(obsCls, "op_Implicit", @[@"ObscuredInt"], @"System.Int32", YES)];
        }

        void *heroCls = OXAdvCls(@"hero_data");
        [out appendFormat:@"HeroData.tiesLv: fieldType=%@\n",
         heroCls ? ([XYZI2 typeNameOfFieldNamed:OXAdvFld(@"ties_level") onClass:heroCls] ?: @"MISSING") : @"no-HeroData"];

        if (rm && rc) {
            void *exc = NULL; NSString *why = nil;
            void *list = XYZAdvInvokeExact(rm, rc, "get_RoleList", @"System.Collections.Generic.List<HeroData>",
                                           @[], NULL, &exc, &why);
            int32_t n = (!exc && !why && list) ? [XYZI2 listCount:list] : -1;
            [out appendFormat:@"ownedSamples (RoleList count=%d):\n", n];
            int shown = 0;
            BOOL checkedArrSigs = NO;
            for (int32_t i = 0; i < n && shown < 5; i++) {
                void *h = [XYZI2 listItem:list index:i];
                if (!h) continue;
                int32_t own = 0, rid = 0;
                XYZAdvReadFieldInt(h, @"isOwn", &own);
                if (own == 0) continue;
                XYZAdvReadFieldInt(h, @"RoleID", &rid);
                BOOL chkOwn = XYZAdvTiesCheckHeroOwned(rm, h);
                void *found = XYZAdvTiesFindRoleInList(rm, rid);
                void *arr = XYZAdvTiesArrayOf(h);
                if (arr && !checkedArrSigs) {
                    checkedArrSigs = YES;
                    void *ac = XYZAdvObjectClass(arr);
                    [out appendFormat:@"  Array class=%@ GetValue=%@ SetValue=%@\n",
                     [XYZI2 typeNameOfClass:ac],
                     XYZAdvContractBreakdown(ac, "GetValue", @[@"System.Int32"], @"System.Object", NO),
                     XYZAdvContractBreakdown(ac, "SetValue", @[@"System.Object", @"System.Int32"], @"System.Void", NO)];
                }
                NSArray<NSNumber *> *lv = arr ? XYZAdvTiesReadArray(arr, NULL, NO) : nil;
                [out appendFormat:@"  role[%d] id=%d own=%d/%d findEq=%d arrLen=%d levels=%@\n",
                 i, rid, own, chkOwn ? 1 : 0, (found == h) ? 1 : 0,
                 arr ? [XYZI2 arrayLength:arr] : -1,
                 lv ? XYZAdvTiesFormatLevels(lv) : @"<unreadable>"];
                shown++;
            }
        }
    } @catch (NSException *ex) {
        [out appendFormat:@"tiesDiagnostics exception: %@\n", ex.name ?: @"?"];
    }
    return out;
}

#pragma mark - Archive persistence flush & 41.0.0 cloud upload (v41.0.10)

static BOOL XYZAdvFlushLocalPlayerPrefs(const char *tag) {
    BOOL ppOK = NO;
    @try {
        void *ppCls = [XYZI2 classInImage:@"UnityEngine.CoreModule.dll"
                                namespace:"UnityEngine"
                                     name:"PlayerPrefs"];
        if (!ppCls) ppCls = [XYZI2 classInNamespace:"UnityEngine" name:"PlayerPrefs"];
        if (!ppCls) ppCls = [XYZI2 classNamed:"PlayerPrefs"];
        if (ppCls && XYZAdvMethodContract(ppCls, "Save", @[], @"System.Void", YES)) {
            void *exc = NULL;
            NSString *w = nil;
            XYZAdvInvokeExact(NULL, ppCls, "Save", @"System.Void", @[], NULL, &exc, &w);
            ppOK = (!exc && !w);
        }
        [[NSUserDefaults standardUserDefaults] synchronize];
    } @catch (__unused NSException *ex) {
        ppOK = NO;
    }
    XYZTrace(@"[save-flush] tag=%s ppSave=%d", tag ? tag : "?", ppOK ? 1 : 0);
    return ppOK;
}

static BOOL gOXUploadBusy = NO;
static BOOL gOXUploadSubmitted = NO;
static int64_t gOXUploadLoginUid = 0;
static int64_t gOXUploadPlayerId = 0;
static uint32_t gOXUploadListHandle = 0;
static uint32_t gOXUploadDelegateHandle = 0;
static int32_t gOXUploadSavedRoles = 0;
static int32_t gOXUploadTotalOwned = 0;
static int32_t gOXUploadRepatchedWear = 0;
static NSTimeInterval gOXUploadDeadline = 0;

static NSTimeInterval XYZAdvUploadMonotonicNow(void) {
    return [[NSProcessInfo processInfo] systemUptime];
}

static void XYZAdvUploadFreeHandles(void) {
    if (gOXUploadListHandle) {
        [XYZI2 gcHandleFree:gOXUploadListHandle];
        gOXUploadListHandle = 0;
    }
    if (gOXUploadDelegateHandle) {
        [XYZI2 gcHandleFree:gOXUploadDelegateHandle];
        gOXUploadDelegateHandle = 0;
    }
}

static void XYZAdvUploadResetAll(void) {
    XYZAdvUploadFreeHandles();
    gOXUploadBusy = NO;
    gOXUploadSubmitted = NO;
    gOXUploadLoginUid = 0;
    gOXUploadPlayerId = 0;
    gOXUploadSavedRoles = 0;
    gOXUploadTotalOwned = 0;
    gOXUploadRepatchedWear = 0;
    gOXUploadDeadline = 0;
}

static BOOL XYZAdvUploadDecodeBoolObj(void *boxed, BOOL *outVal) {
    if (outVal) *outVal = NO;
    if (!boxed) return NO;
    NSString *cn = [XYZI2 classNameOf:boxed] ?: @"";
    if (![cn isEqualToString:@"Boolean"] && ![cn containsString:@"ObscuredBool"]) return NO;
    int32_t iv = 0;
    if (![XYZI2 readIntFromObject:boxed value:&iv]) return NO;
    if (outVal) *outVal = (iv != 0);
    return YES;
}

static void *XYZAdvUploadResolveSingleton(void *cls, NSArray<NSString *> *holderGetters,
                                          const char *className, NSString **howOut) {
    if (howOut) *howOut = nil;
    if (!cls) return NULL;
    NSString *clsNameStr = [NSString stringWithUTF8String:className];
    // 1. Static 0-arg Instance() returning clsNameStr (matches 41.0.0 runtime).
    void *instM = [XYZI2 resolveMethodExact:"Instance" argc:0 onClassOrParents:cls
                                 wantStatic:YES retType:clsNameStr params:@[] reason:NULL];
    if (instM) {
        void *exc = NULL;
        NSString *w = nil;
        void *obj = [XYZI2 invokeMethodInfo:instM on:NULL params:NULL exception:&exc reason:&w];
        if (obj && !exc && !w && XYZAdvObjectClass(obj) == cls) {
            if (howOut) *howOut = @"Instance()";
            return obj;
        }
    }
    // 2. Fallback to UtralMgrUtil holder getter / instanceOfClass.
    void *obj = [XYZI2 managerFromHolder:holderGetters managerClassName:className];
    if (obj && XYZAdvObjectClass(obj) == cls) {
        if (howOut) *howOut = @"holder";
        return obj;
    }
    return NULL;
}

static void *XYZAdvUploadFindForceUploadMethod(void *syncCls, void **outActionCls, NSString **why) {
    if (outActionCls) *outActionCls = NULL;
    if (why) *why = nil;
    if (!syncCls) { if (why) *why = @"SyncClient 类缺失"; return NULL; }
    NSArray<NSValue *> *cands = [XYZI2 methodsNamed:OXAdvMthC(@"force_upload_now") argc:2
                                            onClass:syncCls wantStatic:YES retType:@"System.Void"];
    void *matched = NULL;
    void *matchedActionCls = NULL;
    int matchCount = 0;
    for (NSValue *v in cands) {
        void *m = v.pointerValue;
        if (!m) continue;
        NSString *p1 = [XYZI2 paramTypeNameOfMethodInfo:m index:1];
        if (!p1 || ![p1 isEqualToString:@"System.Int64"]) continue;
        void *aCls = [XYZI2 paramClassOfMethodInfo:m index:0];
        if (!aCls) continue;
        void *inv = [XYZI2 resolveMethodExact:"Invoke" argc:1 onClassOrParents:aCls
                                   wantStatic:NO retType:@"System.Void"
                                       params:@[@"System.Boolean"] reason:NULL];
        if (!inv) continue;
        matched = m;
        matchedActionCls = aCls;
        matchCount++;
    }
    if (matchCount != 1 || !matched || !matchedActionCls) {
        if (why) *why = [NSString stringWithFormat:@"ForceUpload(Action<Boolean>, Int64) 签名不符（命中 %d）", matchCount];
        return NULL;
    }
    if (outActionCls) *outActionCls = matchedActionCls;
    return matched;
}

static BOOL XYZAdvUploadCheckIdentity(int64_t expectedLoginUid, BOOL requireUidMatch, NSString **why) {
    if (why) *why = nil;
    NSString *gwhy = nil;
    if (!XYZAdvCheckWriteGate(&gwhy)) {
        if (why) *why = gwhy ?: @"前台或授权状态改变；操作已中止";
        return NO;
    }
    if (requireUidMatch) {
        int64_t curUid = 0;
        NSString *uwhy = nil;
        if (!XYZAdvArchiveReadUid(&curUid, &uwhy) || curUid <= 0 || curUid != expectedLoginUid) {
            if (why) *why = @"玩家身份已变更；操作已中止";
            return NO;
        }
    }
    return YES;
}

static BOOL XYZAdvDictTrySyncStringValue(void *dict, NSString *key,
                                         NSString *expectedOld, NSString *newVal,
                                         BOOL *outPresent, BOOL *outUpdated) {
    if (outPresent) *outPresent = NO;
    if (outUpdated) *outUpdated = NO;
    if (!dict || key.length == 0 || expectedOld.length == 0 || newVal.length == 0) return YES;
    BOOL present = NO;
    if (!XYZAdvDictContainsKey(dict, key, &present, NULL)) return YES;
    if (outPresent) *outPresent = present;
    if (!present) return YES;
    void *dc = XYZAdvObjectClass(dict);
    if (!dc) return YES;
    // ServerSaveManager.SendDataCache is Dictionary<System.String, System.Object>
    // (or Dictionary<System.String, System.String> in some builds); probe both.
    NSString *valType = nil;
    if (XYZAdvMethodContract(dc, "get_Item", @[@"System.String"], @"System.String", NO) &&
        XYZAdvMethodContract(dc, "set_Item", @[@"System.String", @"System.String"], @"System.Void", NO)) {
        valType = @"System.String";
    } else if (XYZAdvMethodContract(dc, "get_Item", @[@"System.String"], @"System.Object", NO) &&
               XYZAdvMethodContract(dc, "set_Item", @[@"System.String", @"System.Object"], @"System.Void", NO)) {
        valType = @"System.Object";
    }
    if (!valType) return YES;
    void *ks = [XYZI2 newString:key];
    if (!ks) return NO;
    void *gp[1] = { ks };
    void *exc = NULL; NSString *w = nil;
    void *curObj = XYZAdvInvokeExact(dict, dc, "get_Item", valType,
                                     @[@"System.String"], gp, &exc, &w);
    if (exc || w || !curObj) return YES;
    if (![[XYZI2 classNameOf:curObj] isEqualToString:@"String"]) return YES;
    NSString *curStr = [XYZI2 stringFromIl2Cpp:curObj];
    if (![curStr isEqualToString:expectedOld]) {
        if ([curStr isEqualToString:newVal] && outUpdated) *outUpdated = YES;
        return YES;
    }
    void *vs = [XYZI2 newString:newVal];
    if (!vs) return NO;
    void *sp[2] = { ks, vs };
    exc = NULL; w = nil;
    XYZAdvInvokeExact(dict, dc, "set_Item", @"System.Void",
                      @[@"System.String", valType], sp, &exc, &w);
    if (exc || w) return NO;
    exc = NULL; w = nil;
    void *chkObj = XYZAdvInvokeExact(dict, dc, "get_Item", valType,
                                     @[@"System.String"], gp, &exc, &w);
    if (exc || w || !chkObj ||
        ![[XYZI2 classNameOf:chkObj] isEqualToString:@"String"] ||
        ![[XYZI2 stringFromIl2Cpp:chkObj] isEqualToString:newVal]) return NO;
    if (outUpdated) *outUpdated = YES;
    return YES;
}

static BOOL XYZAdvReapplyForcedWearPatches(int64_t expectedLoginUid,
                                           BOOL requireUidMatch,
                                           int32_t *outRepatched,
                                           NSString **outErr) {
    if (outRepatched) *outRepatched = 0;
    if (outErr) *outErr = nil;
    if (!gOXForcedWearMap.count) return YES;

    NSArray<NSNumber *> *keys = [[gOXForcedWearMap allKeys] sortedArrayUsingSelector:@selector(compare:)];
    int32_t applied = 0;

    for (NSNumber *baseKey in keys) {
        NSDictionary *entry = gOXForcedWearMap[baseKey];
        if (![entry isKindOfClass:[NSDictionary class]]) {
            [gOXForcedWearMap removeObjectForKey:baseKey];
            continue;
        }
        int32_t baseId = [entry[@"baseId"] intValue];
        int32_t skinId = [entry[@"skinId"] intValue];
        int64_t recUid = [entry[@"uid"] longLongValue];
        NSString *recApiKey = entry[@"apiKey"];
        if (baseId <= 0 || skinId <= 0 || skinId == baseId || recApiKey.length == 0) {
            [gOXForcedWearMap removeObjectForKey:baseKey];
            continue;
        }
        if (requireUidMatch && expectedLoginUid > 0 && recUid > 0 && recUid != expectedLoginUid) {
            XYZTrace(@"[cloud-save] forced-wear drop stale uid rec=%lld cur=%lld base=%d skin=%d",
                     (long long)recUid, (long long)expectedLoginUid, baseId, skinId);
            [gOXForcedWearMap removeObjectForKey:baseKey];
            continue;
        }

        // If the skin became legitimately owned in SkinList (e.g. bought in-game),
        // drop the forced-wear entry instead of overwriting native ownership wear.
        {
            void *rmChk = XYZAdvRoleManagerRef();
            void *rcChk = XYZAdvObjectClass(rmChk);
            if (rmChk && rcChk && XYZAdvMethodContract(rcChk, "get_SkinList", @[], @"System.Collections.Generic.List<HeroData>", NO)) {
                void *sexc = NULL; NSString *swhy = nil;
                void *sl = XYZAdvInvokeExact(rmChk, rcChk, "get_SkinList",
                                             @"System.Collections.Generic.List<HeroData>",
                                             @[], NULL, &sexc, &swhy);
                void *srec = (!sexc && !swhy && sl) ? XYZAdvFindRoleByID(sl, skinId, NULL) : NULL;
                if (srec && XYZAdvSkinOwned(srec)) {
                    XYZTrace(@"[cloud-save] forced-wear drop now-owned base=%d skin=%d", baseId, skinId);
                    [gOXForcedWearMap removeObjectForKey:baseKey];
                    continue;
                }
            }
        }

        NSString *idWhy = nil;
        if (!XYZAdvUploadCheckIdentity(expectedLoginUid, requireUidMatch, &idWhy)) {
            if (outErr) *outErr = idWhy ?: @"补丁期间授权或身份变更";
            return NO;
        }

        XYZAdvArchiveCtx ctx;
        NSString *logicalKey = nil, *rawKeyNow = nil, *awhy = nil;
        if (!XYZAdvArchiveOpen(&ctx, baseId, &logicalKey, &rawKeyNow, &awhy)) {
            if (outErr) *outErr = [NSString stringWithFormat:@"保留强制上阵皮肤（%d）时归档上下文不可用：%@", skinId, awhy ?: @"?"];
            return NO;
        }
        if (recUid > 0 && ctx.uid > 0 && recUid != ctx.uid) {
            XYZTrace(@"[cloud-save] forced-wear drop uid mismatch rec=%lld ctx=%lld base=%d skin=%d",
                     (long long)recUid, (long long)ctx.uid, baseId, skinId);
            [gOXForcedWearMap removeObjectForKey:baseKey];
            continue;
        }
        if (requireUidMatch && expectedLoginUid > 0 && ctx.uid != expectedLoginUid) {
            if (outErr) *outErr = @"保留强制上阵皮肤时账号 UID 变化";
            return NO;
        }
        if (!XYZAdvArchiveCheckFlags(&ctx, &awhy)) {
            if (outErr) *outErr = [NSString stringWithFormat:@"保留强制上阵皮肤（%d）时归档开关异常：%@", skinId, awhy ?: @"?"];
            return NO;
        }

        NSString *apiKey = recApiKey;
        BOOL inGad = NO;
        if (!XYZAdvDictContainsKey(ctx.gameArchiveDic, apiKey, &inGad, NULL) || !inGad) {
            BOOL logInGad = NO;
            if (logicalKey.length > 0 && ![logicalKey isEqualToString:apiKey] &&
                XYZAdvDictContainsKey(ctx.gameArchiveDic, logicalKey, &logInGad, NULL) && logInGad) {
                apiKey = logicalKey;
                inGad = YES;
            }
        }
        if (!inGad) {
            if (outErr) *outErr = [NSString stringWithFormat:@"保留强制上阵皮肤（%d）失败：gameArchiveDic 缺少键 %@", skinId, apiKey ?: @"?"];
            return NO;
        }

        NSString *r1 = nil, *r2 = nil, *rw = nil;
        if (!XYZAdvArchiveStaticStringCall(ctx.cppClass, "GetString", @[apiKey], &r1, &rw) ||
            !XYZAdvArchiveStaticStringCall(ctx.sdmClass, "GetGameArchiveDic", @[apiKey, @""], &r2, &rw) ||
            r1.length == 0 || r2.length == 0 || ![r1 isEqualToString:r2]) {
            XYZTrace(@"[cloud-save] forced-wear repatch read mismatch base=%d key=%@ r1Len=%lu r2Len=%lu eq=%d (%@)",
                     baseId, apiKey, (unsigned long)r1.length, (unsigned long)r2.length,
                     [r1 isEqualToString:r2] ? 1 : 0, rw ?: @"-");
            if (outErr) *outErr = [NSString stringWithFormat:@"保留强制上阵皮肤（%d）失败：Prefs 与归档缓存不一致", skinId];
            return NO;
        }

        NSString *patched = nil;
        BOOL already = NO;
        int64_t oldSkin = -1;
        NSString *pwhy = nil;
        if (!XYZAdvArchiveBuildPatched(r1, baseId, skinId, &patched, &already, &oldSkin, &pwhy)) {
            if (outErr) *outErr = [NSString stringWithFormat:@"保留强制上阵皮肤（%d）补丁构建失败：%@", skinId, pwhy ?: @"?"];
            return NO;
        }

        BOOL inSDC = NO, sdcUpdated = NO;
        if (!already) {
            NSString *sw = nil;
            NSString *failMsg = nil;
            BOOL touchedCpp = NO, touchedGad = NO;
            if (!XYZAdvArchiveStaticVoidCall(ctx.cppClass, "SetString", @[apiKey, patched], &sw)) {
                failMsg = [NSString stringWithFormat:@"保留强制上阵皮肤（%d）SetString 失败：%@", skinId, sw ?: @"?"];
            } else {
                touchedCpp = YES;
                NSString *chk1 = nil;
                if (!XYZAdvArchiveStaticStringCall(ctx.cppClass, "GetString", @[apiKey], &chk1, &sw) ||
                    ![chk1 isEqualToString:patched]) {
                    failMsg = [NSString stringWithFormat:@"保留强制上阵皮肤（%d）Prefs 回读不符", skinId];
                } else if (!XYZAdvArchiveStaticVoidCall(ctx.sdmClass, "SetGameArchiveDic", @[apiKey, patched], &sw)) {
                    failMsg = [NSString stringWithFormat:@"保留强制上阵皮肤（%d）SetGameArchiveDic 失败：%@", skinId, sw ?: @"?"];
                } else {
                    touchedGad = YES;
                    NSString *chk2 = nil;
                    if (!XYZAdvArchiveStaticStringCall(ctx.sdmClass, "GetGameArchiveDic", @[apiKey, @""], &chk2, &sw) ||
                        ![chk2 isEqualToString:patched]) {
                        failMsg = [NSString stringWithFormat:@"保留强制上阵皮肤（%d）归档缓存回读不符", skinId];
                    } else if (!XYZAdvDictTrySyncStringValue(ctx.sendDataCache, apiKey, r1, patched, &inSDC, &sdcUpdated)) {
                        failMsg = [NSString stringWithFormat:@"保留强制上阵皮肤（%d）SendDataCache 同步失败", skinId];
                    }
                }
            }
            if (failMsg) {
                BOOL restored = YES;
                if (touchedCpp) {
                    NSString *rChk = nil;
                    if (!XYZAdvArchiveStaticVoidCall(ctx.cppClass, "SetString", @[apiKey, r1], NULL) ||
                        !XYZAdvArchiveStaticStringCall(ctx.cppClass, "GetString", @[apiKey], &rChk, NULL) ||
                        ![rChk isEqualToString:r1]) {
                        restored = NO;
                    }
                }
                if (touchedGad) {
                    NSString *gChk = nil;
                    if (!XYZAdvArchiveStaticVoidCall(ctx.sdmClass, "SetGameArchiveDic", @[apiKey, r1], NULL) ||
                        !XYZAdvArchiveStaticStringCall(ctx.sdmClass, "GetGameArchiveDic", @[apiKey, @""], &gChk, NULL) ||
                        ![gChk isEqualToString:r1]) {
                        restored = NO;
                    }
                }
                if (!restored) {
                    XYZAdvRoleDomainLocked = YES;
                    XYZTrace(@"[cloud-save] forced-wear repatch rollback unconfirmed base=%d key=%@ -> domain locked", baseId, apiKey);
                }
                if (outErr) *outErr = failMsg;
                return NO;
            }
        } else {
            (void)XYZAdvDictContainsKey(ctx.sendDataCache, apiKey, &inSDC, NULL);
        }

        // Keep runtime HeroData.curSkin aligned with the forced skin without calling SaveRole.
        void *rm = XYZAdvRoleManagerRef();
        void *roleList = rm ? XYZAdvRoleListOf(rm) : NULL;
        if (roleList) {
            void *baseObj = NULL;
            int32_t liveRoleId = 0;
            if (XYZAdvFindRoleByFamilyAndSkin(roleList, baseId, skinId, &baseObj, &liveRoleId, NULL, NULL, NULL) &&
                baseObj && XYZAdvSkinOwned(baseObj)) {
                int32_t curMem = 0;
                if (XYZAdvReadFieldInt(baseObj, @"curSkin", &curMem) && curMem != skinId) {
                    BOOL rf = NO;
                    NSString *mw = nil;
                    if (!XYZAdvWriteFieldSafe(baseObj, @"curSkin", skinId, &rf, &mw)) {
                        XYZTrace(@"[cloud-save] forced-wear mem curSkin sync fail base=%d skin=%d rf=%d (%@)",
                                 baseId, skinId, rf ? 1 : 0, mw ?: @"?");
                        if (rf) XYZAdvRoleDomainLocked = YES;
                    }
                }
            }
        }

        applied++;
        XYZTrace(@"[cloud-save] forced-wear repatch base=%d skin=%d oldSkin=%lld already=%d key=%@ inSDC=%d sdcUpd=%d",
                 baseId, skinId, (long long)oldSkin, already ? 1 : 0, apiKey, inSDC ? 1 : 0, sdcUpdated ? 1 : 0);
    }

    if (outRepatched) *outRepatched = applied;
    return YES;
}

/// Runs the local save sequence:
/// 1) GameArchiveManager.SaveData(false)
/// 2) For every owned hero in RoleList: InvalidatePowerCache() + SaveDatas.SaveRole(hero, true, false)
/// 2.5) Re-apply any session forced-wear token7 patches overwritten by SaveData/SaveRole
/// 3) UnityEngine.PlayerPrefs.Save() + NSUserDefaults synchronize
static BOOL XYZAdvUploadRunLocalSave(int64_t expectedLoginUid, BOOL requireUidMatch,
                                     int32_t *outSavedRoles, int32_t *outTotalOwned,
                                     BOOL *outSaveDataCalled, BOOL *outPPFlushed,
                                     int32_t *outRepatchedWear, NSString **outErr) {
    if (outSavedRoles) *outSavedRoles = 0;
    if (outTotalOwned) *outTotalOwned = 0;
    if (outSaveDataCalled) *outSaveDataCalled = NO;
    if (outPPFlushed) *outPPFlushed = NO;
    if (outRepatchedWear) *outRepatchedWear = 0;
    if (outErr) *outErr = nil;

    void *gamCls = OXAdvCls(@"game_archive_mgr");
    void *rmCls = OXAdvCls(@"role_mgr");
    void *sdCls = OXAdvCls(@"save_datas");
    void *heroCls = OXAdvCls(@"hero_data");
    if (!gamCls || !rmCls || !sdCls || !heroCls) {
        if (outErr) *outErr = [NSString stringWithFormat:@"本地保存类缺失（GAM=%d RM=%d SD=%d Hero=%d）",
                               gamCls != NULL, rmCls != NULL, sdCls != NULL, heroCls != NULL];
        return NO;
    }

    NSString *mwhy = nil;
    void *gamSaveM = [XYZI2 resolveMethodExact:"SaveData" argc:1 onClassOrParents:gamCls
                                    wantStatic:YES retType:@"System.Void"
                                        params:@[@"System.Boolean"] reason:&mwhy];
    if (!gamSaveM) {
        if (outErr) *outErr = [NSString stringWithFormat:@"ArchiveMgr.SaveData(Boolean) 定位失败（%@）", mwhy ?: @"?"];
        return NO;
    }

    void *rm = XYZAdvUploadResolveSingleton(rmCls, [[XYZConfigVault shared] advHoldersForKey:@"role"], OXAdvClsC(@"role_mgr"), NULL);
    void *sd = XYZAdvUploadResolveSingleton(sdCls, @[@"get_SaveDataMgr"], "SaveDatas", NULL);
    if (!rm || !sd) {
        if (outErr) *outErr = @"RoleMgr 或 SaveDatas 实例不可用";
        return NO;
    }

    void *roleListM = [XYZI2 resolveMethodExact:"get_RoleList" argc:0 onClassOrParents:rmCls
                                     wantStatic:NO retType:@"System.Collections.Generic.List<HeroData>"
                                         params:@[] reason:NULL];
    if (!roleListM) {
        if (outErr) *outErr = @"RoleMgr.get_RoleList 精确签名不可用";
        return NO;
    }

    BOOL chkIsObscured = NO;
    void *chkOwnM = [XYZI2 resolveMethodExact:"CheckRoleOwnOrNot" argc:1 onClassOrParents:rmCls
                                   wantStatic:NO retType:@"System.Boolean"
                                       params:@[@"HeroData"] reason:NULL];
    if (!chkOwnM) {
        chkOwnM = [XYZI2 resolveMethodExact:"CheckRoleOwnOrNot" argc:1 onClassOrParents:rmCls
                                 wantStatic:NO retType:@"CodeStage.AntiCheat.ObscuredTypes.ObscuredBool"
                                     params:@[@"HeroData"] reason:NULL];
        if (chkOwnM) chkIsObscured = YES;
    }
    if (!chkOwnM) {
        if (outErr) *outErr = @"RoleMgr.CheckRoleOwnOrNot 精确签名不可用";
        return NO;
    }

    void *saveRoleM = [XYZI2 resolveMethodExact:"SaveRole" argc:3 onClassOrParents:sdCls
                                     wantStatic:NO retType:@"System.Void"
                                         params:@[@"HeroData", @"System.Boolean", @"System.Boolean"] reason:NULL];
    if (!saveRoleM) {
        if (outErr) *outErr = @"SaveDatas.SaveRole(HeroData,Boolean,Boolean) 精确签名不可用";
        return NO;
    }

    void *invPowerM = [XYZI2 resolveMethodExact:"InvalidatePowerCache" argc:0 onClassOrParents:heroCls
                                     wantStatic:NO retType:@"System.Void" params:@[] reason:NULL];
    if (!invPowerM) {
        if (outErr) *outErr = @"HeroData.InvalidatePowerCache() 精确签名不可用";
        return NO;
    }

    // Precheck RoleList and every element before mutating/saving anything.
    void *exc = NULL;
    NSString *iwhy = nil;
    void *roleList = [XYZI2 invokeMethodInfo:roleListM on:rm params:NULL exception:&exc reason:&iwhy];
    if (!roleList || exc || iwhy) {
        if (outErr) *outErr = [NSString stringWithFormat:@"读取角色列表失败（%@）", iwhy ?: @"?"];
        return NO;
    }
    int32_t preCount = [XYZI2 listCount:roleList];
    if (preCount < 0 || preCount > 2048) {
        if (outErr) *outErr = [NSString stringWithFormat:@"角色列表数量异常（%d）", preCount];
        return NO;
    }
    for (int32_t i = 0; i < preCount; i++) {
        void *h = [XYZI2 listItem:roleList index:i];
        if (!h || XYZAdvObjectClass(h) != heroCls) {
            if (outErr) *outErr = [NSString stringWithFormat:@"角色列表第 %d 项不是有效 HeroData", i];
            return NO;
        }
    }

    // Pin rm, sd, roleList across calls.
    uint32_t hRM = [XYZI2 gcHandleNew:rm pinned:NO];
    uint32_t hSD = [XYZI2 gcHandleNew:sd pinned:NO];
    uint32_t hList = [XYZI2 gcHandleNew:roleList pinned:NO];
    BOOL ok = NO;
    int32_t savedCount = 0;
    int32_t ownedCount = 0;

    @try {
        do {
            NSString *idWhy = nil;
            if (!XYZAdvUploadCheckIdentity(expectedLoginUid, requireUidMatch, &idWhy)) {
                if (outErr) *outErr = idWhy;
                break;
            }

            // Step 1: GameArchiveManager.SaveData(false)
            uint8_t gamArg = 0;
            void *gamParams[1] = { &gamArg };
            void *gexc = NULL;
            NSString *gwhy = nil;
            XYZTrace(@"[cloud-save] BEFORE ArchiveMgr.SaveData(false)");
            [XYZI2 invokeMethodInfo:gamSaveM on:NULL params:gamParams exception:&gexc reason:&gwhy];
            XYZTrace(@"[cloud-save] AFTER ArchiveMgr.SaveData(false) ok=%d", (!gexc && !gwhy) ? 1 : 0);
            if (outSaveDataCalled) *outSaveDataCalled = YES;
            if (gexc || gwhy) {
                if (outErr) *outErr = [NSString stringWithFormat:@"ArchiveMgr.SaveData(false) 失败（%@）", gwhy ?: @"?"];
                break;
            }

            // Step 2: Re-verify roleList count, then InvalidatePowerCache + SaveRole(hero, true, false) per owned hero.
            void *curList = hList ? [XYZI2 gcHandleTarget:hList] : roleList;
            void *curRM = hRM ? [XYZI2 gcHandleTarget:hRM] : rm;
            void *curSD = hSD ? [XYZI2 gcHandleTarget:hSD] : sd;
            if (!curList || !curRM || !curSD) {
                if (outErr) *outErr = @"本地保存句柄失效";
                break;
            }
            int32_t curCount = [XYZI2 listCount:curList];
            if (curCount != preCount) {
                if (outErr) *outErr = [NSString stringWithFormat:@"角色列表数量变化（%d -> %d）", preCount, curCount];
                break;
            }

            BOOL loopFailed = NO;
            uint8_t bTrue = 1, bFalse = 0;
            for (int32_t i = 0; i < curCount; i++) {
                curList = hList ? [XYZI2 gcHandleTarget:hList] : roleList;
                curRM = hRM ? [XYZI2 gcHandleTarget:hRM] : rm;
                curSD = hSD ? [XYZI2 gcHandleTarget:hSD] : sd;
                void *hero = curList ? [XYZI2 listItem:curList index:i] : NULL;
                if (!hero || XYZAdvObjectClass(hero) != heroCls) {
                    if (outErr) *outErr = @"角色元素读取失败";
                    loopFailed = YES;
                    break;
                }
                void *cp[1] = { hero };
                void *cexc = NULL;
                NSString *cwhy = nil;
                void *ownBox = [XYZI2 invokeMethodInfo:chkOwnM on:curRM params:cp exception:&cexc reason:&cwhy];
                BOOL owned = NO;
                if (cexc || cwhy || !ownBox || !XYZAdvUploadDecodeBoolObj(ownBox, &owned)) {
                    if (outErr) *outErr = [NSString stringWithFormat:@"角色归属解码失败（idx=%d obscured=%d）", i, chkIsObscured ? 1 : 0];
                    loopFailed = YES;
                    break;
                }
                if (!owned) continue;
                ownedCount++;

                if (!XYZAdvUploadCheckIdentity(expectedLoginUid, requireUidMatch, &idWhy)) {
                    if (outErr) *outErr = idWhy;
                    loopFailed = YES;
                    break;
                }

                void *pexc = NULL;
                NSString *pwhy = nil;
                [XYZI2 invokeMethodInfo:invPowerM on:hero params:NULL exception:&pexc reason:&pwhy];
                if (pexc || pwhy) {
                    if (outErr) *outErr = [NSString stringWithFormat:@"InvalidatePowerCache 失败（%d/%d：%@）", savedCount, ownedCount, pwhy ?: @"?"];
                    loopFailed = YES;
                    break;
                }

                if (!XYZAdvUploadCheckIdentity(expectedLoginUid, requireUidMatch, &idWhy)) {
                    if (outErr) *outErr = idWhy;
                    loopFailed = YES;
                    break;
                }

                curSD = hSD ? [XYZI2 gcHandleTarget:hSD] : sd;
                void *sp[3] = { hero, &bTrue, &bFalse };
                void *sexc = NULL;
                NSString *swhy = nil;
                [XYZI2 invokeMethodInfo:saveRoleM on:curSD params:sp exception:&sexc reason:&swhy];
                if (sexc || swhy) {
                    if (outErr) *outErr = [NSString stringWithFormat:@"SaveRole 调用失败（%d/%d：%@）", savedCount, ownedCount, swhy ?: @"?"];
                    loopFailed = YES;
                    break;
                }
                savedCount++;
            }
            if (loopFailed) break;

            // Step 2.5: Re-apply any session forced-wear token7 patches that
            // SaveData(false) / SaveRole(hero,true,false) may have overwritten.
            int32_t repatchedWear = 0;
            NSString *rwErr = nil;
            if (!XYZAdvReapplyForcedWearPatches(expectedLoginUid, requireUidMatch, &repatchedWear, &rwErr)) {
                if (outErr) *outErr = rwErr ?: @"保留强制上阵皮肤补丁失败";
                break;
            }
            if (outRepatchedWear) *outRepatchedWear = repatchedWear;

            // Step 3: Flush PlayerPrefs / NSUserDefaults synchronously to disk.
            BOOL ppFlushed = XYZAdvFlushLocalPlayerPrefs("archive-full-local");
            if (outPPFlushed) *outPPFlushed = ppFlushed;
            ok = YES;
        } while (0);
    } @finally {
        if (hList) [XYZI2 gcHandleFree:hList];
        if (hSD) [XYZI2 gcHandleFree:hSD];
        if (hRM) [XYZI2 gcHandleFree:hRM];
    }

    if (outSavedRoles) *outSavedRoles = savedCount;
    if (outTotalOwned) *outTotalOwned = ownedCount;
    return ok;
}

+ (BOOL)cloudUploadBusy {
    if (gOXUploadBusy) return YES;
    if (gOXUploadSubmitted && gOXUploadDeadline > 0) {
        if (XYZAdvUploadMonotonicNow() < gOXUploadDeadline) return YES;
        gOXUploadSubmitted = NO;
        gOXUploadDeadline = 0;
    }
    return NO;
}

+ (BOOL)cloudUploadCoolingDown:(NSTimeInterval *)remaining {
    if (remaining) *remaining = 0;
    if (!gOXUploadBusy && gOXUploadSubmitted && gOXUploadDeadline > 0) {
        NSTimeInterval rem = gOXUploadDeadline - XYZAdvUploadMonotonicNow();
        if (rem > 0) {
            if (remaining) *remaining = rem;
            return YES;
        }
        gOXUploadSubmitted = NO;
        gOXUploadDeadline = 0;
    }
    return NO;
}

+ (NSUInteger)forcedWearPendingCount {
    return gOXForcedWearMap.count;
}

+ (NSDictionary *)flushLocalArchiveOnly {
    if (!_ox_inline_adv_ok(0xE1F20314u)) {
        return @{ @"ok": @NO, @"message": OXS_E_AUTH_FAIL() };
    }
    NSString *gwhy = nil;
    if (!XYZAdvCheckWriteGate(&gwhy)) {
        return @{ @"ok": @NO, @"message": gwhy ?: OXS_E_AUTH_FAIL() };
    }
    if ([self cloudUploadBusy]) {
        return @{ @"ok": @NO, @"message": @"云上传正在进行或处于冷却中，请稍候" };
    }
    int64_t loginUid = 0;
    BOOL hasUid = XYZAdvArchiveReadUid(&loginUid, NULL) && loginUid > 0;
    int32_t saved = 0, owned = 0, repatchedWear = 0;
    BOOL saveDataCalled = NO;
    BOOL ppFlushed = NO;
    NSString *err = nil;
    XYZTrace(@"[cloud-save] flushLocalArchiveOnly begin uid=%lld", (long long)loginUid);
    BOOL ok = XYZAdvUploadRunLocalSave(loginUid, hasUid, &saved, &owned, &saveDataCalled, &ppFlushed, &repatchedWear, &err);
    XYZTrace(@"[cloud-save] flushLocalArchiveOnly end ok=%d saved=%d/%d wear=%d pp=%d err=%@",
             ok ? 1 : 0, saved, owned, repatchedWear, ppFlushed ? 1 : 0, err ?: @"-");
    if (!ok) {
        return @{
            @"ok": @NO,
            @"savedRoles": @(saved),
            @"totalOwned": @(owned),
            @"message": err ?: @"本地强刷落盘失败",
        };
    }
    NSString *wearNote = repatchedWear > 0
        ? [NSString stringWithFormat:@" + 保留 %d 项强制上阵皮肤", repatchedWear]
        : @"";
    return @{
        @"ok": @YES,
        @"savedRoles": @(saved),
        @"totalOwned": @(owned),
        @"message": [NSString stringWithFormat:@"本地强刷落盘成功：已调用 SaveData(false) + 保存 %d/%d 个角色%@ + %@。",
                     saved, owned, wearNote, ppFlushed ? @"PlayerPrefs.Save()" : @"NSUserDefaults 同步（PlayerPrefs.Save 不可用）"],
    };
}

+ (NSDictionary *)startCloudUpload {
    if (!_ox_inline_adv_ok(0xE2F31425u)) {
        return @{ @"status": @"error", @"message": OXS_E_AUTH_FAIL() };
    }
    if (gOXUploadBusy) {
        return @{ @"status": @"busy", @"message": @"上传正在进行中；请等待本轮结果" };
    }
    NSTimeInterval rem = 0;
    if ([self cloudUploadCoolingDown:&rem]) {
        return @{
            @"status": @"cooldown",
            @"remaining": @(ceil(rem)),
            @"message": [NSString stringWithFormat:@"上一轮上传结果未知（冷却中，剩余 %.0f 秒）；倒计时结束前禁止重复提交", ceil(rem)],
        };
    }
    NSString *gwhy = nil;
    if (!XYZAdvCheckWriteGate(&gwhy)) {
        return @{ @"status": @"error", @"message": gwhy ?: OXS_E_AUTH_FAIL() };
    }

    // 1. Resolve ArchiveFullSyncClient & SharedLogicCultivateSession
    void *syncCls = OXAdvCls(@"archive_sync_client");
    void *sessCls = OXAdvCls(@"cultivate_session");
    if (!syncCls || !sessCls) {
        return @{ @"status": @"error", @"message": @"当前游戏版本缺少 SyncClient 或 CultivateSession；未保存未上传" };
    }
    void *sockM = [XYZI2 resolveMethodExact:"IsSocketReady" argc:0 onClassOrParents:syncCls
                                 wantStatic:YES retType:@"System.Boolean" params:@[] reason:NULL];
    void *busyM = [XYZI2 resolveMethodExact:"get_IsSubmitBusy" argc:0 onClassOrParents:sessCls
                                 wantStatic:YES retType:@"System.Boolean" params:@[] reason:NULL];
    if (!sockM || !busyM) {
        return @{ @"status": @"error", @"message": @"连接或结算状态接口签名不符；未保存未上传" };
    }
    void *exc = NULL; NSString *w = nil;
    void *sockBox = [XYZI2 invokeMethodInfo:sockM on:NULL params:NULL exception:&exc reason:&w];
    BOOL sockReady = NO;
    if (exc || w || !XYZAdvUploadDecodeBoolObj(sockBox, &sockReady)) {
        return @{ @"status": @"error", @"message": @"连接状态读取失败；未保存未上传" };
    }
    exc = NULL; w = nil;
    void *busyBox = [XYZI2 invokeMethodInfo:busyM on:NULL params:NULL exception:&exc reason:&w];
    BOOL submitBusy = YES;
    if (exc || w || !XYZAdvUploadDecodeBoolObj(busyBox, &submitBusy)) {
        return @{ @"status": @"error", @"message": @"结算状态读取失败；未保存未上传" };
    }
    if (!sockReady || submitBusy) {
        return @{
            @"status": @"error",
            @"message": [NSString stringWithFormat:@"连接或结算状态验证失败（socketReady=%d submitBusy=%d）；请稍后重试，未保存未上传",
                         sockReady ? 1 : 0, submitBusy ? 1 : 0],
        };
    }

    // 2. Resolve playerId via TryResolvePlayerId(out Int64) + login UID
    void *resolvePidM = [XYZI2 resolveMethodExact:"TryResolvePlayerId" argc:1 onClassOrParents:syncCls
                                       wantStatic:YES retType:@"System.Boolean"
                                           params:@[@"System.Int64&"] reason:NULL];
    if (!resolvePidM) {
        return @{ @"status": @"error", @"message": @"玩家解析签名不匹配（TryResolvePlayerId）；未保存未上传" };
    }
    int64_t playerId = 0;
    void *rp[1] = { &playerId };
    exc = NULL; w = nil;
    void *pidBox = [XYZI2 invokeMethodInfo:resolvePidM on:NULL params:rp exception:&exc reason:&w];
    BOOL pidOK = NO;
    if (exc || w || !XYZAdvUploadDecodeBoolObj(pidBox, &pidOK) || !pidOK) {
        return @{ @"status": @"error", @"message": @"当前玩家尚未登录；请重新进入游戏后再上传" };
    }
    if (playerId <= 0) {
        return @{ @"status": @"error", @"message": @"玩家标识无效；未保存未上传" };
    }

    int64_t loginUid = 0;
    NSString *uwhy = nil;
    BOOL hasLoginUid = XYZAdvArchiveReadUid(&loginUid, &uwhy) && loginUid > 0;
    if (!hasLoginUid) {
        return @{ @"status": @"error", @"message": [NSString stringWithFormat:@"无法读取登录 UID（%@）；未保存未上传", uwhy ?: @"?"] };
    }

    // 3. Resolve ForceUploadNow(Action<Boolean>, Int64)
    void *actionCls = NULL;
    NSString *fwhy = nil;
    void *forceM = XYZAdvUploadFindForceUploadMethod(syncCls, &actionCls, &fwhy);
    if (!forceM || !actionCls) {
        return @{ @"status": @"error", @"message": fwhy ?: @"ForceUpload(Action<Boolean>, Int64) 定位失败；未上传" };
    }

    // 4. Construct managed List<Boolean> + Action<Boolean> delegate pointing to list.Add
    void *actionTypeObj = [XYZI2 typeObjectOfClass:actionCls];
    void *sysTypeCls = [XYZI2 classInNamespace:"System" name:"Type"];
    void *activatorCls = [XYZI2 classInNamespace:"System" name:"Activator"];
    void *delegateCls = [XYZI2 classInNamespace:"System" name:"Delegate"];
    if (!actionTypeObj || !sysTypeCls || !activatorCls || !delegateCls) {
        return @{ @"status": @"error", @"message": @"托管回调类型解析失败；未保存未上传" };
    }
    void *getTypeM = [XYZI2 resolveMethodExact:"GetType" argc:1 onClassOrParents:sysTypeCls
                                    wantStatic:YES retType:@"System.Type"
                                        params:@[@"System.String"] reason:NULL];
    void *createInstM = [XYZI2 resolveMethodExact:"CreateInstance" argc:1 onClassOrParents:activatorCls
                                       wantStatic:YES retType:@"System.Object"
                                           params:@[@"System.Type"] reason:NULL];
    void *createDelM = [XYZI2 resolveMethodExact:"CreateDelegate" argc:3 onClassOrParents:delegateCls
                                      wantStatic:YES retType:@"System.Delegate"
                                          params:@[@"System.Type", @"System.Object", @"System.String"] reason:NULL];
    if (!getTypeM || !createInstM || !createDelM) {
        return @{ @"status": @"error", @"message": @"上传回调容器反射方法缺失；未保存未上传" };
    }

    void *listTypeStr = [XYZI2 newString:@"System.Collections.Generic.List`1[[System.Boolean, mscorlib]]"];
    void *addStr = [XYZI2 newString:@"Add"];
    if (!listTypeStr || !addStr) {
        return @{ @"status": @"error", @"message": @"回调参数字符串分配失败；未保存未上传" };
    }
    void *gtp[1] = { listTypeStr };
    exc = NULL; w = nil;
    void *listTypeObj = [XYZI2 invokeMethodInfo:getTypeM on:NULL params:gtp exception:&exc reason:&w];
    if (!listTypeObj || exc || w) {
        return @{ @"status": @"error", @"message": @"构造 List<Boolean> 类型失败；未保存未上传" };
    }
    void *cip[1] = { listTypeObj };
    exc = NULL; w = nil;
    void *listObj = [XYZI2 invokeMethodInfo:createInstM on:NULL params:cip exception:&exc reason:&w];
    if (!listObj || exc || w || [XYZI2 listCount:listObj] != 0) {
        return @{ @"status": @"error", @"message": @"上传回调容器构造失败；未保存未上传" };
    }
    void *cdp[3] = { actionTypeObj, listObj, addStr };
    exc = NULL; w = nil;
    void *delegateObj = [XYZI2 invokeMethodInfo:createDelM on:NULL params:cdp exception:&exc reason:&w];
    if (!delegateObj || exc || w) {
        return @{ @"status": @"error", @"message": [NSString stringWithFormat:@"创建上传回调委托失败（%@）；未保存未上传", w ?: @"?"] };
    }

    uint32_t listHandle = [XYZI2 gcHandleNew:listObj pinned:YES];
    uint32_t delHandle = [XYZI2 gcHandleNew:delegateObj pinned:YES];
    if (!listHandle || !delHandle) {
        if (listHandle) [XYZI2 gcHandleFree:listHandle];
        if (delHandle) [XYZI2 gcHandleFree:delHandle];
        return @{ @"status": @"error", @"message": @"回调保活句柄分配失败；未保存未上传" };
    }

    // 5. Run local save sequence (GameArchiveManager.SaveData(false) + owned roles + forced-wear repatch + PlayerPrefs.Save)
    int32_t savedRoles = 0, totalOwned = 0, repatchedWear = 0;
    BOOL saveDataCalled = NO;
    BOOL ppFlushed = NO;
    NSString *lerr = nil;
    XYZTrace(@"[cloud-upload] start pid=%lld uid=%lld forcedWear=%lu",
             (long long)playerId, (long long)loginUid, (unsigned long)gOXForcedWearMap.count);
    BOOL localOK = XYZAdvUploadRunLocalSave(loginUid, YES, &savedRoles, &totalOwned, &saveDataCalled, &ppFlushed, &repatchedWear, &lerr);
    if (!localOK) {
        [XYZI2 gcHandleFree:listHandle];
        [XYZI2 gcHandleFree:delHandle];
        NSString *suffix = saveDataCalled
            ? [NSString stringWithFormat:@"（本地保存已调用，角色保存 %d/%d，未上传）", savedRoles, totalOwned]
            : @"（未保存未上传）";
        return @{
            @"status": @"error",
            @"message": [NSString stringWithFormat:@"%@ %@", lerr ?: @"本地保存失败", suffix],
        };
    }

    // 6. Final identity check + arm state + invoke ForceUploadNow(delegate, playerId)
    NSString *idWhy = nil;
    if (!XYZAdvUploadCheckIdentity(loginUid, YES, &idWhy)) {
        [XYZI2 gcHandleFree:listHandle];
        [XYZI2 gcHandleFree:delHandle];
        return @{
            @"status": @"error",
            @"message": [NSString stringWithFormat:@"%@（本地保存已调用，角色保存 %d/%d，未上传）",
                         idWhy ?: @"门禁或身份变更", savedRoles, totalOwned],
        };
    }

    void *liveDel = [XYZI2 gcHandleTarget:delHandle];
    if (!liveDel) {
        [XYZI2 gcHandleFree:listHandle];
        [XYZI2 gcHandleFree:delHandle];
        return @{ @"status": @"error", @"message": @"回调句柄已失效；本地保存已调用，未上传" };
    }

    gOXUploadBusy = YES;
    gOXUploadSubmitted = YES;
    gOXUploadLoginUid = loginUid;
    gOXUploadPlayerId = playerId;
    gOXUploadListHandle = listHandle;
    gOXUploadDelegateHandle = delHandle;
    gOXUploadSavedRoles = savedRoles;
    gOXUploadTotalOwned = totalOwned;
    gOXUploadRepatchedWear = repatchedWear;
    gOXUploadDeadline = XYZAdvUploadMonotonicNow() + 45.0;

    int64_t pidArg = playerId;
    void *fp[2] = { liveDel, &pidArg };
    exc = NULL; w = nil;
    XYZTrace(@"[cloud-upload] BEFORE ForceUpload(delegate, pid=%lld) savedRoles=%d/%d",
             (long long)pidArg, savedRoles, totalOwned);
    [XYZI2 invokeMethodInfo:forceM on:NULL params:fp exception:&exc reason:&w];
    XYZTrace(@"[cloud-upload] AFTER ForceUpload exc=%p why=%@", exc, w ?: @"-");

    if (exc || w) {
        // ForceUploadNow was invoked; outcome is unknown -> keep 45s cooldown, release handles.
        XYZAdvUploadFreeHandles();
        gOXUploadBusy = NO;
        return @{
            @"status": @"error",
            @"message": [NSString stringWithFormat:@"上传调用异常（%@）；结果未知，45 秒冷却内禁止重复提交", w ?: @"?"],
        };
    }

    NSString *wearNote = repatchedWear > 0
        ? [NSString stringWithFormat:@"，已保留 %d 项强制上阵皮肤", repatchedWear]
        : @"";
    return @{
        @"status": @"started",
        @"savedRoles": @(savedRoles),
        @"totalOwned": @(totalOwned),
        @"message": [NSString stringWithFormat:@"本地已保存（%d/%d 角色%@），正在上传到服务器…", savedRoles, totalOwned, wearNote],
    };
}

+ (NSDictionary *)pollCloudUpload {
    if (!_ox_inline_adv_ok(0xE3F42536u)) {
        [self cancelCloudUploadWithReason:@"授权状态失效"];
        return @{ @"status": @"error", @"message": OXS_E_AUTH_FAIL() };
    }
    if (!gOXUploadBusy) {
        return @{ @"status": @"idle", @"message": @"无进行中的上传" };
    }

    NSString *idWhy = nil;
    if (!XYZAdvUploadCheckIdentity(gOXUploadLoginUid, YES, &idWhy)) {
        XYZAdvUploadFreeHandles();
        gOXUploadBusy = NO;
        return @{
            @"status": @"cancelled",
            @"message": [NSString stringWithFormat:@"%@；结果未知，冷却期内请勿重复提交", idWhy ?: @"前台/身份已变更"],
        };
    }

    void *listObj = gOXUploadListHandle ? [XYZI2 gcHandleTarget:gOXUploadListHandle] : NULL;
    if (!listObj) {
        XYZAdvUploadFreeHandles();
        gOXUploadBusy = NO;
        return @{ @"status": @"error", @"message": @"回调容器已失效；结果未知" };
    }

    int32_t cnt = [XYZI2 listCount:listObj];
    if (cnt > 0) {
        void *item0 = [XYZI2 listItem:listObj index:0];
        BOOL okVal = NO;
        BOOL decoded = item0 && XYZAdvUploadDecodeBoolObj(item0, &okVal);
        int32_t saved = gOXUploadSavedRoles;
        int32_t owned = gOXUploadTotalOwned;
        int32_t repatched = gOXUploadRepatchedWear;
        XYZTrace(@"[cloud-upload] callback received decoded=%d ok=%d saved=%d/%d wear=%d",
                 decoded ? 1 : 0, okVal ? 1 : 0, saved, owned, repatched);
        if (!decoded) {
            // Keep 45s unknown-result cooldown; free handles and stop polling.
            XYZAdvUploadFreeHandles();
            gOXUploadBusy = NO;
            return @{ @"status": @"error", @"message": @"回调结果解码失败；结果未确认，冷却期内请勿重复提交" };
        }
        XYZAdvUploadResetAll();
        if (okVal) {
            XYZAdvFlushLocalPlayerPrefs("cloud-upload-ok");
            NSString *wearNote = repatched > 0
                ? [NSString stringWithFormat:@"并保留 %d 项强制上阵皮肤", repatched]
                : @"";
            return @{
                @"status": @"ok",
                @"savedRoles": @(saved),
                @"totalOwned": @(owned),
                @"message": [NSString stringWithFormat:@"上传成功（已保存 %d/%d 个角色%@并同步至服务器）。现在可强行关闭后台并重开核对。",
                             saved, owned, wearNote],
            };
        }
        return @{ @"status": @"rejected", @"message": @"上传被服务器拒绝（回调返回 false）" };
    }

    NSTimeInterval rem = gOXUploadDeadline - XYZAdvUploadMonotonicNow();
    if (rem <= 0) {
        XYZAdvUploadResetAll();
        XYZTrace(@"[cloud-upload] timeout after 45s");
        return @{ @"status": @"timeout", @"message": @"上传结果超时未确认（45 秒）；结果未知，请稍后核对存档" };
    }

    return @{
        @"status": @"pending",
        @"remaining": @(ceil(rem)),
        @"message": [NSString stringWithFormat:@"正在等待服务器确认…（剩余 %.0f 秒）", ceil(rem)],
    };
}

+ (NSString *)cancelCloudUploadWithReason:(NSString *)reason {
    BOOL wasSubmitted = gOXUploadSubmitted;
    BOOL wasBusy = gOXUploadBusy;
    XYZAdvUploadFreeHandles();
    gOXUploadBusy = NO;
    if (!wasSubmitted) {
        gOXUploadDeadline = 0;
        gOXUploadLoginUid = 0;
        gOXUploadPlayerId = 0;
        return @"上传已取消；未保存未上传";
    }
    if (wasBusy) {
        XYZTrace(@"[cloud-upload] cancelled reason=%@ (cooldown kept)", reason ?: @"-");
    }
    return [NSString stringWithFormat:@"上传已中止（%@）；结果未知，冷却倒计时结束前禁止重复提交",
            reason.length ? reason : @"用户取消/离开页面"];
}

+ (NSString *)cloudUploadDiagnostics {
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"===== 存档保存与云上传诊断 %@ (只读) =====\n", kOXVersionString];
    if (![self ready]) {
        [out appendString:@"IL2CPP 未就绪\n"];
        return out;
    }
    @try {
        [out appendFormat:@"state: busy=%d submitted=%d coolingDown=%d\n",
         gOXUploadBusy ? 1 : 0, gOXUploadSubmitted ? 1 : 0, [self cloudUploadCoolingDown:NULL] ? 1 : 0];

        void *syncCls = OXAdvCls(@"archive_sync_client");
        void *sessCls = OXAdvCls(@"cultivate_session");
        void *gamCls = OXAdvCls(@"game_archive_mgr");
        void *rmCls = OXAdvCls(@"role_mgr");
        void *sdCls = OXAdvCls(@"save_datas");
        void *sdmCls = OXAdvCls(@"save_data_mgr");
        void *ppCls = [XYZI2 classInImage:@"UnityEngine.CoreModule.dll" namespace:"UnityEngine" name:"PlayerPrefs"];
        if (!ppCls) ppCls = [XYZI2 classNamed:"PlayerPrefs"];

        [out appendFormat:@"SyncClient: %s (%@)\n", syncCls ? "OK" : "MISSING",
         syncCls ? [XYZI2 imageNameOfClass:syncCls] : @"-"];
        if (syncCls) {
            void *sockM = [XYZI2 resolveMethodExact:"IsSocketReady" argc:0 onClassOrParents:syncCls
                                         wantStatic:YES retType:@"System.Boolean" params:@[] reason:NULL];
            BOOL sockOK = NO;
            if (sockM) {
                void *exc = NULL; NSString *w = nil;
                void *b = [XYZI2 invokeMethodInfo:sockM on:NULL params:NULL exception:&exc reason:&w];
                if (!exc && !w) XYZAdvUploadDecodeBoolObj(b, &sockOK);
            }
            void *pidM = [XYZI2 resolveMethodExact:"TryResolvePlayerId" argc:1 onClassOrParents:syncCls
                                        wantStatic:YES retType:@"System.Boolean" params:@[@"System.Int64&"] reason:NULL];
            BOOL pidRes = NO; int64_t pidVal = 0;
            if (pidM) {
                void *rp[1] = { &pidVal }; void *exc = NULL; NSString *w = nil;
                void *b = [XYZI2 invokeMethodInfo:pidM on:NULL params:rp exception:&exc reason:&w];
                if (!exc && !w) XYZAdvUploadDecodeBoolObj(b, &pidRes);
            }
            void *aCls = NULL; NSString *fwhy = nil;
            void *fm = XYZAdvUploadFindForceUploadMethod(syncCls, &aCls, &fwhy);
            [out appendFormat:@"  IsSocketReady: %s val=%d\n", sockM ? "OK" : "FAIL", sockOK ? 1 : 0];
            [out appendFormat:@"  TryResolvePlayerId: %s ok=%d pid=%lld\n", pidM ? "OK" : "FAIL", pidRes ? 1 : 0, (long long)pidVal];
            [out appendFormat:@"  ForceUpload: %s (%@)\n", fm ? "OK" : "FAIL", fm ? [XYZI2 typeNameOfClass:aCls] : (fwhy ?: @"-")];
        }

        [out appendFormat:@"CultivateSession: %s\n", sessCls ? "OK" : "MISSING"];
        if (sessCls) {
            void *bm = [XYZI2 resolveMethodExact:"get_IsSubmitBusy" argc:0 onClassOrParents:sessCls
                                      wantStatic:YES retType:@"System.Boolean" params:@[] reason:NULL];
            BOOL bVal = NO;
            if (bm) {
                void *exc = NULL; NSString *w = nil;
                void *b = [XYZI2 invokeMethodInfo:bm on:NULL params:NULL exception:&exc reason:&w];
                if (!exc && !w) XYZAdvUploadDecodeBoolObj(b, &bVal);
            }
            [out appendFormat:@"  get_IsSubmitBusy: %s val=%d\n", bm ? "OK" : "FAIL", bVal ? 1 : 0];
        }

        [out appendFormat:@"ArchiveMgr: %s SaveData(Boolean)=%@\n",
         gamCls ? "OK" : "MISSING",
         gamCls ? XYZAdvContractBreakdown(gamCls, "SaveData", @[@"System.Boolean"], @"System.Void", YES) : @"-"];

        NSString *rmHow = nil, *sdHow = nil;
        void *rm = rmCls ? XYZAdvUploadResolveSingleton(rmCls, [[XYZConfigVault shared] advHoldersForKey:@"role"], OXAdvClsC(@"role_mgr"), &rmHow) : NULL;
        void *sd = sdCls ? XYZAdvUploadResolveSingleton(sdCls, @[@"get_SaveDataMgr"], "SaveDatas", &sdHow) : NULL;
        [out appendFormat:@"RoleMgr: %s (%@) SaveDatas: %s (%@)\n",
         rm ? "OK" : "MISSING", rmHow ?: @"-", sd ? "OK" : "MISSING", sdHow ?: @"-"];

        [out appendFormat:@"UnityEngine.PlayerPrefs: %s Save()=%@\n",
         ppCls ? "OK" : "MISSING",
         ppCls ? XYZAdvContractBreakdown(ppCls, "Save", @[], @"System.Void", YES) : @"-"];

        int64_t loginUid = 0; NSString *uwhy = nil;
        BOOL uok = XYZAdvArchiveReadUid(&loginUid, &uwhy);
        [out appendFormat:@"LoginUtil UID: ok=%d uid=%lld (%@)\n", uok ? 1 : 0, (long long)loginUid, uwhy ?: @"-"];

        if (sdmCls) {
            int32_t canSave = -1, isCache = -1;
            [XYZI2 readStaticIntOfClass:sdmCls names:@[@"canSave"] value:&canSave used:NULL];
            [XYZI2 readStaticIntOfClass:sdmCls names:@[@"isCache"] value:&isCache used:NULL];
            void *gad = [XYZI2 staticMemberOfClass:sdmCls names:@[@"gameArchiveDic"] used:NULL];
            void *sdc = [XYZI2 staticMemberOfClass:sdmCls names:@[@"SendDataCache"] used:NULL];
            [out appendFormat:@"SaveDataManager: canSave=%d isCache=%d gameArchiveDic=%p SendDataCache=%p\n",
             canSave, isCache, gad, sdc];
        }

        [out appendFormat:@"forcedWearPending: %lu\n", (unsigned long)gOXForcedWearMap.count];
        for (NSNumber *bk in [[gOXForcedWearMap allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
            NSDictionary *e = gOXForcedWearMap[bk];
            int32_t bId = [e[@"baseId"] intValue];
            int32_t sId = [e[@"skinId"] intValue];
            NSString *ak = e[@"apiKey"] ?: @"";
            XYZAdvArchiveCtx actx;
            NSString *lk = nil, *rk = nil;
            int64_t f7Cpp = -1, f7Gad = -1;
            BOOL inSDC = NO;
            if (XYZAdvArchiveOpen(&actx, bId, &lk, &rk, NULL)) {
                NSString *a1 = nil, *a2 = nil;
                if (XYZAdvArchiveStaticStringCall(actx.cppClass, "GetString", @[ak], &a1, NULL) && a1.length > 0) {
                    NSData *d1 = [a1 dataUsingEncoding:NSUTF8StringEncoding];
                    XYZAdvArchiveHeader h1;
                    if (d1.length && XYZAdvArchiveParseHeaderBytes((const uint8_t *)d1.bytes, d1.length, bId, &h1, NULL)) f7Cpp = h1.oldSkin;
                }
                if (XYZAdvArchiveStaticStringCall(actx.sdmClass, "GetGameArchiveDic", @[ak, @""], &a2, NULL) && a2.length > 0) {
                    NSData *d2 = [a2 dataUsingEncoding:NSUTF8StringEncoding];
                    XYZAdvArchiveHeader h2;
                    if (d2.length && XYZAdvArchiveParseHeaderBytes((const uint8_t *)d2.bytes, d2.length, bId, &h2, NULL)) f7Gad = h2.oldSkin;
                }
                (void)XYZAdvDictContainsKey(actx.sendDataCache, ak, &inSDC, NULL);
            }
            [out appendFormat:@"  base=%d targetSkin=%d key=%@ token7(cpp=%lld gad=%lld) inSDC=%d\n",
             bId, sId, ak, (long long)f7Cpp, (long long)f7Gad, inSDC ? 1 : 0];
        }
    } @catch (NSException *ex) {
        [out appendFormat:@"cloudUploadDiagnostics exception: %@\n", ex.name ?: @"?"];
    }
    return out;
}

#pragma mark - v41.0.14 Zecter (变身器) module

static NSString *XYZAdvZecterLockMessage(void) {
    return @"上次变身器保存结果未确认，本会话已锁定变身器写入；请重启游戏核对";
}

static NSDictionary *XYZAdvZecterMeta(void) {
    NSDictionary *m = [[XYZConfigVault shared] advDictForKey:@"zecter_meta"];
    return [m isKindOfClass:[NSDictionary class]] ? m : @{};
}

static NSDictionary *XYZAdvZecterAttrLabels(void) {
    NSDictionary *m = [[XYZConfigVault shared] advDictForKey:@"zecter_attr_labels"];
    return [m isKindOfClass:[NSDictionary class]] ? m : @{};
}

static int32_t XYZAdvZecterSkillAttrID(void) {
    NSNumber *n = XYZAdvZecterMeta()[@"skill_attr_id"];
    int32_t v = n ? n.intValue : 0;
    return v > 0 ? v : 10;
}

static int32_t XYZAdvZecterPassiveUpgradeOffset(void) {
    NSNumber *n = XYZAdvZecterMeta()[@"passive_upgrade_offset"];
    int32_t v = n ? n.intValue : 0;
    return v > 0 ? v : 10000;
}

static int32_t XYZAdvZecterActiveSkillBase(void) {
    NSNumber *n = XYZAdvZecterMeta()[@"active_skill_base"];
    int32_t v = n ? n.intValue : 0;
    return v > 0 ? v : 11000;
}

static int32_t XYZAdvZecterActiveSkillCount(void) {
    NSNumber *n = XYZAdvZecterMeta()[@"active_skill_count"];
    int32_t v = n ? n.intValue : 0;
    return (v > 0 && v <= 64) ? v : 15;
}

static NSArray<NSNumber *> *XYZAdvZecterPassiveSkillIDs(void) {
    id arr = XYZAdvZecterMeta()[@"passive_skill_ids"];
    if ([arr isKindOfClass:[NSArray class]] && [(NSArray *)arr count] > 0) return arr;
    return @[];
}

// Map UI stat slot number (2..5) to real index inside ZectersData.Attribute:
// [0]=main stat (locked), [1]=slot 2, [2]=passive skill (locked), [3]=slot 3, [4]=slot 4, [5]=slot 5.
static int32_t XYZAdvZecterRawIndexForDisplaySlot(int32_t displaySlot) {
    switch (displaySlot) {
        case 2: return 1;
        case 3: return 3;
        case 4: return 4;
        case 5: return 5;
        default: return -1;
    }
}

static int32_t XYZAdvZecterDisplaySlotForRawIndex(int32_t rawIdx) {
    switch (rawIdx) {
        case 0: return 1;
        case 1: return 2;
        case 3: return 3;
        case 4: return 4;
        case 5: return 5;
        default: return 0; // index 2 = passive skill
    }
}

static void *XYZAdvZecterManager(void) {
    return OXAdvMgr(@"zecter", @"zecter_mgr");
}

static void *XYZAdvZecterListFromManager(void *mgr) {
    if (!mgr) return NULL;
    NSString *fld = OXAdvFld(@"zecter_list");
    void *list = fld.length ? [XYZI2 getObjectMember:mgr names:@[fld] used:NULL] : NULL;
    if (list) return list;
    const char *gm = OXAdvMthC(@"get_zecter_list");
    if (gm && gm[0]) {
        void *klass = [XYZI2 classOfObject:mgr];
        NSString *lt = OXAdvListType(@"zecters_data");
        if (klass && lt.length) {
            NSString *w = nil; void *exc = NULL;
            list = [XYZI2 invokeExactOn:mgr class:klass method:gm retType:lt
                             paramTypes:@[] params:NULL exception:&exc reason:&w];
            if (exc || w) list = NULL;
        }
    }
    return list;
}

static NSString *XYZAdvZecterCallLString(void *obj, NSString *mthKey) {
    if (!obj) return nil;
    const char *mn = OXAdvMthC(mthKey);
    void *klass = [XYZI2 classOfObject:obj];
    if (!klass || !mn || !mn[0]) return nil;
    NSString *w = nil; void *exc = NULL;
    void *res = [XYZI2 invokeExactOn:obj class:klass method:mn retType:@"System.String"
                          paramTypes:@[] params:NULL exception:&exc reason:&w];
    if (exc || w || !res) return nil;
    NSString *s = [XYZI2 stringFromIl2Cpp:res];
    return s.length ? s : nil;
}

static NSDictionary *XYZAdvZecterSkillInfo(int32_t skillId) {
    if (skillId <= 0) return nil;
    void *sm = OXAdvMgr(@"skill", @"skill_mgr");
    if (!sm) return nil;
    void *smCls = [XYZI2 classOfObject:sm];
    if (!smCls) return nil;
    const char *mBase = OXAdvMthC(@"get_skill_base_info");
    const char *mCreate = OXAdvMthC(@"create_skill");
    void *skillObj = NULL;
    if (mBase && mBase[0]) {
        int32_t a0 = skillId; void *args[1] = { &a0 }; void *exc = NULL; NSString *w = nil;
        skillObj = [XYZI2 invokeExactOn:sm class:smCls method:mBase retType:@"SkillData"
                             paramTypes:@[@"System.Int32"] params:args exception:&exc reason:&w];
        if (exc || w) skillObj = NULL;
    }
    if (!skillObj && mCreate && mCreate[0]) {
        int32_t a0 = skillId; void *args[1] = { &a0 }; void *exc = NULL; NSString *w = nil;
        skillObj = [XYZI2 invokeExactOn:sm class:smCls method:mCreate retType:@"SkillData"
                             paramTypes:@[@"System.Int32"] params:args exception:&exc reason:&w];
        if (exc || w) skillObj = NULL;
    }
    if (!skillObj) return nil;
    int32_t gotId = 0;
    if (![XYZI2 readIntMember:skillObj names:@[@"ID"] value:&gotId used:NULL] || gotId != skillId) {
        return nil;
    }
    NSString *name = XYZAdvZecterCallLString(skillObj, @"get_l_name");
    if (!name.length) {
        NSString *raw = nil;
        if ([XYZI2 readStringMember:skillObj names:@[@"Name"] value:&raw used:NULL] && raw.length) name = raw;
    }
    NSString *desc = XYZAdvZecterCallLString(skillObj, @"get_l_describe") ?: @"";
    return @{
        @"id": @(skillId),
        @"name": name.length ? name : [NSString stringWithFormat:@"技能 #%d", skillId],
        @"describe": desc,
    };
}

static NSString *XYZAdvZecterAttrName(void *attrObj, int32_t attrId) {
    NSString *lbl = XYZAdvZecterAttrLabels()[[NSString stringWithFormat:@"%d", attrId]];
    if ([lbl isKindOfClass:[NSString class]] && lbl.length > 0) return lbl;
    NSString *lAttr = XYZAdvZecterCallLString(attrObj, @"get_l_attr");
    if (lAttr.length > 0) return lAttr;
    NSString *raw = nil;
    if (attrObj && [XYZI2 readStringMember:attrObj names:@[@"Attribute"] value:&raw used:NULL] && raw.length > 0) {
        return raw;
    }
    return [NSString stringWithFormat:@"属性 #%d", attrId];
}

static NSDictionary<NSNumber *, NSDictionary *> *XYZAdvZecterAttrConfigMap(void) {
    NSMutableDictionary<NSNumber *, NSDictionary *> *map = [NSMutableDictionary dictionary];
    void *cfgMgr = OXAdvMgr(@"configs", @"data_mgr");
    if (!cfgMgr) cfgMgr = OXAdvMgr(@"data", @"data_mgr");
    NSString *cfgFld = OXAdvFld(@"zecter_attrs_cfg");
    void *cfgList = (cfgMgr && cfgFld.length) ? [XYZI2 getObjectMember:cfgMgr names:@[cfgFld] used:NULL] : NULL;
    int32_t cnt = cfgList ? [XYZI2 listCount:cfgList] : 0;
    NSString *maxFld = OXAdvFld(@"max_value");
    for (int32_t i = 0; i < cnt && i < 128; i++) {
        void *a = [XYZI2 listItem:cfgList index:i];
        if (!a) continue;
        int32_t aid = 0;
        float minV = 0;
        int32_t maxV = 0;
        if (![XYZI2 readIntMember:a names:@[@"ID"] value:&aid used:NULL] || aid <= 0) continue;
        [XYZI2 readFloatMember:a names:@[@"Value"] value:&minV used:NULL];
        if (maxFld.length) [XYZI2 readIntMember:a names:@[maxFld] value:&maxV used:NULL];
        NSString *nm = XYZAdvZecterAttrName(a, aid);
        map[@(aid)] = @{
            @"id": @(aid),
            @"name": nm,
            @"min": @(minV),
            @"max": @(maxV > 0 ? (float)maxV : minV),
        };
    }
    return map;
}

static BOOL XYZAdvZecterTemplateExists(int32_t zecterId) {
    if (zecterId <= 0) return NO;
    void *cfgMgr = OXAdvMgr(@"configs", @"data_mgr");
    if (!cfgMgr) cfgMgr = OXAdvMgr(@"data", @"data_mgr");
    NSString *cfgFld = OXAdvFld(@"zecters_cfg");
    void *cfgList = (cfgMgr && cfgFld.length) ? [XYZI2 getObjectMember:cfgMgr names:@[cfgFld] used:NULL] : NULL;
    int32_t cnt = cfgList ? [XYZI2 listCount:cfgList] : 0;
    for (int32_t i = 0; i < cnt && i < 512; i++) {
        void *z = [XYZI2 listItem:cfgList index:i];
        if (!z) continue;
        int32_t zid = 0;
        if ([XYZI2 readIntMember:z names:@[@"ID"] value:&zid used:NULL] && zid == zecterId) return YES;
    }
    return NO;
}

static void *XYZAdvZecterFindCreateSpecMethod(void *zmCls, NSString **why) {
    if (why) *why = nil;
    const char *mn = OXAdvMthC(@"create_zecter_spec");
    NSString *retCls = OXAdvClsName(@"zecters_data");
    if (!zmCls || !mn || !mn[0] || !retCls.length) {
        if (why) *why = @"缺少创建方法配置";
        return NULL;
    }
    NSArray<NSValue *> *cands = [XYZI2 methodsNamed:mn argc:4 onClass:zmCls wantStatic:NO retType:retCls];
    void *found = NULL;
    for (NSValue *v in cands) {
        void *m = v.pointerValue;
        NSString *p0 = [XYZI2 paramTypeNameOfMethodInfo:m index:0];
        NSString *p1 = [XYZI2 paramTypeNameOfMethodInfo:m index:1];
        NSString *p2 = [XYZI2 paramTypeNameOfMethodInfo:m index:2];
        NSString *p3 = [XYZI2 paramTypeNameOfMethodInfo:m index:3];
        if ([p0 isEqualToString:@"System.Int32"] &&
            [p1 isEqualToString:@"System.Int32"] &&
            [p2 isEqualToString:@"System.Boolean"] &&
            [p3 containsString:@"Random"]) {
            if (found) {
                if (why) *why = @"创建方法重载不唯一";
                return NULL;
            }
            found = m;
        }
    }
    if (!found && why) *why = @"未匹配到 4 参创建方法签名";
    return found;
}

static void *XYZAdvZecterCreateAttrByID(void *zm, int32_t attrId, NSString **why) {
    if (why) *why = nil;
    if (!zm || attrId <= 0) {
        if (why) *why = @"参数无效";
        return NULL;
    }
    void *zmCls = [XYZI2 classOfObject:zm];
    const char *mn = OXAdvMthC(@"create_zecter_attr");
    NSString *retCls = OXAdvClsName(@"zecter_attr");
    if (!zmCls || !mn || !mn[0] || !retCls.length) {
        if (why) *why = @"缺少词条构造方法配置";
        return NULL;
    }
    int32_t a0 = attrId;
    void *args[1] = { &a0 };
    void *exc = NULL;
    NSString *w = nil;
    void *obj = [XYZI2 invokeExactOn:zm class:zmCls method:mn retType:retCls
                          paramTypes:@[@"System.Int32"] params:args exception:&exc reason:&w];
    if (exc || w || !obj) {
        if (why) *why = w ?: (exc ? [XYZI2 formatIl2CppException:exc maxLength:120] : @"构造词条返回空");
        return NULL;
    }
    int32_t gotId = 0;
    if (![XYZI2 readIntMember:obj names:@[@"ID"] value:&gotId used:NULL] || gotId != attrId) {
        if (why) *why = [NSString stringWithFormat:@"构造词条 ID 异常（期望 %d 实际 %d）", attrId, gotId];
        return NULL;
    }
    return obj;
}

static BOOL XYZAdvZecterRecalcAggregate(void *zm, void *zec, NSString **why) {
    if (why) *why = nil;
    if (!zm || !zec) {
        if (why) *why = @"管理器或对象为空";
        return NO;
    }
    void *zmCls = [XYZI2 classOfObject:zm];
    const char *mn = OXAdvMthC(@"set_zecter_attr");
    NSString *pCls = OXAdvClsName(@"zecters_data");
    if (!zmCls || !mn || !mn[0] || !pCls.length) {
        if (why) *why = @"缺少属性汇总方法配置";
        return NO;
    }
    void *args[1] = { zec };
    void *exc = NULL;
    NSString *w = nil;
    [XYZI2 invokeExactOn:zm class:zmCls method:mn retType:@"System.Void"
              paramTypes:@[pCls] params:args exception:&exc reason:&w];
    if (exc || w) {
        if (why) *why = w ?: [XYZI2 formatIl2CppException:exc maxLength:120];
        return NO;
    }
    return YES;
}

static BOOL XYZAdvZecterPrecheckSave(void **outSaveMgr, void **outSaveM, void **outReadM, NSString **why) {
    if (outSaveMgr) *outSaveMgr = NULL;
    if (outSaveM) *outSaveM = NULL;
    if (outReadM) *outReadM = NULL;
    if (why) *why = nil;
    void *sd = OXAdvMgr(@"save", @"save_datas");
    if (!sd) {
        if (why) *why = @"未找到存档管理器";
        return NO;
    }
    void *sdCls = [XYZI2 classOfObject:sd];
    const char *mSave = OXAdvMthC(@"save_zecter_list");
    const char *mRead = OXAdvMthC(@"read_zecter_list");
    NSString *listType = OXAdvListType(@"zecters_data");
    if (!sdCls || !mSave || !mSave[0] || !mRead || !mRead[0] || !listType.length) {
        if (why) *why = @"缺少变身器存档方法配置";
        return NO;
    }
    NSString *sw = nil, *rw = nil;
    void *sm = [XYZI2 resolveMethodExact:mSave argc:1 onClassOrParents:sdCls
                              wantStatic:NO retType:@"System.Void" params:@[listType] reason:&sw];
    if (!sm) {
        if (why) *why = [NSString stringWithFormat:@"保存方法签名预检失败（%@）", sw ?: @"?"];
        return NO;
    }
    void *rm = [XYZI2 resolveMethodExact:mRead argc:0 onClassOrParents:sdCls
                              wantStatic:NO retType:listType params:@[] reason:&rw];
    if (!rm) {
        if (why) *why = [NSString stringWithFormat:@"回读方法签名预检失败（%@）", rw ?: @"?"];
        return NO;
    }
    if (outSaveMgr) *outSaveMgr = sd;
    if (outSaveM) *outSaveM = sm;
    if (outReadM) *outReadM = rm;
    return YES;
}

static NSDictionary *XYZAdvZecterSnapshotOne(void *zec, int32_t listIndex,
                                             NSDictionary<NSNumber *, NSDictionary *> *attrCfg) {
    if (!zec) return nil;
    int32_t zid = 0, qual = 0, ztype = 0, upId = 0, totalExp = 0;
    int64_t uid = 0;
    float inc = 0;
    [XYZI2 readIntMember:zec names:@[@"ID"] value:&zid used:NULL];
    [XYZI2 readInt64Member:zec names:@[@"UniqueId"] value:&uid used:NULL];
    [XYZI2 readIntMember:zec names:@[@"Quality"] value:&qual used:NULL];
    [XYZI2 readIntMember:zec names:@[@"Type"] value:&ztype used:NULL];
    NSString *upFld = OXAdvFld(@"up_id");
    NSString *expFld = OXAdvFld(@"total_exp");
    NSString *incFld = OXAdvFld(@"increase");
    if (upFld.length) [XYZI2 readIntMember:zec names:@[upFld] value:&upId used:NULL];
    if (expFld.length) [XYZI2 readIntMember:zec names:@[expFld] value:&totalExp used:NULL];
    if (incFld.length) [XYZI2 readFloatMember:zec names:@[incFld] value:&inc used:NULL];

    NSString *name = XYZAdvZecterCallLString(zec, @"get_l_name");
    if (!name.length) {
        NSString *raw = nil;
        if ([XYZI2 readStringMember:zec names:@[@"Icon", @"Name"] value:&raw used:NULL] && raw.length) name = raw;
    }
    if (!name.length) name = [NSString stringWithFormat:@"变身器 #%d", zid];

    void *attrList = [XYZI2 getObjectMember:zec names:@[@"Attribute"] used:NULL];
    int32_t aCnt = attrList ? [XYZI2 listCount:attrList] : 0;
    NSMutableArray<NSDictionary *> *slots = [NSMutableArray array];
    NSDictionary *passiveInfo = nil;

    for (int32_t i = 0; i < aCnt && i < 16; i++) {
        void *a = [XYZI2 listItem:attrList index:i];
        if (!a) continue;
        int32_t aid = 0;
        float aval = 0;
        [XYZI2 readIntMember:a names:@[@"ID"] value:&aid used:NULL];
        [XYZI2 readFloatMember:a names:@[@"Value"] value:&aval used:NULL];
        int32_t dispSlot = XYZAdvZecterDisplaySlotForRawIndex(i);
        if (i == 2) {
            int32_t pSkillId = (int32_t)lroundf(aval);
            NSDictionary *si = XYZAdvZecterSkillInfo(pSkillId);
            passiveInfo = @{
                @"rawIndex": @(i),
                @"attrId": @(aid),
                @"skillId": @(pSkillId),
                @"name": si[@"name"] ?: [NSString stringWithFormat:@"被动技能 #%d", pSkillId],
                @"describe": si[@"describe"] ?: @"",
            };
        } else if (dispSlot >= 1) {
            NSDictionary *cfg = attrCfg[@(aid)];
            float minV = cfg ? [cfg[@"min"] floatValue] : (ztype > 0 ? 25.0f : 17.0f);
            float maxV = cfg ? [cfg[@"max"] floatValue] : (ztype > 0 ? 30.0f : 25.0f);
            [slots addObject:@{
                @"rawIndex": @(i),
                @"displaySlot": @(dispSlot),
                @"editable": @(dispSlot >= 2 && dispSlot <= 5),
                @"attrId": @(aid),
                @"name": XYZAdvZecterAttrName(a, aid),
                @"value": @(aval),
                @"min": @(minV),
                @"max": @(maxV),
            }];
        }
    }

    NSString *specFld = OXAdvFld(@"specia_attr");
    void *specList = specFld.length ? [XYZI2 getObjectMember:zec names:@[specFld] used:NULL] : NULL;
    int32_t sCnt = specList ? [XYZI2 listCount:specList] : 0;
    NSDictionary *activeSkill = nil;
    if (sCnt > 0) {
        void *sa = [XYZI2 listItem:specList index:0];
        if (sa) {
            int32_t sid = 0;
            float sval = 0;
            [XYZI2 readIntMember:sa names:@[@"ID"] value:&sid used:NULL];
            [XYZI2 readFloatMember:sa names:@[@"Value"] value:&sval used:NULL];
            NSDictionary *si = XYZAdvZecterSkillInfo(sid);
            activeSkill = @{
                @"id": @(sid),
                @"value": @(sval),
                @"name": si[@"name"] ?: [NSString stringWithFormat:@"主动技能 #%d", sid],
                @"describe": si[@"describe"] ?: @"",
            };
        }
    }

    BOOL canPromote6 = (qual < 6 && upId > 0 && uid > 0);
    return @{
        @"index": @(listIndex),
        @"id": @(zid),
        @"uniqueId": @(uid),
        @"name": name,
        @"quality": @(qual),
        @"type": @(ztype),
        @"isSpecial": @(ztype > 0),
        @"upId": @(upId),
        @"totalExp": @(totalExp),
        @"increase": @(inc),
        @"attrCount": @(aCnt),
        @"speciaCount": @(sCnt),
        @"slots": slots,
        @"passiveSkill": passiveInfo ?: @{},
        @"activeSkill": activeSkill ?: @{},
        @"canPromote6": @(canPromote6),
    };
}

static void *XYZAdvZecterFindUniqueInList(void *list, int64_t uid, int32_t *outIdx, int32_t *outMatches) {
    if (outIdx) *outIdx = -1;
    if (outMatches) *outMatches = 0;
    if (!list || uid <= 0) return NULL;
    int32_t cnt = [XYZI2 listCount:list];
    void *found = NULL;
    int32_t matches = 0;
    int32_t foundIdx = -1;
    for (int32_t i = 0; i < cnt && i < 2048; i++) {
        void *z = [XYZI2 listItem:list index:i];
        if (!z) continue;
        int64_t curUid = 0;
        if ([XYZI2 readInt64Member:z names:@[@"UniqueId"] value:&curUid used:NULL] && curUid == uid) {
            matches++;
            if (!found) { found = z; foundIdx = i; }
        }
    }
    if (outIdx) *outIdx = foundIdx;
    if (outMatches) *outMatches = matches;
    return (matches == 1) ? found : NULL;
}

static NSDictionary *XYZAdvZecterBackupAll(void *list) {
    NSDictionary<NSNumber *, NSDictionary *> *cfg = XYZAdvZecterAttrConfigMap();
    NSMutableArray *items = [NSMutableArray array];
    int32_t cnt = list ? [XYZI2 listCount:list] : 0;
    for (int32_t i = 0; i < cnt && i < 2048; i++) {
        void *z = [XYZI2 listItem:list index:i];
        NSDictionary *snap = XYZAdvZecterSnapshotOne(z, i, cfg);
        if (snap) [items addObject:snap];
    }
    return @{
        @"ts": @((long long)[[NSDate date] timeIntervalSince1970]),
        @"version": kOXVersionString,
        @"count": @(items.count),
        @"zecters": items,
    };
}

+ (BOOL)zecterSaveUnconfirmed {
    return XYZAdvZecterSaveUnconfirmed;
}

+ (NSArray<NSDictionary *> *)loadZecters {
    if (![self ready]) return @[];
    if (![[XYZConfigVault shared] hasAdvancedPayload]) return @[];
    void *zm = XYZAdvZecterManager();
    void *list = XYZAdvZecterListFromManager(zm);
    int32_t cnt = list ? [XYZI2 listCount:list] : 0;
    if (cnt <= 0) return @[];
    NSDictionary<NSNumber *, NSDictionary *> *cfg = XYZAdvZecterAttrConfigMap();
    NSMutableArray<NSDictionary *> *out = [NSMutableArray arrayWithCapacity:(NSUInteger)MIN(cnt, 2048)];
    for (int32_t i = 0; i < cnt && i < 2048; i++) {
        void *z = [XYZI2 listItem:list index:i];
        NSDictionary *row = XYZAdvZecterSnapshotOne(z, i, cfg);
        if (row) [out addObject:row];
    }
    return out;
}

+ (NSArray<NSDictionary *> *)zecterAttributeOptionsForType:(int)zecterType {
    if (![self ready] || ![[XYZConfigVault shared] hasAdvancedPayload]) return @[];
    NSDictionary<NSNumber *, NSDictionary *> *cfg = XYZAdvZecterAttrConfigMap();
    int32_t minId = (zecterType > 0) ? 11 : 1;
    int32_t maxId = (zecterType > 0) ? 19 : 9;
    NSMutableArray<NSDictionary *> *out = [NSMutableArray arrayWithCapacity:9];
    for (int32_t aid = minId; aid <= maxId; aid++) {
        NSDictionary *row = cfg[@(aid)];
        if (row) {
            [out addObject:row];
        } else {
            NSString *lbl = XYZAdvZecterAttrLabels()[[NSString stringWithFormat:@"%d", aid]];
            if (lbl.length > 0) {
                [out addObject:@{
                    @"id": @(aid),
                    @"name": lbl,
                    @"min": @(zecterType > 0 ? 25.0f : 17.0f),
                    @"max": @(zecterType > 0 ? 30.0f : 25.0f),
                }];
            }
        }
    }
    return out;
}

+ (NSArray<NSDictionary *> *)zecterActiveSkillOptions {
    if (![self ready] || ![[XYZConfigVault shared] hasAdvancedPayload]) return @[];
    int32_t base = XYZAdvZecterActiveSkillBase();
    int32_t count = XYZAdvZecterActiveSkillCount();
    NSMutableArray<NSDictionary *> *out = [NSMutableArray arrayWithCapacity:(NSUInteger)count];
    for (int32_t i = 0; i < count; i++) {
        int32_t sid = base + i;
        NSDictionary *info = XYZAdvZecterSkillInfo(sid);
        if (info) [out addObject:info];
    }
    return out;
}

+ (NSDictionary *)batchPromoteZectersTo6Star:(NSArray<NSNumber *> *)uniqueIDs
                                      error:(NSError **)error {
    NSString *gateWhy = nil;
    if (!XYZAdvCheckWriteGate(&gateWhy) || !_ox_inline_adv_ok(0x7A41E901u)) {
        if (error) *error = XYZAdvError(gateWhy ?: OXS_E_AUTH_FAIL());
        return @{ @"ok": @NO, @"promoted": @0, @"skipped": @0 };
    }
    if (XYZAdvZecterSaveUnconfirmed) {
        if (error) *error = XYZAdvUnconfirmedError(XYZAdvZecterLockMessage());
        return @{ @"ok": @NO, @"promoted": @0, @"skipped": @0 };
    }
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时未就绪");
        return @{ @"ok": @NO, @"promoted": @0, @"skipped": @0 };
    }
    if (uniqueIDs.count == 0) {
        if (error) *error = XYZAdvError(@"请至少选择一个变身器");
        return @{ @"ok": @NO, @"promoted": @0, @"skipped": @0 };
    }

    void *zm = XYZAdvZecterManager();
    void *list = XYZAdvZecterListFromManager(zm);
    if (!zm || !list) {
        if (error) *error = XYZAdvError(@"未找到背包变身器列表");
        return @{ @"ok": @NO, @"promoted": @0, @"skipped": @0 };
    }
    void *zmCls = [XYZI2 classOfObject:zm];
    NSString *cWhy = nil;
    void *createSpecM = XYZAdvZecterFindCreateSpecMethod(zmCls, &cWhy);
    if (!createSpecM) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"预检失败：%@", cWhy ?: @"创建方法不可用"]);
        return @{ @"ok": @NO, @"promoted": @0, @"skipped": @0 };
    }

    void *saveMgr = NULL, *saveM = NULL, *readM = NULL;
    NSString *sWhy = nil;
    if (!XYZAdvZecterPrecheckSave(&saveMgr, &saveM, &readM, &sWhy)) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"存档预检失败：%@", sWhy ?: @"?"]);
        return @{ @"ok": @NO, @"promoted": @0, @"skipped": @0 };
    }

    // Deduplicate and pre-validate every target BEFORE touching memory.
    NSMutableOrderedSet<NSNumber *> *dedup = [NSMutableOrderedSet orderedSet];
    for (NSNumber *n in uniqueIDs) {
        int64_t u = n.longLongValue;
        if (u > 0) [dedup addObject:@(u)];
    }
    if (dedup.count == 0) {
        if (error) *error = XYZAdvError(@"所选变身器均无有效唯一编号；请先点右上角【保存存档】后刷新");
        return @{ @"ok": @NO, @"promoted": @0, @"skipped": @0 };
    }

    NSDictionary<NSNumber *, NSDictionary *> *attrCfg = XYZAdvZecterAttrConfigMap();
    NSString *upFld = OXAdvFld(@"up_id");
    NSString *expFld = OXAdvFld(@"total_exp");
    NSString *incFld = OXAdvFld(@"increase");
    NSString *specFld = OXAdvFld(@"specia_attr");
    if (!upFld.length || !expFld.length || !incFld.length || !specFld.length) {
        if (error) *error = XYZAdvError(@"配置元数据不完整，请刷新授权后重试");
        return @{ @"ok": @NO, @"promoted": @0, @"skipped": @0 };
    }

    int32_t skillAttrId = XYZAdvZecterSkillAttrID();
    int32_t passiveOff = XYZAdvZecterPassiveUpgradeOffset();
    int32_t actBase = XYZAdvZecterActiveSkillBase();
    int32_t actCount = XYZAdvZecterActiveSkillCount();
    NSArray<NSNumber *> *passivePool = XYZAdvZecterPassiveSkillIDs();

    NSMutableArray<NSDictionary *> *plan = [NSMutableArray array];
    NSInteger skippedAlready6 = 0;

    for (NSNumber *uidNum in dedup) {
        int64_t uid = uidNum.longLongValue;
        int32_t idx = -1, matches = 0;
        void *oldZec = XYZAdvZecterFindUniqueInList(list, uid, &idx, &matches);
        if (matches == 0) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"未在背包找到变身器 UID=%lld（请刷新列表）", (long long)uid]);
            return @{ @"ok": @NO, @"promoted": @0, @"skipped": @0 };
        }
        if (matches > 1 || !oldZec) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"背包存在重复 UID=%lld，已中止以防误改", (long long)uid]);
            return @{ @"ok": @NO, @"promoted": @0, @"skipped": @0 };
        }
        int32_t qual = 0, upId = 0, ztype = 0, oldId = 0;
        [XYZI2 readIntMember:oldZec names:@[@"Quality"] value:&qual used:NULL];
        [XYZI2 readIntMember:oldZec names:@[@"ID"] value:&oldId used:NULL];
        [XYZI2 readIntMember:oldZec names:@[@"Type"] value:&ztype used:NULL];
        [XYZI2 readIntMember:oldZec names:@[upFld] value:&upId used:NULL];
        if (qual >= 6) {
            skippedAlready6++;
            continue;
        }
        if (upId <= 0 || !XYZAdvZecterTemplateExists(upId)) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"变身器 #%d 缺少 6 星突破模板（UpId=%d），已中止", oldId, upId]);
            return @{ @"ok": @NO, @"promoted": @0, @"skipped": @0 };
        }
        [plan addObject:@{
            @"uid": @(uid),
            @"index": @(idx),
            @"oldPtr": [NSValue valueWithPointer:oldZec],
            @"upId": @(upId),
            @"type": @(ztype),
        }];
    }

    if (plan.count == 0) {
        return @{
            @"ok": @YES,
            @"promoted": @0,
            @"skipped": @(skippedAlready6),
            @"message": [NSString stringWithFormat:@"所选 %ld 个变身器均已为 6 星，无需升级", (long)skippedAlready6],
        };
    }

    // Write pre-mutation backup.
    XYZAdvWriteBackup(@"zecter-promote6-v1", XYZAdvZecterBackupAll(list));

    // Re-check write gate right before mutating.
    NSString *g2 = nil;
    if (!XYZAdvCheckWriteGate(&g2)) {
        if (error) *error = XYZAdvError(g2 ?: OXS_E_AUTH_FAIL());
        return @{ @"ok": @NO, @"promoted": @0, @"skipped": @0 };
    }

    NSMutableArray<NSDictionary *> *applied = [NSMutableArray array];
    NSMutableDictionary<NSNumber *, NSDictionary *> *expectedVerify = [NSMutableDictionary dictionary];
    NSString *failMsg = nil;

    for (NSUInteger pi = 0; pi < plan.count; pi++) {
        NSDictionary *item = plan[pi];
        int64_t uid = [item[@"uid"] longLongValue];
        int32_t idx = [item[@"index"] intValue];
        void *oldZec = [item[@"oldPtr"] pointerValue];
        int32_t upId = [item[@"upId"] intValue];

        // 1. Construct official 6-star target template (quality=1 gives Attribute[0] = getInitialAttribute(newZec)).
        int32_t aId = upId, aQual = 1;
        uint8_t aCountFlag = 0;
        void *cArgs[4] = { &aId, &aQual, &aCountFlag, NULL };
        void *exc = NULL;
        NSString *invWhy = nil;
        void *newZec = [XYZI2 invokeMethodInfo:createSpecM on:zm params:cArgs exception:&exc reason:&invWhy];
        if (exc || invWhy || !newZec) {
            failMsg = [NSString stringWithFormat:@"创建 6 星模板 #%d 失败：%@",
                       upId, invWhy ?: (exc ? [XYZI2 formatIl2CppException:exc maxLength:120] : @"返回空")];
            break;
        }

        int32_t newType = 0;
        float newInc = 0;
        [XYZI2 readIntMember:newZec names:@[@"Type"] value:&newType used:NULL];
        [XYZI2 readFloatMember:newZec names:@[incFld] value:&newInc used:NULL];
        int32_t poolMin = (newType > 0) ? 11 : 1;
        int32_t poolMax = (newType > 0) ? 19 : 9;
        float defaultMaxVal = (newType > 0) ? 30.0f : 25.0f;

        void *newAttrs = [XYZI2 getObjectMember:newZec names:@[@"Attribute"] used:NULL];
        void *newSpec = [XYZI2 getObjectMember:newZec names:@[specFld] used:NULL];
        void *oldAttrs = [XYZI2 getObjectMember:oldZec names:@[@"Attribute"] used:NULL];
        if (!newAttrs || [XYZI2 listCount:newAttrs] < 1 || !newSpec) {
            failMsg = [NSString stringWithFormat:@"6 星模板 #%d 词条容器异常", upId];
            break;
        }

        // 2. Attribute[0]: base initial value + 4 * Increase (exact match with SaveDatas.ReadZecter for Quality=6).
        void *a0 = [XYZI2 listItem:newAttrs index:0];
        float a0Base = 0;
        if (!a0 || ![XYZI2 readFloatMember:a0 names:@[@"Value"] value:&a0Base used:NULL]) {
            failMsg = @"无法读取主属性初始值";
            break;
        }
        NSString *wWhy = nil;
        if (![XYZI2 writeSingleFieldExact:a0 name:@"Value" value:(a0Base + 4.0f * newInc) reason:&wWhy]) {
            failMsg = [NSString stringWithFormat:@"写入主属性失败：%@", wWhy ?: @"?"];
            break;
        }

        // 3. Build Attribute[1..5] (5 new non-shared ZecterAttribute instances).
        int32_t oldACnt = oldAttrs ? [XYZI2 listCount:oldAttrs] : 0;
        BOOL attrBuildOK = YES;
        int32_t expectedPassiveVal = 0;
        for (int32_t slot = 1; slot <= 5; slot++) {
            if (slot == 2) {
                // Passive skill slot (ID = 10, Value = oldSkill + 10000).
                int32_t pVal = 0;
                if (oldACnt > 2) {
                    void *oa2 = [XYZI2 listItem:oldAttrs index:2];
                    float fv = 0;
                    if (oa2 && [XYZI2 readFloatMember:oa2 names:@[@"Value"] value:&fv used:NULL]) {
                        pVal = (int32_t)lroundf(fv);
                    }
                }
                if (pVal <= 0) {
                    if (passivePool.count > 0) {
                        pVal = [passivePool[arc4random_uniform((uint32_t)passivePool.count)] intValue];
                    } else {
                        pVal = 178 + (int32_t)arc4random_uniform(13);
                    }
                }
                if (pVal < passiveOff) pVal += passiveOff;
                expectedPassiveVal = pVal;

                NSString *caWhy = nil;
                void *na2 = XYZAdvZecterCreateAttrByID(zm, skillAttrId, &caWhy);
                if (!na2) {
                    failMsg = [NSString stringWithFormat:@"构造被动技能槽失败：%@", caWhy ?: @"?"];
                    attrBuildOK = NO; break;
                }
                if (![XYZI2 writeSingleFieldExact:na2 name:@"Value" value:(float)pVal reason:&wWhy]) {
                    failMsg = [NSString stringWithFormat:@"写入被动技能失败：%@", wWhy ?: @"?"];
                    attrBuildOK = NO; break;
                }
                if (![XYZI2 listAdd:newAttrs object:na2]) {
                    failMsg = @"追加被动技能槽失败";
                    attrBuildOK = NO; break;
                }
            } else {
                // Stat slot: keep old slot if valid for this pool, else fill with valid pool attribute at max value.
                int32_t chosenId = 0;
                float chosenVal = defaultMaxVal;
                if (slot < 5 && oldACnt > slot) {
                    void *oa = [XYZI2 listItem:oldAttrs index:slot];
                    int32_t oAid = 0;
                    float oVal = 0;
                    if (oa && [XYZI2 readIntMember:oa names:@[@"ID"] value:&oAid used:NULL] &&
                        oAid >= poolMin && oAid <= poolMax &&
                        [XYZI2 readFloatMember:oa names:@[@"Value"] value:&oVal used:NULL] &&
                        isfinite(oVal) && oVal > 0) {
                        chosenId = oAid;
                        chosenVal = oVal;
                    }
                }
                if (chosenId == 0) {
                    chosenId = poolMin + (int32_t)arc4random_uniform((uint32_t)(poolMax - poolMin + 1));
                    NSDictionary *cfgRow = attrCfg[@(chosenId)];
                    chosenVal = cfgRow ? [cfgRow[@"max"] floatValue] : defaultMaxVal;
                }
                NSString *caWhy = nil;
                void *na = XYZAdvZecterCreateAttrByID(zm, chosenId, &caWhy);
                if (!na) {
                    failMsg = [NSString stringWithFormat:@"构造词条槽 %d 失败：%@", slot, caWhy ?: @"?"];
                    attrBuildOK = NO; break;
                }
                if (![XYZI2 writeSingleFieldExact:na name:@"Value" value:chosenVal reason:&wWhy]) {
                    failMsg = [NSString stringWithFormat:@"写入词条槽 %d 数值失败：%@", slot, wWhy ?: @"?"];
                    attrBuildOK = NO; break;
                }
                if (![XYZI2 listAdd:newAttrs object:na]) {
                    failMsg = [NSString stringWithFormat:@"追加词条槽 %d 失败", slot];
                    attrBuildOK = NO; break;
                }
            }
        }
        if (!attrBuildOK || [XYZI2 listCount:newAttrs] != 6) {
            if (!failMsg) failMsg = @"6 星词条数量校验失败（应为 6 条）";
            break;
        }

        // 4. SpeciaAttribute[0]: random valid active skill 11000..11014 (cloned from ID=10 template).
        void *specCls = [XYZI2 classOfObject:newSpec];
        if ([XYZI2 listCount:newSpec] > 0) {
            void *cExc = NULL; NSString *cW = nil;
            [XYZI2 invokeExactOn:newSpec class:specCls method:"Clear" retType:@"System.Void"
                      paramTypes:@[] params:NULL exception:&cExc reason:&cW];
            if (cExc || cW || [XYZI2 listCount:newSpec] != 0) {
                failMsg = @"清空主动技能列表失败";
                break;
            }
        }
        int32_t actSkillId = actBase + (int32_t)arc4random_uniform((uint32_t)actCount);
        NSString *caWhy = nil;
        void *actAttr = XYZAdvZecterCreateAttrByID(zm, skillAttrId, &caWhy);
        if (!actAttr) {
            failMsg = [NSString stringWithFormat:@"构造主动技能模板失败：%@", caWhy ?: @"?"];
            break;
        }
        if (![XYZI2 writeIntFieldRawExact:actAttr fieldName:@"ID" value:actSkillId kind:NULL reason:&wWhy]) {
            failMsg = [NSString stringWithFormat:@"写入主动技能 ID 失败：%@", wWhy ?: @"?"];
            break;
        }
        if (![XYZI2 listAdd:newSpec object:actAttr] || [XYZI2 listCount:newSpec] != 1) {
            failMsg = @"写入主动技能列表失败";
            break;
        }

        // 5. Copy UniqueId from oldZec, set Quality=6 and TotalExp=0, recalc aggregate stats.
        if (![XYZI2 copyFieldNamed:"UniqueId" from:oldZec to:newZec]) {
            failMsg = @"复制变身器 UniqueId 失败";
            break;
        }
        int64_t checkUid = 0;
        if (![XYZI2 readInt64Member:newZec names:@[@"UniqueId"] value:&checkUid used:NULL] || checkUid != uid) {
            failMsg = @"UniqueId 回读不一致";
            break;
        }
        if (![XYZI2 writeIntFieldRawExact:newZec fieldName:@"Quality" value:6 kind:NULL reason:&wWhy]) {
            failMsg = [NSString stringWithFormat:@"写入星级失败：%@", wWhy ?: @"?"];
            break;
        }
        // CreateZecterSpecified clones DataManager.Zecters where TotalExp is default(ObscuredInt) (key=0, decoded=0).
        // Skip in-place ObscuredInt rewrite when TotalExp already decodes to 0; SaveZecterList persists 0 cleanly.
        int32_t curExp = -1;
        BOOL readExpOK = [XYZI2 readIntMember:newZec names:@[expFld] value:&curExp used:NULL];
        if (!readExpOK || curExp != 0) {
            if (![XYZI2 writeIntFieldRawExact:newZec fieldName:expFld value:0 kind:NULL reason:&wWhy]) {
                failMsg = [NSString stringWithFormat:@"清零经验失败：%@", wWhy ?: @"?"];
                break;
            }
        }
        NSString *rWhy = nil;
        if (!XYZAdvZecterRecalcAggregate(zm, newZec, &rWhy)) {
            failMsg = [NSString stringWithFormat:@"重算变身器汇总属性失败：%@", rWhy ?: @"?"];
            break;
        }

        // 6. Replace in backpack zecterList.
        if (![XYZI2 listSetItem:list index:idx object:newZec]) {
            failMsg = [NSString stringWithFormat:@"替换背包变身器 #%d 失败", idx];
            break;
        }
        [applied addObject:@{ @"index": @(idx), @"oldPtr": [NSValue valueWithPointer:oldZec] }];
        expectedVerify[@(uid)] = @{
            @"id": @(upId),
            @"quality": @6,
            @"passive": @(expectedPassiveVal),
            @"active": @(actSkillId),
        };
    }

    if (failMsg) {
        XYZAdvTrace(@"[zecter-promote6] fail: %@", failMsg);
        // Restore every replaced slot in memory before returning (nothing saved yet).
        for (NSDictionary *ap in applied) {
            [XYZI2 listSetItem:list index:[ap[@"index"] intValue] object:[ap[@"oldPtr"] pointerValue]];
        }
        if (error) *error = XYZAdvError(failMsg);
        return @{ @"ok": @NO, @"promoted": @0, @"skipped": @(skippedAlready6) };
    }

    // 7. Save via SaveDatas.SaveZecterList(list), flush PlayerPrefs, then independent ReadZecterList readback!
    XYZAdvTrace(@"[zecter-promote6] saving count=%lu", (unsigned long)applied.count);
    void *sArgs[1] = { list };
    void *sExc = NULL; NSString *sInvWhy = nil;
    [XYZI2 invokeMethodInfo:saveM on:saveMgr params:sArgs exception:&sExc reason:&sInvWhy];
    if (sExc || sInvWhy) {
        // Attempt rollback & lock session.
        for (NSDictionary *ap in applied) {
            [XYZI2 listSetItem:list index:[ap[@"index"] intValue] object:[ap[@"oldPtr"] pointerValue]];
        }
        void *rbExc = NULL; NSString *rbW = nil;
        [XYZI2 invokeMethodInfo:saveM on:saveMgr params:sArgs exception:&rbExc reason:&rbW];
        XYZAdvZecterSaveUnconfirmed = YES;
        if (error) *error = XYZAdvUnconfirmedError([NSString stringWithFormat:@"保存变身器列表异常（%@）；已尝试还原并锁定本会话变身器写入，请重启游戏核对",
                                                    sInvWhy ?: [XYZI2 formatIl2CppException:sExc maxLength:120]]);
        return @{ @"ok": @NO, @"promoted": @0, @"skipped": @(skippedAlready6) };
    }
    XYZAdvFlushLocalPlayerPrefs("zecter-promote6");

    // 8. Independent ReadZecterList() verification.
    void *rExc = NULL; NSString *rInvWhy = nil;
    void *readList = [XYZI2 invokeMethodInfo:readM on:saveMgr params:NULL exception:&rExc reason:&rInvWhy];
    NSString *verifyErr = nil;
    if (rExc || rInvWhy || !readList) {
        verifyErr = [NSString stringWithFormat:@"独立回读失败（%@）", rInvWhy ?: (rExc ? [XYZI2 formatIl2CppException:rExc maxLength:120] : @"返回空")];
    } else {
        for (NSNumber *uidNum in expectedVerify) {
            NSDictionary *exp = expectedVerify[uidNum];
            int32_t rm = 0;
            void *rz = XYZAdvZecterFindUniqueInList(readList, uidNum.longLongValue, NULL, &rm);
            if (!rz || rm != 1) {
                verifyErr = [NSString stringWithFormat:@"回读缺失 UID=%lld", uidNum.longLongValue];
                break;
            }
            int32_t rId = 0, rQual = 0;
            [XYZI2 readIntMember:rz names:@[@"ID"] value:&rId used:NULL];
            [XYZI2 readIntMember:rz names:@[@"Quality"] value:&rQual used:NULL];
            void *rAttrs = [XYZI2 getObjectMember:rz names:@[@"Attribute"] used:NULL];
            void *rSpec = [XYZI2 getObjectMember:rz names:@[specFld] used:NULL];
            int32_t rACnt = rAttrs ? [XYZI2 listCount:rAttrs] : 0;
            int32_t rSCnt = rSpec ? [XYZI2 listCount:rSpec] : 0;
            int32_t rActId = 0;
            if (rSCnt > 0) {
                void *sa0 = [XYZI2 listItem:rSpec index:0];
                if (sa0) [XYZI2 readIntMember:sa0 names:@[@"ID"] value:&rActId used:NULL];
            }
            if (rId != [exp[@"id"] intValue] || rQual != 6 || rACnt != 6 || rSCnt != 1 || rActId != [exp[@"active"] intValue]) {
                verifyErr = [NSString stringWithFormat:@"回读校验不符 UID=%lld (id=%d q=%d a=%d s=%d act=%d)",
                             uidNum.longLongValue, rId, rQual, rACnt, rSCnt, rActId];
                break;
            }
        }
    }

    if (verifyErr) {
        for (NSDictionary *ap in applied) {
            [XYZI2 listSetItem:list index:[ap[@"index"] intValue] object:[ap[@"oldPtr"] pointerValue]];
        }
        void *rbExc = NULL; NSString *rbW = nil;
        [XYZI2 invokeMethodInfo:saveM on:saveMgr params:sArgs exception:&rbExc reason:&rbW];
        XYZAdvFlushLocalPlayerPrefs("zecter-promote6-rb");
        XYZAdvZecterSaveUnconfirmed = YES;
        if (error) *error = XYZAdvUnconfirmedError([NSString stringWithFormat:@"%@；已尝试还原并锁定本会话变身器写入，请重启游戏核对", verifyErr]);
        return @{ @"ok": @NO, @"promoted": @0, @"skipped": @(skippedAlready6) };
    }

    XYZAdvTrace(@"[zecter-promote6] verified ok promoted=%lu skipped=%ld", (unsigned long)applied.count, (long)skippedAlready6);
    return @{
        @"ok": @YES,
        @"promoted": @(applied.count),
        @"skipped": @(skippedAlready6),
        @"message": [NSString stringWithFormat:@"已将 %lu 个变身器升至 6 星%@并完成独立回读核对。请点右上角【保存存档】同步到服务器后再重启。",
                     (unsigned long)applied.count,
                     skippedAlready6 > 0 ? [NSString stringWithFormat:@"（跳过 %ld 个已满 6 星）", (long)skippedAlready6] : @""],
    };
}

+ (BOOL)applyZecterSlotsForUniqueID:(int64_t)uniqueID
                          slotEdits:(NSDictionary<NSNumber *, NSDictionary *> *)slotEdits
                              error:(NSError **)error {
    NSString *gateWhy = nil;
    if (!XYZAdvCheckWriteGate(&gateWhy) || !_ox_inline_adv_ok(0x8B52F012u)) {
        if (error) *error = XYZAdvError(gateWhy ?: OXS_E_AUTH_FAIL());
        return NO;
    }
    if (XYZAdvZecterSaveUnconfirmed) {
        if (error) *error = XYZAdvUnconfirmedError(XYZAdvZecterLockMessage());
        return NO;
    }
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时未就绪");
        return NO;
    }
    if (uniqueID <= 0 || slotEdits.count == 0) {
        if (error) *error = XYZAdvError(@"参数无效：请选择要修改的 2-5 号槽位");
        return NO;
    }

    void *zm = XYZAdvZecterManager();
    void *list = XYZAdvZecterListFromManager(zm);
    if (!zm || !list) {
        if (error) *error = XYZAdvError(@"未找到背包变身器列表");
        return NO;
    }
    int32_t idx = -1, matches = 0;
    void *zec = XYZAdvZecterFindUniqueInList(list, uniqueID, &idx, &matches);
    if (matches == 0) {
        if (error) *error = XYZAdvError(@"未在背包找到该变身器（请先卸下或刷新列表）");
        return NO;
    }
    if (matches > 1 || !zec) {
        if (error) *error = XYZAdvError(@"背包存在重复唯一编号，已拒绝写入");
        return NO;
    }

    int32_t ztype = 0;
    [XYZI2 readIntMember:zec names:@[@"Type"] value:&ztype used:NULL];
    int32_t poolMin = (ztype > 0) ? 11 : 1;
    int32_t poolMax = (ztype > 0) ? 19 : 9;

    void *attrList = [XYZI2 getObjectMember:zec names:@[@"Attribute"] used:NULL];
    int32_t aCnt = attrList ? [XYZI2 listCount:attrList] : 0;
    if (!attrList || aCnt < 2) {
        if (error) *error = XYZAdvError(@"该变身器尚无 2-5 号属性槽位，请先一键升至 6 星");
        return NO;
    }

    void *saveMgr = NULL, *saveM = NULL, *readM = NULL;
    NSString *sWhy = nil;
    if (!XYZAdvZecterPrecheckSave(&saveMgr, &saveM, &readM, &sWhy)) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"存档预检失败：%@", sWhy ?: @"?"]);
        return NO;
    }

    // Validate all requested edits before mutating.
    NSMutableArray<NSDictionary *> *validated = [NSMutableArray array];
    for (NSNumber *slotNum in [[slotEdits allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        int32_t dispSlot = slotNum.intValue;
        int32_t rawIdx = XYZAdvZecterRawIndexForDisplaySlot(dispSlot);
        if (rawIdx < 0) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"仅支持修改 2-5 号属性槽位（收到槽位 %d）", dispSlot]);
            return NO;
        }
        if (rawIdx >= aCnt) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"当前变身器未解锁 %d 号槽位，请先一键升至 6 星", dispSlot]);
            return NO;
        }
        NSDictionary *ed = slotEdits[slotNum];
        if (![ed isKindOfClass:[NSDictionary class]]) {
            if (error) *error = XYZAdvError(@"槽位编辑参数格式无效");
            return NO;
        }
        int32_t aid = [ed[@"attrId"] intValue];
        float val = [ed[@"value"] floatValue];
        if (aid < poolMin || aid > poolMax) {
            if (error) *error = XYZAdvError([NSString stringWithFormat:@"属性 ID %d 不属于当前变身器允许池（%d..%d）", aid, poolMin, poolMax]);
            return NO;
        }
        if (!isfinite(val) || val < 0.0f || val > 10000000.0f) {
            if (error) *error = XYZAdvError(@"属性值无效（需为 0..10000000 的有限数值）");
            return NO;
        }
        void *oldAttr = [XYZI2 listItem:attrList index:rawIdx];
        [validated addObject:@{
            @"dispSlot": @(dispSlot),
            @"rawIdx": @(rawIdx),
            @"attrId": @(aid),
            @"value": @(val),
            @"oldPtr": [NSValue valueWithPointer:oldAttr],
        }];
    }

    XYZAdvWriteBackup(@"zecter-slots-v1", XYZAdvZecterBackupAll(list));

    NSString *g2 = nil;
    if (!XYZAdvCheckWriteGate(&g2)) {
        if (error) *error = XYZAdvError(g2 ?: OXS_E_AUTH_FAIL());
        return NO;
    }

    NSMutableArray<NSDictionary *> *applied = [NSMutableArray array];
    NSString *failMsg = nil;
    for (NSDictionary *v in validated) {
        int32_t rawIdx = [v[@"rawIdx"] intValue];
        int32_t aid = [v[@"attrId"] intValue];
        float val = [v[@"value"] floatValue];
        NSString *caWhy = nil;
        void *na = XYZAdvZecterCreateAttrByID(zm, aid, &caWhy);
        if (!na) {
            failMsg = [NSString stringWithFormat:@"构造词条 #%d 失败：%@", aid, caWhy ?: @"?"];
            break;
        }
        NSString *wWhy = nil;
        if (![XYZI2 writeSingleFieldExact:na name:@"Value" value:val reason:&wWhy]) {
            failMsg = [NSString stringWithFormat:@"写入 %d 号槽数值失败：%@", [v[@"dispSlot"] intValue], wWhy ?: @"?"];
            break;
        }
        if (![XYZI2 listSetItem:attrList index:rawIdx object:na]) {
            failMsg = [NSString stringWithFormat:@"替换 %d 号槽失败", [v[@"dispSlot"] intValue]];
            break;
        }
        [applied addObject:v];
    }

    if (!failMsg) {
        NSString *rWhy = nil;
        if (!XYZAdvZecterRecalcAggregate(zm, zec, &rWhy)) {
            failMsg = [NSString stringWithFormat:@"重算汇总属性失败：%@", rWhy ?: @"?"];
        }
    }

    if (failMsg) {
        XYZAdvTrace(@"[zecter-slots] fail: %@", failMsg);
        for (NSDictionary *ap in applied) {
            [XYZI2 listSetItem:attrList index:[ap[@"rawIdx"] intValue] object:[ap[@"oldPtr"] pointerValue]];
        }
        (void)XYZAdvZecterRecalcAggregate(zm, zec, NULL);
        if (error) *error = XYZAdvError(failMsg);
        return NO;
    }

    // Save + flush + independent ReadZecterList verification.
    XYZAdvTrace(@"[zecter-slots] saving uid=%lld slots=%lu", (long long)uniqueID, (unsigned long)applied.count);
    void *sArgs[1] = { list };
    void *sExc = NULL; NSString *sInvWhy = nil;
    [XYZI2 invokeMethodInfo:saveM on:saveMgr params:sArgs exception:&sExc reason:&sInvWhy];
    if (sExc || sInvWhy) {
        for (NSDictionary *ap in applied) {
            [XYZI2 listSetItem:attrList index:[ap[@"rawIdx"] intValue] object:[ap[@"oldPtr"] pointerValue]];
        }
        (void)XYZAdvZecterRecalcAggregate(zm, zec, NULL);
        void *rbExc = NULL; NSString *rbW = nil;
        [XYZI2 invokeMethodInfo:saveM on:saveMgr params:sArgs exception:&rbExc reason:&rbW];
        XYZAdvZecterSaveUnconfirmed = YES;
        if (error) *error = XYZAdvUnconfirmedError([NSString stringWithFormat:@"保存失败（%@）；已尝试还原并锁定本会话变身器写入，请重启游戏核对",
                                                    sInvWhy ?: [XYZI2 formatIl2CppException:sExc maxLength:120]]);
        return NO;
    }
    XYZAdvFlushLocalPlayerPrefs("zecter-slots");

    void *rExc = NULL; NSString *rInvWhy = nil;
    void *readList = [XYZI2 invokeMethodInfo:readM on:saveMgr params:NULL exception:&rExc reason:&rInvWhy];
    NSString *verifyErr = nil;
    if (rExc || rInvWhy || !readList) {
        verifyErr = [NSString stringWithFormat:@"独立回读失败（%@）", rInvWhy ?: (rExc ? [XYZI2 formatIl2CppException:rExc maxLength:120] : @"返回空")];
    } else {
        int32_t rm = 0;
        void *rz = XYZAdvZecterFindUniqueInList(readList, uniqueID, NULL, &rm);
        void *rAttrs = rz ? [XYZI2 getObjectMember:rz names:@[@"Attribute"] used:NULL] : NULL;
        int32_t rCnt = rAttrs ? [XYZI2 listCount:rAttrs] : 0;
        if (!rz || rm != 1 || !rAttrs) {
            verifyErr = @"回读未找到目标变身器";
        } else {
            for (NSDictionary *v in applied) {
                int32_t rawIdx = [v[@"rawIdx"] intValue];
                int32_t wantId = [v[@"attrId"] intValue];
                float wantVal = [v[@"value"] floatValue];
                if (rawIdx >= rCnt) { verifyErr = @"回读槽位越界"; break; }
                void *ra = [XYZI2 listItem:rAttrs index:rawIdx];
                int32_t gotId = 0; float gotVal = 0;
                if (!ra ||
                    ![XYZI2 readIntMember:ra names:@[@"ID"] value:&gotId used:NULL] ||
                    ![XYZI2 readFloatMember:ra names:@[@"Value"] value:&gotVal used:NULL] ||
                    gotId != wantId || fabsf(gotVal - wantVal) > 0.01f) {
                    verifyErr = [NSString stringWithFormat:@"回读槽位 %d 不一致（期望 %d/%.2f 实际 %d/%.2f）",
                                 [v[@"dispSlot"] intValue], wantId, wantVal, gotId, gotVal];
                    break;
                }
            }
        }
    }

    if (verifyErr) {
        for (NSDictionary *ap in applied) {
            [XYZI2 listSetItem:attrList index:[ap[@"rawIdx"] intValue] object:[ap[@"oldPtr"] pointerValue]];
        }
        (void)XYZAdvZecterRecalcAggregate(zm, zec, NULL);
        void *rbExc = NULL; NSString *rbW = nil;
        [XYZI2 invokeMethodInfo:saveM on:saveMgr params:sArgs exception:&rbExc reason:&rbW];
        XYZAdvFlushLocalPlayerPrefs("zecter-slots-rb");
        XYZAdvZecterSaveUnconfirmed = YES;
        if (error) *error = XYZAdvUnconfirmedError([NSString stringWithFormat:@"%@；已尝试还原并锁定本会话变身器写入，请重启游戏核对", verifyErr]);
        return NO;
    }

    XYZAdvTrace(@"[zecter-slots] verified ok uid=%lld count=%lu", (long long)uniqueID, (unsigned long)applied.count);
    return YES;
}

+ (BOOL)setZecterActiveSkillForUniqueID:(int64_t)uniqueID
                                skillID:(int)skillID
                                  error:(NSError **)error {
    NSString *gateWhy = nil;
    if (!XYZAdvCheckWriteGate(&gateWhy) || !_ox_inline_adv_ok(0x9C63A123u)) {
        if (error) *error = XYZAdvError(gateWhy ?: OXS_E_AUTH_FAIL());
        return NO;
    }
    if (XYZAdvZecterSaveUnconfirmed) {
        if (error) *error = XYZAdvUnconfirmedError(XYZAdvZecterLockMessage());
        return NO;
    }
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时未就绪");
        return NO;
    }

    int32_t actBase = XYZAdvZecterActiveSkillBase();
    int32_t actCount = XYZAdvZecterActiveSkillCount();
    if (uniqueID <= 0 || skillID < actBase || skillID >= actBase + actCount) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"主动技能 ID 无效（允许范围 %d..%d）", actBase, actBase + actCount - 1]);
        return NO;
    }
    if (!XYZAdvZecterSkillInfo(skillID)) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"当前游戏配置中不存在主动技能 #%d", skillID]);
        return NO;
    }

    void *zm = XYZAdvZecterManager();
    void *list = XYZAdvZecterListFromManager(zm);
    if (!zm || !list) {
        if (error) *error = XYZAdvError(@"未找到背包变身器列表");
        return NO;
    }
    int32_t idx = -1, matches = 0;
    void *zec = XYZAdvZecterFindUniqueInList(list, uniqueID, &idx, &matches);
    if (matches == 0) {
        if (error) *error = XYZAdvError(@"未在背包找到该变身器（请先卸下或刷新列表）");
        return NO;
    }
    if (matches > 1 || !zec) {
        if (error) *error = XYZAdvError(@"背包存在重复唯一编号，已拒绝写入");
        return NO;
    }

    int32_t qual = 0;
    [XYZI2 readIntMember:zec names:@[@"Quality"] value:&qual used:NULL];
    if (qual < 6) {
        if (error) *error = XYZAdvError(@"仅 6 星变身器拥有主动技能，请先一键升至 6 星");
        return NO;
    }

    NSString *specFld = OXAdvFld(@"specia_attr");
    void *specList = specFld.length ? [XYZI2 getObjectMember:zec names:@[specFld] used:NULL] : NULL;
    if (!specList) {
        if (error) *error = XYZAdvError(@"变身器缺少主动技能容器");
        return NO;
    }

    void *saveMgr = NULL, *saveM = NULL, *readM = NULL;
    NSString *sWhy = nil;
    if (!XYZAdvZecterPrecheckSave(&saveMgr, &saveM, &readM, &sWhy)) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"存档预检失败：%@", sWhy ?: @"?"]);
        return NO;
    }

    XYZAdvWriteBackup(@"zecter-active-v1", XYZAdvZecterBackupAll(list));

    NSString *g2 = nil;
    if (!XYZAdvCheckWriteGate(&g2)) {
        if (error) *error = XYZAdvError(g2 ?: OXS_E_AUTH_FAIL());
        return NO;
    }

    int32_t skillAttrId = XYZAdvZecterSkillAttrID();
    NSString *caWhy = nil;
    void *newSpec = XYZAdvZecterCreateAttrByID(zm, skillAttrId, &caWhy);
    if (!newSpec) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"构造主动技能模板失败：%@", caWhy ?: @"?"]);
        return NO;
    }
    NSString *wWhy = nil;
    if (![XYZI2 writeIntFieldRawExact:newSpec fieldName:@"ID" value:skillID kind:NULL reason:&wWhy]) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"写入主动技能 ID 失败：%@", wWhy ?: @"?"]);
        return NO;
    }

    int32_t oldCnt = [XYZI2 listCount:specList];
    void *oldSpec0 = (oldCnt > 0) ? [XYZI2 listItem:specList index:0] : NULL;
    BOOL mutated = NO;
    if (oldCnt > 0) {
        mutated = [XYZI2 listSetItem:specList index:0 object:newSpec];
    } else {
        mutated = [XYZI2 listAdd:specList object:newSpec];
    }
    if (!mutated) {
        if (error) *error = XYZAdvError(@"写入主动技能列表失败");
        return NO;
    }

    XYZAdvTrace(@"[zecter-active] saving uid=%lld skill=%d", (long long)uniqueID, skillID);
    void *sArgs[1] = { list };
    void *sExc = NULL; NSString *sInvWhy = nil;
    [XYZI2 invokeMethodInfo:saveM on:saveMgr params:sArgs exception:&sExc reason:&sInvWhy];
    if (sExc || sInvWhy) {
        if (oldCnt > 0 && oldSpec0) {
            [XYZI2 listSetItem:specList index:0 object:oldSpec0];
        } else {
            void *specCls = [XYZI2 classOfObject:specList];
            [XYZI2 invokeExactOn:specList class:specCls method:"Clear" retType:@"System.Void"
                      paramTypes:@[] params:NULL exception:NULL reason:NULL];
        }
        void *rbExc = NULL; NSString *rbW = nil;
        [XYZI2 invokeMethodInfo:saveM on:saveMgr params:sArgs exception:&rbExc reason:&rbW];
        XYZAdvZecterSaveUnconfirmed = YES;
        if (error) *error = XYZAdvUnconfirmedError([NSString stringWithFormat:@"保存失败（%@）；已尝试还原并锁定本会话变身器写入，请重启游戏核对",
                                                    sInvWhy ?: [XYZI2 formatIl2CppException:sExc maxLength:120]]);
        return NO;
    }
    XYZAdvFlushLocalPlayerPrefs("zecter-active");

    void *rExc = NULL; NSString *rInvWhy = nil;
    void *readList = [XYZI2 invokeMethodInfo:readM on:saveMgr params:NULL exception:&rExc reason:&rInvWhy];
    NSString *verifyErr = nil;
    if (rExc || rInvWhy || !readList) {
        verifyErr = [NSString stringWithFormat:@"独立回读失败（%@）", rInvWhy ?: (rExc ? [XYZI2 formatIl2CppException:rExc maxLength:120] : @"返回空")];
    } else {
        int32_t rm = 0;
        void *rz = XYZAdvZecterFindUniqueInList(readList, uniqueID, NULL, &rm);
        void *rSpec = rz ? [XYZI2 getObjectMember:rz names:@[specFld] used:NULL] : NULL;
        int32_t rCnt = rSpec ? [XYZI2 listCount:rSpec] : 0;
        int32_t gotId = 0;
        if (rCnt > 0) {
            void *ra0 = [XYZI2 listItem:rSpec index:0];
            if (ra0) [XYZI2 readIntMember:ra0 names:@[@"ID"] value:&gotId used:NULL];
        }
        if (!rz || rm != 1 || rCnt <= 0 || gotId != skillID) {
            verifyErr = [NSString stringWithFormat:@"回读主动技能不一致（期望 %d 实际 %d）", skillID, gotId];
        }
    }

    if (verifyErr) {
        if (oldCnt > 0 && oldSpec0) {
            [XYZI2 listSetItem:specList index:0 object:oldSpec0];
        } else {
            void *specCls = [XYZI2 classOfObject:specList];
            [XYZI2 invokeExactOn:specList class:specCls method:"Clear" retType:@"System.Void"
                      paramTypes:@[] params:NULL exception:NULL reason:NULL];
        }
        void *rbExc = NULL; NSString *rbW = nil;
        [XYZI2 invokeMethodInfo:saveM on:saveMgr params:sArgs exception:&rbExc reason:&rbW];
        XYZAdvFlushLocalPlayerPrefs("zecter-active-rb");
        XYZAdvZecterSaveUnconfirmed = YES;
        if (error) *error = XYZAdvUnconfirmedError([NSString stringWithFormat:@"%@；已尝试还原并锁定本会话变身器写入，请重启游戏核对", verifyErr]);
        return NO;
    }

    XYZAdvTrace(@"[zecter-active] verified ok uid=%lld skill=%d", (long long)uniqueID, skillID);
    return YES;
}

+ (NSString *)zecterDiagnostics {
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"===== 变身器诊断 %@ (只读) =====\n", kOXVersionString];
    if (![self ready]) { [out appendString:@"IL2CPP 未就绪\n"]; return out; }
    if (![[XYZConfigVault shared] hasAdvancedPayload]) {
        [out appendString:@"高级配置未加载（请检查授权与网络）\n"];
        return out;
    }
    @try {
        void *zm = XYZAdvZecterManager();
        void *list = XYZAdvZecterListFromManager(zm);
        int32_t cnt = list ? [XYZI2 listCount:list] : -1;
        [out appendFormat:@"mgr=%p list=%p count=%d locked=%d\n", zm, list, cnt, XYZAdvZecterSaveUnconfirmed ? 1 : 0];
        NSString *cWhy = nil, *sWhy = nil;
        void *cm = zm ? XYZAdvZecterFindCreateSpecMethod([XYZI2 classOfObject:zm], &cWhy) : NULL;
        BOOL saveOK = XYZAdvZecterPrecheckSave(NULL, NULL, NULL, &sWhy);
        [out appendFormat:@"createSpec=%s (%@) savePrecheck=%s (%@)\n",
         cm ? "OK" : "FAIL", cWhy ?: @"ok", saveOK ? "OK" : "FAIL", sWhy ?: @"ok"];
        NSDictionary *cfg = XYZAdvZecterAttrConfigMap();
        NSArray *skills = [self zecterActiveSkillOptions];
        [out appendFormat:@"attrCfg=%lu activeSkills=%lu\n", (unsigned long)cfg.count, (unsigned long)skills.count];
        NSArray<NSDictionary *> *rows = [self loadZecters];
        NSUInteger show = MIN(rows.count, (NSUInteger)5);
        for (NSUInteger i = 0; i < show; i++) {
            NSDictionary *r = rows[i];
            NSDictionary *act = r[@"activeSkill"];
            [out appendFormat:@"  [%lu] %@ id=%@ uid=%@ %@星 type=%@ upId=%@ attrCnt=%@ active=%@\n",
             (unsigned long)i, r[@"name"], r[@"id"], r[@"uniqueId"], r[@"quality"],
             r[@"type"], r[@"upId"], r[@"attrCount"], act[@"name"] ?: @"-"];
        }
    } @catch (NSException *ex) {
        [out appendFormat:@"zecterDiagnostics exception: %@\n", ex.name ?: @"?"];
    }
    return out;
}

#pragma mark - Trace log

+ (NSString *)traceLog {
    NSString *path = XYZTraceFilePath();
    NSString *text = [NSString stringWithContentsOfFile:path
                                               encoding:NSUTF8StringEncoding
                                                  error:NULL];
    if (text.length == 0) {
        return [NSString stringWithFormat:
            @"暂无操作日志。\n先做一次修改（会卡死也没关系），再回来看这里。\n路径：%@\n",
            path];
    }
    return text;
}

+ (void)clearTraceLog {
    [[NSFileManager defaultManager] removeItemAtPath:XYZTraceFilePath() error:NULL];
}

@end
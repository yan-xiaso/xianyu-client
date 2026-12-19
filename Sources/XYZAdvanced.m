#import "XYZAdvanced.h"
#import "XYZI2.h"
#import "XYZItemTable.h"
#import "XYZVersion.h"
#import "XYZRequestFilter.h"
#import <dlfcn.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>
#import <stdarg.h>
#import <string.h>

static NSString *const kXYZAdvErrorDomain = @"XYZAdvancedError";

static NSError *XYZAdvError(NSString *msg) {
    return [NSError errorWithDomain:kXYZAdvErrorDomain
                               code:1
                           userInfo:@{NSLocalizedDescriptionKey: msg}];
}

static BOOL XYZAdvWriteBackup(NSString *key, id obj);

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


// Candidate property/field names, ordered by likelihood.
static NSArray<NSString *> *XYZAdvIDNames(void) {
    return @[@"RoleID", @"<RoleID>k__BackingField", @"_roleID", @"roleID", @"RoleId",
             @"ID", @"<ID>k__BackingField", @"Id", @"id"];
}
static NSArray<NSString *> *XYZAdvLevelNames(void) {
    return @[@"Level", @"<Level>k__BackingField", @"_level", @"m_Level", @"level",
             @"Lv", @"lv", @"CurLevel"];
}
static NSArray<NSString *> *XYZAdvStarNames(void) {
    return @[@"Quality", @"<Quality>k__BackingField", @"_quality", @"m_Quality", @"quality",
             @"RoleQuality", @"<RoleQuality>k__BackingField", @"Star", @"<Star>k__BackingField",
             @"StarLevel", @"star"];
}
static NSArray<NSString *> *XYZAdvNameNames(void) {
    // LRoleName is the localized display name; RoleName is often empty.
    return @[@"LRoleName", @"RoleName", @"<RoleName>k__BackingField", @"_roleName", @"Name", @"name"];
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
@end

@implementation XYZAdvanced

+ (BOOL)ready {
    return [XYZI2 ready];
}

#pragma mark - Role lookup

+ (void *)roleManager {
    // RoleDataManager is a plain class with no singleton; the game exposes it
    // through the global holder's get_RoleDatas property.
    return [XYZI2 managerFromHolder:@[@"get_RoleDataMgr", @"get_RoleMgr", @"get_RoleDatas"]
                   managerClassName:"RoleDataManager"];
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
    void *klass = [XYZI2 classNamed:"RoleDataManager"];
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
    void *saveMgr = [XYZI2 managerFromHolder:@[@"get_SaveDataMgr"] managerClassName:"SaveDatas"];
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

    void *rsdClass = [XYZI2 classNamed:"RoleSaveData"];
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
    void *saveMgr = [XYZI2 managerFromHolder:@[@"get_SaveDataMgr"]
                            managerClassName:"SaveDatas"];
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
                void *sdm = [XYZI2 classNamed:"SaveDataManager"];
                if (sdm && [XYZI2 hasMethod:sdm name:"SaveAll" argc:0]) {
                    void *e2 = NULL;
                    XYZAdvTrace(@"call SaveDataManager.SaveAll()");
                    [XYZI2 invokeOn:NULL class:sdm method:"SaveAll" argc:0 params:NULL exception:&e2];
                    XYZAdvTrace(@"SaveDataManager.SaveAll -> exc=%p", e2);
                }
                if (debug) *debug = @"SaveRoleInCache + SaveAll";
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
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    void *klass = [XYZI2 classNamed:"RoleDataManager"];
    void *manager = [self roleManager];
    if (!klass || !manager) {
        if (error) *error = XYZAdvError(@"找不到 RoleDataManager，请先进入游戏主界面");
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
    void *klass = [XYZI2 classNamed:"RoleDataManager"];
    void *manager = [self roleManager];
    if (!klass || !manager) {
        if (error) *error = XYZAdvError(@"找不到 RoleDataManager，请先进入游戏主界面");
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
    return [XYZI2 managerFromHolder:@[@"get_PlayerDataMgr", @"get_PlayerMgr", @"get_PlayDatas"]
                   managerClassName:"PlayerDataManager"];
}

+ (void *)playerDataFromManager:(void *)manager {
    if (!manager) return NULL;
    NSString *cn = [XYZI2 classNameOf:manager];
    if ([cn isEqualToString:@"PlayerData"]) return manager;
    void *player = [XYZI2 getObjectMember:manager
                                    names:@[@"Player", @"player", @"PlayerData", @"PlayDatas"]
                                     used:NULL];
    if (player) return player;
    return [cn containsString:@"PlayerDataManager"] ? NULL : manager;
}

+ (BOOL)renamePlayer:(NSString *)name error:(NSError **)error {
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    if (name.length == 0 || name.length > 64) {
        if (error) *error = XYZAdvError(@"名字长度必须为 1..64");
        return NO;
    }
    void *klass = [XYZI2 classNamed:"PlayerDataManager"];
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
                if (!exc) { if (error) *error = nil; return YES; }
            }
            if ([XYZI2 hasMethod:playerClass name:namedSavers[i] argc:1]) {
                void *exc = NULL;
                [XYZI2 invokeOn:playerData class:playerClass method:namedSavers[i] argc:1 params:params exception:&exc];
                if (!exc) { if (error) *error = nil; return YES; }
            }
        }
    }

    if ([XYZI2 hasMethod:managerClass name:"SavePlayerData" argc:0]) {
        void *exc = NULL;
        [XYZI2 invokeOn:manager class:managerClass method:"SavePlayerData" argc:0 params:NULL exception:&exc];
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

#pragma mark - Treasury / badge / VIP

+ (BOOL)maxTreasuryWithError:(NSError **)error {
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    void *manager = [XYZI2 managerFromHolder:@[@"get_PlanesMgr", @"get_PlaneDataMgr", @"get_PlaneMgr"]
                            managerClassName:"PlaneDataManager"];
    if (!manager) {
        if (error) *error = XYZAdvError(@"找不到 PlaneDataManager，请先进入游戏主界面");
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
    void *manager = [XYZI2 managerFromHolder:@[@"get_BadgeDataMgr", @"get_BadgeMgr"]
                            managerClassName:"BadgeDataManager"];
    if (!manager) {
        if (error) *error = XYZAdvError(@"找不到 BadgeDataManager，请先进入游戏主界面");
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
        if (error) *error = XYZAdvError(@"BadgeDataManager 缺少 powerPos/speedPos/magicPos，拒绝写入");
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
        if (error) *error = XYZAdvError(@"BadgeDataManager 上没有 SaveData()，未写入");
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
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    void *manager = [XYZI2 managerFromHolder:@[@"get_EquipmentMgr", @"get_EquipmentMgr2"]
                            managerClassName:"EquipmentDataManager"];
    if (!manager) {
        if (error) *error = XYZAdvError(@"找不到 EquipmentDataManager，请先进入游戏主界面");
        return NO;
    }
    void *managerClass = XYZAdvObjectClass(manager);
    BOOL hasOneKey = [XYZI2 hasMethod:managerClass name:"EquipmentLevelUpOneKey" argc:1];

    // The reference calls the one-key entry with a hero; fall back to a plain
    // zero-argument form when this build only exposes the parameterless one.
    void *rklass = [XYZI2 classNamed:"RoleDataManager"];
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
            [XYZI2 invokeAdaptiveOn:manager class:managerClass method:"EquipmentLevelUpOneKey"
                        objArgument:hero intArgument:0 exception:&exc];
            if (!exc) called++;
        }
    } else if ([XYZI2 hasMethod:managerClass name:"EquipmentLevelUpOneKey" argc:1]) {
        void *exc = NULL;
        [XYZI2 invokeAdaptiveOn:manager class:managerClass method:"EquipmentLevelUpOneKey"
                    objArgument:NULL intArgument:0 exception:&exc];
        if (!exc) called = 1;
    }
    XYZTrace(@"equipment one-key method=%d roles=%d called=%d", hasOneKey, count, called);

    if (called == 0) {
        if (error) *error = XYZAdvError(@"本版本没有可用的装备一键升级接口");
        return NO;
    }

    if ([XYZI2 hasMethod:managerClass name:"SaveAllEquipmentAndRoles" argc:0]) {
        void *exc = NULL;
        [XYZI2 invokeOn:manager class:managerClass method:"SaveAllEquipmentAndRoles"
                    argc:0 params:NULL exception:&exc];
        XYZTrace(@"equipment save exc=%p", exc);
    } else {
        void *exc = NULL;
        [XYZI2 invokeOn:manager class:managerClass method:"SaveAllEquipment"
                    argc:0 params:NULL exception:&exc];
    }
    if (error) *error = nil;
    return YES;
}

#pragma mark - Battle

// Direct win, following the reference mod's chain: only a single-player
// tollgate battle that is actually running (GameRun == 3) with GameType.Normal
// (3) may be settled, Rogue (19) is refused, and the level number must be
// readable. Everything is read first; GameWin is called at most once.
+ (BOOL)directWinWithError:(NSError **)error {
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    void *klass = [XYZI2 classNamed:"GameManager"];
    if (!klass) {
        if (error) *error = XYZAdvError(@"找不到 GameManager（请先进入游戏）");
        return NO;
    }
    void *gm = [XYZI2 instanceOfClass:klass];
    if (!gm) {
        if (error) *error = XYZAdvError(@"找不到 GameManager 实例");
        return NO;
    }

    int32_t run = -1, type = -1, mode = -1, level = -1;
    BOOL haveRun = [XYZI2 readIntMember:gm names:@[@"gamestate", @"GameState", @"gameState"] value:&run used:NULL];
    BOOL haveType = [XYZI2 readIntMember:gm names:@[@"gameType", @"GameType"] value:&type used:NULL];
    BOOL haveMode = [XYZI2 readIntMember:gm names:@[@"tollgateMode", @"TollgateMode", @"mode"] value:&mode used:NULL];
    BOOL haveLevel = [XYZI2 readIntMember:gm names:@[@"CurrentLevel", @"levelId"] value:&level used:NULL];
    XYZTrace(@"direct-win run=%d(%d) type=%d(%d) mode=%d(%d) level=%d(%d)",
             run, haveRun, type, haveType, mode, haveMode, level, haveLevel);

    if (!haveRun) {
        if (error) *error = XYZAdvError(@"读不到战斗状态（GameManager 结构不符）");
        return NO;
    }
    // 3 == GameRun per the reference mod.
    if (run != 3) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"当前不在战斗中（GameRun=%d）", run]);
        return NO;
    }
    if (!haveType) {
        if (error) *error = XYZAdvError(@"读不到战斗类型");
        return NO;
    }
    // 3 == GameType.Normal; 19 == Rogue is explicitly refused.
    if (type == 19) {
        if (error) *error = XYZAdvError(@"Rogue 战斗不支持直接胜利");
        return NO;
    }
    if (type != 3) {
        if (error) *error = XYZAdvError([NSString stringWithFormat:@"只支持普通主线战斗（GameType=%d）", type]);
        return NO;
    }
    if (!haveLevel) {
        if (error) *error = XYZAdvError(@"读不到当前关卡号");
        return NO;
    }

    // Online battles are refused: the reference checks the player list first.
    void *net = [XYZI2 getObjectMember:gm names:@[@"netInfos", @"netPlayers"] used:NULL];
    if (net) {
        NSString *cn = [XYZI2 classNameOf:net];
        int32_t n = -1;
        if ([cn containsString:@"List"]) n = [XYZI2 listCount:net];
        else if ([cn hasSuffix:@"[]"]) n = [XYZI2 arrayLength:net];
        XYZTrace(@"direct-win net=%@ count=%d", cn, n);
        if (n > 0) {
            if (error) *error = XYZAdvError(@"联机战斗不允许直接胜利");
            return NO;
        }
    }
    int32_t netStart = 0;
    if ([XYZI2 readIntMember:gm names:@[@"netBattleStart"] value:&netStart used:NULL] && netStart) {
        if (error) *error = XYZAdvError(@"联机战斗不允许直接胜利");
        return NO;
    }

    void *player = [XYZI2 getObjectMember:gm names:@[@"curPlayer", @"CurPlayer"] used:NULL];
    if (!player) {
        if (error) *error = XYZAdvError(@"当前玩家为空，无法结算");
        return NO;
    }

    if (![XYZI2 hasMethod:klass name:"GameWin" argc:0]) {
        if (error) *error = XYZAdvError(@"GameManager 上没有 GameWin()");
        return NO;
    }

    XYZTrace(@"direct-win calling GameWin level=%d mode=%d", level, mode);
    void *exc = NULL;
    [XYZI2 invokeOn:gm class:klass method:"GameWin" argc:0 params:NULL exception:&exc];
    XYZTrace(@"direct-win GameWin exc=%p", exc);
    if (exc) {
        if (error) *error = XYZAdvError(@"GameWin 调用抛出异常");
        return NO;
    }
    if (error) *error = nil;
    return YES;
}

+ (BOOL)setVIPLevel:(int)vip degreeLevel:(int)degree contribution:(int)contribution error:(NSError **)error {
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    void *manager = [self playerManager];
    void *playerData = [self playerDataFromManager:manager];
    if (!manager || !playerData) {
        if (error) *error = XYZAdvError(@"找不到 PlayerData，请先进入游戏主界面");
        return NO;
    }
    vip = MAX(0, MIN(vip, 30));
    degree = MAX(0, MIN(degree, 30));
    contribution = MAX(0, contribution);

    BOOL wrote = NO;
    if ([XYZI2 writeIntMember:playerData names:@[@"vipLevel", @"VipLevel"] value:vip used:NULL]) wrote = YES;
    if ([XYZI2 writeIntMember:playerData names:@[@"DegreeLevel"] value:degree used:NULL]) wrote = YES;
    if ([XYZI2 writeIntMember:playerData names:@[@"DegreeNumber"] value:contribution used:NULL]) wrote = YES;
    if (!wrote) {
        if (error) *error = XYZAdvError(@"未能写入 VIP/至尊字段（请运行诊断）");
        return NO;
    }

    void *managerClass = XYZAdvObjectClass(manager);
    if ([XYZI2 hasMethod:managerClass name:"SavePlayerData" argc:0]) {
        void *exc = NULL;
        [XYZI2 invokeOn:manager class:managerClass method:"SavePlayerData" argc:0 params:NULL exception:&exc];
    }
    if (error) *error = nil;
    return YES;
}

#pragma mark - Equipment (M1a read-only)

+ (void *)equipmentManager {
    return [XYZI2 managerFromHolder:@[@"get_EquipmentMgr", @"get_EquipMgr"]
                   managerClassName:"EquipmentDataManager"];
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
    return @[@"HP", @"Attack", @"PhysicsDefense", @"MagicDefense", @"Dodge", @"IgnoreDefense",
             @"CritChance", @"ColdDown", @"AntiPd", @"AntiMd", @"AntiCri", @"HitRate",
             @"AntiIgoD", @"AntiCriDmg"];
}

static NSArray<NSString *> *XYZAdvEquipIncNames(void) {
    return @[@"HPInc", @"AttackInc", @"ClearInc", @"PhysicsDefenseInc", @"MagicDefenseInc",
             @"DodgeInc", @"IgnoreDefenseInc", @"CritChanceInc", @"ColdDownInc"];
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

#pragma mark - Diagnostics

+ (NSString *)diagnostics {
    if (![self ready]) {
        return @"IL2CPP 未就绪（请进入游戏主界面后重试）\n";
    }
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"===== OX 功能诊断 %@ =====\n", kOXVersionString];
    [out appendString:@"（只读诊断，不写任何游戏数据；把整段内容发给作者即可）\n"];

    XYZTraceC("diag: begin");

    // ---- 0. managers through the global holder -----------------------------
    void *roleMgr = [self roleManager];
    void *playerMgr = [self playerManager];
    void *eqMgr = [XYZI2 managerFromHolder:@[@"get_EquipmentMgr", @"get_EquipMgr"]
                            managerClassName:"EquipmentDataManager"];
    void *badgeMgr = [XYZI2 managerFromHolder:@[@"get_BadgeDataMgr", @"get_BadgeMgr"]
                               managerClassName:"BadgeDataManager"];
    [out appendFormat:@"\n## managers\nrole=%p(%@) player=%p(%@) equipment=%p(%@) badge=%p(%@)\n",
                      roleMgr, [XYZI2 classNameOf:roleMgr],
                      playerMgr, [XYZI2 classNameOf:playerMgr],
                      eqMgr, [XYZI2 classNameOf:eqMgr],
                      badgeMgr, [XYZI2 classNameOf:badgeMgr]];

    // ---- 1. Equipment ------------------------------------------------------
    XYZTraceC("diag: equipment begin");
    [out appendString:@"\n## 1. Equipment\n"];
    void *eqClass = [XYZI2 classNamed:"EquipmentDataManager"];
    [out appendFormat:@"EquipmentDataManager class=%p\n%@", eqClass, [XYZI2 classSummary:eqClass]];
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
    void *era = [XYZI2 classNamed:"EquipmentResetAttribute"];
    [out appendFormat:@"\n## EquipmentResetAttribute class=%p\n%@", era, [XYZI2 classSummary:era]];
    void *dmClass = [XYZI2 classNamed:"DataManager"];
    [out appendFormat:@"\nDataManager class=%p\n", dmClass];
    for (int argc = 0; argc <= 3; argc++) {
        [out appendFormat:@"  get_configs/%d: %@\n", argc,
                          [XYZI2 signatureWithNamesOf:dmClass method:"get_configs" argc:argc]];
    }
    for (int argc = 0; argc <= 3; argc++) {
        [out appendFormat:@"  get_equipmentReset/%d: %@\n", argc,
                          [XYZI2 signatureWithNamesOf:dmClass method:"get_equipmentReset" argc:argc]];
    }
    void *sdClass = [XYZI2 classNamed:"SaveDatas"];
    [out appendFormat:@"  SaveDatas.SaveEquipmentList/1: %@\n",
                      [XYZI2 signatureWithNamesOf:sdClass method:"SaveEquipmentList" argc:1]];
    [out appendFormat:@"  EquipmentDataManager.get_EquipmentList/0: %@\n",
                      [XYZI2 signatureOf:eqClass method:"get_EquipmentList" argc:0]];
    [out appendFormat:@"  EquipmentDataManager.get_Equipments/0: %@\n",
                      [XYZI2 signatureOf:eqClass method:"get_Equipments" argc:0]];
    XYZTraceC("diag: equipment done");

    // ---- 2. Badge ----------------------------------------------------------
    XYZTraceC("diag: badge begin");
    [out appendString:@"\n## 2. Badge\n"];
    void *badgeClass = [XYZI2 classNamed:"BadgeDataManager"];
    [out appendFormat:@"BadgeDataManager class=%p\n%@", badgeClass, [XYZI2 classSummary:badgeClass]];
    void *badgeObjClass = [XYZI2 classNamed:"Badge"];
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
    void *gmClass = [XYZI2 classNamed:"GameManager"];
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
    void *holderClass = [XYZI2 classNamed:"UtralMgrUtil"];
    NSString *uiUsed = nil;
    void *uiMgr = [XYZI2 staticMemberOfClass:holderClass
                                       names:@[@"UImanagerMgr", @"UIManagerMgr", @"UIManager"]
                                        used:&uiUsed];
    [out appendFormat:@"UtralMgrUtil.UImanagerMgr via=%@ obj=%p class=%@\n",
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
    void *pmClass = [XYZI2 classNamed:"PlayerManager"];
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
    void *lmClass = [XYZI2 classNamed:"LevelManger"];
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

    // ---- 4. VIP / Degree ---------------------------------------------------
    XYZTraceC("diag: vip begin");
    [out appendString:@"\n## 4. VIP / Degree(至尊)\n"];
    void *pdClass = [XYZI2 classNamed:"PlayerData"];
    [out appendFormat:@"PlayerData class=%p\n%@", pdClass, [XYZI2 fieldsSummary:pdClass]];
    if (pd) {
        [out appendFormat:@"PlayerData object=%p class=%@\n%@", pd, [XYZI2 classNameOf:pd],
                          [XYZI2 valuesSummaryFor:pd class:XYZAdvObjectClass(pd)]];
        for (NSString *fn in @[@"vipLevel", @"VipLevel", @"DegreeLevel", @"DegreeNumber", @"PlayerName", @"MaxScene", @"MaxLevel"]) {
            [out appendFormat:@"  PlayerData.%@ type=%@\n", fn,
                              [XYZI2 typeNameOfMemberNamed:fn on:pd] ?: @"(none)"];
        }
    }
    void *pdmClass = [XYZI2 classNamed:"PlayerDataManager"];
    [out appendFormat:@"\nPlayerDataManager class=%p\n", pdmClass];
    for (int argc = 0; argc <= 2; argc++) {
        [out appendFormat:@"  GetVip/%d: %@\n", argc,
                          [XYZI2 signatureWithNamesOf:pdmClass method:"GetVip" argc:argc]];
    }
    [out appendFormat:@"  SavePlayerData on PlayerDataManager/0: %@\n",
                      [XYZI2 signatureWithNamesOf:pdmClass method:"SavePlayerData" argc:0]];
    [out appendFormat:@"  SavePlayerData on PlayerData/0: %@\n",
                      [XYZI2 signatureWithNamesOf:pdClass method:"SavePlayerData" argc:0]];
    for (NSString *frag in @[@"Degree", @"Vip", @"Reward", @"Claim"]) {
        NSArray<NSString *> *ns = [XYZI2 methodNamesOfClass:pdmClass containing:frag];
        [out appendFormat:@"  PlayerDataManager methods containing %@ (%lu):\n",
                          frag, (unsigned long)ns.count];
        NSInteger lim = MIN((NSInteger)ns.count, 40);
        for (NSInteger i = 0; i < lim; i++) [out appendFormat:@"    %@\n", ns[i]];
    }
    if (playerMgr) {
        for (NSString *fn in @[@"managerVipCache", @"managerVipCacheType", @"vipCache"]) {
            [out appendFormat:@"  PlayerDataManager.%@ type=%@\n", fn,
                              [XYZI2 typeNameOfMemberNamed:fn on:playerMgr] ?: @"(none)"];
        }
    }
    XYZTraceC("diag: vip done");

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
    void *mapClass = [XYZI2 classNamed:"MapDataManager"];
    [out appendFormat:@"\nMapDataManager class=%p\n%@", mapClass, [XYZI2 classSummary:mapClass]];
    void *mapMgr = [XYZI2 managerFromHolder:@[@"get_MapMgr", @"get_MapDataMgr"]
                            managerClassName:"MapDataManager"];
    [out appendFormat:@"MapDataManager object=%p class=%@\n", mapMgr, [XYZI2 classNameOf:mapMgr]];
    if (mapMgr) {
        void *md = [XYZI2 getObjectMember:mapMgr names:@[@"MapDatas", @"mapDatas"] used:NULL];
        [out appendFormat:@"MapDatas class=%@ count=%d\n", [XYZI2 classNameOf:md], [XYZI2 listCount:md]];
    }
    XYZTraceC("diag: stage done");

    // ---- 6. Request filter -------------------------------------------------
    [out appendString:@"\n## 5. RequestFilter\n"];
    [out appendFormat:@"enabled=%d\n%@\n", [XYZRequestFilter isEnabled], [XYZRequestFilter statusSummary]];

    XYZTraceC("diag: end");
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
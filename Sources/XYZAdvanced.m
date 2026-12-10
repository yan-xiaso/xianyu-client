#import "XYZAdvanced.h"
#import "XYZI2.h"
#import "XYZItemTable.h"
#import <dlfcn.h>

static NSString *const kXYZAdvErrorDomain = @"XYZAdvancedError";

static NSError *XYZAdvError(NSString *msg) {
    return [NSError errorWithDomain:kXYZAdvErrorDomain
                               code:1
                           userInfo:@{NSLocalizedDescriptionKey: msg}];
}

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
    return @[@"RoleName", @"<RoleName>k__BackingField", @"_roleName", @"Name", @"name"];
}

@interface XYZAdvanced ()
+ (void *)roleManager;
+ (void *)roleListFrom:(void *)manager klass:(void *)klass used:(NSString * _Nullable * _Nullable)used;
+ (BOOL)applyHero:(void *)hero manager:(void *)manager klass:(void *)klass level:(int)level star:(int)star error:(NSError **)error;
+ (void *)playerDataFromManager:(void *)manager;
@end

@implementation XYZAdvanced

+ (BOOL)ready {
    return [XYZI2 ready];
}

#pragma mark - Role lookup

+ (void *)roleManager {
    void *klass = [XYZI2 classNamed:"RoleDataManager"];
    if (!klass) return NULL;
    return [XYZI2 instanceOfClass:klass];
}

+ (void *)roleListFrom:(void *)manager klass:(void *)klass used:(NSString **)used {
    if (!manager) return NULL;
    (void)klass;
    return [XYZI2 getObjectMember:manager
                            names:@[@"RoleDatas", @"RoleList", @"Roles", @"RoleDataList"]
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
    level = MAX(1, MIN(level, 100));
    star = MAX(1, MIN(star, 6));

    BOOL wroteLevel = [XYZI2 writeIntMember:hero names:XYZAdvLevelNames() value:level used:NULL];
    BOOL wroteStar = [XYZI2 writeIntMember:hero names:XYZAdvStarNames() value:star used:NULL];
    if (!wroteLevel && !wroteStar) {
        if (error) *error = XYZAdvError(@"未能写入等级/星级字段（字段名可能不同，请运行诊断）");
        return NO;
    }

    void *heroParam[1] = { hero };
    static const char *saveNames[] = { "SaveRole", "SaveRoleData", "SaveHero", "Save" };
    for (size_t i = 0; i < sizeof(saveNames) / sizeof(saveNames[0]); i++) {
        if ([XYZI2 hasMethod:klass name:saveNames[i] argc:1]) {
            void *exc = NULL;
            [XYZI2 invokeOn:manager class:klass method:saveNames[i] argc:1 params:heroParam exception:&exc];
            if (!exc) { if (error) *error = nil; return YES; }
        }
    }

    // Fall back to an instance-level save on the hero object.
    void *heroClass = XYZAdvObjectClass(hero);
    for (size_t i = 0; i < sizeof(saveNames) / sizeof(saveNames[0]); i++) {
        if ([XYZI2 hasMethod:heroClass name:saveNames[i] argc:0]) {
            void *exc = NULL;
            [XYZI2 invokeOn:hero class:heroClass method:saveNames[i] argc:0 params:NULL exception:&exc];
            if (!exc) { if (error) *error = nil; return YES; }
        }
    }

    // Field writes succeeded; no save entry was found, still report success so
    // the caller can see whether the in-game value changed.
    if (error) *error = nil;
    return YES;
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
    NSInteger ok = 0;
    for (int32_t i = 0; i < count && i < 512; i++) {
        void *hero = [XYZI2 listItem:list index:i];
        if (!hero) continue;
        NSError *e = nil;
        if ([self applyHero:hero manager:manager klass:klass level:level star:star error:&e]) ok++;
    }
    if (ok == 0) {
        if (error) *error = XYZAdvError(@"全部角色写入失败，请运行诊断检查字段");
        return NO;
    }
    if (error) *error = nil;
    return YES;
}

#pragma mark - Player

+ (void *)playerDataFromManager:(void *)manager {
    if (!manager) return NULL;
    void *container = [XYZI2 getObjectMember:manager
                                       names:@[@"PlayDatas", @"PlayerData", @"Player", @"playDatas", @"player"]
                                        used:NULL];
    if (!container) return NULL;
    void *player = [XYZI2 getObjectMember:container
                                    names:@[@"Player", @"player", @"PlayerData"]
                                     used:NULL];
    return player ?: container;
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
    void *manager = klass ? [XYZI2 instanceOfClass:klass] : NULL;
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

    static const char *namedSavers[] = { "SavePlayerName", "SaveName", "SavePlayerData" };
    if (str) {
        for (size_t i = 0; i < sizeof(namedSavers) / sizeof(namedSavers[0]); i++) {
            if ([XYZI2 hasMethod:klass name:namedSavers[i] argc:1]) {
                void *exc = NULL;
                [XYZI2 invokeOn:manager class:klass method:namedSavers[i] argc:1 params:params exception:&exc];
                if (!exc) { if (error) *error = nil; return YES; }
            }
            void *pdc = XYZAdvObjectClass(playerData);
            if ([XYZI2 hasMethod:pdc name:namedSavers[i] argc:1]) {
                void *exc = NULL;
                [XYZI2 invokeOn:playerData class:pdc method:namedSavers[i] argc:1 params:params exception:&exc];
                if (!exc) { if (error) *error = nil; return YES; }
            }
        }
    }

    if ([XYZI2 hasMethod:klass name:"SavePlayerData" argc:0]) {
        void *exc = NULL;
        [XYZI2 invokeOn:manager class:klass method:"SavePlayerData" argc:0 params:NULL exception:&exc];
    }
    if (error) *error = nil;
    return YES;
}

+ (BOOL)unlockAllStagesWithError:(NSError **)error {
    if (![self ready]) {
        if (error) *error = XYZAdvError(@"游戏运行时尚未就绪");
        return NO;
    }
    void *klass = [XYZI2 classNamed:"PlayerDataManager"];
    void *manager = klass ? [XYZI2 instanceOfClass:klass] : NULL;
    if (!manager) {
        if (error) *error = XYZAdvError(@"找不到 PlayerDataManager，请先进入游戏主界面");
        return NO;
    }
    void *playerData = [self playerDataFromManager:manager];
    if (!playerData) {
        if (error) *error = XYZAdvError(@"找不到 PlayerData");
        return NO;
    }

    BOOL wrote = [XYZI2 writeIntMember:playerData
                                 names:@[@"MaxScene", @"maxScene"]
                                 value:9999
                                  used:NULL];
    if (!wrote) {
        if (error) *error = XYZAdvError(@"未能写入 MaxScene（请运行诊断）");
        return NO;
    }
    if ([XYZI2 hasMethod:klass name:"SavePlayerData" argc:0]) {
        void *exc = NULL;
        [XYZI2 invokeOn:manager class:klass method:"SavePlayerData" argc:0 params:NULL exception:&exc];
    }
    if (error) *error = nil;
    return YES;
}

#pragma mark - Diagnostics

+ (NSString *)diagnostics {
    if (![self ready]) {
        return @"IL2CPP 未就绪（请进入游戏主界面后重试）\n";
    }
    NSMutableString *out = [NSMutableString string];
    [out appendString:@"===== OX 功能诊断 =====\n"];
    [out appendString:@"（把整段内容发给作者即可）\n\n"];

    void *roleClass = [XYZI2 classNamed:"RoleDataManager"];
    [out appendFormat:@"\n## RoleDataManager\n%@", [XYZI2 classSummary:roleClass]];
    void *roleMgr = roleClass ? [XYZI2 instanceOfClass:roleClass] : NULL;
    [out appendFormat:@"instance=%p\n", roleMgr];
    if (roleMgr) {
        NSString *used = nil;
        void *list = [self roleListFrom:roleMgr klass:roleClass used:&used];
        int32_t count = [XYZI2 listCount:list];
        [out appendFormat:@"role list (%@) count=%d\n", used ?: @"?", count];
        for (int32_t i = 0; i < count && i < 3; i++) {
            void *hero = [XYZI2 listItem:list index:i];
            if (!hero) continue;
            [out appendFormat:@"\n-- role[%d] --\n%@", i, [XYZI2 valuesSummaryFor:hero class:XYZAdvObjectClass(hero)]];
        }
    }

    void *heroClass = [XYZI2 classNamed:"HeroData"];
    [out appendFormat:@"\n## HeroData\n%@", [XYZI2 classSummary:heroClass]];

    void *playerClass = [XYZI2 classNamed:"PlayerDataManager"];
    [out appendFormat:@"\n## PlayerDataManager\n%@", [XYZI2 classSummary:playerClass]];
    void *playerMgr = playerClass ? [XYZI2 instanceOfClass:playerClass] : NULL;
    [out appendFormat:@"instance=%p\n", playerMgr];
    if (playerMgr) {
        void *pd = [self playerDataFromManager:playerMgr];
        [out appendFormat:@"PlayerData=%p\n", pd];
        if (pd) [out appendFormat:@"%@", [XYZI2 valuesSummaryFor:pd class:XYZAdvObjectClass(pd)]];
    }
    void *pdClass = [XYZI2 classNamed:"PlayerData"];
    [out appendFormat:@"\n## PlayerData\n%@", [XYZI2 classSummary:pdClass]];

    const char *classes[] = {
        "PlaneDataManager", "PlaneData", "BadgeDataManager", "Badgedatas",
        "EquipmentDataManager", "EquipmentData", "SaveDataManager", "RoleSaving",
    };
    for (size_t i = 0; i < sizeof(classes) / sizeof(classes[0]); i++) {
        void *k = [XYZI2 classNamed:classes[i]];
        [out appendFormat:@"\n## %s\n%@", classes[i], [XYZI2 classSummary:k]];
    }

    return out;
}

@end
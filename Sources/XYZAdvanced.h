#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Extra in-game features that go beyond item granting: hero level/star
/// editing, player rename and stage unlocking. All calls must run on the main
/// thread; anything that cannot be verified fails with a readable error.
@interface XYZAdvanced : NSObject

+ (BOOL)ready;

/// Large metadata dump used to validate field/type assumptions on device.
+ (NSString *)diagnostics;

/// Step log of every game call the advanced layer makes. Each line is written
/// with fsync *before* the corresponding call, so if the game hangs the last
/// line names the exact call that blocked.
+ (NSString *)traceLog;
+ (void)clearTraceLog;

/// Returns one dictionary per owned hero:
/// @{ @"index": NSNumber, @"id": NSNumber, @"name": NSString,
///    @"level": NSNumber, @"star": NSNumber }
+ (NSArray<NSDictionary *> *)loadRoles;

+ (BOOL)applyRoleAtIndex:(NSInteger)index
              expectedID:(int)expectedID
                   level:(int)level
                    star:(int)star
                   error:(NSError * _Nullable * _Nullable)error;

+ (BOOL)applyAllRolesLevel:(int)level
                      star:(int)star
                     error:(NSError * _Nullable * _Nullable)error;

+ (BOOL)renamePlayer:(NSString *)name error:(NSError * _Nullable * _Nullable)error;

+ (BOOL)unlockAllStagesWithError:(NSError * _Nullable * _Nullable)error;

+ (BOOL)maxTreasuryWithError:(NSError * _Nullable * _Nullable)error;

/// One-key equipment level-up through EquipmentLevelUpOneKey + SaveAllEquipmentAndRoles.
+ (BOOL)maxEquipmentWithError:(NSError * _Nullable * _Nullable)error;

/// M1a read-only equipment list: one dictionary per EquipmentData.
+ (NSArray<NSDictionary *> *)loadEquipments;

/// M1a read-only detail text for the equipment at `index` in the equipment list.
+ (NSString *)equipmentDetailTextAtIndex:(NSInteger)index;

/// M1b-1 edit info for the equipment at `index`: basic fields, 23 decoded
/// attributes, editable flag (unequipped) and read-only write-model calibration.
+ (NSDictionary * _Nullable)equipmentEditInfoAtIndex:(NSInteger)index;

/// M1b-1 single-item edit pipeline (backup, calibrated write, readback, save,
/// re-read, rollback). v40.0.84: only @"Level" is accepted; equipment
/// attributes are edited through the persistent slot API below.
+ (BOOL)applyEquipmentAtIndex:(NSInteger)index
               expectedUniqueId:(int64_t)uniqueId
                        changes:(NSDictionary<NSString *, NSNumber *> *)changes
                          error:(NSError * _Nullable * _Nullable)error;

/// M1b-2 read-only: the 96 EquipmentResetAttribute rows (id/attr/val/type/
/// color/prob), parsed fail-closed. Returns @[] when unavailable.
+ (NSArray<NSDictionary *> *)equipmentSlotConfigRows;

/// M1b-2 single-slot edit (v1: replacements must contain exactly one entry,
/// slot index -> new config row ID). Writes EquipmentData.changeAttributeID and
/// the matching GoodsSaveData.Attribute ID, calls SaveEquipmentList, reads
/// back through the game's own ReadEquipment/ReadEquipmentList. On save
/// ambiguity the error carries userInfo[@"XYZUnconfirmed"]=@YES and equipment
/// writes are locked for the rest of the session.
+ (BOOL)applyEquipmentSlotEditAtIndex:(NSInteger)index
                     expectedUniqueId:(int64_t)uniqueId
                      expectedSlotIDs:(NSArray<NSNumber *> *)expectedSlotIDs
                         replacements:(NSDictionary<NSNumber *, NSNumber *> *)replacements
                                error:(NSError * _Nullable * _Nullable)error
                               result:(NSDictionary * _Nullable * _Nullable)result;

+ (BOOL)setBadgeLevel:(int)level error:(NSError * _Nullable * _Nullable)error;

/// Sets every badge to the highest level its own per-level table allows.
+ (BOOL)maxBadgeLevelWithError:(NSError * _Nullable * _Nullable)error;

/// v40.0.96: VIP/至尊 display field only (PlayerData.vipLevel), reference
/// _PAApply op "vip" scope; values 1..2147483647. Full account write pipeline.
+ (nullable NSString *)vipStatusSummaryError:(NSError ** _Nullable)error;
+ (BOOL)setVIPLevel:(int)vip
     alreadyTarget:(BOOL * _Nullable)alreadyTarget
              error:(NSError * _Nullable * _Nullable)error;

/// v40.0.96: 宇宙警备队 data (reference _PAApply op "guard"):
/// PlayerData.DegreeLevel = guard level (1..2147483647),
/// PlayerData.DegreeNumber = contribution (0..2147483647). Account-level,
/// single execution, decreases allowed; local fields + SavePlayerData only.
+ (BOOL)setGuardLevel:(int)level
         contribution:(int)contribution
        alreadyTarget:(BOOL * _Nullable)alreadyTarget
                error:(NSError * _Nullable * _Nullable)error;

/// Settles the current single-player tollgate battle through the game's own
/// GameWin(). Refuses anything that is not a running GameType.Normal battle.
+ (BOOL)directWinWithError:(NSError * _Nullable * _Nullable)error;

/// v40.0.88 popup guard (reference mod's 弹窗处理): while enabled, foreground
/// and authorized, periodically clears the static UnityEngine.Events.UnityAction
/// fields Sure/Cancel on the game's TipsWindow class so the 数据异常 popup's
/// confirm callback no longer terminates the game. Process-local, off by
/// default, does not persist and does not restore cleared callbacks.
+ (BOOL)isPopupGuardEnabled;
+ (BOOL)setPopupGuardEnabled:(BOOL)enabled error:(NSError * _Nullable * _Nullable)error;
+ (NSString *)popupGuardStatusSummary;

/// v40.0.90: sets every existing chapter key of the current tollgate
/// difficulty (UIGameManager.tollgateMode) to 3 stars through the game's own
/// setLevelStar, then SaveLevelStars + SavePlayerData.
+ (BOOL)maxStageStarsWithError:(NSError * _Nullable * _Nullable)error;

/// v40.0.90 read-only role summary: level/star/awaken/super/route/training and
/// the AwakeSkillDataManager route constants when resolvable.
+ (NSDictionary *)roleActionInfoAtIndex:(NSInteger)index;

/// v40.0.90 role actions mirroring reference FPRoleApply:
/// action = @"star6" | @"star12" | @"star18" | @"training20".
/// route is only used by star18: -1 keeps the current route; 0/1/2 select the
/// AwakeSkillDataManager static constants RouteWar/RouteGuard/RouteLight.
+ (BOOL)applyRoleActionAtIndex:(NSInteger)index
                    expectedID:(int)expectedID
                        action:(NSString *)action
                         route:(int)route
                         error:(NSError * _Nullable * _Nullable)error;

/// v40.0.90 read-only skin rows (base hero + its GetRoleSkinList entries).
+ (NSArray<NSDictionary *> *)loadSkins;
+ (BOOL)acquireSkin:(int)skinId baseId:(int)baseId error:(NSError * _Nullable * _Nullable)error;
+ (BOOL)setSkinLevel:(int)skinId baseId:(int)baseId level:(int)level error:(NSError * _Nullable * _Nullable)error;
+ (BOOL)wearSkin:(int)skinId baseId:(int)baseId error:(NSError * _Nullable * _Nullable)error;
+ (BOOL)revokeSkin:(int)skinId baseId:(int)baseId error:(NSError * _Nullable * _Nullable)error;

/// v40.0.90 PVP score call (reference FPPVPDirectFire). channel -1 probes
/// the three native channels and uses the first usable one. Single call per
/// process; server result is unknown. v40.0.96: temporarily disabled
/// (XYZAdvPVPDisabled) - the menu option stays, but no call is attempted.
+ (BOOL)isPVPDisabled;
+ (BOOL)pvpDirectWithChannel:(int)channel
                     myScore:(int)myScore
                  rivalScore:(int)rivalScore
                       error:(NSError * _Nullable * _Nullable)error;

/// v40.0.90 compact read-only diagnostics for the new features.
+ (NSString *)featureDiagnostics;
+ (NSString *)featureDiagnosticsCompact;

@end

NS_ASSUME_NONNULL_END
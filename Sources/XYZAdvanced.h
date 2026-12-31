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
/// re-read, rollback). Accepts @"Level" and the 14 whole-equipment attribute
/// totals (HP..AntiCriDmg, -1e9..1e9; Fengye 0.14.2 Panda semantics); *Inc
/// fields and slot edits use the persistent slot API below.
+ (BOOL)applyEquipmentAtIndex:(NSInteger)index
               expectedUniqueId:(int64_t)uniqueId
                        changes:(NSDictionary<NSString *, NSNumber *> *)changes
                          error:(NSError * _Nullable * _Nullable)error;

/// M1b-2 read-only: the EquipmentResetAttribute rows with id 1..96
/// (id/attr/val/type/color/prob), parsed fail-closed. Returns @[] when unavailable.
+ (NSArray<NSDictionary *> *)equipmentSlotConfigRows;

/// M1b-2 single-slot edit (v1: replacements must contain exactly one entry,
/// slot index 0..63 -> new config row ID 1..96; equipment may have 1..64 slots).
/// Writes EquipmentData.changeAttributeID and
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

/// Read-only live PlayerData summary (name, level, maxLevel, exp, degreeLevel, degreeNumber, locked).
+ (NSDictionary * _Nullable)loadPlayerInfo;

/// v41.0.21: Player own level (reference Fengye v0.14.2 _PAApply op "level"):
/// PlayerData.Level = target level (1..2147483647). Account-level, single
/// execution, decreases allowed; calibrated ObscuredInt write + full snapshot
/// readback + SavePlayerData + PlayerPrefs.Save + rollback on failure.
+ (BOOL)setPlayerLevel:(int)level
         alreadyTarget:(BOOL * _Nullable)alreadyTarget
                 error:(NSError * _Nullable * _Nullable)error;

/// v41.0.21: Native PlayerDataManager level-40 upgrade (reference 升级.dylib):
/// skips without downgrading when Level >= 40; verifies exact signature before
/// invocation and calls SavePlayerData only when readback Level == 40.
+ (BOOL)levelUpPlayerTo40WithSkipped:(BOOL * _Nullable)skipped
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

/// v41.0.2 skin batch star (reference Fengye v0.14.2 _FPSkinBatchValidate /
/// _FPSkinBatchAdvance semantics): read-only snapshot of RoleList / SkinList /
/// SkinLevelList, and one guarded per-skin star step that verifies only the
/// target skin's star value changed between the expected and after snapshots.
+ (NSDictionary * _Nullable)skinBatchSnapshot;
+ (BOOL)skinBatchSetSkin:(NSDictionary *)item
             targetLevel:(int)targetLevel
        expectedSnapshot:(NSDictionary * _Nullable)expectedSnapshot
           afterSnapshot:(NSDictionary * _Nullable * _Nullable)afterSnapshot
                   error:(NSError * _Nullable * _Nullable)error;

/// v41.0.2 card module (mirrors the 升级.dylib DMGCard backend; advanced tier).
/// All write entries require main thread, active foreground app, an advanced
/// license with a fresh online check, no concurrent card write/batch and no
/// prior uncertain card save. Every write creates a JSON backup under
/// Documents/DMGCardBackups before mutating and verifies an independent
/// ReadCardList readback after SaveCardList.
+ (NSArray<NSDictionary *> *)loadCards;
+ (NSArray<NSDictionary *> *)cardAttributeOptions;
+ (NSString * _Nullable)cardLastError;
+ (BOOL)setCardUID:(NSString *)uid
              slot:(NSInteger)slot
       attributeID:(int)attributeID
             value:(float)value
             error:(NSError * _Nullable * _Nullable)error;
+ (NSDictionary * _Nullable)previewCardPresetUID:(NSString *)uid
                                          target:(int)target
                                           value:(NSNumber * _Nullable)value;
+ (BOOL)applyCardPresetUID:(NSString *)uid
                    target:(int)target
                     value:(NSNumber * _Nullable)value
                   preview:(NSDictionary *)preview
                     error:(NSError * _Nullable * _Nullable)error;
+ (NSString * _Nullable)cardFlashReasonUID:(NSString *)uid;
+ (BOOL)makeCardFlashUID:(NSString *)uid error:(NSError * _Nullable * _Nullable)error;
+ (BOOL)cardRedBatchRunning;
+ (void)cancelCardRedBatch;
+ (BOOL)startCardRedBatchUIDs:(NSArray<NSString *> *)uids
                     progress:(void (^ _Nullable)(NSDictionary *summary))progress
                   completion:(void (^ _Nullable)(NSDictionary *summary))completion;
+ (NSString *)cardDiagnostics;

/// v41.0.9 hero ties module (mirrors 升级.dylib applyTiesRole:slot:target:direct:
/// pipeline with fail-closed contract checks, pre-write JSON snapshot backup under
/// Documents/DMGRoleTiesBackups, System.Array.SetValue + exact ObscuredInt boxing,
/// SaveRole(hero,true,false), post-save & post-release canonical verification,
/// best-effort original-boxed restore, and session save-uncertain lock).
/// `slot` is 0-based (0..31) or -1 for all existing slots; `target` is 1..10.
/// `direct=NO` only edits already-unlocked (>0) slots; `direct=YES` also unlocks 0 slots.
+ (NSDictionary *)applyTiesRole:(int)roleID
                           slot:(int)slot
                         target:(int)target
                         direct:(BOOL)direct;
+ (BOOL)tiesSaveUncertain;
+ (BOOL)checkTiesAuthWithReason:(NSString * _Nullable * _Nullable)why;
+ (NSArray<NSNumber *> * _Nullable)tiesLevelsForRoleID:(int)roleID;
+ (NSString *)tiesDiagnostics;

/// v41.0.10 archive persistence & cloud sync:
/// - Every write path now flushes UnityEngine.PlayerPrefs.Save() synchronously.
/// - flushLocalArchiveOnly runs GameArchiveManager.SaveData(false) + owned role
///   InvalidatePowerCache/SaveRole(hero,true,false) + PlayerPrefs.Save().
/// - startCloudUpload/pollCloudUpload/cancelCloudUploadWithReason runs the full
///   41.0.0 local save + ArchiveFullSyncClient.ForceUploadNow(Action<Boolean>, Int64)
///   sequence with 45s polling and unknown-result cooldown protection.
+ (BOOL)cloudUploadBusy;
+ (BOOL)cloudUploadCoolingDown:(NSTimeInterval * _Nullable)remaining;
+ (NSUInteger)forcedWearPendingCount;
+ (NSDictionary *)flushLocalArchiveOnly;
+ (NSDictionary *)startCloudUpload;
+ (NSDictionary *)pollCloudUpload;
+ (NSString *)cancelCloudUploadWithReason:(NSString * _Nullable)reason;
+ (NSString *)cloudUploadDiagnostics;

/// v41.0.14 zecter (变身器) module (advanced tier, backpack ZecterDataManager.zecterList):
/// - loadZecters: read-only snapshot of all backpack zecters with 1..5 stat slots,
///   passive skill slot (Attribute[2]), and 6-star active skill (SpeciaAttribute[0]).
/// - zecterAttributeOptionsForType: real runtime ZecterAttributes pool (1..9 normal, 11..19 special).
/// - zecterActiveSkillOptions: real runtime SkillDataManager 11000..11014 active skills.
/// - batchPromoteZectersTo6Star: batch promote selected 1..5 star backpack zecters to 6-star
///   aligned with CreateDeterministicBreakResult + SaveZecterList + ReadZecterList verification.
/// - applyZecterSlotsForUniqueID: edit one or multiple slots in 2..5 (mapped to Attribute[1,3,4,5]),
///   protecting Attribute[0] (main stat) and Attribute[2] (passive skill).
/// - setZecterActiveSkillForUniqueID: replace SpeciaAttribute[0].ID with a valid 11000..11014 skill.
+ (NSArray<NSDictionary *> *)loadZecters;
+ (NSArray<NSDictionary *> *)zecterAttributeOptionsForType:(int)zecterType;
+ (NSArray<NSDictionary *> *)zecterActiveSkillOptions;
+ (BOOL)zecterSaveUnconfirmed;
+ (NSDictionary *)batchPromoteZectersTo6Star:(NSArray<NSNumber *> *)uniqueIDs
                                      error:(NSError * _Nullable * _Nullable)error;
+ (BOOL)applyZecterSlotsForUniqueID:(int64_t)uniqueID
                          slotEdits:(NSDictionary<NSNumber *, NSDictionary *> *)slotEdits
                              error:(NSError * _Nullable * _Nullable)error;
+ (BOOL)setZecterActiveSkillForUniqueID:(int64_t)uniqueID
                                skillID:(int)skillID
                                  error:(NSError * _Nullable * _Nullable)error;
+ (NSString *)zecterDiagnostics;

/// v41.0.16 rune (源晶) module (advanced tier, backpack RuneDataManager.runeList):
/// - loadRunes: read-only snapshot of backpack runes (quality 2..6 + 1..4 recast slots for flawless).
/// - batchPromoteRunesToFlawless: promote selected Q2..Q5 runes to same-family Q6 flawless runes.
/// - batchLevelRunesTo9: level selected Q2..Q6 runes to Lv9 (auto-fills Q6 slots 1..4 to max tier).
/// - applyRuneSlotsForUniqueID: edit 1..4 recast slot tiers (0..3) and values on Q6 flawless runes.
/// - changeRuneTypeForUniqueID: switch rune main-stat family within the same quality (Q2..Q6).
+ (NSArray<NSDictionary *> *)loadRunes;
+ (BOOL)runeSaveUnconfirmed;
+ (NSDictionary *)batchPromoteRunesToFlawless:(NSArray<NSNumber *> *)uniqueIDs
                                        error:(NSError * _Nullable * _Nullable)error;
+ (NSDictionary *)batchLevelRunesTo9:(NSArray<NSNumber *> *)uniqueIDs
                               error:(NSError * _Nullable * _Nullable)error;
+ (BOOL)applyRuneSlotsForUniqueID:(int64_t)uniqueID
                        slotEdits:(NSDictionary<NSNumber *, NSDictionary *> *)slotEdits
                            error:(NSError * _Nullable * _Nullable)error;
+ (BOOL)changeRuneTypeForUniqueID:(int64_t)uniqueID
                     targetRuneID:(int)targetRuneID
                            error:(NSError * _Nullable * _Nullable)error;
+ (NSString *)runeDiagnostics;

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
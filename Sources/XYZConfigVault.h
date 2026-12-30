//
//  XYZConfigVault.h
//  RAM-only encrypted runtime payload vault (ox-bundle-v1).
//  Zero disk persistence, zero static fallback tables.
//

#import <Foundation/Foundation.h>
#import <stdint.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, XYZConfigVaultState) {
    XYZConfigVaultStateIdle    = 0,
    XYZConfigVaultStateLoading = 1,
    XYZConfigVaultStateReady   = 2,
    XYZConfigVaultStateError   = 3,
};

@interface XYZConfigVault : NSObject

+ (instancetype)shared;

/// Notification name posted on the main queue whenever vault state/data changes.
+ (NSString *)changeNotificationName;

/// Current fetch state (checks TTL expiry automatically).
@property (nonatomic, readonly) XYZConfigVaultState state;

/// Clean Chinese status text suitable for UI banners.
@property (nonatomic, readonly, copy) NSString *statusDescription;

/// Current verified tier string ("guest", "base", "advanced"), or nil when unloaded.
@property (nonatomic, readonly, copy, nullable) NSString *currentTier;

/// YES when a valid, unexpired base/guest/advanced payload is present in RAM.
- (BOOL)hasValidBasePayload;

/// YES only when a valid, unexpired "advanced" tier payload is present in RAM.
- (BOOL)hasAdvancedPayload;

/// Fetch if missing or within 60s of TTL expiry (coalesces in-flight calls).
- (void)ensureFreshIfNeeded;

/// Force an immediate fresh fetch (e.g. after redeem or manual retry button).
- (void)forceRefreshWithCompletion:(void (^ _Nullable)(BOOL ok))completion;

/// Immediately purge all decrypted config from RAM and invalidate in-flight loads.
- (void)clearVault;

#pragma mark - Base / Guest Accessors (zero static fallback)

- (NSArray<NSDictionary<NSString *, id> *> *)items;
- (NSString * _Nullable)itemNameForID:(int32_t)itemID;
- (NSArray<NSDictionary<NSString *, id> *> *)categories;
- (NSDictionary<NSString *, id> * _Nullable)grantMeta;

#pragma mark - Advanced Accessors (nil / empty unless tier == "advanced" & valid)

- (NSArray<NSString *> *)advArrayForKey:(NSString *)key;
- (NSDictionary<NSString *, id> * _Nullable)advDictForKey:(NSString *)key;
- (NSString * _Nullable)advClassForKey:(NSString *)key;
- (NSArray<NSString *> *)advHoldersForKey:(NSString *)key;
- (NSString * _Nullable)advMethodForKey:(NSString *)key;
- (NSString * _Nullable)advFieldForKey:(NSString *)key;
- (NSString * _Nullable)advSkinNameForID:(int32_t)skinID;
- (NSArray<NSString *> *)advGlobalHolders;
- (NSDictionary<NSString *, NSString *> *)advEquipLabels;
- (NSDictionary<NSString *, NSString *> *)advEslotLabels;
- (NSString * _Nullable)advEslotPrefix;
- (NSArray<NSNumber *> *)advCardPresetTargets;
- (int32_t)advCardPresetPool3Offset;
- (NSDictionary<NSString *, NSDictionary *> *)advCardPoolRules;
- (NSArray<NSString *> *)advRoleFieldList:(NSString *)subKey;

@end

NS_ASSUME_NONNULL_END

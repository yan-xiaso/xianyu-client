#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Minimal IL2CPP runtime bridge.
/// The game is Unity IL2CPP; symbols are exported by UnityFramework and resolved
/// with dlsym(RTLD_DEFAULT, ...). The actual game method signature is NOT known
/// yet — run +diagnostics and adjust grantItem... accordingly.
@interface IL2CPPBridge : NSObject

+ (BOOL)isAvailable;

/// Item IDs >= 6301 are not present in the 40.0.1 client shipped here;
/// AddAllData hangs on them. Callers should refuse them before invoking.
+ (BOOL)isItemIDSupported:(int)itemID;

/// Human-readable assembly/class/method dump for on-device discovery.
+ (NSString *)diagnostics;

/// Calls UIGameManager.AddAllData(int ID, int Num, OUTPUTTYPE, int Quality,
/// bool checkEqu, System.Random) with a freshly created Random. Returns NO when
/// the class/instance/method cannot be resolved or the invoke throws.
+ (BOOL)grantItemID:(int)itemID
             amount:(int)amount
            quality:(int)quality
         outputType:(int)outputType
              error:(NSError * _Nullable * _Nullable)error;

/// Same call, but dispatched to the main queue like the original mod did.
/// Calling AddAllData re-entrantly from a touch/alert handler can deadlock
/// equipment creation; deferring one runloop turn avoids it.
+ (void)grantItemID:(int)itemID
             amount:(int)amount
            quality:(int)quality
         outputType:(int)outputType
         completion:(void (^ _Nullable)(BOOL ok, NSError * _Nullable error))completion;

/// Human-readable result of the last grant (method overload, chosen OUTPUTTYPE,
/// and how many GoodsInfo entries were returned).
+ (NSString *)lastGrantSummary;

@end

NS_ASSUME_NONNULL_END

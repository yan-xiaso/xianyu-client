#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Minimal IL2CPP runtime bridge.
/// The game is Unity IL2CPP; symbols are exported by UnityFramework and resolved
/// with dlsym(RTLD_DEFAULT, ...). The actual game method signature is NOT known
/// yet — run +diagnostics and adjust grantItem... accordingly.
@interface IL2CPPBridge : NSObject

+ (BOOL)isAvailable;

/// Human-readable assembly/class/method dump for on-device discovery.
+ (NSString *)diagnostics;

/// Placeholder grant call. Tries UIGameManager.AddAllData with 2..5 int args.
/// Returns NO if the class/method cannot be resolved; may also fail if the
/// real signature differs. Do not treat a YES as proof until tested in-game.
+ (BOOL)grantItemID:(int)itemID
             amount:(int)amount
            quality:(int)quality
         outputType:(int)outputType
              error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END

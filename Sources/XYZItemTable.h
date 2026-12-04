#import <Foundation/Foundation.h>
#import <stdint.h>

NS_ASSUME_NONNULL_BEGIN

/// Full item table bundled with the original XianYu mod (id -> display name).
NSArray<NSDictionary<NSString *, id> *> *XYZAllItems(void);

NSString * _Nullable XYZItemNameForID(int32_t itemID);

NS_ASSUME_NONNULL_END

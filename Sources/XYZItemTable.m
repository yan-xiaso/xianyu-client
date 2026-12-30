#import "XYZItemTable.h"
#import "XYZConfigVault.h"

// Plan B: item table is delivered in encrypted runtime payloads (RAM only).
// Zero static fallback table in binary.
NSArray<NSDictionary<NSString *, id> *> *XYZAllItems(void) {
    return [[XYZConfigVault shared] items];
}

NSString *XYZItemNameForID(int32_t itemID) {
    return [[XYZConfigVault shared] itemNameForID:itemID];
}

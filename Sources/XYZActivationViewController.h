#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^XYZActivationCompletion)(BOOL activated);

@interface XYZActivationViewController : UIViewController

@property (nonatomic, copy, nullable) XYZActivationCompletion completion;

@end

NS_ASSUME_NONNULL_END

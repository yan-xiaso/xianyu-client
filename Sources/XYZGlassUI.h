//
//  XYZGlassUI.h
//  Shared iOS 15+ Liquid Glass materials, ambient canvas & tactile spring controls.
//

#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, XYZGlassButtonStyle) {
    XYZGlassButtonStylePrimary = 0,
    XYZGlassButtonStyleTinted  = 1,
    XYZGlassButtonStyleCard    = 2,
};

@interface XYZGlassBackdropView : UIView
- (void)refreshMotionIfNeeded;
@end

@interface XYZGlassCardView : UIView
@property (nonatomic, assign) CGFloat glassCornerRadius;
@property (nonatomic, assign) BOOL elevated;
@property (nonatomic, assign) BOOL paneStyle;
@property (nonatomic, assign) BOOL showRightDivider;
- (instancetype)initWithCornerRadius:(CGFloat)radius elevated:(BOOL)elevated;
- (instancetype)initPaneWithRightDivider:(BOOL)showDivider;
@end

@interface XYZGlassButton : UIButton
@property (nonatomic, assign) XYZGlassButtonStyle glassStyle;
@property (nonatomic, strong) UIColor *glassTintColor;
@property (nonatomic, assign) CGFloat glassCornerRadius;
- (instancetype)initWithGlassStyle:(XYZGlassButtonStyle)style
                         tintColor:(UIColor *)tint
                      cornerRadius:(CGFloat)radius;
- (void)triggerGlassSheen;
@end

#ifdef __cplusplus
extern "C" {
#endif

UIColor *XYZGlassAccent(void);
UIColor *XYZGlassSecondaryAccent(void);
UIColor *XYZGlassCanvasBaseColor(void);
UIFont  *XYZGlassRoundedFont(CGFloat size, UIFontWeight weight);

void XYZGlassInstallBackdrop(UIViewController *vc);
void XYZGlassConfigureNavBar(UINavigationController *nav);
void XYZGlassStyleTextField(UITextField *field, CGFloat radius);
void XYZGlassPulseImpact(UIImpactFeedbackStyle style);

XYZGlassCardView *XYZGlassMakeCard(CGFloat radius, BOOL elevated);
XYZGlassCardView *XYZGlassMakePane(BOOL showRightDivider);

XYZGlassButton *XYZGlassMakePrimaryButton(NSString *title, CGFloat height, CGFloat radius);
XYZGlassButton *XYZGlassMakeTintedButton(NSString *title, UIColor *tint, CGFloat height, CGFloat radius, CGFloat fontSize);
XYZGlassButton *XYZGlassMakeCardButton(CGFloat radius);

#ifdef __cplusplus
}
#endif

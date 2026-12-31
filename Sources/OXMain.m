#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "XYZLicenseManager.h"
#import "XYZActivationViewController.h"
#import "DMGPanelController.h"
#import "XYZRequestFilter.h"
#import "XYZI2.h"
#import "XYZSecStr.h"
#import "XYZGlassUI.h"

static UIWindow *XYZKeyWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        for (UIWindow *w in ws.windows) {
            if (w.isKeyWindow) return w;
        }
    }
    return UIApplication.sharedApplication.windows.firstObject;
}

static UIViewController *XYZTopViewController(void) {
    UIViewController *vc = XYZKeyWindow().rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if ([vc isKindOfClass:[UINavigationController class]]) {
        vc = ((UINavigationController *)vc).topViewController;
    } else if ([vc isKindOfClass:[UITabBarController class]]) {
        vc = ((UITabBarController *)vc).selectedViewController;
    }
    return vc;
}

static UIColor *XYZBrandAccent(void) {
    return XYZGlassAccent();
}

static void XYZConfigureNavBar(UINavigationController *nav) {
    XYZGlassConfigureNavBar(nav);
}

static void XYZPresentPanel(void) {
    UIViewController *top = XYZTopViewController();
    if (!top || [top isKindOfClass:[DMGPanelController class]]) return;

    DMGPanelController *panel = [DMGPanelController new];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:panel];
    XYZConfigureNavBar(nav);
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [top presentViewController:nav animated:YES completion:nil];
}

static BOOL XYZPresentActivation(void) {
    UIViewController *top = XYZTopViewController();
    if (!top) return NO;

    XYZActivationViewController *vc = [XYZActivationViewController new];
    vc.completion = ^(BOOL activated) {
        if (!activated) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            XYZPresentPanel();
        });
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    XYZConfigureNavBar(nav);
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [top presentViewController:nav animated:YES completion:nil];
    return YES;
}

static void XYZMenuTapped(void) {
    XYZLicenseMode mode = [XYZLicenseManager shared].mode;
    if (mode == XYZLicenseModeOffline || mode == XYZLicenseModeOnline) {
        XYZPresentPanel();
    } else {
        XYZPresentActivation();
    }
}

@interface XYZFloatingMenuButton : UIButton
@property (nonatomic, assign) NSUInteger fadeToken;
@property (nonatomic, strong) UIView *glassShell;
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIView *tintWash;
@property (nonatomic, strong) CAGradientLayer *topCrescent;
@property (nonatomic, strong) CAGradientLayer *rimShimmer;
@property (nonatomic, strong) CAShapeLayer *rimMask;
@property (nonatomic, strong) UILabel *glyphLabel;
@end

@implementation XYZFloatingMenuButton

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor clearColor];
        CGFloat r = frame.size.height * 0.5;
        self.layer.cornerRadius = r;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.shadowColor = XYZBrandAccent().CGColor;
        self.layer.shadowOpacity = 0.28;
        self.layer.shadowRadius = 12;
        self.layer.shadowOffset = CGSizeMake(0, 4);

        _glassShell = [[UIView alloc] initWithFrame:self.bounds];
        _glassShell.userInteractionEnabled = NO;
        _glassShell.clipsToBounds = YES;
        _glassShell.layer.cornerRadius = r;
        _glassShell.layer.cornerCurve = kCACornerCurveContinuous;
        [self addSubview:_glassShell];

        _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
        _blurView.frame = _glassShell.bounds;
        _blurView.userInteractionEnabled = NO;
        [_glassShell addSubview:_blurView];

        _tintWash = [[UIView alloc] initWithFrame:_glassShell.bounds];
        _tintWash.userInteractionEnabled = NO;
        [_glassShell addSubview:_tintWash];

        _topCrescent = [CAGradientLayer layer];
        _topCrescent.startPoint = CGPointMake(0.2, 0.0);
        _topCrescent.endPoint = CGPointMake(0.8, 1.0);
        [_glassShell.layer addSublayer:_topCrescent];

        _rimShimmer = [CAGradientLayer layer];
        _rimShimmer.startPoint = CGPointMake(0.0, 0.0);
        _rimShimmer.endPoint = CGPointMake(1.0, 1.0);
        _rimMask = [CAShapeLayer layer];
        _rimMask.fillColor = [UIColor clearColor].CGColor;
        _rimMask.strokeColor = [UIColor whiteColor].CGColor;
        _rimMask.lineWidth = 1.6;
        _rimShimmer.mask = _rimMask;
        [_glassShell.layer addSublayer:_rimShimmer];

        _glyphLabel = [[UILabel alloc] initWithFrame:self.bounds];
        _glyphLabel.userInteractionEnabled = NO;
        _glyphLabel.textAlignment = NSTextAlignmentCenter;
        _glyphLabel.font = XYZGlassRoundedFont(13.5, UIFontWeightBold);
        _glyphLabel.text = @"菜单";
        [self addSubview:_glyphLabel];

        [self applyFloatingAppearance];
        [self startAmbientShimmer];

        [self addTarget:self action:@selector(handleTap) forControlEvents:UIControlEventTouchUpInside];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        [self addGestureRecognizer:pan];
        [self scheduleIdleFade];
    }
    return self;
}

- (void)applyFloatingAppearance {
    BOOL dark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    UIColor *accent = [XYZBrandAccent() resolvedColorWithTraitCollection:self.traitCollection];
    UIColor *accent2 = [XYZGlassSecondaryAccent() resolvedColorWithTraitCollection:self.traitCollection];
    self.tintWash.backgroundColor = dark
        ? [UIColor colorWithRed:0.06 green:0.14 blue:0.18 alpha:0.36]
        : [UIColor colorWithWhite:1.0 alpha:0.46];
    self.topCrescent.colors = @[
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:(dark ? 0.34 : 0.65)].CGColor,
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.04].CGColor,
        (__bridge id)[UIColor clearColor].CGColor,
    ];
    self.rimShimmer.colors = @[
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:(dark ? 0.72 : 0.92)].CGColor,
        (__bridge id)[accent colorWithAlphaComponent:0.85].CGColor,
        (__bridge id)[accent2 colorWithAlphaComponent:0.65].CGColor,
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:(dark ? 0.55 : 0.85)].CGColor,
    ];
    self.rimShimmer.locations = @[ @0.0, @0.35, @0.70, @1.0 ];
    self.glyphLabel.textColor = XYZBrandAccent();
    self.layer.shadowColor = dark ? accent.CGColor
                                  : [UIColor colorWithRed:0.03 green:0.28 blue:0.30 alpha:1.0].CGColor;
}

- (void)startAmbientShimmer {
    if (UIAccessibilityIsReduceMotionEnabled()) {
        [self.rimShimmer removeAllAnimations];
        return;
    }
    if ([self.rimShimmer animationForKey:@"ox_rim_flow"]) return;
    CABasicAnimation *startAnim = [CABasicAnimation animationWithKeyPath:@"startPoint"];
    startAnim.fromValue = [NSValue valueWithCGPoint:CGPointMake(0.0, 0.0)];
    startAnim.toValue = [NSValue valueWithCGPoint:CGPointMake(1.0, 0.25)];
    startAnim.duration = 2.1;
    startAnim.autoreverses = YES;

    CABasicAnimation *endAnim = [CABasicAnimation animationWithKeyPath:@"endPoint"];
    endAnim.fromValue = [NSValue valueWithCGPoint:CGPointMake(1.0, 1.0)];
    endAnim.toValue = [NSValue valueWithCGPoint:CGPointMake(0.0, 0.75)];
    endAnim.duration = 2.1;
    endAnim.autoreverses = YES;

    CAAnimationGroup *grp = [CAAnimationGroup animation];
    grp.animations = @[ startAnim, endAnim ];
    grp.duration = 4.2;
    grp.repeatCount = HUGE_VALF;
    grp.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    grp.removedOnCompletion = NO;
    [self.rimShimmer addAnimation:grp forKey:@"ox_rim_flow"];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    CGFloat r = b.size.height * 0.5;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.layer.cornerRadius = r;
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:b cornerRadius:r].CGPath;
    self.glassShell.frame = b;
    self.glassShell.layer.cornerRadius = r;
    self.blurView.frame = b;
    self.tintWash.frame = b;
    self.topCrescent.frame = CGRectMake(0, 0, b.size.width, b.size.height * 0.56);
    self.rimShimmer.frame = b;
    self.rimMask.frame = b;
    self.rimMask.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(b, 0.8, 0.8) cornerRadius:MAX(0, r - 0.8)].CGPath;
    self.glyphLabel.frame = b;
    [CATransaction commit];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self startAmbientShimmer];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    [self applyFloatingAppearance];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    [UIView animateWithDuration:(highlighted ? 0.10 : 0.34)
                          delay:0
         usingSpringWithDamping:(highlighted ? 1.0 : 0.56)
          initialSpringVelocity:(highlighted ? 0.0 : 0.5)
                        options:(UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState)
                     animations:^{
        self.transform = highlighted ? CGAffineTransformMakeScale(0.90, 0.90) : CGAffineTransformIdentity;
    } completion:nil];
}

- (void)wakeUp {
    self.fadeToken += 1;
    if (self.alpha < 0.99) {
        [UIView animateWithDuration:0.18 animations:^{ self.alpha = 1.0; }];
    }
}

- (void)scheduleIdleFade {
    NSUInteger token = ++self.fadeToken;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.fadeToken != token) return;
        [UIView animateWithDuration:0.35 animations:^{ self.alpha = 0.60; }];
    });
}

- (void)handleTap {
    XYZGlassPulseImpact(UIImpactFeedbackStyleLight);
    [self wakeUp];
    [self scheduleIdleFade];
    XYZMenuTapped();
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *parent = self.superview;
    if (!parent) return;
    [self wakeUp];

    if (pan.state == UIGestureRecognizerStateBegan && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:0.16
                              delay:0
                            options:(UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState)
                         animations:^{
            self.transform = CGAffineTransformMakeScale(1.07, 1.07);
        } completion:nil];
        self.layer.shadowRadius = 18;
        self.layer.shadowOpacity = 0.38;
    }

    CGPoint delta = [pan translationInView:parent];
    [pan setTranslation:CGPointZero inView:parent];

    UIEdgeInsets safe = parent.safeAreaInsets;
    CGFloat halfW = self.bounds.size.width * 0.5;
    CGFloat halfH = self.bounds.size.height * 0.5;
    CGFloat minX = safe.left + halfW + 8;
    CGFloat maxX = parent.bounds.size.width - safe.right - halfW - 8;
    CGFloat minY = safe.top + halfH + 8;
    CGFloat maxY = parent.bounds.size.height - safe.bottom - halfH - 8;

    CGPoint c = self.center;
    c.x = MIN(MAX(c.x + delta.x, minX), maxX);
    c.y = MIN(MAX(c.y + delta.y, minY), maxY);
    self.center = c;

    if (pan.state == UIGestureRecognizerStateEnded ||
        pan.state == UIGestureRecognizerStateCancelled) {
        CGFloat snapX = (c.x < parent.bounds.size.width * 0.5) ? minX : maxX;
        XYZGlassPulseImpact(UIImpactFeedbackStyleLight);
        [UIView animateWithDuration:0.36
                              delay:0
             usingSpringWithDamping:0.68
              initialSpringVelocity:0.55
                            options:UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            self.center = CGPointMake(snapX, c.y);
            self.transform = CGAffineTransformIdentity;
            self.layer.shadowRadius = 12;
            self.layer.shadowOpacity = 0.28;
        } completion:nil];
        [self scheduleIdleFade];
    }
}

@end

static void XYZInstallFloatingButton(void) {
    static XYZFloatingMenuButton *button = nil;
    if (button) {
        [XYZKeyWindow() bringSubviewToFront:button];
        return;
    }

    UIWindow *window = XYZKeyWindow();
    if (!window) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ XYZInstallFloatingButton(); });
        return;
    }

    CGFloat topY = MAX(80, window.safeAreaInsets.top + 60);
    CGFloat leftX = window.safeAreaInsets.left + 12;
    XYZFloatingMenuButton *btn = [[XYZFloatingMenuButton alloc] initWithFrame:CGRectMake(leftX, topY, 52, 52)];
    [window addSubview:btn];
    [window bringSubviewToFront:btn];
    button = btn;
}

static void XYZAutoPromptIfNeeded(int attempts) {
    XYZLicenseMode mode = [XYZLicenseManager shared].mode;
    if (mode == XYZLicenseModeOffline || mode == XYZLicenseModeOnline) return;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults boolForKey:@"xyz_auto_prompt_done"]) return;

    if (!XYZKeyWindow()) {
        if (attempts > 0) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.75 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ XYZAutoPromptIfNeeded(attempts - 1); });
        }
        return;
    }

    if (XYZPresentActivation()) {
        [defaults setBool:YES forKey:@"xyz_auto_prompt_done"];
    } else if (attempts > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.75 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ XYZAutoPromptIfNeeded(attempts - 1); });
    }
}

__attribute__((constructor))
static void OXClientInit(void) {
    _ox_sec_deny_attach();
    _ox_sec_init_seal();
    [XYZRequestFilter install];

    dispatch_async(dispatch_get_main_queue(), ^{
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(__unused NSNotification *note) {
            XYZTraceC("ui: app active");
        }];
        [nc addObserverForName:UIApplicationWillResignActiveNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(__unused NSNotification *note) {
            XYZTraceC("ui: app resignActive");
        }];
        XYZTraceC("ui: mod loaded");
        [[XYZLicenseManager shared] startGuestTrial];
        XYZInstallFloatingButton();

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ XYZAutoPromptIfNeeded(20); });
    });
}

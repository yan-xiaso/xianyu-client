#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "XYZLicenseManager.h"
#import "XYZActivationViewController.h"
#import "DMGPanelController.h"
#import "XYZRequestFilter.h"
#import "XYZI2.h"
#import "XYZSecStr.h"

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
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:0.18 green:0.83 blue:0.75 alpha:1.0];
        }
        return [UIColor colorWithRed:0.06 green:0.46 blue:0.43 alpha:1.0];
    }];
}

static void XYZConfigureNavBar(UINavigationController *nav) {
    UINavigationBarAppearance *ap = [UINavigationBarAppearance new];
    [ap configureWithOpaqueBackground];
    ap.backgroundColor = [UIColor systemBackgroundColor];
    ap.shadowColor = [[UIColor separatorColor] colorWithAlphaComponent:0.45];
    nav.navigationBar.standardAppearance = ap;
    nav.navigationBar.scrollEdgeAppearance = ap;
    nav.navigationBar.compactAppearance = ap;
    nav.navigationBar.tintColor = XYZBrandAccent();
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
@end

@implementation XYZFloatingMenuButton

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
            if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
                return [UIColor colorWithRed:0.12 green:0.14 blue:0.15 alpha:0.92];
            }
            return [UIColor colorWithWhite:1.0 alpha:0.94];
        }];
        self.layer.cornerRadius = frame.size.height * 0.5;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 1.25;
        self.layer.borderColor = [XYZBrandAccent() colorWithAlphaComponent:0.55].CGColor;
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.16;
        self.layer.shadowRadius = 8;
        self.layer.shadowOffset = CGSizeMake(0, 3);
        self.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        [self setTitle:@"菜单" forState:UIControlStateNormal];
        [self setTitleColor:XYZBrandAccent() forState:UIControlStateNormal];

        [self addTarget:self action:@selector(handleTap) forControlEvents:UIControlEventTouchUpInside];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        [self addGestureRecognizer:pan];
        [self scheduleIdleFade];
    }
    return self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    self.layer.borderColor = [XYZBrandAccent() colorWithAlphaComponent:0.55].CGColor;
}

- (void)wakeUp {
    self.fadeToken += 1;
    if (self.alpha < 0.99) {
        [UIView animateWithDuration:0.15 animations:^{ self.alpha = 1.0; }];
    }
}

- (void)scheduleIdleFade {
    NSUInteger token = ++self.fadeToken;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || self.fadeToken != token) return;
        [UIView animateWithDuration:0.3 animations:^{ self.alpha = 0.52; }];
    });
}

- (void)handleTap {
    [self wakeUp];
    [self scheduleIdleFade];
    XYZMenuTapped();
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *parent = self.superview;
    if (!parent) return;
    [self wakeUp];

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
        [UIView animateWithDuration:0.22
                              delay:0
             usingSpringWithDamping:0.82
              initialSpringVelocity:0.3
                            options:UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            self.center = CGPointMake(snapX, c.y);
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
    XYZFloatingMenuButton *btn = [[XYZFloatingMenuButton alloc] initWithFrame:CGRectMake(leftX, topY, 48, 48)];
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

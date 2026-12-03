#import <UIKit/UIKit.h>
#import "XYZLicenseManager.h"
#import "XYZActivationViewController.h"
#import "DMGPanelController.h"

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

static void XYZPresentPanel(void) {
    UIViewController *top = XYZTopViewController();
    if (!top || [top isKindOfClass:[DMGPanelController class]]) return;

    DMGPanelController *panel = [DMGPanelController new];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:panel];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [top presentViewController:nav animated:YES completion:nil];
}

static void XYZPresentActivation(void) {
    UIViewController *top = XYZTopViewController();
    if (!top) return;

    XYZActivationViewController *vc = [XYZActivationViewController new];
    vc.completion = ^(BOOL activated) {
        if (!activated) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            XYZPresentPanel();
        });
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [top presentViewController:nav animated:YES completion:nil];
}

static void XYZMenuTapped(void) {
    if ([[XYZLicenseManager shared] hasFeature:@"itemgrant"]) {
        XYZPresentPanel();
    } else {
        XYZPresentActivation();
    }
}

static void XYZInstallFloatingButton(void) {
    static UIButton *button = nil;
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

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = CGRectMake(16, 110, 56, 56);
    btn.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.65];
    btn.layer.cornerRadius = 28;
    btn.layer.masksToBounds = YES;
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [btn setTitle:@"DMG" forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [btn addAction:[UIAction actionWithHandler:^(__kindof UIAction * _Nonnull action) {
        XYZMenuTapped();
    }] forControlEvents:UIControlEventTouchUpInside];

    [window addSubview:btn];
    [window bringSubviewToFront:btn];
    button = btn;
}

__attribute__((constructor))
static void XianYuClientInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[XYZLicenseManager shared] startGuestTrial];
        XYZInstallFloatingButton();
    });
}

#import <UIKit/UIKit.h>
#import "XYZLicenseManager.h"
#import "XYZActivationViewController.h"
#import "DMGPanelController.h"
#import "XYZRequestFilter.h"
#import "XYZI2.h"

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
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [top presentViewController:nav animated:YES completion:nil];
    return YES;
}

static void XYZMenuTapped(void) {
    XYZLicenseMode mode = [XYZLicenseManager shared].mode;
    // Guest mode may use the item panel, but the first tap should always show
    // the card UI so a user can upgrade instead of silently staying a guest.
    if (mode == XYZLicenseModeOffline || mode == XYZLicenseModeOnline) {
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
    // Install as early as possible: it must be in place before the game creates
    // its sessions, so it cannot wait for the first UI run loop turn.
    [XYZRequestFilter install];

    dispatch_async(dispatch_get_main_queue(), ^{
        // v40.0.86 observation anchors (trace only; no behaviour change).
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

        // First launch: show the card screen instead of dropping the user
        // straight into guest mode. They can still dismiss it and use the trial.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ XYZAutoPromptIfNeeded(20); });
    });
}

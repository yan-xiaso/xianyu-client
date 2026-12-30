#import "XYZActivationViewController.h"
#import "XYZLicenseManager.h"
#import "XYZVersion.h"
#import "XYZSecStr.h"
#import <QuartzCore/QuartzCore.h>

static UIColor *XYZActAccent(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:0.18 green:0.83 blue:0.75 alpha:1.0];
        }
        return [UIColor colorWithRed:0.06 green:0.46 blue:0.43 alpha:1.0];
    }];
}

@interface XYZActivationViewController ()
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIView *statusBadge;
@property (nonatomic, strong) UITextField *cardField;
@property (nonatomic, strong) UIButton *pasteButton;
@property (nonatomic, strong) UIButton *activateButton;
@property (nonatomic, strong) UIButton *guestButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@end

@implementation XYZActivationViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [NSString stringWithFormat:@"卡密授权 %@", kOXVersionString];
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                         style:UIBarButtonItemStylePlain
                                        target:self
                                        action:@selector(closeTapped)];

    UIScrollView *scroll = [UIScrollView new];
    scroll.alwaysBounceVertical = YES;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    UIView *card = [UIView new];
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 16;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 0.5;
    card.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.45].CGColor;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:card];

    UILabel *heading = [UILabel new];
    heading.text = @"授权状态";
    heading.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    heading.textColor = [UIColor labelColor];

    self.statusBadge = [UIView new];
    self.statusBadge.backgroundColor = [XYZActAccent() colorWithAlphaComponent:0.10];
    self.statusBadge.layer.cornerRadius = 10;
    self.statusBadge.layer.cornerCurve = kCACornerCurveContinuous;

    self.statusLabel = [UILabel new];
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.statusLabel.textColor = XYZActAccent();
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [self.statusBadge addSubview:self.statusLabel];
    [NSLayoutConstraint activateConstraints:@[
        [self.statusLabel.topAnchor constraintEqualToAnchor:self.statusBadge.topAnchor constant:10],
        [self.statusLabel.bottomAnchor constraintEqualToAnchor:self.statusBadge.bottomAnchor constant:-10],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:self.statusBadge.leadingAnchor constant:12],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:self.statusBadge.trailingAnchor constant:-12],
    ]];

    UILabel *fieldHint = [UILabel new];
    fieldHint.text = @"卡密编号";
    fieldHint.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    fieldHint.textColor = [UIColor secondaryLabelColor];

    self.cardField = [UITextField new];
    self.cardField.placeholder = @"请输入或粘贴卡密";
    self.cardField.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
    self.cardField.backgroundColor = [UIColor tertiarySystemFillColor];
    self.cardField.layer.cornerRadius = 10;
    self.cardField.layer.cornerCurve = kCACornerCurveContinuous;
    self.cardField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 1)];
    self.cardField.leftViewMode = UITextFieldViewModeAlways;
    self.cardField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.cardField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.cardField.clearButtonMode = UITextFieldViewModeWhileEditing;
    [self.cardField.heightAnchor constraintEqualToConstant:44].active = YES;

    self.pasteButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.pasteButton setTitle:@"粘贴" forState:UIControlStateNormal];
    [self.pasteButton setTitleColor:XYZActAccent() forState:UIControlStateNormal];
    self.pasteButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    self.pasteButton.backgroundColor = [XYZActAccent() colorWithAlphaComponent:0.12];
    self.pasteButton.layer.cornerRadius = 10;
    self.pasteButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.pasteButton.widthAnchor constraintEqualToConstant:68].active = YES;
    [self.pasteButton.heightAnchor constraintEqualToConstant:44].active = YES;
    [self.pasteButton addTarget:self action:@selector(pasteTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *inputRow = [[UIStackView alloc] initWithArrangedSubviews:@[ self.cardField, self.pasteButton ]];
    inputRow.axis = UILayoutConstraintAxisHorizontal;
    inputRow.spacing = 8;

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.hidesWhenStopped = YES;

    self.activateButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.activateButton setTitle:@"立即激活" forState:UIControlStateNormal];
    [self.activateButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.activateButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    self.activateButton.backgroundColor = XYZActAccent();
    self.activateButton.layer.cornerRadius = 11;
    self.activateButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.activateButton.heightAnchor constraintEqualToConstant:44].active = YES;
    [self.activateButton addTarget:self action:@selector(activateTapped) forControlEvents:UIControlEventTouchUpInside];

    self.guestButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.guestButton setTitle:@"游客体验" forState:UIControlStateNormal];
    [self.guestButton setTitleColor:XYZActAccent() forState:UIControlStateNormal];
    self.guestButton.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    self.guestButton.backgroundColor = [XYZActAccent() colorWithAlphaComponent:0.10];
    self.guestButton.layer.cornerRadius = 11;
    self.guestButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.guestButton.heightAnchor constraintEqualToConstant:42].active = YES;
    [self.guestButton addTarget:self action:@selector(guestTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        heading,
        self.statusBadge,
        fieldHint,
        inputRow,
        self.spinner,
        self.activateButton,
        self.guestButton,
    ]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    [stack setCustomSpacing:6 afterView:fieldHint];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    NSLayoutConstraint *cardWidth = [card.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32];
    cardWidth.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.contentLayoutGuide.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],

        [card.centerXAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.centerXAnchor],
        cardWidth,
        [card.widthAnchor constraintLessThanOrEqualToConstant:440],
        [card.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:24],
        [card.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-24],

        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:20],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-20],
    ]];

    [self refreshStatus];
}

- (void)refreshStatus {
    XYZLicenseManager *lm = [XYZLicenseManager shared];
    switch (lm.mode) {
        case XYZLicenseModeOnline:
            self.statusLabel.text = @"在线授权已激活";
            break;
        case XYZLicenseModeOffline:
            self.statusLabel.text = [NSString stringWithFormat:@"许可证有效 · %@", lm.licenseRemainingDescription];
            break;
        case XYZLicenseModeGuest:
            self.statusLabel.text = [NSString stringWithFormat:@"游客体验中 · 剩余 %@", lm.guestRemainingDescription];
            break;
        default:
            self.statusLabel.text = @"未授权 · 请输入卡密激活，或先使用游客体验";
            break;
    }
}

- (void)activateTapped {
    NSString *card = [self.cardField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (card.length == 0) { [self alert:@"请输入卡密"]; return; }

    NSString *server = [XYZLicenseManager serverURL];
    if (server.length == 0) { [self finishWithError:@"授权服务未配置"]; return; }

    self.activateButton.enabled = NO;
    [self.spinner startAnimating];
    self.statusLabel.text = @"正在验证卡密…";

    NSString *normalized = [server hasSuffix:@"/"] ? server : [server stringByAppendingString:@"/"];
    NSURL *base = [NSURL URLWithString:normalized];
    NSURL *url = [base URLByAppendingPathComponent:OXS_API_RDM()];
    if (!url) { [self finishWithError:@"服务器地址无效"]; return; }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 15;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    NSDictionary *body = @{
        @"card": [card uppercaseString],
        @"device_id": [[XYZLicenseManager shared] stableDeviceID],
        @"version": @"1.0.0",
    };
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];

    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            if (error) { [self finishWithError:error.localizedDescription]; return; }

            NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
            NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
            if (http.statusCode != 200) {
                NSString *msg = json[@"message"] ?: @"兑换失败";
                NSString *code = json[@"code"] ?: @"";
                [self finishWithError:code.length ? [NSString stringWithFormat:@"%@：%@", code, msg] : msg];
                return;
            }
            NSString *token = json[@"license"];
            if (![token isKindOfClass:[NSString class]] || token.length == 0) {
                [self finishWithError:@"服务器未返回有效许可证"];
                return;
            }

            NSError *licErr = nil;
            if (![[XYZLicenseManager shared] installOfflineLicense:token error:&licErr]) {
                [self finishWithError:licErr.localizedDescription ?: @"许可证无效"];
                return;
            }

            [self.spinner stopAnimating];
            self.activateButton.enabled = YES;
            self.statusLabel.text = @"已激活";
            XYZActivationCompletion completion = self.completion;
            [self dismissViewControllerAnimated:YES completion:^{
                if (completion) completion(YES);
            }];
        });
    }];
    [task resume];
}

- (void)finishWithError:(NSString *)message {
    [self.spinner stopAnimating];
    self.activateButton.enabled = YES;
    self.statusLabel.text = @"未授权";
    [self alert:message];
    [self refreshStatus];
}

- (void)pasteTapped {
    NSString *text = [UIPasteboard generalPasteboard].string;
    if (text.length == 0) {
        [self alert:@"剪贴板为空"];
        return;
    }

    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    for (NSString *prefix in @[ @"OX-", @"XY-" ]) {
        NSRange range = [text rangeOfString:prefix options:NSCaseInsensitiveSearch];
        if (range.location != NSNotFound) {
            text = [text substringFromIndex:range.location];
            break;
        }
    }

    self.cardField.text = text.uppercaseString;
}

- (void)guestTapped {
    XYZActivationCompletion completion = self.completion;
    [self dismissViewControllerAnimated:YES completion:^{
        if (completion) completion(YES);
    }];
}

- (void)closeTapped {
    XYZActivationCompletion completion = self.completion;
    [self dismissViewControllerAnimated:YES completion:^{
        if (completion) completion(NO);
    }];
}

- (void)alert:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"提示"
                                                               message:message
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end

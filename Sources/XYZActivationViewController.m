#import "XYZActivationViewController.h"
#import "XYZLicenseManager.h"
#import "XYZVersion.h"

@interface XYZActivationViewController ()
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UITextField *cardField;
@property (nonatomic, strong) UIButton *pasteButton;
@property (nonatomic, strong) UIButton *activateButton;
@property (nonatomic, strong) UIButton *guestButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@end

@implementation XYZActivationViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [NSString stringWithFormat:@"授权 %@", kOXVersionString];
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    self.statusLabel = [UILabel new];
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.font = [UIFont systemFontOfSize:14];
    self.statusLabel.textColor = [UIColor secondaryLabelColor];

    self.cardField = [UITextField new];
    self.cardField.placeholder = @"OX-XXXX-XXXX-XXXX-XXXX";
    self.cardField.borderStyle = UITextBorderStyleRoundedRect;
    self.cardField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.cardField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.cardField.clearButtonMode = UITextFieldViewModeWhileEditing;

    // Games often override the edit menu, so long-press paste may not appear.
    self.pasteButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.pasteButton setTitle:@"从剪贴板粘贴" forState:UIControlStateNormal];
    [self.pasteButton addTarget:self action:@selector(pasteTapped) forControlEvents:UIControlEventTouchUpInside];

    self.activateButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.activateButton setTitle:@"兑换并激活" forState:UIControlStateNormal];
    [self.activateButton addTarget:self action:@selector(activateTapped) forControlEvents:UIControlEventTouchUpInside];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.hidesWhenStopped = YES;

    self.guestButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.guestButton setTitle:@"游客体验" forState:UIControlStateNormal];
    [self.guestButton addTarget:self action:@selector(guestTapped) forControlEvents:UIControlEventTouchUpInside];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setTitle:@"关闭" forState:UIControlStateNormal];
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.statusLabel,
        [self labelWithText:@"卡密"],
        self.cardField,
        self.pasteButton,
        self.spinner,
        self.activateButton,
        self.guestButton,
        close,
    ]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:20],
    ]];

    [self refreshStatus];
}

- (UILabel *)labelWithText:(NSString *)text {
    UILabel *l = [UILabel new];
    l.text = text;
    l.font = [UIFont systemFontOfSize:12];
    l.textColor = [UIColor secondaryLabelColor];
    return l;
}

- (void)refreshStatus {
    XYZLicenseManager *lm = [XYZLicenseManager shared];
    switch (lm.mode) {
        case XYZLicenseModeOnline:
            self.statusLabel.text = @"在线授权：已激活";
            break;
        case XYZLicenseModeOffline:
            self.statusLabel.text = [NSString stringWithFormat:@"离线许可证：%@", lm.licenseRemainingDescription];
            break;
        case XYZLicenseModeGuest:
            self.statusLabel.text = [NSString stringWithFormat:@"游客体验：剩余 %@", lm.guestRemainingDescription];
            break;
        default:
            self.statusLabel.text = @"未授权：请输入卡密，或开始游客体验";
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
    self.statusLabel.text = @"兑换中…";

    NSString *normalized = [server hasSuffix:@"/"] ? server : [server stringByAppendingString:@"/"];
    NSURL *base = [NSURL URLWithString:normalized];
    NSURL *url = [base URLByAppendingPathComponent:@"api/redeem"];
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
                [self finishWithError:[NSString stringWithFormat:@"%@ %@", code, msg]];
                return;
            }
            NSString *token = json[@"license"];
            if (![token isKindOfClass:[NSString class]] || token.length == 0) {
                [self finishWithError:@"服务器未返回 license"];
                return;
            }

            NSError *licErr = nil;
            if (![[XYZLicenseManager shared] installOfflineLicense:token error:&licErr]) {
                [self finishWithError:licErr.localizedDescription ?: @"license 无效"];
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

    // Tolerate messages like "卡密：OX-XXXX-..." by cutting at the first code prefix.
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
    // Always enter the panel. If the 2-hour trial is over, the panel shows
    // "剩余 已结束" and grants are refused there.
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
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end

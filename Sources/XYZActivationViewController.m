#import "XYZActivationViewController.h"
#import "XYZLicenseManager.h"

static NSString *const kXYZServerKey = @"xyz_server_url";

// The endpoint is stored XOR-masked so `strings` on the dylib does not reveal
// it. This raises the bar; it is not secrecy (any client-side address can be
// recovered by a determined reverse engineer).
static NSString *XYZServerURL(void) {
    static NSString *url;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        static const uint8_t enc[] = {
            0x35, 0x91, 0x26, 0xfd, 0xdb, 0x1c, 0x83, 0x3e, 0xca, 0xa5,
            0x04, 0xda, 0x3e, 0x66, 0xbd, 0x46, 0xd8, 0xfb, 0x41, 0xd3,
        };
        static const uint8_t key[] = { 0x5A, 0xC3, 0x17, 0xE9, 0x2B, 0x84, 0x6D, 0xF1 };
        uint8_t buf[sizeof(enc)];
        for (size_t i = 0; i < sizeof(enc); i++) {
            buf[i] = (uint8_t)(enc[i] ^ key[i % sizeof(key)] ^ (uint8_t)((i * 31 + 7) & 0xFF));
        }
        url = [[NSString alloc] initWithBytes:buf length:sizeof(buf) encoding:NSUTF8StringEncoding] ?: @"";
    });
    return url;
}

@interface XYZActivationViewController ()
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UITextField *serverField;
@property (nonatomic, strong) UITextField *cardField;
@property (nonatomic, strong) UIButton *activateButton;
@property (nonatomic, strong) UIButton *guestButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@end

@implementation XYZActivationViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"授权";
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    self.statusLabel = [UILabel new];
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.font = [UIFont systemFontOfSize:14];
    self.statusLabel.textColor = [UIColor secondaryLabelColor];

    NSString *defaultServer = XYZServerURL();
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *storedServer = [defaults stringForKey:kXYZServerKey];
    if (![defaults boolForKey:@"xyz_server_migrated_v2"]) {
        // Drop any hostname persisted by a previous build, once.
        storedServer = defaultServer;
        [defaults setObject:storedServer forKey:kXYZServerKey];
        [defaults setBool:YES forKey:@"xyz_server_migrated_v2"];
    } else if (storedServer.length == 0) {
        storedServer = defaultServer;
    }

    self.serverField = [UITextField new];
    self.serverField.placeholder = defaultServer;
    self.serverField.borderStyle = UITextBorderStyleRoundedRect;
    self.serverField.keyboardType = UIKeyboardTypeURL;
    self.serverField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.serverField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.serverField.text = storedServer.length ? storedServer : defaultServer;

    self.cardField = [UITextField new];
    self.cardField.placeholder = @"OX-XXXX-XXXX-XXXX-XXXX";
    self.cardField.borderStyle = UITextBorderStyleRoundedRect;
    self.cardField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.cardField.autocorrectionType = UITextAutocorrectionTypeNo;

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
        [self labelWithText:@"服务器"],
        self.serverField,
        [self labelWithText:@"卡密"],
        self.cardField,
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
            self.statusLabel.text = @"离线许可证：已激活";
            break;
        case XYZLicenseModeGuest:
            self.statusLabel.text = [NSString stringWithFormat:@"游客体验：剩余 %ld 天", (long)lm.guestDaysRemaining];
            break;
        default:
            self.statusLabel.text = @"未授权：请输入卡密，或开始游客体验";
            break;
    }
}

- (void)activateTapped {
    NSString *card = [self.cardField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *server = [self.serverField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (card.length == 0) { [self alert:@"请输入卡密"]; return; }
    if (server.length == 0) { server = XYZServerURL(); }

    [[NSUserDefaults standardUserDefaults] setObject:server forKey:kXYZServerKey];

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
            if (self.completion) self.completion(YES);
            [self dismissViewControllerAnimated:YES completion:nil];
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

- (void)guestTapped {
    NSInteger days = [[XYZLicenseManager shared] guestDaysRemaining];
    if (days <= 0) { [self alert:@"游客体验已结束，请输入卡密"]; return; }
    if (self.completion) self.completion(YES);
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)closeTapped {
    if (self.completion) self.completion(NO);
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)alert:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"提示"
                                                               message:message
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end

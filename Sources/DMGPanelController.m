#import "DMGPanelController.h"
#import "IL2CPPBridge.h"
#import "XYZLicenseManager.h"
#import "XYZActivationViewController.h"

@interface UITextViewController : UIViewController
- (instancetype)initWithText:(NSString *)text title:(NSString *)title;
@end

@interface DMGPanelController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
@end

@implementation DMGPanelController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"物品面板";
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    self.items = @[
        @{@"id": @1,  @"name": @"钻石"},
        @{@"id": @2,  @"name": @"金币"},
        @{@"id": @3,  @"name": @"体力"},
        @{@"id": @4,  @"name": @"普通奥特核心"},
        @{@"id": @5,  @"name": @"优质奥特核心"},
        @{@"id": @6,  @"name": @"强化奥特核心"},
        @{@"id": @7,  @"name": @"超级奥特核心"},
        @{@"id": @8,  @"name": @"传说奥特核心"},
        @{@"id": @9,  @"name": @"低级体力回复器"},
        @{@"id": @10, @"name": @"高级体力回复器"},
        @{@"id": @11, @"name": @"2星进阶卷"},
        @{@"id": @12, @"name": @"3星进阶卷"},
    ];

    self.table = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.table];

    self.statusLabel = [UILabel new];
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.font = [UIFont systemFontOfSize:12];
    self.statusLabel.textColor = [UIColor secondaryLabelColor];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    CGRect headerRect = CGRectMake(0, 0, self.view.bounds.size.width, 56);
    UIView *header = [[UIView alloc] initWithFrame:headerRect];
    self.statusLabel.frame = CGRectInset(headerRect, 12, 8);
    [header addSubview:self.statusLabel];
    self.table.tableHeaderView = header;

    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(closeTapped)];
    UIBarButtonItem *licenseItem =
        [[UIBarButtonItem alloc] initWithTitle:@"授权" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(licenseTapped)];
    UIBarButtonItem *diagItem =
        [[UIBarButtonItem alloc] initWithTitle:@"诊断" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(diagnosticsTapped)];
    self.navigationItem.rightBarButtonItems = @[ diagItem, licenseItem ];
    [self refreshStatus];
}

- (void)refreshStatus {
    XYZLicenseManager *lm = [XYZLicenseManager shared];
    NSString *mode = @"未授权";
    if (lm.mode == XYZLicenseModeOffline) mode = @"离线许可证";
    else if (lm.mode == XYZLicenseModeOnline) mode = @"在线授权";
    else if (lm.mode == XYZLicenseModeGuest) mode = [NSString stringWithFormat:@"游客（剩余 %ld 天）", (long)lm.guestDaysRemaining];
    self.statusLabel.text = [NSString stringWithFormat:@"授权：%@    IL2CPP：%@",
                             mode, [IL2CPPBridge isAvailable] ? @"就绪" : @"不可用"];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)licenseTapped {
    XYZActivationViewController *vc = [XYZActivationViewController new];
    __weak typeof(self) weakSelf = self;
    vc.completion = ^(BOOL activated) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf refreshStatus];
        });
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)diagnosticsTapped {
    NSString *text = [IL2CPPBridge diagnostics];
    UITextViewController *vc = [[UITextViewController alloc] initWithText:text title:@"IL2CPP 诊断"];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [self presentViewController:nav animated:YES completion:nil];
}

#pragma mark - UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"cell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
    NSDictionary *item = self.items[indexPath.row];
    cell.textLabel.text = item[@"name"];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"ID %@", item[@"id"]];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *item = self.items[indexPath.row];

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:item[@"name"]
                                                               message:@"输入数量"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"1";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"发放" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        int amount = MAX(1, [ac.textFields.firstObject.text intValue]);
        NSError *err = nil;
        BOOL ok = [IL2CPPBridge grantItemID:[item[@"id"] intValue]
                                     amount:amount
                                    quality:1
                                 outputType:0
                                      error:&err];
        [weakSelf showResult:ok message:err.localizedDescription];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)showResult:(BOOL)ok message:(NSString *)message {
    NSString *title = ok ? @"已调用" : @"失败";
    NSString *msg = ok
        ? [NSString stringWithFormat:@"%@\n是否到账请回游戏内确认。", [IL2CPPBridge lastGrantSummary]]
        : (message ?: @"未知错误");
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                               message:msg
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end

#pragma mark - simple text viewer

@implementation UITextViewController {
    NSString *_text;
}

- (instancetype)initWithText:(NSString *)text title:(NSString *)title {
    if ((self = [super init])) {
        _text = [text copy];
        self.title = title;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    UITextView *tv = [[UITextView alloc] initWithFrame:self.view.bounds];
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tv.editable = NO;
    tv.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    tv.text = _text;
    [self.view addSubview:tv];

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(closeTapped)];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

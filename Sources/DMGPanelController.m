#import "DMGPanelController.h"
#import "IL2CPPBridge.h"
#import "XYZItemTable.h"
#import "XYZLicenseManager.h"
#import "XYZActivationViewController.h"
#import "XYZVersion.h"

@interface UITextViewController : UIViewController
- (instancetype)initWithText:(NSString *)text title:(NSString *)title;
@end

@interface DMGPanelController () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, copy) NSArray<NSDictionary *> *allItems;
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
@end

@implementation DMGPanelController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [NSString stringWithFormat:@"物品面板 %@", kOXVersionString];
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    self.allItems = XYZAllItems();
    self.items = self.allItems;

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

    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectZero];
    self.searchBar.delegate = self;
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.placeholder = @"搜索名称，或输入 ID";

    CGFloat width = self.view.bounds.size.width;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 112)];
    self.statusLabel.frame = CGRectMake(12, 4, width - 24, 40);
    self.searchBar.frame = CGRectMake(0, 44, width, 56);
    [header addSubview:self.statusLabel];
    [header addSubview:self.searchBar];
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
    UIBarButtonItem *byIDItem =
        [[UIBarButtonItem alloc] initWithTitle:@"按ID" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(byIDTapped)];
    self.navigationItem.rightBarButtonItems = @[ diagItem, licenseItem, byIDItem ];
    [self refreshStatus];
}

- (void)refreshStatus {
    XYZLicenseManager *lm = [XYZLicenseManager shared];
    NSString *mode = @"未授权";
    if (lm.mode == XYZLicenseModeOffline) mode = [NSString stringWithFormat:@"离线（%@）", lm.licenseRemainingDescription];
    else if (lm.mode == XYZLicenseModeOnline) mode = @"在线授权";
    else if (lm.mode == XYZLicenseModeGuest) mode = [NSString stringWithFormat:@"游客（剩余 %@）", lm.guestRemainingDescription];
    NSString *online = [XYZLicenseManager shared].hasFreshOnlineCheck ? @"正常" : @"需联网";
    self.statusLabel.text = [NSString stringWithFormat:@"授权：%@    联网：%@    IL2CPP：%@",
                             mode, online, [IL2CPPBridge isAvailable] ? @"就绪" : @"不可用"];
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

- (void)byIDTapped {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"按 ID 发放"
                                                               message:@"输入物品 ID 和数量"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"物品 ID";
        tf.keyboardType = UIKeyboardTypeNumberPad;
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"数量";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"1";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"品质（装备可试 0/1/5）";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"0";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"发放" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        int itemID = [ac.textFields[0].text intValue];
        int amount = MAX(1, [ac.textFields[1].text intValue]);
        int quality = MAX(0, [ac.textFields[2].text intValue]);
        if (itemID <= 0) return;
        if (![IL2CPPBridge isItemIDSupported:itemID]) {
            [weakSelf showResult:NO message:@"该物品不在当前游戏版本（40.0.1）中，发放会卡死。请选择 ID < 6301 的物品，或更新游戏版本。"];
            return;
        }
        if (![[XYZLicenseManager shared] hasFreshOnlineCheck]) {
            [weakSelf showResult:NO message:@"已离线超过 10 分钟，请先联网验证后再使用。"];
            return;
        }
        if (![[XYZLicenseManager shared] canGrantItemID:itemID]) {
            [weakSelf showResult:NO message:@"游客模式仅支持金币（ID 2），请先激活卡密后再使用完整物品。"];
            return;
        }
        [IL2CPPBridge grantItemID:itemID
                           amount:amount
                          quality:quality
                       outputType:0
                       completion:^(BOOL ok, NSError *error) {
            [weakSelf showResult:ok message:error.localizedDescription];
        }];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    NSString *query = [searchText stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (query.length == 0) {
        self.items = self.allItems;
    } else {
        NSMutableArray<NSDictionary *> *filtered = [NSMutableArray array];
        NSString *lower = query.lowercaseString;
        for (NSDictionary *item in self.allItems) {
            NSString *name = item[@"name"];
            NSString *idText = [item[@"id"] stringValue];
            if ([name.lowercaseString containsString:lower] || [idText hasPrefix:query]) {
                [filtered addObject:item];
            }
        }
        self.items = filtered;
    }
    [self.table reloadData];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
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
    int itemID = [item[@"id"] intValue];
    BOOL supported = [IL2CPPBridge isItemIDSupported:itemID];
    cell.textLabel.text = item[@"name"];
    cell.textLabel.textColor = supported ? [UIColor labelColor] : [UIColor tertiaryLabelColor];
    cell.detailTextLabel.text = supported
        ? [NSString stringWithFormat:@"ID %d", itemID]
        : [NSString stringWithFormat:@"ID %d · 当前版本不支持", itemID];
    cell.accessoryType = supported ? UITableViewCellAccessoryDisclosureIndicator
                                   : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *item = self.items[indexPath.row];
    int itemID = [item[@"id"] intValue];

    if (![IL2CPPBridge isItemIDSupported:itemID]) {
        [self showResult:NO message:@"该物品不在当前游戏版本（40.0.1）中，发放会卡死。请选择 ID < 6301 的物品，或更新游戏版本。"];
        return;
    }
    if (![[XYZLicenseManager shared] hasFreshOnlineCheck]) {
        [self showResult:NO message:@"已离线超过 10 分钟，请先联网验证后再使用。"];
        return;
    }
    if (![[XYZLicenseManager shared] canGrantItemID:itemID]) {
        [self showResult:NO message:@"游客模式仅支持金币（ID 2），请先激活卡密后再使用完整物品。"];
        return;
    }

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:item[@"name"]
                                                               message:@"输入数量与品质（装备可试 0/1/5）"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"数量";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"1";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"品质";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"0";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"发放" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        int amount = MAX(1, [ac.textFields[0].text intValue]);
        int quality = MAX(0, [ac.textFields[1].text intValue]);
        [IL2CPPBridge grantItemID:[item[@"id"] intValue]
                           amount:amount
                          quality:quality
                       outputType:0
                       completion:^(BOOL ok, NSError *error) {
            [weakSelf showResult:ok message:error.localizedDescription];
        }];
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

#import "XYZFeaturesViewController.h"
#import "XYZAdvanced.h"
#import "XYZRequestFilter.h"
#import "XYZVersion.h"
#import <errno.h>
#import <math.h>

#pragma mark - Text viewer

@interface XYZFeatureTextViewController : UIViewController
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *textTitle;
- (void)copyTapped;
@end

@implementation XYZFeatureTextViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.textTitle ?: @"诊断";
    self.view.backgroundColor = [UIColor systemBackgroundColor];

    UITextView *tv = [UITextView new];
    tv.editable = NO;
    tv.alwaysBounceVertical = YES;
    tv.font = [UIFont fontWithName:@"Menlo" size:11] ?: [UIFont systemFontOfSize:11];
    tv.text = self.text;
    tv.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:tv];
    [NSLayoutConstraint activateConstraints:@[
        [tv.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [tv.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [tv.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [tv.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"复制" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(copyTapped)];
}

- (void)copyTapped {
    UIPasteboard.generalPasteboard.string = self.text ?: @"";
}

@end

#pragma mark - Equipment list + single-item edit (M1b-1)

static NSArray<NSString *> *XYZEquipAttrList(void) {
    return @[@"HP", @"Attack", @"PhysicsDefense", @"MagicDefense", @"Dodge", @"IgnoreDefense",
             @"CritChance", @"ColdDown", @"AntiPd", @"AntiMd", @"AntiCri", @"HitRate",
             @"AntiIgoD", @"AntiCriDmg",
             @"HPInc", @"AttackInc", @"ClearInc", @"PhysicsDefenseInc", @"MagicDefenseInc",
             @"DodgeInc", @"IgnoreDefenseInc", @"CritChanceInc", @"ColdDownInc"];
}

static NSString *XYZEFormatAttrValue(float v) {
    if (fabsf(v - roundf(v)) < 1e-4f && fabsf(v) < 1e9f)
        return [NSString stringWithFormat:@"%.0f", v];
    return [NSString stringWithFormat:@"%.4f", v];
}

static BOOL XYZEParseFloatInput(NSString *text, float *out) {
    NSString *t = [text stringByTrimmingCharactersInSet:
                   [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (t.length == 0) return NO;
    // Accept both '.' and ',' decimal separators from regional keyboards.
    t = [t stringByReplacingOccurrencesOfString:@"," withString:@"."];
    const char *cs = t.UTF8String;
    char *end = NULL;
    errno = 0;
    double d = strtod(cs, &end);
    if (errno != 0 || end == cs || !end || *end != '\0') return NO;
    if (!isfinite(d) || d < 0.0 || d > 1e9) return NO;
    float f = (float)d;
    if (!isfinite(f)) return NO;
    if (f == 0.0f) f = 0.0f; // normalise -0.0
    if (out) *out = f;
    return YES;
}

@interface XYZEquipmentEditViewController : UITableViewController
@property (nonatomic, assign) NSInteger index;
@property (nonatomic, assign) int64_t uniqueId;
@property (nonatomic, strong) NSDictionary *info;
@property (nonatomic, strong) NSArray<NSString *> *attrNames;
@property (nonatomic, copy) NSString *loadMessage;
@end

@implementation XYZEquipmentEditViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"装备编辑";
    self.attrNames = XYZEquipAttrList();
    self.tableView.tableFooterView = [UIView new];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"刷新" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(refreshTapped)];
    [self reloadInfo];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self reloadInfo];
}

- (void)refreshTapped {
    [self reloadInfo];
}

- (void)reloadInfo {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSDictionary *inf = [XYZAdvanced equipmentEditInfoAtIndex:weakSelf.index];
        if (!inf || [inf[@"uniqueId"] longLongValue] != weakSelf.uniqueId) {
            weakSelf.info = nil;
            weakSelf.loadMessage = @"装备已变化，请返回列表刷新";
        } else {
            weakSelf.info = inf;
            weakSelf.loadMessage = nil;
        }
        [weakSelf.tableView reloadData];
    });
}

- (BOOL)editableReady {
    return [self.info[@"editable"] boolValue];
}

- (BOOL)attrWritable:(NSString *)an {
    return [self.info[@"editable"] boolValue] && [self.info[@"attrWritable"][an] boolValue];
}

- (void)alertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)reportResult:(BOOL)ok error:(NSError *)error success:(NSString *)success {
    if (ok) [self alertTitle:@"完成" message:success ?: @"已修改"];
    else [self alertTitle:@"未修改" message:error.localizedDescription ?: @"操作失败"];
    [self reloadInfo];
}

- (void)applyChanges:(NSDictionary<NSString *, NSNumber *> *)changes {
    NSError *error = nil;
    BOOL ok = [XYZAdvanced applyEquipmentAtIndex:self.index
                                expectedUniqueId:self.uniqueId
                                         changes:changes
                                           error:&error];
    [self reportResult:ok error:error success:@"已写入并保存"];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.info ? 2 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (!self.info) return nil;
    return section == 0 ? @"装备" : @"属性（点击修改）";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (!self.info) return self.loadMessage;
    if (section != 1) return nil;
    if (![self.info[@"editable"] boolValue])
        return @"已穿戴装备仅可查看，不能修改（请先卸下）；归属异常（belongTo≠0）同样不可修改";
    if (![self.info[@"calibrationOK"] boolValue])
        return [NSString stringWithFormat:
            @"浮点写入标定通过 %@/%@（未通过的属性行不可修改，其余属性与等级仍可改）：%@\n写入需联网验证有效（10 分钟内）；写入前自动备份",
            self.info[@"calibrationPassed"], self.info[@"calibrationTotal"],
            self.info[@"calibrationReason"] ?: @"未知原因"];
    return @"只改未穿戴装备；写入需联网验证有效（10 分钟内）；写入前自动备份到 Documents/OXBackups/equipment-edit-v0113.json";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!self.info) return 1;
    if (section == 0) return 3;
    return self.attrNames.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"XYZEquipEditCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
    }
    cell.textLabel.text = nil;
    cell.detailTextLabel.text = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.textLabel.textColor = [UIColor labelColor];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    if (!self.info) {
        cell.textLabel.text = self.loadMessage ?: @"读取中…";
        return cell;
    }
    BOOL editable = [self.info[@"editable"] boolValue];
    BOOL canEdit = editable;
    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            cell.textLabel.text = [NSString stringWithFormat:@"%@  (ID %@)",
                                   self.info[@"name"], self.info[@"id"]];
            cell.detailTextLabel.text = [NSString stringWithFormat:
                @"UniqueId %@ · Lv %@/%@ · 品质 %@ · %@",
                self.info[@"uniqueId"], self.info[@"level"], self.info[@"levelMax"],
                self.info[@"quality"], [self.info[@"isEquip"] intValue] ? @"已穿戴" : @"未穿戴"];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"浮点写入标定";
            BOOL ok = [self.info[@"calibrationOK"] boolValue];
            cell.detailTextLabel.text = ok
                ? [NSString stringWithFormat:@"通过 %@/%@", self.info[@"calibrationPassed"], self.info[@"calibrationTotal"]]
                : [NSString stringWithFormat:@"失败 %@/%@：%@", self.info[@"calibrationPassed"],
                   self.info[@"calibrationTotal"], self.info[@"calibrationReason"] ?: @"?"];
            cell.textLabel.textColor = ok ? [UIColor labelColor] : [UIColor systemRedColor];
        } else {
            BOOL atMax = [self.info[@"level"] intValue] == [self.info[@"levelMax"] intValue];
            cell.textLabel.text = [NSString stringWithFormat:@"等级设为满级 (Lv %@)", self.info[@"levelMax"]];
            cell.textLabel.textColor = canEdit ? [UIColor systemBlueColor] : [UIColor tertiaryLabelColor];
            cell.detailTextLabel.text = !editable ? @"已穿戴，不可修改"
                                       : atMax ? @"已是满级" : @"";
        }
        return cell;
    }
    NSString *an = self.attrNames[indexPath.row];
    float v = [self.info[@"attrs"][an] floatValue];
    BOOL w = [self attrWritable:an];
    cell.textLabel.text = an;
    cell.detailTextLabel.text = XYZEFormatAttrValue(v);
    cell.textLabel.textColor = w ? [UIColor labelColor] : [UIColor tertiaryLabelColor];
    if (w) cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (!self.info) return;
    if (indexPath.section == 0) {
        if (indexPath.row == 1) {
            [self alertTitle:@"浮点写入标定"
                      message:[NSString stringWithFormat:@"%@/%@%@%@",
                               self.info[@"calibrationPassed"], self.info[@"calibrationTotal"],
                               [self.info[@"calibrationReason"] length] ? @"\n" : @"",
                               self.info[@"calibrationReason"] ?: @""]];
            return;
        }
        if (indexPath.row == 2) {
            if (![self editableReady]) return;
            int32_t lv = [self.info[@"level"] intValue];
            int32_t lmx = [self.info[@"levelMax"] intValue];
            if (lv == lmx) {
                [self alertTitle:@"等级设为满级" message:@"已经是满级了"];
                return;
            }
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"等级设为满级"
                message:[NSString stringWithFormat:@"把等级从 %d 改为 %d？", lv, lmx]
                preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
            __weak typeof(self) weakSelf = self;
            [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive
                handler:^(UIAlertAction *a) {
                    [weakSelf applyChanges:@{@"Level": @(lmx)}];
                }]];
            [self presentViewController:ac animated:YES completion:nil];
            return;
        }
        return;
    }
    if (![self editableReady]) {
        [self alertTitle:@"不可修改" message:@"已穿戴或归属异常的装备不能修改"];
        return;
    }
    NSString *an = self.attrNames[indexPath.row];
    if (![self attrWritable:an]) {
        [self alertTitle:@"该属性不可修改"
                  message:[NSString stringWithFormat:@"写入模型标定未通过：%@",
                           self.info[@"calibrationReason"] ?: @"?"]];
        return;
    }
    float cur = [self.info[@"attrs"][an] floatValue];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:an
        message:@"输入新数值（0 到 1e9，有限数）"
        preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"数值";
        tf.keyboardType = UIKeyboardTypeDecimalPad;
        tf.text = [NSString stringWithFormat:@"%.4f", cur];
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"应用" style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *a) {
            NSString *text = ac.textFields.firstObject.text ?: @"";
            float nv = 0;
            if (!XYZEParseFloatInput(text, &nv)) {
                [weakSelf alertTitle:@"数值非法" message:@"请输入 0 到 1e9 的有限数字（不能是 NaN/Inf）"];
                return;
            }
            [weakSelf applyChanges:@{an: @(nv)}];
        }]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end

@interface XYZEquipmentListViewController : UITableViewController
@property (nonatomic, strong) NSArray<NSDictionary *> *items;
@end

@implementation XYZEquipmentListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"装备列表";
    self.items = @[];
    self.tableView.tableFooterView = [UIView new];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"刷新" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(refreshTapped)];
    [self reloadEquipments];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self reloadEquipments];
}

- (void)refreshTapped {
    [self reloadEquipments];
}

- (void)reloadEquipments {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        weakSelf.items = [XYZAdvanced loadEquipments];
        [weakSelf.tableView reloadData];
    });
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"XYZEquipmentCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
    }
    NSDictionary *it = self.items[indexPath.row];
    cell.textLabel.text = [NSString stringWithFormat:@"%@  Lv %@/%@  (ID %@)",
                           it[@"name"], it[@"level"], it[@"levelMax"], it[@"id"]];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"UniqueId %@ · 部位 %@ · 品质 %@ · %@ · 点击修改",
                                 it[@"uniqueId"], it[@"part"], it[@"quality"],
                                 [it[@"isEquip"] intValue] ? @"已穿戴" : @"未穿戴"];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *it = self.items[indexPath.row];
    XYZEquipmentEditViewController *vc = [XYZEquipmentEditViewController new];
    vc.index = [it[@"index"] integerValue];
    vc.uniqueId = [it[@"uniqueId"] longLongValue];
    [self.navigationController pushViewController:vc animated:YES];
}

@end

#pragma mark - Features

@interface XYZFeaturesViewController ()
@property (nonatomic, strong) NSArray<NSDictionary *> *roles;
@property (nonatomic, copy) NSString *status;

- (void)refreshRoles;
- (void)editRole:(NSDictionary *)role;
- (void)confirmAllRoles;
- (void)promptRename;
- (void)confirmUnlockStages;
- (void)confirmDirectWin;
- (void)confirmMaxTreasury;
- (void)promptBadgeLevel;
- (void)confirmMaxBadges;
- (void)confirmMaxEquipment;
- (void)showEquipmentList;
- (void)promptVIP;
- (void)showDiagnostics;
- (void)showTraceLog;
- (void)reportResult:(BOOL)ok error:(NSError *)error success:(NSString *)success;
- (void)alertTitle:(NSString *)title message:(NSString *)message;
- (void)closeTapped;
@end

@implementation XYZFeaturesViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [NSString stringWithFormat:@"高级功能 %@", kOXVersionString];
    self.roles = @[];
    self.status = @"读取中…";
    self.tableView.tableFooterView = [UIView new];

    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(closeTapped)];

    [self refreshRoles];
}

- (void)closeTapped {
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}

- (void)refreshRoles {
    self.status = @"读取中…";
    [self.tableView reloadData];
    dispatch_async(dispatch_get_main_queue(), ^{
        NSArray<NSDictionary *> *roles = [XYZAdvanced loadRoles];
        self.roles = roles;
        self.status = roles.count
            ? [NSString stringWithFormat:@"已读取 %lu 个角色", (unsigned long)roles.count]
            : @"未读取到角色（请先进入游戏主界面）";
        [self.tableView reloadData];
    });
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 8;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return @"角色";
        case 1: return @"玩家";
        case 2: return @"关卡";
        case 3: return @"战斗";
        case 4: return @"宝库";
        case 5: return @"徽章";
        case 6: return @"装备";
        case 7: return @"工具";
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section == 0 ? self.status : nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case 0: return 2 + self.roles.count;
        case 1: return 2;
        case 7: return 4;
        default: return 1;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"XYZFeatureCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
    }
    cell.textLabel.text = nil;
    cell.detailTextLabel.text = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.textLabel.textColor = [UIColor labelColor];

    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"刷新角色列表";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"全部角色 100 级 / 6 星";
            cell.textLabel.textColor = [UIColor systemBlueColor];
        } else {
            NSDictionary *role = self.roles[indexPath.row - 2];
            cell.textLabel.text = [NSString stringWithFormat:@"%@  (ID %@)", role[@"name"], role[@"id"]];
            cell.detailTextLabel.text = [NSString stringWithFormat:@"等级 %@　星级 %@　点击修改",
                                         role[@"level"], role[@"star"]];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
    } else if (indexPath.section == 1) {
        cell.textLabel.text = indexPath.row == 0 ? @"修改名字" : @"设置 VIP / 至尊等级";
        cell.textLabel.textColor = [UIColor labelColor];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.section == 2) {
        cell.textLabel.text = @"解锁全部主线关卡";
        cell.textLabel.textColor = [UIColor systemBlueColor];
    } else if (indexPath.section == 3) {
        cell.textLabel.text = @"直接胜利（战斗中）";
        cell.textLabel.textColor = [UIColor systemBlueColor];
        cell.detailTextLabel.text = @"仅限普通主线单机战斗";
    } else if (indexPath.section == 4) {
        cell.textLabel.text = @"宝库一键满级";
        cell.textLabel.textColor = [UIColor systemBlueColor];
    } else if (indexPath.section == 5) {
        cell.textLabel.text = @"徽章一键满级";
        cell.textLabel.textColor = [UIColor systemBlueColor];
        cell.detailTextLabel.text = @"全部升到 12 级";
    } else if (indexPath.section == 6) {
        cell.textLabel.text = @"装备列表（点击修改单件）";
        cell.textLabel.textColor = [UIColor systemBlueColor];
        cell.detailTextLabel.text = @"点开修改未穿戴装备的等级与全部属性";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        if (indexPath.row == 0) {
            BOOL on = [XYZRequestFilter isEnabled];
            cell.textLabel.text = [NSString stringWithFormat:@"过异常：%@", on ? @"已开启" : @"已关闭"];
            cell.textLabel.textColor = on ? [UIColor systemBlueColor] : [UIColor labelColor];
            cell.detailTextLabel.text = [XYZRequestFilter statusSummary];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"查看操作日志";
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"清空操作日志";
            cell.accessoryType = UITableViewCellAccessoryNone;
        } else {
            cell.textLabel.text = @"查看诊断信息";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];

    if (indexPath.section == 0 && indexPath.row == 0) {
        [self refreshRoles];
        return;
    }
    if (indexPath.section == 0 && indexPath.row == 1) {
        [self confirmAllRoles];
        return;
    }
    if (indexPath.section == 0) {
        [self editRole:self.roles[indexPath.row - 2]];
        return;
    }
    if (indexPath.section == 1) {
        if (indexPath.row == 0) [self promptRename];
        else [self promptVIP];
        return;
    }
    if (indexPath.section == 2) {
        [self confirmUnlockStages];
        return;
    }
    if (indexPath.section == 3) {
        [self confirmDirectWin];
        return;
    }
    if (indexPath.section == 4) {
        [self confirmMaxTreasury];
        return;
    }
    if (indexPath.section == 5) {
        [self confirmMaxBadges];
        return;
    }
    if (indexPath.section == 6) {
        [self showEquipmentList];
        return;
    }
    if (indexPath.section == 7) {
        if (indexPath.row == 0) {
            [XYZRequestFilter setEnabled:![XYZRequestFilter isEnabled]];
            [self.tableView reloadData];
        } else if (indexPath.row == 1) {
            [self showTraceLog];
        } else if (indexPath.row == 2) {
            [XYZAdvanced clearTraceLog];
            self.status = @"操作日志已清空";
            [self.tableView reloadData];
        } else {
            [self showDiagnostics];
        }
        return;
    }
    [self showDiagnostics];
}

#pragma mark - Actions

- (void)alertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)editRole:(NSDictionary *)role {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:role[@"name"]
                                                                message:@"输入新的等级与星级"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"等级 (1-100)";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = [role[@"level"] stringValue];
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"星级 (1-6)";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = [role[@"star"] stringValue];
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"应用" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        int level = ac.textFields.firstObject.text.intValue;
        int star = ac.textFields.lastObject.text.intValue;
        NSError *error = nil;
        BOOL ok = [XYZAdvanced applyRoleAtIndex:[role[@"index"] integerValue]
                                     expectedID:[role[@"id"] intValue]
                                          level:level
                                           star:star
                                          error:&error];
        [weakSelf reportResult:ok error:error success:@"已修改"];
        [weakSelf refreshRoles];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmAllRoles {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"全部角色"
                                                                message:@"将所有已拥有角色设为 100 级 / 6 星？"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *error = nil;
        BOOL ok = [XYZAdvanced applyAllRolesLevel:100 star:6 error:&error];
        [weakSelf reportResult:ok error:error success:@"已全部修改"];
        [weakSelf refreshRoles];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptRename {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"修改名字"
                                                                message:@"输入新的玩家名字"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"1-64 个字符";
        tf.text = @"";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"应用" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *name = ac.textFields.firstObject.text ?: @"";
        NSError *error = nil;
        BOOL ok = [XYZAdvanced renamePlayer:name error:&error];
        [weakSelf reportResult:ok error:error success:@"名字已修改"];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmUnlockStages {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"解锁全部关卡"
                                                                message:@"把主线进度上限设到最大？修改后请重启游戏生效。"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *error = nil;
        BOOL ok = [XYZAdvanced unlockAllStagesWithError:&error];
        [weakSelf reportResult:ok error:error success:@"已解锁"];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmDirectWin {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"直接胜利"
                                                                message:@"对当前正在进行的普通主线战斗调用游戏自带的 GameWin()。联机、Rogue、活动战斗会被拒绝。"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *error = nil;
        BOOL ok = [XYZAdvanced directWinWithError:&error];
        [weakSelf reportResult:ok error:error success:@"已请求结算"];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmMaxTreasury {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"宝库一键满级"
                                                                message:@"把所有宝库设施升到当前等级上限？"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *error = nil;
        BOOL ok = [XYZAdvanced maxTreasuryWithError:&error];
        [weakSelf reportResult:ok error:error success:@"宝库已满级"];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmMaxEquipment {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"装备一键满级"
                                                                message:@"对每个已拥有角色调用游戏自带的装备一键升级接口，然后保存？"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *error = nil;
        BOOL ok = [XYZAdvanced maxEquipmentWithError:&error];
        [weakSelf reportResult:ok error:error success:@"装备已满级"];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmMaxBadges {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"徽章一键满级"
                                                                message:@"把所有徽章升到 12 级？"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *error = nil;
        BOOL ok = [XYZAdvanced maxBadgeLevelWithError:&error];
        [weakSelf reportResult:ok error:error success:@"徽章已满级（12 级）"];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptBadgeLevel {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"设置徽章等级"
                                                                message:@"把所有已拥有徽章设为该等级（1-30）"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"徽章等级";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"5";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"应用" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        int level = ac.textFields.firstObject.text.intValue;
        NSError *error = nil;
        BOOL ok = [XYZAdvanced setBadgeLevel:level error:&error];
        [weakSelf reportResult:ok error:error success:@"徽章等级已修改"];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptVIP {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"VIP / 至尊"
                                                                message:@"设置 VIP 等级、至尊等级和至尊贡献"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"VIP 等级 (0-30)";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"15";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"至尊等级 (0-30)";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"15";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"至尊贡献";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"0";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"应用" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        int vip = ac.textFields[0].text.intValue;
        int degree = ac.textFields[1].text.intValue;
        int contrib = ac.textFields[2].text.intValue;
        NSError *error = nil;
        BOOL ok = [XYZAdvanced setVIPLevel:vip degreeLevel:degree contribution:contrib error:&error];
        [weakSelf reportResult:ok error:error success:@"VIP/至尊已修改"];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)showEquipmentList {
    XYZEquipmentListViewController *vc = [XYZEquipmentListViewController new];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showDiagnostics {
    XYZFeatureTextViewController *vc = [XYZFeatureTextViewController new];
    vc.textTitle = @"诊断";
    vc.text = [XYZAdvanced diagnostics];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showTraceLog {
    XYZFeatureTextViewController *vc = [XYZFeatureTextViewController new];
    vc.textTitle = @"操作日志";
    vc.text = [XYZAdvanced traceLog];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)reportResult:(BOOL)ok error:(NSError *)error success:(NSString *)success {
    if (ok) {
        self.status = success;
        [self.tableView reloadData];
    } else {
        [self alertTitle:@"失败" message:error.localizedDescription ?: @"操作失败"];
    }
}

@end
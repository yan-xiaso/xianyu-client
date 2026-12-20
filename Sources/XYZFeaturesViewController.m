#import "XYZFeaturesViewController.h"
#import "XYZAdvanced.h"
#import "XYZRequestFilter.h"
#import "XYZVersion.h"
#import "XYZI2.h"
#import "XYZItemTable.h"
#import <errno.h>
#import <math.h>
#import <dispatch/dispatch.h>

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

#pragma mark - Equipment list + single-item edit (M1b-2 slot edit)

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

static NSString *XYZESlotAttrLabel(NSString *key) {
    static NSDictionary<NSString *, NSString *> *names = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = @{@"C_EquipmentsAttribute_1": @"Attack",
                  @"C_EquipmentsAttribute_2": @"HP",
                  @"C_EquipmentsAttribute_3": @"PhysicsDefense",
                  @"C_EquipmentsAttribute_11": @"AntiCri",
                  @"C_EquipmentsAttribute_14": @"AntiCriDmg",
                  @"C_EquipmentsAttribute_16": @"AntiIgoD"};
    });
    if (![key isKindOfClass:[NSString class]] || key.length == 0) return @"（未知类型）";
    NSString *n = names[key];
    if (n) return n;
    NSString *s = [key stringByReplacingOccurrencesOfString:@"C_EquipmentsAttribute_" withString:@"A_"];
    return [NSString stringWithFormat:@"%@（名称未核验）", s];
}

@interface XYZEquipmentSlotPickerViewController : UITableViewController
@property (nonatomic, assign) NSInteger eqIndex;
@property (nonatomic, assign) int64_t uniqueId;
@property (nonatomic, assign) NSInteger slotIndex;
@property (nonatomic, copy) NSArray<NSNumber *> *expectedSlotIDs;
@property (nonatomic, strong) NSDictionary *slotInfo;
@property (nonatomic, copy) NSArray<NSDictionary *> *currentSlots;
@property (nonatomic, copy) NSArray<NSDictionary *> *configRows;
@property (nonatomic, copy) NSArray<NSString *> *attrKeys;
@property (nonatomic, copy) NSDictionary<NSString *, NSArray<NSDictionary *> *> *rowsByAttr;
@end

@implementation XYZEquipmentSlotPickerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [NSString stringWithFormat:@"修改槽 %ld", (long)(self.slotIndex + 1)];
    self.tableView.tableFooterView = [UIView new];
    self.configRows = [XYZAdvanced equipmentSlotConfigRows];
    if (self.configRows.count == 0) {
        UILabel *lbl = [UILabel new];
        lbl.text = @"词条配置表为空或解析失败";
        lbl.textAlignment = NSTextAlignmentCenter;
        lbl.textColor = [UIColor secondaryLabelColor];
        self.tableView.backgroundView = lbl;
    }
    NSMutableDictionary<NSString *, NSMutableArray<NSDictionary *> *> *byAttr = [NSMutableDictionary dictionary];
    for (NSDictionary *row in self.configRows) {
        NSString *a = row[@"attr"] ?: @"";
        NSMutableArray<NSDictionary *> *arr = byAttr[a];
        if (!arr) {
            arr = [NSMutableArray array];
            byAttr[a] = arr;
        }
        [arr addObject:row];
    }
    NSArray<NSString *> *keys = [byAttr.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        int ia = [[a componentsSeparatedByString:@"_"].lastObject intValue];
        int ib = [[b componentsSeparatedByString:@"_"].lastObject intValue];
        if (ia != ib) return ia < ib ? NSOrderedAscending : NSOrderedDescending;
        return [a compare:b];
    }];
    self.attrKeys = keys;
    NSMutableDictionary<NSString *, NSArray<NSDictionary *> *> *final = [NSMutableDictionary dictionary];
    for (NSString *k in keys) {
        NSArray<NSDictionary *> *sorted = [byAttr[k] sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) {
            int ix = [x[@"id"] intValue], iy = [y[@"id"] intValue];
            if (ix != iy) return ix < iy ? NSOrderedAscending : NSOrderedDescending;
            return NSOrderedSame;
        }];
        final[k] = sorted;
    }
    self.rowsByAttr = final;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return (NSInteger)self.attrKeys.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    NSString *k = self.attrKeys[section];
    return [NSString stringWithFormat:@"%@  (%@)", XYZESlotAttrLabel(k), k];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) {
        return @"配置值来自游戏运行时词条配置表，不等于实际加成且单位未核验；同一词条类型只能占一个槽位（安全限制）。";
    }
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.rowsByAttr[self.attrKeys[section]].count;
}

- (NSString *)slotOwnerOfAttr:(NSString *)attr excludingSlot:(NSInteger)slot {
    for (NSDictionary *s in self.currentSlots) {
        if ([s[@"index"] integerValue] == slot) continue;
        if ([s[@"attr"] isEqualToString:attr]) {
            return [NSString stringWithFormat:@"已被槽%ld占用", (long)([s[@"index"] integerValue] + 1)];
        }
    }
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"XYZSlotRowCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
    }
    NSDictionary *row = self.rowsByAttr[self.attrKeys[indexPath.section]][indexPath.row];
    int32_t rid = [row[@"id"] intValue];
    int32_t curID = [self.slotInfo[@"id"] intValue];
    NSString *owner = [self slotOwnerOfAttr:row[@"attr"] ?: @"" excludingSlot:self.slotIndex];
    cell.textLabel.text = [NSString stringWithFormat:@"ID %d · 配置值 %@", rid, row[@"val"]];
    NSString *detail = [NSString stringWithFormat:@"类型 %@ · 颜色 %@ · 概率 %@",
                        row[@"type"], row[@"color"], row[@"prob"]];
    if (rid == curID) {
        detail = [detail stringByAppendingString:@" · 当前槽"];
        cell.accessoryType = UITableViewCellAccessoryCheckmark;
        cell.textLabel.textColor = [UIColor secondaryLabelColor];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    } else if (owner) {
        detail = [detail stringByAppendingFormat:@" · %@", owner];
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.textLabel.textColor = [UIColor tertiaryLabelColor];
        cell.detailTextLabel.textColor = [UIColor tertiaryLabelColor];
    } else {
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.textLabel.textColor = [UIColor labelColor];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    }
    cell.detailTextLabel.text = detail;
    return cell;
}

- (void)showTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *row = self.rowsByAttr[self.attrKeys[indexPath.section]][indexPath.row];
    int32_t rid = [row[@"id"] intValue];
    int32_t curID = [self.slotInfo[@"id"] intValue];
    if (rid == curID) {
        [self showTitle:@"词条未变化" message:@"与原槽相同，未写入"];
        return;
    }
    NSString *owner = [self slotOwnerOfAttr:row[@"attr"] ?: @"" excludingSlot:self.slotIndex];
    if (owner) {
        [self showTitle:@"不可选择"
                 message:@"同一词条类型只能占一个槽位（安全限制），该类型已在其它槽位使用。"];
        return;
    }
    NSString *msg = [NSString stringWithFormat:
        @"原槽%ld：ID %d · %@ · 配置值 %@ · 类型 %@ · 颜色 %@ · 概率 %@\n新词条：ID %d · %@ · 配置值 %@ · 类型 %@ · 颜色 %@ · 概率 %@\n\n将写入游戏存档并调用保存接口 SaveEquipmentList（不可撤销）；配置值不等于实际加成。",
        (long)(self.slotIndex + 1), curID,
        XYZESlotAttrLabel(self.slotInfo[@"attr"] ?: @""), self.slotInfo[@"value"] ?: @"?",
        self.slotInfo[@"type"] ?: @"?", self.slotInfo[@"color"] ?: @"?", self.slotInfo[@"prob"] ?: @"?",
        rid, XYZESlotAttrLabel(row[@"attr"] ?: @""), row[@"val"],
        row[@"type"] ?: @"?", row[@"color"] ?: @"?", row[@"prob"] ?: @"?"];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"确认修改词条"
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定写入" style:UIAlertActionStyleDestructive
        handler:^(UIAlertAction *a) {
            [weakSelf applyRow:row];
        }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)applyRow:(NSDictionary *)row {
    NSError *error = nil;
    NSDictionary *res = nil;
    BOOL ok = [XYZAdvanced applyEquipmentSlotEditAtIndex:self.eqIndex
                                       expectedUniqueId:self.uniqueId
                                        expectedSlotIDs:self.expectedSlotIDs
                                           replacements:@{@(self.slotIndex): row[@"id"] ?: @0}
                                                  error:&error
                                                 result:&res];
    if (!ok) {
        BOOL unconf = [error.userInfo[@"XYZUnconfirmed"] boolValue];
        [self showTitle:(unconf ? @"结果未确认" : @"未修改")
                message:error.localizedDescription ?: @"操作失败"];
        return;
    }
    NSDictionary *vals = res[@"readEqAttrs"] ?: @{};
    NSString *hp = XYZEFormatAttrValue([vals[@"HP"] floatValue]);
    NSString *atk = XYZEFormatAttrValue([vals[@"Attack"] floatValue]);
    NSString *pd = XYZEFormatAttrValue([vals[@"PhysicsDefense"] floatValue]);
    NSArray *ids = res[@"goodsIDsAfter"] ?: res[@"afterIDs"] ?: @[];
    NSMutableString *msg = [NSMutableString stringWithFormat:
        @"槽%ld：ID %@ → %@（%@ 配置值 %@ → %@）\n存档回读词条：%@\n游戏 ReadEquipment 重建（只读）：HP=%@ Attack=%@ PD=%@\n已调用保存接口（未验证落盘，请关闭重进/重启核对）。",
        (long)(self.slotIndex + 1), res[@"oldID"] ?: @"?", res[@"newID"] ?: @"?",
        XYZESlotAttrLabel(res[@"newAttr"] ?: @""), res[@"oldVal"] ?: @"?", res[@"newVal"] ?: @"?",
        [ids componentsJoinedByString:@","], hp, atk, pd];
    NSArray *warns = res[@"postRawWarnings"];
    if ([warns isKindOfClass:[NSArray class]] && warns.count) {
        [msg appendFormat:@"\n警告：%@", [warns componentsJoinedByString:@" ; "]];
    }
    if (res[@"backupFile"]) [msg appendFormat:@"\n备份：%@", res[@"backupFile"]];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"完成"
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *a) {
            [weakSelf.navigationController popViewControllerAnimated:YES];
        }]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end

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

- (void)alertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)reportResult:(BOOL)ok error:(NSError *)error success:(NSString *)success {
    if (ok) {
        [self alertTitle:@"完成" message:success ?: @"已修改"];
    } else {
        BOOL unconf = [error.userInfo[@"XYZUnconfirmed"] boolValue];
        [self alertTitle:(unconf ? @"结果未确认" : @"未修改")
                 message:error.localizedDescription ?: @"操作失败"];
    }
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
    return self.info ? 3 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (!self.info) return nil;
    if (section == 0) return @"装备";
    if (section == 1) return @"词条槽位（点击修改，真实存档）";
    return @"当前属性（只读）";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (!self.info) return nil;
    if (section == 0) return nil;
    if (section == 1) {
        if (![self.info[@"editable"] boolValue])
            return @"已穿戴装备仅可查看，不能修改（请先卸下）；归属异常（belongTo≠0）同样不可修改";
        if (![self.info[@"slotsOK"] boolValue]) {
            NSString *r = self.info[@"slotsReason"];
            return [NSString stringWithFormat:@"词条槽位不可修改：%@",
                    r.length ? r : @"未知原因"];
        }
        return @"只改未穿戴装备。每槽从游戏 96 行词条配置中选择替换；同一词条类型只能占一个槽位（安全限制）；空槽不能添加，>6 槽拒绝；含特殊属性（SpeciaAttribute 非空）的装备会在写入前被拒绝。配置值不等于实际加成。保存调用 SaveEquipmentList，结果以关闭重进/重启核对为准（未验证落盘）。写入需联网验证有效（10 分钟内）；写前自动备份到 Documents/OXBackups/。";
    }
    return @"属性为本次会话内存缓存（游戏按 词条 + 等级 + 配置重建）；词条保存后请关闭重进/重启游戏查看新属性，下方数字可能仍是改前缓存。直接改数字不会被游戏保存，因此本区只读；真实修改请用上方词条槽位或等级。";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!self.info) return 1;
    if (section == 0) return 2;
    if (section == 1) {
        NSArray *slots = self.info[@"slots"];
        return slots.count ? (NSInteger)slots.count : 1;
    }
    return (NSInteger)self.attrNames.count;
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
    BOOL slotsOK = [self.info[@"slotsOK"] boolValue];
    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            cell.textLabel.text = [NSString stringWithFormat:@"%@  (ID %@)",
                                   self.info[@"name"], self.info[@"id"]];
            cell.detailTextLabel.text = [NSString stringWithFormat:
                @"UniqueId %@ · Lv %@/%@ · 品质 %@ · %@",
                self.info[@"uniqueId"], self.info[@"level"], self.info[@"levelMax"],
                self.info[@"quality"], [self.info[@"isEquip"] intValue] ? @"已穿戴" : @"未穿戴"];
        } else {
            BOOL atMax = [self.info[@"level"] intValue] == [self.info[@"levelMax"] intValue];
            cell.textLabel.text = [NSString stringWithFormat:@"等级设为满级 (Lv %@)", self.info[@"levelMax"]];
            cell.textLabel.textColor = editable ? [UIColor systemBlueColor] : [UIColor tertiaryLabelColor];
            cell.detailTextLabel.text = !editable ? @"已穿戴，不可修改"
                                       : atMax ? @"已是满级" : @"";
        }
        return cell;
    }
    if (indexPath.section == 1) {
        NSArray<NSDictionary *> *slots = self.info[@"slots"];
        if (![slots isKindOfClass:[NSArray class]] || slots.count == 0) {
            if (!slotsOK) {
                cell.textLabel.text = @"词条槽位不可用";
                cell.detailTextLabel.text = self.info[@"slotsReason"] ?: @"未知原因";
            } else {
                cell.textLabel.text = @"无词条槽位（游戏不支持添加）";
            }
            cell.textLabel.textColor = [UIColor tertiaryLabelColor];
            return cell;
        }
        NSDictionary *s = slots[indexPath.row];
        BOOL valid = [s[@"valid"] boolValue];
        BOOL can = editable && slotsOK && valid;
        cell.textLabel.text = [NSString stringWithFormat:@"槽%ld · %@ · 配置值 %@",
                               (long)([s[@"index"] integerValue] + 1),
                               s[@"attrName"] ?: @"?", s[@"value"] ?: @"?"];
        if (valid) {
            cell.detailTextLabel.text = [NSString stringWithFormat:
                @"ID %@ · 类型 %@ · 颜色 %@ · 概率 %@ · 点击修改",
                s[@"id"], s[@"type"], s[@"color"], s[@"prob"]];
        } else {
            cell.detailTextLabel.text = [NSString stringWithFormat:
                @"ID %@ · 配置表中未找到该 ID", s[@"id"]];
        }
        cell.textLabel.textColor = can ? [UIColor labelColor] : [UIColor tertiaryLabelColor];
        if (can) cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    NSString *an = self.attrNames[indexPath.row];
    float v = [self.info[@"attrs"][an] floatValue];
    cell.textLabel.text = an;
    cell.detailTextLabel.text = XYZEFormatAttrValue(v);
    cell.textLabel.textColor = [UIColor secondaryLabelColor];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (!self.info) return;
    if (indexPath.section == 0) {
        if (indexPath.row == 1) {
            if (![self editableReady]) {
                [self alertTitle:@"不可修改" message:@"已穿戴或归属异常的装备不能修改"];
                return;
            }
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
        }
        return;
    }
    if (indexPath.section == 1) {
        NSArray<NSDictionary *> *slots = self.info[@"slots"];
        if (![slots isKindOfClass:[NSArray class]] || slots.count == 0) {
            if (![self.info[@"slotsOK"] boolValue]) {
                [self alertTitle:@"词条槽位不可修改" message:self.info[@"slotsReason"] ?: @"未知原因"];
            } else {
                [self alertTitle:@"无可修改词条槽位" message:@"该装备没有词条槽位，游戏不支持添加空槽。"];
            }
            return;
        }
        if (![self editableReady]) {
            [self alertTitle:@"不可修改" message:@"已穿戴或归属异常的装备不能修改"];
            return;
        }
        if (![self.info[@"slotsOK"] boolValue]) {
            [self alertTitle:@"词条槽位不可修改" message:self.info[@"slotsReason"] ?: @"未知原因"];
            return;
        }
        NSDictionary *slot = slots[indexPath.row];
        if (![slot[@"valid"] boolValue]) {
            [self alertTitle:@"配置缺失" message:@"当前槽位 ID 不在配置表中，无法修改。"];
            return;
        }
        NSMutableArray<NSNumber *> *ids = [NSMutableArray array];
        for (NSDictionary *s in slots) [ids addObject:s[@"id"] ?: @0];
        XYZEquipmentSlotPickerViewController *vc = [XYZEquipmentSlotPickerViewController new];
        vc.eqIndex = self.index;
        vc.uniqueId = self.uniqueId;
        vc.slotIndex = [slot[@"index"] integerValue];
        vc.expectedSlotIDs = ids;
        vc.slotInfo = slot;
        vc.currentSlots = slots;
        [self.navigationController pushViewController:vc animated:YES];
        return;
    }
    // Section 2 is read-only on purpose: direct attr writes are not persisted
    // by the game (it rebuilds from slots + level + config).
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
    return (NSInteger)self.items.count;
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

#pragma mark - Skin list (v40.0.90)

@interface XYZSkinListViewController : UITableViewController
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
- (void)refreshTapped;
- (void)confirmAcquireSkin:(int)skinId baseId:(int)baseId name:(NSString *)name;
- (void)promptSkinLevel:(int)skinId baseId:(int)baseId current:(int)current;
- (void)confirmWearSkin:(int)skinId baseId:(int)baseId name:(NSString *)name;
- (void)confirmRevokeSkin:(int)skinId baseId:(int)baseId name:(NSString *)name;
- (void)showResult:(BOOL)ok error:(NSError *)error success:(NSString *)success;
@end

@implementation XYZSkinListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"皮肤列表";
    self.items = @[];
    self.tableView.tableFooterView = [UIView new];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"刷新" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(refreshTapped)];
    [self refreshTapped];
}

- (void)refreshTapped {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        weakSelf.items = [XYZAdvanced loadSkins];
        [weakSelf.tableView reloadData];
    });
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.items.count > 0 ? (NSInteger)self.items.count : 1;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"XYZSkinCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
    }
    if (self.items.count == 0) {
        cell.textLabel.text = @"皮肤列表为空";
        cell.detailTextLabel.text = @"请先运行 工具 → 新功能诊断 并把结果回传；操作日志尾段会显示 skin load 停顿/失败位置";
        cell.accessoryType = UITableViewCellAccessoryNone;
        return cell;
    }
    NSDictionary *it = self.items[indexPath.row];
    cell.textLabel.text = [NSString stringWithFormat:@"%@  (本体 %@ #%@)",
                           it[@"skinName"], it[@"baseName"], it[@"baseId"]];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"皮肤ID %@ · Lv %@ · %@%@ · 点击操作",
                                 it[@"skinId"], it[@"level"],
                                 [it[@"owned"] intValue] ? @"已拥有" : @"未拥有",
                                 [it[@"worn"] intValue] ? @" · 当前穿戴" : @""];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.items.count == 0) return;
    NSDictionary *it = self.items[indexPath.row];
    int skinId = [it[@"skinId"] intValue];
    int baseId = [it[@"baseId"] intValue];
    NSString *title = [NSString stringWithFormat:@"%@ (皮肤 %d)", it[@"skinName"] ?: @"皮肤", skinId];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:nil
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"获取皮肤（调用游戏 BuySkin）" style:UIAlertActionStyleDefault
                                          handler:^(UIAlertAction *a) {
        [self confirmAcquireSkin:skinId baseId:baseId name:it[@"skinName"] ?: @""];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"皮肤升星（0..25）" style:UIAlertActionStyleDefault
                                          handler:^(UIAlertAction *a) {
        [self promptSkinLevel:skinId baseId:baseId current:[it[@"level"] intValue]];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"强制上阵（仅未拥有皮肤，写 curSkin）" style:UIAlertActionStyleDestructive
                                          handler:^(UIAlertAction *a) {
        [self confirmWearSkin:skinId baseId:baseId name:it[@"skinName"] ?: @""];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消获取（revoke）" style:UIAlertActionStyleDestructive
                                          handler:^(UIAlertAction *a) {
        [self confirmRevokeSkin:skinId baseId:baseId name:it[@"skinName"] ?: @""];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmAcquireSkin:(int)skinId baseId:(int)baseId name:(NSString *)name {
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"获取皮肤"
                         message:[NSString stringWithFormat:@"调用游戏 RoleDataManager.BuySkin(%d) 并保存皮肤列表？%@\n可能产生游戏内消耗；结果以游戏内为准。", skinId, name]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *err = nil;
        BOOL ok = [XYZAdvanced acquireSkin:skinId baseId:baseId error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf showResult:ok error:err success:@"已调用 BuySkin 并保存皮肤列表；请回游戏皮肤页核对"];
            [weakSelf refreshTapped];
        });
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptSkinLevel:(int)skinId baseId:(int)baseId current:(int)current {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"皮肤升星"
                                                                message:[NSString stringWithFormat:@"输入目标星级（0-25），当前读取为 %d", current]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"目标星级 0-25";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = [@(MAX(0, MIN(current, 25))) stringValue];
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"应用" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        int level = ac.textFields.firstObject.text.intValue;
        NSError *err = nil;
        BOOL ok = [XYZAdvanced setSkinLevel:skinId baseId:baseId level:level error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf showResult:ok error:err success:@"已调用 UpgradeSkin 并保存星级列表；请回游戏核对"];
            [weakSelf refreshTapped];
        });
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmWearSkin:(int)skinId baseId:(int)baseId name:(NSString *)name {
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"强制上阵皮肤"
                         message:[NSString stringWithFormat:@"把本体 %d 的 curSkin 写成 %d（%@）并保存角色？\n只改当前穿戴字段，重启是否保留以游戏内为准。", baseId, skinId, name]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *err = nil;
        BOOL ok = [XYZAdvanced wearSkin:skinId baseId:baseId error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf showResult:ok error:err success:@"curSkin 已写入并保存；请回游戏核对"];
            [weakSelf refreshTapped];
        });
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmRevokeSkin:(int)skinId baseId:(int)baseId name:(NSString *)name {
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"取消获取皮肤"
                         message:[NSString stringWithFormat:@"撤销拥有皮肤 %d（%@）：isOwn 置 false 并从 SkinList 移除后保存？\n当前有本体穿戴时会被拒绝。", skinId, name]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *err = nil;
        BOOL ok = [XYZAdvanced revokeSkin:skinId baseId:baseId error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf showResult:ok error:err success:@"已撤销皮肤并保存；请回游戏核对"];
            [weakSelf refreshTapped];
        });
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)showResult:(BOOL)ok error:(NSError *)error success:(NSString *)success {
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:(ok ? @"完成" : ([error.userInfo[@"XYZUnconfirmed"] boolValue] ? @"结果未确认" : @"失败"))
                         message:(ok ? success : (error.localizedDescription ?: @"操作失败"))
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end

#pragma mark - Mail item picker (v40.0.94)

@interface XYZMailItemPickerViewController : UITableViewController <UISearchBarDelegate>
@property (nonatomic, copy) NSArray<NSDictionary<NSString *, id> *> *allItems;
@property (nonatomic, copy) NSArray<NSDictionary<NSString *, id> *> *filteredItems;
- (void)manualEntryTapped;
- (void)promptSendItemID:(int)itemID name:(NSString *)name;
- (void)sendItemID:(int)itemID amount:(int)amount;
@end

@implementation XYZMailItemPickerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"邮件物品ID列表";
    self.tableView.tableFooterView = [UIView new];
    self.tableView.rowHeight = 48.0;
    self.allItems = XYZAllItems() ?: @[];
    self.filteredItems = self.allItems;
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"手动输入" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(manualEntryTapped)];
    UISearchBar *sb = [[UISearchBar alloc] init];
    sb.placeholder = [NSString stringWithFormat:@"搜索物品名称或ID（共 %lu 个）", (unsigned long)self.allItems.count];
    sb.delegate = self;
    sb.searchBarStyle = UISearchBarStyleMinimal;
    [sb sizeToFit];
    self.tableView.tableHeaderView = sb;
}

- (void)manualEntryTapped {
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"手动输入物品ID"
                         message:@"输入物品 ID 与数量（正整数）。发件人固定「枫叶之林」。"
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"物品 ID（正整数）";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"1";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"数量（正 Int32）";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"100";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"发送" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        int itemID = ac.textFields[0].text.intValue;
        int amount = ac.textFields[1].text.intValue;
        [weakSelf sendItemID:itemID amount:amount];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptSendItemID:(int)itemID name:(NSString *)name {
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:[NSString stringWithFormat:@"发放物品 ID %d", itemID]
                         message:[NSString stringWithFormat:@"%@\n输入发放数量（正整数）。发件人固定「枫叶之林」。", name ?: @""]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"数量（正 Int32）";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"100";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"发送" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        int amount = ac.textFields[0].text.intValue;
        [weakSelf sendItemID:itemID amount:amount];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)sendItemID:(int)itemID amount:(int)amount {
    NSError *error = nil;
    BOOL ok = [XYZAdvanced sendMailItemID:itemID amount:amount sender:@"枫叶之林" note:@"" error:&error];
    NSString *title = ok ? @"完成" : ([error.userInfo[@"XYZUnconfirmed"] boolValue] ? @"结果未确认" : @"失败");
    NSString *msg = ok
        ? [NSString stringWithFormat:@"已写入本地邮箱（ID %d × %d）。若邮箱未刷新请关闭再打开游戏邮箱；展示适配未实现，以游戏内实际显示/领取为准。", itemID, amount]
        : (error.localizedDescription ?: @"操作失败");
    UIAlertController *res = [UIAlertController alertControllerWithTitle:title
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [res addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:res animated:YES completion:nil];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)text {
    NSString *q = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (q.length == 0) {
        self.filteredItems = self.allItems;
    } else {
        BOOL numeric = [q rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location == NSNotFound;
        NSMutableArray<NSDictionary<NSString *, id> *> *arr = [NSMutableArray array];
        for (NSDictionary<NSString *, id> *it in self.allItems) {
            NSString *name = [it[@"name"] isKindOfClass:[NSString class]] ? it[@"name"] : @"";
            int iid = [it[@"id"] intValue];
            NSString *ids = [NSString stringWithFormat:@"%d", iid];
            if ([name localizedCaseInsensitiveContainsString:q] ||
                (numeric && [ids hasPrefix:q])) {
                [arr addObject:it];
            }
            if (arr.count >= 2000) break;
        }
        self.filteredItems = arr;
    }
    [self.tableView reloadData];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.filteredItems.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"XYZMailItemCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
    }
    NSDictionary *it = self.filteredItems[indexPath.row];
    cell.textLabel.text = it[@"name"] ?: @"";
    cell.detailTextLabel.text = [NSString stringWithFormat:@"物品ID %@ · 点击选择并输入数量", it[@"id"]];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *it = self.filteredItems[indexPath.row];
    [self promptSendItemID:[it[@"id"] intValue] name:it[@"name"]];
}

@end

#pragma mark - Features

@interface XYZFeaturesViewController ()
@property (nonatomic, strong) NSArray<NSDictionary *> *roles;
@property (nonatomic, copy) NSString *status;

- (void)refreshRoles;
- (void)editRole:(NSDictionary *)role;
- (void)roleMenu:(NSDictionary *)role;
- (void)awakeRouteMenu:(NSDictionary *)role info:(NSDictionary *)info;
- (void)confirmRoleAction:(NSDictionary *)role action:(NSString *)action route:(int)route
                     title:(NSString *)title message:(NSString *)message;
- (void)confirmAllRoles;
- (void)promptRename;
- (void)confirmUnlockStages;
- (void)confirmStageStars;
- (void)confirmDirectWin;
- (void)promptPVP;
- (void)promptMail;
- (void)showMailItemPicker;
- (void)showSkinList;
- (void)showFeatureDiagnostics;
- (void)confirmMaxTreasury;
- (void)promptBadgeLevel;
- (void)confirmMaxBadges;
- (void)confirmMaxEquipment;
- (void)showEquipmentList;
- (void)promptVIP;
- (void)showDiagnostics;
- (void)showTraceLog;
- (void)togglePopupGuardTapped;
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
    XYZTraceC("ui: features closed");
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
    return 10;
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
        case 7: return @"皮肤";
        case 8: return @"邮件";
        case 9: return @"工具";
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return self.status;
    if (section == 7) return @"皮肤目录来自已拥有本体与游戏 GetRoleSkinList；获取/升星调用游戏接口，强制上阵只写 curSkin。";
    if (section == 8) return @"点击打开物品ID列表（可搜索名称/ID，查看并选择物品），选物品后输入数量发放到本地邮箱；发送后回游戏邮箱手动领取，入账与重启保留以游戏内实际结果为准。";
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case 0: return 2 + self.roles.count;
        case 1: return 2;
        case 2: return 2;
        case 3: return 2;
        case 7: return 1;
        case 8: return 1;
        case 9: return 6;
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
        if (indexPath.row == 0) {
            cell.textLabel.text = @"解锁全部主线关卡";
            cell.textLabel.textColor = [UIColor systemBlueColor];
        } else {
            cell.textLabel.text = @"关卡三星（当前难度已有章节）";
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.detailTextLabel.text = @"先在游戏切到目标难度（普通/困难/噩梦）再点";
        }
    } else if (indexPath.section == 3) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"直接胜利（战斗中）";
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.detailTextLabel.text = @"仅限普通主线单机战斗";
        } else {
            cell.textLabel.text = @"PVP 刷分";
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.detailTextLabel.text = @"调用原生 PVP 加分接口（服务器结果未知）";
        }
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
        cell.detailTextLabel.text = @"点开修改未穿戴装备的等级与词条槽位（真实存档）";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.section == 7) {
        cell.textLabel.text = @"皮肤列表（点击操作）";
        cell.textLabel.textColor = [UIColor systemBlueColor];
        cell.detailTextLabel.text = @"获取皮肤 / 升星 / 强制上阵";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.section == 8) {
        cell.textLabel.text = @"发放物品到本地邮箱";
        cell.textLabel.textColor = [UIColor systemBlueColor];
        cell.detailTextLabel.text = @"单项物品；回游戏邮箱手动领取";
    } else {
        if (indexPath.row == 0) {
            BOOL on = [XYZRequestFilter isEnabled];
            cell.textLabel.text = [NSString stringWithFormat:@"过异常：%@", on ? @"已开启" : @"已关闭"];
            cell.textLabel.textColor = on ? [UIColor systemBlueColor] : [UIColor labelColor];
            cell.detailTextLabel.text = [XYZRequestFilter statusSummary];
        } else if (indexPath.row == 1) {
            BOOL on = [XYZAdvanced isPopupGuardEnabled];
            cell.textLabel.text = [NSString stringWithFormat:@"弹窗处理：%@", on ? @"已开启" : @"已关闭"];
            cell.textLabel.textColor = on ? [UIColor systemBlueColor] : [UIColor labelColor];
            NSString *st = [XYZAdvanced popupGuardStatusSummary];
            cell.detailTextLabel.text = on ? st
                : ([st isEqualToString:@"已关闭"] ? @"清空弹窗回调；可能影响普通确认/取消弹窗" : st);
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"查看操作日志";
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 3) {
            cell.textLabel.text = @"清空操作日志";
            cell.accessoryType = UITableViewCellAccessoryNone;
        } else if (indexPath.row == 4) {
            cell.textLabel.text = @"查看诊断信息";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            cell.textLabel.text = @"新功能诊断（v40.0.90，只读）";
            cell.textLabel.textColor = [UIColor systemBlueColor];
            cell.detailTextLabel.text = @"关卡/觉醒/训练/皮肤/邮件/PVP 接口摘要，失败时先发这段";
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
        [self roleMenu:self.roles[indexPath.row - 2]];
        return;
    }
    if (indexPath.section == 1) {
        if (indexPath.row == 0) [self promptRename];
        else [self promptVIP];
        return;
    }
    if (indexPath.section == 2) {
        if (indexPath.row == 0) [self confirmUnlockStages];
        else [self confirmStageStars];
        return;
    }
    if (indexPath.section == 3) {
        if (indexPath.row == 0) [self confirmDirectWin];
        else [self promptPVP];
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
        [self showSkinList];
        return;
    }
    if (indexPath.section == 8) {
        [self showMailItemPicker];
        return;
    }
    if (indexPath.section == 9) {
        if (indexPath.row == 0) {
            [XYZRequestFilter setEnabled:![XYZRequestFilter isEnabled]];
            [self.tableView reloadData];
        } else if (indexPath.row == 1) {
            [self togglePopupGuardTapped];
        } else if (indexPath.row == 2) {
            [self showTraceLog];
        } else if (indexPath.row == 3) {
            [XYZAdvanced clearTraceLog];
            self.status = @"操作日志已清空";
            [self.tableView reloadData];
        } else if (indexPath.row == 4) {
            [self showDiagnostics];
        } else {
            [self showFeatureDiagnostics];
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

- (void)togglePopupGuardTapped {
    if ([XYZAdvanced isPopupGuardEnabled]) {
        [XYZAdvanced setPopupGuardEnabled:NO error:NULL];
        [self.tableView reloadData];
        return;
    }
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"开启弹窗处理"
                         message:@"会持续清空游戏弹窗的 Sure/Cancel 回调，可能影响普通确认/取消弹窗并使流程卡住；不是解除服务器校验，也不保证弹窗隐藏。\n\n关闭只停止后续清空，不恢复已清除的回调；退后台或授权失效会自动关闭，需手动重新开启；遇到卡住请重启游戏。"
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"开启" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSError *err = nil;
        BOOL ok = [XYZAdvanced setPopupGuardEnabled:YES error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf.tableView reloadData];
            if (!ok) {
                [weakSelf alertTitle:@"弹窗处理开启失败"
                             message:err.localizedDescription ?: @"未知错误"];
            }
        });
    }]];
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

- (void)roleMenu:(NSDictionary *)role {
    NSDictionary *info = [XYZAdvanced roleActionInfoAtIndex:[role[@"index"] integerValue]] ?: @{};
    NSString *title = role[@"name"] ?: @"角色";
    NSString *msg = [NSString stringWithFormat:
        @"等级 %@ · 星级 %@ · 觉醒 %@ · 超觉醒 %@\n训练 %@ · 路线 %@",
        role[@"level"] ?: @"?", role[@"star"] ?: @"?",
        info[@"awaken"] ?: @"?", info[@"super"] ?: @"?",
        info[@"training"] ?: @"?", info[@"route"] ?: @"?"];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    [ac addAction:[UIAlertAction actionWithTitle:@"自定义等级 / 星级" style:UIAlertActionStyleDefault
                                          handler:^(UIAlertAction *a) { [self editRole:role]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"角色 → 6星目标" style:UIAlertActionStyleDefault
                                          handler:^(UIAlertAction *a) {
        [self confirmRoleAction:role action:@"star6" route:-1 title:@"角色 → 6星目标"
                        message:@"把角色品质（Quality）设为 6 星？已有状态高于目标时拒绝写入。"];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"角色 → 12星目标" style:UIAlertActionStyleDefault
                                          handler:^(UIAlertAction *a) {
        [self confirmRoleAction:role action:@"star12" route:-1 title:@"角色 → 12星目标"
                        message:@"把角色设为品质 6 星 + 觉醒等级 6（参考 star12 分段目标）？"];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"角色 → 18星觉醒（超觉醒）" style:UIAlertActionStyleDefault
                                          handler:^(UIAlertAction *a) { [self awakeRouteMenu:role info:info]; }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"角色 → 训练20目标" style:UIAlertActionStyleDefault
                                          handler:^(UIAlertAction *a) {
        [self confirmRoleAction:role action:@"training20" route:-1 title:@"角色 → 训练20目标"
                        message:@"按训练配置 DegreeData(Level=20).Exp 设置训练经验？"];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)awakeRouteMenu:(NSDictionary *)role info:(NSDictionary *)info {
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"18星觉醒路线"
                         message:[NSString stringWithFormat:@"当前路线 %@；18星会写品质/觉醒/超觉醒=6 并调用觉醒管理器接口。",
                                  info[@"route"] ?: @"?"]
                  preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    void (^add)(NSString *, int) = ^(NSString *name, int route) {
        [ac addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [weakSelf confirmRoleAction:role action:@"star18" route:route title:@"角色 → 18星觉醒"
                                message:(route < 0 ? @"保留当前路线执行 18星超觉醒？" : [NSString stringWithFormat:@"使用路线索引 %d（0=RouteWar,1=RouteGuard,2=RouteLight）执行 18星超觉醒？", route])];
        }]];
    };
    add(@"保留当前路线", -1);
    if (info[@"routeWar"]) add([NSString stringWithFormat:@"RouteWar（常量值 %@）", info[@"routeWar"]], 0);
    if (info[@"routeGuard"]) add([NSString stringWithFormat:@"RouteGuard（常量值 %@）", info[@"routeGuard"]], 1);
    if (info[@"routeLight"]) add([NSString stringWithFormat:@"RouteLight（常量值 %@）", info[@"routeLight"]], 2);
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmRoleAction:(NSDictionary *)role action:(NSString *)action route:(int)route
                     title:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *error = nil;
        BOOL ok = [XYZAdvanced applyRoleActionAtIndex:[role[@"index"] integerValue]
                                           expectedID:[role[@"id"] intValue]
                                               action:action
                                                route:route
                                                error:&error];
        [weakSelf reportResult:ok error:error success:@"角色操作完成，请回角色页核对"];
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

- (void)confirmStageStars {
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"关卡三星"
                         message:@"把当前难度（先切到普通/困难/噩梦并打开选关页）下所有已有章节的星级设为 3 星并保存？\n不修改通关进度；逐键调用 setLevelStar，失败即停并回滚。"
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *error = nil;
        BOOL ok = [XYZAdvanced maxStageStarsWithError:&error];
        [weakSelf reportResult:ok error:error success:@"当前难度章节已全部设为 3 星并保存"];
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
        [weakSelf reportResult:ok error:error success:@"已调用胜利结算并核对本地Win状态；奖励到账请在游戏内确认"];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptPVP {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"PVP 刷分"
                                                                message:@"调用原生 PVP 加分接口（每个进程仅一次）。服务器是否接受未知。"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"我方分数（非负整数）";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"0";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"对方分数（非负整数）";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"0";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        int my = ac.textFields[0].text.intValue;
        int rival = ac.textFields[1].text.intValue;
        NSError *error = nil;
        BOOL ok = [XYZAdvanced pvpDirectWithChannel:-1 myScore:my rivalScore:rival error:&error];
        [weakSelf reportResult:ok error:error success:@"已调用原生 PVP 加分（服务器结果未知，请回游戏确认）"];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptMail {
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"发放物品到本地邮箱"
                         message:@"输入物品 ID 与数量（正整数，如 1 钻石 / 2 金币）。发件人固定「枫叶之林」。\n发送后回游戏邮箱手动领取。"
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"物品 ID（正整数）";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"1";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"数量（正 Int32）";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"100";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"发送" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        int itemID = ac.textFields[0].text.intValue;
        int amount = ac.textFields[1].text.intValue;
        NSError *error = nil;
        BOOL ok = [XYZAdvanced sendMailItemID:itemID amount:amount sender:@"枫叶之林" note:@"" error:&error];
        [weakSelf reportResult:ok error:error success:@"已写入本地邮箱。若列表未刷新请关闭再打开游戏邮箱；展示适配未实现，以游戏内实际显示/领取为准"];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)showMailItemPicker {
    XYZMailItemPickerViewController *vc = [XYZMailItemPickerViewController new];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showSkinList {
    XYZSkinListViewController *vc = [XYZSkinListViewController new];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showFeatureDiagnostics {
    XYZFeatureTextViewController *vc = [XYZFeatureTextViewController new];
    vc.textTitle = @"新功能诊断";
    vc.text = [XYZAdvanced featureDiagnostics];
    [self.navigationController pushViewController:vc animated:YES];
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
        BOOL unconf = [error.userInfo[@"XYZUnconfirmed"] boolValue];
        [self alertTitle:(unconf ? @"结果未确认" : @"失败")
                 message:error.localizedDescription ?: @"操作失败"];
    }
}

@end
#import "DMGPanelController.h"
#import "IL2CPPBridge.h"
#import "XYZItemTable.h"
#import "XYZConfigVault.h"
#import "XYZLicenseManager.h"
#import "XYZActivationViewController.h"
#import "XYZAdvanced.h"
#import "XYZFeaturesViewController.h"
#import "XYZVersion.h"
#import "XYZI2.h"
#import "XYZRequestFilter.h"
#import "XYZSecStr.h"
#import <QuartzCore/QuartzCore.h>

#pragma mark - Grant row

@interface XYZGrantRow : UIView
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UITextField *idField;
@property (nonatomic, strong) UITextField *amountField;
@property (nonatomic, strong) UITextField *qualityField;
- (instancetype)initWithIndex:(NSInteger)index;
- (int)itemID;
- (int)amount;
- (int)quality;
@end

@interface XYZGrantRow ()
- (UITextField *)fieldWithPlaceholder:(NSString *)placeholder text:(NSString *)text;
@end

static UIColor *XYZPanelAccent(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:0.18 green:0.83 blue:0.75 alpha:1.0];
        }
        return [UIColor colorWithRed:0.06 green:0.46 blue:0.43 alpha:1.0];
    }];
}

static void XYZPanelStyleNav(UINavigationController *nav) {
    UINavigationBarAppearance *ap = [UINavigationBarAppearance new];
    [ap configureWithOpaqueBackground];
    ap.backgroundColor = [UIColor systemBackgroundColor];
    ap.shadowColor = [[UIColor separatorColor] colorWithAlphaComponent:0.45];
    nav.navigationBar.standardAppearance = ap;
    nav.navigationBar.scrollEdgeAppearance = ap;
    nav.navigationBar.compactAppearance = ap;
    nav.navigationBar.tintColor = XYZPanelAccent();
}

@implementation XYZGrantRow

- (instancetype)initWithIndex:(NSInteger)index {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        self.layer.cornerRadius = 12;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.5;
        self.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.45].CGColor;

        _titleLabel = [UILabel new];
        _titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        _titleLabel.textColor = [UIColor secondaryLabelColor];
        _titleLabel.text = [NSString stringWithFormat:@"物品 %ld", (long)index];
        _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_titleLabel];

        _idField = [self fieldWithPlaceholder:@"物品编号" text:nil];
        _amountField = [self fieldWithPlaceholder:@"数量" text:@"1"];
        _qualityField = [self fieldWithPlaceholder:@"品质" text:@"0"];

        UIStackView *fields = [[UIStackView alloc] initWithArrangedSubviews:@[
            _idField, _amountField, _qualityField,
        ]];
        fields.axis = UILayoutConstraintAxisHorizontal;
        fields.spacing = 6;
        fields.distribution = UIStackViewDistributionFillEqually;
        fields.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:fields];

        [NSLayoutConstraint activateConstraints:@[
            [_titleLabel.topAnchor constraintEqualToAnchor:self.topAnchor constant:8],
            [_titleLabel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:10],
            [_titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-10],

            [fields.topAnchor constraintEqualToAnchor:_titleLabel.bottomAnchor constant:6],
            [fields.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:10],
            [fields.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-10],
            [fields.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-10],
            [fields.heightAnchor constraintEqualToConstant:34],
        ]];
    }
    return self;
}

- (UITextField *)fieldWithPlaceholder:(NSString *)placeholder text:(NSString *)text {
    UITextField *field = [UITextField new];
    field.placeholder = placeholder;
    field.text = text;
    field.font = [UIFont systemFontOfSize:13];
    field.textAlignment = NSTextAlignmentCenter;
    field.backgroundColor = [UIColor tertiarySystemFillColor];
    field.layer.cornerRadius = 8;
    field.layer.cornerCurve = kCACornerCurveContinuous;
    field.keyboardType = UIKeyboardTypeNumberPad;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.clearButtonMode = UITextFieldViewModeWhileEditing;
    return field;
}

- (int)itemID { return [self.idField.text intValue]; }
- (int)amount { return MAX(1, [self.amountField.text intValue]); }
- (int)quality { return MAX(0, [self.qualityField.text intValue]); }

@end

#pragma mark - Text viewer

@interface UITextViewController : UIViewController
- (instancetype)initWithText:(NSString *)text title:(NSString *)title;
@end

@interface DMGPanelController () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
@property (nonatomic, strong) UIView *leftPane;
@property (nonatomic, strong) UIView *rightPane;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UIScrollView *categoryScroll;
@property (nonatomic, strong) UIStackView *categoryStack;
@property (nonatomic, strong) NSMutableArray<UIButton *> *categoryButtons;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *contactLabel;
@property (nonatomic, strong) UIScrollView *rightScroll;
@property (nonatomic, strong) UIStackView *rightStack;
@property (nonatomic, strong) UIStackView *rowsStack;
@property (nonatomic, strong) UISegmentedControl *outputControl;
@property (nonatomic, strong) UIButton *addButton;
@property (nonatomic, strong) UIButton *batchButton;
@property (nonatomic, strong) UIBarButtonItem *diagItem;
@property (nonatomic, strong) UIBarButtonItem *featureItem;
@property (nonatomic, strong) UIBarButtonItem *licenseItem;
@property (nonatomic, strong) UIButton *configBannerButton;
@property (nonatomic, copy) NSArray<NSDictionary *> *categoryDefs;
@property (nonatomic, copy) NSArray<NSArray<NSDictionary *> *> *categoryItems;
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
@property (nonatomic) NSInteger selectedCategory;
@property (nonatomic) BOOL batchMode;

- (void)buildLeftPane;
- (void)buildRightPane;
- (void)buildCategoryItems;
- (void)rebuildCategoryButtons;
- (void)updateConfigBanner;
- (void)configBannerTapped;
- (void)configVaultDidChange:(NSNotification *)note;
- (void)reloadItems;
- (void)categoryTapped:(UIButton *)sender;
- (void)updateCategoryButtonStyles;
- (NSArray<NSString *> *)categoryTitles;
- (NSArray<XYZGrantRow *> *)rows;
- (void)renumberRows;
- (XYZGrantRow *)addRowAbove;
- (NSInteger)blankRowCount;
- (void)updateRowPlaceholders;
- (void)rowIDChanged:(UITextField *)field;
- (UIButton *)actionButtonWithTitle:(NSString *)title action:(SEL)action;
- (UIButton *)softButtonWithTitle:(NSString *)title action:(SEL)action;
- (int)outputTypeValue;
- (BOOL)validateItemID:(int)itemID;
- (void)addItemTapped;
- (void)batchTapped;
- (void)grantRows:(NSArray<XYZGrantRow *> *)rows index:(NSInteger)index;
- (void)finishBatch;
- (void)finishBatchSuccess;
- (void)showSuccessAnimation;
- (void)refreshStatus;
- (void)refreshFeatureButton;
- (void)closeTapped;
- (void)licenseTapped;
- (void)diagnosticsTapped;
- (void)featuresTapped;
- (void)alert:(NSString *)message;
@end

@implementation DMGPanelController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [NSString stringWithFormat:@"物品面板 %@", kOXVersionString];
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    // Do not draw under the navigation/status bars; otherwise the search bar
    // and status label overlap the nav bar.
    self.edgesForExtendedLayout = UIRectEdgeNone;
    self.extendedLayoutIncludesOpaqueBars = NO;

    self.categoryButtons = [NSMutableArray array];
    self.selectedCategory = 0;
    [self buildCategoryItems];

    [self buildLeftPane];
    [self buildRightPane];

    self.contactLabel = [UILabel new];
    self.contactLabel.text = @"联系我们：3813225374";
    self.contactLabel.font = [UIFont systemFontOfSize:11];
    self.contactLabel.textColor = [UIColor secondaryLabelColor];
    self.contactLabel.textAlignment = NSTextAlignmentCenter;

    [self.view addSubview:self.leftPane];
    [self.view addSubview:self.rightPane];
    [self.view addSubview:self.contactLabel];

    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(closeTapped)];
    UIBarButtonItem *licenseItem =
        [[UIBarButtonItem alloc] initWithTitle:@"授权" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(licenseTapped)];
    UIBarButtonItem *diagItem =
        [[UIBarButtonItem alloc] initWithTitle:@"诊断" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(diagnosticsTapped)];
    UIBarButtonItem *featureItem =
        [[UIBarButtonItem alloc] initWithTitle:@"高级功能" style:UIBarButtonItemStyleDone
                                        target:self action:@selector(featuresTapped)];
    self.licenseItem = licenseItem;
    self.diagItem = diagItem;
    self.featureItem = featureItem;
    [self refreshFeatureButton];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(configVaultDidChange:)
                                                 name:[XYZConfigVault changeNotificationName]
                                               object:nil];

    [self refreshStatus];
    [self reloadItems];
    [self updateConfigBanner];
    [[XYZConfigVault shared] ensureFreshIfNeeded];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [[XYZConfigVault shared] ensureFreshIfNeeded];
    [self refreshFeatureButton];
    [self refreshStatus];
    [self updateConfigBanner];
}

- (void)configVaultDidChange:(NSNotification *)note {
    (void)note;
    [self buildCategoryItems];
    [self rebuildCategoryButtons];
    [self updateRowPlaceholders];
    [self reloadItems];
    [self refreshFeatureButton];
    [self refreshStatus];
    [self updateConfigBanner];
}

// The 功能 entry only exists for licenses that carry the "advanced" feature,
// so a base card sees the original item panel unchanged.
- (void)refreshFeatureButton {
    NSMutableArray<UIBarButtonItem *> *items = [NSMutableArray array];
    if (self.diagItem) [items addObject:self.diagItem];
    if ([[XYZLicenseManager shared] hasFeature:OXS_F_ADV()] && self.featureItem) {
        [items addObject:self.featureItem];
    }
    if (self.licenseItem) [items addObject:self.licenseItem];
    self.navigationItem.rightBarButtonItems = items;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    CGFloat topInset = self.view.safeAreaInsets.top;
    CGFloat bottomInset = self.view.safeAreaInsets.bottom;
    CGFloat contactHeight = 28;
    CGFloat contentHeight = height - topInset - contactHeight - bottomInset;
    CGFloat leftWidth = MAX(140, floor(width * 0.38));

    self.leftPane.frame = CGRectMake(0, topInset, leftWidth, contentHeight);
    self.rightPane.frame = CGRectMake(leftWidth + 1, topInset, width - leftWidth - 1, contentHeight);
    self.contactLabel.frame = CGRectMake(0, topInset + contentHeight, width, contactHeight + bottomInset);

    CGFloat rightWidth = self.rightPane.bounds.size.width;
    self.searchBar.frame = CGRectMake(0, 0, leftWidth, 44);
    self.categoryScroll.frame = CGRectMake(0, 44, leftWidth, 40);
    self.table.frame = CGRectMake(0, 84, leftWidth, MAX(0, contentHeight - 84));
    self.configBannerButton.frame = CGRectMake(12, 120, MAX(100, leftWidth - 24), 48);
    self.statusLabel.frame = CGRectMake(8, 2, rightWidth - 16, 34);
    self.rightScroll.frame = CGRectMake(0, 36, rightWidth, MAX(0, contentHeight - 36));
}

#pragma mark - Build UI

- (void)buildLeftPane {
    self.leftPane = [UIView new];
    self.leftPane.backgroundColor = [UIColor systemBackgroundColor];

    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectZero];
    self.searchBar.delegate = self;
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.placeholder = @"搜索名称或编号";
    [self.leftPane addSubview:self.searchBar];

    self.categoryScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    self.categoryScroll.showsHorizontalScrollIndicator = NO;
    self.categoryScroll.alwaysBounceHorizontal = YES;
    [self.leftPane addSubview:self.categoryScroll];

    self.categoryStack = [[UIStackView alloc] initWithFrame:CGRectZero];
    self.categoryStack.axis = UILayoutConstraintAxisHorizontal;
    self.categoryStack.spacing = 6;
    self.categoryStack.alignment = UIStackViewAlignmentCenter;
    self.categoryStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.categoryScroll addSubview:self.categoryStack];

    [NSLayoutConstraint activateConstraints:@[
        [self.categoryStack.leadingAnchor constraintEqualToAnchor:self.categoryScroll.contentLayoutGuide.leadingAnchor constant:6],
        [self.categoryStack.trailingAnchor constraintEqualToAnchor:self.categoryScroll.contentLayoutGuide.trailingAnchor constant:-6],
        [self.categoryStack.topAnchor constraintEqualToAnchor:self.categoryScroll.contentLayoutGuide.topAnchor],
        [self.categoryStack.bottomAnchor constraintEqualToAnchor:self.categoryScroll.contentLayoutGuide.bottomAnchor],
        [self.categoryStack.heightAnchor constraintEqualToAnchor:self.categoryScroll.frameLayoutGuide.heightAnchor],
    ]];

    [self rebuildCategoryButtons];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.backgroundColor = [UIColor clearColor];
    self.table.separatorInset = UIEdgeInsetsMake(0, 12, 0, 0);
    self.table.rowHeight = 54;
    self.table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.leftPane addSubview:self.table];

    self.configBannerButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.configBannerButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.configBannerButton.titleLabel.numberOfLines = 2;
    self.configBannerButton.titleLabel.textAlignment = NSTextAlignmentCenter;
    [self.configBannerButton setTitleColor:XYZPanelAccent() forState:UIControlStateNormal];
    self.configBannerButton.backgroundColor = [XYZPanelAccent() colorWithAlphaComponent:0.10];
    self.configBannerButton.layer.cornerRadius = 10;
    self.configBannerButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.configBannerButton addTarget:self action:@selector(configBannerTapped) forControlEvents:UIControlEventTouchUpInside];
    self.configBannerButton.hidden = YES;
    [self.leftPane addSubview:self.configBannerButton];
}

- (void)rebuildCategoryButtons {
    for (UIView *v in [self.categoryStack.arrangedSubviews copy]) {
        [self.categoryStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    [self.categoryButtons removeAllObjects];

    NSArray<NSString *> *titles = [self categoryTitles];
    if (self.selectedCategory >= (NSInteger)titles.count) {
        self.selectedCategory = 0;
    }
    for (NSInteger i = 0; i < (NSInteger)titles.count; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.tag = i;
        button.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        button.contentEdgeInsets = UIEdgeInsetsMake(4, 9, 4, 9);
        button.layer.cornerRadius = 8;
        button.layer.cornerCurve = kCACornerCurveContinuous;
        [button setTitle:titles[(NSUInteger)i] forState:UIControlStateNormal];
        [button addTarget:self action:@selector(categoryTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.categoryButtons addObject:button];
        [self.categoryStack addArrangedSubview:button];
    }
    [self updateCategoryButtonStyles];
}

- (void)updateConfigBanner {
    XYZConfigVault *vault = [XYZConfigVault shared];
    BOOL ready = [vault hasValidBasePayload];
    self.configBannerButton.hidden = ready;
    if (!ready) {
        NSString *msg = vault.statusDescription;
        if (msg.length == 0) msg = OXS_S_CFG_OFF();
        [self.configBannerButton setTitle:msg forState:UIControlStateNormal];
        self.configBannerButton.enabled = (vault.state != XYZConfigVaultStateLoading);
    }
}

- (void)configBannerTapped {
    [[XYZConfigVault shared] forceRefreshWithCompletion:nil];
    [self updateConfigBanner];
    [self refreshStatus];
}

- (void)buildRightPane {
    self.rightPane = [UIView new];
    self.rightPane.backgroundColor = [UIColor systemGroupedBackgroundColor];

    self.statusLabel = [UILabel new];
    self.statusLabel.numberOfLines = 2;
    self.statusLabel.font = [UIFont systemFontOfSize:11];
    self.statusLabel.textColor = [UIColor secondaryLabelColor];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    [self.rightPane addSubview:self.statusLabel];

    self.rightScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    self.rightScroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.rightScroll.alwaysBounceVertical = YES;
    [self.rightPane addSubview:self.rightScroll];

    self.rightStack = [[UIStackView alloc] initWithFrame:CGRectZero];
    self.rightStack.axis = UILayoutConstraintAxisVertical;
    self.rightStack.spacing = 12;
    self.rightStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.rightScroll addSubview:self.rightStack];

    [NSLayoutConstraint activateConstraints:@[
        [self.rightStack.leadingAnchor constraintEqualToAnchor:self.rightScroll.contentLayoutGuide.leadingAnchor constant:10],
        [self.rightStack.trailingAnchor constraintEqualToAnchor:self.rightScroll.contentLayoutGuide.trailingAnchor constant:-10],
        [self.rightStack.topAnchor constraintEqualToAnchor:self.rightScroll.contentLayoutGuide.topAnchor constant:10],
        [self.rightStack.bottomAnchor constraintEqualToAnchor:self.rightScroll.contentLayoutGuide.bottomAnchor constant:-12],
        [self.rightStack.widthAnchor constraintEqualToAnchor:self.rightScroll.frameLayoutGuide.widthAnchor constant:-20],
    ]];

    UILabel *section = [UILabel new];
    section.text = @"物品修改";
    section.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    section.textColor = [UIColor labelColor];
    [self.rightStack addArrangedSubview:section];

    self.rowsStack = [[UIStackView alloc] initWithFrame:CGRectZero];
    self.rowsStack.axis = UILayoutConstraintAxisVertical;
    self.rowsStack.spacing = 8;
    [self.rightStack addArrangedSubview:self.rowsStack];

    XYZGrantRow *firstRow = [[XYZGrantRow alloc] initWithIndex:1];
    [firstRow.idField addTarget:self action:@selector(rowIDChanged:) forControlEvents:UIControlEventEditingChanged];
    [self.rowsStack addArrangedSubview:firstRow];
    [self updateRowPlaceholders];

    UILabel *outputLabel = [UILabel new];
    outputLabel.text = @"输出类型";
    outputLabel.font = [UIFont systemFontOfSize:12];
    outputLabel.textColor = [UIColor secondaryLabelColor];
    [self.rightStack addArrangedSubview:outputLabel];

    self.outputControl = [[UISegmentedControl alloc] initWithItems:@[ @"充值", @"兑换码", @"邮件" ]];
    self.outputControl.selectedSegmentIndex = 0;
    [self.outputControl.heightAnchor constraintEqualToConstant:36].active = YES;
    [self.rightStack addArrangedSubview:self.outputControl];

    self.addButton = [self actionButtonWithTitle:@"发放物品" action:@selector(addItemTapped)];
    [self.rightStack addArrangedSubview:self.addButton];

    self.batchButton = [self softButtonWithTitle:@"批量发放" action:@selector(batchTapped)];
    [self.rightStack addArrangedSubview:self.batchButton];
}

- (UIButton *)actionButtonWithTitle:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    button.backgroundColor = XYZPanelAccent();
    button.layer.cornerRadius = 11;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [button.heightAnchor constraintEqualToConstant:42].active = YES;
    return button;
}

- (UIButton *)softButtonWithTitle:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:XYZPanelAccent() forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    button.backgroundColor = [XYZPanelAccent() colorWithAlphaComponent:0.12];
    button.layer.cornerRadius = 11;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [button.heightAnchor constraintEqualToConstant:40].active = YES;
    return button;
}

#pragma mark - Categories / items

- (NSArray<NSString *> *)categoryTitles {
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    for (NSDictionary *def in self.categoryDefs) {
        NSString *t = [def[@"title"] isKindOfClass:[NSString class]] ? def[@"title"] : @"";
        if (t.length > 0) [titles addObject:t];
    }
    return titles;
}

static NSArray<NSNumber *> *XYZRangeIDs(int start, int end) {
    if (end < start) return @[];
    NSMutableArray<NSNumber *> *ids = [NSMutableArray arrayWithCapacity:(NSUInteger)(end - start + 1)];
    for (int i = start; i <= end; i++) [ids addObject:@(i)];
    return ids;
}

static NSArray<NSNumber *> *XYZUniqueIDs(NSArray<NSNumber *> *ids) {
    NSMutableOrderedSet<NSNumber *> *set = [NSMutableOrderedSet orderedSetWithArray:ids];
    return set.array;
}

static NSArray<NSDictionary *> *XYZItemsForIDs(NSArray<NSNumber *> *ids,
                                               NSString *prefix,
                                               NSDictionary<NSNumber *, NSString *> *names) {
    NSMutableArray<NSDictionary *> *items = [NSMutableArray arrayWithCapacity:ids.count];
    for (NSNumber *number in ids) {
        NSString *name = names[number];
        if (name.length == 0) {
            name = [NSString stringWithFormat:@"%@ %d", prefix ?: @"", number.intValue];
        }
        [items addObject:@{ @"id": number, @"name": name }];
    }
    [items sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"id"] compare:b[@"id"]];
    }];
    return items;
}

- (void)buildCategoryItems {
    NSArray<NSDictionary *> *defs = [[XYZConfigVault shared] categories];
    NSArray<NSDictionary *> *tableItems = XYZAllItems();
    if (defs.count == 0 || tableItems.count == 0) {
        self.categoryDefs = @[];
        self.categoryItems = @[];
        return;
    }

    NSMutableDictionary<NSNumber *, NSString *> *names = [NSMutableDictionary dictionaryWithCapacity:tableItems.count];
    NSMutableSet<NSNumber *> *known = [NSMutableSet setWithCapacity:tableItems.count];
    for (NSDictionary *item in tableItems) {
        names[item[@"id"]] = item[@"name"];
        [known addObject:item[@"id"]];
    }

    NSMutableArray<NSDictionary *> *validDefs = [NSMutableArray arrayWithCapacity:defs.count];
    NSMutableArray<id> *groups = [NSMutableArray arrayWithCapacity:defs.count];
    NSMutableArray<NSDictionary *> *all = [tableItems mutableCopy];
    NSInteger allIndex = -1;

    for (NSDictionary *def in defs) {
        if (![def isKindOfClass:[NSDictionary class]]) continue;
        [validDefs addObject:def];
        if ([def[@"all"] boolValue]) {
            allIndex = (NSInteger)groups.count;
            [groups addObject:all];
            continue;
        }
        NSMutableArray<NSNumber *> *idList = [NSMutableArray array];
        NSArray *ranges = [def[@"ranges"] isKindOfClass:[NSArray class]] ? def[@"ranges"] : @[];
        for (id r in ranges) {
            if (![r isKindOfClass:[NSArray class]]) continue;
            NSArray *pair = (NSArray *)r;
            if (pair.count >= 2) {
                [idList addObjectsFromArray:XYZRangeIDs([pair[0] intValue], [pair[1] intValue])];
            }
        }
        NSArray *explicitIDs = [def[@"ids"] isKindOfClass:[NSArray class]] ? def[@"ids"] : @[];
        for (id eid in explicitIDs) {
            if ([eid isKindOfClass:[NSNumber class]]) [idList addObject:(NSNumber *)eid];
        }
        NSString *prefix = [def[@"prefix"] isKindOfClass:[NSString class]] ? def[@"prefix"] : @"";
        NSArray<NSDictionary *> *group = XYZItemsForIDs(XYZUniqueIDs(idList), prefix, names);
        [groups addObject:group];

        for (NSDictionary *item in group) {
            if (![known containsObject:item[@"id"]]) {
                [all addObject:item];
                [known addObject:item[@"id"]];
            }
        }
    }

    [all sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"id"] compare:b[@"id"]];
    }];
    if (allIndex >= 0 && allIndex < (NSInteger)groups.count) {
        groups[(NSUInteger)allIndex] = all;
    }

    self.categoryDefs = [validDefs copy];
    self.categoryItems = [groups copy];
}

- (void)reloadItems {
    NSArray<NSDictionary *> *base = self.selectedCategory < self.categoryItems.count
        ? self.categoryItems[self.selectedCategory]
        : @[];
    NSString *query = [self.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (query.length == 0) {
        self.items = base;
    } else {
        NSMutableArray<NSDictionary *> *filtered = [NSMutableArray array];
        NSString *lower = query.lowercaseString;
        for (NSDictionary *item in base) {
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

- (void)categoryTapped:(UIButton *)sender {
    self.selectedCategory = sender.tag;
    [self updateCategoryButtonStyles];
    [self updateRowPlaceholders];
    [self reloadItems];
}

- (void)updateCategoryButtonStyles {
    for (NSUInteger i = 0; i < self.categoryButtons.count; i++) {
        UIButton *button = self.categoryButtons[i];
        BOOL selected = (NSInteger)i == self.selectedCategory;
        button.backgroundColor = selected ? XYZPanelAccent()
                                          : [UIColor tertiarySystemFillColor];
        [button setTitleColor:selected ? [UIColor whiteColor] : [UIColor labelColor]
                     forState:UIControlStateNormal];
    }
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    [self reloadItems];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

#pragma mark - Rows

- (NSArray<XYZGrantRow *> *)rows {
    NSMutableArray<XYZGrantRow *> *rows = [NSMutableArray array];
    for (UIView *view in self.rowsStack.arrangedSubviews) {
        if ([view isKindOfClass:[XYZGrantRow class]]) [rows addObject:(XYZGrantRow *)view];
    }
    return rows;
}

- (void)renumberRows {
    NSArray<XYZGrantRow *> *rows = [self rows];
    for (NSInteger i = 0; i < rows.count; i++) {
        rows[i].titleLabel.text = [NSString stringWithFormat:@"物品 %ld", (long)(i + 1)];
    }
}

- (NSInteger)blankRowCount {
    NSInteger count = 0;
    for (XYZGrantRow *row in [self rows]) {
        if ([row itemID] <= 0) count++;
    }
    return count;
}

- (void)updateRowPlaceholders {
    BOOL heroTab = NO;
    if (self.selectedCategory >= 0 && self.selectedCategory < (NSInteger)self.categoryDefs.count) {
        heroTab = [self.categoryDefs[(NSUInteger)self.selectedCategory][@"hero_tab"] boolValue];
    }
    for (XYZGrantRow *row in [self rows]) {
        row.amountField.placeholder = heroTab ? @"等级" : @"数量";
        row.qualityField.placeholder = heroTab ? @"星级" : @"品质";
    }
}

- (XYZGrantRow *)addRowAbove {
    NSArray<XYZGrantRow *> *rows = [self rows];
    if (rows.count >= 4) return nil;
    // Batch mode keeps at most one empty input row on screen.
    if ([self blankRowCount] >= 1) return nil;

    XYZGrantRow *row = [[XYZGrantRow alloc] initWithIndex:1];
    [row.idField addTarget:self action:@selector(rowIDChanged:) forControlEvents:UIControlEventEditingChanged];
    [self.rowsStack insertArrangedSubview:row atIndex:0];
    [self renumberRows];
    [self updateRowPlaceholders];
    return row;
}

- (void)rowIDChanged:(UITextField *)field {
    if (!self.batchMode) return;
    XYZGrantRow *row = (XYZGrantRow *)field.superview.superview;
    if (![row isKindOfClass:[XYZGrantRow class]]) return;
    if (self.rowsStack.arrangedSubviews.firstObject != row) return;
    if (field.text.length == 0) return;
    [self addRowAbove];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"cell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
    NSDictionary *item = self.items[indexPath.row];
    cell.textLabel.text = item[@"name"];
    cell.textLabel.font = [UIFont systemFontOfSize:13];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"编号 %@", item[@"id"]];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:11];
    cell.accessoryType = UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *item = self.items[indexPath.row];
    XYZGrantRow *row = [self.rows lastObject];
    row.idField.text = [item[@"id"] stringValue];
}

#pragma mark - Granting

- (int)outputTypeValue {
    // Original panel order: 不发送(0), 充值(1), 兑换码(2), 邮件(3).
    return (int)self.outputControl.selectedSegmentIndex + 1;
}

- (BOOL)validateItemID:(int)itemID {
    XYZConfigVault *vault = [XYZConfigVault shared];
    if (![vault hasValidBasePayload]) {
        [vault ensureFreshIfNeeded];
        [self alert:(vault.state == XYZConfigVaultStateLoading ? OXS_E_CFG_LOAD() : OXS_E_CFG_MISS())];
        return NO;
    }
    if (![[XYZLicenseManager shared] hasFreshOnlineCheck]) {
        [self alert:@"已离线超过 10 分钟，请先联网验证后再使用。"];
        return NO;
    }
    if (![[XYZLicenseManager shared] canGrantItemID:itemID]) {
        [self alert:@"游客模式仅支持金币（编号 2），请先激活卡密后再使用完整物品。"];
        return NO;
    }
    return YES;
}

- (void)addItemTapped {
    XYZGrantRow *row = [self.rows lastObject];
    if (!row || [row itemID] <= 0) {
        [self alert:@"请先选择或输入物品编号"];
        return;
    }
    if (![self validateItemID:[row itemID]]) return;

    self.addButton.enabled = NO;
    __weak typeof(self) weakSelf = self;
    [IL2CPPBridge grantItemID:[row itemID]
                       amount:[row amount]
                      quality:[row quality]
                   outputType:[self outputTypeValue]
                   completion:^(BOOL ok, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        self.addButton.enabled = YES;
        if (!ok) {
            [self alert:error.localizedDescription ?: @"发放失败"];
            return;
        }
        [self showSuccessAnimation];
    }];
}

- (void)batchTapped {
    if (!self.batchMode) {
        self.batchMode = YES;
        [self.batchButton setTitle:@"执行批量发放" forState:UIControlStateNormal];
        if ([self rows].count < 4) [self addRowAbove];
        return;
    }

    NSMutableArray<XYZGrantRow *> *filled = [NSMutableArray array];
    for (XYZGrantRow *row in [self rows]) {
        if ([row itemID] > 0) [filled addObject:row];
    }
    if (filled.count == 0) {
        [self alert:@"请先填写至少一个物品编号"];
        return;
    }
    for (XYZGrantRow *row in filled) {
        if (![self validateItemID:[row itemID]]) return;
    }

    self.batchButton.enabled = NO;
    self.addButton.enabled = NO;
    [self grantRows:filled index:0];
}

- (void)grantRows:(NSArray<XYZGrantRow *> *)rows index:(NSInteger)index {
    if (index >= rows.count) {
        [self finishBatchSuccess];
        return;
    }
    XYZGrantRow *row = rows[index];
    __weak typeof(self) weakSelf = self;
    [IL2CPPBridge grantItemID:[row itemID]
                       amount:[row amount]
                      quality:[row quality]
                   outputType:[self outputTypeValue]
                   completion:^(BOOL ok, NSError *error) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!ok) {
            [self finishBatch];
            [self alert:error.localizedDescription ?: @"发放失败"];
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [self grantRows:rows index:index + 1];
        });
    }];
}

- (void)finishBatch {
    self.batchButton.enabled = YES;
    self.addButton.enabled = YES;
    self.batchMode = NO;
    [self.batchButton setTitle:@"批量发放" forState:UIControlStateNormal];
}

- (void)finishBatchSuccess {
    [self finishBatch];
    [self showSuccessAnimation];
}

#pragma mark - Success animation

- (void)showSuccessAnimation {
    UIView *dim = [[UIView alloc] initWithFrame:self.view.bounds];
    dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:dim];

    CGFloat cardWidth = 140, cardHeight = 140;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake((self.view.bounds.size.width - cardWidth) / 2,
                                                            (self.view.bounds.size.height - cardHeight) / 2,
                                                            cardWidth, cardHeight)];
    card.backgroundColor = [UIColor systemBackgroundColor];
    card.layer.cornerRadius = 16;
    card.transform = CGAffineTransformMakeScale(0.85, 0.85);
    [dim addSubview:card];

    CAShapeLayer *circle = [CAShapeLayer layer];
    circle.frame = card.bounds;
    circle.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(30, 22, 80, 80)].CGPath;
    circle.fillColor = [UIColor clearColor].CGColor;
    circle.strokeColor = [UIColor systemGreenColor].CGColor;
    circle.lineWidth = 4;
    circle.strokeEnd = 0;
    [card.layer addSublayer:circle];

    CAShapeLayer *check = [CAShapeLayer layer];
    check.frame = card.bounds;
    UIBezierPath *checkPath = [UIBezierPath bezierPath];
    [checkPath moveToPoint:CGPointMake(48, 62)];
    [checkPath addLineToPoint:CGPointMake(63, 77)];
    [checkPath addLineToPoint:CGPointMake(92, 48)];
    check.path = checkPath.CGPath;
    check.fillColor = [UIColor clearColor].CGColor;
    check.strokeColor = [UIColor systemGreenColor].CGColor;
    check.lineWidth = 6;
    check.lineCap = kCALineCapRound;
    check.lineJoin = kCALineJoinRound;
    check.strokeEnd = 0;
    [card.layer addSublayer:check];

    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, 108, cardWidth, 24)];
    label.text = @"发放成功";
    label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    label.textAlignment = NSTextAlignmentCenter;
    [card addSubview:label];

    CABasicAnimation *draw = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
    draw.fromValue = @0;
    draw.toValue = @1;
    draw.duration = 0.35;
    draw.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    draw.fillMode = kCAFillModeForwards;
    draw.removedOnCompletion = NO;
    [circle addAnimation:draw forKey:@"draw"];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [check addAnimation:draw forKey:@"draw"];
    });

    [UIView animateWithDuration:0.22 animations:^{
        card.transform = CGAffineTransformIdentity;
    }];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.35 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [UIView animateWithDuration:0.25 animations:^{
            dim.alpha = 0;
        } completion:^(BOOL finished) {
            [dim removeFromSuperview];
        }];
    });
}

#pragma mark - Status / actions

- (void)refreshStatus {
    XYZLicenseManager *lm = [XYZLicenseManager shared];
    NSString *mode = @"未授权";
    if (lm.mode == XYZLicenseModeOffline) {
        mode = [NSString stringWithFormat:@"离线（%@）", lm.licenseRemainingDescription];
    } else if (lm.mode == XYZLicenseModeOnline) {
        mode = @"在线授权";
    } else if (lm.mode == XYZLicenseModeGuest) {
        mode = [NSString stringWithFormat:@"游客（剩余 %@）", lm.guestRemainingDescription];
    }
    NSString *online = lm.hasFreshOnlineCheck ? @"联网正常" : @"需联网验证";
    NSString *tier = [lm hasFeature:OXS_F_ADV()] ? @"升级版" : @"基础版";
    XYZConfigVault *vault = [XYZConfigVault shared];
    if (![vault hasValidBasePayload]) {
        NSString *cfg = (vault.state == XYZConfigVaultStateLoading) ? OXS_S_CFG_SYNC() : @"配置未加载";
        self.statusLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@", tier, mode, cfg];
    } else {
        self.statusLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@", tier, mode, online];
    }
}

- (void)closeTapped {
    // v40.0.86 observation anchors: the game becomes visible when this panel is
    // dismissed. Extend the existing watch window (no new start line / reset).
    XYZTraceC("ui: panel close tapped");
    [XYZRequestFilter extendRequestWatchForSeconds:180];
    [self dismissViewControllerAnimated:YES completion:^{
        XYZTraceC("ui: panel dismissed");
    }];
}

- (void)licenseTapped {
    XYZActivationViewController *vc = [XYZActivationViewController new];
    __weak typeof(self) weakSelf = self;
    vc.completion = ^(BOOL activated) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf refreshFeatureButton];
            [weakSelf refreshStatus];
        });
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    XYZPanelStyleNav(nav);
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)diagnosticsTapped {
    NSString *text = [IL2CPPBridge diagnostics];
    if ([[XYZConfigVault shared] hasAdvancedPayload]) {
        text = [text stringByAppendingFormat:@"\n\n%@", [XYZAdvanced diagnostics]];
    } else {
        text = [text stringByAppendingString:@"\n\n（当前版本未加载高级诊断配置）"];
    }
    UITextViewController *vc = [[UITextViewController alloc] initWithText:text title:@"系统诊断"];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    XYZPanelStyleNav(nav);
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)featuresTapped {
    XYZLicenseManager *lm = [XYZLicenseManager shared];
    if (![lm hasFreshOnlineCheck]) {
        [self alert:@"已离线超过 10 分钟，请先联网验证后再使用。"];
        return;
    }
    if (![lm hasFeature:OXS_F_ADV()]) {
        [self alert:@"高级功能需要用升级版卡密激活后使用。"];
        return;
    }
    XYZConfigVault *vault = [XYZConfigVault shared];
    if (![vault hasAdvancedPayload]) {
        [vault ensureFreshIfNeeded];
        [self alert:(vault.state == XYZConfigVaultStateLoading ? OXS_E_CFG_LOAD() : OXS_E_CFG_ADV())];
        return;
    }
    XYZFeaturesViewController *vc = [XYZFeaturesViewController new];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    XYZPanelStyleNav(nav);
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)alert:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"提示"
                                                               message:message
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end

#pragma mark - Text viewer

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
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    UITextView *tv = [[UITextView alloc] initWithFrame:self.view.bounds];
    tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    tv.editable = NO;
    tv.backgroundColor = [UIColor systemBackgroundColor];
    tv.textContainerInset = UIEdgeInsetsMake(12, 10, 12, 10);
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

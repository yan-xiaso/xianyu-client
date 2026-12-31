#import "XYZFeaturesViewController.h"
#import "XYZAdvanced.h"
#import "XYZConfigVault.h"
#import "XYZRequestFilter.h"
#import "XYZVersion.h"
#import "XYZI2.h"
#import "XYZGlassUI.h"
#import <errno.h>
#import <math.h>
#import <string.h>
#import <dispatch/dispatch.h>
#import <QuartzCore/QuartzCore.h>

static BOOL XYZParseInt32Decimal(NSString *text, BOOL allowZero, int32_t *out) {
    if (out) *out = 0;
    if (![text isKindOfClass:[NSString class]] || text.length == 0 || text.length > 10) return NO;
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (c < '0' || c > '9') return NO;
    }
    long long v = text.longLongValue;
    if (v < (allowZero ? 0 : 1) || v > 2147483647LL) return NO;
    if (out) *out = (int32_t)v;
    return YES;
}

#pragma mark - Shared UI style (Liquid Glass v41.0.19)

static UIColor *XYZUIBackground(void) { return XYZGlassCanvasBaseColor(); }
static UIColor *XYZUICardColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:0.10 green:0.14 blue:0.19 alpha:0.46];
        }
        return [UIColor colorWithWhite:1.0 alpha:0.62];
    }];
}
static UIColor *XYZUIAccentColor(void) { return XYZGlassAccent(); }
static UIColor *XYZUIInkColor(void) { return [UIColor labelColor]; }
static UIColor *XYZUISubColor(void) { return [UIColor secondaryLabelColor]; }

static UILabel *XYZUIMakeLabel(NSString *text, UIFont *font, UIColor *color) {
    UILabel *l = [UILabel new];
    l.text = text;
    l.font = font;
    l.textColor = color;
    l.numberOfLines = 0;
    l.translatesAutoresizingMaskIntoConstraints = NO;
    return l;
}

static UIView *XYZUIMakeCard(void) {
    return XYZGlassMakeCard(15, NO);
}

static UIImageView *XYZUIMakeIcon(NSString *symbol, UIColor *tint, CGFloat pointSize) {
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:pointSize
                                                                                       weight:UIImageSymbolWeightMedium];
    UIImage *img = symbol.length ? [UIImage systemImageNamed:symbol withConfiguration:cfg] : nil;
    UIImageView *iv = [[UIImageView alloc] initWithImage:img];
    iv.tintColor = tint;
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.translatesAutoresizingMaskIntoConstraints = NO;
    return iv;
}

static UIButton *XYZUIMakeFilledButton(NSString *title) {
    return XYZGlassMakePrimaryButton(title, 40, 12);
}

static UIButton *XYZUIMakeSoftButton(NSString *title, UIColor *tint) {
    return XYZGlassMakeTintedButton(title, tint, 40, 12, 13);
}

static UIButton *XYZUIMakeSmallSoftButton(NSString *title, UIColor *tint) {
    UIButton *b = XYZGlassMakeTintedButton(title, tint, 28, 9, 11);
    b.contentEdgeInsets = UIEdgeInsetsMake(0, 8, 0, 8);
    [b setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    return b;
}

static UIButton *XYZUIMakeIconButton(NSString *symbol, NSString *fallbackTitle) {
    XYZGlassButton *b = XYZGlassMakeTintedButton(nil, XYZUIAccentColor(), 38, 11, 12);
    UIImage *img = [UIImage systemImageNamed:symbol
                           withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15
                                                                                               weight:UIImageSymbolWeightSemibold]];
    if (img) {
        [b setImage:[img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
    } else {
        [b setTitle:fallbackTitle forState:UIControlStateNormal];
    }
    [b.widthAnchor constraintEqualToConstant:38].active = YES;
    return b;
}

@interface XYZUICardButton : XYZGlassButton
@end

@implementation XYZUICardButton
@end

// Whole-card navigation row: icon + title + subtitle + chevron.
static UIButton *XYZUIMakeMenuCard(NSString *title, NSString *subtitle, NSString *symbol,
                                   BOOL muted, id target, SEL action) {
    XYZUICardButton *b = [[XYZUICardButton alloc] initWithGlassStyle:XYZGlassButtonStyleCard
                                                           tintColor:XYZUIAccentColor()
                                                        cornerRadius:15];
    b.translatesAutoresizingMaskIntoConstraints = NO;

    UIColor *ink = muted ? XYZUISubColor() : XYZUIInkColor();
    UIColor *tint = muted ? XYZUISubColor() : XYZUIAccentColor();
    UIImageView *icon = XYZUIMakeIcon(symbol ?: @"circle", tint, 15);
    UILabel *t = XYZUIMakeLabel(title, XYZGlassRoundedFont(15, UIFontWeightSemibold), ink);
    t.numberOfLines = 1;
    t.lineBreakMode = NSLineBreakByTruncatingTail;
    UILabel *s = XYZUIMakeLabel(subtitle ?: @"", [UIFont systemFontOfSize:12], XYZUISubColor());
    UIImageView *chev = XYZUIMakeIcon(@"chevron.right", [UIColor tertiaryLabelColor], 11);

    [b addSubview:icon];
    [b addSubview:t];
    [b addSubview:s];
    [b addSubview:chev];
    [NSLayoutConstraint activateConstraints:@[
        [icon.leadingAnchor constraintEqualToAnchor:b.leadingAnchor constant:12],
        [icon.centerYAnchor constraintEqualToAnchor:b.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:22],
        [icon.heightAnchor constraintEqualToConstant:22],
        [t.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],
        [t.topAnchor constraintEqualToAnchor:b.topAnchor constant:11],
        [t.trailingAnchor constraintLessThanOrEqualToAnchor:chev.leadingAnchor constant:-8],
        [s.leadingAnchor constraintEqualToAnchor:t.leadingAnchor],
        [s.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:3],
        [s.trailingAnchor constraintLessThanOrEqualToAnchor:chev.leadingAnchor constant:-8],
        [s.bottomAnchor constraintEqualToAnchor:b.bottomAnchor constant:-11],
        [chev.trailingAnchor constraintEqualToAnchor:b.trailingAnchor constant:-12],
        [chev.centerYAnchor constraintEqualToAnchor:b.centerYAnchor],
        [chev.widthAnchor constraintEqualToConstant:14],
        [chev.heightAnchor constraintEqualToConstant:14],
    ]];
    if (target && action) [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

static UILabel *XYZUIMakeSectionLabel(NSString *text) {
    UILabel *l = XYZUIMakeLabel(text, [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold], XYZUISubColor());
    l.numberOfLines = 1;
    return l;
}

@interface XYZSidebarButton : UIButton
@property (nonatomic, strong) UIImageView *sideIcon;
@property (nonatomic, strong) UILabel *sideLabel;
@property (nonatomic, assign) BOOL isActiveTab;
- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol;
- (void)setActive:(BOOL)active;
@end

@implementation XYZSidebarButton

- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.layer.cornerRadius = 11;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        _sideIcon = XYZUIMakeIcon(symbol ?: @"circle", XYZUISubColor(), 13);
        _sideLabel = XYZUIMakeLabel(title, XYZGlassRoundedFont(13, UIFontWeightMedium), XYZUIInkColor());
        _sideLabel.numberOfLines = 1;
        [self addSubview:_sideIcon];
        [self addSubview:_sideLabel];
        [NSLayoutConstraint activateConstraints:@[
            [self.heightAnchor constraintEqualToConstant:42],
            [_sideIcon.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:9],
            [_sideIcon.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_sideIcon.widthAnchor constraintEqualToConstant:18],
            [_sideIcon.heightAnchor constraintEqualToConstant:18],
            [_sideLabel.leadingAnchor constraintEqualToAnchor:_sideIcon.trailingAnchor constant:7],
            [_sideLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-4],
            [_sideLabel.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        ]];
        self.accessibilityLabel = title;
    }
    return self;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    [UIView animateWithDuration:0.14 animations:^{
        self.transform = highlighted ? CGAffineTransformMakeScale(0.96, 0.96) : CGAffineTransformIdentity;
    }];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (!previousTraitCollection ||
        [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        UIColor *accent = [XYZUIAccentColor() resolvedColorWithTraitCollection:self.traitCollection];
        self.layer.borderColor = self.isActiveTab
            ? [accent colorWithAlphaComponent:0.38f].CGColor
            : [UIColor clearColor].CGColor;
    }
}

- (void)setActive:(BOOL)active {
    self.isActiveTab = active;
    UIColor *accent = [XYZUIAccentColor() resolvedColorWithTraitCollection:self.traitCollection];
    void (^apply)(void) = ^{
        self.backgroundColor = active ? [XYZUIAccentColor() colorWithAlphaComponent:0.16f] : [UIColor clearColor];
        self.layer.borderWidth = active ? 0.85f : 0.0f;
        self.layer.borderColor = active ? [accent colorWithAlphaComponent:0.38f].CGColor : [UIColor clearColor].CGColor;
        self.sideLabel.textColor = active ? XYZUIAccentColor() : XYZUIInkColor();
        self.sideLabel.font = XYZGlassRoundedFont(13, (active ? UIFontWeightSemibold : UIFontWeightMedium));
        self.sideIcon.tintColor = active ? XYZUIAccentColor() : XYZUISubColor();
    };
    if (UIAccessibilityIsReduceMotionEnabled() || !self.window) {
        apply();
    } else {
        [UIView animateWithDuration:0.22 animations:apply];
    }
}

@end

@interface XYZRoleCardCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIImageView *avatar;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIImageView *chevron;
- (void)configureWithRole:(NSDictionary *)role batch:(BOOL)batch selected:(BOOL)selected;
@end

@implementation XYZRoleCardCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _card = XYZUIMakeCard();
        _avatar = XYZUIMakeIcon(@"person.fill", XYZUIAccentColor(), 13);
        _avatar.contentMode = UIViewContentModeCenter;
        _avatar.backgroundColor = [XYZUIAccentColor() colorWithAlphaComponent:0.12f];
        _avatar.layer.cornerRadius = 14;
        _avatar.layer.masksToBounds = YES;
        _nameLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold], XYZUIInkColor());
        _nameLabel.numberOfLines = 1;
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _detailLabel = XYZUIMakeLabel(@"", [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightRegular], XYZUISubColor());
        _detailLabel.numberOfLines = 1;
        _chevron = XYZUIMakeIcon(@"chevron.right", [UIColor tertiaryLabelColor], 11);

        [_card addSubview:_avatar];
        [_card addSubview:_nameLabel];
        [_card addSubview:_detailLabel];
        [_card addSubview:_chevron];
        [self.contentView addSubview:_card];
        [NSLayoutConstraint activateConstraints:@[
            [_card.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:12],
            [_card.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-12],
            [_card.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4],
            [_card.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-4],
            [_avatar.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:10],
            [_avatar.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor],
            [_avatar.widthAnchor constraintEqualToConstant:28],
            [_avatar.heightAnchor constraintEqualToConstant:28],
            [_nameLabel.leadingAnchor constraintEqualToAnchor:_avatar.trailingAnchor constant:10],
            [_nameLabel.topAnchor constraintEqualToAnchor:_card.topAnchor constant:10],
            [_nameLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_chevron.leadingAnchor constant:-6],
            [_detailLabel.leadingAnchor constraintEqualToAnchor:_nameLabel.leadingAnchor],
            [_detailLabel.topAnchor constraintEqualToAnchor:_nameLabel.bottomAnchor constant:2],
            [_detailLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_chevron.leadingAnchor constant:-6],
            [_detailLabel.bottomAnchor constraintLessThanOrEqualToAnchor:_card.bottomAnchor constant:-9],
            [_chevron.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-10],
            [_chevron.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor],
            [_chevron.widthAnchor constraintEqualToConstant:12],
            [_chevron.heightAnchor constraintEqualToConstant:12],
        ]];
    }
    return self;
}

- (void)configureWithRole:(NSDictionary *)role batch:(BOOL)batch selected:(BOOL)selected {
    self.nameLabel.text = [NSString stringWithFormat:@"%@", role[@"name"] ?: @"角色"];
    self.detailLabel.text = [NSString stringWithFormat:@"等级 %@  ·  %d 星  ·  编号 %@",
                             role[@"level"] ?: @"?", [role[@"star"] intValue], role[@"id"] ?: @"?"];
    if (batch) {
        self.avatar.image = [UIImage systemImageNamed:(selected ? @"checkmark.circle.fill" : @"circle")
                                       withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17
                                                                                                                                       weight:UIImageSymbolWeightMedium]];
        self.avatar.tintColor = selected ? XYZUIAccentColor() : [UIColor tertiaryLabelColor];
        self.avatar.backgroundColor = selected ? [XYZUIAccentColor() colorWithAlphaComponent:0.14f]
                                               : [UIColor tertiarySystemFillColor];
        self.chevron.hidden = YES;
    } else {
        self.avatar.image = [UIImage systemImageNamed:@"person.fill"
                                       withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13
                                                                                                                                       weight:UIImageSymbolWeightMedium]];
        self.avatar.tintColor = XYZUIAccentColor();
        self.avatar.backgroundColor = [XYZUIAccentColor() colorWithAlphaComponent:0.12f];
        self.chevron.hidden = NO;
    }
    self.card.layer.borderWidth = (batch && selected) ? 1.0f : 0.0f;
    self.card.layer.borderColor = (batch && selected)
        ? [XYZUIAccentColor() colorWithAlphaComponent:0.55f].CGColor
        : [UIColor clearColor].CGColor;
}

@end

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
    XYZGlassInstallBackdrop(self);

    UIView *card = XYZGlassMakeCard(16, YES);
    [self.view addSubview:card];

    UITextView *tv = [UITextView new];
    tv.editable = NO;
    tv.alwaysBounceVertical = YES;
    tv.backgroundColor = [UIColor clearColor];
    tv.textContainerInset = UIEdgeInsetsMake(12, 10, 12, 10);
    tv.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    tv.textColor = XYZUIInkColor();
    tv.text = self.text;
    tv.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:tv];
    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12],
        [card.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [card.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [card.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-12],
        [tv.topAnchor constraintEqualToAnchor:card.topAnchor],
        [tv.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [tv.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [tv.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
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
    XYZConfigVault *v = [XYZConfigVault shared];
    NSArray<NSString *> *a = [v advArrayForKey:@"equip_attrs"];
    NSArray<NSString *> *b = [v advArrayForKey:@"equip_incs"];
    if (a.count == 0 && b.count == 0) return @[];
    NSMutableArray<NSString *> *all = [NSMutableArray arrayWithCapacity:a.count + b.count];
    [all addObjectsFromArray:a];
    [all addObjectsFromArray:b];
    return all;
}

static NSString *XYZEFormatAttrValue(float v) {
    if (fabsf(v - roundf(v)) < 1e-4f && fabsf(v) < 1e9f)
        return [NSString stringWithFormat:@"%.0f", v];
    return [NSString stringWithFormat:@"%.4f", v];
}

// Fengye 0.14.2 _FPEEditDecimal rules: length 1..24, optional sign, integer
// part <= 1e9, optional decimal point with 1..6 digits, finite float32 value.
static BOOL XYZEParseAttrText(NSString *text, double *outVal, NSString **outWhy) {
    if (outVal) *outVal = 0.0;
    if (outWhy) *outWhy = nil;
    if (![text isKindOfClass:[NSString class]] || text.length < 1 || text.length > 24) {
        if (outWhy) *outWhy = @"长度需为 1 到 24 个字符";
        return NO;
    }
    NSError *reErr = nil;
    NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:@"^[+-]?[0-9]+(\\.[0-9]{1,6})?$"
                                                                          options:0 error:&reErr];
    if (!rx || [rx numberOfMatchesInString:text options:0 range:NSMakeRange(0, text.length)] != 1) {
        if (outWhy) *outWhy = @"格式无效：可选正负号、整数、最多 6 位小数（不允许空格/科学计数法）";
        return NO;
    }
    double d = [text doubleValue];
    if (!isfinite(d) || d < -1e9 || d > 1e9) {
        if (outWhy) *outWhy = @"数值超出范围（-1e9 到 1e9）";
        return NO;
    }
    float f = (float)d;
    if (!isfinite(f)) {
        if (outWhy) *outWhy = @"超出浮点范围";
        return NO;
    }
    if (outVal) *outVal = (double)f;
    return YES;
}

// Find the shortest decimal text (0..6 decimals) that round-trips to the exact
// same float32 bits; empty string when not representable (user must retype).
static NSString *XYZEPreciseAttrText(float v) {
    if (v == 0.0f) return @"0";
    for (int p = 0; p <= 6; p++) {
        NSString *s = [NSString stringWithFormat:@"%.*f", p, (double)v];
        if (s.length > 24) continue;
        double d = [s doubleValue];
        float f = (float)d;
        uint32_t bb = 0, fb = 0;
        memcpy(&bb, &v, 4);
        memcpy(&fb, &f, 4);
        if (bb == fb) return s;
    }
    return @"";
}

static NSString *XYZEquipAttrDisplayName(NSString *key) {
    if (key.length == 0) return @"";
    NSDictionary<NSString *, NSString *> *names = [[XYZConfigVault shared] advEquipLabels];
    return names[key] ?: key;
}

static NSString *XYZESlotAttrLabel(NSString *key) {
    if (![key isKindOfClass:[NSString class]] || key.length == 0) return @"（未知类型）";
    XYZConfigVault *v = [XYZConfigVault shared];
    NSDictionary<NSString *, NSString *> *names = [v advEslotLabels];
    NSString *n = names[key];
    if (n) return n;
    NSString *pfx = [v advEslotPrefix];
    NSString *s = (pfx.length > 0) ? [key stringByReplacingOccurrencesOfString:pfx withString:@"属性"] : key;
    return [NSString stringWithFormat:@"%@（未核验）", s];
}

static void XYZPopAndRun(UIViewController *vc, dispatch_block_t block) {
    UINavigationController *nav = vc.navigationController;
    if (!nav) {
        if (block) dispatch_async(dispatch_get_main_queue(), block);
        return;
    }
    [nav popViewControllerAnimated:YES];
    if (!block) return;
    id<UIViewControllerTransitionCoordinator> tc = nav.transitionCoordinator;
    if (tc) {
        [tc animateAlongsideTransition:nil completion:^(__unused id<UIViewControllerTransitionCoordinatorContext> ctx) {
            dispatch_async(dispatch_get_main_queue(), block);
        }];
    } else {
        dispatch_async(dispatch_get_main_queue(), block);
    }
}

@interface XYZEquipmentSlotPickerViewController : UITableViewController
@property (nonatomic, assign) NSInteger eqIndex;
@property (nonatomic, assign) int64_t uniqueId;
@property (nonatomic, assign) NSInteger slotIndex;
@property (nonatomic, copy) NSArray<NSNumber *> *targetSlots;
@property (nonatomic, copy) NSArray<NSNumber *> *expectedSlotIDs;
@property (nonatomic, strong) NSDictionary *slotInfo;
@property (nonatomic, copy) NSArray<NSDictionary *> *currentSlots;
@property (nonatomic, copy) NSArray<NSDictionary *> *configRows;
@property (nonatomic, copy) NSArray<NSString *> *attrKeys;
@property (nonatomic, copy) NSDictionary<NSString *, NSArray<NSDictionary *> *> *rowsByAttr;
@property (nonatomic, copy) void (^onPickRow)(NSDictionary *row);
@property (nonatomic, copy) NSString *customTitle;
@end

@implementation XYZEquipmentSlotPickerViewController

- (BOOL)isMultiSlotMode {
    return self.targetSlots.count > 1;
}

- (NSString *)formattedSlots:(NSArray<NSNumber *> *)slots {
    NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithCapacity:slots.count];
    for (NSNumber *n in slots) [parts addObject:[NSString stringWithFormat:@"%ld", (long)(n.integerValue + 1)]];
    return [parts componentsJoinedByString:@", "];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    if (self.customTitle.length > 0) {
        self.title = self.customTitle;
    } else if ([self isMultiSlotMode]) {
        self.title = [NSString stringWithFormat:@"批量修改 %lu 个槽位", (unsigned long)self.targetSlots.count];
    } else {
        self.title = [NSString stringWithFormat:@"修改槽 %ld", (long)(self.slotIndex + 1)];
    }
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
        return @"同一属性可重复放入多个或全部槽位。";
    }
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.rowsByAttr[self.attrKeys[section]].count;
}

- (NSString *)slotOwnerOfAttr:(NSString *)attr excludingSlot:(NSInteger)slot {
    NSMutableArray<NSString *> *hits = [NSMutableArray array];
    for (NSDictionary *s in self.currentSlots) {
        if (![self isMultiSlotMode] && [s[@"index"] integerValue] == slot) continue;
        if ([s[@"attr"] isEqualToString:attr]) {
            [hits addObject:[NSString stringWithFormat:@"槽%ld", (long)([s[@"index"] integerValue] + 1)]];
        }
    }
    if (hits.count == 0) return nil;
    return [NSString stringWithFormat:@"%@已选", [hits componentsJoinedByString:@"/"]];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"XYZSlotRowCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
    }
    NSDictionary *row = self.rowsByAttr[self.attrKeys[indexPath.section]][indexPath.row];
    int32_t rid = [row[@"id"] intValue];
    int32_t curID = (self.onPickRow || [self isMultiSlotMode]) ? -1 : [self.slotInfo[@"id"] intValue];
    NSString *owner = self.onPickRow ? nil : [self slotOwnerOfAttr:row[@"attr"] ?: @"" excludingSlot:self.slotIndex];
    cell.textLabel.text = [NSString stringWithFormat:@"编号 %d · 配置值 %@", rid, row[@"val"]];
    NSString *detail = [NSString stringWithFormat:@"类型 %@ · 颜色 %@ · 概率 %@",
                        row[@"type"], row[@"color"], row[@"prob"]];
    if (rid == curID) {
        detail = [detail stringByAppendingString:@" · 当前槽"];
        cell.accessoryType = UITableViewCellAccessoryCheckmark;
        cell.textLabel.textColor = XYZUIAccentColor();
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    } else {
        if (owner) detail = [detail stringByAppendingFormat:@" · %@", owner];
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
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *row = self.rowsByAttr[self.attrKeys[indexPath.section]][indexPath.row];
    int32_t rid = [row[@"id"] intValue];
    NSString *attrLabel = XYZESlotAttrLabel(row[@"attr"] ?: @"");

    if (self.onPickRow) {
        void (^cb)(NSDictionary *) = [self.onPickRow copy];
        XYZPopAndRun(self, ^{ if (cb) cb(row); });
        return;
    }

    if ([self isMultiSlotMode]) {
        NSString *slotsText = [self formattedSlots:self.targetSlots];
        NSString *msg = [NSString stringWithFormat:
            @"将槽位 [%@] 共 %lu 个槽统一替换为：\n编号 %d · %@ · 配置值 %@\n\n将写入游戏存档并保存，同一属性可放入多个槽位。",
            slotsText, (unsigned long)self.targetSlots.count, rid, attrLabel, row[@"val"]];
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"确认批量替换词条"
                                                                    message:msg
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        __weak typeof(self) weakSelf = self;
        [ac addAction:[UIAlertAction actionWithTitle:@"确定写入" style:UIAlertActionStyleDestructive
            handler:^(UIAlertAction *a) {
                [weakSelf applyRow:row toSlots:weakSelf.targetSlots];
            }]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }

    int32_t curID = [self.slotInfo[@"id"] intValue];
    BOOL canAll = self.currentSlots.count > 1;
    if (rid == curID && !canAll) {
        [self showTitle:@"词条未变化" message:@"与原槽相同，未写入"];
        return;
    }
    NSString *tail = nil;
    if (rid != curID && canAll) {
        tail = [NSString stringWithFormat:@"可仅替换当前槽，或一键将该词条应用到全部 %lu 个槽位。",
                (unsigned long)self.currentSlots.count];
    } else if (canAll) {
        tail = [NSString stringWithFormat:@"当前槽已是该词条，可一键应用到全部 %lu 个槽位。",
                (unsigned long)self.currentSlots.count];
    } else {
        tail = @"将写入游戏存档并保存。";
    }
    NSString *msg = [NSString stringWithFormat:
        @"原槽 %ld：编号 %d · %@ · 配置值 %@\n新词条：编号 %d · %@ · 配置值 %@\n\n%@",
        (long)(self.slotIndex + 1), curID,
        XYZESlotAttrLabel(self.slotInfo[@"attr"] ?: @""), self.slotInfo[@"value"] ?: @"?",
        rid, attrLabel, row[@"val"], tail];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"确认修改词条"
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    if (rid != curID) {
        [ac addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"仅替换槽 %ld", (long)(self.slotIndex + 1)]
                                               style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *a) {
                [weakSelf applyRow:row toSlots:@[@(weakSelf.slotIndex)]];
            }]];
    }
    if (canAll) {
        [ac addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"替换全部 %lu 个槽位", (unsigned long)self.currentSlots.count]
                                               style:UIAlertActionStyleDestructive
            handler:^(UIAlertAction *a) {
                NSMutableArray<NSNumber *> *allSlots = [NSMutableArray arrayWithCapacity:weakSelf.currentSlots.count];
                for (NSDictionary *s in weakSelf.currentSlots) {
                    if (s[@"index"]) [allSlots addObject:s[@"index"]];
                }
                [weakSelf applyRow:row toSlots:allSlots];
            }]];
    }
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)applyRow:(NSDictionary *)row toSlots:(NSArray<NSNumber *> *)slots {
    NSMutableDictionary<NSNumber *, NSNumber *> *reps = [NSMutableDictionary dictionaryWithCapacity:slots.count];
    NSNumber *ridObj = row[@"id"] ?: @0;
    for (NSNumber *s in slots) reps[s] = ridObj;
    NSError *error = nil;
    NSDictionary *res = nil;
    BOOL ok = [XYZAdvanced applyEquipmentSlotEditAtIndex:self.eqIndex
                                       expectedUniqueId:self.uniqueId
                                        expectedSlotIDs:self.expectedSlotIDs
                                           replacements:reps
                                                  error:&error
                                                 result:&res];
    if (!ok) {
        BOOL unconf = [error.userInfo[@"XYZUnconfirmed"] boolValue];
        [self showTitle:(unconf ? @"结果未确认" : @"未修改")
                message:error.localizedDescription ?: @"操作失败"];
        return;
    }
    NSArray *ids = res[@"afterIDs"] ?: @[];
    NSArray<NSNumber *> *doneSlots = res[@"targetSlots"] ?: slots;
    NSMutableString *msg = nil;
    if (doneSlots.count > 1) {
        msg = [NSMutableString stringWithFormat:
            @"已将槽位 [%@] 设为：编号 %@（%@ · 配置值 %@），实际变更 %@ 槽\n当前词条列表：%@\n已调用保存，请关闭重进或重启游戏核对。",
            [self formattedSlots:doneSlots], res[@"newID"] ?: @"?",
            XYZESlotAttrLabel(res[@"newAttr"] ?: @""), res[@"newVal"] ?: @"?",
            res[@"changedCount"] ?: @(doneSlots.count),
            [ids componentsJoinedByString:@", "]];
    } else {
        msg = [NSMutableString stringWithFormat:
            @"槽 %ld：编号 %@ → %@（%@ 配置值 %@ → %@）\n当前词条列表：%@\n已调用保存，请关闭重进或重启游戏核对。",
            (long)(self.slotIndex + 1), res[@"oldID"] ?: @"?", res[@"newID"] ?: @"?",
            XYZESlotAttrLabel(res[@"newAttr"] ?: @""), res[@"oldVal"] ?: @"?", res[@"newVal"] ?: @"?",
            [ids componentsJoinedByString:@", "]];
    }
    if (res[@"backupFile"]) [msg appendFormat:@"\n备份：%@", res[@"backupFile"]];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"完成"
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *a) {
            UINavigationController *nav = weakSelf.navigationController;
            NSArray<UIViewController *> *vcs = nav.viewControllers;
            if (vcs.count >= 3 && weakSelf.targetSlots.count > 0) {
                [nav popToViewController:vcs[vcs.count - 3] animated:YES];
            } else {
                [nav popViewControllerAnimated:YES];
            }
        }]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end

@interface XYZEquipmentMultiSlotViewController : UITableViewController
@property (nonatomic, assign) NSInteger eqIndex;
@property (nonatomic, assign) int64_t uniqueId;
@property (nonatomic, copy) NSArray<NSNumber *> *expectedSlotIDs;
@property (nonatomic, copy) NSArray<NSDictionary *> *currentSlots;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *selectedSlots;
@end

@implementation XYZEquipmentMultiSlotViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"选择要修改的槽位";
    self.tableView.tableFooterView = [UIView new];
    self.selectedSlots = [NSMutableSet set];
    for (NSDictionary *s in self.currentSlots) {
        if (s[@"index"]) [self.selectedSlots addObject:s[@"index"]];
    }
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"下一步"
                                         style:UIBarButtonItemStyleDone
                                        target:self
                                        action:@selector(nextTapped)];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? 1 : (NSInteger)self.currentSlots.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 1) {
        return [NSString stringWithFormat:@"已勾选 %lu / %lu 个槽位（可多选或全选）",
                (unsigned long)self.selectedSlots.count, (unsigned long)self.currentSlots.count];
    }
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"XYZMultiAllCell"];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"XYZMultiAllCell"];
        BOOL all = self.selectedSlots.count == self.currentSlots.count;
        cell.textLabel.text = all ? @"取消全选" : @"全选全部槽位";
        cell.textLabel.textColor = XYZUIAccentColor();
        cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        return cell;
    }
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"XYZMultiSlotCell"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"XYZMultiSlotCell"];
    NSDictionary *s = self.currentSlots[indexPath.row];
    NSNumber *idx = s[@"index"] ?: @(indexPath.row);
    BOOL picked = [self.selectedSlots containsObject:idx];
    NSString *attrName = XYZESlotAttrLabel(s[@"attr"] ?: @"");
    cell.textLabel.text = [NSString stringWithFormat:@"槽 %ld · %@ · 配置值 %@",
                           (long)(idx.integerValue + 1), attrName, s[@"value"] ?: @"?"];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"当前编号 %@", s[@"id"] ?: @"?"];
    cell.accessoryType = picked ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        if (self.selectedSlots.count == self.currentSlots.count) {
            [self.selectedSlots removeAllObjects];
        } else {
            for (NSDictionary *s in self.currentSlots) {
                if (s[@"index"]) [self.selectedSlots addObject:s[@"index"]];
            }
        }
        [tableView reloadData];
        return;
    }
    NSDictionary *s = self.currentSlots[indexPath.row];
    NSNumber *idx = s[@"index"] ?: @(indexPath.row);
    if ([self.selectedSlots containsObject:idx]) [self.selectedSlots removeObject:idx];
    else [self.selectedSlots addObject:idx];
    [tableView reloadData];
}

- (void)nextTapped {
    if (self.selectedSlots.count == 0) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"提示"
                                                                    message:@"请至少勾选 1 个槽位"
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
    NSArray<NSNumber *> *sorted = [[self.selectedSlots allObjects] sortedArrayUsingSelector:@selector(compare:)];
    XYZEquipmentSlotPickerViewController *vc = [XYZEquipmentSlotPickerViewController new];
    vc.eqIndex = self.eqIndex;
    vc.uniqueId = self.uniqueId;
    vc.slotIndex = sorted.firstObject.integerValue;
    vc.targetSlots = sorted;
    vc.expectedSlotIDs = self.expectedSlotIDs;
    for (NSDictionary *s in self.currentSlots) {
        if ([s[@"index"] integerValue] == vc.slotIndex) { vc.slotInfo = s; break; }
    }
    vc.currentSlots = self.currentSlots;
    [self.navigationController pushViewController:vc animated:YES];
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
    return @"当前属性（前 14 项点击修改总值，Inc 只读）";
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
        return @"仅可修改未穿戴装备。从配置表（编号 1-96）选择替换，支持重复词条；不支持新增空槽，修改前会自动本地备份。";
    }
    return @"前 14 项为整件属性总值（可修改，范围 ±10 亿，最多 6 位小数），后 9 项成长属性仅可查看。修改前自动备份，实际效果以重进游戏为准。";
}

- (BOOL)canBatchEditSlots {
    if (!self.info) return NO;
    BOOL editable = [self.info[@"editable"] boolValue];
    BOOL slotsOK = [self.info[@"slotsOK"] boolValue];
    NSArray *slots = self.info[@"slots"];
    return editable && slotsOK && [slots isKindOfClass:[NSArray class]] && slots.count >= 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!self.info) return 1;
    if (section == 0) return 2;
    if (section == 1) {
        NSArray *slots = self.info[@"slots"];
        if (![slots isKindOfClass:[NSArray class]] || slots.count == 0) return 1;
        return (NSInteger)slots.count + ([self canBatchEditSlots] ? 1 : 0);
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
            cell.textLabel.text = [NSString stringWithFormat:@"%@（编号 %@）",
                                   self.info[@"name"], self.info[@"id"]];
            cell.detailTextLabel.text = [NSString stringWithFormat:
                @"唯一编号 %@ · 等级 %@/%@ · 品质 %@ · %@",
                self.info[@"uniqueId"], self.info[@"level"], self.info[@"levelMax"],
                self.info[@"quality"], [self.info[@"isEquip"] intValue] ? @"已穿戴" : @"未穿戴"];
        } else {
            BOOL atMax = [self.info[@"level"] intValue] == [self.info[@"levelMax"] intValue];
            cell.textLabel.text = [NSString stringWithFormat:@"等级设为满级（等级 %@）", self.info[@"levelMax"]];
            cell.textLabel.textColor = editable ? XYZUIAccentColor() : [UIColor tertiaryLabelColor];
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
        BOOL hasBatch = [self canBatchEditSlots];
        if (hasBatch && indexPath.row == 0) {
            cell.textLabel.text = @"批量替换多个槽位";
            cell.textLabel.textColor = XYZUIAccentColor();
            cell.detailTextLabel.text = @"同一属性可同时应用到勾选的多个或全部槽位";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return cell;
        }
        NSInteger slotRow = indexPath.row - (hasBatch ? 1 : 0);
        NSDictionary *s = slots[(NSUInteger)slotRow];
        BOOL valid = [s[@"valid"] boolValue];
        BOOL can = editable && slotsOK && valid;
        NSString *slotAttrTitle = XYZESlotAttrLabel(s[@"attr"] ?: @"");
        cell.textLabel.text = [NSString stringWithFormat:@"槽 %ld · %@ · 配置值 %@",
                               (long)([s[@"index"] integerValue] + 1),
                               slotAttrTitle, s[@"value"] ?: @"?"];
        if (valid) {
            cell.detailTextLabel.text = [NSString stringWithFormat:
                @"编号 %@ · 类型 %@ · 颜色 %@ · 概率 %@ · 点击修改",
                s[@"id"], s[@"type"], s[@"color"], s[@"prob"]];
        } else {
            cell.detailTextLabel.text = [NSString stringWithFormat:
                @"编号 %@ · 配置表中未找到该编号", s[@"id"]];
        }
        cell.textLabel.textColor = can ? [UIColor labelColor] : [UIColor tertiaryLabelColor];
        if (can) cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    NSString *an = self.attrNames[indexPath.row];
    NSString *cn = XYZEquipAttrDisplayName(an);
    float v = [self.info[@"attrs"][an] floatValue];
    BOOL totalEditable = editable && indexPath.row < 14;
    cell.textLabel.text = cn;
    cell.detailTextLabel.text = totalEditable
        ? [NSString stringWithFormat:@"%@ · 点击修改", XYZEFormatAttrValue(v)]
        : [NSString stringWithFormat:@"%@（只读）", XYZEFormatAttrValue(v)];
    cell.textLabel.textColor = totalEditable ? [UIColor labelColor] : [UIColor secondaryLabelColor];
    if (totalEditable) cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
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
        BOOL hasBatch = [self canBatchEditSlots];
        NSMutableArray<NSNumber *> *ids = [NSMutableArray array];
        for (NSDictionary *s in slots) [ids addObject:s[@"id"] ?: @0];
        if (hasBatch && indexPath.row == 0) {
            XYZEquipmentMultiSlotViewController *mvc = [XYZEquipmentMultiSlotViewController new];
            mvc.eqIndex = self.index;
            mvc.uniqueId = self.uniqueId;
            mvc.expectedSlotIDs = ids;
            mvc.currentSlots = slots;
            [self.navigationController pushViewController:mvc animated:YES];
            return;
        }
        NSInteger slotRow = indexPath.row - (hasBatch ? 1 : 0);
        NSDictionary *slot = slots[(NSUInteger)slotRow];
        if (![slot[@"valid"] boolValue]) {
            [self alertTitle:@"配置缺失" message:@"当前槽位编号不在配置表中，无法修改。"];
            return;
        }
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
    // Section 2: first 14 rows are whole-equipment attribute totals (Fengye
    // 0.14.2 Panda semantics: -1e9..1e9, <=6 decimals, finite float32).
    if (indexPath.row < 14) {
        if (![self editableReady]) {
            [self alertTitle:@"不可修改" message:@"已穿戴或归属异常的装备不能修改"];
            return;
        }
        NSString *an = self.attrNames[indexPath.row];
        NSString *cn = XYZEquipAttrDisplayName(an);
        double cur = [self.info[@"attrs"][an] doubleValue];
        NSString *curText = XYZEFormatAttrValue((float)cur);
        NSString *precise = XYZEPreciseAttrText((float)cur);
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"修改%@", cn]
            message:(precise.length
                    ? @"整件属性总值；范围 ±10 亿，最多 6 位小数"
                    : @"整件属性总值；范围 ±10 亿，最多 6 位小数。当前值无法精确显示，请重新输入")
            preferredStyle:UIAlertControllerStyleAlert];
        [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.text = precise;
            tf.placeholder = precise.length ? @"" : [NSString stringWithFormat:@"当前显示 %@", curText];
            tf.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
            tf.autocorrectionType = UITextAutocorrectionTypeNo;
            tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        }];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        __weak typeof(self) weakSelf = self;
        __weak UIAlertController *weakAC = ac;
        [ac addAction:[UIAlertAction actionWithTitle:@"下一步" style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *a) {
                NSString *txt = weakAC.textFields.firstObject.text ?: @"";
                double val = 0;
                NSString *why = nil;
                if (!XYZEParseAttrText(txt, &val, &why)) {
                    [weakSelf alertTitle:@"输入无效" message:why ?: @"请输入有效数值"];
                    return;
                }
                NSString *msg = [NSString stringWithFormat:
                    @"%@：%@ → %@\n\n将写入并保存该装备属性总值，实际效果以重进游戏为准。",
                    cn, curText, XYZEFormatAttrValue((float)val)];
                UIAlertController *cf = [UIAlertController alertControllerWithTitle:@"确认修改属性"
                    message:msg preferredStyle:UIAlertControllerStyleAlert];
                [cf addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
                [cf addAction:[UIAlertAction actionWithTitle:@"确定写入" style:UIAlertActionStyleDestructive
                    handler:^(UIAlertAction *a2) {
                        [weakSelf applyChanges:@{an: @(val)}];
                    }]];
                [weakSelf presentViewController:cf animated:YES completion:nil];
            }]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
    // Inc rows (14..22) are read-only.
}

@end

@interface XYZCloudUploadViewController : UIViewController
@end

@interface XYZEquipmentCardCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIImageView *checkIcon;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UILabel *subLabel;
- (void)configureWithEquipment:(NSDictionary *)it batch:(BOOL)batch selected:(BOOL)selected;
@end

@implementation XYZEquipmentCardCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (!self) return nil;
    self.backgroundColor = [UIColor clearColor];
    self.selectionStyle = UITableViewCellSelectionStyleNone;

    self.card = XYZUIMakeCard();
    self.card.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.card];
    [NSLayoutConstraint activateConstraints:@[
        [self.card.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4],
        [self.card.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-4],
        [self.card.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:12],
        [self.card.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-12],
    ]];

    self.checkIcon = [UIImageView new];
    self.checkIcon.contentMode = UIViewContentModeScaleAspectFit;
    self.checkIcon.translatesAutoresizingMaskIntoConstraints = NO;
    [self.checkIcon.widthAnchor constraintEqualToConstant:22].active = YES;
    [self.checkIcon.heightAnchor constraintEqualToConstant:22].active = YES;

    self.titleLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold], XYZUIInkColor());
    self.titleLabel.numberOfLines = 1;
    self.badgeLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold], XYZUIAccentColor());
    self.badgeLabel.numberOfLines = 1;
    [self.badgeLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.badgeLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *topRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.titleLabel, self.badgeLabel]];
    topRow.axis = UILayoutConstraintAxisHorizontal;
    topRow.spacing = 6;
    topRow.alignment = UIStackViewAlignmentCenter;

    self.subLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:11], XYZUISubColor());
    self.subLabel.numberOfLines = 2;

    UIStackView *textCol = [[UIStackView alloc] initWithArrangedSubviews:@[topRow, self.subLabel]];
    textCol.axis = UILayoutConstraintAxisVertical;
    textCol.spacing = 3;

    UIStackView *outer = [[UIStackView alloc] initWithArrangedSubviews:@[self.checkIcon, textCol]];
    outer.axis = UILayoutConstraintAxisHorizontal;
    outer.spacing = 10;
    outer.alignment = UIStackViewAlignmentCenter;
    outer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.card addSubview:outer];
    [NSLayoutConstraint activateConstraints:@[
        [outer.topAnchor constraintEqualToAnchor:self.card.topAnchor constant:9],
        [outer.bottomAnchor constraintEqualToAnchor:self.card.bottomAnchor constant:-9],
        [outer.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor constant:12],
        [outer.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor constant:-12],
    ]];
    return self;
}

- (void)configureWithEquipment:(NSDictionary *)it batch:(BOOL)batch selected:(BOOL)selected {
    BOOL equipped = [it[@"isEquip"] intValue] != 0;
    self.titleLabel.text = [NSString stringWithFormat:@"%@  Lv.%@/%@",
                            it[@"name"] ?: @"装备", it[@"level"] ?: @"?", it[@"levelMax"] ?: @"?"];
    self.badgeLabel.text = equipped ? @"已穿戴" : @"未穿戴";
    self.badgeLabel.textColor = equipped ? [UIColor systemOrangeColor] : [UIColor systemGreenColor];
    self.subLabel.text = [NSString stringWithFormat:@"编号 %@ · UID %@ · 部位 %@ · 品质 %@",
                          it[@"id"] ?: @"?", it[@"uniqueId"] ?: @"?", it[@"part"] ?: @"?", it[@"quality"] ?: @"?"];
    self.checkIcon.hidden = !batch;
    if (batch) {
        if (equipped) {
            self.checkIcon.image = [UIImage systemImageNamed:@"minus.circle"];
            self.checkIcon.tintColor = [UIColor tertiaryLabelColor];
            self.card.alpha = 0.6f;
        } else if (selected) {
            self.checkIcon.image = [UIImage systemImageNamed:@"checkmark.circle.fill"];
            self.checkIcon.tintColor = XYZUIAccentColor();
            self.card.alpha = 1.0f;
        } else {
            self.checkIcon.image = [UIImage systemImageNamed:@"circle"];
            self.checkIcon.tintColor = XYZUISubColor();
            self.card.alpha = 1.0f;
        }
    } else {
        self.card.alpha = 1.0f;
    }
}

@end

@interface XYZEquipmentListViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
@property (nonatomic, copy) NSArray<NSDictionary *> *filteredItems;
@property (nonatomic, copy) NSString *searchText;
@property (nonatomic, assign) BOOL batchMode;
@property (nonatomic, assign) BOOL batchRunning;
@property (nonatomic, assign) BOOL batchCancelled;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *selectedUIDs;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) UIButton *batchToggleBtn;
@property (nonatomic, strong) UIButton *selectAllBtn;
@property (nonatomic, strong) UIButton *refreshBtn;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) UIStackView *batchActionRow;
@property (nonatomic, strong) UIButton *batchLevelBtn;
@property (nonatomic, strong) UIButton *batchSlotBtn;
@property (nonatomic, strong) UITableView *tableView;
@end

@implementation XYZEquipmentListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"装备列表";
    self.edgesForExtendedLayout = UIRectEdgeNone;
    XYZGlassInstallBackdrop(self);
    self.items = @[];
    self.filteredItems = @[];
    self.searchText = @"";
    self.selectedUIDs = [NSMutableSet set];

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"保存存档" style:UIBarButtonItemStyleDone
                                        target:self action:@selector(openCloudUpload)];

    UIView *toolbar = XYZUIMakeCard();
    self.batchToggleBtn = XYZUIMakeSoftButton(@"批量操作", XYZUIAccentColor());
    [self.batchToggleBtn addTarget:self action:@selector(toggleBatchMode) forControlEvents:UIControlEventTouchUpInside];

    self.selectAllBtn = XYZUIMakeSoftButton(@"全选未穿戴", XYZUIAccentColor());
    [self.selectAllBtn addTarget:self action:@selector(toggleSelectAll) forControlEvents:UIControlEventTouchUpInside];

    self.refreshBtn = XYZUIMakeIconButton(@"arrow.clockwise", @"刷新");
    [self.refreshBtn addTarget:self action:@selector(refreshTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *row1 = [[UIStackView alloc] initWithArrangedSubviews:@[self.batchToggleBtn, self.selectAllBtn, self.refreshBtn]];
    row1.axis = UILayoutConstraintAxisHorizontal;
    row1.spacing = 6;
    row1.alignment = UIStackViewAlignmentCenter;

    self.searchField = [UITextField new];
    self.searchField.placeholder = @"搜索装备名称、编号或唯一编号";
    self.searchField.font = [UIFont systemFontOfSize:13];
    self.searchField.textColor = XYZUIInkColor();
    XYZGlassStyleTextField(self.searchField, 10);
    self.searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.searchField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.searchField.translatesAutoresizingMaskIntoConstraints = NO;
    [self.searchField.heightAnchor constraintEqualToConstant:34].active = YES;
    self.searchField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 34)];
    self.searchField.leftViewMode = UITextFieldViewModeAlways;
    [self.searchField addTarget:self action:@selector(searchChanged:) forControlEvents:UIControlEventEditingChanged];

    self.hintLabel = XYZUIMakeLabel(@"读取中…", [UIFont systemFontOfSize:11], XYZUISubColor());

    self.batchLevelBtn = XYZUIMakeFilledButton(@"批量改等级");
    [self.batchLevelBtn addTarget:self action:@selector(batchLevelTapped) forControlEvents:UIControlEventTouchUpInside];

    self.batchSlotBtn = XYZUIMakeSoftButton(@"批量改全槽词条", XYZUIAccentColor());
    [self.batchSlotBtn addTarget:self action:@selector(batchSlotTapped) forControlEvents:UIControlEventTouchUpInside];

    self.batchActionRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.batchLevelBtn, self.batchSlotBtn]];
    self.batchActionRow.axis = UILayoutConstraintAxisHorizontal;
    self.batchActionRow.distribution = UIStackViewDistributionFillEqually;
    self.batchActionRow.spacing = 8;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[row1, self.searchField, self.hintLabel, self.batchActionRow]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [toolbar addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:toolbar.topAnchor constant:10],
        [stack.leadingAnchor constraintEqualToAnchor:toolbar.leadingAnchor constant:10],
        [stack.trailingAnchor constraintEqualToAnchor:toolbar.trailingAnchor constant:-10],
        [stack.bottomAnchor constraintEqualToAnchor:toolbar.bottomAnchor constant:-10],
    ]];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.rowHeight = 78;
    self.tableView.tableFooterView = [UIView new];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;

    [self.view addSubview:toolbar];
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [toolbar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:8],
        [toolbar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [toolbar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [self.tableView.topAnchor constraintEqualToAnchor:toolbar.bottomAnchor constant:4],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    [self reloadEquipments];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.batchRunning) [self reloadEquipments];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController || self.navigationController.isBeingDismissed) {
        self.batchCancelled = YES;
    }
}

- (void)openCloudUpload {
    if (self.batchRunning) return;
    XYZCloudUploadViewController *vc = [XYZCloudUploadViewController new];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)alertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)refreshTapped {
    if (self.batchRunning) return;
    [self reloadEquipments];
}

- (void)reloadEquipments {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.items = [XYZAdvanced loadEquipments] ?: @[];
        NSMutableSet<NSNumber *> *valid = [NSMutableSet set];
        for (NSDictionary *it in self.items) {
            if ([it[@"isEquip"] intValue] == 0 && it[@"uniqueId"]) [valid addObject:it[@"uniqueId"]];
        }
        [self.selectedUIDs intersectSet:valid];
        [self applyFilter];
        [self syncToolbar];
        [self.tableView reloadData];
    });
}

- (void)applyFilter {
    NSString *q = [self.searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].lowercaseString;
    if (q.length == 0) {
        self.filteredItems = self.items;
        return;
    }
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *it in self.items) {
        NSString *nm = [it[@"name"] lowercaseString] ?: @"";
        NSString *eid = [NSString stringWithFormat:@"%@", it[@"id"] ?: @""];
        NSString *uid = [NSString stringWithFormat:@"%@", it[@"uniqueId"] ?: @""];
        if ([nm containsString:q] || [eid containsString:q] || [uid containsString:q]) [out addObject:it];
    }
    self.filteredItems = out;
}

- (void)syncToolbar {
    BOOL busy = self.batchRunning;
    self.navigationItem.hidesBackButton = busy;
    self.navigationItem.rightBarButtonItem.enabled = !busy;
    self.batchToggleBtn.enabled = !busy;
    self.selectAllBtn.enabled = !busy;
    self.refreshBtn.enabled = !busy;
    self.searchField.enabled = !busy;
    self.tableView.userInteractionEnabled = !busy;

    NSInteger unequipped = 0;
    for (NSDictionary *it in self.filteredItems) {
        if ([it[@"isEquip"] intValue] == 0) unequipped++;
    }
    [self.batchToggleBtn setTitle:(self.batchMode ? @"完成多选" : @"批量操作") forState:UIControlStateNormal];
    self.selectAllBtn.hidden = !self.batchMode;
    self.batchActionRow.hidden = !self.batchMode;

    if (self.batchMode) {
        NSUInteger sel = self.selectedUIDs.count;
        [self.batchLevelBtn setTitle:[NSString stringWithFormat:@"批量等级(%lu)", (unsigned long)sel] forState:UIControlStateNormal];
        [self.batchSlotBtn setTitle:[NSString stringWithFormat:@"批量词条(%lu)", (unsigned long)sel] forState:UIControlStateNormal];
        BOOL can = (sel > 0) && !busy;
        self.batchLevelBtn.enabled = can;
        self.batchLevelBtn.alpha = can ? 1.0f : 0.45f;
        self.batchSlotBtn.enabled = can;
        self.batchSlotBtn.alpha = can ? 1.0f : 0.45f;
        if (!busy) {
            self.hintLabel.text = [NSString stringWithFormat:@"共 %lu 件 · 未穿戴 %ld 件 · 已选 %lu 件",
                                   (unsigned long)self.filteredItems.count, (long)unequipped, (unsigned long)sel];
        }
    } else if (!busy) {
        self.hintLabel.text = self.items.count > 0
            ? [NSString stringWithFormat:@"共 %lu 件装备（点按单件编辑；批量仅修改未穿戴装备）", (unsigned long)self.items.count]
            : @"暂无装备（请先进入游戏主界面后刷新）";
    }
}

- (void)searchChanged:(UITextField *)tf {
    self.searchText = tf.text ?: @"";
    [self applyFilter];
    [self syncToolbar];
    [self.tableView reloadData];
}

- (void)toggleBatchMode {
    if (self.batchRunning) return;
    self.batchMode = !self.batchMode;
    if (!self.batchMode) [self.selectedUIDs removeAllObjects];
    [self syncToolbar];
    [self.tableView reloadData];
}

- (void)toggleSelectAll {
    if (self.batchRunning) return;
    NSMutableArray<NSNumber *> *cands = [NSMutableArray array];
    for (NSDictionary *it in self.filteredItems) {
        if ([it[@"isEquip"] intValue] == 0 && it[@"uniqueId"]) [cands addObject:it[@"uniqueId"]];
    }
    BOOL allIn = (cands.count > 0);
    for (NSNumber *u in cands) {
        if (![self.selectedUIDs containsObject:u]) { allIn = NO; break; }
    }
    for (NSNumber *u in cands) {
        if (allIn) [self.selectedUIDs removeObject:u];
        else [self.selectedUIDs addObject:u];
    }
    [self syncToolbar];
    [self.tableView reloadData];
}

- (NSArray<NSNumber *> *)orderedSelectedUIDs {
    NSMutableArray<NSNumber *> *uids = [NSMutableArray array];
    for (NSDictionary *it in self.items) {
        NSNumber *u = it[@"uniqueId"];
        if (u && [self.selectedUIDs containsObject:u] && [it[@"isEquip"] intValue] == 0) {
            [uids addObject:u];
        }
    }
    return uids;
}

- (void)batchLevelTapped {
    if (self.batchRunning) return;
    NSArray<NSNumber *> *uids = [self orderedSelectedUIDs];
    if (uids.count == 0) return;

    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:[NSString stringWithFormat:@"批量改等级（已选 %lu 件）", (unsigned long)uids.count]
                         message:@"逐件调用现有装备写入/保存/回读管线，已穿戴或已达目标自动跳过，异常即停。"
                  preferredStyle:UIAlertControllerStyleActionSheet];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.batchLevelBtn;
        sheet.popoverPresentationController.sourceRect = self.batchLevelBtn.bounds;
    }
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"一键升至各自上限（满级）" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.batchRunning = YES;
        self.batchCancelled = NO;
        [self syncToolbar];
        [self runEquipLevelBatch:uids customLevel:-1 index:0 okCount:0 skipCount:0];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"统一设为自定义等级" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"批量设置装备等级"
                                                                    message:@"输入目标等级（正整数，超出单件上限会被该件安全校验拦截）。"
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
            tf.placeholder = @"目标等级";
            tf.keyboardType = UIKeyboardTypeNumberPad;
            tf.text = @"30";
        }];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        __weak UIAlertController *weakAC = ac;
        [ac addAction:[UIAlertAction actionWithTitle:@"开始写入" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a2) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            int lv = weakAC.textFields.firstObject.text.intValue;
            if (lv <= 0 || lv > 9999) {
                [self alertTitle:@"等级无效" message:@"请输入有效正整数等级。"];
                return;
            }
            self.batchRunning = YES;
            self.batchCancelled = NO;
            [self syncToolbar];
            [self runEquipLevelBatch:uids customLevel:lv index:0 okCount:0 skipCount:0];
        }]];
        [weakSelf presentViewController:ac animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)runEquipLevelBatch:(NSArray<NSNumber *> *)uids customLevel:(int)customLv
                     index:(NSInteger)index okCount:(NSInteger)okCount skipCount:(NSInteger)skipCount {
    if (self.batchCancelled) {
        self.batchRunning = NO;
        [self syncToolbar];
        return;
    }
    if (index >= (NSInteger)uids.count) {
        self.batchRunning = NO;
        self.batchMode = NO;
        [self.selectedUIDs removeAllObjects];
        [self reloadEquipments];
        [self alertTitle:@"批量改等级完成"
                 message:[NSString stringWithFormat:@"成功 %ld 件，跳过 %ld 件。\n退出前请点右上角【保存存档】同步到服务器。",
                          (long)okCount, (long)skipCount]];
        return;
    }
    int64_t uid = [uids[(NSUInteger)index] longLongValue];
    self.hintLabel.text = [NSString stringWithFormat:@"批量改等级 %ld/%lu …", (long)(index + 1), (unsigned long)uids.count];

    NSArray<NSDictionary *> *fresh = [XYZAdvanced loadEquipments] ?: @[];
    NSDictionary *found = nil;
    for (NSDictionary *it in fresh) {
        if ([it[@"uniqueId"] longLongValue] == uid) { found = it; break; }
    }
    if (!found || [found[@"isEquip"] intValue] != 0) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf runEquipLevelBatch:uids customLevel:customLv index:index + 1 okCount:okCount skipCount:skipCount + 1];
        });
        return;
    }
    int curLv = [found[@"level"] intValue];
    int maxLv = [found[@"levelMax"] intValue];
    int targetLv = (customLv > 0) ? customLv : maxLv;
    if (targetLv <= 0 || curLv == targetLv) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf runEquipLevelBatch:uids customLevel:customLv index:index + 1 okCount:okCount skipCount:skipCount + 1];
        });
        return;
    }

    NSError *err = nil;
    BOOL ok = [XYZAdvanced applyEquipmentAtIndex:[found[@"index"] integerValue]
                                expectedUniqueId:uid
                                         changes:@{ @"Level": @(targetLv) }
                                           error:&err];
    if (!ok) {
        self.batchRunning = NO;
        [self reloadEquipments];
        BOOL unconf = [err.userInfo[@"XYZUnconfirmed"] boolValue];
        [self alertTitle:(unconf ? @"批量改等级中断（结果未确认）" : @"批量改等级中断")
                 message:[NSString stringWithFormat:@"已完成 %ld 件（跳过 %ld 件）；第 %ld 件（%@ UID:%lld）失败：%@",
                          (long)okCount, (long)skipCount, (long)(index + 1),
                          found[@"name"] ?: @"装备", (long long)uid, err.localizedDescription ?: @"操作失败"]];
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf runEquipLevelBatch:uids customLevel:customLv index:index + 1 okCount:okCount + 1 skipCount:skipCount];
    });
}

- (void)batchSlotTapped {
    if (self.batchRunning) return;
    NSArray<NSNumber *> *uids = [self orderedSelectedUIDs];
    if (uids.count == 0) return;

    XYZEquipmentSlotPickerViewController *vc = [[XYZEquipmentSlotPickerViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    vc.customTitle = [NSString stringWithFormat:@"选择批量词条（%lu 件装备）", (unsigned long)uids.count];
    __weak typeof(self) weakSelf = self;
    vc.onPickRow = ^(NSDictionary *row) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        int32_t rid = [row[@"id"] intValue];
        NSString *attrLabel = XYZESlotAttrLabel(row[@"attr"] ?: @"");
        UIAlertController *ac = [UIAlertController
            alertControllerWithTitle:@"确认批量替换全槽词条"
                             message:[NSString stringWithFormat:@"将已选 %lu 件未穿戴装备的全部词条槽统一替换为：\n编号 %d · %@ · 配置值 %@\n\n逐件执行备份/写入/保存/回读，无词条或已穿戴自动跳过，异常即停。",
                                      (unsigned long)uids.count, rid, attrLabel, row[@"val"] ?: @"?"]
                      preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [ac addAction:[UIAlertAction actionWithTitle:@"开始写入" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            self.batchRunning = YES;
            self.batchCancelled = NO;
            [self syncToolbar];
            [self runEquipSlotBatch:uids rowID:rid index:0 okCount:0 skipCount:0];
        }]];
        [self presentViewController:ac animated:YES completion:nil];
    };
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)runEquipSlotBatch:(NSArray<NSNumber *> *)uids rowID:(int32_t)rowID
                    index:(NSInteger)index okCount:(NSInteger)okCount skipCount:(NSInteger)skipCount {
    if (self.batchCancelled) {
        self.batchRunning = NO;
        [self syncToolbar];
        return;
    }
    if (index >= (NSInteger)uids.count) {
        self.batchRunning = NO;
        self.batchMode = NO;
        [self.selectedUIDs removeAllObjects];
        [self reloadEquipments];
        [self alertTitle:@"批量改词条完成"
                 message:[NSString stringWithFormat:@"成功 %ld 件，跳过 %ld 件。\n退出前请点右上角【保存存档】同步到服务器。",
                          (long)okCount, (long)skipCount]];
        return;
    }
    int64_t uid = [uids[(NSUInteger)index] longLongValue];
    self.hintLabel.text = [NSString stringWithFormat:@"批量改词条 %ld/%lu …", (long)(index + 1), (unsigned long)uids.count];

    NSArray<NSDictionary *> *fresh = [XYZAdvanced loadEquipments] ?: @[];
    NSDictionary *found = nil;
    for (NSDictionary *it in fresh) {
        if ([it[@"uniqueId"] longLongValue] == uid) { found = it; break; }
    }
    if (!found || [found[@"isEquip"] intValue] != 0) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf runEquipSlotBatch:uids rowID:rowID index:index + 1 okCount:okCount skipCount:skipCount + 1];
        });
        return;
    }
    NSInteger eqIdx = [found[@"index"] integerValue];
    NSDictionary *info = [XYZAdvanced equipmentEditInfoAtIndex:eqIdx];
    NSArray<NSDictionary *> *slots = [info[@"slots"] isKindOfClass:[NSArray class]] ? info[@"slots"] : @[];
    if (!info || [info[@"uniqueId"] longLongValue] != uid || ![info[@"editable"] boolValue] ||
        ![info[@"slotsOK"] boolValue] || slots.count == 0) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf runEquipSlotBatch:uids rowID:rowID index:index + 1 okCount:okCount skipCount:skipCount + 1];
        });
        return;
    }
    NSMutableArray<NSNumber *> *expectedIDs = [NSMutableArray arrayWithCapacity:slots.count];
    NSMutableDictionary<NSNumber *, NSNumber *> *reps = [NSMutableDictionary dictionaryWithCapacity:slots.count];
    BOOL allSame = YES;
    for (NSDictionary *s in slots) {
        NSNumber *sid = s[@"id"] ?: @0;
        [expectedIDs addObject:sid];
        if (sid.intValue != rowID) allSame = NO;
        if (s[@"index"]) reps[s[@"index"]] = @(rowID);
    }
    if (allSame || reps.count == 0) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf runEquipSlotBatch:uids rowID:rowID index:index + 1 okCount:okCount skipCount:skipCount + 1];
        });
        return;
    }

    NSError *err = nil;
    NSDictionary *res = nil;
    BOOL ok = [XYZAdvanced applyEquipmentSlotEditAtIndex:eqIdx
                                        expectedUniqueId:uid
                                         expectedSlotIDs:expectedIDs
                                            replacements:reps
                                                   error:&err
                                                  result:&res];
    if (!ok) {
        self.batchRunning = NO;
        [self reloadEquipments];
        BOOL unconf = [err.userInfo[@"XYZUnconfirmed"] boolValue];
        [self alertTitle:(unconf ? @"批量改词条中断（结果未确认）" : @"批量改词条中断")
                 message:[NSString stringWithFormat:@"已完成 %ld 件（跳过 %ld 件）；第 %ld 件（%@ UID:%lld）失败：%@",
                          (long)okCount, (long)skipCount, (long)(index + 1),
                          found[@"name"] ?: @"装备", (long long)uid, err.localizedDescription ?: @"操作失败"]];
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf runEquipSlotBatch:uids rowID:rowID index:index + 1 okCount:okCount + 1 skipCount:skipCount];
    });
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.filteredItems.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"ecell";
    XYZEquipmentCardCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) cell = [[XYZEquipmentCardCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cellID];
    NSDictionary *it = self.filteredItems[(NSUInteger)indexPath.row];
    NSNumber *uid = it[@"uniqueId"];
    [cell configureWithEquipment:it batch:self.batchMode selected:(uid && [self.selectedUIDs containsObject:uid])];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.batchRunning) return;
    NSDictionary *it = self.filteredItems[(NSUInteger)indexPath.row];
    if (self.batchMode) {
        if ([it[@"isEquip"] intValue] != 0) return;
        NSNumber *uid = it[@"uniqueId"];
        if (!uid) return;
        if ([self.selectedUIDs containsObject:uid]) [self.selectedUIDs removeObject:uid];
        else [self.selectedUIDs addObject:uid];
        [self syncToolbar];
        [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        return;
    }
    XYZEquipmentEditViewController *vc = [XYZEquipmentEditViewController new];
    vc.index = [it[@"index"] integerValue];
    vc.uniqueId = [it[@"uniqueId"] longLongValue];
    [self.navigationController pushViewController:vc animated:YES];
}

@end

#pragma mark - Skin list (v40.0.90, split layout v40.0.103)

@interface XYZSkinCardCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *detailLabel;
- (void)configureWithSkin:(NSDictionary *)it selected:(BOOL)selected;
@end

@implementation XYZSkinCardCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _card = XYZUIMakeCard();
        _nameLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold], XYZUIInkColor());
        _nameLabel.numberOfLines = 1;
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _detailLabel = XYZUIMakeLabel(@"", [UIFont monospacedDigitSystemFontOfSize:10.5 weight:UIFontWeightRegular], XYZUISubColor());
        _detailLabel.numberOfLines = 2;
        [_card addSubview:_nameLabel];
        [_card addSubview:_detailLabel];
        [self.contentView addSubview:_card];
        [NSLayoutConstraint activateConstraints:@[
            [_card.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:8],
            [_card.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-8],
            [_card.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4],
            [_card.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-4],
            [_nameLabel.topAnchor constraintEqualToAnchor:_card.topAnchor constant:9],
            [_nameLabel.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:10],
            [_nameLabel.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-10],
            [_detailLabel.topAnchor constraintEqualToAnchor:_nameLabel.bottomAnchor constant:2],
            [_detailLabel.leadingAnchor constraintEqualToAnchor:_nameLabel.leadingAnchor],
            [_detailLabel.trailingAnchor constraintEqualToAnchor:_nameLabel.trailingAnchor],
            [_detailLabel.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:-9],
        ]];
    }
    return self;
}

- (void)configureWithSkin:(NSDictionary *)it selected:(BOOL)selected {
    NSNumber *roleN = it[@"roleId"] ?: it[@"baseId"];
    BOOL owned = [it[@"owned"] intValue] != 0;
    BOOL worn = [it[@"worn"] intValue] != 0;
    BOOL isBase = [it[@"isBase"] intValue] != 0 ||
                  ([it[@"skinId"] intValue] > 0 && [it[@"skinId"] intValue] == [it[@"baseId"] intValue]);
    self.nameLabel.text = isBase
        ? [NSString stringWithFormat:@"%@（基础皮肤）", it[@"skinName"] ?: @"皮肤"]
        : [NSString stringWithFormat:@"%@", it[@"skinName"] ?: @"皮肤"];
    NSString *line1 = [NSString stringWithFormat:@"编号 %@ · 本体 %@", it[@"skinId"] ?: @"?", roleN ?: @"?"];
    NSString *state = isBase ? @"基础 · 已拥有" : (owned ? @"已拥有" : @"未拥有");
    if (worn) state = [state stringByAppendingString:@" · 穿戴中"];
    NSString *line2 = [NSString stringWithFormat:@"星级 %@ · %@", it[@"level"] ?: @"?", state];
    self.detailLabel.text = [NSString stringWithFormat:@"%@\n%@", line1, line2];
    self.nameLabel.textColor = selected ? XYZUIAccentColor() : XYZUIInkColor();
    self.card.layer.borderWidth = selected ? 1.5f : 0.0f;
    self.card.layer.borderColor = selected
        ? [XYZUIAccentColor() colorWithAlphaComponent:0.65f].CGColor
        : [UIColor clearColor].CGColor;
}

@end

@interface XYZSkinListViewController : UIViewController
@end

@interface XYZSkinListViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
@property (nonatomic, strong) NSDictionary *selectedItem;
@property (nonatomic, strong) UIView *leftPane;
@property (nonatomic, strong) UIView *rightPane;
@property (nonatomic, strong) UILabel *leftCountLabel;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UIScrollView *detailScroll;
@property (nonatomic, strong) UIStackView *detailStack;
@property (nonatomic, assign) BOOL batchMode;
@property (nonatomic, assign) BOOL batchRunning;
@property (nonatomic, assign) BOOL batchCancelled;
@property (nonatomic, strong) NSMutableSet<NSString *> *batchSelected;
@property (nonatomic, strong) UIBarButtonItem *batchItem;
@property (nonatomic, strong) UIBarButtonItem *refreshItem;
- (void)refreshTapped;
- (void)rebuildDetail;
- (void)detailAcquireTapped;
- (void)detailLevelTapped;
- (void)detailWearTapped;
- (void)detailRevokeTapped;
- (void)batchTapped;
- (void)batchSelectOwnedTapped;
- (void)batchSelectUnownedTapped;
- (void)batchClearTapped;
- (void)batchStartTapped;
- (void)batchAcquireTapped;
- (void)batchWearTapped;
- (void)batchRevokeTapped;
- (void)runSkinOpBatch:(NSString *)op items:(NSArray<NSDictionary *> *)items
                 index:(NSInteger)index okCount:(NSInteger)okCount skipped:(NSInteger)skipped;
- (void)rebuildBatchDetail;
- (void)runSkinBatchWithTarget:(int)target items:(NSArray<NSDictionary *> *)items
                         index:(NSInteger)index expected:(NSDictionary *)expected
                       okCount:(NSInteger)okCount skipped:(NSInteger)skipped;
- (NSString *)skinKey:(NSDictionary *)it;
- (void)confirmAcquireSkin:(int)skinId baseId:(int)baseId name:(NSString *)name;
- (void)promptSkinLevel:(int)skinId baseId:(int)baseId current:(int)current;
- (void)confirmWearSkin:(int)skinId baseId:(int)baseId roleId:(int)roleId name:(NSString *)name;
- (void)confirmRevokeSkin:(int)skinId baseId:(int)baseId name:(NSString *)name;
- (void)showResult:(BOOL)ok error:(NSError *)error success:(NSString *)success;
- (void)updateLeftCount;
- (void)alertTitle:(NSString *)title message:(NSString *)message;
@end

@implementation XYZSkinListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"皮肤列表";
    self.edgesForExtendedLayout = UIRectEdgeNone;
    XYZGlassInstallBackdrop(self);
    self.items = @[];
    self.batchSelected = [NSMutableSet set];
    self.batchMode = NO;
    self.batchRunning = NO;
    self.batchItem = [[UIBarButtonItem alloc] initWithTitle:@"批量" style:UIBarButtonItemStylePlain
                                                      target:self action:@selector(batchTapped)];
    self.refreshItem = [[UIBarButtonItem alloc] initWithTitle:@"刷新" style:UIBarButtonItemStylePlain
                                                       target:self action:@selector(refreshTapped)];
    self.navigationItem.rightBarButtonItems = @[self.refreshItem, self.batchItem];
    [self buildPanes];
    [self refreshTapped];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController || self.navigationController.isBeingDismissed) {
        self.batchCancelled = YES;
    }
}

- (void)setSkinBatchBusy:(BOOL)busy {
    self.batchRunning = busy;
    if (busy) self.batchCancelled = NO;
    self.navigationItem.hidesBackButton = busy;
    self.batchItem.enabled = !busy;
    self.refreshItem.enabled = !busy;
    self.table.userInteractionEnabled = !busy;
}

- (void)buildPanes {
    self.leftPane = XYZGlassMakePane(YES);
    self.leftCountLabel = XYZUIMakeLabel(@"皮肤目录", [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold], XYZUISubColor());
    self.leftCountLabel.numberOfLines = 1;
    [self.leftPane addSubview:self.leftCountLabel];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.backgroundColor = [UIColor clearColor];
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.rowHeight = 70;
    self.table.tableFooterView = [UIView new];
    self.table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.table.translatesAutoresizingMaskIntoConstraints = NO;
    [self.leftPane addSubview:self.table];
    [NSLayoutConstraint activateConstraints:@[
        [self.leftCountLabel.topAnchor constraintEqualToAnchor:self.leftPane.topAnchor constant:8],
        [self.leftCountLabel.leadingAnchor constraintEqualToAnchor:self.leftPane.leadingAnchor constant:12],
        [self.leftCountLabel.trailingAnchor constraintEqualToAnchor:self.leftPane.trailingAnchor constant:-10],
        [self.table.topAnchor constraintEqualToAnchor:self.leftCountLabel.bottomAnchor constant:4],
        [self.table.leadingAnchor constraintEqualToAnchor:self.leftPane.leadingAnchor],
        [self.table.trailingAnchor constraintEqualToAnchor:self.leftPane.trailingAnchor],
        [self.table.bottomAnchor constraintEqualToAnchor:self.leftPane.bottomAnchor],
    ]];

    self.rightPane = [UIView new];
    self.rightPane.backgroundColor = [UIColor clearColor];

    self.detailScroll = [UIScrollView new];
    self.detailScroll.alwaysBounceVertical = YES;
    self.detailScroll.showsVerticalScrollIndicator = YES;
    self.detailScroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.rightPane addSubview:self.detailScroll];

    self.detailStack = [[UIStackView alloc] initWithFrame:CGRectZero];
    self.detailStack.axis = UILayoutConstraintAxisVertical;
    self.detailStack.spacing = 10;
    self.detailStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.detailScroll addSubview:self.detailStack];

    [NSLayoutConstraint activateConstraints:@[
        [self.detailScroll.topAnchor constraintEqualToAnchor:self.rightPane.topAnchor],
        [self.detailScroll.leadingAnchor constraintEqualToAnchor:self.rightPane.leadingAnchor],
        [self.detailScroll.trailingAnchor constraintEqualToAnchor:self.rightPane.trailingAnchor],
        [self.detailScroll.bottomAnchor constraintEqualToAnchor:self.rightPane.bottomAnchor],
        [self.detailStack.leadingAnchor constraintEqualToAnchor:self.detailScroll.contentLayoutGuide.leadingAnchor constant:12],
        [self.detailStack.trailingAnchor constraintEqualToAnchor:self.detailScroll.contentLayoutGuide.trailingAnchor constant:-12],
        [self.detailStack.topAnchor constraintEqualToAnchor:self.detailScroll.contentLayoutGuide.topAnchor constant:12],
        [self.detailStack.bottomAnchor constraintEqualToAnchor:self.detailScroll.contentLayoutGuide.bottomAnchor constant:-12],
        [self.detailStack.widthAnchor constraintEqualToAnchor:self.detailScroll.frameLayoutGuide.widthAnchor constant:-24],
    ]];

    [self.view addSubview:self.leftPane];
    [self.view addSubview:self.rightPane];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    CGFloat topInset = self.view.safeAreaInsets.top;
    CGFloat bottomInset = self.view.safeAreaInsets.bottom;
    CGFloat contentHeight = MAX(0, height - topInset - bottomInset);
    CGFloat leftWidth = MIN(300, MAX(140, floor(width * 0.36)));
    self.leftPane.frame = CGRectMake(0, topInset, leftWidth, contentHeight);
    self.rightPane.frame = CGRectMake(leftWidth + 1, topInset, width - leftWidth - 1, contentHeight);
}

- (void)refreshTapped {
    if (self.batchRunning) return;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSInteger keepId = [weakSelf.selectedItem[@"skinId"] intValue];
        NSArray<NSDictionary *> *items = [XYZAdvanced loadSkins] ?: @[];
        weakSelf.items = items;
        // Drop batch selections whose skin id disappeared.
        NSMutableSet<NSString *> *alive = [NSMutableSet set];
        for (NSDictionary *it in items) [alive addObject:[weakSelf skinKey:it]];
        [weakSelf.batchSelected intersectSet:alive];
        NSDictionary *sel = nil;
        if (keepId > 0) {
            for (NSDictionary *it in items) {
                if ([it[@"skinId"] intValue] == keepId) { sel = it; break; }
            }
        }
        if (!sel) sel = items.firstObject;
        weakSelf.selectedItem = sel;
        [weakSelf updateLeftCount];
        [weakSelf.table reloadData];
        [weakSelf rebuildDetail];
    });
}

- (NSString *)skinKey:(NSDictionary *)it {
    return [NSString stringWithFormat:@"%@", it[@"skinId"] ?: @""];
}

- (void)updateLeftCount {
    if (self.batchMode) {
        self.leftCountLabel.text = [NSString stringWithFormat:@"皮肤目录 · 已选 %lu/32",
                                    (unsigned long)self.batchSelected.count];
    } else {
        self.items.count
            ? (self.leftCountLabel.text = [NSString stringWithFormat:@"皮肤目录 · %lu 项", (unsigned long)self.items.count])
            : (self.leftCountLabel.text = @"皮肤目录");
    }
}

- (void)batchTapped {
    if (self.batchRunning) {
        [self alertTitle:@"批量进行中" message:@"请等待当前批量升星完成，或等待当前项结束。"];
        return;
    }
    self.batchMode = !self.batchMode;
    if (!self.batchMode) [self.batchSelected removeAllObjects];
    self.batchItem.title = self.batchMode ? @"取消批量" : @"批量";
    [self updateLeftCount];
    [self.table reloadData];
    [self rebuildDetail];
}

- (void)alertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)batchSelectOwnedTapped {
    if (self.batchRunning) return;
    NSUInteger added = 0;
    for (NSDictionary *it in self.items) {
        if ([it[@"owned"] intValue] == 0) continue;
        NSString *k = [self skinKey:it];
        if ([self.batchSelected containsObject:k]) continue;
        if (self.batchSelected.count >= 32) break;
        [self.batchSelected addObject:k];
        added++;
    }
    if (added == 0 && self.batchSelected.count >= 32) {
        [self alertTitle:@"已达上限" message:@"每次最多勾选 32 项，请先取消部分勾选。"];
    }
    [self updateLeftCount];
    [self.table reloadData];
    [self rebuildDetail];
}

- (void)batchSelectUnownedTapped {
    if (self.batchRunning) return;
    NSUInteger added = 0;
    for (NSDictionary *it in self.items) {
        int skinId = [it[@"skinId"] intValue];
        int baseId = [it[@"baseId"] intValue];
        BOOL isBase = [it[@"isBase"] intValue] != 0 || (skinId > 0 && skinId == baseId);
        if (isBase || [it[@"owned"] intValue] != 0) continue;
        NSString *k = [self skinKey:it];
        if ([self.batchSelected containsObject:k]) continue;
        if (self.batchSelected.count >= 32) break;
        [self.batchSelected addObject:k];
        added++;
    }
    if (added == 0 && self.batchSelected.count >= 32) {
        [self alertTitle:@"已达上限" message:@"每次最多勾选 32 项，请先取消部分勾选。"];
    }
    [self updateLeftCount];
    [self.table reloadData];
    [self rebuildDetail];
}

- (void)batchClearTapped {
    if (self.batchRunning) return;
    [self.batchSelected removeAllObjects];
    [self updateLeftCount];
    [self.table reloadData];
    [self rebuildDetail];
}

- (NSArray<NSDictionary *> *)selectedBatchSkins {
    NSMutableArray<NSDictionary *> *sel = [NSMutableArray array];
    for (NSDictionary *it in self.items) {
        if ([self.batchSelected containsObject:[self skinKey:it]]) [sel addObject:it];
    }
    return sel;
}

- (void)batchAcquireTapped {
    if (self.batchRunning) return;
    NSArray<NSDictionary *> *sel = [self selectedBatchSkins];
    NSMutableArray<NSDictionary *> *targets = [NSMutableArray array];
    NSInteger skipped = 0;
    for (NSDictionary *it in sel) {
        int skinId = [it[@"skinId"] intValue];
        int baseId = [it[@"baseId"] intValue];
        BOOL isBase = [it[@"isBase"] intValue] != 0 || (skinId > 0 && skinId == baseId);
        BOOL owned = [it[@"owned"] intValue] != 0;
        if (isBase || owned || skinId <= 0 || baseId <= 0) { skipped++; continue; }
        [targets addObject:it];
    }
    if (targets.count == 0) {
        [self alertTitle:@"无可获取皮肤" message:@"所选项均为已拥有皮肤或基础皮肤；请勾选未拥有的独立皮肤。"];
        return;
    }
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"批量获取皮肤"
                         message:[NSString stringWithFormat:@"将对 %lu 项未拥有皮肤调用 BuySkin 并保存（自动跳过 %ld 项已拥有/基础皮肤）；异常即停，已完成项不回滚。",
                                  (unsigned long)targets.count, (long)skipped]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"开始获取" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self setSkinBatchBusy:YES];
        [self rebuildDetail];
        self.leftCountLabel.text = [NSString stringWithFormat:@"批量获取 0/%lu …", (unsigned long)targets.count];
        [self runSkinOpBatch:@"acquire" items:targets index:0 okCount:0 skipped:skipped];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)batchWearTapped {
    if (self.batchRunning) return;
    NSArray<NSDictionary *> *sel = [self selectedBatchSkins];
    NSMutableArray<NSDictionary *> *targets = [NSMutableArray array];
    NSMutableSet<NSNumber *> *seenBases = [NSMutableSet set];
    NSInteger skipped = 0;
    for (NSDictionary *it in sel) {
        int skinId = [it[@"skinId"] intValue];
        int baseId = [it[@"baseId"] intValue];
        BOOL isBase = [it[@"isBase"] intValue] != 0 || (skinId > 0 && skinId == baseId);
        BOOL owned = [it[@"owned"] intValue] != 0;
        if (isBase || owned || skinId <= 0 || baseId <= 0) { skipped++; continue; }
        if ([seenBases containsObject:@(baseId)]) {
            [self alertTitle:@"同一本体冲突"
                     message:[NSString stringWithFormat:@"检测到本体家族 %d 同时勾选了多件皮肤，每个角色只能强制上阵 1 件皮肤，请取消重复勾选后重试。", baseId]];
            return;
        }
        [seenBases addObject:@(baseId)];
        [targets addObject:it];
    }
    if (targets.count == 0) {
        [self alertTitle:@"无可强制上阵皮肤" message:@"强制上阵仅支持未拥有的独立皮肤；已拥有皮肤请回游戏皮肤页穿戴。"];
        return;
    }
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"批量强制上阵"
                         message:[NSString stringWithFormat:@"将对 %lu 个不同本体的未拥有皮肤执行强制上阵并登记防覆盖保护（自动跳过 %ld 项）。\n完成后请立即点「保存存档 → 保存并上传到服务器」。",
                                  (unsigned long)targets.count, (long)skipped]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"开始强制上阵" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self setSkinBatchBusy:YES];
        [self rebuildDetail];
        self.leftCountLabel.text = [NSString stringWithFormat:@"批量上阵 0/%lu …", (unsigned long)targets.count];
        [self runSkinOpBatch:@"wear" items:targets index:0 okCount:0 skipped:skipped];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)batchRevokeTapped {
    if (self.batchRunning) return;
    NSArray<NSDictionary *> *sel = [self selectedBatchSkins];
    NSMutableArray<NSDictionary *> *targets = [NSMutableArray array];
    NSInteger skipped = 0;
    for (NSDictionary *it in sel) {
        int skinId = [it[@"skinId"] intValue];
        int baseId = [it[@"baseId"] intValue];
        BOOL isBase = [it[@"isBase"] intValue] != 0 || (skinId > 0 && skinId == baseId);
        BOOL owned = [it[@"owned"] intValue] != 0;
        BOOL worn = [it[@"worn"] intValue] != 0;
        if (isBase || !owned || worn || skinId <= 0 || baseId <= 0) { skipped++; continue; }
        [targets addObject:it];
    }
    if (targets.count == 0) {
        [self alertTitle:@"无可取消皮肤" message:@"仅已拥有且未穿戴的独立皮肤支持取消获取（基础皮肤与当前穿戴皮肤不可取消）。"];
        return;
    }
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"批量取消获取"
                         message:[NSString stringWithFormat:@"将撤销 %lu 项已拥有且未穿戴的皮肤（自动跳过 %ld 项基础/未拥有/穿戴中皮肤）；异常即停。",
                                  (unsigned long)targets.count, (long)skipped]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确认撤销" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        [self setSkinBatchBusy:YES];
        [self rebuildDetail];
        self.leftCountLabel.text = [NSString stringWithFormat:@"批量撤销 0/%lu …", (unsigned long)targets.count];
        [self runSkinOpBatch:@"revoke" items:targets index:0 okCount:0 skipped:skipped];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)runSkinOpBatch:(NSString *)op items:(NSArray<NSDictionary *> *)items
                 index:(NSInteger)index okCount:(NSInteger)okCount skipped:(NSInteger)skipped {
    if (self.batchCancelled) {
        [self setSkinBatchBusy:NO];
        return;
    }
    NSString *label = [op isEqualToString:@"acquire"] ? @"批量获取"
        : ([op isEqualToString:@"wear"] ? @"批量强制上阵" : @"批量取消获取");
    if (index >= (NSInteger)items.count) {
        [self setSkinBatchBusy:NO];
        [self updateLeftCount];
        [self refreshTapped];
        if ([op isEqualToString:@"wear"]) {
            UIAlertController *done = [UIAlertController
                alertControllerWithTitle:@"批量强制上阵完成"
                                 message:[NSString stringWithFormat:@"成功 %ld 项，跳过 %ld 项。\n已登记防覆盖保护，请立即点「去保存并上传」同步到服务器。",
                                          (long)okCount, (long)skipped]
                          preferredStyle:UIAlertControllerStyleAlert];
            [done addAction:[UIAlertAction actionWithTitle:@"稍后" style:UIAlertActionStyleCancel handler:nil]];
            __weak typeof(self) weakSelf = self;
            [done addAction:[UIAlertAction actionWithTitle:@"去保存并上传" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *act) {
                if (!weakSelf || !weakSelf.navigationController) return;
                XYZCloudUploadViewController *vc = [XYZCloudUploadViewController new];
                [weakSelf.navigationController pushViewController:vc animated:YES];
            }]];
            [self presentViewController:done animated:YES completion:nil];
        } else {
            [self alertTitle:[NSString stringWithFormat:@"%@完成", label]
                     message:[NSString stringWithFormat:@"成功 %ld 项，跳过 %ld 项。\n请回游戏皮肤页核对并及时上传存档。",
                              (long)okCount, (long)skipped]];
        }
        return;
    }
    NSDictionary *it = items[(NSUInteger)index];
    int skinId = [it[@"skinId"] intValue];
    int baseId = [it[@"baseId"] intValue];
    int roleId = [it[@"roleId"] intValue] > 0 ? [it[@"roleId"] intValue] : baseId;
    NSError *err = nil;
    BOOL ok = NO;
    if ([op isEqualToString:@"acquire"]) {
        ok = [XYZAdvanced acquireSkin:skinId baseId:roleId error:&err];
    } else if ([op isEqualToString:@"wear"]) {
        ok = [XYZAdvanced wearSkin:skinId baseId:baseId error:&err];
    } else {
        ok = [XYZAdvanced revokeSkin:skinId baseId:roleId error:&err];
    }
    if (!ok) {
        [self setSkinBatchBusy:NO];
        [self updateLeftCount];
        [self refreshTapped];
        BOOL unconf = [err.userInfo[@"XYZUnconfirmed"] boolValue];
        [self alertTitle:[NSString stringWithFormat:@"%@已停止%@", label, unconf ? @"（结果未确认）" : @""]
                 message:[NSString stringWithFormat:@"此前 %ld 项已成功（跳过 %ld 项）；第 %ld 项（皮肤 %d）失败：%@。\n已完成项不回滚，请核对游戏内状态。",
                          (long)okCount, (long)skipped, (long)(index + 1), skinId,
                          err.localizedDescription ?: @"未知错误"]];
        return;
    }
    self.leftCountLabel.text = [NSString stringWithFormat:@"%@ %ld/%lu …", label, (long)(index + 1), (unsigned long)items.count];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.08 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf runSkinOpBatch:op items:items index:index + 1 okCount:okCount + 1 skipped:skipped];
    });
}

- (void)batchStartTapped {
    if (self.batchRunning) return;
    NSMutableArray<NSDictionary *> *sel = [NSMutableArray array];
    for (NSDictionary *it in self.items) {
        if ([self.batchSelected containsObject:[self skinKey:it]]) [sel addObject:it];
    }
    if (sel.count == 0) {
        [self alertTitle:@"未勾选皮肤" message:@"请先勾选至少一项已拥有的皮肤。"];
        return;
    }
    if (sel.count > 32) {
        [self alertTitle:@"勾选过多" message:@"每次最多勾选 32 项，请先取消部分勾选。"];
        return;
    }
    // Pre-validate the whole selection before any write (reference
    // _FPSkinBatchValidate: unowned / unknown-base rows are rejected up front;
    // base skins with owned==1 and skinId==baseId are allowed for star upgrades).
    NSMutableArray<NSDictionary *> *bad = [NSMutableArray array];
    for (NSDictionary *it in sel) {
        int skinId = [it[@"skinId"] intValue];
        int baseId = [it[@"baseId"] intValue];
        BOOL owned = [it[@"owned"] intValue] != 0;
        if (!owned || skinId <= 0 || baseId <= 0) [bad addObject:it];
    }
    if (bad.count) {
        [self alertTitle:@"提交前检查未通过"
                  message:[NSString stringWithFormat:@"有 %lu 项未拥有或所属家族未确认，已在提交前拒绝；请取消勾选后重试。",
                           (unsigned long)bad.count]];
        return;
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"批量升星"
                                                                message:[NSString stringWithFormat:@"为选中的 %lu 项皮肤设置目标星级（0..25）。\n逐项调用游戏升星接口并保存/回读，每项后校验列表快照仅目标星级变化；异常即停，已完成项不回滚。", (unsigned long)sel.count]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"目标星级 0..25";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"0";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"开始" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSString *txt = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:
                         [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        void (^failAlert)(NSString *, NSString *) = ^(NSString *title, NSString *msg) {
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf alertTitle:title message:msg]; });
        };
        if (txt.length == 0 || txt.length > 2) {
            failAlert(@"星级无效", @"请输入 0..25 的整数。");
            return;
        }
        for (NSUInteger i = 0; i < txt.length; i++) {
            unichar c = [txt characterAtIndex:i];
            if (c < '0' || c > '9') {
                failAlert(@"星级无效", @"请输入 0..25 的整数。");
                return;
            }
        }
        int target = txt.intValue;
        if (target < 0 || target > 25) {
            failAlert(@"星级无效", @"请输入 0..25 的整数。");
            return;
        }
        NSDictionary *snap = [XYZAdvanced skinBatchSnapshot];
        if (!snap) {
            failAlert(@"无法开始", @"皮肤快照读取失败，请确认在游戏主界面后刷新重试。");
            return;
        }
        [weakSelf setSkinBatchBusy:YES];
        [weakSelf rebuildDetail];
        weakSelf.leftCountLabel.text = [NSString stringWithFormat:@"批量升星 0/%lu …", (unsigned long)sel.count];
        [weakSelf runSkinBatchWithTarget:target items:sel index:0 expected:snap okCount:0 skipped:0];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)runSkinBatchWithTarget:(int)target items:(NSArray<NSDictionary *> *)items
                         index:(NSInteger)index expected:(NSDictionary *)expected
                       okCount:(NSInteger)okCount skipped:(NSInteger)skipped {
    if (self.batchCancelled) {
        [self setSkinBatchBusy:NO];
        return;
    }
    if (index >= (NSInteger)items.count) {
        [self setSkinBatchBusy:NO];
        [self updateLeftCount];
        [self refreshTapped];
        [self alertTitle:@"批量升星完成"
                  message:[NSString stringWithFormat:@"成功 %ld 项，跳过（已是目标星级）%ld 项。\n请回游戏皮肤页核对。",
                           (long)okCount, (long)skipped]];
        return;
    }
    NSDictionary *it = items[(NSUInteger)index];
    int skinId = [it[@"skinId"] intValue];
    int baseId = [it[@"baseId"] intValue];
    int current = [it[@"level"] intValue];
    if (current == target) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf runSkinBatchWithTarget:target items:items index:index + 1 expected:expected
                                     okCount:okCount skipped:skipped + 1];
        });
        return;
    }
    NSError *err = nil;
    NSDictionary *after = nil;
    BOOL ok = [XYZAdvanced skinBatchSetSkin:it targetLevel:target expectedSnapshot:expected
                              afterSnapshot:&after error:&err];
    if (ok && after) {
        self.leftCountLabel.text = [NSString stringWithFormat:@"批量升星 %ld/%lu …",
                                    (long)index + 1, (unsigned long)items.count];
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf runSkinBatchWithTarget:target items:items index:index + 1 expected:after
                                     okCount:okCount + 1 skipped:skipped];
        });
        return;
    }
    [self setSkinBatchBusy:NO];
    [self updateLeftCount];
    [self refreshTapped];
    [self alertTitle:@"批量升星已停止"
              message:[NSString stringWithFormat:@"此前 %ld 项已成功；第 %ld 项（皮肤 %d）失败：%@。\n已完成项不回滚，请核对游戏内状态。",
                       (long)okCount, (long)index + 1, skinId,
                       err.localizedDescription ?: @"未知错误"]];
}

#pragma mark Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.items.count > 0 ? (NSInteger)self.items.count : 1;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.items.count == 0) {
        static NSString *emptyID = @"XYZSkinEmptyCell";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:emptyID];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:emptyID];
            cell.backgroundColor = [UIColor clearColor];
            cell.contentView.backgroundColor = [UIColor clearColor];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        }
        cell.textLabel.text = @"暂无皮肤";
        cell.textLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        cell.textLabel.textColor = XYZUISubColor();
        cell.detailTextLabel.text = @"进入游戏主界面后点右上角「刷新」";
        cell.detailTextLabel.font = [UIFont systemFontOfSize:11];
        cell.detailTextLabel.numberOfLines = 2;
        return cell;
    }
    static NSString *cellID = @"XYZSkinCell";
    XYZSkinCardCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) cell = [[XYZSkinCardCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cellID];
    NSDictionary *it = self.items[indexPath.row];
    BOOL batchSel = self.batchMode && [self.batchSelected containsObject:[self skinKey:it]];
    BOOL selected = self.batchMode
        ? batchSel
        : (self.selectedItem && [self.selectedItem[@"skinId"] intValue] == [it[@"skinId"] intValue]);
    [cell configureWithSkin:it selected:selected];
    if (self.batchMode) {
        cell.nameLabel.text = [NSString stringWithFormat:@"%@ %@", batchSel ? @"☑" : @"☐", cell.nameLabel.text ?: @"皮肤"];
        BOOL owned = [it[@"owned"] intValue] != 0;
        if (!owned) cell.nameLabel.textColor = XYZUISubColor();
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.items.count == 0) return;
    if (self.batchMode) {
        if (self.batchRunning) return;
        NSDictionary *it = self.items[indexPath.row];
        NSString *k = [self skinKey:it];
        if ([self.batchSelected containsObject:k]) {
            [self.batchSelected removeObject:k];
        } else {
            if (self.batchSelected.count >= 32) {
                [self alertTitle:@"已达上限" message:@"每次最多勾选 32 项，请先取消部分勾选。"];
                return;
            }
            [self.batchSelected addObject:k];
        }
        [self updateLeftCount];
        [self.table reloadData];
        [self rebuildDetail];
        return;
    }
    self.selectedItem = self.items[indexPath.row];
    [self.table reloadData];
    [self rebuildDetail];
}

#pragma mark Detail

- (void)rebuildDetail {
    for (UIView *v in self.detailStack.arrangedSubviews) {
        [self.detailStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    if (self.items.count == 0) {
        UIView *card = XYZUIMakeCard();
        UILabel *t = XYZUIMakeLabel(@"皮肤列表为空", [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold], XYZUIInkColor());
        UILabel *s = XYZUIMakeLabel(@"若刚启动游戏（日志为 managers missing），请进入主界面后点右上角「刷新」；否则请运行 工具 → 新功能诊断 并回传日志尾段。",
                                    [UIFont systemFontOfSize:12], XYZUISubColor());
        [card addSubview:t];
        [card addSubview:s];
        [NSLayoutConstraint activateConstraints:@[
            [t.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
            [t.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
            [t.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
            [s.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:6],
            [s.leadingAnchor constraintEqualToAnchor:t.leadingAnchor],
            [s.trailingAnchor constraintEqualToAnchor:t.trailingAnchor],
            [s.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14],
        ]];
        [self.detailStack addArrangedSubview:card];
        return;
    }
    if (self.batchMode) {
        [self rebuildBatchDetail];
        return;
    }

    NSDictionary *it = self.selectedItem ?: self.items.firstObject;
    self.selectedItem = it;
    int skinId = [it[@"skinId"] intValue];
    int baseId = [it[@"baseId"] intValue];
    int roleId = [it[@"roleId"] intValue] > 0 ? [it[@"roleId"] intValue] : baseId;
    BOOL owned = [it[@"owned"] intValue] != 0;
    BOOL worn = [it[@"worn"] intValue] != 0;
    BOOL isBase = [it[@"isBase"] intValue] != 0 || (skinId > 0 && skinId == baseId);
    NSString *skinName = isBase
        ? [NSString stringWithFormat:@"%@（基础皮肤）", it[@"skinName"] ?: @"皮肤"]
        : (it[@"skinName"] ?: @"皮肤");
    NSString *baseName = it[@"baseName"] ?: @"?";

    UIView *infoCard = XYZUIMakeCard();
    UILabel *name = XYZUIMakeLabel(skinName, [UIFont systemFontOfSize:18 weight:UIFontWeightBold], XYZUIInkColor());
    name.numberOfLines = 1;
    name.lineBreakMode = NSLineBreakByTruncatingTail;
    NSString *stateText = isBase
        ? (worn ? @"基础皮肤（本体默认）· 当前穿戴 · 可升星" : @"基础皮肤（本体默认）· 可升星")
        : (owned
            ? (worn ? @"已拥有 · 当前穿戴" : @"已拥有 · 可在游戏皮肤页穿戴")
            : (worn ? @"未拥有 · 当前穿戴" : @"未拥有 · 可强制上阵"));
    UILabel *state = XYZUIMakeLabel(stateText, [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold],
                                    owned ? [UIColor systemGreenColor] : [UIColor systemOrangeColor]);
    state.numberOfLines = 1;
    UILabel *info = XYZUIMakeLabel([NSString stringWithFormat:@"皮肤编号  %d\n所属本体  %@ · #%d\n家族编号  %d\n当前星级  %@",
                                                              skinId, baseName, roleId, baseId, it[@"level"] ?: @"?"],
                                   [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular], XYZUISubColor());
    info.numberOfLines = 4;
    [infoCard addSubview:name];
    [infoCard addSubview:state];
    [infoCard addSubview:info];
    [NSLayoutConstraint activateConstraints:@[
        [name.topAnchor constraintEqualToAnchor:infoCard.topAnchor constant:14],
        [name.leadingAnchor constraintEqualToAnchor:infoCard.leadingAnchor constant:14],
        [name.trailingAnchor constraintEqualToAnchor:infoCard.trailingAnchor constant:-14],
        [state.topAnchor constraintEqualToAnchor:name.bottomAnchor constant:4],
        [state.leadingAnchor constraintEqualToAnchor:name.leadingAnchor],
        [state.trailingAnchor constraintLessThanOrEqualToAnchor:infoCard.trailingAnchor constant:-14],
        [info.topAnchor constraintEqualToAnchor:state.bottomAnchor constant:10],
        [info.leadingAnchor constraintEqualToAnchor:name.leadingAnchor],
        [info.trailingAnchor constraintEqualToAnchor:name.trailingAnchor],
        [info.bottomAnchor constraintEqualToAnchor:infoCard.bottomAnchor constant:-14],
    ]];
    [self.detailStack addArrangedSubview:infoCard];

    UIView *actions = XYZUIMakeCard();
    UIStackView *st = [[UIStackView alloc] initWithFrame:CGRectZero];
    st.axis = UILayoutConstraintAxisVertical;
    st.spacing = 8;
    st.translatesAutoresizingMaskIntoConstraints = NO;
    [actions addSubview:st];
    [NSLayoutConstraint activateConstraints:@[
        [st.topAnchor constraintEqualToAnchor:actions.topAnchor constant:12],
        [st.leadingAnchor constraintEqualToAnchor:actions.leadingAnchor constant:12],
        [st.trailingAnchor constraintEqualToAnchor:actions.trailingAnchor constant:-12],
        [st.bottomAnchor constraintEqualToAnchor:actions.bottomAnchor constant:-12],
    ]];

    if (!isBase && !owned) {
        UIButton *acquire = XYZUIMakeFilledButton(@"获取皮肤（游戏 BuySkin）");
        [acquire addTarget:self action:@selector(detailAcquireTapped) forControlEvents:UIControlEventTouchUpInside];
        [st addArrangedSubview:acquire];
    }
    UIButton *level = XYZUIMakeSoftButton(@"皮肤升星（0..25）", XYZUIAccentColor());
    [level addTarget:self action:@selector(detailLevelTapped) forControlEvents:UIControlEventTouchUpInside];
    [st addArrangedSubview:level];

    if (!isBase) {
        UIButton *wear = XYZUIMakeFilledButton(owned ? @"强制上阵（已拥有：请回游戏皮肤页穿戴）" : @"强制上阵（归档写入 + curSkin）");
        [wear addTarget:self action:@selector(detailWearTapped) forControlEvents:UIControlEventTouchUpInside];
        wear.enabled = !owned;
        if (owned) wear.alpha = 0.4f;
        [st addArrangedSubview:wear];

        if (owned) {
            UIButton *revoke = XYZUIMakeSoftButton(@"取消获取（revoke）", [UIColor systemRedColor]);
            [revoke addTarget:self action:@selector(detailRevokeTapped) forControlEvents:UIControlEventTouchUpInside];
            [st addArrangedSubview:revoke];
        }
    }
    [self.detailStack addArrangedSubview:actions];

    NSString *noteText = isBase
        ? @"基础皮肤（本体默认）仅支持 0..25 皮肤升星（含右上角「批量」升星），不可获取、强制上阵或撤销；升星完成后请点「保存存档 → 保存并上传到服务器」。"
        : @"获取 / 升星调用游戏接口（BuySkin / UpgradeSkin）。强制上阵仅对未拥有皮肤：写入本地归档与内存 curSkin 并自动登记保护，完成后请前往「保存存档 → 保存并上传到服务器」，同步时会自动保留本次强制上阵皮肤（不会被角色保存覆盖）。已拥有皮肤请回游戏皮肤页穿戴。";
    UILabel *note = XYZUIMakeLabel(noteText, [UIFont systemFontOfSize:11], XYZUISubColor());
    [self.detailStack addArrangedSubview:note];
}

- (void)detailAcquireTapped {
    NSDictionary *it = self.selectedItem;
    if (!it) return;
    int skinId = [it[@"skinId"] intValue];
    int baseId = [it[@"baseId"] intValue];
    int roleId = [it[@"roleId"] intValue] > 0 ? [it[@"roleId"] intValue] : baseId;
    [self confirmAcquireSkin:skinId baseId:roleId name:it[@"skinName"] ?: @""];
}

- (void)detailLevelTapped {
    NSDictionary *it = self.selectedItem;
    if (!it) return;
    int skinId = [it[@"skinId"] intValue];
    // Fengye 0.14.2 _FPSStarBase / _FPSPolicy(stars): the baseId argument for
    // skin stars is the family id (HeroData.skins[0]), i.e. the row's baseId,
    // not the RoleList slot RoleID.
    int baseId = [it[@"baseId"] intValue];
    if (baseId <= 0) baseId = [it[@"roleId"] intValue];
    [self promptSkinLevel:skinId baseId:baseId current:[it[@"level"] intValue]];
}

- (void)detailWearTapped {
    NSDictionary *it = self.selectedItem;
    if (!it) return;
    int skinId = [it[@"skinId"] intValue];
    int baseId = [it[@"baseId"] intValue];
    int roleId = [it[@"roleId"] intValue] > 0 ? [it[@"roleId"] intValue] : baseId;
    [self confirmWearSkin:skinId baseId:baseId roleId:roleId name:it[@"skinName"] ?: @""];
}

- (void)detailRevokeTapped {
    NSDictionary *it = self.selectedItem;
    if (!it) return;
    int skinId = [it[@"skinId"] intValue];
    int baseId = [it[@"baseId"] intValue];
    int roleId = [it[@"roleId"] intValue] > 0 ? [it[@"roleId"] intValue] : baseId;
    [self confirmRevokeSkin:skinId baseId:roleId name:it[@"skinName"] ?: @""];
}

- (void)rebuildBatchDetail {
    UIView *card = XYZUIMakeCard();
    UILabel *t = XYZUIMakeLabel(@"皮肤批量操作（最多 32 项）",
                                [UIFont systemFontOfSize:17 weight:UIFontWeightBold], XYZUIInkColor());
    UILabel *s = XYZUIMakeLabel(
        @"点击左侧皮肤行勾选/取消；支持批量升星（已拥有/基础皮肤）、批量获取（未拥有）、批量强制上阵（未拥有且同本体限 1 件）与批量取消获取（已拥有且未穿戴）。异常立即停止，已完成项不回滚。",
        [UIFont systemFontOfSize:12], XYZUISubColor());
    UILabel *count = XYZUIMakeLabel([NSString stringWithFormat:@"已选 %lu / 32 项", (unsigned long)self.batchSelected.count],
                                    [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold], XYZUIInkColor());
    UIButton *allOwned = XYZUIMakeSmallSoftButton(@"全选已拥有", XYZUIAccentColor());
    [allOwned addTarget:self action:@selector(batchSelectOwnedTapped) forControlEvents:UIControlEventTouchUpInside];
    allOwned.enabled = !self.batchRunning;
    UIButton *allUnowned = XYZUIMakeSmallSoftButton(@"全选未拥有", XYZUIAccentColor());
    [allUnowned addTarget:self action:@selector(batchSelectUnownedTapped) forControlEvents:UIControlEventTouchUpInside];
    allUnowned.enabled = !self.batchRunning;
    UIButton *clear = XYZUIMakeSmallSoftButton(@"清空", XYZUIAccentColor());
    [clear addTarget:self action:@selector(batchClearTapped) forControlEvents:UIControlEventTouchUpInside];
    clear.enabled = !self.batchRunning;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[allOwned, allUnowned, clear]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 6;
    row.distribution = UIStackViewDistributionFillEqually;

    BOOL canRun = !self.batchRunning && self.batchSelected.count > 0;
    UIButton *startStar = XYZUIMakeFilledButton(self.batchRunning ? @"批量进行中…" : @"批量升星（0..25）");
    [startStar addTarget:self action:@selector(batchStartTapped) forControlEvents:UIControlEventTouchUpInside];
    startStar.enabled = canRun;
    if (!canRun) startStar.alpha = 0.5f;

    UIButton *startAcq = XYZUIMakeSoftButton(@"批量获取皮肤（未拥有）", XYZUIAccentColor());
    [startAcq addTarget:self action:@selector(batchAcquireTapped) forControlEvents:UIControlEventTouchUpInside];
    startAcq.enabled = canRun;
    if (!canRun) startAcq.alpha = 0.5f;

    UIButton *startWear = XYZUIMakeSoftButton(@"批量强制上阵（未拥有）", [UIColor systemOrangeColor]);
    [startWear addTarget:self action:@selector(batchWearTapped) forControlEvents:UIControlEventTouchUpInside];
    startWear.enabled = canRun;
    if (!canRun) startWear.alpha = 0.5f;

    UIButton *startRev = XYZUIMakeSoftButton(@"批量取消获取（已拥有）", [UIColor systemRedColor]);
    [startRev addTarget:self action:@selector(batchRevokeTapped) forControlEvents:UIControlEventTouchUpInside];
    startRev.enabled = canRun;
    if (!canRun) startRev.alpha = 0.5f;

    UIStackView *st = [[UIStackView alloc] initWithArrangedSubviews:@[t, s, count, row, startStar, startAcq, startWear, startRev]];
    st.axis = UILayoutConstraintAxisVertical;
    st.spacing = 8;
    st.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:st];
    [NSLayoutConstraint activateConstraints:@[
        [st.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [st.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [st.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [st.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14],
    ]];
    [self.detailStack addArrangedSubview:card];

    // List selected items summary.
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSDictionary *it in self.items) {
        if (![self.batchSelected containsObject:[self skinKey:it]]) continue;
        BOOL isBase = [it[@"isBase"] intValue] != 0 ||
                      ([it[@"skinId"] intValue] > 0 && [it[@"skinId"] intValue] == [it[@"baseId"] intValue]);
        NSString *tag = isBase ? @"基础皮肤" : ([it[@"owned"] intValue] ? ([it[@"worn"] intValue] ? @"已拥有·穿戴中" : @"已拥有") : @"未拥有");
        [lines addObject:[NSString stringWithFormat:@"编号 %@ · %@ · 本体 %@ · 星级 %@ · %@",
                          it[@"skinId"] ?: @"?", it[@"skinName"] ?: @"皮肤",
                          it[@"baseId"] ?: @"?", it[@"level"] ?: @"?", tag]];
    }
    if (lines.count) {
        UIView *listCard = XYZUIMakeCard();
        UILabel *l = XYZUIMakeLabel([lines componentsJoinedByString:@"\n"],
                                    [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular], XYZUISubColor());
        [listCard addSubview:l];
        [NSLayoutConstraint activateConstraints:@[
            [l.topAnchor constraintEqualToAnchor:listCard.topAnchor constant:12],
            [l.leadingAnchor constraintEqualToAnchor:listCard.leadingAnchor constant:12],
            [l.trailingAnchor constraintEqualToAnchor:listCard.trailingAnchor constant:-12],
            [l.bottomAnchor constraintEqualToAnchor:listCard.bottomAnchor constant:-12],
        ]];
        [self.detailStack addArrangedSubview:listCard];
    }
}

#pragma mark Actions (unchanged core semantics)

- (void)confirmAcquireSkin:(int)skinId baseId:(int)baseId name:(NSString *)name {
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"获取皮肤"
                         message:[NSString stringWithFormat:@"调用游戏购买接口（ID %d）并保存皮肤列表？%@\n可能产生游戏内消耗；结果以游戏内为准。", skinId, name]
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

- (void)confirmWearSkin:(int)skinId baseId:(int)baseId roleId:(int)roleId name:(NSString *)name {
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"强制上阵皮肤"
                         message:[NSString stringWithFormat:@"把本体 %d（存档基ID %d）的穿戴皮肤写为 %d（%@）？\n强制上阵仅用于未拥有皮肤：原位修补角色穿戴归档并写入内存 curSkin，同时自动登记防覆盖保护。完成后请立即执行「保存并上传到服务器」，同步时会自动保留该穿戴皮肤。", roleId > 0 ? roleId : baseId, baseId, skinId, name]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *err = nil;
        BOOL ok = [XYZAdvanced wearSkin:skinId baseId:baseId error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            [strongSelf refreshTapped];
            if (!ok) {
                [strongSelf showResult:NO error:err success:nil];
                return;
            }
            UIAlertController *done = [UIAlertController
                alertControllerWithTitle:@"强制上阵已写入"
                                 message:@"穿戴归档与内存 curSkin 已写入并登记保护。\n请点下方「去保存并上传」同步到服务器（同步时会自动在角色保存后重新保留本次强制上阵皮肤，不会被覆盖），待提示「上传成功」后再强关重开。"
                          preferredStyle:UIAlertControllerStyleAlert];
            [done addAction:[UIAlertAction actionWithTitle:@"稍后" style:UIAlertActionStyleCancel handler:nil]];
            [done addAction:[UIAlertAction actionWithTitle:@"去保存并上传" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *act) {
                __strong typeof(weakSelf) s2 = weakSelf;
                if (!s2 || !s2.navigationController) return;
                XYZCloudUploadViewController *vc = [XYZCloudUploadViewController new];
                [s2.navigationController pushViewController:vc animated:YES];
            }]];
            [strongSelf presentViewController:done animated:YES completion:nil];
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

#pragma mark - Card list (v41.0.2, mirrors 升级.dylib DMGCard module)

static BOOL XYZCardParseDouble(NSString *text, double *out) {
    if (out) *out = 0;
    if (![text isKindOfClass:[NSString class]]) return NO;
    NSString *t = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (t.length == 0 || t.length > 32) return NO;
    NSScanner *sc = [NSScanner scannerWithString:t];
    double v = 0;
    if (![sc scanDouble:&v] || ![sc isAtEnd] || !isfinite(v)) return NO;
    if (out) *out = v;
    return YES;
}

static BOOL XYZCardParsePositiveInt(NSString *text, int *out) {
    if (out) *out = 0;
    if (![text isKindOfClass:[NSString class]]) return NO;
    NSString *t = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (t.length == 0 || t.length > 10) return NO;
    for (NSUInteger i = 0; i < t.length; i++) {
        unichar c = [t characterAtIndex:i];
        if (c < '0' || c > '9') return NO;
    }
    long long v = t.longLongValue;
    if (v <= 0 || v > INT32_MAX) return NO;
    if (out) *out = (int)v;
    return YES;
}

@interface XYZCardItemCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *detailLabel;
- (void)configureWithCard:(NSDictionary *)it selected:(BOOL)selected;
@end

@implementation XYZCardItemCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _card = XYZUIMakeCard();
        _nameLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold], XYZUIInkColor());
        _nameLabel.numberOfLines = 1;
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _detailLabel = XYZUIMakeLabel(@"", [UIFont monospacedDigitSystemFontOfSize:10.5 weight:UIFontWeightRegular], XYZUISubColor());
        _detailLabel.numberOfLines = 2;
        [_card addSubview:_nameLabel];
        [_card addSubview:_detailLabel];
        [self.contentView addSubview:_card];
        [NSLayoutConstraint activateConstraints:@[
            [_card.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:8],
            [_card.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-8],
            [_card.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4],
            [_card.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-4],
            [_nameLabel.topAnchor constraintEqualToAnchor:_card.topAnchor constant:8],
            [_nameLabel.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:10],
            [_nameLabel.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-10],
            [_detailLabel.topAnchor constraintEqualToAnchor:_nameLabel.bottomAnchor constant:2],
            [_detailLabel.leadingAnchor constraintEqualToAnchor:_nameLabel.leadingAnchor],
            [_detailLabel.trailingAnchor constraintEqualToAnchor:_nameLabel.trailingAnchor],
            [_detailLabel.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:-8],
        ]];
    }
    return self;
}
- (void)configureWithCard:(NSDictionary *)it selected:(BOOL)selected {
    self.nameLabel.text = [NSString stringWithFormat:@"%@", it[@"name"] ?: @"卡牌"];
    NSString *qual = [it[@"qualityKnown"] boolValue]
        ? [NSString stringWithFormat:@"品质 %@", it[@"quality"] ?: @"?"] : @"品质未知";
    NSString *eq = [it[@"equippedKnown"] boolValue]
        ? ([it[@"equipped"] boolValue] ? @"已装备" : @"背包") : @"状态未知";
    self.detailLabel.text = [NSString stringWithFormat:@"唯一编号 %@ · 编号 %@ · %@ · %@",
                             it[@"uid"] ?: @"?", it[@"id"] ?: @"?", qual, eq];
    self.nameLabel.textColor = selected ? XYZUIAccentColor() : XYZUIInkColor();
    self.card.layer.borderWidth = selected ? 1.5f : 0.0f;
    self.card.layer.borderColor = selected
        ? [XYZUIAccentColor() colorWithAlphaComponent:0.65f].CGColor
        : [UIColor clearColor].CGColor;
}
@end

@interface XYZCardOptionPickerViewController : UITableViewController
@property (nonatomic, copy) NSArray<NSDictionary *> *options;
@property (nonatomic, copy) NSArray<NSDictionary *> *filtered;
@property (nonatomic, copy) void (^onPick)(NSDictionary *option);
@end

@implementation XYZCardOptionPickerViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"选择词条";
    self.options = self.options ?: @[];
    self.filtered = self.options;
    self.tableView.rowHeight = 50;
    self.tableView.tableFooterView = [UIView new];
    UITextField *search = [[UITextField alloc] initWithFrame:CGRectMake(0, 0, 320, 36)];
    search.placeholder = @"搜索词条名称或编号";
    search.borderStyle = UITextBorderStyleRoundedRect;
    search.clearButtonMode = UITextFieldViewModeWhileEditing;
    search.autocorrectionType = UITextAutocorrectionTypeNo;
    search.autocapitalizationType = UITextAutocapitalizationTypeNone;
    search.returnKeyType = UIReturnKeySearch;
    [search addTarget:self action:@selector(searchChanged:) forControlEvents:UIControlEventEditingChanged];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 48)];
    search.frame = CGRectMake(12, 6, 320, 36);
    search.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:search];
    self.tableView.tableHeaderView = header;
    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"返回" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(closeTapped)];
    if (self.options.count == 0) {
        UILabel *empty = XYZUIMakeLabel(@"词条配置为空，可返回后手动输入已知 ID；保存仍会校验真实池。\n进入游戏主界面后点右上角刷新可重读配置。",
                                        [UIFont systemFontOfSize:13], XYZUISubColor());
        empty.textAlignment = NSTextAlignmentCenter;
        self.tableView.backgroundView = empty;
    }
}
- (void)closeTapped { [self.navigationController popViewControllerAnimated:YES]; }
- (void)searchChanged:(UITextField *)tf {
    NSString *q = [tf.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].lowercaseString;
    if (q.length == 0) {
        self.filtered = self.options;
    } else {
        NSMutableArray *arr = [NSMutableArray array];
        for (NSDictionary *d in self.options) {
            NSString *name = [NSString stringWithFormat:@"%@", d[@"name"] ?: @""].lowercaseString;
            NSString *key = [NSString stringWithFormat:@"%@", d[@"key"] ?: @""].lowercaseString;
            NSString *ids = [NSString stringWithFormat:@"%@", d[@"id"] ?: @""];
            if ([name containsString:q] || [key containsString:q] || [ids containsString:q]) [arr addObject:d];
        }
        self.filtered = arr;
    }
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.filtered.count;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"XYZCardOptionCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
    NSDictionary *d = self.filtered[(NSUInteger)indexPath.row];
    cell.textLabel.text = [NSString stringWithFormat:@"编号 %@ · %@", d[@"id"] ?: @"?", d[@"name"] ?: @"?"];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · 默认 %@ · 上限 %@",
                                 d[@"key"] ?: @"?", d[@"value"] ?: @"?", d[@"valueMax"] ?: @"?"];
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *d = self.filtered[(NSUInteger)indexPath.row];
    if (self.onPick) self.onPick(d);
}
@end

@interface XYZCardListViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
@property (nonatomic, copy) NSArray<NSDictionary *> *filtered;
@property (nonatomic, copy) NSArray<NSDictionary *> *options;
@property (nonatomic, strong) NSDictionary *selectedItem;
@property (nonatomic, strong) NSMutableSet<NSString *> *selectedUIDs;
@property (nonatomic, assign) BOOL checkMode;
@property (nonatomic, assign) NSInteger selectedSlot;
@property (nonatomic, assign) NSInteger presetSegIndex;
@property (nonatomic, copy) NSString *presetValueText;
@property (nonatomic, copy) NSString *lastFlashReason;
@property (nonatomic, strong) NSDictionary *lastRedSummary;
@property (nonatomic, assign) BOOL extraBatchRunning;
@property (nonatomic, assign) BOOL extraBatchCancelled;
@property (nonatomic, assign) NSInteger extraBatchKind; // 1=preset, 2=flash
@property (nonatomic, copy) NSString *extraBatchStatus;

@property (nonatomic, strong) UIView *leftPane;
@property (nonatomic, strong) UIView *rightPane;
@property (nonatomic, strong) UILabel *leftCountLabel;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) UIButton *batchToggleButton;
@property (nonatomic, strong) UIButton *selectAllButton;
@property (nonatomic, strong) UIButton *clearButton;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UIScrollView *detailScroll;
@property (nonatomic, strong) UIStackView *detailStack;

@property (nonatomic, strong) UISegmentedControl *slotSeg;
@property (nonatomic, strong) UITextField *aidField;
@property (nonatomic, strong) UITextField *valueField;
@property (nonatomic, strong) UILabel *editHint;
@property (nonatomic, strong) UIButton *saveSlotButton;
@property (nonatomic, copy) NSArray<NSDictionary *> *currentAttrs;

@property (nonatomic, strong) UISegmentedControl *presetSeg;
@property (nonatomic, strong) UITextField *presetValueField;
@property (nonatomic, strong) UILabel *flashReasonLabel;
@property (nonatomic, strong) UILabel *redCountLabel;
@property (nonatomic, strong) UILabel *redStatusLabel;
@property (nonatomic, strong) UILabel *redResultsLabel;
- (void)refreshTapped;
- (void)applyFilter;
- (void)updateLeftCount;
- (void)alertTitle:(NSString *)title message:(NSString *)message;
- (void)rebuildDetail;
- (void)fillEditFieldsForSlot:(NSInteger)slot;
- (NSString *)summaryText:(NSDictionary *)summary;
- (void)updateRedLabelsWithSummary:(NSDictionary *)summary;
- (void)presetSegChanged:(UISegmentedControl *)seg;
- (void)presetValueChanged:(UITextField *)tf;
- (void)slotSegChanged:(UISegmentedControl *)seg;
@end

@implementation XYZCardListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"卡牌列表";
    self.edgesForExtendedLayout = UIRectEdgeNone;
    XYZGlassInstallBackdrop(self);
    self.items = @[];
    self.filtered = @[];
    self.options = @[];
    self.selectedUIDs = [NSMutableSet set];
    self.selectedSlot = -1;
    self.presetSegIndex = 0;
    self.presetValueText = @"";
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"刷新" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(refreshTapped)];
    [self buildPanes];
    [self refreshTapped];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController || self.navigationController.isBeingDismissed) {
        [XYZAdvanced cancelCardRedBatch];
        self.extraBatchCancelled = YES;
    }
}

- (void)buildPanes {
    self.leftPane = XYZGlassMakePane(YES);
    self.leftCountLabel = XYZUIMakeLabel(@"卡牌目录", [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold], XYZUISubColor());
    self.leftCountLabel.numberOfLines = 1;
    self.searchField = [UITextField new];
    self.searchField.placeholder = @"搜索名称或编号";
    self.searchField.font = [UIFont systemFontOfSize:12];
    self.searchField.backgroundColor = [UIColor tertiarySystemFillColor];
    self.searchField.layer.cornerRadius = 8;
    self.searchField.layer.cornerCurve = kCACornerCurveContinuous;
    self.searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.searchField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.searchField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.searchField.returnKeyType = UIReturnKeySearch;
    self.searchField.translatesAutoresizingMaskIntoConstraints = NO;
    [self.searchField addTarget:self action:@selector(searchChanged:) forControlEvents:UIControlEventEditingChanged];
    self.batchToggleButton = XYZUIMakeSmallSoftButton(@"批量勾选", XYZUIAccentColor());
    [self.batchToggleButton addTarget:self action:@selector(batchToggleTapped) forControlEvents:UIControlEventTouchUpInside];
    self.selectAllButton = XYZUIMakeSmallSoftButton(@"全选背包", XYZUIAccentColor());
    [self.selectAllButton addTarget:self action:@selector(selectAllRedTapped) forControlEvents:UIControlEventTouchUpInside];
    self.clearButton = XYZUIMakeSmallSoftButton(@"清空", XYZUIAccentColor());
    [self.clearButton addTarget:self action:@selector(clearRedTapped) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *batchRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.batchToggleButton, self.selectAllButton, self.clearButton]];
    batchRow.axis = UILayoutConstraintAxisHorizontal;
    batchRow.spacing = 4;
    batchRow.alignment = UIStackViewAlignmentCenter;
    batchRow.translatesAutoresizingMaskIntoConstraints = NO;

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.backgroundColor = [UIColor clearColor];
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.rowHeight = 70;
    self.table.tableFooterView = [UIView new];
    self.table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.table.translatesAutoresizingMaskIntoConstraints = NO;

    [self.leftPane addSubview:self.leftCountLabel];
    [self.leftPane addSubview:self.searchField];
    [self.leftPane addSubview:batchRow];
    [self.leftPane addSubview:self.table];
    [NSLayoutConstraint activateConstraints:@[
        [self.leftCountLabel.topAnchor constraintEqualToAnchor:self.leftPane.topAnchor constant:8],
        [self.leftCountLabel.leadingAnchor constraintEqualToAnchor:self.leftPane.leadingAnchor constant:10],
        [self.leftCountLabel.trailingAnchor constraintEqualToAnchor:self.leftPane.trailingAnchor constant:-8],
        [self.searchField.topAnchor constraintEqualToAnchor:self.leftCountLabel.bottomAnchor constant:4],
        [self.searchField.leadingAnchor constraintEqualToAnchor:self.leftPane.leadingAnchor constant:8],
        [self.searchField.trailingAnchor constraintEqualToAnchor:self.leftPane.trailingAnchor constant:-8],
        [self.searchField.heightAnchor constraintEqualToConstant:32],
        [batchRow.topAnchor constraintEqualToAnchor:self.searchField.bottomAnchor constant:5],
        [batchRow.leadingAnchor constraintEqualToAnchor:self.leftPane.leadingAnchor constant:8],
        [batchRow.trailingAnchor constraintLessThanOrEqualToAnchor:self.leftPane.trailingAnchor constant:-8],
        [self.table.topAnchor constraintEqualToAnchor:batchRow.bottomAnchor constant:4],
        [self.table.leadingAnchor constraintEqualToAnchor:self.leftPane.leadingAnchor],
        [self.table.trailingAnchor constraintEqualToAnchor:self.leftPane.trailingAnchor],
        [self.table.bottomAnchor constraintEqualToAnchor:self.leftPane.bottomAnchor],
    ]];

    self.rightPane = [UIView new];
    self.rightPane.backgroundColor = [UIColor clearColor];
    self.detailScroll = [UIScrollView new];
    self.detailScroll.alwaysBounceVertical = YES;
    self.detailScroll.showsVerticalScrollIndicator = YES;
    self.detailScroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.detailScroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.rightPane addSubview:self.detailScroll];
    self.detailStack = [[UIStackView alloc] initWithFrame:CGRectZero];
    self.detailStack.axis = UILayoutConstraintAxisVertical;
    self.detailStack.spacing = 10;
    self.detailStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.detailScroll addSubview:self.detailStack];
    [NSLayoutConstraint activateConstraints:@[
        [self.detailScroll.topAnchor constraintEqualToAnchor:self.rightPane.topAnchor],
        [self.detailScroll.leadingAnchor constraintEqualToAnchor:self.rightPane.leadingAnchor],
        [self.detailScroll.trailingAnchor constraintEqualToAnchor:self.rightPane.trailingAnchor],
        [self.detailScroll.bottomAnchor constraintEqualToAnchor:self.rightPane.bottomAnchor],
        [self.detailStack.leadingAnchor constraintEqualToAnchor:self.detailScroll.contentLayoutGuide.leadingAnchor constant:12],
        [self.detailStack.trailingAnchor constraintEqualToAnchor:self.detailScroll.contentLayoutGuide.trailingAnchor constant:-12],
        [self.detailStack.topAnchor constraintEqualToAnchor:self.detailScroll.contentLayoutGuide.topAnchor constant:12],
        [self.detailStack.bottomAnchor constraintEqualToAnchor:self.detailScroll.contentLayoutGuide.bottomAnchor constant:-12],
        [self.detailStack.widthAnchor constraintEqualToAnchor:self.detailScroll.frameLayoutGuide.widthAnchor constant:-24],
    ]];
    [self.view addSubview:self.leftPane];
    [self.view addSubview:self.rightPane];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    CGFloat topInset = self.view.safeAreaInsets.top;
    CGFloat bottomInset = self.view.safeAreaInsets.bottom;
    CGFloat contentHeight = MAX(0, height - topInset - bottomInset);
    CGFloat leftWidth = MIN(330, MAX(150, floor(width * 0.38)));
    self.leftPane.frame = CGRectMake(0, topInset, leftWidth, contentHeight);
    self.rightPane.frame = CGRectMake(leftWidth + 1, topInset, width - leftWidth - 1, contentHeight);
}

- (void)alertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)refreshTapped {
    if (self.extraBatchRunning || [XYZAdvanced cardRedBatchRunning]) return;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *keepUID = weakSelf.selectedItem[@"uid"];
        NSArray<NSDictionary *> *items = [XYZAdvanced loadCards] ?: @[];
        weakSelf.items = items;
        if (weakSelf.options.count == 0) {
            weakSelf.options = [XYZAdvanced cardAttributeOptions] ?: @[];
        }
        NSMutableSet<NSString *> *aliveUIDs = [NSMutableSet set];
        for (NSDictionary *it in items) [aliveUIDs addObject:it[@"uid"] ?: @""];
        [weakSelf.selectedUIDs intersectSet:aliveUIDs];
        NSDictionary *sel = nil;
        if (keepUID.length) {
            for (NSDictionary *it in items) {
                if ([it[@"uid"] isEqual:keepUID]) { sel = it; break; }
            }
        }
        if (!sel) sel = items.firstObject;
        if (sel != weakSelf.selectedItem) weakSelf.selectedSlot = -1;
        weakSelf.selectedItem = sel;
        [weakSelf applyFilter];
        [weakSelf.table reloadData];
        [weakSelf rebuildDetail];
    });
}

- (void)applyFilter {
    NSString *q = [self.searchField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].lowercaseString;
    if (q.length == 0) {
        self.filtered = self.items;
    } else {
        NSMutableArray *arr = [NSMutableArray array];
        for (NSDictionary *it in self.items) {
            NSString *name = [NSString stringWithFormat:@"%@", it[@"name"] ?: @""].lowercaseString;
            NSString *uid = [NSString stringWithFormat:@"%@", it[@"uid"] ?: @""];
            NSString *cid = [NSString stringWithFormat:@"%@", it[@"id"] ?: @""];
            if ([name containsString:q] || [uid containsString:q] || [cid containsString:q]) [arr addObject:it];
        }
        self.filtered = arr;
    }
    [self updateLeftCount];
}

- (void)searchChanged:(UITextField *)tf {
    [self applyFilter];
    [self.table reloadData];
}

- (void)updateLeftCount {
    self.leftCountLabel.text = [NSString stringWithFormat:@"共 %lu 张 · 筛选 %lu · 勾选 %lu",
                                (unsigned long)self.items.count, (unsigned long)self.filtered.count,
                                (unsigned long)self.selectedUIDs.count];
    self.selectAllButton.hidden = !self.checkMode;
    self.clearButton.hidden = !self.checkMode;
    [self.batchToggleButton setTitle:(self.checkMode ? @"退出勾选" : @"批量勾选") forState:UIControlStateNormal];
}

- (void)batchToggleTapped {
    if ([XYZAdvanced cardRedBatchRunning] || self.extraBatchRunning) {
        [self alertTitle:@"批量进行中" message:@"请等待当前批量完成或取消剩余项后再切换。"];
        return;
    }
    self.checkMode = !self.checkMode;
    [self updateLeftCount];
    [self.table reloadData];
    [self rebuildDetail];
}

- (void)selectAllRedTapped {
    for (NSDictionary *it in self.filtered) {
        if ([it[@"batchEligible"] boolValue]) {
            [self.selectedUIDs addObject:it[@"uid"] ?: @""];
        }
    }
    [self updateLeftCount];
    [self.table reloadData];
    [self rebuildDetail];
}

- (void)clearRedTapped {
    [self.selectedUIDs removeAllObjects];
    [self updateLeftCount];
    [self.table reloadData];
    [self rebuildDetail];
}

#pragma mark Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.filtered.count > 0 ? (NSInteger)self.filtered.count : 1;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.filtered.count == 0) {
        static NSString *emptyID = @"XYZCardEmptyCell";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:emptyID];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:emptyID];
            cell.backgroundColor = [UIColor clearColor];
            cell.contentView.backgroundColor = [UIColor clearColor];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        }
        NSString *err = [XYZAdvanced cardLastError];
        cell.textLabel.text = self.items.count ? @"无匹配卡牌" : @"暂无卡牌";
        cell.textLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        cell.textLabel.textColor = XYZUISubColor();
        cell.detailTextLabel.text = err.length ? err : @"进入游戏主界面后点右上角「刷新」；卡牌诊断见 工具 → 卡牌诊断（只读）";
        cell.detailTextLabel.font = [UIFont systemFontOfSize:11];
        cell.detailTextLabel.numberOfLines = 3;
        return cell;
    }
    static NSString *cellID = @"XYZCardCell";
    XYZCardItemCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) cell = [[XYZCardItemCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cellID];
    NSDictionary *it = self.filtered[(NSUInteger)indexPath.row];
    BOOL isSel = self.selectedItem && [self.selectedItem[@"uid"] isEqual:it[@"uid"]];
    NSString *rowUID = it[@"uid"] ?: @"";
    BOOL checked = [self.selectedUIDs containsObject:rowUID];
    BOOL highlight = self.checkMode ? (isSel || checked) : isSel;
    [cell configureWithCard:it selected:highlight];
    if (self.checkMode) {
        cell.nameLabel.text = [NSString stringWithFormat:@"%@ %@", checked ? @"☑" : @"☐", it[@"name"] ?: @"卡牌"];
        if (![it[@"batchEligible"] boolValue]) cell.nameLabel.textColor = XYZUISubColor();
    }
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.filtered.count == 0) return;
    NSDictionary *it = self.filtered[(NSUInteger)indexPath.row];
    if (self.checkMode) {
        if (self.extraBatchRunning || [XYZAdvanced cardRedBatchRunning]) return;
        if (![it[@"batchEligible"] boolValue]) {
            [self alertTitle:@"不可加入批量" message:@"仅未装备且品质已知的背包卡可加入批量操作。"];
            return;
        }
        NSString *uid = it[@"uid"] ?: @"";
        if ([self.selectedUIDs containsObject:uid]) [self.selectedUIDs removeObject:uid];
        else [self.selectedUIDs addObject:uid];
        [self updateLeftCount];
        [self.table reloadData];
        [self rebuildDetail];
        return;
    }
    self.selectedItem = it;
    self.selectedSlot = -1;
    [self.table reloadData];
    [self rebuildDetail];
}

#pragma mark Actions

- (void)slotSegChanged:(UISegmentedControl *)seg {
    self.selectedSlot = seg.selectedSegmentIndex;
    [self fillEditFieldsForSlot:self.selectedSlot];
}

- (void)fillEditFieldsForSlot:(NSInteger)slot {
    NSDictionary *it = self.selectedItem;
    BOOL equipped = [it[@"equippedKnown"] boolValue] && [it[@"equipped"] boolValue];
    NSArray<NSDictionary *> *attrs = self.currentAttrs ?: @[];
    if (slot < 0 || slot >= (NSInteger)attrs.count) {
        self.aidField.text = @"";
        self.valueField.text = @"";
        self.editHint.text = @"请先选择卡牌和已有槽位";
        self.saveSlotButton.enabled = NO;
        self.saveSlotButton.alpha = 0.5f;
        return;
    }
    NSDictionary *a = attrs[(NSUInteger)slot];
    BOOL locked = [a[@"locked"] boolValue];
    self.aidField.text = [NSString stringWithFormat:@"%@", a[@"ID"] ?: @""];
    self.valueField.text = [NSString stringWithFormat:@"%.9g", [a[@"Value"] doubleValue]];
    BOOL can = !equipped && slot >= 2 && !locked;
    if (equipped) self.editHint.text = @"已装备卡牌不可修改；请先在游戏内卸下";
    else if (slot < 2) self.editHint.text = @"前 2 槽为基础槽，单槽编辑保留锁定；全 6 槽覆盖请用下方「一键6词条」";
    else if (locked) self.editHint.text = @"此槽被游戏标记为专属锁定槽，拒绝修改";
    else self.editHint.text = @"单槽编辑：只替换当前槽位属性，不新增/不删除槽；保存会先备份再写入/回读/保存/独立回读";
    self.saveSlotButton.enabled = can;
    self.saveSlotButton.alpha = can ? 1.0f : 0.5f;
}

- (void)chooseAttributeTapped {
    if ([XYZAdvanced cardRedBatchRunning] || self.extraBatchRunning) {
        [self alertTitle:@"批量进行中" message:@"请等待当前批量完成或取消剩余项后再编辑。"];
        return;
    }
    XYZCardOptionPickerViewController *vc = [XYZCardOptionPickerViewController new];
    vc.options = self.options ?: @[];
    __weak typeof(self) weakSelf = self;
    vc.onPick = ^(NSDictionary *d) {
        weakSelf.aidField.text = [NSString stringWithFormat:@"%@", d[@"id"] ?: @""];
        weakSelf.valueField.text = [NSString stringWithFormat:@"%.9g", [d[@"value"] doubleValue]];
        [weakSelf.navigationController popViewControllerAnimated:YES];
    };
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)saveSlotTapped {
    if ([XYZAdvanced cardRedBatchRunning] || self.extraBatchRunning) {
        [self alertTitle:@"批量进行中" message:@"请等待当前批量完成或取消剩余项后再保存单槽。"];
        return;
    }
    NSDictionary *it = self.selectedItem;
    if (!it) return;
    NSInteger slot = self.selectedSlot;
    if (slot < 0 || slot >= (NSInteger)self.currentAttrs.count) {
        [self alertTitle:@"未选择槽位" message:@"请先在上方选择要编辑的槽位。"];
        return;
    }
    int aid = 0;
    double val = 0;
    if (!XYZCardParsePositiveInt(self.aidField.text, &aid) || !XYZCardParseDouble(self.valueField.text, &val)) {
        [self alertTitle:@"输入无效" message:@"词条 ID 必须是正整数；数值必须是有限数字（可用小数/负数）。"];
        return;
    }
    if (val < -1e9 || val > 1e9) {
        [self alertTitle:@"输入无效" message:@"数值超出允许范围（-1e9 到 1e9）。"];
        return;
    }
    NSDictionary *cur = self.currentAttrs[(NSUInteger)slot];
    NSString *uid = it[@"uid"] ?: @"";
    NSString *msg = [NSString stringWithFormat:@"卡牌唯一编号 %@ · 槽位 %ld\n%@（编号 %@，值 %@）→ 编号 %d / %.9g\n\n写前会自动本地备份，写入后校验保存。",
                     uid, (long)slot, cur[@"name"] ?: @"?", cur[@"ID"] ?: @"?", cur[@"Value"] ?: @"?",
                     aid, val];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"保存当前槽位并回读"
                                                                message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定写入" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *err = nil;
        BOOL ok = [XYZAdvanced setCardUID:uid slot:slot attributeID:aid value:(float)val error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) {
                [weakSelf alertTitle:@"完成" message:@"保存接口已返回并完成词条独立回读；请在游戏界面及重启后核验。"];
            } else {
                [weakSelf alertTitle:([err.userInfo[@"XYZUnconfirmed"] boolValue] ? @"结果未确认" : @"失败")
                              message:err.localizedDescription ?: @"修改未完成，请查看日志。"];
            }
            [weakSelf refreshTapped];
        });
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)previewPresetTapped {
    NSDictionary *it = self.selectedItem;
    if (!it) return;
    if ([XYZAdvanced cardRedBatchRunning] || self.extraBatchRunning) {
        [self alertTitle:@"正在批量处理" message:@"请先等待或取消剩余批量，再执行预设预览。"];
        return;
    }
    self.presetSegIndex = self.presetSeg.selectedSegmentIndex;
    self.presetValueText = self.presetValueField.text ?: @"";
    NSNumber *valueObj = nil;
    NSString *trim = [self.presetValueText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trim.length > 0) {
        double dv = 0;
        if (!XYZCardParseDouble(trim, &dv)) {
            [self alertTitle:@"数值无效" message:@"请输入有限数值，或留空使用配置默认值。"];
            return;
        }
        valueObj = @(dv);
    }
    NSString *uid = it[@"uid"] ?: @"";
    NSString *reason = nil;
    NSDictionary *plan = [XYZAdvanced previewCardPresetUID:uid target:(int)self.presetSegIndex value:valueObj];
    if (!plan) reason = [XYZAdvanced cardLastError] ?: @"预设检查失败，未写入";
    if (!plan) {
        [self alertTitle:@"预设检查失败，未写入" message:reason];
        return;
    }
    NSDictionary *beforePlan = plan[@"before"];
    NSArray *beforeAttrs = beforePlan[@"attributes"];
    NSArray *six = plan[@"six"];
    NSMutableString *text = [NSMutableString string];
    [text appendFormat:@"全部 6 槽覆盖 · 唯一编号 %@\n当前 %lu 槽 → 6 槽（不足补齐，超过 6 槽拒绝）\n默认 %@ · 上限 %@ · 每槽同值\n\n",
     uid, (unsigned long)beforeAttrs.count, plan[@"default"], plan[@"max"]];
    for (NSUInteger i = 0; i < six.count; i++) {
        NSDictionary *s = six[i];
        if (i < beforeAttrs.count) {
            NSDictionary *b = beforeAttrs[i];
            [text appendFormat:@"槽 %lu：%@（%@）→ %@（%@），数值 %@\n", (unsigned long)(i + 1),
             b[@"name"], b[@"ID"], s[@"name"], s[@"ID"], s[@"Value"]];
        } else {
            [text appendFormat:@"槽 %lu：新增 → %@（%@），数值 %@\n", (unsigned long)(i + 1),
             s[@"name"], s[@"ID"], s[@"Value"]];
        }
    }
    [text appendString:@"\n将覆盖第 1～6 槽（含前 2 基础槽），覆盖后后续闪卡检查可能无法通过。"];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"确认覆盖全部6槽"
                                                                message:text preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消，不写入" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确认覆盖全部6槽" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSError *err = nil;
            BOOL ok = [XYZAdvanced applyCardPresetUID:uid target:(int)weakSelf.presetSegIndex value:valueObj preview:plan error:&err];
            if (ok) {
                [weakSelf alertTitle:@"完成" message:@"本地独立回读确认恰6槽，品质与技能身份保留。前2基础槽已覆盖，后续闪卡可能拒绝；未验证真机被动/服务器/重启。"];
            } else {
                [weakSelf alertTitle:([err.userInfo[@"XYZUnconfirmed"] boolValue] ? @"结果未确认" : @"失败")
                              message:err.localizedDescription ?: @"预设失败，请查看日志"];
            }
            [weakSelf refreshTapped];
        });
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)flashTapped {
    NSDictionary *it = self.selectedItem;
    if (!it) return;
    if ([XYZAdvanced cardRedBatchRunning] || self.extraBatchRunning) {
        [self alertTitle:@"正在批量处理" message:@"请先等待或取消剩余批量。"];
        return;
    }
    NSString *uid = it[@"uid"] ?: @"";
    NSString *reason = [XYZAdvanced cardFlashReasonUID:uid];
    if (reason.length) {
        self.lastFlashReason = reason;
        [self alertTitle:@"闪卡未通过" message:reason];
        return;
    }
    self.lastFlashReason = @"检查通过，尚未写入；确认后再次实时校验";
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"本地转闪卡·六词条"
                                                                message:[NSString stringWithFormat:@"UID %@\n\n检查已通过，尚未修改。保留前2基础槽及合法随机词条，合法但不属于模板的随机槽会按真实池随机补齐；不拉满数值。品质设为 Q6，按模板卡创建官方技能对象。\n将调用原保存，可能参与同步，不代表服务器认可。请先备份存档。确认后将再次实时校验，条件变化仍会拒绝。", uid]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消，不修改" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确认本地转换" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSError *err = nil;
            BOOL ok = [XYZAdvanced makeCardFlashUID:uid error:&err];
            weakSelf.lastFlashReason = ok ? @"本地保存回读确认：Q6、六槽及模板技能对象。未真机被动/服务器验证。" : (err.localizedDescription ?: @"未转换，请查看日志。");
            [weakSelf alertTitle:(ok ? @"完成" : ([err.userInfo[@"XYZUnconfirmed"] boolValue] ? @"结果未确认" : @"失败"))
                          message:weakSelf.lastFlashReason];
            [weakSelf refreshTapped];
        });
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (NSString *)summaryText:(NSDictionary *)summary {
    NSMutableString *s = [NSMutableString string];
    [s appendFormat:@"%@\n总数 %@ · 已处理 %@ · 成功 %@ · 跳过 %@ · 失败 %@ · 剩余 %@%@\n",
     summary[@"stopReason"] ?: @"处理中", summary[@"total"] ?: @0, summary[@"processed"] ?: @0,
     summary[@"changed"] ?: @0, summary[@"skipped"] ?: @0, summary[@"failed"] ?: @0,
     summary[@"cancelled"] ?: @0, [summary[@"saveUncertain"] boolValue] ? @" · 保存不确定" : @""];
    for (NSDictionary *r in summary[@"results"] ?: @[]) {
        NSString *st = r[@"status"];
        NSString *label = [st isEqualToString:@"changed"] ? @"已升红" : ([st isEqualToString:@"skipped"] ? @"跳过" : @"失败");
        [s appendFormat:@"\n唯一编号 %@：%@ — %@", r[@"uid"] ?: @"?", label, r[@"message"] ?: @""];
    }
    return s;
}

- (void)updateRedLabelsWithSummary:(NSDictionary *)summary {
    self.lastRedSummary = summary;
    self.redCountLabel.text = [NSString stringWithFormat:@"已勾选 %lu 张", (unsigned long)self.selectedUIDs.count];
    if (summary) {
        self.redStatusLabel.text = [NSString stringWithFormat:@"%@ · 已处理 %@/%@ · 成功 %@ · 跳过 %@ · 失败 %@ · 剩余 %@%@",
                                    summary[@"stopReason"] ?: @"处理中", summary[@"processed"] ?: @0,
                                    summary[@"total"] ?: @0, summary[@"changed"] ?: @0,
                                    summary[@"skipped"] ?: @0, summary[@"failed"] ?: @0,
                                    summary[@"cancelled"] ?: @0,
                                    [summary[@"saveUncertain"] boolValue] ? @" · 保存不确定" : @""];
        self.redResultsLabel.text = [self summaryText:summary];
    } else {
        self.redStatusLabel.text = [XYZAdvanced cardRedBatchRunning] ? @"批量运行中…" : @"未开始";
        self.redResultsLabel.text = @"";
    }
}

- (void)startRedTapped {
    if ([XYZAdvanced cardRedBatchRunning] || self.extraBatchRunning) {
        [self alertTitle:@"批量运行中" message:@"请等待当前批量完成，或点击取消剩余批量。"];
        return;
    }
    NSMutableArray<NSString *> *uids = [NSMutableArray array];
    for (NSDictionary *it in self.items) {
        if ([self.selectedUIDs containsObject:it[@"uid"] ?: @""]) [uids addObject:it[@"uid"]];
    }
    if (uids.count == 0 || uids.count > 50000) {
        [self alertTitle:@"请勾选卡牌" message:@"请勾选 1 至 50000 张卡牌（先点「批量勾选」再勾选或全选背包）。"];
        return;
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"勾选卡牌批量升红"
                                                                message:[NSString stringWithFormat:@"共 %lu 张。仅将品质提升至红卡（5 级），已红或闪卡自动跳过不降级，不改动词条与技能。", (unsigned long)uids.count]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"开始升红" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL started = [XYZAdvanced startCardRedBatchUIDs:uids
                progress:^(NSDictionary *summary) {
                    [weakSelf updateRedLabelsWithSummary:summary];
                }
                completion:^(NSDictionary *summary) {
                    [weakSelf updateRedLabelsWithSummary:summary];
                    [weakSelf alertTitle:@"批量升红已结束" message:[weakSelf summaryText:summary]];
                    [weakSelf refreshTapped];
                }];
            if (started) {
                [weakSelf updateRedLabelsWithSummary:nil];
            } else {
                [weakSelf alertTitle:@"无法开始" message:[XYZAdvanced cardLastError] ?: @"批量升红未开始"];
            }
        });
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)cancelRedTapped {
    [XYZAdvanced cancelCardRedBatch];
    self.redStatusLabel.text = @"已请求停止剩余项；当前卡保存及回读完成后停止，不回滚已保存成功项。";
}

- (NSArray<NSString *> *)orderedSelectedCardUIDs {
    NSMutableArray<NSString *> *uids = [NSMutableArray array];
    for (NSDictionary *it in self.items) {
        NSString *u = it[@"uid"] ?: @"";
        if (u.length && [self.selectedUIDs containsObject:u]) [uids addObject:u];
    }
    return uids;
}

- (void)cancelExtraBatchTapped {
    if (self.extraBatchRunning) {
        self.extraBatchCancelled = YES;
        self.extraBatchStatus = @"已请求取消剩余项，当前卡完成后停止…";
        self.leftCountLabel.text = self.extraBatchStatus;
    }
}

- (void)batchPresetTapped {
    if ([XYZAdvanced cardRedBatchRunning] || self.extraBatchRunning) {
        [self alertTitle:@"批量运行中" message:@"请等待当前批量完成，或先取消剩余项。"];
        return;
    }
    NSArray<NSString *> *uids = [self orderedSelectedCardUIDs];
    if (uids.count == 0) {
        [self alertTitle:@"请先勾选卡牌" message:@"请先点左侧「批量勾选」并勾选至少 1 张背包卡牌。"];
        return;
    }
    self.presetSegIndex = self.presetSeg ? self.presetSeg.selectedSegmentIndex : self.presetSegIndex;
    self.presetValueText = self.presetValueField ? (self.presetValueField.text ?: @"") : (self.presetValueText ?: @"");
    NSNumber *valueObj = nil;
    NSString *trim = [self.presetValueText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trim.length > 0) {
        double dv = 0;
        if (!XYZCardParseDouble(trim, &dv)) {
            [self alertTitle:@"数值无效" message:@"请输入有限数值，或留空使用配置默认值。"];
            return;
        }
        valueObj = @(dv);
    }
    NSArray<NSString *> *pNames = @[@"六暴击率", @"六物防", @"六能防"];
    NSInteger seg = MIN(MAX(self.presetSegIndex, 0), 2);
    NSString *valDesc = valueObj ? [NSString stringWithFormat:@"%.9g", valueObj.doubleValue] : @"配置默认值";
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"批量一键 6 词条"
                         message:[NSString stringWithFormat:@"对已勾选的 %lu 张背包卡逐张应用「%@」（每槽数值：%@）。\n每张卡均执行预览校验 + 备份 + 写入 + 独立回读；不满足条件的卡自动跳过，保存不确定立即停止。",
                                  (unsigned long)uids.count, pNames[(NSUInteger)seg], valDesc]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"开始批量写入" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.extraBatchRunning = YES;
        self.extraBatchCancelled = NO;
        self.extraBatchKind = 1;
        self.navigationItem.rightBarButtonItem.enabled = NO;
        self.extraBatchStatus = [NSString stringWithFormat:@"批量6词条 0/%lu …", (unsigned long)uids.count];
        self.leftCountLabel.text = self.extraBatchStatus;
        [self rebuildDetail];
        [self runCardPresetBatch:uids target:(int)seg value:valueObj index:0 okCount:0 skipCount:0 failCount:0 log:[NSMutableArray array]];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)runCardPresetBatch:(NSArray<NSString *> *)uids target:(int)target value:(NSNumber *)valueObj
                     index:(NSInteger)index okCount:(NSInteger)okCount skipCount:(NSInteger)skipCount
                 failCount:(NSInteger)failCount log:(NSMutableArray<NSString *> *)logLines {
    if (index >= (NSInteger)uids.count || self.extraBatchCancelled) {
        NSInteger cancelled = MAX(0, (NSInteger)uids.count - index);
        self.extraBatchRunning = NO;
        self.extraBatchCancelled = NO;
        self.extraBatchKind = 0;
        self.extraBatchStatus = nil;
        self.navigationItem.rightBarButtonItem.enabled = YES;
        [self refreshTapped];
        NSMutableString *msg = [NSMutableString stringWithFormat:@"成功 %ld 张 · 跳过 %ld 张 · 失败 %ld 张%@",
                                (long)okCount, (long)skipCount, (long)failCount,
                                cancelled > 0 ? [NSString stringWithFormat:@" · 已取消 %ld 张", (long)cancelled] : @""];
        if (logLines.count > 0) {
            NSArray *show = (logLines.count > 12) ? [logLines subarrayWithRange:NSMakeRange(0, 12)] : logLines;
            [msg appendFormat:@"\n\n明细：\n%@", [show componentsJoinedByString:@"\n"]];
            if (logLines.count > 12) [msg appendFormat:@"\n…其余 %lu 条略", (unsigned long)(logLines.count - 12)];
        }
        [self alertTitle:@"批量一键 6 词条结束" message:msg];
        return;
    }
    NSString *uid = uids[(NSUInteger)index];
    self.extraBatchStatus = [NSString stringWithFormat:@"批量6词条 %ld/%lu …", (long)(index + 1), (unsigned long)uids.count];
    self.leftCountLabel.text = self.extraBatchStatus;

    NSDictionary *plan = [XYZAdvanced previewCardPresetUID:uid target:target value:valueObj];
    if (!plan) {
        NSString *why = [XYZAdvanced cardLastError] ?: @"预览校验未通过";
        [logLines addObject:[NSString stringWithFormat:@"%@：跳过（%@）", uid, why]];
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf runCardPresetBatch:uids target:target value:valueObj index:index + 1
                                 okCount:okCount skipCount:skipCount + 1 failCount:failCount log:logLines];
        });
        return;
    }
    NSError *err = nil;
    BOOL ok = [XYZAdvanced applyCardPresetUID:uid target:target value:valueObj preview:plan error:&err];
    if (!ok) {
        BOOL unconf = [err.userInfo[@"XYZUnconfirmed"] boolValue];
        [logLines addObject:[NSString stringWithFormat:@"%@：失败（%@）", uid, err.localizedDescription ?: @"写入失败"]];
        if (unconf) {
            self.extraBatchRunning = NO;
            self.extraBatchCancelled = NO;
            self.extraBatchKind = 0;
            self.extraBatchStatus = nil;
            self.navigationItem.rightBarButtonItem.enabled = YES;
            [self refreshTapped];
            [self alertTitle:@"批量 6 词条中断（结果未确认）"
                     message:[NSString stringWithFormat:@"此前成功 %ld 张、跳过 %ld 张；卡牌 %@ 保存状态不确定已锁定：%@",
                              (long)okCount, (long)skipCount, uid, err.localizedDescription ?: @"请重启核对存档"]];
            return;
        }
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf runCardPresetBatch:uids target:target value:valueObj index:index + 1
                                 okCount:okCount skipCount:skipCount failCount:failCount + 1 log:logLines];
        });
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf runCardPresetBatch:uids target:target value:valueObj index:index + 1
                             okCount:okCount + 1 skipCount:skipCount failCount:failCount log:logLines];
    });
}

- (void)batchFlashTapped {
    if ([XYZAdvanced cardRedBatchRunning] || self.extraBatchRunning) {
        [self alertTitle:@"批量运行中" message:@"请等待当前批量完成，或先取消剩余项。"];
        return;
    }
    NSArray<NSString *> *uids = [self orderedSelectedCardUIDs];
    if (uids.count == 0) {
        [self alertTitle:@"请先勾选卡牌" message:@"请先点左侧「批量勾选」并勾选至少 1 张背包卡牌。"];
        return;
    }
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"批量转闪卡（Q6·六词条）"
                         message:[NSString stringWithFormat:@"对已勾选的 %lu 张背包卡逐张执行闪卡检查与本地转换。\n不满足条件（含已闪卡/已覆盖前2槽/无模板）自动跳过，保存不确定立即停止。",
                                  (unsigned long)uids.count]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"开始批量转闪卡" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.extraBatchRunning = YES;
        self.extraBatchCancelled = NO;
        self.extraBatchKind = 2;
        self.navigationItem.rightBarButtonItem.enabled = NO;
        self.extraBatchStatus = [NSString stringWithFormat:@"批量转闪卡 0/%lu …", (unsigned long)uids.count];
        self.leftCountLabel.text = self.extraBatchStatus;
        [self rebuildDetail];
        [self runCardFlashBatch:uids index:0 okCount:0 skipCount:0 failCount:0 log:[NSMutableArray array]];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)runCardFlashBatch:(NSArray<NSString *> *)uids index:(NSInteger)index
                  okCount:(NSInteger)okCount skipCount:(NSInteger)skipCount
                failCount:(NSInteger)failCount log:(NSMutableArray<NSString *> *)logLines {
    if (index >= (NSInteger)uids.count || self.extraBatchCancelled) {
        NSInteger cancelled = MAX(0, (NSInteger)uids.count - index);
        self.extraBatchRunning = NO;
        self.extraBatchCancelled = NO;
        self.extraBatchKind = 0;
        self.extraBatchStatus = nil;
        self.navigationItem.rightBarButtonItem.enabled = YES;
        [self refreshTapped];
        NSMutableString *msg = [NSMutableString stringWithFormat:@"成功 %ld 张 · 跳过 %ld 张 · 失败 %ld 张%@",
                                (long)okCount, (long)skipCount, (long)failCount,
                                cancelled > 0 ? [NSString stringWithFormat:@" · 已取消 %ld 张", (long)cancelled] : @""];
        if (logLines.count > 0) {
            NSArray *show = (logLines.count > 12) ? [logLines subarrayWithRange:NSMakeRange(0, 12)] : logLines;
            [msg appendFormat:@"\n\n明细：\n%@", [show componentsJoinedByString:@"\n"]];
            if (logLines.count > 12) [msg appendFormat:@"\n…其余 %lu 条略", (unsigned long)(logLines.count - 12)];
        }
        [self alertTitle:@"批量转闪卡结束" message:msg];
        return;
    }
    NSString *uid = uids[(NSUInteger)index];
    self.extraBatchStatus = [NSString stringWithFormat:@"批量转闪卡 %ld/%lu …", (long)(index + 1), (unsigned long)uids.count];
    self.leftCountLabel.text = self.extraBatchStatus;

    NSString *reason = [XYZAdvanced cardFlashReasonUID:uid];
    if (reason.length > 0) {
        [logLines addObject:[NSString stringWithFormat:@"%@：跳过（%@）", uid, reason]];
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf runCardFlashBatch:uids index:index + 1 okCount:okCount skipCount:skipCount + 1 failCount:failCount log:logLines];
        });
        return;
    }
    NSError *err = nil;
    BOOL ok = [XYZAdvanced makeCardFlashUID:uid error:&err];
    if (!ok) {
        BOOL unconf = [err.userInfo[@"XYZUnconfirmed"] boolValue];
        [logLines addObject:[NSString stringWithFormat:@"%@：失败（%@）", uid, err.localizedDescription ?: @"转换失败"]];
        if (unconf) {
            self.extraBatchRunning = NO;
            self.extraBatchCancelled = NO;
            self.extraBatchKind = 0;
            self.extraBatchStatus = nil;
            self.navigationItem.rightBarButtonItem.enabled = YES;
            [self refreshTapped];
            [self alertTitle:@"批量转闪卡中断（结果未确认）"
                     message:[NSString stringWithFormat:@"此前成功 %ld 张、跳过 %ld 张；卡牌 %@ 保存状态不确定已锁定：%@",
                              (long)okCount, (long)skipCount, uid, err.localizedDescription ?: @"请重启核对存档"]];
            return;
        }
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf runCardFlashBatch:uids index:index + 1 okCount:okCount skipCount:skipCount failCount:failCount + 1 log:logLines];
        });
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf runCardFlashBatch:uids index:index + 1 okCount:okCount + 1 skipCount:skipCount failCount:failCount log:logLines];
    });
}

#pragma mark Detail

- (UIView *)cardWithViews:(NSArray<UIView *> *)views spacing:(CGFloat)spacing {
    UIView *card = XYZUIMakeCard();
    UIStackView *st = [[UIStackView alloc] initWithArrangedSubviews:views];
    st.axis = UILayoutConstraintAxisVertical;
    st.spacing = spacing;
    st.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:st];
    [NSLayoutConstraint activateConstraints:@[
        [st.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [st.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [st.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [st.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
    ]];
    return card;
}

- (UILabel *)sectionTitle:(NSString *)text {
    return XYZUIMakeLabel(text, [UIFont systemFontOfSize:15 weight:UIFontWeightBold], XYZUIInkColor());
}

- (void)rebuildDetail {
    for (UIView *v in self.detailStack.arrangedSubviews) {
        [self.detailStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    self.slotSeg = nil;
    self.aidField = nil;
    self.valueField = nil;
    self.editHint = nil;
    self.saveSlotButton = nil;
    self.presetSeg = nil;
    self.presetValueField = nil;
    self.flashReasonLabel = nil;
    self.redCountLabel = nil;
    self.redStatusLabel = nil;
    self.redResultsLabel = nil;
    self.currentAttrs = @[];

    if (self.items.count == 0) {
        UIView *card = XYZUIMakeCard();
        NSString *err = [XYZAdvanced cardLastError];
        UILabel *t = XYZUIMakeLabel(@"卡牌列表为空", [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold], XYZUIInkColor());
        UILabel *s = XYZUIMakeLabel(err.length ? err : @"进入游戏主界面后点右上角「刷新」；若仍为空，请打开 工具 → 卡牌诊断（只读）并回传结果。",
                                    [UIFont systemFontOfSize:12], XYZUISubColor());
        [card addSubview:t];
        [card addSubview:s];
        [NSLayoutConstraint activateConstraints:@[
            [t.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
            [t.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
            [t.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
            [s.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:6],
            [s.leadingAnchor constraintEqualToAnchor:t.leadingAnchor],
            [s.trailingAnchor constraintEqualToAnchor:t.trailingAnchor],
            [s.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14],
        ]];
        [self.detailStack addArrangedSubview:card];
        return;
    }
    NSDictionary *it = self.selectedItem ?: self.items.firstObject;
    self.selectedItem = it;
    NSArray<NSDictionary *> *attrs = it[@"attributes"] ?: @[];
    self.currentAttrs = attrs;
    NSString *uid = it[@"uid"] ?: @"";
    int quality = [it[@"quality"] intValue];
    BOOL qKnown = [it[@"qualityKnown"] boolValue];
    BOOL eqKnown = [it[@"equippedKnown"] boolValue];
    BOOL equipped = eqKnown && [it[@"equipped"] boolValue];

    // 1. Info card
    UILabel *name = XYZUIMakeLabel(it[@"name"] ?: @"卡牌", [UIFont systemFontOfSize:18 weight:UIFontWeightBold], XYZUIInkColor());
    UILabel *state = XYZUIMakeLabel([NSString stringWithFormat:@"唯一编号 %@ · 模板编号 %@ · %@ · %@",
                                     uid, it[@"id"] ?: @"?", qKnown ? [NSString stringWithFormat:@"品质 Q%d", quality] : @"品质未知",
                                     eqKnown ? (equipped ? @"已装备" : @"背包") : @"装备状态未知"],
                                    [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular],
                                    equipped ? [UIColor systemOrangeColor] : XYZUISubColor());
    [self.detailStack addArrangedSubview:[self cardWithViews:@[name, state] spacing:4]];

    // 2. Attributes list card
    NSMutableArray<NSString *> *attrLines = [NSMutableArray array];
    for (NSUInteger i = 0; i < attrs.count; i++) {
        NSDictionary *a = attrs[i];
        int slot = [a[@"slot"] intValue];
        BOOL locked = [a[@"locked"] boolValue];
        BOOL editable = slot >= 2 && !locked && !equipped;
        [attrLines addObject:[NSString stringWithFormat:@"槽位 %ld：%@（编号 %@）数值 %.6g%@",
                              (long)slot, a[@"name"] ?: @"?", a[@"ID"] ?: @"?", [a[@"Value"] doubleValue],
                              editable ? @" · 可编辑" : (equipped ? @" · 已装备不可改" : @" · 基础/锁定不可改")]];
    }
    UILabel *attrLabel = XYZUIMakeLabel(attrLines.count ? [attrLines componentsJoinedByString:@"\n"] : @"暂无词条",
                                        [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular], XYZUISubColor());
    [self.detailStack addArrangedSubview:[self cardWithViews:@[[self sectionTitle:@"当前词条"], attrLabel] spacing:6]];

    // 3. Single-slot edit card
    NSMutableArray<UIView *> *editViews = [NSMutableArray array];
    [editViews addObject:[self sectionTitle:@"属性编辑"]];
    NSMutableArray<NSString *> *slotTitles = [NSMutableArray array];
    for (NSUInteger i = 0; i < attrs.count; i++) [slotTitles addObject:[NSString stringWithFormat:@"%lu", (unsigned long)i]];
    UISegmentedControl *slotSeg = [[UISegmentedControl alloc] initWithItems:slotTitles];
    slotSeg.selectedSegmentIndex = UISegmentedControlNoSegment;
    if (attrs.count > 0) {
        NSInteger pick = self.selectedSlot;
        if (pick < 0 || pick >= (NSInteger)attrs.count) {
            pick = 0;
            for (NSUInteger i = 0; i < attrs.count; i++) {
                NSDictionary *a = attrs[i];
                if ([a[@"slot"] intValue] >= 2 && ![a[@"locked"] boolValue]) { pick = (NSInteger)i; break; }
            }
        }
        self.selectedSlot = pick;
        slotSeg.selectedSegmentIndex = pick;
    }
    [slotSeg addTarget:self action:@selector(slotSegChanged:) forControlEvents:UIControlEventValueChanged];
    self.slotSeg = slotSeg;
    [editViews addObject:slotSeg];
    UILabel *slotNote = XYZUIMakeLabel(@"前 2 基础槽与专属锁不可单槽修改，数值需在配置默认至上限之间。",
                                       [UIFont systemFontOfSize:11], XYZUISubColor());
    [editViews addObject:slotNote];
    UITextField *aidField = [UITextField new];
    aidField.placeholder = @"词条编号";
    aidField.borderStyle = UITextBorderStyleRoundedRect;
    aidField.keyboardType = UIKeyboardTypeNumberPad;
    aidField.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
    aidField.translatesAutoresizingMaskIntoConstraints = NO;
    [aidField.heightAnchor constraintEqualToConstant:36].active = YES;
    self.aidField = aidField;
    UITextField *valField = [UITextField new];
    valField.placeholder = @"输入词条数值（按游戏原始单位）";
    valField.borderStyle = UITextBorderStyleRoundedRect;
    valField.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
    valField.autocorrectionType = UITextAutocorrectionTypeNo;
    valField.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
    valField.translatesAutoresizingMaskIntoConstraints = NO;
    [valField.heightAnchor constraintEqualToConstant:36].active = YES;
    self.valueField = valField;
    [editViews addObject:aidField];
    [editViews addObject:valField];
    UIButton *choose = XYZUIMakeSoftButton(@"从词条表选择", XYZUIAccentColor());
    [choose addTarget:self action:@selector(chooseAttributeTapped) forControlEvents:UIControlEventTouchUpInside];
    [editViews addObject:choose];
    UILabel *hint = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:11], XYZUISubColor());
    self.editHint = hint;
    [editViews addObject:hint];
    UIButton *saveBtn = XYZUIMakeFilledButton(@"保存当前槽位");
    [saveBtn addTarget:self action:@selector(saveSlotTapped) forControlEvents:UIControlEventTouchUpInside];
    self.saveSlotButton = saveBtn;
    [editViews addObject:saveBtn];
    [self fillEditFieldsForSlot:self.selectedSlot];
    [self.detailStack addArrangedSubview:[self cardWithViews:editViews spacing:8]];

    // 4. Preset card
    NSMutableArray<UIView *> *presetViews = [NSMutableArray array];
    [presetViews addObject:[self sectionTitle:@"一键 6 词条"]];
    UISegmentedControl *pseg = [[UISegmentedControl alloc] initWithItems:@[@"六暴击率", @"六物防", @"六能防"]];
    pseg.selectedSegmentIndex = MIN(MAX(self.presetSegIndex, 0), 2);
    [pseg addTarget:self action:@selector(presetSegChanged:) forControlEvents:UIControlEventValueChanged];
    self.presetSeg = pseg;
    [presetViews addObject:pseg];
    UILabel *pnote = XYZUIMakeLabel(@"仅作用于当前未装备的背包卡；留空则使用配置默认值，覆盖后需在预览页确认。",
                                    [UIFont systemFontOfSize:11], XYZUISubColor());
    [presetViews addObject:pnote];
    UITextField *pval = [UITextField new];
    pval.placeholder = @"每槽统一数值（留空为默认值）";
    pval.borderStyle = UITextBorderStyleRoundedRect;
    pval.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
    pval.autocorrectionType = UITextAutocorrectionTypeNo;
    pval.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
    pval.text = self.presetValueText;
    [pval addTarget:self action:@selector(presetValueChanged:) forControlEvents:UIControlEventEditingChanged];
    pval.translatesAutoresizingMaskIntoConstraints = NO;
    [pval.heightAnchor constraintEqualToConstant:36].active = YES;
    self.presetValueField = pval;
    [presetViews addObject:pval];
    BOOL anyCardBatch = self.extraBatchRunning || [XYZAdvanced cardRedBatchRunning];
    UIButton *pbtn = XYZUIMakeFilledButton(@"预览 6 词条方案（当前卡）");
    [pbtn addTarget:self action:@selector(previewPresetTapped) forControlEvents:UIControlEventTouchUpInside];
    pbtn.enabled = !anyCardBatch;
    if (!pbtn.enabled) pbtn.alpha = 0.5f;
    [presetViews addObject:pbtn];
    UIButton *pbatchBtn = XYZUIMakeSoftButton([NSString stringWithFormat:@"批量一键 6 词条（已勾选 %lu 张）", (unsigned long)self.selectedUIDs.count], XYZUIAccentColor());
    [pbatchBtn addTarget:self action:@selector(batchPresetTapped) forControlEvents:UIControlEventTouchUpInside];
    pbatchBtn.enabled = !anyCardBatch && self.selectedUIDs.count > 0;
    if (!pbatchBtn.enabled) pbatchBtn.alpha = 0.5f;
    [presetViews addObject:pbatchBtn];
    if (self.extraBatchRunning && self.extraBatchKind == 1) {
        UIButton *pcancel = XYZUIMakeSoftButton(@"取消剩余批量", [UIColor systemRedColor]);
        [pcancel addTarget:self action:@selector(cancelExtraBatchTapped) forControlEvents:UIControlEventTouchUpInside];
        [presetViews addObject:pcancel];
    }
    [self.detailStack addArrangedSubview:[self cardWithViews:presetViews spacing:8]];

    // 5. Flash card
    NSMutableArray<UIView *> *flashViews = [NSMutableArray array];
    [flashViews addObject:[self sectionTitle:@"品质转换（闪卡）"]];
    UILabel *fnote = XYZUIMakeLabel(@"保留合法已有词条，按允许池补齐至 6 槽并升级为闪卡（品质 6）及对应技能。",
                                    [UIFont systemFontOfSize:11], XYZUISubColor());
    [flashViews addObject:fnote];
    UIButton *fbtn = XYZUIMakeFilledButton(@"闪卡检查 / 转换（当前卡）");
    [fbtn addTarget:self action:@selector(flashTapped) forControlEvents:UIControlEventTouchUpInside];
    fbtn.enabled = !anyCardBatch;
    if (!fbtn.enabled) fbtn.alpha = 0.5f;
    [flashViews addObject:fbtn];
    UIButton *fbatchBtn = XYZUIMakeSoftButton([NSString stringWithFormat:@"批量转闪卡（已勾选 %lu 张）", (unsigned long)self.selectedUIDs.count], XYZUIAccentColor());
    [fbatchBtn addTarget:self action:@selector(batchFlashTapped) forControlEvents:UIControlEventTouchUpInside];
    fbatchBtn.enabled = !anyCardBatch && self.selectedUIDs.count > 0;
    if (!fbatchBtn.enabled) fbatchBtn.alpha = 0.5f;
    [flashViews addObject:fbatchBtn];
    if (self.extraBatchRunning && self.extraBatchKind == 2) {
        UIButton *fcancel = XYZUIMakeSoftButton(@"取消剩余批量", [UIColor systemRedColor]);
        [fcancel addTarget:self action:@selector(cancelExtraBatchTapped) forControlEvents:UIControlEventTouchUpInside];
        [flashViews addObject:fcancel];
    }
    UILabel *freason = XYZUIMakeLabel(self.lastFlashReason.length ? self.lastFlashReason : @"本地保存回读确认：Q6、六槽及模板技能对象。未真机被动/服务器验证。",
                                      [UIFont systemFontOfSize:11], XYZUISubColor());
    freason.numberOfLines = 0;
    self.flashReasonLabel = freason;
    [flashViews addObject:freason];
    [self.detailStack addArrangedSubview:[self cardWithViews:flashViews spacing:7]];

    // 6. Red batch card
    NSMutableArray<UIView *> *redViews = [NSMutableArray array];
    [redViews addObject:[self sectionTitle:@"批量升红（仅品质）"]];
    UILabel *rnote = XYZUIMakeLabel(@"批量仅改红品质 Quality=5，不是完整升阶。点左侧「批量勾选」后勾选行；搜索隐藏勾选仍计入；全选只选可见背包卡。仅品质修改，不重算基础属性、不增加词条；非游戏完整升级。",
                                    [UIFont systemFontOfSize:11], XYZUISubColor());
    [redViews addObject:rnote];
    UILabel *rcount = XYZUIMakeLabel([NSString stringWithFormat:@"已勾选 %lu 张", (unsigned long)self.selectedUIDs.count],
                                     [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold], XYZUIInkColor());
    self.redCountLabel = rcount;
    [redViews addObject:rcount];
    UIButton *rstart = XYZUIMakeFilledButton(@"将勾选卡牌升红（仅品质）");
    [rstart addTarget:self action:@selector(startRedTapped) forControlEvents:UIControlEventTouchUpInside];
    [redViews addObject:rstart];
    UIButton *rcancel = XYZUIMakeSoftButton(@"取消剩余批量", [UIColor systemRedColor]);
    [rcancel addTarget:self action:@selector(cancelRedTapped) forControlEvents:UIControlEventTouchUpInside];
    [redViews addObject:rcancel];
    UILabel *rstatus = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:11], XYZUISubColor());
    rstatus.numberOfLines = 0;
    self.redStatusLabel = rstatus;
    [redViews addObject:rstatus];
    UILabel *rresults = XYZUIMakeLabel(@"", [UIFont monospacedDigitSystemFontOfSize:10.5 weight:UIFontWeightRegular], XYZUISubColor());
    rresults.numberOfLines = 0;
    self.redResultsLabel = rresults;
    [redViews addObject:rresults];
    [self updateRedLabelsWithSummary:self.lastRedSummary];
    UILabel *rfoot = XYZUIMakeLabel(@"逐卡备份/保存/独立回读；取消不回滚已成功项。保存不确定：已禁止后续写，请重启检查存档。",
                                    [UIFont systemFontOfSize:11], XYZUISubColor());
    [redViews addObject:rfoot];
    [self.detailStack addArrangedSubview:[self cardWithViews:redViews spacing:7]];
}

- (void)presetSegChanged:(UISegmentedControl *)seg {
    self.presetSegIndex = seg.selectedSegmentIndex;
}

- (void)presetValueChanged:(UITextField *)tf {
    self.presetValueText = tf.text ?: @"";
}

@end

#pragma mark - Hero ties view controller (v41.0.9)

@interface XYZRoleTiesViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSArray<NSDictionary *> *initialRoles;
@property (nonatomic, copy) NSSet<NSString *> *initialSelectedIDs;

@property (nonatomic, strong) NSArray<NSDictionary *> *roles;
@property (nonatomic, strong) NSArray<NSDictionary *> *filteredRoles;
@property (nonatomic, strong) NSMutableSet<NSString *> *checkedIDs;
@property (nonatomic, copy) NSString *searchText;
@property (nonatomic, assign) BOOL selectorExpanded;
@property (nonatomic, assign) BOOL tiesBusy;
@property (nonatomic, assign) BOOL tiesCancelled;
@property (nonatomic, assign) BOOL tiesUnlockMode;

@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *mainStack;
@property (nonatomic, strong) UILabel *selectedSummaryLabel;
@property (nonatomic, strong) UIButton *toggleSelectListButton;
@property (nonatomic, strong) UIButton *selectAllBtn;
@property (nonatomic, strong) UIButton *clearSelBtn;
@property (nonatomic, strong) UIView *selectorContainer;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) UITableView *roleTable;
@property (nonatomic, strong) NSLayoutConstraint *roleTableHeightConstraint;

@property (nonatomic, strong) UITextField *slotField;
@property (nonatomic, strong) UITextField *targetField;
@property (nonatomic, strong) UIButton *applyButton;
@property (nonatomic, strong) UIButton *unlockButton;
@property (nonatomic, strong) UIButton *stopButton;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UITextView *detailView;
@end

@implementation XYZRoleTiesViewController

static NSString *XYZTiesRoleKey(NSDictionary *r) {
    return [NSString stringWithFormat:@"%@", r[@"id"] ?: @""];
}

static UITextField *XYZTiesMakeNumberField(NSString *placeholder, NSString *defaultText) {
    UITextField *tf = [UITextField new];
    tf.placeholder = placeholder;
    tf.text = defaultText;
    tf.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightMedium];
    tf.textColor = XYZUIInkColor();
    tf.backgroundColor = [UIColor tertiarySystemFillColor];
    tf.layer.cornerRadius = 9;
    tf.layer.cornerCurve = kCACornerCurveContinuous;
    tf.keyboardType = UIKeyboardTypeNumberPad;
    tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    tf.autocorrectionType = UITextAutocorrectionTypeNo;
    tf.translatesAutoresizingMaskIntoConstraints = NO;
    [tf.heightAnchor constraintEqualToConstant:36].active = YES;
    UIView *pad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 36)];
    tf.leftView = pad;
    tf.leftViewMode = UITextFieldViewModeAlways;
    return tf;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"角色羁绊";
    XYZGlassInstallBackdrop(self);
    self.checkedIDs = [NSMutableSet set];
    self.searchText = @"";

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:@"诊断"
                style:UIBarButtonItemStylePlain
               target:self
               action:@selector(showTiesDiagnostics)];

    self.scrollView = [UIScrollView new];
    self.scrollView.accessibilityIdentifier = @"dmg.role.ties";
    self.scrollView.alwaysBounceVertical = YES;
    self.scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.scrollView];

    self.mainStack = [UIStackView new];
    self.mainStack.axis = UILayoutConstraintAxisVertical;
    self.mainStack.spacing = 10;
    self.mainStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scrollView addSubview:self.mainStack];

    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:g.topAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:g.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:g.bottomAnchor],
        [self.mainStack.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor constant:12],
        [self.mainStack.leadingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.leadingAnchor constant:12],
        [self.mainStack.trailingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.trailingAnchor constant:-12],
        [self.mainStack.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor constant:-16],
        [self.mainStack.widthAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.widthAnchor constant:-24],
    ]];

    [self buildRoleSelectionCard];
    [self buildTiesControlCard];
    [self buildResultCard];
    [self loadRolesData];
}

- (void)buildRoleSelectionCard {
    UIView *card = XYZUIMakeCard();
    UILabel *title = XYZUIMakeLabel(@"目标角色（仅已拥有角色）",
                                    [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold], XYZUIInkColor());
    self.selectedSummaryLabel = XYZUIMakeLabel(@"读取中…", [UIFont systemFontOfSize:12], XYZUISubColor());
    self.selectedSummaryLabel.numberOfLines = 2;

    self.toggleSelectListButton = XYZUIMakeSmallSoftButton(@"勾选角色", XYZUIAccentColor());
    [self.toggleSelectListButton addTarget:self action:@selector(toggleSelectorTapped) forControlEvents:UIControlEventTouchUpInside];
    self.selectAllBtn = XYZUIMakeSmallSoftButton(@"全选", XYZUIAccentColor());
    [self.selectAllBtn addTarget:self action:@selector(selectAllRolesTapped) forControlEvents:UIControlEventTouchUpInside];
    self.clearSelBtn = XYZUIMakeSmallSoftButton(@"清空", XYZUISubColor());
    [self.clearSelBtn addTarget:self action:@selector(clearRolesTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *btnRow = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.toggleSelectListButton, self.selectAllBtn, self.clearSelBtn, [UIView new]
    ]];
    btnRow.axis = UILayoutConstraintAxisHorizontal;
    btnRow.spacing = 8;
    btnRow.alignment = UIStackViewAlignmentCenter;

    self.selectorContainer = [UIView new];
    self.selectorContainer.translatesAutoresizingMaskIntoConstraints = NO;
    self.selectorContainer.hidden = YES;

    self.searchField = [UITextField new];
    self.searchField.placeholder = @"搜索角色名称或编号";
    self.searchField.font = [UIFont systemFontOfSize:13];
    self.searchField.textColor = XYZUIInkColor();
    XYZGlassStyleTextField(self.searchField, 10);
    self.searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.searchField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.searchField.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *sfH = [self.searchField.heightAnchor constraintEqualToConstant:34];
    sfH.priority = 999;
    sfH.active = YES;
    UIView *spad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 34)];
    self.searchField.leftView = spad;
    self.searchField.leftViewMode = UITextFieldViewModeAlways;
    [self.searchField addTarget:self action:@selector(searchChanged:) forControlEvents:UIControlEventEditingChanged];

    self.roleTable = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.roleTable.dataSource = self;
    self.roleTable.delegate = self;
    self.roleTable.backgroundColor = [UIColor clearColor];
    self.roleTable.rowHeight = 42;
    self.roleTable.layer.cornerRadius = 9;
    self.roleTable.layer.borderWidth = 0.5;
    self.roleTable.layer.borderColor = [[UIColor separatorColor] colorWithAlphaComponent:0.45].CGColor;
    self.roleTable.tableFooterView = [UIView new];
    self.roleTable.translatesAutoresizingMaskIntoConstraints = NO;
    self.roleTableHeightConstraint = [self.roleTable.heightAnchor constraintEqualToConstant:210];
    self.roleTableHeightConstraint.priority = 999;
    self.roleTableHeightConstraint.active = YES;

    [self.selectorContainer addSubview:self.searchField];
    [self.selectorContainer addSubview:self.roleTable];
    NSLayoutConstraint *tableBot = [self.roleTable.bottomAnchor constraintEqualToAnchor:self.selectorContainer.bottomAnchor];
    tableBot.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [self.searchField.topAnchor constraintEqualToAnchor:self.selectorContainer.topAnchor constant:2],
        [self.searchField.leadingAnchor constraintEqualToAnchor:self.selectorContainer.leadingAnchor],
        [self.searchField.trailingAnchor constraintEqualToAnchor:self.selectorContainer.trailingAnchor],
        [self.roleTable.topAnchor constraintEqualToAnchor:self.searchField.bottomAnchor constant:6],
        [self.roleTable.leadingAnchor constraintEqualToAnchor:self.selectorContainer.leadingAnchor],
        [self.roleTable.trailingAnchor constraintEqualToAnchor:self.selectorContainer.trailingAnchor],
        tableBot,
    ]];

    UIStackView *st = [[UIStackView alloc] initWithArrangedSubviews:@[
        title, self.selectedSummaryLabel, btnRow, self.selectorContainer
    ]];
    st.axis = UILayoutConstraintAxisVertical;
    st.spacing = 8;
    st.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:st];
    [NSLayoutConstraint activateConstraints:@[
        [st.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [st.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [st.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [st.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
    ]];
    [self.mainStack addArrangedSubview:card];
}

- (void)buildTiesControlCard {
    UIView *card = XYZUIMakeCard();
    UILabel *intro = XYZUIMakeLabel(
        @"羁绊 · 使用勾选角色批量执行\n仅已拥有角色；修改按钮保留0槽。解锁按钮直接将已有0～10槽设为目标，不扣材料、不激活角色。原数组为空不创建。槽号是数组位置；保存回读不代表服务器确认。",
        [UIFont systemFontOfSize:12], XYZUISubColor());

    UILabel *slotLbl = XYZUIMakeLabel(@"槽序号（1起；0=全部已有槽）",
                                      [UIFont systemFontOfSize:12 weight:UIFontWeightMedium], XYZUIInkColor());
    self.slotField = XYZTiesMakeNumberField(@"0=全部", @"0");

    UILabel *targetLbl = XYZUIMakeLabel(@"绝对目标等级（1～10，默认1，不自动拉满）",
                                        [UIFont systemFontOfSize:12 weight:UIFontWeightMedium], XYZUIInkColor());
    self.targetField = XYZTiesMakeNumberField(@"1～10", @"1");

    self.applyButton = XYZUIMakeFilledButton(@"应用羁绊（仅已拥有/已解锁槽）");
    [self.applyButton addTarget:self action:@selector(doTiesBatch) forControlEvents:UIControlEventTouchUpInside];

    self.unlockButton = XYZUIMakeFilledButton(@"解锁并设置羁绊（直接数据编辑）");
    self.unlockButton.backgroundColor = [UIColor systemOrangeColor];
    [self.unlockButton addTarget:self action:@selector(doTiesUnlockBatch) forControlEvents:UIControlEventTouchUpInside];

    self.stopButton = XYZUIMakeSoftButton(@"停止后续角色（已处理项不回滚）", [UIColor systemRedColor]);
    self.stopButton.hidden = YES;
    [self.stopButton addTarget:self action:@selector(stopTiesBatch) forControlEvents:UIControlEventTouchUpInside];

    UILabel *warn = XYZUIMakeLabel(
        @"直接数据编辑：解锁按钮包含原0槽；目标是绝对等级1～10，允许降低。写前完整JSON备份，写后保存并回读。不是合法资源交易，不保证服务器接受；失败仅尽力恢复，磁盘/网络副作用不能保证撤销。",
        [UIFont systemFontOfSize:11], [UIColor systemOrangeColor]);

    UIStackView *st = [[UIStackView alloc] initWithArrangedSubviews:@[
        intro, slotLbl, self.slotField, targetLbl, self.targetField,
        self.applyButton, self.unlockButton, self.stopButton, warn
    ]];
    st.axis = UILayoutConstraintAxisVertical;
    st.spacing = 8;
    st.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:st];
    [NSLayoutConstraint activateConstraints:@[
        [st.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [st.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [st.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [st.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
    ]];
    [self.mainStack addArrangedSubview:card];
}

- (void)buildResultCard {
    UIView *card = XYZUIMakeCard();
    self.statusLabel = XYZUIMakeLabel(@"就绪", [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold], XYZUIInkColor());
    self.detailView = [UITextView new];
    self.detailView.editable = NO;
    self.detailView.selectable = YES;
    self.detailView.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    self.detailView.textColor = XYZUIInkColor();
    self.detailView.backgroundColor = [UIColor tertiarySystemFillColor];
    self.detailView.layer.cornerRadius = 9;
    self.detailView.layer.cornerCurve = kCACornerCurveContinuous;
    self.detailView.textContainerInset = UIEdgeInsetsMake(8, 8, 8, 8);
    self.detailView.text = @"逐项结果（可选择复制）";
    self.detailView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.detailView.heightAnchor constraintEqualToConstant:190].active = YES;

    UIStackView *st = [[UIStackView alloc] initWithArrangedSubviews:@[self.statusLabel, self.detailView]];
    st.axis = UILayoutConstraintAxisVertical;
    st.spacing = 8;
    st.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:st];
    [NSLayoutConstraint activateConstraints:@[
        [st.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [st.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [st.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [st.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
    ]];
    [self.mainStack addArrangedSubview:card];
}

- (void)loadRolesData {
    NSArray<NSDictionary *> *list = self.initialRoles.count > 0 ? self.initialRoles : ([XYZAdvanced loadRoles] ?: @[]);
    self.roles = list;
    [self.checkedIDs removeAllObjects];
    NSMutableSet<NSString *> *present = [NSMutableSet set];
    for (NSDictionary *r in list) [present addObject:XYZTiesRoleKey(r)];
    if (self.initialSelectedIDs.count > 0) {
        [self.checkedIDs unionSet:self.initialSelectedIDs];
        [self.checkedIDs intersectSet:present];
    }
    if (self.checkedIDs.count == 0) {
        self.selectorExpanded = YES;
        self.selectorContainer.hidden = NO;
    }
    [self applyFilter];
    [self updateSelectionSummary];
    [self.roleTable reloadData];
}

- (void)applyFilter {
    NSString *q = [self.searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (q.length == 0) {
        self.filteredRoles = self.roles ?: @[];
        return;
    }
    NSString *lower = q.lowercaseString;
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    for (NSDictionary *r in self.roles) {
        NSString *name = [NSString stringWithFormat:@"%@", r[@"name"] ?: @""];
        NSString *idStr = [NSString stringWithFormat:@"%@", r[@"id"] ?: @""];
        if ([name.lowercaseString containsString:lower] || [idStr containsString:q]) {
            [out addObject:r];
        }
    }
    self.filteredRoles = out;
}

- (void)updateSelectionSummary {
    NSUInteger sel = self.checkedIDs.count;
    NSUInteger total = self.roles.count;
    [self.toggleSelectListButton setTitle:(self.selectorExpanded ? @"收起列表" : @"勾选角色")
                                 forState:UIControlStateNormal];
    if (total == 0) {
        self.selectedSummaryLabel.text = @"未读取到已拥有角色（请先进入游戏主界面）";
    } else if (sel == 0) {
        self.selectedSummaryLabel.text = [NSString stringWithFormat:@"已选 0 / %lu 个角色，请先勾选目标角色", (unsigned long)total];
    } else if (sel == 1) {
        NSDictionary *one = nil;
        for (NSDictionary *r in self.roles) {
            if ([self.checkedIDs containsObject:XYZTiesRoleKey(r)]) { one = r; break; }
        }
        int rid = [one[@"id"] intValue];
        NSArray<NSNumber *> *lv = [XYZAdvanced tiesLevelsForRoleID:rid];
        NSString *lvText = @"";
        if (lv.count > 0) {
            NSMutableArray<NSString *> *ps = [NSMutableArray array];
            for (NSNumber *n in lv) [ps addObject:n.stringValue];
            lvText = [NSString stringWithFormat:@" · 当前羁绊 [%@]", [ps componentsJoinedByString:@","]];
        }
        self.selectedSummaryLabel.text = [NSString stringWithFormat:@"已选 1 个：%@（ID %d）%@",
                                          one[@"name"] ?: @"角色", rid, lvText];
    } else {
        self.selectedSummaryLabel.text = [NSString stringWithFormat:@"已选 %lu / %lu 个角色（按 ID 升序逐个处理）",
                                          (unsigned long)sel, (unsigned long)total];
    }
}

- (void)toggleSelectorTapped {
    if (self.tiesBusy) return;
    self.selectorExpanded = !self.selectorExpanded;
    if (!self.selectorExpanded) [self.view endEditing:YES];
    self.selectorContainer.hidden = !self.selectorExpanded;
    [self updateSelectionSummary];
}

- (void)selectAllRolesTapped {
    if (self.tiesBusy) return;
    for (NSDictionary *r in self.filteredRoles) [self.checkedIDs addObject:XYZTiesRoleKey(r)];
    [self updateSelectionSummary];
    [self.roleTable reloadData];
}

- (void)clearRolesTapped {
    if (self.tiesBusy) return;
    [self.checkedIDs removeAllObjects];
    [self updateSelectionSummary];
    [self.roleTable reloadData];
}

- (void)searchChanged:(UITextField *)field {
    self.searchText = field.text ?: @"";
    [self applyFilter];
    [self.roleTable reloadData];
}

- (void)setTiesControlsBusy:(BOOL)busy {
    self.tiesBusy = busy;
    self.slotField.enabled = !busy;
    self.targetField.enabled = !busy;
    self.searchField.enabled = !busy;
    self.roleTable.userInteractionEnabled = !busy;
    self.toggleSelectListButton.enabled = !busy;
    self.selectAllBtn.enabled = !busy;
    self.clearSelBtn.enabled = !busy;
    self.applyButton.enabled = !busy;
    self.applyButton.alpha = busy ? 0.45f : 1.0f;
    self.unlockButton.enabled = !busy;
    self.unlockButton.alpha = busy ? 0.45f : 1.0f;
    self.stopButton.hidden = !busy;
    self.navigationItem.hidesBackButton = busy;
    self.navigationItem.rightBarButtonItem.enabled = !busy;
}

- (void)doTiesBatch { [self beginTiesBatchUnlock:NO]; }
- (void)doTiesUnlockBatch { [self beginTiesBatchUnlock:YES]; }

- (void)stopTiesBatch {
    if (!self.tiesBusy) return;
    self.tiesCancelled = YES;
    self.statusLabel.text = @"正在停止后续角色…";
}

- (void)beginTiesBatchUnlock:(BOOL)unlockMode {
    if (self.tiesBusy) return;
    if (self.checkedIDs.count == 0) {
        self.statusLabel.text = @"请先勾选角色";
        return;
    }
    if ([XYZAdvanced tiesSaveUncertain]) {
        self.statusLabel.text = @"此前羁绊保存状态不确定，已锁定后续写入，请重启游戏核对存档";
        return;
    }
    NSString *slotText = self.slotField.text ?: @"";
    NSString *targetText = self.targetField.text ?: @"";
    int slot = -1, target = -1;
    NSScanner *sc1 = [NSScanner scannerWithString:slotText];
    BOOL ok1 = [sc1 scanInt:&slot] && sc1.isAtEnd;
    NSScanner *sc2 = [NSScanner scannerWithString:targetText];
    BOOL ok2 = [sc2 scanInt:&target] && sc2.isAtEnd;
    if (!ok1 || !ok2 || slot < 0 || slot > 32 || target < 1 || target > 10) {
        self.statusLabel.text = @"仅接受整数：槽0～32（0全部），目标1～10；槽号1起，0全部";
        return;
    }
    NSMutableArray<NSNumber *> *ids = [NSMutableArray arrayWithCapacity:self.checkedIDs.count];
    for (NSString *k in self.checkedIDs) {
        int v = k.intValue;
        if (v > 0) [ids addObject:@(v)];
    }
    [ids sortUsingSelector:@selector(compare:)];
    if (ids.count == 0) {
        self.statusLabel.text = @"请先勾选有效角色";
        return;
    }
    [self.view endEditing:YES];
    [self.slotField resignFirstResponder];
    [self.targetField resignFirstResponder];
    self.tiesUnlockMode = unlockMode;
    self.tiesCancelled = NO;
    [self setTiesControlsBusy:YES];
    [self runTiesIDs:ids index:0 slot:(slot - 1) target:target results:[NSMutableArray array]];
}

- (void)finishTiesBatchWithIDs:(NSArray<NSNumber *> *)ids
                       results:(NSMutableArray<NSDictionary *> *)results
                    stopBanner:(NSString *)stopBanner {
    NSUInteger pass = 0, skip = 0, fail = 0;
    NSUInteger sumNew = 0, sumUpd = 0, sumSkipSlots = 0;
    for (NSDictionary *r in results) {
        NSString *st = r[@"status"] ?: @"failed";
        if ([st isEqualToString:@"updated"]) pass++;
        else if ([st isEqualToString:@"skipped"]) skip++;
        else fail++;
        sumNew += [r[@"newlyUnlocked"] unsignedIntegerValue];
        sumUpd += [r[@"updated"] unsignedIntegerValue];
        sumSkipSlots += [r[@"skippedSlots"] unsignedIntegerValue];
    }
    NSString *summary = nil;
    if (stopBanner.length > 0) {
        summary = stopBanner;
    } else if (self.tiesUnlockMode) {
        summary = [NSString stringWithFormat:
                   @"数据解锁保存回读通过%lu槽；合计更新%lu槽，跳过角色%lu/槽%lu，失败%lu。重启/服务器未验证。",
                   (unsigned long)sumNew, (unsigned long)sumUpd, (unsigned long)skip,
                   (unsigned long)sumSkipSlots, (unsigned long)fail];
    } else {
        summary = [NSString stringWithFormat:
                   @"羁绊完成：保存回读通过%lu，跳过%lu，失败%lu（共%lu）。重启/服务器未验证。",
                   (unsigned long)pass, (unsigned long)skip, (unsigned long)fail, (unsigned long)ids.count];
    }
    NSMutableString *lines = [summary mutableCopy];
    for (NSDictionary *r in results) {
        [lines appendFormat:@"\nID %@ [%@] %@", r[@"id"] ?: @"?", r[@"status"] ?: @"?", r[@"detail"] ?: @""];
    }
    XYZTrace(@"[role-v12-ties] batch %@", lines);
    [self setTiesControlsBusy:NO];
    self.statusLabel.text = summary;
    self.detailView.text = lines;
    [self updateSelectionSummary];
}

- (void)runTiesIDs:(NSArray<NSNumber *> *)ids
             index:(NSUInteger)index
              slot:(int)slot
            target:(int)target
           results:(NSMutableArray<NSDictionary *> *)results {
    NSString *authWhy = nil;
    if (![XYZAdvanced checkTiesAuthWithReason:&authWhy]) {
        NSString *banner = [NSString stringWithFormat:@"授权停止：已处理%lu/%lu，其余未处理。%@",
                            (unsigned long)index, (unsigned long)ids.count, authWhy ?: @""];
        [self finishTiesBatchWithIDs:ids results:results stopBanner:banner];
        return;
    }
    if ([XYZAdvanced tiesSaveUncertain]) {
        NSString *banner = [NSString stringWithFormat:@"保存状态不确定已停止：已处理%lu/%lu，其余未处理，请重启游戏核对存档。",
                            (unsigned long)index, (unsigned long)ids.count];
        [self finishTiesBatchWithIDs:ids results:results stopBanner:banner];
        return;
    }
    if (self.tiesCancelled) {
        NSString *banner = [NSString stringWithFormat:@"已手动停止：已处理%lu/%lu，其余未处理（已完成项不回滚）。",
                            (unsigned long)index, (unsigned long)ids.count];
        [self finishTiesBatchWithIDs:ids results:results stopBanner:banner];
        return;
    }
    if (index >= ids.count) {
        [self finishTiesBatchWithIDs:ids results:results stopBanner:nil];
        return;
    }
    NSNumber *ridN = ids[index];
    self.statusLabel.text = [NSString stringWithFormat:@"羁绊 %lu/%lu · ID %@…",
                             (unsigned long)(index + 1), (unsigned long)ids.count, ridN];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        NSDictionary *res = [XYZAdvanced applyTiesRole:ridN.intValue
                                                  slot:slot
                                                target:target
                                                direct:self.tiesUnlockMode] ?: @{@"status": @"failed", @"detail": @"nil result"};
        NSMutableDictionary *r = [res mutableCopy];
        r[@"id"] = ridN;
        [results addObject:r];
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s2 = weakSelf;
            if (!s2) return;
            [s2 runTiesIDs:ids index:(index + 1) slot:slot target:target results:results];
        });
    });
}

- (void)showTiesDiagnostics {
    XYZFeatureTextViewController *vc = [XYZFeatureTextViewController new];
    vc.textTitle = @"羁绊诊断（只读）";
    vc.text = [XYZAdvanced tiesDiagnostics];
    [self.navigationController pushViewController:vc animated:YES];
}

#pragma mark - TableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.filteredRoles.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"XYZTiesRoleSelCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cid];
        cell.backgroundColor = [UIColor clearColor];
        cell.textLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:11];
        cell.detailTextLabel.textColor = XYZUISubColor();
    }
    NSDictionary *r = self.filteredRoles[(NSUInteger)indexPath.row];
    NSString *key = XYZTiesRoleKey(r);
    BOOL checked = [self.checkedIDs containsObject:key];
    cell.textLabel.text = [NSString stringWithFormat:@"%@  (ID %@)", r[@"name"] ?: @"角色", r[@"id"] ?: @"?"];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"Lv.%@ · %@星", r[@"level"] ?: @"?", r[@"star"] ?: @"?"];
    cell.accessoryType = checked ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.tintColor = XYZUIAccentColor();
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.tiesBusy || indexPath.row < 0 || indexPath.row >= (NSInteger)self.filteredRoles.count) return;
    NSDictionary *r = self.filteredRoles[(NSUInteger)indexPath.row];
    NSString *key = XYZTiesRoleKey(r);
    if ([self.checkedIDs containsObject:key]) [self.checkedIDs removeObject:key];
    else [self.checkedIDs addObject:key];
    [self updateSelectionSummary];
    [self.roleTable reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
}

@end

#pragma mark - Archive Save & Cloud Upload (v41.0.10)

@interface XYZCloudUploadViewController ()
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *uploadButton;
@property (nonatomic, strong) UIButton *localFlushButton;
@property (nonatomic, strong) UIButton *diagButton;
@property (nonatomic, strong) UITextView *logView;
@property (nonatomic, strong) NSTimer *pollTimer;
@end

@implementation XYZCloudUploadViewController

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self stopTimer];
    if ([XYZAdvanced cloudUploadBusy]) {
        [XYZAdvanced cancelCloudUploadWithReason:@"页面销毁"];
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"保存与上传存档";
    self.edgesForExtendedLayout = UIRectEdgeNone;
    XYZGlassInstallBackdrop(self);

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appWillResignActive:)
                                                 name:UIApplicationWillResignActiveNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appDidBecomeActive:)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];

    UIScrollView *scroll = [UIScrollView new];
    scroll.alwaysBounceVertical = YES;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:14],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor constant:14],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor constant:-14],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-16],
    ]];

    // Guide card
    UIView *guideCard = XYZUIMakeCard();
    UILabel *guideTitle = XYZUIMakeLabel(@"41.0.0 存档同步说明",
                                         [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold],
                                         XYZUIInkColor());
    UILabel *guideBody = XYZUIMakeLabel(
        @"① 修改完羁绊、训练、卡牌属性、装备词条、皮肤升星或强制上阵后，点击下方「保存并上传到服务器」。\n"
        @"② 会依次执行本地存档保存 → 逐角色重算战力并保存 → 自动重打强制上阵皮肤补丁 → 本地偏好落盘 → 官方云同步上传到服务器。\n"
        @"③ 等待提示「上传成功」后，再强行关闭后台重新打开游戏即可永久生效，不会回档。",
        [UIFont systemFontOfSize:12.5], XYZUISubColor());
    guideBody.numberOfLines = 0;
    [guideCard addSubview:guideTitle];
    [guideCard addSubview:guideBody];
    [NSLayoutConstraint activateConstraints:@[
        [guideTitle.topAnchor constraintEqualToAnchor:guideCard.topAnchor constant:12],
        [guideTitle.leadingAnchor constraintEqualToAnchor:guideCard.leadingAnchor constant:12],
        [guideTitle.trailingAnchor constraintEqualToAnchor:guideCard.trailingAnchor constant:-12],
        [guideBody.topAnchor constraintEqualToAnchor:guideTitle.bottomAnchor constant:6],
        [guideBody.leadingAnchor constraintEqualToAnchor:guideCard.leadingAnchor constant:12],
        [guideBody.trailingAnchor constraintEqualToAnchor:guideCard.trailingAnchor constant:-12],
        [guideBody.bottomAnchor constraintEqualToAnchor:guideCard.bottomAnchor constant:-12],
    ]];
    [stack addArrangedSubview:guideCard];

    // Action card
    UIView *actCard = XYZUIMakeCard();
    NSUInteger fwCount = [XYZAdvanced forcedWearPendingCount];
    NSString *initStatus = fwCount > 0
        ? [NSString stringWithFormat:@"就绪：当前有 %lu 项皮肤强制上阵待保留，保存上传时将自动重打补丁并同步。", (unsigned long)fwCount]
        : @"就绪：点击下方按钮开始保存并上传。";
    self.statusLabel = XYZUIMakeLabel(initStatus,
                                      [UIFont systemFontOfSize:13 weight:UIFontWeightMedium],
                                      XYZUIInkColor());
    self.statusLabel.numberOfLines = 0;

    self.uploadButton = XYZUIMakeFilledButton(@"保存并上传到服务器");
    [self.uploadButton addTarget:self action:@selector(uploadTapped) forControlEvents:UIControlEventTouchUpInside];

    self.localFlushButton = XYZUIMakeSoftButton(@"仅本地强刷落盘（SaveData + PlayerPrefs）", XYZUIAccentColor());
    [self.localFlushButton addTarget:self action:@selector(localFlushTapped) forControlEvents:UIControlEventTouchUpInside];

    self.diagButton = XYZUIMakeSoftButton(@"存档保存诊断（只读）", XYZUIAccentColor());
    [self.diagButton addTarget:self action:@selector(diagTapped) forControlEvents:UIControlEventTouchUpInside];

    [actCard addSubview:self.statusLabel];
    [actCard addSubview:self.uploadButton];
    [actCard addSubview:self.localFlushButton];
    [actCard addSubview:self.diagButton];
    [NSLayoutConstraint activateConstraints:@[
        [self.statusLabel.topAnchor constraintEqualToAnchor:actCard.topAnchor constant:12],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:actCard.leadingAnchor constant:12],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:actCard.trailingAnchor constant:-12],
        [self.uploadButton.topAnchor constraintEqualToAnchor:self.statusLabel.bottomAnchor constant:12],
        [self.uploadButton.leadingAnchor constraintEqualToAnchor:actCard.leadingAnchor constant:12],
        [self.uploadButton.trailingAnchor constraintEqualToAnchor:actCard.trailingAnchor constant:-12],
        [self.localFlushButton.topAnchor constraintEqualToAnchor:self.uploadButton.bottomAnchor constant:8],
        [self.localFlushButton.leadingAnchor constraintEqualToAnchor:actCard.leadingAnchor constant:12],
        [self.localFlushButton.trailingAnchor constraintEqualToAnchor:actCard.trailingAnchor constant:-12],
        [self.diagButton.topAnchor constraintEqualToAnchor:self.localFlushButton.bottomAnchor constant:8],
        [self.diagButton.leadingAnchor constraintEqualToAnchor:actCard.leadingAnchor constant:12],
        [self.diagButton.trailingAnchor constraintEqualToAnchor:actCard.trailingAnchor constant:-12],
        [self.diagButton.bottomAnchor constraintEqualToAnchor:actCard.bottomAnchor constant:-12],
    ]];
    [stack addArrangedSubview:actCard];

    // Result log view
    UIView *logCard = XYZUIMakeCard();
    UILabel *logTitle = XYZUIMakeLabel(@"执行记录", [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold], XYZUIInkColor());
    self.logView = [UITextView new];
    self.logView.editable = NO;
    self.logView.font = [UIFont monospacedSystemFontOfSize:11.5 weight:UIFontWeightRegular];
    self.logView.textColor = XYZUIInkColor();
    self.logView.backgroundColor = XYZUIBackground();
    self.logView.layer.cornerRadius = 8;
    self.logView.textContainerInset = UIEdgeInsetsMake(8, 8, 8, 8);
    self.logView.text = @"等待操作…";
    self.logView.translatesAutoresizingMaskIntoConstraints = NO;
    [logCard addSubview:logTitle];
    [logCard addSubview:self.logView];
    [NSLayoutConstraint activateConstraints:@[
        [logTitle.topAnchor constraintEqualToAnchor:logCard.topAnchor constant:10],
        [logTitle.leadingAnchor constraintEqualToAnchor:logCard.leadingAnchor constant:12],
        [logTitle.trailingAnchor constraintEqualToAnchor:logCard.trailingAnchor constant:-12],
        [self.logView.topAnchor constraintEqualToAnchor:logTitle.bottomAnchor constant:6],
        [self.logView.leadingAnchor constraintEqualToAnchor:logCard.leadingAnchor constant:12],
        [self.logView.trailingAnchor constraintEqualToAnchor:logCard.trailingAnchor constant:-12],
        [self.logView.heightAnchor constraintEqualToConstant:150],
        [self.logView.bottomAnchor constraintEqualToAnchor:logCard.bottomAnchor constant:-12],
    ]];
    [stack addArrangedSubview:logCard];

    [self syncButtonsAllowTimer:YES];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    BOOL dismissed = self.isMovingFromParentViewController ||
                     self.isBeingDismissed ||
                     self.navigationController.isBeingDismissed;
    if (dismissed) {
        [self stopTimer];
        if ([XYZAdvanced cloudUploadBusy]) {
            NSString *msg = [XYZAdvanced cancelCloudUploadWithReason:@"离开页面"];
            [self appendLog:msg];
        }
    }
}

- (void)appWillResignActive:(NSNotification *)note {
    (void)note;
    [self stopTimer];
    if ([XYZAdvanced cloudUploadBusy]) {
        NSString *msg = [XYZAdvanced cancelCloudUploadWithReason:@"退到后台"];
        self.statusLabel.text = msg;
        [self appendLog:msg];
    }
    [self syncButtonsAllowTimer:NO];
}

- (void)appDidBecomeActive:(NSNotification *)note {
    (void)note;
    [self syncButtonsAllowTimer:YES];
}

- (void)stopTimer {
    if (self.pollTimer) {
        [self.pollTimer invalidate];
        self.pollTimer = nil;
    }
}

- (void)startTimer {
    [self stopTimer];
    __weak typeof(self) weakSelf = self;
    self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:0.5
                                                     repeats:YES
                                                       block:^(__unused NSTimer *t) {
        [weakSelf pollTick];
    }];
}

- (void)appendLog:(NSString *)line {
    if (line.length == 0) return;
    NSString *cur = self.logView.text ?: @"";
    if ([cur isEqualToString:@"等待操作…"] || cur.length == 0) {
        self.logView.text = line;
    } else {
        self.logView.text = [cur stringByAppendingFormat:@"\n%@", line];
    }
    NSRange end = NSMakeRange(self.logView.text.length, 0);
    [self.logView scrollRangeToVisible:end];
}

- (void)syncButtonsAllowTimer:(BOOL)allowTimer {
    NSTimeInterval rem = 0;
    BOOL cooling = [XYZAdvanced cloudUploadCoolingDown:&rem];
    BOOL busy = [XYZAdvanced cloudUploadBusy];
    self.uploadButton.enabled = !busy;
    self.uploadButton.alpha = busy ? 0.5 : 1.0;
    self.localFlushButton.enabled = !busy;
    self.localFlushButton.alpha = busy ? 0.5 : 1.0;
    if (cooling) {
        [self.uploadButton setTitle:[NSString stringWithFormat:@"冷却中（%.0f 秒后可重试）", ceil(rem)]
                           forState:UIControlStateNormal];
        if (allowTimer && !self.pollTimer) [self startTimer];
    } else if (busy) {
        [self.uploadButton setTitle:@"上传中，请稍候…" forState:UIControlStateNormal];
    } else {
        [self.uploadButton setTitle:@"保存并上传到服务器" forState:UIControlStateNormal];
    }
}

- (void)uploadTapped {
    NSDictionary *res = [XYZAdvanced startCloudUpload];
    NSString *st = res[@"status"] ?: @"error";
    NSString *msg = res[@"message"] ?: @"未知状态";
    self.statusLabel.text = msg;
    [self appendLog:[NSString stringWithFormat:@"[%@] %@", st, msg]];
    if ([st isEqualToString:@"started"] || [st isEqualToString:@"cooldown"]) {
        [self startTimer];
    }
    [self syncButtonsAllowTimer:YES];
}

- (void)pollTick {
    NSTimeInterval rem = 0;
    BOOL cooling = [XYZAdvanced cloudUploadCoolingDown:&rem];
    if (cooling) {
        self.statusLabel.text = [NSString stringWithFormat:@"上一轮上传结果未知，冷却中（剩余 %.0f 秒）…", ceil(rem)];
        [self syncButtonsAllowTimer:YES];
        return;
    }
    if (![XYZAdvanced cloudUploadBusy]) {
        [self stopTimer];
        [self syncButtonsAllowTimer:YES];
        return;
    }
    NSDictionary *res = [XYZAdvanced pollCloudUpload];
    NSString *st = res[@"status"] ?: @"error";
    NSString *msg = res[@"message"] ?: @"";
    self.statusLabel.text = msg;
    if ([st isEqualToString:@"pending"]) {
        [self syncButtonsAllowTimer:YES];
        return;
    }
    [self stopTimer];
    [self appendLog:[NSString stringWithFormat:@"[%@] %@", st, msg]];
    [self syncButtonsAllowTimer:YES];
    if ([st isEqualToString:@"ok"]) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"上传成功"
                                                                    message:msg
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    }
}

- (void)localFlushTapped {
    NSDictionary *res = [XYZAdvanced flushLocalArchiveOnly];
    BOOL ok = [res[@"ok"] boolValue];
    NSString *msg = res[@"message"] ?: (ok ? @"本地强刷完成" : @"本地强刷失败");
    self.statusLabel.text = msg;
    [self appendLog:[NSString stringWithFormat:@"[local-%@] %@", ok ? @"ok" : @"fail", msg]];
    [self syncButtonsAllowTimer:YES];
}

- (void)diagTapped {
    XYZFeatureTextViewController *vc = [XYZFeatureTextViewController new];
    vc.textTitle = @"存档保存诊断（只读）";
    vc.text = [XYZAdvanced cloudUploadDiagnostics];
    [self.navigationController pushViewController:vc animated:YES];
}

@end

#pragma mark - Zecter (变身器) UI (v41.0.14)

static NSString *XYZZecterFormatVal(float v) {
    if (fabsf(v - roundf(v)) < 0.005f) return [NSString stringWithFormat:@"%.0f", roundf(v)];
    return [NSString stringWithFormat:@"%.2f", v];
}

@interface XYZZecterCardCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIImageView *checkIcon;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UIImageView *chevron;
- (void)configureWithZecter:(NSDictionary *)z batch:(BOOL)batch selected:(BOOL)selected;
@end

@implementation XYZZecterCardCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if ((self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;

        _card = XYZUIMakeCard();
        _checkIcon = XYZUIMakeIcon(@"sparkles", XYZUIAccentColor(), 18);
        _titleLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold], XYZUIInkColor());
        _titleLabel.numberOfLines = 1;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;

        _badgeLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold], XYZUIAccentColor());
        _badgeLabel.numberOfLines = 1;
        [_badgeLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [_badgeLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        _subLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:11], XYZUISubColor());
        _subLabel.numberOfLines = 2;
        _subLabel.lineBreakMode = NSLineBreakByTruncatingTail;

        _chevron = XYZUIMakeIcon(@"chevron.right", [UIColor tertiaryLabelColor], 11);

        [self.contentView addSubview:_card];
        [_card addSubview:_checkIcon];
        [_card addSubview:_titleLabel];
        [_card addSubview:_badgeLabel];
        [_card addSubview:_subLabel];
        [_card addSubview:_chevron];

        [NSLayoutConstraint activateConstraints:@[
            [_card.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4],
            [_card.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-4],
            [_card.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:12],
            [_card.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-12],

            [_checkIcon.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor constant:12],
            [_checkIcon.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor],
            [_checkIcon.widthAnchor constraintEqualToConstant:22],
            [_checkIcon.heightAnchor constraintEqualToConstant:22],

            [_titleLabel.topAnchor constraintEqualToAnchor:_card.topAnchor constant:9],
            [_titleLabel.leadingAnchor constraintEqualToAnchor:_checkIcon.trailingAnchor constant:10],
            [_titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_badgeLabel.leadingAnchor constant:-6],

            [_badgeLabel.centerYAnchor constraintEqualToAnchor:_titleLabel.centerYAnchor],
            [_badgeLabel.trailingAnchor constraintEqualToAnchor:_chevron.leadingAnchor constant:-8],

            [_subLabel.topAnchor constraintEqualToAnchor:_titleLabel.bottomAnchor constant:3],
            [_subLabel.leadingAnchor constraintEqualToAnchor:_titleLabel.leadingAnchor],
            [_subLabel.trailingAnchor constraintEqualToAnchor:_chevron.leadingAnchor constant:-8],
            [_subLabel.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:-9],

            [_chevron.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor constant:-12],
            [_chevron.centerYAnchor constraintEqualToAnchor:_card.centerYAnchor],
            [_chevron.widthAnchor constraintEqualToConstant:12],
            [_chevron.heightAnchor constraintEqualToConstant:12],
        ]];
    }
    return self;
}

- (void)configureWithZecter:(NSDictionary *)z batch:(BOOL)batch selected:(BOOL)selected {
    int qual = [z[@"quality"] intValue];
    BOOL isSpec = [z[@"isSpecial"] boolValue];
    BOOL canUp = [z[@"canPromote6"] boolValue];
    self.titleLabel.text = z[@"name"] ?: @"变身器";
    self.badgeLabel.text = [NSString stringWithFormat:@"%d星 · %@", qual, isSpec ? @"专属" : @"普通"];
    self.badgeLabel.textColor = (qual >= 6) ? [UIColor systemOrangeColor] : XYZUIAccentColor();

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSDictionary *act = z[@"activeSkill"];
    if (qual >= 6 && [act isKindOfClass:[NSDictionary class]] && [act[@"name"] length] > 0) {
        [parts addObject:[NSString stringWithFormat:@"主动:%@", act[@"name"]]];
    }
    NSArray<NSDictionary *> *slots = z[@"slots"];
    NSMutableArray<NSString *> *slotBriefs = [NSMutableArray array];
    for (NSDictionary *s in slots) {
        int ds = [s[@"displaySlot"] intValue];
        if (ds >= 2 && ds <= 5) {
            NSString *sn = s[@"name"] ?: @"属性";
            if (sn.length > 2) sn = [sn substringToIndex:2];
            [slotBriefs addObject:[NSString stringWithFormat:@"%d:%@+%@", ds, sn, XYZZecterFormatVal([s[@"value"] floatValue])]];
        }
    }
    if (slotBriefs.count > 0) {
        [parts addObject:[slotBriefs componentsJoinedByString:@" "]];
    } else {
        [parts addObject:@"暂无 2-5 号属性槽位"];
    }
    self.subLabel.text = [parts componentsJoinedByString:@" | "];

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
    BOOL selectable = ([z[@"uniqueId"] longLongValue] > 0);
    if (batch) {
        self.chevron.hidden = YES;
        if (!selectable) {
            self.checkIcon.image = [UIImage systemImageNamed:@"minus.circle" withConfiguration:cfg];
            self.checkIcon.tintColor = [UIColor tertiaryLabelColor];
            self.card.alpha = 0.6f;
        } else {
            self.checkIcon.image = [UIImage systemImageNamed:(selected ? @"checkmark.circle.fill" : @"circle") withConfiguration:cfg];
            self.checkIcon.tintColor = selected ? XYZUIAccentColor() : XYZUISubColor();
            self.card.alpha = 1.0f;
        }
    } else {
        self.chevron.hidden = NO;
        self.checkIcon.image = [UIImage systemImageNamed:(qual >= 6 ? @"sparkles" : @"sparkle") withConfiguration:cfg];
        self.checkIcon.tintColor = (qual >= 6) ? [UIColor systemOrangeColor] : XYZUIAccentColor();
        self.card.alpha = 1.0f;
    }
}

@end

@interface XYZZecterSlotPickerViewController : UITableViewController
@property (nonatomic, assign) int displaySlot;
@property (nonatomic, assign) int currentAttrID;
@property (nonatomic, assign) float currentValue;
@property (nonatomic, assign) BOOL isSpecial;
@property (nonatomic, copy) NSArray<NSDictionary *> *options;
@property (nonatomic, copy) void (^onPick)(int attrID, float value);
@end

@implementation XYZZecterSlotPickerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [NSString stringWithFormat:@"修改 %d 号槽位属性", self.displaySlot];
    XYZGlassInstallBackdrop(self);
    self.tableView.tableFooterView = [UIView new];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.options.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"zopt"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"zopt"];
    NSDictionary *opt = self.options[(NSUInteger)indexPath.row];
    int aid = [opt[@"id"] intValue];
    float minV = [opt[@"min"] floatValue];
    float maxV = [opt[@"max"] floatValue];
    cell.textLabel.text = [NSString stringWithFormat:@"%@  (ID %d)", opt[@"name"] ?: @"属性", aid];
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"官方区间：%@ ~ %@（%@池）",
                                 XYZZecterFormatVal(minV), XYZZecterFormatVal(maxV), self.isSpecial ? @"专属" : @"普通"];
    cell.detailTextLabel.textColor = XYZUISubColor();
    cell.accessoryType = (aid == self.currentAttrID) ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *opt = self.options[(NSUInteger)indexPath.row];
    int aid = [opt[@"id"] intValue];
    float minV = [opt[@"min"] floatValue];
    float maxV = [opt[@"max"] floatValue];
    NSString *name = opt[@"name"] ?: @"属性";
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:[NSString stringWithFormat:@"%d 号槽位 → %@", self.displaySlot, name]
                         message:[NSString stringWithFormat:@"官方区间 %@ ~ %@，默认已填满值；可自定义正数。",
                                  XYZZecterFormatVal(minV), XYZZecterFormatVal(maxV)]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = [NSString stringWithFormat:@"数值（满值 %@）", XYZZecterFormatVal(maxV)];
        tf.keyboardType = UIKeyboardTypeDecimalPad;
        tf.text = XYZZecterFormatVal(maxV);
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确认修改" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *txt = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSScanner *sc = [NSScanner scannerWithString:txt ?: @""];
        float val = 0;
        if (!txt.length || ![sc scanFloat:&val] || !sc.isAtEnd || !isfinite(val) || val < 0.0f || val > 10000000.0f) {
            UIAlertController *bad = [UIAlertController alertControllerWithTitle:@"数值无效"
                                                                         message:@"请输入 0 ~ 10000000 的有效数字。"
                                                                  preferredStyle:UIAlertControllerStyleAlert];
            [bad addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
            [weakSelf presentViewController:bad animated:YES completion:nil];
            return;
        }
        if (weakSelf.onPick) weakSelf.onPick(aid, val);
        [weakSelf.navigationController popViewControllerAnimated:YES];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end

@interface XYZZecterBatchSlotViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSArray<NSDictionary *> *editableSlots;
@property (nonatomic, copy) NSArray<NSDictionary *> *options;
@property (nonatomic, assign) BOOL isSpecial;
@property (nonatomic, assign) BOOL batchMultiMode;
@property (nonatomic, copy) void (^onApply)(NSArray<NSNumber *> *slots, int attrID, float value);
@property (nonatomic, strong) NSMutableSet<NSNumber *> *selectedSlots;
@property (nonatomic, assign) NSInteger selectedOptionIndex;
@property (nonatomic, strong) UITextField *valueField;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIButton *applyBtn;
@end

@implementation XYZZecterBatchSlotViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"批量修改 2-5 号槽位";
    self.edgesForExtendedLayout = UIRectEdgeNone;
    XYZGlassInstallBackdrop(self);
    self.selectedSlots = [NSMutableSet set];
    for (NSDictionary *s in self.editableSlots) {
        [self.selectedSlots addObject:s[@"displaySlot"]];
    }
    self.selectedOptionIndex = 0;

    UIView *topCard = XYZUIMakeCard();
    UILabel *hint = XYZUIMakeLabel(@"勾选目标槽位并选择要写入的属性与数值（允许相同属性写入多个槽位）。",
                                   [UIFont systemFontOfSize:12], XYZUISubColor());
    self.valueField = [UITextField new];
    self.valueField.borderStyle = UITextBorderStyleRoundedRect;
    self.valueField.keyboardType = UIKeyboardTypeDecimalPad;
    self.valueField.font = [UIFont systemFontOfSize:14];
    float defMax = self.options.count ? [self.options[0][@"max"] floatValue] : (self.isSpecial ? 30.0f : 25.0f);
    self.valueField.text = XYZZecterFormatVal(defMax);
    self.valueField.placeholder = @"属性数值";
    self.valueField.translatesAutoresizingMaskIntoConstraints = NO;
    [self.valueField.heightAnchor constraintEqualToConstant:36].active = YES;

    UIButton *allBtn = XYZUIMakeSmallSoftButton(@"全选槽位", XYZUIAccentColor());
    [allBtn addTarget:self action:@selector(toggleAllSlots) forControlEvents:UIControlEventTouchUpInside];
    UIButton *maxBtn = XYZUIMakeSmallSoftButton(@"填入满值", XYZUIAccentColor());
    [maxBtn addTarget:self action:@selector(fillMaxTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *valRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.valueField, maxBtn, allBtn]];
    valRow.axis = UILayoutConstraintAxisHorizontal;
    valRow.spacing = 6;
    valRow.alignment = UIStackViewAlignmentCenter;

    self.applyBtn = XYZUIMakeFilledButton(@"确认批量写入");
    [self.applyBtn addTarget:self action:@selector(applyTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *topStack = [[UIStackView alloc] initWithArrangedSubviews:@[hint, valRow, self.applyBtn]];
    topStack.axis = UILayoutConstraintAxisVertical;
    topStack.spacing = 8;
    topStack.translatesAutoresizingMaskIntoConstraints = NO;
    [topCard addSubview:topStack];
    [NSLayoutConstraint activateConstraints:@[
        [topStack.topAnchor constraintEqualToAnchor:topCard.topAnchor constant:10],
        [topStack.leadingAnchor constraintEqualToAnchor:topCard.leadingAnchor constant:12],
        [topStack.trailingAnchor constraintEqualToAnchor:topCard.trailingAnchor constant:-12],
        [topStack.bottomAnchor constraintEqualToAnchor:topCard.bottomAnchor constant:-10],
    ]];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;

    [self.view addSubview:topCard];
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [topCard.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:10],
        [topCard.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [topCard.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [self.tableView.topAnchor constraintEqualToAnchor:topCard.bottomAnchor constant:6],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
    [self syncButtonTitle];
}

- (void)syncButtonTitle {
    NSString *optName = (self.selectedOptionIndex >= 0 && self.selectedOptionIndex < (NSInteger)self.options.count)
        ? (self.options[(NSUInteger)self.selectedOptionIndex][@"name"] ?: @"属性") : @"属性";
    [self.applyBtn setTitle:[NSString stringWithFormat:@"写入 %lu 个槽位 → %@",
                             (unsigned long)self.selectedSlots.count, optName]
                   forState:UIControlStateNormal];
    self.applyBtn.enabled = (self.selectedSlots.count > 0 && self.options.count > 0);
    self.applyBtn.alpha = self.applyBtn.enabled ? 1.0f : 0.45f;
}

- (void)toggleAllSlots {
    if (self.selectedSlots.count == self.editableSlots.count) {
        [self.selectedSlots removeAllObjects];
    } else {
        for (NSDictionary *s in self.editableSlots) [self.selectedSlots addObject:s[@"displaySlot"]];
    }
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
    [self syncButtonTitle];
}

- (void)fillMaxTapped {
    if (self.selectedOptionIndex >= 0 && self.selectedOptionIndex < (NSInteger)self.options.count) {
        float m = [self.options[(NSUInteger)self.selectedOptionIndex][@"max"] floatValue];
        self.valueField.text = XYZZecterFormatVal(m);
    }
}

- (void)applyTapped {
    [self.view endEditing:YES];
    if (self.selectedSlots.count == 0 || self.selectedOptionIndex < 0 || self.selectedOptionIndex >= (NSInteger)self.options.count) return;
    NSString *txt = [self.valueField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSScanner *sc = [NSScanner scannerWithString:txt ?: @""];
    float val = 0;
    if (!txt.length || ![sc scanFloat:&val] || !sc.isAtEnd || !isfinite(val) || val < 0.0f || val > 10000000.0f) {
        UIAlertController *bad = [UIAlertController alertControllerWithTitle:@"数值无效"
                                                                     message:@"请输入 0 ~ 10000000 的有效数字。"
                                                              preferredStyle:UIAlertControllerStyleAlert];
        [bad addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:bad animated:YES completion:nil];
        return;
    }
    int aid = [self.options[(NSUInteger)self.selectedOptionIndex][@"id"] intValue];
    NSArray<NSNumber *> *sorted = [[self.selectedSlots allObjects] sortedArrayUsingSelector:@selector(compare:)];
    void (^cb)(NSArray<NSNumber *> *, int, float) = [self.onApply copy];
    XYZPopAndRun(self, ^{ if (cb) cb(sorted, aid, val); });
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"1. 勾选要修改的槽位" : @"2. 选择目标属性";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? (NSInteger)self.editableSlots.count : (NSInteger)self.options.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"zbcell"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"zbcell"];
    if (indexPath.section == 0) {
        NSDictionary *s = self.editableSlots[(NSUInteger)indexPath.row];
        NSNumber *ds = s[@"displaySlot"];
        cell.textLabel.text = self.batchMultiMode
            ? [NSString stringWithFormat:@"%d 号槽位（批量统一改写）", ds.intValue]
            : [NSString stringWithFormat:@"%d 号槽位：%@ +%@",
               ds.intValue, s[@"name"] ?: @"属性", XYZZecterFormatVal([s[@"value"] floatValue])];
        cell.detailTextLabel.text = nil;
        cell.accessoryType = [self.selectedSlots containsObject:ds] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    } else {
        NSDictionary *opt = self.options[(NSUInteger)indexPath.row];
        cell.textLabel.text = [NSString stringWithFormat:@"%@  (ID %@)", opt[@"name"] ?: @"属性", opt[@"id"]];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"官方区间：%@ ~ %@",
                                     XYZZecterFormatVal([opt[@"min"] floatValue]), XYZZecterFormatVal([opt[@"max"] floatValue])];
        cell.detailTextLabel.textColor = XYZUISubColor();
        cell.accessoryType = (indexPath.row == self.selectedOptionIndex) ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        NSNumber *ds = self.editableSlots[(NSUInteger)indexPath.row][@"displaySlot"];
        if ([self.selectedSlots containsObject:ds]) [self.selectedSlots removeObject:ds];
        else [self.selectedSlots addObject:ds];
        [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
    } else {
        self.selectedOptionIndex = indexPath.row;
        float m = [self.options[(NSUInteger)indexPath.row][@"max"] floatValue];
        self.valueField.text = XYZZecterFormatVal(m);
        [tableView reloadSections:[NSIndexSet indexSetWithIndex:1] withRowAnimation:UITableViewRowAnimationNone];
    }
    [self syncButtonTitle];
}

@end

@interface XYZZecterActiveSkillPickerViewController : UITableViewController
@property (nonatomic, assign) int currentSkillID;
@property (nonatomic, copy) NSArray<NSDictionary *> *skills;
@property (nonatomic, copy) void (^onPick)(int skillID, NSString *skillName);
@end

@implementation XYZZecterActiveSkillPickerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"选择主动技能（6 星）";
    XYZGlassInstallBackdrop(self);
    self.tableView.tableFooterView = [UIView new];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.skills.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"zsk"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"zsk"];
    NSDictionary *sk = self.skills[(NSUInteger)indexPath.row];
    int sid = [sk[@"id"] intValue];
    cell.textLabel.text = [NSString stringWithFormat:@"%@  (#%d)", sk[@"name"] ?: @"技能", sid];
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    cell.detailTextLabel.text = sk[@"describe"] ?: @"";
    cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.textColor = XYZUISubColor();
    cell.accessoryType = (sid == self.currentSkillID) ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *sk = self.skills[(NSUInteger)indexPath.row];
    int sid = [sk[@"id"] intValue];
    NSString *name = sk[@"name"] ?: [NSString stringWithFormat:@"#%d", sid];
    void (^cb)(int, NSString *) = [self.onPick copy];
    XYZPopAndRun(self, ^{ if (cb) cb(sid, name); });
}

@end

@interface XYZZecterEditViewController : UITableViewController
@property (nonatomic, assign) int64_t uniqueID;
@property (nonatomic, strong) NSDictionary *zecter;
@property (nonatomic, copy) void (^onChanged)(void);
@end

@implementation XYZZecterEditViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    XYZGlassInstallBackdrop(self);
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"保存存档" style:UIBarButtonItemStyleDone
                                        target:self action:@selector(openCloudUpload)];
    [self reloadFromGame];
}

- (void)openCloudUpload {
    XYZCloudUploadViewController *vc = [XYZCloudUploadViewController new];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)reloadFromGame {
    NSArray<NSDictionary *> *all = [XYZAdvanced loadZecters];
    NSDictionary *found = nil;
    for (NSDictionary *z in all) {
        if ([z[@"uniqueId"] longLongValue] == self.uniqueID) { found = z; break; }
    }
    if (found) self.zecter = found;
    self.title = self.zecter[@"name"] ?: @"变身器编辑";
    [self.tableView reloadData];
}

- (void)showAlert:(NSString *)title message:(NSString *)msg {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (NSArray<NSDictionary *> *)editableSlots {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *s in self.zecter[@"slots"]) {
        if ([s[@"editable"] boolValue]) [out addObject:s];
    }
    return out;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 3; // 0: 概览/一键6星, 1: 属性槽位 (1主 + 2-5可改 + 批量), 2: 主动技能 & 被动技能
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return @"变身器信息";
        case 1: return @"属性槽位（2-5 号槽位可点按修改或批量写入）";
        case 2: return @"变身器技能";
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 2) {
        return @"修改已自动保存并回读核验；全部改完后请点右上角【保存存档】同步到服务器，再杀后台重开。";
    }
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!self.zecter) return 0;
    if (section == 0) {
        return [self.zecter[@"canPromote6"] boolValue] ? 2 : 1;
    }
    if (section == 1) {
        NSArray *slots = self.zecter[@"slots"];
        BOOL hasBatch = ([self editableSlots].count >= 2);
        return (NSInteger)slots.count + (hasBatch ? 1 : 0);
    }
    return 2; // row 0: 主动技能, row 1: 被动技能(只读)
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"zecedit"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"zecedit"];
    cell.textLabel.textColor = XYZUIInkColor();
    cell.detailTextLabel.textColor = XYZUISubColor();
    cell.detailTextLabel.numberOfLines = 0;
    cell.accessoryType = UITableViewCellAccessoryNone;

    int qual = [self.zecter[@"quality"] intValue];
    BOOL isSpec = [self.zecter[@"isSpecial"] boolValue];

    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            cell.textLabel.text = [NSString stringWithFormat:@"%@  ·  %d 星（%@）",
                                   self.zecter[@"name"] ?: @"变身器", qual, isSpec ? @"专属" : @"普通"];
            cell.detailTextLabel.text = [NSString stringWithFormat:@"模板 ID %@ · UID %@ · 词条数 %@",
                                         self.zecter[@"id"], self.zecter[@"uniqueId"], self.zecter[@"attrCount"]];
        } else {
            cell.textLabel.text = @"一键升至 6 星（解锁 5 号槽位与主动技能）";
            cell.textLabel.textColor = XYZUIAccentColor();
            cell.detailTextLabel.text = [NSString stringWithFormat:@"按游戏突破规则升级为模板 #%@ 并自动回读核验", self.zecter[@"upId"]];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
        return cell;
    }

    if (indexPath.section == 1) {
        NSArray<NSDictionary *> *slots = self.zecter[@"slots"];
        BOOL hasBatch = ([self editableSlots].count >= 2);
        if (hasBatch && indexPath.row == 0) {
            cell.textLabel.text = @"批量修改多个槽位（2-5 号自由勾选）";
            cell.textLabel.textColor = XYZUIAccentColor();
            cell.detailTextLabel.text = @"可将同一属性一次性写入多个槽位";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return cell;
        }
        NSUInteger sIdx = (NSUInteger)(indexPath.row - (hasBatch ? 1 : 0));
        NSDictionary *s = slots[sIdx];
        int ds = [s[@"displaySlot"] intValue];
        BOOL editable = [s[@"editable"] boolValue];
        cell.textLabel.text = [NSString stringWithFormat:@"%d 号槽位：%@ +%@",
                               ds, s[@"name"] ?: @"属性", XYZZecterFormatVal([s[@"value"] floatValue])];
        if (editable) {
            cell.detailTextLabel.text = [NSString stringWithFormat:@"官方区间 %@ ~ %@ · 点按修改",
                                         XYZZecterFormatVal([s[@"min"] floatValue]), XYZZecterFormatVal([s[@"max"] floatValue])];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            cell.detailTextLabel.text = @"主属性（重启由模板重算，保持锁定）";
        }
        return cell;
    }

    // section 2: 技能
    if (indexPath.row == 0) {
        NSDictionary *act = self.zecter[@"activeSkill"];
        if (qual >= 6) {
            NSString *an = [act[@"name"] length] ? act[@"name"] : @"未设置";
            cell.textLabel.text = [NSString stringWithFormat:@"主动技能：%@", an];
            cell.textLabel.textColor = XYZUIAccentColor();
            NSString *ad = [act[@"describe"] length] ? act[@"describe"] : @"点按从 15 个主动技能中切换";
            cell.detailTextLabel.text = ad;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            cell.textLabel.text = @"主动技能（需 6 星解锁）";
            cell.textLabel.textColor = XYZUISubColor();
            cell.detailTextLabel.text = @"请先点击上方【一键升至 6 星】";
        }
    } else {
        NSDictionary *pas = self.zecter[@"passiveSkill"];
        NSString *pn = [pas[@"name"] length] ? pas[@"name"] : @"未解锁（3 星解锁）";
        cell.textLabel.text = [NSString stringWithFormat:@"被动技能：%@", pn];
        cell.detailTextLabel.text = [pas[@"describe"] length] ? pas[@"describe"] : @"3 星解锁，6 星自动强化（只读）";
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (!self.zecter) return;

    if (indexPath.section == 0 && indexPath.row == 1) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"一键升至 6 星"
                                                                    message:[NSString stringWithFormat:@"将「%@」突破至 6 星？\n会保留现有属性槽位、自动强化被动技能并解锁 5 号槽位与主动技能。",
                                                                             self.zecter[@"name"] ?: @"变身器"]
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        __weak typeof(self) weakSelf = self;
        [ac addAction:[UIAlertAction actionWithTitle:@"确认 6 星" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            NSError *err = nil;
            NSDictionary *res = [XYZAdvanced batchPromoteZectersTo6Star:@[@(weakSelf.uniqueID)] error:&err];
            if ([res[@"ok"] boolValue]) {
                [weakSelf reloadFromGame];
                if (weakSelf.onChanged) weakSelf.onChanged();
                [weakSelf showAlert:@"已升至 6 星" message:res[@"message"] ?: @"已完成 6 星突破"];
            } else {
                [weakSelf showAlert:@"升星失败" message:err.localizedDescription ?: @"未知错误"];
            }
        }]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }

    if (indexPath.section == 1) {
        int ztype = [self.zecter[@"type"] intValue];
        BOOL isSpec = (ztype > 0);
        NSArray<NSDictionary *> *opts = [XYZAdvanced zecterAttributeOptionsForType:ztype];
        if (opts.count == 0) {
            [self showAlert:@"无法读取属性表" message:@"未获取到变身器属性配置，请确认游戏已进入主界面且授权有效。"];
            return;
        }
        NSArray<NSDictionary *> *slots = self.zecter[@"slots"];
        NSArray<NSDictionary *> *edSlots = [self editableSlots];
        BOOL hasBatch = (edSlots.count >= 2);
        __weak typeof(self) weakSelf = self;
        if (hasBatch && indexPath.row == 0) {
            XYZZecterBatchSlotViewController *bvc = [XYZZecterBatchSlotViewController new];
            bvc.editableSlots = edSlots;
            bvc.options = opts;
            bvc.isSpecial = isSpec;
            bvc.onApply = ^(NSArray<NSNumber *> *pickedSlots, int attrID, float value) {
                NSMutableDictionary *edits = [NSMutableDictionary dictionary];
                for (NSNumber *sn in pickedSlots) {
                    edits[sn] = @{ @"attrId": @(attrID), @"value": @(value) };
                }
                NSError *err = nil;
                BOOL ok = [XYZAdvanced applyZecterSlotsForUniqueID:weakSelf.uniqueID slotEdits:edits error:&err];
                if (ok) {
                    [weakSelf reloadFromGame];
                    if (weakSelf.onChanged) weakSelf.onChanged();
                    [weakSelf showAlert:@"批量修改成功"
                                message:[NSString stringWithFormat:@"已更新 %lu 个槽位并完成独立回读核验；退出前请点右上角【保存存档】。",
                                         (unsigned long)pickedSlots.count]];
                } else {
                    [weakSelf showAlert:@"修改失败" message:err.localizedDescription ?: @"未知错误"];
                }
            };
            [self.navigationController pushViewController:bvc animated:YES];
            return;
        }
        NSUInteger sIdx = (NSUInteger)(indexPath.row - (hasBatch ? 1 : 0));
        NSDictionary *s = slots[sIdx];
        if (![s[@"editable"] boolValue]) return;
        int dispSlot = [s[@"displaySlot"] intValue];
        XYZZecterSlotPickerViewController *pvc = [XYZZecterSlotPickerViewController new];
        pvc.displaySlot = dispSlot;
        pvc.currentAttrID = [s[@"attrId"] intValue];
        pvc.currentValue = [s[@"value"] floatValue];
        pvc.isSpecial = isSpec;
        pvc.options = opts;
        pvc.onPick = ^(int attrID, float value) {
            NSError *err = nil;
            BOOL ok = [XYZAdvanced applyZecterSlotsForUniqueID:weakSelf.uniqueID
                                                     slotEdits:@{ @(dispSlot): @{ @"attrId": @(attrID), @"value": @(value) } }
                                                         error:&err];
            if (ok) {
                [weakSelf reloadFromGame];
                if (weakSelf.onChanged) weakSelf.onChanged();
            } else {
                [weakSelf showAlert:@"修改失败" message:err.localizedDescription ?: @"未知错误"];
            }
        };
        [self.navigationController pushViewController:pvc animated:YES];
        return;
    }

    if (indexPath.section == 2 && indexPath.row == 0) {
        if ([self.zecter[@"quality"] intValue] < 6) {
            [self showAlert:@"尚未解锁主动技能" message:@"仅 6 星变身器支持修改主动技能，请先一键升至 6 星。"];
            return;
        }
        NSArray<NSDictionary *> *skills = [XYZAdvanced zecterActiveSkillOptions];
        if (skills.count == 0) {
            [self showAlert:@"无法读取技能表" message:@"未获取到主动技能列表，请确认已进入游戏主界面。"];
            return;
        }
        NSDictionary *act = self.zecter[@"activeSkill"];
        XYZZecterActiveSkillPickerViewController *svc = [XYZZecterActiveSkillPickerViewController new];
        svc.currentSkillID = [act[@"id"] intValue];
        svc.skills = skills;
        __weak typeof(self) weakSelf = self;
        svc.onPick = ^(int skillID, NSString *skillName) {
            NSError *err = nil;
            BOOL ok = [XYZAdvanced setZecterActiveSkillForUniqueID:weakSelf.uniqueID skillID:skillID error:&err];
            if (ok) {
                [weakSelf reloadFromGame];
                if (weakSelf.onChanged) weakSelf.onChanged();
                [weakSelf showAlert:@"主动技能已更改"
                            message:[NSString stringWithFormat:@"已切换为「%@」并完成独立回读核验；退出前请点右上角【保存存档】。", skillName]];
            } else {
                [weakSelf showAlert:@"更改失败" message:err.localizedDescription ?: @"未知错误"];
            }
        };
        [self.navigationController pushViewController:svc animated:YES];
    }
}

@end

@interface XYZZecterListViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSArray<NSDictionary *> *allZecters;
@property (nonatomic, copy) NSArray<NSDictionary *> *filteredZecters;
@property (nonatomic, copy) NSString *searchText;
@property (nonatomic, assign) BOOL batchMode;
@property (nonatomic, assign) BOOL batchRunning;
@property (nonatomic, assign) BOOL batchCancelled;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *selectedUIDs;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) UIButton *batchToggleBtn;
@property (nonatomic, strong) UIButton *selectAllBtn;
@property (nonatomic, strong) UIButton *refreshBtn;
@property (nonatomic, strong) UIStackView *batchActionRow;
@property (nonatomic, strong) UIButton *promoteBtn;
@property (nonatomic, strong) UIButton *batchSlotBtn;
@property (nonatomic, strong) UIButton *batchSkillBtn;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) UITableView *tableView;
@end

@implementation XYZZecterListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"背包变身器";
    self.edgesForExtendedLayout = UIRectEdgeNone;
    XYZGlassInstallBackdrop(self);
    self.allZecters = @[];
    self.filteredZecters = @[];
    self.searchText = @"";
    self.selectedUIDs = [NSMutableSet set];

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"保存存档" style:UIBarButtonItemStyleDone
                                        target:self action:@selector(openCloudUpload)];

    UIView *toolbar = XYZUIMakeCard();
    self.batchToggleBtn = XYZUIMakeSoftButton(@"批量操作", XYZUIAccentColor());
    [self.batchToggleBtn addTarget:self action:@selector(toggleBatchMode) forControlEvents:UIControlEventTouchUpInside];

    self.selectAllBtn = XYZUIMakeSoftButton(@"全选", XYZUIAccentColor());
    [self.selectAllBtn addTarget:self action:@selector(toggleSelectAll) forControlEvents:UIControlEventTouchUpInside];

    self.refreshBtn = XYZUIMakeIconButton(@"arrow.clockwise", @"刷新");
    [self.refreshBtn addTarget:self action:@selector(refreshZecters) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *row1 = [[UIStackView alloc] initWithArrangedSubviews:@[self.batchToggleBtn, self.selectAllBtn, self.refreshBtn]];
    row1.axis = UILayoutConstraintAxisHorizontal;
    row1.spacing = 6;
    row1.alignment = UIStackViewAlignmentCenter;

    self.searchField = [UITextField new];
    self.searchField.placeholder = @"搜索变身器名称或编号";
    self.searchField.font = [UIFont systemFontOfSize:13];
    self.searchField.textColor = XYZUIInkColor();
    XYZGlassStyleTextField(self.searchField, 10);
    self.searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.searchField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.searchField.translatesAutoresizingMaskIntoConstraints = NO;
    [self.searchField.heightAnchor constraintEqualToConstant:34].active = YES;
    self.searchField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 34)];
    self.searchField.leftViewMode = UITextFieldViewModeAlways;
    [self.searchField addTarget:self action:@selector(searchChanged:) forControlEvents:UIControlEventEditingChanged];

    self.hintLabel = XYZUIMakeLabel(@"读取中…", [UIFont systemFontOfSize:11], XYZUISubColor());

    self.promoteBtn = XYZUIMakeFilledButton(@"一键6星");
    self.promoteBtn.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [self.promoteBtn addTarget:self action:@selector(confirmBatchPromote) forControlEvents:UIControlEventTouchUpInside];

    self.batchSlotBtn = XYZUIMakeSoftButton(@"批量槽位", XYZUIAccentColor());
    self.batchSlotBtn.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [self.batchSlotBtn addTarget:self action:@selector(batchEditSlotsTapped) forControlEvents:UIControlEventTouchUpInside];

    self.batchSkillBtn = XYZUIMakeSoftButton(@"批量技能", [UIColor systemOrangeColor]);
    self.batchSkillBtn.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [self.batchSkillBtn addTarget:self action:@selector(batchEditSkillTapped) forControlEvents:UIControlEventTouchUpInside];

    self.batchActionRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.promoteBtn, self.batchSlotBtn, self.batchSkillBtn]];
    self.batchActionRow.axis = UILayoutConstraintAxisHorizontal;
    self.batchActionRow.distribution = UIStackViewDistributionFillEqually;
    self.batchActionRow.spacing = 6;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[row1, self.searchField, self.hintLabel, self.batchActionRow]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [toolbar addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:toolbar.topAnchor constant:10],
        [stack.leadingAnchor constraintEqualToAnchor:toolbar.leadingAnchor constant:10],
        [stack.trailingAnchor constraintEqualToAnchor:toolbar.trailingAnchor constant:-10],
        [stack.bottomAnchor constraintEqualToAnchor:toolbar.bottomAnchor constant:-10],
    ]];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.rowHeight = 76;
    self.tableView.tableFooterView = [UIView new];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;

    [self.view addSubview:toolbar];
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [toolbar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:8],
        [toolbar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [toolbar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [self.tableView.topAnchor constraintEqualToAnchor:toolbar.bottomAnchor constant:4],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    [self refreshZecters];
}

- (void)openCloudUpload {
    if (self.batchRunning) return;
    XYZCloudUploadViewController *vc = [XYZCloudUploadViewController new];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController || self.navigationController.isBeingDismissed) {
        self.batchCancelled = YES;
    }
}

- (void)showAlert:(NSString *)title message:(NSString *)msg {
    UIAlertController *r = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [r addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:r animated:YES completion:nil];
}

- (void)refreshZecters {
    if (self.batchRunning) return;
    self.allZecters = [XYZAdvanced loadZecters];
    NSMutableSet<NSNumber *> *validUIDs = [NSMutableSet set];
    for (NSDictionary *z in self.allZecters) {
        if ([z[@"uniqueId"] longLongValue] > 0) [validUIDs addObject:z[@"uniqueId"]];
    }
    [self.selectedUIDs intersectSet:validUIDs];
    [self applyFilter];
    [self syncToolbar];
    [self.tableView reloadData];
}

- (void)applyFilter {
    NSString *q = [self.searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].lowercaseString;
    if (q.length == 0) {
        self.filteredZecters = self.allZecters;
        return;
    }
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *z in self.allZecters) {
        NSString *nm = [z[@"name"] lowercaseString] ?: @"";
        NSString *zid = [NSString stringWithFormat:@"%@", z[@"id"] ?: @""];
        if ([nm containsString:q] || [zid containsString:q]) [out addObject:z];
    }
    self.filteredZecters = out;
}

- (void)syncToolbar {
    BOOL busy = self.batchRunning;
    self.navigationItem.hidesBackButton = busy;
    self.navigationItem.rightBarButtonItem.enabled = !busy;
    self.batchToggleBtn.enabled = !busy;
    self.selectAllBtn.enabled = !busy;
    self.refreshBtn.enabled = !busy;
    self.searchField.enabled = !busy;
    self.tableView.userInteractionEnabled = !busy;

    NSInteger promotableCount = 0;
    NSInteger sixStarCount = 0;
    for (NSDictionary *z in self.filteredZecters) {
        if ([z[@"canPromote6"] boolValue]) promotableCount++;
        if ([z[@"quality"] intValue] >= 6) sixStarCount++;
    }
    [self.batchToggleBtn setTitle:(self.batchMode ? @"完成多选" : @"批量操作") forState:UIControlStateNormal];
    self.selectAllBtn.hidden = !self.batchMode;
    self.batchActionRow.hidden = !self.batchMode;
    if (self.batchMode) {
        NSUInteger sel = self.selectedUIDs.count;
        BOOL can = (sel > 0) && !busy;
        [self.promoteBtn setTitle:[NSString stringWithFormat:@"6星(%lu)", (unsigned long)sel] forState:UIControlStateNormal];
        [self.batchSlotBtn setTitle:[NSString stringWithFormat:@"槽位(%lu)", (unsigned long)sel] forState:UIControlStateNormal];
        [self.batchSkillBtn setTitle:[NSString stringWithFormat:@"技能(%lu)", (unsigned long)sel] forState:UIControlStateNormal];
        self.promoteBtn.enabled = can;
        self.promoteBtn.alpha = can ? 1.0f : 0.45f;
        self.batchSlotBtn.enabled = can;
        self.batchSlotBtn.alpha = can ? 1.0f : 0.45f;
        self.batchSkillBtn.enabled = can;
        self.batchSkillBtn.alpha = can ? 1.0f : 0.45f;
        if (!busy) {
            self.hintLabel.text = [NSString stringWithFormat:@"共 %lu 个 · 可升6星 %ld · 已6星 %ld · 已选 %lu 个",
                                   (unsigned long)self.filteredZecters.count, (long)promotableCount,
                                   (long)sixStarCount, (unsigned long)sel];
        }
    } else if (!busy) {
        self.hintLabel.text = self.allZecters.count > 0
            ? [NSString stringWithFormat:@"背包共 %lu 个变身器（点按编辑；开启批量可一键6星/改槽位/改技能）",
               (unsigned long)self.allZecters.count]
            : @"背包暂无变身器（若穿戴在角色身上，请先卸下后刷新）";
    }
}

- (void)searchChanged:(UITextField *)tf {
    self.searchText = tf.text ?: @"";
    [self applyFilter];
    [self syncToolbar];
    [self.tableView reloadData];
}

- (void)toggleBatchMode {
    if (self.batchRunning) return;
    self.batchMode = !self.batchMode;
    if (!self.batchMode) [self.selectedUIDs removeAllObjects];
    [self syncToolbar];
    [self.tableView reloadData];
}

- (void)toggleSelectAll {
    if (self.batchRunning) return;
    NSMutableArray<NSNumber *> *cands = [NSMutableArray array];
    for (NSDictionary *z in self.filteredZecters) {
        if ([z[@"uniqueId"] longLongValue] > 0) [cands addObject:z[@"uniqueId"]];
    }
    BOOL allIn = (cands.count > 0);
    for (NSNumber *u in cands) {
        if (![self.selectedUIDs containsObject:u]) { allIn = NO; break; }
    }
    for (NSNumber *u in cands) {
        if (allIn) [self.selectedUIDs removeObject:u];
        else [self.selectedUIDs addObject:u];
    }
    [self syncToolbar];
    [self.tableView reloadData];
}

- (NSArray<NSDictionary *> *)selectedZecterObjects {
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    for (NSDictionary *z in self.allZecters) {
        NSNumber *u = z[@"uniqueId"];
        if (u && [self.selectedUIDs containsObject:u]) [out addObject:z];
    }
    return out;
}

- (void)confirmBatchPromote {
    if (self.batchRunning || self.selectedUIDs.count == 0) return;
    NSMutableArray<NSNumber *> *uids = [NSMutableArray array];
    for (NSDictionary *z in [self selectedZecterObjects]) {
        if ([z[@"canPromote6"] boolValue]) [uids addObject:z[@"uniqueId"]];
    }
    if (uids.count == 0) {
        [self showAlert:@"无需升级" message:@"已选变身器均已为 6 星或不可突破。"];
        return;
    }
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"批量一键 6 星"
                         message:[NSString stringWithFormat:@"将已勾选中的 %lu 个可突破变身器一键升至 6 星？\n会保留已有属性槽、强化被动技能、自动补齐 5 号槽位与主动技能，并执行独立回读校验。",
                                  (unsigned long)uids.count]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确认批量 6 星" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *err = nil;
        NSDictionary *res = [XYZAdvanced batchPromoteZectersTo6Star:uids error:&err];
        BOOL ok = [res[@"ok"] boolValue];
        if (ok) [weakSelf refreshZecters];
        [weakSelf showAlert:(ok ? @"批量 6 星完成" : @"批量 6 星失败")
                    message:(ok ? (res[@"message"] ?: @"完成") : (err.localizedDescription ?: @"未知错误"))];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)openBatchSlotPickerForSpecial:(BOOL)isSpecial targets:(NSArray<NSDictionary *> *)targets skippedType:(NSInteger)skippedType {
    NSArray<NSDictionary *> *opts = [XYZAdvanced zecterAttributeOptionsForType:(isSpecial ? 1 : 0)];
    if (opts.count == 0) {
        [self showAlert:@"无法读取属性池" message:@"未读取到变身器属性配置表，请刷新后重试。"];
        return;
    }
    NSMutableArray<NSDictionary *> *templateSlots = [NSMutableArray array];
    for (int ds = 2; ds <= 5; ds++) {
        [templateSlots addObject:@{ @"displaySlot": @(ds), @"name": @"统一改写", @"value": @0 }];
    }
    XYZZecterBatchSlotViewController *bvc = [XYZZecterBatchSlotViewController new];
    bvc.editableSlots = templateSlots;
    bvc.options = opts;
    bvc.isSpecial = isSpecial;
    bvc.batchMultiMode = YES;
    __weak typeof(self) weakSelf = self;
    bvc.onApply = ^(NSArray<NSNumber *> *slots, int attrID, float value) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.batchRunning = YES;
        self.batchCancelled = NO;
        [self syncToolbar];
        [self runZecterSlotBatch:targets slots:slots attrID:attrID value:value
                           index:0 okCount:0 skipCount:skippedType];
    };
    [self.navigationController pushViewController:bvc animated:YES];
}

- (void)batchEditSlotsTapped {
    if (self.batchRunning) return;
    NSArray<NSDictionary *> *sel = [self selectedZecterObjects];
    if (sel.count == 0) return;
    NSMutableArray<NSDictionary *> *normalList = [NSMutableArray array];
    NSMutableArray<NSDictionary *> *specialList = [NSMutableArray array];
    for (NSDictionary *z in sel) {
        if ([z[@"isSpecial"] boolValue]) [specialList addObject:z];
        else [normalList addObject:z];
    }
    if (normalList.count > 0 && specialList.count == 0) {
        [self openBatchSlotPickerForSpecial:NO targets:normalList skippedType:0];
        return;
    }
    if (specialList.count > 0 && normalList.count == 0) {
        [self openBatchSlotPickerForSpecial:YES targets:specialList skippedType:0];
        return;
    }
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:@"选择变身器类型"
                         message:[NSString stringWithFormat:@"已选包含 %lu 个普通变身器与 %lu 个专属变身器，两者属性池不同，请选择本次批量修改的类型（另一类将自动跳过）。",
                                  (unsigned long)normalList.count, (unsigned long)specialList.count]
                  preferredStyle:UIAlertControllerStyleActionSheet];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.batchSlotBtn;
        sheet.popoverPresentationController.sourceRect = self.batchSlotBtn.bounds;
    }
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"普通变身器（%lu 个）", (unsigned long)normalList.count]
                                              style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf openBatchSlotPickerForSpecial:NO targets:normalList skippedType:(NSInteger)specialList.count];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"专属变身器（%lu 个）", (unsigned long)specialList.count]
                                              style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf openBatchSlotPickerForSpecial:YES targets:specialList skippedType:(NSInteger)normalList.count];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)runZecterSlotBatch:(NSArray<NSDictionary *> *)targets slots:(NSArray<NSNumber *> *)slots
                    attrID:(int)attrID value:(float)value index:(NSInteger)index
                   okCount:(NSInteger)okCount skipCount:(NSInteger)skipCount {
    if (self.batchCancelled) {
        self.batchRunning = NO;
        [self syncToolbar];
        return;
    }
    if (index >= (NSInteger)targets.count) {
        self.batchRunning = NO;
        [self refreshZecters];
        [self showAlert:@"批量修改槽位完成"
                message:[NSString stringWithFormat:@"成功 %ld 个，跳过 %ld 个。\n退出前请点右上角【保存存档】同步。",
                         (long)okCount, (long)skipCount]];
        return;
    }
    NSDictionary *z = targets[(NSUInteger)index];
    int64_t uid = [z[@"uniqueId"] longLongValue];
    self.hintLabel.text = [NSString stringWithFormat:@"批量改槽位 %ld/%lu …", (long)(index + 1), (unsigned long)targets.count];

    NSMutableSet<NSNumber *> *avail = [NSMutableSet set];
    for (NSDictionary *s in z[@"slots"] ?: @[]) {
        int ds = [s[@"displaySlot"] intValue];
        if (ds >= 2 && ds <= 5) [avail addObject:@(ds)];
    }
    NSMutableDictionary<NSNumber *, NSDictionary *> *edits = [NSMutableDictionary dictionary];
    for (NSNumber *ds in slots) {
        if ([avail containsObject:ds]) edits[ds] = @{ @"attrId": @(attrID), @"value": @(value) };
    }
    if (edits.count == 0) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf runZecterSlotBatch:targets slots:slots attrID:attrID value:value
                                   index:index + 1 okCount:okCount skipCount:skipCount + 1];
        });
        return;
    }
    NSError *err = nil;
    BOOL ok = [XYZAdvanced applyZecterSlotsForUniqueID:uid slotEdits:edits error:&err];
    if (!ok) {
        self.batchRunning = NO;
        [self refreshZecters];
        BOOL unconf = [err.userInfo[@"XYZUnconfirmed"] boolValue];
        [self showAlert:(unconf ? @"批量改槽位中断（结果未确认）" : @"批量改槽位中断")
                message:[NSString stringWithFormat:@"此前成功 %ld 个（跳过 %ld 个）；第 %ld 个（%@）失败：%@",
                         (long)okCount, (long)skipCount, (long)(index + 1), z[@"name"] ?: @"变身器",
                         err.localizedDescription ?: @"未知错误"]];
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf runZecterSlotBatch:targets slots:slots attrID:attrID value:value
                               index:index + 1 okCount:okCount + 1 skipCount:skipCount];
    });
}

- (void)batchEditSkillTapped {
    if (self.batchRunning) return;
    NSArray<NSDictionary *> *sel = [self selectedZecterObjects];
    NSMutableArray<NSDictionary *> *sixStar = [NSMutableArray array];
    NSInteger skippedLow = 0;
    for (NSDictionary *z in sel) {
        if ([z[@"quality"] intValue] >= 6) [sixStar addObject:z];
        else skippedLow++;
    }
    if (sixStar.count == 0) {
        [self showAlert:@"无 6 星变身器" message:@"仅 6 星变身器支持修改主动技能，请先勾选 6 星变身器或先执行一键 6 星。"];
        return;
    }
    NSArray<NSDictionary *> *skills = [XYZAdvanced zecterActiveSkillOptions];
    if (skills.count == 0) {
        [self showAlert:@"无法读取技能表" message:@"未获取到主动技能列表，请确认已进入游戏主界面。"];
        return;
    }
    XYZZecterActiveSkillPickerViewController *svc = [XYZZecterActiveSkillPickerViewController new];
    svc.currentSkillID = 0;
    svc.skills = skills;
    __weak typeof(self) weakSelf = self;
    svc.onPick = ^(int skillID, NSString *skillName) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.batchRunning = YES;
        self.batchCancelled = NO;
        [self syncToolbar];
        [self runZecterSkillBatch:sixStar skillID:skillID skillName:skillName index:0 okCount:0 skipCount:skippedLow];
    };
    [self.navigationController pushViewController:svc animated:YES];
}

- (void)runZecterSkillBatch:(NSArray<NSDictionary *> *)targets skillID:(int)skillID skillName:(NSString *)skillName
                      index:(NSInteger)index okCount:(NSInteger)okCount skipCount:(NSInteger)skipCount {
    if (self.batchCancelled) {
        self.batchRunning = NO;
        [self syncToolbar];
        return;
    }
    if (index >= (NSInteger)targets.count) {
        self.batchRunning = NO;
        [self refreshZecters];
        [self showAlert:@"批量修改主动技能完成"
                message:[NSString stringWithFormat:@"已将 %ld 个 6 星变身器的主动技能设为「%@」（跳过 %ld 个）。\n退出前请点右上角【保存存档】同步。",
                         (long)okCount, skillName ?: @"", (long)skipCount]];
        return;
    }
    NSDictionary *z = targets[(NSUInteger)index];
    int64_t uid = [z[@"uniqueId"] longLongValue];
    self.hintLabel.text = [NSString stringWithFormat:@"批量改技能 %ld/%lu …", (long)(index + 1), (unsigned long)targets.count];
    if ([z[@"activeSkill"][@"id"] intValue] == skillID) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf runZecterSkillBatch:targets skillID:skillID skillName:skillName
                                    index:index + 1 okCount:okCount skipCount:skipCount + 1];
        });
        return;
    }
    NSError *err = nil;
    BOOL ok = [XYZAdvanced setZecterActiveSkillForUniqueID:uid skillID:skillID error:&err];
    if (!ok) {
        self.batchRunning = NO;
        [self refreshZecters];
        BOOL unconf = [err.userInfo[@"XYZUnconfirmed"] boolValue];
        [self showAlert:(unconf ? @"批量改技能中断（结果未确认）" : @"批量改技能中断")
                message:[NSString stringWithFormat:@"此前成功 %ld 个（跳过 %ld 个）；第 %ld 个（%@）失败：%@",
                         (long)okCount, (long)skipCount, (long)(index + 1), z[@"name"] ?: @"变身器",
                         err.localizedDescription ?: @"未知错误"]];
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf runZecterSkillBatch:targets skillID:skillID skillName:skillName
                                index:index + 1 okCount:okCount + 1 skipCount:skipCount];
    });
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.filteredZecters.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    XYZZecterCardCell *cell = [tableView dequeueReusableCellWithIdentifier:@"zcell"];
    if (!cell) cell = [[XYZZecterCardCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"zcell"];
    NSDictionary *z = self.filteredZecters[(NSUInteger)indexPath.row];
    NSNumber *uid = z[@"uniqueId"];
    [cell configureWithZecter:z batch:self.batchMode selected:[self.selectedUIDs containsObject:uid]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.batchRunning) return;
    NSDictionary *z = self.filteredZecters[(NSUInteger)indexPath.row];
    if (self.batchMode) {
        if ([z[@"uniqueId"] longLongValue] <= 0) return;
        NSNumber *uid = z[@"uniqueId"];
        if ([self.selectedUIDs containsObject:uid]) [self.selectedUIDs removeObject:uid];
        else [self.selectedUIDs addObject:uid];
        [self syncToolbar];
        [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        return;
    }
    int64_t uid = [z[@"uniqueId"] longLongValue];
    if (uid <= 0) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"缺少唯一编号"
                                                                    message:@"该变身器尚无唯一编号，请先点右上角【保存存档】后再刷新重试。"
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
    XYZZecterEditViewController *evc = [[XYZZecterEditViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    evc.uniqueID = uid;
    evc.zecter = z;
    __weak typeof(self) weakSelf = self;
    evc.onChanged = ^{ [weakSelf refreshZecters]; };
    [self.navigationController pushViewController:evc animated:YES];
}

@end

#pragma mark - Rune (源晶) UI (v41.0.16)

static UIColor *XYZRuneQualityColor(int quality) {
    switch (quality) {
        case 6: return [UIColor systemRedColor];
        case 5: return [UIColor systemOrangeColor];
        case 4: return [UIColor systemPurpleColor];
        case 3: return [UIColor systemBlueColor];
        case 2: return [UIColor systemGreenColor];
        default: return [UIColor secondaryLabelColor];
    }
}

static UIColor *XYZRuneSlotTierColor(int tierId) {
    switch (tierId) {
        case 3: return [UIColor systemRedColor];    // 完美
        case 2: return [UIColor systemOrangeColor]; // 极致
        case 1: return [UIColor systemPurpleColor]; // 卓越
        case 0: return [UIColor systemBlueColor];   // 平凡
        default: return [UIColor secondaryLabelColor];
    }
}

@interface XYZRuneCardCell : UITableViewCell
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UIImageView *checkIcon;
- (void)configureWithRune:(NSDictionary *)rune batch:(BOOL)batch selected:(BOOL)selected;
@end

@implementation XYZRuneCardCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (!self) return nil;
    self.backgroundColor = [UIColor clearColor];
    self.selectionStyle = UITableViewCellSelectionStyleNone;

    self.card = XYZUIMakeCard();
    self.card.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:self.card];
    [NSLayoutConstraint activateConstraints:@[
        [self.card.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:4],
        [self.card.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-4],
        [self.card.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:12],
        [self.card.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-12],
    ]];

    self.checkIcon = [UIImageView new];
    self.checkIcon.contentMode = UIViewContentModeScaleAspectFit;
    self.checkIcon.translatesAutoresizingMaskIntoConstraints = NO;
    [self.checkIcon.widthAnchor constraintEqualToConstant:22].active = YES;
    [self.checkIcon.heightAnchor constraintEqualToConstant:22].active = YES;

    self.titleLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold], XYZUIInkColor());
    self.titleLabel.numberOfLines = 1;
    self.badgeLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold], [UIColor whiteColor]);
    self.badgeLabel.textAlignment = NSTextAlignmentCenter;
    self.badgeLabel.layer.cornerRadius = 6;
    self.badgeLabel.layer.masksToBounds = YES;
    [self.badgeLabel setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [self.badgeLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *topRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.titleLabel, self.badgeLabel]];
    topRow.axis = UILayoutConstraintAxisHorizontal;
    topRow.spacing = 6;
    topRow.alignment = UIStackViewAlignmentCenter;

    self.subLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:11], XYZUISubColor());
    self.subLabel.numberOfLines = 2;

    UIStackView *textCol = [[UIStackView alloc] initWithArrangedSubviews:@[topRow, self.subLabel]];
    textCol.axis = UILayoutConstraintAxisVertical;
    textCol.spacing = 3;

    UIStackView *outer = [[UIStackView alloc] initWithArrangedSubviews:@[self.checkIcon, textCol]];
    outer.axis = UILayoutConstraintAxisHorizontal;
    outer.spacing = 10;
    outer.alignment = UIStackViewAlignmentCenter;
    outer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.card addSubview:outer];
    [NSLayoutConstraint activateConstraints:@[
        [outer.topAnchor constraintEqualToAnchor:self.card.topAnchor constant:9],
        [outer.bottomAnchor constraintEqualToAnchor:self.card.bottomAnchor constant:-9],
        [outer.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor constant:12],
        [outer.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor constant:-12],
    ]];
    return self;
}

- (void)configureWithRune:(NSDictionary *)rune batch:(BOOL)batch selected:(BOOL)selected {
    int qual = [rune[@"quality"] intValue];
    int lv = [rune[@"level"] intValue];
    int maxLv = [rune[@"maxLevel"] intValue];
    NSString *qName = rune[@"qualityName"] ?: @"";
    NSString *statLabel = rune[@"statLabel"] ?: @"";
    int attrAll = [rune[@"attrAll"] intValue];
    int aCnt = [rune[@"attrCount"] intValue];

    self.titleLabel.text = rune[@"name"] ?: @"源晶";
    self.badgeLabel.text = [NSString stringWithFormat:@" %@ Lv.%d ", qName, lv];
    self.badgeLabel.backgroundColor = XYZRuneQualityColor(qual);

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (statLabel.length > 0) {
        if (qual >= 6 && attrAll > 0) {
            [parts addObject:[NSString stringWithFormat:@"主属性:%@ (+%.1f%%)", statLabel, attrAll * 0.1f]];
        } else {
            [parts addObject:[NSString stringWithFormat:@"主属性:%@", statLabel]];
        }
    }
    if (qual >= 6) {
        [parts addObject:[NSString stringWithFormat:@"槽位:%d/4", aCnt]];
    } else if (qual >= 2) {
        [parts addObject:[NSString stringWithFormat:@"Lv.%d/%d · 可升无暇", lv, maxLv]];
    } else {
        [parts addObject:@"经验素材（不可突破）"];
    }
    [parts addObject:[NSString stringWithFormat:@"UID:%@", rune[@"uniqueId"] ?: @0]];
    self.subLabel.text = [parts componentsJoinedByString:@" · "];

    BOOL selectable = ([rune[@"quality"] intValue] >= 2 && [rune[@"uniqueId"] longLongValue] > 0);
    self.checkIcon.hidden = !batch;
    if (batch) {
        if (!selectable) {
            self.checkIcon.image = [UIImage systemImageNamed:@"minus.circle"];
            self.checkIcon.tintColor = [UIColor tertiaryLabelColor];
        } else if (selected) {
            self.checkIcon.image = [UIImage systemImageNamed:@"checkmark.circle.fill"];
            self.checkIcon.tintColor = XYZUIAccentColor();
        } else {
            self.checkIcon.image = [UIImage systemImageNamed:@"circle"];
            self.checkIcon.tintColor = XYZUISubColor();
        }
    }
}

@end

@interface XYZRuneSlotPickerViewController : UITableViewController
@property (nonatomic, copy) NSDictionary *slotInfo;
@property (nonatomic, assign) int selectedTierId;
@property (nonatomic, strong) UITextField *pctField;
@property (nonatomic, copy) void (^onPick)(int tierId, int permilleValue);
@end

@implementation XYZRuneSlotPickerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    int disp = [self.slotInfo[@"displaySlot"] intValue];
    self.title = [NSString stringWithFormat:@"%d 号槽位属性", disp];
    self.tableView.backgroundColor = XYZUIBackground();
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;

    int curTier = [self.slotInfo[@"tierId"] intValue];
    self.selectedTierId = (curTier >= 0 && curTier <= 3) ? curTier : 3;

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone
                                        target:self action:@selector(saveTapped)];

    UIView *hdr = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 96)];
    UIView *card = XYZUIMakeCard();
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [hdr addSubview:card];
    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintEqualToAnchor:hdr.topAnchor constant:8],
        [card.bottomAnchor constraintEqualToAnchor:hdr.bottomAnchor constant:-8],
        [card.leadingAnchor constraintEqualToAnchor:hdr.leadingAnchor constant:16],
        [card.trailingAnchor constraintEqualToAnchor:hdr.trailingAnchor constant:-16],
    ]];

    UILabel *lbl = XYZUIMakeLabel(@"加成百分比（%）：点选下方品质会自动填入该品质官方满值",
                                  [UIFont systemFontOfSize:11], XYZUISubColor());
    self.pctField = [UITextField new];
    self.pctField.keyboardType = UIKeyboardTypeDecimalPad;
    self.pctField.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightSemibold];
    self.pctField.textColor = XYZUIInkColor();
    self.pctField.backgroundColor = [UIColor tertiarySystemFillColor];
    self.pctField.layer.cornerRadius = 8;
    self.pctField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 34)];
    self.pctField.leftViewMode = UITextFieldViewModeAlways;
    self.pctField.translatesAutoresizingMaskIntoConstraints = NO;
    [self.pctField.heightAnchor constraintEqualToConstant:36].active = YES;
    int curVal = [self.slotInfo[@"value"] intValue];
    if (curVal <= 0) curVal = [self.slotInfo[@"maxValue"] intValue];
    self.pctField.text = [NSString stringWithFormat:@"%.1f", curVal * 0.1f];

    UIButton *maxBtn = XYZUIMakeSoftButton(@"填满值", XYZUIAccentColor());
    [maxBtn addTarget:self action:@selector(fillSelectedTierMax) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *inputRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.pctField, maxBtn]];
    inputRow.axis = UILayoutConstraintAxisHorizontal;
    inputRow.spacing = 8;

    UIStackView *col = [[UIStackView alloc] initWithArrangedSubviews:@[lbl, inputRow]];
    col.axis = UILayoutConstraintAxisVertical;
    col.spacing = 6;
    col.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:col];
    [NSLayoutConstraint activateConstraints:@[
        [col.topAnchor constraintEqualToAnchor:card.topAnchor constant:10],
        [col.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-10],
        [col.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [col.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
    ]];
    self.tableView.tableHeaderView = hdr;
}

- (NSDictionary *)tierSpecForID:(int)tid {
    NSArray<NSDictionary *> *tiers = self.slotInfo[@"tiers"];
    for (NSDictionary *t in tiers) {
        if ([t[@"tierId"] intValue] == tid) return t;
    }
    return nil;
}

- (void)fillSelectedTierMax {
    NSDictionary *t = [self tierSpecForID:self.selectedTierId];
    int mv = t ? [t[@"max"] intValue] : [self.slotInfo[@"maxValue"] intValue];
    self.pctField.text = [NSString stringWithFormat:@"%.1f", mv * 0.1f];
}

- (void)saveTapped {
    [self.view endEditing:YES];
    NSString *s = [self.pctField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    float pct = s.floatValue;
    int permille = (int)lroundf(pct * 10.0f);
    if (!isfinite(pct) || permille <= 0 || permille > 100000) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"数值无效"
                                                                    message:@"请输入 0.1 ~ 10000.0 之间的百分比数值。"
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
    if (self.onPick) self.onPick(self.selectedTierId, permille);
    [self.navigationController popViewControllerAnimated:YES];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[self.slotInfo[@"tiers"] count];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @"选择槽位品质（点选自动填该档位官方满值）";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"rt"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"rt"];
    NSDictionary *t = self.slotInfo[@"tiers"][(NSUInteger)indexPath.row];
    int tid = [t[@"tierId"] intValue];
    int lo = [t[@"min"] intValue];
    int hi = [t[@"max"] intValue];
    cell.textLabel.text = t[@"name"] ?: @"";
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    cell.textLabel.textColor = XYZRuneSlotTierColor(tid);
    cell.detailTextLabel.text = [NSString stringWithFormat:@"官方范围：+%.1f%% ~ +%.1f%%", lo * 0.1f, hi * 0.1f];
    cell.detailTextLabel.textColor = XYZUISubColor();
    cell.accessoryType = (tid == self.selectedTierId) ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *t = self.slotInfo[@"tiers"][(NSUInteger)indexPath.row];
    self.selectedTierId = [t[@"tierId"] intValue];
    [self fillSelectedTierMax];
    [tableView reloadData];
}

@end

@interface XYZRuneBatchSlotViewController : UITableViewController
@property (nonatomic, copy) NSArray<NSDictionary *> *unlockedSlots;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *pickedSlotIndices;
@property (nonatomic, assign) int selectedTierId;
@property (nonatomic, assign) BOOL useOfficialMaxPerSlot;
@property (nonatomic, assign) BOOL batchMultiMode;
@property (nonatomic, strong) UITextField *customPctField;
@property (nonatomic, copy) void (^onApply)(NSDictionary<NSNumber *, NSDictionary *> *slotEdits);
@property (nonatomic, copy) void (^onApplyBatch)(NSSet<NSNumber *> *slotIndices, int tierId, BOOL useOfficialMax, int customPermille);
@end

@implementation XYZRuneBatchSlotViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"批量修改槽位";
    self.tableView.backgroundColor = XYZUIBackground();
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.pickedSlotIndices = [NSMutableSet set];
    for (NSDictionary *s in self.unlockedSlots) {
        [self.pickedSlotIndices addObject:s[@"slotIndex"]];
    }
    self.selectedTierId = 3; // 完美
    self.useOfficialMaxPerSlot = YES;

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"确认写入" style:UIBarButtonItemStyleDone
                                        target:self action:@selector(applyTapped)];
}

- (void)applyTapped {
    [self.view endEditing:YES];
    if (self.pickedSlotIndices.count == 0) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"未选槽位"
                                                                    message:@"请至少勾选一个要修改的槽位。"
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
    int customPermille = 0;
    if (!self.useOfficialMaxPerSlot) {
        NSString *txt = [self.customPctField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        float pct = txt.floatValue;
        customPermille = (int)lroundf(pct * 10.0f);
        if (!isfinite(pct) || customPermille <= 0 || customPermille > 100000) {
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"数值无效"
                                                                        message:@"自定义百分比需在 0.1 ~ 10000.0 之间。"
                                                                 preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
            [self presentViewController:ac animated:YES completion:nil];
            return;
        }
    }
    if (self.onApplyBatch) {
        NSSet<NSNumber *> *picked = [self.pickedSlotIndices copy];
        int tid = self.selectedTierId;
        BOOL useMax = self.useOfficialMaxPerSlot;
        int cVal = customPermille;
        void (^cb)(NSSet<NSNumber *> *, int, BOOL, int) = [self.onApplyBatch copy];
        XYZPopAndRun(self, ^{ if (cb) cb(picked, tid, useMax, cVal); });
        return;
    }
    NSMutableDictionary<NSNumber *, NSDictionary *> *edits = [NSMutableDictionary dictionary];
    for (NSDictionary *s in self.unlockedSlots) {
        NSNumber *sIdx = s[@"slotIndex"];
        if (![self.pickedSlotIndices containsObject:sIdx]) continue;
        int val = customPermille;
        if (self.useOfficialMaxPerSlot) {
            val = [s[@"maxValue"] intValue];
            for (NSDictionary *t in s[@"tiers"]) {
                if ([t[@"tierId"] intValue] == self.selectedTierId) {
                    val = [t[@"max"] intValue];
                    break;
                }
            }
        }
        edits[sIdx] = @{ @"tierId": @(self.selectedTierId), @"value": @(val) };
    }
    void (^cb)(NSDictionary<NSNumber *, NSDictionary *> *) = [self.onApply copy];
    XYZPopAndRun(self, ^{ if (cb) cb(edits); });
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"1. 勾选要修改的槽位";
    if (section == 1) return @"2. 选择统一品质档位";
    return @"3. 数值模式";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return (NSInteger)self.unlockedSlots.count;
    if (section == 1) return 4;
    return self.useOfficialMaxPerSlot ? 2 : 3;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"bs"];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"bs"];
        NSDictionary *s = self.unlockedSlots[(NSUInteger)indexPath.row];
        NSNumber *sIdx = s[@"slotIndex"];
        cell.textLabel.text = [NSString stringWithFormat:@"%d 号槽位", [s[@"displaySlot"] intValue]];
        cell.detailTextLabel.text = self.batchMultiMode
            ? [NSString stringWithFormat:@"批量按各源晶对应槽位写入（参考上限 %.1f%%）", [s[@"maxValue"] intValue] * 0.1f]
            : [NSString stringWithFormat:@"当前：%@ +%.1f%%（上限 %.1f%%）",
               s[@"tierName"] ?: @"", [s[@"value"] intValue] * 0.1f, [s[@"maxValue"] intValue] * 0.1f];
        cell.detailTextLabel.textColor = XYZUISubColor();
        cell.accessoryType = [self.pickedSlotIndices containsObject:sIdx]
            ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        return cell;
    }
    if (indexPath.section == 1) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"bt"];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"bt"];
        NSArray<NSDictionary *> *sampleTiers = self.unlockedSlots.firstObject[@"tiers"];
        NSDictionary *t = (indexPath.row < (NSInteger)sampleTiers.count) ? sampleTiers[(NSUInteger)indexPath.row] : nil;
        int tid = (int)indexPath.row;
        cell.textLabel.text = t[@"name"] ?: [NSString stringWithFormat:@"品质 %d", tid];
        cell.textLabel.textColor = XYZRuneSlotTierColor(tid);
        cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        cell.accessoryType = (tid == self.selectedTierId) ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        return cell;
    }
    if (indexPath.row == 0 || indexPath.row == 1) {
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"bm"];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"bm"];
        if (indexPath.row == 0) {
            cell.textLabel.text = @"按各槽位该品质官方满值（推荐）";
            cell.detailTextLabel.text = @"自动匹配 1-4 号槽位各自上限（如完美 10%/15%/20%/25%）";
            cell.accessoryType = self.useOfficialMaxPerSlot ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        } else {
            cell.textLabel.text = @"统一填写自定义百分比";
            cell.detailTextLabel.text = @"所有勾选槽位写入相同百分比数值";
            cell.accessoryType = !self.useOfficialMaxPerSlot ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        }
        cell.detailTextLabel.textColor = XYZUISubColor();
        return cell;
    }
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    if (!self.customPctField) {
        self.customPctField = [UITextField new];
        self.customPctField.placeholder = @"输入百分比，例如 25.0";
        self.customPctField.text = @"25.0";
        self.customPctField.keyboardType = UIKeyboardTypeDecimalPad;
        self.customPctField.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightMedium];
        self.customPctField.translatesAutoresizingMaskIntoConstraints = NO;
    }
    [cell.contentView addSubview:self.customPctField];
    [NSLayoutConstraint activateConstraints:@[
        [self.customPctField.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:8],
        [self.customPctField.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-8],
        [self.customPctField.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:16],
        [self.customPctField.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-16],
        [self.customPctField.heightAnchor constraintEqualToConstant:34],
    ]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        NSNumber *sIdx = self.unlockedSlots[(NSUInteger)indexPath.row][@"slotIndex"];
        if ([self.pickedSlotIndices containsObject:sIdx]) [self.pickedSlotIndices removeObject:sIdx];
        else [self.pickedSlotIndices addObject:sIdx];
        [tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
    } else if (indexPath.section == 1) {
        self.selectedTierId = (int)indexPath.row;
        [tableView reloadSections:[NSIndexSet indexSetWithIndex:1] withRowAnimation:UITableViewRowAnimationNone];
    } else if (indexPath.section == 2 && (indexPath.row == 0 || indexPath.row == 1)) {
        self.useOfficialMaxPerSlot = (indexPath.row == 0);
        [tableView reloadSections:[NSIndexSet indexSetWithIndex:2] withRowAnimation:UITableViewRowAnimationAutomatic];
    }
}

@end

@interface XYZRuneEditViewController : UITableViewController
@property (nonatomic, assign) int64_t uniqueID;
@property (nonatomic, copy) NSDictionary *rune;
@property (nonatomic, copy) void (^onChanged)(void);
@end

@implementation XYZRuneEditViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.backgroundColor = XYZUIBackground();
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"保存存档" style:UIBarButtonItemStyleDone
                                        target:self action:@selector(openCloudUpload)];
    [self reloadFromGame];
}

- (void)openCloudUpload {
    XYZCloudUploadViewController *vc = [XYZCloudUploadViewController new];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)reloadFromGame {
    NSArray<NSDictionary *> *all = [XYZAdvanced loadRunes];
    for (NSDictionary *r in all) {
        if ([r[@"uniqueId"] longLongValue] == self.uniqueID) {
            self.rune = r;
            break;
        }
    }
    self.title = self.rune[@"name"] ?: @"源晶详情";
    [self.tableView reloadData];
}

- (NSArray<NSDictionary *> *)unlockedSlotRows {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *s in self.rune[@"slots"]) {
        if ([s[@"unlocked"] boolValue]) [out addObject:s];
    }
    return out;
}

- (void)showAlert:(NSString *)title message:(NSString *)msg {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.rune ? 3 : 0;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"概览与快捷升级";
    if (section == 1) return @"按当前源晶品质切换主属性";
    return @"无暇重铸槽位（1-4 号槽位）";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!self.rune) return 0;
    if (section == 0) {
        NSInteger n = 1;
        if ([self.rune[@"canFlawless"] boolValue]) n++;
        if ([self.rune[@"canLevel9"] boolValue]) n++;
        return n;
    }
    if (section == 1) {
        return 1;
    }
    int qual = [self.rune[@"quality"] intValue];
    if (qual < 6) return 1;
    NSArray *unlocked = [self unlockedSlotRows];
    NSInteger extra = (unlocked.count >= 2) ? 2 : (unlocked.count == 1 ? 1 : 0);
    return extra + (NSInteger)[self.rune[@"slots"] count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            int qual = [self.rune[@"quality"] intValue];
            int lv = [self.rune[@"level"] intValue];
            int maxLv = [self.rune[@"maxLevel"] intValue];
            int brkUp = [self.rune[@"brkUp"] intValue];
            int attrAll = [self.rune[@"attrAll"] intValue];
            NSString *statLbl = self.rune[@"statLabel"] ?: @"无";
            cell.textLabel.text = [NSString stringWithFormat:@"%@ · %@ · Lv.%d/%d",
                                   self.rune[@"name"] ?: @"源晶", self.rune[@"qualityName"] ?: @"", lv, maxLv];
            cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
            cell.textLabel.textColor = XYZRuneQualityColor(qual);
            if (qual >= 6) {
                cell.detailTextLabel.text = [NSString stringWithFormat:@"主属性:%@ · 突破+%.1f%% · 总加成+%.1f%% · UID:%@",
                                             statLbl, brkUp * 0.1f, attrAll * 0.1f, self.rune[@"uniqueId"] ?: @0];
            } else {
                cell.detailTextLabel.text = [NSString stringWithFormat:@"主属性:%@ · 编号:%@ · UID:%@",
                                             statLbl, self.rune[@"id"] ?: @0, self.rune[@"uniqueId"] ?: @0];
            }
            cell.detailTextLabel.numberOfLines = 2;
            cell.detailTextLabel.textColor = XYZUISubColor();
            return cell;
        }
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        BOOL canF = [self.rune[@"canFlawless"] boolValue];
        BOOL isFlawRow = (canF && indexPath.row == 1);
        if (isFlawRow) {
            cell.textLabel.text = @"一键无暇（突破至无暇品质）";
            cell.textLabel.textColor = [UIColor systemRedColor];
            cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
            cell.detailTextLabel.text = @"自动突破为同系列无暇源晶并开启 1 号完美槽位";
        } else {
            cell.textLabel.text = @"一键 9 级（升满 9 级）";
            cell.textLabel.textColor = XYZUIAccentColor();
            cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
            cell.detailTextLabel.text = ([self.rune[@"quality"] intValue] >= 6)
                ? @"升至 9 级（基础突破 +30.0%）并自动补齐 1-4 号完美槽位"
                : @"升至满级 9 级并同步成长主属性";
        }
        cell.detailTextLabel.textColor = XYZUISubColor();
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }

    if (indexPath.section == 1) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        NSArray *opts = self.rune[@"sameQualityOptions"];
        if (opts.count > 0) {
            cell.textLabel.text = [NSString stringWithFormat:@"切换主属性类型（当前：%@）",
                                   self.rune[@"statLabel"] ?: @"未知"];
            cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
            cell.detailTextLabel.text = [NSString stringWithFormat:@"在「%@」品质的 8 种源晶属性间自由切换（保留等级与槽位）",
                                         self.rune[@"qualityName"] ?: @""];
            cell.detailTextLabel.textColor = XYZUISubColor();
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.text = @"经验素材不支持切换主属性";
            cell.textLabel.textColor = XYZUISubColor();
        }
        return cell;
    }

    int qual = [self.rune[@"quality"] intValue];
    if (qual < 6) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.text = @"仅无暇品质拥有 1-4 号重铸槽位，可先点上方【一键无暇】";
        cell.textLabel.font = [UIFont systemFontOfSize:13];
        cell.textLabel.textColor = XYZUISubColor();
        cell.textLabel.numberOfLines = 2;
        return cell;
    }

    NSArray *unlocked = [self unlockedSlotRows];
    NSInteger extra = (unlocked.count >= 2) ? 2 : (unlocked.count == 1 ? 1 : 0);
    if (extra >= 1 && indexPath.row == 0) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        cell.textLabel.text = @"一键全部已解锁槽位设为「完美满值」";
        cell.textLabel.textColor = [UIColor systemRedColor];
        cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        cell.detailTextLabel.text = @"一步把所有已解锁槽位拉满官方最高完美加成";
        cell.detailTextLabel.textColor = XYZUISubColor();
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    if (extra == 2 && indexPath.row == 1) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        cell.textLabel.text = @"批量修改多个槽位（自选品质 / 数值）";
        cell.textLabel.textColor = XYZUIAccentColor();
        cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        cell.detailTextLabel.text = @"多选 1-4 号槽位统一设置品质档位与百分比";
        cell.detailTextLabel.textColor = XYZUISubColor();
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }

    NSDictionary *s = self.rune[@"slots"][(NSUInteger)(indexPath.row - extra)];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    int disp = [s[@"displaySlot"] intValue];
    BOOL isUnl = [s[@"unlocked"] boolValue];
    if (isUnl) {
        int tid = [s[@"tierId"] intValue];
        cell.textLabel.text = [NSString stringWithFormat:@"%d 号槽位 · %@ +%.1f%%",
                               disp, s[@"tierName"] ?: @"", [s[@"value"] intValue] * 0.1f];
        cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        cell.textLabel.textColor = XYZRuneSlotTierColor(tid);
        cell.detailTextLabel.text = [NSString stringWithFormat:@"官方上限 +%.1f%% · 点按更改品质与数值",
                                     [s[@"maxValue"] intValue] * 0.1f];
        cell.detailTextLabel.textColor = XYZUISubColor();
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.text = [NSString stringWithFormat:@"%d 号槽位（未解锁）", disp];
        cell.textLabel.textColor = [UIColor tertiaryLabelColor];
        cell.detailTextLabel.text = [NSString stringWithFormat:@"需升至 %@ 级解锁 · 点上方【一键 9 级】即可全部开启",
                                     s[@"unlockLevel"] ?: @9];
        cell.detailTextLabel.textColor = [UIColor tertiaryLabelColor];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (!self.rune) return;
    __weak typeof(self) weakSelf = self;

    if (indexPath.section == 0 && indexPath.row > 0) {
        BOOL canF = [self.rune[@"canFlawless"] boolValue];
        BOOL isFlawRow = (canF && indexPath.row == 1);
        if (isFlawRow) {
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"一键无暇"
                                                                        message:[NSString stringWithFormat:@"将「%@」突破至无暇品质？\n会转为同属性系列无暇源晶并开启 1 号完美槽位。", self.rune[@"name"] ?: @"源晶"]
                                                                 preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
            [ac addAction:[UIAlertAction actionWithTitle:@"确认无暇" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
                NSError *err = nil;
                NSDictionary *res = [XYZAdvanced batchPromoteRunesToFlawless:@[@(weakSelf.uniqueID)] error:&err];
                if ([res[@"ok"] boolValue]) {
                    [weakSelf reloadFromGame];
                    if (weakSelf.onChanged) weakSelf.onChanged();
                    [weakSelf showAlert:@"已升至无暇" message:res[@"message"] ?: @"已完成突破"];
                } else {
                    [weakSelf showAlert:@"突破失败" message:err.localizedDescription ?: @"未知错误"];
                }
            }]];
            [self presentViewController:ac animated:YES completion:nil];
        } else {
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"一键 9 级"
                                                                        message:[NSString stringWithFormat:@"将「%@」升至 9 级？\n无暇源晶会自动补齐 1-4 号槽位为完美满值。", self.rune[@"name"] ?: @"源晶"]
                                                                 preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
            [ac addAction:[UIAlertAction actionWithTitle:@"确认 9 级" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
                NSError *err = nil;
                NSDictionary *res = [XYZAdvanced batchLevelRunesTo9:@[@(weakSelf.uniqueID)] error:&err];
                if ([res[@"ok"] boolValue]) {
                    [weakSelf reloadFromGame];
                    if (weakSelf.onChanged) weakSelf.onChanged();
                    [weakSelf showAlert:@"已升至 9 级" message:res[@"message"] ?: @"已完成升级"];
                } else {
                    [weakSelf showAlert:@"升级失败" message:err.localizedDescription ?: @"未知错误"];
                }
            }]];
            [self presentViewController:ac animated:YES completion:nil];
        }
        return;
    }

    if (indexPath.section == 1) {
        NSArray<NSDictionary *> *opts = self.rune[@"sameQualityOptions"];
        if (opts.count == 0) return;
        int curId = [self.rune[@"id"] intValue];
        UIAlertController *sheet = [UIAlertController
            alertControllerWithTitle:[NSString stringWithFormat:@"选择主属性（%@品质）", self.rune[@"qualityName"] ?: @""]
                             message:@"保持当前品质、等级、UID 及已解锁重铸槽位不变"
                      preferredStyle:UIAlertControllerStyleActionSheet];
        for (NSDictionary *o in opts) {
            int tid = [o[@"id"] intValue];
            NSString *title = [NSString stringWithFormat:@"%@（%@）%@",
                               o[@"familyName"] ?: @"", o[@"stat"] ?: @"", (tid == curId ? @" ✓" : @"")];
            [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                if (tid == curId) return;
                NSError *err = nil;
                if ([XYZAdvanced changeRuneTypeForUniqueID:weakSelf.uniqueID targetRuneID:tid error:&err]) {
                    [weakSelf reloadFromGame];
                    if (weakSelf.onChanged) weakSelf.onChanged();
                    [weakSelf showAlert:@"主属性已切换"
                                message:@"已完成独立回读核验；退出前请点右上角【保存存档】同步。"];
                } else {
                    [weakSelf showAlert:@"切换失败" message:err.localizedDescription ?: @"未知错误"];
                }
            }]];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        if (sheet.popoverPresentationController) {
            UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
            sheet.popoverPresentationController.sourceView = cell ?: self.view;
            sheet.popoverPresentationController.sourceRect = cell ? cell.bounds : CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
        }
        [self presentViewController:sheet animated:YES completion:nil];
        return;
    }

    if (indexPath.section == 2 && [self.rune[@"quality"] intValue] >= 6) {
        NSArray<NSDictionary *> *unlocked = [self unlockedSlotRows];
        NSInteger extra = (unlocked.count >= 2) ? 2 : (unlocked.count == 1 ? 1 : 0);
        if (extra >= 1 && indexPath.row == 0) {
            NSMutableDictionary<NSNumber *, NSDictionary *> *edits = [NSMutableDictionary dictionary];
            for (NSDictionary *s in unlocked) {
                edits[s[@"slotIndex"]] = @{ @"tierId": @3, @"value": s[@"maxValue"] ?: @100 };
            }
            NSError *err = nil;
            if ([XYZAdvanced applyRuneSlotsForUniqueID:self.uniqueID slotEdits:edits error:&err]) {
                [self reloadFromGame];
                if (self.onChanged) self.onChanged();
                [self showAlert:@"全槽完美满值完成"
                        message:@"所有已解锁槽位均已拉满官方完美上限并完成回读核验；请点右上角【保存存档】。"];
            } else {
                [self showAlert:@"修改失败" message:err.localizedDescription ?: @"未知错误"];
            }
            return;
        }
        if (extra == 2 && indexPath.row == 1) {
            XYZRuneBatchSlotViewController *bvc = [XYZRuneBatchSlotViewController new];
            bvc.unlockedSlots = unlocked;
            bvc.onApply = ^(NSDictionary<NSNumber *, NSDictionary *> *slotEdits) {
                NSError *err = nil;
                if ([XYZAdvanced applyRuneSlotsForUniqueID:weakSelf.uniqueID slotEdits:slotEdits error:&err]) {
                    [weakSelf reloadFromGame];
                    if (weakSelf.onChanged) weakSelf.onChanged();
                    [weakSelf showAlert:@"批量修改成功"
                                message:@"已完成独立回读核验；退出前请点右上角【保存存档】同步。"];
                } else {
                    [weakSelf showAlert:@"修改失败" message:err.localizedDescription ?: @"未知错误"];
                }
            };
            [self.navigationController pushViewController:bvc animated:YES];
            return;
        }
        NSDictionary *s = self.rune[@"slots"][(NSUInteger)(indexPath.row - extra)];
        if (![s[@"unlocked"] boolValue]) return;
        XYZRuneSlotPickerViewController *pvc = [XYZRuneSlotPickerViewController new];
        pvc.slotInfo = s;
        NSNumber *slotIdx = s[@"slotIndex"];
        pvc.onPick = ^(int tierId, int permilleValue) {
            NSError *err = nil;
            NSDictionary *edits = @{ slotIdx: @{ @"tierId": @(tierId), @"value": @(permilleValue) } };
            if ([XYZAdvanced applyRuneSlotsForUniqueID:weakSelf.uniqueID slotEdits:edits error:&err]) {
                [weakSelf reloadFromGame];
                if (weakSelf.onChanged) weakSelf.onChanged();
                [weakSelf showAlert:@"槽位已修改"
                            message:@"已完成独立回读核验；退出前请点右上角【保存存档】同步。"];
            } else {
                [weakSelf showAlert:@"修改失败" message:err.localizedDescription ?: @"未知错误"];
            }
        };
        [self.navigationController pushViewController:pvc animated:YES];
    }
}

@end

@interface XYZRuneListViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSArray<NSDictionary *> *allRunes;
@property (nonatomic, copy) NSArray<NSDictionary *> *filteredRunes;
@property (nonatomic, copy) NSString *searchText;
@property (nonatomic, assign) BOOL batchMode;
@property (nonatomic, assign) BOOL batchRunning;
@property (nonatomic, assign) BOOL batchCancelled;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *selectedUIDs;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) UIButton *batchToggleBtn;
@property (nonatomic, strong) UIButton *selectAllBtn;
@property (nonatomic, strong) UIButton *refreshBtn;
@property (nonatomic, strong) UIStackView *batchActionRow;
@property (nonatomic, strong) UIStackView *batchActionRow2;
@property (nonatomic, strong) UIButton *flawlessBtn;
@property (nonatomic, strong) UIButton *level9Btn;
@property (nonatomic, strong) UIButton *batchTypeBtn;
@property (nonatomic, strong) UIButton *batchSlotBtn;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) UITableView *tableView;
@end

@implementation XYZRuneListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"背包源晶";
    self.edgesForExtendedLayout = UIRectEdgeNone;
    XYZGlassInstallBackdrop(self);
    self.allRunes = @[];
    self.filteredRunes = @[];
    self.searchText = @"";
    self.selectedUIDs = [NSMutableSet set];

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"保存存档" style:UIBarButtonItemStyleDone
                                        target:self action:@selector(openCloudUpload)];

    UIView *toolbar = XYZUIMakeCard();
    self.batchToggleBtn = XYZUIMakeSoftButton(@"批量操作", XYZUIAccentColor());
    [self.batchToggleBtn addTarget:self action:@selector(toggleBatchMode) forControlEvents:UIControlEventTouchUpInside];

    self.selectAllBtn = XYZUIMakeSoftButton(@"全选可改", XYZUIAccentColor());
    [self.selectAllBtn addTarget:self action:@selector(toggleSelectAll) forControlEvents:UIControlEventTouchUpInside];

    self.refreshBtn = XYZUIMakeIconButton(@"arrow.clockwise", @"刷新");
    [self.refreshBtn addTarget:self action:@selector(refreshRunes) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *row1 = [[UIStackView alloc] initWithArrangedSubviews:@[self.batchToggleBtn, self.selectAllBtn, self.refreshBtn]];
    row1.axis = UILayoutConstraintAxisHorizontal;
    row1.spacing = 6;
    row1.alignment = UIStackViewAlignmentCenter;

    self.searchField = [UITextField new];
    self.searchField.placeholder = @"搜索源晶名称、品质或编号";
    self.searchField.font = [UIFont systemFontOfSize:13];
    self.searchField.textColor = XYZUIInkColor();
    XYZGlassStyleTextField(self.searchField, 10);
    self.searchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.searchField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.searchField.translatesAutoresizingMaskIntoConstraints = NO;
    [self.searchField.heightAnchor constraintEqualToConstant:34].active = YES;
    self.searchField.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 34)];
    self.searchField.leftViewMode = UITextFieldViewModeAlways;
    [self.searchField addTarget:self action:@selector(searchChanged:) forControlEvents:UIControlEventEditingChanged];

    self.hintLabel = XYZUIMakeLabel(@"读取中…", [UIFont systemFontOfSize:11], XYZUISubColor());

    self.flawlessBtn = XYZUIMakeFilledButton(@"一键无暇");
    self.flawlessBtn.backgroundColor = [UIColor systemRedColor];
    [self.flawlessBtn addTarget:self action:@selector(confirmBatchFlawless) forControlEvents:UIControlEventTouchUpInside];

    self.level9Btn = XYZUIMakeFilledButton(@"一键 9 级");
    [self.level9Btn addTarget:self action:@selector(confirmBatchLevel9) forControlEvents:UIControlEventTouchUpInside];

    self.batchActionRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.flawlessBtn, self.level9Btn]];
    self.batchActionRow.axis = UILayoutConstraintAxisHorizontal;
    self.batchActionRow.distribution = UIStackViewDistributionFillEqually;
    self.batchActionRow.spacing = 8;

    self.batchTypeBtn = XYZUIMakeSoftButton(@"批量改主属性", XYZUIAccentColor());
    [self.batchTypeBtn addTarget:self action:@selector(batchChangeTypeTapped) forControlEvents:UIControlEventTouchUpInside];

    self.batchSlotBtn = XYZUIMakeSoftButton(@"批量改槽位", [UIColor systemOrangeColor]);
    [self.batchSlotBtn addTarget:self action:@selector(batchEditSlotsTapped) forControlEvents:UIControlEventTouchUpInside];

    self.batchActionRow2 = [[UIStackView alloc] initWithArrangedSubviews:@[self.batchTypeBtn, self.batchSlotBtn]];
    self.batchActionRow2.axis = UILayoutConstraintAxisHorizontal;
    self.batchActionRow2.distribution = UIStackViewDistributionFillEqually;
    self.batchActionRow2.spacing = 8;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[row1, self.searchField, self.hintLabel, self.batchActionRow, self.batchActionRow2]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [toolbar addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:toolbar.topAnchor constant:10],
        [stack.leadingAnchor constraintEqualToAnchor:toolbar.leadingAnchor constant:10],
        [stack.trailingAnchor constraintEqualToAnchor:toolbar.trailingAnchor constant:-10],
        [stack.bottomAnchor constraintEqualToAnchor:toolbar.bottomAnchor constant:-10],
    ]];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.rowHeight = 76;
    self.tableView.tableFooterView = [UIView new];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;

    [self.view addSubview:toolbar];
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [toolbar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:8],
        [toolbar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [toolbar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [self.tableView.topAnchor constraintEqualToAnchor:toolbar.bottomAnchor constant:4],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    [self refreshRunes];
}

- (void)openCloudUpload {
    if (self.batchRunning) return;
    XYZCloudUploadViewController *vc = [XYZCloudUploadViewController new];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController || self.navigationController.isBeingDismissed) {
        self.batchCancelled = YES;
    }
}

- (void)showAlert:(NSString *)title message:(NSString *)msg {
    UIAlertController *r = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [r addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:r animated:YES completion:nil];
}

- (void)refreshRunes {
    if (self.batchRunning) return;
    self.allRunes = [XYZAdvanced loadRunes];
    NSMutableSet<NSNumber *> *validUIDs = [NSMutableSet set];
    for (NSDictionary *r in self.allRunes) {
        if ([r[@"quality"] intValue] >= 2 && [r[@"uniqueId"] longLongValue] > 0) {
            [validUIDs addObject:r[@"uniqueId"]];
        }
    }
    [self.selectedUIDs intersectSet:validUIDs];
    [self applyFilter];
    [self syncToolbar];
    [self.tableView reloadData];
}

- (void)applyFilter {
    NSString *q = [self.searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].lowercaseString;
    if (q.length == 0) {
        self.filteredRunes = self.allRunes;
        return;
    }
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *r in self.allRunes) {
        NSString *nm = [r[@"name"] lowercaseString] ?: @"";
        NSString *qn = [r[@"qualityName"] lowercaseString] ?: @"";
        NSString *st = [r[@"statLabel"] lowercaseString] ?: @"";
        NSString *rid = [NSString stringWithFormat:@"%@", r[@"id"] ?: @""];
        if ([nm containsString:q] || [qn containsString:q] || [st containsString:q] || [rid containsString:q]) {
            [out addObject:r];
        }
    }
    self.filteredRunes = out;
}

- (void)syncToolbar {
    BOOL busy = self.batchRunning;
    self.navigationItem.hidesBackButton = busy;
    self.navigationItem.rightBarButtonItem.enabled = !busy;
    self.batchToggleBtn.enabled = !busy;
    self.selectAllBtn.enabled = !busy;
    self.refreshBtn.enabled = !busy;
    self.searchField.enabled = !busy;
    self.tableView.userInteractionEnabled = !busy;

    NSInteger flawCands = 0, lv9Cands = 0, q6Cnt = 0;
    for (NSDictionary *r in self.filteredRunes) {
        if ([r[@"canFlawless"] boolValue]) flawCands++;
        if ([r[@"canLevel9"] boolValue]) lv9Cands++;
        if ([r[@"quality"] intValue] >= 6) q6Cnt++;
    }
    [self.batchToggleBtn setTitle:(self.batchMode ? @"完成多选" : @"批量操作") forState:UIControlStateNormal];
    self.selectAllBtn.hidden = !self.batchMode;
    self.batchActionRow.hidden = !self.batchMode;
    self.batchActionRow2.hidden = !self.batchMode;
    if (self.batchMode) {
        NSUInteger sel = self.selectedUIDs.count;
        BOOL can = (sel > 0) && !busy;
        [self.flawlessBtn setTitle:[NSString stringWithFormat:@"一键无暇(%lu)", (unsigned long)sel] forState:UIControlStateNormal];
        [self.level9Btn setTitle:[NSString stringWithFormat:@"一键9级(%lu)", (unsigned long)sel] forState:UIControlStateNormal];
        [self.batchTypeBtn setTitle:[NSString stringWithFormat:@"改主属性(%lu)", (unsigned long)sel] forState:UIControlStateNormal];
        [self.batchSlotBtn setTitle:[NSString stringWithFormat:@"改槽位(%lu)", (unsigned long)sel] forState:UIControlStateNormal];
        self.flawlessBtn.enabled = can;
        self.flawlessBtn.alpha = can ? 1.0f : 0.45f;
        self.level9Btn.enabled = can;
        self.level9Btn.alpha = can ? 1.0f : 0.45f;
        self.batchTypeBtn.enabled = can;
        self.batchTypeBtn.alpha = can ? 1.0f : 0.45f;
        self.batchSlotBtn.enabled = can;
        self.batchSlotBtn.alpha = can ? 1.0f : 0.45f;
        if (!busy) {
            self.hintLabel.text = [NSString stringWithFormat:@"共 %lu 个 · 可无暇 %ld · 可9级 %ld · 无暇 %ld · 已选 %lu",
                                   (unsigned long)self.filteredRunes.count, (long)flawCands, (long)lv9Cands, (long)q6Cnt, (unsigned long)sel];
        }
    } else if (!busy) {
        self.hintLabel.text = self.allRunes.count > 0
            ? [NSString stringWithFormat:@"背包共 %lu 个源晶（点按编辑；批量支持无暇/9级/改主属性/改槽位）",
               (unsigned long)self.allRunes.count]
            : @"背包暂无源晶（若镶嵌在角色身上，请先卸下后刷新）";
    }
}

- (void)searchChanged:(UITextField *)tf {
    self.searchText = tf.text ?: @"";
    [self applyFilter];
    [self syncToolbar];
    [self.tableView reloadData];
}

- (void)toggleBatchMode {
    if (self.batchRunning) return;
    self.batchMode = !self.batchMode;
    if (!self.batchMode) [self.selectedUIDs removeAllObjects];
    [self syncToolbar];
    [self.tableView reloadData];
}

- (void)toggleSelectAll {
    if (self.batchRunning) return;
    NSMutableArray<NSNumber *> *cands = [NSMutableArray array];
    for (NSDictionary *r in self.filteredRunes) {
        if ([r[@"quality"] intValue] >= 2 && [r[@"uniqueId"] longLongValue] > 0) {
            [cands addObject:r[@"uniqueId"]];
        }
    }
    BOOL allIn = (cands.count > 0);
    for (NSNumber *u in cands) {
        if (![self.selectedUIDs containsObject:u]) { allIn = NO; break; }
    }
    for (NSNumber *u in cands) {
        if (allIn) [self.selectedUIDs removeObject:u];
        else [self.selectedUIDs addObject:u];
    }
    [self syncToolbar];
    [self.tableView reloadData];
}

- (NSArray<NSDictionary *> *)selectedRuneObjects {
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    for (NSDictionary *r in self.allRunes) {
        NSNumber *u = r[@"uniqueId"];
        if (u && [self.selectedUIDs containsObject:u]) [out addObject:r];
    }
    return out;
}

- (void)confirmBatchFlawless {
    if (self.batchRunning || self.selectedUIDs.count == 0) return;
    NSArray<NSNumber *> *uids = [self.selectedUIDs allObjects];
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"批量一键无暇"
                         message:[NSString stringWithFormat:@"将已勾选的 %lu 个源晶一键突破为无暇品质？\n已无暇或经验素材将自动跳过，并执行独立回读校验。", (unsigned long)uids.count]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确认一键无暇" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *err = nil;
        NSDictionary *res = [XYZAdvanced batchPromoteRunesToFlawless:uids error:&err];
        BOOL ok = [res[@"ok"] boolValue];
        if (ok) [weakSelf refreshRunes];
        [weakSelf showAlert:(ok ? @"批量无暇完成" : @"批量无暇失败")
                    message:(ok ? (res[@"message"] ?: @"完成") : (err.localizedDescription ?: @"未知错误"))];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)confirmBatchLevel9 {
    if (self.batchRunning || self.selectedUIDs.count == 0) return;
    NSArray<NSNumber *> *uids = [self.selectedUIDs allObjects];
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"批量一键 9 级"
                         message:[NSString stringWithFormat:@"将已勾选的 %lu 个源晶一键升至 9 级？\n无暇源晶会自动补齐 1-4 号完美满值槽位，并执行独立回读校验。", (unsigned long)uids.count]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确认一键 9 级" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *err = nil;
        NSDictionary *res = [XYZAdvanced batchLevelRunesTo9:uids error:&err];
        BOOL ok = [res[@"ok"] boolValue];
        if (ok) [weakSelf refreshRunes];
        [weakSelf showAlert:(ok ? @"批量 9 级完成" : @"批量 9 级失败")
                    message:(ok ? (res[@"message"] ?: @"完成") : (err.localizedDescription ?: @"未知错误"))];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)batchChangeTypeTapped {
    if (self.batchRunning) return;
    NSArray<NSDictionary *> *sel = [self selectedRuneObjects];
    if (sel.count == 0) return;
    NSArray<NSDictionary *> *sampleOpts = nil;
    for (NSDictionary *r in sel) {
        NSArray *opts = r[@"sameQualityOptions"];
        if ([opts isKindOfClass:[NSArray class]] && opts.count > 0) { sampleOpts = opts; break; }
    }
    if (sampleOpts.count == 0) {
        [self showAlert:@"无可切换源晶" message:@"所选源晶无同品质可切换主属性选项。"];
        return;
    }
    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:[NSString stringWithFormat:@"批量切换主属性（已选 %lu 个）", (unsigned long)sel.count]
                         message:@"按各源晶当前品质切换为目标属性系列，保持品质、等级、UID 与已解锁槽位不变。"
                  preferredStyle:UIAlertControllerStyleActionSheet];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.batchTypeBtn;
        sheet.popoverPresentationController.sourceRect = self.batchTypeBtn.bounds;
    }
    __weak typeof(self) weakSelf = self;
    for (NSUInteger fi = 0; fi < sampleOpts.count; fi++) {
        NSDictionary *o = sampleOpts[fi];
        NSString *famName = o[@"familyName"] ?: @"";
        NSString *stat = o[@"stat"] ?: @"";
        NSString *title = [NSString stringWithFormat:@"%@（%@）", famName, stat];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            self.batchRunning = YES;
            self.batchCancelled = NO;
            [self syncToolbar];
            [self runRuneTypeBatch:sel familyName:famName familyTitle:title index:0 okCount:0 skipCount:0];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)runRuneTypeBatch:(NSArray<NSDictionary *> *)targets familyName:(NSString *)famName familyTitle:(NSString *)title
                   index:(NSInteger)index okCount:(NSInteger)okCount skipCount:(NSInteger)skipCount {
    if (self.batchCancelled) {
        self.batchRunning = NO;
        [self syncToolbar];
        return;
    }
    if (index >= (NSInteger)targets.count) {
        self.batchRunning = NO;
        [self refreshRunes];
        [self showAlert:@"批量切换主属性完成"
                message:[NSString stringWithFormat:@"已将 %ld 个源晶切换为「%@」（跳过 %ld 个）。\n退出前请点右上角【保存存档】同步。",
                         (long)okCount, title ?: @"", (long)skipCount]];
        return;
    }
    NSDictionary *r = targets[(NSUInteger)index];
    int64_t uid = [r[@"uniqueId"] longLongValue];
    self.hintLabel.text = [NSString stringWithFormat:@"批量改主属性 %ld/%lu …", (long)(index + 1), (unsigned long)targets.count];
    NSArray<NSDictionary *> *opts = r[@"sameQualityOptions"];
    int targetId = 0;
    if ([opts isKindOfClass:[NSArray class]]) {
        for (NSDictionary *o in opts) {
            if ([o[@"familyName"] isEqualToString:famName]) {
                targetId = [o[@"id"] intValue];
                break;
            }
        }
    }
    if (targetId <= 0 || targetId == [r[@"id"] intValue]) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf runRuneTypeBatch:targets familyName:famName familyTitle:title index:index + 1 okCount:okCount skipCount:skipCount + 1];
        });
        return;
    }
    NSError *err = nil;
    BOOL ok = [XYZAdvanced changeRuneTypeForUniqueID:uid targetRuneID:targetId error:&err];
    if (!ok) {
        self.batchRunning = NO;
        [self refreshRunes];
        BOOL unconf = [err.userInfo[@"XYZUnconfirmed"] boolValue];
        [self showAlert:(unconf ? @"批量改主属性中断（结果未确认）" : @"批量改主属性中断")
                message:[NSString stringWithFormat:@"此前成功 %ld 个（跳过 %ld 个）；第 %ld 个（%@）失败：%@",
                         (long)okCount, (long)skipCount, (long)(index + 1), r[@"name"] ?: @"源晶",
                         err.localizedDescription ?: @"未知错误"]];
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf runRuneTypeBatch:targets familyName:famName familyTitle:title index:index + 1 okCount:okCount + 1 skipCount:skipCount];
    });
}

- (void)batchEditSlotsTapped {
    if (self.batchRunning) return;
    NSArray<NSDictionary *> *sel = [self selectedRuneObjects];
    NSMutableArray<NSDictionary *> *q6List = [NSMutableArray array];
    NSInteger skippedNonQ6 = 0;
    NSMutableDictionary<NSNumber *, NSDictionary *> *slotTemplateMap = [NSMutableDictionary dictionary];
    for (NSDictionary *r in sel) {
        if ([r[@"quality"] intValue] < 6) { skippedNonQ6++; continue; }
        BOOL hasUnlocked = NO;
        for (NSDictionary *s in r[@"slots"] ?: @[]) {
            if ([s[@"unlocked"] boolValue]) {
                hasUnlocked = YES;
                NSNumber *idx = s[@"slotIndex"];
                if (idx && !slotTemplateMap[idx]) slotTemplateMap[idx] = s;
            }
        }
        if (hasUnlocked) [q6List addObject:r];
        else skippedNonQ6++;
    }
    if (q6List.count == 0 || slotTemplateMap.count == 0) {
        [self showAlert:@"无可改槽位" message:@"仅无暇源晶（Q6）拥有可编辑的 1-4 号重铸槽位，请先升级为无暇。"];
        return;
    }
    NSArray<NSNumber *> *sortedIdx = [slotTemplateMap.allKeys sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray<NSDictionary *> *templateSlots = [NSMutableArray arrayWithCapacity:sortedIdx.count];
    for (NSNumber *idx in sortedIdx) [templateSlots addObject:slotTemplateMap[idx]];

    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:[NSString stringWithFormat:@"批量改无暇槽位（%lu 个无暇源晶）", (unsigned long)q6List.count]
                         message:(skippedNonQ6 > 0 ? [NSString stringWithFormat:@"已自动跳过 %ld 个非无暇或无已解锁槽位源晶；仅修改各源晶已解锁槽位。", (long)skippedNonQ6] : @"仅修改各源晶已解锁槽位。")
                  preferredStyle:UIAlertControllerStyleActionSheet];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.batchSlotBtn;
        sheet.popoverPresentationController.sourceRect = self.batchSlotBtn.bounds;
    }
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"一键全槽「完美满值」" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self.batchRunning = YES;
        self.batchCancelled = NO;
        [self syncToolbar];
        [self runRuneSlotBatch:q6List pickedSlots:nil tierId:3 useOfficialMax:YES customPermille:0
                         index:0 okCount:0 skipCount:skippedNonQ6];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"自选槽位与品质 / 数值" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        XYZRuneBatchSlotViewController *bvc = [XYZRuneBatchSlotViewController new];
        bvc.unlockedSlots = templateSlots;
        bvc.batchMultiMode = YES;
        bvc.onApplyBatch = ^(NSSet<NSNumber *> *slotIndices, int tierId, BOOL useOfficialMax, int customPermille) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            self.batchRunning = YES;
            self.batchCancelled = NO;
            [self syncToolbar];
            [self runRuneSlotBatch:q6List pickedSlots:slotIndices tierId:tierId useOfficialMax:useOfficialMax
                    customPermille:customPermille index:0 okCount:0 skipCount:skippedNonQ6];
        };
        [weakSelf.navigationController pushViewController:bvc animated:YES];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)runRuneSlotBatch:(NSArray<NSDictionary *> *)targets
             pickedSlots:(NSSet<NSNumber *> *)pickedSlots
                  tierId:(int)tierId
          useOfficialMax:(BOOL)useOfficialMax
          customPermille:(int)customPermille
                   index:(NSInteger)index okCount:(NSInteger)okCount skipCount:(NSInteger)skipCount {
    if (self.batchCancelled) {
        self.batchRunning = NO;
        [self syncToolbar];
        return;
    }
    if (index >= (NSInteger)targets.count) {
        self.batchRunning = NO;
        [self refreshRunes];
        [self showAlert:@"批量修改源晶槽位完成"
                message:[NSString stringWithFormat:@"成功 %ld 个，跳过 %ld 个。\n退出前请点右上角【保存存档】同步。",
                         (long)okCount, (long)skipCount]];
        return;
    }
    NSDictionary *r = targets[(NSUInteger)index];
    int64_t uid = [r[@"uniqueId"] longLongValue];
    self.hintLabel.text = [NSString stringWithFormat:@"批量改槽位 %ld/%lu …", (long)(index + 1), (unsigned long)targets.count];

    NSMutableDictionary<NSNumber *, NSDictionary *> *edits = [NSMutableDictionary dictionary];
    for (NSDictionary *s in r[@"slots"] ?: @[]) {
        if (![s[@"unlocked"] boolValue]) continue;
        NSNumber *sIdx = s[@"slotIndex"];
        if (!sIdx) continue;
        if (pickedSlots && ![pickedSlots containsObject:sIdx]) continue;
        int val = customPermille;
        if (useOfficialMax) {
            val = [s[@"maxValue"] intValue];
            for (NSDictionary *t in s[@"tiers"] ?: @[]) {
                if ([t[@"tierId"] intValue] == tierId) {
                    val = [t[@"max"] intValue];
                    break;
                }
            }
        }
        edits[sIdx] = @{ @"tierId": @(tierId), @"value": @(val) };
    }
    if (edits.count == 0) {
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf runRuneSlotBatch:targets pickedSlots:pickedSlots tierId:tierId useOfficialMax:useOfficialMax
                        customPermille:customPermille index:index + 1 okCount:okCount skipCount:skipCount + 1];
        });
        return;
    }
    NSError *err = nil;
    BOOL ok = [XYZAdvanced applyRuneSlotsForUniqueID:uid slotEdits:edits error:&err];
    if (!ok) {
        self.batchRunning = NO;
        [self refreshRunes];
        BOOL unconf = [err.userInfo[@"XYZUnconfirmed"] boolValue];
        [self showAlert:(unconf ? @"批量改槽位中断（结果未确认）" : @"批量改槽位中断")
                message:[NSString stringWithFormat:@"此前成功 %ld 个（跳过 %ld 个）；第 %ld 个（%@）失败：%@",
                         (long)okCount, (long)skipCount, (long)(index + 1), r[@"name"] ?: @"源晶",
                         err.localizedDescription ?: @"未知错误"]];
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf runRuneSlotBatch:targets pickedSlots:pickedSlots tierId:tierId useOfficialMax:useOfficialMax
                    customPermille:customPermille index:index + 1 okCount:okCount + 1 skipCount:skipCount];
    });
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.filteredRunes.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    XYZRuneCardCell *cell = [tableView dequeueReusableCellWithIdentifier:@"rcell"];
    if (!cell) cell = [[XYZRuneCardCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"rcell"];
    NSDictionary *r = self.filteredRunes[(NSUInteger)indexPath.row];
    NSNumber *uid = r[@"uniqueId"];
    [cell configureWithRune:r batch:self.batchMode selected:[self.selectedUIDs containsObject:uid]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.batchRunning) return;
    NSDictionary *r = self.filteredRunes[(NSUInteger)indexPath.row];
    if (self.batchMode) {
        if ([r[@"quality"] intValue] < 2 || [r[@"uniqueId"] longLongValue] <= 0) return;
        NSNumber *uid = r[@"uniqueId"];
        if ([self.selectedUIDs containsObject:uid]) [self.selectedUIDs removeObject:uid];
        else [self.selectedUIDs addObject:uid];
        [self syncToolbar];
        [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        return;
    }
    XYZRuneEditViewController *evc = [XYZRuneEditViewController new];
    evc.uniqueID = [r[@"uniqueId"] longLongValue];
    evc.rune = r;
    __weak typeof(self) weakSelf = self;
    evc.onChanged = ^{ [weakSelf refreshRunes]; };
    [self.navigationController pushViewController:evc animated:YES];
}

@end

#pragma mark - Features (split layout v40.0.103)

static NSArray<NSString *> *XYZFeatureCategoryTitles(void) {
    return @[ @"角色", @"玩家", @"关卡", @"战斗", @"宝库", @"徽章", @"装备", @"皮肤", @"卡牌", @"变身器", @"源晶", @"工具" ];
}

static NSArray<NSString *> *XYZFeatureCategorySymbols(void) {
    return @[ @"person.2.fill", @"person.crop.circle.fill", @"map.fill", @"bolt.fill",
              @"building.columns.fill", @"rosette", @"shield.lefthalf.filled",
              @"paintpalette.fill", @"rectangle.stack.fill", @"sparkles", @"diamond.fill", @"wrench.and.screwdriver.fill" ];
}

static NSArray<NSString *> *XYZFeatureCategorySubtitles(void) {
    return @[ @"点按角色单独修改；开启批量后可多选设置等级 / 星级 / 进阶 / 训练 / 羁绊",
              @"玩家本人等级、名称与宇宙警备队数据",
              @"主线进度与当前难度星级",
              @"战斗内快捷操作",
              @"宝库设施一键满级",
              @"全部徽章一键满级",
              @"未穿戴装备单项 / 批量改等级与全槽词条",
              @"皮肤获取 / 升星 / 强制上阵 / 撤销（全支持批量）",
              @"卡牌单槽 / 批量一键6词条 / 批量转闪卡 / 批量升红",
              @"背包变身器批量一键 6 星 / 批量改 2-5 号槽位 / 批量改主动技能",
              @"背包源晶批量一键无暇 / 9 级 / 批量改主属性与无暇槽位",
              @"开关、操作日志与诊断" ];
}

static NSString *XYZRoleKey(NSDictionary *role) {
    return [NSString stringWithFormat:@"%@", role[@"id"] ?: @""];
}

@interface XYZFeaturesViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) NSArray<NSDictionary *> *roles;
@property (nonatomic, strong) NSArray<NSDictionary *> *filteredRoles;
@property (nonatomic, copy) NSString *status;
@property (nonatomic, copy) NSString *searchText;
@property (nonatomic, assign) NSInteger selectedCategory;
@property (nonatomic, assign) BOOL roleBatchMode;
@property (nonatomic, assign) BOOL roleBatchRunning;
@property (nonatomic, strong) NSMutableSet<NSString *> *selectedRoleIDs;

@property (nonatomic, strong) UIView *sidebar;
@property (nonatomic, strong) NSMutableArray<XYZSidebarButton *> *sidebarButtons;
@property (nonatomic, strong) UIView *rightPane;
@property (nonatomic, strong) UILabel *categoryTitleLabel;
@property (nonatomic, strong) UILabel *categorySubtitleLabel;
@property (nonatomic, strong) UIView *roleToolbar;
@property (nonatomic, strong) UIButton *allRolesButton;
@property (nonatomic, strong) UIButton *tiesButton;
@property (nonatomic, strong) UIButton *batchToggleButton;
@property (nonatomic, strong) UIButton *refreshRolesButton;
@property (nonatomic, strong) UITextField *roleSearchField;
@property (nonatomic, strong) UILabel *roleHintLabel;
@property (nonatomic, strong) UIButton *selectAllButton;
@property (nonatomic, strong) UIStackView *batchActionRow;
@property (nonatomic, strong) UIButton *batchApplyButton;
@property (nonatomic, strong) UIButton *batchRoleActionButton;
@property (nonatomic, strong) UIButton *batchTiesButton;
@property (nonatomic, strong) UITableView *roleTable;
@property (nonatomic, strong) UIScrollView *cardsScroll;
@property (nonatomic, strong) UIStackView *cardsStack;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UISwitch *filterSwitch;
@property (nonatomic, strong) UISwitch *popupSwitch;

- (void)buildSidebar;
- (void)buildRightPane;
- (void)buildRoleToolbar;
- (void)selectCategory:(NSInteger)category;
- (void)categoryTapped:(UIButton *)sender;
- (void)refreshCurrentCategory;
- (void)rebuildCardsForCategory;
- (void)buildToolsCards;
- (void)clearArrangeStack:(UIStackView *)stack;
- (UIView *)actionCardWithTitle:(NSString *)title subtitle:(NSString *)subtitle symbol:(NSString *)symbol
                    buttonTitle:(NSString *)buttonTitle action:(SEL)action;
- (UIView *)switchCardWithTitle:(NSString *)title subtitle:(NSString *)subtitle on:(BOOL)on
                         action:(SEL)action outSwitch:(UISwitch **)outSwitch;
- (void)refreshRoles;
- (void)reloadRolesWithSuccessStatus:(NSString *)successStatus;
- (void)applyRoleFilter;
- (void)roleSearchChanged:(UITextField *)field;
- (void)updateRoleToolbarState;
- (void)updateStatusLabel;
- (void)batchToggleTapped;
- (void)selectAllTapped;
- (void)batchApplyTapped;
- (void)batchRoleActionTapped;
- (void)runRoleBatch:(NSArray<NSDictionary *> *)targets level:(int)level star:(int)star
               index:(NSInteger)index okCount:(NSInteger)okCount;
- (void)runRoleActionBatch:(NSArray<NSDictionary *> *)targets action:(NSString *)action route:(int)route
                     label:(NSString *)label index:(NSInteger)index okCount:(NSInteger)okCount skipCount:(NSInteger)skipCount;
- (void)filterSwitchChanged:(UISwitch *)sw;
- (void)popupSwitchChanged:(UISwitch *)sw;
- (void)clearTraceLogTapped;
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
- (void)showSkinList;
- (void)showCardList;
- (void)showCardDiagnostics;
- (void)showRoleTiesWithSelectedIDs:(NSSet<NSString *> *)selectedIDs;
- (void)tiesButtonTapped;
- (void)batchTiesTapped;
- (void)showTiesDiagnostics;
- (void)showCloudUpload;
- (void)showCloudUploadDiagnostics;
- (void)showFeatureDiagnostics;
- (void)confirmMaxTreasury;
- (void)promptBadgeLevel;
- (void)confirmMaxBadges;
- (void)confirmMaxEquipment;
- (void)showEquipmentList;
- (void)promptGuard;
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
    self.edgesForExtendedLayout = UIRectEdgeNone;
    XYZGlassInstallBackdrop(self);
    self.roles = @[];
    self.filteredRoles = @[];
    self.status = @"读取中…";
    self.searchText = @"";
    self.selectedRoleIDs = [NSMutableSet set];
    self.sidebarButtons = [NSMutableArray array];
    self.selectedCategory = 0;

    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStylePlain
                                        target:self action:@selector(closeTapped)];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"保存存档" style:UIBarButtonItemStyleDone
                                        target:self action:@selector(showCloudUpload)];

    [self buildSidebar];
    [self buildRightPane];
    [self selectCategory:0];
    [self refreshRoles];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    CGFloat topInset = self.view.safeAreaInsets.top;
    CGFloat bottomInset = self.view.safeAreaInsets.bottom;
    CGFloat contentHeight = MAX(0, height - topInset - bottomInset);
    CGFloat leftWidth = MIN(180, MAX(108, floor(width * 0.29)));
    if (self.sidebar) self.sidebar.frame = CGRectMake(0, topInset, leftWidth, contentHeight);
    if (self.rightPane) self.rightPane.frame = CGRectMake(leftWidth + 1, topInset, width - leftWidth - 1, contentHeight);
}

- (void)closeTapped {
    if (self.roleBatchRunning) {
        [self alertTitle:@"正在批量修改角色" message:@"批量修改进行中，请等待完成后再关闭。"];
        return;
    }
    XYZTraceC("ui: features closed");
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - Layout build

- (void)buildSidebar {
    self.sidebar = XYZGlassMakePane(YES);

    UILabel *heading = XYZUIMakeLabel(@"功能分类", [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold], XYZUISubColor());
    heading.numberOfLines = 1;
    UILabel *ver = XYZUIMakeLabel([NSString stringWithFormat:@"OX %@", kOXVersionString],
                                  [UIFont systemFontOfSize:10], [UIColor tertiaryLabelColor]);
    ver.numberOfLines = 1;

    UIScrollView *scroll = [UIScrollView new];
    scroll.showsVerticalScrollIndicator = NO;
    scroll.alwaysBounceVertical = YES;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;

    UIStackView *stack = [[UIStackView alloc] initWithFrame:CGRectZero];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 3;
    stack.translatesAutoresizingMaskIntoConstraints = NO;

    NSArray<NSString *> *titles = XYZFeatureCategoryTitles();
    NSArray<NSString *> *symbols = XYZFeatureCategorySymbols();
    for (NSUInteger i = 0; i < titles.count; i++) {
        XYZSidebarButton *b = [[XYZSidebarButton alloc] initWithTitle:titles[i] symbol:symbols[i]];
        b.tag = (NSInteger)i;
        [b addTarget:self action:@selector(categoryTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.sidebarButtons addObject:b];
        [stack addArrangedSubview:b];
    }

    [self.sidebar addSubview:heading];
    [self.sidebar addSubview:ver];
    [self.sidebar addSubview:scroll];
    [scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [heading.topAnchor constraintEqualToAnchor:self.sidebar.topAnchor constant:12],
        [heading.leadingAnchor constraintEqualToAnchor:self.sidebar.leadingAnchor constant:12],
        [heading.trailingAnchor constraintLessThanOrEqualToAnchor:self.sidebar.trailingAnchor constant:-8],
        [ver.topAnchor constraintEqualToAnchor:heading.bottomAnchor constant:2],
        [ver.leadingAnchor constraintEqualToAnchor:heading.leadingAnchor],
        [ver.trailingAnchor constraintLessThanOrEqualToAnchor:self.sidebar.trailingAnchor constant:-8],
        [scroll.topAnchor constraintEqualToAnchor:ver.bottomAnchor constant:8],
        [scroll.leadingAnchor constraintEqualToAnchor:self.sidebar.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.sidebar.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.sidebar.bottomAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:2],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:6],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-6],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-12],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-12],
    ]];
    [self.view addSubview:self.sidebar];
}

- (void)buildRoleToolbar {
    self.roleToolbar = XYZUIMakeCard();

    self.allRolesButton = XYZUIMakeFilledButton(@"全部 100 级 / 6 星");
    self.allRolesButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [self.allRolesButton addTarget:self action:@selector(confirmAllRoles) forControlEvents:UIControlEventTouchUpInside];

    self.tiesButton = XYZUIMakeSoftButton(@"羁绊", XYZUIAccentColor());
    [self.tiesButton.widthAnchor constraintEqualToConstant:52].active = YES;
    [self.tiesButton addTarget:self action:@selector(tiesButtonTapped) forControlEvents:UIControlEventTouchUpInside];

    self.batchToggleButton = XYZUIMakeSoftButton(@"批量", XYZUIAccentColor());
    [self.batchToggleButton.widthAnchor constraintEqualToConstant:52].active = YES;
    [self.batchToggleButton addTarget:self action:@selector(batchToggleTapped) forControlEvents:UIControlEventTouchUpInside];

    self.refreshRolesButton = XYZUIMakeIconButton(@"arrow.clockwise", @"刷新");
    [self.refreshRolesButton addTarget:self action:@selector(refreshRoles) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *row1 = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.allRolesButton, self.tiesButton, self.batchToggleButton, self.refreshRolesButton
    ]];
    row1.axis = UILayoutConstraintAxisHorizontal;
    row1.spacing = 6;
    row1.alignment = UIStackViewAlignmentCenter;

    self.roleSearchField = [UITextField new];
    self.roleSearchField.placeholder = @"搜索角色名称或编号";
    self.roleSearchField.font = [UIFont systemFontOfSize:13];
    self.roleSearchField.textColor = XYZUIInkColor();
    XYZGlassStyleTextField(self.roleSearchField, 10);
    self.roleSearchField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.roleSearchField.returnKeyType = UIReturnKeySearch;
    self.roleSearchField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.roleSearchField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.roleSearchField.translatesAutoresizingMaskIntoConstraints = NO;
    [self.roleSearchField.heightAnchor constraintEqualToConstant:34].active = YES;
    UIView *pad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 34)];
    self.roleSearchField.leftView = pad;
    self.roleSearchField.leftViewMode = UITextFieldViewModeAlways;
    [self.roleSearchField addTarget:self action:@selector(roleSearchChanged:) forControlEvents:UIControlEventEditingChanged];

    self.roleHintLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:11], XYZUISubColor());
    self.roleHintLabel.numberOfLines = 1;
    self.roleHintLabel.adjustsFontSizeToFitWidth = YES;
    self.roleHintLabel.minimumScaleFactor = 0.82f;
    [self.roleHintLabel setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [self.roleHintLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    self.selectAllButton = XYZUIMakeSmallSoftButton(@"全选", XYZUIAccentColor());
    [self.selectAllButton addTarget:self action:@selector(selectAllTapped) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *row3 = [[UIStackView alloc] initWithArrangedSubviews:@[self.roleHintLabel, self.selectAllButton]];
    row3.axis = UILayoutConstraintAxisHorizontal;
    row3.spacing = 6;
    row3.alignment = UIStackViewAlignmentCenter;

    self.batchApplyButton = XYZUIMakeFilledButton(@"等级/星级");
    self.batchApplyButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [self.batchApplyButton addTarget:self action:@selector(batchApplyTapped) forControlEvents:UIControlEventTouchUpInside];

    self.batchRoleActionButton = XYZUIMakeSoftButton(@"进阶/训练", [UIColor systemOrangeColor]);
    self.batchRoleActionButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [self.batchRoleActionButton addTarget:self action:@selector(batchRoleActionTapped) forControlEvents:UIControlEventTouchUpInside];

    self.batchTiesButton = XYZUIMakeSoftButton(@"批量羁绊", XYZUIAccentColor());
    self.batchTiesButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [self.batchTiesButton addTarget:self action:@selector(batchTiesTapped) forControlEvents:UIControlEventTouchUpInside];

    self.batchActionRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.batchApplyButton, self.batchRoleActionButton, self.batchTiesButton]];
    self.batchActionRow.axis = UILayoutConstraintAxisHorizontal;
    self.batchActionRow.spacing = 6;
    self.batchActionRow.distribution = UIStackViewDistributionFillEqually;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[row1, self.roleSearchField, row3, self.batchActionRow]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    stack.translatesAutoresizingMaskIntoConstraints = NO;

    [self.roleToolbar addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:self.roleToolbar.topAnchor constant:10],
        [stack.leadingAnchor constraintEqualToAnchor:self.roleToolbar.leadingAnchor constant:10],
        [stack.trailingAnchor constraintEqualToAnchor:self.roleToolbar.trailingAnchor constant:-10],
        [stack.bottomAnchor constraintEqualToAnchor:self.roleToolbar.bottomAnchor constant:-10],
    ]];
}

- (void)buildRightPane {
    self.rightPane = [UIView new];
    self.rightPane.backgroundColor = [UIColor clearColor];

    self.categoryTitleLabel = XYZUIMakeLabel(@"", XYZGlassRoundedFont(21, UIFontWeightBold), XYZUIInkColor());
    self.categoryTitleLabel.numberOfLines = 1;
    self.categorySubtitleLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:12], XYZUISubColor());
    self.categorySubtitleLabel.numberOfLines = 2;
    [self.rightPane addSubview:self.categoryTitleLabel];
    [self.rightPane addSubview:self.categorySubtitleLabel];

    [self buildRoleToolbar];
    [self.rightPane addSubview:self.roleToolbar];

    self.roleTable = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.roleTable.dataSource = self;
    self.roleTable.delegate = self;
    self.roleTable.backgroundColor = [UIColor clearColor];
    self.roleTable.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.roleTable.rowHeight = 64;
    self.roleTable.tableFooterView = [UIView new];
    self.roleTable.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.roleTable.translatesAutoresizingMaskIntoConstraints = NO;
    [self.rightPane addSubview:self.roleTable];

    self.cardsScroll = [UIScrollView new];
    self.cardsScroll.alwaysBounceVertical = YES;
    self.cardsScroll.showsVerticalScrollIndicator = YES;
    self.cardsScroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.cardsScroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.rightPane addSubview:self.cardsScroll];

    self.cardsStack = [[UIStackView alloc] initWithFrame:CGRectZero];
    self.cardsStack.axis = UILayoutConstraintAxisVertical;
    self.cardsStack.spacing = 10;
    self.cardsStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.cardsScroll addSubview:self.cardsStack];

    self.statusLabel = XYZUIMakeLabel(@"", [UIFont systemFontOfSize:11], XYZUISubColor());
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.numberOfLines = 2;
    [self.rightPane addSubview:self.statusLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.categoryTitleLabel.topAnchor constraintEqualToAnchor:self.rightPane.topAnchor constant:12],
        [self.categoryTitleLabel.leadingAnchor constraintEqualToAnchor:self.rightPane.leadingAnchor constant:14],
        [self.categoryTitleLabel.trailingAnchor constraintEqualToAnchor:self.rightPane.trailingAnchor constant:-14],
        [self.categorySubtitleLabel.topAnchor constraintEqualToAnchor:self.categoryTitleLabel.bottomAnchor constant:2],
        [self.categorySubtitleLabel.leadingAnchor constraintEqualToAnchor:self.rightPane.leadingAnchor constant:14],
        [self.categorySubtitleLabel.trailingAnchor constraintEqualToAnchor:self.rightPane.trailingAnchor constant:-14],

        [self.roleToolbar.topAnchor constraintEqualToAnchor:self.categorySubtitleLabel.bottomAnchor constant:8],
        [self.roleToolbar.leadingAnchor constraintEqualToAnchor:self.rightPane.leadingAnchor constant:12],
        [self.roleToolbar.trailingAnchor constraintEqualToAnchor:self.rightPane.trailingAnchor constant:-12],
        [self.roleTable.topAnchor constraintEqualToAnchor:self.roleToolbar.bottomAnchor constant:4],
        [self.roleTable.leadingAnchor constraintEqualToAnchor:self.rightPane.leadingAnchor],
        [self.roleTable.trailingAnchor constraintEqualToAnchor:self.rightPane.trailingAnchor],
        [self.roleTable.bottomAnchor constraintEqualToAnchor:self.statusLabel.topAnchor constant:-2],

        [self.cardsScroll.topAnchor constraintEqualToAnchor:self.categorySubtitleLabel.bottomAnchor constant:8],
        [self.cardsScroll.leadingAnchor constraintEqualToAnchor:self.rightPane.leadingAnchor],
        [self.cardsScroll.trailingAnchor constraintEqualToAnchor:self.rightPane.trailingAnchor],
        [self.cardsScroll.bottomAnchor constraintEqualToAnchor:self.statusLabel.topAnchor constant:-4],
        [self.cardsStack.topAnchor constraintEqualToAnchor:self.cardsScroll.contentLayoutGuide.topAnchor constant:10],
        [self.cardsStack.leadingAnchor constraintEqualToAnchor:self.cardsScroll.contentLayoutGuide.leadingAnchor constant:12],
        [self.cardsStack.trailingAnchor constraintEqualToAnchor:self.cardsScroll.contentLayoutGuide.trailingAnchor constant:-12],
        [self.cardsStack.bottomAnchor constraintEqualToAnchor:self.cardsScroll.contentLayoutGuide.bottomAnchor constant:-12],
        [self.cardsStack.widthAnchor constraintEqualToAnchor:self.cardsScroll.frameLayoutGuide.widthAnchor constant:-24],

        [self.statusLabel.leadingAnchor constraintEqualToAnchor:self.rightPane.leadingAnchor constant:12],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:self.rightPane.trailingAnchor constant:-12],
        [self.statusLabel.bottomAnchor constraintEqualToAnchor:self.rightPane.bottomAnchor constant:-6],
    ]];

    [self.view addSubview:self.rightPane];
}

#pragma mark - Category switching

- (void)selectCategory:(NSInteger)category {
    if (category < 0 || category >= (NSInteger)XYZFeatureCategoryTitles().count) return;
    if (self.roleBatchRunning) return;
    self.selectedCategory = category;
    for (NSUInteger i = 0; i < self.sidebarButtons.count; i++) {
        [self.sidebarButtons[i] setActive:((NSInteger)i == category)];
    }
    [self refreshCurrentCategory];
}

- (void)categoryTapped:(UIButton *)sender {
    [self selectCategory:sender.tag];
}

- (void)refreshCurrentCategory {
    NSArray<NSString *> *titles = XYZFeatureCategoryTitles();
    NSArray<NSString *> *subs = XYZFeatureCategorySubtitles();
    NSInteger c = self.selectedCategory;
    if (c >= 0 && c < (NSInteger)titles.count) {
        self.categoryTitleLabel.text = titles[(NSUInteger)c];
        self.categorySubtitleLabel.text = subs[(NSUInteger)c];
    }
    BOOL isRoles = (c == 0);
    self.roleToolbar.hidden = !isRoles;
    self.roleTable.hidden = !isRoles;
    self.cardsScroll.hidden = isRoles;
    if (isRoles) {
        [self applyRoleFilter];
        [self updateRoleToolbarState];
        [self.roleTable reloadData];
    } else {
        [self rebuildCardsForCategory];
    }
    [self updateStatusLabel];
}

- (void)updateStatusLabel {
    self.statusLabel.text = self.status ?: @"";
}

- (void)clearArrangeStack:(UIStackView *)stack {
    for (UIView *v in stack.arrangedSubviews) {
        [stack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
}

- (void)rebuildCardsForCategory {
    [self clearArrangeStack:self.cardsStack];
    self.filterSwitch = nil;
    self.popupSwitch = nil;
    switch (self.selectedCategory) {
        case 1: { // 玩家
            [self buildPlayerCards];
            break;
        }
        case 2: { // 关卡
            [self.cardsStack addArrangedSubview:[self actionCardWithTitle:@"解锁全部主线关卡"
                                                                 subtitle:@"把主线进度上限设到最大；修改后请重启游戏生效"
                                                                   symbol:@"map.fill"
                                                              buttonTitle:@"解锁全部关卡"
                                                                   action:@selector(confirmUnlockStages)]];
            [self.cardsStack addArrangedSubview:[self actionCardWithTitle:@"关卡三星"
                                                                 subtitle:@"当前难度（先在游戏切到普通 / 困难 / 噩梦并打开选关页）已有章节设为 3 星并保存；不修改通关进度"
                                                                   symbol:@"star.fill"
                                                              buttonTitle:@"设为三星"
                                                                   action:@selector(confirmStageStars)]];
            break;
        }
        case 3: { // 战斗
            [self.cardsStack addArrangedSubview:[self actionCardWithTitle:@"直接胜利"
                                                                 subtitle:@"仅限普通主线单机战斗；对正在进行的战斗调用游戏 GameWin()"
                                                                   symbol:@"bolt.fill"
                                                              buttonTitle:@"执行直接胜利"
                                                                   action:@selector(confirmDirectWin)]];
            [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"PVP 刷分（已暂时下架）",
                                                                  @"功能暂时下架，入口保留；不会发出任何请求",
                                                                  @"flag.slash", YES, self, @selector(promptPVP))];
            break;
        }
        case 4: { // 宝库
            [self.cardsStack addArrangedSubview:[self actionCardWithTitle:@"宝库一键满级"
                                                                 subtitle:@"把所有宝库设施升到当前等级上限"
                                                                   symbol:@"building.columns.fill"
                                                              buttonTitle:@"一键满级"
                                                                   action:@selector(confirmMaxTreasury)]];
            break;
        }
        case 5: { // 徽章
            [self.cardsStack addArrangedSubview:[self actionCardWithTitle:@"徽章一键满级"
                                                                 subtitle:@"全部徽章升到 12 级"
                                                                   symbol:@"rosette"
                                                              buttonTitle:@"一键满级"
                                                                   action:@selector(confirmMaxBadges)]];
            break;
        }
        case 6: { // 装备
            [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"装备列表",
                                                                  @"未穿戴装备单件编辑 / 批量改等级与满级 / 批量改全槽词条",
                                                                  @"shield.lefthalf.filled", NO, self, @selector(showEquipmentList))];
            break;
        }
        case 7: { // 皮肤
            [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"皮肤列表",
                                                                  @"单项与批量：获取 / 升星 / 强制上阵 / 取消获取",
                                                                  @"paintpalette.fill", NO, self, @selector(showSkinList))];
            break;
        }
        case 8: { // 卡牌
            [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"卡牌列表",
                                                                  @"单槽 / 批量一键6词条 / 批量转闪卡 / 批量升红（真实存档）",
                                                                  @"rectangle.stack.fill", NO, self, @selector(showCardList))];
            break;
        }
        case 9: { // 变身器
            [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"背包变身器",
                                                                  @"批量一键 6 星 / 批量改 2-5 号槽位 / 批量改主动技能",
                                                                  @"sparkles", NO, self, @selector(showZecterList))];
            break;
        }
        case 10: { // 源晶
            [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"背包源晶",
                                                                  @"批量一键无暇 / 9 级 / 批量改主属性 / 批量改无暇槽位",
                                                                  @"diamond.fill", NO, self, @selector(showRuneList))];
            break;
        }
        case 11: { // 工具
            [self buildToolsCards];
            break;
        }
        default:
            break;
    }
}

- (void)buildPlayerCards {
    NSDictionary *info = [XYZAdvanced loadPlayerInfo];
    UIView *summary = XYZUIMakeCard();
    UIImageView *icon = XYZUIMakeIcon(@"person.crop.circle.fill", XYZUIAccentColor(), 16);
    UILabel *title = XYZUIMakeLabel(@"当前玩家信息", [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold], XYZUIInkColor());
    UIButton *refreshBtn = XYZUIMakeSmallSoftButton(@"刷新", XYZUIAccentColor());
    [refreshBtn addTarget:self action:@selector(refreshPlayerInfoTapped) forControlEvents:UIControlEventTouchUpInside];

    NSString *detailText = nil;
    if (info) {
        NSString *pName = [info[@"name"] isKindOfClass:[NSString class]] ? info[@"name"] : @"";
        int lv = [info[@"level"] intValue];
        int maxLv = [info[@"maxLevel"] intValue];
        int degL = [info[@"degreeLevel"] intValue];
        int degN = [info[@"degreeNumber"] intValue];
        BOOL locked = [info[@"locked"] boolValue];
        NSString *lvStr = (maxLv > 0)
            ? [NSString stringWithFormat:@"Lv.%d（表上限参考 %d）", lv, maxLv]
            : [NSString stringWithFormat:@"Lv.%d", lv];
        detailText = [NSString stringWithFormat:@"名称：%@\n玩家等级：%@\n宇宙警备队：Lv.%d · 贡献 %d%@",
                      pName.length ? pName : @"（未读取）", lvStr, degL, degN,
                      locked ? @"\n⚠ 账号数据域已锁定，请重启游戏后核对" : @""];
    } else {
        detailText = @"尚未读取到玩家数据（请先进入游戏主界面后点右上角刷新）";
    }
    UILabel *detail = XYZUIMakeLabel(detailText, [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular], XYZUISubColor());
    detail.numberOfLines = 0;

    [summary addSubview:icon];
    [summary addSubview:title];
    [summary addSubview:refreshBtn];
    [summary addSubview:detail];
    [NSLayoutConstraint activateConstraints:@[
        [icon.leadingAnchor constraintEqualToAnchor:summary.leadingAnchor constant:12],
        [icon.topAnchor constraintEqualToAnchor:summary.topAnchor constant:13],
        [icon.widthAnchor constraintEqualToConstant:22],
        [icon.heightAnchor constraintEqualToConstant:22],
        [title.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:8],
        [title.centerYAnchor constraintEqualToAnchor:icon.centerYAnchor],
        [refreshBtn.trailingAnchor constraintEqualToAnchor:summary.trailingAnchor constant:-12],
        [refreshBtn.centerYAnchor constraintEqualToAnchor:icon.centerYAnchor],
        [title.trailingAnchor constraintLessThanOrEqualToAnchor:refreshBtn.leadingAnchor constant:-8],
        [detail.leadingAnchor constraintEqualToAnchor:summary.leadingAnchor constant:12],
        [detail.trailingAnchor constraintEqualToAnchor:summary.trailingAnchor constant:-12],
        [detail.topAnchor constraintEqualToAnchor:icon.bottomAnchor constant:8],
        [detail.bottomAnchor constraintEqualToAnchor:summary.bottomAnchor constant:-12],
    ]];
    [self.cardsStack addArrangedSubview:summary];

    // 玩家本人等级卡片（自定义 + 常用快捷预设）
    UIView *lvCard = XYZUIMakeCard();
    UIImageView *lvIcon = XYZUIMakeIcon(@"arrow.up.circle.fill", XYZUIAccentColor(), 15);
    UILabel *lvTitle = XYZUIMakeLabel(@"修改玩家本人等级", [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold], XYZUIInkColor());
    UILabel *lvSub = XYZUIMakeLabel(@"支持 1..2147483647 任意正整数（允许升降级）；写前自动备份，调用 SavePlayerData 本地保存并回读核验。",
                                    [UIFont systemFontOfSize:12], XYZUISubColor());
    UIButton *customBtn = XYZUIMakeFilledButton(@"自定义设置玩家等级");
    [customBtn addTarget:self action:@selector(promptPlayerLevel) forControlEvents:UIControlEventTouchUpInside];

    UIButton *p40 = XYZUIMakeSoftButton(@"设为 40 级", XYZUIAccentColor());
    p40.tag = 40;
    [p40 addTarget:self action:@selector(quickPlayerLevelTapped:) forControlEvents:UIControlEventTouchUpInside];
    UIButton *p60 = XYZUIMakeSoftButton(@"设为 60 级", XYZUIAccentColor());
    p60.tag = 60;
    [p60 addTarget:self action:@selector(quickPlayerLevelTapped:) forControlEvents:UIControlEventTouchUpInside];
    UIButton *p100 = XYZUIMakeSoftButton(@"设为 100 级", XYZUIAccentColor());
    p100.tag = 100;
    [p100 addTarget:self action:@selector(quickPlayerLevelTapped:) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *presetRow = [[UIStackView alloc] initWithArrangedSubviews:@[p40, p60, p100]];
    presetRow.axis = UILayoutConstraintAxisHorizontal;
    presetRow.spacing = 8;
    presetRow.distribution = UIStackViewDistributionFillEqually;
    presetRow.translatesAutoresizingMaskIntoConstraints = NO;

    [lvCard addSubview:lvIcon];
    [lvCard addSubview:lvTitle];
    [lvCard addSubview:lvSub];
    [lvCard addSubview:customBtn];
    [lvCard addSubview:presetRow];
    [NSLayoutConstraint activateConstraints:@[
        [lvIcon.leadingAnchor constraintEqualToAnchor:lvCard.leadingAnchor constant:12],
        [lvIcon.topAnchor constraintEqualToAnchor:lvCard.topAnchor constant:13],
        [lvIcon.widthAnchor constraintEqualToConstant:22],
        [lvIcon.heightAnchor constraintEqualToConstant:22],
        [lvTitle.leadingAnchor constraintEqualToAnchor:lvIcon.trailingAnchor constant:10],
        [lvTitle.centerYAnchor constraintEqualToAnchor:lvIcon.centerYAnchor],
        [lvTitle.trailingAnchor constraintLessThanOrEqualToAnchor:lvCard.trailingAnchor constant:-12],
        [lvSub.leadingAnchor constraintEqualToAnchor:lvCard.leadingAnchor constant:12],
        [lvSub.trailingAnchor constraintEqualToAnchor:lvCard.trailingAnchor constant:-12],
        [lvSub.topAnchor constraintEqualToAnchor:lvTitle.bottomAnchor constant:5],
        [customBtn.leadingAnchor constraintEqualToAnchor:lvCard.leadingAnchor constant:12],
        [customBtn.trailingAnchor constraintEqualToAnchor:lvCard.trailingAnchor constant:-12],
        [customBtn.topAnchor constraintEqualToAnchor:lvSub.bottomAnchor constant:10],
        [presetRow.leadingAnchor constraintEqualToAnchor:lvCard.leadingAnchor constant:12],
        [presetRow.trailingAnchor constraintEqualToAnchor:lvCard.trailingAnchor constant:-12],
        [presetRow.topAnchor constraintEqualToAnchor:customBtn.bottomAnchor constant:8],
        [presetRow.bottomAnchor constraintEqualToAnchor:lvCard.bottomAnchor constant:-12],
    ]];
    [self.cardsStack addArrangedSubview:lvCard];

    [self.cardsStack addArrangedSubview:[self actionCardWithTitle:@"原生一键升至 40 级"
                                                         subtitle:@"调用游戏原生 40 级升级接口并保存；当前 ≥40 级自动跳过不降级；适合低等级账号触发系统解锁"
                                                           symbol:@"bolt.circle.fill"
                                                      buttonTitle:@"原生升至 40 级"
                                                           action:@selector(confirmLevelUp40)]];
    [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"修改玩家名称", @"参考 SavePlayerName",
                                                          @"pencil", NO, self, @selector(promptRename))];
    [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"修改宇宙警备队数据",
                                                          @"警备队等级 1..2147483647 / 贡献 0..2147483647；账号级单次执行",
                                                          @"shield.lefthalf.filled", NO, self, @selector(promptGuard))];
}

- (void)refreshPlayerInfoTapped {
    [self rebuildCardsForCategory];
    NSDictionary *info = [XYZAdvanced loadPlayerInfo];
    self.status = info ? [NSString stringWithFormat:@"已刷新玩家信息：Lv.%d", [info[@"level"] intValue]]
                       : @"未能读取玩家信息，请先进入游戏主界面";
    [self updateStatusLabel];
}

- (void)buildToolsCards {
    [self.cardsStack addArrangedSubview:XYZUIMakeSectionLabel(@"存档保存与云上传")];
    [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"保存并上传存档（41.0.0）",
                                                          @"修改完羁绊 / 训练 / 卡牌 / 装备后点此同步到服务器，成功后再杀后台重开",
                                                          @"icloud.and.arrow.up.fill", NO, self, @selector(showCloudUpload))];
    [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"存档保存诊断（只读）",
                                                          @"检查云同步客户端 / 本地存档管理器 / 偏好落盘状态",
                                                          @"externaldrive.badge.checkmark", NO, self, @selector(showCloudUploadDiagnostics))];

    [self.cardsStack addArrangedSubview:XYZUIMakeSectionLabel(@"开关")];

    UISwitch *fs = nil;
    UIView *filterCard = [self switchCardWithTitle:@"过异常"
                                           subtitle:[XYZRequestFilter statusSummary]
                                                 on:[XYZRequestFilter isEnabled]
                                             action:@selector(filterSwitchChanged:)
                                          outSwitch:&fs];
    self.filterSwitch = fs;
    [self.cardsStack addArrangedSubview:filterCard];

    BOOL popupOn = [XYZAdvanced isPopupGuardEnabled];
    NSString *popupSt = [XYZAdvanced popupGuardStatusSummary];
    if (!popupOn && [popupSt isEqualToString:@"已关闭"]) {
        popupSt = @"清空弹窗回调；可能影响普通确认 / 取消弹窗";
    }
    UISwitch *ps = nil;
    UIView *popupCard = [self switchCardWithTitle:@"弹窗处理"
                                          subtitle:popupSt
                                                on:popupOn
                                            action:@selector(popupSwitchChanged:)
                                         outSwitch:&ps];
    self.popupSwitch = ps;
    [self.cardsStack addArrangedSubview:popupCard];

    [self.cardsStack addArrangedSubview:XYZUIMakeSectionLabel(@"日志与诊断")];
    [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"查看操作日志", @"逐步执行日志",
                                                          @"doc.text", NO, self, @selector(showTraceLog))];
    [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"清空操作日志", @"清除当前操作日志文件内容",
                                                          @"trash", NO, self, @selector(clearTraceLogTapped))];
    [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"查看诊断信息", @"IL2CPP / 数据结构诊断",
                                                          @"stethoscope", NO, self, @selector(showDiagnostics))];
    [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"新功能诊断（只读）",
                                                          @"关卡 / 觉醒 / 训练 / 皮肤 / 账号接口摘要，失败时先发这段",
                                                          @"waveform.path.ecg", NO, self, @selector(showFeatureDiagnostics))];
    [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"卡牌诊断（只读）",
                                                          @"卡牌管理器 / 模板 / 配置 / 存档 / 技能 / 线状态接口摘要",
                                                          @"rectangle.stack.fill", NO, self, @selector(showCardDiagnostics))];
    [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"羁绊诊断（只读）",
                                                          @"羁绊上限 / 角色羁绊数组 / 存档与签名核验",
                                                          @"link.circle.fill", NO, self, @selector(showTiesDiagnostics))];
    [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"变身器诊断（只读）",
                                                          @"背包变身器列表 / 模板与属性池 / 主动技能与存档预检",
                                                          @"sparkles", NO, self, @selector(showZecterDiagnostics))];
    [self.cardsStack addArrangedSubview:XYZUIMakeMenuCard(@"源晶诊断（只读）",
                                                          @"背包源晶列表 / 创建与存档签名 / 槽位重铸上限预检",
                                                          @"diamond.fill", NO, self, @selector(showRuneDiagnostics))];
}

- (UIView *)actionCardWithTitle:(NSString *)title subtitle:(NSString *)subtitle symbol:(NSString *)symbol
                    buttonTitle:(NSString *)buttonTitle action:(SEL)action {
    UIView *card = XYZUIMakeCard();
    UIImageView *icon = XYZUIMakeIcon(symbol ?: @"circle", XYZUIAccentColor(), 15);
    UILabel *t = XYZUIMakeLabel(title, [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold], XYZUIInkColor());
    t.numberOfLines = 1;
    t.lineBreakMode = NSLineBreakByTruncatingTail;
    UILabel *s = XYZUIMakeLabel(subtitle ?: @"", [UIFont systemFontOfSize:12], XYZUISubColor());
    UIButton *btn = XYZUIMakeFilledButton(buttonTitle);
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:icon];
    [card addSubview:t];
    [card addSubview:s];
    [card addSubview:btn];
    [NSLayoutConstraint activateConstraints:@[
        [icon.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [icon.topAnchor constraintEqualToAnchor:card.topAnchor constant:13],
        [icon.widthAnchor constraintEqualToConstant:22],
        [icon.heightAnchor constraintEqualToConstant:22],
        [t.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],
        [t.centerYAnchor constraintEqualToAnchor:icon.centerYAnchor],
        [t.trailingAnchor constraintLessThanOrEqualToAnchor:card.trailingAnchor constant:-12],
        [s.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [s.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:5],
        [s.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [btn.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [btn.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [btn.topAnchor constraintEqualToAnchor:s.bottomAnchor constant:10],
        [btn.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
    ]];
    return card;
}

- (UIView *)switchCardWithTitle:(NSString *)title subtitle:(NSString *)subtitle on:(BOOL)on
                         action:(SEL)action outSwitch:(UISwitch **)outSwitch {
    UIView *card = XYZUIMakeCard();
    UILabel *t = XYZUIMakeLabel(title, [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold], XYZUIInkColor());
    t.numberOfLines = 1;
    UILabel *s = XYZUIMakeLabel(subtitle ?: @"", [UIFont systemFontOfSize:11], XYZUISubColor());
    UISwitch *sw = [UISwitch new];
    sw.on = on;
    sw.onTintColor = XYZUIAccentColor();
    sw.translatesAutoresizingMaskIntoConstraints = NO;
    [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [card addSubview:t];
    [card addSubview:s];
    [card addSubview:sw];
    [NSLayoutConstraint activateConstraints:@[
        [t.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [t.topAnchor constraintEqualToAnchor:card.topAnchor constant:11],
        [t.trailingAnchor constraintLessThanOrEqualToAnchor:sw.leadingAnchor constant:-8],
        [s.leadingAnchor constraintEqualToAnchor:t.leadingAnchor],
        [s.topAnchor constraintEqualToAnchor:t.bottomAnchor constant:3],
        [s.trailingAnchor constraintLessThanOrEqualToAnchor:sw.leadingAnchor constant:-8],
        [s.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-11],
        [sw.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [sw.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
    ]];
    if (outSwitch) *outSwitch = sw;
    return card;
}

#pragma mark - Roles data / batch

- (void)refreshRoles {
    [self reloadRolesWithSuccessStatus:nil];
}

- (void)reloadRolesWithSuccessStatus:(NSString *)successStatus {
    self.status = successStatus ? @"正在刷新角色列表…" : @"读取中…";
    [self updateStatusLabel];
    [self updateRoleToolbarState];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        NSArray<NSDictionary *> *roles = [XYZAdvanced loadRoles] ?: @[];
        self.roles = roles;
        NSMutableSet<NSString *> *present = [NSMutableSet set];
        for (NSDictionary *r in roles) [present addObject:XYZRoleKey(r)];
        [self.selectedRoleIDs intersectSet:present];
        [self applyRoleFilter];
        if (!self.roleBatchRunning) {
            self.status = successStatus ?: (roles.count
                ? [NSString stringWithFormat:@"已读取 %lu 个角色", (unsigned long)roles.count]
                : @"未读取到角色（请先进入游戏主界面）");
        }
        [self updateStatusLabel];
        [self updateRoleToolbarState];
        [self.roleTable reloadData];
    });
}

- (void)applyRoleFilter {
    NSString *q = [self.searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (q.length == 0) {
        self.filteredRoles = self.roles ?: @[];
        return;
    }
    NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    NSString *lower = q.lowercaseString;
    for (NSDictionary *r in self.roles) {
        NSString *name = [NSString stringWithFormat:@"%@", r[@"name"] ?: @""];
        NSString *idText = [NSString stringWithFormat:@"%@", r[@"id"] ?: @""];
        if ([name.lowercaseString containsString:lower] || [idText hasPrefix:q] || [idText containsString:q]) {
            [out addObject:r];
        }
    }
    self.filteredRoles = out;
}

- (void)roleSearchChanged:(UITextField *)field {
    self.searchText = field.text ?: @"";
    [self applyRoleFilter];
    [self updateRoleToolbarState];
    [self.roleTable reloadData];
}

- (void)updateRoleToolbarState {
    if (!self.roleToolbar) return;
    BOOL busy = self.roleBatchRunning;
    self.allRolesButton.enabled = !busy;
    self.allRolesButton.alpha = busy ? 0.45f : 1.0f;
    self.tiesButton.enabled = !busy;
    self.batchToggleButton.enabled = !busy;
    self.refreshRolesButton.enabled = !busy;
    self.roleSearchField.enabled = !busy;
    self.roleTable.userInteractionEnabled = !busy;
    self.navigationItem.leftBarButtonItem.enabled = !busy;
    for (UIButton *b in self.sidebarButtons) {
        b.userInteractionEnabled = !busy;
        b.alpha = busy ? 0.45f : 1.0f;
    }

    [self.batchToggleButton setTitle:(self.roleBatchMode ? @"完成" : @"批量") forState:UIControlStateNormal];

    NSUInteger selCount = self.selectedRoleIDs.count;
    if (self.roleBatchMode) {
        BOOL allSel = self.filteredRoles.count > 0;
        for (NSDictionary *r in self.filteredRoles) {
            if (![self.selectedRoleIDs containsObject:XYZRoleKey(r)]) { allSel = NO; break; }
        }
        [self.selectAllButton setTitle:(allSel ? @"取消全选" : @"全选") forState:UIControlStateNormal];
        self.roleHintLabel.text = (self.filteredRoles.count == self.roles.count)
            ? [NSString stringWithFormat:@"已选 %lu / %lu · 点按勾选", (unsigned long)selCount, (unsigned long)self.roles.count]
            : [NSString stringWithFormat:@"已选 %lu · 显示 %lu / %lu", (unsigned long)selCount,
               (unsigned long)self.filteredRoles.count, (unsigned long)self.roles.count];
        self.batchApplyButton.enabled = (selCount > 0) && !busy;
        self.batchApplyButton.alpha = self.batchApplyButton.enabled ? 1.0f : 0.45f;
        [self.batchApplyButton setTitle:(selCount > 0
            ? [NSString stringWithFormat:@"等级(%lu)", (unsigned long)selCount]
            : @"等级/星级") forState:UIControlStateNormal];
        self.batchRoleActionButton.enabled = (selCount > 0) && !busy;
        self.batchRoleActionButton.alpha = self.batchRoleActionButton.enabled ? 1.0f : 0.45f;
        [self.batchRoleActionButton setTitle:(selCount > 0
            ? [NSString stringWithFormat:@"进阶(%lu)", (unsigned long)selCount]
            : @"进阶/训练") forState:UIControlStateNormal];
        self.batchTiesButton.enabled = (selCount > 0) && !busy;
        self.batchTiesButton.alpha = self.batchTiesButton.enabled ? 1.0f : 0.45f;
        [self.batchTiesButton setTitle:(selCount > 0
            ? [NSString stringWithFormat:@"羁绊(%lu)", (unsigned long)selCount]
            : @"批量羁绊") forState:UIControlStateNormal];
    } else {
        self.roleHintLabel.text = [NSString stringWithFormat:@"已读取 %lu 个角色 · 点按修改", (unsigned long)self.roles.count];
    }
    self.selectAllButton.hidden = !self.roleBatchMode;
    self.batchActionRow.hidden = !self.roleBatchMode;
}

- (void)batchToggleTapped {
    if (self.roleBatchRunning) return;
    self.roleBatchMode = !self.roleBatchMode;
    if (!self.roleBatchMode) [self.selectedRoleIDs removeAllObjects];
    [self updateRoleToolbarState];
    [self.roleTable reloadData];
}

- (void)selectAllTapped {
    if (!self.roleBatchMode || self.filteredRoles.count == 0) return;
    BOOL allSel = YES;
    for (NSDictionary *r in self.filteredRoles) {
        if (![self.selectedRoleIDs containsObject:XYZRoleKey(r)]) { allSel = NO; break; }
    }
    for (NSDictionary *r in self.filteredRoles) {
        if (allSel) [self.selectedRoleIDs removeObject:XYZRoleKey(r)];
        else [self.selectedRoleIDs addObject:XYZRoleKey(r)];
    }
    [self updateRoleToolbarState];
    [self.roleTable reloadData];
}

- (void)batchApplyTapped {
    if (self.roleBatchRunning || self.selectedRoleIDs.count == 0) return;
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"批量设置角色"
                         message:[NSString stringWithFormat:@"为所选的 %lu 个角色设置等级与星级（逐个调用现有角色修改管线，失败即停）。",
                                  (unsigned long)self.selectedRoleIDs.count]
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"等级 (1-100)";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"100";
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"星级 (1-6)";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = @"6";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"应用" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        int level = ac.textFields.firstObject.text.intValue;
        int star = ac.textFields.lastObject.text.intValue;
        if (level < 1 || level > 100 || star < 1 || star > 6) {
            [self alertTitle:@"输入无效" message:@"等级须为 1-100，星级须为 1-6。"];
            return;
        }
        NSMutableArray<NSDictionary *> *targets = [NSMutableArray array];
        for (NSDictionary *r in self.roles) {
            if ([self.selectedRoleIDs containsObject:XYZRoleKey(r)]) [targets addObject:r];
        }
        if (targets.count == 0) {
            [self alertTitle:@"未选择角色" message:@"请先勾选至少一个角色。"];
            return;
        }
        self.roleBatchRunning = YES;
        [self updateRoleToolbarState];
        [self runRoleBatch:targets level:level star:star index:0 okCount:0];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)runRoleBatch:(NSArray<NSDictionary *> *)targets level:(int)level star:(int)star
               index:(NSInteger)index okCount:(NSInteger)okCount {
    if (index >= (NSInteger)targets.count) {
        self.roleBatchRunning = NO;
        self.roleBatchMode = NO;
        [self.selectedRoleIDs removeAllObjects];
        NSString *done = [NSString stringWithFormat:@"已批量修改 %ld 个角色（等级 %d / 星级 %d）",
                          (long)okCount, level, star];
        [self reloadRolesWithSuccessStatus:done];
        return;
    }
    NSDictionary *role = targets[(NSUInteger)index];
    self.status = [NSString stringWithFormat:@"正在修改 %ld/%lu：%@", (long)(index + 1),
                   (unsigned long)targets.count, role[@"name"] ?: @"角色"];
    [self updateStatusLabel];
    NSError *error = nil;
    BOOL ok = [XYZAdvanced applyRoleAtIndex:[role[@"index"] integerValue]
                                 expectedID:[role[@"id"] intValue]
                                      level:level
                                       star:star
                                      error:&error];
    if (!ok) {
        self.roleBatchRunning = NO;
        self.roleBatchMode = NO;
        [self.selectedRoleIDs removeAllObjects];
        [self alertTitle:@"批量修改中断"
                  message:[NSString stringWithFormat:@"第 %ld 个角色（%@）修改失败：%@\n之前的 %ld 个已修改，后续未执行。",
                           (long)(index + 1), role[@"name"] ?: @"", error.localizedDescription ?: @"操作失败", (long)okCount]];
        [self reloadRolesWithSuccessStatus:[NSString stringWithFormat:@"批量中断：成功 %ld 个，第 %ld 个失败",
                                            (long)okCount, (long)(index + 1)]];
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.08 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf runRoleBatch:targets level:level star:star index:index + 1 okCount:okCount + 1];
    });
}

- (void)batchRoleActionTapped {
    if (self.roleBatchRunning || self.selectedRoleIDs.count == 0) return;
    NSMutableArray<NSDictionary *> *targets = [NSMutableArray array];
    for (NSDictionary *r in self.roles) {
        if ([self.selectedRoleIDs containsObject:XYZRoleKey(r)]) [targets addObject:r];
    }
    if (targets.count == 0) return;

    UIAlertController *sheet = [UIAlertController
        alertControllerWithTitle:[NSString stringWithFormat:@"批量进阶 / 训练（已选 %lu 个角色）", (unsigned long)targets.count]
                         message:@"逐个调用现有角色进阶/觉醒/训练管线；已达目标的角色自动跳过，真实写入失败或未确认时立即停止。"
                  preferredStyle:UIAlertControllerStyleActionSheet];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.batchRoleActionButton;
        sheet.popoverPresentationController.sourceRect = self.batchRoleActionButton.bounds;
    }
    __weak typeof(self) weakSelf = self;
    void (^confirmStart)(NSString *, int, NSString *, NSString *) = ^(NSString *act, int route, NSString *label, NSString *desc) {
        UIAlertController *ac = [UIAlertController
            alertControllerWithTitle:[NSString stringWithFormat:@"确认批量%@", label]
                             message:[NSString stringWithFormat:@"对已选 %lu 个角色执行「%@」？\n%@",
                                      (unsigned long)targets.count, label, desc]
                      preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [ac addAction:[UIAlertAction actionWithTitle:@"开始执行" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            self.roleBatchRunning = YES;
            [self updateRoleToolbarState];
            [self runRoleActionBatch:targets action:act route:route label:label index:0 okCount:0 skipCount:0];
        }]];
        [weakSelf presentViewController:ac animated:YES completion:nil];
    };

    [sheet addAction:[UIAlertAction actionWithTitle:@"批量 → 6星目标" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        confirmStart(@"star6", -1, @"6星目标", @"将品质设为 6 星，已不低于 6 星自动跳过。");
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"批量 → 12星目标" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        confirmStart(@"star12", -1, @"12星目标", @"将品质与觉醒设为 6（12星目标），已达标自动跳过。");
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"批量 → 18星觉醒（选路线）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSDictionary *sampleInfo = [XYZAdvanced roleActionInfoAtIndex:[targets.firstObject[@"index"] integerValue]] ?: @{};
        UIAlertController *rs = [UIAlertController
            alertControllerWithTitle:@"选择批量 18星觉醒路线"
                             message:@"建议指定具体路线（未觉醒过的新角色无默认路线，选「保留当前路线」会被跳过/中止）。"
                      preferredStyle:UIAlertControllerStyleActionSheet];
        if (rs.popoverPresentationController) {
            rs.popoverPresentationController.sourceView = weakSelf.batchRoleActionButton;
            rs.popoverPresentationController.sourceRect = weakSelf.batchRoleActionButton.bounds;
        }
        if (sampleInfo[@"routeWar"]) {
            [rs addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"RouteWar（常量 %@）", sampleInfo[@"routeWar"]]
                                                   style:UIAlertActionStyleDefault handler:^(UIAlertAction *a2) {
                confirmStart(@"star18", 0, @"18星觉醒·RouteWar", @"统一使用 RouteWar 路线执行 18星超觉醒。");
            }]];
        }
        if (sampleInfo[@"routeGuard"]) {
            [rs addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"RouteGuard（常量 %@）", sampleInfo[@"routeGuard"]]
                                                   style:UIAlertActionStyleDefault handler:^(UIAlertAction *a2) {
                confirmStart(@"star18", 1, @"18星觉醒·RouteGuard", @"统一使用 RouteGuard 路线执行 18星超觉醒。");
            }]];
        }
        if (sampleInfo[@"routeLight"]) {
            [rs addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"RouteLight（常量 %@）", sampleInfo[@"routeLight"]]
                                                   style:UIAlertActionStyleDefault handler:^(UIAlertAction *a2) {
                confirmStart(@"star18", 2, @"18星觉醒·RouteLight", @"统一使用 RouteLight 路线执行 18星超觉醒。");
            }]];
        }
        [rs addAction:[UIAlertAction actionWithTitle:@"保留各自当前路线" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a2) {
            confirmStart(@"star18", -1, @"18星觉醒", @"保留角色各自当前路线执行 18星超觉醒。");
        }]];
        [rs addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [weakSelf presentViewController:rs animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"批量 → 训练20目标" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        confirmStart(@"training20", -1, @"训练20目标", @"按训练配置 DegreeData(Level=20).Exp 设置训练经验，已满 20 级自动跳过。");
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)runRoleActionBatch:(NSArray<NSDictionary *> *)targets action:(NSString *)action route:(int)route
                     label:(NSString *)label index:(NSInteger)index okCount:(NSInteger)okCount skipCount:(NSInteger)skipCount {
    if (index >= (NSInteger)targets.count) {
        self.roleBatchRunning = NO;
        self.roleBatchMode = NO;
        [self.selectedRoleIDs removeAllObjects];
        NSString *done = [NSString stringWithFormat:@"批量%@完成：成功 %ld 个，跳过 %ld 个",
                          label ?: @"", (long)okCount, (long)skipCount];
        [self reloadRolesWithSuccessStatus:done];
        [self alertTitle:[NSString stringWithFormat:@"批量%@完成", label ?: @""]
                 message:[NSString stringWithFormat:@"成功 %ld 个，跳过（已达标）%ld 个。\n完成后请点右上角【保存存档】同步到服务器。",
                          (long)okCount, (long)skipCount]];
        return;
    }
    NSDictionary *role = targets[(NSUInteger)index];
    self.status = [NSString stringWithFormat:@"批量%@ %ld/%lu：%@", label ?: @"",
                   (long)(index + 1), (unsigned long)targets.count, role[@"name"] ?: @"角色"];
    [self updateStatusLabel];

    NSError *error = nil;
    BOOL ok = [XYZAdvanced applyRoleActionAtIndex:[role[@"index"] integerValue]
                                       expectedID:[role[@"id"] intValue]
                                           action:action
                                            route:route
                                            error:&error];
    if (!ok) {
        BOOL unconf = [error.userInfo[@"XYZUnconfirmed"] boolValue];
        NSString *desc = error.localizedDescription ?: @"";
        BOOL canSkip = (!unconf && ([desc containsString:@"无需写入"] || [desc containsString:@"拒绝降低"]));
        if (canSkip) {
            __weak typeof(self) weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weakSelf runRoleActionBatch:targets action:action route:route label:label
                                       index:index + 1 okCount:okCount skipCount:skipCount + 1];
            });
            return;
        }
        self.roleBatchRunning = NO;
        self.roleBatchMode = NO;
        [self.selectedRoleIDs removeAllObjects];
        [self alertTitle:(unconf ? @"批量进阶中断（结果未确认）" : @"批量进阶中断")
                 message:[NSString stringWithFormat:@"第 %ld 个角色（%@）失败：%@\n此前成功 %ld 个，跳过 %ld 个，后续未执行。",
                          (long)(index + 1), role[@"name"] ?: @"", desc.length ? desc : @"操作失败",
                          (long)okCount, (long)skipCount]];
        [self reloadRolesWithSuccessStatus:[NSString stringWithFormat:@"批量%@中断：成功 %ld / 跳过 %ld",
                                            label ?: @"", (long)okCount, (long)skipCount]];
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.08 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf runRoleActionBatch:targets action:action route:route label:label
                               index:index + 1 okCount:okCount + 1 skipCount:skipCount];
    });
}

#pragma mark - Tools handlers

- (void)filterSwitchChanged:(UISwitch *)sw {
    [XYZRequestFilter setEnabled:sw.isOn];
    self.status = sw.isOn ? @"过异常已开启" : @"过异常已关闭";
    [self rebuildCardsForCategory];
    [self updateStatusLabel];
}

- (void)popupSwitchChanged:(UISwitch *)sw {
    if (sw.isOn) {
        // Require explicit confirmation before enabling (same flow as before).
        sw.on = NO;
        [self togglePopupGuardTapped];
        return;
    }
    [XYZAdvanced setPopupGuardEnabled:NO error:NULL];
    self.status = @"弹窗处理已关闭";
    [self rebuildCardsForCategory];
    [self updateStatusLabel];
}

- (void)clearTraceLogTapped {
    [XYZAdvanced clearTraceLog];
    self.status = @"操作日志已清空";
    [self updateStatusLabel];
}

#pragma mark - Role table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.filteredRoles.count > 0 ? (NSInteger)self.filteredRoles.count : 1;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.filteredRoles.count == 0) {
        static NSString *emptyID = @"XYZRoleEmptyCell";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:emptyID];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:emptyID];
            cell.backgroundColor = [UIColor clearColor];
            cell.contentView.backgroundColor = [UIColor clearColor];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.textLabel.textAlignment = NSTextAlignmentCenter;
            cell.detailTextLabel.textAlignment = NSTextAlignmentCenter;
            cell.detailTextLabel.numberOfLines = 2;
        }
        BOOL hasAny = self.roles.count > 0;
        cell.textLabel.text = hasAny ? @"没有匹配的角色" : @"未读取到角色";
        cell.textLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
        cell.textLabel.textColor = XYZUISubColor();
        cell.detailTextLabel.text = hasAny ? @"换个关键词试试" : @"请先进入游戏主界面，再点上方刷新按钮";
        cell.detailTextLabel.font = [UIFont systemFontOfSize:11];
        cell.detailTextLabel.textColor = XYZUISubColor();
        return cell;
    }
    static NSString *cellID = @"XYZRoleCell";
    XYZRoleCardCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) cell = [[XYZRoleCardCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cellID];
    NSDictionary *role = self.filteredRoles[indexPath.row];
    BOOL selected = [self.selectedRoleIDs containsObject:XYZRoleKey(role)];
    [cell configureWithRole:role batch:self.roleBatchMode selected:selected];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.roleBatchRunning) return;
    if (self.filteredRoles.count == 0) return;
    if (indexPath.row < 0 || indexPath.row >= (NSInteger)self.filteredRoles.count) return;
    NSDictionary *role = self.filteredRoles[indexPath.row];
    if (self.roleBatchMode) {
        NSString *key = XYZRoleKey(role);
        if ([self.selectedRoleIDs containsObject:key]) [self.selectedRoleIDs removeObject:key];
        else [self.selectedRoleIDs addObject:key];
        [self updateRoleToolbarState];
        [self.roleTable reloadData];
        return;
    }
    [self roleMenu:role];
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
        self.status = @"弹窗处理已关闭";
        [self rebuildCardsForCategory];
        [self updateStatusLabel];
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
            __strong typeof(weakSelf) self = weakSelf;
            if (!self) return;
            [self rebuildCardsForCategory];
            [self updateStatusLabel];
            if (!ok) {
                [self alertTitle:@"弹窗处理开启失败"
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
        if (ok) {
            [weakSelf reloadRolesWithSuccessStatus:@"已修改"];
        } else {
            [weakSelf reportResult:NO error:error success:nil];
        }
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
    if (ac.popoverPresentationController) {
        ac.popoverPresentationController.sourceView = self.view;
        ac.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds),
                                                                 CGRectGetMidY(self.view.bounds), 1, 1);
        ac.popoverPresentationController.permittedArrowDirections = 0;
    }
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
    [ac addAction:[UIAlertAction actionWithTitle:@"角色羁绊（修改 / 解锁）" style:UIAlertActionStyleDefault
                                          handler:^(UIAlertAction *a) {
        NSString *rk = XYZRoleKey(role);
        [self showRoleTiesWithSelectedIDs:(rk.length ? [NSSet setWithObject:rk] : nil)];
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
    if (ac.popoverPresentationController) {
        ac.popoverPresentationController.sourceView = self.view;
        ac.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds),
                                                                 CGRectGetMidY(self.view.bounds), 1, 1);
        ac.popoverPresentationController.permittedArrowDirections = 0;
    }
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
        if (ok) {
            [weakSelf reloadRolesWithSuccessStatus:@"角色操作完成，请回角色页核对"];
        } else {
            [weakSelf reportResult:NO error:error success:nil];
        }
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
        if (ok) {
            [weakSelf reloadRolesWithSuccessStatus:@"已全部修改"];
        } else {
            [weakSelf reportResult:NO error:error success:nil];
        }
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptRename {
    NSDictionary *info = [XYZAdvanced loadPlayerInfo];
    NSString *curName = [info[@"name"] isKindOfClass:[NSString class]] ? info[@"name"] : @"";
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"修改名字"
                                                                message:@"输入新的玩家名字"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"1-64 个字符";
        tf.text = curName;
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"应用" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *name = ac.textFields.firstObject.text ?: @"";
        NSError *error = nil;
        BOOL ok = [XYZAdvanced renamePlayer:name error:&error];
        if (ok || [error.userInfo[@"XYZUnconfirmed"] boolValue]) [weakSelf rebuildCardsForCategory];
        [weakSelf reportResult:ok error:error success:@"名字已修改"];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptPlayerLevel {
    NSDictionary *info = [XYZAdvanced loadPlayerInfo];
    int curLv = info ? [info[@"level"] intValue] : 0;
    NSString *msg = curLv > 0
        ? [NSString stringWithFormat:@"当前玩家等级：Lv.%d\n请输入目标等级（1..2147483647 的十进制正整数，支持升/降级）。\n将先备份原始字节并调用 SavePlayerData 本地保存与回读核验。", curLv]
        : @"请输入目标玩家等级（1..2147483647 的十进制正整数，支持升/降级）。\n将先备份原始字节并调用 SavePlayerData 本地保存与回读核验。";
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"修改玩家本人等级"
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"目标等级（1..2147483647）";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = curLv > 0 ? [NSString stringWithFormat:@"%d", curLv] : @"40";
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确认执行" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        int32_t targetLv = 0;
        if (!XYZParseInt32Decimal(ac.textFields.firstObject.text, NO, &targetLv)) {
            UIAlertController *bad = [UIAlertController
                alertControllerWithTitle:@"输入无效"
                                 message:@"玩家等级必须为 1..2147483647 的十进制正整数。"
                          preferredStyle:UIAlertControllerStyleAlert];
            [bad addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
            [weakSelf presentViewController:bad animated:YES completion:nil];
            return;
        }
        [weakSelf applyPlayerLevelTarget:targetLv];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)quickPlayerLevelTapped:(UIButton *)sender {
    int32_t targetLv = (int32_t)sender.tag;
    if (targetLv < 1) return;
    NSDictionary *info = [XYZAdvanced loadPlayerInfo];
    int curLv = info ? [info[@"level"] intValue] : 0;
    NSString *msg = curLv > 0
        ? [NSString stringWithFormat:@"将玩家本人等级从 Lv.%d 设置为 Lv.%d？\n将先备份并本地保存回读核验。", curLv, targetLv]
        : [NSString stringWithFormat:@"将玩家本人等级设置为 Lv.%d？\n将先备份并本地保存回读核验。", targetLv];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"确认设置玩家等级"
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [weakSelf applyPlayerLevelTarget:targetLv];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)applyPlayerLevelTarget:(int32_t)targetLv {
    NSError *error = nil;
    BOOL already = NO;
    BOOL ok = [XYZAdvanced setPlayerLevel:(int)targetLv alreadyTarget:&already error:&error];
    if (ok || [error.userInfo[@"XYZUnconfirmed"] boolValue]) [self rebuildCardsForCategory];
    NSString *success = already
        ? [NSString stringWithFormat:@"当前玩家等级已是 Lv.%d，未写入", targetLv]
        : [NSString stringWithFormat:@"玩家等级已设为 Lv.%d，并完成 SavePlayerData 本地保存与回读核验", targetLv];
    [self reportResult:ok error:error success:success];
}

- (void)confirmLevelUp40 {
    NSDictionary *info = [XYZAdvanced loadPlayerInfo];
    int curLv = info ? [info[@"level"] intValue] : 0;
    NSString *msg = curLv > 0
        ? [NSString stringWithFormat:@"当前玩家等级：Lv.%d。\n将先写原子备份，再单次调用游戏原生升 40 级接口；仅当回读等级等于 40 时执行保存。若当前已 ≥40 级将直接跳过不降级。", curLv]
        : @"将先写原子备份，再单次调用游戏原生升 40 级接口；仅当回读等级等于 40 时执行保存。若当前已 ≥40 级将直接跳过不降级。";
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"原生一键升至 40 级"
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确认执行" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSError *error = nil;
        BOOL skipped = NO;
        BOOL ok = [XYZAdvanced levelUpPlayerTo40WithSkipped:&skipped error:&error];
        if (ok || [error.userInfo[@"XYZUnconfirmed"] boolValue]) [weakSelf rebuildCardsForCategory];
        NSString *success = skipped
            ? @"当前玩家等级已 ≥40 级，已跳过（未降级、未写入）"
            : @"已通过游戏原生接口升至 Lv.40 并完成保存与回读核验";
        [weakSelf reportResult:ok error:error success:success];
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
    if ([XYZAdvanced isPVPDisabled]) {
        UIAlertController *ac = [UIAlertController
            alertControllerWithTitle:@"PVP 刷分（已暂时下架）"
                             message:@"该功能已暂时下架，入口保留；当前不会调用任何接口或发出请求。"
                      preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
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

- (void)showSkinList {
    XYZSkinListViewController *vc = [XYZSkinListViewController new];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showCardList {
    XYZCardListViewController *vc = [XYZCardListViewController new];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showZecterList {
    XYZZecterListViewController *vc = [XYZZecterListViewController new];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showZecterDiagnostics {
    XYZFeatureTextViewController *vc = [XYZFeatureTextViewController new];
    vc.textTitle = @"变身器诊断（只读）";
    vc.text = [XYZAdvanced zecterDiagnostics];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showRuneList {
    XYZRuneListViewController *vc = [XYZRuneListViewController new];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showRuneDiagnostics {
    XYZFeatureTextViewController *vc = [XYZFeatureTextViewController new];
    vc.textTitle = @"源晶诊断（只读）";
    vc.text = [XYZAdvanced runeDiagnostics];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showCardDiagnostics {
    XYZFeatureTextViewController *vc = [XYZFeatureTextViewController new];
    vc.textTitle = @"卡牌诊断（只读）";
    vc.text = [XYZAdvanced cardDiagnostics];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showRoleTiesWithSelectedIDs:(NSSet<NSString *> *)selectedIDs {
    XYZRoleTiesViewController *vc = [XYZRoleTiesViewController new];
    vc.initialRoles = self.roles;
    vc.initialSelectedIDs = selectedIDs;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)tiesButtonTapped {
    if (self.roleBatchRunning) return;
    NSSet<NSString *> *sel = (self.roleBatchMode && self.selectedRoleIDs.count > 0) ? [self.selectedRoleIDs copy] : nil;
    [self showRoleTiesWithSelectedIDs:sel];
}

- (void)batchTiesTapped {
    if (self.roleBatchRunning || self.selectedRoleIDs.count == 0) return;
    [self showRoleTiesWithSelectedIDs:[self.selectedRoleIDs copy]];
}

- (void)showTiesDiagnostics {
    XYZFeatureTextViewController *vc = [XYZFeatureTextViewController new];
    vc.textTitle = @"羁绊诊断（只读）";
    vc.text = [XYZAdvanced tiesDiagnostics];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showCloudUpload {
    if (self.roleBatchRunning) {
        [self alertTitle:@"正在批量修改角色" message:@"请等待批量修改完成后再上传存档。"];
        return;
    }
    XYZCloudUploadViewController *vc = [XYZCloudUploadViewController new];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)showCloudUploadDiagnostics {
    XYZFeatureTextViewController *vc = [XYZFeatureTextViewController new];
    vc.textTitle = @"存档保存诊断（只读）";
    vc.text = [XYZAdvanced cloudUploadDiagnostics];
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

- (void)promptGuard {
    NSDictionary *info = [XYZAdvanced loadPlayerInfo];
    int curDegL = info ? [info[@"degreeLevel"] intValue] : 1;
    int curDegN = info ? [info[@"degreeNumber"] intValue] : 0;
    UIAlertController *ac = [UIAlertController
        alertControllerWithTitle:@"宇宙警备队（等级 / 贡献）"
                         message:@"警备队操作须分别填写等级与贡献，并显式确认。\n警备队等级（1..2147483647）、警备队贡献（0..2147483647）的十进制整数。\n按填写值精确设置，允许降低等级或贡献；只执行一次，不遍历角色，不修改角色等级或玩家等级。\n仅本地保存（PlayerData.DegreeLevel/DegreeNumber + SavePlayerData），军衔与服务器结果未证实。"
                  preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"警备队等级（1..2147483647）";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = [NSString stringWithFormat:@"%d", curDegL >= 1 ? curDegL : 1];
    }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"警备队贡献（0..2147483647）";
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = [NSString stringWithFormat:@"%d", curDegN >= 0 ? curDegN : 0];
    }];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"确认执行一次" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        int32_t level = 0, contrib = 0;
        if (!XYZParseInt32Decimal(ac.textFields[0].text, NO, &level) ||
            !XYZParseInt32Decimal(ac.textFields[1].text, YES, &contrib)) {
            UIAlertController *bad = [UIAlertController
                alertControllerWithTitle:@"输入无效"
                                 message:@"警备队等级须为1..2147483647，贡献须为0..2147483647的十进制整数。"
                          preferredStyle:UIAlertControllerStyleAlert];
            [bad addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
            [weakSelf presentViewController:bad animated:YES completion:nil];
            return;
        }
        NSError *error = nil;
        BOOL already = NO;
        BOOL ok = [XYZAdvanced setGuardLevel:(int)level contribution:(int)contrib alreadyTarget:&already error:&error];
        if (ok || [error.userInfo[@"XYZUnconfirmed"] boolValue]) [weakSelf rebuildCardsForCategory];
        NSString *success = already ? @"当前本地字段已是目标值；未写入"
            : [NSString stringWithFormat:@"账号警备队等级%d／贡献%d已保存并回读核验（按填写值设置）；军衔与服务器结果未证实",
               level, contrib];
        [weakSelf reportResult:ok error:error success:success];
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
        self.status = success ?: @"";
        [self updateStatusLabel];
    } else {
        BOOL unconf = [error.userInfo[@"XYZUnconfirmed"] boolValue];
        [self alertTitle:(unconf ? @"结果未确认" : @"失败")
                 message:error.localizedDescription ?: @"操作失败"];
    }
}

@end

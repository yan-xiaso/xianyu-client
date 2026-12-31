//
//  XYZGlassUI.m
//  Shared iOS 15+ Liquid Glass materials, ambient canvas & tactile spring controls.
//

#import "XYZGlassUI.h"
#import <QuartzCore/QuartzCore.h>

#pragma mark - Palette & Typography

UIColor *XYZGlassAccent(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:0.18 green:0.90 blue:0.84 alpha:1.0];
        }
        return [UIColor colorWithRed:0.04 green:0.48 blue:0.45 alpha:1.0];
    }];
}

UIColor *XYZGlassSecondaryAccent(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:0.30 green:0.60 blue:1.00 alpha:1.0];
        }
        return [UIColor colorWithRed:0.11 green:0.42 blue:0.89 alpha:1.0];
    }];
}

UIColor *XYZGlassCanvasBaseColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:0.035 green:0.055 blue:0.085 alpha:1.0];
        }
        return [UIColor colorWithRed:0.925 green:0.955 blue:0.975 alpha:1.0];
    }];
}

UIFont *XYZGlassRoundedFont(CGFloat size, UIFontWeight weight) {
    UIFont *base = [UIFont systemFontOfSize:size weight:weight];
    UIFontDescriptor *desc = [base.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    return desc ? [UIFont fontWithDescriptor:desc size:size] : base;
}

void XYZGlassPulseImpact(UIImpactFeedbackStyle style) {
    if (![NSThread isMainThread]) return;
    UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:style];
    [gen impactOccurred];
}

static BOOL XYZGlassIsDark(UITraitCollection *tc) {
    return tc.userInterfaceStyle == UIUserInterfaceStyleDark;
}

static UIImage *XYZGlassRadialOrbImage(UIColor *centerColor) {
    CGSize size = CGSizeMake(240, 240);
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0;
    fmt.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        if (!cs) return;
        NSArray *colors = @[
            (__bridge id)[centerColor colorWithAlphaComponent:0.95].CGColor,
            (__bridge id)[centerColor colorWithAlphaComponent:0.42].CGColor,
            (__bridge id)[centerColor colorWithAlphaComponent:0.0].CGColor,
        ];
        CGFloat locs[3] = { 0.0, 0.46, 1.0 };
        CGGradientRef grad = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)colors, locs);
        if (grad) {
            CGPoint c = CGPointMake(size.width * 0.5, size.height * 0.5);
            CGContextDrawRadialGradient(ctx.CGContext, grad, c, 0, c, size.width * 0.5, 0);
            CGGradientRelease(grad);
        }
        CGColorSpaceRelease(cs);
    }];
}

#pragma mark - Ambient Liquid Backdrop

@interface XYZGlassBackdropView ()
@property (nonatomic, strong) CAGradientLayer *baseGradient;
@property (nonatomic, strong) CALayer *orbA;
@property (nonatomic, strong) CALayer *orbB;
@property (nonatomic, strong) CALayer *orbC;
@end

@implementation XYZGlassBackdropView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.clipsToBounds = YES;
        self.backgroundColor = XYZGlassCanvasBaseColor();

        _baseGradient = [CAGradientLayer layer];
        _baseGradient.startPoint = CGPointMake(0.0, 0.0);
        _baseGradient.endPoint = CGPointMake(1.0, 1.0);
        [self.layer addSublayer:_baseGradient];

        _orbA = [CALayer layer];
        _orbB = [CALayer layer];
        _orbC = [CALayer layer];
        [self.layer addSublayer:_orbA];
        [self.layer addSublayer:_orbB];
        [self.layer addSublayer:_orbC];

        [self applyPalette];
    }
    return self;
}

- (void)applyPalette {
    BOOL dark = XYZGlassIsDark(self.traitCollection);
    if (dark) {
        self.baseGradient.colors = @[
            (__bridge id)[UIColor colorWithRed:0.025 green:0.045 blue:0.075 alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithRed:0.045 green:0.075 blue:0.115 alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithRed:0.030 green:0.050 blue:0.085 alpha:1.0].CGColor,
        ];
        self.orbA.contents = (__bridge id)XYZGlassRadialOrbImage([UIColor colorWithRed:0.08 green:0.78 blue:0.72 alpha:1.0]).CGImage;
        self.orbB.contents = (__bridge id)XYZGlassRadialOrbImage([UIColor colorWithRed:0.18 green:0.46 blue:0.96 alpha:1.0]).CGImage;
        self.orbC.contents = (__bridge id)XYZGlassRadialOrbImage([UIColor colorWithRed:0.42 green:0.32 blue:0.92 alpha:1.0]).CGImage;
        self.orbA.opacity = 0.28f;
        self.orbB.opacity = 0.24f;
        self.orbC.opacity = 0.17f;
    } else {
        self.baseGradient.colors = @[
            (__bridge id)[UIColor colorWithRed:0.915 green:0.955 blue:0.975 alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithRed:0.945 green:0.968 blue:0.992 alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithRed:0.910 green:0.942 blue:0.972 alpha:1.0].CGColor,
        ];
        self.orbA.contents = (__bridge id)XYZGlassRadialOrbImage([UIColor colorWithRed:0.10 green:0.76 blue:0.70 alpha:1.0]).CGImage;
        self.orbB.contents = (__bridge id)XYZGlassRadialOrbImage([UIColor colorWithRed:0.24 green:0.56 blue:0.98 alpha:1.0]).CGImage;
        self.orbC.contents = (__bridge id)XYZGlassRadialOrbImage([UIColor colorWithRed:0.52 green:0.44 blue:0.96 alpha:1.0]).CGImage;
        self.orbA.opacity = 0.24f;
        self.orbB.opacity = 0.20f;
        self.orbC.opacity = 0.13f;
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (!previousTraitCollection ||
        [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self applyPalette];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    if (CGRectIsEmpty(b)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.baseGradient.frame = b;

    CGFloat ref = MAX(b.size.width, b.size.height);
    CGFloat dA = MAX(280.0, ref * 0.62);
    CGFloat dB = MAX(260.0, ref * 0.56);
    CGFloat dC = MAX(220.0, ref * 0.48);

    self.orbA.bounds = CGRectMake(0, 0, dA, dA);
    self.orbA.position = CGPointMake(b.size.width * 0.18, b.size.height * 0.16);

    self.orbB.bounds = CGRectMake(0, 0, dB, dB);
    self.orbB.position = CGPointMake(b.size.width * 0.84, b.size.height * 0.34);

    self.orbC.bounds = CGRectMake(0, 0, dC, dC);
    self.orbC.position = CGPointMake(b.size.width * 0.46, b.size.height * 0.86);
    [CATransaction commit];

    [self refreshMotionIfNeeded];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) {
        [self refreshMotionIfNeeded];
    }
}

- (void)addDriftToLayer:(CALayer *)layer dx:(CGFloat)dx dy:(CGFloat)dy duration:(CFTimeInterval)dur key:(NSString *)key {
    if ([layer animationForKey:key]) return;
    CAKeyframeAnimation *anim = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    CATransform3D t0 = CATransform3DIdentity;
    CATransform3D t1 = CATransform3DMakeTranslation(dx, -dy * 0.6, 0);
    CATransform3D t2 = CATransform3DMakeTranslation(-dx * 0.7, dy, 0);
    CATransform3D t3 = CATransform3DMakeTranslation(dx * 0.4, dy * 0.5, 0);
    anim.values = @[
        [NSValue valueWithCATransform3D:t0],
        [NSValue valueWithCATransform3D:t1],
        [NSValue valueWithCATransform3D:t2],
        [NSValue valueWithCATransform3D:t3],
        [NSValue valueWithCATransform3D:t0],
    ];
    anim.duration = dur;
    anim.repeatCount = HUGE_VALF;
    anim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    anim.removedOnCompletion = NO;
    [layer addAnimation:anim forKey:key];
}

- (void)refreshMotionIfNeeded {
    if (UIAccessibilityIsReduceMotionEnabled()) {
        [self.orbA removeAllAnimations];
        [self.orbB removeAllAnimations];
        [self.orbC removeAllAnimations];
        return;
    }
    [self addDriftToLayer:self.orbA dx:44 dy:32 duration:15.0 key:@"ox_orb_a"];
    [self addDriftToLayer:self.orbB dx:-48 dy:38 duration:19.0 key:@"ox_orb_b"];
    [self addDriftToLayer:self.orbC dx:36 dy:-40 duration:23.0 key:@"ox_orb_c"];
}

@end

#pragma mark - Frosted Liquid Glass Card & Pane

@interface XYZGlassCardView ()
@property (nonatomic, strong) UIView *glassContainer;
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIView *washView;
@property (nonatomic, strong) CAGradientLayer *sheenLayer;
@property (nonatomic, strong) CAGradientLayer *rimGradient;
@property (nonatomic, strong) CAShapeLayer *rimMask;
@property (nonatomic, strong) CALayer *rightDividerLayer;
@end

@implementation XYZGlassCardView

- (instancetype)initWithCornerRadius:(CGFloat)radius elevated:(BOOL)elevated {
    if ((self = [super initWithFrame:CGRectZero])) {
        _glassCornerRadius = radius;
        _elevated = elevated;
        _paneStyle = NO;
        _showRightDivider = NO;
        [self commonGlassSetup];
    }
    return self;
}

- (instancetype)initPaneWithRightDivider:(BOOL)showDivider {
    if ((self = [super initWithFrame:CGRectZero])) {
        _glassCornerRadius = 0;
        _elevated = NO;
        _paneStyle = YES;
        _showRightDivider = showDivider;
        [self commonGlassSetup];
    }
    return self;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _glassCornerRadius = 14.0;
        _elevated = NO;
        _paneStyle = NO;
        _showRightDivider = NO;
        [self commonGlassSetup];
    }
    return self;
}

- (void)commonGlassSetup {
    self.backgroundColor = [UIColor clearColor];
    self.layer.cornerRadius = self.glassCornerRadius;
    self.layer.cornerCurve = kCACornerCurveContinuous;

    _glassContainer = [UIView new];
    _glassContainer.userInteractionEnabled = NO;
    _glassContainer.clipsToBounds = YES;
    _glassContainer.layer.cornerRadius = self.glassCornerRadius;
    _glassContainer.layer.cornerCurve = kCACornerCurveContinuous;
    [super addSubview:_glassContainer];

    UIBlurEffectStyle style = self.paneStyle ? UIBlurEffectStyleSystemThinMaterial
                                             : UIBlurEffectStyleSystemUltraThinMaterial;
    _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:style]];
    _blurView.userInteractionEnabled = NO;
    [_glassContainer addSubview:_blurView];

    _washView = [UIView new];
    _washView.userInteractionEnabled = NO;
    [_glassContainer addSubview:_washView];

    _sheenLayer = [CAGradientLayer layer];
    _sheenLayer.startPoint = CGPointMake(0.15, 0.0);
    _sheenLayer.endPoint = CGPointMake(0.85, 1.0);
    [_glassContainer.layer addSublayer:_sheenLayer];

    if (!self.paneStyle) {
        _rimGradient = [CAGradientLayer layer];
        _rimGradient.startPoint = CGPointMake(0.0, 0.0);
        _rimGradient.endPoint = CGPointMake(1.0, 1.0);
        _rimMask = [CAShapeLayer layer];
        _rimMask.fillColor = [UIColor clearColor].CGColor;
        _rimMask.strokeColor = [UIColor whiteColor].CGColor;
        _rimMask.lineWidth = 1.0;
        _rimGradient.mask = _rimMask;
        [_glassContainer.layer addSublayer:_rimGradient];
    } else if (self.showRightDivider) {
        _rightDividerLayer = [CALayer layer];
        [_glassContainer.layer addSublayer:_rightDividerLayer];
    }

    [self applyGlassAppearance];
}

- (void)applyGlassAppearance {
    BOOL dark = XYZGlassIsDark(self.traitCollection);
    if (self.paneStyle) {
        self.washView.backgroundColor = dark
            ? [UIColor colorWithRed:0.06 green:0.09 blue:0.13 alpha:0.32]
            : [UIColor colorWithWhite:1.0 alpha:0.42];
        self.sheenLayer.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:(dark ? 0.06 : 0.24)].CGColor,
            (__bridge id)[UIColor clearColor].CGColor,
        ];
        if (self.rightDividerLayer) {
            self.rightDividerLayer.backgroundColor = dark
                ? [UIColor colorWithRed:0.55 green:0.90 blue:0.88 alpha:0.18].CGColor
                : [UIColor colorWithRed:0.04 green:0.38 blue:0.36 alpha:0.12].CGColor;
        }
    } else {
        self.washView.backgroundColor = dark
            ? [UIColor colorWithRed:0.10 green:0.14 blue:0.19 alpha:0.32]
            : [UIColor colorWithWhite:1.0 alpha:0.48];
        self.sheenLayer.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:(dark ? 0.14 : 0.44)].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:(dark ? 0.02 : 0.08)].CGColor,
            (__bridge id)[UIColor clearColor].CGColor,
        ];
        self.sheenLayer.locations = @[ @0.0, @0.42, @1.0 ];

        UIColor *accent = [XYZGlassAccent() resolvedColorWithTraitCollection:self.traitCollection];
        self.rimGradient.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:(dark ? 0.46 : 0.85)].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:(dark ? 0.10 : 0.24)].CGColor,
            (__bridge id)[accent colorWithAlphaComponent:(dark ? 0.34 : 0.24)].CGColor,
        ];
        self.rimGradient.locations = @[ @0.0, @0.52, @1.0 ];

        if (self.elevated) {
            self.layer.shadowColor = dark
                ? [UIColor blackColor].CGColor
                : [UIColor colorWithRed:0.04 green:0.20 blue:0.24 alpha:1.0].CGColor;
            self.layer.shadowOpacity = dark ? 0.36f : 0.11f;
            self.layer.shadowRadius = dark ? 16.0f : 14.0f;
            self.layer.shadowOffset = CGSizeMake(0, 7);
        } else {
            self.layer.shadowOpacity = 0.0f;
        }
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (!previousTraitCollection ||
        [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self applyGlassAppearance];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self sendSubviewToBack:self.glassContainer];
    CGRect b = self.bounds;
    if (CGRectIsEmpty(b)) return;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.glassContainer.frame = b;
    self.glassContainer.layer.cornerRadius = self.glassCornerRadius;
    self.layer.cornerRadius = self.glassCornerRadius;
    self.blurView.frame = b;
    self.washView.frame = b;
    self.sheenLayer.frame = CGRectMake(0, 0, b.size.width, MAX(20.0, b.size.height * 0.50));

    if (self.rimGradient && self.rimMask) {
        self.rimGradient.frame = b;
        self.rimMask.frame = b;
        CGRect inset = CGRectInset(b, 0.5, 0.5);
        CGFloat r = MAX(0, self.glassCornerRadius - 0.5);
        self.rimMask.path = [UIBezierPath bezierPathWithRoundedRect:inset cornerRadius:r].CGPath;
    }
    if (self.rightDividerLayer) {
        CGFloat px = 1.0 / MAX(1.0, UIScreen.mainScreen.scale);
        self.rightDividerLayer.frame = CGRectMake(b.size.width - px, 0, px, b.size.height);
    }
    if (self.elevated && !self.paneStyle) {
        self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:b cornerRadius:self.glassCornerRadius].CGPath;
    }
    [CATransaction commit];
}

@end

#pragma mark - Liquid Glass Interactive Button

@interface XYZGlassButton ()
@property (nonatomic, strong) UIView *glassBackdrop;
@property (nonatomic, strong) UIVisualEffectView *cardBlurView;
@property (nonatomic, strong) CAGradientLayer *fillGradient;
@property (nonatomic, strong) CAGradientLayer *topHighlight;
@property (nonatomic, strong) CAGradientLayer *rimGradient;
@property (nonatomic, strong) CAShapeLayer *rimMask;
@property (nonatomic, strong) CAGradientLayer *sweepLayer;
@end

@implementation XYZGlassButton

- (instancetype)initWithGlassStyle:(XYZGlassButtonStyle)style
                         tintColor:(UIColor *)tint
                      cornerRadius:(CGFloat)radius {
    if ((self = [super initWithFrame:CGRectZero])) {
        _glassStyle = style;
        _glassTintColor = tint ?: XYZGlassAccent();
        _glassCornerRadius = radius;
        self.tintColor = _glassTintColor;
        self.layer.cornerRadius = radius;
        self.layer.cornerCurve = kCACornerCurveContinuous;

        _glassBackdrop = [UIView new];
        _glassBackdrop.userInteractionEnabled = NO;
        _glassBackdrop.clipsToBounds = YES;
        _glassBackdrop.layer.cornerRadius = radius;
        _glassBackdrop.layer.cornerCurve = kCACornerCurveContinuous;
        [self insertSubview:_glassBackdrop atIndex:0];

        if (style == XYZGlassButtonStyleCard) {
            _cardBlurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
            _cardBlurView.userInteractionEnabled = NO;
            [_glassBackdrop addSubview:_cardBlurView];
        }

        _fillGradient = [CAGradientLayer layer];
        _fillGradient.startPoint = CGPointMake(0.0, 0.0);
        _fillGradient.endPoint = CGPointMake(1.0, 1.0);
        [_glassBackdrop.layer addSublayer:_fillGradient];

        _topHighlight = [CAGradientLayer layer];
        _topHighlight.startPoint = CGPointMake(0.5, 0.0);
        _topHighlight.endPoint = CGPointMake(0.5, 1.0);
        [_glassBackdrop.layer addSublayer:_topHighlight];

        _sweepLayer = [CAGradientLayer layer];
        _sweepLayer.startPoint = CGPointMake(0.0, 0.3);
        _sweepLayer.endPoint = CGPointMake(1.0, 0.7);
        _sweepLayer.colors = @[
            (__bridge id)[UIColor clearColor].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.42].CGColor,
            (__bridge id)[UIColor clearColor].CGColor,
        ];
        _sweepLayer.locations = @[ @0.0, @0.5, @1.0 ];
        _sweepLayer.opacity = 0.0f;
        [_glassBackdrop.layer addSublayer:_sweepLayer];

        _rimGradient = [CAGradientLayer layer];
        _rimGradient.startPoint = CGPointMake(0.0, 0.0);
        _rimGradient.endPoint = CGPointMake(1.0, 1.0);
        _rimMask = [CAShapeLayer layer];
        _rimMask.fillColor = [UIColor clearColor].CGColor;
        _rimMask.strokeColor = [UIColor whiteColor].CGColor;
        _rimMask.lineWidth = 1.0;
        _rimGradient.mask = _rimMask;
        [_glassBackdrop.layer addSublayer:_rimGradient];

        [self applyButtonAppearance];
    }
    return self;
}

- (void)setGlassTintColor:(UIColor *)glassTintColor {
    _glassTintColor = glassTintColor ?: XYZGlassAccent();
    self.tintColor = _glassTintColor;
    [self applyButtonAppearance];
}

- (void)setBackgroundColor:(UIColor *)backgroundColor {
    // Allow callers (e.g. warning/destructive primary buttons or batch toggles) to re-tint
    // Liquid Glass buttons cleanly without covering the glass layers with an opaque fill.
    if ((self.glassStyle == XYZGlassButtonStyleTinted || self.glassStyle == XYZGlassButtonStylePrimary) &&
        backgroundColor && ![backgroundColor isEqual:[UIColor clearColor]]) {
        CGFloat a = 0;
        [backgroundColor getRed:NULL green:NULL blue:NULL alpha:&a];
        if (a > 0.01) {
            _glassTintColor = [backgroundColor colorWithAlphaComponent:1.0];
            [self applyButtonAppearance];
        }
        [super setBackgroundColor:[UIColor clearColor]];
        return;
    }
    [super setBackgroundColor:[UIColor clearColor]];
}

static UIColor *XYZGlassShiftBrightness(UIColor *color, CGFloat delta) {
    CGFloat h = 0, s = 0, b = 0, a = 1;
    if ([color getHue:&h saturation:&s brightness:&b alpha:&a]) {
        CGFloat nb = MIN(1.0, MAX(0.0, b + delta));
        CGFloat ns = MIN(1.0, MAX(0.0, s - delta * 0.18));
        return [UIColor colorWithHue:h saturation:ns brightness:nb alpha:a];
    }
    return color;
}

- (void)applyButtonAppearance {
    BOOL dark = XYZGlassIsDark(self.traitCollection);
    UIColor *rawTint = self.glassTintColor ?: XYZGlassAccent();
    UIColor *tint = [rawTint resolvedColorWithTraitCollection:self.traitCollection];
    UIColor *accent = [XYZGlassAccent() resolvedColorWithTraitCollection:self.traitCollection];

    if (self.glassStyle == XYZGlassButtonStylePrimary) {
        UIColor *c1 = [XYZGlassShiftBrightness(tint, dark ? -0.10 : -0.06) colorWithAlphaComponent:0.96];
        UIColor *c2 = [XYZGlassShiftBrightness(tint, dark ? 0.12 : 0.14) colorWithAlphaComponent:0.96];
        self.fillGradient.colors = @[ (__bridge id)c1.CGColor, (__bridge id)c2.CGColor ];
        self.topHighlight.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.34].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.04].CGColor,
            (__bridge id)[UIColor clearColor].CGColor,
        ];
        self.rimGradient.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.62].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.18].CGColor,
        ];
        self.layer.shadowColor = (dark ? c2 : c1).CGColor;
        self.layer.shadowOpacity = dark ? 0.30f : 0.22f;
        self.layer.shadowRadius = 10.0f;
        self.layer.shadowOffset = CGSizeMake(0, 4);
    } else if (self.glassStyle == XYZGlassButtonStyleTinted) {
        self.fillGradient.colors = @[
            (__bridge id)[tint colorWithAlphaComponent:(dark ? 0.20 : 0.14)].CGColor,
            (__bridge id)[tint colorWithAlphaComponent:(dark ? 0.12 : 0.08)].CGColor,
        ];
        self.topHighlight.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:(dark ? 0.15 : 0.42)].CGColor,
            (__bridge id)[UIColor clearColor].CGColor,
        ];
        self.rimGradient.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:(dark ? 0.34 : 0.72)].CGColor,
            (__bridge id)[tint colorWithAlphaComponent:(dark ? 0.42 : 0.32)].CGColor,
        ];
        self.layer.shadowOpacity = 0.0f;
    } else {
        // Card style
        self.fillGradient.colors = @[
            (__bridge id)(dark ? [UIColor colorWithRed:0.10 green:0.14 blue:0.19 alpha:0.32]
                               : [UIColor colorWithWhite:1.0 alpha:0.48]).CGColor,
            (__bridge id)(dark ? [UIColor colorWithRed:0.08 green:0.12 blue:0.17 alpha:0.24]
                               : [UIColor colorWithWhite:1.0 alpha:0.36]).CGColor,
        ];
        self.topHighlight.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:(dark ? 0.14 : 0.44)].CGColor,
            (__bridge id)[UIColor clearColor].CGColor,
        ];
        self.rimGradient.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:(dark ? 0.46 : 0.85)].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:(dark ? 0.10 : 0.24)].CGColor,
            (__bridge id)[accent colorWithAlphaComponent:(dark ? 0.34 : 0.24)].CGColor,
        ];
        self.layer.shadowOpacity = 0.0f;
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (!previousTraitCollection ||
        [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self applyButtonAppearance];
    }
}

- (void)tintColorDidChange {
    [super tintColorDidChange];
    self.imageView.tintColor = self.tintColor;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self sendSubviewToBack:self.glassBackdrop];
    CGRect b = self.bounds;
    if (CGRectIsEmpty(b)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.glassBackdrop.frame = b;
    self.glassBackdrop.layer.cornerRadius = self.glassCornerRadius;
    self.layer.cornerRadius = self.glassCornerRadius;
    if (self.cardBlurView) self.cardBlurView.frame = b;
    self.fillGradient.frame = b;
    self.topHighlight.frame = CGRectMake(0, 0, b.size.width, MAX(14.0, b.size.height * 0.52));
    self.rimGradient.frame = b;
    self.rimMask.frame = b;
    CGRect inset = CGRectInset(b, 0.5, 0.5);
    self.rimMask.path = [UIBezierPath bezierPathWithRoundedRect:inset
                                                   cornerRadius:MAX(0, self.glassCornerRadius - 0.5)].CGPath;
    if (self.glassStyle == XYZGlassButtonStylePrimary) {
        self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:b cornerRadius:self.glassCornerRadius].CGPath;
    }
    [CATransaction commit];
    if (self.currentImage && self.tintColor) {
        self.imageView.tintColor = self.tintColor;
    }
}

- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    [UIView animateWithDuration:0.16 animations:^{
        self.alpha = enabled ? 1.0 : 0.48;
    }];
}

- (void)setHighlighted:(BOOL)highlighted {
    BOOL wasHighlighted = self.isHighlighted;
    [super setHighlighted:highlighted];
    if (wasHighlighted == highlighted) return;

    if (highlighted) {
        XYZGlassPulseImpact(UIImpactFeedbackStyleLight);
    } else {
        [self triggerGlassSheen];
    }

    if (UIAccessibilityIsReduceMotionEnabled()) {
        self.alpha = self.isEnabled ? (highlighted ? 0.78 : 1.0) : 0.48;
        return;
    }

    CGFloat scale = (self.glassStyle == XYZGlassButtonStyleCard) ? 0.975f : 0.955f;
    [UIView animateWithDuration:(highlighted ? 0.10 : 0.34)
                          delay:0
         usingSpringWithDamping:(highlighted ? 1.0 : 0.60)
          initialSpringVelocity:(highlighted ? 0.0 : 0.45)
                        options:(UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState)
                     animations:^{
        self.transform = highlighted ? CGAffineTransformMakeScale(scale, scale) : CGAffineTransformIdentity;
        if (self.glassStyle == XYZGlassButtonStyleCard) {
            self.glassBackdrop.alpha = highlighted ? 0.84 : 1.0;
        }
    } completion:nil];
}

- (void)triggerGlassSheen {
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    CGRect b = self.bounds;
    if (b.size.width < 20 || b.size.height < 12) return;

    CGFloat sw = MAX(48.0, b.size.width * 0.48);
    self.sweepLayer.frame = CGRectMake(-sw, 0, sw, b.size.height);
    [self.sweepLayer removeAllAnimations];

    CABasicAnimation *move = [CABasicAnimation animationWithKeyPath:@"position.x"];
    move.fromValue = @(-sw * 0.5);
    move.toValue = @(b.size.width + sw * 0.5);
    move.duration = 0.48;
    move.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];

    CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    fade.values = @[ @0.0, @0.95, @0.0 ];
    fade.keyTimes = @[ @0.0, @0.35, @1.0 ];
    fade.duration = 0.48;

    CAAnimationGroup *grp = [CAAnimationGroup animation];
    grp.animations = @[ move, fade ];
    grp.duration = 0.48;
    [self.sweepLayer addAnimation:grp forKey:@"ox_sheen"];
}

@end

#pragma mark - Shared Helpers

void XYZGlassInstallBackdrop(UIViewController *vc) {
    if (!vc || !vc.view) return;
    vc.view.backgroundColor = XYZGlassCanvasBaseColor();
    if ([vc isKindOfClass:[UITableViewController class]]) {
        UITableView *tv = ((UITableViewController *)vc).tableView;
        if (![tv.backgroundView isKindOfClass:[XYZGlassBackdropView class]]) {
            XYZGlassBackdropView *bg = [[XYZGlassBackdropView alloc] initWithFrame:tv.bounds];
            bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            tv.backgroundView = bg;
            tv.backgroundColor = [UIColor clearColor];
        }
        return;
    }
    for (UIView *sub in vc.view.subviews) {
        if ([sub isKindOfClass:[XYZGlassBackdropView class]]) return;
    }
    XYZGlassBackdropView *bg = [[XYZGlassBackdropView alloc] initWithFrame:vc.view.bounds];
    bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [vc.view insertSubview:bg atIndex:0];
}

void XYZGlassConfigureNavBar(UINavigationController *nav) {
    if (!nav) return;
    UINavigationBarAppearance *ap = [UINavigationBarAppearance new];
    [ap configureWithTransparentBackground];
    ap.backgroundEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial];
    ap.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:0.05 green:0.08 blue:0.12 alpha:0.42];
        }
        return [UIColor colorWithWhite:1.0 alpha:0.52];
    }];
    ap.shadowColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:0.45 green:0.92 blue:0.88 alpha:0.18];
        }
        return [UIColor colorWithRed:0.04 green:0.40 blue:0.38 alpha:0.14];
    }];
    ap.titleTextAttributes = @{
        NSFontAttributeName: XYZGlassRoundedFont(16.5, UIFontWeightSemibold),
        NSForegroundColorAttributeName: [UIColor labelColor],
    };
    nav.navigationBar.standardAppearance = ap;
    nav.navigationBar.scrollEdgeAppearance = ap;
    nav.navigationBar.compactAppearance = ap;
    nav.navigationBar.tintColor = XYZGlassAccent();
    nav.navigationBar.translucent = YES;
}

void XYZGlassStyleTextField(UITextField *field, CGFloat radius) {
    if (!field) return;
    field.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:0.14 green:0.19 blue:0.25 alpha:0.52];
        }
        return [UIColor colorWithWhite:1.0 alpha:0.68];
    }];
    field.layer.cornerRadius = radius;
    field.layer.cornerCurve = kCACornerCurveContinuous;
    field.layer.borderWidth = 0.75;
    field.layer.borderColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        if (tc.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithWhite:1.0 alpha:0.18];
        }
        return [UIColor colorWithRed:0.04 green:0.42 blue:0.40 alpha:0.16];
    }].CGColor;
}

XYZGlassCardView *XYZGlassMakeCard(CGFloat radius, BOOL elevated) {
    XYZGlassCardView *v = [[XYZGlassCardView alloc] initWithCornerRadius:radius elevated:elevated];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    return v;
}

XYZGlassCardView *XYZGlassMakePane(BOOL showRightDivider) {
    return [[XYZGlassCardView alloc] initPaneWithRightDivider:showRightDivider];
}

XYZGlassButton *XYZGlassMakePrimaryButton(NSString *title, CGFloat height, CGFloat radius) {
    XYZGlassButton *b = [[XYZGlassButton alloc] initWithGlassStyle:XYZGlassButtonStylePrimary
                                                         tintColor:XYZGlassAccent()
                                                      cornerRadius:radius];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [b setTitleColor:[[UIColor whiteColor] colorWithAlphaComponent:0.65f] forState:UIControlStateDisabled];
    b.titleLabel.font = XYZGlassRoundedFont(14.5, UIFontWeightSemibold);
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = 0.8f;
    b.translatesAutoresizingMaskIntoConstraints = NO;
    if (height > 0) [b.heightAnchor constraintEqualToConstant:height].active = YES;
    return b;
}

XYZGlassButton *XYZGlassMakeTintedButton(NSString *title, UIColor *tint, CGFloat height, CGFloat radius, CGFloat fontSize) {
    UIColor *useTint = tint ?: XYZGlassAccent();
    XYZGlassButton *b = [[XYZGlassButton alloc] initWithGlassStyle:XYZGlassButtonStyleTinted
                                                         tintColor:useTint
                                                      cornerRadius:radius];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:useTint forState:UIControlStateNormal];
    [b setTitleColor:[useTint colorWithAlphaComponent:0.55f] forState:UIControlStateDisabled];
    b.titleLabel.font = XYZGlassRoundedFont(fontSize, UIFontWeightSemibold);
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = 0.82f;
    b.translatesAutoresizingMaskIntoConstraints = NO;
    if (height > 0) [b.heightAnchor constraintEqualToConstant:height].active = YES;
    return b;
}

XYZGlassButton *XYZGlassMakeCardButton(CGFloat radius) {
    XYZGlassButton *b = [[XYZGlassButton alloc] initWithGlassStyle:XYZGlassButtonStyleCard
                                                         tintColor:XYZGlassAccent()
                                                      cornerRadius:radius];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    return b;
}

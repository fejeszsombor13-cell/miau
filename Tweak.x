// AmeLock – Tweak.x
// Rootless (Dopamine / palera1n rootless), iOS 16.x, arm64 / arm64e
// Material You / AmeOS stílusú sötét üveges UI + animált töltési effekt.

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

#pragma mark - Privát interfészek (csak deklaráció)

@interface CSCoverSheetViewController : UIViewController
@end

@interface SBFLockScreenDateView : UIView
@end

@interface CSChargingViewController : UIViewController
@end

@interface SBHomeScreenViewController : UIViewController
@end

@interface SBDockView : UIView
@property (nonatomic, readonly) UIView *backgroundView;
@end

#pragma mark - Konfiguráció / segédek

#define AME_TAG_LOCK 0xA3E101
#define AME_TAG_HOME 0xA3E102
#define AME_TAG_DOCK 0xA3E103

// Főképernyő pill eltolása a safe area tetejétől (finomhangolható)
#define AME_HOME_PILL_Y_OFFSET 2.0

typedef NS_ENUM(NSInteger, AMEStyle) {
    AMEStyleLock = 0,
    AMEStyleCompact = 1
};

static __weak UIView *gCoverHost = nil;           // a CoverSheet gyökér view-ja
static NSTimeInterval gLastFX = 0;                // töltési effekt throttle
static UIDeviceBatteryState gLastBatteryState = UIDeviceBatteryStateUnknown;

// Egyedi töltési színek: A = lila, B = cián (Low Power módban narancs / sárga)
static UIColor *AMEColorA(void) {
    if ([NSProcessInfo processInfo].isLowPowerModeEnabled)
        return [UIColor colorWithRed:1.00 green:0.55 blue:0.15 alpha:1.0];
    return [UIColor colorWithRed:0.62 green:0.42 blue:1.00 alpha:1.0];
}
static UIColor *AMEColorB(void) {
    if ([NSProcessInfo processInfo].isLowPowerModeEnabled)
        return [UIColor colorWithRed:1.00 green:0.82 blue:0.20 alpha:1.0];
    return [UIColor colorWithRed:0.25 green:0.90 blue:1.00 alpha:1.0];
}

// Valódi akkumulátoradat: -1, ha ismeretlen
static float AMEBatteryLevel(void) {
    UIDevice *d = [UIDevice currentDevice];
    if (!d.batteryMonitoringEnabled) d.batteryMonitoringEnabled = YES;
    return d.batteryLevel;
}

static BOOL AMEIsCharging(void) {
    UIDeviceBatteryState s = [UIDevice currentDevice].batteryState;
    return (s == UIDeviceBatteryStateCharging || s == UIDeviceBatteryStateFull);
}

static UIFont *AMEFont(CGFloat size, UIFontWeight weight, BOOL rounded) {
    UIFont *f = [UIFont systemFontOfSize:size weight:weight];
    if (rounded) {
        UIFontDescriptor *d = [f.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
        if (d) f = [UIFont fontWithDescriptor:d size:size];
    }
    return f;
}

static UILabel *AMELabel(UIFont *font, UIColor *color, NSTextAlignment align) {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
    l.font = font;
    l.textColor = color;
    l.textAlignment = align;
    l.backgroundColor = UIColor.clearColor;
    l.adjustsFontSizeToFitWidth = YES;
    l.minimumScaleFactor = 0.6;
    l.numberOfLines = 1;
    return l;
}

#pragma mark - AMEGlassView (sötét üveg háttér)

@interface AMEGlassView : UIView {
    UIVisualEffectView *_blur;
    UIView *_tint;
    CAGradientLayer *_highlight;
}
@property (nonatomic, assign) CGFloat radius;
@end

@implementation AMEGlassView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;

    self.clipsToBounds = YES;
    self.userInteractionEnabled = NO;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderWidth = 0.6;
    self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    _radius = 28.0;

    UIBlurEffect *eff = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
    _blur = [[UIVisualEffectView alloc] initWithEffect:eff];
    [self addSubview:_blur];

    _tint = [[UIView alloc] initWithFrame:CGRectZero];
    _tint.backgroundColor = [UIColor colorWithRed:0.04 green:0.04 blue:0.07 alpha:0.50];
    [self addSubview:_tint];

    _highlight = [CAGradientLayer layer];
    _highlight.colors = @[ (id)[UIColor colorWithWhite:1.0 alpha:0.14].CGColor,
                           (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor ];
    _highlight.startPoint = CGPointMake(0.0, 0.0);
    _highlight.endPoint = CGPointMake(0.7, 0.7);
    [_tint.layer addSublayer:_highlight];
    return self;
}

- (void)setRadius:(CGFloat)radius {
    _radius = radius;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _blur.frame = self.bounds;
    _tint.frame = self.bounds;
    _highlight.frame = self.bounds;
    self.layer.cornerRadius = _radius;
}

@end

#pragma mark - AMEClockView (két soros nagy óra + valódi akku)

@interface AMEClockView : UIView {
    AMEStyle _style;
    AMEGlassView *_glass;
    UILabel *_l1;      // óra (Lock) / HH:mm (Compact)
    UILabel *_l2;      // perc (Lock)
    UILabel *_date;
    UILabel *_batt;
    UIView *_track;
    UIView *_fill;
    UIImageView *_bolt;
    NSTimer *_timer;
    NSDateFormatter *_fmt;
    float _level;
}
- (instancetype)initWithStyle:(AMEStyle)style;
+ (CGSize)sizeForStyle:(AMEStyle)style maxWidth:(CGFloat)maxW;
@end

@implementation AMEClockView

+ (CGSize)sizeForStyle:(AMEStyle)style maxWidth:(CGFloat)maxW {
    if (style == AMEStyleCompact) return CGSizeMake(136.0, 30.0);
    return CGSizeMake(MIN(maxW - 40.0, 340.0), 274.0);
}

- (instancetype)initWithStyle:(AMEStyle)style {
    CGSize sz = [AMEClockView sizeForStyle:style maxWidth:UIScreen.mainScreen.bounds.size.width];
    self = [super initWithFrame:CGRectMake(0, 0, sz.width, sz.height)];
    if (!self) return nil;

    _style = style;
    _fmt = [[NSDateFormatter alloc] init];
    self.userInteractionEnabled = NO;

    _glass = [[AMEGlassView alloc] initWithFrame:self.bounds];
    _glass.radius = (style == AMEStyleLock) ? 36.0 : 15.0;
    [self addSubview:_glass];

    if (style == AMEStyleLock) {
        _l1 = AMELabel(AMEFont(92, UIFontWeightHeavy, YES), UIColor.whiteColor, NSTextAlignmentLeft);
        _l2 = AMELabel(AMEFont(92, UIFontWeightUltraLight, YES), [UIColor colorWithWhite:1.0 alpha:0.68], NSTextAlignmentLeft);
        _date = AMELabel(AMEFont(16, UIFontWeightMedium, NO), [UIColor colorWithWhite:1.0 alpha:0.72], NSTextAlignmentLeft);
        _batt = AMELabel(AMEFont(15, UIFontWeightSemibold, YES), UIColor.whiteColor, NSTextAlignmentLeft);
        _track = [[UIView alloc] init];
        _track.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.18];
        _track.layer.cornerRadius = 3.0;
        _track.clipsToBounds = YES;
        _fill = [[UIView alloc] init];
        _fill.layer.cornerRadius = 3.0;
        [_track addSubview:_fill];
        [self addSubview:_l1];
        [self addSubview:_l2];
        [self addSubview:_date];
        [self addSubview:_track];
    } else {
        _l1 = AMELabel(AMEFont(14, UIFontWeightSemibold, YES), UIColor.whiteColor, NSTextAlignmentLeft);
        _batt = AMELabel(AMEFont(13, UIFontWeightBold, YES), UIColor.whiteColor, NSTextAlignmentRight);
        [self addSubview:_l1];
    }
    [self addSubview:_batt];

    _bolt = [[UIImageView alloc] init];
    _bolt.contentMode = UIViewContentModeScaleAspectFit;
    [self addSubview:_bolt];

    UIDevice *dev = [UIDevice currentDevice];
    dev.batteryMonitoringEnabled = YES;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(refreshBattery) name:UIDeviceBatteryLevelDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refreshBattery) name:UIDeviceBatteryStateDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refreshBattery) name:NSProcessInfoPowerStateDidChangeNotification object:nil];

    [self refreshTime];
    [self refreshBattery];
    return self;
}

- (void)dealloc {
    [_timer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark Életciklus

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) {
        [self refreshTime];
        [self refreshBattery];
        [self startTimer];
    } else {
        [self stopTimer];
    }
}

- (void)startTimer {
    if (_timer) return;
    __weak typeof(self) ws = self;
    _timer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) {
        [ws refreshTime];
    }];
    [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)stopTimer {
    [_timer invalidate];
    _timer = nil;
}

#pragma mark Frissítés

- (void)refreshTime {
    NSDate *now = [NSDate date];
    NSLocale *loc = [NSLocale currentLocale];
    NSString *tpl = [NSDateFormatter dateFormatFromTemplate:@"j" options:0 locale:loc] ?: @"HH";
    BOOL is12 = [tpl containsString:@"a"];
    _fmt.locale = loc;

    if (_style == AMEStyleCompact) {
        _fmt.dateFormat = is12 ? @"h:mm" : @"HH:mm";
        _l1.text = [_fmt stringFromDate:now];
        return;
    }

    _fmt.dateFormat = is12 ? @"h" : @"HH";
    _l1.text = [_fmt stringFromDate:now];
    _fmt.dateFormat = @"mm";
    _l2.text = [_fmt stringFromDate:now];

    _fmt.dateFormat = [NSDateFormatter dateFormatFromTemplate:@"EEEEMMMMd" options:0 locale:loc];
    NSString *d = [_fmt stringFromDate:now];
    if (d.length > 0) {
        d = [d stringByReplacingCharactersInRange:NSMakeRange(0, 1)
                                       withString:[[d substringToIndex:1] uppercaseString]];
    }
    _date.text = d;
}

- (void)refreshBattery {
    float lvl = AMEBatteryLevel();                // valódi UIDevice adat
    BOOL charging = AMEIsCharging();
    int pct = (lvl < 0.0f) ? -1 : (int)lroundf(lvl * 100.0f);

    _batt.text = (pct < 0) ? @"--%" : [NSString stringWithFormat:@"%d%%", pct];
    _level = MAX(0.0f, MIN(1.0f, lvl));

    UIColor *c = [UIColor colorWithWhite:1.0 alpha:0.92];
    if (pct >= 0 && pct <= 20) c = [UIColor colorWithRed:1.0 green:0.36 blue:0.36 alpha:1.0];
    if ([NSProcessInfo processInfo].isLowPowerModeEnabled) c = [UIColor colorWithRed:1.0 green:0.80 blue:0.20 alpha:1.0];
    if (charging) c = AMEColorB();

    _fill.backgroundColor = c;
    _bolt.tintColor = c;
    _bolt.image = [UIImage systemImageNamed:(charging ? @"bolt.fill" : @"battery.100")];

    [UIView animateWithDuration:0.35 animations:^{
        [self updateFill];
    }];
}

- (void)updateFill {
    if (_style != AMEStyleLock) return;
    _fill.frame = CGRectMake(0, 0, _track.bounds.size.width * _level, _track.bounds.size.height);
}

#pragma mark Layout

- (void)layoutSubviews {
    [super layoutSubviews];
    _glass.frame = self.bounds;
    CGFloat w = self.bounds.size.width;

    if (_style == AMEStyleLock) {
        CGFloat p = 26.0;
        _l1.frame = CGRectMake(p, 18, w - 2 * p, 88);
        _l2.frame = CGRectMake(p, CGRectGetMaxY(_l1.frame) - 8, w - 2 * p, 88);
        _date.frame = CGRectMake(p, CGRectGetMaxY(_l2.frame) + 4, w - 2 * p, 22);
        CGFloat rowY = CGRectGetMaxY(_date.frame) + 14;
        _bolt.frame = CGRectMake(p, rowY + 2, 18, 22);
        _batt.frame = CGRectMake(p + 26, rowY, 52, 26);
        CGFloat tx = p + 26 + 58;
        _track.frame = CGRectMake(tx, rowY + 10, w - p - tx, 6);
        [self updateFill];
    } else {
        _l1.frame = CGRectMake(14, 0, 50, 30);
        _bolt.frame = CGRectMake(68, 7, 15, 16);
        _batt.frame = CGRectMake(86, 0, 40, 30);
    }
}

@end

#pragma mark - AMEChargeEffectView (animált töltési effekt)

@interface AMEChargeEffectView : UIView
+ (void)presentInHost:(UIView *)host;
@end

@implementation AMEChargeEffectView

+ (void)presentInHost:(UIView *)host {
    if (!host) return;
    __weak UIView *wh = host;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *h = wh;
        if (!h) return;
        NSTimeInterval now = CACurrentMediaTime();
        if (now - gLastFX < 3.5) return;      // dupla indítás ellen
        gLastFX = now;

        AMEChargeEffectView *fx = [[AMEChargeEffectView alloc] initWithFrame:h.bounds];
        fx.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [h addSubview:fx];
        [h bringSubviewToFront:fx];
        [fx play];
    });
}

- (void)play {
    CGRect b = self.bounds;
    CGFloat W = b.size.width, H = b.size.height;
    float lvl = AMEBatteryLevel();
    int pct = (lvl < 0.0f) ? -1 : (int)lroundf(lvl * 100.0f);
    if (lvl < 0.0f) lvl = 1.0f;

    UIColor *A = AMEColorA();
    UIColor *B = AMEColorB();
    const CFTimeInterval total = 3.4;

    self.userInteractionEnabled = NO;
    self.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.0];
    [UIView animateWithDuration:0.45 animations:^{
        self.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];
    }];

    // 1) Alulról felfelé sugárzó radiális glow
    CAGradientLayer *glow = [CAGradientLayer layer];
    glow.frame = b;
    glow.type = kCAGradientLayerRadial;
    glow.colors = @[ (id)[A colorWithAlphaComponent:0.65].CGColor,
                     (id)[B colorWithAlphaComponent:0.22].CGColor,
                     (id)UIColor.clearColor.CGColor ];
    glow.locations = @[ @0.0, @0.45, @1.0 ];
    glow.startPoint = CGPointMake(0.5, 1.0);
    glow.endPoint = CGPointMake(1.3, 0.35);
    glow.opacity = 0.0;
    [self.layer addSublayer:glow];

    CAKeyframeAnimation *gk = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    gk.values = @[ @0.0, @1.0, @0.75, @0.0 ];
    gk.keyTimes = @[ @0.0, @0.2, @0.7, @1.0 ];
    gk.duration = total;
    [glow addAnimation:gk forKey:@"glow"];

    // 2) Képernyőszél gyűrű, ami az akku valódi szintjéig töltődik
    CAShapeLayer *ring = [CAShapeLayer layer];
    ring.frame = b;
    ring.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(b, 3, 3) cornerRadius:44].CGPath;
    ring.fillColor = UIColor.clearColor.CGColor;
    ring.strokeColor = A.CGColor;
    ring.lineWidth = 6.0;
    ring.lineCap = kCALineCapRound;
    ring.shadowColor = B.CGColor;
    ring.shadowRadius = 14.0;
    ring.shadowOpacity = 0.95;
    ring.shadowOffset = CGSizeZero;
    ring.strokeEnd = lvl;
    ring.opacity = 0.0;
    [self.layer addSublayer:ring];

    CABasicAnimation *se = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
    se.fromValue = @0.0;
    se.toValue = @(lvl);
    se.duration = 1.6;
    se.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [ring addAnimation:se forKey:@"fill"];

    CAKeyframeAnimation *rk = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    rk.values = @[ @0.0, @1.0, @1.0, @0.0 ];
    rk.keyTimes = @[ @0.0, @0.1, @0.75, @1.0 ];
    rk.duration = total;
    [ring addAnimation:rk forKey:@"ringFade"];

    // 3) Táguló hullámgyűrűk
    CGFloat d = 160.0;
    for (int i = 0; i < 3; i++) {
        CAShapeLayer *r = [CAShapeLayer layer];
        r.bounds = CGRectMake(0, 0, d, d);
        r.position = CGPointMake(W / 2.0, H / 2.0);
        r.path = [UIBezierPath bezierPathWithOvalInRect:r.bounds].CGPath;
        r.fillColor = UIColor.clearColor.CGColor;
        r.strokeColor = [B colorWithAlphaComponent:0.85].CGColor;
        r.lineWidth = 3.0;
        r.opacity = 0.0;
        [self.layer addSublayer:r];

        CABasicAnimation *sc = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        sc.fromValue = @0.4;
        sc.toValue = @3.4;
        CABasicAnimation *op = [CABasicAnimation animationWithKeyPath:@"opacity"];
        op.fromValue = @0.9;
        op.toValue = @0.0;
        CAAnimationGroup *grp = [CAAnimationGroup animation];
        grp.animations = @[ sc, op ];
        grp.duration = 1.6;
        grp.beginTime = CACurrentMediaTime() + 0.15 + i * 0.4;
        grp.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [r addAnimation:grp forKey:@"ripple"];
    }

    // 4) Középen üveg chip: villám + valódi százalék
    CGFloat cs = 190.0;
    UIView *box = [[UIView alloc] initWithFrame:CGRectMake((W - cs) / 2.0, (H - cs) / 2.0, cs, cs)];
    [self addSubview:box];

    AMEGlassView *chip = [[AMEGlassView alloc] initWithFrame:box.bounds];
    chip.radius = cs / 2.0;
    [box addSubview:chip];

    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:58 weight:UIImageSymbolWeightBold];
    UIImageView *bolt = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"bolt.fill" withConfiguration:cfg]];
    bolt.tintColor = B;
    bolt.contentMode = UIViewContentModeCenter;
    bolt.frame = CGRectMake(0, 26, cs, 66);
    bolt.layer.shadowColor = B.CGColor;
    bolt.layer.shadowRadius = 12.0;
    bolt.layer.shadowOpacity = 1.0;
    bolt.layer.shadowOffset = CGSizeZero;
    [box addSubview:bolt];

    CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    pulse.fromValue = @1.0;
    pulse.toValue = @1.14;
    pulse.duration = 0.5;
    pulse.autoreverses = YES;
    pulse.repeatCount = 3;
    [bolt.layer addAnimation:pulse forKey:@"pulse"];

    UILabel *pl = AMELabel(AMEFont(52, UIFontWeightHeavy, YES), UIColor.whiteColor, NSTextAlignmentCenter);
    pl.frame = CGRectMake(10, 92, cs - 20, 50);
    pl.text = (pct < 0) ? @"--%" : [NSString stringWithFormat:@"%d%%", pct];
    [box addSubview:pl];

    UILabel *cap = AMELabel(AMEFont(12, UIFontWeightSemibold, NO), [UIColor colorWithWhite:1.0 alpha:0.7], NSTextAlignmentCenter);
    cap.frame = CGRectMake(0, 144, cs, 18);
    cap.attributedText = [[NSAttributedString alloc] initWithString:@"TÖLTÉS"
        attributes:@{ NSKernAttributeName: @3.0,
                      NSFontAttributeName: AMEFont(12, UIFontWeightSemibold, NO),
                      NSForegroundColorAttributeName: [UIColor colorWithWhite:1.0 alpha:0.7] }];
    [box addSubview:cap];

    box.alpha = 0.0;
    box.transform = CGAffineTransformMakeScale(0.6, 0.6);
    [UIView animateWithDuration:0.7 delay:0.05 usingSpringWithDamping:0.6 initialSpringVelocity:0.8
                        options:0 animations:^{
        box.alpha = 1.0;
        box.transform = CGAffineTransformIdentity;
    } completion:nil];

    // 5) Eltüntetés
    __weak typeof(self) ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((total - 0.4) * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        AMEChargeEffectView *s = ws;
        if (!s) return;
        [UIView animateWithDuration:0.4 animations:^{
            s.alpha = 0.0;
        } completion:^(BOOL f) {
            [s removeFromSuperview];
        }];
    });
}

@end

#pragma mark - Elrendezés segédek

static void AMELayoutLock(UIView *root) {
    if (!root) return;
    AMEClockView *c = (AMEClockView *)[root viewWithTag:AME_TAG_LOCK];
    if (!c) {
        c = [[AMEClockView alloc] initWithStyle:AMEStyleLock];
        c.tag = AME_TAG_LOCK;
        [root addSubview:c];
    }
    CGSize s = [AMEClockView sizeForStyle:AMEStyleLock maxWidth:root.bounds.size.width];
    CGFloat top = root.safeAreaInsets.top + 36.0;
    CGRect f = CGRectMake(floor((root.bounds.size.width - s.width) / 2.0), top, s.width, s.height);
    if (!CGRectEqualToRect(c.frame, f)) c.frame = f;
    if (root.subviews.lastObject != c) [root bringSubviewToFront:c];
}

static void AMELayoutHome(UIView *root) {
    if (!root) return;
    AMEClockView *c = (AMEClockView *)[root viewWithTag:AME_TAG_HOME];
    if (!c) {
        c = [[AMEClockView alloc] initWithStyle:AMEStyleCompact];
        c.tag = AME_TAG_HOME;
        [root addSubview:c];
    }
    CGSize s = [AMEClockView sizeForStyle:AMEStyleCompact maxWidth:root.bounds.size.width];
    CGFloat y = root.safeAreaInsets.top + AME_HOME_PILL_Y_OFFSET;
    CGRect f = CGRectMake(floor((root.bounds.size.width - s.width) / 2.0), y, s.width, s.height);
    if (!CGRectEqualToRect(c.frame, f)) c.frame = f;
    if (root.subviews.lastObject != c) [root bringSubviewToFront:c];
}

static void AMEStyleDock(UIView *dock) {
    if (!dock) return;
    if ([dock respondsToSelector:@selector(backgroundView)]) {
        UIView *bg = [(SBDockView *)dock backgroundView];
        if (bg) bg.alpha = 0.0;               // gyári dock háttér elrejtése
    }
    AMEGlassView *g = (AMEGlassView *)[dock viewWithTag:AME_TAG_DOCK];
    if (!g) {
        g = [[AMEGlassView alloc] initWithFrame:CGRectZero];
        g.tag = AME_TAG_DOCK;
        g.radius = 32.0;
        [dock insertSubview:g atIndex:0];
    }
    CGFloat w = dock.bounds.size.width;
    CGFloat h = MAX(60.0, dock.bounds.size.height - dock.safeAreaInsets.bottom - 8.0);
    CGRect f = CGRectMake(10.0, 4.0, w - 20.0, h);
    if (!CGRectEqualToRect(g.frame, f)) g.frame = f;
}

#pragma mark - HOOKOK

%group LockScreen
%hook CSCoverSheetViewController

- (void)viewDidLoad {
    %orig;
    gCoverHost = self.view;
    AMELayoutLock(self.view);
}

- (void)viewDidLayoutSubviews {
    %orig;
    AMELayoutLock(self.view);
}

%end
%end

%group DateView
%hook SBFLockScreenDateView

// A gyári óra / dátum láthatatlan marad, helyette az AmeLock kártya látszik
- (void)setAlpha:(CGFloat)alpha {
    %orig(0.0);
}

- (void)didMoveToWindow {
    %orig;
    self.alpha = 0.0;
}

%end
%end

%group HomeScreen
%hook SBHomeScreenViewController

- (void)viewDidLoad {
    %orig;
    AMELayoutHome(self.view);
}

- (void)viewDidLayoutSubviews {
    %orig;
    AMELayoutHome(self.view);
}

%end
%end

%group Dock
%hook SBDockView

- (void)layoutSubviews {
    %orig;
    AMEStyleDock(self);
}

%end
%end

%group Charging
%hook CSChargingViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    // A gyári töltés-animáció elemeinek elrejtése
    for (UIView *sub in self.view.subviews) {
        if (![sub isKindOfClass:[AMEChargeEffectView class]]) sub.alpha = 0.0;
    }
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (AMEIsCharging()) {
        UIView *host = self.view.window ?: self.view;
        [AMEChargeEffectView presentInHost:host];
    }
}

%end
%end

#pragma mark - Konstruktor

%ctor {
    @autoreleasepool {
        [UIDevice currentDevice].batteryMonitoringEnabled = YES;
        gLastBatteryState = [UIDevice currentDevice].batteryState;

        // Biztonságos init: csak a létező osztályokat hookoljuk
        if (objc_getClass("CSCoverSheetViewController")) { %init(LockScreen); }
        if (objc_getClass("SBFLockScreenDateView"))      { %init(DateView); }
        if (objc_getClass("SBHomeScreenViewController")) { %init(HomeScreen); }
        if (objc_getClass("SBDockView"))                 { %init(Dock); }
        if (objc_getClass("CSChargingViewController"))   { %init(Charging); }

        // Fallback / kiegészítés: töltő csatlakoztatásakor effekt a zárolt képernyőn
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIDeviceBatteryStateDidChangeNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *n) {
            UIDeviceBatteryState s = [UIDevice currentDevice].batteryState;
            BOOL was = (gLastBatteryState == UIDeviceBatteryStateCharging ||
                        gLastBatteryState == UIDeviceBatteryStateFull);
            BOOL now = (s == UIDeviceBatteryStateCharging || s == UIDeviceBatteryStateFull);
            gLastBatteryState = s;

            if (!was && now) {
                UIView *host = gCoverHost;
                UIWindow *w = host.window;
                if (w && !w.hidden && host.alpha > 0.01) {
                    [AMEChargeEffectView presentInHost:w];
                }
            }
        }];
    }
}


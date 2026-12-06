// AmeOS – Tweak.x
// Teljes képernyős záróképernyő + főképernyő csere
// Rootless (Dopamine / palera1n rootless), iOS 16.7.x, arm64 / arm64e
// Pasztell-üveges Material You stílus, élő színválasztó (NSUserDefaults)

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#include <mach/mach.h>

#pragma mark - Privát Apple osztályok deklarációi (fordításhoz)

@interface SBFLockScreenDateView : UIView
@end

@interface CSCoverSheetViewController : UIViewController
@end

@interface SBDashBoardViewController : UIViewController
@end

@interface SBHomeScreenViewController : UIViewController
@end

@interface SBIconController : NSObject
+ (instancetype)sharedInstance;
@end

@interface SBRootFolderView : UIView
@end

@interface SBDockView : UIView
@end

@interface UIApplication (AmeOSPrivate)
- (BOOL)launchApplicationWithIdentifier:(NSString *)identifier suspended:(BOOL)suspended;
@end

@interface LSApplicationWorkspace : NSObject
+ (instancetype)defaultWorkspace;
- (BOOL)openApplicationWithBundleID:(NSString *)bundleID;
- (BOOL)applicationIsInstalled:(NSString *)bundleID;
@end

#pragma mark - Konstansok / globális segédek

#define AME_TAG_LOCK 0xA30501
#define AME_TAG_HOME 0xA30502

static const void *kAMELockKey = &kAMELockKey;
static const void *kAMEHomeKey = &kAMEHomeKey;

static NSString * const kAMEThemeChanged = @"AmeOSThemeChanged";
static NSString * const kAMEThemeKey = @"themeIndex";
static NSString * const kAMEHueKey = @"rgbHue";

static NSUserDefaults *AMEDefaults(void) {
    static NSUserDefaults *d;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        d = [[NSUserDefaults alloc] initWithSuiteName:@"com.example.ameos"];
    });
    return d;
}

static float AMEBatteryLevel(void) {
    UIDevice *d = [UIDevice currentDevice];
    if (!d.batteryMonitoringEnabled) d.batteryMonitoringEnabled = YES;
    return d.batteryLevel;                      // valódi adat, -1 ha ismeretlen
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
    l.minimumScaleFactor = 0.5;
    l.numberOfLines = 1;
    return l;
}

static UIColor *AMEMix(UIColor *a, UIColor *b, CGFloat t) {
    CGFloat r1 = 0, g1 = 0, b1 = 0, a1 = 0, r2 = 0, g2 = 0, b2 = 0, a2 = 0;
    [a getRed:&r1 green:&g1 blue:&b1 alpha:&a1];
    [b getRed:&r2 green:&g2 blue:&b2 alpha:&a2];
    return [UIColor colorWithRed:r1 + (r2 - r1) * t
                           green:g1 + (g2 - g1) * t
                            blue:b1 + (b2 - b1) * t
                           alpha:1.0];
}

static void AMETimeStrings(NSDateFormatter *f, NSString **hour, NSString **minute, NSString **date) {
    NSDate *now = [NSDate date];
    NSLocale *loc = [NSLocale currentLocale];
    NSString *tpl = [NSDateFormatter dateFormatFromTemplate:@"j" options:0 locale:loc] ?: @"HH";
    BOOL is12 = [tpl containsString:@"a"];
    f.locale = loc;

    f.dateFormat = is12 ? @"h" : @"HH";
    if (hour) *hour = [f stringFromDate:now];
    f.dateFormat = @"mm";
    if (minute) *minute = [f stringFromDate:now];

    f.dateFormat = [NSDateFormatter dateFormatFromTemplate:@"EEEEMMMMd" options:0 locale:loc];
    NSString *d = [f stringFromDate:now];
    if (d.length > 0) {
        d = [d stringByReplacingCharactersInRange:NSMakeRange(0, 1)
                                       withString:[[d substringToIndex:1] uppercaseString]];
    }
    if (date) *date = d;
}

#pragma mark - Rendszer-adatok (kártya)

static NSString *AMEStorageText(void) {
    NSDictionary *a = [[NSFileManager defaultManager] attributesOfFileSystemForPath:@"/var" error:nil];
    double free = [a[NSFileSystemFreeSize] doubleValue];
    return [NSString stringWithFormat:@"%.0f GB", free / 1e9];
}

static NSString *AMERamText(void) {
    mach_port_t host = mach_host_self();
    vm_size_t ps = 0;
    host_page_size(host, &ps);
    vm_statistics64_data_t vm;
    mach_msg_type_number_t cnt = HOST_VM_INFO64_COUNT;
    if (host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vm, &cnt) != KERN_SUCCESS) return @"--";
    double used = ((double)vm.active_count + (double)vm.wire_count + (double)vm.compressor_page_count) * (double)ps;
    double total = (double)[NSProcessInfo processInfo].physicalMemory;
    if (total <= 0) return @"--";
    return [NSString stringWithFormat:@"%d%%", (int)lround(MIN(1.0, used / total) * 100.0)];
}

static NSString *AMEThermalText(void) {
    switch ([NSProcessInfo processInfo].thermalState) {
        case NSProcessInfoThermalStateFair:     return @"Meleg";
        case NSProcessInfoThermalStateSerious:  return @"Forró";
        case NSProcessInfoThermalStateCritical: return @"Kritikus";
        default:                                return @"Normál";
    }
}

#pragma mark - Alkalmazás indítás / zseblámpa

static BOOL AMELaunchApp(NSString *bid) {
    Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
    id ws = wsClass ? [(id)wsClass defaultWorkspace] : nil;

    // Nincs telepítve? Akkor jelezzük (rázkódás)
    if (ws && [ws respondsToSelector:@selector(applicationIsInstalled:)]) {
        if (![ws applicationIsInstalled:bid]) return NO;
    }

    UIApplication *app = [UIApplication sharedApplication];
    if ([app respondsToSelector:@selector(launchApplicationWithIdentifier:suspended:)]) {
        [app launchApplicationWithIdentifier:bid suspended:NO];
        return YES;
    }
    if (ws && [ws respondsToSelector:@selector(openApplicationWithBundleID:)]) {
        return [ws openApplicationWithBundleID:bid];
    }
    return NO;
}

static BOOL AMETorchIsOn(void) {
    AVCaptureDevice *dev = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    return (dev && dev.hasTorch && dev.torchMode == AVCaptureTorchModeOn);
}

static BOOL AMEToggleTorch(void) {
    AVCaptureDevice *dev = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!dev || !dev.hasTorch) return NO;
    NSError *err = nil;
    if (![dev lockForConfiguration:&err]) return NO;
    BOOL wasOn = (dev.torchMode == AVCaptureTorchModeOn);
    if (wasOn) {
        dev.torchMode = AVCaptureTorchModeOff;
    } else {
        [dev setTorchModeOnWithLevel:1.0 error:nil];
    }
    [dev unlockForConfiguration];
    return !wasOn;
}

#pragma mark - AMETheme (színek, NSUserDefaults, RGB mód)

@interface AMETheme : NSObject {
    NSInteger _index;
    CGFloat _hue;
    CADisplayLink *_link;
}
+ (instancetype)shared;
+ (NSArray<NSString *> *)names;
+ (UIColor *)baseColorAt:(NSInteger)i;
- (NSInteger)index;
- (void)setIndex:(NSInteger)index;
- (UIColor *)accent;
- (UIColor *)accent2;
- (UIColor *)top;
- (UIColor *)bottom;
- (UIColor *)deep;
- (UIColor *)mid;
@end

static void AMEPostThemeChange(BOOL animated) {
    [CATransaction begin];
    [CATransaction setDisableActions:!animated];
    [CATransaction setAnimationDuration:0.5];
    [UIView animateWithDuration:(animated ? 0.4 : 0.0)
                          delay:0
                        options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        [[NSNotificationCenter defaultCenter] postNotificationName:kAMEThemeChanged object:nil];
    } completion:nil];
    [CATransaction commit];
}

@implementation AMETheme

+ (instancetype)shared {
    static AMETheme *t;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [[AMETheme alloc] init]; });
    return t;
}

+ (NSArray<NSString *> *)names {
    return @[ @"Lila", @"Kék", @"Menta zöld", @"Naplemente narancs", @"Korall piros", @"RGB – folyamatos" ];
}

+ (UIColor *)baseColorAt:(NSInteger)i {
    switch (i) {
        case 1:  return [UIColor colorWithRed:0.25 green:0.55 blue:1.00 alpha:1];
        case 2:  return [UIColor colorWithRed:0.20 green:0.80 blue:0.60 alpha:1];
        case 3:  return [UIColor colorWithRed:1.00 green:0.55 blue:0.20 alpha:1];
        case 4:  return [UIColor colorWithRed:1.00 green:0.38 blue:0.40 alpha:1];
        default: return [UIColor colorWithRed:0.58 green:0.40 blue:1.00 alpha:1];
    }
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    NSUserDefaults *d = AMEDefaults();
    id v = [d objectForKey:kAMEThemeKey];
    _index = v ? MAX(0, MIN(5, [v integerValue])) : 0;
    id h = [d objectForKey:kAMEHueKey];
    _hue = h ? (CGFloat)[h doubleValue] : 0.75;
    if (_index == 5) [self startLink];
    return self;
}

- (NSInteger)index { return _index; }

- (void)setIndex:(NSInteger)index {
    index = MAX(0, MIN(5, index));
    NSUserDefaults *d = AMEDefaults();
    if (_index == 5) [d setDouble:_hue forKey:kAMEHueKey];
    _index = index;
    [d setInteger:index forKey:kAMEThemeKey];
    [d synchronize];
    if (index == 5) [self startLink]; else [self stopLink];
    AMEPostThemeChange(YES);
}

- (void)startLink {
    if (_link) return;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
    _link.preferredFramesPerSecond = 15;
    [_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)stopLink {
    [_link invalidate];
    _link = nil;
}

- (void)step:(CADisplayLink *)l {
    _hue += 0.0025;
    if (_hue >= 1.0) _hue -= 1.0;
    AMEPostThemeChange(NO);
}

- (UIColor *)accent {
    if (_index == 5) return [UIColor colorWithHue:_hue saturation:0.62 brightness:1.0 alpha:1.0];
    return [AMETheme baseColorAt:_index];
}

- (UIColor *)accent2 {
    CGFloat h = 0, s = 0, b = 0, a = 0;
    [[self accent] getHue:&h saturation:&s brightness:&b alpha:&a];
    return [UIColor colorWithHue:fmod(h + 0.09, 1.0) saturation:s brightness:b alpha:1.0];
}

- (UIColor *)top {
    return AMEMix([self accent], [UIColor colorWithRed:1 green:1 blue:1 alpha:1], 0.58);
}

- (UIColor *)bottom {
    return AMEMix([self accent2], [UIColor colorWithRed:1 green:1 blue:1 alpha:1], 0.72);
}

- (UIColor *)deep {
    CGFloat h = 0, s = 0, b = 0, a = 0;
    [[self accent] getHue:&h saturation:&s brightness:&b alpha:&a];
    return [UIColor colorWithHue:h saturation:MIN(1.0, s * 0.9 + 0.1) brightness:0.20 alpha:1.0];
}

- (UIColor *)mid {
    CGFloat h = 0, s = 0, b = 0, a = 0;
    [[self accent] getHue:&h saturation:&s brightness:&b alpha:&a];
    return [UIColor colorWithHue:h saturation:0.75 brightness:0.48 alpha:1.0];
}

@end

#pragma mark - AMEGlassView (sötét / világos üveg)

@interface AMEGlassView : UIView {
    UIVisualEffectView *_blur;
    UIView *_tint;
    CAGradientLayer *_highlight;
}
@property (nonatomic, assign) CGFloat radius;
- (instancetype)initWithFrame:(CGRect)frame dark:(BOOL)dark;
@end

@implementation AMEGlassView

- (instancetype)initWithFrame:(CGRect)frame {
    return [self initWithFrame:frame dark:YES];
}

- (instancetype)initWithFrame:(CGRect)frame dark:(BOOL)dark {
    self = [super initWithFrame:frame];
    if (!self) return nil;

    self.clipsToBounds = YES;
    self.userInteractionEnabled = NO;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderWidth = 0.7;
    _radius = 28.0;

    UIBlurEffectStyle st = dark ? UIBlurEffectStyleSystemUltraThinMaterialDark
                                : UIBlurEffectStyleSystemThinMaterialLight;
    _blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:st]];
    [self addSubview:_blur];

    _tint = [[UIView alloc] init];
    _tint.backgroundColor = dark ? [UIColor colorWithRed:0.04 green:0.04 blue:0.07 alpha:0.52]
                                 : [UIColor colorWithWhite:1.0 alpha:0.30];
    [self addSubview:_tint];

    self.layer.borderColor = (dark ? [UIColor colorWithWhite:1.0 alpha:0.16]
                                   : [UIColor colorWithWhite:1.0 alpha:0.60]).CGColor;

    _highlight = [CAGradientLayer layer];
    _highlight.colors = @[ (id)[UIColor colorWithWhite:1.0 alpha:(dark ? 0.14 : 0.40)].CGColor,
                           (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor ];
    _highlight.startPoint = CGPointMake(0.0, 0.0);
    _highlight.endPoint = CGPointMake(0.7, 0.8);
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

#pragma mark - AMEBackdropView (pasztell animált háttér)

@interface AMEBackdropView : UIView {
    CAGradientLayer *_bg;
    NSArray<CAGradientLayer *> *_orbs;
    BOOL _animated;
}
@end

@implementation AMEBackdropView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.userInteractionEnabled = NO;
    self.clipsToBounds = YES;

    _bg = [CAGradientLayer layer];
    _bg.startPoint = CGPointMake(0.2, 0.0);
    _bg.endPoint = CGPointMake(0.8, 1.0);
    [self.layer addSublayer:_bg];

    NSMutableArray *orbs = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        CAGradientLayer *o = [CAGradientLayer layer];
        o.type = kCAGradientLayerRadial;
        o.startPoint = CGPointMake(0.5, 0.5);
        o.endPoint = CGPointMake(1.0, 1.0);
        [self.layer addSublayer:o];
        [orbs addObject:o];
    }
    _orbs = orbs;

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyTheme)
                                                 name:kAMEThemeChanged object:nil];
    [self applyTheme];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)applyTheme {
    AMETheme *t = [AMETheme shared];
    _bg.colors = @[ (id)t.top.CGColor, (id)t.bottom.CGColor ];
    UIColor *c0 = [t.accent colorWithAlphaComponent:0.60];
    UIColor *c1 = [t.accent2 colorWithAlphaComponent:0.55];
    UIColor *c2 = [UIColor colorWithWhite:1.0 alpha:0.60];
    UIColor *clear = [UIColor colorWithWhite:1.0 alpha:0.0];
    NSArray *cols = @[ c0, c1, c2 ];
    for (int i = 0; i < 3; i++) {
        _orbs[i].colors = @[ (id)[cols[i] CGColor], (id)clear.CGColor ];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    _bg.frame = self.bounds;
    if (W <= 0) return;

    CGFloat sizes[3] = { W * 1.0, W * 0.85, W * 0.75 };
    CGPoint pos[3] = { CGPointMake(W * 0.15, H * 0.12), CGPointMake(W * 0.92, H * 0.52), CGPointMake(W * 0.30, H * 0.95) };
    for (int i = 0; i < 3; i++) {
        CAGradientLayer *o = _orbs[i];
        o.bounds = CGRectMake(0, 0, sizes[i], sizes[i]);
        o.position = pos[i];
        if (!_animated) {
            CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"position"];
            a.fromValue = [NSValue valueWithCGPoint:pos[i]];
            a.toValue = [NSValue valueWithCGPoint:CGPointMake(pos[i].x + (i % 2 ? -40 : 46), pos[i].y + (i == 1 ? 60 : -52))];
            a.duration = 9.0 + i * 3.5;
            a.autoreverses = YES;
            a.repeatCount = HUGE_VALF;
            a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            [o addAnimation:a forKey:@"drift"];
        }
    }
    _animated = YES;
}

@end

#pragma mark - AMERoundButton (kerek üveg gomb)

@interface AMERoundButton : UIControl {
    AMEGlassView *_glass;
    UIView *_fillDot;
    UIImageView *_icon;
    BOOL _active;
}
@property (nonatomic, copy) void (^onTap)(void);
@property (nonatomic, assign) BOOL active;
- (instancetype)initWithSymbol:(NSString *)symbol diameter:(CGFloat)d;
@end

@implementation AMERoundButton

- (instancetype)initWithSymbol:(NSString *)symbol diameter:(CGFloat)d {
    self = [super initWithFrame:CGRectMake(0, 0, d, d)];
    if (!self) return nil;

    _glass = [[AMEGlassView alloc] initWithFrame:self.bounds dark:YES];
    _glass.radius = d / 2.0;
    _glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_glass];

    _fillDot = [[UIView alloc] initWithFrame:self.bounds];
    _fillDot.layer.cornerRadius = d / 2.0;
    _fillDot.alpha = 0.0;
    _fillDot.userInteractionEnabled = NO;
    [self addSubview:_fillDot];

    _icon = [[UIImageView alloc] initWithFrame:self.bounds];
    _icon.contentMode = UIViewContentModeCenter;
    _icon.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:d * 0.38
                                                                                          weight:UIImageSymbolWeightSemibold];
    UIImage *img = [UIImage systemImageNamed:symbol] ?: [UIImage systemImageNamed:@"circle.fill"];
    _icon.image = img;
    [self addSubview:_icon];

    [self addTarget:self action:@selector(touchDown)
   forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [self addTarget:self action:@selector(touchUp)
   forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
    [self addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyTheme)
                                                 name:kAMEThemeChanged object:nil];
    [self applyTheme];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)setActive:(BOOL)active {
    _active = active;
    [UIView animateWithDuration:0.25 animations:^{ [self applyTheme]; }];
}

- (BOOL)active { return _active; }

- (void)applyTheme {
    AMETheme *t = [AMETheme shared];
    _fillDot.backgroundColor = t.accent;
    _fillDot.alpha = _active ? 1.0 : 0.0;
    _icon.tintColor = _active ? UIColor.whiteColor : t.accent;
}

- (void)touchDown {
    [UIView animateWithDuration:0.12 animations:^{ self.transform = CGAffineTransformMakeScale(0.9, 0.9); }];
}

- (void)touchUp {
    [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:0.55 initialSpringVelocity:0.8
                        options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{ self.transform = CGAffineTransformIdentity; } completion:nil];
}

- (void)tapped {
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    if (self.onTap) self.onTap();
}

@end

#pragma mark - AMETileView (nagy üveg alkalmazás-csempe)

@interface AMETileView : UIControl {
    AMEGlassView *_glass;
    UIView *_iconBG;
    CAGradientLayer *_grad;
    UIImageView *_icon;
    UILabel *_title;
    NSString *_bid;
}
- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol bundleID:(NSString *)bid;
@end

@implementation AMETileView

- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol bundleID:(NSString *)bid {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    _bid = [bid copy];

    _glass = [[AMEGlassView alloc] initWithFrame:CGRectZero dark:NO];
    [self addSubview:_glass];

    _iconBG = [[UIView alloc] init];
    _iconBG.userInteractionEnabled = NO;
    _iconBG.clipsToBounds = YES;
    _iconBG.layer.cornerCurve = kCACornerCurveContinuous;
    _grad = [CAGradientLayer layer];
    _grad.startPoint = CGPointMake(0, 0);
    _grad.endPoint = CGPointMake(1, 1);
    [_iconBG.layer addSublayer:_grad];
    [self addSubview:_iconBG];

    _icon = [[UIImageView alloc] init];
    _icon.contentMode = UIViewContentModeCenter;
    _icon.tintColor = UIColor.whiteColor;
    _icon.image = [UIImage systemImageNamed:symbol] ?: [UIImage systemImageNamed:@"square.fill"];
    [self addSubview:_icon];

    _title = AMELabel(AMEFont(17, UIFontWeightBold, YES), UIColor.blackColor, NSTextAlignmentLeft);
    _title.text = title;
    [self addSubview:_title];

    [self addTarget:self action:@selector(touchDown)
   forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [self addTarget:self action:@selector(touchUp)
   forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
    [self addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyTheme)
                                                 name:kAMEThemeChanged object:nil];
    [self applyTheme];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)applyTheme {
    AMETheme *t = [AMETheme shared];
    _grad.colors = @[ (id)t.accent.CGColor, (id)t.accent2.CGColor ];
    _title.textColor = t.deep;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    _glass.frame = self.bounds;
    _glass.radius = MIN(h * 0.36, 30.0);

    CGFloat s = MIN(h - 22.0, 66.0);
    _iconBG.frame = CGRectMake(12, (h - s) / 2.0, s, s);
    _iconBG.layer.cornerRadius = s * 0.34;
    _grad.frame = _iconBG.bounds;
    _icon.frame = _iconBG.frame;
    _icon.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:s * 0.44
                                                                                          weight:UIImageSymbolWeightSemibold];
    CGFloat tx = 12 + s + 12;
    _title.frame = CGRectMake(tx, 0, MAX(10, w - tx - 10), h);
}

- (void)touchDown {
    [UIView animateWithDuration:0.12 animations:^{ self.transform = CGAffineTransformMakeScale(0.95, 0.95); }];
}

- (void)touchUp {
    [UIView animateWithDuration:0.4 delay:0 usingSpringWithDamping:0.5 initialSpringVelocity:0.8
                        options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{ self.transform = CGAffineTransformIdentity; } completion:nil];
}

- (void)tapped {
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    if (!AMELaunchApp(_bid)) [self shake];
}

- (void)shake {
    CAKeyframeAnimation *k = [CAKeyframeAnimation animationWithKeyPath:@"transform.translation.x"];
    k.values = @[ @0, @-9, @9, @-6, @6, @-3, @3, @0 ];
    k.duration = 0.45;
    [self.layer addAnimation:k forKey:@"shake"];
}

@end

#pragma mark - AMEThemePanel (lebegő élő színválasztó)

@interface AMEThemePanel : UIView <UIGestureRecognizerDelegate> {
    UIView *_holder;
    AMEGlassView *_card;
    NSMutableArray<UIControl *> *_rows;
}
+ (void)toggleInRoot:(UIView *)root anchor:(CGRect)anchor;
@end

static __weak AMEThemePanel *gPanel = nil;

@implementation AMEThemePanel

+ (void)toggleInRoot:(UIView *)root anchor:(CGRect)anchor {
    if (!root) return;
    AMEThemePanel *existing = gPanel;
    if (existing) {
        [existing dismiss];
        return;
    }
    AMEThemePanel *p = [[AMEThemePanel alloc] initWithFrame:root.bounds anchor:anchor];
    p.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [root addSubview:p];
    gPanel = p;
    [p present];
}

- (instancetype)initWithFrame:(CGRect)f anchor:(CGRect)a {
    self = [super initWithFrame:f];
    if (!self) return nil;

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismiss)];
    tap.delegate = self;
    [self addGestureRecognizer:tap];

    NSArray<NSString *> *names = [AMETheme names];
    CGFloat cw = 264, rowH = 48, head = 52;
    CGFloat ch = head + names.count * rowH + 8;
    CGFloat x = MIN(CGRectGetMaxX(a), f.size.width - 12) - cw;
    CGFloat y = MAX(60.0, CGRectGetMinY(a) - 12 - ch);

    _holder = [[UIView alloc] init];
    _holder.layer.anchorPoint = CGPointMake(1.0, 1.0);
    _holder.frame = CGRectMake(x, y, cw, ch);
    [self addSubview:_holder];

    _card = [[AMEGlassView alloc] initWithFrame:_holder.bounds dark:YES];
    _card.radius = 28.0;
    [_holder addSubview:_card];

    UILabel *title = AMELabel(AMEFont(17, UIFontWeightHeavy, YES), UIColor.whiteColor, NSTextAlignmentLeft);
    title.text = @"AmeOS színek";
    title.frame = CGRectMake(22, 16, cw - 44, 24);
    [_holder addSubview:title];

    _rows = [NSMutableArray array];
    for (NSUInteger i = 0; i < names.count; i++) {
        UIControl *row = [[UIControl alloc] initWithFrame:CGRectMake(10, head + i * rowH, cw - 20, rowH - 4)];
        row.tag = (NSInteger)i;
        row.layer.cornerRadius = 18.0;
        row.layer.cornerCurve = kCACornerCurveContinuous;
        [row addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];

        CGFloat rh = rowH - 4;
        UIView *sw = [[UIView alloc] initWithFrame:CGRectMake(10, (rh - 30) / 2.0, 30, 30)];
        sw.tag = 1;
        sw.userInteractionEnabled = NO;
        sw.layer.cornerRadius = 15.0;
        sw.clipsToBounds = YES;
        sw.layer.borderWidth = 2.5;
        if (i < 5) {
            sw.backgroundColor = [AMETheme baseColorAt:(NSInteger)i];
        } else {
            CAGradientLayer *g = [CAGradientLayer layer];
            g.frame = sw.bounds;
            g.type = kCAGradientLayerConic;
            g.startPoint = CGPointMake(0.5, 0.5);
            g.endPoint = CGPointMake(0.5, 0.0);
            NSMutableArray *cols = [NSMutableArray array];
            for (int k = 0; k <= 6; k++) {
                [cols addObject:(id)[UIColor colorWithHue:k / 6.0 saturation:0.65 brightness:1.0 alpha:1.0].CGColor];
            }
            g.colors = cols;
            [sw.layer addSublayer:g];
        }
        [row addSubview:sw];

        UILabel *nl = AMELabel(AMEFont(15, UIFontWeightSemibold, YES), UIColor.whiteColor, NSTextAlignmentLeft);
        nl.text = names[i];
        nl.frame = CGRectMake(52, 0, cw - 20 - 52 - 40, rh);
        [row addSubview:nl];

        UIImageView *ck = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark"]];
        ck.tag = 2;
        ck.tintColor = UIColor.whiteColor;
        ck.contentMode = UIViewContentModeCenter;
        ck.frame = CGRectMake(cw - 20 - 38, 0, 28, rh);
        [row addSubview:ck];

        [_holder addSubview:row];
        [_rows addObject:row];
    }
    [self refreshChecks];
    return self;
}

- (void)refreshChecks {
    NSInteger idx = [[AMETheme shared] index];
    for (UIControl *row in _rows) {
        BOOL sel = (row.tag == idx);
        row.backgroundColor = sel ? [UIColor colorWithWhite:1.0 alpha:0.12] : UIColor.clearColor;
        [row viewWithTag:2].hidden = !sel;
        [row viewWithTag:1].layer.borderColor = (sel ? UIColor.whiteColor : UIColor.clearColor).CGColor;
    }
}

- (void)rowTapped:(UIControl *)row {
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    [[AMETheme shared] setIndex:row.tag];      // mentés NSUserDefaults-ba + az egész UI átszínezése
    [self refreshChecks];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldReceiveTouch:(UITouch *)touch {
    return ![touch.view isDescendantOfView:_holder];
}

- (void)present {
    _holder.alpha = 0.0;
    _holder.transform = CGAffineTransformMakeScale(0.7, 0.7);
    [UIView animateWithDuration:0.5 delay:0 usingSpringWithDamping:0.72 initialSpringVelocity:0.7
                        options:0 animations:^{
        self->_holder.alpha = 1.0;
        self->_holder.transform = CGAffineTransformIdentity;
    } completion:nil];
}

- (void)dismiss {
    gPanel = nil;
    [UIView animateWithDuration:0.22 animations:^{
        self->_holder.alpha = 0.0;
        self->_holder.transform = CGAffineTransformMakeScale(0.8, 0.8);
    } completion:^(BOOL f) {
        [self removeFromSuperview];
    }];
}

@end

#pragma mark - AMECapsuleView (sötét üveges Élő Kapszula)

@interface AMECapsuleView : UIView {
    AMEGlassView *_glass;
    UIView *_iconBG;
    UIImageView *_icon;
    UILabel *_pct;
    UILabel *_status;
    UIView *_track;
    UIView *_fill;
    CAGradientLayer *_shimmer;
    float _level;
    BOOL _charging;
    BOOL _inited;
}
@end

@implementation AMECapsuleView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.userInteractionEnabled = NO;

    _glass = [[AMEGlassView alloc] initWithFrame:self.bounds dark:YES];
    [self addSubview:_glass];

    _iconBG = [[UIView alloc] init];
    [self addSubview:_iconBG];
    _icon = [[UIImageView alloc] init];
    _icon.contentMode = UIViewContentModeCenter;
    _icon.tintColor = UIColor.whiteColor;
    _icon.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightBold];
    [_iconBG addSubview:_icon];

    _pct = AMELabel(AMEFont(23, UIFontWeightHeavy, YES), UIColor.whiteColor, NSTextAlignmentLeft);
    [self addSubview:_pct];
    _status = AMELabel(AMEFont(11, UIFontWeightBold, NO), [UIColor colorWithWhite:1.0 alpha:0.65], NSTextAlignmentRight);
    [self addSubview:_status];

    _track = [[UIView alloc] init];
    _track.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.16];
    _track.layer.cornerRadius = 3.0;
    _track.clipsToBounds = YES;
    [self addSubview:_track];

    _fill = [[UIView alloc] init];
    _fill.layer.cornerRadius = 3.0;
    [_track addSubview:_fill];

    _shimmer = [CAGradientLayer layer];
    _shimmer.colors = @[ (id)[UIColor colorWithWhite:1 alpha:0].CGColor,
                         (id)[UIColor colorWithWhite:1 alpha:0.85].CGColor,
                         (id)[UIColor colorWithWhite:1 alpha:0].CGColor ];
    _shimmer.startPoint = CGPointMake(0, 0.5);
    _shimmer.endPoint = CGPointMake(1, 0.5);
    _shimmer.bounds = CGRectMake(0, 0, 46, 6);
    _shimmer.position = CGPointMake(-23, 3);
    _shimmer.hidden = YES;
    [_track.layer addSublayer:_shimmer];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(refresh) name:UIDeviceBatteryLevelDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refresh) name:UIDeviceBatteryStateDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refresh) name:NSProcessInfoPowerStateDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(applyTheme) name:kAMEThemeChanged object:nil];

    [self refresh];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)refresh {
    float lvl = AMEBatteryLevel();
    UIDeviceBatteryState s = [UIDevice currentDevice].batteryState;
    BOOL chg = AMEIsCharging();
    int pct = (lvl < 0.0f) ? -1 : (int)lroundf(lvl * 100.0f);

    _pct.text = (pct < 0) ? @"--%" : [NSString stringWithFormat:@"%d%%", pct];
    _status.text = (s == UIDeviceBatteryStateFull) ? @"TELE" : (chg ? @"TÖLTÉS" : @"AKKU");
    _level = MAX(0.0f, MIN(1.0f, lvl));

    NSString *sym = chg ? @"bolt.fill" : (pct > 75 ? @"battery.100" : (pct > 50 ? @"battery.75" : (pct > 25 ? @"battery.50" : @"battery.25")));
    _icon.image = [UIImage systemImageNamed:sym];

    BOOL started = (chg && !_charging && _inited);
    _charging = chg;
    _inited = YES;

    [self applyTheme];
    [self setNeedsLayout];
    [self updateChargeFX];
    if (started) [self burst];
}

- (void)applyTheme {
    AMETheme *t = [AMETheme shared];
    _iconBG.backgroundColor = t.accent;
    float lvl = _level;
    UIColor *fc = [UIColor colorWithWhite:1.0 alpha:0.92];
    if (!_charging && lvl <= 0.20f && lvl >= 0.0f) fc = [UIColor colorWithRed:1.0 green:0.36 blue:0.36 alpha:1.0];
    if (_charging) fc = t.accent;
    _fill.backgroundColor = fc;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    _glass.frame = self.bounds;
    _glass.radius = h / 2.0;

    CGFloat ib = 36.0;
    _iconBG.frame = CGRectMake(14, (h - ib) / 2.0, ib, ib);
    _iconBG.layer.cornerRadius = ib / 2.0;
    _icon.frame = _iconBG.bounds;

    CGFloat tx = 14 + ib + 10;
    _pct.frame = CGRectMake(tx, 9, 74, 28);
    _status.frame = CGRectMake(tx + 74, 13, MAX(10, w - tx - 74 - 18), 16);
    _track.frame = CGRectMake(tx, h - 20, MAX(10, w - tx - 20), 6);
    _fill.frame = CGRectMake(0, 0, _track.bounds.size.width * _level, 6);
    [self updateChargeFX];
}

// Töltés közbeni folyamatos animáció (idempotens)
- (void)updateChargeFX {
    if (_charging && _track.bounds.size.width > 1) {
        _shimmer.hidden = NO;
        if (![_shimmer animationForKey:@"s"]) {
            CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"position.x"];
            a.fromValue = @(-23);
            a.toValue = @(_track.bounds.size.width + 23);
            a.duration = 1.5;
            a.repeatCount = HUGE_VALF;
            [_shimmer addAnimation:a forKey:@"s"];
        }
        if (![_iconBG.layer animationForKey:@"p"]) {
            CABasicAnimation *p = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
            p.fromValue = @1.0;
            p.toValue = @1.16;
            p.duration = 0.7;
            p.autoreverses = YES;
            p.repeatCount = HUGE_VALF;
            p.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
            [_iconBG.layer addAnimation:p forKey:@"p"];
        }
        if (![_glass.layer animationForKey:@"b"]) {
            CABasicAnimation *b = [CABasicAnimation animationWithKeyPath:@"borderColor"];
            b.fromValue = (id)[UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
            b.toValue = (id)[[AMETheme shared] accent].CGColor;
            b.duration = 1.2;
            b.autoreverses = YES;
            b.repeatCount = HUGE_VALF;
            [_glass.layer addAnimation:b forKey:@"b"];
        }
    } else {
        [_shimmer removeAllAnimations];
        _shimmer.hidden = YES;
        [_iconBG.layer removeAnimationForKey:@"p"];
        [_glass.layer removeAnimationForKey:@"b"];
    }
}

// Töltő csatlakoztatásakor: táguló hullámgyűrű az ikon körül
- (void)burst {
    for (int i = 0; i < 2; i++) {
        CAShapeLayer *r = [CAShapeLayer layer];
        CGRect ib = _iconBG.frame;
        r.bounds = CGRectMake(0, 0, ib.size.width, ib.size.height);
        r.position = CGPointMake(CGRectGetMidX(ib), CGRectGetMidY(ib));
        r.path = [UIBezierPath bezierPathWithOvalInRect:r.bounds].CGPath;
        r.fillColor = UIColor.clearColor.CGColor;
        r.strokeColor = [[AMETheme shared] accent].CGColor;
        r.lineWidth = 2.5;
        r.opacity = 0.0;
        [self.layer addSublayer:r];

        CABasicAnimation *sc = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        sc.fromValue = @1.0;
        sc.toValue = @3.4;
        CABasicAnimation *op = [CABasicAnimation animationWithKeyPath:@"opacity"];
        op.fromValue = @0.9;
        op.toValue = @0.0;
        CAAnimationGroup *g = [CAAnimationGroup animation];
        g.animations = @[ sc, op ];
        g.duration = 1.0;
        g.beginTime = CACurrentMediaTime() + i * 0.3;
        [CATransaction begin];
        [CATransaction setCompletionBlock:^{ [r removeFromSuperlayer]; }];
        [r addAnimation:g forKey:@"burst"];
        [CATransaction commit];
    }
}

@end

#pragma mark - AMERingView (akku gyűrű a rendszer-kártyán)

@interface AMERingView : UIView {
    CAShapeLayer *_track;
    CAShapeLayer *_prog;
    UILabel *_pct;
    UIImageView *_bolt;
}
@end

@implementation AMERingView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;

    _track = [CAShapeLayer layer];
    _track.fillColor = UIColor.clearColor.CGColor;
    _track.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.55].CGColor;
    _track.lineWidth = 9.0;
    [self.layer addSublayer:_track];

    _prog = [CAShapeLayer layer];
    _prog.fillColor = UIColor.clearColor.CGColor;
    _prog.lineWidth = 9.0;
    _prog.lineCap = kCALineCapRound;
    _prog.shadowOffset = CGSizeZero;
    _prog.shadowRadius = 7.0;
    _prog.shadowOpacity = 0.7;
    [self.layer addSublayer:_prog];

    _pct = AMELabel(AMEFont(19, UIFontWeightHeavy, YES), UIColor.blackColor, NSTextAlignmentCenter);
    [self addSubview:_pct];

    _bolt = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"bolt.fill"]];
    _bolt.contentMode = UIViewContentModeScaleAspectFit;
    _bolt.hidden = YES;
    [self addSubview:_bolt];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(refresh) name:UIDeviceBatteryLevelDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refresh) name:UIDeviceBatteryStateDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(applyTheme) name:kAMEThemeChanged object:nil];
    [self refresh];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)refresh {
    float lvl = AMEBatteryLevel();
    int pct = (lvl < 0.0f) ? -1 : (int)lroundf(lvl * 100.0f);
    _pct.text = (pct < 0) ? @"--" : [NSString stringWithFormat:@"%d%%", pct];
    _prog.strokeEnd = MAX(0.02f, MIN(1.0f, lvl < 0 ? 0 : lvl));
    BOOL chg = AMEIsCharging();
    _bolt.hidden = !chg;
    if (chg) {
        if (![_prog animationForKey:@"glow"]) {
            CABasicAnimation *g = [CABasicAnimation animationWithKeyPath:@"shadowRadius"];
            g.fromValue = @3.0;
            g.toValue = @13.0;
            g.duration = 0.9;
            g.autoreverses = YES;
            g.repeatCount = HUGE_VALF;
            [_prog addAnimation:g forKey:@"glow"];
        }
    } else {
        [_prog removeAnimationForKey:@"glow"];
    }
    [self applyTheme];
}

- (void)applyTheme {
    AMETheme *t = [AMETheme shared];
    _prog.strokeColor = t.accent.CGColor;
    _prog.shadowColor = t.accent.CGColor;
    _pct.textColor = t.deep;
    _bolt.tintColor = t.mid;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    CGPoint c = CGPointMake(CGRectGetMidX(b), CGRectGetMidY(b));
    CGFloat r = MIN(b.size.width, b.size.height) / 2.0 - 7.0;
    UIBezierPath *p = [UIBezierPath bezierPathWithArcCenter:c radius:r
                                                 startAngle:-M_PI_2 endAngle:M_PI * 1.5 clockwise:YES];
    _track.frame = b;
    _prog.frame = b;
    _track.path = p.CGPath;
    _prog.path = p.CGPath;
    _pct.frame = CGRectMake(10, c.y - 12, b.size.width - 20, 24);
    _bolt.frame = CGRectMake(c.x - 6, c.y + 11, 12, 14);
}

@end

#pragma mark - AMEStatChip

@interface AMEStatChip : UIView {
    UILabel *_value;
    UILabel *_caption;
}
- (instancetype)initWithCaption:(NSString *)caption;
- (void)setValue:(NSString *)v;
@end

@implementation AMEStatChip

- (instancetype)initWithCaption:(NSString *)caption {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.layer.cornerRadius = 16.0;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.40];
    _value = AMELabel(AMEFont(16, UIFontWeightHeavy, YES), UIColor.blackColor, NSTextAlignmentCenter);
    _caption = AMELabel(AMEFont(10, UIFontWeightSemibold, NO), UIColor.grayColor, NSTextAlignmentCenter);
    _caption.text = [caption uppercaseString];
    [self addSubview:_value];
    [self addSubview:_caption];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyTheme)
                                                 name:kAMEThemeChanged object:nil];
    [self applyTheme];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)setValue:(NSString *)v { _value.text = v; }

- (void)applyTheme {
    AMETheme *t = [AMETheme shared];
    _value.textColor = t.deep;
    _caption.textColor = t.mid;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    _value.frame = CGRectMake(4, h * 0.15, w - 8, 22);
    _caption.frame = CGRectMake(4, h * 0.15 + 24, w - 8, 14);
}

@end

#pragma mark - AMESystemCard (élő rendszer-kártya a főképernyőn)

@interface AMESystemCard : UIView {
    AMEGlassView *_glass;
    UILabel *_greet, *_time, *_date;
    AMERingView *_ring;
    AMEStatChip *_c1, *_c2, *_c3;
    NSTimer *_timer;
    NSDateFormatter *_fmt;
}
@end

@implementation AMESystemCard

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.userInteractionEnabled = NO;
    _fmt = [[NSDateFormatter alloc] init];

    _glass = [[AMEGlassView alloc] initWithFrame:self.bounds dark:NO];
    _glass.radius = 32.0;
    [self addSubview:_glass];

    _greet = AMELabel(AMEFont(14, UIFontWeightSemibold, YES), UIColor.grayColor, NSTextAlignmentLeft);
    _time = AMELabel(AMEFont(58, UIFontWeightHeavy, YES), UIColor.blackColor, NSTextAlignmentLeft);
    _date = AMELabel(AMEFont(15, UIFontWeightMedium, NO), UIColor.grayColor, NSTextAlignmentLeft);
    [self addSubview:_greet];
    [self addSubview:_time];
    [self addSubview:_date];

    _ring = [[AMERingView alloc] initWithFrame:CGRectZero];
    [self addSubview:_ring];

    _c1 = [[AMEStatChip alloc] initWithCaption:@"Tárhely"];
    _c2 = [[AMEStatChip alloc] initWithCaption:@"RAM"];
    _c3 = [[AMEStatChip alloc] initWithCaption:@"Hő"];
    [self addSubview:_c1];
    [self addSubview:_c2];
    [self addSubview:_c3];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyTheme)
                                                 name:kAMEThemeChanged object:nil];
    [self applyTheme];
    [self refresh];
    return self;
}

- (void)dealloc {
    [_timer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)applyTheme {
    AMETheme *t = [AMETheme shared];
    _greet.textColor = t.mid;
    _time.textColor = t.deep;
    _date.textColor = [t.deep colorWithAlphaComponent:0.7];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) {
        [self refresh];
        if (!_timer) {
            __weak typeof(self) ws = self;
            _timer = [NSTimer timerWithTimeInterval:2.0 repeats:YES block:^(NSTimer *t) { [ws refresh]; }];
            [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
        }
    } else {
        [_timer invalidate];
        _timer = nil;
    }
}

- (void)refresh {
    NSString *h = nil, *m = nil, *d = nil;
    AMETimeStrings(_fmt, &h, &m, &d);
    _time.text = [NSString stringWithFormat:@"%@:%@", h, m];
    _date.text = d;

    NSInteger hr = [[NSCalendar currentCalendar] component:NSCalendarUnitHour fromDate:[NSDate date]];
    NSString *g = (hr < 5) ? @"Jó éjszakát" : (hr < 10 ? @"Jó reggelt" : (hr < 18 ? @"Szép napot" : (hr < 22 ? @"Jó estét" : @"Jó éjszakát")));
    _greet.text = g;

    [_c1 setValue:AMEStorageText()];
    [_c2 setValue:AMERamText()];
    [_c3 setValue:AMEThermalText()];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    _glass.frame = self.bounds;
    CGFloat p = 22, ring = 88;
    CGFloat tw = w - 2 * p - ring - 6;
    _greet.frame = CGRectMake(p, 16, tw, 18);
    _time.frame = CGRectMake(p, 34, tw, 62);
    _date.frame = CGRectMake(p, 98, tw, 20);
    _ring.frame = CGRectMake(w - p - ring + 4, 20, ring, ring);

    CGFloat gap = 8, cw = (w - 2 * p - 2 * gap) / 3.0, y = h - 16 - 54;
    _c1.frame = CGRectMake(p, y, cw, 54);
    _c2.frame = CGRectMake(p + cw + gap, y, cw, 54);
    _c3.frame = CGRectMake(p + 2 * (cw + gap), y, cw, 54);
}

@end

#pragma mark - AMELockScreenView (teljes képernyős AmeOS záróképernyő)

@interface AMELockScreenView : UIView {
    AMEBackdropView *_backdrop;
    UILabel *_hour, *_min, *_date;
    AMECapsuleView *_capsule;
    AMERoundButton *_flash, *_camera, *_theme;
    NSTimer *_timer;
    NSDateFormatter *_fmt;
    CGFloat _fs;
}
@end

@implementation AMELockScreenView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _fmt = [[NSDateFormatter alloc] init];
    self.clipsToBounds = YES;

    _backdrop = [[AMEBackdropView alloc] initWithFrame:self.bounds];
    [self addSubview:_backdrop];

    _hour = AMELabel(AMEFont(150, UIFontWeightBlack, YES), UIColor.blackColor, NSTextAlignmentCenter);
    _min = AMELabel(AMEFont(150, UIFontWeightBlack, YES), UIColor.blackColor, NSTextAlignmentCenter);
    _date = AMELabel(AMEFont(20, UIFontWeightMedium, YES), UIColor.blackColor, NSTextAlignmentCenter);
    _hour.userInteractionEnabled = NO;
    _min.userInteractionEnabled = NO;
    _date.userInteractionEnabled = NO;
    [self addSubview:_hour];
    [self addSubview:_min];
    [self addSubview:_date];

    _capsule = [[AMECapsuleView alloc] initWithFrame:CGRectMake(0, 0, 220, 64)];
    [self addSubview:_capsule];

    __weak typeof(self) ws = self;
    _flash = [[AMERoundButton alloc] initWithSymbol:@"flashlight.on.fill" diameter:56];
    _flash.onTap = ^{ [ws flashTapped]; };
    [self addSubview:_flash];

    _camera = [[AMERoundButton alloc] initWithSymbol:@"camera.fill" diameter:56];
    _camera.onTap = ^{ AMELaunchApp(@"com.apple.camera"); };
    [self addSubview:_camera];

    _theme = [[AMERoundButton alloc] initWithSymbol:@"paintpalette.fill" diameter:46];
    _theme.onTap = ^{ [ws themeTapped]; };
    [self addSubview:_theme];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyTheme)
                                                 name:kAMEThemeChanged object:nil];
    [self applyTheme];
    [self refreshTime];
    return self;
}

- (void)dealloc {
    [_timer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)flashTapped { _flash.active = AMEToggleTorch(); }
- (void)themeTapped { [AMEThemePanel toggleInRoot:self anchor:_theme.frame]; }

- (void)applyTheme {
    AMETheme *t = [AMETheme shared];
    _hour.textColor = t.deep;
    _min.textColor = t.mid;
    _date.textColor = [t.deep colorWithAlphaComponent:0.72];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) {
        [self refreshTime];
        _flash.active = AMETorchIsOn();
        if (!_timer) {
            __weak typeof(self) ws = self;
            _timer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) { [ws refreshTime]; }];
            [[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
        }
    } else {
        [_timer invalidate];
        _timer = nil;
    }
}

- (void)refreshTime {
    NSString *h = nil, *m = nil, *d = nil;
    AMETimeStrings(_fmt, &h, &m, &d);
    _hour.text = h;
    _min.text = m;
    _date.text = d;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    _backdrop.frame = self.bounds;

    CGFloat safeT = MAX(self.safeAreaInsets.top, 20.0);
    CGFloat safeB = self.safeAreaInsets.bottom;
    CGFloat rowH = 64, margin = 20, btn = 56;
    CGFloat rowY = H - MAX(safeB, 14.0) - 24 - rowH;

    _flash.frame = CGRectMake(margin, rowY + (rowH - btn) / 2.0, btn, btn);
    _camera.frame = CGRectMake(W - margin - btn, rowY + (rowH - btn) / 2.0, btn, btn);
    CGFloat cx = margin + btn + 12;
    _capsule.frame = CGRectMake(cx, rowY, W - 2 * cx, rowH);
    _theme.frame = CGRectMake(W - margin - 46, rowY - 46 - 18, 46, 46);

    // Hatalmas, vastag, két soros óra a képernyő közepén
    CGFloat fs = MIN(W * 0.5, H * 0.215);
    if (fabs(fs - _fs) > 0.5) {
        _fs = fs;
        _hour.font = AMEFont(fs, UIFontWeightBlack, YES);
        _min.font = AMEFont(fs, UIFontWeightBlack, YES);
    }
    CGFloat lh = fs * 0.86;
    CGFloat blockH = 2 * lh + 14 + 28;
    CGFloat top = safeT + 16, bottom = CGRectGetMinY(_theme.frame) - 8;
    CGFloat y = top + MAX(0.0, (bottom - top - blockH) / 2.0);
    _hour.frame = CGRectMake(0, y, W, lh);
    _min.frame = CGRectMake(0, y + lh, W, lh);
    _date.frame = CGRectMake(0, y + 2 * lh + 14, W, 28);
}

@end

#pragma mark - AMEHomeView (teljes képernyős AmeOS főképernyő)

@interface AMEHomeView : UIView {
    AMEBackdropView *_backdrop;
    AMESystemCard *_card;
    NSMutableArray<AMETileView *> *_tiles;
    AMERoundButton *_theme;
    UILabel *_hint;
    BOOL _intro;
}
@end

@implementation AMEHomeView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.clipsToBounds = YES;

    _backdrop = [[AMEBackdropView alloc] initWithFrame:self.bounds];
    [self addSubview:_backdrop];

    _card = [[AMESystemCard alloc] initWithFrame:CGRectMake(16, 60, frame.size.width - 32, 196)];
    [self addSubview:_card];

    NSArray *apps = @[
        @[ @"Telefon",     @"phone.fill",       @"com.apple.mobilephone" ],
        @[ @"Üzenetek",    @"message.fill",     @"com.apple.MobileSMS" ],
        @[ @"Safari",      @"safari.fill",      @"com.apple.mobilesafari" ],
        @[ @"Kamera",      @"camera.fill",      @"com.apple.camera" ],
        @[ @"Fotók",       @"photo.fill",       @"com.apple.mobileslideshow" ],
        @[ @"Beállítások", @"gearshape.fill",   @"com.apple.Preferences" ],
        @[ @"Zebra",       @"shippingbox.fill", @"xyz.willy.Zebra" ],
        @[ @"Filza",       @"folder.fill",      @"com.tigisoftware.Filza" ]
    ];
    _tiles = [NSMutableArray array];
    for (NSArray *a in apps) {
        AMETileView *t = [[AMETileView alloc] initWithTitle:a[0] symbol:a[1] bundleID:a[2]];
        [self addSubview:t];
        [_tiles addObject:t];
    }

    _hint = AMELabel(AMEFont(15, UIFontWeightHeavy, YES), UIColor.blackColor, NSTextAlignmentLeft);
    _hint.text = @"AmeOS";
    [self addSubview:_hint];

    __weak typeof(self) ws = self;
    _theme = [[AMERoundButton alloc] initWithSymbol:@"paintpalette.fill" diameter:52];
    _theme.onTap = ^{ [ws themeTapped]; };
    [self addSubview:_theme];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyTheme)
                                                 name:kAMEThemeChanged object:nil];
    [self applyTheme];
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)themeTapped { [AMEThemePanel toggleInRoot:self anchor:_theme.frame]; }

- (void)applyTheme {
    _hint.textColor = [[[AMETheme shared] deep] colorWithAlphaComponent:0.45];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window && !_intro) {
        _intro = YES;
        NSUInteger i = 0;
        for (AMETileView *t in _tiles) {
            t.alpha = 0.0;
            t.transform = CGAffineTransformMakeTranslation(0, 24);
            [UIView animateWithDuration:0.6 delay:0.05 * i usingSpringWithDamping:0.75 initialSpringVelocity:0.6
                                options:0 animations:^{
                t.alpha = 1.0;
                t.transform = CGAffineTransformIdentity;
            } completion:nil];
            i++;
        }
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    _backdrop.frame = self.bounds;

    CGFloat safeT = MAX(self.safeAreaInsets.top, 20.0);
    CGFloat safeB = MAX(self.safeAreaInsets.bottom, 12.0);
    CGFloat m = 16, g = 12;

    _card.frame = CGRectMake(m, safeT + 8, W - 2 * m, 196);

    CGFloat tTop = CGRectGetMaxY(_card.frame) + 14;
    CGFloat tBottom = H - safeB - 78;
    CGFloat th = floor((tBottom - tTop - 3 * g) / 4.0);
    th = MAX(56.0, MIN(96.0, th));
    CGFloat tw = (W - 2 * m - g) / 2.0;
    for (NSUInteger i = 0; i < _tiles.count; i++) {
        NSUInteger row = i / 2, col = i % 2;
        _tiles[i].frame = CGRectMake(m + col * (tw + g), tTop + row * (th + g), tw, th);
    }

    _theme.frame = CGRectMake(W - 20 - 52, H - safeB - 14 - 52, 52, 52);
    _hint.frame = CGRectMake(m + 6, CGRectGetMinY(_theme.frame), 160, 52);
}

@end

#pragma mark - Telepítő segédek

static void AMEInstall(UIView *root, const void *key, NSInteger tag, Class cls) {
    if (!root) return;
    UIView *v = objc_getAssociatedObject(root, key);
    if (!v) {
        v = [[cls alloc] initWithFrame:[UIScreen mainScreen].bounds];   // teljes kijelző
        v.tag = tag;
        v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(root, key, v, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (v.superview != root) {
        [root addSubview:v];
    }
    if (root.subviews.lastObject != v) {
        [root bringSubviewToFront:v];
    }
}

static void AMEInstallLock(UIView *root) { AMEInstall(root, kAMELockKey, AME_TAG_LOCK, [AMELockScreenView class]); }
static void AMEInstallHome(UIView *root) { AMEInstall(root, kAMEHomeKey, AME_TAG_HOME, [AMEHomeView class]); }

#pragma mark - HOOKOK: záróképernyő

%group LockScreen
%hook CSCoverSheetViewController

- (void)viewDidLoad {
    %orig;
    AMEInstallLock(self.view);
}

- (void)viewDidLayoutSubviews {
    %orig;
    AMEInstallLock(self.view);
}

%end
%end

// Régebbi elnevezés (iOS 10–12), ha létezik
%group LegacyLock
%hook SBDashBoardViewController

- (void)viewDidLoad {
    %orig;
    AMEInstallLock(self.view);
}

- (void)viewDidLayoutSubviews {
    %orig;
    AMEInstallLock(self.view);
}

%end
%end

// Gyári Apple óra végleges elrejtése
%group DateView
%hook SBFLockScreenDateView

- (void)setHidden:(BOOL)hidden {
    %orig(YES);
}

- (void)setAlpha:(CGFloat)alpha {
    %orig(0.0);
}

- (void)didMoveToWindow {
    %orig;
    self.hidden = YES;
}

%end
%end

#pragma mark - HOOKOK: főképernyő

%group HomeScreen
%hook SBHomeScreenViewController

- (void)viewDidLoad {
    %orig;
    AMEInstallHome(self.view);
}

- (void)viewDidLayoutSubviews {
    %orig;
    AMEInstallHome(self.view);
}

%end
%end

// Gyári ikonrács (SBRootFolderView) elrejtése
%group HideRootFolder
%hook SBRootFolderView

- (void)setHidden:(BOOL)hidden {
    %orig(YES);
}

- (void)setAlpha:(CGFloat)alpha {
    %orig(0.0);
}

- (void)didMoveToWindow {
    %orig;
    self.hidden = YES;
    self.userInteractionEnabled = NO;
}

%end
%end

// Gyári dokk elrejtése
%group HideDock
%hook SBDockView

- (void)setHidden:(BOOL)hidden {
    %orig(YES);
}

- (void)setAlpha:(CGFloat)alpha {
    %orig(0.0);
}

- (void)didMoveToWindow {
    %orig;
    self.hidden = YES;
    self.userInteractionEnabled = NO;
}

%end
%end

#pragma mark - Konstruktor

%ctor {
    @autoreleasepool {
        [UIDevice currentDevice].batteryMonitoringEnabled = YES;
        [AMETheme shared];                       // mentett téma betöltése, RGB mód indítása

        // Csak a ténylegesen létező osztályokat hookoljuk
        if (objc_getClass("CSCoverSheetViewController")) { %init(LockScreen); }
        else if (objc_getClass("SBDashBoardViewController")) { %init(LegacyLock); }
        if (objc_getClass("SBFLockScreenDateView"))      { %init(DateView); }
        if (objc_getClass("SBHomeScreenViewController")) { %init(HomeScreen); }
        if (objc_getClass("SBRootFolderView"))           { %init(HideRootFolder); }
        if (objc_getClass("SBDockView"))                 { %init(HideDock); }
    }
}

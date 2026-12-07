// =============================================================================
//  Lumina — üveges, átszínezhető SpringBoard téma
//  Cél: iOS 16.7.11, arm64, rootless jailbreak (Dopamine / palera1n rootless)
//
//  Mit csinál:
//    • NEM takarja el a főképernyőt: a gyári iOS home screen (ikonok, mappák,
//      oldalak, keresés, widgetek) változatlanul működik — csak a gyári
//      felületi elemek kapnak üveges, átszínezhető réteget.
//    • SBIconView        → 0.8 pt fényes keret, pasztell neon izzás, lágy
//                          árnyék, érintésre 0.25 s-os rugós nagyítás.
//    • SBDockView        → sötét, lebegő, lekerekített üvegkapszula
//                          (UIVisualEffectView blur) vékony, a kiemelő színhez
//                          igazodó kerettel.
//    • SBFLockScreenDateView → vastag, modern (rounded heavy) záróképernyőóra
//                          finom árnyékkal és az aktuális kiemelő színnel.
//                          Az értesítések és a feloldás működése érintetlen.
//    • CSChargingViewController / _UIBatteryView / SBLockScreenBattery… →
//                          töltőre dugáskor a képernyő tetején animált, üveges
//                          töltéskapszula a valódi töltöttségi százalékkal.
//    • UIStatusBar       → az állapotsor bármely pontján három koppintásra
//                          előugrik a kompakt, üveges színvezérlő panel.
//      A panelon: pasztell lila, égkék, mentazöld, naplemente narancs,
//      korallpiros, fehér, élő egyéni színválasztó (HSB csúszkák) és folyamatos
//      lágy színátmenet mód. A választás NSUserDefaults-ba mentődik.
//
//  Fordítás: Theos (logos), lásd Makefile / README.md
// =============================================================================

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>

// =============================================================================
//  MARK: - Privát Apple-osztályok deklarációja
//  (A Theos a %hook-hoz ezekre a típusokra van szükséges; fejállományok nélkül
//   is fordul, mert itt csak azokat a selektorokat deklaráljuk, amiket használunk.)
// =============================================================================

@interface SBIconView : UIView
@property (nonatomic, getter=isHighlighted) BOOL highlighted;
+ (double)defaultIconImageCornerRadius;
@end

@interface SBDockView : UIView
@property (nonatomic, strong, readwrite) UIView *backgroundView;
@property (nonatomic, strong, readonly) UIView *dockListView;
- (void)_updateCornerRadii;
@end

@interface SBFLockScreenDateView : UIView
+ (UIFont *)timeFont;
@property (nonatomic, strong) UIColor *textColor;
- (UILabel *)_timeLabel;
@end

@interface UIStatusBar : UIView
@end

@interface _UIBatteryView : UIView
@property (nonatomic, assign) double capacity;
@property (nonatomic, assign) BOOL showBolt;
@property (nonatomic, strong) UIColor *fillColor;
@property (nonatomic, strong) UIColor *tintColor;
@end

// iOS 13–15 CoverSheet töltés-vezérlője (a felhasználó által kért osztály).
@interface CSChargingViewController : UIViewController
@end

// iOS 16 lockscreen-töltés vezérlője (a CSChargingViewController utódja).
@interface SBLockScreenBatteryChargingViewController : UIViewController
@end

// =============================================================================
//  MARK: - Konstansok, segédfüggvények
// =============================================================================

static NSString * const LSAccentDidChangeNotification = @"LuminaAccentDidChangeNotification";
static NSString * const LSPrefsSuite                 = @"com.lumina.accent";
static NSString * const LSPrefsAccentComponentsKey   = @"accentComponents";
static NSString * const LSPrefsGradientKey           = @"gradientMode";
static NSString * const LSPrefsPresetIndexKey        = @"presetIndex";

static UIColor *LSRGBA(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    return [UIColor colorWithRed:r green:g blue:b alpha:a];
}

/// Modern, lekerekített, vastag betűkészlet a záróképernyőórához.
static UIFont *LSClockFont(CGFloat size) {
    UIFont *base = [UIFont systemFontOfSize:size weight:UIFontWeightHeavy];
    UIFontDescriptor *rounded = [base.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    if (rounded) {
        UIFont *font = [UIFont fontWithDescriptor:rounded size:size];
        if (font) return font;
    }
    return base;
}

/// Az iOS-es ikonok „squircle” sarkának közelítése (22,37 %).
static CGFloat LSIconCornerRadius(CGRect bounds) {
    return MIN(CGRectGetWidth(bounds), CGRectGetHeight(bounds)) * 0.2237;
}

/// Rekurzív nézetkeresés (pl. az ikon képét tartalmazó nézet megtalálásához).
static UIView *LSFindView(UIView *root, BOOL (^predicate)(UIView *view)) {
    if (!root) return nil;
    if (predicate(root)) return root;
    for (UIView *subview in root.subviews) {
        UIView *found = LSFindView(subview, predicate);
        if (found) return found;
    }
    return nil;
}


// --- Elődeklarációk (a panel és a segédosztályok később követnek) -------------
@interface LSOverlayController : NSObject
+ (instancetype)shared;
- (void)bootstrap;
- (void)showChargingHUD;
- (void)togglePanel;
- (void)hidePanelAnimated:(BOOL)animated;
- (void)statusBarTripleTapped;
- (void)_layoutPanelAnimated:(BOOL)animated;
@end

// --- A hookokból hívott kategóriaszintű segédmetódusok ----------------------
@interface SBDockView (LuminaDockGlass)
- (void)_ls_applyDockGlass;
@end

@interface SBFLockScreenDateView (LuminaClock)
- (void)_ls_applyClockStyle;
@end

@interface _UIBatteryView (LuminaBattery)
- (void)_ls_applyAccent;
@end

@interface LSStatusBarTapHelper : NSObject
+ (void)installOnView:(UIView *)view;
+ (void)scan;
@end

// --- Asszociált objektum kulcsok --------------------------------------------
static const void *kLSIconOverlayKey   = &kLSIconOverlayKey;
static const void *kLSIconGlowKey      = &kLSIconGlowKey;
static const void *kLSIconAccentKey    = &kLSIconAccentKey;
static const void *kLSDockGlassKey     = &kLSDockGlassKey;
static const void *kLSDockAccentKey    = &kLSDockAccentKey;
static const void *kLSClockAccentKey   = &kLSClockAccentKey;
static const void *kLSStatusBarTapKey  = &kLSStatusBarTapKey;
static const void *kLSBatteryAccentKey = &kLSBatteryAccentKey;

// =============================================================================
//  MARK: - LSAccentManager — kiemelő szín, előbeállítások, színátmenet motor
// =============================================================================

@interface LSAccentManager : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) UIColor *accentColor;
@property (nonatomic, readonly) UIColor *solidColor;
@property (nonatomic, readonly) BOOL gradientMode;
@property (nonatomic, readonly) NSInteger presetIndex;   // -1 = egyéni szín
- (void)selectPresetIndex:(NSInteger)index;
- (void)selectCustomColor:(UIColor *)color;
- (void)setGradientMode:(BOOL)gradientMode;
+ (NSArray<UIColor *> *)presetColors;
+ (NSArray<NSString *> *)presetNames;
@end

@implementation LSAccentManager {
    NSUserDefaults *_defaults;
    UIColor *_solidColor;
    BOOL _gradientMode;
    NSInteger _presetIndex;
    UIColor *_liveColor;
    CADisplayLink *_displayLink;
    CFTimeInterval _lastTimestamp;
    CGFloat _hue;
}

+ (instancetype)shared {
    static LSAccentManager *shared;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[LSAccentManager alloc] init];
    });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _defaults = [[NSUserDefaults alloc] initWithSuiteName:LSPrefsSuite];
        if (!_defaults) _defaults = [NSUserDefaults standardUserDefaults];

        _solidColor = [[self.class presetColors] firstObject];
        _presetIndex = 0;
        _liveColor = _solidColor;

        [self _loadPreferences];
    }
    return self;
}

#pragma mark Előbeállítások

+ (NSArray<NSString *> *)presetNames {
    return @[
        @"Pasztell lila",
        @"Égkék",
        @"Mentazöld",
        @"Naplemente narancs",
        @"Korallpiros",
        @"Fehér",
    ];
}

+ (NSArray<UIColor *> *)presetColors {
    return @[
        LSRGBA(0.776, 0.714, 0.996, 1.0),   // #C6B6FE pasztell lila
        LSRGBA(0.529, 0.847, 0.996, 1.0),   // #87D8FE égkék
        LSRGBA(0.451, 0.906, 0.729, 1.0),   // #73E7BA mentazöld
        LSRGBA(0.996, 0.737, 0.478, 1.0),   // #FEBC7A naplemente narancs
        LSRGBA(0.984, 0.443, 0.522, 1.0),   // #FB7185 korallpiros
        LSRGBA(1.000, 1.000, 1.000, 1.0),   // #FFFFFF fehér
    ];
}

#pragma mark Betöltés / mentés

- (void)_loadPreferences {
    NSArray *components = [_defaults arrayForKey:LSPrefsAccentComponentsKey];
    if (components.count == 4) {
        _solidColor = [UIColor colorWithRed:[components[0] floatValue]
                                      green:[components[1] floatValue]
                                       blue:[components[2] floatValue]
                                      alpha:[components[3] floatValue]];
        _liveColor = _solidColor;
    }
    NSInteger storedPreset = [_defaults integerForKey:LSPrefsPresetIndexKey];
    if (storedPreset >= 0 && storedPreset < (NSInteger)[[self.class presetColors] count]) {
        _presetIndex = storedPreset;
        _solidColor = [[self.class presetColors] objectAtIndex:(NSUInteger)storedPreset];
        _liveColor = _solidColor;
    }
    _gradientMode = [_defaults boolForKey:LSPrefsGradientKey];
    if (_gradientMode) {
        [self _startGradient];
    }
}

- (void)_saveSolidColor {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    [_solidColor getRed:&r green:&g blue:&b alpha:&a];
    [_defaults setObject:@[@(r), @(g), @(b), @(a)] forKey:LSPrefsAccentComponentsKey];
    [_defaults setInteger:_presetIndex forKey:LSPrefsPresetIndexKey];
    [_defaults synchronize];
}

- (void)_saveGradientMode {
    [_defaults setBool:_gradientMode forKey:LSPrefsGradientKey];
    [_defaults synchronize];
}

#pragma mark Nyilvános API

- (UIColor *)accentColor {
    return (_gradientMode && _liveColor) ? _liveColor : _solidColor;
}

- (void)selectPresetIndex:(NSInteger)index {
    NSArray<UIColor *> *presets = [self.class presetColors];
    if (index < 0 || index >= (NSInteger)presets.count) return;

    _gradientMode = NO;
    [self _stopGradient];

    _presetIndex = index;
    _solidColor = presets[(NSUInteger)index];
    _liveColor = _solidColor;

    [self _saveSolidColor];
    [self _saveGradientMode];
    [self _notify];
}

- (void)selectCustomColor:(UIColor *)color {
    if (!color) return;

    _gradientMode = NO;
    [self _stopGradient];

    _presetIndex = -1;
    _solidColor = color;
    _liveColor = color;

    [self _saveSolidColor];
    [self _saveGradientMode];
    [self _notify];
}

- (void)setGradientMode:(BOOL)gradientMode {
    if (_gradientMode == gradientMode) return;

    _gradientMode = gradientMode;
    if (gradientMode) {
        [self _startGradient];
    } else {
        [self _stopGradient];
        _liveColor = _solidColor;
    }
    [self _saveGradientMode];
    [self _notify];
}

- (void)_notify {
    [[NSNotificationCenter defaultCenter] postNotificationName:LSAccentDidChangeNotification object:self];
}

#pragma mark Folyamatos lágy színátmenet

- (void)_startGradient {
    if (_displayLink) return;

    // A jelenlegi színből induljon, hogy ne ugorjon.
    CGFloat h = 0.78, s = 0.5, b = 1.0, a = 1.0;
    [_solidColor getHue:&h saturation:&s brightness:&b alpha:&a];
    _hue = h;
    _lastTimestamp = 0;

    _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(_gradientTick:)];
    _displayLink.preferredFramesPerSecond = 15;
    [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)_stopGradient {
    [_displayLink invalidate];
    _displayLink = nil;
    _lastTimestamp = 0;
}

- (void)_gradientTick:(CADisplayLink *)link {
    CFTimeInterval timestamp = link.timestamp;
    if (_lastTimestamp > 0) {
        CFimeInterval delta = timestamp - _lastTimestamp;
        // Teljes körforgás ~26 másodperc alatt — lágy, nyugodt átmenet.
        _hue = fmod(_hue + delta / 26.0, 1.0);
    }
    _lastTimestamp = timestamp;

    _liveColor = [UIColor colorWithHue:_hue saturation:0.48 brightness:1.0 alpha:1.0];
    [[NSNotificationCenter defaultCenter] postNotificationName:LSAccentDidChangeNotification object:self];
}

@end

// =============================================================================
//  MARK: - LSAccentRegistry — gyenge hivatkozásos lista az élő frissítésekhez
// =============================================================================

@interface LSWeakAccentEntry : NSObject
@property (nonatomic, weak) id target;
@property (nonatomic, copy) void (^handler)(id target, UIColor *accent);
@end

@implementation LSWeakAccentEntry
@end

@interface LSAccentRegistry : NSObject
+ (instancetype)shared;
- (void)track:(id)target key:(const void *)key handler:(void (^)(id target, UIColor *accent))handler;
- (void)refreshAll;
@end

@implementation LSAccentRegistry {
    NSHashTable *_entries;
}

+ (instancetype)shared {
    static LSAccentRegistry *shared;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[LSAccentRegistry alloc] init];
    });
    return shared;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _entries = [NSHashTable weakObjectsHashTable];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(_accentDidChange:)
                                                     name:LSAccentDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (void)_accentDidChange:(NSNotification *)notification {
    [self refreshAll];
}

- (void)track:(id)target key:(const void *)key handler:(void (^)(id target, UIColor *accent))handler {
    if (!target || !key) return;

    LSWeakAccentEntry *entry = objc_getAssociatedObject(target, key);
    if (!entry) {
        entry = [[LSWeakAccentEntry alloc] init];
        entry.target = target;
        entry.handler = handler;
        objc_setAssociatedObject(target, key, entry, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [_entries addObject:entry];
    }
}

- (void)refreshAll {
    UIColor *accent = [LSAccentManager shared].accentColor;
    for (LSWeakAccentEntry *entry in _entries.allObjects) {
        if (entry.target && entry.handler) {
            entry.handler(entry.target, accent);
        }
    }
}

@end

// =============================================================================
//  MARK: - LSIconGlassOverlay — az ikon üveglapja (fényes szegély + sheen)
// =============================================================================

@interface LSIconGlassOverlay : UIView
@property (nonatomic, strong) CAGradientLayer *sheenLayer;
@property (nonatomic, strong) CAShapeLayer *borderLayer;
- (void)applyAccent:(UIColor *)accent;
@end

@implementation LSIconGlassOverlay

- (instancetype)init {
    self = [super init];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

        // Üveges fényfolt a felsőél mentén.
        _sheenLayer = [CAGradientLayer layer];
        _sheenLayer.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.20].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.06].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        ];
        _sheenLayer.startPoint = CGPointMake(0.5, 0.0);
        _sheenLayer.endPoint = CGPointMake(0.5, 1.0);
        _sheenLayer.locations = @[@0.0, @0.42, @1.0];
        _sheenLayer.cornerCurve = kCACornerCurveContinuous;
        _sheenLayer.masksToBounds = YES;
        [self.layer addSublayer:_sheenLayer];

        // 0.8 pt fényes keret + accent színű neon izzás.
        _borderLayer = [CAShapeLayer layer];
        _borderLayer.fillColor = [UIColor clearColor].CGColor;
        _borderLayer.lineWidth = 0.8;
        _borderLayer.shadowOpacity = 0.85;
        _borderLayer.shadowRadius = 3.5;
        _borderLayer.shadowOffset = CGSizeZero;
        [self.layer addSublayer:_borderLayer];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];

    CGRect bounds = self.bounds;
    if (CGRectIsEmpty(bounds)) return;

    CGFloat radius = LSIconCornerRadius(bounds);

    _sheenLayer.frame = bounds;
    _sheenLayer.cornerRadius = radius;

    CGRect insetRect = CGRectInset(bounds, 0.4, 0.4);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:insetRect
                                                     cornerRadius:MAX(0.0, radius - 0.4)];

    _borderLayer.frame = bounds;
    _borderLayer.path = path.CGPath;
    _borderLayer.shadowPath = path.CGPath;
}

- (void)applyAccent:(UIColor *)accent {
    _borderLayer.strokeColor = accent.CGColor;
    _borderLayer.shadowColor = accent.CGColor;
}

@end

// =============================================================================
//  MARK: - LSIconDecorator — az SBIconView üveges díszítése
// =============================================================================


@interface LSIconDecorator : NSObject
+ (void)applyToIconView:(UIView *)iconView;
+ (void)refreshIconView:(UIView *)iconView accent:(UIColor *)accent;
@end

@implementation LSIconDecorator

+ (void)applyToIconView:(UIView *)iconView {
    if (!iconView) return;

    // Az ikon képét tartalmazó nézet (SBIconImageView / crossfade nézet).
    UIView *host = LSFindView(iconView, ^BOOL(UIView *view) {
        NSString *className = NSStringFromClass(view.class);
        return [className containsString:@"IconImage"] || [view isKindOfClass:[UIImageView class]];
    });
    if (!host) host = iconView;

    UIColor *accent = [LSAccentManager shared].accentColor;

    // --- Üveglap -------------------------------------------------------------
    LSIconGlassOverlay *overlay = objc_getAssociatedObject(host, kLSIconOverlayKey);
    if (!overlay) {
        overlay = [[LSIconGlassOverlay alloc] initWithFrame:host.bounds];
        [host addSubview:overlay];
        objc_setAssociatedObject(host, kLSIconOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    overlay.frame = host.bounds;
    [overlay applyAccent:accent];
    [overlay setNeedsLayout];

    // --- Puha, accent színű izzás az ikon mögött ------------------------------
    CAGradientLayer *glow = objc_getAssociatedObject(iconView, kLSIconGlowKey);
    if (!glow) {
        glow = [CAGradientLayer layer];
        glow.type = kCAGradientLayerRadial;
        glow.startPoint = CGPointMake(0.5, 0.5);
        glow.endPoint = CGPointMake(0.5, 1.0);
        glow.shadowOpacity = 0.55;
        glow.shadowRadius = 9.0;
        glow.shadowOffset = CGSizeZero;
        [iconView.layer insertSublayer:glow atIndex:0];
        objc_setAssociatedObject(iconView, kLSIconGlowKey, glow, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    CGRect hostFrame = [host convertRect:host.bounds toView:iconView];
    CGRect glowFrame = CGRectInset(hostFrame, -8.0, -8.0);
    glow.frame = glowFrame;

    CGFloat glowRadius = LSIconCornerRadius(hostFrame) + 8.0;
    glow.cornerRadius = glowRadius;
    glow.shadowPath = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, CGRectGetWidth(glowFrame), CGRectGetHeight(glowFrame))
                                                  cornerRadius:glowRadius].CGPath;

    [self.class refreshIconView:iconView accent:accent];

    // Élő frissítés, ha a kiemelő szín változik.
    [[LSAccentRegistry shared] track:iconView key:kLSIconAccentKey handler:^(id target, UIColor *color) {
        [LSIconDecorator refreshIconView:target accent:color];
    }];
}

+ (void)refreshIconView:(UIView *)iconView accent:(UIColor *)accent {
    if (!iconView || !accent) return;

    UIView *host = LSFindView(iconView, ^BOOL(UIView *view) {
        NSString *className = NSStringFromClass(view.class);
        return [className containsString:@"IconImage"] || [view isKindOfClass:[UIImageView class]];
    });
    if (!host) host = iconView;

    LSIconGlassOverlay *overlay = objc_getAssociatedObject(host, kLSIconOverlayKey);
    [overlay applyAccent:accent];

    CAGradientLayer *glow = objc_getAssociatedObject(iconView, kLSIconGlowKey);
    glow.colors = @[
        (id)[accent colorWithAlphaComponent:0.42].CGColor,
        (id)[accent colorWithAlphaComponent:0.0].CGColor,
    ];
    glow.shadowColor = accent.CGColor;
}

@end

// =============================================================================
//  MARK: - LSDockGlassView — a dokk sötét, lebegő üvegkapszulája
// =============================================================================

@interface LSDockGlassView : UIView
@property (nonatomic, assign) CGFloat cornerRadius;
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIView *tintView;
@property (nonatomic, strong) CAGradientLayer *sheenLayer;
@property (nonatomic, strong) CAShapeLayer *borderLayer;
- (void)applyAccent:(UIColor *)accent;
@end

@implementation LSDockGlassView

- (instancetype)init {
    self = [super init];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;

        _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
        _blurView.userInteractionEnabled = NO;
        [self addSubview:_blurView];

        _tintView = [[UIView alloc] init];
        _tintView.backgroundColor = LSRGBA(0.035, 0.04, 0.065, 0.62);
        _tintView.userInteractionEnabled = NO;
        [self addSubview:_tintView];

        _sheenLayer = [CAGradientLayer layer];
        _sheenLayer.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.14].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.02].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        ];
        _sheenLayer.startPoint = CGPointMake(0.5, 0.0);
        _sheenLayer.endPoint = CGPointMake(0.5, 1.0);
        [_tintView.layer addSublayer:_sheenLayer];

        _borderLayer = [CAShapeLayer layer];
        _borderLayer.fillColor = [UIColor clearColor].CGColor;
        _borderLayer.lineWidth = 1.0;
        _borderLayer.shadowOpacity = 0.75;
        _borderLayer.shadowRadius = 6.0;
        _borderLayer.shadowOffset = CGSizeZero;
        [self.layer addSublayer:_borderLayer];

        // Lebegő hatás: lágy, sötét árnyék a kapszula alatt.
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.42;
        self.layer.shadowRadius = 18.0;
        self.layer.shadowOffset = CGSizeMake(0.0, 9.0);
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];

    CGRect bounds = self.bounds;
    if (CGRectIsEmpty(bounds)) return;

    CGFloat radius = _cornerRadius > 0.5 ? _cornerRadius : CGRectGetHeight(bounds) * 0.42;

    _blurView.frame = bounds;
    _blurView.layer.cornerRadius = radius;
    _blurView.layer.cornerCurve = kCACornerCurveContinuous;
    _blurView.layer.masksToBounds = YES;

    _tintView.frame = bounds;
    _tintView.layer.cornerRadius = radius;
    _tintView.layer.cornerCurve = kCACornerCurveContinuous;
    _tintView.layer.masksToBounds = YES;

    _sheenLayer.frame = _tintView.bounds;

    CGRect insetRect = CGRectInset(bounds, 0.5, 0.5);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:insetRect
                                                     cornerRadius:MAX(0.0, radius - 0.5)];

    _borderLayer.frame = bounds;
    _borderLayer.path = path.CGPath;
    _borderLayer.shadowPath = path.CGPath;
    self.layer.shadowPath = path.CGPath;
}

- (void)applyAccent:(UIColor *)accent {
    _borderLayer.strokeColor = accent.CGColor;
    _borderLayer.shadowColor = accent.CGColor;
}

@end

// =============================================================================
//  MARK: - Záróképernyőóra tipográfia
// =============================================================================

static void LSStyleClockLabel(UILabel *label, BOOL isTime, UIColor *accent) {
    if (!label) return;

    CGFloat size = label.font.pointSize;
    if (size <= 0) size = isTime ? 88.0 : 20.0;

    if (isTime) {
        label.font = LSClockFont(size);
    } else {
        label.font = [UIFont systemFontOfSize:size weight:UIFontWeightSemibold];
    }

    label.textColor = accent;

    // Finom árnyék a jobb olvashatóságért.
    label.shadowColor = [UIColor colorWithWhite:0.0 alpha:isTime ? 0.38 : 0.30];
    label.shadowOffset = CGSizeMake(0.0, isTime ? 2.0 : 1.0);
}

// =============================================================================
//  MARK: - LSBatteryGlyphView — rajzolt elemjelző a töltéskapszulához
// =============================================================================

@interface LSBatteryGlyphView : UIView
@property (nonatomic, assign) CGFloat level;      // 0.0 ... 1.0
@property (nonatomic, assign) BOOL charging;
@property (nonatomic, strong) UIColor *accent;
@property (nonatomic, strong, readonly) UIView *fillView;
@end

@implementation LSBatteryGlyphView {
    CAShapeLayer *_outlineLayer;
    CAShapeLayer *_nubLayer;
    CAShapeLayer *_boltLayer;
    UIView *_fillView;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.userInteractionEnabled = NO;

        _outlineLayer = [CAShapeLayer layer];
        _outlineLayer.fillColor = [UIColor clearColor].CGColor;
        _outlineLayer.lineWidth = 1.6;
        _outlineLayer.lineJoin = kCALineJoinRound;
        [self.layer addSublayer:_outlineLayer];

        _nubLayer = [CAShapeLayer layer];
        [self.layer addSublayer:_nubLayer];

        _fillView = [[UIView alloc] init];
        _fillView.backgroundColor = [UIColor whiteColor];
        _fillView.layer.cornerCurve = kCACornerCurveContinuous;
        _fillView.layer.masksToBounds = YES;
        [self addSubview:_fillView];

        _boltLayer = [CAShapeLayer layer];
        _boltLayer.fillColor = [UIColor whiteColor].CGColor;
        [self.layer addSublayer:_boltLayer];
    }
    return self;
}

- (void)setAccent:(UIColor *)accent {
    _accent = accent;
    _outlineLayer.strokeColor = accent.CGColor;
    _nubLayer.fillColor = accent.CGColor;
    _fillView.backgroundColor = accent;
}

- (void)setLevel:(CGFloat)level {
    _level = MAX(0.0, MIN(1.0, level));
    [self setNeedsLayout];
}

- (void)setCharging:(BOOL)charging {
    _charging = charging;
    _boltLayer.hidden = !charging;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];

    CGRect bounds = self.bounds;
    if (CGRectIsEmpty(bounds)) return;

    CGFloat bodyWidth = CGRectGetWidth(bounds) - 3.5;
    CGRect bodyRect = CGRectMake(0.0, 0.0, bodyWidth, CGRectGetHeight(bounds));
    CGFloat radius = MIN(CGRectGetHeight(bodyRect) * 0.32, 4.0);

    UIBezierPath *outline = [UIBezierPath bezierPathWithRoundedRect:bodyRect cornerRadius:radius];
    _outlineLayer.frame = bounds;
    _outlineLayer.path = outline.CGPath;

    CGRect nubRect = CGRectMake(CGRectGetMaxX(bodyRect) + 1.0, CGRectGetMidY(bodyRect) - 2.5, 2.0, 5.0);
    UIBezierPath *nub = [UIBezierPath bezierPathWithRoundedRect:nubRect cornerRadius:1.0];
    _nubLayer.frame = bounds;
    _nubLayer.path = nub.CGPath;

    CGRect innerRect = CGRectInset(bodyRect, 1.6, 1.6);
    innerRect.size.width = MAX(0.0, innerRect.size.width);
    CGFloat fillWidth = CGRectGetWidth(innerRect) * _level;
    _fillView.frame = CGRectMake(CGRectGetMinX(innerRect), CGRectGetMinY(innerRect), fillWidth, CGRectGetHeight(innerRect));
    _fillView.layer.cornerRadius = MAX(0.0, radius - 1.0);

    if (_charging) {
        CGRect boltRect = CGRectMake(CGRectGetMidX(bodyRect) - 3.2, CGRectGetMidY(bodyRect) - 6.0, 6.4, 12.0);
        UIBezierPath *bolt = [UIBezierPath bezierPath];
        [bolt moveToPoint:CGPointMake(CGRectGetMinX(boltRect) + 4.2, CGRectGetMinY(boltRect))];
        [bolt addLineToPoint:CGPointMake(CGRectGetMinX(boltRect) + 0.2, CGRectGetMidY(boltRect) + 1.0)];
        [bolt addLineToPoint:CGPointMake(CGRectGetMinX(boltRect) + 2.8, CGRectGetMidY(boltRect) + 1.0)];
        [bolt addLineToPoint:CGPointMake(CGRectGetMinX(boltRect) + 2.2, CGRectGetMaxY(boltRect))];
        [bolt addLineToPoint:CGPointMake(CGRectGetMinX(boltRect) + 6.2, CGRectGetMidY(boltRect) - 1.0)];
        [bolt addLineToPoint:CGPointMake(CGRectGetMinX(boltRect) + 3.6, CGRectGetMidY(boltRect) - 1.0)];
        [bolt closePath];
        _boltLayer.frame = bounds;
        _boltLayer.path = bolt.CGPath;
    }
}

@end

// =============================================================================
//  MARK: - LSChargingHUD — animált, üveges töltéskapszula
// =============================================================================

@interface LSChargingHUD : UIView
@property (nonatomic, assign, getter=isVisible) BOOL visible;
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIView *tintView;
@property (nonatomic, strong) CAGradientLayer *shimmerLayer;
@property (nonatomic, strong) CAShapeLayer *borderLayer;
@property (nonatomic, strong) LSBatteryGlyphView *glyphView;
@property (nonatomic, strong) UILabel *percentLabel;
- (void)showAnimated;
- (void)hideAnimated;
- (void)updateWithLevel:(CGFloat)level accent:(UIColor *)accent animated:(BOOL)animated;
@end

@implementation LSChargingHUD {
    BOOL _shimmerRunning;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.layer.cornerRadius = 32.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.masksToBounds = YES;
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.35;
        self.layer.shadowRadius = 16.0;
        self.layer.shadowOffset = CGSizeMake(0.0, 8.0);

        _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
        _blurView.userInteractionEnabled = NO;
        [self addSubview:_blurView];

        _tintView = [[UIView alloc] init];
        _tintView.backgroundColor = LSRGBA(0.02, 0.025, 0.05, 0.55);
        _tintView.userInteractionEnabled = NO;
        [self addSubview:_tintView];

        _shimmerLayer = [CAGradientLayer layer];
        _shimmerLayer.colors = @[
            (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.20].CGColor,
            (id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        ];
        _shimmerLayer.startPoint = CGPointMake(0.0, 0.5);
        _shimmerLayer.endPoint = CGPointMake(1.0, 0.5);
        _shimmerLayer.locations = @[@0.35, @0.5, @0.65];
        [_tintView.layer addSublayer:_shimmerLayer];

        _borderLayer = [CAShapeLayer layer];
        _borderLayer.fillColor = [UIColor clearColor].CGColor;
        _borderLayer.lineWidth = 1.2;
        _borderLayer.shadowOpacity = 0.8;
        _borderLayer.shadowRadius = 7.0;
        _borderLayer.shadowOffset = CGSizeZero;
        [self.layer addSublayer:_borderLayer];

        _glyphView = [[LSBatteryGlyphView alloc] init];
        [self addSubview:_glyphView];

        _percentLabel = [[UILabel alloc] init];
        _percentLabel.backgroundColor = [UIColor clearColor];
        _percentLabel.font = [UIFont monospacedDigitSystemFontOfSize:19.0 weight:UIFontWeightBold];
        _percentLabel.textAlignment = NSTextAlignmentLeft;
        [self addSubview:_percentLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];

    CGRect bounds = self.bounds;
    if (CGRectIsEmpty(bounds)) return;

    _blurView.frame = bounds;
    _tintView.frame = bounds;

    _shimmerLayer.frame = CGRectMake(-CGRectGetWidth(bounds), 0.0, CGRectGetWidth(bounds), CGRectGetHeight(bounds));

    _borderLayer.frame = bounds;
    _borderLayer.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(bounds, 0.6, 0.6)
                                                    cornerRadius:31.4].CGPath;
    _borderLayer.shadowPath = _borderLayer.path;
    self.layer.shadowPath = _borderLayer.path;

    _glyphView.frame = CGRectMake(20.0, CGRectGetMidY(bounds) - 8.0, 30.0, 16.0);
    _percentLabel.frame = CGRectMake(58.0, 0.0, CGRectGetWidth(bounds) - 72.0, CGRectGetHeight(bounds));
}

- (void)updateWithLevel:(CGFloat)level accent:(UIColor *)accent animated:(BOOL)animated {
    if (accent) {
        _borderLayer.strokeColor = accent.CGColor;
        _borderLayer.shadowColor = accent.CGColor;
        _percentLabel.textColor = accent;
        [_glyphView setAccent:accent];
    }

    _percentLabel.text = [NSString stringWithFormat:@"%d %%", (int)llround(level * 100.0)];

    [_glyphView setCharging:YES];

    if (animated) {
        _glyphView.level = 0.0;
        [UIView animateWithDuration:0.9
                              delay:0.0
             usingSpringWithDamping:0.75
              initialSpringVelocity:0.4
                            options:UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
                             self->_glyphView.level = level;
                         }
                         completion:nil];
    } else {
        _glyphView.level = level;
    }
}

- (void)startShimmerIfNeeded {
    if (_shimmerRunning) return;
    _shimmerRunning = YES;

    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
    animation.fromValue = @(-CGRectGetWidth(self.bounds));
    animation.toValue = @(CGRectGetWidth(self.bounds));
    animation.duration = 2.4;
    animation.repeatCount = HUGE_VALF;
    [_shimmerLayer addAnimation:animation forKey:@"luminashimmer"];
}

- (void)showAnimated {
    [self startShimmerIfNeeded];

    self.hidden = NO;
    _visible = YES;

    self.transform = CGAffineTransformMakeScale(0.86, 0.86);
    self.alpha = 0.0;

    [UIView animateWithDuration:0.55
                          delay:0.0
         usingSpringWithDamping:0.72
          initialSpringVelocity:0.9
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
                         self.transform = CGAffineTransformIdentity;
                         self.alpha = 1.0;
                     }
                     completion:nil];
}

- (void)hideAnimated {
    if (!self.visible) return;
    _visible = NO;

    [UIView animateWithDuration:0.35
                          delay:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
                         self.transform = CGAffineTransformMakeScale(0.9, 0.9);
                         self.alpha = 0.0;
                     }
                     completion:^(BOOL finished) {
                         self.hidden = YES;
                     }];
}

@end

// =============================================================================
//  MARK: - LSAccentPanel — kompakt, üveges színvezérlő panel
// =============================================================================

@interface LSAccentPanel : UIView
@property (nonatomic, copy) void (^sizeInvalidated)(void);
@property (nonatomic, strong) UIVisualEffectView *blurView;
@property (nonatomic, strong) UIView *tintView;
@property (nonatomic, strong) CAShapeLayer *borderLayer;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIStackView *contentStack;
@property (nonatomic, strong) UIStackView *swatchStack;
@property (nonatomic, strong) NSMutableArray<UIButton *> *swatchButtons;
@property (nonatomic, strong) UIButton *customSwatchButton;
@property (nonatomic, strong) CAGradientLayer *customSwatchGradient;
@property (nonatomic, strong) UIView *customSection;
@property (nonatomic, strong) UILabel *customTitleLabel;
@property (nonatomic, strong) UILabel *hexLabel;
@property (nonatomic, strong) UISlider *hueSlider;
@property (nonatomic, strong) UISlider *saturationSlider;
@property (nonatomic, strong) UISlider *brightnessSlider;
@property (nonatomic, strong) UILabel *gradientLabel;
@property (nonatomic, strong) UISwitch *gradientSwitch;
- (void)reload;
- (CGFloat)preferredHeightForWidth:(CGFloat)width;
@end

@implementation LSAccentPanel {
    BOOL _suppressSliderCallbacks;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.layer.cornerRadius = 28.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.45;
        self.layer.shadowRadius = 24.0;
        self.layer.shadowOffset = CGSizeMake(0.0, 12.0);

        _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
        _blurView.userInteractionEnabled = NO;
        [self addSubview:_blurView];

        _tintView = [[UIView alloc] init];
        _tintView.backgroundColor = LSRGBA(0.03, 0.035, 0.06, 0.60);
        _tintView.userInteractionEnabled = NO;
        [self addSubview:_tintView];

        _borderLayer = [CAShapeLayer layer];
        _borderLayer.fillColor = [UIColor clearColor].CGColor;
        _borderLayer.lineWidth = 1.2;
        _borderLayer.shadowOpacity = 0.7;
        _borderLayer.shadowRadius = 8.0;
        _borderLayer.shadowOffset = CGSizeZero;
        [self.layer addSublayer:_borderLayer];

        [self _buildContent];
        [self reload];
    }
    return self;
}

#pragma mark Felépítés

- (UIButton *)_roundButtonWithDiameter:(CGFloat)diameter {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.layer.cornerRadius = diameter * 0.5;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    button.layer.masksToBounds = YES;
    [button addTarget:self action:@selector(_swatchTapped:) forControlEvents:UIControlEventTouchUpInside];
    [button.widthAnchor constraintEqualToConstant:diameter].active = YES;
    [button.heightAnchor constraintEqualToConstant:diameter].active = YES;
    return button;
}

- (void)_buildContent {
    _contentStack = [[UIStackView alloc] init];
    _contentStack.axis = UILayoutConstraintAxisVertical;
    _contentStack.alignment = UIStackViewAlignmentFill;
    _contentStack.distribution = UIStackViewDistributionFill;
    _contentStack.spacing = 12.0;
    _contentStack.translatesAutoresizingMaskIntoConstraints = YES;
    [self addSubview:_contentStack];

    // --- Fejléc -------------------------------------------------------------
    UIStackView *header = [[UIStackView alloc] init];
    header.axis = UILayoutConstraintAxisHorizontal;
    header.alignment = UIStackViewAlignmentCenter;
    header.distribution = UIStackViewDistributionFill;
    header.spacing = 8.0;

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.text = @"Kiemelő szín";
    _titleLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightBold];
    _titleLabel.textColor = [UIColor whiteColor];
    _titleLabel.backgroundColor = [UIColor clearColor];
    [header addArrangedSubview:_titleLabel];

    UIView *spacer = [[UIView alloc] init];
    spacer.backgroundColor = [UIColor clearColor];
    [header addArrangedSubview:spacer];

    _closeButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [_closeButton setTitle:@"✕" forState:UIControlStateNormal];
    _closeButton.titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightBold];
    [_closeButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _closeButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.14];
    _closeButton.layer.cornerRadius = 13.0;
    _closeButton.layer.cornerCurve = kCACornerCurveContinuous;
    _closeButton.layer.masksToBounds = YES;
    [_closeButton addTarget:self action:@selector(_closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [_closeButton.widthAnchor constraintEqualToConstant:26.0].active = YES;
    [_closeButton.heightAnchor constraintEqualToConstant:26.0].active = YES;
    [header addArrangedSubview:_closeButton];

    [_contentStack addArrangedSubview:header];

    // --- Színfoltok ---------------------------------------------------------
    _swatchStack = [[UIStackView alloc] init];
    _swatchStack.axis = UILayoutConstraintAxisHorizontal;
    _swatchStack.alignment = UIStackViewAlignmentCenter;
    _swatchStack.distribution = UIStackViewDistributionEqualSpacing;
    _swatchStack.spacing = 8.0;
    [_swatchStack.heightAnchor constraintEqualToConstant:30.0].active = YES;

    _swatchButtons = [NSMutableArray array];
    NSArray<UIColor *> *presets = [LSAccentManager presetColors];
    for (NSUInteger index = 0; index < presets.count; index++) {
        UIButton *button = [self _roundButtonWithDiameter:30.0];
        button.backgroundColor = presets[index];
        button.tag = (NSInteger)index + 1;
        button.layer.borderWidth = 1.0;
        button.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
        [_swatchStack addArrangedSubview:button];
        [_swatchButtons addObject:button];
    }

    // Egyéni szín foltja: szivárvány színátmenet.
    _customSwatchButton = [self _roundButtonWithDiameter:30.0];
    _customSwatchButton.tag = 0;
    _customSwatchGradient = [CAGradientLayer layer];
    _customSwatchGradient.startPoint = CGPointMake(0.0, 0.5);
    _customSwatchGradient.endPoint = CGPointMake(1.0, 0.5);
    _customSwatchGradient.colors = @[
        (id)[UIColor colorWithRed:0.98 green:0.60 blue:0.90 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.55 green:0.80 blue:1.00 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.55 green:0.95 blue:0.75 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:1.00 green:0.85 blue:0.45 alpha:1.0].CGColor,
    ];
    _customSwatchGradient.cornerRadius = 15.0;
    _customSwatchGradient.cornerCurve = kCACornerCurveContinuous;
    _customSwatchGradient.masksToBounds = YES;
    [_customSwatchButton.layer addSublayer:_customSwatchGradient];
    [_swatchStack addArrangedSubview:_customSwatchButton];

    [_contentStack addArrangedSubview:_swatchStack];

    // --- Egyéni szín szekció ----------------------------------------------
    _customSection = [[UIView alloc] init];
    _customSection.backgroundColor = [UIColor clearColor];
    _customSection.clipsToBounds = NO;

    _customTitleLabel = [[UILabel alloc] init];
    _customTitleLabel.text = @"Egyéni szín";
    _customTitleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    _customTitleLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.65];
    _customTitleLabel.backgroundColor = [UIColor clearColor];
    [_customSection addSubview:_customTitleLabel];

    _hexLabel = [[UILabel alloc] init];
    _hexLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.0 weight:UIFontWeightMedium];
    _hexLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.55];
    _hexLabel.textAlignment = NSTextAlignmentRight;
    _hexLabel.backgroundColor = [UIColor clearColor];
    [_customSection addSubview:_hexLabel];

    _hueSlider = [self _sliderWithColors:@[
        (id)[UIColor colorWithRed:1.0 green:0.0 blue:0.0 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:1.0 green:0.5 blue:0.0 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:1.0 green:1.0 blue:0.0 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.0 green:1.0 blue:0.0 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.0 green:1.0 blue:1.0 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.0 green:0.0 blue:1.0 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:1.0 green:0.0 blue:1.0 alpha:1.0].CGColor,
    ] action:@selector(_hueChanged:)];
    [_customSection addSubview:_hueSlider];

    _saturationSlider = [self _sliderWithColors:@[
        (id)[UIColor colorWithWhite:1.0 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.8 green:0.4 blue:0.9 alpha:1.0].CGColor,
    ] action:@selector(_saturationChanged:)];
    [_customSection addSubview:_saturationSlider];

    _brightnessSlider = [self _sliderWithColors:@[
        (id)[UIColor colorWithWhite:0.0 alpha:1.0].CGColor,
        (id)[UIColor colorWithRed:0.8 green:0.4 blue:0.9 alpha:1.0].CGColor,
    ] action:@selector(_brightnessChanged:)];
    [_customSection addSubview:_brightnessSlider];

    [_customSection addSubview:[self _sliderCaption:@"H"]];
    [_customSection addSubview:[self _sliderCaption:@"S"]];
    [_customSection addSubview:[self _sliderCaption:@"V"]];

    [_contentStack addArrangedSubview:_customSection];
    _customSection.hidden = YES;

    // --- Színátmenet kapcsoló ----------------------------------------------
    UIStackView *gradientRow = [[UIStackView alloc] init];
    gradientRow.axis = UILayoutConstraintAxisHorizontal;
    gradientRow.alignment = UIStackViewAlignmentCenter;
    gradientRow.distribution = UIStackViewDistributionFill;
    gradientRow.spacing = 8.0;

    _gradientLabel = [[UILabel alloc] init];
    _gradientLabel.text = @"Folyamatos lágy színátmenet";
    _gradientLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
    _gradientLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.85];
    _gradientLabel.backgroundColor = [UIColor clearColor];
    [gradientRow addArrangedSubview:_gradientLabel];

    UIView *gradientSpacer = [[UIView alloc] init];
    gradientSpacer.backgroundColor = [UIColor clearColor];
    [gradientRow addArrangedSubview:gradientSpacer];

    _gradientSwitch = [[UISwitch alloc] init];
    [_gradientSwitch addTarget:self action:@selector(_gradientSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    [gradientRow addArrangedSubview:_gradientSwitch];

    [_contentStack addArrangedSubview:gradientRow];
}

- (UILabel *)_sliderCaption:(NSString *)caption {
    UILabel *label = [[UILabel alloc] init];
    label.text = caption;
    label.font = [UIFont monospacedDigitSystemFontOfSize:11.0 weight:UIFontWeightSemibold];
    label.textColor = [UIColor colorWithWhite:1.0 alpha:0.5];
    label.textAlignment = NSTextAlignmentCenter;
    label.backgroundColor = [UIColor clearColor];
    return label;
}

- (UISlider *)_sliderWithColors:(NSArray *)colors action:(SEL)action {
    UISlider *slider = [[UISlider alloc] init];
    slider.minimumValue = 0.0;
    slider.maximumValue = 1.0;
    slider.continuous = YES;
    [slider addTarget:self action:action forControlEvents:UIControlEventValueChanged];

    UIImage *track = [self.class _trackImageWithColors:colors];
    [slider setMinimumTrackImage:track forState:UIControlStateNormal];
    [slider setMaximumTrackImage:track forState:UIControlStateNormal];
    return slider;
}

+ (UIImage *)_trackImageWithColors:(NSArray *)colors {
    CGSize size = CGSizeMake(24.0, 4.0);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = [UIScreen mainScreen].scale;
    format.opaque = NO;

    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CAGradientLayer *gradient = [CAGradientLayer layer];
        gradient.frame = CGRectMake(0.0, 0.0, size.width, size.height);
        gradient.startPoint = CGPointMake(0.0, 0.5);
        gradient.endPoint = CGPointMake(1.0, 0.5);
        gradient.colors = colors;
        gradient.cornerRadius = 2.0;
        gradient.masksToBounds = YES;
        [gradient renderInContext:context.CGContext];
    }];
}

#pragma mark Elrendezés

- (void)layoutSubviews {
    [super layoutSubviews];

    CGRect bounds = self.bounds;
    if (CGRectIsEmpty(bounds)) return;

    _blurView.frame = bounds;
    _blurView.layer.cornerRadius = 28.0;
    _blurView.layer.cornerCurve = kCACornerCurveContinuous;
    _blurView.layer.masksToBounds = YES;

    _tintView.frame = bounds;
    _tintView.layer.cornerRadius = 28.0;
    _tintView.layer.cornerCurve = kCACornerCurveContinuous;
    _tintView.layer.masksToBounds = YES;

    _borderLayer.frame = bounds;
    _borderLayer.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(bounds, 0.6, 0.6)
                                                    cornerRadius:27.4].CGPath;
    _borderLayer.shadowPath = _borderLayer.path;
    self.layer.shadowPath = _borderLayer.path;

    _customSwatchGradient.frame = _customSwatchButton.bounds;

    // Az egyéni szín szekció belső elrendezése.
    CGFloat sectionWidth = CGRectGetWidth(_customSection.bounds);
    CGFloat sectionHeight = CGRectGetHeight(_customSection.bounds);
    if (sectionWidth > 0 && sectionHeight > 0) {
        _customTitleLabel.frame = CGRectMake(0.0, 0.0, sectionWidth * 0.55, 16.0);
        _hexLabel.frame = CGRectMake(sectionWidth * 0.55, 0.0, sectionWidth * 0.45, 16.0);

        CGFloat sliderY = 22.0;
        CGFloat sliderHeight = 26.0;
        CGFloat captionWidth = 16.0;

        NSArray<UISlider *> *sliders = @[_hueSlider, _saturationSlider, _brightnessSlider];
        NSArray<UIView *> *captionViews = [self _captionViews];
        for (NSUInteger index = 0; index < sliders.count; index++) {
            CGFloat y = sliderY + (CGFloat)index * sliderHeight;
            UISlider *slider = sliders[index];
            slider.frame = CGRectMake(captionWidth + 6.0, y, sectionWidth - captionWidth - 6.0, 22.0);

            if (index < captionViews.count) {
                captionViews[index].frame = CGRectMake(0.0, y + 3.0, captionWidth, 16.0);
            }
        }
    }
}

- (NSArray<UIView *> *)_captionViews {
    NSMutableArray<UIView *> *captions = [NSMutableArray array];
    for (UIView *view in _customSection.subviews) {
        if ([view isKindOfClass:[UILabel class]] && view != _customTitleLabel && view != _hexLabel) {
            [captions addObject:view];
        }
    }
    return captions;
}

- (CGFloat)preferredHeightForWidth:(CGFloat)width {
    CGFloat contentWidth = width - 32.0;
    if (contentWidth <= 0) return 200.0;

    _contentStack.frame = CGRectMake(16.0, 16.0, contentWidth, 10.0);
    [_contentStack layoutIfNeeded];

    CGSize fit = [_contentStack systemLayoutSizeFittingSize:CGSizeMake(contentWidth, UILayoutFittingCompressedSize.height)
                              withHorizontalFittingPriority:UILayoutPriorityRequired
                                    verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    CGFloat height = ceil(fit.height) + 32.0;

    if (height < 120.0) height = 200.0;
    return height;
}

#pragma mark Állapot

- (void)reload {
    LSAccentManager *manager = [LSAccentManager shared];

    // Kiválasztott folt kiemelése.
    for (UIButton *button in _swatchButtons) {
        BOOL selected = (manager.presetIndex >= 0 && button.tag == manager.presetIndex + 1 && !manager.gradientMode);
        button.layer.borderWidth = selected ? 2.0 : 1.0;
        button.layer.borderColor = selected
            ? [UIColor whiteColor].CGColor
            : [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
        button.layer.shadowOpacity = selected ? 0.7 : 0.0;
        button.layer.shadowColor = [manager.solidColor CGColor];
        button.layer.shadowRadius = 6.0;
        button.layer.shadowOffset = CGSizeZero;
        button.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:button.bounds
                                                              cornerRadius:15.0].CGPath;
    }

    BOOL customSelected = (manager.presetIndex < 0 && !manager.gradientMode);
    _customSwatchButton.layer.borderWidth = customSelected ? 2.0 : 1.0;
    _customSwatchButton.layer.borderColor = customSelected
        ? [UIColor whiteColor].CGColor
        : [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;

    _gradientSwitch.on = manager.gradientMode;

    // Egyéni szín csúszkák a jelenlegi színhez igazítva.
    CGFloat hue = 0.0, saturation = 0.0, brightness = 0.0, alpha = 0.0;
    [manager.solidColor getHue:&hue saturation:&saturation brightness:&brightness alpha:&alpha];

    _suppressSliderCallbacks = YES;
    _hueSlider.value = hue;
    _saturationSlider.value = saturation;
    _brightnessSlider.value = brightness;
    _suppressSliderCallbacks = NO;

    _hexLabel.text = [NSString stringWithFormat:@"#%02X%02X%02X",
                      (int)lround(manager.solidColor.CGColor ? 0 : 0),
                      0, 0];

    CGFloat red = 0, green = 0, blue = 0, a = 1;
    [manager.solidColor getRed:&red green:&green blue:&blue alpha:&a];
    _hexLabel.text = [NSString stringWithFormat:@"#%02X%02X%02X",
                      (int)lround(red * 255.0),
                      (int)lround(green * 255.0),
                      (int)lround(blue * 255.0)];

    [self _applyAccentToChrome:manager.accentColor];
}

- (void)_applyAccentToChrome:(UIColor *)accent {
    _borderLayer.strokeColor = accent.CGColor;
    _borderLayer.shadowColor = accent.CGColor;
    _gradientSwitch.onTintColor = accent;
    _closeButton.backgroundColor = [accent colorWithAlphaComponent:0.28];
}

#pragma mark Események

- (void)_swatchTapped:(UIButton *)sender {
    if (sender == _customSwatchButton) {
        _customSection.hidden = !_customSection.hidden;
        if (self.sizeInvalidated) self.sizeInvalidated();
        return;
    }

    [[LSAccentManager shared] selectPresetIndex:sender.tag - 1];
    [self reload];
}

- (void)_closeTapped {
    [[LSOverlayController shared] hidePanelAnimated:YES];
}

- (void)_gradientSwitchChanged:(UISwitch *)sender {
    [[LSAccentManager shared] setGradientMode:sender.isOn];
    [self reload];
}

- (void)_hueChanged:(UISlider *)sender {
    [self _customColorChanged];
}

- (void)_saturationChanged:(UISlider *)sender {
    [self _customColorChanged];
}

- (void)_brightnessChanged:(UISlider *)sender {
    [self _customColorChanged];
}

- (void)_customColorChanged {
    if (_suppressSliderCallbacks) return;

    UIColor *color = [UIColor colorWithHue:_hueSlider.value
                                saturation:_saturationSlider.value
                                brightness:_brightnessSlider.value
                                     alpha:1.0];
    [[LSAccentManager shared] selectCustomColor:color];
    [self reload];
}

@end

// =============================================================================
//  MARK: - LSOverlayWindow — átlátszó, érintést átengedő ablak
// =============================================================================

@interface LSOverlayWindow : UIWindow
@property (nonatomic, assign) BOOL passthrough;
@end

@implementation LSOverlayWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.passthrough) return nil;
    return [super hitTest:point withEvent:event];
}

@end

// =============================================================================
//  MARK: - LSOverlayController — ablak, panel, töltésjelző vezérlése
// =============================================================================

@implementation LSOverlayController {
    LSOverlayWindow *_window;
    UIView *_dimView;
    LSAccentPanel *_panel;
    LSChargingHUD *_chargingHUD;
    BOOL _panelVisible;
    BOOL _bootstrapped;
    NSTimer *_hudHideTimer;
}

+ (instancetype)shared {
    static LSOverlayController *shared;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[LSOverlayController alloc] init];
    });
    return shared;
}

- (void)bootstrap {
    if (_bootstrapped) return;
    _bootstrapped = YES;

    _window = [[LSOverlayWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    _window.windowLevel = UIWindowLevelAlert + 5000.0;
    _window.backgroundColor = [UIColor clearColor];
    _window.opaque = NO;
    _window.passthrough = YES;
    _window.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _window.hidden = NO;

    // Homályosító réteg a panel mögött.
    _dimView = [[UIView alloc] initWithFrame:_window.bounds];
    _dimView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.28];
    _dimView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _dimView.alpha = 0.0;
    _dimView.hidden = YES;
    [_dimView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(_dimTapped)]];
    [_window addSubview:_dimView];

    // Színvezérlő panel.
    _panel = [[LSAccentPanel alloc] init];
    _panel.hidden = YES;
    __weak LSAccentPanel *weakPanel = _panel;
    _panel.sizeInvalidated = ^{
        [weakPanel.superview layoutIfNeeded];
        [[LSOverlayController shared] _layoutPanelAnimated:YES];
    };
    [_window addSubview:_panel];

    // Töltéskapszula.
    _chargingHUD = [[LSChargingHUD alloc] init];
    _chargingHUD.frame = CGRectMake(0.0, 0.0, 216.0, 64.0);
    _chargingHUD.hidden = YES;
    [_window addSubview:_chargingHUD];

    [self _layoutHUD];
    [self _layoutPanelAnimated:NO];

    // Ablakméret követése (elforgatás,_safe area).
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(_screenLayoutDidChange)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(_screenLayoutDidChange)
                                                 name:UIDeviceOrientationDidChangeNotification
                                               object:nil];

    // Töltésfigyelés.
    [UIDevice currentDevice].batteryMonitoringEnabled = YES;
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(_batteryStateChanged)
                                                 name:UIDeviceBatteryStateDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(_batteryLevelChanged)
                                                 name:UIDeviceBatteryLevelDidChangeNotification
                                               object:nil];

    [[LSAccentRegistry shared] track:self
                                 key:(const void *)&_chargingHUD
                             handler:^(id target, UIColor *accent) {
                                 LSOverlayController *controller = (LSOverlayController *)target;
                                 [controller->_chargingHUD updateWithLevel:[UIDevice currentDevice].batteryLevel
                                                                  accent:accent
                                                                animated:NO];
                             }];

    [LSStatusBarTapHelper scan];
}

- (void)_screenLayoutDidChange {
    _window.frame = [UIScreen mainScreen].bounds;
    [self _layoutHUD];
    [self _layoutPanelAnimated:NO];
    [LSStatusBarTapHelper scan];
}

#pragma mark Panel

- (void)_layoutPanelAnimated:(BOOL)animated {
    CGFloat screenWidth = CGRectGetWidth(_window.bounds);
    CGFloat panelWidth = MIN(352.0, screenWidth - 24.0);
    CGFloat panelHeight = [_panel preferredHeightForWidth:panelWidth];

    CGFloat topInset = _window.safeAreaInsets.top;
    CGFloat y = MAX(topInset, 44.0) + 8.0;
    CGRect frame = CGRectMake(round((screenWidth - panelWidth) * 0.5), y, panelWidth, panelHeight);

    void (^apply)(void) = ^{
        self->_panel.frame = frame;
        [self->_panel layoutIfNeeded];
    };

    if (animated) {
        [UIView animateWithDuration:0.4 delay:0.0 usingSpringWithDamping:0.85 initialSpringVelocity:0.6 options:UIViewAnimationOptionBeginFromCurrentState animations:apply completion:nil];
    } else {
        apply();
    }
}

- (void)togglePanel {
    if (_panelVisible) {
        [self hidePanelAnimated:YES];
    } else {
        [self showPanelAnimated:YES];
    }
}

- (void)statusBarTripleTapped {
    [self togglePanel];
}

- (void)showPanelAnimated:(BOOL)animated {
    if (_panelVisible) return;
    _panelVisible = YES;

    _dimView.hidden = NO;
    _panel.hidden = NO;
    _window.passthrough = NO;

    [self _layoutPanelAnimated:NO];

    CGFloat y = _panel.frame.origin.y;
    _panel.alpha = 0.0;
    _panel.transform = CGAffineTransformMakeTranslation(0.0, -14.0);
    _dimView.alpha = 0.0;

    void (^apply)(void) = ^{
        self->_panel.alpha = 1.0;
        self->_panel.transform = CGAffineTransformIdentity;
        self->_dimView.alpha = 1.0;
    };

    if (animated) {
        [UIView animateWithDuration:0.45
                              delay:0.0
             usingSpringWithDamping:0.82
              initialSpringVelocity:0.7
                            options:UIViewAnimationOptionBeginFromCurrentState
                         animations:apply
                         completion:nil];
    } else {
        apply();
    }
    (void)y;
}

- (void)hidePanelAnimated:(BOOL)animated {
    if (!_panelVisible) return;
    _panelVisible = NO;

    void (^apply)(void) = ^{
        self->_panel.alpha = 0.0;
        self->_panel.transform = CGAffineTransformMakeTranslation(0.0, -14.0);
        self->_dimView.alpha = 0.0;
    };

    void (^completion)(BOOL) = ^(BOOL finished) {
        self->_panel.hidden = YES;
        self->_dimView.hidden = YES;
        self->_window.passthrough = YES;
    };

    if (animated) {
        [UIView animateWithDuration:0.28 delay:0.0 options:UIViewAnimationOptionBeginFromCurrentState animations:apply completion:completion];
    } else {
        apply();
        completion(YES);
    }
}

- (void)_dimTapped {
    [self hidePanelAnimated:YES];
}

#pragma mark Töltéskapszula

- (void)_layoutHUD {
    if (!_chargingHUD) return;

    CGFloat width = 216.0;
    CGFloat height = 64.0;
    CGFloat screenWidth = CGRectGetWidth(_window.bounds);
    CGFloat topInset = _window.safeAreaInsets.top;
    CGFloat y = MAX(topInset, 44.0) + 10.0;

    _chargingHUD.frame = CGRectMake(round((screenWidth - width) * 0.5), y, width, height);
    [_chargingHUD layoutIfNeeded];
}

- (void)showChargingHUD {
    if (!_chargingHUD) return;

    [_hudHideTimer invalidate];
    _hudHideTimer = nil;

    CGFloat level = [UIDevice currentDevice].batteryLevel;
    if (level < 0.0) level = 0.0;

    [_chargingHUD updateWithLevel:level accent:[LSAccentManager shared].accentColor animated:YES];
    [self _layoutHUD];
    [_chargingHUD showAnimated];

    __weak LSOverlayController *weakSelf = self;
    _hudHideTimer = [NSTimer timerWithTimeInterval:3.4
                                            target:weakSelf
                                          selector:@selector(_hideChargingHUD)
                                          userInfo:nil
                                           repeats:NO];
    [[NSRunLoop mainRunLoop] addTimer:_hudHideTimer forMode:NSRunLoopCommonModes];
}

- (void)_hideChargingHUD {
    [_chargingHUD hideAnimated];
    [_hudHideTimer invalidate];
    _hudHideTimer = nil;
}

- (void)_batteryStateChanged {
    UIDeviceBatteryState state = [UIDevice currentDevice].batteryState;
    if (state == UIDeviceBatteryStateCharging || state == UIDeviceBatteryStateFull) {
        [self showChargingHUD];
    }
}

- (void)_batteryLevelChanged {
    if (_chargingHUD.visible) {
        CGFloat level = [UIDevice currentDevice].batteryLevel;
        if (level < 0.0) level = 0.0;
        [_chargingHUD updateWithLevel:level accent:[LSAccentManager shared].accentColor animated:NO];
    }
}

@end

// =============================================================================
//  MARK: - LSStatusBarTapHelper — háromkoppintás-figyelés az állapotsoron
// =============================================================================

@interface LSStatusBarTapHelper : NSObject
+ (void)installOnView:(UIView *)view;
+ (void)scan;
@end


@implementation LSStatusBarTapHelper

+ (void)installOnView:(UIView *)view {
    if (!view) return;
    if (objc_getAssociatedObject(view, kLSStatusBarTapKey)) return;

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:[LSOverlayController shared]
                                                                           action:@selector(statusBarTripleTapped)];
    tap.numberOfTapsRequired = 3;
    tap.cancelsTouchesInView = NO;
    tap.delaysTouchesBegan = NO;
    tap.delaysTouchesEnded = NO;

    [view addGestureRecognizer:tap];
    objc_setAssociatedObject(view, kLSStatusBarTapKey, tap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if (!view.userInteractionEnabled) {
        view.userInteractionEnabled = YES;
    }
}

+ (void)scan {
    NSArray<UIWindow *> *windows = nil;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    windows = [UIApplication sharedApplication].windows;
#pragma clang diagnostic pop

    NSMutableSet<UIView *> *visited = [NSMutableSet set];
    for (UIWindow *window in windows) {
        [self _scanView:window visited:visited];
    }
}

+ (void)_scanView:(UIView *)view visited:(NSMutableSet<UIView *> *)visited {
    if (!view || [visited containsObject:view]) return;
    [visited addObject:view];

    NSString *className = NSStringFromClass(view.class);
    if ([className containsString:@"StatusBar"]) {
        [self installOnView:view];
        [self installOnView:view.window];
    }

    for (UIView *subview in view.subviews) {
        [self _scanView:subview visited:visited];
    }
}

@end

// =============================================================================
//  MARK: - Hookok
// =============================================================================

%group LuminaMainHooks

// -----------------------------------------------------------------------------
//  SBIconView — üveges keret, izzás, rugós érintés
// -----------------------------------------------------------------------------
%hook SBIconView

- (void)layoutSubviews {
    %orig;
    [LSIconDecorator applyToIconView:self];
}

- (void)didMoveToWindow {
    %orig;
    [LSIconDecorator applyToIconView:self];
}

- (void)setHighlighted:(BOOL)highlighted {
    %orig;
    [UIView animateWithDuration:0.25
                          delay:0.0
         usingSpringWithDamping:0.62
          initialSpringVelocity:1.4
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
                         self.transform = highlighted ? CGAffineTransformMakeScale(1.10, 1.10) : CGAffineTransformIdentity;
                     }
                     completion:nil];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    %orig;
    if (!self.highlighted) {
        [UIView animateWithDuration:0.25
                              delay:0.0
             usingSpringWithDamping:0.62
              initialSpringVelocity:1.4
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{
                             self.transform = CGAffineTransformMakeScale(1.10, 1.10);
                         }
                         completion:nil];
    }
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    %orig;
    [UIView animateWithDuration:0.25
                          delay:0.0
         usingSpringWithDamping:0.62
          initialSpringVelocity:1.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
                         self.transform = CGAffineTransformIdentity;
                     }
                     completion:nil];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    %orig;
    [UIView animateWithDuration:0.25
                          delay:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
                         self.transform = CGAffineTransformIdentity;
                     }
                     completion:nil];
}

%end

// -----------------------------------------------------------------------------
//  SBDockView — sötét, lebegő üvegkapszula
// -----------------------------------------------------------------------------
%hook SBDockView

- (void)layoutSubviews {
    %orig;
    [self _ls_applyDockGlass];
}

- (void)didMoveToWindow {
    %orig;
    [self _ls_applyDockGlass];
}

%end

// -----------------------------------------------------------------------------
//  SBFLockScreenDateView — vastag, modern záróképernyőóra
// -----------------------------------------------------------------------------
%hook SBFLockScreenDateView

- (void)layoutSubviews {
    %orig;
    [self _ls_applyClockStyle];
}

%end

// -----------------------------------------------------------------------------
//  UIStatusBar — három koppintás a színpanelhez
// -----------------------------------------------------------------------------
%hook UIStatusBar

- (void)didMoveToWindow {
    %orig;
    [LSStatusBarTapHelper installOnView:self];
}

- (void)layoutSubviews {
    %orig;
    [LSStatusBarTapHelper installOnView:self];
}

%end

%end // LuminaMainHooks

// -----------------------------------------------------------------------------
//  Záróképernyőóra betűtípusa (csak akkor, ha a selektor létezik)
// -----------------------------------------------------------------------------
%group LuminaClockFontHooks
%hook SBFLockScreenDateView
+ (UIFont *)timeFont {
    UIFont *original = %orig;
    CGFloat size = original.pointSize > 0 ? original.pointSize : 88.0;
    return LSClockFont(size);
}
%end
%end // LuminaClockFontHooks

// -----------------------------------------------------------------------------
//  _UIBatteryView — az állapotsori elem átszínezése
// -----------------------------------------------------------------------------
%group LuminaBatteryViewHooks
%hook _UIBatteryView

- (void)layoutSubviews {
    %orig;
    [self _ls_applyAccent];
}

- (void)didMoveToWindow {
    %orig;
    [self _ls_applyAccent];
}

%end
%end // LuminaBatteryViewHooks

// -----------------------------------------------------------------------------
//  CSChargingViewController — töltésjelző megjelenítése (iOS 13–15)
// -----------------------------------------------------------------------------
%group LuminaChargingVCHooks
%hook CSChargingViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [[LSOverlayController shared] showChargingHUD];
}

%end
%end // LuminaChargingVCHooks

// -----------------------------------------------------------------------------
//  SBLockScreenBatteryChargingViewController — ugyanez iOS 16-on
// -----------------------------------------------------------------------------
%group LuminaLockScreenChargingHooks
%hook SBLockScreenBatteryChargingViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [[LSOverlayController shared] showChargingHUD];
}

%end
%end // LuminaLockScreenChargingHooks

// =============================================================================
//  MARK: - Kategóriák (a hookok segédmetódusai)
// =============================================================================

@implementation SBDockView (LuminaDockGlass)

- (void)_ls_applyDockGlass {
    LSDockGlassView *glass = objc_getAssociatedObject(self, kLSDockGlassKey);
    if (!glass) {
        glass = [[LSDockGlassView alloc] init];
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(self, kLSDockGlassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        UIView *anchor = nil;
        if ([self respondsToSelector:@selector(dockListView)]) {
            anchor = self.dockListView;
        }
        if (anchor && anchor.superview == self) {
            [self insertSubview:glass belowSubview:anchor];
        } else {
            [self insertSubview:glass atIndex:0];
        }

        __weak SBDockView *weakSelf = self;
        [[LSAccentRegistry shared] track:self key:kLSDockAccentKey handler:^(id target, UIColor *accent) {
            [(SBDockView *)target _ls_applyDockGlass];
        }];
    }

    // A gyári háttér elrejtése — a mi üvegünk jelenik meg helyette.
    if ([self respondsToSelector:@selector(backgroundView)]) {
        UIView *background = self.backgroundView;
        if (background && !background.hidden) {
            background.hidden = YES;
        }
    }

    glass.frame = self.bounds;

    CGFloat radius = CGRectGetHeight(self.bounds) * 0.42;
    if ([self respondsToSelector:@selector(backgroundView)]) {
        UIView *background = self.backgroundView;
        if (background.layer.cornerRadius > 0.5) {
            radius = background.layer.cornerRadius;
        }
    }
    glass.cornerRadius = radius;

    [glass applyAccent:[LSAccentManager shared].accentColor];
    [glass setNeedsLayout];
}

@end


@implementation SBFLockScreenDateView (LuminaClock)

- (void)_ls_applyClockStyle {
    UIColor *accent = [LSAccentManager shared].accentColor;

    // A gyári színfelülírás — ez tartja életben a színt a rendszer layouthoz.
    if ([self respondsToSelector:@selector(setTextColor:)]) {
        UIColor *current = nil;
        if ([self respondsToSelector:@selector(textColor)]) {
            current = self.textColor;
        }
        if (![current isEqual:accent]) {
            self.textColor = accent;
        }
    }

    [self _ls_styleLabelsInView:self accent:accent];

    __weak SBFLockScreenDateView *weakSelf = self;
    [[LSAccentRegistry shared] track:self key:kLSClockAccentKey handler:^(id target, UIColor *color) {
        [(SBFLockScreenDateView *)target _ls_applyClockStyle];
    }];
    (void)weakSelf;
}

- (void)_ls_styleLabelsInView:(UIView *)view accent:(UIColor *)accent {
    for (UIView *subview in view.subviews) {
        if ([subview isKindOfClass:[UILabel class]]) {
            UILabel *label = (UILabel *)subview;
            if (!label.hidden && label.text.length > 0) {
                CGFloat pointSize = label.font.pointSize;
                if (pointSize >= 30.0) {
                    LSStyleClockLabel(label, YES, accent);
                } else if (pointSize >= 11.0) {
                    LSStyleClockLabel(label, NO, accent);
                }
            }
        }
        [self _ls_styleLabelsInView:subview accent:accent];
    }
}

@end


@implementation _UIBatteryView (LuminaBattery)

- (void)_ls_applyAccent {
    UIColor *accent = [LSAccentManager shared].accentColor;

    if ([self respondsToSelector:@selector(setTintColor:)]) {
        if (![self.tintColor isEqual:accent]) {
            self.tintColor = accent;
        }
    }
    if ([self respondsToSelector:@selector(setFillColor:)]) {
        if (![self.fillColor isEqual:accent]) {
            self.fillColor = accent;
        }
    }

    [[LSAccentRegistry shared] track:self key:kLSBatteryAccentKey handler:^(id target, UIColor *color) {
        if ([target respondsToSelector:@selector(setTintColor:)]) {
            [(UIView *)target setTintColor:color];
        }
        if ([target respondsToSelector:@selector(setFillColor:)]) {
            [(id)target setFillColor:color];
        }
    }];
}

@end


// =============================================================================
//  MARK: - Betöltés
// =============================================================================

%ctor {
    @autoreleasepool {
        [LSAccentManager shared];
        [LSAccentRegistry shared];

        %init(LuminaMainHooks);

        if (NSClassFromString(@"SBFLockScreenDateView") &&
            class_getClassMethod(NSClassFromString(@"SBFLockScreenDateView"), @selector(timeFont))) {
            %init(LuminaClockFontHooks);
        }
        if (NSClassFromString(@"_UIBatteryView")) {
            %init(LuminaBatteryViewHooks);
        }
        if (NSClassFromString(@"CSChargingViewController")) {
            %init(LuminaChargingVCHooks);
        }
        if (NSClassFromString(@"SBLockScreenBatteryChargingViewController")) {
            %init(LuminaLockScreenChargingHooks);
        }

        // Az ablakot kicsit késleltetve hozzuk létre, hogy a SpringBoard
        // teljesen felálljon mielőtt bármit rajzolunk.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
                           [[LSOverlayController shared] bootstrap];
                       });
    }
}

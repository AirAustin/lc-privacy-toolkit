#import "PTHooks.h"
#import "PTConfig.h"
#import "PTScreenLayout.h"
#import <objc/runtime.h>
#import "PTHookEngine.h"

#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// ============================================================================
// UIKit musi budować okna, klawiaturę i kolekcje cech z rzeczywistych danych.
// Użyj adresu wywołującego hook, bez dodatkowej ramki funkcji pomocniczej.
#define PT_SYSTEM_UI_CALL() PTIsAddressInDyldSharedCache(__builtin_return_address(0))

// SYNTETYCZNY UITextInputMode DLA AKTYWNYCH KLAWIATUR I JĘZYKA KLAWIATURY
// ============================================================================

@interface PTSyntheticTextInputMode : UITextInputMode
@property (nonatomic, copy) NSString *ptPrimaryLanguage;
@property (nonatomic, copy) NSString *ptIdentifier;
- (instancetype)initWithIdentifier:(NSString *)identifier primaryLanguage:(NSString *)lang;
@end

@implementation PTSyntheticTextInputMode

- (instancetype)initWithIdentifier:(NSString *)identifier primaryLanguage:(NSString *)lang {
    self = [super init];
    if (self) {
        _ptIdentifier = [identifier copy] ?: @"pl_PL@sw=QWERTY-Polish;hw=Automatic";
        _ptPrimaryLanguage = [lang copy] ?: @"pl-PL";
    }
    return self;
}

- (NSString *)primaryLanguage {
    return _ptPrimaryLanguage;
}

- (id)valueForKey:(NSString *)key {
    if ([key isEqualToString:@"identifier"] || [key isEqualToString:@"normalizedIdentifier"]) {
        return _ptIdentifier;
    }
    if ([key isEqualToString:@"primaryLanguage"]) {
        return _ptPrimaryLanguage;
    }
    return [super valueForKey:key];
}

@end

// ============================================================================
// UIScreen: ROZDZIELCZOŚĆ, SKALA, ODŚWIEŻANIE, JASNOŚĆ, IS_CAPTURED
// ============================================================================

static IMP orig_UIScreen_nativeBounds = NULL;
static CGRect hook_UIScreen_nativeBounds(UIScreen *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && !PT_SYSTEM_UI_CALL() && cfg.spoofScreenResolution && cfg.screenNativeWidthPx > 0 && cfg.screenNativeHeightPx > 0) {
        return CGRectMake(0.0, 0.0, cfg.screenNativeWidthPx, cfg.screenNativeHeightPx);
    }
    return ((CGRect (*)(UIScreen *, SEL))orig_UIScreen_nativeBounds)(self, _cmd);
}

static IMP orig_UIScreen_nativeScale = NULL;
static CGFloat hook_UIScreen_nativeScale(UIScreen *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && !PT_SYSTEM_UI_CALL() && cfg.spoofScreenResolution && cfg.screenScale >= 1.0) {
        return (CGFloat)cfg.nativeScreenScale;
    }
    return ((CGFloat (*)(UIScreen *, SEL))orig_UIScreen_nativeScale)(self, _cmd);
}

static IMP orig_UIScreen_scale = NULL;
static CGFloat hook_UIScreen_scale(UIScreen *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && !PT_SYSTEM_UI_CALL() && cfg.spoofScreenResolution && cfg.screenScale >= 1.0) {
        return (CGFloat)cfg.screenScale;
    }
    return ((CGFloat (*)(UIScreen *, SEL))orig_UIScreen_scale)(self, _cmd);
}

static IMP orig_UIScreen_bounds = NULL;
static __thread BOOL pt_adjusting_layout;

static CGRect hook_UIScreen_bounds(UIScreen *self, SEL _cmd) {
    CGRect actual = ((CGRect (*)(UIScreen *, SEL))orig_UIScreen_bounds)(self, _cmd);
    if (pt_adjusting_layout) return actual;
    PTConfig *cfg = PTConfig.sharedConfig;
    if (!cfg.tweakEnabled || !cfg.spoofScreenResolution || cfg.screenNativeWidthPx <= 0 ||
        cfg.screenNativeHeightPx <= 0 || cfg.screenScale < 1.0 ||
        (!cfg.spoofLogicalScreenBounds && PT_SYSTEM_UI_CALL()) || self != UIScreen.mainScreen) return actual;
    PTSize size = pt_oriented_size((PTSize){cfg.logicalScreenWidth, cfg.logicalScreenHeight},
                                   (PTSize){actual.size.width, actual.size.height});
    return CGRectMake(0, 0, size.width, size.height);
}

CGRect PTGetRealMainScreenBounds(void) {
    UIScreen *main = [UIScreen mainScreen];
    if (orig_UIScreen_bounds) {
        return ((CGRect (*)(UIScreen *, SEL))orig_UIScreen_bounds)(main, @selector(bounds));
    }
    return main.bounds;
}

// Przesuń dokładnie jeden poziom hierarchii — okno albo jego zawartość.
// Zmiana center zachowuje lokalny układ współrzędnych i obsługę dotyku.
static char pt_layout_key;
static PTSize pt_size(CGSize size) {
    return (PTSize){size.width, size.height};
}

static BOOL pt_center_view(UIView *view, CGRect parent, PTSize profile) {
    if (!view || !CGAffineTransformIsIdentity(view.transform)) return NO;
    CGRect frame = view.frame;
    NSValue *last = objc_getAssociatedObject(view, &pt_layout_key);
    BOOL placed = last && CGPointEqualToPoint(frame.origin, last.CGPointValue);
    if (!placed && !CGPointEqualToPoint(frame.origin, parent.origin)) {
        if (last) objc_setAssociatedObject(view, &pt_layout_key, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return NO;
    }
    PTPoint delta = {0, 0};
    BOOL fit = pt_center_in_scene(pt_size(parent.size), profile, pt_size(frame.size), &delta);
    if (!fit && !placed) return NO;
    CGPoint origin = CGPointMake(parent.origin.x + delta.x, parent.origin.y + delta.y);
    if (fit && placed && fabs(frame.origin.x - origin.x) < 0.5 && fabs(frame.origin.y - origin.y) < 0.5) return YES;
    if (!CGPointEqualToPoint(frame.origin, origin)) {
        CGPoint center = view.center;
        center.x += origin.x - frame.origin.x;
        center.y += origin.y - frame.origin.y;
        [UIView performWithoutAnimation:^{ view.center = center; }];
    }
    objc_setAssociatedObject(view, &pt_layout_key, fit ? [NSValue valueWithCGPoint:view.frame.origin] : nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return fit;
}

// Nie relayoutuj pomocniczych okien ani hierarchii podczas prezentacji
// kontrolera systemowego (np. logowania) i jego zamykania.
static BOOL pt_guest_layout_candidate(UIWindow *window) {
    if (!window.isKeyWindow || window.hidden || window.windowLevel != UIWindowLevelNormal ||
        window.screen != UIScreen.mainScreen) return NO;
    UIViewController *root = window.rootViewController;
    if (!root || root.presentedViewController || root.isBeingPresented || root.isBeingDismissed) return NO;
    NSBundle *owner = [NSBundle bundleForClass:root.class];
    return ![owner.bundleIdentifier isEqualToString:@"com.apple.SafariServices"] &&
           ![owner.bundleIdentifier isEqualToString:@"com.apple.AuthenticationServices"];
}

static void pt_center_guest(UIWindow *window) {
    if (pt_adjusting_layout || !NSThread.isMainThread || !pt_guest_layout_candidate(window)) return;
    pt_adjusting_layout = YES;
    @try {
        PTConfig *cfg = PTConfig.sharedConfig;
        PTSize profile = cfg.tweakEnabled && cfg.spoofScreenResolution ?
            (PTSize){cfg.logicalScreenWidth, cfg.logicalScreenHeight} : (PTSize){0, 0};
        UIWindowScene *scene = window.windowScene;
        CGRect area = scene ? scene.coordinateSpace.bounds : PTGetRealMainScreenBounds();
        if (CGRectIsEmpty(area) || pt_center_view(window, area, profile)) return;
        if (!pt_matching_size(pt_size(window.bounds.size), pt_size(area.size))) return;
        UIView *root = window.rootViewController.viewIfLoaded;
        UIView *parent = root.superview;
        if (parent && parent != window && parent.superview == window &&
            pt_center_view(parent, window.bounds, profile)) return;
        if (!parent || !pt_matching_size(pt_size(parent.bounds.size), pt_size(area.size))) return;
        if (pt_center_view(root, parent.bounds, profile)) return;
        if (!pt_matching_size(pt_size(root.bounds.size), pt_size(area.size))) return;
        // Niektóre aplikacje osadzają własny widok w pełnoekranowym kontrolerze.
        for (UIView *child in root.subviews) {
            if (!child.hidden && pt_center_view(child, root.bounds, profile)) break;
        }
    } @finally {
        pt_adjusting_layout = NO;
    }
}

static IMP orig_UIWindow_layoutSubviews;
static void hook_UIWindow_layoutSubviews(UIWindow *window, SEL cmd) {
    ((void (*)(id, SEL))orig_UIWindow_layoutSubviews)(window, cmd);
    pt_center_guest(window);
}

static void pt_install_guest_layout(void) {
    PTHookInstanceMethod(UIWindow.class, @selector(layoutSubviews),
                         (IMP)hook_UIWindow_layoutSubviews, &orig_UIWindow_layoutSubviews);
    NSNotificationCenter *events = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[UIWindowDidBecomeVisibleNotification, UIWindowDidBecomeKeyNotification]) {
        [events addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            if (![note.object isKindOfClass:UIWindow.class] || !pt_guest_layout_candidate(note.object)) return;
            __weak UIWindow *window = note.object;
            [window setNeedsLayout];
            // W części aplikacji kontroler osadza zawartość po pierwszym układzie okna.
            dispatch_async(dispatch_get_main_queue(), ^{ if (window) pt_center_guest(window); });
        }];
    }
    [events addObserverForName:PTConfigDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
        usingBlock:^(NSNotification *note) {
            for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
                if (![scene isKindOfClass:UIWindowScene.class]) continue;
                UIWindow *window = ((UIWindowScene *)scene).keyWindow;
                if (pt_guest_layout_candidate(window)) [window setNeedsLayout];
            }
        }];
}

static IMP orig_UIScreen_maximumFramesPerSecond = NULL;
static NSInteger hook_UIScreen_maximumFramesPerSecond(UIScreen *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && !PT_SYSTEM_UI_CALL() && cfg.spoofRefreshRate && cfg.maximumFramesPerSecond > 0) {
        return cfg.maximumFramesPerSecond;
    }
    return ((NSInteger (*)(UIScreen *, SEL))orig_UIScreen_maximumFramesPerSecond)(self, _cmd);
}

static IMP orig_UIScreen_brightness = NULL;
static CGFloat hook_UIScreen_brightness(UIScreen *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofBrightnessAndAudio) {
        return (CGFloat)cfg.customScreenBrightness;
    }
    return ((CGFloat (*)(UIScreen *, SEL))orig_UIScreen_brightness)(self, _cmd);
}

static IMP orig_UIScreen_isCaptured = NULL;
static BOOL hook_UIScreen_isCaptured(UIScreen *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofBrightnessAndAudio) {
        return NO;
    }
    return ((BOOL (*)(UIScreen *, SEL))orig_UIScreen_isCaptured)(self, _cmd);
}

// ============================================================================
// DARK MODE & DYNAMIC TYPE: UITraitCollection & UIApplication
// ============================================================================

static IMP orig_UITraitCollection_userInterfaceStyle = NULL;
static UIUserInterfaceStyle hook_UITraitCollection_userInterfaceStyle(UITraitCollection *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && !PT_SYSTEM_UI_CALL() && cfg.spoofDarkMode) {
        return (UIUserInterfaceStyle)cfg.userInterfaceStyle;
    }
    return ((UIUserInterfaceStyle (*)(UITraitCollection *, SEL))orig_UITraitCollection_userInterfaceStyle)(self, _cmd);
}

static IMP orig_UITraitCollection_preferredContentSizeCategory = NULL;
static UIContentSizeCategory hook_UITraitCollection_preferredContentSizeCategory(UITraitCollection *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && !PT_SYSTEM_UI_CALL() && cfg.spoofAccessibility && cfg.accContentSizeCategory.length > 0) {
        return (UIContentSizeCategory)cfg.accContentSizeCategory;
    }
    return ((UIContentSizeCategory (*)(UITraitCollection *, SEL))orig_UITraitCollection_preferredContentSizeCategory)(self, _cmd);
}

static IMP orig_UIApplication_preferredContentSizeCategory = NULL;
static UIContentSizeCategory hook_UIApplication_preferredContentSizeCategory(UIApplication *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && !PT_SYSTEM_UI_CALL() && cfg.spoofAccessibility && cfg.accContentSizeCategory.length > 0) {
        return (UIContentSizeCategory)cfg.accContentSizeCategory;
    }
    return ((UIContentSizeCategory (*)(UIApplication *, SEL))orig_UIApplication_preferredContentSizeCategory)(self, _cmd);
}

// ============================================================================
// KLAWIATURY: UITextInputMode & UIResponder
// ============================================================================

static NSString *pt_extract_lang_from_kb_id(NSString *kbId, NSString *fallback) {
    if ([kbId hasPrefix:@"emoji"]) return @"emoji";
    NSRange atRange = [kbId rangeOfString:@"@"];
    NSString *prefix = (atRange.location != NSNotFound) ? [kbId substringToIndex:atRange.location] : kbId;
    prefix = [prefix stringByReplacingOccurrencesOfString:@"_" withString:@"-"];
    return (prefix.length > 0) ? prefix : fallback;
}

static IMP orig_UITextInputMode_activeInputModes = NULL;
static NSArray<UITextInputMode *> *hook_UITextInputMode_activeInputModes(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && !PT_SYSTEM_UI_CALL() && cfg.spoofActiveKeyboards && cfg.activeKeyboards.count > 0) {
        NSMutableArray<UITextInputMode *> *arr = [NSMutableArray arrayWithCapacity:cfg.activeKeyboards.count];
        NSString *primaryFallback = cfg.spoofCurrentKeyboardLanguage ? cfg.currentKeyboardLanguage : @"pl-PL";
        NSArray<NSString *> *keys = cfg.activeKeyboards;
        for (NSUInteger i = 0; i < keys.count; i++) {
            NSString *kbId = keys[i];
            NSString *lang = (i == 0 && cfg.spoofCurrentKeyboardLanguage && cfg.currentKeyboardLanguage.length > 0)
                             ? cfg.currentKeyboardLanguage
                             : pt_extract_lang_from_kb_id(kbId, primaryFallback);
            PTSyntheticTextInputMode *m = [[PTSyntheticTextInputMode alloc] initWithIdentifier:kbId primaryLanguage:lang];
            if (m) [arr addObject:m];
        }
        return [arr copy];
    }
    return ((NSArray<UITextInputMode *> *(*)(id, SEL))orig_UITextInputMode_activeInputModes)(self, _cmd);
}

static IMP orig_UITextInputMode_currentInputMode = NULL;
static UITextInputMode *hook_UITextInputMode_currentInputMode(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && !PT_SYSTEM_UI_CALL() && cfg.spoofCurrentKeyboardLanguage && cfg.currentKeyboardLanguage.length > 0) {
        NSString *firstId = (cfg.activeKeyboards.count > 0) ? cfg.activeKeyboards.firstObject : cfg.currentKeyboardLanguage;
        return [[PTSyntheticTextInputMode alloc] initWithIdentifier:firstId primaryLanguage:cfg.currentKeyboardLanguage];
    }
    return ((UITextInputMode *(*)(id, SEL))orig_UITextInputMode_currentInputMode)(self, _cmd);
}

static IMP orig_UITextInputMode_primaryLanguage = NULL;
static NSString *hook_UITextInputMode_primaryLanguage(UITextInputMode *self, SEL _cmd) {
    if ([self isKindOfClass:[PTSyntheticTextInputMode class]]) {
        return [(PTSyntheticTextInputMode *)self ptPrimaryLanguage];
    }
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && !PT_SYSTEM_UI_CALL() && cfg.spoofCurrentKeyboardLanguage && cfg.currentKeyboardLanguage.length > 0) {
        return cfg.currentKeyboardLanguage;
    }
    return ((NSString *(*)(UITextInputMode *, SEL))orig_UITextInputMode_primaryLanguage)(self, _cmd);
}

// ============================================================================
// FUNKCJE C UIACCESSIBILITY (14 WEKTORÓW FINGERPRINTINGU DOSTĘPNOŚCI)
// ============================================================================

#define PT_DEFINE_ACC_HOOK(FuncName, ConfigProp) \
static BOOL (*orig_##FuncName)(void) = NULL; \
static BOOL hook_##FuncName(void) { \
    PTConfig *cfg = [PTConfig sharedConfig]; \
    if (cfg.tweakEnabled && cfg.spoofAccessibility) { \
        return cfg.ConfigProp; \
    } \
    return orig_##FuncName ? orig_##FuncName() : NO; \
}

PT_DEFINE_ACC_HOOK(UIAccessibilityIsVoiceOverRunning, accVoiceOverRunning)
PT_DEFINE_ACC_HOOK(UIAccessibilityIsBoldTextEnabled, accBoldTextEnabled)
PT_DEFINE_ACC_HOOK(UIAccessibilityIsReduceMotionEnabled, accReduceMotionEnabled)
PT_DEFINE_ACC_HOOK(UIAccessibilityIsReduceTransparencyEnabled, accReduceTransparencyEnabled)
PT_DEFINE_ACC_HOOK(UIAccessibilityDarkerSystemColorsEnabled, accDarkerSystemColorsEnabled)
PT_DEFINE_ACC_HOOK(UIAccessibilityIsInvertColorsEnabled, accInvertColorsEnabled)
PT_DEFINE_ACC_HOOK(UIAccessibilityIsMonoAudioEnabled, accMonoAudioEnabled)
PT_DEFINE_ACC_HOOK(UIAccessibilityIsClosedCaptioningEnabled, accClosedCaptioningEnabled)
PT_DEFINE_ACC_HOOK(UIAccessibilityIsGuidedAccessEnabled, accGuidedAccessEnabled)
PT_DEFINE_ACC_HOOK(UIAccessibilityIsSwitchControlRunning, accSwitchControlRunning)
PT_DEFINE_ACC_HOOK(UIAccessibilityIsShakeToUndoEnabled, accShakeToUndoEnabled)
PT_DEFINE_ACC_HOOK(UIAccessibilityIsAssistiveTouchRunning, accAssistiveTouchRunning)
PT_DEFINE_ACC_HOOK(UIAccessibilityShouldDifferentiateWithoutColor, accDifferentiateWithoutColor)

void PTInstallScreenAndUIHooks(void) {
    Class screenCls = [UIScreen class];
    PTHookInstanceMethod(screenCls, @selector(nativeBounds), (IMP)hook_UIScreen_nativeBounds, &orig_UIScreen_nativeBounds);
    PTHookInstanceMethod(screenCls, @selector(nativeScale), (IMP)hook_UIScreen_nativeScale, &orig_UIScreen_nativeScale);
    PTHookInstanceMethod(screenCls, @selector(scale), (IMP)hook_UIScreen_scale, &orig_UIScreen_scale);
    PTHookInstanceMethod(screenCls, @selector(bounds), (IMP)hook_UIScreen_bounds, &orig_UIScreen_bounds);
    PTHookInstanceMethod(screenCls, @selector(maximumFramesPerSecond), (IMP)hook_UIScreen_maximumFramesPerSecond, &orig_UIScreen_maximumFramesPerSecond);
    PTHookInstanceMethod(screenCls, @selector(brightness), (IMP)hook_UIScreen_brightness, &orig_UIScreen_brightness);
    PTHookInstanceMethod(screenCls, @selector(isCaptured), (IMP)hook_UIScreen_isCaptured, &orig_UIScreen_isCaptured);

    pt_install_guest_layout();

    Class traitCls = [UITraitCollection class];
    PTHookInstanceMethod(traitCls, @selector(userInterfaceStyle), (IMP)hook_UITraitCollection_userInterfaceStyle, &orig_UITraitCollection_userInterfaceStyle);
    PTHookInstanceMethod(traitCls, @selector(preferredContentSizeCategory), (IMP)hook_UITraitCollection_preferredContentSizeCategory, &orig_UITraitCollection_preferredContentSizeCategory);
    PTHookInstanceMethod([UIApplication class], @selector(preferredContentSizeCategory), (IMP)hook_UIApplication_preferredContentSizeCategory, &orig_UIApplication_preferredContentSizeCategory);

    Class kbCls = [UITextInputMode class];
    PTHookClassMethod(kbCls, @selector(activeInputModes), (IMP)hook_UITextInputMode_activeInputModes, &orig_UITextInputMode_activeInputModes);
    PTHookClassMethod(kbCls, @selector(currentInputMode), (IMP)hook_UITextInputMode_currentInputMode, &orig_UITextInputMode_currentInputMode);
    PTHookInstanceMethod(kbCls, @selector(primaryLanguage), (IMP)hook_UITextInputMode_primaryLanguage, &orig_UITextInputMode_primaryLanguage);

    // Funkcje C UIAccessibility
    PTRebindSymbol("UIAccessibilityIsVoiceOverRunning", (void *)&UIAccessibilityIsVoiceOverRunning, (void *)&hook_UIAccessibilityIsVoiceOverRunning, (void **)&orig_UIAccessibilityIsVoiceOverRunning);
    PTRebindSymbol("UIAccessibilityIsBoldTextEnabled", (void *)&UIAccessibilityIsBoldTextEnabled, (void *)&hook_UIAccessibilityIsBoldTextEnabled, (void **)&orig_UIAccessibilityIsBoldTextEnabled);
    PTRebindSymbol("UIAccessibilityIsReduceMotionEnabled", (void *)&UIAccessibilityIsReduceMotionEnabled, (void *)&hook_UIAccessibilityIsReduceMotionEnabled, (void **)&orig_UIAccessibilityIsReduceMotionEnabled);
    PTRebindSymbol("UIAccessibilityIsReduceTransparencyEnabled", (void *)&UIAccessibilityIsReduceTransparencyEnabled, (void *)&hook_UIAccessibilityIsReduceTransparencyEnabled, (void **)&orig_UIAccessibilityIsReduceTransparencyEnabled);
    PTRebindSymbol("UIAccessibilityDarkerSystemColorsEnabled", (void *)&UIAccessibilityDarkerSystemColorsEnabled, (void *)&hook_UIAccessibilityDarkerSystemColorsEnabled, (void **)&orig_UIAccessibilityDarkerSystemColorsEnabled);
    PTRebindSymbol("UIAccessibilityIsInvertColorsEnabled", (void *)&UIAccessibilityIsInvertColorsEnabled, (void *)&hook_UIAccessibilityIsInvertColorsEnabled, (void **)&orig_UIAccessibilityIsInvertColorsEnabled);
    PTRebindSymbol("UIAccessibilityIsMonoAudioEnabled", (void *)&UIAccessibilityIsMonoAudioEnabled, (void *)&hook_UIAccessibilityIsMonoAudioEnabled, (void **)&orig_UIAccessibilityIsMonoAudioEnabled);
    PTRebindSymbol("UIAccessibilityIsClosedCaptioningEnabled", (void *)&UIAccessibilityIsClosedCaptioningEnabled, (void *)&hook_UIAccessibilityIsClosedCaptioningEnabled, (void **)&orig_UIAccessibilityIsClosedCaptioningEnabled);
    PTRebindSymbol("UIAccessibilityIsGuidedAccessEnabled", (void *)&UIAccessibilityIsGuidedAccessEnabled, (void *)&hook_UIAccessibilityIsGuidedAccessEnabled, (void **)&orig_UIAccessibilityIsGuidedAccessEnabled);
    PTRebindSymbol("UIAccessibilityIsSwitchControlRunning", (void *)&UIAccessibilityIsSwitchControlRunning, (void *)&hook_UIAccessibilityIsSwitchControlRunning, (void **)&orig_UIAccessibilityIsSwitchControlRunning);
    PTRebindSymbol("UIAccessibilityIsShakeToUndoEnabled", (void *)&UIAccessibilityIsShakeToUndoEnabled, (void *)&hook_UIAccessibilityIsShakeToUndoEnabled, (void **)&orig_UIAccessibilityIsShakeToUndoEnabled);
    PTRebindSymbol("UIAccessibilityIsAssistiveTouchRunning", (void *)&UIAccessibilityIsAssistiveTouchRunning, (void *)&hook_UIAccessibilityIsAssistiveTouchRunning, (void **)&orig_UIAccessibilityIsAssistiveTouchRunning);
    PTRebindSymbol("UIAccessibilityShouldDifferentiateWithoutColor", (void *)&UIAccessibilityShouldDifferentiateWithoutColor, (void *)&hook_UIAccessibilityShouldDifferentiateWithoutColor, (void **)&orig_UIAccessibilityShouldDifferentiateWithoutColor);
}

#pragma clang diagnostic pop

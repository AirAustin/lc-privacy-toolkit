#import "PDScreenDiagnostics.h"
#import "PDLocalization.h"
#include <math.h>

@implementation PDScreenLayerMetric
@end

@implementation PDScreenGeometrySnapshot

- (NSDictionary<NSString *, id> *)toDictionary {
    return @{
        @"screenBounds": NSStringFromCGRect(self.screenBounds),
        @"screenNativeBounds": NSStringFromCGRect(self.screenNativeBounds),
        @"screenScale": @(self.screenScale),
        @"screenNativeScale": @(self.screenNativeScale),
        @"fixedCoordinateBounds": NSStringFromCGRect(self.fixedCoordinateBounds),
        @"maxFPS": @(self.maxFPS),
        @"hasWindowScene": @(self.hasWindowScene),
        @"sceneCoordinateBounds": NSStringFromCGRect(self.sceneCoordinateBounds),
        @"statusBarFrame": NSStringFromCGRect(self.statusBarFrame),
        @"windowBounds": NSStringFromCGRect(self.windowBounds),
        @"windowFrame": NSStringFromCGRect(self.windowFrame),
        @"windowSafeArea": NSStringFromUIEdgeInsets(self.windowSafeAreaInsets),
        @"rootViewBounds": NSStringFromCGRect(self.rootVCViewBounds),
        @"rootViewFrame": NSStringFromCGRect(self.rootVCViewFrame),
        @"contentViewBounds": NSStringFromCGRect(self.contentVCViewBounds),
        @"contentViewFrame": NSStringFromCGRect(self.contentVCViewFrame),
        @"contentSafeArea": NSStringFromUIEdgeInsets(self.contentSafeAreaInsets),
        @"safeAreaLayoutFrame": NSStringFromCGRect(self.safeAreaLayoutFrame),
        @"layoutModeSummary": self.layoutModeSummary ?: @""
    };
}

@end

static BOOL pd_size_approx_equal(CGSize a, CGSize b) {
    return (fabs(a.width - b.width) < 0.6 && fabs(a.height - b.height) < 0.6);
}

static BOOL pd_size_matches_any_orientation(CGSize a, CGSize b) {
    return pd_size_approx_equal(a, b) || pd_size_approx_equal(a, CGSizeMake(b.height, b.width));
}

static NSString *pd_fmt_size(CGSize s, NSString *unit) {
    return [NSString stringWithFormat:@"%.0f × %.0f %@", s.width, s.height, unit];
}

static NSString *pd_fmt_rect(CGRect r) {
    if (fabs(r.origin.x) < 0.1 && fabs(r.origin.y) < 0.1) {
        return [NSString stringWithFormat:@"%.0f × %.0f pt (origin 0, 0)", r.size.width, r.size.height];
    }
    return [NSString stringWithFormat:@"%.0f × %.0f pt (offset %.1f, %.1f)",
            r.size.width, r.size.height, r.origin.x, r.origin.y];
}

static NSString *pd_fmt_insets(UIEdgeInsets in) {
    return [NSString stringWithFormat:@"top %.0f · bottom %.0f · L %.0f · R %.0f pt",
            in.top, in.bottom, in.left, in.right];
}

static NSString *pd_orientation_name(UIInterfaceOrientation o) {
    switch (o) {
        case UIInterfaceOrientationPortrait:           return @"Portrait";
        case UIInterfaceOrientationPortraitUpsideDown: return @"PortraitUpsideDown";
        case UIInterfaceOrientationLandscapeLeft:      return @"LandscapeLeft";
        case UIInterfaceOrientationLandscapeRight:     return @"LandscapeRight";
        default:                                       return @"Unknown";
    }
}

static UIWindow * _Nullable pd_find_primary_app_window(UIWindowScene * _Nullable *sceneOut) {
    UIWindowScene *bestScene = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *ws = (UIWindowScene *)scene;
            if (ws.activationState == UISceneActivationStateForegroundActive ||
                ws.activationState == UISceneActivationStateForegroundInactive) {
                bestScene = ws;
                break;
            }
            if (!bestScene) bestScene = ws;
        }
    }
    if (sceneOut) *sceneOut = bestScene;

    NSArray<UIWindow *> *candidates = bestScene ? bestScene.windows : [UIApplication sharedApplication].windows;
    UIWindow *fallbackNormal = nil;
    for (UIWindow *win in candidates) {
        if (win.hidden) continue;
        // Pomijamy nakładkowe okna alertowe (np. pływający przycisk PT o wysokim windowLevel)
        if (win.windowLevel == UIWindowLevelNormal) {
            if (win.isKeyWindow) return win;
            if (!fallbackNormal) fallbackNormal = win;
        }
    }
    return fallbackNormal;
}

static UIViewController * _Nullable pd_top_content_vc(UIViewController * _Nullable root) {
    if ([root isKindOfClass:[UINavigationController class]]) {
        UINavigationController *nav = (UINavigationController *)root;
        return nav.topViewController ?: nav;
    }
    if ([root isKindOfClass:[UITabBarController class]]) {
        UITabBarController *tab = (UITabBarController *)root;
        return pd_top_content_vc(tab.selectedViewController) ?: tab;
    }
    return root;
}

static PDScreenLayerMetric *pd_metric(NSString *name,
                                      NSString *api,
                                      NSString *val,
                                      NSString *interp,
                                      NSString *badge,
                                      PDBadgeTone tone,
                                      NSString *symbol) {
    PDScreenLayerMetric *m = [[PDScreenLayerMetric alloc] init];
    m.layerName = name;
    m.apiExpression = api;
    m.measuredValue = val;
    m.interpretation = interp;
    m.badgeText = badge;
    m.badgeTone = tone;
    m.symbolName = symbol;
    return m;
}

@implementation PDScreenDiagnostics

+ (CGRect)activeContentViewportBounds {
    UIWindowScene *scene = nil;
    UIWindow *win = pd_find_primary_app_window(&scene);
    UIViewController *topVC = pd_top_content_vc(win.rootViewController);
    if (topVC.isViewLoaded && topVC.view.bounds.size.width > 0 && topVC.view.bounds.size.height > 0) {
        return topVC.view.bounds;
    }
    if (win && win.bounds.size.width > 0 && win.bounds.size.height > 0) {
        return win.bounds;
    }
    CGRect sb = [UIScreen mainScreen].bounds;
    return (sb.size.width > 0 && sb.size.height > 0) ? sb : CGRectMake(0, 0, 393, 852);
}

+ (PDScreenGeometrySnapshot *)captureLiveGeometryWithWebKitPayload:(nullable NSDictionary *)webKitJS {
    PDScreenGeometrySnapshot *snap = [[PDScreenGeometrySnapshot alloc] init];

    UIScreen *scr = [UIScreen mainScreen];
    snap.screenBounds = scr.bounds;
    snap.screenNativeBounds = scr.nativeBounds;
    snap.screenScale = scr.scale;
    snap.screenNativeScale = scr.nativeScale;
    snap.fixedCoordinateBounds = scr.fixedCoordinateSpace.bounds;
    snap.maxFPS = scr.maximumFramesPerSecond;

    UIWindowScene *scene = nil;
    UIWindow *win = pd_find_primary_app_window(&scene);
    if (scene) {
        snap.hasWindowScene = YES;
        snap.sceneCoordinateBounds = scene.coordinateSpace.bounds;
        snap.interfaceOrientation = scene.interfaceOrientation;
        snap.statusBarFrame = scene.statusBarManager ? scene.statusBarManager.statusBarFrame : CGRectZero;
    }

    if (win) {
        snap.hasAppWindow = YES;
        snap.windowBounds = win.bounds;
        snap.windowFrame = win.frame;
        snap.windowSafeAreaInsets = win.safeAreaInsets;

        UIViewController *rootVC = win.rootViewController;
        if (rootVC.isViewLoaded) {
            snap.rootVCViewBounds = rootVC.view.bounds;
            snap.rootVCViewFrame = rootVC.view.frame;
        }
        UIViewController *topVC = pd_top_content_vc(rootVC);
        if (topVC.isViewLoaded) {
            snap.contentVCViewBounds = topVC.view.bounds;
            snap.contentVCViewFrame = topVC.view.frame;
            snap.contentSafeAreaInsets = topVC.view.safeAreaInsets;
            snap.safeAreaLayoutFrame = topVC.view.safeAreaLayoutGuide.layoutFrame;
        }
    }

    if (webKitJS && webKitJS[@"sw"]) {
        snap.hasWebKitMetrics = YES;
        snap.webScreenSize = CGSizeMake([webKitJS[@"sw"] doubleValue], [webKitJS[@"sh"] doubleValue]);
        snap.webInnerViewportSize = CGSizeMake([webKitJS[@"iw"] doubleValue], [webKitJS[@"ih"] doubleValue]);
        snap.webDevicePixelRatio = (CGFloat)[webKitJS[@"dpr"] doubleValue];
    }

    // Analiza relacji pomiędzy warstwami ekranu, sceny, okna i widoków
    NSMutableArray<PDScreenLayerMetric *> *metrics = [NSMutableArray array];

    CGSize scrPt = snap.screenBounds.size;
    CGSize natPx = snap.screenNativeBounds.size;
    CGSize calcPx = CGSizeMake(scrPt.width * snap.screenScale, scrPt.height * snap.screenScale);
    BOOL isMiniDownsampled = (fabs(natPx.width - 1080.0) < 1.0 && fabs(natPx.height - 2340.0) < 1.0 &&
                              fabs(scrPt.width - 375.0) < 1.0 && fabs(scrPt.height - 812.0) < 1.0 &&
                              fabs(snap.screenNativeScale - 2.88) < 0.05);
    BOOL pxMatchesScale = pd_size_matches_any_orientation(natPx, calcPx) || isMiniDownsampled;

    [metrics addObject:pd_metric(
        PDL(@"Logical Screen & Pixels (UIScreen)", @"Ekran logiczny i piksele (UIScreen)"),
        @"UIScreen.bounds / nativeBounds / scale / nativeScale",
        [NSString stringWithFormat:@"%@ · %@ · scale %.2fx (native %.2fx)",
         pd_fmt_size(scrPt, @"pt"), pd_fmt_size(natPx, @"px"), snap.screenScale, snap.screenNativeScale],
        isMiniDownsampled
            ? PDL(@"Valid iPhone mini downsampling mode (1125×2436 backing buffer on 1080×2340 @ 2.88x panel).", @"Poprawny tryb downsamplingu iPhone mini (bufor 1125×2436 na panelu 1080×2340 @ 2.88x).")
            : (pxMatchesScale ? PDL(@"bounds × scale matches the native panel resolution.", @"Iloczyn bounds × scale odpowiada rozdzielczości natywnej panelu.")
                              : PDL(@"Mismatch between bounds × scale and UIScreen.nativeBounds!", @"Niezgodność iloczynu bounds × scale z UIScreen.nativeBounds!")),
        pxMatchesScale ? PDL(@"CONSISTENT", @"SPÓJNE") : PDL(@"SCALE ERROR", @"BŁĄD SKALI"),
        pxMatchesScale ? PDBadgeToneMint : PDBadgeToneCoral,
        @"iphone"
    )];

    if (snap.hasWindowScene) {
        BOOL sceneMatchesScreen = pd_size_approx_equal(snap.sceneCoordinateBounds.size, scrPt);
        [metrics addObject:pd_metric(
            PDL(@"Window Scene (UIWindowScene)", @"Scena okna (UIWindowScene)"),
            @"windowScene.coordinateSpace.bounds & statusBarFrame",
            [NSString stringWithFormat:PDL(@"%@ · orientation: %@ · statusBar: %.0f pt", @"%@ · orientacja: %@ · statusBar: %.0f pt"),
             pd_fmt_size(snap.sceneCoordinateBounds.size, @"pt"),
             pd_orientation_name(snap.interfaceOrientation),
             snap.statusBarFrame.size.height],
            sceneMatchesScreen
                ? PDL(@"UIWindowScene coordinate space matches UIScreen.bounds.", @"Przestrzeń współrzędnych UIWindowScene zgadza się z UIScreen.bounds.")
                : PDL(@"UIWindowScene uses the host physical size (differs from profile UIScreen.bounds).", @"UIWindowScene ma fizyczny rozmiar hosta (różny od UIScreen.bounds profilu)."),
            sceneMatchesScreen ? PDL(@"MATCH", @"ZGODNE") : PDL(@"SIZE DIFF", @"RÓŻNY ROZMIAR"),
            sceneMatchesScreen ? PDBadgeToneMint : PDBadgeToneAmber,
            @"macwindow"
        )];
    }

    if (snap.hasAppWindow) {
        BOOL winMatchesScreen = pd_size_approx_equal(snap.windowBounds.size, scrPt);
        BOOL winCentered = (fabs(snap.windowFrame.origin.x) >= 0.5 || fabs(snap.windowFrame.origin.y) >= 0.5);
        NSString *winBadge = winMatchesScreen ? (winCentered ? PDL(@"CENTERED", @"CENTROWANE") : PDL(@"MATCH", @"ZGODNE")) : PDL(@"HOST WINDOW", @"FIZYCZNE OKNO");
        PDBadgeTone winTone = winMatchesScreen ? PDBadgeToneMint : PDBadgeToneAmber;

        [metrics addObject:pd_metric(
            PDL(@"Main App Window (UIWindow)", @"Główne okno aplikacji (UIWindow)"),
            @"UIWindow.bounds & UIWindow.frame",
            [NSString stringWithFormat:@"bounds: %@ · frame: %@",
             pd_fmt_size(snap.windowBounds.size, @"pt"), pd_fmt_rect(snap.windowFrame)],
            winMatchesScreen
                ? (winCentered
                    ? PDL(@"Window matches profile size and is centered inside the larger physical scene.", @"Okno ma rozmiar profilu i zostało wycentrowane wewnątrz większej sceny fizycznej.")
                    : PDL(@"UIWindow.bounds matches UIScreen.bounds exactly.", @"Wymiary UIWindow.bounds pokrywają się dokładnie z UIScreen.bounds."))
                : PDL(@"UIWindow.bounds keeps the host scene size and differs from UIScreen.bounds.", @"UIWindow.bounds zachowuje rozmiar sceny hosta i różni się od UIScreen.bounds."),
            winBadge,
            winTone,
            @"rectangle.inset.filled"
        )];

        // Wymiary widoków kontrolerów (Root / Content View)
        BOOL viewMatchesScreen = pd_size_approx_equal(snap.contentVCViewBounds.size, scrPt);
        BOOL rootCentered = (fabs(snap.rootVCViewFrame.origin.x) >= 0.5 || fabs(snap.rootVCViewFrame.origin.y) >= 0.5);
        [metrics addObject:pd_metric(
            PDL(@"View Dimensions (Root & Content UIView)", @"Wymiary widoków (Root & Content UIView)"),
            @"rootVC.view.frame & topVC.view.bounds",
            [NSString stringWithFormat:@"root: %@ · content: %@",
             pd_fmt_rect(snap.rootVCViewFrame), pd_fmt_size(snap.contentVCViewBounds.size, @"pt")],
            viewMatchesScreen
                ? (rootCentered
                    ? PDL(@"Root view controller matches profile size and is centered in the window.", @"Główny widok kontrolera ma rozmiar profilu i jest wycentrowany w oknie.")
                    : PDL(@"UIView hierarchy matches UIScreen.bounds dimensions exactly.", @"Hierarchia widoków UIView ma dokładnie taki sam wymiar jak UIScreen.bounds."))
                : PDL(@"UIView dimensions differ from UIScreen.bounds (possible size leak via layout).", @"Wymiary widoku UIView różnią się od UIScreen.bounds (możliwy wyciek rozmiaru przez layout)."),
            viewMatchesScreen ? PDL(@"MATCH", @"ZGODNE") : PDL(@"DIFF", @"RÓŻNICA"),
            viewMatchesScreen ? PDBadgeToneMint : PDBadgeToneAmber,
            @"square.on.square"
        )];

        // SafeAreaInsets i rozpoznanie klasy wcięcia ekranu
        UIEdgeInsets sa = snap.windowSafeAreaInsets;
        NSString *notchClass = PDL(@"Unknown layout", @"Nieznany układ");
        if (sa.bottom < 1.0 && sa.top <= 24.0) {
            notchClass = PDL(@"Classic Home-button display (Touch ID, bottom=0)", @"Klasyczny ekran z przyciskiem Home (Touch ID, bottom=0)");
        } else if (sa.top >= 53.0 && sa.bottom > 0.0) {
            notchClass = PDL(@"Dynamic Island (Face ID, tall top inset >= 54 pt)", @"Dynamic Island (Face ID, wysoki górny margines >= 54 pt)");
        } else if (sa.top >= 43.0 && sa.bottom > 0.0) {
            notchClass = PDL(@"Face ID Notch (top inset 44–50 pt, Home indicator)", @"Notch Face ID (górny margines 44–50 pt, dolny pasek Home)");
        } else {
            notchClass = PDL(@"Custom safe area insets", @"Niestandardowe marginesy bezpiecznego obszaru");
        }

        [metrics addObject:pd_metric(
            PDL(@"Safe Areas (safeAreaInsets)", @"Bezpieczne obszary (safeAreaInsets)"),
            @"UIWindow.safeAreaInsets & safeAreaLayoutGuide",
            [NSString stringWithFormat:PDL(@"window: [%@] · safeFrame: %@", @"okno: [%@] · safeFrame: %@"),
             pd_fmt_insets(sa), pd_fmt_size(snap.safeAreaLayoutFrame.size, @"pt")],
            notchClass,
            (sa.bottom > 0 ? @"FACE ID INSETS" : @"HOME INSETS"),
            PDBadgeToneSky,
            @"viewfinder"
        )];
    }

    if (snap.hasWebKitMetrics) {
        BOOL wkMatchesScreen = pd_size_matches_any_orientation(snap.webScreenSize, scrPt) &&
                               (fabs(snap.webDevicePixelRatio - snap.screenScale) < 0.05);
        [metrics addObject:pd_metric(
            PDL(@"WebKit Screen & Viewport (WKWebView JS)", @"Widok i ekran WebKit (WKWebView JS)"),
            @"JS: screen.width×height, innerWidth×Height, DPR",
            [NSString stringWithFormat:@"screen: %@ @ %.2fx · viewport: %@",
             pd_fmt_size(snap.webScreenSize, @"px-css"),
             snap.webDevicePixelRatio,
             pd_fmt_size(snap.webInnerViewportSize, @"px-css")],
            wkMatchesScreen
                ? PDL(@"JS screen object and devicePixelRatio in WKWebView match UIScreen.", @"Obiekt JS screen oraz devicePixelRatio w WKWebView zgadzają się z UIScreen.")
                : PDL(@"Mismatch between UIScreen and screen/devicePixelRatio in WKWebView!", @"Rozbieżność pomiędzy UIScreen a wartościami screen/devicePixelRatio w WKWebView!"),
            wkMatchesScreen ? PDL(@"CONSISTENT", @"SPÓJNE") : PDL(@"MISMATCH", @"ROZBIEŻNOŚĆ"),
            wkMatchesScreen ? PDBadgeToneMint : PDBadgeToneCoral,
            @"globe"
        )];
    }

    // Podsumowanie trybu układu
    if (!snap.hasAppWindow) {
        snap.layoutModeSummary = PDL(@"No active UIWindow during capture", @"Brak aktywnego okna UIWindow w trakcie pomiaru");
    } else if (pd_size_approx_equal(snap.screenBounds.size, snap.sceneCoordinateBounds.size) &&
               pd_size_approx_equal(snap.screenBounds.size, snap.windowBounds.size)) {
        snap.layoutModeSummary = PDL(@"Full match across all layers (UIScreen = UIWindowScene = UIWindow = UIView)", @"Pełna zgodność wszystkich warstw (UIScreen = UIWindowScene = UIWindow = UIView)");
    } else if (pd_size_approx_equal(snap.screenBounds.size, snap.contentVCViewBounds.size)) {
        snap.layoutModeSummary = PDL(@"Centered profile view inside larger physical host scene", @"Tryb wycentrowanego widoku profilu wewnątrz większej sceny fizycznej hosta");
    } else {
        snap.layoutModeSummary = PDL(@"Dimension mismatch: UIScreen.bounds differs from actual UIWindow / UIView size", @"Rozbieżność wymiarów: UIScreen.bounds różni się od rzeczywistego rozmiaru UIWindow / UIView");
    }

    snap.layerMetrics = [metrics copy];
    return snap;
}

+ (void)appendProbesFromGeometry:(PDScreenGeometrySnapshot *)geo
                       toEntries:(NSMutableArray<PDProbeEntry *> *)out {
    NSString *cat = PDL(@"3. Screen, Accessibility & Appearance", @"3. Ekran, Dostępność i Wygląd");
    NSMutableArray<PDProbeEntry *> *geoEntries = [NSMutableArray arrayWithCapacity:5];

    [geoEntries addObject:[PDProbeEntry entryWithId:@"screen.diag.fixed_coord"
                                           category:cat
                                      parameterName:PDL(@"UIScreen Fixed Coordinate Space", @"Przestrzeń stała UIScreen")
                                        apiCallName:@"UIScreen.fixedCoordinateSpace.bounds"
                                           rawValue:pd_fmt_size(geo.fixedCoordinateBounds.size, @"pt")]];

    if (geo.hasWindowScene) {
        [geoEntries addObject:[PDProbeEntry entryWithId:@"screen.diag.window_scene"
                                               category:cat
                                          parameterName:PDL(@"UIWindowScene Geometry", @"Geometria UIWindowScene")
                                            apiCallName:@"UIWindowScene.coordinateSpace.bounds & statusBar"
                                               rawValue:[NSString stringWithFormat:@"%@ | orient=%@ | statusBar=%.0fx%.0f",
                                                         pd_fmt_size(geo.sceneCoordinateBounds.size, @"pt"),
                                                         pd_orientation_name(geo.interfaceOrientation),
                                                         geo.statusBarFrame.size.width,
                                                         geo.statusBarFrame.size.height]]];
    }

    if (geo.hasAppWindow) {
        [geoEntries addObject:[PDProbeEntry entryWithId:@"screen.diag.uiwindow_frame_bounds"
                                               category:cat
                                          parameterName:PDL(@"UIWindow Geometry", @"Geometria UIWindow")
                                            apiCallName:@"UIWindow.bounds & UIWindow.frame"
                                               rawValue:[NSString stringWithFormat:@"bounds=%@ | frame=%@",
                                                         pd_fmt_size(geo.windowBounds.size, @"pt"),
                                                         pd_fmt_rect(geo.windowFrame)]]];

        [geoEntries addObject:[PDProbeEntry entryWithId:@"screen.diag.safe_area_insets"
                                               category:cat
                                          parameterName:PDL(@"Safe Area (safeAreaInsets)", @"Bezpieczny obszar (safeAreaInsets)")
                                            apiCallName:@"UIWindow.safeAreaInsets & safeAreaLayoutGuide"
                                               rawValue:[NSString stringWithFormat:@"%@ | safeFrame=%@",
                                                         pd_fmt_insets(geo.windowSafeAreaInsets),
                                                         pd_fmt_size(geo.safeAreaLayoutFrame.size, @"pt")]]];

        [geoEntries addObject:[PDProbeEntry entryWithId:@"screen.diag.uiview_dimensions"
                                               category:cat
                                          parameterName:PDL(@"UIView Dimensions", @"Wymiary widoków UIView")
                                            apiCallName:@"rootVC.view.frame & contentVC.view.bounds"
                                               rawValue:[NSString stringWithFormat:@"root=%@ | content=%@",
                                                         pd_fmt_rect(geo.rootVCViewFrame),
                                                         pd_fmt_size(geo.contentVCViewBounds.size, @"pt")]]];
    }

    NSUInteger insertIdx = NSNotFound;
    for (NSUInteger i = 0; i < out.count; i++) {
        if ([out[i].category isEqualToString:cat]) {
            insertIdx = i + 1;
        }
    }
    if (insertIdx != NSNotFound && insertIdx <= out.count) {
        NSIndexSet *idxSet = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(insertIdx, geoEntries.count)];
        [out insertObjects:geoEntries atIndexes:idxSet];
    } else {
        [out addObjectsFromArray:geoEntries];
    }
}

@end

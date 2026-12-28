#import "PTUIWindow.h"
#import "PTAppearance.h"
#import "PTConfig.h"
#import "PTHookEngine.h"
#import "PTHooks.h"
#import "PTSettingsViewController.h"

@interface PTPassthroughWindow : UIWindow
@property (nonatomic, weak) UIView *interactiveBadge;
@end

@implementation PTPassthroughWindow

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    UIViewController *root = self.rootViewController;
    if (root.presentedViewController != nil) {
        return [super pointInside:point withEvent:event];
    }
    if (self.interactiveBadge && !self.interactiveBadge.hidden && self.interactiveBadge.alpha > 0.05) {
        CGPoint badgePoint = [self convertPoint:point toView:self.interactiveBadge];
        if (CGRectContainsPoint(CGRectInset(self.interactiveBadge.bounds, -10.0, -10.0), badgePoint)) {
            return YES;
        }
    }
    return NO;
}

@end

// Hook na motionEnded:withEvent: dla gestu potrząśnięcia (Shake to Open)
static IMP orig_UIWindow_motionEnded = NULL;
static void hook_UIWindow_motionEnded(UIWindow *self, SEL _cmd, UIEventSubtype motion, UIEvent *event) {
    if (orig_UIWindow_motionEnded) {
        ((void (*)(UIWindow *, SEL, UIEventSubtype, UIEvent *))orig_UIWindow_motionEnded)(self, _cmd, motion, event);
    }
    if (motion == UIEventSubtypeMotionShake && [PTConfig sharedConfig].enableShakeTrigger) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[PTUIController sharedController] presentSettingsUI];
        });
    }
}

@interface PTUIController ()
@property (nonatomic, strong, nullable) PTPassthroughWindow *overlayWindow;
@property (nonatomic, strong, nullable) UIButton *floatingButton;
@property (nonatomic, assign) BOOL isPresentingModal;
@end

@implementation PTUIController

+ (instancetype)sharedController {
    static PTUIController *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[PTUIController alloc] init];
    });
    return shared;
}

- (void)setupAfterApplicationLaunch {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        PTHookInstanceMethod([UIWindow class], @selector(motionEnded:withEvent:), (IMP)hook_UIWindow_motionEnded, &orig_UIWindow_motionEnded);

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(handleSceneOrWindowActivation:)
                                                     name:UISceneDidActivateNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(handleSceneOrWindowActivation:)
                                                     name:UIWindowDidBecomeKeyNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(configChanged:)
                                                     name:PTConfigDidChangeNotification
                                                   object:nil];

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self ensureOverlayWindowAttached];
        });
    });
}

- (nullable UIWindowScene *)activeWindowScene {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]] &&
            (scene.activationState == UISceneActivationStateForegroundActive ||
             scene.activationState == UISceneActivationStateForegroundInactive)) {
            return (UIWindowScene *)scene;
        }
    }
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            return (UIWindowScene *)scene;
        }
    }
    return nil;
}

- (void)configChanged:(NSNotification *)note {
    [self refreshFloatingButtonVisibility];
}

- (void)handleSceneOrWindowActivation:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self ensureOverlayWindowAttached];
    });
}

- (void)attachThreeFingerGestureToAppWindows {
    UIWindowScene *scene = [self activeWindowScene];
    NSArray<UIWindow *> *windows = scene ? scene.windows : [UIApplication sharedApplication].windows;
    for (UIWindow *win in windows) {
        if (win == self.overlayWindow) continue;
        BOOL hasGesture = NO;
        for (UIGestureRecognizer *gr in win.gestureRecognizers) {
            if ([gr.name isEqualToString:@"PTThreeFingerDoubleTap"]) {
                hasGesture = YES;
                break;
            }
        }
        if (!hasGesture) {
            UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleThreeFingerTap:)];
            tap.numberOfTouchesRequired = 3;
            tap.numberOfTapsRequired = 2;
            tap.cancelsTouchesInView = NO;
            tap.name = @"PTThreeFingerDoubleTap";
            [win addGestureRecognizer:tap];
        }
    }
}

- (void)handleThreeFingerTap:(UITapGestureRecognizer *)gr {
    if (gr.state == UIGestureRecognizerStateRecognized && [PTConfig sharedConfig].enableThreeFingerTapTrigger) {
        [self presentSettingsUI];
    }
}

- (void)ensureOverlayWindowAttached {
    UIWindowScene *scene = [self activeWindowScene];
    CGRect realBounds = PTGetRealMainScreenBounds();
    if (realBounds.size.width <= 0 || realBounds.size.height <= 0) {
        realBounds = CGRectMake(0, 0, 393, 852);
    }

    if (!self.overlayWindow) {
        if (scene) {
            self.overlayWindow = [[PTPassthroughWindow alloc] initWithWindowScene:scene];
        } else {
            self.overlayWindow = [[PTPassthroughWindow alloc] initWithFrame:realBounds];
        }
        self.overlayWindow.frame = realBounds;
        self.overlayWindow.windowLevel = UIWindowLevelAlert + 80.0;
        self.overlayWindow.backgroundColor = [UIColor clearColor];

        UIViewController *rootVC = [[UIViewController alloc] init];
        rootVC.view.backgroundColor = [UIColor clearColor];
        self.overlayWindow.rootViewController = rootVC;

        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = CGRectMake(realBounds.size.width - 66.0, realBounds.size.height * 0.24, 54.0, 38.0);
        btn.layer.cornerRadius = 15;
        btn.layer.cornerCurve = kCACornerCurveContinuous;
        btn.layer.borderWidth = 1;
        btn.layer.shadowColor = [UIColor blackColor].CGColor;
        btn.layer.shadowOpacity = 0.28;
        btn.layer.shadowRadius = 6.0;
        btn.layer.shadowOffset = CGSizeMake(0, 3);
        UIButtonConfiguration *badge = [UIButtonConfiguration plainButtonConfiguration];
        badge.contentInsets = NSDirectionalEdgeInsetsZero;
        badge.image = [UIImage systemImageNamed:@"shield.lefthalf.filled"
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightBold]];
        badge.imagePadding = 3;
        badge.attributedTitle = [[NSAttributedString alloc] initWithString:@"PT" attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:14 weight:UIFontWeightHeavy]
        }];
        btn.configuration = badge;
        btn.accessibilityLabel = @"Privacy Toolkit";
        [btn addTarget:self action:@selector(floatingButtonTapped) forControlEvents:UIControlEventTouchUpInside];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleButtonPan:)];
        [btn addGestureRecognizer:pan];

        [rootVC.view addSubview:btn];
        self.floatingButton = btn;
        self.overlayWindow.interactiveBadge = btn;
        self.overlayWindow.hidden = NO;
    } else if (scene && self.overlayWindow.windowScene != scene) {
        self.overlayWindow.windowScene = scene;
    }

    [self refreshFloatingButtonVisibility];
    [self attachThreeFingerGestureToAppWindows];
}

- (void)refreshFloatingButtonVisibility {
    PTConfig *cfg = [PTConfig sharedConfig];
    self.floatingButton.hidden = !cfg.showFloatingButton;
    PTStyleBadge(self.floatingButton, cfg.tweakEnabled);
}

- (void)handleButtonPan:(UIPanGestureRecognizer *)pan {
    UIView *superview = self.floatingButton.superview;
    if (!superview) return;
    CGPoint loc = [pan locationInView:superview];
    CGRect bounds = superview.bounds;
    CGFloat halfW = self.floatingButton.bounds.size.width / 2.0;
    CGFloat halfH = self.floatingButton.bounds.size.height / 2.0;

    CGFloat clampedX = MAX(halfW + 6.0, MIN(bounds.size.width - halfW - 6.0, loc.x));
    CGFloat clampedY = MAX(halfH + 48.0, MIN(bounds.size.height - halfH - 34.0, loc.y));
    self.floatingButton.center = CGPointMake(clampedX, clampedY);

    if (pan.state == UIGestureRecognizerStateEnded) {
        CGFloat snapX = (clampedX < bounds.size.width / 2.0) ? (halfW + 8.0) : (bounds.size.width - halfW - 8.0);
        [UIView animateWithDuration:0.22 animations:^{
            self.floatingButton.center = CGPointMake(snapX, clampedY);
        }];
    }
}

- (void)floatingButtonTapped {
    [self presentSettingsUI];
}

- (void)presentSettingsUI {
    [self ensureOverlayWindowAttached];
    UIViewController *root = self.overlayWindow.rootViewController;
    if (!root || root.presentedViewController != nil) {
        return;
    }

    PTSettingsViewController *settingsVC = [[PTSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    settingsVC.previousKeyWindow = self.overlayWindow.windowScene.keyWindow;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:settingsVC];
    PTStyleNavigation(nav);
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [root presentViewController:nav animated:YES completion:nil];
}

@end

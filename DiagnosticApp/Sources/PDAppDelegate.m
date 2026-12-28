#import "PDAppDelegate.h"
#import "PDAppearance.h"
#import "PDDashboardViewController.h"

@implementation PDAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    (void)application;
    (void)launchOptions;

    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].fixedCoordinateSpace.bounds];
    self.window.backgroundColor = PDCanvas();
    PDDashboardViewController *dashboard = [[PDDashboardViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:dashboard];
    PDStyleNavigation(nav);
    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];
    return YES;
}

@end

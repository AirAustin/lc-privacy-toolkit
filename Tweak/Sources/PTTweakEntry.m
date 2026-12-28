#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#import "PTConfig.h"
#import "PTHookEngine.h"
#import "PTHooks.h"
#import "PTIsolationManager.h"
#import "PTUIWindow.h"

#include <stdlib.h>

__attribute__((constructor))
static void PTTweakEntryConstructor(void) {
    @autoreleasepool {
        // Zabezpieczenie: nie aktywuj hooków w samym menedżerze hosta LiveContainer przed wyborem aplikacji-gościa
        const char *lcHome = getenv("LC_HOME_PATH");
        NSString *mainBundleID = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
        if (!lcHome && ([mainBundleID hasPrefix:@"com.kdt.livecontainer"] || [mainBundleID containsString:@"LiveContainer"])) {
            NSLog(@"[PrivacyToolkit] Wykryto proces menedżera hosta LiveContainer bez aktywnego gościa - pomijanie.");
            return;
        }

        // 1. Wczytaj profil z katalogu danych gościa przed inicjalizacją SDK.
        NSString *containerRoot = [PTConfig containerRootPath];
        PTConfig *cfg = [PTConfig sharedConfig];
        NSLog(@"[PrivacyToolkit] Inicjalizacja w kontenerze: %@ (aktywny=%d, JIT=%d)",
              containerRoot, cfg.tweakEnabled, PTIsJITEnabled());

        // 2. Instalacja wielowektorowych hooków parametrów (ObjC + rejestracja symboli C)
        PTInstallDeviceAndOSHooks();
        PTInstallScreenAndUIHooks();
        PTInstallLocaleAndTimeHooks();
        PTInstallIdentifiersAndTelephonyHooks();
        PTInstallNetworkAndStealthHooks();

        // 3. Instalacja modułów izolacji danych pomiędzy aplikacjami / kontenerami
        PTInstallStorageIsolationHooks();
        PTInstallNetworkAndWebIsolationHooks();
        PTInstallSDKAndPasteboardIsolationHooks();

        // 4. Aktywacja silnika ARM64 Mach-O GOT / Chained-Fixups / Lazy-Pointers Rebinder
        PTInitializeCHookEngine();

        for (NSString *event in @[UIApplicationDidFinishLaunchingNotification, UIApplicationWillEnterForegroundNotification,
                                  UIApplicationDidBecomeActiveNotification, UISceneWillEnterForegroundNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:event object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *note) { [PTConfig refreshContainerIfNeeded]; }];
        }
        // 5. Inicjalizacja natywnego interfejsu użytkownika tweaka po starcie UIApplication
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            (void)note;
            [[PTUIController sharedController] setupAfterApplicationLaunch];
        }];

        // Fallback jeśli TweakLoader załadował dylib już po wysłaniu UIApplicationDidFinishLaunchingNotification
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([UIApplication sharedApplication] != nil) {
                [[PTUIController sharedController] setupAfterApplicationLaunch];
            }
        });
    }
}

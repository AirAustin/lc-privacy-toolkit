#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

void PTInstallDeviceAndOSHooks(void);
void PTInstallScreenAndUIHooks(void);
void PTInstallLocaleAndTimeHooks(void);
void PTInstallIdentifiersAndTelephonyHooks(void);
void PTInstallNetworkAndStealthHooks(void);

/// Zwraca rzeczywiste, niezmodyfikowane wymiary ekranu dla wewnętrznego okna UI tweaka
CGRect PTGetRealMainScreenBounds(void);

/// Sprawdza, czy ścieżka wskazuje na embedded.mobileprovision przy aktywnym Stealth Mode
BOOL PTShouldHideMobileProvisionPath(const char * _Nullable path);
BOOL PTShouldHideMobileProvisionNSString(NSString * _Nullable path);

NS_ASSUME_NONNULL_END

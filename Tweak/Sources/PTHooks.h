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

NS_ASSUME_NONNULL_END

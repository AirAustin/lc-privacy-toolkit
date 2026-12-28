#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface PTUIController : NSObject

+ (instancetype)sharedController;

/// Inicjalizuje pływający przycisk oraz nasłuchiwanie gestów po uruchomieniu UIApplication
- (void)setupAfterApplicationLaunch;

/// Otwiera natywny ekran ustawień Privacy Toolkit
- (void)presentSettingsUI;

/// Odświeża widoczność pływającego przycisku po zmianie konfiguracji
- (void)refreshFloatingButtonVisibility;

@end

NS_ASSUME_NONNULL_END

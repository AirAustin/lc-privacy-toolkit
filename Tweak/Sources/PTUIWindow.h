#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface PTUIController : NSObject

+ (instancetype)sharedController;

/// Inicjalizuje nasłuchiwanie gestów oraz opcjonalny pływający przycisk po uruchomieniu UIApplication
- (void)setupAfterApplicationLaunch;

/// Otwiera natywny ekran ustawień Privacy Toolkit (tworzy okno nakładki leniwie, jeśli było odłączone)
- (void)presentSettingsUI;

/// Odświeża widoczność pływającego przycisku i odłącza okno nakładki, gdy nie jest używane
- (void)refreshFloatingButtonVisibility;

/// Odłącza okno nakładki z UIWindowScene, jeśli przycisk pływający jest ukryty i panel ustawień jest zamknięty
- (void)detachOverlayWindowIfUnused;

/// Wywoływane po zamknięciu panelu ustawień w celu przywrócenia fokusu i odłączenia okna nakładki
- (void)handleSettingsDidDismissWithPreviousKeyWindow:(nullable UIWindow *)previousKeyWindow;

@end

NS_ASSUME_NONNULL_END

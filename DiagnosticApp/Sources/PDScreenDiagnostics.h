#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "PDAppearance.h"
#import "PDSnapshotModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface PDScreenLayerMetric : NSObject
@property (nonatomic, copy) NSString *layerName;       // np. "UIScreen.bounds", "UIWindow.frame", "safeAreaInsets"
@property (nonatomic, copy) NSString *apiExpression;   // np. "UIScreen.mainScreen.bounds"
@property (nonatomic, copy) NSString *measuredValue;   // np. "393 × 852 pt (@3.00x)"
@property (nonatomic, copy) NSString *interpretation;  // Czytelny komentarz dla użytkownika
@property (nonatomic, copy) NSString *badgeText;       // np. "SPÓJNE", "CENTROWANE", "RÓŻNICA"
@property (nonatomic, assign) PDBadgeTone badgeTone;
@property (nonatomic, copy) NSString *symbolName;
@end

@interface PDScreenGeometrySnapshot : NSObject
@property (nonatomic, assign) CGRect screenBounds;
@property (nonatomic, assign) CGRect screenNativeBounds;
@property (nonatomic, assign) CGFloat screenScale;
@property (nonatomic, assign) CGFloat screenNativeScale;
@property (nonatomic, assign) CGRect fixedCoordinateBounds;
@property (nonatomic, assign) NSInteger maxFPS;

@property (nonatomic, assign) BOOL hasWindowScene;
@property (nonatomic, assign) CGRect sceneCoordinateBounds;
@property (nonatomic, assign) UIInterfaceOrientation interfaceOrientation;
@property (nonatomic, assign) CGRect statusBarFrame;

@property (nonatomic, assign) BOOL hasAppWindow;
@property (nonatomic, assign) CGRect windowBounds;
@property (nonatomic, assign) CGRect windowFrame;
@property (nonatomic, assign) UIEdgeInsets windowSafeAreaInsets;

@property (nonatomic, assign) CGRect rootVCViewBounds;
@property (nonatomic, assign) CGRect rootVCViewFrame;
@property (nonatomic, assign) CGRect contentVCViewBounds;
@property (nonatomic, assign) CGRect contentVCViewFrame;
@property (nonatomic, assign) UIEdgeInsets contentSafeAreaInsets;
@property (nonatomic, assign) CGRect safeAreaLayoutFrame;

// Odczyty z WKWebView (uzupełniane po zakończeniu sondy JS)
@property (nonatomic, assign) BOOL hasWebKitMetrics;
@property (nonatomic, assign) CGSize webScreenSize;
@property (nonatomic, assign) CGSize webInnerViewportSize;
@property (nonatomic, assign) CGFloat webDevicePixelRatio;

@property (nonatomic, copy) NSString *layoutModeSummary;
@property (nonatomic, strong) NSArray<PDScreenLayerMetric *> *layerMetrics;

- (NSDictionary<NSString *, id> *)toDictionary;
@end

@interface PDScreenDiagnostics : NSObject

/// Odczytuje na żywo geometrię UIScreen, UIWindowScene, UIWindow, safeAreaInsets i hierarchii UIView
/// bez modyfikowania jakichkolwiek właściwości widoków.
+ (PDScreenGeometrySnapshot *)captureLiveGeometryWithWebKitPayload:(nullable NSDictionary *)webKitJS;

/// Zwraca aktualny rozmiar obszaru roboczego widoku aplikacji dla sondy WKWebView
+ (CGRect)activeContentViewportBounds;

/// Dodaje szczegółowe sondy geometrii ekranu do listy PDProbeEntry (do sekcji Odczytów oraz Przed/Po)
+ (void)appendProbesFromGeometry:(PDScreenGeometrySnapshot *)geo
                       toEntries:(NSMutableArray<PDProbeEntry *> *)outEntries;

@end

NS_ASSUME_NONNULL_END

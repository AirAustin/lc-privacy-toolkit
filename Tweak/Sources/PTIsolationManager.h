#import <Foundation/Foundation.h>
#import <WebKit/WebKit.h>

NS_ASSUME_NONNULL_BEGIN

void PTInstallStorageIsolationHooks(void);
void PTInstallNetworkAndWebIsolationHooks(void);
@class PTConfig;
NSString *PTWebAuthStartStatus(PTConfig *config);
void PTInstallSDKAndPasteboardIsolationHooks(void);

/// Narzędzia zarządzania izolacją wywoływane z natywnego UI tweaka
@interface PTIsolationManager : NSObject

/// Czyści ciasteczka HTTP (PTIsolatedHTTPCookieStorage) oraz pamięć podręczną HTTP (NSURLCache) kontenera
+ (void)clearIsolatedHTTPCookiesAndCache;

/// Czyści wszystkie dane WebKit (Cookies WebKit, LocalStorage, IndexedDB, Cache WebKit) aktywnego kontenera
+ (void)clearIsolatedWebKitDataWithCompletion:(void (^ _Nullable)(void))completion;

/// Rotuje przestrzeń nazw Keychain oraz czyści lokalne pliki i klucze znanych SDK analitycznych (Firebase, AppsFlyer, Adjust, Meta...)
+ (BOOL)rotateAndPurgeAnalyticsSDKState;

/// Czyści zawartość katalogu Library/Caches oraz tmp wewnątrz aktywnego kontenera
+ (NSUInteger)purgeContainerAppCachesAndTemp;

/// Zwraca podsumowanie aktualnego stanu ścieżek i identyfikatorów izolacji dla UI
+ (NSDictionary<NSString *, NSString *> *)currentIsolationStatusSummary;

@end

NS_ASSUME_NONNULL_END

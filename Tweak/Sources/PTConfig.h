#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString * const PTConfigDidChangeNotification;

/// Tryb izolacji schowka systemowego (UIPasteboard)
typedef NS_ENUM(NSInteger, PTPasteboardMode) {
    PTPasteboardModeSystemDefault = 0,
    PTPasteboardModeContainerIsolated = 1,
    PTPasteboardModeBlocked = 2
};

/// Tryb izolacji WebKit (WKWebsiteDataStore)
typedef NS_ENUM(NSInteger, PTWebKitIsolationMode) {
    PTWebKitIsolationModeOff = 0,
    PTWebKitIsolationModePersistentPerContainer = 1, // iOS 17+ dataStoreForIdentifier:, fallback ephemeral <17
    PTWebKitIsolationModeEphemeralMemoryOnly = 2     // nonPersistentDataStore (RAM only)
};

/// Język interfejsu ustawień tweaka (domyślnie angielski)
typedef NS_ENUM(NSInteger, PTUILanguage) {
    PTUILanguageEnglish = 0,
    PTUILanguagePolish = 1
};

@interface PTConfig : NSObject

+ (instancetype)sharedConfig;

// Konfiguracja pozostaje związana z katalogiem, z którego została wczytana.
@property (nonatomic, copy, readonly) NSString *guestRoot;
@property (nonatomic, copy, readonly) NSString *guestID;
+ (void)refreshContainerIfNeeded;
- (BOOL)isCurrentContainer;
- (BOOL)ownsPath:(NSString *)path;

/// Katalog gościa LiveContainer (HOME), nigdy katalog menedżera LC_HOME_PATH.
+ (NSString *)containerRootPath;

/// Stabilny identyfikator aktywnego kontenera (np. UUID folderu Data/Application/<UUID>)
+ (NSString *)containerIdentifier;

/// Ścieżka do pliku konfiguracyjnego JSON wewnątrz kontenera
+ (NSString *)configFilePath;

/// Czy aplikacja działa wewnątrz LiveContainer
+ (BOOL)isRunningInLiveContainer;

// ============================================================================
// GŁÓWNY PRZEŁĄCZNIK TWEAKA I UI
// ============================================================================
@property (nonatomic, assign) BOOL tweakEnabled;
@property (nonatomic, assign) BOOL showFloatingButton;
@property (nonatomic, assign) BOOL enableShakeTrigger;
@property (nonatomic, assign) BOOL enableThreeFingerTapTrigger;
@property (nonatomic, assign) PTUILanguage uiLanguage;

// ============================================================================
// 1-8. URZĄDZENIE, SYSTEM, PAMIĘĆ, CPU
// ============================================================================
// 1. Model telefonu
@property (nonatomic, assign) BOOL spoofDeviceModel;
@property (nonatomic, copy) NSString *deviceMachine;       // np. "iPhone17,1" (hw.machine, uname.machine)
@property (nonatomic, copy) NSString *deviceBoardModel;    // np. "D93AP" (hw.model)
@property (nonatomic, copy) NSString *deviceModelFamily;   // np. "iPhone" (UIDevice.model)
@property (nonatomic, copy) NSString *metalGPUName;        // np. "Apple A18 Pro GPU" (Bonus: spójność z modelem)

// 2. Wersja iOS
@property (nonatomic, assign) BOOL spoofIOSVersion;
@property (nonatomic, copy) NSString *iosVersion;          // np. "18.2"
@property (nonatomic, copy) NSString *darwinKernelRelease; // np. "24.2.0" (uname.release / kern.osrelease)

// 3. Numer kompilacji iOS
@property (nonatomic, assign) BOOL spoofBuildNumber;
@property (nonatomic, copy) NSString *iosBuildNumber;      // np. "22C152" (kern.osversion)

// 4. Nazwa urządzenia
@property (nonatomic, assign) BOOL spoofDeviceName;
@property (nonatomic, copy) NSString *deviceName;          // np. "iPhone"

// 5. Pojemność pamięci masowej (w bajtach)
@property (nonatomic, assign) BOOL spoofDiskTotal;
@property (nonatomic, assign) uint64_t diskTotalBytes;     // np. 256000000000ULL (256 GB)

// 6. Dostępne miejsce na dysku (w bajtach)
@property (nonatomic, assign) BOOL spoofDiskFree;
@property (nonatomic, assign) uint64_t diskFreeBytes;      // np. 118450233344ULL

// 7. Pamięć RAM (w bajtach)
@property (nonatomic, assign) BOOL spoofRAM;
@property (nonatomic, assign) uint64_t ramBytes;           // np. 8589934592ULL (8 GB)

// 8. Liczba rdzeni CPU
@property (nonatomic, assign) BOOL spoofCPUCores;
@property (nonatomic, assign) NSInteger cpuCores;          // np. 6

// ============================================================================
// 9-14. SENSORY, CZAS PRACY, PLIKI, TERMIKA, BATERIA
// ============================================================================
// 9. Dostępność sensorów
@property (nonatomic, assign) BOOL spoofSensors;
@property (nonatomic, assign) BOOL sensorAccelerometerAvailable;
@property (nonatomic, assign) BOOL sensorGyroAvailable;
@property (nonatomic, assign) BOOL sensorMagnetometerAvailable;
@property (nonatomic, assign) BOOL sensorDeviceMotionAvailable;
@property (nonatomic, assign) BOOL sensorBarometerAvailable;
@property (nonatomic, assign) BOOL sensorPedometerAvailable;
@property (nonatomic, assign) BOOL sensorHeadingAvailable;
@property (nonatomic, assign) BOOL sensorNFCAvailable;
@property (nonatomic, assign) NSInteger sensorBiometryType; // 0=None, 1=TouchID, 2=FaceID
@property (nonatomic, assign) BOOL blockMotionSensorDataUpdates;

// 10. Uptime (sekundy od uruchomienia)
@property (nonatomic, assign) BOOL spoofUptime;
@property (nonatomic, assign) double customUptimeBaseSeconds; // Bazowy uptime w momencie startu aplikacji
@property (nonatomic, assign) BOOL hookClockGettimeUptime;    // Zaawansowane: clock_gettime(CLOCK_UPTIME_RAW)

// 11. Znaczniki czasowe plików (Unix Epoch)
@property (nonatomic, assign) BOOL spoofFileTimestamps;
@property (nonatomic, assign) int64_t fileTimestampEpoch;     // np. 1735689600 (2025-01-01 00:00:00 UTC)
@property (nonatomic, assign) BOOL spoofSystemPathsTimestampsOnly; // Tylko ścieżki poza kontenerem lub wszystkie

// 12. Stan termiczny (0=Nominal, 1=Fair, 2=Serious, 3=Critical)
@property (nonatomic, assign) BOOL spoofThermalState;
@property (nonatomic, assign) NSInteger thermalState;

// 13. Poziom baterii (0.00 - 1.00 lub -1.0 dla Unknown)
@property (nonatomic, assign) BOOL spoofBatteryLevel;
@property (nonatomic, assign) float batteryLevel;

// 14. Stan ładowania (0=Unknown, 1=Unplugged, 2=Charging, 3=Full)
@property (nonatomic, assign) BOOL spoofBatteryState;
@property (nonatomic, assign) NSInteger batteryState;

// ============================================================================
// 15-16 & 26-27. EKRAN, ODŚWIEŻANIE, DOSTĘPNOŚĆ, DARK MODE
// ============================================================================
// 15. Rozdzielczość ekranu
@property (nonatomic, assign) BOOL spoofScreenResolution;
@property (nonatomic, assign) double screenNativeWidthPx;   // np. 1206
@property (nonatomic, assign) double screenNativeHeightPx;  // np. 2622
@property (nonatomic, assign) double screenScale;           // np. 3.0
@property (nonatomic, assign) BOOL spoofLogicalScreenBounds;// Czy nadpisywać też logiczne UIScreen.bounds

// 16. Częstotliwość odświeżania
@property (nonatomic, assign) BOOL spoofRefreshRate;
@property (nonatomic, assign) NSInteger maximumFramesPerSecond; // np. 60 lub 120

// 26. Ustawienia dostępności
@property (nonatomic, assign) BOOL spoofAccessibility;
@property (nonatomic, assign) BOOL accVoiceOverRunning;
@property (nonatomic, assign) BOOL accBoldTextEnabled;
@property (nonatomic, assign) BOOL accReduceMotionEnabled;
@property (nonatomic, assign) BOOL accReduceTransparencyEnabled;
@property (nonatomic, assign) BOOL accDarkerSystemColorsEnabled;
@property (nonatomic, assign) BOOL accInvertColorsEnabled;
@property (nonatomic, assign) BOOL accMonoAudioEnabled;
@property (nonatomic, assign) BOOL accClosedCaptioningEnabled;
@property (nonatomic, assign) BOOL accGuidedAccessEnabled;
@property (nonatomic, assign) BOOL accSwitchControlRunning;
@property (nonatomic, assign) BOOL accShakeToUndoEnabled;
@property (nonatomic, assign) BOOL accAssistiveTouchRunning;
@property (nonatomic, assign) BOOL accDifferentiateWithoutColor;
@property (nonatomic, copy) NSString *accContentSizeCategory; // np. "UICTContentSizeCategoryL"

// 27. Dark Mode (0=Unspecified, 1=Light, 2=Dark)
@property (nonatomic, assign) BOOL spoofDarkMode;
@property (nonatomic, assign) NSInteger userInterfaceStyle;

// ============================================================================
// 17-25. JĘZYK, REGION, LOCALE, STREFA CZASOWA, KALENDARZ, JEDNOSTKI, KLAWIATURY
// ============================================================================
// 17. Lista preferowanych języków
@property (nonatomic, assign) BOOL spoofPreferredLanguages;
@property (nonatomic, copy) NSArray<NSString *> *preferredLanguages; // np. @[@"pl-PL", @"en-US"]

// 18. Region
@property (nonatomic, assign) BOOL spoofRegion;
@property (nonatomic, copy) NSString *regionCode;          // np. "PL"

// 19. Locale
@property (nonatomic, assign) BOOL spoofLocale;
@property (nonatomic, copy) NSString *localeIdentifier;    // np. "pl_PL"

// 20. Strefa czasowa
@property (nonatomic, assign) BOOL spoofTimeZone;
@property (nonatomic, copy) NSString *timeZoneIdentifier;  // np. "Europe/Warsaw"

// 21. Format 12/24 h
@property (nonatomic, assign) BOOL spoof24HourFormat;
@property (nonatomic, assign) BOOL use24HourFormat;        // YES = 24h, NO = 12h

// 22. Kalendarz
@property (nonatomic, assign) BOOL spoofCalendar;
@property (nonatomic, copy) NSString *calendarIdentifier;  // np. "gregorian" (NSCalendarIdentifierGregorian)

// 23. System jednostek
@property (nonatomic, assign) BOOL spoofMeasurementSystem;
@property (nonatomic, copy) NSString *measurementSystem;   // "Metric", "U.S.", "U.K."
@property (nonatomic, assign) BOOL usesMetricSystem;

// 24. Lista aktywnych klawiatur
@property (nonatomic, assign) BOOL spoofActiveKeyboards;
@property (nonatomic, copy) NSArray<NSString *> *activeKeyboards; // np. @[@"pl_PL@sw=QWERTY-Polish;hw=Automatic", @"emoji@sw=Emoji"]

// 25. Język aktualnej klawiatury
@property (nonatomic, assign) BOOL spoofCurrentKeyboardLanguage;
@property (nonatomic, copy) NSString *currentKeyboardLanguage;    // np. "pl-PL"

// ============================================================================
// 28-31. IDENTYFIKATORY I CORETELEPHONY
// ============================================================================
// 28. IDFV
@property (nonatomic, assign) BOOL spoofIDFV;
@property (nonatomic, copy) NSString *idfvString;          // UUID

// 29. IDFA + AppTrackingTransparency
@property (nonatomic, assign) BOOL spoofIDFA;
@property (nonatomic, copy) NSString *idfaString;          // np. "00000000-0000-0000-0000-000000000000" lub własny UUID
@property (nonatomic, assign) NSInteger attAuthorizationStatus; // 0=NotDetermined, 1=Restricted, 2=Denied, 3=Authorized

// 30. Firebase Installation ID (FID) & App Instance ID
@property (nonatomic, assign) BOOL spoofFirebaseID;
@property (nonatomic, copy) NSString *firebaseInstallationID; // 22-znakowy Base64URL FID
@property (nonatomic, copy) NSString *firebaseAppInstanceID;  // 32-znakowy hex Google App Instance ID

// 31. CoreTelephony
@property (nonatomic, assign) BOOL spoofCoreTelephony;
@property (nonatomic, readonly) NSString *carrierName;
@property (nonatomic, readonly) NSString *mobileCountryCode;
@property (nonatomic, readonly) NSString *mobileNetworkCode;
@property (nonatomic, readonly) NSString *carrierISOCountryCode;
@property (nonatomic, readonly) BOOL carrierAllowsVOIP;
@property (nonatomic, readonly) NSString *radioAccessTechnology;
@property (nonatomic, readonly) NSString *simProfileID;
@property (nonatomic, readonly) NSString *networkOperatorName;
@property (nonatomic, readonly) NSString *networkOperatorMCC;
@property (nonatomic, readonly) NSString *networkOperatorMNC;
- (void)selectSIMProfile:(NSString *)key use5G:(BOOL)use5G;
- (NSString *)simSummary;

// ============================================================================
// DODATKOWE MODUŁY ANTY-FINGERPRINTINGOWE (ANALIZA WŁASNA)
// ============================================================================
@property (nonatomic, assign) BOOL spoofMetalGPU;
@property (nonatomic, assign) BOOL hideVPNAndProxyInterfaces; // getifaddrs utun*/ipsec*/ppp*, CFNetworkCopySystemProxySettings
@property (nonatomic, assign) BOOL spoofLocalLANIP;
@property (nonatomic, copy) NSString *customLocalLANIP;       // np. "192.168.1.104"
@property (nonatomic, assign) BOOL blockWiFiSSIDAccess;       // CNCopyCurrentNetworkInfo -> nil
@property (nonatomic, assign) BOOL enableStealthMode;         // Ukrywa LC_HOME_PATH, DYLD_INSERT_LIBRARIES, dyliby w dyld
@property (nonatomic, assign) BOOL spoofBrightnessAndAudio;   // Kwantyzacja UIScreen.brightness, isCaptured=NO, AVAudioSession.outputVolume
@property (nonatomic, assign) float customScreenBrightness;   // np. 0.50
@property (nonatomic, assign) float customAudioOutputVolume;  // np. 0.50
@property (nonatomic, assign) BOOL blockDeviceCheckAndAppAttest; // DCDevice / DCAppAttestService -> unsupported

// ============================================================================
// MODUŁY IZOLACJI DANYCH PER KONTENER
// ============================================================================
@property (nonatomic, assign) BOOL isolateUserDefaultsSuites; // Izolacja initWithSuiteName: i globalnych kluczy CFPreferences
@property (nonatomic, assign) BOOL isolateKeychainNamespace;  // Dodatkowa przestrzeń nazw kSecAttrService/Account + łatwy reset
@property (nonatomic, copy) NSString *keychainNamespaceId;
@property (nonatomic, assign) PTWebKitIsolationMode webkitIsolationMode; // WKWebsiteDataStore (Cookies WebKit, LocalStorage, IndexedDB, Cache WebKit)
@property (nonatomic, copy) NSString *webkitDataStoreUUID;    // Dedykowany UUID dla +[WKWebsiteDataStore dataStoreForIdentifier:]
@property (nonatomic, assign) BOOL injectWebKitJSSpoofer;     // Synchronizacja JS navigator/screen/Intl w WKWebView z parametrami tweaka
@property (nonatomic, assign) BOOL privateWebAuthentication;
@property (nonatomic, assign) BOOL isolateHTTPCookies;        // PTIsolatedHTTPCookieStorage (<Container>/Library/Cookies/)
@property (nonatomic, assign) BOOL isolateHTTPURLCache;       // Dedykowany NSURLCache (<Container>/Library/Caches/PTURLCache/)
@property (nonatomic, assign) BOOL isolateFilesystemAndAppGroups; // Przekierowanie Documents, Caches, tmp, AppGroups oraz POSIX open/stat
@property (nonatomic, assign) BOOL isolateAnalyticsSDKIDs;    // Izolacja i sanitacja kluczy SDK (Firebase, AppsFlyer, Adjust, Meta, Mixpanel, Amplitude)
@property (nonatomic, assign) PTPasteboardMode pasteboardMode;// Izolacja UIPasteboard per kontener lub blokada

// ============================================================================
// METODY ZARZĄDZANIA KONFIGURACJĄ, PRESETAMI I IMPORTEM/EKSPORTEM
// ============================================================================
- (void)loadFromContainerDisk;
- (BOOL)saveToContainerDisk:(NSError * _Nullable * _Nullable)error;
- (void)resetToDefaults;

/// Włącza tryb Natural Stealth: prawdziwy sprzęt/iOS bez spoofingu + aktywne ukrywanie LC i odłączone okno PT
- (void)applyNaturalStealthPreset;
- (BOOL)isNaturalStealthPresetActive;

/// Generuje nowy losowy, wewnętrznie spójny profil urządzenia i identyfikatorów
- (nullable PTConfig *)randomizedProfile;
/// Podmienia kompletny profil dopiero po udanym zapisie na dysk.
- (BOOL)activateProfileWithError:(NSError * _Nullable * _Nullable)error;
- (NSString *)profileSummary;
- (double)logicalScreenWidth;
- (double)logicalScreenHeight;
- (double)nativeScreenScale;
- (NSString *)kernelTarget;

/// Nakłada model z katalogu wraz z jego domyślną wersją systemu.
- (void)applyHardwarePresetNamed:(NSString *)presetKey;
- (BOOL)applyCatalogSystem:(NSString *)version;
- (BOOL)supports5G;
+ (NSArray<NSDictionary<NSString *, NSString *> *> *)availableHardwarePresets;

/// Rotuje same identyfikatory (IDFV, IDFA, Firebase FID/AppInstanceID, WebKit UUID, Keychain Namespace)
- (void)rotateAllIdentifiersAndNamespaces;

/// Eksport i Import JSON
- (NSDictionary<NSString *, id> *)toDictionary;
- (void)applyDictionary:(NSDictionary *)dictionary;
- (nullable NSData *)exportJSONData:(NSError * _Nullable * _Nullable)error;
- (nullable NSString *)exportJSONString;
- (BOOL)importFromJSONData:(NSData *)jsonData error:(NSError * _Nullable * _Nullable)error;

/// Pomocniczy generator poprawnego 22-znakowego Firebase Installation ID (FID)
+ (NSString *)generateValidFirebaseFID;
+ (NSString *)generateRandomHex:(NSUInteger)length;

/// Sekundy bieżącego spoofowanego uptime (monotonicznie rosnące od startu procesu)
- (NSTimeInterval)currentSpoofedUptime;

@end

NS_ASSUME_NONNULL_END

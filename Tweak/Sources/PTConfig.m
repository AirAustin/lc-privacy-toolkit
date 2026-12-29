#import "PTConfig.h"
#import "PTLocalization.h"
#import "PTProfileCatalog.h"
#include <stdlib.h>
#include <errno.h>
#include <sys/stat.h>
#include <time.h>

NSString * const PTConfigDidChangeNotification = @"com.privacytoolkit.configDidChange";

// Podczas odczytu JSON Foundation może wywołać zainstalowane hooki.
static __thread BOOL pt_loading_config;

static NSString *pt_env_path(const char *name) {
    const char *path = getenv(name);
    if (!path || path[0] != '/') return nil;
    NSString *value = [NSString stringWithUTF8String:path];
    if (value.length < 2 || [value.pathComponents containsObject:@".."]) return nil;
    return value.stringByStandardizingPath;
}

static NSString *pt_guest_root(void) {
    NSString *host = pt_env_path("LC_HOME_PATH");
    NSString *process = pt_env_path("LP_HOME_PATH");
    NSString *home = pt_env_path("HOME");
    NSString *fixed = pt_env_path("CFFIXED_USER_HOME");
    if (!host && !process) return home ?: NSHomeDirectory();
    if ([home isEqual:host] && [fixed isEqual:host]) return nil;
    for (NSString *path in @[home ?: @"", fixed ?: @""]) {
        if (!path.length || [path isEqual:host] || [path isEqual:process]) continue;
        NSString *real = path.stringByResolvingSymlinksInPath;
        if ([real isEqual:host.stringByResolvingSymlinksInPath] ||
            [real isEqual:process.stringByResolvingSymlinksInPath]) continue;
        // LC obsługuje też katalogi wskazane przez zakładki użytkownika.
        if ([path.stringByDeletingLastPathComponent hasSuffix:@"/Containers/Data/Application"]) continue;
        if ([path.stringByDeletingLastPathComponent hasSuffix:@"/Data/Application"] ||
            [NSFileManager.defaultManager fileExistsAtPath:[path stringByAppendingPathComponent:@"LCContainerInfo.plist"]] ||
            [fixed isEqual:home]) return path;
    }
    return nil;
}

// Każdy hook trzyma referencję do jednej kompletnej wersji profilu.
@interface PTConfigStore : NSObject
@property (atomic, strong) PTConfig *active;
@end
@implementation PTConfigStore
@end

@interface PTConfig ()
@property (nonatomic, copy, readwrite) NSString *guestRoot;
@property (nonatomic, copy, readwrite) NSString *guestID;
@property (atomic, copy) NSString *sourceHome;
@property (atomic, copy) NSString *sourceFixed;
@property (nonatomic) BOOL pendingGuest;
- (NSString *)profilePath;
@property (nonatomic) NSTimeInterval uptimeAnchor;
@property (nonatomic) int64_t uptimeReferenceEpoch;
@property (atomic, copy) NSDictionary<NSString *, NSString *> *simValues;
@end

static NSTimeInterval pt_raw_monotonic_seconds(void) {
    struct timespec ts = {0, 0};
    // Własny GOT biblioteki PrivacyToolkit.dylib nigdy nie jest przebindowywany,
    // więc wywołanie clock_gettime(CLOCK_MONOTONIC_RAW) trafia bezpośrednio do libsystem_kernel.
    if (clock_gettime(CLOCK_MONOTONIC_RAW, &ts) == 0) {
        return (NSTimeInterval)ts.tv_sec + ((NSTimeInterval)ts.tv_nsec / 1e9);
    }
    return CFAbsoluteTimeGetCurrent();
}

@implementation PTConfig

+ (NSString *)containerRootPath { return PTConfig.sharedConfig.guestRoot; }
+ (NSString *)containerIdentifier { return PTConfig.sharedConfig.guestID; }
+ (BOOL)isRunningInLiveContainer {
    return getenv("LC_HOME_PATH") || getenv("LP_HOME_PATH") ||
        [self.containerRootPath containsString:@"/LiveContainer/"];
}

- (NSString *)profilePath {
    return [_guestRoot stringByAppendingPathComponent:@"Library/Application Support/PrivacyToolkit/config.json"];
}

+ (NSString *)configFilePath { return PTConfig.sharedConfig.profilePath; }

+ (PTConfigStore *)store {
    static PTConfigStore *store;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ store = [[PTConfigStore alloc] init]; });
    return store;
}

+ (void)refreshContainerIfNeeded {
    if (pt_loading_config) return;
    PTConfigStore *store = self.store;
    @synchronized (store) {
        pt_loading_config = YES;
        @try {
            PTConfig *previous = store.active;
            NSString *root = pt_guest_root();
            if (previous && ([previous.guestRoot isEqual:root] || (!root && previous.pendingGuest))) {
                previous.sourceHome = @(getenv("HOME") ?: "");
                previous.sourceFixed = @(getenv("CFFIXED_USER_HOME") ?: "");
                return;
            }
            PTConfig *candidate = [PTConfig new];
            if (!candidate.pendingGuest) [candidate loadFromContainerDisk];
            store.active = candidate;
            if (previous) dispatch_async(dispatch_get_main_queue(), ^{
                [NSNotificationCenter.defaultCenter postNotificationName:PTConfigDidChangeNotification object:candidate];
            });
        } @finally {
            pt_loading_config = NO;
        }
    }
}

+ (instancetype)sharedConfig {
    PTConfig *cfg = self.store.active;
    if (pt_loading_config) return cfg;
    if (!cfg || strcmp(getenv("HOME") ?: "", cfg.sourceHome.UTF8String) ||
                strcmp(getenv("CFFIXED_USER_HOME") ?: "", cfg.sourceFixed.UTF8String)) {
        [self refreshContainerIfNeeded];
        cfg = self.store.active;
    }
    return cfg;
}

- (BOOL)isCurrentContainer {
    return !_pendingGuest && [_guestRoot isEqual:pt_guest_root()];
}

- (BOOL)ownsPath:(NSString *)path {
    NSString *prefix = [_guestRoot stringByAppendingString:@"/"];
    if (![self isCurrentContainer] || ![path hasPrefix:prefix]) return NO;
    NSString *relative = [path substringFromIndex:prefix.length];
    if (!relative.length || [relative.pathComponents containsObject:@".."]) return NO;
    // Kontroluj również katalogi nadrzędne, gdy plik docelowy jeszcze nie istnieje.
    NSString *current = _guestRoot;
    for (NSString *part in relative.pathComponents) {
        current = [current stringByAppendingPathComponent:part];
        struct stat st;
        if (lstat(current.fileSystemRepresentation, &st) != 0) return errno == ENOENT;
        if (S_ISLNK(st.st_mode)) return NO;
    }
    return YES;
}

- (BOOL)activateProfileWithError:(NSError **)error {
    PTConfigStore *store = [PTConfig store];
    _uptimeAnchor = pt_raw_monotonic_seconds();
    _uptimeReferenceEpoch = time(NULL);
    @synchronized (store) {
        if (![self saveToContainerDisk:error]) return NO;
        store.active = self;
    }
    return YES;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _sourceHome = @(getenv("HOME") ?: "");
        _sourceFixed = @(getenv("CFFIXED_USER_HOME") ?: "");
        _guestRoot = pt_guest_root();
        _pendingGuest = !_guestRoot;
        if (_pendingGuest) _guestRoot = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        _guestID = _guestRoot.lastPathComponent;
        [self resetToDefaults];
    }
    return self;
}

+ (NSString *)generateValidFirebaseFID {
    // Specyfikacja Firebase Installation ID: 17 bajtów (136 bitów), gdzie 4 najstarsze bity pierwszego bajtu = 0111 (0x70)
    // Kodowane w Base64URL bez paddingu -> 22 znaki zaczynające się od 'c', 'd', 'e' lub 'f'
    uint8_t bytes[17];
    arc4random_buf(bytes, sizeof(bytes));
    bytes[0] = (uint8_t)((bytes[0] & 0x0F) | 0x70);
    NSData *data = [NSData dataWithBytes:bytes length:sizeof(bytes)];
    NSString *b64 = [data base64EncodedStringWithOptions:0];
    b64 = [b64 stringByReplacingOccurrencesOfString:@"+" withString:@"-"];
    b64 = [b64 stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    b64 = [b64 stringByReplacingOccurrencesOfString:@"=" withString:@""];
    if (b64.length > 22) {
        b64 = [b64 substringToIndex:22];
    }
    return b64;
}

+ (NSString *)generateRandomHex:(NSUInteger)length {
    static const char hexChars[] = "0123456789abcdef";
    NSMutableString *str = [NSMutableString stringWithCapacity:length];
    for (NSUInteger i = 0; i < length; i++) {
        [str appendFormat:@"%c", hexChars[arc4random_uniform(16)]];
    }
    return [str copy];
}

- (void)applyPolishRegion {
    _spoofPreferredLanguages = YES;
    _preferredLanguages = @[@"pl-PL"];

    _spoofRegion = YES;
    _regionCode = @"PL";

    _spoofLocale = YES;
    _localeIdentifier = @"pl_PL";

    _spoofTimeZone = YES;
    _timeZoneIdentifier = @"Europe/Warsaw";

    _spoof24HourFormat = YES;
    _use24HourFormat = YES;

    _spoofCalendar = YES;
    _calendarIdentifier = NSCalendarIdentifierGregorian;

    _spoofMeasurementSystem = YES;
    _measurementSystem = @"Metric";
    _usesMetricSystem = YES;

    _spoofActiveKeyboards = YES;
    _activeKeyboards = @[@"pl_PL@sw=QWERTY-Polish;hw=Automatic", @"emoji@sw=Emoji"];

    _spoofCurrentKeyboardLanguage = YES;
    _currentKeyboardLanguage = @"pl-PL";
}

- (BOOL)supports5G {
    const PTDevice *d = pt_device_for_machine(_deviceMachine.UTF8String);
    return d && d->supports5G;
}

- (void)selectSIMProfile:(NSString *)key use5G:(BOOL)use5G {
    const PTSIM *sim = pt_sim_by_key(key.UTF8String);
    if (!sim) return;
    const PTNetwork *network = &ptNetworks[sim->host];
    self.simValues = @{
        @"simProfileID": @(sim->key), @"carrierName": @(sim->brand),
        @"mobileCountryCode": @"260", @"mobileNetworkCode": @(sim->homeMNC),
        @"carrierISOCountryCode": @"pl", @"networkOperatorName": @(network->name),
        @"networkOperatorMCC": @"260", @"networkOperatorMNC": @(network->mnc),
        @"radioAccessTechnology": use5G && sim->allow5G && self.supports5G ? @"CTRadioAccessTechnologyNRNSA" : @"CTRadioAccessTechnologyLTE"
    };
}

- (NSString *)simProfileID { return self.simValues[@"simProfileID"]; }
- (NSString *)carrierName { return self.simValues[@"carrierName"]; }
- (NSString *)mobileCountryCode { return self.simValues[@"mobileCountryCode"]; }
- (NSString *)mobileNetworkCode { return self.simValues[@"mobileNetworkCode"]; }
- (NSString *)carrierISOCountryCode { return self.simValues[@"carrierISOCountryCode"]; }
- (NSString *)networkOperatorName { return self.simValues[@"networkOperatorName"]; }
- (NSString *)networkOperatorMCC { return self.simValues[@"networkOperatorMCC"]; }
- (NSString *)networkOperatorMNC { return self.simValues[@"networkOperatorMNC"]; }
- (NSString *)radioAccessTechnology { return self.simValues[@"radioAccessTechnology"]; }
- (BOOL)carrierAllowsVOIP { return YES; }

- (NSString *)simSummary {
    NSString *radio = [self.radioAccessTechnology isEqualToString:@"CTRadioAccessTechnologyNRNSA"] ? @"5G NSA" : @"LTE";
    return [NSString stringWithFormat:PTLCfg(self,
                                             @"SIM %@ · %@-%@\nNetwork %@ · %@-%@ · %@",
                                             @"SIM %@ · %@-%@\nSieć %@ · %@-%@ · %@"),
            self.carrierName, self.mobileCountryCode, self.mobileNetworkCode,
            self.networkOperatorName, self.networkOperatorMCC, self.networkOperatorMNC, radio];
}

- (void)resetToDefaults {
    _uptimeAnchor = pt_raw_monotonic_seconds();
    _uptimeReferenceEpoch = time(NULL);
    _tweakEnabled = YES;
    _showFloatingButton = YES;
    _enableShakeTrigger = YES;
    _enableThreeFingerTapTrigger = YES;
    _uiLanguage = PTUILanguageEnglish;

    // Domyślny spójny profil: iPhone 15 (iOS 17.6.1)
    [self applyHardwarePresetNamed:@"iphone15"];

    _spoofDeviceModel = YES;
    _spoofIOSVersion = YES;
    _spoofBuildNumber = YES;
    _spoofDeviceName = YES;
    _deviceName = @"iPhone";

    _spoofDiskTotal = YES;
    _spoofDiskFree = YES;
    _spoofRAM = YES;
    _spoofCPUCores = YES;

    _spoofSensors = NO;
    _sensorAccelerometerAvailable = YES;
    _sensorGyroAvailable = YES;
    _sensorMagnetometerAvailable = YES;
    _sensorDeviceMotionAvailable = YES;
    _sensorBarometerAvailable = YES;
    _sensorPedometerAvailable = YES;
    _sensorHeadingAvailable = YES;
    _sensorNFCAvailable = YES;
    _sensorBiometryType = 2; // FaceID
    _blockMotionSensorDataUpdates = NO;

    _spoofUptime = YES;
    _customUptimeBaseSeconds = 14400.0 + (double)arc4random_uniform(72000); // 4h - 24h
    _hookClockGettimeUptime = NO;

    _spoofFileTimestamps = YES;
    _fileTimestampEpoch = 1725148800LL; // 2024-09-01 00:00:00 UTC
    _spoofSystemPathsTimestampsOnly = YES;

    _spoofThermalState = YES;
    _thermalState = 0; // Nominal

    _spoofBatteryLevel = YES;
    _batteryLevel = 0.80f;

    _spoofBatteryState = YES;
    _batteryState = 1; // Unplugged

    _spoofScreenResolution = YES;
    _spoofLogicalScreenBounds = YES;
    _spoofRefreshRate = YES;

    _spoofAccessibility = YES;
    _accVoiceOverRunning = NO;
    _accBoldTextEnabled = NO;
    _accReduceMotionEnabled = NO;
    _accReduceTransparencyEnabled = NO;
    _accDarkerSystemColorsEnabled = NO;
    _accInvertColorsEnabled = NO;
    _accMonoAudioEnabled = NO;
    _accClosedCaptioningEnabled = NO;
    _accGuidedAccessEnabled = NO;
    _accSwitchControlRunning = NO;
    _accShakeToUndoEnabled = YES;
    _accAssistiveTouchRunning = NO;
    _accDifferentiateWithoutColor = NO;
    _accContentSizeCategory = @"UICTContentSizeCategoryL";

    _spoofDarkMode = NO;
    _userInterfaceStyle = 2; // Dark

    [self applyPolishRegion];

    _spoofIDFV = YES;
    _idfvString = [[NSUUID UUID] UUIDString];

    _spoofIDFA = YES;
    _idfaString = @"00000000-0000-0000-0000-000000000000";
    _attAuthorizationStatus = 2; // Denied

    _spoofFirebaseID = YES;
    _firebaseInstallationID = [PTConfig generateValidFirebaseFID];
    _firebaseAppInstanceID = [PTConfig generateRandomHex:32];

    _spoofCoreTelephony = YES;
    [self selectSIMProfile:@"play" use5G:NO];

    // Bonus moduły anty-fingerprintingowe
    _spoofMetalGPU = YES;
    _hideVPNAndProxyInterfaces = YES;
    _spoofLocalLANIP = YES;
    _customLocalLANIP = [NSString stringWithFormat:@"192.168.1.%u", 20 + arc4random_uniform(180)];
    _blockWiFiSSIDAccess = YES;
    _enableStealthMode = YES;
    _spoofBrightnessAndAudio = YES;
    _customScreenBrightness = 0.50f;
    _customAudioOutputVolume = 0.50f;
    _blockDeviceCheckAndAppAttest = NO;

    // Izolacja per kontener
    _isolateUserDefaultsSuites = YES;
    _isolateKeychainNamespace = YES;
    _keychainNamespaceId = [PTConfig generateRandomHex:12];
    _webkitIsolationMode = PTWebKitIsolationModePersistentPerContainer;
    _webkitDataStoreUUID = [[NSUUID UUID] UUIDString];
    _injectWebKitJSSpoofer = YES;
    _privateWebAuthentication = YES;
    _isolateHTTPCookies = YES;
    _isolateHTTPURLCache = YES;
    _isolateFilesystemAndAppGroups = YES;
    _isolateAnalyticsSDKIDs = YES;
    _pasteboardMode = PTPasteboardModeContainerIsolated;
}

- (void)applyNaturalStealthPreset {
    _tweakEnabled = YES;
    _enableStealthMode = YES;
    _showFloatingButton = NO;
    _enableShakeTrigger = YES;
    _enableThreeFingerTapTrigger = YES;

    // Prawdziwe parametry sprzętu, systemu, ekranu, sensorów i regionu — zero rozbieżności między API
    _spoofDeviceModel = NO;
    _spoofMetalGPU = NO;
    _spoofIOSVersion = NO;
    _spoofBuildNumber = NO;
    _spoofDeviceName = NO;
    _spoofDiskTotal = NO;
    _spoofDiskFree = NO;
    _spoofRAM = NO;
    _spoofCPUCores = NO;
    _spoofSensors = NO;
    _blockMotionSensorDataUpdates = NO;
    _spoofUptime = NO;
    _hookClockGettimeUptime = NO;
    _spoofFileTimestamps = NO;
    _spoofThermalState = NO;
    _spoofBatteryLevel = NO;
    _spoofBatteryState = NO;
    _spoofScreenResolution = NO;
    _spoofLogicalScreenBounds = NO;
    _spoofRefreshRate = NO;
    _spoofAccessibility = NO;
    _spoofDarkMode = NO;
    _spoofPreferredLanguages = NO;
    _spoofRegion = NO;
    _spoofLocale = NO;
    _spoofTimeZone = NO;
    _spoof24HourFormat = NO;
    _spoofCalendar = NO;
    _spoofMeasurementSystem = NO;
    _spoofActiveKeyboards = NO;
    _spoofCurrentKeyboardLanguage = NO;
    _spoofIDFV = NO;
    _spoofIDFA = NO;
    _spoofFirebaseID = NO;
    _spoofCoreTelephony = NO;
    _hideVPNAndProxyInterfaces = NO;
    _spoofLocalLANIP = NO;
    _blockWiFiSSIDAccess = NO;
    _spoofBrightnessAndAudio = NO;
    _blockDeviceCheckAndAppAttest = NO;
    _injectWebKitJSSpoofer = NO;
}

- (BOOL)isNaturalStealthPresetActive {
    return (_tweakEnabled &&
            _enableStealthMode &&
            !_spoofDeviceModel &&
            !_spoofMetalGPU &&
            !_spoofIOSVersion &&
            !_spoofBuildNumber &&
            !_spoofScreenResolution &&
            !_spoofRAM &&
            !_spoofCPUCores &&
            !_injectWebKitJSSpoofer);
}

+ (NSArray<NSDictionary<NSString *, NSString *> *> *)availableHardwarePresets {
    NSMutableArray *result = [NSMutableArray array];
    for (unsigned i = 0; i < PT_COUNT(ptDevices); ++i) {
        const PTDevice *d = &ptDevices[i];
        NSString *title = [NSString stringWithFormat:@"%s (iOS %s / %s / %d GB / %d Hz)",
                           d->title, ptSystems[d->presetSystem].version, d->chip, d->ramGiB, d->hz];
        [result addObject:@{@"key": @(d->key), @"title": title}];
    }
    return [result copy];
}

- (void)applySystem:(const PTSystem *)os {
    _iosVersion = @(os->version);
    _darwinKernelRelease = @(os->darwin);
    _iosBuildNumber = @(os->build);
    _fileTimestampEpoch = os->release;
}

- (BOOL)applyCatalogSystem:(NSString *)version {
    const PTDevice *d = pt_device_for_machine(_deviceMachine.UTF8String);
    if (!d) return NO;
    for (unsigned i = d->firstSystem; i < PT_COUNT(ptSystems); ++i) {
        const PTSystem *os = &ptSystems[i];
        if ([version isEqual:@(os->version)] && os->release + 7200 <= time(NULL)) {
            [self applySystem:os];
            _spoofBuildNumber = YES;
            _spoofIOSVersion = YES;
            return YES;
        }
    }
    return NO;
}

- (void)applyDevice:(const PTDevice *)d system:(const PTSystem *)os {
    _deviceMachine = @(d->machine);
    _deviceBoardModel = @(d->board);
    _deviceModelFamily = @"iPhone";
    _metalGPUName = [NSString stringWithFormat:@"Apple %s GPU", d->chip];
    [self applySystem:os];
    _ramBytes = (uint64_t)d->ramGiB << 30;
    _cpuCores = d->cores;
    _screenNativeWidthPx = d->width;
    _screenNativeHeightPx = d->height;
    _screenScale = d->scale;
    _maximumFramesPerSecond = d->hz;
    _sensorBiometryType = d->biometry;
    _diskTotalBytes = d->capacitiesGB[0] * 1000000000ULL;
    _diskFreeBytes = (_diskTotalBytes / 2 / 4096) * 4096;
    if (!d->supports5G && self.simProfileID) [self selectSIMProfile:self.simProfileID use5G:NO];
}

- (void)applyHardwarePresetNamed:(NSString *)presetKey {
    for (unsigned i = 0; i < PT_COUNT(ptDevices); ++i) {
        const PTDevice *d = &ptDevices[i];
        if ([presetKey isEqualToString:@(d->key)]) {
            [self applyDevice:d system:&ptSystems[d->presetSystem]];
            _spoofSensors = YES;
            return;
        }
    }
}

- (const PTDevice *)matchingDisplay {
    const PTDevice *d = pt_device_for_machine(_deviceMachine.UTF8String);
    return d && _screenNativeWidthPx == d->width && _screenNativeHeightPx == d->height &&
        _screenScale == d->scale ? d : NULL;
}

- (double)logicalScreenWidth {
    const PTDevice *d = [self matchingDisplay];
    return d ? d->pointsW : _screenNativeWidthPx / MAX(1.0, _screenScale);
}

- (double)logicalScreenHeight {
    const PTDevice *d = [self matchingDisplay];
    return d ? d->pointsH : _screenNativeHeightPx / MAX(1.0, _screenScale);
}

- (double)nativeScreenScale {
    const PTDevice *d = [self matchingDisplay];
    return d ? (double)d->width / d->pointsW : _screenScale;
}

- (NSString *)kernelTarget {
    const PTDevice *d = pt_device_for_machine(_deviceMachine.UTF8String);
    return d ? @(d->target) : @"ARM64";
}

- (NSString *)profileSummary {
    if ([self isNaturalStealthPresetActive]) {
        return PTLCfg(self,
                      @"Natural Stealth · Real Device Hardware & OS\nLC dyld/env/P_TRACED/mobileprovision hidden",
                      @"Natural Stealth · Prawdziwy sprzęt i iOS\nUkryte LC dyld/env/P_TRACED/mobileprovision");
    }
    const PTDevice *d = pt_device_for_machine(_deviceMachine.UTF8String);
    return [NSString stringWithFormat:@"%@ · iOS %@ (%@) · %llu GB\n%.0f × %.0f px · %ld Hz · %@ · %@",
            d ? @(d->title) : _deviceMachine, _iosVersion, _iosBuildNumber, _diskTotalBytes / 1000000000ULL,
            _screenNativeWidthPx, _screenNativeHeightPx, (long)_maximumFramesPerSecond,
            _sensorBiometryType == 1 ? @"Touch ID" : (_sensorBiometryType == 2 ? @"Face ID" : @"—"), _localeIdentifier];
}

- (void)rotateAllIdentifiersAndNamespaces {
    _idfvString = [[NSUUID UUID] UUIDString];
    if (![_idfaString isEqualToString:@"00000000-0000-0000-0000-000000000000"]) {
        _idfaString = [[NSUUID UUID] UUIDString];
    }
    _firebaseInstallationID = [PTConfig generateValidFirebaseFID];
    _firebaseAppInstanceID = [PTConfig generateRandomHex:32];
    _webkitDataStoreUUID = [[NSUUID UUID] UUIDString];
    _keychainNamespaceId = [PTConfig generateRandomHex:12];
}

- (PTConfig *)randomizedProfile {
    // Zachowaj wybory użytkownika dotyczące interfejsu i izolacji. Pozostałe
    // pola pochodzą z nowej konfiguracji, w tym UUID, FID i przestrzenie nazw.
    PTConfig *next = [[PTConfig alloc] init];
    next.tweakEnabled = self.tweakEnabled;
    next.showFloatingButton = self.showFloatingButton;
    next.enableShakeTrigger = self.enableShakeTrigger;
    next.enableThreeFingerTapTrigger = self.enableThreeFingerTapTrigger;
    next.uiLanguage = self.uiLanguage;
    next.isolateUserDefaultsSuites = self.isolateUserDefaultsSuites;
    next.isolateKeychainNamespace = self.isolateKeychainNamespace;
    next.webkitIsolationMode = self.webkitIsolationMode;
    next.spoofLogicalScreenBounds = self.spoofLogicalScreenBounds;
    next.privateWebAuthentication = self.privateWebAuthentication;
    next.isolateHTTPCookies = self.isolateHTTPCookies;
    next.isolateHTTPURLCache = self.isolateHTTPURLCache;
    next.isolateFilesystemAndAppGroups = self.isolateFilesystemAndAppGroups;
    next.isolateAnalyticsSDKIDs = self.isolateAnalyticsSDKIDs;
    next.pasteboardMode = self.pasteboardMode;
    next.enableStealthMode = self.enableStealthMode;
    next.hideVPNAndProxyInterfaces = self.hideVPNAndProxyInterfaces;
    next.blockWiFiSSIDAccess = self.blockWiFiSSIDAccess;
    next.blockDeviceCheckAndAppAttest = self.blockDeviceCheckAndAppAttest;
    next.blockMotionSensorDataUpdates = self.blockMotionSensorDataUpdates;

    int64_t now = time(NULL);
    const PTDevice *choices[PT_COUNT(ptDevices)];
    unsigned count = 0;
    for (unsigned i = 0; i < PT_COUNT(ptDevices); ++i) {
        const PTDevice *d = &ptDevices[i];
        if (ptSystems[d->firstSystem].release + 7200 <= now) choices[count++] = d;
    }
    if (!count) return nil;
    PTProfile p = pt_generate_profile(choices[arc4random_uniform(count)], now, arc4random_uniform);
    if (!p.system) return nil;
    [next applyDevice:p.device system:p.system];
    next.spoofSensors = YES;
    next.hookClockGettimeUptime = YES;
    next.diskTotalBytes = p.total;
    next.diskFreeBytes = p.freeBytes;
    next.customUptimeBaseSeconds = p.uptime;
    next.fileTimestampEpoch = p.fileTime;
    next.batteryLevel = p.batteryPercent / 100.0f;
    next.batteryState = p.batteryState;
    next.thermalState = p.thermal;
    next.customScreenBrightness = p.brightness / 100.0f;
    next.customAudioOutputVolume = p.volumeSteps / 16.0f;
    next.customLocalLANIP = [NSString stringWithFormat:@"192.168.%u.%u", arc4random_uniform(2), 2 + arc4random_uniform(253)];
    next.spoofDarkMode = YES;
    next.userInterfaceStyle = 1 + arc4random_uniform(2);
    next.accContentSizeCategory = (@[@"UICTContentSizeCategoryM", @"UICTContentSizeCategoryL",
                                     @"UICTContentSizeCategoryXL"])[arc4random_uniform(3)];
    next.accVoiceOverRunning = arc4random_uniform(50) == 0;
    next.accSwitchControlRunning = !next.accVoiceOverRunning && arc4random_uniform(100) == 0;
    // AppAuth może pominąć ASWebAuthenticationSession w trybie Guided Access.
    // To stan aktywnej sesji systemowej, nie stała cecha urządzenia.
    next.accGuidedAccessEnabled = NO;
    next.accInvertColorsEnabled = arc4random_uniform(50) == 0;
    next.accBoldTextEnabled = arc4random_uniform(10) == 0;
    next.accReduceMotionEnabled = arc4random_uniform(10) == 0;
    next.accReduceTransparencyEnabled = arc4random_uniform(12) == 0;
    next.accDarkerSystemColorsEnabled = arc4random_uniform(12) == 0;
    next.accShakeToUndoEnabled = arc4random_uniform(5) != 0;
    next.accClosedCaptioningEnabled = arc4random_uniform(10) == 0;
    next.accMonoAudioEnabled = arc4random_uniform(20) == 0;
    next.accDifferentiateWithoutColor = arc4random_uniform(20) == 0;
    next.accAssistiveTouchRunning = arc4random_uniform(25) == 0;

    // Każdy podgląd dostaje od razu własny wariant SIM, nawet po wyłączeniu
    // CoreTelephony w poprzednim profilu. Zastosowanie nie losuje go ponownie.
    next.spoofCoreTelephony = YES;
    const PTSIM *sim = pt_random_sim(arc4random_uniform);
    [next selectSIMProfile:@(sim->key) use5G:arc4random_uniform(2) != 0];
    return next;
}

- (void)setCustomUptimeBaseSeconds:(double)seconds {
    _customUptimeBaseSeconds = seconds;
    _uptimeAnchor = pt_raw_monotonic_seconds();
    _uptimeReferenceEpoch = time(NULL);
}

- (NSTimeInterval)currentSpoofedUptime {
    NSTimeInterval realNow = pt_raw_monotonic_seconds();
    NSTimeInterval delta = realNow - _uptimeAnchor;
    if (delta < 0) delta = 0;
    return _customUptimeBaseSeconds + delta;
}

#pragma mark - Serializacja JSON (Import / Eksport / Zapis w Kontenerze)

- (NSDictionary<NSString *, id> *)toDictionary {
    NSMutableDictionary *result = [@{
        @"schemaVersion": @2,
        @"containerIdentifier": _guestID,
        @"tweakEnabled": @(_tweakEnabled),
        @"showFloatingButton": @(_showFloatingButton),
        @"enableShakeTrigger": @(_enableShakeTrigger),
        @"enableThreeFingerTapTrigger": @(_enableThreeFingerTapTrigger),
        @"uiLanguage": (_uiLanguage == PTUILanguagePolish ? @"pl" : @"en"),

        @"spoofDeviceModel": @(_spoofDeviceModel),
        @"deviceMachine": _deviceMachine ?: @"iPhone15,4",
        @"deviceBoardModel": _deviceBoardModel ?: @"D37AP",
        @"deviceModelFamily": _deviceModelFamily ?: @"iPhone",
        @"spoofMetalGPU": @(_spoofMetalGPU),
        @"metalGPUName": _metalGPUName ?: @"Apple A16 GPU",

        @"spoofIOSVersion": @(_spoofIOSVersion),
        @"iosVersion": _iosVersion ?: @"17.6.1",
        @"darwinKernelRelease": _darwinKernelRelease ?: @"23.6.0",

        @"spoofBuildNumber": @(_spoofBuildNumber),
        @"iosBuildNumber": _iosBuildNumber ?: @"21G93",

        @"spoofDeviceName": @(_spoofDeviceName),
        @"deviceName": _deviceName ?: @"iPhone",

        @"spoofDiskTotal": @(_spoofDiskTotal),
        @"diskTotalBytes": @(_diskTotalBytes),
        @"spoofDiskFree": @(_spoofDiskFree),
        @"diskFreeBytes": @(_diskFreeBytes),

        @"spoofRAM": @(_spoofRAM),
        @"ramBytes": @(_ramBytes),
        @"spoofCPUCores": @(_spoofCPUCores),
        @"cpuCores": @(_cpuCores),

        @"spoofSensors": @(_spoofSensors),
        @"sensorAccelerometerAvailable": @(_sensorAccelerometerAvailable),
        @"sensorGyroAvailable": @(_sensorGyroAvailable),
        @"sensorMagnetometerAvailable": @(_sensorMagnetometerAvailable),
        @"sensorDeviceMotionAvailable": @(_sensorDeviceMotionAvailable),
        @"sensorBarometerAvailable": @(_sensorBarometerAvailable),
        @"sensorPedometerAvailable": @(_sensorPedometerAvailable),
        @"sensorHeadingAvailable": @(_sensorHeadingAvailable),
        @"sensorNFCAvailable": @(_sensorNFCAvailable),
        @"sensorBiometryType": @(_sensorBiometryType),
        @"blockMotionSensorDataUpdates": @(_blockMotionSensorDataUpdates),

        @"spoofUptime": @(_spoofUptime),
        @"customUptimeBaseSeconds": @(_customUptimeBaseSeconds),
        @"uptimeReferenceEpoch": @(_uptimeReferenceEpoch),
        @"hookClockGettimeUptime": @(_hookClockGettimeUptime),

        @"spoofFileTimestamps": @(_spoofFileTimestamps),
        @"fileTimestampEpoch": @(_fileTimestampEpoch),
        @"spoofSystemPathsTimestampsOnly": @(_spoofSystemPathsTimestampsOnly),

        @"spoofThermalState": @(_spoofThermalState),
        @"thermalState": @(_thermalState),

        @"spoofBatteryLevel": @(_spoofBatteryLevel),
        @"batteryLevel": @(_batteryLevel),
        @"spoofBatteryState": @(_spoofBatteryState),
        @"batteryState": @(_batteryState),

        @"spoofScreenResolution": @(_spoofScreenResolution),
        @"screenNativeWidthPx": @(_screenNativeWidthPx),
        @"screenNativeHeightPx": @(_screenNativeHeightPx),
        @"screenScale": @(_screenScale),
        @"spoofLogicalScreenBounds": @(_spoofLogicalScreenBounds),

        @"spoofRefreshRate": @(_spoofRefreshRate),
        @"maximumFramesPerSecond": @(_maximumFramesPerSecond),

        @"spoofAccessibility": @(_spoofAccessibility),
        @"accVoiceOverRunning": @(_accVoiceOverRunning),
        @"accBoldTextEnabled": @(_accBoldTextEnabled),
        @"accReduceMotionEnabled": @(_accReduceMotionEnabled),
        @"accReduceTransparencyEnabled": @(_accReduceTransparencyEnabled),
        @"accDarkerSystemColorsEnabled": @(_accDarkerSystemColorsEnabled),
        @"accInvertColorsEnabled": @(_accInvertColorsEnabled),
        @"accMonoAudioEnabled": @(_accMonoAudioEnabled),
        @"accClosedCaptioningEnabled": @(_accClosedCaptioningEnabled),
        @"accGuidedAccessEnabled": @(_accGuidedAccessEnabled),
        @"accSwitchControlRunning": @(_accSwitchControlRunning),
        @"accShakeToUndoEnabled": @(_accShakeToUndoEnabled),
        @"accAssistiveTouchRunning": @(_accAssistiveTouchRunning),
        @"accDifferentiateWithoutColor": @(_accDifferentiateWithoutColor),
        @"accContentSizeCategory": _accContentSizeCategory ?: @"UICTContentSizeCategoryL",

        @"spoofDarkMode": @(_spoofDarkMode),
        @"userInterfaceStyle": @(_userInterfaceStyle),

        @"spoofPreferredLanguages": @(_spoofPreferredLanguages),
        @"preferredLanguages": _preferredLanguages ?: @[@"pl-PL"],
        @"spoofRegion": @(_spoofRegion),
        @"regionCode": _regionCode ?: @"PL",
        @"spoofLocale": @(_spoofLocale),
        @"localeIdentifier": _localeIdentifier ?: @"pl_PL",
        @"spoofTimeZone": @(_spoofTimeZone),
        @"timeZoneIdentifier": _timeZoneIdentifier ?: @"Europe/Warsaw",
        @"spoof24HourFormat": @(_spoof24HourFormat),
        @"use24HourFormat": @(_use24HourFormat),
        @"spoofCalendar": @(_spoofCalendar),
        @"calendarIdentifier": _calendarIdentifier ?: NSCalendarIdentifierGregorian,
        @"spoofMeasurementSystem": @(_spoofMeasurementSystem),
        @"measurementSystem": _measurementSystem ?: @"Metric",
        @"usesMetricSystem": @(_usesMetricSystem),
        @"spoofActiveKeyboards": @(_spoofActiveKeyboards),
        @"activeKeyboards": _activeKeyboards ?: @[@"pl_PL@sw=QWERTY-Polish;hw=Automatic"],
        @"spoofCurrentKeyboardLanguage": @(_spoofCurrentKeyboardLanguage),
        @"currentKeyboardLanguage": _currentKeyboardLanguage ?: @"pl-PL",

        @"spoofIDFV": @(_spoofIDFV),
        @"idfvString": _idfvString ?: [[NSUUID UUID] UUIDString],
        @"spoofIDFA": @(_spoofIDFA),
        @"idfaString": _idfaString ?: @"00000000-0000-0000-0000-000000000000",
        @"attAuthorizationStatus": @(_attAuthorizationStatus),
        @"spoofFirebaseID": @(_spoofFirebaseID),
        @"firebaseInstallationID": _firebaseInstallationID ?: [PTConfig generateValidFirebaseFID],
        @"firebaseAppInstanceID": _firebaseAppInstanceID ?: [PTConfig generateRandomHex:32],

        @"spoofCoreTelephony": @(_spoofCoreTelephony),
        @"carrierAllowsVOIP": @(self.carrierAllowsVOIP),

        @"hideVPNAndProxyInterfaces": @(_hideVPNAndProxyInterfaces),
        @"spoofLocalLANIP": @(_spoofLocalLANIP),
        @"customLocalLANIP": _customLocalLANIP ?: @"192.168.1.104",
        @"blockWiFiSSIDAccess": @(_blockWiFiSSIDAccess),
        @"enableStealthMode": @(_enableStealthMode),
        @"spoofBrightnessAndAudio": @(_spoofBrightnessAndAudio),
        @"customScreenBrightness": @(_customScreenBrightness),
        @"customAudioOutputVolume": @(_customAudioOutputVolume),
        @"blockDeviceCheckAndAppAttest": @(_blockDeviceCheckAndAppAttest),

        @"isolateUserDefaultsSuites": @(_isolateUserDefaultsSuites),
        @"isolateKeychainNamespace": @(_isolateKeychainNamespace),
        @"keychainNamespaceId": _keychainNamespaceId ?: @"defaultns",
        @"webkitIsolationMode": @(_webkitIsolationMode),
        @"webkitDataStoreUUID": _webkitDataStoreUUID ?: [[NSUUID UUID] UUIDString],
        @"injectWebKitJSSpoofer": @(_injectWebKitJSSpoofer),
        @"privateWebAuthentication": @(_privateWebAuthentication),
        @"isolateHTTPCookies": @(_isolateHTTPCookies),
        @"isolateHTTPURLCache": @(_isolateHTTPURLCache),
        @"isolateFilesystemAndAppGroups": @(_isolateFilesystemAndAppGroups),
        @"isolateAnalyticsSDKIDs": @(_isolateAnalyticsSDKIDs),
        @"pasteboardMode": @(_pasteboardMode)
    } mutableCopy];
    [result addEntriesFromDictionary:self.simValues];
    return [result copy];
}

#define PT_LOAD_BOOL(dict, key, prop) do { id v = dict[key]; if ([v respondsToSelector:@selector(boolValue)]) prop = [v boolValue]; } while(0)
#define PT_LOAD_INT(dict, key, prop)  do { id v = dict[key]; if ([v respondsToSelector:@selector(integerValue)]) prop = [v integerValue]; } while(0)
#define PT_LOAD_U64(dict, key, prop)  do { id v = dict[key]; if ([v respondsToSelector:@selector(unsignedLongLongValue)]) prop = [v unsignedLongLongValue]; } while(0)
#define PT_LOAD_I64(dict, key, prop)  do { id v = dict[key]; if ([v respondsToSelector:@selector(longLongValue)]) prop = [v longLongValue]; } while(0)
#define PT_LOAD_DBL(dict, key, prop)  do { id v = dict[key]; if ([v respondsToSelector:@selector(doubleValue)]) prop = [v doubleValue]; } while(0)
#define PT_LOAD_FLT(dict, key, prop)  do { id v = dict[key]; if ([v respondsToSelector:@selector(floatValue)]) prop = [v floatValue]; } while(0)
#define PT_LOAD_STR(dict, key, prop)  do { id v = dict[key]; if ([v isKindOfClass:[NSString class]]) prop = [v copy]; } while(0)
// Stary lub ręcznie edytowany plik nie może przekazać NSNull do UIKit.
static BOOL pt_valid_string_list(id value) {
    if (![value isKindOfClass:[NSArray class]] || ![value count]) return NO;
    for (id item in value) {
        if (![item isKindOfClass:[NSString class]] || ![item length]) return NO;
    }
    return YES;
}
#define PT_LOAD_ARR(dict, key, prop) do { id v = dict[key]; if (pt_valid_string_list(v)) prop = [v copy]; } while(0)

- (void)applyDictionary:(NSDictionary *)d {
    NSString *originalNamespace = _keychainNamespaceId, *originalStore = _webkitDataStoreUUID;
    PT_LOAD_BOOL(d, @"tweakEnabled", _tweakEnabled);
    PT_LOAD_BOOL(d, @"showFloatingButton", _showFloatingButton);
    PT_LOAD_BOOL(d, @"enableShakeTrigger", _enableShakeTrigger);
    PT_LOAD_BOOL(d, @"enableThreeFingerTapTrigger", _enableThreeFingerTapTrigger);
    id rawLang = d[@"uiLanguage"];
    if ([rawLang isKindOfClass:[NSString class]]) {
        NSString *lc = [(NSString *)rawLang lowercaseString];
        _uiLanguage = ([lc isEqualToString:@"pl"] || [lc hasPrefix:@"pl-"] || [lc hasPrefix:@"pl_"])
            ? PTUILanguagePolish
            : PTUILanguageEnglish;
    } else if ([rawLang respondsToSelector:@selector(integerValue)]) {
        _uiLanguage = ([rawLang integerValue] == PTUILanguagePolish) ? PTUILanguagePolish : PTUILanguageEnglish;
    }

    PT_LOAD_BOOL(d, @"spoofDeviceModel", _spoofDeviceModel);
    PT_LOAD_STR(d, @"deviceMachine", _deviceMachine);
    PT_LOAD_STR(d, @"deviceBoardModel", _deviceBoardModel);
    PT_LOAD_STR(d, @"deviceModelFamily", _deviceModelFamily);
    PT_LOAD_BOOL(d, @"spoofMetalGPU", _spoofMetalGPU);
    PT_LOAD_STR(d, @"metalGPUName", _metalGPUName);

    PT_LOAD_BOOL(d, @"spoofIOSVersion", _spoofIOSVersion);
    PT_LOAD_STR(d, @"iosVersion", _iosVersion);
    PT_LOAD_STR(d, @"darwinKernelRelease", _darwinKernelRelease);

    PT_LOAD_BOOL(d, @"spoofBuildNumber", _spoofBuildNumber);
    PT_LOAD_STR(d, @"iosBuildNumber", _iosBuildNumber);

    PT_LOAD_BOOL(d, @"spoofDeviceName", _spoofDeviceName);
    PT_LOAD_STR(d, @"deviceName", _deviceName);

    PT_LOAD_BOOL(d, @"spoofDiskTotal", _spoofDiskTotal);
    PT_LOAD_U64(d, @"diskTotalBytes", _diskTotalBytes);
    PT_LOAD_BOOL(d, @"spoofDiskFree", _spoofDiskFree);
    PT_LOAD_U64(d, @"diskFreeBytes", _diskFreeBytes);

    PT_LOAD_BOOL(d, @"spoofRAM", _spoofRAM);
    PT_LOAD_U64(d, @"ramBytes", _ramBytes);
    PT_LOAD_BOOL(d, @"spoofCPUCores", _spoofCPUCores);
    PT_LOAD_INT(d, @"cpuCores", _cpuCores);

    PT_LOAD_BOOL(d, @"spoofSensors", _spoofSensors);
    PT_LOAD_BOOL(d, @"sensorAccelerometerAvailable", _sensorAccelerometerAvailable);
    PT_LOAD_BOOL(d, @"sensorGyroAvailable", _sensorGyroAvailable);
    PT_LOAD_BOOL(d, @"sensorMagnetometerAvailable", _sensorMagnetometerAvailable);
    PT_LOAD_BOOL(d, @"sensorDeviceMotionAvailable", _sensorDeviceMotionAvailable);
    PT_LOAD_BOOL(d, @"sensorBarometerAvailable", _sensorBarometerAvailable);
    PT_LOAD_BOOL(d, @"sensorPedometerAvailable", _sensorPedometerAvailable);
    PT_LOAD_BOOL(d, @"sensorHeadingAvailable", _sensorHeadingAvailable);
    PT_LOAD_BOOL(d, @"sensorNFCAvailable", _sensorNFCAvailable);
    PT_LOAD_INT(d, @"sensorBiometryType", _sensorBiometryType);
    PT_LOAD_BOOL(d, @"blockMotionSensorDataUpdates", _blockMotionSensorDataUpdates);

    PT_LOAD_BOOL(d, @"spoofUptime", _spoofUptime);
    if (d[@"customUptimeBaseSeconds"]) {
        PT_LOAD_DBL(d, @"customUptimeBaseSeconds", _customUptimeBaseSeconds);
        int64_t now = time(NULL);
        _uptimeReferenceEpoch = now;
        PT_LOAD_I64(d, @"uptimeReferenceEpoch", _uptimeReferenceEpoch);
        if (_uptimeReferenceEpoch <= 0 || _uptimeReferenceEpoch > now) _uptimeReferenceEpoch = now;
        // Po restarcie odtwórz czas od utworzenia profilu. W procesie używaj zegara monotonicznego.
        _uptimeAnchor = pt_raw_monotonic_seconds() - (now - _uptimeReferenceEpoch);
    }
    PT_LOAD_BOOL(d, @"hookClockGettimeUptime", _hookClockGettimeUptime);

    PT_LOAD_BOOL(d, @"spoofFileTimestamps", _spoofFileTimestamps);
    PT_LOAD_I64(d, @"fileTimestampEpoch", _fileTimestampEpoch);
    PT_LOAD_BOOL(d, @"spoofSystemPathsTimestampsOnly", _spoofSystemPathsTimestampsOnly);

    PT_LOAD_BOOL(d, @"spoofThermalState", _spoofThermalState);
    PT_LOAD_INT(d, @"thermalState", _thermalState);

    PT_LOAD_BOOL(d, @"spoofBatteryLevel", _spoofBatteryLevel);
    PT_LOAD_FLT(d, @"batteryLevel", _batteryLevel);
    PT_LOAD_BOOL(d, @"spoofBatteryState", _spoofBatteryState);
    PT_LOAD_INT(d, @"batteryState", _batteryState);

    PT_LOAD_BOOL(d, @"spoofScreenResolution", _spoofScreenResolution);
    PT_LOAD_DBL(d, @"screenNativeWidthPx", _screenNativeWidthPx);
    PT_LOAD_DBL(d, @"screenNativeHeightPx", _screenNativeHeightPx);
    PT_LOAD_DBL(d, @"screenScale", _screenScale);
    PT_LOAD_BOOL(d, @"spoofLogicalScreenBounds", _spoofLogicalScreenBounds);

    PT_LOAD_BOOL(d, @"spoofRefreshRate", _spoofRefreshRate);
    PT_LOAD_INT(d, @"maximumFramesPerSecond", _maximumFramesPerSecond);

    PT_LOAD_BOOL(d, @"spoofAccessibility", _spoofAccessibility);
    PT_LOAD_BOOL(d, @"accVoiceOverRunning", _accVoiceOverRunning);
    PT_LOAD_BOOL(d, @"accBoldTextEnabled", _accBoldTextEnabled);
    PT_LOAD_BOOL(d, @"accReduceMotionEnabled", _accReduceMotionEnabled);
    PT_LOAD_BOOL(d, @"accReduceTransparencyEnabled", _accReduceTransparencyEnabled);
    PT_LOAD_BOOL(d, @"accDarkerSystemColorsEnabled", _accDarkerSystemColorsEnabled);
    PT_LOAD_BOOL(d, @"accInvertColorsEnabled", _accInvertColorsEnabled);
    PT_LOAD_BOOL(d, @"accMonoAudioEnabled", _accMonoAudioEnabled);
    PT_LOAD_BOOL(d, @"accClosedCaptioningEnabled", _accClosedCaptioningEnabled);
    PT_LOAD_BOOL(d, @"accGuidedAccessEnabled", _accGuidedAccessEnabled);
    PT_LOAD_BOOL(d, @"accSwitchControlRunning", _accSwitchControlRunning);
    PT_LOAD_BOOL(d, @"accShakeToUndoEnabled", _accShakeToUndoEnabled);
    PT_LOAD_BOOL(d, @"accAssistiveTouchRunning", _accAssistiveTouchRunning);
    PT_LOAD_BOOL(d, @"accDifferentiateWithoutColor", _accDifferentiateWithoutColor);
    PT_LOAD_STR(d, @"accContentSizeCategory", _accContentSizeCategory);

    PT_LOAD_BOOL(d, @"spoofDarkMode", _spoofDarkMode);
    PT_LOAD_INT(d, @"userInterfaceStyle", _userInterfaceStyle);

    PT_LOAD_BOOL(d, @"spoofPreferredLanguages", _spoofPreferredLanguages);
    PT_LOAD_ARR(d, @"preferredLanguages", _preferredLanguages);
    PT_LOAD_BOOL(d, @"spoofRegion", _spoofRegion);
    PT_LOAD_STR(d, @"regionCode", _regionCode);
    PT_LOAD_BOOL(d, @"spoofLocale", _spoofLocale);
    PT_LOAD_STR(d, @"localeIdentifier", _localeIdentifier);
    PT_LOAD_BOOL(d, @"spoofTimeZone", _spoofTimeZone);
    PT_LOAD_STR(d, @"timeZoneIdentifier", _timeZoneIdentifier);
    PT_LOAD_BOOL(d, @"spoof24HourFormat", _spoof24HourFormat);
    PT_LOAD_BOOL(d, @"use24HourFormat", _use24HourFormat);
    PT_LOAD_BOOL(d, @"spoofCalendar", _spoofCalendar);
    PT_LOAD_STR(d, @"calendarIdentifier", _calendarIdentifier);
    PT_LOAD_BOOL(d, @"spoofMeasurementSystem", _spoofMeasurementSystem);
    PT_LOAD_STR(d, @"measurementSystem", _measurementSystem);
    PT_LOAD_BOOL(d, @"usesMetricSystem", _usesMetricSystem);
    PT_LOAD_BOOL(d, @"spoofActiveKeyboards", _spoofActiveKeyboards);
    PT_LOAD_ARR(d, @"activeKeyboards", _activeKeyboards);
    PT_LOAD_BOOL(d, @"spoofCurrentKeyboardLanguage", _spoofCurrentKeyboardLanguage);
    PT_LOAD_STR(d, @"currentKeyboardLanguage", _currentKeyboardLanguage);
    if (![_regionCode isEqualToString:@"PL"] || ![_localeIdentifier isEqualToString:@"pl_PL"] ||
        ![_timeZoneIdentifier isEqualToString:@"Europe/Warsaw"]) {
        [self applyPolishRegion];
    }

    PT_LOAD_BOOL(d, @"spoofIDFV", _spoofIDFV);
    PT_LOAD_STR(d, @"idfvString", _idfvString);
    PT_LOAD_BOOL(d, @"spoofIDFA", _spoofIDFA);
    PT_LOAD_STR(d, @"idfaString", _idfaString);
    PT_LOAD_INT(d, @"attAuthorizationStatus", _attAuthorizationStatus);
    PT_LOAD_BOOL(d, @"spoofFirebaseID", _spoofFirebaseID);
    PT_LOAD_STR(d, @"firebaseInstallationID", _firebaseInstallationID);
    PT_LOAD_STR(d, @"firebaseAppInstanceID", _firebaseAppInstanceID);

    PT_LOAD_BOOL(d, @"spoofCoreTelephony", _spoofCoreTelephony);
    // MNC nie rozróżnia marek tej samej sieci. Nowy format przechowuje wariant SIM.
    NSString *key = nil, *brand = nil, *mnc = self.mobileNetworkCode;
    NSString *radio = self.radioAccessTechnology;
    PT_LOAD_STR(d, @"simProfileID", key);
    PT_LOAD_STR(d, @"carrierName", brand);
    PT_LOAD_STR(d, @"mobileNetworkCode", mnc);
    PT_LOAD_STR(d, @"radioAccessTechnology", radio);
    const PTSIM *sim = pt_sim_by_key(key.UTF8String);
    if (!sim && (!d[@"mobileCountryCode"] || [d[@"mobileCountryCode"] isEqual:@"260"])) {
        sim = (brand || d[@"mobileNetworkCode"]) ? pt_legacy_sim(brand.UTF8String, mnc.UTF8String)
                                                : pt_sim_by_key(self.simProfileID.UTF8String);
    }
    [self selectSIMProfile:sim ? @(sim->key) : @"play"
                     use5G:sim && [radio isEqualToString:@"CTRadioAccessTechnologyNRNSA"]];

    PT_LOAD_BOOL(d, @"hideVPNAndProxyInterfaces", _hideVPNAndProxyInterfaces);
    PT_LOAD_BOOL(d, @"spoofLocalLANIP", _spoofLocalLANIP);
    PT_LOAD_STR(d, @"customLocalLANIP", _customLocalLANIP);
    PT_LOAD_BOOL(d, @"blockWiFiSSIDAccess", _blockWiFiSSIDAccess);
    PT_LOAD_BOOL(d, @"enableStealthMode", _enableStealthMode);
    PT_LOAD_BOOL(d, @"spoofBrightnessAndAudio", _spoofBrightnessAndAudio);
    PT_LOAD_FLT(d, @"customScreenBrightness", _customScreenBrightness);
    PT_LOAD_FLT(d, @"customAudioOutputVolume", _customAudioOutputVolume);
    PT_LOAD_BOOL(d, @"blockDeviceCheckAndAppAttest", _blockDeviceCheckAndAppAttest);

    PT_LOAD_BOOL(d, @"isolateUserDefaultsSuites", _isolateUserDefaultsSuites);
    PT_LOAD_BOOL(d, @"isolateKeychainNamespace", _isolateKeychainNamespace);
    PT_LOAD_STR(d, @"keychainNamespaceId", _keychainNamespaceId);
    PT_LOAD_INT(d, @"webkitIsolationMode", _webkitIsolationMode);
    PT_LOAD_STR(d, @"webkitDataStoreUUID", _webkitDataStoreUUID);
    PT_LOAD_BOOL(d, @"injectWebKitJSSpoofer", _injectWebKitJSSpoofer);
    PT_LOAD_BOOL(d, @"privateWebAuthentication", _privateWebAuthentication);
    PT_LOAD_BOOL(d, @"isolateHTTPCookies", _isolateHTTPCookies);
    PT_LOAD_BOOL(d, @"isolateHTTPURLCache", _isolateHTTPURLCache);
    PT_LOAD_BOOL(d, @"isolateFilesystemAndAppGroups", _isolateFilesystemAndAppGroups);
    PT_LOAD_BOOL(d, @"isolateAnalyticsSDKIDs", _isolateAnalyticsSDKIDs);
    PT_LOAD_INT(d, @"pasteboardMode", _pasteboardMode);

    if (![d[@"containerIdentifier"] isEqual:_guestID]) {
        // Kopia katalogu / import profilu z innego kontenera nie przejmuje sesji.
        if (d[@"containerIdentifier"]) [self rotateAllIdentifiersAndNamespaces];
        else {
            _keychainNamespaceId = originalNamespace;
            _webkitDataStoreUUID = originalStore;
        }
    }
    if (!_keychainNamespaceId.length || [_keychainNamespaceId containsString:@"/"] ||
        [_keychainNamespaceId containsString:@"]"]) _keychainNamespaceId = [PTConfig generateRandomHex:12];
    if (![[NSUUID alloc] initWithUUIDString:_webkitDataStoreUUID]) _webkitDataStoreUUID = NSUUID.UUID.UUIDString;
    if (_screenScale < 1.0) _screenScale = 3.0;
    if (_cpuCores < 1) _cpuCores = 6;
}

- (nullable NSData *)exportJSONData:(NSError * _Nullable * _Nullable)error {
    NSDictionary *dict = [self toDictionary];
    return [NSJSONSerialization dataWithJSONObject:dict
                                           options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys
                                             error:error];
}

- (nullable NSString *)exportJSONString {
    NSData *data = [self exportJSONData:nil];
    if (!data) return nil;
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

- (BOOL)importFromJSONData:(NSData *)jsonData error:(NSError * _Nullable * _Nullable)error {
    if (!jsonData || jsonData.length == 0) {
        if (error) {
            *error = [NSError errorWithDomain:@"PTConfigError" code:100 userInfo:@{
                NSLocalizedDescriptionKey: PTLCfg(self, @"Empty JSON file.", @"Pusty plik JSON.")
            }];
        }
        return NO;
    }
    id obj = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:error];
    if (![obj isKindOfClass:[NSDictionary class]]) {
        if (error && !*error) {
            *error = [NSError errorWithDomain:@"PTConfigError" code:101 userInfo:@{
                NSLocalizedDescriptionKey: PTLCfg(self, @"Invalid JSON format (expected a dictionary).", @"Nieprawidłowy format JSON (oczekiwano słownika).")
            }];
        }
        return NO;
    }
    for (NSString *key in @[@"preferredLanguages", @"activeKeyboards"]) {
        if (obj[key] && !pt_valid_string_list(obj[key])) {
            if (error) *error = [NSError errorWithDomain:@"PTConfigError" code:102 userInfo:@{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:PTLCfg(self, @"Invalid string list in field %@.", @"Niepoprawna lista tekstów w polu %@."), key]}];
            return NO;
        }
    }
    [self applyDictionary:(NSDictionary *)obj];
    return [self saveToContainerDisk:error];
}

- (void)loadFromContainerDisk {
    if (![self ownsPath:self.profilePath]) return;
    NSError *readError = nil;
    NSData *data = [NSData dataWithContentsOfFile:self.profilePath options:0 error:&readError];
    if (!data) {
        if (readError.code != NSFileReadNoSuchFileError) return;
        // Plik w LC_HOME_PATH mógł należeć do dowolnego gościa. Nie kopiuj go.
        if ([PTConfig isRunningInLiveContainer]) {
            PTConfig *profile = [self randomizedProfile];
            if (profile) [self applyDictionary:profile.toDictionary];
        }
        [self saveToContainerDisk:nil];
        return;
    }
    NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if ([obj isKindOfClass:[NSDictionary class]]) {
        [self applyDictionary:obj];
        if (![obj[@"containerIdentifier"] isEqual:_guestID]) [self saveToContainerDisk:nil];
    }
}

- (BOOL)saveToContainerDisk:(NSError * _Nullable * _Nullable)error {
    if (![self ownsPath:self.profilePath]) {
        if (error) *error = [NSError errorWithDomain:@"PTConfigError" code:103 userInfo:@{
            NSLocalizedDescriptionKey: PTLCfg(self, @"Container changed or its path could not be verified.", @"Kontener zmienił się lub nie można potwierdzić jego ścieżki.")}];
        return NO;
    }
    NSString *dir = self.profilePath.stringByDeletingLastPathComponent;
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:dir]) {
        if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:error]) {
            return NO;
        }
    }
    NSData *data = [self exportJSONData:error];
    if (!data) return NO;

    BOOL ok = [data writeToFile:self.profilePath options:NSDataWritingAtomic error:error];
    if (ok) {
        // UWAGA: Nigdy nie wywołujemy setenv("TZ", ...) w wielowątkowym procesie iOS (powoduje wyścig z getenv() i crash w libsystem_c)!
        // Zamiast tego przechwytujemy bezpośrednio localtime/localtime_r oraz getenv("TZ").
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:PTConfigDidChangeNotification object:self];
        });
    }
    return ok;
}

@end

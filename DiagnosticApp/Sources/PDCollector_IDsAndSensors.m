#import "PDCollector.h"
#import "PDLocalization.h"

#import <AVFoundation/AVFoundation.h>
#import <AdSupport/AdSupport.h>
#import <AppTrackingTransparency/AppTrackingTransparency.h>
#import <CFNetwork/CFNetwork.h>
#import <CoreLocation/CoreLocation.h>
#import <CoreMotion/CoreMotion.h>
#import <CoreTelephony/CTCarrier.h>
#import <CoreTelephony/CTTelephonyNetworkInfo.h>
#import <DeviceCheck/DeviceCheck.h>
#import <LocalAuthentication/LocalAuthentication.h>
#import <Security/Security.h>
#import <SystemConfiguration/CaptiveNetwork.h>
#import <UIKit/UIKit.h>

#include <arpa/inet.h>
#include <ifaddrs.h>
#include <mach-o/dyld.h>
#include <netinet/in.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

void PDCollectIdentifiersSensorsAndNetProbes(NSMutableArray<PDProbeEntry *> *out) {
    NSString *catSensors = PDL(@"5. Sensors, Identifiers, Telephony & Network", @"5. Sensory, Identyfikatory, Telefonia i Sieć");

    // --- 9. DOSTĘPNOŚĆ SENSORÓW ---
    CMMotionManager *cmm = [[CMMotionManager alloc] init];
    [out addObject:[PDProbeEntry entryWithId:@"sensors.coremotion.imu"
                                    category:catSensors
                               parameterName:PDL(@"Sensor Availability (IMU)", @"Dostępność sensorów (IMU)")
                                 apiCallName:@"CMMotionManager (Accel / Gyro / Mag / DeviceMotion)"
                                    rawValue:[NSString stringWithFormat:@"Accel=%d, Gyro=%d, Mag=%d, DevMotion=%d",
                                              cmm.isAccelerometerAvailable,
                                              cmm.isGyroAvailable,
                                              cmm.isMagnetometerAvailable,
                                              cmm.isDeviceMotionAvailable]]];

    [out addObject:[PDProbeEntry entryWithId:@"sensors.altimeter_pedometer_heading"
                                    category:catSensors
                               parameterName:PDL(@"Sensor Availability (Baro/Steps/Compass)", @"Dostępność sensorów (Baro/Kroki/Kompas)")
                                 apiCallName:@"CMAltimeter / CMPedometer / CLLocationManager.heading"
                                    rawValue:[NSString stringWithFormat:@"Altimeter=%d, StepCount=%d, Heading=%d",
                                              [CMAltimeter isRelativeAltitudeAvailable],
                                              [CMPedometer isStepCountingAvailable],
                                              [CLLocationManager headingAvailable]]]];

    LAContext *laCtx = [[LAContext alloc] init];
    NSError *laErr = nil;
    BOOL canBio = [laCtx canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:&laErr];
    NSString *bioName = (laCtx.biometryType == LABiometryTypeFaceID) ? @"FaceID" :
                        ((laCtx.biometryType == LABiometryTypeTouchID) ? @"TouchID" : @"None");
    [out addObject:[PDProbeEntry entryWithId:@"sensors.localauth.biometry"
                                    category:catSensors
                               parameterName:PDL(@"Biometry Sensor", @"Sensor Biometrii")
                                 apiCallName:@"LAContext.canEvaluatePolicy & biometryType"
                                    rawValue:[NSString stringWithFormat:@"type=%@ (canEvaluate=%d)", bioName, canBio]]];

    // --- 28. IDFV ---
    NSUUID *idfv = [[UIDevice currentDevice] identifierForVendor];
    [out addObject:[PDProbeEntry entryWithId:@"id.uidevice.idfv"
                                    category:catSensors
                               parameterName:@"IDFV"
                                 apiCallName:@"-[UIDevice identifierForVendor]"
                                    rawValue:idfv ? idfv.UUIDString : @"(nil)"]];

    // --- 29. IDFA & ATT ---
    NSUUID *idfa = [[ASIdentifierManager sharedManager] advertisingIdentifier];
    BOOL adTrack = [[ASIdentifierManager sharedManager] isAdvertisingTrackingEnabled];
    ATTrackingManagerAuthorizationStatus attSt = [ATTrackingManager trackingAuthorizationStatus];
    [out addObject:[PDProbeEntry entryWithId:@"id.adsupport.idfa_att"
                                    category:catSensors
                               parameterName:PDL(@"IDFA & ATT Status", @"IDFA & Status ATT")
                                 apiCallName:@"ASIdentifierManager.advertisingIdentifier + ATTrackingManager"
                                    rawValue:[NSString stringWithFormat:@"%@ | ATT=%lu | trackingEnabled=%d",
                                              idfa.UUIDString, (unsigned long)attSt, adTrack]]];

    // --- 30. FIREBASE INSTALLATION ID (Rzeczywisty odczyt jeśli SDK obecne lub inspekcja tylko-do-odczytu magazynów Firebase) ---
    Class firCls = NSClassFromString(@"FIRInstallations");
    NSString *firDir = [[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/Google/FIRInstallations"] stringByStandardizingPath];
    BOOL hasFirDir = [[NSFileManager defaultManager] fileExistsAtPath:firDir];
    NSDictionary *firKeychainQuery = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: @"com.firebase.FIRInstallations.installations",
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne,
        (__bridge id)kSecReturnAttributes: @YES
    };
    CFTypeRef firKcRes = NULL;
    OSStatus firKcSt = SecItemCopyMatching((__bridge CFDictionaryRef)firKeychainQuery, &firKcRes);
    if (firKcRes) CFRelease(firKcRes);

    [out addObject:[PDProbeEntry entryWithId:@"id.firebase.inspection"
                                    category:catSensors
                               parameterName:PDL(@"Firebase Installation ID (State)", @"Firebase Installation ID (Stan)")
                                 apiCallName:@"FIRInstallations class / Keychain / AppSupport"
                                    rawValue:[NSString stringWithFormat:@"SDKLoaded=%@ | KeychainEntry=%@ | DiskDir=%@",
                                              firCls ? @"YES" : PDL(@"NO (clean diagnostic app)", @"NO ( czysta app diagnostyczna )"),
                                              (firKcSt == errSecSuccess) ? @"FOUND" : @"NONE",
                                              hasFirDir ? @"FOUND" : @"NONE"]]];

    // --- 31. CORETELEPHONY ---
    CTTelephonyNetworkInfo *telInfo = [[CTTelephonyNetworkInfo alloc] init];
    NSDictionary<NSString *, CTCarrier *> *providers = telInfo.serviceSubscriberCellularProviders;
    NSMutableArray<NSString *> *provDescs = [NSMutableArray array];
    for (NSString *k in providers) {
        CTCarrier *c = providers[k];
        [provDescs addObject:[NSString stringWithFormat:@"%@: name=%@, mcc=%@, mnc=%@, iso=%@, voip=%d",
                              k, c.carrierName, c.mobileCountryCode, c.mobileNetworkCode, c.isoCountryCode, c.allowsVOIP]];
    }
    [out addObject:[PDProbeEntry entryWithId:@"tel.ctnetwork.serviceProviders"
                                    category:catSensors
                               parameterName:@"CoreTelephony (Providers)"
                                 apiCallName:@"-[CTTelephonyNetworkInfo serviceSubscriberCellularProviders]"
                                    rawValue:(provDescs.count > 0) ? [provDescs componentsJoinedByString:@" ; "] : PDL(@"(no SIM cards / empty dictionary)", @"(brak kart SIM / pusty słownik)")]];

    CTCarrier *legacyCarrier = telInfo.subscriberCellularProvider;
    [out addObject:[PDProbeEntry entryWithId:@"tel.ctnetwork.legacyProvider"
                                    category:catSensors
                               parameterName:@"CoreTelephony (Legacy Carrier)"
                                 apiCallName:@"-[CTTelephonyNetworkInfo subscriberCellularProvider]"
                                    rawValue:legacyCarrier ? [NSString stringWithFormat:@"name=%@, mcc=%@, mnc=%@, iso=%@",
                                                              legacyCarrier.carrierName,
                                                              legacyCarrier.mobileCountryCode,
                                                              legacyCarrier.mobileNetworkCode,
                                                              legacyCarrier.isoCountryCode] : @"(nil)"]];

    NSDictionary<NSString *, NSString *> *radios = telInfo.serviceCurrentRadioAccessTechnology;
    NSString *dataLine = telInfo.dataServiceIdentifier;
    CTCarrier *dataCarrier = dataLine ? providers[dataLine] : nil;
    NSString *dataRadio = dataLine ? radios[dataLine] : nil;
    [out addObject:[PDProbeEntry entryWithId:@"tel.ctnetwork.dataSIM"
                                    category:catSensors
                               parameterName:PDL(@"Cellular Data SIM", @"SIM do transmisji danych")
                                 apiCallName:@"dataServiceIdentifier / CTCarrier / RAT"
                                    rawValue:[NSString stringWithFormat:@"%@ · %@-%@ · %@ · %@",
                                              dataCarrier.carrierName ?: @"—", dataCarrier.mobileCountryCode ?: @"—",
                                              dataCarrier.mobileNetworkCode ?: @"—", dataCarrier.isoCountryCode ?: @"—",
                                              dataRadio ?: @"—"]]];
    [out addObject:[PDProbeEntry entryWithId:@"tel.ctnetwork.radioTech"
                                    category:catSensors
                               parameterName:PDL(@"CoreTelephony (Radio Technology)", @"CoreTelephony (Technologia Radiowa)")
                                 apiCallName:@"serviceCurrentRadioAccessTechnology / currentRAT"
                                    rawValue:[NSString stringWithFormat:@"service=%@ | current=%@",
                                              dataRadio ?: (radios.count == 1 ? radios.allValues.firstObject : @"(nil)"),
                                              telInfo.currentRadioAccessTechnology ?: @"(nil)"]]];

    // --- DODATKOWE WEKTORY FINGERPRINTINGU: SIEĆ, VPN/PROXY, STEALTH, AUDIO, DEVICECHECK ---
    struct ifaddrs *ifap = NULL;
    NSMutableSet<NSString *> *ifNames = [NSMutableSet set];
    NSString *en0IPv4 = PDL(@"(none)", @"(brak)");
    if (getifaddrs(&ifap) == 0 && ifap != NULL) {
        for (struct ifaddrs *cur = ifap; cur != NULL; cur = cur->ifa_next) {
            if (cur->ifa_name) {
                NSString *ifn = [NSString stringWithUTF8String:cur->ifa_name];
                if (ifn) [ifNames addObject:ifn];
                if (strcmp(cur->ifa_name, "en0") == 0 && cur->ifa_addr && cur->ifa_addr->sa_family == AF_INET) {
                    char ipStr[INET_ADDRSTRLEN] = {0};
                    struct sockaddr_in *sin = (struct sockaddr_in *)cur->ifa_addr;
                    if (inet_ntop(AF_INET, &sin->sin_addr, ipStr, sizeof(ipStr))) {
                        en0IPv4 = [NSString stringWithUTF8String:ipStr];
                    }
                }
            }
        }
        freeifaddrs(ifap);
    }
    NSArray *sortedIfs = [[ifNames allObjects] sortedArrayUsingSelector:@selector(compare:)];
    [out addObject:[PDProbeEntry entryWithId:@"net.c.getifaddrs"
                                    category:catSensors
                               parameterName:PDL(@"Network Interfaces & LAN IP", @"Interfejsy sieciowe i LAN IP")
                                 apiCallName:PDL(@"getifaddrs() (en0 IPv4 + interface list)", @"getifaddrs() (en0 IPv4 + lista interfejsów)")
                                    rawValue:[NSString stringWithFormat:@"en0=%@ | ifs=[%@]", en0IPv4, [sortedIfs componentsJoinedByString:@","]]]];

    CFDictionaryRef proxyRef = CFNetworkCopySystemProxySettings();
    NSDictionary *proxyDict = (__bridge_transfer NSDictionary *)proxyRef;
    NSDictionary *scoped = proxyDict[@"__SCOPED__"];
    [out addObject:[PDProbeEntry entryWithId:@"net.cfnetwork.proxy"
                                    category:catSensors
                               parameterName:PDL(@"System Proxy / Scoped VPN", @"Systemowe Proxy / Scoped VPN")
                                 apiCallName:@"CFNetworkCopySystemProxySettings()"
                                    rawValue:[NSString stringWithFormat:@"HTTPEnable=%@ | scoped=[%@]",
                                              proxyDict[@"HTTPEnable"] ?: @"0",
                                              [scoped isKindOfClass:[NSDictionary class]] ? [scoped.allKeys componentsJoinedByString:@","] : @""]]];

    CFDictionaryRef wifiInfo = CNCopyCurrentNetworkInfo(CFSTR("en0"));
    NSDictionary *nsWifi = (__bridge_transfer NSDictionary *)wifiInfo;
    [out addObject:[PDProbeEntry entryWithId:@"net.captive.wifi_ssid"
                                    category:catSensors
                               parameterName:@"Wi-Fi SSID/BSSID"
                                 apiCallName:@"CNCopyCurrentNetworkInfo(\"en0\")"
                                    rawValue:nsWifi ? [NSString stringWithFormat:@"SSID=%@", nsWifi[@"SSID"]] : PDL(@"(nil / restricted)", @"(nil / zablokowane)")]];

    // Środowisko LiveContainer i obrazy dyld (detekcja Stealth Mode)
    const char *lcEnvC = getenv("LC_HOME_PATH");
    NSString *lcEnvObjC = [NSProcessInfo processInfo].environment[@"LC_HOME_PATH"];
    [out addObject:[PDProbeEntry entryWithId:@"stealth.env.lc_home_path"
                                    category:catSensors
                               parameterName:PDL(@"LiveContainer Env Var Visibility", @"Widoczność zmiennych LiveContainer")
                                 apiCallName:@"getenv(\"LC_HOME_PATH\") & NSProcessInfo.environment"
                                    rawValue:[NSString stringWithFormat:@"getenv=%@ | NSProcessInfo=%@",
                                              lcEnvC ? PDL(@"VISIBLE", @"WIDOCZNE") : PDL(@"HIDDEN (NULL)", @"UKRYTE (NULL)"),
                                              lcEnvObjC ? PDL(@"VISIBLE", @"WIDOCZNE") : PDL(@"HIDDEN (nil)", @"UKRYTE (nil)")]]];

    uint32_t imgCount = _dyld_image_count();
    NSMutableArray<NSString *> *detectedCustomDylibs = [NSMutableArray array];
    for (uint32_t i = 0; i < imgCount; i++) {
        const char *nm = _dyld_get_image_name(i);
        if (!nm) continue;
        if (strstr(nm, "Tweak") != NULL ||
            strstr(nm, "Substrate") != NULL ||
            strstr(nm, "LiveContainerShared") != NULL ||
            strstr(nm, "PrivacyToolkit") != NULL ||
            strstr(nm, "litehook") != NULL) {
            NSString *base = [[NSString stringWithUTF8String:nm] lastPathComponent];
            if (base) [detectedCustomDylibs addObject:base];
        }
    }
    [out addObject:[PDProbeEntry entryWithId:@"stealth.dyld.injected_images"
                                    category:catSensors
                               parameterName:PDL(@"Injected Library Visibility", @"Widoczność wstrzykniętych bibliotek")
                                 apiCallName:@"_dyld_get_image_name(0..count)"
                                    rawValue:(detectedCustomDylibs.count > 0)
                                              ? [NSString stringWithFormat:PDL(@"Detected: [%@]", @"Wykryto: [%@]"), [detectedCustomDylibs componentsJoinedByString:@", "]]
                                              : PDL(@"No visible external libraries (0)", @"Brak widocznych bibliotek zewnętrznych (0)")]];

    // DeviceCheck & Audio Output Volume
    [out addObject:[PDProbeEntry entryWithId:@"extra.devicecheck_audio"
                                    category:catSensors
                               parameterName:PDL(@"DeviceCheck & Audio Volume", @"DeviceCheck & Głośność Audio")
                                 apiCallName:@"DCDevice.isSupported & AVAudioSession.outputVolume"
                                    rawValue:[NSString stringWithFormat:@"DCDevice.isSupported=%@ | outputVolume=%.4f",
                                              [DCDevice currentDevice].isSupported ? @"YES" : @"NO",
                                              [AVAudioSession sharedInstance].outputVolume]]];
}

#pragma clang diagnostic pop

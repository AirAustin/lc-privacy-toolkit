#import "PTHooks.h"
#import "PTConfig.h"
#import "PTHookEngine.h"

#import <AdSupport/AdSupport.h>
#import <AppTrackingTransparency/AppTrackingTransparency.h>
#import <CoreLocation/CoreLocation.h>
#import <CoreMotion/CoreMotion.h>
#import <CoreTelephony/CTCarrier.h>
#import <CoreTelephony/CTTelephonyNetworkInfo.h>
#import <DeviceCheck/DeviceCheck.h>
#import <LocalAuthentication/LocalAuthentication.h>
#import <UIKit/UIKit.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// ============================================================================
// 28. IDFV (UIDevice identifierForVendor)
// ============================================================================

static IMP orig_UIDevice_identifierForVendor = NULL;
static NSUUID *hook_UIDevice_identifierForVendor(UIDevice *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofIDFV && cfg.idfvString.length > 0) {
        NSUUID *u = [[NSUUID alloc] initWithUUIDString:cfg.idfvString];
        if (u) return u;
    }
    return ((NSUUID *(*)(UIDevice *, SEL))orig_UIDevice_identifierForVendor)(self, _cmd);
}

// ============================================================================
// 29. IDFA (ASIdentifierManager & ATTrackingManager)
// ============================================================================

static IMP orig_ASIM_advertisingIdentifier = NULL;
static NSUUID *hook_ASIM_advertisingIdentifier(ASIdentifierManager *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofIDFA && cfg.idfaString.length > 0) {
        NSUUID *u = [[NSUUID alloc] initWithUUIDString:cfg.idfaString];
        if (u) return u;
        return [[NSUUID alloc] initWithUUIDString:@"00000000-0000-0000-0000-000000000000"];
    }
    return ((NSUUID *(*)(ASIdentifierManager *, SEL))orig_ASIM_advertisingIdentifier)(self, _cmd);
}

static IMP orig_ASIM_isAdvertisingTrackingEnabled = NULL;
static BOOL hook_ASIM_isAdvertisingTrackingEnabled(ASIdentifierManager *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofIDFA) {
        BOOL nonZero = ![cfg.idfaString isEqualToString:@"00000000-0000-0000-0000-000000000000"];
        return (cfg.attAuthorizationStatus == 3 && nonZero);
    }
    return ((BOOL (*)(ASIdentifierManager *, SEL))orig_ASIM_isAdvertisingTrackingEnabled)(self, _cmd);
}

static IMP orig_ATT_trackingAuthorizationStatus = NULL;
static NSUInteger hook_ATT_trackingAuthorizationStatus(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofIDFA) {
        return (NSUInteger)cfg.attAuthorizationStatus;
    }
    return ((NSUInteger (*)(id, SEL))orig_ATT_trackingAuthorizationStatus)(self, _cmd);
}

static IMP orig_ATT_requestTrackingAuth = NULL;
static void hook_ATT_requestTrackingAuth(id self, SEL _cmd, void (^completion)(NSUInteger status)) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofIDFA) {
        NSUInteger st = (NSUInteger)cfg.attAuthorizationStatus;
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(st);
            });
        }
        return;
    }
    ((void (*)(id, SEL, void (^)(NSUInteger)))orig_ATT_requestTrackingAuth)(self, _cmd, completion);
}

// ============================================================================
// 30. FIREBASE INSTALLATION ID (FIRInstallations & FIRAnalytics)
// ============================================================================

typedef void (^PTFIRInstallationIDHandler)(NSString * _Nullable identifier, NSError * _Nullable error);

static IMP orig_FIRInstallations_installationID = NULL;
static void hook_FIRInstallations_installationID(id self, SEL _cmd, PTFIRInstallationIDHandler completion) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofFirebaseID && cfg.firebaseInstallationID.length > 0) {
        NSString *fid = [cfg.firebaseInstallationID copy];
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(fid, nil);
            });
        }
        return;
    }
    if (orig_FIRInstallations_installationID) {
        ((void (*)(id, SEL, PTFIRInstallationIDHandler))orig_FIRInstallations_installationID)(self, _cmd, completion);
    }
}

static IMP orig_FIRAnalytics_appInstanceID = NULL;
static NSString *hook_FIRAnalytics_appInstanceID(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofFirebaseID && cfg.firebaseAppInstanceID.length > 0) {
        return cfg.firebaseAppInstanceID;
    }
    return orig_FIRAnalytics_appInstanceID ? ((NSString *(*)(id, SEL))orig_FIRAnalytics_appInstanceID)(self, _cmd) : nil;
}

// ============================================================================
// 31. CORETELEPHONY (CTCarrier & CTTelephonyNetworkInfo)
// ============================================================================

// SDK aplikacji, nie biblioteki PT ani wersja iOS wybrana w profilu.
// W LiveContainer pakiet gościa może różnić się od pliku wykonywalnego hosta.
static BOOL pt_static_carrier_fields(void) {
    static BOOL masked;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if ([NSProcessInfo.processInfo isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion){16,4,0}]) {
            NSString *sdk = [NSBundle mainBundle].infoDictionary[@"DTSDKName"];
            if ([sdk isKindOfClass:NSString.class] && [sdk hasPrefix:@"iphoneos"] && sdk.length > 8) {
                masked = [[sdk substringFromIndex:8] compare:@"16.4" options:NSNumericSearch] != NSOrderedAscending;
                return;
            }
            // Ręcznie budowane IPA nie zawsze mają DTSDKName.
            masked = YES;
            const struct mach_header_64 *mh = (const void *)_dyld_get_image_header(0);
            if (!mh || mh->magic != MH_MAGIC_64) return;
            const uint8_t *ptr = (const uint8_t *)(mh + 1);
            size_t left = mh->sizeofcmds;
            for (uint32_t i = 0; i < mh->ncmds && left >= sizeof(struct load_command); ++i) {
                const struct load_command *cmd = (const void *)ptr;
                if (cmd->cmdsize < sizeof(*cmd) || cmd->cmdsize > left) return;
                if (cmd->cmd == LC_BUILD_VERSION && cmd->cmdsize >= sizeof(struct build_version_command)) {
                    const struct build_version_command *build = (const void *)ptr;
                    masked = build->sdk == 0 || build->sdk >= 0x00100400;
                    return;
                }
                if (cmd->cmd == LC_VERSION_MIN_IPHONEOS) {
                    masked = NO;
                    return;
                }
                ptr += cmd->cmdsize;
                left -= cmd->cmdsize;
            }
        }
    });
    return masked;
}

@interface PTSyntheticCarrier : CTCarrier
@end

// Zachowaj wybraną kartę w profilu. Stałe dotyczą tylko przestarzałego CTCarrier.
// Nie zmieniaj globalnie getterów obiektów CTCarrier utworzonych przez system.
@implementation PTSyntheticCarrier
- (NSString *)carrierName {
    return pt_static_carrier_fields() ? @"--" : [PTConfig sharedConfig].carrierName;
}
- (NSString *)mobileCountryCode {
    return pt_static_carrier_fields() ? @"65535" : [PTConfig sharedConfig].mobileCountryCode;
}
- (NSString *)mobileNetworkCode {
    return pt_static_carrier_fields() ? @"65535" : [PTConfig sharedConfig].mobileNetworkCode;
}
- (NSString *)isoCountryCode {
    return pt_static_carrier_fields() ? @"--" : [PTConfig sharedConfig].carrierISOCountryCode;
}
- (BOOL)allowsVOIP {
    return pt_static_carrier_fields() || [PTConfig sharedConfig].carrierAllowsVOIP;
}
@end

static NSString * const kPTSimServiceKey = @"0000000100000001";

static IMP orig_CTNet_serviceProviders = NULL;
static NSDictionary<NSString *, CTCarrier *> *hook_CTNet_serviceProviders(CTTelephonyNetworkInfo *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofCoreTelephony) {
        return @{ kPTSimServiceKey: [[PTSyntheticCarrier alloc] init] };
    }
    return ((NSDictionary *(*)(CTTelephonyNetworkInfo *, SEL))orig_CTNet_serviceProviders)(self, _cmd);
}

static IMP orig_CTNet_subscriberProvider = NULL;
static CTCarrier *hook_CTNet_subscriberProvider(CTTelephonyNetworkInfo *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofCoreTelephony) {
        return [[PTSyntheticCarrier alloc] init];
    }
    return ((CTCarrier *(*)(CTTelephonyNetworkInfo *, SEL))orig_CTNet_subscriberProvider)(self, _cmd);
}

static NSString *pt_radio_technology(PTConfig *cfg) {
    return [cfg.radioAccessTechnology isEqualToString:@"CTRadioAccessTechnologyNRNSA"]
        ? CTRadioAccessTechnologyNRNSA : CTRadioAccessTechnologyLTE;
}

static IMP orig_CTNet_serviceRadio = NULL;
static NSDictionary<NSString *, NSString *> *hook_CTNet_serviceRadio(CTTelephonyNetworkInfo *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofCoreTelephony && cfg.radioAccessTechnology.length > 0) {
        return @{ kPTSimServiceKey: pt_radio_technology(cfg) };
    }
    return ((NSDictionary *(*)(CTTelephonyNetworkInfo *, SEL))orig_CTNet_serviceRadio)(self, _cmd);
}

static IMP orig_CTNet_currentRadio = NULL;
static NSString *hook_CTNet_currentRadio(CTTelephonyNetworkInfo *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofCoreTelephony && cfg.radioAccessTechnology.length > 0) {
        return pt_radio_technology(cfg);
    }
    return ((NSString *(*)(CTTelephonyNetworkInfo *, SEL))orig_CTNet_currentRadio)(self, _cmd);
}

static IMP orig_CTNet_dataServiceId = NULL;
static NSString *hook_CTNet_dataServiceId(CTTelephonyNetworkInfo *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofCoreTelephony) {
        return kPTSimServiceKey;
    }
    return ((NSString *(*)(CTTelephonyNetworkInfo *, SEL))orig_CTNet_dataServiceId)(self, _cmd);
}

// ============================================================================
// 9. DOSTĘPNOŚĆ SENSORÓW (CoreMotion, CoreLocation, CoreNFC, LocalAuthentication)
// ============================================================================

#define PT_SENSOR_HOOK_INST(Label, ClsType, PropName) \
static IMP orig_##Label = NULL; \
static BOOL hook_##Label(ClsType *self, SEL _cmd) { \
    PTConfig *cfg = [PTConfig sharedConfig]; \
    if (cfg.tweakEnabled && cfg.spoofSensors) return cfg.PropName; \
    return ((BOOL (*)(ClsType *, SEL))orig_##Label)(self, _cmd); \
}

#define PT_SENSOR_HOOK_CLS(Label, PropName) \
static IMP orig_##Label = NULL; \
static BOOL hook_##Label(id self, SEL _cmd) { \
    PTConfig *cfg = [PTConfig sharedConfig]; \
    if (cfg.tweakEnabled && cfg.spoofSensors) return cfg.PropName; \
    return ((BOOL (*)(id, SEL))orig_##Label)(self, _cmd); \
}

PT_SENSOR_HOOK_INST(CM_accel, CMMotionManager, sensorAccelerometerAvailable)
PT_SENSOR_HOOK_INST(CM_gyro, CMMotionManager, sensorGyroAvailable)
PT_SENSOR_HOOK_INST(CM_mag, CMMotionManager, sensorMagnetometerAvailable)
PT_SENSOR_HOOK_INST(CM_devMotion, CMMotionManager, sensorDeviceMotionAvailable)

PT_SENSOR_HOOK_CLS(CMAlt_relAlt, sensorBarometerAvailable)
PT_SENSOR_HOOK_CLS(CMPed_steps, sensorPedometerAvailable)
PT_SENSOR_HOOK_CLS(CMPed_dist, sensorPedometerAvailable)
PT_SENSOR_HOOK_CLS(CMPed_floor, sensorPedometerAvailable)
PT_SENSOR_HOOK_CLS(CL_heading, sensorHeadingAvailable)
PT_SENSOR_HOOK_CLS(NFC_reading, sensorNFCAvailable)

// Blokada strumienia danych z żyroskopu/akcelerometru (ochrona przed fingerprintingiem mikrodrgań)
static IMP orig_CM_startAccelQueue = NULL;
static void hook_CM_startAccelQueue(CMMotionManager *self, SEL _cmd, NSOperationQueue *q, CMAccelerometerHandler h) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofSensors && (!cfg.sensorAccelerometerAvailable || cfg.blockMotionSensorDataUpdates)) return;
    ((void (*)(CMMotionManager *, SEL, NSOperationQueue *, CMAccelerometerHandler))orig_CM_startAccelQueue)(self, _cmd, q, h);
}

static IMP orig_CM_startGyroQueue = NULL;
static void hook_CM_startGyroQueue(CMMotionManager *self, SEL _cmd, NSOperationQueue *q, CMGyroHandler h) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofSensors && (!cfg.sensorGyroAvailable || cfg.blockMotionSensorDataUpdates)) return;
    ((void (*)(CMMotionManager *, SEL, NSOperationQueue *, CMGyroHandler))orig_CM_startGyroQueue)(self, _cmd, q, h);
}

static IMP orig_CM_startDevMotionQueue = NULL;
static void hook_CM_startDevMotionQueue(CMMotionManager *self, SEL _cmd, NSOperationQueue *q, CMDeviceMotionHandler h) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofSensors && (!cfg.sensorDeviceMotionAvailable || cfg.blockMotionSensorDataUpdates)) return;
    ((void (*)(CMMotionManager *, SEL, NSOperationQueue *, CMDeviceMotionHandler))orig_CM_startDevMotionQueue)(self, _cmd, q, h);
}

// LocalAuthentication (TouchID / FaceID sensor availability)
static IMP orig_LAContext_biometryType = NULL;
static LABiometryType hook_LAContext_biometryType(LAContext *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofSensors) {
        if (cfg.sensorBiometryType == 1) return LABiometryTypeTouchID;
        if (cfg.sensorBiometryType == 2) return LABiometryTypeFaceID;
        return LABiometryTypeNone;
    }
    return ((LABiometryType (*)(LAContext *, SEL))orig_LAContext_biometryType)(self, _cmd);
}

static IMP orig_LAContext_canEvaluatePolicy = NULL;
static BOOL hook_LAContext_canEvaluatePolicy(LAContext *self, SEL _cmd, LAPolicy policy, NSError **error) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofSensors && policy == LAPolicyDeviceOwnerAuthenticationWithBiometrics) {
        if (cfg.sensorBiometryType == 0) {
            if (error) {
                *error = [NSError errorWithDomain:LAErrorDomain code:LAErrorBiometryNotAvailable userInfo:nil];
            }
            return NO;
        }
        return YES;
    }
    return ((BOOL (*)(LAContext *, SEL, LAPolicy, NSError **))orig_LAContext_canEvaluatePolicy)(self, _cmd, policy, error);
}

// ============================================================================
// BONUS: DEVICECHECK & APPATTEST GUARD
// ============================================================================

static IMP orig_DCDevice_isSupported = NULL;
static BOOL hook_DCDevice_isSupported(DCDevice *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.blockDeviceCheckAndAppAttest) {
        return NO;
    }
    return ((BOOL (*)(DCDevice *, SEL))orig_DCDevice_isSupported)(self, _cmd);
}

static IMP orig_DCDevice_generateToken = NULL;
static void hook_DCDevice_generateToken(DCDevice *self, SEL _cmd, void (^completion)(NSData * _Nullable token, NSError * _Nullable error)) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.blockDeviceCheckAndAppAttest) {
        if (completion) {
            NSError *err = [NSError errorWithDomain:DCErrorDomain code:DCErrorFeatureUnsupported userInfo:nil];
            completion(nil, err);
        }
        return;
    }
    ((void (*)(DCDevice *, SEL, void (^)(NSData *, NSError *)))orig_DCDevice_generateToken)(self, _cmd, completion);
}

static IMP orig_DCAppAttest_isSupported = NULL;
static BOOL hook_DCAppAttest_isSupported(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.blockDeviceCheckAndAppAttest) {
        return NO;
    }
    return ((BOOL (*)(id, SEL))orig_DCAppAttest_isSupported)(self, _cmd);
}

void PTInstallIdentifiersAndTelephonyHooks(void) {
    // IDFV
    PTHookInstanceMethod([UIDevice class], @selector(identifierForVendor), (IMP)hook_UIDevice_identifierForVendor, &orig_UIDevice_identifierForVendor);

    // IDFA & ATT
    PTWhenClassLoaded("ASIdentifierManager", ^(Class cls) {
        PTHookInstanceMethod(cls, @selector(advertisingIdentifier), (IMP)hook_ASIM_advertisingIdentifier, &orig_ASIM_advertisingIdentifier);
        PTHookInstanceMethod(cls, @selector(isAdvertisingTrackingEnabled), (IMP)hook_ASIM_isAdvertisingTrackingEnabled, &orig_ASIM_isAdvertisingTrackingEnabled);
    });
    PTWhenClassLoaded("ATTrackingManager", ^(Class cls) {
        PTHookClassMethod(cls, @selector(trackingAuthorizationStatus), (IMP)hook_ATT_trackingAuthorizationStatus, &orig_ATT_trackingAuthorizationStatus);
        PTHookClassMethod(cls, @selector(requestTrackingAuthorizationWithCompletionHandler:), (IMP)hook_ATT_requestTrackingAuth, &orig_ATT_requestTrackingAuth);
    });

    // Firebase SDK (dynamicznie gdy obecne w aplikacji-gościu)
    PTWhenClassLoaded("FIRInstallations", ^(Class cls) {
        PTHookInstanceMethod(cls, NSSelectorFromString(@"installationIDWithCompletion:"), (IMP)hook_FIRInstallations_installationID, &orig_FIRInstallations_installationID);
    });
    PTWhenClassLoaded("FIRAnalytics", ^(Class cls) {
        PTHookClassMethod(cls, NSSelectorFromString(@"appInstanceID"), (IMP)hook_FIRAnalytics_appInstanceID, &orig_FIRAnalytics_appInstanceID);
    });

    // CoreTelephony
    PTWhenClassLoaded("CTTelephonyNetworkInfo", ^(Class cls) {
        PTHookInstanceMethod(cls, @selector(serviceSubscriberCellularProviders), (IMP)hook_CTNet_serviceProviders, &orig_CTNet_serviceProviders);
        PTHookInstanceMethod(cls, @selector(subscriberCellularProvider), (IMP)hook_CTNet_subscriberProvider, &orig_CTNet_subscriberProvider);
        PTHookInstanceMethod(cls, @selector(serviceCurrentRadioAccessTechnology), (IMP)hook_CTNet_serviceRadio, &orig_CTNet_serviceRadio);
        PTHookInstanceMethod(cls, @selector(currentRadioAccessTechnology), (IMP)hook_CTNet_currentRadio, &orig_CTNet_currentRadio);
        if ([cls instancesRespondToSelector:@selector(dataServiceIdentifier)]) {
            PTHookInstanceMethod(cls, @selector(dataServiceIdentifier), (IMP)hook_CTNet_dataServiceId, &orig_CTNet_dataServiceId);
        }
    });

    // Sensory
    PTWhenClassLoaded("CMMotionManager", ^(Class cls) {
        PTHookInstanceMethod(cls, @selector(isAccelerometerAvailable), (IMP)hook_CM_accel, &orig_CM_accel);
        PTHookInstanceMethod(cls, @selector(isGyroAvailable), (IMP)hook_CM_gyro, &orig_CM_gyro);
        PTHookInstanceMethod(cls, @selector(isMagnetometerAvailable), (IMP)hook_CM_mag, &orig_CM_mag);
        PTHookInstanceMethod(cls, @selector(isDeviceMotionAvailable), (IMP)hook_CM_devMotion, &orig_CM_devMotion);
        PTHookInstanceMethod(cls, @selector(startAccelerometerUpdatesToQueue:withHandler:), (IMP)hook_CM_startAccelQueue, &orig_CM_startAccelQueue);
        PTHookInstanceMethod(cls, @selector(startGyroUpdatesToQueue:withHandler:), (IMP)hook_CM_startGyroQueue, &orig_CM_startGyroQueue);
        PTHookInstanceMethod(cls, @selector(startDeviceMotionUpdatesToQueue:withHandler:), (IMP)hook_CM_startDevMotionQueue, &orig_CM_startDevMotionQueue);
    });
    PTWhenClassLoaded("CMAltimeter", ^(Class cls) {
        PTHookClassMethod(cls, @selector(isRelativeAltitudeAvailable), (IMP)hook_CMAlt_relAlt, &orig_CMAlt_relAlt);
    });
    PTWhenClassLoaded("CMPedometer", ^(Class cls) {
        PTHookClassMethod(cls, @selector(isStepCountingAvailable), (IMP)hook_CMPed_steps, &orig_CMPed_steps);
        PTHookClassMethod(cls, @selector(isDistanceAvailable), (IMP)hook_CMPed_dist, &orig_CMPed_dist);
        PTHookClassMethod(cls, @selector(isFloorCountingAvailable), (IMP)hook_CMPed_floor, &orig_CMPed_floor);
    });
    PTWhenClassLoaded("CLLocationManager", ^(Class cls) {
        PTHookClassMethod(cls, @selector(headingAvailable), (IMP)hook_CL_heading, &orig_CL_heading);
    });
    PTWhenClassLoaded("NFCNDEFReaderSession", ^(Class cls) {
        PTHookClassMethod(cls, NSSelectorFromString(@"readingAvailable"), (IMP)hook_NFC_reading, &orig_NFC_reading);
    });
    PTWhenClassLoaded("LAContext", ^(Class cls) {
        PTHookInstanceMethod(cls, @selector(biometryType), (IMP)hook_LAContext_biometryType, &orig_LAContext_biometryType);
        PTHookInstanceMethod(cls, @selector(canEvaluatePolicy:error:), (IMP)hook_LAContext_canEvaluatePolicy, &orig_LAContext_canEvaluatePolicy);
    });

    // DeviceCheck / AppAttest
    PTWhenClassLoaded("DCDevice", ^(Class cls) {
        PTHookInstanceMethod(cls, @selector(isSupported), (IMP)hook_DCDevice_isSupported, &orig_DCDevice_isSupported);
        PTHookInstanceMethod(cls, @selector(generateTokenWithCompletionHandler:), (IMP)hook_DCDevice_generateToken, &orig_DCDevice_generateToken);
    });
    PTWhenClassLoaded("DCAppAttestService", ^(Class cls) {
        PTHookInstanceMethod(cls, @selector(isSupported), (IMP)hook_DCAppAttest_isSupported, &orig_DCAppAttest_isSupported);
    });
}

#pragma clang diagnostic pop

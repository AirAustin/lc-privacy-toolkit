#import "PTConfig.h"
#import "PTHookEngine.h"
#include "PTProfileCatalog.h"
#include <assert.h>

@interface PTBaseProbe : NSObject
- (int)read;
@end
@implementation PTBaseProbe
- (int)read { return 1; }
@end
@interface PTChildProbe : PTBaseProbe
@end
@implementation PTChildProbe
- (int)read { return [super read] + 1; }
@end

static int hookedRead(id object, SEL selector) {
    IMP original = PTOriginalIMP(object, selector);
    assert(original);
    return ((int (*)(id, SEL))original)(object, selector) + 10;
}

static void selectGuest(NSString *path) {
    assert([NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES
                                                   attributes:nil error:NULL]);
    assert(setenv("CFFIXED_USER_HOME", path.fileSystemRepresentation, 1) == 0);
    assert(setenv("HOME", path.fileSystemRepresentation, 1) == 0);
}

static void checkContainers(void) {
    NSString *host = [NSString stringWithUTF8String:getenv("LC_HOME_PATH")];
    NSString *a = [host stringByAppendingPathComponent:@"Documents/Data/Application/guestA"];
    NSString *b = [host stringByAppendingPathComponent:@"LiveContainer/Data/Application/guestB"];
    NSString *relative = @"Library/Application Support/PrivacyToolkit/config.json";
    NSFileManager *fm = NSFileManager.defaultManager;
    selectGuest(host);
    assert(![PTConfig.sharedConfig saveToContainerDisk:NULL]);
    selectGuest(a);
    PTConfig *first = PTConfig.sharedConfig;
    assert([first.guestID isEqual:@"guestA"] && first.privateWebAuthentication);
    assert(first.uiLanguage == PTUILanguageEnglish && [first.toDictionary[@"uiLanguage"] isEqual:@"en"]);
    assert([first.simSummary containsString:@"Network "]);
    first.uiLanguage = PTUILanguagePolish;
    assert([first.toDictionary[@"uiLanguage"] isEqual:@"pl"] && [first.simSummary containsString:@"Sieć "]);
    assert(first.randomizedProfile.uiLanguage == PTUILanguagePolish);
    assert(first.spoofLogicalScreenBounds && first.randomizedProfile.spoofLogicalScreenBounds);
    first.spoofLogicalScreenBounds = NO;
    assert(!first.randomizedProfile.spoofLogicalScreenBounds);
    assert(!first.accGuidedAccessEnabled);
    first.accGuidedAccessEnabled = YES;
    assert(!first.randomizedProfile.accGuidedAccessEnabled && first.accGuidedAccessEnabled);
    assert([fm fileExistsAtPath:[a stringByAppendingPathComponent:relative]]);
    first.privateWebAuthentication = NO;
    assert(!first.randomizedProfile.privateWebAuthentication);
    assert([first saveToContainerDisk:NULL]);
    NSData *before = [NSData dataWithContentsOfFile:PTConfig.configFilePath];
    assert(before.length);
    NSString *link = [a stringByAppendingPathComponent:@"tmp"];
    assert([fm createSymbolicLinkAtPath:link withDestinationPath:host error:NULL]);
    assert(![first ownsPath:link] && ![first ownsPath:[link stringByAppendingPathComponent:@"file"]]);
    selectGuest(b);
    PTConfig *second = PTConfig.sharedConfig;
    assert([second.guestID isEqual:@"guestB"] && second.privateWebAuthentication);
    assert(second.uiLanguage == PTUILanguageEnglish);
    assert(second.spoofLogicalScreenBounds);
    assert(!second.accGuidedAccessEnabled);
    assert(![first activateProfileWithError:NULL] && ![first saveToContainerDisk:NULL]);
    assert(![first.idfvString isEqual:second.idfvString]);
    assert(![first.firebaseInstallationID isEqual:second.firebaseInstallationID]);
    assert(![first.keychainNamespaceId isEqual:second.keychainNamespaceId]);
    assert(![first.webkitDataStoreUUID isEqual:second.webkitDataStoreUUID]);
    assert([second importFromJSONData:before error:NULL]);
    assert(![first.keychainNamespaceId isEqual:second.keychainNamespaceId]);
    assert(![first.webkitDataStoreUUID isEqual:second.webkitDataStoreUUID]);
    [second rotateAllIdentifiersAndNamespaces];
    assert([second saveToContainerDisk:NULL]);
    selectGuest(a);
    [PTConfig refreshContainerIfNeeded];
    PTConfig *again = PTConfig.sharedConfig;
    assert(!again.spoofLogicalScreenBounds);
    assert([again.toDictionary isEqual:first.toDictionary]);
    assert([before isEqual:[NSData dataWithContentsOfFile:PTConfig.configFilePath]]);
    assert(![fm fileExistsAtPath:[host stringByAppendingPathComponent:relative]]);
}

int main(void) {
    @autoreleasepool {
        assert(getenv("LC_HOME_PATH"));
        checkContainers();
        PTChildProbe *probe = [PTChildProbe new];
        PTHookClassClusterInstanceMethods(PTBaseProbe.class, probe, @selector(read), (IMP)hookedRead);
        PTHookClassClusterInstanceMethods(PTBaseProbe.class, [PTBaseProbe new], @selector(read), (IMP)hookedRead);
        assert([probe read] == 12);

        PTConfig *old = [PTConfig sharedConfig];
        PTConfig *manual = [PTConfig new];
        manual.spoofLogicalScreenBounds = NO;
        manual.uiLanguage = PTUILanguagePolish;
        [manual resetToDefaults];
        assert(manual.spoofLogicalScreenBounds && manual.uiLanguage == PTUILanguageEnglish);
        [manual applyNaturalStealthPreset];
        assert(manual.isNaturalStealthPresetActive && manual.tweakEnabled && manual.enableStealthMode);
        assert(!manual.showFloatingButton && !manual.spoofDeviceModel && !manual.spoofIOSVersion && !manual.injectWebKitJSSpoofer);
        [manual resetToDefaults];
        assert(!manual.isNaturalStealthPresetActive);
        for (unsigned i = 0; i < PT_COUNT(ptDevices); ++i) {
            const PTDevice *d = &ptDevices[i];
            [manual selectSIMProfile:@"play" use5G:YES];
            [manual applyHardwarePresetNamed:@(d->key)];
            assert([manual.deviceMachine isEqual:@(d->machine)]);
            assert([manual.kernelTarget isEqual:@(d->target)]);
            if (!d->supports5G) assert([manual.radioAccessTechnology isEqual:@"CTRadioAccessTechnologyLTE"]);
            [manual selectSIMProfile:@"play" use5G:YES];
            assert([manual.radioAccessTechnology isEqual:@"CTRadioAccessTechnologyNRNSA"] == d->supports5G);
            for (int j = 0; j < (int)PT_COUNT(ptSystems); j++) {
                BOOL allowed = j >= d->firstSystem && ptSystems[j].release + 7200 <= time(NULL);
                assert([manual applyCatalogSystem:@(ptSystems[j].version)] == allowed);
                if (!allowed) continue;
                assert([manual.iosBuildNumber isEqual:@(ptSystems[j].build)]);
                assert([manual.darwinKernelRelease isEqual:@(ptSystems[j].darwin)]);
            }
        }
        old.tweakEnabled = NO;
        old.spoofDeviceModel = NO;
        old.spoofRefreshRate = NO;
        old.regionCode = @"XX";
        old.spoofCoreTelephony = NO;
        old.activeKeyboards = @[@"old"];
        old.sensorGyroAvailable = NO;
        old.attAuthorizationStatus = 3;
        old.idfaString = [NSUUID UUID].UUIDString;
        old.pasteboardMode = PTPasteboardModeBlocked;
        for (int i = 0; i < 1000; i++) @autoreleasepool {
            PTConfig *p = [old randomizedProfile];
            assert(p && [PTConfig sharedConfig] == old && !p.tweakEnabled);
            assert(!p.accGuidedAccessEnabled);
            assert(p.pasteboardMode == PTPasteboardModeBlocked);
            const PTDevice *d = pt_device_for_machine(p.deviceMachine.UTF8String);
            assert(d && p.spoofDeviceModel && p.spoofRefreshRate && p.spoofSensors && p.sensorGyroAvailable);
            assert(p.sensorBiometryType == d->biometry && p.maximumFramesPerSecond == d->hz);
            assert(p.logicalScreenWidth == d->pointsW && p.logicalScreenHeight == d->pointsH);
            assert(p.ramBytes == ((uint64_t)d->ramGiB << 30) && p.cpuCores == d->cores);
            assert([p.deviceBoardModel isEqualToString:@(d->board)] && [p.metalGPUName containsString:@(d->chip)]);
            BOOL compatible = NO;
            for (unsigned j = d->firstSystem; j < PT_COUNT(ptSystems); j++) {
                const PTSystem *os = &ptSystems[j];
                compatible |= [p.iosVersion isEqualToString:@(os->version)] &&
                    [p.iosBuildNumber isEqualToString:@(os->build)] &&
                    [p.darwinKernelRelease isEqualToString:@(os->darwin)];
            }
            assert(compatible);
            assert([p.regionCode isEqualToString:@"PL"] && [p.localeIdentifier isEqualToString:@"pl_PL"]);
            assert([p.mobileCountryCode isEqualToString:@"260"] && [p.carrierISOCountryCode isEqualToString:@"pl"]);
            const PTSIM *sim = pt_sim_by_key(p.simProfileID.UTF8String);
            assert(sim && [p.carrierName isEqualToString:@(sim->brand)] && p.spoofCoreTelephony);
            assert([p.mobileNetworkCode isEqual:@(sim->homeMNC)]);
            assert([p.networkOperatorName isEqual:@(ptNetworks[sim->host].name)]);
            assert([p.networkOperatorMCC isEqual:@"260"]);
            assert([p.networkOperatorMNC isEqual:@(ptNetworks[sim->host].mnc)]);
            assert((d->supports5G && sim->allow5G) || [p.radioAccessTechnology isEqual:@"CTRadioAccessTechnologyLTE"]);
            assert([p.radioAccessTechnology isEqual:@"CTRadioAccessTechnologyLTE"] ||
                   [p.radioAccessTechnology isEqual:@"CTRadioAccessTechnologyNRNSA"]);
            assert([p.timeZoneIdentifier isEqualToString:@"Europe/Warsaw"]);
            assert(p.use24HourFormat && p.usesMetricSystem && [p.currentKeyboardLanguage isEqual:@"pl-PL"]);
            assert([p.currentKeyboardLanguage isEqualToString:p.preferredLanguages.firstObject]);
            assert([p.activeKeyboards.firstObject hasPrefix:p.localeIdentifier]);
            assert(p.attAuthorizationStatus == 2 && [p.idfaString isEqualToString:@"00000000-0000-0000-0000-000000000000"]);
            assert(p.firebaseInstallationID.length == 22 && p.firebaseAppInstanceID.length == 32);
            assert(![old.idfvString isEqual:p.idfvString] && ![old.keychainNamespaceId isEqual:p.keychainNamespaceId]);
            assert(![old.webkitDataStoreUUID isEqual:p.webkitDataStoreUUID]);
        }
        PTConfig *selected = [old randomizedProfile];
        NSString *previewID = selected.simProfileID;
        NSString *previewRadio = selected.radioAccessTechnology;
        assert([selected activateProfileWithError:NULL] && [PTConfig sharedConfig] == selected);
        PTConfig *reloaded = [PTConfig new];
        [reloaded loadFromContainerDisk];
        assert([reloaded.simProfileID isEqual:previewID] && [reloaded.radioAccessTechnology isEqual:previewRadio]);
        assert([[selected toDictionary] isEqual:[reloaded toDictionary]]);
        NSData *malformed = [@"{\"activeKeyboards\":[null]}" dataUsingEncoding:NSUTF8StringEncoding];
        assert(![reloaded importFromJSONData:malformed error:NULL]);
        assert([[selected toDictionary] isEqual:[reloaded toDictionary]]);
        NSDictionary *foreign = @{@"regionCode": @"US", @"mobileCountryCode": @"310",
                                  @"mobileNetworkCode": @"410", @"carrierName": @"AT&T",
                                  @"telephonyUseiOS16RedactedMode": @YES};
        NSData *json = [NSJSONSerialization dataWithJSONObject:foreign options:0 error:NULL];
        assert([reloaded importFromJSONData:json error:NULL]);
        assert([reloaded.regionCode isEqual:@"PL"] && [reloaded.carrierName isEqual:@"Play"]);
        assert([reloaded.mobileNetworkCode isEqual:@"06"] && [reloaded.mobileCountryCode isEqual:@"260"]);
        assert([reloaded.idfvString isEqual:selected.idfvString]);
        assert(![reloaded toDictionary][@"telephonyUseiOS16RedactedMode"]);
        for (unsigned i = 0; i < PT_COUNT(ptSIMs); ++i) {
            [reloaded selectSIMProfile:@(ptSIMs[i].key) use5G:YES];
            NSData *saved = [reloaded exportJSONData:NULL];
            PTConfig *copy = [PTConfig new];
            assert([copy importFromJSONData:saved error:NULL]);
            assert([[copy toDictionary] isEqual:[reloaded toDictionary]]);
        }
    }
    return 0;
}

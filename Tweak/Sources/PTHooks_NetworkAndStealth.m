#import "PTHooks.h"
#import "PTConfig.h"
#import "PTHookEngine.h"

#import <AVFoundation/AVFoundation.h>
#import <CFNetwork/CFNetwork.h>
#import <SystemConfiguration/CaptiveNetwork.h>
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <mach-o/dyld.h>
#include <netinet/in.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// ============================================================================
// 1. SIEĆ LOKALNA I UKRYWANIE VPN / TUNELI: getifaddrs, CFNetworkProxy, Wi-Fi
// ============================================================================

static bool pt_is_vpn_interface_name(const char *ifa_name) {
    if (!ifa_name) return false;
    return (strncmp(ifa_name, "utun", 4) == 0 ||
            strncmp(ifa_name, "ipsec", 5) == 0 ||
            strncmp(ifa_name, "ppp", 3) == 0 ||
            strncmp(ifa_name, "tap", 3) == 0 ||
            strncmp(ifa_name, "tun", 3) == 0 ||
            strncmp(ifa_name, "wg", 2) == 0);
}

static int (*orig_getifaddrs)(struct ifaddrs **) = NULL;
static int hook_getifaddrs(struct ifaddrs **ifap) {
    int ret = orig_getifaddrs(ifap);
    if (ret != 0 || !ifap || !(*ifap) || !PTEnterHookGuard()) {
        return ret;
    }

    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && (cfg.hideVPNAndProxyInterfaces || cfg.spoofLocalLANIP)) {
        struct in_addr fake_ip;
        bool has_valid_fake_ip = false;
        if (cfg.spoofLocalLANIP && cfg.customLocalLANIP.length > 0) {
            has_valid_fake_ip = (inet_pton(AF_INET, cfg.customLocalLANIP.UTF8String, &fake_ip) == 1);
        }

        // UWAGA: W Darwin/BSD freeifaddrs(head) wywołuje free(head) na jednym ciągłym bloku pamięci!
        // Nigdy nie zmieniamy wskaźnika *ifap (pierwszym węzłem jest lo0) i nie wywołujemy free() na środkowych węzłach.
        struct ifaddrs *prev = *ifap;
        struct ifaddrs *cur = prev->ifa_next;
        while (cur != NULL) {
            if (cfg.hideVPNAndProxyInterfaces && pt_is_vpn_interface_name(cur->ifa_name)) {
                prev->ifa_next = cur->ifa_next;
                cur = prev->ifa_next;
                continue;
            }
            if (has_valid_fake_ip && cur->ifa_name && strcmp(cur->ifa_name, "en0") == 0 &&
                cur->ifa_addr && cur->ifa_addr->sa_family == AF_INET) {
                struct sockaddr_in *sin = (struct sockaddr_in *)cur->ifa_addr;
                sin->sin_addr = fake_ip;
            }
            prev = cur;
            cur = cur->ifa_next;
        }
    }

    PTLeaveHookGuard();
    return ret;
}

static CFDictionaryRef (*orig_CFNetworkCopySystemProxySettings)(void) = NULL;
static CFDictionaryRef hook_CFNetworkCopySystemProxySettings(void) {
    CFDictionaryRef orig = orig_CFNetworkCopySystemProxySettings ? orig_CFNetworkCopySystemProxySettings() : NULL;
    if (!orig || !PTEnterHookGuard()) return orig;

    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.hideVPNAndProxyInterfaces) {
        NSDictionary *nsOrig = (__bridge_transfer NSDictionary *)orig;
        NSMutableDictionary *clean = [NSMutableDictionary dictionary];
        clean[@"ExceptionsList"] = @[@"*.local", @"169.254/16"];
        clean[@"FTPPassive"] = @1;

        NSDictionary *scoped = nsOrig[@"__SCOPED__"];
        if ([scoped isKindOfClass:[NSDictionary class]]) {
            NSMutableDictionary *cleanScoped = [NSMutableDictionary dictionary];
            for (NSString *ifName in scoped) {
                if (!pt_is_vpn_interface_name(ifName.UTF8String)) {
                    cleanScoped[ifName] = @{
                        @"ExceptionsList": @[@"*.local", @"169.254/16"],
                        @"FTPPassive": @1
                    };
                }
            }
            clean[@"__SCOPED__"] = cleanScoped;
        }
        PTLeaveHookGuard();
        return (__bridge_retained CFDictionaryRef)[clean copy];
    }

    PTLeaveHookGuard();
    return orig;
}

static CFDictionaryRef (*orig_CNCopyCurrentNetworkInfo)(CFStringRef) = NULL;
static CFDictionaryRef hook_CNCopyCurrentNetworkInfo(CFStringRef interfaceName) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.blockWiFiSSIDAccess) {
        return NULL;
    }
    return orig_CNCopyCurrentNetworkInfo ? orig_CNCopyCurrentNetworkInfo(interfaceName) : NULL;
}

// ============================================================================
// 2. STEALTH MODE: Ukrywanie zmiennych LiveContainer oraz wstrzykniętych .dylib
// ============================================================================

static bool pt_is_hidden_env_var(const char *name) {
    if (!name) return false;
    return (strncmp(name, "LC_", 3) == 0 ||
            strcmp(name, "DYLD_INSERT_LIBRARIES") == 0 ||
            strcmp(name, "MSSafeMode") == 0 ||
            strcmp(name, "_MSSafeMode") == 0);
}

static char *pt_interned_tz_cstring(NSString *tz) {
    static NSMutableDictionary<NSString *, NSValue *> *sInterned = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sInterned = [NSMutableDictionary dictionary];
    });
    if (!tz || tz.length == 0) return NULL;
    @synchronized (sInterned) {
        NSValue *v = sInterned[tz];
        if (v) return (char *)[v pointerValue];
        char *dup = strdup(tz.UTF8String);
        if (dup) {
            sInterned[tz] = [NSValue valueWithPointer:dup];
        }
        return dup;
    }
}

static char *(*orig_getenv)(const char *) = NULL;
static char *hook_getenv(const char *name) {
    if (!name || !PTEnterHookGuard()) {
        return orig_getenv(name);
    }
    // Własne odczyty HOME w PTConfig korzystają bezpośrednio z libsystem.
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled) {
        if (cfg.enableStealthMode && pt_is_hidden_env_var(name)) {
            PTLeaveHookGuard();
            return NULL;
        }
        if (cfg.spoofTimeZone && strcmp(name, "TZ") == 0 && cfg.timeZoneIdentifier.length > 0) {
            char *tzStr = pt_interned_tz_cstring(cfg.timeZoneIdentifier);
            PTLeaveHookGuard();
            return tzStr;
        }
    }
    char *val = orig_getenv(name);
    PTLeaveHookGuard();
    return val;
}

static NSDictionary<NSString *, NSString *> *hook_NSProcessInfo_environment(NSProcessInfo *self, SEL _cmd) {
    IMP origIMP = PTOriginalIMP(self, _cmd);
    NSDictionary *orig = origIMP ? ((NSDictionary *(*)(NSProcessInfo *, SEL))origIMP)(self, _cmd) : nil;
    if (!orig) return @{};
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && (cfg.enableStealthMode || cfg.spoofTimeZone)) {
        NSMutableDictionary *clean = [NSMutableDictionary dictionaryWithCapacity:orig.count];
        for (NSString *key in orig) {
            if (cfg.enableStealthMode && pt_is_hidden_env_var(key.UTF8String)) {
                continue;
            }
            clean[key] = orig[key];
        }
        if (cfg.spoofTimeZone && cfg.timeZoneIdentifier.length > 0) {
            clean[@"TZ"] = cfg.timeZoneIdentifier;
        }
        return [clean copy];
    }
    return orig;
}

static bool pt_is_sensitive_image_path(const char *path) {
    if (!path) return false;
    return (strstr(path, "PrivacyToolkit") != NULL ||
            strstr(path, "TweakLoader") != NULL ||
            strstr(path, "CydiaSubstrate") != NULL ||
            strstr(path, "ElleKit") != NULL ||
            strstr(path, "litehook") != NULL ||
            strstr(path, "LiveContainerShared") != NULL ||
            strstr(path, "/Tweaks/") != NULL);
}

static const char *(*orig_dyld_get_image_name)(uint32_t) = NULL;
static const char *hook_dyld_get_image_name(uint32_t image_index) {
    const char *realName = orig_dyld_get_image_name ? orig_dyld_get_image_name(image_index) : NULL;
    if (!realName || !PTEnterHookGuard()) return realName;

    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.enableStealthMode && pt_is_sensitive_image_path(realName)) {
        PTLeaveHookGuard();
        return "/usr/lib/libobjc.A.dylib";
    }
    PTLeaveHookGuard();
    return realName;
}

// ============================================================================
// 3. AUDIO VOLUME ANTI-CORRELATION (AVAudioSession.outputVolume)
// ============================================================================

static IMP orig_AVAudioSession_outputVolume = NULL;
static float hook_AVAudioSession_outputVolume(AVAudioSession *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofBrightnessAndAudio) {
        return cfg.customAudioOutputVolume;
    }
    return ((float (*)(AVAudioSession *, SEL))orig_AVAudioSession_outputVolume)(self, _cmd);
}

void PTInstallNetworkAndStealthHooks(void) {
    PTRebindSymbol("getifaddrs", (void *)&getifaddrs, (void *)&hook_getifaddrs, (void **)&orig_getifaddrs);
    PTRebindSymbol("CFNetworkCopySystemProxySettings", (void *)&CFNetworkCopySystemProxySettings, (void *)&hook_CFNetworkCopySystemProxySettings, (void **)&orig_CFNetworkCopySystemProxySettings);
    PTRebindSymbol("CNCopyCurrentNetworkInfo", (void *)&CNCopyCurrentNetworkInfo, (void *)&hook_CNCopyCurrentNetworkInfo, (void **)&orig_CNCopyCurrentNetworkInfo);
    PTRebindSymbol("getenv", (void *)&getenv, (void *)&hook_getenv, (void **)&orig_getenv);
    PTRebindSymbol("_dyld_get_image_name", (void *)&_dyld_get_image_name, (void *)&hook_dyld_get_image_name, (void **)&orig_dyld_get_image_name);

    // Hookujemy zarówno NSProcessInfo, jak i konkretną podklasę klastra Swift Foundation (_NSSwiftProcessInfo na iOS 18-27+)!
    PTHookClassClusterInstanceMethods([NSProcessInfo class], [NSProcessInfo processInfo], @selector(environment), (IMP)hook_NSProcessInfo_environment);

    PTWhenClassLoaded("AVAudioSession", ^(Class cls) {
        PTHookInstanceMethod(cls, @selector(outputVolume), (IMP)hook_AVAudioSession_outputVolume, &orig_AVAudioSession_outputVolume);
    });
}

#pragma clang diagnostic pop

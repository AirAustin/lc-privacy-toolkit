#import "PTHooks.h"
#import "PTConfig.h"
#import "PTHookEngine.h"

#import <AVFoundation/AVFoundation.h>
#import <CFNetwork/CFNetwork.h>
#import <SystemConfiguration/CaptiveNetwork.h>
#include <arpa/inet.h>
#include <dlfcn.h>
#include <ifaddrs.h>
#include <mach-o/dyld.h>
#include <netinet/in.h>
#include <os/lock.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/socket.h>
#include <sys/types.h>

#ifndef PT_DENY_ATTACH
#define PT_DENY_ATTACH 31
#endif

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static _Atomic bool g_stealth_cache = true;

static inline bool pt_refresh_stealth_active(void) {
    PTConfig *cfg = [PTConfig sharedConfig];
    bool active = (cfg.tweakEnabled && cfg.enableStealthMode);
    atomic_store_explicit(&g_stealth_cache, active, memory_order_relaxed);
    return active;
}

// ============================================================================
// 0. UKRYWANIE embedded.mobileprovision (współdzielone z DeviceAndOS i Storage)
// ============================================================================

static bool pt_cpath_is_mobileprovision(const char *path) {
    if (!path || path[0] == '\0') return false;
    static const char kTarget[] = "embedded.mobileprovision";
    const size_t targetLen = sizeof(kTarget) - 1;
    size_t len = strlen(path);
    while (len > 0 && path[len - 1] == '/') {
        len--;
    }
    if (len < targetLen) return false;
    const char *tail = path + (len - targetLen);
    if (strncasecmp(tail, kTarget, targetLen) != 0) return false;
    return (len == targetLen) || (tail[-1] == '/');
}

BOOL PTShouldHideMobileProvisionPath(const char * _Nullable path) {
    if (!pt_cpath_is_mobileprovision(path)) return NO;
    return pt_refresh_stealth_active() ? YES : NO;
}

BOOL PTShouldHideMobileProvisionNSString(NSString * _Nullable path) {
    if (!path || path.length == 0) return NO;
    return PTShouldHideMobileProvisionPath(path.fileSystemRepresentation);
}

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
// 2. STEALTH MODE: Env Vars, ptrace(PT_DENY_ATTACH), Kompaktowe filtrowanie dyld
// ============================================================================

static bool pt_is_posix_locale_env_var(const char *name) {
    static const char *const kPosixLocaleVars[] = {
        "LC_ALL",
        "LC_COLLATE",
        "LC_CTYPE",
        "LC_MESSAGES",
        "LC_MONETARY",
        "LC_NUMERIC",
        "LC_TIME"
    };
    const size_t count = sizeof(kPosixLocaleVars) / sizeof(kPosixLocaleVars[0]);
    for (size_t i = 0; i < count; i++) {
        if (strcmp(name, kPosixLocaleVars[i]) == 0) {
            return true;
        }
    }
    return false;
}

static bool pt_is_hidden_env_var(const char *name) {
    if (!name || name[0] == '\0') return false;
    // Zachowaj standardowe zmienne POSIX locale (LC_ALL, LC_CTYPE, itd.)
    if (pt_is_posix_locale_env_var(name)) return false;

    static const char *const kExactHidden[] = {
        "DYLD_INSERT_LIBRARIES",
        "DYLD_LIBRARY_PATH",
        "DYLD_FRAMEWORK_PATH",
        "DYLD_PRINT_LIBRARIES",
        "DYLD_FORCE_FLAT_NAMESPACE",
        "MSSafeMode",
        "_MSSafeMode"
    };
    const size_t count = sizeof(kExactHidden) / sizeof(kExactHidden[0]);
    for (size_t i = 0; i < count; i++) {
        if (strcmp(name, kExactHidden[i]) == 0) {
            return true;
        }
    }

    return (strncmp(name, "LC_", 3) == 0 ||
            strncmp(name, "LIVECONTAINER_", 14) == 0 ||
            strncmp(name, "THEOS_", 6) == 0);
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

static int (*orig_ptrace)(int, pid_t, void *, int) = NULL;
static int hook_ptrace(int request, pid_t pid, void *addr, int data) {
    if (request == PT_DENY_ATTACH && PTEnterHookGuard()) {
        bool stealth = pt_refresh_stealth_active();
        PTLeaveHookGuard();
        if (stealth) {
            return 0;
        }
    }
    return orig_ptrace ? orig_ptrace(request, pid, addr, data) : 0;
}

// ============================================================================
// KOMPAKTOWE FILTROWANIE OBRAZÓW DYLD (bez duplikowania libobjc.A.dylib)
// ============================================================================

typedef void (*pt_dyld_add_cb_t)(const struct mach_header *mh, intptr_t vmaddr_slide);

static uint32_t (*orig_dyld_image_count)(void) = NULL;
static const char *(*orig_dyld_get_image_name)(uint32_t) = NULL;
static const struct mach_header *(*orig_dyld_get_image_header)(uint32_t) = NULL;
static intptr_t (*orig_dyld_get_image_vmaddr_slide)(uint32_t) = NULL;
static void (*orig_dyld_register_func_for_add_image)(pt_dyld_add_cb_t) = NULL;

static os_unfair_lock sDyldLock = OS_UNFAIR_LOCK_INIT;
static uint32_t *sVisibleDyldIndices = NULL;
static uint32_t sVisibleDyldCount = 0;
static uint32_t sVisibleDyldCapacity = 0;
static uint32_t sLastRealDyldCount = 0;

static pt_dyld_add_cb_t sGuestAddImageCallbacks[32];
static uint32_t sGuestAddImageCallbackCount = 0;
static bool sInternalAddCallbackRegistered = false;
static __thread bool sSuppressInternalAddReplay = false;

static bool pt_is_sensitive_image_path(const char *path) {
    if (!path || path[0] == '\0') return false;

    // Jawne ścieżki hosta LiveContainer i katalogu Tweaks (nie ukrywamy frameworków gościa w AppGroup/LiveContainer/Applications/!)
    if (strcasestr(path, "/LiveContainer.app/") != NULL ||
        strcasestr(path, "/LiveProcess.appex/") != NULL ||
        strcasestr(path, "/Tweaks/") != NULL ||
        strcasestr(path, "LiveContainerShared") != NULL ||
        strcasestr(path, "CydiaSubstrate.framework") != NULL ||
        strcasestr(path, "ElleKit.framework") != NULL) {
        return true;
    }

    const char *base = strrchr(path, '/');
    base = base ? (base + 1) : path;

    static const char *const kBlockedBaseTokens[] = {
        "LiveContainer",
        "LiveProcess",
        "PrivacyToolkit",
        "TweakLoader",
        "CydiaSubstrate",
        "Substrate",
        "Substitute",
        "ElleKit",
        "libhooker",
        "litehook",
        "fishhook",
        "Dobby",
        "Frida",
        "Shadow",
        "Choicy"
    };
    const size_t count = sizeof(kBlockedBaseTokens) / sizeof(kBlockedBaseTokens[0]);
    for (size_t i = 0; i < count; i++) {
        if (strcasestr(base, kBlockedBaseTokens[i]) != NULL) {
            return true;
        }
    }
    return false;
}

static void pt_rebuild_dyld_visible_map_locked(void) {
    uint32_t realCount = orig_dyld_image_count ? orig_dyld_image_count() : 0;
    if (sVisibleDyldIndices != NULL && realCount == sLastRealDyldCount) {
        return;
    }
    if (realCount > sVisibleDyldCapacity) {
        uint32_t newCap = realCount + 32;
        uint32_t *resized = (uint32_t *)realloc(sVisibleDyldIndices, newCap * sizeof(uint32_t));
        if (!resized) return;
        sVisibleDyldIndices = resized;
        sVisibleDyldCapacity = newCap;
    }

    uint32_t visible = 0;
    for (uint32_t i = 0; i < realCount; i++) {
        if (i == 0) {
            // Indeks 0 (główny plik wykonywalny gościa) zawsze pozostaje widoczny
            sVisibleDyldIndices[visible++] = i;
            continue;
        }
        const char *name = orig_dyld_get_image_name ? orig_dyld_get_image_name(i) : NULL;
        if (!pt_is_sensitive_image_path(name)) {
            sVisibleDyldIndices[visible++] = i;
        }
    }
    sVisibleDyldCount = visible;
    sLastRealDyldCount = realCount;
}

static bool pt_map_visible_dyld_index(uint32_t filteredIndex, uint32_t *realIndexOut) {
    os_unfair_lock_lock(&sDyldLock);
    pt_rebuild_dyld_visible_map_locked();
    bool ok = (filteredIndex < sVisibleDyldCount);
    if (ok) {
        *realIndexOut = sVisibleDyldIndices[filteredIndex];
    }
    os_unfair_lock_unlock(&sDyldLock);
    return ok;
}

static uint32_t hook_dyld_image_count(void) {
    if (!orig_dyld_image_count) return 0;
    if (!PTEnterHookGuard()) return orig_dyld_image_count();
    bool stealth = pt_refresh_stealth_active();
    PTLeaveHookGuard();
    if (!stealth) {
        return orig_dyld_image_count();
    }

    os_unfair_lock_lock(&sDyldLock);
    pt_rebuild_dyld_visible_map_locked();
    uint32_t count = sVisibleDyldCount;
    os_unfair_lock_unlock(&sDyldLock);
    return count;
}

static const char *hook_dyld_get_image_name(uint32_t image_index) {
    if (!orig_dyld_get_image_name) return NULL;
    if (!PTEnterHookGuard()) return orig_dyld_get_image_name(image_index);
    bool stealth = pt_refresh_stealth_active();
    PTLeaveHookGuard();
    if (!stealth) {
        return orig_dyld_get_image_name(image_index);
    }

    uint32_t realIdx = 0;
    if (!pt_map_visible_dyld_index(image_index, &realIdx)) {
        return NULL;
    }
    return orig_dyld_get_image_name(realIdx);
}

static const struct mach_header *hook_dyld_get_image_header(uint32_t image_index) {
    if (!orig_dyld_get_image_header) return NULL;
    if (!PTEnterHookGuard()) return orig_dyld_get_image_header(image_index);
    bool stealth = pt_refresh_stealth_active();
    PTLeaveHookGuard();
    if (!stealth) {
        return orig_dyld_get_image_header(image_index);
    }

    uint32_t realIdx = 0;
    if (!pt_map_visible_dyld_index(image_index, &realIdx)) {
        return NULL;
    }
    return orig_dyld_get_image_header(realIdx);
}

static intptr_t hook_dyld_get_image_vmaddr_slide(uint32_t image_index) {
    if (!orig_dyld_get_image_vmaddr_slide) return 0;
    if (!PTEnterHookGuard()) return orig_dyld_get_image_vmaddr_slide(image_index);
    bool stealth = pt_refresh_stealth_active();
    PTLeaveHookGuard();
    if (!stealth) {
        return orig_dyld_get_image_vmaddr_slide(image_index);
    }

    uint32_t realIdx = 0;
    if (!pt_map_visible_dyld_index(image_index, &realIdx)) {
        return 0;
    }
    return orig_dyld_get_image_vmaddr_slide(realIdx);
}

static void pt_internal_dyld_add_cb(const struct mach_header *mh, intptr_t slide) {
    if (sSuppressInternalAddReplay) return;

    // Brak wywołań ObjC pod lockiem dyld — używamy atomowej pamięci podręcznej flagi Stealth Mode.
    bool stealth = atomic_load_explicit(&g_stealth_cache, memory_order_relaxed);
    if (stealth && orig_dyld_image_count && orig_dyld_get_image_header && orig_dyld_get_image_name) {
        uint32_t realCount = orig_dyld_image_count();
        for (uint32_t i = realCount; i > 0; i--) {
            uint32_t idx = i - 1;
            if (orig_dyld_get_image_header(idx) == mh) {
                if (idx != 0 && pt_is_sensitive_image_path(orig_dyld_get_image_name(idx))) {
                    os_unfair_lock_lock(&sDyldLock);
                    sLastRealDyldCount = 0;
                    os_unfair_lock_unlock(&sDyldLock);
                    return;
                }
                break;
            }
        }
    }

    pt_dyld_add_cb_t snapshot[32];
    uint32_t cbCount = 0;
    os_unfair_lock_lock(&sDyldLock);
    sLastRealDyldCount = 0;
    cbCount = sGuestAddImageCallbackCount;
    if (cbCount > 0) {
        memcpy(snapshot, sGuestAddImageCallbacks, cbCount * sizeof(pt_dyld_add_cb_t));
    }
    os_unfair_lock_unlock(&sDyldLock);

    for (uint32_t i = 0; i < cbCount; i++) {
        snapshot[i](mh, slide);
    }
}

static void hook_dyld_register_func_for_add_image(pt_dyld_add_cb_t func) {
    if (!func || !orig_dyld_register_func_for_add_image) return;
    if (!PTEnterHookGuard()) {
        orig_dyld_register_func_for_add_image(func);
        return;
    }
    bool stealth = pt_refresh_stealth_active();
    PTLeaveHookGuard();
    if (!stealth) {
        orig_dyld_register_func_for_add_image(func);
        return;
    }

    bool needRegisterInternal = false;
    const struct mach_header **headers = NULL;
    intptr_t *slides = NULL;
    uint32_t replayCount = 0;

    os_unfair_lock_lock(&sDyldLock);
    if (!sInternalAddCallbackRegistered) {
        sInternalAddCallbackRegistered = true;
        needRegisterInternal = true;
    }
    if (sGuestAddImageCallbackCount < 32) {
        sGuestAddImageCallbacks[sGuestAddImageCallbackCount++] = func;
    }
    pt_rebuild_dyld_visible_map_locked();
    replayCount = sVisibleDyldCount;
    if (replayCount > 0 && orig_dyld_get_image_header && orig_dyld_get_image_vmaddr_slide) {
        headers = (const struct mach_header **)malloc(replayCount * sizeof(*headers));
        slides = (intptr_t *)malloc(replayCount * sizeof(*slides));
        if (headers && slides) {
            for (uint32_t i = 0; i < replayCount; i++) {
                uint32_t realIdx = sVisibleDyldIndices[i];
                headers[i] = orig_dyld_get_image_header(realIdx);
                slides[i] = orig_dyld_get_image_vmaddr_slide(realIdx);
            }
        } else {
            replayCount = 0;
        }
    }
    os_unfair_lock_unlock(&sDyldLock);

    if (needRegisterInternal) {
        sSuppressInternalAddReplay = true;
        orig_dyld_register_func_for_add_image(pt_internal_dyld_add_cb);
        sSuppressInternalAddReplay = false;
    }

    for (uint32_t i = 0; i < replayCount; i++) {
        if (headers[i]) {
            func(headers[i], slides[i]);
        }
    }
    free(headers);
    free(slides);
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
    (void)pt_refresh_stealth_active();

    PTRebindSymbol("getifaddrs", (void *)&getifaddrs, (void *)&hook_getifaddrs, (void **)&orig_getifaddrs);
    PTRebindSymbol("CFNetworkCopySystemProxySettings", (void *)&CFNetworkCopySystemProxySettings, (void *)&hook_CFNetworkCopySystemProxySettings, (void **)&orig_CFNetworkCopySystemProxySettings);
    PTRebindSymbol("CNCopyCurrentNetworkInfo", (void *)&CNCopyCurrentNetworkInfo, (void *)&hook_CNCopyCurrentNetworkInfo, (void **)&orig_CNCopyCurrentNetworkInfo);
    PTRebindSymbol("getenv", (void *)&getenv, (void *)&hook_getenv, (void **)&orig_getenv);

    void *ptraceSym = dlsym(RTLD_DEFAULT, "ptrace");
    if (ptraceSym) {
        PTRebindSymbol("ptrace", ptraceSym, (void *)&hook_ptrace, (void **)&orig_ptrace);
    }

    PTRebindSymbol("_dyld_image_count", (void *)&_dyld_image_count, (void *)&hook_dyld_image_count, (void **)&orig_dyld_image_count);
    PTRebindSymbol("_dyld_get_image_name", (void *)&_dyld_get_image_name, (void *)&hook_dyld_get_image_name, (void **)&orig_dyld_get_image_name);
    PTRebindSymbol("_dyld_get_image_header", (void *)&_dyld_get_image_header, (void *)&hook_dyld_get_image_header, (void **)&orig_dyld_get_image_header);
    PTRebindSymbol("_dyld_get_image_vmaddr_slide", (void *)&_dyld_get_image_vmaddr_slide, (void *)&hook_dyld_get_image_vmaddr_slide, (void **)&orig_dyld_get_image_vmaddr_slide);
    PTRebindSymbol("_dyld_register_func_for_add_image", (void *)&_dyld_register_func_for_add_image, (void *)&hook_dyld_register_func_for_add_image, (void **)&orig_dyld_register_func_for_add_image);

    // Hookujemy zarówno NSProcessInfo, jak i konkretną podklasę klastra Swift Foundation (_NSSwiftProcessInfo na iOS 18-27+)!
    PTHookClassClusterInstanceMethods([NSProcessInfo class], [NSProcessInfo processInfo], @selector(environment), (IMP)hook_NSProcessInfo_environment);

    PTWhenClassLoaded("AVAudioSession", ^(Class cls) {
        PTHookInstanceMethod(cls, @selector(outputVolume), (IMP)hook_AVAudioSession_outputVolume, &orig_AVAudioSession_outputVolume);
    });
}

#pragma clang diagnostic pop

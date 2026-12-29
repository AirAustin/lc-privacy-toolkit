#import "PTIsolationManager.h"
#import "PTConfig.h"
#import "PTHookEngine.h"
#import "PTHooks.h"

#import <CoreFoundation/CoreFoundation.h>
#import <Security/Security.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

// ============================================================================
// 1. IZOLACJA USERDEFAULTS & CFPREFERENCES (SUITES + KLUCZE SYSTEMOWE + SDK KEYS)
// ============================================================================

static BOOL pt_is_analytics_defaults_key(NSString *key) {
    if (!key || key.length == 0) return NO;
    static NSArray<NSString *> *prefixes = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        prefixes = @[
            @"com.google.gmp.measurement",
            @"FIRInstallations",
            @"com.firebase.",
            @"AppsFlyer",
            @"AF_SDK",
            @"com.adjust.",
            @"com.facebook.sdk",
            @"com.facebook.appevents",
            @"FBSDK",
            @"mixpanel",
            @"MP_",
            @"amplitude",
            @"com.amplitude.",
            @"bnc_",
            @"io.branch.",
            @"OneSignal",
            @"OS_PLAYER_ID",
            @"io.sentry."
        ];
    });
    for (NSString *p in prefixes) {
        if ([key hasPrefix:p]) return YES;
    }
    return NO;
}

static NSString *pt_transform_defaults_key(NSString *key, PTConfig *cfg) {
    if (!cfg.tweakEnabled || !cfg.isolateAnalyticsSDKIDs || !key) return key;
    if (pt_is_analytics_defaults_key(key)) {
        return [NSString stringWithFormat:@"pt_%@_%@_%@", cfg.guestID, cfg.keychainNamespaceId, key];
    }
    return key;
}

static id pt_intercept_global_system_pref(NSString *key, PTConfig *cfg, BOOL *intercepted) {
    *intercepted = NO;
    if (!cfg.tweakEnabled || !key) return nil;

    if (cfg.spoofPreferredLanguages && [key isEqualToString:@"AppleLanguages"]) {
        *intercepted = YES;
        return cfg.preferredLanguages;
    }
    if (cfg.spoofLocale && [key isEqualToString:@"AppleLocale"]) {
        *intercepted = YES;
        return cfg.localeIdentifier;
    }
    if (cfg.spoofActiveKeyboards &&
        ([key isEqualToString:@"AppleKeyboards"] ||
         [key isEqualToString:@"AppleKeyboardsExpanded"] ||
         [key isEqualToString:@"ApplePasscodeKeyboards"])) {
        *intercepted = YES;
        return cfg.activeKeyboards;
    }
    if (cfg.spoof24HourFormat) {
        if ([key isEqualToString:@"AppleICUForce24HourTime"]) {
            *intercepted = YES;
            return @(cfg.use24HourFormat);
        }
        if ([key isEqualToString:@"AppleICUForce12HourTime"]) {
            *intercepted = YES;
            return @(!cfg.use24HourFormat);
        }
    }
    return nil;
}

static IMP orig_NSUD_initWithSuiteName = NULL;
typedef id (*PTDefaultsInit)(NSUserDefaults * __attribute__((ns_consumed)), SEL, NSString *) NS_RETURNS_RETAINED;
static id hook_NSUD_initWithSuiteName(NSUserDefaults * __attribute__((ns_consumed)) self, SEL _cmd, NSString *suitename) NS_RETURNS_RETAINED {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.isolateUserDefaultsSuites && suitename.length > 0) {
        // Nie modyfikuj wewnętrznych suite LiveContainer, ale izoluj grupy aplikacji i SDK gościa
        if (![suitename hasPrefix:@"pt_"] && ![suitename containsString:@"LiveContainer"]) {
            NSString *isolatedSuite = [NSString stringWithFormat:@"pt_%@_%@",
                                       cfg.guestID,
                                       suitename];
            suitename = isolatedSuite;
        }
    }
    return ((PTDefaultsInit)orig_NSUD_initWithSuiteName)(self, _cmd, suitename);
}

static IMP orig_NSUD_objectForKey = NULL;
static id hook_NSUD_objectForKey(NSUserDefaults *self, SEL _cmd, NSString *defaultName) {
    PTConfig *cfg = [PTConfig sharedConfig];
    BOOL intercepted = NO;
    id sysVal = pt_intercept_global_system_pref(defaultName, cfg, &intercepted);
    if (intercepted) return sysVal;

    NSString *effectiveKey = pt_transform_defaults_key(defaultName, cfg);
    return ((id (*)(NSUserDefaults *, SEL, NSString *))orig_NSUD_objectForKey)(self, _cmd, effectiveKey);
}

static IMP orig_NSUD_setObjectForKey = NULL;
static void hook_NSUD_setObjectForKey(NSUserDefaults *self, SEL _cmd, id value, NSString *defaultName) {
    PTConfig *cfg = [PTConfig sharedConfig];
    NSString *effectiveKey = pt_transform_defaults_key(defaultName, cfg);
    ((void (*)(NSUserDefaults *, SEL, id, NSString *))orig_NSUD_setObjectForKey)(self, _cmd, value, effectiveKey);
}

static IMP orig_NSUD_removeObjectForKey = NULL;
static void hook_NSUD_removeObjectForKey(NSUserDefaults *self, SEL _cmd, NSString *defaultName) {
    PTConfig *cfg = [PTConfig sharedConfig];
    NSString *effectiveKey = pt_transform_defaults_key(defaultName, cfg);
    ((void (*)(NSUserDefaults *, SEL, NSString *))orig_NSUD_removeObjectForKey)(self, _cmd, effectiveKey);
}

static IMP orig_NSUD_dictionaryRepresentation = NULL;
static NSDictionary<NSString *, id> *hook_NSUD_dictionaryRepresentation(NSUserDefaults *self, SEL _cmd) {
    NSDictionary *orig = ((NSDictionary *(*)(NSUserDefaults *, SEL))orig_NSUD_dictionaryRepresentation)(self, _cmd);
    if (!orig) return @{};
    PTConfig *cfg = [PTConfig sharedConfig];
    if (!cfg.tweakEnabled) return orig;

    NSMutableDictionary *mut = [orig mutableCopy];
    if (cfg.isolateAnalyticsSDKIDs) {
        NSString *prefix = [NSString stringWithFormat:@"pt_%@_%@_", cfg.guestID, cfg.keychainNamespaceId];
        NSMutableDictionary *visible = [NSMutableDictionary dictionary];
        for (NSString *name in orig) {
            if ([name hasPrefix:prefix]) {
                visible[[name substringFromIndex:prefix.length]] = orig[name];
                [mut removeObjectForKey:name];
            } else if (pt_is_analytics_defaults_key(name)) {
                [mut removeObjectForKey:name];
            } else if ([name hasPrefix:@"pt_"]) {
                for (NSString *part in [name componentsSeparatedByString:@"_"]) {
                    if (pt_is_analytics_defaults_key(part)) {
                        [mut removeObjectForKey:name];
                        break;
                    }
                }
            }
        }
        [mut addEntriesFromDictionary:visible];
    }
    if (cfg.spoofPreferredLanguages && cfg.preferredLanguages.count > 0) {
        mut[@"AppleLanguages"] = cfg.preferredLanguages;
    }
    if (cfg.spoofLocale && cfg.localeIdentifier.length > 0) {
        mut[@"AppleLocale"] = cfg.localeIdentifier;
    }
    if (cfg.spoofActiveKeyboards && cfg.activeKeyboards.count > 0) {
        mut[@"AppleKeyboards"] = cfg.activeKeyboards;
        mut[@"AppleKeyboardsExpanded"] = cfg.activeKeyboards;
    }
    if (cfg.spoof24HourFormat) {
        mut[@"AppleICUForce24HourTime"] = @(cfg.use24HourFormat);
        mut[@"AppleICUForce12HourTime"] = @(!cfg.use24HourFormat);
    }
    return [mut copy];
}

static CFPropertyListRef (*orig_CFPreferencesCopyAppValue)(CFStringRef, CFStringRef) = NULL;
static CFPropertyListRef hook_CFPreferencesCopyAppValue(CFStringRef key, CFStringRef applicationID) {
    if (key && PTEnterHookGuard()) {
        PTConfig *cfg = [PTConfig sharedConfig];
        BOOL intercepted = NO;
        id sysVal = pt_intercept_global_system_pref((__bridge NSString *)key, cfg, &intercepted);
        PTLeaveHookGuard();
        if (intercepted && sysVal) {
            return (__bridge_retained CFPropertyListRef)sysVal;
        }
    }
    return orig_CFPreferencesCopyAppValue ? orig_CFPreferencesCopyAppValue(key, applicationID) : NULL;
}

static CFPropertyListRef (*orig_CFPreferencesCopyValue)(CFStringRef, CFStringRef, CFStringRef, CFStringRef) = NULL;
static CFPropertyListRef hook_CFPreferencesCopyValue(CFStringRef key, CFStringRef appID, CFStringRef user, CFStringRef host) {
    if (key && PTEnterHookGuard()) {
        PTConfig *cfg = [PTConfig sharedConfig];
        BOOL intercepted = NO;
        id sysVal = pt_intercept_global_system_pref((__bridge NSString *)key, cfg, &intercepted);
        PTLeaveHookGuard();
        if (intercepted && sysVal) {
            return (__bridge_retained CFPropertyListRef)sysVal;
        }
    }
    return orig_CFPreferencesCopyValue ? orig_CFPreferencesCopyValue(key, appID, user, host) : NULL;
}

// ============================================================================
// 2. IZOLACJA KEYCHAIN (SecItemAdd, SecItemCopyMatching, SecItemUpdate, SecItemDelete)
// ============================================================================

// Jeden klucz zakresu dla danej klasy, także gdy zapytanie pomija usługę.
// Zapytanie bez usługi dotyczy tylko wpisów bez usługi tego gościa.
// Nigdy nie przekazuj nieograniczonego zapytania o hasła do hosta.
static CFDictionaryRef pt_namespaced_sec_query(CFDictionaryRef query, NSMutableDictionary *update) {
    PTConfig *cfg = PTConfig.sharedConfig;
    if (!cfg.tweakEnabled || !cfg.isolateKeychainNamespace)
        return (CFDictionaryRef)CFRetain(query);

    NSMutableDictionary *mut = [(__bridge NSDictionary *)query mutableCopy];
    id secClass = mut[(__bridge id)kSecClass];
    NSString *scopeKey = nil;
    if ([secClass isEqual:(__bridge id)kSecClassGenericPassword])
        scopeKey = (__bridge NSString *)kSecAttrService;
    else if ([secClass isEqual:(__bridge id)kSecClassInternetPassword])
        scopeKey = (__bridge NSString *)kSecAttrServer;
    else if (!secClass && (mut[(__bridge id)kSecAttrService] || mut[(__bridge id)kSecAttrAccount]))
        scopeKey = (__bridge NSString *)kSecAttrService;
    else if (mut[(__bridge id)kSecAttrLabel])
        scopeKey = (__bridge NSString *)kSecAttrLabel;
    if (!scopeKey) return (CFDictionaryRef)CFRetain(query);

    NSString *prefix = [NSString stringWithFormat:@"[PT:%@:%@]", cfg.guestID, cfg.keychainNamespaceId];
    for (NSMutableDictionary *attrs in update ? @[mut, update] : @[mut]) {
        [attrs removeObjectForKey:(__bridge id)kSecAttrAccessGroup];
        if (attrs == update && !attrs[scopeKey]) continue;
        NSString *name = attrs[scopeKey] ?: @"";
        if (![name isKindOfClass:NSString.class]) return NULL;
        if (![name hasPrefix:prefix]) attrs[scopeKey] = [prefix stringByAppendingString:name];
    }
    return (__bridge_retained CFDictionaryRef)[mut copy];
}

static OSStatus (*orig_SecItemAdd)(CFDictionaryRef, CFTypeRef *) = NULL;
static OSStatus hook_SecItemAdd(CFDictionaryRef attributes, CFTypeRef *result) {
    if (!attributes || !PTEnterHookGuard()) {
        return orig_SecItemAdd(attributes, result);
    }
    CFDictionaryRef wrapped = pt_namespaced_sec_query(attributes, nil);
    OSStatus st = wrapped ? orig_SecItemAdd(wrapped, result) : errSecParam;
    if (wrapped) CFRelease(wrapped);
    PTLeaveHookGuard();
    return st;
}

static OSStatus (*orig_SecItemCopyMatching)(CFDictionaryRef, CFTypeRef *) = NULL;
static OSStatus hook_SecItemCopyMatching(CFDictionaryRef query, CFTypeRef *result) {
    if (!query || !PTEnterHookGuard()) {
        return orig_SecItemCopyMatching(query, result);
    }
    CFDictionaryRef wrapped = pt_namespaced_sec_query(query, nil);
    OSStatus st = wrapped ? orig_SecItemCopyMatching(wrapped, result) : errSecParam;
    if (wrapped) CFRelease(wrapped);
    PTLeaveHookGuard();
    return st;
}

static OSStatus (*orig_SecItemUpdate)(CFDictionaryRef, CFDictionaryRef) = NULL;
static OSStatus hook_SecItemUpdate(CFDictionaryRef query, CFDictionaryRef attributesToUpdate) {
    if (!query || !PTEnterHookGuard()) {
        return orig_SecItemUpdate(query, attributesToUpdate);
    }
    NSMutableDictionary *cleanUpd = attributesToUpdate ? [(__bridge NSDictionary *)attributesToUpdate mutableCopy] : nil;
    CFDictionaryRef wrappedQuery = pt_namespaced_sec_query(query, cleanUpd);
    OSStatus st = wrappedQuery ? orig_SecItemUpdate(wrappedQuery, (__bridge CFDictionaryRef)cleanUpd) : errSecParam;
    if (wrappedQuery) CFRelease(wrappedQuery);
    PTLeaveHookGuard();
    return st;
}

static OSStatus (*orig_SecItemDelete)(CFDictionaryRef) = NULL;
static OSStatus hook_SecItemDelete(CFDictionaryRef query) {
    if (!query || !PTEnterHookGuard()) {
        return orig_SecItemDelete(query);
    }
    CFDictionaryRef wrapped = pt_namespaced_sec_query(query, nil);
    OSStatus st = wrapped ? orig_SecItemDelete(wrapped) : errSecParam;
    if (wrapped) CFRelease(wrapped);
    PTLeaveHookGuard();
    return st;
}

// ============================================================================
// 3. IZOLACJA SYSTEMU PLIKÓW: DOCUMENTS, CACHES, TMP, APP GROUPS & POSIX C PATHS
// ============================================================================

static IMP orig_NSFM_containerURLForAppGroup = NULL;
static NSURL *hook_NSFM_containerURLForAppGroup(NSFileManager *self, SEL _cmd, NSString *groupIdentifier) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.isolateFilesystemAndAppGroups && groupIdentifier.length > 0) {
        NSString *safeGroup = [groupIdentifier stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
        if ([safeGroup isEqual:@"."] || [safeGroup isEqual:@".."]) return nil;
        NSString *groupDir = [[cfg.guestRoot stringByAppendingPathComponent:@"Library/GroupContainers"]
                              stringByAppendingPathComponent:safeGroup];
        if (![cfg ownsPath:groupDir]) return nil;
        if (![self fileExistsAtPath:groupDir]) {
            [self createDirectoryAtPath:groupDir withIntermediateDirectories:YES attributes:nil error:nil];
        }
        return [NSURL fileURLWithPath:groupDir isDirectory:YES];
    }
    return ((NSURL *(*)(NSFileManager *, SEL, NSString *))orig_NSFM_containerURLForAppGroup)(self, _cmd, groupIdentifier);
}

// Katalog tmp LiveContainer może być dowiązaniem do wspólnego TMPDIR.
static NSString *pt_private_tmp(PTConfig *cfg) {
    NSString *path = [cfg.guestRoot stringByAppendingPathComponent:@"Library/Caches/PTTemporary"];
    if (![cfg ownsPath:path]) return nil;
    if (![NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil]) return nil;
    return [path stringByAppendingString:@"/"];
}

static NSString *(*orig_NSTemporaryDirectory)(void);
static NSString *hook_NSTemporaryDirectory(void) {
    PTConfig *cfg = PTConfig.sharedConfig;
    if (cfg.tweakEnabled && cfg.isolateFilesystemAndAppGroups && PTEnterHookGuard()) {
        NSString *path = pt_private_tmp(cfg);
        PTLeaveHookGuard();
        if (path) return path;
    }
    return orig_NSTemporaryDirectory();
}

static IMP orig_NSFM_temporaryDirectory;
static NSURL *hook_NSFM_temporaryDirectory(id self, SEL cmd) {
    PTConfig *cfg = PTConfig.sharedConfig;
    if (cfg.tweakEnabled && cfg.isolateFilesystemAndAppGroups && PTEnterHookGuard()) {
        NSString *path = pt_private_tmp(cfg);
        PTLeaveHookGuard();
        if (path) return [NSURL fileURLWithPath:path isDirectory:YES];
    }
    return ((NSURL *(*)(id, SEL))orig_NSFM_temporaryDirectory)(self, cmd);
}

static NSString *pt_rewrite_host_sandbox_path(const char *cpath, char *outBuf, size_t outBufSize) {
    if (!cpath || !outBuf || outBufSize == 0) return nil;
    PTConfig *cfg = [PTConfig sharedConfig];
    if (!cfg.tweakEnabled || !cfg.isolateFilesystemAndAppGroups) return nil;

    const char *host = getenv("LC_HOME_PATH");
    if (!host || !*host || !cfg.guestRoot.length) return nil;
    const char *path = strncmp(cpath, "/private/var/", 13) == 0 ? cpath + 8 : cpath;
    if (strncmp(host, "/private/var/", 13) == 0) host += 8;
    size_t n = strlen(host);
    if (strncmp(path, host, n) || path[n] != '/') return nil;
    const char *suffix = path + n;
    if (strstr(suffix, "/../") || strstr(suffix, "/Documents/Data/Application/") ||
        strstr(suffix, "/Tweaks/") || strstr(suffix, "/Applications/")) return nil;
    // Aktywne ścieżki gościa nie mogą zostać przepisane powtórnie.
    const char *guest = cfg.guestRoot.fileSystemRepresentation;
    if (strncmp(guest, "/private/var/", 13) == 0) guest += 8;
    size_t g = strlen(guest);
    if (!strncmp(path, guest, g) && (!path[g] || path[g] == '/')) return nil;
    NSString *relative = [NSString stringWithUTF8String:suffix];
    if (!relative || [relative.pathComponents containsObject:@".."]) return nil;
    NSString *target = nil;
    if (!strcmp(suffix, "/tmp") || !strncmp(suffix, "/tmp/", 5)) {
        target = [pt_private_tmp(cfg) stringByAppendingPathComponent:[relative substringFromIndex:4]];
    } else if (!strcmp(suffix, "/Documents") || !strncmp(suffix, "/Documents/", 11) ||
               !strcmp(suffix, "/Library/Caches") || !strncmp(suffix, "/Library/Caches/", 16) ||
               !strncmp(suffix, "/Library/Application Support/", 29)) {
        target = [cfg.guestRoot stringByAppendingString:relative];
    }
    if (target && [target getFileSystemRepresentation:outBuf maxLength:outBufSize]) return target;
    return nil;
}

static int (*orig_open)(const char *, int, ...) = NULL;
static int hook_open(const char *path, int oflag, ...) {
    mode_t mode = 0;
    bool hasMode = ((oflag & O_CREAT) != 0);
    if (hasMode) {
        va_list ap;
        va_start(ap, oflag);
        mode = (mode_t)va_arg(ap, int); // Na Darwin ARM64 mode_t promuje się do int na stosie variadic!
        va_end(ap);
    }

    const char *targetPath = path;
    char rewritten[PATH_MAX];
    if (path && PTEnterHookGuard()) {
        if (PTShouldHideMobileProvisionPath(path)) {
            PTLeaveHookGuard();
            errno = ENOENT;
            return -1;
        }
        if (pt_rewrite_host_sandbox_path(path, rewritten, sizeof(rewritten)) != nil) {
            targetPath = rewritten;
        }
        PTLeaveHookGuard();
    }

    if (hasMode) {
        return orig_open(targetPath, oflag, mode);
    }
    return orig_open(targetPath, oflag);
}

static int (*orig_openat)(int, const char *, int, ...) = NULL;
static int hook_openat(int fd, const char *path, int oflag, ...) {
    mode_t mode = 0;
    bool hasMode = ((oflag & O_CREAT) != 0);
    if (hasMode) {
        va_list ap;
        va_start(ap, oflag);
        mode = (mode_t)va_arg(ap, int);
        va_end(ap);
    }

    const char *targetPath = path;
    char rewritten[PATH_MAX];
    if (path && PTEnterHookGuard()) {
        if (PTShouldHideMobileProvisionPath(path)) {
            PTLeaveHookGuard();
            errno = ENOENT;
            return -1;
        }
        if (path[0] == '/' && pt_rewrite_host_sandbox_path(path, rewritten, sizeof(rewritten)) != nil) {
            targetPath = rewritten;
        }
        PTLeaveHookGuard();
    }

    if (hasMode) {
        return orig_openat(fd, targetPath, oflag, mode);
    }
    return orig_openat(fd, targetPath, oflag);
}

static FILE *(*orig_fopen)(const char *, const char *) = NULL;
static FILE *hook_fopen(const char *path, const char *mode) {
    const char *targetPath = path;
    char rewritten[PATH_MAX];
    if (path && PTEnterHookGuard()) {
        if (PTShouldHideMobileProvisionPath(path)) {
            PTLeaveHookGuard();
            errno = ENOENT;
            return NULL;
        }
        if (pt_rewrite_host_sandbox_path(path, rewritten, sizeof(rewritten)) != nil) {
            targetPath = rewritten;
        }
        PTLeaveHookGuard();
    }
    return orig_fopen(targetPath, mode);
}

static int (*orig_access)(const char *, int) = NULL;
static int hook_access(const char *path, int amode) {
    const char *targetPath = path;
    char rewritten[PATH_MAX];
    if (path && PTEnterHookGuard()) {
        if (PTShouldHideMobileProvisionPath(path)) {
            PTLeaveHookGuard();
            errno = ENOENT;
            return -1;
        }
        if (pt_rewrite_host_sandbox_path(path, rewritten, sizeof(rewritten)) != nil) {
            targetPath = rewritten;
        }
        PTLeaveHookGuard();
    }
    return orig_access(targetPath, amode);
}

static int (*orig_faccessat)(int, const char *, int, int) = NULL;
static int hook_faccessat(int fd, const char *path, int amode, int flag) {
    const char *targetPath = path;
    char rewritten[PATH_MAX];
    if (path && PTEnterHookGuard()) {
        if (PTShouldHideMobileProvisionPath(path)) {
            PTLeaveHookGuard();
            errno = ENOENT;
            return -1;
        }
        if (path[0] == '/' && pt_rewrite_host_sandbox_path(path, rewritten, sizeof(rewritten)) != nil) {
            targetPath = rewritten;
        }
        PTLeaveHookGuard();
    }
    return orig_faccessat(fd, targetPath, amode, flag);
}

// Ukrywanie embedded.mobileprovision przed NSFileManager i NSBundle
static BOOL pt_is_mobileprovision_resource(NSString *name, NSString *ext) {
    if (!name || name.length == 0) return NO;
    if ([name caseInsensitiveCompare:@"embedded"] == NSOrderedSame &&
        ext && [ext caseInsensitiveCompare:@"mobileprovision"] == NSOrderedSame) {
        return YES;
    }
    if ([name caseInsensitiveCompare:@"embedded.mobileprovision"] == NSOrderedSame &&
        (!ext || ext.length == 0)) {
        return YES;
    }
    return NO;
}

static IMP orig_NSFM_fileExistsAtPath = NULL;
static BOOL hook_NSFM_fileExistsAtPath(id self, SEL _cmd, NSString *path) {
    if (PTShouldHideMobileProvisionNSString(path)) return NO;
    return ((BOOL (*)(id, SEL, NSString *))orig_NSFM_fileExistsAtPath)(self, _cmd, path);
}

static IMP orig_NSFM_fileExistsAtPathIsDir = NULL;
static BOOL hook_NSFM_fileExistsAtPathIsDir(id self, SEL _cmd, NSString *path, BOOL *isDirectory) {
    if (PTShouldHideMobileProvisionNSString(path)) return NO;
    return ((BOOL (*)(id, SEL, NSString *, BOOL *))orig_NSFM_fileExistsAtPathIsDir)(self, _cmd, path, isDirectory);
}

static IMP orig_NSFM_contentsOfDirPath = NULL;
static NSArray<NSString *> *hook_NSFM_contentsOfDirPath(id self, SEL _cmd, NSString *path, NSError **error) {
    NSArray<NSString *> *items = ((NSArray<NSString *> *(*)(id, SEL, NSString *, NSError **))orig_NSFM_contentsOfDirPath)(self, _cmd, path, error);
    if (!items.count) return items;
    PTConfig *cfg = [PTConfig sharedConfig];
    if (!cfg.tweakEnabled || !cfg.enableStealthMode) return items;

    NSMutableArray<NSString *> *filtered = nil;
    for (NSUInteger i = 0; i < items.count; i++) {
        NSString *item = items[i];
        if ([item caseInsensitiveCompare:@"embedded.mobileprovision"] == NSOrderedSame) {
            if (!filtered) {
                filtered = [[items subarrayWithRange:NSMakeRange(0, i)] mutableCopy];
            }
            continue;
        }
        if (filtered) [filtered addObject:item];
    }
    return filtered ? [filtered copy] : items;
}

static IMP orig_NSFM_contentsOfDirURL = NULL;
static NSArray<NSURL *> *hook_NSFM_contentsOfDirURL(id self, SEL _cmd, NSURL *url, NSArray<NSURLResourceKey> *keys, NSDirectoryEnumerationOptions mask, NSError **error) {
    NSArray<NSURL *> *items = ((NSArray<NSURL *> *(*)(id, SEL, NSURL *, NSArray<NSURLResourceKey> *, NSDirectoryEnumerationOptions, NSError **))orig_NSFM_contentsOfDirURL)(self, _cmd, url, keys, mask, error);
    if (!items.count) return items;
    PTConfig *cfg = [PTConfig sharedConfig];
    if (!cfg.tweakEnabled || !cfg.enableStealthMode) return items;

    NSMutableArray<NSURL *> *filtered = nil;
    for (NSUInteger i = 0; i < items.count; i++) {
        NSURL *item = items[i];
        if ([item.lastPathComponent caseInsensitiveCompare:@"embedded.mobileprovision"] == NSOrderedSame) {
            if (!filtered) {
                filtered = [[items subarrayWithRange:NSMakeRange(0, i)] mutableCopy];
            }
            continue;
        }
        if (filtered) [filtered addObject:item];
    }
    return filtered ? [filtered copy] : items;
}

static IMP orig_NSBundle_pathForResourceOfType = NULL;
static NSString *hook_NSBundle_pathForResourceOfType(id self, SEL _cmd, NSString *name, NSString *ext) {
    if (pt_is_mobileprovision_resource(name, ext)) {
        PTConfig *cfg = [PTConfig sharedConfig];
        if (cfg.tweakEnabled && cfg.enableStealthMode) return nil;
    }
    return ((NSString *(*)(id, SEL, NSString *, NSString *))orig_NSBundle_pathForResourceOfType)(self, _cmd, name, ext);
}

static IMP orig_NSBundle_pathForResourceOfTypeInDir = NULL;
static NSString *hook_NSBundle_pathForResourceOfTypeInDir(id self, SEL _cmd, NSString *name, NSString *ext, NSString *subpath) {
    if (pt_is_mobileprovision_resource(name, ext)) {
        PTConfig *cfg = [PTConfig sharedConfig];
        if (cfg.tweakEnabled && cfg.enableStealthMode) return nil;
    }
    return ((NSString *(*)(id, SEL, NSString *, NSString *, NSString *))orig_NSBundle_pathForResourceOfTypeInDir)(self, _cmd, name, ext, subpath);
}

static IMP orig_NSBundle_URLForResourceWithExt = NULL;
static NSURL *hook_NSBundle_URLForResourceWithExt(id self, SEL _cmd, NSString *name, NSString *ext) {
    if (pt_is_mobileprovision_resource(name, ext)) {
        PTConfig *cfg = [PTConfig sharedConfig];
        if (cfg.tweakEnabled && cfg.enableStealthMode) return nil;
    }
    return ((NSURL *(*)(id, SEL, NSString *, NSString *))orig_NSBundle_URLForResourceWithExt)(self, _cmd, name, ext);
}

static IMP orig_NSBundle_URLForResourceWithExtSubdir = NULL;
static NSURL *hook_NSBundle_URLForResourceWithExtSubdir(id self, SEL _cmd, NSString *name, NSString *ext, NSString *subpath) {
    if (pt_is_mobileprovision_resource(name, ext)) {
        PTConfig *cfg = [PTConfig sharedConfig];
        if (cfg.tweakEnabled && cfg.enableStealthMode) return nil;
    }
    return ((NSURL *(*)(id, SEL, NSString *, NSString *, NSString *))orig_NSBundle_URLForResourceWithExtSubdir)(self, _cmd, name, ext, subpath);
}

static int (*orig_mkdir)(const char *, mode_t) = NULL;
static int hook_mkdir(const char *path, mode_t mode) {
    const char *targetPath = path;
    char rewritten[PATH_MAX];
    if (path && PTEnterHookGuard()) {
        if (pt_rewrite_host_sandbox_path(path, rewritten, sizeof(rewritten)) != nil) {
            targetPath = rewritten;
        }
        PTLeaveHookGuard();
    }
    return orig_mkdir(targetPath, mode);
}

static DIR *(*orig_opendir)(const char *) = NULL;
static DIR *hook_opendir(const char *path) {
    const char *targetPath = path;
    char rewritten[PATH_MAX];
    if (path && PTEnterHookGuard()) {
        if (pt_rewrite_host_sandbox_path(path, rewritten, sizeof(rewritten)) != nil) {
            targetPath = rewritten;
        }
        PTLeaveHookGuard();
    }
    return orig_opendir(targetPath);
}

void PTInstallStorageIsolationHooks(void) {
    // Upewnij się, że izolowane podkatalogi kontenera istnieją
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [PTConfig containerRootPath];
    for (NSString *sub in @[@"Documents", @"Library/Caches", @"Library/Cookies", @"Library/GroupContainers", @"Library/Caches/PTTemporary"]) {
        NSString *dir = [root stringByAppendingPathComponent:sub];
        if ([PTConfig.sharedConfig ownsPath:dir] && ![fm fileExistsAtPath:dir]) {
            [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        }
    }

    // NSUserDefaults & CFPreferences
    Class udCls = [NSUserDefaults class];
    PTHookInstanceMethod(udCls, @selector(initWithSuiteName:), (IMP)hook_NSUD_initWithSuiteName, &orig_NSUD_initWithSuiteName);
    PTHookInstanceMethod(udCls, @selector(objectForKey:), (IMP)hook_NSUD_objectForKey, &orig_NSUD_objectForKey);
    PTHookInstanceMethod(udCls, @selector(setObject:forKey:), (IMP)hook_NSUD_setObjectForKey, &orig_NSUD_setObjectForKey);
    PTHookInstanceMethod(udCls, @selector(removeObjectForKey:), (IMP)hook_NSUD_removeObjectForKey, &orig_NSUD_removeObjectForKey);
    PTHookInstanceMethod(udCls, @selector(dictionaryRepresentation), (IMP)hook_NSUD_dictionaryRepresentation, &orig_NSUD_dictionaryRepresentation);

    PTRebindSymbol("CFPreferencesCopyAppValue", (void *)&CFPreferencesCopyAppValue, (void *)&hook_CFPreferencesCopyAppValue, (void **)&orig_CFPreferencesCopyAppValue);
    PTRebindSymbol("CFPreferencesCopyValue", (void *)&CFPreferencesCopyValue, (void *)&hook_CFPreferencesCopyValue, (void **)&orig_CFPreferencesCopyValue);

    // Keychain
    PTRebindSymbol("SecItemAdd", (void *)&SecItemAdd, (void *)&hook_SecItemAdd, (void **)&orig_SecItemAdd);
    PTRebindSymbol("SecItemCopyMatching", (void *)&SecItemCopyMatching, (void *)&hook_SecItemCopyMatching, (void **)&orig_SecItemCopyMatching);
    PTRebindSymbol("SecItemUpdate", (void *)&SecItemUpdate, (void *)&hook_SecItemUpdate, (void **)&orig_SecItemUpdate);
    PTRebindSymbol("SecItemDelete", (void *)&SecItemDelete, (void *)&hook_SecItemDelete, (void **)&orig_SecItemDelete);

    // App Groups & POSIX C File System Isolation
    PTHookInstanceMethod([NSFileManager class], @selector(containerURLForSecurityApplicationGroupIdentifier:), (IMP)hook_NSFM_containerURLForAppGroup, &orig_NSFM_containerURLForAppGroup);

    PTRebindSymbol("NSTemporaryDirectory", (void *)&NSTemporaryDirectory, (void *)&hook_NSTemporaryDirectory, (void **)&orig_NSTemporaryDirectory);
    PTHookInstanceMethod([NSFileManager class], @selector(temporaryDirectory), (IMP)hook_NSFM_temporaryDirectory, &orig_NSFM_temporaryDirectory);
    PTRebindSymbol("open", (void *)&open, (void *)&hook_open, (void **)&orig_open);
    PTRebindSymbol("openat", (void *)&openat, (void *)&hook_openat, (void **)&orig_openat);
    PTRebindSymbol("fopen", (void *)&fopen, (void *)&hook_fopen, (void **)&orig_fopen);
    PTRebindSymbol("access", (void *)&access, (void *)&hook_access, (void **)&orig_access);
    PTRebindSymbol("faccessat", (void *)&faccessat, (void *)&hook_faccessat, (void **)&orig_faccessat);
    PTRebindSymbol("mkdir", (void *)&mkdir, (void *)&hook_mkdir, (void **)&orig_mkdir);
    PTRebindSymbol("opendir", (void *)&opendir, (void *)&hook_opendir, (void **)&orig_opendir);

    // Ukrywanie embedded.mobileprovision w Foundation
    Class nsfmCls = [NSFileManager class];
    PTHookInstanceMethod(nsfmCls, @selector(fileExistsAtPath:), (IMP)hook_NSFM_fileExistsAtPath, &orig_NSFM_fileExistsAtPath);
    PTHookInstanceMethod(nsfmCls, @selector(fileExistsAtPath:isDirectory:), (IMP)hook_NSFM_fileExistsAtPathIsDir, &orig_NSFM_fileExistsAtPathIsDir);
    PTHookInstanceMethod(nsfmCls, @selector(contentsOfDirectoryAtPath:error:), (IMP)hook_NSFM_contentsOfDirPath, &orig_NSFM_contentsOfDirPath);
    PTHookInstanceMethod(nsfmCls, @selector(contentsOfDirectoryAtURL:includingPropertiesForKeys:options:error:), (IMP)hook_NSFM_contentsOfDirURL, &orig_NSFM_contentsOfDirURL);

    Class bundleCls = [NSBundle class];
    PTHookInstanceMethod(bundleCls, @selector(pathForResource:ofType:), (IMP)hook_NSBundle_pathForResourceOfType, &orig_NSBundle_pathForResourceOfType);
    PTHookInstanceMethod(bundleCls, @selector(pathForResource:ofType:inDirectory:), (IMP)hook_NSBundle_pathForResourceOfTypeInDir, &orig_NSBundle_pathForResourceOfTypeInDir);
    PTHookInstanceMethod(bundleCls, @selector(URLForResource:withExtension:), (IMP)hook_NSBundle_URLForResourceWithExt, &orig_NSBundle_URLForResourceWithExt);
    PTHookInstanceMethod(bundleCls, @selector(URLForResource:withExtension:subdirectory:), (IMP)hook_NSBundle_URLForResourceWithExtSubdir, &orig_NSBundle_URLForResourceWithExtSubdir);
}

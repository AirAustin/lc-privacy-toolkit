#import "PTIsolationManager.h"
#import "PTConfig.h"
#import "PTLocalization.h"
#import "PTHookEngine.h"

#import <WebKit/WebKit.h>
#import <AuthenticationServices/AuthenticationServices.h>
#import <objc/runtime.h>

@interface WKWebsiteDataStore (PTiOS17PersistentStore)
+ (WKWebsiteDataStore *)dataStoreForIdentifier:(NSUUID *)identifier;
+ (void)removeDataStoreForIdentifier:(NSUUID *)identifier completionHandler:(void (^)(NSError * _Nullable))completionHandler;
@property (nonatomic, readonly, nullable) NSUUID *identifier;
@end

// ============================================================================
// 1. IZOLOWANY MAGAZYN CIASTECZEK HTTP OPARTY NA NATYWNYM OBIEKCIE CFNETWORK
//    ([NSURLSessionConfiguration ephemeralSessionConfiguration].HTTPCookieStorage)
//    + TRWAŁA SYNCHRONIZACJA DO <Kontener>/Library/Cookies/PTCookies_<ns>.plist
//
//    Dlaczego NIE dziedziczymy po NSHTTPCookieStorage?
//    NSHTTPCookieStorage w CFNetwork jest zamkniętym klastrem C++ (wymaga ważnego
//    wewnętrznego wskaźnika CFHTTPCookieStorageRef _internal podczas operacji
//    i dealokacji NSURLSessionConfiguration). Natywny magazyn z ephemeralSessionConfiguration
//    posiada w 100% prawidłową strukturę C++ CFNetwork, NIE komunikuje się z demonem XPC
//    nsurlstoraged hosta LiveContainer i jest całkowicie odporny na crashe!
// ============================================================================

static const void *kPTCookieDiskPathAssocKey = &kPTCookieDiskPathAssocKey;
static NSMutableDictionary<NSString *, NSHTTPCookieStorage *> *gCookieStoresByNamespace = nil;
static NSMutableDictionary<NSString *, NSURLCache *> *gURLCachesByNamespace = nil;
static IMP orig_NSURLSessionConfig_ephemeral = NULL;

static void pt_persist_cookie_storage_to_disk(NSHTTPCookieStorage *store) {
    if (!store) return;
    NSString *diskPath = objc_getAssociatedObject(store, kPTCookieDiskPathAssocKey);
    if (![diskPath isKindOfClass:[NSString class]] || diskPath.length == 0) return;

    @synchronized (store) {
        NSArray<NSHTTPCookie *> *allCookies = [store cookies] ?: @[];
        NSMutableArray<NSDictionary *> *serialized = [NSMutableArray arrayWithCapacity:allCookies.count];
        NSDate *now = [NSDate date];
        for (NSHTTPCookie *c in allCookies) {
            if (c.isSessionOnly) continue;
            if (c.expiresDate && [c.expiresDate compare:now] != NSOrderedDescending) continue;
            if (c.properties) {
                [serialized addObject:c.properties];
            }
        }
        NSString *dir = [diskPath stringByDeletingLastPathComponent];
        if (![[NSFileManager defaultManager] fileExistsAtPath:dir]) {
            [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        }
        [serialized writeToFile:diskPath atomically:YES];
    }
}

static void pt_load_cookies_from_disk_into_store(NSHTTPCookieStorage *store, NSString *diskPath) {
    if (!store || !diskPath) return;
    if (![[NSFileManager defaultManager] fileExistsAtPath:diskPath]) return;

    NSArray *rawList = [NSArray arrayWithContentsOfFile:diskPath];
    if (![rawList isKindOfClass:[NSArray class]]) return;

    NSDate *now = [NSDate date];
    for (NSDictionary *props in rawList) {
        if ([props isKindOfClass:[NSDictionary class]]) {
            NSHTTPCookie *cookie = [NSHTTPCookie cookieWithProperties:props];
            if (cookie && (!cookie.expiresDate || [cookie.expiresDate compare:now] == NSOrderedDescending)) {
                [store setCookie:cookie];
            }
        }
    }
}

@interface PTCookiePersistenceObserver : NSObject
+ (instancetype)sharedObserver;
- (void)cookiesDidChange:(NSNotification *)note;
@end

@implementation PTCookiePersistenceObserver
+ (instancetype)sharedObserver {
    static PTCookiePersistenceObserver *obs = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        obs = [[PTCookiePersistenceObserver alloc] init];
    });
    return obs;
}
- (void)cookiesDidChange:(NSNotification *)note {
    id obj = note.object;
    if ([obj isKindOfClass:[NSHTTPCookieStorage class]]) {
        NSString *diskPath = objc_getAssociatedObject(obj, kPTCookieDiskPathAssocKey);
        if (diskPath) {
            pt_persist_cookie_storage_to_disk((NSHTTPCookieStorage *)obj);
        }
    }
}
@end

static NSHTTPCookieStorage *pt_create_native_isolated_cookie_storage(NSString *diskPath) {
    NSURLSessionConfiguration *eph = orig_NSURLSessionConfig_ephemeral
        ? ((NSURLSessionConfiguration *(*)(id, SEL))orig_NSURLSessionConfig_ephemeral)([NSURLSessionConfiguration class], @selector(ephemeralSessionConfiguration))
        : [NSURLSessionConfiguration ephemeralSessionConfiguration];
    NSHTTPCookieStorage *store = eph.HTTPCookieStorage;
    if (!store) return nil;

    store.cookieAcceptPolicy = NSHTTPCookieAcceptPolicyAlways;
    pt_load_cookies_from_disk_into_store(store, diskPath);
    objc_setAssociatedObject(store, kPTCookieDiskPathAssocKey, diskPath, OBJC_ASSOCIATION_COPY_NONATOMIC);

    [[NSNotificationCenter defaultCenter] addObserver:[PTCookiePersistenceObserver sharedObserver]
                                             selector:@selector(cookiesDidChange:)
                                                 name:NSHTTPCookieManagerCookiesChangedNotification
                                               object:store];
    return store;
}

static NSHTTPCookieStorage *pt_get_isolated_cookie_storage(PTConfig *cfg, NSString *subIdentifier) {
    NSString *nsKey = [NSString stringWithFormat:@"%@_%@",
                       cfg.keychainNamespaceId ?: @"default",
                       subIdentifier ?: @"shared"];
    @synchronized ([PTIsolationManager class]) {
        if (!gCookieStoresByNamespace) {
            gCookieStoresByNamespace = [NSMutableDictionary dictionary];
        }
        NSString *fileName = [NSString stringWithFormat:@"PTCookies_%@.plist", nsKey];
        NSString *fullPath = [[cfg.guestRoot stringByAppendingPathComponent:@"Library/Cookies"]
                              stringByAppendingPathComponent:fileName];
        NSHTTPCookieStorage *existing = gCookieStoresByNamespace[fullPath];
        if (existing) {
            return existing;
        }
        NSHTTPCookieStorage *created = pt_create_native_isolated_cookie_storage([cfg ownsPath:fullPath] ? fullPath : nil);
        if (created) {
            gCookieStoresByNamespace[fullPath] = created;
        }
        return created;
    }
}

static NSURLCache *pt_get_isolated_url_cache(PTConfig *cfg) {
    NSString *nsKey = cfg.keychainNamespaceId ?: @"default";
    @synchronized ([PTIsolationManager class]) {
        if (!gURLCachesByNamespace) {
            gURLCachesByNamespace = [NSMutableDictionary dictionary];
        }
        NSString *dirPath = [[cfg.guestRoot stringByAppendingPathComponent:@"Library/Caches"]
                             stringByAppendingPathComponent:[NSString stringWithFormat:@"PTURLCache_%@", nsKey]];
        NSURLCache *existing = gURLCachesByNamespace[dirPath];
        if (existing) {
            return existing;
        }
        BOOL useDisk = [cfg ownsPath:dirPath] && [[NSFileManager defaultManager] createDirectoryAtPath:dirPath withIntermediateDirectories:YES attributes:nil error:nil];
        NSURL *dirURL = useDisk ? [NSURL fileURLWithPath:dirPath isDirectory:YES] : nil;
        NSURLCache *cache = [[NSURLCache alloc] initWithMemoryCapacity:(16 * 1024 * 1024)
                                                          diskCapacity:useDisk ? (128 * 1024 * 1024) : 0
                                                          directoryURL:dirURL];
        if (cache) {
            gURLCachesByNamespace[dirPath] = cache;
        }
        return cache;
    }
}

// Dodatkowe zapisywanie po mutacji na natywnym NSHTTPCookieStorage
static void hook_CookieStore_setCookie(NSHTTPCookieStorage *self, SEL _cmd, NSHTTPCookie *cookie) {
    IMP orig = PTOriginalIMP(self, _cmd);
    if (orig) ((void (*)(NSHTTPCookieStorage *, SEL, NSHTTPCookie *))orig)(self, _cmd, cookie);
    if (objc_getAssociatedObject(self, kPTCookieDiskPathAssocKey)) {
        pt_persist_cookie_storage_to_disk(self);
    }
}

static void hook_CookieStore_deleteCookie(NSHTTPCookieStorage *self, SEL _cmd, NSHTTPCookie *cookie) {
    IMP orig = PTOriginalIMP(self, _cmd);
    if (orig) ((void (*)(NSHTTPCookieStorage *, SEL, NSHTTPCookie *))orig)(self, _cmd, cookie);
    if (objc_getAssociatedObject(self, kPTCookieDiskPathAssocKey)) {
        pt_persist_cookie_storage_to_disk(self);
    }
}

static void hook_CookieStore_setCookiesForURL(NSHTTPCookieStorage *self, SEL _cmd, NSArray<NSHTTPCookie *> *cookies, NSURL *url, NSURL *mainDocURL) {
    IMP orig = PTOriginalIMP(self, _cmd);
    if (orig) ((void (*)(NSHTTPCookieStorage *, SEL, NSArray *, NSURL *, NSURL *))orig)(self, _cmd, cookies, url, mainDocURL);
    if (objc_getAssociatedObject(self, kPTCookieDiskPathAssocKey)) {
        pt_persist_cookie_storage_to_disk(self);
    }
}

static IMP orig_NSHTTPCookieStorage_shared = NULL;
static NSHTTPCookieStorage *hook_NSHTTPCookieStorage_shared(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.isolateHTTPCookies && PTEnterHookGuard()) {
        NSHTTPCookieStorage *isolated = pt_get_isolated_cookie_storage(cfg, @"shared");
        PTLeaveHookGuard();
        if (isolated) return isolated;
    }
    return ((NSHTTPCookieStorage *(*)(id, SEL))orig_NSHTTPCookieStorage_shared)(self, _cmd);
}

static IMP orig_NSHTTPCookieStorage_sharedForGroup = NULL;
static NSHTTPCookieStorage *hook_NSHTTPCookieStorage_sharedForGroup(id self, SEL _cmd, NSString *identifier) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.isolateHTTPCookies && PTEnterHookGuard()) {
        NSString *safe = [identifier ?: @"group" stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
        NSHTTPCookieStorage *isolated = pt_get_isolated_cookie_storage(cfg, safe);
        PTLeaveHookGuard();
        if (isolated) return isolated;
    }
    return ((NSHTTPCookieStorage *(*)(id, SEL, NSString *))orig_NSHTTPCookieStorage_sharedForGroup)(self, _cmd, identifier);
}

static IMP orig_NSURLCache_shared = NULL;
static NSURLCache *hook_NSURLCache_shared(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.isolateHTTPURLCache && PTEnterHookGuard()) {
        NSURLCache *isolated = pt_get_isolated_url_cache(cfg);
        PTLeaveHookGuard();
        if (isolated) return isolated;
    }
    return ((NSURLCache *(*)(id, SEL))orig_NSURLCache_shared)(self, _cmd);
}

static IMP orig_NSURLSessionConfig_default = NULL;
static NSURLSessionConfiguration *hook_NSURLSessionConfig_default(id self, SEL _cmd) {
    NSURLSessionConfiguration *conf = ((NSURLSessionConfiguration *(*)(id, SEL))orig_NSURLSessionConfig_default)(self, _cmd);
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && conf && PTEnterHookGuard()) {
        if (cfg.isolateHTTPCookies) {
            NSHTTPCookieStorage *cs = pt_get_isolated_cookie_storage(cfg, @"shared");
            if (cs) conf.HTTPCookieStorage = cs;
        }
        if (cfg.isolateHTTPURLCache) {
            NSURLCache *uc = pt_get_isolated_url_cache(cfg);
            if (uc) conf.URLCache = uc;
        }
        PTLeaveHookGuard();
    }
    return conf;
}

// ============================================================================
// 2. IZOLACJA WEBKIT: TRWAŁY CACHE SINGLETONÓW WKWebsiteDataStore
//    (eliminuje przedwczesną dealokację obiektu WKWebsiteDataStore w trakcie
//    asynchronicznych zapytań XPC getAllCookies: / fetchDataRecordsOfTypes:!)
// ============================================================================

static IMP orig_WKWebsiteDataStore_default = NULL;
static NSMutableDictionary<NSString *, WKWebsiteDataStore *> *gCachedWKDataStores = nil;

static WKWebsiteDataStore *pt_get_isolated_webkit_store(PTConfig *cfg) {
    @synchronized ([PTIsolationManager class]) {
        if (!gCachedWKDataStores) {
            gCachedWKDataStores = [NSMutableDictionary dictionary];
        }

        if (cfg.webkitIsolationMode == PTWebKitIsolationModeEphemeralMemoryOnly) {
            NSString *ephKey = [NSString stringWithFormat:@"%@/ephemeral_%@", cfg.guestRoot, cfg.keychainNamespaceId ?: @"default"];
            WKWebsiteDataStore *cached = gCachedWKDataStores[ephKey];
            if (!cached) {
                cached = [WKWebsiteDataStore nonPersistentDataStore];
                if (cached) gCachedWKDataStores[ephKey] = cached;
            }
            return cached;
        }

        if (cfg.webkitIsolationMode == PTWebKitIsolationModePersistentPerContainer) {
            if ([WKWebsiteDataStore respondsToSelector:@selector(dataStoreForIdentifier:)]) {
                NSUUID *storeUUID = [[NSUUID alloc] initWithUUIDString:cfg.webkitDataStoreUUID ?: @""];
                if (!storeUUID) {
                    storeUUID = [NSUUID UUID];
                    cfg.webkitDataStoreUUID = storeUUID.UUIDString;
                    [cfg saveToContainerDisk:nil];
                }
                NSString *uuidKey = [NSString stringWithFormat:@"%@/uuid_%@", cfg.guestRoot, storeUUID.UUIDString];
                WKWebsiteDataStore *cached = gCachedWKDataStores[uuidKey];
                if (!cached) {
                    cached = [WKWebsiteDataStore dataStoreForIdentifier:storeUUID];
                    if (cached) gCachedWKDataStores[uuidKey] = cached;
                }
                if (cached) return cached;
            }
            NSString *fbKey = [NSString stringWithFormat:@"%@/fallback_%@", cfg.guestRoot, cfg.webkitDataStoreUUID];
            WKWebsiteDataStore *fb = gCachedWKDataStores[fbKey];
            if (!fb) {
                fb = [WKWebsiteDataStore nonPersistentDataStore];
                if (fb) gCachedWKDataStores[fbKey] = fb;
            }
            return fb;
        }
    }

    return nil;
}

static WKWebsiteDataStore *hook_WKWebsiteDataStore_default(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.webkitIsolationMode != PTWebKitIsolationModeOff && PTEnterHookGuard()) {
        WKWebsiteDataStore *store = pt_get_isolated_webkit_store(cfg);
        PTLeaveHookGuard();
        if (store) return store;
    }
    return ((WKWebsiteDataStore *(*)(id, SEL))orig_WKWebsiteDataStore_default)(self, _cmd);
}

static NSString *pt_webkit_agent(PTConfig *cfg) {
    // WebKit od iOS 26 zamraża pole wersji systemu w User-Agent iPhone'a.
    NSString *version = cfg.iosVersion.integerValue >= 26 ? @"18_7" :
        [(cfg.iosVersion ?: @"17.6.1") stringByReplacingOccurrencesOfString:@"." withString:@"_"];
    return [NSString stringWithFormat:@"Mozilla/5.0 (iPhone; CPU iPhone OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", version];
}

static NSString *pt_build_webkit_js_spoofer_script(PTConfig *cfg) {
    NSString *primaryLang = (cfg.spoofPreferredLanguages && cfg.preferredLanguages.count > 0)
                            ? cfg.preferredLanguages.firstObject : @"pl-PL";
    NSData *langsJSON = [NSJSONSerialization dataWithJSONObject:(cfg.preferredLanguages ?: @[primaryLang]) options:0 error:nil];
    NSString *langsArrJS = [[NSString alloc] initWithData:langsJSON encoding:NSUTF8StringEncoding] ?: @"[\"pl-PL\"]";
    // WebKit sam ustala hardwareConcurrency, także dla workerów.
    double scale = (cfg.spoofScreenResolution && cfg.screenScale >= 1.0) ? cfg.screenScale : 3.0;
    NSInteger logicalW = cfg.spoofScreenResolution ? (NSInteger)cfg.logicalScreenWidth : 393;
    NSInteger logicalH = cfg.spoofScreenResolution ? (NSInteger)cfg.logicalScreenHeight : 852;
    NSString *tz = (cfg.spoofTimeZone && cfg.timeZoneIdentifier.length > 0) ? cfg.timeZoneIdentifier : @"Europe/Warsaw";
    NSString *ua = pt_webkit_agent(cfg);
    NSString *darkOverride = cfg.spoofDarkMode ? (cfg.userInterfaceStyle == 2 ? @"true" : @"false") : @"null";

    return [NSString stringWithFormat:
        @"(function(){"
        @"if(window.__pt_applied)return;window.__pt_applied=true;"
        @"try{"
        @"const def=(o,p,v)=>{try{Object.defineProperty(o,p,{get:()=>v,configurable:true});}catch(e){}};"
        @"def(navigator,'language',%@);"
        @"def(navigator,'languages',Object.freeze(%@));"
        @"def(navigator,'platform','iPhone');"
        @"%@;"
        @"if(%@){"
        @"  def(screen,'width',%ld);def(screen,'height',%ld);"
        @"  def(screen,'availWidth',%ld);def(screen,'availHeight',%ld);"
        @"  def(window,'devicePixelRatio',%.2f);"
        @"}"
        @"if(%@){"
        @"  const origRO=Intl.DateTimeFormat.prototype.resolvedOptions;"
        @"  Intl.DateTimeFormat.prototype.resolvedOptions=function(){"
        @"    const r=origRO.call(this);r.timeZone=%@;return r;"
        @"  };"
        @"}"
        @"const darkPref=%@;"
        @"if(darkPref!==null&&window.matchMedia){"
        @"  const origMM=window.matchMedia.bind(window);"
        @"  window.matchMedia=function(q){"
        @"    if(typeof q==='string'&&q.indexOf('prefers-color-scheme')!==-1){"
        @"      const m=(q.indexOf('dark')!==-1)?darkPref:!darkPref;"
        @"      return {matches:m,media:q,onchange:null,addListener:function(){},removeListener:function(){},addEventListener:function(){},removeEventListener:function(){},dispatchEvent:function(){return false;}};"
        @"    }"
        @"    return origMM(q);"
        @"  };"
        @"}"
        @"}catch(err){}"
        @"})();",
        [NSString stringWithFormat:@"\"%@\"", primaryLang],
        langsArrJS,
        cfg.spoofIOSVersion ? [NSString stringWithFormat:@"def(navigator,'userAgent',\"%@\")", ua] : @"0",
        cfg.spoofScreenResolution ? @"true" : @"false",
        (long)logicalW, (long)logicalH, (long)logicalW, (long)logicalH, scale,
        cfg.spoofTimeZone ? @"true" : @"false",
        [NSString stringWithFormat:@"\"%@\"", tz],
        darkOverride
    ];
}

static IMP orig_WKWebView_initWithFrameConfig = NULL;
typedef WKWebView *(*PTWebViewInit)(WKWebView * __attribute__((ns_consumed)), SEL, CGRect, WKWebViewConfiguration *) NS_RETURNS_RETAINED;
static WKWebView *hook_WKWebView_initWithFrameConfig(WKWebView * __attribute__((ns_consumed)) self, SEL _cmd, CGRect frame, WKWebViewConfiguration *configuration) NS_RETURNS_RETAINED {
    PTConfig *cfg = [PTConfig sharedConfig];
    PTWebViewInit initialize = (PTWebViewInit)orig_WKWebView_initWithFrameConfig;
    if (!cfg.tweakEnabled || (!cfg.injectWebKitJSSpoofer && cfg.webkitIsolationMode == PTWebKitIsolationModeOff)) {
        return initialize(self, _cmd, frame, configuration);
    }
    // Kopiujemy konfigurację zamiast mutować obiekt przekazany przez wywołującego
    WKWebViewConfiguration *effectiveConfig = configuration ? [configuration copy] : [[WKWebViewConfiguration alloc] init];

    if (cfg.tweakEnabled && PTEnterHookGuard()) {
        if (cfg.webkitIsolationMode != PTWebKitIsolationModeOff) {
            WKWebsiteDataStore *realDefault = orig_WKWebsiteDataStore_default
                ? ((WKWebsiteDataStore *(*)(id, SEL))orig_WKWebsiteDataStore_default)([WKWebsiteDataStore class], @selector(defaultDataStore))
                : nil;
            WKWebsiteDataStore *currentStore = configuration ? configuration.websiteDataStore : nil;
            if (!currentStore || currentStore == realDefault) {
                WKWebsiteDataStore *isoStore = pt_get_isolated_webkit_store(cfg);
                if (isoStore) {
                    effectiveConfig.websiteDataStore = isoStore;
                }
            }
        }
        if (cfg.injectWebKitJSSpoofer) {
            if (!effectiveConfig.userContentController) {
                effectiveConfig.userContentController = [[WKUserContentController alloc] init];
            }
            NSString *jsSource = pt_build_webkit_js_spoofer_script(cfg);
            WKUserScript *script = [[WKUserScript alloc] initWithSource:jsSource
                                                          injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                                       forMainFrameOnly:NO];
            [effectiveConfig.userContentController addUserScript:script];
        }
        PTLeaveHookGuard();
    }

    WKWebView *wv = initialize(self, _cmd, frame, effectiveConfig);
    if (wv && cfg.tweakEnabled && cfg.injectWebKitJSSpoofer && cfg.spoofIOSVersion && wv.customUserAgent.length == 0) {
        wv.customUserAgent = pt_webkit_agent(cfg);
    }
    return wv;
}

// Tylko systemowy arkusz OAuth. Ustawienie nie zmienia zwykłych kart Safari.
static IMP orig_ASWebAuth_start;
// Wyłącznie wynik startu dla bieżącego profilu w pamięci. Bez adresów,
// cookie, identyfikatorów konta i bez podmiany procedury powrotu do aplikacji.
static char pt_auth_status;
NSString *PTWebAuthStartStatus(PTConfig *config) {
    if (!orig_ASWebAuth_start) {
        return PTLCfg(config,
                      @"Failed to hook system authentication session.",
                      @"Nie udało się podłączyć obsługi sesji systemowej.");
    }
    id codeObj = objc_getAssociatedObject(config, &pt_auth_status);
    if ([codeObj respondsToSelector:@selector(integerValue)]) {
        NSInteger code = [codeObj integerValue];
        if (code == 1) return PTLCfg(config, @"iOS rejected starting the session.", @"iOS odrzucił start sesji.");
        if (code == 2) return PTLCfg(config, @"Session started with private browsing requested.", @"Sesja wystartowała z żądaniem trybu prywatnego.");
        if (code == 3) return PTLCfg(config, @"Session started without private browsing requested.", @"Sesja wystartowała bez żądania trybu prywatnego.");
    }
    return PTLCfg(config,
                  @"No ASWebAuthenticationSession start detected since profile launch.",
                  @"Od uruchomienia profilu nie wykryto startu ASWebAuthenticationSession.");
}

static BOOL hook_ASWebAuth_start(ASWebAuthenticationSession *session, SEL cmd) {
    PTConfig *cfg = PTConfig.sharedConfig;
    if (cfg.tweakEnabled && cfg.privateWebAuthentication && !session.prefersEphemeralWebBrowserSession)
        session.prefersEphemeralWebBrowserSession = YES;
    BOOL ephemeral = session.prefersEphemeralWebBrowserSession;
    BOOL started = ((BOOL (*)(id, SEL))orig_ASWebAuth_start)(session, cmd);
    if (cfg) {
        NSInteger code = !started ? 1 : (ephemeral ? 2 : 3);
        objc_setAssociatedObject(cfg, &pt_auth_status, @(code), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return started;
}

void PTInstallNetworkAndWebIsolationHooks(void) {
    // Dostępne na wszystkich obsługiwanych systemach. Nie czekaj na callback dyld
    // przy pierwszym załadowaniu AuthenticationServices przez SDK aplikacji.
    PTHookInstanceMethod(ASWebAuthenticationSession.class, @selector(start),
                         (IMP)hook_ASWebAuth_start, &orig_ASWebAuth_start);

    // Zachowaj oryginalne ephemeralSessionConfiguration oraz zhookuj konkretne metody zapisu na klasie NSHTTPCookieStorage
    NSURLSessionConfiguration *sampleEph = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    NSHTTPCookieStorage *sampleStore = sampleEph.HTTPCookieStorage;
    Class cookieBaseCls = [NSHTTPCookieStorage class];
    PTHookClassClusterInstanceMethods(cookieBaseCls, sampleStore, @selector(setCookie:), (IMP)hook_CookieStore_setCookie);
    PTHookClassClusterInstanceMethods(cookieBaseCls, sampleStore, @selector(deleteCookie:), (IMP)hook_CookieStore_deleteCookie);
    PTHookClassClusterInstanceMethods(cookieBaseCls, sampleStore, @selector(setCookies:forURL:mainDocumentURL:), (IMP)hook_CookieStore_setCookiesForURL);

    PTHookClassMethod(cookieBaseCls, @selector(sharedHTTPCookieStorage), (IMP)hook_NSHTTPCookieStorage_shared, &orig_NSHTTPCookieStorage_shared);
    PTHookClassMethod(cookieBaseCls, @selector(sharedCookieStorageForGroupContainerIdentifier:), (IMP)hook_NSHTTPCookieStorage_sharedForGroup, &orig_NSHTTPCookieStorage_sharedForGroup);

    PTHookClassMethod([NSURLCache class], @selector(sharedURLCache), (IMP)hook_NSURLCache_shared, &orig_NSURLCache_shared);
    orig_NSURLSessionConfig_ephemeral = method_getImplementation(class_getClassMethod([NSURLSessionConfiguration class], @selector(ephemeralSessionConfiguration)));
    PTHookClassMethod([NSURLSessionConfiguration class], @selector(defaultSessionConfiguration), (IMP)hook_NSURLSessionConfig_default, &orig_NSURLSessionConfig_default);

    PTWhenClassLoaded("WKWebsiteDataStore", ^(Class cls) {
        PTHookClassMethod(cls, @selector(defaultDataStore), (IMP)hook_WKWebsiteDataStore_default, &orig_WKWebsiteDataStore_default);
    });
    PTWhenClassLoaded("WKWebView", ^(Class cls) {
        PTHookInstanceMethod(cls, @selector(initWithFrame:configuration:), (IMP)hook_WKWebView_initWithFrameConfig, &orig_WKWebView_initWithFrameConfig);
    });
}

void PTClearNetworkAndWebCachesInternal(void (^ _Nullable webkitCompletion)(void)) {
    PTConfig *cfg = PTConfig.sharedConfig;
    if (![cfg isCurrentContainer]) {
        if (webkitCompletion) webkitCompletion();
        return;
    }
    NSString *cookiesDir = [cfg.guestRoot stringByAppendingPathComponent:@"Library/Cookies"];
    NSString *cacheDir = [cfg.guestRoot stringByAppendingPathComponent:@"Library/Caches"];
    @synchronized ([PTIsolationManager class]) {
        if ([cfg ownsPath:cookiesDir]) {
            for (NSString *path in gCookieStoresByNamespace.allKeys) {
                if (![path.stringByDeletingLastPathComponent isEqual:cookiesDir]) continue;
                NSHTTPCookieStorage *st = gCookieStoresByNamespace[path];
                for (NSHTTPCookie *cookie in [st.cookies copy]) [st deleteCookie:cookie];
            }
            NSFileManager *fm = NSFileManager.defaultManager;
            for (NSString *f in [fm contentsOfDirectoryAtPath:cookiesDir error:nil]) {
                if ([f hasPrefix:@"PTCookies_"] && [f hasSuffix:@".plist"])
                    [fm removeItemAtPath:[cookiesDir stringByAppendingPathComponent:f] error:nil];
            }
        }
        for (NSString *path in gURLCachesByNamespace.allKeys) {
            if ([path.stringByDeletingLastPathComponent isEqual:cacheDir] && [cfg ownsPath:path])
                [gURLCachesByNamespace[path] removeAllCachedResponses];
        }
    }
    // Nigdy nie kasuj globalnego defaultDataStore ani magazynu wybranego po kliknięciu.
    WKWebsiteDataStore *store = cfg.webkitIsolationMode == PTWebKitIsolationModeOff
        ? nil : pt_get_isolated_webkit_store(cfg);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!store) {
            if (webkitCompletion) webkitCompletion();
            return;
        }
        [store removeDataOfTypes:WKWebsiteDataStore.allWebsiteDataTypes
                   modifiedSince:[NSDate dateWithTimeIntervalSince1970:0]
               completionHandler:^{ if (webkitCompletion) webkitCompletion(); }];
    });
}

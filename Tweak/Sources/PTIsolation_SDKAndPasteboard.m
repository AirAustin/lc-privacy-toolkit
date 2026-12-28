#import "PTIsolationManager.h"
#import "PTConfig.h"
#import "PTLocalization.h"
#import "PTHookEngine.h"

#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

extern void PTClearNetworkAndWebCachesInternal(void (^ _Nullable webkitCompletion)(void));

@interface WKWebsiteDataStore (PTiOS17Check)
+ (WKWebsiteDataStore *)dataStoreForIdentifier:(NSUUID *)identifier;
@end

// ============================================================================
// 1. IZOLACJA SCHOWKA (UIPasteboard) BEZPOŚREDNIO NA KONKRETNEJ KLASIE _UIConcretePasteboard
//    Zachowuje prawdziwy obiekt UIPasteboard (kompatybilny w 100% ze Swift unsafeDowncast
//    oraz prywatnymi selektorami UIKitCore w iOS 18-27+), izolując wszystkie odczyty/zapisy
//    do pliku wewnątrz aktywnego kontenera LiveContainer!
// ============================================================================

@interface PTContainerClipboardStore : NSObject
@property (nonatomic, copy) NSString *diskPath;
@property (nonatomic, copy, nullable) NSString *pbString;
@property (nonatomic, copy, nullable) NSURL *pbURL;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSData *> *pbTypeData;
@property (nonatomic, assign) NSInteger pbChangeCount;
+ (instancetype)sharedStore;
- (void)clearContents;
- (void)saveToDisk;
@end

@implementation PTContainerClipboardStore

- (instancetype)initWithPath:(NSString *)path {
    self = [super init];
    if (self) {
        _diskPath = [path copy];
        _pbTypeData = [NSMutableDictionary dictionary];
        // Charakterystyczny bazowy licznik zmian kontenera (łatwo odróżnialny od systemowego)
        _pbChangeCount = 10000;
        [self loadFromDisk];
    }
    return self;
}

+ (instancetype)sharedStore {
    static NSMutableDictionary *stores;
    NSString *path = [PTConfig.containerRootPath stringByAppendingPathComponent:@"Library/Caches/PTContainerClipboard.plist"];
    @synchronized (self) {
        if (!stores) stores = [NSMutableDictionary dictionary];
        if (!stores[path]) stores[path] = [[self alloc] initWithPath:path];
        return stores[path];
    }
}

- (void)loadFromDisk {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:self.diskPath];
    if ([d isKindOfClass:[NSDictionary class]]) {
        if ([d[@"string"] isKindOfClass:[NSString class]]) _pbString = d[@"string"];
        if ([d[@"url"] isKindOfClass:[NSString class]]) _pbURL = [NSURL URLWithString:d[@"url"]];
        if ([d[@"changeCount"] respondsToSelector:@selector(integerValue)]) _pbChangeCount = [d[@"changeCount"] integerValue];
        if ([d[@"types"] isKindOfClass:[NSDictionary class]]) {
            [_pbTypeData addEntriesFromDictionary:d[@"types"]];
        }
    }
}

- (void)saveToDisk {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    if (_pbString) d[@"string"] = _pbString;
    if (_pbURL.absoluteString) d[@"url"] = _pbURL.absoluteString;
    d[@"changeCount"] = @(_pbChangeCount);
    if (_pbTypeData.count > 0) d[@"types"] = _pbTypeData;
    [d writeToFile:self.diskPath atomically:YES];
}

- (void)clearContents {
    @synchronized (self) {
        _pbString = nil;
        _pbURL = nil;
        [_pbTypeData removeAllObjects];
        _pbChangeCount++;
        [[NSFileManager defaultManager] removeItemAtPath:self.diskPath error:nil];
    }
}

@end

static UIPasteboard *gRealGeneralPasteboard = nil;
static __thread bool gTLSBypassPasteboardIsolation = false;

static inline bool pt_should_intercept_pb(UIPasteboard *pb, PTPasteboardMode *modeOut) {
    if (gTLSBypassPasteboardIsolation) return false;
    if (!pb || pb != gRealGeneralPasteboard) return false;
    PTConfig *cfg = [PTConfig sharedConfig];
    if (!cfg.tweakEnabled || cfg.pasteboardMode == PTPasteboardModeSystemDefault) return false;
    if (modeOut) *modeOut = cfg.pasteboardMode;
    return true;
}

NSString * _Nullable PTReadRealSystemPasteboardString(void) {
    gTLSBypassPasteboardIsolation = true;
    NSString *val = [UIPasteboard generalPasteboard].string;
    gTLSBypassPasteboardIsolation = false;
    return val;
}

void PTWriteRealSystemPasteboardString(NSString * _Nullable str) {
    gTLSBypassPasteboardIsolation = true;
    [UIPasteboard generalPasteboard].string = str;
    gTLSBypassPasteboardIsolation = false;
}

static NSString *hook_UIPB_string(UIPasteboard *self, SEL _cmd) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        if (mode == PTPasteboardModeBlocked) return nil;
        PTContainerClipboardStore *st = [PTContainerClipboardStore sharedStore];
        @synchronized (st) { return st.pbString; }
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSString *(*)(UIPasteboard *, SEL))orig)(self, _cmd) : nil;
}

static void hook_UIPB_setString(UIPasteboard *self, SEL _cmd, NSString *str) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        if (mode == PTPasteboardModeBlocked) return;
        PTContainerClipboardStore *st = [PTContainerClipboardStore sharedStore];
        @synchronized (st) {
            st.pbString = [str copy];
            st.pbChangeCount++;
            [st saveToDisk];
        }
        return;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    if (orig) ((void (*)(UIPasteboard *, SEL, NSString *))orig)(self, _cmd, str);
}

static NSArray<NSString *> *hook_UIPB_strings(UIPasteboard *self, SEL _cmd) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        if (mode == PTPasteboardModeBlocked) return nil;
        NSString *s = hook_UIPB_string(self, @selector(string));
        return s ? @[s] : nil;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSArray<NSString *> *(*)(UIPasteboard *, SEL))orig)(self, _cmd) : nil;
}

static void hook_UIPB_setStrings(UIPasteboard *self, SEL _cmd, NSArray<NSString *> *strings) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        hook_UIPB_setString(self, @selector(setString:), strings.firstObject);
        return;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    if (orig) ((void (*)(UIPasteboard *, SEL, NSArray *))orig)(self, _cmd, strings);
}

static NSURL *hook_UIPB_URL(UIPasteboard *self, SEL _cmd) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        if (mode == PTPasteboardModeBlocked) return nil;
        PTContainerClipboardStore *st = [PTContainerClipboardStore sharedStore];
        @synchronized (st) { return st.pbURL; }
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSURL *(*)(UIPasteboard *, SEL))orig)(self, _cmd) : nil;
}

static void hook_UIPB_setURL(UIPasteboard *self, SEL _cmd, NSURL *url) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        if (mode == PTPasteboardModeBlocked) return;
        PTContainerClipboardStore *st = [PTContainerClipboardStore sharedStore];
        @synchronized (st) {
            st.pbURL = [url copy];
            st.pbChangeCount++;
            [st saveToDisk];
        }
        return;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    if (orig) ((void (*)(UIPasteboard *, SEL, NSURL *))orig)(self, _cmd, url);
}

static BOOL hook_UIPB_hasStrings(UIPasteboard *self, SEL _cmd) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        if (mode == PTPasteboardModeBlocked) return NO;
        PTContainerClipboardStore *st = [PTContainerClipboardStore sharedStore];
        @synchronized (st) { return st.pbString.length > 0; }
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((BOOL (*)(UIPasteboard *, SEL))orig)(self, _cmd) : NO;
}

static BOOL hook_UIPB_hasURLs(UIPasteboard *self, SEL _cmd) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        if (mode == PTPasteboardModeBlocked) return NO;
        PTContainerClipboardStore *st = [PTContainerClipboardStore sharedStore];
        @synchronized (st) { return st.pbURL != nil; }
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((BOOL (*)(UIPasteboard *, SEL))orig)(self, _cmd) : NO;
}

static BOOL hook_UIPB_hasImages(UIPasteboard *self, SEL _cmd) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) return NO;
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((BOOL (*)(UIPasteboard *, SEL))orig)(self, _cmd) : NO;
}

static NSInteger hook_UIPB_changeCount(UIPasteboard *self, SEL _cmd) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        if (mode == PTPasteboardModeBlocked) return 0;
        PTContainerClipboardStore *st = [PTContainerClipboardStore sharedStore];
        @synchronized (st) { return st.pbChangeCount; }
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSInteger (*)(UIPasteboard *, SEL))orig)(self, _cmd) : 0;
}

static NSInteger hook_UIPB_numberOfItems(UIPasteboard *self, SEL _cmd) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        if (mode == PTPasteboardModeBlocked) return 0;
        PTContainerClipboardStore *st = [PTContainerClipboardStore sharedStore];
        @synchronized (st) {
            return (st.pbString != nil || st.pbURL != nil || st.pbTypeData.count > 0) ? 1 : 0;
        }
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSInteger (*)(UIPasteboard *, SEL))orig)(self, _cmd) : 0;
}

static NSArray<NSDictionary<NSString *, id> *> *hook_UIPB_items(UIPasteboard *self, SEL _cmd) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        if (mode == PTPasteboardModeBlocked) return @[];
        PTContainerClipboardStore *st = [PTContainerClipboardStore sharedStore];
        @synchronized (st) {
            NSMutableDictionary *item = [NSMutableDictionary dictionary];
            if (st.pbString) item[@"public.utf8-plain-text"] = st.pbString;
            if (st.pbURL) item[@"public.url"] = st.pbURL;
            [item addEntriesFromDictionary:st.pbTypeData];
            return item.count > 0 ? @[item] : @[];
        }
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSArray *(*)(UIPasteboard *, SEL))orig)(self, _cmd) : @[];
}

static void hook_UIPB_setItems(UIPasteboard *self, SEL _cmd, NSArray<NSDictionary<NSString *, id> *> *items) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        if (mode == PTPasteboardModeBlocked) return;
        PTContainerClipboardStore *st = [PTContainerClipboardStore sharedStore];
        @synchronized (st) {
            st.pbString = nil;
            st.pbURL = nil;
            [st.pbTypeData removeAllObjects];
            NSDictionary *first = items.firstObject;
            if ([first isKindOfClass:[NSDictionary class]]) {
                for (NSString *k in first) {
                    id v = first[k];
                    if ([v isKindOfClass:[NSString class]]) st.pbString = v;
                    else if ([v isKindOfClass:[NSURL class]]) st.pbURL = v;
                    else if ([v isKindOfClass:[NSData class]]) st.pbTypeData[k] = v;
                }
            }
            st.pbChangeCount++;
            [st saveToDisk];
        }
        return;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    if (orig) ((void (*)(UIPasteboard *, SEL, NSArray *))orig)(self, _cmd, items);
}

static void hook_UIPB_setItemsOptions(UIPasteboard *self, SEL _cmd, NSArray<NSDictionary<NSString *, id> *> *items, NSDictionary *options) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        hook_UIPB_setItems(self, @selector(setItems:), items);
        return;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    if (orig) ((void (*)(UIPasteboard *, SEL, NSArray *, NSDictionary *))orig)(self, _cmd, items, options);
}

static NSData *hook_UIPB_dataForType(UIPasteboard *self, SEL _cmd, NSString *pasteboardType) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        if (mode == PTPasteboardModeBlocked || !pasteboardType) return nil;
        PTContainerClipboardStore *st = [PTContainerClipboardStore sharedStore];
        @synchronized (st) {
            if (st.pbTypeData[pasteboardType]) return st.pbTypeData[pasteboardType];
            if (st.pbString && ([pasteboardType containsString:@"text"] || [pasteboardType containsString:@"string"])) {
                return [st.pbString dataUsingEncoding:NSUTF8StringEncoding];
            }
            return nil;
        }
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSData *(*)(UIPasteboard *, SEL, NSString *))orig)(self, _cmd, pasteboardType) : nil;
}

static void hook_UIPB_setDataForType(UIPasteboard *self, SEL _cmd, NSData *data, NSString *pasteboardType) {
    PTPasteboardMode mode;
    if (pt_should_intercept_pb(self, &mode)) {
        if (mode == PTPasteboardModeBlocked || !pasteboardType) return;
        PTContainerClipboardStore *st = [PTContainerClipboardStore sharedStore];
        @synchronized (st) {
            if (data) st.pbTypeData[pasteboardType] = data;
            else [st.pbTypeData removeObjectForKey:pasteboardType];
            st.pbChangeCount++;
            [st saveToDisk];
        }
        return;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    if (orig) ((void (*)(UIPasteboard *, SEL, NSData *, NSString *))orig)(self, _cmd, data, pasteboardType);
}

void PTInstallSDKAndPasteboardIsolationHooks(void) {
    gRealGeneralPasteboard = [UIPasteboard generalPasteboard];
    Class pbBase = [UIPasteboard class];

    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(string), (IMP)hook_UIPB_string);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(setString:), (IMP)hook_UIPB_setString);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(strings), (IMP)hook_UIPB_strings);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(setStrings:), (IMP)hook_UIPB_setStrings);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(URL), (IMP)hook_UIPB_URL);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(setURL:), (IMP)hook_UIPB_setURL);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(hasStrings), (IMP)hook_UIPB_hasStrings);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(hasURLs), (IMP)hook_UIPB_hasURLs);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(hasImages), (IMP)hook_UIPB_hasImages);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(changeCount), (IMP)hook_UIPB_changeCount);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(numberOfItems), (IMP)hook_UIPB_numberOfItems);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(items), (IMP)hook_UIPB_items);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(setItems:), (IMP)hook_UIPB_setItems);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(setItems:options:), (IMP)hook_UIPB_setItemsOptions);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(dataForPasteboardType:), (IMP)hook_UIPB_dataForType);
    PTHookClassClusterInstanceMethods(pbBase, gRealGeneralPasteboard, @selector(setData:forPasteboardType:), (IMP)hook_UIPB_setDataForType);
}

// ============================================================================
// 2. IMPLEMENTACJA PTIsolationManager (ZARZĄDZANIE I CZYSZCZENIE KONTENERA)
// ============================================================================

@implementation PTIsolationManager

+ (void)clearIsolatedHTTPCookiesAndCache {
    PTClearNetworkAndWebCachesInternal(nil);
}

+ (void)clearIsolatedWebKitDataWithCompletion:(void (^)(void))completion {
    PTClearNetworkAndWebCachesInternal(completion);
}

+ (BOOL)rotateAndPurgeAnalyticsSDKState {
    PTConfig *cfg = PTConfig.sharedConfig;
    if (![cfg isCurrentContainer]) return NO;
    PTConfig *next = [PTConfig new];
    if (![next.guestRoot isEqual:cfg.guestRoot]) return NO;
    [next applyDictionary:cfg.toDictionary];
    [next rotateAllIdentifiersAndNamespaces];
    if (![next activateProfileWithError:nil]) return NO;

    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *root = cfg.guestRoot;
    NSArray<NSString *> *sdkRelativePaths = @[
        @"Library/Application Support/Google/FIRInstallations",
        @"Library/Application Support/Google/Measurement",
        @"Library/Application Support/com.google.fira",
        @"Library/Application Support/AppsFlyer",
        @"Library/Application Support/Adjust",
        @"Library/Application Support/Amplitude",
        @"Library/Application Support/Mixpanel",
        @"Library/Caches/com.google.fira",
        @"Library/Caches/com.facebook.sdk",
        @"Documents/fb_analytics"
    ];
    for (NSString *rel in sdkRelativePaths) {
        NSString *full = [root stringByAppendingPathComponent:rel];
        if ([cfg ownsPath:full] && [fm fileExistsAtPath:full]) {
            [fm removeItemAtPath:full error:nil];
        }
    }

    if ([cfg isCurrentContainer]) [[PTContainerClipboardStore sharedStore] clearContents];
    return YES;
}

+ (NSUInteger)purgeContainerAppCachesAndTemp {
    NSFileManager *fm = [NSFileManager defaultManager];
    PTConfig *cfg = PTConfig.sharedConfig;
    NSString *root = cfg.guestRoot;
    NSUInteger removedCount = 0;

    for (NSString *relDir in @[@"Library/Caches", @"tmp"]) {
        NSString *targetDir = [root stringByAppendingPathComponent:relDir];
        if (![cfg ownsPath:targetDir]) continue; // LC może wiązać tmp z hostem.
        NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:targetDir error:nil];
        for (NSString *item in items) {
            if ([item hasPrefix:@"PTContainerClipboard"]) continue;
            NSString *itemPath = [targetDir stringByAppendingPathComponent:item];
            if ([fm removeItemAtPath:itemPath error:nil]) {
                removedCount++;
            }
        }
    }
    return removedCount;
}

+ (NSDictionary<NSString *, NSString *> *)currentIsolationStatusSummary {
    PTConfig *cfg = [PTConfig sharedConfig];
    BOOL supportsPersistentWKUUID = [WKWebsiteDataStore respondsToSelector:@selector(dataStoreForIdentifier:)];
    NSString *wkDesc = PTLCfg(cfg, @"Disabled (shared default)", @"Wyłączony (domyślny współdzielony)");
    if (cfg.webkitIsolationMode == PTWebKitIsolationModePersistentPerContainer) {
        wkDesc = supportsPersistentWKUUID
            ? [NSString stringWithFormat:PTLCfg(cfg, @"Persistent iOS 17+ UUID (%@)", @"Trwały UUID iOS 17+ (%@)"), cfg.webkitDataStoreUUID]
            : PTLCfg(cfg, @"Ephemeral RAM (iOS <17 fallback)", @"Ephemeral RAM (fallback iOS <17)");
    } else if (cfg.webkitIsolationMode == PTWebKitIsolationModeEphemeralMemoryOnly) {
        wkDesc = @"Ephemeral RAM-Only (nonPersistentDataStore)";
    }

    return @{
        @"Container ID": [PTConfig containerIdentifier],
        @"Container Path": [PTConfig containerRootPath],
        @"LiveContainer Env": [PTConfig isRunningInLiveContainer] ? PTLCfg(cfg, @"Detected (active)", @"Wykryto (aktywny)") : @"Standalone Sandbox",
        @"JIT (CS_DEBUGGED)": PTIsJITEnabled() ? PTLCfg(cfg, @"Active", @"Aktywny") : PTLCfg(cfg, @"JIT-less Mode (GOT + ObjC)", @"Tryb JIT-less (GOT + ObjC)"),
        @"Keychain & SDK Namespace": cfg.isolateKeychainNamespace ? (cfg.keychainNamespaceId ?: PTLCfg(cfg, @"active", @"aktywny")) : PTLCfg(cfg, @"LC Default Only", @"Tylko LC Domyślny"),
        @"WKWebsiteDataStore": wkDesc,
        PTLCfg(cfg, @"Private Safari Sign-In", @"Prywatne logowanie Safari"): cfg.privateWebAuthentication ? PTLCfg(cfg, @"Enabled", @"Włączone") : PTLCfg(cfg, @"App default", @"Według aplikacji"),
        @"HTTP Cookies": cfg.isolateHTTPCookies ? PTLCfg(cfg, @"Native isolated CFNetwork + container plist", @"Natywny izolowany CFNetwork + plik w kontenerze") : PTLCfg(cfg, @"System nsurlstoraged", @"Systemowy nsurlstoraged"),
        @"HTTP Cache": cfg.isolateHTTPURLCache ? PTLCfg(cfg, @"Dedicated PTURLCache in container", @"Dedykowany PTURLCache w kontenerze") : PTLCfg(cfg, @"Default NSURLCache", @"Domyślny NSURLCache"),
        @"UIPasteboard": (cfg.pasteboardMode == PTPasteboardModeContainerIsolated) ? PTLCfg(cfg, @"Isolated per container", @"Izolowany per kontener") :
                         ((cfg.pasteboardMode == PTPasteboardModeBlocked) ? PTLCfg(cfg, @"Blocked", @"Zablokowany") : PTLCfg(cfg, @"System shared", @"Systemowy"))
    };
}

@end

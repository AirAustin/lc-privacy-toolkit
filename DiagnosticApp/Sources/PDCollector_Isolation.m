#import "PDIsolationMarkers.h"
#import "PDLocalization.h"
#import "PDCollector.h"
#import "PDScreenDiagnostics.h"

#import <Security/Security.h>
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

@interface WKWebsiteDataStore (PDiOS17Inspect)
@property (nonatomic, readonly, nullable) NSUUID *identifier;
@end

// Pomocniczy delegat WKWebView do rzeczywistego odczytu parametrów JS po załadowaniu pustego dokumentu HTML
@interface PDWebKitJSProbeRunner : NSObject <WKNavigationDelegate>
@property (nonatomic, strong, nullable) WKWebView *webView;
@property (nonatomic, copy, nullable) void (^completion)(NSDictionary * _Nullable jsValues);
@property (nonatomic, assign) BOOL finished;
@property (nonatomic, copy) NSString *token;
- (void)startWithCompletion:(void (^)(NSDictionary * _Nullable jsValues))completion;
@end

@implementation PDWebKitJSProbeRunner

- (void)startWithCompletion:(void (^)(NSDictionary * _Nullable))completion {
    self.completion = completion;
    self.finished = NO;

    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    CGRect vp = [PDScreenDiagnostics activeContentViewportBounds];
    self.webView = [[WKWebView alloc] initWithFrame:vp configuration:cfg];
    self.webView.navigationDelegate = self;

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf finishWithResult:nil];
    });

    [self.webView loadHTMLString:@"<!DOCTYPE html><html><head><meta charset='utf-8'></head><body></body></html>"
                         baseURL:[NSURL URLWithString:@"https://diagnostic.local/"]];
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    (void)navigation;
    NSString *js = @"(function(){"
        @"var lsCount = -1; try { lsCount = window.localStorage ? window.localStorage.length : -1; } catch(e){}"
        @"var idbAvail = false; try { idbAvail = !!window.indexedDB; } catch(e){}"
        @"var tz = '?'; try { tz = Intl.DateTimeFormat().resolvedOptions().timeZone; } catch(e){}"
        @"var dark = false; try { dark = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches; } catch(e){}"
        @"return JSON.stringify({"
        @"  ua: navigator.userAgent || '',"
        @"  lang: navigator.language || '',"
        @"  langs: (navigator.languages || []).join(', '),"
        @"  cores: navigator.hardwareConcurrency || 0,"
        @"  sw: screen.width || 0,"
        @"  sh: screen.height || 0,"
        @"  iw: window.innerWidth || 0,"
        @"  ih: window.innerHeight || 0,"
        @"  dpr: window.devicePixelRatio || 1,"
        @"  tz: tz,"
        @"  dark: dark,"
        @"  lsCount: lsCount,"
        @"  idb: idbAvail"
        @"});"
        @"})();";

    __weak typeof(self) weakSelf = self;
    [webView evaluateJavaScript:js completionHandler:^(id result, NSError *error) {
        (void)error;
        NSDictionary *parsed = nil;
        if ([result isKindOfClass:[NSString class]]) {
            NSData *d = [(NSString *)result dataUsingEncoding:NSUTF8StringEncoding];
            id obj = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
            if ([obj isKindOfClass:[NSDictionary class]]) {
                parsed = (NSDictionary *)obj;
            }
        }
        if (!weakSelf || weakSelf.finished) return;
        [webView callAsyncJavaScript:PDWebMarkerScript() arguments:@{@"token":weakSelf.token ?: @""}
            inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id values, NSError *jsError) {
                NSMutableDictionary *results = [parsed mutableCopy] ?: [NSMutableDictionary dictionary];
                if (!jsError && [values isKindOfClass:NSDictionary.class]) results[@"markers"] = values;
                [weakSelf finishWithResult:results];
            }];
    }];
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    (void)webView; (void)navigation; (void)error;
    [self finishWithResult:nil];
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    (void)webView; (void)navigation; (void)error;
    [self finishWithResult:nil];
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    (void)webView;
    [self finishWithResult:nil];
}

- (void)finishWithResult:(NSDictionary *)res {
    if (self.finished) return;
    self.finished = YES;
    WKWebView *wvToRelease = self.webView;
    wvToRelease.navigationDelegate = nil;
    self.webView = nil;
    // Odłóż dealokację WKWebView na kolejny cykl kolejki głównej, aby nie niszczyć WebPageProxy C++ wewnątrz jego własnego callbacku evaluateJavaScript!
    if (wvToRelease) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [wvToRelease stopLoading];
        });
    }
    if (self.completion) {
        void (^cb)(NSDictionary *) = self.completion;
        self.completion = nil;
        cb(res);
    }
}

@end

static NSMutableSet<PDWebKitJSProbeRunner *> *gActiveRunners = nil;

static void PDIsolationRead(NSString *token,
                            BOOL writeClipboard,
                            void (^completion)(NSArray<PDProbeEntry *> *entries, NSDictionary * _Nullable jsPayload)) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSMutableArray<PDProbeEntry *> *out = [NSMutableArray array];
        NSString *catIso = PDL(@"6. Data & Storage Isolation State", @"6. Stan Izolacji Danych i Magazynów");
        NSString *catWeb = PDL(@"7. WebKit Environment (WKWebView & Stores)", @"7. Środowisko WebKit (WKWebView & Magazyny)");

        NSMutableArray *markers = [NSMutableArray array];
        PDNativeMarkers(markers, token, writeClipboard);
        // 1. Documents, Caches, Home, App Groups (tylko odczyt ścieżek i liczby plików)
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *homePath = NSHomeDirectory();
        NSString *docsPath = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject ?: @"";
        NSString *cachesPath = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject ?: @"";
        NSString *tmpPath = NSTemporaryDirectory();

        NSUInteger docsCount = [[fm contentsOfDirectoryAtPath:docsPath error:nil] count];
        NSUInteger cachesCount = [[fm contentsOfDirectoryAtPath:cachesPath error:nil] count];

        [out addObject:[PDProbeEntry entryWithId:@"iso.fs.home_documents"
                                        category:catIso
                                   parameterName:PDL(@"Documents (Directory Isolation)", @"Documents (Izolacja katalogu)")
                                     apiCallName:@"NSHomeDirectory() & NSDocumentDirectory"
                                        rawValue:[NSString stringWithFormat:@"container=%@ | docsItems=%lu",
                                                  [homePath lastPathComponent], (unsigned long)docsCount]]];

        [out addObject:[PDProbeEntry entryWithId:@"iso.fs.app_caches_tmp"
                                        category:catIso
                                   parameterName:PDL(@"App Caches & tmp", @"Cache aplikacji & tmp")
                                     apiCallName:@"NSCachesDirectory & NSTemporaryDirectory()"
                                        rawValue:[NSString stringWithFormat:@"cachesDir=.../%@/%@ (items=%lu) | tmp=.../%@",
                                                  [[cachesPath stringByDeletingLastPathComponent] lastPathComponent],
                                                  [cachesPath lastPathComponent],
                                                  (unsigned long)cachesCount,
                                                  [tmpPath lastPathComponent]]]];

        NSURL *groupURL = [fm containerURLForSecurityApplicationGroupIdentifier:@"group.com.privacytoolkit.diagtest"];
        [out addObject:[PDProbeEntry entryWithId:@"iso.fs.app_group_url"
                                        category:catIso
                                   parameterName:PDL(@"App Group Container", @"Kontener App Group")
                                     apiCallName:@"containerURLForSecurityApplicationGroupIdentifier:"
                                        rawValue:groupURL ? [NSString stringWithFormat:@".../%@/%@",
                                                             [[groupURL.path stringByDeletingLastPathComponent] lastPathComponent],
                                                             [groupURL.path lastPathComponent]]
                                                          : PDL(@"(nil - missing host entitlement or no redirect)", @"(nil - brak uprawnienia hosta lub brak przekierowania)")]];

        // 2. UserDefaults
        NSDictionary *udRep = [[NSUserDefaults standardUserDefaults] dictionaryRepresentation];
        [out addObject:[PDProbeEntry entryWithId:@"iso.userdefaults.standard"
                                        category:catIso
                                   parameterName:@"UserDefaults"
                                     apiCallName:@"NSUserDefaults.standardUserDefaults"
                                        rawValue:[NSString stringWithFormat:@"visibleKeys=%lu", (unsigned long)udRep.count]]];

        // 3. Keychain (tylko odczyt atrybutów istniejących wpisów kSecClassGenericPassword)
        NSDictionary *kcQuery = @{
            (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
            (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitAll,
            (__bridge id)kSecReturnAttributes: @YES
        };
        CFTypeRef kcResult = NULL;
        OSStatus kcStatus = SecItemCopyMatching((__bridge CFDictionaryRef)kcQuery, &kcResult);
        NSArray *kcItems = (kcStatus == errSecSuccess && kcResult) ? (__bridge_transfer NSArray *)kcResult : @[];
        if (kcStatus != errSecSuccess && kcResult) CFRelease(kcResult);

        NSMutableArray<NSString *> *kcServices = [NSMutableArray array];
        for (NSDictionary *attr in kcItems) {
            if ([attr isKindOfClass:[NSDictionary class]] && attr[(__bridge id)kSecAttrService]) {
                [kcServices addObject:[NSString stringWithFormat:@"%@", attr[(__bridge id)kSecAttrService]]];
            }
        }
        [out addObject:[PDProbeEntry entryWithId:@"iso.keychain.generic_passwords"
                                        category:catIso
                                   parameterName:@"Keychain"
                                     apiCallName:@"SecItemCopyMatching(kSecClassGenericPassword)"
                                        rawValue:[NSString stringWithFormat:@"status=%d | visibleItems=%lu | services=[%@]",
                                                  (int)kcStatus,
                                                  (unsigned long)kcItems.count,
                                                  [kcServices componentsJoinedByString:@", "]]]];

        // 4. Cookies HTTP & Cache HTTP
        NSHTTPCookieStorage *httpCookies = [NSHTTPCookieStorage sharedHTTPCookieStorage];
        NSURLSessionConfiguration *defSess = [NSURLSessionConfiguration defaultSessionConfiguration];
        [out addObject:[PDProbeEntry entryWithId:@"iso.http.cookies"
                                        category:catIso
                                   parameterName:PDL(@"HTTP Cookies", @"Cookies HTTP")
                                     apiCallName:@"NSHTTPCookieStorage.sharedHTTPCookieStorage"
                                        rawValue:[NSString stringWithFormat:@"store=%p (%@) | sessionStore=%p | cookies=%lu",
                                                  (void *)httpCookies,
                                                  NSStringFromClass([httpCookies class]),
                                                  (void *)defSess.HTTPCookieStorage,
                                                  (unsigned long)httpCookies.cookies.count]]];

        NSURLCache *urlCache = [NSURLCache sharedURLCache];
        [out addObject:[PDProbeEntry entryWithId:@"iso.http.urlcache"
                                        category:catIso
                                   parameterName:PDL(@"HTTP Cache", @"Cache HTTP")
                                     apiCallName:@"NSURLCache.sharedURLCache"
                                        rawValue:[NSString stringWithFormat:@"diskCap=%.1f MB | memCap=%.1f MB | diskUsage=%lu B",
                                                  (double)urlCache.diskCapacity / (1024.0 * 1024.0),
                                                  (double)urlCache.memoryCapacity / (1024.0 * 1024.0),
                                                  (unsigned long)urlCache.currentDiskUsage]]];

        // 5. UIPasteboard (bez odczytu tekstu, jedynie klasa i metadane hasStrings/changeCount)
        UIPasteboard *pb = [UIPasteboard generalPasteboard];
        [out addObject:[PDProbeEntry entryWithId:@"iso.uipasteboard.general"
                                        category:catIso
                                   parameterName:PDL(@"Pasteboard (UIPasteboard)", @"Schowek (UIPasteboard)")
                                     apiCallName:@"UIPasteboard.generalPasteboard (class / changeCount)"
                                        rawValue:[NSString stringWithFormat:@"class=%@ | changeCount=%ld | hasStrings=%d",
                                                  NSStringFromClass([pb class]),
                                                  (long)pb.changeCount,
                                                  pb.hasStrings]]];

        // 6. WKWebsiteDataStore (Cookies WebKit, LocalStorage, IndexedDB, Cache WebKit)
        WKWebsiteDataStore *wkStore = [WKWebsiteDataStore defaultDataStore];
        NSString *wkUUIDStr = PDL(@"n/a (< iOS 17 or default)", @"n/a (< iOS 17 lub domyślny)");
        if ([wkStore respondsToSelector:@selector(identifier)] && wkStore.identifier != nil) {
            wkUUIDStr = wkStore.identifier.UUIDString;
        }
        [out addObject:[PDProbeEntry entryWithId:@"iso.webkit.datastore_identity"
                                        category:catIso
                                   parameterName:@"WKWebsiteDataStore"
                                     apiCallName:@"+[WKWebsiteDataStore defaultDataStore] (persistent & UUID)"
                                        rawValue:[NSString stringWithFormat:@"isPersistent=%@ | storeUUID=%@",
                                                  wkStore.isPersistent ? @"YES" : @"NO (Ephemeral RAM)",
                                                  wkUUIDStr]]];

        dispatch_group_t grp = dispatch_group_create();
        WKHTTPCookieStore *wkCookieStore = wkStore.httpCookieStore;

        // Wszystkie trzy zakończenia i limit czasu działają na głównej kolejce.
        // Po upływie limitu spóźniona odpowiedź nie może drugi raz opuścić grupy.
        __block BOOL cookiesPending = YES, recordsPending = YES;
        __block NSString *cookieCount = @"timeout", *recordCount = @"timeout";
        dispatch_group_enter(grp);
        __block NSString *wkToken = PDL(@"Error: WebKit timeout", @"Błąd czasu WebKit");
        void (^readCookies)(void) = ^{
            if (!cookiesPending) return;
            [wkCookieStore getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
                if (!cookiesPending) return;
                cookiesPending = NO;
                wkToken = PDCookieToken(cookies, @"pd_web_marker");
                cookieCount = @(cookies.count).stringValue;
                dispatch_group_leave(grp);
            }];
        };
        NSHTTPCookie *cookie = token ? PDTestCookie(@"pd_web_marker", token) : nil;
        if (cookie) [wkCookieStore setCookie:cookie completionHandler:readCookies];
        else readCookies();

        __block NSString *wkTypesSummary = PDL(@"none", @"brak");
        dispatch_group_enter(grp);
        NSSet<NSString *> *types = [NSSet setWithArray:@[
            WKWebsiteDataTypeCookies,
            WKWebsiteDataTypeLocalStorage,
            WKWebsiteDataTypeIndexedDBDatabases,
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache
        ]];
        [wkStore fetchDataRecordsOfTypes:types completionHandler:^(NSArray<WKWebsiteDataRecord *> *records) {
            (void)wkStore;
            if (!recordsPending) return;
            recordsPending = NO;
            recordCount = @(records.count).stringValue;
            NSMutableSet<NSString *> *foundDomains = [NSMutableSet set];
            for (WKWebsiteDataRecord *rec in records) {
                if (rec.displayName) [foundDomains addObject:rec.displayName];
            }
            if (foundDomains.count > 0) {
                wkTypesSummary = [[foundDomains allObjects] componentsJoinedByString:@", "];
            }
            dispatch_group_leave(grp);
        }];

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (cookiesPending) {
                cookiesPending = NO;
                dispatch_group_leave(grp);
            }
            if (recordsPending) {
                recordsPending = NO;
                dispatch_group_leave(grp);
            }
        });

        __block NSDictionary *jsResult = nil;
        if (!gActiveRunners) gActiveRunners = [NSMutableSet set];
        PDWebKitJSProbeRunner *runner = [[PDWebKitJSProbeRunner alloc] init];
        runner.token = token;
        [gActiveRunners addObject:runner];

        dispatch_group_enter(grp);
        [runner startWithCompletion:^(NSDictionary * _Nullable jsValues) {
            jsResult = jsValues;
            [gActiveRunners removeObject:runner];
            dispatch_group_leave(grp);
        }];

        dispatch_group_notify(grp, dispatch_get_main_queue(), ^{
            [out addObject:[PDProbeEntry entryWithId:@"iso.webkit.cookies_records"
                                            category:catIso
                                       parameterName:PDL(@"WebKit Cookies / LocalStorage / IndexedDB / Cache", @"Cookies WebKit / LocalStorage / IndexedDB / Cache")
                                         apiCallName:@"WKHTTPCookieStore & fetchDataRecordsOfTypes:"
                                            rawValue:[NSString stringWithFormat:@"wkCookies=%@ | dataRecords=%@ (%@)",
                                                      cookieCount,
                                                      recordCount,
                                                      wkTypesSummary]]];

            if (jsResult[@"ua"]) {
                [out addObject:[PDProbeEntry entryWithId:@"webkit.js.userAgent"
                                                category:catWeb
                                           parameterName:@"WebKit JS User-Agent"
                                             apiCallName:@"WKWebView JS: navigator.userAgent"
                                                rawValue:[NSString stringWithFormat:@"%@", jsResult[@"ua"] ?: @""]]];

                [out addObject:[PDProbeEntry entryWithId:@"webkit.js.languages_tz"
                                                category:catWeb
                                           parameterName:PDL(@"WebKit JS Languages & Time Zone", @"WebKit JS Języki i Strefa Czasowa")
                                             apiCallName:@"WKWebView JS: navigator.languages & Intl.timeZone"
                                                rawValue:[NSString stringWithFormat:@"lang=%@ | langs=[%@] | tz=%@",
                                                          jsResult[@"lang"], jsResult[@"langs"], jsResult[@"tz"]]]];

                [out addObject:[PDProbeEntry entryWithId:@"webkit.js.screen_cores_dark"
                                                category:catWeb
                                           parameterName:PDL(@"WebKit JS Screen, CPU & Dark Mode", @"WebKit JS Ekran, CPU i Dark Mode")
                                             apiCallName:@"WKWebView JS: screen / innerWidth / hardwareConcurrency / dark"
                                                rawValue:[NSString stringWithFormat:@"%@x%@ @ %@x | viewport=%@x%@ | cores=%@ | dark=%@ | IDB=%@ | LS_len=%@",
                                                          jsResult[@"sw"], jsResult[@"sh"], jsResult[@"dpr"],
                                                          jsResult[@"iw"], jsResult[@"ih"],
                                                          jsResult[@"cores"], jsResult[@"dark"],
                                                          jsResult[@"idb"], jsResult[@"lsCount"]]]];
            } else {
                [out addObject:[PDProbeEntry entryWithId:@"webkit.js.timeout"
                                                category:catWeb
                                           parameterName:PDL(@"WebKit JS Environment", @"WebKit JS Środowisko")
                                             apiCallName:@"WKWebView evaluateJavaScript"
                                                rawValue:PDL(@"(WebKit XPC timeout exceeded)", @"(Przekroczono limit czasu XPC WebKit)")]];
            }

            PDMarker(markers, @"WKHTTPCookieStore", @"WebKit · cookies", wkToken);
            NSDictionary *web = jsResult[@"markers"];
            PDMarker(markers, @"localStorage", @"WebKit · LocalStorage", web[@"local"] ?: PDL(@"Error: WebKit", @"Błąd WebKit"));
            PDMarker(markers, @"indexedDB", @"WebKit · IndexedDB", web[@"idb"] ?: PDL(@"Error: WebKit", @"Błąd WebKit"));
            PDMarker(markers, @"CacheStorage", @"WebKit · Cache Storage", web[@"cache"] ?: PDL(@"Error: WebKit", @"Błąd WebKit"));
            [out addObjectsFromArray:markers];
            if (completion) {
                completion([out copy], jsResult);
            }
        });
    });
}

void PDCollectIsolationAndWebKitProbesAsync(void (^completion)(NSArray<PDProbeEntry *> *entries)) {
    PDIsolationRead(nil, NO, ^(NSArray<PDProbeEntry *> *entries, NSDictionary * _Nullable jsPayload) {
        (void)jsPayload;
        if (completion) completion(entries);
    });
}

@implementation PDCollector

+ (void)collectFullSnapshotWithCompletion:(void (^)(PDSnapshot *snapshot))completion {
    [self collectSnapshotWithToken:nil writeClipboard:NO completion:completion];
}

+ (void)collectSnapshotWithToken:(NSString *)token writeClipboard:(BOOL)writeClipboard
                      completion:(void (^)(PDSnapshot *snapshot))completion {
    NSMutableArray<PDProbeEntry *> *allEntries = [NSMutableArray arrayWithCapacity:120];

    PDCollectSystemAndHardwareProbes(allEntries);
    PDCollectLocaleAndUIProbes(allEntries);
    PDCollectIdentifiersSensorsAndNetProbes(allEntries);

    PDIsolationRead(token, writeClipboard, ^(NSArray<PDProbeEntry *> *asyncEntries, NSDictionary * _Nullable jsPayload) {
        PDScreenGeometrySnapshot *geo = [PDScreenDiagnostics captureLiveGeometryWithWebKitPayload:jsPayload];
        [PDScreenDiagnostics appendProbesFromGeometry:geo toEntries:allEntries];
        [allEntries addObjectsFromArray:asyncEntries];

        NSISO8601DateFormatter *isoFmt = [[NSISO8601DateFormatter alloc] init];
        PDSnapshot *snap = [[PDSnapshot alloc] init];
        snap.capturedAtISO = [isoFmt stringFromDate:[NSDate date]];
        snap.entries = [allEntries copy];
        snap.screenGeometry = geo;

        if (completion) {
            completion(snap);
        }
    });
}

@end

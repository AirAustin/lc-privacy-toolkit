#import "PDIsolationMarkers.h"
#import "PDLocalization.h"
#import <Security/Security.h>
#import <UIKit/UIKit.h>

static NSString *const domain = @"diagnostic.local";
static NSString *const key = @"PrivacyDiag.Isolation.v1";

void PDMarker(NSMutableArray *out, NSString *identifier, NSString *name, id value) {
    if ([value isKindOfClass:NSData.class])
        value = [[NSString alloc] initWithData:value encoding:NSUTF8StringEncoding] ?: PDL(@"Error: invalid data", @"Błąd danych");
    NSString *result = PDL(@"No marker", @"Brak znacznika");
    if ([value isKindOfClass:NSString.class]) {
        BOOL valid = [value hasPrefix:@"PD-"] && [[NSUUID alloc] initWithUUIDString:[value substringFromIndex:3]] != nil;
        BOOL isErr = [value hasPrefix:@"Błąd"] || [value hasPrefix:@"Error"];
        result = (valid || isErr) ? value : PDL(@"Error: invalid marker format", @"Błąd formatu znacznika");
    }
    [out addObject:[PDProbeEntry entryWithId:[@"marker." stringByAppendingString:identifier]
        category:PDL(@"8. Isolation Test", @"8. Test izolacji") parameterName:name apiCallName:identifier rawValue:result]];
}

NSHTTPCookie *PDTestCookie(NSString *name, NSString *token) {
    return [NSHTTPCookie cookieWithProperties:@{NSHTTPCookieName:name, NSHTTPCookieValue:token,
        NSHTTPCookieDomain:domain, NSHTTPCookiePath:@"/", NSHTTPCookieSecure:@"TRUE",
        NSHTTPCookieExpires:[NSDate dateWithTimeIntervalSinceNow:7*86400]}];
}

NSString *PDCookieToken(NSArray<NSHTTPCookie *> *cookies, NSString *name) {
    for (NSHTTPCookie *c in cookies)
        if ([c.name isEqual:name] && ([c.domain isEqual:domain] || [c.domain isEqual:@".diagnostic.local"])) return c.value;
    return nil;
}

static id PDKeychain(NSString *token) {
    NSDictionary *query = @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService:@"com.privacytoolkit.diagnostic.marker", (__bridge id)kSecAttrAccount:key};
    OSStatus status;
    if (token) {
        NSDictionary *data = @{(__bridge id)kSecValueData:[token dataUsingEncoding:NSUTF8StringEncoding]};
        NSMutableDictionary *add = [query mutableCopy];
        [add addEntriesFromDictionary:data];
        add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly;
        status = SecItemAdd((__bridge CFDictionaryRef)add, NULL);
        if (status == errSecDuplicateItem)
            status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)data);
        if (status) return [NSString stringWithFormat:PDL(@"Error writing %d", @"Błąd zapisu %d"), (int)status];
    }
    NSMutableDictionary *read = [query mutableCopy];
    read[(__bridge id)kSecReturnData] = @YES;
    read[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef value = NULL;
    status = SecItemCopyMatching((__bridge CFDictionaryRef)read, &value);
    if (!status) return CFBridgingRelease(value);
    return status == errSecItemNotFound ? nil : [NSString stringWithFormat:PDL(@"Error reading %d", @"Błąd odczytu %d"), (int)status];
}

static id PDFile(NSURL *dir, NSData *data) {
    if (!dir) return PDL(@"Error accessing directory", @"Błąd dostępu do katalogu");
    NSURL *url = [dir URLByAppendingPathComponent:@"PrivacyDiag-Isolation-v1.txt"];
    NSError *err = nil;
    if (data && ![data writeToURL:url options:NSDataWritingAtomic error:&err])
        return [NSString stringWithFormat:PDL(@"Error writing %ld", @"Błąd zapisu %ld"), (long)err.code];
    NSData *read = [NSData dataWithContentsOfURL:url options:0 error:&err];
    if (!read && err.code != NSFileReadNoSuchFileError)
        return [NSString stringWithFormat:PDL(@"Error reading %ld", @"Błąd odczytu %ld"), (long)err.code];
    return read;
}

void PDNativeMarkers(NSMutableArray *out, NSString *token, BOOL writeClipboard) {
    NSData *data = [token dataUsingEncoding:NSUTF8StringEncoding];
    NSFileManager *fm = NSFileManager.defaultManager;
    PDMarker(out, @"Documents", PDL(@"Files · Documents", @"Pliki · Documents"), PDFile([fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject, data));
    PDMarker(out, @"Caches", PDL(@"Files · Caches", @"Pliki · Caches"), PDFile([fm URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject, data));
    PDMarker(out, @"tmp", PDL(@"Files · tmp", @"Pliki · tmp"), PDFile([NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES], data));
    PDMarker(out, @"AppGroup", PDL(@"Files · App Group", @"Pliki · App Group"), PDFile([fm containerURLForSecurityApplicationGroupIdentifier:@"group.com.privacytoolkit.diagtest"], data));
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.privacytoolkit.diagtest"];
    if (token) {
        [defaults setObject:token forKey:key];
        [suite setObject:token forKey:key];
    }
    PDMarker(out, @"NSUserDefaults", @"UserDefaults · standard", [defaults objectForKey:key]);
    PDMarker(out, @"initWithSuiteName", @"UserDefaults · suite", suite ? [suite objectForKey:key] : PDL(@"Error: suite unavailable", @"Błąd suite"));
    CFStringRef cfKey = CFSTR("PrivacyDiag.Isolation.CF.v1");
    if (token) {
        CFPreferencesSetAppValue(cfKey, (__bridge CFStringRef)token, kCFPreferencesCurrentApplication);
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);
    }
    id preference = CFBridgingRelease(CFPreferencesCopyAppValue(cfKey, kCFPreferencesCurrentApplication));
    PDMarker(out, @"CFPreferencesCopyAppValue", PDL(@"CFPreferences · app", @"CFPreferences · aplikacja"), preference);
    for (NSString *prefix in @[@"com.firebase.", @"AppsFlyer.", @"com.adjust.", @"com.facebook.sdk.", @"mixpanel.", @"amplitude.", @"io.branch.", @"OneSignal.", @"io.sentry."]) {
        NSString *sdkKey = [prefix stringByAppendingString:key];
        if (token) [defaults setObject:token forKey:sdkKey];
        PDMarker(out, sdkKey, [PDL(@"Test key · ", @"Klucz testowy · ") stringByAppendingString:[prefix substringToIndex:prefix.length-1]], [defaults objectForKey:sdkKey]);
    }
    PDMarker(out, @"SecItemCopyMatching", @"Keychain", PDKeychain(token));
    NSURL *url = [NSURL URLWithString:@"https://diagnostic.local/privacydiag-marker"];
    NSHTTPCookieStorage *jar = NSHTTPCookieStorage.sharedHTTPCookieStorage;
    NSHTTPCookie *cookie = token ? PDTestCookie(@"pd_http_marker", token) : nil;
    if (cookie) [jar setCookie:cookie];
    PDMarker(out, @"NSHTTPCookieStorage", PDL(@"HTTP Cookies", @"Cookies HTTP"), PDCookieToken([jar cookiesForURL:url], @"pd_http_marker"));
    NSURLCache *cache = NSURLCache.sharedURLCache;
    NSURLRequest *request = [NSURLRequest requestWithURL:url];
    if (data) {
        NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:200 HTTPVersion:@"HTTP/1.1"
            headerFields:@{@"Cache-Control":@"max-age=604800", @"Content-Type":@"text/plain"}];
        [cache storeCachedResponse:[[NSCachedURLResponse alloc] initWithResponse:response data:data] forRequest:request];
    }
    PDMarker(out, @"NSURLCache", PDL(@"HTTP Cache", @"Cache HTTP"), [cache cachedResponseForRequest:request].data);
    NSURLSessionConfiguration *session = NSURLSessionConfiguration.defaultSessionConfiguration;
    PDMarker(out, @"URLSession.cookies", PDL(@"HTTP Session · cookies", @"Sesja HTTP · cookies"), PDCookieToken([session.HTTPCookieStorage cookiesForURL:url], @"pd_http_marker"));
    PDMarker(out, @"URLSession.cache", PDL(@"HTTP Session · cache", @"Sesja HTTP · cache"), [session.URLCache cachedResponseForRequest:request].data);
    NSString *type = @"com.privacytoolkit.diagnostic.marker";
    UIPasteboard *board = UIPasteboard.generalPasteboard;
    if (writeClipboard && data) [board setData:data forPasteboardType:type];
    PDMarker(out, @"UIPasteboard", PDL(@"Pasteboard · optional", @"Schowek · opcjonalny"), [board dataForPasteboardType:type]);
}

// callAsyncJavaScript czeka na zakończenie transakcji. Odczyt nie tworzy trwałej bazy.
NSString *PDWebMarkerScript(void) {
    NSString *errPrefix = PDL(@"Error ", @"Błąd ");
    return [NSString stringWithFormat:
    @"const key='PrivacyDiag.Isolation.v1', path='https://diagnostic.local/privacydiag-marker';"
    @"const check=async fn=>{try{return (await fn())??null}catch(e){return '%@'+e.name}};"
    @"const local=await check(()=>{if(token)localStorage.setItem(key,token);return localStorage.getItem(key)});"
    @"const cache=await check(async()=>{"
        @"if(token){const c=await caches.open(key);await c.put(path,new Response(token))}"
        @"const r=await caches.match(path,{cacheName:key});return r?await r.text():null});"
    @"const idb=await check(()=>new Promise((resolve,reject)=>{"
        @"let absent=false;const open=indexedDB.open(key);"
        @"open.onupgradeneeded=()=>{if(!token){absent=true;open.transaction.abort()}else open.result.createObjectStore('probe')};"
        @"open.onerror=()=>absent?resolve(null):reject(open.error);"
        @"open.onsuccess=()=>{const db=open.result;try{"
            @"const tx=db.transaction('probe',token?'readwrite':'readonly'),store=tx.objectStore('probe');"
            @"if(token)store.put(token,key);const get=store.get(key);"
            @"tx.oncomplete=()=>{db.close();resolve(get.result)};tx.onabort=()=>{db.close();reject(tx.error)}"
        @"}catch(e){db.close();reject(e)}}}));"
    @"return {local,cache,idb};", errPrefix];
}

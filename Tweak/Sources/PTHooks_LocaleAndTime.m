#import "PTHooks.h"
#import "PTConfig.h"
#import "PTHookEngine.h"

#import <CoreFoundation/CoreFoundation.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

@interface NSLocale (PTModernSelectors)
- (nullable NSString *)regionCode;
@end

// ============================================================================
// KOMPOZYCJA IDENTYFIKATORA ICU LOCALE Z UWZGLĘDNIENIEM KALENDARZA I 12/24H
// ============================================================================

static NSString *pt_composed_icu_locale_id(PTConfig *cfg) {
    NSString *base = (cfg.spoofLocale && cfg.localeIdentifier.length > 0) ? cfg.localeIdentifier : @"pl_PL";
    NSMutableArray<NSString *> *keywords = [NSMutableArray array];

    if (cfg.spoofCalendar && cfg.calendarIdentifier.length > 0) {
        [keywords addObject:[NSString stringWithFormat:@"calendar=%@", cfg.calendarIdentifier]];
    }
    if (cfg.spoof24HourFormat) {
        [keywords addObject:(cfg.use24HourFormat ? @"hc=h23" : @"hc=h12")];
    }
    if (keywords.count == 0 || [base containsString:@"@"]) {
        return base;
    }
    return [NSString stringWithFormat:@"%@@%@", base, [keywords componentsJoinedByString:@";"]];
}

// ============================================================================
// NSLocale & CFLocale: JĘZYKI, REGION, LOCALE, SYSTEM JEDNOSTEK, KALENDARZ
// ============================================================================

static IMP orig_NSLocale_preferredLanguages = NULL;
static NSArray<NSString *> *hook_NSLocale_preferredLanguages(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofPreferredLanguages && cfg.preferredLanguages.count > 0) {
        return cfg.preferredLanguages;
    }
    return ((NSArray<NSString *> *(*)(id, SEL))orig_NSLocale_preferredLanguages)(self, _cmd);
}

static IMP orig_NSBundle_preferredLocalizations = NULL;
static NSArray<NSString *> *hook_NSBundle_preferredLocalizations(NSBundle *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofPreferredLanguages && cfg.preferredLanguages.count > 0 && PTEnterHookGuard()) {
        NSArray<NSString *> *avail = [self localizations];
        NSArray<NSString *> *matched = (avail.count > 0)
            ? [NSBundle preferredLocalizationsFromArray:avail forPreferences:cfg.preferredLanguages]
            : cfg.preferredLanguages;
        PTLeaveHookGuard();
        if (matched.count > 0) return matched;
    }
    return ((NSArray<NSString *> *(*)(NSBundle *, SEL))orig_NSBundle_preferredLocalizations)(self, _cmd);
}

static IMP orig_NSLocale_currentLocale = NULL;
static NSLocale *hook_NSLocale_currentLocale(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && (cfg.spoofLocale || cfg.spoofCalendar || cfg.spoof24HourFormat) && PTEnterHookGuard()) {
        NSLocale *loc = [NSLocale localeWithLocaleIdentifier:pt_composed_icu_locale_id(cfg)];
        PTLeaveHookGuard();
        if (loc) return loc;
    }
    return ((NSLocale *(*)(id, SEL))orig_NSLocale_currentLocale)(self, _cmd);
}

static IMP orig_NSLocale_autoupdatingCurrentLocale = NULL;
static NSLocale *hook_NSLocale_autoupdatingCurrentLocale(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && (cfg.spoofLocale || cfg.spoofCalendar || cfg.spoof24HourFormat) && PTEnterHookGuard()) {
        NSLocale *loc = [NSLocale localeWithLocaleIdentifier:pt_composed_icu_locale_id(cfg)];
        PTLeaveHookGuard();
        if (loc) return loc;
    }
    return ((NSLocale *(*)(id, SEL))orig_NSLocale_autoupdatingCurrentLocale)(self, _cmd);
}

static id pt_override_locale_key(NSLocaleKey key, PTConfig *cfg, BOOL *handled) {
    *handled = NO;
    if (!cfg.tweakEnabled || !key) return nil;

    if (cfg.spoofLocale && [key isEqualToString:NSLocaleIdentifier]) {
        *handled = YES;
        return [cfg.localeIdentifier copy];
    }
    if (cfg.spoofRegion && [key isEqualToString:NSLocaleCountryCode]) {
        *handled = YES;
        return [cfg.regionCode copy];
    }
    if (cfg.spoofMeasurementSystem) {
        if ([key isEqualToString:NSLocaleUsesMetricSystem]) {
            *handled = YES;
            return @(cfg.usesMetricSystem);
        }
        if ([key isEqualToString:NSLocaleMeasurementSystem]) {
            *handled = YES;
            return [cfg.measurementSystem ?: (cfg.usesMetricSystem ? @"Metric" : @"U.S.") copy];
        }
    }
    if (cfg.spoofCalendar && [key isEqualToString:NSLocaleCalendar]) {
        if (PTEnterHookGuard()) {
            NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:cfg.calendarIdentifier];
            PTLeaveHookGuard();
            *handled = cal != nil;
            if (cal) return cal;
        }
    }
    return nil;
}

static id hook_NSLocaleCluster_objectForKey(NSLocale *self, SEL _cmd, NSLocaleKey key) {
    BOOL handled = NO;
    id val = pt_override_locale_key(key, [PTConfig sharedConfig], &handled);
    if (handled) return val;
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((id (*)(NSLocale *, SEL, NSLocaleKey))orig)(self, _cmd, key) : nil;
}

static NSString *hook_NSLocaleCluster_localeIdentifier(NSLocale *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    // Zwracamy czysty identyfikator (np. "pl_PL") zamiast wewnętrznego ciągu ICU z modyfikatorami "@calendar=...;hc=..."
    if (cfg.tweakEnabled && cfg.spoofLocale && cfg.localeIdentifier.length > 0) {
        return cfg.localeIdentifier;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSString *(*)(NSLocale *, SEL))orig)(self, _cmd) : @"pl_PL";
}

static NSString *hook_NSLocaleCluster_countryCode(NSLocale *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofRegion && cfg.regionCode.length > 0) {
        return cfg.regionCode;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSString *(*)(NSLocale *, SEL))orig)(self, _cmd) : @"PL";
}

static NSString *hook_NSLocaleCluster_regionCode(NSLocale *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofRegion && cfg.regionCode.length > 0) {
        return cfg.regionCode;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSString *(*)(NSLocale *, SEL))orig)(self, _cmd) : @"PL";
}

static BOOL hook_NSLocaleCluster_usesMetricSystem(NSLocale *self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofMeasurementSystem) {
        return cfg.usesMetricSystem;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((BOOL (*)(NSLocale *, SEL))orig)(self, _cmd) : YES;
}

// CoreFoundation CFLocale (bezpieczne zarządzanie cyklem życia w ARM64 ARC przez CFAutorelease(CFBridgingRetain(...)))
static CFLocaleRef (*orig_CFLocaleCopyCurrent)(void) = NULL;
static CFLocaleRef hook_CFLocaleCopyCurrent(void) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && (cfg.spoofLocale || cfg.spoofCalendar || cfg.spoof24HourFormat) && PTEnterHookGuard()) {
        NSString *locId = pt_composed_icu_locale_id(cfg);
        CFLocaleRef created = CFLocaleCreate(kCFAllocatorDefault, (__bridge CFStringRef)locId);
        PTLeaveHookGuard();
        if (created) return created;
    }
    return orig_CFLocaleCopyCurrent ? orig_CFLocaleCopyCurrent() : NULL;
}

static CFLocaleIdentifier (*orig_CFLocaleGetIdentifier)(CFLocaleRef) = NULL;
static CFLocaleIdentifier hook_CFLocaleGetIdentifier(CFLocaleRef locale) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofLocale && cfg.localeIdentifier.length > 0) {
        NSString *copyId = [cfg.localeIdentifier copy];
        if (copyId) {
            return (CFLocaleIdentifier)CFAutorelease(CFBridgingRetain(copyId));
        }
    }
    return orig_CFLocaleGetIdentifier ? orig_CFLocaleGetIdentifier(locale) : NULL;
}

static CFTypeRef (*orig_CFLocaleGetValue)(CFLocaleRef, CFLocaleKey) = NULL;
static CFTypeRef hook_CFLocaleGetValue(CFLocaleRef locale, CFLocaleKey key) {
    BOOL handled = NO;
    id val = pt_override_locale_key((__bridge NSLocaleKey)key, [PTConfig sharedConfig], &handled);
    if (handled) {
        return val ? CFAutorelease(CFBridgingRetain(val)) : NULL;
    }
    return orig_CFLocaleGetValue ? orig_CFLocaleGetValue(locale, key) : NULL;
}

static CFArrayRef (*orig_CFLocaleCopyPreferredLanguages)(void) = NULL;
static CFArrayRef hook_CFLocaleCopyPreferredLanguages(void) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofPreferredLanguages && cfg.preferredLanguages.count > 0) {
        return CFArrayCreateCopy(kCFAllocatorDefault, (__bridge CFArrayRef)cfg.preferredLanguages);
    }
    return orig_CFLocaleCopyPreferredLanguages ? orig_CFLocaleCopyPreferredLanguages() : NULL;
}

// ============================================================================
// STREFA CZASOWA: NSTimeZone, CFTimeZone oraz bezpieczne wątkowo localtime / localtime_r
// ============================================================================

static IMP orig_NSTimeZone_localTimeZone = NULL;
static NSTimeZone *hook_NSTimeZone_localTimeZone(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofTimeZone && cfg.timeZoneIdentifier.length > 0 && PTEnterHookGuard()) {
        NSTimeZone *tz = [NSTimeZone timeZoneWithName:cfg.timeZoneIdentifier];
        PTLeaveHookGuard();
        if (tz) return tz;
    }
    return ((NSTimeZone *(*)(id, SEL))orig_NSTimeZone_localTimeZone)(self, _cmd);
}

static IMP orig_NSTimeZone_systemTimeZone = NULL;
static NSTimeZone *hook_NSTimeZone_systemTimeZone(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofTimeZone && cfg.timeZoneIdentifier.length > 0 && PTEnterHookGuard()) {
        NSTimeZone *tz = [NSTimeZone timeZoneWithName:cfg.timeZoneIdentifier];
        PTLeaveHookGuard();
        if (tz) return tz;
    }
    return ((NSTimeZone *(*)(id, SEL))orig_NSTimeZone_systemTimeZone)(self, _cmd);
}

static IMP orig_NSTimeZone_defaultTimeZone = NULL;
static NSTimeZone *hook_NSTimeZone_defaultTimeZone(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofTimeZone && cfg.timeZoneIdentifier.length > 0 && PTEnterHookGuard()) {
        NSTimeZone *tz = [NSTimeZone timeZoneWithName:cfg.timeZoneIdentifier];
        PTLeaveHookGuard();
        if (tz) return tz;
    }
    return ((NSTimeZone *(*)(id, SEL))orig_NSTimeZone_defaultTimeZone)(self, _cmd);
}

static CFTimeZoneRef (*orig_CFTimeZoneCopySystem)(void) = NULL;
static CFTimeZoneRef hook_CFTimeZoneCopySystem(void) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofTimeZone && cfg.timeZoneIdentifier.length > 0 && PTEnterHookGuard()) {
        CFTimeZoneRef tz = CFTimeZoneCreateWithName(kCFAllocatorDefault, (__bridge CFStringRef)cfg.timeZoneIdentifier, true);
        PTLeaveHookGuard();
        if (tz) return tz;
    }
    return orig_CFTimeZoneCopySystem ? orig_CFTimeZoneCopySystem() : NULL;
}

static CFTimeZoneRef (*orig_CFTimeZoneCopyDefault)(void) = NULL;
static CFTimeZoneRef hook_CFTimeZoneCopyDefault(void) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofTimeZone && cfg.timeZoneIdentifier.length > 0 && PTEnterHookGuard()) {
        CFTimeZoneRef tz = CFTimeZoneCreateWithName(kCFAllocatorDefault, (__bridge CFStringRef)cfg.timeZoneIdentifier, true);
        PTLeaveHookGuard();
        if (tz) return tz;
    }
    return orig_CFTimeZoneCopyDefault ? orig_CFTimeZoneCopyDefault() : NULL;
}

// Bezpieczne wątkowo internowanie skrótów stref czasowych dla struct tm.tm_zone (bez setenv!)
static char *pt_intern_zone_abbr(NSString *abbr) {
    static NSMutableDictionary<NSString *, NSValue *> *sZoneAbbrs = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sZoneAbbrs = [NSMutableDictionary dictionary];
    });
    if (!abbr || abbr.length == 0) abbr = @"UTC";
    @synchronized (sZoneAbbrs) {
        NSValue *v = sZoneAbbrs[abbr];
        if (v) return (char *)[v pointerValue];
        char *dup = strdup(abbr.UTF8String);
        if (dup) sZoneAbbrs[abbr] = [NSValue valueWithPointer:dup];
        return dup;
    }
}

static struct tm *(*orig_localtime_r)(const time_t *, struct tm *) = NULL;
static struct tm *hook_localtime_r(const time_t *clock, struct tm *result) {
    if (!clock || !result || !PTEnterHookGuard()) {
        return orig_localtime_r(clock, result);
    }
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofTimeZone && cfg.timeZoneIdentifier.length > 0) {
        NSTimeZone *tz = [NSTimeZone timeZoneWithName:cfg.timeZoneIdentifier];
        if (tz) {
            NSDate *date = [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)(*clock)];
            NSInteger offset = [tz secondsFromGMTForDate:date];
            BOOL isDST = [tz isDaylightSavingTimeForDate:date];
            NSString *abbr = [tz abbreviationForDate:date] ?: cfg.timeZoneIdentifier;

            time_t shifted = (*clock) + (time_t)offset;
            if (gmtime_r(&shifted, result) != NULL) {
                result->tm_isdst = isDST ? 1 : 0;
                result->tm_gmtoff = (long)offset;
                result->tm_zone = pt_intern_zone_abbr(abbr);
                PTLeaveHookGuard();
                return result;
            }
        }
    }
    struct tm *res = orig_localtime_r(clock, result);
    PTLeaveHookGuard();
    return res;
}

static struct tm *(*orig_localtime)(const time_t *) = NULL;
static struct tm *hook_localtime(const time_t *clock) {
    static __thread struct tm tls_tm_buf;
    if (!clock) return orig_localtime ? orig_localtime(clock) : NULL;
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofTimeZone && cfg.timeZoneIdentifier.length > 0) {
        return hook_localtime_r(clock, &tls_tm_buf);
    }
    return orig_localtime ? orig_localtime(clock) : NULL;
}

// ============================================================================
// FORMAT 12/24H (NSDateFormatter dateFormatFromTemplate:options:locale:)
// ============================================================================

static IMP orig_NSDateFormatter_dateFormatFromTemplate = NULL;
static NSString *hook_NSDateFormatter_dateFormatFromTemplate(id self, SEL _cmd, NSString *tmplate, NSUInteger opts, NSLocale *locale) {
    NSString *fmt = ((NSString *(*)(id, SEL, NSString *, NSUInteger, NSLocale *))orig_NSDateFormatter_dateFormatFromTemplate)(self, _cmd, tmplate, opts, locale);
    PTConfig *cfg = [PTConfig sharedConfig];
    if (!cfg.tweakEnabled || !cfg.spoof24HourFormat || !tmplate) {
        return fmt;
    }
    if ([tmplate containsString:@"j"] || [tmplate containsString:@"J"]) {
        if (cfg.use24HourFormat) {
            if ([tmplate isEqualToString:@"j"]) return @"HH";
            NSString *res = [fmt stringByReplacingOccurrencesOfString:@"a" withString:@""];
            res = [res stringByReplacingOccurrencesOfString:@"h" withString:@"H"];
            return [res stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        } else {
            if ([tmplate isEqualToString:@"j"]) return @"h a";
            if (![fmt containsString:@"a"]) {
                NSString *res = [fmt stringByReplacingOccurrencesOfString:@"HH" withString:@"h"];
                res = [res stringByReplacingOccurrencesOfString:@"H" withString:@"h"];
                return [res stringByAppendingString:@" a"];
            }
        }
    }
    return fmt;
}

// ============================================================================
// KALENDARZ: NSCalendar & CFCalendar
// ============================================================================

static IMP orig_NSCalendar_currentCalendar = NULL;
static NSCalendar *hook_NSCalendar_currentCalendar(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofCalendar && cfg.calendarIdentifier.length > 0 && PTEnterHookGuard()) {
        NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:cfg.calendarIdentifier];
        if (cfg.spoofTimeZone && cfg.timeZoneIdentifier.length > 0) {
            NSTimeZone *tz = [NSTimeZone timeZoneWithName:cfg.timeZoneIdentifier];
            if (tz) cal.timeZone = tz;
        }
        PTLeaveHookGuard();
        if (cal) return cal;
    }
    return ((NSCalendar *(*)(id, SEL))orig_NSCalendar_currentCalendar)(self, _cmd);
}

static IMP orig_NSCalendar_autoupdatingCurrentCalendar = NULL;
static NSCalendar *hook_NSCalendar_autoupdatingCurrentCalendar(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofCalendar && cfg.calendarIdentifier.length > 0 && PTEnterHookGuard()) {
        NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:cfg.calendarIdentifier];
        if (cfg.spoofTimeZone && cfg.timeZoneIdentifier.length > 0) {
            NSTimeZone *tz = [NSTimeZone timeZoneWithName:cfg.timeZoneIdentifier];
            if (tz) cal.timeZone = tz;
        }
        PTLeaveHookGuard();
        if (cal) return cal;
    }
    return ((NSCalendar *(*)(id, SEL))orig_NSCalendar_autoupdatingCurrentCalendar)(self, _cmd);
}

static CFCalendarRef (*orig_CFCalendarCopyCurrent)(void) = NULL;
static CFCalendarRef hook_CFCalendarCopyCurrent(void) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofCalendar && cfg.calendarIdentifier.length > 0 && PTEnterHookGuard()) {
        CFCalendarRef cal = CFCalendarCreateWithIdentifier(kCFAllocatorDefault, (__bridge CFCalendarIdentifier)cfg.calendarIdentifier);
        if (cal && cfg.spoofTimeZone && cfg.timeZoneIdentifier.length) {
            CFTimeZoneRef zone = CFTimeZoneCreateWithName(NULL, (__bridge CFStringRef)cfg.timeZoneIdentifier, true);
            if (zone) {
                CFCalendarSetTimeZone(cal, zone);
                CFRelease(zone);
            }
        }
        PTLeaveHookGuard();
        if (cal) return cal;
    }
    return orig_CFCalendarCopyCurrent ? orig_CFCalendarCopyCurrent() : NULL;
}

static void pt_hook_locale_cluster_for_sample(Class baseLocaleCls, NSLocale *sample) {
    if (!sample) return;
    PTHookClassClusterInstanceMethods(baseLocaleCls, sample, @selector(objectForKey:), (IMP)hook_NSLocaleCluster_objectForKey);
    PTHookClassClusterInstanceMethods(baseLocaleCls, sample, @selector(localeIdentifier), (IMP)hook_NSLocaleCluster_localeIdentifier);
    PTHookClassClusterInstanceMethods(baseLocaleCls, sample, @selector(countryCode), (IMP)hook_NSLocaleCluster_countryCode);
    PTHookClassClusterInstanceMethods(baseLocaleCls, sample, @selector(usesMetricSystem), (IMP)hook_NSLocaleCluster_usesMetricSystem);
    if ([sample respondsToSelector:@selector(regionCode)]) {
        PTHookClassClusterInstanceMethods(baseLocaleCls, sample, @selector(regionCode), (IMP)hook_NSLocaleCluster_regionCode);
    }
}

void PTInstallLocaleAndTimeHooks(void) {
    Class localeCls = [NSLocale class];
    // Pobieramy próbki wszystkich wariantów klastra NSLocale PRZED zhookowaniem metod klasowych (obejmuje _NSSwiftLocale, __NSCFLocale, _NSAutoLocale)!
    NSLocale *sampleCurrent = [NSLocale currentLocale];
    NSLocale *sampleAuto = [NSLocale autoupdatingCurrentLocale];
    NSLocale *sampleExplicit = [NSLocale localeWithLocaleIdentifier:@"en_US@calendar=gregorian;hc=h23"];

    pt_hook_locale_cluster_for_sample(localeCls, sampleCurrent);
    pt_hook_locale_cluster_for_sample(localeCls, sampleAuto);
    pt_hook_locale_cluster_for_sample(localeCls, sampleExplicit);

    PTHookClassMethod(localeCls, @selector(preferredLanguages), (IMP)hook_NSLocale_preferredLanguages, &orig_NSLocale_preferredLanguages);
    PTHookClassMethod(localeCls, @selector(currentLocale), (IMP)hook_NSLocale_currentLocale, &orig_NSLocale_currentLocale);
    PTHookClassMethod(localeCls, @selector(autoupdatingCurrentLocale), (IMP)hook_NSLocale_autoupdatingCurrentLocale, &orig_NSLocale_autoupdatingCurrentLocale);

    PTHookInstanceMethod([NSBundle class], @selector(preferredLocalizations), (IMP)hook_NSBundle_preferredLocalizations, &orig_NSBundle_preferredLocalizations);

    Class tzCls = [NSTimeZone class];
    PTHookClassMethod(tzCls, @selector(localTimeZone), (IMP)hook_NSTimeZone_localTimeZone, &orig_NSTimeZone_localTimeZone);
    PTHookClassMethod(tzCls, @selector(systemTimeZone), (IMP)hook_NSTimeZone_systemTimeZone, &orig_NSTimeZone_systemTimeZone);
    PTHookClassMethod(tzCls, @selector(defaultTimeZone), (IMP)hook_NSTimeZone_defaultTimeZone, &orig_NSTimeZone_defaultTimeZone);

    PTHookClassMethod([NSDateFormatter class], @selector(dateFormatFromTemplate:options:locale:), (IMP)hook_NSDateFormatter_dateFormatFromTemplate, &orig_NSDateFormatter_dateFormatFromTemplate);

    Class calCls = [NSCalendar class];
    PTHookClassMethod(calCls, @selector(currentCalendar), (IMP)hook_NSCalendar_currentCalendar, &orig_NSCalendar_currentCalendar);
    PTHookClassMethod(calCls, @selector(autoupdatingCurrentCalendar), (IMP)hook_NSCalendar_autoupdatingCurrentCalendar, &orig_NSCalendar_autoupdatingCurrentCalendar);

    // CoreFoundation & POSIX C
    PTRebindSymbol("CFLocaleCopyCurrent", (void *)&CFLocaleCopyCurrent, (void *)&hook_CFLocaleCopyCurrent, (void **)&orig_CFLocaleCopyCurrent);
    PTRebindSymbol("CFLocaleGetIdentifier", (void *)&CFLocaleGetIdentifier, (void *)&hook_CFLocaleGetIdentifier, (void **)&orig_CFLocaleGetIdentifier);
    PTRebindSymbol("CFLocaleGetValue", (void *)&CFLocaleGetValue, (void *)&hook_CFLocaleGetValue, (void **)&orig_CFLocaleGetValue);
    PTRebindSymbol("CFLocaleCopyPreferredLanguages", (void *)&CFLocaleCopyPreferredLanguages, (void *)&hook_CFLocaleCopyPreferredLanguages, (void **)&orig_CFLocaleCopyPreferredLanguages);
    PTRebindSymbol("CFTimeZoneCopySystem", (void *)&CFTimeZoneCopySystem, (void *)&hook_CFTimeZoneCopySystem, (void **)&orig_CFTimeZoneCopySystem);
    PTRebindSymbol("CFTimeZoneCopyDefault", (void *)&CFTimeZoneCopyDefault, (void *)&hook_CFTimeZoneCopyDefault, (void **)&orig_CFTimeZoneCopyDefault);
    PTRebindSymbol("CFCalendarCopyCurrent", (void *)&CFCalendarCopyCurrent, (void *)&hook_CFCalendarCopyCurrent, (void **)&orig_CFCalendarCopyCurrent);
    PTRebindSymbol("localtime_r", (void *)&localtime_r, (void *)&hook_localtime_r, (void **)&orig_localtime_r);
    PTRebindSymbol("localtime", (void *)&localtime, (void *)&hook_localtime, (void **)&orig_localtime);
}

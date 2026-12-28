#import "PDCollector.h"
#import "PDLocalization.h"

#import <CoreFoundation/CoreFoundation.h>
#import <UIKit/UIKit.h>
#include <time.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

void PDCollectLocaleAndUIProbes(NSMutableArray<PDProbeEntry *> *out) {
    NSString *catScreen = PDL(@"3. Screen, Accessibility & Appearance", @"3. Ekran, Dostępność i Wygląd");

    UIScreen *scr = [UIScreen mainScreen];
    CGRect nb = scr.nativeBounds;
    CGRect lb = scr.bounds;

    [out addObject:[PDProbeEntry entryWithId:@"screen.uiscreen.nativeBounds"
                                    category:catScreen
                               parameterName:PDL(@"Screen Resolution", @"Rozdzielczość ekranu")
                                 apiCallName:@"UIScreen.mainScreen.nativeBounds"
                                    rawValue:[NSString stringWithFormat:@"%.0f x %.0f px", nb.size.width, nb.size.height]]];

    [out addObject:[PDProbeEntry entryWithId:@"screen.uiscreen.nativeScale"
                                    category:catScreen
                               parameterName:PDL(@"Screen Scale (Native)", @"Skala ekranu (native)")
                                 apiCallName:@"UIScreen.mainScreen.nativeScale"
                                    rawValue:[NSString stringWithFormat:@"%.2f", scr.nativeScale]]];

    [out addObject:[PDProbeEntry entryWithId:@"screen.uiscreen.bounds_scale"
                                    category:catScreen
                               parameterName:PDL(@"Logical Resolution", @"Rozdzielczość logiczna")
                                 apiCallName:@"UIScreen.mainScreen.bounds & scale"
                                    rawValue:[NSString stringWithFormat:@"%.0f x %.0f pt @ %.2fx", lb.size.width, lb.size.height, scr.scale]]];

    [out addObject:[PDProbeEntry entryWithId:@"screen.uiscreen.maxFPS"
                                    category:catScreen
                               parameterName:PDL(@"Refresh Rate", @"Częstotliwość odświeżania")
                                 apiCallName:@"-[UIScreen maximumFramesPerSecond]"
                                    rawValue:[NSString stringWithFormat:@"%ld Hz", (long)scr.maximumFramesPerSecond]]];

    [out addObject:[PDProbeEntry entryWithId:@"screen.uiscreen.brightness_captured"
                                    category:catScreen
                               parameterName:PDL(@"Screen Brightness & Capture", @"Jasność i nagrywanie ekranu")
                                 apiCallName:@"UIScreen.brightness / isCaptured"
                                    rawValue:[NSString stringWithFormat:@"brightness=%.4f | isCaptured=%@", scr.brightness, scr.isCaptured ? @"YES" : @"NO"]]];

    // Dark Mode
    UIUserInterfaceStyle style = [UITraitCollection currentTraitCollection].userInterfaceStyle;
    NSString *styleStr = (style == UIUserInterfaceStyleDark) ? @"Dark (2)" : ((style == UIUserInterfaceStyleLight) ? @"Light (1)" : @"Unspecified (0)");
    [out addObject:[PDProbeEntry entryWithId:@"ui.trait.userInterfaceStyle"
                                    category:catScreen
                               parameterName:@"Dark Mode"
                                 apiCallName:@"UITraitCollection.currentTraitCollection.userInterfaceStyle"
                                    rawValue:styleStr]];

    // Ustawienia dostępności (14 wektorów)
    NSString *accSummary1 = [NSString stringWithFormat:@"VoiceOver=%d, BoldText=%d, ReduceMotion=%d, ReduceTransp=%d, DarkerColors=%d",
                             UIAccessibilityIsVoiceOverRunning(),
                             UIAccessibilityIsBoldTextEnabled(),
                             UIAccessibilityIsReduceMotionEnabled(),
                             UIAccessibilityIsReduceTransparencyEnabled(),
                             UIAccessibilityDarkerSystemColorsEnabled()];
    [out addObject:[PDProbeEntry entryWithId:@"acc.c.flags_group1"
                                    category:catScreen
                               parameterName:PDL(@"Accessibility Settings (1/2)", @"Ustawienia dostępności (1/2)")
                                 apiCallName:@"UIAccessibilityIs*(VoiceOver/Bold/ReduceMotion/Transp/Darker)"
                                    rawValue:accSummary1]];

    NSString *accSummary2 = [NSString stringWithFormat:@"Invert=%d, MonoAudio=%d, ClosedCap=%d, Guided=%d, Switch=%d, ShakeUndo=%d, Assistive=%d, DiffNoColor=%d",
                             UIAccessibilityIsInvertColorsEnabled(),
                             UIAccessibilityIsMonoAudioEnabled(),
                             UIAccessibilityIsClosedCaptioningEnabled(),
                             UIAccessibilityIsGuidedAccessEnabled(),
                             UIAccessibilityIsSwitchControlRunning(),
                             UIAccessibilityIsShakeToUndoEnabled(),
                             UIAccessibilityIsAssistiveTouchRunning(),
                             UIAccessibilityShouldDifferentiateWithoutColor()];
    [out addObject:[PDProbeEntry entryWithId:@"acc.c.flags_group2"
                                    category:catScreen
                               parameterName:PDL(@"Accessibility Settings (2/2)", @"Ustawienia dostępności (2/2)")
                                 apiCallName:@"UIAccessibilityIs*(Invert/Mono/ShakeUndo/Assistive/DiffColor...)"
                                    rawValue:accSummary2]];

    [out addObject:[PDProbeEntry entryWithId:@"acc.uiapp.contentSizeCategory"
                                    category:catScreen
                               parameterName:PDL(@"Accessibility Settings (Text Size)", @"Ustawienia dostępności (Rozmiar tekstu)")
                                 apiCallName:@"UIApplication.preferredContentSizeCategory"
                                    rawValue:[UIApplication sharedApplication].preferredContentSizeCategory ?: @"(nil)"]];

    // --- 4. LOKALIZACJA, JĘZYKI, CZAS, KALENDARZ, JEDNOSTKI, KLAWIATURY ---
    NSString *catLoc = PDL(@"4. Languages, Locale, Time & Keyboards", @"4. Języki, Locale, Czas i Klawiatury");

    NSArray<NSString *> *prefLangs = [NSLocale preferredLanguages];
    [out addObject:[PDProbeEntry entryWithId:@"lang.nslocale.preferredLanguages"
                                    category:catLoc
                               parameterName:PDL(@"Preferred Languages", @"Lista preferowanych języków")
                                 apiCallName:@"+[NSLocale preferredLanguages]"
                                    rawValue:[prefLangs componentsJoinedByString:@", "] ?: @"(nil)"]];

    CFArrayRef cfLangsRef = CFLocaleCopyPreferredLanguages();
    NSArray *cfLangs = (__bridge_transfer NSArray *)cfLangsRef;
    [out addObject:[PDProbeEntry entryWithId:@"lang.cflocale.preferredLanguages"
                                    category:catLoc
                               parameterName:PDL(@"Preferred Languages", @"Lista preferowanych języków")
                                 apiCallName:@"CFLocaleCopyPreferredLanguages()"
                                    rawValue:[cfLangs componentsJoinedByString:@", "] ?: @"(nil)"]];

    NSArray *udLangs = [[NSUserDefaults standardUserDefaults] objectForKey:@"AppleLanguages"];
    [out addObject:[PDProbeEntry entryWithId:@"lang.userdefaults.appleLanguages"
                                    category:catLoc
                               parameterName:PDL(@"Preferred Languages", @"Lista preferowanych języków")
                                 apiCallName:@"NSUserDefaults[\"AppleLanguages\"]"
                                    rawValue:[udLangs isKindOfClass:[NSArray class]] ? [udLangs componentsJoinedByString:@", "] : PDL(@"(none)", @"(brak)")]];

    [out addObject:[PDProbeEntry entryWithId:@"lang.nsbundle.preferredLocalizations"
                                    category:catLoc
                               parameterName:PDL(@"Preferred Bundle Localizations", @"Preferowane lokalizacje pakietu")
                                 apiCallName:@"-[NSBundle preferredLocalizations]"
                                    rawValue:[[[NSBundle mainBundle] preferredLocalizations] componentsJoinedByString:@", "] ?: @"(nil)"]];

    NSLocale *curLoc = [NSLocale currentLocale];
    [out addObject:[PDProbeEntry entryWithId:@"locale.nslocale.localeIdentifier"
                                    category:catLoc
                               parameterName:@"Locale"
                                 apiCallName:@"NSLocale.currentLocale.localeIdentifier"
                                    rawValue:curLoc.localeIdentifier ?: @"(nil)"]];

    CFLocaleRef cfLoc = CFLocaleCopyCurrent();
    NSString *cfLocId = cfLoc ? (__bridge NSString *)CFLocaleGetIdentifier(cfLoc) : @"(null)";
    NSString *cfCountry = cfLoc ? (__bridge NSString *)CFLocaleGetValue(cfLoc, kCFLocaleCountryCode) : @"(null)";
    [out addObject:[PDProbeEntry entryWithId:@"locale.cflocale.identifier"
                                    category:catLoc
                               parameterName:@"Locale (CoreFoundation)"
                                 apiCallName:@"CFLocaleGetIdentifier(CFLocaleCopyCurrent())"
                                    rawValue:cfLocId ?: @"(null)"]];

    [out addObject:[PDProbeEntry entryWithId:@"region.nslocale.countryCode"
                                    category:catLoc
                               parameterName:@"Region"
                                 apiCallName:@"-[NSLocale countryCode] & objectForKey:NSLocaleCountryCode"
                                    rawValue:[NSString stringWithFormat:@"%@ | key=%@", curLoc.countryCode, [curLoc objectForKey:NSLocaleCountryCode]]]];

    [out addObject:[PDProbeEntry entryWithId:@"region.cflocale.countryCode"
                                    category:catLoc
                               parameterName:@"Region (CoreFoundation)"
                                 apiCallName:@"CFLocaleGetValue(kCFLocaleCountryCode)"
                                    rawValue:cfCountry ?: @"(null)"]];
    if (cfLoc) CFRelease(cfLoc);

    // Strefa czasowa
    [out addObject:[PDProbeEntry entryWithId:@"tz.nstimezone.local_system"
                                    category:catLoc
                               parameterName:PDL(@"Time Zone", @"Strefa czasowa")
                                 apiCallName:@"NSTimeZone.localTimeZone / systemTimeZone"
                                    rawValue:[NSString stringWithFormat:@"local=%@ | system=%@", [NSTimeZone localTimeZone].name, [NSTimeZone systemTimeZone].name]]];

    CFTimeZoneRef cfTz = CFTimeZoneCopySystem();
    NSString *cfTzName = cfTz ? (__bridge NSString *)CFTimeZoneGetName(cfTz) : @"(null)";
    [out addObject:[PDProbeEntry entryWithId:@"tz.cftimezone.system"
                                    category:catLoc
                               parameterName:PDL(@"Time Zone (CoreFoundation)", @"Strefa czasowa (CoreFoundation)")
                                 apiCallName:@"CFTimeZoneGetName(CFTimeZoneCopySystem())"
                                    rawValue:cfTzName ?: @"(null)"]];
    if (cfTz) CFRelease(cfTz);

    time_t nowT = time(NULL);
    struct tm localTm = {0};
    localtime_r(&nowT, &localTm);
    [out addObject:[PDProbeEntry entryWithId:@"tz.posix.localtime"
                                    category:catLoc
                               parameterName:PDL(@"Time Zone (POSIX C)", @"Strefa czasowa (POSIX C)")
                                 apiCallName:@"localtime_r().tm_zone / tm_gmtoff"
                                    rawValue:[NSString stringWithFormat:@"zone=%s | gmtoff=%ld s", localTm.tm_zone ? localTm.tm_zone : "?", localTm.tm_gmtoff]]];

    // Format 12/24 h
    NSString *jFormat = [NSDateFormatter dateFormatFromTemplate:@"j" options:0 locale:[NSLocale currentLocale]];
    BOOL is24h = ![jFormat containsString:@"a"];
    [out addObject:[PDProbeEntry entryWithId:@"timefmt.nsdateformatter.template_j"
                                    category:catLoc
                               parameterName:PDL(@"12/24-Hour Format", @"Format 12/24 h")
                                 apiCallName:@"+[NSDateFormatter dateFormatFromTemplate:@\"j\"]"
                                    rawValue:[NSString stringWithFormat:PDL(@"%@ (pattern: '%@')", @"%@ (wzorzec: '%@')"), is24h ? @"24h" : @"12h", jFormat]]];

    id icu24 = [[NSUserDefaults standardUserDefaults] objectForKey:@"AppleICUForce24HourTime"];
    [out addObject:[PDProbeEntry entryWithId:@"timefmt.userdefaults.icu24"
                                    category:catLoc
                               parameterName:PDL(@"12/24-Hour Format (Prefs)", @"Format 12/24 h (Prefs)")
                                 apiCallName:@"NSUserDefaults[\"AppleICUForce24HourTime\"]"
                                    rawValue:icu24 ? [NSString stringWithFormat:@"%@", icu24] : PDL(@"(region default)", @"(domyślny regionu)")]];

    // Kalendarz
    [out addObject:[PDProbeEntry entryWithId:@"cal.nscalendar.current"
                                    category:catLoc
                               parameterName:PDL(@"Calendar", @"Kalendarz")
                                 apiCallName:@"NSCalendar.currentCalendar.calendarIdentifier"
                                    rawValue:[NSCalendar currentCalendar].calendarIdentifier ?: @"(nil)"]];

    CFCalendarRef cfCal = CFCalendarCopyCurrent();
    NSString *cfCalId = cfCal ? (__bridge NSString *)CFCalendarGetIdentifier(cfCal) : @"(null)";
    [out addObject:[PDProbeEntry entryWithId:@"cal.cfcalendar.current"
                                    category:catLoc
                               parameterName:PDL(@"Calendar (CoreFoundation)", @"Kalendarz (CoreFoundation)")
                                 apiCallName:@"CFCalendarGetIdentifier(CFCalendarCopyCurrent())"
                                    rawValue:cfCalId ?: @"(null)"]];
    if (cfCal) CFRelease(cfCal);

    // System jednostek
    [out addObject:[PDProbeEntry entryWithId:@"units.nslocale.metric"
                                    category:catLoc
                               parameterName:PDL(@"Measurement System", @"System jednostek")
                                 apiCallName:@"-[NSLocale usesMetricSystem] & NSLocaleMeasurementSystem"
                                    rawValue:[NSString stringWithFormat:@"usesMetric=%@ | system=%@",
                                              curLoc.usesMetricSystem ? @"YES" : @"NO",
                                              [curLoc objectForKey:NSLocaleMeasurementSystem]]]];

    // Lista aktywnych klawiatur i język aktualnej klawiatury
    NSArray<UITextInputMode *> *modes = [UITextInputMode activeInputModes];
    NSMutableArray<NSString *> *modeLangs = [NSMutableArray array];
    for (UITextInputMode *m in modes) {
        [modeLangs addObject:(m.primaryLanguage ?: @"?")];
    }
    [out addObject:[PDProbeEntry entryWithId:@"kb.uitextinputmode.active"
                                    category:catLoc
                               parameterName:PDL(@"Active Keyboards", @"Lista aktywnych klawiatur")
                                 apiCallName:@"+[UITextInputMode activeInputModes]"
                                    rawValue:[NSString stringWithFormat:@"count=%lu [%@]", (unsigned long)modes.count, [modeLangs componentsJoinedByString:@", "]]]];

    NSArray *udKbs = [[NSUserDefaults standardUserDefaults] objectForKey:@"AppleKeyboards"];
    [out addObject:[PDProbeEntry entryWithId:@"kb.userdefaults.appleKeyboards"
                                    category:catLoc
                               parameterName:PDL(@"Active Keyboards (Prefs)", @"Lista aktywnych klawiatur (Prefs)")
                                 apiCallName:@"NSUserDefaults[\"AppleKeyboards\"]"
                                    rawValue:[udKbs isKindOfClass:[NSArray class]] ? [udKbs componentsJoinedByString:@", "] : PDL(@"(none)", @"(brak)")]];

    CFPropertyListRef cfKbs = CFPreferencesCopyAppValue(CFSTR("AppleKeyboards"), kCFPreferencesCurrentApplication);
    NSArray *cfKbsArr = (__bridge_transfer NSArray *)cfKbs;
    [out addObject:[PDProbeEntry entryWithId:@"kb.cfprefs.appleKeyboards"
                                    category:catLoc
                               parameterName:PDL(@"Active Keyboards (CFPrefs)", @"Lista aktywnych klawiatur (CFPrefs)")
                                 apiCallName:@"CFPreferencesCopyAppValue(\"AppleKeyboards\")"
                                    rawValue:[cfKbsArr isKindOfClass:[NSArray class]] ? [cfKbsArr componentsJoinedByString:@", "] : PDL(@"(none)", @"(brak)")]];

    UITextInputMode *curKb = [UITextInputMode currentInputMode];
    [out addObject:[PDProbeEntry entryWithId:@"kb.uitextinputmode.currentLang"
                                    category:catLoc
                               parameterName:PDL(@"Current Keyboard Language", @"Język aktualnej klawiatury")
                                 apiCallName:@"+[UITextInputMode currentInputMode].primaryLanguage"
                                    rawValue:curKb ? (curKb.primaryLanguage ?: @"(nil)") : (modeLangs.firstObject ?: PDL(@"(no active field)", @"(brak aktywnego pola)"))]];
}

#pragma clang diagnostic pop

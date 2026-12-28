#import "PDSnapshotModel.h"
#import "PDLocalization.h"
#import "PDConsistencyAuditor.h"
#import "PDContainerComparator.h"
#import "PDScreenDiagnostics.h"

static PDUILanguage gPDLoadedUILanguage = PDUILanguageEnglish;
static BOOL gPDLoadedUILanguageReady = NO;

static NSString *pd_language_prefs_path(void) {
    NSArray<NSString *> *dirs = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *base = dirs.firstObject ?: [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support"];
    return [[base stringByAppendingPathComponent:@"PrivacyDiagnostic"] stringByAppendingPathComponent:@"ui_language.txt"];
}

PDUILanguage PDCurrentUILanguage(void) {
    if (!gPDLoadedUILanguageReady) {
        gPDLoadedUILanguageReady = YES;
        NSString *raw = [NSString stringWithContentsOfFile:pd_language_prefs_path()
                                                  encoding:NSUTF8StringEncoding
                                                     error:nil];
        if (raw.length > 0) {
            NSString *lc = [[raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
            gPDLoadedUILanguage = ([lc isEqualToString:@"pl"] || [lc hasPrefix:@"pl-"] || [lc hasPrefix:@"pl_"])
                ? PDUILanguagePolish
                : PDUILanguageEnglish;
        } else {
            gPDLoadedUILanguage = PDUILanguageEnglish;
        }
    }
    return gPDLoadedUILanguage;
}

void PDSetUILanguage(PDUILanguage language) {
    gPDLoadedUILanguage = (language == PDUILanguagePolish) ? PDUILanguagePolish : PDUILanguageEnglish;
    gPDLoadedUILanguageReady = YES;
    NSString *path = pd_language_prefs_path();
    [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    NSString *code = (gPDLoadedUILanguage == PDUILanguagePolish) ? @"pl" : @"en";
    [code writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static NSString *pd_md_cell(NSString * _Nullable text) {
    if (!text || text.length == 0) return @"—";
    NSString *s = [text stringByReplacingOccurrencesOfString:@"|" withString:@"\\|"];
    s = [s stringByReplacingOccurrencesOfString:@"\r\n" withString:@"<br>"];
    s = [s stringByReplacingOccurrencesOfString:@"\n" withString:@"<br>"];
    return s;
}

@implementation PDProbeEntry

+ (instancetype)entryWithId:(NSString *)probeId
                   category:(NSString *)category
              parameterName:(NSString *)paramName
                apiCallName:(NSString *)apiCall
                   rawValue:(NSString *)val {
    PDProbeEntry *e = [[PDProbeEntry alloc] init];
    e.probeId = probeId ?: @"";
    e.category = category ?: PDL(@"Other", @"Inne");
    e.parameterName = paramName ?: @"";
    e.apiCallName = apiCall ?: @"";
    e.rawValue = val ?: @"(nil)";
    return e;
}

- (NSDictionary<NSString *, NSString *> *)toDictionary {
    return @{
        @"id": _probeId ?: @"",
        @"category": _category ?: @"",
        @"parameter": _parameterName ?: @"",
        @"api": _apiCallName ?: @"",
        @"value": _rawValue ?: @"(nil)"
    };
}

+ (nullable instancetype)fromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    NSString *pid = dict[@"id"];
    if (![pid isKindOfClass:[NSString class]] || pid.length == 0) return nil;
    return [self entryWithId:pid
                    category:[dict[@"category"] isKindOfClass:[NSString class]] ? dict[@"category"] : @""
               parameterName:[dict[@"parameter"] isKindOfClass:[NSString class]] ? dict[@"parameter"] : @""
                 apiCallName:[dict[@"api"] isKindOfClass:[NSString class]] ? dict[@"api"] : @""
                    rawValue:[dict[@"value"] isKindOfClass:[NSString class]] ? dict[@"value"] : @"(nil)"];
}

@end

@implementation PDSnapshot

- (NSDictionary<NSString *, id> *)toDictionary {
    NSMutableArray *list = [NSMutableArray arrayWithCapacity:self.entries.count];
    for (PDProbeEntry *e in self.entries) {
        [list addObject:[e toDictionary]];
    }
    NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithDictionary:@{
        @"format": @"PrivacyDiagnosticSnapshot.v3",
        @"version": @"3.0.0",
        @"capturedAt": self.capturedAtISO ?: @"",
        @"count": @(list.count),
        @"entries": list
    }];
    if (self.screenGeometry) {
        dict[@"screenGeometry"] = [self.screenGeometry toDictionary];
    }
    return [dict copy];
}

- (nullable NSData *)toJSONData {
    return [NSJSONSerialization dataWithJSONObject:[self toDictionary]
                                           options:NSJSONWritingPrettyPrinted
                                             error:nil];
}

- (nullable NSString *)toJSONString {
    NSData *d = [self toJSONData];
    return d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : nil;
}

- (nullable NSString *)toFullReportJSONStringWithAudit:(nullable PDAuditReport *)audit
                                     containerCompare:(nullable PDContainerComparisonReport *)containerReport {
    NSMutableDictionary *root = [[self toDictionary] mutableCopy];
    if (audit) {
        root[@"consistencyAudit"] = [audit toDictionary];
    }
    if (containerReport) {
        root[@"containerComparison"] = [containerReport toDictionary];
    }
    NSData *d = [NSJSONSerialization dataWithJSONObject:root options:NSJSONWritingPrettyPrinted error:nil];
    return d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : nil;
}

+ (nullable instancetype)fromJSONData:(NSData *)data error:(NSError * _Nullable * _Nullable)error {
    if (!data || data.length == 0) return nil;
    id raw = [NSJSONSerialization JSONObjectWithData:data options:0 error:error];
    if (![raw isKindOfClass:[NSDictionary class]]) return nil;
    NSDictionary *dict = (NSDictionary *)raw;
    NSArray *arr = dict[@"entries"];
    if (![arr isKindOfClass:[NSArray class]]) return nil;

    NSMutableArray<PDProbeEntry *> *parsed = [NSMutableArray arrayWithCapacity:arr.count];
    for (NSDictionary *item in arr) {
        PDProbeEntry *e = [PDProbeEntry fromDictionary:item];
        if (e) [parsed addObject:e];
    }
    PDSnapshot *snap = [[PDSnapshot alloc] init];
    snap.capturedAtISO = [dict[@"capturedAt"] isKindOfClass:[NSString class]] ? dict[@"capturedAt"] : PDL(@"Unknown time", @"Nieznany czas");
    snap.entries = [parsed copy];
    return snap;
}

+ (NSString *)baselineFilePath {
    NSArray<NSString *> *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *docDir = docs.firstObject ?: [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
    [[NSFileManager defaultManager] createDirectoryAtPath:docDir withIntermediateDirectories:YES attributes:nil error:nil];
    return [docDir stringByAppendingPathComponent:@"PrivacyDiagnostic_Baseline.json"];
}

- (BOOL)saveAsBaseline:(NSError * _Nullable * _Nullable)error {
    NSData *data = [self toJSONData];
    if (!data) return NO;
    return [data writeToFile:[PDSnapshot baselineFilePath] options:NSDataWritingAtomic error:error];
}

+ (nullable instancetype)loadSavedBaseline {
    NSString *path = [self baselineFilePath];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) return nil;
    NSData *data = [NSData dataWithContentsOfFile:path];
    return [self fromJSONData:data error:nil];
}

+ (BOOL)deleteSavedBaseline {
    return [[NSFileManager defaultManager] removeItemAtPath:[self baselineFilePath] error:nil];
}

@end

@implementation PDDiffItem
@end

@implementation PDSnapshotComparator

+ (NSArray<PDDiffItem *> *)compareBaseline:(nullable PDSnapshot *)baseline
                               withCurrent:(PDSnapshot *)current
                              changedCount:(NSUInteger * _Nullable)changedOut
                            unchangedCount:(NSUInteger * _Nullable)unchangedOut {
    NSMutableDictionary<NSString *, NSString *> *baseMap = [NSMutableDictionary dictionary];
    if (baseline) {
        for (PDProbeEntry *be in baseline.entries) {
            baseMap[be.probeId] = be.rawValue;
        }
    }

    NSUInteger changed = 0;
    NSUInteger unchanged = 0;
    NSMutableArray<PDDiffItem *> *result = [NSMutableArray arrayWithCapacity:current.entries.count];

    for (PDProbeEntry *ce in current.entries) {
        PDDiffItem *item = [[PDDiffItem alloc] init];
        item.currentEntry = ce;
        NSString *bVal = baseMap[ce.probeId];
        if (bVal != nil) {
            item.hasBaseline = YES;
            item.baselineValue = bVal;
            item.isChanged = ![bVal isEqualToString:ce.rawValue];
            if (item.isChanged) changed++;
            else unchanged++;
        } else {
            item.hasBaseline = NO;
            item.baselineValue = nil;
            item.isChanged = NO;
        }
        [result addObject:item];
    }

    if (changedOut) *changedOut = changed;
    if (unchangedOut) *unchangedOut = unchanged;
    return [result copy];
}

+ (NSString *)generateMarkdownReportWithBaseline:(nullable PDSnapshot *)baseline
                                         current:(PDSnapshot *)current {
    PDAuditReport *audit = [PDConsistencyAuditor evaluateSnapshot:current screenGeometry:current.screenGeometry];
    return [self generateRichMarkdownReportWithCurrent:current
                                              baseline:baseline
                                                 audit:audit
                                      containerCompare:nil];
}

+ (NSString *)generateRichMarkdownReportWithCurrent:(PDSnapshot *)current
                                           baseline:(nullable PDSnapshot *)baseline
                                              audit:(nullable PDAuditReport *)audit
                                   containerCompare:(nullable PDContainerComparisonReport *)containerReport {
    PDAuditReport *effectiveAudit = audit ?: [PDConsistencyAuditor evaluateSnapshot:current screenGeometry:current.screenGeometry];
    NSUInteger changed = 0, unchanged = 0;
    NSArray<PDDiffItem *> *diffs = [self compareBaseline:baseline withCurrent:current changedCount:&changed unchangedCount:&unchanged];

    NSMutableString *md = [NSMutableString string];
    [md appendString:PDL(@"# PrivacyDiag 3.0 Diagnostic Report\n\n", @"# Raport Diagnostyczny PrivacyDiag 3.0\n\n")];

    // ------------------------------------------------------------------------
    // 1. PODSUMOWANIE WYKONAWCZE
    // ------------------------------------------------------------------------
    [md appendString:PDL(@"## 1. Summary\n\n", @"## 1. Podsumowanie wyników\n\n")];
    [md appendString:PDL(@"| Metric | Result |\n", @"| Metryka | Wynik |\n")];
    [md appendString:@"|---|---|\n"];
    [md appendFormat:PDL(@"| **Captured at** | `%@` |\n", @"| **Czas pomiaru** | `%@` |\n"), pd_md_cell(current.capturedAtISO)];
    [md appendFormat:PDL(@"| **Detected hardware profile** | %@ |\n", @"| **Wykryty profil sprzętu** | %@ |\n"), pd_md_cell(effectiveAudit.detectedDeviceSummary)];
    [md appendFormat:PDL(@"| **Detected OS & kernel** | %@ |\n", @"| **Wykryty system i jądro** | %@ |\n"), pd_md_cell(effectiveAudit.detectedSystemSummary)];
    [md appendFormat:PDL(@"| **API consistency verdict** | **%@** (Consistent: **%lu** · Warnings: **%lu** · Errors: **%lu**) |\n", @"| **Ocena spójności API** | **%@** (Spójne: **%lu** · Ostrzeżenia: **%lu** · Błędy: **%lu**) |\n"),
     pd_md_cell(effectiveAudit.overallVerdictTitle),
     (unsigned long)effectiveAudit.passCount,
     (unsigned long)effectiveAudit.warningCount,
     (unsigned long)effectiveAudit.errorCount];
    if (current.screenGeometry) {
        [md appendFormat:PDL(@"| **Screen layout mode** | %@ |\n", @"| **Tryb układu ekranu** | %@ |\n"), pd_md_cell(current.screenGeometry.layoutModeSummary)];
    }
    if (baseline) {
        [md appendFormat:PDL(@"| **Before vs After comparison** | Baseline from `%@` — Changed: **%lu** · Unchanged: **%lu** (of %lu probes) |\n", @"| **Porównanie Przed vs Po** | Baza z `%@` — Zmieniono: **%lu** · Bez zmian: **%lu** (z %lu sond) |\n"),
         pd_md_cell(baseline.capturedAtISO), (unsigned long)changed, (unsigned long)unchanged, (unsigned long)diffs.count];
    }
    if (containerReport) {
        [md appendFormat:PDL(@"| **Container A vs B isolation** | **%@** (Isolated: **%lu** · Leaked: **%lu** · Inconclusive: **%lu**) |\n", @"| **Izolacja Kontenerów A vs B** | **%@** (Odizolowano: **%lu** · Przecieki: **%lu** · Nierozstrzygnięte: **%lu**) |\n"),
         pd_md_cell(containerReport.headlineVerdict),
         (unsigned long)containerReport.isolatedCount,
         (unsigned long)containerReport.leakedCount,
         (unsigned long)containerReport.inconclusiveCount];
    }
    [md appendString:@"\n"];

    // ------------------------------------------------------------------------
    // 2. BŁĘDY, OSTRZEŻENIA I AUTOMATYCZNA OCENA SPÓJNOŚCI
    // ------------------------------------------------------------------------
    [md appendString:PDL(@"## 2. Automatic Consistency Audit (Errors & Warnings)\n\n", @"## 2. Automatyczna ocena spójności (Błędy i Ostrzeżenia)\n\n")];
    NSArray<PDAuditFinding *> *issues = [effectiveAudit issuesOnly];
    if (issues.count == 0) {
        [md appendString:@"> [!TIP]\n"];
        [md appendString:PDL(@"> **No errors or warnings.** All checked C, CoreFoundation, Objective-C, UIKit, and WebKit layers return consistent values.\n\n", @"> **Brak błędów i ostrzeżeń.** Wszystkie zbadane warstwy C, CoreFoundation, Objective-C, UIKit oraz WebKit zwracają spójne wartości.\n\n")];
    } else {
        for (PDAuditFinding *issue in issues) {
            NSString *tag = (issue.severity == PDAuditSeverityError) ? @"CAUTION" : @"WARNING";
            [md appendFormat:@"> [!%@]\n", tag];
            [md appendFormat:@"> **[%@] %@ — %@**\n>\n", [issue severityBadgeText], issue.area, issue.title];
            [md appendFormat:@"> %@\n>\n", issue.explanation];
            [md appendFormat:PDL(@"> *API evidence:* `%@`\n\n", @"> *Dowód API:* `%@`\n\n"), pd_md_cell(issue.evidence)];
        }
    }

    [md appendString:PDL(@"### All Consistency Audit Rules\n\n", @"### Wszystkie reguły audytu spójności\n\n")];
    [md appendString:PDL(@"| Status | Area | Check Rule | Observed Values |\n", @"| Status | Obszar | Reguła kontrolna | Zestawienie wartości |\n")];
    [md appendString:@"|---|---|---|---|\n"];
    for (PDAuditFinding *f in effectiveAudit.findings) {
        [md appendFormat:@"| **%@** | %@ | %@ | `%@` |\n",
         [f severityBadgeText],
         pd_md_cell(f.area),
         pd_md_cell(f.title),
         pd_md_cell(f.evidence)];
    }
    [md appendString:@"\n"];

    // ------------------------------------------------------------------------
    // 3. DIAGNOSTYKA EKRANU I GEOMETRII WIDOKÓW
    // ------------------------------------------------------------------------
    if (current.screenGeometry && current.screenGeometry.layerMetrics.count > 0) {
        [md appendString:PDL(@"## 3. Screen, Window, Scene & View Diagnostics\n\n", @"## 3. Diagnostyka ekranu, okna, sceny i widoków\n\n")];
        [md appendFormat:PDL(@"**Layout verdict:** %@\n\n", @"**Wniosek układu:** %@\n\n"), current.screenGeometry.layoutModeSummary];
        [md appendString:PDL(@"| UI Layer | API | Measured Value | Verdict | Interpretation |\n", @"| Warstwa UI | API | Zmierzona wartość | Ocena | Interpretacja |\n")];
        [md appendString:@"|---|---|---|---|---|\n"];
        for (PDScreenLayerMetric *m in current.screenGeometry.layerMetrics) {
            [md appendFormat:@"| **%@** | `%@` | `%@` | **%@** | %@ |\n",
             pd_md_cell(m.layerName),
             pd_md_cell(m.apiExpression),
             pd_md_cell(m.measuredValue),
             pd_md_cell(m.badgeText),
             pd_md_cell(m.interpretation)];
        }
        [md appendString:@"\n"];
    }

    // ------------------------------------------------------------------------
    // 4. DIAGNOSTYKA IZOLACJI KONTENERÓW (A vs B)
    // ------------------------------------------------------------------------
    if (containerReport) {
        [md appendString:PDL(@"## 4. Container A vs Container B Isolation Comparison\n\n", @"## 4. Porównanie izolacji Kontenera A i Kontenera B\n\n")];
        if (containerReport.sameContainerWarning) {
            [md appendString:@"> [!WARNING]\n"];
            [md appendString:PDL(@"> **Both snapshots come from the same container directory!** Switch containers in LiveContainer before capturing Container B.\n\n", @"> **Oba snapshoty pochodzą z tego samego katalogu kontenera!** Przełącz kontener w LiveContainer przed wykonaniem odczytu dla Kontenera B.\n\n")];
        }
        [md appendFormat:PDL(@"- **Container A:** `%@` (captured: `%@`)\n", @"- **Kontener A:** `%@` (odczyt: `%@`)\n"), pd_md_cell(containerReport.containerAId), pd_md_cell(containerReport.capturedAAt)];
        [md appendFormat:PDL(@"- **Container B:** `%@` (captured: `%@`)\n\n", @"- **Kontener B:** `%@` (odczyt: `%@`)\n\n"), pd_md_cell(containerReport.containerBId), pd_md_cell(containerReport.capturedBAt)];
        [md appendString:PDL(@"| Verdict | Channel / Store | Container A | Container B | Note |\n", @"| Werdykt | Kanał / Magazyn | Kontener A | Kontener B | Komentarz |\n")];
        [md appendString:@"|---|---|---|---|---|\n"];
        for (PDContainerChannelResult *r in containerReport.results) {
            [md appendFormat:@"| **%@** | %@ | `%@` | `%@` | %@ |\n",
             [r verdictBadgeText],
             pd_md_cell(r.channelName),
             pd_md_cell(r.valueInA),
             pd_md_cell(r.valueInB),
             pd_md_cell(r.summaryNote)];
        }
        [md appendString:@"\n"];
    }

    // ------------------------------------------------------------------------
    // 5. SUROWE ODCZYTY API LUB TABELA PORÓWNANIA PRZED vs PO
    // ------------------------------------------------------------------------
    if (baseline) {
        [md appendString:PDL(@"## 5. Detailed API Call Comparison (BEFORE vs AFTER)\n\n", @"## 5. Szczegółowe porównanie wywołań API (PRZED vs PO)\n\n")];
        [md appendString:PDL(@"| Category | Parameter | API Call | BEFORE (Baseline) | AFTER (Current) | Status |\n", @"| Kategoria | Parametr | Wywołanie API | PRZED (Bazowy) | PO (Aktualny) | Status |\n")];
        [md appendString:@"|---|---|---|---|---|---|\n"];
        for (PDDiffItem *d in diffs) {
            NSString *status = d.hasBaseline ? (d.isChanged ? PDL(@"CHANGED", @"ZMIENIONO") : PDL(@"UNCHANGED", @"BEZ ZMIAN")) : PDL(@"NEW PROBE", @"NOWA SONDA");
            [md appendFormat:@"| %@ | %@ | `%@` | `%@` | `%@` | **%@** |\n",
             pd_md_cell(d.currentEntry.category),
             pd_md_cell(d.currentEntry.parameterName),
             pd_md_cell(d.currentEntry.apiCallName),
             pd_md_cell(d.baselineValue ?: @"-"),
             pd_md_cell(d.currentEntry.rawValue),
             status];
        }
    } else {
        [md appendString:PDL(@"## 5. Full List of Live API Readings\n\n", @"## 5. Pełna lista rzeczywistych odczytów API\n\n")];
        [md appendString:PDL(@"| Category | Parameter | API Call | Observed Value |\n", @"| Kategoria | Parametr | Wywołanie API | Odczytana wartość |\n")];
        [md appendString:@"|---|---|---|---|\n"];
        for (PDProbeEntry *e in current.entries) {
            [md appendFormat:@"| %@ | %@ | `%@` | `%@` |\n",
             pd_md_cell(e.category),
             pd_md_cell(e.parameterName),
             pd_md_cell(e.apiCallName),
             pd_md_cell(e.rawValue)];
        }
    }

    return [md copy];
}

@end

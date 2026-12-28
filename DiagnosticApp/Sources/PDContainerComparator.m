#import "PDContainerComparator.h"
#import "PDLocalization.h"

@implementation PDContainerChannelResult

- (NSString *)verdictBadgeText {
    switch (self.verdict) {
        case PDIsolationVerdictIsolated:     return PDL(@"ISOLATED", @"ODIZOLOWANO");
        case PDIsolationVerdictLeaked:       return PDL(@"LEAKED!", @"PRZECIEK!");
        case PDIsolationVerdictInconclusive: return PDL(@"CHECK", @"SPRAWDŹ");
        case PDIsolationVerdictNotTested:    return PDL(@"NONE IN A", @"BRAK W A");
    }
    return @"INFO";
}

- (PDBadgeTone)badgeTone {
    switch (self.verdict) {
        case PDIsolationVerdictIsolated:     return PDBadgeToneMint;
        case PDIsolationVerdictLeaked:       return PDBadgeToneCoral;
        case PDIsolationVerdictInconclusive: return PDBadgeToneAmber;
        case PDIsolationVerdictNotTested:    return PDBadgeToneMuted;
    }
    return PDBadgeToneMuted;
}

- (NSString *)symbolName {
    switch (self.verdict) {
        case PDIsolationVerdictIsolated:     return @"lock.shield.fill";
        case PDIsolationVerdictLeaked:       return @"exclamationmark.octagon.fill";
        case PDIsolationVerdictInconclusive: return @"questionmark.diamond.fill";
        case PDIsolationVerdictNotTested:    return @"minus.circle";
    }
    return @"circle";
}

- (NSDictionary<NSString *, id> *)toDictionary {
    return @{
        @"id": self.channelId ?: @"",
        @"channel": self.channelName ?: @"",
        @"verdict": [self verdictBadgeText],
        @"valueA": self.valueInA ?: @"",
        @"valueB": self.valueInB ?: @"",
        @"note": self.summaryNote ?: @""
    };
}

@end

@implementation PDContainerComparisonReport

- (NSDictionary<NSString *, id> *)toDictionary {
    NSMutableArray *arr = [NSMutableArray arrayWithCapacity:self.results.count];
    for (PDContainerChannelResult *r in self.results) {
        [arr addObject:[r toDictionary]];
    }
    return @{
        @"containerA": self.containerAId ?: @"",
        @"containerB": self.containerBId ?: @"",
        @"capturedAAt": self.capturedAAt ?: @"",
        @"capturedBAt": self.capturedBAt ?: @"",
        @"sameContainerWarning": @(self.sameContainerWarning),
        @"isolatedCount": @(self.isolatedCount),
        @"leakedCount": @(self.leakedCount),
        @"inconclusiveCount": @(self.inconclusiveCount),
        @"untestedCount": @(self.untestedCount),
        @"headlineVerdict": self.headlineVerdict ?: @"",
        @"channels": arr
    };
}

@end

static NSString *pd_extract_between(NSString *raw, NSString *prefix, NSString * _Nullable delimiter) {
    if (!raw || !prefix) return @"";
    NSRange r = [raw rangeOfString:prefix];
    if (r.location == NSNotFound) return @"";
    NSString *sub = [raw substringFromIndex:(r.location + r.length)];
    if (delimiter.length > 0) {
        NSRange d = [sub rangeOfString:delimiter];
        if (d.location != NSNotFound) {
            sub = [sub substringToIndex:d.location];
        }
    }
    return [sub stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static BOOL pd_is_valid_marker_token(NSString *val) {
    return (val.length > 10 && [val hasPrefix:@"PD-"]);
}

static BOOL pd_is_error_or_timeout(NSString *val) {
    if (!val) return YES;
    return ([val hasPrefix:@"Błąd"] || [val hasPrefix:@"Error"] || [val containsString:@"timeout"] || [val containsString:@"timed out"] || [val containsString:@"Przekroczono"]);
}

@implementation PDContainerComparator

+ (NSString *)savedContainerAFilePath {
    NSArray<NSString *> *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *docDir = docs.firstObject ?: [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
    [[NSFileManager defaultManager] createDirectoryAtPath:docDir withIntermediateDirectories:YES attributes:nil error:nil];
    return [docDir stringByAppendingPathComponent:@"PrivacyDiagnostic_ContainerA.json"];
}

+ (BOOL)saveSnapshotAsContainerA:(PDSnapshot *)snapshot error:(NSError * _Nullable * _Nullable)error {
    NSData *data = [snapshot toJSONData];
    if (!data) return NO;
    return [data writeToFile:[self savedContainerAFilePath] options:NSDataWritingAtomic error:error];
}

+ (nullable PDSnapshot *)loadSavedContainerASnapshot {
    NSString *path = [self savedContainerAFilePath];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) return nil;
    NSData *data = [NSData dataWithContentsOfFile:path];
    return [PDSnapshot fromJSONData:data error:nil];
}

+ (BOOL)deleteSavedContainerASnapshot {
    return [[NSFileManager defaultManager] removeItemAtPath:[self savedContainerAFilePath] error:nil];
}

+ (PDContainerComparisonReport *)compareContainerA:(PDSnapshot *)snapshotA
                                    withContainerB:(PDSnapshot *)snapshotB {
    NSMutableDictionary<NSString *, PDProbeEntry *> *mapA = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, PDProbeEntry *> *mapB = [NSMutableDictionary dictionary];
    for (PDProbeEntry *e in snapshotA.entries) mapA[e.probeId] = e;
    for (PDProbeEntry *e in snapshotB.entries) mapB[e.probeId] = e;

    NSString *contA = pd_extract_between(mapA[@"iso.fs.home_documents"].rawValue, @"container=", @"|");
    NSString *contB = pd_extract_between(mapB[@"iso.fs.home_documents"].rawValue, @"container=", @"|");
    BOOL sameContainer = (contA.length > 0 && [contA isEqualToString:contB]);

    NSMutableArray<PDContainerChannelResult *> *results = [NSMutableArray array];

    // 1. Porównanie katalogów kontenerów
    {
        PDContainerChannelResult *r = [[PDContainerChannelResult alloc] init];
        r.channelId = @"identity.container_dir";
        r.channelName = PDL(@"Container Directory (NSHomeDirectory)", @"Katalog kontenera (NSHomeDirectory)");
        r.valueInA = contA.length ? contA : PDL(@"(unknown)", @"(nieznany)");
        r.valueInB = contB.length ? contB : PDL(@"(unknown)", @"(nieznany)");
        if (sameContainer) {
            r.verdict = PDIsolationVerdictInconclusive;
            r.summaryNote = PDL(@"Both snapshots were captured in the SAME container! Switch containers in LiveContainer before capturing B.", @"Oba odczyty wykonano w TYM SAMYM kontenerze! Przełącz kontener w LiveContainer przed odczytem B.");
        } else {
            r.verdict = PDIsolationVerdictIsolated;
            r.summaryNote = PDL(@"Separate data sandbox directories for Container A and Container B.", @"Osobne katalogi sandboksu danych dla Kontenera A i Kontenera B.");
        }
        [results addObject:r];
    }

    // 2. Porównanie IDFV
    {
        NSString *idfvA = mapA[@"id.uidevice.idfv"].rawValue ?: @"";
        NSString *idfvB = mapB[@"id.uidevice.idfv"].rawValue ?: @"";
        PDContainerChannelResult *r = [[PDContainerChannelResult alloc] init];
        r.channelId = @"identity.idfv";
        r.channelName = PDL(@"Identifier for Vendor (IDFV)", @"Identyfikator dostawcy (IDFV)");
        r.valueInA = idfvA;
        r.valueInB = idfvB;
        if (idfvA.length > 0 && [idfvA isEqualToString:idfvB]) {
            r.verdict = sameContainer ? PDIsolationVerdictInconclusive : PDIsolationVerdictLeaked;
            r.summaryNote = sameContainer
                ? PDL(@"The same container preserves its persistent IDFV.", @"Ten sam kontener zachowuje swój stały IDFV.")
                : PDL(@"Both containers return an identical IDFV — cross-instance user correlation is possible!", @"Oba kontenery zwracają identyczny IDFV — możliwa korelacja użytkownika między instancjami!");
        } else {
            r.verdict = PDIsolationVerdictIsolated;
            r.summaryNote = PDL(@"Each container has a unique IDFV.", @"Każdy kontener posiada unikalny identyfikator IDFV.");
        }
        [results addObject:r];
    }

    // 3. Porównanie IDFA
    {
        NSString *idfaA = pd_extract_between([@"idfa=" stringByAppendingString:(mapA[@"id.adsupport.idfa_att"].rawValue ?: @"")], @"idfa=", @"|");
        NSString *idfaB = pd_extract_between([@"idfa=" stringByAppendingString:(mapB[@"id.adsupport.idfa_att"].rawValue ?: @"")], @"idfa=", @"|");
        BOOL bothZero = [idfaA hasPrefix:@"00000000-0000"] && [idfaB hasPrefix:@"00000000-0000"];
        PDContainerChannelResult *r = [[PDContainerChannelResult alloc] init];
        r.channelId = @"identity.idfa";
        r.channelName = PDL(@"Advertising Identifier (IDFA)", @"Identyfikator reklamowy (IDFA)");
        r.valueInA = idfaA;
        r.valueInB = idfaB;
        if (bothZero) {
            r.verdict = PDIsolationVerdictIsolated;
            r.summaryNote = PDL(@"Both containers return a zeroed IDFA (ATT denied — no ad tracking).", @"Oba kontenery zwracają wyzerowany IDFA (odmowa ATT — brak śledzenia reklamowego).");
        } else if (idfaA.length > 0 && [idfaA isEqualToString:idfaB]) {
            r.verdict = sameContainer ? PDIsolationVerdictInconclusive : PDIsolationVerdictLeaked;
            r.summaryNote = PDL(@"Identical non-zero IDFA in both containers!", @"Identyczny niezerowy IDFA w obu kontenerach!");
        } else {
            r.verdict = PDIsolationVerdictIsolated;
            r.summaryNote = PDL(@"Distinct IDFA identifiers across containers.", @"Odrębne identyfikatory IDFA pomiędzy kontenerami.");
        }
        [results addObject:r];
    }

    // 4. Porównanie tożsamości magazynu WKWebsiteDataStore (UUID / Ephemeral)
    {
        NSString *wkA = mapA[@"iso.webkit.datastore_identity"].rawValue ?: @"";
        NSString *wkB = mapB[@"iso.webkit.datastore_identity"].rawValue ?: @"";
        NSString *uuidA = pd_extract_between(wkA, @"storeUUID=", nil);
        NSString *uuidB = pd_extract_between(wkB, @"storeUUID=", nil);
        BOOL ephA = [wkA containsString:@"isPersistent=NO"];
        BOOL ephB = [wkB containsString:@"isPersistent=NO"];

        PDContainerChannelResult *r = [[PDContainerChannelResult alloc] init];
        r.channelId = @"identity.webkit_store";
        r.channelName = PDL(@"WKWebsiteDataStore Store (UUID)", @"Magazyn WKWebsiteDataStore (UUID)");
        r.valueInA = wkA;
        r.valueInB = wkB;
        if (ephA && ephB) {
            r.verdict = PDIsolationVerdictIsolated;
            r.summaryNote = PDL(@"Both containers use ephemeral RAM stores (nonPersistentDataStore).", @"Oba kontenery korzystają z nietrwałych magazynów RAM (nonPersistentDataStore).");
        } else if ([uuidA hasPrefix:@"n/a"] && [uuidB hasPrefix:@"n/a"]) {
            r.verdict = sameContainer ? PDIsolationVerdictInconclusive : PDIsolationVerdictLeaked;
            r.summaryNote = PDL(@"Both containers use the host default shared WKWebsiteDataStore!", @"Oba kontenery używają domyślnego współdzielonego WKWebsiteDataStore hosta!");
        } else if (uuidA.length > 0 && [uuidA isEqualToString:uuidB]) {
            r.verdict = sameContainer ? PDIsolationVerdictInconclusive : PDIsolationVerdictLeaked;
            r.summaryNote = sameContainer
                ? PDL(@"The same container preserves its persistent WebKit UUID.", @"Ten sam kontener zachowuje swój trwały UUID WebKit.")
                : PDL(@"Containers A and B share the same WKWebsiteDataStore UUID (e.g. cloned config without rotation)!", @"Kontenery A i B współdzielą ten sam UUID WKWebsiteDataStore (np. sklonowano config bez rotacji)!");
        } else {
            r.verdict = PDIsolationVerdictIsolated;
            r.summaryNote = PDL(@"Separate persistent WebKit store UUIDs (iOS 17+).", @"Odrębne identyfikatory UUID trwałych magazynów WebKit (iOS 17+).");
        }
        [results addObject:r];
    }

    // 5. Wszystkie znaczniki kanarkowe marker.* (22 kanały zapisu i odczytu)
    for (PDProbeEntry *entryB in snapshotB.entries) {
        if (![entryB.probeId hasPrefix:@"marker."]) continue;
        PDProbeEntry *entryA = mapA[entryB.probeId];
        NSString *valA = entryA ? entryA.rawValue : PDL(@"Missing in snapshot A", @"Brak w snapshocie A");
        NSString *valB = entryB.rawValue ?: PDL(@"No marker", @"Brak znacznika");

        PDContainerChannelResult *r = [[PDContainerChannelResult alloc] init];
        r.channelId = entryB.probeId;
        r.channelName = entryB.parameterName;
        r.valueInA = valA;
        r.valueInB = valB;

        if (!pd_is_valid_marker_token(valA)) {
            if (pd_is_error_or_timeout(valA)) {
                r.verdict = PDIsolationVerdictInconclusive;
                r.summaryNote = PDL(@"A read/write error occurred for this store in Container A.", @"W Kontenerze A wystąpił błąd zapisu/odczytu tego magazynu.");
            } else {
                r.verdict = PDIsolationVerdictNotTested;
                r.summaryNote = PDL(@"No test marker was generated for this store in Container A.", @"W Kontenerze A nie wygenerowano znacznika testowego dla tego magazynu.");
            }
        } else if (pd_is_error_or_timeout(valB)) {
            r.verdict = PDIsolationVerdictInconclusive;
            r.summaryNote = PDL(@"Read error or timeout in Container B — inconclusive result.", @"Błąd odczytu lub limit czasu w Kontenerze B — wynik nierozstrzygający.");
        } else if ([valB isEqualToString:valA]) {
            if (sameContainer) {
                r.verdict = PDIsolationVerdictInconclusive;
                r.summaryNote = PDL(@"Marker persisted in the same container (confirms persistence in A; switch to B to verify isolation).", @"Znacznik zachowany w tym samym kontenerze (potwierdza trwałość w A; przełącz na B aby zbadać izolację).");
            } else {
                r.verdict = PDIsolationVerdictLeaked;
                r.summaryNote = PDL(@"DATA LEAK: Container B read the exact marker written in Container A!", @"PRZECIEK DANYCH: Kontener B odczytał dokładny znacznik zapisany w Kontenerze A!");
            }
        } else {
            r.verdict = PDIsolationVerdictIsolated;
            r.summaryNote = pd_is_valid_marker_token(valB)
                ? PDL(@"Container B holds its own distinct marker — full data separation.", @"Kontener B posiada własny, zupełnie inny znacznik — pełna separacja danych.")
                : PDL(@"Marker from Container A is not visible in Container B — store isolated.", @"Znacznik z Kontenera A nie jest widoczny w Kontenerze B — magazyn odizolowany.");
        }
        [results addObject:r];
    }

    // Sortowanie: Przecieki na samej górze -> Nierozstrzygnięte -> Odizolowane -> Nietestowane
    [results sortUsingComparator:^NSComparisonResult(PDContainerChannelResult *a, PDContainerChannelResult *b) {
        static const int rank[] = {
            [PDIsolationVerdictLeaked] = 0,
            [PDIsolationVerdictInconclusive] = 1,
            [PDIsolationVerdictIsolated] = 2,
            [PDIsolationVerdictNotTested] = 3
        };
        int ra = (a.verdict >= 0 && a.verdict <= 3) ? rank[a.verdict] : 3;
        int rb = (b.verdict >= 0 && b.verdict <= 3) ? rank[b.verdict] : 3;
        if (ra != rb) return (ra < rb) ? NSOrderedAscending : NSOrderedDescending;
        return [a.channelId compare:b.channelId];
    }];

    NSUInteger isoCnt = 0, leakCnt = 0, incCnt = 0, untCnt = 0;
    for (PDContainerChannelResult *r in results) {
        switch (r.verdict) {
            case PDIsolationVerdictIsolated:     isoCnt++; break;
            case PDIsolationVerdictLeaked:       leakCnt++; break;
            case PDIsolationVerdictInconclusive: incCnt++; break;
            case PDIsolationVerdictNotTested:    untCnt++; break;
        }
    }

    PDContainerComparisonReport *rep = [[PDContainerComparisonReport alloc] init];
    rep.containerAId = contA.length ? contA : PDL(@"Container A", @"Kontener A");
    rep.containerBId = contB.length ? contB : PDL(@"Container B", @"Kontener B");
    rep.capturedAAt = snapshotA.capturedAtISO ?: @"";
    rep.capturedBAt = snapshotB.capturedAtISO ?: @"";
    rep.sameContainerWarning = sameContainer;
    rep.isolatedCount = isoCnt;
    rep.leakedCount = leakCnt;
    rep.inconclusiveCount = incCnt;
    rep.untestedCount = untCnt;
    rep.results = [results copy];

    if (sameContainer) {
        rep.headlineVerdict = PDL(@"Comparing the same container (A = A)", @"Porównujesz ten sam kontener (A = A)");
    } else if (leakCnt > 0) {
        rep.headlineVerdict = [NSString stringWithFormat:PDL(@"Leak detected in %lu %@!", @"Wykryto przeciek w %lu %@!"),
                               (unsigned long)leakCnt,
                               (leakCnt == 1 ? PDL(@"store", @"magazynie") : PDL(@"stores", @"magazynach"))];
    } else if (isoCnt >= 5 && untCnt > 10) {
        rep.headlineVerdict = PDL(@"Identities isolated (generate markers in A)", @"Tożsamości odizolowane (wygeneruj znaczniki w A)");
    } else {
        rep.headlineVerdict = [NSString stringWithFormat:PDL(@"Full A ↔ B isolation (%lu channels OK)", @"Pełna izolacja A ↔ B (%lu kanałów OK)"), (unsigned long)isoCnt];
    }

    return rep;
}

@end

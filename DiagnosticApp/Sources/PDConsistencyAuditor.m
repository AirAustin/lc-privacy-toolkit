#import "PDConsistencyAuditor.h"
#import "PDLocalization.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

@implementation PDAuditFinding

- (NSString *)severityBadgeText {
    switch (self.severity) {
        case PDAuditSeverityError:   return PDL(@"ERROR", @"BŁĄD");
        case PDAuditSeverityWarning: return PDL(@"WARN", @"UWAGA");
        case PDAuditSeverityPass:    return PDL(@"CONSISTENT", @"SPÓJNE");
    }
    return @"INFO";
}

- (PDBadgeTone)badgeTone {
    switch (self.severity) {
        case PDAuditSeverityError:   return PDBadgeToneCoral;
        case PDAuditSeverityWarning: return PDBadgeToneAmber;
        case PDAuditSeverityPass:    return PDBadgeToneMint;
    }
    return PDBadgeToneSky;
}

- (NSString *)symbolName {
    switch (self.severity) {
        case PDAuditSeverityError:   return @"xmark.octagon.fill";
        case PDAuditSeverityWarning: return @"exclamationmark.triangle.fill";
        case PDAuditSeverityPass:    return @"checkmark.seal.fill";
    }
    return @"info.circle";
}

- (NSDictionary<NSString *, id> *)toDictionary {
    return @{
        @"id": self.checkId ?: @"",
        @"severity": [self severityBadgeText],
        @"area": self.area ?: @"",
        @"title": self.title ?: @"",
        @"explanation": self.explanation ?: @"",
        @"evidence": self.evidence ?: @""
    };
}

@end

@implementation PDAuditReport

- (NSArray<PDAuditFinding *> *)issuesOnly {
    NSMutableArray<PDAuditFinding *> *arr = [NSMutableArray array];
    for (PDAuditFinding *f in self.findings) {
        if (f.severity != PDAuditSeverityPass) {
            [arr addObject:f];
        }
    }
    return [arr copy];
}

- (NSDictionary<NSString *, id> *)toDictionary {
    NSMutableArray *list = [NSMutableArray arrayWithCapacity:self.findings.count];
    for (PDAuditFinding *f in self.findings) {
        [list addObject:[f toDictionary]];
    }
    return @{
        @"verdict": self.overallVerdictTitle ?: @"",
        @"deviceSummary": self.detectedDeviceSummary ?: @"",
        @"systemSummary": self.detectedSystemSummary ?: @"",
        @"passCount": @(self.passCount),
        @"warningCount": @(self.warningCount),
        @"errorCount": @(self.errorCount),
        @"findings": list
    };
}

@end

// ============================================================================
// NIEZALEŻNA TABELA REFERENCYJNA SPECYFIKACJI APPLE IPHONE (DO WALIDACJI FIZYKI SPRZĘTU)
// ============================================================================

typedef struct {
    const char *machine;
    const char *board;
    const char *marketingName;
    const char *gpuChipToken;
    int ramGiB;
    int cores;
    int pxW, pxH;
    int ptW, ptH;
    int scale;
    double nativeScale;
    int maxHz;
    int biometry;   // 1 = TouchID (Home), 2 = FaceID
    int supports5G; // 0 = tylko LTE, 1 = 5G
    int minIOSMajor;
} PDRefDeviceSpec;

static const PDRefDeviceSpec kPDRefSpecs[] = {
    {"iPhone18,3", "V57AP",  "iPhone 17",          "A19",     8,  6, 1206, 2622, 402, 874, 3, 3.00, 120, 2, 1, 26},
    {"iPhone18,1", "V53AP",  "iPhone 17 Pro",      "A19 Pro", 12, 6, 1206, 2622, 402, 874, 3, 3.00, 120, 2, 1, 26},
    {"iPhone18,2", "V54AP",  "iPhone 17 Pro Max",  "A19 Pro", 12, 6, 1320, 2868, 440, 956, 3, 3.00, 120, 2, 1, 26},
    {"iPhone18,4", "D23AP",  "iPhone Air",         "A19 Pro", 12, 6, 1260, 2736, 420, 912, 3, 3.00, 120, 2, 1, 26},
    {"iPhone18,5", "V159AP", "iPhone 17e",         "A19",     8,  6, 1170, 2532, 390, 844, 3, 3.00, 60,  2, 1, 26},
    {"iPhone17,3", "D47AP",  "iPhone 16",          "A18",     8,  6, 1179, 2556, 393, 852, 3, 3.00, 60,  2, 1, 18},
    {"iPhone17,4", "D48AP",  "iPhone 16 Plus",     "A18",     8,  6, 1290, 2796, 430, 932, 3, 3.00, 60,  2, 1, 18},
    {"iPhone17,1", "D93AP",  "iPhone 16 Pro",      "A18 Pro", 8,  6, 1206, 2622, 402, 874, 3, 3.00, 120, 2, 1, 18},
    {"iPhone17,2", "D94AP",  "iPhone 16 Pro Max",  "A18 Pro", 8,  6, 1320, 2868, 440, 956, 3, 3.00, 120, 2, 1, 18},
    {"iPhone17,5", "V59AP",  "iPhone 16e",         "A18",     8,  6, 1170, 2532, 390, 844, 3, 3.00, 60,  2, 1, 18},
    {"iPhone15,4", "D37AP",  "iPhone 15",          "A16",     6,  6, 1179, 2556, 393, 852, 3, 3.00, 60,  2, 1, 17},
    {"iPhone15,5", "D38AP",  "iPhone 15 Plus",     "A16",     6,  6, 1290, 2796, 430, 932, 3, 3.00, 60,  2, 1, 17},
    {"iPhone16,1", "D83AP",  "iPhone 15 Pro",      "A17 Pro", 8,  6, 1179, 2556, 393, 852, 3, 3.00, 120, 2, 1, 17},
    {"iPhone16,2", "D84AP",  "iPhone 15 Pro Max",  "A17 Pro", 8,  6, 1290, 2796, 430, 932, 3, 3.00, 120, 2, 1, 17},
    {"iPhone14,7", "D27AP",  "iPhone 14",          "A15",     6,  6, 1170, 2532, 390, 844, 3, 3.00, 60,  2, 1, 16},
    {"iPhone14,8", "D28AP",  "iPhone 14 Plus",     "A15",     6,  6, 1284, 2778, 428, 926, 3, 3.00, 60,  2, 1, 16},
    {"iPhone15,2", "D73AP",  "iPhone 14 Pro",      "A16",     6,  6, 1179, 2556, 393, 852, 3, 3.00, 120, 2, 1, 16},
    {"iPhone15,3", "D74AP",  "iPhone 14 Pro Max",  "A16",     6,  6, 1290, 2796, 430, 932, 3, 3.00, 120, 2, 1, 16},
    {"iPhone14,4", "D16AP",  "iPhone 13 mini",     "A15",     4,  6, 1080, 2340, 375, 812, 3, 2.88, 60,  2, 1, 15},
    {"iPhone14,5", "D17AP",  "iPhone 13",          "A15",     4,  6, 1170, 2532, 390, 844, 3, 3.00, 60,  2, 1, 15},
    {"iPhone14,2", "D63AP",  "iPhone 13 Pro",      "A15",     6,  6, 1170, 2532, 390, 844, 3, 3.00, 120, 2, 1, 15},
    {"iPhone14,3", "D64AP",  "iPhone 13 Pro Max",  "A15",     6,  6, 1284, 2778, 428, 926, 3, 3.00, 120, 2, 1, 15},
    {"iPhone13,1", "D52gAP", "iPhone 12 mini",     "A14",     4,  6, 1080, 2340, 375, 812, 3, 2.88, 60,  2, 1, 14},
    {"iPhone13,2", "D53gAP", "iPhone 12",          "A14",     4,  6, 1170, 2532, 390, 844, 3, 3.00, 60,  2, 1, 14},
    {"iPhone13,3", "D53pAP", "iPhone 12 Pro",      "A14",     6,  6, 1170, 2532, 390, 844, 3, 3.00, 60,  2, 1, 14},
    {"iPhone13,4", "D54pAP", "iPhone 12 Pro Max",  "A14",     6,  6, 1284, 2778, 428, 926, 3, 3.00, 60,  2, 1, 14},
    {"iPhone12,1", "N104AP", "iPhone 11",          "A13",     4,  6, 828,  1792, 414, 896, 2, 2.00, 60,  2, 0, 13},
    {"iPhone12,3", "D421AP", "iPhone 11 Pro",      "A13",     4,  6, 1125, 2436, 375, 812, 3, 3.00, 60,  2, 0, 13},
    {"iPhone12,5", "D431AP", "iPhone 11 Pro Max",  "A13",     4,  6, 1242, 2688, 414, 896, 3, 3.00, 60,  2, 0, 13},
    {"iPhone14,6", "D49AP",  "iPhone SE (3. gen)", "A15",     4,  6, 750,  1334, 375, 667, 2, 2.00, 60,  1, 1, 15},
    {"iPhone12,8", "D79AP",  "iPhone SE (2. gen)", "A13",     3,  6, 750,  1334, 375, 667, 2, 2.00, 60,  1, 0, 13}
};

static const PDRefDeviceSpec *pd_lookup_spec(NSString *machine) {
    if (!machine || machine.length == 0) return NULL;
    const char *m = machine.UTF8String;
    size_t count = sizeof(kPDRefSpecs) / sizeof(kPDRefSpecs[0]);
    for (size_t i = 0; i < count; i++) {
        if (strcmp(kPDRefSpecs[i].machine, m) == 0) {
            return &kPDRefSpecs[i];
        }
    }
    return NULL;
}

// Pomocnicze parsery liczb i wersji z tekstowych wartości sond
static uint64_t pd_parse_leading_u64(NSString *s) {
    if (!s || s.length == 0) return 0;
    return strtoull(s.UTF8String, NULL, 10);
}

static long pd_parse_after_prefix(NSString *s, NSString *prefix, BOOL *foundOut) {
    if (foundOut) *foundOut = NO;
    if (!s || !prefix) return 0;
    NSRange r = [s rangeOfString:prefix];
    if (r.location == NSNotFound) return 0;
    if (foundOut) *foundOut = YES;
    NSString *tail = [s substringFromIndex:(r.location + r.length)];
    return strtol(tail.UTF8String, NULL, 10);
}

static NSString *pd_normalize_os_ver(NSString *ver) {
    if (!ver) return @"";
    NSString *trimmed = [ver stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    while ([trimmed hasSuffix:@".0"] && [trimmed componentsSeparatedByString:@"."].count > 2) {
        trimmed = [trimmed substringToIndex:trimmed.length - 2];
    }
    return trimmed;
}

static BOOL pd_all_strings_equal(NSArray<NSString *> *vals) {
    if (vals.count <= 1) return YES;
    NSString *first = vals.firstObject;
    for (NSString *v in vals) {
        if (![v isEqualToString:first]) return NO;
    }
    return YES;
}

static void pd_add_finding(NSMutableArray<PDAuditFinding *> *list,
                           NSString *cid,
                           PDAuditSeverity sev,
                           NSString *area,
                           NSString *title,
                           NSString *explanation,
                           NSString *evidence) {
    PDAuditFinding *f = [[PDAuditFinding alloc] init];
    f.checkId = cid;
    f.severity = sev;
    f.area = area;
    f.title = title;
    f.explanation = explanation;
    f.evidence = evidence;
    [list addObject:f];
}

@implementation PDConsistencyAuditor

+ (PDAuditReport *)evaluateSnapshot:(PDSnapshot *)snapshot
                     screenGeometry:(nullable PDScreenGeometrySnapshot *)geometry {
    NSMutableDictionary<NSString *, NSString *> *m = [NSMutableDictionary dictionaryWithCapacity:snapshot.entries.count];
    for (PDProbeEntry *e in snapshot.entries) {
        m[e.probeId] = e.rawValue ?: @"";
    }

    NSMutableArray<PDAuditFinding *> *findings = [NSMutableArray array];

    // ------------------------------------------------------------------------
    // 1. SPÓJNOŚĆ MODELU SPRZĘTU (hw.machine, hw.model, uname)
    // ------------------------------------------------------------------------
    NSString *mach1 = m[@"model.sysctlbyname.hw_machine"] ?: @"";
    NSString *mach2 = m[@"model.sysctl.ctl_hw_machine"] ?: @"";
    NSString *mach3 = m[@"model.uname.machine"] ?: @"";
    NSString *board1 = m[@"model.sysctlbyname.hw_model"] ?: @"";
    NSString *board2 = m[@"model.sysctl.ctl_hw_model"] ?: @"";
    NSString *gpuName = m[@"model.metal.gpu_name"] ?: @"";

    BOOL machConsistent = pd_all_strings_equal(@[mach1, mach2, mach3]);
    BOOL boardConsistent = [board1 isEqualToString:board2];
    const PDRefDeviceSpec *spec = pd_lookup_spec(mach1);

    NSString *areaHW = PDL(@"Hardware & Model", @"Sprzęt i Model");
    NSString *areaMemCPU = PDL(@"Memory & CPU", @"Pamięć i CPU");
    NSString *areaOS = PDL(@"OS & Kernel", @"System i Jądro");
    NSString *areaDisk = PDL(@"Disk & Files", @"Dysk i Pliki");
    NSString *areaTimePower = PDL(@"Time & Power", @"Czas i Zasilanie");
    NSString *areaScreen = PDL(@"Screen & Views", @"Ekran i Widoki");
    NSString *areaLoc = PDL(@"Locale & Time", @"Lokalizacja i Czas");
    NSString *areaIdNet = PDL(@"Identifiers & Network", @"Identyfikatory i Sieć");
    NSString *areaStealth = PDL(@"Stealth & Environment", @"Stealth i Środowisko");

    if (!machConsistent || !boardConsistent) {
        pd_add_finding(findings, @"hw.multi_api", PDAuditSeverityError, areaHW,
                       PDL(@"Model identifier mismatch between sysctl and uname", @"Rozbieżność identyfikatora modelu między sysctl i uname"),
                       PDL(@"sysctlbyname, sysctl(CTL_HW), and uname() return different hardware identifiers.", @"Funkcje sysctlbyname, sysctl(CTL_HW) oraz uname() zwracają różne identyfikatory sprzętu."),
                       [NSString stringWithFormat:@"hw.machine='%@' | CTL_HW='%@' | uname='%@' | board='%@'/'%@'",
                        mach1, mach2, mach3, board1, board2]);
    } else {
        pd_add_finding(findings, @"hw.multi_api", PDAuditSeverityPass, areaHW,
                       PDL(@"Model and board identifier consistent across C / Darwin", @"Identyfikator modelu i płyty głównej spójny w C / Darwin"),
                       PDL(@"All low-level vectors (sysctlbyname, sysctl(CTL_HW), and uname) report identical hardware.", @"Wszystkie niskopoziomowe wektory sysctlbyname, sysctl(CTL_HW) oraz uname zwracają identyczny sprzęt."),
                       [NSString stringWithFormat:@"machine=%@ · board=%@", mach1, board1]);
    }

    // ------------------------------------------------------------------------
    // 2. ZGODNOŚĆ KATALOGOWA SPRZĘTU (Board, GPU Metal, RAM, Biometria, 5G)
    // ------------------------------------------------------------------------
    uint64_t ramPI   = pd_parse_leading_u64(m[@"ram.processinfo.physicalMemory"]);
    uint64_t ramSC   = pd_parse_leading_u64(m[@"ram.sysctlbyname.hw_memsize"]);
    uint64_t ramMIB  = pd_parse_leading_u64(m[@"ram.sysctl.ctl_hw_memsize"]);
    uint64_t ramHost = pd_parse_leading_u64(m[@"ram.mach.host_basic_info"]);
    uint64_t ramAvail = pd_parse_leading_u64(m[@"ram.os_proc_available_memory"]);

    if (spec != NULL) {
        NSMutableArray<NSString *> *hwMismatches = [NSMutableArray array];
        if (![board1.uppercaseString isEqualToString:[@(spec->board) uppercaseString]]) {
            [hwMismatches addObject:[NSString stringWithFormat:PDL(@"board '%@' instead of '%s'", @"płyta '%@' zamiast '%s'"), board1, spec->board]];
        }
        NSString *expectedChip = @(spec->gpuChipToken);
        if (gpuName.length > 0 && ![gpuName containsString:expectedChip]) {
            [hwMismatches addObject:[NSString stringWithFormat:PDL(@"GPU '%@' does not match chip %@ (%s)", @"GPU '%@' nie pasuje do układu %@ (%s)"), gpuName, expectedChip, spec->marketingName]];
        }
        uint64_t expectedRamBytes = (uint64_t)spec->ramGiB * 1024ULL * 1024ULL * 1024ULL;
        if (ramSC > 0 && llabs((long long)ramSC - (long long)expectedRamBytes) > (512LL * 1024LL * 1024LL)) {
            [hwMismatches addObject:[NSString stringWithFormat:PDL(@"RAM %.1f GiB instead of %d GiB", @"RAM %.1f GiB zamiast %d GiB"),
                                     (double)ramSC / (1024.0 * 1024.0 * 1024.0), spec->ramGiB]];
        }
        NSString *bioRaw = m[@"sensors.localauth.biometry"] ?: @"";
        if (spec->biometry == 1 && [bioRaw containsString:@"type=FaceID"]) {
            [hwMismatches addObject:PDL(@"FaceID reported on a TouchID model", @"raportowane FaceID na modelu z przyciskiem TouchID")];
        } else if (spec->biometry == 2 && [bioRaw containsString:@"type=TouchID"]) {
            [hwMismatches addObject:PDL(@"TouchID reported on a FaceID model", @"raportowane TouchID na modelu z FaceID")];
        }
        NSString *ratRaw = m[@"tel.ctnetwork.radioTech"] ?: @"";
        if (spec->supports5G == 0 && [ratRaw containsString:@"TechnologyNR"]) {
            [hwMismatches addObject:PDL(@"5G (NR) active on an LTE-only model", @"aktywne 5G (NR) na modelu obsługującym wyłącznie LTE")];
        }

        if (hwMismatches.count > 0) {
            pd_add_finding(findings, @"hw.catalog_spec", PDAuditSeverityError, areaHW,
                           [NSString stringWithFormat:PDL(@"Parameters mismatch %s specification", @"Niezgodność parametrów ze specyfikacją %s"), spec->marketingName],
                           [PDL(@"Detected traits impossible for the declared iPhone model: ", @"Wykryto cechy niemożliwe dla deklarowanego modelu iPhone'a: ") stringByAppendingString:[hwMismatches componentsJoinedByString:@"; "]],
                           [NSString stringWithFormat:@"Model=%@ (%s) · Board=%@ · GPU=%@ · RAM=%.1f GiB",
                            mach1, spec->marketingName, board1, gpuName, (double)ramSC / (1024.0 * 1024.0 * 1024.0)]);
        } else {
            pd_add_finding(findings, @"hw.catalog_spec", PDAuditSeverityPass, areaHW,
                           [NSString stringWithFormat:PDL(@"Hardware profile matches %s", @"Profil sprzętowy zgodny z %s"), spec->marketingName],
                           PDL(@"Board ID, Metal GPU, RAM size, biometry type, and 4G/5G modem match real Apple hardware specs.", @"Płyta główna, układ GPU Metal, rozmiar pamięci RAM, typ biometrii oraz modem 4G/5G odpowiadają prawdziwej specyfikacji Apple."),
                           [NSString stringWithFormat:@"%s (%@ · %@ · %@ · %d GiB RAM)",
                            spec->marketingName, mach1, board1, gpuName, spec->ramGiB]);
        }
    }

    // ------------------------------------------------------------------------
    // 3. SPÓJNOŚĆ PAMIĘCI RAM (NSProcessInfo vs sysctl vs Mach host_info)
    // ------------------------------------------------------------------------
    BOOL ramAllEqual = (ramPI > 0 && ramPI == ramSC && ramSC == ramMIB && ramMIB == ramHost);
    BOOL availValid = (ramAvail == 0 || ramAvail < ramPI);
    if (!ramAllEqual || !availValid) {
        pd_add_finding(findings, @"ram.cross_api", PDAuditSeverityError, areaMemCPU,
                       PDL(@"RAM size mismatch across APIs", @"Rozbieżność rozmiaru pamięci RAM pomiędzy API"),
                       !ramAllEqual
                           ? PDL(@"NSProcessInfo.physicalMemory, sysctl(hw.memsize), or host_info(HOST_BASIC_INFO) return different RAM sizes.", @"NSProcessInfo.physicalMemory, sysctl(hw.memsize) lub host_info(HOST_BASIC_INFO) zwracają różną ilość RAM.")
                           : PDL(@"os_proc_available_memory() exceeds total physical RAM!", @"os_proc_available_memory() przekracza całkowitą pamięć fizyczną RAM!"),
                       [NSString stringWithFormat:@"NSProcessInfo=%llu | sysctlbyname=%llu | CTL_HW=%llu | host_info=%llu | avail=%llu",
                        (unsigned long long)ramPI, (unsigned long long)ramSC, (unsigned long long)ramMIB,
                        (unsigned long long)ramHost, (unsigned long long)ramAvail]);
    } else {
        pd_add_finding(findings, @"ram.cross_api", PDAuditSeverityPass, areaMemCPU,
                       PDL(@"RAM consistent across all 4 vectors and process limit", @"Pamięć RAM spójna we wszystkich 4 wektorach i limicie procesu"),
                       PDL(@"NSProcessInfo, sysctlbyname, sysctl(CTL_HW), Mach host_info, and os_proc_available_memory fully agree.", @"NSProcessInfo, sysctlbyname, sysctl(CTL_HW), Mach host_info oraz os_proc_available_memory są w pełni zgodne."),
                       [NSString stringWithFormat:@"%.2f GiB (%llu B) · avail %.0f MiB",
                        (double)ramPI / (1024.0 * 1024.0 * 1024.0), (unsigned long long)ramPI, (double)ramAvail / (1024.0 * 1024.0)]);
    }

    // ------------------------------------------------------------------------
    // 4. SPÓJNOŚĆ RDZENI CPU (Natywne API vs WebKit JS hardwareConcurrency)
    // ------------------------------------------------------------------------
    long cpuPI = [m[@"cpu.processinfo.processorCount"] integerValue];
    long cpuAct = [m[@"cpu.processinfo.activeProcessorCount"] integerValue];
    long cpuSysconf = [m[@"cpu.posix.sysconf"] integerValue];
    BOOL fNcpu = NO, fHostCpu = NO;
    long cpuSc = pd_parse_after_prefix(m[@"cpu.sysctlbyname.ncpu_logical_phys"], @"ncpu=", &fNcpu);
    long cpuHost = pd_parse_after_prefix(m[@"cpu.mach.host_basic_info"], @"logical=", &fHostCpu);

    BOOL nativeCpuEqual = (cpuPI > 0 && cpuPI == cpuAct && cpuPI == cpuSysconf &&
                           (!fNcpu || cpuPI == cpuSc) && (!fHostCpu || cpuPI == cpuHost));
    if (!nativeCpuEqual) {
        pd_add_finding(findings, @"cpu.native", PDAuditSeverityError, areaMemCPU,
                       PDL(@"CPU core count mismatch in native APIs", @"Rozbieżność liczby rdzeni CPU w natywnych API"),
                       PDL(@"NSProcessInfo, sysctl, sysconf, or Mach host_info report different CPU core counts.", @"NSProcessInfo, sysctl, sysconf lub Mach host_info raportują różną liczbę rdzeni procesora."),
                       [NSString stringWithFormat:@"PI=%ld | active=%ld | sysctl=%ld | sysconf=%ld | host_info=%ld",
                        cpuPI, cpuAct, cpuSc, cpuSysconf, cpuHost]);
    } else {
        BOOL hasJsCores = NO;
        long jsCores = pd_parse_after_prefix(m[@"webkit.js.screen_cores_dark"], @"cores=", &hasJsCores);
        if (hasJsCores && jsCores > 0 && jsCores != cpuPI) {
            pd_add_finding(findings, @"cpu.webkit_vs_native", PDAuditSeverityWarning, areaMemCPU,
                           PDL(@"CPU core count differs between native process and WebKit JS", @"Różnica liczby rdzeni między procesem natywnym a WebKit JS"),
                           PDL(@"Native APIs agree, but the WebKit XPC process reports a different navigator.hardwareConcurrency (iOS WebKit often caps or reports its XPC pool).", @"Natywne API są spójne, ale proces XPC WebKit zwraca inną wartość navigator.hardwareConcurrency (WebKit w iOS często ogranicza lub raportuje pulę XPC)."),
                           [NSString stringWithFormat:PDL(@"Native C/ObjC/Mach = %ld cores · WebKit JS = %ld", @"Natywne C/ObjC/Mach = %ld rdzeni · WebKit JS = %ld"), cpuPI, jsCores]);
        } else {
            pd_add_finding(findings, @"cpu.native", PDAuditSeverityPass, areaMemCPU,
                           PDL(@"CPU core count consistent across C, Mach, ObjC, and WebKit", @"Liczba rdzeni CPU spójna w C, Mach, ObjC i WebKit"),
                           PDL(@"All native APIs and navigator.hardwareConcurrency report a consistent core count.", @"Wszystkie wywołania natywne oraz navigator.hardwareConcurrency raportują spójną liczbę rdzeni."),
                           [NSString stringWithFormat:PDL(@"%ld cores", @"%ld rdzeni"), cpuPI]);
        }
    }

    // ------------------------------------------------------------------------
    // 5. SPÓJNOŚĆ WERSJI iOS, KOMPILACJI (BUILD) I JĄDRA DARWIN
    // ------------------------------------------------------------------------
    NSString *iosUI = pd_normalize_os_ver(m[@"ios.uidevice.systemVersion"]);
    NSString *iosPI = pd_normalize_os_ver(m[@"ios.processinfo.osVersion"]);
    NSString *iosSC = pd_normalize_os_ver(m[@"ios.sysctlbyname.osproductversion"]);
    NSString *bldSC = m[@"build.sysctlbyname.osversion"] ?: @"";
    NSString *bldMIB = m[@"build.sysctl.ctl_kern_osversion"] ?: @"";
    NSString *plistCombined = m[@"ios.plist.systemversion"] ?: @"";
    NSString *piVerStr = m[@"ios.processinfo.osVersionString"] ?: @"";
    NSString *darwinSC = m[@"ios.sysctlbyname.osrelease"] ?: @"";
    NSString *darwinUname = m[@"ios.uname.release"] ?: @"";

    BOOL iosMatch = pd_all_strings_equal(@[iosUI, iosPI, iosSC]) &&
                    [plistCombined hasPrefix:iosUI] &&
                    [piVerStr containsString:iosUI];
    BOOL buildMatch = [bldSC isEqualToString:bldMIB] &&
                      (bldSC.length > 0) &&
                      [plistCombined containsString:bldSC] &&
                      [piVerStr containsString:bldSC];
    BOOL darwinMatch = [darwinSC isEqualToString:darwinUname] && darwinSC.length > 0;

    NSInteger iosMajor = [[iosUI componentsSeparatedByString:@"."].firstObject integerValue];
    NSInteger darwinMajor = [[darwinSC componentsSeparatedByString:@"."].firstObject integerValue];
    BOOL darwinFormulaOK = YES;
    if (iosMajor >= 15 && iosMajor <= 18) {
        darwinFormulaOK = (darwinMajor == iosMajor + 6); // iOS 15->21, 16->22, 17->23, 18->24
    } else if (iosMajor == 26) {
        darwinFormulaOK = (darwinMajor == 25);
    } else if (iosMajor >= 27) {
        darwinFormulaOK = (darwinMajor >= 26);
    }
    BOOL modelMinOSOK = (spec == NULL || iosMajor >= spec->minIOSMajor);

    if (!iosMatch || !buildMatch || !darwinMatch || !darwinFormulaOK || !modelMinOSOK) {
        NSString *reason = !modelMinOSOK
            ? [NSString stringWithFormat:PDL(@"Model %@ launched with iOS %d, yet reports older iOS %@!", @"Model %@ zadebiutował z iOS %d, a raportuje starszy iOS %@!"), mach1, spec->minIOSMajor, iosUI]
            : (!darwinFormulaOK
                ? [NSString stringWithFormat:PDL(@"Darwin kernel %@ does not match iOS line %@!", @"Wersja jądra Darwin %@ nie odpowiada linii iOS %@!"), darwinSC, iosUI]
                : PDL(@"iOS version, Build number, or Darwin kernel mismatch across UIDevice, NSProcessInfo, sysctl, and SystemVersion.plist.", @"Rozbieżność wersji iOS, numeru Build lub jądra Darwin pomiędzy UIDevice, NSProcessInfo, sysctl i SystemVersion.plist."));
        pd_add_finding(findings, @"os.version_consistency", PDAuditSeverityError, areaOS,
                       PDL(@"iOS version, Build, or Darwin kernel inconsistency", @"Niespójność wersji systemu iOS, Build lub Darwin"),
                       reason,
                       [NSString stringWithFormat:@"UIDevice=%@ | NSProcessInfo=%@ | sysctl=%@ | Build=%@/%@ | Plist=%@ | Darwin=%@/%@",
                        iosUI, iosPI, iosSC, bldSC, bldMIB, plistCombined, darwinSC, darwinUname]);
    } else {
        pd_add_finding(findings, @"os.version_consistency", PDAuditSeverityPass, areaOS,
                       PDL(@"iOS version, Build number, and Darwin kernel fully consistent", @"Wersja iOS, numer kompilacji Build oraz jądro Darwin w pełni spójne"),
                       PDL(@"UIDevice, NSProcessInfo, sysctl, uname, and SystemVersion.plist return a consistent and historically valid OS release.", @"UIDevice, NSProcessInfo, sysctl, uname oraz SystemVersion.plist zwracają zgodne i historycznie poprawne wydanie systemu."),
                       [NSString stringWithFormat:@"iOS %@ (Build %@) · Darwin %@", iosUI, bldSC, darwinSC]);
    }

    // Sprawdzenie WebKit JS User-Agent względem wersji iOS
    NSString *wkUA = m[@"webkit.js.userAgent"] ?: @"";
    if (wkUA.length > 0) {
        NSString *expectedUAToken = [NSString stringWithFormat:@"OS %@", [iosUI stringByReplacingOccurrencesOfString:@"." withString:@"_"]];
        // Na iOS 26+ prawdziwy Safari/WebKit zamraża token UA na 'CPU iPhone OS 18_7 like Mac OS X'
        BOOL frozenModernUA = (iosMajor >= 26 && [wkUA containsString:@"OS 18_"]);
        if (![wkUA containsString:expectedUAToken] && !frozenModernUA) {
            pd_add_finding(findings, @"os.webkit_ua", PDAuditSeverityWarning, areaOS,
                           PDL(@"WKWebView User-Agent differs from iOS version", @"User-Agent w WKWebView różni się od wersji iOS"),
                           PDL(@"navigator.userAgent in WebKit contains a different OS version than UIDevice.systemVersion (check JS sync in WKWebView).", @"Nagłówek navigator.userAgent w WebKit zawiera inną wersję systemu niż UIDevice.systemVersion (sprawdź opcję synchronizacji JS w WKWebView)."),
                           [NSString stringWithFormat:@"iOS=%@ · UA='%@'", iosUI, wkUA]);
        }
    }

    // ------------------------------------------------------------------------
    // 6. SPÓJNOŚĆ NAZWY HOSTA (NSProcessInfo vs gethostname vs uname vs sysctl)
    // ------------------------------------------------------------------------
    NSString *hn1 = m[@"devname.processinfo.hostname"] ?: @"";
    NSString *hn2 = m[@"devname.posix.gethostname"] ?: @"";
    NSString *hn3 = m[@"devname.uname.nodename"] ?: @"";
    NSString *hn4 = m[@"devname.sysctlbyname.hostname"] ?: @"";
    if (!pd_all_strings_equal(@[hn1, hn2, hn3, hn4])) {
        pd_add_finding(findings, @"host.name", PDAuditSeverityError, areaOS,
                       PDL(@"Hostname mismatch between NSProcessInfo and POSIX/sysctl", @"Rozbieżność nazwy hosta pomiędzy NSProcessInfo i POSIX/sysctl"),
                       PDL(@"NSProcessInfo.hostName differs from gethostname(), uname().nodename, or sysctl(kern.hostname).", @"NSProcessInfo.hostName różni się od gethostname(), uname().nodename lub sysctl(kern.hostname)."),
                       [NSString stringWithFormat:@"NSProcessInfo='%@' | gethostname='%@' | uname='%@' | sysctl='%@'",
                        hn1, hn2, hn3, hn4]);
    } else {
        pd_add_finding(findings, @"host.name", PDAuditSeverityPass, areaOS,
                       PDL(@"Hostname consistent across Foundation, POSIX, and sysctl", @"Nazwa hosta spójna w Foundation, POSIX i sysctl"),
                       PDL(@"All four network node name interfaces return the same value.", @"Wszystkie cztery interfejsy nazwy węzła sieciowego zwracają tę samą wartość."),
                       [NSString stringWithFormat:@"hostname='%@' · UIDevice.name='%@'", hn1, m[@"devname.uidevice.name"] ?: @""]);
    }

    // ------------------------------------------------------------------------
    // 7. SPÓJNOŚĆ PAMIĘCI MASOWEJ (Total / Free / Important / Wyrównanie bloków)
    // ------------------------------------------------------------------------
    uint64_t dTotFM = pd_parse_leading_u64(m[@"disk.nsfm.total"]);
    uint64_t dTotURL = pd_parse_leading_u64(m[@"disk.nsurl.total"]);
    uint64_t dTotSt = pd_parse_leading_u64(m[@"disk.c.statfs_total"]);
    uint64_t dFreeFM = pd_parse_leading_u64(m[@"disk.nsfm.free"]);
    uint64_t dFreeURL = pd_parse_leading_u64(m[@"disk.nsurl.avail"]);
    uint64_t dFreeSt = pd_parse_leading_u64(m[@"disk.c.statfs_free"]);
    uint64_t dImpURL = pd_parse_leading_u64(m[@"disk.nsurl.avail_important"]);

    BOOL totalEq = (dTotFM > 0 && dTotFM == dTotURL && dTotURL == dTotSt);
    // Wolne miejsce na żywym systemie plików może drgnąć o kilka bloków 4KB pomiędzy wywołaniami
    BOOL freeClose = (dFreeFM > 0 &&
                      llabs((long long)dFreeFM - (long long)dFreeURL) <= 65536LL &&
                      llabs((long long)dFreeFM - (long long)dFreeSt) <= 65536LL);
    BOOL diskLogicOK = (dFreeFM < dTotFM) && (dImpURL == 0 || dImpURL >= dFreeURL);

    if (!totalEq || !freeClose || !diskLogicOK) {
        pd_add_finding(findings, @"disk.consistency", PDAuditSeverityError, areaDisk,
                       PDL(@"Storage metrics mismatch", @"Rozbieżność metryk pamięci masowej"),
                       !diskLogicOK
                           ? PDL(@"Invalid capacity relationship (free >= total or ImportantUsage < AvailableCapacity).", @"Nielogiczna relacja pojemności (wolne miejsce >= całkowite lub ImportantUsage < AvailableCapacity).")
                           : PDL(@"NSFileManager, NSURL, and statfs() return inconsistent volume sizes.", @"NSFileManager, NSURL oraz statfs() zwracają niespójne rozmiary partycji."),
                       [NSString stringWithFormat:@"Total(FM/URL/statfs)=%llu/%llu/%llu | Free=%llu/%llu/%llu | Important=%llu",
                        (unsigned long long)dTotFM, (unsigned long long)dTotURL, (unsigned long long)dTotSt,
                        (unsigned long long)dFreeFM, (unsigned long long)dFreeURL, (unsigned long long)dFreeSt,
                        (unsigned long long)dImpURL]);
    } else {
        pd_add_finding(findings, @"disk.consistency", PDAuditSeverityPass, areaDisk,
                       PDL(@"Disk metrics consistent across NSFileManager, NSURL, and statfs", @"Metryki dysku spójne w NSFileManager, NSURL i statfs"),
                       PDL(@"Total capacity, free space, and ImportantUsage maintain valid APFS relationships.", @"Całkowita pojemność, wolna przestrzeń oraz pula ImportantUsage zachowują prawidłowe relacje APFS."),
                       [NSString stringWithFormat:@"Total %.2f GB · Free %.2f GB · Important %.2f GB",
                        (double)dTotFM / 1e9, (double)dFreeFM / 1e9, (double)dImpURL / 1e9]);
    }

    // ------------------------------------------------------------------------
    // 8. SPÓJNOŚĆ ZEGARÓW UPTIME I KERN.BOOTTIME
    // ------------------------------------------------------------------------
    long upPI = (long)pd_parse_leading_u64(m[@"uptime.processinfo.systemUptime"]);
    long upClk = (long)pd_parse_leading_u64(m[@"uptime.c.clock_gettime"]);
    BOOL hasBootDelta = NO, hasBootEpoch1 = NO, hasBootEpoch2 = NO;
    long bootDelta = pd_parse_after_prefix(m[@"uptime.sysctlbyname.boottime"], @"uptime ~", &hasBootDelta);
    long bootEp1 = pd_parse_after_prefix(m[@"uptime.sysctlbyname.boottime"], @"boot=", &hasBootEpoch1);
    long bootEp2 = pd_parse_after_prefix(m[@"uptime.sysctl.ctl_kern_boottime"], @"boot_epoch=", &hasBootEpoch2);

    BOOL bootMibMatch = (!hasBootEpoch1 || !hasBootEpoch2 || labs(bootEp1 - bootEp2) <= 2);
    // Na prawdziwym iOS czas od rozruchu (kern.boottime, obejmuje sen) jest ZAWSZE >= systemUptime (czas aktywny bez snu, tolerancja 15s)
    BOOL bootNotSmallerThanAwake = (!hasBootDelta || (bootDelta + 15 >= upPI));
    BOOL clockMatchesPI = (upClk <= 0 || labs(upPI - upClk) <= 10);

    if (!bootMibMatch || !bootNotSmallerThanAwake) {
        pd_add_finding(findings, @"time.uptime", PDAuditSeverityError, areaTimePower,
                       PDL(@"Contradiction between systemUptime and kern.boottime", @"Sprzeczność pomiędzy systemUptime a kern.boottime"),
                       PDL(@"Time since kern.boottime is shorter than active systemUptime, or sysctlbyname differs from sysctl(CTL_KERN).", @"Czas od rozruchu kern.boottime jest krótszy niż aktywny systemUptime albo sysctlbyname różni się od sysctl(CTL_KERN)."),
                       [NSString stringWithFormat:@"systemUptime=%ld s | CLOCK_UPTIME_RAW=%ld s | kern.boottime ~%ld s",
                        upPI, upClk, bootDelta]);
    } else if (!clockMatchesPI) {
        pd_add_finding(findings, @"time.uptime", PDAuditSeverityWarning, areaTimePower,
                       PDL(@"Difference between NSProcessInfo.systemUptime and clock_gettime(UPTIME_RAW)", @"Różnica między NSProcessInfo.systemUptime a clock_gettime(UPTIME_RAW)"),
                       PDL(@"NSProcessInfo and kern.boottime agree, but low-level CLOCK_UPTIME_RAW reports a different time (clock_gettime hook is disabled).", @"NSProcessInfo i kern.boottime są spójne, ale niskopoziomowy zegar CLOCK_UPTIME_RAW wskazuje inny czas (opcja hookowania clock_gettime jest wyłączona)."),
                       [NSString stringWithFormat:@"systemUptime=%ld s · kern.boottime ~%ld s · CLOCK_UPTIME_RAW=%ld s",
                        upPI, bootDelta, upClk]);
    } else {
        pd_add_finding(findings, @"time.uptime", PDAuditSeverityPass, areaTimePower,
                       PDL(@"Uptime clocks and kern.boottime fully consistent", @"Zegary Uptime i czas rozruchu kern.boottime w pełni spójne"),
                       PDL(@"NSProcessInfo.systemUptime, clock_gettime(CLOCK_UPTIME_RAW), and kern.boottime preserve natural XNU kernel alignment.", @"NSProcessInfo.systemUptime, clock_gettime(CLOCK_UPTIME_RAW) oraz kern.boottime zachowują naturalną relację jądra XNU."),
                       [NSString stringWithFormat:@"awake=%ld s · wall_since_boot ~%ld s", upPI, bootDelta]);
    }

    // ------------------------------------------------------------------------
    // 9. ZNACZNIKI CZASOWE PLIKÓW ORAZ BATERIA
    // ------------------------------------------------------------------------
    BOOL hasStatMtime = NO;
    long stMtime = pd_parse_after_prefix(m[@"fs_time.c.stat_sysver"], @"mtime=", &hasStatMtime);
    long fmMtime = (long)pd_parse_leading_u64(m[@"fs_time.nsfm.attributes"]);
    long urlMtime = (long)pd_parse_leading_u64(m[@"fs_time.nsurl.moddate"]);
    long nowEpoch = (long)[[NSDate date] timeIntervalSince1970];

    if (hasStatMtime && fmMtime > 0 && urlMtime > 0) {
        if (stMtime != fmMtime || fmMtime != urlMtime || stMtime > nowEpoch + 300) {
            pd_add_finding(findings, @"fs.timestamps", PDAuditSeverityError, areaDisk,
                           PDL(@"Inconsistent or future timestamps on SystemVersion.plist", @"Niespójne lub przyszłe znaczniki czasu SystemVersion.plist"),
                           PDL(@"mtime readings from stat(), NSFileManager, and NSURL disagree or point to a future date.", @"Odczyty mtime przez stat(), NSFileManager oraz NSURL różnią się od siebie lub wskazują datę w przyszłości."),
                           [NSString stringWithFormat:@"stat=%ld | NSFileManager=%ld | NSURL=%ld", stMtime, fmMtime, urlMtime]);
        } else {
            pd_add_finding(findings, @"fs.timestamps", PDAuditSeverityPass, areaDisk,
                           PDL(@"File timestamps consistent across POSIX stat, NSFileManager, and NSURL", @"Znaczniki czasowe plików spójne w POSIX stat, NSFileManager i NSURL"),
                           PDL(@"All filesystem layers report an identical and valid modification time.", @"Wszystkie warstwy systemu plików raportują identyczny i prawidłowy czas modyfikacji."),
                           [NSString stringWithFormat:@"epoch=%ld", stMtime]);
        }
    }

    double batLvl = [m[@"battery.uidevice.level"] doubleValue];
    NSInteger batState = [m[@"battery.uidevice.state"] integerValue];
    if ((batState == 3 && batLvl >= 0.0 && batLvl < 0.98) || batLvl > 1.001) {
        pd_add_finding(findings, @"power.battery", PDAuditSeverityError, areaTimePower,
                       PDL(@"Battery level contradicts Full charging state", @"Sprzeczny poziom baterii ze stanem naładowania (Full)"),
                       PDL(@"Battery state reports Full (3) while charge level is below 100%.", @"Stan baterii wskazuje Full (3), podczas gdy poziom naładowania jest mniejszy niż 100%."),
                       [NSString stringWithFormat:@"level=%.2f · state=%ld", batLvl, (long)batState]);
    }

    // ------------------------------------------------------------------------
    // 10. AUDYT EKRANU, SCENY, OKNA, WIDOKÓW I SAFE AREA INSETS
    // ------------------------------------------------------------------------
    if (geometry != nil) {
        CGSize scrPt = geometry.screenBounds.size;
        CGSize natPx = geometry.screenNativeBounds.size;
        BOOL isMini = (fabs(natPx.width - 1080.0) < 1.0 && fabs(natPx.height - 2340.0) < 1.0 &&
                       fabs(scrPt.width - 375.0) < 1.0 && fabs(scrPt.height - 812.0) < 1.0 &&
                       fabs(geometry.screenNativeScale - 2.88) < 0.05);
        BOOL pxConsistent = isMini ||
            (fabs(scrPt.width * geometry.screenScale - natPx.width) < 1.5 &&
             fabs(scrPt.height * geometry.screenScale - natPx.height) < 1.5) ||
            (fabs(scrPt.height * geometry.screenScale - natPx.width) < 1.5 &&
             fabs(scrPt.width * geometry.screenScale - natPx.height) < 1.5);

        if (!pxConsistent) {
            pd_add_finding(findings, @"screen.math", PDAuditSeverityError, areaScreen,
                           PDL(@"Math mismatch between UIScreen.bounds × scale and nativeBounds", @"Niezgodność matematyczna UIScreen.bounds × scale z nativeBounds"),
                           PDL(@"Logical dimensions multiplied by scale do not match the declared physical panel resolution.", @"Wymiary logiczne pomnożone przez skalę nie dają zadeklarowanej rozdzielczości fizycznej panelu."),
                           [NSString stringWithFormat:@"bounds=%.0fx%.0f @ %.2fx (nativeScale %.2f) vs nativeBounds=%.0fx%.0f px",
                            scrPt.width, scrPt.height, geometry.screenScale, geometry.screenNativeScale, natPx.width, natPx.height]);
        } else if (spec != NULL &&
                   (abs((int)natPx.width - spec->pxW) > 1 || abs((int)natPx.height - spec->pxH) > 1 ||
                    fabs(geometry.screenNativeScale - spec->nativeScale) > 0.05)) {
            pd_add_finding(findings, @"screen.spec_match", PDAuditSeverityError, areaScreen,
                           [NSString stringWithFormat:PDL(@"Screen resolution does not match %s", @"Rozdzielczość ekranu nie pasuje do %s"), spec->marketingName],
                           PDL(@"The declared device model has a different physical display panel or native scale.", @"Zadeklarowany model telefonu posiada fizycznie inny panel wyświetlacza lub inną skalę natywną."),
                           [NSString stringWithFormat:PDL(@"Observed %.0fx%.0f @ native %.2fx · Expected %dx%d @ %.2fx", @"Odczytano %.0fx%.0f @ native %.2fx · Oczekiwano %dx%d @ %.2fx"),
                            natPx.width, natPx.height, geometry.screenNativeScale, spec->pxW, spec->pxH, spec->nativeScale]);
        } else {
            pd_add_finding(findings, @"screen.math", PDAuditSeverityPass, areaScreen,
                           PDL(@"UIScreen metrics (bounds, nativeBounds, scale, nativeScale) are consistent", @"Parametry UIScreen (bounds, nativeBounds, scale, nativeScale) są spójne"),
                           PDL(@"Logical points, physical pixels, and native scale match a real iOS display.", @"Relacja punktów logicznych do pikseli oraz skali natywnej odpowiada rzeczywistemu wyświetlaczowi iOS."),
                           [NSString stringWithFormat:@"%.0f×%.0f pt · %.0f×%.0f px · scale %.2fx / native %.2fx · %ld Hz",
                            scrPt.width, scrPt.height, natPx.width, natPx.height,
                            geometry.screenScale, geometry.screenNativeScale, (long)geometry.maxFPS]);
        }

        // Odświeżanie 60Hz vs 120Hz względem modelu
        if (spec != NULL) {
            if (spec->maxHz == 60 && geometry.maxFPS > 60) {
                pd_add_finding(findings, @"screen.hz", PDAuditSeverityError, areaScreen,
                               [NSString stringWithFormat:PDL(@"%ld Hz refresh rate impossible on %s (60 Hz panel)", @"Odświeżanie %ld Hz niemożliwe na %s (panel 60 Hz)"), (long)geometry.maxFPS, spec->marketingName],
                               PDL(@"A non-ProMotion model cannot report maximumFramesPerSecond > 60 Hz.", @"Model bez wyświetlacza ProMotion nie może raportować maximumFramesPerSecond > 60 Hz."),
                               [NSString stringWithFormat:@"UIScreen.maximumFramesPerSecond = %ld Hz", (long)geometry.maxFPS]);
            } else if (spec->maxHz == 120 && geometry.maxFPS == 60) {
                pd_add_finding(findings, @"screen.hz", PDAuditSeverityWarning, areaScreen,
                               [NSString stringWithFormat:PDL(@"ProMotion panel (%s) reports 60 Hz", @"Panel ProMotion (%s) raportuje 60 Hz"), spec->marketingName],
                               PDL(@"Possible in Low Power Mode or with Limit Frame Rate enabled in Accessibility, but worth verifying.", @"Dopuszczalne w Trybie Niskiego Zużycia Energii lub przy włączonym limicie klatek w Dostępności, ale warto zweryfikować zamierzenie."),
                               PDL(@"maximumFramesPerSecond = 60 Hz on a 120 Hz model", @"maximumFramesPerSecond = 60 Hz na modelu 120 Hz"));
            }
        }

        // Porównanie UIScreen.bounds z UIWindow, UIWindowScene i UIView
        if (geometry.hasAppWindow) {
            BOOL winEq = (fabs(geometry.windowBounds.size.width - scrPt.width) < 0.6 &&
                          fabs(geometry.windowBounds.size.height - scrPt.height) < 0.6);
            BOOL sceneEq = (!geometry.hasWindowScene ||
                            (fabs(geometry.sceneCoordinateBounds.size.width - scrPt.width) < 0.6 &&
                             fabs(geometry.sceneCoordinateBounds.size.height - scrPt.height) < 0.6));
            BOOL viewEq = (fabs(geometry.contentVCViewBounds.size.width - scrPt.width) < 0.6 &&
                           fabs(geometry.contentVCViewBounds.size.height - scrPt.height) < 0.6);

            if (!viewEq) {
                pd_add_finding(findings, @"screen.window_views", PDAuditSeverityWarning, areaScreen,
                               PDL(@"UIWindow / UIView dimensions differ from UIScreen.bounds", @"Wymiary UIWindow / UIView różnią się od UIScreen.bounds"),
                               PDL(@"An app reading its root view frame/bounds or UIWindowScene will see the host physical screen size instead of the profile size.", @"Aplikacja odczytująca frame/bounds swojego głównego widoku lub UIWindowScene zobaczy fizyczny rozmiar ekranu hosta zamiast wymiarów profilu."),
                               [NSString stringWithFormat:@"UIScreen=%.0f×%.0f · Scene=%.0f×%.0f · UIWindow=%.0f×%.0f · UIView=%.0f×%.0f pt",
                                scrPt.width, scrPt.height,
                                geometry.sceneCoordinateBounds.size.width, geometry.sceneCoordinateBounds.size.height,
                                geometry.windowBounds.size.width, geometry.windowBounds.size.height,
                                geometry.contentVCViewBounds.size.width, geometry.contentVCViewBounds.size.height]);
            } else if (!sceneEq || !winEq) {
                pd_add_finding(findings, @"screen.window_views", PDAuditSeverityWarning, areaScreen,
                               PDL(@"App view centered inside a larger UIWindowScene", @"Widok aplikacji wycentrowany wewnątrz większej sceny UIWindowScene"),
                               PDL(@"UIView matches the profile size, while UIWindowScene.coordinateSpace retains the host physical screen size.", @"Widok UIView ma poprawny rozmiar profilu, jednak UIWindowScene.coordinateSpace zachowuje fizyczny wymiar ekranu hosta."),
                               [NSString stringWithFormat:@"UIView=%.0f×%.0f pt · UIWindowScene=%.0f×%.0f pt",
                                geometry.contentVCViewBounds.size.width, geometry.contentVCViewBounds.size.height,
                                geometry.sceneCoordinateBounds.size.width, geometry.sceneCoordinateBounds.size.height]);
            } else {
                pd_add_finding(findings, @"screen.window_views", PDAuditSeverityPass, areaScreen,
                               PDL(@"Dimensions aligned across UIScreen, UIWindowScene, UIWindow, and UIView", @"Zgodność wymiarów UIScreen, UIWindowScene, UIWindow oraz UIView"),
                               PDL(@"All layers of the UIKit view hierarchy report identical point dimensions.", @"Wszystkie warstwy hierarchii widoków UIKit mają identyczne wymiary punktowe."),
                               [NSString stringWithFormat:PDL(@"%.0f × %.0f pt across all layers", @"%.0f × %.0f pt we wszystkich warstwach"), scrPt.width, scrPt.height]);
            }

            // Spójność safeAreaInsets z konstrukcją obudowy (Home Button vs Face ID)
            if (spec != NULL) {
                UIEdgeInsets sa = geometry.windowSafeAreaInsets;
                if (spec->biometry == 1 && (sa.bottom > 1.0 || sa.top > 25.0)) {
                    pd_add_finding(findings, @"screen.safe_area", PDAuditSeverityWarning, areaScreen,
                                   [NSString stringWithFormat:PDL(@"safeAreaInsets reveal a Face ID display on %s profile", @"Marginesy safeAreaInsets zdradzają ekran Face ID na profilu %s"), spec->marketingName],
                                   PDL(@"Home-button models (SE) have safeAreaInsets top=20, bottom=0, whereas the window exposes insets from a physical Face ID device.", @"Modele z przyciskiem Home (SE) mają safeAreaInsets top=20, bottom=0, natomiast okno posiada wcięcia z fizycznego urządzenia Face ID."),
                                   [NSString stringWithFormat:@"safeAreaInsets: top=%.0f, bottom=%.0f pt", sa.top, sa.bottom]);
                } else if (spec->biometry == 2 && sa.bottom < 1.0 && sa.top <= 24.0) {
                    pd_add_finding(findings, @"screen.safe_area", PDAuditSeverityWarning, areaScreen,
                                   PDL(@"Missing bottom safeAreaInsets on a Face ID model", @"Brak dolnego marginesu safeAreaInsets na modelu z Face ID"),
                                   PDL(@"Face ID devices in portrait orientation have a bottom Home indicator (~34 pt) and top inset >= 44 pt.", @"Urządzenia z Face ID w orientacji pionowej posiadają dolny wskaźnik Home (~34 pt) oraz górny margines >= 44 pt."),
                                   [NSString stringWithFormat:@"safeAreaInsets: top=%.0f, bottom=%.0f pt", sa.top, sa.bottom]);
                }
            }
        }

        if (geometry.hasWebKitMetrics) {
            BOOL wkScreenOK = ((fabs(geometry.webScreenSize.width - scrPt.width) < 1.5 &&
                                fabs(geometry.webScreenSize.height - scrPt.height) < 1.5) ||
                               (fabs(geometry.webScreenSize.width - scrPt.height) < 1.5 &&
                                fabs(geometry.webScreenSize.height - scrPt.width) < 1.5)) &&
                              fabs(geometry.webDevicePixelRatio - geometry.screenScale) < 0.05;
            if (!wkScreenOK) {
                pd_add_finding(findings, @"screen.webkit", PDAuditSeverityError, areaScreen,
                               PDL(@"Resolution mismatch between UIScreen and WKWebView JS", @"Rozbieżność rozdzielczości między UIScreen a WKWebView JS"),
                               PDL(@"screen.width×height or window.devicePixelRatio in WebKit does not match native UIScreen.", @"Obiekt screen.width×height lub window.devicePixelRatio w WebKit nie pokrywa się z natywnym UIScreen."),
                               [NSString stringWithFormat:@"UIScreen=%.0f×%.0f @ %.2fx vs WebKit JS=%.0f×%.0f @ %.2fx",
                                scrPt.width, scrPt.height, geometry.screenScale,
                                geometry.webScreenSize.width, geometry.webScreenSize.height, geometry.webDevicePixelRatio]);
            }
        }
    }

    // ------------------------------------------------------------------------
    // 11. SPÓJNOŚĆ JĘZYKÓW, LOCALE, REGIONU, STREFY CZASOWEJ I KLAWIATUR
    // ------------------------------------------------------------------------
    NSString *l1 = m[@"lang.nslocale.preferredLanguages"] ?: @"";
    NSString *l2 = m[@"lang.cflocale.preferredLanguages"] ?: @"";
    NSString *l3 = m[@"lang.userdefaults.appleLanguages"] ?: @"";
    if (!pd_all_strings_equal(@[l1, l2, l3])) {
        pd_add_finding(findings, @"loc.languages", PDAuditSeverityError, areaLoc,
                       PDL(@"Preferred languages list mismatch", @"Rozbieżność listy preferowanych języków"),
                       PDL(@"NSLocale.preferredLanguages, CFLocaleCopyPreferredLanguages, and NSUserDefaults[AppleLanguages] return different lists.", @"NSLocale.preferredLanguages, CFLocaleCopyPreferredLanguages oraz NSUserDefaults[AppleLanguages] zwracają różne listy."),
                       [NSString stringWithFormat:@"NSLocale='%@' | CFLocale='%@' | Defaults='%@'", l1, l2, l3]);
    } else {
        pd_add_finding(findings, @"loc.languages", PDAuditSeverityPass, areaLoc,
                       PDL(@"Preferred languages consistent across NSLocale, CFLocale, and UserDefaults", @"Preferowane języki spójne w NSLocale, CFLocale i UserDefaults"),
                       PDL(@"All three APIs return the exact same language order.", @"Wszystkie trzy API zwracają identyczną kolejność języków."),
                       l1);
    }

    NSString *locNS = m[@"locale.nslocale.localeIdentifier"] ?: @"";
    NSString *locCF = m[@"locale.cflocale.identifier"] ?: @"";
    if ([locNS containsString:@"@calendar="] || [locNS containsString:@"hc="] || ![locNS isEqualToString:locCF]) {
        pd_add_finding(findings, @"loc.identifier",
                       [locNS isEqualToString:locCF] ? PDAuditSeverityWarning : PDAuditSeverityError,
                       areaLoc,
                       PDL(@"Inconsistency or raw ICU modifiers in localeIdentifier", @"Niespójność lub surowe modyfikatory ICU w localeIdentifier"),
                       PDL(@"NSLocale.localeIdentifier differs from CFLocaleGetIdentifier or exposes raw '@calendar=...;hc=...' keywords.", @"NSLocale.localeIdentifier różni się od CFLocaleGetIdentifier albo ujawnia wewnętrzne parametry '@calendar=...;hc=...'.") ,
                       [NSString stringWithFormat:@"NSLocale='%@' · CFLocale='%@'", locNS, locCF]);
    }

    NSString *regCF = m[@"region.cflocale.countryCode"] ?: @"";
    NSString *regNS = m[@"region.nslocale.countryCode"] ?: @"";
    NSString *expectedRegPair = [NSString stringWithFormat:@"%@ | key=%@", regCF, regCF];
    if (regCF.length > 0 && ![regNS isEqualToString:expectedRegPair]) {
        pd_add_finding(findings, @"loc.region", PDAuditSeverityError, areaLoc,
                       PDL(@"Region code mismatch between NSLocale and CFLocale", @"Rozbieżność kodu regionu pomiędzy NSLocale a CFLocale"),
                       PDL(@"countryCode, NSLocaleCountryCode, and CFLocaleGetValue return different countries.", @"Metoda countryCode, NSLocaleCountryCode oraz CFLocaleGetValue zwracają różne państwa."),
                       [NSString stringWithFormat:@"NSLocale='%@' · CFLocale='%@'", regNS, regCF]);
    }

    // Strefa czasowa (NSTimeZone vs CFTimeZone vs POSIX localtime_r vs WebKit Intl)
    NSString *tzPair = m[@"tz.nstimezone.local_system"] ?: @"";
    NSString *tzCF = m[@"tz.cftimezone.system"] ?: @"";
    NSString *expectedTzPair = [NSString stringWithFormat:@"local=%@ | system=%@", tzCF, tzCF];
    NSString *wkLangTz = m[@"webkit.js.languages_tz"] ?: @"";
    BOOL wkTzOK = (wkLangTz.length == 0 || [wkLangTz containsString:[NSString stringWithFormat:@"tz=%@", tzCF]]);

    NSTimeZone *tzObj = [NSTimeZone timeZoneWithName:tzCF];
    BOOL hasPosixOff = NO;
    long posixOff = pd_parse_after_prefix(m[@"tz.posix.localtime"], @"gmtoff=", &hasPosixOff);
    BOOL posixOffOK = (!tzObj || !hasPosixOff || labs(posixOff - (long)[tzObj secondsFromGMT]) <= 1);

    if (![tzPair isEqualToString:expectedTzPair] || !posixOffOK || !wkTzOK) {
        pd_add_finding(findings, @"loc.timezone", PDAuditSeverityError, areaLoc,
                       PDL(@"Time zone mismatch across Foundation, POSIX C, or WebKit", @"Rozbieżność strefy czasowej pomiędzy Foundation, POSIX C lub WebKit"),
                       PDL(@"NSTimeZone, CFTimeZone, localtime_r() UTC offset, or WebKit Intl.DateTimeFormat do not match.", @"NSTimeZone, CFTimeZone, przesunięcie UTC w localtime_r() lub Intl.DateTimeFormat w WebKit nie są ze sobą zgodne."),
                       [NSString stringWithFormat:@"%@ | CF=%@ | POSIX gmtoff=%ld s | WebKit=(%@)",
                        tzPair, tzCF, posixOff, wkLangTz]);
    } else {
        pd_add_finding(findings, @"loc.timezone", PDAuditSeverityPass, areaLoc,
                       PDL(@"Time zone consistent across NSTimeZone, CFTimeZone, POSIX C, and WebKit Intl", @"Strefa czasowa spójna w NSTimeZone, CFTimeZone, POSIX C i WebKit Intl"),
                       PDL(@"IANA name and UTC offset match across all four layers.", @"Nazwa IANA oraz przesunięcie względem UTC zgadzają się we wszystkich czterech warstwach."),
                       [NSString stringWithFormat:@"%@ (gmtoff %+ld s)", tzCF, posixOff]);
    }

    // Kalendarz i Klawiatury
    NSString *cal1 = m[@"cal.nscalendar.current"] ?: @"";
    NSString *cal2 = m[@"cal.cfcalendar.current"] ?: @"";
    if (![cal1 isEqualToString:cal2]) {
        pd_add_finding(findings, @"loc.calendar", PDAuditSeverityError, areaLoc,
                       PDL(@"Calendar identifier mismatch (NSCalendar vs CFCalendar)", @"Rozbieżność identyfikatora kalendarza (NSCalendar vs CFCalendar)"),
                       PDL(@"NSCalendar.currentCalendar and CFCalendarCopyCurrent return different calendars.", @"NSCalendar.currentCalendar oraz CFCalendarCopyCurrent zwracają różne kalendarze."),
                       [NSString stringWithFormat:@"NSCalendar=%@ · CFCalendar=%@", cal1, cal2]);
    }

    NSString *kbUD = m[@"kb.userdefaults.appleKeyboards"] ?: @"";
    NSString *kbCF = m[@"kb.cfprefs.appleKeyboards"] ?: @"";
    if (![kbUD isEqualToString:kbCF]) {
        pd_add_finding(findings, @"loc.keyboards", PDAuditSeverityError, areaLoc,
                       PDL(@"Keyboard list mismatch between NSUserDefaults and CFPreferences", @"Rozbieżność listy klawiatur między NSUserDefaults a CFPreferences"),
                       PDL(@"AppleKeyboards returns different values in NSUserDefaults vs CFPreferencesCopyAppValue.", @"Klucz AppleKeyboards zwraca inne dane w NSUserDefaults niż w CFPreferencesCopyAppValue."),
                       [NSString stringWithFormat:@"NSUserDefaults='%@' vs CFPrefs='%@'", kbUD, kbCF]);
    }

    // ------------------------------------------------------------------------
    // 12. DARK MODE (UITraitCollection vs WebKit prefers-color-scheme)
    // ------------------------------------------------------------------------
    NSString *uiStyle = m[@"ui.trait.userInterfaceStyle"] ?: @"";
    NSString *wkScreenLine = m[@"webkit.js.screen_cores_dark"] ?: @"";
    if (wkScreenLine.length > 0 && ([uiStyle containsString:@"Dark"] || [uiStyle containsString:@"Light"])) {
        BOOL nativeDark = [uiStyle containsString:@"Dark"];
        BOOL wkDark = [wkScreenLine containsString:@"dark=1"] || [wkScreenLine containsString:@"dark=true"];
        if (nativeDark != wkDark) {
            pd_add_finding(findings, @"ui.darkmode", PDAuditSeverityWarning, areaScreen,
                           PDL(@"Dark Mode mismatch between UIKit and WebKit CSS/JS", @"Niezgodność Dark Mode między UIKit a WebKit CSS/JS"),
                           PDL(@"UITraitCollection.userInterfaceStyle reports a different theme than matchMedia('(prefers-color-scheme: dark)') in WKWebView.", @"UITraitCollection.userInterfaceStyle wskazuje inny motyw niż matchMedia('(prefers-color-scheme: dark)') w WKWebView."),
                           [NSString stringWithFormat:@"UIKit=%@ · WebKit dark=%d", uiStyle, wkDark]);
        }
    }

    // ------------------------------------------------------------------------
    // 13. SPÓJNOŚĆ IDFA / ATT ORAZ CORETELEPHONY
    // ------------------------------------------------------------------------
    NSString *idfaRaw = m[@"id.adsupport.idfa_att"] ?: @"";
    BOOL hasATT = NO, hasTrack = NO;
    long attVal = pd_parse_after_prefix(idfaRaw, @"ATT=", &hasATT);
    long trackEn = pd_parse_after_prefix(idfaRaw, @"trackingEnabled=", &hasTrack);
    BOOL idfaIsZero = [idfaRaw hasPrefix:@"00000000-0000-0000-0000-000000000000"];

    if (hasATT && ((attVal != 3 && (!idfaIsZero || (hasTrack && trackEn != 0))) ||
                   (attVal == 3 && hasTrack && trackEn == 0 && !idfaIsZero))) {
        pd_add_finding(findings, @"id.idfa_att", PDAuditSeverityError, areaIdNet,
                       PDL(@"Contradiction between ATT status and IDFA value", @"Sprzeczność pomiędzy statusem ATT a wartością IDFA"),
                       PDL(@"When AppTrackingTransparency is not Authorized (3), iOS always returns a zeroed IDFA and trackingEnabled=0.", @"Gdy status AppTrackingTransparency nie jest Authorized (3), system iOS zawsze zwraca wyzerowany IDFA oraz trackingEnabled=0."),
                       idfaRaw);
    } else {
        pd_add_finding(findings, @"id.idfa_att", PDAuditSeverityPass, areaIdNet,
                       PDL(@"IDFA and ATT authorization status comply with iOS rules", @"Para IDFA oraz status autoryzacji ATT zgodna z regułami iOS"),
                       PDL(@"The advertising identifier matches the tracking authorization state.", @"Wartość identyfikatora reklamowego odpowiada stanowi uprawnienia śledzenia."),
                       idfaRaw);
    }

    // ------------------------------------------------------------------------
    // 14. ŚLADY ŚRODOWISKA LIVECONTAINER, DYLD I INTERFEJSÓW VPN (STEALTH)
    // ------------------------------------------------------------------------
    NSString *lcEnv = m[@"stealth.env.lc_home_path"] ?: @"";
    BOOL lcVisible = ([lcEnv containsString:@"WIDOCZNE"] || [lcEnv containsString:@"VISIBLE"]);
    BOOL lcHidden  = ([lcEnv containsString:@"UKRYTE"] || [lcEnv containsString:@"HIDDEN"]);
    if (lcVisible) {
        BOOL partialLeak = (lcHidden && lcVisible);
        pd_add_finding(findings, @"stealth.lc_env",
                       partialLeak ? PDAuditSeverityError : PDAuditSeverityWarning,
                       areaStealth,
                       partialLeak
                           ? PDL(@"Partial LC_HOME_PATH leak between getenv() and NSProcessInfo!", @"Częściowy wyciek LC_HOME_PATH pomiędzy getenv() a NSProcessInfo!")
                           : PDL(@"LC_HOME_PATH environment variable is visible to the app", @"Zmienna środowiskowa LC_HOME_PATH jest widoczna dla aplikacji"),
                       partialLeak
                           ? PDL(@"One API hides the LiveContainer variable while the other exposes it — an immediate tampering signal.", @"Jedno API ukrywa zmienną LiveContainer, a drugie ją ujawnia — natychmiastowy sygnał manipulacji środowiskiem.")
                           : PDL(@"The app can detect running inside LiveContainer (enable Stealth Mode in PT to hide LC_* variables).", @"Aplikacja może wykryć uruchomienie wewnątrz LiveContainer (włącz Stealth Mode w PT, aby ukryć zmienne LC_*)."),
                       lcEnv);
    } else {
        pd_add_finding(findings, @"stealth.lc_env", PDAuditSeverityPass, areaStealth,
                       PDL(@"LiveContainer environment variables hidden in C and Foundation", @"Zmienne środowiskowe LiveContainer ukryte w C i Foundation"),
                       PDL(@"Neither getenv(\"LC_HOME_PATH\") nor NSProcessInfo.environment exposes the container.", @"Zarówno getenv(\"LC_HOME_PATH\"), jak i NSProcessInfo.environment nie ujawniają obecności kontenera."),
                       lcEnv);
    }

    NSString *dyldRaw = m[@"stealth.dyld.injected_images"] ?: @"";
    if ([dyldRaw hasPrefix:@"Wykryto:"] || [dyldRaw hasPrefix:@"Detected:"]) {
        pd_add_finding(findings, @"stealth.dyld", PDAuditSeverityWarning, areaStealth,
                       PDL(@"Injected .dylib libraries visible in dyld image list", @"Wstrzyknięte biblioteki .dylib widoczne na liście obrazów dyld"),
                       PDL(@"Iterating _dyld_get_image_name() exposes external libraries (enable Stealth Mode in PT if the target app scans dyld).", @"Iteracja _dyld_get_image_name() ujawnia obecność zewnętrznych bibliotek (włącz Stealth Mode w PT, jeśli testowana aplikacja skanuje dyld)."),
                       dyldRaw);
    } else {
        pd_add_finding(findings, @"stealth.dyld", PDAuditSeverityPass, areaStealth,
                       PDL(@"No external libraries visible in _dyld_get_image_name", @"Brak widocznych bibliotek zewnętrznych w _dyld_get_image_name"),
                       PDL(@"Standard Mach-O image scanning does not detect TweakLoader or PT.", @"Standardowe skanowanie załadowanych obrazów Mach-O nie wykrywa TweakLoadera ani PT."),
                       dyldRaw);
    }

    NSString *netIfs = m[@"net.c.getifaddrs"] ?: @"";
    if ([netIfs containsString:@"utun"] || [netIfs containsString:@"ipsec"] ||
        [netIfs containsString:@"ppp"]  || [netIfs containsString:@",wg"]) {
        pd_add_finding(findings, @"stealth.vpn_ifs", PDAuditSeverityWarning, areaIdNet,
                       PDL(@"VPN tunnel interfaces (utun / ipsec / ppp) visible in getifaddrs()", @"Widoczne interfejsy tunelowe VPN (utun / ipsec / ppp) w getifaddrs()"),
                       PDL(@"Anti-fraud SDKs often inspect utun*/ipsec* interfaces to detect active VPNs or developer tools (e.g. StikDebug).", @"SDK anty-fraudowe często sprawdzają obecność interfejsów utun*/ipsec* do detekcji aktywnego VPN lub narzędzi deweloperskich (np. StikDebug)."),
                       netIfs);
    }

    // ------------------------------------------------------------------------
    // PODSUMOWANIE I SORTOWANIE WYNIKÓW AUDYTU (BŁĘDY -> OSTRZEŻENIA -> OK)
    // ------------------------------------------------------------------------
    [findings sortUsingComparator:^NSComparisonResult(PDAuditFinding *a, PDAuditFinding *b) {
        if (a.severity != b.severity) {
            return (a.severity > b.severity) ? NSOrderedAscending : NSOrderedDescending;
        }
        return [a.checkId compare:b.checkId];
    }];

    NSUInteger passCnt = 0, warnCnt = 0, errCnt = 0;
    for (PDAuditFinding *f in findings) {
        if (f.severity == PDAuditSeverityError) errCnt++;
        else if (f.severity == PDAuditSeverityWarning) warnCnt++;
        else passCnt++;
    }

    PDAuditReport *rep = [[PDAuditReport alloc] init];
    rep.passCount = passCnt;
    rep.warningCount = warnCnt;
    rep.errorCount = errCnt;
    rep.findings = [findings copy];

    if (spec != NULL) {
        rep.detectedDeviceSummary = [NSString stringWithFormat:@"%s (%@ · %@)", spec->marketingName, mach1, board1];
    } else {
        rep.detectedDeviceSummary = [NSString stringWithFormat:@"%@ (Board %@ · %@)",
                                     mach1.length ? mach1 : PDL(@"Unknown model", @"Nieznany model"),
                                     board1.length ? board1 : @"?",
                                     gpuName];
    }
    rep.detectedSystemSummary = [NSString stringWithFormat:@"iOS %@ (%@) · Darwin %@",
                                 iosUI.length ? iosUI : @"?",
                                 bldSC.length ? bldSC : @"?",
                                 darwinSC.length ? darwinSC : @"?"];

    if (errCnt > 0) {
        rep.overallVerdictTitle = [NSString stringWithFormat:PDL(@"Detected %lu %@", @"Wykryto %lu %@"),
                                   (unsigned long)errCnt,
                                   (errCnt == 1 ? PDL(@"API mismatch", @"rozbieżność API") : PDL(@"API mismatches", @"rozbieżności API"))];
    } else if (warnCnt > 0) {
        rep.overallVerdictTitle = [NSString stringWithFormat:PDL(@"Consistent with %lu %@", @"Spójny z %lu %@"),
                                   (unsigned long)warnCnt,
                                   (warnCnt == 1 ? PDL(@"environmental warning", @"uwagą środowiskową") : PDL(@"environmental warnings", @"uwagami środowiskowymi"))];
    } else {
        rep.overallVerdictTitle = PDL(@"All API layers 100% consistent", @"Wszystkie warstwy API w 100% spójne");
    }

    return rep;
}

@end

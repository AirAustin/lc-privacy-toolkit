#import "PDDashboardViewController.h"
#import "PDLocalization.h"
#import "PDAppearance.h"
#import "PDCollector.h"
#import "PDConsistencyAuditor.h"
#import "PDContainerComparator.h"
#import "PDScreenDiagnostics.h"
#import "PDSnapshotModel.h"

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

typedef NS_ENUM(NSInteger, PDDashboardTab) {
    PDDashboardTabAudit = 0,
    PDDashboardTabLiveReads = 1,
    PDDashboardTabComparison = 2,
    PDDashboardTabContainers = 3
};

typedef NS_ENUM(NSInteger, PDDiffFilter) {
    PDDiffFilterAll = 0,
    PDDiffFilterChangedOnly = 1,
    PDDiffFilterUnchangedOnly = 2
};

typedef NS_ENUM(NSInteger, PDImportTarget) {
    PDImportTargetBaseline = 0,
    PDImportTargetContainerA = 1
};

static NSString *pd_clean_category_title(NSString *rawCat) {
    NSRange dotRange = [rawCat rangeOfString:@". "];
    if (dotRange.location != NSNotFound && dotRange.location <= 3) {
        return [rawCat substringFromIndex:NSMaxRange(dotRange)];
    }
    return rawCat;
}

static NSString *pd_symbol_for_probe(PDProbeEntry *entry) {
    NSString *pid = entry.probeId;
    if ([pid hasPrefix:@"model."] || [pid hasPrefix:@"cpu."] || [pid hasPrefix:@"ram."]) return @"cpu";
    if ([pid hasPrefix:@"ios."] || [pid hasPrefix:@"build."] || [pid hasPrefix:@"devname."]) return @"iphone.gen3";
    if ([pid hasPrefix:@"disk."] || [pid hasPrefix:@"fs_time."]) return @"internaldrive";
    if ([pid hasPrefix:@"uptime."] || [pid hasPrefix:@"battery."] || [pid hasPrefix:@"thermal."]) return @"bolt.circle";
    if ([pid hasPrefix:@"screen."] || [pid hasPrefix:@"ui."]) return @"rectangle.inset.filled";
    if ([pid hasPrefix:@"lang."] || [pid hasPrefix:@"locale."] || [pid hasPrefix:@"region."] ||
        [pid hasPrefix:@"tz."] || [pid hasPrefix:@"cal."] || [pid hasPrefix:@"kb."]) return @"globe.europe.africa.fill";
    if ([pid hasPrefix:@"id."] || [pid hasPrefix:@"tel."] || [pid hasPrefix:@"ct."] || [pid hasPrefix:@"net."]) return @"antenna.radiowaves.left.and.right";
    if ([pid hasPrefix:@"sensors."]) return @"sensor.tag.radiowaves.forward.fill";
    if ([pid hasPrefix:@"a11y."] || [pid hasPrefix:@"acc."]) return @"figure.arms.open";
    if ([pid hasPrefix:@"stealth."]) return @"eye.slash.fill";
    if ([pid hasPrefix:@"webkit."]) return @"safari.fill";
    if ([pid hasPrefix:@"marker."]) return @"shippingbox.and.arrow.backward.fill";
    if ([pid hasPrefix:@"iso."]) return @"lock.shield.fill";
    return @"waveform.path.ecg";
}

@interface PDDashboardViewController ()
@property (nonatomic, strong) UISegmentedControl *tabSegment;
@property (nonatomic, strong) UISegmentedControl *diffFilterSegment;
@property (nonatomic, strong) UILabel *summaryBannerLabel;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UISearchController *searchController;
@property (nonatomic, strong) UIBarButtonItem *saveBaselineBarItem;
@property (nonatomic, strong) UIBarButtonItem *refreshBarItem;
@property (nonatomic, strong) UIBarButtonItem *shareBarItem;
@property (nonatomic, strong) UIBarButtonItem *languageBarItem;

@property (nonatomic, strong, nullable) PDSnapshot *currentSnapshot;
@property (nonatomic, strong, nullable) PDSnapshot *baselineSnapshot;
@property (nonatomic, strong, nullable) PDSnapshot *containerASnapshot;

@property (nonatomic, strong, nullable) PDAuditReport *auditReport;
@property (nonatomic, strong, nullable) PDContainerComparisonReport *containerReport;

@property (nonatomic, strong) NSArray<PDAuditFinding *> *filteredAuditIssues;
@property (nonatomic, strong) NSArray<PDAuditFinding *> *filteredAuditPasses;
@property (nonatomic, strong) NSArray<PDScreenLayerMetric *> *filteredScreenMetrics;

@property (nonatomic, strong) NSArray<NSString *> *liveCategoryNames;
@property (nonatomic, strong) NSDictionary<NSString *, NSArray<PDProbeEntry *> *> *liveGroupedEntries;
@property (nonatomic, strong) NSArray<PDDiffItem *> *filteredDiffItems;
@property (nonatomic, strong) NSArray<PDContainerChannelResult *> *filteredContainerResults;
@property (nonatomic, strong) NSArray<PDProbeEntry *> *filteredLocalMarkers;

@property (nonatomic, assign) NSUInteger totalChangedCount;
@property (nonatomic, assign) NSUInteger totalUnchangedCount;
@property (nonatomic, assign) BOOL isCollecting;
@property (nonatomic, assign) BOOL showPassedAuditChecks;
@property (nonatomic, assign) PDImportTarget activeImportTarget;
@property (nonatomic, copy, nullable) NSString *lastGeneratedToken;
@end

@implementation PDDashboardViewController

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"PrivacyDiag 3.0";
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = PDCanvas();
    if (self.navigationController) {
        PDStyleNavigation(self.navigationController);
    }

    self.refreshBarItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.clockwise"]
                                                           style:UIBarButtonItemStylePlain
                                                          target:self
                                                          action:@selector(refreshReadings)];
    self.shareBarItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"square.and.arrow.up"]
                                                         style:UIBarButtonItemStylePlain
                                                        target:self
                                                        action:@selector(presentExportMenu)];
    self.languageBarItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"globe"]
                                                            style:UIBarButtonItemStylePlain
                                                           target:self
                                                           action:@selector(presentLanguagePicker)];
    self.navigationItem.rightBarButtonItems = @[self.refreshBarItem, self.shareBarItem, self.languageBarItem];

    self.saveBaselineBarItem = [[UIBarButtonItem alloc] initWithTitle:PDL(@"Save Base", @"Zapisz Bazę")
                                                                style:UIBarButtonItemStylePlain
                                                               target:self
                                                               action:@selector(quickSaveBaseline)];
    self.navigationItem.leftBarButtonItem = self.saveBaselineBarItem;

    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.obscuresBackgroundDuringPresentation = NO;
    PDStyleSearchController(self.searchController);
    self.navigationItem.searchController = self.searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;

    self.filteredAuditIssues = @[];
    self.filteredAuditPasses = @[];
    self.filteredScreenMetrics = @[];
    self.liveCategoryNames = @[];
    self.liveGroupedEntries = @{};
    self.filteredDiffItems = @[];
    self.filteredContainerResults = @[];
    self.filteredLocalMarkers = @[];

    [self setupHeaderAndTable];
    [self applyLocalizedChrome];

    self.baselineSnapshot = [PDSnapshot loadSavedBaseline];
    self.containerASnapshot = [PDContainerComparator loadSavedContainerASnapshot];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.currentSnapshot) {
        [self refreshReadings];
    }
}

- (void)setupHeaderAndTable {
    UIView *headerContainer = [[UIView alloc] init];
    headerContainer.translatesAutoresizingMaskIntoConstraints = NO;
    headerContainer.backgroundColor = PDCanvas();
    [self.view addSubview:headerContainer];

    UIView *bottomBorder = [[UIView alloc] init];
    bottomBorder.translatesAutoresizingMaskIntoConstraints = NO;
    bottomBorder.backgroundColor = PDBorderColor();
    [headerContainer addSubview:bottomBorder];

    self.tabSegment = [[UISegmentedControl alloc] initWithItems:@[
        PDL(@"Audit", @"Audyt"),
        PDL(@"Readings", @"Odczyty"),
        PDL(@"Before / After", @"Przed / Po"),
        PDL(@"Containers A/B", @"Kontenery A/B")
    ]];
    self.tabSegment.selectedSegmentIndex = PDDashboardTabAudit;
    PDStyleSegmentedControl(self.tabSegment);
    [self.tabSegment addTarget:self action:@selector(tabChanged) forControlEvents:UIControlEventValueChanged];

    self.diffFilterSegment = [[UISegmentedControl alloc] initWithItems:@[
        PDL(@"All", @"Wszystkie"),
        PDL(@"Changed", @"Zmienione"),
        PDL(@"Unchanged", @"Bez zmian")
    ]];
    self.diffFilterSegment.selectedSegmentIndex = PDDiffFilterAll;
    self.diffFilterSegment.hidden = YES;
    PDStyleSegmentedControl(self.diffFilterSegment);
    [self.diffFilterSegment addTarget:self action:@selector(diffFilterChanged) forControlEvents:UIControlEventValueChanged];

    self.summaryBannerLabel = [[UILabel alloc] init];
    self.summaryBannerLabel.font = [UIFont monospacedSystemFontOfSize:11.5 weight:UIFontWeightMedium];
    self.summaryBannerLabel.textColor = PDMint();
    self.summaryBannerLabel.numberOfLines = 2;
    self.summaryBannerLabel.textAlignment = NSTextAlignmentCenter;
    self.summaryBannerLabel.text = PDL(@"Initializing C / CoreFoundation / UIKit / WebKit system probes...", @"Inicjalizacja sond systemowych C / CoreFoundation / UIKit / WebKit...");

    UIStackView *headerStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.tabSegment,
        self.diffFilterSegment,
        self.summaryBannerLabel
    ]];
    headerStack.axis = UILayoutConstraintAxisVertical;
    headerStack.spacing = 8.0;
    headerStack.translatesAutoresizingMaskIntoConstraints = NO;
    [headerContainer addSubview:headerStack];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    PDStyleTable(self.tableView);
    [self.view addSubview:self.tableView];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [headerContainer.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [headerContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [headerContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],

        [headerStack.topAnchor constraintEqualToAnchor:headerContainer.topAnchor constant:8.0],
        [headerStack.leadingAnchor constraintEqualToAnchor:headerContainer.leadingAnchor constant:14.0],
        [headerStack.trailingAnchor constraintEqualToAnchor:headerContainer.trailingAnchor constant:-14.0],
        [headerStack.bottomAnchor constraintEqualToAnchor:headerContainer.bottomAnchor constant:-9.0],

        [bottomBorder.leadingAnchor constraintEqualToAnchor:headerContainer.leadingAnchor],
        [bottomBorder.trailingAnchor constraintEqualToAnchor:headerContainer.trailingAnchor],
        [bottomBorder.bottomAnchor constraintEqualToAnchor:headerContainer.bottomAnchor],
        [bottomBorder.heightAnchor constraintEqualToConstant:1.0 / [UIScreen mainScreen].scale],

        [self.tableView.topAnchor constraintEqualToAnchor:headerContainer.bottomAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
}

- (void)applyLocalizedChrome {
    self.saveBaselineBarItem.title = PDL(@"Save Base", @"Zapisz Bazę");
    self.refreshBarItem.accessibilityLabel = PDL(@"Refresh readings", @"Odśwież odczyty");
    self.shareBarItem.accessibilityLabel = PDL(@"Export report", @"Eksportuj raport");
    self.languageBarItem.accessibilityLabel = PDL(@"Interface Language", @"Język interfejsu");
    self.searchController.searchBar.placeholder = PDL(@"Search API, parameters, values...", @"Szukaj API, parametrów, wartości...");

    [self.tabSegment setTitle:PDL(@"Audit", @"Audyt") forSegmentAtIndex:PDDashboardTabAudit];
    [self.tabSegment setTitle:PDL(@"Readings", @"Odczyty") forSegmentAtIndex:PDDashboardTabLiveReads];
    [self.tabSegment setTitle:PDL(@"Before / After", @"Przed / Po") forSegmentAtIndex:PDDashboardTabComparison];
    [self.tabSegment setTitle:PDL(@"Containers A/B", @"Kontenery A/B") forSegmentAtIndex:PDDashboardTabContainers];

    if (!self.currentSnapshot) {
        [self.diffFilterSegment setTitle:PDL(@"All", @"Wszystkie") forSegmentAtIndex:0];
        [self.diffFilterSegment setTitle:PDL(@"Changed", @"Zmienione") forSegmentAtIndex:1];
        [self.diffFilterSegment setTitle:PDL(@"Unchanged", @"Bez zmian") forSegmentAtIndex:2];
    }
}

- (void)presentLanguagePicker {
    PDUILanguage current = PDCurrentUILanguage();
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:PDL(@"Interface Language", @"Język interfejsu")
        message:PDL(@"Select the display language for PrivacyDiag in this container.",
                    @"Wybierz język wyświetlania aplikacji PrivacyDiag w tym kontenerze.")
        preferredStyle:UIAlertControllerStyleActionSheet];

    NSString *enLabel = (current == PDUILanguageEnglish)
        ? PDL(@"✓ English (Default)", @"✓ English (Domyślny)")
        : PDL(@"English (Default)", @"English (Domyślny)");
    NSString *plLabel = (current == PDUILanguagePolish)
        ? @"✓ Polski"
        : @"Polski";

    void (^applyLang)(PDUILanguage) = ^(PDUILanguage chosen) {
        if (PDCurrentUILanguage() == chosen) return;
        PDSetUILanguage(chosen);
        [self applyLocalizedChrome];
        [self rebuildDisplayModels];
        if (!self.isCollecting) {
            [self refreshReadings];
        }
    };

    [sheet addAction:[UIAlertAction actionWithTitle:enLabel style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        (void)a;
        applyLang(PDUILanguageEnglish);
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:plLabel style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        (void)a;
        applyLang(PDUILanguagePolish);
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:PDL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
    [self configurePopover:sheet.popoverPresentationController];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)configurePopover:(UIPopoverPresentationController *)popover {
    if (!popover) return;
    popover.sourceView = self.view;
    popover.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1.0, 1.0);
    popover.permittedArrowDirections = 0;
}

#pragma mark - Skanowanie i Odczyty

- (void)refreshReadings {
    [self readWithToken:nil clipboard:NO forContainerAExport:NO];
}

- (void)startContainerAMarkerFlow {
    if (self.isCollecting) return;
    UIAlertController *al = [UIAlertController alertControllerWithTitle:PDL(@"Step 1 · Container A (Write Markers)", @"Krok 1 · Kontener A (Zapis znaczników)")
        message:PDL(@"Writes a fresh PD-UUID token across 22 channels in the current container and prepares a Container A reference snapshot to compare against Container B.", @"Zapisze świeży identyfikator PD-UUID w 22 kanałach bieżącego kontenera i przygotuje snapshot referencyjny Kontenera A do porównania z Kontenerem B.")
        preferredStyle:UIAlertControllerStyleAlert];

    [al addAction:[UIAlertAction actionWithTitle:PDL(@"Write markers (without pasteboard)", @"Zapisz znaczniki (bez schowka)")
                                           style:UIAlertActionStyleDefault
                                         handler:^(UIAlertAction *action) {
        (void)action;
        NSString *tok = [@"PD-" stringByAppendingString:[NSUUID UUID].UUIDString];
        [self readWithToken:tok clipboard:NO forContainerAExport:YES];
    }]];

    [al addAction:[UIAlertAction actionWithTitle:PDL(@"Also write to UIPasteboard", @"Zapisz także w schowku UIPasteboard")
                                           style:UIAlertActionStyleDestructive
                                         handler:^(UIAlertAction *action) {
        (void)action;
        NSString *tok = [@"PD-" stringByAppendingString:[NSUUID UUID].UUIDString];
        [self readWithToken:tok clipboard:YES forContainerAExport:YES];
    }]];

    [al addAction:[UIAlertAction actionWithTitle:PDL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:al animated:YES completion:nil];
}

- (void)readWithToken:(nullable NSString *)token
            clipboard:(BOOL)clipboard
  forContainerAExport:(BOOL)exportA {
    if (self.isCollecting) return;
    self.isCollecting = YES;
    self.summaryBannerLabel.textColor = PDMint();
    self.summaryBannerLabel.text = token
        ? PDL(@"Writing PD-UUID markers and verifying stores & WebKit...", @"Zapisywanie znaczników PD-UUID oraz weryfikacja magazynów i WebKit...")
        : PDL(@"Reading live APIs (C / CoreFoundation / UIKit / WebKit)...", @"Odczytywanie rzeczywistych API (C / CoreFoundation / UIKit / WebKit)...");

    __weak typeof(self) weakSelf = self;
    [PDCollector collectSnapshotWithToken:token writeClipboard:clipboard completion:^(PDSnapshot *snapshot) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.isCollecting = NO;
        strongSelf.currentSnapshot = snapshot;
        strongSelf.baselineSnapshot = [PDSnapshot loadSavedBaseline] ?: strongSelf.baselineSnapshot;
        strongSelf.containerASnapshot = [PDContainerComparator loadSavedContainerASnapshot] ?: strongSelf.containerASnapshot;

        if (token) {
            strongSelf.lastGeneratedToken = token;
        }

        [strongSelf rebuildDisplayModels];

        if (token && exportA) {
            NSUInteger ok = 0, total = 0;
            for (PDProbeEntry *e in snapshot.entries) {
                if (![e.probeId hasPrefix:@"marker."]) continue;
                if (!clipboard && [e.probeId isEqualToString:@"marker.UIPasteboard"]) continue;
                total++;
                if ([e.rawValue isEqualToString:token]) ok++;
            }
            [strongSelf presentContainerAExportPromptWithSnapshot:snapshot token:token confirmed:ok total:total];
        }
    }];
}

- (void)presentContainerAExportPromptWithSnapshot:(PDSnapshot *)snapshot
                                            token:(NSString *)token
                                        confirmed:(NSUInteger)ok
                                            total:(NSUInteger)total {
    NSString *msg = [NSString stringWithFormat:
        PDL(@"Token: %@\nConfirmed write in %lu of %lu stores.\n\nExport the Container A file (.json) to Files, then close the app, switch to Container B in LiveContainer, and load that file in the \"Containers A/B\" tab.",
            @"Znacznik: %@\nPotwierdzono zapis w %lu z %lu magazynów.\n\nWyeksportuj plik Kontenera A (.json) do aplikacji Pliki, a następnie zamknij aplikację, przełącz na Kontener B w LiveContainer i wczytaj ten plik w zakładce „Kontenery A/B”."),
        token, (unsigned long)ok, (unsigned long)total];

    UIAlertController *al = [UIAlertController alertControllerWithTitle:PDL(@"Container A Ready for Comparison", @"Kontener A gotowy do porównania")
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];

    [al addAction:[UIAlertAction actionWithTitle:PDL(@"Save / Share Container A File (.json)", @"Zapisz / Udostępnij plik Kontenera A (.json)")
                                           style:UIAlertActionStyleDefault
                                         handler:^(UIAlertAction *action) {
        (void)action;
        [self shareSnapshotFile:snapshot fileName:@"PrivacyDiag_ContainerA.json"];
    }]];

    [al addAction:[UIAlertAction actionWithTitle:PDL(@"Copy Container A JSON to Pasteboard", @"Kopiuj JSON Kontenera A do schowka")
                                           style:UIAlertActionStyleDefault
                                         handler:^(UIAlertAction *action) {
        (void)action;
        NSString *js = [snapshot toJSONString];
        if (js) {
            [UIPasteboard generalPasteboard].string = js;
            [self showAlert:PDL(@"Copied Container A JSON", @"Skopiowano JSON Kontenera A")
                    message:PDL(@"Now switch to Container B and choose \"Load Container A JSON from Pasteboard\" (works if pasteboard is not isolated).", @"Przełącz teraz na Kontener B i wybierz „Wczytaj JSON Kontenera A ze schowka” (działa, jeśli schowek nie jest izolowany).")];
        }
    }]];

    [al addAction:[UIAlertAction actionWithTitle:PDL(@"Close", @"Zamknij") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:al animated:YES completion:nil];
}

#pragma mark - Przebudowa Modeli Widoku i Filtrowanie

- (void)tabChanged {
    self.diffFilterSegment.hidden = (self.tabSegment.selectedSegmentIndex != PDDashboardTabComparison);
    [self rebuildDisplayModels];
}

- (void)diffFilterChanged {
    [self rebuildDisplayModels];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    (void)searchController;
    [self rebuildDisplayModels];
}

- (BOOL)matchesQuery:(NSString *)q strings:(NSArray<NSString *> *)candidates {
    if (q.length == 0) return YES;
    for (NSString *s in candidates) {
        if ([s isKindOfClass:[NSString class]] && [s.lowercaseString containsString:q]) {
            return YES;
        }
    }
    return NO;
}

- (void)rebuildDisplayModels {
    if (!self.currentSnapshot) {
        [self.tableView reloadData];
        return;
    }

    NSString *q = (self.searchController.searchBar.text ?: @"").lowercaseString;

    // 1. Automatyczna ocena spójności i diagnostyka ekranu
    self.auditReport = [PDConsistencyAuditor evaluateSnapshot:self.currentSnapshot
                                               screenGeometry:self.currentSnapshot.screenGeometry];

    NSMutableArray<PDAuditFinding *> *issues = [NSMutableArray array];
    NSMutableArray<PDAuditFinding *> *passes = [NSMutableArray array];
    for (PDAuditFinding *f in self.auditReport.findings) {
        if (![self matchesQuery:q strings:@[f.area ?: @"", f.title ?: @"", f.explanation ?: @"", f.evidence ?: @""]]) {
            continue;
        }
        if (f.severity == PDAuditSeverityPass) {
            [passes addObject:f];
        } else {
            [issues addObject:f];
        }
    }
    self.filteredAuditIssues = [issues copy];
    self.filteredAuditPasses = [passes copy];

    NSMutableArray<PDScreenLayerMetric *> *scrMetrics = [NSMutableArray array];
    for (PDScreenLayerMetric *m in (self.currentSnapshot.screenGeometry.layerMetrics ?: @[])) {
        if ([self matchesQuery:q strings:@[m.layerName ?: @"", m.apiExpression ?: @"", m.measuredValue ?: @"", m.interpretation ?: @""]]) {
            [scrMetrics addObject:m];
        }
    }
    self.filteredScreenMetrics = [scrMetrics copy];

    // 2. Surowe odczyty API pogrupowane kategoriami
    NSMutableArray<NSString *> *catOrder = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableArray<PDProbeEntry *> *> *grouped = [NSMutableDictionary dictionary];
    NSMutableArray<PDProbeEntry *> *localMarkers = [NSMutableArray array];

    for (PDProbeEntry *e in self.currentSnapshot.entries) {
        BOOL match = [self matchesQuery:q strings:@[e.category ?: @"", e.parameterName ?: @"", e.apiCallName ?: @"", e.rawValue ?: @""]];
        if ([e.probeId hasPrefix:@"marker."] && match) {
            [localMarkers addObject:e];
        }
        if (!match) continue;
        if (!grouped[e.category]) {
            grouped[e.category] = [NSMutableArray array];
            [catOrder addObject:e.category];
        }
        [grouped[e.category] addObject:e];
    }
    self.liveCategoryNames = [catOrder copy];
    self.liveGroupedEntries = [grouped copy];
    self.filteredLocalMarkers = [localMarkers copy];

    // 3. Porównanie Przed / Po
    NSUInteger chg = 0, unchg = 0;
    NSArray<PDDiffItem *> *allDiffs = [PDSnapshotComparator compareBaseline:self.baselineSnapshot
                                                                withCurrent:self.currentSnapshot
                                                               changedCount:&chg
                                                             unchangedCount:&unchg];
    self.totalChangedCount = chg;
    self.totalUnchangedCount = unchg;

    [self.diffFilterSegment setTitle:[NSString stringWithFormat:PDL(@"All (%lu)", @"Wszystkie (%lu)"), (unsigned long)allDiffs.count] forSegmentAtIndex:0];
    [self.diffFilterSegment setTitle:[NSString stringWithFormat:PDL(@"Changed (%lu)", @"Zmienione (%lu)"), (unsigned long)chg] forSegmentAtIndex:1];
    [self.diffFilterSegment setTitle:[NSString stringWithFormat:PDL(@"Unchanged (%lu)", @"Bez zmian (%lu)"), (unsigned long)unchg] forSegmentAtIndex:2];

    PDDiffFilter filter = (PDDiffFilter)self.diffFilterSegment.selectedSegmentIndex;
    NSMutableArray<PDDiffItem *> *fDiffs = [NSMutableArray array];
    for (PDDiffItem *d in allDiffs) {
        if (![self matchesQuery:q strings:@[
            d.currentEntry.category ?: @"",
            d.currentEntry.parameterName ?: @"",
            d.currentEntry.apiCallName ?: @"",
            d.currentEntry.rawValue ?: @"",
            d.baselineValue ?: @""
        ]]) continue;
        if (filter == PDDiffFilterChangedOnly && !d.isChanged) continue;
        if (filter == PDDiffFilterUnchangedOnly && (!d.hasBaseline || d.isChanged)) continue;
        [fDiffs addObject:d];
    }
    self.filteredDiffItems = [fDiffs copy];

    // 4. Diagnostyka Kontenerów A vs B
    if (self.containerASnapshot) {
        self.containerReport = [PDContainerComparator compareContainerA:self.containerASnapshot
                                                         withContainerB:self.currentSnapshot];
        NSMutableArray<PDContainerChannelResult *> *cRes = [NSMutableArray array];
        for (PDContainerChannelResult *r in self.containerReport.results) {
            if ([self matchesQuery:q strings:@[r.channelName ?: @"", r.valueInA ?: @"", r.valueInB ?: @"", r.summaryNote ?: @""]]) {
                [cRes addObject:r];
            }
        }
        self.filteredContainerResults = [cRes copy];
    } else {
        self.containerReport = nil;
        self.filteredContainerResults = @[];
    }

    // Aktualizacja paska stanu pod przełącznikiem zakładek
    self.summaryBannerLabel.textColor = PDMuted();
    PDDashboardTab tab = (PDDashboardTab)self.tabSegment.selectedSegmentIndex;
    if (tab == PDDashboardTabAudit) {
        self.summaryBannerLabel.text = [NSString stringWithFormat:PDL(@"Probes: %lu API · Consistent: %lu · Warnings: %lu · Errors: %lu", @"Sondy: %lu API · Spójne: %lu · Uwagi: %lu · Błędy: %lu"),
                                        (unsigned long)self.currentSnapshot.entries.count,
                                        (unsigned long)self.auditReport.passCount,
                                        (unsigned long)self.auditReport.warningCount,
                                        (unsigned long)self.auditReport.errorCount];
    } else if (tab == PDDashboardTabComparison) {
        self.summaryBannerLabel.text = self.baselineSnapshot
            ? [NSString stringWithFormat:PDL(@"BEFORE Base: %@ · CHANGED: %lu · UNCHANGED: %lu", @"Baza PRZED: %@ · ZMIENIONO: %lu · BEZ ZMIAN: %lu"),
               self.baselineSnapshot.capturedAtISO, (unsigned long)chg, (unsigned long)unchg]
            : PDL(@"No BEFORE Baseline saved · Tap \"Save Base\" before enabling PT", @"Brak zapisanej Bazy PRZED · Dotknij „Zapisz Bazę” przed włączeniem PT");
    } else if (tab == PDDashboardTabContainers) {
        self.summaryBannerLabel.text = self.containerReport
            ? [NSString stringWithFormat:PDL(@"A (%@) vs B (%@) · Isolated: %lu · Leaks: %lu", @"A (%@) vs B (%@) · Odizolowano: %lu · Przecieki: %lu"),
               self.containerReport.containerAId, self.containerReport.containerBId,
               (unsigned long)self.containerReport.isolatedCount, (unsigned long)self.containerReport.leakedCount]
            : [NSString stringWithFormat:PDL(@"Current container: %@ · Load Container A file for A/B comparison", @"Bieżący kontener: %@ · Wczytaj plik Kontenera A do porównania A/B"),
               [[NSHomeDirectory() lastPathComponent] ?: @"?" substringToIndex:MIN((NSUInteger)12, [NSHomeDirectory() lastPathComponent].length)]];
    } else {
        self.summaryBannerLabel.text = [NSString stringWithFormat:PDL(@"Collected %lu live API calls across %lu categories", @"Zebrano %lu rzeczywistych wywołań API w %lu kategoriach"),
                                        (unsigned long)self.currentSnapshot.entries.count,
                                        (unsigned long)self.liveCategoryNames.count];
    }

    [self.tableView reloadData];
}

#pragma mark - Eksport, Import i Alerty

- (void)showAlert:(NSString *)title message:(NSString *)msg {
    UIAlertController *al = [UIAlertController alertControllerWithTitle:title
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [al addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:al animated:YES completion:nil];
}

- (void)showCopyableAlert:(NSString *)title message:(NSString *)msg copyText:(NSString *)copyText {
    UIAlertController *al = [UIAlertController alertControllerWithTitle:title
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    if (copyText.length > 0) {
        [al addAction:[UIAlertAction actionWithTitle:PDL(@"Copy to Pasteboard", @"Kopiuj do schowka")
                                               style:UIAlertActionStyleDefault
                                             handler:^(UIAlertAction *action) {
            (void)action;
            [UIPasteboard generalPasteboard].string = copyText;
        }]];
    }
    [al addAction:[UIAlertAction actionWithTitle:PDL(@"Close", @"Zamknij") style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:al animated:YES completion:nil];
}

- (void)quickSaveBaseline {
    if (!self.currentSnapshot) return;
    NSError *err = nil;
    if ([self.currentSnapshot saveAsBaseline:&err]) {
        self.baselineSnapshot = self.currentSnapshot;
        [self rebuildDisplayModels];
        [self showAlert:PDL(@"Saved BEFORE Baseline", @"Zapisano Bazę PRZED")
                message:PDL(@"Current API readings were saved in this container. Now enable PrivacyToolkit.dylib in LiveContainer, relaunch the app, and check the \"Audit\" and \"Before / After\" tabs.", @"Bieżące odczyty API zostały zapisane w kontenerze. Włącz teraz PrivacyToolkit.dylib w LiveContainer, uruchom aplikację ponownie i sprawdź zakładki „Audyt” oraz „Przed / Po”.")];
    } else {
        [self showAlert:PDL(@"Save Error", @"Błąd zapisu") message:err.localizedDescription ?: PDL(@"Failed to save baseline file.", @"Nie udało się zapisać pliku bazowego.")];
    }
}

- (void)shareTextContent:(NSString *)content fileName:(NSString *)fileName {
    if (content.length == 0) return;
    NSString *tmpFile = [NSTemporaryDirectory() stringByAppendingPathComponent:fileName];
    [content writeToFile:tmpFile atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSURL *fileURL = [NSURL fileURLWithPath:tmpFile];
    UIActivityViewController *act = [[UIActivityViewController alloc] initWithActivityItems:@[fileURL]
                                                                      applicationActivities:nil];
    [self configurePopover:act.popoverPresentationController];
    [self presentViewController:act animated:YES completion:nil];
}

- (void)shareSnapshotFile:(PDSnapshot *)snapshot fileName:(NSString *)fileName {
    NSString *json = [snapshot toJSONString];
    if (json) {
        [self shareTextContent:json fileName:fileName];
    }
}

- (void)presentExportMenu {
    if (!self.currentSnapshot) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:PDL(@"PrivacyDiag 3.0 Diagnostic Report", @"Raport diagnostyczny PrivacyDiag 3.0")
        message:PDL(@"Report 3.0 includes consistency summary, errors & warnings, screen geometry diagnostics, A/B isolation results, and raw API tables.", @"Raport 3.0 zawiera podsumowanie spójności, błędy i ostrzeżenia, diagnostykę geometrii ekranu, wynik izolacji A/B oraz surowe tabele API.")
        preferredStyle:UIAlertControllerStyleActionSheet];

    [sheet addAction:[UIAlertAction actionWithTitle:PDL(@"Share Readable Markdown Report (.md)", @"Udostępnij czytelny raport Markdown (.md)")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        (void)action;
        NSString *md = [PDSnapshotComparator generateRichMarkdownReportWithCurrent:self.currentSnapshot
                                                                          baseline:self.baselineSnapshot
                                                                             audit:self.auditReport
                                                                  containerCompare:self.containerReport];
        [self shareTextContent:md fileName:@"PrivacyDiag_Report_v3.md"];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:PDL(@"Share Full JSON 3.0 Report (.json)", @"Udostępnij pełny raport JSON 3.0 (.json)")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        (void)action;
        NSString *js = [self.currentSnapshot toFullReportJSONStringWithAudit:self.auditReport
                                                            containerCompare:self.containerReport];
        [self shareTextContent:js fileName:@"PrivacyDiag_Report_v3.json"];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:PDL(@"Copy Markdown 3.0 Report to Pasteboard", @"Kopiuj raport Markdown 3.0 do schowka")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        (void)action;
        NSString *md = [PDSnapshotComparator generateRichMarkdownReportWithCurrent:self.currentSnapshot
                                                                          baseline:self.baselineSnapshot
                                                                             audit:self.auditReport
                                                                  containerCompare:self.containerReport];
        [UIPasteboard generalPasteboard].string = md;
        [self showAlert:PDL(@"Copied Report 3.0", @"Skopiowano raport 3.0") message:PDL(@"The full Markdown report with audit and screen summary is now in the pasteboard.", @"Pełny raport Markdown z podsumowaniem audytu i ekranu znajduje się w schowku.")];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:PDL(@"Export Current Container Snapshot (.json)", @"Eksportuj migawkę bieżącego kontenera (.json)")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        (void)action;
        [self shareSnapshotFile:self.currentSnapshot fileName:@"PrivacyDiag_Snapshot.json"];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:PDL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
    [self configurePopover:sheet.popoverPresentationController];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)presentContainerALoadMenu {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:PDL(@"Load Container A Data", @"Wczytaj dane Kontenera A")
        message:PDL(@"Choose the source of the snapshot previously saved in Container A.", @"Wybierz źródło snapshotu zapisanego wcześniej w Kontenerze A.")
        preferredStyle:UIAlertControllerStyleActionSheet];

    [sheet addAction:[UIAlertAction actionWithTitle:PDL(@"Pick Container A JSON File from Files...", @"Wybierz plik JSON Kontenera A z Plików...")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        (void)action;
        [self openDocumentPickerForTarget:PDImportTargetContainerA];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:PDL(@"Load Container A JSON from Pasteboard", @"Wczytaj JSON Kontenera A ze schowka")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        (void)action;
        NSString *clip = [UIPasteboard generalPasteboard].string;
        NSData *data = [clip dataUsingEncoding:NSUTF8StringEncoding];
        NSError *err = nil;
        PDSnapshot *snap = data ? [PDSnapshot fromJSONData:data error:&err] : nil;
        if (snap) {
            [PDContainerComparator saveSnapshotAsContainerA:snap error:nil];
            self.containerASnapshot = snap;
            [self rebuildDisplayModels];
            [self showAlert:PDL(@"Loaded Container A from Pasteboard", @"Wczytano Kontener A ze schowka")
                    message:[NSString stringWithFormat:PDL(@"Imported snapshot from %@ (%lu probes).", @"Zaimportowano snapshot z %@ (%lu sond)."), snap.capturedAtISO, (unsigned long)snap.entries.count]];
        } else {
            [self showAlert:PDL(@"No Valid JSON in Pasteboard", @"Brak poprawnego JSON w schowku")
                    message:PDL(@"Pasteboard is empty, isolated by PT, or does not contain a PrivacyDiag JSON snapshot. Use export via Files instead.", @"Schowek jest pusty, odizolowany przez PT lub nie zawiera zrzutu JSON PrivacyDiag. Użyj eksportu przez aplikację Pliki.")];
        }
    }]];

    if (self.currentSnapshot) {
        [sheet addAction:[UIAlertAction actionWithTitle:PDL(@"Save Current Reading as Container A (Local)", @"Zapisz bieżący odczyt jako Kontener A (lokalnie)")
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *action) {
            (void)action;
            [PDContainerComparator saveSnapshotAsContainerA:self.currentSnapshot error:nil];
            self.containerASnapshot = self.currentSnapshot;
            [self rebuildDisplayModels];
        }]];
    }

    [sheet addAction:[UIAlertAction actionWithTitle:PDL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
    [self configurePopover:sheet.popoverPresentationController];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)openDocumentPickerForTarget:(PDImportTarget)target {
    self.activeImportTarget = target;
    UTType *jsonType = [UTType typeWithIdentifier:@"public.json"] ?: UTTypeData;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[jsonType, UTTypePlainText]];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    (void)controller;
    NSURL *u = urls.firstObject;
    if (!u) return;
    BOOL sec = [u startAccessingSecurityScopedResource];
    NSData *d = [NSData dataWithContentsOfURL:u];
    if (sec) [u stopAccessingSecurityScopedResource];

    NSError *err = nil;
    PDSnapshot *loaded = d ? [PDSnapshot fromJSONData:d error:&err] : nil;
    if (!loaded) {
        [self showAlert:PDL(@"File Read Error", @"Błąd odczytu pliku") message:err.localizedDescription ?: PDL(@"The selected file is not a valid PrivacyDiag JSON snapshot.", @"Wybrany plik nie jest poprawnym snapshotem JSON PrivacyDiag.")];
        return;
    }

    if (self.activeImportTarget == PDImportTargetContainerA) {
        [PDContainerComparator saveSnapshotAsContainerA:loaded error:nil];
        self.containerASnapshot = loaded;
        self.tabSegment.selectedSegmentIndex = PDDashboardTabContainers;
        [self tabChanged];
        [self showAlert:PDL(@"Loaded Container A", @"Wczytano Kontener A")
                message:[NSString stringWithFormat:PDL(@"Imported reference Container A from %@ (%lu entries). The A vs B isolation verdict is shown below.", @"Zaimportowano referencyjny Kontener A z %@ (%lu wpisów). Poniżej widoczny jest werdykt izolacji A vs B."),
                         loaded.capturedAtISO, (unsigned long)loaded.entries.count]];
    } else {
        [loaded saveAsBaseline:nil];
        self.baselineSnapshot = loaded;
        self.tabSegment.selectedSegmentIndex = PDDashboardTabComparison;
        [self tabChanged];
        [self showAlert:PDL(@"Loaded BEFORE Baseline", @"Wczytano Bazę PRZED")
                message:[NSString stringWithFormat:PDL(@"Imported baseline snapshot from %@ (%lu entries).", @"Zaimportowano snapshot bazowy z %@ (%lu wpisów)."),
                         loaded.capturedAtISO, (unsigned long)loaded.entries.count]];
    }
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    (void)tableView;
    if (!self.currentSnapshot) return 1;

    PDDashboardTab tab = (PDDashboardTab)self.tabSegment.selectedSegmentIndex;
    switch (tab) {
        case PDDashboardTabAudit:
            return 4; // 0: Hero, 1: Problemy, 2: Diagnostyka ekranu, 3: Zaliczone kontrole
        case PDDashboardTabLiveReads:
            return MAX((NSInteger)1, (NSInteger)self.liveCategoryNames.count);
        case PDDashboardTabComparison:
            return 2; // 0: Zarządzanie bazą PRZED, 1: Lista różnic
        case PDDashboardTabContainers:
            return 2; // 0: Kroki procedury A -> B, 1: Werdykt A vs B (lub lokalne znaczniki)
    }
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView;
    if (!self.currentSnapshot) return 1;

    PDDashboardTab tab = (PDDashboardTab)self.tabSegment.selectedSegmentIndex;
    BOOL hasSearch = (self.searchController.searchBar.text.length > 0);

    if (tab == PDDashboardTabAudit) {
        if (section == 0) return 1;
        if (section == 1) return MAX((NSInteger)1, (NSInteger)self.filteredAuditIssues.count);
        if (section == 2) return (NSInteger)self.filteredScreenMetrics.count;
        if (section == 3) {
            BOOL expanded = self.showPassedAuditChecks || hasSearch;
            return expanded ? (1 + (NSInteger)self.filteredAuditPasses.count) : 1;
        }
    } else if (tab == PDDashboardTabLiveReads) {
        if (self.liveCategoryNames.count == 0) return 1;
        NSString *cat = self.liveCategoryNames[(NSUInteger)section];
        return (NSInteger)self.liveGroupedEntries[cat].count;
    } else if (tab == PDDashboardTabComparison) {
        if (section == 0) return self.baselineSnapshot ? 3 : 2;
        if (!self.baselineSnapshot) return 1;
        return MAX((NSInteger)1, (NSInteger)self.filteredDiffItems.count);
    } else if (tab == PDDashboardTabContainers) {
        if (section == 0) return self.containerASnapshot ? 4 : 3;
        if (self.containerReport) {
            return 1 + (NSInteger)self.filteredContainerResults.count;
        }
        return MAX((NSInteger)1, (NSInteger)self.filteredLocalMarkers.count);
    }
    return 0;
}

- (nullable UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    (void)tableView;
    if (!self.currentSnapshot) return nil;

    PDDashboardTab tab = (PDDashboardTab)self.tabSegment.selectedSegmentIndex;
    if (tab == PDDashboardTabAudit) {
        if (section == 0) return nil;
        if (section == 1) {
            NSString *badge = self.filteredAuditIssues.count > 0
                ? [NSString stringWithFormat:@"%lu", (unsigned long)self.filteredAuditIssues.count]
                : PDL(@"CLEAN", @"CZYSTO");
            return PDSectionHeader(PDL(@"Detected Errors & Warnings", @"Wykryte błędy i ostrzeżenia"), badge, 0);
        }
        if (section == 2) {
            return PDSectionHeader(PDL(@"Screen, Window & View Diagnostics", @"Diagnostyka ekranu, okna i widoków"),
                                   [NSString stringWithFormat:PDL(@"%lu LAYERS", @"%lu WARSTW"), (unsigned long)self.filteredScreenMetrics.count],
                                   1);
        }
        if (section == 3) {
            return PDSectionHeader(PDL(@"Consistent API Areas", @"Spójne obszary API"),
                                   [NSString stringWithFormat:@"%lu OK", (unsigned long)self.filteredAuditPasses.count],
                                   2);
        }
    } else if (tab == PDDashboardTabLiveReads) {
        if (self.liveCategoryNames.count == 0) {
            return PDSectionHeader(PDL(@"No Search Results", @"Brak wyników wyszukiwania"), @"0", 0);
        }
        NSString *cat = self.liveCategoryNames[(NSUInteger)section];
        NSUInteger cnt = self.liveGroupedEntries[cat].count;
        return PDSectionHeader(pd_clean_category_title(cat),
                               [NSString stringWithFormat:@"%lu API", (unsigned long)cnt],
                               section);
    } else if (tab == PDDashboardTabComparison) {
        if (section == 0) {
            return PDSectionHeader(PDL(@"Reference Point (BEFORE Baseline)", @"Punkt odniesienia (Baza PRZED)"),
                                   self.baselineSnapshot ? PDL(@"ACTIVE", @"AKTYWNA") : PDL(@"NONE", @"BRAK"),
                                   0);
        }
        NSString *badge = self.baselineSnapshot
            ? [NSString stringWithFormat:PDL(@"%lu ITEMS", @"%lu POZ."), (unsigned long)self.filteredDiffItems.count]
            : nil;
        return PDSectionHeader(PDL(@"Before vs After Comparison", @"Porównanie wartości Przed vs Po"), badge, 1);
    } else if (tab == PDDashboardTabContainers) {
        if (section == 0) {
            return PDSectionHeader(PDL(@"A → B Isolation Test Procedure", @"Procedura testu izolacji A → B"),
                                   self.containerASnapshot ? PDL(@"A LOADED", @"A WCZYTANE") : PDL(@"STEP 1–3", @"KROK 1–3"),
                                   0);
        }
        if (self.containerReport) {
            NSString *b = self.containerReport.leakedCount > 0
                ? [NSString stringWithFormat:PDL(@"%lu LEAK", @"%lu PRZECIEK"), (unsigned long)self.containerReport.leakedCount]
                : [NSString stringWithFormat:PDL(@"%lu ISOL.", @"%lu ODIZOL."), (unsigned long)self.containerReport.isolatedCount];
            return PDSectionHeader(PDL(@"Container A vs Container B Comparison", @"Porównanie Kontener A vs Kontener B"), b, 1);
        }
        return PDSectionHeader(PDL(@"Markers in Current Container", @"Znaczniki w bieżącym kontenerze"),
                               [NSString stringWithFormat:PDL(@"%lu CHANNELS", @"%lu KANAŁY"), (unsigned long)self.filteredLocalMarkers.count],
                               1);
    }
    return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    (void)tableView;
    if (!self.currentSnapshot) return 12.0;
    if (self.tabSegment.selectedSegmentIndex == PDDashboardTabAudit && section == 0) {
        return 6.0;
    }
    return UITableViewAutomaticDimension;
}

- (UITableViewCell *)dequeueStyledCell:(NSString *)reuseId {
    UITableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:reuseId];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuseId];
    }
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView;
    if (!self.currentSnapshot) {
        UITableViewCell *cell = [self dequeueStyledCell:@"LoadingCell"];
        PDStyleRowCell(cell,
                       PDL(@"Reading live iOS APIs...", @"Trwa odczytywanie rzeczywistych API iOS..."),
                       PDL(@"Running sysctl, CoreFoundation, UIKit, Keychain, and WKWebView probes.", @"Wykonywanie sond sysctl, CoreFoundation, UIKit, Keychain oraz silnika WKWebView."),
                       @"waveform.path.ecg",
                       PDMint(),
                       PDL(@"SCAN", @"SKAN"),
                       PDBadgeToneSky,
                       NO,
                       NO);
        return cell;
    }

    PDDashboardTab tab = (PDDashboardTab)self.tabSegment.selectedSegmentIndex;

    // ========================================================================
    // ZAKŁADKA 0: AUDYT SPÓJNOŚCI + DIAGNOSTYKA EKRANU
    // ========================================================================
    if (tab == PDDashboardTabAudit) {
        if (indexPath.section == 0) {
            PDScreenGeometrySnapshot *geo = self.currentSnapshot.screenGeometry;
            NSString *contName = [NSHomeDirectory() lastPathComponent] ?: @"?";
            NSString *shortCont = contName.length > 14 ? [[contName substringToIndex:14] stringByAppendingString:@"…"] : contName;
            NSString *scrSummary = geo
                ? [NSString stringWithFormat:PDL(@"Screen %.0f×%.0f pt (@%.2fx) · Container %@\n%@", @"Ekran %.0f×%.0f pt (@%.2fx) · Kontener %@\n%@"),
                   geo.screenBounds.size.width, geo.screenBounds.size.height, geo.screenScale,
                   shortCont, geo.layoutModeSummary ?: @""]
                : [NSString stringWithFormat:PDL(@"Container: %@", @"Kontener: %@"), shortCont];

            NSString *devLine = [NSString stringWithFormat:@"%@\n%@",
                                 self.auditReport.detectedDeviceSummary ?: @"",
                                 self.auditReport.detectedSystemSummary ?: @""];

            return PDHeroSummaryCell(PDL(@"PRIVACYDIAG 3.0 · AUTOMATIC AUDIT", @"PRIVACYDIAG 3.0 · AUDYT AUTOMATYCZNY"),
                                     self.auditReport.overallVerdictTitle ?: PDL(@"Analysis complete", @"Analiza zakończona"),
                                     devLine,
                                     scrSummary,
                                     self.auditReport.passCount,
                                     self.auditReport.warningCount,
                                     self.auditReport.errorCount,
                                     PDL(@"Share Readable Report (.md / .json)", @"Udostępnij czytelny raport (.md / .json)"));
        }

        if (indexPath.section == 1) {
            UITableViewCell *cell = [self dequeueStyledCell:@"AuditIssueCell"];
            if (self.filteredAuditIssues.count == 0) {
                BOOL hasSearch = (self.searchController.searchBar.text.length > 0);
                PDStyleRowCell(cell,
                               hasSearch ? PDL(@"No warnings match your filter", @"Brak ostrzeżeń pasujących do filtra") : PDL(@"No errors or warnings detected", @"Brak wykrytych błędów i ostrzeżeń"),
                               hasSearch
                                   ? PDL(@"Change the search query to see other results.", @"Zmień frazę wyszukiwania, aby zobaczyć pozostałe wyniki.")
                                   : PDL(@"All checked hardware, OS, locale, UIKit, and WebKit APIs return a consistent device profile.", @"Wszystkie sprawdzone API sprzętowe, systemowe, lokalizacyjne, UIKit i WebKit zwracają spójny obraz urządzenia."),
                               @"checkmark.shield.fill",
                               PDMint(),
                               PDL(@"CONSISTENT", @"SPÓJNE"),
                               PDBadgeToneMint,
                               NO,
                               NO);
                return cell;
            }

            PDAuditFinding *f = self.filteredAuditIssues[(NSUInteger)indexPath.row];
            NSString *detail = [NSString stringWithFormat:PDL(@"[%@] %@\nEvidence: %@", @"[%@] %@\nDowód: %@"),
                                f.area, f.explanation, f.evidence];
            PDStyleRowCell(cell,
                           f.title,
                           detail,
                           [f symbolName],
                           PDColorForTone([f badgeTone]),
                           [f severityBadgeText],
                           [f badgeTone],
                           NO,
                           NO);
            return cell;
        }

        if (indexPath.section == 2) {
            UITableViewCell *cell = [self dequeueStyledCell:@"ScreenMetricCell"];
            PDScreenLayerMetric *m = self.filteredScreenMetrics[(NSUInteger)indexPath.row];
            NSString *sub = [NSString stringWithFormat:@"%@\n%@\n→ %@",
                             m.apiExpression, m.measuredValue, m.interpretation];
            PDStyleRowCell(cell,
                           m.layerName,
                           sub,
                           m.symbolName,
                           PDColorForTone(m.badgeTone),
                           m.badgeText,
                           m.badgeTone,
                           NO,
                           YES);
            return cell;
        }

        if (indexPath.section == 3) {
            UITableViewCell *cell = [self dequeueStyledCell:@"AuditPassCell"];
            BOOL hasSearch = (self.searchController.searchBar.text.length > 0);
            BOOL expanded = self.showPassedAuditChecks || hasSearch;

            if (indexPath.row == 0) {
                NSString *toggleTitle = expanded
                    ? PDL(@"Hide detailed list of passed checks", @"Ukryj szczegółową listę zaliczonych kontroli")
                    : [NSString stringWithFormat:PDL(@"Show all passed checks (%lu)", @"Pokaż wszystkie zaliczone kontrole (%lu)"),
                       (unsigned long)self.filteredAuditPasses.count];
                PDStyleRowCell(cell,
                               toggleTitle,
                               PDL(@"Tap to inspect confirmed multi-layer API consistencies.", @"Dotknij, aby przejrzeć potwierdzone wielowarstwowe zgodności API."),
                               expanded ? @"chevron.up.circle.fill" : @"chevron.down.circle.fill",
                               PDMint(),
                               nil,
                               PDBadgeToneMint,
                               YES,
                               NO);
                return cell;
            }

            PDAuditFinding *f = self.filteredAuditPasses[(NSUInteger)(indexPath.row - 1)];
            NSString *sub = [NSString stringWithFormat:@"[%@] %@\n%@", f.area, f.explanation, f.evidence];
            PDStyleRowCell(cell,
                           f.title,
                           sub,
                           @"checkmark.seal.fill",
                           PDMint(),
                           @"OK",
                           PDBadgeToneMint,
                           NO,
                           NO);
            return cell;
        }
    }

    // ========================================================================
    // ZAKŁADKA 1: SUROWE ODCZYTY API
    // ========================================================================
    if (tab == PDDashboardTabLiveReads) {
        UITableViewCell *cell = [self dequeueStyledCell:@"LiveProbeCell"];
        if (self.liveCategoryNames.count == 0) {
            PDStyleRowCell(cell,
                           PDL(@"No matching API readings", @"Brak pasujących odczytów API"),
                           PDL(@"Clear the search bar at the top of the screen.", @"Wyczyść pole wyszukiwania u góry ekranu."),
                           @"magnifyingglass",
                           PDMuted(),
                           nil,
                           PDBadgeToneMuted,
                           NO,
                           NO);
            return cell;
        }

        NSString *cat = self.liveCategoryNames[(NSUInteger)indexPath.section];
        PDProbeEntry *e = self.liveGroupedEntries[cat][(NSUInteger)indexPath.row];
        NSString *sub = [NSString stringWithFormat:@"%@\n%@", e.apiCallName, e.rawValue];
        PDStyleRowCell(cell,
                       e.parameterName,
                       sub,
                       pd_symbol_for_probe(e),
                       PDAccentForSection(indexPath.section),
                       nil,
                       PDBadgeToneSky,
                       NO,
                       YES);
        return cell;
    }

    // ========================================================================
    // ZAKŁADKA 2: PORÓWNANIE PRZED / PO
    // ========================================================================
    if (tab == PDDashboardTabComparison) {
        if (indexPath.section == 0) {
            UITableViewCell *cell = [self dequeueStyledCell:@"BaseActionCell"];
            if (indexPath.row == 0) {
                NSString *sub = self.baselineSnapshot
                    ? [NSString stringWithFormat:PDL(@"Current baseline from: %@ (tap to overwrite)", @"Aktualna baza z: %@ (dotknij, aby nadpisać)"), self.baselineSnapshot.capturedAtISO]
                    : PDL(@"Saves current state BEFORE enabling PrivacyToolkit.dylib", @"Zapisuje bieżący stan PRZED włączeniem PrivacyToolkit.dylib");
                PDStyleRowCell(cell,
                               PDL(@"Save Current Reading as BEFORE Baseline", @"Zapisz bieżący odczyt jako Bazę PRZED"),
                               sub,
                               @"pin.fill",
                               PDMint(),
                               nil,
                               PDBadgeToneMint,
                               YES,
                               NO);
            } else if (indexPath.row == 1) {
                PDStyleRowCell(cell,
                               PDL(@"Load BEFORE Baseline from File (.json)", @"Wczytaj Bazę PRZED z pliku (.json)"),
                               PDL(@"Imports a previously exported snapshot file from Files", @"Importuje wcześniej wyeksportowany plik snapshotu z aplikacji Pliki"),
                               @"folder.fill",
                               PDSky(),
                               nil,
                               PDBadgeToneSky,
                               YES,
                               NO);
            } else {
                PDStyleRowCell(cell,
                               PDL(@"Delete Saved BEFORE Baseline", @"Usuń zapisaną Bazę PRZED"),
                               PDL(@"Removes PrivacyDiagnostic_Baseline.json from this container", @"Czyści plik PrivacyDiagnostic_Baseline.json w tym kontenerze"),
                               @"trash.fill",
                               PDCoral(),
                               nil,
                               PDBadgeToneCoral,
                               YES,
                               NO);
            }
            return cell;
        }

        UITableViewCell *cell = [self dequeueStyledCell:@"DiffRowCell"];
        if (!self.baselineSnapshot) {
            PDStyleRowCell(cell,
                           PDL(@"No BEFORE tweak snapshot saved", @"Brak zapisanego snapshotu PRZED tweakiem"),
                           PDL(@"1. Disable PT for PrivacyDiag and launch the app.\n2. Tap \"Save Base\" above.\n3. Enable PT, relaunch the app, and return here.", @"1. Wyłącz PT dla PrivacyDiag i uruchom aplikację.\n2. Dotknij „Zapisz Bazę” powyżej.\n3. Włącz PT, uruchom aplikację ponownie i wróć tutaj."),
                           @"arrow.triangle.2.circlepath",
                           PDAmber(),
                           PDL(@"GUIDE", @"INSTRUKCJA"),
                           PDBadgeToneAmber,
                           NO,
                           NO);
            return cell;
        }

        if (self.filteredDiffItems.count == 0) {
            PDStyleRowCell(cell,
                           PDL(@"No items match the current filter", @"Brak pozycji spełniających kryteria filtra"),
                           PDL(@"Switch the filter above (All / Changed / Unchanged) or clear the search query.", @"Przełącz filtr powyżej (Wszystkie / Zmienione / Bez zmian) lub wyczyść wyszukiwanie."),
                           @"line.3.horizontal.decrease.circle",
                           PDMuted(),
                           nil,
                           PDBadgeToneMuted,
                           NO,
                           NO);
            return cell;
        }

        PDDiffItem *d = self.filteredDiffItems[(NSUInteger)indexPath.row];
        NSString *detail = [NSString stringWithFormat:PDL(@"%@\nBEFORE: %@\nAFTER:  %@", @"%@\nPRZED: %@\nPO:    %@"),
                            d.currentEntry.apiCallName,
                            d.baselineValue ?: PDL(@"(missing in baseline)", @"(brak w bazie)"),
                            d.currentEntry.rawValue];
        PDStyleRowCell(cell,
                       d.currentEntry.parameterName,
                       detail,
                       pd_symbol_for_probe(d.currentEntry),
                       d.isChanged ? PDMint() : PDMuted(),
                       d.isChanged ? PDL(@"CHANGED", @"ZMIENIONO") : PDL(@"UNCHANGED", @"BEZ ZMIAN"),
                       d.isChanged ? PDBadgeToneMint : PDBadgeToneMuted,
                       NO,
                       YES);
        return cell;
    }

    // ========================================================================
    // ZAKŁADKA 3: DIAGNOSTYKA KONTENERÓW A vs B
    // ========================================================================
    if (indexPath.section == 0) {
        UITableViewCell *cell = [self dequeueStyledCell:@"ContainerActionCell"];
        if (indexPath.row == 0) {
            PDStyleRowCell(cell,
                           PDL(@"1. Container A: Write markers & export file A", @"1. Kontener A: Zapisz znaczniki i wyeksportuj plik A"),
                           PDL(@"Writes a fresh PD-UUID token across 22 channels and shares PrivacyDiag_ContainerA.json", @"Zapisuje świeży token PD-UUID w 22 kanałach i udostępnia plik PrivacyDiag_ContainerA.json"),
                           @"1.circle.fill",
                           PDMint(),
                           nil,
                           PDBadgeToneMint,
                           YES,
                           NO);
        } else if (indexPath.row == 1) {
            NSString *sub = self.containerASnapshot
                ? [NSString stringWithFormat:PDL(@"Active file A: %@ (%@)", @"Aktywny plik A: %@ (%@)"),
                   self.containerReport.containerAId ?: @"?", self.containerASnapshot.capturedAtISO]
                : PDL(@"Loads PrivacyDiag_ContainerA.json from Files or pasteboard in Container B", @"Wczytuje plik PrivacyDiag_ContainerA.json z Plików lub ze schowka w Kontenerze B");
            PDStyleRowCell(cell,
                           PDL(@"2. Container B: Load Container A snapshot", @"2. Kontener B: Wczytaj snapshot Kontenera A"),
                           sub,
                           @"2.circle.fill",
                           PDSky(),
                           nil,
                           PDBadgeToneSky,
                           YES,
                           NO);
        } else if (indexPath.row == 2) {
            PDStyleRowCell(cell,
                           PDL(@"3. Container B: Refresh reading (read-only, no writes)", @"3. Kontener B: Odśwież odczyt (tylko odczyt, bez zapisu)"),
                           PDL(@"Re-scans the current container without overwriting any stores", @"Ponownie bada bieżący kontener bez nadpisywania jakichkolwiek magazynów"),
                           @"3.circle.fill",
                           PDAmber(),
                           nil,
                           PDBadgeToneAmber,
                           YES,
                           NO);
        } else {
            PDStyleRowCell(cell,
                           PDL(@"Clear loaded Container A snapshot", @"Wyczyść wczytany snapshot Kontenera A"),
                           PDL(@"Removes reference file A from the current comparison view", @"Usuwa referencyjny plik porównawczy A z bieżącego widoku"),
                           @"xmark.bin.fill",
                           PDCoral(),
                           nil,
                           PDBadgeToneCoral,
                           YES,
                           NO);
        }
        return cell;
    }

    // Sekcja 1 w Kontenerach A/B: pełne porównanie A vs B lub podgląd lokalnych znaczników
    UITableViewCell *cell = [self dequeueStyledCell:@"ContainerResultCell"];
    if (self.containerReport) {
        if (indexPath.row == 0) {
            PDBadgeTone tone = self.containerReport.sameContainerWarning
                ? PDBadgeToneAmber
                : (self.containerReport.leakedCount > 0 ? PDBadgeToneCoral : PDBadgeToneMint);
            NSString *badge = self.containerReport.sameContainerWarning
                ? PDL(@"SAME CONTAINER", @"TEN SAM KONTENER")
                : (self.containerReport.leakedCount > 0 ? PDL(@"LEAK DETECTED", @"WYKRYTO PRZECIEK") : PDL(@"ISOLATION OK", @"IZOLACJA OK"));
            NSString *sub = [NSString stringWithFormat:PDL(@"Container A: %@\nContainer B: %@\nIsolated: %lu · Leaks: %lu · Inconclusive: %lu · Untested in A: %lu", @"Kontener A: %@\nKontener B: %@\nOdizolowano: %lu · Przecieki: %lu · Nierozstrzygnięte: %lu · Brak znacznika w A: %lu"),
                             self.containerReport.containerAId,
                             self.containerReport.containerBId,
                             (unsigned long)self.containerReport.isolatedCount,
                             (unsigned long)self.containerReport.leakedCount,
                             (unsigned long)self.containerReport.inconclusiveCount,
                             (unsigned long)self.containerReport.untestedCount];
            PDStyleRowCell(cell,
                           self.containerReport.headlineVerdict,
                           sub,
                           self.containerReport.leakedCount > 0 ? @"exclamationmark.shield.fill" : @"checkmark.shield.fill",
                           PDColorForTone(tone),
                           badge,
                           tone,
                           NO,
                           NO);
            return cell;
        }

        PDContainerChannelResult *r = self.filteredContainerResults[(NSUInteger)(indexPath.row - 1)];
        NSString *sub = [NSString stringWithFormat:@"A: %@\nB: %@\n→ %@",
                         r.valueInA, r.valueInB, r.summaryNote];
        PDStyleRowCell(cell,
                       r.channelName,
                       sub,
                       [r symbolName],
                       PDColorForTone([r badgeTone]),
                       [r verdictBadgeText],
                       [r badgeTone],
                       NO,
                       YES);
        return cell;
    }

    // Podgląd lokalnych znaczników, gdy plik Kontenera A nie został jeszcze wczytany
    if (self.filteredLocalMarkers.count == 0) {
        PDStyleRowCell(cell,
                       PDL(@"No markers match the filter", @"Brak znaczników spełniających filtr"),
                       PDL(@"Clear the search query or refresh readings.", @"Wyczyść wyszukiwanie lub uruchom odświeżenie."),
                       @"shippingbox",
                       PDMuted(),
                       nil,
                       PDBadgeToneMuted,
                       NO,
                       NO);
        return cell;
    }

    PDProbeEntry *m = self.filteredLocalMarkers[(NSUInteger)indexPath.row];
    BOOL hasMarker = [m.rawValue hasPrefix:@"PD-"];
    BOOL isErr = [m.rawValue hasPrefix:@"Błąd"] || [m.rawValue hasPrefix:@"Error"];
    PDBadgeTone tone = isErr ? PDBadgeToneAmber : (hasMarker ? PDBadgeToneSky : PDBadgeToneMuted);
    NSString *badge = isErr ? PDL(@"ERROR", @"BŁĄD") : (hasMarker ? PDL(@"MARKER", @"ZNACZNIK") : PDL(@"EMPTY", @"PUSTY"));
    PDStyleRowCell(cell,
                   m.parameterName,
                   m.rawValue,
                   hasMarker ? @"tag.fill" : @"shippingbox",
                   PDColorForTone(tone),
                   badge,
                   tone,
                   NO,
                   YES);
    return cell;
}

#pragma mark - UITableViewDelegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (!self.currentSnapshot) return;

    PDDashboardTab tab = (PDDashboardTab)self.tabSegment.selectedSegmentIndex;

    if (tab == PDDashboardTabAudit) {
        if (indexPath.section == 0) {
            [self presentExportMenu];
            return;
        }
        if (indexPath.section == 1 && self.filteredAuditIssues.count > 0) {
            PDAuditFinding *f = self.filteredAuditIssues[(NSUInteger)indexPath.row];
            NSString *msg = [NSString stringWithFormat:PDL(@"Area: %@\nStatus: %@\n\n%@\n\nAPI Evidence:\n%@", @"Obszar: %@\nStatus: %@\n\n%@\n\nDowód API:\n%@"),
                             f.area, [f severityBadgeText], f.explanation, f.evidence];
            [self showCopyableAlert:f.title message:msg copyText:msg];
            return;
        }
        if (indexPath.section == 2 && indexPath.row < (NSInteger)self.filteredScreenMetrics.count) {
            PDScreenLayerMetric *m = self.filteredScreenMetrics[(NSUInteger)indexPath.row];
            NSString *msg = [NSString stringWithFormat:PDL(@"API: %@\nMeasured: %@\nVerdict: %@\n\n%@", @"API: %@\nPomiar: %@\nOcena: %@\n\n%@"),
                             m.apiExpression, m.measuredValue, m.badgeText, m.interpretation];
            [self showCopyableAlert:m.layerName message:msg copyText:msg];
            return;
        }
        if (indexPath.section == 3) {
            if (indexPath.row == 0) {
                self.showPassedAuditChecks = !self.showPassedAuditChecks;
                [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:3]
                              withRowAnimation:UITableViewRowAnimationAutomatic];
            } else {
                PDAuditFinding *f = self.filteredAuditPasses[(NSUInteger)(indexPath.row - 1)];
                NSString *msg = [NSString stringWithFormat:PDL(@"Area: %@\n\n%@\n\nAPI Evidence:\n%@", @"Obszar: %@\n\n%@\n\nDowód API:\n%@"),
                                 f.area, f.explanation, f.evidence];
                [self showCopyableAlert:f.title message:msg copyText:msg];
            }
            return;
        }
    }

    if (tab == PDDashboardTabLiveReads) {
        if (self.liveCategoryNames.count == 0) return;
        NSString *cat = self.liveCategoryNames[(NSUInteger)indexPath.section];
        PDProbeEntry *e = self.liveGroupedEntries[cat][(NSUInteger)indexPath.row];
        NSString *copyStr = [NSString stringWithFormat:@"%@ (%@): %@", e.parameterName, e.apiCallName, e.rawValue];
        NSString *msg = [NSString stringWithFormat:PDL(@"Category: %@\nAPI: %@\n\nValue:\n%@", @"Kategoria: %@\nAPI: %@\n\nWartość:\n%@"),
                         pd_clean_category_title(e.category), e.apiCallName, e.rawValue];
        [self showCopyableAlert:e.parameterName message:msg copyText:copyStr];
        return;
    }

    if (tab == PDDashboardTabComparison) {
        if (indexPath.section == 0) {
            if (indexPath.row == 0) {
                [self quickSaveBaseline];
            } else if (indexPath.row == 1) {
                [self openDocumentPickerForTarget:PDImportTargetBaseline];
            } else if (indexPath.row == 2) {
                [PDSnapshot deleteSavedBaseline];
                self.baselineSnapshot = nil;
                [self rebuildDisplayModels];
                [self showAlert:PDL(@"Deleted BEFORE Baseline", @"Usunięto Bazę PRZED") message:PDL(@"The baseline file was removed from this container.", @"Plik bazowy został usunięty z bieżącego kontenera.")];
            }
            return;
        }
        if (self.baselineSnapshot && indexPath.row < (NSInteger)self.filteredDiffItems.count) {
            PDDiffItem *d = self.filteredDiffItems[(NSUInteger)indexPath.row];
            NSString *msg = [NSString stringWithFormat:PDL(@"API: %@\nStatus: %@\n\nBEFORE:\n%@\n\nAFTER:\n%@", @"API: %@\nStatus: %@\n\nPRZED:\n%@\n\nPO:\n%@"),
                             d.currentEntry.apiCallName,
                             d.isChanged ? PDL(@"CHANGED", @"ZMIENIONO") : PDL(@"UNCHANGED", @"BEZ ZMIAN"),
                             d.baselineValue ?: PDL(@"(none)", @"(brak)"),
                             d.currentEntry.rawValue];
            [self showCopyableAlert:d.currentEntry.parameterName message:msg copyText:msg];
        }
        return;
    }

    if (tab == PDDashboardTabContainers) {
        if (indexPath.section == 0) {
            if (indexPath.row == 0) {
                [self startContainerAMarkerFlow];
            } else if (indexPath.row == 1) {
                [self presentContainerALoadMenu];
            } else if (indexPath.row == 2) {
                [self refreshReadings];
            } else if (indexPath.row == 3) {
                [PDContainerComparator deleteSavedContainerASnapshot];
                self.containerASnapshot = nil;
                [self rebuildDisplayModels];
            }
            return;
        }

        if (self.containerReport) {
            if (indexPath.row == 0) {
                [self presentExportMenu];
                return;
            }
            PDContainerChannelResult *r = self.filteredContainerResults[(NSUInteger)(indexPath.row - 1)];
            NSString *msg = [NSString stringWithFormat:PDL(@"Verdict: %@\n\nContainer A:\n%@\n\nContainer B:\n%@\n\nNote:\n%@", @"Werdykt: %@\n\nKontener A:\n%@\n\nKontener B:\n%@\n\nOcena:\n%@"),
                             [r verdictBadgeText], r.valueInA, r.valueInB, r.summaryNote];
            [self showCopyableAlert:r.channelName message:msg copyText:msg];
        } else if (indexPath.row < (NSInteger)self.filteredLocalMarkers.count) {
            PDProbeEntry *m = self.filteredLocalMarkers[(NSUInteger)indexPath.row];
            [self showCopyableAlert:m.parameterName message:m.rawValue copyText:m.rawValue];
        }
    }
}

@end

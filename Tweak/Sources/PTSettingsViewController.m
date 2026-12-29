#import "PTSettingsViewController.h"
#import "PTAppearance.h"
#import "PTConfig.h"
#import "PTLocalization.h"
#import "PTProfileCatalog.h"
#import "PTHookEngine.h"
#import "PTIsolationManager.h"
#import "PTUIWindow.h"

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

extern NSString * _Nullable PTReadRealSystemPasteboardString(void);
extern void PTWriteRealSystemPasteboardString(NSString * _Nullable str);

typedef NS_ENUM(NSInteger, PTRowKind) {
    PTRowKindToggleOnly = 0,
    PTRowKindToggleAndEdit = 1,
    PTRowKindAction = 2,
    PTRowKindInfo = 3
};

@interface PTSettingRow : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy, nullable) NSString * (^subtitleProvider)(PTConfig *cfg);
@property (nonatomic, assign) PTRowKind kind;
@property (nonatomic, copy, nullable) BOOL (^boolGetter)(PTConfig *cfg);
@property (nonatomic, copy, nullable) void (^boolSetter)(PTConfig *cfg, BOOL val);
@property (nonatomic, copy, nullable) void (^tapHandler)(PTSettingsViewController *vc, PTConfig *cfg);
@end

@implementation PTSettingRow
@end

@interface PTSettingSection : NSObject
@property (nonatomic, copy) NSString *headerTitle;
@property (nonatomic, copy, nullable) NSString *footerTitle;
@property (nonatomic, strong) NSArray<PTSettingRow *> *rows;
@end

@implementation PTSettingSection
@end

// Pomocniczy pod-kontroler przełączników (dla flag Dostępności, Sensorów i katalogu sprzętu)
@interface PTSubToggleListViewController : UITableViewController
@property (nonatomic, strong) NSArray<PTSettingRow *> *items;
@property (nonatomic, assign) PTListStyle listStyle;
@end

@implementation PTSubToggleListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    PTStyleTable(self.tableView);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    (void)tableView;
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView; (void)section;
    return (NSInteger)self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    PTSettingRow *row = self.items[(NSUInteger)indexPath.row];
    PTConfig *cfg = [PTConfig sharedConfig];
    NSString *detail = row.subtitleProvider ? row.subtitleProvider(cfg) : nil;
    if (row.boolGetter && row.boolSetter) {
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = row.boolGetter(cfg);
        sw.tag = indexPath.row;
        [sw addTarget:self action:@selector(subSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = row.tapHandler ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    } else {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    PTStyleRow(cell, row.title, detail, self.listStyle, indexPath, NO);
    return cell;
}

- (void)subSwitchChanged:(UISwitch *)sender {
    NSInteger idx = sender.tag;
    if (idx >= 0 && idx < (NSInteger)self.items.count) {
        PTSettingRow *row = self.items[(NSUInteger)idx];
        PTConfig *cfg = [PTConfig sharedConfig];
        if (row.boolSetter) {
            row.boolSetter(cfg, sender.isOn);
            [cfg saveToContainerDisk:nil];
        }
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    PTSettingRow *row = self.items[(NSUInteger)indexPath.row];
    if (row.tapHandler) {
        row.tapHandler((PTSettingsViewController *)self, [PTConfig sharedConfig]);
    }
}

@end

// Pomocniczy pełnoekranowy edytor JSON (Import / Eksport bezpośredni)
@interface PTJSONEditorViewController : UIViewController
@property (nonatomic, strong) UITextView *textView;
@property (nonatomic, copy) void (^onSaved)(void);
@end

@implementation PTJSONEditorViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = PTL(@"JSON Editor", @"Edytor JSON");
    self.view.backgroundColor = PTCanvas();

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:PTL(@"Cancel", @"Anuluj")
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(cancelTapped)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:PTL(@"Apply", @"Zastosuj")
                                                                              style:UIBarButtonItemStyleDone
                                                                             target:self
                                                                             action:@selector(applyTapped)];

    self.textView = [[UITextView alloc] initWithFrame:self.view.bounds];
    self.textView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.textView.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.textView.textContainerInset = UIEdgeInsetsMake(20, 13, 20, 13);
    self.textView.backgroundColor = PTCanvas();
    self.textView.textColor = PTInk();
    self.textView.tintColor = PTMint();
    self.textView.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    self.textView.autocorrectionType = UITextAutocorrectionTypeNo;
    self.textView.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.textView.smartQuotesType = UITextSmartQuotesTypeNo;
    self.textView.text = [[PTConfig sharedConfig] exportJSONString] ?: @"{}";
    [self.view addSubview:self.textView];
}

- (void)cancelTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)applyTapped {
    NSData *data = [self.textView.text dataUsingEncoding:NSUTF8StringEncoding];
    NSError *err = nil;
    if ([[PTConfig sharedConfig] importFromJSONData:data error:&err]) {
        if (self.onSaved) self.onSaved();
        [self dismissViewControllerAnimated:YES completion:nil];
    } else {
        UIAlertController *al = [UIAlertController alertControllerWithTitle:PTL(@"JSON Error", @"Błąd JSON")
                                                                    message:err.localizedDescription ?: PTL(@"Invalid JSON", @"Nieprawidłowy JSON")
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [al addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:al animated:YES completion:nil];
    }
}

@end

// ============================================================================
// GŁÓWNY KONTROLER USTAWIEŃ PRIVACY TOOLKIT
// ============================================================================

@interface PTSettingsViewController ()
@property (nonatomic, strong) NSArray<PTSettingSection *> *sections;
- (void)reloadAllLocalizedUI;
@end

static void pt_present_options(UIViewController *owner, UIAlertController *options) {
    UIPopoverPresentationController *popover = options.popoverPresentationController;
    popover.sourceView = owner.view;
    popover.sourceRect = CGRectMake(CGRectGetMidX(owner.view.bounds), CGRectGetMidY(owner.view.bounds), 1, 1);
    popover.permittedArrowDirections = 0;
    [owner presentViewController:options animated:YES completion:nil];
}

// Ręczna zmiana SIM jest opcjonalna. Generator sam wybiera cały wariant.
@interface PTSIMPicker : UITableViewController
@property (nonatomic, copy) NSArray<NSArray<NSString *> *> *keysByNetwork;
@property (nonatomic, weak) PTSettingsViewController *settings;
@end

@implementation PTSIMPicker
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = PTL(@"SIM Card", @"Karta SIM");
    PTStyleTable(self.tableView);
    NSMutableArray *sections = [NSMutableArray array];
    for (unsigned h = 0; h < PT_COUNT(ptNetworks); h++) {
        NSMutableArray *keys = [NSMutableArray array];
        for (unsigned i = 0; i < PT_COUNT(ptSIMs); i++) {
            if (ptSIMs[i].host == h) [keys addObject:@(ptSIMs[i].key)];
        }
        [sections addObject:keys];
    }
    self.keysByNetwork = sections;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    (void)tableView;
    return self.keysByNetwork.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView;
    return self.keysByNetwork[section].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    (void)tableView;
    return [NSString stringWithFormat:PTL(@"%s Network · 260-%s", @"Sieć %s · 260-%s"),
            ptNetworks[section].name, ptNetworks[section].mnc];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView;
    NSString *key = self.keysByNetwork[indexPath.section][indexPath.row];
    const PTSIM *sim = pt_sim_by_key(key.UTF8String);
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    NSString *detail = [NSString stringWithFormat:@"SIM 260-%s · %@",
                        sim->homeMNC,
                        sim->allow5G && PTConfig.sharedConfig.supports5G ? @"LTE / 5G NSA" : @"LTE"];
    PTStyleRow(cell, @(sim->brand), detail, PTListSIM, indexPath, NO);
    cell.accessoryType = [[PTConfig sharedConfig].simProfileID isEqual:key] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)applyKey:(NSString *)key use5G:(BOOL)use5G {
    PTConfig *config = [PTConfig sharedConfig];
    NSString *oldKey = config.simProfileID;
    BOOL was5G = [config.radioAccessTechnology isEqual:@"CTRadioAccessTechnologyNRNSA"];
    [config selectSIMProfile:key use5G:use5G];
    NSError *error = nil;
    if (![config saveToContainerDisk:&error]) {
        [config selectSIMProfile:oldKey use5G:was5G];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:PTL(@"Could Not Save SIM Card", @"Nie zapisano karty SIM")
            message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    [self.settings.tableView reloadData];
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSString *key = self.keysByNetwork[indexPath.section][indexPath.row];
    const PTSIM *sim = pt_sim_by_key(key.UTF8String);
    if (!sim->allow5G || !PTConfig.sharedConfig.supports5G) {
        [self applyKey:key use5G:NO];
        return;
    }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@(sim->brand)
        message:PTL(@"Radio Access Technology", @"Technologia połączenia")
        preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"LTE" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
        (void)a;
        [self applyKey:key use5G:NO];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"5G NSA" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
        (void)a;
        [self applyKey:key use5G:YES];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
    pt_present_options(self, sheet);
}
@end

@implementation PTSettingsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Privacy Toolkit";
    self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    PTStyleTable(self.tableView);
    self.tableView.sectionHeaderHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedSectionHeaderHeight = 53;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:PTL(@"Close", @"Zamknij")
                                                                              style:UIBarButtonItemStyleDone
                                                                             target:self
                                                                             action:@selector(closeTapped)];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:PTL(@"Presets", @"Presety")
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(showPresetsSheet)];
    [self rebuildSectionsModel];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [PTConfig refreshContainerIfNeeded];
    [self reloadAllLocalizedUI];
}

- (void)reloadAllLocalizedUI {
    self.title = @"Privacy Toolkit";
    self.navigationItem.rightBarButtonItem.title = PTL(@"Close", @"Zamknij");
    self.navigationItem.leftBarButtonItem.title = PTL(@"Presets", @"Presety");
    [self rebuildSectionsModel];
    [self.tableView reloadData];
}

- (void)closeTapped {
    [[PTConfig sharedConfig] saveToContainerDisk:nil];
    __weak UIWindow *previous = self.previousKeyWindow;
    [self dismissViewControllerAnimated:YES completion:^{
        [[PTUIController sharedController] handleSettingsDidDismissWithPreviousKeyWindow:previous];
    }];
}

- (void)showToastAlert:(NSString *)title message:(NSString *)msg {
    UIAlertController *al = [UIAlertController alertControllerWithTitle:title
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [al addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:al animated:YES completion:nil];
}

- (void)promptSingleText:(NSString *)title
                 message:(NSString *)msg
            initialValue:(NSString *)initial
            keyboardType:(UIKeyboardType)kbType
                 onApply:(void (^)(NSString *val))onApply {
    UIAlertController *al = [UIAlertController alertControllerWithTitle:title
                                                                message:msg
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [al addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.text = initial;
        tf.keyboardType = kbType;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    [al addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
    [al addAction:[UIAlertAction actionWithTitle:PTL(@"Save", @"Zapisz") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        (void)action;
        NSString *txt = al.textFields.firstObject.text ?: @"";
        if (onApply) {
            onApply([txt stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]);
            [[PTConfig sharedConfig] saveToContainerDisk:nil];
            [self.tableView reloadData];
        }
    }]];
    [self presentViewController:al animated:YES completion:nil];
}

- (void)previewNewProfile {
    PTConfig *next = [[PTConfig sharedConfig] randomizedProfile];
    if (!next) {
        [self showToastAlert:PTL(@"No Compatible OS Release", @"Brak zgodnego systemu")
                     message:PTL(@"Check the device system date.", @"Sprawdź datę urządzenia.")];
        return;
    }
    NSString *message = [NSString stringWithFormat:
        PTL(@"%@\n%@\n%@\n\nNew identifiers and isolated Keychain and WebKit stores may require signing in again. Existing files are not deleted. The main PT toggle remains unchanged.",
            @"%@\n%@\n%@\n\nNowe identyfikatory oraz magazyny Keychain i WebKit mogą wymagać ponownego logowania. Dotychczasowe dane nie zostaną usunięte. Przełącznik PT pozostanie bez zmian."),
        next.profileSummary, next.timeZoneIdentifier, next.simSummary];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:PTL(@"New Device Profile", @"Nowy profil urządzenia")
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:PTL(@"Reroll", @"Losuj ponownie") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        (void)action;
        [self previewNewProfile];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:PTL(@"Apply", @"Zastosuj") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        (void)action;
        NSError *error = nil;
        if (![next activateProfileWithError:&error]) {
            [self showToastAlert:PTL(@"Could Not Save Profile", @"Nie zapisano profilu")
                         message:error.localizedDescription ?: PTL(@"The previous profile remains active.", @"Poprzedni profil pozostaje aktywny.")];
            return;
        }
        [self reloadAllLocalizedUI];
        [self showToastAlert:PTL(@"Profile Saved", @"Zapisano profil")
                     message:PTL(@"Close and relaunch the guest app so active sessions and WebKit views pick up the new profile.",
                                 @"Zamknij aplikację gościa i uruchom ją ponownie, aby odświeżyć otwarte sesje i widoki WebKit.")];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showPresetsSheet {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:PTL(@"Profiles & Quick Actions", @"Profile i Szybkie Akcje")
                                                                   message:PTL(@"Saved persistently only inside the active LiveContainer instance.",
                                                                               @"Zapisywane trwale wyłącznie w aktywnym kontenerze LiveContainer.")
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:PTL(@"Generate Full Realistic Profile", @"Losuj pełny realistyczny profil")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) {
        (void)a;
        [self previewNewProfile];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:PTL(@"Natural Stealth (Real Device)", @"Natural Stealth (Prawdziwe urządzenie)")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) {
        (void)a;
        PTConfig *cfg = [PTConfig sharedConfig];
        [cfg applyNaturalStealthPreset];
        [cfg saveToContainerDisk:nil];
        [self reloadAllLocalizedUI];
        [self showToastAlert:PTL(@"Natural Stealth Enabled", @"Włączono Natural Stealth")
                     message:PTL(@"Hardware/OS spoofing is off so every API matches your real iPhone. LiveContainer stealth hooks stay active and the floating PT window detaches when closed (use 3-finger double tap or shake to reopen).",
                                 @"Spoofing sprzętu/iOS został wyłączony — wszystkie API zwracają prawdziwe wartości urządzenia. Ukrywanie LiveContainer jest aktywne, a okno PT odłącza się po zamknięciu (otwórz dwuklikiem 3 palcami lub potrząśnięciem).")];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:PTL(@"Choose Model, iOS & Storage", @"Wybierz model, iOS i pamięć")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) {
        (void)a;
        [self pushDeviceCatalog];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:PTL(@"Restore Defaults", @"Przywróć domyślne")
                                              style:UIAlertActionStyleDestructive
                                            handler:^(UIAlertAction *a) {
        (void)a;
        PTConfig *cfg = [PTConfig sharedConfig];
        [cfg resetToDefaults];
        [cfg saveToContainerDisk:nil];
        [self reloadAllLocalizedUI];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.barButtonItem = self.navigationItem.leftBarButtonItem;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)presentLanguagePicker {
    PTConfig *cfg = [PTConfig sharedConfig];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:PTL(@"Interface Language", @"Język interfejsu")
        message:PTL(@"Select the display language for the Privacy Toolkit panel in this container.",
                    @"Wybierz język wyświetlania panelu Privacy Toolkit w tym kontenerze.")
        preferredStyle:UIAlertControllerStyleActionSheet];

    NSString *enLabel = (cfg.uiLanguage == PTUILanguageEnglish)
        ? PTL(@"✓ English (Default)", @"✓ English (Domyślny)")
        : PTL(@"English (Default)", @"English (Domyślny)");
    NSString *plLabel = (cfg.uiLanguage == PTUILanguagePolish)
        ? @"✓ Polski"
        : @"Polski";

    [sheet addAction:[UIAlertAction actionWithTitle:enLabel style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        (void)a;
        cfg.uiLanguage = PTUILanguageEnglish;
        [cfg saveToContainerDisk:nil];
        [self reloadAllLocalizedUI];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:plLabel style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        (void)a;
        cfg.uiLanguage = PTUILanguagePolish;
        [cfg saveToContainerDisk:nil];
        [self reloadAllLocalizedUI];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
    pt_present_options(self, sheet);
}

#pragma mark - Pomocnicze fabryki wierszy

static PTSettingRow *pt_make_row(NSString *title,
                                 PTRowKind kind,
                                 NSString *(^sub)(PTConfig *),
                                 BOOL (^getter)(PTConfig *),
                                 void (^setter)(PTConfig *, BOOL),
                                 void (^tap)(PTSettingsViewController *, PTConfig *)) {
    PTSettingRow *r = [[PTSettingRow alloc] init];
    r.title = title;
    r.kind = kind;
    r.subtitleProvider = sub;
    r.boolGetter = getter;
    r.boolSetter = setter;
    r.tapHandler = tap;
    return r;
}

- (void)pushDeviceCatalog {
    PTSubToggleListViewController *list = [[PTSubToggleListViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    list.title = PTL(@"iPhone Model", @"Model iPhone’a");
    list.listStyle = PTListDevice;
    __weak typeof(self) owner = self;
    NSMutableArray *rows = [NSMutableArray array];
    for (unsigned i = 0; i < PT_COUNT(ptDevices); ++i) {
        const PTDevice *d = &ptDevices[i];
        [rows addObject:pt_make_row(@(d->title), PTRowKindAction, ^NSString *(PTConfig *c) {
            (void)c;
            return [NSString stringWithFormat:@"%s · %d GB RAM · %d × %d · %d Hz", d->chip, d->ramGiB, d->width, d->height, d->hz];
        }, nil, nil, ^(PTSettingsViewController *vc, PTConfig *c) {
            (void)vc; (void)c;
            [owner pushSystemsForDevice:d];
        })];
    }
    list.items = rows;
    [self.navigationController pushViewController:list animated:YES];
}

- (void)pushSystemsForDevice:(const PTDevice *)d {
    PTSubToggleListViewController *list = [[PTSubToggleListViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    list.title = @(d->title);
    list.listStyle = PTListSystem;
    __weak typeof(self) owner = self;
    NSMutableArray *rows = [NSMutableArray array];
    for (int i = (int)PT_COUNT(ptSystems) - 1; i >= d->firstSystem; --i) {
        const PTSystem *os = &ptSystems[i];
        if (os->release + 7200 > time(NULL)) continue;
        NSString *title = [NSString stringWithFormat:@"iOS %s", os->version];
        [rows addObject:pt_make_row(title, PTRowKindAction, ^NSString *(PTConfig *c) {
            (void)c;
            return [NSString stringWithFormat:@"Build %s · Darwin %s", os->build, os->darwin];
        }, nil, nil, ^(PTSettingsViewController *vc, PTConfig *c) {
            UIAlertController *sheet = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"%s · %@", d->title, title]
                message:PTL(@"Select storage capacity. Container identifiers and app data will remain unchanged.",
                            @"Wybierz pamięć. Identyfikatory i dane kontenera pozostaną bez zmian.")
                preferredStyle:UIAlertControllerStyleActionSheet];
            for (unsigned j = 0; j < PT_COUNT(d->capacitiesGB); ++j) {
                unsigned gb = d->capacitiesGB[j];
                if (!gb) continue;
                NSString *size = gb >= 1000 ? [NSString stringWithFormat:@"%u TB", gb / 1000] : [NSString stringWithFormat:@"%u GB", gb];
                [sheet addAction:[UIAlertAction actionWithTitle:size style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                    (void)action;
                    if (c != PTConfig.sharedConfig || ![c isCurrentContainer]) return;
                    PTConfig *next = [PTConfig new];
                    [next applyDictionary:c.toDictionary];
                    [next applyHardwarePresetNamed:@(d->key)];
                    if (![next applyCatalogSystem:@(os->version)]) return;
                    next.spoofDeviceModel = next.spoofMetalGPU = next.spoofCPUCores = next.spoofRAM = YES;
                    next.spoofScreenResolution = next.spoofRefreshRate = YES;
                    next.spoofDiskTotal = next.spoofDiskFree = YES;
                    next.diskTotalBytes = gb * 1000000000ULL;
                    next.diskFreeBytes = next.diskTotalBytes / 2 / 4096 * 4096;
                    NSError *error = nil;
                    if (![next activateProfileWithError:&error]) {
                        UIAlertController *alert = [UIAlertController alertControllerWithTitle:PTL(@"Save Error", @"Błąd zapisu")
                            message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
                        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                        [vc presentViewController:alert animated:YES completion:nil];
                        return;
                    }
                    if (owner) [vc.navigationController popToViewController:owner animated:YES];
                }]];
            }
            [sheet addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            pt_present_options(vc, sheet);
        })];
    }
    list.items = rows;
    [self.navigationController pushViewController:list animated:YES];
}

- (void)pushAccessibilityDetails {
    PTSubToggleListViewController *sub = [[PTSubToggleListViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    sub.title = PTL(@"Accessibility Flags (14)", @"Flagi Dostępności (14)");
    sub.listStyle = PTListFlags;
    __weak typeof(sub) weakSub = sub;
    sub.items = @[
        pt_make_row(@"VoiceOver Running", PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.accVoiceOverRunning; }, ^(PTConfig *c, BOOL v){ c.accVoiceOverRunning = v; }, nil),
        pt_make_row(PTL(@"Bold Text", @"Bold Text (Pogrubiony tekst)"), PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.accBoldTextEnabled; }, ^(PTConfig *c, BOOL v){ c.accBoldTextEnabled = v; }, nil),
        pt_make_row(PTL(@"Reduce Motion", @"Reduce Motion (Redukuj ruch)"), PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.accReduceMotionEnabled; }, ^(PTConfig *c, BOOL v){ c.accReduceMotionEnabled = v; }, nil),
        pt_make_row(@"Reduce Transparency", PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.accReduceTransparencyEnabled; }, ^(PTConfig *c, BOOL v){ c.accReduceTransparencyEnabled = v; }, nil),
        pt_make_row(@"Darker System Colors", PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.accDarkerSystemColorsEnabled; }, ^(PTConfig *c, BOOL v){ c.accDarkerSystemColorsEnabled = v; }, nil),
        pt_make_row(@"Invert Colors", PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.accInvertColorsEnabled; }, ^(PTConfig *c, BOOL v){ c.accInvertColorsEnabled = v; }, nil),
        pt_make_row(@"Mono Audio", PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.accMonoAudioEnabled; }, ^(PTConfig *c, BOOL v){ c.accMonoAudioEnabled = v; }, nil),
        pt_make_row(@"Closed Captioning", PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.accClosedCaptioningEnabled; }, ^(PTConfig *c, BOOL v){ c.accClosedCaptioningEnabled = v; }, nil),
        pt_make_row(@"Guided Access", PTRowKindToggleOnly, ^NSString *(PTConfig *c) {
            return PTLCfg(c,
                          @"Simulating Guided Access may disable system sign-in sheets in AppAuth.",
                          @"Symulacja dostępu nadzorowanego może wyłączyć logowanie systemowe w AppAuth.");
        }, ^BOOL(PTConfig *c){ return c.accGuidedAccessEnabled; }, ^(PTConfig *c, BOOL v){ c.accGuidedAccessEnabled = v; }, nil),
        pt_make_row(@"Switch Control", PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.accSwitchControlRunning; }, ^(PTConfig *c, BOOL v){ c.accSwitchControlRunning = v; }, nil),
        pt_make_row(@"Shake to Undo", PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.accShakeToUndoEnabled; }, ^(PTConfig *c, BOOL v){ c.accShakeToUndoEnabled = v; }, nil),
        pt_make_row(@"AssistiveTouch", PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.accAssistiveTouchRunning; }, ^(PTConfig *c, BOOL v){ c.accAssistiveTouchRunning = v; }, nil),
        pt_make_row(@"Differentiate Without Color", PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.accDifferentiateWithoutColor; }, ^(PTConfig *c, BOOL v){ c.accDifferentiateWithoutColor = v; }, nil),
        pt_make_row(PTL(@"Dynamic Type Size", @"Rozmiar Dynamic Type"), PTRowKindAction, ^NSString *(PTConfig *c){ return c.accContentSizeCategory; }, nil, nil, ^(PTSettingsViewController *unused, PTConfig *c) {
            (void)unused;
            UIAlertController *al = [UIAlertController alertControllerWithTitle:PTL(@"Dynamic Type Size", @"Rozmiar Dynamic Type")
                message:PTL(@"Enter UIContentSizeCategory (e.g. UICTContentSizeCategoryL, UICTContentSizeCategoryM, UICTContentSizeCategoryXL)",
                            @"Wprowadź UIContentSizeCategory (np. UICTContentSizeCategoryL, UICTContentSizeCategoryM, UICTContentSizeCategoryXL)")
                preferredStyle:UIAlertControllerStyleAlert];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.text = c.accContentSizeCategory; }];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Save", @"Zapisz") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                (void)a;
                c.accContentSizeCategory = al.textFields.firstObject.text ?: @"UICTContentSizeCategoryL";
                [c saveToContainerDisk:nil];
                [weakSub.tableView reloadData];
            }]];
            [weakSub presentViewController:al animated:YES completion:nil];
        })
    ];
    [self.navigationController pushViewController:sub animated:YES];
}

- (void)pushSensorsDetails {
    PTSubToggleListViewController *sub = [[PTSubToggleListViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    sub.title = PTL(@"Sensor Availability", @"Dostępność Sensorów");
    sub.listStyle = PTListFlags;
    __weak typeof(sub) weakSub = sub;
    sub.items = @[
        pt_make_row(PTL(@"Accelerometer (CoreMotion)", @"Akcelerometr (CoreMotion)"), PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.sensorAccelerometerAvailable; }, ^(PTConfig *c, BOOL v){ c.sensorAccelerometerAvailable = v; }, nil),
        pt_make_row(PTL(@"Gyroscope (CoreMotion)", @"Żyroskop (CoreMotion)"), PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.sensorGyroAvailable; }, ^(PTConfig *c, BOOL v){ c.sensorGyroAvailable = v; }, nil),
        pt_make_row(PTL(@"Magnetometer / Compass", @"Magnetometr / Kompas"), PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.sensorMagnetometerAvailable; }, ^(PTConfig *c, BOOL v){ c.sensorMagnetometerAvailable = v; }, nil),
        pt_make_row(PTL(@"DeviceMotion (IMU Fusion)", @"DeviceMotion (Fuzja IMU)"), PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.sensorDeviceMotionAvailable; }, ^(PTConfig *c, BOOL v){ c.sensorDeviceMotionAvailable = v; }, nil),
        pt_make_row(PTL(@"Barometer / Altimeter", @"Barometr / Wysokościomierz"), PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.sensorBarometerAvailable; }, ^(PTConfig *c, BOOL v){ c.sensorBarometerAvailable = v; }, nil),
        pt_make_row(PTL(@"Pedometer (CMPedometer)", @"Krokomierz (CMPedometer)"), PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.sensorPedometerAvailable; }, ^(PTConfig *c, BOOL v){ c.sensorPedometerAvailable = v; }, nil),
        pt_make_row(@"Heading (CLLocationManager)", PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.sensorHeadingAvailable; }, ^(PTConfig *c, BOOL v){ c.sensorHeadingAvailable = v; }, nil),
        pt_make_row(PTL(@"NFC Reader (CoreNFC)", @"Czytnik NFC (CoreNFC)"), PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.sensorNFCAvailable; }, ^(PTConfig *c, BOOL v){ c.sensorNFCAvailable = v; }, nil),
        pt_make_row(PTL(@"Block IMU Sample Updates", @"Blokuj odczyty próbek IMU"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Blocks startAccelerometer/GyroUpdates", @"Blokuje startAccelerometer/GyroUpdates");
        }, ^BOOL(PTConfig *c){ return c.blockMotionSensorDataUpdates; }, ^(PTConfig *c, BOOL v){ c.blockMotionSensorDataUpdates = v; }, nil),
        pt_make_row(PTL(@"Biometry Sensor (LAContext)", @"Sensor Biometrii (LAContext)"), PTRowKindAction, ^NSString *(PTConfig *c){
            return (c.sensorBiometryType == 2) ? @"Face ID" : ((c.sensorBiometryType == 1) ? @"Touch ID" : PTL(@"None", @"Brak (None)"));
        }, nil, nil, ^(PTSettingsViewController *unused, PTConfig *c) {
            (void)unused;
            UIAlertController *sh = [UIAlertController alertControllerWithTitle:PTL(@"Biometry Type", @"Typ Biometrii") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
            [sh addAction:[UIAlertAction actionWithTitle:@"Face ID" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.sensorBiometryType = 2; [c saveToContainerDisk:nil]; [weakSub.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:@"Touch ID" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.sensorBiometryType = 1; [c saveToContainerDisk:nil]; [weakSub.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"None", @"Brak (None)") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.sensorBiometryType = 0; [c saveToContainerDisk:nil]; [weakSub.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            pt_present_options(weakSub, sh);
        })
    ];
    [self.navigationController pushViewController:sub animated:YES];
}

#pragma mark - Budowa pełnego drzewa opcji (31+6 parametrów + 12+2 izolacji + Import/Eksport)

- (void)rebuildSectionsModel {
    NSMutableArray<PTSettingSection *> *all = [NSMutableArray array];

    // SEKCJA 0: STATUS KONTENERA, GŁÓWNY PRZEŁĄCZNIK I JĘZYK INTERFEJSU
    PTSettingSection *sec0 = [[PTSettingSection alloc] init];
    sec0.headerTitle = PTL(@"Container Panel", @"Panel kontenera");
    sec0.footerTitle = [NSString stringWithFormat:
        PTL(@"Container config file:\n%@\n\nStealth UI trigger: double-tap with 3 fingers or shake the device.",
            @"Plik ustawień kontenera:\n%@\n\nSkryty wyzwalacz UI: stuknij dwukrotnie 3 palcami lub potrząśnij telefonem."),
        [PTConfig configFilePath]];
    sec0.rows = @[
        pt_make_row(PTL(@"Create New Coherent Profile", @"Utwórz nowy spójny profil"), PTRowKindAction, ^NSString *(PTConfig *c) {
            return c.profileSummary;
        }, nil, nil, ^(PTSettingsViewController *vc, PTConfig *c) {
            (void)c;
            [vc previewNewProfile];
        }),
        pt_make_row(PTL(@"Enable Privacy Toolkit", @"Aktywuj Privacy Toolkit"), PTRowKindToggleOnly, ^NSString *(PTConfig *c) {
            if (![c isCurrentContainer]) {
                return PTLCfg(c,
                              @"Guest container path not verified. Saving and reset are locked.",
                              @"Nie rozpoznano katalogu gościa. Zapis i reset są zablokowane.");
            }
            return [NSString stringWithFormat:PTLCfg(c, @"Container: %@ | %@", @"Kontener: %@ | %@"),
                    c.guestID,
                    PTIsJITEnabled() ? PTLCfg(c, @"JIT Mode", @"Tryb JIT") : PTLCfg(c, @"JIT-less Mode", @"Tryb JIT-less")];
        }, ^BOOL(PTConfig *c){ return c.tweakEnabled; }, ^(PTConfig *c, BOOL v){ c.tweakEnabled = v; }, nil),
        pt_make_row(PTL(@"Show Floating PT Button", @"Pokaż pływający przycisk PT"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Can be hidden while keeping the 3-finger gesture", @"Można ukryć i używać gestu 3 palców");
        }, ^BOOL(PTConfig *c){ return c.showFloatingButton; }, ^(PTConfig *c, BOOL v){ c.showFloatingButton = v; }, nil),
        pt_make_row(PTL(@"Open by Shaking Device", @"Otwieraj przez potrząśnięcie (Shake)"), PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.enableShakeTrigger; }, ^(PTConfig *c, BOOL v){ c.enableShakeTrigger = v; }, nil),
        pt_make_row(PTL(@"Open with 3-Finger Double Tap", @"Otwieraj dwuklikiem 3 palcami"), PTRowKindToggleOnly, nil, ^BOOL(PTConfig *c){ return c.enableThreeFingerTapTrigger; }, ^(PTConfig *c, BOOL v){ c.enableThreeFingerTapTrigger = v; }, nil),
        pt_make_row(PTL(@"Interface Language", @"Język interfejsu"), PTRowKindAction, ^NSString *(PTConfig *c){
            return (c.uiLanguage == PTUILanguagePolish) ? @"Polski" : PTL(@"English (Default)", @"English (Domyślny)");
        }, nil, nil, ^(PTSettingsViewController *vc, PTConfig *c){
            (void)c;
            [vc presentLanguagePicker];
        })
    ];
    [all addObject:sec0];

    // SEKCJA 1: SPRZĘT, SYSTEM, DYSK, RAM, CPU
    PTSettingSection *sec1 = [[PTSettingSection alloc] init];
    sec1.headerTitle = PTL(@"Device & System", @"Urządzenie i system");
    sec1.footerTitle = PTL(@"Tap any row to enter a custom parameter value.",
                           @"Dotknij dowolnego wiersza, aby wprowadzić własną wartość parametru.");
    sec1.rows = @[
        pt_make_row(PTL(@"Phone Model", @"Model telefonu"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c) {
            return [NSString stringWithFormat:PTLCfg(c, @"%@ | Board: %@ | Family: %@", @"%@ | Board: %@ | Rodzina: %@"),
                    c.deviceMachine, c.deviceBoardModel, c.deviceModelFamily];
        }, ^BOOL(PTConfig *c){ return c.spoofDeviceModel; }, ^(PTConfig *c, BOOL v){ c.spoofDeviceModel = v; }, ^(PTSettingsViewController *vc, PTConfig *c) {
            UIAlertController *al = [UIAlertController alertControllerWithTitle:PTL(@"Phone Model", @"Model telefonu")
                message:PTL(@"Set hw.machine (e.g. iPhone17,1), hw.model (e.g. D93AP), and UIDevice.model family",
                            @"Ustaw hw.machine (np. iPhone17,1), hw.model (np. D93AP) oraz rodzinę UIDevice.model")
                preferredStyle:UIAlertControllerStyleAlert];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = PTL(@"hw.machine (e.g. iPhone17,1)", @"hw.machine (np. iPhone17,1)"); tf.text = c.deviceMachine; }];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = PTL(@"hw.model (e.g. D93AP)", @"hw.model (np. D93AP)"); tf.text = c.deviceBoardModel; }];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = @"UIDevice.model (iPhone)"; tf.text = c.deviceModelFamily; }];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Save", @"Zapisz") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
                (void)a;
                const PTDevice *model = pt_device_for_machine(al.textFields[0].text.UTF8String);
                if (model && ![c.deviceMachine isEqual:al.textFields[0].text]) {
                    [c applyHardwarePresetNamed:@(model->key)];
                    [c saveToContainerDisk:nil];
                    [vc.tableView reloadData];
                    return;
                }
                if (al.textFields[0].text.length > 0) c.deviceMachine = al.textFields[0].text;
                if (al.textFields[1].text.length > 0) c.deviceBoardModel = al.textFields[1].text;
                if (al.textFields[2].text.length > 0) c.deviceModelFamily = al.textFields[2].text;
                [c saveToContainerDisk:nil];
                [vc.tableView reloadData];
            }]];
            [vc presentViewController:al animated:YES completion:nil];
        }),

        pt_make_row(PTL(@"Metal GPU (Model Matched)", @"GPU Metal (Spójność z modelem)"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){ return c.metalGPUName; },
                    ^BOOL(PTConfig *c){ return c.spoofMetalGPU; }, ^(PTConfig *c, BOOL v){ c.spoofMetalGPU = v; },
                    ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"Metal GPU Name", @"Nazwa GPU Metal")
                         message:PTL(@"MTLDevice.name (e.g. Apple A18 Pro GPU, Apple A16 GPU)", @"MTLDevice.name (np. Apple A18 Pro GPU, Apple A16 GPU)")
                    initialValue:c.metalGPUName keyboardType:UIKeyboardTypeDefault
                         onApply:^(NSString *v){ if (v.length) c.metalGPUName = v; }];
        }),

        pt_make_row(PTL(@"iOS Version + Darwin Kernel", @"Wersja iOS + Jądro Darwin"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c) {
            return [NSString stringWithFormat:@"iOS %@ | Darwin %@", c.iosVersion, c.darwinKernelRelease];
        }, ^BOOL(PTConfig *c){ return c.spoofIOSVersion; }, ^(PTConfig *c, BOOL v){ c.spoofIOSVersion = v; }, ^(PTSettingsViewController *vc, PTConfig *c) {
            UIAlertController *al = [UIAlertController alertControllerWithTitle:PTL(@"iOS Version & Darwin Kernel", @"Wersja iOS i Jądra Darwin")
                message:PTL(@"E.g. iOS 18.2 -> Darwin 24.2.0; iOS 17.6.1 -> Darwin 23.6.0", @"Np. iOS 18.2 -> Darwin 24.2.0; iOS 17.6.1 -> Darwin 23.6.0")
                preferredStyle:UIAlertControllerStyleAlert];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = PTL(@"iOS version (e.g. 18.2)", @"Wersja iOS (np. 18.2)"); tf.text = c.iosVersion; }];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = PTL(@"Darwin release (e.g. 24.2.0)", @"Darwin release (np. 24.2.0)"); tf.text = c.darwinKernelRelease; }];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Save", @"Zapisz") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
                (void)a;
                NSString *version = al.textFields[0].text;
                if (![c applyCatalogSystem:version]) {
                    if (pt_device_for_machine(c.deviceMachine.UTF8String)) {
                        [vc showToastAlert:PTL(@"Incompatible Version", @"Niedostępna wersja")
                                   message:PTL(@"Choose a compatible release via Presets → Choose Model, iOS & Storage.",
                                               @"Wybierz zgodny system przez Presety → Wybierz model, iOS i pamięć.")];
                        return;
                    }
                    if (version.length) c.iosVersion = version;
                    if (al.textFields[1].text.length) c.darwinKernelRelease = al.textFields[1].text;
                }
                [c saveToContainerDisk:nil];
                [vc.tableView reloadData];
            }]];
            [vc presentViewController:al animated:YES completion:nil];
        }),

        pt_make_row(PTL(@"iOS Build Number", @"Numer kompilacji iOS (Build)"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){ return c.iosBuildNumber; },
                    ^BOOL(PTConfig *c){ return c.spoofBuildNumber; }, ^(PTConfig *c, BOOL v){ c.spoofBuildNumber = v; },
                    ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"iOS Build Number", @"Numer kompilacji iOS")
                         message:PTL(@"kern.osversion / SystemVersion.plist (e.g. 22C152, 21G93)", @"kern.osversion / SystemVersion.plist (np. 22C152, 21G93)")
                    initialValue:c.iosBuildNumber keyboardType:UIKeyboardTypeASCIICapable
                         onApply:^(NSString *v){ if (v.length) c.iosBuildNumber = v; }];
        }),

        pt_make_row(PTL(@"Device Name", @"Nazwa urządzenia"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){ return c.deviceName; },
                    ^BOOL(PTConfig *c){ return c.spoofDeviceName; }, ^(PTConfig *c, BOOL v){ c.spoofDeviceName = v; },
                    ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"Device Name", @"Nazwa urządzenia")
                         message:@"UIDevice.name / gethostname / uname.nodename"
                    initialValue:c.deviceName keyboardType:UIKeyboardTypeDefault
                         onApply:^(NSString *v){ if (v.length) c.deviceName = v; }];
        }),

        pt_make_row(PTL(@"Total Storage Capacity", @"Pojemność pamięci masowej"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return [NSString stringWithFormat:@"%.2f GB (%llu B)", (double)c.diskTotalBytes / 1e9, c.diskTotalBytes];
        }, ^BOOL(PTConfig *c){ return c.spoofDiskTotal; }, ^(PTConfig *c, BOOL v){ c.spoofDiskTotal = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            NSString *initStr = [NSString stringWithFormat:@"%llu", c.diskTotalBytes];
            [vc promptSingleText:PTL(@"Total Disk Capacity (Bytes)", @"Całkowita pojemność dysku (Bajty)")
                         message:PTL(@"E.g. 128000000000 (128 GB), 256000000000 (256 GB), 512000000000 (512 GB)",
                                     @"Np. 128000000000 (128 GB), 256000000000 (256 GB), 512000000000 (512 GB)")
                    initialValue:initStr keyboardType:UIKeyboardTypeNumberPad onApply:^(NSString *v){
                unsigned long long parsed = strtoull(v.UTF8String, NULL, 10);
                if (parsed > 1000000000ULL) c.diskTotalBytes = (uint64_t)parsed;
            }];
        }),

        pt_make_row(PTL(@"Available Disk Space", @"Dostępne miejsce na dysku"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return [NSString stringWithFormat:@"%.2f GB (%llu B)", (double)c.diskFreeBytes / 1e9, c.diskFreeBytes];
        }, ^BOOL(PTConfig *c){ return c.spoofDiskFree; }, ^(PTConfig *c, BOOL v){ c.spoofDiskFree = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            NSString *initStr = [NSString stringWithFormat:@"%llu", c.diskFreeBytes];
            [vc promptSingleText:PTL(@"Free Disk Space (Bytes)", @"Wolne miejsce na dysku (Bajty)")
                         message:PTL(@"Enter exact byte count (statfs / NSFileManager / NSURLVolume)",
                                     @"Wprowadź dokładną liczbę bajtów (statfs / NSFileManager / NSURLVolume)")
                    initialValue:initStr keyboardType:UIKeyboardTypeNumberPad onApply:^(NSString *v){
                unsigned long long parsed = strtoull(v.UTF8String, NULL, 10);
                if (parsed > 0) c.diskFreeBytes = (uint64_t)parsed;
            }];
        }),

        pt_make_row(PTL(@"RAM Memory", @"Pamięć RAM"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return [NSString stringWithFormat:@"%.2f GiB (%llu B)", (double)c.ramBytes / (1024.0 * 1024.0 * 1024.0), c.ramBytes];
        }, ^BOOL(PTConfig *c){ return c.spoofRAM; }, ^(PTConfig *c, BOOL v){ c.spoofRAM = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            NSString *initStr = [NSString stringWithFormat:@"%llu", c.ramBytes];
            [vc promptSingleText:PTL(@"Physical RAM (Bytes)", @"Pamięć RAM (Bajty)")
                         message:@"4GiB = 4294967296 | 6GiB = 6442450944 | 8GiB = 8589934592"
                    initialValue:initStr keyboardType:UIKeyboardTypeNumberPad onApply:^(NSString *v){
                unsigned long long parsed = strtoull(v.UTF8String, NULL, 10);
                if (parsed >= 1073741824ULL) c.ramBytes = (uint64_t)parsed;
            }];
        }),

        pt_make_row(PTL(@"CPU Core Count", @"Liczba rdzeni CPU"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return [NSString stringWithFormat:PTLCfg(c, @"%ld cores (NSProcessInfo / sysctl / host_info)", @"%ld rdzeni (NSProcessInfo / sysctl / host_info)"), (long)c.cpuCores];
        }, ^BOOL(PTConfig *c){ return c.spoofCPUCores; }, ^(PTConfig *c, BOOL v){ c.spoofCPUCores = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"CPU Core Count", @"Liczba rdzeni CPU")
                         message:PTL(@"Typically 6 for Apple A11–A19", @"Typowo 6 dla Apple A11-A18")
                    initialValue:[NSString stringWithFormat:@"%ld", (long)c.cpuCores]
                    keyboardType:UIKeyboardTypeNumberPad onApply:^(NSString *v){
                NSInteger cores = [v integerValue];
                if (cores >= 1 && cores <= 64) c.cpuCores = cores;
            }];
        })
    ];
    [all addObject:sec1];

    // SEKCJA 2: SENSORY, UPTIME, TIMESTAMPS, TERMIKA, BATERIA
    PTSettingSection *sec2 = [[PTSettingSection alloc] init];
    sec2.headerTitle = PTL(@"Sensors, Uptime & Battery", @"Sensory, czas pracy i bateria");
    sec2.rows = @[
        pt_make_row(PTL(@"Sensor Availability", @"Dostępność sensorów"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Tap to configure 10 sensors and biometry ->", @"Dotknij, aby skonfigurować 10 sensorów i biometrię ->");
        }, ^BOOL(PTConfig *c){ return c.spoofSensors; }, ^(PTConfig *c, BOOL v){ c.spoofSensors = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            (void)c; [vc pushSensorsDetails];
        }),

        pt_make_row(PTL(@"System Uptime (kern.boottime)", @"Uptime systemu (kern.boottime)"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return [NSString stringWithFormat:PTLCfg(c, @"Current: %.0f s (%.1f hrs)", @"Bieżący: %.0f s (%.1f godz.)"),
                    [c currentSpoofedUptime], [c currentSpoofedUptime] / 3600.0];
        }, ^BOOL(PTConfig *c){ return c.spoofUptime; }, ^(PTConfig *c, BOOL v){ c.spoofUptime = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"Base Uptime (Seconds)", @"Bazowy Uptime (w sekundach)")
                         message:PTL(@"E.g. 36000 = 10 hours since boot", @"Np. 36000 = 10 godzin pracy od rozruchu")
                    initialValue:[NSString stringWithFormat:@"%.0f", c.customUptimeBaseSeconds]
                    keyboardType:UIKeyboardTypeNumberPad onApply:^(NSString *v){
                double s = [v doubleValue];
                if (s >= 60.0) c.customUptimeBaseSeconds = s;
            }];
        }),

        pt_make_row(PTL(@"Hook clock_gettime(UPTIME_RAW)", @"Hookuj clock_gettime(UPTIME_RAW)"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            return PTLCfg(c,
                          @"Optional (mach_absolute_time stays untouched for kernel timer safety)",
                          @"Opcjonalne (mach_absolute_time pozostaje nietknięty dla bezpieczeństwa timerów jądra)");
        }, ^BOOL(PTConfig *c){ return c.hookClockGettimeUptime; }, ^(PTConfig *c, BOOL v){ c.hookClockGettimeUptime = v; }, nil),

        pt_make_row(PTL(@"File Timestamps", @"Znaczniki czasowe plików"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            NSDate *d = [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)c.fileTimestampEpoch];
            return [NSString stringWithFormat:@"Epoch: %lld (%@)", (long long)c.fileTimestampEpoch, d];
        }, ^BOOL(PTConfig *c){ return c.spoofFileTimestamps; }, ^(PTConfig *c, BOOL v){ c.spoofFileTimestamps = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"SystemVersion.plist Base Date", @"Data bazowa SystemVersion.plist")
                         message:PTL(@"Unix Epoch in seconds. Other system file dates preserve relative offsets.",
                                     @"Unix Epoch w sekundach. Pozostałe daty zachowują odstępy.")
                    initialValue:[NSString stringWithFormat:@"%lld", (long long)c.fileTimestampEpoch]
                    keyboardType:UIKeyboardTypeNumberPad onApply:^(NSString *v){
                long long ep = strtoll(v.UTF8String, NULL, 10);
                if (ep > 946684800LL && ep <= NSDate.date.timeIntervalSince1970) c.fileTimestampEpoch = (int64_t)ep;
            }];
        }),

        pt_make_row(PTL(@"Outside-Container Paths Only", @"Tylko ścieżki spoza kontenera"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Protects mtime of local SQLite databases inside the container", @"Chroni mtime lokalnych baz SQLite wewnątrz kontenera");
        }, ^BOOL(PTConfig *c){ return c.spoofSystemPathsTimestampsOnly; }, ^(PTConfig *c, BOOL v){ c.spoofSystemPathsTimestampsOnly = v; }, nil),

        pt_make_row(PTL(@"Thermal State", @"Stan termiczny"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            NSArray *names = @[@"0: Nominal", @"1: Fair", @"2: Serious", @"3: Critical"];
            return (c.thermalState >= 0 && c.thermalState < 4) ? names[(NSUInteger)c.thermalState] : @"0: Nominal";
        }, ^BOOL(PTConfig *c){ return c.spoofThermalState; }, ^(PTConfig *c, BOOL v){ c.spoofThermalState = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            UIAlertController *sh = [UIAlertController alertControllerWithTitle:PTL(@"Thermal State (NSProcessInfo)", @"Stan termiczny (NSProcessInfo)") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
            NSArray *opts = @[@"Nominal (0)", @"Fair (1)", @"Serious (2)", @"Critical (3)"];
            for (NSInteger i = 0; i < 4; i++) {
                [sh addAction:[UIAlertAction actionWithTitle:opts[(NSUInteger)i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.thermalState = i; [c saveToContainerDisk:nil]; [vc.tableView reloadData]; }]];
            }
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            pt_present_options(vc, sh);
        }),

        pt_make_row(PTL(@"Battery Level", @"Poziom baterii"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return (c.batteryLevel < 0)
                ? PTLCfg(c, @"-1.0 (Unknown)", @"-1.0 (Nieznany)")
                : [NSString stringWithFormat:@"%.0f%% (%.2f)", c.batteryLevel * 100.0f, c.batteryLevel];
        }, ^BOOL(PTConfig *c){ return c.spoofBatteryLevel; }, ^(PTConfig *c, BOOL v){ c.spoofBatteryLevel = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"Battery Level (0.00 to 1.00 or -1.0)", @"Poziom baterii (0.00 do 1.00 lub -1.0)")
                         message:PTL(@"E.g. 0.85 for 85% or -1.0 for Unknown", @"Np. 0.85 dla 85% lub -1.0 dla Unknown")
                    initialValue:[NSString stringWithFormat:@"%.2f", c.batteryLevel]
                    keyboardType:UIKeyboardTypeNumbersAndPunctuation onApply:^(NSString *v){
                float f = [v floatValue];
                if (f < 0.0f) c.batteryLevel = -1.0f;
                else if (f <= 1.0f) c.batteryLevel = f;
                else if (f <= 100.0f) c.batteryLevel = f / 100.0f;
            }];
        }),

        pt_make_row(PTL(@"Battery Charging State", @"Stan ładowania"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            NSArray *names = @[@"0: Unknown", @"1: Unplugged", @"2: Charging", @"3: Full"];
            return (c.batteryState >= 0 && c.batteryState < 4) ? names[(NSUInteger)c.batteryState] : @"1: Unplugged";
        }, ^BOOL(PTConfig *c){ return c.spoofBatteryState; }, ^(PTConfig *c, BOOL v){ c.spoofBatteryState = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            UIAlertController *sh = [UIAlertController alertControllerWithTitle:PTL(@"Charging State (UIDeviceBatteryState)", @"Stan ładowania (UIDeviceBatteryState)") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
            NSArray *opts = @[@"Unknown (0)", @"Unplugged (1)", @"Charging (2)", @"Full (3)"];
            for (NSInteger i = 0; i < 4; i++) {
                [sh addAction:[UIAlertAction actionWithTitle:opts[(NSUInteger)i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.batteryState = i; [c saveToContainerDisk:nil]; [vc.tableView reloadData]; }]];
            }
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            pt_present_options(vc, sh);
        })
    ];
    [all addObject:sec2];

    // SEKCJA 3: EKRAN, DOSTĘPNOŚĆ, DARK MODE
    PTSettingSection *sec3 = [[PTSettingSection alloc] init];
    sec3.headerTitle = PTL(@"Display & Accessibility", @"Ekran i dostępność");
    sec3.rows = @[
        pt_make_row(PTL(@"Screen Resolution", @"Rozdzielczość ekranu"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return [NSString stringWithFormat:@"%.0f x %.0f px @ %.1fx", c.screenNativeWidthPx, c.screenNativeHeightPx, c.screenScale];
        }, ^BOOL(PTConfig *c){ return c.spoofScreenResolution; }, ^(PTConfig *c, BOOL v){ c.spoofScreenResolution = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            UIAlertController *al = [UIAlertController alertControllerWithTitle:PTL(@"Native Resolution (px) & Scale", @"Rozdzielczość natywna (px) i skala")
                message:PTL(@"E.g. 1179 x 2556 @ 3.0 (iPhone 15/16) or 1290 x 2796 @ 3.0 (Pro Max)",
                            @"Np. 1179 x 2556 @ 3.0 (iPhone 15/16) lub 1290 x 2796 @ 3.0 (Pro Max)")
                preferredStyle:UIAlertControllerStyleAlert];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = PTL(@"Width px", @"Szerokość px"); tf.text = [NSString stringWithFormat:@"%.0f", c.screenNativeWidthPx]; tf.keyboardType = UIKeyboardTypeNumberPad; }];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = PTL(@"Height px", @"Wysokość px"); tf.text = [NSString stringWithFormat:@"%.0f", c.screenNativeHeightPx]; tf.keyboardType = UIKeyboardTypeNumberPad; }];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = PTL(@"Scale (2.0 or 3.0)", @"Skala (2.0 lub 3.0)"); tf.text = [NSString stringWithFormat:@"%.1f", c.screenScale]; tf.keyboardType = UIKeyboardTypeDecimalPad; }];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Save", @"Zapisz") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
                (void)a;
                double w = [al.textFields[0].text doubleValue];
                double h = [al.textFields[1].text doubleValue];
                double sc = [al.textFields[2].text doubleValue];
                if (w >= 320.0) c.screenNativeWidthPx = w;
                if (h >= 480.0) c.screenNativeHeightPx = h;
                if (sc >= 1.0 && sc <= 4.0) c.screenScale = sc;
                [c saveToContainerDisk:nil];
                [vc.tableView reloadData];
            }]];
            [vc presentViewController:al animated:YES completion:nil];
        }),

        pt_make_row(PTL(@"Also Override Logical UIScreen.bounds", @"Nadpisuj też logiczne UIScreen.bounds"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Note: may resize or center the guest app UI layout", @"Uwaga: może przeskalować layout UI aplikacji");
        }, ^BOOL(PTConfig *c){ return c.spoofLogicalScreenBounds; }, ^(PTConfig *c, BOOL v){ c.spoofLogicalScreenBounds = v; }, nil),

        pt_make_row(PTL(@"Refresh Rate", @"Częstotliwość odświeżania"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return [NSString stringWithFormat:@"%ld Hz", (long)c.maximumFramesPerSecond];
        }, ^BOOL(PTConfig *c){ return c.spoofRefreshRate; }, ^(PTConfig *c, BOOL v){ c.spoofRefreshRate = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"Display Refresh Rate (Hz)", @"Odświeżanie ekranu (Hz)")
                         message:@"60 / 120 (ProMotion)"
                    initialValue:[NSString stringWithFormat:@"%ld", (long)c.maximumFramesPerSecond]
                    keyboardType:UIKeyboardTypeNumberPad onApply:^(NSString *v){
                NSInteger fps = [v integerValue];
                if (fps >= 30 && fps <= 240) c.maximumFramesPerSecond = fps;
            }];
        }),

        pt_make_row(PTL(@"Accessibility Settings (14 Flags)", @"Ustawienia dostępności (14 flag)"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Tap to edit 13 toggles + Dynamic Type ->", @"Dotknij, aby edytować 13 przełączników + Dynamic Type ->");
        }, ^BOOL(PTConfig *c){ return c.spoofAccessibility; }, ^(PTConfig *c, BOOL v){ c.spoofAccessibility = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            (void)c; [vc pushAccessibilityDetails];
        }),

        pt_make_row(PTL(@"Dark Mode (Interface Style)", @"Dark Mode (Styl interfejsu)"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return (c.userInterfaceStyle == 2) ? PTLCfg(c, @"Dark", @"Dark (Ciemny)") : PTLCfg(c, @"Light", @"Light (Jasny)");
        }, ^BOOL(PTConfig *c){ return c.spoofDarkMode; }, ^(PTConfig *c, BOOL v){ c.spoofDarkMode = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            UIAlertController *sh = [UIAlertController alertControllerWithTitle:PTL(@"Appearance Style (UITraitCollection + WebKit CSS)", @"Tryb wyglądu (UITraitCollection + WebKit CSS)") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
            [sh addAction:[UIAlertAction actionWithTitle:@"Dark Mode (2)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.userInterfaceStyle = 2; [c saveToContainerDisk:nil]; [vc.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:@"Light Mode (1)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.userInterfaceStyle = 1; [c saveToContainerDisk:nil]; [vc.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            pt_present_options(vc, sh);
        }),

        pt_make_row(PTL(@"Screen Brightness & Audio Volume", @"Jasność ekranu i głośność audio"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return [NSString stringWithFormat:PTLCfg(c, @"Brightness: %.2f | Volume: %.2f | isCaptured: NO", @"Jasność: %.2f | Głośność: %.2f | isCaptured: NO"),
                    c.customScreenBrightness, c.customAudioOutputVolume];
        }, ^BOOL(PTConfig *c){ return c.spoofBrightnessAndAudio; }, ^(PTConfig *c, BOOL v){ c.spoofBrightnessAndAudio = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            UIAlertController *al = [UIAlertController alertControllerWithTitle:PTL(@"Brightness & Volume (0.00 - 1.00)", @"Jasność i Głośność (0.00 - 1.00)")
                message:PTL(@"Eliminates float-precision correlation across apps", @"Eliminuje korelację float pomiędzy aplikacjami")
                preferredStyle:UIAlertControllerStyleAlert];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = PTL(@"Brightness (0.0 - 1.0)", @"Jasność (0.0 - 1.0)"); tf.text = [NSString stringWithFormat:@"%.2f", c.customScreenBrightness]; }];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = PTL(@"Volume (0.0 - 1.0)", @"Głośność (0.0 - 1.0)"); tf.text = [NSString stringWithFormat:@"%.2f", c.customAudioOutputVolume]; }];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Save", @"Zapisz") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
                (void)a;
                c.customScreenBrightness = MIN(1.0f, MAX(0.0f, [al.textFields[0].text floatValue]));
                c.customAudioOutputVolume = MIN(1.0f, MAX(0.0f, [al.textFields[1].text floatValue]));
                [c saveToContainerDisk:nil];
                [vc.tableView reloadData];
            }]];
            [vc presentViewController:al animated:YES completion:nil];
        })
    ];
    [all addObject:sec3];

    // SEKCJA 4: JĘZYKI, REGION, LOCALE, STREFA CZASOWA, KALENDARZ, JEDNOSTKI, KLAWIATURY
    PTSettingSection *sec4 = [[PTSettingSection alloc] init];
    sec4.headerTitle = PTL(@"Region, Time & Keyboards", @"Region, czas i klawiatury");
    sec4.rows = @[
        pt_make_row(PTL(@"Preferred Languages", @"Lista preferowanych języków"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return [c.preferredLanguages componentsJoinedByString:@", "];
        }, ^BOOL(PTConfig *c){ return c.spoofPreferredLanguages; }, ^(PTConfig *c, BOOL v){ c.spoofPreferredLanguages = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"Preferred Languages (comma-separated)", @"Preferowane języki (oddzielone przecinkiem)")
                         message:PTL(@"E.g. pl-PL, en-US or en-US, de-DE", @"Np. pl-PL, en-US lub en-US, de-DE")
                    initialValue:[c.preferredLanguages componentsJoinedByString:@", "]
                    keyboardType:UIKeyboardTypeASCIICapable onApply:^(NSString *v){
                NSMutableArray *arr = [NSMutableArray array];
                for (NSString *part in [v componentsSeparatedByString:@","]) {
                    NSString *t = [part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                    if (t.length > 0) [arr addObject:t];
                }
                if (arr.count > 0) c.preferredLanguages = arr;
            }];
        }),

        pt_make_row(@"Region", PTRowKindToggleOnly, ^NSString *(PTConfig *c){ return PTLCfg(c, @"Poland (PL)", @"Polska (PL)"); },
                    ^BOOL(PTConfig *c){ return c.spoofRegion; }, ^(PTConfig *c, BOOL v){ c.spoofRegion = v; }, nil),

        pt_make_row(@"Locale", PTRowKindToggleOnly, ^NSString *(PTConfig *c){ return c.localeIdentifier; },
                    ^BOOL(PTConfig *c){ return c.spoofLocale; }, ^(PTConfig *c, BOOL v){ c.spoofLocale = v; }, nil),

        pt_make_row(PTL(@"Time Zone", @"Strefa czasowa"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){ return c.timeZoneIdentifier; },
                    ^BOOL(PTConfig *c){ return c.spoofTimeZone; }, ^(PTConfig *c, BOOL v){ c.spoofTimeZone = v; }, nil),

        pt_make_row(PTL(@"12/24-Hour Time Format", @"Format czasu 12/24 h"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return c.use24HourFormat
                ? PTLCfg(c, @"24-hour format (24h)", @"Format 24-godzinny (24h)")
                : PTLCfg(c, @"12-hour format (12h AM/PM)", @"Format 12-godzinny (12h AM/PM)");
        }, ^BOOL(PTConfig *c){ return c.spoof24HourFormat; }, ^(PTConfig *c, BOOL v){ c.spoof24HourFormat = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            c.use24HourFormat = !c.use24HourFormat;
            [c saveToContainerDisk:nil];
            [vc.tableView reloadData];
        }),

        pt_make_row(PTL(@"Calendar", @"Kalendarz"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){ return c.calendarIdentifier; },
                    ^BOOL(PTConfig *c){ return c.spoofCalendar; }, ^(PTConfig *c, BOOL v){ c.spoofCalendar = v; },
                    ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"Calendar Identifier", @"Identyfikator Kalendarza")
                         message:@"gregorian, iso8601, japanese, buddhist, islamic, hebrew"
                    initialValue:c.calendarIdentifier keyboardType:UIKeyboardTypeASCIICapable
                         onApply:^(NSString *v){ if (v.length) c.calendarIdentifier = v; }];
        }),

        pt_make_row(PTL(@"Measurement System", @"System jednostek"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return [NSString stringWithFormat:@"%@ (usesMetric: %@)", c.measurementSystem, c.usesMetricSystem ? @"YES" : @"NO"];
        }, ^BOOL(PTConfig *c){ return c.spoofMeasurementSystem; }, ^(PTConfig *c, BOOL v){ c.spoofMeasurementSystem = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            UIAlertController *sh = [UIAlertController alertControllerWithTitle:PTL(@"Measurement System (NSLocale)", @"System jednostek (NSLocale)") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"Metric", @"Metric (Metryczny)") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.measurementSystem = @"Metric"; c.usesMetricSystem = YES; [c saveToContainerDisk:nil]; [vc.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:@"U.S. (Imperial US)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.measurementSystem = @"U.S."; c.usesMetricSystem = NO; [c saveToContainerDisk:nil]; [vc.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:@"U.K." style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.measurementSystem = @"U.K."; c.usesMetricSystem = NO; [c saveToContainerDisk:nil]; [vc.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            pt_present_options(vc, sh);
        }),

        pt_make_row(PTL(@"Active Keyboards", @"Lista aktywnych klawiatur"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return [c.activeKeyboards componentsJoinedByString:@", "];
        }, ^BOOL(PTConfig *c){ return c.spoofActiveKeyboards; }, ^(PTConfig *c, BOOL v){ c.spoofActiveKeyboards = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"Active Keyboards (comma-separated)", @"Aktywne klawiatury (oddzielone przecinkiem)")
                         message:PTL(@"E.g. pl_PL@sw=QWERTY-Polish;hw=Automatic, emoji@sw=Emoji", @"Np. pl_PL@sw=QWERTY-Polish;hw=Automatic, emoji@sw=Emoji")
                    initialValue:[c.activeKeyboards componentsJoinedByString:@", "]
                    keyboardType:UIKeyboardTypeASCIICapable onApply:^(NSString *v){
                NSMutableArray *arr = [NSMutableArray array];
                for (NSString *part in [v componentsSeparatedByString:@","]) {
                    NSString *t = [part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                    if (t.length > 0) [arr addObject:t];
                }
                if (arr.count > 0) c.activeKeyboards = arr;
            }];
        }),

        pt_make_row(PTL(@"Current Keyboard Language", @"Język aktualnej klawiatury"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){ return c.currentKeyboardLanguage; },
                    ^BOOL(PTConfig *c){ return c.spoofCurrentKeyboardLanguage; }, ^(PTConfig *c, BOOL v){ c.spoofCurrentKeyboardLanguage = v; },
                    ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"Current Keyboard Language", @"Język aktualnej klawiatury")
                         message:PTL(@"UITextInputMode.primaryLanguage (e.g. pl-PL, en-US)", @"UITextInputMode.primaryLanguage (np. pl-PL, en-US)")
                    initialValue:c.currentKeyboardLanguage keyboardType:UIKeyboardTypeASCIICapable
                         onApply:^(NSString *v){ if (v.length) c.currentKeyboardLanguage = v; }];
        })
    ];
    [all addObject:sec4];

    // SEKCJA 5: IDENTYFIKATORY, TELEFONIA, SIEĆ I STEALTH
    PTSettingSection *sec5 = [[PTSettingSection alloc] init];
    sec5.headerTitle = PTL(@"Identifiers & Network", @"Identyfikatory i sieć");
    sec5.rows = @[
        pt_make_row(@"IDFV (Identifier For Vendor)", PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){ return c.idfvString; },
                    ^BOOL(PTConfig *c){ return c.spoofIDFV; }, ^(PTConfig *c, BOOL v){ c.spoofIDFV = v; },
                    ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"Custom IDFV (UUID)", @"Własny IDFV (UUID)")
                         message:PTL(@"Clear the field or enter 'random' to generate a fresh UUID",
                                     @"Zostaw puste i wpisz 'random', aby wygenerować nowy UUID")
                    initialValue:c.idfvString keyboardType:UIKeyboardTypeASCIICapable onApply:^(NSString *v){
                if ([v.lowercaseString isEqualToString:@"random"] || v.length == 0) c.idfvString = [[NSUUID UUID] UUIDString];
                else if ([[NSUUID alloc] initWithUUIDString:v]) c.idfvString = v.uppercaseString;
            }];
        }),

        pt_make_row(@"IDFA + Tracking Status (ATT)", PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return [NSString stringWithFormat:@"%@ | ATT: %ld", c.idfaString, (long)c.attAuthorizationStatus];
        }, ^BOOL(PTConfig *c){ return c.spoofIDFA; }, ^(PTConfig *c, BOOL v){ c.spoofIDFA = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            UIAlertController *al = [UIAlertController alertControllerWithTitle:PTL(@"IDFA & ATT Status", @"IDFA & Status ATT")
                message:@"ATT: 0=NotDetermined, 1=Restricted, 2=Denied, 3=Authorized"
                preferredStyle:UIAlertControllerStyleAlert];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = PTL(@"UUID or zeroes", @"UUID lub zera"); tf.text = c.idfaString; }];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = PTL(@"ATT status (0-3)", @"Status ATT (0-3)"); tf.text = [NSString stringWithFormat:@"%ld", (long)c.attAuthorizationStatus]; tf.keyboardType = UIKeyboardTypeNumberPad; }];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Randomize UUID", @"Losuj UUID") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
                (void)a; c.idfaString = [[NSUUID UUID] UUIDString]; c.attAuthorizationStatus = 3; [c saveToContainerDisk:nil]; [vc.tableView reloadData];
            }]];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Zero Out (Denied)", @"Wyzeruj (Denied)") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
                (void)a; c.idfaString = @"00000000-0000-0000-0000-000000000000"; c.attAuthorizationStatus = 2; [c saveToContainerDisk:nil]; [vc.tableView reloadData];
            }]];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Save Custom", @"Zapisz własne") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
                (void)a;
                NSString *u = al.textFields[0].text ?: @"";
                if ([[NSUUID alloc] initWithUUIDString:u]) c.idfaString = u.uppercaseString;
                NSInteger st = [al.textFields[1].text integerValue];
                if (st >= 0 && st <= 3) c.attAuthorizationStatus = st;
                [c saveToContainerDisk:nil];
                [vc.tableView reloadData];
            }]];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            [vc presentViewController:al animated:YES completion:nil];
        }),

        pt_make_row(@"Firebase Installation ID (FID)", PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return [NSString stringWithFormat:@"FID: %@ | AppID: %@...", c.firebaseInstallationID, [c.firebaseAppInstanceID substringToIndex:MIN(8, c.firebaseAppInstanceID.length)]];
        }, ^BOOL(PTConfig *c){ return c.spoofFirebaseID; }, ^(PTConfig *c, BOOL v){ c.spoofFirebaseID = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            UIAlertController *al = [UIAlertController alertControllerWithTitle:@"Firebase Installation ID"
                message:PTL(@"22-character Base64URL FID and 32-character hex AppInstanceID", @"22-znakowy Base64URL FID oraz 32-znakowy hex AppInstanceID")
                preferredStyle:UIAlertControllerStyleAlert];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = PTL(@"22-char FID", @"22-znakowy FID"); tf.text = c.firebaseInstallationID; }];
            [al addTextFieldWithConfigurationHandler:^(UITextField *tf){ tf.placeholder = PTL(@"32-char hex AppInstanceID", @"32-znakowy hex AppInstanceID"); tf.text = c.firebaseAppInstanceID; }];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Generate Fresh Valid IDs", @"Generuj nowe poprawne") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
                (void)a;
                c.firebaseInstallationID = [PTConfig generateValidFirebaseFID];
                c.firebaseAppInstanceID = [PTConfig generateRandomHex:32];
                [c saveToContainerDisk:nil];
                [vc.tableView reloadData];
            }]];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Save Custom", @"Zapisz własne") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
                (void)a;
                if (al.textFields[0].text.length > 0) c.firebaseInstallationID = al.textFields[0].text;
                if (al.textFields[1].text.length > 0) c.firebaseAppInstanceID = al.textFields[1].text;
                [c saveToContainerDisk:nil];
                [vc.tableView reloadData];
            }]];
            [al addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            [vc presentViewController:al animated:YES completion:nil];
        }),

        pt_make_row(PTL(@"SIM Carrier & Network", @"Operator SIM i sieć"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return c.simSummary;
        }, ^BOOL(PTConfig *c){ return c.spoofCoreTelephony; }, ^(PTConfig *c, BOOL v){ c.spoofCoreTelephony = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            (void)c;
            PTSIMPicker *picker = [[PTSIMPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
            picker.settings = vc;
            [vc.navigationController pushViewController:picker animated:YES];
        }),

        pt_make_row(PTL(@"Hide VPN & Proxy Interfaces", @"Ukrywaj interfejsy VPN i Proxy"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Filters utun*/ipsec*/ppp* in getifaddrs and CFNetworkProxy", @"Filtruje utun*/ipsec*/ppp* w getifaddrs i CFNetworkProxy");
        }, ^BOOL(PTConfig *c){ return c.hideVPNAndProxyInterfaces; }, ^(PTConfig *c, BOOL v){ c.hideVPNAndProxyInterfaces = v; }, nil),

        pt_make_row(PTL(@"Local LAN IP Address (en0)", @"Lokalny adres IP LAN (en0)"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){ return c.customLocalLANIP; },
                    ^BOOL(PTConfig *c){ return c.spoofLocalLANIP; }, ^(PTConfig *c, BOOL v){ c.spoofLocalLANIP = v; },
                    ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"Local en0 IPv4", @"Lokalny IPv4 en0")
                         message:PTL(@"E.g. 192.168.1.105", @"Np. 192.168.1.105")
                    initialValue:c.customLocalLANIP keyboardType:UIKeyboardTypeNumbersAndPunctuation
                         onApply:^(NSString *v){ if (v.length) c.customLocalLANIP = v; }];
        }),

        pt_make_row(PTL(@"Block Wi-Fi SSID/BSSID Access", @"Blokuj odczyt Wi-Fi SSID/BSSID"), PTRowKindToggleOnly, nil,
                    ^BOOL(PTConfig *c){ return c.blockWiFiSSIDAccess; }, ^(PTConfig *c, BOOL v){ c.blockWiFiSSIDAccess = v; }, nil),

        pt_make_row(PTL(@"Stealth Mode (Hide LC & dylibs)", @"Stealth Mode (Ukryj LC i dyliby)"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Filters dyld images, LC/DYLD env vars, P_TRACED/ptrace, and embedded.mobileprovision", @"Filtruje obrazy dyld, zmienne LC/DYLD, P_TRACED/ptrace i embedded.mobileprovision");
        }, ^BOOL(PTConfig *c){ return c.enableStealthMode; }, ^(PTConfig *c, BOOL v){ c.enableStealthMode = v; }, nil),

        pt_make_row(PTL(@"Block DeviceCheck & AppAttest", @"Blokuj DeviceCheck i AppAttest"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            return PTLCfg(c,
                          @"Returns DCErrorFeatureUnsupported (disable if a banking app or game requires AppAttest)",
                          @"Zwraca DCErrorFeatureUnsupported (wyłącz jeśli bank/gra wymaga AppAttest)");
        }, ^BOOL(PTConfig *c){ return c.blockDeviceCheckAndAppAttest; }, ^(PTConfig *c, BOOL v){ c.blockDeviceCheckAndAppAttest = v; }, nil)
    ];
    [all addObject:sec5];

    // SEKCJA 6: MODUŁY IZOLACJI DANYCH I CZYSZCZENIE KONTENERA
    PTSettingSection *sec6 = [[PTSettingSection alloc] init];
    sec6.headerTitle = PTL(@"Data Isolation", @"Izolacja danych");
    sec6.footerTitle = PTL(@"Isolates XPC stores (WKWebsiteDataStore, nsurlstoraged), App Groups, Keychain, and pasteboard channels that otherwise leak across LiveContainer instances.",
                           @"Izoluje magazyny XPC (WKWebsiteDataStore, nsurlstoraged), App Groups, Keychain i schowek, które domyślnie przeciekają pomiędzy kontenerami w LiveContainer.");
    sec6.rows = @[
        pt_make_row(PTL(@"Isolate NSUserDefaults Suites", @"Izolacja NSUserDefaults Suites"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Separates initWithSuiteName: and global CFPreferences keys", @"Separuje initWithSuiteName: oraz klucze globalne CFPreferences");
        }, ^BOOL(PTConfig *c){ return c.isolateUserDefaultsSuites; }, ^(PTConfig *c, BOOL v){ c.isolateUserDefaultsSuites = v; }, nil),

        pt_make_row(PTL(@"Keychain Namespace", @"Przestrzeń nazw Keychain"), PTRowKindToggleAndEdit, ^NSString *(PTConfig *c){
            return [NSString stringWithFormat:@"Namespace: [PT:%@:%@]", [PTConfig containerIdentifier], c.keychainNamespaceId];
        }, ^BOOL(PTConfig *c){ return c.isolateKeychainNamespace; }, ^(PTConfig *c, BOOL v){ c.isolateKeychainNamespace = v; }, ^(PTSettingsViewController *vc, PTConfig *c){
            [vc promptSingleText:PTL(@"Keychain Namespace Identifier", @"Identyfikator Namespace Keychain")
                         message:PTL(@"Changing this immediately gives the app an empty isolated Keychain view",
                                     @"Zmiana natychmiast daje aplikacji zupełnie czysty Keychain")
                    initialValue:c.keychainNamespaceId keyboardType:UIKeyboardTypeASCIICapable
                         onApply:^(NSString *v){ if (v.length && ![v containsString:@"/"] && ![v containsString:@"]"]) c.keychainNamespaceId = v; }];
        }),

        pt_make_row(PTL(@"WKWebsiteDataStore Isolation Mode", @"Tryb izolacji WKWebsiteDataStore"), PTRowKindAction, ^NSString *(PTConfig *c){
            if (c.webkitIsolationMode == PTWebKitIsolationModePersistentPerContainer) {
                return [NSString stringWithFormat:PTLCfg(c, @"Persistent per container (UUID: %@...)", @"Trwały per kontener (UUID: %@...)"),
                        [c.webkitDataStoreUUID substringToIndex:MIN(8, c.webkitDataStoreUUID.length)]];
            }
            if (c.webkitIsolationMode == PTWebKitIsolationModeEphemeralMemoryOnly) {
                return @"Ephemeral RAM-Only (Incognito WebKit)";
            }
            return PTLCfg(c, @"Disabled", @"Wyłączony");
        }, nil, nil, ^(PTSettingsViewController *vc, PTConfig *c){
            UIAlertController *sh = [UIAlertController alertControllerWithTitle:@"WKWebsiteDataStore (Cookies, LocalStorage, IndexedDB, Cache)" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"Persistent per container (iOS 17+ UUID / RAM fallback)", @"Trwały per kontener (iOS 17+ UUID / fallback RAM)") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.webkitIsolationMode = PTWebKitIsolationModePersistentPerContainer; [c saveToContainerDisk:nil]; [vc.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"Ephemeral (RAM only - clears on exit)", @"Ephemeral (Tylko RAM - czyści po zamknięciu)") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.webkitIsolationMode = PTWebKitIsolationModeEphemeralMemoryOnly; [c saveToContainerDisk:nil]; [vc.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"Generate New Random WebKit Store UUID", @"Nowy losowy UUID magazynu WebKit") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.webkitDataStoreUUID = [[NSUUID UUID] UUIDString]; [c saveToContainerDisk:nil]; [vc.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"Disabled", @"Wyłączony") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a){ (void)a; c.webkitIsolationMode = PTWebKitIsolationModeOff; [c saveToContainerDisk:nil]; [vc.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            pt_present_options(vc, sh);
        }),

        pt_make_row(PTL(@"Sync JS Fingerprint in WKWebView", @"Synchronizuj JS Fingerprint w WKWebView"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Injects WKUserScript (navigator, screen, Intl, prefers-color-scheme)", @"Wstrzykuje WKUserScript (navigator, screen, Intl, prefers-color-scheme)");
        }, ^BOOL(PTConfig *c){ return c.injectWebKitJSSpoofer; }, ^(PTConfig *c, BOOL v){ c.injectWebKitJSSpoofer = v; }, nil),

        pt_make_row(PTL(@"Private Safari Sign-In", @"Prywatne logowanie Safari"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            NSString *info = PTLCfg(c,
                                    @"Requests an ephemeral ASWebAuthenticationSession. Does not affect regular Safari tabs.",
                                    @"Prosi iOS o prywatną sesję ASWebAuthenticationSession. Nie dotyczy zwykłych okien Safari.");
            if (c.tweakEnabled && c.spoofAccessibility && c.accGuidedAccessEnabled) {
                info = PTLCfg(c,
                              @"Enabled Guided Access may block system sign-in sheets. Check PT accessibility flags.",
                              @"Włączony Guided Access może blokować logowanie systemowe. Sprawdź ustawienia dostępności PT.");
            }
            return [NSString stringWithFormat:@"%@\n%@", info, PTWebAuthStartStatus(c)];
        }, ^BOOL(PTConfig *c){ return c.privateWebAuthentication; }, ^(PTConfig *c, BOOL v){ c.privateWebAuthentication = v; }, nil),

        pt_make_row(PTL(@"Isolate HTTP Cookies", @"Izolacja Cookies HTTP"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"PTIsolatedHTTPCookieStorage in <Container>/Library/Cookies/", @"PTIsolatedHTTPCookieStorage w <Kontener>/Library/Cookies/");
        }, ^BOOL(PTConfig *c){ return c.isolateHTTPCookies; }, ^(PTConfig *c, BOOL v){ c.isolateHTTPCookies = v; }, nil),

        pt_make_row(PTL(@"Isolate HTTP Cache (NSURLCache)", @"Izolacja Cache HTTP (NSURLCache)"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Dedicated PTURLCache folder in <Container>/Library/Caches/", @"Dedykowany katalog PTURLCache w <Kontener>/Library/Caches/");
        }, ^BOOL(PTConfig *c){ return c.isolateHTTPURLCache; }, ^(PTConfig *c, BOOL v){ c.isolateHTTPURLCache = v; }, nil),

        pt_make_row(PTL(@"Isolate Documents, Caches & AppGroups", @"Izolacja Documents, Caches i AppGroups"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Redirects AppGroups and POSIX open/fopen/mkdir paths into the container", @"Przekierowuje AppGroups oraz ścieżki POSIX open/fopen/mkdir do kontenera");
        }, ^BOOL(PTConfig *c){ return c.isolateFilesystemAndAppGroups; }, ^(PTConfig *c, BOOL v){ c.isolateFilesystemAndAppGroups = v; }, nil),

        pt_make_row(PTL(@"Isolate Analytics SDK Identifiers", @"Izolacja identyfikatorów SDK analitycznych"), PTRowKindToggleOnly, ^NSString *(PTConfig *c){
            (void)c; return @"Firebase, AppsFlyer, Adjust, Meta, Amplitude, Mixpanel, Branch, Sentry";
        }, ^BOOL(PTConfig *c){ return c.isolateAnalyticsSDKIDs; }, ^(PTConfig *c, BOOL v){ c.isolateAnalyticsSDKIDs = v; }, nil),

        pt_make_row(PTL(@"Clipboard Isolation (UIPasteboard)", @"Izolacja schowka (UIPasteboard)"), PTRowKindAction, ^NSString *(PTConfig *c){
            if (c.pasteboardMode == PTPasteboardModeContainerIsolated) return PTLCfg(c, @"Virtual per-container clipboard (recommended)", @"Wirtualny schowek per kontener (zalecane)");
            if (c.pasteboardMode == PTPasteboardModeBlocked) return PTLCfg(c, @"Completely blocked (empty)", @"Całkowicie zablokowany (pusty)");
            return PTLCfg(c, @"System shared (no isolation)", @"Systemowy współdzielony (brak izolacji)");
        }, nil, nil, ^(PTSettingsViewController *vc, PTConfig *c){
            UIAlertController *sh = [UIAlertController alertControllerWithTitle:PTL(@"Clipboard Mode (UIPasteboard)", @"Tryb Schowka (UIPasteboard)") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"Isolated per container (no iOS paste prompts)", @"Izolowany per kontener (brak wyskakujących alertów iOS)") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.pasteboardMode = PTPasteboardModeContainerIsolated; [c saveToContainerDisk:nil]; [vc.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"Completely blocked", @"Całkowicie zablokowany") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){ (void)a; c.pasteboardMode = PTPasteboardModeBlocked; [c saveToContainerDisk:nil]; [vc.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"System shared (default)", @"Systemowy (domyślny)") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a){ (void)a; c.pasteboardMode = PTPasteboardModeSystemDefault; [c saveToContainerDisk:nil]; [vc.tableView reloadData]; }]];
            [sh addAction:[UIAlertAction actionWithTitle:PTL(@"Cancel", @"Anuluj") style:UIAlertActionStyleCancel handler:nil]];
            pt_present_options(vc, sh);
        }),

        pt_make_row(PTL(@"Clear HTTP Cookies + Cache + WebKit", @"Wyczyść Cookies HTTP + Cache + WebKit"), PTRowKindAction, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Removes HTTP cookies, NSURLCache, LocalStorage, IndexedDB, and WebKit caches", @"Usuwa ciasteczka HTTP, NSURLCache, LocalStorage, IndexedDB i Cache WebKit");
        }, nil, nil, ^(PTSettingsViewController *vc, PTConfig *c){
            (void)c;
            [PTIsolationManager clearIsolatedWebKitDataWithCompletion:^{
                [vc showToastAlert:PTL(@"Cleared", @"Wyczyszczono")
                           message:PTL(@"Finished clearing isolated stores for this container. Shared host WebKit data was left untouched.",
                                       @"Zakończono czyszczenie izolowanych magazynów tego kontenera. Współdzielony WebKit pozostał bez zmian.")];
            }];
        }),

        pt_make_row(PTL(@"Rotate & Clear All IDs and SDKs", @"Zrotuj i wyczyść wszystkie ID oraz SDK"), PTRowKindAction, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"New IDFV, FID, Keychain Namespace, WebKit UUID + SDK file cleanup", @"Nowy IDFV, FID, Keychain Namespace, WebKit UUID + kasowanie plików SDK");
        }, nil, nil, ^(PTSettingsViewController *vc, PTConfig *c){
            (void)c;
            if (![PTIsolationManager rotateAndPurgeAnalyticsSDKState]) {
                [vc showToastAlert:PTL(@"Reset Aborted", @"Przerwano reset")
                           message:PTL(@"Could not save settings for the active container.", @"Nie można zapisać ustawień aktywnego kontenera.")];
                return;
            }
            [vc.tableView reloadData];
            [vc showToastAlert:PTL(@"Identity Rotated", @"Zrotowano Tożsamość")
                       message:PTL(@"Generated a fresh IDFV, Firebase FID, Keychain namespace, and WebKit UUID, and removed local analytics SDK traces.",
                                   @"Wygenerowano nowe IDFV, Firebase FID, przestrzeń nazw Keychain i WebKit UUID oraz usunięto lokalne ślady SDK analitycznych.")];
        }),

        pt_make_row(PTL(@"Clear App Cache & tmp Directory", @"Wyczyść Cache aplikacji i katalog tmp"), PTRowKindAction, nil, nil, nil, ^(PTSettingsViewController *vc, PTConfig *c){
            (void)c;
            NSUInteger count = [PTIsolationManager purgeContainerAppCachesAndTemp];
            [vc showToastAlert:PTL(@"Cache Cleared", @"Wyczyszczono Cache")
                       message:[NSString stringWithFormat:PTL(@"Removed %lu items from container Library/Caches and tmp.",
                                                              @"Usunięto %lu elementów z Library/Caches oraz tmp kontenera."), (unsigned long)count]];
        })
    ];
    [all addObject:sec6];

    // SEKCJA 7: IMPORT I EKSPORT KONFIGURACJI JSON
    PTSettingSection *sec7 = [[PTSettingSection alloc] init];
    sec7.headerTitle = PTL(@"Import & Export", @"Import i eksport");
    sec7.rows = @[
        pt_make_row(PTL(@"Export Configuration File (.json)", @"Eksportuj plik konfiguracji (.json)"), PTRowKindAction, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Save to Files / Share via iOS share sheet", @"Zapisz w Plikach / Udostępnij przez arkusz systemowy iOS");
        }, nil, nil, ^(PTSettingsViewController *vc, PTConfig *c){
            (void)c; [vc exportConfigurationFile];
        }),
        pt_make_row(PTL(@"Import Configuration File (.json)", @"Importuj plik konfiguracji (.json)"), PTRowKindAction, ^NSString *(PTConfig *c){
            return PTLCfg(c, @"Pick a JSON file from the Files app", @"Wybierz plik JSON z aplikacji Pliki");
        }, nil, nil, ^(PTSettingsViewController *vc, PTConfig *c){
            (void)c; [vc importConfigurationFile];
        }),
        pt_make_row(PTL(@"Copy Configuration JSON to Clipboard", @"Kopiuj JSON konfiguracji do schowka"), PTRowKindAction, nil, nil, nil, ^(PTSettingsViewController *vc, PTConfig *c){
            NSString *json = [c exportJSONString];
            if (json) {
                PTWriteRealSystemPasteboardString(json);
                [vc showToastAlert:PTL(@"Copied", @"Skopiowano")
                           message:PTL(@"Configuration JSON copied to the system iOS clipboard.", @"Konfiguracja JSON została skopiowana do systemowego schowka iOS.")];
            }
        }),
        pt_make_row(PTL(@"Paste & Import JSON from Clipboard", @"Wklej i zaimportuj JSON ze schowka"), PTRowKindAction, nil, nil, nil, ^(PTSettingsViewController *vc, PTConfig *c){
            NSString *clip = PTReadRealSystemPasteboardString();
            NSError *err = nil;
            if (clip.length > 0 && [c importFromJSONData:[clip dataUsingEncoding:NSUTF8StringEncoding] error:&err]) {
                [vc reloadAllLocalizedUI];
                [vc showToastAlert:PTL(@"Imported", @"Zaimportowano")
                           message:PTL(@"Successfully loaded and saved clipboard configuration into the active container.",
                                       @"Pomyślnie wczytano i zapisano konfigurację ze schowka w aktywnym kontenerze.")];
            } else {
                [vc showToastAlert:PTL(@"Import Error", @"Błąd importu")
                           message:err.localizedDescription ?: PTL(@"Clipboard does not contain a valid configuration JSON.",
                                                                   @"Schowek nie zawiera poprawnego pliku JSON konfiguracji.")];
            }
        }),
        pt_make_row(PTL(@"Open Built-in Raw JSON Editor", @"Otwórz wbudowany edytor surowego JSON"), PTRowKindAction, nil, nil, nil, ^(PTSettingsViewController *vc, PTConfig *c){
            (void)c;
            PTJSONEditorViewController *ed = [[PTJSONEditorViewController alloc] init];
            __weak typeof(vc) weakVC = vc;
            ed.onSaved = ^{ [weakVC reloadAllLocalizedUI]; };
            UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:ed];
            PTStyleNavigation(nav);
            [vc presentViewController:nav animated:YES completion:nil];
        })
    ];
    [all addObject:sec7];

    self.sections = [all copy];
}

#pragma mark - Eksport / Import Plików JSON

- (void)exportConfigurationFile {
    NSError *err = nil;
    NSData *data = [[PTConfig sharedConfig] exportJSONData:&err];
    if (!data) {
        [self showToastAlert:PTL(@"Export Error", @"Błąd eksportu")
                     message:err.localizedDescription ?: PTL(@"Failed to serialize JSON.", @"Nie udało się wygenerować JSON.")];
        return;
    }
    NSString *fileName = [NSString stringWithFormat:@"PrivacyToolkit_%@.json", [PTConfig containerIdentifier]];
    NSString *tmpPath = [[[[PTConfig containerRootPath] stringByAppendingPathComponent:@"Library/Caches/PTTemporary"]
                          stringByAppendingPathComponent:fileName] stringByStandardizingPath];
    if (![PTConfig.sharedConfig ownsPath:tmpPath]) {
        [self showToastAlert:PTL(@"Export Error", @"Błąd eksportu")
                     message:PTL(@"Could not verify container path.", @"Nie można potwierdzić ścieżki kontenera.")];
        return;
    }
    [[NSFileManager defaultManager] createDirectoryAtPath:[tmpPath stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
    [data writeToFile:tmpPath atomically:YES];

    NSURL *fileURL = [NSURL fileURLWithPath:tmpPath];
    UIActivityViewController *act = [[UIActivityViewController alloc] initWithActivityItems:@[fileURL] applicationActivities:nil];
    act.popoverPresentationController.sourceView = self.view;
    act.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2.0, self.view.bounds.size.height / 2.0, 1, 1);
    [self presentViewController:act animated:YES completion:nil];
}

- (void)importConfigurationFile {
    UTType *jsonType = [UTType typeWithIdentifier:@"public.json"] ?: UTTypeData;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[jsonType, UTTypePlainText]];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    (void)controller;
    NSURL *url = urls.firstObject;
    if (!url) return;
    BOOL accessed = [url startAccessingSecurityScopedResource];
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (accessed) [url stopAccessingSecurityScopedResource];

    NSError *err = nil;
    if ([[PTConfig sharedConfig] importFromJSONData:data error:&err]) {
        [self reloadAllLocalizedUI];
        [self showToastAlert:PTL(@"Import Complete", @"Import zakończony")
                     message:PTL(@"Configuration loaded and persistently saved in the current container.",
                                 @"Konfiguracja została wczytana i trwale zapisana w bieżącym kontenerze.")];
    } else {
        [self showToastAlert:PTL(@"Import Error", @"Błąd importu")
                     message:err.localizedDescription ?: PTL(@"Failed to read JSON file.", @"Nie udało się odczytać pliku JSON.")];
    }
}

#pragma mark - UITableViewDataSource & Delegate

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    (void)tableView;
    return (NSInteger)self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView;
    return (NSInteger)self.sections[(NSUInteger)section].rows.count;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    (void)tableView;
    return PTSectionHeading(self.sections[(NSUInteger)section].headerTitle, section);
}

- (nullable NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    (void)tableView;
    return self.sections[(NSUInteger)section].footerTitle;
}

- (void)tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    (void)tableView;
    if ([view isKindOfClass:UITableViewHeaderFooterView.class]) {
        UITableViewHeaderFooterView *footer = (UITableViewHeaderFooterView *)view;
        UIListContentConfiguration *content = [footer defaultContentConfiguration];
        content.text = self.sections[section].footerTitle;
        content.textProperties.color = [PTInk() colorWithAlphaComponent:0.68];
        content.textProperties.numberOfLines = 0;
        footer.contentConfiguration = content;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView;
    PTSettingRow *row = self.sections[(NSUInteger)indexPath.section].rows[(NSUInteger)indexPath.row];
    PTConfig *cfg = [PTConfig sharedConfig];

    NSString *detail = row.subtitleProvider ? row.subtitleProvider(cfg) : nil;
    if (indexPath.section == 0 && indexPath.row == 0) {
        const PTDevice *device = pt_device_for_machine(cfg.deviceMachine.UTF8String);
        NSString *system = [NSString stringWithFormat:@"iOS %@ (%@) · %llu GB",
            cfg.iosVersion, cfg.iosBuildNumber, cfg.diskTotalBytes / 1000000000ULL];
        NSString *display = [NSString stringWithFormat:@"%.0f × %.0f px · %ld Hz",
            cfg.screenNativeWidthPx, cfg.screenNativeHeightPx, (long)cfg.maximumFramesPerSecond];
        NSString *extras = [NSString stringWithFormat:@"%@ · %@",
            cfg.sensorBiometryType == 1 ? @"Touch ID" : (cfg.sensorBiometryType == 2 ? @"Face ID" : @"—"),
            cfg.localeIdentifier];
        return PTProfileCard(row.title, detail, device ? @(device->title) : cfg.deviceMachine, system, display, extras);
    }

    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    if (row.kind == PTRowKindToggleOnly || row.kind == PTRowKindToggleAndEdit) {
        UISwitch *sw = [[UISwitch alloc] init];
        sw.on = row.boolGetter ? row.boolGetter(cfg) : NO;
        sw.tag = (indexPath.section * 1000) + indexPath.row;
        [sw addTarget:self action:@selector(rowSwitchToggled:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
        cell.selectionStyle = (row.kind == PTRowKindToggleAndEdit) ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    } else if (row.kind == PTRowKindAction) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }

    PTStyleRow(cell, row.title, detail, PTListMain, indexPath, row.kind == PTRowKindAction);
    return cell;
}

- (void)rowSwitchToggled:(UISwitch *)sender {
    NSInteger sec = sender.tag / 1000;
    NSInteger rowIdx = sender.tag % 1000;
    if (sec >= 0 && sec < (NSInteger)self.sections.count) {
        NSArray<PTSettingRow *> *rows = self.sections[(NSUInteger)sec].rows;
        if (rowIdx >= 0 && rowIdx < (NSInteger)rows.count) {
            PTSettingRow *r = rows[(NSUInteger)rowIdx];
            PTConfig *cfg = [PTConfig sharedConfig];
            if (r.boolSetter) {
                r.boolSetter(cfg, sender.isOn);
                [cfg saveToContainerDisk:nil];
            }
        }
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    PTSettingRow *row = self.sections[(NSUInteger)indexPath.section].rows[(NSUInteger)indexPath.row];
    if (row.tapHandler) {
        row.tapHandler(self, [PTConfig sharedConfig]);
    }
}

@end

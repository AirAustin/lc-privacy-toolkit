#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, PDBadgeTone) {
    PDBadgeToneMint = 0,     // OK / Spójne / Odizolowano / Zmieniono
    PDBadgeToneAmber = 1,    // Ostrzeżenie / Nierozstrzygnięte
    PDBadgeToneCoral = 2,    // Błąd / Przeciek / Rozbieżność
    PDBadgeToneSky = 3,      // Informacja / Odczyt
    PDBadgeToneMuted = 4     // Bez zmian / Neutralny
};

// Paleta spójna z panelem Privacy Toolkit (miętowo-granatowy motyw ciemny)
UIColor *PDCanvas(void);
UIColor *PDSurface(void);
UIColor *PDSurfaceElevated(void);
UIColor *PDBorderColor(void);
UIColor *PDInk(void);
UIColor *PDMuted(void);
UIColor *PDMint(void);
UIColor *PDAmber(void);
UIColor *PDCoral(void);
UIColor *PDSky(void);
UIColor *PDAccentForSection(NSInteger section);
UIColor *PDColorForTone(PDBadgeTone tone);

// Stylizacja kontenerów UIKit (bez globalnego UIAppearance)
void PDStyleNavigation(UINavigationController *navigation);
void PDStyleTable(UITableView *table);
void PDStyleSegmentedControl(UISegmentedControl *segmented);
void PDStyleSearchController(UISearchController *searchController);

// Komponenty kart, nagłówków i wierszy PrivacyDiag 3.0
UIImage *PDIconTile(NSString *symbolName, UIColor *tintColor);
UIView *PDSectionHeader(NSString *title, NSString * _Nullable rightBadge, NSInteger sectionIndex);

void PDStyleRowCell(UITableViewCell *cell,
                    NSString *title,
                    NSString * _Nullable subtitle,
                    NSString *symbolName,
                    UIColor *accentColor,
                    NSString * _Nullable badgeText,
                    PDBadgeTone badgeTone,
                    BOOL isAction,
                    BOOL monospacedDetail);

UITableViewCell *PDHeroSummaryCell(NSString *caption,
                                   NSString *headline,
                                   NSString *deviceLine,
                                   NSString *screenAndContainerLine,
                                   NSUInteger okCount,
                                   NSUInteger warnCount,
                                   NSUInteger errCount,
                                   NSString * _Nullable actionTitle);

NS_ASSUME_NONNULL_END

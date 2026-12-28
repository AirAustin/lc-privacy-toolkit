#import <Foundation/Foundation.h>
#import "PDAppearance.h"
#import "PDSnapshotModel.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, PDIsolationVerdict) {
    PDIsolationVerdictIsolated = 0,      // Odizolowano (brak znacznika A w B lub różne UUID)
    PDIsolationVerdictLeaked = 1,        // Przeciek! (ten sam znacznik PD-... lub ten sam trwały UUID w A i B)
    PDIsolationVerdictInconclusive = 2,  // Błąd odczytu / timeout / ten sam kontener
    PDIsolationVerdictNotTested = 3      // W kontenerze A nie wygenerowano jeszcze znacznika dla tego kanału
};

@interface PDContainerChannelResult : NSObject
@property (nonatomic, copy) NSString *channelId;
@property (nonatomic, copy) NSString *channelName;   // np. "Keychain", "WebKit · IndexedDB", "IDFV"
@property (nonatomic, copy) NSString *valueInA;
@property (nonatomic, copy) NSString *valueInB;
@property (nonatomic, copy) NSString *summaryNote;
@property (nonatomic, assign) PDIsolationVerdict verdict;

- (NSString *)verdictBadgeText;
- (PDBadgeTone)badgeTone;
- (NSString *)symbolName;
- (NSDictionary<NSString *, id> *)toDictionary;
@end

@interface PDContainerComparisonReport : NSObject
@property (nonatomic, copy) NSString *containerAId;
@property (nonatomic, copy) NSString *containerBId;
@property (nonatomic, copy) NSString *capturedAAt;
@property (nonatomic, copy) NSString *capturedBAt;
@property (nonatomic, assign) BOOL sameContainerWarning; // YES gdy użytkownik porównuje ten sam katalog kontenera!
@property (nonatomic, assign) NSUInteger isolatedCount;
@property (nonatomic, assign) NSUInteger leakedCount;
@property (nonatomic, assign) NSUInteger inconclusiveCount;
@property (nonatomic, assign) NSUInteger untestedCount;
@property (nonatomic, copy) NSString *headlineVerdict;
@property (nonatomic, strong) NSArray<PDContainerChannelResult *> *results;

- (NSDictionary<NSString *, id> *)toDictionary;
@end

@interface PDContainerComparator : NSObject

/// Osobny plik referencyjny Kontenera A (nie nadpisuje pliku bazowego Przed/Po tweaka!)
+ (NSString *)savedContainerAFilePath;
+ (BOOL)saveSnapshotAsContainerA:(PDSnapshot *)snapshot error:(NSError * _Nullable * _Nullable)error;
+ (nullable PDSnapshot *)loadSavedContainerASnapshot;
+ (BOOL)deleteSavedContainerASnapshot;

/// Porównuje wczytany Snapshot Kontenera A z bieżącym odczytem Kontenera B
+ (PDContainerComparisonReport *)compareContainerA:(PDSnapshot *)snapshotA
                                    withContainerB:(PDSnapshot *)snapshotB;

@end

NS_ASSUME_NONNULL_END

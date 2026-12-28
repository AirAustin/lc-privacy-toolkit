#import <Foundation/Foundation.h>
#import "PDAppearance.h"
#import "PDScreenDiagnostics.h"
#import "PDSnapshotModel.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, PDAuditSeverity) {
    PDAuditSeverityPass = 0,     // Spójne między wszystkimi sprawdzonymi API
    PDAuditSeverityWarning = 1,  // Ostrzeżenie (np. różnica XPC/UIKit, widoczny ślad LC/VPN, ograniczenie iOS)
    PDAuditSeverityError = 2     // Twarda sprzeczność między API lub niezgodność ze specyfikacją sprzętu
};

@interface PDAuditFinding : NSObject
@property (nonatomic, copy) NSString *checkId;
@property (nonatomic, copy) NSString *area;          // np. "Sprzęt i Model", "Wersja iOS i Jądro", "Ekran i Widoki"
@property (nonatomic, copy) NSString *title;         // Zwięzły tytuł werdyktu
@property (nonatomic, copy) NSString *explanation;   // Czytelne wyjaśnienie (co wykryto i dlaczego ma znaczenie)
@property (nonatomic, copy) NSString *evidence;      // Zestawienie konkretnych wartości z porównanych API
@property (nonatomic, assign) PDAuditSeverity severity;

- (NSString *)severityBadgeText;
- (PDBadgeTone)badgeTone;
- (NSString *)symbolName;
- (NSDictionary<NSString *, id> *)toDictionary;
@end

@interface PDAuditReport : NSObject
@property (nonatomic, copy) NSString *detectedDeviceSummary;   // np. "iPhone 16 Pro (iPhone17,1 · D93AP)"
@property (nonatomic, copy) NSString *detectedSystemSummary;   // np. "iOS 18.2 (22C152) · Darwin 24.2.0"
@property (nonatomic, copy) NSString *overallVerdictTitle;     // np. "Profil wewnętrznie spójny"
@property (nonatomic, assign) NSUInteger passCount;
@property (nonatomic, assign) NSUInteger warningCount;
@property (nonatomic, assign) NSUInteger errorCount;
@property (nonatomic, strong) NSArray<PDAuditFinding *> *findings; // Posortowane: Błędy -> Ostrzeżenia -> OK

- (NSArray<PDAuditFinding *> *)issuesOnly; // Tylko Błędy i Ostrzeżenia
- (NSDictionary<NSString *, id> *)toDictionary;
@end

@interface PDConsistencyAuditor : NSObject

/// Przeprowadza automatyczny audyt spójności wszystkich odczytów w snapshocie oraz geometrii ekranu
+ (PDAuditReport *)evaluateSnapshot:(PDSnapshot *)snapshot
                     screenGeometry:(nullable PDScreenGeometrySnapshot *)geometry;

@end

NS_ASSUME_NONNULL_END

#import <Foundation/Foundation.h>

@class PDScreenGeometrySnapshot;
@class PDAuditReport;
@class PDContainerComparisonReport;

NS_ASSUME_NONNULL_BEGIN

@interface PDProbeEntry : NSObject
@property (nonatomic, copy) NSString *probeId;       // Unikalny stabilny klucz do porównania (np. "model.sysctlbyname.hw_machine")
@property (nonatomic, copy) NSString *category;      // Np. "1. Sprzęt, System i Zasoby"
@property (nonatomic, copy) NSString *parameterName; // Np. "Model telefonu"
@property (nonatomic, copy) NSString *apiCallName;   // Np. "sysctlbyname(\"hw.machine\")"
@property (nonatomic, copy) NSString *rawValue;      // Rzeczywisty wynik zwrócony przez API

+ (instancetype)entryWithId:(NSString *)probeId
                   category:(NSString *)category
              parameterName:(NSString *)paramName
                apiCallName:(NSString *)apiCall
                   rawValue:(NSString *)val;

- (NSDictionary<NSString *, NSString *> *)toDictionary;
+ (nullable instancetype)fromDictionary:(NSDictionary *)dict;
@end

@interface PDSnapshot : NSObject
@property (nonatomic, copy) NSString *capturedAtISO;
@property (nonatomic, strong) NSArray<PDProbeEntry *> *entries;
@property (nonatomic, strong, nullable) PDScreenGeometrySnapshot *screenGeometry;

- (NSDictionary<NSString *, id> *)toDictionary;
- (nullable NSData *)toJSONData;
- (nullable NSString *)toJSONString;
+ (nullable instancetype)fromJSONData:(NSData *)data error:(NSError * _Nullable * _Nullable)error;

/// Pełny raport JSON 3.0 zawierający podsumowanie audytu, geometrię ekranu, izolację A/B oraz surowe wpisy
- (nullable NSString *)toFullReportJSONStringWithAudit:(nullable PDAuditReport *)audit
                                     containerCompare:(nullable PDContainerComparisonReport *)containerReport;

/// Zapis i odczyt snapshotu bazowego ("Przed aktywacją tweaka") w katalogu Documents aplikacji
+ (NSString *)baselineFilePath;
- (BOOL)saveAsBaseline:(NSError * _Nullable * _Nullable)error;
+ (nullable instancetype)loadSavedBaseline;
+ (BOOL)deleteSavedBaseline;
@end

@interface PDDiffItem : NSObject
@property (nonatomic, strong) PDProbeEntry *currentEntry;
@property (nonatomic, copy, nullable) NSString *baselineValue;
@property (nonatomic, assign) BOOL hasBaseline;
@property (nonatomic, assign) BOOL isChanged;
@end

@interface PDSnapshotComparator : NSObject
+ (NSArray<PDDiffItem *> *)compareBaseline:(nullable PDSnapshot *)baseline
                               withCurrent:(PDSnapshot *)current
                              changedCount:(NSUInteger * _Nullable)changedOut
                            unchangedCount:(NSUInteger * _Nullable)unchangedOut;

/// Nowy, czytelny generator raportu PrivacyDiag 3.0 z podsumowaniem wyników, ostrzeżeniami, błędami, ekranem i izolacją A/B
+ (NSString *)generateRichMarkdownReportWithCurrent:(PDSnapshot *)current
                                           baseline:(nullable PDSnapshot *)baseline
                                              audit:(nullable PDAuditReport *)audit
                                   containerCompare:(nullable PDContainerComparisonReport *)containerReport;

/// Zachowane dla kompatybilności wstecznej
+ (NSString *)generateMarkdownReportWithBaseline:(nullable PDSnapshot *)baseline
                                         current:(PDSnapshot *)current;
@end

NS_ASSUME_NONNULL_END

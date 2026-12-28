#import <Foundation/Foundation.h>
#import "PDSnapshotModel.h"

NS_ASSUME_NONNULL_BEGIN

void PDCollectSystemAndHardwareProbes(NSMutableArray<PDProbeEntry *> *outEntries);
void PDCollectLocaleAndUIProbes(NSMutableArray<PDProbeEntry *> *outEntries);
void PDCollectIdentifiersSensorsAndNetProbes(NSMutableArray<PDProbeEntry *> *outEntries);
void PDCollectIsolationAndWebKitProbesAsync(void (^completion)(NSArray<PDProbeEntry *> *entries));

@interface PDCollector : NSObject

/// Wykonuje pełny, rzeczywisty odczyt wszystkich systemowych API (synchronicznych C/ObjC oraz asynchronicznych WebKit)
/// bez jakiejkolwiek ingerencji w parametry systemu.
+ (void)collectFullSnapshotWithCompletion:(void (^)(PDSnapshot *snapshot))completion;

+ (void)collectSnapshotWithToken:(nullable NSString *)token writeClipboard:(BOOL)writeClipboard
                      completion:(void (^)(PDSnapshot *snapshot))completion;
@end

NS_ASSUME_NONNULL_END

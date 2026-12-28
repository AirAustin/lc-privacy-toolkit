#import <Foundation/Foundation.h>
#import "PTConfig.h"

static inline BOOL PTIsPolishLanguage(PTConfig * _Nullable cfg) {
    PTConfig *active = cfg ?: [PTConfig sharedConfig];
    return active.uiLanguage == PTUILanguagePolish;
}

static inline NSString *PTLCfg(PTConfig * _Nullable cfg, NSString *en, NSString *pl) {
    return PTIsPolishLanguage(cfg) ? pl : en;
}

static inline NSString *PTL(NSString *en, NSString *pl) {
    return PTIsPolishLanguage(nil) ? pl : en;
}

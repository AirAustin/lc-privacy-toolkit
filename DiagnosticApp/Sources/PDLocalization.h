#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Interface language for PrivacyDiag (English by default)
typedef NS_ENUM(NSInteger, PDUILanguage) {
    PDUILanguageEnglish = 0,
    PDUILanguagePolish = 1
};

FOUNDATION_EXPORT PDUILanguage PDCurrentUILanguage(void);
FOUNDATION_EXPORT void PDSetUILanguage(PDUILanguage language);

static inline BOOL PDIsPolishLanguage(void) {
    return PDCurrentUILanguage() == PDUILanguagePolish;
}

static inline NSString *PDL(NSString *en, NSString *pl) {
    return PDIsPolishLanguage() ? pl : en;
}

NS_ASSUME_NONNULL_END

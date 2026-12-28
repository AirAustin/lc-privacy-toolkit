#ifndef PTHOOKENGINE_H
#define PTHOOKENGINE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Sprawdza, czy proces posiada aktywną flagę jądra CS_DEBUGGED (aktywny JIT w LiveContainer)
bool PTIsJITEnabled(void);

/// Sprawdza w czasie O(1), czy dany adres kodu (np. __builtin_return_address(0)) pochodzi z systemowego dyld_shared_cache
bool PTIsAddressInDyldSharedCache(const void *addr);

/// Rejestruje przebindowanie symbolu C (GOT / Lazy Symbol Pointers / LC_DYLD_CHAINED_FIXUPS + dlsym intercept)
/// dla głównej binarki aplikacji-gościa oraz wszystkich jej frameworków (działa BEZ JIT i Z JIT).
int PTRebindSymbol(const char *symbolName,
                   void *targetFunc,
                   void *replacementFunc,
                   void **origOut);

/// Inicjalizuje callback dyld (_dyld_register_func_for_add_image) oraz przechwytuje dlsym w obrazach gościa
void PTInitializeCHookEngine(void);

/// Ochrona przed rekurencją na poziomie wątku (TLS)
bool PTEnterHookGuard(void);
void PTLeaveHookGuard(void);

#ifdef __OBJC__
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

/// Bezpieczny hook metody instancyjnej Objective-C (obsługuje dziedziczenie superklasy oraz klastry klas Swift Foundation, działa bez JIT)
bool PTHookInstanceMethod(Class cls, SEL selector, IMP replacementIMP, IMP * _Nullable origIMPOut);

/// Instaluje najwyżej jeden hook na gałęzi dziedziczenia konkretnego obiektu klastra.
void PTHookClassClusterInstanceMethods(Class baseCls, id _Nullable sampleInstance, SEL selector, IMP replacementIMP);

/// Zwraca oryginalny IMP zarejestrowany dla klasy obiektu self (lub najbliższej zhookowanej superklasy) i selektora selector
IMP _Nullable PTOriginalIMP(id selfObj, SEL selector);

/// Bezpieczny hook metody klasowej Objective-C (+method, działa bez JIT)
bool PTHookClassMethod(Class cls, SEL selector, IMP replacementIMP, IMP * _Nullable origIMPOut);

/// Rejestruje callback wywoływany w momencie pojawienia się klasy ObjC
void PTWhenClassLoaded(const char *className, void (^callback)(Class cls));
#endif

#ifdef __cplusplus
}
#endif

#endif /* PTHOOKENGINE_H */

#import "PTHookEngine.h"
#include <mach-o/dyld.h>
#include <pthread.h>
#include <stdlib.h>

typedef struct pt_orig_imp_node {
    Class cls;
    SEL sel;
    IMP orig_imp;
    struct pt_orig_imp_node *next;
} pt_orig_imp_node_t;

static pt_orig_imp_node_t *g_orig_imp_head = NULL;
static pthread_rwlock_t g_orig_imp_rwlock = PTHREAD_RWLOCK_INITIALIZER;

static void pt_record_orig_imp(Class cls, SEL sel, IMP origIMP) {
    if (!cls || !sel || !origIMP) return;
    pthread_rwlock_wrlock(&g_orig_imp_rwlock);
    pt_orig_imp_node_t *cur = g_orig_imp_head;
    while (cur) {
        if (cur->cls == cls && cur->sel == sel) {
            pthread_rwlock_unlock(&g_orig_imp_rwlock);
            return;
        }
        cur = cur->next;
    }
    pt_orig_imp_node_t *node = (pt_orig_imp_node_t *)calloc(1, sizeof(pt_orig_imp_node_t));
    if (node) {
        node->cls = cls;
        node->sel = sel;
        node->orig_imp = origIMP;
        node->next = g_orig_imp_head;
        g_orig_imp_head = node;
    }
    pthread_rwlock_unlock(&g_orig_imp_rwlock);
}

IMP PTOriginalIMP(id selfObj, SEL selector) {
    if (!selfObj || !selector) return NULL;
    Class c = object_getClass(selfObj);
    pthread_rwlock_rdlock(&g_orig_imp_rwlock);
    while (c != Nil) {
        pt_orig_imp_node_t *cur = g_orig_imp_head;
        while (cur) {
            if (cur->cls == c && cur->sel == selector) {
                IMP found = cur->orig_imp;
                pthread_rwlock_unlock(&g_orig_imp_rwlock);
                return found;
            }
            cur = cur->next;
        }
        c = class_getSuperclass(c);
    }
    pthread_rwlock_unlock(&g_orig_imp_rwlock);
    return NULL;
}

bool PTHookInstanceMethod(Class cls, SEL selector, IMP replacementIMP, IMP *origIMPOut) {
    if (!cls || !selector || !replacementIMP) {
        return false;
    }

    Method method = class_getInstanceMethod(cls, selector);
    if (!method) {
        return false;
    }

    IMP currentIMP = method_getImplementation(method);
    if (currentIMP == replacementIMP) {
        if (origIMPOut && *origIMPOut == NULL) {
            pthread_rwlock_rdlock(&g_orig_imp_rwlock);
            pt_orig_imp_node_t *cur = g_orig_imp_head;
            while (cur) {
                if (cur->cls == cls && cur->sel == selector) {
                    *origIMPOut = cur->orig_imp;
                    break;
                }
                cur = cur->next;
            }
            pthread_rwlock_unlock(&g_orig_imp_rwlock);
        }
        return true;
    }

    const char *typeEncoding = method_getTypeEncoding(method);
    // Oryginał musi być dostępny, zanim inny wątek wejdzie w nową metodę.
    pt_record_orig_imp(cls, selector, currentIMP);
    if (origIMPOut && *origIMPOut == NULL) {
        *origIMPOut = currentIMP;
    }
    if (!class_addMethod(cls, selector, replacementIMP, typeEncoding)) {
        method_setImplementation(method, replacementIMP);
    }
    return true;
}

void PTHookClassClusterInstanceMethods(Class baseCls, id sampleInstance, SEL selector, IMP replacementIMP) {
    Class target = sampleInstance ? object_getClass(sampleInstance) : baseCls;
    while (target && strncmp(class_getName(target), "NSKVONotifying_", 15) == 0) {
        target = class_getSuperclass(target);
    }
    if (!target || !baseCls) return;
    // PTOriginalIMP wyszukuje według klasy odbiorcy. Drugi hook na tej samej
    // gałęzi spowodowałby powrót z [super ...] do oryginału podklasy.
    pthread_rwlock_rdlock(&g_orig_imp_rwlock);
    bool overlaps = false;
    for (pt_orig_imp_node_t *node = g_orig_imp_head; node; node = node->next) {
        if (node->sel != selector) continue;
        for (Class c = target; c; c = class_getSuperclass(c)) {
            if (c == node->cls) overlaps = true;
        }
        for (Class c = node->cls; c; c = class_getSuperclass(c)) {
            if (c == target) overlaps = true;
        }
        if (overlaps) break;
    }
    pthread_rwlock_unlock(&g_orig_imp_rwlock);
    if (!overlaps) PTHookInstanceMethod(target, selector, replacementIMP, NULL);
}

bool PTHookClassMethod(Class cls, SEL selector, IMP replacementIMP, IMP *origIMPOut) {
    if (!cls) return false;
    Class metaCls = object_getClass((id)cls);
    return PTHookInstanceMethod(metaCls, selector, replacementIMP, origIMPOut);
}

@interface PTPendingClassWatcher : NSObject
@property (nonatomic, copy) NSString *className;
@property (nonatomic, copy) void (^callback)(Class cls);
@property (nonatomic, assign) BOOL fired;
@end

@implementation PTPendingClassWatcher
@end

static NSMutableArray<PTPendingClassWatcher *> *gClassWatchers = nil;
static pthread_mutex_t gWatcherMutex = PTHREAD_MUTEX_INITIALIZER;
static bool gClassDyldListenerRegistered = false;

static void pt_check_pending_classes(void) {
    NSMutableArray<PTPendingClassWatcher *> *toFire = nil;
    pthread_mutex_lock(&gWatcherMutex);
    for (PTPendingClassWatcher *w in gClassWatchers) {
        if (!w.fired) {
            Class c = objc_getClass(w.className.UTF8String);
            if (c != Nil) {
                w.fired = YES;
                if (!toFire) toFire = [NSMutableArray array];
                [toFire addObject:w];
            }
        }
    }
    pthread_mutex_unlock(&gWatcherMutex);

    for (PTPendingClassWatcher *w in toFire) {
        Class c = objc_getClass(w.className.UTF8String);
        if (c && w.callback) {
            w.callback(c);
        }
    }
}

static void pt_objc_image_added_cb(const struct mach_header *mh, intptr_t slide) {
    (void)mh;
    (void)slide;
    pt_check_pending_classes();
}

void PTWhenClassLoaded(const char *className, void (^callback)(Class cls)) {
    if (!className || !callback) return;

    Class existing = objc_getClass(className);
    if (existing != Nil) {
        callback(existing);
        return;
    }

    PTPendingClassWatcher *w = [[PTPendingClassWatcher alloc] init];
    w.className = [NSString stringWithUTF8String:className];
    w.callback = callback;
    w.fired = NO;

    bool needInstall = false;
    pthread_mutex_lock(&gWatcherMutex);
    if (!gClassWatchers) {
        gClassWatchers = [NSMutableArray array];
    }
    [gClassWatchers addObject:w];
    if (!gClassDyldListenerRegistered) {
        gClassDyldListenerRegistered = true;
        needInstall = true;
    }
    pthread_mutex_unlock(&gWatcherMutex);

    if (needInstall) {
        _dyld_register_func_for_add_image(&pt_objc_image_added_cb);
    } else {
        pt_check_pending_classes();
    }
}

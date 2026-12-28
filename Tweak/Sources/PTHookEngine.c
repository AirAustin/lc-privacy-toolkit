#include "PTHookEngine.h"

#include <dlfcn.h>
#include <mach/mach.h>
#include <mach/vm_map.h>
#include <mach/vm_region.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#ifndef MH_DYLIB_IN_CACHE
#define MH_DYLIB_IN_CACHE 0x80000000U
#endif

#define PT_CS_OPS_STATUS 0
#define PT_CS_DEBUGGED   0x10000000U

extern struct mach_header_64 __dso_handle;

typedef struct pt_rebinding_entry {
    char *symbol_name;        // bez wiodącego '_'
    void *target_func;
    void *replacement_func;
    void **orig_out;
    struct pt_rebinding_entry *next;
} pt_rebinding_entry_t;

static pt_rebinding_entry_t *g_rebindings_head = NULL;
static pthread_mutex_t g_rebind_mutex = PTHREAD_MUTEX_INITIALIZER;
static bool g_dyld_callback_installed = false;
static __thread int g_tls_hook_depth = 0;

static uintptr_t g_dsc_start = 0;
static uintptr_t g_dsc_end = 0;
static pthread_once_t g_dsc_once = PTHREAD_ONCE_INIT;

static inline uintptr_t pt_strip_pac_addr(const void *ptr) {
    uintptr_t addr = (uintptr_t)ptr;
#if defined(__arm64e__)
    addr &= 0x0000007FFFFFFFFFULL;
#else
    addr &= 0x0000FFFFFFFFFFFFULL;
#endif
    return addr;
}

static void pt_init_dsc_range(void) {
    typedef const void *(*dyld_get_dsc_range_fn)(size_t *length);
    dyld_get_dsc_range_fn fn = (dyld_get_dsc_range_fn)dlsym(RTLD_DEFAULT, "_dyld_get_shared_cache_range");
    if (fn) {
        size_t len = 0;
        const void *base = fn(&len);
        if (base && len > 0) {
            g_dsc_start = pt_strip_pac_addr(base);
            g_dsc_end = g_dsc_start + len;
        }
    }
}

bool PTIsAddressInDyldSharedCache(const void *addr) {
    if (!addr) return false;
    pthread_once(&g_dsc_once, pt_init_dsc_range);
    uintptr_t a = pt_strip_pac_addr(addr);
    if (g_dsc_start != 0 && g_dsc_end > g_dsc_start) {
        return (a >= g_dsc_start && a < g_dsc_end);
    }
    Dl_info info;
    if (dladdr(addr, &info) != 0 && info.dli_fbase != NULL) {
        const struct mach_header *mh = (const struct mach_header *)info.dli_fbase;
        if (mh->magic == MH_MAGIC_64 && (mh->flags & MH_DYLIB_IN_CACHE) != 0) {
            return true;
        }
    }
    return false;
}

bool PTEnterHookGuard(void) {
    if (g_tls_hook_depth > 0) {
        return false;
    }
    g_tls_hook_depth++;
    return true;
}

void PTLeaveHookGuard(void) {
    if (g_tls_hook_depth > 0) {
        g_tls_hook_depth--;
    }
}

bool PTIsJITEnabled(void) {
    typedef int (*csops_fn_t)(pid_t, unsigned int, void *, size_t);
    static csops_fn_t fn_csops = NULL;
    static bool resolved = false;
    if (!resolved) {
        fn_csops = (csops_fn_t)dlsym(RTLD_DEFAULT, "csops");
        resolved = true;
    }
    if (!fn_csops) return false;
    uint32_t flags = 0;
    if (fn_csops(getpid(), PT_CS_OPS_STATUS, &flags, sizeof(flags)) == 0) {
        return (flags & PT_CS_DEBUGGED) != 0;
    }
    return false;
}

// ============================================================================
// PRZECHWYTYWANIE dlsym (zamyka obejście GOT przez dlsym(RTLD_DEFAULT, "..."))
// ============================================================================

static void *(*orig_dlsym)(void *, const char *) = NULL;
static void *hook_dlsym(void *handle, const char *symbol) {
    void *realSym = orig_dlsym ? orig_dlsym(handle, symbol) : dlsym(handle, symbol);
    if (!symbol || !realSym) return realSym;

    // Nie przechwytuj wewnętrznych wywołań dlsym z bibliotek systemowych Apple (dyld_shared_cache)
    const void *caller = __builtin_return_address(0);
    if (PTIsAddressInDyldSharedCache(caller)) {
        return realSym;
    }
    if (!PTEnterHookGuard()) {
        return realSym;
    }

    // Nie przechwytuj dlsym dla samego "dlsym"
    if (strcmp(symbol, "dlsym") != 0) {
        pthread_mutex_lock(&g_rebind_mutex);
        pt_rebinding_entry_t *entry = g_rebindings_head;
        while (entry) {
            if (entry->symbol_name && strcmp(entry->symbol_name, symbol) == 0 && entry->replacement_func != NULL) {
                if (entry->orig_out && *(entry->orig_out) == NULL) {
                    *(entry->orig_out) = realSym;
                }
                realSym = entry->replacement_func;
                break;
            }
            entry = entry->next;
        }
        pthread_mutex_unlock(&g_rebind_mutex);
    }

    PTLeaveHookGuard();
    return realSym;
}

static bool pt_should_skip_image(const struct mach_header *header) {
    if (!header) return true;
    if (header->magic != MH_MAGIC_64) return true;

    if ((const void *)header == (const void *)&__dso_handle) {
        return true;
    }
    if ((header->flags & MH_DYLIB_IN_CACHE) != 0) {
        return true;
    }

    Dl_info info;
    if (dladdr(header, &info) != 0 && info.dli_fname != NULL) {
        const char *path = info.dli_fname;
        if (strncmp(path, "/System/", 8) == 0 ||
            strncmp(path, "/usr/lib/", 9) == 0 ||
            strncmp(path, "/Developer/", 11) == 0) {
            return true;
        }
        if (strstr(path, "/LiveContainer.app/LiveContainer") != NULL ||
            strstr(path, "LiveContainerShared") != NULL ||
            strstr(path, "TweakLoader.dylib") != NULL ||
            strstr(path, "CydiaSubstrate.framework") != NULL ||
            strstr(path, "PrivacyToolkit") != NULL) {
            return true;
        }
    }
    return false;
}

static bool pt_write_pointer_safely(void **slot, void *new_value) {
    vm_address_t addr = (vm_address_t)slot;
    vm_size_t region_size = 0;
    vm_address_t region_base = addr;
    vm_region_basic_info_data_64_t info;
    mach_msg_type_number_t info_count = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t object_name = MACH_PORT_NULL;

    kern_return_t kr = vm_region_64(mach_task_self(),
                                    &region_base,
                                    &region_size,
                                    VM_REGION_BASIC_INFO_64,
                                    (vm_region_info_t)&info,
                                    &info_count,
                                    &object_name);
    if (object_name != MACH_PORT_NULL) mach_port_deallocate(mach_task_self(), object_name);
    if (kr != KERN_SUCCESS || region_base > addr || region_size < sizeof(*slot) ||
        addr - region_base > region_size - sizeof(*slot)) {
        return false;
    }

    bool need_protect = ((info.protection & VM_PROT_WRITE) == 0);
    vm_address_t page_base = addr & ~(vm_address_t)(vm_page_size - 1);

    if (need_protect) {
        kr = vm_protect(mach_task_self(),
                        page_base,
                        vm_page_size,
                        FALSE,
                        VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
        if (kr != KERN_SUCCESS) {
            kr = vm_protect(mach_task_self(),
                            page_base,
                            vm_page_size,
                            FALSE,
                            VM_PROT_READ | VM_PROT_WRITE);
            if (kr != KERN_SUCCESS) {
                return false;
            }
        }
    }

    *slot = new_value;

    if (need_protect) {
        vm_protect(mach_task_self(), page_base, vm_page_size, FALSE, info.protection);
    }
    return true;
}

static bool pt_is_pointer_section(const struct section_64 *sect) {
    uint8_t type = (uint8_t)(sect->flags & SECTION_TYPE);
    if (type == S_LAZY_SYMBOL_POINTERS || type == S_NON_LAZY_SYMBOL_POINTERS) {
        return true;
    }
    if (strncmp(sect->sectname, "__got", 5) == 0 ||
        strncmp(sect->sectname, "__la_symbol_ptr", 15) == 0 ||
        strncmp(sect->sectname, "__nl_symbol_ptr", 15) == 0) {
        return true;
    }
    return false;
}

static void pt_rebind_image_locked(const struct mach_header_64 *header, intptr_t slide) {
    if (!g_rebindings_head) return;

    const struct segment_command_64 *linkedit_seg = NULL;
    const struct symtab_command *symtab_cmd = NULL;
    const struct dysymtab_command *dysymtab_cmd = NULL;

    uintptr_t cur = (uintptr_t)header + sizeof(struct mach_header_64);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cur;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            if (strcmp(seg->segname, SEG_LINKEDIT) == 0) {
                linkedit_seg = seg;
            }
        } else if (lc->cmd == LC_SYMTAB) {
            symtab_cmd = (const struct symtab_command *)lc;
        } else if (lc->cmd == LC_DYSYMTAB) {
            dysymtab_cmd = (const struct dysymtab_command *)lc;
        }
        cur += lc->cmdsize;
    }

    const struct nlist_64 *symtab = NULL;
    const char *strtab = NULL;
    const uint32_t *indirect_symtab = NULL;
    uint32_t nsyms = 0;
    uint32_t strsize = 0;
    uint32_t nindirectsyms = 0;

    if (linkedit_seg && symtab_cmd) {
        uintptr_t linkedit_base = (uintptr_t)slide + linkedit_seg->vmaddr - linkedit_seg->fileoff;
        symtab = (const struct nlist_64 *)(linkedit_base + symtab_cmd->symoff);
        strtab = (const char *)(linkedit_base + symtab_cmd->stroff);
        nsyms = symtab_cmd->nsyms;
        strsize = symtab_cmd->strsize;
        if (dysymtab_cmd && dysymtab_cmd->nindirectsyms > 0) {
            indirect_symtab = (const uint32_t *)(linkedit_base + dysymtab_cmd->indirectsymoff);
            nindirectsyms = dysymtab_cmd->nindirectsyms;
        }
    }

    cur = (uintptr_t)header + sizeof(struct mach_header_64);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cur;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            // Nie zapisuj zwykłych wskaźników w slotach wymagających podpisu PAC.
            if (strncmp(seg->segname, "__DATA", 6) == 0) {

                const struct section_64 *sects = (const struct section_64 *)((uintptr_t)seg + sizeof(struct segment_command_64));
                for (uint32_t j = 0; j < seg->nsects; j++) {
                    const struct section_64 *sect = &sects[j];
                    if (strncmp(sect->sectname, "__auth", 6) == 0 ||
                        !pt_is_pointer_section(sect) || sect->size < sizeof(void *)) {
                        continue;
                    }

                    void **bindings = (void **)((uintptr_t)slide + sect->addr);
                    size_t count = (size_t)(sect->size / sizeof(void *));
                    uint8_t sect_type = (uint8_t)(sect->flags & SECTION_TYPE);
                    bool can_use_indirect = (indirect_symtab != NULL &&
                                             symtab != NULL &&
                                             strtab != NULL &&
                                             (sect_type == S_LAZY_SYMBOL_POINTERS || sect_type == S_NON_LAZY_SYMBOL_POINTERS) &&
                                             (sect->reserved1 + count <= nindirectsyms));

                    for (size_t idx = 0; idx < count; idx++) {
                        uintptr_t current_ptr_val = pt_strip_pac_addr(bindings[idx]);
                        const char *matched_sym_name = NULL;

                        if (can_use_indirect) {
                            uint32_t symtab_index = indirect_symtab[sect->reserved1 + idx];
                            if (symtab_index != INDIRECT_SYMBOL_ABS &&
                                symtab_index != INDIRECT_SYMBOL_LOCAL &&
                                symtab_index != (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS) &&
                                symtab_index < nsyms) {
                                uint32_t strtab_offset = symtab[symtab_index].n_un.n_strx;
                                if (strtab_offset < strsize) {
                                    const char *raw_name = strtab + strtab_offset;
                                    if (raw_name[0] == '_' && raw_name[1] != '\0') {
                                        matched_sym_name = raw_name + 1;
                                    }
                                }
                            }
                        }

                        pt_rebinding_entry_t *entry = g_rebindings_head;
                        while (entry) {
                            bool match = false;
                            if (entry->target_func != NULL &&
                                current_ptr_val != 0 &&
                                current_ptr_val == pt_strip_pac_addr(entry->target_func)) {
                                match = true;
                            }
                            if (!match && matched_sym_name != NULL && entry->symbol_name != NULL) {
                                if (strcmp(matched_sym_name, entry->symbol_name) == 0) {
                                    match = true;
                                }
                            }

                            if (match) {
                                if (pt_strip_pac_addr(bindings[idx]) != pt_strip_pac_addr(entry->replacement_func)) {
                                    if (entry->orig_out && *(entry->orig_out) == NULL && entry->target_func != NULL) {
                                        *(entry->orig_out) = entry->target_func;
                                    }
                                    pt_write_pointer_safely(&bindings[idx], entry->replacement_func);
                                }
                                break;
                            }
                            entry = entry->next;
                        }
                    }
                }
            }
        }
        cur += lc->cmdsize;
    }
}

static void pt_dyld_image_added_cb(const struct mach_header *mh, intptr_t vmaddr_slide) {
    if (pt_should_skip_image(mh)) {
        return;
    }
    pthread_mutex_lock(&g_rebind_mutex);
    pt_rebind_image_locked((const struct mach_header_64 *)mh, vmaddr_slide);
    pthread_mutex_unlock(&g_rebind_mutex);
}

int PTRebindSymbol(const char *symbolName,
                   void *targetFunc,
                   void *replacementFunc,
                   void **origOut) {
    if (!symbolName || !replacementFunc) return -1;

    void *resolvedTarget = targetFunc;
    if (!resolvedTarget) {
        resolvedTarget = orig_dlsym ? orig_dlsym(RTLD_DEFAULT, symbolName) : dlsym(RTLD_DEFAULT, symbolName);
    }
    if (origOut && *origOut == NULL && resolvedTarget != NULL) {
        *origOut = resolvedTarget;
    }

    pt_rebinding_entry_t *node = (pt_rebinding_entry_t *)calloc(1, sizeof(pt_rebinding_entry_t));
    if (!node) return -1;
    node->symbol_name = strdup(symbolName);
    node->target_func = resolvedTarget;
    node->replacement_func = replacementFunc;
    node->orig_out = origOut;

    pthread_mutex_lock(&g_rebind_mutex);
    node->next = g_rebindings_head;
    g_rebindings_head = node;

    if (g_dyld_callback_installed) {
        uint32_t img_count = _dyld_image_count();
        for (uint32_t i = 0; i < img_count; i++) {
            const struct mach_header *mh = _dyld_get_image_header(i);
            if (!pt_should_skip_image(mh)) {
                pt_rebind_image_locked((const struct mach_header_64 *)mh, _dyld_get_image_vmaddr_slide(i));
            }
        }
    }
    pthread_mutex_unlock(&g_rebind_mutex);
    return 0;
}

void PTInitializeCHookEngine(void) {
    pthread_once(&g_dsc_once, pt_init_dsc_range);
    PTRebindSymbol("dlsym", (void *)&dlsym, (void *)&hook_dlsym, (void **)&orig_dlsym);

    pthread_mutex_lock(&g_rebind_mutex);
    bool already = g_dyld_callback_installed;
    g_dyld_callback_installed = true;
    pthread_mutex_unlock(&g_rebind_mutex);

    if (!already) {
        _dyld_register_func_for_add_image(&pt_dyld_image_added_cb);
    }
}

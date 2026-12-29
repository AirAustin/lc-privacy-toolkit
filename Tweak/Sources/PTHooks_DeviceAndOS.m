#import "PTHooks.h"
#import "PTConfig.h"
#import "PTHookEngine.h"

#import <Metal/Metal.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include "PTFileMetrics.h"
#include <mach/host_info.h>
#include <mach/mach.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <sys/utsname.h>
#include <time.h>
#include <unistd.h>

#ifndef P_TRACED
#define P_TRACED 0x00000800
#endif

// ============================================================================
// POMOCNICZE ZAPISYWANIE BUFORÓW SYSCTL (zgodne z kontraktem jądra XNU)
// ============================================================================

static int pt_sysctl_write_str(void *oldp, size_t *oldlenp, const char *str) {
    if (!str) str = "";
    size_t needed = strlen(str) + 1;
    if (!oldp) {
        if (oldlenp) *oldlenp = needed;
        return 0;
    }
    if (!oldlenp) {
        errno = EINVAL;
        return -1;
    }
    size_t avail = *oldlenp;
    *oldlenp = needed;
    if (avail < needed) {
        if (avail > 0) {
            memcpy(oldp, str, avail - 1);
            ((char *)oldp)[avail - 1] = '\0';
        }
        errno = ENOMEM;
        return -1;
    }
    memcpy(oldp, str, needed);
    return 0;
}

static int pt_sysctl_write_bytes(void *oldp, size_t *oldlenp, const void *src, size_t needed) {
    if (!oldp) {
        if (oldlenp) *oldlenp = needed;
        return 0;
    }
    if (!oldlenp) {
        errno = EINVAL;
        return -1;
    }
    size_t avail = *oldlenp;
    *oldlenp = needed;
    if (avail < needed) {
        if (avail > 0) {
            memcpy(oldp, src, avail);
        }
        errno = ENOMEM;
        return -1;
    }
    memcpy(oldp, src, needed);
    return 0;
}

// ============================================================================
// FUNKCJE C: sysctlbyname, sysctl, uname, gethostname, host_info, sysconf
// ============================================================================

static int (*orig_sysctlbyname)(const char *, void *, size_t *, void *, size_t) = NULL;
static int hook_sysctlbyname(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    if (!name || !PTEnterHookGuard()) {
        return orig_sysctlbyname(name, oldp, oldlenp, newp, newlen);
    }

    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled) {
        // 1. Model telefonu
        if (cfg.spoofDeviceModel) {
            if (strcmp(name, "hw.machine") == 0 || strcmp(name, "hw.product") == 0) {
                int r = pt_sysctl_write_str(oldp, oldlenp, cfg.deviceMachine.UTF8String);
                PTLeaveHookGuard();
                return r;
            }
            if (strcmp(name, "hw.model") == 0 || strcmp(name, "hw.targettype") == 0) {
                int r = pt_sysctl_write_str(oldp, oldlenp, cfg.deviceBoardModel.UTF8String);
                PTLeaveHookGuard();
                return r;
            }
        }
        // 2. Wersja iOS / Darwin
        if (cfg.spoofIOSVersion) {
            if (strcmp(name, "kern.osproductversion") == 0) {
                int r = pt_sysctl_write_str(oldp, oldlenp, cfg.iosVersion.UTF8String);
                PTLeaveHookGuard();
                return r;
            }
            if (strcmp(name, "kern.osrelease") == 0) {
                int r = pt_sysctl_write_str(oldp, oldlenp, cfg.darwinKernelRelease.UTF8String);
                PTLeaveHookGuard();
                return r;
            }
        }
        // 3. Numer kompilacji iOS
        if (cfg.spoofBuildNumber && strcmp(name, "kern.osversion") == 0) {
            int r = pt_sysctl_write_str(oldp, oldlenp, cfg.iosBuildNumber.UTF8String);
            PTLeaveHookGuard();
            return r;
        }
        // 4. Nazwa urządzenia (hostname)
        if (cfg.spoofDeviceName && strcmp(name, "kern.hostname") == 0) {
            int r = pt_sysctl_write_str(oldp, oldlenp, cfg.deviceName.UTF8String);
            PTLeaveHookGuard();
            return r;
        }
        // 7. Pamięć RAM
        if (cfg.spoofRAM) {
            if (strcmp(name, "hw.memsize") == 0) {
                uint64_t mem64 = cfg.ramBytes;
                int r = pt_sysctl_write_bytes(oldp, oldlenp, &mem64, sizeof(mem64));
                PTLeaveHookGuard();
                return r;
            }
            if (strcmp(name, "hw.physmem") == 0 || strcmp(name, "hw.usermem") == 0) {
                uint64_t mem64 = cfg.ramBytes;
                if (oldlenp && *oldlenp == sizeof(uint32_t)) {
                    uint32_t mem32 = (mem64 > 0xFFFFFFFFULL) ? 0xFFFFFFFFU : (uint32_t)mem64;
                    int r = pt_sysctl_write_bytes(oldp, oldlenp, &mem32, sizeof(mem32));
                    PTLeaveHookGuard();
                    return r;
                }
                int r = pt_sysctl_write_bytes(oldp, oldlenp, &mem64, sizeof(mem64));
                PTLeaveHookGuard();
                return r;
            }
        }
        // 8. Liczba rdzeni CPU
        if (cfg.spoofCPUCores) {
            if (strcmp(name, "hw.ncpu") == 0 ||
                strcmp(name, "hw.activecpu") == 0 ||
                strcmp(name, "hw.availcpu") == 0 ||
                strcmp(name, "hw.physicalcpu") == 0 ||
                strcmp(name, "hw.physicalcpu_max") == 0 ||
                strcmp(name, "hw.logicalcpu") == 0 ||
                strcmp(name, "hw.logicalcpu_max") == 0) {
                uint32_t cores32 = (uint32_t)cfg.cpuCores;
                if (oldlenp && *oldlenp == sizeof(uint64_t)) {
                    uint64_t cores64 = (uint64_t)cfg.cpuCores;
                    int r = pt_sysctl_write_bytes(oldp, oldlenp, &cores64, sizeof(cores64));
                    PTLeaveHookGuard();
                    return r;
                }
                int r = pt_sysctl_write_bytes(oldp, oldlenp, &cores32, sizeof(cores32));
                PTLeaveHookGuard();
                return r;
            }
        }
        // 10. Uptime -> kern.boottime
        if (cfg.spoofUptime && strcmp(name, "kern.boottime") == 0) {
            struct timeval now_tv;
            gettimeofday(&now_tv, NULL);
            double up = [cfg currentSpoofedUptime];
            time_t boot_sec = now_tv.tv_sec - (time_t)up;
            struct timeval boot_tv;
            boot_tv.tv_sec = boot_sec;
            boot_tv.tv_usec = 250000; // Znormalizowane mikrosekundy (brak unikalnej entropii mikrosekundowej)
            int r = pt_sysctl_write_bytes(oldp, oldlenp, &boot_tv, sizeof(boot_tv));
            PTLeaveHookGuard();
            return r;
        }
    }

    int ret = orig_sysctlbyname(name, oldp, oldlenp, newp, newlen);
    PTLeaveHookGuard();
    return ret;
}

static int (*orig_sysctl)(int *, u_int, void *, size_t *, void *, size_t) = NULL;
static int hook_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    if (!name || namelen < 2 || !PTEnterHookGuard()) {
        return orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen);
    }

    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled) {
        if (name[0] == CTL_HW) {
            if (cfg.spoofDeviceModel && name[1] == HW_MACHINE) {
                int r = pt_sysctl_write_str(oldp, oldlenp, cfg.deviceMachine.UTF8String);
                PTLeaveHookGuard();
                return r;
            }
            if (cfg.spoofDeviceModel && name[1] == HW_MODEL) {
                int r = pt_sysctl_write_str(oldp, oldlenp, cfg.deviceBoardModel.UTF8String);
                PTLeaveHookGuard();
                return r;
            }
            if (cfg.spoofRAM && name[1] == HW_MEMSIZE) {
                uint64_t mem64 = cfg.ramBytes;
                int r = pt_sysctl_write_bytes(oldp, oldlenp, &mem64, sizeof(mem64));
                PTLeaveHookGuard();
                return r;
            }
            if (cfg.spoofRAM && (name[1] == HW_PHYSMEM || name[1] == HW_USERMEM)) {
                uint32_t mem32 = (cfg.ramBytes > 0xFFFFFFFFULL) ? 0xFFFFFFFFU : (uint32_t)cfg.ramBytes;
                int r = pt_sysctl_write_bytes(oldp, oldlenp, &mem32, sizeof(mem32));
                PTLeaveHookGuard();
                return r;
            }
            if (cfg.spoofCPUCores && (name[1] == HW_NCPU
#ifdef HW_AVAILCPU
                || name[1] == HW_AVAILCPU
#endif
                )) {
                uint32_t cores = (uint32_t)cfg.cpuCores;
                int r = pt_sysctl_write_bytes(oldp, oldlenp, &cores, sizeof(cores));
                PTLeaveHookGuard();
                return r;
            }
        } else if (name[0] == CTL_KERN) {
            if (cfg.spoofIOSVersion && name[1] == KERN_OSRELEASE) {
                int r = pt_sysctl_write_str(oldp, oldlenp, cfg.darwinKernelRelease.UTF8String);
                PTLeaveHookGuard();
                return r;
            }
            if (cfg.spoofBuildNumber && name[1] == KERN_OSVERSION) {
                int r = pt_sysctl_write_str(oldp, oldlenp, cfg.iosBuildNumber.UTF8String);
                PTLeaveHookGuard();
                return r;
            }
            if (cfg.spoofDeviceName && name[1] == KERN_HOSTNAME) {
                int r = pt_sysctl_write_str(oldp, oldlenp, cfg.deviceName.UTF8String);
                PTLeaveHookGuard();
                return r;
            }
            if (cfg.spoofUptime && name[1] == KERN_BOOTTIME) {
                struct timeval now_tv;
                gettimeofday(&now_tv, NULL);
                double up = [cfg currentSpoofedUptime];
                struct timeval boot_tv;
                boot_tv.tv_sec = now_tv.tv_sec - (time_t)up;
                boot_tv.tv_usec = 250000;
                int r = pt_sysctl_write_bytes(oldp, oldlenp, &boot_tv, sizeof(boot_tv));
                PTLeaveHookGuard();
                return r;
            }
        }
    }

    int ret = orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen);
    if (ret == 0 &&
        cfg.tweakEnabled &&
        cfg.enableStealthMode &&
        namelen >= 4 &&
        name[0] == CTL_KERN &&
        name[1] == KERN_PROC &&
        name[2] == KERN_PROC_PID &&
        name[3] == getpid() &&
        oldp != NULL &&
        oldlenp != NULL &&
        *oldlenp >= sizeof(struct kinfo_proc)) {
        struct kinfo_proc *info = (struct kinfo_proc *)oldp;
        info->kp_proc.p_flag &= ~P_TRACED;
    }
    PTLeaveHookGuard();
    return ret;
}

static int (*orig_uname)(struct utsname *) = NULL;
static int hook_uname(struct utsname *buf) {
    int ret = orig_uname(buf);
    if (ret != 0 || !buf || !PTEnterHookGuard()) {
        return ret;
    }
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled) {
        if (cfg.spoofDeviceModel && cfg.deviceMachine.length > 0) {
            strlcpy(buf->machine, cfg.deviceMachine.UTF8String, sizeof(buf->machine));
        }
        if (cfg.spoofDeviceName && cfg.deviceName.length > 0) {
            strlcpy(buf->nodename, cfg.deviceName.UTF8String, sizeof(buf->nodename));
        }
        if (cfg.spoofIOSVersion && cfg.darwinKernelRelease.length > 0) {
            strlcpy(buf->release, cfg.darwinKernelRelease.UTF8String, sizeof(buf->release));
            NSString *verStr = [NSString stringWithFormat:@"Darwin Kernel Version %@: RELEASE_ARM64_%@", cfg.darwinKernelRelease, cfg.kernelTarget];
            strlcpy(buf->version, verStr.UTF8String, sizeof(buf->version));
        }
    }
    PTLeaveHookGuard();
    return ret;
}

static int (*orig_gethostname)(char *, size_t) = NULL;
static int hook_gethostname(char *name, size_t namelen) {
    if (!name || namelen == 0 || !PTEnterHookGuard()) {
        return orig_gethostname(name, namelen);
    }
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofDeviceName && cfg.deviceName.length > 0) {
        strlcpy(name, cfg.deviceName.UTF8String, namelen);
        PTLeaveHookGuard();
        return 0;
    }
    int ret = orig_gethostname(name, namelen);
    PTLeaveHookGuard();
    return ret;
}

static kern_return_t (*orig_host_info)(host_t, host_flavor_t, host_info_t, mach_msg_type_number_t *) = NULL;
static kern_return_t hook_host_info(host_t host, host_flavor_t flavor, host_info_t host_info_out, mach_msg_type_number_t *host_info_outCnt) {
    kern_return_t kr = orig_host_info(host, flavor, host_info_out, host_info_outCnt);
    if (kr != KERN_SUCCESS || !host_info_out || !PTEnterHookGuard()) {
        return kr;
    }
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && flavor == HOST_BASIC_INFO && host_info_outCnt &&
        *host_info_outCnt >= HOST_BASIC_INFO_COUNT) {
        host_basic_info_t basic = (host_basic_info_t)host_info_out;
        if (cfg.spoofRAM) {
            basic->max_mem = cfg.ramBytes;
            basic->memory_size = (cfg.ramBytes > 0xFFFFFFFFULL) ? (natural_t)0x80000000U : (natural_t)cfg.ramBytes;
        }
        if (cfg.spoofCPUCores) {
            int c = (int)cfg.cpuCores;
            basic->max_cpus = c;
            basic->avail_cpus = c;
            basic->physical_cpu = c;
            basic->physical_cpu_max = c;
            basic->logical_cpu = c;
            basic->logical_cpu_max = c;
        }
    }
    PTLeaveHookGuard();
    return kr;
}

static long (*orig_sysconf)(int) = NULL;
static long hook_sysconf(int name) {
    if (!PTEnterHookGuard()) {
        return orig_sysconf(name);
    }
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofCPUCores) {
        if (name == _SC_NPROCESSORS_CONF || name == _SC_NPROCESSORS_ONLN) {
            long c = (long)cfg.cpuCores;
            PTLeaveHookGuard();
            return c;
        }
    }
    long ret = orig_sysconf(name);
    PTLeaveHookGuard();
    return ret;
}

static size_t (*orig_os_proc_available_memory)(void) = NULL;
static size_t hook_os_proc_available_memory(void) {
    size_t realAvail = orig_os_proc_available_memory ? orig_os_proc_available_memory() : 0;
    if (!PTEnterHookGuard()) return realAvail;
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofRAM && cfg.ramBytes > 0) {
        size_t maxPlausible = (size_t)(cfg.ramBytes * 52ULL / 100ULL);
        if (realAvail == 0 || realAvail > maxPlausible) {
            realAvail = (size_t)(cfg.ramBytes * 44ULL / 100ULL);
        }
    }
    PTLeaveHookGuard();
    return realAvail;
}

static int (*orig_clock_gettime)(clockid_t, struct timespec *) = NULL;
static int hook_clock_gettime(clockid_t clk_id, struct timespec *tp) {
    int ret = orig_clock_gettime(clk_id, tp);
    if (ret != 0 || !tp || !PTEnterHookGuard()) {
        return ret;
    }
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofUptime && cfg.hookClockGettimeUptime) {
        if (clk_id == CLOCK_UPTIME_RAW
#ifdef CLOCK_UPTIME_RAW_APPROX
            || clk_id == CLOCK_UPTIME_RAW_APPROX
#endif
            ) {
            double up = [cfg currentSpoofedUptime];
            tp->tv_sec = (time_t)up;
            tp->tv_nsec = (long)((up - (double)tp->tv_sec) * 1e9);
        }
    }
    PTLeaveHookGuard();
    return ret;
}

// ============================================================================
// FUNKCJE C DYSKU I PLIKÓW: statfs, fstatfs, statvfs, fstatvfs, stat, lstat, fstat
// ============================================================================

// Podczas natywnego odczytu Foundation nie stosuj przeliczenia po raz drugi.
static __thread BOOL pt_reading_attributes;

static void pt_adjust_blocks(PTConfig *cfg, uint64_t unit, uint64_t *total,
                             uint64_t *freeBlocks, uint64_t *available) {
    if (cfg.spoofDiskTotal && cfg.diskTotalBytes >= unit) *total = cfg.diskTotalBytes / unit;
    uint64_t reserve = *freeBlocks > *available ? *freeBlocks - *available : 0;
    uint64_t wanted = cfg.spoofDiskFree ? cfg.diskFreeBytes / unit : *available;
    *available = MIN(wanted, *total);
    *freeBlocks = *available + MIN(reserve, *total - *available);
}

static void pt_apply_spoofed_statfs(struct statfs *buf) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (!cfg.tweakEnabled || (!cfg.spoofDiskTotal && !cfg.spoofDiskFree)) return;
    uint64_t total = buf->f_blocks, freeBlocks = buf->f_bfree, available = buf->f_bavail;
    pt_adjust_blocks(cfg, buf->f_bsize ?: 4096, &total, &freeBlocks, &available);
    buf->f_blocks = total;
    buf->f_bfree = freeBlocks;
    buf->f_bavail = available;
}

static void pt_apply_spoofed_statvfs(struct statvfs *buf) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (!cfg.tweakEnabled || (!cfg.spoofDiskTotal && !cfg.spoofDiskFree)) return;
    uint64_t total = buf->f_blocks, freeBlocks = buf->f_bfree, available = buf->f_bavail;
    pt_adjust_blocks(cfg, buf->f_frsize ?: buf->f_bsize ?: 4096, &total, &freeBlocks, &available);
    buf->f_blocks = total;
    buf->f_bfree = freeBlocks;
    buf->f_bavail = available;
}

static int (*orig_statfs)(const char *, struct statfs *) = NULL;
static int hook_statfs(const char *path, struct statfs *buf) {
    int ret = orig_statfs(path, buf);
    if (ret == 0 && buf && !pt_reading_attributes && PTEnterHookGuard()) {
        pt_apply_spoofed_statfs(buf);
        PTLeaveHookGuard();
    }
    return ret;
}

static int (*orig_fstatfs)(int, struct statfs *) = NULL;
static int hook_fstatfs(int fd, struct statfs *buf) {
    int ret = orig_fstatfs(fd, buf);
    if (ret == 0 && buf && !pt_reading_attributes && PTEnterHookGuard()) {
        pt_apply_spoofed_statfs(buf);
        PTLeaveHookGuard();
    }
    return ret;
}

static int (*orig_statvfs)(const char *, struct statvfs *) = NULL;
static int hook_statvfs(const char *path, struct statvfs *buf) {
    int ret = orig_statvfs(path, buf);
    if (ret == 0 && buf && !pt_reading_attributes && PTEnterHookGuard()) {
        pt_apply_spoofed_statvfs(buf);
        PTLeaveHookGuard();
    }
    return ret;
}

static int (*orig_fstatvfs)(int, struct statvfs *) = NULL;
static int hook_fstatvfs(int fd, struct statvfs *buf) {
    int ret = orig_fstatvfs(fd, buf);
    if (ret == 0 && buf && !pt_reading_attributes && PTEnterHookGuard()) {
        pt_apply_spoofed_statvfs(buf);
        PTLeaveHookGuard();
    }
    return ret;
}

static bool pt_should_spoof_timestamp_for_cpath(const char *path, PTConfig *cfg) {
    if (!cfg.tweakEnabled || !cfg.spoofFileTimestamps) return false;
    if (!path) return !cfg.spoofSystemPathsTimestampsOnly;
    if (strstr(path, "PrivacyToolkit") != NULL) return false;
    if (!cfg.spoofSystemPathsTimestampsOnly) {
        return true;
    }
    NSString *containerRoot = [PTConfig containerRootPath];
    if (containerRoot.length > 0 && strncmp(path, containerRoot.UTF8String, strlen(containerRoot.UTF8String)) == 0) {
        return false;
    }
    return true;
}

static int64_t pt_system_mtime;

static void pt_apply_spoofed_stat_times(struct stat *st, int64_t epoch) {
    int64_t now = time(NULL);
    struct timespec *fields[] = { &st->st_atimespec, &st->st_mtimespec, &st->st_ctimespec, &st->st_birthtimespec };
    for (unsigned i = 0; i < 4; ++i) {
        fields[i]->tv_sec = pt_shift_file_time(fields[i]->tv_sec, pt_system_mtime, epoch, now);
    }
}

static id pt_shift_date(id value, PTConfig *cfg) {
    if (![value isKindOfClass:NSDate.class]) return value;
    int64_t seconds = (int64_t)[value timeIntervalSince1970];
    int64_t shifted = pt_shift_file_time(seconds, pt_system_mtime, cfg.fileTimestampEpoch, time(NULL));
    return [value dateByAddingTimeInterval:(double)shifted - seconds];
}

static int (*orig_stat)(const char *, struct stat *) = NULL;
static int hook_stat(const char *path, struct stat *buf) {
    if (path && PTEnterHookGuard()) {
        if (PTShouldHideMobileProvisionPath(path)) {
            PTLeaveHookGuard();
            errno = ENOENT;
            return -1;
        }
        PTLeaveHookGuard();
    }
    int ret = orig_stat(path, buf);
    if (ret == 0 && buf && !pt_reading_attributes && PTEnterHookGuard()) {
        PTConfig *cfg = [PTConfig sharedConfig];
        if (pt_should_spoof_timestamp_for_cpath(path, cfg)) {
            pt_apply_spoofed_stat_times(buf, cfg.fileTimestampEpoch);
        }
        PTLeaveHookGuard();
    }
    return ret;
}

static int (*orig_lstat)(const char *, struct stat *) = NULL;
static int hook_lstat(const char *path, struct stat *buf) {
    if (path && PTEnterHookGuard()) {
        if (PTShouldHideMobileProvisionPath(path)) {
            PTLeaveHookGuard();
            errno = ENOENT;
            return -1;
        }
        PTLeaveHookGuard();
    }
    int ret = orig_lstat(path, buf);
    if (ret == 0 && buf && !pt_reading_attributes && PTEnterHookGuard()) {
        PTConfig *cfg = [PTConfig sharedConfig];
        if (pt_should_spoof_timestamp_for_cpath(path, cfg)) {
            pt_apply_spoofed_stat_times(buf, cfg.fileTimestampEpoch);
        }
        PTLeaveHookGuard();
    }
    return ret;
}

static int (*orig_fstatat)(int, const char *, struct stat *, int) = NULL;
static int hook_fstatat(int dirfd, const char *path, struct stat *buf, int flag) {
    if (path && PTEnterHookGuard()) {
        if (PTShouldHideMobileProvisionPath(path)) {
            PTLeaveHookGuard();
            errno = ENOENT;
            return -1;
        }
        PTLeaveHookGuard();
    }
    int ret = orig_fstatat(dirfd, path, buf, flag);
    if (ret == 0 && buf && !pt_reading_attributes && PTEnterHookGuard()) {
        PTConfig *cfg = [PTConfig sharedConfig];
        if (pt_should_spoof_timestamp_for_cpath(path, cfg)) {
            pt_apply_spoofed_stat_times(buf, cfg.fileTimestampEpoch);
        }
        PTLeaveHookGuard();
    }
    return ret;
}

static int (*orig_fstat)(int, struct stat *) = NULL;
static int hook_fstat(int fd, struct stat *buf) {
    int ret = orig_fstat(fd, buf);
    if (ret == 0 && buf && !pt_reading_attributes && PTEnterHookGuard()) {
        PTConfig *cfg = [PTConfig sharedConfig];
        char path[MAXPATHLEN];
        int saved = errno;
        if (cfg.tweakEnabled && cfg.spoofFileTimestamps && fcntl(fd, F_GETPATH, path) == 0 &&
            pt_should_spoof_timestamp_for_cpath(path, cfg)) {
            pt_apply_spoofed_stat_times(buf, cfg.fileTimestampEpoch);
        }
        errno = saved;
        PTLeaveHookGuard();
    }
    return ret;
}

// ============================================================================
// MOBILEGESTALT (MGCopyAnswer - jeśli importowane przez aplikację/SDK)
// ============================================================================

static CFTypeRef (*orig_MGCopyAnswer)(CFStringRef) = NULL;
static CFTypeRef hook_MGCopyAnswer(CFStringRef question) {
    if (!question || !PTEnterHookGuard()) {
        return orig_MGCopyAnswer ? orig_MGCopyAnswer(question) : NULL;
    }
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled) {
        NSString *q = (__bridge NSString *)question;
        if (cfg.spoofDeviceModel) {
            if ([q isEqualToString:@"ProductType"]) {
                CFTypeRef r = CFStringCreateCopy(kCFAllocatorDefault, (__bridge CFStringRef)(cfg.deviceMachine ?: @"iPhone15,4"));
                PTLeaveHookGuard();
                return r;
            }
            if ([q isEqualToString:@"HWModelStr"]) {
                CFTypeRef r = CFStringCreateCopy(kCFAllocatorDefault, (__bridge CFStringRef)(cfg.deviceBoardModel ?: @"D37AP"));
                PTLeaveHookGuard();
                return r;
            }
        }
        if (cfg.spoofIOSVersion && [q isEqualToString:@"ProductVersion"]) {
            CFTypeRef r = CFStringCreateCopy(kCFAllocatorDefault, (__bridge CFStringRef)(cfg.iosVersion ?: @"17.6.1"));
            PTLeaveHookGuard();
            return r;
        }
        if (cfg.spoofBuildNumber && [q isEqualToString:@"BuildVersion"]) {
            CFTypeRef r = CFStringCreateCopy(kCFAllocatorDefault, (__bridge CFStringRef)(cfg.iosBuildNumber ?: @"21G93"));
            PTLeaveHookGuard();
            return r;
        }
        if (cfg.spoofDeviceName && ([q isEqualToString:@"UserAssignedDeviceName"] || [q isEqualToString:@"ComputerName"])) {
            CFTypeRef r = CFStringCreateCopy(kCFAllocatorDefault, (__bridge CFStringRef)(cfg.deviceName ?: @"iPhone"));
            PTLeaveHookGuard();
            return r;
        }
    }
    CFTypeRef res = orig_MGCopyAnswer ? orig_MGCopyAnswer(question) : NULL;
    PTLeaveHookGuard();
    return res;
}

// ============================================================================
// METAL GPU SPOOFING (MTLCreateSystemDefaultDevice)
// ============================================================================

@interface PTMTLDeviceProxy : NSProxy
@property (nonatomic, strong) id<MTLDevice> realDevice;
- (instancetype)initWithDevice:(id<MTLDevice>)device;
@end

@implementation PTMTLDeviceProxy
- (instancetype)initWithDevice:(id<MTLDevice>)device {
    _realDevice = device;
    return self;
}
- (NSString *)name {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofMetalGPU && cfg.metalGPUName.length > 0) {
        return cfg.metalGPUName;
    }
    return [_realDevice name];
}
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    return [(NSObject *)_realDevice methodSignatureForSelector:sel];
}
- (void)forwardInvocation:(NSInvocation *)invocation {
    [invocation invokeWithTarget:_realDevice];
}
- (BOOL)respondsToSelector:(SEL)aSelector {
    return [_realDevice respondsToSelector:aSelector];
}
- (BOOL)conformsToProtocol:(Protocol *)aProtocol {
    return [_realDevice conformsToProtocol:aProtocol];
}
@end

// Metal przekazuje własność (+1). Dotyczy to zarówno oryginału, jak i proxy.
static __typeof__(&MTLCreateSystemDefaultDevice) orig_MTLCreateSystemDefaultDevice = NULL;
static id<MTLDevice> hook_MTLCreateSystemDefaultDevice(void) NS_RETURNS_RETAINED {
    id<MTLDevice> realDev = orig_MTLCreateSystemDefaultDevice ? orig_MTLCreateSystemDefaultDevice() : nil;
    if (!realDev) return nil;
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofMetalGPU) {
        return (id<MTLDevice>)[[PTMTLDeviceProxy alloc] initWithDevice:realDev];
    }
    return realDev;
}

// ============================================================================
// OBJECTIVE-C: UIDevice, NSProcessInfo, NSFileManager, NSURL, SystemVersion.plist
// ============================================================================

static IMP orig_UIDevice_model = NULL;
static NSString *hook_UIDevice_model(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofDeviceModel && cfg.deviceModelFamily.length > 0) {
        return cfg.deviceModelFamily;
    }
    return ((NSString *(*)(id, SEL))orig_UIDevice_model)(self, _cmd);
}

static IMP orig_UIDevice_localizedModel = NULL;
static NSString *hook_UIDevice_localizedModel(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofDeviceModel && cfg.deviceModelFamily.length > 0) {
        return cfg.deviceModelFamily;
    }
    return ((NSString *(*)(id, SEL))orig_UIDevice_localizedModel)(self, _cmd);
}

// Systemowe testy dostępności API i timery UIKit muszą widzieć wersję i czas hosta.
static IMP orig_UIDevice_systemVersion = NULL;
static NSString *hook_UIDevice_systemVersion(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofIOSVersion && cfg.iosVersion.length > 0 &&
        !PTIsAddressInDyldSharedCache(__builtin_return_address(0))) {
        return cfg.iosVersion;
    }
    return ((NSString *(*)(id, SEL))orig_UIDevice_systemVersion)(self, _cmd);
}

static IMP orig_UIDevice_name = NULL;
static NSString *hook_UIDevice_name(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofDeviceName && cfg.deviceName.length > 0) {
        return cfg.deviceName;
    }
    return ((NSString *(*)(id, SEL))orig_UIDevice_name)(self, _cmd);
}

static IMP orig_UIDevice_batteryLevel = NULL;
static float hook_UIDevice_batteryLevel(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofBatteryLevel) {
        return cfg.batteryLevel;
    }
    return ((float (*)(id, SEL))orig_UIDevice_batteryLevel)(self, _cmd);
}

static IMP orig_UIDevice_batteryState = NULL;
static UIDeviceBatteryState hook_UIDevice_batteryState(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofBatteryState) {
        return (UIDeviceBatteryState)cfg.batteryState;
    }
    return ((UIDeviceBatteryState (*)(id, SEL))orig_UIDevice_batteryState)(self, _cmd);
}

// NSProcessInfo
static NSOperatingSystemVersion pt_parse_os_version(NSString *verStr) {
    NSArray<NSString *> *parts = [verStr componentsSeparatedByString:@"."];
    NSOperatingSystemVersion v = {17, 6, 1};
    if (parts.count >= 1) v.majorVersion = [parts[0] integerValue];
    v.minorVersion = (parts.count >= 2) ? [parts[1] integerValue] : 0;
    v.patchVersion = (parts.count >= 3) ? [parts[2] integerValue] : 0;
    return v;
}

static NSOperatingSystemVersion hook_NSProcessInfo_operatingSystemVersion(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofIOSVersion && cfg.iosVersion.length > 0 &&
        !PTIsAddressInDyldSharedCache(__builtin_return_address(0))) {
        return pt_parse_os_version(cfg.iosVersion);
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    if (orig) {
        return ((NSOperatingSystemVersion (*)(id, SEL))orig)(self, _cmd);
    }
    NSOperatingSystemVersion fallback = {17, 6, 1};
    return fallback;
}

static NSString *hook_NSProcessInfo_operatingSystemVersionString(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && (cfg.spoofIOSVersion || cfg.spoofBuildNumber) &&
        !PTIsAddressInDyldSharedCache(__builtin_return_address(0))) {
        NSString *ver = cfg.spoofIOSVersion ? cfg.iosVersion : [[UIDevice currentDevice] systemVersion];
        NSString *bld = cfg.spoofBuildNumber ? cfg.iosBuildNumber : @"21G93";
        return [NSString stringWithFormat:@"Version %@ (Build %@)", ver, bld];
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSString *(*)(id, SEL))orig)(self, _cmd) : @"";
}

static NSString *hook_NSProcessInfo_hostName(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofDeviceName && cfg.deviceName.length > 0) {
        return cfg.deviceName;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSString *(*)(id, SEL))orig)(self, _cmd) : @"localhost";
}

static unsigned long long hook_NSProcessInfo_physicalMemory(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofRAM && cfg.ramBytes > 0) {
        return (unsigned long long)cfg.ramBytes;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((unsigned long long (*)(id, SEL))orig)(self, _cmd) : 6442450944ULL;
}

static NSUInteger hook_NSProcessInfo_processorCount(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofCPUCores && cfg.cpuCores > 0) {
        return (NSUInteger)cfg.cpuCores;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSUInteger (*)(id, SEL))orig)(self, _cmd) : 6;
}

static NSUInteger hook_NSProcessInfo_activeProcessorCount(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofCPUCores && cfg.cpuCores > 0) {
        return (NSUInteger)cfg.cpuCores;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSUInteger (*)(id, SEL))orig)(self, _cmd) : 6;
}

static NSTimeInterval hook_NSProcessInfo_systemUptime(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofUptime && !PTIsAddressInDyldSharedCache(__builtin_return_address(0))) {
        return [cfg currentSpoofedUptime];
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSTimeInterval (*)(id, SEL))orig)(self, _cmd) : 3600.0;
}

static NSProcessInfoThermalState hook_NSProcessInfo_thermalState(id self, SEL _cmd) {
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && cfg.spoofThermalState) {
        return (NSProcessInfoThermalState)cfg.thermalState;
    }
    IMP orig = PTOriginalIMP(self, _cmd);
    return orig ? ((NSProcessInfoThermalState (*)(id, SEL))orig)(self, _cmd) : NSProcessInfoThermalStateNominal;
}

static inline uint64_t pt_align_4k(uint64_t bytes) {
    return (bytes / 4096ULL) * 4096ULL;
}

// Zagnieżdżone metody Foundation mogą korzystać z tych samych API.
#define PT_NATIVE_READ(result, call) do { \
    if (pt_reading_attributes) return (call); \
    pt_reading_attributes = YES; \
    @try { result = (call); } @finally { pt_reading_attributes = NO; } \
} while (0)

static IMP orig_NSFM_attributesOfFileSystem = NULL;
static NSDictionary *hook_NSFM_attributesOfFileSystem(id self, SEL _cmd, NSString *path, NSError **error) {
    NSDictionary *orig;
    PT_NATIVE_READ(orig, ((NSDictionary *(*)(id, SEL, NSString *, NSError **))orig_NSFM_attributesOfFileSystem)(self, _cmd, path, error));
    PTConfig *cfg = [PTConfig sharedConfig];
    if (!orig || !cfg.tweakEnabled || (!cfg.spoofDiskTotal && !cfg.spoofDiskFree)) return orig;
    NSMutableDictionary *mut = [orig mutableCopy];
    if (cfg.spoofDiskTotal) mut[NSFileSystemSize] = @(pt_align_4k(cfg.diskTotalBytes));
    uint64_t total = [mut[NSFileSystemSize] unsignedLongLongValue];
    uint64_t available = cfg.spoofDiskFree ? pt_align_4k(cfg.diskFreeBytes) : [orig[NSFileSystemFreeSize] unsignedLongLongValue];
    if (orig[NSFileSystemFreeSize]) mut[NSFileSystemFreeSize] = @(MIN(available, total));
    return [mut copy];
}

static IMP orig_NSFM_attributesOfItem = NULL;
static NSDictionary *hook_NSFM_attributesOfItem(id self, SEL _cmd, NSString *path, NSError **error) {
    if (PTShouldHideMobileProvisionNSString(path)) {
        if (error) {
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError userInfo:nil];
        }
        return nil;
    }
    NSDictionary *orig;
    PT_NATIVE_READ(orig, ((NSDictionary *(*)(id, SEL, NSString *, NSError **))orig_NSFM_attributesOfItem)(self, _cmd, path, error));
    PTConfig *cfg = [PTConfig sharedConfig];
    if (!orig || !pt_should_spoof_timestamp_for_cpath(path.fileSystemRepresentation, cfg)) return orig;
    NSMutableDictionary *mut = [orig mutableCopy];
    for (NSString *key in @[NSFileCreationDate, NSFileModificationDate])
        if (orig[key]) mut[key] = pt_shift_date(orig[key], cfg);
    return [mut copy];
}

static id pt_resource_value(NSURL *url, NSURLResourceKey key, id raw, PTConfig *cfg, NSNumber *nativeFree) {
    if (!raw || !cfg.tweakEnabled || !url.isFileURL) return raw;
    if ([key isEqual:NSURLCreationDateKey] || [key isEqual:NSURLContentModificationDateKey] ||
        [key isEqual:NSURLContentAccessDateKey] || [key isEqual:NSURLAttributeModificationDateKey]) {
        return pt_should_spoof_timestamp_for_cpath(url.fileSystemRepresentation, cfg) ? pt_shift_date(raw, cfg) : raw;
    }
    if ((!cfg.spoofDiskTotal && !cfg.spoofDiskFree) || ![raw isKindOfClass:NSNumber.class]) return raw;
    uint64_t total = pt_align_4k(cfg.diskTotalBytes);
    if ([key isEqual:NSURLVolumeTotalCapacityKey]) return cfg.spoofDiskTotal ? @(total) : raw;
    BOOL plain = [key isEqual:NSURLVolumeAvailableCapacityKey];
    if (!plain && ![key isEqual:NSURLVolumeAvailableCapacityForImportantUsageKey] &&
        ![key isEqual:NSURLVolumeAvailableCapacityForOpportunisticUsageKey]) return raw;
    uint64_t original = [raw unsignedLongLongValue];
    uint64_t base = original;
    BOOL needBase = !plain && cfg.spoofDiskFree;
    if (needBase && [nativeFree isKindOfClass:NSNumber.class]) {
        base = nativeFree.unsignedLongLongValue;
        needBase = NO;
    }
    if (needBase || !cfg.spoofDiskTotal) {
        struct statfs fs;
        const char *path = url.fileSystemRepresentation;
        if (!path || !orig_statfs || orig_statfs(path, &fs) != 0) return raw;
        if (needBase) base = fs.f_bavail * (uint64_t)fs.f_bsize;
        if (!cfg.spoofDiskTotal) total = fs.f_blocks * (uint64_t)fs.f_bsize;
    }
    if (!cfg.spoofDiskFree) return @(MIN(total, original));
    return @(pt_usage_capacity(total, pt_align_4k(cfg.diskFreeBytes), base, original));
}

static IMP orig_NSURL_getResourceValue = NULL;
static BOOL hook_NSURL_getResourceValue(NSURL *self, SEL _cmd, id *value, NSURLResourceKey key, NSError **error) {
    BOOL ok;
    PT_NATIVE_READ(ok, ((BOOL (*)(NSURL *, SEL, id *, NSURLResourceKey, NSError **))orig_NSURL_getResourceValue)(self, _cmd, value, key, error));
    if (ok && value && key) *value = pt_resource_value(self, key, *value, [PTConfig sharedConfig], nil);
    return ok;
}

static IMP orig_NSURL_resourceValuesForKeys = NULL;
static NSDictionary *hook_NSURL_resourceValuesForKeys(NSURL *self, SEL _cmd, NSArray<NSURLResourceKey> *keys, NSError **error) {
    NSDictionary *orig;
    PT_NATIVE_READ(orig, ((NSDictionary *(*)(NSURL *, SEL, NSArray *, NSError **))orig_NSURL_resourceValuesForKeys)(self, _cmd, keys, error));
    PTConfig *cfg = [PTConfig sharedConfig];
    if (!orig || !cfg.tweakEnabled || !self.isFileURL) return orig;
    NSMutableDictionary *mut = [orig mutableCopy];
    for (NSURLResourceKey key in keys) {
        if (orig[key]) mut[key] = pt_resource_value(self, key, orig[key], cfg, orig[NSURLVolumeAvailableCapacityKey]);
    }
    return [mut copy];
}
#undef PT_NATIVE_READ

// Odczyt /System/Library/CoreServices/SystemVersion.plist przez NSDictionary / NSData
static BOOL pt_is_system_version_plist(NSString *path) {
    if (!path) return NO;
    return [path hasSuffix:@"/System/Library/CoreServices/SystemVersion.plist"] ||
           [path hasSuffix:@"CoreServices/SystemVersion.plist"];
}

static NSDictionary *pt_build_fake_system_version_dict(NSDictionary *base) {
    PTConfig *cfg = [PTConfig sharedConfig];
    NSMutableDictionary *mut = base ? [base mutableCopy] : [NSMutableDictionary dictionaryWithDictionary:@{
        @"ProductName": @"iPhone OS",
        @"ProductCopyright": @"1983-2026 Apple Inc."
    }];
    if (cfg.spoofIOSVersion && cfg.iosVersion.length > 0) {
        mut[@"ProductVersion"] = cfg.iosVersion;
        mut[@"iOSSupportVersion"] = cfg.iosVersion;
    }
    if (cfg.spoofBuildNumber && cfg.iosBuildNumber.length > 0) {
        mut[@"ProductBuildVersion"] = cfg.iosBuildNumber;
    }
    return [mut copy];
}

static IMP orig_NSDict_dictWithContentsOfFile = NULL;
static NSDictionary *hook_NSDict_dictWithContentsOfFile(id self, SEL _cmd, NSString *path) {
    NSDictionary *orig = ((NSDictionary *(*)(id, SEL, NSString *))orig_NSDict_dictWithContentsOfFile)(self, _cmd, path);
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && (cfg.spoofIOSVersion || cfg.spoofBuildNumber) && pt_is_system_version_plist(path)) {
        return pt_build_fake_system_version_dict(orig);
    }
    return orig;
}

static IMP orig_NSDict_dictWithContentsOfURL = NULL;
static NSDictionary *hook_NSDict_dictWithContentsOfURL(id self, SEL _cmd, NSURL *url) {
    NSDictionary *orig = ((NSDictionary *(*)(id, SEL, NSURL *))orig_NSDict_dictWithContentsOfURL)(self, _cmd, url);
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && (cfg.spoofIOSVersion || cfg.spoofBuildNumber) && url.isFileURL && pt_is_system_version_plist(url.path)) {
        return pt_build_fake_system_version_dict(orig);
    }
    return orig;
}

static IMP orig_NSData_dataWithContentsOfFile = NULL;
static NSData *hook_NSData_dataWithContentsOfFile(id self, SEL _cmd, NSString *path) {
    if (PTShouldHideMobileProvisionNSString(path)) {
        return nil;
    }
    NSData *orig = ((NSData *(*)(id, SEL, NSString *))orig_NSData_dataWithContentsOfFile)(self, _cmd, path);
    PTConfig *cfg = [PTConfig sharedConfig];
    if (cfg.tweakEnabled && (cfg.spoofIOSVersion || cfg.spoofBuildNumber) && pt_is_system_version_plist(path)) {
        NSDictionary *parsed = orig ? [NSPropertyListSerialization propertyListWithData:orig options:0 format:NULL error:nil] : nil;
        NSDictionary *fake = pt_build_fake_system_version_dict([parsed isKindOfClass:[NSDictionary class]] ? parsed : nil);
        NSData *plistData = [NSPropertyListSerialization dataWithPropertyList:fake format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
        if (plistData) return plistData;
    }
    return orig;
}

void PTInstallDeviceAndOSHooks(void) {
    struct stat reference;
    if (stat("/System/Library/CoreServices/SystemVersion.plist", &reference) == 0)
        pt_system_mtime = reference.st_mtimespec.tv_sec;
    // Rejestracja przebindowań C
    PTRebindSymbol("sysctlbyname", (void *)&sysctlbyname, (void *)&hook_sysctlbyname, (void **)&orig_sysctlbyname);
    PTRebindSymbol("sysctl", (void *)&sysctl, (void *)&hook_sysctl, (void **)&orig_sysctl);
    PTRebindSymbol("uname", (void *)&uname, (void *)&hook_uname, (void **)&orig_uname);
    PTRebindSymbol("gethostname", (void *)&gethostname, (void *)&hook_gethostname, (void **)&orig_gethostname);
    PTRebindSymbol("host_info", (void *)&host_info, (void *)&hook_host_info, (void **)&orig_host_info);
    PTRebindSymbol("sysconf", (void *)&sysconf, (void *)&hook_sysconf, (void **)&orig_sysconf);
    PTRebindSymbol("clock_gettime", (void *)&clock_gettime, (void *)&hook_clock_gettime, (void **)&orig_clock_gettime);
    PTRebindSymbol("statfs", (void *)&statfs, (void *)&hook_statfs, (void **)&orig_statfs);
    PTRebindSymbol("fstatfs", (void *)&fstatfs, (void *)&hook_fstatfs, (void **)&orig_fstatfs);
    PTRebindSymbol("statvfs", (void *)&statvfs, (void *)&hook_statvfs, (void **)&orig_statvfs);
    PTRebindSymbol("fstatvfs", (void *)&fstatvfs, (void *)&hook_fstatvfs, (void **)&orig_fstatvfs);
    PTRebindSymbol("stat", (void *)&stat, (void *)&hook_stat, (void **)&orig_stat);
    PTRebindSymbol("lstat", (void *)&lstat, (void *)&hook_lstat, (void **)&orig_lstat);
    PTRebindSymbol("fstatat", (void *)&fstatat, (void *)&hook_fstatat, (void **)&orig_fstatat);
    PTRebindSymbol("fstat", (void *)&fstat, (void *)&hook_fstat, (void **)&orig_fstat);

    void *availMemSym = dlsym(RTLD_DEFAULT, "os_proc_available_memory");
    if (availMemSym) {
        PTRebindSymbol("os_proc_available_memory", availMemSym, (void *)&hook_os_proc_available_memory, (void **)&orig_os_proc_available_memory);
    }

    void *mgSym = dlsym(RTLD_DEFAULT, "MGCopyAnswer");
    if (mgSym) {
        PTRebindSymbol("MGCopyAnswer", mgSym, (void *)&hook_MGCopyAnswer, (void **)&orig_MGCopyAnswer);
    }

    PTRebindSymbol("MTLCreateSystemDefaultDevice", (void *)&MTLCreateSystemDefaultDevice, (void *)&hook_MTLCreateSystemDefaultDevice, (void **)&orig_MTLCreateSystemDefaultDevice);

    // Hooki Objective-C
    Class uiDeviceCls = [UIDevice class];
    PTHookInstanceMethod(uiDeviceCls, @selector(model), (IMP)hook_UIDevice_model, &orig_UIDevice_model);
    PTHookInstanceMethod(uiDeviceCls, @selector(localizedModel), (IMP)hook_UIDevice_localizedModel, &orig_UIDevice_localizedModel);
    PTHookInstanceMethod(uiDeviceCls, @selector(systemVersion), (IMP)hook_UIDevice_systemVersion, &orig_UIDevice_systemVersion);
    PTHookInstanceMethod(uiDeviceCls, @selector(name), (IMP)hook_UIDevice_name, &orig_UIDevice_name);
    PTHookInstanceMethod(uiDeviceCls, @selector(batteryLevel), (IMP)hook_UIDevice_batteryLevel, &orig_UIDevice_batteryLevel);
    PTHookInstanceMethod(uiDeviceCls, @selector(batteryState), (IMP)hook_UIDevice_batteryState, &orig_UIDevice_batteryState);

    // Hookujemy zarówno klasę bazową NSProcessInfo, jak i konkretną podklasę klastra Swift Foundation (_NSSwiftProcessInfo na iOS 18-27+)!
    Class procInfoCls = [NSProcessInfo class];
    NSProcessInfo *procInst = [NSProcessInfo processInfo];
    PTHookClassClusterInstanceMethods(procInfoCls, procInst, @selector(operatingSystemVersion), (IMP)hook_NSProcessInfo_operatingSystemVersion);
    PTHookClassClusterInstanceMethods(procInfoCls, procInst, @selector(operatingSystemVersionString), (IMP)hook_NSProcessInfo_operatingSystemVersionString);
    PTHookClassClusterInstanceMethods(procInfoCls, procInst, @selector(hostName), (IMP)hook_NSProcessInfo_hostName);
    PTHookClassClusterInstanceMethods(procInfoCls, procInst, @selector(physicalMemory), (IMP)hook_NSProcessInfo_physicalMemory);
    PTHookClassClusterInstanceMethods(procInfoCls, procInst, @selector(processorCount), (IMP)hook_NSProcessInfo_processorCount);
    PTHookClassClusterInstanceMethods(procInfoCls, procInst, @selector(activeProcessorCount), (IMP)hook_NSProcessInfo_activeProcessorCount);
    PTHookClassClusterInstanceMethods(procInfoCls, procInst, @selector(systemUptime), (IMP)hook_NSProcessInfo_systemUptime);
    PTHookClassClusterInstanceMethods(procInfoCls, procInst, @selector(thermalState), (IMP)hook_NSProcessInfo_thermalState);

    Class nsfmCls = [NSFileManager class];
    PTHookInstanceMethod(nsfmCls, @selector(attributesOfFileSystemForPath:error:), (IMP)hook_NSFM_attributesOfFileSystem, &orig_NSFM_attributesOfFileSystem);
    PTHookInstanceMethod(nsfmCls, @selector(attributesOfItemAtPath:error:), (IMP)hook_NSFM_attributesOfItem, &orig_NSFM_attributesOfItem);

    Class nsurlCls = [NSURL class];
    PTHookInstanceMethod(nsurlCls, @selector(getResourceValue:forKey:error:), (IMP)hook_NSURL_getResourceValue, &orig_NSURL_getResourceValue);
    PTHookInstanceMethod(nsurlCls, @selector(resourceValuesForKeys:error:), (IMP)hook_NSURL_resourceValuesForKeys, &orig_NSURL_resourceValuesForKeys);

    PTHookClassMethod([NSDictionary class], @selector(dictionaryWithContentsOfFile:), (IMP)hook_NSDict_dictWithContentsOfFile, &orig_NSDict_dictWithContentsOfFile);
    PTHookClassMethod([NSDictionary class], @selector(dictionaryWithContentsOfURL:), (IMP)hook_NSDict_dictWithContentsOfURL, &orig_NSDict_dictWithContentsOfURL);
    PTHookClassMethod([NSData class], @selector(dataWithContentsOfFile:), (IMP)hook_NSData_dataWithContentsOfFile, &orig_NSData_dataWithContentsOfFile);
}

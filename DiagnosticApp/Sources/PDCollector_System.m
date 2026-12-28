#import "PDCollector.h"
#import "PDLocalization.h"

#import <Metal/Metal.h>
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <mach/host_info.h>
#include <mach/mach.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <sys/utsname.h>
#include <time.h>
#include <unistd.h>

static NSString *pd_read_sysctlbyname_str(const char *name) {
    size_t len = 0;
    if (sysctlbyname(name, NULL, &len, NULL, 0) != 0 || len == 0) {
        return PDL(@"(error/missing)", @"(błąd/brak)");
    }
    char *buf = (char *)calloc(1, len + 1);
    if (!buf) return @"(oom)";
    NSString *res = PDL(@"(error)", @"(błąd)");
    if (sysctlbyname(name, buf, &len, NULL, 0) == 0) {
        res = [NSString stringWithUTF8String:buf] ?: PDL(@"(non-UTF8)", @"(nie-UTF8)");
    }
    free(buf);
    return res;
}

static NSString *pd_read_sysctl_mib_str(int mib0, int mib1) {
    int mib[2] = { mib0, mib1 };
    size_t len = 0;
    if (sysctl(mib, 2, NULL, &len, NULL, 0) != 0 || len == 0) {
        return PDL(@"(error/missing)", @"(błąd/brak)");
    }
    char *buf = (char *)calloc(1, len + 1);
    if (!buf) return @"(oom)";
    NSString *res = PDL(@"(error)", @"(błąd)");
    if (sysctl(mib, 2, buf, &len, NULL, 0) == 0) {
        res = [NSString stringWithUTF8String:buf] ?: PDL(@"(non-UTF8)", @"(nie-UTF8)");
    }
    free(buf);
    return res;
}

void PDCollectSystemAndHardwareProbes(NSMutableArray<PDProbeEntry *> *out) {
    NSString *cat = PDL(@"1. Hardware, OS & Resources", @"1. Sprzęt, System i Zasoby");

    // --- 1. MODEL TELEFONU + GPU ---
    [out addObject:[PDProbeEntry entryWithId:@"model.sysctlbyname.hw_machine"
                                    category:cat
                               parameterName:PDL(@"Device Model", @"Model telefonu")
                                 apiCallName:@"sysctlbyname(\"hw.machine\")"
                                    rawValue:pd_read_sysctlbyname_str("hw.machine")]];

    [out addObject:[PDProbeEntry entryWithId:@"model.sysctlbyname.hw_model"
                                    category:cat
                               parameterName:PDL(@"Device Model (Board)", @"Model telefonu (Board)")
                                 apiCallName:@"sysctlbyname(\"hw.model\")"
                                    rawValue:pd_read_sysctlbyname_str("hw.model")]];

    [out addObject:[PDProbeEntry entryWithId:@"model.sysctl.ctl_hw_machine"
                                    category:cat
                               parameterName:PDL(@"Device Model", @"Model telefonu")
                                 apiCallName:@"sysctl([CTL_HW, HW_MACHINE])"
                                    rawValue:pd_read_sysctl_mib_str(CTL_HW, HW_MACHINE)]];

    [out addObject:[PDProbeEntry entryWithId:@"model.sysctl.ctl_hw_model"
                                    category:cat
                               parameterName:PDL(@"Device Model (Board)", @"Model telefonu (Board)")
                                 apiCallName:@"sysctl([CTL_HW, HW_MODEL])"
                                    rawValue:pd_read_sysctl_mib_str(CTL_HW, HW_MODEL)]];

    struct utsname uts;
    memset(&uts, 0, sizeof(uts));
    int unameOk = uname(&uts);
    [out addObject:[PDProbeEntry entryWithId:@"model.uname.machine"
                                    category:cat
                               parameterName:PDL(@"Device Model", @"Model telefonu")
                                 apiCallName:@"uname(&uts).machine"
                                    rawValue:(unameOk == 0) ? [NSString stringWithUTF8String:uts.machine] : PDL(@"(error)", @"(błąd)")]];

    UIDevice *dev = [UIDevice currentDevice];
    [out addObject:[PDProbeEntry entryWithId:@"model.uidevice.model"
                                    category:cat
                               parameterName:PDL(@"Device Model", @"Model telefonu")
                                 apiCallName:@"-[UIDevice model]"
                                    rawValue:dev.model ?: @"(nil)"]];

    [out addObject:[PDProbeEntry entryWithId:@"model.uidevice.localizedModel"
                                    category:cat
                               parameterName:PDL(@"Device Model", @"Model telefonu")
                                 apiCallName:@"-[UIDevice localizedModel]"
                                    rawValue:dev.localizedModel ?: @"(nil)"]];

    id<MTLDevice> mtl = MTLCreateSystemDefaultDevice();
    [out addObject:[PDProbeEntry entryWithId:@"model.metal.gpu_name"
                                    category:cat
                               parameterName:PDL(@"Metal GPU", @"GPU Metal")
                                 apiCallName:@"MTLCreateSystemDefaultDevice().name"
                                    rawValue:mtl ? (mtl.name ?: @"(nil)") : PDL(@"(no Metal)", @"(brak Metal)")]];

    // --- 2. WERSJA iOS & 3. NUMER KOMPILACJI ---
    [out addObject:[PDProbeEntry entryWithId:@"ios.uidevice.systemVersion"
                                    category:cat
                               parameterName:PDL(@"iOS Version", @"Wersja iOS")
                                 apiCallName:@"-[UIDevice systemVersion]"
                                    rawValue:dev.systemVersion ?: @"(nil)"]];

    NSProcessInfo *pi = [NSProcessInfo processInfo];
    NSOperatingSystemVersion osv = pi.operatingSystemVersion;
    [out addObject:[PDProbeEntry entryWithId:@"ios.processinfo.osVersion"
                                    category:cat
                               parameterName:PDL(@"iOS Version", @"Wersja iOS")
                                 apiCallName:@"-[NSProcessInfo operatingSystemVersion]"
                                    rawValue:[NSString stringWithFormat:@"%ld.%ld.%ld", (long)osv.majorVersion, (long)osv.minorVersion, (long)osv.patchVersion]]];

    [out addObject:[PDProbeEntry entryWithId:@"ios.processinfo.osVersionString"
                                    category:cat
                               parameterName:PDL(@"iOS Version + Build", @"Wersja iOS + Build")
                                 apiCallName:@"-[NSProcessInfo operatingSystemVersionString]"
                                    rawValue:pi.operatingSystemVersionString ?: @"(nil)"]];

    [out addObject:[PDProbeEntry entryWithId:@"ios.sysctlbyname.osproductversion"
                                    category:cat
                               parameterName:PDL(@"iOS Version", @"Wersja iOS")
                                 apiCallName:@"sysctlbyname(\"kern.osproductversion\")"
                                    rawValue:pd_read_sysctlbyname_str("kern.osproductversion")]];

    [out addObject:[PDProbeEntry entryWithId:@"ios.sysctlbyname.osrelease"
                                    category:cat
                               parameterName:PDL(@"Darwin Kernel Version", @"Wersja jądra Darwin")
                                 apiCallName:@"sysctlbyname(\"kern.osrelease\")"
                                    rawValue:pd_read_sysctlbyname_str("kern.osrelease")]];

    [out addObject:[PDProbeEntry entryWithId:@"ios.uname.release"
                                    category:cat
                               parameterName:PDL(@"Darwin Kernel Version", @"Wersja jądra Darwin")
                                 apiCallName:@"uname(&uts).release"
                                    rawValue:(unameOk == 0) ? [NSString stringWithUTF8String:uts.release] : PDL(@"(error)", @"(błąd)")]];

    [out addObject:[PDProbeEntry entryWithId:@"build.sysctlbyname.osversion"
                                    category:cat
                               parameterName:PDL(@"iOS Build Number", @"Numer kompilacji iOS")
                                 apiCallName:@"sysctlbyname(\"kern.osversion\")"
                                    rawValue:pd_read_sysctlbyname_str("kern.osversion")]];

    [out addObject:[PDProbeEntry entryWithId:@"build.sysctl.ctl_kern_osversion"
                                    category:cat
                               parameterName:PDL(@"iOS Build Number", @"Numer kompilacji iOS")
                                 apiCallName:@"sysctl([CTL_KERN, KERN_OSVERSION])"
                                    rawValue:pd_read_sysctl_mib_str(CTL_KERN, KERN_OSVERSION)]];

    NSDictionary *sysPlist = [NSDictionary dictionaryWithContentsOfFile:@"/System/Library/CoreServices/SystemVersion.plist"];
    [out addObject:[PDProbeEntry entryWithId:@"ios.plist.systemversion"
                                    category:cat
                               parameterName:PDL(@"iOS Version + Build (Plist)", @"Wersja iOS + Build (Plist)")
                                 apiCallName:@"NSDictionary(SystemVersion.plist)"
                                    rawValue:sysPlist ? [NSString stringWithFormat:@"%@ (%@)", sysPlist[@"ProductVersion"], sysPlist[@"ProductBuildVersion"]] : PDL(@"(unavailable)", @"(niedostępny)")]];

    // --- 4. NAZWA URZĄDZENIA ---
    [out addObject:[PDProbeEntry entryWithId:@"devname.uidevice.name"
                                    category:cat
                               parameterName:PDL(@"Device Name", @"Nazwa urządzenia")
                                 apiCallName:@"-[UIDevice name]"
                                    rawValue:dev.name ?: @"(nil)"]];

    [out addObject:[PDProbeEntry entryWithId:@"devname.processinfo.hostname"
                                    category:cat
                               parameterName:PDL(@"Device Name", @"Nazwa urządzenia")
                                 apiCallName:@"-[NSProcessInfo hostName]"
                                    rawValue:pi.hostName ?: @"(nil)"]];

    char hostBuf[256] = {0};
    int ghOk = gethostname(hostBuf, sizeof(hostBuf) - 1);
    [out addObject:[PDProbeEntry entryWithId:@"devname.posix.gethostname"
                                    category:cat
                               parameterName:PDL(@"Device Name", @"Nazwa urządzenia")
                                 apiCallName:@"gethostname()"
                                    rawValue:(ghOk == 0) ? [NSString stringWithUTF8String:hostBuf] : PDL(@"(error)", @"(błąd)")]];

    [out addObject:[PDProbeEntry entryWithId:@"devname.uname.nodename"
                                    category:cat
                               parameterName:PDL(@"Device Name", @"Nazwa urządzenia")
                                 apiCallName:@"uname(&uts).nodename"
                                    rawValue:(unameOk == 0) ? [NSString stringWithUTF8String:uts.nodename] : PDL(@"(error)", @"(błąd)")]];

    [out addObject:[PDProbeEntry entryWithId:@"devname.sysctlbyname.hostname"
                                    category:cat
                               parameterName:PDL(@"Device Name", @"Nazwa urządzenia")
                                 apiCallName:@"sysctlbyname(\"kern.hostname\")"
                                    rawValue:pd_read_sysctlbyname_str("kern.hostname")]];

    // --- 5. POJEMNOŚĆ DYSKU & 6. DOSTĘPNE MIEJSCE ---
    NSDictionary *fsAttrs = [[NSFileManager defaultManager] attributesOfFileSystemForPath:NSHomeDirectory() error:nil];
    uint64_t nsfmTotal = [fsAttrs[NSFileSystemSize] unsignedLongLongValue];
    uint64_t nsfmFree  = [fsAttrs[NSFileSystemFreeSize] unsignedLongLongValue];

    [out addObject:[PDProbeEntry entryWithId:@"disk.nsfm.total"
                                    category:cat
                               parameterName:PDL(@"Storage Capacity", @"Pojemność pamięci masowej")
                                 apiCallName:@"NSFileManager[NSFileSystemSize]"
                                    rawValue:[NSString stringWithFormat:@"%llu B (%.2f GB)", nsfmTotal, (double)nsfmTotal / 1e9]]];

    [out addObject:[PDProbeEntry entryWithId:@"disk.nsfm.free"
                                    category:cat
                               parameterName:PDL(@"Available Disk Space", @"Dostępne miejsce na dysku")
                                 apiCallName:@"NSFileManager[NSFileSystemFreeSize]"
                                    rawValue:[NSString stringWithFormat:@"%llu B (%.2f GB)", nsfmFree, (double)nsfmFree / 1e9]]];

    NSURL *homeURL = [NSURL fileURLWithPath:NSHomeDirectory()];
    NSDictionary *urlVals = [homeURL resourceValuesForKeys:@[
        NSURLVolumeTotalCapacityKey,
        NSURLVolumeAvailableCapacityKey,
        NSURLVolumeAvailableCapacityForImportantUsageKey,
        NSURLVolumeAvailableCapacityForOpportunisticUsageKey
    ] error:nil];

    uint64_t urlTotal = [urlVals[NSURLVolumeTotalCapacityKey] unsignedLongLongValue];
    uint64_t urlAvail = [urlVals[NSURLVolumeAvailableCapacityKey] unsignedLongLongValue];
    uint64_t urlImp   = [urlVals[NSURLVolumeAvailableCapacityForImportantUsageKey] unsignedLongLongValue];

    [out addObject:[PDProbeEntry entryWithId:@"disk.nsurl.total"
                                    category:cat
                               parameterName:PDL(@"Storage Capacity", @"Pojemność pamięci masowej")
                                 apiCallName:@"NSURL[NSURLVolumeTotalCapacityKey]"
                                    rawValue:[NSString stringWithFormat:@"%llu B (%.2f GB)", urlTotal, (double)urlTotal / 1e9]]];

    [out addObject:[PDProbeEntry entryWithId:@"disk.nsurl.avail"
                                    category:cat
                               parameterName:PDL(@"Available Disk Space", @"Dostępne miejsce na dysku")
                                 apiCallName:@"NSURL[NSURLVolumeAvailableCapacityKey]"
                                    rawValue:[NSString stringWithFormat:@"%llu B (%.2f GB)", urlAvail, (double)urlAvail / 1e9]]];

    [out addObject:[PDProbeEntry entryWithId:@"disk.nsurl.avail_important"
                                    category:cat
                               parameterName:PDL(@"Available Space (Important)", @"Dostępne miejsce (Important)")
                                 apiCallName:@"NSURL[NSURLVolumeAvailableCapacityForImportantUsageKey]"
                                    rawValue:[NSString stringWithFormat:@"%llu B (%.2f GB)", urlImp, (double)urlImp / 1e9]]];

    NSNumber *opportunity = urlVals[NSURLVolumeAvailableCapacityForOpportunisticUsageKey];
    [out addObject:[PDProbeEntry entryWithId:@"disk.nsurl.avail_opportunistic" category:cat
        parameterName:PDL(@"Available Space (Opportunistic)", @"Dostępne miejsce (Opportunistic)") apiCallName:@"NSURL[NSURLVolumeAvailableCapacityForOpportunisticUsageKey]"
        rawValue:[opportunity isKindOfClass:NSNumber.class] ? [NSString stringWithFormat:@"%@ B (%.2f GB)", opportunity, opportunity.doubleValue/1e9] : PDL(@"No reading", @"Brak odczytu")]];

    struct statfs sfs;
    if (statfs(NSHomeDirectory().UTF8String, &sfs) == 0) {
        uint64_t stTotal = (uint64_t)sfs.f_blocks * (uint64_t)sfs.f_bsize;
        uint64_t stFree  = (uint64_t)sfs.f_bavail * (uint64_t)sfs.f_bsize;
        [out addObject:[PDProbeEntry entryWithId:@"disk.c.statfs_total"
                                        category:cat
                                   parameterName:PDL(@"Storage Capacity", @"Pojemność pamięci masowej")
                                     apiCallName:@"statfs().f_blocks * f_bsize"
                                        rawValue:[NSString stringWithFormat:@"%llu B (%.2f GB)", stTotal, (double)stTotal / 1e9]]];
        [out addObject:[PDProbeEntry entryWithId:@"disk.c.statfs_free"
                                        category:cat
                                   parameterName:PDL(@"Available Disk Space", @"Dostępne miejsce na dysku")
                                     apiCallName:@"statfs().f_bavail * f_bsize"
                                        rawValue:[NSString stringWithFormat:@"%llu B (%.2f GB)", stFree, (double)stFree / 1e9]]];
    }

    struct statvfs svfs;
    if (statvfs(NSHomeDirectory().UTF8String, &svfs) == 0) {
        uint64_t vTotal = (uint64_t)svfs.f_blocks * (uint64_t)svfs.f_frsize;
        uint64_t vFree  = (uint64_t)svfs.f_bavail * (uint64_t)svfs.f_frsize;
        [out addObject:[PDProbeEntry entryWithId:@"disk.c.statvfs"
                                        category:cat
                                   parameterName:PDL(@"Disk (Total / Free)", @"Dysk (Total / Free)")
                                     apiCallName:@"statvfs().f_blocks / f_bavail"
                                        rawValue:[NSString stringWithFormat:@"Total: %.2f GB | Free: %.2f GB", (double)vTotal / 1e9, (double)vFree / 1e9]]];
    }

    // --- 7. PAMIĘĆ RAM ---
    uint64_t piRam = pi.physicalMemory;
    [out addObject:[PDProbeEntry entryWithId:@"ram.processinfo.physicalMemory"
                                    category:cat
                               parameterName:PDL(@"RAM Memory", @"Pamięć RAM")
                                 apiCallName:@"-[NSProcessInfo physicalMemory]"
                                    rawValue:[NSString stringWithFormat:@"%llu B (%.2f GiB)", piRam, (double)piRam / (1024.0 * 1024.0 * 1024.0)]]];

    uint64_t scMem = 0;
    size_t scMemLen = sizeof(scMem);
    sysctlbyname("hw.memsize", &scMem, &scMemLen, NULL, 0);
    [out addObject:[PDProbeEntry entryWithId:@"ram.sysctlbyname.hw_memsize"
                                    category:cat
                               parameterName:PDL(@"RAM Memory", @"Pamięć RAM")
                                 apiCallName:@"sysctlbyname(\"hw.memsize\")"
                                    rawValue:[NSString stringWithFormat:@"%llu B (%.2f GiB)", scMem, (double)scMem / (1024.0 * 1024.0 * 1024.0)]]];

    uint64_t mibMem = 0;
    size_t mibMemLen = sizeof(mibMem);
    int mibRam[2] = { CTL_HW, HW_MEMSIZE };
    sysctl(mibRam, 2, &mibMem, &mibMemLen, NULL, 0);
    [out addObject:[PDProbeEntry entryWithId:@"ram.sysctl.ctl_hw_memsize"
                                    category:cat
                               parameterName:PDL(@"RAM Memory", @"Pamięć RAM")
                                 apiCallName:@"sysctl([CTL_HW, HW_MEMSIZE])"
                                    rawValue:[NSString stringWithFormat:@"%llu B", mibMem]]];

    host_basic_info_data_t hinfo;
    mach_msg_type_number_t hcount = HOST_BASIC_INFO_COUNT;
    kern_return_t hkr = host_info(mach_host_self(), HOST_BASIC_INFO, (host_info_t)&hinfo, &hcount);
    [out addObject:[PDProbeEntry entryWithId:@"ram.mach.host_basic_info"
                                    category:cat
                               parameterName:PDL(@"RAM Memory", @"Pamięć RAM")
                                 apiCallName:@"host_info(HOST_BASIC_INFO).max_mem"
                                    rawValue:(hkr == KERN_SUCCESS) ? [NSString stringWithFormat:@"%llu B", (unsigned long long)hinfo.max_mem] : PDL(@"(error)", @"(błąd)")]];

    typedef size_t (*os_avail_fn)(void);
    os_avail_fn fnAvail = (os_avail_fn)dlsym(RTLD_DEFAULT, "os_proc_available_memory");
    if (fnAvail) {
        size_t av = fnAvail();
        [out addObject:[PDProbeEntry entryWithId:@"ram.os_proc_available_memory"
                                        category:cat
                                   parameterName:PDL(@"Available Process RAM", @"Dostępny RAM procesu")
                                     apiCallName:@"os_proc_available_memory()"
                                        rawValue:[NSString stringWithFormat:@"%zu B (%.1f MiB)", av, (double)av / (1024.0 * 1024.0)]]];
    }

    // --- 8. LICZBA RDZENI CPU ---
    [out addObject:[PDProbeEntry entryWithId:@"cpu.processinfo.processorCount"
                                    category:cat
                               parameterName:PDL(@"CPU Core Count", @"Liczba rdzeni CPU")
                                 apiCallName:@"-[NSProcessInfo processorCount]"
                                    rawValue:[NSString stringWithFormat:@"%lu", (unsigned long)pi.processorCount]]];

    [out addObject:[PDProbeEntry entryWithId:@"cpu.processinfo.activeProcessorCount"
                                    category:cat
                               parameterName:PDL(@"Active CPU Cores", @"Aktywne rdzenie CPU")
                                 apiCallName:@"-[NSProcessInfo activeProcessorCount]"
                                    rawValue:[NSString stringWithFormat:@"%lu", (unsigned long)pi.activeProcessorCount]]];

    uint32_t ncpu = 0, lcpu = 0, pcpu = 0;
    size_t u32len = sizeof(uint32_t);
    sysctlbyname("hw.ncpu", &ncpu, &u32len, NULL, 0);
    u32len = sizeof(uint32_t);
    sysctlbyname("hw.logicalcpu", &lcpu, &u32len, NULL, 0);
    u32len = sizeof(uint32_t);
    sysctlbyname("hw.physicalcpu", &pcpu, &u32len, NULL, 0);

    [out addObject:[PDProbeEntry entryWithId:@"cpu.sysctlbyname.ncpu_logical_phys"
                                    category:cat
                               parameterName:PDL(@"CPU Core Count", @"Liczba rdzeni CPU")
                                 apiCallName:@"sysctlbyname(hw.ncpu / logicalcpu / physicalcpu)"
                                    rawValue:[NSString stringWithFormat:@"ncpu=%u, logical=%u, physical=%u", ncpu, lcpu, pcpu]]];

    [out addObject:[PDProbeEntry entryWithId:@"cpu.posix.sysconf"
                                    category:cat
                               parameterName:PDL(@"CPU Core Count", @"Liczba rdzeni CPU")
                                 apiCallName:@"sysconf(_SC_NPROCESSORS_ONLN)"
                                    rawValue:[NSString stringWithFormat:@"%ld", sysconf(_SC_NPROCESSORS_ONLN)]]];

    [out addObject:[PDProbeEntry entryWithId:@"cpu.mach.host_basic_info"
                                    category:cat
                               parameterName:PDL(@"CPU Core Count", @"Liczba rdzeni CPU")
                                 apiCallName:@"host_info(HOST_BASIC_INFO).logical_cpu"
                                    rawValue:(hkr == KERN_SUCCESS) ? [NSString stringWithFormat:@"max=%d, avail=%d, logical=%d", hinfo.max_cpus, hinfo.avail_cpus, hinfo.logical_cpu] : PDL(@"(error)", @"(błąd)")]];

    // --- 10. UPTIME & 11. ZNACZNIKI CZASOWE PLIKÓW & 12-14. TERMIKA I BATERIA ---
    NSString *cat2 = PDL(@"2. Uptime, Files, Thermal & Battery", @"2. Uptime, Pliki, Termika i Bateria");

    [out addObject:[PDProbeEntry entryWithId:@"uptime.processinfo.systemUptime"
                                    category:cat2
                               parameterName:@"Uptime"
                                 apiCallName:@"-[NSProcessInfo systemUptime]"
                                    rawValue:[NSString stringWithFormat:PDL(@"%.0f s (%.2f hrs)", @"%.0f s (%.2f godz.)"), pi.systemUptime, pi.systemUptime / 3600.0]]];

    struct timeval boottv = {0, 0};
    size_t bootLen = sizeof(boottv);
    if (sysctlbyname("kern.boottime", &boottv, &bootLen, NULL, 0) == 0) {
        time_t nowSec = time(NULL);
        long bootDelta = (long)(nowSec - boottv.tv_sec);
        [out addObject:[PDProbeEntry entryWithId:@"uptime.sysctlbyname.boottime"
                                        category:cat2
                                   parameterName:@"Uptime (kern.boottime)"
                                     apiCallName:@"sysctlbyname(\"kern.boottime\")"
                                        rawValue:[NSString stringWithFormat:@"boot=%ld.%06d (uptime ~%ld s)", (long)boottv.tv_sec, (int)boottv.tv_usec, bootDelta]]];
    }

    int mibBoot[2] = { CTL_KERN, KERN_BOOTTIME };
    struct timeval mibBoottv = {0, 0};
    bootLen = sizeof(mibBoottv);
    if (sysctl(mibBoot, 2, &mibBoottv, &bootLen, NULL, 0) == 0) {
        [out addObject:[PDProbeEntry entryWithId:@"uptime.sysctl.ctl_kern_boottime"
                                        category:cat2
                                   parameterName:@"Uptime (CTL_KERN)"
                                     apiCallName:@"sysctl([CTL_KERN, KERN_BOOTTIME])"
                                        rawValue:[NSString stringWithFormat:@"boot_epoch=%ld", (long)mibBoottv.tv_sec]]];
    }

    struct timespec upTs = {0, 0};
    if (clock_gettime(CLOCK_UPTIME_RAW, &upTs) == 0) {
        [out addObject:[PDProbeEntry entryWithId:@"uptime.c.clock_gettime"
                                        category:cat2
                                   parameterName:PDL(@"Uptime (Kernel Clock)", @"Uptime (zegar jądra)")
                                     apiCallName:@"clock_gettime(CLOCK_UPTIME_RAW)"
                                        rawValue:[NSString stringWithFormat:@"%ld s", (long)upTs.tv_sec]]];
    }

    // 11. Znaczniki czasowe plików
    const char *probeFile = "/System/Library/CoreServices/SystemVersion.plist";
    struct stat stBuf;
    if (stat(probeFile, &stBuf) == 0) {
        [out addObject:[PDProbeEntry entryWithId:@"fs_time.c.stat_sysver"
                                        category:cat2
                                   parameterName:PDL(@"File Timestamps", @"Znaczniki czasowe plików")
                                     apiCallName:@"stat(SystemVersion.plist).mtime / birthtime"
                                        rawValue:[NSString stringWithFormat:@"mtime=%ld | birth=%ld", (long)stBuf.st_mtimespec.tv_sec, (long)stBuf.st_birthtimespec.tv_sec]]];
    }

    struct stat lstVar;
    if (lstat("/var", &lstVar) == 0) {
        [out addObject:[PDProbeEntry entryWithId:@"fs_time.c.lstat_var"
                                        category:cat2
                                   parameterName:PDL(@"File Timestamps", @"Znaczniki czasowe plików")
                                     apiCallName:@"lstat(\"/var\").mtime"
                                        rawValue:[NSString stringWithFormat:@"mtime=%ld", (long)lstVar.st_mtimespec.tv_sec]]];
    }

    NSDictionary *itemAttrs = [[NSFileManager defaultManager] attributesOfItemAtPath:@"/System/Library/CoreServices/SystemVersion.plist" error:nil];
    NSDate *nsfmMod = itemAttrs[NSFileModificationDate];
    [out addObject:[PDProbeEntry entryWithId:@"fs_time.nsfm.attributes"
                                    category:cat2
                               parameterName:PDL(@"File Timestamps", @"Znaczniki czasowe plików")
                                 apiCallName:@"NSFileManager[NSFileModificationDate]"
                                    rawValue:nsfmMod ? [NSString stringWithFormat:@"%.0f (%@)", nsfmMod.timeIntervalSince1970, nsfmMod] : @"(nil)"]];

    NSURL *sysVerURL = [NSURL fileURLWithPath:@"/System/Library/CoreServices/SystemVersion.plist"];
    NSDate *urlModDate = nil;
    [sysVerURL getResourceValue:&urlModDate forKey:NSURLContentModificationDateKey error:nil];
    [out addObject:[PDProbeEntry entryWithId:@"fs_time.nsurl.moddate"
                                    category:cat2
                               parameterName:PDL(@"File Timestamps", @"Znaczniki czasowe plików")
                                 apiCallName:@"NSURL[NSURLContentModificationDateKey]"
                                    rawValue:urlModDate ? [NSString stringWithFormat:@"%.0f", urlModDate.timeIntervalSince1970] : @"(nil)"]];

    // 12. Stan termiczny
    [out addObject:[PDProbeEntry entryWithId:@"thermal.processinfo.state"
                                    category:cat2
                               parameterName:PDL(@"Thermal State", @"Stan termiczny")
                                 apiCallName:@"-[NSProcessInfo thermalState]"
                                    rawValue:[NSString stringWithFormat:@"%ld", (long)pi.thermalState]]];

    // 13-14. Poziom baterii i stan ładowania (standardowe włączenie monitorowania odczytu IOKit i przywrócenie stanu)
    BOOL prevMonitoring = dev.isBatteryMonitoringEnabled;
    if (!prevMonitoring) {
        dev.batteryMonitoringEnabled = YES;
    }
    float batLvl = dev.batteryLevel;
    UIDeviceBatteryState batSt = dev.batteryState;
    if (!prevMonitoring) {
        dev.batteryMonitoringEnabled = NO;
    }

    [out addObject:[PDProbeEntry entryWithId:@"battery.uidevice.level"
                                    category:cat2
                               parameterName:PDL(@"Battery Level", @"Poziom baterii")
                                 apiCallName:@"-[UIDevice batteryLevel]"
                                    rawValue:[NSString stringWithFormat:@"%.2f", batLvl]]];

    [out addObject:[PDProbeEntry entryWithId:@"battery.uidevice.state"
                                    category:cat2
                               parameterName:PDL(@"Battery Charging State", @"Stan ładowania")
                                 apiCallName:@"-[UIDevice batteryState]"
                                    rawValue:[NSString stringWithFormat:@"%ld", (long)batSt]]];
}

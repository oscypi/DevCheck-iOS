#import "SysProbe.h"
#import <string.h>
#import <errno.h>
#import <fcntl.h>
#import <signal.h>
#import <netdb.h>
#import <sys/sysctl.h>
#import <sys/types.h>
#import <sys/mount.h>
#import <sys/utsname.h>
#import <sys/socket.h>
#import <sys/select.h>
#import <sys/time.h>
#import <net/if.h>
#import <net/if_dl.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <resolv.h>
#import <ifaddrs.h>
#import <pwd.h>
#import <dlfcn.h>
#import <unistd.h>
#import <mach/mach.h>
#import <mach/mach_time.h>
#import <mach/processor_info.h>
#import <mach/mach_host.h>
#import <OpenGLES/EAGL.h>
#import <OpenGLES/ES2/gl.h>
#import <AVFoundation/AVFoundation.h>
#import <SystemConfiguration/CaptiveNetwork.h>

@implementation DCProcessInfo
@end

@implementation DCNetInterfaceInfo
@end

@implementation DCAppInfo
@end

// --- Dynamic proc_pidinfo / proc_pidpath structures (XNU / iOS 8) ---
#define DC_PROC_PIDTASKINFO 4
#define DC_PROC_PIDPATHINFO_MAXSIZE 4096

struct dc_proc_taskinfo {
    uint64_t pti_virtual_size;
    uint64_t pti_resident_size;
    uint64_t pti_total_user;
    uint64_t pti_total_system;
    uint64_t pti_threads_user;
    uint64_t pti_threads_system;
    int32_t  pti_policy;
    int32_t  pti_faults;
    int32_t  pti_pageins;
    int32_t  pti_cow_faults;
    int32_t  pti_messages_sent;
    int32_t  pti_messages_received;
    int32_t  pti_syscalls_mach;
    int32_t  pti_syscalls_unix;
    int32_t  pti_csw;
    int32_t  pti_threadnum;
    int32_t  pti_numrunning;
    int32_t  pti_priority;
};

typedef int (*dc_proc_pidinfo_fn)(int pid, int flavor, uint64_t arg, void *buffer, int buffersize);
typedef int (*dc_proc_pidpath_fn)(int pid, void *buffer, uint32_t buffersize);

// --- Dynamic IOKit / IOHID types ---
typedef mach_port_t dc_io_object_t;
typedef dc_io_object_t dc_io_service_t;
typedef dc_io_object_t dc_io_registry_entry_t;

typedef CFMutableDictionaryRef (*dc_IOServiceMatching_fn)(const char *name);
typedef dc_io_service_t (*dc_IOServiceGetMatchingService_fn)(mach_port_t masterPort, CFDictionaryRef matching);
typedef kern_return_t (*dc_IORegistryEntryCreateCFProperties_fn)(dc_io_registry_entry_t entry, CFMutableDictionaryRef *properties, CFAllocatorRef allocator, uint32_t options);
typedef kern_return_t (*dc_IOObjectRelease_fn)(dc_io_object_t object);

typedef CFTypeRef (*dc_IOHIDEventSystemClientCreate_fn)(CFAllocatorRef allocator);
typedef void (*dc_IOHIDEventSystemClientSetMatching_fn)(CFTypeRef client, CFDictionaryRef match);
typedef CFArrayRef (*dc_IOHIDEventSystemClientCopyServices_fn)(CFTypeRef client);
typedef CFTypeRef (*dc_IOHIDServiceClientCopyProperty_fn)(CFTypeRef service, CFStringRef key);
typedef CFTypeRef (*dc_IOHIDServiceClientCopyEvent_fn)(CFTypeRef service, int64_t type, int32_t options, int64_t timestamp);
typedef CGFloat (*dc_IOHIDEventGetFloatValue_fn)(CFTypeRef event, int32_t field);

typedef CFPropertyListRef (*dc_MGCopyAnswer_fn)(CFStringRef prop);

@interface SysProbe () {
    processor_info_array_t _prevCpuInfo;
    mach_msg_type_number_t _numPrevCpuInfo;
    unsigned _numCPUs;

    uint64_t _prevNetRx;
    uint64_t _prevNetTx;
    NSTimeInterval _prevNetTime;

    NSMutableDictionary<NSNumber *, NSNumber *> *_prevProcCpuTime;
    NSTimeInterval _prevProcTime;
    NSMutableDictionary<NSNumber *, NSString *> *_uidNameCache;

    mach_timebase_info_data_t _timebase;

    void *_iokitHandle;
    void *_mgHandle;
    CFTypeRef _hidThermalClient;
    dc_proc_pidinfo_fn _procPidInfo;
    dc_proc_pidpath_fn _procPidPath;
    NSDictionary *_cachedGPU;
}
@end

@implementation SysProbe

+ (instancetype)shared {
    static SysProbe *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[SysProbe alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _prevCpuInfo = NULL;
        _numPrevCpuInfo = 0;
        _numCPUs = 0;
        _prevNetRx = 0;
        _prevNetTx = 0;
        _prevNetTime = 0;
        _prevProcCpuTime = [NSMutableDictionary dictionary];
        _prevProcTime = 0;
        _uidNameCache = [NSMutableDictionary dictionary];

        mach_timebase_info(&_timebase);
        if (_timebase.denom == 0) {
            _timebase.numer = 1;
            _timebase.denom = 1;
        }

        _iokitHandle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY);
        _mgHandle = dlopen("/usr/lib/libMobileGestalt.dylib", RTLD_LAZY);
        _procPidInfo = (dc_proc_pidinfo_fn)dlsym(RTLD_DEFAULT, "proc_pidinfo");
        _procPidPath = (dc_proc_pidpath_fn)dlsym(RTLD_DEFAULT, "proc_pidpath");

        [[UIDevice currentDevice] setBatteryMonitoringEnabled:YES];
    }
    return self;
}

- (void)dealloc {
    if (_prevCpuInfo) {
        vm_deallocate(mach_task_self(), (vm_address_t)_prevCpuInfo, sizeof(integer_t) * _numPrevCpuInfo);
    }
    if (_hidThermalClient) {
        CFRelease(_hidThermalClient);
    }
}

#pragma mark - Sysctl Helpers

- (NSString *)sysctlString:(NSString *)name {
    size_t size = 0;
    if (sysctlbyname(name.UTF8String, NULL, &size, NULL, 0) != 0 || size == 0) return nil;
    char *buf = malloc(size + 1);
    if (!buf) return nil;
    NSString *res = nil;
    if (sysctlbyname(name.UTF8String, buf, &size, NULL, 0) == 0) {
        buf[size] = '\0';
        res = [NSString stringWithUTF8String:buf];
    }
    free(buf);
    return res;
}

- (int64_t)sysctlInt64:(NSString *)name {
    int64_t val = 0;
    size_t size = sizeof(val);
    if (sysctlbyname(name.UTF8String, &val, &size, NULL, 0) == 0) {
        if (size == sizeof(int32_t)) {
            int32_t v32 = 0;
            size = sizeof(v32);
            sysctlbyname(name.UTF8String, &v32, &size, NULL, 0);
            return (int64_t)v32;
        }
        return val;
    }
    return 0;
}

- (NSString *)querySysctlKey:(NSString *)key {
    if (key.length == 0) return nil;
    size_t size = 0;
    if (sysctlbyname(key.UTF8String, NULL, &size, NULL, 0) != 0 || size == 0) return nil;
    unsigned char *buf = malloc(size + 1);
    if (!buf) return nil;
    NSString *out = nil;
    if (sysctlbyname(key.UTF8String, buf, &size, NULL, 0) == 0) {
        buf[size] = '\0';
        // Check if printable ASCII string
        BOOL printable = YES;
        size_t len = size;
        if (len > 0 && buf[len - 1] == '\0') len--;
        if (len == 0) printable = NO;
        for (size_t i = 0; i < len && printable; i++) {
            if (buf[i] < 0x20 || buf[i] > 0x7E) printable = NO;
        }
        if (printable && len > 0 && (size > 8 || (size != 4 && size != 8))) {
            out = [NSString stringWithUTF8String:(const char *)buf];
        } else if (size == 4) {
            int32_t v32 = 0;
            memcpy(&v32, buf, 4);
            out = [NSString stringWithFormat:@"%d", v32];
        } else if (size == 8) {
            int64_t v64 = 0;
            memcpy(&v64, buf, 8);
            out = [NSString stringWithFormat:@"%lld", v64];
        } else if (printable) {
            out = [NSString stringWithUTF8String:(const char *)buf];
        } else {
            out = [NSString stringWithFormat:@"(%zu bajtów binarnych)", size];
        }
    }
    free(buf);
    return out;
}

- (NSArray<NSArray<NSString *> *> *)importantSysctlValues {
    NSArray<NSString *> *keys = @[
        @"hw.machine", @"hw.model", @"hw.ncpu", @"hw.activecpu", @"hw.physicalcpu",
        @"hw.logicalcpu", @"hw.memsize", @"hw.usermem", @"hw.pagesize", @"hw.tbfrequency",
        @"hw.l1icachesize", @"hw.l1dcachesize", @"hw.l2cachesize", @"hw.byteorder",
        @"hw.cputype", @"hw.cpusubtype", @"hw.cpu64bit_capable",
        @"kern.ostype", @"kern.osrelease", @"kern.osversion", @"kern.osrevision",
        @"kern.hostname", @"kern.maxproc", @"kern.maxfiles", @"kern.maxvnodes",
        @"kern.argmax", @"kern.securelevel", @"kern.ngroups", @"kern.posix1version",
        @"vm.swapusage", @"net.inet.ip.forwarding", @"net.inet.tcp.mssdflt"
    ];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *k in keys) {
        NSString *v = [self querySysctlKey:k];
        if (v) [rows addObject:@[k, v]];
    }
    return rows;
}

- (id)mobileGestaltAnswer:(NSString *)key {
    if (!_mgHandle) return nil;
    static dc_MGCopyAnswer_fn fn = NULL;
    if (!fn) fn = (dc_MGCopyAnswer_fn)dlsym(_mgHandle, "MGCopyAnswer");
    if (!fn) return nil;
    CFPropertyListRef ref = fn((__bridge CFStringRef)key);
    if (!ref) return nil;
    return CFBridgingRelease(ref);
}

#pragma mark - CPU

- (NSDictionary *)sampleCPU {
    processor_info_array_t cpuInfo = NULL;
    mach_msg_type_number_t numCpuInfo = 0;
    natural_t numCPUsU = 0;
    kern_return_t err = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPUsU, &cpuInfo, &numCpuInfo);
    if (err != KERN_SUCCESS) {
        return @{@"total": @(0.0), @"user": @(0.0), @"sys": @(0.0), @"nice": @(0.0), @"idle": @(100.0), @"perCore": @[]};
    }

    NSMutableArray<NSNumber *> *perCore = [NSMutableArray array];
    double sumUser = 0, sumSys = 0, sumNice = 0, sumIdle = 0;

    for (unsigned i = 0; i < numCPUsU; i++) {
        float inUse, total;
        float dUser, dSys, dNice, dIdle;
        if (_prevCpuInfo && _numPrevCpuInfo == numCpuInfo) {
            dUser = (float)(cpuInfo[(CPU_STATE_MAX * i) + CPU_STATE_USER] - _prevCpuInfo[(CPU_STATE_MAX * i) + CPU_STATE_USER]);
            dSys  = (float)(cpuInfo[(CPU_STATE_MAX * i) + CPU_STATE_SYSTEM] - _prevCpuInfo[(CPU_STATE_MAX * i) + CPU_STATE_SYSTEM]);
            dNice = (float)(cpuInfo[(CPU_STATE_MAX * i) + CPU_STATE_NICE] - _prevCpuInfo[(CPU_STATE_MAX * i) + CPU_STATE_NICE]);
            dIdle = (float)(cpuInfo[(CPU_STATE_MAX * i) + CPU_STATE_IDLE] - _prevCpuInfo[(CPU_STATE_MAX * i) + CPU_STATE_IDLE]);
        } else {
            dUser = (float)cpuInfo[(CPU_STATE_MAX * i) + CPU_STATE_USER];
            dSys  = (float)cpuInfo[(CPU_STATE_MAX * i) + CPU_STATE_SYSTEM];
            dNice = (float)cpuInfo[(CPU_STATE_MAX * i) + CPU_STATE_NICE];
            dIdle = (float)cpuInfo[(CPU_STATE_MAX * i) + CPU_STATE_IDLE];
        }
        inUse = dUser + dSys + dNice;
        total = inUse + dIdle;
        double corePct = (total > 0.0f) ? (inUse / total) * 100.0 : 0.0;
        if (corePct < 0) corePct = 0;
        if (corePct > 100) corePct = 100;
        [perCore addObject:@(corePct)];

        sumUser += dUser;
        sumSys  += dSys;
        sumNice += dNice;
        sumIdle += dIdle;
    }

    if (_prevCpuInfo) {
        vm_deallocate(mach_task_self(), (vm_address_t)_prevCpuInfo, sizeof(integer_t) * _numPrevCpuInfo);
    }
    _prevCpuInfo = cpuInfo;
    _numPrevCpuInfo = numCpuInfo;
    _numCPUs = numCPUsU;

    double allTotal = sumUser + sumSys + sumNice + sumIdle;
    double userPct = allTotal > 0 ? (sumUser / allTotal) * 100.0 : 0.0;
    double sysPct  = allTotal > 0 ? (sumSys / allTotal) * 100.0 : 0.0;
    double nicePct = allTotal > 0 ? (sumNice / allTotal) * 100.0 : 0.0;
    double idlePct = allTotal > 0 ? (sumIdle / allTotal) * 100.0 : 100.0;
    double totalPct = MIN(100.0, MAX(0.0, userPct + sysPct + nicePct));

    return @{
        @"total": @(totalPct),
        @"user": @(userPct),
        @"sys": @(sysPct),
        @"nice": @(nicePct),
        @"idle": @(idlePct),
        @"perCore": perCore
    };
}

- (NSDictionary *)deviceHardwareDatabaseForMachine:(NSString *)machine {
    static NSDictionary *db = nil;
    if (!db) {
        db = @{
            // iPhones (4s through 16 Pro Max)
            @"iPhone4,1":  @[@"iPhone 4s", @"Apple A5 (S5L8940X)", @"2× Cortex-A9 (ARMv7)", @"0.8 GHz", @"45 nm"],
            @"iPhone5,1":  @[@"iPhone 5 (GSM)", @"Apple A6", @"2× Swift (ARMv7s)", @"1.3 GHz", @"32 nm"],
            @"iPhone5,2":  @[@"iPhone 5 (Global)", @"Apple A6", @"2× Swift (ARMv7s)", @"1.3 GHz", @"32 nm"],
            @"iPhone5,3":  @[@"iPhone 5c (GSM)", @"Apple A6", @"2× Swift (ARMv7s)", @"1.3 GHz", @"32 nm"],
            @"iPhone5,4":  @[@"iPhone 5c (Global)", @"Apple A6", @"2× Swift (ARMv7s)", @"1.3 GHz", @"32 nm"],
            @"iPhone6,1":  @[@"iPhone 5s (GSM)", @"Apple A7 (64-bit)", @"2× Cyclone (ARMv8)", @"1.3 GHz", @"28 nm"],
            @"iPhone6,2":  @[@"iPhone 5s (Global)", @"Apple A7 (64-bit)", @"2× Cyclone (ARMv8)", @"1.3 GHz", @"28 nm"],
            @"iPhone7,1":  @[@"iPhone 6 Plus", @"Apple A8", @"2× Typhoon (ARM64)", @"1.4 GHz", @"20 nm"],
            @"iPhone7,2":  @[@"iPhone 6", @"Apple A8", @"2× Typhoon (ARM64)", @"1.4 GHz", @"20 nm"],
            @"iPhone8,1":  @[@"iPhone 6s", @"Apple A9", @"2× Twister (ARM64)", @"1.85 GHz", @"14/16 nm"],
            @"iPhone8,2":  @[@"iPhone 6s Plus", @"Apple A9", @"2× Twister (ARM64)", @"1.85 GHz", @"14/16 nm"],
            @"iPhone8,4":  @[@"iPhone SE (1st gen)", @"Apple A9", @"2× Twister (ARM64)", @"1.85 GHz", @"14/16 nm"],
            @"iPhone9,1":  @[@"iPhone 7", @"Apple A10 Fusion", @"4× Hurricane+Zephyr", @"2.34 GHz", @"16 nm"],
            @"iPhone9,2":  @[@"iPhone 7 Plus", @"Apple A10 Fusion", @"4× Hurricane+Zephyr", @"2.34 GHz", @"16 nm"],
            @"iPhone9,3":  @[@"iPhone 7", @"Apple A10 Fusion", @"4× Hurricane+Zephyr", @"2.34 GHz", @"16 nm"],
            @"iPhone9,4":  @[@"iPhone 7 Plus", @"Apple A10 Fusion", @"4× Hurricane+Zephyr", @"2.34 GHz", @"16 nm"],
            @"iPhone10,1": @[@"iPhone 8", @"Apple A11 Bionic", @"6× Monsoon+Mistral", @"2.39 GHz", @"10 nm"],
            @"iPhone10,2": @[@"iPhone 8 Plus", @"Apple A11 Bionic", @"6× Monsoon+Mistral", @"2.39 GHz", @"10 nm"],
            @"iPhone10,3": @[@"iPhone X", @"Apple A11 Bionic", @"6× Monsoon+Mistral", @"2.39 GHz", @"10 nm"],
            @"iPhone10,4": @[@"iPhone 8", @"Apple A11 Bionic", @"6× Monsoon+Mistral", @"2.39 GHz", @"10 nm"],
            @"iPhone10,5": @[@"iPhone 8 Plus", @"Apple A11 Bionic", @"6× Monsoon+Mistral", @"2.39 GHz", @"10 nm"],
            @"iPhone10,6": @[@"iPhone X", @"Apple A11 Bionic", @"6× Monsoon+Mistral", @"2.39 GHz", @"10 nm"],
            @"iPhone11,2": @[@"iPhone XS", @"Apple A12 Bionic", @"6× Vortex+Tempest", @"2.49 GHz", @"7 nm"],
            @"iPhone11,4": @[@"iPhone XS Max", @"Apple A12 Bionic", @"6× Vortex+Tempest", @"2.49 GHz", @"7 nm"],
            @"iPhone11,6": @[@"iPhone XS Max", @"Apple A12 Bionic", @"6× Vortex+Tempest", @"2.49 GHz", @"7 nm"],
            @"iPhone11,8": @[@"iPhone XR", @"Apple A12 Bionic", @"6× Vortex+Tempest", @"2.49 GHz", @"7 nm"],
            @"iPhone12,1": @[@"iPhone 11", @"Apple A13 Bionic", @"6× Lightning+Thunder", @"2.65 GHz", @"7 nm+"],
            @"iPhone12,3": @[@"iPhone 11 Pro", @"Apple A13 Bionic", @"6× Lightning+Thunder", @"2.65 GHz", @"7 nm+"],
            @"iPhone12,5": @[@"iPhone 11 Pro Max", @"Apple A13 Bionic", @"6× Lightning+Thunder", @"2.65 GHz", @"7 nm+"],
            @"iPhone12,8": @[@"iPhone SE (2nd gen)", @"Apple A13 Bionic", @"6× Lightning+Thunder", @"2.65 GHz", @"7 nm+"],
            @"iPhone13,1": @[@"iPhone 12 mini", @"Apple A14 Bionic", @"6× Firestorm+Icestorm", @"3.0 GHz", @"5 nm"],
            @"iPhone13,2": @[@"iPhone 12", @"Apple A14 Bionic", @"6× Firestorm+Icestorm", @"3.0 GHz", @"5 nm"],
            @"iPhone13,3": @[@"iPhone 12 Pro", @"Apple A14 Bionic", @"6× Firestorm+Icestorm", @"3.0 GHz", @"5 nm"],
            @"iPhone13,4": @[@"iPhone 12 Pro Max", @"Apple A14 Bionic", @"6× Firestorm+Icestorm", @"3.0 GHz", @"5 nm"],
            @"iPhone14,2": @[@"iPhone 13 Pro", @"Apple A15 Bionic", @"6× Avalanche+Blizzard", @"3.23 GHz", @"5 nm"],
            @"iPhone14,3": @[@"iPhone 13 Pro Max", @"Apple A15 Bionic", @"6× Avalanche+Blizzard", @"3.23 GHz", @"5 nm"],
            @"iPhone14,4": @[@"iPhone 13 mini", @"Apple A15 Bionic", @"6× Avalanche+Blizzard", @"3.23 GHz", @"5 nm"],
            @"iPhone14,5": @[@"iPhone 13", @"Apple A15 Bionic", @"6× Avalanche+Blizzard", @"3.23 GHz", @"5 nm"],
            @"iPhone14,6": @[@"iPhone SE (3rd gen)", @"Apple A15 Bionic", @"6× Avalanche+Blizzard", @"3.23 GHz", @"5 nm"],
            @"iPhone14,7": @[@"iPhone 14", @"Apple A15 Bionic", @"6× Avalanche+Blizzard", @"3.23 GHz", @"5 nm"],
            @"iPhone14,8": @[@"iPhone 14 Plus", @"Apple A15 Bionic", @"6× Avalanche+Blizzard", @"3.23 GHz", @"5 nm"],
            @"iPhone15,2": @[@"iPhone 14 Pro", @"Apple A16 Bionic", @"6× Everest+Sawtooth", @"3.46 GHz", @"4 nm"],
            @"iPhone15,3": @[@"iPhone 14 Pro Max", @"Apple A16 Bionic", @"6× Everest+Sawtooth", @"3.46 GHz", @"4 nm"],
            @"iPhone15,4": @[@"iPhone 15", @"Apple A16 Bionic", @"6× Everest+Sawtooth", @"3.46 GHz", @"4 nm"],
            @"iPhone15,5": @[@"iPhone 15 Plus", @"Apple A16 Bionic", @"6× Everest+Sawtooth", @"3.46 GHz", @"4 nm"],
            @"iPhone16,1": @[@"iPhone 15 Pro", @"Apple A17 Pro", @"6-Core ARM64", @"3.78 GHz", @"3 nm"],
            @"iPhone16,2": @[@"iPhone 15 Pro Max", @"Apple A17 Pro", @"6-Core ARM64", @"3.78 GHz", @"3 nm"],
            @"iPhone17,1": @[@"iPhone 16 Pro", @"Apple A18 Pro", @"6-Core ARM64", @"4.05 GHz", @"3 nm"],
            @"iPhone17,2": @[@"iPhone 16 Pro Max", @"Apple A18 Pro", @"6-Core ARM64", @"4.05 GHz", @"3 nm"],
            @"iPhone17,3": @[@"iPhone 16", @"Apple A18", @"6-Core ARM64", @"4.05 GHz", @"3 nm"],
            @"iPhone17,4": @[@"iPhone 16 Plus", @"Apple A18", @"6-Core ARM64", @"4.05 GHz", @"3 nm"],
            // iPads (iPad 2 through iPad Pro M4)
            @"iPad2,1":    @[@"iPad 2 (Wi-Fi)", @"Apple A5", @"2× Cortex-A9 (ARMv7)", @"1.0 GHz", @"45 nm"],
            @"iPad2,2":    @[@"iPad 2 (GSM)", @"Apple A5", @"2× Cortex-A9 (ARMv7)", @"1.0 GHz", @"45 nm"],
            @"iPad2,3":    @[@"iPad 2 (CDMA)", @"Apple A5", @"2× Cortex-A9 (ARMv7)", @"1.0 GHz", @"45 nm"],
            @"iPad2,4":    @[@"iPad 2 (Rev A)", @"Apple A5 (S5L8942X)", @"2× Cortex-A9 (ARMv7)", @"1.0 GHz", @"32 nm"],
            @"iPad2,5":    @[@"iPad mini (1st gen, Wi-Fi)", @"Apple A5 (S5L8942X)", @"2× Cortex-A9 (ARMv7f, 32-bit)", @"1.0 GHz", @"32 nm HKMG"],
            @"iPad2,6":    @[@"iPad mini (1st gen, GSM)", @"Apple A5 (S5L8942X)", @"2× Cortex-A9 (ARMv7f, 32-bit)", @"1.0 GHz", @"32 nm HKMG"],
            @"iPad2,7":    @[@"iPad mini (1st gen, Global)", @"Apple A5 (S5L8942X)", @"2× Cortex-A9 (ARMv7f, 32-bit)", @"1.0 GHz", @"32 nm HKMG"],
            @"iPad3,1":    @[@"iPad (3rd gen)", @"Apple A5X", @"2× Cortex-A9 (ARMv7)", @"1.0 GHz", @"45 nm"],
            @"iPad3,2":    @[@"iPad (3rd gen, CDMA)", @"Apple A5X", @"2× Cortex-A9 (ARMv7)", @"1.0 GHz", @"45 nm"],
            @"iPad3,3":    @[@"iPad (3rd gen, GSM)", @"Apple A5X", @"2× Cortex-A9 (ARMv7)", @"1.0 GHz", @"45 nm"],
            @"iPad3,4":    @[@"iPad (4th gen)", @"Apple A6X", @"2× Swift (ARMv7s)", @"1.4 GHz", @"32 nm"],
            @"iPad3,5":    @[@"iPad (4th gen, GSM)", @"Apple A6X", @"2× Swift (ARMv7s)", @"1.4 GHz", @"32 nm"],
            @"iPad3,6":    @[@"iPad (4th gen, Global)", @"Apple A6X", @"2× Swift (ARMv7s)", @"1.4 GHz", @"32 nm"],
            @"iPad4,1":    @[@"iPad Air (1st gen)", @"Apple A7 (64-bit)", @"2× Cyclone (ARMv8)", @"1.4 GHz", @"28 nm"],
            @"iPad4,2":    @[@"iPad Air (1st gen, Cell)", @"Apple A7 (64-bit)", @"2× Cyclone (ARMv8)", @"1.4 GHz", @"28 nm"],
            @"iPad4,4":    @[@"iPad mini 2", @"Apple A7 (64-bit)", @"2× Cyclone (ARMv8)", @"1.3 GHz", @"28 nm"],
            @"iPad4,5":    @[@"iPad mini 2 (Cell)", @"Apple A7 (64-bit)", @"2× Cyclone (ARMv8)", @"1.3 GHz", @"28 nm"],
            @"iPad4,7":    @[@"iPad mini 3", @"Apple A7 (64-bit)", @"2× Cyclone (ARMv8)", @"1.3 GHz", @"28 nm"],
            @"iPad5,1":    @[@"iPad mini 4", @"Apple A8", @"2× Typhoon (ARM64)", @"1.5 GHz", @"20 nm"],
            @"iPad5,3":    @[@"iPad Air 2", @"Apple A8X", @"3× Typhoon (ARM64)", @"1.5 GHz", @"20 nm"],
            @"iPad5,4":    @[@"iPad Air 2 (Cell)", @"Apple A8X", @"3× Typhoon (ARM64)", @"1.5 GHz", @"20 nm"],
            @"iPad6,3":    @[@"iPad Pro 9.7\"", @"Apple A9X", @"2× Twister (ARM64)", @"2.16 GHz", @"16 nm"],
            @"iPad6,7":    @[@"iPad Pro 12.9\" (1st gen)", @"Apple A9X", @"2× Twister (ARM64)", @"2.26 GHz", @"16 nm"],
            @"iPad6,11":   @[@"iPad (5th gen)", @"Apple A9", @"2× Twister (ARM64)", @"1.85 GHz", @"16 nm"],
            @"iPad7,5":    @[@"iPad (6th gen)", @"Apple A10 Fusion", @"4-Core ARM64", @"2.34 GHz", @"16 nm"],
            @"iPad7,11":   @[@"iPad (7th gen)", @"Apple A10 Fusion", @"4-Core ARM64", @"2.34 GHz", @"16 nm"],
            @"iPad8,1":    @[@"iPad Pro 11\" (1st gen)", @"Apple A12X Bionic", @"8-Core ARM64", @"2.49 GHz", @"7 nm"],
            @"iPad8,5":    @[@"iPad Pro 12.9\" (3rd gen)", @"Apple A12X Bionic", @"8-Core ARM64", @"2.49 GHz", @"7 nm"],
            @"iPad11,1":   @[@"iPad mini (5th gen)", @"Apple A12 Bionic", @"6-Core ARM64", @"2.49 GHz", @"7 nm"],
            @"iPad11,3":   @[@"iPad Air (3rd gen)", @"Apple A12 Bionic", @"6-Core ARM64", @"2.49 GHz", @"7 nm"],
            @"iPad11,6":   @[@"iPad (8th gen)", @"Apple A12 Bionic", @"6-Core ARM64", @"2.49 GHz", @"7 nm"],
            @"iPad12,1":   @[@"iPad (9th gen)", @"Apple A13 Bionic", @"6-Core ARM64", @"2.65 GHz", @"7 nm+"],
            @"iPad13,1":   @[@"iPad Air (4th gen)", @"Apple A14 Bionic", @"6-Core ARM64", @"3.0 GHz", @"5 nm"],
            @"iPad13,4":   @[@"iPad Pro 11\" (M1)", @"Apple M1", @"8-Core ARM64", @"3.2 GHz", @"5 nm"],
            @"iPad13,8":   @[@"iPad Pro 12.9\" (M1)", @"Apple M1", @"8-Core ARM64", @"3.2 GHz", @"5 nm"],
            @"iPad13,16":  @[@"iPad Air (5th gen, M1)", @"Apple M1", @"8-Core ARM64", @"3.2 GHz", @"5 nm"],
            @"iPad13,18":  @[@"iPad (10th gen)", @"Apple A14 Bionic", @"6-Core ARM64", @"3.0 GHz", @"5 nm"],
            @"iPad14,1":   @[@"iPad mini (6th gen)", @"Apple A15 Bionic", @"6-Core ARM64", @"2.93 GHz", @"5 nm"],
            @"iPad14,3":   @[@"iPad Pro 11\" (M2)", @"Apple M2", @"8-Core ARM64", @"3.49 GHz", @"5 nm"],
            @"iPad14,5":   @[@"iPad Pro 12.9\" (M2)", @"Apple M2", @"8-Core ARM64", @"3.49 GHz", @"5 nm"],
            @"iPad16,3":   @[@"iPad Pro 11\" (M4)", @"Apple M4", @"9/10-Core ARM64", @"4.4 GHz", @"3 nm"],
            @"iPad16,5":   @[@"iPad Pro 13\" (M4)", @"Apple M4", @"9/10-Core ARM64", @"4.4 GHz", @"3 nm"],
            // iPod touch
            @"iPod5,1":    @[@"iPod touch (5th gen)", @"Apple A5", @"2× Cortex-A9 (ARMv7)", @"0.8 GHz", @"32 nm"],
            @"iPod7,1":    @[@"iPod touch (6th gen)", @"Apple A8", @"2× Typhoon (ARM64)", @"1.1 GHz", @"20 nm"],
            @"iPod9,1":    @[@"iPod touch (7th gen)", @"Apple A10 Fusion", @"4-Core ARM64", @"1.64 GHz", @"16 nm"]
        };
    }
    NSArray *entry = db[machine];
    if (entry) {
        return @{@"name": entry[0], @"soc": entry[1], @"cores": entry[2], @"clock": entry[3], @"node": entry[4]};
    }
    NSString *mgName = [self mobileGestaltAnswer:@"MarketingName"];
    NSString *mgArch = [self mobileGestaltAnswer:@"CPUArchitecture"] ?: @"ARM";
    NSString *mgPlat = [self mobileGestaltAnswer:@"HardwarePlatform"] ?: @"Apple Silicon";
    int64_t ncpu = [self sysctlInt64:@"hw.ncpu"];
    return @{
        @"name": (mgName ?: machine),
        @"soc": [NSString stringWithFormat:@"Apple SoC (%@)", mgPlat],
        @"cores": [NSString stringWithFormat:@"%lld× %@", ncpu, mgArch],
        @"clock": @"—",
        @"node": @"—"
    };
}

- (NSDictionary *)cpuStaticInfo {
    NSString *machine = [self sysctlString:@"hw.machine"] ?: @"Unknown";
    NSDictionary *hw = [self deviceHardwareDatabaseForMachine:machine];
    NSString *soc = hw[@"soc"];
    NSString *coresDesc = hw[@"cores"];
    NSString *clockDesc = hw[@"clock"];
    NSString *processNode = hw[@"node"];

    int64_t ncpu = [self sysctlInt64:@"hw.ncpu"];
    int64_t activeCpu = [self sysctlInt64:@"hw.activecpu"];
    int64_t physCpu = [self sysctlInt64:@"hw.physicalcpu"];
    int64_t l1i = [self sysctlInt64:@"hw.l1icachesize"];
    int64_t l1d = [self sysctlInt64:@"hw.l1dcachesize"];
    int64_t l2 = [self sysctlInt64:@"hw.l2cachesize"];
    int64_t pageSize = [self sysctlInt64:@"hw.pagesize"];
    int64_t byteOrder = [self sysctlInt64:@"hw.byteorder"];
    int64_t tbFreq = [self sysctlInt64:@"hw.tbfrequency"];
    int64_t userMem = [self sysctlInt64:@"hw.usermem"];

    return @{
        @"soc": soc,
        @"coresDesc": coresDesc,
        @"clock": clockDesc,
        @"processNode": processNode,
        @"ncpu": @(ncpu),
        @"activeCpu": @(activeCpu),
        @"physicalCpu": @(physCpu > 0 ? physCpu : ncpu),
        @"l1i": @(l1i),
        @"l1d": @(l1d),
        @"l2": @(l2),
        @"pageSize": @(pageSize),
        @"tbFreq": @(tbFreq),
        @"userMem": @(userMem),
        @"byteOrder": (byteOrder == 1234 ? @"Little-Endian (1234)" : [NSString stringWithFormat:@"%lld", byteOrder]),
        @"arch": ([self mobileGestaltAnswer:@"CPUArchitecture"] ?: @"armv7f")
    };
}

- (NSArray<NSNumber *> *)loadAverages {
    double avgs[3] = {0, 0, 0};
    if (getloadavg(avgs, 3) == 3) {
        return @[@(avgs[0]), @(avgs[1]), @(avgs[2])];
    }
    return @[@(0), @(0), @(0)];
}

#pragma mark - Memory

- (NSDictionary *)memoryInfo {
    uint64_t total = (uint64_t)[self sysctlInt64:@"hw.memsize"];
    uint64_t userMem = (uint64_t)[self sysctlInt64:@"hw.usermem"];
    vm_size_t pageSize = 4096;
    host_page_size(mach_host_self(), &pageSize);

    vm_statistics64_data_t vmStat;
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    kern_return_t kr = host_statistics64(mach_host_self(), HOST_VM_INFO64, (host_info64_t)&vmStat, &count);
    if (kr != KERN_SUCCESS) {
        return @{@"total": @(total), @"used": @(0), @"free": @(total), @"usedPercent": @(0)};
    }

    uint64_t wired    = (uint64_t)vmStat.wire_count * pageSize;
    uint64_t active   = (uint64_t)vmStat.active_count * pageSize;
    uint64_t inactive = (uint64_t)vmStat.inactive_count * pageSize;
    uint64_t freeMem  = (uint64_t)vmStat.free_count * pageSize;
    uint64_t purgeable = (uint64_t)vmStat.purgeable_count * pageSize;
    uint64_t speculative = (uint64_t)vmStat.speculative_count * pageSize;

    uint64_t used = wired + active;
    uint64_t avail = freeMem + inactive;
    double usedPct = total > 0 ? ((double)used / (double)total) * 100.0 : 0.0;

    return @{
        @"total": @(total),
        @"userMem": @(userMem),
        @"wired": @(wired),
        @"active": @(active),
        @"inactive": @(inactive),
        @"free": @(freeMem),
        @"purgeable": @(purgeable),
        @"speculative": @(speculative),
        @"used": @(used),
        @"available": @(avail),
        @"usedPercent": @(MIN(100.0, usedPct)),
        @"pageSize": @((uint64_t)pageSize),
        @"pageIns": @((uint64_t)vmStat.pageins),
        @"pageOuts": @((uint64_t)vmStat.pageouts),
        @"faults": @((uint64_t)vmStat.faults)
    };
}

#pragma mark - Storage

- (NSArray<NSDictionary *> *)storageMounts {
    struct statfs *mounts = NULL;
    int count = getmntinfo(&mounts, MNT_NOWAIT);
    NSMutableArray *list = [NSMutableArray array];
    for (int i = 0; i < count; i++) {
        struct statfs *m = &mounts[i];
        NSString *mntOn = [NSString stringWithUTF8String:m->f_mntonname];
        NSString *mntFrom = [NSString stringWithUTF8String:m->f_mntfromname];
        NSString *fsType = [NSString stringWithUTF8String:m->f_fstypename];
        uint64_t bsize = (uint64_t)m->f_bsize;
        uint64_t total = (uint64_t)m->f_blocks * bsize;
        uint64_t freeB = (uint64_t)m->f_bavail * bsize;
        uint64_t used  = total > freeB ? (total - freeB) : 0;
        double pct = total > 0 ? ((double)used / (double)total) * 100.0 : 0.0;
        [list addObject:@{
            @"mountPoint": mntOn ?: @"",
            @"device": mntFrom ?: @"",
            @"fsType": fsType ?: @"",
            @"total": @(total),
            @"used": @(used),
            @"free": @(freeB),
            @"usedPercent": @(pct),
            @"readOnly": @((m->f_flags & MNT_RDONLY) != 0)
        }];
    }
    return list;
}

#pragma mark - GPU

- (NSDictionary *)gpuInfo {
    if (_cachedGPU) return _cachedGPU;
    EAGLContext *prev = [EAGLContext currentContext];
    EAGLContext *ctx = [[EAGLContext alloc] initWithAPI:kEAGLRenderingAPIOpenGLES2];
    if (!ctx) {
        return @{@"renderer": @"Brak kontekstu OpenGL ES", @"vendor": @"—", @"version": @"—"};
    }
    [EAGLContext setCurrentContext:ctx];

    const char *renderer = (const char *)glGetString(GL_RENDERER);
    const char *vendor   = (const char *)glGetString(GL_VENDOR);
    const char *version  = (const char *)glGetString(GL_VERSION);
    const char *glsl     = (const char *)glGetString(GL_SHADING_LANGUAGE_VERSION);
    const char *exts     = (const char *)glGetString(GL_EXTENSIONS);

    GLint maxTex = 0, maxRB = 0, maxVA = 0, maxTexUnits = 0;
    glGetIntegerv(GL_MAX_TEXTURE_SIZE, &maxTex);
    glGetIntegerv(GL_MAX_RENDERBUFFER_SIZE, &maxRB);
    glGetIntegerv(GL_MAX_VERTEX_ATTRIBS, &maxVA);
    glGetIntegerv(GL_MAX_TEXTURE_IMAGE_UNITS, &maxTexUnits);

    NSString *extStr = exts ? [NSString stringWithUTF8String:exts] : @"";
    NSArray *extArr = extStr.length > 0 ? [extStr componentsSeparatedByString:@" "] : @[];

    [EAGLContext setCurrentContext:prev];

    _cachedGPU = @{
        @"renderer": renderer ? [NSString stringWithUTF8String:renderer] : @"—",
        @"vendor": vendor ? [NSString stringWithUTF8String:vendor] : @"—",
        @"version": version ? [NSString stringWithUTF8String:version] : @"—",
        @"glsl": glsl ? [NSString stringWithUTF8String:glsl] : @"—",
        @"maxTextureSize": @(maxTex),
        @"maxRenderbufferSize": @(maxRB),
        @"maxVertexAttribs": @(maxVA),
        @"maxTextureUnits": @(maxTexUnits),
        @"extensionCount": @(extArr.count)
    };
    return _cachedGPU;
}

#pragma mark - Display & Audio

- (NSDictionary *)displayInfo {
    UIScreen *scr = [UIScreen mainScreen];
    CGRect bounds = scr.bounds;
    CGRect nativeB = [scr respondsToSelector:@selector(nativeBounds)] ? scr.nativeBounds : bounds;
    CGFloat scale = scr.scale;
    CGFloat nativeScale = [scr respondsToSelector:@selector(nativeScale)] ? scr.nativeScale : scale;
    CGFloat brightness = scr.brightness;

    NSString *orientStr = @"Nieznana";
    UIDeviceOrientation o = [UIDevice currentDevice].orientation;
    switch (o) {
        case UIDeviceOrientationPortrait: orientStr = @"Pionowa (Portrait)"; break;
        case UIDeviceOrientationPortraitUpsideDown: orientStr = @"Pionowa odwrócona"; break;
        case UIDeviceOrientationLandscapeLeft: orientStr = @"Pozioma w lewo"; break;
        case UIDeviceOrientationLandscapeRight: orientStr = @"Pozioma w prawo"; break;
        case UIDeviceOrientationFaceUp: orientStr = @"Ekranem do góry"; break;
        case UIDeviceOrientationFaceDown: orientStr = @"Ekranem do dołu"; break;
        default: orientStr = (bounds.size.width > bounds.size.height) ? @"Pozioma (Landscape)" : @"Pionowa (Portrait)"; break;
    }

    return @{
        @"logicalRes": [NSString stringWithFormat:@"%.0f × %.0f pt", bounds.size.width, bounds.size.height],
        @"pixelRes": [NSString stringWithFormat:@"%.0f × %.0f px", nativeB.size.width, nativeB.size.height],
        @"scale": [NSString stringWithFormat:@"%.1fx (natywna %.1fx)", scale, nativeScale],
        @"brightness": @(brightness * 100.0),
        @"orientation": orientStr,
        @"screensCount": @([UIScreen screens].count),
        @"refreshRate": @"60 Hz"
    };
}

- (NSDictionary *)audioInfo {
    AVAudioSession *sess = [AVAudioSession sharedInstance];
    AVAudioSessionRouteDescription *route = sess.currentRoute;
    NSMutableArray *outs = [NSMutableArray array];
    for (AVAudioSessionPortDescription *p in route.outputs) {
        [outs addObject:[NSString stringWithFormat:@"%@ (%@)", p.portName, p.portType]];
    }
    NSMutableArray *ins = [NSMutableArray array];
    for (AVAudioSessionPortDescription *p in route.inputs) {
        [ins addObject:[NSString stringWithFormat:@"%@ (%@)", p.portName, p.portType]];
    }
    return @{
        @"outputVolume": @(sess.outputVolume * 100.0),
        @"sampleRate": @(sess.sampleRate),
        @"ioBufferMs": @(sess.IOBufferDuration * 1000.0),
        @"outputs": outs.count ? [outs componentsJoinedByString:@", "] : @"Głośnik wewnętrzny",
        @"inputs": ins.count ? [ins componentsJoinedByString:@", "] : @"Mikrofon wbudowany",
        @"category": sess.category ?: @"—"
    };
}

#pragma mark - Battery (IOKit IOPMPowerSource)

- (NSDictionary *)batteryInfo {
    NSMutableDictionary *res = [NSMutableDictionary dictionary];
    UIDevice *dev = [UIDevice currentDevice];
    float uiLevel = dev.batteryLevel;
    res[@"levelPercent"] = @(uiLevel >= 0 ? uiLevel * 100.0 : -1.0);

    NSString *stateStr = @"Nieznany";
    switch (dev.batteryState) {
        case UIDeviceBatteryStateCharging: stateStr = @"Ładowanie"; break;
        case UIDeviceBatteryStateFull: stateStr = @"Naładowana (100%)"; break;
        case UIDeviceBatteryStateUnplugged: stateStr = @"Rozładowywanie"; break;
        default: break;
    }
    res[@"state"] = stateStr;
    res[@"iokitAvailable"] = @(NO);

    if (_iokitHandle) {
        dc_IOServiceMatching_fn pMatching = (dc_IOServiceMatching_fn)dlsym(_iokitHandle, "IOServiceMatching");
        dc_IOServiceGetMatchingService_fn pGetSvc = (dc_IOServiceGetMatchingService_fn)dlsym(_iokitHandle, "IOServiceGetMatchingService");
        dc_IORegistryEntryCreateCFProperties_fn pGetProps = (dc_IORegistryEntryCreateCFProperties_fn)dlsym(_iokitHandle, "IORegistryEntryCreateCFProperties");
        dc_IOObjectRelease_fn pRelease = (dc_IOObjectRelease_fn)dlsym(_iokitHandle, "IOObjectRelease");

        if (pMatching && pGetSvc && pGetProps && pRelease) {
            dc_io_service_t svc = pGetSvc(0, pMatching("IOPMPowerSource"));
            if (!svc) svc = pGetSvc(0, pMatching("AppleSmartBattery"));
            if (svc) {
                CFMutableDictionaryRef propsRef = NULL;
                if (pGetProps(svc, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS && propsRef) {
                    NSDictionary *props = CFBridgingRelease(propsRef);
                    res[@"iokitAvailable"] = @(YES);
                    res[@"rawProps"] = props;

                    NSNumber *curCap = props[@"CurrentCapacity"];
                    NSNumber *maxCap = props[@"MaxCapacity"];
                    NSNumber *designCap = props[@"DesignCapacity"];
                    NSNumber *rawCurCap = props[@"AppleRawCurrentCapacity"];
                    NSNumber *rawMaxCap = props[@"AppleRawMaxCapacity"];
                    NSNumber *voltage = props[@"Voltage"];
                    NSNumber *instAmp = props[@"InstantAmperage"] ?: props[@"Amperage"];
                    NSNumber *temp = props[@"Temperature"];
                    NSNumber *cycles = props[@"CycleCount"];
                    NSNumber *isCharging = props[@"IsCharging"];
                    NSNumber *extConnected = props[@"ExternalConnected"];
                    NSNumber *fullyCharged = props[@"FullyCharged"];
                    NSNumber *timeRem = props[@"TimeRemaining"];
                    NSDictionary *adapter = props[@"AdapterDetails"];

                    if (curCap && maxCap && maxCap.doubleValue > 0 && curCap.doubleValue <= 100 && maxCap.doubleValue <= 100) {
                        res[@"levelPercent"] = curCap;
                    } else if (rawCurCap && rawMaxCap && rawMaxCap.doubleValue > 0) {
                        res[@"levelPercent"] = @((rawCurCap.doubleValue / rawMaxCap.doubleValue) * 100.0);
                    }

                    if (isCharging && isCharging.boolValue) res[@"state"] = @"Ładowanie";
                    else if (fullyCharged && fullyCharged.boolValue) res[@"state"] = @"Naładowana (100%)";
                    else if (extConnected && !extConnected.boolValue) res[@"state"] = @"Rozładowywanie";

                    NSNumber *dispCur = rawCurCap ?: curCap;
                    NSNumber *dispMax = rawMaxCap ?: maxCap;
                    if (dispCur) res[@"currentCapacityMah"] = dispCur;
                    if (dispMax) res[@"maxCapacityMah"] = dispMax;
                    if (designCap) res[@"designCapacityMah"] = designCap;

                    if (dispMax && designCap && designCap.doubleValue > 0 && dispMax.doubleValue > 100) {
                        double health = (dispMax.doubleValue / designCap.doubleValue) * 100.0;
                        res[@"healthPercent"] = @(MIN(105.0, health));
                    }
                    if (voltage) res[@"voltageMv"] = voltage;
                    if (instAmp) {
                        int32_t ampSigned = (int32_t)instAmp.longLongValue;
                        res[@"amperageMa"] = @(ampSigned);
                        if (voltage) {
                            double watts = (voltage.doubleValue / 1000.0) * (ampSigned / 1000.0);
                            res[@"powerWatts"] = @(watts);
                        }
                    }
                    if (temp) res[@"temperatureC"] = @(temp.doubleValue / 100.0);
                    if (cycles) res[@"cycleCount"] = cycles;
                    if (isCharging) res[@"isCharging"] = isCharging;
                    if (extConnected) res[@"externalConnected"] = extConnected;
                    if (fullyCharged) res[@"fullyCharged"] = fullyCharged;
                    if (timeRem && timeRem.intValue > 0 && timeRem.intValue < 65535) {
                        res[@"timeRemainingMin"] = timeRem;
                    }
                    if ([adapter isKindOfClass:[NSDictionary class]]) {
                        res[@"adapterWatts"] = adapter[@"Watts"] ?: @(0);
                        res[@"adapterCurrent"] = adapter[@"Current"] ?: @(0);
                        res[@"adapterVoltage"] = adapter[@"Voltage"] ?: @(0);
                        res[@"adapterDescription"] = adapter[@"Description"] ?: @"USB / Zasilacz";
                    }
                }
                pRelease(svc);
            }
        }
    }
    return res;
}

#pragma mark - Thermal Sensors (Cached IOKit HID Client)

- (NSArray<NSDictionary *> *)thermalSensors {
    NSMutableArray *sensors = [NSMutableArray array];
    if (!_iokitHandle) return sensors;

    dc_IOHIDEventSystemClientCreate_fn pCreate = (dc_IOHIDEventSystemClientCreate_fn)dlsym(_iokitHandle, "IOHIDEventSystemClientCreate");
    dc_IOHIDEventSystemClientSetMatching_fn pSetMatch = (dc_IOHIDEventSystemClientSetMatching_fn)dlsym(_iokitHandle, "IOHIDEventSystemClientSetMatching");
    dc_IOHIDEventSystemClientCopyServices_fn pCopySvcs = (dc_IOHIDEventSystemClientCopyServices_fn)dlsym(_iokitHandle, "IOHIDEventSystemClientCopyServices");
    dc_IOHIDServiceClientCopyProperty_fn pCopyProp = (dc_IOHIDServiceClientCopyProperty_fn)dlsym(_iokitHandle, "IOHIDServiceClientCopyProperty");
    dc_IOHIDServiceClientCopyEvent_fn pCopyEvent = (dc_IOHIDServiceClientCopyEvent_fn)dlsym(_iokitHandle, "IOHIDServiceClientCopyEvent");
    dc_IOHIDEventGetFloatValue_fn pGetFloat = (dc_IOHIDEventGetFloatValue_fn)dlsym(_iokitHandle, "IOHIDEventGetFloatValue");

    if (!pCreate || !pSetMatch || !pCopySvcs || !pCopyProp || !pCopyEvent || !pGetFloat) {
        return sensors;
    }

    if (!_hidThermalClient) {
        _hidThermalClient = pCreate(kCFAllocatorDefault);
        if (_hidThermalClient) {
            NSDictionary *matching = @{@"PrimaryUsagePage": @(0xff00), @"PrimaryUsage": @(5)};
            pSetMatch(_hidThermalClient, (__bridge CFDictionaryRef)matching);
        }
    }
    if (!_hidThermalClient) return sensors;

    CFArrayRef svcs = pCopySvcs(_hidThermalClient);
    if (svcs) {
        CFIndex count = CFArrayGetCount(svcs);
        for (CFIndex i = 0; i < count; i++) {
            CFTypeRef svc = CFArrayGetValueAtIndex(svcs, i);
            CFTypeRef nameRef = pCopyProp(svc, CFSTR("Product"));
            id rawName = nameRef ? CFBridgingRelease(nameRef) : nil;
            NSString *name = ([rawName isKindOfClass:[NSString class]] && [rawName length] > 0)
                             ? (NSString *)rawName
                             : [NSString stringWithFormat:@"Czujnik #%ld", (long)i];
            CFTypeRef event = pCopyEvent(svc, 15, 0, 0);
            if (event) {
                double tempC = (double)pGetFloat(event, (15 << 16));
                CFRelease(event);
                if (tempC > 0.1 && tempC < 150.0) {
                    [sensors addObject:@{@"name": name, @"tempC": @(tempC)}];
                }
            }
        }
        CFRelease(svcs);
    }

    [sensors sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] compare:b[@"name"]];
    }];
    return sensors;
}

#pragma mark - System / OS / Jailbreak

- (NSTimeInterval)uptimeSeconds {
    struct timeval boottime;
    int mib[2] = {CTL_KERN, KERN_BOOTTIME};
    size_t size = sizeof(boottime);
    if (sysctl(mib, 2, &boottime, &size, NULL, 0) == 0 && boottime.tv_sec != 0) {
        time_t now = time(NULL);
        return (NSTimeInterval)(now - boottime.tv_sec);
    }
    return [NSProcessInfo processInfo].systemUptime;
}

- (NSDictionary *)systemInfo {
    UIDevice *dev = [UIDevice currentDevice];
    struct utsname u;
    u.machine[0] = '\0';
    u.version[0] = '\0';
    u.nodename[0] = '\0';
    uname(&u);

    NSString *machine = [self sysctlString:@"hw.machine"] ?: [NSString stringWithUTF8String:u.machine];
    NSString *hwModel = [self sysctlString:@"hw.model"] ?: @"—";
    NSString *osBuild = [self sysctlString:@"kern.osversion"] ?: @"—";
    NSString *osType = [self sysctlString:@"kern.ostype"] ?: @"Darwin";
    NSString *osRelease = [self sysctlString:@"kern.osrelease"] ?: @"—";

    NSString *marketing = [self deviceHardwareDatabaseForMachine:machine][@"name"] ?: machine;

    NSString *jbDetails = [self jbModeDescription];

    struct timeval boottime = {0, 0};
    int mib[2] = {CTL_KERN, KERN_BOOTTIME};
    size_t bsize = sizeof(boottime);
    NSString *bootStr = @"—";
    if (sysctl(mib, 2, &boottime, &bsize, NULL, 0) == 0 && boottime.tv_sec != 0) {
        NSDate *bootDate = [NSDate dateWithTimeIntervalSince1970:boottime.tv_sec];
        NSDateFormatter *df = [[NSDateFormatter alloc] init];
        df.dateFormat = @"yyyy-MM-dd HH:mm:ss";
        bootStr = [df stringFromDate:bootDate];
    }

    id boardId = [self mobileGestaltAnswer:@"BoardId"];
    id chipId  = [self mobileGestaltAnswer:@"ChipID"];
    id hwPlat  = [self mobileGestaltAnswer:@"HardwarePlatform"];
    id serial  = [self mobileGestaltAnswer:@"SerialNumber"];

    return @{
        @"deviceName": dev.name ?: @"iPad",
        @"marketingModel": marketing,
        @"machine": machine ?: @"—",
        @"hwModel": hwModel,
        @"osName": dev.systemName ?: @"iOS",
        @"osVersion": dev.systemVersion ?: @"—",
        @"osBuild": osBuild,
        @"kernelType": osType,
        @"kernelRelease": osRelease,
        @"kernelVersion": [NSString stringWithUTF8String:u.version] ?: @"—",
        @"hostname": [NSString stringWithUTF8String:u.nodename] ?: @"—",
        @"bootTime": bootStr,
        @"uptime": [SysProbe formatDuration:[self uptimeSeconds]],
        @"jailbreak": jbDetails,
        @"uid": @(getuid()),
        @"euid": @(geteuid()),
        @"pid": @(getpid()),
        @"locale": [[NSLocale currentLocale] localeIdentifier] ?: @"—",
        @"timezone": [[NSTimeZone localTimeZone] name] ?: @"—",
        @"boardId": boardId ? [NSString stringWithFormat:@"%@", boardId] : @"—",
        @"chipId": chipId ? [NSString stringWithFormat:@"0x%llX", [chipId unsignedLongLongValue]] : @"—",
        @"hwPlatform": hwPlat ? [NSString stringWithFormat:@"%@", hwPlat] : @"—",
        @"serial": serial ? [NSString stringWithFormat:@"%@", serial] : @"—"
    };
}

#pragma mark - Network & TCP Ping

- (NSArray<DCNetInterfaceInfo *> *)networkInterfaces {
    struct ifaddrs *addrs = NULL;
    if (getifaddrs(&addrs) != 0) return @[];

    NSMutableDictionary<NSString *, DCNetInterfaceInfo *> *map = [NSMutableDictionary dictionary];
    for (struct ifaddrs *cur = addrs; cur != NULL; cur = cur->ifa_next) {
        if (!cur->ifa_name) continue;
        NSString *name = [NSString stringWithUTF8String:cur->ifa_name];
        DCNetInterfaceInfo *info = map[name];
        if (!info) {
            info = [[DCNetInterfaceInfo alloc] init];
            info.name = name;
            info.isUp = (cur->ifa_flags & IFF_UP) != 0;
            info.isRunning = (cur->ifa_flags & IFF_RUNNING) != 0;
            NSMutableArray *fl = [NSMutableArray array];
            if (cur->ifa_flags & IFF_UP) [fl addObject:@"UP"];
            if (cur->ifa_flags & IFF_RUNNING) [fl addObject:@"RUNNING"];
            if (cur->ifa_flags & IFF_LOOPBACK) [fl addObject:@"LOOPBACK"];
            if (cur->ifa_flags & IFF_BROADCAST) [fl addObject:@"BROADCAST"];
            if (cur->ifa_flags & IFF_MULTICAST) [fl addObject:@"MULTICAST"];
            if (cur->ifa_flags & IFF_POINTOPOINT) [fl addObject:@"P2P"];
            info.flagsString = [fl componentsJoinedByString:@", "];
            map[name] = info;
        }

        if (!cur->ifa_addr) continue;
        sa_family_t fam = cur->ifa_addr->sa_family;
        if (fam == AF_INET) {
            char buf[INET_ADDRSTRLEN];
            struct sockaddr_in *sin = (struct sockaddr_in *)cur->ifa_addr;
            if (inet_ntop(AF_INET, &sin->sin_addr, buf, sizeof(buf))) {
                info.ipv4 = [NSString stringWithUTF8String:buf];
            }
            if (cur->ifa_netmask) {
                struct sockaddr_in *nm = (struct sockaddr_in *)cur->ifa_netmask;
                if (inet_ntop(AF_INET, &nm->sin_addr, buf, sizeof(buf))) {
                    info.netmask = [NSString stringWithUTF8String:buf];
                }
            }
            if ((cur->ifa_flags & IFF_BROADCAST) && cur->ifa_dstaddr) {
                struct sockaddr_in *bc = (struct sockaddr_in *)cur->ifa_dstaddr;
                if (inet_ntop(AF_INET, &bc->sin_addr, buf, sizeof(buf))) {
                    info.broadcast = [NSString stringWithUTF8String:buf];
                }
            }
        } else if (fam == AF_INET6) {
            char buf[INET6_ADDRSTRLEN];
            struct sockaddr_in6 *sin6 = (struct sockaddr_in6 *)cur->ifa_addr;
            if (inet_ntop(AF_INET6, &sin6->sin6_addr, buf, sizeof(buf))) {
                if (!info.ipv6 || [info.ipv6 hasPrefix:@"fe80"]) {
                    info.ipv6 = [NSString stringWithUTF8String:buf];
                }
            }
        } else if (fam == AF_LINK) {
            struct sockaddr_dl *sdl = (struct sockaddr_dl *)cur->ifa_addr;
            if (sdl && sdl->sdl_alen == 6) {
                unsigned char *mac = (unsigned char *)LLADDR(sdl);
                info.macAddress = [NSString stringWithFormat:@"%02X:%02X:%02X:%02X:%02X:%02X",
                                   mac[0], mac[1], mac[2], mac[3], mac[4], mac[5]];
            }
            if (cur->ifa_data) {
                struct if_data *ifd = (struct if_data *)cur->ifa_data;
                info.mtu = ifd->ifi_mtu;
                info.rxBytes = ifd->ifi_ibytes;
                info.txBytes = ifd->ifi_obytes;
                info.rxPackets = ifd->ifi_ipackets;
                info.txPackets = ifd->ifi_opackets;
                info.rxErrors = ifd->ifi_ierrors;
                info.txErrors = ifd->ifi_oerrors;
            }
        }
    }
    freeifaddrs(addrs);

    return [[map allValues] sortedArrayUsingComparator:^NSComparisonResult(DCNetInterfaceInfo *a, DCNetInterfaceInfo *b) {
        BOOL aHasIP = (a.ipv4.length > 0 && ![a.name hasPrefix:@"lo"]);
        BOOL bHasIP = (b.ipv4.length > 0 && ![b.name hasPrefix:@"lo"]);
        if (aHasIP != bHasIP) return aHasIP ? NSOrderedAscending : NSOrderedDescending;
        return [a.name compare:b.name];
    }];
}

- (NSDictionary *)wifiInfo {
    NSMutableDictionary *res = [NSMutableDictionary dictionary];
    CFArrayRef ifaces = CNCopySupportedInterfaces();
    if (ifaces) {
        for (NSString *ifName in (__bridge NSArray *)ifaces) {
            CFDictionaryRef infoRef = CNCopyCurrentNetworkInfo((__bridge CFStringRef)ifName);
            if (infoRef) {
                NSDictionary *info = CFBridgingRelease(infoRef);
                if (info[@"SSID"]) res[@"ssid"] = info[@"SSID"];
                if (info[@"BSSID"]) res[@"bssid"] = info[@"BSSID"];
                res[@"interface"] = ifName;
                break;
            }
        }
        CFRelease(ifaces);
    }
    return res;
}

- (NSArray<NSString *> *)dnsServers {
    NSMutableArray *dns = [NSMutableArray array];
    // 1. Primary: iOS libc resolver (res_ninit)
    struct __res_state res;
    res.nscount = 0;
    if (res_ninit(&res) == 0) {
        for (int i = 0; i < res.nscount; i++) {
            char buf[INET_ADDRSTRLEN];
            if (inet_ntop(AF_INET, &res.nsaddr_list[i].sin_addr, buf, sizeof(buf))) {
                NSString *ip = [NSString stringWithUTF8String:buf];
                if (ip.length > 0 && ![ip isEqualToString:@"0.0.0.0"] && ![dns containsObject:ip]) {
                    [dns addObject:ip];
                }
            }
        }
        res_ndestroy(&res);
    }
    // 2. Fallback: /etc/resolv.conf
    if (dns.count == 0) {
        NSString *content = [NSString stringWithContentsOfFile:@"/etc/resolv.conf" encoding:NSUTF8StringEncoding error:nil];
        for (NSString *line in [content componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
            NSString *t = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if ([t hasPrefix:@"nameserver"]) {
                NSArray *parts = [t componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                if (parts.count >= 2) {
                    NSString *ip = [parts lastObject];
                    if (ip.length > 0 && ![dns containsObject:ip]) [dns addObject:ip];
                }
            }
        }
    }
    return dns;
}

- (NSDictionary *)sampleNetworkThroughput {
    NSArray<DCNetInterfaceInfo *> *ifaces = [self networkInterfaces];
    uint64_t totalRx = 0, totalTx = 0;
    for (DCNetInterfaceInfo *i in ifaces) {
        if ([i.name hasPrefix:@"lo"]) continue;
        totalRx += i.rxBytes;
        totalTx += i.txBytes;
    }
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    double rxRate = 0, txRate = 0;
    if (_prevNetTime > 0 && now > _prevNetTime) {
        double dt = now - _prevNetTime;
        if (totalRx >= _prevNetRx) rxRate = (double)(totalRx - _prevNetRx) / dt;
        if (totalTx >= _prevNetTx) txRate = (double)(totalTx - _prevNetTx) / dt;
    }
    _prevNetRx = totalRx;
    _prevNetTx = totalTx;
    _prevNetTime = now;

    return @{@"rxRate": @(rxRate), @"txRate": @(txRate), @"totalRx": @(totalRx), @"totalTx": @(totalTx)};
}

- (NSDictionary *)tcpPingHost:(NSString *)host port:(int)port timeoutSec:(double)timeout {
    struct addrinfo hints;
    bzero(&hints, sizeof(hints));
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;

    char portStr[16];
    snprintf(portStr, sizeof(portStr), "%d", port);

    NSTimeInterval t0 = [NSDate timeIntervalSinceReferenceDate];
    struct addrinfo *res = NULL;
    int gai = getaddrinfo(host.UTF8String, portStr, &hints, &res);
    NSTimeInterval tDns = [NSDate timeIntervalSinceReferenceDate];
    if (gai != 0 || !res) {
        return @{@"ok": @(NO), @"error": [NSString stringWithFormat:@"Błąd DNS: %s", gai_strerror(gai)]};
    }

    char ipBuf[INET_ADDRSTRLEN] = {0};
    struct sockaddr_in *sin = (struct sockaddr_in *)res->ai_addr;
    inet_ntop(AF_INET, &sin->sin_addr, ipBuf, sizeof(ipBuf));
    NSString *resolvedIP = [NSString stringWithUTF8String:ipBuf];

    int fd = socket(res->ai_family, res->ai_socktype, res->ai_protocol);
    if (fd < 0) {
        freeaddrinfo(res);
        return @{@"ok": @(NO), @"ip": resolvedIP, @"error": @"Nie udało się utworzyć gniazda"};
    }

    int flags = fcntl(fd, F_GETFL, 0);
    fcntl(fd, F_SETFL, flags | O_NONBLOCK);

    NSTimeInterval tConn0 = [NSDate timeIntervalSinceReferenceDate];
    int c = connect(fd, res->ai_addr, res->ai_addrlen);
    BOOL ok = NO;
    NSString *errMsg = nil;
    if (c == 0) {
        ok = YES;
    } else if (errno == EINPROGRESS) {
        fd_set wfds;
        FD_ZERO(&wfds);
        FD_SET(fd, &wfds);
        struct timeval tv;
        tv.tv_sec = (long)timeout;
        tv.tv_usec = (int)((timeout - (long)timeout) * 1e6);
        int sel = select(fd + 1, NULL, &wfds, NULL, &tv);
        if (sel > 0) {
            int so_err = 0;
            socklen_t len = sizeof(so_err);
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &so_err, &len);
            if (so_err == 0) ok = YES;
            else errMsg = [NSString stringWithFormat:@"Błąd połączenia: %s", strerror(so_err)];
        } else if (sel == 0) {
            errMsg = @"Przekroczono czas oczekiwania (Timeout)";
        } else {
            errMsg = @"Błąd select()";
        }
    } else {
        errMsg = [NSString stringWithFormat:@"%s", strerror(errno)];
    }

    NSTimeInterval tConn1 = [NSDate timeIntervalSinceReferenceDate];
    close(fd);
    freeaddrinfo(res);

    return @{
        @"ok": @(ok),
        @"ip": resolvedIP ?: @"—",
        @"dnsMs": @((tDns - t0) * 1000.0),
        @"rttMs": @((tConn1 - tConn0) * 1000.0),
        @"error": errMsg ?: @""
    };
}

#pragma mark - Processes (Fixed Mach Timebase CPU% + Args + Kill)

- (NSString *)processArgumentsForPID:(pid_t)pid {
    int mib[3] = {CTL_KERN, KERN_PROCARGS2, pid};
    size_t size = 0;
    if (sysctl(mib, 3, NULL, &size, NULL, 0) != 0 || size == 0) return nil;
    if (size > 524288) size = 524288;
    char *buf = malloc(size + 1);
    if (!buf) return nil;
    NSString *result = nil;
    if (sysctl(mib, 3, buf, &size, NULL, 0) == 0 && size > sizeof(int)) {
        buf[size] = '\0';
        int argc = 0;
        memcpy(&argc, buf, sizeof(int));
        char *cp = buf + sizeof(int);
        char *end = buf + size;
        // Skip exec_path
        while (cp < end && *cp != '\0') cp++;
        // Skip trailing NULs
        while (cp < end && *cp == '\0') cp++;
        NSMutableArray *args = [NSMutableArray array];
        for (int i = 0; i < argc && cp < end; i++) {
            NSString *arg = [NSString stringWithUTF8String:cp];
            if (arg.length > 0) [args addObject:arg];
            while (cp < end && *cp != '\0') cp++;
            while (cp < end && *cp == '\0') cp++;
        }
        if (args.count > 0) result = [args componentsJoinedByString:@" "];
    }
    free(buf);
    return result;
}

- (BOOL)sendSignal:(int)sig toPID:(pid_t)pid error:(NSString **)errOut {
    if (pid <= 1 || pid == getpid()) {
        if (errOut) *errOut = @"Nie można zakończyć procesu jądra, launchd ani samej aplikacji DevCheck.";
        return NO;
    }
    if (kill(pid, sig) == 0) return YES;
    if (errOut) *errOut = [NSString stringWithFormat:@"Błąd kill(%d): %s (EUID=%u)", pid, strerror(errno), geteuid()];
    return NO;
}

- (NSArray<DCProcessInfo *> *)allProcesses {
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
    size_t size = 0;
    if (sysctl(mib, 4, NULL, &size, NULL, 0) != 0 || size == 0) return @[];

    size += size / 4;
    struct kinfo_proc *procs = malloc(size);
    if (!procs) return @[];

    if (sysctl(mib, 4, procs, &size, NULL, 0) != 0) {
        free(procs);
        return @[];
    }

    int count = (int)(size / sizeof(struct kinfo_proc));
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    double dt = (_prevProcTime > 0 && now > _prevProcTime) ? (now - _prevProcTime) : 0.0;

    NSMutableDictionary<NSNumber *, NSNumber *> *newCpuTimes = [NSMutableDictionary dictionaryWithCapacity:count];
    NSMutableArray<DCProcessInfo *> *list = [NSMutableArray arrayWithCapacity:count];

    for (int i = 0; i < count; i++) {
        struct kinfo_proc *kp = &procs[i];
        DCProcessInfo *p = [[DCProcessInfo alloc] init];
        p.pid = kp->kp_proc.p_pid;
        p.ppid = kp->kp_eproc.e_ppid;
        p.uid = kp->kp_eproc.e_ucred.cr_uid;
        p.priority = kp->kp_proc.p_priority;
        p.niceVal = kp->kp_proc.p_nice;
        p.startTime = (NSTimeInterval)kp->kp_proc.p_un.__p_starttime.tv_sec;
        p.name = [NSString stringWithUTF8String:kp->kp_proc.p_comm] ?: @"?";

        NSNumber *uidKey = @(p.uid);
        NSString *cachedUser = _uidNameCache[uidKey];
        if (!cachedUser) {
            struct passwd *pw = getpwuid(p.uid);
            cachedUser = pw ? [NSString stringWithUTF8String:pw->pw_name] : [NSString stringWithFormat:@"%u", p.uid];
            _uidNameCache[uidKey] = cachedUser;
        }
        p.user = cachedUser;

        switch (kp->kp_proc.p_stat) {
            case SIDL:  p.state = @"Idle"; break;
            case SRUN:  p.state = @"Running"; break;
            case SSLEEP: p.state = @"Sleeping"; break;
            case SSTOP: p.state = @"Stopped"; break;
            case SZOMB: p.state = @"Zombie"; break;
            default:    p.state = @"Active"; break;
        }

        if (_procPidInfo) {
            struct dc_proc_taskinfo ti;
            bzero(&ti, sizeof(ti));
            int ret = _procPidInfo(p.pid, DC_PROC_PIDTASKINFO, 0, &ti, sizeof(ti));
            if (ret == sizeof(ti)) {
                p.rssBytes = ti.pti_resident_size;
                p.vszBytes = ti.pti_virtual_size;
                p.threadCount = ti.pti_threadnum;
                // FIX: Convert Mach absolute ticks to nanoseconds using mach_timebase_info!
                uint64_t totalTicks = ti.pti_total_user + ti.pti_total_system;
                uint64_t totalNs = (uint64_t)((double)totalTicks * (double)_timebase.numer / (double)_timebase.denom);
                p.cpuTimeNs = totalNs;
                NSNumber *pidKey = @(p.pid);
                newCpuTimes[pidKey] = @(totalNs);
                NSNumber *prevNs = _prevProcCpuTime[pidKey];
                if (prevNs && dt > 0.05 && totalNs >= prevNs.unsignedLongLongValue) {
                    double dSec = (double)(totalNs - prevNs.unsignedLongLongValue) / 1e9;
                    p.cpuPercent = MIN(200.0, (dSec / dt) * 100.0);
                }
            }
        }

        if (_procPidPath) {
            char pathBuf[DC_PROC_PIDPATHINFO_MAXSIZE];
            int ret = _procPidPath(p.pid, pathBuf, sizeof(pathBuf));
            if (ret > 0) {
                pathBuf[MIN(ret, DC_PROC_PIDPATHINFO_MAXSIZE - 1)] = '\0';
                p.path = [NSString stringWithUTF8String:pathBuf];
            }
        }
        if (!p.path) p.path = p.name;

        [list addObject:p];
    }

    free(procs);
    _prevProcCpuTime = newCpuTimes;
    _prevProcTime = now;
    return list;
}

#pragma mark - Cameras

- (NSArray<NSDictionary *> *)cameraInfos {
    NSArray<AVCaptureDevice *> *devs = [AVCaptureDevice devicesWithMediaType:AVMediaTypeVideo];
    NSMutableArray *list = [NSMutableArray array];
    for (AVCaptureDevice *d in devs) {
        NSString *pos = @"Nieznana";
        if (d.position == AVCaptureDevicePositionBack) pos = @"Tylna (Back)";
        else if (d.position == AVCaptureDevicePositionFront) pos = @"Przednia (Front)";

        int maxW = 0, maxH = 0;
        double maxFPS = 0;
        int maxPhotoW = 0, maxPhotoH = 0;
        for (AVCaptureDeviceFormat *fmt in d.formats) {
            CMVideoDimensions dim = CMVideoFormatDescriptionGetDimensions(fmt.formatDescription);
            if (dim.width * dim.height > maxW * maxH) {
                maxW = dim.width;
                maxH = dim.height;
            }
            CMVideoDimensions pdim = fmt.highResolutionStillImageDimensions;
            if (pdim.width * pdim.height > maxPhotoW * maxPhotoH) {
                maxPhotoW = pdim.width;
                maxPhotoH = pdim.height;
            }
            for (AVFrameRateRange *r in fmt.videoSupportedFrameRateRanges) {
                if (r.maxFrameRate > maxFPS) maxFPS = r.maxFrameRate;
            }
        }
        double mp = (maxPhotoW * maxPhotoH) / 1e6;
        if (mp <= 0) mp = (maxW * maxH) / 1e6;

        [list addObject:@{
            @"name": d.localizedName ?: @"Kamera",
            @"position": pos,
            @"uniqueID": d.uniqueID ?: @"—",
            @"maxPhoto": [NSString stringWithFormat:@"%d × %d (%.1f MP)", maxPhotoW > 0 ? maxPhotoW : maxW, maxPhotoH > 0 ? maxPhotoH : maxH, mp],
            @"maxVideo": [NSString stringWithFormat:@"%d × %d @ %.0f FPS", maxW, maxH, maxFPS],
            @"hasFlash": @(d.hasFlash),
            @"hasTorch": @(d.hasTorch),
            @"focus": @([d isFocusModeSupported:AVCaptureFocusModeContinuousAutoFocus]),
            @"isoRange": [NSString stringWithFormat:@"%.0f – %.0f", d.activeFormat.minISO, d.activeFormat.maxISO],
            @"maxZoom": @(d.activeFormat.videoMaxZoomFactor),
            @"formatsCount": @(d.formats.count)
        }];
    }
    return list;
}

#pragma mark - Installed Apps

- (NSArray<DCAppInfo *> *)installedApps {
    NSMutableArray<DCAppInfo *> *apps = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];

    NSArray *sysApps = [fm contentsOfDirectoryAtPath:@"/Applications" error:nil];
    for (NSString *entry in sysApps) {
        if (![entry hasSuffix:@".app"]) continue;
        NSString *appPath = [@"/Applications" stringByAppendingPathComponent:entry];
        NSDictionary *pl = [NSDictionary dictionaryWithContentsOfFile:[appPath stringByAppendingPathComponent:@"Info.plist"]];
        if (!pl) continue;
        DCAppInfo *a = [[DCAppInfo alloc] init];
        a.name = pl[@"CFBundleDisplayName"] ?: pl[@"CFBundleName"] ?: [entry stringByDeletingPathExtension];
        a.bundleId = pl[@"CFBundleIdentifier"] ?: @"—";
        a.version = pl[@"CFBundleShortVersionString"] ?: pl[@"CFBundleVersion"] ?: @"—";
        a.minOS = pl[@"MinimumOSVersion"] ?: @"—";
        a.type = @"System";
        a.path = appPath;
        [apps addObject:a];
    }

    NSString *userRoot = @"/var/mobile/Containers/Bundle/Application";
    NSArray *uuids = [fm contentsOfDirectoryAtPath:userRoot error:nil];
    for (NSString *uuid in uuids) {
        NSString *dir = [userRoot stringByAppendingPathComponent:uuid];
        NSArray *sub = [fm contentsOfDirectoryAtPath:dir error:nil];
        for (NSString *entry in sub) {
            if (![entry hasSuffix:@".app"]) continue;
            NSString *appPath = [dir stringByAppendingPathComponent:entry];
            NSDictionary *pl = [NSDictionary dictionaryWithContentsOfFile:[appPath stringByAppendingPathComponent:@"Info.plist"]];
            if (!pl) continue;
            DCAppInfo *a = [[DCAppInfo alloc] init];
            a.name = pl[@"CFBundleDisplayName"] ?: pl[@"CFBundleName"] ?: [entry stringByDeletingPathExtension];
            a.bundleId = pl[@"CFBundleIdentifier"] ?: @"—";
            a.version = pl[@"CFBundleShortVersionString"] ?: pl[@"CFBundleVersion"] ?: @"—";
            a.minOS = pl[@"MinimumOSVersion"] ?: @"—";
            a.type = @"Użytkownika";
            a.path = appPath;
            [apps addObject:a];
        }
    }

    [apps sortUsingComparator:^NSComparisonResult(DCAppInfo *a, DCAppInfo *b) {
        return [a.name localizedCaseInsensitiveCompare:b.name];
    }];
    return apps;
}

#pragma mark - Crash Logs

- (NSArray<NSDictionary *> *)recentCrashLogs {
    NSString *dir = @"/var/mobile/Library/Logs/CrashReporter";
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *files = [fm contentsOfDirectoryAtPath:dir error:nil];
    NSMutableArray *list = [NSMutableArray array];
    for (NSString *f in files) {
        if (![f hasSuffix:@".ips"] && ![f hasSuffix:@".crash"] && ![f hasSuffix:@".log"] && ![f hasSuffix:@".plist"]) continue;
        NSString *full = [dir stringByAppendingPathComponent:f];
        NSDictionary *attrs = [fm attributesOfItemAtPath:full error:nil];
        NSDate *mod = attrs[NSFileModificationDate] ?: [NSDate distantPast];
        NSNumber *sz = attrs[NSFileSize] ?: @(0);
        [list addObject:@{@"name": f, @"path": full, @"date": mod, @"size": sz}];
    }
    [list sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [b[@"date"] compare:a[@"date"]];
    }];
    if (list.count > 25) return [list subarrayWithRange:NSMakeRange(0, 25)];
    return list;
}

#pragma mark - Jailbreak Diagnostics & Utilities (Rootful + Rootless + Non-JB)

- (NSString *)jbRootPrefix {
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:@"/var/jb/usr/bin"] || [fm fileExistsAtPath:@"/var/jb/var/lib/dpkg/status"]) {
        return @"/var/jb";
    }
    if ([fm fileExistsAtPath:@"/var/lib/dpkg/status"] || [fm fileExistsAtPath:@"/Applications/Cydia.app"] || [fm fileExistsAtPath:@"/usr/sbin/sshd"]) {
        return @"";
    }
    return nil;
}

- (NSString *)jbModeDescription {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *prefix = [self jbRootPrefix];
    if (!prefix) {
        return (geteuid() == 0) ? @"ROOT (TrollStore / Unsandboxed)" : @"None (Stock iOS)";
    }
    BOOL rootless = [prefix isEqualToString:@"/var/jb"];
    NSMutableArray *parts = [NSMutableArray array];
    [parts addObject:(rootless ? @"Rootless /var/jb" : @"Rootful")];
    if ([fm fileExistsAtPath:@"/Applications/Cydia.app"]) [parts addObject:@"Cydia"];
    if ([fm fileExistsAtPath:@"/Applications/Sileo.app"] || [fm fileExistsAtPath:@"/var/jb/Applications/Sileo.app"]) [parts addObject:@"Sileo"];
    if ([fm fileExistsAtPath:@"/usr/sbin/sshd"] || [fm fileExistsAtPath:@"/var/jb/usr/sbin/sshd"]) [parts addObject:@"OpenSSH"];
    if ([fm fileExistsAtPath:@"/Library/MobileSubstrate/MobileSubstrate.dylib"] || [fm fileExistsAtPath:@"/var/jb/usr/lib/libellekit.dylib"]) [parts addObject:@"TweakInject"];
    if (geteuid() == 0) [parts addObject:@"ROOT"];
    return [parts componentsJoinedByString:@", "];
}

- (NSString *)runRootCommand:(NSString *)cmd {
    if (cmd.length == 0) return @"";
    NSString *fullCmd = [NSString stringWithFormat:@"PATH=/var/jb/usr/local/sbin:/var/jb/usr/local/bin:/var/jb/usr/sbin:/var/jb/usr/bin:/var/jb/sbin:/var/jb/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin %@ 2>&1", cmd];
    FILE *fp = popen(fullCmd.UTF8String, "r");
    if (!fp) return [NSString stringWithFormat:@"Błąd popen(): %s", strerror(errno)];
    NSMutableString *out = [NSMutableString string];
    char buf[1024];
    size_t total = 0;
    while (fgets(buf, sizeof(buf), fp) != NULL) {
        NSString *chunk = [NSString stringWithUTF8String:buf];
        if (chunk) [out appendString:chunk];
        total += strlen(buf);
        if (total > 120000) {
            [out appendString:@"\n... (wyjście przycięte do 120 KB) ...\n"];
            break;
        }
    }
    int status = pclose(fp);
    if (out.length == 0) {
        return [NSString stringWithFormat:@"(Zakończono z kodem %d, brak wyjścia)", status];
    }
    return out;
}

- (NSString *)tweakDirectory {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *candidates = @[
        @"/var/jb/Library/MobileSubstrate/DynamicLibraries",
        @"/Library/MobileSubstrate/DynamicLibraries",
        @"/var/jb/usr/lib/TweakInject",
        @"/usr/lib/TweakInject"
    ];
    for (NSString *c in candidates) {
        if ([fm fileExistsAtPath:c]) return c;
    }
    return @"/Library/MobileSubstrate/DynamicLibraries";
}

- (NSArray<NSDictionary *> *)substrateTweaks {
    NSString *dir = [self tweakDirectory];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *files = [fm contentsOfDirectoryAtPath:dir error:nil];
    NSMutableArray *tweaks = [NSMutableArray array];

    for (NSString *f in files) {
        BOOL enabled = [f hasSuffix:@".dylib"];
        BOOL disabled = [f hasSuffix:@".dylib.disabled"];
        if (!enabled && !disabled) continue;

        NSString *baseName = enabled ? [f substringToIndex:f.length - 6] : [f substringToIndex:f.length - 15];
        NSString *fullPath = [dir stringByAppendingPathComponent:f];
        NSDictionary *attrs = [fm attributesOfItemAtPath:fullPath error:nil];
        NSNumber *size = attrs[NSFileSize] ?: @(0);

        // Read matching .plist filter
        NSString *plistPath = [dir stringByAppendingPathComponent:[baseName stringByAppendingString:@".plist"]];
        NSDictionary *pl = [NSDictionary dictionaryWithContentsOfFile:plistPath];
        NSDictionary *filter = pl[@"Filter"];
        NSMutableArray *targets = [NSMutableArray array];
        if ([filter isKindOfClass:[NSDictionary class]]) {
            NSArray *bundles = filter[@"Bundles"];
            NSArray *execs = filter[@"Executables"];
            if ([bundles isKindOfClass:[NSArray class]]) [targets addObjectsFromArray:bundles];
            if ([execs isKindOfClass:[NSArray class]]) [targets addObjectsFromArray:execs];
        }
        NSString *targetStr = targets.count ? [targets componentsJoinedByString:@", "] : @"Globalny / Brak filtra";

        [tweaks addObject:@{
            @"name": baseName,
            @"file": f,
            @"enabled": @(enabled),
            @"size": size,
            @"targets": targetStr
        }];
    }
    [tweaks sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
    }];
    return tweaks;
}

- (BOOL)toggleTweakNamed:(NSString *)baseName enable:(BOOL)enable error:(NSString **)errOut {
    NSString *dir = [self tweakDirectory];
    NSString *enPath = [dir stringByAppendingPathComponent:[baseName stringByAppendingString:@".dylib"]];
    NSString *disPath = [dir stringByAppendingPathComponent:[baseName stringByAppendingString:@".dylib.disabled"]];
    NSString *src = enable ? disPath : enPath;
    NSString *dst = enable ? enPath : disPath;
    NSError *err = nil;
    BOOL ok = [[NSFileManager defaultManager] moveItemAtPath:src toPath:dst error:&err];
    if (!ok && errOut) *errOut = err.localizedDescription ?: @"Nie udało się zmienić nazwy pliku dylib.";
    return ok;
}

- (NSArray<NSDictionary *> *)dpkgPackages {
    NSString *prefix = [self jbRootPrefix] ?: @"";
    NSString *statusPath = [prefix stringByAppendingString:@"/var/lib/dpkg/status"];
    NSString *content = [NSString stringWithContentsOfFile:statusPath encoding:NSUTF8StringEncoding error:nil];
    if (content.length == 0) return @[];

    NSMutableArray *pkgs = [NSMutableArray array];
    NSArray *blocks = [content componentsSeparatedByString:@"\n\n"];
    for (NSString *block in blocks) {
        if (block.length < 5) continue;
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        for (NSString *line in [block componentsSeparatedByString:@"\n"]) {
            NSRange colon = [line rangeOfString:@":"];
            if (colon.location == NSNotFound || [line hasPrefix:@" "]) continue;
            NSString *k = [line substringToIndex:colon.location];
            NSString *v = [[line substringFromIndex:colon.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if ([k isEqualToString:@"Package"] || [k isEqualToString:@"Name"] ||
                [k isEqualToString:@"Version"] || [k isEqualToString:@"Section"] ||
                [k isEqualToString:@"Author"] || [k isEqualToString:@"Description"] ||
                [k isEqualToString:@"Status"]) {
                d[k] = v;
            }
        }
        NSString *status = d[@"Status"] ?: @"";
        if (d[@"Package"] && [status containsString:@"installed"]) {
            [pkgs addObject:@{
                @"package": d[@"Package"],
                @"name": d[@"Name"] ?: d[@"Package"],
                @"version": d[@"Version"] ?: @"—",
                @"section": d[@"Section"] ?: @"Inne",
                @"description": d[@"Description"] ?: @""
            }];
        }
    }
    [pkgs sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
    }];
    return pkgs;
}

- (NSArray<NSString *> *)aptRepositories {
    NSString *prefix = [self jbRootPrefix] ?: @"";
    NSString *dir = [prefix stringByAppendingString:@"/etc/apt/sources.list.d"];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *files = [fm contentsOfDirectoryAtPath:dir error:nil];
    NSMutableArray *repos = [NSMutableArray array];
    for (NSString *f in files) {
        if (![f hasSuffix:@".list"]) continue;
        NSString *txt = [NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:f] encoding:NSUTF8StringEncoding error:nil];
        for (NSString *line in [txt componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
            NSString *t = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if ([t hasPrefix:@"deb "]) {
                NSArray *parts = [t componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                if (parts.count >= 2 && ![repos containsObject:parts[1]]) {
                    [repos addObject:parts[1]];
                }
            }
        }
    }
    return repos;
}

- (NSDictionary *)launchDaemonsInfo {
    NSString *prefix = [self jbRootPrefix] ?: @"";
    NSString *dir = [prefix stringByAppendingString:@"/Library/LaunchDaemons"];
    NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil];
    NSMutableArray *custom = [NSMutableArray array];
    NSInteger appleCount = 0;
    for (NSString *f in files) {
        if (![f hasSuffix:@".plist"]) continue;
        if ([f hasPrefix:@"com.apple."]) {
            appleCount++;
        } else {
            [custom addObject:[f stringByDeletingPathExtension]];
        }
    }
    [custom sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    return @{@"custom": custom, @"appleCount": @(appleCount), @"total": @(appleCount + custom.count)};
}

- (NSArray<NSArray<NSString *> *> *)nvramVariables {
    NSString *out = [self runRootCommand:@"/usr/sbin/nvram -p"];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *line in [out componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        if (line.length == 0) continue;
        NSRange tab = [line rangeOfString:@"\t"];
        if (tab.location == NSNotFound) tab = [line rangeOfString:@" "];
        if (tab.location != NSNotFound) {
            NSString *k = [line substringToIndex:tab.location];
            NSString *v = [[line substringFromIndex:tab.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            [rows addObject:@[k, v.length > 0 ? v : @"(puste)"]];
        }
    }
    return rows;
}

- (NSArray<NSDictionary *> *)savedWifiNetworks {
    NSDictionary *pl = [NSDictionary dictionaryWithContentsOfFile:@"/Library/Preferences/SystemConfiguration/com.apple.wifi.plist"];
    id knownObj = pl[@"List of known networks"] ?: pl[@"KnownNetworks"];
    NSArray *known = nil;
    if ([knownObj isKindOfClass:[NSArray class]]) known = knownObj;
    else if ([knownObj isKindOfClass:[NSDictionary class]]) known = [(NSDictionary *)knownObj allValues];
    if (known.count == 0) return @[];
    NSMutableArray *list = [NSMutableArray array];
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"yyyy-MM-dd HH:mm";
    for (NSDictionary *net in known) {
        if (![net isKindOfClass:[NSDictionary class]]) continue;
        NSString *ssid = net[@"SSID_STR"] ?: net[@"SSID"] ?: @"(Ukryta)";
        NSString *sec = net[@"SecurityMode"] ?: net[@"WEP"] ?: @"WPA/WPA2";
        NSDate *last = net[@"lastJoined"] ?: net[@"lastAutoJoined"] ?: net[@"lastUpdated"];
        NSString *dateStr = [last isKindOfClass:[NSDate class]] ? [df stringFromDate:last] : @"—";
        [list addObject:@{@"ssid": [NSString stringWithFormat:@"%@", ssid], @"security": [NSString stringWithFormat:@"%@", sec], @"lastJoined": dateStr}];
    }
    return list;
}

- (NSString *)hostsFileContent {
    return [NSString stringWithContentsOfFile:@"/etc/hosts" encoding:NSUTF8StringEncoding error:nil] ?: @"Nie można odczytać /etc/hosts";
}

- (NSDictionary *)cleanTempAndCrashLogs {
    NSFileManager *fm = [NSFileManager defaultManager];
    uint64_t freed = 0;
    NSInteger removed = 0;
    NSArray *dirs = @[@"/var/mobile/Library/Logs/CrashReporter", @"/tmp"];
    for (NSString *dir in dirs) {
        NSArray *files = [fm contentsOfDirectoryAtPath:dir error:nil];
        for (NSString *f in files) {
            if ([dir isEqualToString:@"/tmp"] && ![f hasSuffix:@".tmp"] && ![f hasSuffix:@".log"]) continue;
            if ([dir hasSuffix:@"CrashReporter"] && ![f hasSuffix:@".ips"] && ![f hasSuffix:@".crash"] && ![f hasSuffix:@".log"]) continue;
            NSString *p = [dir stringByAppendingPathComponent:f];
            NSDictionary *a = [fm attributesOfItemAtPath:p error:nil];
            uint64_t sz = [a[NSFileSize] unsignedLongLongValue];
            if ([fm removeItemAtPath:p error:nil]) {
                freed += sz;
                removed++;
            }
        }
    }
    return @{@"freedBytes": @(freed), @"removedCount": @(removed)};
}

#pragma mark - Real Hardware Benchmarks

static uint64_t dc_prime_work(int limit) {
    uint64_t count = 0;
    for (int n = 2; n <= limit; n++) {
        int prime = 1;
        for (int d = 2; d * d <= n; d++) {
            if (n % d == 0) { prime = 0; break; }
        }
        if (prime) count++;
    }
    return count;
}

- (NSDictionary *)runCPUBenchmark {
    // 1. Single-Core Prime + Float
    NSTimeInterval t0 = [NSDate timeIntervalSinceReferenceDate];
    volatile uint64_t p1 = dc_prime_work(120000);
    volatile double fsum = 0.0;
    for (int i = 1; i <= 1500000; i++) fsum += sqrt((double)i) * 1.0001;
    NSTimeInterval t1 = [NSDate timeIntervalSinceReferenceDate];
    double singleMs = (t1 - t0) * 1000.0;
    int singleScore = (int)(500000.0 / MAX(1.0, singleMs));

    // 2. Multi-Core across all cores
    NSInteger cores = MAX(1, (NSInteger)[self sysctlInt64:@"hw.ncpu"]);
    NSTimeInterval m0 = [NSDate timeIntervalSinceReferenceDate];
    dispatch_group_t grp = dispatch_group_create();
    dispatch_queue_t q = dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0);
    for (NSInteger c = 0; c < cores; c++) {
        dispatch_group_async(grp, q, ^{
            volatile uint64_t pm = dc_prime_work(120000);
            volatile double fm = 0.0;
            for (int i = 1; i <= 1500000; i++) fm += sqrt((double)i) * 1.0001;
            (void)pm; (void)fm;
        });
    }
    dispatch_group_wait(grp, DISPATCH_TIME_FOREVER);
    NSTimeInterval m1 = [NSDate timeIntervalSinceReferenceDate];
    double multiMs = (m1 - m0) * 1000.0;
    int multiScore = (int)((500000.0 * cores) / MAX(1.0, multiMs));
    (void)p1; (void)fsum;

    return @{
        @"singleMs": @(singleMs),
        @"singleScore": @(singleScore),
        @"multiMs": @(multiMs),
        @"multiScore": @(multiScore),
        @"cores": @(cores),
        @"scaling": @(singleMs > 0 ? (singleMs * cores / MAX(1.0, multiMs)) : 1.0)
    };
}

- (NSDictionary *)runMemoryBenchmark {
    const size_t bufSize = 8 * 1024 * 1024; // 8 MB (safe on 512 MB iPad)
    const int iters = 16; // 128 MB total transfer
    uint8_t *src = malloc(bufSize);
    uint8_t *dst = malloc(bufSize);
    if (!src || !dst) {
        free(src); free(dst);
        return @{@"writeMBs": @(0), @"copyMBs": @(0)};
    }

    NSTimeInterval w0 = [NSDate timeIntervalSinceReferenceDate];
    for (int i = 0; i < iters; i++) {
        for (size_t off = 0; off < bufSize; off += 64) {
            src[off] = (uint8_t)(i + off);
        }
    }
    NSTimeInterval w1 = [NSDate timeIntervalSinceReferenceDate];

    NSTimeInterval c0 = [NSDate timeIntervalSinceReferenceDate];
    uint64_t *s64 = (uint64_t *)src;
    uint64_t *d64 = (uint64_t *)dst;
    size_t words = bufSize / sizeof(uint64_t);
    for (int i = 0; i < iters; i++) {
        for (size_t w = 0; w < words; w++) {
            d64[w] = s64[w] ^ (uint64_t)i;
        }
    }
    NSTimeInterval c1 = [NSDate timeIntervalSinceReferenceDate];

    volatile uint8_t sink = dst[bufSize - 1];
    (void)sink;
    free(src);
    free(dst);

    double totalMB = (double)(bufSize * iters) / (1024.0 * 1024.0);
    double writeMBs = totalMB / MAX(0.001, w1 - w0);
    double copyMBs  = totalMB / MAX(0.001, c1 - c0);
    return @{@"writeMBs": @(writeMBs), @"copyMBs": @(copyMBs), @"bufferMB": @(8)};
}

- (NSDictionary *)runStorageBenchmark {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@".devcheck_io_bench.tmp"];
    const size_t chunk = 1024 * 1024; // 1 MB
    const int count = 16; // 16 MB
    uint8_t *buf = malloc(chunk);
    if (!buf) return @{@"writeMBs": @(0), @"readMBs": @(0), @"error": @"Brak pamięci"};
    for (size_t i = 0; i < chunk; i++) buf[i] = (uint8_t)(i & 0xFF);

    int fd = open(path.UTF8String, O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (fd < 0) {
        free(buf);
        return @{@"writeMBs": @(0), @"readMBs": @(0), @"error": [NSString stringWithFormat:@"open write: %s", strerror(errno)]};
    }
    fcntl(fd, F_NOCACHE, 1);

    NSTimeInterval w0 = [NSDate timeIntervalSinceReferenceDate];
    size_t totalW = 0;
    for (int i = 0; i < count; i++) {
        ssize_t n = write(fd, buf, chunk);
        if (n <= 0) break;
        totalW += (size_t)n;
    }
    fsync(fd);
    NSTimeInterval w1 = [NSDate timeIntervalSinceReferenceDate];
    close(fd);

    fd = open(path.UTF8String, O_RDONLY);
    if (fd < 0) {
        unlink(path.UTF8String);
        free(buf);
        return @{@"writeMBs": @(0), @"readMBs": @(0), @"error": @"Nie można otworzyć pliku do odczytu"};
    }
    fcntl(fd, F_NOCACHE, 1);
    NSTimeInterval r0 = [NSDate timeIntervalSinceReferenceDate];
    size_t totalR = 0;
    for (int i = 0; i < count; i++) {
        ssize_t n = read(fd, buf, chunk);
        if (n <= 0) break;
        totalR += (size_t)n;
    }
    NSTimeInterval r1 = [NSDate timeIntervalSinceReferenceDate];
    close(fd);
    unlink(path.UTF8String);
    free(buf);

    double mbW = (double)totalW / (1024.0 * 1024.0);
    double mbR = (double)totalR / (1024.0 * 1024.0);
    return @{
        @"writeMBs": @(mbW / MAX(0.001, w1 - w0)),
        @"readMBs": @(mbR / MAX(0.001, r1 - r0)),
        @"sizeMB": @(count)
    };
}

#pragma mark - Formatters & Export

+ (NSString *)formatBytes:(uint64_t)bytes {
    if (bytes >= 1073741824ULL) return [NSString stringWithFormat:@"%.2f GB", bytes / 1073741824.0];
    if (bytes >= 1048576ULL)    return [NSString stringWithFormat:@"%.1f MB", bytes / 1048576.0];
    if (bytes >= 1024ULL)       return [NSString stringWithFormat:@"%.1f KB", bytes / 1024.0];
    return [NSString stringWithFormat:@"%llu B", bytes];
}

+ (NSString *)formatDuration:(NSTimeInterval)seconds {
    long total = (long)seconds;
    long days = total / 86400;
    long hrs  = (total % 86400) / 3600;
    long mins = (total % 3600) / 60;
    long secs = total % 60;
    if (days > 0) return [NSString stringWithFormat:@"%ldd %02ld:%02ld:%02ld", days, hrs, mins, secs];
    return [NSString stringWithFormat:@"%02ld:%02ld:%02ld", hrs, mins, secs];
}

- (NSString *)generateFullTextReport {
    NSMutableString *s = [NSMutableString string];
    NSDictionary *sys = [self systemInfo];
    NSDictionary *cpu = [self cpuStaticInfo];
    NSDictionary *mem = [self memoryInfo];
    NSDictionary *bat = [self batteryInfo];
    NSDictionary *gpu = [self gpuInfo];
    NSDictionary *wifi = [self wifiInfo];

    [s appendString:@"=== DevCheck iPad Raport Diagnostyczny ===\n"];
    [s appendFormat:@"Data: %@\n\n", [NSDate date]];
    [s appendFormat:@"[SYSTEM]\nModel: %@ (%@ / %@)\nSystem: %@ %@ (Build %@)\nKernel: %@ %@\nUptime: %@\nJailbreak: %@ (EUID=%@)\n\n",
     sys[@"marketingModel"], sys[@"machine"], sys[@"hwModel"],
     sys[@"osName"], sys[@"osVersion"], sys[@"osBuild"],
     sys[@"kernelType"], sys[@"kernelRelease"], sys[@"uptime"], sys[@"jailbreak"], sys[@"euid"]];

    [s appendFormat:@"[SPRZĘT]\nSoC: %@ | %@ | %@\nGPU: %@ (%@)\nRAM: %@ użyte / %@ razem (%.1f%%)\n\n",
     cpu[@"soc"], cpu[@"coresDesc"], cpu[@"clock"],
     gpu[@"renderer"], gpu[@"version"],
     [SysProbe formatBytes:[mem[@"used"] unsignedLongLongValue]],
     [SysProbe formatBytes:[mem[@"total"] unsignedLongLongValue]],
     [mem[@"usedPercent"] doubleValue]];

    NSString *tempRep = bat[@"temperatureC"] ? [NSString stringWithFormat:@"%.1f°C", [bat[@"temperatureC"] doubleValue]] : @"—";
    NSString *hlthRep = bat[@"healthPercent"] ? [NSString stringWithFormat:@"%.1f%%", [bat[@"healthPercent"] doubleValue]] : @"—";
    [s appendFormat:@"[BATERIA]\nPoziom: %.0f%% (%@)\nNapięcie: %@ mV | Prąd: %@ mA | Temp: %@\nCykle: %@ | Kondycja: %@\n\n",
     [bat[@"levelPercent"] doubleValue], bat[@"state"],
     bat[@"voltageMv"] ?: @"—", bat[@"amperageMa"] ?: @"—",
     tempRep, bat[@"cycleCount"] ?: @"—", hlthRep];

    [s appendFormat:@"[SIEĆ]\nWi-Fi SSID: %@ (%@)\nDNS: %@\n\n",
     wifi[@"ssid"] ?: @"—", wifi[@"bssid"] ?: @"—",
     [[self dnsServers] componentsJoinedByString:@", "]];

    NSArray<DCProcessInfo *> *procs = [self allProcesses];
    [s appendFormat:@"[PROCESY (%lu)]\n", (unsigned long)procs.count];
    for (DCProcessInfo *p in procs) {
        [s appendFormat:@"PID %-5d | %-10s | RSS %-9s | CPU %5.1f%% | %-20s | %@\n",
         p.pid, p.user.UTF8String, [SysProbe formatBytes:p.rssBytes].UTF8String, p.cpuPercent, p.name.UTF8String, p.path];
    }
    return s;
}

@end

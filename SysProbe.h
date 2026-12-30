#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@interface DCProcessInfo : NSObject
@property (nonatomic, assign) pid_t pid;
@property (nonatomic, assign) pid_t ppid;
@property (nonatomic, assign) uid_t uid;
@property (nonatomic, copy) NSString *user;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *args;
@property (nonatomic, copy) NSString *state;
@property (nonatomic, assign) int priority;
@property (nonatomic, assign) int niceVal;
@property (nonatomic, assign) uint64_t rssBytes;
@property (nonatomic, assign) uint64_t vszBytes;
@property (nonatomic, assign) int32_t threadCount;
@property (nonatomic, assign) double cpuPercent;
@property (nonatomic, assign) uint64_t cpuTimeNs;
@property (nonatomic, assign) NSTimeInterval startTime;
@end

@interface DCNetInterfaceInfo : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *ipv4;
@property (nonatomic, copy) NSString *netmask;
@property (nonatomic, copy) NSString *broadcast;
@property (nonatomic, copy) NSString *ipv6;
@property (nonatomic, copy) NSString *macAddress;
@property (nonatomic, copy) NSString *flagsString;
@property (nonatomic, assign) BOOL isUp;
@property (nonatomic, assign) BOOL isRunning;
@property (nonatomic, assign) uint32_t mtu;
@property (nonatomic, assign) uint64_t rxBytes;
@property (nonatomic, assign) uint64_t txBytes;
@property (nonatomic, assign) uint64_t rxPackets;
@property (nonatomic, assign) uint64_t txPackets;
@property (nonatomic, assign) uint64_t rxErrors;
@property (nonatomic, assign) uint64_t txErrors;
@end

@interface DCAppInfo : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *bundleId;
@property (nonatomic, copy) NSString *version;
@property (nonatomic, copy) NSString *minOS;
@property (nonatomic, copy) NSString *type; // "System" / "Użytkownika"
@property (nonatomic, copy) NSString *path;
@end

@interface SysProbe : NSObject

+ (instancetype)shared;

// CPU
- (NSDictionary *)sampleCPU;
- (NSDictionary *)cpuStaticInfo;
- (NSArray<NSNumber *> *)loadAverages;

// Memory
- (NSDictionary *)memoryInfo;

// Storage
- (NSArray<NSDictionary *> *)storageMounts;

// GPU
- (NSDictionary *)gpuInfo;

// Display & Audio
- (NSDictionary *)displayInfo;
- (NSDictionary *)audioInfo;

// Battery (IOKit + UIDevice)
- (NSDictionary *)batteryInfo;

// Thermal sensors (IOKit HID)
- (NSArray<NSDictionary *> *)thermalSensors;

// System / OS / Jailbreak / Identifiers / Sysctl
- (NSDictionary *)systemInfo;
- (NSTimeInterval)uptimeSeconds;
- (NSArray<NSArray<NSString *> *> *)importantSysctlValues;
- (NSString *)querySysctlKey:(NSString *)key;

// Network & Ping
- (NSArray<DCNetInterfaceInfo *> *)networkInterfaces;
- (NSDictionary *)wifiInfo;
- (NSArray<NSString *> *)dnsServers;
- (NSDictionary *)sampleNetworkThroughput;
- (NSDictionary *)tcpPingHost:(NSString *)host port:(int)port timeoutSec:(double)timeout;

// Processes
- (NSArray<DCProcessInfo *> *)allProcesses;
- (NSString *)processArgumentsForPID:(pid_t)pid;
- (BOOL)sendSignal:(int)sig toPID:(pid_t)pid error:(NSString **)errOut;

// Cameras
- (NSArray<NSDictionary *> *)cameraInfos;

// Installed Apps
- (NSArray<DCAppInfo *> *)installedApps;

// Crash Logs
- (NSArray<NSDictionary *> *)recentCrashLogs;

// Jailbreak Utilities & Diagnostics (Rootful / Rootless / Non-JB)
- (NSString *)jbRootPrefix; // "" for rootful, "/var/jb" for rootless, nil if none
- (NSString *)jbModeDescription;
- (NSString *)runRootCommand:(NSString *)cmd;
- (NSArray<NSDictionary *> *)substrateTweaks;
- (BOOL)toggleTweakNamed:(NSString *)baseName enable:(BOOL)enable error:(NSString **)errOut;
- (NSArray<NSDictionary *> *)dpkgPackages;
- (NSArray<NSString *> *)aptRepositories;
- (NSDictionary *)launchDaemonsInfo;
- (NSArray<NSArray<NSString *> *> *)nvramVariables;
- (NSArray<NSDictionary *> *)savedWifiNetworks;
- (NSString *)hostsFileContent;
- (NSDictionary *)cleanTempAndCrashLogs;

// Benchmarks (run on background queue!)
- (NSDictionary *)runCPUBenchmark;
- (NSDictionary *)runMemoryBenchmark;
- (NSDictionary *)runStorageBenchmark;

// Helpers
+ (NSString *)formatBytes:(uint64_t)bytes;
+ (NSString *)formatDuration:(NSTimeInterval)seconds;
- (NSString *)generateFullTextReport;

@end

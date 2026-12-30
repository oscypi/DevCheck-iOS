# DevCheck for iOS / iPadOS

A native, ultra-lightweight hardware, system, process, sensor, benchmark, and jailbreak diagnostics app for iPhone, iPad, and iPod touch — inspired by **DevCheck** on Android.

## Installation

### 1. Cydia / Sileo / Zebra Repository (Recommended for Jailbroken Devices)
Add this repository URL in **Cydia**, **Sileo**, or **Zebra**:
```
https://oscypi.github.io/DevCheck-iOS/
```
Or open [https://oscypi.github.io/DevCheck-iOS/](https://oscypi.github.io/DevCheck-iOS/) on your iPhone/iPad for one-tap install buttons.

### 2. Direct Download (GitHub Releases)
Download from the [Releases](https://github.com/oscypi/DevCheck-iOS/releases) page:
- **TrollStore / Sideloadly / AltStore / AppSync**: `DevCheck_1.0.0_universal.ipa`
- **Filza / `dpkg -i`**: `pl.devcheck.ipad_1.0.0_iphoneos-arm.deb`

## Key Features
- **Universal Fat Binary (`armv7` + `arm64`)**: Runs natively on 32-bit (iOS 8–10) and 64-bit (iOS 8–16+) iPhones, iPads, and iPod touches.
- **6 Languages Built-In**: English (`EN`), Polish (`PL`), German (`DE`), Spanish (`ES`), French (`FR`), Ukrainian (`UK`) — auto-detected from iOS with an instant in-app language switcher.
- **Responsive UI**: Adapts cleanly to iPhone (including Notch / Dynamic Island Safe Areas) and iPad (Portrait & Landscape).
- **9 Diagnostic Tabs**:
  1. **Dashboard**: Live CPU (per-core + 60s chart), RAM (VM64 + chart), Battery (IOKit), Network (RX/TX chart), Storage, Uptime & Thermals.
  2. **Hardware**: Full Apple device & SoC database (A5 → A18 Pro / M4), GPU (OpenGL ES), Display, VM RAM details, Mounted Filesystems, Audio routes.
  3. **System**: OS/Build, Darwin Kernel, Jailbreak status (Rootful / Rootless `/var/jb` / Stock), MobileGestalt IDs, interactive **Sysctl Explorer**, and **CrashReporter Log Viewer**.
  4. **Battery**: Deep `IOPMPowerSource` / `AppleSmartBattery` telemetry (voltage, amperage, watts, temperature, cycle count, real health %, charger details, live chart, raw IOKit registry).
  5. **Network**: Live RX/TX throughput chart, built-in **TCP Ping & DNS Latency Tester**, Wi-Fi SSID/BSSID, active DNS (`res_ninit`), and all network interfaces.
  6. **Processes**: Full live process monitor (`KERN_PROC_ALL` + `proc_pidinfo` + `KERN_PROCARGS2` + accurate `mach_timebase_info` CPU%), search, sort, pause, and **SIGTERM / SIGKILL** (when running as root).
  7. **Sensors**: Live 10 Hz Accelerometer, Gyroscope, Magnetometer, Device Motion, and all **IOKit HID hardware thermal sensors**.
  8. **Jailbreak (Rootful + Rootless)**: Built-in **Root Terminal (`#`)**, **MobileSubstrate/TweakInject ON/OFF toggle** (with Safe Mode protection), Respring, `uicache`, `ldrestart`, Reboot, CrashLog/tmp cleaner, NVRAM viewer, Saved Wi-Fi networks, LaunchDaemons, APT repos, `/etc/hosts`, `sshd_config`, and native `dpkg` package list.
  9. **Tools & Benchmarks**: Dead Pixel / Gradient / Color Bar Screen Test, Multi-Touch Test, Audio Tone Generator + Live Mic VU Meter, Live Camera Preview, **CPU / RAM / Storage NAND Benchmarks**, Camera specs, Installed Apps list, and Full Diagnostic Report Export.

## License
MIT License — see [LICENSE](LICENSE).

# FireflyMonitor.app — Native macOS Sequoia RK3588S Silicon, NPU, GPU & Live HTTPS System Center

Native `arm64e` (`PAC00`) macOS Sequoia 15.8.3 (`24H241`) Aqua desktop system monitor (`/Applications/FireflyMonitor.app` + `/usr/local/bin/firefly-monitor`) running as non-root `UID 501` (`unixnu`) on the untouched `24H241-soft-pauth-apfs-v216.macho` prelinked kernel:

- **7-Zone `TSADC` Thermals, 8-Channel `SARADC` Voltage Rails & OTP Silicon Telemetry** (`debug.firefly_sensors`)
- **Tri-Cluster `DVFS` Clock/Voltage/Power + 5-Core Mach CPU Load & 8 GiB LPDDR4 VM/APFS Telemetry** (`debug.firefly_dvfs`, `host_processor_info`, `host_statistics64`, `statvfs`)
- **3-Core 6-TOPS RKNN NPU Parallel INT8 MatMul Compute Engine** (`/dev/rknpu`, `FIREFLY_NPU_IOC_BENCH`)
- **Dual-Path Network & Live `NSURLSession` TLS 1.3 HTTPS Reachability** (`utun0` `10.241.0.2 -> 10.241.0.1`, `SCDynamicStore` DNS, `mDNSResponder`, `https://www.apple.com` HTTP 200 + `RTL8821CU` Dual-Band Wi-Fi & BLE 4.2)
- **64B-Aligned `1344x236` `Mali-G610` `CAMetalLayer` Real-Time Multi-Channel Silicon & Network Telemetry Oscilloscope**

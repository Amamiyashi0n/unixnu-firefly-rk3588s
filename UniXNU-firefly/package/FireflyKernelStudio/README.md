# FireflyKernelStudio.app (Probe 260 — 42nd Native `arm64e` `PAC00` macOS Sequoia Aqua Workstation)

- **Stage 1**: Full 42-App `arm64e` (`PAC00`) + CodeSignature ecosystem audit, 30 active ARM CoreLink NIC-400/NoC QoS shapers (`0xfdf35000..0xfdf82200`), ARM DEN0056 SCMI shared-memory mailbox (`sram@10f000`), 6/6 `24 MHz` 64-bit `RKTIMER` channels (`0xfeae0000`), 16/16 `GRF/IOC` syscon banks, `/dev/rknocqos` + `/dev/rksensors`, **100% (`23/23`) `/dev/rk*` Darwin POSIX VFS (`select` + `read` + `EOF` + `write`) & Zero-Copy 16 KiB `SYS_mmap` (`0x31400000` physical arena, `FMMP` + `FMSM` summary page)**, and **25/25** `sysctl debug.firefly_*` kernel telemetry domains.
- **Stage 2**: Pure in-process verification (`zero_clutter=1`) of 4 brand-new macOS Sequoia frameworks (**Cumulative 112**, `OVERLAP=0`):
  - `#109 KernelManagement.framework` (`KernelManagementClient` / `SimpleKernelExtension` & `OSKernelManagementErrorDomain` 23-driver zero-copy `d_mmap` manifest `NSSecureCoding`)
  - `#110 SystemExtensions.framework` (`OSSystemExtensionRequest` / `OSSystemExtensionProperties` & 4 DriverExtension/SystemExtension category constants `NSSecureCoding`)
  - `#111 MetricKit.framework` (`MXMetaData` / `MXUnitAveragePixelLuminance` / `MXUnitSignalBars` hardware unit measurements & `MXErrorDomain` `NSSecureCoding`)
  - `#112 ExceptionHandling.framework` (`NSExceptionHandler` 8-state Mach/BSD exception bitmask round-trip & ARM64e PAC `0x75ca` audit `NSSecureCoding`)
- **Stage 3–6**: Mali-G610 `256x256` 64-step 2D CoreLink NIC-400 QoS Token-Bucket & VM Page-Table Diffusion-Transport PDE compute (`mism=0/65,536`), 4-panel `1344x268` `CAMetalLayer` Aqua Studio GUI, and `1920x1080` HDMI0 PNG verification.

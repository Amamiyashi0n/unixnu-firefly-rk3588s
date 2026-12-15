# FireflyIommuStudio.app (Probe 261 — 43rd Native `arm64e` `PAC00` Aqua Workstation, `116` Cumulative Frameworks)

- **43/43 App Ecosystem Attestation + 19-Node (`28`-Port) IOMMU, 48-Page 2-Level `DTE->PTE` Walk, `HDPTX` HDMI0 2.1 PHY & 6-PLL `CRU` Audit**: Verifies `/dev/rkiommu`, all `24/24` `/dev/rk*` native Darwin `kqueue`/`kevent` (`48/48` `EVFILT_READ`+`EVFILT_WRITE`), `poll()`, `pread`/`pwrite`, bidirectional RW zero-copy `16 KiB` `SYS_mmap` mailbox (`24/24` CRC32 kernel acks), and all `26/26` `debug.firefly_*` `sysctl` domains.
- **4 New Zero-Overlap Pure In-Process Frameworks (`#113..#116` -> Cumulative `116`, `OVERLAP=0`, `zero_clutter=1`)**: `OSLog.framework` (`#113`), `ScreenSaver.framework` (`#114`), `MediaAccessibility.framework` (`#115`), `ExecutionPolicy.framework` (`#116`).
- **`Mali-G610` `256x256` 64-Step 2D Multi-Port IOMMU IOVA Page-Table Walk & TLB Shootdown Wavefront Compute + 4-Panel Aqua Studio (`1380x770`)**.

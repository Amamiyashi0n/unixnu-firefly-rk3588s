# Rk3588NocQos — Lazy Zero-`g_io_map` NoC QoS, SCMI Mailbox, 6x 24 MHz RKTIMER, 16x GRF/IOC & Unified 25/25 `/dev/rk*` Bidirectional RW Zero-Copy 16 KiB `d_mmap` Driver

- **Character Devices**: `/dev/rknocqos` (`0666`, minor `0`, slot `22`) & `/dev/rksensors` (`0666`, minor `1`, slot `21`), registered post-`devfs` in `load_init_program` (`0` B `g_io_map` growth).
- **25th `sysctl` Telemetry Domain**: `sysctl debug.firefly_nocqos`.
- **Enabled RK3588S System Fabric Coverage** (`0` touches to `status = "disabled"` blocks `hdcp0`/`hdcp1`/`hdmirx`/`sdio`/`fec`/`vepu`):
  1. **30 Active ARM CoreLink NIC-400 / NoC Quality-of-Service Shapers** (`0xfdf35000..0xfdf82200`): `9/9` Core/Fabric Always-Active shapers (`PD_USB` `4`, `PD_VOP` `2`, `PD_VENC0` `3`) + `21` active `SYS_PMU`-guarded subsystem shapers (`PD_VENC1` `3`, `PD_GPU` `4`, `PD_VDPU` `9`, `PD_RGA30` `1`, `PD_RGA31` `1`, `PD_AV1` `1`, `PD_RKVDEC0/1` `2`) + non-destructive save-latch-verify-restore on `qos_usb3_0` `PRIORITY @ +0x08`.
  2. **ARM DEN0056 SCMI Shared-Memory Mailbox** (`sram@10f000` over `SMC 0x82000010`, Base & Clock protocol audit across `40` clocks).
  3. **6/6-Channel `24 MHz` 64-Bit Crystal Bus Timers** (`timer@feae0000`, `TIMER0..5`, `timer_online_mask == 0x3f`).
  4. **16/16 Hardware-Verified `GRF` & `IOC` Pad/Bus `syscon` Banks** (`0xfd588000..0xfd5f8000`).
  5. **Unified 100% (`25/25`) `/dev/rk*` Bidirectional RW Zero-Copy 16 KiB `d_mmap` Physical Arena** (`0x31400000..0x3147ffff`, `512 KiB` `< 4 GiB` WC RAM, `version = 262`: `24` per-device `FireflyCdevMmapPage` `FMMP` pages embedding a `256 B` `'FMBX'` `FireflyCdevUserMailbox` with CRC32 kernel ACK on `O_RDWR` `PROT_READ | PROT_WRITE, MAP_SHARED` + `FireflyCdevSummaryPage` `FMSM` at `/dev/rknocqos` page 1 `offset = 0x4000`, `kSummarySlot = 25`, enforcing `EACCES` on `O_RDONLY` write, `MAP_PRIVATE`, `PROT_EXEC`, and summary-page write).

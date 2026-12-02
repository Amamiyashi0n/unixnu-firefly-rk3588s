# Rk3588VopDirect (RK3588S VOP2 VP2/Esmart2 + Esmart3 Zero-Copy Direct Scanout & Hardware Cursor)

Zero-copy direct scanout and hardware cursor backend for macOS Sequoia 15.8.3 (`24H241`) on the **Firefly ROC-RK3588S-PC V12** HDMI0 display pipeline (`VP2`, `0xfdd90000`) using the dual-bank `rockchip,iommu-v2` (`vop_mmu` @ `0xfdd97e00` / `0xfdd97f00`).

## Architecture

- **40-bit PA `rockchip,iommu-v2` Page Tables:**
  - Supports physical memory above 4 GiB (`FIREFLY_OWNED_MEMORY_SIZE=0xFE000000`, `pa=0x100004000`) by encoding bits `[39:32]` in Rockchip IOMMU v2 PTE/DTE fields while keeping page-table memory in `< 4 GiB` write-combined RAM or 40-bit addressable DTEs.
  - `[0, 0xf0000000)`: 1:1 identity map so the UEFI boot framebuffer (`0xe6ed0000`/`0xe6ee0000`) stays intact when paging turns on.
  - `0xf0000000..0xffffffff`: `15 x 16 MiB` desktop IOVA slots (`0xf0000000..0xfeffffff`) + `16 x 1 MiB` cursor IOVA slots (`0xff000000..0xffffffff`) mapping scattered `IOSurface` physical pages into contiguous 32-bit IOVAs for VOP2.
- **Primary Plane (`Esmart2` @ `+0x1c00`):** Updates `YRGB_MST` (`0x1c14`), `VIR` (`0x1c1c`), and commits atomically via `REG_CFG_DONE` (`0x0000 = 0x00048004` for VP2), with `STALL -> ZAP_CACHE -> DISABLE_STALL` IOTLB shootdown on slot remap.
- **Hardware Cursor Overlay Plane (`Esmart3` @ `+0x1e00`, Probes 169–175):**
  - Bound to `VP2` topmost layer `7` (`OVL_LAYER_SEL`) and premultiplied alpha mixer `6` (`VP2_MIX_SRC_COLOR_CTRL` / `DST_COLOR_CTRL`) over `Esmart2` without touching desktop pixels.
  - **AXI1 Read-ID Separation (Probe 173):** Configures distinct AXI1 `ARID` tags in `SMART_CTRL1` (`Esmart2` `0x1c04 = 0x0000b0a0`, `Esmart3` `0x1e04 = 0x0000d0c0`), matches `SMART_AXI_CTRL` (`0x1e08 = 0x2`), and syncs `VP2` `SMART_DLY_NUM` (`0x06f8 = 0x17171717`), completely eliminating `VP_INT_POST_BUF_EMPTY` line-FIFO underflows (`vp2int = 0x0`).
  - Clamps cursor geometry neatly against screen edges with even `DstW` (`>= 4x4`) and clears `REGION1..3` + `SCL_CTRL`.
- Enabled by default (`vop-direct=0` falls back to CPU GOP copy).

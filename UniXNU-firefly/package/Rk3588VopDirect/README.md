# Rk3588VopDirect (RK3588S VOP2 VP2/Esmart2 Zero-Copy Direct Scanout)

Zero-copy direct scanout backend for macOS Sequoia 15.8.3 on the **Firefly ROC-RK3588S-PC V12** HDMI0 display pipeline (`VP2` / `Esmart2`, `0xfdd90000`) using the dual-bank `rockchip,iommu-v2` (`vop_mmu` @ `0xfdd97e00` / `0xfdd97f00`).

## Architecture

- Builds a 2-level 4 KiB `rockchip,iommu-v2` page table (< 4 GiB contiguous write-combined memory):
  - `[0, 0xf0000000)`: 1:1 identity map so the UEFI boot framebuffer (`0xe6ed0000`/`0xe6ee0000`) stays intact when paging turns on.
  - `0xf0000000..0xffffffff`: 16 x 16 MiB IOVA slots mapping scattered `IOSurface` physical pages (including > 4 GiB RAM) into contiguous 32-bit IOVAs for VOP2.
- Updates `Esmart2` `YRGB_MST` (`0x1c14`), `VIR` (`0x1c1c`), and commits via `REG_CFG_DONE` (`0x0000 = 0x00048004` for VP2), with `STALL -> ZAP_CACHE -> DISABLE_STALL` IOTLB shootdown on slot remap.
- Enabled by default (`vop-direct=0` falls back to CPU GOP copy).

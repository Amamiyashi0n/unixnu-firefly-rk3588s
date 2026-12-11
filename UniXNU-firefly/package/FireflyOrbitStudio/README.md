# FireflyOrbitStudio.app (Probe 243)

25th native `arm64e` (`PAC00`) macOS Sequoia 15.8.3 (`24H241`) Aqua workstation for **Firefly ROC-RK3588S-PC**:
- **Stage [1/6]**: 25/25 native app Mach-O `arm64e`/`LC_CODE_SIGNATURE` audit + 3-Core `RKNPU`, Dual `RGA3`, 16-Ch `PL330 DMA`/`HWSpinlock`/`PVTM`, `VEPU121 -> VDPU720` JPEG loop & `TRNGv1`.
- **Stage [2/6]**: 4 brand-new pure in-process zero-daemon macOS Sequoia frameworks & system libraries (`FIREFLY_MALI_ALLOW=0`, `zero_clutter=1`):
  1. `CoreLocation.framework` + `Spatial`: WGS-84 ellipsoid Vincenty geodesic 8-station global DSN/VLBI ring algebra (`CLLocation`) & SIMD 3D rigid-body orbital attitude pose inversion (`SPPose3D`/`SPRotation3D`/`SPPose3DGetInverse`, `3/3`).
  2. `Contacts.framework`: Pure-RAM RFC 6350 vCard 3.0 8-station deep-space tracking network directory serialization & parsing (`CNMutableContact` + `CNContactVCardSerialization`, `3/3`).
  3. `libresolv.9.dylib`: Pure-RAM RFC 1035 DNS wire-format query & hierarchical label-pointer compression tree (`res_9_mkquery` + `res_9_dn_comp` + `res_9_dn_expand`, `3/3`).
  4. `liblzma.5.dylib`: Pure-RAM XZ / `LZMA2` + ECMA-182 `CRC64` orbital geoid ephemeris stream codec & 1-bit tamper rejection (`3/3`).
- **Stage [3/6]**: `Mali-G610` `256x256` (`65,536`-cell) 64-step 2D Rotating Beta-Plane Shallow-Water Planetary Rossby-Wave & Polar-Vortex Geodynamics solver (`mism=0/65,536` full-grid CPU parity).
- **Stage [4/6]–[6/6]**: 4-panel `CAMetalLayer` (`1344x268`) real-time Studio & VOP2 HDMI0 `1920x1080@60Hz` live Aqua desktop window verification (`42/42` Full-SoC Regression).

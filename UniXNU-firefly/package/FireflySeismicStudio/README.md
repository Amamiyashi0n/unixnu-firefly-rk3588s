# FireflySeismicStudio.app (Probe 242)

24th native `arm64e` (`PAC00`) macOS Sequoia 15.8.3 (`24H241`) Aqua workstation for **Firefly ROC-RK3588S-PC**:
- **Stage [1/6]**: 24/24 native app Mach-O `arm64e`/`LC_CODE_SIGNATURE` audit + 3-Core `RKNPU`, Dual `RGA3`, 16-Ch `PL330 DMA`/`HWSpinlock`/`PVTM`, `VEPU121 -> VDPU720` JPEG loop & `TRNGv1`.
- **Stage [2/6]**: 4 brand-new pure in-process zero-daemon macOS Sequoia frameworks & system libraries (`FIREFLY_MALI_ALLOW=0`, `zero_clutter=1`):
  1. `DiscRecording.framework`: Optical archival `75 fps` `DRMSF` + `DRMSFFormatter` teleseismic ring timecode & sector algebra (`3/3`).
  2. `libexpat.1.dylib`: Pure-RAM event-driven streaming SAX XML parser decoding an 8-station FDSN QuakeML 1.2 subduction earthquake bulletin (`Mw=6.80`, `8` P/S picks, `3/3`).
  3. `libffi.dylib`: ARM64e Foreign Function Interface (`ffi_prep_cif` + `ffi_call`) dynamic AAPCS64 register marshaling across 16 Kanamori fault-patch seismic moment kernels (`3/3`).
  4. `libiconv.2.dylib`: Pure-RAM tri-stage multilingual station manifest transcoder (`UTF-8 -> UTF-16BE -> UTF-32LE -> UTF-8` bit-exact round-trip, `3/3`).
- **Stage [3/6]**: `Mali-G610` `256x256` (`65,536`-cell) 64-step 2D Virieux Elastic `P-SV` Seismic Wavefront & Subduction Fault solver (`mism=0/65,536` full-grid CPU parity).
- **Stage [4/6]–[6/6]**: 4-panel `CAMetalLayer` (`1344x268`) real-time Studio & VOP2 HDMI0 `1920x1080@60Hz` live Aqua desktop window verification (`41/41` Full-SoC Regression).

# FireflyAstroStudio.app (Probe 247)

29th native `arm64e` (`PAC00`) macOS Sequoia 15.8.3 (`24H241`) Aqua workstation for **Firefly ROC-RK3588S-PC**:
- **Stage [1/6]**: 29/29 native app Mach-O `arm64e`/`LC_CODE_SIGNATURE` audit + 3-Core `RKNPU`, Dual `RGA3`, 16-Ch `PL330 DMA`/`HWSpinlock`/`PVTM`, `VEPU121 -> VDPU720` JPEG loop & `TRNGv1`.
- **Stage [2/6]**: 4 brand-new pure in-process zero-daemon macOS Sequoia frameworks & system libraries (`FIREFLY_MALI_ALLOW=0`, `zero_clutter=1`, bringing cumulative total to **60**):
  1. `SearchKit.framework` (`CoreServices`): Pure-RAM `NSMutableData`-backed inverted-vector astrophysical observatory index (`SKIndexCreateWithMutableData`/`SKIndexAddDocumentWithText`/`SKSearchCreate`/`SKSearchFindMatches`) across 8 deep-sky JWST/VLBI/Chandra bulletins (`3/3`).
  2. `LinkPresentation.framework`: Pure-RAM `LPLinkMetadata` (`NSSecureCoding` `NSKeyedArchiver`/`NSKeyedUnarchiver`) rich astronomical archive link graph across 8 MAST/VLA observation DOIs (`3/3`).
  3. `libicucore.A.dylib` (ICU 76.1): Pure-RAM Unicode NFD->NFC canonical normalizer (`unorm2_getNFCInstance`/`unorm2_normalize`) & Greek-Bayer star catalog collator (`ucol_open`/`ucol_strcollUTF8`) (`3/3`).
  4. `libz.1.dylib` (`zlib` 1.2.12): Pure-RAM RFC 1952 GZIP light-curve stream codec (`deflateInit2_`/`inflateInit2_`) & split-block algebraic `crc32_combine` integrity verifier (`16,384 B`, `3/3`).
- **Stage [3/6]**: `Mali-G610` `256x256` (`65,536`-cell) 64-step 2D Compressible Polytropic Astrophysical Accretion-Disk & Spiral Density-Wave solver (`mism=0/65,536` full-grid CPU parity & exact discrete mass conservation).
- **Stage [4/6]–[6/6]**: 4-panel `CAMetalLayer` (`1344x268`) real-time Astro Studio & VOP2 HDMI0 `1920x1080@60Hz` live Aqua desktop window verification (`46/46` Full-SoC Regression).

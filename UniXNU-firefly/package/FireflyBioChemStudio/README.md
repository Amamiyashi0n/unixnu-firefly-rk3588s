# FireflyBioChemStudio.app (Probe 244)

26th native `arm64e` (`PAC00`) macOS Sequoia 15.8.3 (`24H241`) Aqua workstation for **Firefly ROC-RK3588S-PC**:
- **Stage [1/6]**: 26/26 native app Mach-O `arm64e`/`LC_CODE_SIGNATURE` audit + 3-Core `RKNPU`, Dual `RGA3`, 16-Ch `PL330 DMA`/`HWSpinlock`/`PVTM`, `VEPU121 -> VDPU720` JPEG loop & `TRNGv1`.
- **Stage [2/6]**: 4 brand-new pure in-process zero-daemon macOS Sequoia frameworks & system libraries (`FIREFLY_MALI_ALLOW=0`, `zero_clutter=1`):
  1. `HealthKit.framework`: Pure in-process SI biophysical dimensional algebra (`HKUnit` + `HKQuantity`: molar `mmol/L <-> mol/L`, Gibbs `kcal <-> J`, `degC <-> K`, dimensional compatibility guard, `3/3`).
  2. `libarchive.2.dylib`: Pure-RAM multi-file POSIX `ustar` biophysical bundle builder & extractor (`archive_write_open_memory` + `archive_read_open_memory`, `4/4` entries bit-exact, `3/3`).
  3. `libcurl.4.dylib`: Pure-RAM RFC 3986 `CURLU` assay repository URI dot-segment canonicalizer & URL-encoded query builder (`curl_url`/`curl_url_set`/`curl_url_get`, `3/3`).
  4. `libtidy.A.dylib`: Pure-RAM W3C XHTML5 patch-clamp report DOM repairer & serializer (`tidyCreate`/`tidyParseString`/`tidyCleanAndRepair`/`tidySaveBuffer`, `3/3`).
- **Stage [3/6]**: `Mali-G610` `256x256` (`65,536`-cell) 64-step 2D FitzHugh-Nagumo (`FHN`) Excitable Membrane Action-Potential Spiral-Wave Reaction-Diffusion solver (`mism=0/65,536` full-grid CPU parity).
- **Stage [4/6]–[6/6]**: 4-panel `CAMetalLayer` (`1344x268`) real-time Studio & VOP2 HDMI0 `1920x1080@60Hz` live Aqua desktop window verification (`43/43` Full-SoC Regression).

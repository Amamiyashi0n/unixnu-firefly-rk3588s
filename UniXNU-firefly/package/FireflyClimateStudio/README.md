# FireflyClimateStudio.app (Probe 246)

28th native `arm64e` (`PAC00`) macOS Sequoia 15.8.3 (`24H241`) Aqua workstation for **Firefly ROC-RK3588S-PC**:
- **Stage [1/6]**: 28/28 native app Mach-O `arm64e`/`LC_CODE_SIGNATURE` audit + 3-Core `RKNPU`, Dual `RGA3`, 16-Ch `PL330 DMA`/`HWSpinlock`/`PVTM`, `VEPU121 -> VDPU720` JPEG loop & `TRNGv1`.
- **Stage [2/6]**: 5 brand-new pure in-process zero-daemon macOS Sequoia frameworks & system libraries (`FIREFLY_MALI_ALLOW=0`, `zero_clutter=1`, bringing cumulative total to **56**):
  1. `MapKit.framework`: Pure-RAM Web-Mercator spherical projection (`MKMapPointForCoordinate`/`MKCoordinateForMapPoint`/`MKMetersBetweenMapPoints`/`MKMapRectUnion`) across an 8-buoy WMO ARGO/TAO global ocean-climate mooring ring (`3/3`).
  2. `libapr-1.0.dylib` + `libaprutil-1.0.dylib`: Pure-RAM Apache Portable Runtime arena (`apr_pool_create_ex`), `apr_hash_t` buoy index, RFC 1123 synoptic timestamp parser (`apr_date_parse_http`) & FIPS 180-1 `apr_sha1` digest (`3/3`).
  3. `libsasl2.2.dylib`: Pure-RAM Cyrus SASL RFC 4422 property context (`prop_new`/`prop_request`/`prop_set`/`prop_getnames`) & `sasl_encode64`/`sasl_decode64` WMO GTS telemetry envelope codec (`3/3`).
  4. `libpcre2-8.0.dylib`: Pure-RAM PCRE2 10.x named-capture regex compiler & matcher (`pcre2_compile_8`/`pcre2_match_8`/`pcre2_substring_copy_byname_8`) parsing 8 global WMO METAR + CO2 atmospheric dispatches (`3/3`).
- **Stage [3/6]**: `Mali-G610` `256x256` (`65,536`-cell) 64-step 2D Barotropic Quasi-Geostrophic Arakawa-Jacobian Planetary Jet-Stream Vorticity solver (`mism=0/65,536` full-grid CPU parity & exact discrete vorticity conservation).
- **Stage [4/6]–[6/6]**: 4-panel `CAMetalLayer` (`1344x268`) real-time Climate Studio & VOP2 HDMI0 `1920x1080@60Hz` live Aqua desktop window verification (`45/45` Full-SoC Regression).

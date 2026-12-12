# FireflyOceanStudio.app (Probe 248 — 30th Native `arm64e` `PAC00` Aqua Workstation)

Physical Oceanography, NOAA DART Subsea Buoy Mesh, Tsunami Early-Warning & Shallow-Water Soliton Shoaling Studio for **Firefly ROC-RK3588S-PC** running bare-metal **macOS Sequoia 15.8.3 (`24H241`)**.

## Highlights
- **Stage 1**: Audits all **30/30** native `arm64e` (`PAC00`) Aqua applications plus 5 RK3588S hardware co-processors (`RKNPU`, `RGA3`, 16-ch `PL330 DMA` + `HWSpinlock` + `PVTM`, `VEPU121 -> VDPU720`, `TRNGv1`).
- **Stage 2 (`zero_clutter=1`, `FIREFLY_MALI_ALLOW=0`)**: Exercises 4 brand-new pure in-process zero-daemon macOS Sequoia frameworks & libraries (cumulative **64**):
  1. `MultipeerConnectivity.framework`: Pure-RAM `MCPeerID` (`<NSCopying, NSSecureCoding>`) 8-node DART subsea buoy mesh identity graph (`3/3`).
  2. `UserNotifications.framework`: Pure-RAM `UNMutableNotificationContent` (`UNNotificationInterruptionLevelCritical`) `NSSecureCoding` tsunami bulletin round-trip (`3/3`).
  3. `libcups.2.dylib`: Pure-RAM RFC 8011 binary `IPP` v2.0 hydrographic chart wire-stream codec (`ippWriteIO` / `ippReadIO`) & IEEE-ISTO PWG 5101.1 `pwgMediaForPWG` media geometry (`3/3`).
  4. `libcmark-gfm.dylib`: Pure-RAM GitHub-Flavored Markdown (`table` + `tasklist`) AST parser, iterator, HTML & CommonMark XML renderer (`3/3`).
- **Stage 3–6**: `Mali-G610` `256x256` 64-step 2D rotating shallow-water tsunami soliton & seamount shoaling compute solver (`mism=0/65,536` vs CPU FP32 reference) + 4-panel `CAMetalLayer` Aqua workstation & `1920x1080@60Hz` HDMI0 scanout verification.

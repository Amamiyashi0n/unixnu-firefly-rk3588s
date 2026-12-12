# FireflyAeroStudio.app (Probe 249 — 31st Native `arm64e` (`PAC00`) Aqua Workstation)

Native `arm64e` (`PAC00`) macOS Sequoia 15.8.3 (`24H241`) Avionics & Transonic Aerodynamics Aqua workstation for **Firefly ROC-RK3588S-PC V12** (`48/48` Full-SoC Hardware Regression).

## Pure In-Process Zero-Daemon Frameworks & Libraries (`zero_clutter=1`, Cumulative 68)
1. **`Intents.framework`** (`INSpeakableString` `<INSpeakable, NSSecureCoding>` + `INPersonHandle` `<NSSecureCoding>`): Pure-RAM 8-channel ATC voice-phraseology & flight-deck crew satcom transponder handle archive/decode round-trip (`3/3`).
2. **`SoundAnalysis.framework`** (`SNTimeDurationConstraint` + `AVFoundation` `NSValue(NSValueAVFoundationExtensions)` `CMTime`/`CMTimeRange`): Pure-RAM 8-window sonic-boom acoustic duration enumeration (verifying automatic ascending `CMTime` sort) & continuous range constraint (`3/3`).
3. **`libbsm.0.dylib`** (OpenBSM): Pure-RAM flight-data black-box binary audit record serializer (`au_open` / `au_write` / `au_to_arg32` / `au_to_text` / `au_to_return32` / `au_close_buffer`) and bounded `au_fetch_tok` token-stream verifier (`3/3`).
4. **`libapple_nghttp2.dylib`** (RFC 7541 HTTP/2 `HPACK` 1.64): Pure-RAM ARINC-834 flight-telemetry HTTP/2 header validation (`nghttp2_check_header_name` / `nghttp2_check_header_value_rfc9113`), dynamic-table deflate (`nghttp2_hd_deflate_hd`), and bounded inflate (`nghttp2_hd_inflate_hd2`) round-trip (`3/3`).

## Mali-G610 Compute & Live HDMI0 Aqua Studio
- **Stage 1**: 31/31 Native `arm64e` (`PAC00`) Mach-O & CodeSignature audit + 5 SoC hardware co-processors (`RKNPU`, `RGA3`, 16-ch `PL330 DMA` + `HWSpinlock` + `PVTM`, `VEPU121 -> VDPU720`, `TRNGv1`).
- **Stage 3**: `Mali-G610` `256x256` 64-step **2D Compressible Isentropic Transonic Airfoil Pressure-Wave & Vortex-Shedding Solver** (`0 / 65,536` IEEE-754 FP32 CPU parity mismatches).
- **Stage 4–6**: 4-panel `CAMetalLayer` Avionics HUD Aqua Studio & `1920x1080@60Hz` VOP2 HDMI0 scanout verification.

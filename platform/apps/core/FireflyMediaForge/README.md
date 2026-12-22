# FireflyMediaForge (`/Applications/FireflyMediaForge.app`)

Native `arm64e` (`PAC00`) macOS Sequoia 15.8.3 (`24H241`) Aqua 4K Ultra-HD (`3840x2160 @ L5.1`) Hardware Video Transcode, Zero-Copy `'420v'` ACES Color-Grading, Dual-Core `RGA3`, `PL330` 16-Channel DMA & 5-Island `PVTM` Broadcast Studio for **Firefly ROC-RK3588S-PC**.

## Key Silicon Pipelines (Non-Root `UID 501`)
1. **Dual-Core `VEPU580` & `VDPU381` 4K UHD (`3840x2160 @ L5.1`) Hardware Codec + `VPU981` AV1 / `VideoToolbox` Audit**: Encodes & decodes 4K H.264 High@L5.1 and HEVC Main@L5.1 in hardware (`2-Core SMP`), verifies `VPU981` AV1 silicon & `libFireflyVideoToolbox.dylib` in-process codec registration, and stages a zero-copy 16K-aligned biplanar `3840x2160` `'420v'` `IOSurface`.
2. **Dual-Core `RGA3` 2D Cluster & Dual `ARM PL330` 16-Ch DMA + `64-Slot HWSpinlock` + `5-Island 25-Ring PVTM`**: Runs bit-exact 2-core `RGA3` 32-bpp raster blits, 16-channel `PL330` `MEMCPY`/`DMASTZ`, atomic hardware spinlock contention/handoff, and live 25-ring silicon oscillator profiling across `bigcore0`, `bigcore1`, `litcore`, `npu`, and `gpu`.
3. **Zero-Copy 4K `'420v'` (`MTLPixelFormat=500`) -> `Mali-G610` 4-Panel Broadcast ACES Grading & IRE Waveform Studio**: Samples the `3840x2160` biplanar `'420v'` `IOSurface` directly via `VkSamplerYcbcrConversion` on `Mali-G610` (`PanVK` 1.4.354 / `CAMetalLayer`) inside an Aqua `NSWindow` on `1920x1080@60Hz` HDMI0.

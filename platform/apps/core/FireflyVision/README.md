# FireflyVision (`/Applications/FireflyVision.app`)

Native `arm64e` (`PAC00`) macOS Sequoia 15.8.3 (`24H241`) Aqua Heterogeneous Silicon Imaging & AI Computer-Vision Studio for **Firefly ROC-RK3588S-PC**.

## 6-Engine RK3588S Heterogeneous Silicon Pipeline (Non-Root `UID 501`)
1. **4-Core `VEPU121` (`/dev/rkvpu`)**: Parallel 4-core hardware JFIF JPEG encoder cluster (`core_mask=0xf`, `396 MHz`).
2. **`VDPU720` (`/dev/rkjpegd`)**: Hardware JFIF JPEG -> `NV12` (`256x256`, `98,304 B`) decoder with AXI & cycle telemetry.
3. **`IEPv2` (`/dev/rkiep`)**: Hardware `EEDI` edge-directed spatial & `I5O2` 5-field motion-adaptive video enhancer (`594 MHz`).
4. **`RGA2` + `24 MHz RKTIMER` (`/dev/rkrga2`)**: Master-Mode `NV12 -> BGRA8888` color-space converter timed to `41.67 ns` crystal precision.
5. **3-Core `6-TOPS RKNPU` (`/dev/rknpu`)**: Parallel 3-core `INT8` matrix-multiply feature inference (`core_mask=0x7`, `mismatches=0`) & spatial saliency map.
6. **`Mali-G610 MC4` (`CAMetalLayer` / PanVK)**: Real-time 4-panel Metal computer-vision shader (Live Silicon Feed, `3x3` Sobel Edge Detector, NPU Saliency Heatmap, 32-Bin Luma Histogram) rendered inside an Aqua `NSWindow` on `1920x1080@60Hz` HDMI0.

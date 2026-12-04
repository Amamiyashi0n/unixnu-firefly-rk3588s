# Rk3588Audio (RK3588S I2S0/ES8388 + HDMI0 Audio & Dual-Device CoreAudio HAL)

Native macOS Sequoia 15.8.3 (`24H241`) kernel audio engine and `arm64e` CoreAudio `AudioServerPlugIn` (`FireflyAudio.driver`) for **Firefly ROC-RK3588S-PC V12**.

## Components
- **`Rk3588Audio.cpp` + `Evb10AudioAbi.h`**:
  - Auto-probes `ES8388` / `ES8323` (`0x11` / `0x10`) on `I2C3` (`0xfeab0000`, `GPIO1_PC0/PC1` func 9) with fallback across `I2C7` / `I2C4` / `I2C6`.
  - Drives `I2S0_8CH` (`0xfe470000`) as a crystal-locked `48,000 Hz` 16-bit stereo master (`12.288 MHz` MCLK from `GPLL`), controlling `GPIO1_PA4` Headphone Amplifier enable and `GPIO1_PA6` Headphone Jack detect.
  - Supports optional `HDMI0` digital LPCM audio mirror over `I2S5_8CH` (`0xfddf0000`) + `DW-HDMI-QP` (`0xfde80000`) when HDMI packet mode is active (`firefly-hdmi-audio=1`).
  - Publishes `Evb10Audio` IOKit service with 16 KiB page-aligned shared control/playback/capture rings and `Core Audio Drive` / `com.apple.audio.` sandbox grants.
- **`FireflyAudioPlugIn.c` + `Info.plist`**:
  - Native `arm64e-apple-macos15.0` (`PAC00`) CoreAudio `AudioServerPlugIn` installed to `/Library/Audio/Plug-Ins/HAL/FireflyAudio.driver`, exposing two independent devices so output playback never triggers microphone TCC checks:
    - `Firefly RK3588S Audio` (`kOutDevice=2`, UID `FireflyRK3588SAudio_UID`, `48 kHz` 2-ch stereo output + volume control, Default Output).
    - `Firefly RK3588S Microphone` (`kInDevice=6`, UID `FireflyRK3588SMic_UID`, `48 kHz` 1-ch mono capture, Default Input).
- **`firefly_audio_bench.c`**:
  - Multi-cycle CoreAudio HAL + `AudioDeviceIOProc` + IOKit `I2S0` FIFO verification suite (`/usr/local/bin/firefly-audio-bench`).

# FireflyAudioStudio (`/Applications/FireflyAudioStudio.app`)

Native `arm64e` (`PAC00`) macOS Sequoia 15.8.3 (`24H241`) Aqua Real-Time CoreAudio `ES8388` `I2S0` Polyphonic FM/SVF DSP Synthesizer, 1024-Point Radix-2 FFT Acoustic Analyzer & `Mali-G610` `CAMetalLayer` Studio for **Firefly ROC-RK3588S-PC**.

## Key Capabilities (Non-Root `UID 501`)
1. **Dual-Device CoreAudio HAL (`FireflyAudio.driver`) & `Evb10Audio` Crystal `I2S0` Telemetry**: Discovers `Firefly RK3588S Audio` (`48,000 Hz` 2-ch stereo output) + `Firefly RK3588S Microphone` (`48,000 Hz` 1-ch input) and maps the `24 MHz` crystal-locked `I2S0_8CH` + `ES8388` (`I2C3 @ 0x11`) hardware FIFO control/diagnostic page.
2. **8-Voice Polyphonic FM + State-Variable Filter (SVF) DSP Engine & 1024-Point Radix-2 FFT**: Synthesizes `48,000 Hz` stereo `Float32` harmonic audio with 2-operator FM + ADSR + resonant low-pass SVF, validates RIFF/WAVE 16-bit PCM bounce export, and computes 32 logarithmic `1/3`-octave RTA bands (`31.5 Hz .. 16 kHz`) + stereo phase correlation.
3. **Concurrent `I2S0` Hardware Audio Streaming & `Mali-G610` 3-Panel Acoustic Shader**: Streams zero-underrun `48 kHz` audio through `ES8388` `I2S0` while rendering a real-time 3-panel `CAMetalLayer` visualizer (32-Band RTA Spectrum, Stereo L/R Oscilloscope, X-Y Vectorscope & VU Meters) on `1920x1080@60Hz` HDMI0.

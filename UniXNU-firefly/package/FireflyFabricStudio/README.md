# FireflyFabricStudio.app (Probe 259 — 41st Native `arm64e` `PAC00` macOS Sequoia Aqua Workstation)

- **Stage 1**: Full 41-App `arm64e` (`PAC00`) + CodeSignature ecosystem audit, 24/24 PL330 DMA channels across `dmac0 + dmac1 + dmac2`, HDMI0 `I2S5_8CH` 48 kHz 24-bit digital audio TX, Dual ARM GIC-600 `ITS0/ITS1`, ARMv8.2 `PMUv3`, 10/10 `/dev/rk*` POSIX VFS (`poll` + `write` + `read` + `EOF`), and 24/24 `sysctl debug.firefly_*` telemetry domains.
- **Stage 2**: Pure in-process verification (`zero_clutter=1`) of 4 brand-new macOS Sequoia frameworks (**Cumulative 108**, `OVERLAP=0`):
  - `#105 MetalKit.framework` (`MTKMeshBufferAllocator` / `MTKMeshBuffer` on live Mali-G610 `MTLDevice`)
  - `#106 BackgroundAssets.framework` (`BAURLDownload` / `BADownload` `copyAsNonEssential` & `NSSecureCoding`)
  - `#107 Social.framework` (`SLRequest` RFC 2388 `multipart/form-data` binary telemetry packet serialization)
  - `#108 AuthenticationServices.framework` (`ASPasskeyCredentialIdentity` TRNG-seeded FIDO2 passkey `NSSecureCoding`)
- **Stage 3–6**: Mali-G610 `256x256` 64-step 2D NoC/AXI4 Interconnect Crossbar Wavefront & Congestion PDE compute (`mism=0/65,536`), 4-panel `1344x268` `CAMetalLayer` Aqua Studio GUI, and `1920x1080` HDMI0 PNG verification.

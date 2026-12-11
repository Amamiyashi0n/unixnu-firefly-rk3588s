# FireflyPhotonicsStudio.app (Probe 239)

Native `arm64e` (`PAC00`) macOS Sequoia 15.8.3 (`24H241`) Aqua Photonic-Crystal Waveguide, Luneburg Dielectric Metamaterial Lens & Differentiable Optical Dispersion Workstation for Firefly ROC-RK3588S-PC:

- **Stage [1/6]**: 21/21 Native `arm64e` (`PAC00`) Mach-O + `LC_CODE_SIGNATURE` Ecosystem Audit & 5-Engine RK3588S Hardware Co-Processor Fabric (3-Core `RKNPU` INT8 MatMul, Dual-Core `RGA3`, 16-Ch `PL330 DMA` + `HWSpinlock` + 5-Domain `PVTM`, `VEPU121 -> VDPU720` Hardware JPEG Codec, `TRNGv1` 64 B Entropy).
- **Stage [2/6]**: 4 Brand-New Pure In-Process Zero-Daemon Apple Frameworks & Dynamic Libraries (`FIREFLY_MALI_ALLOW=0`, `zero_clutter=1`):
  1. `MLCompute.framework` (`MLCDevice.cpuDevice` + `MLCTrainingGraph` + `MLCFullyConnectedLayer` + `MLCActivationLayer` + `MLCLossLayer` + `MLCAdamOptimizer`): 24-epoch differentiable backpropagation training of an `[16,8,1,1] -> FC(16,ReLU) -> FC(4)` optical metamaterial dispersion neural surrogate.
  2. `AppleEXR` (`/usr/lib/libAppleEXR.dylib`): Pure-RAM OpenEXR (`ZIP` lossless `RGBA` FP16 HDR linear-radiance Poynting field, `64x64` = `32,768 B`) streaming compression & bit-exact HDR decompression (`maxDiff=0.0`, peaks > `6.0`).
  3. `AppleTextureEncoder` (`/usr/lib/libate.dylib`): ARM64 NEON `ASTC_4x4_LDR` hardware GPU block texture compression (`64x64` `RGBA8` `16,384 B -> 4,096 B` `4:1`) & decompression with PSNR audit.
  4. `CryptoTokenKit.framework` (`TKBERTLVRecord` + `TKSimpleTLVRecord` + `TKCompactTLVRecord`): ISO/IEC 7816-4 ASN.1 DER/BER-TLV nested optical bench `TRNGv1` hardware attestation serializer, parser & malformed-TLV tamper rejection (`3/3`).
- **Stage [3/6]**: `Mali-G610` `MTLComputeCommandEncoder` `256x256` (65,536-Cell) 64-Step Staggered Yee-Grid 2D Transverse-Magnetic (`TMz`) Maxwell FDTD Photonic-Crystal Waveguide & Graded-Index Luneburg Dielectric Lens Solver (`photonStepH` + `photonStepE`, explicit per-half-step compute encoder memory barriers, full-grid CPU parity `mism=0/65,536`).
- **Stage [4/6]–[6/6]**: `1344x268` 4-Panel `CAMetalLayer` Photonics Studio on VOP2 HDMI0 `1920x1080@60Hz` Aqua Desktop (`38/38` Full-SoC Hardware Regression).

# Rk3588IommuCru (`/dev/rkiommu` & `sysctl debug.firefly_iommu`)

Lazy zero-`g_io_map` macOS Sequoia 15.8.3 (`24H241`) kernel driver for **Firefly ROC-RK3588S-PC V12**:
- **100% (`19/19` Nodes / `28/28` MMU Ports) Enabled RK3588S Hardware IOMMU Matrix**: Audits `18x` `rockchip,iommu-v2` + `1x` `rockchip,iommu-av1` (`0xfdab9000..0xfdd97f00`) with triple `SYS_PMU` + `CRU_CLKGATE_CON` gating.
- **Live 2-Level `DTE -> PTE` 48-Page IOVA Walk & Hardware TLB Shootdown**: Programs dual-port `iommu@fdce0800` (`0xfdce0800` & `0xfdce0900` + `rkcif@fdce0000` + `rkvdec-ccu@fdc30000`) over `< 4 GiB` `256 KiB` WC carveout `0x31480000..0x314bffff` (`ZAP_CACHE` + `MMU_ZAP_ONE_LINE`).
- **Live Samsung `HDPTX` HDMI0 2.1 Combo PHY Lock Audit**: Reads `hdptxphy0_grf@fd5e0000` (`GRF_HDPTX_CON0`, `(GRF_HDPTX_STATUS & 0xe) == 0xe (PLL_LOCK_DONE | PHY_CLK_RDY | PHY_RDY)`) and `hdmiphy@fed60000` (`CMN_REG0008`).
- **6-PLL Hardware `CRU` / `PHPTOPCRU` Frequency Synthesizer + 6-Domain SCMI Cross-Check**: Decodes `V0PLL`, `AUPLL`, `CPLL`, `GPLL`, `NPLL`, `PPLL` from live `PLL_CON0..CON6` & `MODE_CON00` registers off the `24 MHz` crystal alongside SCMI `CPUL`/`DSU`/`CPUB01`/`CPUB23`/`GPU`/`NPU`.
- **24th `/dev/rk*` Bidirectional RW Zero-Copy `16 KiB` `d_mmap` & Native `kqueue`/`kevent`/`poll` Node**: Slot `23` (`0x3145c000`).

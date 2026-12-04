// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// Regulators for Firefly ROC-RK3588S-PC V12 CPU clusters and GPU (vendor-roc-rk3588s-pc.dts):
//   vdd_cpu_lit_s0   RK806 DCDC_REG2 on SPI2    550..950 mV, ramp 12.5 mV/us   Cortex-A55 cluster + DSU
//   vdd_cpu_big0_s0  RK8602 0x42 on I2C0        550..1050 mV, ramp 2.3 mV/us   Cortex-A76 cluster 0 (cpu 0..1)
//   vdd_cpu_big1_s0  RK8603 0x43 on I2C0        550..1050 mV, ramp 2.3 mV/us   Cortex-A76 cluster 1 (cpu 2..3)
//   vdd_gpu_s0       RK806 DCDC_REG1 on SPI2    550..950 mV, ramp 12.5 mV/us   Mali-G610 MC4 (locked when rk3588-gpu=0)
#include "Rk3588Dvfs.h"

extern "C" {
const Rk3588DvfsRail rk3588_dvfs_rails[] = {
    {kRk3588ScmiClkCpuL, kRk3588DvfsRk806, 2, 0, 550000, 950000, 12500},
    {kRk3588ScmiClkCpuB01, kRk3588DvfsRk860x, 0, 0x42, 550000, 1050000, 2300},
    {kRk3588ScmiClkCpuB23, kRk3588DvfsRk860x, 0, 0x43, 550000, 1050000, 2300},
    {kRk3588ScmiClkGpu, kRk3588DvfsRk806, 1, 0, 550000, 950000, 12500},
};
const unsigned rk3588_dvfs_rail_count = sizeof rk3588_dvfs_rails / sizeof rk3588_dvfs_rails[0];

unsigned rk3588_dvfs_activity(void) { return 0; }
}

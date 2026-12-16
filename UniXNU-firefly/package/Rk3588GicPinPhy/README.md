# Rk3588GicPinPhy — RK3588S ARM GIC-600, 5-Bank 160-Pin GPIO/IOC & Multi-PHY Kernel Driver

- **Device Node**: `/dev/rkgicphy` (`0666`, shared `v263` `d_mmap` slot `25`) & 28th `sysctl debug.firefly_gicphy`.
- **Zero `g_io_map` Growth & `-mgeneral-regs-only`**: Uses lazy `IOMemoryDescriptor::withPhysicalAddress` on `kernel_task`, zero `__cstring` (`FF_KCONST`), non-recursive `formatGicPhyLocked()` serialization, and strictly read-only/idempotent PMU+CRU gating (`尽量不要我进行手动重启操作`).
- **Subsystems Covered**:
  1. `gic: interrupt-controller@fe600000` (`arm,gic-v3`, `iidr=0x0201743b`, `intids=512`): Distributor `GICD` + `5/5` online `GICR` redistributors (`cpumask=0x1f`, combining `armcpu_boot_mpidr` boot core + 4 `armcpu_smp_step == 7` secondaries, `15` active NS SGI/PPI lines per core = `75` total) + `GICD_IROUTERn` affinity routing matrix.
  2. `gpio0..4` (`0xfd8a0000`, `0xfec20000..0xfec50000`, `ver_id=0x0101157c`) + `ioc: syscon@fd5f0000` (`8/8` IOC sub-banks across all `160` pins) + `5/5` `rockchip,clk-out` `mclkout_i2s0..3` (`sys_grf=0x7c6`, `pmu1_grf=0x610`).
  3. `3/3` enabled `rockchip,rk3588-usb2phy` (`u2phy0`, `u2phy2`, `u2phy3`, `mask=0x7`) & `2/2` enabled `rockchip,rk3588-naneng-combphy` (`combphy0_ps`, `combphy2_psu`, `mask=0x3`).

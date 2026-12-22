# Rk3588PinNocDdr64 (Probe 274 — 37th /dev/rk* Kernel Driver)

- Device node: `/dev/rkpinnoc64` (`0666`, multiplexed on `/dev/rkpvtmcap` major `0x3c` minor `1` -> `0x3c000001`, `0` extra `cdevsw` majors).
- Dual-Arena Slot: `36` @ Arena 1 `0x31510000` (`37/37` `0x1fffffffffULL`).
- Sysctl: 39th telemetry domain `debug.firefly_pinnoc64`.
- Hardware scope: 5/5 160-pin Rockchip GPIOv2 controllers (`GPIO0..4`), 8/8 multi-voltage Pinmux/Drive-Strength/Schmitt-IE IOC sub-banks, and 6/6 4-ch 64-bit LPDDR4x geometry / PMU1-SYS-GRF / live USB+VOP NoC QoS fabric.

# Rk3588MipiDispVi64 — Probe 270 33rd `/dev/rk*` Kernel Driver (64-Bit Dual-Arena `0x1ffffffffULL` Matrix)

- **Device & Sysctl**: `/dev/rkmipivi64` (`0666`, slot `32` @ `0x31500000` Arena 1), 35th `sysctl debug.firefly_mipivi64`.
- **Silicon Coverage**: 4-endpoint Display Crossbar (`dsi0@fde20000`, `dp0@fde50000`, `vop@fdd90000`, `hdmi0@fde80000` + 4 Display PHYs), 11-block Vision/Camera Pipeline (`rkcif@fdce0000`, `rkisp0/1@fdcb0000..fdcc0000`, `6x mipi0..5-csi2-hw`, `2x csi2-dphy0..1-hw`), 27-port active SoC `IOMMUv2`/`AV1-MMU` matrix, and 64-bit Dual-Arena `33/33` `/dev/rk*` VFS/Mach-VM `d_mmap` verification (`0 B` `g_io_map` & `0 B` kernel segment growth).

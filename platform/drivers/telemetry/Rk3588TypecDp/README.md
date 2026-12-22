# Rk3588TypecDp — Type-C PD FUSB302B, USBDPPHY0, DW-DP0 & MIPI-DSI2/DCPHY Driver

- **Device Node & Telemetry**: `/dev/rktypecdp` (`0666`, registered post-`devfs` in `kern_exec.c`), `sysctl debug.firefly_typecdp`.
- **Covered DTS Nodes**: `fusb302@22` (via `firefly_sensors_i2c2_read`), `usbdp_phy0@fed80000`, `usbdpphy0_grf@fd5c8000`, `dp@fde50000`, `dsi@fde20000`, `mipi-dcphy@feda0000`, `mipi-dcphy@fedb0000`.
- **Zero-`g_io_map` Non-Intrusive Bring-Up**: Strictly preserves Type-C0 OTG ADB (`usbdrd_dwc3_0`) and HDMI0 scanout while auditing FUSB302B silicon ID/CC status, `USBDPPHY0_GRF`, `PD_VO0` `DW-DP0` core version/AUX state, `DW-MIPI-DSI2` register latch, and dual `MIPI-DCPHY0/1` (`FIREFLY_TYPECDP_IOC_INFO`, `FIREFLY_TYPECDP_IOC_AUDIT`).

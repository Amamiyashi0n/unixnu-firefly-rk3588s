# Rk3588UsbHost (RK3588S USB 3.0 xHCI + Companion-Safe EHCI0 Host & BOT Storage)

Native macOS Sequoia 15.8.3 (`24H241`) USB 3.0 SuperSpeed xHCI (`0xfcd00000` + Naneng `ComboPhy2` `0xfee20000`) and Companion-Safe USB 2.0 High-Speed `EHCI0` (`0xfc800000`) host driver for **Firefly ROC-RK3588S-PC V12**.

- Ungates `USB3OTG2`/`PIPEPHY2` CRU clocks, preserves UEFI `UsbHcdDxe`/`XhciDxe` Host-mode handoff (`preCap0 = 0x01100020`, `GSnpsId = 0x5533300a`) without stalling `CORESOFTRESET` in PIPE3 P3 (`dis_u3_susphy` + `dis_rxdet_inp3_quirk`, plus full `ComboPhy2` reset-pulse recovery on cold boot), and configures `xHCI 1.10` Operational Rings inside the dedicated `< 4 GiB` DMA carveout (`0x30400000..0x3047ffff`, `AC64=0`-safe, `CSZ=64B`, `ports=2`, `slots=64`).
- Verifies live silicon DMA at startup via 2x `TRB_CMD_NOOP` Command Ring -> Event Ring round-trip (`noop_dma_ok = 2/2`), enables `EHCI0` (`480 Mbps`) with automatic Low/Full-Speed `PORT_OWNER` handoff to `OHCI0` (keeping `EHCI1` companion routing untouched for `OHCI1` `1a40:0101` Hub + HID), hotplug-enumerates USB 3.0/2.0 devices + `BOT` SCSI Mass Storage (`/dev/usb_disk0`), and exports `sysctl debug.firefly_usb`.

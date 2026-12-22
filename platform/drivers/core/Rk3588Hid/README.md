# Rk3588Hid (Native `IOHIDDevice` + `/dev/firefly_hid` + RK3588S OHCI0/1 USB Hub HID)

Native macOS Sequoia 15.8.3 (`24H241`) `IOHIDDevice` subclass for the **Firefly ROC-RK3588S-PC V12**, combining:

1. **3-in-1 HID Report Descriptor**:
   - Report ID 1 (9 bytes): USB Boot Keyboard (`[1, mod, rsv, k0..k5]`)
   - Report ID 2 (5 bytes): Relative Mouse (`[2, buttons, dx, dy, wheel]`)
   - Report ID 3 (6 bytes): Absolute Pointer (`[3, buttons, x_lo, x_hi, y_lo, y_hi]`, 0..32767)
2. **Direct `/dev/firefly_hid` Injection**: BSD character device (major 21) for injecting keyboard/mouse HID reports directly from userspace or `adb shell`.
3. **RK3588S OHCI0/1 + Downstream USB 2.0 Hub Poller**:
   - Drives `0xfc840000` (OHCI0) and `0xfc8c0000` (OHCI1) using the `< 4 GiB` static write-combining DMA pool (`0x30200000` / `0x30210000`) when system RAM resides above 4 GiB (`pa=0x100004000`).
   - Enumerates both root-hub ports and downstream USB 2.0 Hub ports (e.g. physical USB optical mouse `1c4f:0034` and composite HID `1a81:101c`), decodes 8-bit Boot and 12-bit extended mouse reports, and resets `IOHIDSystem` `HIDIdleTime`.
   - Recovers cleanly from OHCI `DataToggleMismatch` (`cc == 3`) where hardware sets `ED.headP.Halted` (`bit 0`) without advancing `HccaDoneHead` (`Probe 174–175`).

## ABI & PAC Alignment (`24H241`)

- `OriginalHidDeviceABI.h` + `hid-addresses.S` + `hid-bindings.S` match the 334-slot `IOHIDDevice` vtable (`sizeof(IOHIDDevice) == 0xd0`) in `com.apple.iokit.IOHIDFamily`.
- `FireflyHid.o` is converted to `FireflyHid.late.o` (`__mod_init_func` -> `__late_init`, `__GLOBAL__sub_I_FireflyHid.cpp` exported) and initialized after `OSKextLoadKextWithIdentifier("com.apple.iokit.IOHIDFamily")`.
- `hid-vtable-divs.json` provides the 334 PAC diversifiers patched onto `__ZTV10FireflyHid` after `emit_prelink.py`.

## Hardware Verification (Probes 149–175)

- Logs: `inventory/sequoia-probe-149-hid-20261201.log`, `inventory/sequoia-probe-175-hw-cursor-tailq-smooth-20261202.log`
- Verified physical USB mouse movement end-to-end through `FireflyHid` -> `AppleUserHIDEventDriver` (DriverKit) -> `WindowServer` -> VOP2 `Esmart3` 60 Hz hardware cursor on the macOS Sequoia login screen with zero packet stalls and zero panics.

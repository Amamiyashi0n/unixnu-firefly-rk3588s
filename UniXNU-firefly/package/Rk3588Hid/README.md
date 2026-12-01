# Rk3588Hid (Native `IOHIDDevice` + `/dev/firefly_hid` + RK3588S OHCI0/1 USB HID)

Native macOS Sequoia 15.8.3 (`24H241`) `IOHIDDevice` subclass for the **Firefly ROC-RK3588S-PC V12**, combining:

1. **3-in-1 HID Report Descriptor**:
   - Report ID 1 (9 bytes): USB Boot Keyboard (`[1, mod, rsv, k0..k5]`)
   - Report ID 2 (5 bytes): Relative Mouse (`[2, buttons, dx, dy, wheel]`)
   - Report ID 3 (6 bytes): Absolute Pointer (`[3, buttons, x_lo, x_hi, y_lo, y_hi]`, 0..32767)
2. **Direct `/dev/firefly_hid` Injection**: BSD character device (major 21) for injecting keyboard/mouse HID reports directly from userspace or `adb shell`.
3. **RK3588S OHCI0/1 USB Host Poller**: Drives `0xfc840000` (OHCI0) and `0xfc8c0000` (OHCI1) by clearing EHCI `CONFIGFLAG` to route LS/FS ports to OHCI, enumerating physical USB Boot Keyboard/Mouse devices and forwarding Interrupt IN reports into `IOHIDFamily`.

## ABI & PAC Alignment (`24H241`)

- `OriginalHidDeviceABI.h` + `hid-addresses.S` + `hid-bindings.S` match the 334-slot `IOHIDDevice` vtable (`sizeof(IOHIDDevice) == 0xd0`) in `com.apple.iokit.IOHIDFamily`.
- `FireflyHid.o` is converted to `FireflyHid.late.o` (`__mod_init_func` -> `__late_init`, `__GLOBAL__sub_I_FireflyHid.cpp` exported) and initialized after `OSKextLoadKextWithIdentifier("com.apple.iokit.IOHIDFamily")`.
- `hid-vtable-divs.json` provides the 334 PAC diversifiers patched onto `__ZTV10FireflyHid` after `emit_prelink.py`.

## Hardware Verification (2026-12-01, Probe 149)

- Log: `inventory/sequoia-probe-149-hid-20261201.log`
- Verified `FireflyHid` (`size=0xd0`) and `IOHIDInterface` registered, matched, and active in `ioreg`, OHCI0/1 (`rev=0x10`) initialized, and `/dev/firefly_hid` relative mouse, absolute pointer, and keyboard key press/release reports dispatched cleanly with zero panics.

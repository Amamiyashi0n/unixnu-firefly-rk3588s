# Rk3588Display (Sequoia `IOMobileFramebufferLegacy` + Dual-Plane Swap Engine)

Native macOS Sequoia 15.8.3 (`24H241`) `IOMobileFramebufferLegacy` subclass (`NativeLegacyDisplay`, `sizeof == 0x1d38`, 472-slot ARM64e PAC vtable) driving the Firefly ROC-RK3588S-PC HDMI0 1920x1080@60Hz desktop and hardware cursor planes.

## Key Components

- **`NativeLegacyDisplay.cpp`:**
  - Exposes `max_layers = 2` (`layer0` 1920x1080 BGRA desktop on VOP2 `Esmart2` + `layer1` up to 128x128 premultiplied BGRA hardware cursor on VOP2 `Esmart3`).
  - Synchronizes against in-flight **Mali-G610 CSF GPU fences** before scanout flip so `WindowServer` frames never tear.
  - Uses file-scope `gFireflyValidated[256]` swap tracking (preserving `sizeof(NativeLegacyDisplay) == 0x1d38` and the C2 constructor zeroing window) alongside `mali-pool=512` (`256 x 2 MiB` physical granules).
  - Handles cumulative `IOMobileFramebufferLegacy` `enabled_layers` rewrites (`ffCursorExplicitHide = !ffSurfs[1] && (ffUpd & 0x2) && !(ffDis & 0x2)`) and enforces monotonic cursor `swapID` ordering (`gFireflyLastCursorSwapId`).
- **`OriginalLegacyFramebufferABI.h` (Probe 175 `TAILQ` Out-of-Order Retirement Fix):**
  - In `24H241` `com.apple.iokit.IOMobileGraphicsFamily`, `swap_end` (`0xfffffe000c0c26d8`) appends normal `layer0` swaps to `this + 5752` (`TAILQ_INSERT_TAIL`) on `this + 5744`, **but prepends cursor `layer1` swaps to `this + 5744` (`TAILQ_INSERT_HEAD`)** when `(1u << swap->opt2) & 0x3205` is set.
  - `activateOnlyPendingSwap()` unlinks `request` (`TAILQ_ENTRY` at `+3072/+3080`) from **any** position in `self + 5744` with full forward/backward pointer verification before re-inserting it as the active head for `retireSwapLocked()`, preventing queue blockage when a `layer0` `latchRequest` is already in flight.
- **`FireflyDisplayProbe.cpp`, `display-addresses.S`, `display-bindings.S`, `nld-vtable-divs.json`:**
  - Late-init kext registration after `IOMobileGraphicsFamily` load, symbol bindings, and 472 ARM64e PAC vtable diversifiers patched into prelinked `__DATA_CONST`.

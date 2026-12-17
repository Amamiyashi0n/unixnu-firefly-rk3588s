# FireflyVopUsbStudio.app — Probe 267 49th Native `arm64e` (`PAC00`) Desktop Studio

- **Bundle ID**: `org.unixnu.firefly.vopusbstudio` (`/Applications/FireflyVopUsbStudio.app`, CLI launcher `/usr/local/bin/firefly-vopusb-studio`)
- **Kernel & Hardware Coverage**:
  - Audits all **49/49** native `arm64e` Mach-O signed applications, **19/19** specialized `ioctl` hardware engines including `/dev/rkvopusb` (`Rk3588VopUsbDisp`: VOP2 `1920x1080@60Hz` `Esmart2`/`Esmart3` + dual `vop_mmu=0x3`, DW-HDMI 2.1 QP TX + Samsung HDPTX PHY `30/30` non-secure GRF/IOC banks, dual Samsung MIPI D/C-PHY `2/2`, and complete `6/6` active SoC USB controllers `mask=0x3f`), **30/30** `/dev/rk*` POSIX VFS + `16 KiB` zero-copy RW `SYS_mmap` + `kqueue`/`poll`/`fcntl`/`iovec`/`*at()`/GCD/Mach-VM `dup2`, and **32/32** `sysctl debug.firefly_*` domains.
- **4 Brand-New Pure In-Process Apple Frameworks (`#137..#140` -> Cumulative `140`, `OVERLAP=0`)**:
  - `#137 CoreMotion.framework` (`CMHeadphoneMotionManager`, `CMHeadphoneActivityManager`, `CMAttitude`, `CMDeviceMotion`, `CMErrorDomain`)
  - `#138 ScriptingBridge.framework` (`SBApplication`, `SBObject`, `SBElementArray`)
  - `#139 iTunesLibrary.framework` (`ITLibrary`, `ITLibMediaEntity`, `ITLibMediaItem`, `ITLibPlaylist`, `ITLibAlbum`, `ITLibArtist`, `ITLibraryDidChangeNotification`)
  - `#140 PushKit.framework` (`PKPushRegistry`, `PKPushCredentials`, `PKPushPayload`, `PKPushTypeFileProvider`)
- **Mali-G610 MC4 GPU Compute & Live Aqua Viewport**:
  - 256x256 64-step 2D VOP2 HDMI 2.1 TMDS & 6-Bus USB3 Telegrapher Eye-Diagram PDE (`CPU_parity_mism=0/65536`) + 4-panel `IOSurface` `CAMetalLayer` live Aqua window capture (`1920x1080@60Hz`).

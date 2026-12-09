# Rk3588Net — Zero-Kernel-Touch XNU `utun` IPv4/TCP/UDP/DNS & TLS 1.3 Stack

Provides system-wide native macOS Sequoia 15.8.3 (`24H241`) IPv4 networking, `SystemConfiguration` (`SCDynamicStore` / `mDNSResponder`) global DNS registration, and high-speed USB-C DWC3 (`adb forward tcp:17358`) framing without touching the frozen `24H241-soft-pauth-apfs-v216.macho` prelinked kernel:

- `firefly-netd.c` (`/usr/local/bin/firefly-netd`, launched under `PID 1` `/sbin/launchd` via `org.unixnu.firefly.netd.plist`): allocates an XNU `com.apple.net.utun_control` interface (`10.241.0.2 -> 10.241.0.1`, `MTU 1500`), configures the system IPv4 default route and `State:/Network/Global/{IPv4,DNS}`, and multiplexes Layer-3 IPv4 packets over `127.0.0.1:17358`.
- `firefly-net-bench.mm` (`/usr/local/bin/firefly-net-bench`, native `arm64e` `PAC00`): 6-stage non-root `UID 501` verification covering `utun` & `scutil --dns`, gateway & external ICMP `ping`, `mDNSResponder` `getaddrinfo()`, `4 MiB` verified BSD TCP throughput, stock `/usr/bin/curl` HTTPS/TLS 1.3, and `Foundation` `NSURLSession` + `trustd` X.509 HTTPS.

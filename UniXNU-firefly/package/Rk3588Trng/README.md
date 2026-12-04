# Rk3588Trng (RK3588S Hardware TRNGv1 & Always-On PM Guard)

Native macOS Sequoia 15.8.3 (`24H241`) hardware True Random Number Generator (`rockchip,trngv1` @ `0xfe378000`) and `IOPMrootDomain` Always-On desktop sleep guard for **Firefly ROC-RK3588S-PC V12**.

- Harvests physical 256-bit ring-oscillator blocks (`VERSION = 0x46bc`), running startup 20,000-bit FIPS 140-2 (`Monobit`, `Poker`, `Long-Run`) and continuous repetition health checks (`health_err = 0`).
- Feeds 512-bit hardware entropy batches into XNU's `cckprng` Fortuna pool via `write_random()`, exposes `/dev/hwrandom` (`215.5 KB/s`, `256/256` byte coverage, `7.95827 bits/byte` Shannon entropy), and publishes `sysctl debug.firefly_trng`.
- Asserts `kRootDomainSleepNotSupported` and `Firefly RK3588S Always-On` (`id=500`, `0x43=CPU,DSPLY`) on `IOPMrootDomain` so `powerd` never freezes userland daemons after 10 minutes of unattended desktop idle.

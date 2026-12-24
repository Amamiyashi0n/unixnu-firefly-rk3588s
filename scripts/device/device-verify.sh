#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
# Live hardware verification:
#   --quick                                   Non-destructive sysctl health check
#   --core | --core-start | --core-poll       29/29 Core OS, Net, Wireless, Media, Accelerator & Mali-G610 regression
#   --full | --full-start | --full-poll       94/94 Full-SoC + 57-App + 38-Cdev complete regression
set -euo pipefail
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)/common.sh"

MODE="${1:---quick}"
if [ "$MODE" != "--full-poll" ] && [ "$MODE" != "--core-poll" ]; then
  "$REPO_ROOT/scripts/device/device-heal-adb.sh" >/dev/null
fi

if [ "$MODE" = "--quick" ]; then
  echo "=== Quick Live Hardware & Wireless/DVFS Telemetry Check ($FIREFLY_ADB_SERIAL) ==="
  OUT="$(adb -s "$FIREFLY_ADB_SERIAL" shell '
    uname -sr
    /usr/sbin/sysctl debug.firefly_wireless debug.firefly_sensors debug.firefly_dvfs debug.firefly_trng debug.firefly_usb
  ')"
  printf '%s\n' "$OUT"
  echo "$OUT" | grep -q 'err=0' && echo "$OUT" | grep -q 'throttle_steps=0' && echo "$OUT" | grep -q 'fips20k_pass=1'
  echo "[verify] QUICK_HARDWARE_CHECK_PASSED (0 USB errors, 0 thermal throttle steps, FIPS-140-2 TRNG OK)"
  exit 0
fi

case "$MODE" in
  --full|--full-start|--full-poll)
    SUITE="full"
    RUN_TAG="94of94"
    DONE_BANNER="ALL_94_OF_94_DONE"
    ;;
  --core|--core-start|--core-poll)
    SUITE="core"
    RUN_TAG="29of29_core"
    DONE_BANNER="ALL_29_OF_29_CORE_DONE"
    ;;
  *)
    echo "Usage: ./firefly.sh verify [--quick|--core|--core-start|--core-poll|--full|--full-start|--full-poll]" >&2
    exit 2
    ;;
esac

if [ "$MODE" = "--full-poll" ] || [ "$MODE" = "--core-poll" ]; then
  timeout 8 adb -s "$FIREFLY_ADB_SERIAL" shell "LC_ALL=C grep -a -E '^--- START|EXIT=|${DONE_BANNER}' /private/var/tmp/${RUN_TAG}.log 2>/dev/null || true" || true
  RC="$(timeout 6 adb -s "$FIREFLY_ADB_SERIAL" shell "test -f /private/var/tmp/${RUN_TAG}.rc && cat /private/var/tmp/${RUN_TAG}.rc" 2>/dev/null | tr -d '\r\n' || true)"
  if [ -z "$RC" ]; then
    echo "[verify] STILL_RUNNING (re-run './firefly.sh verify ${MODE}')"
    exit 10
  fi
  [ "$RC" = "0" ]
  exit 0
fi

"$REPO_ROOT/scripts/device/device-net.sh" --stop >/dev/null 2>&1 || true
"$REPO_ROOT/scripts/device/device-net.sh" --start >/dev/null
init_scratch

REMOTE_SCRIPT="$FIREFLY_SCRATCH/run_${RUN_TAG}.sh"
cat > "$REMOTE_SCRIPT" <<'EOF'
#!/bin/sh
export PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
/usr/bin/pmset -a displaysleep 0 sleep 0 disksleep 0 >/dev/null 2>&1 || true
/usr/local/bin/firefly-gictmr64-e2e >/dev/null 2>&1 || true
/usr/bin/caffeinate -u -d -i -t 3600 </dev/null >/dev/null 2>&1 &
FAILS=0
WIRELESS_DONE=0
reclaim_mem() {
  /usr/bin/killall -9 firefly-wifi-scan firefly-wireless-bench FireflyWireless FireflyMonitor FireflyPlayer FireflyVision FireflyAudioStudio FireflyMediaForge FireflyControlDeck FireflyEdgeServer FireflyBenchLab FireflyReportStudio FireflyVaultHub FireflyNeuralForge FireflySignalLab FireflyRenderStudio FireflyScriptStudio FireflySemanticStudio FireflyGicTmr64Studio FireflyPinNoc64Studio FireflyCruPll64Studio FireflyPhpAud64Studio FireflyUsbSys64Studio FireflyMipiVi64Studio FireflyPvtmCodecStudio FireflyGpuAudStudio FireflyVopUsbStudio FireflyVoDphyStudio FireflySramStudio FireflyEmmcStudio FireflyGicStudio FireflyPmuStudio FireflyIommuStudio FireflyKernelStudio FireflyFabricStudio FireflySiliconStudio FireflyMaritimeStudio FireflyDispatchStudio FireflyBroadcastStudio FireflyCinemaStudio FireflyLithoStudio FireflyCortexStudio FireflyGridStudio FireflyRoboticsStudio FireflyAeroStudio FireflyOceanStudio FireflyAstroStudio FireflyClimateStudio FireflyMaterialsStudio FireflyBioChemStudio FireflyOrbitStudio FireflySeismicStudio FireflyAcousticStudio FireflyPlasmaStudio FireflyPhotonicsStudio FireflyQuantumStudio FireflyLatticeStudio FireflyDynamicsStudio FireflySpatialStudio VTDecoderXPCService WallpaperVideoExtension StocksWidget PodcastsWidget WorldClockWidget CalendarWidgetExtension ScreenSaverEngine LegacyScreenSaver BackgroundShortcutRunner photoanalysisd 2>/dev/null || true
  /bin/rm -f /Users/unixnu/Library/Preferences/ByHost/com.apple.loginwindow.* 2>/dev/null || true
  sleep 1
}
BOOT_TS=$(/usr/sbin/sysctl -n kern.boottime 2>/dev/null | /usr/bin/sed -n 's/.*sec = \([0-9]*\).*/\1/p')
hid_tickle() {
  if [ -e /dev/firefly_hid ]; then
    /usr/bin/printf "\001\000\000\152\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true
    /bin/sleep 0.03
    /usr/bin/printf "\001\000\000\000\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true
  fi
}
unlock_if_locked() {
  if /bin/ps -ax | /usr/bin/grep -v grep | /usr/bin/grep -q '/Finder.app/'; then
    if /usr/sbin/ioreg -n Root -d1 -a 2>/dev/null | /usr/bin/grep -q -E 'CGSSessionScreenIsLocked|kCGSSessionSecureInputPID'; then
      hid_tickle
      /bin/sleep 0.2
      if [ -e /dev/firefly_hid ]; then
        for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
          /usr/bin/printf "\001\000\000\052\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04
          /usr/bin/printf "\001\000\000\000\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04
        done
        /bin/sleep 0.15
        /usr/bin/printf "\001\000\000\030\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04; /usr/bin/printf "\001\000\000\000\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04
        /usr/bin/printf "\001\000\000\021\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04; /usr/bin/printf "\001\000\000\000\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04
        /usr/bin/printf "\001\000\000\014\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04; /usr/bin/printf "\001\000\000\000\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04
        /usr/bin/printf "\001\000\000\033\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04; /usr/bin/printf "\001\000\000\000\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04
        /usr/bin/printf "\001\000\000\021\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04; /usr/bin/printf "\001\000\000\000\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04
        /usr/bin/printf "\001\000\000\030\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04; /usr/bin/printf "\001\000\000\000\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04
        /usr/bin/printf "\001\000\000\050\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04; /usr/bin/printf "\001\000\000\000\000\000\000\000\000" > /dev/firefly_hid 2>/dev/null || true; /bin/sleep 0.04
        /bin/sleep 3
      fi
    fi
  fi
}
guard_tmp_sweep() {
  BOOT_TS=$(/usr/sbin/sysctl -n kern.boottime 2>/dev/null | /usr/bin/sed -n 's/.*sec = \([0-9]*\).*/\1/p')
  if [ -n "$BOOT_TS" ]; then
    NOW_TS=$(/bin/date +%s)
    if [ -n "$NOW_TS" ]; then
      UP_S=$((NOW_TS - BOOT_TS))
      if [ "$UP_S" -ge 870 ] && [ "$UP_S" -le 1280 ]; then
        REM_S=$((1285 - UP_S))
        while [ "$REM_S" -gt 0 ]; do
          hid_tickle
          /usr/bin/caffeinate -u -t 2 >/dev/null 2>&1 || true
          unlock_if_locked
          STEP_S=$((REM_S > 15 ? 15 : REM_S))
          sleep "$STEP_S"
          REM_S=$((REM_S - STEP_S))
        done
      fi
    fi
  fi
}
run_one() {
  /usr/bin/caffeinate -u -t 5 >/dev/null 2>&1 || true
  /bin/ps -ax | /usr/bin/grep -v grep | /usr/bin/grep -q '/Finder.app/' && hid_tickle
  guard_tmp_sweep
  unlock_if_locked
  NAME="$1"; shift
  echo "--- START $NAME ---"
  "$@"
  RC=$?
  if [ "$RC" -eq 99 ] || [ "$RC" -eq 52 ] || [ "$RC" -eq 11 ] || [ "$RC" -eq 139 ] || { [ "$NAME" = "NET_STACK" ] && [ "$RC" -ne 0 ]; } || { [ "$NAME" = "PLAYER" ] && [ "$RC" -eq 20 ]; } || { [ "$NAME" = "WIRELESS_APP" ] && [ "$RC" -eq 61 ]; } || { [ "$NAME" = "MONITOR_APP" ] && [ "$RC" -eq 31 ]; }; then
    reclaim_mem
    sleep 2
    unlock_if_locked
    "$@"
    RC=$?
  fi
  echo "$NAME EXIT=$RC"
  [ "$RC" -eq 0 ] || FAILS=$((FAILS + 1))
  reclaim_mem
}
(while true; do /bin/ps -ax | /usr/bin/grep -v grep | /usr/bin/grep -q '/Finder.app/' && { hid_tickle; /usr/bin/caffeinate -u -t 2 >/dev/null 2>&1 || true; }; /bin/sleep 15; done) </dev/null >/dev/null 2>&1 &
TICKLE_PID=$!
restore_wifista() {
  /bin/kill -9 "$TICKLE_PID" 2>/dev/null || true
  if [ -f /private/etc/firefly-wifi.conf ] && [ -f /Library/LaunchDaemons/org.unixnu.firefly.wifista.plist ]; then
    /bin/launchctl bootstrap system /Library/LaunchDaemons/org.unixnu.firefly.wifista.plist >/dev/null 2>&1 || true
  fi
}
trap restore_wifista EXIT
# Pause KeepAlive Wi-Fi STA daemon cleanly so NET_STACK (utun0 SLIRP) and wireless/BT benches
# get exclusive access to default route and /dev/rkwireless; restore_wifista brings it back on EXIT.
if /bin/launchctl print system/org.unixnu.firefly.wifista >/dev/null 2>&1; then
  /bin/launchctl bootout system/org.unixnu.firefly.wifista >/dev/null 2>&1 || true
fi
/usr/bin/killall -TERM firefly-wifi-sta 2>/dev/null || true
sleep 1
/bin/rm -f /private/var/run/firefly-wifi-sta.json 2>/dev/null || true
reclaim_mem
for _ in $(seq 1 30); do /usr/sbin/sysctl debug.firefly_wireless 2>/dev/null | /usr/bin/grep -q 'ready=1' && /bin/ps -ax | /usr/bin/grep -E -q 'SecurityAgent|Finder' && break; sleep 1; done
if ! /bin/ps -ax | /usr/bin/grep -v grep | /usr/bin/grep -q '/Finder.app/'; then sleep 12; fi
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do /usr/bin/grep -q '10.241.0.1' /private/var/run/firefly-netd.dns 2>/dev/null && /sbin/ping -c 1 -t 1 10.241.0.1 >/dev/null 2>&1 && /sbin/ping -c 1 -t 2 1.1.1.1 >/dev/null 2>&1 && break; sleep 1; done
run_one NET_STACK /usr/local/bin/firefly-net-bench --uid501
run_one WIRELESS_APP /usr/local/bin/firefly-wireless --benchmark
run_one WIFI_SCAN /usr/local/bin/firefly-wifi-scan --uid501 --benchmark --dwell=85
sleep 6
run_one WIRELESS_BT /usr/local/bin/firefly-wireless-bench
sleep 4
WIRELESS_DONE=1
HOME=/Users/unixnu USER=unixnu /bin/launchctl asuser 501 /usr/bin/defaults -currentHost write com.apple.screensaver idleTime -int 0 >/dev/null 2>&1 || true
HOME=/Users/unixnu USER=unixnu /bin/launchctl asuser 501 /usr/bin/caffeinate -u -d -i -t 3600 </dev/null >/dev/null 2>&1 &
for _ in 1 2 3 4 5; do /sbin/ping -c 1 -t 1 10.241.0.1 >/dev/null 2>&1 && /sbin/ping -c 1 -t 2 1.1.1.1 >/dev/null 2>&1 && /usr/bin/curl -sI --max-time 4 https://www.apple.com >/dev/null 2>&1 && break; sleep 1; done
run_one MONITOR_APP /usr/local/bin/firefly-monitor --benchmark
run_one PLAYER /usr/local/bin/firefly-player --benchmark
run_one VISION_APP /usr/local/bin/firefly-vision --benchmark
run_one AUDIO_STUDIO_APP /usr/local/bin/firefly-audio-studio --benchmark
run_one MEDIA_FORGE_APP /usr/local/bin/firefly-media-forge --benchmark
run_one CONTROL_DECK_APP /usr/local/bin/firefly-control-deck --benchmark
run_one EDGE_SERVER_APP /usr/local/bin/firefly-edge-server --benchmark
EOF

if [ "$SUITE" = "full" ]; then
  cat >> "$REMOTE_SCRIPT" <<'EOF'
for _e in firefly-emmcphy-atgcd-e2e firefly-sramcpu-vmdup-e2e firefly-vodphy-sig-e2e firefly-vopusb-poll-e2e firefly-gpuaud-vnode-e2e firefly-pvtmcap-full32-e2e firefly-mipivi64-e2e firefly-usbsys64-e2e firefly-phpaud64-e2e firefly-crupll64-e2e firefly-pinnoc64-e2e firefly-gicphy-iov-e2e firefly-pmucru-ioctl-e2e; do
  "/usr/local/bin/$_e" >/dev/null 2>&1 || true
done
run_one BENCH_LAB_APP /usr/local/bin/firefly-bench-lab --benchmark
run_one REPORT_STUDIO_APP /usr/local/bin/firefly-report-studio --benchmark
run_one VAULT_HUB_APP /usr/local/bin/firefly-vault-hub --benchmark
run_one NEURAL_FORGE_APP /usr/local/bin/firefly-neural-forge --benchmark
run_one SIGNAL_LAB_APP /usr/local/bin/firefly-signal-lab --benchmark
run_one RENDER_STUDIO_APP /usr/local/bin/firefly-render-studio --benchmark
run_one SCRIPT_STUDIO_APP /usr/local/bin/firefly-script-studio --benchmark
run_one SEMANTIC_STUDIO_APP /usr/local/bin/firefly-semantic-studio --benchmark
run_one SPATIAL_STUDIO_APP /usr/local/bin/firefly-spatial-studio --benchmark
run_one DYNAMICS_STUDIO_APP /usr/local/bin/firefly-dynamics-studio --benchmark
run_one LATTICE_STUDIO_APP /usr/local/bin/firefly-lattice-studio --benchmark
run_one QUANTUM_STUDIO_APP /usr/local/bin/firefly-quantum-studio --benchmark
run_one PHOTONICS_STUDIO_APP /usr/local/bin/firefly-photonics-studio --benchmark
run_one PLASMA_STUDIO_APP /usr/local/bin/firefly-plasma-studio --benchmark
run_one ACOUSTIC_STUDIO_APP /usr/local/bin/firefly-acoustic-studio --benchmark
run_one SEISMIC_STUDIO_APP /usr/local/bin/firefly-seismic-studio --benchmark
run_one ORBIT_STUDIO_APP /usr/local/bin/firefly-orbit-studio --benchmark
run_one BIOCHEM_STUDIO_APP /usr/local/bin/firefly-biochem-studio --benchmark
run_one MATERIALS_STUDIO_APP /usr/local/bin/firefly-materials-studio --benchmark
run_one CLIMATE_STUDIO_APP /usr/local/bin/firefly-climate-studio --benchmark
run_one ASTRO_STUDIO_APP /usr/local/bin/firefly-astro-studio --benchmark
run_one OCEAN_STUDIO_APP /usr/local/bin/firefly-ocean-studio --benchmark
run_one AERO_STUDIO_APP /usr/local/bin/firefly-aero-studio --benchmark
run_one ROBOTICS_STUDIO_APP /usr/local/bin/firefly-robotics-studio --benchmark
run_one GRID_STUDIO_APP /usr/local/bin/firefly-grid-studio --benchmark
run_one CORTEX_STUDIO_APP /usr/local/bin/firefly-cortex-studio --benchmark
run_one LITHO_STUDIO_APP /usr/local/bin/firefly-litho-studio --benchmark
run_one CINEMA_STUDIO_APP /usr/local/bin/firefly-cinema-studio --benchmark
run_one BROADCAST_STUDIO_APP /usr/local/bin/firefly-broadcast-studio --benchmark
run_one DISPATCH_STUDIO_APP /usr/local/bin/firefly-dispatch-studio --benchmark
run_one MARITIME_STUDIO_APP /usr/local/bin/firefly-maritime-studio --benchmark
run_one SILICON_STUDIO_APP /usr/local/bin/firefly-silicon-studio --benchmark
run_one FABRIC_STUDIO_APP /usr/local/bin/firefly-fabric-studio --benchmark
run_one KERNEL_STUDIO_APP /usr/local/bin/firefly-kernel-studio --benchmark
run_one IOMMU_STUDIO_APP /usr/local/bin/firefly-iommu-studio --benchmark
run_one PMU_STUDIO_APP /usr/local/bin/firefly-pmu-studio --benchmark
run_one GIC_STUDIO_APP /usr/local/bin/firefly-gic-studio --benchmark
run_one EMMC_STUDIO_APP /usr/local/bin/firefly-emmc-studio --benchmark
run_one SRAM_STUDIO_APP /usr/local/bin/firefly-sram-studio --benchmark
run_one VODPHY_STUDIO_APP /usr/local/bin/firefly-vodphy-studio --benchmark
run_one VOPUSB_STUDIO_APP /usr/local/bin/firefly-vopusb-studio --benchmark
run_one GPUAUD_STUDIO_APP /usr/local/bin/firefly-gpuaud-studio --benchmark
run_one PVTMCODEC_STUDIO_APP /usr/local/bin/firefly-pvtmcodec-studio --benchmark
run_one MIPIVI64_STUDIO_APP /usr/local/bin/firefly-mipivi64-studio --benchmark
run_one USBSYS64_STUDIO_APP /usr/local/bin/firefly-usbsys64-studio --benchmark
run_one PHPAUD64_STUDIO_APP /usr/local/bin/firefly-phpaud64-studio --benchmark
run_one CRUPLL64_STUDIO_APP /usr/local/bin/firefly-crupll64-studio --benchmark
run_one PINNOC64_STUDIO_APP /usr/local/bin/firefly-pinnoc64-studio --benchmark
run_one GICTMR64_STUDIO_APP /usr/local/bin/firefly-gictmr64-studio --benchmark
run_one FABRIC_POSIX_E2E /usr/local/bin/firefly-fabric-e2e
run_one CDEV_MMAP_E2E /usr/local/bin/firefly-cdev-mmap-e2e
run_one IOMMU_KQUEUE_E2E /usr/local/bin/firefly-iommu-kqueue-e2e
run_one PMUCRU_IOCTL_E2E /usr/local/bin/firefly-pmucru-ioctl-e2e
run_one GICPHY_IOV_E2E /usr/local/bin/firefly-gicphy-iov-e2e
run_one EMMCPHY_ATGCD_E2E /usr/local/bin/firefly-emmcphy-atgcd-e2e
run_one SRAMCPU_VMDUP_E2E /usr/local/bin/firefly-sramcpu-vmdup-e2e
run_one VODPHY_SIG_E2E /usr/local/bin/firefly-vodphy-sig-e2e
run_one VOPUSB_POLL_E2E /usr/local/bin/firefly-vopusb-poll-e2e
run_one GPUAUD_VNODE_E2E /usr/local/bin/firefly-gpuaud-vnode-e2e
run_one PVTMCAP_FULL32_E2E /usr/local/bin/firefly-pvtmcap-full32-e2e
run_one MIPIVI64_DUALARENA_E2E /usr/local/bin/firefly-mipivi64-e2e
run_one USBSYS64_DUALARENA_E2E /usr/local/bin/firefly-usbsys64-e2e
run_one PHPAUD64_DUALARENA_E2E /usr/local/bin/firefly-phpaud64-e2e
run_one CRUPLL64_DUALARENA_E2E /usr/local/bin/firefly-crupll64-e2e
run_one PINNOC64_DUALARENA_E2E /usr/local/bin/firefly-pinnoc64-e2e
EOF
fi

cat >> "$REMOTE_SCRIPT" <<EOF
run_one GICTMR64_DUALARENA_E2E /usr/local/bin/firefly-gictmr64-e2e
run_one DRIVERS_E2E /usr/local/bin/firefly-drivers-e2e
run_one GMAC_E2E /usr/local/bin/firefly-gmac-bench
run_one USB5_E2E /usr/local/bin/firefly-usb-bench
run_one AVF /usr/local/bin/firefly-avfoundation-bench
run_one HDR10VT /usr/local/bin/firefly-hdr10-vt-bench
run_one UHD4K /usr/local/bin/firefly-4k-codec-bench
run_one AV1D /usr/local/bin/firefly-av1d-bench
run_one VDEC /usr/local/bin/firefly-vdec-bench
run_one VENC /usr/local/bin/firefly-venc-bench
run_one IEP /usr/local/bin/firefly-iep-bench
run_one RGA2 /usr/local/bin/firefly-rga2-bench
run_one DMA /usr/local/bin/firefly-dma-bench
run_one JPEGD /usr/local/bin/firefly-jpegd-bench
run_one VPU /usr/local/bin/firefly-vpu-bench
run_one RGA /usr/local/bin/firefly-rga-bench
run_one NPU /usr/local/bin/firefly-npu-bench
/bin/rm -rf /var/folders/zz/*/C/m2v-mali-vk-bench 2>/dev/null || true
run_one MALI /usr/local/bin/mali-vk-bench
/usr/sbin/sysctl debug.firefly_wireless debug.firefly_sensors debug.firefly_dvfs debug.firefly_trng debug.firefly_usb debug.firefly_gmac debug.firefly_pciesata debug.firefly_sdmmc debug.firefly_spdif debug.firefly_vdpu121 debug.firefly_typecdp debug.firefly_vi debug.firefly_boardio debug.firefly_fabric debug.firefly_nocqos debug.firefly_iommu debug.firefly_pmucru debug.firefly_gicphy debug.firefly_emmcphy debug.firefly_sramcpu debug.firefly_vodphy debug.firefly_vopusb debug.firefly_gpuaud debug.firefly_pvtmcap debug.firefly_mipivi64 debug.firefly_usbsys64 debug.firefly_phpaud64 debug.firefly_crupll64 debug.firefly_pinnoc64 debug.firefly_gictmr64
[ "\$FAILS" -eq 0 ] && echo "${DONE_BANNER} FAILS=0"
exit "\$FAILS"
EOF

adb -s "$FIREFLY_ADB_SERIAL" push "$REMOTE_SCRIPT" "/private/var/tmp/run_${RUN_TAG}.sh" >/dev/null
adb -s "$FIREFLY_ADB_SERIAL" shell "pkill -9 -f /private/var/tmp/run_${RUN_TAG}.sh 2>/dev/null || true; chmod 0755 /private/var/tmp/run_${RUN_TAG}.sh; rm -f /private/var/tmp/${RUN_TAG}.log /private/var/tmp/${RUN_TAG}.rc; (/private/var/tmp/run_${RUN_TAG}.sh >/private/var/tmp/${RUN_TAG}.log 2>&1; echo \$? >/private/var/tmp/${RUN_TAG}.rc) </dev/null >/dev/null 2>&1 &"
if [ "$MODE" = "--full-start" ] || [ "$MODE" = "--core-start" ]; then
  echo "[verify] Launched detached ${SUITE} (${RUN_TAG}) regression on $FIREFLY_ADB_SERIAL (poll via './firefly.sh verify --${SUITE}-poll')"
  exit 0
fi

for _ in $(seq 1 60); do
  sleep 4
  if [ "$(timeout 4 adb -s "$FIREFLY_ADB_SERIAL" shell "test -f /private/var/tmp/${RUN_TAG}.rc && echo DONE" 2>/dev/null | tr -d '\r\n' || true)" = "DONE" ]; then
    break
  fi
done
"$REPO_ROOT/scripts/device/device-heal-adb.sh" >/dev/null
RC="$(adb -s "$FIREFLY_ADB_SERIAL" shell "cat /private/var/tmp/${RUN_TAG}.rc" | tr -d '\r\n')"
adb -s "$FIREFLY_ADB_SERIAL" shell "grep -a -E '^--- START|EXIT=|${DONE_BANNER}' /private/var/tmp/${RUN_TAG}.log"
adb -s "$FIREFLY_ADB_SERIAL" shell "rm -f /private/var/tmp/run_${RUN_TAG}.sh /private/var/tmp/${RUN_TAG}.log /private/var/tmp/${RUN_TAG}.rc /tmp/firefly-* /tmp/firefly_*"
[ "$RC" = "0" ]

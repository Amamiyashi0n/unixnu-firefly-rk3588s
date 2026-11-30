# Agent instructions

## Responsibility

Maintain the Firefly ROC-RK3588S-PC UEFI platform for the macOS Sequoia 15.8.3 porting goal.
The workspace contains macOS source-kernel and historical iPadOS 17 captures. Report the image and
kernel revision for each claim. Board policy and hardware data live in `UniXNU-firefly`. The macOS
source-kernel build and test procedure live in `../build/sequoia-xnu/`.

## Rules

- Never modify the edk2-rk3588 checkout; everything lives in `UniXNUFirefly/`.
- Machine paths, hosts, accounts and passwords belong in `.env` only (git-ignored). Never put them into a script, comment or document.
- Do not commit generated files (`build/`, `out/`, logs).
- The watchdog driver cannot be disarmed once armed; do not add a code path that tries.
- The board has no remote power switch and no SPI NOR: a hang ends in the watchdog's reset or a manual power cycle. The stock system boots from the eMMC /boot extlinux partition. The live 2026-11-17 extlinux file selects UEFI by default and keeps Linux as a recovery entry; check the live default before a run that could hang.
- Report commands, revisions and results; keep hardware observations apart from host test results.

# Software pointer authentication for the Firefly Sequoia port

The decoder and QARMA5 core operate on a saved AArch64 integer frame. The current model uses the FEAT_PAuth2 XOR layout, a caller-selected VA width, separate instruction/data TBI settings and five keys. Signing XORs the PAC into the incoming field, which can already contain a tag when XNU enters `thread_continue()` via a context switch. Authentication mismatch returns failure before committing a register or a branch. The caller controls exception policy and owns the keys.

The Linux probe replaces PAC instructions, including HINT forms, in a private copy of the project's assembly fixture. It changes the mapping from writable to executable before running and handles each UDF through a Linux `SIGILL` frame. The fixture tests authenticated null, data pointers, linked and unlinked branches, a signed return, stripping and generic authentication. Negative tests corrupt one tag bit and expect rejection before a data result or branch is committed. The Firefly run uses fresh process keys from Linux and verifies the test executable SHA-256 over UART2.

The separate privileged fixture sets VBAR_EL1 on an emulated Cortex-A55 or Cortex-A76 and restores the integer frame with ERET at EL1. It uses public fixture keys. The QARMA5 reference fixture compares 256 generic results with QEMU's architected PACGA. The cipher retains the gem5 source notice.

From the workspace root:

```sh
make -C tools/pauth check
python3 tools/pauth/run-linux-uart.py build/sequoia-xnu/pauth/linux-probe \
  --log inventory/pauth-linux-run.log
python3 tools/pauth/audit.py build/sequoia-xnu/arm64-fileset/24H241-arm64e-apfs.macho \
  build/sequoia-xnu/pauth/decoder.so
```

The static fileset audit compares opcode recognition with LLVM over sections marked as containing instructions. It can count inline data and leaves instruction reachability, pointer semantics and system-register behavior for runtime tests. The kernel integration still needs the early exception path and actual TCR geometry, protected boot keys and CPU/task context handling, and a way to direct execution through rewritten sites while preserving verification of the original Mac component bytes. The table-based cipher implementation is experimental and its key-dependent memory access needs review before kernel use.

## Firefly firmware test

`make -C tools/pauth firmware-image` builds the standalone ARM64 EFI application and puts it in `build/sequoia-xnu/pauth/efi/firmware.img`. Use `tools/stage-probe-uart.py --firmware-probe` to stage it at `/boot/sequoia-pauth-efi.img`. For an update, pass the exact previous image as the second argument. Use the verified Sequoia launcher with `tools/boot-unixnu.sh --boot --from-linux --board-payload /sequoia-pauth-efi.img` and pass the host firmware image as `--payload`. After the app returns to the menu, use `tools/boot-unixnu.sh --linux --from-uefi` with a fresh serial log.

The application tests software pointer authentication at EL1 using the firmware's live TCR settings. It restores VBAR and DAIF on return. It requests the explicit raw EFI RNG algorithm first and then tests the RK3588 TRNGv1 at `0xfe378000`. It checks the device ID and idle/seeded status before requesting output, and clears the diagnostic keys before returning. If both sources fail, the app runs its exception fixture with public test keys.

The board returned SMCCC 1.2, unsupported for TRNG_VERSION, and EFI_UNSUPPORTED for raw GetRNG. The subsequent direct TRNG test read device ID `0x46bc`, generated five nonzero distinct keys and used them in the EL1 test. Seven operations completed through the exception handler, and the corrupted pointer was rejected before authentication committed a result. The tested firmware application SHA-256 was `5ad749aafa161684c4a9d9f134bea76b34a008062c09c556d53d525d748f1531`. The installed test launcher CRC32 was `d701a586` and the diagnostic payload CRC32 was `56d206d5`. See `inventory/pauth-efi-trng-20261117.log` and `inventory/pauth-efi-trng-recovery-20261117.log`.

Probe 30 uses the DarwinBoot entropy overlay and an all-zero 256-byte seed reservation in the on-disk ADT. DarwinBoot generated the replacement from RK3588 TRNGv1 before exiting boot services. Sequoia XNU passed its early seed-length check and all 19 corecrypto POSTs. The EFI application test remains a separate fixture for software PAC at EL1.

Probe 31 moved the exception fixture into Sequoia XNU. DarwinBoot gave the kernel five fresh keys in a temporary boot-arguments record. The ARM64 kernel consumed and cleared that record and completed authenticated control flow and deliberate tag rejection before calling `arm_slide_rebase_and_sign_image()`. See `inventory/sequoia-probe-31.log` and the matching instructions in `build/sequoia-xnu/README.md`.

The separate `FIREFLY_SOFT_PAUTH=1` build puts the handoff consumer in `start.s` before the ARM64e C prologue. The ARM64e runtime objects use the Clang frontend without the driver's implicit authentication options. The build verifies that those objects contain no PAC instructions, so they can service translated instructions without recursively trapping. The two XNU EL1 synchronous vectors dispatch translated sites by kernel-relative PC. Each trap uses the live TCR for its address layout, and unrelated exceptions continue through the normal vector.

`rewrite-xnu.py` defaults to translating the unsigned local Sequoia source kernel. The per-PC table includes code in unflagged executable `__text` sections such as `__KLD`. The corrected source build translated 84,610 sites. The optional 24H241 corecrypto probe takes a fully bound prelink report and verifies its manifest input and candidate digest. It additionally translates 3,135 corecrypto sites, verifies the incoming corecrypto integrity HMAC and computes the HMAC over the translated executable text. Sparse output preserves chained fixups, prelink metadata, and the selected member's symbols and function-start data.

The dispatch uses bootstrap keys on one CPU. Protected long-lived keys, SMP handling and verified translation of the original executable 24H241 extensions remain open.

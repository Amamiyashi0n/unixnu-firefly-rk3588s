CROSS_CC ?= aarch64-linux-gnu-gcc
QEMU ?= qemu-system-aarch64
BUILD_DIR ?= ../../build/sequoia-xnu/pauth
WARNINGS = -Wall -Wextra -Werror
NATIVE_FLAGS = $(WARNINGS) -O2 -march=armv8-a -mgeneral-regs-only
EL1_FLAGS = $(NATIVE_FLAGS) -nostdlib -static -ffreestanding -fno-stack-protector \
	-fno-pie -no-pie -Wl,-Ttext=0x40200000
QEMU_FLAGS = -M virt,virtualization=off,secure=off -nographic -monitor none -semihosting

.PHONY: all check

all: $(BUILD_DIR)/linux-probe $(BUILD_DIR)/decoder.so $(BUILD_DIR)/reference.elf $(BUILD_DIR)/el1.elf

$(BUILD_DIR):
	mkdir -p "$@"

$(BUILD_DIR)/linux-probe: linux-probe.c pauth.c qarma5.c fixture.S pauth.h Makefile | $(BUILD_DIR)
	$(CROSS_CC) $(NATIVE_FLAGS) -static -s -o "$@" $(filter-out %.h Makefile,$^)

$(BUILD_DIR)/decoder.so: pauth.c qarma5.c pauth.h Makefile | $(BUILD_DIR)
	$(CC) $(WARNINGS) -O2 -shared -fPIC -o "$@" $(filter-out %.h Makefile,$^)

$(BUILD_DIR)/reference.elf: reference.S qarma5.c pauth.h Makefile | $(BUILD_DIR)
	$(CROSS_CC) $(EL1_FLAGS) -o "$@" $(filter-out %.h Makefile,$^)

$(BUILD_DIR)/el1.elf: el1-probe.S el1-probe.c pauth.c qarma5.c pauth.h Makefile | $(BUILD_DIR)
	$(CROSS_CC) $(EL1_FLAGS) -o "$@" $(filter-out %.h Makefile,$^)

check: all
	timeout 10s $(QEMU) $(QEMU_FLAGS) -cpu max,pauth-qarma5=on \
		-device loader,file=$(BUILD_DIR)/reference.elf,cpu-num=0
	@echo '256 QARMA5 PACGA comparisons passed'
	timeout 10s $(QEMU) $(QEMU_FLAGS) -cpu cortex-a55 \
		-device loader,file=$(BUILD_DIR)/el1.elf,cpu-num=0
	@echo 'Cortex-A55 EL1 exception fixture passed'
	timeout 10s $(QEMU) $(QEMU_FLAGS) -cpu cortex-a76 \
		-device loader,file=$(BUILD_DIR)/el1.elf,cpu-num=0
	@echo 'Cortex-A76 EL1 exception fixture passed'

EFI_CC ?= clang
EFI_LINK ?= lld-link
EFI_HEADERS ?= ../../refs/edk2-rk3588/edk2/MdePkg/Include
EFI_FLAGS = --target=aarch64-pc-windows-msvc -ffreestanding -fno-stack-protector \
	-fshort-wchar -mgeneral-regs-only $(WARNINGS) -O2 -I "$(EFI_HEADERS)" -I "$(EFI_HEADERS)/AArch64"
EFI_OBJECTS = $(addprefix $(BUILD_DIR)/efi/,firmware-probe.obj firmware-vectors.obj pauth.obj qarma5.obj)

.PHONY: firmware

firmware: $(BUILD_DIR)/efi/PauthProbe.efi

$(BUILD_DIR)/efi:
	mkdir -p "$@"

$(BUILD_DIR)/efi/%.obj: %.c pauth.h Makefile | $(BUILD_DIR)/efi
	$(EFI_CC) $(EFI_FLAGS) -c "$<" -o "$@"

$(BUILD_DIR)/efi/%.obj: %.S Makefile | $(BUILD_DIR)/efi
	$(EFI_CC) $(EFI_FLAGS) -c "$<" -o "$@"

$(BUILD_DIR)/efi/PauthProbe.efi: $(EFI_OBJECTS)
	$(EFI_LINK) /nologo /nodefaultlib /subsystem:efi_application /entry:ProbeMain /machine:arm64 \
		/timestamp:0 "/out:$@" $(EFI_OBJECTS)

.PHONY: firmware-image

firmware-image: $(BUILD_DIR)/efi/firmware.img

$(BUILD_DIR)/efi/firmware.img: $(BUILD_DIR)/efi/PauthProbe.efi firmware.toml Makefile
	@set -eu; tmp=$$(mktemp "$@.XXXXXX"); trap 'rm -f "$$tmp" "$$tmp.efi"' EXIT; \
	mformat -C -F -T 98304 -v PAUTHEFI -i "$$tmp" ::; \
	mmd -i "$$tmp" ::/EFI ::/EFI/UniXNU ::/EFI/UniXNU/Payloads; \
	mcopy -i "$$tmp" firmware.toml ::/EFI/UniXNU/unixnu.toml; \
	mcopy -i "$$tmp" "$<" ::/EFI/UniXNU/Payloads/PauthProbe.efi; \
	mtype -i "$$tmp" ::/EFI/UniXNU/Payloads/PauthProbe.efi > "$$tmp.efi"; \
	cmp "$<" "$$tmp.efi"; rm "$$tmp.efi"; mv "$$tmp" "$@"

MACH_CC ?= clang
MACH_AR ?= llvm-ar
HANDOFF_HEADERS ?= ../../uefi-firefly/UniXNUFirefly/Entropy
MACH_FLAGS = -target arm64-apple-macos15.0 -mcpu=cortex-a55 -ffreestanding \
	-fno-stack-protector -mgeneral-regs-only $(WARNINGS) -O2 -I "$(HANDOFF_HEADERS)"
MACH_OBJECTS = $(addprefix $(BUILD_DIR)/mach/,xnu-early.o xnu-early-vectors.o pauth.o qarma5.o)

.PHONY: xnu-early

xnu-early: $(BUILD_DIR)/PauthEarly.a

$(BUILD_DIR)/mach:
	mkdir -p "$@"

$(BUILD_DIR)/mach/%.o: %.c pauth.h $(HANDOFF_HEADERS)/PauthHandoff.h Makefile | $(BUILD_DIR)/mach
	$(MACH_CC) $(MACH_FLAGS) -c "$<" -o "$@"

$(BUILD_DIR)/mach/%.o: %.S Makefile | $(BUILD_DIR)/mach
	$(MACH_CC) $(MACH_FLAGS) -c "$<" -o "$@"

$(BUILD_DIR)/PauthEarly.a: $(MACH_OBJECTS)
	$(MACH_AR) --format=darwin rcs "$@" $(MACH_OBJECTS)

SOFT_OBJECTS = $(addprefix $(BUILD_DIR)/mach-soft/,xnu-soft.o xnu-soft-vectors.o pauth.o qarma5.o stub-target.o)
SOFT_CC1 = -cc1 -triple arm64e-apple-macosx15.0.0 -target-cpu cortex-a55 \
	-target-feature -fp-armv8 -target-feature -neon -mrelocation-model pic -pic-level 2 \
	-ffreestanding -fno-builtin -DFIREFLY_XNU_SOFT_FAST=1 -emit-obj -O3 $(WARNINGS) -I "$(HANDOFF_HEADERS)" \
	-internal-isystem "$(shell $(MACH_CC) -print-resource-dir)/include"

.PHONY: xnu-soft

xnu-soft: $(BUILD_DIR)/PauthSoft.a

$(BUILD_DIR)/mach-soft:
	mkdir -p "$@"

# Emit the ARM64e object ABI directly, before Clang's driver adds implicit PAC instructions.
$(BUILD_DIR)/mach-soft/%.o: %.c pauth.h $(HANDOFF_HEADERS)/PauthHandoff.h Makefile | $(BUILD_DIR)/mach-soft
	$(MACH_CC) $(SOFT_CC1) "$<" -o "$@"

$(BUILD_DIR)/mach-soft/%.o: %.S Makefile | $(BUILD_DIR)/mach-soft
	$(MACH_CC) -target arm64e-apple-macos15.0 -c "$<" -o "$@"

$(BUILD_DIR)/PauthSoft.a: $(SOFT_OBJECTS)
	llvm-objdump -d --mattr=+pauth --no-show-raw-insn $(SOFT_OBJECTS) > "$(BUILD_DIR)/mach-soft/instructions.txt"
	awk '$$2 ~ /^(pac|aut|retaa|retab|braa|brab|blraa|blrab|xpac)/ {print; bad=1} END {exit bad}' "$(BUILD_DIR)/mach-soft/instructions.txt"
	$(MACH_AR) --format=darwin rcs "$@" $(SOFT_OBJECTS)

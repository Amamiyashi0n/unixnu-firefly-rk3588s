## @file
#
#  Main firmware volume module list for the UniXNU Firefly build.
#
#  Upstream Firefly ACPI, device tree and logo modules, then UniXNU, DarwinBoot,
#  the payload RAM disk, watchdog and memory-map diagnostics. Shared Rockchip
#  drivers come from edk2-rockchip's FDF includes.
#
#  Copyright (c) 2023-2024, Mario Bălănică <mariobalanica02@gmail.com>
#  Copyright (c) 2026, UniXNU contributors. All rights reserved.
#
#  SPDX-License-Identifier: BSD-2-Clause-Patent
#
##

  # ACPI Support
  INF RuleOverride = ACPITABLE Platform/Firefly/ROC-RK3588S-PC/AcpiTables/AcpiTables.inf

  # Device Tree Support
  INF RuleOverride = DTB Platform/Firefly/ROC-RK3588S-PC/DeviceTree/Vendor.inf

  # Splash screen logo
  INF $(VENDOR_DIRECTORY)/Drivers/LogoDxe/LogoDxe.inf

  #
  # UniXNU
  #
  # Order matters: the registrar driver looks up the application in the same
  # firmware volume, and DarwinBoot produces the loader protocol UniXNU asks
  # for when a menu entry is of type "xnu".
  #
  INF UniXNUPkg/Application/UniXNU/UniXNU.inf
  INF UniXNUPkg/Driver/UniXNUDxe/UniXNUDxe.inf
  INF DarwinBootPkg/Driver/DarwinBoot.inf

  #
  # Hardware watchdog safety net (see BootWdt/UniXNUBootWdtDxe.c).
  #
  INF $(PLATFORM_DIRECTORY)/RamDisk/UniXNURamDiskDxe.inf
  INF $(PLATFORM_DIRECTORY)/BootWdt/UniXNUBootWdtDxe.inf

  #
  # The UEFI memory map in the serial log (see MemMap/UniXNUMemMapDxe.c).
  #
  INF $(PLATFORM_DIRECTORY)/MemMap/UniXNUMemMapDxe.inf

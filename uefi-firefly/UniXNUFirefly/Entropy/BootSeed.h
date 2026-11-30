// SPDX-License-Identifier: BSD-2-Clause-Patent
#include <Library/FdtLib.h>
#include <Library/IoLib.h>
#include <Library/TimerLib.h>
#include <Protocol/Rng.h>

#define DARWIN_BOOT_SEED_SIZE  256
#define RK_TRNG_BASE           0xfe378000U
#define RK_TRNG_CTRL           0x00
#define RK_TRNG_STAT           0x04
#define RK_TRNG_MODE           0x08
#define RK_TRNG_ISTAT          0x14
#define RK_TRNG_RAND           0x20
#define RK_TRNG_VERSION        0xf0
#define RK_TRNG_READY          BIT0
#define RK_TRNG_SEEDED         BIT9
#define RK_TRNG_BUSY           (BIT30 | BIT31)

STATIC
BOOLEAN
FireflyBoardPresent (VOID)
{
  UINT64      Address;
  CONST VOID  *Fdt;

  // The Firefly launcher preserves U-Boot's handoff FDT here.
  Address = READ_SYSREG (tpidrro_el0);
  if ((Address == 0) || ((Address & 3) != 0)) {
    return FALSE;
  }

  Fdt = (CONST VOID *)(UINTN)Address;
  return (FdtCheckHeader (Fdt) == 0) &&
         (FdtNodeOffsetByCompatible (Fdt, -1, "rockchip,roc-rk3588s-pc") == 0);
}

STATIC
BOOLEAN
WaitForTrng (UINTN Register, UINT32 Mask, UINT32 Value)
{
  UINTN Retry;

  for (Retry = 0; Retry < 100; Retry++) {
    if ((MmioRead32 (RK_TRNG_BASE + Register) & Mask) == Value) {
      return TRUE;
    }

    MicroSecondDelay (100);
  }

  return FALSE;
}

STATIC
BOOLEAN
FireflyTrngSeed (UINT8 *Seed)
{
  UINT32  Mode;
  UINTN   Offset;
  UINTN   Index;
  BOOLEAN Ready;

  if (!FireflyBoardPresent () ||
      (MmioRead32 (RK_TRNG_BASE + RK_TRNG_VERSION) != 0x46bc) ||
      (MmioRead32 (RK_TRNG_BASE + RK_TRNG_CTRL) != 0) ||
      !WaitForTrng (RK_TRNG_STAT, RK_TRNG_SEEDED | RK_TRNG_BUSY, RK_TRNG_SEEDED)) {
    return FALSE;
  }

  Mode = MmioRead32 (RK_TRNG_BASE + RK_TRNG_MODE);
  MmioWrite32 (RK_TRNG_BASE + RK_TRNG_MODE, Mode | BIT3);
  Ready = TRUE;
  for (Offset = 0; Offset < DARWIN_BOOT_SEED_SIZE; Offset += 32) {
    if ((MmioRead32 (RK_TRNG_BASE + RK_TRNG_ISTAT) & RK_TRNG_READY) != 0) {
      Ready = FALSE;
      break;
    }

    MmioWrite32 (RK_TRNG_BASE + RK_TRNG_CTRL, BIT0);
    Ready = WaitForTrng (RK_TRNG_ISTAT, RK_TRNG_READY, RK_TRNG_READY);
    if (Ready) {
      for (Index = 0; Index < 32; Index += sizeof (UINT32)) {
        WriteUnaligned32 ((UINT32 *)(Seed + Offset + Index),
                          MmioRead32 (RK_TRNG_BASE + RK_TRNG_RAND + Index));
      }
    }

    MmioWrite32 (RK_TRNG_BASE + RK_TRNG_CTRL, 0);
    MmioWrite32 (RK_TRNG_BASE + RK_TRNG_ISTAT, RK_TRNG_READY);
    if (!Ready || IsZeroBuffer (Seed + Offset, 32) ||
        ((Offset != 0) && (CompareMem (Seed + Offset - 32, Seed + Offset, 32) == 0))) {
      Ready = FALSE;
      break;
    }
  }

  MmioWrite32 (RK_TRNG_BASE + RK_TRNG_MODE, Mode);
  return Ready;
}

STATIC
EFI_STATUS
FillBootSeed (UINT8 *Seed)
{
  EFI_RNG_PROTOCOL  *Rng;
  EFI_STATUS        Status;

  Status = gBS->LocateProtocol (&gEfiRngProtocolGuid, NULL, (VOID **)&Rng);
  if (!EFI_ERROR (Status)) {
    Status = Rng->GetRNG (Rng, &gEfiRngAlgorithmRaw, DARWIN_BOOT_SEED_SIZE, Seed);
    if (!EFI_ERROR (Status) && !IsZeroBuffer (Seed, DARWIN_BOOT_SEED_SIZE)) {
      Print (L"DARWINBOOT: generated 256 seed bytes using EFI raw RNG\n");
      return EFI_SUCCESS;
    }
  }

  ZeroMem (Seed, DARWIN_BOOT_SEED_SIZE);
  if (FireflyTrngSeed (Seed)) {
    Print (L"DARWINBOOT: generated 256 seed bytes using RK3588 TRNGv1\n");
    return EFI_SUCCESS;
  }

  ZeroMem (Seed, DARWIN_BOOT_SEED_SIZE);
  return EFI_NOT_READY;
}

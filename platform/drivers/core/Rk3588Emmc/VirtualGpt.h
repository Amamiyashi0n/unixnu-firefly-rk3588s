// SPDX-License-Identifier: BSD-2-Clause-Patent
//
// VirtualGpt.h -- in-memory UEFI 2.10 Protective MBR + Primary/Backup GPT wrapper for a raw APFS
// block window. Zero on-disk writes, zero heap allocations; lets Apple's IOGUIDPartitionScheme
// attach natively above raw eMMC APFS windows so diskutil/SPStorageDataType report real GPT slices.
#pragma once

#include <stddef.h>
#include <stdint.h>

#include "EmmcHost.h"
#include "Gpt.h"

namespace emmc {

// 64 sectors (32 KiB) keeps the payload APFS container aligned to 512 B, 4 KiB, and 16 KiB pages
// while leaving sectors 34..63 as standard zero padding after the 128-entry GPT array (sectors 2..33).
constexpr uint64_t kVgptLeadBlocks = 64;
constexpr uint32_t kVgptEntrySectors = (kGptMaxEntries * kGptEntryBytes) / kBlockBytes;  // 32
constexpr uint64_t kVgptTrailBlocks = kVgptEntrySectors + 1;                            // 33
constexpr uint64_t kVgptFirstUsable = 2 + kVgptEntrySectors;                             // 34
constexpr uint32_t kVgptHeaderSize = 92;

inline void putLe16(uint8_t *p, uint16_t v) {
  p[0] = static_cast<uint8_t>(v & 0xffu);
  p[1] = static_cast<uint8_t>((v >> 8) & 0xffu);
}

inline void putLe32(uint8_t *p, uint32_t v) {
  p[0] = static_cast<uint8_t>(v & 0xffu);
  p[1] = static_cast<uint8_t>((v >> 8) & 0xffu);
  p[2] = static_cast<uint8_t>((v >> 16) & 0xffu);
  p[3] = static_cast<uint8_t>((v >> 24) & 0xffu);
}

inline void putLe64(uint8_t *p, uint64_t v) {
  putLe32(p, static_cast<uint32_t>(v & 0xffffffffu));
  putLe32(p + 4, static_cast<uint32_t>(v >> 32));
}

class VirtualGpt {
 public:
  bool init(uint64_t physBlocks, uint32_t roleTag, const char *partName) {
    if (!physBlocks || physBlocks > UINT64_MAX - kVgptLeadBlocks - kVgptTrailBlocks) {
      valid_ = false;
      return false;
    }
    dataBlocks_ = physBlocks;
    totalBlocks_ = kVgptLeadBlocks + physBlocks + kVgptTrailBlocks;
    dataLast_ = kVgptLeadBlocks + physBlocks - 1;
    backupEntriesLba_ = dataLast_ + 1;
    backupHeaderLba_ = backupEntriesLba_ + kVgptEntrySectors;

    // Deterministic distinct disk & partition GUIDs keyed by roleTag (1=OS, 2=SystemOS, etc.).
    const uint8_t dGuid[16] = {
        0x45, 0x52, 0x49, 0x46, 0x4c, 0x46, 0x59, 0x41,
        0x80, 0x00, 0x52, 0x4b, 0x33, 0x35, 0x38, static_cast<uint8_t>(roleTag & 0xffu),
    };
    const uint8_t pGuid[16] = {
        0x45, 0x52, 0x49, 0x46, 0x4c, 0x46, 0x59, 0x42,
        0x80, 0x00, 0x52, 0x4b, 0x33, 0x35, 0x38, static_cast<uint8_t>(0x10u | (roleTag & 0x0fu)),
    };
    // Apple_APFS: 7C3457EF-0000-11AA-AA11-00306543ECAC (mixed-endian GPT wire encoding).
    static const uint8_t kApfsTypeGuid[16] = {
        0xef, 0x57, 0x34, 0x7c, 0x00, 0x00, 0xaa, 0x11,
        0xaa, 0x11, 0x00, 0x30, 0x65, 0x43, 0xec, 0xac,
    };

    __builtin_memcpy(diskGuid_, dGuid, 16);
    __builtin_memset(entry0_, 0, sizeof(entry0_));
    __builtin_memcpy(entry0_ + 0, kApfsTypeGuid, 16);
    __builtin_memcpy(entry0_ + 16, pGuid, 16);
    putLe64(entry0_ + 32, kVgptLeadBlocks);
    putLe64(entry0_ + 40, dataLast_);
    putLe64(entry0_ + 48, 0);
    if (partName) {
      for (unsigned i = 0; i < 36 && partName[i]; ++i) {
        const unsigned char c = static_cast<unsigned char>(partName[i]);
        entry0_[56 + 2 * i] = (c >= 0x20 && c < 0x7f) ? c : '?';
        entry0_[57 + 2 * i] = 0;
      }
    }

    uint8_t zeros[kGptEntryBytes];
    __builtin_memset(zeros, 0, sizeof(zeros));
    uint32_t crc = crc32(entry0_, kGptEntryBytes, 0);
    for (uint32_t slot = 1; slot < kGptMaxEntries; ++slot) crc = crc32(zeros, kGptEntryBytes, crc);
    entriesCrc_ = crc;

    uint8_t hdr[kBlockBytes];
    buildHeader(hdr, false);
    primHeaderCrc_ = le32(hdr + 16);
    buildHeader(hdr, true);
    bakHeaderCrc_ = le32(hdr + 16);

    valid_ = true;
    return true;
  }

  bool valid() const { return valid_; }
  uint64_t dataBlocks() const { return dataBlocks_; }
  uint64_t totalBlocks() const { return totalBlocks_; }
  uint64_t dataFirst() const { return kVgptLeadBlocks; }
  uint64_t dataEnd() const { return kVgptLeadBlocks + dataBlocks_; }  // exclusive

  bool isDataRange(uint64_t lba, uint64_t count) const {
    return valid_ && count > 0 && lba >= kVgptLeadBlocks && lba < dataEnd() && count <= dataEnd() - lba;
  }

  void fillSector(uint64_t lba, uint8_t out[kBlockBytes]) const {
    __builtin_memset(out, 0, kBlockBytes);
    if (!valid_) return;
    if (lba == 0) {
      // Protective MBR covering LBA 1..min(totalBlocks-1, UINT32_MAX).
      uint8_t *p = out + 446;
      p[0] = 0x00;
      p[1] = 0x00;
      p[2] = 0x02;
      p[3] = 0x00;
      p[4] = 0xee;
      p[5] = 0xff;
      p[6] = 0xff;
      p[7] = 0xff;
      putLe32(p + 8, 1u);
      const uint64_t span = totalBlocks_ - 1;
      putLe32(p + 12, span > 0xffffffffULL ? 0xffffffffu : static_cast<uint32_t>(span));
      out[510] = 0x55;
      out[511] = 0xaa;
    } else if (lba == 1) {
      buildHeader(out, false);
    } else if (lba == 2 || lba == backupEntriesLba_) {
      __builtin_memcpy(out, entry0_, kGptEntryBytes);
    } else if (lba == backupHeaderLba_) {
      buildHeader(out, true);
    }
    // LBAs 3..63 and backupEntriesLba_+1..backupHeaderLba_-1 are intentionally all zero.
  }

 private:
  void buildHeader(uint8_t out[kBlockBytes], bool backup) const {
    __builtin_memset(out, 0, kBlockBytes);
    __builtin_memcpy(out, "EFI PART", 8);
    putLe32(out + 8, 0x00010000u);
    putLe32(out + 12, kVgptHeaderSize);
    putLe32(out + 16, 0u);
    putLe32(out + 20, 0u);
    putLe64(out + 24, backup ? backupHeaderLba_ : 1ULL);
    putLe64(out + 32, backup ? 1ULL : backupHeaderLba_);
    putLe64(out + 40, kVgptFirstUsable);
    putLe64(out + 48, dataLast_);
    __builtin_memcpy(out + 56, diskGuid_, 16);
    putLe64(out + 72, backup ? backupEntriesLba_ : 2ULL);
    putLe32(out + 80, kGptMaxEntries);
    putLe32(out + 84, kGptEntryBytes);
    putLe32(out + 88, entriesCrc_);
    const uint32_t hcrc = crc32(out, kVgptHeaderSize, 0);
    putLe32(out + 16, hcrc);
  }

  uint64_t dataBlocks_ = 0;
  uint64_t totalBlocks_ = 0;
  uint64_t dataLast_ = 0;
  uint64_t backupEntriesLba_ = 0;
  uint64_t backupHeaderLba_ = 0;
  uint32_t entriesCrc_ = 0;
  uint32_t primHeaderCrc_ = 0;
  uint32_t bakHeaderCrc_ = 0;
  uint8_t diskGuid_[16] = {};
  uint8_t entry0_[kGptEntryBytes] = {};
  bool valid_ = false;
};

}  // namespace emmc

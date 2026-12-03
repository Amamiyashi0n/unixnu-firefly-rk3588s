"""Translate PAC instructions in the local Sequoia ARM64e boot probe."""
import argparse
import os
import ctypes
from hashlib import sha256
import hmac
import json
from pathlib import Path
import struct

from audit import Image, sections
from fileset_emit import prelink_info

SITE_MAGIC = 0x46504143
TRAP = 0xf15f
KERNEL = "com.apple.kernel"
CORECRYPTO = "com.apple.kec.corecrypto"
LC_UUID = 0x1b
LC_CODE_SIGNATURE = 0x1d
LC_DATA_IN_CODE = 0x29
LC_FUNCTION_STARTS = 0x26
LC_DYLD_CHAINED_FIXUPS = 0x80000034


def verified_macos_members(contents, report, manifest, cache):
    original_sha = sha256(cache).hexdigest()
    # FIREFLY_ALLOW_PAUTH_STUBS=1 accepts a candidate whose unresolved kernel
    # references were routed to the _panic stub: any executed call fails loudly
    # with a caller backtrace instead of silently branching into garbage.
    allow_stubs = os.environ.get("FIREFLY_ALLOW_PAUTH_STUBS") == "1" and report["stubbed"]
    if (manifest["macos"], manifest["build"]) != ("15.8.3", "24H241") or any((
        original_sha != manifest["kernelcache_decompressed_sha256"],
        report["inputs"]["kernelcache_sha256"] != original_sha,
        report["candidate_sha256"] != sha256(contents).hexdigest(),
        not report["mapping_complete"], report["missing"],
        report["stubbed"] and not allow_stubs,
        set(report["statistics"]["component_hmacs"]) != {CORECRYPTO},
    )):
        raise ValueError("expected a fully bound candidate from the verified 24H241 kernelcache")
    original, candidate = Image(cache), Image(contents)
    closure = set(report["closure"])
    _, metadata = prelink_info(candidate)
    members = closure & original.entries.keys()
    if (set(candidate.entries) != members | {KERNEL} or CORECRYPTO not in members or
        closure != {entry["CFBundleIdentifier"] for entry in metadata["_PrelinkInfoDictionary"]}):
        raise ValueError("fileset membership differs from the 24H241 prelink closure")
    for name in members:
        original_member = Image(cache, original.entries[name][1])
        candidate_member = Image(contents, candidate.entries[name][1])
        original_uuid = original_member.command(LC_UUID)
        candidate_uuid = candidate_member.command(LC_UUID)
        if not original_uuid or not candidate_uuid or (
            cache[original_uuid[0] + 8:original_uuid[0] + 24] !=
            contents[candidate_uuid[0] + 8:candidate_uuid[0] + 24]
        ):
            raise ValueError(f"{name}: UUID differs from the verified Mac kernelcache")
    return members


def rewrite(contents, recognizes, *, macos_members=()):
    root = Image(contents)
    image = root
    images = []
    subtype = struct.unpack_from("<I", contents, 8)[0] & 0xff
    expected = {KERNEL, *macos_members}
    if root.kind == 12 and set(root.entries) == expected:
        image = Image(contents, root.entries[KERNEL][1])
        for name in sorted(macos_members):
            module = Image(contents, root.entries[name][1])
            if module.kind != 11 or module.command(LC_CODE_SIGNATURE):
                raise ValueError(f"{name}: expected an unsigned kext fileset member")
            images.append((name, module))
    elif macos_members:
        raise ValueError("expected the source kernel and the verified Mac fileset members")
    if image.kind != 2 or subtype != 2 or root.command(LC_CODE_SIGNATURE) or image.command(LC_CODE_SIGNATURE):
        raise ValueError("unexpected members or signature in the ARM64e boot probe")
    images.append((KERNEL, image))
    matches = [s for s in image.sections if s["name"] == "__pauth_sites" and
               s["segment"] in ("__DATA_CONST", "__DATA", "__BOOTDATA")]
    if len(matches) != 1:
        raise ValueError("source kernel has no unique PAuth site table")
    table = matches[0]
    table_at = image.offset(table["va"], table["size"])
    magic, count = struct.unpack_from("<II", contents, table_at)
    if magic != SITE_MAGIC or count or table["size"] < 16 or (table["size"] - 8) % 8:
        raise ValueError("invalid or populated PAuth site table")
    if any(contents[table_at + 8:table_at + table["size"]]):
        raise ValueError("expected a blank PAuth site table")

    import collections
    symbols_early = {name: address for address, names in image.symbols().items() for name in names}
    pal_va = symbols_early.get("_firefly_pac_palette")
    pal_at = None
    if pal_va is not None:
        pal_at = image.offset(pal_va, 2048 * 4)
        if struct.unpack_from("<I", contents, pal_at)[0] != 0x46504150:
            raise ValueError("unexpected magic in _firefly_pac_palette")

    # Pass 1: collect frequencies and verify reserved UDF range is clear
    freq = collections.Counter()
    member_scans = []
    for name, member in images:
        excluded = set()
        if (command := member.command(LC_DATA_IN_CODE)) is not None:
            pos, size = struct.unpack_from("<II", contents, command[0] + 8)
            for offset, length, _ in struct.iter_unpack("<IHH", contents[pos:pos + size]):
                excluded.update(range(offset & ~3, offset + length, 4))
        sec_list = []
        for va, length in sections(member, include_unflagged_text=True):
            if va == table["va"] and length == table["size"]:
                continue
            if pal_va is not None and va == pal_va:
                continue
            start = member.offset(va, length)
            sec_list.append((va, length, start))
            for i, (word,) in enumerate(struct.iter_unpack("<I", contents[start:start + length])):
                pos = start + 4 * i
                if pos in excluded:
                    continue
                if word == TRAP or (pal_at is not None and 0xe800 <= word < 0xf000):
                    raise ValueError(f"{name} already contains a reserved PAuth UDF ({hex(word)})")
                if recognizes(word):
                    freq[word] += 1
        member_scans.append((name, member, excluded, sec_list))

    palette_words = [w for w, _ in freq.most_common()]
    use_palette = pal_at is not None and 0 < len(palette_words) <= 2048
    pal_map = {w: idx for idx, w in enumerate(palette_words)} if use_palette else {}

    sites = []
    out = bytearray(contents)
    if use_palette:
        for idx, w in enumerate(palette_words):
            struct.pack_into("<I", out, pal_at + idx * 4, w)
        for idx in range(len(palette_words), 2048):
            struct.pack_into("<I", out, pal_at + idx * 4, 0)

    per_member, seals = {}, {}
    for name, member, excluded, sec_list in member_scans:
        begin = len(sites)
        for va, length, start in sec_list:
            for i, (word,) in enumerate(struct.iter_unpack("<I", contents[start:start + length])):
                pos = start + 4 * i
                if pos in excluded:
                    continue
                if recognizes(word):
                    sites.append((va + 4 * i - root.base, word))
                    trap_op = (0xe800 | pal_map[word]) if use_palette else TRAP
                    struct.pack_into("<I", out, pos, trap_op)
        per_member[name] = len(sites) - begin
        if name == CORECRYPTO:
            seals[name] = reseal_corecrypto(member, contents, out)

    sites.sort()
    if any(not 0 <= offset <= 0xffffffff for offset, _ in sites) or any(
        a[0] == b[0] for a, b in zip(sites, sites[1:])
    ):
        raise ValueError("translated instructions must occupy distinct kernel-relative addresses")
    if not sites or len(sites) > (table["size"] - 8) // 8:
        raise ValueError("translated instruction count exceeds the reserved table")
    struct.pack_into("<I", out, table_at + 4, len(sites))
    for i, (offset, word) in enumerate(sites):
        struct.pack_into("<II", out, table_at + 8 + i * 8, offset, word)

    symbols = {name: address for address, names in image.symbols().items() for name in names}
    entry = symbols["_arm_init"]
    first_word = struct.unpack_from("<I", out, image.offset(entry, 4))[0]
    return out, {"original_sha256": sha256(contents).hexdigest(),
                 "translated_sha256": sha256(out).hexdigest(), "sites": len(sites),
                 "sites_per_member": per_member, "component_hmacs": seals,
                 "arm_init": hex(entry), "arm_init_first_word": hex(first_word)}


def reseal_corecrypto(member, contents, out):
    seals = [s for s in member.sections if s["name"] == "__fips_hmacs"]
    text = [s for s in member.sections if (s["segment"], s["name"]) == ("__TEXT_EXEC", "__text")]
    if len(seals) != 1 or seals[0]["size"] != 32 or len(text) != 1:
        raise ValueError("unexpected corecrypto integrity layout")
    seal_at = member.offset(seals[0]["va"], 32)
    size = text[0]["size"]
    start = member.offset(text[0]["va"], size)
    original = hmac.digest(b"\0", contents[start:start + size], "sha256")
    if not hmac.compare_digest(original, contents[seal_at:seal_at + 32]):
        raise ValueError("corecrypto integrity field does not cover the input executable text")
    translated = hmac.digest(b"\0", out[start:start + size], "sha256")
    out[seal_at:seal_at + 32] = translated
    return translated.hex()


def copy_shared_linkedit(member, result):
    contents = member.data
    if command := member.command(2):  # LC_SYMTAB
        offset, count, strings, string_size = struct.unpack_from("<4I", contents, command[0] + 8)
        end = offset + 16 * count
        result[offset:end] = contents[offset:end]
        for index in range(offset, end, 16):
            start = strings + struct.unpack_from("<I", contents, index)[0]
            stop = contents.index(b"\0", start, strings + string_size) + 1
            result[start:stop] = contents[start:stop]
    for kind in (LC_FUNCTION_STARTS, LC_DATA_IN_CODE):
        if command := member.command(kind):
            start, size = struct.unpack_from("<II", contents, command[0] + 8)
            result[start:start + size] = contents[start:start + size]


def sparse_source_fileset(contents, *, macos_members=()):
    root = Image(contents)
    expected = {KERNEL, *macos_members}
    if root.kind != 12 or set(root.entries) != expected:
        raise ValueError("sparse output requires the exact Sequoia probe fileset")
    kernel = Image(contents, root.entries[KERNEL][1])
    segments = kernel.segments + [s for s in root.segments if s["name"] in ("__TEXT", "__PRELINK_INFO")]
    modules = [Image(contents, root.entries[name][1]) for name in sorted(macos_members)]
    for module in modules:
        segments += [s for s in module.segments if s["name"] != "__LINKEDIT"]
    result = bytearray(len(contents))
    for segment in segments:
        start = segment["fileoff"]
        end = start + segment["filesize"]
        result[start:end] = contents[start:end]
    for module in modules:
        copy_shared_linkedit(module, result)
        copied = Image(result, module.at)
        if copied.symbols() != module.symbols() or copied.function_starts() != module.function_starts():
            raise ValueError("sparse output changed Mac component symbol data")
    command = root.command(LC_DYLD_CHAINED_FIXUPS)
    if command is not None:
        pos, length = struct.unpack_from("<II", contents, command[0] + 8)
        result[pos:pos + length] = contents[pos:pos + length]
    mapped = Image(result)
    if mapped.fixups() != root.fixups() or prelink_info(mapped) != prelink_info(root):
        raise ValueError("sparse output changed fileset metadata")
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kernel", type=Path)
    parser.add_argument("decoder", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--sparse-source-fileset", action="store_true")
    parser.add_argument("--macos-fileset-report", "--corecrypto-report", type=Path)
    parser.add_argument("--macos-manifest", type=Path)
    args = parser.parse_args()
    recognizes = ctypes.CDLL(str(args.decoder.resolve())).pauth_recognizes
    recognizes.restype, recognizes.argtypes = ctypes.c_bool, [ctypes.c_uint32]
    contents = args.kernel.read_bytes()
    members = ()
    if args.macos_fileset_report:
        if not args.macos_manifest:
            parser.error("--macos-fileset-report requires --macos-manifest")
        cache = args.macos_manifest.with_name("kernelcache.mac15j.fat").read_bytes()
        members = verified_macos_members(contents, json.loads(args.macos_fileset_report.read_text()),
                                         json.loads(args.macos_manifest.read_text()), cache)
    result, report = rewrite(contents, recognizes, macos_members=members)
    if args.sparse_source_fileset:
        result = sparse_source_fileset(result, macos_members=members)
        report["translated_sha256"] = sha256(result).hexdigest()
    with args.output.open("xb") as output:
        output.write(result)
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()

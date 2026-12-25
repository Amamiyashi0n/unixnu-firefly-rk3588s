#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause-Patent
"""Relink Mesa PanVK libvulkan_panfrost.dylib with cctools ld64 (LC_DYLD_CHAINED_FIXUPS)
after replacing Mesa's 6,825 undefined weak entrypoint references with NULL.

Eliminates 6,825 BIND_SPECIAL_DYLIB_FLAT_LOOKUP (ordinal=-2) entries that otherwise
force macOS dyld to scan every loaded shared-cache dylib trie on every app launch
(reducing dlopen(libvulkan_panfrost.dylib) from ~4-6 s to tens of milliseconds).
"""
import argparse
import hashlib
import json
import os
import re
import shlex
import shutil
import struct
import subprocess
import tempfile
from collections import Counter
from pathlib import Path


def read_uleb(buf: bytes, i: int):
    res, shift = 0, 0
    while True:
        c = buf[i]
        i += 1
        res |= (c & 0x7F) << shift
        if not (c & 0x80):
            return res, i
        shift += 7


def find_sdk(explicit: str | None) -> str:
    if explicit and Path(explicit, "System/Library/Frameworks").is_dir():
        return explicit
    env_sdk = os.environ.get("FIREFLY_MACOS_SDK", "")
    if env_sdk and Path(env_sdk, "System/Library/Frameworks").is_dir():
        return env_sdk
    for base in ("/opt", os.path.expanduser("~/rk3588-tools/sdk")):
        bp = Path(base)
        if not bp.is_dir():
            continue
        for cand in sorted(bp.glob("*sdk*/macos-sdk/MacOSX*.sdk")) + sorted(bp.glob("MacOSX*.sdk")):
            if (cand / "System/Library/Frameworks").is_dir():
                return str(cand)
    raise RuntimeError("macOS SDK not found; pass --sdk or set FIREFLY_MACOS_SDK")


def collect_flat_undefs(dylib_bytes: bytes) -> set[str]:
    off, ncmds = 32, struct.unpack_from("<I", dylib_bytes, 16)[0]
    boff = bsz = 0
    for _ in range(ncmds):
        c, sz = struct.unpack_from("<II", dylib_bytes, off)
        if c == 0x80000022:  # LC_DYLD_INFO_ONLY
            vals = struct.unpack_from("<10I", dylib_bytes, off + 8)
            boff, bsz = vals[2], vals[3]
        off += sz
    if not bsz:
        return set()
    i, end, cur_ord, cur_sym, flat = boff, boff + bsz, 0, "", set()
    while i < end:
        byte = dylib_bytes[i]
        i += 1
        op, imm = byte & 0xF0, byte & 0x0F
        if op == 0x00:
            continue
        elif op == 0x10:
            cur_ord = imm
        elif op == 0x20:
            cur_ord, i = read_uleb(dylib_bytes, i)
        elif op == 0x30:
            cur_ord = imm - 16 if imm else 0
        elif op == 0x40:
            j = dylib_bytes.index(b"\x00", i)
            cur_sym = dylib_bytes[i:j].decode("utf-8", "ignore")
            i = j + 1
        elif op in (0x60, 0x70, 0x80):
            _, i = read_uleb(dylib_bytes, i)
        elif op == 0x90:
            if cur_ord == -2:
                flat.add(cur_sym)
        elif op == 0xD0:
            if imm == 0:
                _, i = read_uleb(dylib_bytes, i)
            elif imm == 1:
                break
    return {s[1:] for s in flat if s.startswith("_")}


def inspect_chained_fixups(nb: bytes):
    off, ncmds = 32, struct.unpack_from("<I", nb, 16)[0]
    cs_off = 0
    ords = Counter()
    imports_cnt = 0
    for _ in range(ncmds):
        c, sz = struct.unpack_from("<II", nb, off)
        if c == 0x80000034:  # LC_DYLD_CHAINED_FIXUPS
            fo, _ = struct.unpack_from("<II", nb, off + 8)
            _, _, imports_off, _, imports_cnt, imports_fmt, _ = struct.unpack_from("<7I", nb, fo)
            stride = 4 if imports_fmt == 1 else (8 if imports_fmt == 2 else 16)
            for idx in range(imports_cnt):
                v = struct.unpack_from("<I", nb, fo + imports_off + idx * stride)[0]
                o = v & 0xFF
                if o >= 0x80:
                    o -= 256
                ords[o] += 1
        elif c == 0x1D:
            cs_off, _ = struct.unpack_from("<II", nb, off + 8)
        off += sz
    if ords.get(-2, 0) != 0:
        raise RuntimeError(f"Unexpected ordinal=-2 flat lookups remain: {ords}")
    cdhash = None
    if cs_off:
        _, _, scnt = struct.unpack_from(">III", nb, cs_off)
        for k in range(scnt):
            st, so = struct.unpack_from(">II", nb, cs_off + 12 + k * 8)
            if st == 0:
                _, cl = struct.unpack_from(">II", nb, cs_off + so)
                cdhash = hashlib.sha256(nb[cs_off + so : cs_off + so + cl]).digest()[:20].hex()
                break
    return imports_cnt, ords, cdhash


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sdk", default=None)
    ap.add_argument("--update-bundle", action="store_true", help="Install into NativeMaliMetal.bundle & cdhashes.json")
    ap.add_argument("--output", default=None, help="Output dylib path (default: temp check)")
    ap.add_argument("--flat-source", default=None, help="Reference unchained dylib for undefined flat-lookup names")
    args = ap.parse_args()

    repo = Path(__file__).resolve().parents[2]
    mesa_build = repo / "build/sequoia-metal/build-mesa-macos"
    bundle_dylib = repo / "build/sequoia-metal/plugin-macos/NativeMaliMetal.bundle/Contents/MacOS/libvulkan_panfrost.dylib"
    cdhashes_p = repo / "build/sequoia-metal/plugin-macos/cdhashes.json"
    stubs = repo / "build/sequoia-metal/sdk-stubs"
    sdk = find_sdk(args.sdk)
    clang = os.environ.get("FIREFLY_LLVM_CLANG", "/opt/unixnu-linux/llvm/bin/clang-24")
    clt_bin = os.environ.get("FIREFLY_CLT_BIN", "/opt/unixnu-linux/CommandLineTools/usr/bin")

    ref_dylib = Path(args.flat_source) if args.flat_source else bundle_dylib
    old_b = ref_dylib.read_bytes()
    c_names = collect_flat_undefs(old_b)
    if not c_names and not args.flat_source:
        imports_cnt, ords, cdhash = inspect_chained_fixups(old_b)
        print(f"[relink-panvk-fast] Already chained ({imports_cnt} imports, 0 flat lookups, cdhash={cdhash})")
        return

    ninja = (mesa_build / "build.ninja").read_text()
    m = re.search(r"build src/panfrost/vulkan/libvulkan_panfrost\.dylib: cpp_LINKER (.+?)\n LINK_ARGS = (.+?)\n", ninja)
    if not m:
        raise RuntimeError("PanVK link rule not found in build.ninja")
    objs = shlex.split(m.group(1).split("|")[0])
    deps = shlex.split(m.group(1).split("|")[1])
    link_args = m.group(2)

    defined = set()
    for item in objs + deps:
        p = Path(item) if Path(item).is_absolute() else (mesa_build / item)
        out = subprocess.check_output(["llvm-nm", "--defined-only", "-g", str(p)], text=True, stderr=subprocess.DEVNULL)
        for line in out.splitlines():
            parts = line.split()
            if len(parts) >= 3 and parts[2].startswith("_"):
                defined.add(parts[2][1:])
    if c_names & defined:
        raise RuntimeError(f"Flat symbols overlap with defined symbols: {sorted(c_names & defined)[:10]}")

    cc = json.loads((mesa_build / "compile_commands.json").read_text())
    ep_files = [
        ("src/panfrost/vulkan/panvk_entrypoints.c", "panvk_entrypoints.c.o"),
        ("src/vulkan/runtime/vk_common_entrypoints.c", "vk_common_entrypoints.c.o"),
        ("src/vulkan/runtime/vk_cmd_enqueue_entrypoints.c", "vk_cmd_enqueue_entrypoints.c.o"),
        ("src/vulkan/wsi/wsi_common_entrypoints.c", "wsi_common_entrypoints.c.o"),
    ]
    pat = re.compile(r"=\s*((?:panvk|vk_common|vk_cmd_enqueue|wsi)_[A-Za-z0-9_]+)\s*,")

    with tempfile.TemporaryDirectory(prefix="panvk-fast-") as td:
        tmp = Path(td)
        patched_objs = {}
        for rel_c, key_o in ep_files:
            src_c = mesa_build / rel_c
            ntxt = pat.sub(lambda mo: "= NULL," if mo.group(1) in c_names else mo.group(0), src_c.read_text())
            dst_c = tmp / src_c.name
            dst_c.write_text(ntxt)
            rec = next(e for e in cc if e["file"].endswith(rel_c))
            cmd = shlex.split(rec["command"])
            dst_o = tmp / key_o
            orig_o_name = next(cmd[k + 1] for k in range(len(cmd)) if cmd[k] == "-o")
            ncmd, k = [], 0
            while k < len(cmd):
                if cmd[k] == "-o":
                    ncmd.extend(["-o", str(dst_o)]); k += 2; continue
                if cmd[k] == "-c":
                    ncmd.extend(["-c", str(dst_c)]); k += 2; continue
                if cmd[k] == "-isysroot":
                    ncmd.extend(["-isysroot", sdk]); k += 2; continue
                if cmd[k] in ("-MD", "-MQ", "-MF"):
                    k += 1 if cmd[k] == "-MD" else 2; continue
                ncmd.append(cmd[k]); k += 1
            subprocess.run(ncmd, cwd=rec["directory"], check=True)
            patched_objs[key_o] = (dst_o, Path(orig_o_name).name)

        archive_repls = {}
        for ar_rel in (
            "src/vulkan/runtime/libvulkan_lite_runtime.a",
            "src/vulkan/runtime/libvulkan_runtime.a",
            "src/vulkan/wsi/libvulkan_wsi.a",
        ):
            ar_src = mesa_build / ar_rel
            members = subprocess.check_output(["llvm-ar", "t", str(ar_src)], text=True).splitlines()
            hit = [mname for mname in members if any(mname == v[1] for v in patched_objs.values())]
            if hit:
                ar_dst = tmp / ar_src.name
                shutil.copyfile(ar_src, ar_dst)
                for mname in hit:
                    key = next(k for k, v in patched_objs.items() if v[1] == mname)
                    shutil.copyfile(patched_objs[key][0], tmp / mname)
                    subprocess.run(["llvm-ar", "r", str(ar_dst), mname], cwd=str(tmp), check=True)
                    (tmp / mname).unlink()
                archive_repls[ar_rel] = str(ar_dst)

        new_objs = [str(patched_objs["panvk_entrypoints.c.o"][0]) if "panvk_entrypoints.c.o" in o else o for o in objs]
        largs = [
            archive_repls.get(a, a)
            for a in shlex.split(link_args)
            if not a.startswith("-Wl,-map,") and a not in ("-fuse-ld=lld", "-B/usr/bin", "-Wl,-adhoc_codesign", "-Wl,-S", "-Wl,-x")
        ]
        dedup, i, seen_fw = [], 0, set()
        while i < len(largs):
            if largs[i] == "-framework" and i + 1 < len(largs):
                fw = largs[i + 1]
                if fw not in seen_fw:
                    seen_fw.add(fw); dedup.extend(["-framework", fw])
                i += 2; continue
            if largs[i] == "-lz" and "-lz" in dedup:
                i += 1; continue
            dedup.append(largs[i]); i += 1

        out_dylib = Path(args.output) if args.output else (tmp / "libvulkan_panfrost.dylib")
        lcmd = [
            clang, "--driver-mode=g++",
            "-target", "arm64e-apple-macos15.0",
            "-isysroot", sdk,
            f"-Wl,-syslibroot,{sdk}",
            f"-F{sdk}/System/Library/Frameworks",
            f"-F{stubs}/System/Library/Frameworks",
            f"-L{stubs}/usr/lib",
            f"-L{sdk}/usr/lib",
            f"-B{clt_bin}",
            f"-fuse-ld={clt_bin}/ld",
            "-Wl,-adhoc_codesign", "-Wl,-S", "-Wl,-x",
            "-o", str(out_dylib), *new_objs, *dedup, "-lc++", "-lc++abi",
        ]
        subprocess.run(lcmd, cwd=str(mesa_build), check=True)
        nb = out_dylib.read_bytes()
        imports_cnt, ords, cdhash = inspect_chained_fixups(nb)
        if not cdhash:
            raise RuntimeError("Missing CodeDirectory in relinked dylib")
        print(f"[relink-panvk-fast] OK size={len(nb)} B imports={imports_cnt} flat_removed={len(c_names)} cdhash={cdhash}")

        if args.update_bundle:
            import importlib.util
            shutil.copyfile(out_dylib, bundle_dylib)
            cd_map = json.loads(cdhashes_p.read_text())
            cd_map["libvulkan_panfrost.dylib"] = cdhash
            cdhashes_p.write_text(json.dumps(cd_map, indent=2) + "\n")
            addon_path = repo / "build/sequoia-metal/plugin-macos/NativeMaliMetal.gpuaddon"
            spec = importlib.util.spec_from_file_location("aad", str(repo / "build/sequoia-xnu/tree-sequoia-clean/scripts/addon-add-dir.py"))
            aad = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(aad)
            files = list(aad.read(str(addon_path)))
            key = "GPUBundles/NativeMaliMetal.bundle/Contents/MacOS/libvulkan_panfrost.dylib"
            for idx, row in enumerate(files):
                if row[0] == key:
                    files[idx] = (row[0], row[1], nb)
                    break
            aad.write(str(addon_path), files)
            print(f"[relink-panvk-fast] Installed into {bundle_dylib.name}, {addon_path.name}, and updated cdhashes.json")


if __name__ == "__main__":
    main()

"""Compare the software PAuth decoder to LLVM over a Sequoia fileset's instruction sections."""
import argparse
from collections import Counter, defaultdict
import ctypes
import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "refs/UniXNU-latest/kits/XnuPrelink"))
from kc_image import Image

PAUTH = ("aut", "braa", "brab", "blraa", "blrab", "eretaa", "eretab",
         "ldraa", "ldrab", "pac", "retaa", "retab", "xpac")
INSTRUCTIONS = 0x80000400  # S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS


def sections(image, *, include_unflagged_text=False):
    for kind, offset, _ in image.commands:
        if kind != 0x19:
            continue
        protection = struct.unpack_from("<I", image.data, offset + 60)[0]
        count = struct.unpack_from("<I", image.data, offset + 64)[0]
        for i in range(count):
            at = offset + 72 + i * 80
            va, size = struct.unpack_from("<QQ", image.data, at + 32)
            flags = struct.unpack_from("<I", image.data, at + 64)[0]
            text = image.data[at:at + 16].rstrip(b"\0") == b"__text"
            if size and (flags & INSTRUCTIONS or (include_unflagged_text and text and protection & 4)):
                if (va | size) & 3:
                    raise ValueError(f"unaligned instruction section at {va:#x}")
                yield va, size


def audit(path, decoder):
    contents = path.read_bytes()
    root = Image(contents)
    if root.kind != 12:
        raise ValueError("expected a Mach-O fileset")
    counts = Counter()
    examples = {}
    section_count = 0
    for bundle, (_, offset) in root.entries.items():
        member = Image(contents, offset)
        for va, size in sections(member):
            section_count += 1
            for i, (word,) in enumerate(struct.iter_unpack("<I", root.read(va, size))):
                counts[word] += 1
                if word not in examples:
                    examples[word] = bundle, hex(va + 4 * i)

    # Feed distinct words to LLVM and retain the exact encoding it decoded.
    wire = "".join(" ".join(f"0x{byte:02x}" for byte in struct.pack("<I", word)) + "\n"
                   for word in counts)
    disassembly = subprocess.run(
        ["llvm-mc", "--disassemble", "--show-encoding", "--triple=aarch64",
         "--mattr=+pauth"], input=wire, capture_output=True, check=True, text=True)
    llvm = {}
    pattern = re.compile(r"^\s*([a-z0-9.]+)\b.*?encoding: \[(.*?)\]", re.MULTILINE)
    for opcode, data in pattern.findall(disassembly.stdout):
        if opcode.startswith(PAUTH):
            word = int.from_bytes(bytes(int(item, 16) for item in data.split(",")), "little")
            llvm[word] = opcode

    supports = ctypes.CDLL(str(decoder.resolve())).pauth_recognizes
    supports.restype, supports.argtypes = ctypes.c_bool, [ctypes.c_uint32]
    supported = {word for word in counts if supports(word)}
    supported_opcodes, unsupported_opcodes = Counter(), Counter()
    unsupported_examples = defaultdict(list)
    for word, op in llvm.items():
        if word in supported:
            supported_opcodes[op] += counts[word]
        else:
            unsupported_opcodes[op] += counts[word]
            if len(unsupported_examples[op]) < 5:
                unsupported_examples[op].append([hex(word), *examples[word]])
    unexpected = supported - llvm.keys()
    return {
        "candidate_sha256": hashlib.sha256(contents).hexdigest(),
        "fileset_entries": len(root.entries),
        "instruction_sections": section_count,
        "words": sum(counts.values()),
        "supported": dict(supported_opcodes),
        "unsupported": dict(unsupported_opcodes),
        "unsupported_examples": dict(unsupported_examples),
        "decoder_only": {hex(word): [counts[word], *examples[word]] for word in sorted(unexpected)},
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fileset", type=Path)
    parser.add_argument("decoder", type=Path)
    args = parser.parse_args()
    report = audit(args.fileset, args.decoder)
    print(json.dumps(report, indent=2, sort_keys=True))
    return bool(report["unsupported"] or report["decoder_only"])


if __name__ == "__main__":
    sys.exit(main())

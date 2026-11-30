#!/usr/bin/env python3
"""Add a sealed macOS System snapshot and its xsys credential to an Apple DT."""

import argparse
from pathlib import Path
import struct


def nodes(data):
    found = []

    def walk(start, parent):
        count, children = struct.unpack_from("<II", data, start)
        cursor = start + 8
        props = {}
        for _ in range(count):
            raw_name, length = struct.unpack_from("<32sI", data, cursor)
            name = raw_name.split(b"\0", 1)[0].decode("ascii")
            cursor += 36
            value = data[cursor:cursor + length]
            if len(value) != length or name in props:
                raise ValueError("invalid ADT property")
            props[name] = value
            cursor += (length + 3) & ~3
        path = parent + "/" + props["name"].rstrip(b"\0").decode("ascii")
        index = len(found)
        found.append((path, start, cursor, None, props))
        for _ in range(children):
            cursor = walk(cursor, path)
        found[index] = (path, start, found[index][2], cursor, props)
        return cursor

    if walk(0, "") != len(data):
        raise ValueError("trailing ADT data")
    return found


def prop(name, value):
    return struct.pack("<32sI", name.encode("ascii"), len(value)) + value + bytes(-len(value) % 4)


def single_node(data, path):
    selected = [node for node in nodes(data) if node[0] == path]
    if len(selected) != 1:
        raise ValueError(f"expected exactly one {path}")
    return selected[0]


def add_chosen_property(data, name, value):
    _, start, props_end, _, props = single_node(data, "/device-tree/chosen")
    if name in props:
        raise ValueError(f"duplicate /chosen/{name}")
    out = bytearray(data[:props_end] + prop(name, value) + data[props_end:])
    struct.pack_into("<I", out, start, struct.unpack_from("<I", data, start)[0] + 1)
    return bytes(out)


def add_secure_boot_hashes(data, payload):
    _, start, _, subtree_end, _ = single_node(data, "/device-tree/chosen")
    if any(node[0] == "/device-tree/chosen/secure-boot-hashes" for node in nodes(data)):
        raise ValueError("secure-boot-hashes already exists")
    child = (struct.pack("<II", 2, 0) + prop("name", b"secure-boot-hashes\0") +
             prop("system-volume-auth-blob", payload))
    out = bytearray(data[:subtree_end] + child + data[subtree_end:])
    struct.pack_into("<I", out, start + 4, struct.unpack_from("<I", data, start + 4)[0] + 1)
    return bytes(out)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("snapshot_name")
    parser.add_argument("root_hash_im4p", type=Path)
    args = parser.parse_args()

    raw = args.root_hash_im4p.read_bytes()
    if len(raw) != 229 or raw[:21] != bytes.fromhex("3081e21604494d34501604787379731601300481d0"):
        raise ValueError("expected a 229-byte xsys IM4P with a 208-byte payload")
    payload = raw[21:]
    snapshot = args.snapshot_name.encode("ascii")
    if not snapshot.startswith(b"com.apple.os.update-") or payload[16:48].hex().upper().encode() not in snapshot:
        raise ValueError("root hash does not match the APFS snapshot name")

    data = args.source.read_bytes()
    data = add_chosen_property(data, "root-snapshot-name", snapshot + b"\0")
    data = add_chosen_property(data, "system-volume-auth-blob", payload)
    data = add_secure_boot_hashes(data, payload)
    chosen = single_node(data, "/device-tree/chosen")[-1]
    hashes = single_node(data, "/device-tree/chosen/secure-boot-hashes")[-1]
    if chosen["root-snapshot-name"] != snapshot + b"\0" or hashes["system-volume-auth-blob"] != payload:
        raise ValueError("ADT round trip failed")
    args.output.write_bytes(data)
    print(f"wrote {args.output}: {len(data)} bytes, snapshot {args.snapshot_name}")


if __name__ == "__main__":
    main()

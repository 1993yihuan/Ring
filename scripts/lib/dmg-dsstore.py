#!/usr/bin/env python3
"""Headless Finder .DS_Store writer and verifier for Ring DMG packaging.

Uses only Python 3 standard library so CI (macos-26) and local builds require
zero third-party tools and never launch Finder via AppleScript/osascript.
"""

from __future__ import annotations

import os
import plistlib
import stat
import struct
import subprocess
import sys
from pathlib import Path
from typing import Any

# Single source of truth for DMG Finder window & icon geometry (also exported via `layout-spec`).
WINDOW_ORIGIN = (200, 320)
WINDOW_WIDTH = 640
WINDOW_HEIGHT = 400
WINDOW_BOUNDS = f"{{{{{WINDOW_ORIGIN[0]}, {WINDOW_ORIGIN[1]}}}, {{{WINDOW_WIDTH}, {WINDOW_HEIGHT}}}}}"
ICON_SIZE = 128.0
TEXT_SIZE = 13.0
GRID_SPACING = 100.0
RING_APP_POS = (180, 172)
APPLICATIONS_POS = (460, 172)
DEFAULT_BG_REL_PATH = ".background/background.tiff"

HFS_EPOCH_OFFSET = 2082844800


def mac_hfs_epoch_seconds(unix_ts: float) -> int:
    return max(0, int(unix_ts) + HFS_EPOCH_OFFSET)


def _stat_birthtime(st: os.stat_result) -> float:
    return getattr(st, "st_birthtime", st.st_mtime)


def build_alias_v2(
    vol_name: str,
    vol_created_unix: float,
    parent_cnid: int,
    file_cnid: int,
    file_name: str,
    file_created_unix: float,
    posix_rel_path: str,
    parent_name: str = ".background",
) -> bytes:
    """Builds a Carbon Alias Manager v2 record pointing inside the DMG volume."""
    vol_bytes = vol_name.encode("utf-8")[:27]
    file_bytes = file_name.encode("utf-8")[:63]

    header = bytearray(150)
    struct.pack_into(">IHH", header, 0, 0, 0, 2)  # userType=0, size(TBD), version=2
    struct.pack_into(">H", header, 8, 0)  # aliasKind=0 (file)
    header[10] = len(vol_bytes)
    header[11 : 11 + len(vol_bytes)] = vol_bytes
    struct.pack_into(">IHH", header, 38, mac_hfs_epoch_seconds(vol_created_unix), 0x482B, 4)
    struct.pack_into(">I", header, 46, parent_cnid)
    header[50] = len(file_bytes)
    header[51 : 51 + len(file_bytes)] = file_bytes
    struct.pack_into(
        ">IIII",
        header,
        114,
        file_cnid,
        mac_hfs_epoch_seconds(file_created_unix),
        0,
        0,
    )
    struct.pack_into(">hhIH", header, 130, -1, -1, 0x00000D02, 0)

    tags = bytearray()

    def add_tag(tag_id: int, payload: bytes) -> None:
        tags.extend(struct.pack(">HH", tag_id, len(payload)))
        tags.extend(payload)
        if len(payload) % 2 == 1:
            tags.append(0)

    add_tag(0, parent_name.encode("utf-8"))
    add_tag(1, struct.pack(">I", parent_cnid))
    add_tag(2, f"{vol_name}:{parent_name}:{file_name}".encode("utf-8"))
    add_tag(14, struct.pack(">H", len(file_name)) + file_name.encode("utf-16-be"))
    add_tag(15, struct.pack(">H", len(vol_name)) + vol_name.encode("utf-16-be"))
    add_tag(18, posix_rel_path.encode("utf-8"))
    add_tag(19, f"/Volumes/{vol_name}".encode("utf-8"))
    tags.extend(struct.pack(">HH", 0xFFFF, 0))

    record = header + tags
    struct.pack_into(">H", record, 4, len(record))
    return bytes(record)


def encode_iloc(x: int, y: int) -> bytes:
    return struct.pack(">II", x, y) + b"\xff\xff\xff\xff\xff\xff\x00\x00"


def decode_iloc(raw: bytes) -> tuple[int, int]:
    if len(raw) < 8:
        raise ValueError(f"Invalid Iloc length: {len(raw)}")
    return struct.unpack(">II", raw[:8])


def encode_dsstore(records: list[tuple[str, str, str, Any]]) -> bytes:
    """Encodes a single-leaf-node Bud1/.DS_Store binary file."""
    sorted_records = sorted(
        records,
        key=lambda r: (r[0].lower().encode("utf-16-be"), r[1].encode("latin1")),
    )

    node = bytearray()
    node.extend(struct.pack(">II", 0, len(sorted_records)))
    for fname, code, dtype, val in sorted_records:
        node.extend(struct.pack(">I", len(fname)))
        node.extend(fname.encode("utf-16-be"))
        node.extend(code.encode("latin1"))
        node.extend(dtype.encode("latin1"))
        if dtype in ("long", "shor"):
            node.extend(struct.pack(">I", val))
        elif dtype == "bool":
            node.extend(struct.pack(">B", 1 if val else 0))
        elif dtype == "type":
            node.extend(val.encode("latin1"))
        elif dtype in ("comp", "dutc"):
            node.extend(struct.pack(">Q", val))
        elif dtype == "blob":
            node.extend(struct.pack(">I", len(val)))
            node.extend(val)
        elif dtype == "ustr":
            node.extend(struct.pack(">I", len(val)))
            node.extend(val.encode("utf-16-be"))
        else:
            raise ValueError(f"Unsupported DS_Store dtype: {dtype}")

    node_pow = 12  # 4096-byte page matching DSDB page_size
    while (1 << node_pow) < len(node):
        node_pow += 1
    node_sz = 1 << node_pow
    node_padded = bytes(node).ljust(node_sz, b"\x00")

    dsdb = struct.pack(">IIIII", 2, 0, len(sorted_records), 1, 0x1000).ljust(32, b"\x00")

    root_off = 0x0800
    root_sz = 2048
    dsdb_off = 0x0020
    node_off = node_sz

    root = bytearray()
    root.extend(struct.pack(">II", 3, 0))
    table = [0] * 256
    table[0] = root_off | 11
    table[1] = dsdb_off | 5
    table[2] = node_off | node_pow
    for entry in table:
        root.extend(struct.pack(">I", entry))
    root.extend(struct.pack(">IB", 1, 4))
    root.extend(b"DSDB")
    root.extend(struct.pack(">I", 1))

    free_map: dict[int, list[int]] = {
        6: [0x0040],
        7: [0x0080],
        8: [0x0100],
        9: [0x0200],
        10: [0x0400],
    }
    cur = 0x1000
    p = 12
    while cur < node_off:
        free_map.setdefault(p, []).append(cur)
        cur += 1 << p
        p += 1

    for pow_i in range(32):
        addrs = free_map.get(pow_i, [])
        root.extend(struct.pack(">I", len(addrs)))
        for addr in addrs:
            root.extend(struct.pack(">I", addr))
    root_padded = bytes(root).ljust(root_sz, b"\x00")

    buf = bytearray(4 + node_off + node_sz)
    struct.pack_into(">I", buf, 0, 1)
    buf[4:8] = b"Bud1"
    struct.pack_into(">III", buf, 8, root_off, root_sz, root_off)
    struct.pack_into(">I", buf, 20, 0x100C)
    buf[4 + dsdb_off : 4 + dsdb_off + 32] = dsdb
    buf[4 + root_off : 4 + root_off + root_sz] = root_padded
    buf[4 + node_off : 4 + node_off + node_sz] = node_padded
    return bytes(buf)


def decode_dsstore(data: bytes) -> list[tuple[str, str, str, Any]]:
    """Parses a Bud1/.DS_Store binary file and returns all DSDB records."""
    if len(data) < 36 or data[:4] != b"\x00\x00\x00\x01" or data[4:8] != b"Bud1":
        raise ValueError("Invalid DS_Store Bud1 header")
    base = 4
    root_offset, root_size, root_offset2 = struct.unpack(">III", data[8:20])
    if root_offset != root_offset2:
        raise ValueError("Mismatched Bud1 root offsets")

    root = data[base + root_offset : base + root_offset + root_size]
    num_blocks = struct.unpack(">I", root[:4])[0]
    blocks: dict[int, bytes] = {}
    pos = 8
    for i in range(num_blocks):
        val = struct.unpack(">I", root[pos : pos + 4])[0]
        pos += 4
        if val != 0:
            addr = val & ~0x1F
            size = 1 << (val & 0x1F)
            blocks[i] = data[base + addr : base + addr + size]

    table_slots = ((num_blocks + 255) // 256) * 256
    p = 8 + 4 * table_slots
    ndirs = struct.unpack(">I", root[p : p + 4])[0]
    p += 4
    dirs: dict[str, int] = {}
    for _ in range(ndirs):
        nlen = root[p]
        p += 1
        name = root[p : p + nlen].decode("ascii")
        p += nlen
        blk_id = struct.unpack(">I", root[p : p + 4])[0]
        p += 4
        dirs[name] = blk_id

    if "DSDB" not in dirs:
        raise ValueError("Missing DSDB directory in DS_Store")

    dsdb = blocks[dirs["DSDB"]]
    root_node, _, _, _, _ = struct.unpack(">IIIII", dsdb[:20])

    def read_val(buf: bytes, q: int, dtype: str) -> tuple[Any, int]:
        if dtype in ("long", "shor"):
            return struct.unpack(">I", buf[q : q + 4])[0], q + 4
        if dtype == "bool":
            return bool(buf[q]), q + 1
        if dtype == "type":
            return buf[q : q + 4].decode("latin1"), q + 4
        if dtype in ("comp", "dutc"):
            return struct.unpack(">Q", buf[q : q + 8])[0], q + 8
        if dtype == "blob":
            blen = struct.unpack(">I", buf[q : q + 4])[0]
            q += 4
            return buf[q : q + blen], q + blen
        if dtype == "ustr":
            slen = struct.unpack(">I", buf[q : q + 4])[0]
            q += 4
            return buf[q : q + 2 * slen].decode("utf-16-be"), q + 2 * slen
        raise ValueError(f"Unsupported DS_Store dtype: {dtype}")

    def walk(node_id: int) -> list[tuple[str, str, str, Any]]:
        blk = blocks[node_id]
        next_id, count = struct.unpack(">II", blk[:8])
        q = 8
        out: list[tuple[str, str, str, Any]] = []
        for _ in range(count):
            if next_id != 0:
                child_id = struct.unpack(">I", blk[q : q + 4])[0]
                q += 4
                out.extend(walk(child_id))
            flen = struct.unpack(">I", blk[q : q + 4])[0]
            q += 4
            fname = blk[q : q + 2 * flen].decode("utf-16-be")
            q += 2 * flen
            code = blk[q : q + 4].decode("latin1")
            q += 4
            dtype = blk[q : q + 4].decode("latin1")
            q += 4
            val, q = read_val(blk, q, dtype)
            out.append((fname, code, dtype, val))
        if next_id != 0:
            out.extend(walk(next_id))
        return out

    return walk(root_node)


def write_layout(mountpoint: Path, vol_name: str, bg_rel_path: str) -> None:
    bg_path = mountpoint / bg_rel_path
    bg_dir = bg_path.parent
    if not bg_path.is_file():
        raise FileNotFoundError(f"Missing background image: {bg_path}")
    if not (mountpoint / "Ring.app" / "Contents" / "MacOS").is_dir():
        raise FileNotFoundError(f"Missing Ring.app in {mountpoint}")
    if not (mountpoint / "Applications").is_symlink():
        raise FileNotFoundError(f"Missing Applications symlink in {mountpoint}")

    vol_st = os.stat(mountpoint)
    bg_dir_st = os.stat(bg_dir)
    bg_file_st = os.stat(bg_path)

    alias = build_alias_v2(
        vol_name=vol_name,
        vol_created_unix=_stat_birthtime(vol_st),
        parent_cnid=bg_dir_st.st_ino,
        file_cnid=bg_file_st.st_ino,
        file_name=bg_path.name,
        file_created_unix=_stat_birthtime(bg_file_st),
        posix_rel_path="/" + bg_rel_path.lstrip("/"),
        parent_name=bg_dir.name,
    )

    bwsp = plistlib.dumps(
        {
            "ContainerShowSidebar": False,
            "ShowPathbar": False,
            "ShowSidebar": False,
            "ShowStatusBar": False,
            "ShowTabView": False,
            "ShowToolbar": False,
            "WindowBounds": WINDOW_BOUNDS,
        },
        fmt=plistlib.FMT_BINARY,
    )
    icvp = plistlib.dumps(
        {
            "arrangeBy": "none",
            "backgroundColorBlue": 1.0,
            "backgroundColorGreen": 1.0,
            "backgroundColorRed": 1.0,
            "backgroundImageAlias": alias,
            "backgroundType": 2,
            "gridOffsetX": 0.0,
            "gridOffsetY": 0.0,
            "gridSpacing": GRID_SPACING,
            "iconSize": ICON_SIZE,
            "labelOnBottom": True,
            "showIconPreview": True,
            "showItemInfo": False,
            "textSize": TEXT_SIZE,
            "viewOptionsVersion": 1,
        },
        fmt=plistlib.FMT_BINARY,
    )

    ds_bytes = encode_dsstore(
        [
            (".", "bwsp", "blob", bwsp),
            (".", "icvp", "blob", icvp),
            (".", "vSrn", "long", 1),
            ("Ring.app", "Iloc", "blob", encode_iloc(*RING_APP_POS)),
            ("Applications", "Iloc", "blob", encode_iloc(*APPLICATIONS_POS)),
        ]
    )
    ds_path = mountpoint / ".DS_Store"
    ds_path.write_bytes(ds_bytes)


def verify_layout(mountpoint: Path, bg_rel_path: str, check_bg_dimensions: bool = True) -> None:
    app_path = mountpoint / "Ring.app"
    if app_path.is_symlink() or not (app_path / "Contents" / "MacOS").is_dir():
        raise AssertionError("Top-level Ring.app must be a real bundle, not a symlink")

    apps_link = mountpoint / "Applications"
    if not apps_link.is_symlink():
        raise AssertionError("Top-level Applications must be a symlink")
    if os.readlink(apps_link) != "/Applications":
        raise AssertionError(
            f"Applications symlink target mismatch: {os.readlink(apps_link)!r}"
        )

    visible_entries = [p for p in mountpoint.iterdir() if not p.name.startswith(".")]
    visible_apps = [p for p in visible_entries if p.suffix == ".app"]
    if len(visible_apps) != 1 or visible_apps[0].name != "Ring.app":
        raise AssertionError(
            f"Expected exactly 1 visible .app (Ring.app), got: {[p.name for p in visible_apps]}"
        )

    bg_path = mountpoint / bg_rel_path
    bg_dir = bg_path.parent
    if not bg_dir.is_dir() or not bg_path.is_file() or bg_path.stat().st_size == 0:
        raise AssertionError(f"Missing or empty background image: {bg_path}")
    uf_hidden = getattr(stat, "UF_HIDDEN", 0x8000)
    if (os.stat(bg_dir).st_flags & uf_hidden) == 0:
        raise AssertionError(f"Expected UF_HIDDEN flag on {bg_dir}")

    # Verify Retina multi-resolution background TIFF dimensions stay locked to WINDOW_WIDTH x WINDOW_HEIGHT.
    if check_bg_dimensions:
        tiff_proc = subprocess.run(
            ["tiffutil", "-info", str(bg_path)],
            capture_output=True,
            text=True,
            check=False,
        )
        tiff_info = (tiff_proc.stdout or "") + "\n" + (tiff_proc.stderr or "")
        expected_1x = f"Image Width: {WINDOW_WIDTH} Image Length: {WINDOW_HEIGHT}"
        expected_2x = f"Image Width: {WINDOW_WIDTH * 2} Image Length: {WINDOW_HEIGHT * 2}"
        if tiff_proc.returncode != 0 or expected_1x not in tiff_info or expected_2x not in tiff_info:
            raise AssertionError(
                f"Background TIFF dimensions do not match DMG window geometry "
                f"(expected {WINDOW_WIDTH}x{WINDOW_HEIGHT} + {WINDOW_WIDTH * 2}x{WINDOW_HEIGHT * 2}): {tiff_info.strip()}"
            )

    ds_path = mountpoint / ".DS_Store"
    if not ds_path.is_file() or ds_path.stat().st_size == 0:
        raise AssertionError("Missing or empty .DS_Store")

    records = decode_dsstore(ds_path.read_bytes())
    by_key = {(fname, code): (dtype, val) for fname, code, dtype, val in records}

    required_keys = [
        (".", "vSrn"),
        (".", "bwsp"),
        (".", "icvp"),
        ("Ring.app", "Iloc"),
        ("Applications", "Iloc"),
    ]
    for key in required_keys:
        if key not in by_key:
            raise AssertionError(f"Missing DS_Store record: {key}")

    if by_key[(".", "vSrn")] != ("long", 1):
        raise AssertionError(f"Unexpected vSrn: {by_key[('.', 'vSrn')]}")

    bwsp = plistlib.loads(by_key[(".", "bwsp")][1])
    for flag in (
        "ShowToolbar",
        "ShowSidebar",
        "ShowStatusBar",
        "ShowPathbar",
        "ShowTabView",
        "ContainerShowSidebar",
    ):
        if bwsp.get(flag) is not False:
            raise AssertionError(f"Expected bwsp[{flag!r}] == False, got {bwsp.get(flag)!r}")
    if bwsp.get("WindowBounds") != WINDOW_BOUNDS:
        raise AssertionError(f"Unexpected WindowBounds: {bwsp.get('WindowBounds')!r}")

    icvp = plistlib.loads(by_key[(".", "icvp")][1])
    if icvp.get("backgroundType") != 2:
        raise AssertionError(f"Expected backgroundType == 2, got {icvp.get('backgroundType')!r}")
    if icvp.get("iconSize") != ICON_SIZE:
        raise AssertionError(f"Expected iconSize == {ICON_SIZE}, got {icvp.get('iconSize')!r}")
    if icvp.get("arrangeBy") != "none":
        raise AssertionError(f"Expected arrangeBy == 'none', got {icvp.get('arrangeBy')!r}")

    alias = icvp.get("backgroundImageAlias")
    if not isinstance(alias, (bytes, bytearray)) or len(alias) < 150:
        raise AssertionError("Invalid or missing backgroundImageAlias")
    version = struct.unpack(">H", alias[6:8])[0]
    if version != 2:
        raise AssertionError(f"Expected Carbon Alias v2 (version=2), got {version}")
    if bg_path.name.encode("utf-8") not in alias:
        raise AssertionError("backgroundImageAlias does not reference background image name")

    ring_pos = decode_iloc(by_key[("Ring.app", "Iloc")][1])
    apps_pos = decode_iloc(by_key[("Applications", "Iloc")][1])
    if ring_pos != RING_APP_POS:
        raise AssertionError(f"Unexpected Ring.app Iloc: {ring_pos}")
    if apps_pos != APPLICATIONS_POS:
        raise AssertionError(f"Unexpected Applications Iloc: {apps_pos}")


def main(argv: list[str]) -> int:
    if len(argv) >= 2 and argv[1] == "layout-spec":
        print(f"WINDOW_WIDTH={WINDOW_WIDTH}")
        print(f"WINDOW_HEIGHT={WINDOW_HEIGHT}")
        print(f"RING_APP_X={RING_APP_POS[0]}")
        print(f"RING_APP_Y={RING_APP_POS[1]}")
        print(f"APPLICATIONS_X={APPLICATIONS_POS[0]}")
        print(f"APPLICATIONS_Y={APPLICATIONS_POS[1]}")
        print(f"ICON_SIZE={int(ICON_SIZE)}")
        return 0

    if len(argv) < 3:
        print(
            "usage:\n"
            "  dmg-dsstore.py layout-spec\n"
            "  dmg-dsstore.py write <mountpoint> <volname> [bg_rel_path]\n"
            "  dmg-dsstore.py verify <mountpoint> [bg_rel_path]",
            file=sys.stderr,
        )
        return 1

    cmd = argv[1]
    mountpoint = Path(argv[2])
    if cmd == "write":
        if len(argv) < 4:
            print("usage: dmg-dsstore.py write <mountpoint> <volname> [bg_rel_path]", file=sys.stderr)
            return 1
        vol_name = argv[3]
        bg_rel_path = argv[4] if len(argv) > 4 else DEFAULT_BG_REL_PATH
        write_layout(mountpoint, vol_name, bg_rel_path)
        verify_layout(mountpoint, bg_rel_path, check_bg_dimensions=False)
        return 0

    if cmd == "verify":
        bg_rel_path = argv[3] if len(argv) > 3 else DEFAULT_BG_REL_PATH
        verify_layout(mountpoint, bg_rel_path)
        print(
            f"OK DMG layout: Ring.app={RING_APP_POS}, Applications={APPLICATIONS_POS}, "
            f"bounds={WINDOW_BOUNDS}, bg={bg_rel_path}"
        )
        return 0

    print(f"Unknown command: {cmd}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))

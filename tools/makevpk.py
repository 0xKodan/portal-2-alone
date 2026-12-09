"""Pack the mod's menu overrides into update/pak02_dir.vpk (single-file VPK v1).

Portal 2 looks files up in every mounted VPK before any loose file, so a loose update/resource/... file loses to the
copy inside portal2_dlc2/pak01_dir.vpk. The engine mounts pak01_dir.vpk, pak02_dir.vpk ... of each search path, and
update/ is the first one - our pak02 there wins.

usage: python tools/makevpk.py      (reads mod/vpk/, writes mod/pak02_dir.vpk)
"""
import os, struct, zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "mod", "vpk")
OUT = os.path.join(ROOT, "mod", "pak02_dir.vpk")

files = []
for d, _, names in os.walk(SRC):
    for n in names:
        full = os.path.join(d, n)
        rel = os.path.relpath(full, SRC).replace("\\", "/").lower()
        files.append((rel, open(full, "rb").read()))
files.sort()

tree = {}
for rel, data in files:
    path, name = rel.rsplit("/", 1) if "/" in rel else (" ", rel)
    stem, ext = name.rsplit(".", 1) if "." in name else (name, " ")
    tree.setdefault(ext, {}).setdefault(path, []).append((stem, data))

t = b""; blob = b""
for ext, paths in tree.items():
    t += ext.encode() + b"\0"
    for path, items in paths.items():
        t += path.encode() + b"\0"
        for stem, data in items:
            t += stem.encode() + b"\0"
            t += struct.pack("<IHHIIH", zlib.crc32(data) & 0xFFFFFFFF, 0, 0x7FFF, len(blob), len(data), 0xFFFF)
            blob += data
        t += b"\0"
    t += b"\0"
t += b"\0"
with open(OUT, "wb") as f:
    f.write(struct.pack("<III", 0x55AA1234, 1, len(t)) + t + blob)
print("wrote", OUT, len(files), "files:", [r for r, _ in files])

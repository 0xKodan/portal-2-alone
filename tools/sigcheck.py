"""Check the plugin's game signatures (plugin/solo_sigs.h) against the game's DLLs, without starting the game.

Run it after a game update: every signature must match exactly once. One that matches 0 or 2+ times would leave its
feature off in the game ("sig: ... not found" in the log) - its pattern needs updating.

usage: python -I tools/sigcheck.py [root ...]
  root: a folder laid out like the game folder (bin/, portal2/bin/); several roots are searched in order, so an older
  build fetched with Steam's download_depot (depot 622: bin/, depot 624: portal2/bin/) can be checked too:
    python -I tools/sigcheck.py "C:/Program Files (x86)/Steam/steamapps/content/app_620/depot_622" "C:/Program Files (x86)/Steam/steamapps/content/app_620/depot_624"
  With no root, the installed game is checked.
Read-only: the DLLs are only read.
"""
import os
import re
import struct
import sys

GAME = r"C:\Program Files (x86)\Steam\steamapps\common\Portal 2"
HEADER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "plugin", "solo_sigs.h")
# where each module lives under a root
MODULE_DIRS = {"client.dll": "portal2/bin", "server.dll": "portal2/bin", "matchmaking.dll": "portal2/bin"}


class Image:
    """a PE32 file mapped as the loader would lay out its sections"""

    def __init__(self, path):
        data = open(path, "rb").read()
        pe = struct.unpack_from("<I", data, 0x3C)[0]
        if data[pe:pe + 4] != b"PE\0\0":
            raise ValueError("not a PE file: " + path)
        nsec = struct.unpack_from("<H", data, pe + 6)[0]
        optsz = struct.unpack_from("<H", data, pe + 20)[0]
        opt = pe + 24
        if struct.unpack_from("<H", data, opt)[0] != 0x10B:
            raise ValueError("not a 32-bit image: " + path)
        self.base = struct.unpack_from("<I", data, opt + 28)[0]
        size = struct.unpack_from("<I", data, opt + 56)[0]
        self.timestamp = struct.unpack_from("<I", data, pe + 8)[0]
        img = bytearray(size)
        self.sections = []   # (start, size, executable, readable)
        p = opt + optsz
        for _ in range(nsec):
            vsize, va, rsize, raw = struct.unpack_from("<IIII", data, p + 8)
            ch = struct.unpack_from("<I", data, p + 36)[0]
            n = min(rsize, vsize) if vsize else rsize
            img[va:va + n] = data[raw:raw + n]
            self.sections.append((va, vsize or rsize, bool(ch & 0x20000000), bool(ch & 0x40000000)))
            p += 40
        self.mem = bytes(img)

    def find(self, pattern, code):
        tokens = pattern.split()
        rx = re.compile(b"".join(b"." if t.startswith("?") else re.escape(bytes([int(t, 16)])) for t in tokens), re.S)
        hits = []
        for start, size, execute, read in self.sections:
            if (code and not execute) or not read:
                continue
            for m in rx.finditer(self.mem, start, start + size):
                if m.start() + len(tokens) <= start + size:
                    hits.append(m.start())
        return hits


def parse_header(path):
    text = open(path, encoding="utf-8").read()
    entry = re.compile(r'X\((\w+),\s*"([^"]+)",\s*"([^"]+)",\s*(-?\d+),\s*(SIG_CODE|SIG_DATA)\)')
    return [(m.group(1), m.group(2), m.group(3), int(m.group(4)), m.group(5)) for m in entry.finditer(text)]


def locate(roots, module):
    for root in roots:
        for sub in (MODULE_DIRS.get(module, "bin"), "bin", "portal2/bin", "."):
            path = os.path.join(root, sub, module)
            if os.path.isfile(path):
                return path
    return None


def main(argv):
    roots = argv[1:] or [GAME]
    sigs = parse_header(HEADER)
    if not sigs:
        print("no signatures found in", HEADER)
        return 2
    images, bad = {}, 0
    for name, module, pattern, offset, where in sigs:
        if module not in images:
            path = locate(roots, module)
            images[module] = Image(path) if path else None
            if path:
                print("%-20s %s (build %08X)" % (module, path, images[module].timestamp))
            else:
                print("%-20s NOT FOUND under %s" % (module, roots))
        img = images[module]
        if img is None:
            bad += 1
            continue
        hits = img.find(pattern, where == "SIG_CODE")
        if len(hits) == 1:
            print("  ok   %-24s %-18s RVA %#08x" % (name, module, hits[0] + offset))
        else:
            bad += 1
            print("  FAIL %-24s %-18s %d matches" % (name, module, len(hits)))
    print("%d of %d signatures match exactly once" % (len(sigs) - bad, len(sigs)))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

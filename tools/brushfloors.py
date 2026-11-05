"""Extract walkable top faces of brush ENTITIES (func_brush, func_door, func_movelinear ...) from the co-op BSPs.

VScript's TraceLine only sees world brushes, and an entity's bounding box is a poor stand-in for its shape (multi-piece
movers, wedge-shaped clip ramps). This reads the real collision brushes of each brush model, builds the polygons of
their near-horizontal top sides (in model space), and writes one VScript data file per map:

    mod/scripts/vscripts/solo/maps/<map>.nut
    ::SoloBrushFloorData <- { "*12": [ [nx, ny, nz, [x0, y0, z0, x1, y1, z1, ...]], ... ], ... }

At runtime entfloor.nut moves those polygons with the entity (origin + angles).

Usage: python tools/brushfloors.py [map ...]     (default: all co-op maps)
"""
import os
import struct
import sys
import lzma

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import chamber_scan as cs  # noqa: E402

GAME = r"C:/Program Files (x86)/Steam/steamapps/common/Portal 2"
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "mod", "scripts", "vscripts", "solo", "maps")

LUMP_PLANES, LUMP_NODES, LUMP_LEAFS, LUMP_MODELS, LUMP_LEAFBRUSHES, LUMP_BRUSHES, LUMP_BRUSHSIDES = 1, 5, 10, 14, 17, 18, 19

CONTENTS_SOLID, CONTENTS_WINDOW, CONTENTS_GRATE, CONTENTS_MOVEABLE, CONTENTS_PLAYERCLIP = 0x1, 0x2, 0x8, 0x4000, 0x10000
PLAYER_SOLID = CONTENTS_SOLID | CONTENTS_WINDOW | CONTENTS_GRATE | CONTENTS_MOVEABLE | CONTENTS_PLAYERCLIP

# brush entity classes a player can stand on
CLASSES = {"func_brush", "func_door", "func_door_rotating", "func_movelinear", "func_tracktrain", "func_rotating",
           "func_platrot", "func_physbox", "func_wall", "func_wall_toggle", "func_breakable", "func_button",
           "func_rot_button", "func_train", "func_water_analog"}

MIN_UP = 0.7     # |normal.z| for a walkable surface
EPS = 0.01


def read_lump(src, idx):
    head = src.read(0, 8 + 64 * 16)
    ofs, ln, ver, fourcc = struct.unpack_from("<iiii", head, 8 + idx * 16)
    data = src.read(ofs, ln)
    if data[:4] == b"LZMA":
        actual, lsize = struct.unpack_from("<II", data, 4)
        props = data[12:17]
        dec = lzma.LZMADecompressor(lzma.FORMAT_RAW, filters=[
            lzma._decode_filter_properties(lzma.FILTER_LZMA1, props)])
        data = dec.decompress(data[17:17 + lsize], actual)
    return data


def base_winding(n, d):
    """Huge square on plane n.p = d."""
    ax = max(range(3), key=lambda i: abs(n[i]))
    up = (0.0, 0.0, 1.0) if ax != 2 else (1.0, 0.0, 0.0)
    dot = sum(up[i] * n[i] for i in range(3))
    up = tuple(up[i] - n[i] * dot for i in range(3))
    ln = sum(c * c for c in up) ** 0.5
    up = tuple(c / ln for c in up)
    right = (up[1] * n[2] - up[2] * n[1], up[2] * n[0] - up[0] * n[2], up[0] * n[1] - up[1] * n[0])
    org = tuple(n[i] * d for i in range(3))
    s = 65536.0
    return [tuple(org[i] - right[i] * s + up[i] * s for i in range(3)),
            tuple(org[i] + right[i] * s + up[i] * s for i in range(3)),
            tuple(org[i] + right[i] * s - up[i] * s for i in range(3)),
            tuple(org[i] - right[i] * s - up[i] * s for i in range(3))]


def clip(w, n, d):
    """Keep the part of winding w behind plane (n.p <= d)."""
    out = []
    m = len(w)
    for i in range(m):
        p, q = w[i], w[(i + 1) % m]
        dp = sum(p[k] * n[k] for k in range(3)) - d
        dq = sum(q[k] * n[k] for k in range(3)) - d
        if dp <= EPS:
            out.append(p)
        if (dp < -EPS and dq > EPS) or (dp > EPS and dq < -EPS):
            t = dp / (dp - dq)
            out.append(tuple(p[k] + (q[k] - p[k]) * t for k in range(3)))
    return out


def area(w):
    a = [0.0, 0.0, 0.0]
    for i in range(1, len(w) - 1):
        u = [w[i][k] - w[0][k] for k in range(3)]
        v = [w[i + 1][k] - w[0][k] for k in range(3)]
        a[0] += u[1] * v[2] - u[2] * v[1]
        a[1] += u[2] * v[0] - u[0] * v[2]
        a[2] += u[0] * v[1] - u[1] * v[0]
    return 0.5 * sum(c * c for c in a) ** 0.5


def extract(src):
    planes = [struct.unpack_from("<4fi", d, 0)[:4] for d in chunks(read_lump(src, LUMP_PLANES), 20)]
    nodes = [struct.unpack_from("<3i", d, 0) for d in chunks(read_lump(src, LUMP_NODES), 32)]
    leafs = [struct.unpack_from("<i", d, 0)[0:1] + struct.unpack_from("<2H", d, 24) for d in chunks(read_lump(src, LUMP_LEAFS), 32)]
    leafbrushes = list(struct.unpack("<%dH" % (len(read_lump(src, LUMP_LEAFBRUSHES)) // 2), read_lump(src, LUMP_LEAFBRUSHES)))
    brushes = [struct.unpack_from("<3i", d, 0) for d in chunks(read_lump(src, LUMP_BRUSHES), 12)]
    sides = [struct.unpack_from("<Hhhbb", d, 0) for d in chunks(read_lump(src, LUMP_BRUSHSIDES), 8)]
    models = [struct.unpack_from("<9f3i", d, 0) for d in chunks(read_lump(src, LUMP_MODELS), 48)]
    ver, text = cs.read_entity_lump(src)
    ents = [cs.Ent(kv) for kv in cs.parse_entities(text)]

    def model_brushes(mi):
        head = models[mi][9]
        out, stack = set(), [head]
        while stack:
            n = stack.pop()
            if n < 0:
                leaf = leafs[-1 - n]
                first, num = leaf[1], leaf[2]
                out.update(leafbrushes[first:first + num])
            else:
                stack.extend(nodes[n][1:3])
        return sorted(out)

    result = {}
    for e in ents:
        if e.classname not in CLASSES:
            continue
        model = e.get("model")
        if not model.startswith("*") or model in result:
            continue
        if e.classname == "func_brush" and e.get("Solidity") == "1":   # never solid
            continue
        mi = int(model[1:])
        if mi <= 0 or mi >= len(models):
            continue
        faces = []
        for bi in model_brushes(mi):
            firstside, numsides, contents = brushes[bi]
            if not (contents & PLAYER_SOLID):
                continue
            bplanes = [planes[sides[s][0]] for s in range(firstside, firstside + numsides)]
            for s in range(firstside, firstside + numsides):
                pn, texinfo, disp, bevel, thin = sides[s]
                nx, ny, nz, dist = planes[pn]
                if nz < MIN_UP or bevel:
                    continue
                w = base_winding((nx, ny, nz), dist)
                for (ox, oy, oz, od) in bplanes:
                    if (ox, oy, oz, od) == (nx, ny, nz, dist):
                        continue
                    w = clip(w, (ox, oy, oz), od)
                    if len(w) < 3:
                        break
                if len(w) < 3 or area(w) < 64.0:   # smaller than 8x8
                    continue
                faces.append((nx, ny, nz, w))
        if faces:
            result[model] = faces
    return result


def chunks(data, size):
    return [data[i:i + size] for i in range(0, len(data) - size + 1, size)]


def write_nut(mapname, data):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, mapname + ".nut")
    lines = ["// Generated by tools/brushfloors.py - walkable top faces of brush entities (model space). Do not edit.",
             "::SoloBrushFloorData <- {"]
    for model in sorted(data, key=lambda m: int(m[1:])):
        fl = []
        for nx, ny, nz, w in data[model]:
            pts = ", ".join("%.1f, %.1f, %.1f" % p for p in w)
            fl.append("[%.4f, %.4f, %.4f, [%s]]" % (nx, ny, nz, pts))
        lines.append('\t["%s"] = [%s],' % (model, ", ".join(fl)))   # Squirrel 2: no "key": value syntax
    lines.append("}")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    return path


def main(argv):
    found, log = cs.discover(GAME)
    maps = argv or sorted(m for m in found if m.startswith("mp_coop_"))
    for m in maps:
        if m not in found:
            print("missing", m)
            continue
        data = extract(found[m][0])
        path = write_nut(m, data)
        print("%-32s %3d models %4d faces -> %s" % (m, len(data), sum(len(v) for v in data.values()), os.path.relpath(path)))


if __name__ == "__main__":
    main(sys.argv[1:])

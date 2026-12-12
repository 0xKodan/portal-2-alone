"""Extract walkable top faces of brush ENTITIES (func_brush, func_door, func_movelinear ...) from the co-op BSPs.

VScript's TraceLine only sees world brushes, and an entity's bounding box is a poor stand-in for its shape (multi-piece
movers, wedge-shaped clip ramps). This reads the real collision brushes of each brush model, builds the polygons of
their near-horizontal top sides (in model space), and writes one VScript data file per map:

    mod/scripts/vscripts/solo/maps/<map>.nut
    ::SoloBrushFloorData <- { "*12": [ [nx, ny, nz, [x0, y0, z0, x1, y1, z1, ...]], ... ], ... }

At runtime entfloor.nut moves those polygons with the entity (origin + angles).

Usage: python tools/brushfloors.py [map ...]     (default: all co-op maps)

plugin/solo_floors.h is a C++ copy that builds the same file for maps without one (Workshop maps) when solo play
starts. Change both together; tools/floorcheck.ps1 checks the copy against this one's files, byte for byte.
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
ROTATING = {"func_door_rotating", "func_rotating", "func_platrot", "func_rot_button"}   # keep all faces (see extract)
EPS = 0.01
WALL_CLIP_H = 40.0   # a world player clip this tall (flat top) is a wall, not something walked on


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

    # brushes switched on/off by the map's I/O (or starting disabled): their state is unknown at runtime, so they
    # are used as floors only, never as walls
    toggled = set()
    for e in ents:
        for (name, target, inp, param, delay, times) in e.outputs():
            if inp.lower() in ("enable", "disable", "toggle", "enablecollision", "disablecollision", "turnon", "turnoff"):
                toggled.add(target.lower())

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
        static = e.get("StartDisabled") != "1" and e.get("targetname").lower() not in toggled
        faces, solids = [], []
        lo, hi = [1e9] * 3, [-1e9] * 3
        for bi in model_brushes(mi):
            firstside, numsides, contents = brushes[bi]
            if not (contents & PLAYER_SOLID):
                continue
            bplanes = [planes[sides[s][0]] for s in range(firstside, firstside + numsides)]
            solids.append(bplanes)
            for s in range(firstside, firstside + numsides):
                pn, texinfo, disp, bevel, thin = sides[s]
                nx, ny, nz, dist = planes[pn]
                if bevel:
                    continue
                w = base_winding((nx, ny, nz), dist)
                for (ox, oy, oz, od) in bplanes:
                    # the same plane (also a near-duplicate: brushes carry bevel copies that differ by ~0.01, which
                    # would cut the real face away - the come_along stair ramp lost its lower slope that way)
                    if ox * nx + oy * ny + oz * nz > 0.9999 and abs(od - dist) < 0.1:
                        continue
                    w = clip(w, (ox, oy, oz), od)
                    if len(w) < 3:
                        break
                if len(w) < 3:
                    continue
                for p in w:
                    for k in range(3):
                        lo[k] = min(lo[k], p[k]); hi[k] = max(hi[k], p[k])
                # floors: up-facing, at least 8x8. Rotating movers keep every face: a panel that folds down flat
                # (hub stairs' floor flaps) has its walking face sideways in model space; the runtime picks the faces
                # that point up after the entity's rotation.
                if area(w) < 64.0 or (nz < MIN_UP and e.classname not in ROTATING):
                    continue
                faces.append((nx, ny, nz, w))
        if solids:
            result[model] = {"floors": faces, "solids": solids, "wall": static, "lo": lo, "hi": hi}
    # fizzlers that are always on (never toggled by the map's I/O, not starting disabled): crossing one must clear
    # that player's portals, and the mod makes sure it does
    cleansers = []
    for e in ents:
        if e.classname == "trigger_portal_cleanser" and e.get("model").startswith("*"):
            if e.get("StartDisabled") != "1" and e.get("targetname").lower() not in toggled:
                cleansers.append(e.get("model"))
    result["__cleansers"] = sorted(set(cleansers), key=lambda m: int(m[1:]))
    # fizzlers that start switched off: the runtime follows their Enable/Disable inputs from there
    off = [e.get("model") for e in ents if e.classname == "trigger_portal_cleanser" and e.get("model").startswith("*")
           and e.get("StartDisabled") == "1"]
    result["__cleansersoff"] = sorted(set(off), key=lambda m: int(m[1:]))
    # catapult triggers and where they throw a player: VScript cannot read a trigger_catapult's launchTarget, and a
    # portal's exit can drop a body into a catch trigger that hands it on to a faith plate (mp_coop_lobby_3's course
    # entrances). on: never switched by the map's I/O and not starting disabled (state known at runtime)
    cats = {}
    for e in ents:
        if e.classname == "trigger_catapult" and e.get("model").startswith("*") and e.get("launchTarget"):
            on = e.get("StartDisabled") != "1" and e.get("targetname").lower() not in toggled
            cats[e.get("model")] = (e.get("launchTarget"), on)
    result["__catapults"] = cats
    # world player-clip walls: brushes of the world model that block only players (railings' invisible collision,
    # mp_coop_bridge_catch). VScript's TraceLine does not hit them, so the bot planned along railings it could not
    # pass. Only upright blocks count: flat-topped, at least WALL_CLIP_H tall - low or sloped clips are ramps and step
    # fillers that are walked on.
    def world_solid(p):
        n = models[0][9]
        while n >= 0:
            pn, c0, c1 = nodes[n]
            nx, ny, nz, d = planes[pn]
            n = c0 if nx * p[0] + ny * p[1] + nz * p[2] - d >= 0 else c1
        leaf = leafs[-1 - n]
        if leaf[0] & CONTENTS_SOLID:
            return True
        # detail brushes (most floors) do not split the tree: test the leaf's brushes themselves
        for bi in leafbrushes[leaf[1]:leaf[1] + leaf[2]]:
            firstside, numsides, contents = brushes[bi]
            if not (contents & CONTENTS_SOLID):
                continue
            if all(planes[sides[s][0]][0] * p[0] + planes[sides[s][0]][1] * p[1] + planes[sides[s][0]][2] * p[2] <= planes[sides[s][0]][3]
                   for s in range(firstside, firstside + numsides)):
                return True
        return False

    # A clip whose top is flush with a world floor beside it fills a hole in that floor (mp_coop_lobby_3: the course-1
    # gap under the folding floor panels, a 64u block with its top at floor level). It is walked on, not a wall: as a
    # wall the whole gap was solid and the path stopped at its edge. Floor beside = solid just below the top and open
    # just above it, a little outside one of the sides (a wall beside it is solid above the top too).
    def flush_with_floor(lo, hi, top):
        for x, y in (((lo[0] + hi[0]) * 0.5, lo[1] - 4), ((lo[0] + hi[0]) * 0.5, hi[1] + 4),
                     (lo[0] - 4, (lo[1] + hi[1]) * 0.5), (hi[0] + 4, (lo[1] + hi[1]) * 0.5)):
            if world_solid((x, y, top - 2)) and not world_solid((x, y, top + 2)):
                return True
        return False

    cands = []
    for bi in model_brushes(0):
        firstside, numsides, contents = brushes[bi]
        if not (contents & CONTENTS_PLAYERCLIP) or contents & (CONTENTS_SOLID | CONTENTS_WINDOW | CONTENTS_GRATE):
            continue
        bplanes = [planes[sides[s][0]] for s in range(firstside, firstside + numsides)]
        top = bot = None
        sloped = False
        lo, hi = [None, None], [None, None]
        for (nx, ny, nz, d) in bplanes:
            if nz > 0.999: top = d if top is None else min(top, d)
            elif nz < -0.999: bot = -d if bot is None else max(bot, -d)
            elif nz > 0.05: sloped = True
            for k, c in ((0, nx), (1, ny)):
                if c > 0.999: hi[k] = d
                elif c < -0.999: lo[k] = -d
        if top is None or bot is None or sloped:
            continue
        boxed = None not in lo and None not in hi
        cands.append([bplanes, top, bot, lo, hi, boxed, boxed and flush_with_floor(lo, hi, top)])
    # (a thin one too: a Puzzle Maker grating or glass laid over goo is a 4u clip slab flush with the floor around
    # it, under a picture with no collision of its own - report 65). A grating of several tiles is several slabs, and
    # only those at its rim are flush with the floor: a thin slab level with a clip floor it shares a side with is
    # one too (report 67: a ping aimed down the middle of the grating went through it into the goo).
    def side_by_side(a, b):
        ox = min(a[4][0], b[4][0]) - max(a[3][0], b[3][0])
        oy = min(a[4][1], b[4][1]) - max(a[3][1], b[3][1])
        return ox >= -0.5 and oy >= -0.5 and (ox > 1.0 or oy > 1.0)
    grown = True
    while grown:
        grown = False
        for c in cands:
            if c[6] or not c[5] or c[1] - c[2] >= WALL_CLIP_H:
                continue
            if any(o[6] and abs(o[1] - c[1]) < 0.5 and side_by_side(o, c) for o in cands):
                c[6] = True
                grown = True
    clips, clip_floors = [], []
    for bplanes, top, bot, lo, hi, boxed, floor in cands:
        if floor:
            # its top face (the top plane cut by the other sides) is a floor instead
            w = base_winding((0.0, 0.0, 1.0), top)
            for (ox, oy, oz, od) in bplanes:
                if oz > 0.999:
                    continue
                w = clip(w, (ox, oy, oz), od)
                if len(w) < 3:
                    break
            if len(w) >= 3 and area(w) >= 64.0:
                clip_floors.append(w)
            continue
        if top - bot < WALL_CLIP_H:
            continue
        clips.append(bplanes)
    result["__clips"] = clips
    result["__clipfloors"] = clip_floors
    result["__statics"] = static_walls(src)
    return result


# ---------------------------------------------------------------- solid static props (railings)
# VScript's TraceLine does not hit static props either. Railings (props_bts/handrail_*, props_underground/railing_*,
# the rails built into walkway models) are thin upright slabs in their .phy: the planner walked right past a handrail's
# end, the body (half width 16) caught on it 13.8u off the centre and stopped (mp_coop_start). Every convex piece of a
# solid static prop that is thin across and tall is a wall: its box (model space, grown across by STATIC_PAD) becomes a
# world-space convex brush next to the clip walls. Bulkier pieces are left out - their boxes would cover the air above
# ramps and walkways.
LUMP_GAME = 35
STATIC_THIN = 12.0    # a piece at most this thick in one horizontal axis...
STATIC_TALL = 24.0    # ...and at least this tall is an upright slab
STATIC_PAD = 5.0      # grown sideways: the path's narrow check keeps the centre SOLO_HALF - 2 = 11u off, the body is 16
_VPKS = None
_PHY = {}


def _vpks():
    global _VPKS
    if _VPKS is None:
        _VPKS = []
        for r in ("portal2_dlc2", "portal2_dlc1", "portal2"):
            p = os.path.join(GAME, r, "pak01_dir.vpk")
            if os.path.isfile(p):
                _VPKS.append(cs.Vpk(p))
    return _VPKS


def _read_game_file(name):
    name = name.lower().replace("\\", "/")
    for r in ("portal2_dlc2", "portal2_dlc1", "portal2"):
        p = os.path.join(GAME, r, name)
        if os.path.isfile(p):
            with open(p, "rb") as f:
                return f.read()
    for v in _vpks():
        e = v.entries.get(name)
        if e:
            s = cs.Source("vpk", v.dir_path, e, v)
            return s.read(0, s.size())
    return None


def phy_pieces(model):
    """Model-space boxes (lo, hi) of the convex pieces of a model's collision (.phy), or [] when there is none."""
    if model in _PHY:
        return _PHY[model]
    out = []
    d = _read_game_file(model[:-4] + ".phy") if model.lower().endswith(".mdl") else None
    try:
        if d is not None:
            hsize, _, nsolid, _ = struct.unpack_from("<iiii", d, 0)
            p = hsize
            for _ in range(nsolid):
                ssize, = struct.unpack_from("<i", d, p)
                base = p + 4
                p = base + ssize
                if d[base:base + 4] != b"VPHY":
                    out = []
                    break
                surf = base + 28                       # IVP compact surface
                root, = struct.unpack_from("<i", d, surf + 32)
                stack, ledges = [surf + root], []
                while stack:                           # ledge tree: leaves point at the convex pieces
                    nd = stack.pop()
                    right, lofs = struct.unpack_from("<ii", d, nd)
                    if right == 0:
                        ledges.append(nd + lofs)
                    else:
                        stack += [nd + 28, nd + right]
                for q in ledges:
                    pofs, _, _, ntri = struct.unpack_from("<iiIh", d, q)
                    idx = set()
                    for t in range(ntri):
                        for k in range(3):
                            idx.add(struct.unpack_from("<I", d, q + 16 + t * 16 + 4 + k * 4)[0] & 0xFFFF)
                    # IVP points: metres, y down -> inches (x, z, -y)
                    pts = [struct.unpack_from("<3f", d, q + pofs + i * 16) for i in sorted(idx)]
                    pts = [(x / 0.0254, z / 0.0254, -y / 0.0254) for (x, y, z) in pts]
                    if pts:
                        out.append(([min(c[i] for c in pts) for i in range(3)], [max(c[i] for c in pts) for i in range(3)]))
    except struct.error:
        out = []
    _PHY[model] = out
    return out


def static_props(src):
    """(model, origin, angles, solid) of every static prop in the BSP."""
    head = src.read(0, 8 + 64 * 16)
    ofs, ln, _, _ = struct.unpack_from("<iiii", head, 8 + LUMP_GAME * 16)
    gl = src.read(ofs, ln)
    n, = struct.unpack_from("<i", gl, 0)
    for i in range(n):
        gid, _, ver, gofs, glen = struct.unpack_from("<4sHHii", gl, 4 + i * 16)
        if gid[::-1] != b"sprp":
            continue
        d = src.read(gofs, glen)
        if d[:4] == b"LZMA":
            actual, lsize = struct.unpack_from("<II", d, 4)
            dec = lzma.LZMADecompressor(lzma.FORMAT_RAW, filters=[
                lzma._decode_filter_properties(lzma.FILTER_LZMA1, d[12:17])])
            d = dec.decompress(d[17:17 + lsize], actual)
        p = 0
        nd, = struct.unpack_from("<i", d, p); p += 4
        names = [d[p + k * 128:p + (k + 1) * 128].split(b"\0")[0].decode("utf-8", "replace") for k in range(nd)]
        p += 128 * nd
        nl, = struct.unpack_from("<i", d, p); p += 4 + 2 * nl
        npr, = struct.unpack_from("<i", d, p); p += 4
        if npr <= 0:
            return
        size = (len(d) - p) // npr
        for k in range(npr):
            q = p + k * size
            o = struct.unpack_from("<3f", d, q)
            a = struct.unpack_from("<3f", d, q + 12)
            mi, = struct.unpack_from("<H", d, q + 24)
            yield names[mi], o, a, d[q + 30]


def angle_axes(a):
    """Source angles (pitch, yaw, roll) -> forward, left, up."""
    import math
    sp, cp = math.sin(math.radians(a[0])), math.cos(math.radians(a[0]))
    sy, cy = math.sin(math.radians(a[1])), math.cos(math.radians(a[1]))
    sr, cr = math.sin(math.radians(a[2])), math.cos(math.radians(a[2]))
    f = (cp * cy, cp * sy, -sp)
    right = (-sr * sp * cy + cr * sy, -sr * sp * sy - cr * cy, -sr * cp)
    u = (cr * sp * cy + sr * sy, cr * sp * sy - sr * cy, cr * cp)
    return f, tuple(-c for c in right), u


def static_walls(src):
    out = []
    for model, o, a, solid in static_props(src):
        if solid != 6:          # 6 = vphysics (.phy); 0 = not solid
            continue
        f, l, u = angle_axes(a)
        if u[2] < 0.95:         # tilted: the slab's box would no longer stand upright
            continue
        for lo, hi in phy_pieces(model):
            ex = [hi[i] - lo[i] for i in range(3)]
            if min(ex[0], ex[1]) > STATIC_THIN or ex[2] < STATIC_TALL:
                continue
            lo = [lo[0] - STATIC_PAD, lo[1] - STATIC_PAD, lo[2]]
            hi = [hi[0] + STATIC_PAD, hi[1] + STATIC_PAD, hi[2]]
            dot = lambda n, c: n[0] * c[0] + n[1] * c[1] + n[2] * c[2]
            planes = []
            for ax, k in ((f, 0), (l, 1), (u, 2)):
                planes.append((ax[0], ax[1], ax[2], dot(ax, o) + hi[k]))
                planes.append((-ax[0], -ax[1], -ax[2], -(dot(ax, o) + lo[k])))
            # axial bounds as well (entfloor.nut indexes the brush by its axial planes; a slanted one would get none)
            corners = [tuple(o[i] + f[i] * x + l[i] * y + u[i] * z for i in range(3))
                       for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])]
            for i in range(3):
                n = [0.0, 0.0, 0.0]
                n[i] = 1.0
                if not any(abs(pl[i] - 1.0) < 1e-4 for pl in planes):
                    planes.append((n[0], n[1], n[2], max(c[i] for c in corners)))
                n[i] = -1.0
                if not any(abs(pl[i] + 1.0) < 1e-4 for pl in planes):
                    planes.append((n[0], n[1], n[2], -min(c[i] for c in corners)))
            # tidy -0.0 / near-axial noise so axial planes are recognised as such
            planes = [tuple(0.0 if abs(c) < 1e-5 else (round(c) if abs(abs(c) - 1.0) < 1e-5 else c) for c in pl[:3]) + (pl[3],)
                      for pl in planes]
            out.append(planes)
    return out


def chunks(data, size):
    return [data[i:i + size] for i in range(0, len(data) - size + 1, size)]


def write_nut(mapname, data):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, mapname + ".nut")
    lines = ["// Generated by tools/brushfloors.py - collision of brush entities (model space). Do not edit.",
             "// floors: [nx, ny, nz, [polygon xyz...]]   solids: convex brushes [nx, ny, nz, d, ...] (inside: n.p <= d)",
             "// wall: false when the map switches the brush on/off (state unknown) -> floor only",
             "::SoloBrushFloorData <- {"]
    cleansers = data.pop("__cleansers", [])
    cleansers_off = data.pop("__cleansersoff", [])
    clips = data.pop("__clips", [])
    clip_floors = data.pop("__clipfloors", [])
    statics = data.pop("__statics", [])
    catapults = data.pop("__catapults", {})
    for model in sorted(data, key=lambda m: int(m[1:])):
        d = data[model]
        fl = []
        for nx, ny, nz, w in d["floors"]:
            pts = ", ".join("%.1f, %.1f, %.1f" % p for p in w)
            fl.append("[%.4f, %.4f, %.4f, [%s]]" % (nx, ny, nz, pts))
        so = []
        for bp in d["solids"]:
            so.append("[" + ", ".join("%.4f, %.4f, %.4f, %.2f" % pl for pl in bp) + "]")
        lines.append('	["%s"] = { wall = %s, lo = Vector(%.1f, %.1f, %.1f), hi = Vector(%.1f, %.1f, %.1f), floors = [%s], solids = [%s] },' % (
            model, "true" if d["wall"] else "false", d["lo"][0], d["lo"][1], d["lo"][2], d["hi"][0], d["hi"][1], d["hi"][2],
            ", ".join(fl), ", ".join(so)))   # Squirrel 2: no "key": value syntax
    lines.append("}")
    lines.append("// always-on fizzlers (trigger_portal_cleanser models)")
    lines.append("::SoloStaticCleansers <- [%s]" % ", ".join('"%s"' % m for m in cleansers))
    lines.append("// fizzlers that start switched off (trigger_portal_cleanser models)")
    lines.append("::SoloStartOffCleansers <- [%s]" % ", ".join('"%s"' % m for m in cleansers_off))
    lines.append("// world player-clip walls (convex brushes, world space): TraceLine does not see them")
    lines.append("::SoloWorldClips <- [%s]" % ", ".join(
        "[" + ", ".join("%.4f, %.4f, %.4f, %.2f" % pl for pl in bp) + "]" for bp in clips))
    lines.append("// world player clips that fill a hole in a floor (top flush with the floor beside): their top faces, world space")
    lines.append("::SoloWorldClipFloors <- [%s]" % ", ".join(
        "[" + ", ".join("%.1f, %.1f, %.1f" % p for p in w) + "]" for w in clip_floors))
    lines.append("// thin upright pieces of solid static props (railings), grown sideways (convex brushes, world space)")
    lines.append("::SoloStaticSolids <- [%s]" % ", ".join(
        "[" + ", ".join("%.4f, %.4f, %.4f, %.2f" % pl for pl in bp) + "]" for bp in statics))
    lines.append("// catapult triggers with a launch target (trigger_catapult models): target name, on = always on")
    lines.append("::SoloCatapultData <- {%s}" % ", ".join(
        '["%s"] = { target = "%s", on = %s }' % (m, t.replace('"', ''), "true" if on else "false")
        for m, (t, on) in sorted(catapults.items(), key=lambda kv: int(kv[0][1:]))))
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
        ncl = len(data.get("__cleansers", []))
        nclip = len(data.get("__clips", []))
        nclipf = len(data.get("__clipfloors", []))
        nstat = len(data.get("__statics", []))
        path = write_nut(m, data)
        print("%-32s %3d models %4d floors %4d solids %3d walls" % (m, len(data), sum(len(v["floors"]) for v in data.values()),
              sum(len(v["solids"]) for v in data.values()), sum(1 for v in data.values() if v["wall"])) + "  %d static fizzlers  %d clip walls  %d clip floors  %d prop walls" % (ncl, nclip, nclipf, nstat))


if __name__ == "__main__":
    main(sys.argv[1:])

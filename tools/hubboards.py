#!/usr/bin/env python3
"""Hub course boards that follow the MOD's progress (not the save file).

The hub's course signs (vgui_screen panel_1..panel_5, panel "mp_hub_screen_branch_N") draw their state icon and
level bar in game code from the save file. The mod keeps the original screen (same panel class, so the course
number and name are drawn exactly as in the game) and adds opaque overlays on top: a state icon (lock / open /
done) and the level cells for the mod's progress. One screen per course and progress state; progress.nut
switches each panel's panelname at runtime.

  python -I tools/hubboards.py   -> mod/scripts/vgui_screens.txt (Valve's newest copy + ours), mod/scripts/screens/solo_hub_*.res
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import chamber_scan as cs   # noqa: E402

GAME = r"C:\Program Files (x86)\Steam\steamapps\common\Portal 2"
REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(REPO, "mod", "scripts")
LEVELS = [6, 8, 8, 9, 8, 9]       # chambers per course 1..6
HUB_COURSES = range(1, 6)         # hub signs panel_1..5 (Art Therapy has none)
SEL_COURSES = range(1, 7)         # level select screens track1..6
BLUE, ORANGE, EMPTY = "36 152 214 255", "222 137 40 255", "70 74 78 255"


def vpk_file(rel):
    for sub in ["update", "portal2_dlc2", "portal2_dlc1", "portal2"]:
        p = os.path.join(GAME, sub, "pak01_dir.vpk")
        if not os.path.exists(p):
            continue
        v = cs.Vpk(p)
        e = v.entries.get(rel)
        if not e:
            continue
        data = e.preload
        if e.length:
            ap = p if e.archive_index == 0x7fff else v.archive_path(e.archive_index)
            off = e.offset + (e.data_base if e.archive_index == 0x7fff else 0)
            with open(ap, "rb") as f:
                f.seek(off)
                data += f.read(e.length)
        return data.decode("utf-8", errors="replace").replace("\r\n", "\n")
    raise FileNotFoundError(rel)


def block(name, body):
    return '\t"%s"\n\t{\n%s\t}\n' % (name, "".join('\t\t"%s"\t"%s"\n' % kv for kv in body))


def overlays(course, done, medals=False):
    """done = None: course locked; else number of finished chambers"""
    n = LEVELS[course - 1]
    parts = []
    # state icon on an opaque tile (hides the game's own icon underneath)
    parts.append(block("SoloIconBg", [("ControlName", "MaterialImage"), ("xpos", "-1"), ("ypos", "-1"), ("zpos", "20"),
                                      ("wide", "96"), ("tall", "96"), ("visible", "1"),
                                      ("material", "vgui/screens/vgui_signage_blank_bg")]))
    icon = "screens/vgui_levelselect_icon_lock" if done is None else (
        "screens/vgui_levelselect_icon_both" if done >= n else "screens/vgui_levelselect_icon_unlock")
    parts.append(block("SoloIcon", [("ControlName", "ImagePanel"), ("xpos", "-2"), ("ypos", "-2"), ("zpos", "21"),
                                    ("wide", "98"), ("tall", "98"), ("visible", "1"), ("scaleImage", "1"), ("image", icon)]))
    # level bar: an opaque white field over the game's bar, then one cell per chamber (blue top / orange bottom)
    parts.append(block("SoloBarBg", [("ControlName", "MaterialImage"), ("xpos", "96"), ("ypos", "0"), ("zpos", "20"),
                                     ("wide", "384"), ("tall", "94"), ("visible", "1"), ("material", "vgui/white")]))
    if done is not None:
        gap, x0, x1, y0, y1 = 3, 104, 472, 8, 86
        w = (x1 - x0 - gap * (n - 1)) // n
        hh = (y1 - y0 - gap) // 2
        for i in range(n):
            x = x0 + i * (w + gap)
            top, bottom = (BLUE, ORANGE) if i < done else (EMPTY, EMPTY)
            for half, col, y in [("T", top, y0), ("B", bottom, y0 + hh + gap)]:
                parts.append(block("SoloCell%d%s" % (i, half), [("ControlName", "Panel"), ("xpos", str(x)), ("ypos", str(y)),
                                                                ("zpos", "21"), ("wide", str(w)), ("tall", str(hh)),
                                                                ("visible", "1"), ("paintbackground", "1"),
                                                                ("bgcolor_override", col)]))
            if medals and i < done:   # the level's swap medal on the cell ({i}: filled in by the plugin)
                m = min(w - 4, 40)
                parts.append(block("SoloMedal%d" % i, [("ControlName", "MaterialImage"), ("xpos", str(x + (w - m) // 2)),
                                                       ("ypos", str(y0 + (y1 - y0 - m) // 2)), ("zpos", "22"), ("wide", str(m)),
                                                       ("tall", str(m)), ("visible", "1"), ("material", "{%d}" % i)]))
    return "".join(parts)


# ---- course-room level select screens (track<N>-vgui_screen_name, panel "mp_select_screen_branch_N", 854x534) ----
# Geometry measured from the game's own drawing (tests/dbg_selscreen.nut, dbg_selmeasure.nut): cells from x 36, gap 6.4, see sel_overlays;
# blue row y 378-416, orange row y 426-464; the selected level has a black line above (y 366-371) and a black
# block below (y 470-534). The big icon (15,210 150x150) shows the selected level's state.
SEL_BLUE, SEL_ORANGE = "43 167 215 255", "213 144 27 255"
SEL_CURRENT, SEL_LOCKED = "158 162 165 255", "72 75 78 255"
LOCK_TINT = "150 150 150 255"   # darkens the lock image


def sel_overlays(course, done, medals=False):
    """Per progress state, not per selection: the game keeps drawing the selection marker (black line above / block
    below the selected level, sliding between levels) and the number. The mod covers the game's cells and state icon
    with cut-outs of the screen's own background and draws the cells: finished blue/orange, the current level (first
    unfinished) grey, later levels darker grey with a lock. The state icon is a separate little screen
    (solo_selicon_*), switched on its own so this one is never rebuilt when the selection moves."""
    n = LEVELS[course - 1]
    parts = []
    for nm, r, img in [("SoloBgCells", CELLS_RECT, "solo/selbg_cells"), ("SoloBgIcon", ICON_RECT, "solo/selbg_icon")]:
        parts.append(block(nm, [("ControlName", "ImagePanel"), ("xpos", str(r[0])), ("ypos", str(r[1])), ("zpos", "20"),
                                ("wide", str(r[2] - r[0])), ("tall", str(r[3] - r[1])), ("visible", "1"), ("scaleImage", "1"),
                                ("image", img)]))
    # the game's cells (= its black marker line and thin underline): from x 36 with gaps of 6.4 at fractional widths,
    # ending at a count-dependent x (6 levels 810, 8 levels 806, 9 levels 804) - measured on close-ups of courses 1/3/4
    # (tests/dbg_selmeasure.nut), every measured edge within 0.3 units
    gap, x0, end = 6.4, 36.0, {6: 810.0, 8: 806.0, 9: 804.0}[n]
    wf = (end - x0 - gap * (n - 1)) / n
    for i in range(n):
        x = int(round(x0 + i * (wf + gap)))
        w = int(round(x0 + i * (wf + gap) + wf)) - x
        if i < done:
            cols, lock = (SEL_BLUE, SEL_ORANGE), False
        elif i == done:
            cols, lock = (SEL_CURRENT, SEL_CURRENT), False
        else:
            cols, lock = (SEL_LOCKED, SEL_LOCKED), True
        for half, col, y in [("T", cols[0], 378), ("B", cols[1], 426)]:
            parts.append(block("SoloCell%d%s" % (i, half), [("ControlName", "Panel"), ("xpos", str(x)), ("ypos", str(y)), ("zpos", "21"),
                                                            ("wide", str(w)), ("tall", "38"), ("visible", "1"),
                                                            ("paintbackground", "1"), ("bgcolor_override", col)]))
            if medals and i < done and half == "T":   # the level's swap medal over both halves ({i}: by the plugin)
                m = 62
                parts.append(block("SoloMedal%d" % i, [("ControlName", "MaterialImage"), ("xpos", str(x + (w - m) // 2)),
                                                       ("ypos", str(421 - m // 2)), ("zpos", "23"), ("wide", str(m)),
                                                       ("tall", str(m)), ("visible", "1"), ("material", "{%d}" % i)]))
            if lock:
                parts.append(block("SoloLock%d%s" % (i, half), [("ControlName", "ImagePanel"), ("xpos", str(x + w // 2 - 15)),
                                                                ("ypos", str(y + 4)), ("zpos", "22"), ("wide", "30"), ("tall", "30"),
                                                                ("visible", "1"), ("scaleImage", "1"), ("drawcolor", LOCK_TINT),
                                                                ("image", "screens/vgui_levelselect_icon_lock")]))
    return "".join(parts)


def selicon_res(both):
    body = ""
    if both:
        # the screen itself paints opaque black: lay the select screen's own background (the cut-out of ICON_RECT,
        # 12,206 156x156; this screen sits at 15,210) under the icon so only the icon shows
        body += block("Bg", [("ControlName", "ImagePanel"), ("xpos", str(ICON_RECT[0] - 15)), ("ypos", str(ICON_RECT[1] - 210)),
                             ("wide", str(ICON_RECT[2] - ICON_RECT[0])), ("tall", str(ICON_RECT[3] - ICON_RECT[1])),
                             ("visible", "1"), ("scaleImage", "1"), ("image", "solo/selbg_icon")])
        body += block("Icon", [("ControlName", "ImagePanel"), ("xpos", "0"), ("ypos", "0"), ("wide", "150"), ("tall", "150"),
                              ("visible", "1"), ("scaleImage", "1"), ("image", "screens/vgui_levelselect_icon_both")])
    return '"solo_selicon"' + chr(10) + '{' + chr(10) + body + '}' + chr(10)


def selbadge_res(have):
    """the selected level's no-swap badge (solo_selbadge_yes) or its dashed outline (solo_selbadge_no) on the select
    screen's own background cut-out (a vgui_screen paints opaque black)"""
    w, h = BADGE_RECT[2] - BADGE_RECT[0], BADGE_RECT[3] - BADGE_RECT[1]
    body = block("Bg", [("ControlName", "ImagePanel"), ("xpos", "0"), ("ypos", "0"), ("wide", str(w)), ("tall", str(h)),
                        ("visible", "1"), ("scaleImage", "1"), ("image", "solo/selbg_badge")])
    body += block("Badge", [("ControlName", "ImagePanel"), ("xpos", "0"), ("ypos", "0"), ("wide", str(w)), ("tall", str(h)),
                           ("visible", "1"), ("scaleImage", "1"), ("image", "solo/selbadge_" + ("yes" if have else "no"))])
    return '"solo_selbadge"' + chr(10) + '{' + chr(10) + body + '}' + chr(10)


def write_badge_pictures():
    """selbadge_yes: the HUD badge (tools/assets/noswap_badge.png) with its translucent disc made solid for the light
    screen; selbadge_no: a dashed outline in dark grey where the badge's ring is"""
    import math
    from PIL import Image, ImageDraw
    outdir = os.path.join(REPO, "mod", "materials", "vgui", "solo")
    src = Image.open(os.path.join(REPO, "tools", "assets", "noswap_badge.png")).convert("RGBA").resize((256, 256), Image.LANCZOS)
    a = src.getchannel("A").point(lambda v: 255 if v > 120 else int(v * 255 / 120))
    yes = src.copy()
    yes.putalpha(a)
    K = 4
    S = 256 * K
    no = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(no)
    r, lw, col = S * 0.47, S * 0.035, (70, 74, 80, 255)
    for i in range(20):
        a0 = i * 18 - 90
        d.arc([S / 2 - r - lw / 2, S / 2 - r - lw / 2, S / 2 + r + lw / 2, S / 2 + r + lw / 2], a0, a0 + 18 * 0.55, fill=col, width=int(lw))
        for aa in (a0, a0 + 18 * 0.55):
            cx, cy = S / 2 + math.cos(math.radians(aa)) * r, S / 2 + math.sin(math.radians(aa)) * r
            d.ellipse([cx - lw / 2, cy - lw / 2, cx + lw / 2, cy + lw / 2], fill=col)
    no = no.resize((256, 256), Image.LANCZOS)
    for name, im in (("selbadge_yes", yes), ("selbadge_no", no)):
        write_vtf_rgba(im, os.path.join(outdir, name + ".vtf"))
        vmt = ['UnlitGeneric', '{', '	$basetexture "vgui/solo/%s"' % name, '	$vertexcolor 1', '	$vertexalpha 1',
               '	$translucent 1', '	$ignorez 1', '}', '']
        with open(os.path.join(outdir, name + ".vmt"), "w", newline="") as f:
            f.write(chr(10).join(vmt))


# ---- background cut-outs: the select screen's background texture (512x512) is stretched over the 854x534 screen ----
CUTOUT_GAIN = 0.80
CELLS_RECT = (0, 373, 854, 469)    # x0 y0 x1 y1 in screen units: the cell rows, between the marker line and block
ICON_RECT = (12, 206, 168, 362)
# the selected level's no-swap badge, right of the state icon: 96 wide, 106 tall (the 854x534 screen is stretched
# over 62x35 world units - a unit is 0.073 wide but 0.066 tall - so this is a square on the screen). It overlaps the
# icon screen's empty right edge (the chevrons end near x 145) and sits in front of it (progress.nut SoloSelBadge)
BADGE_RECT = (146, 229, 242, 335)


def vtf_image(rel):
    import io, struct
    from PIL import Image
    p = os.path.join(GAME, "portal2", "pak01_dir.vpk")
    v = cs.Vpk(p)
    e = v.entries[rel]
    d = e.preload
    if e.length:
        ap = p if e.archive_index == 0x7fff else v.archive_path(e.archive_index)
        off = e.offset + (e.data_base if e.archive_index == 0x7fff else 0)
        with open(ap, "rb") as f:
            f.seek(off)
            d += f.read(e.length)
    w, h = struct.unpack_from("<HH", d, 16)
    fmt = struct.unpack_from("<i", d, 52)[0]
    assert fmt in (13, 15), fmt
    bs = 8 if fmt == 13 else 16
    size = max(1, (w + 3) // 4) * max(1, (h + 3) // 4) * bs          # the largest mip is stored last
    dds = (b"DDS " + struct.pack("<7I", 124, 0x1007, h, w, size, 0, 1) + bytes(44) +
           struct.pack("<2I4s5I", 32, 4, b"DXT1" if fmt == 13 else b"DXT5", 0, 0, 0, 0, 0) + struct.pack("<5I", 0x1000, 0, 0, 0, 0))
    return Image.open(io.BytesIO(dds + d[len(d) - size:])).convert("RGBA")


def write_vtf_rgba(img, path):
    """uncompressed RGBA8888 VTF 7.2, one mip, no low-res image, with alpha"""
    import struct
    w, h = img.size
    hdr = struct.pack("<4s2IIHHIHH4x3f4xfiBiBBH", b"VTF" + bytes(1), 7, 2, 80, w, h, 0x4 | 0x8 | 0x100 | 0x200 | 0x2000,
                      1, 0, 0.5, 0.5, 0.5, 1.0, 0, 1, -1, 0, 0, 1)
    with open(path, "wb") as f:
        f.write(hdr + bytes(80 - len(hdr)) + img.convert("RGBA").tobytes())


def write_bg_cutouts():
    from PIL import Image
    bg = vtf_image("materials/vgui/screens/vgui_coop_level_select_bg.vtf")
    sx, sy = bg.size[0] / 854.0, bg.size[1] / 534.0
    outdir = os.path.join(REPO, "mod", "materials", "vgui", "solo")
    os.makedirs(outdir, exist_ok=True)
    for name, r, size in [("selbg_cells", CELLS_RECT, (512, 64)), ("selbg_icon", ICON_RECT, (128, 128)),
                          ("selbg_badge", BADGE_RECT, (128, 128))]:
        crop = bg.crop((int(r[0] * sx), int(r[1] * sy), int(r[2] * sx + 0.999), int(r[3] * sy + 0.999))).resize(size, Image.LANCZOS)
        # our uncompressed texture comes out brighter on the screen than the game's own: match it (measured)
        crop = crop.point(lambda v: int(v * CUTOUT_GAIN))
        write_vtf_rgba(crop, os.path.join(outdir, name + ".vtf"))
        vmt = ['UnlitGeneric', '{', '	$basetexture "vgui/solo/%s"' % name, '	$vertexcolor 1', '	$vertexalpha 1',
               '	$ignorez 1', '}', '']
        with open(os.path.join(outdir, name + ".vmt"), "w", newline="") as f:
            f.write(chr(10).join(vmt))


def sel_names():
    for c in SEL_COURSES:
        for d in range(LEVELS[c - 1] + 1):
            yield c, d, "solo_sel_b%d_d%d" % (c, d)


def names():
    for c in HUB_COURSES:
        yield c, None, "solo_hub_b%d_L" % c
        for d in range(LEVELS[c - 1] + 1):
            yield c, d, "solo_hub_b%d_%d" % (c, d)


def main():
    os.makedirs(os.path.join(OUT, "screens"), exist_ok=True)
    entries = []
    for c, d, nm in names():
        orig = vpk_file("scripts/screens/mp_hub_screen_branch_%d.res" % c).rstrip()
        assert orig.endswith("}")
        res = orig[:-1].rstrip() + "\n\n\t// ---- solo co-op mod overlays (tools/hubboards.py) ----\n" + overlays(c, d) + "}\n"
        with open(os.path.join(OUT, "screens", nm + ".res"), "w", encoding="utf-8", newline="\n") as f:
            f.write(res)
        # same panel class as the original sign: it draws the course number and name with the game's fonts
        entries.append('\t"%s"\n\t{\n\t\t"type"\t\t"mp_hub_screen_branch_%d"\n\t\t"pixelswide"\t480\n\t\t"pixelshigh"\t192\n'
                       '\t\t"acceptsinput"  0\n\t\t"resfile"\t"scripts/screens/%s.res"\n\t}\n' % (nm, c, nm))
    NL, TB = chr(10), chr(9)
    def entry(nm, typ, w, h):
        return (TB + '"%s"' + NL + TB + '{' + NL + TB*2 + '"type"' + TB*2 + '"%s"' + NL + TB*2 + '"pixelswide"' + TB + '%d' + NL +
                TB*2 + '"pixelshigh"' + TB + '%d' + NL + TB*2 + '"acceptsinput"  0' + NL + TB*2 + '"resfile"' + TB +
                '"scripts/screens/%s.res"' + NL + TB + '}' + NL) % (nm, typ, w, h, nm)
    for c, d, nm in sel_names():
        orig = vpk_file("scripts/screens/mp_select_screen_branch_%d.res" % c).rstrip()
        assert orig.endswith("}")
        res = orig[:-1].rstrip() + NL + NL + TB + "// ---- solo co-op mod overlays (tools/hubboards.py) ----" + NL + sel_overlays(c, d) + "}" + NL
        with open(os.path.join(OUT, "screens", nm + ".res"), "w", encoding="utf-8", newline=NL) as f:
            f.write(res)
        entries.append(entry(nm, "mp_select_screen_branch_%d" % c, 854, 534))
    # (the medal versions - templates the plugin filled in, solo_hub[mt]_* / solo_sel[mt]_* - are gone with the medals:
    # the no-swap badge of the selected level shows on its own little screen, solo_selbadge_*)
    for f in os.listdir(os.path.join(OUT, "screens")):
        if f.startswith(("solo_hubm_", "solo_selm_", "solo_hubt_", "solo_selt_")):
            os.remove(os.path.join(OUT, "screens", f))
    for both in (True, False):
        nm = "solo_selicon_" + ("both" if both else "none")
        with open(os.path.join(OUT, "screens", nm + ".res"), "w", encoding="utf-8", newline=NL) as f:
            f.write(selicon_res(both))
        entries.append(entry(nm, "vgui_screen_panel", 150, 150))
    for have in (True, False):
        nm = "solo_selbadge_" + ("yes" if have else "no")
        with open(os.path.join(OUT, "screens", nm + ".res"), "w", encoding="utf-8", newline=NL) as f:
            f.write(selbadge_res(have))
        entries.append(entry(nm, "vgui_screen_panel", BADGE_RECT[2] - BADGE_RECT[0], BADGE_RECT[3] - BADGE_RECT[1]))
    src = None
    for sub in ["portal2_dlc2", "portal2_dlc1", "portal2"]:
        p = os.path.join(GAME, sub, "scripts", "vgui_screens.txt")
        if os.path.exists(p):
            src = p
            break
    text = open(src, encoding="utf-8", errors="replace").read().replace("\r\n", "\n").rstrip()
    assert text.endswith("}")
    text = text[:-1].rstrip() + "\n\n\t// ---- solo co-op mod: hub course boards (tools/hubboards.py) ----\n" + "".join(entries) + "}\n"
    with open(os.path.join(OUT, "vgui_screens.txt"), "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    write_bg_cutouts()
    write_badge_pictures()
    print("wrote %d boards + vgui_screens.txt (from %s) + background cut-outs" % (len(entries), src))
    # the swap result screens live in the same vgui_screens.txt
    import importlib.util
    spec = importlib.util.spec_from_file_location("statsscreens", os.path.join(os.path.dirname(os.path.abspath(__file__)), "statsscreens.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    mod.main()


if __name__ == "__main__":
    main()

"""Swap result screen for the exit room: a static sign standing between the two exit tubes, drawn in the style of
Portal 2's own level placard (the "01" sign at the start): off-white panel, thin black rules, a big black number.

  스왑 기록
  ─────────────
  1                (the swaps on this map)
  이번 맵 스왑 횟수
  ─────────────
  (medal)  은메달
           1회 이하 달성
  ─────────────
  금 0회  은 1회  동 3회   (the conditions; the one reached in black)

The screen is the map's own entrance placard moved there (a vgui_screen made by script is never drawn), of panel type
portal_stats_display_screen: that panel stays visible only while the client has an enabled prop_portal_stats_display
(the plugin feeds one: solo_stats), and it casts some named children ("MedalPortalGold" + 17, "MedalPointer00" + 2,
"SubjectReactionIdle" + 2) to CBitmapPanel ("MaterialImage") without a null check - they are kept as hidden dummies.

One template per medal (solo_stats_tpl<0..3>.res: none, bronze, silver, gold) with {N} {G} {S} {B}; the plugin fills
in the numbers (solo_statsres) and writes solo_stats_live_<a|b>.res, which the screen is then switched to.
Fonts: resource/portalstatsdisplayscreen.res (mod/vpk), the SoloStats* entries.

usage: python tools/statsscreens.py
"""
import os
import re
import struct

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCREENS = os.path.join(ROOT, "mod", "scripts", "screens")
VGUI = os.path.join(ROOT, "mod", "scripts", "vgui_screens.txt")
MATS = os.path.join(ROOT, "mod", "materials", "vgui", "solo")
W, H = 640, 400
SLOTS = 256
INK = "18 18 20 255"
TEXT = "222 226 232 255"
DIM = "178 184 192 255"
BLUE = "40 168 228 255"
MEDALS = [  # achieved column: lines, icon, colour
    (("메달 없음", "기준 초과"), "none", "150 156 164 255"),
    (("동메달", "달성"), "bronze", "214 150 98 255"),
    (("은메달", "달성"), "silver", "214 220 228 255"),
    (("금메달", "달성"), "gold", "240 200 80 255"),
]


def ctl(name, kind, x, y, w, h, **kv):
    lines = ['\t"%s"' % name, "\t{", '\t\t"ControlName"\t"%s"' % kind, '\t\t"fieldName"\t"%s"' % name]
    for k, v in (("xpos", x), ("ypos", y), ("wide", w), ("tall", h)):
        lines.append('\t\t"%s"\t"%s"' % (k, v))
    kv.setdefault("visible", "1")
    if kind == "Label":
        kv.setdefault("paintbackground", "0")   # the screen scheme gives labels an opaque background
    for k, v in kv.items():
        lines.append('\t\t"%s"\t"%s"' % (k, v))
    lines.append("\t}")
    return "\n".join(lines)


def img(name, x, y, w, h, material, visible="1"):
    return ctl(name, "MaterialImage", x, y, w, h, material=material, visible=visible)


def dummy(name):
    return img(name, 4000, 0, 1, 1, "vgui/white", visible="0")


def label(name, x, y, w, h, text, font, color=INK, align="west"):
    return ctl(name, "Label", x, y, w, h, labelText=text, font=font, fgcolor_override=color, textAlignment=align)


def hline(name, y):
    return img(name, 0, y, W, 2, "vgui/solo/stats_line")


def vline(name, x, y, h):
    return img(name, x, y, 2, h, "vgui/solo/stats_line")


def screen(m):
    """the concept art: header, title, gold / silver / bronze columns, the swap count, the medal reached, footer"""
    (line1, line2), image, color = MEDALS[m]
    out = []
    out.append(img("Bg", 0, 0, W, H, "vgui/solo/stats_bg"))
    for nm, x, y, w, h in (("EdgeT", 0, 0, W, 2), ("EdgeB", 0, H - 2, W, 2), ("EdgeL", 0, 0, 2, H), ("EdgeR", W - 2, 0, 2, H)):
        out.append(img(nm, x, y, w, h, "vgui/solo/stats_line"))
    # header
    out.append(img("Logo", 20, 7, 200, 50, "vgui/solo/stats_aperture"))   # the game's own Aperture sign, recoloured
    out.append(hline("Rule1", 64))
    # title
    out.append(label("Title", 24, 70, W - 48, 66, "최소 스왑", "SoloStatsTitle", TEXT))
    out.append(hline("Rule2", 140))
    # gold / silver / bronze
    for i, (word, ph, m2) in enumerate([("금", "{G}", "gold"), ("은", "{S}", "silver"), ("동", "{B}", "bronze")]):
        x = i * 120
        out.append(img("Icon%d" % i, x + 30, 158, 60, 60, "vgui/solo/stats_medal_" + m2))
        out.append(label("Word%d" % i, x, 222, 120, 32, word, "SoloStatsSmall", DIM, "center"))
        out.append(label("Need%d" % i, x, 254, 120, 72, ph, "SoloStatsRow", TEXT, "center"))
        out.append(vline("Sep%d" % i, x + 120, 156, 170))
    # the swap count
    out.append(label("YouLabel", 362, 160, 140, 32, "내 기록", "SoloStatsSmall", BLUE, "center"))
    out.append(label("Count", 362, 192, 140, 136, "{N}", "SoloStatsBig", BLUE, "center"))
    out.append(vline("Sep3", 502, 156, 170))
    # the medal reached
    out.append(img("Reached", 534, 160, 72, 72, "vgui/solo/stats_medal_" + image))
    out.append(label("Reached1", 504, 240, 136, 40, line1, "SoloStatsLabel", color, "center"))
    out.append(label("Reached2", 504, 278, 136, 40, line2, "SoloStatsLabel", color, "center"))
    out.append(hline("Rule3", 342))
    # footer
    out.append(label("Foot", 24, 350, 420, 40, "협동 실험 프로그램", "SoloStatsTiny", DIM))
    out.append(img("Stripes", W - 96, 360, 72, 22, "vgui/solo/stats_stripes"))
    # the game's own controls (looked up by name): hidden
    for nm in ("NumPlayer", "NumGoal", "CheatedLabel"):
        out.append(ctl(nm, "Label", 4000, 0, 10, 10, labelText="", visible="0"))
    for nm in ["MedalPortalGold"] + ["MedalSlot%d" % i for i in range(17)] + ["MedalPointer00", "MedalPointer01", "MedalPointer02",
                                                                             "SubjectReactionIdle", "SubjectReaction1", "SubjectReaction2"]:
        out.append(dummy(nm))
    return '"solo_stats"' + chr(10) + '{' + chr(10) + chr(10).join(out) + chr(10) + '}' + chr(10)


def write_vtf_rgba(im, path):
    """uncompressed RGBA8888 VTF 7.2, one mip, with alpha (as tools/hubboards.py)"""
    w, h = im.size
    hdr = struct.pack("<4s2IIHHIHH4x3f4xfiBiBBH", b"VTF" + bytes(1), 7, 2, 80, w, h, 0x4 | 0x8 | 0x100 | 0x200 | 0x2000,
                      1, 0, 0.5, 0.5, 0.5, 1.0, 0, 1, -1, 0, 0, 1)
    with open(path, "wb") as f:
        f.write(hdr + bytes(80 - len(hdr)) + im.convert("RGBA").tobytes())


def material(name, im, translucent):
    write_vtf_rgba(im, os.path.join(MATS, name + ".vtf"))
    vmt = ["UnlitGeneric", "{", '\t$basetexture "vgui/solo/%s"' % name, "\t$vertexcolor 1", "\t$vertexalpha 1"]
    if translucent:
        vmt.append("\t$translucent 1")
    vmt += ["\t$ignorez 1", "}", ""]
    with open(os.path.join(MATS, name + ".vmt"), "w", newline="") as f:
        f.write("\n".join(vmt))


def textures():
    import math
    from PIL import Image, ImageDraw
    os.makedirs(MATS, exist_ok=True)
    # flat colours (a MaterialImage colour is not applied, so they are in the textures; the screen draws a texture
    # about 1.35x brighter than it is - these come out as the concept art's slate panel and its hairlines)
    material("stats_bg", Image.new("RGBA", (16, 16), (24, 27, 31, 255)), False)
    material("stats_line", Image.new("RGBA", (16, 16), (54, 59, 66, 255)), False)
    S = 4
    # the game's Aperture Laboratories sign (signage/logo_aperture_lg, a decal: white on mid grey) -> a mask
    import importlib.util
    spec = importlib.util.spec_from_file_location("hubboards", os.path.join(os.path.dirname(os.path.abspath(__file__)), "hubboards.py"))
    hb = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(hb)
    src = hb.vtf_image("materials/signage/logo_aperture_lg.vtf").convert("L")
    mask = src.point(lambda v: max(0, min(255, int((v - 132) * 255 / (255 - 132)))))
    # the header: the whole sign in light grey
    logo = Image.new("RGBA", src.size, (150, 154, 160, 0))
    logo.putalpha(mask)
    material("stats_aperture", logo, True)
    # the medals: a coin with a rim and the sign's aperture mark (its left square) set into the face
    # (the mark is a circle about 121 px across at x 9, y 3; a round cut keeps the "A" tucked under it out)
    mark = mask.crop((9, 3, 130, 124))
    cut = Image.new("L", mark.size, 0)
    ImageDraw.Draw(cut).ellipse([1, 1, 119, 119], fill=255)
    from PIL import ImageChops
    mark = ImageChops.multiply(mark, cut)
    # the right side still holds the "A": the mark has 8-fold symmetry, so its left half turned half a circle
    # gives a clean right half
    half = mark.size[0] // 2
    turned = mark.rotate(180)
    mark.paste(turned.crop((half, 0, mark.size[0], mark.size[1])), (half, 0))
    mark = mark.resize((76 * S, 76 * S), Image.LANCZOS)
    def coin(name, face, edge, dark, struck=False):
        im = Image.new("RGBA", (128 * S, 128 * S), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        d.ellipse([4 * S, 4 * S, 124 * S, 124 * S], fill=edge + (255,))
        d.ellipse([12 * S, 12 * S, 116 * S, 116 * S], fill=face + (255,))
        ink = Image.new("RGBA", mark.size, dark + (255,))
        im.paste(ink, (26 * S, 26 * S), mark)
        if struck:
            d.line([24 * S, 104 * S, 104 * S, 24 * S], fill=edge + (255,), width=8 * S)
        material(name, im.resize((128, 128), Image.LANCZOS), True)
    # (texture colours are drawn brighter on the screen: kept a step darker than the look)
    coin("stats_medal_gold", (196, 150, 40), (150, 108, 20), (96, 64, 6))
    coin("stats_medal_silver", (160, 166, 174), (110, 116, 124), (62, 68, 76))
    coin("stats_medal_bronze", (166, 100, 54), (118, 66, 30), (70, 36, 12))
    coin("stats_medal_none", (70, 74, 80), (100, 106, 114), (54, 58, 64), struck=True)
    # nothing (a finished level without a medal, on the hub screens)
    material("stats_medal_empty", Image.new("RGBA", (16, 16), (0, 0, 0, 0)), True)
    # footer stripes: four slanted bars
    im = Image.new("RGBA", (144 * S, 44 * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    for k in range(4):
        x = 8 + k * 34
        d.polygon([((x + 12) * S, 4 * S), ((x + 30) * S, 4 * S), ((x + 18) * S, 40 * S), (x * S, 40 * S)], fill=(150, 156, 164, 255))
    material("stats_stripes", im.resize((144, 44), Image.LANCZOS), True)


def main():
    textures()
    for f in os.listdir(SCREENS):                    # older layouts
        if re.match(r"solo_stats_(g\d+|tpl)\.res$", f):
            os.remove(os.path.join(SCREENS, f))
    def write(fn, text):
        with open(os.path.join(SCREENS, fn), "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
    for m in range(4):
        write("solo_stats_tpl%d.res" % m, screen(m))
    # the two screens the plugin writes in turn (a new name makes the game build the panel again)
    # live layouts the plugin writes in turn: the game reads a screen .res once per name and keeps it, so every update
    # needs a name not used yet in this session (256 slots, then it wraps)
    for f in os.listdir(SCREENS):
        if re.match(r"solo_stats_live_\w+\.res$", f):
            os.remove(os.path.join(SCREENS, f))
    for x in range(SLOTS):
        write("solo_stats_live_%d.res" % x, screen(0).replace("{N}", "0").replace("{G}", "0").replace("{S}", "1").replace("{B}", "3"))
    T, N = chr(9), chr(10)
    block = [T + "// ---- solo co-op mod: swap result screens (tools/statsscreens.py) ----"]
    for x in range(SLOTS):
        block += [T + '"solo_stats_live_%d"' % x, T + "{", T * 2 + '"type"' + T * 2 + '"portal_stats_display_screen"',
                  T * 2 + '"pixelswide"' + T + str(W), T * 2 + '"pixelshigh"' + T + str(H), T * 2 + '"acceptsinput"' + T + '0',
                  T * 2 + '"resfile"' + T + '"scripts/screens/solo_stats_live_%d.res"' % x, T + "}"]
    block.append(T + "// ---- end swap result screens ----")
    text = open(VGUI, encoding="utf-8").read()
    text = re.sub(N + T + r"// ---- solo co-op mod: swap result screens?.*?// ---- end swap result screens ----", "", text, flags=re.S)
    k = text.rstrip().rfind("}")
    text = text[:k].rstrip() + N + N + N.join(block) + N + "}" + N
    with open(VGUI, "w", encoding="utf-8", newline=N) as f:
        f.write(text)
    print("wrote 4 result templates + %d live screens + textures" % SLOTS)


if __name__ == "__main__":
    main()

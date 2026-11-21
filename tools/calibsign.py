#!/usr/bin/env python3
"""Calibration result sign as sprites (mp_coop_start has no vgui_screen to borrow, and script-made screens are never
drawn there). Draws the same panel as tools/statsscreens.py (the course maps' result screen) into images:

  materials/vgui/solo/calib_sign_<n>   the whole panel for a swap count of n (0..20, 21 = "20+"), with its medal
                                       (one sprite: a second, laid over it for the count, was never drawn)

The gold / silver / bronze limits are drawn in: keep them equal to SOLO_MEDAL_GOLD.mp_coop_start (medals.nut).
Run after tools/statsscreens.py (it reads that script's textures).  python -I tools/calibsign.py
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import statsscreens as ss  # noqa: E402

LIMITS = (2, 3, 5)                    # gold, silver, bronze (calibration)
FONTS = os.path.join(ss.ROOT, "mod", "resource", "solo")   # the Pretendard files the mod ships
# the faces the result screen's scheme fonts use (mod/vpk/resource/portalstatsdisplayscreen.res), by font height:
# SoloStatsTitle 60 / Label 32 Bold, Big 128 / Row 68 / Small 30 SemiBold, Tiny 22 Regular
FACE = {60: "Bold", 32: "Bold", 128: "SemiBold", 80: "SemiBold", 68: "SemiBold", 30: "SemiBold", 22: "Regular"}
K = 1.28                              # panel pixels -> texture pixels (640 x 400 -> 819 x 512)
TW, TH = 1024, 512                    # panel texture (the panel centred, transparent at the sides)
OX = (TW - round(ss.W * K)) // 2


def rgba(s):
    return tuple(int(v) for v in s.split())


def read_vtf(name):
    from PIL import Image
    with open(os.path.join(ss.MATS, name + ".vtf"), "rb") as f:
        data = f.read()
    w, h = struct.unpack_from("<HH", data, 16)
    return Image.frombytes("RGBA", (w, h), data[80:80 + w * h * 4])


def font(tall):
    from PIL import ImageFont
    return ImageFont.truetype(os.path.join(FONTS, "Pretendard-%s.otf" % FACE.get(tall, "Regular")), round(tall * 0.78 * K))


def write_vtf_dxt5(im, path):
    """DXT5 VTF 7.2, one frame, one mip (the DXT data from Pillow's DDS writer)"""
    import io
    w, h = im.size
    buf = io.BytesIO()
    im.convert("RGBA").save(buf, "DDS", pixel_format="DXT5")
    data = buf.getvalue()[128:128 + w * h]
    hdr = struct.pack("<4s2IIHHIHH4x3f4xfiBiBBH", b"VTF" + bytes(1), 7, 2, 80, w, h, 0x4 | 0x8 | 0x100 | 0x200 | 0x2000,
                      1, 0, 0.5, 0.5, 0.5, 1.0, 15, 1, -1, 0, 0, 1)
    with open(path, "wb") as f:
        f.write(hdr + bytes(80 - len(hdr)) + data)


# The sprite's size in the world is its picture's pixels x its scale, and the scale only goes in steps of 0.25 (the
# game sends it with 8 bits up to 64, rounded up): 0.25 is the smallest. So the size is set by the picture: the panel
# drawn at 1024 wide is shrunk to PANEL_PX and centred on a 512 x 512 picture -> PANEL_PX / 4 units wide.
OUT_W, OUT_H = 512, 512
PANEL_PX = 480                        # 120 units


def sprite_material(name, im):
    from PIL import Image
    pw = PANEL_PX
    ph = round(pw * ss.H / ss.W)
    panel_only = im.crop((OX, 0, OX + round(ss.W * K), TH)).resize((pw, ph), Image.LANCZOS)
    im = Image.new("RGBA", (OUT_W, OUT_H), (0, 0, 0, 0))
    im.alpha_composite(panel_only, ((OUT_W - pw) // 2, (OUT_H - ph) // 2))
    # uncompressed (2 MB each, 44 MB in all): DXT5 left the medal coins' edges blocky
    ss.write_vtf_rgba(im, os.path.join(ss.MATS, name + ".vtf"))
    vmt = ["Sprite", "{", '\t$basetexture "vgui/solo/%s"' % name, '\t$spriteorientation "oriented"',
           '\t$spriteorigin "[ 0.50 0.50 ]"', "}", ""]
    with open(os.path.join(ss.MATS, name + ".vmt"), "w", newline="") as f:
        f.write("\n".join(vmt))


def text(d, box, s, tall, color, align="west", bold=False):
    x, y, w, h = box
    f = font(tall)
    l, t, r, b = d.textbbox((0, 0), s, font=f)
    tw, th = r - l, b - t
    X, Y, Wd, Hd = OX + x * K, y * K, w * K, h * K
    px = X + (Wd - tw) / 2 - l if align == "center" else X - l
    py = Y + (Hd - th) / 2 - t
    d.text((px, py), s, font=f, fill=rgba(color))


def paste(im, src, x, y, w, h):
    from PIL import Image
    s = src.resize((max(1, round(w * K)), max(1, round(h * K))), Image.LANCZOS)
    im.alpha_composite(s, (round(OX + x * K), round(y * K)))


def panel(n):
    from PIL import Image, ImageDraw
    m = 3 if n <= LIMITS[0] else 2 if n <= LIMITS[1] else 1 if n <= LIMITS[2] else 0
    (line1, line2), image, color = ss.MEDALS[m]
    im = Image.new("RGBA", (TW, TH), (0, 0, 0, 0))
    paste(im, read_vtf("stats_bg").convert("RGBA"), 0, 0, ss.W, ss.H)
    line = read_vtf("stats_line")
    for x, y, w, h in ((0, 0, ss.W, 2), (0, ss.H - 2, ss.W, 2), (0, 0, 2, ss.H), (ss.W - 2, 0, 2, ss.H),
                       (0, 64, ss.W, 2), (0, 140, ss.W, 2), (0, 342, ss.W, 2)):
        paste(im, line, x, y, w, h)
    paste(im, read_vtf("stats_aperture"), 20, 7, 200, 50)
    d = ImageDraw.Draw(im)
    text(d, (24, 70, ss.W - 48, 66), "최소 스왑", 60, ss.TEXT, bold=True)
    for i, (word, need, m2) in enumerate([("금", LIMITS[0], "gold"), ("은", LIMITS[1], "silver"), ("동", LIMITS[2], "bronze")]):
        x = i * 120
        paste(im, read_vtf("stats_medal_" + m2), x + 30, 158, 60, 60)
        text(d, (x, 222, 120, 32), word, 30, ss.DIM, "center")
        text(d, (x, 254, 120, 72), str(need), 68, ss.TEXT, "center", bold=True)
        paste(im, line, x + 120, 156, 2, 170)
    text(d, (362, 160, 140, 32), "내 기록", 30, ss.BLUE, "center")
    cnt = "20+" if n > 20 else str(n)
    text(d, (362, 192, 140, 136), cnt, 128 if len(cnt) < 3 else 80, ss.BLUE, "center", bold=True)
    paste(im, line, 502, 156, 2, 170)
    paste(im, read_vtf("stats_medal_" + image), 534, 160, 72, 72)
    text(d, (504, 240, 136, 40), line1, 32, color, "center", bold=True)
    text(d, (504, 278, 136, 40), line2, 32, color, "center", bold=True)
    text(d, (24, 350, 420, 40), "협동 실험 프로그램", 22, ss.DIM)
    paste(im, read_vtf("stats_stripes"), ss.W - 96, 360, 72, 22)
    sprite_material("calib_sign_%d" % n, im)


def main():
    for f in os.listdir(ss.MATS):   # (older layouts: a panel per medal plus count sprites)
        if f.startswith("calib_count_") or f.startswith("calib_sign_m"):
            os.remove(os.path.join(ss.MATS, f))
    for n in range(22):
        panel(n)
    print("panel %.0f x %.0f units at the sprite scale 0.25" % (PANEL_PX / 4, PANEL_PX / 4 * ss.H / ss.W))


if __name__ == "__main__":
    main()

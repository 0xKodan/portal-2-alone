#!/usr/bin/env python3
"""No-swap badge (lower right HUD): the badge and its fizzle, pre-rendered as frames vgui/solo/nsb_00 .. nsb_NN.

nsb_00 is the whole badge, the last frame its dashed outline (left after a swap). The frames in between are the
fizzle, FPS frames a second, as the approved mock-up (claude.ai artifact "노스왑 배지 피즐 시안", length 1.2 s): no
flash; it drifts up-right in one push while tilting, a halo cycling white / blue / warm, cyan crackle and white flecks;
it darkens to charred grey (structure still visible) by 3/4 of the drift; then breaks into charred fragments that fall
and fade while the outline shrinks from a larger, thicker ghost into place.
The HUD (tools/stackhud.py) gets one ImagePanel per frame (Nsb00 ..), all hidden; the plugin shows one at a time
(solo_hud's badge, plugin/solo_radial.cpp BadgeFrame - it plays at FPS frames a second and counts the Nsb panels).
Run: python -I tools/stackhud.py   (which calls frames() here), then tools/makevpk.py
"""
import math
import os
import random

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSET = os.path.join(ROOT, "tools", "assets", "noswap_badge.png")
FPS = 25                  # the plugin's playback rate (kBadgeFps in plugin/solo_radial.cpp)
TEX = 256                 # texture size (the canvas)
K = 3.2                   # supersampling: canvas units -> drawing pixels (160 units -> 512 px, then down to TEX)
# mock-up units: a 160 canvas, the badge 100 wide in its middle
S, C, R, BS = 160, 80, 46, 100
TILT, DX, DY, G, CELL = 0.16, 6, -5, 260, 6
LEN = 1.2
KK = LEN / 2.4
TF, TSH = 0.15 * KK, 1.7 * KK
VR = 1 / (TSH - TF)
T_END = TSH + 0.85        # fragments gone, outline settled


def cl(v):
    return 0.0 if v < 0 else 1.0 if v > 1 else v


def load():
    W = int(BS * K)
    base = Image.open(ASSET).convert("RGBA").resize((W, W), Image.LANCZOS)
    px = base.load()
    char = Image.new("RGBA", base.size)
    cp = char.load()
    for y in range(W):
        for x in range(W):
            r, g, b, a = px[x, y]
            v = 5 + (0.3 * r + 0.59 * g + 0.11 * b) * 0.17
            cp[x, y] = (int(v), int(v), int(min(255, v * 1.08)), a)
    # the fragments: CELL-unit squares with enough of the badge in them (alpha measured on a 100-pixel copy)
    small = Image.open(ASSET).convert("RGBA").resize((BS, BS), Image.LANCZOS).load()
    cells = []
    for cy in range(0, BS, CELL):
        for cx in range(0, BS, CELL):
            s = sum(small[xx, yy][3] for yy in range(cy, min(cy + CELL, BS)) for xx in range(cx, min(cx + CELL, BS)))
            if s > 800:
                cells.append((cx, cy, cx + CELL / 2 - BS / 2, cy + CELL / 2 - BS / 2))
    return base, char, cells


def prep(cells, rnd):
    c, s = math.cos(TILT), math.sin(TILT)
    frags = []
    for (sx, sy, rx, ry) in cells:
        px, py = C + DX + rx * c - ry * s, C + DY + rx * s + ry * c
        dx, dy = px - C - DX, py - C - DY
        ln = math.hypot(dx, dy) or 1
        sp = rnd.uniform(25, 70)
        frags.append(dict(sx=sx, sy=sy, px=px, py=py, vx=DX * VR + dx / ln * sp, vy=DY * VR + dy / ln * sp - rnd.uniform(0, 25),
                          spin=rnd.uniform(-9, 9), dl=rnd.uniform(0, 0.08)))
    flecks = [dict(t0=rnd.uniform(TF, TSH), a=rnd.uniform(0, 6.283), r=rnd.uniform(30, 52),
                   w=rnd.uniform(1.5, 3.5) * (1 if rnd.random() < 0.5 else -1), up=rnd.uniform(10, 30), sz=rnd.uniform(2, 3.5),
                   life=rnd.uniform(0.35, 0.6) * max(KK, 0.5)) for _ in range(70)]
    sparks = []
    for _ in range(14):
        a, v = rnd.uniform(0, 6.283), rnd.uniform(60, 140)
        sparks.append((math.cos(a) * v, math.sin(a) * v))
    return frags, flecks, sparks


def paste_center(canvas, im, x, y):
    canvas.alpha_composite(im, (int(round(x * K - im.width / 2)), int(round(y * K - im.height / 2))))


def with_alpha(im, f):
    if f >= 1:
        return im
    a = im.getchannel("A").point(lambda v: int(v * f))
    out = im.copy()
    out.putalpha(a)
    return out


def halo(t, ox, oy):
    f = cl((t - TF) / (0.2 * KK))
    cols = [(255, 255, 255), (150, 200, 255), (255, 228, 170)]
    cc = cols[int((t - TF) / (0.2 * KK)) % 3]
    al = 0.32 * f * (0.7 + 0.3 * math.sin(t * 40))
    D = int(2 * 68 * K)
    import numpy as np
    yy, xx = np.mgrid[0:D, 0:D]
    r = np.hypot(xx - D / 2 + 0.5, yy - D / 2 + 0.5) / K   # canvas units from the middle
    a = 255 * al * (1 - np.clip((r - 20) / 48, 0, 1))
    im = Image.new("RGBA", (D, D), cc + (0,))
    im.putalpha(Image.fromarray(a.astype(np.uint8), "L"))
    return im


def outline(canvas, e):
    ee = 1 - (1 - cl(e / 0.6)) ** 2
    r = R - 2 + 3 * (1 - ee)
    lw = 3.5 + 2 * (1 - ee)
    a = int(255 * (0.25 + 0.75 * cl(e / 0.25)))
    lay = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(lay)
    col = (200, 208, 215, a)
    n = 20
    seg = 2 * math.pi / n
    ro = (r + lw / 2) * K
    for i in range(n):
        a0 = i * seg - math.pi / 2
        a1 = a0 + seg * 0.55
        d.arc([C * K - ro, C * K - ro, C * K + ro, C * K + ro], math.degrees(a0), math.degrees(a1), fill=col, width=max(1, int(round(lw * K))))
        for aa in (a0, a1):   # round caps
            cx, cy, cr = (C + math.cos(aa) * r) * K, (C + math.sin(aa) * r) * K, lw / 2 * K
            d.ellipse([cx - cr, cy - cr, cx + cr, cy + cr], fill=col)
    canvas.alpha_composite(lay)


def frame(t, base, char, fx, rnd):
    W = int(S * K)
    cv = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    frags, flecks, sparks = fx
    if t < TSH:
        p = cl((t - TF) * VR)
        ox, oy = C + DX * p, C + DY * p
        if t >= TF:
            paste_center(cv, halo(t, ox, oy), ox, oy)
        dq = cl((t - TF) / ((TSH - TF) * 0.75))
        dk = dq * dq * (3 - 2 * dq)
        b = base.copy()
        if dk > 0:
            b.alpha_composite(with_alpha(char, dk))
        b = b.rotate(-math.degrees(TILT * p), resample=Image.BICUBIC, expand=True)
        paste_center(cv, b, ox, oy)
        if t >= TF:
            lay = Image.new("RGBA", (W, W), (0, 0, 0, 0))
            d = ImageDraw.Draw(lay)
            for _ in range(2 if rnd.random() < 0.7 else 3):
                a, r = rnd.uniform(0, 6.283), rnd.uniform(28, 48)
                pts = [((ox + math.cos(a) * r) * K, (oy + math.sin(a) * r) * K)]
                for _ in range(4):
                    a += rnd.uniform(0.08, 0.25)
                    r += rnd.uniform(-5, 5)
                    pts.append(((ox + math.cos(a) * r) * K, (oy + math.sin(a) * r) * K))
                d.line(pts, fill=(140, 230, 255, 217), width=int(round(1.2 * K)), joint="curve")
            for q in flecks:
                u = t - q["t0"]
                if u < 0 or u > q["life"]:
                    continue
                a, r = q["a"] + q["w"] * u, q["r"] + 8 * u
                x, y, h = ox + math.cos(a) * r, oy + math.sin(a) * r - q["up"] * u, q["sz"] / 2
                d.rectangle([(x - h) * K, (y - h) * K, (x + h) * K, (y + h) * K], fill=(255, 255, 255, int(255 * (1 - u / q["life"]))))
            cv.alpha_composite(lay)
    else:
        u = t - TSH
        cs = int(round(CELL * K))
        for q in frags:
            w = max(0.0, u - q["dl"])
            al = 1 - cl((w - 0.1) / 0.55)
            if al <= 0:
                continue
            x0, y0 = int(round(q["sx"] * K)), int(round(q["sy"] * K))
            piece = char.crop((x0, y0, x0 + cs, y0 + cs))
            piece = with_alpha(piece, al).rotate(-math.degrees(TILT + q["spin"] * w), resample=Image.BICUBIC, expand=True)
            paste_center(cv, piece, q["px"] + q["vx"] * w, q["py"] + q["vy"] * w + 0.5 * G * w * w)
        if u < 0.3:
            lay = Image.new("RGBA", (W, W), (0, 0, 0, 0))
            d = ImageDraw.Draw(lay)
            for (vx, vy) in sparks:
                x, y = C + DX + vx * u, C + DY + vy * u
                d.rectangle([(x - 1) * K, (y - 1) * K, (x + 1) * K, (y + 1) * K], fill=(140, 230, 255, int(255 * (1 - u / 0.3))))
            cv.alpha_composite(lay)
        outline(cv, u)
    return cv.resize((TEX, TEX), Image.LANCZOS)


def frames(material):
    """writes the frames through material(name, image, translucent); returns their count"""
    base, char, cells = load()
    rnd = random.Random(7)
    fx = prep(cells, rnd)
    n = int(math.ceil(T_END * FPS)) + 1
    for i in range(n):
        t = min(i / FPS, T_END)
        material("nsb_%02d" % i, frame(t, base, char, fx, rnd), True)
    return n


if __name__ == "__main__":
    out = os.path.join(ROOT, "tests", "out", "badgefizzle")
    os.makedirs(out, exist_ok=True)
    ims = []
    frames(lambda name, im, tr: (im.save(os.path.join(out, name + ".png")), ims.append(im)))
    sheet = Image.new("RGBA", (TEX * 8, TEX * ((len(ims) + 7) // 8)), (58, 63, 69, 255))
    for i, im in enumerate(ims):
        sheet.alpha_composite(im, ((i % 8) * TEX, (i // 8) * TEX))
    sheet.save(os.path.join(out, "sheet.png"))
    print(len(ims), "frames ->", out)

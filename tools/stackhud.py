#!/usr/bin/env python3
"""Action stack HUD (lower left) + the swap counter (lower right), both children of the game's challenge-stats HUD
element. Writes mod/vpk/resource/ui/hud_challenge_stats_panel.res and the key-cap picture.

The element is stretched over the bottom of the screen (no background of its own); every picture the stack box can
show is a child here, hidden, and the plugin switches them by name (solo_stackhud, plugin/solo_radial.cpp):
  SkBg SkTitle SkTitleRun SkCd1..9 SkEmpty SkWheelBg SkWheel (the ping menu's wait: "the wheel sets the seconds") SkHintCd SkHintCdN SkHintRun SkHintKey SkHintKeyB SkHintCancel
  SkRunKey SkRunKeyB SkRunCancel (the cancel key while running)
  SkU*: the taller box for a second icon row (SkUBg SkUTitle SkUTitleRun SkUCd1..9 SkUWheelBg SkUWheel), grown upwards
  Sk<slot>_<type>   one ping icon per slot and type (the game's own radial menu icons, vgui/hud/commands/*): grey,
                    stacked / still to come
  Sk<slot>_<type>R  the same, orange (P-body's ping colour): the action being done
  Sk<slot>_<type>D  the same, blue (Atlas' ping colour): a finished action
Slots are places, not actions: 0..7 the upper row (only in the taller box), 8..15 the lower row. Up to 8 actions sit
in the lower row of the one-row box; more: actions 0..7 above, 8..15 below (stack.nut SoloStackSlot).
Run: python -I tools/stackhud.py   (then tools/makevpk.py)
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import statsscreens as ss  # noqa: E402  (write_vtf_rgba, paths)

RES = os.path.join(ss.ROOT, "mod", "vpk", "resource", "ui", "hud_challenge_stats_panel.res")
SLOTS = 16                # 2 rows of PER_ROW
PER_ROW = 8
# icon order = the type numbers the script sends (stack.nut SOLO_STACK_ICONS)
ICONS = ["hud/commands/button_press", "hud/commands/move_here", "solo/cmd_portal2",
         "solo/cmd_portal1", "hud/commands/portal_enter_floor", "hud/commands/portal_exit_floor",
         "hud/commands/box_pickup", "hud/commands/box_drop", "hud/commands/generic_look", "solo/cmd_lever",
         "hud/commands/countdown"]
# 11..19: an n-second wait (1..9; the game has countdown_1..3, 4..9 are ours: countdown_icons())
CD_ICONS = ["hud/commands/countdown_%d" % n if n <= 3 else "solo/countdown_%d" % n for n in range(1, 10)]
ICONS += CD_ICONS
# 20: ride the faith plate (catapult_ride), 21 / 22: a floor button - put the carried cube on it / stand on it,
# 23: look with a reflection cube in hand (sign_icons())
ICONS += ["solo/cmd_catapult", "solo/cmd_floor_put", "solo/cmd_floor_stand", "solo/cmd_laser_cube"]
PANEL_TALL = 150          # the element: the bottom 150 units of the screen, full width
BG = "0 0 0 180"          # the swap counter's own box colour
FONT = "GamerTag"         # the swap counter's font
# a running stack: the action being done in the ping colour of P-body (orange), the finished ones in Atlas' (blue);
# the ones still to come keep the icons' own grey
TINT_RUN = "255 150 30 255"
TINT_DONE = "70 160 255 255"

# stack box geometry (units of the element; the counter box sits 5 above the bottom, so does this one)
BOX_X, BOX_W, BOX_H = 10, 216, 70
BOX_Y = PANEL_TALL - 5 - BOX_H
PAD = 6
ICON = 24
STEP = ICON + 2
ROW_TITLE = BOX_Y + 5
ROW_ICONS = BOX_Y + 23
ROW_HINT = BOX_Y + 52
# the taller box (two icon rows): the same bottom, one icon row higher
BOX_H2 = BOX_H + STEP
BOX_Y2 = PANEL_TALL - 5 - BOX_H2
ROW_TITLE2 = BOX_Y2 + 5
ROW_ICONS_UP = ROW_ICONS - STEP


def entry(name, kind, x, y, w, h, **kv):
    out = ['\t"%s"' % name, "\t{", '\t\t"ControlName"\t\t"%s"' % kind, '\t\t"fieldName"\t\t"%s"' % name]
    for k, v in (("xpos", x), ("ypos", y), ("wide", w), ("tall", h)):
        out.append('\t\t"%s"\t\t"%s"' % (k, v))
    kv.setdefault("visible", "0")
    kv.setdefault("enabled", "1")
    for k, v in kv.items():
        out.append('\t\t"%s"\t\t"%s"' % (k, v))
    out.append("\t}")
    return "\n".join(out)


def image(name, x, y, w, h, img=None, fill=None, z=None, visible="0", tint=None):
    kv = {"scaleImage": "1", "visible": visible}
    if img:
        kv["image"] = img
    if tint:   # multiplies the picture (ImagePanel "drawcolor": the grey diamond takes the colour, the black figure stays)
        kv["drawcolor"] = tint
    if fill:
        kv["fillcolor"] = fill
    if z is not None:
        kv["zpos"] = str(z)
    return entry(name, "ImagePanel", x, y, w, h, **kv)


def label(name, x, y, w, h, text, align="west", visible="0", color="255 255 255 255", z=None, font=FONT):
    kv = {"labelText": text, "textAlignment": align, "font": font, "fgcolor_override": color, "visible": visible,
          "paintbackground": "0"}
    if z is not None:
        kv["zpos"] = str(z)
    return entry(name, "Label", x, y, w, h, **kv)


def keycap():
    """a key-cap like the game's instructor hints: light rounded key, dark rim"""
    from PIL import Image, ImageDraw
    S = 4
    im = Image.new("RGBA", (64 * S, 64 * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([1 * S, 1 * S, 63 * S, 63 * S], radius=12 * S, fill=(20, 20, 22, 255))
    d.rounded_rectangle([6 * S, 6 * S, 58 * S, 58 * S], radius=8 * S, fill=(236, 236, 236, 255))
    d.rounded_rectangle([10 * S, 9 * S, 54 * S, 50 * S], radius=6 * S, outline=(150, 150, 150, 255), width=2 * S)
    ss.material("stack_key", im.resize((64, 64), Image.LANCZOS), True)


def lever_icon():
    """"pull the lever" for the stack box (a look ping at a lever), drawn like the game's own
    command icons (vgui/hud/commands/*: a light diamond with a dark rim, a black pictogram)"""
    from PIL import Image, ImageDraw
    S = 4
    W = 128 * S
    im = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    c = W // 2
    def diamond(r, fill):
        d.polygon([(c, c - r), (c + r, c), (c, c + r), (c - r, c)], fill=fill)
    diamond(62 * S, (40, 40, 44, 255))          # rim
    diamond(58 * S, (250, 250, 250, 255))       # white edge
    # soft light-grey body, brighter in the middle (the game's icons have a radial shine)
    body = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    bd = ImageDraw.Draw(body)
    for k in range(54, 0, -2):
        g = int(150 + (54 - k) * 1.9)
        bd.polygon([(c, c - k * S), (c + k * S, c), (c, c + k * S), (c - k * S, c)], fill=(g, g, g, 255))
    im.alpha_composite(body)
    ink = (14, 14, 16, 255)
    # the lever: a housing box, a slot, and the handle pulled down to the right
    d.rounded_rectangle([c - 22 * S, c - 6 * S, c + 22 * S, c + 26 * S], radius=4 * S, fill=ink)
    d.rectangle([c - 3 * S, c - 2 * S, c + 3 * S, c + 20 * S], fill=(200, 200, 200, 255))
    d.line([(c, c + 4 * S), (c + 24 * S, c - 30 * S)], fill=ink, width=8 * S)
    d.ellipse([c + 16 * S, c - 40 * S, c + 34 * S, c - 22 * S], fill=ink)
    # the pull arrow (down), like the button icon's
    d.polygon([(c - 26 * S, c - 34 * S), (c - 10 * S, c - 34 * S), (c - 10 * S, c - 22 * S), (c - 4 * S, c - 22 * S),
               (c - 18 * S, c - 10 * S), (c - 32 * S, c - 22 * S), (c - 26 * S, c - 22 * S)], fill=ink)
    ss.material("cmd_lever", im.resize((128, 128), Image.LANCZOS), True)


CORNER = 7   # the diamond's corner radius (128-pixel icon units), rounded like the game's command icons


def rounded_base(S):
    """the game's command-icon look at S times 128 pixels: a grey diamond with a white edge, its corners rounded like
    the game's own icons (vgui/hud/commands/*). Drawn as a rounded square and turned 45 degrees; the layers' corners
    follow the edge's (the radius less the inset, kept a little round)"""
    import math
    from PIL import Image, ImageDraw
    W = 128 * S
    c = W / 2
    sq = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(sq)
    grow = CORNER * (math.sqrt(2) - 1)   # a rounded corner sits this far in from the sharp one: grown back out to it
    def layer(r, fill):   # r: the diamond's half-diagonal, 128-pixel units
        h = (r + grow) / math.sqrt(2)
        rad = max(2.5, CORNER - (62 - r) / math.sqrt(2))
        d.rounded_rectangle([c - h * S, c - h * S, c + h * S, c + h * S], radius=rad * S, fill=fill)
    # as the game's (measured on vgui/hud/commands/move_here): a white edge 2 wide, no dark rim, and inside it a grey
    # going from 99 at the edge up to about 222 near the middle, in a straight ramp
    layer(62, (255, 255, 255, 255))
    for i in range(60):
        k = 59.5 - i
        g = int(min(224, 99 + (59.5 - k) * 2.46))
        layer(k, (g, g, g, 255))
    return sq.rotate(45, resample=Image.BICUBIC, center=(c, c))


def portal_icon(n):
    """"the bot's portal <n>" for the ping menu's two portal wedges (mod/scripts/radialmenu.txt) and the stack box:
    the game's command-icon look with the game's own wall portal and the number. The portal is cut out of
    vgui/hud/commands/portal_place_wall (assets/portal_place_wall.png): everything inside its outer edge, the bright
    middle and the ring's shine included, so it reads as the same portal the game's icons show"""
    from PIL import Image, ImageDraw, ImageFont, ImageFilter
    S = 4
    im = rounded_base(S)
    d = ImageDraw.Draw(im)
    c = im.size[0] // 2
    ink = (14, 14, 16, 255)
    src = Image.open(os.path.join(ss.ROOT, "tools", "assets", "portal_place_wall.png")).convert("RGBA")
    crop = src.crop((40, 23, 88, 105))   # the portal (44..83 x 27..100) and a margin of 4
    pic = crop.resize((crop.width * S, crop.height * S), Image.LANCZOS)
    # the outside: flood the light background in from the corners up to the ring's dark edge; the rest is the portal
    sil = pic.convert("L").point(lambda v: 0 if v < 80 else 255)
    for p in ((0, 0), (sil.width - 1, 0), (0, sil.height - 1), (sil.width - 1, sil.height - 1)):
        if sil.getpixel(p) == 255:
            ImageDraw.floodfill(sil, p, 128)
    pic.putalpha(sil.point(lambda v: 0 if v == 128 else 255).filter(ImageFilter.GaussianBlur(S / 2)))
    w, h = int(pic.width * 0.9), int(pic.height * 0.9)
    pic = pic.resize((w, h), Image.LANCZOS)
    im.alpha_composite(pic, (int(c - 17 * S - w / 2), int(c - h / 2)))
    font = ImageFont.truetype(os.path.join(ss.ROOT, "mod", "resource", "solo", "Pretendard-Bold.otf"), 52 * S)
    t = str(n)
    bb = d.textbbox((0, 0), t, font=font)
    d.text((c + 20 * S - (bb[0] + bb[2]) / 2, c - (bb[1] + bb[3]) / 2), t, font=font, fill=ink)
    ss.material("cmd_portal%d" % n, im.resize((128, 128), Image.LANCZOS), True)


# The test chambers' own signs (the board at a chamber's start: materials/vgui/screens/p2_lightboard_vgui, a 5 by 5
# sheet of them), their ink as masks in assets/: the pictogram -> (material, room). The room is the half-diagonal the
# fit keeps the (thickened) ink in: 54 keeps all of it inside the diamond (its inside is 55); the faith plate has a wide
# flat base whose ends would hold the picture small, so its is 60 and the base's tips are cut at the diamond's inside,
# as the game's own portal_place_floor cuts its portal. (The floor button's two are made of the game's icons:
# button_icons())
SIGN_ICONS = {
    "catapult_sign": ("cmd_catapult", 60),        # ride the faith plate (catapult_ride)
    "laser_cube_sign": ("cmd_laser_cube", 54),    # look while the bot carries a reflection cube: bend the laser
}
SIGN_MAX = 78      # and its longer side at most this long: the game's own command icons' pictures span 70..89
SIGN_GROW = 0.5    # the signs' thin strokes thickened by this much (128-pixel units) to weigh like the game's icons


def sign_icons():
    """the ping menu's, the pings' and the stack box's icons made of the test chambers' signs: the game's command-icon
    look (rounded_base) with the sign's pictogram as large as the diamond takes it. The fit is in the diamond's own
    axes (u = x + y, v = x - y): the pictogram's ink spans a range in each, the diamond holds a half-range of
    the room in both, so the scale is the room over the larger half-range and the centre the middle of both ranges.
    The strokes are thickened (SIGN_GROW), then the edges made crisp again"""
    from PIL import Image, ImageChops, ImageDraw, ImageFilter
    S = 4
    for asset, (material, room) in SIGN_ICONS.items():
        im = rounded_base(S)
        W = im.size[0]
        c = W / 2
        sign = Image.open(os.path.join(ss.ROOT, "tools", "assets", asset + ".png")).convert("L")
        bb = sign.point(lambda v: 255 if v >= 128 else 0).getbbox()
        sign = sign.crop(bb)
        ink = [(x, y) for y in range(sign.size[1]) for x in range(sign.size[0]) if sign.getpixel((x, y)) >= 128]
        us = [x + y for x, y in ink]
        vs = [x - y for x, y in ink]
        half = max(max(us) - min(us), max(vs) - min(vs)) / 2 + 1
        k = min((room - SIGN_GROW) / half, SIGN_MAX / max(sign.size))   # 128-pixel units per sign pixel
        u0, v0 = (max(us) + min(us)) / 2, (max(vs) + min(vs)) / 2
        x0, y0 = (u0 + v0) / 2, (u0 - v0) / 2                                 # the sign's own centre, sign pixels
        w, h = round(sign.size[0] * k * S), round(sign.size[1] * k * S)
        g = round(SIGN_GROW * S)
        big = Image.new("L", (w + 4 * g, h + 4 * g), 0)                         # room for the strokes to grow
        big.paste(sign.resize((w, h), Image.LANCZOS), (2 * g, 2 * g))
        big = big.filter(ImageFilter.MaxFilter(2 * g + 1)).filter(ImageFilter.GaussianBlur(g / 2))
        big = big.point(lambda v: max(0, min(255, (v - 128) * 2 + 128)))       # crisp again
        mask = Image.new("L", (W, W), 0)
        mask.paste(big, (round(c - (x0 + 0.5) * k * S) - 2 * g, round(c - (y0 + 0.5) * k * S) - 2 * g))
        room = Image.new("L", (W, W), 0)
        R = 55
        ImageDraw.Draw(room).polygon([(c, c - R * S), (c + R * S, c), (c, c + R * S), (c - R * S, c)], fill=255)
        im.paste(Image.new("RGBA", (W, W), (14, 14, 16, 255)), (0, 0), ImageChops.multiply(mask, room))
        ss.material(material, im.resize((128, 128), Image.LANCZOS), True)


def game_part(name, box, keep):
    """a piece of one of the game's command icons (assets/<name>.png, 128 pixels): the pixels of box (128-pixel units)
    not reachable from its edges over background, where keep(grey) says what is the piece's own (its ink)"""
    from PIL import Image, ImageDraw
    src = Image.open(os.path.join(ss.ROOT, "tools", "assets", name + ".png")).convert("RGBA").crop(box)
    m = src.convert("L").point(lambda v: 255 if keep(v) else 0)
    w, h = m.size
    for p in [(x, y) for x in range(w) for y in (0, h - 1)] + [(x, y) for y in range(h) for x in (0, w - 1)]:
        if m.getpixel(p) == 0:
            ImageDraw.floodfill(m, p, 128)
    src.putalpha(m.point(lambda v: 0 if v == 128 else 255))
    return src


def game_cube():
    """box_pickup's cube: inside its white outline (35..70 x 62..95, corners rounded 4), the outline drawn again over
    the left side where the carrying hand covers it"""
    from PIL import Image, ImageDraw
    S = 4
    src = Image.open(os.path.join(ss.ROOT, "tools", "assets", "box_pickup.png")).convert("RGBA")
    src = src.crop((34, 61, 72, 97)).resize((38 * S, 36 * S), Image.LANCZOS)
    box = [S, S, 37 * S - 1, 35 * S - 1]
    m = Image.new("L", src.size, 0)
    ImageDraw.Draw(m).rounded_rectangle(box, radius=4 * S, fill=255)
    src.putalpha(m)
    ImageDraw.Draw(src).rounded_rectangle(box, radius=4 * S, outline=(255, 255, 255, 255), width=round(1.6 * S))
    return src.resize((38, 36), Image.LANCZOS)


def button_icons():
    """the floor button's two icons, put together from the game's own command icons so they read as the same set:
    button_press's button (its arrow left out) with box_pickup's cube over it (the bot carries a cube: put it on) or
    move_here's figure standing on it (empty hands: stand on it)"""
    from PIL import Image
    S = 4
    dark = lambda v: v < 90
    button = game_part("button_press", (22, 47, 107, 96), dark)
    figure = game_part("move_here", (44, 14, 81, 80), dark)   # down to its feet, above the target rings
    cube = game_cube()

    def place(im, p, cx, cy, k):   # p's centre at (cx, cy), scaled k; 128-pixel units
        w, h = round(p.width * k * S), round(p.height * k * S)
        im.alpha_composite(p.resize((w, h), Image.LANCZOS), (round(cx * S - w / 2), round(cy * S - h / 2)))

    for material, parts in (("cmd_floor_put", ((button, 64, 80, 0.86), (cube, 64, 40, 1.05))),
                            ("cmd_floor_stand", ((button, 64, 84, 0.8), (figure, 64, 45, 0.86)))):
        im = rounded_base(S)
        for p in parts:
            place(im, *p)
        ss.material(material, im.resize((128, 128), Image.LANCZOS), True)


def countdown_icons():
    """the ping menu's n-second wait for n = 4..9, like the game's countdown_1..3: the game's stopwatch with the digit
    erased (assets/countdown_face.png, from vgui/hud/commands/countdown_3) and the digit in Arial Black, which matches
    the game's 1..3 (34 px tall, centred where theirs are)"""
    from PIL import Image, ImageDraw, ImageFont
    face = Image.open(os.path.join(ss.ROOT, "tools", "assets", "countdown_face.png")).convert("RGBA")
    fontpath = os.path.join(os.environ.get("WINDIR", r"C:\Windows"), "Fonts", "ariblk.ttf")
    K = 8
    probe = ImageFont.truetype(fontpath, 10 * K)
    bb = ImageDraw.Draw(Image.new("L", (8, 8))).textbbox((0, 0), "3", font=probe)
    font = ImageFont.truetype(fontpath, int(10 * K * 34 * K / (bb[3] - bb[1])))
    for n in range(4, 10):
        big = Image.new("L", (128 * K, 128 * K), 0)
        d = ImageDraw.Draw(big)
        bb = d.textbbox((0, 0), str(n), font=font)
        cx, cy = 64 * K, 69 * K   # the digit box of the game's icons: x 50..77, y 52..85
        d.text((cx - (bb[0] + bb[2]) / 2, cy - (bb[1] + bb[3]) / 2), str(n), font=font, fill=255)
        im = face.copy()
        im.paste((255, 255, 255, 255), (0, 0), big.resize((128, 128), Image.LANCZOS))
        ss.material("countdown_%d" % n, im, True)


def main():
    keycap()
    countdown_icons()
    lever_icon()
    portal_icon(1)
    portal_icon(2)
    sign_icons()
    button_icons()
    out = []
    # the element itself: the bottom strip of the screen, no background (the boxes paint their own)
    out.append('\t"ChallengeStats"\n\t{\n\t\t"fieldName"\t\t"ChallengeStats"\n\t\t"xpos"\t\t"0"\n\t\t"ypos"\t\t"r%d"\n'
               '\t\t"wide"\t\t"f0"\n\t\t"tall"\t\t"%d"\n\t\t"paintbackground"\t\t"0"\n\t}' % (PANEL_TALL, PANEL_TALL))
    # The element is the game's own: single-player challenge mode uses this file too. Its default state here is the
    # stock box (portal2_dlc1 hud_challenge_stats_panel.res + HudLayout: r145 r50, 135 x 45, "Portals" / "Time" rows);
    # in solo co-op the plugin (solo_hud) hides the time row and the tall box, shows the one-row box (CounterBg)
    # where it always was (5 above the bottom), moves the portals row down onto it (plugin: CounterPlace, the row's y
    # COOP_ROW_Y) and sets the label to "스왑:".
    sy = PANEL_TALL - 50
    out.append(image("StockBg", "r145", sy, 135, 45, fill=BG, z=0, visible="1"))
    out.append(image("CounterBg", "r145", PANEL_TALL - 30, 135, 25, fill=BG, z=0))
    out.append(label("PortalsLabel", "r140", sy + 5, 98, 15, "#P2ChallengeStats_Portals", visible="1", z=1))
    out.append(label("PortalCountLabel", "r52", sy + 5, 37, 15, "0", align="east", visible="1", z=1))
    out.append(label("TimeLabel", "r140", sy + 25, 55, 15, "#P2ChallengeStats_Time", visible="1", z=1))
    out.append(label("TimeCountLabel", "r90", sy + 25, 75, 15, "00:00", align="east", visible="1", z=1))
    # stack box
    out.append(image("SkBg", BOX_X, BOX_Y, BOX_W, BOX_H, fill=BG, z=0))
    tx = BOX_X + PAD
    out.append(label("SkTitle", tx, ROW_TITLE, 120, 15, "행동 쌓기", z=2))
    out.append(label("SkTitleRun", tx, ROW_TITLE, 120, 15, "행동 실행", color="255 220 120 255", z=2))
    for n in range(1, 10):   # the countdown before zero, right after the title
        out.append(image("SkCd%d" % n, tx + 64, ROW_TITLE - 4, 22, 22, img=CD_ICONS[n - 1], z=2))
    out.append(image("SkUBg", BOX_X, BOX_Y2, BOX_W, BOX_H2, fill=BG, z=0))
    out.append(label("SkUTitle", tx, ROW_TITLE2, 120, 15, "행동 쌓기", z=2))
    out.append(label("SkUTitleRun", tx, ROW_TITLE2, 120, 15, "행동 실행", color="255 220 120 255", z=2))
    for n in range(1, 10):
        out.append(image("SkUCd%d" % n, tx + 64, ROW_TITLE2 - 4, 22, 22, img=CD_ICONS[n - 1], z=2))
    # over the box while the ping menu points at the wait (the plugin shows it): the wheel sets its seconds
    out.append(image("SkWheelBg", BOX_X, BOX_Y - 24, BOX_W, 20, fill=BG, z=0))
    out.append(label("SkWheel", tx, BOX_Y - 21, BOX_W - 2 * PAD, 15, "휠: 대기 시간 · 메뉴 키를 놓아 추가",
                     color="255 220 120 255", z=2))
    out.append(image("SkUWheelBg", BOX_X, BOX_Y2 - 24, BOX_W, 20, fill=BG, z=0))
    out.append(label("SkUWheel", tx, BOX_Y2 - 21, BOX_W - 2 * PAD, 15, "휠: 대기 시간 · 메뉴 키를 놓아 추가",
                     color="255 220 120 255", z=2))
    out.append(label("SkEmpty", tx, ROW_ICONS + 4, BOX_W - 2 * PAD, 15, "핑으로 행동을 추가", color="170 176 184 255", z=2))
    for i in range(SLOTS):
        x = tx + (i % PER_ROW) * STEP
        y = ROW_ICONS_UP if i < PER_ROW else ROW_ICONS
        for t, icon in enumerate(ICONS):
            out.append(image("Sk%d_%d" % (i, t), x, y, ICON, ICON, img=icon, z=2))
            out.append(image("Sk%d_%dR" % (i, t), x, y, ICON, ICON, img=icon, z=2, tint=TINT_RUN))
            out.append(image("Sk%d_%dD" % (i, t), x, y, ICON, ICON, img=icon, z=2, tint=TINT_DONE))
    # hint row: [N] 실행   [B] 취소   (running: [B] 취소 only)
    hx = tx
    out.append(image("SkHintCd", hx, ROW_HINT - 1, 15, 15, img="solo/stack_key", z=2))
    out.append(label("SkHintCdN", hx, ROW_HINT, 15, 13, "N", align="center", color="20 20 22 255", z=3))
    out.append(label("SkHintRun", hx + 18, ROW_HINT, 40, 13, "실행", color="210 214 220 255", z=2))
    kx = hx + 64
    out.append(image("SkHintKey", kx, ROW_HINT - 1, 15, 15, img="solo/stack_key", z=2))
    out.append(label("SkHintKeyB", kx, ROW_HINT, 15, 13, "B", align="center", color="20 20 22 255", z=3))
    out.append(label("SkHintCancel", kx + 18, ROW_HINT, 40, 13, "취소", color="210 214 220 255", z=2))
    # while running only the cancel key, at the start of the row
    out.append(image("SkRunKey", hx, ROW_HINT - 1, 15, 15, img="solo/stack_key", z=2))
    out.append(label("SkRunKeyB", hx, ROW_HINT, 15, 13, "B", align="center", color="20 20 22 255", z=3))
    out.append(label("SkRunCancel", hx + 18, ROW_HINT, 40, 13, "취소", color="210 214 220 255", z=2))
    text = ('"Resource/UI/hud_challenge_stats_panel.res"\n{\n'
            '\t// solo co-op (tools/stackhud.py): the swap counter (lower right) and the action stack box (lower left)\n'
            + "\n\n".join(out) + "\n}\n")
    with open(RES, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print("wrote", RES, "-", text.count("ControlName"), "controls")


if __name__ == "__main__":
    main()

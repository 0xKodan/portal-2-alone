#!/usr/bin/env python3
"""Action stack HUD (lower left) + the no-swap badge (upper left; Nsb00.. frames, tools/badgefizzle.py), both children of the game's challenge-stats HUD
element. Writes mod/vpk/resource/ui/hud_challenge_stats_panel.res and the key-cap picture.

The element is stretched over the bottom of the screen (no background of its own); every picture the stack box can
show is a child here, hidden, and the plugin switches them by name (solo_stackhud, plugin/solo_radial.cpp):
  SkBg SkTitle SkTitleRun SkCd1..9 SkEmpty SkWheelBg SkWheel (the ping menu's wait: "the wheel sets the seconds") SkHintCd SkHintCdN SkHintRun SkHintKey SkHintKeyB SkHintCancel
  SkRunKey SkRunKeyB SkRunCancel (the cancel key while running)
  Shb00..  the B key's hold fill behind its hint, growing left to right (not Sk*: the box refresh leaves it alone)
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
import vguitex as ss  # noqa: E402  (material, paths)
import badgefizzle  # noqa: E402  (the no-swap badge's frames)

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
# 20: ride the faith plate (catapult_ride), 21 / 22: a floor button - put a cube on it / stand on it,
# 23: look with a reflection cube in hand (art_icons())
ICONS += ["solo/cmd_catapult", "solo/cmd_floor_put", "solo/cmd_floor_stand", "solo/cmd_laser_cube"]
# 24: the bot dies (bot_die: goo / a deadly pit's menu), 25: ride the funnel (funnel_ride)
ICONS += ["solo/cmd_bot_die", "solo/cmd_funnel_ride"]
# the no-swap badge (upper left: the portal gun fills the lower right): one panel per frame (tools/badgefizzle.py), the
# badge BADGE units wide in a canvas 1.6 times that (room for the drift, the halo and the falling fragments)
BADGE = 30
BADGE_BOX = 48
BADGE_EDGE = 2            # the canvas this far from the screen's left and top edges
PANEL_TALL = 480          # the element: the whole screen (480 units tall), no background; the boxes keep to the bottom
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
# the B key's hold fill (the hint row): steps, its full width (the key cap and "Undo" with a little room), colour
HOLD_STEPS = 20
HOLD_W = 80
HOLD_FILL = "205 208 214 85"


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
    """"the bot's portal <n>" for the ping menu's two portal wedges (mod/scripts/radialmenu_solo.txt) and the stack box:
    the game's command-icon look with the game's own wall portal and the number. The portal is cut out of
    vgui/hud/commands/portal_place_wall (assets/portal_place_wall.png): everything inside its outer edge, the bright
    middle and the ring's shine included, so it reads as the same portal the game's icons show; the number is
    assets/portal_digit_<n>.png"""
    from PIL import Image, ImageDraw, ImageFilter
    S = 4
    im = rounded_base(S)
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
    # the number: its ink baked once as a full-size mask (Pretendard Bold, 52 px at 128, centred 20 right of the middle)
    digit = Image.open(os.path.join(ss.ROOT, "tools", "assets", "portal_digit_%d.png" % n)).convert("L")
    im.paste(Image.new("RGBA", im.size, ink), (0, 0), digit)
    ss.material("cmd_portal%d" % n, im.resize((128, 128), Image.LANCZOS), True)


# Drawn pictograms (generated in the game's command-icon style, then their ink kept as a 512-pixel mask in
# assets/<name>_art.png, the drawing's diamond edge at a half-diagonal of 256; a grey part, like the lever's ghosted
# old place, is kept as partial ink by how far it goes from the drawing's own background toward black): -> material
ART_ICONS = {
    "floor_put_art": "cmd_floor_put",       # a floor button while the bot carries a cube: the cube goes down onto it
    "floor_stand_art": "cmd_floor_stand",   # a floor button with empty hands: the figure stands on it (floor_put's
                                            # button with the game's move_here figure, 0.92 times, on its top; the
                                            # button's cap is pressed down 16 of its 512 px so it sinks under the weight)
    "catapult_ride_art": "cmd_catapult",    # ride the faith plate (catapult_ride): flung off the tilted plate
    "lever_pull_art": "cmd_lever",          # pull the lever (lever_pull): its stick swung over, the old place ghosted
    "funnel_ride_art": "cmd_funnel_ride",   # ride the excursion funnel: floating up through its rings (its chamber sign)
    "laser_cube_art": "cmd_laser_cube",     # look while the bot carries a reflection cube: the cube bends the laser
    "follow_art": "cmd_follow",             # follow the human (the ping menu's wait wedge outside stack mode): a walking
                                            # pair, the bot ghosted grey behind the human (made with Codex)
    "follow_stop_art": "cmd_follow_stop",   # stop following (the same wedge while the bot follows): follow_art
                                            # a little ghosted (0.75) under a thin X
    "bot_die_art": "cmd_bot_die",           # the bot dies (bot_die: goo / a deadly pit's menu): the chamber signs'
                                            # goo pictogram (materials/signage/signage_overlay_toxic), its frame cut off
}


def art_icons():
    """the drawn pictograms' ink on rounded_base, so the diamond, its edge and its grey are the set's own: the mask is
    scaled so the drawing's diamond edge lands on rounded_base's (a half-diagonal of 62)"""
    from PIL import Image
    S = 4
    for asset, material in ART_ICONS.items():
        im = rounded_base(S)
        W = im.size[0]
        art = Image.open(os.path.join(ss.ROOT, "tools", "assets", asset + ".png")).convert("L")
        w = round(art.size[0] * (62 * S) / (art.size[0] / 2))
        mask = Image.new("L", (W, W), 0)
        mask.paste(art.resize((w, w), Image.LANCZOS), (round((W - w) / 2),) * 2)
        im.paste(Image.new("RGBA", (W, W), (14, 14, 16, 255)), (0, 0), mask)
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
    portal_icon(1)
    portal_icon(2)
    art_icons()
    nframes = badgefizzle.frames(ss.material)
    out = []
    # the element itself: the whole screen, no background (the boxes paint their own)
    out.append('\t"ChallengeStats"\n\t{\n\t\t"fieldName"\t\t"ChallengeStats"\n\t\t"xpos"\t\t"0"\n\t\t"ypos"\t\t"r%d"\n'
               '\t\t"wide"\t\t"f0"\n\t\t"tall"\t\t"%d"\n\t\t"paintbackground"\t\t"0"\n\t}' % (PANEL_TALL, PANEL_TALL))
    # The element is the game's own: single-player challenge mode uses this file too. Its default state here is the
    # stock box (portal2_dlc1 hud_challenge_stats_panel.res + HudLayout: r145 r50, 135 x 45, "Portals" / "Time" rows);
    # in solo co-op the plugin (solo_hud) hides the time row and the tall box, shows the one-row box (CounterBg)
    # where it always was (5 above the bottom), moves the portals row down onto it (plugin: CounterPlace, the row's y
    # COOP_ROW_Y) and sets the label to #Solo_Swaps (tools/lang.py).
    sy = PANEL_TALL - 50
    out.append(image("StockBg", "r145", sy, 135, 45, fill=BG, z=0, visible="1"))
    out.append(image("CounterBg", "r145", PANEL_TALL - 30, 135, 25, fill=BG, z=0))
    out.append(label("PortalsLabel", "r140", sy + 5, 98, 15, "#P2ChallengeStats_Portals", visible="1", z=1))
    out.append(label("PortalCountLabel", "r52", sy + 5, 37, 15, "0", align="east", visible="1", z=1))
    out.append(label("TimeLabel", "r140", sy + 25, 55, 15, "#P2ChallengeStats_Time", visible="1", z=1))
    out.append(label("TimeCountLabel", "r90", sy + 25, 75, 15, "00:00", align="east", visible="1", z=1))
    # the no-swap badge: Nsb00 the badge, the last its dashed outline, the rest its fizzle (the plugin shows one)
    for i in range(nframes):
        out.append(image("Nsb%02d" % i, BADGE_EDGE, BADGE_EDGE, BADGE_BOX, BADGE_BOX, img="solo/nsb_%02d" % i, z=3))
    # stack box
    out.append(image("SkBg", BOX_X, BOX_Y, BOX_W, BOX_H, fill=BG, z=0))
    tx = BOX_X + PAD
    out.append(label("SkTitle", tx, ROW_TITLE, 120, 15, "#Solo_StackTitle", z=2))
    out.append(label("SkTitleRun", tx, ROW_TITLE, 120, 15, "#Solo_StackTitleRun", color="255 220 120 255", z=2))
    for n in range(1, 10):   # the countdown before zero, right after the title
        out.append(image("SkCd%d" % n, tx + 64, ROW_TITLE - 4, 22, 22, img=CD_ICONS[n - 1], z=2))
    out.append(image("SkUBg", BOX_X, BOX_Y2, BOX_W, BOX_H2, fill=BG, z=0))
    out.append(label("SkUTitle", tx, ROW_TITLE2, 120, 15, "#Solo_StackTitle", z=2))
    out.append(label("SkUTitleRun", tx, ROW_TITLE2, 120, 15, "#Solo_StackTitleRun", color="255 220 120 255", z=2))
    for n in range(1, 10):
        out.append(image("SkUCd%d" % n, tx + 64, ROW_TITLE2 - 4, 22, 22, img=CD_ICONS[n - 1], z=2))
    # over the box while the ping menu points at the wait (the plugin shows it): the wheel sets its seconds
    out.append(image("SkWheelBg", BOX_X, BOX_Y - 24, BOX_W, 20, fill=BG, z=0))
    out.append(label("SkWheel", tx, BOX_Y - 21, BOX_W - 2 * PAD, 15, "#Solo_StackWheel",
                     color="255 220 120 255", z=2))
    out.append(image("SkUWheelBg", BOX_X, BOX_Y2 - 24, BOX_W, 20, fill=BG, z=0))
    out.append(label("SkUWheel", tx, BOX_Y2 - 21, BOX_W - 2 * PAD, 15, "#Solo_StackWheel",
                     color="255 220 120 255", z=2))
    out.append(label("SkEmpty", tx, ROW_ICONS + 4, BOX_W - 2 * PAD, 15, "#Solo_StackEmpty", color="170 176 184 255", z=2))
    for i in range(SLOTS):
        x = tx + (i % PER_ROW) * STEP
        y = ROW_ICONS_UP if i < PER_ROW else ROW_ICONS
        for t, icon in enumerate(ICONS):
            out.append(image("Sk%d_%d" % (i, t), x, y, ICON, ICON, img=icon, z=2))
            out.append(image("Sk%d_%dR" % (i, t), x, y, ICON, ICON, img=icon, z=2, tint=TINT_RUN))
            out.append(image("Sk%d_%dD" % (i, t), x, y, ICON, ICON, img=icon, z=2, tint=TINT_DONE))
    # hint row: [N] Run   [B] Cancel   (running: [B] Stop only); the texts are #tokens (tools/lang.py). N and B are the
    # default keys: the plugin writes the keys the player bound onto the caps (solo_radial.cpp StackKeyLabels)
    hx = tx
    out.append(image("SkHintCd", hx, ROW_HINT - 1, 15, 15, img="solo/stack_key", z=2))
    out.append(label("SkHintCdN", hx, ROW_HINT, 15, 13, "N", align="center", color="20 20 22 255", z=3))
    out.append(label("SkHintRun", hx + 18, ROW_HINT, 44, 13, "#Solo_StackRun", color="210 214 220 255", z=2))
    kx = hx + 64
    out.append(image("SkHintKey", kx, ROW_HINT - 1, 15, 15, img="solo/stack_key", z=2))
    out.append(label("SkHintKeyB", kx, ROW_HINT, 15, 13, "B", align="center", color="20 20 22 255", z=3))
    out.append(label("SkHintCancel", kx + 18, ROW_HINT, 60, 13, "#Solo_StackCancel", color="210 214 220 255", z=2))
    # B held while stacking (empties the stack at SOLO_STOP_HOLD_SECS): a light grey fill grows left to right behind
    # the key and its text, one panel per step (the plugin shows one at a time: solo_stackhold, HoldFrame). Not named
    # Sk*: the script's box refresh ("Sk*=0") would hide it in the middle of the hold.
    for i in range(HOLD_STEPS):
        w = max(1, round(HOLD_W * (i + 1) / HOLD_STEPS))
        out.append(image("Shb%02d" % i, kx - 3, ROW_HINT - 3, w, 19, fill=HOLD_FILL, z=1))
    # while running only the stop key, at the start of the row (stops the run, the stack stays)
    out.append(image("SkRunKey", hx, ROW_HINT - 1, 15, 15, img="solo/stack_key", z=2))
    out.append(label("SkRunKeyB", hx, ROW_HINT, 15, 13, "B", align="center", color="20 20 22 255", z=3))
    out.append(label("SkRunCancel", hx + 18, ROW_HINT, 60, 13, "#Solo_StackStop", color="210 214 220 255", z=2))
    text = ('"Resource/UI/hud_challenge_stats_panel.res"\n{\n'
            '\t// solo co-op (tools/stackhud.py): the swap counter (lower right) and the action stack box (lower left)\n'
            + "\n\n".join(out) + "\n}\n")
    with open(RES, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print("wrote", RES, "-", text.count("ControlName"), "controls")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Action stack HUD (lower left) + the swap counter (lower right), both children of the game's challenge-stats HUD
element. Writes mod/vpk/resource/ui/hud_challenge_stats_panel.res and the key-cap picture.

The element is stretched over the bottom of the screen (no background of its own); every picture the stack box can
show is a child here, hidden, and the plugin switches them by name (solo_stackhud, plugin/solo_radial.cpp):
  SkBg SkTitle SkTitleRun SkCd1..3 SkEmpty SkHintCd SkHintRun SkHintKey SkHintKeyB SkHintCancel
  SkRunKey SkRunKeyB SkRunCancel (the cancel key while running)
  Sk<slot>_<type>   one ping icon per slot and type (the game's own radial menu icons, vgui/hud/commands/*)
  Sk<slot>_Cur      the frame behind the action being done
  Sk<slot>_Done     the shade over a finished action
Run: python -I tools/stackhud.py   (then tools/makevpk.py)
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import statsscreens as ss  # noqa: E402  (write_vtf_rgba, paths)

RES = os.path.join(ss.ROOT, "mod", "vpk", "resource", "ui", "hud_challenge_stats_panel.res")
SLOTS = 8
# icon order = the type numbers the script sends (stack.nut SOLO_STACK_ICONS)
ICONS = ["button_press", "move_here", "portal_place_floor", "portal_place_wall", "portal_enter_floor",
         "portal_exit_floor", "box_pickup", "box_drop", "generic_look"]
PANEL_TALL = 150          # the element: the bottom 150 units of the screen, full width
BG = "0 0 0 180"          # the swap counter's own box colour
FONT = "GamerTag"         # the swap counter's font

# stack box geometry (units of the element; the counter box sits 5 above the bottom, so does this one)
BOX_X, BOX_W, BOX_H = 10, 216, 70
BOX_Y = PANEL_TALL - 5 - BOX_H
PAD = 6
ICON = 24
STEP = ICON + 2
ROW_TITLE = BOX_Y + 5
ROW_ICONS = BOX_Y + 23
ROW_HINT = BOX_Y + 52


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


def image(name, x, y, w, h, img=None, fill=None, z=None, visible="0"):
    kv = {"scaleImage": "1", "visible": visible}
    if img:
        kv["image"] = img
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


def main():
    keycap()
    out = []
    # the element itself: the bottom strip of the screen, no background (the boxes paint their own)
    out.append('\t"ChallengeStats"\n\t{\n\t\t"fieldName"\t\t"ChallengeStats"\n\t\t"xpos"\t\t"0"\n\t\t"ypos"\t\t"r%d"\n'
               '\t\t"wide"\t\t"f0"\n\t\t"tall"\t\t"%d"\n\t\t"paintbackground"\t\t"0"\n\t}' % (PANEL_TALL, PANEL_TALL))
    # swap counter (lower right, where it was: 135 x 25, 5 above the bottom, 10 from the right)
    cy = PANEL_TALL - 5 - 25
    out.append(image("CounterBg", "r145", cy, 135, 25, fill=BG, z=0, visible="1"))
    out.append(label("PortalsLabel", "r140", cy + 5, 98, 15, "스왑:", visible="1", z=1))
    out.append(label("PortalCountLabel", "r52", cy + 5, 37, 15, "0", align="east", visible="1", z=1))
    out.append(label("TimeLabel", 4000, 0, 10, 10, ""))
    out.append(label("TimeCountLabel", 4000, 0, 10, 10, ""))
    # stack box
    out.append(image("SkBg", BOX_X, BOX_Y, BOX_W, BOX_H, fill=BG, z=0))
    tx = BOX_X + PAD
    out.append(label("SkTitle", tx, ROW_TITLE, 120, 15, "행동 쌓기", z=2))
    out.append(label("SkTitleRun", tx, ROW_TITLE, 120, 15, "행동 실행", color="255 220 120 255", z=2))
    for n in (1, 2, 3):   # the countdown before zero, right after the title
        out.append(image("SkCd%d" % n, tx + 64, ROW_TITLE - 4, 22, 22, img="hud/commands/countdown_%d" % n, z=2))
    out.append(label("SkEmpty", tx, ROW_ICONS + 4, BOX_W - 2 * PAD, 15, "핑으로 행동을 추가", color="170 176 184 255", z=2))
    for i in range(SLOTS):
        x = tx + i * STEP
        out.append(image("Sk%d_Cur" % i, x - 2, ROW_ICONS - 2, ICON + 4, ICON + 4, fill="255 220 120 230", z=1))
        for t, icon in enumerate(ICONS):
            out.append(image("Sk%d_%d" % (i, t), x, ROW_ICONS, ICON, ICON, img="hud/commands/" + icon, z=2))
        out.append(image("Sk%d_Done" % i, x, ROW_ICONS, ICON, ICON, fill="0 0 0 160", z=3))
    # hint row: [countdown icon] 실행   [B] 취소   (running: [B] 취소 only)
    hx = tx
    out.append(image("SkHintCd", hx, ROW_HINT - 1, 15, 15, img="hud/commands/countdown", z=2))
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

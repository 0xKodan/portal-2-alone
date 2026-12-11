#!/usr/bin/env python3
"""Dump one co-op map's puzzle entities (name, origin, outputs) for writing hint data (solo/hints/<map>.nut).

Reads the BSP entity lump the same way tools/chamber_scan.py does (loose maps or VPKs). Prints the entities that
puzzles are built from, one per line, with their outputs indented under them.

usage: python -I tools/entdump.py mp_coop_doors [--all] [--class prop_button,...]
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import chamber_scan as cs  # noqa: E402

GAME = r"C:/Program Files (x86)/Steam/steamapps/common/Portal 2"

PUZZLE = {
    "prop_button", "prop_under_button", "prop_floor_button", "prop_floor_cube_button", "prop_floor_ball_button",
    "prop_under_floor_button", "prop_weighted_cube", "prop_monster_box", "item_dropper_cube", "trigger_catapult",
    "prop_wall_projector", "prop_tractor_beam", "info_paint_sprayer", "env_portal_laser", "prop_laser_catcher",
    "prop_laser_relay", "prop_testchamber_door", "linked_portal_door", "prop_portal", "info_coop_spawn",
    "logic_coop_manager", "func_portal_bumper", "trigger_portal_cleanser", "prop_linked_portal_door",
    "info_player_ping_detector", "npc_portal_turret_floor", "prop_indicator_panel", "func_movelinear",
    "func_door", "func_rotating", "trigger_multiple", "trigger_once", "point_viewcontrol_multiplayer",
    "prop_exploding_futbol", "prop_glass_futbol", "func_noportal_volume", "func_portal_detector",
    "trigger_playerteam", "prop_paint_bomb", "prop_hard_light_bridge", "env_instructor_hint",
}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("map")
    ap.add_argument("--all", action="store_true", help="every entity, not only the puzzle classes")
    ap.add_argument("--class", dest="cls", default="", help="comma-separated classnames only")
    a = ap.parse_args()
    found, _ = cs.discover(GAME)
    if a.map not in found:
        sys.exit("map not found: " + a.map)
    _, text = cs.read_entity_lump(found[a.map][0])
    only = set(c for c in a.cls.split(",") if c)
    for kv in cs.parse_entities(text):
        d = {}
        outs = []
        for k, v in kv:
            if k.startswith("On") or k.startswith("Out"):
                outs.append((k, v))
            else:
                d.setdefault(k, v)
        c = d.get("classname", "?")
        if only and c not in only:
            continue
        if not only and not a.all and c not in PUZZLE:
            continue
        extra = []
        for k in ("model", "spawnflags", "istimer", "delay", "StartEnabled", "StartDisabled", "parentname",
                  "linkage_id", "Linkage", "PortalTwo", "Activated", "CubeType", "skin", "filtername", "team",
                  "hint_caption"):
            if k in d:
                extra.append("%s=%s" % (k, d[k]))
        print("%s %r @ %s %s" % (c, d.get("targetname", ""), d.get("origin", "-"), " ".join(extra)))
        for k, v in outs:
            print("    %s -> %s" % (k, v.replace("\x1b", ",")))


if __name__ == "__main__":
    main()

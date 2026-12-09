#!/usr/bin/env python3
"""Portal 2 co-op chamber pre-analysis.

Reads the game's VPK archives and loose BSP files (read only), parses the
entity lump of every official co-op chamber and writes:

  tools/out/chambers.md    Korean summary table + risk score + playtest checklist
  tools/out/chambers.json  raw extracted data

(tools/out/ is not tracked: rerun the scan instead of keeping its output in git.)

Standard library only. Intended invocation:

  python -I tools/chamber_scan.py [--game "<Portal 2 dir>"] [--out <output dir>]

Nothing under the game folder is ever opened for writing.
"""

from __future__ import annotations

import argparse
import json
import lzma
import os
import re
import struct
import sys
from collections import Counter, OrderedDict

DEFAULT_GAME = r"C:\Program Files (x86)\Steam\steamapps\common\Portal 2"

# Search roots in engine priority order (highest first). DLC folders are
# mounted above portal2; `update` sits above everything. portal2_dlc3 is the
# mod's own slot, so it is deliberately not scanned (official content only).
SEARCH_ROOTS = ["update", "portal2_dlc2", "portal2_dlc1", "portal2"]

# ---------------------------------------------------------------------------
# Expected chamber list
# ---------------------------------------------------------------------------

COURSES = OrderedDict([
    ("0", ("캘리브레이션", ["start"])),
    ("1", ("Team Building", ["doors", "race_2", "laser_2", "rat_maze",
                             "laser_crusher", "teambts"])),
    ("2", ("Mass and Velocity", ["fling_3", "infinifling_train", "come_along",
                                 "fling_1", "catapult_1", "multifling_1",
                                 "fling_crushers", "fan"])),
    ("3", ("Hard-Light Surfaces", ["wall_intro", "wall_2", "catapult_wall_intro",
                                   "wall_block", "catapult_2", "turret_walls",
                                   "turret_ball", "wall_5"])),
    ("4", ("Excursion Funnels", ["tbeam_redirect", "tbeam_drill",
                                 "tbeam_catch_grind_1", "tbeam_laser_1",
                                 "tbeam_polarity", "tbeam_polarity2",
                                 "tbeam_polarity3", "tbeam_maze", "tbeam_end"])),
    ("5", ("Mobility Gels", ["paint_come_along", "paint_redirect", "paint_bridge",
                             "paint_walljumps", "paint_speed_fling",
                             "paint_red_racer", "paint_speed_catch",
                             "paint_longjump_intro"])),
    ("6", ("Art Therapy", ["separation_1", "tripleaxis", "catapult_catch",
                           "2paints_1bridge", "paint_conversion", "bridge_catch",
                           "laser_tbeam", "paint_rat_maze", "paint_crazy_box"])),
    ("H", ("허브", ["lobby_3"])),
])


def expected_maps():
    out = []
    for course, (cname, maps) in COURSES.items():
        for i, m in enumerate(maps, 1):
            out.append(("mp_coop_" + m, course, cname, i))
    return out


# ---------------------------------------------------------------------------
# VPK v1/v2 directory parsing
# ---------------------------------------------------------------------------

VPK_SIG = 0x55AA1234


class VpkEntry:
    __slots__ = ("path", "crc", "preload", "archive_index", "offset", "length",
                 "dir_path", "data_base")

    def size(self):
        return len(self.preload) + self.length


class Vpk:
    def __init__(self, dir_path):
        self.dir_path = dir_path
        self.prefix = dir_path[:-len("_dir.vpk")]
        self.entries = {}
        with open(dir_path, "rb") as f:
            raw = f.read()
        sig, ver, tree_size = struct.unpack_from("<III", raw, 0)
        if sig != VPK_SIG:
            raise ValueError("not a VPK: %s" % dir_path)
        if ver == 1:
            header = 12
        elif ver == 2:
            header = 28
        else:
            raise ValueError("unsupported VPK version %d" % ver)
        self.version = ver
        data_base = header + tree_size  # archive 0x7fff data lives here
        pos = header

        def cstr():
            nonlocal pos
            end = raw.index(b"\0", pos)
            s = raw[pos:end].decode("utf-8", "replace")
            pos = end + 1
            return s

        while True:
            ext = cstr()
            if not ext:
                break
            while True:
                d = cstr()
                if not d:
                    break
                while True:
                    name = cstr()
                    if not name:
                        break
                    crc, pl, aidx, off, ln, term = struct.unpack_from(
                        "<IHHIIH", raw, pos)
                    pos += 18
                    if term != 0xFFFF:
                        raise ValueError("bad VPK entry terminator in %s" % dir_path)
                    e = VpkEntry()
                    e.crc, e.archive_index, e.offset, e.length = crc, aidx, off, ln
                    e.preload = raw[pos:pos + pl]
                    pos += pl
                    e.dir_path = dir_path
                    e.data_base = data_base
                    full = (name if d == " " else d + "/" + name)
                    if ext != " ":
                        full += "." + ext
                    e.path = full.lower()
                    self.entries[e.path] = e

    def archive_path(self, idx):
        return "%s_%03d.vpk" % (self.prefix, idx)


class Source:
    """Random-access read-only view of a file (loose or inside a VPK)."""

    def __init__(self, kind, path, entry=None, vpk=None):
        self.kind = kind          # "loose" | "vpk"
        self.path = path          # loose path, or VPK dir path
        self.entry = entry
        self.vpk = vpk

    def describe(self, game):
        if self.kind == "loose":
            return os.path.relpath(self.path, game).replace("\\", "/")
        return "%s:%s" % (os.path.relpath(self.path, game).replace("\\", "/"),
                          self.entry.path)

    def size(self):
        if self.kind == "loose":
            return os.path.getsize(self.path)
        return self.entry.size()

    def read(self, offset, n):
        if self.kind == "loose":
            with open(self.path, "rb") as f:
                f.seek(offset)
                return f.read(n)
        e = self.entry
        out = b""
        pl = len(e.preload)
        if offset < pl:
            out += e.preload[offset:offset + n]
            n -= len(out)
            offset = pl
        if n <= 0:
            return out
        rel = offset - pl
        if rel >= e.length:
            return out
        n = min(n, e.length - rel)
        if e.archive_index == 0x7FFF:
            ap, base = e.dir_path, e.data_base + e.offset
        else:
            ap, base = self.vpk.archive_path(e.archive_index), e.offset
        with open(ap, "rb") as f:
            f.seek(base + rel)
            out += f.read(n)
        return out


def discover(game):
    """Return {mapname: [Source, ...]} in priority order, and a log list."""
    found = {}
    log = []
    pat = re.compile(r"^maps/(mp_coop_[^/]+)\.bsp$")
    for root in SEARCH_ROOTS:
        rdir = os.path.join(game, root)
        if not os.path.isdir(rdir):
            continue
        dirvpk = os.path.join(rdir, "pak01_dir.vpk")
        if os.path.isfile(dirvpk):
            try:
                v = Vpk(dirvpk)
                n = 0
                for p, e in v.entries.items():
                    m = pat.match(p)
                    if m:
                        found.setdefault(m.group(1), []).append(
                            Source("vpk", dirvpk, e, v))
                        n += 1
                log.append("%s/pak01_dir.vpk: VPK v%d, %d entries, %d mp_coop BSP"
                           % (root, v.version, len(v.entries), n))
            except (OSError, ValueError) as ex:
                log.append("%s/pak01_dir.vpk: read failed (%s)" % (root, ex))
        mdir = os.path.join(rdir, "maps")
        if os.path.isdir(mdir):
            n = 0
            for fn in sorted(os.listdir(mdir)):
                low = fn.lower()
                if low.startswith("mp_coop_") and low.endswith(".bsp"):
                    found.setdefault(low[:-4], []).append(
                        Source("loose", os.path.join(mdir, fn)))
                    n += 1
            log.append("%s/maps: %d loose mp_coop BSP" % (root, n))
    return found, log


# ---------------------------------------------------------------------------
# BSP entity lump
# ---------------------------------------------------------------------------

def read_entity_lump(src):
    head = src.read(0, 8 + 64 * 16 + 4)
    ident, ver = struct.unpack_from("<4si", head, 0)
    if ident != b"VBSP":
        raise ValueError("not a VBSP file")
    ofs, ln, lver, fourcc = struct.unpack_from("<iiii", head, 8)  # lump 0
    data = src.read(ofs, ln)
    if data[:4] == b"LZMA":
        # Valve LZMA lump header: id, actualSize, lzmaSize, props[5]
        actual, lsize = struct.unpack_from("<II", data, 4)
        props = data[12:17]
        dec = lzma.LZMADecompressor(lzma.FORMAT_RAW, filters=[
            lzma._decode_filter_properties(lzma.FILTER_LZMA1, props)])
        data = dec.decompress(data[17:17 + lsize], actual)
    return ver, data.rstrip(b"\0").decode("latin-1")


_TOKEN = re.compile(r'"([^"]*)"|([{}])', re.S)


def parse_entities(text):
    ents = []
    cur = None
    key = None
    for m in _TOKEN.finditer(text):
        q, br = m.group(1), m.group(2)
        if br == "{":
            cur, key = [], None
        elif br == "}":
            if cur is not None:
                ents.append(cur)
            cur, key = None, None
        elif cur is not None:
            if key is None:
                key = q
            else:
                cur.append((key, q))
                key = None
    return ents


class Ent:
    def __init__(self, kv):
        self.kv = kv
        self.low = {}
        for k, v in kv:
            self.low.setdefault(k.lower(), v)
        self.classname = self.low.get("classname", "").lower()

    def get(self, k, default=""):
        return self.low.get(k.lower(), default)

    def outputs(self):
        """(name, target, input, param, delay, times) for every output."""
        out = []
        for k, v in self.kv:
            sep = "\x1b" if "\x1b" in v else ","
            parts = v.split(sep)
            if len(parts) >= 4 and (sep == "\x1b" or k.lower().startswith("on")):
                parts += [""] * (5 - len(parts))
                out.append((k, parts[0], parts[1], parts[2], parts[3], parts[4]))
        return out


# ---------------------------------------------------------------------------
# Extraction
# ---------------------------------------------------------------------------

PAINT_TYPES = {"0": "파랑(repulsion, 점프)", "1": "반사(reflection, 미사용)",
               "2": "주황(propulsion, 속도)", "3": "흰색(conversion, 포탈)",
               "4": "물(cleansing, 제거)"}
CUBE_TYPES = {"0": "standard", "1": "companion", "2": "reflection",
              "3": "sphere", "4": "antique", "5": "schrodinger"}
TEAMS = {"0": "any", "1": "spectator", "2": "orange(P-body)", "3": "blue(ATLAS)"}

COUNT_CLASSES = [
    "prop_floor_button", "prop_floor_cube_button", "prop_floor_ball_button",
    "prop_button", "prop_under_button",
    "trigger_catapult", "prop_wall_projector", "prop_tractor_beam",
    "info_paint_sprayer", "prop_weighted_cube", "prop_monster_box",
    "npc_portal_turret_floor", "env_portal_laser", "prop_laser_catcher",
    "prop_laser_relay", "trigger_portal_cleanser", "prop_portal",
    "info_coop_spawn", "info_player_ping_detector", "trigger_ping_detector",
    "point_viewcontrol_multiplayer", "logic_coop_manager",
    "trigger_playerteam", "trigger_paint_cleanser", "prop_paint_bomb",
    "env_entity_maker", "prop_linked_portal_door",
]

# A button is "timed" when it ticks (istimer=1) or something reacts to it
# popping back up (OnButtonReset output) — i.e. the effect expires after Delay.
# A bare Delay value alone is not enough: most one-shot buttons use Delay 3.

# logic_coop_manager instances shipped in every chamber (entry/exit airlock,
# branch doors, music, spawn area, hub return, transition). Matched against
# the last '-'-separated part of the targetname (instance prefix stripped).
BOILERPLATE_COOP_MANAGERS = {
    "coopman_airlock_success", "branch_door", "coopman_exit_level",
    "coopman_music_airlock", "coop_man_start_transition", "coop_man_spawn_area",
    "coopmanage_return_hub", "coopman_airlock_camera",
}

# Output names that fire for one specific robot (OnPressedBlue,
# OnStartTouchOrangePlayer, ...).
PLAYER_OUTPUT = re.compile(r"^on\w*(blue|orange)", re.I)


def is_boilerplate_ref(e):
    # Lighting/color-correction relays in every map toggle per-player env.
    return e.classname == "logic_relay" and "environment_" in e.get("targetname").lower()


def fnum(s, default=0.0):
    try:
        return float(s)
    except (TypeError, ValueError):
        return default


def origin(e):
    return e.get("origin", "")


def analyse(ents_raw):
    ents = [Ent(kv) for kv in ents_raw]
    by = {}
    for e in ents:
        by.setdefault(e.classname, []).append(e)
    hist = Counter(e.classname for e in ents)
    counts = {c: hist.get(c, 0) for c in COUNT_CLASSES}

    buttons = []
    for cls in ("prop_button", "prop_under_button"):
        for e in by.get(cls, []):
            delay = fnum(e.get("Delay", "1"), 1.0)
            istimer = e.get("istimer", "0").strip() == "1"
            outs = e.outputs()
            reset = sum(1 for o in outs if o[0].lower() == "onbuttonreset")
            buttons.append(OrderedDict([
                ("class", cls), ("targetname", e.get("targetname")),
                ("origin", origin(e)), ("delay", delay), ("istimer", istimer),
                ("reset_outputs", reset),
                ("timed", istimer or reset > 0),
                ("outputs", ["%s>%s.%s(%s)@%s" % o[:5] for o in outs]),
            ]))
    timed = [b for b in buttons if b["timed"]]

    paints = []
    for e in by.get("info_paint_sprayer", []):
        pt = e.get("PaintType", "0").strip()
        paints.append(OrderedDict([
            ("targetname", e.get("targetname")), ("origin", origin(e)),
            ("painttype", pt), ("paint", PAINT_TYPES.get(pt, "?" + pt)),
            ("start_active", e.get("start_active")),
        ]))
    paint_types = sorted({p["painttype"] for p in paints})
    # Static (baked) paint is not an entity; record the bomb-style hints too.

    cubes = Counter()
    for e in by.get("prop_weighted_cube", []):
        cubes[CUBE_TYPES.get(e.get("CubeType", "0").strip(), e.get("CubeType"))] += 1

    portals = [OrderedDict([
        ("targetname", e.get("targetname")), ("origin", origin(e)),
        ("angles", e.get("angles")), ("portal_two", e.get("PortalTwo")),
        ("linkage_group", e.get("LinkageGroupID")), ("activated", e.get("Activated")),
    ]) for e in by.get("prop_portal", [])]

    spawns = [OrderedDict([
        ("targetname", e.get("targetname")), ("origin", origin(e)),
        ("angles", e.get("angles")),
        ("team", TEAMS.get(e.get("StartingTeam", "0").strip(), e.get("StartingTeam"))),
        ("enabled", e.get("Enabled", e.get("StartDisabled", ""))),
    ]) for e in by.get("info_coop_spawn", [])]

    pingdet = [OrderedDict([
        ("class", e.classname), ("targetname", e.get("targetname")),
        ("origin", origin(e)),
        ("outputs", ["%s>%s.%s(%s)" % (o[0], o[1], o[2], o[3]) for o in e.outputs()]),
    ]) for c in ("info_player_ping_detector", "trigger_ping_detector")
        for e in by.get(c, [])]

    coopmgr = [OrderedDict([
        ("targetname", e.get("targetname")),
        ("boilerplate", e.get("targetname").split("-")[-1].lower()
         in BOILERPLATE_COOP_MANAGERS),
        ("outputs", ["%s>%s.%s(%s)" % (o[0], o[1], o[2], o[3]) for o in e.outputs()]),
    ]) for e in by.get("logic_coop_manager", [])]
    puzzle_mgr = [m for m in coopmgr if not m["boilerplate"]]

    funnels = [OrderedDict([
        ("targetname", e.get("targetname")), ("origin", origin(e)),
        ("linearforce", e.get("linearForce")), ("start_enabled", e.get("StartEnabled")),
    ]) for e in by.get("prop_tractor_beam", [])]

    # Funnel polarity flips: any output that sends SetLinearForce / ReverseBeam / etc.
    funnel_names = {f["targetname"].lower() for f in funnels if f["targetname"]}
    vscripts = Counter()
    player_refs = []       # every !player_blue/!player_orange mention
    player_specific = []   # minus boilerplate, plus On*Blue/On*Orange outputs
    polarity_flips = 0
    for e in ents:
        boiler = is_boilerplate_ref(e)
        for k, v in e.kv:
            kl = k.lower()
            if kl == "vscripts":
                for s in v.split():
                    vscripts[s] += 1
            mention = "!player_blue" in v.lower() or "!player_orange" in v.lower()
            if mention:
                player_refs.append(OrderedDict([
                    ("class", e.classname), ("targetname", e.get("targetname")),
                    ("key", k), ("value", v.replace("\x1b", ",")),
                    ("boilerplate", boiler)]))
            if mention and not boiler:
                player_specific.append(OrderedDict([
                    ("class", e.classname), ("targetname", e.get("targetname")),
                    ("key", k), ("value", v.replace("\x1b", ","))]))
        # On*Blue / On*Orange outputs count only when the entity treats the two
        # robots differently (unpaired output names after folding the colour).
        colour = Counter()
        for k, v in e.kv:
            m = PLAYER_OUTPUT.match(k)
            if m:
                colour[(re.sub("blue|orange", "X", k, flags=re.I).lower(),
                        m.group(1).lower())] += 1
        stems = {st for st, _ in colour}
        if any(colour[(st, "blue")] != colour[(st, "orange")] for st in stems):
            for k, v in e.kv:
                if PLAYER_OUTPUT.match(k):
                    player_specific.append(OrderedDict([
                        ("class", e.classname), ("targetname", e.get("targetname")),
                        ("key", k), ("value", v.replace("\x1b", ","))]))
        for o in e.outputs():
            if o[1].lower() in funnel_names and o[2].lower() in (
                    "setlinearforce", "reverse", "reversebeam"):
                polarity_flips += 1

    return OrderedDict([
        ("entity_count", len(ents)),
        ("counts", counts),
        ("buttons", buttons),
        ("timed_buttons", len(timed)),
        ("paint_sprayers", paints),
        ("paint_types", [PAINT_TYPES.get(p, p) for p in paint_types]),
        ("cube_types", dict(cubes)),
        ("prop_portals", portals),
        ("coop_spawns", spawns),
        ("ping_detectors", pingdet),
        ("coop_managers", coopmgr),
        ("puzzle_coop_managers", len(puzzle_mgr)),
        ("funnels", funnels),
        ("funnel_polarity_outputs", polarity_flips),
        ("vscripts", dict(sorted(vscripts.items()))),
        ("player_refs", player_refs),
        ("player_specific", player_specific),
        ("classname_histogram", dict(sorted(hist.items()))),
    ])


# ---------------------------------------------------------------------------
# Risk heuristic
# ---------------------------------------------------------------------------

RISK_RULES = [
    # (label, function(data) -> points)
    ("타이머 버튼", lambda d: min(d["timed_buttons"], 3) * 3),
    ("캐터펄트", lambda d: (2 if d["counts"]["trigger_catapult"] else 0)
     + (1 if d["counts"]["trigger_catapult"] >= 4 else 0)),
    ("깔때기", lambda d: (2 if d["counts"]["prop_tractor_beam"] else 0)
     + (1 if d["counts"]["prop_tractor_beam"] >= 2 or d["funnel_polarity_outputs"] else 0)),
    ("젤", lambda d: (2 if d["paint_sprayers"] else 0)
     + (1 if len(d["paint_types"]) >= 2 else 0)),
    ("coop 매니저", lambda d: min(d["puzzle_coop_managers"], 3)),
    ("핑 감지", lambda d: 2 if (d["counts"]["info_player_ping_detector"]
                              + d["counts"]["trigger_ping_detector"]) else 0),
    ("라이트 브리지", lambda d: 1 if d["counts"]["prop_wall_projector"] else 0),
    ("플레이어 지정 출력", lambda d: 1 if d["player_specific"] else 0),
]


def risk(d):
    parts = []
    total = 0
    for label, fn in RISK_RULES:
        p = fn(d)
        if p:
            parts.append("%s+%d" % (label, p))
            total += p
    level = "높음" if total >= 8 else ("중간" if total >= 4 else "낮음")
    return total, level, parts


# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------

def md_escape(s):
    return str(s).replace("|", "\\|")


def render_md(rows, meta):
    L = []
    L.append("# 협동 챔버 사전 분석")
    L.append("")
    L.append("`tools/chamber_scan.py`가 게임 VPK/BSP 엔티티 럼프를 읽어 자동 생성한 문서입니다. "
             "손으로 고치지 말고 스크립트를 다시 실행하세요. 원시 데이터는 같은 폴더의 `chambers.json`.")
    L.append("")
    L.append("## 스캔 정보")
    L.append("")
    L.append("- 게임 경로: `%s`" % meta["game"])
    for line in meta["log"]:
        L.append("- %s" % line)
    L.append("- 대상 맵: %d개 (기대 %d개)" % (meta["found"], meta["expected"]))
    if meta["missing"]:
        L.append("- **누락**: %s" % ", ".join(meta["missing"]))
    if meta["unlisted"]:
        L.append("- 대상 외 mp_coop 맵(스캔 안 함): %s" % ", ".join(meta["unlisted"]))
    if meta["duplicates"]:
        L.append("- 중복 소스(우선순위 높은 것 사용): %s" % "; ".join(meta["duplicates"]))
    L.append("")
    L.append("## 위험도 산정 기준")
    L.append("")
    L.append("| 요소 | 점수 |")
    L.append("|---|---|")
    L.append("| 타이머 버튼 (`istimer=1` 또는 `OnButtonReset` 출력 보유) | 개당 +3, 최대 +9 |")
    L.append("| `trigger_catapult` (공중 발사판) | 있으면 +2, 4개 이상 +1 |")
    L.append("| `prop_tractor_beam` (깔때기) | 있으면 +2, 2개 이상 또는 극성 전환 출력 +1 |")
    L.append("| `info_paint_sprayer` (젤) | 있으면 +2, 젤 종류 2개 이상 +1 |")
    L.append("| 퍼즐용 `logic_coop_manager` (두 플레이어 조건; 에어록·출구·분기문 등 공용 인스턴스 제외) | 개당 +1, 최대 +3 |")
    L.append("| 핑 감지기 (`info_player_ping_detector`) | 있으면 +2 |")
    L.append("| `prop_wall_projector` (라이트 브리지) | 있으면 +1 |")
    L.append("| 특정 로봇 지정: `!player_blue`/`!player_orange` 언급(조명 relay 제외) 또는 `On…Blue`/`On…Orange` 출력 | 있으면 +1 |")
    L.append("")
    L.append("등급: 0–3 낮음, 4–7 중간, 8 이상 높음. 엔티티 개수만 보는 휴리스틱이므로 "
             "실제 동시 조작 필요 여부는 플레이테스트로 확인해야 합니다.")
    L.append("")
    L.append("## 챔버 요약표")
    L.append("")
    L.append("열 약어: 바닥=바닥 버튼(일반/큐브/공), 버튼=`prop_button`+`prop_under_button`(타이머 수), "
             "캐터=캐터펄트, 브리지=라이트 브리지, 깔때기=트랙터 빔, 큐브=무게 큐브(+몬스터 박스), "
             "레이저=발사기/수신기, 세정=에멘시페이션 그리드, 포탈=사전 배치 `prop_portal`, "
             "핑=핑 감지기, 뷰=`point_viewcontrol_multiplayer`, 매니저=퍼즐용/전체 `logic_coop_manager`.")
    L.append("")
    hdr = ["코스", "#", "맵", "바닥", "버튼(타이머)", "캐터", "브리지", "깔때기", "젤",
           "큐브", "터렛", "레이저", "세정", "포탈", "핑", "뷰", "매니저", "위험도", "체크리스트"]
    L.append("| " + " | ".join(hdr) + " |")
    L.append("|" + "|".join(["---"] * len(hdr)) + "|")
    for r in rows:
        d = r["data"]
        if d is None:
            L.append("| %s | %s | `%s` | " % (r["course"], r["index"], r["map"])
                     + " | ".join(["—"] * (len(hdr) - 5)) + " | 오류 | [ ] 클리어 / 메모: |")
            continue
        c = d["counts"]
        floor = "%d/%d/%d" % (c["prop_floor_button"], c["prop_floor_cube_button"],
                              c["prop_floor_ball_button"])
        nbtn = c["prop_button"] + c["prop_under_button"]
        btn = "%d(%d)" % (nbtn, d["timed_buttons"])
        paint = ",".join(p.split("(")[0] for p in d["paint_types"]) or "0"
        if d["paint_sprayers"]:
            paint = "%d: %s" % (len(d["paint_sprayers"]), paint)
        cube = str(c["prop_weighted_cube"])
        if c["prop_monster_box"]:
            cube += "+%dM" % c["prop_monster_box"]
        laser = "%d/%d" % (c["env_portal_laser"], c["prop_laser_catcher"])
        ping = c["info_player_ping_detector"] + c["trigger_ping_detector"]
        rk = "**%d %s**" % (r["risk"], r["level"]) if r["level"] == "높음" else \
            "%d %s" % (r["risk"], r["level"])
        cells = [r["course"], str(r["index"]), "`%s`" % r["map"], floor, btn,
                 str(c["trigger_catapult"]), str(c["prop_wall_projector"]),
                 str(c["prop_tractor_beam"]), paint, cube,
                 str(c["npc_portal_turret_floor"]), laser,
                 str(c["trigger_portal_cleanser"]), str(c["prop_portal"]),
                 str(ping), str(c["point_viewcontrol_multiplayer"]),
                 "%d/%d" % (d["puzzle_coop_managers"], c["logic_coop_manager"]), rk, "[ ] 클리어 / 메모:"]
        L.append("| " + " | ".join(md_escape(x) for x in cells) + " |")
    L.append("")

    L.append("## 고위험 챔버 (점수 순)")
    L.append("")
    ranked = sorted([r for r in rows if r["data"] is not None],
                    key=lambda r: (-r["risk"], r["order"]))
    for r in ranked:
        if r["level"] != "높음":
            continue
        L.append("- `%s` — %d점: %s" % (r["map"], r["risk"], ", ".join(r["risk_parts"])))
    L.append("")

    L.append("## 챔버별 세부")
    L.append("")
    for r in rows:
        d = r["data"]
        L.append("### %s `%s`" % ("%s-%s" % (r["course"], r["index"]), r["map"]))
        L.append("")
        L.append("- 소스: `%s`" % r["source"])
        if d is None:
            L.append("- 오류: %s" % r.get("error"))
            L.append("")
            continue
        L.append("- 위험도: %d (%s) — %s" % (r["risk"], r["level"],
                                           ", ".join(r["risk_parts"]) or "해당 없음"))
        L.append("- 엔티티 수: %d" % d["entity_count"])
        sp = d["coop_spawns"]
        if sp:
            L.append("- 스폰(`info_coop_spawn`) %d개: %s" % (len(sp), "; ".join(
                "%s @ %s" % (s["team"], s["origin"]) for s in sp[:6])
                + (" …" if len(sp) > 6 else "")))
        tb = [b for b in d["buttons"] if b["timed"]]
        if tb:
            L.append("- 타이머 버튼: %s" % "; ".join(
                "`%s` %s %g초%s%s" % (b["targetname"] or "(이름 없음)",
                                     b["class"].replace("prop_", ""), b["delay"],
                                     " istimer" if b["istimer"] else "",
                                     " +OnButtonReset" if b["reset_outputs"] else "")
                for b in tb))
        if d["paint_sprayers"]:
            L.append("- 젤: %s" % ", ".join("%s×%d" % (k, v) for k, v in Counter(
                p["paint"] for p in d["paint_sprayers"]).items()))
        if d["cube_types"]:
            L.append("- 큐브 종류: %s" % ", ".join("%s×%d" % kv for kv in d["cube_types"].items()))
        if d["funnels"]:
            L.append("- 깔때기: %d개, 극성/힘 변경 출력 %d개" % (len(d["funnels"]),
                                                       d["funnel_polarity_outputs"]))
        if d["prop_portals"]:
            L.append("- 사전 배치 포탈: %s" % "; ".join(
                "`%s` %s @ %s" % (p["targetname"] or "-",
                                  "2" if p["portal_two"] == "1" else "1", p["origin"])
                for p in d["prop_portals"]))
        if d["ping_detectors"]:
            L.append("- 핑 감지기: %s" % "; ".join(
                "`%s` → %s" % (p["targetname"] or "-", ", ".join(p["outputs"][:3]) or "출력 없음")
                for p in d["ping_detectors"][:4])
                + (" … (총 %d개)" % len(d["ping_detectors"]) if len(d["ping_detectors"]) > 4 else ""))
        pm = [m for m in d["coop_managers"] if not m["boilerplate"]]
        if pm:
            L.append("- 퍼즐용 coop 매니저 (공용 %d개 제외): %s" % (
                len(d["coop_managers"]) - len(pm), "; ".join(
                    "`%s` (%d개 출력)" % (m["targetname"] or "-", len(m["outputs"]))
                    for m in pm)))
        if d["vscripts"]:
            L.append("- vscripts: %s" % ", ".join("`%s`" % s for s in d["vscripts"]))
        if d["player_specific"]:
            refs = Counter("%s `%s`.%s" % (p["class"], p["targetname"] or "-", p["key"])
                           for p in d["player_specific"])
            L.append("- 특정 로봇 지정 출력 %d건: %s" % (
                len(d["player_specific"]), ", ".join("%s×%d" % kv for kv in refs.most_common(6))))
        L.append("")
    return "\n".join(L) + "\n"


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--game", default=DEFAULT_GAME)
    here = os.path.dirname(os.path.abspath(__file__))
    ap.add_argument("--out", default=os.path.join(here, "out"))
    args = ap.parse_args(argv)

    game = os.path.abspath(args.game)
    found, log = discover(game)
    exp = expected_maps()
    exp_names = {m for m, *_ in exp}

    duplicates = []
    for name, srcs in sorted(found.items()):
        if name in exp_names and len(srcs) > 1:
            duplicates.append("%s: %s" % (name, " > ".join(s.describe(game) for s in srcs)))
    missing = [m for m, *_ in exp if m not in found]
    unlisted = sorted(n for n in found if n not in exp_names)

    rows = []
    for order, (name, course, cname, idx) in enumerate(exp):
        row = OrderedDict([("map", name), ("course", course), ("course_name", cname),
                           ("index", idx), ("order", order)])
        srcs = found.get(name)
        if not srcs:
            row.update(source=None, data=None, error="not found", risk=0, level="-",
                       risk_parts=[])
            rows.append(row)
            continue
        src = srcs[0]
        row["source"] = src.describe(game)
        row["all_sources"] = [s.describe(game) for s in srcs]
        try:
            ver, text = read_entity_lump(src)
            row["bsp_version"] = ver
            row.update(data=analyse(parse_entities(text)))
        except Exception as ex:  # keep going; report the failure in the doc
            row.update(data=None, error="%s: %s" % (type(ex).__name__, ex))
        rows.append(row)

    # Player-specific outputs that recur in many maps come from shared
    # instances (cube droppers, exit lifts, ...); drop them before scoring.
    def sig(p):
        return (p["class"], p["targetname"].split("-")[-1].lower(), p["key"].lower())
    ok_rows = [r for r in rows if r["data"] is not None]
    freq = Counter(s for r in ok_rows for s in {sig(p) for p in r["data"]["player_specific"]})
    common = {s for s, n in freq.items() if n >= max(3, len(ok_rows) // 4)}
    for r in rows:
        d = r["data"]
        if d is None:
            r.update(risk=0, level="-", risk_parts=[])
        else:
            d["player_specific"] = [p for p in d["player_specific"] if sig(p) not in common]
            total, level, parts = risk(d)
            r.update(risk=total, level=level, risk_parts=parts)
        print("%-34s v%-3s risk=%2s %s" % (r["map"], r.get("bsp_version", "?"),
                                          r["risk"], r.get("error", "")))

    meta = OrderedDict([("game", game), ("log", log), ("expected", len(exp)),
                        ("found", len(exp) - len(missing)), ("missing", missing),
                        ("unlisted", unlisted), ("duplicates", duplicates)])
    os.makedirs(args.out, exist_ok=True)
    with open(os.path.join(args.out, "chambers.md"), "w", encoding="utf-8", newline="\n") as f:
        f.write(render_md(rows, meta))
    with open(os.path.join(args.out, "chambers.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(OrderedDict([("meta", meta), ("maps", rows)]), f, ensure_ascii=False, indent=1)
    print("\n".join(log))
    if missing:
        print("MISSING:", ", ".join(missing))
    print("unlisted:", ", ".join(unlisted))
    print("wrote %d rows to %s" % (len(rows), args.out))
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())

// Swap medals: the mod is meant to be played with as few character swaps as possible, but some sections need one.
// Each map has a gold target (its fewest swaps); silver = gold + 1, bronze = gold + 3 (unless a map sets its own).
// Swaps done by the player are counted per map load; finishing the map shows the medal and
// keeps the best one per level in the progress file (2 bits per level: 0 none, 1 bronze, 2 silver, 3 gold).
// Shown with its own game_text, also when the mod's HUD is off (recording): it is part of the game.

// gold target per map (from the designer); a map missing here shows the swap count but no medal
::SOLO_MEDAL_GOLD <- {
	// calibration: two forced swaps (Atlas pings first, then P-body, then Atlas again past the glass corridor)
	mp_coop_start = 2,
	// course 1
	mp_coop_doors = 0, mp_coop_race_2 = 0, mp_coop_laser_2 = 0, mp_coop_rat_maze = 0, mp_coop_laser_crusher = 0,
	mp_coop_teambts = 0,
	// course 2 (designer, 2026-11-22; come_along and fling_crushers may go to 0 once their swap is fixed, fan may be
	// lower)
	mp_coop_fling_3 = 0, mp_coop_infinifling_train = 0, mp_coop_come_along = 0, mp_coop_fling_1 = 0,
	mp_coop_catapult_1 = 0, mp_coop_multifling_1 = 0, mp_coop_fling_crushers = 0, mp_coop_fan = 0
	// course 3 (designer, 2026-11-22)
	mp_coop_wall_intro = 0, mp_coop_wall_2 = 0, mp_coop_catapult_wall_intro = 0, mp_coop_wall_block = 0,
	mp_coop_catapult_2 = 0, mp_coop_turret_walls = 0, mp_coop_turret_ball = 0, mp_coop_wall_5 = 0
	// course 4 (designer, 2026-11-24)
	mp_coop_tbeam_redirect = 0, mp_coop_tbeam_drill = 0, mp_coop_tbeam_catch_grind_1 = 0, mp_coop_tbeam_laser_1 = 0,
	mp_coop_tbeam_polarity = 0, mp_coop_tbeam_polarity2 = 0, mp_coop_tbeam_polarity3 = 1, mp_coop_tbeam_maze = 0, mp_coop_tbeam_end = 0,
	// course 5
	mp_coop_paint_come_along = 0, mp_coop_paint_redirect = 0, mp_coop_paint_bridge = 0, mp_coop_paint_walljumps = 0,
	mp_coop_paint_speed_fling = 0, mp_coop_paint_red_racer = 0, mp_coop_paint_speed_catch = 0, mp_coop_paint_longjump_intro = 0
}
// optional per-map overrides: map = [silver, bronze]
::SOLO_MEDAL_LIMITS <- {}

::SOLO_MEDAL_NAMES <- ["메달 없음", "동메달", "은메달", "금메달"]
::SOLO_MEDAL_COLORS <- ["200 200 200", "205 127 50", "210 215 225", "255 205 60"]

::SoloSwapCount <- 0
::SoloMedalShown <- false

::SoloMedalLimits <- function(map) {
	if (!(map in SOLO_MEDAL_GOLD)) return null
	local g = SOLO_MEDAL_GOLD[map]
	if (map in SOLO_MEDAL_LIMITS) return [g, SOLO_MEDAL_LIMITS[map][0], SOLO_MEDAL_LIMITS[map][1]]
	return [g, g + 1, g + 3]
}
// 3 gold, 2 silver, 1 bronze, 0 none; null = no target for this map
::SoloMedalFor <- function(map, swaps) {
	local lim = SoloMedalLimits(map)
	if (lim == null) return null
	if (swaps <= lim[0]) return 3
	if (swaps <= lim[1]) return 2
	if (swaps <= lim[2]) return 1
	return 0
}

::SoloMedalText <- function(msg, color, hold, y) {
	local e = Entities.FindByName(null, "solo_medal_text")
	if (e == null) {
		e = Entities.CreateByClassname("game_text")
		e.__KeyValueFromString("targetname", "solo_medal_text")
		e.__KeyValueFromString("x", "-1")
		e.__KeyValueFromString("channel", "4")
		e.__KeyValueFromString("color2", "255 255 255")
		e.__KeyValueFromString("effect", "0")
		e.__KeyValueFromString("fadein", "0.1")
		e.__KeyValueFromString("fadeout", "0.5")
		e.__KeyValueFromString("spawnflags", "1")   // all players
	}
	e.__KeyValueFromString("y", y.tostring())
	e.__KeyValueFromString("color", color)
	e.__KeyValueFromString("message", msg)
	e.__KeyValueFromString("holdtime", hold.tostring())
	EntFireByHandle(e, "Display", "", 0, null, null)
	SoloLog("medal text: " + msg)
}

// a swap the player made
::SoloSwapCounted <- function() {
	if (SoloStatsState.shown) return   // the result sign is up: the players are in the last room, the count is final
	::SoloSwapCount++
	::SoloSwapCounterT = 0.0; ::SoloHudSentT = 0.0   // redraw the corner counter now
}

// Always-on counter in the lower right corner, in the colour of the medal the run is on: the game's own challenge-mode
// box (CHUDChallengeStats, black translucent, like Portal 1's challenge mode), driven by the plugin (solo_hud).
// The state is sent when it changes and every 5 s (a new map, a HUD reload). Without the plugin: a game_text.
::SoloSwapCounterT <- 0.0
::SoloHudSent <- ""
::SoloHudSentT <- 0.0
::SoloHudOK <- null   // null untested, true plugin HUD, false fallback game_text
::SoloHudAskT <- 0.0
::SoloHudDone <- function(ok) {
	if (::SoloHudOK != (ok != 0)) SoloLog("swap counter: " + (ok != 0 ? "challenge HUD" : "plugin HUD failed, game_text"))
	::SoloHudOK = ok != 0
}
::SoloSwapCounterTick <- function(t) {
	if (!Solo.ready || t < ::SoloSwapCounterT) return
	::SoloSwapCounterT = t + 0.5
	local map = GetMapName()
	local show = map == "mp_coop_start" || SoloBranchLevel(map) != null
	local lim = show ? SoloMedalLimits(map) : null, m = show ? SoloMedalFor(map, ::SoloSwapCount) : null
	if (::SoloHudOK == null && ::SoloHudAskT > 0 && t > ::SoloHudAskT + 3.0) SoloHudDone(0)   // no plugin answer
	if (::SoloHudOK != false) {
		if (::SoloHudAskT == 0) ::SoloHudAskT = t
		// (hidden while the partner picture is up: it covers that corner)
		local st = format("%d %d -1 -1 -1", show && !::SoloPeeking ? 1 : 0, ::SoloSwapCount)   // the swap count only, no medal targets
		if (st == ::SoloHudSent && t < ::SoloHudSentT + 5.0) return
		::SoloHudSent = st; ::SoloHudSentT = t
		SoloServerCmd("cmd1 solo_hud " + st)
		return
	}
	if (!show || t < ::SoloHudSentT + 1.0) return
	::SoloHudSentT = t
	local msg = "스왑  " + ::SoloSwapCount
	local e = Entities.FindByName(null, "solo_swap_counter")
	if (e == null) {
		e = Entities.CreateByClassname("game_text")
		e.__KeyValueFromString("targetname", "solo_swap_counter")
		e.__KeyValueFromString("x", "0.86")
		e.__KeyValueFromString("y", "0.88")
		e.__KeyValueFromString("channel", "2")
		e.__KeyValueFromString("effect", "0")
		e.__KeyValueFromString("fadein", "0")
		e.__KeyValueFromString("fadeout", "0")
		e.__KeyValueFromString("spawnflags", "1")
	}
	e.__KeyValueFromString("color", m == null ? SOLO_MEDAL_COLORS[0] : SOLO_MEDAL_COLORS[m])
	e.__KeyValueFromString("message", msg)
	e.__KeyValueFromString("holdtime", "1.2")
	EntFireByHandle(e, "Display", "", 0, null, null)
}
Solo.tickFns.append(SoloSwapCounterTick)

// map finished (MarkMapComplete)
::SoloMedalOnComplete <- function(map) {
	if (map == "mp_coop_start" || ::SoloMedalShown || SoloBranchLevel(map) == null) return
	::SoloMedalShown = true
	local m = SoloMedalFor(map, ::SoloSwapCount)
	if (m == null) return
	// (no text on screen: the result sign in the exit room shows the medal)
	local bl = SoloBranchLevel(map)
	if (bl != null && SoloProgressUsable() && m > SoloMedalOfLevel(bl[0], bl[1])) {
		SoloProgress.medals[bl[0]] = (SoloProgress.medals[bl[0]] & ~(3 << (bl[1] * 2))) | (m << (bl[1] * 2))
		SoloProgressSave()
	}
	SoloLog("medal: " + SOLO_MEDAL_NAMES[m] + ", swaps " + ::SoloSwapCount)
}

// ---- result screen: the game's Portal 1 challenge stats screen (counts the swaps up, checks bronze / silver / gold
// one after another) on a vgui_screen of our own (solo_stats_g<gold>, tools/statsscreens.py). Its numbers come from a
// prop_portal_stats_display that the plugin feeds (solo_stats); that entity itself (Portal 1's round elevator model)
// is hidden far below and never drawn.
::SoloStatsOK <- null
::SoloStatsDone <- function(idx, ok) { ::SoloStatsOK = ok != 0; SoloLog("stats screen: plugin " + (ok != 0 ? "ok" : "FAILED") + " (ent " + idx + ")") }
// angles of an entity with these forward / left / up vectors
::SoloBasisAngles <- function(f, l, u) {
	local pitch = asin(-f.z < -1 ? -1 : (-f.z > 1 ? 1 : -f.z)) * 180 / PI
	local yaw = atan2(f.y, f.x) * 180 / PI
	local roll = atan2(l.z, u.z) * 180 / PI
	return Vector(pitch, yaw, roll)
}
// spot: the screen's centre; facing: horizontal, towards the viewer
::SoloStatsShow <- function(spot, facing, map) {
	if (!(map in SOLO_MEDAL_GOLD)) return false
	local lim = SoloMedalLimits(map), g = lim[0] < 0 ? 0 : (lim[0] > 20 ? 20 : lim[0])
	if ((map in SOLO_STATS_SPOTS) && "sprites" in SOLO_STATS_SPOTS[map]) return SoloStatsSprites(spot, facing, map)
	// A vgui_screen made by script is never drawn; one the map spawned is, also when moved. The level's entrance
	// placard (…vgui_screen_name, the "01" sign at the start - nobody sees it again) is moved here and switched to the
	// result panel. Measured on that sign: origin = lower left, width along forward (the viewer's right), height along
	// left (up), and the up vector points at the viewer.
	if (!("SoloStatsScreen" in getroottable()) || ::SoloStatsScreen == null || !::SoloStatsScreen.IsValid()) {
		::SoloStatsScreen <- null
		local e = null
		while ((e = Entities.FindByClassname(e, "vgui_screen")) != null) {
			local n = e.GetName()
			if (n.len() >= 16 && n.slice(n.len() - 16) == "vgui_screen_name") { ::SoloStatsScreen = e; break }
		}
		if (::SoloStatsScreen == null && (map in SOLO_STATS_SPOTS) && "borrow" in SOLO_STATS_SPOTS[map]) {
			// no entrance sign on this map (course 1 finale), and a screen made at runtime crashes the game here: borrow
			// the screen of a movie display that only plays at the very end
			local md = Entities.FindByName(null, SOLO_STATS_SPOTS[map].borrow)
			e = null
			while (md != null && (e = Entities.FindByClassname(e, "vgui_screen")) != null)
				if (e.GetOwner() == md || e.GetMoveParent() == md) { ::SoloStatsScreen = e; break }
			SoloLog("stats screen: borrowing " + SOLO_STATS_SPOTS[map].borrow + "'s screen: " + ::SoloStatsScreen)
			// the map's later inputs for it (the relay's Disable) must not reach it: they go nowhere now
			if (md != null) md.__KeyValueFromString("targetname", "solo_borrowed_movie")
		}
		if (::SoloStatsScreen == null) { SoloLog("stats screen: no screen to use on this map"); return false }
		::SoloStatsParented <- false
		// moved into place only once the plugin has written the layout (SoloStatsResDone): without it the screen
		// would stand there showing its old picture
		::SoloStatsPlace <- { spot = spot, facing = facing }
	}
	SoloStatsProp(spot)
	SoloStatsUpdate(map)
	return true
}
::SoloStatsProp <- function(spot) {
	local prop = Entities.FindByName(null, "solo_stats_prop")
	if (prop != null) return prop
	prop = Entities.CreateByClassname("prop_portal_stats_display")
	prop.__KeyValueFromString("targetname", "solo_stats_prop")
	// the screen hides itself unless the client has an enabled stats display: keep the entity near the players
	// (networked), up under the ceiling, never drawn
	local up = TraceLine(spot, spot + Vector(0, 0, 2000), null) * 2000
	prop.SetOrigin(spot + Vector(0, 0, up > 260 ? up - 200 : 60))
	// not EF_NODRAW (DisableDraw): that stops it (and the screen parented to it) from being sent to the client
	prop.__KeyValueFromString("rendermode", "10")
	prop.__KeyValueFromString("renderamt", "0")
	return prop
}
// the numbers: the plugin writes the layout with them (solo_statsres -> SoloStatsResDone, then the screen is switched
// to it) and feeds the game's stats entity (solo_stats: medal, arrow, the count-up)
::SoloStatsUpdate <- function(map) {
	if ((map in SOLO_STATS_SPOTS) && "sprites" in SOLO_STATS_SPOTS[map]) { SoloStatsSpritesSet(map); return }
	local prop = Entities.FindByName(null, "solo_stats_prop"), lim = SoloMedalLimits(map)
	local m = SoloMedalFor(map, ::SoloSwapCount)
	SoloServerCmd(format("cmd1 solo_statsres 0 %d %d %d %d %d", m == null ? 0 : m, ::SoloSwapCount, lim[0], lim[1], lim[2]))
	if (prop != null) SoloServerCmd(format("cmd1 solo_stats %d 1 %d %d %d %d", prop.entindex(), ::SoloSwapCount, lim[2], lim[1], lim[0]))
}
// Calibration (no vgui_screen at all on the map, and script-made screens / sprites are never drawn - they are not
// spawned): one of the map's own sprites (an arrival tube light, done with by then) is taken and given the panel
// picture for the swap count (tools/calibsign.py: calib_sign_<n>, the medal drawn in). The plugin precaches those
// pictures when the map loads.
::SoloStatsSprites <- function(spot, facing, map) {
	local sp = SOLO_STATS_SPOTS[map]
	if (!("SoloCalibSprite" in getroottable()) || ::SoloCalibSprite == null) {
		// Which one: it must be one the map made in "world glow" mode (9) - setting the mode later does not take, and
		// an additive one (5) shows the dark panel see-through. The arrival tube lights and the gun lights are that,
		// but are killed before the end in a real run; the exit door's two lights are too, and the players have
		// passed that door when the sign goes up (it loses one of its two lights). Then any other (looks washed out).
		local g = null, e = null, spare = null
		foreach (n in sp.sprites) if (g == null) g = Entities.FindByName(null, n)
		while (g == null && (e = Entities.FindByClassname(e, "env_sprite")) != null) {
			if (e.GetName().find("solo_") != 0) g = e
		}
		if (g == null) g = spare
		if (g == null) { SoloLog("stats sprite: no sprite on the map"); return false }
		SoloLog("stats sprite: using " + g + " (parent " + g.GetMoveParent() + ")")
		g.__KeyValueFromString("targetname", "solo_stats_sprite")   // (the map's inputs miss it now)
		::SoloCalibSprite <- g
	}
	local g = ::SoloCalibSprite, u = SoloNorm(SoloFlat(facing)), yaw = atan2(u.y, u.x) * 180 / PI + sp.yawOffset
	EntFireByHandle(g, "ClearParent", "", 0, null, null)
	g.SetOrigin(spot); g.SetAngles(0, yaw, 0)
	SoloLater(0.1, function() : (g, spot, yaw) { if (g.IsValid()) { g.SetOrigin(spot); g.SetAngles(0, yaw, 0) } })   // (after the ClearParent)
	g.__KeyValueFromString("rendermode", "2")
	g.__KeyValueFromString("renderamt", "255")
	g.__KeyValueFromString("HDRColorScale", "1.0")
	g.__KeyValueFromString("framerate", "0")
	// (size: the picture sets it - tools/calibsign.py; a sprite's scale only goes in steps of 0.25, 0.25 at least)
	EntFireByHandle(g, "SetScale", "0.25", 0, null, null)
	EntFireByHandle(g, "Color", "255 255 255", 0, null, null)
	EntFireByHandle(g, "Alpha", "255", 0, null, null)
	// switched on while it still has its own (stock) picture: switching on reads the frame count, and a one-frame
	// picture there made the game hang (the frame wrap loop)
	EntFireByHandle(g, "ShowSprite", "", 0, null, null)
	SoloLater(0.2, function() : (map) { SoloStatsSpritesSet(map) })
	SoloLater(0.5, function() { local g = ::SoloCalibSprite; if (g.IsValid()) SoloLog("stats sprite: now " + g.GetModelName() + " at " + SoloVecStr(g.GetOrigin()) + " parent " + g.GetMoveParent()) })
	SoloLog("stats sprite: at " + SoloVecStr(spot))
	return true
}
::SoloStatsSpritesSet <- function(map) {
	if (!("SoloCalibSprite" in getroottable()) || ::SoloCalibSprite == null || !::SoloCalibSprite.IsValid()) return
	::SoloCalibSprite.SetModel("vgui/solo/calib_sign_" + (::SoloSwapCount > 20 ? 21 : ::SoloSwapCount) + ".vmt")
}
::SoloStatsResDone <- function(which, ok) {
	if (!ok) { SoloLog("stats screen: layout write FAILED"); return }
	if (!("SoloStatsScreen" in getroottable()) || ::SoloStatsScreen == null || !::SoloStatsScreen.IsValid()) return
	local scr = ::SoloStatsScreen
	scr.__KeyValueFromString("panelname", "solo_stats_live_" + which)
	if (!("SoloStatsPlace" in getroottable()) || ::SoloStatsPlace == null) return
	local spot = ::SoloStatsPlace.spot, facing = ::SoloStatsPlace.facing
	::SoloStatsPlace = null
	local w = 96.0, h = 60.0   // 640 x 400 px
	local u = SoloNorm(SoloFlat(facing)), l = Vector(0, 0, 1)
	local f = (u * -1).Cross(Vector(0, 0, 1))
	EntFireByHandle(scr, "ClearParent", "", 0, null, null)
	scr.__KeyValueFromString("width", w.tostring())
	scr.__KeyValueFromString("height", h.tostring())
	local o = spot - f * (w / 2) - l * (h / 2), a = SoloBasisAngles(f, l, u)
	// after the ClearParent has run
	// (EnableDraw: a disabled movie display's screen - borrowed on maps without an entrance sign - is hidden)
	SoloLater(0.05, function() : (scr, o, a) { scr.SetOrigin(o); scr.SetAngles(a.x, a.y, a.z); EntFireByHandle(scr, "EnableDraw", "", 0, null, null); EntFireByHandle(scr, "SetActive", "", 0, null, null) })
	SoloLog("stats screen: " + scr.GetName() + " -> " + SoloVecStr(o) + " angles " + SoloVecStr(a))
}

// The exit room (the same room on every course map but the last outdoor one): two tubes on one wall, the room in
// front of them. The sign stands behind the gap between the tubes, facing the room, and goes up once a player comes
// into the room; a later swap updates it.
::SoloStatsState <- { shown = false, swaps = -1, t = 0.0, room = null }
::SoloStatsRoom <- function() {
	local lifts = SoloExitLifts()
	if (lifts.len() < 2) return null
	local a = SoloExitApproach(lifts[0]), b = SoloExitApproach(lifts[1])
	if (a == null || b == null) return null
	local mid = (a + b) * 0.5, tubes = (lifts[0].floor + lifts[1].floor) * 0.5
	// straight out of the tube wall: square to the line between the two tubes (the openings are not symmetric, so
	// mid - tubes leans sideways - over the distance to the back wall that put the sign off to one side)
	local axis = SoloNorm(SoloFlat(lifts[1].floor - lifts[0].floor))
	local out = Vector(-axis.y, axis.x, 0)
	if (out.Dot(mid - tubes) < 0) out = out * -1
	local room = SoloFindFloor(mid.x + out.x * 120, mid.y + out.y * 120, mid.z + 32, mid.z - 64)
	if (room == null) room = mid
	local from = room + Vector(0, 0, 64)
	local d = TraceLine(from, from + out * 1200, null) * 1200
	if (d < 100) return null
	// the sign stands in the empty space behind the gap between the two tubes (between the pillars at the back),
	// a little in front of the back wall, facing the room
	local back = tubes + Vector(0, 0, 64)
	local db = TraceLine(back, back - out * 600, null) * 600
	// (closer, the wall's fittings poke through the sign). Every intact exit room measures 336 here; course 3's broken
	// ones open up behind into wreckage that traces don't see (static props) - mp_coop_wall_intro: 488, the sign stood
	// deep in the debris. No further back than in an intact room - and in a broken one (deeper than any intact room)
	// well in front of where the wreckage starts: at 272 a girder still poked through the sign's left side
	local behind = db > 90 ? db - 64 : 0
	if (db > 400) behind = 170
	else if (behind > 272) behind = 272
	local p = tubes - out * behind
	local f = SoloFindFloor(p.x, p.y, p.z + 48, p.z - 96)
	if (f == null) f = Vector(p.x, p.y, tubes.z)
	SoloLog("stats sign: back wall " + db + " behind the tubes")
	return { tubes = tubes, out = out, room = room, spot = f + Vector(0, 0, 80) }
}
// maps without the tube room: where the sign goes (centre, facing the room) and how close a player must come
::SOLO_STATS_SPOTS <- {
	// course 1 finale: right of the whiteboard by the windows (whiteboard_coop at 1340 -3124 5632, facing yaw 184)
	// No entrance sign here: the "INSERT DISC" screen is borrowed - the disc relay switches it off for good (+1 s) and
	// the radar films play on their own screens. The players start in this room: the sign goes up when the disc goes
	// in (disk_loaded_relay), not on arrival.
	// (taken at +1.1 s, once the first radar film is on the big screen - earlier, it showed black for a moment)
	mp_coop_teambts = { spot = Vector(1342, -3236, 5700), facing = Vector(-0.998, -0.07, 0), borrow = "insert_disk_movie",
		trigger = "disk_loaded_relay", delay = 1.1 }
	// course 2 finale: the same disc room - whiteboard on the left, the blueprint screen in the middle (aperture_movie,
	// 156 x 112 from -296 659 254, on the wall at x -296 facing +x): the sign goes on the right of it. The disc relay
	// swaps the insert-disc film for the blueprint film on its own screen at +2 s: the insert-disc screen is free then.
	// (moved, 2026-11-22: where the designer looked from -495.6 949.8 188 (eye +64), pitch 5.2, yaw -179.8 - the
	// wall that gaze meets, facing back at that spot)
	mp_coop_fan = { spot = null, facing = Vector(1, 0.0035, 0), borrow = "insert_disk_movie",
		trigger = "disk_loaded_relay", delay = 2.1,
		place = function() {
			local from = Vector(-495.6, 949.8, 252.0)
			local p = 5.2 * PI / 180, y = -179.8 * PI / 180
			local dir = Vector(cos(p) * cos(y), cos(p) * sin(y), -sin(p))
			local d = TraceLine(from, from + dir * 2000, null) * 2000
			local hit = from + dir * d
			SoloLog("stats screen: gaze meets the wall at " + SoloVecStr(hit) + " (" + d + "u)")
			local spot = hit - dir * 4
			if (spot.z < 230) spot.z = 230   // (the panel is 60 tall: its bottom stays well off the floor at 188)
			return spot
		} }
	// course 3 finale: the disc room again (no entrance sign on this map - the insert-disc screen is borrowed, as on
	// the other finales); where the designer looked from 1914.1 -1640.9 247 (eye +64), pitch -18.3 (up), yaw 87.2
	mp_coop_wall_5 = { spot = null, facing = Vector(-0.048, -0.999, 0), borrow = "insert_disk_movie",
		trigger = "disk_loaded_relay", delay = 2.1,
		place = function() {
			local from = Vector(1914.1, -1640.9, 311.0)
			local p = -18.3 * PI / 180, y = 87.2 * PI / 180
			local dir = Vector(cos(p) * cos(y), cos(p) * sin(y), -sin(p))
			local d = TraceLine(from, from + dir * 3000, null) * 3000
			local hit = from + dir * d
			SoloLog("stats screen: gaze meets the wall at " + SoloVecStr(hit) + " (" + d + "u)")
			return hit - dir * 4
		} }
	// calibration: the last room (the two disassembly stations, past the exit door): between the two stations' fronts,
	// facing the door (further back, the gap between the stations is narrower than the sign and hides its sides); up
	// once a player comes in through the door
	mp_coop_start = { spot = null, facing = Vector(0, -1, 0), near = 260, room = Vector(-9784, 3980, 100),
		// right in front of whatever is behind it (the pipes / back wall), measured across the panel's face
		place = function() {
			local best = 4470.0
			foreach (dx in [-28, 0, 28]) foreach (dz in [-18, 0, 18]) {
				local from = Vector(-9782 + dx, 4330, 128 + dz)
				local d = TraceLine(from, from + Vector(0, 400, 0), null) * 400
				if (from.y + d - 3 < best) best = from.y + d - 3
			}
			SoloLog("stats sprite: wall behind at y " + (best + 3))
			return Vector(-9782, best < 4380 ? 4380 : best, 128)
		},
		sprites = ["spr_bot_tube", "spr_gun_B", "spr_gun_O", "team_door-spr_light_shadowed_4b", "team_door-spr_light_shadowed_5b"], yawOffset = 180 }
}
::SoloStatsTriggerFired <- function() {
	SoloLog("stats screen: level end trigger")
	local map = GetMapName(), d = (map in SOLO_STATS_SPOTS && "delay" in SOLO_STATS_SPOTS[map]) ? SOLO_STATS_SPOTS[map].delay : 0.0
	SoloLater(d, function() { SoloStatsState.fired = true; SoloStatsState.t = 0.0 })
	local map = GetMapName()
	if (map in SOLO_STATS_SPOTS && "onTrigger" in SOLO_STATS_SPOTS[map]) SOLO_STATS_SPOTS[map].onTrigger()
}
::SoloStatsEntered <- function() { if (!SoloStatsState.entered) SoloLog("stats sign: a player came into the exit room"); SoloStatsState.entered = true }
::SoloStatsTick <- function(t) {
	if (!Solo.ready || t < SoloStatsState.t) return
	SoloStatsState.t = t + 0.5
	local map = GetMapName()
	if ((map != "mp_coop_start" && SoloBranchLevel(map) == null) || !(map in SOLO_MEDAL_GOLD)) return
	if (SoloStatsState.shown) {
		// keep the sign sent to the client from anywhere (it drops out at some distances otherwise)
		if ("SoloStatsScreen" in getroottable() && ::SoloStatsScreen != null && ::SoloStatsScreen.IsValid()) {
			local scr = ::SoloStatsScreen
			SoloServerCmd("cmd1 solo_always " + scr.entindex())
			// and the stats entity it reads its numbers from: the screen hides itself while the client has none (out of
			// the viewer's PVS - mp_coop_come_along: up, then gone a moment later)
			local prop = Entities.FindByName(null, "solo_stats_prop")
			if (prop != null) SoloServerCmd("cmd1 solo_always " + prop.entindex())
			// a character swap makes the sign disappear on the client (measured; the cause is in the engine): switching
			// it off and on and setting its position again brings it back
			local team = Solo.human.GetTeam()
			if (!("team" in SoloStatsState)) SoloStatsState.team <- team
			if (SoloStatsState.team != team) {
				SoloStatsState.team = team
				EntFireByHandle(scr, "SetInactive", "", 0, null, null)
				EntFireByHandle(scr, "SetActive", "", 0.1, null, null)
				local o = scr.GetOrigin()
				if (!("SoloStatsParented" in getroottable()) || !::SoloStatsParented)   // (a parented one's origin is local)
					SoloLater(0.15, function() : (scr, o) { if (scr.IsValid()) { scr.SetOrigin(o + Vector(0, 0, 0.25)); scr.SetOrigin(o) } })
				SoloLog("stats screen: refreshed after a swap")
			}
		}
		if (SoloStatsState.swaps != ::SoloSwapCount) {   // a swap in the exit room
			SoloStatsState.swaps = ::SoloSwapCount
			SoloStatsUpdate(map)
		}
		return
	}
	if (map in SOLO_STATS_SPOTS) {
		local sp = SOLO_STATS_SPOTS[map], near = false
		if ("trigger" in sp) {
			if (!("hooked" in SoloStatsState)) {
				SoloStatsState.hooked <- false
				SoloStatsState.fired <- false
				local r = Entities.FindByName(null, sp.trigger)
				if (r != null) {
					EntFireByHandle(r, "AddOutput", "OnTrigger !self:RunScriptCode:SoloStatsTriggerFired():0:1", 0, null, null)
					SoloStatsState.hooked = true
				} else SoloLog("stats screen: trigger " + sp.trigger + " not found")
			}
			near = SoloStatsState.fired
		} else {
			local at = "room" in sp ? sp.room : sp.spot
			foreach (p in [Solo.human, Solo.bot]) if (SoloFlat(p.GetOrigin() - at).Length() < sp.near && fabs(p.GetOrigin().z - at.z) < 200) near = true
		}
		if (!near) return
		if (sp.spot == null && "place" in sp) sp.spot = sp.place()
		local ok = SoloStatsShow(sp.spot, sp.facing, map)
		if (ok == true) { SoloStatsState.shown = true; SoloStatsState.swaps = ::SoloSwapCount }
		else if (ok == false) SoloStatsState.t = t + 100000.0
		return
	}
	if (SoloStatsState.room == null) { SoloStatsState.room = SoloStatsRoom(); if (SoloStatsState.room == null) { SoloStatsState.t = t + 5.0; return } }
	// up the moment a player comes into the exit room (the game's own trigger at its entrance; mp_coop_come_along:
	// the human went from the door straight into the tube, never near the room's middle, and the sign only came up
	// once the bot walked in - behind the human's back)
	if (!("entered" in SoloStatsState)) {
		SoloStatsState.entered <- false
		local tr = Entities.FindByName(null, "ElevatorRoomEntranceTrigger")
		if (tr != null) EntFireByHandle(tr, "AddOutput", "OnStartTouch !self:RunScriptCode:SoloStatsEntered():0:-1", 0, null, null)
	}
	local r = SoloStatsState.room, near = SoloStatsState.entered
	foreach (p in [Solo.human, Solo.bot]) {
		local v = p.GetOrigin() - r.room
		if (SoloFlat(v).Length() < 260 && fabs(v.z) < 120) near = true
	}
	if (!near) return
	if (SoloStatsShow(r.spot, r.out, map)) { SoloStatsState.shown = true; SoloStatsState.swaps = ::SoloSwapCount }
	else SoloStatsState.t = t + 100000.0
}
Solo.tickFns.append(SoloStatsTick)

::SoloMedalOfLevel <- function(b, l) {
	if (b < 0 || b >= SoloProgress.medals.len()) return 0
	return (SoloProgress.medals[b] >> (l * 2)) & 3
}

// the level ends the moment both players are in their exit tubes: the tube triggers are killed then. Show the medal
// right there (MarkMapComplete comes later, during the elevator ride) - MarkMapComplete stays as the fallback.
::SoloMedalLiftT <- 0.0
::SoloMedalLiftSeen <- false
::SoloMedalTick <- function(t) {
	if (!Solo.ready || ::SoloMedalShown || t < ::SoloMedalLiftT) return
	::SoloMedalLiftT = t + 0.3
	local n = 0
	foreach (l in SoloExitLifts()) if (l.ent.IsValid()) n++
	if (n > 0) { ::SoloMedalLiftSeen = true; return }
	if (::SoloMedalLiftSeen) { SoloLog("exit tubes gone: level over"); SoloMedalOnComplete(GetMapName()) }
}
Solo.tickFns.append(SoloMedalTick)

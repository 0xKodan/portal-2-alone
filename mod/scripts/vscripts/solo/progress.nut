// Co-op course progress for splitscreen.
// In local splitscreen the engine reports every level as complete (GetHighestActiveBranch() == 7), so the hub
// starts with all courses open. The mod keeps its own progress (stored by the solo_radial plugin in
// portal2\SAVE\solo_coop_progress.txt) and overrides the progress natives the hub scripts use, so courses unlock
// one by one like online co-op.

::SOLO_BRANCH_MAPS <- [
	["mp_coop_doors", "mp_coop_race_2", "mp_coop_laser_2", "mp_coop_rat_maze", "mp_coop_laser_crusher", "mp_coop_teambts"],
	["mp_coop_fling_3", "mp_coop_infinifling_train", "mp_coop_come_along", "mp_coop_fling_1", "mp_coop_catapult_1",
		"mp_coop_multifling_1", "mp_coop_fling_crushers", "mp_coop_fan"],
	["mp_coop_wall_intro", "mp_coop_wall_2", "mp_coop_catapult_wall_intro", "mp_coop_wall_block", "mp_coop_catapult_2",
		"mp_coop_turret_walls", "mp_coop_turret_ball", "mp_coop_wall_5"],
	["mp_coop_tbeam_redirect", "mp_coop_tbeam_drill", "mp_coop_tbeam_catch_grind_1", "mp_coop_tbeam_laser_1",
		"mp_coop_tbeam_polarity", "mp_coop_tbeam_polarity2", "mp_coop_tbeam_polarity3", "mp_coop_tbeam_maze", "mp_coop_tbeam_end"],
	["mp_coop_paint_come_along", "mp_coop_paint_redirect", "mp_coop_paint_bridge", "mp_coop_paint_walljumps",
		"mp_coop_paint_speed_fling", "mp_coop_paint_red_racer", "mp_coop_paint_speed_catch", "mp_coop_paint_longjump_intro"],
	["mp_coop_separation_1", "mp_coop_tripleaxis", "mp_coop_catapult_catch", "mp_coop_2paints_1bridge",
		"mp_coop_paint_conversion", "mp_coop_bridge_catch", "mp_coop_laser_tbeam", "mp_coop_paint_rat_maze", "mp_coop_paint_crazy_box"]
]

::SoloProgress <- {
	active = false     // splitscreen: overrides in effect
	loaded = false     // data arrived from the plugin
	failed = false     // plugin never answered -> fall back to the engine's answers
	masks = [0, 0, 0, 0, 0, 0]
	badges = [0, 0, 0, 0, 0, 0]   // the no-swap badge per level, 2 bits each, 3 = earned (solo/badge.nut)
	tries = 0
	nextTry = 0.0
	waiters = []       // functions to run once loaded (or failed)
	wrapped = false
	hubSeen = 0        // hub reveals already watched: GLaDOS spoken flags word 2 (bit c-1 = course c), plus SOLO_HUB_SEEN_TUBES
	ach = 0            // achievement state kept across runs (solo/achievements.nut SOLO_ACH_*)
}

// Splitscreen does not keep the hub's "already seen" flags between visits, so every hub load replayed the long
// reveal of the newest course. The mod stores them in its own progress file instead.
::SOLO_HUB_FLAGS_WORD <- 2
::SOLO_HUB_SEEN_TUBES <- 1 << 16
// the hint pointing at the pause menu's Guide was shown (once ever: a new run keeps it, SoloGuideHintCheck)
::SOLO_HUB_SEEN_GUIDE <- 1 << 17
// the laser hint was shown (once ever, solo/laserhint.nut)
::SOLO_HUB_SEEN_LASER <- 1 << 18
// what a new run keeps: the once-ever hints
::SOLO_HUB_SEEN_KEEP <- SOLO_HUB_SEEN_GUIDE | SOLO_HUB_SEEN_LASER

// keep the engine's own functions (only once each: the root table can outlive a map load)
if (!("SoloNative" in getroottable())) ::SoloNative <- {}
foreach (n in ["IsLevelComplete", "IsPlayerLevelComplete", "IsBranchComplete", "IsPlayerBranchComplete",
	"GetHighestActiveBranch", "MarkMapComplete", "GetGladosSpokenFlags", "AddGladosSpokenFlags",
	"GetHaveSeenDLCTubesReveal", "SetHaveSeenDLCTubesReveal", "RequestMapRating"]) {
	if (!(n in SoloNative) && (n in getroottable())) SoloNative[n] <- getroottable()[n]
}

::SoloProgressUsable <- function() { return SoloProgress.active && SoloProgress.loaded }

::SoloBranchLevel <- function(map) {
	foreach (b, maps in SOLO_BRANCH_MAPS) foreach (l, m in maps) if (m == map) return [b, l]
	return null
}

// the co-op hub (the DLC one, mp_coop_lobby_3; the older mp_coop_lobby_2 too). By its exact name: a Workshop map may
// have "lobby" in its own.
::SoloIsHubMap <- function() {
	local m = GetMapName()
	return m == "mp_coop_lobby_3" || m == "mp_coop_lobby_2"
}

::SoloLevelDone <- function(b, l) {
	if (b < 0 || b >= SOLO_BRANCH_MAPS.len() || l < 0 || l >= SOLO_BRANCH_MAPS[b].len()) return false
	return (SoloProgress.masks[b] & (1 << l)) != 0
}
::SoloBranchDone <- function(b) {
	if (b < 0 || b >= SOLO_BRANCH_MAPS.len()) return false
	for (local l = 0; l < SOLO_BRANCH_MAPS[b].len(); l++) if (!SoloLevelDone(b, l)) return false
	return true
}
// 1 = only course 1 open ... 6 = courses 1-5 done, 7 = everything (incl. Art Therapy) done
::SoloHighestBranch <- function() {
	local h = 1
	while (h <= 5 && SoloBranchDone(h - 1)) h++
	if (h == 6 && SoloBranchDone(5)) h = 7
	return h
}
// first unfinished level of a course (0-based), or -1 when the course is done
::SoloFirstOpenLevel <- function(b) {
	for (local l = 0; l < SOLO_BRANCH_MAPS[b].len(); l++) if (!SoloLevelDone(b, l)) return l
	return -1
}

// file: the six course masks, the six badge words (once the medal words: same bits), the hub's seen flags, then
// the achievement state (solo/achievements.nut)
// (older files have only the masks: no badges; or no seen flags: see SoloProgressLoaded)
::SoloProgressString <- function() {
	local s = ""
	foreach (i, m in SoloProgress.masks) s += (i ? " " : "") + m
	foreach (m in SoloProgress.badges) s += " " + m
	s += " " + SoloProgress.hubSeen
	s += " " + SoloProgress.ach
	return s
}
::SoloProgressSave <- function() {
	SoloServerCmd("cmd1 solo_progress_set " + SoloProgressString())
	SoloLog("progress save: " + SoloProgressString())
}

// ---- overrides (fall back to the engine until our data is in) ----
::IsLevelComplete <- function(b, l) {
	return SoloProgressUsable() ? SoloLevelDone(b, l) : SoloNative.IsLevelComplete(b, l)
}
::IsPlayerLevelComplete <- function(p, b, l) {
	return SoloProgressUsable() ? SoloLevelDone(b, l) : SoloNative.IsPlayerLevelComplete(p, b, l)
}
::IsBranchComplete <- function(b) {
	return SoloProgressUsable() ? SoloBranchDone(b) : SoloNative.IsBranchComplete(b)
}
::IsPlayerBranchComplete <- function(p, b) {
	return SoloProgressUsable() ? SoloBranchDone(b) : SoloNative.IsPlayerBranchComplete(p, b)
}
::GetHighestActiveBranch <- function() {
	return SoloProgressUsable() ? SoloHighestBranch() : SoloNative.GetHighestActiveBranch()
}
// Entering calibration starts a fresh run, like a new single-player game: every course (and with it every gesture
// but the wave, solo/gesture.nut) is locked again. Nothing to clear (a new player, or calibration loaded again
// after the run was already cleared) = no-op, so the achievement run state set at the first entry stays.
::SoloProgressNewRun <- function() {
	local any = (SoloProgress.hubSeen & ~SOLO_HUB_SEEN_KEEP) != 0
	for (local i = 0; i < SoloProgress.masks.len(); i++) if (SoloProgress.masks[i] != 0 || SoloProgress.badges[i] != 0) any = true
	if (!any) { SoloLog("calibration entered: no course progress to reset"); return }
	try { SoloAchRunReset() } catch (e) { SoloLog("achievement error: " + e) }   // reads the old progress first
	for (local i = 0; i < SoloProgress.masks.len(); i++) { SoloProgress.masks[i] = 0; SoloProgress.badges[i] = 0 }
	SoloProgress.hubSeen = SoloProgress.hubSeen & SOLO_HUB_SEEN_KEEP   // a new run shows each course reveal once again (not the once-ever hints)
	SoloProgressSave()
	SoloLog("calibration entered: course progress reset")
}

::MarkMapComplete <- function(map) {
	if (SoloProgressUsable() && map == "mp_coop_start") {
		try { SoloAchCalibDone() } catch (e) { SoloLog("achievement error: " + e) }
	} else if (SoloProgressUsable()) {
		local bl = SoloBranchLevel(map)
		if (bl != null && !SoloLevelDone(bl[0], bl[1])) {
			SoloProgress.masks[bl[0]] = SoloProgress.masks[bl[0]] | (1 << bl[1])
			SoloProgressSave()
		}
	}
	try { SoloBadgeOnComplete(map) } catch (e) { SoloLog("badge error: " + e) }
	try { SoloLevelEnd("map complete") } catch (e) { SoloLog("level end error: " + e) }   // (fallback: a map with no known exit)
	return SoloNative.MarkMapComplete(map)
}

// hub reveal flags (debug_scripts/mp_coop_lobby.nut OpenHUBAreas): word 2 picks the slow course reveal or the quick one
::GetGladosSpokenFlags <- function(word) {
	if (SoloProgressUsable() && word == SOLO_HUB_FLAGS_WORD) return SoloProgress.hubSeen & (SOLO_HUB_SEEN_TUBES - 1)
	return SoloNative.GetGladosSpokenFlags(word)
}
::AddGladosSpokenFlags <- function(word, flags) {
	if (SoloProgressUsable() && word == SOLO_HUB_FLAGS_WORD) {
		local seen = SoloProgress.hubSeen | (flags & (SOLO_HUB_SEEN_TUBES - 1))
		if (seen != SoloProgress.hubSeen) { SoloProgress.hubSeen = seen; SoloProgressSave() }
	}
	return SoloNative.AddGladosSpokenFlags(word, flags)
}
::GetHaveSeenDLCTubesReveal <- function() {
	if (SoloProgressUsable()) return (SoloProgress.hubSeen & SOLO_HUB_SEEN_TUBES) != 0
	return SoloNative.GetHaveSeenDLCTubesReveal()
}
::SetHaveSeenDLCTubesReveal <- function() {
	if (SoloProgressUsable() && (SoloProgress.hubSeen & SOLO_HUB_SEEN_TUBES) == 0) {
		SoloProgress.hubSeen = SoloProgress.hubSeen | SOLO_HUB_SEEN_TUBES
		SoloProgressSave()
	}
	return SoloNative.SetHaveSeenDLCTubesReveal()
}

// plugin answer: "m0 m1 m2 m3 m4 m5" (missing file -> "")
::SoloProgressLoaded <- function(s) {
	local tok = split(s, " ")
	for (local i = 0; i < SoloProgress.masks.len(); i++) SoloProgress.masks[i] = i < tok.len() ? tok[i].tointeger() : 0
	local n = SoloProgress.masks.len()
	for (local i = 0; i < SoloProgress.badges.len(); i++) SoloProgress.badges[i] = n + i < tok.len() ? tok[n + i].tointeger() : 0
	local seenAt = n + SoloProgress.badges.len()
	if (seenAt < tok.len()) SoloProgress.hubSeen = tok[seenAt].tointeger()
	else if (strip(s) != "") {
		// a file from before the seen flags: that run has already been through the reveals up to its newest course
		local h = SoloHighestBranch()
		SoloProgress.hubSeen = ((1 << (h < 5 ? h : 5)) - 1) | SOLO_HUB_SEEN_TUBES
		SoloLog("progress: no hub seen flags in the file - assuming reveals up to course " + (h < 5 ? h : 5) + " were seen")
		SoloProgressSave()
	} else SoloProgress.hubSeen = 0
	SoloProgress.ach = seenAt + 1 < tok.len() ? tok[seenAt + 1].tointeger() : 0
	local first = !SoloProgress.loaded
	SoloProgress.loaded = true
	SoloLog("progress loaded: [" + SoloProgressString() + "] highest branch " + SoloHighestBranch())
	if (first && GetMapName() == "mp_coop_start") SoloProgressNewRun()   // before the waiters (gestures) read it
	if (first) SoloProgressRunWaiters()
	// no progress file yet = calibration not done (the menu's "홀로 플레이" then starts mp_coop_start). Reaching the hub
	// means calibration is over: create the file now, so the next menu start goes straight to the hub.
	if (strip(s) == "" && SoloIsHubMap()) { SoloLog("first hub visit: calibration done - creating the progress file"); SoloProgressSave() }
	if (SoloProgress.active && SoloIsHubMap()) SoloHubBoards()
	SoloGuideHintCheck()
}

// ---- the first hub visit: a hint (the game's instructor style, the ESC key icon) pointing at the pause menu's Guide.
// Once ever (SOLO_HUB_SEEN_GUIDE in the progress file); shown a few seconds into the hub, gone after a while.
::SOLO_GUIDE_HINT <- ["메뉴에서 가이드 확인", "Check the Guide in the menu"]
::SOLO_GUIDE_HINT_DELAY <- 6.0
::SOLO_GUIDE_HINT_SECS <- 12.0
::SoloGuideHintCheck <- function() {
	if (!SoloProgressUsable() || !SoloIsHubMap()) return
	if ((SoloProgress.hubSeen & SOLO_HUB_SEEN_GUIDE) != 0) return
	SoloSysLater(SOLO_GUIDE_HINT_DELAY, SoloGuideHintShow)
}
::SoloGuideHintShow <- function() {
	if (!Solo.ready) { SoloSysLater(1.0, SoloGuideHintShow); return }
	if ((SoloProgress.hubSeen & SOLO_HUB_SEEN_GUIDE) != 0) return
	SoloProgress.hubSeen = SoloProgress.hubSeen | SOLO_HUB_SEEN_GUIDE
	SoloProgressSave()
	SoloHint("solo_hint_guide", SOLO_GUIDE_HINT, "cancelselect")
	SoloSysLater(SOLO_GUIDE_HINT_SECS, function() { SoloHintEnd("solo_hint_guide") })
	SoloLog("hub: guide hint shown")
}

::SoloProgressRunWaiters <- function() {
	local w = SoloProgress.waiters
	SoloProgress.waiters = []
	foreach (fn in w) { try { fn() } catch (e) { SoloLog("progress waiter error: " + e) } }
}

// ---- hub hooks: wait for the data before the hub decides what to open; pick the first unfinished level ----
::SoloProgressWrapHub <- function() {
	local lobby = Entities.FindByName(null, "logic_script_lobby")
	if (lobby != null) {
		local sc = lobby.GetScriptScope()
		if (sc != null && "OpenHUBAreas" in sc) {
			local orig = sc.OpenHUBAreas
			sc.OpenHUBAreas <- function() : (orig, sc) {
				if (SoloProgress.loaded || SoloProgress.failed || !SoloProgress.active) {
					SoloLog("OpenHUBAreas: highest active branch " + GetHighestActiveBranch())
					orig.call(sc); return
				}
				SoloLog("OpenHUBAreas deferred until progress is loaded")
				SoloProgress.waiters.append(function() : (orig, sc) { orig.call(sc) })
			}
		}
	}
	for (local b = 1; b <= 6; b++) {
		local e = Entities.FindByName(null, "track" + b + "-transition_script")
		if (e == null) continue
		local sc = e.GetScriptScope()
		if (sc == null || !("SetLocalBranchNumber" in sc)) continue
		local orig = sc.SetLocalBranchNumber
		sc.SetLocalBranchNumber <- function(n) : (orig, sc, e) {
			orig.call(sc, n)   // selects "level 99" = last level (everything counts as complete natively)
			if (!SoloProgressUsable() || n < 1 || n > SOLO_BRANCH_MAPS.len()) return
			local l = SoloFirstOpenLevel(n - 1)
			if (l < 0) { EntFireByHandle(e, "RunScriptCode", "SoloSelScreenUpdate(" + n + ")", 0.4, null, null); return }
			SoloLog("course " + n + ": selecting first unfinished level " + (l + 1) + " " + SOLO_BRANCH_MAPS[n - 1][l])
			SoloServerCmdDelayed("coop_lobby_select_level " + n + " " + (l + 1), 0.1)
			EntFireByHandle(e, "RunScriptCode", "InitLevelSelectButtons(" + n + ")", 0.3, null, null)
			EntFireByHandle(e, "RunScriptCode", "SoloSelScreenUpdate(" + n + ")", 0.4, null, null)
		}
		// the screen's level arrows: refresh the mod's overlay once the new selection is in
		foreach (fname in ["AddLevelSelect", "SubtractLevelSelect"]) {
			if (!(fname in sc)) continue
			local of = sc[fname], cb = b
			sc[fname] <- function(n) : (of, sc, e, cb) {
				of.call(sc, n)
				EntFireByHandle(e, "RunScriptCode", "SoloSelScreenUpdate(" + cb + ")", 0.2, null, null)
			}
		}
	}
	SoloLog("progress: hub hooks installed")
}

::SoloProgressTick <- function(t) {
	if (!SoloProgress.wrapped) {
		if (SoloPlayers().len() < 1) return   // IsLocalSplitScreen() is false until a client is in
		SoloProgress.wrapped = true
		local ss = false
		try { ss = IsLocalSplitScreen() } catch (e) {}
		SoloProgress.active = ss
		SoloLog("progress: splitscreen " + ss)
		if (ss && SoloIsHubMap()) SoloProgressWrapHub()
		// the hub scoreboard (steps, portals, hugs): the plugin keeps the totals across maps (solo_coop_stats.txt)
		if (ss) SoloServerCmd("cmd1 solo_mpstats_on")
	}
	if (!SoloProgress.active || SoloProgress.loaded || SoloProgress.failed) return
	if (SoloPlayers().len() < 1 || t < SoloProgress.nextTry) return
	if (SoloProgress.tries >= 5) {
		SoloProgress.failed = true
		SoloLog("progress: plugin did not answer - using the engine's (all open) progress")
		SoloProgressRunWaiters()
		return
	}
	SoloProgress.tries++
	SoloProgress.nextTry = t + 1.0
	SoloServerCmd("cmd1 solo_progress_get")
}
Solo.tickFns.append(SoloProgressTick)

// console helpers: script SoloCmd_ProgressReset() / SoloCmd_ProgressSetCourse(1, true)
::SoloCmd_ProgressReset <- function() {
	for (local i = 0; i < SoloProgress.masks.len(); i++) SoloProgress.masks[i] = 0
	SoloProgressSave()
	SoloHud("코스 진행도 초기화", 2.0)
}
::SoloCmd_ProgressSetCourse <- function(course, done) {
	local b = course - 1
	if (b < 0 || b >= SOLO_BRANCH_MAPS.len()) return
	SoloProgress.masks[b] = done ? (1 << SOLO_BRANCH_MAPS[b].len()) - 1 : 0
	SoloProgressSave()
	SoloHud("코스 " + course + (done ? " 완료로 표시" : " 진행도 지움"), 2.0)
}

// Hub course signs (vgui_screen panel_1..5): the game draws their level bars from the save file. Switch each to the
// mod's own board for its state (mod/scripts/screens/solo_hub_b<course>_<done|L>.res, tools/hubboards.py).
::SoloHubBoards <- function() {
	if ("SOLO_HUB_BOARDS_OFF" in getroottable() && ::SOLO_HUB_BOARDS_OFF) { SoloLog("hub boards: game originals (option)"); return }
	local open = SoloHighestBranch()
	for (local c = 1; c <= 5; c++) {
		local panel = Entities.FindByName(null, "panel_" + c)
		if (panel == null) continue
		local done = 0
		for (local l = 0; l < SOLO_BRANCH_MAPS[c - 1].len(); l++) if (SoloLevelDone(c - 1, l)) done++
		local name = c > open ? "solo_hub_b" + c + "_L" : "solo_hub_b" + c + "_" + done
		panel.__KeyValueFromString("panelname", name)
		SoloLog("hub board " + c + " -> " + name)
	}
}

// Course-room level select screen (track<c>-vgui_screen_name, courses 1-6): the game draws its level cells and state icon from the
// save file. The screen is switched to the mod's overlay for the progress (solo_sel_b<c>_d<done>, tools/hubboards.py)
// only when that changes - rebuilding it on every selection restarted the game's sliding selection marker. The
// state icon (shown when a finished level is selected) is a little vgui_screen of our own in front of it.
::SoloSelState <- { name = {}, icon = {} }
::SoloSelScreenUpdate <- function(c) {
	if (!SoloProgressUsable() || c < 1 || c > SOLO_BRANCH_MAPS.len()) return
	if ("SOLO_HUB_BOARDS_OFF" in getroottable() && ::SOLO_HUB_BOARDS_OFF) return
	local panel = Entities.FindByName(null, "track" + c + "-vgui_screen_name")
	if (panel == null) return
	local n = SOLO_BRANCH_MAPS[c - 1].len(), done = 0
	while (done < n && SoloLevelDone(c - 1, done)) done++   // the finished run from level 1 (levels open in order)
	local name = "solo_sel_b" + c + "_d" + done
	if (!(c in SoloSelState.name) || SoloSelState.name[c] != name) {
		SoloSelState.name[c] <- name
		panel.__KeyValueFromString("panelname", name)
		SoloLog("level select screen " + c + " -> " + name)
	}
	local sel = 1
	try { sel = GetCoopBranchLevelIndex(c) } catch (e) {}
	local fin = sel >= 1 && sel <= done
	SoloSelIcon(c, panel, fin)
	// the badge or its dashed outline only beside the finished mark: an unfinished level shows neither
	SoloSelBadge(c, panel, fin ? (SoloHasBadge(c - 1, sel - 1) ? "solo_selbadge_yes" : "solo_selbadge_no") : "off")
}

// The selected finished level's no-swap badge (finished without a swap) or, without it, a dashed outline: one little
// vgui_screen right of the state icon (tools/hubboards.py BADGE_RECT 146,229 96x106 on the 854x534 screen), a little
// in front of the icon's screen: it overlaps that one's empty right edge
::SoloSelState.badge <- {}
::SoloSelBadge <- function(c, panel, want) {
	local nm = "solo_selbadge_" + c
	local e = Entities.FindByName(null, nm)
	if (e == null) {
		local f = panel.GetForwardVector(), u = panel.GetUpVector(), l = panel.GetLeftVector()
		local o = panel.GetOrigin() + f * (146.0 / 854 * 62) - l * ((534.0 - 335) / 534 * 35) + u * 0.22
		e = Entities.CreateByClassname("vgui_screen")
		e.__KeyValueFromString("targetname", nm)
		e.__KeyValueFromString("width", (96.0 / 854 * 62).tostring())
		e.__KeyValueFromString("height", (106.0 / 534 * 35).tostring())
		e.__KeyValueFromString("panelname", "solo_selbadge_no")
		e.SetOrigin(o)
		e.SetAngles(panel.GetAngles().x, panel.GetAngles().y, panel.GetAngles().z)
		EntFireByHandle(e, "SetParent", panel.GetName(), 0, null, null)
		SoloSelState.badge[c] <- ""
	}
	if (!(c in SoloSelState.badge)) SoloSelState.badge[c] <- ""
	if (SoloSelState.badge[c] == want) return
	SoloSelState.badge[c] = want
	if (want == "off") { EntFireByHandle(e, "SetInactive", "", 0, null, null); return }
	e.__KeyValueFromString("panelname", want)
	EntFireByHandle(e, "SetActive", "", 0, null, null)
}

::SoloSelIcon <- function(c, panel, both) {
	local nm = "solo_selicon_" + c
	local e = Entities.FindByName(null, nm)
	if (e == null) {
		// in front of the game's icon (15,210 150x150 on the 854x534 screen of 62x35 units; origin = lower left)
		// (measured on these attachment-parented screens: width runs along the forward vector, height along -left,
		// and the up vector points at the viewer)
		local f = panel.GetForwardVector(), u = panel.GetUpVector(), l = panel.GetLeftVector()
		local o = panel.GetOrigin() + f * (15.0 / 854 * 62) - l * ((534.0 - 360) / 534 * 35) + u * 0.15
		e = Entities.CreateByClassname("vgui_screen")
		e.__KeyValueFromString("targetname", nm)
		e.__KeyValueFromString("width", (150.0 / 854 * 62).tostring())
		e.__KeyValueFromString("height", (150.0 / 534 * 35).tostring())
		e.__KeyValueFromString("panelname", "solo_selicon_none")
		e.SetOrigin(o)
		e.SetAngles(panel.GetAngles().x, panel.GetAngles().y, panel.GetAngles().z)
		EntFireByHandle(e, "SetParent", panel.GetName(), 0, null, null)
		SoloSelState.icon[c] <- ""
	}
	// not finished: switch the little screen off - an empty vgui_screen still draws an opaque black square; the main
	// overlay already covers the game's icon with the background cut-out (SoloBgIcon), so nothing shows through
	local want = both ? "solo_selicon_both" : "off"
	if (SoloSelState.icon[c] != want) {
		SoloSelState.icon[c] = want
		if (both) { e.__KeyValueFromString("panelname", "solo_selicon_both"); EntFireByHandle(e, "SetActive", "", 0, null, null) }
		else EntFireByHandle(e, "SetInactive", "", 0, null, null)
	}
}

// Console toggle for comparing with the game's own signs:  script SoloCmd_HubBoards(0)  /  script SoloCmd_HubBoards(1)
::SoloCmd_HubBoards <- function(on) {
	if (on) { SoloHubBoards(); for (local c = 1; c <= 6; c++) SoloSelScreenUpdate(c); SoloHud("허브 표지판: 모드 진행도", 2.0); return }
	for (local c = 1; c <= 6; c++) {
		local panel = Entities.FindByName(null, "panel_" + c)
		if (panel != null) panel.__KeyValueFromString("panelname", "mp_hub_screen_branch_" + c)
		local sp = Entities.FindByName(null, "track" + c + "-vgui_screen_name")
		if (sp != null) sp.__KeyValueFromString("panelname", "mp_select_screen_branch_" + c)
		local ic = Entities.FindByName(null, "solo_selicon_" + c)
		if (ic != null) ic.Destroy()
		local bd = Entities.FindByName(null, "solo_selbadge_" + c)
		if (bd != null) bd.Destroy()
		if (c in SoloSelState.badge) delete SoloSelState.badge[c]
		if (c in SoloSelState.name) delete SoloSelState.name[c]
		if (c in SoloSelState.icon) delete SoloSelState.icon[c]
	}
	SoloHud("허브 표지판: 게임 원본", 2.0)
}

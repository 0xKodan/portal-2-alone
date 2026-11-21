// Calibration course (mp_coop_start): sections where only ONE colour's pings count.
//  1. relay_begin_ping_1 -> SelectChoicesBlueStart(): Atlas (blue) pings the panels, until SelectChoiceBlue()
//  2. relay_begin_ping_2 -> SelectChoicesOrangeStart(): P-body (orange) pings, until SelectChoiceOrange()
//  3. ping practice room (trigger_once at -9908 -464 200): Atlas pings two spots on its own wall (blue-only
//     trigger_ping_detector) - no portals needed (P-body could not reach that wall through the glass anyway); the
//     exit opens when Atlas walks to it. Until math_ping_detect_2 hits its max.
//  0. portal-gun pedestal room (detectors enabled 17 s after the trigger_once at -10004 -4400 32, until a gun is
//     picked up): each colour's ping aims and fires the gun in that colour's room. Solo: a normal ping fires the
//     human's gun, a "portal place" ping fires the bot's gun; swapping is blocked. Each gun stays aimable until
//     its own colour picks it up (the bot may take its gun first - the human's gun must keep firing).
// While the human plays the wrong colour: on-screen hint to swap with H.

::SoloCalib <- { need = 0, hooked = false, gunRoom = false, taken = {} }   // need: 0 none, 1 blue, 2 orange
// places where the course can only go on as one colour: while the human stands there as the other one, the swap hint
// is up (centre, radius, the colour that has to play there)
::SOLO_CALIB_SWAP_ZONES <- [
	// the room after the two-button room: P-body is stuck in the glass corridor upstairs, Atlas has to go on below
	// (F8 report from the player, 2026-11-21: P-body at -10126 -364 140, Atlas at -9789 -996 8)
	{ centre = Vector(-10126, -364, 140), radius = 220.0, want = "blue" }
]

::SoloCalibNeed <- function(n) {
	SoloCalib.need = n
	SoloLog("calibration: ping turn " + n)
	if (n == 0) ::SoloSwapBlock = null
}

::SoloCalibHook <- function() {
	local sc = null, e = Entities.FindByName(null, "script_ping_select_test")
	if (e != null) sc = e.GetScriptScope()
	if (sc != null) {
		foreach (pair in [["SelectChoicesBlueStart", 1], ["SelectChoicesOrangeStart", 2], ["SelectChoiceBlue", 0], ["SelectChoiceOrange", 0]]) {
			if (!(pair[0] in sc)) continue
			local orig = sc[pair[0]], n = pair[1]
			// SelectChoicesXStart() take no argument, SelectChoiceX(nChoice) one
			if (n != 0) sc[pair[0]] <- function() : (orig, n, sc) { orig.call(sc); SoloCalibNeed(n) }
			else sc[pair[0]] <- function(c) : (orig, n, sc) { orig.call(sc, c); SoloCalibNeed(n) }
		}
	}
	local tr = Entities.FindByClassnameNearest("trigger_once", Vector(-9908, -464, 200), 24)
	if (tr != null) EntFireByHandle(tr, "AddOutput", "OnTrigger @glados:RunScriptCode:SoloCalibNeed(1):0:1", 0, null, null)
	EntFire("math_ping_detect_2", "AddOutput", "OnHitMax @glados:RunScriptCode:SoloCalibNeed(0):0:1")
	local gt = Entities.FindByClassnameNearest("trigger_once", Vector(-10004, -4400, 32), 24)
	if (gt != null) EntFireByHandle(gt, "AddOutput", "OnTrigger @glados:RunScriptCode:SoloCalibGunRoom(1):17.1:1", 0, null, null)
	foreach (c in ["blue", "orange"]) EntFire("portalgun_" + c, "AddOutput", "OnPlayerPickup @glados:RunScriptCode:SoloCalibGunTaken(\"" + c + "\"):0:1")
	SoloLog("calibration hooks: gun room trigger " + (gt != null))
	SoloLog("calibration hooks: ping test " + (sc != null) + ", portal room trigger " + (tr != null))
}

// ---- portal-gun pedestal room
::SoloCalibGunRoom <- function(on) {
	if (on == 1 && SoloCalib.gunRoom) return
	SoloCalib.gunRoom = on == 1
	SoloLog("calibration: gun pedestal room " + (on == 1 ? "on" : "off"))
	if (on == 1) {
		// the mod aims the guns itself (the native detectors fire the pinger's own gun for any ping)
		EntFire("ping_detector_blue", "Disable")
		EntFire("ping_detector_orange", "Disable")
		::SoloRadialOverride = SoloCalibGunPing
	} else {
		::SoloRadialOverride = null
		::SoloSwapBlock = null
	}
}
// a colour's gun was picked up: that gun is done; the room ends once both are taken
::SoloCalibGunTaken <- function(color) {
	SoloCalib.taken[color] <- true
	SoloLog("gun room: " + color + " gun picked up")
	if ("blue" in SoloCalib.taken && "orange" in SoloCalib.taken) SoloCalibGunRoom(0)
}
// Tutorial in the bot's room, one step after the other: fire its gun (portal place ping) -> once a portal is open in
// that room, send the bot through (portal enter ping) -> once it has gone through one, walk it (move ping) to its gun.
// Guns: orange at x -10215, blue at x -9808 (the rooms split at x -10011).
::SoloCalib.gunStep <- 0
::SoloCalib.botLast <- null
::SoloCalibGunStep <- function() {
	local botWest = SoloPlayerColor(Solo.bot) == "orange"
	if (SoloCalib.gunStep == 0) {
		local e = null
		while ((e = Entities.FindByClassname(e, "prop_portal")) != null) {
			local o = e.GetOrigin()
			if ((o.x < -10011) == botWest && o.y > -4900 && o.y < -2900 && fabs(o.x + 10011) < 700) { SoloCalib.gunStep = 1; SoloLog("gun room: a portal is open in the bot's room"); break }
		}
	}
	local b = Solo.bot.GetOrigin()
	if (SoloCalib.gunStep == 1 && SoloCalib.botLast != null && (b - SoloCalib.botLast).Length() > 96) { SoloCalib.gunStep = 2; SoloLog("gun room: the bot went through a portal") }
	SoloCalib.botLast = b
	return ["gun", "enter_ping", "walk_ping"][SoloCalib.gunStep]
}

// normal ping ("look") -> the human's colour's gun, portal-place ping -> the bot's colour's gun
::SoloCalibGunPing <- function(sig) {
	local mine = SoloPlayerColor(Solo.human), other = mine == "blue" ? "orange" : "blue", color = null
	if (sig.cmd == "look") color = mine
	else if (sig.cmd.find("portal_place") == 0) color = other
	if (color == null || color in SoloCalib.taken) return false
	if (fabs(sig.pos.x) > 65536 || fabs(sig.pos.y) > 65536 || fabs(sig.pos.z) > 65536) return true
	local tank = Entities.FindByName(null, "tank_portalgun_" + color)
	if (tank == null) return false   // gun already taken: normal handling
	EntFireByHandle(tank, "Activate", "", 0, null, null)
	EntFireByHandle(tank, "SetTargetPosition", format("%.1f %.1f %.1f", sig.pos.x, sig.pos.y, sig.pos.z), 0, null, null)
	EntFire("branch_portalgun_" + color, "ToggleTest", "", 0.6)
	SoloLog("gun room: " + sig.cmd + " -> " + color + " gun at " + SoloVecStr(sig.pos))
	return true
}

// On-screen hints in the game's own style (instructor hint with the key icon, like "Z 핑 도구 사용")
::SoloHint <- function(name, caption, binding) {
	local e = Entities.FindByName(null, name)
	if (e == null) {
		e = Entities.CreateByClassname("env_instructor_hint")
		e.__KeyValueFromString("targetname", name)
		e.__KeyValueFromString("hint_caption", caption)
		e.__KeyValueFromString("hint_activator_caption", caption)
		if (binding != null) e.__KeyValueFromString("hint_binding", binding)
		e.__KeyValueFromString("hint_icon_onscreen", binding != null ? "use_binding" : "icon_tip")
		e.__KeyValueFromString("hint_icon_offscreen", "icon_tip")
		e.__KeyValueFromString("hint_color", "255 255 255")
		e.__KeyValueFromString("hint_static", "1")
		e.__KeyValueFromString("hint_timeout", "0")
		e.__KeyValueFromString("hint_local_player_only", "1")
		e.__KeyValueFromString("hint_allow_nodraw_target", "1")
	}
	EntFireByHandle(e, "ShowHint", "", 0, Solo.human, Solo.human)
}
::SoloHintEnd <- function(name) {
	local e = Entities.FindByName(null, name)
	if (e != null) EntFireByHandle(e, "EndHint", "", 0, Solo.human, Solo.human)
}

// hint name -> [caption, key binding (null: a plain tip)]
::SOLO_CALIB_HINTS <- {
	swap = ["캐릭터 스왑", "solo_swap"]
	gun = ["포탈 배치 핑: 봇 방의 포탈건이 쏩니다", "+mouse_menu"]
	stand_ping = ["버튼 보고 서 있기 핑: 버튼 위에 서 있기", "+mouse_menu"]
	press_ping = ["버튼 보고 누르기 핑: 버튼 누르기", "+mouse_menu"]
	pickup_ping = ["큐브 보고 집기 핑: 큐브 집기", "+mouse_menu"]
	enter_ping = ["포탈 보고 들어가기 핑: 포탈 들어가기", "+mouse_menu"]
	walk_ping = ["바닥 보고 걷기 핑: 그곳으로 걸어가기", "+mouse_menu"]
	place_ping = ["버튼 보고 누르기 핑: 버튼 위에 큐브 놓기", "+mouse_menu"]
}
::SoloCalib.shown <- ""   // which hint is up ("" none, else a key of SOLO_CALIB_HINTS)
::SoloCalibShow <- function(which) {
	if (SoloCalib.shown == which) return
	if (SoloCalib.shown != "") SoloHintEnd("solo_hint_" + SoloCalib.shown)
	SoloCalib.shown = which
	if (which != "") SoloHint("solo_hint_" + which, SOLO_CALIB_HINTS[which][0], SOLO_CALIB_HINTS[which][1])
}

// ---- tutorial hints for the bot's part in two rooms
// Two-button rooms: in room 1 (y -2300..-1500) Atlas stands on the button in the glass cell (it opens P-body's door,
// orange_door_2), in room 2 (y -1500..-900) P-body stands on its button (it opens Atlas's door, blue_door_2).
// The human sees "ping the bot onto the button" when the bot has to stand (nothing when it is their own turn).
::SOLO_CALIB_STAND <- [
	{ btn = Vector(-10136, -2008, 144), stander = "blue", walker = "orange", yMin = -2350, yMax = -1500 },
	{ btn = Vector(-10136, -1144, 144), stander = "orange", walker = "blue", yMin = -1500, yMax = -900 }
]
// Cube room (y 40..900, one lane each, split at x -10008): the pedestal button drops the lane's cube, which goes on the
// lane's cube button. Hints walk the human through the bot's lane: press -> pick up the cube -> put it on the button.
::SOLO_CALIB_CUBE_LANES <- [
	{ west = true, press = Vector(-10136, 420, 144), cube = "cube_dropper_1-cube_dropper_box", btn = Vector(-10136, 520, 142) },
	{ west = false, press = Vector(-9880, 420, 144), cube = "cube_dropper_2-cube_dropper_box", btn = Vector(-9880, 520, 142) }
]
::SoloOnSpot <- function(p, at, r) {
	local o = p.GetOrigin()
	return fabs(o.z - at.z) < 40 && (Vector(o.x, o.y, 0) - Vector(at.x, at.y, 0)).Length() < r
}
::SoloCalibTutorial <- function() {
	local me = SoloPlayerColor(Solo.human), h = Solo.human.GetOrigin(), b = Solo.bot.GetOrigin()
	local of = function(c) { return SoloPlayerColor(Solo.human) == c ? Solo.human : Solo.bot }
	// two-button rooms: the walker is still in the room and nobody stands on the button yet
	foreach (r in SOLO_CALIB_STAND) {
		local w = of(r.walker).GetOrigin()
		if (w.y < r.yMin || w.y > r.yMax || h.y < -2350 || h.y > -900) continue
		if (SoloOnSpot(Solo.human, r.btn, 40) || SoloOnSpot(Solo.bot, r.btn, 40)) return ""
		return me == r.stander ? "" : "stand_ping"
	}
	// cube room: the bot's lane
	// (the human alone in the room is enough: the bot's lane is the other one, wherever the bot is yet)
	if (h.y > 40 && h.y < 900 && fabs(h.x + 10008) < 400) {
		foreach (l in SOLO_CALIB_CUBE_LANES) {
			if ((h.x < -10008) == l.west) continue
			// the lowest cube of that name: once one drops, the dropper makes the next (same name) up in the dropper
			local cube = null, e = null
			while ((e = Entities.FindByName(e, l.cube)) != null) if (cube == null || e.GetOrigin().z < cube.GetOrigin().z) cube = e
			// waiting in the dropper (it sits at about z 350, the room floor is at 142)
			if (cube == null || (cube.GetOrigin().z > l.btn.z + 120 && !SoloHolding(cube))) return "press_ping"
			if (SoloHolding(cube)) return "place_ping"
			local c = cube.GetOrigin()
			if ((Vector(c.x, c.y, 0) - Vector(l.btn.x, l.btn.y, 0)).Length() < 40 && fabs(c.z - l.btn.z) < 40) return ""   // done
			return "pickup_ping"
		}
	}
	return ""
}

::SoloCalibTick <- function(t) {
	if (!SoloCalib.hooked) { SoloCalib.hooked = true; SoloCalibHook() }
	if (!Solo.ready) return
	if (SoloCalib.gunRoom) {
		local botGun = SoloPlayerColor(Solo.human) == "blue" ? "orange" : "blue"
		local botTaken = botGun in SoloCalib.taken
		::SoloSwapBlock = botTaken ? "지금은 스왑할 수 없어요 - 핑으로 내 방의 포탈건을 쏘세요" : "지금은 스왑할 수 없어요 - 포탈 배치 핑으로 봇 방의 포탈건을 쏘세요"
		SoloCalibShow(botTaken ? "" : SoloCalibGunStep())
		return
	}
	local n = SoloCalib.need
	if (n == 0) {
		// rooms where only the other colour can go on (a swap is forced there): the same swap hint
		local me = SoloPlayerColor(Solo.human), o = Solo.human.GetOrigin(), z = null
		foreach (zone in SOLO_CALIB_SWAP_ZONES)
			if (zone.want != me && (o - zone.centre).Length() < zone.radius) { z = zone; break }
		SoloCalibShow(z != null ? "swap" : SoloCalibTutorial())
		return
	}
	local want = n == 2 ? "orange" : "blue", me = SoloPlayerColor(Solo.human)
	if (want != me) { ::SoloSwapBlock = null; SoloCalibShow("swap"); return }
	SoloCalibShow("")
}
Solo.tickFns.append(SoloCalibTick)

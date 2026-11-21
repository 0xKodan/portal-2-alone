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
		e.__KeyValueFromString("hint_binding", binding)
		e.__KeyValueFromString("hint_icon_onscreen", "use_binding")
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

::SoloCalib.shown <- ""   // which hint is up: "", "swap", "gun"
::SoloCalibShow <- function(which) {
	if (SoloCalib.shown == which) return
	if (SoloCalib.shown == "swap") SoloHintEnd("solo_hint_swap")
	if (SoloCalib.shown == "gun") SoloHintEnd("solo_hint_gun")
	SoloCalib.shown = which
	if (which == "swap") SoloHint("solo_hint_swap", "캐릭터 스왑", "solo_swap")
	if (which == "gun") SoloHint("solo_hint_gun", "포탈 배치 핑: 봇 방의 포탈건이 쏩니다", "+mouse_menu")
}

::SoloCalibTick <- function(t) {
	if (!SoloCalib.hooked) { SoloCalib.hooked = true; SoloCalibHook() }
	if (!Solo.ready) return
	if (SoloCalib.gunRoom) {
		local botGun = SoloPlayerColor(Solo.human) == "blue" ? "orange" : "blue"
		local botTaken = botGun in SoloCalib.taken
		::SoloSwapBlock = botTaken ? "지금은 스왑할 수 없어요 - 핑으로 내 방의 포탈건을 쏘세요" : "지금은 스왑할 수 없어요 - 포탈 배치 핑으로 봇 방의 포탈건을 쏘세요"
		SoloCalibShow(botTaken ? "" : "gun")
		return
	}
	local n = SoloCalib.need
	if (n == 0) { SoloCalibShow(""); return }
	local want = n == 2 ? "orange" : "blue", me = SoloPlayerColor(Solo.human)
	if (want != me) { ::SoloSwapBlock = null; SoloCalibShow("swap"); return }
	SoloCalibShow("")
}
Solo.tickFns.append(SoloCalibTick)

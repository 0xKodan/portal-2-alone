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

// Sinking grate trap over goo in the cube-catch room (func_movelinear "move_box_kill", x -10148..-10048, y 1520..1568,
// z 110..118): stepping on it fires trigger_box_kill and sinks into the goo below, so keep the bot off it.
::SoloPathMapHazards = function(hazards) {
	hazards.append({ mins = Vector(-10160, 1510, 40), maxs = Vector(-10036, 1580, 130) })
}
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
	if (n == 0) {
		::SoloSwapBlock = null
		SoloCalib.panel = 0
		SoloCalib.wrongIn = 0
		SoloCalibNativeHint("")
	}
}

// The panel turns' own hints: each cell's trigger_once (trigger_<colour>_ping_hint_<n>) shows its toucher the map's
// hint once - the pinging colour gets ping_instructor_hint_A_<n> ("ping" with the key), the other one B_<n> ("wait").
// A human who starts as the waiting colour gets "wait" (and the mod's swap hint) while the bot's touch spent the ping
// hint; after the swap the human gets the map's ping hint here instead (the map ends both with a global EndHint).
::SoloCalib.panel <- 0     // the panel turn running (1 blue, 2 orange; the ping practice room's turn is not one)
::SoloCalib.wrongIn <- 0   // the panel turn in which the human has stood as the waiting colour
::SoloCalib.native <- ""   // the map's hint the mod put up for the human
::SoloCalibNativeHint <- function(name) {
	if (SoloCalib.native == name) return
	local e = SoloCalib.native != "" ? Entities.FindByName(null, SoloCalib.native) : null
	if (e != null) EntFireByHandle(e, "EndHint", "", 0, Solo.human, Solo.human)
	SoloCalib.native = name
	e = name != "" ? Entities.FindByName(null, name) : null
	if (e != null) EntFireByHandle(e, "ShowHint", "", 0, Solo.human, Solo.human)
	if (name != "") SoloLog("calibration: map hint " + name + " for the human")
}

::SoloCalibHook <- function() {
	local sc = null, e = Entities.FindByName(null, "script_ping_select_test")
	if (e != null) sc = e.GetScriptScope()
	if (sc != null) {
		foreach (pair in [["SelectChoicesBlueStart", 1], ["SelectChoicesOrangeStart", 2], ["SelectChoiceBlue", 0], ["SelectChoiceOrange", 0]]) {
			if (!(pair[0] in sc)) continue
			local orig = sc[pair[0]], n = pair[1]
			// SelectChoicesXStart() take no argument, SelectChoiceX(nChoice) one
			if (n != 0) sc[pair[0]] <- function() : (orig, n, sc) { orig.call(sc); SoloCalibNeed(n); SoloCalib.panel = n }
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
		local e = null, openInBotRoom = 0
		while ((e = Entities.FindByClassname(e, "prop_portal")) != null) {
			if ((e in SoloPortal.info) && !SoloPortal.info[e].open) continue
			local o = e.GetOrigin()
			if ((o.x < -10011) == botWest && o.y > -4900 && o.y < -2900 && fabs(o.x + 10011) < 700) openInBotRoom++
		}
		if (openInBotRoom >= 2) { SoloCalib.gunStep = 1; SoloLog("gun room: both portals are open in the bot's room") }
	}
	local b = Solo.bot.GetOrigin()
	if (SoloCalib.gunStep == 1 && SoloCalib.botLast != null && (b - SoloCalib.botLast).Length() > 96) { SoloCalib.gunStep = 2; SoloLog("gun room: the bot went through a portal") }
	SoloCalib.botLast = b
	return ["gun", "enter_ping", "walk_ping"][SoloCalib.gunStep]
}
// The walk hint, once the bot went through a portal, stays up until the human has used a walk (move) ping once - also
// after the bot's gun is picked up and after the gun room ends.
::SoloCalib.walked <- false
::SoloCalibWalkPending <- function() { return SoloCalib.gunStep == 2 && !SoloCalib.walked }
::SoloCalibNoteWalk <- function(sig) {
	if (sig.cmd != "move_here" || !SoloCalibWalkPending()) return
	if (SoloSigEntity(sig, SOLO_FLOOR_BUTTON_CLASSES, 48) != null) return
	SoloCalib.walked = true
	SoloLog("gun room: walk ping used - walk hint done")
}
// The two-button rooms' "stand on the button" hint stays up until the button is actually pressed (not the moment the
// ping is placed). Once the human has used the stand ping and a button is pressed, the hint ends for good.
::SoloCalib.stood <- false
::SoloCalib.standDone <- false
::SoloCalib.btnHooked <- false
::SoloCalib.btnDown <- [false, false]
::SoloCalibBtnPress <- function(i) {
	if (i < 0 || i >= SoloCalib.btnDown.len()) return
	SoloCalib.btnDown[i] = true
	if (SoloCalib.stood && !SoloCalib.standDone) {
		SoloCalib.standDone = true
		SoloLog("calibration: stand button " + i + " pressed - stand hint done")
	}
}
::SoloCalibBtnRelease <- function(i) {
	if (i < 0 || i >= SoloCalib.btnDown.len()) return
	SoloCalib.btnDown[i] = false
}
::SoloCalibHookButtons <- function() {
	foreach (i, r in SOLO_CALIB_STAND) {
		local e = Entities.FindByClassnameNearest("prop_floor_button", r.btn, 32)
		if (e == null) continue
		EntFireByHandle(e, "AddOutput", "OnPressed @glados:RunScriptCode:SoloCalibBtnPress(" + i + "):0:-1", 0, null, null)
		EntFireByHandle(e, "AddOutput", "OnUnPressed @glados:RunScriptCode:SoloCalibBtnRelease(" + i + "):0:-1", 0, null, null)
	}
}
::SoloCalibNoteStand <- function(sig) {
	if (SoloCalib.stood) return
	if (sig.cmd != "button_press" && !(sig.cmd == "move_here" && SoloSigEntity(sig, SOLO_FLOOR_BUTTON_CLASSES, 48) != null)) return
	SoloCalib.stood = true
	if (SoloCalib.btnDown[0] || SoloCalib.btnDown[1]) SoloCalib.standDone = true
	SoloLog("calibration: stand ping used" + (SoloCalib.standDone ? " - stand hint done" : " (waiting for button press)"))
}
::SoloCalibWatchPending <- function() { return SoloCalibWalkPending() || !SoloCalib.stood }
// the radial override outside the gun room, while a ping hint is pending: it notes the ping and lets it through
::SoloCalibWalkWatch <- function(sig) {
	SoloCalibNoteWalk(sig)
	SoloCalibNoteStand(sig)
	return false
}

// normal ping ("look") -> the human's colour's gun, portal-place ping -> the bot's colour's gun
::SoloCalibGunPing <- function(sig) {
	SoloCalibNoteWalk(sig)
	SoloCalibNoteStand(sig)
	local mine = SoloPlayerColor(Solo.human), other = mine == "blue" ? "orange" : "blue", color = null
	if (sig.cmd == "look") color = mine
	else if (sig.cmd.find("portal_place") == 0) color = other
	if (color == null || color in SoloCalib.taken) return false
	if (fabs(sig.pos.x) > 65536 || fabs(sig.pos.y) > 65536 || fabs(sig.pos.z) > 65536) return true
	local tank = Entities.FindByName(null, "tank_portalgun_" + color)
	if (tank == null) return false   // gun already taken: normal handling
	EntFireByHandle(tank, "Activate", "", 0, null, null)
	EntFireByHandle(tank, "SetTargetPosition", format("%.1f %.1f %.1f", sig.pos.x, sig.pos.y, sig.pos.z), 0, null, null)
	// branch_portalgun_<colour> (logic_branch): true -> FirePortal1, false -> FirePortal2 (with the matching sprite
	// colour and muzzle flash). A portal-place ping sets the value to the pinged portal (portal_place_wall = 1,
	// portal_place_floor = 2, as in SoloSigSlot); a normal ping has no portal of its own, so it keeps alternating
	// (kept here rather than with ToggleTest, so the slot of every shot is known).
	local first = false
	if (sig.cmd == "portal_place_wall") first = true
	else if (sig.cmd == "portal_place_floor") first = false
	else first = !(color in SoloCalib.flip && SoloCalib.flip[color])
	SoloCalib.flip[color] <- first
	local owner = color == mine ? Solo.human : Solo.bot
	SoloLater(0.6, function() : (color, first, owner) { SoloCalibGunFire(color, first, owner) })
	SoloLog("gun room: " + sig.cmd + " -> " + color + " gun at " + SoloVecStr(sig.pos))
	return true
}
::SoloCalib.flip <- {}   // colour -> the last shot was portal 1

// A pedestal gun has no owner, and FirePortal on an ownerless gun picks its portal set itself (server.dll, the
// FirePortal body at 0x10401f60): the FIRST player, by entity index, whose team is the GUN's team - the gun's linkage
// becomes that player's entity index. Unswapped that is right (Atlas = entity 1 = set 1), but with the human swapped to
// P-body the blue gun found the bot (entity 2, now blue) and fired set 2 - P-body's portals (F8 report 2026-12-02).
// So for the shot the player whose entity index is the owner's set takes the GUN's team (and the other player the other
// team) - the gun keeps its own. Lending the gun the player's team instead picked the right set too, but the portal
// opened with the lent team, and its flames keep the team it opened with: P-body's red portal burned purple (Atlas's
// portal 2), mended team or not (tests/calib_gun_fx: flipping the players instead opens it red). The shot is serviced in
// the same frame (the branch and the gun's FirePortal are 0-delay I/O), so the teams go back on the next script tick;
// meanwhile nothing mends portal or gun teams from the players' (SoloTeamsFlipped, portals.nut).
::SoloCalibGunFire <- function(color, first, owner) {
	local gun = Entities.FindByName(null, "portalgun_" + color)
	if (gun == null || owner == null || !owner.IsValid()) return
	local idx = first ? 0 : 1, want = SoloLinkageOf(owner), lend = null
	foreach (p in [Solo.human, Solo.bot]) if (SoloEntIndex(p) == want) lend = p
	local team = gun.GetTeam()
	SoloPortalExpect(owner, idx)   // (before the flip: the set is read from the owner's team)
	if (lend != null && lend.GetTeam() != team && !::SoloTeamsFlipped) {
		local h = Solo.human, b = Solo.bot, th = h.GetTeam(), tb = b.GetTeam()
		local other = lend == h ? b : h
		::SoloTeamsFlipped = true
		// Write m_iTeamNum via the "teamnumber" keyfield instead of SetTeam() so ChangeTeam() / player_team
		// never fires (which would make C_GameInstructor close and flicker open tutorial hints).
		lend.__KeyValueFromInt("teamnumber", team); other.__KeyValueFromInt("teamnumber", team == 2 ? 3 : 2)
		if (lend.GetTeam() != team) { lend.SetTeam(team); other.SetTeam(team == 2 ? 3 : 2) }
		SoloSysLater(0.01, function() : (h, b, th, tb) {
			if (h.IsValid()) { h.__KeyValueFromInt("teamnumber", th); if (h.GetTeam() != th) h.SetTeam(th) }
			if (b.IsValid()) { b.__KeyValueFromInt("teamnumber", tb); if (b.GetTeam() != tb) b.SetTeam(tb) }
			::SoloTeamsFlipped = false
			foreach (p, k in SoloPortal.info) if (k.open && p.IsValid()) SoloEnsureTeam(p)
		})
	}
	EntFire("branch_portalgun_" + color, "SetValueTest", first ? "1" : "0", 0)
	SoloSysLater(0.5, function() : (owner, idx) {
		local p = SoloPortalOf(owner, idx)
		if (p != null) SoloEnsureFirer(p)
	})
	SoloLog("gun room: " + color + " gun fires portal " + (idx + 1) + " of set " + want + " (players flipped for the shot: " + ::SoloTeamsFlipped + ")")
}

// (SoloHint / SoloHintEnd: hud.nut)

// hint name -> [caption ([Korean, English]), key binding (null: a plain tip)]
::SOLO_CALIB_HINTS <- {
	swap = [["파트너로 전환", "Switch to partner"], "solo_swap"]
	gun = [["길게 누른 채 파트너 방에 포털 선택", "Hold and select the portal icon in your partner's room"], "+mouse_menu"]
	stand_ping = [["버튼을 보고 서 있기 지시", "Ping the button to stand on it"], "+mouse_menu"]
	press_ping = [["버튼을 보고 누르기 지시", "Ping the button to press it"], "+mouse_menu"]
	pickup_ping = [["큐브를 보고 집기 지시", "Ping the cube to pick it up"], "+mouse_menu"]
	enter_ping = [["포털을 보고 통과 지시", "Ping the portal to go through"], "+mouse_menu"]
	walk_ping = [["바닥을 보고 이동 지시", "Ping the floor to move there"], "+mouse_menu"]
	place_ping = [["버튼을 보고 큐브 놓기 지시", "Ping the button to place the cube"], "+mouse_menu"]
}
::SoloCalib.shown <- ""   // which hint is up ("" none, else a key of SOLO_CALIB_HINTS)
::SoloCalib.wasDead <- false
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
// yMin..yMax: where the walker waits for its door (both doors are at y about -1500: orange_door_2 for room 1,
// blue_door_2 at x -9880 for room 2). In room 2 Atlas still waits in room 1 while P-body (already through its door,
// sMin) stands on the button - the hint goes once Atlas walks through.
::SOLO_CALIB_STAND <- [
	{ btn = Vector(-10136, -2008, 144), stander = "blue", walker = "orange", yMin = -2350, yMax = -1500, sMin = -99999 },
	{ btn = Vector(-10136, -1144, 144), stander = "orange", walker = "blue", yMin = -2350, yMax = -1500, sMin = -1500 }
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
	// two-button rooms: hide while the button is pressed, and end for good once pressed after a stand ping
	foreach (i, r in SOLO_CALIB_STAND) {
		local w = of(r.walker).GetOrigin()
		if (w.y < r.yMin || w.y > r.yMax || h.y < -2350 || h.y > -900 || of(r.stander).GetOrigin().y < r.sMin) continue
		return me == r.stander || SoloCalib.standDone || SoloCalib.btnDown[i] ? "" : "stand_ping"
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
	if (!SoloCalib.btnHooked) { SoloCalib.btnHooked = true; SoloCalibHookButtons() }
	if (!Solo.ready) return
	// C_GameInstructor closes all open hints on player_death; re-show after respawn
	if (Solo.human.GetHealth() <= 0) { SoloCalib.wasDead = true; return }
	if (SoloCalib.wasDead) { SoloCalib.wasDead = false; SoloCalib.shown = "" }
	// a swap changes the human's team, and the game's instructor closes its hints with it: show the step again a moment
	// later (as the other maps' hints do; not for the gun room's own brief team flip, SoloTeamsFlipped)
	if (!::SoloTeamsFlipped) {
		local team = Solo.human.GetTeam()
		if (!("team" in SoloCalib)) SoloCalib.team <- team
		if (team != SoloCalib.team) { SoloCalib.team = team; SoloCalib.shown = ""; SoloCalib.reshowAt <- t + 0.2 }
	}
	if (("reshowAt" in SoloCalib) && t < SoloCalib.reshowAt) return
	if (SoloCalib.gunRoom) {
		// a script reload keeps the hook as the old function (it is running state): put the current one back
		if (::SoloRadialOverride != SoloCalibGunPing) ::SoloRadialOverride = SoloCalibGunPing
		if (::SoloTeamsFlipped) return
		local botGun = SoloPlayerColor(Solo.human) == "blue" ? "orange" : "blue"
		local botTaken = botGun in SoloCalib.taken
		::SoloSwapBlock = botTaken ? SoloL("지금은 스왑할 수 없어요 - 핑으로 내 방의 포털건을 쏘세요", "Can't swap right now - ping the portal gun in your room to shoot it") : SoloL("지금은 스왑할 수 없어요 - 포털 배치 핑으로 봇 방의 포털건을 쏘세요", "Can't swap right now - use the portal ping to shoot the portal gun in your partner's room")
		local step = botTaken ? "" : SoloCalibGunStep()
		SoloCalibShow(SoloCalibWalkPending() ? "walk_ping" : step)
		return
	}
	// outside the gun room: watch for the walk / stand ping while its hint is still pending (a reload keeps the old function)
	local watch = SoloCalibWatchPending()
	if (watch && ::SoloRadialOverride != SoloCalibWalkWatch) ::SoloRadialOverride = SoloCalibWalkWatch
	else if (!watch && ::SoloRadialOverride != null && ::SoloRadialOverride == SoloCalibWalkWatch) ::SoloRadialOverride = null
	local n = SoloCalib.need
	if (n == 0) {
		// rooms where only the other colour can go on (a swap is forced there): the same swap hint
		local me = SoloPlayerColor(Solo.human), o = Solo.human.GetOrigin(), z = null
		foreach (zone in SOLO_CALIB_SWAP_ZONES)
			if (zone.want != me && (o - zone.centre).Length() < zone.radius) { z = zone; break }
		local tut = SoloCalibTutorial()
		SoloCalibShow(z != null ? "swap" : (tut != "" ? tut : (SoloCalibWalkPending() ? "walk_ping" : "")))
		return
	}
	local want = n == 2 ? "orange" : "blue", me = SoloPlayerColor(Solo.human)
	local panel = SoloCalib.panel == n
	if (want != me) {
		::SoloSwapBlock = null
		if (panel) { SoloCalib.wrongIn = n; SoloCalibNativeHint("") }
		SoloCalibShow("swap")
		return
	}
	SoloCalibShow("")
	if (panel && SoloCalib.wrongIn == n && SoloCalib.native == "") {
		// swapped in: the "wait" hint the human got as the other colour goes, the ping hint comes
		local w = Entities.FindByName(null, "ping_instructor_hint_B_" + n)
		if (w != null) EntFireByHandle(w, "EndHint", "", 0, Solo.human, Solo.human)
		SoloCalibNativeHint("ping_instructor_hint_A_" + n)
	}
}
Solo.tickFns.append(SoloCalibTick)

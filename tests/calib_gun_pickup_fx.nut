// mp_coop_start gun room, human swapped to P-body: the pedestal guns' portals got an extra aura in the other
// character's colour - blue around P-body's yellow portal 1, yellow around Atlas's portal 1 (user screenshots
// 2026-12-03). The edge flames are coloured on the client when the portal opens, from its firer's team; a pedestal shot
// opens it with the other player as firer (teams flipped for the shot). The plugin now rebuilds the edge once setfirer
// has put the owner in (log "portal edge N: recoloured").
// Pings of the user's third run, then screenshots of P-body's portal 1 and Atlas's portal 1 from 250 units in front,
// before and after the human picks up the orange gun.
::PF <- { stage = 0, until = 0.0, pi = 0, shots = [] }
::PFW <- function(t, s) { PF.until = t + s; PF.stage++ }

::PFPing <- function(cmd, target) {
	SoloOnRadial(-1, format("signify %s -1 0.00 %.2f %.2f %.2f 1.00 0.00 0.00", cmd, target.x, target.y, target.z))
}
::PFLook <- function(portal) {
	local n = portal.GetForwardVector(), c = portal.GetOrigin()
	local side = Vector(-n.y, n.x, 0)
	local eye = c + n * 250 + side * 60
	local h = Solo.human
	h.SetOrigin(Vector(eye.x, eye.y, eye.z - 64)); h.SetVelocity(Vector(0, 0, 0))
	local a = SoloVecAng(c - h.EyePosition())
	SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
}
::PFShot <- function(name, portal) {
	SoloLog("pf " + name + ": portal " + portal + " team " + portal.GetTeam())
	SoloServerCmd("cmd1 solo_clientportal " + SoloEntIndex(portal))
	SoloServerCmd("jpeg pf_" + name + " 90")
}
::PFEnd <- function() { SoloServerCmd("volume 0.025"); SoloServerCmd("quit"); PF.stage = 100 }
// the shots of one round: [name, portal] in order, a look then a shot each
::PFRound <- function(t, tag) {
	if (PF.shots.len() == 0) {
		PF.shots = [["pbody1_" + tag, SoloPortalOf(Solo.human, 0)], ["atlas1_" + tag, SoloPortalOf(Solo.bot, 0)]]
		PF.shots[0].append(false); PF.shots[1].append(false)
	}
	foreach (s in PF.shots) {
		if (s[1] == null) { SoloTest(false, "calib_pickup_fx_portal_" + s[0], "none"); s[2] = true; continue }
		if (s[2]) continue
		if (!("looked" in PF) || PF.looked != s[0]) { PF.looked <- s[0]; PFLook(s[1]); PF.until = t + 1.0; return false }
		PFShot(s[0], s[1]); s[2] = true; PF.until = t + 0.5; return false
	}
	PF.shots = []
	return true
}

::PFStep <- function(t) {
	if (!Solo.ready || t < PF.until) return
	if (PF.stage < 100 && Time() > 180) { SoloTest(false, "calib_pickup_fx_watchdog", "stage " + PF.stage); PFEnd(); return }
	switch (PF.stage) {
	case 0:
		if (!SoloSettled() || !("SoloReadyT" in getroottable()) || Time() - ::SoloReadyT < 5.5) return
		SoloServerCmd("volume 0")
		SoloServerCmd("stopvideos")
		SoloCmd_Swap()
		PFW(t, 2.0); break
	case 1:
		SoloTest(Solo.human.GetTeam() == 2, "calib_pickup_fx_swapped", "human team " + Solo.human.GetTeam())
		local f = SoloFindFloor(-10004, -4400, 80, -40)
		Solo.human.SetOrigin((f ? f : Vector(-10004, -4400, 0)) + Vector(0, 0, 4)); Solo.bot.SetOrigin((f ? f : Vector(-10004, -4400, 0)) + Vector(0, 40, 4))
		Solo.human.SetVelocity(Vector(0, 0, 0)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		PFW(t, 1.0); break
	case 2:
		if (!SoloCalib.gunRoom) { if (t > PF.until + 40) { SoloTest(false, "calib_pickup_fx_room", ""); PF.stage = 30 }; return }
		PFW(t, 8.0); break
	case 3:
		if (PF.pi == 0) SoloCalib.flip["orange"] <- false
		local pings = [["look", Vector(-10104.0, -3845.5, 72.7)], ["look", Vector(-10092.4, -3522.5, 298.2)],
			["portal_place_wall", Vector(-9624.0, -3860.3, 62.7)]]
		PFPing(pings[PF.pi][0], pings[PF.pi][1])
		PF.pi++
		PF.until = t + 2.5
		if (PF.pi >= pings.len()) PF.stage = 4
		break
	case 4:
		if (PFRound(t, "a_before")) PFW(t, 0.1)
		break
	case 5:   // pick up the orange gun: stand on it and press use
		local g = Entities.FindByName(null, "portalgun_orange")
		if (g == null) { SoloTest(false, "calib_pickup_fx_gun", "no portalgun_orange"); PF.stage = 30; return }
		local o = g.GetOrigin()
		Solo.human.SetOrigin(Vector(o.x, o.y, o.z - 40)); Solo.human.SetVelocity(Vector(0, 0, 0))
		SoloServerCmd("cmd1 +use")
		PFW(t, 0.3); break
	case 6:
		SoloServerCmd("cmd1 -use")
		if (!("orange" in SoloCalib.taken)) {
			if (t > PF.until + 8) { SoloTest(false, "calib_pickup_fx_pickup", "gun not taken"); PF.stage = 30 }
			else { local g = Entities.FindByName(null, "portalgun_orange"); if (g) { local o = g.GetOrigin(); SoloServerCmd("cmd1 +use"); Solo.human.SetOrigin(Vector(o.x, o.y, o.z - 40)) } }
			return
		}
		SoloTest(true, "calib_pickup_fx_pickup", "")
		PFW(t, 8.0); break   // (the wall panels between the rooms open after the pickup)
	case 7:
		if (PFRound(t, "b_after_pickup")) { PF.stage = 30; PF.until = t + 0.5 }
		break
	case 30: PFEnd(); break
	}
}
Solo.tickFns.append(PFStep)

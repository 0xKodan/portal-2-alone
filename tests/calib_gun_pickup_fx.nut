// mp_coop_start gun room, human swapped to P-body: Atlas's portal 1 (blue pedestal gun) burned with yellow flames
// (P-body's portal 1) after the human picked up the orange gun, though its team and firer were right (F8 2026-12-03).
// Repro: orange portal 1 + 2, blue portal 1, then the human picks up the orange gun. Screenshots in front of Atlas's
// portal 1 before the pickup, after it, and after two candidate fixes: (c) the blue pedestal gun's team toggled
// 3 -> 2 -> 3 (a gun's team change re-stamps its portals), (d) the portal's own team toggled 3 -> 2 -> 3.
::PF <- { stage = 0, until = 0.0, portal = null, gun = null }
::PFW <- function(t, s) { PF.until = t + s; PF.stage++ }

::PFPing <- function(cmd, target) {
	SoloOnRadial(-1, format("signify %s -1 0.00 %.2f %.2f %.2f 1.00 0.00 0.00", cmd, target.x, target.y, target.z))
}
// where the user stood (F8 report: the orange room, looking through the striped glass at Atlas's portal 1)
::PFLook <- function(portal) {
	local h = Solo.human
	h.SetOrigin(Vector(-10060.0, -3860.0, 8.0)); h.SetVelocity(Vector(0, 0, 0))
	local a = SoloVecAng(portal.GetOrigin() - h.EyePosition())
	SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
}
::PFShot <- function(name) {
	local p = PF.portal
	SoloLog("pf " + name + ": portal team " + p.GetTeam() + " blue gun team " + (PF.gun ? PF.gun.GetTeam() : -1))
	SoloServerCmd("cmd1 solo_clientportal " + SoloEntIndex(p))
	SoloServerCmd("jpeg pf_" + name + " 90")
}
::PFEnd <- function() { SoloServerCmd("volume 0.025"); SoloServerCmd("quit"); PF.stage = 100 }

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
	case 3:   // the pings of the user's run (F8 2026-12-03, second run), in order
		if (!("pi" in PF)) { PF.pi <- 0; SoloCalib.flip["orange"] <- false }
		local pings = [["look", Vector(-10094.0, -3512.4, 299.9)], ["portal_place_wall", Vector(-10104.0, -3872.8, 75.3)],
			["look", Vector(-10104.0, -3868.6, 63.6)], ["portal_place_wall", Vector(-9624.0, -3860.3, 62.7)]]
		PFPing(pings[PF.pi][0], pings[PF.pi][1])
		PF.pi++
		PF.until = t + 2.5
		if (PF.pi >= pings.len()) PF.stage = 6
		break
	case 6:
		PF.portal = SoloPortalOf(Solo.bot, 0)
		PF.gun = Entities.FindByName(null, "portalgun_blue")
		SoloTest(PF.portal != null && SoloPortalOpen(PF.portal), "calib_pickup_fx_atlas_portal1", PF.portal ? SoloVecStr(PF.portal.GetOrigin()) : "none")
		if (PF.portal == null) { PF.stage = 30; return }
		PFLook(PF.portal)
		PFW(t, 1.0); break
	case 7:
		PFShot("a_before")
		PFW(t, 1.0); break
	case 8:   // pick up the orange gun: stand on it and press use
		local g = Entities.FindByName(null, "portalgun_orange")
		if (g == null) { SoloTest(false, "calib_pickup_fx_gun", "no portalgun_orange"); PF.stage = 30; return }
		local o = g.GetOrigin()
		SoloLog("pf: orange gun at " + SoloVecStr(o))
		Solo.human.SetOrigin(Vector(o.x, o.y, o.z - 40)); Solo.human.SetVelocity(Vector(0, 0, 0))
		SoloServerCmd("cmd1 +use")
		PFW(t, 0.3); break
	case 9:
		SoloServerCmd("cmd1 -use")
		if (!("orange" in SoloCalib.taken)) {
			if (t > PF.until + 8) { SoloTest(false, "calib_pickup_fx_pickup", "gun not taken"); PF.stage = 30 }
			else { local g = Entities.FindByName(null, "portalgun_orange"); if (g) { local o = g.GetOrigin(); SoloServerCmd("cmd1 +use"); Solo.human.SetOrigin(Vector(o.x, o.y, o.z - 40)) } }
			return
		}
		SoloTest(true, "calib_pickup_fx_pickup", "")
		PFW(t, 1.5); break
	case 10:
		PFLook(PF.portal)
		PFW(t, 1.0); break
	case 11:
		PFShot("b_after_pickup")
		PFW(t, 0.5); break
	case 12:
		if (PF.gun) PF.gun.SetTeam(2)
		PFW(t, 0.1); break
	case 13:
		if (PF.gun) PF.gun.SetTeam(3)
		PFW(t, 1.0); break
	case 14:
		PFShot("c_guntoggle")
		PFW(t, 0.5); break
	case 15:
		PF.portal.SetTeam(2)
		PFW(t, 0.1); break
	case 16:
		PF.portal.SetTeam(3)
		PFW(t, 1.0); break
	case 17:
		PFShot("d_portaltoggle")
		PF.stage = 30; PF.until = t + 1.0; break
	case 30: PFEnd(); break
	}
}
Solo.tickFns.append(PFStep)

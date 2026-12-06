// The outline of a portal behind a wall: right while the human is Atlas, reversed after a swap (user report).
// The outline colour follows the portal entity's own team (the shot copies the GUN's team), not the firer; the gun
// kept its old team across a swap. mp_coop_tbeam_polarity3:
// the human's REAL gun shoots a floor portal (Atlas), swap, shoots again (P-body), swap back, shoots again (Atlas);
// the bot's gun the same. Logs each portal's team on the server and on the client after every shot.
::PO <- { stage = 0, until = 0.0, spot = Vector(352, 200, -191), target = Vector(256, 255.7, -184), target2 = Vector(352, 120, -191) }
::POW <- function(t, s) { PO.until = t + s; PO.stage++ }
::POLog <- function(tag) {
	local e = null
	while ((e = Entities.FindByClassname(e, "prop_portal")) != null) {
		if (e.GetOrigin().Length() < 1) continue
		SoloServerCmd("cmd1 solo_clientportal " + e.entindex())
		SoloLog("PO " + tag + " " + e + " at " + SoloVecStr(e.GetOrigin()) + " server team " + e.GetTeam() + (e in SoloPortal.info ? " group " + SoloPortal.info[e].group + " #" + SoloPortal.info[e].idx : ""))
	}
	SoloLog("PO " + tag + ": human team " + Solo.human.GetTeam() + " linkage " + SoloLinkageOf(Solo.human) + ", bot team " + Solo.bot.GetTeam() + " linkage " + SoloLinkageOf(Solo.bot))
}
::POCheck <- function(tag) {   // every tracked open portal carries its owner's team (the outline's colour)
	local bad = []
	foreach (p, k in SoloPortal.info) {
		if (!p.IsValid() || !k.open || p.GetOrigin().Length() < 1) continue
		local o = SoloPlayerOfGroup(k.group)
		if (p.GetTeam() != o.GetTeam()) bad.append(p + " team " + p.GetTeam() + " owner team " + o.GetTeam())
	}
	SoloTest(bad.len() == 0, "portal_outline_team_" + tag, bad.len() == 0 ? "all match" : bad.reduce(function(a, b) { return a + "; " + b }))
}
::POClear <- function() { local e = null; while ((e = Entities.FindByClassname(e, "prop_portal")) != null) EntFireByHandle(e, "Fizzle", "", 0, null, null) }
::POHumanShoot <- function(idx, target) {
	Solo.human.SetOrigin(target + Vector(60, 0, 8)); Solo.human.SetVelocity(Vector(0, 0, 0))
	local a = SoloVecAng(target - (target + Vector(60, 0, 72)))
	SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
	SoloPortalExpect(Solo.human, idx)
	EntFireByHandle(SoloGunOf(Solo.human), idx == 0 ? "FirePortal1" : "FirePortal2", "", 0.3, null, null)
	Solo.bot.SetOrigin(PO.spot + Vector(0, -200, 0)); Solo.bot.SetVelocity(Vector(0, 0, 0))
}
::POBotShoot <- function(idx, target) {
	Solo.bot.SetOrigin(target + Vector(60, 0, 8)); Solo.bot.SetVelocity(Vector(0, 0, 0))
	Solo.human.SetOrigin(PO.spot + Vector(0, -200, 0)); Solo.human.SetVelocity(Vector(0, 0, 0))
	SoloBotFire(idx, { pos = target, normal = Vector(0, 0, 1), dir = Vector(0, 0, -1), isFloor = true, isWall = false })
}
::POStep <- function(t) {
	if (PO.stage < 100 && Time() > 170) { SoloTest(false, "portal_outline_watchdog", "stage " + PO.stage); SoloServerCmd("quit"); PO.stage = 100; return }
	if ((PO.stage == 0 && !SoloSettled()) || t < PO.until || PO.stage >= 100) return
	switch (PO.stage) {
	case 0: SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("stopvideos"); POW(t, 0.5); break
	case 1: POHumanShoot(0, PO.target); POW(t, 1.5); break
	case 2: POLog("1 human atlas shot"); POClear(); POW(t, 0.5); break
	case 3: POBotShoot(1, PO.target); POW(t, 2.0); break
	case 4: POLog("2 bot pbody shot"); SoloSwap(); POW(t, 3.0); break
	case 5: POLog("3 after swap"); POCheck("after_swap"); POClear(); POW(t, 0.5); break
	case 6: POHumanShoot(0, PO.target); POW(t, 1.5); break
	case 7: POLog("4 human pbody shot"); POCheck("human_pbody_shot"); POClear(); POW(t, 0.5); break
	case 8: POBotShoot(1, PO.target); POW(t, 2.0); break
	case 9: POLog("5 bot atlas shot"); POCheck("bot_atlas_shot"); POHumanShoot(1, PO.target); POW(t, 1.5); break
	case 10: POLog("6 human pbody shot #1 (bot's atlas portal is there)"); POCheck("human_pbody_shot2"); POClear(); POW(t, 0.5); break
	// visual: an open pair behind the wall, its team switched while it stays open - does the outline follow at once?
	case 11:
		Solo.human.SetOrigin(PO.spot); Solo.human.SetVelocity(Vector(0, 0, 0))
		Solo.bot.SetOrigin(PO.spot + Vector(-200, -60, 0)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		SoloServerCmd("cmd1 setang 0 90 0")
		SoloServerCmd("cmd1 portal_place 2 0 352 384 -128 0 -90 0")
		SoloServerCmd("cmd1 portal_place 2 1 212 384 -128 0 -90 0")
		POW(t, 1.0); break
	case 12: POLog("7 pbody pair behind the wall"); SoloServerCmd("jpeg outline_a_pbody_pair 85"); POW(t, 0.4); break
	case 13: { local e = null; while ((e = Entities.FindByClassname(e, "prop_portal")) != null) if (e.GetOrigin().y > 380) e.SetTeam(3) } POW(t, 1.0); break
	case 14: POLog("8 same pair, team 3"); SoloServerCmd("jpeg outline_b_team3 85"); POW(t, 0.4); break
	case 15: SoloServerCmd("quit"); PO.stage = 100; break
	}
}
Solo.tickFns.append(POStep)

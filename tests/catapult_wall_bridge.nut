// mp_coop_catapult_wall_intro, report 29 (and the user's screenshot): the human sends the upper light bridge through
// their wall portal (128 -1470.7 381.3) into a ceiling portal over the goo, so it hangs down as a slanted wall in the
// faith plate's arc. The thrown bot hits it, slides along it toward the exit door ledge (x -560) and fell short into
// the goo. The bot should come down on the door ledge (z 64) where the human stands.
::CWB <- { stage = 0, until = 0.0, k = 0, minZ = 9999.0, logT = 0.0, t0 = 0.0, landed = null, cases = [
	{ ceil = Vector(-416.1, -1985.2, 400.0) },
	{ ceil = Vector(-398.5, -1984.8, 400.0) }
] }
::CWBStep <- function(t) {
	if (CWB.stage >= 100) return
	if (t > 170) { SoloTest(false, "catapult_wall_bridge_watchdog", "stage " + CWB.stage); SoloServerCmd("quit"); CWB.stage = 100; return }
	if (t < CWB.until || (CWB.stage == 0 && !SoloSettled())) return
	local c = CWB.cases[CWB.k]
	switch (CWB.stage) {
	case 0:
		Solo.human.SetOrigin(Vector(-675.0, -2026.0, 64.0))
		Solo.human.SetVelocity(Vector(0, 0, 0))
		SoloTestPortal(Solo.human, 0, Vector(128.0, -1470.7, 381.3), Vector(-1, 0, 0))
		// the ceiling portal turned like the report's (bridge up (0.3 -0.9 0)): pitch 90, yaw -71.6
		SoloPortalExpect(Solo.human, 1)
		SoloServerCmd(format("portal_place %d 1 %.1f %.1f %.1f 90 -71.57 0", SoloLinkageOf(Solo.human), c.ceil.x, c.ceil.y, c.ceil.z - 0.5))
		CWB.until = t + 1.5
		break
	case 1:
		local e = null
		while ((e = Entities.FindByClassname(e, "projected_wall_entity")) != null)
			SoloLog("cwb bridge " + e + " org " + SoloVecStr(e.GetOrigin()) + " f " + SoloVecStr(e.GetForwardVector()) + " u " + SoloVecStr(e.GetUpVector()))
		foreach (x in [-560.0, -580.0, -600.0, -620.0, -640.0, -660.0]) {
			local f = SoloFindFloor(x, -1990.0, 200.0, -260.0)
			SoloLog(format("cwb ledge probe x %.0f: %s", x, f == null ? "-" : SoloVecStr(f)))
		}
		Solo.bot.SetOrigin(Vector(-254.0, -1378.0, -64.0))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		CWB.until = t + 1.0
		break
	case 2:
		local plate = SoloFaithPlateNear(Vector(-448, -1472, -56))
		SoloBotOntoFaithPlate(plate)
		CWB.minZ = 9999.0; CWB.t0 = t; CWB.landed = null
		CWB.stage = 3
		return
	case 3:
		local o = Solo.bot.GetOrigin(), v = Solo.bot.GetVelocity()
		if (::SoloBotFlung != 0.0 && t - CWB.logT >= 0.05) {
			CWB.logT = t
			SoloLog("cwb fly " + SoloVecStr(o) + " v " + SoloVecStr(v))
		}
		if (::SoloBotFlung != 0.0 && o.z < CWB.minZ) CWB.minZ = o.z
		if (::SoloBotThrowT > CWB.t0 && ::SoloBotFlung == 0.0 && t - ::SoloBotThrowT > 0.5) { CWB.landed = o; CWB.stage = 4; return }
		if (t - CWB.t0 > 12.0 || Solo.bot.GetHealth() <= 0 || (::SoloBotThrowT > CWB.t0 && o.z < -120.0)) { CWB.landed = o; CWB.stage = 4; return }
		return
	case 4:
		local o = CWB.landed
		local ok = o.z > 40.0 && o.x < -560.0 && fabs(o.y + 1990.0) < 120.0
		SoloTest(ok, "catapult_wall_bridge_" + CWB.k, SoloVecStr(o) + " minZ " + CWB.minZ)
		if (!ok) SoloServerCmd("jpeg catapult_wall_bridge_" + CWB.k + " 85")
		CWB.until = t + 4.0   // (a dead bot respawns meanwhile)
		break
	case 5:
		CWB.k++
		if (CWB.k < CWB.cases.len()) { CWB.stage = 0; return }
		SoloServerCmd("quit"); CWB.stage = 100; return
	}
	CWB.stage++
}
Solo.tickFns.append(CWBStep)

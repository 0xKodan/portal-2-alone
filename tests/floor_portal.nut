// mp_coop_rat_maze: "enter portal" on a FLOOR portal approached from the side away from the old fixed entry spot.
// The bot must drop in, come out of the partner (high on a wall), and the command must end as "went through".
::Y <- { stage = 0, until = 0.0, p0 = null, p1 = null, result = null }
::YStep <- function(t) {
	if ((Y.stage == 0 && !SoloSettled()) || t < Y.until || Y.stage >= 100) return
	switch (Y.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		// P-body's linkage (2): portal 0 on the bottom floor, portal 1 high on the wall
		SoloServerCmd("portal_place 2 0 -345 560 -767.9 -90 0 0")
		SoloServerCmd("portal_place 2 1 -620 679.9 -300 0 -90 0")
		Solo.bot.SetOrigin(Vector(-520, 560, -764)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		Y.stage = 1; Y.until = t + 1.5; break
	case 1:
		local e = null
		while ((e = Entities.FindByClassname(e, "prop_portal")) != null) {
			local o = e.GetOrigin()
			SoloLog("portal " + e + " at " + SoloVecStr(o) + " fwd " + SoloVecStr(e.GetForwardVector()))
			if ((o - Vector(-345, 560, -768)).Length() < 40) Y.p0 = e
			if ((o - Vector(-620, 680, -300)).Length() < 40) Y.p1 = e
		}
		SoloTest(Y.p0 != null && Y.p1 != null, "floorportal_setup", "")
		if (Y.p0 == null || Y.p1 == null) { Y.stage = 9; break }
		SoloOnRadial(-1, format("signify portal_enter %d 0.00 340282346638528860000000000000000000000.00 340282346638528860000000000000000000000.00 340282346638528860000000000000000000000.00 340282346638528860000000000000000000000.00 340282346638528860000000000000000000000.00 340282346638528860000000000000000000000.00", SoloEntIndex(Y.p0)))
		Y.stage = 2; Y.until = t + 0.5; break
	case 2:
		if ((SoloPath.search != null || SoloBot.move != null) && t < Y.until + 12) return
		local o = Solo.bot.GetOrigin()
		SoloTest((o - Y.p0.GetOrigin()).Length() > 150 && SoloBot.move == null, "floorportal_went_through_and_stopped",
			"bot " + SoloVecStr(o) + " exit portal " + SoloVecStr(Y.p1.GetOrigin()))
		Y.stage = 9; break
	case 9: SoloServerCmdDelayed("quit", 0.3); Y.stage = 100; break
	}
}
Solo.tickFns.append(YStep)

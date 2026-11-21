// A cube whose physics angles went bad while the bot carries it (injected NaN, as after "Infinite angles from
// vphysics!") must be repaired: the bot lets go, the angles are sane again, the human can pick it up.
::CR <- { stage = 0, until = 0.0, cube = null, t0 = 0.0 }
::CRW <- function(t, s) { CR.until = t + s; CR.stage++ }
::CRStep <- function(t) {
	if ((CR.stage == 0 && !SoloSettled()) || t < CR.until || CR.stage >= 100) return
	if (Time() > 150) { SoloTest(false, "cube_repair_watchdog", "stage " + CR.stage); SoloServerCmd("quit"); CR.stage = 100; return }
	switch (CR.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		local e = null, best = null
		while ((e = Entities.FindByClassname(e, "prop_weighted_cube")) != null)
			if (best == null || (e.GetOrigin() - Vector(-864, 544, -621)).Length() < (best.GetOrigin() - Vector(-864, 544, -621)).Length()) best = e
		CR.cube = best
		Solo.bot.SetOrigin(Vector(-820, 544, -636)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		Solo.human.SetOrigin(Vector(-672.7, -10.0, -622)); Solo.human.SetVelocity(Vector(0, 0, 0))
		CRW(t, 2.0); break
	case 1:
		SoloRadialDispatch({ cmd = "box_pickup", ent = CR.cube.entindex(), value = 0.0, pos = CR.cube.GetOrigin(), normal = Vector(0, 0, 0) })
		CR.t0 = t; CRW(t, 1.0); break
	case 2:
		if (SoloUse.held != CR.cube && t < CR.t0 + 10) return
		SoloTest(SoloUse.held == CR.cube, "cube_repair_bot_holds", "held " + SoloUse.held)
		local nan = sqrt(-1.0)
		CR.cube.SetAngles(nan, nan, 0)
		SoloLog("CR injected angles " + SoloVecStr(CR.cube.GetAngles()) + " bad " + SoloBadVec(CR.cube.GetAngles()))
		CRW(t, 2.0); break
	case 3:
		SoloTest(!SoloBadVec(CR.cube.GetAngles()), "cube_repair_angles_sane", "ang " + SoloVecStr(CR.cube.GetAngles()))
		SoloTest(SoloUse.held == null, "cube_repair_bot_let_go", "held " + SoloUse.held)
		local spot = SoloSpotNear(CR.cube.GetOrigin(), [56.0, 72.0, 88.0])
		SoloLog("CR cube at " + SoloVecStr(CR.cube.GetOrigin()) + " spot " + (spot == null ? "none" : SoloVecStr(spot)))
		if (spot == null) spot = Solo.bot.GetOrigin() + Vector(0, 48, 0)
		Solo.human.SetOrigin(spot); Solo.human.SetVelocity(Vector(0, 0, 0))
		CRW(t, 0.5); break
	case 4:
		local a = SoloVecAng(CR.cube.GetCenter() - Solo.human.EyePosition())
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		CRW(t, 0.4); break
	case 5:
		SoloServerCmd("cmd1 +use"); SoloServerCmdDelayed("cmd1 -use", 0.1)
		CRW(t, 1.5); break
	case 6:
		local hErr = SoloHoldErrorOf(Solo.human, CR.cube)
		SoloTest(hErr < 44, "cube_repair_human_picks_up", "human hold err " + hErr)
		SoloServerCmdDelayed("quit", 0.3); CR.stage = 100; break
	}
}
Solo.tickFns.append(CRStep)

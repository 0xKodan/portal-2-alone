// mp_coop_rat_maze, replay of a real session (2026-11-20): the bot carries the cube and walks into its own floor
// portal (exit on a wall). The console filled with "Infinite angles from vphysics! (prop_weighted_cube)" from there.
// Then the human takes the cube out of the bot's hands (+use while looking at it).
::CP <- { stage = 0, until = 0.0, cube = null, t0 = 0.0, nan = 0 }
::CPW <- function(t, s) { CP.until = t + s; CP.stage++ }
::CPSig <- function(cmd, ent, pos, n) { SoloRadialDispatch({ cmd = cmd, ent = ent, value = 0.0, pos = pos, normal = n }) }
::CPBad <- function(v) { return v.x != v.x || v.y != v.y || v.z != v.z || fabs(v.x) > 1000000.0 || fabs(v.y) > 1000000.0 || fabs(v.z) > 1000000.0 }
::CPStep <- function(t) {
	if (CP.cube != null && CP.cube.IsValid() && CPBad(CP.cube.GetAngles())) CP.nan++
	if ((CP.stage == 0 && !SoloSettled()) || t < CP.until || CP.stage >= 100) return
	if (Time() > 200) { SoloTest(false, "cube_portal_watchdog", "stage " + CP.stage); SoloServerCmd("quit"); CP.stage = 100; return }
	switch (CP.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		Solo.human.SetOrigin(Vector(-672.7, -10.0, -622)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Solo.bot.SetOrigin(Vector(-593, 550.8, -380)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		CPW(t, 6.0); break
	case 1:   // test start: the guns may not be upgraded to dual yet ("Weapon_portalgun has no owner when trying to upgrade")
		foreach (pl in [Solo.human, Solo.bot]) { local g = SoloGunOf(pl); if (g != null) { g.__KeyValueFromString("CanFirePortal1", "1"); g.__KeyValueFromString("CanFirePortal2", "1") } }
		CPW(t, 0.1); break
	case 2:
		local e = null, best = null
		while ((e = Entities.FindByClassname(e, "prop_weighted_cube")) != null)
			if (best == null || (e.GetOrigin() - Vector(-864, 544, -621)).Length() < (best.GetOrigin() - Vector(-864, 544, -621)).Length()) best = e
		CP.cube = best
		SoloLog("CP cube " + best + " at " + SoloVecStr(best.GetOrigin()) + " wall portal open: " + SoloPortal.info.len())
		Solo.bot.SetOrigin(Vector(-820, 544, -636)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		CPSig("box_pickup", best.entindex(), best.GetOrigin(), Vector(0, 0, 0))
		CP.t0 = t; CPW(t, 1.0); break
	case 3:
		if (SoloUse.held != CP.cube && t < CP.t0 + 25) return
		SoloTest(SoloUse.held == CP.cube, "cube_portal_bot_holds", "held " + SoloUse.held)
		Solo.bot.SetOrigin(Vector(-609.2, 541.39, -764)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		CP.t0 = t; CPW(t, 1.5); break
	case 4:   // the real session's portals (portal_place, no aiming): the bot's floor entry and its exit high on the far
		// wall, the human's pair
		SoloTestPortal(Solo.bot, 0, Vector(-345.6, 570.8, -768.0), Vector(0, 0, 1))
		SoloTestPortal(Solo.bot, 1, Vector(-32.03, 544.56, -310.01), Vector(-1, 0, 0))
		SoloTestPortal(Solo.human, 0, Vector(32.0, -227.3, -584.0), Vector(-1, 0, 0))
		SoloTestPortal(Solo.human, 1, Vector(-868.6, 539.4, -256.0), Vector(0, 0, -1))
		CP.stage = 50; CP.until = t + 1.0; break
	case 50:
		local p = null
		p = SoloPortalOf(Solo.bot, 0)
		SoloLog("CP floor portal " + p + " nan so far " + CP.nan)
		CP.nan = 0
		CPSig("portal_exit", p == null ? -1 : p.entindex(), Vector(0, 0, 0), Vector(0, 0, 0))
		CP.t0 = t; CP.stage = 6; CP.until = t + 1.0; break
	case 6:
		if (Solo.bot.GetOrigin().z < -500 && t < CP.t0 + 15) return
		CPW(t, 2.0); break
	case 7:
		SoloTest(Solo.bot.GetOrigin().z > -700, "cube_portal_bot_through", "bot " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloTest(CP.nan == 0, "cube_portal_no_bad_angles", "ticks with bad cube angles " + CP.nan + " held " + SoloUse.held)
		// the human steps next to the bot, looks at the cube and presses use
		local b = Solo.bot.GetOrigin(), f = SoloEyeDir("bot")
		local spot = SoloSpotNear(b, [48.0, 64.0, 80.0])
		Solo.human.SetOrigin(spot == null ? b + Vector(0, 40, 0) : spot); Solo.human.SetVelocity(Vector(0, 0, 0))
		CPW(t, 0.6); break
	case 8:
		local a = SoloVecAng(CP.cube.GetCenter() - Solo.human.EyePosition())
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		CPW(t, 0.4); break
	case 9:
		SoloServerCmd("cmd1 +use"); SoloServerCmdDelayed("cmd1 -use", 0.1)
		CPW(t, 1.5); break
	case 10:
		local hErr = SoloHoldErrorOf(Solo.human, CP.cube)
		SoloTest(hErr < 44, "cube_portal_human_takes", "human hold err " + hErr + " bot held " + SoloUse.held)
		SoloServerCmdDelayed("quit", 0.3); CP.stage = 100; break
	}
}
Solo.tickFns.append(CPStep)

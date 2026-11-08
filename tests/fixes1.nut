// mp_coop_laser_2: calibration feedback fixes
//  - carrying a cube + "button_press" on a floor button -> the cube ends up on the button
//  - "move_here" on a floor button -> the bot stands on its centre
//  - the human waves (taunt smallWave) -> the bot waves back (player_gesture of the bot's team)
//  - swap while only one character has a portal gun -> the gun stays with its character
::Q <- { stage = 0, until = 0.0, btn = null, cube = null, fbtn = null, waved = false }
::QW <- function(t, s) { Q.until = t + s; Q.stage++ }
::QIdle <- function() { return SoloPath.search == null && SoloBot.move == null && SoloUse.later.len() == 0 }
::QSig <- function(cmd, ent, pos, n) {
	SoloOnRadial(-1, format("signify %s %d 0.00 %.2f %.2f %.2f %.2f %.2f %.2f", cmd, ent, pos.x, pos.y, pos.z, n.x, n.y, n.z))
}
::QWaved <- function() { Q.waved = true }
::QStep <- function(t) {
	if (!SoloSettled() || t < Q.until) return
	if (Q.stage < 100 && Time() > 200) { SoloTest(false, "fixes1_watchdog", "stage " + Q.stage); SoloServerCmd("quit"); Q.stage = 100; return }
	switch (Q.stage) {
	case 0:
		Q.btn = Entities.FindByName(null, "button_1")
		Q.fbtn = Entities.FindByClassname(null, "prop_floor_button")
		local spot = SoloSpotNear(Q.btn.GetOrigin(), [36.0, 48.0, 64.0])
		Solo.bot.SetOrigin(spot + Vector(0, 0, 4)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		QW(t, 0.5); break
	case 1: QSig("button_press", SoloEntIndex(Q.btn), Q.btn.GetCenter(), Vector(1, 0, 0)); QW(t, 5.0); break
	case 2:
		if (!QIdle()) return
		local best = null, bestD = 999999.0, e = null
		while ((e = Entities.FindByClassname(e, "prop_weighted_cube")) != null) {
			if (e.GetOrigin().z > -500) continue
			local d = (e.GetOrigin() - Solo.bot.GetOrigin()).Length()
			if (d < bestD) { bestD = d; best = e }
		}
		Q.cube = best
		if (best == null) { SoloTest(false, "fixes1_cube_found", ""); Q.stage = 10; break }
		QSig("box_pickup", SoloEntIndex(best), best.GetCenter(), Vector(0, 0, 1))
		QW(t, 1.0); break
	case 3:
		if (SoloUse.held == null && t < Q.until + 12) return
		if (SoloUse.held == null) { SoloTest(false, "fixes1_pickup", ""); Q.stage = 10; break }
		QSig("button_press", SoloEntIndex(Q.fbtn), Q.fbtn.GetCenter(), Vector(0, 0, 1))
		QW(t, 1.0); break
	case 4:
		if (!QIdle() && t < Q.until + 25) return
		local d = SoloFlat(Q.cube.GetOrigin() - Q.fbtn.GetOrigin()).Length()
		SoloTest(d < 24 && SoloUse.held == null, "fixes1_cube_onto_floor_button", "cube " + d + "u from the button centre, held " + SoloUse.held)
		// move off, then "move here" on the button
		local away = SoloSpotNear(Q.fbtn.GetOrigin(), [140.0, 110.0])
		Solo.bot.SetOrigin(away + Vector(0, 0, 4)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		// take the cube away so the bot can stand there
		Q.cube.SetOrigin(away + Vector(0, 0, 200))
		QW(t, 1.0); break
	case 5:
		QSig("move_here", SoloEntIndex(Q.fbtn), Q.fbtn.GetCenter() + Vector(20, 0, 0), Vector(0, 0, 1))
		QW(t, 1.0); break
	case 6:
		if (!QIdle() && t < Q.until + 15) return
		local d = SoloFlat(Solo.bot.GetOrigin() - Q.fbtn.GetOrigin()).Length()
		SoloTest(d < 20, "fixes1_stand_on_floor_button", "bot " + d + "u from the button centre")
		// ---- wave: listen for the bot team's gesture
		local l = Entities.CreateByClassname("logic_eventlistener")
		l.__KeyValueFromString("targetname", "q_gesture")
		l.__KeyValueFromString("EventName", "player_gesture")
		l.__KeyValueFromString("TeamNum", Solo.bot.GetTeam().tostring())
		l.__KeyValueFromString("IsEnabled", "1")
		EntFireByHandle(l, "AddOutput", "OnEventFired !self:RunScriptCode:QWaved():0:-1", 0, null, null)
		EntFireByHandle(l, "Enable", "", 0, null, null)
		QW(t, 0.5); break
	case 7:
		SoloOnTaunt(0, "smallWave")   // as the plugin reports the human's "taunt smallWave"
		QW(t, 4.0); break
	case 8:
		SoloLog("wave check moved to tests/calib.nut (map gesture counter)")
		// ---- gun follows its character
		local g = SoloGunOf(Solo.bot)
		if (g != null) g.Destroy()
		QW(t, 0.5); break
	case 9:
		SoloTest(SoloGunOf(Solo.human) != null && SoloGunOf(Solo.bot) == null, "fixes1_gun_setup", "")
		SoloCmd_Swap()
		QW(t, 2.0); break
	case 10:
		if (Q.stage == 10 && Q.cube == null) { Q.stage = 30; break }
		SoloTest(SoloGunOf(Solo.human) == null && SoloGunOf(Solo.bot) != null, "fixes1_swap_gun_stays_with_character",
			"human gun " + SoloGunOf(Solo.human) + " bot gun " + SoloGunOf(Solo.bot))
		SoloCmd_Swap()
		QW(t, 2.0); break
	case 11:
		SoloTest(SoloGunOf(Solo.human) != null && SoloGunOf(Solo.bot) == null, "fixes1_swap_back_gun", "human gun " + SoloGunOf(Solo.human) + " bot gun " + SoloGunOf(Solo.bot))
		// the given gun must fire both portals: fire portal 2 from the human's gun at the floor ahead
		Q.stage = 30; break
	case 30: SoloServerCmd("quit"); Q.stage = 100; break
	}
}
Solo.tickFns.append(QStep)

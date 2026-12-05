// mp_coop_paint_redirect: the double bounce descent with the wall portal 41u off the usual spot (a player dump:
// the funnel came out at x 1207 and the native bot found no way down).
::DoubleBounceOffTest <- {
	stage = 0, until = 0.0, goal = Vector(1315.0, 266.8, 0), bounces = 0, boarded = false,
	landedOnDeck = false, walkedStairs = false
}

::DoubleBounceOffTestTick <- function(t) {
	local s = DoubleBounceOffTest
	if (s.stage == 100) return
	if (t > 85) {
		SoloTest(false, "paint_double_bounce_offset_watchdog", "stage " + s.stage)
		s.stage = 100
		SoloServerCmd("quit")
		return
	}
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		SoloServerCmd("stopvideos")
		Solo.human.SetOrigin(Vector(1380, 558, 4))
		Solo.bot.SetOrigin(Vector(-80.6, 483.3, 144))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		SoloServerCmd("portal_place 1 0 -352 0 192 0 90 0")
		SoloServerCmd("portal_place 1 1 1207.2 764 -63 0 270 0")
		s.sprayer <- Entities.FindByName(null, "paint_sprayer")
		s.sprayer.SetOrigin(Vector(244, 396, -280))
		EntFireByHandle(s.sprayer, "Start", "", 0, null, null)
		s.stage = 1; s.until = t + 2.5; break
	case 1:
		s.sprayer.SetOrigin(Vector(796, 396, -474))
		EntFireByHandle(s.sprayer, "Stop", "", 2.0, null, null)
		s.stage = 2; s.until = t + 3.0; break
	case 2:
		local longBeam = false
		foreach (sg in SoloFunnelSegs()) if (fabs(sg.s.x - 1207.2) < 8 && sg.len > 2000) longBeam = true
		SoloTest(longBeam, "paint_double_bounce_offset_beam_passes_catwalk", "extended trigger " + longBeam)
		SoloBotCommandGoTo(s.goal)
		s.stage = 3; break
	case 3:
		local m = SoloBot.move
		if (m != null) {
			local o = Solo.bot.GetOrigin()
			if ("descentMove" in m && m.descentMove.leg > s.bounces) s.bounces = m.descentMove.leg
			if ("fpW" in m && "descent" in m.fpW && m.fp == "ride") s.boarded = true
			if ("fp" in m && m.fp == "deckwalk" && o.y < -304 && fabs(o.z + 132) < 8) s.landedOnDeck = true
			if (s.landedOnDeck && o.y >= -90 && o.y <= 90 && o.x > 1314 && o.x < 1374 && o.z < -16)
				s.walkedStairs = true
			return
		}
		if (SoloPath.search != null || SoloBot.pending != null) return
		local o = Solo.bot.GetOrigin()
		SoloTest(s.bounces == 2 && s.boarded && s.landedOnDeck && s.walkedStairs && (o - s.goal).Length() < 36,
			"paint_double_bounce_offset_exit", "bounces " + s.bounces + " boarded " + s.boarded +
			" deck " + s.landedOnDeck + " stairs " + s.walkedStairs + " bot " + SoloVecStr(o))
		s.stage = 100
		SoloServerCmd("quit")
		break
	}
}
Solo.tickFns.append(DoubleBounceOffTestTick)

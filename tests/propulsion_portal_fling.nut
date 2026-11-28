// Run on mp_coop_paint_red_racer. The play-session case: the bot stands on the propulsion strip by the red wall portal,
// the human's portals are on the slanted panel across the pit (#0) and high on the wall (#1). "Fly into" #0 must run
// the strip with the native forward input, launch off the ramp and go through the portal.
::PPF <- { stage = 0, until = 0.0, from = Vector(885.3, 802.0, 0.0), sweepX = 1010.0, t0 = 0.0, best = 99999.0,
	nextLog = 0.0, sprayer = null }

// the slanted panel portal (up-facing) or the wall one, whichever index the game gave them
::PPFPortal <- function(floor) {
	foreach (i in [0, 1]) {
		local p = SoloPortalOfGroup(1, i)
		if (p != null && (p.GetForwardVector().z > 0.5) == floor) return p
	}
	return null
}

::PPFTick <- function(t) {
	local s = PPF
	if (s.stage == 100) return
	if (t > 150) { SoloTest(false, "propulsion_portal_fling_watchdog", "stage " + s.stage); SoloServerCmd("quit"); s.stage = 100; return }
	if (s.stage >= 5 && s.stage < 7) {
		local p1 = PPFPortal(false)
		if (p1 != null) {
			local d = (Solo.bot.GetOrigin() + Vector(0, 0, 36) - p1.GetOrigin()).Length()
			if (d < s.best) s.best = d
		}
		if (t >= s.nextLog) {
			s.nextLog = t + 0.1
			local v = Solo.bot.GetVelocity()
			SoloLog(format("PPF t+%.2f org %s vel (%.0f %.0f %.0f) ground %d", t - s.t0, SoloVecStr(Solo.bot.GetOrigin()), v.x, v.y, v.z, SoloOnGround(Solo.bot) ? 1 : 0))
		}
	}
	if (s.stage == 0 && !SoloSettled()) return
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		Solo.human.SetOrigin(Vector(1000, 730, 4)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Solo.bot.SetOrigin(s.from + Vector(0, 0, 4)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		SoloTestPortal(Solo.human, 0, Vector(-1684.2, 768.0, -144.2), Vector(0.707, 0, 0.707))
		SoloTestPortal(Solo.human, 1, Vector(-1207.3, -130.8, 572.4), Vector(0, 0.98, 0.2))
		s.sprayer = Entities.FindByClassname(null, "info_paint_sprayer")
		s.stage = 1; s.until = t + 1.0; break
	case 1:
		// paint the strip: the map's sprayer swept along it, pointing down
		if (s.sprayer == null) { SoloTest(false, "propulsion_portal_fling", "no paint sprayer"); s.stage = 7; break }
		s.sprayer.SetAngles(90, 0, 0)
		s.sprayer.SetOrigin(Vector(s.sweepX, 768, 150))
		EntFireByHandle(s.sprayer, "Start", "", 0, null, null)
		s.stage = 2; break
	case 2:
		s.sweepX -= 6.0
		s.sprayer.SetOrigin(Vector(s.sweepX, 768, 150 + (s.sweepX < 0 ? -s.sweepX * 0.375 : 0)))
		if (s.sweepX > -250) return
		EntFireByHandle(s.sprayer, "Stop", "", 0, null, null)
		s.stage = 3; s.until = t + 2.5; break
	case 3:
		Solo.bot.SetOrigin(s.from + Vector(0, 0, 4)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		s.stage = 4; s.until = t + 1.0; break
	case 4:
		local p0 = PPFPortal(true)
		if (p0 == null) { SoloTest(false, "propulsion_portal_fling", "human portal #0 missing"); s.stage = 7; break }
		s.t0 = t
		SoloBotFlyIntoPortal(p0)
		s.stage = 5; s.until = t + 0.5; break
	case 5:
		if (SoloFling.s != null && t - s.t0 < 15) return
		s.stage = 6; s.until = t + 1.5; break
	case 6:
		SoloTest(s.best < 140, "propulsion_portal_fling", format("closest to exit portal %.0f, bot %s", s.best, SoloVecStr(Solo.bot.GetOrigin())))
		s.stage = 7; s.until = t + 0.5; break
	case 7:
		SoloServerCmd("quit"); s.stage = 100; break
	}
}
Solo.tickFns.append(PPFTick)

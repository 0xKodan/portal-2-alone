// Raised wall portal: the bot must jump into a portal whose bottom edge is well above its feet.
// mp_coop_laser_crusher: soup lift 1 plate (up at spawn, top z 0, x 2880..3008 y -1044..-916) next to the white
// portalable wall x=3040. Both portals go on that wall above the plate, ~40u up; the bot must jump into portal 0 and
// come out of portal 1 (detected by the teleport log). The soup itself kills - nobody stands in it.
::E <- { stage = 0, until = 0.0, p0 = null, p1 = null, tries = 0, tp = 0 }
::EW <- function(t, s) { E.until = t + s; E.stage++ }
::EZ <- [94, 84, 74]
::SoloLogOrig <- SoloLog
::SoloLog <- function(s) { if (s.find("bot teleported") != null) E.tp++; SoloLogOrig(s) }
::EStep <- function(t) {
	if (!SoloSettled() || t < E.until) return
	if (E.stage < 100 && Time() > 120) { SoloTest(false, "pjump_watchdog", "stage " + E.stage); SoloServerCmd("quit"); E.stage = 100; return }
	switch (E.stage) {
	case 0:
		Solo.assist = true
		Solo.human.SetOrigin(Vector(2910, -980, 0)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Solo.bot.SetOrigin(Vector(2900, -940, 0)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		EW(t, 0.6); break
	case 1: SoloBotFire(0, { pos = Vector(3040, -935, EZ[E.tries]), normal = Vector(-1, 0, 0) }); EW(t, 1.0); break
	case 2: SoloBotFire(1, { pos = Vector(3040, -1030, EZ[E.tries]), normal = Vector(-1, 0, 0) }); EW(t, 1.0); break
	case 3:
		E.p0 = SoloPortalOf(Solo.bot, 0); E.p1 = SoloPortalOf(Solo.bot, 1)
		local ok = SoloPortalOpen(E.p0) && SoloPortalOpen(E.p1)
		local h = (E.p0 != null) ? E.p0.GetOrigin().z - 54 : -1
		SoloLog(format("pjump: portal0 %s / portal1 %s, bottom edge %.0f above the plate", E.p0 ? SoloVecStr(E.p0.GetOrigin()) : "none", E.p1 ? SoloVecStr(E.p1.GetOrigin()) : "none", h))
		if ((!ok || h < 20) && E.tries < EZ.len() - 1) { E.tries++; E.stage = 1; E.until = t + 0.3; break }
		SoloTest(ok && h >= 20, "pjump_setup_raised", "edge " + h)
		if (!ok) { E.stage = 30; break }
		Solo.assist = false
		Solo.bot.SetOrigin(Vector(2900, -940, 0)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		EW(t, 0.6); break
	case 4:
		E.tp = 0
		SoloOnRadial(-1, format("signify portal_enter %d 0.00 0.00 0.00 0.00 1.00 0.00 0.00", SoloEntIndex(E.p0)))
		EW(t, 0.5); break
	case 5:
		if ((SoloPath.search != null || SoloBot.move != null) && t < E.until + 10) return
		local o = Solo.bot.GetOrigin()
		SoloTest(E.tp > 0, "pjump_went_through", "bot " + SoloVecStr(o) + " teleports " + E.tp)
		E.stage = 30; break
	case 30: SoloServerCmd("quit"); E.stage = 100; break
	}
}
Solo.tickFns.append(EStep)

// mp_coop_paint_redirect: the lower floor and 128u shelf next to the dump position.
::PaintBounceTest <- { stage = 0, until = 0.0, from = Vector(36, -137, 0), target = Vector(-60, -137, 128) }

::PaintBounceTestTick <- function(t) {
	local s = PaintBounceTest
	if (s.stage == 100) return
	if (t > 150) {
		SoloTest(false, "paint_bounce_watchdog", "stage " + s.stage)
		SoloServerCmd("quit"); s.stage = 100; return
	}
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		Solo.human.SetOrigin(Vector(200, -250, 4))
		Solo.bot.SetOrigin(s.from + Vector(0, 0, 4))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		s.stage = 1; s.until = t + 0.75; break
	case 1:
		s.stage = 2
		SoloPathStart(s.from, s.target, function(path, partial) : (s) {
			SoloTest(path == null, "paint_bounce_dry_shelf", "ordinary path " + (path != null))
			s.stage = 3
		}, null)
		break
	case 3:
		local sprayer = Entities.FindByName(null, "paint_sprayer")
		sprayer.SetOrigin(s.from + Vector(0, 0, 92))
		EntFireByHandle(sprayer, "Start", "", 0.0, null, null)
		EntFireByHandle(sprayer, "Stop", "", 1.0, null, null)
		s.stage = 4; s.until = t + 2.5; break
	case 4:
		SoloBotGoTo(s.target)
		s.stage = 5; s.until = t + 0.5; break
	case 5:
		if (SoloPath.search != null || SoloBot.move != null) return
		local o = Solo.bot.GetOrigin()
		SoloTest(fabs(o.z - s.target.z) < 8 && SoloFlat(o - s.target).Length() < 32,
			"paint_bounce_wet_shelf", "bot " + SoloVecStr(o))
		SoloServerCmd("jpeg paint_bounce 85")
		s.stage = 6; s.until = t + 0.75; break
	case 6:
		SoloServerCmd("quit"); s.stage = 100; break
	}
}

Solo.tickFns.append(PaintBounceTestTick)

// Run on mp_coop_paint_speed_fling. Recreate the paint feed shown in the first room.
::PaintPropulsionTest <- { stage = 0, until = 0.0, from = Vector(-832, 160, 896), goal = Vector(117.04, -430.56, 1024) }

::PaintPropulsionTestTick <- function(t) {
	local s = PaintPropulsionTest
	if (s.stage == 100) return
	if (t > 150) {
		SoloTest(false, "paint_propulsion_watchdog", "stage " + s.stage)
		SoloServerCmd("quit"); s.stage = 100; return
	}
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		Solo.human.SetOrigin(Vector(288, 880, 900))
		Solo.bot.SetOrigin(s.from + Vector(0, 0, 4))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		s.stage = 1; s.until = t + 0.75; break
	case 1:
		s.stage = 2
		SoloPathStart(s.from, s.goal, function(path, partial) : (s) {
			local used = false
			foreach (wp in partial) if (wp.type == "propulsion") used = true
			SoloTest(!used, "paint_propulsion_dry_ramp", "propulsion waypoint " + used)
			s.stage = 3
		}, null)
		break
	case 3:
		SoloTestPortal(Solo.human, 0, Vector(326.6, 965.6, 900), Vector(0, 0, 1))
		SoloTestPortal(Solo.human, 1, Vector(110.1, 1152, 952), Vector(0, -1, 0))
		s.stage = 4; s.until = t + 1.0; break
	case 4:
		EntFire("paint_sprayer1", "Start")
		EntFire("paint_sprayer1", "Stop", "", 8.0)
		s.stage = 5; s.until = t + 10.0; break
	case 5:
		Solo.human.SetOrigin(Vector(106.7, -536.5, 1024))
		Solo.human.SetVelocity(Vector(0, 0, 0))
		SoloBotCommandGoTo(s.goal)
		s.searchStart <- t
		s.stage = 6; s.until = t + 0.5; break
	case 6:
		if (SoloPath.search != null) return
		SoloTest(SoloBot.move != null && t - s.searchStart < 10.0,
			"paint_propulsion_plans_from_spawn_promptly", format("%.2fs", t - s.searchStart))
		s.stage = 8
		break
	case 8:
		if (SoloBot.move != null) return
		local o = Solo.bot.GetOrigin()
		SoloTest(fabs(o.z - s.goal.z) < 12 && SoloFlat(o - s.goal).Length() < 32,
			"paint_propulsion_crosses_first_ramp", "bot " + SoloVecStr(o))
		SoloServerCmd("jpeg paint_propulsion 85")
		s.stage = 7; s.until = t + 0.75; break
	case 7:
		SoloServerCmd("quit"); s.stage = 100; break
	}
}

Solo.tickFns.append(PaintPropulsionTestTick)

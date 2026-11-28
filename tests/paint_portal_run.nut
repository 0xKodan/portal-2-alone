// Run on mp_coop_paint_speed_fling. Coat the runway through the map's own paint feed.
::PaintPortalRunTest <- { stage = 0, until = 0.0, deadline = 0.0, run = null, goal = Vector(520, -496.8, -192) }

::PaintPortalRunTestTick <- function(t) {
	local s = PaintPortalRunTest
	if (s.stage == 100) return
	if (t > 55) {
		SoloTest(false, "paint_portal_run_watchdog", "stage " + s.stage + " bot " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmd("quit"); s.stage = 100; return
	}
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		Solo.human.SetOrigin(Vector(-640, -500, -380))
		Solo.bot.SetOrigin(Vector(-992, -72, -254))
		SoloTestPortal(Solo.human, 0, Vector(-992, -72, -36), Vector(0, 0, -1))
		s.stage = -1; s.until = t + 0.25; break
	case -1:
		SoloTestPortal(Solo.human, 1, Vector(-640, 896, -384), Vector(0, 0, 1))
		s.stage = 1; s.until = t + 0.6; break
	case 1:
		EntFire("paint_sprayer2", "Start")
		EntFire("paint_sprayer2", "Stop", "", 3.5)
		s.stage = 2; s.until = t + 4.5; break
	case 2:
		SoloTestPortal(Solo.human, 0, Vector(-992, -188, -200), Vector(0, 1, 0))
		SoloTestPortal(Solo.human, 1, Vector(-992, 60, -200), Vector(0, -1, 0))
		s.stage = 3; s.until = t + 0.5; s.deadline = t + 3.0; break
	case 3:
		if (SoloSpeedFlingHints.shown != "loop" && t < s.deadline) return
		local route = SoloPortalRunRoute(SoloPortalOf(Solo.human, 0), SoloBotFloor())
		SoloTest(SoloSpeedFlingHints.shown == "loop", "paint_portal_loop_hint",
			"hint " + SoloSpeedFlingHints.shown + " route " + (route != null) + " bot " + SoloVecStr(Solo.bot.GetOrigin()) +
			" pending " + (SoloBot.pending != null) + " path " + (SoloPath.search != null) + " settle " + SoloSettled())
		local entry = SoloPortalOf(Solo.human, 0)
		SoloRadialDo({ cmd = "portal_exit", ent = entry.entindex(), pos = entry.GetOrigin(), normal = entry.GetForwardVector() })
		s.stage = 4; s.until = t + 0.5; break
	case 4:
		if (SoloBot.move == null || !("portalRun" in SoloBot.move)) return
		local r = SoloBot.move.portalRun
		if (r.laps < 3) return
		s.run = r
		SoloTest(SoloFlat(Solo.bot.GetVelocity()).Length() > 300 && SoloSpeedFlingHints.shown == "stack",
			"paint_portal_loop_accelerates", "laps " + r.laps + " speed " + SoloFlat(Solo.bot.GetVelocity()).Length())
		SoloCmd_Stack()
		s.stage = 5; s.until = t + 0.25; break
	case 5:
		SoloTest(SoloSpeedFlingHints.shown == "move", "paint_portal_move_hint", SoloSpeedFlingHints.shown)
		SoloStackIntercept({ cmd = "move_here", ent = -1, pos = Vector(576, -496.8, -115.2), normal = Vector(-1, 0, 0) })
		s.stage = 6; s.until = t + 0.25; break
	case 6:
		if (SoloFlat(Solo.bot.GetVelocity()).Length() < 710) return
		SoloTest(SoloSpeedFlingHints.shown == "run", "paint_portal_execute_hint", SoloSpeedFlingHints.shown)
		SoloTestPortal(Solo.human, 1, Vector(-935, -352, -188), Vector(0.866, 0, 0.5))
		s.stage = 7; break
	case 7:
		if (s.run.phase != "flight") {
			if (SoloBot.move != null) return
			SoloTest(false, "paint_portal_loop_launch", "bot " + SoloVecStr(Solo.bot.GetOrigin()))
			SoloServerCmd("quit"); s.stage = 100; return
		}
		SoloCmd_Stack()
		SoloTest(SoloStack.run != null && !SoloStack.run.started, "paint_portal_stack_waits_in_flight", s.run.phase)
		s.stage = 8; break
	case 8:
		if (s.run.phase != "landed") return
		SoloTest(SoloStack.run != null && SoloStack.run.started && SoloFlat(Solo.bot.GetVelocity()).Length() > 250,
			"paint_portal_stack_starts_on_landing", "bot " + SoloVecStr(Solo.bot.GetOrigin()) + " v " + SoloVecStr(Solo.bot.GetVelocity()))
		local move = SoloBot.move
		SoloTest(SoloPath.search == null && move != null && move.path[0].pos.x == 320 && fabs(move.path[0].pos.y + 352) < 4,
			"paint_portal_stack_runs_straight_before_turning", move == null ? "no movement" : SoloVecStr(move.path[0].pos))
		s.stage = 9; s.until = t + 5.0; break
	case 9:
		local arrived = Solo.bot.GetHealth() > 0 && (Solo.bot.GetOrigin() - s.goal).Length() < 24
		SoloTest(arrived, "paint_portal_stack_crosses_crushers", "bot " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloBotStop()
		SoloStackClear("test reset")
		Solo.bot.SetOrigin(Vector(-992, 30, -254))
		s.stage = 10; s.until = t + 0.5; s.deadline = t + 3.0; break
	case 10:
		if (SoloSpeedFlingHints.shown != "fling" && t < s.deadline) return
		SoloTest(SoloSpeedFlingHints.shown == "fling", "paint_portal_one_shot_hint", SoloSpeedFlingHints.shown)
		local entry = SoloPortalOf(Solo.human, 0)
		SoloBotFlyIntoPortal(entry)
		if (SoloBot.move != null && ("portalRun" in SoloBot.move)) s.run = SoloBot.move.portalRun
		s.stage = 11; break
	case 11:
		if (s.run.phase != "flight") return
		local speed = SoloFlat(Solo.bot.GetVelocity()).Length()
		SoloTest(!s.run.loop && s.run.laps == 0 && speed > 250, "paint_portal_one_shot_launch", s.run.phase + " speed " + speed)
		SoloServerCmd("quit"); s.stage = 100; break
	}
}
Solo.tickFns.append(PaintPortalRunTestTick)

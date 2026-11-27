// Run on mp_coop_paint_speed_fling with the first chamber's exit open.
::PaintSpeedStairsTest <- {
	stage = 0, until = 0.0, index = 0, replans = 0,
	starts = [Vector(193.6, -354, 1024), Vector(150.5, -760.6, 1024)],
	goal = Vector(-660.9, -1314.4, 128)
}

::PaintSpeedStairsLog <- SoloLog
::SoloLog <- function(msg) {
	if (msg.find("path search ") == 0) PaintSpeedStairsTest.replans++
	PaintSpeedStairsLog(msg)
}

::PaintSpeedStairsTick <- function(t) {
	local s = PaintSpeedStairsTest
	if (s.stage == 100) return
	if (t > 145) {
		SoloTest(false, "paint_speed_stairs_watchdog", "stage " + s.stage)
		SoloServerCmd("quit"); s.stage = 100; return
	}
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		EntFire("door_first-door_lower", "Open")
		EntFire("door_first-door_upper", "Open")
		Solo.human.SetOrigin(Vector(-623.3, -961, 128))
		s.stage = 1; s.until = t + 2.0; break
	case 1:
		SoloBotStop()
		SoloPath.blocked.clear()
		Solo.bot.SetOrigin(s.starts[s.index])
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		s.stage = 2; s.until = t + 0.5; break
	case 2:
		s.replans = 0
		SoloBotCommandGoTo(s.goal)
		s.deadline <- t + 45
		s.stage = 3; break
	case 3:
		if (t < s.deadline && (SoloPath.search != null || SoloBot.move != null)) return
		local o = Solo.bot.GetOrigin()
		local arrived = fabs(o.z - s.goal.z) < 24 && SoloFlat(o - s.goal).Length() < 32
		SoloTest(arrived && s.replans == 1, "paint_speed_stairs_" + s.index,
			"bot " + SoloVecStr(o) + " searches " + s.replans)
		s.index++
		if (s.index < s.starts.len()) { s.stage = 1; break }
		SoloServerCmd("quit"); s.stage = 100; break
	}
}

Solo.tickFns.append(PaintSpeedStairsTick)

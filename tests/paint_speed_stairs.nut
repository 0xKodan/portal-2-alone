// Run on mp_coop_paint_speed_fling with the first chamber's exit open.
::PaintSpeedStairsTest <- {
	stage = 0, until = 0.0, index = 0, replans = 0,
	routes = [
		[Vector(193.6, -354, 1024), Vector(-660.9, -1314.4, 128)],
		[Vector(150.5, -760.6, 1024), Vector(-660.9, -1314.4, 128)],
		[Vector(195.3, -356.4, 1024), Vector(-545.9, -1289.9, 128)],
		[Vector(156.2, -690, 1024), Vector(-545.9, -1289.9, 128)]
	]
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
		if (SoloPathMapObstacles == null) {
			SoloTest(false, "paint_speed_stairs_map_fix", "rail obstacle hook did not load")
			SoloServerCmd("quit"); s.stage = 100; break
		}
		EntFire("door_first-door_lower", "Open")
		EntFire("door_first-door_upper", "Open")
		Solo.human.SetOrigin(Vector(-623.3, -961, 128))
		s.stage = 1; s.until = t + 2.0; break
	case 1:
		SoloBotStop()
		SoloPath.blocked.clear()
		Solo.bot.SetOrigin(s.routes[s.index][0])
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		s.stage = 2; s.until = t + 0.5; break
	case 2:
		s.replans = 0
		SoloBotCommandGoTo(s.routes[s.index][1])
		s.deadline <- t + 45
		s.stage = 3; break
	case 3:
		if (t < s.deadline && (SoloPath.search != null || SoloBot.move != null)) return
		local o = Solo.bot.GetOrigin()
		local goal = s.routes[s.index][1]
		local arrived = fabs(o.z - goal.z) < 24 && SoloFlat(o - goal).Length() < 32
		SoloTest(arrived && s.replans == 1, "paint_speed_stairs_" + s.index,
			"bot " + SoloVecStr(o) + " searches " + s.replans)
		s.index++
		if (s.index < s.routes.len()) { s.stage = 1; break }
		SoloServerCmd("quit"); s.stage = 100; break
	}
}

Solo.tickFns.append(PaintSpeedStairsTick)

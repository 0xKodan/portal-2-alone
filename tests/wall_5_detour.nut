// Reproduce the move ping from the initial spawn to the floor beyond the first stairs.
::WallDetour <- { stage = 0, until = 0.0, goal = Vector(-1798.6, -1730.7, -256.0) }
::WallDetourStep <- function(t) {
	if (Time() > 150) { SoloTest(false, "wall_5_detour", "watchdog"); SoloServerCmd("quit"); return }
	if (t < WallDetour.until) return
	if (WallDetour.stage == 0) {
		if (!SoloSettled()) return
		Solo.human.SetOrigin(Vector(-942.3, -1323.6, -124.0))
		Solo.bot.SetOrigin(Vector(-3648, -1224, -380))
		EntFire("camera_door_7-security_3_door_left", "Open")
		EntFire("camera_door_7-security_3_door_right", "Open")
		WallDetour.stage = 1; WallDetour.until = t + 1.0
	} else if (WallDetour.stage == 1) {
		SoloPath.maxNodes = 12000
		SoloBotCommandGoTo(WallDetour.goal)
		WallDetour.stage = 2
	} else if (WallDetour.stage == 2) {
		if (SoloPath.search != null || SoloBot.move != null || SoloBot.pending != null || SoloBot.doorWait != null) return
		local pos = Solo.bot.GetOrigin(), delta = pos - WallDetour.goal
		local ok = SoloFlat(delta).Length() < 32 && fabs(delta.z) < 24
		SoloTest(ok, "wall_5_detour", "bot at " + SoloVecStr(pos))
		if (!ok) { SoloPeek(true); SoloServerCmd("jpeg wall_5_detour 85") }
		WallDetour.stage = 3; WallDetour.until = t + 1.0
	} else SoloServerCmd("quit")
}
Solo.tickFns.append(WallDetourStep)

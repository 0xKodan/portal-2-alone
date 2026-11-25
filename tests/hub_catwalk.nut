// The course 5 catwalk is below the security door's proximity radius.
::HC <- { stage = 0, until = 0.0 }
::HCStep <- function(t) {
	if (HC.stage == 100) return
	if (t > 120) {
		SoloTest(false, "hub_catwalk_watchdog", "stage " + HC.stage)
		HC.stage = 100
		SoloServerCmd("quit")
		return
	}
	if (!Solo.ready || t < HC.until) return
	switch (HC.stage) {
	case 0:
		if (!SoloSettled()) return
		EntFire("move_paint_track entrance", "SetSpeed", "2000")
		EntFire("move_paint_track entrance", "Open")
		EntFire("AutoInstance1-security_3_door_left", "Open")
		EntFire("AutoInstance1-security_3_door_right", "Open")
		HC.stage = 1
		break
	case 1:
		if (!SoloPaintHall.active) return
		Solo.human.SetOrigin(Vector(3519.9, 4027.4, -66))
		Solo.bot.SetOrigin(Vector(4147.6, 4008.0, -70))
		foreach (p in [Solo.human, Solo.bot]) p.SetVelocity(Vector(0, 0, 0))
		HC.until = t + 0.4
		HC.stage = 2
		break
	case 2:
		if (!SoloSettled()) return
		local raw = Vector(4029.21, 4010.41, -127.99)
		SoloBotCommandMovePing({ pos = raw, isFloor = true }, raw)
		local goal = SoloPath.search != null ? SoloPath.search.goal : (SoloBot.move != null ? SoloBot.move.goal : null)
		HC.goal <- Vector(4029.21, 4016.0, -68.0)
		local ok = goal != null && (goal - HC.goal).Length() < 2 && SoloUse.wait == null
		SoloTest(ok, "hub_catwalk_floor_ping", goal != null ? SoloVecStr(goal) : "no movement goal")
		HC.until = t + 12.0
		HC.stage = 3
		break
	case 3:
		local pos = Solo.bot.GetOrigin()
		local ok = (pos - HC.goal).Length() < 30.0 && fabs(pos.z - HC.goal.z) < 12.0
		SoloTest(ok, "hub_catwalk_walk", SoloVecStr(pos))
		if (!ok) SoloServerCmd("jpeg hub_catwalk 85")
		EntFire("track5-door_paint-relay_dooropen", "Trigger")
		Solo.human.SetOrigin(Vector(3376.2, 3777.7, -62))
		Solo.bot.SetOrigin(Vector(3409.8, 4056.0, -66))
		foreach (p in [Solo.human, Solo.bot]) p.SetVelocity(Vector(0, 0, 0))
		HC.until = t + 1.0
		HC.stage = 4
		break
	case 4:
		if (!SoloSettled()) return
		local raw = Vector(3356.4, 4044.0, -128.0)
		SoloBotCommandMovePing({ pos = raw, isFloor = true }, raw)
		local goal = SoloPath.search != null ? SoloPath.search.goal : (SoloBot.move != null ? SoloBot.move.goal : null)
		SoloTest(goal != null && fabs(goal.z + 68.0) < 2.0, "hub_catwalk_ping_from_entrance", goal != null ? SoloVecStr(goal) : "no movement goal")
		HC.goal = Vector(3388.4, 3575.4, -64.0)
		SoloBotCommandMovePing({ pos = HC.goal, isFloor = true }, HC.goal)
		// Keep the reported ping origin, then let the bot past the human at the inner doorway.
		Solo.human.SetOrigin(Vector(3442.0, 3777.7, -62))
		Solo.human.SetVelocity(Vector(0, 0, 0))
		HC.until = t + 15.0
		HC.stage = 5
		break
	case 5:
		local pos = Solo.bot.GetOrigin()
		local ok = (pos - HC.goal).Length() < 30.0 && fabs(pos.z - HC.goal.z) < 12.0
		SoloTest(ok, "hub_catwalk_enter_course_5", SoloVecStr(pos))
		if (!ok) SoloServerCmd("jpeg hub_catwalk_entrance 85")
		HC.stage = 100
		SoloServerCmdDelayed("quit", 0.6)
		break
	}
}
Solo.tickFns.append(HCStep)

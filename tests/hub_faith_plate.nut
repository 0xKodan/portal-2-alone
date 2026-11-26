// Replay the course 5 approach from the lobby report.
::HFP <- { stage = 0, until = 0.0 }
::HFPStep <- function(t) {
	if (HFP.stage == 100) return
	if (t > 100) {
		SoloTest(false, "hub_faith_plate_watchdog", "stage " + HFP.stage)
		HFP.stage = 100
		SoloServerCmdDelayed("quit", 0.5)
		return
	}
	if (t < HFP.until) return
	switch (HFP.stage) {
	case 0:
		if (!SoloSettled()) return
		EntFire("move_paint_track entrance", "SetSpeed", "2000")
		EntFire("move_paint_track entrance", "Open")
		EntFire("relay_paint_move_quick", "Trigger")
		HFP.until = t + 5.0
		HFP.stage = 1
		break
	case 1:
		// Use the real gun so the engine attaches both apertures to their surfaces.
		SoloServerCmd("cmd1 setang 306.87 0 0")
		HFP.until = t + 0.2
		HFP.stage = 2
		break
	case 2:
		local eyeOffset = Solo.human.EyePosition() - Solo.human.GetOrigin()
		local surface = Vector(6079.4, 4062.5, 667.7), normal = Vector(-0.6, 0, -0.8)
		Solo.human.SetOrigin(surface + normal * 100 - eyeOffset)
		Solo.human.SetVelocity(Vector(0, 0, 0))
		SoloPortalExpect(Solo.human, 0)
		EntFireByHandle(SoloGunOf(Solo.human), "FirePortal1", "", 0, null, null)
		HFP.until = t + 0.6
		HFP.stage = 3
		break
	case 3:
		SoloServerCmd("cmd1 setang 89 0 0")
		HFP.until = t + 0.2
		HFP.stage = 4
		break
	case 4:
		local eyeOffset = Solo.human.EyePosition() - Solo.human.GetOrigin()
		Solo.human.SetOrigin(Vector(5114.9, 3580.6, -400) - eyeOffset)
		Solo.human.SetVelocity(Vector(0, 0, 0))
		SoloPortalExpect(Solo.human, 1)
		EntFireByHandle(SoloGunOf(Solo.human), "FirePortal2", "", 0, null, null)
		HFP.until = t + 0.6
		HFP.stage = 5
		break
	case 5:
		Solo.human.SetOrigin(Vector(3566.7, 3118.9, -67.0))
		Solo.bot.SetOrigin(Vector(3928.0, 3496.0, -512.0))
		foreach (p in [Solo.human, Solo.bot]) p.SetVelocity(Vector(0, 0, 0))
		EntFire("track5-door_paint-relay_doorclose", "Trigger")
		HFP.until = t + 1.5
		HFP.stage = 6
		break
	case 6:
		local door = Entities.FindByName(null, "track5-door_paint-security_3_door_left")
		local closed = door != null && door in SoloDoors && !SoloDoors[door]
		SoloTest(closed, "hub_faith_plate_door_starts_closed", "course 5 door before sending the bot")
		SoloCmd_Report()
		local raw = Vector(3234.1, 3064.0, -68.0)
		SoloBotCommandMovePing({ pos = raw, isFloor = true }, raw)
		HFP.lift <- SoloExitLift.target
		HFP.deadline <- t + 35.0
		HFP.stage = 7
		break
	case 7:
		local o = Solo.bot.GetOrigin()
		local ok = SoloBotThrowT > 0 && HFP.lift != null && HFP.lift.ent.GetName() == "track5-team_fall" && SoloInLift(HFP.lift, Solo.bot)
		if (!ok && t < HFP.deadline) return
		SoloTest(ok, "hub_faith_plate", SoloVecStr(o))
		if (!ok) SoloCmd_Report()
		HFP.stage = 100
		SoloServerCmdDelayed("quit", 0.5)
		break
	}
}
Solo.tickFns.append(HFPStep)

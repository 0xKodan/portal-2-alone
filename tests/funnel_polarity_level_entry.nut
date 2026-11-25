// Replay the low, reversed funnel from the F8 report.
::FPLE <- { stage = 0, until = 0.0 }
::FPLEStep <- function(t) {
	if (FPLE.stage == 100) return
	if (Time() > 95) {
		SoloTest(false, "funnel_polarity_level_watchdog", "stage " + FPLE.stage)
		SoloServerCmd("quit")
		FPLE.stage = 100
		return
	}
	if (t < FPLE.until || (FPLE.stage == 0 && !SoloSettled())) return
	switch (FPLE.stage) {
	case 0:
		SoloServerCmd("stopvideos")
		SoloServerCmd("cmd1 god")
		local group = SoloLinkageOf(Solo.human)
		SoloServerCmd(format("portal_place %d 0 704 -1246 64 0 90 0", group))
		SoloServerCmd(format("portal_place %d 1 -128 -1077.4 186.1 0 0 0", group))
		EntFire("button_1_pressed", "Trigger", "", 0.5)
		Solo.human.SetOrigin(Vector(506.4, -578.1, -241.6))
		Solo.bot.SetOrigin(Vector(1049.9, -627.3, 128))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		FPLE.until = t + 2
		FPLE.stage = 1
		break
	case 1:
		SoloOnRadial(-1, "signify funnel_ride -1 0.00 1057.50 -1057.74 134.78 0.00 0.36 -0.93")
		FPLE.deadline <- t + 18
		FPLE.stage = 2
		break
	case 2:
		local inf = SoloFunnelInside(Solo.bot)
		local entered = inf != null && fabs(inf.seg.s.y + 1077.4) < 8
		if (!entered && t < FPLE.deadline) return
		SoloTest(entered, "funnel_polarity_boards_level_beam", SoloVecStr(Solo.bot.GetOrigin()))
		if (!entered) SoloServerCmd("jpeg funnel_polarity_level_entry 85")
		SoloServerCmdDelayed("quit", 0.6)
		FPLE.stage = 100
		break
	}
}
Solo.tickFns.append(FPLEStep)

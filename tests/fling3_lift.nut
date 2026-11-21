// mp_coop_fling_3: the bot on the high floor button (-128 -128 584), the human in the exit room; send the bot to its
// exit tube (user report: often "can't reach"). Puts the cube on the ball button first (opens the exit doors), logs
// the doors, and tries three times.
::FL <- { stage = 0, until = 0.0, n = 0, ok = 0 }
::FLW <- function(t, s) { FL.until = t + s; FL.stage++ }
::FLStep <- function(t) {
	if (FL.stage < 100 && Time() > 170) { SoloTest(false, "fl_watchdog", "stage " + FL.stage); SoloServerCmd("quit"); FL.stage = 100; return }
	if ((FL.stage == 0 && !SoloSettled()) || t < FL.until || FL.stage >= 100) return
	switch (FL.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("stopvideos")
		SoloDoorsScan()
		// both floor buttons: the human on the low one, the bot on the high one -> the cube drops
		Solo.human.SetOrigin(Vector(416, -736, 270)); Solo.bot.SetOrigin(Vector(-128, -128, 600))
		FLW(t, 4.0); break
	case 1:
		local c = Entities.FindByName(null, "cube_dropper_box")
		SoloLog("FL cube " + c + (c ? " at " + SoloVecStr(c.GetOrigin()) : ""))
		if (c != null) { c.SetOrigin(Vector(256, -736, 150)); c.SetVelocity(Vector(0, 0, 0)) }
		FLW(t, 3.0); break
	case 2:
		foreach (d, o in SoloDoors) if (d.GetName().find("exit") != null) SoloLog("FL door " + d + " open " + o)
		// the human into the exit room
		Solo.human.SetOrigin(Vector(-600, -704, 64))
		Solo.bot.SetOrigin(Vector(-128, -128, 600))
		FLW(t, 3.0); break
	case 3:
		foreach (d, o in SoloDoors) if (d.GetName().find("exit") != null) SoloLog("FL door " + d + " open " + o)
		local lift = null
		foreach (l in SoloExitLifts()) if (l.color == SoloPlayerColor(Solo.bot)) lift = l
		SoloLog("FL try " + (FL.n + 1) + " bot at " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloBotGoToLift(lift)
		FLW(t, 14.0); break
	case 4:
		local lift = null
		foreach (l in SoloExitLifts()) if (l.color == SoloPlayerColor(Solo.bot)) lift = l
		local d = lift == null ? -1 : (Solo.bot.GetOrigin() - lift.floor).Length()
		SoloLog("FL result " + (FL.n + 1) + ": bot " + SoloVecStr(Solo.bot.GetOrigin()) + " dist to tube " + d)
		if (d >= 0 && d < 100) FL.ok++
		FL.n++
		SoloPathCancel(); SoloBot.move = null; SoloExitLift.target = null
		if (FL.n < 3) { Solo.bot.SetOrigin(Vector(-128, -128, 600)); Solo.bot.SetVelocity(Vector(0, 0, 0)); FL.until = t + 3.0; FL.stage = 3; break }
		SoloTest(FL.ok == 3, "fl_reaches_tube", FL.ok + " / 3")
		SoloServerCmd("quit"); FL.stage = 100; break
	}
}
Solo.tickFns.append(FLStep)

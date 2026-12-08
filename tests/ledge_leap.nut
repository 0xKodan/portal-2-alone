// mp_coop_laser_crusher: the user's dump - crusher open, bot at the ledge end under it (2940 -882), lift 1 up. A move
// ping on the plate (2943 -979, 20u gap between the ledge (y -896) and the plate (y -916)) must leap onto the plate.
::LL <- { stage = 0, until = 0.0, t0 = 0.0 }
::LLStep <- function(t) {
	if (LL.stage < 100 && Time() > 120) { SoloTest(false, "ledge_leap_watchdog", "stage " + LL.stage); SoloServerCmd("quit"); LL.stage = 100; return }
	if (!SoloSettled() || t < LL.until) return
	switch (LL.stage) {
	case 0:
		if (!("opened" in LL)) { LL.opened <- true; EntFire("crasher1", "Open"); LL.until = t + 9.0; return }
		Solo.bot.SetOrigin(Vector(2940.1, -881.9, 0)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		LL.stage = 1; LL.until = t + 0.8; break
	case 1:
		LL.t0 = t
		SoloServerCmd("cmd1 solo_path_dbg 2940 -882 30")
		SoloBotCommandMove(Vector(2942.7, -978.9, -2.0), Vector(2942.7, -978.9, -2.0))
		LL.stage = 2; LL.until = t + 0.5; break
	case 2:
		if ((SoloPath.search != null || SoloBot.move != null) && t < LL.t0 + 20) return
		local o = Solo.bot.GetOrigin()
		local on = o.x > 2870 && o.x < 3018 && o.y > -1054 && o.y < -906 && fabs(o.z) < 12
		SoloTest(on, "ledge_leap_on_plate", "bot " + SoloVecStr(o))
		SoloServerCmd("quit"); LL.stage = 100; break
	}
}
Solo.tickFns.append(LLStep)

// mp_coop_laser_crusher soup lift (func_door soup_platform_1_lift, plate func_brush x 2880..3008 y -1044..-916,
// top z 0 when up). The human, standing in the soup below, can't see the plate's top and pings the wall beside it
// (x 3040). The bot (on the ledge at the crusher) must end up standing on the plate.
::E <- { stage = 0, until = 0.0, t0 = 0.0 }
::EW <- function(t, s) { E.until = t + s; E.stage++ }
::EStep <- function(t) {
	if (!SoloSettled() || t < E.until) return
	if (E.stage < 100 && Time() > 120) { SoloTest(false, "lift_watchdog", "stage " + E.stage); SoloServerCmd("quit"); E.stage = 100; return }
	switch (E.stage) {
	case 0:
		if (!("opened" in E)) { E.opened <- true; EntFire("crasher1", "Open"); E.until = t + 9.0; return }
		Solo.bot.SetOrigin(Vector(2919.6, -717.3, 0)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		EW(t, 0.6); break
	case 1:
		local plate = Entities.FindByName(null, "soup_platform_1_brush")
		SoloLog("lift: plate at " + (plate ? SoloVecStr(plate.GetOrigin()) : "none"))
		E.t0 = t
		SoloOnRadial(-1, "signify move_here -1 0.00 3039.97 -937.74 -8.10 -1.00 0.00 0.00")
		EW(t, 0.5); break
	case 2:
		if ((SoloPath.search != null || SoloBot.move != null) && t < E.t0 + 20) return
		local o = Solo.bot.GetOrigin()
		local on = o.x > 2870 && o.x < 3018 && o.y > -1054 && o.y < -906 && fabs(o.z) < 12
		SoloTest(on, "lift_bot_on_plate", "bot " + SoloVecStr(o))
		E.stage = 30; break
	case 30: SoloServerCmd("quit"); E.stage = 100; break
	}
}
Solo.tickFns.append(EStep)

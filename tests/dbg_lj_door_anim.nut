// Measure the chamber_exit_a door (test_chamber_door.mdl) in mp_coop_paint_longjump_intro: bone follower angles while
// closed and over the open animation, and where the bot stops walking at the door while it is closed / opening.
::DA <- { stage = 0, until = 0.0, t0 = 0.0, lastLog = 0.0 }
::DAFollowers <- function() {
	local out = "", e = null
	while ((e = Entities.FindByModel(e, "models/props_underground/test_chamber_door.mdl")) != null) {
		if (e.GetClassname() != "phys_bone_follower") continue
		out += format(" [%d %s a %s]", e.entindex(), SoloVecStr(e.GetOrigin()), SoloVecStr(e.GetAngles()))
	}
	return out
}
::DAStep <- function(t) {
	if (DA.stage < 100 && Time() > 120) { SoloTest(false, "da_watchdog", "stage " + DA.stage); SoloServerCmd("quit"); DA.stage = 100; return }
	if (!SoloSettled() || t < DA.until) return
	switch (DA.stage) {
	case 0:
		SoloLog("closed:" + DAFollowers())
		Solo.bot.SetOrigin(Vector(-930, -1508, 384)); Solo.bot.SetVelocity(Vector(0, 0, 0)); Solo.human.SetOrigin(Vector(-877, -1415, 384))
		DA.until = t + 0.6; DA.stage = 3; break
	case 3:
		SoloBotCommandGoTo(Vector(-1070, -1508, 384)); DA.t0 = t; DA.stage = 4; break
	case 4:
		if (t < DA.t0 + 5) return
		SoloLog("closed walk end " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloBotStop()
		EntFire("chamber_exit_a-door_open", "Trigger")
		DA.t0 = t; DA.stage = 5; break
	case 5:
		if (t - DA.lastLog >= 0.25) { DA.lastLog = t; SoloLog(format("anim t %.2f:%s", t - DA.t0, DAFollowers())) }
		if (t < DA.t0 + 6) return
		SoloLog("open walk start")
		Solo.bot.SetOrigin(Vector(-930, -1508, 384)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		DA.until = t + 0.6; DA.stage = 6; break
	case 6:
		SoloBotCommandGoTo(Vector(-1070, -1508, 384)); DA.t0 = t; DA.stage = 7; break
	case 7:
		if (t < DA.t0 + 5) return
		SoloLog("open walk end " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloTest(true, "da_measure", "done")
		SoloServerCmd("quit"); DA.stage = 100; break
	}
}
Solo.tickFns.append(DAStep)

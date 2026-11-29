// Run on mp_coop_paint_longjump_intro: the pit before the second room. Both corridor walls painted blue, the human on
// the grating across, the bot on the floor's end: a move to the grating has to be a wall jump (one run and jump at a
// wall, the bounces do the rest). Tries each angle in turn and logs where the bot ends up.
::LjWj <- { stage = 0, until = 0.0, goal = Vector(-2400, -1568, 352), angles = [45.0, 30.0, 60.0, 20.0], i = 0, ok = false,
	t0 = 0.0, minZ = 9999.0, launched = false }

::LjWjTick <- function(t) {
	local s = LjWj
	if (s.stage == 100) return
	if (t > 190) {
		SoloTest(false, "lj_walljump_watchdog", "stage " + s.stage + " angle " + s.angles[s.i])
		SoloServerCmd("volume 0.025"); SoloServerCmd("quit"); s.stage = 100; return
	}
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		SoloServerCmd("volume 0")
		Solo.human.SetOrigin(Vector(-2440, -1500, 360))
		// both walls along the whole corridor, as the human leaves them with the sprayers
		local paint = function(x, y, z) {
			local e = Entities.CreateByClassname("paint_sphere")
			e.__KeyValueFromInt("paint_type", 0)
			e.__KeyValueFromInt("radius", 48)
			e.__KeyValueFromFloat("alpha_percent", 1.0)
			e.SetOrigin(Vector(x, y, z))
			EntFireByHandle(e, "Paint", "", 0.0, null, null)
			EntFireByHandle(e, "Kill", "", 0.5, null, null)
		}
		for (local x = -1540; x >= -2300; x -= 48) foreach (z in [400, 448, 496, 544, 592, 640]) {
			paint(x, -1740, z)
			paint(x, -1396, z)
		}
		s.stage = 1; s.until = t + 1.0; break
	case 1:
		::SOLO_LJ_WJ_ANGLE = s.angles[s.i]
		Solo.bot.SetOrigin(Vector(-1440, -1568, 390))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		s.stage = 2; s.until = t + 0.8; break
	case 2:
		SoloLog("test: wall jump at angle " + SOLO_LJ_WJ_ANGLE)
		SoloBotCommandGoTo(s.goal)
		s.t0 = t; s.minZ = 9999.0; s.launched = false
		s.stage = 3; s.until = t + 0.5; break
	case 3:
		local o = Solo.bot.GetOrigin()
		if (SoloBot.move != null && ("wallJump" in SoloBot.move) && SoloBot.move.wallJump.launched) {
			if (!s.launched) SoloServerCmd("jpeg lj_wj_" + s.i + " 85")
			s.launched = true
			SoloLog("test: flight " + SoloVecStr(o) + " vel " + SoloVecStr(Solo.bot.GetVelocity()))
			if (o.z < s.minZ) s.minZ = o.z
		}
		if ((SoloPath.search != null || SoloBot.move != null) && t - s.t0 < 25) { s.until = t + 0.15; return }
		local ok = s.launched && o.x < -2300 && fabs(o.z - 352) < 12
		SoloTest(ok, "lj_walljump_" + s.angles[s.i].tointeger(), SoloVecStr(o) + " launched " + s.launched + " minZ " + s.minZ)
		if (ok) s.ok = true
		if (++s.i >= s.angles.len()) {
			SoloTest(s.ok, "lj_walljump_any", "")
			SoloServerCmd("volume 0.025"); SoloServerCmd("quit"); s.stage = 100; return
		}
		s.stage = 1; s.until = t + 0.3; break
	}
}
Solo.tickFns.append(LjWjTick)

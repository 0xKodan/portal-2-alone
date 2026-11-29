// Run on mp_coop_paint_longjump_intro. The first room's paint feed as the human sets it up (their portals under the
// orange sprayer, the bot's pair raining it along the walkway, blue at the walkway's end), then a move ping onto the
// grating across the pit: the bot has to long-jump (speed paint into bounce paint).
::Longjump <- { stage = 0, until = 0.0, goal = Vector(262.9, -5339.6, 896) }

if (!("LongjumpOldProbe" in getroottable())) ::LongjumpOldProbe <- ::SoloGelProbeDone
::SoloGelProbeDone <- function(id, mask) {
	if (id == 91000) { Longjump.paint = mask; return }
	LongjumpOldProbe(id, mask)
}

::LongjumpTick <- function(t) {
	local s = Longjump
	if (s.stage == 100) return
	if (t > 170) {
		SoloTest(false, "longjump_watchdog", "stage " + s.stage)
		SoloServerCmd("quit"); s.stage = 100; return
	}
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		SoloServerCmd("volume 0")
		// the turret at the walkway's north end kills both (the human knocks it over in play)
		local tur = null
		while ((tur = Entities.FindByClassname(tur, "npc_portal_turret_floor")) != null)
			if ((tur.GetOrigin() - Vector(256, -6304, 896)).Length() < 64) tur.Destroy()
		Solo.human.SetOrigin(Vector(100, -6950, 900))
		Solo.bot.SetOrigin(Vector(472.7, -6891, 904))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		s.stage = 1; s.until = t + 0.5; break
	case 1:
		SoloTestPortal(Solo.human, 0, Vector(800, -6752, 928), Vector(0, 0, 1))
		SoloTestPortal(Solo.human, 1, Vector(826, -6336, 964.8), Vector(-0.707, 0, 0.707))
		s.stage = 2; s.until = t + 0.5; break
	case 2:
		SoloTestPortal(Solo.bot, 0, Vector(-263, -6336, 1059.1), Vector(0.866, 0, 0.5))
		SoloTestPortal(Solo.bot, 1, Vector(257.2, -7084, 1213.1), Vector(0, 1, 0))
		s.stage = 3; s.until = t + 0.5; break
	case 3:
		// as in play: the blue burst and its drip start when the players walk in, the orange comes later
		EntFire("paint_bounce_start", "Start")
		EntFire("paint_bounce_start", "Stop", "", 1.0)
		EntFire("paint_bounce_1", "Start")
		EntFire("paint_speed_1", "Start", "", 2.0)
		EntFire("paint_speed_1", "Stop", "", 9.0)
		s.stage = 35; s.until = t + 14.0; break
	case 35:
		// The feed's blobs land differently every run (240-290u of orange here; the human's long jump to y -5355 took
		// ~360u). Paint the strip as a thorough feed leaves it, so the test does not depend on the scatter.
		local paint = function(y, type) {
			local e = Entities.CreateByClassname("paint_sphere")
			e.__KeyValueFromInt("paint_type", type)
			e.__KeyValueFromInt("radius", 40)
			e.__KeyValueFromFloat("alpha_percent", 1.0)
			e.SetOrigin(Vector(256, y, 900))
			EntFireByHandle(e, "Paint", "", 0.0, null, null)
			EntFireByHandle(e, "Kill", "", 0.5, null, null)
		}
		for (local y = -6736; y <= -6368; y += 32) paint(y, 2)
		foreach (y in [-6320, -6288]) paint(y, 0)
		s.stage = 4; s.until = t + 1.0; break
	case 4:
		s.pts <- []
		local cmd = "solo_gel_probe 91000"
		for (local y = -6656; y <= -6304; y += 32) {
			s.pts.append(y)
			cmd += format(" 272 %d 896", y)
		}
		s.paint <- null
		SoloServerCmd(cmd)
		s.stage = 40; s.until = t + 0.3; break
	case 40:
		local line = ""
		foreach (i, y in s.pts) line += format(" %d:%d", y, s.paint == null ? -1 : (s.paint >> (i * 2)) & 3)
		SoloLog("test runway paint x=272:" + line)
		SoloBotCommandGoTo(s.goal)
		s.searchStart <- t
		s.stage = 5; s.until = t + 0.5; break
	case 5:
		if (SoloPath.search != null) return
		SoloTest(SoloBot.move != null, "longjump_plans", format("%.2fs", t - s.searchStart))
		s.stage = 6; break
	case 6:
		if (SoloBot.move != null) return
		local o = Solo.bot.GetOrigin()
		SoloTest(SoloFlat(o - s.goal).Length() < 64 && fabs(o.z - s.goal.z) < 16, "longjump_crosses", "bot " + SoloVecStr(o))
		SoloServerCmd("jpeg longjump_end 85")
		s.stage = 8; s.until = t + 0.75; break
	case 8:
		SoloServerCmd("quit"); s.stage = 100; break
	}
}

Solo.tickFns.append(LongjumpTick)

// Run on mp_coop_2paints_1bridge: the goo pit between the floors. The light bridge turned on its side across the pit
// (portals at the east wall and the exit-side back wall), it and the west wall painted blue, the bot on the far floor:
// a move to the exit side has to be a wall jump between them.
::TpWj <- { stage = 0, until = 0.0, goal = Vector(1540, 150, 128), t0 = 0.0, minZ = 9999.0, launched = false }

::TpWjTick <- function(t) {
	local s = TpWj
	if (s.stage == 100) return
	if (t > 140) {
		SoloTest(false, "twopaints_walljump_watchdog", "stage " + s.stage)
		SoloServerCmd("volume 0.025"); SoloServerCmd("quit"); s.stage = 100; return
	}
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		SoloServerCmd("volume 0")
		Solo.human.SetOrigin(Vector(1544, 248, 130))
		SoloTestPortal(Solo.bot, 0, Vector(1784, 368, 192), Vector(-1, 0, 0))
		SoloTestPortal(Solo.bot, 1, Vector(1664, 552, 192), Vector(0, -1, 0))
		s.stage = 1; s.until = t + 1.5; break
	case 1:
		// the map's floor sprayer (100 blobs/s) moved along the pit, aimed at the bridge and then at the west wall
		// (paint_sphere does not paint a light bridge)
		if (!("spray" in s)) {
			local e = null
			while ((e = Entities.FindByName(e, "start_sprayer_blue_1")) != null) if (e.GetOrigin().z > 200) s.spray <- e
			s.steps <- []
			for (local y = -500; y <= -20; y += 40) s.steps.append([Vector(1610, y, 200), 0.0])
			for (local y = -500; y <= -20; y += 40) s.steps.append([Vector(1334, y, 210), 180.0])
			s.k <- 0
			EntFireByHandle(s.spray, "Start", "", 0.0, null, null)
		}
		if (s.k < s.steps.len()) {
			s.spray.SetOrigin(s.steps[s.k][0])
			s.spray.SetAngles(0, s.steps[s.k][1], 0)
			s.k++
			s.until = t + 0.35; break
		}
		EntFireByHandle(s.spray, "Stop", "", 0.0, null, null)
		s.stage = 2; s.until = t + 1.5; break
	case 2:
		Solo.bot.SetOrigin(Vector(1530, -792, 140))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		s.stage = 3; s.until = t + 0.8; break
	case 3:
		SoloBotCommandGoTo(s.goal)
		s.t0 = t
		s.stage = 4; s.until = t + 0.5; break
	case 4:
		local o = Solo.bot.GetOrigin()
		if (SoloBot.move != null && ("wallJump" in SoloBot.move) && SoloBot.move.wallJump.launched) {
			if (!s.launched) SoloServerCmd("jpeg tp_wj 85")
			s.launched = true
			SoloLog("test: flight " + SoloVecStr(o) + " vel " + SoloVecStr(Solo.bot.GetVelocity()))
			if (o.z < s.minZ) s.minZ = o.z
		}
		if ((SoloPath.search != null || SoloBot.move != null) && t - s.t0 < 30) { s.until = t + 0.15; return }
		local ok = s.launched && o.y > -15 && fabs(o.z - 128) < 12
		SoloTest(ok, "twopaints_walljump", SoloVecStr(o) + " launched " + s.launched + " minZ " + s.minZ)
		SoloServerCmd("volume 0.025"); SoloServerCmd("quit"); s.stage = 100; return
	}
}
Solo.tickFns.append(TpWjTick)

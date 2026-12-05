// mp_coop_fan: the bot holds the reflection cube in the emitter's beam (1360 -120 -> 1360 464, +y) with its wall
// portal across the room (1018 440 -352, facing +x) and the partner up on the far wall (2176 800 -269, facing -x).
// The human's portal sits in the glass office on the other side (258 806 -279, facing +x). A look ping on the wall
// beside the bot's portal must bend the beam square (-x), into the portal, and out of the partner straight on into
// the human's portal (the office receives it).
::LPF <- { stage = 0, until = 0.0, cube = null, bends0 = 0 }
::LPF_FAR <- Vector(258, 806, -279)
::LaserPortalFarStep <- function(t) {
	local s = LPF
	if (s.stage >= 100) return
	if (t > 120) {
		SoloTest(false, "laser_portal_far_watchdog", "stage " + s.stage)
		SoloServerCmd("jpeg laser_portal_far_watchdog 85")
		SoloServerCmdDelayed("quit", 0.5)
		s.stage = 100
		return
	}
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		s.cube = Entities.FindByName(null, "reflectocube_template")
		if (s.cube == null) { SoloTest(false, "laser_portal_far_setup", "no cube"); SoloServerCmd("quit"); s.stage = 100; return }
		SoloServerCmd("cmd2 god")
		Solo.human.SetOrigin(Vector(594, 699, -332))
		Solo.bot.SetOrigin(Vector(1426, 372, -412))
		SoloBotCmd("setang 0 180 0")
		s.cube.SetOrigin(Vector(1470, 372, -396))
		SoloTestPortal(Solo.bot, 1, Vector(1018, 440, -352), Vector(1, 0, 0))
		s.stage = 10; s.until = t + 0.6
		break
	case 10:
		SoloTestPortal(Solo.bot, 0, Vector(2176, 800, -268.6), Vector(-1, 0, 0))
		s.stage = 11; s.until = t + 0.6
		break
	case 11:
		SoloTestPortal(Solo.human, 0, Vector(258, 806, -278.7), Vector(1, 0, 0))
		s.stage = 12; s.until = t + 0.6
		break
	case 12:
		SoloTestPortal(Solo.human, 1, Vector(-226, 1144, -280.4), Vector(0, -1, 0))
		s.stage = 1; s.until = t + 1.0
		break
	case 1:
		// (set again just before the pickup: in the 2.4 s of portal placing it drifted off)
		Solo.bot.SetOrigin(Vector(1426, 372, -412))
		s.cube.SetOrigin(Vector(1470, 372, -396)); s.cube.SetVelocity(Vector(0, 0, 0))
		SoloBotFace(s.cube.GetCenter())
		s.stage++; s.until = t + 0.4
		break
	case 2:
		EntFireByHandle(s.cube, "Use", "", 0, Solo.bot, Solo.bot)
		s.stage++; s.until = t + 1.0
		break
	case 3:
		local holding = SoloHolding(s.cube)
		SoloTest(holding, "laser_portal_far_pickup", SoloVecStr(s.cube.GetCenter()))
		if (!holding) { SoloServerCmd("quit"); s.stage = 100; return }
		SoloUse.held = s.cube
		SoloBotCmd("setang 0 180 0")
		s.stage++; s.until = t + 1.0
		break
	case 4:
		foreach (p, k in SoloPortal.info) SoloLog("lpf: portal " + p + " group " + k.group + " #" + k.idx + " open " + k.open + " at " + SoloVecStr(p.GetOrigin()))
		s.bends0 = ::SoloLaserBends
		SoloOnRadial(-1, "signify look -1 0 1010 446 -369 -1 0 0")
		s.stage++; s.until = t + 1.0
		break
	case 5:
		// wait for the aim to finish (or give up)
		if (SoloUse.laser != null && t < 100) { s.until = t + 0.5; return }
		SoloLaserScan(true)
		s.stage++; s.until = t + 1.0
		break
	case 6:
		local out = null
		foreach (bm in SoloLasers.beams) {
			SoloLog("lpf: beam " + SoloVecStr(bm.start) + " -> " + SoloVecStr(bm.start + bm.delta))
			if (bm.start.x > 2100 && bm.delta.x < -100) out = bm
		}
		local ok = out != null, detail = "no beam out of the far wall portal"
		if (ok) {
			local yaw = SoloVecAng(SoloFlat(out.delta))[1]
			local yErr = out.start.y + out.delta.y * ((LPF_FAR.x - out.start.x) / out.delta.x) - LPF_FAR.y
			detail = format("out %s yaw %.1f, at the office portal %.1fu off", SoloVecStr(out.start), yaw, yErr)
			ok = fabs(SoloYawWrap(yaw - 180.0)) < 1.0 && fabs(yErr) < 24.0
		}
		SoloTest(ok && ::SoloLaserBends > s.bends0, "laser_portal_far_into_office",
			detail + " bends " + (::SoloLaserBends - s.bends0) + " bot " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmd("jpeg laser_portal_far 85")
		SoloServerCmdDelayed("quit", 0.5)
		s.stage = 100
		break
	}
}
Solo.tickFns.append(LaserPortalFarStep)

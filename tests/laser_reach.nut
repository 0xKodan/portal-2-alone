// mp_coop_fan: the bot holds the reflection cube away from the beam and a look ping targets the receiver. The bot
// has to walk to a spot on the beam from which the bent beam gets past the low wall in front of the receiver
// (a few steps toward +y along the beam) and power it.
::LaserReachTest <- { stage = 0, until = 0.0, cube = null, catcher = null, powered = false, pingT = 0.0, shots = 0, minY = 99999.0, everPowered = false }
::LaserReachPowered <- function() { LaserReachTest.powered = true; LaserReachTest.everPowered = true }
::LaserReachUnpowered <- function() { LaserReachTest.powered = false }
::LaserReachStep <- function(t) {
	local s = LaserReachTest
	if (s.stage >= 100) return
	if (t > 140) {
		SoloTest(false, "laser_reach_watchdog", "stage " + s.stage + " bot " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmd("jpeg laser_reach_watchdog 85")
		SoloServerCmdDelayed("quit", 0.5)
		s.stage = 100
		return
	}
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		s.cube = Entities.FindByName(null, "reflectocube_template")
		s.catcher = Entities.FindByName(null, "catcher")
		if (s.cube == null || s.catcher == null) {
			SoloTest(false, "laser_reach_setup", "missing cube or receiver")
			SoloServerCmd("quit")
			s.stage = 100
			return
		}
		SoloLog("laser_reach: catcher at " + SoloVecStr(s.catcher.GetCenter()))
		// where the user stood (dump): the human behind, the bot with the cube away from the beam, level with the spots
		// the low wall blocks (the way past it is at y >= 290)
		Solo.human.SetOrigin(Vector(1655, 341, -413))
		Solo.bot.SetOrigin(Vector(1585, 185, -413))
		s.cube.SetOrigin(Vector(1530, 185, -396))
		SoloServerCmd("cmd2 god")
		EntFireByHandle(s.catcher, "AddOutput", "OnPowered !self:RunScriptCode:LaserReachPowered():0:-1", 0, null, null)
		EntFireByHandle(s.catcher, "AddOutput", "OnUnpowered !self:RunScriptCode:LaserReachUnpowered():0:-1", 0, null, null)
		s.stage++; s.until = t + 1.0
		break
	case 1:
		SoloBotFace(s.cube.GetCenter())
		s.stage++; s.until = t + 0.3
		break
	case 2:
		EntFireByHandle(s.cube, "Use", "", 0, Solo.bot, Solo.bot)
		s.stage++; s.until = t + 1.0
		break
	case 3:
		local holding = SoloHolding(s.cube)
		SoloTest(holding, "laser_reach_pickup", SoloVecStr(s.cube.GetCenter()))
		if (!holding) { SoloServerCmd("quit"); s.stage = 100; return }
		SoloUse.held = s.cube
		// the human looks at the receiver (entity-only ping, as the game sends it)
		Solo.human.SetOrigin(Vector(1655, 341, -413))
		SoloOnRadial(-1, "signify look " + SoloEntIndex(s.catcher) + " 0 1e30 1e30 1e30 0 0 1")
		s.pingT = t
		s.stage++; s.until = t + 1.0
		break
	case 4:
		if (Solo.bot.GetOrigin().y < s.minY) s.minY = Solo.bot.GetOrigin().y
		// a screenshot every 6 s from the human's view toward the bot, while the job runs
		if (SoloUse.laser == null) {   // the aim job is over (bent, or given up)
			SoloServerCmd("jpeg laser_reach_end 85")
			s.stage++; s.until = t + 1.5
			return
		}
		if (t - s.pingT > s.shots * 6.0) {
			Solo.human.SetOrigin(Vector(1655, 341, -413))
			local a = SoloVecAng(Solo.bot.GetOrigin() + Vector(0, 0, 32) - (Solo.human.GetOrigin() + Vector(0, 0, 64)))
			SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
			SoloServerCmdDelayed("jpeg laser_reach_" + s.shots + " 85", 0.2)
			s.shots++
		}
		s.until = t + 0.5
		break
	case 5:
		SoloTest(s.powered && SoloHolding(s.cube), "laser_reach_powers_receiver",
			"powered=" + s.powered + " cube=" + SoloVecStr(s.cube.GetCenter()) + " bot=" + SoloVecStr(Solo.bot.GetOrigin())
			+ format(" in %.1fs", t - s.pingT))
		// straight to the spot past the low wall: not first back toward the emitter (-y), as it used to
		SoloTest(s.minY > 150.0, "laser_reach_no_detour", format("lowest y %.0f (started at 185)", s.minY))
		SoloServerCmdDelayed("quit", 0.5)
		s.stage = 100
		break
	}
}
Solo.tickFns.append(LaserReachStep)

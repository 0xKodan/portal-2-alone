// mp_coop_fan: the bot carries the cube beside the beam and a look ping targets the fan receiver.
::LaserLookTest <- { stage = 0, until = 0.0, cube = null, catcher = null, powered = false }
::LaserLookPowered <- function() { LaserLookTest.powered = true }
::LaserLookStep <- function(t) {
	local s = LaserLookTest
	if (s.stage >= 100) return
	if (t > 75) {
		SoloTest(false, "laser_look_watchdog", "stage " + s.stage)
		SoloServerCmd("jpeg laser_look_watchdog 85")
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
			SoloTest(false, "laser_look_setup", "missing cube or receiver")
			SoloServerCmd("quit")
			s.stage = 100
			return
		}
		Solo.human.SetOrigin(Vector(1472, 272, -413))
		Solo.bot.SetOrigin(Vector(1418, 320, -413))
		s.cube.SetOrigin(Vector(1478, 320, -396))
		SoloServerCmd("cmd2 god")
		EntFire("laser_fan", "TurnOff")
		EntFireByHandle(s.catcher, "AddOutput", "OnPowered !self:RunScriptCode:LaserLookPowered():0:-1", 0, null, null)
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
		SoloTest(holding, "laser_look_pickup", SoloVecStr(s.cube.GetCenter()))
		if (!holding) { SoloServerCmd("quit"); s.stage = 100; return }
		SoloUse.held = s.cube
		SoloOnRadial(-1, "signify look -1 0 1450 500 -365 0 0 1")
		s.stage++; s.until = t + 0.8
		break
	case 4:
		local want = SoloNorm(Vector(1450, 500, -365) - Solo.bot.EyePosition())
		SoloTest(SoloDot(want, SoloEyeDir("bot")) > 0.99 && SoloBot.move == null,
			"laser_look_without_beam", SoloVecStr(SoloEyeDir("bot")))
		EntFire("laser_fan", "TurnOn")
		s.stage++; s.until = t + 0.5
		break
	case 5:
		SoloOnRadial(-1, "signify look " + SoloEntIndex(s.catcher) + " 0 1e30 1e30 1e30 0 0 1")
		s.stage++; s.until = t + 8.0
		break
	case 6:
		SoloTest(s.powered && SoloHolding(s.cube), "laser_look_powers_receiver",
			"powered=" + s.powered + " cube=" + SoloVecStr(s.cube.GetCenter()) + " bot=" + SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmd("jpeg laser_look 85")
		SoloServerCmdDelayed("quit", 0.5)
		s.stage = 100
		break
	}
}
Solo.tickFns.append(LaserLookStep)

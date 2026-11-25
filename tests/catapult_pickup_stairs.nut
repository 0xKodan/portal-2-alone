// mp_coop_catapult_1: raise the stairs after the first pickup path has committed to a drop.
::CPS <- { stage = 0, until = 0.0, cube = null }
::CPSStep <- function(t) {
	if (Time() > 150) {
		SoloTest(false, "catapult_pickup_stairs", "watchdog at stage " + CPS.stage)
		SoloServerCmd("quit")
		return
	}
	if (t < CPS.until) return
	switch (CPS.stage) {
	case 0:
		if (!SoloSettled()) return
		CPS.cube = Entities.FindByName(null, "box_dropper-cube_dropper_box")
		if (CPS.cube == null) return
		EntFire("ramp_down_relay1", "Trigger")
		Solo.bot.SetOrigin(Vector(1203.9, -624, 648))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		CPS.cube.SetOrigin(Vector(786.6, -562.2, 594.3))
		CPS.cube.SetVelocity(Vector(0, 0, 0))
		CPS.stage = 1; CPS.until = t + 1.5; break
	case 1:
		SoloBotPickup(CPS.cube)
		CPS.stage = 2; break
	case 2:
		if (SoloPath.search != null) return
		if (SoloBot.move != null) foreach (wp in SoloBot.move.path) {
			if (wp.type != "drop" || wp.pos.x < 936 || wp.pos.x > 1088) continue
			EntFire("ramp_up_relay1", "Trigger")
			CPS.stage = 3; CPS.until = t + 8.0
			return
		}
		SoloTest(false, "catapult_pickup_stairs", "initial pickup path did not drop through the stairway")
		SoloServerCmd("quit")
		CPS.stage = 4; break
	case 3:
		local ok = SoloUse.held == CPS.cube && SoloHolding(CPS.cube)
		SoloTest(ok, "catapult_pickup_stairs", "bot at " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmd("jpeg catapult_pickup_stairs 85")
		CPS.stage = 4; CPS.until = t + 0.5; break
	case 4:
		SoloServerCmd("quit"); CPS.stage = 5; break
	}
}
Solo.tickFns.append(CPSStep)

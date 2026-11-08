// mp_coop_come_along: robo_rampa stairs raised (ramp_up_relay1), bot downstairs (463 1435 -576),
// move ping on the top (800 1488 -448): the bot must climb the stairs.
::CS <- { stage = 0, until = 0.0, t0 = 0.0 }
::CSStep <- function(t) {
	if (!SoloSettled() || t < CS.until) return
	switch (CS.stage) {
	case 0:
		EntFire("ramp_up_relay1", "Trigger")
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		CS.stage = 1; CS.until = t + 5.0; break
	case 1:
		Solo.human.SetOrigin(Vector(380, 1520, -572)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Solo.bot.SetOrigin(Vector(463, 1435, -572)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		CS.stage = 2; CS.until = t + 1.0; break
	case 2:
		SoloEntFloorScan(); SoloEntFloorGeom()
		for (local y = 1568.0; y >= 1376.0; y -= 16.0) {
			local row = format("y %4.0f:", y)
			for (local x = 480.0; x <= 880.0; x += 16.0) {
				local f = SoloFindFloor(x, y, -380, -700)
				row += f ? format(" %4.0f", f.z) : "    -"
			}
			SoloLog(row)
		}
		local e = Entities.FindByName(null, "move_stairs1")
		SoloLog("move_stairs1 org " + SoloVecStr(e.GetOrigin()))
		CS.t0 = t
		SoloBotCommandMove(Vector(800, 1488, -448), Vector(800, 1488, -448))
		CS.stage = 3; CS.until = t + 0.5; break
	case 3:
		if ((SoloPath.search != null || SoloBot.move != null || SoloBot.doorWait != null) && t < CS.t0 + 30) return
		local o = Solo.bot.GetOrigin()
		SoloTest(SoloFlat(o - Vector(800, 1488, -448)).Length() < 64 && fabs(o.z + 448) < 24, "comealong_climbs_stairs", "bot " + SoloVecStr(o) + " after " + (t - CS.t0) + " s")
		SoloServerCmd("screenshot"); CS.stage = 4; CS.until = t + 1.0; break
	case 4:
		SoloServerCmd("quit"); CS.stage = 9; break
	}
}
Solo.tickFns.append(CSStep)

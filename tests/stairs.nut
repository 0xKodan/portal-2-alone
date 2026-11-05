// Regression (mp_coop_laser_2): robo_rampa stairs (raised when the laser puzzle is solved). Floors, screenshot, path up.
::Y <- { stage = 0, until = 0.0 }
::YStep <- function(t) {
	if (!SoloSettled() || t < Y.until || Y.stage >= 100) return
	switch (Y.stage) {
	case 0:
		EntFire("ramp_up_relay1", "Trigger", "", 0, null)
		EntFire("turret", "Kill", "", 0, null)
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		Solo.human.SetOrigin(Vector(600, 26, -572)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Solo.bot.SetOrigin(Vector(640, 160, -572)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		Y.stage = 1; Y.until = t + 6.0; break
	case 1:
		SoloEntFloorScan(); SoloEntFloorGeom()
		local e = null
		while ((e = Entities.FindByClassname(e, "func_brush")) != null) if (e.GetName().find("rampa") != null) {
			local fc = SoloEntTopFace(e)
			SoloLog("rampa " + e.GetMoveParent().GetName() + " org " + SoloVecStr(e.GetOrigin()) + " ang " + SoloVecStr(e.GetAngles()) + " face " + (fc ? SoloVecStr(fc.c) + " n " + SoloVecStr(fc.n) : "REJECTED"))
		}
		foreach (fc in SoloEntFloor.faces) if (fc.c.z > -470 && fc.c.z < -420 && fc.maxx > 650 && fc.minx < 950)
			SoloLog("face@-447? mins " + SoloVecStr(fc.ent.GetBoundingMins()) + " maxs " + SoloVecStr(fc.ent.GetBoundingMaxs()) + " org " + SoloVecStr(fc.ent.GetOrigin()) + " " + fc.ent + " " + fc.ent.GetName() + " top " + SoloVecStr(fc.c) + " n " + SoloVecStr(fc.n) + " ext " + fc.ex + " x " + fc.ey + " box x " + fc.minx + ".." + fc.maxx + " y " + fc.miny + ".." + fc.maxy)
		for (local y = 232.0; y >= 88.0; y -= 16.0) {
			local row = format("y %4.0f:", y)
			for (local x = 640.0; x <= 960.0; x += 16.0) {
				local f = SoloFindFloor(x, y, -380, -700)
				row += f ? format(" %4.0f", f.z) : "    -"
			}
			SoloLog(row)
		}
		local a = SoloVecAng(Vector(800, 160, -520) - Solo.human.EyePosition())
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		SoloServerCmd("cl_drawhud 0")
		Y.stage = 2; Y.until = t + 0.6; break
	case 2: SoloServerCmd("screenshot"); Y.stage = 3; Y.until = t + 0.5; break
	case 3:
		local best = null
		for (local y = 232.0; y >= 88.0; y -= 16.0) for (local x = 640.0; x <= 960.0; x += 16.0) {
			local f = SoloFindFloor(x, y, -380, -700)
			if (f != null && (best == null || f.z > best.z)) best = f
		}
		SoloLog("highest " + (best ? SoloVecStr(best) : "-"))
		Y.goal <- best
		SoloBotCommandGoTo(best)
		Y.stage = 4; Y.until = t + 14.0; break
	case 4:
		local d = (Solo.bot.GetOrigin() - Y.goal).Length()
		SoloTest(d < 40, "stairs_bot_climbs_rising_stairs", "bot " + SoloVecStr(Solo.bot.GetOrigin()) + " goal " + SoloVecStr(Y.goal) + " d " + d)
		SoloServerCmd("screenshot")
		Y.stage = 5; Y.until = t + 0.5; break
	case 5: SoloServerCmdDelayed("quit", 0.3); Y.stage = 100; break
	}
}
Solo.tickFns.append(YStep)

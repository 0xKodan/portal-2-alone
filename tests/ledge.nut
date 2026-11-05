// Regression (mp_coop_rat_maze): the bot on the -384 ledge can't reach the block at (-568 574 -384). Floor map + screenshots.
::Y <- { stage = 0, until = 0.0 }
::YStep <- function(t) {
	if (!SoloSettled() || t < Y.until || Y.stage >= 100) return
	switch (Y.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("cl_drawhud 0")
		Solo.bot.SetOrigin(Vector(-807.8, 555.1, -380)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		Solo.human.SetOrigin(Vector(-672.7, -10.0, -622)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Y.stage = 1; Y.until = t + 1.5; break
	case 1:
		SoloEntFloorScan(); SoloEntFloorGeom()
		local e = null
		while ((e = Entities.FindInSphere(e, Vector(-680, 580, -400), 200)) != null) {
			local c = e.GetClassname()
			if (c.find("func_") != 0 && c.find("prop_") != 0 && c != "phys_bone_follower") continue
			SoloLog(format("ent %s name=%s org=%s ang=%s mins=%s maxs=%s parent=%s", c, e.GetName(), SoloVecStr(e.GetOrigin()), SoloVecStr(e.GetAngles()),
				SoloVecStr(e.GetBoundingMins()), SoloVecStr(e.GetBoundingMaxs()), "" + e.GetMoveParent()))
		}
		for (local y = 700.0; y >= 440.0; y -= 16.0) {
			local row = format("y %4.0f:", y)
			for (local x = -880.0; x <= -520.0; x += 16.0) {
				local f = SoloFindFloor(x, y, -340, -460)
				row += f ? format(" %4.0f", f.z) : "    -"
			}
			SoloLog(row)
		}
		Y.stage = 3; Y.until = t + 0.1; break
	case 3:   // second view: human next to the bot, looking toward the block
		Solo.human.SetOrigin(Vector(-830, 520, -380)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Y.stage = 4; Y.until = t + 0.6; break
	case 4:
		local a = SoloVecAng(Vector(-568, 574, -384) - Solo.human.EyePosition())
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		Y.stage = 5; Y.until = t + 0.5; break
	case 5: Y.stage = 6; Y.until = t + 0.1; break
	case 6:
		Solo.bot.SetOrigin(Vector(-807.8, 555.1, -380)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		SoloBotCommandGoTo(Vector(-568, 574, -384))
		Y.stage = 7; Y.until = t + 10.0; break
	case 7:
		local d = (Solo.bot.GetOrigin() - Vector(-568, 574, -384)).Length()
		SoloTest(d < 40, "ledge_bot_crosses_block", "bot " + SoloVecStr(Solo.bot.GetOrigin()) + " d " + d)
		// the block moves: its floor must follow
		local c = Entities.FindByName(null, "RatCrusher")
		Y.z0 <- SoloFindFloor(-736, 544, -340, -900)
		Y.o0 <- c.GetOrigin()
		c.SetOrigin(c.GetOrigin() + Vector(0, 0, -96))
		Y.stage = 8; Y.until = t + 0.6; break
	case 8:
		local f = SoloFindFloor(-736, 544, -340, -900)
		SoloTest(f != null && Y.z0 != null && fabs(f.z - (Y.z0.z - 96)) < 2, "ledge_floor_follows_moving_block", "before " + (Y.z0 ? Y.z0.z : "-") + " after " + (f ? f.z : "-"))
		Entities.FindByName(null, "RatCrusher").SetOrigin(Y.o0)
		SoloServerCmdDelayed("quit", 0.3); Y.stage = 100; break
	}
}
Solo.tickFns.append(YStep)

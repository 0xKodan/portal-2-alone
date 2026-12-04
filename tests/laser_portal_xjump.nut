// mp_coop_laser_2: the laser runs into wall portal A (768 -160, facing -x) and out of B (672 -416, facing -x).
// The bot has to go through A -> B (and back) with a diagonal X-jump over the beam: no laser damage, in one try.
::LPX <- { stage = 0, until = 0.0, t0 = 0.0, hp0 = 0, minHp = 1000, leg = 0, legs = [], tick = 0, passed = null }
::LPX_A <- Vector(742.0, -112.0, -576.0)   // in front of portal A, beside the beam
::LPX_B <- Vector(628.0, -392.0, -576.0)   // in front of portal B, beside the beam
::LPXStep <- function(t) {
	if (LPX.stage >= 100) return
	if (t > 150) { SoloTest(false, "laser_portal_xjump_watchdog", "stage " + LPX.stage); SoloServerCmd("quit"); LPX.stage = 100; return }
	if (t < LPX.until || (LPX.stage == 0 && !SoloSettled())) return
	local bot = Solo.bot
	switch (LPX.stage) {
	case 0:
		local tu = null
		while ((tu = Entities.FindByClassname(tu, "npc_portal_turret_floor")) != null) EntFireByHandle(tu, "Kill", "", 0, null, null)
		// the reflection cube under the ceiling emitter (206 -160), sending the beam +x at ankle height into portal A
		local c = null, cube = null
		while ((c = Entities.FindByClassname(c, "prop_weighted_cube")) != null) {
			SoloLog("lpx: cube " + c + " " + c.GetModelName() + " at " + SoloVecStr(c.GetOrigin()))
			if (c.GetModelName().find("reflection") != null) cube = c
		}
		if (cube != null) {
			cube.SetOrigin(Vector(206, -160, -556)); cube.SetAngles(0, 0, 0); cube.SetVelocity(Vector(0, 0, 0))
			EntFireByHandle(cube, "DisableMotion", "", 0.8, null, null)
		}
		SoloTestPortal(Solo.human, 0, Vector(768, -160, -520), Vector(-1, 0, 0))
		SoloTestPortal(Solo.human, 1, Vector(672, -416, -520), Vector(-1, 0, 0))
		LPX.until = t + 1.5
		break
	case 1:
		bot.SetOrigin(LPX_A + Vector(0, 0, 4)); bot.SetVelocity(Vector(0, 0, 0))
		SoloLaserScan(true)
		LPX.until = t + 1.5
		break
	case 2:
	case 4:
		foreach (bm in SoloLasers.beams) SoloLog("lpx: beam " + SoloVecStr(bm.start) + " -> " + SoloVecStr(bm.start + bm.delta))
		SoloLog("lpx: beams " + SoloLasers.beams.len() + " bot " + SoloVecStr(bot.GetOrigin()) + " hp " + bot.GetHealth())
		LPX.hp0 = bot.GetHealth(); LPX.minHp = LPX.hp0; LPX.t0 = t
		LPX.passed = null
		// the portal on the bot's side (the group's #0/#1 order depends on which placement landed first)
		local pa = SoloPortalOfGroup(1, 0), pb = SoloPortalOfGroup(1, 1), bo = bot.GetOrigin()
		local near = (pa.GetOrigin() - bo).Length() < (pb.GetOrigin() - bo).Length() ? pa : pb
		SoloBotEnterPortal(near, function(ok) { LPX.passed = ok })
		LPX.until = t + 0.3
		break
	case 3:
	case 5:
		local hp = bot.GetHealth()
		local m = SoloBot.move
		if (hp < LPX.minHp) {
			LPX.minHp = hp
			SoloLog(format("lpx HURT: hp %d at %s v %s gnd %s phase %s", hp, SoloVecStr(bot.GetOrigin()), SoloVecStr(bot.GetVelocity()),
				SoloOnGround(bot) + "", m == null ? "-" : (("laserPortal" in m) ? m.laserPortal.phase : (("laserCoast" in m) ? "coast" : "move"))))
		}
		if (m != null && (("laserPortal" in m) || ("laserCoast" in m))) {
			local o = bot.GetOrigin(), v = bot.GetVelocity()
			SoloLog(format("lpx tick: o %s v %s gnd %s hp %d %s", SoloVecStr(o), SoloVecStr(v), SoloOnGround(bot) + "", hp,
				("laserPortal" in m) ? m.laserPortal.phase : "coast"))
		}
		if ((SoloPath.search != null || m != null || !SoloOnGround(bot)) && t < LPX.t0 + 12) return
		local goal = LPX.stage == 3 ? LPX_B : LPX_A
		local o = bot.GetOrigin()
		local name = LPX.stage == 3 ? "laser_portal_xjump_a_to_b" : "laser_portal_xjump_b_to_a"
		SoloTest(LPX.passed == true && SoloFlat(o - goal).Length() < 80 && LPX.minHp >= LPX.hp0, name,
			format("passed %s bot %s hp %d -> min %d after %.2f s", LPX.passed + "", SoloVecStr(o), LPX.hp0, LPX.minHp, t - LPX.t0))
		LPX.until = t + 1.5
		break
	case 6:
		SoloServerCmd("quit"); LPX.stage = 100; return
	}
	LPX.stage++
}
Solo.tickFns.append(LPXStep)

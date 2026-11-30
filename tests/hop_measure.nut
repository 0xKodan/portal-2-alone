// Measure walking natively into a floor portal whose partner also faces up (mp_coop_doors start floor):
// the velocity going in and coming out, how high the pop goes and where the body comes down. Checks the portal velocity
// transform (in: -(v.l_p) l_q + (v.u_p) u_q sideways, -(v.f_p) f_q up) against what the engine does.
// Run: ./tools/test.ps1 -Name hop_measure -Map mp_coop_doors -TimeoutSec 120
::HM <- { stage = 0, until = 0.0, p0 = null, dir = null, side = null, A = null, B = null, pa = null, pb = null,
	run = -1, wish = null, from = null, tIn = 0.0, inVel = null, out = false, outT = 0.0, maxZ = -99999.0, lastV = null }
// after popping out: steer (air control, crouched or not) toward B + l*tl + u*tu
::HM_RUNS <- [ { name = "left52duck", speed = 175.0, ang = 0.0, tl = 52.0, tu = 0.0, duck = true },
	{ name = "right52duck", speed = 175.0, ang = 0.0, tl = -52.0, tu = 0.0, duck = true },
	{ name = "left52stand", speed = 175.0, ang = 0.0, tl = 52.0, tu = 0.0, duck = false },
	{ name = "left60duck", speed = 100.0, ang = 90.0, tl = 60.0, tu = 0.0, duck = true },
	{ name = "up72duck", speed = 175.0, ang = 0.0, tl = 0.0, tu = 72.0, duck = true } ]

::HMVec <- function(e) { return "f " + SoloVecStr(e.GetForwardVector()) + " l " + SoloVecStr(e.GetLeftVector()) + " u " + SoloVecStr(e.GetUpVector()) }
::HMStep <- function(t) {
	if (HM.stage >= 100) return
	if (Time() > 110) { SoloTest(false, "hop_measure_watchdog", "stage " + HM.stage); HM.stage = 100; SoloServerCmd("quit"); return }
	if (HM.stage == 0 && !SoloSettled()) return
	local bot = Solo.bot
	if (HM.stage == 3) {
		local o = bot.GetOrigin(), v = bot.GetVelocity()
		if (!HM.out) {
			// teleported: now near B
			if ((o - HM.B).Length() < 80 && (HM.from - HM.B).Length() > 150) {
				HM.out = true; HM.outT = t
				local r = HM_RUNS[HM.run]
				HM.to <- HM.B + HM.pb.GetLeftVector() * r.tl + HM.pb.GetUpVector() * r.tu
				if (r.duck) SoloBotCmd("+duck")
				SoloLog(format("hm %s in v %s out v %s at %s", HM_RUNS[HM.run].name, SoloVecStr(HM.lastV), SoloVecStr(v), SoloVecStr(o - HM.B)))
			} else {
				HM.lastV = v
				SoloBotDriveWish(HM.wish, 0)
				if (t > HM.until) { SoloLog("hm " + HM_RUNS[HM.run].name + " never went in, at " + SoloVecStr(o - HM.A)); HM.stage = 2 }
				return
			}
		}
		if (o.z > HM.maxZ) HM.maxZ = o.z
		SoloBotAirSteer(Vector(HM.to.x, HM.to.y, HM.B.z), 0)
		SoloLog(format("hm %s t=%.3f rel %s v %s ground %d", HM_RUNS[HM.run].name, t - HM.outT, SoloVecStr(o - HM.B), SoloVecStr(v), SoloOnGround(bot) ? 1 : 0))
		if ((fabs(v.z) < 1.0 && o.z < HM.maxZ - 5 && t - HM.outT > 0.3) || t - HM.outT > 2.5) {
			SoloBotCmd("-duck")
			SoloLog(format("hm %s landed rel %s (flat %.1f) top %.1f above B after %.2fs", HM_RUNS[HM.run].name, SoloVecStr(o - HM.B),
				SoloFlat(o - HM.B).Length(), HM.maxZ - HM.B.z, t - HM.outT))
			SoloTest(o.z > HM.B.z - 4 && SoloFlat(o - HM.to).Length() < 20, "hop_" + HM_RUNS[HM.run].name, SoloVecStr(o - HM.to))
			HM.stage = 2; HM.until = t + 0.3
		}
		return
	}
	if (t < HM.until) return
	switch (HM.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		SoloBot.move = null
		HM.p0 = bot.GetOrigin()
		// the open direction (as drive_measure)
		local best = null, bestL = 0.0
		for (local i = 0; i < 16; i++) {
			local a = i * PI / 8.0, d = Vector(cos(a), sin(a), 0), s = HM.p0 + Vector(0, 0, 20), tr = SoloTrace(s, s + d * 1000, bot)
			local l = tr.hit ? tr.frac * 1000 : 1000.0
			if (best == null || l > bestL) { best = d; bestL = l }
		}
		// (the bot does not always spawn in the same room: use the start room's floor found on the first run)
		HM.p0 = Vector(-9760.0, -1215.0, 0.0); best = Vector(0.3827, 0.9239, 0)
		HM.dir = best; HM.side = Vector(-best.y, best.x, 0)
		HM.A = HM.p0 + HM.dir * 200; HM.B = HM.p0 + HM.dir * 480
		SoloLog("hm open " + SoloVecStr(best) + " free " + bestL + " A " + SoloVecStr(HM.A) + " B " + SoloVecStr(HM.B))
		SoloServerCmd(format("portal_place 2 0 %.1f %.1f %.1f -90 0 0", HM.A.x, HM.A.y, HM.A.z + 0.5))
		SoloServerCmd(format("portal_place 2 1 %.1f %.1f %.1f -90 90 0", HM.B.x, HM.B.y, HM.B.z + 0.5))
		bot.SetOrigin(HM.p0)
		HM.stage = 1; HM.until = t + 1.0; break
	case 1:
		local e = null
		while ((e = Entities.FindByClassname(e, "prop_portal")) != null) {
			local o = e.GetOrigin()
			if ((o - HM.A).Length() < 40) HM.pa = e
			if ((o - HM.B).Length() < 40) HM.pb = e
		}
		SoloTest(HM.pa != null && HM.pb != null, "hop_measure_portals", "")
		if (HM.pa == null || HM.pb == null) { HM.stage = 99; break }
		HM.A = HM.pa.GetOrigin(); HM.B = HM.pb.GetOrigin()
		SoloLog("hm A " + SoloVecStr(HM.A) + " " + HMVec(HM.pa))
		SoloLog("hm B " + SoloVecStr(HM.B) + " " + HMVec(HM.pb))
		HM.stage = 2; break
	case 2:
		HM.run++
		if (HM.run >= HM_RUNS.len()) { HM.stage = 99; break }
		local r = HM_RUNS[HM.run], a = r.ang * PI / 180.0
		local d = HM.dir * cos(a) + HM.side * sin(a)
		HM.from = HM.A - d * 140
		bot.SetOrigin(Vector(HM.from.x, HM.from.y, HM.p0.z)); bot.SetVelocity(Vector(0, 0, 0))
		HM.wish = d * r.speed; HM.out = false; HM.maxZ = -99999.0
		HM.stage = 4; HM.until = t + 0.4; break
	case 4: HM.stage = 3; HM.until = t + 4.0; break
	case 99:
		// end to end: a move whose shortest way goes through the floor pair (hop out of B onto its side)
		// (placed again through the mod's own tracking so the path search knows the pair)
		SoloTestPortal(bot, 0, HM.A, Vector(0, 0, 1)); SoloTestPortal(bot, 1, HM.B, Vector(0, 0, 1))
		bot.SetOrigin(HM.p0); bot.SetVelocity(Vector(0, 0, 0))
		HM.stage = 95; HM.until = t + 1.0; break
	case 95:
		local e = null
		while ((e = Entities.FindByClassname(e, "prop_portal")) != null) if ((e.GetOrigin() - HM.B).Length() < 40) HM.pb = e
		HM.goal <- HM.B + HM.pb.GetLeftVector() * 130
		SoloLog("hm path goal " + SoloVecStr(HM.goal) + " B " + HMVec(HM.pb))
		HM.stage = 97; break
	case 97:
		SoloBotCommandGoTo(HM.goal)
		HM.stage = 98; HM.until = t + 1.0; HM.deadline <- t + 12.0; break
	case 98:
		if ((SoloPath.search != null || SoloBot.move != null) && t < HM.deadline) return
		local o = bot.GetOrigin()
		SoloTest(SoloFlat(o - HM.goal).Length() < 30 && fabs(o.z - HM.goal.z) < 8, "hop_path_through_floor_pair", SoloVecStr(o - HM.goal))
		HM.stage = 96; break
	case 96:
		SoloTest(true, "hop_measure_done", "")
		SoloServerCmdDelayed("quit", 0.3); HM.stage = 100; break
	}
}
Solo.tickFns.append(HMStep)

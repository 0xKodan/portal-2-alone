// mp_coop_tbeam_redirect (player reports): the level beam out of the wall portal at (-544 896 448) runs through a round
// hole in a wall at x~124 over a pit; the exit floor (z 384) is on the far side. A move ping onto that floor while the
// bot is held up at the hole: it must not step out over the pit (it fell to its death twice), and should get through.
//  case 0: ridden up to the hole on the axis
//  case 1: pinned at the rim 61u off the axis (the reports: it had dropped into the beam from a beam above)
::FR <- { stage = 0, until = 0.0, logT = 0.0, case_ = 0 }
::FR_CASES <- [
	{ start = Vector(-300, 896, 412), ping = Vector(495.8, 748.2, 400.0) },
	{ start = Vector(101.5, 835, 412), ping = Vector(470.6, 722.1, 400.0) },
]
::FRStep <- function(t) {
	if (FR.stage == 100) return
	if (Time() > 160) { SoloTest(false, "funnel_rim_watchdog", "case " + FR.case_ + " stage " + FR.stage + " " + SoloVecStr(Solo.bot.GetOrigin())); FR.stage = 100; SoloServerCmd("quit"); return }
	if (t < FR.until || (FR.stage == 0 && !SoloSettled())) return
	local bot = Solo.bot, o = bot.GetOrigin(), cs = FR_CASES[FR.case_], name = "funnel_rim" + FR.case_
	if (FR.stage >= 2 && t - FR.logT > 0.25) {
		FR.logT = t
		SoloLog(format("frim%d t=%.2f o %s v %s in %d hold %d", FR.case_, t, SoloVecStr(o), SoloVecStr(bot.GetVelocity()),
			SoloFunnelInside(bot) != null ? 1 : 0, SoloFunnelHolding(bot) != null ? 1 : 0))
	}
	if (FR.stage == 0) {
		SoloServerCmd("stopvideos")
		SoloServerCmd("portal_place 1 0 352 -416 734 90 0 0")
		SoloServerCmd("portal_place 1 1 -544 896 448 0 0 0")
		Solo.human.SetOrigin(Vector(299, 602, 384))
		FR.until = t + 2.0; FR.stage = 1; return
	}
	if (FR.stage == 1) {
		SoloBotStop()
		bot.SetOrigin(cs.start); bot.SetVelocity(Vector(0, 0, 0))
		FR.t0 <- t; FR.until = t + 0.5; FR.stage = 2; return
	}
	if (FR.stage == 2) {   // up to the hole (held up there)
		local v = bot.GetVelocity()
		if (!(o.x > 60 && v.x < 20) && o.x < 140 && t - FR.t0 < 12.0) return
		SoloLog("frim: at the hole " + SoloVecStr(o))
		SoloServerCmd("jpeg frim" + FR.case_ + "_hole 85")
		SoloRadialDispatch({ cmd = "move_here", ent = -1, value = 0.0, pos = cs.ping, normal = Vector(0, 0, 1) })
		FR.t1 <- t; FR.stage = 3; return
	}
	local next = function() {
		if (FR.case_ + 1 < FR_CASES.len()) { FR.case_++; FR.stage = 1; FR.until = Time() + 0.5 }
		else { SoloServerCmdDelayed("quit", 0.5); FR.stage = 100 }
	}
	if (o.z < 340) { SoloTest(false, name + "_no_fall", "fell at " + SoloVecStr(o)); SoloServerCmd("jpeg frim" + FR.case_ + "_fell 85"); SoloServerCmdDelayed("quit", 0.5); FR.stage = 100; return }
	local there = SoloBot.move == null && o.z > 380 && o.z < 416 && SoloFlat(o - cs.ping).Length() < 64
	if (there) { SoloTest(true, name + "_no_fall", "on the exit floor " + SoloVecStr(o)); SoloTest(true, name + "_through", ""); next(); return }
	if ((SoloBot.move == null && t - FR.t1 > 1.0) || t - FR.t1 > 30.0) {
		SoloServerCmd("jpeg frim" + FR.case_ + "_end 85")
		SoloTest(true, name + "_no_fall", "alive at " + SoloVecStr(o))
		SoloTest(false, name + "_through", "move ended at " + SoloVecStr(o))
		next()
	}
}
Solo.tickFns.append(FRStep)

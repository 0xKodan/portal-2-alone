// mp_coop_tbeam_redirect (player report): the level beam out of the wall portal at (-544 896 448) runs through a round
// hole in a wall at x~124 over a pit; the exit floor (z 384) is on the far side. Ride the beam up to the hole, then a
// move ping onto that floor: the bot must not step out over the pit (it fell to its death), and should get through.
::FR <- { stage = 0, until = 0.0, logT = 0.0 }
::FRStep <- function(t) {
	if (FR.stage == 100) return
	if (Time() > 120) { SoloTest(false, "funnel_rim_watchdog", "stage " + FR.stage + " " + SoloVecStr(Solo.bot.GetOrigin())); FR.stage = 100; SoloServerCmd("quit"); return }
	if (t < FR.until || (FR.stage == 0 && !SoloSettled())) return
	local bot = Solo.bot, o = bot.GetOrigin()
	if (FR.stage >= 2 && t - FR.logT > 0.25) {
		FR.logT = t
		SoloLog(format("frim t=%.2f o %s v %s in %d hold %d", t, SoloVecStr(o), SoloVecStr(bot.GetVelocity()),
			SoloFunnelInside(bot) != null ? 1 : 0, SoloFunnelHolding(bot) != null ? 1 : 0))
	}
	if (FR.stage == 0) {
		SoloServerCmd("stopvideos")
		SoloServerCmd("portal_place 1 0 352 -416 734 90 0 0")
		SoloServerCmd("portal_place 1 1 -544 896 448 0 0 0")
		Solo.human.SetOrigin(Vector(162, 663, 400))
		FR.until = t + 2.0; FR.stage = 1; return
	}
	if (FR.stage == 1) {
		bot.SetOrigin(Vector(-300, 896, 412)); bot.SetVelocity(Vector(0, 0, 0))
		FR.t0 <- t; FR.until = t + 0.5; FR.stage = 2; return
	}
	if (FR.stage == 2) {   // ride up to the hole (held up there, or through it)
		local v = bot.GetVelocity()
		if (!(o.x > 60 && v.x < 20) && o.x < 140 && t - FR.t0 < 12.0) return
		SoloLog("frim: at the hole " + SoloVecStr(o))
		SoloServerCmd("jpeg frim_hole 85")
		SoloRadialDispatch({ cmd = "move_here", ent = -1, value = 0.0, pos = Vector(561.5, 797.0, 384.0), normal = Vector(0, 0, 1) })
		FR.t1 <- t; FR.stage = 3; return
	}
	// judge
	if (o.z < 340) { SoloTest(false, "funnel_rim_no_fall", "fell at " + SoloVecStr(o)); SoloServerCmd("jpeg frim_fell 85"); SoloServerCmdDelayed("quit", 0.5); FR.stage = 100; return }
	local there = SoloBot.move == null && o.z > 380 && o.z < 400 && SoloFlat(o - Vector(561.5, 797, 384)).Length() < 64
	if (there) { SoloTest(true, "funnel_rim_no_fall", "on the exit floor " + SoloVecStr(o)); SoloTest(true, "funnel_rim_through", ""); SoloServerCmdDelayed("quit", 0.5); FR.stage = 100; return }
	if ((SoloBot.move == null && t - FR.t1 > 1.0) || t - FR.t1 > 30.0) {
		SoloServerCmd("jpeg frim_end 85")
		SoloTest(true, "funnel_rim_no_fall", "alive at " + SoloVecStr(o))
		SoloTest(false, "funnel_rim_through", "move ended at " + SoloVecStr(o))
		SoloServerCmdDelayed("quit", 0.5); FR.stage = 100
	}
}
Solo.tickFns.append(FRStep)

// mp_coop_race_2: the bot on either button ledge (glass panels stick out 30u past the ledge edges), move ping on its
// exit tube: it must get down on the FIRST try - no "can't get off the ledge" re-plan (user report: it got caught on
// the glass and only came down after waiting).
::RD <- { stage = 0, until = 0.0, t0 = 0.0, lift = null, si = 0, stuck = 0,
	starts = [Vector(700, -200, 204), Vector(672, -230, 204), Vector(700, -556, 204), Vector(672, -530, 204)] }
if (!("SoloLogOrigRD" in getroottable())) ::SoloLogOrigRD <- SoloLog
::SoloLog <- function(m) {
	if (m.find("can't get off the ledge") != null) RD.stuck++
	SoloLogOrigRD(m)
}
::RDStep <- function(t) {
	if (!SoloSettled() || t < RD.until) return
	if (RD.stage < 100 && Time() > 280) { SoloTest(false, "race2_drop_watchdog", "stage " + RD.stage); SoloServerCmd("quit"); RD.stage = 100; return }
	switch (RD.stage) {
	case 0:
		EntFire("@exit_door", "Open")   // the chamber is solved by then
		local tr = SoloTrace(Vector(624, -235, 230), Vector(624, -280, 230), Solo.bot)
		SoloLog("glass trace hit " + tr.hit + " at " + SoloVecStr(tr.pos))
		RD.stage = 1; break
	case 1:
		SoloBotStop()
		SoloPath.blocked.clear()
		Solo.bot.SetOrigin(RD.starts[RD.si]); Solo.bot.SetVelocity(Vector(0, 0, 0))
		RD.stuck = 0
		RD.stage = 2; RD.until = t + 1.5; break
	case 2:
		local want = SoloPlayerColor(Solo.bot)
		foreach (l in SoloExitLifts()) if (l.color == want) RD.lift = l
		RD.t0 = t
		SoloBotCommandMove(Vector(1442, -388, -134), RD.lift.floor + Vector(0, 100, 0))
		RD.stage = 3; RD.until = t + 0.5; break
	case 3:
		local down = Solo.bot.GetOrigin().z < 100
		if (!down && RD.stuck == 0 && t < RD.t0 + 25) return
		SoloTest(down && RD.stuck == 0, "race2_drop_first_try_" + RD.si, "start " + SoloVecStr(RD.starts[RD.si]) + " stuck " + RD.stuck + " bot " + SoloVecStr(Solo.bot.GetOrigin()) + " after " + (t - RD.t0) + " s")
		RD.si++
		RD.stage = RD.si < RD.starts.len() ? 1 : 30; break
	case 30: SoloServerCmd("quit"); RD.stage = 100; break
	}
}
Solo.tickFns.append(RDStep)

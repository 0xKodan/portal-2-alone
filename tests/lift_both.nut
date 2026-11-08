// Human already standing in its tube (end-of-level sequence starts when the bot gets in). After walking into its exit tube the bot stops (no walking into the tube wall, no jumping)
// and looks toward the partner's tube.
::L <- { stage = 0, until = 0.0, lift = null, other = null, stuck = 0, pos = null, tIn = 0.0, maxV = 0.0 }
::LW <- function(t, s) { L.until = t + s; L.stage++ }
if (!("SoloLogOrig" in getroottable())) ::SoloLogOrig <- SoloLog
::SoloLog <- function(m) { if (m.find("stuck") != null) L.stuck++; SoloLogOrig(m) }
::LStep <- function(t) {
	if (!SoloSettled() && L.stage < 2) return
	if (t < L.until) return
	if (L.stage < 100 && Time() > 120) { SoloTest(false, "lift_still_watchdog", "stage " + L.stage); SoloServerCmd("quit"); L.stage = 100; return }
	switch (L.stage) {
	case 0:
		local want = SoloPlayerColor(Solo.bot)
		foreach (l in SoloExitLifts()) { if (l.color == want) L.lift = l; else L.other = l }
		local appr = SoloExitApproach(L.lift)
		local out = SoloNorm(SoloFlat(appr - L.lift.floor))
		local st = SoloFindFloor(appr.x + out.x * 120, appr.y + out.y * 120, appr.z + 32, appr.z - 64)
		Solo.bot.SetOrigin((st ? st : appr) + Vector(0, 0, 4)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		Solo.human.SetOrigin(L.other.floor + Vector(0, 0, 2)); Solo.human.SetVelocity(Vector(0, 0, 0))
		LW(t, 1.0); break
	case 1:
		SoloBotCommandMove(L.lift.floor, L.lift.floor)   // exit-lift move ping
		L.stuck = 0
		LW(t, 0.5); break
	case 2:
		if (!SoloInLift(L.lift, Solo.bot)) { if (t > L.until + 20) { SoloTest(false, "lift_still_entered", "bot " + SoloVecStr(Solo.bot.GetOrigin()) + " lift " + SoloVecStr(L.lift.mins) + " .. " + SoloVecStr(L.lift.maxs) + " move " + (SoloBot.move != null) + " search " + (SoloPath.search != null)); L.stage = 30 }; return }
		L.tIn = t; L.pos = Solo.bot.GetOrigin()
		LW(t, 0.6); break
	case 3:   // watch 2.5 s: no more pushing / jumping (the tube may carry the bot away, so no position check)
		if (t < L.tIn + 2.5) return
		SoloTest(L.stuck == 0 && SoloBot.move == null, "lift_both_no_rubbing", "stuck logs " + L.stuck + " move " + (SoloBot.move != null))
		LW(t, 0.2); break
	case 4: L.stage = 30; break
	case 30: SoloServerCmd("quit"); L.stage = 100; break
	}
}
Solo.tickFns.append(LStep)

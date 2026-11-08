// mp_coop_doors: after walking into its exit tube the bot stops (no walking into the tube wall, no jumping)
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
		LW(t, 1.0); break
	case 1:
		SoloBotCommandGoTo(L.lift.floor)   // plain walk (not recognised as an exit-lift command) must stop inside too
		L.stuck = 0
		LW(t, 0.5); break
	case 2:
		if (!SoloInLift(L.lift, Solo.bot)) { if (t > L.until + 20) { SoloTest(false, "lift_still_entered", "bot " + SoloVecStr(Solo.bot.GetOrigin()) + " lift " + SoloVecStr(L.lift.mins) + " .. " + SoloVecStr(L.lift.maxs) + " move " + (SoloBot.move != null) + " search " + (SoloPath.search != null)); L.stage = 30 }; return }
		L.tIn = t; L.pos = Solo.bot.GetOrigin()
		LW(t, 0.6); break
	case 3:   // watch for 3 s
		local v = Solo.bot.GetVelocity().Length()
		if (t > L.tIn + 0.8 && v > L.maxV) L.maxV = v
		if (t < L.tIn + 3.5) return
		local moved = (Solo.bot.GetOrigin() - L.pos).Length()
		SoloTest(SoloInLift(L.lift, Solo.bot) && L.stuck == 0 && L.maxV < 30 && moved < 24, "lift_still_stops_inside",
			"stuck logs " + L.stuck + " max speed " + L.maxV + " moved " + moved)
		local fwd = SoloEyeDir("bot"), to = SoloNorm(SoloFlat(L.other.floor - Solo.bot.GetOrigin()))
		local dot = SoloDot(SoloNorm(SoloFlat(fwd)), to)
		SoloTest(dot > 0.8, "lift_still_faces_partner_tube", "dot " + dot)
		SoloServerCmd("screenshot")
		LW(t, 1.0); break
	case 4: L.stage = 30; break
	case 30: SoloServerCmd("quit"); L.stage = 100; break
	}
}
Solo.tickFns.append(LStep)

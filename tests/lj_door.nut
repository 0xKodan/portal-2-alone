// mp_coop_paint_longjump_intro chamber_exit_a door (test_chamber_door.mdl at -992 -1496 384): the bot must walk
// through the open door without catching on the frame posts. Logs why each crossing segment is (not) clear.
::LD <- { stage = 0, until = 0.0, stuck = 0, t0 = 0.0, runs = 0 }
::LDW <- function(t, s) { LD.until = t + s; LD.stage++ }
::SoloLogOrig <- SoloLog
::SoloLog <- function(s) { if (s.find("stuck") != null) LD.stuck++; SoloLogOrig(s) }
::LDRuns <- [
	[Vector(-940, -1580, 384), Vector(-1070, -1520, 384)],
	[Vector(-1070, -1520, 384), Vector(-900, -1560, 384)],
	[Vector(-930, -1700, 384), Vector(-1110, -1480, 384)],
]
::LDDiag <- function(y) {
	for (local x = -948.0; x > -1050.0; x -= 24.0) {
		local a = SoloFindFloor(x, y, 400, 370), b = SoloFindFloor(x - 24, y, 400, 370)
		if (a == null || b == null) { SoloLog(format("diag y %.0f x %.0f: floor %s %s", y, x, a == null ? "none" : "ok", b == null ? "none" : "ok")); continue }
		local zk = a.z + SOLO_KNEE
		local w = SoloTrace(Vector(a.x, a.y, zk), Vector(b.x, b.y, zk), SoloIgnore()).hit
		local o = SoloSegmentBlocked(Vector(a.x, a.y, zk), Vector(b.x, b.y, zk))
		local es = SoloSegmentInEntSolid(Vector(a.x, a.y, zk), Vector(b.x, b.y, zk), SOLO_HALF - 2)
		SoloLog(format("diag y %.0f x %.0f->%.0f: clear %s world %s obst %s entsolid %s hazard %s %s", y, x, x - 24,
			SoloClearBetween(a, b, 0) ? "Y" : "N", w ? "HIT" : "-", o ? "HIT" : "-", es ? "HIT" : "-",
			SoloInHazard(a) ? "A" : "-", SoloInHazard(b) ? "B" : "-"))
	}
}
::LDStep <- function(t) {
	if (LD.stage < 100 && Time() > 170) { SoloTest(false, "lj_door_watchdog", "stage " + LD.stage); SoloServerCmd("quit"); LD.stage = 100; return }
	if (!SoloSettled() || t < LD.until) return
	switch (LD.stage) {
	case 0:
		// shut first: the way must be blocked (no path, and no walking into the panels)
		if (!("shut" in LD)) {
			LD.shut <- 1
			Solo.bot.SetOrigin(Vector(-930, -1508, 384)); Solo.bot.SetVelocity(Vector(0, 0, 0)); Solo.human.SetOrigin(Vector(-877, -1415, 384))
			LD.until = t + 0.6; return
		}
		if (LD.shut == 1) {
			LD.shut = 2; LD.stuck = 0; LD.t0 = t
			SoloBotCommandGoTo(Vector(-1070, -1508, 384))
			LD.until = t + 0.5; return
		}
		if (LD.shut == 2) {
			// shut: walk up to it and wait there (no walking into the panels)
			if (t < LD.t0 + 5) return
			local o = Solo.bot.GetOrigin()
			SoloTest(LD.stuck == 0 && o.x > -965 && SoloBot.doorWait != null, "lj_door_shut",
				format("stuck %d end %s waiting %s", LD.stuck, SoloVecStr(o), SoloBot.doorWait != null ? "yes" : "no"))
			LD.shut = 3; LD.t0 = t
			EntFire("chamber_exit_a-door_open", "Trigger")
			return
		}
		if (LD.shut == 3) {
			// it opens: the waiting bot goes through on its own
			local o = Solo.bot.GetOrigin(), d = SoloFlat(o - Vector(-1070, -1508, 384)).Length()
			if (d > 40 && t < LD.t0 + 12) return
			SoloTest(d <= 40 && LD.stuck == 0, "lj_door_wait_then_go", format("dist %.0f stuck %d time %.1f", d, LD.stuck, t - LD.t0))
			LD.shut = 4
			SoloBotStop()
			LD.opened <- true
		}
		local e = null
		while ((e = Entities.FindByModel(e, "models/props_underground/test_chamber_door.mdl")) != null)
			SoloLog("door prop " + e + " org " + SoloVecStr(e.GetOrigin()) + " f " + SoloVecStr(e.GetForwardVector()) + " l " + SoloVecStr(e.GetLeftVector()))
		SoloRefreshObstacles()
		SoloLog("obstacles " + SoloPath.obstacles.len())
		foreach (b in SoloPath.obstacles) SoloLog("  box lo " + SoloVecStr(b.lo) + " hi " + SoloVecStr(b.hi))
		foreach (y in [-1508.0, -1496.0, -1484.0]) LDDiag(y)
		SoloServerCmd("jpeg lj_door_open 85")
		LD.stage = 1; break
	case 1:
		local r = LDRuns[LD.runs]
		Solo.bot.SetOrigin(r[0]); Solo.bot.SetVelocity(Vector(0, 0, 0)); Solo.human.SetOrigin(Vector(-877, -1415, 384))
		LDW(t, 0.6); break
	case 2:
		LD.stuck = 0; LD.t0 = t
		SoloBotCommandGoTo(LDRuns[LD.runs][1])
		LDW(t, 0.5); break
	case 3:
		if ((SoloPath.search != null || SoloBot.move != null) && t < LD.t0 + 20) return
		local r = LDRuns[LD.runs], o = Solo.bot.GetOrigin(), d = SoloFlat(o - r[1]).Length()
		SoloTest(d < 40 && LD.stuck == 0, "lj_door_run_" + LD.runs, format("dist %.0f stuck %d end %s time %.1f", d, LD.stuck, SoloVecStr(o), t - LD.t0))
		LD.runs++
		if (LD.runs < LDRuns.len()) { LD.stage = 1; LD.until = t + 0.3 } else LD.stage = 30
		break
	case 30: SoloServerCmd("quit"); LD.stage = 100; break
	}
}
Solo.tickFns.append(LDStep)

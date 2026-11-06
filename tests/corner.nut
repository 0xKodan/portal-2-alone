// Corner turning: the user's laser_crusher move that scraped a wall corner and got stuck at (2096,-621).
// The bot must reach the ping without any stuck / scrape event.
::E <- { stage = 0, until = 0.0, stuck = 0, t0 = 0.0, runs = 0 }
::EW <- function(t, s) { E.until = t + s; E.stage++ }
::SoloLogOrig <- SoloLog
::SoloLog <- function(s) { if (s.find("stuck") != null) E.stuck++; SoloLogOrig(s) }
::ERuns <- [
	[Vector(2080, -288, 0), Vector(2918.5, -753.5, 0)],
	[Vector(2918.5, -753.5, 0), Vector(2080, -288, 0)],
]
::EStep <- function(t) {
	if (!SoloSettled() || t < E.until) return
	if (E.stage < 100 && Time() > 150) { SoloTest(false, "corner_watchdog", "stage " + E.stage); SoloServerCmd("quit"); E.stage = 100; return }
	switch (E.stage) {
	case 0:
		if (!("opened" in E)) {   // the crushers start closed (down): open them like the laser puzzle does
			E.opened <- true
			EntFire("crasher1", "Open"); EntFire("crasher2", "Open")
			E.until = t + 9.0; return
		}
		local r = ERuns[E.runs]
		Solo.bot.SetOrigin(r[0]); Solo.bot.SetVelocity(Vector(0, 0, 0)); Solo.human.SetOrigin(Vector(2300, -500, 0))
		EW(t, 0.6); break
	case 1:
		E.stuck = 0; E.t0 = t
		local r = ERuns[E.runs]
		SoloBotCommandMove(r[1], r[1])
		EW(t, 0.5); break
	case 2:
		if ((SoloPath.search != null || SoloBot.move != null) && t < E.t0 + 25) return
		local r = ERuns[E.runs], o = Solo.bot.GetOrigin(), d = SoloFlat(o - r[1]).Length()
		SoloTest(d < 40 && E.stuck == 0, "corner_run_" + E.runs, format("dist %.0f stuck events %d time %.1f", d, E.stuck, t - E.t0))
		E.runs++
		if (E.runs < ERuns.len()) { E.stage = 0; E.until = t + 0.3 } else E.stage = 30
		break
	case 30: SoloServerCmd("quit"); E.stage = 100; break
	}
}
Solo.tickFns.append(EStep)

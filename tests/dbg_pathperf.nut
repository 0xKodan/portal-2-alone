// Hub path search cost: for several per-tick budgets, run the same long search and record its duration and the
// worst frame time (FrameTime()) while it runs, against the idle frame time.
::P <- { stage = 0, until = 0.0, budgets = [6, 12, 20, 32], bi = 0, maxFt = 0.0, sumFt = 0.0, n = 0, t0 = 0.0, from = null, to = null }
::PStep <- function(t) {
	local ft = FrameTime()
	if (P.stage == 2 || P.stage == 4) { if (ft > P.maxFt) P.maxFt = ft; P.sumFt += ft; P.n++ }
	if (!SoloSettled() || t < P.until) return
	switch (P.stage) {
	case 0:
		P.from = SoloFindFloor(3970, 3415, -480, -540); P.to = SoloFindFloor(5120, 4300, -480, -560)
		Solo.bot.SetOrigin(P.from + Vector(0, 0, 4)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		P.stage = 1; P.until = t + 1.0; P.maxFt = 0.0; P.sumFt = 0.0; P.n = 0; break
	case 1:   // idle frame times for 2 s
		SoloServerCmd("cmd1 solo_perf_begin")
		P.stage = 4; P.until = t + 2.0; break
	case 4:
		SoloLog("perf idle:"); SoloServerCmd("cmd1 solo_perf_end")
		P.stage = 5; break
	case 5:
		if (P.bi >= P.budgets.len()) { SoloServerCmd("quit"); P.stage = 9; break }
		SoloPath.budget = P.budgets[P.bi]
		P.maxFt = 0.0; P.sumFt = 0.0; P.n = 0; P.t0 = t
		SoloServerCmd("cmd1 solo_perf_begin")
		SoloPathStart(P.from, P.to, function(path, partial) {}, null)
		P.stage = 2; break
	case 2:
		if (SoloPath.search != null && t < P.t0 + 40) return
		SoloLog(format("perf budget %d: search %.2f s", P.budgets[P.bi], t - P.t0)); SoloServerCmd("cmd1 solo_perf_end")
		P.bi++; P.stage = 5; P.until = t + 1.0; break
	}
}
Solo.tickFns.append(PStep)

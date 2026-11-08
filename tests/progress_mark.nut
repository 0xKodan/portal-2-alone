// Finishing a chamber records it: both players into the exit tubes on mp_coop_doors -> on the next map the stored
// progress has course 1 level 1 (bit 0 of mask 0). test.ps1 restores the real progress file afterwards.
::M <- { stage = 0, until = 0.0 }
::MStep <- function(t) {
	if (t < M.until) return
	if (M.stage < 100 && Time() > 120) { SoloTest(false, "mark_watchdog", "stage " + M.stage + " on " + GetMapName()); SoloServerCmd("quit"); M.stage = 100; return }
	if (GetMapName() != "mp_coop_doors") {
		if (M.stage == 0 && SoloProgress.loaded) {
			SoloTest((SoloProgress.masks[0] & 1) != 0, "mark_doors_recorded", GetMapName() + " progress [" + SoloProgressString() + "]")
			M.stage = 100; SoloServerCmdDelayed("quit", 1.0)
		}
		return
	}
	switch (M.stage) {
	case 0:
		if (!SoloProgress.loaded || !SoloSettled()) return
		// start from "nothing done" so the bit must come from this run
		SoloProgress.masks[0] = SoloProgress.masks[0] & ~1
		SoloProgressSave()
		local n = 0
		foreach (l in SoloExitLifts()) foreach (p in [Solo.human, Solo.bot]) {
			if (SoloPlayerColor(p) != l.color) continue
			p.SetOrigin(l.floor + Vector(0, 0, 2)); p.SetVelocity(Vector(0, 0, 0)); n++
		}
		SoloTest(n == 2, "mark_tubes", "placed " + n)
		M.stage = 1; M.until = t + 40.0; break
	case 1:
		SoloTest(false, "mark_transition", "still on mp_coop_doors")
		M.stage = 100; SoloServerCmd("quit"); break
	}
}
Solo.tickFns.append(MStep)

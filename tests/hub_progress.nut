// Hub course locks: the plugin answers with the stored progress, the overridden natives follow it, and the
// course-1 screen room selects the first unfinished level. Leaves the stored progress as it was.
::Q <- { stage = 0, until = 0.0, orig = null }
::QW <- function(t, s) { Q.until = t + s; Q.stage++ }
::QStep <- function(t) {
	if (t < Q.until) return
	if (Q.stage < 100 && Time() > 150) { SoloTest(false, "progress_watchdog", "stage " + Q.stage); SoloServerCmd("quit"); Q.stage = 100; return }
	switch (Q.stage) {
	case 0:
		if ((!SoloProgress.loaded && !SoloProgress.failed) || !SoloSettled()) return
		SoloTest(SoloProgress.active, "progress_active_in_splitscreen", "active " + SoloProgress.active)
		SoloTest(SoloProgress.loaded, "progress_loaded_from_plugin", "[" + SoloProgressString() + "] tries " + SoloProgress.tries)
		if (!SoloProgress.loaded) { Q.stage = 30; break }
		Q.orig = clone SoloProgress.masks
		SoloProgress.masks = [63, 0, 0, 0, 0, 0]
		SoloTest(GetHighestActiveBranch() == 2 && IsBranchComplete(0) && !IsBranchComplete(1) && IsLevelComplete(0, 5) && !IsLevelComplete(1, 0),
			"progress_course1_done", "highest " + GetHighestActiveBranch())
		SoloProgress.masks = [7, 0, 0, 0, 0, 0]
		SoloTest(GetHighestActiveBranch() == 1 && !IsBranchComplete(0) && SoloFirstOpenLevel(0) == 3, "progress_course1_partial",
			"highest " + GetHighestActiveBranch() + " first open " + SoloFirstOpenLevel(0))
		local e = Entities.FindByName(null, "track1-transition_script")
		EntFireByHandle(e, "RunScriptCode", "SetLocalBranchNumber(1)", 0, null, null)
		QW(t, 1.5); break
	case 1:
		local idx = -1
		try { idx = GetCoopBranchLevelIndex(1) } catch (ex) {}
		SoloTest(idx == 4, "progress_selects_first_open_level", "level index " + idx + " (want 4 = rat_maze)")
		// save/load round trip with the original data
		SoloProgress.masks = Q.orig
		SoloProgressSave()
		SoloProgress.masks = [1, 1, 1, 1, 1, 1]
		SoloServerCmdDelayed("cmd1 solo_progress_get", 0.3)
		QW(t, 1.5); break
	case 2:
		local s = SoloProgressString(), want = ""
		foreach (i, m in Q.orig) want += (i ? " " : "") + m
		SoloTest(s == want, "progress_roundtrip", "got [" + s + "] want [" + want + "]")
		Q.stage = 30; break
	case 30: SoloServerCmd("quit"); Q.stage = 100; break
	}
}
Solo.tickFns.append(QStep)

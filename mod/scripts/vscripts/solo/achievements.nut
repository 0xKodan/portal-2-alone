// Steam achievements (Options > Play Solo > achievements, off by default).
// On: the plugin keeps sv_cheats 0, so the game's own co-op achievements unlock as in online co-op (the mod's cheat
// commands go through the plugin's solo_do: main.nut SoloCheatWrap). Two need a second Steam account online, so
// solo play has its own rule for them, unlocked here through the game's own path (RecordAchievementEvent sends
// "write_awards" to the player's client; refused while sv_cheats is on or has been on since the map load):
//   ACH.TEACHER         (포털 박사): with courses 1-5 finished, enter calibration again (a new run), finish it and
//                       reach the hub
//   ACH.SPREAD_THE_LOVE (가까운 친구 목록): hug the partner in three runs; the hug counts in a run once that run has
//                       finished course 3 (its last map, mp_coop_wall_5, is where the hug is earned)
// Only achievements reach Steam: the gestures and the game's own co-op progress stay unwritten (plugin AchCheckHook).
// The state lives in the progress file's achievement word (SoloProgress.ach), which a new run does not clear.

::SOLO_ACH_TEACHER_PENDING <- 1      // calibration finished in a new run that started with courses 1-5 finished: unlock on reaching the hub
::SOLO_ACH_HUG_THIS_RUN <- 2         // this run's hug already counted
::SOLO_ACH_TEACHER_ELIGIBLE <- 4     // the new run started (calibration entered) with courses 1-5 finished: PENDING once calibration is finished
::SOLO_ACH_HUG_SHIFT <- 4            // bits 4..7: runs with a hug
::SOLO_ACH_HUG_RUNS <- 3

::SoloAch <- { on = false, wereOn = false }

// the plugin, at map start and when the setting changes: on = achievements open (sv_cheats 0); wereOn = the mod had
// sv_cheats on earlier in this session. That does not matter: the game reads sv_cheats again at each map load, so a
// change made in a map counts from the next load (a single-player save loaded with sv_cheats 0 unlocks as well)
::SoloAchMode <- function(on, wereOn) {
	SoloAch.on = on != 0
	SoloAch.wereOn = wereOn != 0
	SoloLog("achievements: " + (SoloAch.on ? "on" : "off") + (SoloAch.on && SoloAch.wereOn ? " (from the next map load)" : ""))
}

::SoloAchUnlock <- function(name) {
	if (!SoloAch.on || Solo.human == null || !Solo.human.IsValid()) return
	SoloLog("achievement: " + name)
	RecordAchievementEvent(name, Solo.human.entindex())
}

::SoloAchHugRuns <- function() { return (SoloProgress.ach >> SOLO_ACH_HUG_SHIFT) & 15 }

// entering calibration (progress.nut SoloProgressNewRun), before the course progress is cleared
// (the teacher only becomes eligible here: leaving calibration unfinished for the hub must not unlock it)
::SoloAchRunReset <- function() {
	local a = SoloProgress.ach & ~(SOLO_ACH_TEACHER_PENDING | SOLO_ACH_HUG_THIS_RUN | SOLO_ACH_TEACHER_ELIGIBLE)
	if (SoloHighestBranch() >= 6) a = a | SOLO_ACH_TEACHER_ELIGIBLE
	SoloProgress.ach = a
	SoloLog("achievements: new run (teacher eligible " + ((a & SOLO_ACH_TEACHER_ELIGIBLE) != 0) + ", hug runs " + SoloAchHugRuns() + ")")
}

// MarkMapComplete("mp_coop_start"): calibration finished - an eligible teacher unlocks on reaching the hub
::SoloAchCalibDone <- function() {
	if ((SoloProgress.ach & SOLO_ACH_TEACHER_ELIGIBLE) == 0) return
	SoloProgress.ach = (SoloProgress.ach & ~SOLO_ACH_TEACHER_ELIGIBLE) | SOLO_ACH_TEACHER_PENDING
	SoloProgressSave()
	SoloLog("achievements: calibration finished - teacher pending")
}

// a hug the human started (gesture.nut SoloOnTaunt)
::SoloAchHug <- function() {
	if (!SoloProgressUsable() || !SoloLevelDone(2, SOLO_BRANCH_MAPS[2].len() - 1)) return
	if ((SoloProgress.ach & SOLO_ACH_HUG_THIS_RUN) == 0) {
		local runs = SoloAchHugRuns() + 1
		if (runs > 15) runs = 15
		SoloProgress.ach = (SoloProgress.ach & ~(15 << SOLO_ACH_HUG_SHIFT)) | (runs << SOLO_ACH_HUG_SHIFT) | SOLO_ACH_HUG_THIS_RUN
		SoloProgressSave()
		SoloLog("achievements: hug counted for this run (" + runs + "/" + SOLO_ACH_HUG_RUNS + ")")
	}
	if (SoloAchHugRuns() >= SOLO_ACH_HUG_RUNS) SoloAchUnlock("ACH.SPREAD_THE_LOVE")
}

// once the progress is in. Sent again on every visit while it holds: an unlock the game refused (cheats on) comes
// later, one already unlocked does nothing
::SoloAchCheck <- function() {
	if (!SoloProgressUsable()) return
	if ((SoloProgress.ach & SOLO_ACH_TEACHER_PENDING) != 0 && GetMapName().find("lobby") != null) SoloAchUnlock("ACH.TEACHER")
	if (SoloAchHugRuns() >= SOLO_ACH_HUG_RUNS) SoloAchUnlock("ACH.SPREAD_THE_LOVE")
}
SoloProgress.waiters.append(function() { SoloLater(2.0, function() { SoloAchCheck() }) })

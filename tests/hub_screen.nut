// mp_coop_lobby_3 with no progress: the course-1 room screen must show chamber 1 only (screenshot), the level
// select must sit on level 1 and refuse to go right.
::S <- { stage = 0, until = 0.0 }
::SW <- function(t, s) { S.until = t + s; S.stage++ }
::SStep <- function(t) {
	if (!SoloSettled() || t < S.until || !SoloProgress.loaded) return
	if (S.stage < 100 && Time() > 120) { SoloTest(false, "hub_screen_watchdog", "stage " + S.stage); SoloServerCmd("quit"); S.stage = 100; return }
	switch (S.stage) {
	case 0:
		local f = SoloFindFloor(5120, 4850, -300, -500)
		Solo.human.SetOrigin(f + Vector(20, -30, 4)); Solo.bot.SetOrigin(f + Vector(20, 30, 4))
		Solo.human.SetVelocity(Vector(0, 0, 0)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		local a = SoloVecAng(Vector(5020, 4864, -330) - (f + Vector(20, -30, 68)))
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		EntFire("track1-transition_script", "RunScriptCode", "SetLocalBranchNumber(1)")
		SW(t, 6.0); break
	case 1:
		local idx = GetCoopBranchLevelIndex(1)
		local s = ""
		for (local l = 0; l < 6; l++) s += IsLevelComplete(0, l) ? "1" : "0"
		SoloTest(idx == 1 && s == "000000", "hub_screen_level1", "selected " + idx + " complete " + s)
		SoloServerCmd("screenshot")
		EntFire("track1-transition_script", "RunScriptCode", "AddLevelSelect(1)")
		SW(t, 1.5); break
	case 2:
		SoloTest(GetCoopBranchLevelIndex(1) == 1, "hub_screen_right_blocked", "selected " + GetCoopBranchLevelIndex(1))
		SoloServerCmd("screenshot")
		SW(t, 1.0); break
	case 3: SoloServerCmd("quit"); S.stage = 100; break
	}
}
Solo.tickFns.append(SStep)

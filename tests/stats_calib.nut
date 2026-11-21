// mp_coop_start: the result sign in the last room (disassembly stations): a borrowed map sprite with the panel picture.
// One swap first (-> gold, the target is 2).
::SC <- { stage = 0, until = 0.0, cam = null }
::SCW <- function(t, s) { SC.until = t + s; SC.stage++ }
::SCStep <- function(t) {
	if (SC.cam != null && SC.stage < 100) { Solo.human.SetOrigin(SC.cam); Solo.human.SetVelocity(Vector(0, 0, 0)) }
	if (SC.stage < 100 && Time() > 150) { SoloTest(false, "stats_calib_watchdog", "stage " + SC.stage); SoloServerCmd("quit"); SC.stage = 100; return }
	// (settled only at the start: the camera holds the human in the air, which never counts as settled)
	if ((SC.stage == 0 && !SoloSettled()) || t < SC.until || SC.stage >= 100) return
	switch (SC.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("ss_force_primary_fullscreen 1"); SoloServerCmd("stopvideos")
		foreach (n in ["spr_bot_tube", "spr_gun_O", "spr_gun_B"]) EntFire(n, "Kill")   // (gone by then in a real run)
		SoloSwap(); SoloSwapCounted(); SCW(t, 2.0); break
	case 1:
		SoloTest(::SoloSwapCount == 1, "stats_calib_counted", "count " + ::SoloSwapCount)
		SoloTest(!SoloStatsState.shown, "stats_calib_not_yet", "")
		local f = SoloFindFloor(-9784, 3920, 200, -100)
		SC.cam = (f == null ? Vector(-9784, 3920, 70) : f) + Vector(0, 0, 2)
		Solo.bot.SetOrigin(SC.cam + Vector(-120, -40, 0))
		SCW(t, 3.0); break
	case 2:
		SoloServerCmd("stopvideos")
		SoloTest(SoloStatsState.shown, "stats_calib_shown", "spot " + SOLO_STATS_SPOTS.mp_coop_start.spot)
		local sp = SOLO_STATS_SPOTS.mp_coop_start.spot
		if (sp != null) { local a = SoloVecAng(sp - Solo.human.EyePosition()); SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1])) }
		SCW(t, 2.0); break
	case 3: SoloServerCmd("stopvideos"); SoloServerCmd("jpeg stats_calib 85"); SCW(t, 0.5); break
	case 4:   // closer
		local sp = SOLO_STATS_SPOTS.mp_coop_start.spot
		if (sp != null) { local f = SoloFindFloor(sp.x, sp.y - 130, sp.z, sp.z - 200); if (f != null) SC.cam = f + Vector(0, 0, 2) }
		SCW(t, 0.5); break
	case 5:
		local sp = SOLO_STATS_SPOTS.mp_coop_start.spot
		if (sp != null) { local a = SoloVecAng(sp - Solo.human.EyePosition()); SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1])) }
		SCW(t, 1.5); break
	case 6: SoloServerCmd("stopvideos"); SoloServerCmd("jpeg stats_calib_near 85"); SoloServerCmdDelayed("quit", 0.6); SC.stage = 100; break
	}
}
Solo.tickFns.append(SCStep)

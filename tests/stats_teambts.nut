// mp_coop_teambts (course 1 finale, no tube room): the result sign goes up right of the whiteboard by the windows.
// There is no entrance sign on this map: the sign is a movie display's screen of our own.
::ST <- { stage = 0, until = 0.0, cam = null }
::STW <- function(t, s) { ST.until = t + s; ST.stage++ }
::STAim <- function(pos) { local a = SoloVecAng(pos - Solo.human.EyePosition()); SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1])) }
::STStep <- function(t) {
	if (ST.cam != null && ST.stage < 100) { Solo.human.SetOrigin(ST.cam); Solo.human.SetVelocity(Vector(0, 0, 0)) }
	if (!SoloSettled() || t < ST.until || ST.stage >= 100) return
	if (Time() > 150) { SoloTest(false, "stats_teambts_watchdog", "stage " + ST.stage); SoloServerCmd("quit"); ST.stage = 100; return }
	local sp = SOLO_STATS_SPOTS.mp_coop_teambts
	switch (ST.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("ss_force_primary_fullscreen 1")
		local p = sp.spot + sp.facing * 200
		local f = SoloFindFloor(p.x, p.y, p.z + 40, p.z - 200)
		ST.cam = (f == null ? p : f) + Vector(0, 0, 2)
		STW(t, 1.0); break
	case 1:
		SoloTest(!SoloStatsState.shown, "stats_teambts_not_at_start", "")
		EntFire("disk_loaded_relay", "Trigger", "", 0, null)   // the disc goes in
		ST.until = t + 1.5; ST.stage = 50; break
	case 50:
		SoloTest(SoloStatsState.shown, "stats_teambts_shown", "")
		STAim(sp.spot); ST.until = t + 2.0; ST.stage = 2; break
	case 2:
		SoloTest(("SoloStatsScreen" in getroottable()) && ::SoloStatsScreen != null, "stats_teambts_screen", "" + (("SoloStatsScreen" in getroottable()) ? ::SoloStatsScreen : null))
		SoloServerCmd("jpeg stats_teambts 85"); STW(t, 0.5); break
	case 3:   // further back (the doorway)
		local p = sp.spot + sp.facing * 420
		local f = SoloFindFloor(p.x, p.y, p.z + 40, p.z - 200)
		if (f != null) ST.cam = f + Vector(0, 0, 2)
		STW(t, 0.5); break
	case 4: STAim(sp.spot); STW(t, 1.0); break
	case 5: SoloServerCmd("jpeg stats_teambts_far 85"); STW(t, 0.5); break
	case 6:   // the big screen after +8.55 s: radar 2 must play there (not blank)
		ST.cam = Vector(1106, -3030 - 260, 5640)
		local f = SoloFindFloor(ST.cam.x, ST.cam.y, ST.cam.z + 40, ST.cam.z - 200)
		if (f != null) ST.cam = f + Vector(0, 0, 2)
		STW(t, 0.5); break
	case 7: STAim(Vector(1106, -3030, 5689)); STW(t, 8.0); break
	case 8: SoloServerCmd("jpeg stats_teambts_bigscreen 85"); SoloServerCmdDelayed("quit", 0.6); ST.stage = 100; break
	}
}
Solo.tickFns.append(STStep)

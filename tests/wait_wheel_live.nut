// The wait wheel with real input (driven from outside: tools/wheel_drive.ps1 moves the mouse up onto the wait and
// rolls the wheel down twice while the menu is up). Stacking, the ping menu held open for 20 s, then let go: the
// stacked wait must have the wheel's seconds (3 - 2 = 1). Not for test.ps1 (-nomouse): see wheel_drive.ps1.
::WL <- { stage = 0, until = 0.0 }
::WLW <- function(t, s) { WL.until = t + s; WL.stage++ }
::WLStep <- function(t) {
	if (WL.stage < 100 && Time() > 150) { SoloTest(false, "wait_wheel_live_watchdog", "stage " + WL.stage); SoloServerCmd("quit"); WL.stage = 100; return }
	if ((WL.stage == 0 && !SoloSettled()) || t < WL.until || WL.stage >= 100) return
	switch (WL.stage) {
	case 0: SoloServerCmd("cmd1 god"); SoloServerCmd("stopvideos"); SoloServerCmd("ss_force_primary_fullscreen 1"); WLW(t, 1.0); break
	case 1: SoloCmd_Stack(); WLW(t, 1.0); break
	case 2: SoloServerCmd("cmd1 +mouse_menu"); WLW(t, 0.5); break
	case 3: printl("[SOLO-WHEEL-OPEN]"); SoloServerCmd("cmd1 solo_waitwheel"); WLW(t, 20.0); break
	case 4: SoloServerCmd("cmd1 solo_waitwheel"); SoloServerCmd("jpeg wait_wheel_live 90"); WLW(t, 0.3); break
	case 5: SoloServerCmd("cmd1 -mouse_menu"); WLW(t, 1.0); break
	case 6:
		local it = SoloStack.items
		local secs = it.len() > 0 && it[0].cmd == "countdown" ? SoloWaitSecs(it[0]) : -1
		SoloTest(secs == 1.0, "wait_wheel_live", it.len() + " item(s), first " + (it.len() > 0 ? it[0].cmd : "-") + " secs " + secs)
		SoloServerCmdDelayed("quit", 0.6); WL.stage = 100; break
	}
}
Solo.tickFns.append(WLStep)

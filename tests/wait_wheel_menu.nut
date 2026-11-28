// The wait wheel's "menu is up" check (plugin RadialMenuOpen): while stacking, the ping menu opened (+mouse_menu) and
// closed again; solo_waitwheel logs [SOLO-WHEEL] menu=.. open=.. each time (open=1 then open=0). mp_coop_doors.
::WW <- { stage = 0, until = 0.0 }
::WWW <- function(t, s) { WW.until = t + s; WW.stage++ }
::WWStep <- function(t) {
	if (WW.stage < 100 && Time() > 150) { SoloTest(false, "wait_wheel_watchdog", "stage " + WW.stage); SoloServerCmd("quit"); WW.stage = 100; return }
	if ((WW.stage == 0 && !SoloSettled()) || t < WW.until || WW.stage >= 100) return
	switch (WW.stage) {
	case 0: SoloServerCmd("cmd1 god"); SoloServerCmd("stopvideos"); SoloServerCmd("ss_force_primary_fullscreen 1"); WWW(t, 1.0); break
	case 1: SoloCmd_Stack(); WWW(t, 1.0); break
	case 2: SoloServerCmd("cmd1 +mouse_menu"); WWW(t, 1.0); break
	case 3: SoloServerCmd("cmd1 solo_waitwheel"); SoloServerCmd("cmd1 solo_vguidump 4"); SoloServerCmd("jpeg wait_wheel_open 90"); WWW(t, 0.5); break
	case 4: SoloServerCmd("cmd1 -mouse_menu"); WWW(t, 1.0); break
	case 5: SoloServerCmd("cmd1 solo_waitwheel"); WWW(t, 0.5); break
	case 6: SoloTest(true, "wait_wheel_menu_ran", "see [SOLO-WHEEL] lines"); SoloServerCmdDelayed("quit", 0.6); WW.stage = 100; break
	}
}
Solo.tickFns.append(WWStep)

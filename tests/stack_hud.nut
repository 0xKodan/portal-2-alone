// The action stack box (lower left, icons): screenshots while stacking (empty, four actions), during a countdown wait
// and while running. mp_coop_doors start room.
::SH <- { stage = 0, until = 0.0 }
::SHW <- function(t, s) { SH.until = t + s; SH.stage++ }
::SHSig <- function(cmd, pos) { SoloRadialDispatch({ cmd = cmd, ent = -1, value = 0.0, pos = pos, normal = Vector(0, 0, 1) }) }
::SHStep <- function(t) {
	if (SH.stage < 100 && Time() > 150) { SoloTest(false, "stack_hud_watchdog", "stage " + SH.stage); SoloServerCmd("quit"); SH.stage = 100; return }
	if ((SH.stage == 0 && !SoloSettled()) || t < SH.until || SH.stage >= 100) return
	local h = Solo.human.GetOrigin()
	switch (SH.stage) {
	case 0: SoloServerCmd("cmd1 god"); SoloServerCmd("stopvideos"); SoloServerCmd("ss_force_primary_fullscreen 1"); SHW(t, 1.0); break
	case 1: SHSig("countdown", h + Vector(100, 0, 0)); SHW(t, 1.0); break
	case 2:
		SoloTest(::SoloStackHudOK == true, "stack_hud_plugin", "" + ::SoloStackHudOK)
		SoloServerCmd("jpeg stack_hud_empty 90"); SHW(t, 0.5); break
	case 3:
		SHSig("move_here", h + Vector(80, 40, 0)); SHSig("countdown", h + Vector(100, 0, 0)); SHSig("portal_place_floor", h + Vector(120, 0, 0)); SHSig("look", h + Vector(0, 100, 40))
		SHW(t, 1.0); break
	case 4: SoloServerCmd("jpeg stack_hud_four 90"); SHW(t, 0.3); break
	case 5: SoloCmd_Stack(); SHW(t, 3.0); break
	case 6: SoloServerCmd("jpeg stack_hud_countdown 90"); SHW(t, 2.6); break
	case 7: SoloServerCmd("jpeg stack_hud_running 90"); SHW(t, 8.0); break
	case 8:
		SoloTest(SoloStack.run == null && !SoloStack.on, "stack_hud_done", "")
		SoloServerCmd("jpeg stack_hud_after 90"); SoloServerCmdDelayed("quit", 0.6); SH.stage = 100; break
	}
}
Solo.tickFns.append(SHStep)

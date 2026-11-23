// TAB partner view: the mod loads, the view starts fullscreen (no picture), TAB shows the bot's view as a small picture
// without its crosshair, releasing it goes back to fullscreen; a move ping still moves the bot. Screenshots for each.
::PH <- { stage = 0, until = 0.0, from = null }
::PHW <- function(t, s) { PH.until = t + s; PH.stage++ }
::PHStep <- function(t) {
	if (PH.stage < 100 && Time() > 120) { SoloTest(false, "pip_watchdog", "stage " + PH.stage); SoloServerCmd("quit"); PH.stage = 100; return }
	if ((PH.stage == 0 && !SoloSettled()) || t < PH.until || PH.stage >= 100) return
	switch (PH.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("stopvideos")
		::SoloFullscreen = true; ::SoloFullscreenT = 0.0
		PHW(t, 4.0); break
	case 1:
		SoloLog("start:"); SoloServerCmd("ss_pipsplit"); SoloServerCmd("ss_force_primary_fullscreen")
		SoloServerCmd("jpeg pip_start 90"); PHW(t, 0.5); break
	case 2: SoloPeek(1); PHW(t, 1.5); break
	case 3:
		SoloLog("peek on:"); SoloServerCmd("ss_pipsplit"); SoloServerCmd("ss_force_primary_fullscreen")
		SoloServerCmd("jpeg pip_on 90"); PHW(t, 0.5); break
	case 4: SoloPeek(0); ::SoloFullscreen = true; ::SoloFullscreenT = 0.0; PHW(t, 2.0); break   // (tests keep fullscreen off)
	case 5:
		SoloLog("peek off:"); SoloServerCmd("ss_pipsplit"); SoloServerCmd("ss_force_primary_fullscreen")
		SoloServerCmd("jpeg pip_off 90"); PHW(t, 0.5); break
	case 6:
		PH.from = Solo.bot.GetOrigin()
		local f = SoloFindFloor(PH.from.x + 120, PH.from.y, PH.from.z + 32, PH.from.z - 64)
		if (f == null) f = SoloFindFloor(PH.from.x - 120, PH.from.y, PH.from.z + 32, PH.from.z - 64)
		if (f == null) f = SoloFindFloor(PH.from.x, PH.from.y + 120, PH.from.z + 32, PH.from.z - 64)
		SoloRadialDispatch({ cmd = "move_here", ent = -1, value = 0.0, pos = f, normal = Vector(0, 0, 1) })
		PHW(t, 3.0); break
	case 7:
		local d = (Solo.bot.GetOrigin() - PH.from).Length()
		SoloTest(d > 60, "pip_move_ping_moves", "moved " + d)
		SoloServerCmd("quit"); PH.stage = 100; break
	}
}
Solo.tickFns.append(PHStep)

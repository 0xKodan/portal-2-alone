// Query the client cvars in the log with the scripted watchdog disabled.
::FS <- { stage = 0, until = 0.0 }
::FSStep <- function(t) {
	if (!SoloSettled() || t < FS.until) return
	switch (FS.stage) {
	case 0:
		SoloServerCmd("ss_force_primary_fullscreen 1")
		SoloServerCmd("cmd1 kill")
		break
	case 1:
		SoloLog("fullscreen after player 1 respawn (expect 1)")
		SoloServerCmd("ss_force_primary_fullscreen")
		SoloServerCmd("cmd2 kill")
		break
	case 2:
		SoloLog("fullscreen after player 2 respawn (expect 1)")
		SoloServerCmd("ss_force_primary_fullscreen")
		SoloPeekOn()
		break
	case 3:
		SoloLog("partner picture (expect fullscreen 0, pipsplit 2)")
		SoloServerCmd("ss_force_primary_fullscreen")
		SoloServerCmd("ss_pipsplit")
		SoloPeekOff()
		break
	case 4:
		SoloLog("test split view (expect fullscreen 0, pipsplit 0)")
		SoloServerCmd("ss_force_primary_fullscreen")
		SoloServerCmd("ss_pipsplit")
		SoloServerCmdDelayed("quit", 0.5)
		break
	default: return
	}
	FS.stage++
	FS.until = t + 8.0
}
Solo.tickFns.append(FSStep)

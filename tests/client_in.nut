// A map's first load in a fresh game: the ping menu's goo / pit boxes and clip floors go out only once player 1's client
// sends to the server (solo_client_in -> SoloClientIn), and the client keeps sending after them. The log must have no
// "reliable stream overflow" (the runner's log check); here: the boxes were sent and the human's client still answers
// (a cmd1 command the plugin echoes back: solo_client_in again must bring one more SoloClientIn call).
// Map-agnostic: run with -Map <bsp name>, e.g. -Map 1498754214 (a Puzzle Maker map with dozens of goo boxes).
::CI <- { stage = 0, until = 0.0, calls = 0, before = 0 }
::CIOrigClientIn <- SoloClientIn
::SoloClientIn <- function() { CI.calls++; CIOrigClientIn() }
::CIEnd <- function() { SoloServerCmd("volume 0.025"); SoloServerCmdDelayed("quit", 0.3); CI.stage = 100 }
::CIStep <- function(t) {
	if (CI.stage >= 100) return
	if (Time() > 120) { SoloTest(false, "client_in_watchdog", "stage " + CI.stage + ", calls " + CI.calls); CIEnd(); return }
	if (t < CI.until) return
	switch (CI.stage) {
	case 0:
		SoloServerCmd("volume 0")
		if (!("SoloHazardsSent" in getroottable()) || !::SoloHazardsSent) return
		SoloLog("CI hazards sent after " + Time() + " s")
		CI.until = t + 5.0; CI.stage = 1; break
	case 1:
		// the client still sends: one more command through it must come back
		CI.before = CI.calls
		SoloServerCmd("cmd1 solo_client_in")
		CI.until = t + 3.0; CI.stage = 2; break
	case 2:
		SoloTest(CI.calls > CI.before, "client_in_client_alive", "SoloClientIn calls " + CI.before + " -> " + CI.calls)
		CIEnd(); break
	}
}
Solo.tickFns.append(CIStep)

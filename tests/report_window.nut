// F8 bug report: the window opens over the pause menu on its map list, a map is picked, the note page comes, a note
// typed by the test (solo_report_ui, no real keys) is sent with that map's log lines. The pause menu may stop the
// script clock, so everything after F8 is queued in the plugin (solo_after, real time). It is sent to a local report
// server (solo_report_ui url: start it first, in server/report: npx wrangler dev --local --port 8799); with none
// running, sending fails and the report goes to the game folder (solo_report_ui testdir), not the Desktop.
// Check afterwards: portal2/solo_report.txt has "Map: mp_coop_doors" and the note at the top; the screenshots show
// the map list, the note page, the wait screen and the "Report sent" box with its number ("Report not sent" with no
// server).
::RW <- { stage = 0, until = 0.0 }
::RWStep <- function(t) {
	if (t > 150) { SoloTest(false, "report_window", "watchdog"); SoloServerCmd("quit"); RW.stage = 99; return }
	if (t < RW.until) return
	switch (RW.stage) {
	case 0:
		if (!SoloSettled()) return
		RW.until = t + 2.0
		break
	case 1:
		SoloServerCmd("cmd1 solo_report_ui testdir")
		SoloServerCmd("cmd1 solo_report_ui url http://127.0.0.1:8799/v1/report")
		SoloCmd_Report()
		foreach (c in ["2500 jpeg report_window_maps 85", "3000 cmd1 solo_report_ui map 0", "5000 jpeg report_window_note 85",
		               "5500 cmd1 solo_report_ui text hex ebb487ec9db420ebacb820ec959eec9790ec849c20eba988ecb784ec96b4ec9a942074657374206e6f7465",
		               "6500 jpeg report_window_text 85", "7000 cmd1 solo_report_ui send", "7500 jpeg report_window_sending 85",
		               "9000 jpeg report_window_sent 85",
		               "11000 quit"])
			SoloServerCmd("cmd1 solo_after " + c)
		RW.until = t + 60.0
		break
	case 2:
		SoloTest(false, "report_window", "still running 60 s after F8")
		SoloServerCmd("quit")
		break
	default: return
	}
	RW.stage++
}
Solo.tickFns.append(RWStep)

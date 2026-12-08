// F8 bug report: the demo is recorded and cut, solo_report.zip is written and the report window opens over the pause
// menu; a note typed by the test (solo_report_ui, no real keys) goes into the report. The pause menu may stop the
// script clock, so everything after F8 is queued in the plugin (solo_after, real time).
// Check by hand afterwards: portal2/solo_report.zip (solo_report.txt with the note at the top, solo_report.dem).
::SoloTestDemo <- true
::RW <- { stage = 0, until = 0.0 }
::RWStep <- function(t) {
	if (t > 150) { SoloTest(false, "report_window", "watchdog"); SoloServerCmd("quit"); RW.stage = 99; return }
	if (t < RW.until) return
	switch (RW.stage) {
	case 0:
		if (!SoloSettled()) return
		RW.until = t + 8.0   // some demo first
		break
	case 1:
		SoloCmd_Report()
		foreach (c in ["3000 jpeg report_window_open 85", "3500 cmd1 solo_report_ui text hex ebb487ec9db420ebacb820ec959eec9790ec849c20eba988ecb784ec96b4ec9a942074657374206e6f7465",
		               "4500 jpeg report_window_text 85", "5000 cmd1 solo_report_ui send", "7000 jpeg report_window_closed 85",
		               "9000 quit"])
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

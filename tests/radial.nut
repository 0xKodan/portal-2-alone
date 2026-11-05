// Plugin check: is solo_radial loaded, and does a native quick ping (+coop_ping on slot 1) reach SoloOnRadial?
::R <- { stage = 0, until = 0.0 }
::RW <- function(t, s) { R.until = t + s; R.stage++ }
::RStep <- function(t) {
	if (!Solo.ready || t < R.until) return
	switch (R.stage) {
	case 0: SoloServerCmd("plugin_print"); SoloServerCmd("cmd1 setang 30 0 0"); RW(t, 0.5); break
	case 1: SoloServerCmd("+coop_ping"); RW(t, 0.2); break
	case 2: SoloServerCmd("-coop_ping"); RW(t, 1.5); break
	case 3: SoloServerCmd("+quick_ping"); RW(t, 0.2); break
	case 4: SoloServerCmd("-quick_ping"); RW(t, 1.5); break
	case 5: SoloServerCmd("+mouse_menu"); RW(t, 0.6); break
	case 6: SoloServerCmd("-mouse_menu"); RW(t, 1.5); break
	case 7:
		local sig = false
		foreach (r in SoloRadialLog) if (r.raw.find("signify") == 0) sig = true
		SoloTest(sig, "radial_signify_seen", "")
		SoloTest(SoloRadialLog.len() > 0, "radial_plugin_forwarding", "received " + SoloRadialLog.len())
		SoloServerCmd("quit"); R.stage = 100; break
	}
}
Solo.tickFns.append(RStep)

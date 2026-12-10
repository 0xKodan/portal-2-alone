// mp_coop_start: calibration hooks - ping turns, swap hint / swap block, the hub chamber screen comes later.
::C <- { stage = 0, until = 0.0, hud = [] }
::CW <- function(t, s) { C.until = t + s; C.stage++ }
if (!("SoloHudOrig" in getroottable())) ::SoloHudOrig <- SoloHud
::SoloHud <- function(m, d) { C.hud.append(m); SoloHudOrig(m, d) }
::CHud <- function(part) { foreach (m in C.hud) if (m.find(part) != null) return true; return false }
::CStep <- function(t) {
	if (!Solo.ready || t < C.until) return
	if (C.stage < 100 && Time() > 120) { SoloTest(false, "calib_watchdog", "stage " + C.stage); SoloServerCmd("quit"); C.stage = 100; return }
	switch (C.stage) {
	case 0:
		if (t < 4.0) return
		SoloTest(SoloCalib.hooked, "calib_hooked", "")
		SoloLog("human colour " + SoloPlayerColor(Solo.human))
		// orange's ping turn while the human plays blue -> swap hint
		EntFire("script_ping_select_test", "RunScriptCode", "SelectChoicesOrangeStart()")
		CW(t, 1.0); break
	case 1:
		local me = SoloPlayerColor(Solo.human)
		SoloTest(SoloCalib.need == 2, "calib_orange_turn", "need " + SoloCalib.need)
		SoloTest(me == "orange" || SoloCalib.shown == "swap", "calib_swap_hint", "human " + me + " hint " + SoloCalib.shown)
		SoloServerCmd("screenshot")
		CW(t, 1.0); break
	case 2:
		EntFire("script_ping_select_test", "RunScriptCode", "SelectChoiceOrange(1)")
		CW(t, 1.0); break
	case 3:
		SoloTest(SoloCalib.need == 0, "calib_turn_cleared", "need " + SoloCalib.need)
		CW(t, 0.5); break
	case 4:
		// wave test with the map's own listeners: both teams' player_gesture -> counter_gesture_test reaches 2
		EntFire("counter_gesture_test", "AddOutput", "OnHitMax @glados:RunScriptCode:C.waves <- 2:0:-1")
		EntFire("eventlisten_gestures", "Enable")
		CW(t, 0.5); break
	case 5:
		SoloServerCmd("cmd1 taunt smallWave")   // the human waves; the plugin reports it, the bot answers once it is over
		CW(t, 9.0); break
	case 6:
		SoloTest("waves" in C, "calib_bot_waves_back", "gesture counter hit max: " + ("waves" in C))
		C.stage = 30; break
	case 30: SoloServerCmd("quit"); C.stage = 100; break
	}
}
Solo.tickFns.append(CStep)

// Owned gestures follow the mod's progress (solo/gesture.nut): on map load the wheel is locked and the reached
// gestures handed back silently; finishing calibration resets progress and with it the gestures.
// (the server's "taunt" command does not check ownership - only the wheel does; run with +mm_debugprint 1 and read
// the console's MP.taunt.own.* title-data lines to see the lock and grants)
// Run on mp_coop_lobby_3. The test runner restores the real progress file afterwards.
::G <- { stage = 0, until = 0.0, ev = 0 }
::GW <- function(t, s) { G.until = t + s; G.stage++ }
::GHas <- function(list, n) { foreach (x in list) if (x == n) return true; return false }
::GEv <- function() { G.ev++; SoloLog("player_gesture event") }
::GStep <- function(t) {
	if (!Solo.ready || t < G.until) return
	if (G.stage < 100 && Time() > 90) { SoloTest(false, "gest_watchdog", "stage " + G.stage); SoloServerCmd("quit"); G.stage = 100; return }
	switch (G.stage) {
	case 0:
		if (!SoloProgress.loaded || !SoloSettled()) return
		local l = Entities.CreateByClassname("logic_eventlistener")
		l.__KeyValueFromString("EventName", "player_gesture")
		l.__KeyValueFromString("TeamNum", Solo.human.GetTeam().tostring())
		l.__KeyValueFromString("IsEnabled", "1")
		EntFireByHandle(l, "AddOutput", "OnEventFired !self:RunScriptCode:GEv():0:-1", 0, null, null)
		EntFireByHandle(l, "Enable", "", 0, null, null)
		GW(t, 1.0); break
	case 1:
		// a known progress: course 1 done, course 2 up to catapult_1
		SoloProgress.masks = [63, 31, 0, 0, 0, 0]
		SoloGestureSync()
		local own = SoloGestureOwned()
		SoloTest(GHas(own, "rps") && GHas(own, "laugh") && GHas(own, "robotDance") && !GHas(own, "teamtease") && !GHas(own, "teamhug"),
			"gest_owned_from_progress", own.len() + " gestures")
		GW(t, 1.5); break
	case 2:
		G.ev = 0
		SoloServerCmd("cmd1 taunt robotDance")
		GW(t, 3.0); break
	case 3:
		SoloServerCmd("screenshot")
				GW(t, 8.0); break   // let the dance finish
	case 4:
		MarkMapComplete("mp_coop_start")   // as the calibration's exit does
		local zero = true
		foreach (m in SoloProgress.masks) if (m != 0) zero = false
		SoloTest(zero, "gest_calib_resets_progress", SoloProgressString())
		SoloGestureSync()
		local own = SoloGestureOwned()
		SoloTest(own.len() == 2, "gest_reset_only_wave_highfive", own.len() + " gestures")
		GW(t, 1.5); break
	case 5:
		G.ev = 0
		SoloServerCmd("cmd1 taunt robotDance")
		GW(t, 3.0); break
	case 6:
		SoloServerCmd("screenshot")
				G.ev = 0
		SoloServerCmd("cmd1 taunt smallWave")
		GW(t, 3.0); break
	case 7:
				GW(t, 0.5); break
	case 8: SoloServerCmd("quit"); G.stage = 100; break
	}
}
Solo.tickFns.append(GStep)

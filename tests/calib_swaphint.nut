// mp_coop_start: the human as P-body in the glass corridor after the two-button room -> the swap hint is up;
// after a swap (Atlas) it goes away.
::CH <- { stage = 0, until = 0.0 }
::CHW <- function(t, s) { CH.until = t + s; CH.stage++ }
::CHStep <- function(t) {
	if (!SoloSettled() || t < CH.until || CH.stage >= 100) return
	if (Time() > 150) { SoloTest(false, "calib_swaphint_watchdog", "stage " + CH.stage); SoloServerCmd("quit"); CH.stage = 100; return }
	switch (CH.stage) {
	case 0:
		SoloServerCmd("cmd1 god")
		if (SoloPlayerColor(Solo.human) != "orange") SoloSwap()
		CHW(t, 2.0); break
	case 1:
		Solo.human.SetOrigin(Vector(-10126, -364, 140)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Solo.bot.SetOrigin(Vector(-9789, -996, 8))
		CHW(t, 1.5); break
	case 2:
		SoloTest(SoloCalib.shown == "swap", "calib_swaphint_shown", "shown '" + SoloCalib.shown + "' need " + SoloCalib.need + " colour " + SoloPlayerColor(Solo.human))
		SoloSwap(); CHW(t, 2.0); break
	case 3:
		SoloTest(SoloCalib.shown != "swap", "calib_swaphint_gone_after_swap", "shown '" + SoloCalib.shown + "' colour " + SoloPlayerColor(Solo.human))
		if (SoloPlayerColor(Solo.human) != "orange") SoloSwap()
		CHW(t, 2.0); break
	case 4:   // two-button room 1 as P-body: Atlas has to stand on the button -> ping hint
		Solo.human.SetOrigin(Vector(-10232, -2000, 150)); Solo.bot.SetOrigin(Vector(-9784, -2000, 150))
		CHW(t, 1.5); break
	case 5:
		SoloTest(SoloCalib.shown == "stand_ping", "calib_tut_stand_ping", "shown '" + SoloCalib.shown + "'")
		SoloServerCmd("jpeg calib_tut_stand_ping 85")
		SoloSwap(); CHW(t, 2.0); break
	case 6:   // same room as Atlas: stand on it yourself
		Solo.human.SetOrigin(Vector(-9784, -2000, 150)); Solo.bot.SetOrigin(Vector(-10232, -2000, 150))
		CHW(t, 1.5); break
	case 7:
		SoloTest(SoloCalib.shown == "", "calib_tut_no_stand_self", "shown '" + SoloCalib.shown + "' colour " + SoloPlayerColor(Solo.human))
		// cube room: the bot in the west lane
		Solo.human.SetOrigin(Vector(-9880, 620, 150)); Solo.bot.SetOrigin(Vector(-10136, 620, 150))
		CHW(t, 1.5); break
	case 8:
		SoloTest(SoloCalib.shown == "press_ping", "calib_tut_press", "shown '" + SoloCalib.shown + "'")
		SoloServerCmd("jpeg calib_tut_press 85")
		EntFire("train_button_p1", "Press")
		CHW(t, 4.0); break
	case 9:
		SoloTest(SoloCalib.shown == "pickup_ping", "calib_tut_pickup", "shown '" + SoloCalib.shown + "'")
		local c = Entities.FindByName(null, "cube_dropper_1-cube_dropper_box")
		if (c != null) SoloBotPickup(c)
		CHW(t, 8.0); break
	case 10:
		SoloTest(SoloCalib.shown == "place_ping", "calib_tut_place", "shown '" + SoloCalib.shown + "'")
		SoloServerCmd("jpeg calib_tut_place 85")
		SoloServerCmdDelayed("quit", 0.6); CH.stage = 100; break
	}
}
Solo.tickFns.append(CHStep)

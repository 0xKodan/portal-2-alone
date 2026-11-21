// Hub (mp_coop_lobby_3): medals on course 1's door board and level select screen. Gives course 1 the medals
// gold, silver, bronze, none, gold, silver (the test runner restores the player's progress file afterwards).
// Camera spots from tests/hub_board.nut and tests/dbg_selmeasure.nut.
::HM <- { stage = 0, until = 0.0, hold = null }
::HMW <- function(t, s) { HM.until = t + s; HM.stage++ }
::HMStep <- function(t) {
	if (HM.hold != null && HM.stage < 100) { Solo.human.SetOrigin(HM.hold); Solo.human.SetVelocity(Vector(0, 0, 0)) }
	if (!SoloSettled() || !SoloProgress.loaded || t < HM.until || HM.stage >= 100) return
	if (Time() > 150) { SoloTest(false, "hub_medals_watchdog", "stage " + HM.stage); SoloServerCmd("quit"); HM.stage = 100; return }
	switch (HM.stage) {
	case 0:   // drop out of the arrival tubes (the intro camera lets go of the view)
		local q = Entities.FindByName(null, "trigger_quick_spawn")
		foreach (p in [Solo.human, Solo.bot]) { local o = p.GetOrigin(); p.SetOrigin(Vector(o.x, o.y, q.GetOrigin().z + q.GetBoundingMaxs().z + 40)) }
		HMW(t, 10.0); break
	case 1:
		SoloServerCmd("cmd1 god")
		SoloProgress.masks[0] = 63
		local ms = [3, 2, 1, 0, 3, 2], bits = 0
		foreach (i, m in ms) bits = bits | (m << (i * 2))
		SoloProgress.medals[0] = bits
		SoloHubBoards()
		if ("SOLO_HM_STATIC" in getroottable()) SoloLater(1.0, function() { Entities.FindByName(null, "panel_1").__KeyValueFromString("panelname", "solo_hub_b1_6") })
		EntFire("panel_1", "SetActive")
		// panel_1 is the sign above the course-1 door, seen from the top of the stairs (tests/hub_board.nut)
		local f = SoloFindFloor(5120, 4520, -300, -480)
		HM.hold = f + Vector(0, 0, 4)
		Solo.bot.SetOrigin(f + Vector(-300, -300, 4))   // (out of the picture)
		local a = SoloVecAng(Vector(5105, 4607, -260) - (f + Vector(0, 0, 64)))
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		HMW(t, 2.5); break
	case 2: SoloServerCmd("jpeg hub_medals_board 85"); HMW(t, 0.5); break
	case 3:   // the course-1 level select screen, the whole screen
		local panel = Entities.FindByName(null, "track1-vgui_screen_name")
		local f = panel.GetForwardVector(), u = panel.GetUpVector(), l = panel.GetLeftVector()
		local centre = panel.GetOrigin() + f * 31 - l * 17.5
		local eye = centre + u * 48
		HM.hold = eye - (Solo.human.EyePosition() - Solo.human.GetOrigin())
		local a = SoloVecAng(centre - eye)
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		EntFire("track1-transition_script", "RunScriptCode", "SetLocalBranchNumber(1)")
		SoloSelState.name.clear()
		SoloSelScreenUpdate(1)
		HMW(t, 4.0); break
	case 4: SoloServerCmd("jpeg hub_medals_select 85"); SoloServerCmdDelayed("quit", 0.6); HM.stage = 100; break
	}
}
Solo.tickFns.append(HMStep)

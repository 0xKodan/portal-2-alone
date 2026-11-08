// Hub course signs show the mod's progress: course 1 with 3 of 6 done (open), course 2 locked. Screenshots.
::B <- { stage = 0, until = 0.0 }
::BW <- function(t, s) { B.until = t + s; B.stage++ }
// stand in front of a panel (along its facing) and look at it
::BLook <- function(p) {
	local o = p.GetOrigin(), f = p.GetForwardVector()
	foreach (d in [220.0, 180.0, 260.0, 140.0]) {
		local c = o + f * d
		local fl = SoloFindFloor(c.x, c.y, o.z + 64, o.z - 500)
		if (fl == null) continue
		Solo.human.SetOrigin(fl + Vector(0, 0, 4)); Solo.human.SetVelocity(Vector(0, 0, 0))
		local a = SoloVecAng(o + Vector(0, 0, -30) - (fl + Vector(0, 0, 64)))
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		return true
	}
	SoloLog("no floor in front of " + p.GetName())
	return false
}
::BStep <- function(t) {
	if (!SoloSettled() || !SoloProgress.loaded || t < B.until) return
	if (B.stage < 100 && Time() > 150) { SoloTest(false, "hub_board_watchdog", "stage " + B.stage); SoloServerCmd("quit"); B.stage = 100; return }
	switch (B.stage) {
	case 0:   // drop out of the arrival tubes like players do (the intro camera lets go of the view)
		local q = Entities.FindByName(null, "trigger_quick_spawn")
		foreach (p in [Solo.human, Solo.bot]) { local o = p.GetOrigin(); p.SetOrigin(Vector(o.x, o.y, q.GetOrigin().z + q.GetBoundingMaxs().z + 40)) }
		BW(t, 10.0); break
	case 1:
		SoloProgress.masks = [7, 0, 0, 0, 0, 0]
		SoloHubBoards()
		EntFire("panel_1", "SetActive")
		// panel_1 is the sign above the course-1 door, seen from the top of the stairs
		local f = SoloFindFloor(5120, 4520, -300, -480)
		Solo.human.SetOrigin(f + Vector(0, 0, 4)); Solo.human.SetVelocity(Vector(0, 0, 0))
		local a = SoloVecAng(Vector(5105, 4607, -260) - (f + Vector(0, 0, 64)))
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		BW(t, 2.0); break
	case 2: SoloServerCmd("screenshot"); BW(t, 0.5); break
	case 3:   // the same sign as a locked course
		Entities.FindByName(null, "panel_1").__KeyValueFromString("panelname", "solo_hub_b1_L")
		BW(t, 1.5); break
	case 4: SoloServerCmd("screenshot"); BW(t, 0.5); break
	case 5: SoloServerCmd("quit"); B.stage = 100; break
	}
}
Solo.tickFns.append(BStep)

// Course-1 room level-select screen, frontal screenshot (to measure where the game draws its level cells).
::SS <- { stage = 0, until = 0.0 }
::SSW <- function(t, s) { SS.until = t + s; SS.stage++ }
::SSStep <- function(t) {
	if (!SoloSettled() || t < SS.until) return
	switch (SS.stage) {
	case 0:
		local q = Entities.FindByName(null, "trigger_quick_spawn")
		foreach (p in [Solo.human, Solo.bot]) { local o = p.GetOrigin(); p.SetOrigin(Vector(o.x, o.y, q.GetOrigin().z + q.GetBoundingMaxs().z + 40)) }
		SSW(t, 4.0); break
	case 1:   // both into the screen trigger -> the screen opens
		local f = SoloFindFloor(5110, 4880, -300, -500)
		Solo.human.SetOrigin(f + Vector(0, -30, 4)); Solo.bot.SetOrigin(f + Vector(0, 40, 4))
		SoloProgress.masks = [3, 0, 0, 0, 0, 0]
		EntFire("track1-transition_script", "RunScriptCode", "SetLocalBranchNumber(1)")
		SSW(t, 6.0); break
	case 2:   // the screen hangs on the wall at x ~5015 facing the room (+x), centre about (5015 4843 -318)
		local fl = SoloFindFloor(5095, 4843, -300, -500)
		Solo.human.SetOrigin(fl + Vector(0, 0, 2)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Solo.bot.SetOrigin(fl + Vector(30, 60, 2))
		local a = SoloVecAng(Vector(5015, 4843, -318) - (fl + Vector(0, 0, 64)))
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		SSW(t, 1.5); break
	case 3: SoloServerCmd("screenshot"); EntFire("track1-transition_script", "RunScriptCode", "SubtractLevelSelect(1)"); SSW(t, 1.5); break
	case 4: SoloServerCmd("screenshot"); SSW(t, 1.0); break
	case 5: SoloServerCmd("quit"); SS.stage = 9; break
	}
}
Solo.tickFns.append(SSStep)

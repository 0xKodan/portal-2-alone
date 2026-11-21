// Course-room level select screens, frontal screenshots for courses 1, 3 and 4 (6 / 8 / 9 levels): first the game's
// own drawing (mod boards off), then the mod's overlay (on), from the same spot - to compare the level cells.
::SM <- { stage = 0, until = 0.0, ci = 0, courses = [1, 1, 3, 3, 4, 4], ends = [130, 720, 130, 720, 130, 720], hold = null }
::SMW <- function(t, s) { SM.until = t + s; SM.stage++ }
::SMPose <- function(c, ux) {
	local panel = Entities.FindByName(null, "track" + c + "-vgui_screen_name")
	if (panel == null) { SoloLog("SM: no screen " + c); return false }
	local f = panel.GetForwardVector(), u = panel.GetUpVector(), l = panel.GetLeftVector()
	// close up on one end of the cell rows (screen units ux, y 420 of 854x534; origin = lower left)
	local centre = panel.GetOrigin() + f * (ux / 854.0 * 62) - l * ((534.0 - 420) / 534 * 35)
	local eye = centre + u * 9
	local fl = eye - (Solo.human.EyePosition() - Solo.human.GetOrigin())
	Solo.human.SetOrigin(fl); Solo.human.SetVelocity(Vector(0, 0, 0)); SM.hold = fl
	local a = SoloVecAng(centre - eye)
	SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
	SoloLog(format("SM: course %d screen org %s f %s u %s l %s eye %s", c, panel.GetOrigin().tostring(), f.tostring(), u.tostring(), l.tostring(), (fl + Vector(0, 0, 66)).tostring()))
	return true
}
::SMStep <- function(t) {
	if (SM.hold != null) { Solo.human.SetOrigin(SM.hold); Solo.human.SetVelocity(Vector(0, 0, 0)) }   // floating: no falling
	if (!SoloSettled() || t < SM.until || !SoloProgress.loaded) return
	if (SM.stage < 100 && Time() > 150) { SoloServerCmd("quit"); SM.stage = 100; return }
	local c = SM.courses[SM.ci]
	switch (SM.stage) {
	case 0:
		SoloProgress.masks = [63, 255, 255, 511, 255, 0]   // everything finished: the mod draws all cells blue/orange
		SMW(t, 0.5); break
	case 1:
		SMPose(c, SM.ends[SM.ci])
		EntFire("track" + c + "-transition_script", "RunScriptCode", "SetLocalBranchNumber(" + c + ")")
		SMW(t, 5.0); break
	case 2:
		SMPose(c, SM.ends[SM.ci])
		SoloCmd_HubBoards(0)
		SMW(t, 1.5); break
	case 3: SoloServerCmd("screenshot"); SoloLog("SM: shot game " + c); SMW(t, 0.8); break
	case 4: SoloCmd_HubBoards(1); SMW(t, 1.5); break
	case 5: SoloServerCmd("screenshot"); SoloLog("SM: shot mod " + c); SMW(t, 0.8); break
	case 6:
		SM.ci++
		if (SM.ci < SM.courses.len()) { SM.stage = 1; break }
		SoloServerCmd("quit"); SM.stage = 100; break
	}
}
Solo.tickFns.append(SMStep)

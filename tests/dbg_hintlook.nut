// Look around a map for writing hint data (tests/out/dbg_hintlook): for each puzzle entity the human is put on a floor
// 120-260u away that sees it and turned to it, then a screenshot "hl<N>_<class>". Logged: each entity, where it stands.
::HL_CLASSES <- ["prop_floor_button", "prop_floor_cube_button", "prop_floor_ball_button", "prop_button", "prop_under_button",
	"prop_under_floor_button", "prop_testchamber_door", "prop_weighted_cube", "prop_monster_box", "env_portal_laser",
	"prop_laser_catcher", "prop_laser_relay", "trigger_catapult", "prop_wall_projector", "prop_tractor_beam",
	"info_paint_sprayer", "prop_portal"]
::HL <- { stage = 0, until = 0.0, i = 0, list = [] }
::HLSpot <- function(at) {
	foreach (r in [180.0, 260.0, 120.0])
		for (local a = 0; a < 360; a += 45) {
			local x = at.x + r * cos(a / SOLO_DEG), y = at.y + r * sin(a / SOLO_DEG)
			local f = SoloFindFloor(x, y, at.z + 96, at.z - 160)
			if (f == null) continue
			if (SoloTrace(f + Vector(0, 0, 64), at + Vector(0, 0, 8), Solo.human).hit &&
				(SoloTrace(f + Vector(0, 0, 64), at + Vector(0, 0, 8), Solo.human).pos - at).Length() > 40) continue
			return f
		}
	return null
}
::HLStep <- function(t) {
	if (!Solo.ready || t < HL.until) return
	if (HL.stage < 100 && Time() > 280) { SoloTest(false, "hintlook_watchdog", ""); SoloServerCmd("quit"); HL.stage = 100; return }
	if (HL.stage == 0) {
		if (!SoloSettled()) return
		foreach (c in HL_CLASSES) {
			local e = null
			while ((e = Entities.FindByClassname(e, c)) != null) HL.list.append(e)
		}
		SoloLog("hintlook: " + HL.list.len() + " entities")
		HL.stage = 1; return
	}
	if (HL.stage == 1) {
		if (HL.i >= HL.list.len()) { SoloTest(true, "hintlook_done", ""); SoloServerCmd("quit"); HL.stage = 100; return }
		local e = HL.list[HL.i]
		if (!e.IsValid()) { HL.i++; return }
		local at = e.GetOrigin(), f = HLSpot(at)
		SoloLog(format("hintlook %d %s '%s' at %s from %s", HL.i, e.GetClassname(), e.GetName(), SoloVecStr(at), f == null ? "none" : SoloVecStr(f)))
		if (f == null) { HL.i++; return }
		Solo.human.SetOrigin(f); Solo.human.SetVelocity(Vector(0, 0, 0))
		local a = SoloVecAng(at + Vector(0, 0, 8) - (f + Vector(0, 0, 64)))
		SoloServerCmd(format("cmd1 setang %.1f %.1f 0", a[0], a[1]))
		HL.stage = 2; HL.until = t + 0.8; return
	}
	if (HL.stage == 2) { SoloServerCmd("jpeg hl" + HL.i + "_" + HL.list[HL.i].GetClassname() + " 75"); HL.i++; HL.stage = 1; HL.until = t + 0.5; return }
}
Solo.tickFns.append(HLStep)

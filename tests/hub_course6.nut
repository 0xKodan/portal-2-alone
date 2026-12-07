// Hub (mp_coop_lobby_3): the Art Therapy (course 6) level select screen follows the mod's progress like courses 1-5.
// 1) course 6 with levels 1-2 done and no badges -> solo_sel_b6_d2 (plain overlay), screenshot
// 2) levels 1-3 done, only level 1 with the no-swap badge: level 4 (unfinished) shows nothing, level 3 the dashed
//    outline, level 1 the badge (SoloSelBadge), screenshots
// (the test runner restores the player's progress file afterwards)
::H6 <- { stage = 0, until = 0.0, hold = null }
::H6W <- function(t, s) { H6.until = t + s; H6.stage++ }
::H6Look <- function() {
	local panel = Entities.FindByName(null, "track6-vgui_screen_name")
	local f = panel.GetForwardVector(), u = panel.GetUpVector(), l = panel.GetLeftVector()
	local centre = panel.GetOrigin() + f * 31 - l * 17.5
	local eye = centre + u * 48
	H6.hold = eye - (Solo.human.EyePosition() - Solo.human.GetOrigin())
	local a = SoloVecAng(centre - eye)
	SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
}
::H6Step <- function(t) {
	if (H6.hold != null && H6.stage < 100) { Solo.human.SetOrigin(H6.hold); Solo.human.SetVelocity(Vector(0, 0, 0)) }
	if (H6.stage >= 100) return
	if (Time() > 150) { SoloTest(false, "hub_course6_watchdog", "stage " + H6.stage); SoloServerCmd("quit"); H6.stage = 100; return }
	// (settled only before the camera spot: the human is held in the air in front of the screen)
	if ((H6.stage == 0 && !SoloSettled()) || !SoloProgress.loaded || t < H6.until) return
	local panel = Entities.FindByName(null, "track6-vgui_screen_name")
	switch (H6.stage) {
	case 0:   // drop out of the arrival tubes (the intro camera lets go of the view)
		local q = Entities.FindByName(null, "trigger_quick_spawn")
		foreach (p in [Solo.human, Solo.bot]) { local o = p.GetOrigin(); p.SetOrigin(Vector(o.x, o.y, q.GetOrigin().z + q.GetBoundingMaxs().z + 40)) }
		H6W(t, 10.0); break
	case 1:
		SoloServerCmd("cmd1 god")
		SoloProgress.masks[5] = 3; SoloProgress.badges[5] = 0
		H6Look()
		Solo.bot.SetOrigin(H6.hold + Vector(0, 0, -300))
		SoloSelState.name.clear()
		EntFire("track6-transition_script", "RunScriptCode", "SetLocalBranchNumber(6)")
		H6W(t, 4.0); break
	case 2:
		SoloTest((6 in SoloSelState.name) && SoloSelState.name[6].find("solo_sel_b6_d2") == 0 && GetCoopBranchLevelIndex(6) == 3,
			"hub_course6_plain", "state " + ((6 in SoloSelState.name) ? SoloSelState.name[6] : "none") + " selected " + GetCoopBranchLevelIndex(6))
		SoloServerCmd("jpeg hub_course6_plain 85")
		H6W(t, 0.5); break
	case 3:   // the arrow goes back to level 2 (finished): the state icon shows
		EntFire("track6-transition_script", "RunScriptCode", "SubtractLevelSelect(6)")
		H6W(t, 1.5); break
	case 4:
		SoloTest(GetCoopBranchLevelIndex(6) == 2 && SoloSelState.icon[6] == "solo_selicon_both", "hub_course6_arrow",
			"selected " + GetCoopBranchLevelIndex(6) + " icon " + SoloSelState.icon[6])
		SoloServerCmd("jpeg hub_course6_arrow 85")
		H6W(t, 0.5); break
	case 5:
		SoloProgress.masks[5] = 7
		SoloProgress.badges[5] = 3
		SoloSelState.name.clear()
		EntFire("track6-transition_script", "RunScriptCode", "SetLocalBranchNumber(6)")
		H6W(t, 4.0); break
	case 6:   // level 4 (unfinished): neither the badge nor its outline
		SoloTest(GetCoopBranchLevelIndex(6) == 4 && SoloSelState.badge[6] == "off", "hub_course6_unfinished",
			"selected " + GetCoopBranchLevelIndex(6) + " badge " + SoloSelState.badge[6])
		SoloServerCmd("jpeg hub_course6_unfinished 85")
		EntFire("track6-transition_script", "RunScriptCode", "SubtractLevelSelect(6)", 0.5)
		H6W(t, 1.5); break
	case 7:   // level 3 (finished with a swap): the dashed outline
		SoloTest(GetCoopBranchLevelIndex(6) == 3 && SoloSelState.badge[6] == "solo_selbadge_no", "hub_course6_nobadge",
			"selected " + GetCoopBranchLevelIndex(6) + " badge " + SoloSelState.badge[6])
		SoloServerCmd("jpeg hub_course6_nobadge 85")
		for (local i = 0; i < 2; i++) EntFire("track6-transition_script", "RunScriptCode", "SubtractLevelSelect(6)", 0.5 + i * 0.8)
		H6W(t, 2.7); break
	case 8:
		SoloTest(GetCoopBranchLevelIndex(6) == 1 && SoloSelState.badge[6] == "solo_selbadge_yes", "hub_course6_badge",
			"selected " + GetCoopBranchLevelIndex(6) + " badge " + SoloSelState.badge[6])
		SoloServerCmd("jpeg hub_course6_badge 85"); SoloServerCmdDelayed("quit", 0.6); H6.stage = 100; break
	}
}
Solo.tickFns.append(H6Step)

// Art Therapy (mp_coop_separation_1): the entrance sign (vgui_screen mp_progress_sign) shows the course and level
// ("예술 치료", 01, 01/09) instead of the .res defaults "Branch 1 / 00 / None". The map's SetMapBranchAndLevel() sends
// "lobby_select_day 6", which the game rules only take after the plugin's PatchProgressSignDay (server and client).
// Checked by screenshot (the sign is drawn on the client).
::PS6 <- { stage = 0, until = 0.0, hold = null }
::PS6W <- function(t, s) { PS6.until = t + s; PS6.stage++ }
::PS6Step <- function(t) {
	if (PS6.hold != null && PS6.stage < 100) { Solo.human.SetOrigin(PS6.hold); Solo.human.SetVelocity(Vector(0, 0, 0)) }
	if (PS6.stage >= 100) return
	if (Time() > 120) { SoloTest(false, "progress_sign_dlc_watchdog", "stage " + PS6.stage); SoloServerCmd("quit"); PS6.stage = 100; return }
	if ((PS6.stage == 0 && !SoloSettled()) || t < PS6.until) return
	switch (PS6.stage) {
	case 0:
		SoloServerCmd("cmd1 god")
		EntFire("script_return_hub", "RunScriptCode", "SetMapBranchAndLevel()")
		local panel = Entities.FindByName(null, "vgui_screen_name")
		// origin = lower left, width (94) along forward, the up vector toward the viewer (medals.nut); the height (190)
		// goes up the world here (this map's left vector points down)
		local f = panel.GetForwardVector(), u = panel.GetUpVector()
		local centre = panel.GetOrigin() + f * 47 + Vector(0, 0, 95)
		local eye = centre + u * 150
		PS6.hold = eye - (Solo.human.EyePosition() - Solo.human.GetOrigin())
		local a = SoloVecAng(centre - eye)
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		Solo.bot.SetOrigin(PS6.hold + Vector(0, 0, -300))
		PS6W(t, 12.0); break   // (the arrival's white fade is over by then)
	case 1:
		SoloTest(true, "progress_sign_dlc_shot", "see tests/out")
		SoloServerCmd("jpeg progress_sign_dlc 85"); SoloServerCmdDelayed("quit", 0.6); PS6.stage = 100; break
	}
}
Solo.tickFns.append(PS6Step)

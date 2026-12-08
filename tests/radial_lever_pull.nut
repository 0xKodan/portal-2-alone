// mp_coop_teambts: the lever's own ping menu (radialmenu_solo.txt "Entity.SoloLever") sends "lever_pull" - the bot must pull
// lever 2. The same ping, shown as the bot's (solo_pingshow -> the server's AddLocator -> the plugin's PartnerPing ->
// ShowPing), must draw the lever icon over the lever: a screenshot (rlp_icon) with the human facing it.
::RLP <- { stage = 0, until = 0.0, pulled = false }
::RLPW <- function(t, s) { RLP.until = t + s; RLP.stage++ }
::RLPStep <- function(t) {
	if (RLP.stage < 100 && Time() > 150) { SoloTest(false, "radial_lever_pull_watchdog", "stage " + RLP.stage); SoloServerCmd("quit"); RLP.stage = 100; return }
	if ((RLP.stage == 0 && !SoloSettled()) || t < RLP.until || RLP.stage >= 100) return
	local l2 = Entities.FindByName(null, "lever_2-push_button_knob")
	switch (RLP.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("stopvideos")
		EntFireByHandle(l2, "AddOutput", "OnOpen !self:RunScriptCode:RLP.pulled = true:0:-1", 0, null, null)
		Solo.bot.SetOrigin(SoloSpotNear(l2.GetOrigin(), [180.0, 220.0])); Solo.bot.SetVelocity(Vector(0, 0, 0))
		Solo.human.SetOrigin(SoloSpotNear(l2.GetOrigin(), [120.0, 160.0])); Solo.human.SetVelocity(Vector(0, 0, 0))
		RLPW(t, 1.0); break
	case 1:
		local c = l2.GetCenter(), d = c - Solo.human.EyePosition()
		local yaw = atan2(d.y, d.x) * 180.0 / PI, pitch = -atan2(d.z, sqrt(d.x * d.x + d.y * d.y)) * 180.0 / PI
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", pitch, yaw))
		RLPW(t, 0.5); break
	case 2:
		local c = l2.GetCenter()
		SoloServerCmd(format("cmd2 solo_pingshow signify lever_pull -1 0 %.2f %.2f %.2f 0 -1 0", c.x, c.y, c.z))
		SoloRadialDispatch({ cmd = "lever_pull", ent = -1, value = 0.0, pos = c, normal = Vector(0, -1, 0) })
		RLPW(t, 0.6); break
	case 3:
		SoloServerCmd("jpeg rlp_icon 85")
		RLPW(t, 8.0); break
	case 4:
		SoloTest(RLP.pulled, "radial_lever_pull_pulls", "bot " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmd("quit"); RLP.stage = 100; break
	}
}
Solo.tickFns.append(RLPStep)

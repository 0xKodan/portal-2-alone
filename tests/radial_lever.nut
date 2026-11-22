// mp_coop_teambts: a look ping on a lever pulls it. The ping menu can't target a lever (its trace hits the wall behind
// it), so the menu sends "look" with no entity at the lever's spot - sent here the same way; the bot must pull lever 2.
::RL <- { stage = 0, until = 0.0, pulled = false }
::RLW <- function(t, s) { RL.until = t + s; RL.stage++ }
::RLStep <- function(t) {
	if (RL.stage < 100 && Time() > 150) { SoloTest(false, "radial_lever_watchdog", "stage " + RL.stage); SoloServerCmd("quit"); RL.stage = 100; return }
	if ((RL.stage == 0 && !SoloSettled()) || t < RL.until || RL.stage >= 100) return
	local l2 = Entities.FindByName(null, "lever_2-push_button_knob")
	switch (RL.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("stopvideos")
		EntFireByHandle(l2, "AddOutput", "OnOpen !self:RunScriptCode:RL.pulled = true:0:-1", 0, null, null)
		Solo.bot.SetOrigin(SoloSpotNear(l2.GetOrigin(), [180.0, 220.0])); Solo.bot.SetVelocity(Vector(0, 0, 0))
		RLW(t, 1.0); break
	case 1:
		SoloRadialDispatch({ cmd = "look", ent = -1, value = 0.0, pos = l2.GetCenter(), normal = Vector(0, -1, 0) })
		RLW(t, 8.0); break
	case 2:
		SoloTest(RL.pulled, "radial_lever_look_pulls", "bot " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmd("quit"); RL.stage = 100; break
	}
}
Solo.tickFns.append(RLStep)

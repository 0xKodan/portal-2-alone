// mp_coop_teambts: the two circuit breaker levers must be pulled together (logic_coop_manager coopman_turret_door1).
// The human stands at lever 1 and stacks a wait and a lever (N, countdown ping, button ping on lever 2, N - see
// stack.nut); the bot (a little away) must walk to lever 2 and pull it when the countdown reaches zero, the moment the
// human pulls lever 1.
::TB <- { stage = 0, until = 0.0, t0 = 0.0, allTrue = false }
::TBOpen <- function() { TB.allTrue = true; SoloLog("TB: both levers down together") }
::TBStep <- function(t) {
	if (TB.stage >= 100) return
	if (Time() > 150) { SoloTest(false, "teambts_levers_watchdog", "stage " + TB.stage); SoloServerCmd("quit"); TB.stage = 100; return }
	if ((TB.stage == 0 && !SoloSettled()) || t < TB.until) return
	switch (TB.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		EntFire("coopman_turret_door1", "AddOutput", "OnChangeToAllTrue !self:RunScriptCode:TBOpen():0:-1")
		Solo.human.SetOrigin(Vector(1150, -3122, 5632)); Solo.human.SetVelocity(Vector(0, 0, 0))
		TB.stage = 1; TB.until = t + 1.0; break
	case 1:
		SoloTest(SoloLeverHint.shown == "", "lever_hint_hidden_away_from_levers", SoloLeverHint.shown)
		local l1 = Entities.FindByName(null, "lever_1-push_button_knob"), l2 = Entities.FindByName(null, "lever_2-push_button_knob")
		local hs = SoloSpotNear(l1.GetOrigin(), [36.0, 48.0, 64.0])
		local bs = SoloSpotNear(l2.GetOrigin(), [140.0, 180.0])
		SoloLog("TB levers " + SoloVecStr(l1.GetOrigin()) + " " + SoloVecStr(l2.GetOrigin()) + " human spot " + SoloVecStr(hs) + " bot start " + SoloVecStr(bs))
		Solo.human.SetOrigin(hs); Solo.human.SetVelocity(Vector(0, 0, 0))
		Solo.bot.SetOrigin(bs); Solo.bot.SetVelocity(Vector(0, 0, 0))
		TB.stage = 2; TB.until = t + 2.0; break
	case 2:
		SoloTest(SoloLeverHint.shown == "on", "lever_hint_shown_near_lever", SoloLeverHint.shown)
		local l1 = Entities.FindByName(null, "lever_1-push_button_knob"), l2 = Entities.FindByName(null, "lever_2-push_button_knob")
		SoloCmd_Stack()
		SoloTest(SoloStack.on, "stack_mode_on", "")
		SoloRadialDispatch({ cmd = "countdown", ent = -1, value = 0.0, pos = l1.GetOrigin(), normal = Vector(-1, 0, 0) })
		SoloRadialDispatch({ cmd = "button_press", ent = -1, value = 0.0, pos = l2.GetOrigin(), normal = Vector(-1, 0, 0) })
		SoloTest(SoloStack.items.len() == 2 && SoloBot.move == null, "stack_holds_the_pings", "items " + SoloStack.items.len())
		SoloCmd_Stack()
		SoloTest(SoloStack.run != null, "stack_runs", "")
		TB.t0 = t; TB.stage = 3; TB.until = t + 3.0; break
	case 3:   // zero: the human pulls lever 1
		EntFireByHandle(Entities.FindByName(null, "lever_1-push_button_knob"), "Use", "", 0, Solo.human, Solo.human)
		SoloLog("TB: human pulls lever 1 at " + (t - TB.t0))
		TB.stage = 4; TB.until = t + 2.5; break
	case 4:
		SoloTest(SoloStack.run == null && SoloStack.on && SoloStack.items.len() == 2, "stack_done_kept", "run " + SoloStack.run)
		SoloTest(TB.allTrue, "teambts_levers_together", "both down: " + TB.allTrue + " bot " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmd("screenshot")
		SoloServerCmdDelayed("quit", 0.5); TB.stage = 100; break
	}
}
Solo.tickFns.append(TBStep)

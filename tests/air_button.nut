// mp_coop_wall_intro: a button ping the bot cannot walk to stays armed; flying past the button presses it in the air.
::AB <- { stage = 0, until = 0.0, pressed = false }
::ABStep <- function(t) {
	if (t < AB.until) return
	switch (AB.stage) {
	case 0:
		if (!SoloSettled()) return
		local btn = Entities.FindByClassname(null, "prop_button")
		btn.ValidateScriptScope(); btn.GetScriptScope().ABPressed <- function() { ::AB.pressed = true; SoloLog("button OnPressed fired") }
		btn.ConnectOutput("OnPressed", "ABPressed")
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		SoloUseCancel(); SoloUse.reach = null
		SoloBotPressButton(btn)
		AB.btn <- btn
		AB.stage = 1; AB.until = t + 2.0; break
	case 1:
		SoloTest(SoloUse.reach != null && !AB.pressed, "air_button_armed", "reach " + SoloUse.reach + " pressed " + AB.pressed)
		SoloBotStop()   // walking moves must not disarm it
		local b = AB.btn.GetOrigin()
		Solo.bot.SetOrigin(Vector(b.x, b.y - 70, b.z - 160)); Solo.bot.SetVelocity(Vector(0, 0, 420))
		AB.stage = 2; AB.until = t + 1.5; break
	case 2:
		SoloTest(AB.pressed && SoloUse.reach == null, "air_button_pressed_in_flight", "pressed " + AB.pressed)
		SoloServerCmd("quit"); AB.stage = 9; break
	}
}
Solo.tickFns.append(ABStep)

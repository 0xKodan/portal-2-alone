// Verify the native ping targets and capture the menu wedges in mp_coop_paint_redirect.
::OldButtonMenu <- {
	stage = 0,
	until = 0.0,
	ping = null,
	targets = [
		{ name = "button_drop", screenshot = "radial_old_pedestal" },
		{ name = "paint_sprayer_button_2", screenshot = "radial_old_floor" }
	]
}

::OldButtonMenuStep <- function(t) {
	local test = OldButtonMenu
	if (test.stage >= 100) return
	if (Time() > 120) {
		SoloTest(false, "radial_old_buttons_watchdog", "stage " + test.stage)
		test.stage = 100
		SoloServerCmd("quit")
		return
	}
	if (t < test.until || (test.stage == 0 && !SoloSettled())) return
	local target = test.targets[test.stage / 6]
	local button = Entities.FindByName(null, target.name)
	switch (test.stage % 6) {
	case 0:
		local spot = button != null ? SoloSpotNear(button.GetOrigin(), [96.0, 120.0, 64.0]) : null
		if (spot == null) {
			SoloTest(false, target.screenshot, "no observation point for " + target.name)
			test.stage = 100
			SoloServerCmd("quit")
			return
		}
		if (test.stage == 0) {
			SoloServerCmd("stopvideos")
			SoloServerCmd("cmd1 god")
			::SoloFullscreen = true
			::SoloFullscreenT = 0.0
			::SoloRadialDispatch = function(sig) { OldButtonMenu.ping = sig }
		}
		test.ping = null
		Solo.human.SetOrigin(spot)
		Solo.human.SetVelocity(Vector(0, 0, 0))
		break
	case 1:
		local a = SoloVecAng(button.GetCenter() - Solo.human.EyePosition())
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		break
	case 2:
		SoloServerCmd("cmd1 +mouse_menu")
		break
	case 3:
		SoloServerCmd("jpeg " + target.screenshot + " 90")
		break
	case 4:
		SoloServerCmd("cmd1 -mouse_menu")
		break
	case 5:
		local hit = test.ping != null && test.ping.ent == SoloEntIndex(button)
		SoloTest(hit, target.screenshot + "_target", target.name)
		break
	}
	test.stage++
	test.until = t + 0.8
	if (test.stage == test.targets.len() * 6) {
		test.stage = 100
		SoloServerCmdDelayed("quit", 0.8)
	}
}
Solo.tickFns.append(OldButtonMenuStep)

// Run on mp_coop_tbeam_end with the bot on the upper platform from the F8 report.
::FV <- { stage = 0, until = 0.0 }
::FVStep <- function(t) {
	if (FV.stage == 100) return
	if (Time() > 100) {
		SoloTest(false, "funnel_vertical_entry_watchdog", "stage " + FV.stage)
		FV.stage = 100
		SoloServerCmd("quit")
		return
	}
	if (t < FV.until || (FV.stage == 0 && !SoloSettled())) return
	switch (FV.stage) {
	case 0:
		SoloServerCmd("stopvideos")
		SoloServerCmd("portal_place 2 0 1152 1408 894 90 0 0")
		SoloServerCmd("portal_place 2 1 -64 1312 512 0 90 0")
		Solo.bot.SetOrigin(Vector(1003.1, 1774.1, 640))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		FV.until = t + 2.0
		FV.stage++
		break
	case 1:
		SoloRadialDispatch({ cmd = "move_here", ent = -1, value = 0.0, pos = Vector(1152, 1463, 700), normal = Vector(0, 1, 0) })
		FV.until = t + 7.0
		FV.stage++
		break
	case 2:
		SoloTest(SoloFunnelInside(Solo.bot) != null, "funnel_vertical_entry_from_upper_platform", SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmdDelayed("quit", 0.6)
		FV.stage = 100
		break
	}
}
Solo.tickFns.append(FVStep)

// Replay the two portal pairs from the catapult_wall_intro report.
::PO <- { stage = 0, until = 0.0 }
::POStep <- function(t) {
	if (PO.stage >= 100) return
	if (t > 150) { SoloTest(false, "portal_overlap_watchdog", "stage " + PO.stage); SoloServerCmd("quit"); PO.stage = 100; return }
	if (t < PO.until || (PO.stage == 0 && !SoloSettled())) return
	local n = Vector(0, -1, 0)
	switch (PO.stage) {
	case 0:
		Solo.bot.SetOrigin(Vector(-1216, -32, -128))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		SoloTestPortal(Solo.bot, 0, Vector(-885.8, 32, -72), n)
		SoloTestPortal(Solo.bot, 1, Vector(-550.6, 384, -161.3), n)
		break
	case 1:
		SoloTestPortal(Solo.human, 0, Vector(-864, 32, -72), n)
		SoloTestPortal(Solo.human, 1, Vector(-485.1, 384, -156.1), n)
		break
	case 2:
		SoloCmd_Report()
		SoloBotCommandGoTo(Vector(-746.8, 326.4, -212))
		break
	case 3:
		if ((SoloBot.move != null || SoloPath.search != null) && t < PO.until + 25) return
		local o = Solo.bot.GetOrigin()
		SoloTest((o - Vector(-746.8, 326.4, -212)).Length() < 45, "portal_overlap_move_arrives", SoloVecStr(o))
		SoloCmd_Report()
		SoloServerCmd("jpeg portal_overlap 85")
		break
	case 4: SoloServerCmd("quit"); PO.stage = 100; return
	}
	PO.stage++
	PO.until = t + 1.0
}
Solo.tickFns.append(POStep)

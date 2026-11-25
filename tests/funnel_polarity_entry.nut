// Replay the F8 report in mp_coop_tbeam_polarity: the beam runs above the bot's platform.
::FPE <- { stage = 0, until = 0.0, cube = null }
::FPEStep <- function(t) {
	if (FPE.stage == 100) return
	if (Time() > 95) {
		SoloTest(false, "funnel_polarity_watchdog", "stage " + FPE.stage)
		SoloServerCmd("quit")
		FPE.stage = 100
		return
	}
	if (t < FPE.until || (FPE.stage == 0 && !SoloSettled())) return
	switch (FPE.stage) {
	case 0:
		SoloServerCmd("stopvideos")
		SoloServerCmd("cmd1 god")
		local group = SoloLinkageOf(Solo.human)
		SoloServerCmd(format("portal_place %d 0 704 -1246 64 0 90 0", group))
		SoloServerCmd(format("portal_place %d 1 -128 -1054.4 262.8 0 0 0", group))
		Solo.human.SetOrigin(Vector(179.9, -1054.7, -256))
		Solo.bot.SetOrigin(Vector(1048.6, -628, 128))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		FPE.until = t + 2
		FPE.stage = 1
		break
	case 1:
		FPE.cube = Entities.FindByName(null, "cube_dropper_box")
		if (FPE.cube != null) {
			FPE.cube.SetOrigin(Vector(1006, -592, 149))
			FPE.cube.SetVelocity(Vector(0, 0, 0))
			SoloBotFace(FPE.cube.GetCenter())
			EntFireByHandle(FPE.cube, "Use", "", 0.2, Solo.bot, Solo.bot)
		}
		FPE.until = t + 0.8
		FPE.stage = 2
		break
	case 2:
		local holding = FPE.cube != null && SoloHolding(FPE.cube)
		SoloTest(holding, "funnel_polarity_starts_with_cube", "" + FPE.cube)
		if (holding) SoloUse.held = FPE.cube
		SoloOnRadial(-1, "signify funnel_ride -1 0.00 1247.85 -1043.21 208.90 0.00 0.20 -0.98")
		FPE.until = t + 18
		FPE.stage = 3
		break
	case 3:
		local pos = Solo.bot.GetOrigin()
		local inf = SoloFunnelInside(Solo.bot)
		local entered = inf != null && (inf.seg.s - Vector(-128, -1054.4, 262.8)).Length() < 8
		SoloTest(entered, "funnel_polarity_boards_redirected_beam", SoloVecStr(pos))
		SoloTest(FPE.cube != null && FPE.cube.IsValid() && SoloHolding(FPE.cube), "funnel_polarity_keeps_cube", "" + FPE.cube)
		if (entered) {
			local vel = Solo.bot.GetVelocity()
			SoloOnRadial(-1, "signify funnel_ride -1 0.00 580.30 -1032.98 212.10 0.00 0.39 -0.92")
			local idle = SoloBot.move == null && SoloPath.search == null && SoloBot.pending == null
			SoloTest(idle && (Solo.bot.GetVelocity() - vel).Length() < 0.01, "funnel_polarity_repeat_ride_keeps_flow", SoloVecStr(pos))
		}
		if (!entered) SoloServerCmd("jpeg funnel_polarity_entry 90")
		SoloServerCmdDelayed("quit", 0.6)
		FPE.stage = 100
		break
	}
}
Solo.tickFns.append(FPEStep)

// mp_coop_tbeam_polarity2 (funnel_xfer's portals): hold a sideways key (-x, toward the vertical beam) in the horizontal
// beam mid-flow and pinned at its end wall; log how the body moves.
::FP <- { stage = 0, until = 0.0, t0 = 0.0, tag = "" }
::FPStep <- function(t) {
	if (FP.stage >= 100) return
	if (Time() > 100) { SoloTest(false, "fpin_watchdog", ""); FP.stage = 100; SoloServerCmd("quit"); return }
	if (FP.stage == 0 && !SoloSettled()) return
	local bot = Solo.bot
	if (FP.tag != "") {
		if (FP.tag == "midflow" || FP.tag == "pinned") SoloBotDriveWish(Vector(-175, 0, 0), 0)
		if (FP.tag == "setang" || FP.tag == "setangdown") {
			if (!("sa" in FP) || FP.sa != FP.tag) { FP.sa <- FP.tag; SoloBotCmd(FP.tag == "setang" ? "setang 0 180 0" : "setang 45 180 0"); SoloBotCmd("+forward") }
			SoloBotDrive(175.0, 0.0, 0, 999.0, 0.0)
		}
		if (((t - FP.t0) * 60).tointeger() % 6 == 0) SoloLog(format("fpin %s t=%.2f o %s v %s in %d", FP.tag, t - FP.t0, SoloVecStr(bot.GetOrigin()), SoloVecStr(bot.GetVelocity()), SoloFunnelInside(bot) != null ? 1 : 0))
	}
	if (t < FP.until) return
	switch (FP.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("stopvideos")
		SoloServerCmd("portal_place 1 0 -128 -1280 958 90 0 0")
		SoloServerCmd("portal_place 1 1 64 -162 64 0 270 0")
		FP.stage = 1; FP.until = t + 2.5; break
	case 1: bot.SetOrigin(Vector(64, -500, 28)); bot.SetVelocity(Vector(0, 0, 0)); FP.tag = "wait"; FP.t0 = t; FP.stage = 2; FP.until = t + 0.8; break
	case 2: FP.tag = "midflow"; FP.t0 = t; FP.stage = 3; FP.until = t + 2.0; break
	case 3: bot.SetOrigin(Vector(64, -1200, 28)); bot.SetVelocity(Vector(0, 0, 0)); FP.tag = "wait"; FP.t0 = t; FP.stage = 4; FP.until = t + 3.0; break
	case 4: FP.tag = "pinned"; FP.t0 = t; FP.stage = 5; FP.until = t + 3.0; break
	case 5: bot.SetOrigin(Vector(64, -500, 28)); bot.SetVelocity(Vector(0, 0, 0)); FP.tag = "wait"; FP.t0 = t; FP.stage = 6; FP.until = t + 0.8; break
	case 6: FP.tag = "setang"; FP.t0 = t; FP.stage = 7; FP.until = t + 2.0; break
	case 7: bot.SetOrigin(Vector(64, -500, 28)); bot.SetVelocity(Vector(0, 0, 0)); FP.tag = "wait"; FP.t0 = t; FP.stage = 8; FP.until = t + 0.8; break
	case 8: FP.tag = "setangdown"; FP.t0 = t; FP.stage = 9; FP.until = t + 2.0; break
	case 9: SoloBotCmd("-forward"); FP.tag = ""; SoloTest(true, "fpin_done", ""); SoloServerCmdDelayed("quit", 0.3); FP.stage = 100; break
	}
}
Solo.tickFns.append(FPStep)

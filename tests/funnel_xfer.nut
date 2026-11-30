// mp_coop_tbeam_polarity2 with the designer's portals (ceiling over the vertical funnel, wall portal the horizontal one
// comes out of): the bot riding the horizontal funnel, a ping on the vertical one - it must change into it. Also the
// path search's change edges (logged) from inside the horizontal funnel.
::FX <- { stage = 0, until = 0.0 }
::FXW <- function(t, s) { FX.until = t + s; FX.stage++ }
::FXStep <- function(t) {
	if (FX.stage < 100 && Time() > 120) { SoloTest(false, "funnel_xfer_watchdog", "stage " + FX.stage); SoloServerCmd("quit"); FX.stage = 100; return }
	if ((FX.stage == 0 && !SoloSettled()) || t < FX.until || FX.stage >= 100) return
	switch (FX.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("stopvideos")
		SoloServerCmd("portal_place 1 0 -128 -1280 958 90 0 0")
		SoloServerCmd("portal_place 1 1 64 -162 64 0 270 0")
		FXW(t, 2.5); break
	case 1:
		foreach (ch in SoloFunnelChains()) {
			local d = ""
			foreach (sg in ch) d += " " + sg.ent + " " + SoloVecStr(sg.s) + " f" + SoloVecStr(sg.f) + " len " + sg.len
			SoloLog("FX chain:" + d)
		}
		foreach (fe in SoloFunnelEdges()) SoloLog("FX edges: " + fe.exits.len() + " exits, " + fe.xfers.len() + " changes")
		Solo.bot.SetOrigin(Vector(64, -700, 28)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		FXW(t, 0.6); break
	case 2:
		SoloTest(SoloFunnelInside(Solo.bot) != null, "funnel_xfer_bot_in_horizontal", "bot " + SoloVecStr(Solo.bot.GetOrigin()))
		// The dedicated ride ping must switch segments even though the portal joins them.
		SoloOnRadial(-1, "signify funnel_ride -1 0.00 -140.11 -1226.35 96.68 -0.22 0.98 0.00")
		local move = SoloBot.move
		local switching = move != null && move.path[move.k].type == "funnel" && "xfer" in move.path[move.k].portal
		SoloTest(switching, "funnel_ride_starts_transfer", "bot " + SoloVecStr(Solo.bot.GetOrigin()))
		FXW(t, 10.0); break   // (native: it rides on until the vertical beam is level before crossing)
	case 3:
		local c = Solo.bot.GetOrigin() + Vector(0, 0, 36), inV = false
		foreach (sg in SoloFunnelSegs()) if (fabs(sg.f.z) > 0.7) {
			local a = SoloDot(c - sg.s, sg.f)
			if (a > 0 && a < sg.len && (c - (sg.s + sg.f * a)).Length() < SOLO_FUNNEL_R) inV = true
		}
		SoloTest(inV, "funnel_xfer_changed_into_vertical", "bot " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmd("jpeg funnel_xfer 85")
		SoloServerCmdDelayed("quit", 0.6); FX.stage = 100; break
	}
}
Solo.tickFns.append(FXStep)

// Replays move pings from a real play session on mp_coop_rat_maze (2026-11-06) that went wrong:
// wall pings above the yellow blocks, drops from the ledges. The bot must end where the ping floor point is.
::Y <- { stage = 0, until = 0.0, k = 0, dest = null, stuck = 0, cases = [
	// (cases that need the yellow blocks in other positions than at map start are left out)
	{ bot = Vector(-277.2, 592.0, -384), ping = Vector(-188.4, 608.0, -316.0), n = Vector(0, -1, 0) },
	{ bot = Vector(-843.8, 529.8, -384), ping = Vector(-638.1, 680.0, -268.0), n = Vector(0, -1, 0) }] }
::YStep <- function(t) {
	if ((Y.stage == 0 && !SoloSettled()) || t < Y.until || Y.stage >= 100) return   // later cases teleport: don't wait for 'settled'
	switch (Y.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		Solo.human.SetOrigin(Vector(-672.7, -10.0, -622)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Y.stage = 1; Y.until = t + 0.5; break
	case 1:
		if (Y.k >= Y.cases.len()) { Y.stage = 9; break }
		local c = Y.cases[Y.k]
		Solo.bot.SetOrigin(c.bot + Vector(0, 0, 4)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		SoloLog("case " + Y.k + " start; settled=" + SoloSettled() + " human " + SoloVecStr(Solo.human.GetOrigin()) + " parent " + Solo.human.GetMoveParent())
		Y.stage = 2; Y.until = t + 1.8; break
	case 2:
		if (!SoloSettled() && t < Y.until + 4) return   // let the teleported bot land first
		local c = Y.cases[Y.k]
		local sig = { cmd = "move_here", ent = -1, value = 0.0, pos = c.ping, normal = c.n }
		Y.dest = SoloPingFloorPoint(SoloSigPing(sig))
		::SoloStuckCount <- 0
		SoloLog("case " + Y.k + ": bot " + SoloVecStr(Solo.bot.GetOrigin()) + " ping " + SoloVecStr(c.ping) + " -> floor " + SoloVecStr(Y.dest))
		SoloRadialDispatch(sig)
		Y.stage = 3; Y.until = t + 0.5; break
	case 3:
		if ((SoloPath.search != null || SoloBot.move != null) && t < Y.until + 16) return
		local d = (Solo.bot.GetOrigin() - Y.dest).Length()
		SoloTest(d < 48, "ratmaze_case_" + Y.k, "bot " + SoloVecStr(Solo.bot.GetOrigin()) + " dest " + SoloVecStr(Y.dest) + " d " + d)
		Y.k++; Y.stage = 1; Y.until = t + 0.3; break
	case 9: SoloServerCmdDelayed("quit", 0.3); Y.stage = 100; break
	}
}
Solo.tickFns.append(YStep)

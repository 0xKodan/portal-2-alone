// Replay the lower bridge and bot portal pair from the wall block move ping.
::WBB <- { stage = 0, until = 0.0, goal = Vector(-6233.1, -1507.8, -1088.0) }
::WBBStep <- function(t) {
	if (WBB.stage >= 100) return
	if (t > 150) { SoloTest(false, "wall_block_bridge_watchdog", "stage " + WBB.stage); SoloServerCmd("quit"); WBB.stage = 100; return }
	if (t < WBB.until || (WBB.stage == 0 && !SoloSettled())) return
	switch (WBB.stage) {
	case 0:
		SoloTestPortal(Solo.human, 0, Vector(-5152, -1152, 64), Vector(-1, 0, 0))
		SoloTestPortal(Solo.human, 1, Vector(-5853.6, -1024, -701.3), Vector(0, -1, 0))
		WBB.until = SoloEntFloor.nextScan + 0.3
		break
	case 1:
		Solo.bot.SetOrigin(Vector(-5868.1, -1472.1, -733.2))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		SoloTestPortal(Solo.bot, 0, Vector(-5854.7, -1536, -696), Vector(0, 1, 0))
		SoloTestPortal(Solo.bot, 1, Vector(-6050.5, -1536, -967.4), Vector(0, 1, 0))
		WBB.until = t + 0.45
		break
	case 2:
		SoloBotCommandGoTo(WBB.goal)
		WBB.until = t + 10.0
		break
	case 3:
		local o = Solo.bot.GetOrigin()
		SoloTest((o - WBB.goal).Length() < 40, "wall_block_bridge_arrival", SoloVecStr(o))
		if ((o - WBB.goal).Length() >= 40) {
			SoloCmd_Report()
			SoloServerCmd("jpeg wall_block_bridge 85")
		}
		WBB.until = t + 0.5
		break
	case 4: SoloServerCmd("quit"); WBB.stage = 100; return
	}
	WBB.stage++
}
Solo.tickFns.append(WBBStep)

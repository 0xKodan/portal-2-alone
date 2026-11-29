// Replay the move ping from the side of the light bridge in mp_coop_catapult_2.
::CBJ <- { stage = 0, until = 0.0, goal = Vector(-168.6, 1302.8, 256.0) }
::CBJStep <- function(t) {
	if (CBJ.stage >= 100) return
	if (t > 150) { SoloTest(false, "catapult_bridge_jump_watchdog", "stage " + CBJ.stage); SoloServerCmd("quit"); CBJ.stage = 100; return }
	if (t < CBJ.until || (CBJ.stage == 0 && !SoloSettled())) return
	switch (CBJ.stage) {
	case 0:
		SoloTestPortal(Solo.human, 0, Vector(-1272, 448, 310.9), Vector(1, 0, 0))
		SoloTestPortal(Solo.human, 1, Vector(-331.3, 576, 312), Vector(0, 1, 0))
		CBJ.until = t + 1.0
		break
	case 1:
		Solo.bot.SetOrigin(Vector(-308.2, 1302.9, 282))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		CBJ.until = t + 0.5
		break
	case 2:
		SoloCmd_Report()
		for (local x = -308.2; x < -130; x += 8) {
			local f = SoloFindFloor(x, 1302.9, 328, -920)
			SoloLog(format("bridge probe %.1f: %s", x, f == null ? "-" : SoloVecStr(f)))
		}
		SoloBotCommandGoTo(CBJ.goal)
		CBJ.until = t + 6.0
		break
	case 3:
		local o = Solo.bot.GetOrigin()
		local ok = (o - CBJ.goal).Length() < 28
		SoloTest(ok, "catapult_bridge_jump", SoloVecStr(o))
		if (!ok) {
			SoloCmd_Report()
			SoloServerCmd("jpeg catapult_bridge_jump 85")
		}
		CBJ.until = t + 0.5
		break
	case 4: SoloServerCmd("quit"); CBJ.stage = 100; return
	}
	CBJ.stage++
}
Solo.tickFns.append(CBJStep)

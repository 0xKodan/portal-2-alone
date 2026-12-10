// mp_coop_catapult_2: the user's dumps - the light bridge out of the wall portal by the exit ledge, the bot on it and a
// move ping on the ledge across a gap at about the same height (the bridge 24u higher). A low ceiling over the ledge
// made the leap's head check refuse it, so the bot stopped at the bridge edge. Two bridge spots: x -287.2 (65u gap)
// and x -315 (the first dump, ~93u gap).
::CBJ <- { stage = 0, until = 0.0, k = 0, cases = [
	{ portal = Vector(-287.2, 576, 312), bot = Vector(-300.8, 1339.5, 282), goal = Vector(-139.8, 1321.2, 256.0) },
	{ portal = Vector(-315.0, 576, 312), bot = Vector(-300.8, 1339.5, 282), goal = Vector(-122.7, 1330.4, 256.0) }
] }
::CBJStep <- function(t) {
	if (CBJ.stage >= 100) return
	if (t > 150) { SoloTest(false, "catapult_bridge_jump_watchdog", "stage " + CBJ.stage); SoloServerCmd("quit"); CBJ.stage = 100; return }
	if (t < CBJ.until || (CBJ.stage == 0 && !SoloSettled())) return
	local c = CBJ.cases[CBJ.k]
	switch (CBJ.stage) {
	case 0:
		SoloTestPortal(Solo.human, 0, Vector(-1272, 448, 310.9), Vector(1, 0, 0))
		SoloTestPortal(Solo.human, 1, c.portal, Vector(0, 1, 0))
		CBJ.until = t + 1.0
		break
	case 1:
		Solo.bot.SetOrigin(c.bot)
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		CBJ.until = t + 0.8
		break
	case 2:
		for (local x = c.bot.x; x < c.goal.x; x += 8) {
			local f = SoloFindFloor(x, c.bot.y, 328, -920)
			local up = SoloTrace(Vector(x, c.bot.y, 300), Vector(x, c.bot.y, 520), null)
			SoloLog(format("bridge probe %.1f: floor %s ceiling %s", x, f == null ? "-" : SoloVecStr(f), up.hit ? format("%.1f", up.pos.z) : "-"))
		}
		SoloServerCmd(format("cmd1 solo_path_dbg %.1f %.1f 60", c.bot.x + 24, c.bot.y))
		SoloBotCommandGoTo(c.goal)
		CBJ.until = t + 7.0
		break
	case 3:
		local o = Solo.bot.GetOrigin()
		local ok = SoloFlat(o - c.goal).Length() < 40 && fabs(o.z - c.goal.z) < 12
		SoloTest(ok, "catapult_bridge_jump_" + CBJ.k, SoloVecStr(o))
		if (!ok) {
			SoloCmd_Report()
			SoloServerCmd("jpeg catapult_bridge_jump_" + CBJ.k + " 85")
		}
		CBJ.until = t + 0.5
		break
	case 4:
		CBJ.k++
		if (CBJ.k < CBJ.cases.len()) { CBJ.stage = 0; return }
		SoloServerCmd("quit"); CBJ.stage = 100; return
	}
	CBJ.stage++
}
Solo.tickFns.append(CBJStep)

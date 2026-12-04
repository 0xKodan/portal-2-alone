// mp_coop_catapult_2: the bot on the light bridge does not find the gap jump to the window ledge.
// Logs every check of the drop branch and SoloPathLeaps from the bridge edge, then replays the move ping.
::CBP <- { stage = 0, until = 0.0, start = Vector(-277.1, 1368.9, 282), goal = Vector(-130.3, 1371.9, 256.0) }
::CBPProbe <- function(p) {
	local d = Vector(1, 0, 0), len = SOLO_CELL
	local c = p + d * len
	local f = SoloFindFloor(c.x, c.y, p.z + SOLO_JUMP_UP + 4, p.z - SOLO_MAX_DROP)
	SoloLog("probe from " + SoloVecStr(p) + " next " + (f == null ? "-" : SoloVecStr(f)))
	if (f != null) {
		SoloLog(format("probe drop: clear %s room %s hazard %s plate %s", SoloClearBetween(p, f, 0) + "", SoloDropRoom(p, f) + "",
			SoloInHazard(f) + "", SoloCrossesPlateZone(p, f) + ""))
	}
	local gapZ = f == null ? -100000.0 : f.z
	for (local n = 2; n <= 6; n++) {
		local cc = p + d * (len * n)
		local ff = SoloFindFloor(cc.x, cc.y, p.z + SOLO_STEP_UP + 2, p.z - SOLO_MAX_DROP)
		if (ff == null) { SoloLog("probe leap " + n + ": no floor"); continue }
		local h = p.z - ff.z, L = SoloFlat(ff - p).Length(), r = SoloLeapRange(h)
		local needJump = r.walk * 0.8 < L - len * 0.5
		local head = SoloTrace(Vector(p.x, p.y, p.z + SOLO_HEAD), Vector(cc.x, cc.y, p.z + SOLO_HEAD + 48), SoloIgnore())
		SoloLog(format("probe leap %d: f %s low %s L %.1f walk %.1f jump %.1f need %s clear %s head %s (%.2f) hazard %s plate %s funnel %s",
			n, SoloVecStr(ff), (ff.z < gapZ + SOLO_JUMP_UP) + "", L, r.walk, r.jump, needJump + "",
			SoloClearBetween(p, ff, h < 0 ? -h + 4 : 0) + "", head.hit + "", head.hit ? head.frac : 1.0,
			SoloInHazard(ff) + "", SoloCrossesPlateZone(p, ff) + "", "?"))
	}
}
::CBPStep <- function(t) {
	if (CBP.stage >= 100) return
	if (t > 150) { SoloTest(false, "catapult_bridge_probe_watchdog", "stage " + CBP.stage); SoloServerCmd("quit"); CBP.stage = 100; return }
	if (t < CBP.until || (CBP.stage == 0 && !SoloSettled())) return
	switch (CBP.stage) {
	case 0:
		SoloTestPortal(Solo.human, 0, Vector(-1272, 448, 310.9), Vector(1, 0, 0))
		SoloTestPortal(Solo.human, 1, Vector(-296.6, 576, 312), Vector(0, 1, 0))
		CBP.until = t + 1.0
		break
	case 1:
		Solo.bot.SetOrigin(CBP.start)
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		CBP.until = t + 0.5
		break
	case 2:
		SoloCmd_Report()
		local o = Solo.bot.GetOrigin()
		CBPProbe(SoloFindFloor(o.x, o.y, o.z + 8, o.z - 40))
		CBPProbe(SoloFindFloor(-301.1, 1368.9, 290, 240))
		SoloBotCommandGoTo(CBP.goal)
		CBP.until = t + 8.0
		break
	case 3:
		local o = Solo.bot.GetOrigin()
		local ok = (o - CBP.goal).Length() < 40
		SoloTest(ok, "catapult_bridge_probe", SoloVecStr(o))
		CBP.until = t + 0.5
		break
	case 4: SoloServerCmd("quit"); CBP.stage = 100; return
	}
	CBP.stage++
}
Solo.tickFns.append(CBPStep)

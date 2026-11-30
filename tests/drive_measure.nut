// Measure the bot's native movement (solo_botdrive) on flat floor: ground acceleration / top speed, stopping, whether
// the move's view angles turn the visible head, moving along the move angles, jump height, air control, half key.
// Run: ./tools/test.ps1 -Name drive_measure -Map mp_coop_doors -TimeoutSec 120
::DM <- { stage = 0, until = 0.0, t0 = 0.0, p0 = null, dir = null, eye0 = null, lastLog = 0.0, maxZ = 0.0, phase = "", startPos = null }

::DMLog <- function(t, tag) {
	local bot = Solo.bot, v = bot.GetVelocity(), o = bot.GetOrigin()
	SoloLog(format("dm %s t=%.3f pos %s v %s hs=%.1f ground=%d eye=%s", tag, t - DM.t0, SoloVecStr(o - DM.startPos), SoloVecStr(v),
		SoloFlat(v).Length(), SoloOnGround(bot) ? 1 : 0, SoloVecStr(SoloEyeAngles("bot"))))
}
// The longest free horizontal direction from p (body-height trace)
::DMOpenDir <- function(p) {
	local best = null, bestL = 0.0
	for (local i = 0; i < 16; i++) {
		local a = i * PI / 8.0, d = Vector(cos(a), sin(a), 0)
		local s = p + Vector(0, 0, 20), tr = SoloTrace(s, s + d * 1000, Solo.bot)
		local l = tr.hit ? tr.frac * 1000 : 1000.0
		if (best == null || l > bestL) { best = d; bestL = l }
	}
	SoloLog(format("dm open dir %s free %.0f", SoloVecStr(best), bestL))
	return best
}
::DMNext <- function(t, phase, secs) { DM.phase = phase; DM.t0 = t; DM.until = t + secs; DM.startPos = Solo.bot.GetOrigin() }
::DMReset <- function() {
	Solo.bot.SetOrigin(DM.p0); Solo.bot.SetVelocity(Vector(0, 0, 0))
}
::DMStep <- function(t) {
	if (DM.stage >= 100) return
	if (Time() > 110) { SoloTest(false, "drive_measure_watchdog", "stage " + DM.stage); DM.stage = 100; SoloServerCmd("quit"); return }
	if (DM.stage == 0 && !SoloSettled()) return
	local bot = Solo.bot
	// sample every tick while a phase runs
	if (DM.phase != "") DMLog(t, DM.phase)
	if (t < DM.until) {
		// keep driving during timed phases
		if (DM.phase == "accel" || DM.phase == "turn1") SoloBotDriveWish(DM.dir * 175.0, 0)
		else if (DM.phase == "turn2") SoloBotDriveWish(DM.dir * -175.0, 0)
		else if (DM.phase == "half") SoloBotDriveWish(DM.dir * 80.0, 0)
		else if (DM.phase == "yawonly") SoloBotDrive(0.0, 0.0, 0, 0.0, DM.eye0.y + 90.0)
		else if (DM.phase == "look") SoloBotDriveLook(Vector(-DM.dir.y, DM.dir.x, 0), 175.0, 0)
		else if (DM.phase == "airside") {
			if (SoloOnGround(bot) && t - DM.t0 > 0.1) { DM.until = t; return }
			SoloBotDriveWish(Vector(-DM.dir.y, DM.dir.x, 0) * 175.0, 0)
		}
		else if (DM.phase == "airback") {
			if (SoloOnGround(bot) && t - DM.t0 > 0.1) { DM.until = t; return }
			SoloBotDriveWish(DM.dir * -175.0, 0)
		}
		else if (DM.phase == "jump" || DM.phase == "stop") { if (DM.phase == "jump" && SoloOnGround(bot) && t - DM.t0 > 0.15) DM.until = t }
		return
	}
	switch (DM.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		SoloBot.move = null
		DM.p0 = bot.GetOrigin()
		DM.dir = DMOpenDir(DM.p0)
		DM.stage = 1; DM.until = t + 0.5; break
	case 1: DMNext(t, "accel", 1.2); DM.stage = 2; break
	case 2: DMNext(t, "stop", 1.0); DM.stage = 3; break
	case 3: DMReset(); DM.phase = ""; DM.eye0 = SoloEyeAngles("bot"); DM.stage = 4; DM.until = t + 0.3; break
	case 4: DMNext(t, "yawonly", 0.6); DM.stage = 5; break
	case 5:
		DM.phase = ""
		SoloLog("dm yawonly: eye before " + SoloVecStr(DM.eye0) + " after " + SoloVecStr(SoloEyeAngles("bot")))
		DMReset(); DM.stage = 6; DM.until = t + 0.5; break
	case 6: DMNext(t, "look", 0.8); DM.stage = 7; break
	case 7: DM.phase = ""; SoloLog("dm look: eye " + SoloVecStr(SoloEyeAngles("bot"))); DMReset(); DM.stage = 8; DM.until = t + 0.6; break
	case 8: SoloBotDriveJump(Vector(0, 0, 0)); DMNext(t, "jump", 2.0); DM.stage = 9; break
	case 9: DM.phase = ""; DMReset(); DM.stage = 10; DM.until = t + 0.6; break
	// running jump, then side key in the air
	case 10: DMNext(t, "turn1", 0.8); DM.stage = 11; break
	case 11: SoloBotDriveJump(DM.dir * 175.0); DMNext(t, "airside", 2.0); DM.stage = 12; break
	case 12: DMNext(t, "stop", 0.6); DM.stage = 13; break
	case 13: DM.phase = ""; DMReset(); DM.stage = 14; DM.until = t + 0.6; break
	case 14: DMNext(t, "turn1", 0.8); DM.stage = 15; break
	case 15: SoloBotDriveJump(DM.dir * 175.0); DMNext(t, "airback", 2.0); DM.stage = 16; break
	case 16: DMNext(t, "stop", 0.6); DM.stage = 17; break
	case 17: DM.phase = ""; DMReset(); DM.stage = 18; DM.until = t + 0.6; break
	// reversing at full speed
	case 18: DMNext(t, "turn1", 0.8); DM.stage = 19; break
	case 19: DMNext(t, "turn2", 0.8); DM.stage = 20; break
	case 20: DMNext(t, "stop", 0.6); DM.stage = 21; break
	case 21: DM.phase = ""; DMReset(); DM.stage = 22; DM.until = t + 0.6; break
	case 22: DMNext(t, "half", 1.0); DM.stage = 23; break
	case 23: DMNext(t, "stop", 0.6); DM.stage = 24; break
	case 24:
		DM.phase = ""
		SoloTest(true, "drive_measure_done", "")
		SoloServerCmdDelayed("quit", 0.3); DM.stage = 100; break
	}
}
Solo.tickFns.append(DMStep)

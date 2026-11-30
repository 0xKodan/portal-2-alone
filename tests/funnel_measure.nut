// Measure native movement inside a funnel (mp_coop_tbeam_end, the horizontal beam out of the wall portal):
// with no input, and holding forward while looking along / against the flow, up, down, sideways, sideways-down.
// Also: does the move's view angle (solo_botdrive pitch/yaw) turn the visible head, and does the world-frame wish
// (pitch 998) walk along world x whatever the head's yaw.
// Run: ./tools/test.ps1 -Name funnel_measure -Map mp_coop_tbeam_end -TimeoutSec 120
::FM <- { stage = 0, until = 0.0, t0 = 0.0, phase = "", look = null, start = null, startPos = null, flow = null, k = 0 }
::FM_PHASES <- ["idle", "along", "against", "up", "down", "side", "sidedown", "sideup"]

::FMLog <- function(t) {
	local bot = Solo.bot, v = bot.GetVelocity(), o = bot.GetOrigin(), inf = SoloFunnelInside(bot)
	SoloLog(format("fm %s t=%.3f pos %s v %s in=%d eye=%s", FM.phase, t - FM.t0, SoloVecStr(o - FM.startPos), SoloVecStr(v),
		inf != null ? 1 : 0, SoloVecStr(SoloEyeAngles("bot"))))
}
::FMNext <- function(t, phase, secs) { FM.phase = phase; FM.t0 = t; FM.until = t + secs; FM.startPos = Solo.bot.GetOrigin() }
::FMLookDir <- function(phase) {
	local f = FM.flow, s = SoloNorm(Vector(-f.y, f.x, 0)), up = Vector(0, 0, 1)
	if (phase == "along") return f
	if (phase == "against") return f * -1
	if (phase == "up") return up
	if (phase == "down") return up * -1
	if (phase == "side") return s
	if (phase == "sidedown") return SoloNorm(s - up)
	if (phase == "sideup") return SoloNorm(s + up)
	return null
}
::FMStep <- function(t) {
	if (FM.stage >= 100) return
	if (Time() > 110) { SoloTest(false, "funnel_measure_watchdog", "stage " + FM.stage); FM.stage = 100; SoloServerCmd("quit"); return }
	if (FM.stage == 0 && !SoloSettled()) return
	local bot = Solo.bot
	if (FM.phase != "" && (FM.k++ % 3) == 0) FMLog(t)
	if (t < FM.until) {
		if (FM.phase == "worldx") SoloBotDriveWish(Vector(175, 0, 0), 0)
		else if (FM.phase == "yawonly") SoloBotDrive(0.0, 0.0, 0, 0.0, 135.0)
		else if (FM.look != null && t - FM.t0 > 0.0) SoloBotDriveLook(FM.look, 175.0, 0)
		return
	}
	switch (FM.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("stopvideos")
		SoloBot.move = null
		SoloBotCmd("setang 0 45 0")
		FM.stage = 1; FM.until = t + 0.5; break
	case 1:
		SoloLog("fm eye after snap 45: " + SoloVecStr(SoloEyeAngles("bot")))
		FMNext(t, "worldx", 0.5); FM.stage = 2; break
	case 2: FMNext(t, "yawonly", 0.5); FM.stage = 3; break
	case 3:
		FM.phase = ""
		SoloLog("fm eye after yaw-only drive to 135: " + SoloVecStr(SoloEyeAngles("bot")))
		SoloServerCmd("portal_place 2 0 1152 1408 894 90 0 0")
		SoloServerCmd("portal_place 2 1 768 1024 768 0 270 0")
		FM.stage = 4; FM.until = t + 1.5; break
	case 4:
		foreach (ch in SoloFunnelChains()) foreach (sg in ch) SoloLog("fm seg s " + SoloVecStr(sg.s) + " f " + SoloVecStr(sg.f) + " len " + sg.len)
		local ch0 = SoloFunnelChains()
		local best = null
		foreach (ch in ch0) foreach (sg in ch) if (fabs(sg.f.z) < 0.2 && sg.len > 300 && (best == null || sg.len > best.len)) best = sg
		if (best == null) { SoloTest(false, "funnel_measure_seg", ""); FM.stage = 99; break }
		FM.start = best.s + best.f * 120.0 - Vector(0, 0, 36); FM.flow = best.f
		bot.SetOrigin(FM.start); bot.SetVelocity(Vector(0, 0, 0))
		FM.stage = 5; FM.until = t + 0.5; break
	case 5:
		local inf = SoloFunnelInside(bot)
		SoloLog("fm settled at " + SoloVecStr(bot.GetOrigin()) + " inside " + (inf != null) + " v " + SoloVecStr(bot.GetVelocity()))
		FM.stage = 10; FM.k = 0; break
	default:
		if (FM.stage >= 10 && FM.stage < 10 + FM_PHASES.len() * 2) {
			local i = (FM.stage - 10) / 2
			if ((FM.stage - 10) % 2 == 0) {
				// back to the start, held still for a moment so the beam takes it
				FM.phase = ""; FM.look = null
				bot.SetOrigin(FM.start); bot.SetVelocity(Vector(0, 0, 0))
				FM.until = t + 0.6
			} else {
				FM.look = FMLookDir(FM_PHASES[i])
				FMNext(t, FM_PHASES[i], 1.5)
			}
			FM.stage++
			break
		}
		if (FM.stage < 99) { FM.stage = 99; break }
		FM.phase = ""
		SoloTest(true, "funnel_measure_done", "")
		SoloServerCmdDelayed("quit", 0.3); FM.stage = 100; break
	}
}
Solo.tickFns.append(FMStep)

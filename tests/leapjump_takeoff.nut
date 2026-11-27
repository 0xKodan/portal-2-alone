// mp_coop_paint_walljumps: the play-session case - bot at (378.7 -6 0) sent past the diagonal leapjump onto the
// raised floor (282.7 186 16.8). Logs the bot's motion around the take-off: it should be a plain jump, no shove.
::LJ <- { stage = 0, until = 0.0, t0 = 0.0, jt = -1.0, lastV = null, maxDv = 0.0 }
if (!("SoloLogOrig" in getroottable())) ::SoloLogOrig <- SoloLog
::SoloLog <- function(m) { if (m.find("jump at the edge") != null && LJ.jt < 0) LJ.jt = Time(); SoloLogOrig(m) }
::LJStep <- function(t) {
	if (t > 150) { SoloTest(false, "leapjump_takeoff", "watchdog"); SoloServerCmd("quit"); LJ.stage = 9; return }
	if (LJ.stage == 2 && LJ.jt >= 0 && t - LJ.jt < 1.2) {
		local v = Solo.bot.GetVelocity()
		SoloLog(format("LJ t+%.3f org %s vel (%.0f %.0f %.0f) ground %d yaw %.0f", t - LJ.jt, SoloVecStr(Solo.bot.GetOrigin()), v.x, v.y, v.z, SoloOnGround(Solo.bot) ? 1 : 0, Solo.bot.GetAngles().y))
		if (LJ.lastV != null) { local d = SoloFlat(v - LJ.lastV).Length(); if (d > LJ.maxDv) LJ.maxDv = d }
		LJ.lastV = v
	} else if (LJ.stage == 2 && LJ.jt < 0) {
		local v = Solo.bot.GetVelocity()
		SoloLog(format("LJ pre org %s vel (%.0f %.0f %.0f) yaw %.0f", SoloVecStr(Solo.bot.GetOrigin()), v.x, v.y, v.z, Solo.bot.GetAngles().y))
	}
	if (LJ.stage == 0 && !SoloSettled()) return
	if (t < LJ.until) return
	switch (LJ.stage) {
	case 0:
		Solo.bot.SetOrigin(Vector(378.7, -6, 2)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		LJ.stage = 1; LJ.until = t + 1.0; break
	case 1:
		LJ.t0 = t
		SoloBotCommandGoTo(Vector(282.7, 474, 16.8))
		LJ.stage = 2; LJ.until = t + 0.5; break
	case 2:
		if ((SoloPath.search != null || SoloBot.move != null) && t < LJ.t0 + 20) return
		local o = Solo.bot.GetOrigin()
		SoloTest(LJ.jt >= 0 && o.z > 10, "leapjump_takeoff", format("jumped %d, max flat dv/tick %.0f, bot %s", LJ.jt >= 0 ? 1 : 0, LJ.maxDv, SoloVecStr(o)))
		SoloServerCmd("quit"); LJ.stage = 9; break
	}
}
Solo.tickFns.append(LJStep)

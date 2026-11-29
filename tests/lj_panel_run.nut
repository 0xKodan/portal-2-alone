// Run on mp_coop_paint_longjump_intro, the last room: the run across the three swinging floor panels to the levers.
// The panels are never all up at once: 1 up, 2 up, 1 down, 3 up, 2 down, 3 down (the player's description; the
// times below are a plausible spacing, not measured). Pinged before the panels come up, the bot has to go as far as
// it can, wait in front of the next panel, set off the moment it is up, and be at the lever end of panel 3 before
// it drops. Two runs: the three moves stacked, and a single move ping at the lever end.
::LjRun <- { stage = 0, until = 0.0, t0 = 0.0, nextLog = 0.0, fell = false, reached = null, run = 0, pulled = null,
	front = Vector(-470, -1690, 897) }   // lever 1's lane (a grating hangs over y -1632)
::LJ_DROP3 <- 8.2

// the lever pull shows as its knob (a func_door_rotating) opening
if (!("SoloLogOrig" in getroottable())) ::SoloLogOrig <- SoloLog
::SoloLog <- function(msg) {
	if (msg.find("door open") != null && msg.find("lever2push_button_knob") != null && LjRun.pulled == null && LjRun.stage == 2)
		LjRun.pulled = Time() - LjRun.t0
	SoloLogOrig(msg)
}

::LjRunMove <- function(p) {
	return { cmd = "move_here", ent = -1, value = 0.0, pos = p, normal = Vector(0, 0, 1), funnelEnt = null }
}
::LjRunPanels <- function() {
	local up = function(n, d) { EntFire("rot_door_floor_" + n, "SetSpeed", "650", d); EntFire("rot_door_floor_" + n, "Close", "", d + 0.01) }
	local down = function(n, d) { EntFire("rot_door_floor_" + n, "SetSpeed", "2500", d); EntFire("rot_door_floor_" + n, "Open", "", d + 0.01) }
	up(1, 1.0); up(2, 2.5); down(1, 3.6); up(3, 4.2); down(2, 5.8); down(3, LJ_DROP3)
}

::LjRunTick <- function(t) {
	local s = LjRun
	if (s.stage == 100) return
	if (t > 160) { SoloTest(false, "ljrun_watchdog", "stage " + s.stage); SoloServerCmd("quit"); s.stage = 100; return }
	if (s.stage == 2 && t >= s.nextLog) {
		s.nextLog = t + 0.25
		local o = Solo.bot.GetOrigin()
		local hold = ("panelWait" in SoloBot) && SoloBot.panelWait != null
		SoloLog(format("ljrun%d t+%.2f bot %s move=%s hold=%s", s.run, t - s.t0, SoloVecStr(o), SoloBot.move != null ? "yes" : "no", "" + hold))
		if (o.z < 820 && !s.fell && s.reached == null) { s.fell = true; SoloLog(format("ljrun: fell at t+%.2f", t - s.t0)) }
		if (s.reached == null && !s.fell && SoloFlat(o - s.front).Length() < 48 && o.z > 880) s.reached = t - s.t0
	}
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		SoloServerCmd("volume 0")
		Solo.human.SetOrigin(Vector(640, -1560, 900))
		Solo.bot.SetOrigin(Vector(530, -1670, 900))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		s.stage = 1; s.until = t + 1.5; break
	case 1:
		s.fell = false; s.reached = null; s.pulled = null
		if (s.run == 0) {
			// as stacked in play (2026-11-28 dumps): the two gratings in lever 1's lane, then a ping at lever 2 (the other lane: the way turns in front of the hanging grating)
			SoloStack.items = [LjRunMove(Vector(189.7, -1704, 896)), LjRunMove(Vector(-185.7, -1704, 896)),
				{ cmd = "look", ent = -1, value = 0.0, pos = Vector(-512, -1544.5, 939.1), normal = Vector(1, 0, 0) }]
			SoloStackStart()
		} else SoloRadialDo(LjRunMove(s.front))
		s.t0 = t
		LjRunPanels()
		s.stage = 2; s.until = t + LJ_DROP3 + 2.0; break
	case 2:
		local name = s.run == 0 ? "ljrun_stack" : "ljrun_single"
		SoloLog(format("ljrun%d: reached %s, pulled %s, fell %s", s.run, s.reached == null ? "never" : format("t+%.2f", s.reached),
			s.pulled == null ? "never" : format("t+%.2f", s.pulled), "" + s.fell))
		if (s.run == 0) SoloTest(s.pulled != null && s.pulled < LJ_DROP3, name, s.pulled == null ? "lever never pulled" : format("lever pulled t+%.2f (panel 3 drops at t+%.1f)", s.pulled, LJ_DROP3))
		else SoloTest(s.reached != null && s.reached < LJ_DROP3, name, s.reached == null ? "never reached" : format("t+%.2f (panel 3 drops at t+%.1f)", s.reached, LJ_DROP3))
		SoloStackClear("test"); SoloBotStop()
		if (++s.run >= 2) { SoloServerCmd("quit"); s.stage = 100; break }
		Solo.bot.SetOrigin(Vector(530, -1670, 900))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		s.stage = 1; s.until = t + 2.0; break
	}
}
Solo.tickFns.append(LjRunTick)

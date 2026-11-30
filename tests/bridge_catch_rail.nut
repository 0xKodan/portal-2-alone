// Run on mp_coop_bridge_catch: the bot walks from the start room to the pedestal button behind the railings
// (invisible player clips around the pit). It must keep its body off the railings the whole way, corners included.
::BcRail <- { stage = 0, until = 0.0, t0 = 0.0, minGap = 999.0, minAt = null, slow = 0, lastSpeed = 0.0 }

// gap between the bot's body (16u half-width) and the nearest railing clip at knee height
::BcRailGap <- function(o) {
	local best = 999.0
	foreach (r in SoloWorldClipRecs()) {
		if (r.minz > o.z + 30 || r.maxz < o.z + 10) continue
		if (r.maxx < 100 || r.minx > 420 || r.maxy < 1100 || r.miny > 1420) continue
		local dx = o.x < r.minx ? r.minx - o.x : (o.x > r.maxx ? o.x - r.maxx : 0.0)
		local dy = o.y < r.miny ? r.miny - o.y : (o.y > r.maxy ? o.y - r.maxy : 0.0)
		// the body is a box: its gap to a box is the larger axis gap
		local g = (dx > dy ? dx : dy) - 16.0
		if (g < best) best = g
	}
	return best
}

::BcRailTick <- function(t) {
	local s = BcRail
	if (s.stage == 100) return
	if (t > 120) {
		SoloTest(false, "bridge_catch_rail_watchdog", "stage " + s.stage)
		SoloServerCmd("volume 0.025"); SoloServerCmd("quit"); s.stage = 100; return
	}
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		SoloServerCmd("volume 0")
		Solo.human.SetOrigin(Vector(-167, 945, 4))
		Solo.bot.SetOrigin(Vector(-416, 384, 134))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		s.stage = 1; s.until = t + 1.0; break
	case 1:
		if (!SoloOnGround(Solo.bot)) { s.until = t + 0.2; return }
		local btn = null, e = null
		while ((e = Entities.FindByClassname(e, "prop_button")) != null)
			if ((e.GetOrigin() - Vector(144, 1344, 9)).Length() < 40) btn = e
		s.btn <- btn
		SoloBotPressButton(btn)
		s.t0 = t
		s.stage = 2; s.until = t + 0.1; break
	case 2:
		local o = Solo.bot.GetOrigin(), g = BcRailGap(o), v = Solo.bot.GetVelocity()
		if (g < s.minGap) { s.minGap = g; s.minAt = o }
		local sp = SoloFlat(v).Length()
		// a bump: walking speed suddenly lost near a railing
		if (SoloBot.move != null && g < 8.0 && s.lastSpeed > 150 && sp < s.lastSpeed * 0.6) {
			s.slow++
			SoloLog(format("test: bump at %s gap %.1f speed %.0f -> %.0f", SoloVecStr(o), g, s.lastSpeed, sp))
		}
		s.lastSpeed = sp
		if ((SoloPath.search != null || SoloBot.move != null) && t - s.t0 < 40) { s.until = t + 0.05; return }
		local near = (SoloFlat(o - Vector(144, 1344, 0))).Length()
		local ok = s.minGap >= 4.0 && s.slow == 0 && near < 80
		SoloTest(ok, "bridge_catch_rail", format("min gap %.1f at %s, bumps %d, end %s (%.0fu from button)",
			s.minGap, s.minAt == null ? "-" : SoloVecStr(s.minAt), s.slow, SoloVecStr(o), near))
		SoloServerCmd("volume 0.025"); SoloServerCmd("quit"); s.stage = 100
	}
}
Solo.tickFns.append(BcRailTick)

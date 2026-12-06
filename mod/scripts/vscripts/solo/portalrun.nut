// A painted runway into a wall portal. A facing pair can return the bot to
// the same runway repeatedly, until one end of the pair gets repositioned.
::SoloPortalRunProbes <- {}

::SoloPortalRunRoute <- function(entry, from) {
	if (!entry.IsValid() || !(entry in SoloPortal.info) || !SoloPortalOpen(entry)) return null
	local info = SoloPortal.info[entry], exit = SoloPortalOfGroup(info.group, 1 - info.idx)
	if (exit == null || !exit.IsValid() || !SoloPortalOpen(exit)) return null
	local a = entry.GetOrigin(), b = exit.GetOrigin(), n = entry.GetForwardVector(), q = exit.GetForwardVector()
	if (fabs(n.z) > 0.15) return null
	local end = SoloFindFloor(a.x + n.x * 28, a.y + n.y * 28, a.z - 24, a.z - 84)
	if (end == null) return null
	// from == null: the loop alone, wherever the bot is (it walks to the start first)
	if (from != null) {
		if (fabs(from.z - end.z) > SOLO_STEP_UP) return null
		local toward = SoloNorm(SoloFlat(end - from)), dist = SoloFlat(end - from).Length()
		if (dist > 640 || SoloDot(SoloFlat(from - a), n) < 0 ||
			(dist > 16 && SoloDot(toward, n) > -0.45)) return null
	}
	local along = SoloNorm(SoloFlat(a - b)), span = SoloFlat(a - b).Length()
	local loop = span >= 96 && span <= 672 && fabs(a.z - b.z) < 24 &&
		SoloDot(along, n) < -0.94 && SoloDot(along, q) > 0.94
	if (!loop && (q.z < 0.30 || from == null)) return null
	local start = from
	if (loop) {
		start = SoloFindFloor(b.x + q.x * 28, b.y + q.y * 28, b.z - 24, b.z - 84)
		if (start == null || fabs(start.z - end.z) > SOLO_STEP_UP) return null
	}
	if ((from != null && !SoloWalkableWide(from, end)) || (loop && !SoloWalkableWide(start, end))) return null
	return { entry = entry, exit = exit, loop = loop, start = start, end = end, a = a,
		entryKey = SoloPortalKey(entry), exitKey = SoloPortalKey(exit) }
}

::SoloPortalRunProbe <- function(route, t) {
	local entry = route.entry
	local p = null
	if (entry in SoloPortalRunProbes) {
		local last = SoloPortalRunProbes[entry]
		if (last.entryKey == route.entryKey && last.exitKey == route.exitKey &&
			(last.start - route.start).Length() < 48) {
			if (t - last.sent < 0.6) return last
			p = last
		}
	}
	local points = []
	local d = route.end - route.start
	local count = (d.Length() / 32.0).tointeger() + 1
	if (count > SOLO_GEL_BATCH) count = SOLO_GEL_BATCH
	for (local i = 0; i < count; i++) {
		local at = route.start + d * ((i + 0.5) / count)
		local f = SoloPropulsionFloor(at, at.z)
		if (f != null) points.append({ pos = f })
	}
	if (p == null) {
		p = { entryKey = route.entryKey, exitKey = route.exitKey, start = route.start,
			sent = t, id = 0, pending = [], samples = [], paint = 0, painted = null }
		SoloPortalRunProbes[entry] <- p
	}
	// Keep the last result while refreshing the same runway. A pending reply
	// should not briefly hide and re-show the instructor hint.
	if (points.len() > 0) SoloGelSend(p, t, points)
	else {
		p.sent = t; p.pending = []; p.samples = []; p.paint = 0; p.painted = false
	}
	return p
}

::SoloPortalRunPaintDone <- function(id, mask) {
	foreach (p in SoloPortalRunProbes) {
		if (p.id != id || p.pending.len() == 0) continue
		local painted = 0
		foreach (i, point in p.pending) if ((mask & (2 << (i * 2))) != 0) painted++
		p.painted = painted >= (p.pending.len() > 3 ? 2 : 1)
		p.samples = p.pending; p.paint = mask
		p.pending = []
		return
	}
}

::SoloPortalRunPing <- function(portal) { return SoloPortalRunPingAt(portal, true) }

::SoloPortalRunPingAt <- function(portal, approach) {
	if (!SoloGelAvailable() || !SoloSettled()) return false
	local route = SoloPortalRunRoute(portal, SoloBotFloor())
	if (route == null) {
		// A loop the bot is not standing in front of (mp_coop_paint_speed_catch: the pair sits in a corridor far
		// from the bot): walk to the loop's start in front of the exit, then run it from there.
		if (!approach) return false
		route = SoloPortalRunRoute(portal, null)
		if (route == null) return false
		if (SoloPortalRunProbe(route, Time()).painted == false) return false
		SoloLog("propulsion portal: walking to the loop start " + SoloVecStr(route.start))
		SoloBotGoToThen(route.start, null, function(ok) : (portal) {
			if (!ok) return
			if (!SoloPortalRunPingAt(portal, false)) SoloBotEnterPortal(portal)
		})
		SoloHud("봇: 가속 루프 시작점으로 이동", 1.2)
		return true
	}
	local t = Time(), probe = SoloPortalRunProbe(route, t)
	if (probe.painted == false) return false
	SoloBotStop()
	SoloBotFollow([{ pos = route.a, type = "portal", portal = portal }], route.a, null)
	route.probe <- probe
	route.phase <- "probe"
	route.laps <- 0
	SoloBot.move.portalRun <- route
	return true
}

// A crossing moves the bot from immediately in front of the entry to the front
// of the current exit. Checking both portals rules out ordinary high-speed motion.
::SoloPortalRunCrossed <- function(m, o, v, t) {
	local assist = SoloBot.act != null && ("back" in SoloBot.act) && SoloBot.act.back != null
	if (assist || (o - m.lastOrg).Length() <= 48 + v.Length() * (t - m.lastCheckT)) return false
	local r = m.portalRun
	local height = Vector(0, 0, 36)
	local before = m.lastOrg + height - r.entry.GetOrigin(), after = o + height - r.exit.GetOrigin()
	if (before.Length() > 112 || after.Length() > 112 ||
		SoloDot(before, r.entry.GetForwardVector()) < -24 || SoloDot(after, r.exit.GetForwardVector()) < -24) return false
	if (r.loop && SoloPortalKey(r.exit) == r.exitKey) {
		r.laps++
		m.wpT0 = t
		SoloPropulsionAfterPortal(m, t, v)
		if ("pjT" in m) delete m.pjT
		SoloLog("propulsion portal: lap " + r.laps + " at " + SoloFlat(v).Length())
	} else {
		r.phase = "flight"; m.wpT0 = t
		SoloLog("propulsion portal: launched at " + SoloVecStr(o) + " v " + SoloVecStr(v))
	}
	return true
}

::SoloPortalRunTick <- function(t, m) {
	local r = m.portalRun, bot = Solo.bot
	local o = bot.GetOrigin(), v = bot.GetVelocity()
	if (bot.GetHealth() <= 0 || bot.GetMoveParent() != null) { SoloBot.move = null; return }
	if (r.phase == "flight") {
		if (v.z <= 0 && SoloGelGroundContact(o)) {
			r.phase = "landed"
			SoloBot.move = null
			SoloLog("propulsion portal: landed at " + SoloVecStr(o) + " v " + SoloVecStr(v))
		} else if (t - m.wpT0 > 6.0) SoloBot.move = null
		return
	}
	if (!r.entry.IsValid() || !r.exit.IsValid() || !SoloPortalOpen(r.entry) || !SoloPortalOpen(r.exit)) {
		SoloBotMoveFail("portal_closed", "봇: 포탈이 닫힘"); return
	}
	if (r.phase == "probe") {
		if (r.probe.painted == null && t - r.probe.sent < 0.35) return
		if (!r.probe.painted) { SoloBotEnterPortal(r.entry); return }
		r.phase = "run"; m.wpT0 = t
		m.lastOrg = o; m.lastCheckT = t
		SoloLog("propulsion portal: " + (r.loop ? "loop" : "fling") + " via " + SoloVecStr(r.a))
	}
	if (r.loop && SoloPortalKey(r.entry) != r.entryKey && SoloPortalKey(r.exit) == r.exitKey) {
		// Either portal may be the one the player moves. Run back into the remaining one.
		local old = r.entry
		r.entry = r.exit; r.exit = old
		r.entryKey = r.exitKey; r.exitKey = ""
		m.wpT0 = t
		if ("speedRun" in m) delete m.speedRun
	}
	if (SoloPortalKey(r.entry) != r.entryKey || t - m.wpT0 > 6.0) {
		SoloBotMoveFail("portal_enter_fail", "봇이 포탈에 못 들어감"); return
	}
	local crossed = SoloPortalRunCrossed(m, o, v, t)
	m.lastOrg = o; m.lastCheckT = t
	if (crossed) return
	SoloBotPortalStep(t, m, r.entry, o, v, !r.loop || SoloPortalKey(r.exit) != r.exitKey)
}

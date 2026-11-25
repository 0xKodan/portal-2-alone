// Sample the live world paintmap in batches as A* expands floor cells.
::SOLO_GEL_BATCH <- 12
::SOLO_GEL_SPEED <- 485.0 // bounce_paint_min_speed defaults to 500; leave a margin for the hull and tick timing
::SoloGelBatchId <- 0

::SoloGelAvailable <- function() {
	return GetMapName().find("mp_coop_paint_") == 0 ||
		Entities.FindByClassname(null, "info_paint_sprayer") != null
}

::SoloGelSearchInit <- function(s) {
	if (!SoloGelAvailable()) return
	s.gel <- { queue = [], pending = [], nodes = [], id = 0, sent = 0.0, direction = 0, runway = null }
}

::SoloGelSearchReady <- function(s, t) {
	if (!("gel" in s) || s.gel.pending.len() == 0) return true
	if (t - s.gel.sent < 0.5) return false
	SoloLog("gel probe: no plugin response, continuing with ordinary movement")
	delete s.gel
	return true
}

::SoloGelQueue <- function(s, cur) {
	if (!("gel" in s)) return
	local z = Vector(0, 0, 3)
	local tr = SoloTrace(cur.pos + z, cur.pos - z, SoloIgnore())
	if (tr.hit && tr.frac > 0 && fabs(tr.pos.z - cur.pos.z) < 2) s.gel.queue.append(cur)
}

::SoloGelFlush <- function(s, t, force) {
	if (!("gel" in s)) return false
	local g = s.gel, count = g.queue.len()
	if (count == 0 || (!force && count < SOLO_GEL_BATCH)) return false
	SoloGelSend(g, t, g.queue)
	g.queue = []
	return true
}

::SoloGelSend <- function(g, t, points) {
	::SoloGelBatchId += 1
	g.id = ::SoloGelBatchId
	g.pending = points
	g.sent = t
	local cmd = "cmd1 solo_gel_probe " + g.id
	foreach (n in g.pending) cmd += format(" %.2f %.2f %.2f", n.pos.x, n.pos.y, n.pos.z)
	SoloServerCmd(cmd)
}

::SoloGelProbeDone <- function(id, mask) {
	local m = SoloBot.move
	if (m != null && ("gelProbe" in m) && m.gelProbe.id == id) m.gelProbe.paint = mask
	if (m != null && ("speedRun" in m)) {
		local r = m.speedRun
		if (r.id == id && r.pending.len() > 0) {
			r.samples = r.pending
			r.paint = mask
			r.pending = []
		}
	}
	local s = SoloPath.search
	if (s == null || !("gel" in s) || id != s.gel.id) return
	local g = s.gel
	if (g.runway != null) g.runway.paint <- mask
	else foreach (i, n in g.pending) {
		local paint = (mask >> (i * 2)) & 3
		if (paint != 0) g.nodes.append({ node = n, paint = paint })
	}
	g.pending = []
}

::SoloGelMovementProbe <- function(m, t, points) {
	if (!("gelProbe" in m) || m.gelProbe.k != m.k) {
		m.gelProbe <- { k = m.k, id = 0, pending = [], sent = t, paint = null }
		SoloGelSend(m.gelProbe, t, points)
	}
	return m.gelProbe
}

::SoloGelGroundContact <- function(o) {
	local f = SoloFindFloor(o.x, o.y, o.z + 4, o.z - 7)
	return f != null && fabs(f.z - o.z) <= 4
}

// Validate the feet/head and both sides along the planned arc, including any vertical rise before steering.
::SoloGelArcClear <- function(s, from, to, flight, delay, vz) {
	local delta = SoloFlat(to - from), dir = SoloNorm(delta)
	local side = Vector(-dir.y, dir.x, 0) * SOLO_HALF
	local prev = from
	for (local i = 1; i <= 12; i++) {
		local t = flight * (i / 12.0)
		local fraction = t <= delay ? 0.0 : (t - delay) / (flight - delay)
		local p = from + delta * fraction + Vector(0, 0, vz * t - SOLO_GRAVITY * t * t * 0.5)
		if (SoloInHazard(p) || SoloPathCrossesFunnel(s, prev, p)) return false
		foreach (z in [4.0, 68.0]) {
			local a = prev + Vector(0, 0, z), b = p + Vector(0, 0, z)
			if (SoloSegmentBlocked(a, b) || SoloSegmentInEntSolid(a, b, 0.0)) return false
			foreach (off in [Vector(0, 0, 0), side, side * -1]) {
				if (SoloTrace(a + off, b + off, SoloIgnore()).hit) return false
			}
		}
		prev = p
	}
	return true
}

::SoloGelExpandNext <- function(s, t) {
	if (!("gel" in s)) return false
	local g = s.gel
	if (g.runway != null) {
		local runway = g.runway
		g.runway = null
		SoloPropulsionLandings(s, runway)
		return true
	}
	if (g.nodes.len() == 0) return false
	local entry = g.nodes[0], dir = SOLO_DIRS[g.direction]
	if (++g.direction >= SOLO_DIRS.len()) { g.direction = 0; g.nodes.remove(0) }
	if ((entry.paint & 1) != 0) SoloBounceLandings(s, entry.node, dir)
	if ((entry.paint & 2) != 0) {
		local runway = SoloPropulsionRunway(s, entry.node, dir)
		if (runway != null) {
			g.runway = runway
			SoloGelSend(g, t, runway.samples)
		}
	}
	return true
}

::SoloBounceLandings <- function(s, cur, dir) {
	local p = cur.pos
	local ceiling = p.z + SOLO_GEL_SPEED * SOLO_GEL_SPEED / (2.0 * SOLO_GRAVITY)
	foreach (distance in [48.0, 72.0, 96.0, 144.0, 192.0, 240.0, 264.0]) {
		local q = p + dir * distance
		local f = SoloFindFloor(q.x, q.y, ceiling, p.z - 100.0)
		if (f == null || SoloKey(f) in s.closed || SoloInHazard(f)) continue
		local rise = f.z - p.z
		if (rise <= SOLO_JUMP_UP && (distance < 144.0 || SoloWalkable(p, f))) continue
		local flight = SoloFallTime(SOLO_GEL_SPEED, -rise)
		local delay = rise > SOLO_JUMP_UP ? (2.0 * SOLO_GEL_SPEED / SOLO_GRAVITY - flight + 0.05) : 0.0
		if (flight <= delay || distance > SOLO_WALK_SPEED * (flight - delay)) continue
		if (!SoloGelArcClear(s, p, f, flight, delay, SOLO_GEL_SPEED)) continue
		SoloPathPush(s, cur, f, distance + 90.0, "gel", null, { takeoff = p, delay = delay })
		break
	}
}

::SoloBotGelTick <- function(t, m, wp, o, v) {
	local bot = Solo.bot, takeoff = wp.gel.takeoff
	if (t - m.wpT0 > 5.0) { SoloBotMoveDone(false, "봇: 파란 젤 점프 실패"); return }
	if (!("gelMove" in m) || m.gelMove.k != m.k) m.gelMove <- { k = m.k, launched = null }
	local g = m.gelMove
	if (g.launched == null) {
		local d = SoloFlat(takeoff - o), distance = d.Length()
		if (distance > 5) {
			local speed = distance * 9.0
			local want = SoloNorm(d) * (speed < SOLO_WALK_SPEED ? speed : SOLO_WALK_SPEED)
			bot.SetVelocity(Vector(want.x, want.y, v.z))
			return
		}
		if (!SoloOnGround(bot) || fabs(o.z - takeoff.z) > 6) return
		bot.SetVelocity(Vector(0, 0, v.z))
		local check = SoloGelMovementProbe(m, t, [{ pos = Vector(o.x, o.y, takeoff.z) }])
		if (check.paint != null && (check.paint & 1) != 0) {
			bot.SetVelocity(Vector(0, 0, SOLO_GEL_SPEED))
			g.launched = t
			SoloLog("gel: bounce " + SoloVecStr(o) + " -> " + SoloVecStr(wp.pos) + " vz=" + SOLO_GEL_SPEED)
		} else if (check.paint != null || t - check.sent > 0.5) {
			SoloBotMoveDone(false, "봇: 출발점에서 파란 젤 반동을 얻지 못함")
		}
		return
	}
	local d = SoloFlat(wp.pos - o)
	if (v.z < 10 && fabs(o.z - wp.pos.z) <= 8 && d.Length() < 24 && SoloGelGroundContact(o)) {
		m.k++; m.wpT0 = t; m.jumped = false; m.lastCheckT = t; m.lastCheckPos = o
		return
	}
	if (t - g.launched < wp.gel.delay) { bot.SetVelocity(Vector(0, 0, v.z)); return }
	local remaining = SoloFallTime(v.z, o.z - wp.pos.z)
	local speed = remaining > 0.03 ? d.Length() / remaining : SOLO_WALK_SPEED
	local want = SoloNorm(d) * (speed < SOLO_WALK_SPEED ? speed : SOLO_WALK_SPEED)
	bot.SetVelocity(Vector(want.x, want.y, v.z))
}

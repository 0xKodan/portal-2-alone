// Long jump: a flat strip of propulsion paint that runs straight into bounce paint. Running the strip builds up
// speed, the first bounce contact throws the body up while it keeps all of that speed, and the arc carries it far
// over a gap (mp_coop_paint_longjump_intro). The bot runs it with real forward input so the engine's speed paint and
// bounce decide the launch; in the air the script only trims the horizontal speed toward the planned landing.
//
// Measured in mp_coop_paint_longjump_intro (tests/longjump_native.nut): ~290u of speed paint took the held key from
// 175 to 550 (the stock 500 u/s^2), the bounce gave vz 490 at the first blue contact, and the 550 stayed all the way
// through the air (no air drag) - landing ~900u further on at the same height.
::SOLO_LONGJUMP_VZ <- 490.0
::SOLO_LONGJUMP_MIN_ORANGE <- 72.0
::SOLO_LONGJUMP_TRIM_LO <- 0.80   // air trim: what the script may take off the natural speed ...
::SOLO_LONGJUMP_TRIM_HI <- 1.12   // ... or add, like a player's air control (the landing sits inside the far edge)

::SoloLongjumpSpeed <- function(orange) {
	local e = SOLO_WALK_SPEED * SOLO_WALK_SPEED + 2.0 * SOLO_PROPULSION_ACCEL * orange
	if (e > SOLO_PROPULSION_MAX * SOLO_PROPULSION_MAX) e = SOLO_PROPULSION_MAX * SOLO_PROPULSION_MAX
	return sqrt(e)
}

// The flight is long and fast, and landing platforms can be broken walkway props with bent pieces sticking up at
// their ends (mp_coop_paint_longjump_intro): sweep the whole box - its corners and front, at the feet, waist and
// head - along the arc. The script's trims keep the horizontal speed uniform, so the planned arc is the flown one.
::SoloLongjumpArcClear <- function(s, from, to, flight, vz) {
	local delta = SoloFlat(to - from), dir = SoloNorm(delta)
	local side = Vector(-dir.y, dir.x, 0) * SOLO_HALF, front = dir * SOLO_HALF
	// (a thin handrail fits between the centre line and a side at 16: mp_coop_paint_longjump_intro's walkway)
	local offsets = [Vector(0, 0, 0), side, side * -1, side * 0.5, side * -0.5, front, front + side, front - side]
	local prev = from, steps = 24
	for (local i = 1; i <= steps; i++) {
		local t = flight * (i.tofloat() / steps)
		local p = from + delta * (i.tofloat() / steps) + Vector(0, 0, vz * t - SOLO_GRAVITY * t * t * 0.5)
		if (SoloInHazard(p) || SoloPathCrossesFunnel(s, prev, p, null)) return false
		foreach (z in [6.0, 36.0, 70.0]) {
			local a = prev + Vector(0, 0, z), b = p + Vector(0, 0, z)
			if (z != 36.0 && (SoloSegmentBlocked(a, b) || SoloSegmentInEntSolid(a, b, 0.0))) return false
			foreach (off in offsets) if (SoloTrace(a + off, b + off, SoloIgnore()).hit) return false
		}
		prev = p
	}
	return true
}

// Paint of the search's probed floor cells (only painted ones are recorded: anything else counts as unknown/bare).
::SoloLongjumpPaintAt <- function(s, pos) {
	if (!("gel" in s) || !("paintAt" in s.gel)) return 0
	local key = SoloKey(pos)
	return key in s.gel.paintAt ? s.gel.paintAt[key] : 0
}

// `blue` is a probed bounce-paint node. Walk back against `dir` over the cells the search already probed: a run of
// propulsion paint right behind it makes a long jump runway ending at its edge.
// Returns true when the jump went into the search, an array of cell keys when the runway is there but the search has
// not reached its start yet (any of them in s.best: try again), null otherwise.
::SoloLongjumpLandings <- function(s, blue, dir) {
	local p = blue.pos, step = fabs(dir.x) > 0.1 && fabs(dir.y) > 0.1 ? SOLO_CELL * 1.4142 : SOLO_CELL
	local cells = [], last = p, gap = 0
	for (local k = 1; k <= 40; k++) {
		local f = SoloPropulsionFloor(p - dir * (step * k), last.z)
		if (f == null || fabs(f.z - last.z) > SOLO_STEP_UP || SoloInHazard(f)) break
		local paint = SoloLongjumpPaintAt(s, f)
		if (k == 1 && (paint & 2) == 0) return   // not the edge where the speed strip meets the bounce paint
		if ((paint & 2) != 0) { cells.append(f); gap = 0 }
		else if ((paint & 1) != 0 || ++gap > 1) break   // blotchy hand paint: one bare cell is still the same strip
		last = f
	}
	if (cells.len() == 0) return
	local orange = cells.len() * step
	if (orange < SOLO_LONGJUMP_MIN_ORANGE) return
	// start a cell behind the strip (the held key reaches walking speed there), on a node the search reached
	local back = cells[cells.len() - 1], start = SoloPropulsionFloor(back - dir * step, back.z)
	local wait = [SoloKey(back)]
	if (start != null && fabs(start.z - back.z) <= SOLO_STEP_UP) wait.append(SoloKey(start))
	if (start == null || fabs(start.z - back.z) > SOLO_STEP_UP || !(SoloKey(start) in s.best)) start = back
	local startKey = SoloKey(start)
	if (!(startKey in s.best)) return wait
	local from = s.best[startKey]
	local h = SoloLongjumpSpeed(orange), vz = SOLO_LONGJUMP_VZ
	local takeoff = p - dir * (step * 0.5)
	// live check at run time: the strip (evenly thinned) and the bounce cell
	local samples = [], n = cells.len() < 10 ? cells.len() : 10
	for (local i = 0; i < n; i++) samples.append({ pos = cells[(i * cells.len() / n).tointeger()] })
	samples.append({ pos = p })
	// A wall across the run that the map fix says throws the arc back (repulsion gel on it): the landing is behind
	// the runway, up where the rebound carries the body (mp_coop_2paints_1bridge's exit platform).
	if ("rebound" in s.gel && s.gel.rebound != null && ("paint" in s.gel.rebound)) {
		local rb = s.gel.rebound.plan(s.gel.rebound.paint, p, dir, h)
		if (rb != null && !(SoloKey(rb.land) in s.closed)) {
			local run = { start = start, dir = dir, takeoff = takeoff, blue = p, orange = orange, h = h, vz = vz,
				flight = rb.flight, samples = samples, rebound = rb }
			SoloLog(format("longjump: runway %s -> bounce %s (%.0fu of speed paint, ~%.0f u/s) -> rebound off the wall at x %.0f -> landing %s",
				SoloVecStr(start), SoloVecStr(p), orange, h, rb.wallX, SoloVecStr(rb.land)))
			SoloPathPush(s, from, rb.land, (p - start).Length() * 0.65 + (rb.land - p).Length() + 120.0, "longjump", null, run)
			return true
		}
	}
	local above = takeoff.z + vz * vz / (2.0 * SOLO_GRAVITY), below = takeoff.z - 400.0
	local far = h * SOLO_LONGJUMP_TRIM_HI * SoloFallTime(vz, takeoff.z - below)
	local best = null
	for (local d = floor(far / 16.0) * 16.0; d >= 144.0; d -= 16.0) {
		local q = takeoff + dir * d
		local f = SoloFindFloor(q.x, q.y, above, below)
		if (f == null || SoloKey(f) in s.closed || SoloInHazard(f)) continue
		local flight = SoloFallTime(vz, takeoff.z - f.z)
		if (flight <= 0) continue
		local natural = h * flight
		if (d > natural * SOLO_LONGJUMP_TRIM_HI || d < natural * SOLO_LONGJUMP_TRIM_LO) continue
		if (SoloWalkable(p, f)) continue   // no gap: plain walking gets there
		// room for the whole body on both sides of the landing point along the flight: a landing at the very edge
		// meets the platform's side instead when the run comes out a little slower than planned
		local inside = true
		foreach (o in [-40.0, 24.0]) {
			local g = SoloFindFloor(f.x + dir.x * o, f.y + dir.y * o, f.z + SOLO_STEP_UP, f.z - SOLO_STEP_UP)
			if (g == null) inside = false
		}
		if (!inside) continue
		// and across it: a narrow walkway's handrails must not be under the body's sides
		local waist = f + Vector(0, 0, 36), across = Vector(-dir.y, dir.x, 0) * (SOLO_HALF + 6)
		if (SoloTrace(waist, waist + across, SoloIgnore()).hit || SoloTrace(waist, waist - across, SoloIgnore()).hit) continue
		local score = fabs(d - natural) + (f - s.goal).Length() * 0.25
		if (best != null && score >= best.score) continue
		if (!SoloLongjumpArcClear(s, takeoff, f, flight, vz)) continue
		best = { f = f, d = d, flight = flight, natural = natural, score = score }
	}
	if (best == null) {
		SoloLog(format("longjump: runway into bounce %s (%.0fu of speed paint, ~%.0f u/s) has no landing in reach",
			SoloVecStr(p), orange, h))
		return
	}
	if ((best.f - s.goal).Length() >= (p - s.goal).Length() - SOLO_CELL) return
	local run = { start = start, dir = dir, takeoff = takeoff, blue = p, orange = orange, h = h, vz = vz,
		flight = best.flight, samples = samples }
	SoloLog(format("longjump: runway %s -> bounce %s (%.0fu of speed paint, ~%.0f u/s) -> landing %s (%.0fu, natural %.0fu)",
		SoloVecStr(start), SoloVecStr(p), orange, h, SoloVecStr(best.f), best.d, best.natural))
	SoloPathPush(s, from, best.f, (p - start).Length() * 0.65 + best.d * SOLO_WALK_SPEED / h + 60.0, "longjump", null, run)
	return true
}

// A long jump the native search found (path.nut SoloPathNativeEnd, waypoint type 11): [11, land xyz, start xyz, dir xy,
// blue xyz, orange, h, flight, cells, gapLo, gapHi]. The strip's cells are counted back from the bounce cell the way
// SoloLongjumpLandings walks them; bit k-1 of the gap masks (k 1..20, 21..40) marks a bare one. The live check before
// the run asks the same thinned strip cells and the bounce cell.
::SoloLongjumpNativeRun <- function(raw) {
	if (raw.len() < 18) return null
	local start = Vector(raw[4], raw[5], raw[6]), dir = Vector(raw[7], raw[8], 0), p = Vector(raw[9], raw[10], raw[11])
	local count = raw[15].tointeger(), gapLo = raw[16].tointeger(), gapHi = raw[17].tointeger()
	local step = fabs(dir.x) > 0.1 && fabs(dir.y) > 0.1 ? SOLO_CELL * 1.4142 : SOLO_CELL
	local cells = [], last = p
	for (local k = 1; k <= count; k++) {
		local f = SoloPropulsionFloor(p - dir * (step * k), last.z)
		if (f == null) break
		last = f
		local bare = k <= 20 ? (gapLo & (1 << (k - 1))) != 0 : (gapHi & (1 << (k - 21))) != 0
		if (!bare) cells.append(f)
	}
	if (cells.len() == 0) { SoloLog("path native: long jump strip has no floor in the script"); return null }
	local samples = [], n = cells.len() < 10 ? cells.len() : 10
	for (local i = 0; i < n; i++) samples.append({ pos = cells[(i * cells.len() / n).tointeger()] })
	samples.append({ pos = p })
	return { start = start, dir = dir, takeoff = p - dir * (step * 0.5), blue = p, orange = raw[12].tofloat(),
		h = raw[13].tofloat(), vz = SOLO_LONGJUMP_VZ, flight = raw[14].tofloat(), samples = samples }
}

// ---- Runways the map fix names: searched first ----------------------------------------------------------------------
// Found the ordinary way, a runway comes up only once the search has walked onto its bounce cells and probed the strip
// behind them, a dozen cells per round trip, eight directions per painted cell: in mp_coop_paint_longjump_intro (the
// only way on is the long jump) that took 10-20 s and 700-1500 nodes. A map fix can name the lanes instead
// (::SoloMapLongjumps(from, goal) -> [{ a, b }], a straight lane along x or y on SOLO_CELL points, `a` at the run-up
// end, `b` past the bounce end). Their paint is probed before the search starts; where a propulsion strip runs into
// bounce paint the long jump is offered as soon as the search reaches the strip's start - no paint, no jump.
::SoloLongjumpSeedInit <- function(s) {
	if (::SoloMapLongjumps == null || s.goalWaypoint != null) return
	local lanes = ::SoloMapLongjumps(s.open[0].pos, s.goal)
	if (lanes == null || lanes.len() == 0) return
	local cells = []
	foreach (li, lane in lanes) {
		local d = SoloFlat(lane.b - lane.a), dir = SoloNorm(d), n = (d.Length() / SOLO_CELL).tointeger()
		for (local i = 0; i <= n; i++) {
			local f = SoloPropulsionFloor(lane.a + dir * (SOLO_CELL * i), lane.a.z)
			if (f != null) cells.append({ pos = f, lane = li, paint = 0 })
		}
	}
	if (cells.len() == 0) return
	s.gel.seed <- { lanes = lanes, cells = cells, next = 0, batch = null, edges = null }
}

// Probe the lanes' paint, a batch per round trip; false while that goes on.
::SoloLongjumpSeedReady <- function(s, g, t) {
	if (!("seed" in g) || g.seed.edges != null) return true
	local sd = g.seed
	if (sd.next < sd.cells.len()) {
		local end = sd.next + SOLO_GEL_BATCH < sd.cells.len() ? sd.next + SOLO_GEL_BATCH : sd.cells.len()
		sd.batch = sd.cells.slice(sd.next, end)
		sd.next = end
		SoloGelSend(g, t, sd.batch)
		return false
	}
	// every lane cell that is bounce paint right after propulsion paint: a runway's edge (the walk back decides the rest)
	sd.edges = []
	for (local i = 1; i < sd.cells.len(); i++) {
		local c = sd.cells[i], b = sd.cells[i - 1]
		if (c.lane != b.lane || (c.paint & 1) == 0 || (b.paint & 2) == 0) continue
		local lane = sd.lanes[c.lane]
		sd.edges.append({ node = { pos = c.pos }, dir = SoloNorm(SoloFlat(lane.b - lane.a)), wait = null })
	}
	local painted = 0
	foreach (c in sd.cells) if (c.paint != 0) painted++
	SoloLog(format("longjump: map runway lanes - %d cells, %d painted, %d runway edge(s)", sd.cells.len(), painted, sd.edges.len()))
	return true
}

::SoloLongjumpSeedProbeDone <- function(g, mask) {
	if (!("seed" in g) || g.seed.batch == null) return false
	foreach (i, c in g.seed.batch) {
		c.paint = (mask >> (i * 2)) & 3
		if (c.paint != 0) g.paintAt[SoloKey(c.pos)] <- c.paint
	}
	g.seed.batch = null
	return true
}

// Offer each runway's jump once the search has reached its start (before any other gel work); true when it did work.
::SoloLongjumpSeedStep <- function(s) {
	local g = s.gel
	if (!("seed" in g) || g.seed.edges == null) return false
	local edges = g.seed.edges
	for (local i = 0; i < edges.len(); i++) {
		local e = edges[i]
		if (e.wait != null) {
			local reached = false
			foreach (k in e.wait) if (k in s.best) reached = true
			if (!reached) continue
		}
		local r = SoloLongjumpLandings(s, e.node, e.dir)
		if (typeof r == "array") e.wait = r
		else edges.remove(i)
		return true
	}
	return false
}

::SoloLongjumpHolding <- function() {
	local m = SoloBot.move
	return m != null && ("longjump" in m) && m.longjump.held
}

::SoloLongjumpSteer <- function(lj, o, aim) {
	local d = SoloFlat(aim - o)
	if (d.Length() < 16) return
	local yaw = SoloVecAng(d)[1]
	if (lj.yaw != null && fabs(yaw - lj.yaw) < 0.5) return
	lj.yaw = yaw
	SoloBotCmd(format("setang 0 %.2f 0", yaw))
}

::SoloBotLongjumpTick <- function(t, m, wp, o, v) {
	local bot = Solo.bot, r = wp.gel
	if (!("longjump" in m) || m.longjump.k != m.k)
		m.longjump <- { k = m.k, phase = "align", t0 = t, held = false, yaw = null, probe = null, launch = null, speed = 0.0 }
	local lj = m.longjump
	local fail = function(msg) : (lj) {
		if (lj.held) { lj.held = false; SoloBotHoldForward(false) }
		SoloBotMoveFail("no_path", msg)
	}
	if (lj.phase == "align") {
		local d = SoloFlat(r.start - o), distance = d.Length()
		if (t - lj.t0 > 4.0) { fail("봇: 롱점프 출발점에 못 감"); return }
		if (distance > 6 || !SoloOnGround(bot)) {
			local speed = distance * 9.0
			local want = SoloNorm(d) * (speed < SOLO_WALK_SPEED ? speed : SOLO_WALK_SPEED)
			SoloBotVel(Vector(want.x, want.y, v.z))
			return
		}
		SoloBotVel(Vector(0, 0, v.z))
		lj.probe = { id = 0, pending = [], sent = t, paint = null }
		SoloGelSend(lj.probe, t, r.samples)
		SoloLongjumpSteer(lj, o, r.takeoff + r.dir * 400)
		lj.phase = "probe"; lj.t0 = t
		return
	}
	if (lj.phase == "probe") {
		SoloBotVel(Vector(0, 0, v.z))
		if (lj.probe.paint == null) {
			if (t - lj.t0 < 0.5) return
			fail("봇: 롱점프 활주로의 젤을 확인하지 못함"); return
		}
		local mask = lj.probe.paint, n = r.samples.len(), painted = 0
		for (local i = 0; i < n - 1; i++) if ((mask & (2 << (i * 2))) != 0) painted++
		local bounce = (mask & (1 << ((n - 1) * 2))) != 0
		if (!bounce || painted * 2 < n - 1) {
			SoloLog(format("longjump: runway changed (speed paint %d/%d, bounce %s)", painted, n - 1, bounce ? "yes" : "no"))
			fail("봇: 롱점프 활주로의 젤이 바뀜 - 다시 지시해 주세요"); return
		}
		lj.phase = "run"; lj.t0 = t; lj.held = true
		SoloBotHoldForward(true)
		SoloLog("longjump: run " + SoloVecStr(o) + " -> bounce " + SoloVecStr(r.blue) + " -> " + SoloVecStr(wp.pos))
		SoloHud("봇: 주황 젤로 달려 파란 젤에서 롱점프", 1.5)
		return
	}
	local speed = SoloFlat(v).Length()
	if (lj.phase == "run") {
		local progress = SoloDot(SoloFlat(o - r.start), r.dir)
		local line = r.start + r.dir * (progress > 0 ? progress : 0.0)
		if (SoloFlat(line - o).Length() > 40) { SoloLog("longjump: left the runway at " + SoloVecStr(o)); fail("봇: 롱점프 활주로를 벗어남"); return }
		if (t - lj.t0 > 1.0 && speed < 60) { fail("봇: 달리기 입력이 먹히지 않음"); return }
		if (!SoloOnGround(bot) && v.z > 100) {
			lj.phase = "air"; lj.t0 = t; lj.launch = o; lj.speed = speed
			SoloLog("longjump: bounced at " + SoloVecStr(o) + " v " + SoloVecStr(v))
			return
		}
		local past = SoloDot(SoloFlat(o - r.takeoff), r.dir)
		if (past > 64 || t - lj.t0 > 6.0) {
			SoloLog("longjump: no bounce by " + SoloVecStr(o) + " v " + SoloVecStr(v))
			fail("봇: 파란 젤에서 튀어 오르지 못함"); return
		}
		// aim at a point on the runway line far ahead: the held key then pulls the body back onto the line
		SoloLongjumpSteer(lj, o, line + r.dir * 300)
		return
	}
	if ("rebound" in r) { SoloLongjumpReboundAir(t, m, wp, o, v, lj, r, fail); return }
	// air: let go once down; until then trim the horizontal speed toward the landing
	local d = SoloFlat(wp.pos - o)
	if (t - lj.t0 > 0.3 && v.z <= 0 && SoloGelGroundContact(o)) {
		lj.held = false
		SoloBotHoldForward(false)
		SoloBotBrake()
		SoloLog("longjump: landed at " + SoloVecStr(o) + " (planned " + SoloVecStr(wp.pos) + ")")
		if (fabs(o.z - wp.pos.z) > 16 || (d.Length() > 48 && !SoloWalkableWide(o, wp.pos))) {
			fail("봇: 롱점프 착지 지점에 닿지 못함"); return
		}
		if (d.Length() > 48) {
			m.path[m.k] = { pos = wp.pos, type = "walk", portal = null }
			m.wpT0 = t; m.jumped = false; m.lastCheckT = t; m.lastCheckPos = o
			return
		}
		m.k++; m.wpT0 = t; m.jumped = false; m.lastCheckT = t; m.lastCheckPos = o
		return
	}
	if (t - lj.t0 > r.flight + 2.0 || o.z < wp.pos.z - 96) {
		SoloLog("longjump: fell short at " + SoloVecStr(o) + " v " + SoloVecStr(v))
		fail("봇: 롱점프 착지 지점에 닿지 못함"); return
	}
	// resting on something the centre's floor probe misses (a rail under one side of the box): down, but not there
	if (t - lj.t0 > 0.3 && fabs(v.z) < 1.0) {
		if (!("rest" in lj)) lj.rest <- 0
		if (++lj.rest >= 3) {
			SoloLog("longjump: came to rest on something at " + SoloVecStr(o) + " v " + SoloVecStr(v))
			fail("봇: 롱점프 착지 지점에 닿지 못함"); return
		}
	} else lj.rest <- 0
	local remaining = SoloFallTime(v.z, o.z - wp.pos.z)
	if (remaining < 0.05) return
	local ahead = SoloDot(d, r.dir)
	local want = ahead / remaining
	local lo = lj.speed * SOLO_LONGJUMP_TRIM_LO, hi = lj.speed * SOLO_LONGJUMP_TRIM_HI
	if (want < lo) want = lo
	if (want > hi) want = hi
	local side = (d - r.dir * ahead) * (1.0 / remaining)
	if (side.Length() > 60) side = SoloNorm(side) * 60.0
	local nv = r.dir * want + side
	SoloBotVel(Vector(nv.x, nv.y, v.z))   // (native: the air control, SoloAirWish)
}

// ---- Rebound off a wall across the run ------------------------------------------------------------------------------
// The first bounce throws the body at a wall painted with repulsion gel; the engine bounces it back off that wall,
// up and the way it came, onto a landing behind the runway. On the way to the wall the held key keeps the speed and the
// script stays out of it; once the body comes back the key goes and the script trims the speed toward the landing
// like the long jump's air control (the engine's wall bounce decides the height - the log shows what it gave).
::SOLO_LONGJUMP_REBOUND_TRIM_LO <- 0.6
::SOLO_LONGJUMP_REBOUND_TRIM_HI <- 1.15

::SoloLongjumpReboundAir <- function(t, m, wp, o, v, lj, r, fail) {
	local bot = Solo.bot, rb = r.rebound
	if (!("back" in lj)) lj.back <- null
	if (lj.back == null) {
		if (SoloDot(SoloFlat(v), r.dir) < -60) {
			lj.back = t
			lj.held = false
			SoloBotHoldForward(false)
			lj.speed = SoloFlat(v).Length()
			SoloLog(format("longjump: rebounded off the wall at %s v %s (apex ~%.0f, landing at z %.0f)", SoloVecStr(o), SoloVecStr(v),
				o.z + (v.z > 0 ? v.z * v.z / (2.0 * SOLO_GRAVITY) : 0.0), wp.pos.z))
			return
		}
		if (t - lj.t0 > 0.3 && v.z <= 0 && SoloGelGroundContact(o)) {
			SoloLog("longjump: came down before the wall at " + SoloVecStr(o) + " v " + SoloVecStr(v))
			fail("봇: 벽의 파란 젤에 튕기지 못함"); return
		}
		if (t - lj.t0 > 2.0) {
			SoloLog("longjump: no rebound off the wall by " + SoloVecStr(o) + " v " + SoloVecStr(v))
			fail("봇: 벽의 파란 젤에 튕기지 못함"); return
		}
		return
	}
	local d = SoloFlat(wp.pos - o)
	if (t - lj.back > 0.2 && v.z <= 0 && SoloGelGroundContact(o)) {
		SoloBotBrake()
		SoloLog("longjump: landed after the rebound at " + SoloVecStr(o) + " (planned " + SoloVecStr(wp.pos) + ")")
		if (fabs(o.z - wp.pos.z) > 16 || (d.Length() > 48 && !SoloWalkableWide(o, wp.pos))) {
			fail("봇: 벽에 튕긴 뒤 착지 지점에 닿지 못함"); return
		}
		if (d.Length() > 48) {
			m.path[m.k] = { pos = wp.pos, type = "walk", portal = null }
			m.wpT0 = t; m.jumped = false; m.lastCheckT = t; m.lastCheckPos = o
			return
		}
		m.k++; m.wpT0 = t; m.jumped = false; m.lastCheckT = t; m.lastCheckPos = o
		return
	}
	if (t - lj.back > r.flight || (v.z < 0 && o.z < wp.pos.z - 64)) {
		SoloLog("longjump: fell short after the rebound at " + SoloVecStr(o) + " v " + SoloVecStr(v))
		fail("봇: 벽에 튕긴 뒤 착지 지점에 닿지 못함"); return
	}
	local remaining = SoloFallTime(v.z, o.z - wp.pos.z)
	if (remaining < 0.05) return   // (the arc no longer reaches the landing's height: nothing to trim toward)
	local back = r.dir * -1, ahead = SoloDot(d, back), want = ahead / remaining
	local lo = lj.speed * SOLO_LONGJUMP_REBOUND_TRIM_LO, hi = lj.speed * SOLO_LONGJUMP_REBOUND_TRIM_HI
	if (want < lo) want = lo
	if (want > hi) want = hi
	local side = (d - back * ahead) * (1.0 / remaining)
	if (side.Length() > 80) side = SoloNorm(side) * 80.0
	local nv = back * want + side
	SoloBotVel(Vector(nv.x, nv.y, v.z))   // (native: the air control, SoloAirWish)
}

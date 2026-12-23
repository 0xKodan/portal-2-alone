// "Fly into" a portal (radial portal_exit): for flings the bot must fall into a floor portal from high up without
// touching the floor first - the speed of the fall is what comes out of the other portal. Walking to the portal
// (portal_enter) drops down first and loses it.
//
// Plan: a launch spot on a higher floor from which a jump carries the bot along a clear parabola
// into the portal; walk there, launch with the computed horizontal speed, steer in the air toward the portal.

// native: the run-up's ground speed is what the jump keeps, and a held key tops out at 175
::SOLO_FLING_MAX_HSPEED <- 170.0
::SOLO_FLING_RUNUP <- 40.0         // native: walk this far before the takeoff point so the jump leaves at the planned speed
::SOLO_FLING_TICK_WORK <- 300      // launch search: about this many traces per tick (one long parabola is ~300)
::SOLO_FLING_SEARCH_SECS <- 6.0    // launch search: take the best spot so far, or give up, after this long
::SoloFlingWork <- 0               // traces done by the launch search this tick
::SoloFling <- { s = null }        // { portal, phase = "plan"|"go"|"run"|"air", t0, last }

// Fall time from height h above the target with initial vertical speed vz (h > 0 means the target is below)
::SoloFallTime <- function(vz, h) {
	local disc = vz * vz + 2.0 * SOLO_GRAVITY * h
	if (disc < 0) return -1.0
	return (vz + sqrt(disc)) / SOLO_GRAVITY
}

// Is the parabola from `from` (feet) with initial velocity v clear until it reaches the target height?
::SoloFlingClear <- function(from, v, targetZ) {
	// the body is 32 wide and 72 tall: check its middle line plus both sides and the feet / head heights.
	// The hull is an axis-aligned box: the feet are checked at its four corners (a diagonal jump off a straight ledge
	// still has a corner over it when points along/across the jump are all clear - mp_coop_fling_3's high grate: the
	// bot came back down on the ledge, a corner 3u over the edge)
	local hd = SoloNorm(Vector(v.x, v.y, 0))
	if (hd.Length() < 0.5) hd = Vector(1, 0, 0)
	local side = Vector(-hd.y, hd.x, 0) * 16.0
	local feet = Vector(0, 0, 2), c = 17.0
	local offs = [Vector(0, 0, 36), Vector(0, 0, 64), side + Vector(0, 0, 36), side * -1 + Vector(0, 0, 36),
		feet, feet + Vector(c, c, 0), feet + Vector(c, -c, 0), feet + Vector(-c, c, 0), feet + Vector(-c, -c, 0)]
	local flight = SoloFallTime(v.z, from.z - targetZ - 6.0)
	if (flight <= 0 || flight > 4.0) return false
	local prev = from, t = 0.0
	while (t < flight) {
		t += 0.05
		if (t > flight) t = flight
		::SoloFlingWork += offs.len()
		local p = from + Vector(v.x * t, v.y * t, v.z * t - 0.5 * SOLO_GRAVITY * t * t)
		foreach (i, offset in offs) {
			local a = prev + offset, b = p + offset
			if (SoloTrace(a, b, Solo.bot).hit) return false
			if (i >= 4 && b.z < a.z && SoloEntFloorZ(b.x, b.y, a.z, b.z, null) != null) return false
		}
		// entity walls and world player clips (railings) are not seen by the trace
		local mid = p + Vector(0, 0, 36)
		if (SoloEntSolidNear(mid, 48) && (SoloInEntSolid(mid, SOLO_HALF) || SoloInEntSolid(p + Vector(0, 0, 4), SOLO_HALF))) return false
		prev = p
	}
	return true
}

// Launch velocity from floor point L into the portal centre P, or null (too far / blocked)
::SoloFlingVelocity <- function(L, P) {
	local d = SoloFlat(P - L), dist = d.Length(), h = L.z - P.z
	// a portal about level with the launch floor: hop up and come down into it (the clearance stops just above the
	// floor round the portal, which the feet trace would otherwise hit on the way in)
	local level = h < 40
	if (level && (h < -16 || dist < 64)) return null
	local t = SoloFallTime(SOLO_JUMP_SPEED, h)
	if (t <= 0 || dist / t > SOLO_FLING_MAX_HSPEED) return null
	local v = Vector(d.x / t, d.y / t, SOLO_JUMP_SPEED)
	return SoloFlingClear(L, v, level ? P.z + 10.0 : P.z) ? v : null
}

// Walking off the edge instead of jumping (native only): a floor portal far below and close past the edge
// (mp_coop_paint_longjump_intro: the ledge at z 896, the portal at -192 some 60u out). Any jump that comes down that
// close past the edge leaves so slowly that the body lands back on the ledge, so no launch was found and a far-off
// ledge was picked that the bot could not reach. A walk-off starts falling only once the hull is past the edge, and
// the long fall leaves the air control plenty of time to put the body on the portal.
::SOLO_FLING_DROP_MIN_H <- 160.0      // the fall has to be this high (~0.6 s) for the air control to aim the landing
::SOLO_FLING_DROP_MIN_SPEED <- 60.0   // walk-off speed at least this: the hull leaves the edge quickly
::SOLO_FLING_DROP_SIDE <- 45.0       // sideways speed the air control may add during the fall (it tops out at 60)
::SOLO_FLING_DROP_REACH <- 72.0      // the hull must be off the floor within this far from the launch spot
::SOLO_FLING_DROP_CHECKS <- 2        // fall clearance checks per spot (each traces the whole fall)
::SOLO_FLING_MAX_DROPS <- 32         // launch search: walk-off checks on probe points per order
::SoloFlingDropStat <- { dirs = 0, blocked = 0, traced = false }   // the last walk-off check, for the log
// Can the body (32x32) stand at floor point f? A floor point inside a railing's player clip (longjump_intro: the
// walkway's south edge) was taken as the launch spot and the bot scraped along the clip, 8u short of it.
::SoloFlingRoom <- function(f) {
	local knee = f + Vector(0, 0, SOLO_KNEE)
	if (SoloEntSolidNear(knee, 32) && SoloInEntSolid(knee, SOLO_HALF)) return false
	return SoloDropRoom(f, f)
}
// Is the whole hull (32x32) at c off the ledge floor at height z?
::SoloFlingHullOff <- function(c, z) {
	foreach (o in [Vector(0, 0, 0), Vector(16, 16, 0), Vector(16, -16, 0), Vector(-16, 16, 0), Vector(-16, -16, 0)])
		if (SoloFindFloor(c.x + o.x, c.y + o.y, z + 4, z - 24) != null) return false
	return true
}
// The walk-off goes out of the ledge the short way, not straight at the portal: the ledge can run almost toward the
// portal (longjump_intro: the walkway runs west, the portal lies west-south-west past its end and below its south
// edge), and a walk at the portal stays on the floor along the edge. Off the edge, the air control adds the sideways
// part. Returns the walk-off velocity (horizontal), or null.
::SoloFlingDropVelocity <- function(L, P) {
	SoloFlingDropStat.dirs = 0; SoloFlingDropStat.blocked = 0; SoloFlingDropStat.traced = false
	local h = L.z - P.z
	if (h < SOLO_FLING_DROP_MIN_H) return null
	if (!SoloFlingRoom(L)) return null
	local t = sqrt(2.0 * (h - 6.0) / SOLO_GRAVITY)
	local cands = [], toP = SoloFlat(P - L)
	for (local i = 0; i < 16; i++) {
		local a = i * 3.14159265 / 8.0, dir = Vector(cos(a), sin(a), 0)
		// the sideways part does not depend on how far out the edge is: rule the direction out before any trace
		local alongP = SoloDot(toP, dir)
		if (alongP <= 0 || (toP - dir * alongP).Length() / t > SOLO_FLING_DROP_SIDE) continue
		SoloFlingDropStat.traced = true
		local off = -1.0
		for (local k = 8.0; k <= SOLO_FLING_DROP_REACH; k += 8.0) {
			local c = L + dir * k
			::SoloFlingWork += 4
			if (SoloFindFloor(c.x, c.y, L.z + 4, L.z - 24) != null) continue   // (the centre first: one trace)
			if (SoloFlingHullOff(c, L.z)) { off = k; break }
		}
		if (off < 0) continue
		local s = L + dir * (off + 4.0)
		local rel = SoloFlat(P - s), along = SoloDot(rel, dir), side = rel - dir * along
		if (side.Length() / t > SOLO_FLING_DROP_SIDE) continue
		local speed = along / t
		if (speed > SOLO_FLING_MAX_HSPEED) continue
		if (speed < SOLO_FLING_DROP_MIN_SPEED) speed = SOLO_FLING_DROP_MIN_SPEED
		cands.append({ s = s, dir = dir, speed = speed, along = along / t, side = side * (1.0 / t), cost = off + side.Length() })
	}
	cands.sort(function(x, y) { return x.cost < y.cost ? -1 : (x.cost > y.cost ? 1 : 0) })
	local checks = 0
	SoloFlingDropStat.dirs = cands.len()
	foreach (c in cands) {
		if (checks >= SOLO_FLING_DROP_CHECKS) break
		if (!SoloClearBetween(L, c.s, 0)) continue
		local kneeL = L + Vector(0, 0, SOLO_KNEE), kneeS = c.s + Vector(0, 0, SOLO_KNEE)
		if (SoloEntSolidNear(kneeL, 96) && SoloSegmentInEntSolid(kneeL, kneeS, SOLO_HALF)) continue
		checks++
		// the fall as steered: straight down onto the portal (the air control brakes a faster walk-off and adds the side)
		local fly = c.dir * c.along + c.side
		if (!SoloFlingClear(c.s, Vector(fly.x, fly.y, 0), P.z)) { SoloFlingDropStat.blocked++; continue }
		local v = c.dir * c.speed
		return Vector(v.x, v.y, 0)
	}
	return null
}

// Refine a candidate toward the drop, leaving 8–16u between the launch point and the edge.
::SoloFlingLedge <- function(f, P) {
	local d = SoloFlat(P - f), dist = d.Length()
	local dir = SoloNorm(d), launch = f, prev = f
	for (local k = 8.0; k <= 72.0 && k <= dist; k += 8.0) {
		local c = f + dir * k
		::SoloFlingWork += 2
		local floor = SoloFindFloor(c.x, c.y, f.z + 24, f.z - 24)
		if (floor == null) return launch
		if (SoloInHazard(floor)) return null
		launch = prev
		prev = floor
	}
	return null
}
// The ledge spot, or one further back on the same floor: a longer jump leaves faster and clears the edge sooner
// (one distance per step, the walk-off last: T = { spot, i, done, L })
::SOLO_FLING_BACKS <- [0.0, 16.0, 32.0, 48.0, 64.0]
::SoloFlingTryStep <- function(T, P) {
	local spot = T.spot, n = T.i++
	if (n >= SOLO_FLING_BACKS.len()) {
		T.done = true
		local dv = SoloFlingDropVelocity(spot, P)
		if (dv == null) return
		SoloLog("fling: walk-off spot " + SoloVecStr(spot) + " (" + SoloFlingDropStat.dirs + " ways off the edge)")
		T.L = { pos = spot, v = dv, drop = true }
		return
	}
	local back = SOLO_FLING_BACKS[n], f = spot
	if (back > 0) {
		local c = spot - SoloNorm(SoloFlat(P - spot)) * back
		f = SoloFindFloor(c.x, c.y, spot.z + 4, spot.z - 4)
		if (f == null || SoloInHazard(f)) { T.done = true; return }
	}
	if (!SoloFlingRoom(f)) return
	local v = SoloFlingVelocity(f, P)
	if (v != null && SoloFlingRunupOk(f, v)) { T.L = { pos = f, v = v }; T.done = true }
}

// A floor portal level with the bot (mp_coop_rat_maze): no ledge to fall from, so a jump from beside it on the same
// floor that comes down into it - the nearest spot to the bot whose body is clear of the portal's hole.
::SOLO_FLING_LEVEL_RINGS <- [72.0, 80.0, 88.0, 96.0, 104.0, 112.0, 120.0]
::SoloFlingLevelStep <- function(S) {
	local P = S.P, n = S.i++
	if (n >= SOLO_FLING_LEVEL_RINGS.len() * 24) {
		if (S.best != null) { SoloLog("fling: portal level with the bot - jumping in from beside it"); SoloFlingSearchEnd(S, S.best); return }
		S.phase = "rings"; S.i = 0
		return
	}
	local r = SOLO_FLING_LEVEL_RINGS[n / 24], a = (n % 24) * 3.14159265 / 12.0
	local f = SoloFindFloor(P.x + cos(a) * r, P.y + sin(a) * r, P.z + 24, P.z - 16)
	if (f == null || SoloInHazard(f) || fabs(f.z - P.z) > 16) return
	// the hull (16 each way, 23 on a diagonal) must stand beside the hole (64 x 112), not over it
	local rel = f - P
	if (fabs(SoloDot(rel, S.portal.GetLeftVector())) < 32 + 24 && fabs(SoloDot(rel, S.portal.GetUpVector())) < 56 + 24) return
	local cost = (f - S.from).Length()
	if (cost >= S.bestD) return
	S.evals++
	local v = SoloFlingVelocity(f, P)
	if (v == null || !SoloFlingRunupOk(f, v)) return
	S.bestD = cost; S.best = { pos = f, v = v }
}

// The launch search runs over ticks (SoloFling.s phase "plan"). In one call it ran into the script time limit
// (SQQuerySuspend), which kills the whole order without a word: the bot stood there and said nothing (report 85,
// mp_coop_fan, bot north-east of the pit: the nearest spots all fail, each after several traced parabolas). The count
// caps that were to prevent it cannot tell a cheap spot from an expensive one, so a tick now stops by the traces done.
// Every step moves its index on before it works: a step the time limit still cuts is skipped, not tried forever.
::SoloFlingSearchNew <- function(portal) {
	return { portal = portal, P = portal.GetOrigin(), from = SoloBotFloor(), phase = "own", i = 0, same = true,
		cands = null, tr = null, best = null, bestD = 999999.0, evals = 0, drops = 0, t0 = Time(), busy = false, cuts = 0,
		done = false, L = null }
}
::SoloFlingSearchEnd <- function(S, L) {
	S.L = L; S.done = true
	SoloLog("fling: launch search " + (L != null ? "found a spot" : "found nothing") + " in " + (Time() - S.t0) + " s (" +
		S.evals + " spots tried, " + S.cuts + " ticks cut short)")
}
::SoloFlingSearchTick <- function(S) {
	if (S.busy) S.cuts++   // the last tick did not get to its end
	S.busy = true
	::SoloFlingWork = 0
	while (!S.done && ::SoloFlingWork < SOLO_FLING_TICK_WORK) {
		if (Time() - S.t0 > SOLO_FLING_SEARCH_SECS) { SoloFlingSearchEnd(S, S.best); break }
		::SoloFlingWork += 3
		SoloFlingSearchStep(S)
	}
	S.busy = false
}
::SoloFlingSearchStep <- function(S) {
	local P = S.P, from = S.from
	if (S.tr != null) {   // a spot being tried
		if (!S.tr.done) SoloFlingTryStep(S.tr, P)
		if (!S.tr.done) return
		local T = S.tr
		S.tr = null
		if (T.L == null) return
		if (T.own) { SoloFlingSearchEnd(S, T.L); return }
		S.bestD = T.cost; S.best = T.L
		return
	}
	switch (S.phase) {
	case "own":
		// Prefer the bot's own ledge over a similar spot across the pit.
		S.phase = "here"
		SoloRefreshObstacles()   // once for the run-up checks (SoloFlingRunupOk)
		local ledge = SoloFlingLedge(from, P)
		if (ledge != null) S.tr = { spot = ledge, i = 0, done = false, L = null, own = true, cost = 0.0 }
		break
	case "here":
		// standing near the ledge's edge high above the portal: walk off right here
		S.phase = fabs(from.z - P.z) < 40 ? "level" : "rings"
		local dv = SoloFlingDropVelocity(from, P)
		if (dv != null) { SoloFlingSearchEnd(S, { pos = from, v = dv, drop = true }); break }
		if (from.z - P.z >= SOLO_FLING_DROP_MIN_H)
			SoloLog("fling: no walk-off from here (" + SoloFlingDropStat.dirs + " ways off the edge, " + SoloFlingDropStat.blocked + " falls blocked)")
		break
	case "level":
		SoloFlingLevelStep(S)
		break
	case "rings":
		SoloFlingRingStep(S)
		break
	case "drops":
		SoloFlingDropStep(S)
		break
	}
}

// Ring candidates round the portal, tried nearest-to-the-bot first: the spot is at most 64u from its probe point
// toward the portal, so |probe - bot| - 64 bounds its cost from below and the search stops once that passes the
// best cost.
::SoloFlingRingStep <- function(S) {
	local P = S.P, from = S.from
	if (S.cands == null) {
		local cands = []
		foreach (r in [40.0, 56.0, 72.0, 88.0, 104.0, 120.0, 144.0, 176.0, 208.0, 240.0, 288.0, 336.0, 400.0]) {
			for (local i = 0; i < 24; i++) {
				local a = i * 3.14159265 / 12.0, c = P + Vector(cos(a) * r, sin(a) * r, 0)
				cands.append({ c = c, lb = SoloFlat(c - from).Length() - 64.0 })
			}
		}
		cands.sort(function(x, y) { return x.lb < y.lb ? -1 : (x.lb > y.lb ? 1 : 0) })
		S.cands = cands; S.i = 0
		::SoloFlingWork += SOLO_FLING_TICK_WORK   // (the sort: enough for one tick)
		return
	}
	if (S.i >= S.cands.len() || S.cands[S.i].lb >= S.bestD) {
		if (S.best != null || !S.same) { SoloFlingSearchEnd(S, S.best); return }
		S.same = false; S.cands = null; S.i = 0
		S.phase = "drops"   // then the rings again, on any floor
		return
	}
	local c = S.cands[S.i++].c
	local f = S.same ? SoloFindFloor(c.x, c.y, from.z + 24, from.z - 24) : SoloFindFloor(c.x, c.y, from.z + 48, P.z + 40)
	if (f == null || SoloInHazard(f)) return
	local spot = SoloFlingLedge(f, P)
	// a spot in a railing's clip is no launch spot
	if (spot == null || !SoloFlingRoom(spot)) return
	local cost = (spot - from).Length() + fabs(spot.z - from.z) * 2.0
	if (cost >= S.bestD) return
	S.evals++
	S.tr = { spot = spot, i = 0, done = false, L = null, own = false, cost = cost }
}

// No jump from this level: walk off the ledge where it comes closest to the portal. The edge toward the portal may be
// a railing's clip (longjump_intro: the walkway's south side), so the ledge-refined spots all stood in the clip;
// probe floor points round the portal nearest it first, and the walk-off picks its own way out of the ledge.
::SOLO_FLING_DROP_RINGS <- [56.0, 72.0, 88.0, 104.0, 120.0, 144.0, 176.0, 208.0]
::SoloFlingDropStep <- function(S) {
	local P = S.P, from = S.from, n = S.i++
	if (from.z - P.z < SOLO_FLING_DROP_MIN_H || n >= SOLO_FLING_DROP_RINGS.len() * 24 || S.drops >= SOLO_FLING_MAX_DROPS) {
		if (S.drops >= SOLO_FLING_MAX_DROPS) SoloLog("fling: walk-off search capped (" + S.drops + " spots)")
		S.phase = "rings"; S.i = 0
		return
	}
	local r = SOLO_FLING_DROP_RINGS[n / 24], a = (n % 24) * 3.14159265 / 12.0
	local f = SoloFindFloor(P.x + cos(a) * r, P.y + sin(a) * r, from.z + 24, from.z - 24)
	if (f == null || SoloInHazard(f)) return
	local dv = SoloFlingDropVelocity(f, P)
	if (dv != null) {
		SoloLog("fling: walk-off spot " + SoloVecStr(f) + " (" + SoloFlingDropStat.dirs + " ways off the edge)")
		SoloFlingSearchEnd(S, { pos = f, v = dv, drop = true })
		return
	}
	if (SoloFlingDropStat.traced) S.drops++
}

// ---- Propulsion runway into a portal ------------------------------------------------------------------------------
// The bot stands on a painted runway that points at the portal (mp_coop_paint_red_racer: run the strip, up the ramp,
// across the pit into a floor portal far below). Too far for the plain fling, which only walks off a ledge. The run is
// native: look at the portal and hold +forward; speed paint launches the bot off the ramp on its own.
::SOLO_PROPFLING_BACK <- 512.0     // how far behind the bot the runway may start (more room to speed up)

// Geometry only: the runway line from behind the bot through the bot to the lip, with paint sample points.
// `from`: a floor point on the runway (the bot's own floor for a radial order, a search node for a planned fling).
::SoloPropFlingGeometry <- function(portal, from) {
	local P = portal.GetOrigin(), Pt = P - Vector(0, 0, 36)   // the body's centre (feet + 36) goes through the portal centre
	local toward = SoloFlat(Pt - from)
	if (toward.Length() < 256) return null
	local dir = SoloNorm(toward)
	// forward to the lip, keeping the floor points (the samples follow the ramp)
	local pts = [{ s = 0.0, pos = from }], last = from, s = 0.0
	for (; s < 2048; s += 24) {
		local f = SoloPropulsionFloor(from + dir * (s + 24), last.z)
		if (f == null) break
		if (fabs(f.z - last.z) > SOLO_STEP_UP || SoloInHazard(f) || !SoloClearBetween(last, f, f.z - last.z)) return null
		last = f
		pts.append({ s = s + 24, pos = f })
	}
	if (s >= 2048 || s < 48) return null
	// a wall ends the floor trace too: the body must be able to go on past the edge
	if (SoloTrace(last + Vector(0, 0, 40), last + dir * 40 + Vector(0, 0, 40), SoloIgnore()).hit) return null
	local lo = s, hi = s + 24.0
	for (local i = 0; i < 5; i++) {
		local mid = (lo + hi) * 0.5
		if (SoloPropulsionFloor(from + dir * mid, last.z) != null) lo = mid
		else hi = mid
	}
	local lipS = lo - 8.0
	local lip = SoloPropulsionFloor(from + dir * lipS, last.z)
	if (lip == null) return null
	local backPt = SoloPropulsionFloor(from + dir * (lipS - 32.0), lip.z)
	if (backPt == null) return null
	local slope = (lip.z - backPt.z) / 32.0
	if (slope < 0.16) slope = 0.0
	if (SoloDot(SoloFlat(Pt - lip), dir) < 64) return null
	// backward: room behind the bot
	local back = 0.0, lastB = from
	for (; back < SOLO_PROPFLING_BACK; back += 24) {
		local f = SoloPropulsionFloor(from - dir * (back + 24), lastB.z)
		if (f == null || fabs(f.z - lastB.z) > SOLO_STEP_UP || SoloInHazard(f) || !SoloClearBetween(lastB, f, f.z - lastB.z)) break
		lastB = f
		pts.insert(0, { s = -(back + 24), pos = f })
	}
	// paint samples: up to SOLO_GEL_BATCH, evenly over [-back, lipS]
	local length = lipS + back
	local n = ceil(length / 32.0).tointeger()
	if (n > SOLO_GEL_BATCH) n = SOLO_GEL_BATCH
	local step = length / n, samples = []
	for (local i = 0; i < n; i++) {
		local at = -back + (i + 0.5) * step, best = pts[0]
		foreach (q in pts) if (fabs(q.s - at) < fabs(best.s - at)) best = q
		local p = SoloPropulsionFloor(from + dir * at, best.pos.z)
		if (p == null) p = best.pos
		samples.append({ pos = p })
	}
	return { portal = portal, P = P, Pt = Pt, n = portal.GetForwardVector(), from = from, dir = dir, lip = lip,
		lipS = lipS, slope = slope, back = back, samples = samples, step = step }
}

// Speed paint the runway needs: a full run to sv_speed_paint_max (800) from walking speed at the stock 500 u/s² is ~610u.
::SOLO_PROPFLING_RUNUP <- 640.0
::SoloBotForwardHeld <- false

// "cmd2 +forward" sets the key but the client sends slot 2's move axes as 0, so the plugin writes the move of a held
// key (cl_forwardspeed 175) into the bot's usercmds on the server; the engine moves it from there like any player.
// The plugin lets go by itself after 10 s in case the release never comes.
::SoloBotHoldForward <- function(on) {
	if (on == ::SoloBotForwardHeld) return
	::SoloBotForwardHeld = on
	SoloDrive.holdFwd = on   // drive.nut holds forward (along the real view) on the ticks nobody else drives
}

// Is the bot on a painted runway that points at the portal? Probe the paint, then run it with the real +forward input:
// the engine's speed paint, ramp launch and portal funnelling decide the flight, exactly as for a player.
// `from` null: from where the bot stands. `plannedMove`: the planned move this fling is a waypoint of (path.nut "propfling"):
// it goes on from the landing, or ends as failed, instead of the radial order's fallbacks.
::SoloPropFlingTry <- function(portal, from, plannedMove) {
	if (!SoloGelAvailable() || !SoloSettled()) return false
	local g = SoloPropFlingGeometry(portal, from != null ? from : SoloBotFloor())
	if (g == null) return false
	SoloBotStop()
	local f = { portal = portal, phase = "probe", t0 = Time(), last = Solo.bot.GetOrigin(), g = g,
		probe = { id = 0, pending = [], sent = 0.0, paint = null }, plannedMove = plannedMove }
	SoloFling.s = f
	SoloGelSend(f.probe, Time(), g.samples)
	SoloLog("propulsion fling: runway " + SoloVecStr(g.from) + " -> lip " + SoloVecStr(g.lip) + " slope " + g.slope +
		" back " + g.back + " -> portal " + SoloVecStr(g.P))
	SoloHud("봇: 주황 젤 활주로 확인", 1.0)
	return true
}

::SoloPropFlingProbeDone <- function(id, mask) {
	local f = SoloFling.s
	if (f != null && "probe" in f && f.probe.id == id && f.probe.pending.len() > 0) { f.probe.paint = mask; f.probe.pending = [] }
}

// Paint known: start far enough back for a full run-up (when the runway allows), face the portal and hold +forward.
::SoloPropFlingStart <- function(f) {
	local g = f.g, mask = f.probe.paint, painted = 0, ahead = 0
	foreach (i, sample in g.samples) {
		if (-g.back + (i + 0.5) * g.step < 0) continue
		ahead++
		if ((mask & (2 << (i * 2))) != 0) painted++
	}
	// Hand-painted gel is blotchy and the probe only samples the centre line, so a thoroughly painted strip can still
	// read 5/11. The engine runs the strip either way; the paint only tells whether this is meant as a runway. No paint
	// at all, or a patchy strip while a plain fling from a ledge also works: take the plain fling.
	if (f.plannedMove != null && (ahead == 0 || painted * 3 < ahead)) {
		SoloLog("propulsion fling: runway not painted (" + painted + "/" + ahead + ") - the planned fling is off")
		SoloPropFlingFail(f, SoloBriefMsg("fling_cant", "봇: 활주로의 주황 젤이 바뀜 - 다시 지시해 주세요"))
		return
	}
	local patchy = painted > 0 && painted * 2 < ahead
	if (patchy && !("plain" in f)) {   // look for a plain fling first, then come back here with the answer
		f.phase = "plan"; f.search <- SoloFlingSearchNew(f.portal)
		f.found <- function(L) : (f) { f.plain <- L; SoloPropFlingStart(f) }
		return
	}
	if (ahead == 0 || painted == 0 || (patchy && f.plain != null)) {
		SoloLog("propulsion fling: runway not painted (" + painted + "/" + ahead + "), trying an ordinary fling")
		SoloFling.s = null
		if (patchy) SoloFlingGo(f.portal, f.plain)
		else SoloFlingOrdinary(f.portal)
		return
	}
	local need = SOLO_PROPFLING_RUNUP - g.lipS
	local s0 = need <= 0 ? 0.0 : -(need < g.back ? need : g.back)
	f.start <- s0 >= -1 ? g.from : SoloPropulsionFloor(g.from + g.dir * s0, g.from.z)
	if (f.start == null) f.start = g.from
	SoloLog("propulsion fling: painted " + painted + "/" + ahead + ", run from " + SoloVecStr(f.start) + " (" + (g.lipS - s0) + "u to the lip)")
	local begin = function() : (f) {
		if (SoloFling.s != f) return
		f.phase = "nrun"; f.t0 = Time(); f.last = Solo.bot.GetOrigin()
		f.air <- false; f.peak <- 0.0
		SoloPathCancel(); SoloBot.move = null; SoloBot.pending = null
		SoloPropFlingSteer(f)
		SoloBotHoldForward(true)
		f.held <- true
		SoloHud("봇: 주황 젤로 달려 포탈로 뛰어듦", 1.2)
	}
	if (SoloFlat(Solo.bot.GetOrigin() - f.start).Length() < 12) { begin(); return }
	f.phase = "go"
	SoloBotGoToThen(f.start, [{ pos = f.start, type = "walk", portal = null, arrive = 4.0 }], function(ok) : (f, begin) {
		if (SoloFling.s != f) return
		if (!ok) { SoloPropFlingFail(f, SoloBriefMsg("fling_cant", "봇이 활주로 출발점까지 못 감")); return }
		begin()
	})
	SoloHud("봇: 활주로 출발점으로 이동", 1.2)
}

// Mouse look only: yaw at the portal centre, level pitch. Movement itself is the held key.
::SoloPropFlingSteer <- function(f) {
	local d = SoloFlat(f.g.Pt - Solo.bot.GetOrigin())
	if (d.Length() < 32) return
	local yaw = SoloVecAng(d)[1]
	if ("yaw" in f && fabs(yaw - f.yaw) < 0.5) return
	f.yaw <- yaw
	SoloBotCmd(format("setang 0 %.2f 0", yaw))
}

::SoloPropFlingNativeTick <- function(f, t) {
	local bot = Solo.bot, o = bot.GetOrigin(), v = bot.GetVelocity()
	local done = function(msg) : (f) {
		SoloBotHoldForward(false)
		SoloPropFlingFail(f, SoloBriefMsg("portal_enter_fail", msg))
	}
	if (bot.GetHealth() <= 0 || bot.GetMoveParent() != null) { done(null); return }
	if ((o - f.last).Length() > 72) {
		SoloLog("propulsion fling: through the portal " + SoloVecStr(f.last) + " -> " + SoloVecStr(o) + " v " + SoloVecStr(v) +
			" (speed " + v.Length() + ", top run speed " + f.peak + ")")
		SoloBotHoldForward(false)
		SoloHud("봇: 포탈 통과", 1.2)
		if (f.plannedMove == null) { SoloFling.s = null; return }
		// a planned fling: ride the flight out (catapults included), then go on with the move from the landing
		delete f.held
		f.phase = "coast"; f.t0 = t
		return
	}
	f.last = o
	local speed = SoloFlat(v).Length()
	if (!f.air && speed > f.peak) f.peak = speed
	if (t - f.t0 > 8.0 || !f.portal.IsValid() || !SoloPortalOpen(f.portal)) { done("봇: 포탈에 못 들어감"); return }
	local ground = SoloOnGround(bot)
	if (!f.air) {
		if (t - f.t0 > 1.0 && speed < 60) {
			SoloLog("propulsion fling: forward input did not move the bot (speed " + speed + ")")
			done("봇: 달리기 입력이 먹히지 않음"); return
		}
		local progress = SoloDot(SoloFlat(o - f.start), f.g.dir)
		local side = SoloFlat(f.start + f.g.dir * (progress > 0 ? progress : 0.0) - o)
		if (side.Length() > 48) { SoloLog("propulsion fling: left the runway at " + SoloVecStr(o)); done("봇: 주황 젤 활주로를 벗어남"); return }
		if (!ground && v.z > 20) {
			f.air = true; f.takeoff <- o
			SoloLog("propulsion fling: took off at " + SoloVecStr(o) + " v " + SoloVecStr(v))
		}
		SoloPropFlingSteer(f)
		return
	}
	// airborne: keep looking at the portal (air control) until the portal takes the bot or it lands short.
	// SoloOnGround also says yes at the top of the arc (vertical speed ~0), while SoloFindFloor traces world brushes
	// and does not see the hole cut by a floor or slanted portal, so as the feet pass through the portal plane (1-2
	// ticks before the body centre teleports) SoloGelGroundContact fires even while diving in at high speed (report 72,
	// mp_coop_paint_red_racer). Only fail immediately on an actual vertical stop outside the portal opening, or after
	// sustained ground contact (e.g. sliding on a non-portal slope or stuck on a portal rim).
	if (v.z <= 0 && SoloGelGroundContact(o)) {
		if (!("landT" in f)) f.landT <- t
		local P = f.portal.GetOrigin(), n = f.portal.GetForwardVector(), rel = o - P
		local dNorm = SoloDot(rel, n)
		local inPortal = fabs(dNorm) < 24.0 && (rel - n * dNorm).Length() < 56.0
		if ((fabs(v.z) < 20.0 && !inPortal) || t - f.landT > 0.18) {
			SoloLog("propulsion fling: landed before the portal at " + SoloVecStr(o) + " v " + SoloVecStr(v))
			done("봇: 포탈에 못 들어감")
			return
		}
	} else if ("landT" in f) delete f.landT
	SoloPropFlingSteer(f)
}

// A propulsion fling ended without going through: a radial order just stops, a planned move ends as failed.
::SoloPropFlingFail <- function(f, msg) {
	if (SoloFling.s == f) SoloFling.s = null
	if (msg != null) SoloHud(msg, 1.5)
	if (f.plannedMove != null && f.plannedMove.onDone != null) f.plannedMove.onDone(false)
}

::SoloBotFlyIntoPortal <- function(portal) {
	if (SoloPortalRunPing(portal)) return
	local n = portal.GetForwardVector()
	if (n.z < 0.5) { SoloBotEnterPortal(portal, null); return }   // the wall approach uses any propulsion paint underfoot
	if (SoloPropFlingTry(portal, null, null)) return
	SoloFlingOrdinary(portal)
}

// Look for the launch spot over the next ticks (SoloFlingTick, phase "plan"), then go there.
::SoloFlingOrdinary <- function(portal) {
	SoloBotStop()   // (the order takes the place of a walk still going on: it would end the search)
	SoloFling.s = { portal = portal, phase = "plan", t0 = Time(), last = Solo.bot.GetOrigin(),
		search = SoloFlingSearchNew(portal), found = function(L) : (portal) { SoloFlingGo(portal, L) } }
}
::SoloFlingGo <- function(portal, L) {
	if (L == null) { SoloFling.s = null; SoloHud(SoloBriefMsg("fling_cant", "봇: 포탈로 뛰어들 자리를 못 찾음"), 1.5); return }
	SoloLog("fling: " + ("drop" in L ? "walk-off " : "") + "launch " + SoloVecStr(L.pos) + " v " + SoloVecStr(L.v) + " -> portal " + SoloVecStr(portal.GetOrigin()))
	local f = { portal = portal, phase = "go", t0 = Time(), last = Solo.bot.GetOrigin(), launch = L }
	SoloFling.s = f
	// native: a standing jump leaves with no horizontal speed and the air control adds it slowly (60 u/s at most along
	// the key), so the body covered half the planned arc and came back down on the ledge. Run up to the takeoff point
	// at the planned speed and jump there: the jump keeps the ground speed.
	local start = SoloFlingRunupStart(L)
	f.start <- start
	if (SoloSettled() && (Solo.bot.GetOrigin() - start).Length() < 4) { SoloFlingRunOrLaunch(f); return }
	SoloBotGoToThen(start, [{ pos = start, type = "walk", portal = null, arrive = 4.0 }], function(ok) : (f) {
		if (SoloFling.s != f) return
		if (!ok) { SoloFling.s = null; SoloHud(SoloBriefMsg("fling_cant", "봇이 뛰어들 자리까지 못 감"), 1.5); return }
		SoloFlingRunOrLaunch(f)
	})
	SoloHud("봇: 포탈로 뛰어들 자리로 이동", 1.2)
}

// Run-up start: up to SOLO_FLING_RUNUP behind the takeoff, along the jump, on the same floor with nothing in the way
// (world or path obstacle boxes such as pedestal buttons).
// The whole box (32x32, axis-aligned) must fit at the spot: a diagonal run-up toward a wall picked a spot 5u too
// close to it (the line checks miss the box corners), the bot stopped short and only jumped in place
// (mp_coop_paint_walljumps).
::SoloFlingRunupStart <- function(L) {
	SoloRefreshObstacles()   // (built by path searches: none had run yet when the test ordered the fling)
	return SoloFlingRunupFrom(L.pos, L.v)
}
::SoloFlingRunupFrom <- function(pos, v) {
	local L = { pos = pos, v = v }
	local h = SoloFlat(L.v)
	if (h.Length() < 1.0) return L.pos
	local dir = SoloNorm(h), best = L.pos
	for (local k = 8.0; k <= SOLO_FLING_RUNUP; k += 8.0) {
		local c = L.pos - dir * k
		local f = SoloFindFloor(c.x, c.y, L.pos.z + 4, L.pos.z - 4)
		// props are invisible to the floor and line checks: a start inside the race_2 button pedestal's box made the
		// bot climb onto the pedestal and stick there (mp_coop_race_2). The box bottom is the floor, so test 8u up.
		if (f == null || SoloInHazard(f) || !SoloDropRoom(f, f) || !SoloClearBetween(f, L.pos, 0.0)
			|| SoloInObstacle(f + Vector(0, 0, 8))) break
		best = f
	}
	return best
}

// native: a takeoff with no room to run up behind it is no launch spot - the standing jump leaves with no horizontal
// speed and comes back down on the ledge. mp_coop_fling_3's high grate: the jump ran diagonally away from the wall the
// bot stood 20u from, so the run-up's first spot already had the wall inside the hull and the bot jumped in place.
// The planned speed is reached within a few units (0 -> 175 in ~13u), so a short run-up is enough.
::SOLO_FLING_MIN_RUNUP <- 16.0
::SoloFlingRunupOk <- function(f, v) {
	if (SoloFlat(v).Length() < 1.0) return true
	return SoloFlat(SoloFlingRunupFrom(f, v) - f).Length() >= SOLO_FLING_MIN_RUNUP - 0.5
}

::SoloFlingRunOrLaunch <- function(f) {
	if (SoloFlat(f.start - f.launch.pos).Length() < 4) { SoloFlingLaunchNow(); return }
	f.phase = "run"; f.t0 = Time(); f.last = Solo.bot.GetOrigin()
	SoloPathCancel(); SoloBot.move = null; SoloBot.pending = null
	SoloBotFace(f.portal.GetOrigin())
	SoloLog("fling: run-up from " + SoloVecStr(f.start) + " (" + SoloFlat(f.launch.pos - f.start).Length() + "u)")
}

// The run-up tick: the planned ground speed along the jump, pulled back onto the line; jump at the takeoff point
::SoloFlingRunTick <- function(f, t) {
	local bot = Solo.bot, o = bot.GetOrigin()
	if (!SoloOnGround(bot) || t - f.t0 > 2.0 || !f.portal.IsValid()) {
		SoloFling.s = null; SoloBotBrake()
		SoloLog("fling: run-up broke off at " + SoloVecStr(o))
		SoloHud(SoloBriefMsg("portal_enter_fail", "봇: 포탈에 못 들어감"), 1.2)
		return
	}
	local vh = SoloFlat(f.launch.v), dir = SoloNorm(vh)
	local rel = SoloFlat(o - f.launch.pos), along = SoloDot(rel, dir)
	// one tick's travel short of the point counts: the jump goes out with the next command
	if (along > -vh.Length() / 60.0 - 1.0) { SoloFlingLaunchNow(); return }
	local across = rel - dir * along
	SoloBotDriveWish(vh - across * 6.0, 0)
}

::SoloFlingLaunchNow <- function() {
	local f = SoloFling.s
	local o = Solo.bot.GetOrigin(), from = SoloBotFloor()
	local near = f.portal.IsValid() && (from - f.launch.pos).Length() < 12 && fabs(o.z - from.z) < 6
	if ("drop" in f.launch) {
		// walk off: keep the planned speed toward the edge, no jump; the air tick steers once the fall starts
		if (!near && f.phase != "run") { SoloFling.s = null; SoloHud(SoloBriefMsg("fling_cant", "봇: 현재 위치에서 포탈로 뛸 수 없음"), 1.5); return }
		local dv = f.launch.v
		f.phase = "air"; f.t0 = Time(); f.last = o; f.descending <- false; f.takeoff <- o; f.drop <- dv
		SoloPathCancel(); SoloBot.move = null; SoloBot.pending = null
		SoloBotDriveWish(dv, 0)
		SoloHud("봇: 포탈로 뛰어듦", 1.0)
		SoloLog("fling: walking off the edge from " + SoloVecStr(o) + " v " + SoloVecStr(dv))
		return
	}
	local v = near ? SoloFlingVelocity(from, f.portal.GetOrigin()) : null
	// already running at it: a few units off the planned takeoff, the planned jump is still the one to take
	if (v == null && near && f.phase == "run") v = f.launch.v
	if (v == null) { SoloFling.s = null; SoloHud(SoloBriefMsg("fling_cant", "봇: 현재 위치에서 포탈로 뛸 수 없음"), 1.5); return }
	f.phase = "air"; f.t0 = Time(); f.last = o; f.descending <- false; f.takeoff <- o; f.jumpV <- v
	SoloPathCancel(); SoloBot.move = null; SoloBot.pending = null
	SoloBotFace(f.portal.GetOrigin())
	// native: a real jump; the air control below (SoloBotAirSteer) carries it onto the portal
	SoloBotDriveJump(Vector(v.x, v.y, 0))
	SoloHud("봇: 포탈로 뛰어듦", 1.0)
	SoloLog("fling: jumped from " + SoloVecStr(o) + " v " + SoloVecStr(v))
}

::SoloFlingTick <- function(t) {
	local f = SoloFling.s
	// any cancel (stop, new order, swap) drops the fling: let go of the held key
	if (::SoloBotForwardHeld && !SoloLongjumpHolding() && (f == null || !("held" in f))) SoloBotHoldForward(false)
	if (f == null || !Solo.ready) return
	if (f.phase == "plan") {
		if (SoloBot.move != null || SoloPath.search != null || SoloBot.pending != null) { SoloFling.s = null; return }
		if (!f.portal.IsValid()) { f.found(null); return }
		if ((f.portal.GetOrigin() - f.search.P).Length() > 1.0) f.search = SoloFlingSearchNew(f.portal)   // shot elsewhere meanwhile
		if (!f.search.done) SoloFlingSearchTick(f.search)
		if (f.search.done) f.found(f.search.L)
		return
	}
	if (f.phase == "coast") {
		if (SoloBot.move != null || SoloPath.search != null || SoloBot.pending != null) { SoloFling.s = null; return }
		local plannedMove = ("plannedMove" in f) ? f.plannedMove : null
		if (t - f.t0 > (plannedMove != null ? 6.0 : 4.0)) {
			SoloFling.s = null; SoloHud(SoloBriefMsg("blocked", "봇: 포탈에서 나온 뒤 착지하지 못함"), 3)
			if (plannedMove != null && plannedMove.onDone != null) plannedMove.onDone(false)
			return
		}
		local o = Solo.bot.GetOrigin(), v = Solo.bot.GetVelocity()
		if (t - f.t0 < 0.18 || v.z > 0 || !SoloGelGroundContact(o)) return
		SoloFling.s = null
		if (plannedMove != null) {
			// the whole move again from the landing (its tail and onDone included): mostly a short walk to the goal
			SoloLog("propulsion fling: landed at " + SoloVecStr(o) + " - going on to " + SoloVecStr(plannedMove.goal))
			if ("retry" in plannedMove) plannedMove.retry()
			else SoloBotGoToThen(plannedMove.goal, null, plannedMove.onDone)
			return
		}
		if (o.z < f.goal.z - 64) SoloLog("propulsion: landed below the crusher lane; searching from the landing")
		SoloLog("propulsion: continuing to button from " + SoloVecStr(o))
		SoloBotCommandMove(f.goal, null)
		return
	}
	if (f.phase == "probe") {
		if (f.probe.paint == null) {
			if (t - f.probe.sent < 0.5) return
			if (f.plannedMove != null) { SoloLog("propulsion fling: no paint reply"); SoloPropFlingFail(f, SoloBriefMsg("fling_cant", "봇: 활주로의 젤을 확인하지 못함")); return }
			SoloLog("propulsion fling: no paint reply, trying an ordinary fling")
			SoloFling.s = null; SoloFlingOrdinary(f.portal); return
		}
		SoloPropFlingStart(f)
		return
	}
	if (f.phase != "air" && f.phase != "nrun" && f.phase != "run") return
	if (SoloBot.move != null || SoloPath.search != null || SoloBot.pending != null) { SoloFling.s = null; return }
	if (f.phase == "nrun") { SoloPropFlingNativeTick(f, t); return }
	if (f.phase == "run") { SoloFlingRunTick(f, t); return }
	local bot = Solo.bot, o = bot.GetOrigin(), v = bot.GetVelocity()
	if ((o - f.last).Length() > 72) {
		SoloFling.s = null
		SoloLog("fling: exited " + SoloVecStr(f.last) + " -> " + SoloVecStr(o) + " v " + SoloVecStr(v))
		SoloLog("fling: through the portal at speed " + v.Length())
		return
	}
	if ("drop" in f && !f.descending) {
		// walking to the edge: a slope or lip on the ledge must not count as the fall, only leaving the floor does
		f.last = o
		if (v.z < -40 && !SoloOnGround(bot)) f.descending = true
		else {
			if (t - f.t0 > 3.0 || !f.portal.IsValid()) {
				SoloFling.s = null; SoloBotBrake()
				SoloLog("fling: did not walk off the edge at " + SoloVecStr(o) + " v " + SoloVecStr(v))
				SoloHud(SoloBriefMsg("portal_enter_fail", "봇: 포탈에 못 들어감"), 1.2)
				return
			}
			// the centre past the edge with the hull still on a rounded lip: the slow walk crept along it at 10 u/s
			// (longjump_intro, 1.5 s on the lip) - push off at full speed, the air control brakes it in the fall
			local w = f.drop
			if (SoloFindFloor(o.x, o.y, f.takeoff.z + 4, f.takeoff.z - 24) == null) w = SoloNorm(w) * SOLO_FLING_MAX_HSPEED
			SoloBotDriveWish(w, 0)
			return
		}
	}
	if (v.z < -10 || o.z < f.last.z - 1) f.descending = true
	f.last = o
	local landed = f.descending && fabs(v.z) < 2
	local stayedOnLedge = !f.descending && t - f.t0 > 0.12 && o.z < f.takeoff.z + 6 && fabs(v.z) < 2
	if (landed || stayedOnLedge || !f.portal.IsValid() || t - f.t0 > 4.0) {
		SoloFling.s = null
		SoloBotBrake()
		if (landed) SoloLog("fling: landed before portal at " + SoloVecStr(o) + " v " + SoloVecStr(v))
		if (stayedOnLedge) SoloLog("fling: did not lift off at " + SoloVecStr(o) + " v " + SoloVecStr(v))
		SoloHud(SoloBriefMsg("portal_enter_fail", "봇: 포탈에 못 들어감"), 1.2)
		return
	}
	// the first ticks: keep the jump's key held (a tick without input lets go of it and the jump left with less speed)
	if (t - f.t0 < 0.05) {
		if ("jumpV" in f) SoloBotDriveWish(Vector(f.jumpV.x, f.jumpV.y, 0), 0)
		return
	}
	// air control: head for the portal centre so it lands inside
	local P = f.portal.GetOrigin()
	local tl = SoloFallTime(v.z, o.z - P.z)
	if (tl <= 0.05) return
	SoloBotAirSteer(P, 0)
}
Solo.tickFns.append(SoloFlingTick)

// ---- Propulsion flings in the path search ---------------------------------------------------------------------------
// A move ping across the pit (mp_coop_paint_red_racer: the strip, the ramp, the far floor portal, out of a wall portal
// high up and across the room) had no way: a portal pair whose exit has no floor in front of it is left out of the
// search (path.nut SoloPortalEdges), and the fling was only there as a radial order. Now each probed propulsion node
// (gel.nut) is checked as the start of a runway at every open upward-facing portal - the same geometry as the radial
// order - and with the strip painted and a landing out of the partner portal, a "propfling" edge goes to that landing.
// The bot runs it like the radial order (SoloPropFlingTry with the planned move) and re-plans from where it lands.
::SOLO_PROPFLING_CHECKS <- 16   // runway geometry checks per portal and search (each walks the strip to the lip)

::SoloPropFlingCandidates <- function() {
	local out = []
	foreach (p, k in SoloPortal.info) {
		if (!k.open || !p.IsValid() || p.GetForwardVector().z < 0.5) continue
		local q = SoloPortalOfGroup(k.group, 1 - k.idx)
		if (q == null || !q.IsValid() || !SoloPortal.info[q].open) continue
		out.append({ portal = p, exit = q, yaws = {}, checks = 0, done = false })
	}
	return out
}

// A probed propulsion node: start a runway check toward a portal (true = a paint probe went out).
::SoloPropFlingSearchNode <- function(s, t, node) {
	local g = s.gel
	if (!("fling" in g)) g.fling <- { cands = SoloPropFlingCandidates(), seen = {}, run = null }
	local fs = g.fling
	if (fs.cands.len() == 0 || fs.run != null) return false
	local key = SoloKey(node.pos)
	if (key in fs.seen) return false
	fs.seen[key] <- true
	foreach (c in fs.cands) {
		if (c.done || c.checks >= SOLO_PROPFLING_CHECKS || !c.portal.IsValid()) continue
		if ("enterPair" in s && c.portal in s.enterPair) continue   // (path.nut SoloPathEnterPortalNext)
		local P = c.portal.GetOrigin(), d = SoloFlat(P - node.pos)
		if (d.Length() < 256 || d.Length() > 2400 || node.pos.z < P.z + 40) continue
		// nodes side by side on one strip see the portal at almost the same angle: one check per half degree
		local yaw = (SoloVecAng(d)[1] * 2.0).tointeger()
		if (yaw in c.yaws) continue
		c.yaws[yaw] <- true
		c.checks++
		local geo = SoloPropFlingGeometry(c.portal, node.pos)
		if (geo == null) continue
		fs.run = { cand = c, node = node, geo = geo }
		SoloGelSend(g, t, geo.samples)
		return true
	}
	return false
}

::SoloPropFlingSearchProbeDone <- function(g, mask) {
	if (!("fling" in g) || g.fling.run == null || ("paint" in g.fling.run)) return false
	g.fling.run.paint <- mask
	return true
}

// The probed runway: painted enough, and a landing out of the partner portal closer to the goal -> the edge.
::SoloPropFlingSearchStep <- function(s) {
	local g = s.gel
	if (!("fling" in g) || g.fling.run == null || !("paint" in g.fling.run)) return false
	local r = g.fling.run, geo = r.geo, c = r.cand
	g.fling.run = null
	local painted = 0, ahead = 0
	foreach (i, sample in geo.samples) {
		if (-geo.back + (i + 0.5) * geo.step < 0) continue
		ahead++
		if ((r.paint & (2 << (i * 2))) != 0) painted++
	}
	// (hand-painted strips read blotchy on the centre line: a third is a runway, as the run itself is the engine's)
	if (ahead == 0 || painted * 3 < ahead) {
		SoloLog(format("path: runway %s -> portal %s not painted (%d/%d)", SoloVecStr(r.node.pos), SoloVecStr(geo.P), painted, ahead))
		return true
	}
	if (!c.exit.IsValid()) { c.done = true; return true }
	// speed into the portal: the run up to the lip (sv_speed_paint_max at most), then the fall down to it
	local run = geo.lipS + geo.back, e = SOLO_WALK_SPEED * SOLO_WALK_SPEED + 2.0 * SOLO_PROPULSION_ACCEL * run
	if (e > SOLO_PROPULSION_MAX * SOLO_PROPULSION_MAX) e = SOLO_PROPULSION_MAX * SOLO_PROPULSION_MAX
	local fall = geo.lip.z - geo.P.z
	local speed = sqrt(e + 2.0 * SOLO_GRAVITY * (fall > 0 ? fall : 0.0))
	local landing = SoloFlingExitLanding(c.exit, speed)
	c.done = true   // the landing hangs on the exit (its catapult) far more than on which strip node starts the run
	if (landing == null || SoloInHazard(landing)) {
		SoloLog("path: propulsion fling into " + SoloVecStr(geo.P) + ": no landing out of " + c.exit + " (speed ~" + speed.tointeger() + ")")
		return true
	}
	if ((landing - s.goal).Length() >= (r.node.pos - s.goal).Length() - SOLO_CELL) {
		SoloLog("path: propulsion fling into " + SoloVecStr(geo.P) + " lands at " + SoloVecStr(landing) + " - no closer to the goal")
		return true
	}
	local cost = geo.lipS * 0.65 + (landing - geo.lip).Length() * SOLO_WALK_SPEED / speed + 120.0
	SoloLog(format("path: propulsion fling %s -> lip %s -> portal %s -> landing %s (painted %d/%d, ~%d u/s)",
		SoloVecStr(r.node.pos), SoloVecStr(geo.lip), SoloVecStr(geo.P), SoloVecStr(landing), painted, ahead, speed.tointeger()))
	SoloPathPush(s, r.node, landing, cost, "propfling", c.portal, { start = r.node.pos, landing = landing })
	return true
}

// Where a body thrown out of portal `q` at `speed` comes down. A catapult around the portal's mouth (the maps aim
// their flings that way: red_racer's catapult_launch_exit) throws it at its launch target, an info_target out in
// front - VScript cannot read the catapult's launchTarget, so take the one straight along the portal's facing.
// Without one, the plain arc straight out of the portal.
::SoloFlingExitLanding <- function(q, speed) {
	local qo = q.GetOrigin(), nq = q.GetForwardVector(), mouth = qo + nq * 20.0
	local e = null
	while ((e = Entities.FindByClassname(e, "trigger_catapult")) != null) {
		local rel = mouth - e.GetOrigin(), lo = e.GetBoundingMins(), hi = e.GetBoundingMaxs()
		if (rel.x < lo.x - 16 || rel.x > hi.x + 16 || rel.y < lo.y - 16 || rel.y > hi.y + 16 || rel.z < lo.z - 16 || rel.z > hi.z + 16) continue
		local f = SoloCatapultTargetFloor(qo, nq)
		if (f != null) {
			SoloLog("path: exit " + q + " is in catapult " + e.GetName() + " - lands by its target at " + SoloVecStr(f))
			return f
		}
	}
	return SoloFlingArcLanding(qo + nq * 24.0, nq * speed)
}

::SoloCatapultTargetFloor <- function(qo, nq) {
	local h = SoloFlat(nq)
	if (h.Length() < 0.3) return null
	h = SoloNorm(h)
	local best = null, bestDot = 0.94, e = null
	while ((e = Entities.FindByClassname(e, "info_target")) != null) {
		local d = SoloFlat(e.GetOrigin() - qo), L = d.Length()
		if (L < 128 || L > 4000) continue
		local dot = SoloDot(d * (1.0 / L), h)
		if (dot > bestDot) { bestDot = dot; best = e }
	}
	if (best == null) return null
	local p = best.GetOrigin()
	return SoloFindFloor(p.x, p.y, p.z + 24, p.z - 300)
}

// ---- catapult chains: a body that comes out of a portal into a catapult trigger is thrown at the trigger's launch
// target (tools/brushfloors.py: SoloCatapultData, VScript cannot read launchTarget), and where it comes down can be
// another catapult - a faith plate the catch aims at (mp_coop_lobby_3's course entrances: a slanted panel high up,
// a catch trigger around its mouth throwing the body down onto the plate, the plate up onto the course's ledge).

// The catapult trigger the player body with its feet at `feet` overlaps: { ent, target (its launch target's origin),
// on (always on, from the map's data) }, or null
::SoloCatapultAtBody <- function(feet) {
	if (SoloCatapultData.len() == 0) return null
	local e = null
	while ((e = Entities.FindByClassname(e, "trigger_catapult")) != null) {
		local m = e.GetModelName()
		if (!(m in SoloCatapultData)) continue
		local box = SoloEntWorldBox(e), lo = box.mins, hi = box.maxs
		if (feet.x + 16 < lo.x || feet.x - 16 > hi.x || feet.y + 16 < lo.y || feet.y - 16 > hi.y || feet.z + 72 < lo.z || feet.z - 32 > hi.z) continue   // (a plate's trigger can sit just under the floor it throws from)
		local t = Entities.FindByName(null, SoloCatapultData[m].target)
		if (t == null) continue
		return { ent = e, target = t.GetOrigin(), on = SoloCatapultData[m].on }
	}
	return null
}

::SOLO_CATAPULT_CHAIN_MAX <- 4
// Where a body caught by catapult `cat` comes to rest: on the floor at (or under) its launch target - or, landing in
// another catapult, thrown on from there. null: a catapult the map switches (on or off now: unknown) in the chain, no
// floor, a hazard, a loop.
::SoloCatapultChainLanding <- function(cat) {
	local seen = {}, names = ""
	for (local i = 0; i < SOLO_CATAPULT_CHAIN_MAX; i++) {
		if (!cat.on || (cat.ent in seen)) return null
		seen[cat.ent] <- true
		names += " " + cat.ent
		local T = cat.target
		// a target on the next plate: that plate's trigger first - the plate is an entity, so the floor trace goes
		// through it to the floor far below (mp_coop_lobby_3: the catch's target on the course 3 plate, the floor
		// found 288u under it and the chain ended there)
		local next = SoloCatapultAtBody(T)
		if (next != null && next.ent != cat.ent) { cat = next; continue }
		local f = SoloFindFloor(T.x, T.y, T.z + 24, T.z - SOLO_MAX_DROP)
		if (f == null || SoloInHazard(f)) return null
		next = SoloCatapultAtBody(f)
		if (next == null) {
			SoloLog("catapult chain" + names + " lands at " + SoloVecStr(f))
			return f
		}
		cat = next
	}
	return null
}

// The first catapult a body at centre `c` moving at `v` flies into within `secs` (before its arc meets anything), or
// null
::SoloArcCatapult <- function(c, v, secs) {
	if (SoloCatapultData.len() == 0) return null
	local prev = c
	for (local t = 0.0; t <= secs; t += 0.04) {
		local p = c + Vector(v.x * t, v.y * t, v.z * t - 0.5 * SOLO_GRAVITY * t * t)
		if (t > 0.0 && SoloTrace(prev, p, SoloIgnore()).hit) return null
		local cat = SoloCatapultAtBody(p - Vector(0, 0, 36))
		if (cat != null) return cat
		prev = p
	}
	return null
}

// A body coming out of portal `q` (stepping into its partner: slow) that is caught by a catapult on the way out:
// where the chain of throws sets it down, or null (no catapult there, or the chain cannot be followed).
::SOLO_PORTAL_EXIT_SPEED <- 200.0
::SoloPortalExitCatapultLanding <- function(q) {
	local qo = q.GetOrigin(), nq = q.GetForwardVector()
	local cat = SoloArcCatapult(qo + nq * 24.0, nq * SOLO_PORTAL_EXIT_SPEED, 2.0)
	if (cat == null) return null
	local f = SoloCatapultChainLanding(cat)
	if (f != null) SoloLog("portal " + q + ": its exit is caught by catapult " + cat.ent + " - lands at " + SoloVecStr(f))
	return f
}

// Where a body in the air (feet at `feet`, velocity `v`) comes down: thrown on by a catapult it is in or flies into
// (the chain's landing), else where its arc meets a floor. null: not known.
::SoloAirborneLanding <- function(feet, v) {
	local cat = SoloCatapultAtBody(feet)
	if (cat == null) cat = SoloArcCatapult(feet + Vector(0, 0, 36), v, 3.0)
	if (cat != null) return SoloCatapultChainLanding(cat)
	return SoloFlingArcLanding(feet + Vector(0, 0, 36), v)
}

// The feet's arc from body centre `c` with velocity `v` until it meets something: a floor there is the landing.
::SoloFlingArcLanding <- function(c, v) {
	local feet = c - Vector(0, 0, 36), prev = feet
	for (local t = 0.04; t <= 5.0; t += 0.04) {
		local p = feet + Vector(v.x * t, v.y * t, v.z * t - 0.5 * SOLO_GRAVITY * t * t)
		local tr = SoloTrace(prev, p, SoloIgnore())
		if (tr.hit) {
			local f = SoloFindFloor(tr.pos.x, tr.pos.y, tr.pos.z + 12, tr.pos.z - 32)
			return f != null && !SoloInHazard(f) ? f : null
		}
		if (SoloInHazard(p)) return null
		prev = p
	}
	return null
}

// The move reached a "propfling" waypoint's runway node: hand over to the fling, the move resumes from the landing.
::SoloBotPropFlingWp <- function(t, m, wp) {
	SoloBot.move = null
	local portal = wp.portal
	local ok = portal.IsValid() && (portal in SoloPortal.info) && SoloPortalOpen(portal) && SoloPropFlingTry(portal, wp.gel.start, m)
	if (ok) return
	SoloLog("propulsion fling: planned run from " + SoloVecStr(wp.gel.start) + " is gone")
	SoloHud(SoloBriefMsg("fling_cant", "봇: 주황 젤 활주로로 포탈에 뛰어들 수 없음"), 1.5)
	if (m.onDone != null) m.onDone(false)
}

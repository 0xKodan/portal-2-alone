// Sample live paint on floors, walls, and light bridges for path search and movement.
::SOLO_GEL_BATCH <- 12
::SOLO_GEL_SPEED <- 485.0 // bounce_paint_min_speed defaults to 500; leave a margin for the hull and tick timing
::SoloGelBatchId <- 0
// Fastest sideways speed a descent leg may need. The flights are long (1.7s off the ledge, ~2.9s per rebound) and the
// rebound keeps the speed it hit the gel with, so the air steering (strafing past the 60u/s key cap, drive.nut
// SoloAirWish) builds well past the 170 a fling launch is held to. (Was SOLO_FLING_MAX_HSPEED * 0.85 = 144 after the
// native port: every leg of mp_coop_paint_redirect's descent was "too fast" and the bot never found the way down.)
::SOLO_GEL_DESCENT_HSPEED <- 272.0
::SoloMapGelDescent <- null
::SoloMapWallJump <- null
::SoloMapLongjumps <- null   // map fix: long jump runway lanes searched first (longjump.nut)
::SoloMapLongjumpRebound <- null   // map fix: a wall across a long jump that throws the body back (longjump.nut)

::SoloGelAvailable <- function() {
	return GetMapName().find("mp_coop_paint_") == 0 ||
		Entities.FindByClassname(null, "info_paint_sprayer") != null ||
		Entities.FindByClassname(null, "prop_paint_bomb") != null
}

::SoloGelSearchInit <- function(s) {
	if (!SoloGelAvailable()) return
	s.gel <- { queue = [], pending = [], nodes = [], id = 0, sent = 0.0, direction = 0, runway = null, paintAt = {} }
	if (::SoloMapWallJump != null && s.goalWaypoint == null)
		s.gel.wallJump <- ::SoloMapWallJump(s.goal)
	if (::SoloMapLongjumpRebound != null && s.goalWaypoint == null)
		s.gel.rebound <- ::SoloMapLongjumpRebound(s.goal)
	if (::SoloMapGelDescent != null && s.goalWaypoint == null) {
		local route = ::SoloMapGelDescent(s.open[0].pos, s.goal)
		if (route != null) {
			// A partial path off the starting ledge can strand the bot on the wrong side of the pit.
			s.keepStartOnPartial <- true
			if (s.funnels.len() > 0) s.gel.descent <- route
		}
	}
	SoloLongjumpSeedInit(s)
}

::SoloGelSearchReady <- function(s, t) {
	if (!("gel" in s)) return true
	local g = s.gel
	if (g.pending.len() > 0) {
		if (t - g.sent < 0.5) return false
		SoloLog("gel probe: no plugin response, continuing with ordinary movement")
		delete s.gel
		return true
	}
	if (!SoloLongjumpSeedReady(s, g, t)) return false
	if ("wallJump" in g && g.wallJump != null && !("paint" in g.wallJump)) {
		g.wallOwner <- g.wallJump
		SoloGelSend(g, t, g.wallJump.samples)
		return false
	}
	if ("rebound" in g && g.rebound != null && !("paint" in g.rebound)) {
		g.wallOwner <- g.rebound
		SoloGelSend(g, t, g.rebound.samples)
		return false
	}
	if ("descent" in g && g.descent != null) {
		if (!("descentLandings" in g)) g.descentLandings <- []
		local index = g.descentLandings.len()
		local samples = g.descent.landings[index]
		if (!("descentPaint" in g)) {
			local points = []
			foreach (p in samples) points.append({ pos = p })
			SoloGelSend(g, t, points)
			return false
		}
		local floors = []
		foreach (i, p in samples) {
			if (((g.descentPaint >> (i * 2)) & 1) == 0) continue
			local floor = SoloFindFloor(p.x, p.y, p.z + 4, p.z - 4)
			if (floor != null) floors.append(floor)
		}
		delete g.descentPaint
		if (floors.len() == 0) {
			SoloLog("gel: descent platform " + (index + 1) + " has no usable bounce paint in " + samples.len() + " samples")
			g.descent = null
			return true
		}
		g.descentLandings.append(floors)
		if (g.descentLandings.len() < g.descent.landings.len()) return false
		local route = g.descent
		g.descent = null
		SoloGelPlanDescent(s, route, g.descentLandings)
	}
	return true
}

::SoloGelQueue <- function(s, cur) {
	if (!("gel" in s)) return
	local z = Vector(0, 0, 3)
	local tr = SoloTrace(cur.pos + z, cur.pos - z, SoloIgnore())
	if ((tr.hit && tr.frac > 0 && fabs(tr.pos.z - cur.pos.z) < 2) ||
		SoloEntFloorZ(cur.pos.x, cur.pos.y, cur.pos.z + 2, cur.pos.z - 2, "projected_wall_entity") != null)
		s.gel.queue.append(cur)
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
	local wall = "direction" in points[0]
	local cmd = (wall ? "cmd1 solo_wall_gel_probe " : "cmd1 solo_gel_probe ") + g.id
	foreach (n in g.pending) {
		cmd += format(" %.2f %.2f %.2f", n.pos.x, n.pos.y, n.pos.z)
		if (wall) cmd += " " + n.direction
	}
	SoloServerCmd(cmd)
}

::SoloGelProbeDone <- function(id, mask) {
	if (SoloPortalRunProbes.len() != 0) SoloPortalRunPaintDone(id, mask)
	SoloFunnelGelProbeDone(id, mask)
	SoloPropFlingProbeDone(id, mask)
	local m = SoloBot.move
	if (m != null && ("gelProbe" in m) && m.gelProbe.id == id) m.gelProbe.paint = mask
	if (m != null && ("landProbe" in m) && m.landProbe.id == id) m.landProbe.paint = mask
	if (m != null && ("longjump" in m) && m.longjump.probe != null && m.longjump.probe.id == id) m.longjump.probe.paint = mask
	if (m != null && ("speedRun" in m)) {
		local r = m.speedRun
		if (r.id == id && r.pending.len() > 0) {
			r.samples = r.pending
			r.paint = mask
			r.pending = []
		}
	}
	local s = SoloPath.search
	if (s == null || !("gel" in s) || id != s.gel.id || s.gel.pending.len() == 0) return
	local g = s.gel
	if (SoloLongjumpSeedProbeDone(g, mask)) {}
	else if (SoloPropFlingSearchProbeDone(g, mask)) {}
	else if ("direction" in g.pending[0]) g.wallOwner.paint <- mask
	else if ("descent" in g && g.descent != null) g.descentPaint <- mask
	else if (g.runway != null) g.runway.paint <- mask
	else foreach (i, n in g.pending) {
		local paint = (mask >> (i * 2)) & 3
		if (paint != 0) {
			g.nodes.append({ node = n, paint = paint })
			g.paintAt[SoloKey(n.pos)] <- paint   // long jump runways read the strip behind a bounce cell (longjump.nut)
		}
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

// The paint where the current waypoint comes down (drop / leap / gel jump landing), asked once per waypoint: a body
// landing on repulsion gel crouches so it does not bounce off again (bot.nut, SoloBotGelLandCheck)
::SoloGelLandingProbe <- function(m, t, pos) {
	if (!("landProbe" in m) || m.landProbe.k != m.k) {
		m.landProbe <- { k = m.k, id = 0, pending = [], sent = t, paint = null }
		SoloGelSend(m.landProbe, t, [{ pos = pos }])
	}
	return m.landProbe
}

::SoloGelGroundContact <- function(o) {
	local f = SoloFindFloor(o.x, o.y, o.z + 4, o.z - 7)
	return f != null && fabs(f.z - o.z) <= 4
}

::SoloGelArcWhy <- ""   // why the last SoloGelArcClear said no (descent diagnostics)

// Validate the feet/head and both sides along the planned arc, including any vertical rise before steering.
::SoloGelArcClear <- function(s, from, to, flight, delay, vz, board) {
	local delta = SoloFlat(to - from), dir = SoloNorm(delta)
	local side = Vector(-dir.y, dir.x, 0) * SOLO_HALF
	local prev = from
	for (local i = 1; i <= 12; i++) {
		local t = flight * (i / 12.0)
		local fraction = t <= delay ? 0.0 : (t - delay) / (flight - delay)
		local p = from + delta * fraction + Vector(0, 0, vz * t - SOLO_GRAVITY * t * t * 0.5)
		if (SoloInHazard(p)) { ::SoloGelArcWhy = "hazard@" + i; return false }
		if (SoloPathCrossesFunnel(s, prev, p, i >= 11 ? board : null)) { ::SoloGelArcWhy = "beam@" + i; return false }
		foreach (z in [4.0, 68.0]) {
			local a = prev + Vector(0, 0, z), b = p + Vector(0, 0, z)
			if (SoloSegmentBlocked(a, b)) { ::SoloGelArcWhy = "blocked@" + i; return false }
			if (SoloSegmentInEntSolid(a, b, 0.0)) { ::SoloGelArcWhy = "entsolid@" + i; return false }
			foreach (off in [Vector(0, 0, 0), side, side * -1]) {
				if (SoloTrace(a + off, b + off, SoloIgnore()).hit) { ::SoloGelArcWhy = "wall@" + i + " " + SoloVecStr(b + off); return false }
			}
		}
		prev = p
	}
	return true
}

// Plan consecutive rebounds using the speed at each impact. The map supplies the deep ledge and
// painted landing candidates; the final arc comes from the live beam and joins its ordinary exits.
::SoloGelDescentLeg <- function(s, from, to, vz, board) {
	local flight = SoloFallTime(vz, from.z - to.z)
	if (flight <= 0) return null
	local speed = SoloFlat(to - from).Length() / flight
	local why = null
	if (speed > SOLO_GEL_DESCENT_HSPEED) why = "too fast " + speed.tointeger()
	else if (!SoloGelArcClear(s, from, to, flight, 0.0, vz, board)) why = ::SoloGelArcWhy
	if (why != null) {
		// remember one reason per leg kind for the failure log (SoloGelPlanDescent)
		if ("descentWhy" in s) {
			local k = (board != null ? "board " : "leg ") + SoloKey(to)
			if (!(k in s.descentWhy)) s.descentWhy[k] <- SoloVecStr(from) + " -> " + SoloVecStr(to) + ": " + why
		}
		return null
	}
	return { from = from, to = to, vz = vz, flight = flight }
}

::SoloGelDescentRoute <- function(s, route, landings, boards, from, legs, vz) {
	if (legs.len() == landings.len()) return SoloGelDescentExits(s, route, boards, from, legs, vz)
	foreach (floor in landings[legs.len()]) {
		local leg = SoloGelDescentLeg(s, from, floor, vz, null)
		if (leg == null) continue
		legs.append(leg)
		local rebound = SOLO_GRAVITY * leg.flight - vz - 20.0
		if (rebound < SOLO_GEL_SPEED) rebound = SOLO_GEL_SPEED
		local exits = SoloGelDescentRoute(s, route, landings, boards, floor, legs, rebound)
		if (exits.len() != 0) return exits
		legs.pop()
	}
	return []
}

::SoloGelDescentBoards <- function(s, route) {
	local boards = []
	foreach (fe in s.funnels) {
		local base = 0.0
		foreach (i, sg in fe.chain) {
			local landings = fe.exits
			if ("catwalk" in route) {
				local deck = i == fe.chain.len() - 1 ? SoloFunnelCatwalkExit(sg, base, route.catwalk) : null
				landings = deck != null ? [deck] : []
			}
			if (landings.len() != 0) boards.append({ chain = fe.chain, seg = sg, base = base, landings = landings })
			base += sg.len
		}
	}
	return boards
}

::SoloGelDescentExits <- function(s, route, boards, from, legs, vz) {
	// (the same last bounce comes up once per earlier landing: a failed one is not worked out again)
	local memo = SoloKey(from) + "/" + (vz / 25.0).tointeger()
	if (!("descentDead" in s)) s.descentDead <- {}
	if (memo in s.descentDead) return []
	local exits = []
	foreach (board in boards) {
		local sg = board.seg
		local along = SoloDot(from - sg.s, sg.f)
		local entries = [along, along - 48.0, along + 48.0]
		if ("boardNear" in route) {
			// The beam lands wherever the human's wall portal is: also try along it on both sides of the usual point
			// (mp_coop_paint_redirect: a portal 41u off the tested spot left every planned board point unreachable).
			local near = SoloDot(route.boardNear - sg.s, sg.f)
			entries = [near]
			for (local k = 48.0; k <= 144.0; k += 48.0) { entries.append(near - k); entries.append(near + k) }
			entries.extend([along, along - 48.0, along + 48.0])
		}
		local level = fabs(sg.f.z) < 0.1
		foreach (a in entries) {
			if (a < 24 || a > sg.len - 24) continue
			local count = exits.len()
			local axis = sg.s + sg.f * a
			local side = SoloNorm(Vector(-sg.f.y, sg.f.x, 0))
			if (SoloDot(from - axis, side) < 0) side *= -1
			// Board a horizontal beam below its axis to keep the descending arc clear of overhead lips; failing that, a
			// little nearer to (or straight under) the axis.
			local last = null
			foreach (o in (level ? [[32, 60], [0, 60], [32, 36], [0, 36]] : [[32, 36]])) {
				local p = axis + side * o[0] - Vector(0, 0, o[1])
				last = SoloGelDescentLeg(s, from, p, vz, sg.ent)
				if (last != null) break
			}
			if (last == null) continue
			local flight = clone legs
			flight.append(last)
			foreach (x in board.landings) {
				local ride = x.along - (board.base + a)
				if (ride < 16) continue
				local w = { funnel = true, chain = board.chain, a1 = x.along, Q = x.Q,
					descent = { legs = flight, seg = sg } }
				if ("deck" in x) w.deck <- x.deck
				exits.append({ pos = x.F, waypoint = w, cost = 240.0 + ride * 0.8 })
			}
			if (exits.len() > count) break
		}
	}
	if (exits.len() == 0) s.descentDead[memo] <- true
	return exits
}

::SoloGelPlanDescent <- function(s, route, landings) {
	local lip = SoloFindFloor(route.lip.x, route.lip.y, route.lip.z + 4, route.lip.z - 4)
	if (lip == null) return
	local legs = []
	local boards = SoloGelDescentBoards(s, route)
	if (boards.len() == 0) { SoloLog("gel: descent beam does not reach a usable exit"); return }
	s.descentWhy <- {}
	local exits = SoloGelDescentRoute(s, route, landings, boards, lip, legs, SOLO_JUMP_SPEED)
	if (exits.len() == 0) {
		local counts = ""
		foreach (l in landings) counts += " " + l.len()
		SoloLog("gel: descent has no reachable funnel exit from sampled paint (painted landings" + counts + ", " + boards.len() + " beam boards)")
		local n = 0
		foreach (k, why in s.descentWhy) if (n++ < 12) SoloLog("gel:   failed " + why)
		delete s.descentWhy
		return
	}
	delete s.descentWhy
	local cost = null
	foreach (x in exits) {
		local c = x.cost + (s.goal - x.pos).Length()
		if (cost == null || c < cost) cost = c
	}
	s.descent <- { lip = lip, exits = exits, cost = cost }
	s.open[0].f = SoloPathEstimate(s, s.open[0].pos)
	local chosen = ""
	foreach (leg in legs) chosen += " " + SoloVecStr(leg.to)
	SoloLog("gel: descent landings" + chosen + " with " + exits.len() + " funnel exits")
}

::SoloGelDescentExpand <- function(s, cur) {
	if (!("descent" in s)) return
	local lip = s.descent.lip, d = (lip - cur.pos).Length()
	if (d > SOLO_CELL * 1.5 || !SoloWalkable(cur.pos, lip) || SoloPathCrossesFunnel(s, cur.pos, lip, null)) return
	local launch = { pos = lip, prev = cur, type = "walk", portal = null, g = cur.g + d }
	foreach (x in s.descent.exits) SoloPathPush(s, launch, x.pos, x.cost, "funnel", x.waypoint, null)
}

::SoloBotGelDescentTick <- function(t, m, descent, o, v) {
	local bot = Solo.bot, legs = descent.legs
	if (!("descentMove" in m) || m.descentMove.k != m.k)
		m.descentMove <- { k = m.k, leg = 0, launched = null, started = t, impact = null, deadline = 0.0 }
	local g = m.descentMove, leg = legs[g.leg]
	local last = g.leg == legs.len() - 1
	if (last && g.launched != null) {
		local loc = SoloFunnelLocate([descent.seg], o + Vector(0, 0, 36))
		if (loc != null && loc.d < SOLO_FUNNEL_R - 6 && descent.seg.ent.IsValid()) return true
		// The beam already holds the hull but the centre is not in yet: hands off - it pulls the body in by itself.
		// Air steering on here went through the funnel branch of SoloBotDriveWish (turn the real view toward each
		// tick's air key and hold W, which the beam moves the body along): the strafing key swung the view about and
		// pushed against the pull - the bot thrashed on boarding (mp_coop_paint_redirect)
		if (SoloBotInFunnel()) {
			if (!("held" in g)) {
				g.held <- t
				SoloLog(format("gel: descent held by the beam at %s (d %.0f) - letting it pull in", SoloVecStr(o), loc != null ? loc.d : -1.0))
			}
			if (t - g.held < 2.0 && g.deadline < t + 0.2) g.deadline = t + 0.2
			return false
		}
	}
	if (g.launched == null) {
		local d = SoloFlat(leg.from - o)
		if (t - g.started > 4.0 || fabs(o.z - leg.from.z) > 24) {
			SoloBotMoveFail("no_path", "봇: 파란 젤로 뛰어들 위치에 못 감")
			return false
		}
		if (d.Length() > 5 || !SoloOnGround(bot)) {
			local want = d * 8.0
			if (want.Length() > SOLO_WALK_SPEED) want = SoloNorm(want) * SOLO_WALK_SPEED
			SoloBotVel(Vector(want.x, want.y, v.z))
			return false
		}
		local points = []
		for (local i = 1; i < legs.len(); i++) points.append({ pos = legs[i].from })
		local check = SoloGelMovementProbe(m, t, points)
		SoloBotVel(Vector(0, 0, v.z))
		if (check.paint == null && t - check.sent < 0.5) return false
		local live = false
		foreach (sg in SoloFunnelSegs())
			if (sg.ent == descent.seg.ent && (sg.s - descent.seg.s).Length() < 8) live = true
		foreach (i, p in points) if (check.paint == null || ((check.paint >> (i * 2)) & 1) == 0) live = false
		if (!live) { SoloBotMoveFail("no_path", "봇: 파란 젤 점프 경로가 바뀜"); return false }
		g.launched = t
		g.deadline = t + leg.flight + 0.55
		local want = SoloFlat(leg.to - o) * (1.0 / leg.flight)
		// native: a jump when the leg starts upward (on gel the engine's own bounce), else walk off; steered in the air
		SoloBotVel(Vector(want.x, want.y, leg.vz > 100 ? leg.vz : 0.0))
		SoloLog("gel: descent off ledge at " + SoloVecStr(o))
		return false
	}
	local dt = t - g.launched, d = SoloFlat(leg.to - o)
	if (!last && dt > 0.3 && d.Length() < 24) {
		local h = o.z - leg.to.z
		// A fast impact and the game's rebound can both occur between script ticks.
		// Keep the predicted contact time from the descent, then confirm the velocity reversal.
		if (v.z < -100 && h >= 0) {
			local untilImpact = SoloFallTime(v.z, h)
			if (untilImpact <= 0.18 && (d - SoloFlat(v) * untilImpact).Length() < 24)
				g.impact = t + untilImpact
		}
		local grounded = fabs(h) < 6 && SoloGelGroundContact(o)
		local rebounded = g.impact != null && v.z > 100 && h >= -4 &&
			t >= g.impact - 0.04 && t <= g.impact + 0.18
		if (grounded || rebounded) {
			local elapsed = rebounded && t > g.impact ? t - g.impact : 0.0
			g.leg++; g.launched = t; g.impact = null
			local next = legs[g.leg]
			local vz = next.vz - SOLO_GRAVITY * elapsed
			local flight = SoloFallTime(vz, o.z - next.to.z)
			if (flight <= 0) { SoloBotMoveFail("no_path", "봇: 파란 젤 반동이 부족함"); return false }
			g.deadline = t + flight + 0.55
			// the engine's rebound goes up as it is; the air control steers onto the next landing
			SoloBotAirSteer(next.to, 0)
			SoloLog(format("gel: descent bounce %d at %s (engine vz %.0f, planned vz %.0f)",
				g.leg, SoloVecStr(o), v.z, vz))
			return false
		}
	}
	if (t > g.deadline || (!last && o.z < leg.to.z - 16)) {
		SoloLog(format("gel: descent leg %d missed %s at %s, vel %s",
			g.leg, SoloVecStr(leg.to), SoloVecStr(o), SoloVecStr(v)))
		SoloBotMoveFail("no_path", last ? "봇: 파란 젤에서 유도 터널에 못 들어감" : "봇: 파란 젤 플랫폼에 착지 못 함")
		return false
	}
	SoloBotAirSteer(leg.to, 0)
	return false
}

::SoloGelExpandNext <- function(s, t) {
	if (!("gel" in s)) return false
	local g = s.gel
	if (SoloLongjumpSeedStep(s)) return true
	if (g.runway != null) {
		local runway = g.runway
		g.runway = null
		SoloPropulsionLandings(s, runway)
		return true
	}
	if (SoloPropFlingSearchStep(s)) return true
	if (g.nodes.len() == 0) return false
	local entry = g.nodes[0], dir = SOLO_DIRS[g.direction]
	// a runway into a portal far ahead (fling.nut), once per node before its eight directions
	if ((entry.paint & 2) != 0 && SoloPropFlingSearchNode(s, t, entry.node)) return true
	if (++g.direction >= SOLO_DIRS.len()) { g.direction = 0; g.nodes.remove(0) }
	if ((entry.paint & 1) != 0) {
		SoloBounceLandings(s, entry.node, dir)
		SoloLongjumpLandings(s, entry.node, dir)
	}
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
	local fromBridge = SoloEntFloorZ(p.x, p.y, p.z + 2, p.z - 2, "projected_wall_entity") != null
	local distances = fromBridge ? [48.0, 72.0, 96.0, 144.0, 180.0, 192.0, 216.0, 240.0, 264.0] :
		[48.0, 72.0, 96.0, 144.0, 192.0, 240.0, 264.0]
	foreach (distance in distances) {
		local q = p + dir * distance
		local f = SoloFindFloor(q.x, q.y, ceiling, p.z - 100.0)
		if (f == null || SoloKey(f) in s.closed || SoloInHazard(f)) continue
		local rise = f.z - p.z
		if (rise <= SOLO_JUMP_UP && (distance < 144.0 || SoloWalkable(p, f))) continue
		local flight = SoloFallTime(SOLO_GEL_SPEED, -rise)
		local delay = rise > SOLO_JUMP_UP ? (2.0 * SOLO_GEL_SPEED / SOLO_GRAVITY - flight + 0.05) : 0.0
		if (fromBridge) {
			// A gap gives the bot space to gain height while already steering toward the shelf.
			local latest = flight - distance / (SOLO_WALK_SPEED * 0.95)
			if (latest < 0) continue
			if (delay > latest) delay = latest
		}
		local found = false
		// A straight arc from the take-off first, off the floor and off a bridge alike (a running jump onto the gel - the
		// jump itself bounces, keeping the run's speed: SoloBotGelRunTick), the wait at the shelf's face only when that
		// arc hits it (a bridge also tries half the wait between). The bridge used to try the full wait first: a standing
		// pop and a slow air-steered drift where running on into the jump was quicker (mp_coop_paint_bridge).
		local waits = delay > 0 ? (fromBridge ? [0.0, delay * 0.5, delay] : [0.0, delay]) : [0.0]
		local straightWhy = ""   // why the straight arc (a running jump) was not taken, for the move's log
		foreach (wait in waits) {
			if (flight <= wait || distance > SOLO_WALK_SPEED * (flight - wait)) {
				if (wait == 0.0) straightWhy = format("too far for the flight (%.0fu in %.2fs)", distance, flight)
				continue
			}
			if (!SoloGelArcClear(s, p, f, flight, wait, SOLO_GEL_SPEED, null)) {
				if (wait == 0.0) straightWhy = "straight arc " + ::SoloGelArcWhy
				continue
			}
			SoloPathPush(s, cur, f, distance + 90.0, "gel", null,
				{ takeoff = p, delay = wait, fromBridge = fromBridge, straightWhy = straightWhy })
			found = true
			break
		}
		if (found) break
	}
}

// A running jump onto the take-off gel (native, off the floor, the arc straight from the take-off: delay 0). Pressing jump
// on repulsion gel bounces at once and keeps the run's speed, so the body leaves already moving toward the shelf at the
// planned speed. A standing pop gets its sideways speed from the air control only (60 u/s along the key, then a curving
// strafe): mp_coop_paint_redirect's 144u leap came down 46u short. Run-up spot: SOLO_GEL_RUNUP behind the take-off on the
// same floor, else null (the standing pop).
::SOLO_GEL_RUNUP <- 40.0
::SoloGelRunUp <- function(wp) {
	if ("rebound" in wp.gel && wp.gel.rebound) return null   // (coming down onto the gel from a fall: no take-off run)
	if (wp.gel.delay > 0.0) {
		SoloLog(format("gel: standing jump - the plan waits %.2fs at the shelf's face (%s)", wp.gel.delay,
			"straightWhy" in wp.gel ? wp.gel.straightWhy : "planned before the running jump"))
		return null
	}
	local takeoff = wp.gel.takeoff, flat = SoloFlat(wp.pos - takeoff), distance = flat.Length()
	if (distance < 8.0) return null
	local flight = SoloFallTime(SOLO_GEL_SPEED, takeoff.z - wp.pos.z)
	if (flight <= 0) return null
	local dir = flat * (1.0 / distance), speed = distance / flight
	if (speed > SOLO_WALK_SPEED) speed = SOLO_WALK_SPEED
	foreach (back in [SOLO_GEL_RUNUP, SOLO_GEL_RUNUP * 0.6]) {
		local p = takeoff - dir * back
		local f = SoloFindFloor(p.x, p.y, takeoff.z + 8, takeoff.z - 8)
		if (f != null && !SoloInHazard(f) && SoloWalkable(f, takeoff))
			return { from = f, dir = dir, speed = speed, vel = dir * speed, stage = 0 }
		SoloLog("gel: no run-up " + back + "u behind the take-off: " + (f == null ? "no floor" :
			SoloInHazard(f) ? "hazard" : "no walk to the take-off") + " at " + SoloVecStr(f != null ? f : p))
	}
	SoloLog("gel: standing jump - no room to run up to " + SoloVecStr(takeoff))
	return null
}

// A path's gel jump whose take-off is reached from off the jump's line gets the run-up spot as a walk waypoint before
// the take-off: the bot walks there first and comes into the take-off along the line, running straight on into the
// jump (SoloBotGelRunTick) - not to the take-off and then round to the spot behind it. The run-up found here is kept
// on the waypoint for the jump itself (wp.gel.runUp).
::SoloGelPlaceRunUps <- function(path, o) {
	for (local i = path.len() - 1; i >= 1; i--) {
		local wp = path[i]
		if (wp.type != "gel" || !("gel" in wp) || wp.gel == null || !("takeoff" in wp.gel)) continue
		if ("rebound" in wp.gel && wp.gel.rebound) continue
		if (!("runUp" in wp.gel)) wp.gel.runUp <- SoloGelRunUp(wp)
		local run = wp.gel.runUp, takeoff = wp.gel.takeoff
		if (run == null || SoloFlat(path[i - 1].pos - takeoff).Length() > 8.0) continue
		local a = i >= 2 ? path[i - 2].pos : o
		local off = SoloFlat(takeoff - a), along = SoloDot(off, run.dir), lane = (off - run.dir * along).Length()
		if (along > 24.0 && lane < 12.0 + along * 0.4) continue   // already comes in along the line
		if (fabs(a.z - run.from.z) > 24.0 || !SoloWalkable(a, run.from)) {
			SoloLog("gel: run-up spot " + SoloVecStr(run.from) + " not walkable straight from " + SoloVecStr(a) + " - via the take-off")
			continue
		}
		path.insert(i - 1, { pos = run.from, type = "walk", portal = null })
		SoloLog("gel: run-up spot " + SoloVecStr(run.from) + " walked to before the take-off " + SoloVecStr(takeoff))
	}
	return path
}

// The jump the gel bounces at once: the real key (cmd2 +jump), as the wall jumps and leap jumps use. The drive's jump
// button (solo_botdrive) goes into the usercmd only inside the movement code, after the player's own pressed buttons
// were taken from the command: the body jumped, but the paint's bounce-on-jump never saw a press - an ordinary jump,
// the bounce only on landing (log: "LANDING bounce: an ordinary jump first (rose 39u)", standing on paint mask 5).
// Released by SoloSysLater (a new order does not clear it), and again by the hop tick.
::SoloBotGelJump <- function(wish) {
	SoloBotDriveWish(wish, 0)
	SoloBotCmd("+jump")
	SoloSysLater(0.1, function() { SoloBotCmd("-jump") })
}

// Running into the take-off. The paint is asked at once and answered while running (no stop to wait for it). A bot
// already heading for the take-off along the jump's line (usually: the walk before came that way) runs straight on;
// only one coming from elsewhere rounds to the run-up spot behind it, turning in there without stopping. (It used to
// walk back to the spot behind, stop there for the paint, then run: a stop and a step back for nothing.)
::SoloBotGelRunTick <- function(t, m, g, wp, o, v) {
	local bot = Solo.bot, r = g.run, takeoff = wp.gel.takeoff
	local check = SoloGelMovementProbe(m, t, [{ pos = takeoff }, { pos = takeoff - r.dir * 8.0 }])
	if (check.paint != null && (check.paint & 5) == 0) {
		SoloLog(format("gel: no bounce paint at the take-off %s (mask %d)", SoloVecStr(takeoff), check.paint))
		SoloBotMoveFail("no_path", "봇: 출발점에서 파란 젤 반동을 얻지 못함")
		return
	}
	local off = SoloFlat(takeoff - o), along = SoloDot(off, r.dir), lane = off - r.dir * along
	local hv = SoloFlat(v), ahead = SoloDot(hv, r.dir)
	if (r.stage == 0) {
		local onLine = along > 0.0 && lane.Length() < 12.0 + along * 0.4
		if (onLine && (ahead > r.speed * 0.7 || along > 24.0)) {
			r.stage = 1
			SoloLog(format("gel: running on into the take-off %s from %s (%.0f u/s along, %.0fu to go), jump at %.0f u/s",
				SoloVecStr(takeoff), SoloVecStr(o), ahead, along, r.speed))
		} else {
			local d = SoloFlat(r.from - o), gap = d.Length()
			if (gap > 10.0) {
				local want = SoloNorm(d) * SOLO_WALK_SPEED
				SoloBotVel(Vector(want.x, want.y, v.z))
				return
			}
			r.stage = 1
			SoloLog(format("gel: run-up from %s at %.0f u/s, jump at %s", SoloVecStr(o), r.speed, SoloVecStr(takeoff)))
		}
	}
	// running along the line through the take-off; jump there, a tick or two early for the command's delay
	if (!SoloOnGround(bot) || along < -24.0) {
		SoloLog("gel: run-up lost the take-off at " + SoloVecStr(o) + " vel " + SoloVecStr(v))
		SoloBotMoveFail("no_path", "봇: 출발점에서 파란 젤 반동을 얻지 못함")
		return
	}
	local vel = r.vel + lane * 4.0
	if (along <= hv.Length() * 0.034 + 1.0) {
		// (the probe not answered yet: the search saw the paint there moments ago - jump; no bounce fails in the hop)
		SoloBotGelJump(vel)
		g.hopT <- t
		m.wpT0 = t   // the flight gets its own time (the run-up used up part of it)
		SoloLog(format("gel: running jump at %s, %.0f u/s toward %s%s", SoloVecStr(o), hv.Length(), SoloVecStr(wp.pos),
			check.paint == null ? " (paint not answered yet)" : ""))
		return
	}
	SoloBotVel(Vector(vel.x, vel.y, v.z))
}

::SoloBotGelTick <- function(t, m, wp, o, v) {
	local bot = Solo.bot, takeoff = wp.gel.takeoff
	if (t - m.wpT0 > 5.0) { SoloBotMoveFail("no_path", "봇: 파란 젤 점프 실패"); return }
	if (!("gelMove" in m) || m.gelMove.k != m.k) m.gelMove <- { k = m.k, launched = null,
		run = "runUp" in wp.gel ? (wp.gel.runUp != null ? clone wp.gel.runUp : null) : SoloGelRunUp(wp) }
	local g = m.gelMove
	// a rebound: the body falls onto the take-off gel (off a funnel, SoloBotFunnelTick hands over once it is thrown back
	// up) - steer onto the gel until the bounce, then on to the landing
	if (g.launched == null && "rebound" in wp.gel && wp.gel.rebound) {
		if (v.z > 250) {
			g.launched = t; g.bounceT <- t
			SoloLog(format("gel: rebound off %s at vz %.0f toward %s", SoloVecStr(o), v.z, SoloVecStr(wp.pos)))
		} else if (SoloOnGround(bot) && fabs(v.z) < 2.0) {
			SoloLog("gel: came down at " + SoloVecStr(o) + " without a rebound (take-off " + SoloVecStr(takeoff) + ")")
			SoloBotMoveFail("no_path", "봇: 파란 젤에서 튀어오르지 못함")
			return
		} else {
			if (v.z < 0 && o.z > takeoff.z + 4) SoloBotAirSteer(takeoff, 0)
			return
		}
	}
	// native: a jump pressed on repulsion gel is itself the bounce - the engine throws the body up at once (~490 u/s),
	// keeping the horizontal speed it had; it does not first jump normally and bounce on the way back down
	if (g.launched == null && "hopT" in g) {
		// which bounce it was: the jump's own (at once, still low) or a landing one after an ordinary jump (rose, then fell)
		if (!("hopZ" in g)) { g.hopZ <- o.z; g.peakZ <- o.z; g.fell <- false; g.jumpUp <- false }
		if (!g.jumpUp && t - g.hopT > 0.15) { g.jumpUp = true; SoloBotCmd("-jump") }
		if (v.z > 300.0) {
			g.launched = t; g.bounceT <- t
			SoloLog(format("gel: bounced off the gel at %s vz %.0f, %.0f u/s across, %.2fs after the jump%s", SoloVecStr(o), v.z,
				SoloFlat(v).Length(), t - g.hopT, g.fell ? format(" - LANDING bounce: an ordinary jump first (rose %.0fu)", g.peakZ - g.hopZ) : ""))
		} else if (v.z < -20.0) g.fell = true
		if (o.z > g.peakZ) g.peakZ = o.z
		if (g.launched != null) {}
		else if (t - g.hopT > 1.5) SoloBotMoveFail("no_path", "봇: 출발점에서 파란 젤 반동을 얻지 못함")
		else if (g.run != null) SoloBotVel(Vector(g.run.vel.x, g.run.vel.y, v.z))
		else SoloBotVel(Vector(0, 0, v.z))
		return
	}
	if (g.launched == null && g.run != null) { SoloBotGelRunTick(t, m, g, wp, o, v); return }
	if (g.launched == null) {
		local d = SoloFlat(takeoff - o), distance = d.Length()
		local fromBridge = wp.gel.fromBridge
		// native: right onto the take-off cell - the jump only bounces when pressed on the gel; stopping up to 5u short
		// left the centre off the blot, so an ordinary jump went up and the bounce came only on landing on its edge
		local close = fromBridge ? 1.0 : 1.5
		if (distance > close) {
			local speed = distance < 2 ? 18.0 : distance * 9.0
			local want = SoloNorm(d) * (speed < SOLO_WALK_SPEED ? speed : SOLO_WALK_SPEED)
			SoloBotVel(Vector(want.x, want.y, v.z))
			return
		}
		if (!SoloOnGround(bot) || fabs(o.z - takeoff.z) > 6) return
		SoloBotVel(Vector(0, 0, v.z))
		// Also ask at the takeoff cell the search found painted: the bot stops up to 5u short of it, and at the edge
		// of a gel blot (or a bridge segment boundary) its centre can stand on the unpainted side.
		local samples = [{ pos = Vector(o.x, o.y, takeoff.z) }, { pos = takeoff }]
		local check = SoloGelMovementProbe(m, t, samples)
		// the gel must be under the bot itself (the first sample; off a bridge the take-off cell counts too)
		if (check.paint != null && (check.paint & (!fromBridge ? 1 : 5)) != 0) {
			// a jump on repulsion gel - the engine bounces the body up at once
			SoloBotGelJump(Vector(0, 0, 0)); g.hopT <- t
			SoloLog(format("gel: standing jump at %s (take-off %s, paint mask %d)", SoloVecStr(o), SoloVecStr(takeoff), check.paint))
			return
		} else if (check.paint != null || t - check.sent > 0.5) {
			SoloLog("gel: no bounce paint at " + SoloVecStr(o) + " / takeoff " + SoloVecStr(takeoff) +
				(check.paint != null ? format(" (mask %d)", check.paint) : " (probe timed out)"))
			SoloBotMoveFail("no_path", "봇: 출발점에서 파란 젤 반동을 얻지 못함")
		}
		return
	}
	local d = SoloFlat(wp.pos - o)
	local distance = d.Length()
	if (v.z < 10 && fabs(o.z - wp.pos.z) <= 8 && distance < 24) {
		local landed = SoloGelGroundContact(o)
		// The hull can rest on the shelf while its centre is still over the edge.
		if (!landed && fabs(v.z) < 2.0) {
			local reach = distance < SOLO_HALF ? distance : SOLO_HALF
			landed = SoloGelGroundContact(o + SoloNorm(d) * reach)
		}
		if (landed) {
			m.k++; m.wpT0 = t; m.jumped = false; m.lastCheckT = t; m.lastCheckPos = o
			return
		}
	}
	// Came down on the shelf but short of the landing point (mp_coop_paint_redirect: 46u short, then it stood there
	// until the time limit): walk the rest when the floor joins up, else give up at once
	if (t - g.launched > 0.3 && SoloOnGround(bot) && fabs(v.z) < 2.0 && fabs(o.z - wp.pos.z) <= 8) {
		if (!("walkOn" in g)) {
			g.walkOn <- SoloWalkable(o, wp.pos)
			SoloLog(format("gel: came down %.0fu short of %s at %s - %s", distance, SoloVecStr(wp.pos), SoloVecStr(o),
				g.walkOn ? "walking the rest" : "no walk from here"))
		}
		if (!g.walkOn) { SoloBotMoveFail("no_path", "봇: 파란 젤 점프 착지 지점에 못 감"); return }
		local want = SoloNorm(d) * (distance * 8.0 < SOLO_WALK_SPEED ? distance * 8.0 : SOLO_WALK_SPEED)
		SoloBotVel(Vector(want.x, want.y, v.z))
		return
	}
	// the air control builds the sideways speed up over a few tenths of a second (not at once), so wait only while
	// right at the shelf's face and still below its top (tests/gel_bridge: waiting the planned delay left too little of
	// the flight to cover 180u)
	if (t - g.launched < wp.gel.delay && o.z < wp.pos.z + 4 && distance < 64) { SoloBotVel(Vector(0, 0, v.z)); return }
	SoloBotAirSteer(wp.pos, 0)
}

// Wall jumps (the routes come from the map fixes: mp_coop_paint_walljumps, mp_coop_paint_longjump_intro). One run at a
// wall painted with repulsion gel and one jump: from there on the engine's bounces carry the body along by themselves,
// with no input at all. A route gives launch/land, samples (wall gel probe points), fallZ, and
//   pick(paint)  -> { launch, run } (where to jump and the flat direction to run in), or null: not painted for it
//   broken()     -> why it cannot go on, or null
//   landed(o, v) -> the body stands where the jump was meant to take it
// (the routes were tuned on the old run, which left at 163 u/s - 175 set, less the friction tick; a native key of 163
// tops out at exactly that: tests/lj_walljump)
::SOLO_WALLJUMP_RUN <- 163.0
::SOLO_WALLJUMP_RUNUP <- 48.0
// Where the way to a wall jump may end: points on the run line behind the launch spot, from the run-up spot
// (SOLO_WALLJUMP_RUNUP before the launch) up to 64u farther back, with floor at the launch height and a clear line to
// the launch. The search takes the one its way comes to first, and the run-up goes on from there with no stop (the
// farther back, the more room to turn onto the line). None: the launch spot itself (the old back-off run-up).
// Cached per run direction.
::SOLO_WALLJUMP_LEADIN <- [0.0, 16.0, 32.0, 48.0, 64.0]
::SoloWallJumpEntries <- function(route, side) {
	if (!("entries" in route)) route.entries <- {}
	local key = format("%.0f %.0f", side.run.x, side.run.y)
	if (key in route.entries) return route.entries[key]
	local launch = side.launch, run = side.run, list = []
	foreach (lead in SOLO_WALLJUMP_LEADIN) {
		local p = launch - run * (SOLO_WALLJUMP_RUNUP + lead)
		local f = SoloFindFloor(p.x, p.y, launch.z + 8, launch.z - 8)
		if (f == null || fabs(f.z - launch.z) > 4 || SoloInHazard(f) || !SoloClearBetween(f, launch, 0)) break
		list.append(f)
	}
	if (list.len() == 0) list.append(launch)
	route.entries[key] <- list
	return list
}

::SoloWallJumpExpand <- function(s, cur, route) {
	if (!("paint" in route)) return
	local side = route.pick(route.paint)
	if (side == null) return
	local near = false
	foreach (entry in SoloWallJumpEntries(route, side))
		if ((cur.pos - entry).Length() <= 32 && SoloClearBetween(cur.pos, entry, 0)) { near = true; break }
	if (!near) return
	if (SoloPathCrossesFunnel(s, side.launch, route.land, null)) return
	SoloPathPush(s, cur, route.land, 360.0, "walljump", null, route)
}

// The same move for the native search: an edge from each lead-in point of the painted side to the landing (the native
// search expands one from any node within 32u of its point with a clear line to it, as SoloWallJumpExpand does).
::SoloPathWallJumpEdge <- function(s) {
	if (!("gel" in s) || !("wallJump" in s.gel) || s.gel.wallJump == null) return
	local route = s.gel.wallJump
	if (!("paint" in route)) return
	local side = route.pick(route.paint)
	if (side == null) return
	if (!("jumps" in s)) s.jumps <- []
	local entries = SoloWallJumpEntries(route, side)
	foreach (entry in entries)
		s.jumps.append({ tid = 9, launch = entry, land = route.land, cost = 360.0, reach = 32.0, route = route })
	SoloLog(format("wall jump edges: %d lead-in point(s) up to %s, launch %s -> %s", entries.len(),
		SoloVecStr(entries[entries.len() - 1]), SoloVecStr(side.launch), SoloVecStr(route.land)))
}

::SoloBotWallJumpTick <- function(t, m, wp, o, v) {
	local route = wp.gel, bot = Solo.bot
	if (!("wallJump" in m) || m.wallJump.k != m.k) m.wallJump <- { k = m.k, launched = false, side = null, run = false, checked = false }
	local state = m.wallJump
	// No time limit once launched: the bounces need no input and go on by themselves whatever we decide, and any
	// new order takes over anyway. Only a real failure ends it - the route broken, a fall, or coming to rest anywhere
	// but the landing. (Before the launch, the run-up still has a time limit.)
	local why = route.broken()
	if (why == null && o.z < route.fallZ) why = "fell"
	if (why == null && !state.launched && t - m.wpT0 > 12.0) why = "run-up timeout"
	if (why == null && state.launched && t - m.wpT0 > 1.0 && SoloOnGround(bot) && v.Length() < 20 && !route.landed(o, v)) {
		// Carried over all the same, just not onto the landing spot (report 40, mp_coop_paint_longjump_intro: the bounces
		// put the bot in the room north of the grating, 32u above it and 490u from the spot - it had crossed, but was told
		// it failed and said there was no way): the jump's work is done, plan the rest of the way from here.
		if ("across" in route && route.across(o) && (m.onDone == null || "retry" in m)) {
			SoloLog("wall jump: across, at rest at " + SoloVecStr(o) + " off the landing " + SoloVecStr(route.land) + " - planning on from here")
			SoloBotBrake()
			if (m.onDone == null) SoloBotGoTo(m.goal); else m.retry()
			return
		}
		why = "came to rest short of the landing"
	}
	if (why != null) {
		SoloLog("wall jump stopped (" + why + ") at " + SoloVecStr(o) + " vel " + SoloVecStr(v))
		SoloBotMoveFail("no_path", "봇: 반발 젤 벽 점프 실패")
		return
	}
	if (!state.launched) {
		// The paint as it is now decides the side (the search's look may be old). Asked while already moving on
		// with the search's look: the answer comes in during the lead-in and only a wall wiped since stops it.
		if (!state.checked) {
			if (state.side == null && "paint" in route) state.side = route.pick(route.paint)
			local check = SoloGelMovementProbe(m, t, route.samples)
			if (check.paint != null) {
				state.checked = true
				local now = route.pick(check.paint)
				if (now == null) { SoloBotMoveFail("no_path", "봇: 마주 보는 두 벽에 반발 젤이 필요함"); return }
				if (state.side == null || now.run.x != state.side.run.x || now.run.y != state.side.run.y) state.run = false
				state.side = now
			} else if (t - check.sent >= 0.5) {
				state.checked = true
				if (state.side == null) { SoloBotMoveFail("no_path", "봇: 마주 보는 두 벽에 반발 젤이 필요함"); return }
			}
			if (state.side == null) { SoloBotVel(Vector(0, 0, v.z)); return }
		}
		local launch = state.side.launch, run = state.side.run
		// Run-up: run at the wall along the line through the launch spot and jump there with a real jump input like a
		// player. (Setting 500u/s outright from a standstill flung the bot off like a shot.)
		if (state.run) {
			local off = SoloFlat(launch - o), along = off.x * run.x + off.y * run.y
			if (along <= 0 && SoloOnGround(bot)) {
				state.launched = true
				SoloLog("wall jump launch " + SoloVecStr(o) + " run " + SoloVecStr(run) + " speed " + format("%.0f", SoloFlat(v).Length()))
				m.wpT0 = t   // the flight gets its own time (the run-up and paint check used up part of it)
				SoloBotCmd("+jump")
				SoloSysLater(0.1, function() { SoloBotCmd("-jump") })
				return
			}
			local lane = off - run * along   // drift off the line through the launch spot
			SoloBotVel(Vector(run.x * SOLO_WALLJUMP_RUN + lane.x * 4.0, run.y * SOLO_WALLJUMP_RUN + lane.y * 4.0, v.z))
			return
		}
		// Lead-in: come onto the run line behind the run-up spot and go straight into the run-up, no stop, once on
		// the line, with the run-up still ahead and little sideways speed left. Past that point (or short of room),
		// back off to the run-up spot first as before.
		local off = SoloFlat(launch - o), along = off.x * run.x + off.y * run.y
		local lane = off - run * along, fv = SoloFlat(v), vAlong = fv.x * run.x + fv.y * run.y
		local vLat = (fv - run * vAlong).Length()
		local entries = SoloWallJumpEntries(route, state.side)
		local entryAlong = SoloFlat(launch - entries[entries.len() - 1]).Length()
		// sideways speed left over from the turn dies within about 30u of running (the run steers it back onto the line)
		if (along >= SOLO_WALLJUMP_RUNUP - 4 && lane.Length() < 12 && vAlong > -30 &&
			(vLat < 90 || along >= SOLO_WALLJUMP_RUNUP + 30) && SoloOnGround(bot)) {
			SoloBotCmd(format("setang 0 %.2f 0", atan2(run.y, run.x) * 180.0 / PI))
			state.run = true
			SoloBotVel(Vector(run.x * SOLO_WALLJUMP_RUN + lane.x * 4.0, run.y * SOLO_WALLJUMP_RUN + lane.y * 4.0, v.z))
			return
		}
		// aim at the line: the lead-in point, or the run-up spot when already closer in along the line than that
		local back = along < SOLO_WALLJUMP_RUNUP - 4 ? SOLO_WALLJUMP_RUNUP : (along > entryAlong ? entryAlong : along)
		if (back < SOLO_WALLJUMP_RUNUP) back = SOLO_WALLJUMP_RUNUP
		local d = SoloFlat(launch - run * back - o), gap = d.Length()
		local want = SoloNorm(d) * (gap > 20 ? SOLO_WALK_SPEED : gap * 8)
		SoloBotVel(Vector(want.x, want.y, v.z))
		return
	}
	// The bounces carry the body on by themselves - no input, no steering (forcing the way toward the landing flung
	// the bot across).
	if (route.landed(o, v)) {
		m.k++; m.wpT0 = t; m.jumped = false; m.lastCheckT = t; m.lastCheckPos = o
		return
	}
	// Once the body is over the landing floor the zigzag has done its job: kill the speed it carries on (in the air
	// too) so it comes down where it is, instead of sliding on over the floor into whatever is there - a floor portal
	// a little past the edge swallowed it (mp_coop_2paints_1bridge).
	if ("over" in route && route.over(o)) {
		local hv = SoloFlat(v)
		SoloBotDriveWish(SoloOnGround(bot) ? SoloBrakeWish(hv) : SoloAirWish(hv, Vector(0, 0, 0)), 0)
	}
}

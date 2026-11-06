// Runtime pathfinding for the bot: grid A* over trace-probed floor cells, with portal-pair edges.
// Co-op maps have no nav mesh and VScript has no nav API, so the graph is discovered on the fly
// with TraceLine. Work is spread over ticks (SoloPath.budget expansions per tick).
//
// Edge types: walk, jump (step up to SOLO_JUMP_UP), drop (fall from a ledge), portal (enter portal A,
// come out of its partner B).

::SOLO_CELL <- 24.0
::SOLO_STEP_UP <- 18.0
::SOLO_JUMP_UP <- 44.0
::SOLO_MAX_DROP <- 1200.0   // no fall damage in Portal 2 (long fall boots); deadly pits are trigger_hurt hazards
::SOLO_KNEE <- 20.0
::SOLO_HEAD <- 60.0
::SOLO_HALF <- 13.0

::SoloPath <- {
	search = null     // active search state
	budget = 24       // node expansions per tick
	maxNodes = 3000
	hazards = []      // [ {mins, maxs} ] world boxes to avoid (trigger_hurt)
}

// ---------------------------------------------------------------- probes

::SoloIgnore <- function() { return Solo.bot }

// Floor directly below (x, y) between zTop and zBottom, with headroom. Returns Vector or null.
::SoloFindFloor <- function(x, y, zTop, zBottom) {
	local top = Vector(x, y, zTop)
	local tr = SoloTrace(top, Vector(x, y, zBottom), SoloIgnore())
	local f = (tr.hit && tr.frac > 0.0005) ? tr.pos : null   // frac 0 = the probe started inside solid: no floor
	// an entity floor (panel, platform ...) above the world floor wins (see entfloor.nut)
	local ez = SoloEntFloorZ(x, y, zTop, f != null ? f.z + 0.5 : zBottom)
	if (ez != null) f = Vector(x, y, ez)
	if (f == null) return null
	// headroom: nothing between the floor and head height (world, and entity solids such as a block above)
	local up = SoloTrace(f + Vector(0, 0, 2), f + Vector(0, 0, SOLO_HEAD + 8), SoloIgnore())
	if (up.hit) return null
	foreach (dz in [8.0, 36.0, 64.0]) if (SoloInEntSolid(f + Vector(0, 0, dz), 0.0)) return null
	return f
}

::SoloInHazard <- function(p) {
	foreach (h in SoloPath.hazards)
		if (p.x > h.mins.x && p.x < h.maxs.x && p.y > h.mins.y && p.y < h.maxs.y && p.z > h.mins.z - 16 && p.z < h.maxs.z)
			return true
	local now = Time()
	foreach (b in SoloPath.blocked)
		if (now < b.until && SoloFlat(p - b.pos).Length() < b.r && fabs(p.z - b.pos.z) < 96) return true   // also the floor below a ledge
	return false
}

::SoloRefreshHazards <- function() {
	SoloPath.hazards = []
	local e = null
	while ((e = Entities.FindByClassname(e, "trigger_hurt")) != null) {
		local o = e.GetOrigin()
		SoloPath.hazards.append({ mins = o + e.GetBoundingMins(), maxs = o + e.GetBoundingMaxs() })
	}
	SoloRefreshObstacles()
}

// ---------------------------------------------------------------- dynamic obstacles
// TraceLine only sees world brushes: closed doors, props etc. are invisible to it. We track doors
// through their outputs and test them as oriented boxes (inflated by the player's half width).

::SoloPath.blocked <- []       // [ {pos, r, until} ] spots where the bot physically got stuck
::SoloPath.obstacles <- []     // [ {o, f, l, u, mins, maxs} ] oriented boxes
::SoloDoors <- {}              // door entity -> open?
::SOLO_DOOR_CLASSES <- ["prop_testchamber_door", "func_door", "func_door_rotating", "prop_door_rotating"]

::SoloDoorsScan <- function() {
	foreach (cls in SOLO_DOOR_CLASSES) {
		local e = null
		while ((e = Entities.FindByClassname(e, cls)) != null) {
			if (e in SoloDoors) continue
			SoloDoors[e] <- false     // doors start closed in test chambers
			foreach (o in ["OnOpen", "OnFullyOpen"])
				EntFireByHandle(e, "AddOutput", o + " !self:RunScriptCode:SoloDoorState(self):0:-1", 0, null, null)
			foreach (o in ["OnClose", "OnFullyClosed"])
				EntFireByHandle(e, "AddOutput", o + " !self:RunScriptCode:SoloDoorShut(self):0:-1", 0, null, null)
		}
	}
}
::SoloDoorState <- function(door) { SoloDoors[door] <- true }
::SoloDoorShut <- function(door) { SoloDoors[door] <- false }

::SoloRefreshObstacles <- function() {
	SoloDoorsScan()
	SoloPath.obstacles = []
	foreach (door, open in SoloDoors) {
		if (open || !door.IsValid()) continue
		SoloPath.obstacles.append({ o = door.GetOrigin(), f = door.GetForwardVector(), l = door.GetLeftVector(), u = door.GetUpVector(),
			mins = door.GetBoundingMins() - Vector(SOLO_HALF, SOLO_HALF, 0), maxs = door.GetBoundingMaxs() + Vector(SOLO_HALF, SOLO_HALF, 0) })
	}
}

::SoloInObstacle <- function(p) {
	foreach (b in SoloPath.obstacles) {
		local d = p - b.o
		local x = SoloDot(d, b.f), y = SoloDot(d, b.l), z = SoloDot(d, b.u)
		if (x > b.mins.x && x < b.maxs.x && y > b.mins.y && y < b.maxs.y && z > b.mins.z && z < b.maxs.z) return true
	}
	return false
}

// Does the segment a->b (sampled every 8u) cross an obstacle box?
::SoloSegmentBlocked <- function(a, b) {
	if (SoloPath.obstacles.len() == 0) return false
	local n = ((b - a).Length() / 8.0).tointeger() + 1
	for (local i = 0; i <= n; i++) if (SoloInObstacle(a + (b - a) * (i.tofloat() / n))) return true
	return false
}

// Remember that the bot could not get past `pos` (unknown obstacle) for a while
::SoloMarkBlocked <- function(pos) {
	// wide enough to cover a doorway: re-planning must not just side-step into the same closed door
	SoloPath.blocked.append({ pos = pos, r = 40.0, until = Time() + 20.0 })
	if (SoloPath.blocked.len() > 16) SoloPath.blocked.remove(0)
}

// Can a player body move horizontally from floor point a to floor point b (one straight segment)?
::SoloClearBetween <- function(a, b, lift) {
	local d = SoloFlat(b - a)
	if (d.Length() < 0.1) return true
	local side = SoloNorm(Vector(-d.y, d.x, 0)) * SOLO_HALF
	local zk = a.z + (lift > SOLO_KNEE ? lift : SOLO_KNEE)
	local zh = a.z + SOLO_HEAD
	local b2 = Vector(b.x, b.y, 0)
	foreach (z in [zk, zh]) {
		if (SoloTrace(Vector(a.x, a.y, z), Vector(b2.x, b2.y, z), SoloIgnore()).hit) return false
		if (SoloSegmentBlocked(Vector(a.x, a.y, z), Vector(b2.x, b2.y, z))) return false
		if (SoloSegmentInEntSolid(Vector(a.x, a.y, z), Vector(b2.x, b2.y, z), SOLO_HALF - 2)) return false
	}
	foreach (s in [side, side * -1]) {
		if (SoloTrace(Vector(a.x + s.x, a.y + s.y, zk), Vector(b.x + s.x, b.y + s.y, zk), SoloIgnore()).hit) return false
	}
	return true
}

// Straight walk from a to b with continuous floor (no holes / steps above STEP_UP)?
::SoloWalkable <- function(a, b) {
	local d = SoloFlat(b - a), len = d.Length()
	if (!SoloClearBetween(a, b, 0)) return false
	local n = (len / 16.0).tointeger()
	local prevZ = a.z
	for (local i = 1; i <= n; i++) {
		local p = a + (b - a) * (i.tofloat() / (n + 1))
		local f = SoloFindFloor(p.x, p.y, prevZ + SOLO_STEP_UP + 2, prevZ - SOLO_STEP_UP - 2)
		if (f == null || SoloInHazard(f)) return false
		prevZ = f.z
	}
	return fabs(b.z - prevZ) <= SOLO_STEP_UP + 2
}

// ---------------------------------------------------------------- portal edges

// Open portal pairs usable as shortcuts: [ { from, entry, exit } ]
::SoloPortalEdges <- function() {
	local out = []
	foreach (p, k in SoloPortal.info) {
		if (!k.open || !p.IsValid()) continue
		local q = SoloPortalOfGroup(k.group, 1 - k.idx)
		if (q == null || !SoloPortal.info[q].open) continue
		local np = p.GetForwardVector(), nq = q.GetForwardVector()
		local entry = null, exit = null
		local po = p.GetOrigin(), qo = q.GetOrigin()
		if (fabs(np.z) < 0.5) {   // wall portal: walk in from the floor in front of it
			local f = SoloFindFloor(po.x + np.x * 24, po.y + np.y * 24, po.z + 8, po.z - 120)
			if (f != null && po.z - f.z < 80) entry = f
		} else if (np.z > 0.5) entry = po   // floor portal: step onto it and fall in
		if (fabs(nq.z) < 0.5) exit = SoloFindFloor(qo.x + nq.x * 36, qo.y + nq.y * 36, qo.z + 8, qo.z - 160)
		else if (nq.z < -0.5) exit = SoloFindFloor(qo.x, qo.y, qo.z - 40, qo.z - SOLO_MAX_DROP)
		// exit facing up (floor portal) would fling us back up into it: not a walking edge
		if (entry != null && exit != null) out.append({ from = p, entry = entry, exit = exit })
	}
	return out
}

// ---------------------------------------------------------------- binary heap on f

::SoloHeapPush <- function(h, node) {
	h.append(node)
	local i = h.len() - 1
	while (i > 0) {
		local pi = (i - 1) / 2
		if (h[pi].f <= h[i].f) break
		local t = h[pi]; h[pi] = h[i]; h[i] = t; i = pi
	}
}
::SoloHeapPop <- function(h) {
	local top = h[0], last = h.pop()
	if (h.len() > 0) {
		h[0] = last
		local i = 0, n = h.len()
		while (true) {
			local l = 2 * i + 1, r = l + 1, m = i
			if (l < n && h[l].f < h[m].f) m = l
			if (r < n && h[r].f < h[m].f) m = r
			if (m == i) break
			local t = h[m]; h[m] = h[i]; h[i] = t; i = m
		}
	}
	return top
}

// ---------------------------------------------------------------- search

::SoloKey <- function(p) {
	return format("%d,%d,%d", floor(p.x / SOLO_CELL + 0.5).tointeger(), floor(p.y / SOLO_CELL + 0.5).tointeger(), floor((p.z + 20) / 40).tointeger())
}

::SOLO_DIRS <- [Vector(1, 0, 0), Vector(-1, 0, 0), Vector(0, 1, 0), Vector(0, -1, 0),
	Vector(0.7071, 0.7071, 0), Vector(0.7071, -0.7071, 0), Vector(-0.7071, 0.7071, 0), Vector(-0.7071, -0.7071, 0)]

// Start a search from floor point `from` to floor point `goal`. `done(path or null)` is called later.
::SoloPathStart <- function(from, goal, done) {
	SoloRefreshHazards()
	local start = { key = SoloKey(from), pos = from, g = 0.0, f = (goal - from).Length(), prev = null, type = "walk", portal = null }
	SoloPath.search = {
		goal = goal, done = done, open = [start], best = { [start.key] = start }, closed = {},
		expanded = 0, portals = SoloPortalEdges(), nearest = start, t0 = Time()
	}
	SoloLog(format("path search %s -> %s (%d portal edges)", SoloVecStr(from), SoloVecStr(goal), SoloPath.search.portals.len()))
}

::SoloPathCancel <- function() { SoloPath.search = null }

::SoloPathFinish <- function(s, node, reached) {
	// unwind
	local raw = []
	for (local n = node; n != null; n = n.prev) raw.insert(0, n)
	local path = []
	foreach (n in raw) path.append({ pos = n.pos, type = n.type, portal = n.portal })
	if (reached) path.append({ pos = s.goal, type = "walk", portal = null })
	path = SoloPathSmooth(path)
	foreach (i, w in path) SoloLog(format("  wp %d %s %s", i, w.type, SoloVecStr(w.pos)))
	SoloLog(format("path %s: %d nodes expanded, %d waypoints, %.2fs", reached ? "found" : "PARTIAL", s.expanded, path.len(), Time() - s.t0))
	SoloPath.search = null
	s.done(reached ? path : null, path)
}

::SoloPathTick <- function(t) {
	local s = SoloPath.search
	if (s == null) return
	local budget = SoloPath.budget
	while (budget-- > 0) {
		if (s.open.len() == 0 || s.expanded >= SoloPath.maxNodes) { SoloPathFinish(s, s.nearest, false); return }
		local cur = SoloHeapPop(s.open)
		if (cur.key in s.closed) continue
		s.closed[cur.key] <- true
		s.expanded++
		local hd = (s.goal - cur.pos).Length()
		if (hd < (s.goal - s.nearest.pos).Length()) s.nearest = cur
		// goal reached: close enough and directly walkable
		if (SoloFlat(s.goal - cur.pos).Length() < SOLO_CELL * 1.5 && fabs(s.goal.z - cur.pos.z) < SOLO_JUMP_UP
			&& SoloClearBetween(cur.pos, s.goal, s.goal.z - cur.pos.z)) { SoloPathFinish(s, cur, true); return }
		SoloPathExpand(s, cur)
	}
}

::SoloPathPush <- function(s, cur, pos, cost, type, portal) {
	if (SoloInHazard(pos)) return
	local key = SoloKey(pos)
	if (key in s.closed) return
	local g = cur.g + cost
	if (key in s.best && s.best[key].g <= g) return
	local n = { key = key, pos = pos, g = g, f = g + (s.goal - pos).Length(), prev = cur, type = type, portal = portal }
	s.best[key] <- n
	SoloHeapPush(s.open, n)
}

::SoloPathExpand <- function(s, cur) {
	local p = cur.pos
	foreach (i, d in SOLO_DIRS) {
		local len = i < 4 ? SOLO_CELL : SOLO_CELL * 1.4142
		local c = p + d * len
		local f = SoloFindFloor(c.x, c.y, p.z + SOLO_JUMP_UP + 4, p.z - SOLO_MAX_DROP)
		if (f == null) continue
		local dz = f.z - p.z
		if (dz > SOLO_JUMP_UP) continue
		if (!SoloClearBetween(p, f, dz > 0 ? dz + 4 : 0)) continue
		local type = dz > SOLO_STEP_UP ? "jump" : (dz < -SOLO_STEP_UP ? "drop" : "walk")
		local cost = len + (type == "jump" ? 40 : 0) + (type == "drop" ? 8 + (-dz) * 0.05 : 0)
		SoloPathPush(s, cur, f, cost, type, null)
	}
	foreach (e in s.portals) {
		if (SoloFlat(e.entry - p).Length() < SOLO_CELL * 1.6 && fabs(e.entry.z - p.z) < SOLO_JUMP_UP)
			SoloPathPush(s, cur, e.exit, 64.0, "portal", e.from)
	}
}

// Merge consecutive plain-walk waypoints that are directly walkable.
::SoloPathSmooth <- function(path) {
	if (path.len() <= 2) return path
	local out = [path[0]]
	local i = 0
	while (i < path.len() - 1) {
		local j = i + 1
		// extend as far as possible over walk-only waypoints
		for (local k = i + 2; k < path.len() && k <= i + 12; k++) {
			local ok = true
			for (local m = i + 1; m <= k; m++) if (path[m].type != "walk") { ok = false; break }
			if (!ok || !SoloWalkable(path[i].pos, path[k].pos)) break
			j = k
		}
		out.append(path[j])
		i = j
	}
	return out
}

Solo.tickFns.append(SoloPathTick)

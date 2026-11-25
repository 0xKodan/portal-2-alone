// Human ping: where is the human looking?

// Returns { pos, normal, dir, isFloor, isWall } or null if nothing is hit.
::SoloPingResolve <- function() {
	local h = Solo.human
	local start = h.EyePosition(), dir = SoloEyeDir("human")
	local tr = SoloTrace(start, start + dir * 8192, h)
	if (!tr.hit) return null
	local n = SoloSurfaceNormal(start, dir, tr.pos, h)
	return { pos = tr.pos, normal = n, dir = dir, isFloor = n.z > 0.7, isWall = fabs(n.z) <= 0.7 }
}

// Floor point to walk to for a ping (walls/ceilings: drop down in front of the surface).
::SoloMapPingFloor <- null
::SoloPingFloorPoint <- function(ping) {
	local dest = SoloPingProjectFloor(ping)
	return SoloMapPingFloor != null ? SoloMapPingFloor(ping, dest) : dest
}

::SoloPingProjectFloor <- function(ping) {
	if (ping.isFloor) return ping.pos
	// Wall ping: the floor "below that spot" as a player means it - the highest floor under the ping a little in
	// front of the wall (a block standing slightly off the wall wins over the pit right at the wall), including
	// entity floors.
	local best = null
	foreach (d in [24.0, 48.0, 72.0, 96.0, 120.0]) {
		local from = ping.pos + ping.normal * d
		// start a little above the ping: aiming at the wall right beside a lift / block whose top is just above eye
		// level (can't be seen from below) means "onto that platform"
		// (only for such a platform near the ping's height: a start above the ping can sit inside a solid and see
		// straight through to a pit far below)
		local f = SoloFindFloor(from.x, from.y, ping.pos.z, ping.pos.z - 4096)
		local up = SoloFindFloor(from.x, from.y, ping.pos.z + 40, ping.pos.z - 24)
		if (up != null && (f == null || up.z > f.z + 8)) f = up
		if (f != null && (best == null || f.z > best.z + 8)) best = f
	}
	if (best != null) {
		// keep off the wall / ledge edge: step a bit further out while the floor stays at the same height
		local out = SoloNorm(SoloFlat(ping.normal))
		foreach (d in [32.0, 16.0]) {
			local c = best + out * d
			local f = SoloFindFloor(c.x, c.y, best.z + 16, best.z - 16)
			if (f != null && fabs(f.z - best.z) < 8) return f
		}
		return best
	}
	local from = ping.pos + ping.normal * 24
	local tr = SoloTrace(from, from + Vector(0, 0, -4096), Solo.human)
	return tr.hit ? tr.pos : from
}

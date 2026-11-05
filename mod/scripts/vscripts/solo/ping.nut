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
::SoloPingFloorPoint <- function(ping) {
	if (ping.isFloor) return ping.pos
	local from = ping.pos + ping.normal * 24
	local tr = SoloTrace(from, from + Vector(0, 0, -4096), Solo.human)
	return tr.hit ? tr.pos : from
}

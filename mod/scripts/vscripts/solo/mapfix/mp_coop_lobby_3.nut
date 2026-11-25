// The course 5 catwalk is made of solid prop_dynamic models, invisible to the floor trace.
// Their deck runs from x=3200 to x=4064. Use the flat interior between the handrails.
::SoloPaintHall <- {
	minX = 3200.0, maxX = 4064.0, y = 4032.0, z = -68.0, halfWidth = 38.0,
	openSince = null, active = false, nextCheck = 0.0
}

::SoloPaintHallTick <- function(t) {
	local h = SoloPaintHall
	if (h.active || t < h.nextCheck) return
	h.nextCheck = t + 0.25
	local entrance = Entities.FindByName(null, "move_paint_track entrance")
	if (entrance == null || entrance.GetOrigin().x < 3559.5) { h.openSince = null; return }
	// The regular reveal enables the walkway props two seconds after the mover opens.
	if (h.openSince == null) { h.openSince = t; return }
	if (t - h.openSince < 2.0) return
	SoloEntFloor.mapFaces.append({
		c = Vector((h.minX + h.maxX) * 0.5, h.y, h.z), n = Vector(0, 0, 1),
		ax = Vector(1, 0, 0), ex = (h.maxX - h.minX) * 0.5,
		ay = Vector(0, 1, 0), ey = h.halfWidth, pts = null,
		minx = h.minX, maxx = h.maxX, miny = h.y - h.halfWidth, maxy = h.y + h.halfWidth,
		zmin = h.z, zmax = h.z
	})
	SoloEntFloor.sigN <- -1
	SoloEntFloor.nextGeom = 0.0
	h.active = true
}
Solo.tickFns.append(SoloPaintHallTick)

::SoloPaintHallClamp <- function(value, lo, hi) {
	if (value < lo) return lo
	if (value > hi) return hi
	return value
}

::SoloMapPingFloor = function(ping, dest) {
	local h = SoloPaintHall
	if (!h.active) return null
	local p = ping.pos, o = Solo.human.GetOrigin()
	if (o.x < h.minX - 24.0 || o.x > h.maxX + 96.0 || fabs(o.y - h.y) > 56.0 || fabs(o.z - h.z) > 32.0) return null
	if (p.x < h.minX - 24.0 || p.x > h.maxX + 24.0 || fabs(p.y - h.y) > 96.0 || p.z < h.z - 64.0 || p.z > h.z + 128.0) return null
	if (dest.z >= h.z - 40.0) {
		// A floor hit on the deck (including the lip at its eastern end) is a plain move.
		if (ping.isFloor && fabs(dest.z - h.z) <= 12.0 && fabs(dest.y - h.y) <= h.halfWidth) return dest
		return null
	}
	// A ping on the wall beside the deck can project past the handrail to the pit.
	// Keep the longitudinal position and pull the target inside the rails.
	local x = SoloPaintHallClamp(dest.x, h.minX + 16.0, h.maxX - 16.0)
	local y = SoloPaintHallClamp(dest.y, h.y - 16.0, h.y + 16.0)
	return SoloFindFloor(x, y, h.z + 4.0, h.z - 4.0)
}

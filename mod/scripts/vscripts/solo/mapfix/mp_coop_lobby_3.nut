// The course 5 catwalk is made of solid prop_dynamic models, invisible to the floor trace.
// Their deck runs from x=3200 to x=4064. Use the flat interior between the handrails.
// The moving hallway's doorway is on its -Y side in the BSP.
if ("*126" in SoloBrushFloorData) SoloBrushFloorData["*126"].bspYAxis <- true

::SoloPaintHall <- {
	minX = 3200.0, maxX = 4064.0, y = 4032.0, z = -68.0, halfWidth = 38.0,
	gapMinX = 3389.0, gapMaxX = 3459.0, landingEdgeY = 3968.0,
	openSince = null, active = false, nextCheck = 0.0
}

::SoloPaintHallFloor <- function(minX, maxX, minY, maxY, z) {
	return {
		c = Vector((minX + maxX) * 0.5, (minY + maxY) * 0.5, z), n = Vector(0, 0, 1),
		ax = Vector(1, 0, 0), ex = (maxX - minX) * 0.5, ay = Vector(0, 1, 0), ey = (maxY - minY) * 0.5,
		pts = null, minx = minX, maxx = maxX, miny = minY, maxy = maxY, zmin = z, zmax = z
	}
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
	local edge = h.y - h.halfWidth
	SoloEntFloor.mapFaces.append(SoloPaintHallFloor(h.minX, h.maxX, edge, h.y + h.halfWidth, h.z))
	// At the 128c model's rail opening, the 32u player hull spans the seam between the deck and the mover.
	SoloEntFloor.mapFaces.append(SoloPaintHallFloor(h.gapMinX + 16.0, h.gapMaxX - 16.0, h.landingEdgeY, edge, h.z))
	SoloEntFloor.sigN <- -1
	SoloEntFloor.nextGeom = 0.0
	h.active = true
}
Solo.tickFns.append(SoloPaintHallTick)

// The proximity trigger reaches y=3840, on the catwalk side of the door at y=3787.
// A bot entering it can open the door normally. Route there before looking for a path inside.
::SoloMapDoorApproach = function(from, dest) {
	local h = SoloPaintHall
	if (!h.active || from.x < 3328.0 || from.x > h.maxX + 96.0 || from.y < 3840.0 || from.y > h.y + 56.0 || fabs(from.z - h.z) > 24.0) return null
	if (dest.x < 3200.0 || dest.x > 3616.0 || dest.y < 3000.0 || dest.y > 3772.0 || fabs(dest.z - h.z) > 24.0) return null
	local door = Entities.FindByName(null, "track5-door_paint-security_3_door_left")
	if (door == null) return null
	// The map can open the two panels before the script hooks OnOpen. Read their vertical travel
	// so the first command through an already open door doesn't wait for an event that already fired.
	local lower = Entities.FindByName(null, "track5-door_paint-security_3_door_right")
	if (lower != null && door.GetOrigin().z > 40.0 && lower.GetOrigin().z < -56.0) {
		SoloDoorsScan()
		SoloDoorState(door)
		SoloDoorState(lower)
	}
	if (door in SoloDoors && SoloDoors[door]) return null
	local pos = SoloFindFloor(3408.0, 3820.0, h.z + 24.0, h.z - 16.0)
	return pos != null ? { door = door, pos = pos } : null
}

::SoloPathMapObstacles = function(boxes) {
	local h = SoloPaintHall
	if (!h.active) return
	// The 128c collision mesh has a continuous north rail and two south rails around its opening.
	// Include hull clearance so a smoothed waypoint cannot cut through the rail on the turn.
	foreach (rail in [[3360.0, 3488.0, h.y + 41.0], [3360.0, h.gapMinX, h.y - 41.0], [h.gapMaxX, 3488.0, h.y - 41.0]]) {
		boxes.append({ o = Vector(0, 0, 0), f = Vector(1, 0, 0), l = Vector(0, 1, 0), u = Vector(0, 0, 1),
			mins = Vector(rail[0] - 16.0, rail[2] - 15.0, h.z - 4.0),
			maxs = Vector(rail[1] + 16.0, rail[2] + 15.0, h.z + 53.5) })
	}
}

::SoloPaintHallClamp <- function(value, lo, hi) {
	if (value < lo) return lo
	if (value > hi) return hi
	return value
}

::SoloMapPingFloor = function(ping, dest) {
	local h = SoloPaintHall
	if (!h.active) return null
	local p = ping.pos, o = Solo.human.GetOrigin()
	local onDeck = o.x >= h.minX - 24.0 && o.x <= h.maxX + 96.0 && fabs(o.y - h.y) <= 56.0
	local inEntrance = o.x >= 3328.0 && o.x <= 3488.0 && o.y >= 3280.0 && o.y <= h.landingEdgeY
	if ((!onDeck && !inEntrance) || fabs(o.z - h.z) > 32.0) return null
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

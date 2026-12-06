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

// The angled Course 5 panel ejects into a catch trigger, which sends the player
// down to catapult_paint. That plate throws the player onto the upper catwalk.
::SoloMapPortalLanding = function(exitPortal) {
	if (!SoloPaintHall.active) return null
	local mover = Entities.FindByName(null, "move_catapult_paint")
	if (mover == null || mover.GetOrigin().x > 5903.0) return null
	local target = Entities.FindByName(null, "platform_target_paint")
	if (target == null) return null

	local n = exitPortal.GetForwardVector(), o = exitPortal.GetOrigin()
	if (n.x > -0.4 || n.z > -0.6) return null
	local e = null
	while ((e = Entities.FindByClassname(e, "trigger_catapult")) != null) {
		if (e.GetModelName() != "*77") continue
		local probe = o + n * 18 - e.GetOrigin()
		local lo = e.GetBoundingMins(), hi = e.GetBoundingMaxs()
		if (probe.x < lo.x || probe.x > hi.x || probe.y < lo.y || probe.y > hi.y || probe.z < lo.z || probe.z > hi.z) return null
		// The map's target is at player-centre height near the east end of the
		// deck. The throw carries the player farther west before coming to rest.
		local h = SoloPaintHall, p = target.GetOrigin()
		return SoloFindFloor(p.x - 184, h.y, h.z + 8, h.z - 8)
	}
	return null
}

// The map's proximity trigger opens both panels before the bot reaches the doorway.
// Skip both their door boxes and BSP panel geometry when planning this approach.
SOLO_ENTFLOOR_SKIP[GetMapName()] <- [
	"track5-door_paint-security_3_door_left",
	"track5-door_paint-security_3_door_right"
]
foreach (name in SOLO_ENTFLOOR_SKIP[GetMapName()]) SoloProximityDoors[name] <- true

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

// The Peer Review (DLC) room: everything south of the hub (y < 0), the tube ride rooms included. Two players on the
// hub's entrance plates are sucked into it; the only way back is the exit tube in its south-east corner: standing
// under it, trigger_catapults pull the body up, a teleport puts it in a ride room (a camera plays the tube ride), and
// after the ride it drops onto the hub's floor at x=3920. A move from the room to the hub walks into that tube and
// goes on from where the bot lands; a move from the hub into the room is given up at once (only the plates get there).
::SOLO_LOBBY_EXIT_TUBE <- Vector(3582.46, -1665.54, -512.0)
::SoloLobbyDlcSide <- function(p) { return p.y < 0.0 }
// the ride rooms: hub -> room at x 2048/2176, room -> hub at x 2368/2496 (floor z=-896)
::SoloLobbyRideRoom <- function(p) {
	return p.x > 1900.0 && p.x < 2700.0 && p.y > -1400.0 && p.y < -1000.0 && p.z < -780.0
}
::SoloMapRiding = function() { return SoloLobbyRideRoom(Solo.bot.GetOrigin()) }
::SoloMapTransit = function(from, dest) {
	local fromDlc = SoloLobbyDlcSide(from)
	if (fromDlc == SoloLobbyDlcSide(dest)) return null
	if (!fromDlc) return { fail = "봇: 허브에서는 DLC 방에 갈 수 없음", chat = "solo_only", why = "the bot is in the hub, the goal in the Peer Review room (only the entrance plates lead there)" }
	local c = SOLO_LOBBY_EXIT_TUBE, f = SoloFindFloor(c.x, c.y, c.z + 96, c.z - 64)
	return { via = f != null ? f : c, why = "the bot is in the Peer Review room, the goal in the hub: out through the exit tube" }
}

// Put in a ride room: the walk that led into the tube (or onto the hub's entrance plates) is over - a "landed after a
// throw" re-plan from in there found no way and drove into the walls. A move to the hub the exit tube was taken for
// goes on once the bot is down in the hub (SoloBotTransitTick); on the way in there is nothing to go on with.
::SoloLobbyRide <- { was = false }
::SoloLobbyRideTick <- function(t) {
	if (!Solo.ready) return
	local o = Solo.bot.GetOrigin(), now = SoloLobbyRideRoom(o)
	if (now && !SoloLobbyRide.was) {
		local inward = o.x < 2272.0
		SoloLog("lobby tube ride: the bot is in the " + (inward ? "hub -> Peer Review" : "Peer Review -> hub") + " ride room at " + SoloVecStr(o))
		SoloPathCancel(); SoloBot.move = null; SoloBot.pending = null
		if (inward) ::SoloBotTransit = null
	}
	SoloLobbyRide.was = now
}
Solo.tickFns.append(SoloLobbyRideTick)

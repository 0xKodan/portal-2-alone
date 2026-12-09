// The goo pit between the two floors (func_brush *34: the far side y -912..-529 at z 128, the exit side y -15..112 at
// z 126): nothing to walk on across its 514u. Turned on its side the light bridge (out of a wall portal, running along
// y) makes a wall opposite the west wall (x 1280); painted with repulsion gel the two carry a body across like the
// corridor in mp_coop_paint_longjump_intro: run at one of them at an angle by the edge and jump, and the bounces
// zigzag it over to the other floor with no input at all. The gap is near the most a wall jump can bridge, and the
// lit band of the bridge only reaches z 160..224, so the route asks the live paint at those heights.
// The two floors are one func_brush (*34) asymmetric in y: read with the engine's left vector (-y at yaw 0) its
// pieces swapped sides - the far floor seemed to end at y -785 (the bot stopped there and no launch spot was found)
// and the exit-side floor to reach over the pit to y -271.
if ("*34" in SoloBrushFloorData) SoloBrushFloorData["*34"].bspYAxis <- true

::SOLO_2P1B_WJ_ANGLE <- 45.0   // between the run and the pit (degrees)
::SOLO_2P1B_WJ_OFF <- 56.0     // the launch's distance from the wall it runs at: the first bounce comes at once
::SOLO_2P1B_WJ_WEST <- 1280.0  // the west wall's face
::SOLO_2P1B_WJ_FAR <- -529.0   // the far floor's edge
::SOLO_2P1B_WJ_NEAR <- -15.0   // the exit-side floor's edge
::SOLO_2P1B_WJ_YS <- [-480.0, -272.0, -64.0]
::SOLO_2P1B_WJ_ZS <- [172.0, 212.0]

// The bridge standing on its side along y across the whole pit, its face toward the west wall far enough off it for
// a body to bounce between them.
::Solo2p1bWallBridge <- function() {
	local e = null
	while ((e = Entities.FindByClassname(e, "projected_wall_entity")) != null) {
		local o = e.GetOrigin(), f = e.GetForwardVector()
		if (fabs(f.y) < 0.98 || fabs(e.GetUpVector().x) < 0.98) continue
		if (o.x < SOLO_2P1B_WJ_WEST + 200 || o.x > 1760 || fabs(o.z - 192) > 40) continue
		local mins = e.GetBoundingMins(), maxs = e.GetBoundingMaxs(), len = 0.0
		foreach (cx in [mins.x, maxs.x]) foreach (cy in [mins.y, maxs.y]) foreach (cz in [mins.z, maxs.z]) {
			local d = cx * f.x + cy * f.y + cz * f.z
			if (d > len) len = d
		}
		local y0 = f.y > 0 ? o.y : o.y - len, y1 = f.y > 0 ? o.y + len : o.y
		if (y0 <= SOLO_2P1B_WJ_FAR - 16 && y1 >= SOLO_2P1B_WJ_NEAR + 16) return e
	}
	return null
}

// The launch spot by the edge: the first floor going back from it (dir: the way across), with why each try failed.
::Solo2p1bLaunch <- function(x, edge, dir, tell) {
	foreach (back in [0.0, 8.0, 16.0, 32.0, 48.0]) {
		local y = edge - dir * back
		local f = SoloFindFloor(x, y, 150, 100)
		if (f != null) return f
		if (!tell) continue
		local tr = SoloTrace(Vector(x, y, 150), Vector(x, y, 100), SoloIgnore())
		local ez = SoloEntFloorZ(x, y, 150, 100, null)
		local why = format("world hit=%s frac=%.3f z=%.1f, entity floor %s", tr.hit ? "yes" : "no", tr.frac, tr.pos.z, ez == null ? "none" : format("%.1f", ez))
		local fz = ez != null ? ez : (tr.hit ? tr.pos.z : null)
		if (fz != null) {
			local p = Vector(x, y, fz)
			why += ", head " + (SoloTrace(p + Vector(0, 0, 2), p + Vector(0, 0, SOLO_HEAD + 8), SoloIgnore()).hit ? "blocked" : "clear")
			foreach (dz in [8.0, 36.0, 64.0]) if (SoloInEntSolid(p + Vector(0, 0, dz), 0.0)) why += ", in entity solid at +" + dz
		}
		SoloLog(format("2paints_1bridge: no launch floor at (%.0f %.0f): ", x, y) + why)
	}
	return null
}

::SoloMapWallJump = function(goal) {
	if (goal.x < 1280 || goal.x > 1792 || goal.z < 100 || goal.z > 160) return null
	// across to the exit side (+y) or back to the far side (-y)
	local dir = goal.y > SOLO_2P1B_WJ_NEAR - 8 && goal.y < 560 ? 1.0 : (goal.y < SOLO_2P1B_WJ_FAR + 8 && goal.y > -912 ? -1.0 : 0.0)
	if (dir == 0) return null
	local bridge = Solo2p1bWallBridge()
	if (bridge == null) return null
	local bx = bridge.GetOrigin().x
	local land = dir > 0 ? SoloFindFloor((SOLO_2P1B_WJ_WEST + bx) * 0.5, 48, 150, 100) :
		SoloFindFloor((SOLO_2P1B_WJ_WEST + bx) * 0.5, -720, 150, 100)
	if (land == null) return null
	// wall gel probes, four bits per y and height: bounce paint on the west wall, then on the bridge
	local samples = []
	foreach (y in SOLO_2P1B_WJ_YS) foreach (z in SOLO_2P1B_WJ_ZS) {
		samples.append({ pos = Vector(SOLO_2P1B_WJ_WEST, y, z), direction = 1 })
		samples.append({ pos = Vector(bx, y, z), direction = -1 })
	}
	SoloLog(format("2paints_1bridge: wall jump route %s across the pit (bridge x %.1f, %.0fu off the west wall)",
		dir > 0 ? "to the exit side" : "to the far side", bx, bx - SOLO_2P1B_WJ_WEST))
	return { land = land, samples = samples, fallZ = 96.0, bridge = bridge, bridgeAt = bridge.GetOrigin(), dir = dir, bx = bx,
		pick = function(paint) {
			// both walls painted somewhere along, and the one jumped at painted by the edge it leaves from
			local west = 0, light = 0
			for (local i = 0; i < 6; i++) { west = west | ((paint >> (i * 4)) & 1); light = light | ((paint >> (i * 4 + 2)) & 1) }
			if (west == 0 || light == 0) {
				if (!("told" in this)) this.told <- true; else return null
				SoloLog(format("2paints_1bridge: wall jump needs repulsion gel on both walls (paint 0x%x)", paint))
				return null
			}
			local near = this.dir > 0 ? 0 : 16   // the bits of the y sample next to the launch edge
			local edge = this.dir > 0 ? SOLO_2P1B_WJ_FAR - 16 : SOLO_2P1B_WJ_NEAR + 16
			local a = SOLO_2P1B_WJ_ANGLE * PI / 180.0
			local painted = false
			foreach (w in [[0, SOLO_2P1B_WJ_WEST, -1.0], [2, this.bx, 1.0]]) {
				if ((paint & (0x11 << (near + w[0]))) == 0) continue
				painted = true
				local launch = Solo2p1bLaunch(w[1] - w[2] * SOLO_2P1B_WJ_OFF, edge, this.dir, !("told" in this))
				if (launch != null) return { launch = launch, run = Vector(w[2] * sin(a), this.dir * cos(a), 0) }
			}
			if (!("told" in this)) this.told <- true; else return null
			SoloLog(format("2paints_1bridge: wall jump " + (painted ? "has no floor to launch from" : "has no gel by the launch edge") +
				" (paint 0x%x)", paint))
			return null
		},
		broken = function() {
			local b = this.bridge
			return !b.IsValid() || (b.GetOrigin() - this.bridgeAt).Length() > 4 || fabs(b.GetUpVector().x) < 0.98 ? "bridge gone" : null
		},
		// well past the edge onto the landing floor (the body's box clear of the pit): brake from here on
		over = function(o) {
			return this.dir > 0 ? o.y > SOLO_2P1B_WJ_NEAR + 24 : o.y < SOLO_2P1B_WJ_FAR - 24
		},
		landed = function(o, v) {
			local over = this.dir > 0 ? o.y > SOLO_2P1B_WJ_NEAR : o.y < SOLO_2P1B_WJ_FAR
			return over && fabs(o.z - this.land.z) < 8 && fabs(v.z) < 8 && SoloOnGround(Solo.bot)
		}
	}
}

// ---- Up to the exit platform: a long jump that rebounds off the upright light bridge --------------------------------
// The exit platform (four func_brush panels *89..*92: x 2304..2560, y 2400..2656, top z 416) hangs over the light
// bridge laid out of the east wall's portal, running west along y 2528 at z 144. Propulsion gel on that bridge and then
// repulsion gel toward its west end throw a runner up and on at the other bridge, standing upright across it out of
// the ceiling projector at x 1744 (bridge_2); with repulsion gel on that one too the body comes back off it, east and
// up over the platform's edge. The runway is named below so the long jump finds it at once; the rebound gives it the
// landing up on the platform instead of one beyond the run (longjump.nut).
::SOLO_2P1B_LJ_Y <- 2520.0   // the run's line: on the cell grid, inside the bridge's 2496..2560
::SOLO_2P1B_PLATFORM <- { x0 = 2304.0, x1 = 2560.0, y0 = 2400.0, y1 = 2656.0, z = 416.0 }

::Solo2p1bOnPlatform <- function(p) {
	local pf = SOLO_2P1B_PLATFORM
	return p.x > pf.x0 - 8 && p.x < pf.x1 + 8 && p.y > pf.y0 - 8 && p.y < pf.y1 + 8 && fabs(p.z - pf.z) < 24
}

// Length of a projected bridge along its forward vector (from its bounds).
::Solo2p1bBridgeLen <- function(e) {
	local f = e.GetForwardVector(), mins = e.GetBoundingMins(), maxs = e.GetBoundingMaxs(), len = 0.0
	foreach (cx in [mins.x, maxs.x]) foreach (cy in [mins.y, maxs.y]) foreach (cz in [mins.z, maxs.z]) {
		local d = cx * f.x + cy * f.y + cz * f.z
		if (d > len) len = d
	}
	return len
}

// The upright bridge across the run line: { e, x, z0, z1 } or null.
::Solo2p1bUprightBridge <- function() {
	local e = null
	while ((e = Entities.FindByClassname(e, "projected_wall_entity")) != null) {
		local o = e.GetOrigin(), f = e.GetForwardVector()
		if (fabs(f.z) < 0.98 || fabs(e.GetUpVector().x) < 0.98 || fabs(o.y - 2528) > 40 || o.x < 1600 || o.x > 2200) continue
		local len = Solo2p1bBridgeLen(e)
		local z0 = f.z > 0 ? o.z : o.z - len, z1 = f.z > 0 ? o.z + len : o.z
		if (z0 <= 160 && z1 >= 400) return { e = e, x = o.x, z0 = z0, z1 = z1 }
	}
	return null
}

// The lying bridge the run goes along, westward under the platform up to the upright one: { e, x0, x1, z } or null.
::Solo2p1bRunwayBridge <- function(wallX) {
	local e = null
	while ((e = Entities.FindByClassname(e, "projected_wall_entity")) != null) {
		local o = e.GetOrigin(), f = e.GetForwardVector()
		if (fabs(f.x) < 0.98 || fabs(e.GetUpVector().z) < 0.98 || fabs(o.y - 2528) > 24 || o.z < 64 || o.z > 300) continue
		local len = Solo2p1bBridgeLen(e)
		local x0 = f.x > 0 ? o.x : o.x - len, x1 = f.x > 0 ? o.x + len : o.x
		if (x0 <= wallX && x1 >= SOLO_2P1B_PLATFORM.x0 + 96) return { e = e, x0 = x0, x1 = x1, z = o.z }
	}
	return null
}

::SoloMapLongjumps = function(from, goal) {
	if (!Solo2p1bOnPlatform(goal)) return null
	local wall = Solo2p1bUprightBridge()
	if (wall == null) return null
	local run = Solo2p1bRunwayBridge(wall.x)
	if (run == null) return null
	local a = floor((run.x1 - 24) / SOLO_CELL) * SOLO_CELL, b = ceil((wall.x + 24) / SOLO_CELL) * SOLO_CELL
	return [{ a = Vector(a, SOLO_2P1B_LJ_Y, run.z), b = Vector(b, SOLO_2P1B_LJ_Y, run.z) }]
}

::SoloMapLongjumpRebound = function(goal) {
	if (!Solo2p1bOnPlatform(goal)) return null
	local wall = Solo2p1bUprightBridge()
	if (wall == null) return null
	// repulsion gel on the upright bridge's face where the arc meets it (either side's axis: a bridge carries one paint)
	local samples = []
	foreach (z in [192.0, 256.0, 320.0]) foreach (d in [1, -1]) samples.append({ pos = Vector(wall.x, 2528, z), direction = d })
	SoloLog(format("2paints_1bridge: exit platform rebound route (upright bridge x %.1f, z %.0f..%.0f)", wall.x, wall.z0, wall.z1))
	return { samples = samples, wall = wall, goal = goal,
		plan = function(paint, blue, dir, h) {
			if (dir.x > -0.98 || fabs(blue.y - 2528) > 32) return null   // the run goes west down the bridge, at the upright one
			local bounce = 0
			for (local i = 0; i < 6; i++) bounce = bounce | ((paint >> (i * 2)) & 1)
			if (bounce == 0) {
				if (!("told" in this)) { this.told <- true; SoloLog(format("2paints_1bridge: the rebound needs repulsion gel on the upright bridge (paint 0x%x)", paint)) }
				return null
			}
			if (blue.x - this.wall.x > 480) {   // the arc must still be up when it reaches the wall
				SoloLog(format("2paints_1bridge: bounce paint at x %.0f is too far from the upright bridge (x %.0f) for the rebound", blue.x, this.wall.x))
				return null
			}
			local pf = SOLO_2P1B_PLATFORM
			local x = this.goal.x < pf.x0 + 56 ? pf.x0 + 56 : (this.goal.x > pf.x1 - 32 ? pf.x1 - 32 : this.goal.x)
			local land = SoloFindFloor(x, 2528, pf.z + 8, pf.z - 8)
			if (land == null) {
				SoloLog(format("2paints_1bridge: no exit platform floor at (%.0f 2528) - its panels are not out", x))
				return null
			}
			return { land = land, wallX = this.wall.x, flight = 3.0 }
		}
	}
}

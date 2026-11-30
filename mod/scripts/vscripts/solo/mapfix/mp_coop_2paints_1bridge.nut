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
		local ez = SoloEntFloorZ(x, y, 150, 100)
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
		landed = function(o, v) {
			local over = this.dir > 0 ? o.y > SOLO_2P1B_WJ_NEAR : o.y < SOLO_2P1B_WJ_FAR
			return over && fabs(o.z - this.land.z) < 8 && fabs(v.z) < 8 && SoloOnGround(Solo.bot)
		}
	}
}

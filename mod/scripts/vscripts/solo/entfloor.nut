// Entity floors. TraceLine only sees world brushes, but many floors are entities: the folding panels of airlock
// doors and room transforms (prop_dynamic -> their physics pieces are phys_bone_follower), func_brush / func_movelinear
// platforms, lift panels parented to func_door ... Walking onto them looked like "a hole here" to the planner.
// We keep oriented boxes of those entities and use the near-horizontal top face of each one as a floor.
// Only floors: blocking by entities is left to the stuck detection (func_brush enable state is not readable).

::SOLO_ENTFLOOR_CLASSES <- ["phys_bone_follower", "func_brush", "func_movelinear", "func_tracktrain", "func_platrot",
	"func_physbox", "prop_physics", "projected_wall_entity"]
::SOLO_EF_CELL <- 128.0

::SoloEntFloor <- {
	ents = []          // entities to sample
	faces = []         // [{ c, ax, ay, ex, ey, n, minx, maxx, miny, maxy, zmin, zmax }]
	grid = {}          // "ix iy" -> [face]
	nextScan = 0.0
	nextGeom = 0.0
}

::SoloEntFloorScan <- function() {
	local out = []
	foreach (cls in SOLO_ENTFLOOR_CLASSES) {
		local e = null
		while ((e = Entities.FindByClassname(e, cls)) != null) out.append(e)
	}
	SoloEntFloor.ents = out
}

// Top face of an entity's oriented box, if it is near-horizontal and big enough to stand on
::SoloEntTopFace <- function(e) {
	local mins = e.GetBoundingMins(), maxs = e.GetBoundingMaxs()
	local ext = (maxs - mins) * 0.5
	if (ext.x < 0.5 && ext.y < 0.5 && ext.z < 0.5) return null
	local f = e.GetForwardVector(), l = e.GetLeftVector(), u = e.GetUpVector()
	local cl = (mins + maxs) * 0.5
	local c = e.GetOrigin() + f * cl.x + l * cl.y + u * cl.z
	// the local axis closest to world up is the face normal
	local axes = [[f, ext.x], [l, ext.y], [u, ext.z]]
	local k = 0, best = 0.0
	foreach (i, a in axes) { local d = fabs(a[0].z); if (d > best) { best = d; k = i } }
	if (best < 0.7) return null    // steep: a wall, not a floor
	local n = axes[k][0], h = axes[k][1]
	if (n.z < 0) n = n * -1
	local o1 = axes[(k + 1) % 3], o2 = axes[(k + 2) % 3]
	if (o1[1] < 8 || o2[1] < 8) return null   // thinner than a foot
	// Thick boxes are skipped: a brush entity's bounds are a box even when the brush is a wedge (e.g. the invisible
	// ramp under mp_coop_laser_2's rising stairs), and its box top would be a phantom floor. Panels are thin.
	if (h > 16) return null
	local top = c + n * h
	local r = fabs(o1[0].x) * o1[1] + fabs(o2[0].x) * o2[1], s = fabs(o1[0].y) * o1[1] + fabs(o2[0].y) * o2[1]
	local zr = fabs(o1[0].z) * o1[1] + fabs(o2[0].z) * o2[1]
	return { c = top, n = n, ax = o1[0], ex = o1[1], ay = o2[0], ey = o2[1],
		minx = top.x - r, maxx = top.x + r, miny = top.y - s, maxy = top.y + s, zmin = top.z - zr, zmax = top.z + zr, ent = e }
}

::SoloEntFloorGeom <- function() {
	local faces = [], grid = {}
	foreach (e in SoloEntFloor.ents) {
		if (!e.IsValid()) continue
		local fc = SoloEntTopFace(e)
		if (fc == null) continue
		faces.append(fc)
		local x0 = floor(fc.minx / SOLO_EF_CELL).tointeger(), x1 = floor(fc.maxx / SOLO_EF_CELL).tointeger()
		local y0 = floor(fc.miny / SOLO_EF_CELL).tointeger(), y1 = floor(fc.maxy / SOLO_EF_CELL).tointeger()
		for (local ix = x0; ix <= x1; ix++) for (local iy = y0; iy <= y1; iy++) {
			local key = ix + " " + iy
			if (!(key in grid)) grid[key] <- []
			grid[key].append(fc)
		}
	}
	SoloEntFloor.faces = faces
	SoloEntFloor.grid = grid
}

// Highest entity floor at (x, y) with lo < z <= hi, or null
::SoloEntFloorZ <- function(x, y, hi, lo) {
	local key = floor(x / SOLO_EF_CELL).tointeger() + " " + floor(y / SOLO_EF_CELL).tointeger()
	if (!(key in SoloEntFloor.grid)) return null
	local bestZ = null
	foreach (fc in SoloEntFloor.grid[key]) {
		if (x < fc.minx || x > fc.maxx || y < fc.miny || y > fc.maxy || fc.zmin > hi || fc.zmax <= lo) continue
		// plane through fc.c with normal fc.n: z where the vertical line meets it
		local z = fc.c.z - (fc.n.x * (x - fc.c.x) + fc.n.y * (y - fc.c.y)) / fc.n.z
		if (z > hi || z <= lo || (bestZ != null && z <= bestZ)) continue
		local d = Vector(x, y, z) - fc.c
		if (fabs(SoloDot(d, fc.ax)) > fc.ex || fabs(SoloDot(d, fc.ay)) > fc.ey) continue
		bestZ = z
	}
	return bestZ
}

::SoloEntFloorTick <- function(t) {
	if (t >= SoloEntFloor.nextScan) { SoloEntFloorScan(); SoloEntFloor.nextScan = t + 3.0 }
	if (t >= SoloEntFloor.nextGeom) { SoloEntFloorGeom(); SoloEntFloor.nextGeom = t + 0.25 }
}
Solo.tickFns.append(SoloEntFloorTick)

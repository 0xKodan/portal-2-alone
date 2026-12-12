// Entity floors. TraceLine only sees world brushes, but many floors are entities: moving blocks and platforms
// (func_movelinear, func_door ...), clip ramps, folding panels of airlock doors and room transforms.
// Walking onto them looked like "a hole here" to the planner.
//
// Two sources:
//  - brush entities: their real top faces, extracted from the BSP by tools/brushfloors.py into solo/maps/<map>.nut
//    (model-space polygons), moved with the entity at runtime. Exact even for multi-piece movers and wedges.
//  - everything else (phys_bone_follower = physics pieces of animated props, prop_physics, light bridges) and brush
//    entities of maps without data: the near-horizontal top face of the entity's oriented box (thin boxes only).
// Only floors: blocking by entities is left to the stuck detection (func_brush enable state is not readable).

::SOLO_ENTFLOOR_CLASSES <- ["phys_bone_follower", "func_brush", "func_movelinear", "func_tracktrain", "func_platrot",
	"func_physbox", "prop_physics", "projected_wall_entity", "func_door", "func_door_rotating", "func_rotating",
	"func_wall", "func_wall_toggle", "func_breakable", "func_button", "func_rot_button", "func_train"]
::SOLO_EF_CELL <- 128.0

::SoloEntFloor <- {
	ents = []          // entities to sample
	faces = []         // box faces { c, n, ax, ay, ex, ey, ... } and polygon faces { c, n, pts, ... }
	mapFaces = []      // walkable surfaces supplied by a map fix
	grid = {}          // "ix iy" -> [face]
	cache = {}         // entity -> { key, faces } (polygon faces only change when the entity moves)
	nextScan = 0.0
	nextGeom = 0.0
}

::SoloBrushFloorData <- {}
::SoloWorldClips <- []   // world player-clip walls (tools/brushfloors.py): convex brushes in world space
::SoloWorldClipFloors <- []   // world player clips filling a hole in a floor: their top polygons (world space)
::SoloStaticSolids <- []   // thin upright pieces of solid static props (railings), grown sideways: convex brushes in world space
::SoloCatapultData <- {}   // trigger_catapult model -> { target, on } (launch targets: fling.nut SoloCatapultAtBody)
// The official maps ship theirs (solo/maps/<map>); any other map (a Workshop one) gets the same data built by the plugin
// from its BSP when solo play starts (solo_floors.h): solo/floorcache/<map name, "\" and "/" as "_">
::SoloFloorCacheName <- function(map) {
	local out = ""
	foreach (c in map) out += (c == '\\' || c == '/') ? "_" : c.tochar()
	return out
}
::SoloFloorDataLoad <- function() {
	local map = GetMapName()
	if (map.find("\\") == null && map.find("/") == null) {
		try { IncludeScript("solo/maps/" + map); return "shipped" } catch (e) {}
	}
	try { IncludeScript("solo/floorcache/" + SoloFloorCacheName(map)); return "built from the BSP" } catch (e) {}
	return null
}
::SoloFloorDataFrom <- SoloFloorDataLoad()
printl("[SOLO] " + (::SoloFloorDataFrom == null ? "no brush floor data for " + GetMapName() : "brush floor data " + ::SoloFloorDataFrom))
// fizzlers: follow their switching from map start (portals.nut; needs SoloStartOffCleansers from the data above)
if (SoloFizz.list == null) SoloFizzHook()
printl("[SOLO] brush floor data: " + SoloBrushFloorData.len() + " models")

// entities whose floors are phantoms: left out by name, per map. mp_coop_tbeam_maze: the exit stairs are world brushes
// the body really stands on; the folding panels drawn over them and the "collision_stairs" mover gave floors 100u off
// (one sloped the wrong way) - the stairs looked like a wall and the bot stopped at the bottom.
::SOLO_ENTFLOOR_SKIP <- {
	// Sinking grate trap over goo in the cube-catch room: stepping on it triggers trigger_box_kill and sinks into goo.
	mp_coop_start = ["move_box_kill"]
	mp_coop_tbeam_maze = ["collision_stairs", "robo_rampa_01_panel"]
	// Use the continuous move_stairs collision ramp instead of the separate animated panels.
	mp_coop_tbeam_laser_1 = ["robo_rampa_01_panel"]
	// The same stairs: the stair_ramp_door collision ramp instead of the panels (path.nut SOLO_DOOR_SKIP).
	mp_coop_paint_conversion = ["robo_rampa_01_panel", "robo_rampa_02_panel", "robo_rampa_03_panel", "robo_rampa_04_panel"]
	// The same stairs again (stair_ramp_door + four panels).
	mp_coop_paint_rat_maze = ["robo_rampa_05_panel", "robo_rampa_06_panel", "robo_rampa_07_panel", "robo_rampa_08_panel"]
	// The box pusher func_doors (non-solid to players, path.nut SOLO_DOOR_SKIP) and the pusher's func_brush: their
	// 72x192x128 box stood as a wall across the exit corridor and the path ended in front of it.
	mp_coop_paint_crazy_box = ["exit_ramp_box_push_door", "exit_ramp_box_push_brush", "fling_lift_box_push_door"]
}
::SoloEntFloorScan <- function() {
	local out = [], map = GetMapName(), skip = map in SOLO_ENTFLOOR_SKIP ? SOLO_ENTFLOOR_SKIP[map] : []
	foreach (cls in SOLO_ENTFLOOR_CLASSES) {
		local e = null
		while ((e = Entities.FindByClassname(e, cls)) != null) {
			local n = e.GetName(), left = false
			foreach (s in skip) if (n == s) left = true
			if (!left) out.append(e)
		}
	}
	SoloEntFloor.ents = out
}

// Light bridge (projected_wall_entity): its box was not a usable floor (the bot never walked onto bridges), so the
// face is built from what is certain - it starts at the entity's origin, runs along its forward axis, is 64 wide
// (32 to each side) and its walking surface is the origin plane (normal = its up axis). The length: the box's forward
// extent when it has one, else measured by a trace along the beam to where it ends (a wall or a portal surface).
::SoloBridgeLogged <- {}
::SoloBridgeFace <- function(e) {
	local f = e.GetForwardVector(), l = e.GetLeftVector(), u = e.GetUpVector()
	if (u.z < 0) u = u * -1
	if (u.z < 0.65) return null   // a (near) vertical bridge is a wall (a 45 degree one, out of a slanted portal, is walked on: u.z 0.707, rounding)
	local o = e.GetOrigin(), mins = e.GetBoundingMins(), maxs = e.GetBoundingMaxs()
	// the box is world-aligned around the origin (mp_coop_wall_intro: a bridge along +y had the box x -32..32,
	// y 0..823.7 - its x extent, taken for the length, was the width: a 32u stub nobody could walk on). The length is
	// how far the box reaches along the beam; the local-x reading is kept for a box that is not world-aligned.
	local len = maxs.x - (mins.x < 0 ? 0 : mins.x)
	foreach (cx in [mins.x, maxs.x]) foreach (cy in [mins.y, maxs.y]) foreach (cz in [mins.z, maxs.z]) {
		local d = cx * f.x + cy * f.y + cz * f.z
		if (d > len) len = d
	}
	if (len < 48) {
		local tr = SoloTrace(o + u * 2, o + u * 2 + f * 8192, null)
		len = (tr.pos - o).Length()
	}
	if (len < 16) return null
	local c = o + f * (len * 0.5)
	local r = fabs(f.x) * len * 0.5 + fabs(l.x) * 32, s = fabs(f.y) * len * 0.5 + fabs(l.y) * 32
	local zr = fabs(f.z) * len * 0.5 + fabs(l.z) * 32
	// logged whenever it changes (a portal moved: the same entity, re-aimed)
	local lk = SoloVecStr(o) + SoloVecStr(f)
	if (!(e in SoloBridgeLogged) || SoloBridgeLogged[e] != lk) {
		SoloBridgeLogged[e] <- lk
		SoloLog("light bridge " + e + " from " + SoloVecStr(o) + " dir " + SoloVecStr(f) + " len " + len + " (box " + SoloVecStr(mins) + " " + SoloVecStr(maxs) + ")")
	}
	return { c = c, n = u, ax = f, ex = len * 0.5, ay = l, ey = 32.0, pts = null,
		minx = c.x - r, maxx = c.x + r, miny = c.y - s, maxy = c.y + s, zmin = c.z - zr, zmax = c.z + zr, ent = e }
}

// Top face of an entity's oriented box, if it is near-horizontal and big enough to stand on
::SoloEntTopFace <- function(e) {
	if (e.GetClassname() == "projected_wall_entity") return SoloBridgeFace(e)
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
	// Thick boxes are skipped: bounds are a box even when the shape is not (wedges, multi-piece brushes) and the
	// box top would be a phantom floor. Panels and bone followers are thin.
	if (h > 16) return null
	local top = c + n * h
	local r = fabs(o1[0].x) * o1[1] + fabs(o2[0].x) * o2[1], s = fabs(o1[0].y) * o1[1] + fabs(o2[0].y) * o2[1]
	local zr = fabs(o1[0].z) * o1[1] + fabs(o2[0].z) * o2[1]
	return { c = top, n = n, ax = o1[0], ex = o1[1], ay = o2[0], ey = o2[1], pts = null,
		minx = top.x - r, maxx = top.x + r, miny = top.y - s, maxy = top.y + s, zmin = top.z - zr, zmax = top.z + zr, ent = e }
}

// At yaw zero the engine's GetLeftVector is -Y, while BSP model space uses +Y.
// Enable the corrected basis per model where a mirrored brush obstructs the route.
::SoloBrushModelY <- function(e, data) {
	local y = e.GetLeftVector()
	return "bspYAxis" in data ? y * -1 : y
}

// Real top faces of a brush entity (from the BSP data), in world space. null = no data for this model.
::SoloBrushFaces <- function(e) {
	local model = e.GetModelName()
	if (!(model in SoloBrushFloorData)) return null
	local o = e.GetOrigin(), a = e.GetAngles()
	local key = format("%.1f %.1f %.1f %.2f %.2f %.2f", o.x, o.y, o.z, a.x, a.y, a.z)
	if (e in SoloEntFloor.cache && SoloEntFloor.cache[e].key == key) return SoloEntFloor.cache[e].faces
	local data = SoloBrushFloorData[model]
	local f = e.GetForwardVector(), l = SoloBrushModelY(e, data), u = e.GetUpVector()
	local out = []
	foreach (fd in data.floors) {
		local n = f * fd[0] + l * fd[1] + u * fd[2]
		if (n.z < 0.7) continue
		local v = fd[3], pts = []
		local minx = 999999.0, maxx = -999999.0, miny = 999999.0, maxy = -999999.0, zmin = 999999.0, zmax = -999999.0
		for (local i = 0; i + 2 < v.len(); i += 3) {
			local p = o + f * v[i] + l * v[i + 1] + u * v[i + 2]
			pts.append(p)
			if (p.x < minx) minx = p.x; if (p.x > maxx) maxx = p.x
			if (p.y < miny) miny = p.y; if (p.y > maxy) maxy = p.y
			if (p.z < zmin) zmin = p.z; if (p.z > zmax) zmax = p.z
		}
		out.append({ c = pts[0], n = n, pts = pts, minx = minx, maxx = maxx, miny = miny, maxy = maxy, zmin = zmin, zmax = zmax, ent = e })
	}
	SoloEntFloor.cache[e] <- { key = key, faces = out }
	return out
}

// ---------------------------------------------------------------- entity solids (walls / headroom)
// Convex brushes of brush entities that are always solid (data .wall). A point is inside when it is behind every
// plane of one brush, in the entity's model space. `inflate` grows the brushes (player half width).
::SoloEntSolids <- { list = [], grid = {} }

// Large multi-brush models can cover several floors with one entity box. Index their brushes in
// model space so probes through the open parts only test nearby brushes, even after the entity moves.
::SoloSolidBrushGrid <- function(brushes) {
	if (brushes.len() < 8) return null
	local grid = {}
	foreach (b in brushes) {
		local lo = [null, null, null], hi = [null, null, null]
		for (local i = 0; i < b.len(); i += 4) {
			for (local axis = 0; axis < 3; axis++) {
				if (b[i + (axis + 1) % 3] != 0 || b[i + (axis + 2) % 3] != 0) continue
				if (b[i + axis] == 1) hi[axis] = b[i + 3]
				if (b[i + axis] == -1) lo[axis] = -b[i + 3]
			}
		}
		// Any missing axial bound means the model must use the full brush list.
		for (local axis = 0; axis < 3; axis++) {
			if (lo[axis] == null || hi[axis] == null) return null
			local pad = axis == 2 ? 0.01 : 16.01  // player clearance only inflates side planes
			lo[axis] = floor((lo[axis] - pad) / SOLO_EF_CELL).tointeger()
			hi[axis] = floor((hi[axis] + pad) / SOLO_EF_CELL).tointeger()
		}
		for (local x = lo[0]; x <= hi[0]; x++) for (local y = lo[1]; y <= hi[1]; y++) for (local z = lo[2]; z <= hi[2]; z++) {
			local key = x + " " + y + " " + z
			if (!(key in grid)) grid[key] <- []
			grid[key].append(b)
		}
	}
	return grid
}

::SoloEntSolidRec <- function(e) {
	local d = SoloBrushFloorData[e.GetModelName()]
	if (!("brushGrid" in d)) d.brushGrid <- SoloSolidBrushGrid(d.solids)
	local o = e.GetOrigin(), f = e.GetForwardVector(), l = SoloBrushModelY(e, d), u = e.GetUpVector()
	local minx = 999999.0, maxx = -999999.0, miny = 999999.0, maxy = -999999.0, minz = 999999.0, maxz = -999999.0
	foreach (cx in [d.lo.x, d.hi.x]) foreach (cy in [d.lo.y, d.hi.y]) foreach (cz in [d.lo.z, d.hi.z]) {
		local p = o + f * cx + l * cy + u * cz
		if (p.x < minx) minx = p.x; if (p.x > maxx) maxx = p.x
		if (p.y < miny) miny = p.y; if (p.y > maxy) maxy = p.y
		if (p.z < minz) minz = p.z; if (p.z > maxz) maxz = p.z
	}
	return { ent = e, o = o, f = f, l = l, u = u, solids = d.solids, brushGrid = d.brushGrid,
		minx = minx, maxx = maxx, miny = miny, maxy = maxy, minz = minz, maxz = maxz }
}

::SoloEntSolidIndex <- function(slist, sgrid, r) {
	slist.append(r)
	local x0 = floor((r.minx - 16) / SOLO_EF_CELL).tointeger(), x1 = floor((r.maxx + 16) / SOLO_EF_CELL).tointeger()
	local y0 = floor((r.miny - 16) / SOLO_EF_CELL).tointeger(), y1 = floor((r.maxy + 16) / SOLO_EF_CELL).tointeger()
	for (local ix = x0; ix <= x1; ix++) for (local iy = y0; iy <= y1; iy++) {
		local key = ix + " " + iy
		if (!(key in sgrid)) sgrid[key] <- []
		sgrid[key].append(r)
	}
}

// World player-clip walls as entity-solid records (one per brush, world space; built once). TraceLine passes through
// them, so without these the bot plans along a railing's invisible clip and scrapes it (mp_coop_bridge_catch).
// Static prop railings go in the same way: TraceLine does not see static props (mp_coop_start: a handrail's end).
::SoloWorldClipCache <- null
// Box of a convex brush (flat list of planes n.x n.y n.z d, inside: n.p <= d) from its corners - every three planes
// meeting at a point inside all of them. [lo, hi] as arrays, or null when it has no corners.
::SoloBrushVertexBox <- function(b) {
	local n = b.len() / 4, lo = [999999.0, 999999.0, 999999.0], hi = [-999999.0, -999999.0, -999999.0], any = false
	for (local i = 0; i < n; i++) for (local j = i + 1; j < n; j++) for (local k = j + 1; k < n; k++) {
		local a = Vector(b[i * 4], b[i * 4 + 1], b[i * 4 + 2]), c = Vector(b[j * 4], b[j * 4 + 1], b[j * 4 + 2])
		local e = Vector(b[k * 4], b[k * 4 + 1], b[k * 4 + 2])
		local ce = c.Cross(e), det = a.Dot(ce)
		if (fabs(det) < 0.000001) continue
		local p = (ce * b[i * 4 + 3] + e.Cross(a) * b[j * 4 + 3] + a.Cross(c) * b[k * 4 + 3]) * (1.0 / det)
		local inside = true
		for (local m = 0; m < n && inside; m++)
			if (b[m * 4] * p.x + b[m * 4 + 1] * p.y + b[m * 4 + 2] * p.z > b[m * 4 + 3] + 0.05) inside = false
		if (!inside) continue
		any = true
		local q = [p.x, p.y, p.z]
		for (local ax = 0; ax < 3; ax++) { if (q[ax] < lo[ax]) lo[ax] = q[ax]; if (q[ax] > hi[ax]) hi[ax] = q[ax] }
	}
	return any ? [lo, hi] : null
}

::SoloWorldClipRecs <- function() {
	if (SoloWorldClipCache != null) return SoloWorldClipCache
	local out = [], o = Vector(0, 0, 0), f = Vector(1, 0, 0), l = Vector(0, 1, 0), u = Vector(0, 0, 1)
	foreach (src in [SoloWorldClips, SoloStaticSolids]) foreach (b in src) {
		local lo = [-99999.0, -99999.0, -99999.0], hi = [99999.0, 99999.0, 99999.0]
		for (local i = 0; i + 3 < b.len(); i += 4) {
			for (local axis = 0; axis < 3; axis++) {
				if (b[i + (axis + 1) % 3] != 0 || b[i + (axis + 2) % 3] != 0) continue
				if (b[i + axis] == 1) hi[axis] = b[i + 3]
				if (b[i + axis] == -1) lo[axis] = -b[i + 3]
			}
		}
		// a piece turned in the plane (a railing at an angle, mp_coop_paint_conversion) has no axis-aligned side on x/y:
		// the box stayed +-99999 and indexing it walked billions of grid cells - the script timed out on every tick
		if (lo[0] < -99998 || hi[0] > 99998 || lo[1] < -99998 || hi[1] > 99998 || lo[2] < -99998 || hi[2] > 99998) {
			local box = SoloBrushVertexBox(b)
			if (box == null) continue
			lo = box[0]; hi = box[1]
		}
		out.append({ ent = null, o = o, f = f, l = l, u = u, solids = [b], brushGrid = null,
			minx = lo[0], maxx = hi[0], miny = lo[1], maxy = hi[1], minz = lo[2], maxz = hi[2] })
	}
	::SoloWorldClipCache = out
	return out
}

// Any entity solid indexed within r of p (cheap pre-check before probing points around p)
::SoloEntSolidNear <- function(p, r) {
	if (SoloEntSolids.list.len() == 0) return false
	local x0 = floor((p.x - r) / SOLO_EF_CELL).tointeger(), x1 = floor((p.x + r) / SOLO_EF_CELL).tointeger()
	local y0 = floor((p.y - r) / SOLO_EF_CELL).tointeger(), y1 = floor((p.y + r) / SOLO_EF_CELL).tointeger()
	for (local ix = x0; ix <= x1; ix++) for (local iy = y0; iy <= y1; iy++) if ((ix + " " + iy) in SoloEntSolids.grid) return true
	return false
}

::SoloInEntSolid <- function(p, inflate) {
	local key = floor(p.x / SOLO_EF_CELL).tointeger() + " " + floor(p.y / SOLO_EF_CELL).tointeger()
	if (!(key in SoloEntSolids.grid)) return false
	foreach (r in SoloEntSolids.grid[key]) {
		if (p.x < r.minx - inflate || p.x > r.maxx + inflate || p.y < r.miny - inflate || p.y > r.maxy + inflate ||
			p.z < r.minz - inflate || p.z > r.maxz + inflate) continue
		local v = p - r.o
		local lx = SoloDot(v, r.f), ly = SoloDot(v, r.l), lz = SoloDot(v, r.u)
		local brushes = r.solids
		if (r.brushGrid != null && inflate <= 16.0) {
			local cell = floor(lx / SOLO_EF_CELL).tointeger() + " " + floor(ly / SOLO_EF_CELL).tointeger() + " " + floor(lz / SOLO_EF_CELL).tointeger()
			if (!(cell in r.brushGrid)) continue
			brushes = r.brushGrid[cell]
		}
		foreach (b in brushes) {
			local inside = true
			for (local i = 0; i + 3 < b.len(); i += 4) {
				// grow only the side walls by the body width: grown floor/ramp/ceiling planes would block slopes
				local off = fabs(b[i + 2]) < 0.7 ? inflate : 0.0
				if (b[i] * lx + b[i + 1] * ly + b[i + 2] * lz > b[i + 3] + off) { inside = false; break }
			}
			if (inside) return true
		}
	}
	return false
}

// Does the horizontal-ish segment a->b (sampled every 8u) pass through an entity solid?
::SoloSegmentInEntSolid <- function(a, b, inflate) {
	if (SoloEntSolids.list.len() == 0) return false
	// standing right against a block: only the real (uninflated) shape may stop us, or every way out looks blocked
	if (SoloInEntSolid(a, inflate)) inflate = 0.0
	local n = ((b - a).Length() / 8.0).tointeger() + 1
	for (local i = 1; i <= n; i++) if (SoloInEntSolid(a + (b - a) * (i.tofloat() / n), inflate)) return true
	return false
}

::SoloEntFloorAdd <- function(faces, grid, fc) {
	// the class is read now, while the handle is fresh (SoloEntFloorZ filters by it later, when the entity may be gone)
	if (!("cls" in fc)) fc.cls <- ("ent" in fc && fc.ent != null && fc.ent.IsValid()) ? fc.ent.GetClassname() : null
	faces.append(fc)
	local x0 = floor(fc.minx / SOLO_EF_CELL).tointeger(), x1 = floor(fc.maxx / SOLO_EF_CELL).tointeger()
	local y0 = floor(fc.miny / SOLO_EF_CELL).tointeger(), y1 = floor(fc.maxy / SOLO_EF_CELL).tointeger()
	for (local ix = x0; ix <= x1; ix++) for (local iy = y0; iy <= y1; iy++) {
		local key = ix + " " + iy
		if (!(key in grid)) grid[key] <- []
		grid[key].append(fc)
	}
}

// Floors on world player clips that fill a hole level with the floor around it (mp_coop_lobby_3: the course-1 gap
// under the folding panels). TraceLine passes through clips, so without these the hole was a pit. Built once.
::SoloWorldClipFloorCache <- null
::SoloWorldClipFloorFaces <- function() {
	if (SoloWorldClipFloorCache != null) return SoloWorldClipFloorCache
	local out = []
	foreach (v in SoloWorldClipFloors) {
		local pts = []
		local minx = 999999.0, maxx = -999999.0, miny = 999999.0, maxy = -999999.0, zmin = 999999.0, zmax = -999999.0
		for (local i = 0; i + 2 < v.len(); i += 3) {
			local p = Vector(v[i], v[i + 1], v[i + 2])
			pts.append(p)
			if (p.x < minx) minx = p.x; if (p.x > maxx) maxx = p.x
			if (p.y < miny) miny = p.y; if (p.y > maxy) maxy = p.y
			if (p.z < zmin) zmin = p.z; if (p.z > zmax) zmax = p.z
		}
		out.append({ c = pts[0], n = Vector(0, 0, 1), pts = pts, minx = minx, maxx = maxx, miny = miny, maxy = maxy, zmin = zmin, zmax = zmax })
	}
	::SoloWorldClipFloorCache = out
	return out
}

::SoloEntFloorGeom <- function() {
	// Fresh handles every build, never ones kept from an earlier frame: some entity removed by the game kept a script
	// handle that still said IsValid() after its memory was freed. GetOrigin/GetAngles read the freed memory without
	// complaint and the first virtual call, GetBoundingMaxs below, crashed the game (mp_coop_tbeam_end: both players
	// died in the pit, server.dll's ScriptGetBoundingMaxs read a null vtable). The entity list only holds live entities.
	SoloEntFloorScan()
	// nothing moved since the last build (cheap transform checksum): keep it
	local sig = 0.0, i = 0
	foreach (e in SoloEntFloor.ents) {
		if (!e.IsValid()) continue
		local o = e.GetOrigin(), a = e.GetAngles()
		i++
		sig += (o.x * 1.37 + o.y * 1.91 + o.z * 2.33 + a.x * 0.71 + a.y * 0.53 + a.z * 0.29) * (1.0 + (i % 7) * 0.13)
		// a light bridge switched back on keeps its origin and angles but gets a new box (its length): without the box in
		// the checksum the face stayed missing (mp_coop_wall_2: the bridge out of the human's portal was no floor, the
		// portal's exit fell through to the pit below and the bot stopped short of the portal - "path PARTIAL")
		local mx = e.GetBoundingMaxs(), mn = e.GetBoundingMins()
		sig += (mx.x * 0.37 + mx.y * 0.41 + mx.z * 0.43 - mn.x * 0.47 - mn.y * 0.53 - mn.z * 0.59) * (1.0 + (i % 5) * 0.11)
	}
	if ("sig" in SoloEntFloor && SoloEntFloor.sig == sig && SoloEntFloor.sigN == i) return
	SoloEntFloor.sig <- sig
	SoloEntFloor.sigN <- i
	local faces = [], grid = {}, slist = [], sgrid = {}
	foreach (fc in SoloEntFloor.mapFaces) SoloEntFloorAdd(faces, grid, fc)
	foreach (fc in SoloWorldClipFloorFaces()) SoloEntFloorAdd(faces, grid, fc)
	foreach (e in SoloEntFloor.ents) {
		if (!e.IsValid()) continue
		local poly = SoloBrushFaces(e)
		if (poly != null) {
			foreach (fc in poly) SoloEntFloorAdd(faces, grid, fc)
			if (SoloBrushFloorData[e.GetModelName()].wall) SoloEntSolidIndex(slist, sgrid, SoloEntSolidRec(e))
			continue
		}
		local fc = SoloEntTopFace(e)
		if (fc != null) SoloEntFloorAdd(faces, grid, fc)
	}
	foreach (r in SoloWorldClipRecs()) SoloEntSolidIndex(slist, sgrid, r)
	SoloEntFloor.faces = faces
	SoloEntFloor.grid = grid
	SoloEntSolids.list = slist
	SoloEntSolids.grid = sgrid
}

// Is (x, y) inside the convex polygon pts (projected onto the ground)?
::SoloInPoly2D <- function(pts, x, y) {
	local pos = false, neg = false, m = pts.len()
	for (local i = 0; i < m; i++) {
		local a = pts[i], b = pts[(i + 1) % m]
		local c = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)
		if (c > 0.01) pos = true; else if (c < -0.01) neg = true
		if (pos && neg) return false
	}
	return true
}

// Highest entity floor at (x, y) with lo < z <= hi, or null
::SoloEntFloorZ <- function(x, y, hi, lo, cls) {
	local key = floor(x / SOLO_EF_CELL).tointeger() + " " + floor(y / SOLO_EF_CELL).tointeger()
	if (!(key in SoloEntFloor.grid)) return null
	local bestZ = null
	foreach (fc in SoloEntFloor.grid[key]) {
		if (x < fc.minx || x > fc.maxx || y < fc.miny || y > fc.maxy || fc.zmin > hi || fc.zmax <= lo) continue
		if (cls != null && fc.cls != cls) continue
		// plane through fc.c with normal fc.n: z where the vertical line meets it
		local z = fc.c.z - (fc.n.x * (x - fc.c.x) + fc.n.y * (y - fc.c.y)) / fc.n.z
		if (z > hi || z <= lo || (bestZ != null && z <= bestZ)) continue
		if (fc.pts != null) { if (!SoloInPoly2D(fc.pts, x, y)) continue }
		else {
			local d = Vector(x, y, z) - fc.c
			if (fabs(SoloDot(d, fc.ax)) > fc.ex || fabs(SoloDot(d, fc.ay)) > fc.ey) continue
		}
		bestZ = z
	}
	return bestZ
}

// Before a path search: rescan (a bridge re-created through a moved portal is a new entity, up to 3s unseen) and
// rebuild every face, so the search never runs on floors from before the last portal shot.
::SoloEntFloorFresh <- function() {
	if ("sig" in SoloEntFloor) delete SoloEntFloor.sig
	SoloEntFloorGeom()   // (rescans first)
	SoloEntFloor.nextGeom = Time() + 0.25
}

::SoloEntFloorTick <- function(t) {
	if (t >= SoloEntFloor.nextGeom) { SoloEntFloorGeom(); SoloEntFloor.nextGeom = t + 0.25 }
}
Solo.tickFns.append(SoloEntFloorTick)

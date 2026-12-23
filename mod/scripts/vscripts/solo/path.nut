// Runtime pathfinding for the bot: grid A* over trace-probed floor cells, with portal-pair edges.
// Co-op maps have no nav mesh and VScript has no nav API, so the graph is discovered on the fly
// with TraceLine. Work is spread over ticks (SoloPath.budget expansions per tick).
//
// Edge types: walk, jump (step up to SOLO_JUMP_UP), drop (fall from a ledge), portal (enter portal A,
// come out of its partner B).

::SOLO_CELL <- 24.0
::SOLO_STEP_UP <- 18.0
::SOLO_JUMP_UP <- 44.0
// How far a wall portal's centre may be above the floor in front of it to walk / jump in: a native crouch-jump lifts the
// feet ~60u (tests/hop_measure: 42 standing, 60 crouched), so the opening's bottom edge (centre - 54) at most ~56u up.
// (The old scripted jump threw the body up to 120u.)
::SOLO_PORTAL_ENTRY_RISE <- 110.0
::SOLO_MAX_DROP <- 1200.0   // no fall damage in Portal 2 (long fall boots); deadly pits are trigger_hurt hazards
::SOLO_KNEE <- 20.0
::SOLO_HEAD <- 60.0
::SOLO_HALF <- 13.0

// Squirrel's clock() (CPU seconds) when the game exposes it: path work is then sliced by time, not by count
::SoloClockFn <- ("clock" in getroottable()) ? getroottable()["clock"] : null
::SOLO_PATH_SLICE <- 0.003
::SOLO_NATIVE_PATH <- true
::SOLO_NATIVE_BYTE_BUDGET <- 900   // cmd1 goes over loopback netchan_t (4000B limit): pace below 1KB/tick
::SOLO_WP_TYPES <- ["walk", "jump", "drop", "leap", "leapjump", "portal", "portal_flight", "funnel", "gel", "walljump", "propulsion", "longjump"]
::SoloPathNativeId <- 0
::SoloPathMapHazards <- null
::SoloPathMapObstacles <- null
::SoloMapPathGuide <- null
::SoloMapPortalLanding <- null

::SoloPath <- {
	search = null     // active search state
	budget = 24       // max node expansions per tick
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
	local ez = SoloEntFloorZ(x, y, zTop, f != null ? f.z + 0.5 : zBottom, null)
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
		if (now < b.until && SoloFlat(p - b.pos).Length() < b.r &&
			(fabs(p.z - b.pos.z) < 96 || ("column" in b && p.z < b.pos.z))) return true   // a ledge mark: every floor below it
	return false
}

::SoloRefreshHazards <- function() {
	SoloPath.hazards = []
	local e = null
	while ((e = Entities.FindByClassname(e, "trigger_hurt")) != null) {
		// a door's own hurt (between the exit doors, on only while they are shut - the doors are obstacles then
		// anyway): it made the way to the exit tubes look blocked (mp_coop_fling_3 trigger_hurt_door; the map kills it
		// once a player walks past, so the bot got through only when the human had walked in)
		if (e.GetName().find("door") != null) continue
		local box = SoloEntWorldBox(e)
		SoloPath.hazards.append({ mins = box.mins, maxs = box.maxs })
	}
	if (::SoloPathMapHazards != null) ::SoloPathMapHazards(SoloPath.hazards)
	SoloRefreshPlateZones()
	SoloRefreshObstacles()
}

// Aerial faith plates' catapult triggers: a walking path keeps the body out of them (a move ping next to a plate
// walked or jumped across it and the plate threw the bot away - mp_coop_catapult_catch). Riding a plate is its own
// ping (catapult_ride: SoloBotOntoFaithPlate's last step is not path-searched). Kept apart from the trigger_hurt
// hazards: fling landings and the like may still come down on a plate.
::SoloPath.plates <- []   // [ {mins, maxs} ] catapult boxes with a faith plate in them, widened by the body
::SOLO_PLATE_PAD <- 18.0
::SoloRefreshPlateZones <- function() {
	SoloPath.plates = []
	local plates = [], e = null
	foreach (pl in SoloFaithPlates()) plates.append(pl.GetOrigin())
	if (plates.len() == 0) return
	e = null
	while ((e = Entities.FindByClassname(e, "trigger_catapult")) != null) {
		local box = SoloEntWorldBox(e), lo = box.mins, hi = box.maxs
		foreach (p in plates) {
			if (p.x < lo.x - 8 || p.x > hi.x + 8 || p.y < lo.y - 8 || p.y > hi.y + 8 || p.z < lo.z - 32 || p.z > hi.z) continue
			local pad = SOLO_PLATE_PAD
			SoloPath.plates.append({ mins = Vector(lo.x - pad, lo.y - pad, lo.z - 24), maxs = Vector(hi.x + pad, hi.y + pad, hi.z) })
			break
		}
	}
}
::SoloInPlateZone <- function(p) {
	foreach (h in SoloPath.plates)
		if (p.x > h.mins.x && p.x < h.maxs.x && p.y > h.mins.y && p.y < h.maxs.y && p.z > h.mins.z && p.z < h.maxs.z)
			return true
	return false
}
// Riding a faith plate as one step of a way, as a partner who sees the plate would (report 69, a Workshop map: the
// human on a ledge a plate beside the bot throws onto - the bot said it found no way). An edge from each spot beside a
// plate (where the bot steps on from, as SoloBotOntoFaithPlate does) to where its throw, or chain of throws, sets the
// body down (fling.nut SoloCatapultChainLanding: only catapults always on, a known floor, no hazard). The native search
// takes them as fixed jump edges (solo_path_jump, passed back by index), the script search in SoloPathPlateExpand.
// Per plate entity, kept for the map: the plates, their launch targets and the floors around them do not move.
::SOLO_PLATE_EDGE_COST <- 160.0
::SoloPlateEdgeCache <- {}
::SoloPlateEdgesOf <- function(pl) {
	if (pl in SoloPlateEdgeCache) return SoloPlateEdgeCache[pl]
	local out = [], o = pl.GetOrigin()
	local cat = SoloCatapultAtBody(o)
	local land = cat != null && cat.on ? SoloCatapultChainLanding(cat) : null
	// (a straight-up plate comes down on itself: the chain says null; one that drops the body right beside it is no way)
	if (land != null && SoloFlat(land - o).Length() >= 96 && !SoloInPlateZone(land)) {
		local plate = { ent = pl, pos = o, land = land }
		foreach (d in SOLO_DIRS) {
			foreach (dist in [72.0, 96.0, 120.0]) {
				local c = o + d * dist
				local f = SoloFindFloor(c.x, c.y, o.z + 24, o.z - 24)
				if (f == null || SoloInPlateZone(f) || SoloInHazard(f)) continue
				if (!SoloClearBetween(f, Vector(o.x, o.y, f.z), 0)) continue
				out.append({ tid = 9, launch = f, land = land, reach = SOLO_CELL * 1.5, plate = plate,
					cost = SOLO_PLATE_EDGE_COST + dist + SoloFlat(land - o).Length() * 0.5 })
				break
			}
		}
		SoloLog("faith plate " + pl + " " + SoloVecStr(o) + ": a way onto " + SoloVecStr(land) + " from " + out.len() + " side(s)")
	}
	SoloPlateEdgeCache[pl] <- out
	return out
}
::SoloPathPlateEdges <- function(s) {
	foreach (pl in SoloFaithPlates()) {
		foreach (j in SoloPlateEdgesOf(pl)) {
			if (!("jumps" in s)) s.jumps <- []
			s.jumps.append(j)
		}
	}
}
// script search: the same edges from a node near a plate's side spot
::SoloPathPlateExpand <- function(s, cur) {
	if (!("jumps" in s)) return
	foreach (j in s.jumps) {
		if (!("plate" in j)) continue
		if ((cur.pos - j.launch).Length() > j.reach || !SoloClearBetween(cur.pos, j.launch, 0)) continue
		SoloPathPush(s, cur, j.land, j.cost, "plate", j.plate, j.plate)
	}
}
// The waypoints of a plate ride: onto the plate's centre (the move's plate step: bot.nut), then the landing - the move
// rides the throw and goes on from there (SoloBotRideFling)
::SoloPlateWps <- function(plate) {
	return [{ pos = plate.pos, type = "walk", portal = null, plate = true },
		{ pos = plate.land, type = "walk", portal = null, plateLand = true }]
}
// a plain walk waypoint (smoothing and centring may move or drop it - not a plate ride's)
::SoloPlainWalkWp <- function(w) {
	return w.type == "walk" && !("plate" in w) && !("plateLand" in w)
}

// a walk / leap from a to b passing through a plate's trigger (sampled every 8u)
::SoloCrossesPlateZone <- function(a, b) {
	if (SoloPath.plates.len() == 0) return false
	// starting at a plate's edge (landed beside it, the pad reaches past the trigger): walking out is fine, back in is not
	local n = (SoloFlat(b - a).Length() / 8.0).tointeger() + 1, leaving = SoloInPlateZone(a)
	for (local i = 1; i <= n; i++) {
		local inside = SoloInPlateZone(a + (b - a) * (i.tofloat() / n))
		if (!inside) leaving = false
		else if (!leaving) return true
	}
	return false
}

// ---------------------------------------------------------------- dynamic obstacles
// TraceLine only sees world brushes: closed doors, props etc. are invisible to it. We track doors
// through their outputs and test them as oriented boxes (inflated by the player's half width).

::SoloPath.blocked <- []       // [ {pos, r, until} ] spots where the bot physically got stuck
::SoloPath.obstacles <- []     // [ {o, f, l, u, mins, maxs} ] oriented boxes
::SoloDoors <- {}              // door entity -> open?
::SoloProximityDoors <- {}     // map-specific door names that open as the bot approaches
::SOLO_DOOR_CLASSES <- ["prop_testchamber_door", "func_door", "func_door_rotating", "prop_door_rotating"]

// door-class entities that are not doors, per map. mp_coop_paint_conversion: "stair_ramp_door" is the func_door
// collision ramp under the exit stairs (the counterpart of mp_coop_tbeam_laser_1's move_stairs func_movelinear). It
// "closes" when the stairs rise, so its whole box became a shut-door obstacle over the stairs and the bot could not
// climb them. mp_coop_paint_rat_maze has the same stairs under the same name, so names in SOLO_DOOR_SKIP_ANY are left
// out on every map (no real door is called that).
// mp_coop_paint_crazy_box: exit_ramp_box_push_door (spawnflags 12: non-solid to players + passable) and
// fling_lift_box_push_door (4) are box pushers - when no player stands on the exit ramp / fling lift they open for 3s to
// shove a cube off it, then "close". Players walk through them, but their boxes became shut-door obstacles across the
// exit corridor and the bot waited in front of an open exit door. (VScript cannot read spawnflags, so by name.)
::SOLO_DOOR_SKIP_ANY <- ["stair_ramp_door"]
// Names containing these are left out on every map. mp_coop_teambts: the circuit breaker lever knobs
// ("lever_N-push_button_knob") are func_door_rotating. A shut knob became a shut-door obstacle on the wall under the
// lever, so a move ping below it came out partial and the bot said it would go on "once the door opens" - the lever.
::SOLO_DOOR_SKIP_PART <- ["push_button_knob"]
::SoloDoorSkipped <- function(n, skip) {
	foreach (s in skip) if (n == s) return true
	foreach (s in SOLO_DOOR_SKIP_PART) if (n.find(s) != null) return true
	return false
}
::SOLO_DOOR_SKIP <- {
	mp_coop_paint_crazy_box = ["exit_ramp_box_push_door", "fling_lift_box_push_door"]
}
// Doors the map opens itself on spawn (logic_auto OnMapSpawn -> relay -> Open, delay 0-2s), before SoloDoorsScan adds
// its OnOpen output: they were taken as shut forever. mp_coop_fan: the bot walked up to the open security door
// (door_open-...) and waited there for it to "open". Found by following every co-op BSP's OnMapSpawn outputs.
// A later Close still reaches SoloDoorShut.
::SOLO_DOOR_SPAWN_OPEN <- {
	mp_coop_fan = ["door_open-security_3_door_right", "door_open-security_3_door_left"]
	mp_coop_laser_tbeam = ["lift_1_door_ride", "lift_2_door_ride"]
	mp_coop_lobby_2 = ["track5-door_paint-security_3_door_right", "track5-door_paint-security_3_door_left"]
	mp_coop_lobby_3 = ["track5-door_paint-security_3_door_right", "track5-door_paint-security_3_door_left"]
	mp_coop_paint_bridge = ["airlock_1-door1-door_upper", "airlock_1-door1-door_lower"]
	mp_coop_paint_longjump_intro = ["airlock_1-door1-door_upper", "airlock_1-door1-door_lower"]
	mp_coop_paint_speed_fling = ["airlock1-door1-door_upper", "airlock1-door1-door_lower"]
	mp_coop_paint_walljumps = ["airlock_1-door1-door_upper", "airlock_1-door1-door_lower"]
	mp_coop_start = ["player_1_portalgun_door_pedistal_removal_lvl2", "player_2_portalgun_door_pedistal_removal_lvl2"]
	mp_coop_tbeam_redirect = ["door_01", "@exit_door"]
	mp_coop_tripleaxis = ["crusher_cover_door"]
	mp_coop_wall_5 = ["camera_door-security_3_door_right", "camera_door-security_3_door_left"]
}
::SoloDoorsScan <- function() {
	local spawnOpen = GetMapName() in SOLO_DOOR_SPAWN_OPEN ? SOLO_DOOR_SPAWN_OPEN[GetMapName()] : []
	local map = GetMapName(), skip = clone SOLO_DOOR_SKIP_ANY
	if (map in SOLO_DOOR_SKIP) foreach (s in SOLO_DOOR_SKIP[map]) skip.append(s)
	foreach (cls in SOLO_DOOR_CLASSES) {
		local e = null
		while ((e = Entities.FindByClassname(e, cls)) != null) {
			local n = e.GetName()
			if (SoloDoorSkipped(n, skip)) {
				if (e in SoloDoors) delete SoloDoors[e]   // (scanned before the skip existed: a script reload)
				continue
			}
			if (e in SoloDoors) continue
			local opened = false   // (no array.find in this Squirrel)
			foreach (s in spawnOpen) if (n == s) opened = true
			SoloDoors[e] <- opened   // doors start closed in test chambers, but for these
			if (SoloDoors[e]) SoloLog("door open at map spawn: " + e)
			foreach (o in ["OnOpen", "OnFullyOpen"])
				EntFireByHandle(e, "AddOutput", o + " !self:RunScriptCode:SoloDoorState(self):0:-1", 0, null, null)
			foreach (o in ["OnClose", "OnFullyClosed"])
				EntFireByHandle(e, "AddOutput", o + " !self:RunScriptCode:SoloDoorShut(self):0:-1", 0, null, null)
		}
	}
}
// SoloDoors[door] turns true on OnOpen - the door only STARTS moving then. A move waiting at a closed door must wait
// for it to finish (SoloDoorPassable): since path search moved into the plugin the re-plan is instant, and the bot
// walked into the still-sliding panels, was taken as blocked by a shut door and stopped.
// Both OnOpen and OnFullyOpen call SoloDoorState (outputs added once per map), so a second call while already open,
// on a later tick, is OnFullyOpen.
::SoloDoorOpenAt <- {}
::SoloDoorFull <- {}
::SOLO_DOOR_OPEN_WAIT <- 0.7   // no OnFullyOpen seen this long after OnOpen: take it as open anyway
::SoloDoorState <- function(door) {
	if (SoloDoorSkipped(door.GetName(), [])) return   // (outputs added before a skip existed: a script reload)
	if (!(door in SoloDoors) || !SoloDoors[door]) {
		SoloLog("door open: " + door)
		SoloDoorOpenAt[door] <- Time(); SoloDoorFull[door] <- false
	} else if (door in SoloDoorOpenAt && Time() > SoloDoorOpenAt[door] && !SoloDoorFull[door]) {
		SoloLog("door fully open: " + door)
		SoloDoorFull[door] <- true
	}
	SoloDoors[door] <- true
}
::SoloDoorShut <- function(door) {
	if (SoloDoorSkipped(door.GetName(), [])) return
	if (!(door in SoloDoors) || SoloDoors[door]) SoloLog("door shut: " + door)
	SoloDoors[door] <- false
	if (door in SoloDoorOpenAt) delete SoloDoorOpenAt[door]
	if (door in SoloDoorFull) delete SoloDoorFull[door]
}
// Open far enough to walk through: fully open, not just started moving
::SoloDoorPassable <- function(door) {
	if (!(door in SoloDoors) || !SoloDoors[door]) return false
	// test_chamber_door.mdl (polled): panels all the way out
	if (door.GetClassname() == "prop_dynamic") return !(door in SoloPropDoorLast) || SoloPropDoorLast[door] >= 30.0
	if (!(door in SoloDoorOpenAt)) return true   // opened before a script reload
	return SoloDoorFull[door] || Time() - SoloDoorOpenAt[door] > SOLO_DOOR_OPEN_WAIT
}

// Is a test_chamber_door.mdl prop open? Nothing tells the mod (a logic_relay plays its animation): read its two panels'
// bone followers, which slide sideways from the middle to 31.7u out in about a second (tests/dbg_lj_door_anim.nut).
// Shut, the bot walked into the panels and stopped at x=-972.8 every time (mp_coop_paint_longjump_intro: the door
// opens only after both levers and a step on the lower floor, and a ping sent right after met it still shut).
// A door already sliding open counts as open: it is clear long before the bot gets there.
::SoloPropDoorLast <- {}
::SoloPropDoorOpen <- function(door) {
	local o = door.GetOrigin(), l = door.GetLeftVector(), off = 999.0, e = null
	while ((e = Entities.FindByModel(e, door.GetModelName())) != null) {
		if (e.GetClassname() != "phys_bone_follower") continue
		local d = e.GetOrigin() - o
		if (d.z < 40 || SoloFlat(d).Length() > 64) continue   // the frame's root follower sits at the floor
		local a = fabs(SoloDot(d, l))
		if (a < off) off = a
	}
	if (off > 900) return true    // no panels found: do not block the way
	local last = door in SoloPropDoorLast ? SoloPropDoorLast[door] : off
	SoloPropDoorLast[door] <- off
	return off >= 30.0 || (off > 2.0 && off > last + 0.5)
}
// Poll those doors into SoloDoors (so the closed-door wait in bot.nut sees them open) and rebuild the obstacles when
// one changes: the straight-walk check before a move uses them without a search.
::SoloPropDoorPollAt <- 0.0
::SoloPropDoorPoll <- function(t) {
	if (t < SoloPropDoorPollAt) return
	SoloPropDoorPollAt = t + 0.2
	local e = null, changed = false
	while ((e = Entities.FindByModel(e, "models/props_underground/test_chamber_door.mdl")) != null) {
		if (e.GetClassname() != "prop_dynamic") continue
		local open = SoloPropDoorOpen(e)
		if (e in SoloDoors && SoloDoors[e] == open) continue
		if (open) SoloDoorState(e); else SoloDoorShut(e)
		changed = true
	}
	if (changed) SoloRefreshObstacles()
}
Solo.tickFns.append(SoloPropDoorPoll)

::SoloRefreshObstacles <- function() {
	SoloDoorsScan()
	SoloPath.obstacles = []
	SoloPath.obstGrid <- {}
	local boxes = []
	foreach (door, open in SoloDoors) {
		if (open || !door.IsValid() || door.GetName() in SoloProximityDoors) continue
		local cls = door.GetClassname()
		if (cls == "prop_dynamic" || cls == "prop_testchamber_door") continue   // own boxes below
		boxes.append({ o = door.GetOrigin(), f = door.GetForwardVector(), l = door.GetLeftVector(), u = door.GetUpVector(),
			mins = door.GetBoundingMins() - Vector(SOLO_HALF, SOLO_HALF, 0), maxs = door.GetBoundingMaxs() + Vector(SOLO_HALF, SOLO_HALF, 0),
			door = door })   // (door: left out by a doors-open search, SoloPathDoorsOpenNext)
	}
	// a light bridge standing on edge is a wall (mp_coop_turret_walls: the path went straight through one and the bot
	// stuck against it). Its box is world-aligned around its origin (entfloor.nut).
	local e = null
	while ((e = Entities.FindByClassname(e, "projected_wall_entity")) != null) {
		local u = e.GetUpVector()
		if (fabs(u.z) >= 0.65) continue   // lying flat: a floor
		boxes.append({ o = e.GetOrigin(), f = Vector(1, 0, 0), l = Vector(0, 1, 0), u = Vector(0, 0, 1),
			mins = e.GetBoundingMins() - Vector(SOLO_HALF, SOLO_HALF, 8), maxs = e.GetBoundingMaxs() + Vector(SOLO_HALF, SOLO_HALF, 8) })
	}
	// The old chamber door prop (props_underground/test_chamber_door.mdl, eight paint maps) has its frame in the model,
	// invisible to TraceLine: posts at 42..48u either side of the middle, 10u thick, 138u high (read from its .phy).
	// The world hole around it is wider, so centring left the path in the middle but smoothing then cut diagonally
	// through the doorway and the bot caught on a post (mp_coop_paint_longjump_intro, chamber_exit_a).
	// Inflated by the body width plus a 10u margin: with the body only just clear (centre 26u off the middle) the bot
	// still caught on the post's corner and stopped dead in front of it.
	// (the prop's phys_bone_followers carry the same model name but their own rotated axes: only the prop itself)
	while ((e = Entities.FindByModel(e, "models/props_underground/test_chamber_door.mdl")) != null) {
		if (e.GetClassname() != "prop_dynamic") continue
		local g = SOLO_HALF + 10.0
		foreach (side in [1.0, -1.0]) {
			local y0 = side > 0 ? 42.0 : -48.0, y1 = side > 0 ? 48.0 : -42.0
			boxes.append({ o = e.GetOrigin(), f = e.GetForwardVector(), l = e.GetLeftVector(), u = e.GetUpVector(),
				mins = Vector(-5.0 - g, y0 - g, 0), maxs = Vector(5.0 + g, y1 + g, 138.0) })
		}
		// shut: the whole doorway (panels 3u thick in the door plane)
		if (e in SoloDoors ? !SoloDoors[e] : !SoloPropDoorOpen(e))
			boxes.append({ o = e.GetOrigin(), f = e.GetForwardVector(), l = e.GetLeftVector(), u = e.GetUpVector(),
				mins = Vector(-3.0 - SOLO_HALF, -48.0, 0), maxs = Vector(3.0 + SOLO_HALF, 48.0, 138.0), door = e })
	}
	// prop_testchamber_door (portal_door_combined.mdl) frames its doorway the same way, invisible to TraceLine. Its .phy
	// frame is an arch: posts at 51.6..64u either side of the middle up to 65u, then narrowing to 43.9u at 62..83u (a
	// standing body's head height) and further above, 18.4u thick either way. A wide world hole let the path pass 31.6u
	// off the middle and the bot's head caught on the arch (mp_coop_lobby_3, track6-prop_door_hall).
	while ((e = Entities.FindByClassname(e, "prop_testchamber_door")) != null) {
		local g = SOLO_HALF + 10.0
		foreach (side in [1.0, -1.0]) {
			local y0 = side > 0 ? 43.9 : -64.0, y1 = side > 0 ? 64.0 : -43.9
			boxes.append({ o = e.GetOrigin(), f = e.GetForwardVector(), l = e.GetLeftVector(), u = e.GetUpVector(),
				mins = Vector(-18.4 - g, y0 - g, 0), maxs = Vector(18.4 + g, y1 + g, 110.0) })
		}
		// shut: the doorway, as thick as the frame. Its bounding box is no use: -64..64 along the door's front axis
		// (the bone followers' frame, read in the game) and 18.4u below the floor, so grown by the body it reached 77u
		// out in front and down onto the floor there - mp_coop_paint_conversion's top stair step lies 16..77u in front
		// of the exit door, and a move ping there (the human stood on it) ended PARTIAL one step short.
		if (e in SoloDoors && !SoloDoors[e] && !(e.GetName() in SoloProximityDoors))
			boxes.append({ o = e.GetOrigin(), f = e.GetForwardVector(), l = e.GetLeftVector(), u = e.GetUpVector(),
				mins = Vector(-18.4 - SOLO_HALF, -64.0, 0), maxs = Vector(18.4 + SOLO_HALF, 64.0, 115.5), door = e })
	}
	// Pedestal buttons (prop_button / prop_under_button) are props, invisible to TraceLine: a path from the press spot
	// went straight over the pedestal and the bot caught on it and had to jump (mp_coop_start, the tall button before
	// the exit). A column 10u either side of the origin, 64u high (the button head sits 64u up), grown by the body
	// width: 23u stays inside the 36u press spot (SoloSpotNear), so the walk to the button still ends outside it.
	foreach (cls in SOLO_PEDESTAL_CLASSES) {
		while ((e = Entities.FindByClassname(e, cls)) != null) {
			local g = 10.0 + SOLO_HALF
			boxes.append({ o = e.GetOrigin(), f = Vector(1, 0, 0), l = Vector(0, 1, 0), u = Vector(0, 0, 1),
				mins = Vector(-g, -g, 0), maxs = Vector(g, g, 64.0) })
		}
	}
	if (GetMapName() == "mp_coop_tbeam_maze") {
		// The exit hall's player clips are invisible to TraceLine. Include player width and extend the
		// boxes to the door frame so the bot lines up with the opening while it is still on the stairs.
		foreach (x in [[-2481, -2421], [-2380, -2320]]) {
			boxes.append({ o = Vector(0, 0, 0), f = Vector(1, 0, 0), l = Vector(0, 1, 0), u = Vector(0, 0, 1),
				mins = Vector(x[0], -3418, -608), maxs = Vector(x[1], -3194, 160) })
		}
	}
	if (::SoloPathMapObstacles != null) ::SoloPathMapObstacles(boxes)
	foreach (b in boxes) {
		// world bounds of the oriented box, for the grid and a cheap first test
		local lo = Vector(999999, 999999, 999999), hi = Vector(-999999, -999999, -999999)
		foreach (cx in [b.mins.x, b.maxs.x]) foreach (cy in [b.mins.y, b.maxs.y]) foreach (cz in [b.mins.z, b.maxs.z]) {
			local p = b.o + b.f * cx + b.l * cy + b.u * cz
			if (p.x < lo.x) lo.x = p.x; if (p.y < lo.y) lo.y = p.y; if (p.z < lo.z) lo.z = p.z
			if (p.x > hi.x) hi.x = p.x; if (p.y > hi.y) hi.y = p.y; if (p.z > hi.z) hi.z = p.z
		}
		b.lo <- lo; b.hi <- hi
		SoloPath.obstacles.append(b)
		for (local ix = floor(lo.x / SOLO_EF_CELL).tointeger(); ix <= floor(hi.x / SOLO_EF_CELL).tointeger(); ix++)
			for (local iy = floor(lo.y / SOLO_EF_CELL).tointeger(); iy <= floor(hi.y / SOLO_EF_CELL).tointeger(); iy++) {
				local key = ix + " " + iy
				if (!(key in SoloPath.obstGrid)) SoloPath.obstGrid[key] <- []
				SoloPath.obstGrid[key].append(b)
			}
	}
}

// (maps have dozens of doors / rotating panels: only the boxes in the point's grid cell are tested)
::SoloInObstacle <- function(p) {
	if (!("obstGrid" in SoloPath)) return false
	local key = floor(p.x / SOLO_EF_CELL).tointeger() + " " + floor(p.y / SOLO_EF_CELL).tointeger()
	if (!(key in SoloPath.obstGrid)) return false
	local doorsOpen = SoloPath.search != null && "doorsOpen" in SoloPath.search
	foreach (b in SoloPath.obstGrid[key]) {
		if (doorsOpen && "door" in b) continue
		if (p.x < b.lo.x || p.x > b.hi.x || p.y < b.lo.y || p.y > b.hi.y || p.z < b.lo.z || p.z > b.hi.z) continue
		local d = p - b.o
		local x = SoloDot(d, b.f), y = SoloDot(d, b.l), z = SoloDot(d, b.u)
		if (x > b.mins.x && x < b.maxs.x && y > b.mins.y && y < b.maxs.y && z > b.mins.z && z < b.maxs.z) return true
	}
	return false
}

// Does the segment a->b (sampled every 8u) cross an obstacle box?
::SoloSegmentBlocked <- function(a, b) {
	if (SoloPath.obstacles.len() == 0) return false
	// quick reject: no obstacle bounds overlap the segment's bounds
	local lx = a.x < b.x ? a.x : b.x, hx = a.x < b.x ? b.x : a.x, ly = a.y < b.y ? a.y : b.y, hy = a.y < b.y ? b.y : a.y
	local lz = a.z < b.z ? a.z : b.z, hz = a.z < b.z ? b.z : a.z, any = false
	for (local ix = floor(lx / SOLO_EF_CELL).tointeger(); ix <= floor(hx / SOLO_EF_CELL).tointeger() && !any; ix++)
		for (local iy = floor(ly / SOLO_EF_CELL).tointeger(); iy <= floor(hy / SOLO_EF_CELL).tointeger() && !any; iy++) {
			local key = ix + " " + iy
			if (!(key in SoloPath.obstGrid)) continue
			foreach (o in SoloPath.obstGrid[key])
				if (!(hx < o.lo.x || lx > o.hi.x || hy < o.lo.y || ly > o.hi.y || hz < o.lo.z || lz > o.hi.z)) { any = true; break }
		}
	if (!any) return false
	local n = ((b - a).Length() / 8.0).tointeger() + 1, len = (b - a).Length(), leaving = true
	for (local i = 0; i <= n; i++) {
		local p = a + (b - a) * (i.tofloat() / n)
		if (!SoloInObstacle(p)) { leaving = false; continue }
		// starting in a box's margin (stopped against a door frame): stepping out of it within 12u is allowed, or
		// every way out looks blocked; going deeper in is not (a closed door stays shut)
		if (leaving && len * i / n <= 12.0) continue
		return true
	}
	return false
}

// A goal inside an obstacle box can never be reached: the last step into it is always blocked. The boxes are grown by
// the body width plus a margin, so a human standing right beside a door frame stands in one (mp_coop_lobby_3: the
// human stood 34u in front of track1-prop_door_hall, 34u off its middle, inside the arch post's box; every follow
// search ended PARTIAL 16u short and the bot gave up). Move such a goal out through the nearest side of the box, onto
// floor with no wall between. Shut door boxes stay: the doors-open search handles them.
::SOLO_GOAL_PUSH_MAX <- 48.0
::SoloGoalOutOfObstacle <- function(goal) {
	if (!("obstGrid" in SoloPath)) return goal
	for (local pass = 0; pass < 2; pass++) {
		local key = floor(goal.x / SOLO_EF_CELL).tointeger() + " " + floor(goal.y / SOLO_EF_CELL).tointeger()
		if (!(key in SoloPath.obstGrid)) return goal
		local box = null, lx = 0.0, ly = 0.0
		foreach (b in SoloPath.obstGrid[key]) {
			if ("door" in b) continue
			local d = goal - b.o
			local x = SoloDot(d, b.f), y = SoloDot(d, b.l), z = SoloDot(d, b.u)
			if (x > b.mins.x && x < b.maxs.x && y > b.mins.y && y < b.maxs.y && z > b.mins.z && z < b.maxs.z) {
				box = b; lx = x; ly = y; break
			}
		}
		if (box == null) return goal
		// the four sides, nearest first
		local sides = [
			{ d = lx - box.mins.x, v = box.f * -(lx - box.mins.x + 1.0) },
			{ d = box.maxs.x - lx, v = box.f * (box.maxs.x - lx + 1.0) },
			{ d = ly - box.mins.y, v = box.l * -(ly - box.mins.y + 1.0) },
			{ d = box.maxs.y - ly, v = box.l * (box.maxs.y - ly + 1.0) }]
		sides.sort(function(a, b) { return a.d < b.d ? -1 : (a.d > b.d ? 1 : 0) })
		local moved = null
		foreach (s in sides) {
			if (s.d + 1.0 > SOLO_GOAL_PUSH_MAX) break
			local c = goal + SoloFlat(s.v)
			local f = SoloFindFloor(c.x, c.y, goal.z + SOLO_STEP_UP, goal.z - SOLO_STEP_UP)
			if (f == null) continue
			local k0 = goal + Vector(0, 0, SOLO_KNEE), k1 = Vector(f.x, f.y, goal.z + SOLO_KNEE)
			if (SoloTrace(k0, k1, SoloIgnore()).hit) continue
			moved = f
			break
		}
		if (moved == null) return goal
		SoloLog("path goal " + SoloVecStr(goal) + " is inside an obstacle box: moved out to " + SoloVecStr(moved))
		goal = moved
	}
	return goal
}

// Remember that the bot could not get past `pos` (unknown obstacle) for a while
::SoloMarkBlocked <- function(pos) {
	// wide enough to cover a doorway: re-planning must not just side-step into the same closed door
	SoloPath.blocked.append({ pos = pos, r = 40.0, until = Time() + 20.0 })
	if (SoloPath.blocked.len() > 16) SoloPath.blocked.remove(0)
}
// A ledge edge the bot could not get off: also blocks every floor below it (the landing of that drop)
::SoloMarkBlockedLedge <- function(pos) {
	SoloMarkBlocked(pos)
	SoloPath.blocked[SoloPath.blocked.len() - 1].column <- true
}

// Can a player body move horizontally from floor point a to floor point b (one straight segment)?
::SoloClearBetween <- function(a, b, lift) { return SoloClearBetweenW(a, b, lift, SOLO_HALF) }

// Same with a chosen half-width. `half` above SOLO_HALF also checks the sides at head height and halfway out,
// so a long straight segment keeps the whole body (16u half-width) plus a margin off walls and corners.
::SoloClearBetweenW <- function(a, b, lift, half) {
	local d = SoloFlat(b - a)
	if (d.Length() < 0.1) return true
	local sn = SoloNorm(Vector(-d.y, d.x, 0))
	local zk = a.z + (lift > SOLO_KNEE ? lift : SOLO_KNEE)
	local zh = a.z + SOLO_HEAD
	local b2 = Vector(b.x, b.y, 0)
	foreach (z in [zk, zh]) {
		if (SoloTrace(Vector(a.x, a.y, z), Vector(b2.x, b2.y, z), SoloIgnore()).hit) return false
		if (SoloSegmentBlocked(Vector(a.x, a.y, z), Vector(b2.x, b2.y, z))) return false
		if (SoloSegmentInEntSolid(Vector(a.x, a.y, z), Vector(b2.x, b2.y, z), SOLO_HALF - 2)) return false
	}
	local wide = half > SOLO_HALF
	local offs = wide ? [half, -half, half * 0.5, -half * 0.5] : [half, -half]
	local zs = wide ? [zk, zh] : [zk]
	// wide side rays skip the ends (the end points themselves already passed the normal check): a destination
	// next to a wall it is walked straight at must not fail
	local trim = Vector(0, 0, 0)
	if (wide) { local dl = d.Length(), tl = dl / 3.0; trim = SoloNorm(d) * (tl < 16.0 ? tl : 16.0) }
	foreach (k in offs) {
		local s = sn * k
		local p0 = Vector(a.x + s.x + trim.x, a.y + s.y + trim.y, 0), p1 = Vector(b.x + s.x - trim.x, b.y + s.y - trim.y, 0)
		foreach (z in zs)
			if (SoloTrace(Vector(p0.x, p0.y, z), Vector(p1.x, p1.y, z), SoloIgnore()).hit) return false
	}
	// the wide check keeps the same margin off entity walls and player clips (railings), ends trimmed the same way.
	// Sampled directly: SoloSegmentInEntSolid drops the margin when the start is already inside it, and a segment
	// from a node 21u off a railing then ran along it unchecked (mp_coop_bridge_catch)
	if (wide && trim.Length() > 0.1 && SoloEntSolids.list.len() > 0) {
		local p0 = Vector(a.x + trim.x, a.y + trim.y, zk), p1 = Vector(b.x - trim.x, b.y - trim.y, zk)
		local n = ((p1 - p0).Length() / 8.0).tointeger() + 1
		for (local i = 0; i <= n; i++) if (SoloInEntSolid(p0 + (p1 - p0) * (i.tofloat() / n), half - 2.0)) return false
	}
	return true
}

// Straight walk from a to b with continuous floor (no holes / steps above STEP_UP)?
::SoloWalkable <- function(a, b) { return SoloWalkableW(a, b, SOLO_HALF) }
// Wide version for path smoothing / direct moves: the merged straight segment must keep the body off corners
::SOLO_WIDE_HALF <- 21.0
::SoloWalkableWide <- function(a, b) { return SoloWalkableW(a, b, SOLO_WIDE_HALF) }
// Path smoothing keeps a wider margin still: a merged segment ran 19-21u off a railing / wall and the turns at its
// ends clipped the corner (body half-width 16; mp_coop_bridge_catch)
::SOLO_SMOOTH_HALF <- 26.0
::SoloWalkableW <- function(a, b, half) {
	local d = SoloFlat(b - a), len = d.Length()
	if (!SoloClearBetweenW(a, b, 0, half)) return false
	if (SoloCrossesPlateZone(a, b)) return false
	local n = (len / 16.0).tointeger()
	local prevZ = a.z
	// open floor portals are holes here too - also for the straight-line checks made outside a search (a direct walk
	// across one dropped the bot in: tests/hop_measure)
	local holes = SoloPath.search != null && "holes" in SoloPath.search ? SoloPath.search.holes : SoloFloorPortalHoles()
	for (local i = 1; i <= n; i++) {
		local p = a + (b - a) * (i.tofloat() / (n + 1))
		local f = SoloFindFloor(p.x, p.y, prevZ + SOLO_STEP_UP + 2, prevZ - SOLO_STEP_UP - 2)
		if (f == null || SoloInHazard(f)) return false
		if (holes.len() > 0 && SoloInFloorHole(holes, f)) return false
		prevZ = f.z
	}
	return fabs(b.z - prevZ) <= SOLO_STEP_UP + 2
}

// ---------------------------------------------------------------- portal edges

// A portal on a wall leaning back (normal a bit up): the wall's foot reaches out in front of the portal, so a floor probe
// close to it lands on the wall's own face, or on floor too near the foot for the body. True for such a spot.
::SOLO_LEAN_ENTRY_DISTS <- [24.0, 40.0, 56.0, 72.0, 88.0]
::SoloLeanWallInWay <- function(po, np, f) {
	if (np.z <= 0.05) return false
	local flat = SoloFlat(np), nf = flat.Length()
	return SoloDot(SoloFlat(f - po), flat * (1.0 / nf)) < (po.z - f.z) * np.z / nf + SOLO_HALF - 2.0
}

// The bot already standing right at a wall portal's mouth, on something the floor probes do not see as floor
// (mp_coop_separation_1: out of the slanted panel portal it stood on the panel's thin bottom lip, 270u over the pit -
// no floor in front, so the pair was left out and the bot never stepped back in). Its own spot is the way in.
::SoloBotAtWallPortal <- function(po, np, maxRise) {
	if (!Solo.ready || Solo.bot == null || !Solo.bot.IsValid() || !SoloOnGround(Solo.bot)) return null
	local o = Solo.bot.GetOrigin(), n = SoloNorm(SoloFlat(np)), side = Vector(-n.y, n.x, 0)
	local d = SoloFlat(o - po), gap = SoloDot(d, n), rise = po.z - o.z
	if (gap < 0.0 || gap > 64.0 || fabs(SoloDot(d, side)) > 24.0 || rise <= 0.0 || rise >= maxRise) return null
	return o
}

// A wall portal hanging past the end of a walkway has no floor straight in front of it (mp_coop_paint_longjump_intro:
// the human's portal on the wall beside the broken catwalk's end - the pair was left out and the bot climbed over the
// debris instead). Take a floor spot off to the side whose straight walk to SoloBotPortalStep's aim (48u behind the
// portal centre) still crosses the opening with the body inside it (crossing within 18u of the centre line).
::SoloWallPortalSideEntry <- function(po, np, maxRise) {
	local n = SoloNorm(SoloFlat(np)), side = Vector(-n.y, n.x, 0)
	local mouth = po + n * 8.0
	foreach (dist in [24.0, 40.0, 56.0, 72.0])
		foreach (s in [8.0, -8.0, 16.0, -16.0, 24.0, -24.0, 32.0, -32.0, 40.0, -40.0]) {
			if (fabs(s) * 48.0 / (dist + 48.0) > 18.0) continue
			local c = po + n * dist + side * s
			local f = SoloFindFloor(c.x, c.y, po.z + 8, po.z - 160)
			if (f == null || po.z - f.z >= maxRise) continue
			if (!SoloClearBetween(f, Vector(mouth.x, mouth.y, f.z), 0)) continue
			return f
		}
	return null
}

// The same walkway's end seen from the exit side (report 39, mp_coop_paint_longjump_intro: the human's portal on the
// wall past the catwalk's end, 8u beyond its edge - straight out in front was nothing, the pair was left out and the
// bot said there was no way). The body coming out is 32u wide and steers in the air toward the next waypoint, so a
// floor spot a little off to the side of the axis is still landed on.
::SoloWallExitSideLanding <- function(q) {
	local qo = q.GetOrigin(), n = SoloNorm(SoloFlat(q.GetForwardVector())), side = Vector(-n.y, n.x, 0)
	foreach (dist in [36.0, 24.0, 56.0])
		foreach (s in [8.0, -8.0, 16.0, -16.0, 24.0, -24.0]) {
			local c = qo + n * dist + side * s
			local f = SoloFindFloor(c.x, c.y, qo.z + 8, qo.z - SOLO_MAX_DROP)
			if (f == null || SoloInHazard(f)) continue
			local mouth = qo + n * 8.0
			if (!SoloClearBetween(Vector(mouth.x, mouth.y, f.z), f, 0)) continue
			SoloLog("portal " + q + ": no floor straight out in front - land beside it at " + SoloVecStr(f))
			return f
		}
	return null
}

// A light bridge ending at two overlapping portals continues from the actual linked exit
// (mp_coop_wall_2). The placement records can still say both pairs are open.
::SoloBridgeBlockedPortals <- function(pairs) {
	local blocked = {}, bridges = null
	foreach (p, q in pairs) {
		foreach (other, otherExit in pairs) {
			if (p == other || q == other || SoloPortal.info[p].group == SoloPortal.info[other].group) continue
			local po = p.GetOrigin(), pn = p.GetForwardVector()
			if ((other.GetOrigin() - po).Length() > 8 || pn.Dot(other.GetForwardVector()) < 0.99) continue
			if (bridges == null) {
				bridges = []
				local e = null
				while ((e = Entities.FindByClassname(e, "projected_wall_entity")) != null) {
					local face = SoloBridgeFace(e)
					if (face != null) bridges.append(face)
				}
			}
			foreach (incoming in bridges) {
				local end = incoming.c + incoming.ax * incoming.ex, offset = end - po
				if (incoming.ax.Dot(pn) > -0.99 || fabs(offset.Dot(pn)) > 4 || offset.Length() > 48) continue
				local winner = null
				foreach (exit in [q, otherExit]) {
					local en = exit.GetForwardVector()
					local start = exit.GetOrigin() - exit.GetLeftVector() * offset.Dot(p.GetLeftVector()) +
						exit.GetUpVector() * offset.Dot(p.GetUpVector())
					foreach (outgoing in bridges) {
						if (outgoing == incoming || outgoing.ax.Dot(en) < 0.99) continue
						if ((outgoing.c - outgoing.ax * outgoing.ex - start).Length() > 8) continue
						if (winner == null) winner = exit
						else if (winner != exit) winner = false
					}
				}
				if (winner == q) { blocked[other] <- true; blocked[otherExit] <- true }
			}
		}
	}
	return blocked
}

// Open, linked floor portals (facing up): holes a walking body drops into. [ { o, l, u } ]
::SoloFloorPortalHoles <- function() {
	local out = []
	foreach (p, k in SoloPortal.info) {
		if (!k.open || !p.IsValid() || p.GetForwardVector().z < 0.9) continue
		local q = SoloPortalOfGroup(k.group, 1 - k.idx)
		if (q == null || !q.IsValid() || !(q in SoloPortal.info) || !SoloPortal.info[q].open) continue
		out.append({ o = p.GetOrigin(), l = p.GetLeftVector(), u = p.GetUpVector() })
	}
	return out
}
// Is floor point f over one of those holes (the body's centre inside the opening, a little in from its rim)?
::SoloInFloorHole <- function(holes, f) {
	foreach (h in holes) {
		local d = f - h.o
		if (fabs(d.z) > 12) continue
		if (fabs(d.Dot(h.l)) < 28.0 && fabs(d.Dot(h.u)) < SOLO_PORTAL_HALF_H - 4.0) return true
	}
	return false
}
// Floor spots beside an up-facing exit portal that a body popping up out of it can be steered onto: just past each
// side and corner of the opening, at about its height (the pop is only ~30-40u high) or lower, with nothing in between.
::SoloUpPortalLandings <- function(q) {
	local qo = q.GetOrigin(), l = q.GetLeftVector(), u = q.GetUpVector(), out = []
	local holes = SoloFloorPortalHoles()
	foreach (o in [[56.0, 0.0], [-56.0, 0.0], [0.0, 80.0], [0.0, -80.0], [56.0, 80.0], [-56.0, 80.0], [56.0, -80.0], [-56.0, -80.0]]) {
		local c = qo + l * o[0] + u * o[1]
		local f = SoloFindFloor(c.x, c.y, qo.z + SOLO_STEP_UP, qo.z - SOLO_MAX_DROP)
		if (f == null || SoloInHazard(f) || SoloInFloorHole(holes, f)) continue
		if (!SoloClearBetween(Vector(qo.x, qo.y, qo.z), Vector(f.x, f.y, qo.z), 0)) continue
		out.append(f)
	}
	return out
}

// A wall exit on a thin panel over a drop (mp_coop_catapult_wall_intro, report 27: the human's portal on the panel
// above the light bridge - straight down in front of it is goo, but sliding down the panel's face and pushing back
// under it once the head is past its bottom edge lands on the bridge): a floor spot behind the portal's plane, under
// the panel, that the falling body reaches. The body pressed to the face has no speed toward it until clear, then
// moves at the air cap (~55u/s pressing straight) for the rest of the fall: the spot is where its far edge gets to.
// Crouched on the way down (SoloBotUnderTick): ducking in the air lifts the feet 18u and lowers the head 18u, so the
// head passes the edge sooner and the feet come down later.
::SoloWallExitUnderLanding <- function(q) {
	local qo = q.GetOrigin(), n = SoloNorm(SoloFlat(q.GetForwardVector())), side = Vector(-n.y, n.x, 0)
	local feet0 = qo.z - SOLO_PORTAL_HALF_H + 18.0, face = qo + n * 16.0
	foreach (b in [0.0, 16.0, -16.0]) {
		local c = qo - n * 24.0 + side * b
		local f = SoloFindFloor(c.x, c.y, feet0 - 8.0, qo.z - SOLO_MAX_DROP)
		if (f == null || SoloInHazard(f)) continue
		// the panel's bottom edge (straight up just behind the portal's plane, from that floor's height), and the height
		// the feet must fall to before the head passes under it. A wall down to the floor: the trace starts in it.
		local back = qo - n * 1.0 + side * b
		local up = SoloTrace(Vector(back.x, back.y, f.z + 2.0), Vector(back.x, back.y, qo.z), SoloIgnore())
		if (!up.hit) continue
		local clearZ = up.pos.z - 38.0   // (crouched: 36u tall)
		if (clearZ < f.z + 2.0) continue
		if (clearZ > feet0) clearZ = feet0
		// falling straight down the face to there, then across under the bottom edge
		local fx = face.x + side.x * b, fy = face.y + side.y * b
		if (SoloTrace(Vector(fx, fy, feet0 + 18.0), Vector(fx, fy, clearZ + 18.0), SoloIgnore()).hit) continue
		local vh = sqrt(2.0 * SOLO_GRAVITY * (feet0 - clearZ)), rest = clearZ - f.z
		local tl = (-vh + sqrt(vh * vh + 2.0 * SOLO_GRAVITY * rest)) / SOLO_GRAVITY
		local r = (tl - 0.03) * 55.0 - 16.0   // how far behind the plane the body's centre gets
		if (r < 0.0) continue
		local land = qo - n * (r + 12.0) + side * b   // its far edge, 4u in from the body's side
		local lf = SoloFindFloor(land.x, land.y, clearZ, f.z - SOLO_STEP_UP)
		if (lf == null || fabs(lf.z - f.z) > SOLO_STEP_UP || SoloInHazard(lf)) continue
		local a = Vector(fx, fy, clearZ + 2.0), e = Vector(lf.x, lf.y, clearZ + 2.0)
		if (SoloTrace(a, e, SoloIgnore()).hit || SoloTrace(a + Vector(0, 0, 32), e + Vector(0, 0, 32), SoloIgnore()).hit) continue
		SoloLog(format("portal %s: wall exit over a drop - land under its panel at %s (edge %.0f, %.0fu behind)",
			q.tostring(), SoloVecStr(lf), up.pos.z, r + 12.0))
		return lf
	}
	return null
}

// A floor portal with something walkable laid over its mouth - a grate a few units above it (report 57: a Workshop map's
// floor portal under a mesh grate; portals go through the grate, bodies do not, and the bot stood on the grate rubbing
// against it). Its middle is checked: the bot steps onto the middle and falls in.
::SoloFloorPortalCovered <- function(o) {
	local hi = o.z + SOLO_HEAD, lo = o.z + 1
	if (SoloTrace(Vector(o.x, o.y, hi), Vector(o.x, o.y, lo), SoloIgnore()).hit) return true
	return SoloEntFloorZ(o.x, o.y, hi, lo, null) != null
}

// Open portal pairs usable as shortcuts: [ { from, entry, exit } ]
::SoloPortalEdges <- function() {
	local out = [], pairs = {}
	foreach (p, k in SoloPortal.info) {
		if (!k.open || !p.IsValid()) continue
		local q = SoloPortalOfGroup(k.group, 1 - k.idx)
		if (q != null && q.IsValid() && SoloPortal.info[q].open) pairs[p] <- q
	}
	local blocked = SoloBridgeBlockedPortals(pairs)
	foreach (p, q in SoloLinkedPortalPairs()) pairs[p] <- q   // the map's own world portals (portals.nut)
	foreach (p, q in pairs) {
		if (p in blocked) {
			SoloLog("portal pair " + p + " -> " + q + " left out: light bridge uses an overlapping pair")
			continue
		}
		local np = p.GetForwardVector(), nq = q.GetForwardVector()
		local entry = null, exit = null, entryOnBridge = false
		local po = p.GetOrigin(), qo = q.GetOrigin()
		// a grate over a floor portal blocks the way both in and out: going in through the other portal, the game does
		// not put the body out under the grate and the bot pushed at that portal for good (report 58)
		local covered = (np.z > 0.5 && SoloFloorPortalCovered(po)) ? p : ((nq.z > 0.5 && SoloFloorPortalCovered(qo)) ? q : null)
		if (covered != null) {
			SoloLog("portal pair " + p + " -> " + q + " left out: something solid over the mouth of floor portal " + covered + " (a grate?)")
			continue
		}
		if (fabs(np.z) < 0.5) {   // wall portal: walk in from the floor in front of it
			// A bridge can stop short of the wall. Also try the approach used by SoloBotEnterPortal.
			foreach (dist in (np.z > 0.05 ? SOLO_LEAN_ENTRY_DISTS : [24.0, 40.0])) {
				local f = SoloFindFloor(po.x + np.x * dist, po.y + np.y * dist, po.z + 8, po.z - 160)
				if (f == null || po.z - f.z >= SOLO_PORTAL_ENTRY_RISE || SoloLeanWallInWay(po, np, f)) continue
				local onBridge = SoloEntFloorZ(f.x, f.y, f.z + 2, f.z - 2, "projected_wall_entity") != null
				if (entry == null || onBridge) { entry = f; entryOnBridge = onBridge }
				if (onBridge) break
			}
			if (entry == null) {
				entry = SoloWallPortalSideEntry(po, np, SOLO_PORTAL_ENTRY_RISE)
				if (entry != null) SoloLog("portal " + p + ": no floor straight in front - walk in from the side at " + SoloVecStr(entry))
			}
			if (entry == null) {
				entry = SoloBotAtWallPortal(po, np, SOLO_PORTAL_ENTRY_RISE)
				if (entry != null) SoloLog("portal " + p + ": no floor in front, but the bot stands at its mouth - walk in from " + SoloVecStr(entry))
			}
		} else if (np.z > 0.5) entry = po   // floor portal: step onto it and fall in
		// exits: a wall portal anywhere up a wall drops us onto whatever is below in front of it (no fall damage -
		// mp_coop_wall_block: a portal high on the far wall was searched only 160u down, found nothing and the pair
		// was left out); a slanted one facing up (a 45 degree panel) pushes us out forwards and up, landing ahead of it
		if (fabs(nq.z) < 0.5) {
			exit = SoloFindFloor(qo.x + nq.x * 36, qo.y + nq.y * 36, qo.z + 8, qo.z - SOLO_MAX_DROP)
			// straight down into goo or a pit: no exit that way (the edge led the search into the hazard, where it
			// stopped - report 27); try steering back under the panel the portal is on
			if (exit != null && SoloInHazard(exit)) exit = null
			if (exit == null && entry != null) exit = SoloWallExitSideLanding(q)
			if (exit == null && entry != null) exit = SoloWallExitUnderLanding(q)
		}
		else if (nq.z < -0.9) exit = SoloFindFloor(qo.x, qo.y, qo.z - 40, qo.z - SOLO_MAX_DROP)
		else if (nq.z < -0.5) {
			// slanted, facing down (a 45 degree ceiling panel): we come out forwards and down. Right under its middle the
			// panel itself is the "ceiling" over any floor - no headroom, no exit (mp_coop_wall_block: the light bridge
			// out of that portal, a ramp down to the ledge, was never used): land a bit ahead of it
			local h = SoloNorm(SoloFlat(nq))
			exit = SoloFindFloor(qo.x + h.x * 64, qo.y + h.y * 64, qo.z, qo.z - SOLO_MAX_DROP)
			if (exit == null) exit = SoloFindFloor(qo.x, qo.y, qo.z - 40, qo.z - SOLO_MAX_DROP)
		}
		else if (nq.z < 0.9) {
			local h = SoloNorm(SoloFlat(nq))
			exit = SoloFindFloor(qo.x + h.x * 64, qo.y + h.y * 64, qo.z + 48, qo.z - SOLO_MAX_DROP)
		}
		// exit facing straight up (floor portal): we pop up out of it and are steered sideways onto the floor beside it
		// (SoloBotHopTick). One edge per landing side, so the search picks the side the way goes on from
		// (mp_coop_paint_conversion: two floor portals across the pit by the disassembler - the pair was left out and
		// the bot walked down into the pit)
		local type = "portal"
		if (exit == null && entry != null && np.z > 0.9 && SoloMapPortalLanding != null) {
			exit = SoloMapPortalLanding(q)
			if (exit != null) type = "portal_flight"
		}
		// coming out into a catapult (a catch trigger around a slanted panel's mouth, handing the body on to a faith
		// plate: mp_coop_lobby_3) - thrown, not walked out of: the chain's landing (fling.nut)
		if (exit == null && entry != null) {
			exit = SoloPortalExitCatapultLanding(q)
			if (exit != null) type = "portal_flight"
		}
		if (exit == null && entry != null && nq.z > 0.9) {
			local lands = SoloUpPortalLandings(q)
			foreach (f in lands) out.append({ from = p, entry = entry, exit = f, type = "portal", entryOnBridge = entryOnBridge })
			if (lands.len() > 0) { SoloLog("portal pair " + p + " -> " + q + ": up-facing exit, " + lands.len() + " landing sides"); continue }
		}
		local laserPlans = null
		if (entry != null && exit != null && fabs(np.z) < 0.5 && fabs(nq.z) < 0.5 && ("SoloPortalLaserPlans" in getroottable())) {
			local plans = SoloPortalLaserPlans(p)
			if (plans.len() > 0) laserPlans = plans
		}
		if (laserPlans != null) {
			foreach (lp in laserPlans)
				out.append({ from = p, entry = lp.entry, exit = lp.exit, type = type, entryOnBridge = entryOnBridge, laserPlan = lp })
		} else if (entry != null && exit != null) {
			out.append({ from = p, entry = entry, exit = exit, type = type, entryOnBridge = entryOnBridge })
		}
		else SoloLog("portal pair " + p + " -> " + q + " left out: " + (entry == null ? "no floor to walk in from (normal " + SoloVecStr(np) + ")" : "") +
			(entry == null && exit == null ? ", " : "") + (exit == null ? "no floor to come out onto (normal " + SoloVecStr(nq) + ")" : ""))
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

::SOLO_PATH_PORTAL_COST <- 64.0

// Estimate from each entry through its portal to the goal, allowing other portals after the exit.
// With positive costs the shortest chain never repeats a portal, so one pass per edge is enough.
::SoloPathPortalCosts <- function(portals, goal) {
	foreach (e in portals) e.costToGoal <- SOLO_PATH_PORTAL_COST + (goal - e.exit).Length()
	for (local pass = 1; pass < portals.len(); pass++) {
		local changed = false
		foreach (e in portals) {
			foreach (next in portals) {
				local cost = SOLO_PATH_PORTAL_COST + (next.entry - e.exit).Length() + next.costToGoal
				if (cost < e.costToGoal) { e.costToGoal = cost; changed = true }
			}
		}
		if (!changed) break
	}
}

::SoloPathEstimate <- function(s, pos) {
	local estimate = (s.goal - pos).Length()
	if (s.guide != null && pos.z <= s.guide.pos.z + SOLO_JUMP_UP)
		estimate = (s.guide.pos - pos).Length() + s.guide.cost
	if ("descent" in s && fabs(pos.z - s.descent.lip.z) < 24)
		estimate = (s.descent.lip - pos).Length() + s.descent.cost
	// Straight-line distance alone can make a detour to a portal look longer than walking all the way.
	foreach (e in s.portals) {
		local viaPortal = (e.entry - pos).Length() + e.costToGoal
		if (viaPortal < estimate) estimate = viaPortal
	}
	return estimate
}

// Named entities the native search's engine trace passes through, per map: ones a body really walks through (the box
// pushers: non-solid to players) or must not stand on (mp_coop_start's sinking grate over goo: left out, it is goo).
// Not SOLO_ENTFLOOR_SKIP or SOLO_DOOR_SKIP: those say the script's computed floor / door handling is wrong for them,
// not that they are not solid. The exit stairs' treads are the robo_rampa panels and the collision ramp
// (collision_stairs, move_stairs, stair_ramp_door); left out of the trace, the native search fell through the
// stairs to the floor under them and the bot stopped at the bottom (mp_coop_tbeam_maze).
::SOLO_NATIVE_PASS <- {
	mp_coop_start = ["move_box_kill"]
	mp_coop_paint_crazy_box = ["exit_ramp_box_push_door", "exit_ramp_box_push_brush", "fling_lift_box_push_door"]
}
// Collect entity indices that the native MASK_PLAYERSOLID trace must ignore:
// players, open/proximity doors (their arch frames remain in obstacles), SOLO_NATIVE_PASS, cubes, portals.
// Filtered to the search region (except players) so large maps like the hub don't bloat the command stream.
::SoloPathNativeQueueSkips <- function(q, bx0, bx1, by0, by1, doorsOpen) {
	local seen = {}, list = []
	local inBox = function(e) : (bx0, bx1, by0, by1) {
		local o = e.GetOrigin()
		return o.x >= bx0 && o.x <= bx1 && o.y >= by0 && o.y <= by1
	}
	local add = function(e, always) : (seen, list, inBox) {
		if (e == null || !e.IsValid()) return
		if (!always && !inBox(e)) return
		local idx = e.entindex()
		if (idx <= 0 || idx in seen) return
		seen[idx] <- true
		list.append(idx)
	}
	if (Solo.ready) { add(Solo.human, true); add(Solo.bot, true) }
	foreach (door, open in SoloDoors) {
		if (!door.IsValid()) continue
		if (!open && !doorsOpen && !(door.GetName() in SoloProximityDoors)) continue
		if (!inBox(door)) continue
		add(door, true)
		// its panels collide through phys_bone_followers of the same model, not the door entity: skipping only the door
		// left a shut prop_testchamber_door's panels in the doors-open search (bot.nut SoloBotPartialDoor) and it found
		// no way either (mp_coop_fling_crushers transition_exit_doorway_2: panels 65u either side of the middle, 45u up).
		// The frame's root follower at the floor stays: its arch is solid either way.
		local mdl = door.GetModelName()
		if (mdl != null && mdl != "" && mdl.slice(0, 1) != "*") {
			local o = door.GetOrigin(), e = null
			while ((e = Entities.FindByModel(e, mdl)) != null) {
				if (e.GetClassname() != "phys_bone_follower") continue
				local d = e.GetOrigin() - o
				if (d.z >= 40 && SoloFlat(d).Length() <= 96) add(e, true)
			}
		}
	}
	local map = GetMapName(), skips = map in SOLO_NATIVE_PASS ? SOLO_NATIVE_PASS[map] : []
	foreach (n in skips) {
		local e = null
		while ((e = Entities.FindByName(e, n)) != null) add(e, false)
	}
	foreach (cls in ["prop_weighted_cube", "prop_monster_box", "prop_portal", "func_portal_bumper", "prop_exploding_futbol"]) {
		local e = null
		while ((e = Entities.FindByClassname(e, cls)) != null) add(e, false)
	}
	for (local i = 0; i < list.len(); i += 16) {
		local cmd = "cmd1 solo_path_skip"
		for (local j = i; j < list.len() && j < i + 16; j++) cmd += " " + list[j]
		q.append(cmd)
	}
}

::SoloPathNativePump <- function(s, t) {
	local nv = s.native
	local q = nv.queue
	local sentBytes = 0
	while (nv.qi < q.len()) {
		local cmd = q[nv.qi]
		local sz = cmd.len() + 20
		if (sentBytes > 0 && sentBytes + sz > SOLO_NATIVE_BYTE_BUDGET) return
		SoloServerCmd(cmd)
		sentBytes += sz
		nv.qi++
	}
	if (!nv.runSent) {
		nv.runSent = true
		nv.sent = t
		SoloServerCmd("cmd1 solo_path_run " + nv.id)
	}
}

::SoloPathNativeStart <- function(s, from) {
	::SoloPathNativeId += 1
	local id = ::SoloPathNativeId
	local q = []
	// 8: prefer walking over speed paint (every map with gel: official and Workshop alike)
	local flags = (("gel" in s) ? 9 : 0) | 2 | (("keepStartOnPartial" in s) ? 4 : 0)
	q.append(format("cmd1 solo_path_begin %d %.1f %.1f %.1f %.1f %.1f %.1f %d %d",
		id, from.x, from.y, from.z, s.goal.x, s.goal.y, s.goal.z, s.maxNodes, flags))
	// 2D region covering start, goal, guide, portals, and funnels (+800u margin) to avoid sending unrelated rooms
	local box = [
		from.x < s.goal.x ? from.x : s.goal.x, from.x > s.goal.x ? from.x : s.goal.x,
		from.y < s.goal.y ? from.y : s.goal.y, from.y > s.goal.y ? from.y : s.goal.y
	]
	local grow = function(p) : (box) {
		if (p.x < box[0]) box[0] = p.x; if (p.x > box[1]) box[1] = p.x
		if (p.y < box[2]) box[2] = p.y; if (p.y > box[3]) box[3] = p.y
	}
	if (s.guide != null) {
		grow(s.guide.pos)
		q.append(format("cmd1 solo_path_guide %.1f %.1f %.1f %.1f",
			s.guide.pos.x, s.guide.pos.y, s.guide.pos.z, s.guide.cost))
	}
	foreach (e in s.portals) { grow(e.entry); grow(e.exit) }
	foreach (fe in s.funnels) {
		foreach (sg in fe.chain) { grow(sg.s); grow(sg.s + sg.f * sg.len) }
		foreach (x in fe.exits) grow(x.F)
	}
	local bx0 = box[0] - 800.0, bx1 = box[1] + 800.0, by0 = box[2] - 800.0, by1 = box[3] + 800.0

	// fixed jumps the script checked (a painted wall jump): the native search takes them as one more kind of edge
	if ("jumps" in s) {
		foreach (i, j in s.jumps) {
			q.append(format("cmd1 solo_path_jump %d %d %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f", i, j.tid,
				j.launch.x, j.launch.y, j.launch.z, j.land.x, j.land.y, j.land.z, j.cost, j.reach))
		}
	}
	local doorsOpen = "doorsOpen" in s
	SoloPathNativeQueueSkips(q, bx0, bx1, by0, by1, doorsOpen)
	foreach (h in SoloPath.hazards) {
		if (h.maxs.x < bx0 || h.mins.x > bx1 || h.maxs.y < by0 || h.mins.y > by1) continue
		q.append(format("cmd1 solo_path_box 0 %.0f %.0f %.0f %.0f %.0f %.0f",
			h.mins.x, h.mins.y, h.mins.z, h.maxs.x, h.maxs.y, h.maxs.z))
	}
	foreach (p in SoloPath.plates) {
		if (p.maxs.x < bx0 || p.mins.x > bx1 || p.maxs.y < by0 || p.mins.y > by1) continue
		q.append(format("cmd1 solo_path_box 1 %.0f %.0f %.0f %.0f %.0f %.0f",
			p.mins.x, p.mins.y, p.mins.z, p.maxs.x, p.maxs.y, p.maxs.z))
	}
	local now = Time()
	foreach (b in SoloPath.blocked) {
		if (now >= b.until) continue
		if (b.pos.x + b.r < bx0 || b.pos.x - b.r > bx1 || b.pos.y + b.r < by0 || b.pos.y - b.r > by1) continue
		q.append(format("cmd1 solo_path_blocked %.0f %.0f %.0f %.0f %d",
			b.pos.x, b.pos.y, b.pos.z, b.r, ("column" in b) ? 1 : 0))
	}
	foreach (h in s.holes) {
		q.append(format("cmd1 solo_path_hole %.1f %.1f %.1f %.2f %.2f %.2f %.2f %.2f %.2f",
			h.o.x, h.o.y, h.o.z, h.l.x, h.l.y, h.l.z, h.u.x, h.u.y, h.u.z))
	}
	foreach (b in SoloPath.obstacles) {
		if (b.hi.x < bx0 || b.lo.x > bx1 || b.hi.y < by0 || b.lo.y > by1) continue
		if (doorsOpen && "door" in b) continue
		// World-aligned obstacle: compact 6-number AABB (saves ~70% netchan bytes)
		if (fabs(b.f.x - 1.0) < 0.001 && fabs(b.l.y - 1.0) < 0.001 && fabs(b.u.z - 1.0) < 0.001) {
			q.append(format("cmd1 solo_path_box 2 %.0f %.0f %.0f %.0f %.0f %.0f",
				b.lo.x, b.lo.y, b.lo.z, b.hi.x, b.hi.y, b.hi.z))
		} else {
			q.append(format("cmd1 solo_path_obst %.0f %.0f %.0f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.0f %.0f %.0f %.0f %.0f %.0f",
				b.o.x, b.o.y, b.o.z, b.f.x, b.f.y, b.f.z, b.l.x, b.l.y, b.l.z, b.u.x, b.u.y, b.u.z,
				b.mins.x, b.mins.y, b.mins.z, b.maxs.x, b.maxs.y, b.maxs.z))
		}
	}
	foreach (fc in SoloEntFloor.mapFaces) {
		if (fc.maxx < bx0 || fc.minx > bx1 || fc.maxy < by0 || fc.miny > by1) continue
		local cmd = format("cmd1 solo_path_mface %.3f %.3f %.3f", fc.n.x, fc.n.y, fc.n.z)
		if (fc.pts != null) {
			foreach (pt in fc.pts) cmd += format(" %.0f %.0f %.0f", pt.x, pt.y, pt.z)
		} else {
			local z = fc.c.z
			cmd += format(" %.0f %.0f %.0f %.0f %.0f %.0f %.0f %.0f %.0f %.0f %.0f %.0f",
				fc.minx, fc.miny, z, fc.maxx, fc.miny, z, fc.maxx, fc.maxy, z, fc.minx, fc.maxy, z)
		}
		q.append(cmd)
	}
	foreach (i, e in s.portals) {
		if (!e.from.IsValid()) continue
		local po = e.from.GetOrigin(), nf = e.from.GetForwardVector()
		q.append(format("cmd1 solo_path_portal %d %.1f %.1f %.1f %.1f %.1f %.1f %d %d %d %.1f %.1f %.1f %.2f %.2f %.2f",
			i, e.entry.x, e.entry.y, e.entry.z, e.exit.x, e.exit.y, e.exit.z,
			nf.z > 0.5 ? 1 : 0, ("entryOnBridge" in e && e.entryOnBridge) ? 1 : 0, e.type == "portal_flight" ? 1 : 0,
			po.x, po.y, po.z, nf.x, nf.y, nf.z))
	}
	s.funnelEdgeMap <- []
	local inFunnelCi = -1
	foreach (ci, fe in s.funnels) {
		if ("inFunnel" in s && fe.chain.len() > 0 && s.inFunnel.chain.len() > 0 && s.inFunnel.chain[0].ent == fe.chain[0].ent)
			inFunnelCi = ci
		foreach (sg in fe.chain) {
			local eidx = SoloEntAlive(sg.ent, "trigger_tractorbeam") ? sg.ent.entindex() : 0
			q.append(format("cmd1 solo_path_fseg %d %d %.1f %.1f %.1f %.3f %.3f %.3f %.1f",
				ci, eidx, sg.s.x, sg.s.y, sg.s.z, sg.f.x, sg.f.y, sg.f.z, sg.len))
		}
		foreach (x in fe.exits) {
			local ei = s.funnelEdgeMap.len()
			s.funnelEdgeMap.append({ funnel = true, chain = fe.chain, a1 = x.along, Q = x.Q })
			if ("down" in x) s.funnelEdgeMap[ei].down <- true   // straight down out of a level beam (funnel.nut)
			q.append(format("cmd1 solo_path_fexit %d %d %.0f %.1f %.1f %.1f %.0f",
				ci, ei, x.along, x.F.x, x.F.y, x.F.z, x.Q.z))
		}
		foreach (xf in fe.xfers) {
			foreach (x in xf.exits) {
				if (x.along < xf.toAlong + 16) continue
				local ei = s.funnelEdgeMap.len()
				s.funnelEdgeMap.append({ funnel = true, chain = fe.chain, a1 = xf.from, Q = x.Q,
					xfer = { funnel = true, chain = xf.chain, seg = xf.segObj, a1 = x.along, Q = x.Q, to = xf.to } })
				q.append(format("cmd1 solo_path_fxfer %d %d %.0f %.0f %.0f %.0f %.1f %.1f %.1f %.0f",
					ci, ei, xf.from, xf.toAlong, xf.d, x.along, x.F.x, x.F.y, x.F.z, x.Q.z))
			}
		}
	}
	if (inFunnelCi >= 0) {
		q.append(format("cmd1 solo_path_infunnel %d %.1f", inFunnelCi, s.inFunnel.along))
	}
	s.native <- { id = id, queue = q, qi = 0, runSent = false, sent = Time(), wps = [], reached = false, expanded = 0, ms = 0.0 }
	SoloPathNativePump(s, Time())
}

::SoloPathNativeBegin <- function(id, reached, expanded, ms) {
	local s = SoloPath.search
	if (s == null || !("native" in s) || s.native.id != id) return
	s.native.reached = reached != 0
	s.native.expanded = expanded
	s.native.ms = ms
	s.native.wps = []
}

::SoloPathNativeWps <- function(id, batch) {
	local s = SoloPath.search
	if (s == null || !("native" in s) || s.native.id != id) return
	foreach (item in batch) s.native.wps.append(item)
}

::SoloPathNativeEnd <- function(id) {
	local s = SoloPath.search
	if (s == null || !("native" in s) || s.native.id != id) return
	local nv = s.native
	// On gel maps, if native (walk/portal/funnel/bounce gel) couldn't reach the goal, fall back to script search
	// which also probes propulsion runways, impromptu longjumps, and propulsion portal flings.
	// (not when the move's last step can be taken from where the partial way ends - bot.nut SoloBotGoToThen's partialOk:
	// the script search costs seconds and here only ends at the same place - report 70/71)
	local pokEnd = false
	if (!nv.reached && ("gel" in s) && ("partialOk" in s) && nv.wps.len() > 0) {
		local r = nv.wps[nv.wps.len() - 1]
		pokEnd = s.partialOk(Vector(r[1], r[2], r[3])) != null
		if (pokEnd) SoloLog(format("path native: PARTIAL on gel map (%d nodes, %.1fms), but the move's last step can be taken from its end - no script gel search", nv.expanded, nv.ms))
	}
	if (!nv.reached && ("gel" in s) && !pokEnd) {
		SoloLog(format("path native: PARTIAL on gel map (%d nodes, %.1fms) - falling back to script gel search", nv.expanded, nv.ms))
		delete s.native
		return
	}
	local path = []
	foreach (raw in nv.wps) {
		local tid = raw[0]
		local tname = tid >= 0 && tid < SOLO_WP_TYPES.len() ? SOLO_WP_TYPES[tid] : "walk"
		local wp = { pos = Vector(raw[1], raw[2], raw[3]), type = tname, portal = null }
		if (tid == 5 || tid == 6) {
			local pidx = raw[4]
			if (pidx >= 0 && pidx < s.portals.len()) {
				local pe = s.portals[pidx]
				wp.portal = pe.from
				if ("laserPlan" in pe) {
					wp.laserPlan <- pe.laserPlan
					// Keep the walk waypoint before a laser portal on the safe side (do not snap onto the centre beam lane)
					if (path.len() > 0 && path[path.len() - 1].type == "walk") {
						path[path.len() - 1].pos = pe.laserPlan.entry
						if ("arrive" in path[path.len() - 1]) delete path[path.len() - 1].arrive
					}
				}
			}
			if (!("laserPlan" in wp) && raw.len() >= 7 && raw[5] != 0) wp.lane <- raw[6]
		} else if (tid == 7) {
			local fidx = raw[4]
			if ("funnelEdgeMap" in s && fidx >= 0 && fidx < s.funnelEdgeMap.len()) wp.portal = s.funnelEdgeMap[fidx]
			if (raw.len() > 5 && raw[5] != 0) wp.gelJump <- true   // in with a jump on repulsion gel (funnel.nut)
		} else if (tid == 8) {
			wp.gel <- { takeoff = Vector(raw[4], raw[5], raw[6]), delay = raw[7], fromBridge = raw[8] != 0,
				rebound = raw.len() > 9 && raw[9] != 0 }
		} else if (tid == 10) {
			wp.gel <- SoloPropulsionNativeRun(raw)
			if (wp.gel == null) wp.type = "walk"
		} else if (tid == 11) {
			wp.gel <- SoloLongjumpNativeRun(raw)
			if (wp.gel == null) wp.type = "walk"
		} else if (tid == 9) {
			local ji = raw[4]
			if ("jumps" in s && ji >= 0 && ji < s.jumps.len()) {
				// a faith plate ride (SoloPathPlateEdges): onto the plate, then its landing
				if ("plate" in s.jumps[ji]) { foreach (pw in SoloPlateWps(s.jumps[ji].plate)) path.append(pw); continue }
				wp.gel <- s.jumps[ji].route
			}
		} else if (raw.len() >= 5 && raw[4] > 0) {
			wp.arrive <- raw[4]
		}
		path.append(wp)
	}
	foreach (i, w in path) SoloLog(format("  wp %d %s %s", i, w.type, SoloVecStr(w.pos)) +
		((w.type == "portal" || w.type == "portal_flight") ? " via " + w.portal : "") + ("gelJump" in w ? " (in off the gel)" : ""))
	SoloLog(format("path %s (native): %d nodes expanded, %d waypoints, %.2fs (%.1fms cpu)",
		nv.reached ? "found" : "PARTIAL", nv.expanded, path.len(), Time() - s.t0, nv.ms))
	SoloPath.search = null
	s.done(nv.reached ? path : null, path)
}

::SoloPathDoorsOpenNext <- false
::SoloPathMaxNodesNext <- 0   // >0: the next search may expand this many nodes instead of SoloPath.maxNodes (follow.nut)
::SoloPathFunnelGoalNext <- null   // the next search ends on changing into this funnel segment entity (funnel.nut SoloBotRideFunnel)
// The next search is for the way to this portal, to walk into it: its own pair is no way there. In through the partner
// comes out of the pinged portal, and going into that one then only leads back out of the partner (report 86, mp_coop_fan:
// a floor portal below the ledge was pinged and the bot walked off to the partner up on the ledge instead of dropping
// down - the search's estimate counts the height of a drop, a portal's cost does not).
::SoloPathEnterPortalNext <- null
// The portals of that pair, as table keys
::SoloPathPairOf <- function(portal) {
	local pair = { [portal] = true }
	if (portal in SoloPortal.info) {
		local k = SoloPortal.info[portal], q = SoloPortalOfGroup(k.group, 1 - k.idx)
		if (q != null) pair[q] <- true
	}
	foreach (p, q in SoloLinkedPortalPairs()) if (p == portal || q == portal) { pair[p] <- true; pair[q] <- true }
	return pair
}
// With a goal waypoint callback, use `goal` to guide the search and finish at the first node that can make that move.
::SoloPathStart <- function(from, goal, done, goalWaypoint) {
	SoloPathCancel()
	SoloRefreshHazards()
	SoloEntFloorFresh()
	if (goalWaypoint == null) goal = SoloGoalOutOfObstacle(goal)
	local start = { key = SoloKey(from), pos = from, g = 0.0, f = (goal - from).Length(), prev = null, type = "walk", portal = null }
	SoloPath.search = {
		goal = goal, goalWaypoint = goalWaypoint, done = done, open = [start], best = { [start.key] = start }, closed = {},
		expanded = 0, portals = SoloPortalEdges(), nearest = start, t0 = Time(),
		cur = null, budget = SoloPath.budget, okTicks = 0, funnels = SoloFunnelEdges(),
		guide = goalWaypoint == null && ::SoloMapPathGuide != null ? ::SoloMapPathGuide(from, goal) : null
	}
	// a search that takes every closed door as open (bot.nut SoloBotPartialDoor: is a closed door what stops the way?)
	if (::SoloPathDoorsOpenNext) { SoloPath.search.doorsOpen <- true; ::SoloPathDoorsOpenNext = false }
	SoloPath.search.maxNodes <- ::SoloPathMaxNodesNext > 0 ? ::SoloPathMaxNodesNext : SoloPath.maxNodes
	::SoloPathMaxNodesNext = 0
	// a search for the way into a pinged funnel: changing into it from another beam ends it too (funnel.nut)
	if (::SoloPathFunnelGoalNext != null) { SoloPath.search.funnelGoal <- ::SoloPathFunnelGoalNext; ::SoloPathFunnelGoalNext = null }
	if (::SoloPathEnterPortalNext != null) {
		local pair = SoloPathPairOf(::SoloPathEnterPortalNext), keep = []
		::SoloPathEnterPortalNext = null
		foreach (e in SoloPath.search.portals) if (!(e.from in pair)) keep.append(e)
		if (keep.len() < SoloPath.search.portals.len())
			SoloLog("path: on the way into a portal - " + (SoloPath.search.portals.len() - keep.len()) + " edges through its own pair left out")
		SoloPath.search.portals = keep
		SoloPath.search.enterPair <- pair   // (fling.nut SoloPropFlingSearchNode)
	}
	SoloPathPortalCosts(SoloPath.search.portals, goal)
	SoloPath.search.holes <- SoloFloorPortalHoles()
	SoloPath.search.fsegs <- SoloFunnelSegs()
	SoloGelSearchInit(SoloPath.search)
	start.f = SoloPathEstimate(SoloPath.search, from)
	SoloPathPlateEdges(SoloPath.search)
	// starting inside an excursion funnel: the way out is along it (funnel.nut)
	local inf = Solo.ready ? SoloFunnelInside(Solo.bot) : null
	if (inf != null && (Solo.bot.GetOrigin() - from).Length() < 96) SoloPath.search.inFunnel <- inf
	local nx = 0
	foreach (fe in SoloPath.search.funnels) nx += fe.exits.len()
	SoloLog(format("path search %s -> %s (%d portal edges, %d funnels / %d exits%s)", SoloVecStr(from), SoloVecStr(goal),
		SoloPath.search.portals.len(), SoloPath.search.funnels.len(), nx, inf != null ? ", starting inside one" : ""))
	local s = SoloPath.search
	// (map named long jump lanes no longer keep the native search out: it finds long jumps itself, and the lanes stay
	// for the script search it falls back to)
	local specialGel = ("gel" in s) && (
		("rebound" in s.gel && s.gel.rebound != null) ||
		("descent" in s.gel && s.gel.descent != null))
	if (SOLO_NATIVE_PATH && goalWaypoint == null && !specialGel) {
		// a wall jump goes to the native search as an edge, but which side is painted is only known once the wall
		// probe answers (SoloPathTick -> SoloPathWallJumpEdge)
		if (("gel" in s) && "wallJump" in s.gel && s.gel.wallJump != null) s.nativeAfterGel <- true
		else SoloPathNativeStart(s, from)
	}
}

::SoloPathCancel <- function() {
	if (SoloPath.search != null && "native" in SoloPath.search) {
		SoloServerCmd("cmd1 solo_path_cancel " + SoloPath.search.native.id)
	}
	SoloPath.search = null
}

::SoloPathFinish <- function(s, node, reached, waypoint) {
	// unwind
	local raw = []
	for (local n = node; n != null; n = n.prev) raw.insert(0, n)
	local path = []
	foreach (n in raw) {
		local wp = { pos = n.pos, type = n.type, portal = n.portal }
		if (n.type == "plate") { foreach (pw in SoloPlateWps(n.gel)) path.append(pw); continue }   // (SoloPathPlateExpand)
		if ("gel" in n) wp.gel <- n.gel
		path.append(wp)
	}
	if (reached && !("funnelGoal" in node)) path.append(waypoint != null ? waypoint : { pos = s.goal, type = "walk", portal = null })
	// centring, then smoothing, spread over the next ticks (doing it all at once hit the script time limit)
	s.ce <- { path = path, i = 1, reached = reached }
}

// Keep to the middle of corridors and doorways: each plain walk point moves sideways toward the middle between the
// walls on its left and right (or 48u off a single wall). Shortest paths otherwise hug walls and door frames, and
// a frame with an invisible player clip then catches the bot.
::SOLO_CENTER_PROBE <- 96.0
::SoloPathCenterStep <- function(s) {
	local m = s.ce, path = m.path, budget = 6
	while (m.i < path.len() - 1) {
		if (budget-- <= 0) return false
		local i = m.i++
		local prev = path[i - 1], cur = path[i], next = path[i + 1]
		if (!SoloPlainWalkWp(cur) || !SoloPlainWalkWp(next) || prev.portal != null) continue
		local d = SoloNorm(SoloFlat(next.pos - prev.pos))
		if (d.Length() < 0.5) continue
		local n = Vector(-d.y, d.x, 0), base = cur.pos + Vector(0, 0, SOLO_KNEE)
		local tl = SoloTrace(base, base + n * SOLO_CENTER_PROBE, SoloIgnore())
		local tr = SoloTrace(base, base - n * SOLO_CENTER_PROBE, SoloIgnore())
		local dl = tl.frac * SOLO_CENTER_PROBE, dr = tr.frac * SOLO_CENTER_PROBE, shift = 0.0
		if (tl.hit && tr.hit) shift = (dl - dr) * 0.5
		else if (tl.hit && dl < 48) shift = -(48 - dl)
		else if (tr.hit && dr < 48) shift = 48 - dr
		if (shift > 48) shift = 48
		if (shift < -48) shift = -48
		if (fabs(shift) < 4) continue
		local c = cur.pos + n * shift
		local f = SoloFindFloor(c.x, c.y, cur.pos.z + SOLO_STEP_UP, cur.pos.z - SOLO_STEP_UP)
		if (f == null || fabs(f.z - cur.pos.z) > 12 || SoloInHazard(f)) continue
		if (!SoloClearBetween(prev.pos, f, 0) || !SoloClearBetween(f, next.pos, 0)) continue
		cur.pos = f
	}
	local lim = 0
	while (lim < path.len() - 1 && lim < 12 && SoloPlainWalkWp(path[lim + 1])) lim++
	s.sm <- { raw = path, out = [path[0]], i = 0, k = lim, reached = m.reached }
	delete s.ce
	return true
}

// One budgeted step of path smoothing (scans backwards from furthest walk candidate); true when finished
::SoloPathSmoothStep <- function(s) {
	local m = s.sm, path = m.raw, checks = 3
	while (m.i < path.len() - 1) {
		if (m.k >= m.i + 2) {
			if (checks-- <= 0) return false
			if (SoloWalkableW(path[m.i].pos, path[m.k].pos, SOLO_SMOOTH_HALF)) {
				m.out.append(path[m.k])
				m.i = m.k
				local lim = m.i, maxK = m.i + 12 < path.len() - 1 ? m.i + 12 : path.len() - 1
				while (lim < maxK && SoloPlainWalkWp(path[lim + 1])) lim++
				m.k = lim
				continue
			}
			m.k--
			continue
		}
		m.out.append(path[m.i + 1])
		m.i++
		local lim = m.i, maxK = m.i + 12 < path.len() - 1 ? m.i + 12 : path.len() - 1
		while (lim < maxK && SoloPlainWalkWp(path[lim + 1])) lim++
		m.k = lim
	}
	return true
}

// Walking into a wall portal at a slant from a grid node beside its centre line, the body crossed whatever framed the
// approach at an angle (mp_coop_teambts: the pillar portal is reached through a 70u gap in the walkway railing whose
// edge is only 3u past the body when centred on the portal - the slanted walk from the node 8u off-centre scraped it).
// Pick a lane straight out along the portal normal, inside the opening and clear for the body all the way to the
// mouth, and come in along it: the portal waypoint gets the lane offset (SoloBotPortalStep keeps to it) and the walk
// point before it moves onto the lane (or a lane point is added when that move is not walkable).
::SOLO_PORTAL_LANE_MAX <- 14.0   // half the portal width (32) - body half width (16) - 2
::SoloPortalLane <- function(portal, from) {
	local po = portal.GetOrigin(), n = SoloNorm(SoloFlat(portal.GetForwardVector())), side = Vector(-n.y, n.x, 0)
	local rel = SoloFlat(from - po), d = SoloDot(rel, n), cur = SoloDot(rel, side)
	if (d < 20.0 || d > 160.0) return null
	local c = cur > SOLO_PORTAL_LANE_MAX ? SOLO_PORTAL_LANE_MAX : (cur < -SOLO_PORTAL_LANE_MAX ? -SOLO_PORTAL_LANE_MAX : cur)
	local cands = []
	for (local s = -SOLO_PORTAL_LANE_MAX; s <= SOLO_PORTAL_LANE_MAX + 0.1; s += 2.0) cands.append(s)
	cands.sort(function(a, b) : (c) {
		local ka = fabs(a - c) * 0.5 + fabs(a), kb = fabs(b - c) * 0.5 + fabs(b)   // the middle first, then nearby
		return ka < kb ? -1 : (ka > kb ? 1 : 0)
	})
	foreach (s in cands) {
		local p = po + n * d + side * s
		local f = SoloFindFloor(p.x, p.y, from.z + SOLO_STEP_UP + 2, from.z - SOLO_STEP_UP - 2)
		if (f == null || SoloInHazard(f)) continue
		local mouth = po + n * 4.0 + side * s
		if (!SoloClearBetween(f, Vector(mouth.x, mouth.y, f.z), 0)) continue
		return { s = s, pos = f, off = fabs(s - cur) }
	}
	return null
}
::SoloPathPortalLanes <- function(path) {
	for (local i = 1; i < path.len(); i++) {
		local w = path[i], prev = path[i - 1]
		if (w.type != "portal" || w.portal == null || !w.portal.IsValid() || prev.type != "walk") continue
		if ("laserPlan" in w) continue
		if (fabs(w.portal.GetForwardVector().z) >= 0.5) continue
		local lane = SoloPortalLane(w.portal, prev.pos)
		if (lane == null) continue
		w.lane <- lane.s
		if (lane.off < 3.0) continue
		if (i >= 2 && path[i - 2].portal == null && path[i - 2].type == "walk" && SoloWalkable(path[i - 2].pos, lane.pos)) {
			SoloLog(format("portal lane: walk point %s -> %s (lane %.0f)", SoloVecStr(prev.pos), SoloVecStr(lane.pos), lane.s))
			prev.pos = lane.pos
			prev.arrive <- 6.0
		} else if (SoloWalkable(prev.pos, lane.pos)) {
			SoloLog(format("portal lane: added %s (lane %.0f)", SoloVecStr(lane.pos), lane.s))
			path.insert(i, { pos = lane.pos, type = "walk", portal = null, arrive = 6.0 })
			i++
		}
	}
	return path
}

::SoloPathTick <- function(t) {
	local s = SoloPath.search
	if (s == null) return
	if ("native" in s) {
		if (!s.native.runSent) {
			SoloPathNativePump(s, t)
			return
		}
		if (t - s.native.sent > 0.8) {
			SoloLog("path native: timed out, falling back to script search")
			delete s.native
		} else return
	}
	if ("ce" in s) { SoloPathCenterStep(s); return }
	if ("sm" in s) {
		if (!SoloPathSmoothStep(s)) return
		local path = SoloPathPortalLanes(s.sm.out), reached = s.sm.reached
		foreach (i, w in path) SoloLog(format("  wp %d %s %s", i, w.type, SoloVecStr(w.pos)) +
			((w.type == "portal" || w.type == "portal_flight") ? " via " + w.portal : ""))
		SoloLog(format("path %s: %d nodes expanded, %d waypoints, %.2fs", reached ? "found" : "PARTIAL", s.expanded, path.len(), Time() - s.t0))
		SoloPath.search = null
		s.done(reached ? path : null, path)
		return
	}
	if (!SoloGelSearchReady(s, t)) return
	if ("nativeAfterGel" in s) {
		delete s.nativeAfterGel
		SoloPathWallJumpEdge(s)
		SoloPathNativeStart(s, s.open[0].pos)
		return
	}
	// The script time limit (SQQuerySuspend) can kill this tick mid-expansion (maps with many entity floors make
	// every probe expensive). The node being expanded would then stay closed without its neighbours - a hole in
	// the search. Put it back and do less work per tick from now on.
	if (s.cur != null) {
		if (s.cur.key in s.closed) delete s.closed[s.cur.key]
		s.expanded--
		SoloHeapPush(s.open, s.cur)
		s.cur = null
		s.okTicks = 0
		if (s.budget > 1) { s.budget = s.budget / 2; SoloLog("path: tick cut short, budget now " + s.budget) }
	} else if (++s.okTicks >= 20 && s.budget < SoloPath.budget) { s.budget++; s.okTicks = 0 }
	local budget = s.budget, gelBudget = 2
	// keep each tick short (long script ticks stall the game's frame): stop after SOLO_PATH_SLICE seconds of CPU
	local c0 = SoloClockFn != null ? SoloClockFn() : 0.0
	while (budget-- > 0) {
		if (SoloClockFn != null && SoloClockFn() - c0 > SOLO_PATH_SLICE) break
		if (gelBudget > 0 && SoloGelExpandNext(s, t)) {
			gelBudget--
			if (s.gel.pending.len() > 0) return
			continue
		}
		if (SoloGelFlush(s, t, false)) return
		if (s.open.len() == 0 || s.expanded >= s.maxNodes) {
			if (("gel" in s) && s.gel.nodes.len() > 0) return
			if (!SoloGelFlush(s, t, true)) SoloPathFinish(s, s.nearest, false, null)
			return
		}
		local cur = SoloHeapPop(s.open)
		if (cur.key in s.closed) continue
		s.cur = cur
		s.closed[cur.key] <- true
		s.expanded++
		local hd = (s.goal - cur.pos).Length()
		if (!("keepStartOnPartial" in s) && hd < (s.goal - s.nearest.pos).Length()) s.nearest = cur
		// changed into the pinged funnel on the way (funnel.nut SoloPathFunnels): that is the goal itself
		if ("funnelGoal" in cur) { s.cur = null; SoloPathFinish(s, cur, true, null); return }
		if (s.goalWaypoint != null) {
			local waypoint = s.goalWaypoint(cur.pos)
			if (waypoint != null) { s.cur = null; SoloPathFinish(s, cur, true, waypoint); return }
		} else if (SoloFlat(s.goal - cur.pos).Length() < SOLO_CELL * 1.5 && fabs(s.goal.z - cur.pos.z) < SOLO_JUMP_UP
			&& SoloClearBetween(cur.pos, s.goal, s.goal.z - cur.pos.z)) { s.cur = null; SoloPathFinish(s, cur, true, null); return }
		SoloPathExpand(s, cur)
		SoloGelQueue(s, cur)
		s.cur = null
	}
	SoloGelFlush(s, t, true)
}

// Extra cost for a cell hugging a wall or corner (body half-width 16 + margin): the search then keeps to the
// middle of corridors and rounds corners wide instead of following the wall line the bot scrapes along.
::SOLO_WALL_CLEAR <- 32.0
::SoloWallCost <- function(s, key, pos) {
	if (!("wc" in s)) s.wc <- {}
	if (key in s.wc) return s.wc[key]
	local base = Vector(pos.x, pos.y, pos.z + SOLO_KNEE), c = 0.0
	local ents = SoloEntSolidNear(base, SOLO_WALL_CLEAR)
	foreach (d in SOLO_DIRS) {
		local tr = SoloTrace(base, base + d * SOLO_WALL_CLEAR, SoloIgnore())
		local frac = tr.hit ? tr.frac : 1.0
		// entity walls and world player clips (railings) are not seen by the trace: probe them along the same ray
		if (ents) {
			for (local k = 1; k <= 4 && k * 0.25 < frac; k++)
				if (SoloInEntSolid(base + d * (SOLO_WALL_CLEAR * k * 0.25), 0.0)) { frac = k * 0.25 - 0.125; break }
		}
		if (frac < 1.0) c += (1.0 - frac) * SOLO_WALL_CLEAR * 1.5
	}
	// an entity / player-clip corner sitting between the 8 probe rays (a railing's end) still counts when it is close
	// (body half-width 16: within 22 leaves under 6u, so the bot clips it while turning past)
	if (ents) {
		if (SoloInEntSolid(base, 22.0)) c += 40.0
		else if (SoloInEntSolid(base, 28.0)) c += 12.0
	}
	s.wc[key] <- c
	return c
}

// a body moving from a to b (floor points) would pass through an excursion funnel (body centre within its radius):
// it would be caught and carried off - only funnel edges may go there (mp_coop_tbeam_laser_1: a drop through a beam)
::SoloPathCrossesFunnel <- function(s, a, b, board) {
	if (!("fsegs" in s) || s.fsegs.len() == 0) return false
	for (local k = 0; k <= 4; k++) {
		local p = a + (b - a) * (k / 4.0) + Vector(0, 0, 36)
		foreach (sg in s.fsegs) {
			if (board != null && sg.ent == board) continue
			local al = SoloDot(p - sg.s, sg.f)
			if (al < 0 || al > sg.len) continue
			if ((p - (sg.s + sg.f * al)).Length() < SOLO_FUNNEL_R - 4) return true
		}
	}
	return false
}
::SoloPathPush <- function(s, cur, pos, cost, type, portal, gel) {
	if (SoloInHazard(pos)) return
	if (portal == null && gel == null && SoloPathCrossesFunnel(s, cur.pos, pos, null)) return
	if (portal == null && SoloCrossesPlateZone(cur.pos, pos)) return
	local key = SoloKey(pos)
	if (key in s.closed) return
	local g = cur.g + cost + SoloWallCost(s, key, pos)
	if (key in s.best && s.best[key].g <= g) return
	local n = { key = key, pos = pos, g = g, f = g + SoloPathEstimate(s, pos), prev = cur, type = type, portal = portal }
	if (gel != null) n.gel <- gel
	s.best[key] <- n
	SoloHeapPush(s.open, n)
}
// A node inside the pinged funnel (reached by changing into it from another beam): the search ends there, in the air.
::SoloPathPushFunnelGoal <- function(s, cur, pos, cost, w) {
	local key = "fg" + SoloKey(pos)
	if (key in s.closed) return
	local g = cur.g + cost
	if (key in s.best && s.best[key].g <= g) return
	local n = { key = key, pos = pos, g = g, f = g, prev = cur, type = "funnel", portal = w, funnelGoal = true }
	s.best[key] <- n
	SoloHeapPush(s.open, n)
}

// Gap crossing ("leap"): a landing 2-6 cells out in direction d, at most a step above p and well above whatever
// is in the gap (gapZ), reachable by walking off the edge (falling at walk speed) or, when the fall is too short
// to carry the bot across, by jumping off it.
::SoloLeapRange <- function(h) {   // flat distance covered from the edge while falling h (jump if that's farther)
	local walk = h > 0 ? SOLO_WALK_SPEED * sqrt(2.0 * h / SOLO_GRAVITY) : 0.0
	local vz = SOLO_JUMP_SPEED
	local hh = h < -SOLO_JUMP_UP ? -SOLO_JUMP_UP : h
	local tj = (vz + sqrt(vz * vz + 2.0 * SOLO_GRAVITY * hh)) / SOLO_GRAVITY
	local jump = SOLO_WALK_SPEED * tj
	return { walk = walk, jump = jump }
}
// (up to 6 cells: the jump range check below is what limits it - mp_coop_catapult_2: from the side of a light bridge
// to a floor ~100u across, a jump of about 150u, but the landing was searched only 4 cells (96u) out: "no path")
::SoloPathLeaps <- function(s, cur, d, len, gapZ) {
	local p = cur.pos
	for (local n = 2; n <= 6; n++) {
		local c = p + d * (len * n)
		local f = SoloFindFloor(c.x, c.y, p.z + SOLO_STEP_UP + 2, p.z - SOLO_MAX_DROP)
		if (f == null || f.z < gapZ + SOLO_JUMP_UP) continue
		local h = p.z - f.z
		local L = SoloFlat(f - p).Length()
		local r = SoloLeapRange(h)
		// the body (half-width 16) starts at the edge about one cell out, and needs ~16u of landing past the gap
		local needJump = r.walk * 0.8 < L - len * 0.5
		if (needJump && r.jump * 0.8 < L - len * 0.5) continue
		if (!SoloClearBetween(p, f, h < 0 ? -h + 4 : 0)) continue
		if (needJump && SoloTrace(Vector(p.x, p.y, p.z + SOLO_HEAD), Vector(c.x, c.y, p.z + SOLO_HEAD + 48), SoloIgnore()).hit) continue
		SoloPathPush(s, cur, f, L + 30.0 + (needJump ? 20.0 : 0.0), needJump ? "leapjump" : "leap", null, null)
		return
	}
}

// A drop is stepped off at the ledge's height: the player's whole box (32x32, axis-aligned) must fit there, over the
// landing column. The path's thin body checks missed a glass panel sticking out past the ledge edge right beside
// the drop cell (mp_coop_race_2 button ledges) - the bot was caught on it and only came down after a re-plan.
::SoloDropRoom <- function(p, f) {
	foreach (z in [p.z + SOLO_KNEE, p.z + SOLO_HEAD]) {
		local c = Vector(f.x, f.y, z)
		foreach (d in [Vector(18, 0, 0), Vector(-18, 0, 0), Vector(0, 18, 0), Vector(0, -18, 0),
		               Vector(17, 17, 0), Vector(-17, 17, 0), Vector(17, -17, 0), Vector(-17, -17, 0)])
			if (SoloTrace(c, c + d, SoloIgnore()).hit) return false
	}
	return true
}

::SoloPathExpand <- function(s, cur) {
	local p = cur.pos
	foreach (i, d in SOLO_DIRS) {
		local len = i < 4 ? SOLO_CELL : SOLO_CELL * 1.4142
		local c = p + d * len
		local f = SoloFindFloor(c.x, c.y, p.z + SOLO_JUMP_UP + 4, p.z - SOLO_MAX_DROP)
		if (f == null) { SoloPathLeaps(s, cur, d, len, -100000.0); continue }
		local dz = f.z - p.z
		if (dz > SOLO_JUMP_UP) continue
		// an open floor portal is a hole, not floor: walking over it drops the body in (its portal edge goes in on purpose)
		if (s.holes.len() > 0 && SoloInFloorHole(s.holes, f)) continue
		if (!SoloClearBetween(p, f, dz > 0 ? dz + 4 : 0)) continue
		local type = dz > SOLO_STEP_UP ? "jump" : (dz < -SOLO_STEP_UP ? "drop" : "walk")
		if (type == "drop" && !SoloDropRoom(p, f)) continue
		local cost = len + (type == "jump" ? 40 : 0) + (type == "drop" ? 8 + (-dz) * 0.05 : 0)
		SoloPathPush(s, cur, f, cost, type, null, null)
		// a gap right in front (deep drop or nothing): try landing across it, 2-6 cells out
		if (dz < -SOLO_JUMP_UP) SoloPathLeaps(s, cur, d, len, f.z)
	}
	foreach (e in s.portals) {
		// (a floor portal's centre: nodes stop at the rim of its opening, up to ~54u out along its long side)
		if (!e.from.IsValid()) continue
		local reach = e.from.GetForwardVector().z > 0.5 ? SOLO_PORTAL_HALF_H + SOLO_CELL : SOLO_CELL * 1.6
		if (SoloFlat(e.entry - p).Length() >= reach) continue
		// A node underneath a light bridge cannot walk through the part of the portal above it.
		if ("entryOnBridge" in e && e.entryOnBridge) {
			if (fabs(e.entry.z - p.z) > 8 || !SoloWalkable(p, e.entry)) continue
		} else if (fabs(e.entry.z - p.z) >= SOLO_JUMP_UP) continue
		SoloPathPush(s, cur, e.exit, SOLO_PATH_PORTAL_COST, e.type, e.from, null)
	}
	SoloPathFunnels(s, cur)   // excursion funnels (funnel.nut)
	SoloGelDescentExpand(s, cur)
	if ("gel" in s && "wallJump" in s.gel && s.gel.wallJump != null) SoloWallJumpExpand(s, cur, s.gel.wallJump)
	SoloPathPlateExpand(s, cur)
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
			for (local m = i + 1; m <= k; m++) if (!SoloPlainWalkWp(path[m])) { ok = false; break }
			if (!ok || !SoloWalkableW(path[i].pos, path[k].pos, SOLO_SMOOTH_HALF)) break
			j = k
		}
		out.append(path[j])
		i = j
	}
	return out
}

Solo.tickFns.append(SoloPathTick)
SoloLog("path: clock() " + (SoloClockFn != null ? "available - time-sliced search" : "missing - count budget " + SoloPath.budget))

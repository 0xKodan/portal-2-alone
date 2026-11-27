// The last ascent has a fixed panel opposite the vertical exit of the light bridge.
::SoloWallJumpLane <- function() {
	local e = null
	while ((e = Entities.FindByClassname(e, "projected_wall_entity")) != null) {
		local p = e.GetOrigin()
		if (p.x < 370 || p.x > 490 || fabs(p.y - 512) > 24 || p.z < 780) continue
		if (e.GetForwardVector().z < -0.98 && fabs(e.GetUpVector().x) > 0.98) return e
	}
	return null
}

::SoloMapWallJump = function(goal) {
	if (fabs(goal.z - 384) > 20 || goal.x < -130 || goal.x > 640 || goal.y < 380 || goal.y > 896) return null
	local bridge = SoloWallJumpLane()
	if (bridge == null) return null
	local p = bridge.GetOrigin(), y = p.y
	local launch = SoloFindFloor(256, y, 32, -8)
	if (launch == null) return null
	local samples = []
	foreach (height in [54, 92, 140, 205, 265, 336]) {
		samples.append({ pos = Vector(136, y, height), direction = 1 })
		samples.append({ pos = Vector(p.x, y, height), direction = -1 })
	}
	return { bridge = bridge, wall = p, launch = launch, land = Vector(48, y, 384), samples = samples }
}

::SoloMapPingFloor = function(ping, dest) {
	local o = Solo.bot.GetOrigin(), p = ping.pos
	if (o.z >= 360 || p.z < 0 || p.z > 384 || fabs(ping.normal.x) < 0.8) return null
	local bridge = SoloWallJumpLane()
	if (bridge == null) return null
	local b = bridge.GetOrigin()
	local panel = fabs(p.x - 136) < 4 && fabs(p.y - 512) < 64 && ping.normal.x > 0
	local light = fabs(p.x - b.x) < 6 && fabs(p.y - b.y) < 34
	return panel || light ? Vector(48, b.y, 384) : null
}

::SoloWallJumpDirection <- function(paint) {
	// Each height occupies four bits: bounce paint on the fixed panel, then on the light bridge.
	// Both faces must be painted and at least one needs paint within reach of the first jump.
	if ((paint & 0x111111) == 0 || (paint & 0x444444) == 0) return 0
	if ((paint & 0x11) != 0) return -1
	return (paint & 0x44) != 0 ? 1 : 0
}

::SoloWallJumpExpand <- function(s, cur, route) {
	if (SoloWallJumpDirection(route.paint) == 0) return
	if ((cur.pos - route.launch).Length() > 32 || !SoloClearBetween(cur.pos, route.launch, 0)) return
	if (SoloPathCrossesFunnel(s, route.launch, route.land)) return
	SoloPathPush(s, cur, route.land, 360.0, "walljump", null, route)
}

::SOLO_WALLJUMP_RUN <- 175.0
::SOLO_WALLJUMP_RUNUP <- 48.0
::SoloBotWallJumpTick <- function(t, m, wp, o, v) {
	local route = wp.gel, bot = Solo.bot
	// No time limit once launched: the bounces need no input and go on by themselves whatever we decide, and any
	// new order takes over anyway. Only a real failure ends it - the bridge gone, a fall, or coming to rest short of
	// the top. (Before the launch, the run-up still has a time limit.)
	local launched = "wallJump" in m && m.wallJump.launched
	local why = null
	if (!route.bridge.IsValid() || (route.bridge.GetOrigin() - route.wall).Length() > 4 ||
		route.bridge.GetForwardVector().z > -0.98) why = "bridge gone"
	else if (o.z < route.launch.z - 64) why = "fell"
	else if (!launched && t - m.wpT0 > 12.0) why = "run-up timeout"
	else if (launched && t - m.wpT0 > 1.0 && SoloOnGround(bot) && v.Length() < 20 && fabs(o.z - route.land.z) >= 8)
		why = "came to rest short of the top"
	if (why != null) {
		SoloLog("wall jump stopped (" + why + ") at " + SoloVecStr(o) + " vel " + SoloVecStr(v))
		SoloBotMoveDone(false, "봇: 반발 젤 벽 점프 실패")
		return
	}
	if (!("wallJump" in m) || m.wallJump.k != m.k) m.wallJump <- { k = m.k, launched = false, dir = 0, run = false }
	local state = m.wallJump
	if (!state.launched) {
		// Run-up: stand back from the launch spot, run at the wall through it and jump there with a real jump
		// input like a player. (Setting 500u/s outright from a standstill flung the bot off like a shot.)
		if (state.run) {
			local past = state.dir * (o.x - route.launch.x)
			if (past >= 0 && SoloOnGround(bot)) {
				state.launched = true
				SoloLog("wall jump launch " + SoloVecStr(o) + " direction " + state.dir + " speed " + format("%.0f", SoloFlat(v).Length()))
				m.wpT0 = t   // the flight gets its own time (the run-up and paint check used up part of it)
				SoloBotCmd("+jump")
				SoloLater(0.1, function() { SoloBotCmd("-jump") })
				return
			}
			local lane = route.launch.y - o.y
			bot.SetVelocity(Vector(state.dir * SOLO_WALLJUMP_RUN, lane * 4.0, v.z))
			return
		}
		local start = state.dir == 0 ? route.launch : route.launch - Vector(state.dir * SOLO_WALLJUMP_RUNUP, 0, 0)
		local d = SoloFlat(start - o), gap = d.Length()
		if (gap > 2) {
			local want = SoloNorm(d) * (gap > 20 ? SOLO_WALK_SPEED : gap * 8)
			bot.SetVelocity(Vector(want.x, want.y, v.z))
			return
		}
		bot.SetVelocity(Vector(0, 0, v.z))
		if (state.dir != 0) {
			SoloBotCmd(format("setang 0 %.2f 0", state.dir < 0 ? 180.0 : 0.0))
			state.run = true
			return
		}
		if (!SoloGelGroundContact(o)) return
		local check = SoloGelMovementProbe(m, t, route.samples)
		if (check.paint == null && t - check.sent < 0.5) return
		local dir = check.paint != null ? SoloWallJumpDirection(check.paint) : 0
		if (dir == 0) { SoloBotMoveDone(false, "봇: 마주 보는 두 벽에 반발 젤이 필요함"); return }
		state.dir = dir
		return
	}
	// The gel bounces carry the body up between the walls and over onto the top by themselves - no input, no
	// steering (forcing up to 500u/s toward the landing near the top flung the bot across). Done once it stands
	// on the top past the panel.
	if (fabs(o.z - route.land.z) < 8 && o.x < 136 && fabs(v.z) < 8 && SoloGelGroundContact(o)) {
		m.k++; m.wpT0 = t; m.jumped = false; m.lastCheckT = t; m.lastCheckPos = o
		return
	}
}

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
	return { bridge = bridge, wall = p, launch = launch, land = Vector(48, y, 384), samples = samples, fallZ = launch.z - 64,
		pick = function(paint) {
			local d = SoloWallJumpDirection(paint)
			return d == 0 ? null : { launch = this.launch, run = Vector(d, 0, 0) }
		},
		broken = function() {
			local b = this.bridge
			return !b.IsValid() || (b.GetOrigin() - this.wall).Length() > 4 || b.GetForwardVector().z > -0.98 ? "bridge gone" : null
		},
		// on the top past the panel
		landed = function(o, v) { return fabs(o.z - this.land.z) < 8 && o.x < 136 && fabs(v.z) < 8 && SoloGelGroundContact(o) }
	}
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

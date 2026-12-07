// Reference capture for the no-swap badge's fizzle animation (mp_coop_teambts): screenshots of a cube passing a
// fizzler and of a portal fizzling, taken in quick succession. Run with a slow -TimeScale to get more frames.
::FC <- { stage = 0, until = 0.0, cl = null, cube = null, shot = 0, next = 0.0, end = 0.0, tag = "", portal = null, ppos = null }
::FCW <- function(t, s) { FC.until = t + s; FC.stage++ }
::FCLook <- function(eye, at) {
	local d = at - eye, flat = sqrt(d.x * d.x + d.y * d.y)
	local yaw = atan2(d.y, d.x) * 180.0 / PI, pitch = -atan2(d.z, flat) * 180.0 / PI
	SoloServerCmd(format("cmd1 setang %.2f %.2f 0", pitch, yaw))
}
// screenshots every 0.06 game seconds between FC.next and FC.end
::FCShots <- function(t) {
	if (FC.end <= 0.0 || t < FC.next) return
	if (t > FC.end) { FC.end = 0.0; return }
	SoloServerCmd(format("jpeg fc_%s_%02d 92", FC.tag, FC.shot)); FC.shot++; FC.next = t + 0.06
}
::FCStep <- function(t) {
	FCShots(t)
	if ((FC.stage == 0 && !SoloSettled()) || FC.stage >= 100) return
	if (Time() > 150) { SoloTest(false, "fizzle_capture_watchdog", "stage " + FC.stage); SoloServerCmd("volume 0.025"); SoloServerCmdDelayed("quit", 0.2); FC.stage = 100; return }
	if (t < FC.until) return
	switch (FC.stage) {
	case 0:
		SoloServerCmd("volume 0"); SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god")
		SoloServerCmd("r_drawviewmodel 0"); SoloServerCmd("cl_drawhud 0")
		local e = null
		while ((e = Entities.FindByClassname(e, "trigger_portal_cleanser")) != null) {
			local mins = e.GetOrigin() + e.GetBoundingMins(), maxs = e.GetOrigin() + e.GetBoundingMaxs(), ext = maxs - mins
			if (ext.x > 48 && ext.y > 48) continue
			local c = (mins + maxs) * 0.5, thinX = ext.x < ext.y
			local u = thinX ? Vector(1, 0, 0) : Vector(0, 1, 0)
			local fa = SoloFindFloor(c.x - u.x * 64, c.y - u.y * 64, c.z + 40, mins.z - 64), fb = SoloFindFloor(c.x + u.x * 64, c.y + u.y * 64, c.z + 40, mins.z - 64)
			if (fa == null || fb == null) continue
			// the camera side: as far back as there is floor (up to 170)
			foreach (d in [170, 140, 110, 90]) {
				local f = SoloFindFloor(c.x - u.x * d, c.y - u.y * d, c.z + 40, mins.z - 64)
				if (f != null && fabs(f.z - fa.z) < 8) { fa = f; break }
			}
			FC.cl = { a = fa, b = fb, c = Vector(c.x, c.y, fa.z) }
			SoloLog("FC fizzler at " + SoloVecStr(c) + " camera " + SoloVecStr(fa))
			break
		}
		if (FC.cl == null) { SoloTest(false, "fizzle_capture_setup", "no fizzler"); SoloServerCmd("volume 0.025"); SoloServerCmdDelayed("quit", 0.2); FC.stage = 100; return }
		Solo.human.SetOrigin(FC.cl.a + Vector(0, 0, 2)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Solo.bot.SetOrigin(FC.cl.b + Vector(0, 0, 2) + SoloNorm(FC.cl.b - FC.cl.a) * 200); Solo.bot.SetVelocity(Vector(0, 0, 0))
		FCW(t, 1.0); break
	case 1:   // spawn a cube in front of the human, between it and the fizzler
		local dir = SoloNorm(SoloFlat(FC.cl.b - FC.cl.a)), plane = FC.cl.c
		FCLook(Solo.human.EyePosition(), plane + Vector(0, 0, 28))
		SoloServerCmd("cmd1 ent_create_portal_weighted_cube")
		FCW(t, 0.8); break
	case 2:
		local e = null, bd = 100000.0
		while ((e = Entities.FindByClassname(e, "prop_weighted_cube")) != null) { local d = (e.GetOrigin() - Solo.human.GetOrigin()).Length(); if (d < bd) { bd = d; FC.cube = e } }
		if (FC.cube == null) { SoloTest(false, "fizzle_capture_cube", "no cube"); SoloServerCmd("volume 0.025"); SoloServerCmdDelayed("quit", 0.2); FC.stage = 100; return }
		local dir = SoloNorm(SoloFlat(FC.cl.b - FC.cl.a)), plane = FC.cl.c
		// close to the camera (the physics prop settles there by itself)
		local at = FC.cl.a + dir * 64 + Vector(0, 0, 20)
		FC.cube.SetOrigin(at); FC.cube.SetAngles(0, 0, 0)
		FCLook(Solo.human.EyePosition(), at)
		FCW(t, 1.0); break
	case 3:   // start the screenshots, then dissolve the cube (the same effect as a fizzler)
		FCLook(Solo.human.EyePosition(), FC.cube.GetOrigin())
		FC.tag = "cube"; FC.shot = 0; FC.next = t; FC.end = t + 3.0
		EntFireByHandle(FC.cube, "Dissolve", "", 0.15, null, null)
		FCW(t, 0.15); break
	case 4:
		FCW(t, 3.2); break
	case 5:   // a floor portal of the human's in view, then fizzle it
		SoloTest(FC.shot > 10, "fizzle_capture_cube_shots", "shots " + FC.shot)
		local dir = SoloNorm(SoloFlat(FC.cl.b - FC.cl.a))
		FC.ppos = FC.cl.a + dir * 70
		SoloTestPortal(Solo.human, 0, FC.ppos, Vector(0, 0, 1))
		FCLook(Solo.human.EyePosition(), FC.ppos)
		FCW(t, 1.2); break
	case 6:
		local e = null, best = null, bd = 100000.0
		while ((e = Entities.FindByClassname(e, "prop_portal")) != null) {
			local d = (e.GetOrigin() - FC.ppos).Length()
			if (d < bd) { bd = d; best = e }
		}
		if (best == null || bd > 64) { SoloTest(false, "fizzle_capture_portal", "no portal near " + bd); FC.stage = 8; return }
		FC.tag = "portal"; FC.shot = 0; FC.next = t; FC.end = t + 1.5
		EntFireByHandle(best, "Fizzle", "", 0.1, null, null)
		FCW(t, 1.7); break
	case 7:
		SoloTest(FC.shot > 10, "fizzle_capture_portal_shots", "shots " + FC.shot)
		FC.stage++; break
	case 8:
		SoloServerCmd("volume 0.025"); SoloServerCmdDelayed("quit", 0.3); FC.stage = 100; break
	}
}
Solo.tickFns.append(FCStep)

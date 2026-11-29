// A move ping through a hard light bridge onto the floor below goes onto the bridge, and its icon is drawn there
// (solo_pingown). The bridge is found at run time; the human stands on it and pings past its edge, down to the floor.
::PBF <- { stage = 0, until = 0.0, got = null, bridgeZ = 0.0, raw = null, aim = null }
::PBFMovePing <- SoloBotCommandMovePing
::SoloBotCommandMovePing <- function(ping, raw) {
	if (PBF.got == null) PBF.got = ping.pos
	PBFMovePing(ping, raw)
}
::PBFStep <- function(t) {
	local s = PBF
	if (s.stage >= 100) return
	if (t > 80) { SoloTest(false, "ping_bridge_watchdog", "stage " + s.stage); SoloServerCmd("quit"); s.stage = 100; return }
	if (t < s.until || (s.stage == 0 && !SoloSettled())) return
	switch (s.stage) {
	case 0:
		local e = null, found = null
		while ((e = Entities.FindByClassname(e, "projected_wall_entity")) != null && found == null) {
			local o = e.GetOrigin(), f = SoloNorm(SoloFlat(e.GetForwardVector()))
			// a stretch: the human stands at d, the ray crosses the bridge further on at d + 96
			for (local d = 48.0; d < 1024.0 && found == null; d += 32.0) {
				local a = o + f * d, b = o + f * (d + 96.0)
				local za = SoloEntFloorZ(a.x, a.y, a.z + 32, a.z - 32, "projected_wall_entity")
				local zb = SoloEntFloorZ(b.x, b.y, b.z + 32, b.z - 32, "projected_wall_entity")
				if (za == null || zb == null) continue
				local stand = Vector(a.x, a.y, za), eye = stand + Vector(0, 0, 64)
				local cross = Vector(b.x, b.y, zb), dir = SoloNorm(cross - eye)
				local tr = SoloTrace(eye, eye + dir * 4000, Solo.human)
				if ((tr.pos - cross).Length() < 64) continue   // the world right under the bridge: nothing to tell apart
				found = { stand = stand, cross = cross, hit = tr.pos, dir = dir }
			}
		}
		if (found == null) { SoloTest(false, "ping_bridge_setup", "no usable light bridge on this map"); SoloServerCmd("quit"); s.stage = 100; return }
		SoloLog("ping_bridge: stand " + SoloVecStr(found.stand) + " cross " + SoloVecStr(found.cross) + " floor behind " + SoloVecStr(found.hit))
		Solo.human.SetOrigin(found.stand + Vector(0, 0, 2))
		Solo.human.SetVelocity(Vector(0, 0, 0))
		local pitch = asin(-found.dir.z) * 57.29578, yaw = atan2(found.dir.y, found.dir.x) * 57.29578
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", pitch, yaw))
		s.bridgeZ = found.cross.z
		s.aim = found.hit
		s.until = t + 1.0
		break
	case 1:
		local h = s.aim
		SoloOnRadial(1, format("signify move_here -1 0 %.2f %.2f %.2f 0 0 1", h.x, h.y, h.z))
		s.until = t + 1.5
		break
	case 2:
		local ok = s.got != null && fabs(s.got.z - s.bridgeZ) < 8 && (s.got - s.aim).Length() > 24
		SoloTest(ok, "ping_bridge_move_on_bridge", s.got == null ? "no move" : SoloVecStr(s.got) + " bridge z " + s.bridgeZ + " ping " + SoloVecStr(s.aim))
		SoloServerCmd("jpeg ping_bridge_floor 85")
		s.until = t + 1.0
		break
	case 3: SoloServerCmd("quit"); s.stage = 100; return
	}
	s.stage++
}
Solo.tickFns.append(PBFStep)

// Debug, mp_coop_paint_longjump_intro: what the script sees of the three swinging floor panels (rot_door_floor_1..3)
// through a raise (fast, as the laser relays do it), a drop, and a slow raise (the doors' own speed).
::LjP <- { stage = 0, until = 0.0, logUntil = 0.0, phase = "" }

::LjPLog <- function(t) {
	foreach (i, c in [384.0, 0.0, -384.0]) {
		local n = i + 1
		local d = Entities.FindByName(null, "rot_door_floor_" + n)
		local b = Entities.FindByName(null, "brush_door_floor_" + n)
		local zd = SoloEntFloorZ(c, -1632, 1000.0, 600.0, "func_door_rotating")
		local zb = SoloEntFloorZ(c, -1632, 1000.0, 600.0, "func_brush")
		local zany = SoloEntFloorZ(c, -1632, 1000.0, 600.0, null)
		local ff = SoloFindFloor(c, -1632, 913, 881)
		local up = SoloLjPanelUp(c)
		SoloLog(format("ljp %s t=%.2f p%d door ang=%s org=%s | brush org=%s ang=%s fwd=%s up=%s | zDoor=%s zBrush=%s zAny=%s find=%s | Up=%s",
			LjP.phase, t, n, SoloVecStr(d.GetAngles()), SoloVecStr(d.GetOrigin()), SoloVecStr(b.GetOrigin()), SoloVecStr(b.GetAngles()),
			SoloVecStr(b.GetForwardVector()), SoloVecStr(b.GetUpVector()),
			zd == null ? "-" : format("%.1f", zd), zb == null ? "-" : format("%.1f", zb), zany == null ? "-" : format("%.1f", zany),
			ff == null ? "-" : SoloVecStr(ff), "" + up))
	}
}

::LjPTick <- function(t) {
	local s = LjP
	if (s.stage == 100) return
	if (t > 120) { SoloTest(false, "ljp_watchdog", "stage " + s.stage); SoloServerCmd("quit"); s.stage = 100; return }
	if (t < s.logUntil) LjPLog(t)
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		SoloServerCmd("volume 0")
		Solo.human.SetOrigin(Vector(640, -1600, 900))
		Solo.bot.SetOrigin(Vector(560, -1680, 900))
		s.phase = "start"; s.logUntil = t + 0.3
		s.stage = 1; s.until = t + 1.0; break
	case 1:
		s.phase = "raise650"
		foreach (n in [1, 2, 3]) { EntFire("rot_door_floor_" + n, "SetSpeed", "650"); EntFire("rot_door_floor_" + n, "Close", "", 0.01) }
		s.logUntil = t + 1.2
		s.stage = 2; s.until = t + 3.0; break
	case 2:
		s.phase = "drop2500"
		foreach (n in [1, 2, 3]) { EntFire("rot_door_floor_" + n, "SetSpeed", "2500"); EntFire("rot_door_floor_" + n, "Open", "", 0.01) }
		s.logUntil = t + 0.8
		s.stage = 3; s.until = t + 3.0; break
	case 3:
		s.phase = "raise65"
		foreach (n in [1, 2, 3]) { EntFire("rot_door_floor_" + n, "SetSpeed", "65"); EntFire("rot_door_floor_" + n, "Close", "", 0.01) }
		s.logUntil = t + 2.5
		s.stage = 4; s.until = t + 3.0; break
	case 4:
		SoloTest(true, "ljp_probe", "done")
		SoloServerCmd("quit"); s.stage = 100; break
	}
}
Solo.tickFns.append(LjPTick)

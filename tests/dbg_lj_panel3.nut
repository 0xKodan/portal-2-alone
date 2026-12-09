// Debug, mp_coop_paint_longjump_intro: which points of panel 3 (raised) the floor search accepts, and why not.
::LjP3 <- { stage = 0, until = 0.0 }
::LjP3Tick <- function(t) {
	local s = LjP3
	if (s.stage == 100) return
	if (t > 90) { SoloTest(false, "ljp3_watchdog", "stage " + s.stage); SoloServerCmd("quit"); s.stage = 100; return }
	if (t < s.until) return
	switch (s.stage) {
	case 0:
		if (!SoloSettled()) return
		SoloServerCmd("volume 0")
		Solo.human.SetOrigin(Vector(640, -1560, 900))
		Solo.bot.SetOrigin(Vector(560, -1680, 900))
		EntFire("rot_door_floor_3", "SetSpeed", "650"); EntFire("rot_door_floor_3", "Close", "", 0.01)
		s.stage = 1; s.until = t + 1.5; break
	case 1:
		SoloEntFloorGeom()
		for (local y = -1750; y <= -1510; y += 20) {
			local row = ""
			for (local x = -560; x <= -260; x += 20) row += SoloFindFloor(x, y, 913, 881) != null ? "#" : "."
			SoloLog(format("ljp3 y=%d %s", y, row))
		}
		foreach (p in [Vector(-470, -1632, 898), Vector(-384, -1632, 898), Vector(-470, -1560, 898), Vector(-392, -1620, 898)]) {
			local tr = SoloTrace(p + Vector(0, 0, 15), p + Vector(0, 0, -17), SoloIgnore())
			local ez = SoloEntFloorZ(p.x, p.y, 913, 881, null)
			local up = SoloTrace(p + Vector(0, 0, 2), p + Vector(0, 0, SOLO_HEAD + 8), SoloIgnore())
			local sol = ""
			foreach (dz in [8.0, 36.0, 64.0]) sol += SoloInEntSolid(p + Vector(0, 0, dz), 0.0) ? "S" : "-"
			SoloLog(format("ljp3 at %s world=%s ent=%s head=%s solids=%s", SoloVecStr(p), tr.hit ? SoloVecStr(tr.pos) : "-",
				ez == null ? "-" : format("%.1f", ez), up.hit ? SoloVecStr(up.pos) : "-", sol))
		}
		local e = null
		while ((e = Entities.FindInSphere(e, Vector(-420, -1630, 930), 140)) != null) {
			local cls = e.GetClassname()
			if (cls == "player" || cls.find("info_") == 0 || cls.find("logic") == 0) continue
			SoloLog(format("ljp3 ent %s name=%s org=%s ang=%s mins=%s maxs=%s model=%s", cls, e.GetName(), SoloVecStr(e.GetOrigin()),
				SoloVecStr(e.GetAngles()), SoloVecStr(e.GetBoundingMins()), SoloVecStr(e.GetBoundingMaxs()), e.GetModelName()))
		}
		SoloTest(true, "ljp3_probe", "done")
		SoloServerCmd("quit"); s.stage = 100; break
	}
}
Solo.tickFns.append(LjP3Tick)

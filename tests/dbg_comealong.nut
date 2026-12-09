// probe: why SoloFindFloor fails on the first robo_rampa step (x 544..560) in mp_coop_come_along
::DC <- { stage = 0, until = 0.0 }
::DCStep <- function(t) {
	if (!SoloSettled() || t < DC.until) return
	if (DC.stage == 0) { EntFire("ramp_up_relay1", "Trigger"); DC.stage = 1; DC.until = t + 5.0; return }
	if (DC.stage != 1) return
	SoloEntFloorScan(); SoloEntFloorGeom()
	foreach (x in [528.0, 544.0, 560.0, 576.0]) {
		local y = 1488.0
		local tr = SoloTrace(Vector(x, y, -380), Vector(x, y, -700), SoloIgnore())
		local f = (tr.hit && tr.frac > 0.0005) ? tr.pos : null
		local ez = SoloEntFloorZ(x, y, -380, f != null ? f.z + 0.5 : -700, null)
		local fz = ez != null ? ez : (f ? f.z : -9999)
		local p = Vector(x, y, fz)
		local up = SoloTrace(p + Vector(0, 0, 2), p + Vector(0, 0, SOLO_HEAD + 8), SoloIgnore())
		local s = format("x %.0f world %s ez %s up hit %s at %s", x, f ? SoloVecStr(f) : "-", ez == null ? "-" : ez.tostring(), up.hit.tostring(), SoloVecStr(up.pos))
		foreach (dz in [8.0, 36.0, 64.0]) s += format(" solid%.0f=%s", dz, SoloInEntSolid(p + Vector(0, 0, dz), 0.0).tostring())
		SoloLog(s)
	}
	local e = null
	while ((e = Entities.FindByClassname(e, "func_brush")) != null) if (e.GetName().find("rampa") != null)
		SoloLog("panel " + e.GetModelName() + " org " + SoloVecStr(e.GetOrigin()) + " ang " + SoloVecStr(e.GetAngles()))
	SoloServerCmd("quit"); DC.stage = 9
}
Solo.tickFns.append(DCStep)

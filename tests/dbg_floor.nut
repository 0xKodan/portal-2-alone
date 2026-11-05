// Debug: what entity is the floor at (472,-520,-576) in mp_coop_laser_2?
::Y <- { done = false }
::YStep <- function(t) {
	if (!SoloSettled() || Y.done) return
	Y.done = true
	local c = Vector(472, -520, -590)
	local e = null
	while ((e = Entities.FindInSphere(e, c, 96)) != null) {
		local o = e.GetOrigin()
		SoloLog(format("ent %s name=%s org=%s ang=%s mins=%s maxs=%s model=%s", e.GetClassname(), e.GetName(), SoloVecStr(o), SoloVecStr(e.GetAngles()),
			SoloVecStr(e.GetBoundingMins()), SoloVecStr(e.GetBoundingMaxs()), e.GetModelName()))
	}
	local counts = {}
	foreach (cls in ["func_brush", "prop_dynamic", "func_door", "func_movelinear", "func_tracktrain", "func_rotating", "prop_physics", "func_physbox", "prop_wall_projector", "projected_wall_entity"]) {
		local n = 0, x = null
		while ((x = Entities.FindByClassname(x, cls)) != null) n++
		SoloLog("count " + cls + " = " + n)
	}
	SoloServerCmd("quit")
}
Solo.tickFns.append(YStep)

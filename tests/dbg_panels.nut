// Debug: entities around the panel areas of mp_coop_laser_2
::Y <- { done = false }
::YDump <- function(c, r) {
	SoloLog("---- around " + SoloVecStr(c) + " r " + r)
	local e = null
	while ((e = Entities.FindInSphere(e, c, r)) != null) {
		local cls = e.GetClassname()
		if (cls.find("info_") == 0 || cls.find("logic") == 0 || cls == "player" || cls.find("light") == 0 || cls.find("env_") == 0) continue
		SoloLog(format("ent %s name=%s org=%s ang=%s mins=%s maxs=%s model=%s parent=%s", cls, e.GetName(), SoloVecStr(e.GetOrigin()), SoloVecStr(e.GetAngles()),
			SoloVecStr(e.GetBoundingMins()), SoloVecStr(e.GetBoundingMaxs()), e.GetModelName(), "" + e.GetMoveParent()))
	}
	local tr = SoloTrace(c + Vector(0, 0, 64), c + Vector(0, 0, -400), null)
	SoloLog("world floor under " + SoloVecStr(c) + ": " + (tr.hit ? SoloVecStr(tr.pos) : "none"))
}
::YStep <- function(t) {
	if (!SoloSettled() || Y.done) return
	Y.done = true
	YDump(Vector(600, 26, -580), 80)
	YDump(Vector(700, -60, -580), 80)
	SoloServerCmdDelayed("quit", 0.5)
}
Solo.tickFns.append(YStep)

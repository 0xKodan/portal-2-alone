// Debug: does TraceLine see doors/props? list entities near the spot the bot got stuck.
::DD <- { done = false }
::DDStep <- function(t) {
	if (!Solo.ready || DD.done) return
	DD.done = true
	local c = Vector(-9760, -540, 40)
	local e = null
	while ((e = Entities.FindInSphere(e, c, 160)) != null) {
		local o = e.GetOrigin()
		SoloLog(format("ent %s name=%s org=%s mins=%s maxs=%s model=%s", e.GetClassname(), e.GetName(), SoloVecStr(o),
			SoloVecStr(e.GetBoundingMins()), SoloVecStr(e.GetBoundingMaxs()), e.GetModelName()))
	}
	foreach (z in [20, 40, 60]) {
		local a = Vector(-9760, -600, z), b = Vector(-9760, -440, z)
		local tr = SoloTrace(a, b, Solo.bot)
		SoloLog("trace z=" + z + " frac=" + tr.frac + " hit=" + SoloVecStr(tr.pos))
	}
	SoloServerCmd("quit")
}
Solo.tickFns.append(DDStep)

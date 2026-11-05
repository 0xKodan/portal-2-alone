// Debug: why can't the path search expand from (472,-520,-576) in mp_coop_laser_2?
::X <- { done = false }
::XStep <- function(t) {
	if (!SoloSettled() || X.done) return
	X.done = true
	Solo.bot.SetOrigin(Vector(472, -520, -576)); Solo.bot.SetVelocity(Vector(0, 0, 0))
	SoloRefreshHazards()
	foreach (h in SoloPath.hazards) SoloLog("hazard box " + SoloVecStr(h.mins) + " - " + SoloVecStr(h.maxs))
	SoloLog("obstacles: " + SoloPath.obstacles.len())
	local p = SoloFindFloor(472, -520, -540, -700)
	SoloLog("start floor " + (p ? SoloVecStr(p) : "null") + " inHazard=" + (p ? SoloInHazard(p) : "-"))
	if (p == null) { SoloServerCmd("quit"); return }
	foreach (i, d in SOLO_DIRS) {
		local c = p + d * SOLO_CELL
		local f = SoloFindFloor(c.x, c.y, p.z + SOLO_JUMP_UP + 4, p.z - SOLO_MAX_DROP)
		local why = "ok"
		if (f == null) {
			local tr = SoloTrace(Vector(c.x, c.y, p.z + SOLO_JUMP_UP + 4), Vector(c.x, c.y, p.z - SOLO_MAX_DROP), Solo.bot)
			why = "no floor (down-trace hit=" + tr.hit + " at " + SoloVecStr(tr.pos) + ")"
		} else if (f.z - p.z > SOLO_JUMP_UP) why = "too high"
		else if (!SoloClearBetween(p, f, 0)) why = "blocked between"
		else if (SoloInHazard(f)) why = "hazard"
		SoloLog("dir " + i + " -> " + (f ? SoloVecStr(f) : "null") + " : " + why)
	}
	SoloServerCmd("quit")
}
Solo.tickFns.append(XStep)

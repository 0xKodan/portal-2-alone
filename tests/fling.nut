// "Fly into" a floor portal from a ledge: mp_coop_race_2, bot on the button ledge (672 -556 200); its floor portal
// down on the floor below, its other portal on the floor further on. The bot must drop straight in and come out
// fast (a walk-in comes out at a few hundred at most after landing first).
::FL <- { stage = 0, until = 0.0, t0 = 0.0, speed = 0.0, through = false }
if (!("SoloLogOrig" in getroottable())) ::SoloLogOrig <- SoloLog
::SoloLog <- function(m) {
	local i = m.find("through the portal at speed ")
	if (i != null) { FL.through = true; FL.speed = m.slice(i + 28).tofloat() }
	SoloLogOrig(m)
}
::FLPortal <- function(idx) {
	local e = null, g = SoloLinkageOf(Solo.bot)
	while ((e = Entities.FindByClassname(e, "prop_portal")) != null)
		if ((e in SoloPortal.info) && SoloPortal.info[e].group == g && SoloPortal.info[e].idx == idx && SoloPortal.info[e].open) return e
	return null
}
::FLStep <- function(t) {
	if ((FL.stage < 2 && !SoloSettled()) || t < FL.until) return
	if (FL.stage < 100 && Time() > 120) { SoloTest(false, "fling_watchdog", "stage " + FL.stage); SoloServerCmd("quit"); FL.stage = 100; return }
	switch (FL.stage) {
	case 0:
		Solo.bot.SetOrigin(Vector(672, -556, 204)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		local g = 0   // portal_place linkage index (0-based)
		// a floor spot below the ledge that a jump from the ledge can reach (the ledge edge is partly glass)
		local f = null, from = Vector(672, -556, 200)
		foreach (r in [140.0, 180.0, 220.0, 260.0, 300.0]) {
			for (local i = 0; i < 24 && f == null; i++) {
				local a = i * 3.14159265 / 12.0, c = from + Vector(cos(a) * r, sin(a) * r, 0)
				local g = SoloFindFloor(c.x, c.y, from.z - 100, from.z - 400)
				if (g != null && SoloFlingVelocity(from, g) != null) f = g
			}
			if (f != null) break
		}
		if (f == null) { SoloTest(false, "fling_spot", "no reachable floor below the ledge"); FL.stage = 30; break }
		FL.spot <- f
		SoloLog("fling test: floor portal spot " + SoloVecStr(f))
		SoloServerCmd(format("portal_place %d 0 %.1f %.1f %.1f -90 0 0", g, f.x, f.y, f.z + 0.5))
		local f2 = SoloFindFloor(1200, -388, 0, -300)
		SoloServerCmd(format("portal_place %d 1 %.1f %.1f %.1f -90 0 0", g, f2.x, f2.y, f2.z + 0.5))
		FL.stage = 1; FL.until = t + 1.5; break
	case 1:
		SoloPortalsScan()
		local p = Entities.FindByClassnameNearest("prop_portal", FL.spot, 48)
		SoloLog("fling test: portal " + p)
		if (p == null) { local e = null; while ((e = Entities.FindByClassname(e, "prop_portal")) != null) SoloLog("  portal " + e + " " + SoloVecStr(e.GetOrigin()) + " info " + (e in SoloPortal.info ? SoloPortal.info[e].group + "/" + SoloPortal.info[e].idx + "/" + SoloPortal.info[e].open : "-")); SoloTest(false, "fling_portals", ""); FL.stage = 30; break }
		FL.t0 = t
		SoloOnRadial(-1, format("signify portal_exit %d 0.00 %.2f %.2f %.2f 0.00 0.00 1.00", p.entindex(), p.GetOrigin().x, p.GetOrigin().y, p.GetOrigin().z))
		FL.stage = 2; FL.until = t + 0.5; break
	case 2:
		if (t < FL.t0 + 3.0 && (!("nl" in FL) || t > FL.nl)) {
			FL.nl <- t + 0.1
			SoloLog(format("fling track t %.2f bot %s v %s", t - FL.t0, SoloVecStr(Solo.bot.GetOrigin()), SoloVecStr(Solo.bot.GetVelocity())))
			if (!("shot" in FL) && t > FL.t0 + 0.9) { FL.shot <- true; SoloServerCmd("screenshot") }
		}
		if (!FL.through && t < FL.t0 + 8) return
		SoloTest(FL.through && FL.speed > 450, "fling_through_fast", "through " + FL.through + " speed " + FL.speed)
		FL.stage = 30; break
	case 30: SoloServerCmd("quit"); FL.stage = 100; break
	}
}
Solo.tickFns.append(FLStep)

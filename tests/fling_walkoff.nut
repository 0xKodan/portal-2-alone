// "Fly into" a floor portal far below, close past the ledge (mp_coop_paint_longjump_intro): the bot on the walkway at
// z 896, its floor portal down at z -192 west-south-west past the walkway's end. No jump comes down that close past
// the edge, so the bot has to walk off the ledge (out of it the short way, past the railing's clip) and steer the fall.
::FW <- { stage = 0, until = 0.0, t0 = 0.0, speed = 0.0, through = false }
if (!("SoloLogOrig" in getroottable())) ::SoloLogOrig <- SoloLog
::SoloLog <- function(m) {
	local i = m.find("through the portal at speed ")
	if (i != null) { FW.through = true; FW.speed = m.slice(i + 28).tofloat() }
	SoloLogOrig(m)
}
::FWEnd <- function() { SoloServerCmd("volume 0.025"); SoloServerCmd("quit"); FW.stage = 100 }
::FWStep <- function(t) {
	if (FW.stage < 100 && Time() > 150) { SoloTest(false, "fling_walkoff_watchdog", "stage " + FW.stage); FWEnd(); return }
	if ((FW.stage < 2 && !SoloSettled()) || t < FW.until) return
	switch (FW.stage) {
	case 0:
		SoloServerCmd("volume 0")
		Solo.bot.SetOrigin(Vector(161.9, -4539.2, 900)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		SoloServerCmd("portal_place 1 0 -133.4 -4634.0 -191.5 -90 0 0")
		local f2 = SoloFindFloor(16.6, -3261.9, 400, 200)
		if (f2 == null) f2 = Vector(16.6, -3261.9, 320)
		SoloServerCmd(format("portal_place 1 1 %.1f %.1f %.1f -90 0 0", f2.x, f2.y, f2.z + 0.5))
		FW.stage = 1; FW.until = t + 1.5; break
	case 1:
		SoloPortalsScan()
		local p = Entities.FindByClassnameNearest("prop_portal", Vector(-133.4, -4634.0, -192.0), 48)
		if (p == null) {
			local e = null
			while ((e = Entities.FindByClassname(e, "prop_portal")) != null) SoloLog("  portal " + e + " " + SoloVecStr(e.GetOrigin()))
			SoloTest(false, "fling_walkoff_portals", ""); FWEnd(); break
		}
		SoloLog("fling_walkoff: portal " + p + " group " + ((p in SoloPortal.info) ? SoloPortal.info[p].group : -1) + " bot group " + SoloLinkageOf(Solo.bot))
		FW.t0 = t
		SoloOnRadial(-1, format("signify portal_exit %d 0.00 %.2f %.2f %.2f 0.00 0.00 1.00", p.entindex(), p.GetOrigin().x, p.GetOrigin().y, p.GetOrigin().z))
		FW.stage = 2; FW.until = t + 0.2; break
	case 2:
		if (!("nl" in FW) || t > FW.nl) {
			FW.nl <- t + 0.2
			SoloLog(format("fling_walkoff track t %.2f bot %s v %s", t - FW.t0, SoloVecStr(Solo.bot.GetOrigin()), SoloVecStr(Solo.bot.GetVelocity())))
		}
		if (!FW.through && t < FW.t0 + 15) return
		SoloTest(FW.through, "fling_walkoff_through", "through " + FW.through + " speed " + FW.speed)
		FWEnd(); break
	}
}
Solo.tickFns.append(FWStep)

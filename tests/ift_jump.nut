// mp_coop_infinifling_train: the play-session case - floor portal on the raised block (1344 -1824 418), its
// partner on the ceiling (1344 -1824 606); the bot (544 -1664 384) is told to enter the floor portal. It got stuck
// at the jump up onto the block. Track it around the jump.
::IJ <- { stage = 0, until = 0.0, t0 = 0.0, nl = 0.0, through = false }
if (!("SoloLogOrig" in getroottable())) ::SoloLogOrig <- SoloLog
::SoloLog <- function(m) { if (m.find("teleported") != null) IJ.through = true; SoloLogOrig(m) }
::IJStep <- function(t) {
	if ((IJ.stage < 2 && !SoloSettled()) || t < IJ.until) return
	switch (IJ.stage) {
	case 0:
		SoloServerCmd("portal_place 0 1 1344 -1824 418.5 -90 0 0")
		SoloServerCmd("portal_place 0 0 1344 -1824 605.5 90 0 0")
		Solo.bot.SetOrigin(Vector(544, -1664, 388)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		IJ.stage = 1; IJ.until = t + 1.5; break
	case 1:
		local p = Entities.FindByClassnameNearest("prop_portal", Vector(1344, -1824, 418), 48)
		SoloLog("ift: portal " + p)
		IJ.t0 = t
		SoloOnRadial(-1, format("signify portal_enter %d 0.00 1344.00 -1824.00 418.00 0.00 0.00 1.00", p.entindex()))
		IJ.stage = 2; IJ.until = t + 0.5; break
	case 2:
		local o = Solo.bot.GetOrigin()
		if (o.x > 1200 && t > IJ.nl) {
			IJ.nl = t + 0.1
			SoloLog(format("ift track %.2f bot %s v %s ground %s", t - IJ.t0, SoloVecStr(o), SoloVecStr(Solo.bot.GetVelocity()), SoloOnGround(Solo.bot).tostring()))
			if (!("shot" in IJ) && o.x > 1270) { IJ.shot <- true; SoloServerCmd("screenshot") }
		}
		if ((SoloPath.search != null || SoloBot.move != null) && !IJ.through && t < IJ.t0 + 25) return
		SoloTest(IJ.through, "ift_enter_raised_floor_portal", "bot " + SoloVecStr(Solo.bot.GetOrigin()))
		if (!IJ.through) { SoloServerCmd("quit"); IJ.stage = 9; break }
		IJ.tIn <- t; IJ.stage = 3; break
	case 3:   // it must keep falling through the loop (same spot, getting fast), not drift out of it
		if (t < IJ.tIn + 4.0) return
		local o = Solo.bot.GetOrigin(), v = Solo.bot.GetVelocity()
		local off = SoloFlat(o - Vector(1344, -1824, 0)).Length()
		SoloTest(off < 40 && v.Length() > 500, "ift_keeps_falling_in_loop", "4 s later: " + off + "u off the portal axis, speed " + v.Length())
		SoloServerCmd("quit"); IJ.stage = 9; break
	}
}
Solo.tickFns.append(IJStep)

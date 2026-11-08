// mp_coop_laser_crusher: the play-session case - bot at (2754 -720), wall ping beside the soup lift (3040 -959.8 29.5)
// while the lift plate moves. The gap leap may land on the moving plate: no repeated jumping in the air.
::CL <- { stage = 0, until = 0.0, t0 = 0.0, jumps = 0 }
if (!("SoloLogOrig" in getroottable())) ::SoloLogOrig <- SoloLog
::SoloLog <- function(m) { if (m.find("jump at the edge") != null) CL.jumps++; SoloLogOrig(m) }
::CLStep <- function(t) {
	if (!SoloSettled() || t < CL.until) return
	switch (CL.stage) {
	case 0:
		if (!("opened" in CL)) { CL.opened <- true; EntFire("crasher1", "Open"); CL.until = t + 6.0; return }
		Solo.bot.SetOrigin(Vector(2754, -720.8, 4)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		CL.stage = 1; CL.until = t + 1.0; break
	case 1:
		CL.t0 = t; CL.jumps = 0
		SoloOnRadial(-1, "signify move_here -1 0.00 3040.00 -959.80 29.50 -1.00 0.00 0.00")
		CL.stage = 2; CL.until = t + 0.5; break
	case 2:
		if ((SoloPath.search != null || SoloBot.move != null) && t < CL.t0 + 25) return
		SoloTest(CL.jumps <= 1, "crusher_leap_no_air_jumps", "edge jumps " + CL.jumps + " bot " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmd("quit"); CL.stage = 9; break
	}
}
Solo.tickFns.append(CLStep)

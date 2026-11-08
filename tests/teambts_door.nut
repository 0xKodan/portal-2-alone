// mp_coop_teambts control-room doorway (x ~1074): the bot inside the room (1150 -3122) is sent out to (911 -3200)
// - it kept catching on the door frame. Also logs the doorway's trace widths.
::TB <- { stage = 0, until = 0.0, t0 = 0.0 }
::TBStep <- function(t) {
	if (!SoloSettled() || t < TB.until) return
	switch (TB.stage) {
	case 0:
		for (local y = -3180; y <= -3000; y += 15) {
			local tr = SoloTrace(Vector(1020, y, 5660), Vector(1130, y, 5660), Solo.bot)
			SoloLog("door y " + y + " hit " + (tr.hit ? format("%.0f", tr.pos.x) : "-"))
		}
		local f = SoloFindFloor(1150, -3122, 5700, 5600)
		Solo.bot.SetOrigin(f + Vector(0, 0, 4)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		TB.stage = 1; TB.until = t + 1.0; break
	case 1:
		TB.t0 = t
		SoloBotCommandMove(Vector(911.7, -3204.2, 5632), Vector(911.7, -3204.2, 5632))
		TB.stage = 2; TB.until = t + 0.5; break
	case 2:
		if ((SoloPath.search != null || SoloBot.move != null) && t < TB.t0 + 25) return
		local o = Solo.bot.GetOrigin()
		SoloTest(SoloFlat(o - Vector(911.7, -3204.2, 0)).Length() < 48, "teambts_door_through", "bot " + SoloVecStr(o) + " after " + (t - TB.t0) + " s")
		SoloServerCmd("quit"); TB.stage = 9; break
	}
}
Solo.tickFns.append(TBStep)

// Debug: entity floors across the airlock_1 door panels of mp_coop_laser_2
::Y <- { stage = 0, until = 0.0 }
::YStep <- function(t) {
	if (!SoloSettled() || t < Y.until) return
	if (Y.stage == 0) {
		SoloLog("entfloor: " + SoloEntFloor.ents.len() + " ents, " + SoloEntFloor.faces.len() + " faces")
		foreach (fc in SoloEntFloor.faces) if ((fc.c - Vector(-700, 0, -576)).Length() < 200)
			SoloLog("  face " + fc.ent + " top " + SoloVecStr(fc.c) + " n " + SoloVecStr(fc.n) + " ext " + fc.ex + " x " + fc.ey)
		for (local x = -800.0; x <= -560.0; x += 16.0) {
			local tr = SoloTrace(Vector(x, -18, -500), Vector(x, -18, -800), Solo.bot)
			local f = SoloFindFloor(x, -18, -500, -800)
			SoloLog(format("x %.0f world %s  floor %s", x, tr.hit ? SoloVecStr(tr.pos) : "-", f ? SoloVecStr(f) : "-"))
		}
		Solo.bot.SetOrigin(Vector(-790, -18, -572)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		Y.stage = 1; Y.until = t + 1.0; return
	}
	if (Y.stage == 1) {
		SoloLog("bot at " + SoloVecStr(Solo.bot.GetOrigin()) + " floor " + SoloVecStr(SoloBotFloor()))
		SoloBotCommandGoTo(Vector(-560, 0, -576))
		Y.stage = 2; Y.until = t + 12.0; return
	}
	if (Y.stage == 2) {
		SoloLog("bot ended at " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmdDelayed("quit", 0.3); Y.stage = 3
	}
}
Solo.tickFns.append(YStep)

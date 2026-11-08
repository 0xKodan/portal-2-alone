// mp_coop_laser_2: stairs raised, bot downstairs (619 154 -576), move ping right in front of the closed exit door
// (1140 87 -448): the bot must climb the stairs and stop near that spot - not wander off to "the other side" of the door.
::LD <- { stage = 0, until = 0.0, t0 = 0.0 }
::LDStep <- function(t) {
	if (!SoloSettled() || t < LD.until) return
	switch (LD.stage) {
	case 0:
		EntFire("ramp_up_relay1", "Trigger"); EntFire("move_stairs1", "Open")
		local tu = null; while ((tu = Entities.FindByClassname(tu, "npc_portal_turret_floor")) != null) EntFireByHandle(tu, "Kill", "", 0, null, null)
		LD.stage = 1; LD.until = t + 6.0; break
	case 1:
		Solo.bot.SetOrigin(Vector(619.6, 154.9, -572)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		LD.stage = 2; LD.until = t + 1.0; break
	case 2:
		if ((Solo.bot.GetOrigin() - Vector(619.6, 154.9, -576)).Length() > 64) {   // the map put it back: again
			Solo.bot.SetOrigin(Vector(619.6, 154.9, -572)); Solo.bot.SetVelocity(Vector(0, 0, 0)); LD.until = t + 1.5; return
		}
		LD.t0 = t
		SoloBotCommandMove(Vector(1140.5, 87.2, -448), Vector(1140.5, 87.2, -448))
		LD.stage = 3; LD.until = t + 0.5; break
	case 3:
		if ((SoloPath.search != null || SoloBot.move != null || SoloBot.doorWait != null) && t < LD.t0 + 30) return
		local o = Solo.bot.GetOrigin()
		SoloTest(SoloFlat(o - Vector(1140.5, 87.2, -448)).Length() < 110 && fabs(o.z + 448) < 30, "laser2_door_stops_near_ping", "bot " + SoloVecStr(o) + " after " + (t - LD.t0) + " s")
		SoloServerCmd("quit"); LD.stage = 9; break
	}
}
Solo.tickFns.append(LDStep)

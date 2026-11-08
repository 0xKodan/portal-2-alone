// mp_coop_race_2: bot up on the button ledge (672 -556 200), move ping on its exit tube. The first planned drop is
// caught by the glass panel at the ledge edge - the bot must re-plan and still get into the tube.
::RL <- { stage = 0, until = 0.0, t0 = 0.0, lift = null }
::RLStep <- function(t) {
	if (!SoloSettled() || t < RL.until) return
	if (RL.stage < 100 && Time() > 150) { SoloTest(false, "race2_lift_watchdog", "stage " + RL.stage); SoloServerCmd("quit"); RL.stage = 100; return }
	switch (RL.stage) {
	case 0:
		EntFire("@exit_door", "Open")   // the chamber is solved by then
		Solo.bot.SetOrigin(Vector(672, -556, 204)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		RL.stage = 1; RL.until = t + 1.5; break
	case 1:
		local want = SoloPlayerColor(Solo.bot)
		foreach (l in SoloExitLifts()) if (l.color == want) RL.lift = l
		RL.t0 = t
		SoloBotCommandMove(Vector(1442, -388, -134), RL.lift.floor + Vector(0, 100, 0))
		RL.stage = 2; RL.until = t + 0.5; break
	case 2:
		if (!("dbg" in RL) && SoloPath.blocked.len() > 0) {
			RL.dbg <- true
			foreach (b in SoloPath.blocked) SoloLog("blocked " + SoloVecStr(b.pos) + " column " + ("column" in b) + " hz(603.5,-533,-64) " + SoloInHazard(Vector(603.5, -533, -64)))
		}
		if (!SoloInLift(RL.lift, Solo.bot) && t < RL.t0 + 60) return
		SoloTest(SoloInLift(RL.lift, Solo.bot), "race2_lift_bot_in_tube", "bot " + SoloVecStr(Solo.bot.GetOrigin()) + " after " + (t - RL.t0) + " s")
		RL.stage = 30; break
	case 30: SoloServerCmd("quit"); RL.stage = 100; break
	}
}
Solo.tickFns.append(RLStep)

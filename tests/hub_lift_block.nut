// Hub: the human walks into the course-1 room first (its door opens for them), then a move ping on the bot's exit
// tube while the bot is out in the hall: the bot must get into its tube.
::HL <- { stage = 0, until = 0.0, t0 = 0.0, lift = null }
::HLW <- function(t, s) { HL.until = t + s; HL.stage++ }
::HLStep <- function(t) {
	if (!SoloSettled() || t < HL.until) return
	if (HL.stage < 100 && Time() > 200) { SoloTest(false, "hub_lift_block_watchdog", "stage " + HL.stage + " bot " + SoloVecStr(Solo.bot.GetOrigin())); SoloServerCmd("quit"); HL.stage = 100; return }
	switch (HL.stage) {
	case 0:   // out of the arrival tubes, course 1 revealed (stairs, door trigger) without waiting for GLaDOS
		local q = Entities.FindByName(null, "trigger_quick_spawn")
		foreach (p in [Solo.human, Solo.bot]) { local o = p.GetOrigin(); p.SetOrigin(Vector(o.x, o.y, q.GetOrigin().z + q.GetBoundingMaxs().z + 40)) }
		HLW(t, 4.0); break
	case 1:
		EntFire("relay_reveal_teambuilding", "Trigger")
		EntFire("track1-track_door_open_trigger", "Enable")
		HLW(t, 15.0); break
	case 2:   // human into the room (opens the door), bot out in the hall
		local rf = SoloFindFloor(5104, 4850, -300, -500), hf = SoloFindFloor(4600, 3518, -480, -540)
		Solo.human.SetOrigin(rf + Vector(0, 0, 4)); Solo.bot.SetOrigin(hf + Vector(0, 0, 4))
		Solo.human.SetVelocity(Vector(0, 0, 0)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		HLW(t, 4.0); break
	case 3:
		local want = SoloPlayerColor(Solo.bot)
		foreach (l in SoloExitLifts()) if (l.prefix == "track1-" && l.color == want) HL.lift = l
		HL.t0 = t
		SoloBotCommandMove(HL.lift.floor + Vector(-30, -20, 0), HL.lift.floor)
		HLW(t, 0.5); break
	case 4:   // the human stands in the bot's way for a while, then steps aside
		if (!("moved" in HL) && t > HL.t0 + 12) {
			HL.moved <- true
			SoloTest(SoloBot.move != null, "hub_lift_block_waits_for_human", "bot still trying: " + (SoloBot.move != null))
			local af = SoloFindFloor(5050, 4800, -300, -500)
			Solo.human.SetOrigin(af + Vector(0, 0, 4)); Solo.human.SetVelocity(Vector(0, 0, 0))
		}
		if (!SoloInLift(HL.lift, Solo.bot) && t < HL.t0 + 70) return
		SoloTest(SoloInLift(HL.lift, Solo.bot), "hub_lift_block_bot_in_tube", "bot " + SoloVecStr(Solo.bot.GetOrigin()) + " after " + (t - HL.t0) + " s")
		HL.stage = 30; break
	case 30: SoloServerCmd("quit"); HL.stage = 100; break
	}
}
Solo.tickFns.append(HLStep)

// Regression: standing on a floor button (an entity, invisible to TraceLine) must still count as
// "settled": a move command from the button must run, and swap must be allowed.
::B <- { stage = 0, until = 0.0, btn = null, start = null }
::BW <- function(t, s) { B.until = t + s; B.stage++ }
::BStep <- function(t) {
	if (!Solo.ready || t < B.until) return
	if (B.stage < 100 && Time() > 150) { SoloTest(false, "button_watchdog", "stage " + B.stage); SoloServerCmd("quit"); B.stage = 100; return }
	switch (B.stage) {
	case 0:
		if (!SoloSettled()) return
		B.btn = Entities.FindByClassname(null, "prop_floor_button")
		if (B.btn == null) { SoloTest(false, "button_setup", "no prop_floor_button"); B.stage = 9; break }
		local o = B.btn.GetOrigin()
		Solo.bot.SetOrigin(o + Vector(0, 0, 16)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		SoloLog("bot put on button " + B.btn + " at " + SoloVecStr(o))
		BW(t, 3.0); break
	case 1:
		local o = Solo.bot.GetOrigin()
		SoloLog("bot on button: org " + SoloVecStr(o) + " vel " + SoloVecStr(Solo.bot.GetVelocity()) + " traceGround=" + SoloTrace(o + Vector(0, 0, 2), o + Vector(0, 0, -6), Solo.bot).hit)
		SoloTest(SoloSettled(), "button_counts_as_settled", "")
		B.start = o
		// move 120u away along the floor, whichever direction is walkable
		foreach (d in [Vector(120, 0, 0), Vector(-120, 0, 0), Vector(0, 120, 0), Vector(0, -120, 0)]) {
			local f = SoloFindFloor(o.x + d.x, o.y + d.y, o.z + 40, o.z - 80)
			if (f != null) { SoloBotCommandGoTo(f); break }
		}
		BW(t, 4.0); break
	case 2:
		SoloTest((Solo.bot.GetOrigin() - B.start).Length() > 60, "button_move_away", "moved " + (Solo.bot.GetOrigin() - B.start).Length())
		// swap while standing on the button
		Solo.bot.SetOrigin(B.btn.GetOrigin() + Vector(0, 0, 16)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		BW(t, 2.5); break
	case 3:
		local team = Solo.human.GetTeam()
		SoloCmd_Swap()
		SoloTest(Solo.human.GetTeam() != team, "button_swap_allowed", "")
		BW(t, 1.0); break
	case 9: SoloServerCmd("quit"); B.stage = 100; break
	default: if (B.stage < 100) { B.stage = 9 }
	}
}
Solo.tickFns.append(BStep)

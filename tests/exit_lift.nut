// Move ping near the exit tubes -> the bot walks into the tube of its own colour.
// Map-agnostic: finds the tubes at runtime (run on mp_coop_doors / mp_coop_laser_2 ...).
::X <- { stage = 0, until = 0.0, lift = null, other = null, appr = null, case_ = 0, room = null }
::XW <- function(t, s) { X.until = t + s; X.stage++ }
::XCases <- [
	// what the ping hits, relative to the room in front of the tubes
	{ name = "room_floor", target = "room" },
	{ name = "wrong_colour_tube", target = "other" },
	{ name = "own_tube", target = "lift" },
	// pings that land INSIDE a tube: ceiling (normal down) and back wall of each tube
	{ name = "inside_own_ceiling", target = "lift_ceiling" },
	{ name = "inside_other_ceiling", target = "other_ceiling" },
	{ name = "inside_other_wall", target = "other_wall" }
]
::XStep <- function(t) {
	if (!SoloSettled() || t < X.until) return
	if (X.stage < 100 && Time() > 200) { SoloTest(false, "exit_watchdog", "stage " + X.stage); SoloServerCmd("quit"); X.stage = 100; return }
	switch (X.stage) {
	case 0:
		local lifts = SoloExitLifts()
		SoloLog("exit lifts: " + lifts.len())
		foreach (l in lifts) SoloLog("  " + l.ent.GetName() + " " + l.color + " floor " + SoloVecStr(l.floor) + " mins " + SoloVecStr(l.mins) + " maxs " + SoloVecStr(l.maxs))
		local want = SoloPlayerColor(Solo.bot)
		foreach (l in lifts) { if (l.color == want) X.lift = l; else X.other = l }
		SoloTest(X.lift != null && X.other != null, "exit_found_tubes", "bot colour " + want)
		if (X.lift == null || X.other == null) { X.stage = 30; break }
		// the room: in front of the midpoint between both tube openings
		local a = SoloExitApproach(X.lift), b = SoloExitApproach(X.other)
		SoloTest(a != null && b != null, "exit_found_openings", (a ? SoloVecStr(a) : "-") + " / " + (b ? SoloVecStr(b) : "-"))
		if (a == null || b == null) { X.stage = 30; break }
		local mid = (a + b) * 0.5, out = SoloNorm(SoloFlat(mid - (X.lift.floor + X.other.floor) * 0.5))
		X.room = SoloFindFloor(mid.x + out.x * 64, mid.y + out.y * 64, mid.z + 32, mid.z - 64)
		if (X.room == null) X.room = mid
		SoloLog("room point " + SoloVecStr(X.room))
		EW_(t, 0.2); break
	case 1:   // start of each case: bot in the room 120u out, human well away
		local c = XCases[X.case_]
		local out = SoloNorm(SoloFlat(X.room - (X.lift.floor + X.other.floor) * 0.5))
		local start = SoloFindFloor(X.room.x + out.x * 96, X.room.y + out.y * 96, X.room.z + 32, X.room.z - 64)
		if (start == null) start = X.room
		Solo.bot.SetOrigin(start + Vector(0, 0, 4)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		local hp = SoloFindFloor(X.room.x + out.x * 200, X.room.y + out.y * 200, X.room.z + 32, X.room.z - 96)
		Solo.human.SetOrigin((hp ? hp : start + out * 60) + Vector(0, 0, 4)); Solo.human.SetVelocity(Vector(0, 0, 0))
		EW_(t, 1.6); break
	case 2:
		local c = XCases[X.case_]
		local p = null, n = Vector(0, 0, 1)
		if (c.target == "room") p = X.room
		else if (c.target == "other") p = X.other.floor
		else if (c.target == "lift") p = X.lift.floor
		else {
			local l = c.target.find("other") == 0 ? X.other : X.lift
			if (c.target.find("ceiling") != null) { p = Vector(l.center.x, l.center.y, l.maxs.z + 20); n = Vector(0, 0, -1) }
			else {   // the side of the tube away from the room
				local away = SoloNorm(SoloFlat(l.floor - X.room))
				p = l.floor + away * 40 + Vector(0, 0, 50); n = away * -1
			}
		}
		SoloRadialDispatch({ cmd = "move_here", ent = -1, value = 0.0, pos = p, normal = n })
		EW_(t, 0.5); break
	case 3:
		if ((SoloPath.search != null || SoloBot.move != null) && t < X.until + 15) return
		local c = XCases[X.case_]
		local inOwn = SoloInLift(X.lift, Solo.bot), inOther = SoloInLift(X.other, Solo.bot)
		SoloTest(inOwn && !inOther, "exit_" + c.name + "_bot_in_own_tube", "bot " + SoloVecStr(Solo.bot.GetOrigin()))
		X.case_++
		if (X.case_ < XCases.len()) { X.stage = 1; X.until = t + 1.0 } else X.stage = 4
		break
	case 4:   // a ping far from the exit must stay a normal move
		local far = Solo.human.GetOrigin() + Vector(0, 0, 0)
		local l = SoloExitLiftFor(far + Vector(0, 0, 900), null)
		SoloTest(l == null, "exit_far_ping_not_redirected", "")
		X.stage = 30; break
	case 30: SoloServerCmd("quit"); X.stage = 100; break
	}
}
::EW_ <- function(t, s) { X.until = t + s; X.stage++ }
Solo.tickFns.append(XStep)

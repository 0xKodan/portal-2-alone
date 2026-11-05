// Interaction pings on mp_coop_laser_2: button_press, box_pickup, box_putdown, move ping on a closed door.
::Q <- { stage = 0, until = 0.0, btn = null, pressed = false, cubes0 = 0, cube = null, fbtn = null, door = null, side = null, wait0 = 0.0 }
::QW <- function(t, s) { Q.until = t + s; Q.stage++ }
::QCubes <- function() {
	local out = [], e = null
	while ((e = Entities.FindByClassname(e, "prop_weighted_cube")) != null) out.append(e)
	return out
}
::QOnPressed <- function() { Q.pressed = true }
::QIdle <- function() { return SoloPath.search == null && SoloBot.move == null && SoloUse.later.len() == 0 }
::QSig <- function(cmd, ent, pos, n) {
	SoloOnRadial(-1, format("signify %s %d 0.00 %.2f %.2f %.2f %.2f %.2f %.2f", cmd, ent, pos.x, pos.y, pos.z, n.x, n.y, n.z))
}
// floor spot about `dist` from p from which a straight walk reaches `to`
::QStart <- function(p, to, dists) {
	foreach (dist in dists) for (local i = 0; i < 16; i++) {
		local a = i * 3.14159265 / 8.0, c = p + Vector(cos(a), sin(a), 0) * dist
		local f = SoloFindFloor(c.x, c.y, p.z + 48, p.z - 120)
		if (f != null && SoloWalkable(f, to)) return f
	}
	return null
}
::QStep <- function(t) {
	if (!SoloSettled() || t < Q.until) return
	if (Q.stage < 100 && Time() > 220) { SoloTest(false, "use_watchdog", "stage " + Q.stage); SoloServerCmd("quit"); Q.stage = 100; return }
	switch (Q.stage) {
	case 0:   // ---- pedestal button
		Q.btn = Entities.FindByName(null, "button_1")
		Q.fbtn = Entities.FindByClassname(null, "prop_floor_button")
		Q.door = Entities.FindByClassname(null, "prop_testchamber_door")
		SoloLog("button " + Q.btn + " floor button " + Q.fbtn + (Q.fbtn ? " at " + SoloVecStr(Q.fbtn.GetOrigin()) : "") + " door " + Q.door + (Q.door ? " at " + SoloVecStr(Q.door.GetCenter()) : ""))
		EntFireByHandle(Q.btn, "AddOutput", "OnPressed !self:RunScriptCode:QOnPressed():0:-1", 0, null, null)
		Q.cubes0 = QCubes().len()
		local spot = SoloSpotNear(Q.btn.GetOrigin(), [36.0, 48.0, 64.0])
		local st = spot ? QStart(spot, spot, [140.0, 110.0, 80.0]) : null
		SoloLog("button press spot " + (spot ? SoloVecStr(spot) : "-") + " bot start " + (st ? SoloVecStr(st) : "-"))
		if (st == null) { SoloTest(false, "use_button_setup", "no start spot"); Q.stage = 30; break }
		Solo.bot.SetOrigin(st + Vector(0, 0, 4)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		QW(t, 0.6); break
	case 1:
		QSig("button_press", SoloEntIndex(Q.btn), Q.btn.GetCenter(), Vector(1, 0, 0))
		QW(t, 1.0); break
	case 2:
		if (!Q.pressed && t < Q.until + 12) return
		SoloTest(Q.pressed, "use_button_press", "bot at " + SoloVecStr(Solo.bot.GetOrigin()) + " cubes " + Q.cubes0 + " -> " + QCubes().len())
		QW(t, 3.0); break
	case 3:   // ---- pick up the cube the dropper released
		local best = null, bestD = 999999.0
		foreach (c in QCubes()) {
			local co = c.GetOrigin()
			if (co.z > -500) continue
			local d = (co - Solo.bot.GetOrigin()).Length()
			if (d < bestD) { bestD = d; best = c }
		}
		Q.cube = best
		SoloLog("cube to pick " + best + (best ? " at " + SoloVecStr(best.GetOrigin()) : ""))
		if (best == null) { SoloTest(false, "use_cube_found", ""); Q.stage = 30; break }
		QSig("box_pickup", SoloEntIndex(best), best.GetCenter(), Vector(0, 0, 1))
		QW(t, 1.0); break
	case 4:
		if (SoloUse.held == null && t < Q.until + 12) return
		SoloTest(SoloUse.held == Q.cube, "use_box_pickup", "held " + SoloUse.held)
		if (SoloUse.held == null) { Q.stage = 30; break }
		QW(t, 0.5); break
	case 5:   // ---- put-down moved to tests/use2.nut (the ping now drops in place); go on with the door
		Q.stage = 8; break
	case 500:
		if (Q.fbtn == null) { SoloTest(false, "use_floor_button_exists", ""); Q.stage = 8; break }
		local o = Q.fbtn.GetOrigin(), bf = SoloFindFloor(o.x, o.y, o.z + 40, o.z - 40)
		local st = QStart(bf ? bf : o, bf ? bf : o, [180.0, 140.0, 110.0])
		SoloLog("putdown: bot start " + (st ? SoloVecStr(st) : "-"))
		Q.until = t + 0.2; Q.stage = 51; break   // walk there with the cube (a long teleport breaks the grab)
	case 51:
		QSig("box_putdown", SoloEntIndex(Q.fbtn), Q.fbtn.GetOrigin() + Vector(0, 0, 2), Vector(0, 0, 1))
		Q.until = t + 1.0; Q.stage = 6; break
	case 6:
		if (SoloUse.held != null && t < Q.until + 15) return
		if (!QIdle() && t < Q.until + 15) return
		QW(t, 1.0); break
	case 7:
		local d = SoloFlat(Q.cube.GetOrigin() - Q.fbtn.GetOrigin()).Length()
		SoloTest(SoloUse.held == null && d < 32, "use_box_putdown_on_button", "cube " + SoloVecStr(Q.cube.GetOrigin()) + " button " + SoloVecStr(Q.fbtn.GetOrigin()) + " dist " + d)
		QW(t, 0.2); break
	case 8:   // ---- move ping on the closed exit door
		if (Q.door == null) { SoloTest(false, "use_door_exists", ""); Q.stage = 30; break }
		local c = Q.door.GetCenter(), f = SoloFlat(Q.door.GetForwardVector())
		SoloDoorsScan()
		SoloLog("door " + Q.door + " center " + SoloVecStr(c) + " fwd " + SoloVecStr(f) + " open=" + ((Q.door in SoloDoors) ? SoloDoors[Q.door] : "?"))
		// pick the side we stand on: the one with floor 160u out, preferring the chamber (closer to the bot)
		local best = null, bestD = 999999.0
		foreach (s in [1.0, -1.0]) {
			local p = c + f * (160 * s)
			local fl = SoloFindFloor(p.x, p.y, c.z + 40, c.z - 160)
			if (fl == null) continue
			local d = (fl - Solo.bot.GetOrigin()).Length()
			if (d < bestD) { bestD = d; best = s }
		}
		if (best == null) { SoloTest(false, "use_door_side", "no floor on either side"); Q.stage = 30; break }
		Q.side = f * best
		// the exit door is a team door (opens when both players are in the airlock): disable that for the test
		local mgr = null
		while ((mgr = Entities.FindByClassname(mgr, "logic_coop_manager")) != null)
			if (mgr.GetName().find("airlock_success") != null && (mgr.GetOrigin() - c).Length() < 200) { SoloLog("test: killing " + mgr.GetName()); EntFireByHandle(mgr, "Kill", "", 0, null, null) }
		local bp = c + Q.side * 120, bf = SoloFindFloor(bp.x, bp.y, c.z + 40, c.z - 160), hf = null
		foreach (hd in [200.0, 160.0]) {
			local hp = c + Q.side * hd
			hf = SoloFindFloor(hp.x, hp.y, c.z + 40, c.z - 200)
			if (hf != null) { SoloLog("human " + hd + "u from the door at " + SoloVecStr(hf)); break }
		}
		if (hf == null || bf == null) { SoloTest(false, "use_door_side", "no floor in front"); Q.stage = 30; break }
		Solo.human.SetOrigin(hf + Vector(0, 0, 4)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Solo.bot.SetOrigin(bf + SoloNorm(Vector(-Q.side.y, Q.side.x, 0)) * 40 + Vector(0, 0, 4)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		QW(t, 1.5); break
	case 9:
		local c = Q.door.GetCenter()
		local hit = c + Q.side * 6
		hit.z = c.z   // the human looks at the middle of the door
		local b = SoloBehindDoor({ pos = hit })
		SoloTest(b != null, "use_door_detected", b ? "behind " + SoloVecStr(b.dest) : "not detected")
		if (b == null) { Q.stage = 30; break }
		Q.dest <- b.dest
		QSig("move_here", -1, hit, Q.side)
		QW(t, 2.5); break
	case 10:
		if (SoloUse.wait == null && t < Q.until + 8) return
		SoloTest(SoloUse.wait != null, "use_door_bot_waits", "bot " + SoloVecStr(Solo.bot.GetOrigin()) + " door state " + SoloDoors[Q.door])
		if (SoloUse.wait == null) { Q.stage = 30; break }
		QW(t, 2.0); break
	case 11:
		SoloTest(SoloUse.wait != null && (Solo.bot.GetOrigin() - Q.dest).Length() > 60, "use_door_still_waiting_while_shut", "bot " + SoloVecStr(Solo.bot.GetOrigin()) + " door state " + SoloDoors[Q.door])
		EntFireByHandle(Q.door, "Open", "", 0, null, null)
		QW(t, 1.0); break
	case 12:
		if (SoloUse.wait != null && t < Q.until + 10) return
		local d = (Solo.bot.GetOrigin() - Q.dest).Length()
		SoloTest(SoloUse.wait == null && d < 48, "use_door_passed_after_open", "bot " + SoloVecStr(Solo.bot.GetOrigin()) + " dest " + SoloVecStr(Q.dest) + " d " + d)
		Q.stage = 30; break
	case 30: SoloServerCmdDelayed("quit", 0.3); Q.stage = 100; break
	}
}
Solo.tickFns.append(QStep)

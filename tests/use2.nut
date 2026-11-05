// mp_coop_laser_2: "put down" drops the carried cube in place (on a cube/floor button: its centre),
// and a swap hands carried cubes to the entity that now plays the carrying character.
::Q <- { stage = 0, until = 0.0, btn = null, cube = null, fbtn = null, pre = null }
::QW <- function(t, s) { Q.until = t + s; Q.stage++ }
::QIdle <- function() { return SoloPath.search == null && SoloBot.move == null && SoloUse.later.len() == 0 }
::QSig <- function(cmd, ent, pos, n) {
	SoloOnRadial(-1, format("signify %s %d 0.00 %.2f %.2f %.2f %.2f %.2f %.2f", cmd, ent, pos.x, pos.y, pos.z, n.x, n.y, n.z))
}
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
	if (Q.stage < 100 && Time() > 220) { SoloTest(false, "use2_watchdog", "stage " + Q.stage); SoloServerCmd("quit"); Q.stage = 100; return }
	switch (Q.stage) {
	case 0:   // press the button so the dropper releases a cube
		Q.btn = Entities.FindByName(null, "button_1")
		Q.fbtn = Entities.FindByClassname(null, "prop_floor_button")
		local spot = SoloSpotNear(Q.btn.GetOrigin(), [36.0, 48.0, 64.0])
		local st = QStart(spot, spot, [140.0, 110.0, 80.0])
		Solo.bot.SetOrigin(st + Vector(0, 0, 4)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		QW(t, 0.5); break
	case 1: QSig("button_press", SoloEntIndex(Q.btn), Q.btn.GetCenter(), Vector(1, 0, 0)); QW(t, 5.0); break
	case 2:   // pick it up
		if (!QIdle()) return
		local best = null, bestD = 999999.0
		local e = null
		while ((e = Entities.FindByClassname(e, "prop_weighted_cube")) != null) {
			if (e.GetOrigin().z > -500) continue
			local d = (e.GetOrigin() - Solo.bot.GetOrigin()).Length()
			if (d < bestD) { bestD = d; best = e }
		}
		Q.cube = best
		if (best == null) { SoloTest(false, "use2_cube_found", ""); Q.stage = 30; break }
		QSig("box_pickup", SoloEntIndex(best), best.GetCenter(), Vector(0, 0, 1))
		QW(t, 1.0); break
	case 3:
		if (SoloUse.held == null && t < Q.until + 12) return
		SoloTest(SoloUse.held == Q.cube, "use2_pickup", "")
		if (SoloUse.held == null) { Q.stage = 30; break }
		QW(t, 0.5); break
	case 4:   // ---- put down in place (no button around)
		Q.pre = Q.cube.GetOrigin()
		QSig("box_putdown", SoloEntIndex(Q.cube), Q.cube.GetCenter(), Vector(0, 0, 1))
		QW(t, 1.5); break
	case 5:
		local moved = SoloFlat(Q.cube.GetOrigin() - Q.pre).Length()
		SoloTest(SoloUse.held == null && moved < 40 && !SoloHolding(Q.cube), "use2_putdown_in_place", "cube moved " + moved + " (flat) held " + SoloUse.held + " bot " + SoloVecStr(Solo.bot.GetOrigin()))
		QSig("box_pickup", SoloEntIndex(Q.cube), Q.cube.GetCenter(), Vector(0, 0, 1))
		QW(t, 1.0); break
	case 6:
		if (SoloUse.held == null && t < Q.until + 10) return
		SoloTest(SoloUse.held == Q.cube, "use2_pickup_again", "")
		if (SoloUse.held == null) { Q.stage = 30; break }
		QW(t, 2.0); break
	case 7:   // ---- swap: the human (now playing the carrying character) must carry it
		SoloCmd_Swap()
		QW(t, 2.0); break
	case 8:
		local herr = SoloHoldErrorOf(Solo.human, Q.cube)
		SoloTest(herr < 44 && SoloUse.held == null, "use2_swap_cube_goes_to_human", "human hold err " + herr + " bot held " + SoloUse.held)
		QW(t, 2.0); break
	case 9:   // swap back: the bot carries it again
		SoloCmd_Swap()
		QW(t, 2.0); break
	case 10:
		SoloTest(SoloUse.held == Q.cube, "use2_swap_back_cube_goes_to_bot", "bot hold err " + SoloHoldError(Q.cube))
		if (SoloUse.held == null) { Q.stage = 30; break }
		// walk next to the floor button, look at it
		local o = Q.fbtn.GetOrigin(), bf = SoloFindFloor(o.x, o.y, o.z + 40, o.z - 40)
		Q.bf <- bf
		local spot = SoloSpotNear(bf, [52.0, 60.0])
		SoloLog("to floor button: spot " + SoloVecStr(spot))
		SoloBotCommandGoTo(spot)
		QW(t, 1.0); break
	case 11:
		if (!QIdle() && t < Q.until + 15) return
		SoloBotFace(Q.bf + Vector(0, 0, 8))
		QW(t, 1.0); break
	case 12:   // ---- put down over the button
		SoloLog("cube before put down " + SoloVecStr(Q.cube.GetOrigin()) + " button " + SoloVecStr(Q.fbtn.GetOrigin()))
		QSig("box_putdown", SoloEntIndex(Q.cube), Q.cube.GetCenter(), Vector(0, 0, 1))
		QW(t, 1.5); break
	case 13:
		local d = SoloFlat(Q.cube.GetOrigin() - Q.fbtn.GetOrigin()).Length()
		SoloTest(SoloUse.held == null && d < 16, "use2_putdown_on_button_centre", "dist " + d)
		Q.stage = 30; break
	case 30: SoloServerCmdDelayed("quit", 0.3); Q.stage = 100; break
	}
}
Solo.tickFns.append(QStep)

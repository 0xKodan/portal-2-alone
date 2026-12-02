// Interaction pings: buttons, cubes, "through this door".
//  - pedestal / under buttons (prop_button, prop_under_button): walk up, face it, Press input with the bot as activator
//    (so OnPressedBlue/Orange see the right colour)
//  - floor buttons: walk onto the button
//  - cubes: pick up = cube "Use" input with the bot as activator; drop = "cmd2 +use" (verified in tests/spike_use.nut;
//    a second Use input or ForceDropPhysObjects does NOT drop)
//  - a move ping that hits a door/panel means "the floor behind it": walk up, wait until it can pass, go

::SoloUse <- {
	held = null        // cube the bot is holding
	lostSince = 0.0    // held cube away from the hold point since (it lags behind turns)
	later = []         // [{ t, fn }]
	wait = null        // door pass: { dest, front, until, nextTry, door }
	reach = null       // armed pedestal press: { btn, until } - pressed the moment the bot gets within reach (mid-air too)
	laser = null       // pending look ping with a reflection cube
	chase = null       // pick-up order: { cube, until, tryT, planT, goal, searching, fails, failPos } (SoloUseChaseTick)
}

::SoloLater <- function(delay, fn) { SoloUse.later.append({ t = Time() + delay, fn = fn }) }

::SOLO_PEDESTAL_CLASSES <- ["prop_button", "prop_under_button"]
::SOLO_FLOOR_BUTTON_CLASSES <- ["prop_floor_button", "prop_floor_cube_button", "prop_floor_ball_button", "prop_under_floor_button"]
::SOLO_CUBE_CLASSES <- ["prop_weighted_cube", "prop_monster_box"]

::SoloIsClass <- function(e, list) {
	local c = e.GetClassname()
	foreach (x in list) if (c == x) return true
	return false
}

// Entity from the signify index, else the nearest entity of the given classes to `pos`
::SoloSigEntity <- function(sig, classes, radius) {
	if (sig.ent >= 0) foreach (cls in classes) {
		local e = SoloEntByIndex(sig.ent, cls)
		if (e != null) return e
	}
	local best = null, bestD = radius
	foreach (cls in classes) {
		local e = null
		while ((e = Entities.FindByClassnameWithin(e, cls, sig.pos, radius)) != null) {
			local d = (e.GetOrigin() - sig.pos).Length()
			if (d < bestD) { bestD = d; best = e }
		}
	}
	return best
}

// Floor spot `dist` from p (any direction) with a clear chest-high line to p, closest to the bot
::SoloSpotNear <- function(p, dists) {
	local from = Solo.bot.GetOrigin(), best = null, bestD = 999999.0
	foreach (dist in dists) {
		for (local i = 0; i < 16; i++) {
			local a = i * 3.14159265 / 8.0, c = p + Vector(cos(a), sin(a), 0) * dist
			local f = SoloFindFloor(c.x, c.y, p.z + 48, p.z - 120)
			if (f == null || SoloInHazard(f)) continue
			// no room for the body: inside or against an entity wall / a railing's player clip (mp_coop_bridge_catch:
			// the spot by the pedestal button landed in the railing's clip and the bot scraped along it)
			if (SoloInEntSolid(f + Vector(0, 0, SOLO_KNEE), SOLO_HALF)) continue
			if (SoloTrace(f + Vector(0, 0, 30), Vector(p.x, p.y, f.z + 30), SoloIgnore()).hit) continue
			local d = (f - from).Length()
			if (d < bestD) { bestD = d; best = f }
		}
		if (best != null) return best
	}
	return null
}

// Walk to `spot` (path search), then onArrive(). Fails with a HUD message.
::SoloBotGoThenDo <- function(spot, failMsg, onArrive) {
	SoloBotGoToThen(spot, [], function(ok) : (failMsg, onArrive) {
		if (!ok) { SoloHud(failMsg, 1.5); return }
		onArrive()
	})
}

// ---------------------------------------------------------------- buttons

::SoloBotPressButton <- function(btn) {
	if (SoloIsClass(btn, SOLO_FLOOR_BUTTON_CLASSES)) {
		// carrying a cube: "press" a floor button = put the cube on it
		local held = (SoloUse.held != null && SoloUse.held.IsValid() && SoloHolding(SoloUse.held)) ? SoloUse.held : SoloCubeHeldBy(Solo.bot)
		if (held != null) {
			SoloUse.held = held
			SoloLog("floor button " + btn + " while carrying " + held + " -> put the cube on it")
			SoloBotPutDown(btn.GetOrigin())
			return
		}
		local o = btn.GetOrigin()
		local f = SoloFindFloor(o.x, o.y, o.z + 40, o.z - 40)
		SoloLog("floor button " + btn + " -> stand on " + SoloVecStr(f ? f : o))
		SoloBotCommandGoTo(f ? f : o)
		SoloHud("봇: 바닥 버튼으로 이동", 1.0)
		return
	}
	local o = btn.GetOrigin(), target = btn.GetCenter()
	// Some buttons are only reachable in flight (fling past them and press at the top). Arm the press: the tick
	// presses it as soon as the bot's eyes come within reach, whether it walked there or is flying by.
	SoloUse.reach = { btn = btn, until = Time() + 20.0 }
	if (SoloBotCanReach(btn)) { SoloBotReachPress(); return }
	local spot = SoloSpotNear(o, [36.0, 48.0, 64.0])
	if (spot == null) {
		SoloHud("봇: 버튼 근처로 날아가면 누름", 2.0); return
	}
	SoloLog("pedestal button " + btn + " at " + SoloVecStr(o) + " -> spot " + SoloVecStr(spot))
	SoloHud("봇: 버튼 누르러 감", 1.0)
	SoloBotGoThenDo(spot, "봇이 버튼까지 못 감 - 근처로 날아가면 누름", function() : (btn, target) {
		if (!btn.IsValid()) return
		if ((Solo.bot.GetOrigin() - btn.GetOrigin()).Length() > 110) { SoloHud("봇이 버튼까지 못 감 - 근처로 날아가면 누름", 1.5); return }
		SoloUse.reach = null
		SoloBotFace(target)
		SoloLater(0.2, function() : (btn) {
			if (!btn.IsValid()) return
			EntFireByHandle(btn, "Press", "", 0, Solo.bot, Solo.bot)
			SoloLog("bot pressed " + btn)
			SoloHud("봇: 버튼 누름", 1.0)
		})
	})
}

// ---------------------------------------------------------------- cubes

// A held object floats about 70u in front of the eyes, along the view. "Close to the eyes" is not enough:
// a cube just put down at the bot's feet is close too.
::SOLO_HOLD_DIST <- 72.0
::SoloHoldErrorOf <- function(p, cube) {
	local hold = p.EyePosition() + SoloEyeDir(p == Solo.human ? "human" : "bot") * SOLO_HOLD_DIST
	return (cube.GetCenter() - hold).Length()
}
::SoloHoldError <- function(cube) { return SoloHoldErrorOf(Solo.bot, cube) }
// The cube a player is carrying, or null
::SoloCubeHeldBy <- function(p) {
	foreach (cls in SOLO_CUBE_CLASSES) {
		local e = null
		while ((e = Entities.FindByClassnameWithin(e, cls, p.EyePosition(), 140)) != null)
			if (SoloHoldErrorOf(p, e) < 44) return e
	}
	return null
}
::SoloHolding <- function(cube) {
	return cube != null && cube.IsValid() && SoloHoldError(cube) < 44
}

// Who holds what is re-checked every tick: the human can take the cube, it can fizzle, etc.
::SoloUseTrackHeld <- function(t) {
	local c = SoloUse.held
	if (c == null) return
	if (!c.IsValid()) { SoloUse.held = null; return }
	if (SoloHolding(c)) { SoloUse.lostSince = 0.0; return }
	if (SoloUse.lostSince == 0.0) { SoloUse.lostSince = t; return }
	if (t - SoloUse.lostSince > 1.0) { SoloLog("bot no longer holds " + c + " (hold err " + SoloHoldError(c) + ")"); SoloUse.held = null }
}

// placeAt (or null): set the cube down exactly there right after letting go. Dropped where it overlaps a
// floor button, the physics pops it up into the bot's face - which also looked like "still held".
::SoloBotDrop <- function(onDone, placeAt) {
	local cube = SoloUse.held
	SoloBotCmd("+use")
	SoloServerCmdDelayed("cmd2 -use", 0.1)
	if (placeAt != null) SoloLater(0.08, function() : (cube, placeAt) {
		if (cube == null || !cube.IsValid() || (cube.GetOrigin() - placeAt).Length() > 140) return
		cube.SetOrigin(placeAt + Vector(0, 0, 30))
		cube.SetVelocity(Vector(0, 0, 0))
		SoloLog("cube set down at " + SoloVecStr(placeAt))
	})
	// Then look level: a held cube follows the view up, a dropped one stays where it fell. (Checking right away
	// fails when the bot looks down at its feet: the hold point is then where the dropped cube lies.)
	SoloLater(0.15, function() {
		local a = SoloEyeAngles("bot")
		SoloBotCmd(format("setang -10 %.2f 0", a.y))
	})
	SoloLater(0.6, function() : (cube, onDone) {
		local ok = !SoloHolding(cube)
		if (ok) SoloUse.held = null
		SoloLog("bot drop " + cube + " ok=" + ok + (cube != null && cube.IsValid() ? " hold err " + SoloHoldError(cube) : ""))
		if (onDone != null) onDone(ok)
	})
}

// Pick up a cube = chase it until it is in hand. A cube covered in repulsion gel bounces all over the room: walking to a
// spot beside where it was when pinged and checking once on arrival (the old way) found it long gone. The chase
// (SoloUseChaseTick) re-aims the walk at where the cube is going to come down, grabs it the moment it comes within
// reach (in passing too), and only gives up after SOLO_CHASE_SECS, when the cube rests somewhere the bot cannot get
// to, or on a new command (SoloUseCancel).
::SOLO_CHASE_SECS <- 40.0
::SOLO_CHASE_REACH <- 120.0      // eye to cube centre for the Use input (SoloBotPickup's old arrival check was 130)
::SOLO_CHASE_DIRECT <- 700.0     // a straight walk without a path search within this flat distance
::SoloBotPickup <- function(cube) {
	if (SoloUse.held == cube && SoloHolding(cube)) { SoloHud("봇이 이미 들고 있음", 1.0); return }
	local go = function() : (cube) {
		if (!cube.IsValid()) return
		SoloLog("pickup " + cube + " at " + SoloVecStr(cube.GetOrigin()) + " v " + SoloVecStr(cube.GetVelocity()) + " -> chase")
		SoloHud("봇: 큐브 집으러 감", 1.0)
		::SoloReplanBudget = 1
		SoloBot.ledgeTries <- 0
		SoloUse.chase = { cube = cube, until = Time() + SOLO_CHASE_SECS, tryT = 0.0, planT = 0.0, goal = null,
			searching = false, searchT = 0.0, fails = 0, failPos = null,
			name = cube.GetName(), cls = cube.GetClassname(), respawns = 0,
			lastC = cube.GetCenter(), lastT = Time(), vel = Vector(0, 0, 0), catching = false }
	}
	if (SoloUse.held != null) SoloBotDrop(function(ok) : (go) { go() }, null)
	else go()
}

::SoloChaseEnd <- function(msg, why) {
	local c = SoloUse.chase
	SoloUse.chase = null
	if (msg != null) SoloHud(msg, 1.5)
	SoloLog("chase end: " + why)
	if (c != null && c.goal != null && SoloBot.move != null && SoloBot.move.goal == c.goal) {
		SoloBot.move = null
		SoloBotBrake()
	}
}

// Floor point where a cube is going to be: under it if it rests or rolls, where its fall comes down if it flies
// (the floor under the landing point, gravity 600). Null when that floor is a hazard or there is none.
// v: the cube's velocity as measured by the chase (SoloChaseVel) - a physics prop's GetVelocity() is always 0.
// A rolling cube / ball is led by about the time the bot needs to get there.
::SoloChaseLanding <- function(cube, v) {
	local o = cube.GetCenter()
	local f0 = SoloFindFloor(o.x, o.y, o.z, o.z - 2000)
	local fz = f0 != null ? f0.z : o.z - 64
	local h = o.z - fz - 16, tl = 0.0
	if (h > 8.0 || v.z > 40.0) {
		local disc = v.z * v.z + 2.0 * SOLO_GRAVITY * (h > 0 ? h : 0)
		tl = (v.z + sqrt(disc)) / SOLO_GRAVITY
	} else {   // rolling / sliding: ahead by the bot's walk time to it
		tl = SoloFlat(o - Solo.bot.GetOrigin()).Length() / 220.0
		if (tl < 0.25) tl = 0.25
		if (tl > 1.2) tl = 1.2
	}
	if (tl > 2.0) tl = 2.0
	local p = o + Vector(v.x, v.y, 0) * tl
	local f = SoloFindFloor(p.x, p.y, o.z + 8, fz - 256)
	if (f == null) f = SoloFindFloor(p.x, p.y, p.z + 512, fz - 256)   // lands on something higher than the cube is now
	if (f == null || SoloInHazard(f)) return f0 != null && !SoloInHazard(f0) ? f0 : null
	return f
}

// The cube's velocity from its own movement (smoothed): VScript's GetVelocity() on a physics prop is always 0, so every
// cube looked "at rest" - the chase never led a rolling ball and aimed where it had been.
::SoloChaseVel <- function(c, cube, t) {
	local cc = cube.GetCenter(), dt = t - c.lastT
	if (dt < 0.03) return
	local vi = (cc - c.lastC) * (1.0 / dt)
	if (vi.Length() > 3000.0) vi = Vector(0, 0, 0)   // teleported (through a portal, set down): start over
	c.vel = c.vel * 0.4 + vi * 0.6
	c.lastC = cc
	c.lastT = t
}

// A dropper's cube that fizzles (or is dissolved by the next drop / a catch-fail trigger) comes back as a NEW entity
// of the same name - the chase follows that one instead of ending with "cube gone" (mp_coop_start's catch room: the
// cube fell past, dissolved in the pit and the next one waited in the dropper while the bot stood idle).
::SOLO_CHASE_RESPAWNS <- 6
::SoloChaseReplacement <- function(c) {
	if (c.name == "" || c.respawns >= SOLO_CHASE_RESPAWNS) return null
	local e = null, best = null
	while ((e = Entities.FindByName(e, c.name)) != null)
		if (e.IsValid() && e.GetClassname() == c.cls && SoloCubeHeldBy(Solo.human) != e) { best = e; break }
	return best
}

// Floor spot beside the column a cube is falling (or about to fall) down, at the bot's level: stand there and grab it
// as it passes instead of running to where it lands (a pit, a dissolve trigger). Null when there is none.
::SoloChaseCatchSpot <- function(cc) {
	local from = SoloBotFloor(), o = Solo.bot.GetOrigin(), best = null, bestD = 999999.0
	foreach (dist in [44.0, 60.0, 76.0, 92.0]) {
		for (local i = 0; i < 16; i++) {
			local a = i * 3.14159265 / 8.0, p = Vector(cc.x + cos(a) * dist, cc.y + sin(a) * dist, from.z)
			local f = SoloFindFloor(p.x, p.y, from.z + 48, from.z - 48)
			if (f == null || SoloInHazard(f)) continue
			if (cc.z < f.z + 24) continue   // the cube is already below this floor
			if (SoloInEntSolid(f + Vector(0, 0, SOLO_KNEE), SOLO_HALF)) continue
			// a clear line from the chest and the eyes to the column (glass, railings in between)
			if (SoloTrace(f + Vector(0, 0, 40), Vector(cc.x, cc.y, f.z + 40), SoloIgnore()).hit) continue
			if (SoloTrace(f + Vector(0, 0, 64), Vector(cc.x, cc.y, f.z + 64), SoloIgnore()).hit) continue
			local d = (f - o).Length()
			if (d < bestD) { bestD = d; best = f }
		}
		if (best != null) return best
	}
	return null
}

::SoloUseChaseTick <- function(t) {
	local c = SoloUse.chase
	if (c == null || !Solo.ready) return
	if (!("vel" in c)) { SoloChaseEnd(null, "old chase (script reload)"); return }
	local cube = c.cube
	if (cube == null || !cube.IsValid()) {
		local nc = SoloChaseReplacement(c)
		if (nc == null) { SoloChaseEnd("큐브가 사라짐", "cube gone"); return }
		c.respawns++
		c.cube = nc; cube = nc
		c.lastC = nc.GetCenter(); c.lastT = t; c.vel = Vector(0, 0, 0)
		c.until = t + SOLO_CHASE_SECS
		c.fails = 0; c.failPos = null; c.planT = 0.0
		SoloLog("chase: cube replaced by " + nc + " at " + SoloVecStr(nc.GetCenter()) + " - following it")
		SoloHud("봇: 새 큐브를 기다림", 1.0)
	}
	SoloChaseVel(c, cube, t)
	if (SoloHolding(cube)) {
		SoloUse.held = cube
		SoloChaseEnd("봇: 큐브 집음", "bot holds " + cube)
		return
	}
	if (SoloCubeHeldBy(Solo.human) == cube) { SoloChaseEnd("사람이 큐브를 들고 있음", "the human holds it"); return }
	if (t > c.until) { SoloChaseEnd("봇이 큐브를 못 잡음 (시간 초과)", "timeout"); return }
	if (t < c.tryT) return   // a Use just went out: a second one before the grab shows would drop the cube again

	// within reach (also in passing, mid-air): grab it
	local eye = Solo.bot.EyePosition(), cc = cube.GetCenter(), d = (cc - eye).Length()
	if (d < 300) SoloBotFace(cc)
	if (d < SOLO_CHASE_REACH) {
		local tr = SoloTrace(eye, cc, Solo.bot)
		if (!tr.hit || (tr.pos - cc).Length() < 32) {
			c.tryT = t + 0.6
			EntFireByHandle(cube, "Use", "", 0, Solo.bot, Solo.bot)
			SoloLog(format("chase: Use at %.0fu, cube v %s", d, SoloVecStr(c.vel)))
			return
		}
	}

	// walk toward where it comes down
	if (c.searching && SoloPath.search == null && SoloBot.pending == null && t > c.searchT) c.searching = false   // its onDone never came
	if (SoloPath.search != null || c.searching) return
	if (!SoloSettled() || ::SoloBotFlung != 0.0) return
	if (t < c.planT) return
	// Falling, or hanging still above a floor it does not rest on (held in a dropper, on a prop): wait beside its
	// column at the bot's level and grab it as it passes. Without such a spot a hanging cube is waited for (where it
	// would land may be a pit), a falling one chased to its landing.
	local v = c.vel, land = null
	local f0 = SoloFindFloor(cc.x, cc.y, cc.z, cc.z - 2000)
	local falling = v.z < -120.0
	local hanging = !falling && v.Length() < 40.0 && (f0 == null || cc.z - f0.z > 44.0)
	local was = c.catching
	c.catching = false
	if (falling || hanging) {
		land = SoloChaseCatchSpot(cc)
		if (land != null) c.catching = true
		else if (hanging) { c.planT = t + 0.3; return }
	}
	if (c.catching && !was) SoloLog("chase: catch beside its column at " + SoloVecStr(land) + (falling ? " (falling)" : " (hanging)"))
	if (land == null) land = SoloChaseLanding(cube, v)
	if (land == null) { c.planT = t + 0.3; return }   // over a pit / hazard right now: wait for it to come back
	local o = Solo.bot.GetOrigin()
	local moving = v.Length() > 60.0
	// right under it already (or at the catch spot): stand still and let it come
	if (SoloFlat(land - o).Length() < 24.0) {
		if (SoloBot.move != null && SoloBot.move.goal == c.goal) { SoloBot.move = null; SoloBotBrake() }
		c.planT = t + 0.1
		if (!c.catching && !moving && d >= SOLO_CHASE_REACH) {   // resting out of reach right above the bot (on a ledge)
			c.fails++
			if (c.fails > 20) SoloChaseEnd("큐브가 너무 멀리 있음", "rests out of reach above")
		}
		return
	}
	// the current walk still heads close enough to it
	if (SoloBot.move != null && c.goal != null && SoloBot.move.goal == c.goal && (c.goal - land).Length() < (moving ? 40.0 : 24.0)) return
	if (SoloBot.move != null && SoloBot.move.goal != c.goal) return   // something else moves the bot
	c.goal = land
	local from = SoloBotFloor()
	if (SoloFlat(land - from).Length() < SOLO_CHASE_DIRECT && fabs(land.z - from.z) <= SOLO_STEP_UP + 2 && SoloWalkable(from, land)) {
		c.planT = t + 0.15
		SoloBotFollow([{ pos = from, type = "walk", portal = null }, { pos = land, type = "walk", portal = null }], land,
			function(ok) : (c) { if (!ok && SoloUse.chase == c) c.planT = Time() + 0.3 })
		return
	}
	// not a straight walk: path search (slow - the cube has moved on by then; the chase re-aims after it)
	if (c.failPos != null && (c.failPos - land).Length() < 48.0 && !moving) {
		if (c.fails >= 3) { SoloChaseEnd("봇이 큐브까지 못 감", "no way to the resting cube"); return }
	}
	c.searching = true
	c.searchT = t + 3.0
	c.planT = t + (moving ? 0.8 : 0.3)
	SoloLog("chase: path to " + SoloVecStr(land) + (moving ? " (cube moving)" : ""))
	SoloBotGoToThen(land, [], function(ok) : (c, land) {
		if (SoloUse.chase != c) return
		c.searching = false
		if (!ok) { c.fails++; c.failPos = land; c.planT = Time() + 0.3 }
	})
	if (SoloBot.move != null) { c.goal = SoloBot.move.goal; c.searching = false }
	else if (SoloPath.search == null && SoloBot.pending == null) c.searching = false
}
Solo.tickFns.append(SoloUseChaseTick)

// Countdown ping (3, 2, 1 - "go" 3 s after the ping): things the two players must work at the same moment - the
// circuit breaker levers of mp_coop_teambts (func_door_rotating "...push_button_knob": both down together open the
// turret door) or the pedestal buttons of mp_coop_fling_crushers. The levers cannot be pinged directly. The bot takes
// the one the human is not at (the nearest to the bot), walks up and works it when the countdown reaches zero.
::SOLO_COUNTDOWN_SECS <- 3.0
::SoloCountdownForce <- null   // the lever / button the next SoloBotCountdown must work (set by the action stack)
::SoloCountdownTargets <- function() {
	local out = [], e = null
	while ((e = Entities.FindByClassname(e, "func_door_rotating")) != null)
		if (e.GetName().find("push_button_knob") != null) out.append({ ent = e, lever = true })
	foreach (cls in SOLO_PEDESTAL_CLASSES) {
		e = null
		while ((e = Entities.FindByClassname(e, cls)) != null) out.append({ ent = e, lever = false })
	}
	return out
}
// A countdown ping on anything else (a portalable wall/floor): the bot fires a portal there at zero - e.g. the human
// keeps falling through a portal loop on one side while the bot must put the exit on the other side at the right
// moment. Fired from the bot's own spot when it sees the point (assist fire would wait for the falling human to land).
::SoloBotCountdownFire <- function(sig, secs) {
	sig = SoloSigOnPortal(sig)
	local ping = SoloSigPing(sig), go = Time() + secs
	local slot = SoloSigSlot(sig)
	SoloBotFace(ping.pos)
	SoloLog("countdown -> portal " + slot + " at " + SoloVecStr(ping.pos) + " in " + secs + " s")
	SoloHud("봇: 0에 포탈 " + (slot + 1) + " 발사", 1.5)
	SoloLater(secs - 0.15, function() : (slot, ping) {
		local eye = Solo.bot.EyePosition(), aimAt = ping.pos + ping.normal * 1.5
		local tr = SoloTrace(eye, aimAt, Solo.bot)
		local sees = tr.frac >= 0.99 || (tr.pos - aimAt).Length() <= 8
		local was = Solo.assist
		if (sees) Solo.assist = false
		SoloBotFire(slot, ping)
		Solo.assist = was
	})
}

::SoloBotCountdown <- function(sig, secs) {
	// at a lever / button (the ping lands on or next to one): work it at zero; anywhere else: a portal at zero
	local near = false
	foreach (c in SoloCountdownTargets()) if ((c.ent.GetCenter() - sig.pos).Length() < 160) near = true
	if (!near) { SoloBotCountdownFire(sig, secs); return }
	local go = Time() + secs
	local hp = Solo.human.GetOrigin(), bp = Solo.bot.GetOrigin()
	// the human's own: the one closest to the human, when within reach
	local mine = null, mineD = 140.0
	foreach (c in SoloCountdownTargets()) { local d = (c.ent.GetOrigin() - hp).Length(); if (d < mineD) { mineD = d; mine = c.ent } }
	local pick = null, pickD = 1200.0
	foreach (c in SoloCountdownTargets()) {
		if (c.ent == mine) continue
		local d = (c.ent.GetOrigin() - bp).Length()
		if (d < pickD) { pickD = d; pick = c }
	}
	// the action stack names the exact lever / button (the ping's own target) - that one, not a guess
	if (::SoloCountdownForce != null) {
		foreach (c in SoloCountdownTargets()) if (c.ent == ::SoloCountdownForce) pick = c
		::SoloCountdownForce = null
	}
	if (pick == null) { SoloHud("봇: 카운트다운에 맞춰 쓸 레버/버튼이 근처에 없음", 1.5); return }
	local t = pick.ent, lever = pick.lever, target = t.GetCenter()
	SoloLog("countdown -> " + (lever ? "lever " : "button ") + t + " (human's: " + mine + ")")
	SoloHud(lever ? "봇: 0에 레버를 당김" : "봇: 0에 버튼을 누름", 1.5)
	local work = function() : (t, lever, target) {
		if (!t.IsValid()) return
		SoloBotFace(target)
		local fire = function() : (t, lever) {
			if (!t.IsValid()) return
			EntFireByHandle(t, lever ? "Use" : "Press", "", 0, Solo.bot, Solo.bot)
			SoloLog("countdown: bot " + (lever ? "pulled " : "pressed ") + t)
		}
		return fire
	}
	local o = t.GetOrigin()
	local near = (Solo.bot.EyePosition() - target).Length() < 80
	local arrive = function() : (go, t, lever, target, work) {
		if (!t.IsValid()) return
		if ((Solo.bot.EyePosition() - target).Length() > 110) { SoloHud("봇이 레버/버튼까지 못 감", 1.5); return }
		local fire = work()
		local left = go - Time()
		if (left < 0.25) left = 0.25   // late: as soon as it faces it (the lever stays down ~1 s)
		SoloLater(left, fire)
	}
	if (near) { arrive(); return }
	local spot = SoloSpotNear(Vector(o.x, o.y, o.z), [36.0, 48.0, 64.0])
	if (spot == null) { SoloHud("봇: 레버/버튼 앞에 설 곳이 없음", 1.5); return }
	SoloBotGoThenDo(spot, "봇이 레버/버튼까지 못 감", arrive)
}

// The lever the ping is at (the ping menu's "pull the lever", mod/scripts/radialmenu.txt): the knob itself, the lever
// model on it, or the nearest knob within 96 of the point
::SoloSigLever <- function(sig) {
	if (sig.ent >= 0) {
		local e = SoloEntAnyByIndex(sig.ent)
		if (e != null) {
			if (e.GetClassname() == "func_door_rotating" && e.GetName().find("push_button_knob") != null) return e
			local p = e.GetMoveParent()
			if (p != null && p.GetClassname() == "func_door_rotating" && p.GetName().find("push_button_knob") != null) return p
		}
	}
	local best = null, bestD = 96.0
	foreach (c in SoloCountdownTargets()) {
		if (!c.lever) continue
		local d = (c.ent.GetCenter() - sig.pos).Length()
		if (d < bestD) { bestD = d; best = c.ent }
	}
	return best
}
// The levers' boxes for the plugin's ping menu (solo_radial_lever): aimed at, the menu is the lever's own
// (radialmenu.txt "Entity.SoloLever") and the ping is "pull the lever" (lever_pull) with the lever icon. A little
// bigger than the knob, so the menu does not flicker off its thin handle (sent once, with the faith plates: bot.nut).
::SOLO_LEVER_MENU_MARGIN <- 8.0
::SoloSendLeverTargets <- function() {
	foreach (c in SoloCountdownTargets()) {
		if (!c.lever) continue
		local e = c.ent, o = e.GetOrigin(), f = e.GetForwardVector(), l = e.GetLeftVector(), u = e.GetUpVector()
		local m = SOLO_LEVER_MENU_MARGIN, lo = e.GetBoundingMins(), hi = e.GetBoundingMaxs()
		SoloServerCmd(format("cmd1 solo_radial_lever %.3f %.3f %.3f %.5f %.5f %.5f %.5f %.5f %.5f %.5f %.5f %.5f %.2f %.2f %.2f %.2f %.2f %.2f",
			o.x, o.y, o.z, f.x, f.y, f.z, l.x, l.y, l.z, u.x, u.y, u.z, lo.x - m, lo.y - m, lo.z - m, hi.x + m, hi.y + m, hi.z + m))
	}
}
// walk up to the lever and pull it (Use, the bot as the activator)
::SoloBotPullLever <- function(knob) {
	local target = knob.GetCenter()
	SoloLog("pull lever " + knob)
	local pull = function() : (knob, target) {
		if (!knob.IsValid()) return
		if ((Solo.bot.EyePosition() - target).Length() > 110) { SoloHud("봇이 레버까지 못 감", 1.5); return }
		SoloBotFace(target)
		SoloLater(0.2, function() : (knob) { if (knob.IsValid()) { EntFireByHandle(knob, "Use", "", 0, Solo.bot, Solo.bot); SoloLog("bot pulled " + knob) } })
		SoloHud("봇: 레버 당김", 1.0)
	}
	if ((Solo.bot.EyePosition() - target).Length() < 80) { pull(); return }
	local o = knob.GetOrigin()
	local spot = SoloSpotNear(Vector(o.x, o.y, o.z), [36.0, 48.0, 64.0])
	if (spot == null) { SoloHud("봇: 레버 앞에 설 곳이 없음", 1.5); return }
	SoloHud("봇: 레버 당기러 감", 1.0)
	SoloBotGoThenDo(spot, "봇이 레버까지 못 감", pull)
}
// In a room with levers (two pulled together; the stack itself is taught in mp_coop_race_2, mapfix): a four-step hint while the human is near a lever, following the action
// stack - N (on) -> countdown ping (a wait) -> look ping at a lever -> N (run). Over once a stack has
// run; a cleared stack starts it over.
::SoloLeverHint <- { levers = null, shown = "", done = false, next = 0.0 }
::SOLO_LEVER_HINT_DIST <- 128.0
::SOLO_LEVER_HINTS <- {   // [caption, key binding]
	on = ["행동 쌓기", "solo_stack"],
	cd = ["카운트다운 핑: 기다리기 (휠로 1~9초)", "+mouse_menu"],
	lever = ["레버를 보고 핑: 레버 당기기", "+mouse_menu"],
	run = ["행동 실행", "solo_stack"]
}
::SoloLeverHintTick <- function(t) {
	local h = SoloLeverHint
	if (!Solo.ready || t < h.next) return
	h.next = t + 0.3
	if (h.levers == null) { h.levers = []; foreach (c in SoloCountdownTargets()) if (c.lever) h.levers.append(c.ent) }
	if (h.levers.len() == 0) return
	if (SoloStack.run != null && SoloStack.run.items.len() > 0) h.done = true
	local want = ""
	if (!h.done) {
		local near = false
		foreach (e in h.levers) if (e.IsValid() && (e.GetCenter() - Solo.human.EyePosition()).Length() < SOLO_LEVER_HINT_DIST) near = true
		if (near) {
			if (!SoloStack.on) want = "on"
			else {
				want = "cd"
				foreach (it in SoloStack.items) {
					if (it.cmd == "countdown" && want == "cd") want = "lever"
					else if (want == "lever" && SoloSigPullsLever(it)) want = "run"
				}
			}
		}
	}
	if (want == h.shown) return
	if (h.shown != "") SoloHintEnd("solo_hint_lever_" + h.shown)
	h.shown = want
	if (want != "") SoloHint("solo_hint_lever_" + want, SOLO_LEVER_HINTS[want][0], SOLO_LEVER_HINTS[want][1])
}
Solo.tickFns.append(SoloLeverHintTick)

::SoloIsReflectCube <- function(e) {
	return e != null && e.IsValid() && e.GetModelName().tolower().find("reflection") != null
}

::SoloLaserBends <- 0   // look pings that bent a beam onto the pinged spot
::SoloLaserRequest <- 0
::SoloLaserProbe <- function(job) {
	local args = ""
	local e = null
	while ((e = Entities.FindByClassname(e, "env_portal_laser")) != null) args += " " + SoloEntIndex(e)
	job.beams = []
	::SoloLaserRequest++
	job.request = ::SoloLaserRequest
	local request = job.request
	if (args == "") { SoloLaserSampleDone(request); return }
	SoloServerCmd("cmd1 solo_laser_probe " + request + args)
	SoloLater(0.5, function() : (request) { SoloLaserSampleDone(request) })
}

::SoloLaserSample <- function(request, reflector, sx, sy, sz, ex, ey, ez) {
	local job = SoloUse.laser
	if (job == null || job.request != request) return
	local start = Vector(sx, sy, sz), end = Vector(ex, ey, ez), delta = end - start
	if (delta.Length() > 1.0) job.beams.append({ start = start, delta = delta, reflector = reflector })
}

::SoloLaserClosest <- function(beam, pos) {
	local t = SoloDot(pos - beam.start, beam.delta) / SoloDot(beam.delta, beam.delta)
	return beam.start + beam.delta * (t < 0 ? 0.0 : (t > 1 ? 1.0 : t))
}

::SoloLaserFinish <- function(message) {
	SoloUse.laser = null
	SoloLog("laser aim: " + message)
	SoloHud(message, 1.2)
}

// The laser entity only knows its beam up to the first portal (mp_coop_separation_1: the emitter fires into a floor
// portal and the beam comes out across the glass to the bot's side - the probe saw only the part above the floor,
// far from the cube, and the look ping just turned the bot). A beam ending on an open portal goes on out of its
// partner: carried over by the portal pair, then traced (engine: solid + moveable, so it goes through glass and
// gratings like a laser and stops at cubes and doors).
::SOLO_LASER_MASK <- 0x1 | 0x4000
::SoloLaserPortalAt <- function(beam) {
	local end = beam.start + beam.delta
	foreach (p, k in SoloPortal.info) {
		if (!k.open || !p.IsValid()) continue
		local f = p.GetForwardVector(), v = end - p.GetOrigin()
		if (fabs(SoloDot(v, f)) > 8.0 || SoloDot(beam.delta, f) >= 0) continue
		if (fabs(SoloDot(v, p.GetLeftVector())) > 40.0 || fabs(SoloDot(v, p.GetUpVector())) > 64.0) continue
		local q = SoloPortalOfGroup(k.group, 1 - k.idx)
		if (q == null || !q.IsValid() || !SoloPortal.info[q].open) continue
		return [p, q]
	}
	return null
}
// a vector from portal p's frame into q's (in through the front of p = out of the front of q, turned around its up)
::SoloLaserThrough <- function(p, q, v) {
	return q.GetForwardVector() * -SoloDot(v, p.GetForwardVector()) + q.GetLeftVector() * -SoloDot(v, p.GetLeftVector())
		+ q.GetUpVector() * SoloDot(v, p.GetUpVector())
}
// Look ping on an open portal p: the laser receiver (or relay) the partner q faces, as [its image behind p, its centre].
// mp_coop_tripleaxis: the cube on the ceiling beam has to send it into the wall portal, and the receiver stands
// straight out of the partner high up - aiming at the near portal's centre alone sent the beam too high or off line.
::SoloLaserGoalBehind <- function(p) {
	if (!(p in SoloPortal.info) || !SoloPortal.info[p].open) return null
	local k = SoloPortal.info[p], q = SoloPortalOfGroup(k.group, 1 - k.idx)
	if (q == null || !q.IsValid() || !SoloPortal.info[q].open) return null
	local qo = q.GetOrigin(), qf = q.GetForwardVector(), best = null, bestCos = 0.7
	foreach (cls in ["prop_laser_catcher", "prop_laser_relay"]) {
		local e = null
		while ((e = Entities.FindByClassname(e, cls)) != null) {
			local c = e.GetCenter(), v = c - qo, d = v.Length()
			if (d < 16.0 || d > 4096.0) continue
			local cs = SoloDot(v, qf) / d
			if (cs <= bestCos || SoloTrace(qo + qf * 4.0, c, Solo.bot).frac < 0.97) continue
			best = c
			bestCos = cs
		}
	}
	if (best == null) return null
	local image = p.GetOrigin() + SoloLaserThrough(q, p, best - qo)
	SoloLog("laser aim: portal ping " + p + " -> receiver at " + SoloVecStr(best) + " beyond " + q + ", aim at its image " + SoloVecStr(image))
	return [image, best]
}

::SoloLaserExtend <- function(job, i, done) {
	local request = job.request
	for (; i < job.beams.len() && i < 8; i++) {
		local beam = job.beams[i], pq = SoloLaserPortalAt(beam)
		if (pq == null) continue
		local p = pq[0], q = pq[1], end = beam.start + beam.delta
		local dir = SoloNorm(SoloLaserThrough(p, q, SoloNorm(beam.delta)))
		local from = q.GetOrigin() + SoloLaserThrough(p, q, end - p.GetOrigin()) + dir * 2.0, to = from + dir * 4096.0
		local next = i + 1
		local add = function(hit) : (job, beam, from, done, next, request, p, q) {
			if (SoloUse.laser != job || job.request != request) return
			if ((hit - from).Length() > 1.0) {
				job.beams.append({ start = from, delta = hit - from, reflector = beam.reflector })
				SoloLog("laser aim: beam goes through " + p + " -> out of " + q + " at " + SoloVecStr(from) + " to " + SoloVecStr(hit))
			}
			SoloLaserExtend(job, next, done)
		}
		if (::SoloShotEngine == false) { add(SoloTrace(from, to, Solo.bot).pos); return }
		local req = { kind = "laser", cb = null, done = false }
		req.cb = function(ok, hit) : (req, from, to, add) {
			if (req.done) return
			req.done = true
			add(ok ? hit : SoloTrace(from, to, Solo.bot).pos)
		}
		::SoloShotReq = req
		SoloServerCmd(format("cmd1 solo_shottrace %d %.2f %.2f %.2f %.2f %.2f %.2f %d", Solo.bot.entindex(), from.x, from.y, from.z,
			to.x, to.y, to.z, SOLO_LASER_MASK))
		SoloLater(0.6, function() : (req) {
			if (req.done) return
			if (::SoloShotReq == req) ::SoloShotReq = null
			req.cb(false, null)
		})
		return
	}
	done()
}

::SoloLaserSampleDone <- function(request) {
	local job = SoloUse.laser
	if (job == null || job.request != request) return
	if ("extending" in job && job.extending) return   // (the probe's fallback timer, while the beam is still followed)
	if (!("extended" in job) || job.extended != request) {
		job.extended <- request
		job.extending <- true
		SoloLaserExtend(job, 0, function() : (job, request) {
			job.extending = false
			if (SoloUse.laser == job && job.request == request) SoloLaserSampleDone(request)
		})
		return
	}
	job.request = 0
	local cube = job.cube
	if (SoloUse.held != cube || !SoloHolding(cube)) { SoloLog("laser aim: the bot no longer holds " + cube); SoloUse.laser = null; return }
	local c = cube.GetCenter(), best = null, bestBeam = null, nearest = 128.0
	local goal = ("goal" in job) ? job.goal : job.target
	local reflected = false, out = null, outDist = 64.0
	foreach (beam in job.beams) {
		if (beam.reflector == job.index) {
			reflected = true
			if ((SoloLaserClosest(beam, goal) - goal).Length() < job.slack) {
				::SoloLaserBends++   // (map hints: mapfix/mp_coop_fan.nut)
				SoloLaserFinish("봇: 레이저를 그쪽으로 굴절")
				return
			}
			// the beam leaving the cube itself (not its continuation out of a portal): where it really goes
			local d = (beam.start - c).Length()
			if (d < outDist) { out = beam; outDist = d }
			continue
		}
		local p = SoloLaserClosest(beam, c), d = (p - c).Length()
		if (d >= nearest || (d > 1.0 && SoloTrace(c, p, Solo.bot).hit)) continue
		best = p
		bestBeam = beam
		nearest = d
	}
	if (job.point == null) {
		if (best == null) {
			local parts = ""
			foreach (b in job.beams) parts += " [" + SoloVecStr(b.start) + " -> " + SoloVecStr(b.start + b.delta) + " r" + b.reflector + "]"
			// The cube swings in front of the bot: a beam close to the bot but behind or beside it is out of reach
			// until the bot turns toward it (mp_coop_tripleaxis: the bot walked off facing away from the ceiling beam).
			if (!job.turned) {
				local eyePos = Solo.bot.EyePosition(), near = null, nearD = 256.0
				foreach (b in job.beams) {
					if (b.reflector == job.index) continue
					local p = SoloLaserClosest(b, eyePos), d = SoloFlat(p - eyePos).Length()
					if (d < 24.0 || d >= nearD || SoloTrace(eyePos, p, Solo.bot).hit) continue
					near = p
					nearD = d
				}
				if (near != null) {
					job.turned = true
					SoloLog("laser aim: no beam at the cube " + SoloVecStr(c) + " - turn to the beam at " + SoloVecStr(near) + ";" + parts)
					SoloBotCmd(format("setang %.2f %.2f 0", SoloEyeAngles("bot").x, SoloVecAng(SoloFlat(near - eyePos))[1]))
					SoloLater(0.8, function() : (job) { if (SoloUse.laser == job) SoloLaserProbe(job) })
					return
				}
			}
			SoloLog("laser aim: no beam within 128u of the cube " + SoloVecStr(c) + " - just look; beams:" + parts)
			SoloUse.laser = null; SoloLookAt(job.sig, job.target); return
		}
		if (!SoloSettled() || !SoloOnGround(Solo.bot)) { SoloLaserFinish("봇: 착지한 뒤에 레이저 조준 가능"); return }
		SoloBotStop()
		SoloUse.laser = job
		// A cube sends the beam out level from its own height. On a steep (falling or rising) beam the cube can sit at
		// any height along it, so hold it at the target's height; a level beam fixes the height itself.
		local dl = bestBeam.delta.Length()
		job.steep = fabs(bestBeam.delta.z) > 0.7 * dl
		if (job.steep) {
			local t = (job.target.z - bestBeam.start.z) / bestBeam.delta.z
			t = t < 0.0 ? 0.0 : (t > 1.0 ? 1.0 : t)
			best = bestBeam.start + bestBeam.delta * t
		}
		job.point = best
		SoloLog("laser aim: beam at " + SoloVecStr(best) + (job.steep ? " (steep: hold at the target's height)" : "") + " -> " + SoloVecStr(job.target))
	}
	if (job.attempt >= 8 || best == null) {
		SoloLaserFinish(reflected ? "봇: 레이저가 핑 위치에 닿지 않음" : "봇: 큐브에 레이저가 닿지 않음")
		return
	}

	// A carried cube stays upright. Set the view pitch for beam height and the cube's yaw for the target.
	// Turning also swings the cube around the bot, so measure the new hold position before moving.
	// Once the cube bends the beam, steer by the bent beam itself (its real direction and height).
	local point = job.point, aim = SoloFlat(job.target - point), fwd = SoloFlat(cube.GetForwardVector())
	if (out != null) {
		aim = SoloFlat(job.target - out.start)
		fwd = SoloFlat(out.delta)
	}
	if (aim.Length() < 8.0 || fwd.Length() < 0.1) { SoloLaserFinish("봇: 레이저 방향을 잡을 수 없음"); return }
	local eye = SoloEyeAngles("bot")
	local yawError = SoloVecAng(aim)[1] - SoloVecAng(fwd)[1]
	if (yawError > 180) yawError -= 360
	if (yawError < -180) yawError += 360
	// Close to the floor, intersect the bottom half of the cube instead of
	// driving the grip into the floor to align the two centres.
	local wantedZ = point.z + 12.0, nowZ = c.z
	if (job.steep) {
		wantedZ = job.target.z
		if (out != null) nowZ = out.start.z   // (the bent beam's own height, not the cube centre's)
	}
	local height = sin(eye.x / SOLO_DEG) + (nowZ - wantedZ) / SOLO_HOLD_DIST
	height = height < -0.8 ? -0.8 : (height > 0.8 ? 0.8 : height)
	local pitch = atan2(height, sqrt(1.0 - height * height)) * SOLO_DEG
	local angles = format("setang %.2f %.2f 0", pitch, eye.y + yawError)
	job.attempt++
	SoloLog("laser aim: step " + job.attempt + " cube " + SoloVecStr(c) + " eye " + SoloVecStr(eye)
		+ (out != null ? " bent " + SoloVecStr(out.start) + " dir " + SoloVecStr(SoloNorm(out.delta)) : "") + " -> " + angles)
	local zTol = job.steep ? 3.0 : 6.0
	if (fabs(yawError) >= 1.0 || (fabs(nowZ - wantedZ) > zTol && fabs(pitch - eye.x) > 1.0)) {
		SoloBotCmd(angles)
		// the held cube trails the view: let it settle before measuring again (0.4 s read it mid-swing and the
		// corrections overshot back and forth)
		SoloLater(0.8, function() : (job) { if (SoloUse.laser == job) SoloLaserProbe(job) })
		return
	}

	local origin = Solo.bot.GetOrigin(), shift = SoloFlat(point - c)
	if (shift.Length() < 5.0 || shift.Length() > 160.0) {
		SoloLaserFinish(reflected ? "봇: 레이저가 핑 위치에 닿지 않음" : "봇: 큐브에 레이저가 닿지 않음")
		return
	}
	local dest = origin + shift
	local floor = SoloFindFloor(dest.x, dest.y, origin.z + 16, origin.z - 16)
	if (floor == null || SoloInHazard(floor) || !SoloWalkableWide(origin, floor)) {
		SoloLaserFinish("봇: 레이저에 큐브를 맞출 자리가 없음")
		return
	}
	SoloBotFollow([{ pos = floor, type = "walk", portal = null, arrive = 4.0 }], floor, function(ok) : (job, angles) {
		if (SoloUse.laser != job) return
		if (!ok) { SoloLaserFinish("봇: 레이저에 큐브를 맞출 수 없음"); return }
		SoloBotCmd(angles)
		SoloLater(0.5, function() : (job) { if (SoloUse.laser == job) SoloLaserProbe(job) })
	})
	job.move = SoloBot.move
	job.move.keepFacing <- true
}

// "Put down" ping: the human looks at the cube the bot carries -> drop it right there.
// Over (or right next to) a cube button it is set down on the button's centre.
::SoloBotPutDownHere <- function() {
	local cube = SoloUse.held
	if (cube == null || !cube.IsValid()) { cube = SoloCubeHeldBy(Solo.bot); SoloUse.held = cube }
	if (cube == null) { SoloHud("봇이 들고 있는 큐브가 없음", 1.2); return }
	local c = cube.GetOrigin(), placeAt = null
	foreach (cls in ["prop_floor_cube_button", "prop_floor_ball_button", "prop_floor_button"]) {
		local btn = null
		while ((btn = Entities.FindByClassnameWithin(btn, cls, c, 160)) != null) {
			local o = btn.GetOrigin()
			if (SoloFlat(o - c).Length() > 56 || o.z > c.z) continue
			local f = SoloFindFloor(o.x, o.y, o.z + 40, o.z - 40)
			placeAt = f ? f : o
			break
		}
		if (placeAt != null) break
	}
	SoloLog("put down here: cube at " + SoloVecStr(c) + (placeAt ? " -> button centre " + SoloVecStr(placeAt) : ""))
	SoloBotDrop(function(ok) : (placeAt) {
		if (!ok) { SoloHud("봇이 큐브를 못 놓음", 1.5); return }
		SoloHud(placeAt ? "봇: 큐브를 버튼에 놓음" : "봇: 큐브 놓음", 1.0)
	}, placeAt)
}

// Put the held cube down at floor point `dest` (on a cube button: its centre)
::SoloBotPutDown <- function(dest) {
	if (SoloUse.held == null) { SoloHud("봇이 들고 있는 큐브가 없음", 1.2); return }
	local cubeBtn = null
	foreach (cls in ["prop_floor_cube_button", "prop_floor_ball_button", "prop_floor_button"]) {
		local e = Entities.FindByClassnameNearest(cls, dest, 64)
		if (e != null) { cubeBtn = e; break }
	}
	if (cubeBtn != null) {
		local o = cubeBtn.GetOrigin(), f = SoloFindFloor(o.x, o.y, o.z + 40, o.z - 40)
		dest = f ? f : o
	}
	local spot = SoloSpotNear(dest, [56.0, 72.0, 40.0])
	if (spot == null) { SoloHud("큐브를 놓을 자리 옆에 설 곳이 없음", 1.5); return }
	SoloLog("put down at " + SoloVecStr(dest) + " from " + SoloVecStr(spot) + (cubeBtn ? " (button " + cubeBtn + ")" : ""))
	SoloHud("봇: 큐브 놓으러 감", 1.0)
	SoloBotGoThenDo(spot, "봇이 그곳까지 못 감", function() : (dest, cubeBtn) {
		SoloBotFace(dest + Vector(0, 0, 16))
		SoloLater(0.5, function() : (dest, cubeBtn) {
			local cube = SoloUse.held
			SoloBotDrop(function(ok) : (cube, dest, cubeBtn) {
				if (!ok) { SoloHud("봇이 큐브를 못 놓음", 1.5); return }
				SoloHud(cubeBtn ? "봇: 큐브를 버튼에 놓음" : "봇: 큐브 놓음", 1.0)
			}, dest)
		})
	})
}

// ---------------------------------------------------------------- swap
// A carried cube belongs to the CHARACTER: after a swap the same character (now driven by the other entity)
// must still carry it. Both entities let go, then each cube is handed to the entity that now plays its carrier.
// Call before the bodies are swapped (records who carries what), then SoloSwapCubesAfter(rec) after it.
::SoloSwapCubesBefore <- function() {
	local h = SoloCubeHeldBy(Solo.human)
	local b = (SoloUse.held != null && SoloHolding(SoloUse.held)) ? SoloUse.held : SoloCubeHeldBy(Solo.bot)
	return { human = h, bot = b }
}
// The hand-over must not show. Best: the plugin (solo_handover) makes the old holders let go and the new ones pick up
// in one server call, silently - the way the game re-grabs a held object that goes through a portal. Letting go with
// "+use" instead is predicted by that slot's client while the new pickup is not, so for a few ticks a slot drew the
// cube it had let go, or nothing where its new one was (user 2026-12-01).
// Fallback (no plugin answer, or it failed): "+use" on the old holders; the cube's OnPhysGunDrop output says the
// moment it is free and it is handed to the new holder in that same tick.
// Until the hand-over each cube is pinned every tick at its new holder's hold point, so it neither falls nor flies
// after the old holder.
// viewHuman / viewBot: the view each entity was just turned to (the eye trackers lag a tick behind the setang).
::SOLO_SWAP_HAND_SECS <- 0.6
::SOLO_HANDOVER_WAIT <- 0.5          // no plugin answer by then: an old plugin - use the keys
::SoloSwapHand <- { jobs = [], hooked = {} }
::SoloHandover <- { req = 0, wait = null }   // wait: { req, until } while the plugin's answer is due
::SoloHandoverOK <- null             // null untested, true worked, false failed (keys only from then on)
::SoloSwapCubesAfter <- function(rec, viewHuman, viewBot) {
	if (rec.human == null && rec.bot == null) return
	SoloLog("swap: cube of human " + rec.human + ", cube of bot " + rec.bot)
	SoloUse.held = null
	local H = SoloSwapHand, t = Time()
	H.jobs = []
	// the bot's old cube goes to the human entity (it now plays that character), and vice versa
	foreach (j in [{ cube = rec.bot, from = Solo.bot, to = Solo.human, role = "human", view = viewHuman },
	               { cube = rec.human, from = Solo.human, to = Solo.bot, role = "bot", view = viewBot }]) {
		if (j.cube == null || !j.cube.IsValid()) continue
		j.dropped <- false; j.given <- false; j.t0 <- t; j.tSwap <- t
		H.jobs.append(j)
		SoloSwapCubePin(j, t)
	}
	if (H.jobs.len() == 0) return
	if (::SoloHandoverOK != false) {
		local P = SoloHandover, cmd = "cmd1 solo_handover " + (++P.req)
		foreach (j in H.jobs) cmd += format(" %d %d %d", SoloEntIndex(j.cube), SoloEntIndex(j.to), SoloEntIndex(j.from))
		P.wait = { req = P.req, until = t + SOLO_HANDOVER_WAIT }
		SoloServerCmd(cmd)
	} else SoloSwapCubesByKeys()
}

// the fallback: the old holders let go with "+use", SoloSwapHandTick hands each cube on once it is free
::SoloSwapCubesByKeys <- function() {
	local H = SoloSwapHand, t = Time(), human = false, bot = false
	foreach (j in H.jobs) {
		if (j.given) continue
		j.t0 = t
		local idx = SoloEntIndex(j.cube)
		if (!(idx in H.hooked)) {
			H.hooked[idx] <- true
			EntFireByHandle(j.cube, "AddOutput", "OnPhysGunDrop !self:RunScriptCode:SoloSwapCubeDropped(self):0:-1", 0, null, null)
		}
		if (j.from == Solo.human) human = true; else bot = true
	}
	if (human) { SoloServerCmd("cmd1 +use"); SoloServerCmdDelayed("cmd1 -use", 0.1) }
	if (bot) { SoloServerCmd("cmd2 +use"); SoloServerCmdDelayed("cmd2 -use", 0.1) }
}

// plugin answer to solo_handover
::SoloHandoverDone <- function(req, ok) {
	local P = SoloHandover
	if (P.wait == null || P.wait.req != req) return
	P.wait = null
	local H = SoloSwapHand
	if (!ok) {
		::SoloHandoverOK = false
		SoloLog("swap: plugin hand-over failed - letting go with +use instead")
		SoloSwapCubesByKeys()
		return
	}
	::SoloHandoverOK = true
	local jobs = []
	foreach (j in H.jobs) if (!j.given && j.cube.IsValid()) { j.given = true; jobs.append(j) }
	H.jobs = []
	SoloLog("swap: plugin handed over " + jobs.len() + " cube(s)")
	SoloLater(0.3, function() : (jobs) {
		foreach (j in jobs) {
			if (!j.cube.IsValid()) continue
			local held = SoloHoldErrorOf(j.to, j.cube) < 44
			if (held && j.to == Solo.bot) SoloUse.held = j.cube
			if (!held) SoloLog("swap: " + j.cube + " is not in " + j.to + "'s hands after the hand-over (hold err " +
				SoloHoldErrorOf(j.to, j.cube) + ")")
		}
	})
}

::SoloSwapCubePin <- function(j, t) {
	local dir = t - j.tSwap < 0.2 ? SoloAngVec(j.view.x, j.view.y) : SoloEyeDir(j.role)
	local off = j.cube.GetCenter() - j.cube.GetOrigin()
	j.cube.SetOrigin(j.to.EyePosition() + dir * SOLO_HOLD_DIST - off)
	j.cube.SetVelocity(Vector(0, 0, 0))
}

// output of a cube that was let go
::SoloSwapCubeDropped <- function(cube) {
	if (SoloHandover.wait != null) return
	foreach (j in SoloSwapHand.jobs) if (j.cube == cube && !j.dropped) {
		j.dropped = true
		SoloSwapHandTick(Time())
	}
}

// Hand each freed cube to its new holder - once that holder has let go of its own (carrying two at once fails)
::SoloSwapHandTick <- function(t) {
	local H = SoloSwapHand, P = SoloHandover
	if (H.jobs.len() == 0) return
	if (P.wait != null) {
		foreach (j in H.jobs) if (!j.given && j.cube.IsValid()) SoloSwapCubePin(j, t)
		if (t < P.wait.until) return
		P.wait = null
		::SoloHandoverOK = false
		SoloLog("swap: no answer to solo_handover (old plugin?) - letting go with +use instead")
		SoloSwapCubesByKeys()
	}
	local open = false
	foreach (j in H.jobs) {
		if (j.given || !j.cube.IsValid()) continue
		local late = t - j.t0 > SOLO_SWAP_HAND_SECS   // no drop output seen: hand it over anyway (the old way)
		local ready = j.dropped || late
		if (ready) foreach (k in H.jobs) if (k != j && k.from == j.to && !k.dropped && !late) ready = false
		SoloSwapCubePin(j, t)
		if (!ready) { open = true; continue }
		j.given = true
		EntFireByHandle(j.cube, "Use", "", 0, j.to, j.to)
		SoloLog("swap: " + j.cube + " handed to " + j.to + (late ? " (no drop output - after the wait)" : "") +
			format(" %.2f s after the swap", t - j.t0))
		if (j.to == Solo.bot) SoloLater(0.3, function() : (j) { if (SoloHolding(j.cube)) SoloUse.held = j.cube })
	}
	if (!open) H.jobs = []
}
Solo.tickFns.append(SoloSwapHandTick)

// ---------------------------------------------------------------- "through this door"

// A move ping that landed on an entity surface (door, panel ...) instead of the world: the world-only trace
// along the same line goes further. Returns the floor point just behind it, or null for a normal ping.
::SoloBehindDoor <- function(sig) {
	local eye = Solo.human.EyePosition(), v = sig.pos - eye, dist = v.Length()
	if (dist < 1) return null
	local dir = v * (1.0 / dist)
	local tr = SoloTrace(eye, eye + dir * (dist + 600), Solo.human)
	local worldDist = (tr.pos - eye).Length()
	if (worldDist < dist + 6) {   // the ping hit the world: normal move
		if (worldDist < dist - 6) SoloLog("door check: world trace stops " + (dist - worldDist) + "u before the ping at " + SoloVecStr(tr.pos))
		return null
	}
	SoloDoorsScan()
	if (SoloDoorAt(sig.pos) == null) { SoloLog("ping hit an entity (world " + (worldDist - dist) + "u further) but no tracked door"); return null }
	local flat = SoloNorm(SoloFlat(dir))
	if (flat.Length() < 0.5) return null
	local zTop = sig.pos.z + 48
	// first floor 40..160u behind the hit point, at about the height of the floor in front of it
	// waiting spot: far enough to be outside the closed door's obstacle box
	local front = SoloFindFloor(sig.pos.x - flat.x * 64, sig.pos.y - flat.y * 64, zTop, sig.pos.z - 200)
	local refZ = front ? front.z : sig.pos.z - 64
	for (local d = 40.0; d <= 160.0; d += 24.0) {
		local p = sig.pos + flat * d
		local f = SoloFindFloor(p.x, p.y, refZ + 64, refZ - 96)
		if (f != null && !SoloInHazard(f)) return { dest = f, front = front, hit = sig.pos }
	}
	SoloLog("door ping: no floor behind " + SoloVecStr(sig.pos))
	return null
}

::SoloDoorAt <- function(p) {
	local best = null, bestD = 128.0
	foreach (door, open in SoloDoors) {
		if (!door.IsValid()) continue
		local d = (door.GetCenter() - p).Length()
		if (d < bestD) { bestD = d; best = door }
	}
	return best
}

// Walk up to the door, then keep trying to pass until it opens (or 25 s)
::SoloBotThroughDoor <- function(b) {
	SoloDoorsScan()
	local door = SoloDoorAt(b.hit)
	SoloLog("through door: hit " + SoloVecStr(b.hit) + " -> behind " + SoloVecStr(b.dest) + " door " + door)
	if (door != null && door.GetName() in SoloProximityDoors) {
		SoloBotGoTo(b.dest)
		return
	}
	local arm = function() : (b, door) {
		SoloUse.wait = { dest = b.dest, hit = b.hit, until = Time() + 25.0, nextTry = Time(), door = door, tries = 0 }
		SoloHud("봇: 문 앞에서 대기 - 열리면 통과", 1.5)
	}
	if (b.front != null && (Solo.bot.GetOrigin() - b.front).Length() > 48) {
		SoloBotGoToThen(b.front, [], function(ok) : (arm, b) {
			if (!ok && (Solo.bot.GetOrigin() - b.front).Length() > 120) { SoloHud("봇이 문 앞까지 못 감", 1.5); return }
			arm()
		})
	} else arm()
}

::SoloUseTickWait <- function(t) {
	local w = SoloUse.wait
	if (SoloBot.move != null || SoloPath.search != null || t < w.nextTry) return
	if (t > w.until) { SoloUse.wait = null; SoloHud("문이 안 열림 - 대기 취소", 1.5); return }
	if ((Solo.bot.GetOrigin() - w.dest).Length() < 40) { SoloUse.wait = null; SoloHud("봇: 문 통과", 1.0); return }
	w.nextTry = t + 0.25
	if (w.door != null && w.door.IsValid() && (w.door in SoloDoors) && !SoloDoors[w.door]) return   // still shut
	local from = SoloBotFloor()
	w.tries++
	SoloLog("door open -> pass (try " + w.tries + ")")
	SoloBotFollow([{ pos = from, type = "walk", portal = null }, { pos = w.dest, type = "walk", portal = null }], w.dest, function(ok) {
		if (SoloUse.wait == null) return
		if (ok) { SoloUse.wait = null; SoloHud("봇: 문 통과", 1.0) }
		else {   // still blocked: forget the "stuck here" marks at the door and keep waiting
			local hit = SoloUse.wait.hit
			for (local i = SoloPath.blocked.len() - 1; i >= 0; i--)
				if ((SoloPath.blocked[i].pos - hit).Length() < 96) SoloPath.blocked.remove(i)
			SoloUse.wait.nextTry = Time() + 0.5
		}
	})
}

// ---------------------------------------------------------------- tick

::SoloUseTick <- function(t) {
	if (!Solo.ready) return
	if (SoloUse.later.len() > 0) {
		local due = []
		for (local i = SoloUse.later.len() - 1; i >= 0; i--)
			if (t >= SoloUse.later[i].t) { due.insert(0, SoloUse.later[i]); SoloUse.later.remove(i) }
		foreach (j in due) j.fn()
	}
	SoloUseTrackHeld(t)
	SoloHumanHeldTick()
	SoloBotHandsTick()
	if (SoloUse.wait != null) SoloUseTickWait(t)
}
Solo.tickFns.append(SoloUseTick)

// The cube the human carries floats on their ping ray: the move ping's floor check (the plugin's icon / signify fix and
// solo_shottrace for SoloPingBodyFloor) must look past it, or the ping lands on the cube's top. Told to the plugin when
// it changes (-1 at map start, so the first tick always sends it).
::SoloHumanHeldSent <- -1
::SoloHumanHeldTick <- function() {
	local c = SoloCubeHeldBy(Solo.human)
	local idx = c != null ? c.entindex() : 0
	if (idx == ::SoloHumanHeldSent) return
	::SoloHumanHeldSent = idx
	SoloServerCmd("cmd1 solo_heldskip " + idx)
}

// What the bot has in its hands, for the ping icons: 0 nothing, 1 a cube, 2 a reflection cube. A look ping with a
// reflection cube bends the laser (radial.nut "look"); the plugin (solo_bothands) shows the look wedge of the ping
// menu, and that ping on screen, as that will be. (The floor button wedges' icons are fixed: radialmenu.txt.) While stacking it is what the bot will hold once the
// stacked actions are done (SoloStackHandsAfter): the next ping goes after them.
::SoloBotHandsNow <- function() {
	local held = (SoloUse.held != null && SoloUse.held.IsValid() && SoloHolding(SoloUse.held)) ? SoloUse.held : SoloCubeHeldBy(Solo.bot)
	return held == null ? 0 : (SoloIsReflectCube(held) ? 2 : 1)
}
::SoloBotHandsSent <- -1
::SoloBotHandsTick <- function() {
	local h = (SoloStack.on && SoloStack.run == null) ? SoloStackHandsAfter(SoloStack.items) : SoloBotHandsNow()
	if (h == ::SoloBotHandsSent) return
	::SoloBotHandsSent = h
	SoloServerCmd("cmd1 solo_bothands " + h)
}

// A new user command cancels waiting at a door and scheduled steps of an older command
// (not the armed button press: getting the bot into flight takes portal pings and moves, which cancel - it times out,
// or a stop / move / other ping clears it)
::SoloUseCancel <- function() { SoloUse.wait = null; SoloUse.later = []; SoloUse.laser = null; SoloUse.chase = null }

// ---------------------------------------------------------------- pressing a button in flight
::SOLO_REACH <- 96.0
::SoloBotCanReach <- function(btn) {
	local eye = Solo.bot.EyePosition(), c = btn.GetCenter()
	if ((c - eye).Length() > SOLO_REACH) return false
	local tr = SoloTrace(eye, c, Solo.bot)
	return !tr.hit || (tr.pos - c).Length() < 24
}
::SoloBotReachPress <- function() {
	local r = SoloUse.reach
	SoloUse.reach = null
	if (r == null || !r.btn.IsValid()) return
	SoloBotFace(r.btn.GetCenter())
	EntFireByHandle(r.btn, "Press", "", 0, Solo.bot, Solo.bot)
	SoloLog("bot pressed " + r.btn + " (within reach" + (SoloOnGround(Solo.bot) ? "" : ", in the air") + ")")
	SoloHud("봇: 버튼 누름", 1.0)
}
::SoloReachTick <- function(t) {
	local r = SoloUse.reach
	if (r == null || !Solo.ready) return
	if (!r.btn.IsValid() || t > r.until) { SoloUse.reach = null; return }
	if (SoloBotCanReach(r.btn)) SoloBotReachPress()
}
Solo.tickFns.append(SoloReachTick)

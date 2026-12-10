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

// SoloLater: a step of the bot's current order - a new order or stop (SoloUseCancel) drops them all.
// SoloSysLater: the mod's own upkeep that must run whatever the bot is told meanwhile (a key let go, teams or portals
// mended, a queued swap, a hint's end, a request's timeout) - never dropped by an order.
::SoloLater <- function(delay, fn) { SoloUse.later.append({ t = Time() + delay, fn = fn }) }
::SoloSysLaterQ <- []
::SoloSysLater <- function(delay, fn) { ::SoloSysLaterQ.append({ t = Time() + delay, fn = fn }) }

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
// Returns the move's onDone, by which SoloBotMoveIs tells whether that walk is still the bot's move.
::SoloBotGoThenDo <- function(spot, failKey, failMsg, onArrive) {
	local fn = function(ok) : (failKey, failMsg, onArrive) {
		if (!ok) { SoloHud(SoloBriefMsg(failKey, failMsg), 1.5); return }
		onArrive()
	}
	SoloBotGoToThen(spot, [], fn)
	return fn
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
	local r = SoloUse.reach
	local onDone = function(ok) : (btn, target) {
		if (!ok) { SoloBotCantReachButton(btn); return }
		if (!btn.IsValid()) return
		if ((Solo.bot.GetOrigin() - btn.GetOrigin()).Length() > 110) { SoloBotCantReachButton(btn); return }
		SoloUse.reach = null
		SoloBotFace(target)
		SoloLater(0.2, function() : (btn) {
			if (!btn.IsValid()) return
			EntFireByHandle(btn, "Press", "", 0, Solo.bot, Solo.bot)
			SoloLog("bot pressed " + btn)
			SoloHud("봇: 버튼 누름", 1.0)
		})
	}
	r.walk <- onDone
	SoloBotGoToThen(spot, [], onDone)
	if (SoloBot.move == null && SoloBot.pending == null && SoloPath.search == null) r.walk = null   // over already (no way)
}

// No way to the pedestal button. In the air with the press still armed (mp_coop_fling_1: looping between two floor
// portals, the search from mid-flight found no way, the bot said it could not reach the button and pressed it in
// flight a moment later), the chat line waits: SoloReachTick says it once the bot has stood still a while or the
// armed press runs out, and not at all if the press comes first.
::SOLO_CANT_REACH_STAND <- 0.6
::SoloBotCantReachButton <- function(btn) {
	local msg = "봇이 버튼까지 못 감 - 근처로 날아가면 누름"
	local r = SoloUse.reach
	if (r != null && r.btn == btn && !SoloOnGround(Solo.bot)) {
		r.cantSay <- true; r.standT <- null
		SoloHud(msg, 1.5)
		SoloLog("no way to " + btn + " from the air - the cant-reach line waits for a landing or the armed press to run out")
		return
	}
	SoloHud(SoloBriefMsg("cant_reach_use", msg), 1.5)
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
// The cube a player is carrying, or null.
// Engine OnPhysGunPickup/Drop events (SoloPickEvents.holder) are the source of truth once a cube is hooked:
// geometry alone (SoloHoldErrorOf < 44) mistakes a resting cube the human is standing near and looking at (e.g.
// to send a box_pickup ping) for a carried one, cancelling the chase immediately.
::SoloCubeHeldBy <- function(p) {
	local e = SoloPickEvents
	foreach (cube, rec in e.holder)
		if (rec.who == p && cube != null && cube.IsValid()) return cube
	foreach (cls in SOLO_CUBE_CLASSES) {
		local c = null
		while ((c = Entities.FindByClassnameWithin(c, cls, p.EyePosition(), 140)) != null) {
			local idx = SoloEntIndex(c)
			if ((idx in e.hooked) && e.hooked[idx] == c && (idx in e.dropHooked) && e.dropHooked[idx] == c) continue
			if (SoloHoldErrorOf(p, c) < 44) return c
		}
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
	if (!c.IsValid()) { SoloUse.held = null; SoloUse.lostSince = 0.0; return }
	if (SoloHolding(c)) { SoloUse.lostSince = 0.0; return }
	if (SoloUse.lostSince == 0.0) { SoloUse.lostSince = t; return }
	if (t - SoloUse.lostSince > 1.0) {
		local since = SoloUse.lostSince
		SoloLog("bot no longer holds " + c + " (hold err " + SoloHoldError(c) + ")"); SoloUse.held = null; SoloUse.lostSince = 0.0
		if (SoloCubeHeldBy(Solo.human) == c || SoloHumanTookCube(c, since)) SoloLog("the human took " + c)
		else SoloBrief("prop_lost")
	}
}
// The human picked this cube up around the time the bot lost it (taken out of the bot's hands).
::SoloHumanTookCube <- function(c, since) {
	local p = SoloPickEvents.picked
	return (c in p) && p[c].who == Solo.human && p[c].t >= since - 0.5
}

// Real pickup/drop confirmation from the engine: prop_weighted_cube / prop_monster_box fire OnPhysGunPickup when a
// player actually picks them up (with the player as activator) and OnPhysGunDrop when let go. Pure geometry
// (SoloHolding / SoloHoldErrorOf) mistakes both a falling cube passing in front of the bot's eyes (mp_coop_start
// catch room) and a resting cube the human looks at to ping (mp_coop_start, 2026-12-04) for one already in hand.
// AddOutput parameters cannot contain commas, so the cube (!self) and the picker (!activator) arrive as two callbacks.
::SoloPickEvents <- {
	hooked = {}, dropHooked = {},
	ent = null, entT = 0.0, by = null, byT = 0.0,
	botCube = null, botT = 0.0,
	holder = {}, lostSince = {}, lastScan = -100.0,
	dropped = {},  // cube -> Time() of its last OnPhysGunDrop
	picked = {}    // cube -> { who, t } of its last OnPhysGunPickup
}
::SoloHookCubePickup <- function(cube) {
	if (cube == null || !cube.IsValid()) return
	local e = SoloPickEvents, idx = SoloEntIndex(cube)
	if (!(idx in e.hooked) || e.hooked[idx] != cube) {
		e.hooked[idx] <- cube
		EntFireByHandle(cube, "AddOutput", "OnPhysGunPickup !self:RunScriptCode:SoloOnCubePicked(self):0:-1", 0, null, null)
		EntFireByHandle(cube, "AddOutput", "OnPhysGunPickup !activator:RunScriptCode:SoloOnCubePickedBy(self):0:-1", 0, null, null)
	}
	if (!(idx in e.dropHooked) || e.dropHooked[idx] != cube) {
		e.dropHooked[idx] <- cube
		EntFireByHandle(cube, "AddOutput", "OnPhysGunDrop !self:RunScriptCode:SoloOnCubeDropped(self):0:-1", 0, null, null)
	}
}
::SoloSetCubeHolder <- function(cube, who, lockUntil) {
	local e = SoloPickEvents, drop = []
	foreach (c, rec in e.holder)
		if (c != cube && rec.who == who) drop.append(c)
	foreach (c in drop) { delete e.holder[c]; if (c in e.lostSince) delete e.lostSince[c] }
	e.holder[cube] <- { who = who, lockUntil = lockUntil, t = Time() }
	if (cube in e.lostSince) delete e.lostSince[cube]
}
::SoloOnCubePicked <- function(cube) {
	SoloPickEvents.ent = cube; SoloPickEvents.entT = Time()
	SoloCubePickCommit()
}
::SoloOnCubePickedBy <- function(who) {
	SoloPickEvents.by = who; SoloPickEvents.byT = Time()
	SoloCubePickCommit()
}
::SoloOnCubeDropped <- function(cube) {
	local e = SoloPickEvents
	if (cube != null) e.dropped[cube] <- Time()
	if (cube in e.holder) {
		local rec = e.holder[cube]
		if (Time() < rec.lockUntil) return
		// The human taking the cube out of the bot's hands can fire the human's pickup before the bot's drop in the
		// same tick: that drop is the bot's, not the human's (report 48, mp_coop_rat_maze).
		if (rec.who == Solo.human && "t" in rec && Time() - rec.t < 0.05) return
		delete e.holder[cube]
	}
	if (cube in e.lostSince) delete e.lostSince[cube]
	if (e.botCube == cube) { e.botCube = null; e.botT = 0.0 }
}
::SoloCubePickCommit <- function() {
	local e = SoloPickEvents
	if (e.ent == null || e.by == null) return
	if (fabs(e.entT - e.byT) > 0.05) return
	if (e.by == Solo.human || e.by == Solo.bot) { SoloSetCubeHolder(e.ent, e.by, 0.0); e.picked[e.ent] <- { who = e.by, t = Time() } }
	if (e.by == Solo.bot) {
		e.botCube = e.ent
		e.botT = e.entT > e.byT ? e.entT : e.byT
	} else if (e.botCube == e.ent) {
		e.botCube = null; e.botT = 0.0
	}
	e.ent = null; e.by = null
}
::SoloCubesScanTick <- function(t) {
	local e = SoloPickEvents
	if (t - e.lastScan > 0.2) {
		e.lastScan = t
		foreach (cls in SOLO_CUBE_CLASSES) {
			local c = null
			while ((c = Entities.FindByClassname(c, cls)) != null) {
				SoloHookCubePickup(c)
				if (SoloUse.held == c && !(c in e.holder) && SoloHolding(c)) SoloSetCubeHolder(c, Solo.bot, 0.0)
			}
		}
	}
	local drop = []
	foreach (c, rec in e.holder) {
		if (c == null || !c.IsValid() || (rec.who != Solo.human && rec.who != Solo.bot)) { drop.append(c); continue }
		if (t < rec.lockUntil) continue
		if (SoloHoldErrorOf(rec.who, c) > 100.0) {
			if (!(c in e.lostSince)) e.lostSince[c] <- t
			else if (t - e.lostSince[c] > 1.0) drop.append(c)
		} else if (c in e.lostSince) delete e.lostSince[c]
	}
	foreach (c in drop) { delete e.holder[c]; if (c in e.lostSince) delete e.lostSince[c] }
}
::SoloBotPickedSince <- function(cube, sinceT) {
	return cube != null && SoloPickEvents.botCube == cube && SoloPickEvents.botT >= sinceT - 0.05
}

// placeAt (or null): set the cube down exactly there right after letting go. Dropped where it overlaps a
// floor button, the physics pops it up into the bot's face - which also looked like "still held".
::SoloBotDrop <- function(onDone, placeAt) {
	local cube = SoloUse.held, dropT = Time()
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
	// Geometry alone (SoloHolding: hold point within 44) misreads a cube set down close in front of the bot - a button
	// 56u ahead left it 43.6 from the hold point (report 47, mp_coop_start): "can't put it down" with the cube on the
	// button, then "dropped it!" a second later. The engine's OnPhysGunDrop since this drop, or the cube resting on
	// the spot it was set down at, settles it.
	SoloLater(0.6, function() : (cube, onDone, placeAt, dropT) {
		local e = SoloPickEvents, why = ""
		local evDrop = cube != null && (cube in e.dropped) && e.dropped[cube] >= dropT - 0.05
		local onSpot = placeAt != null && cube != null && cube.IsValid() && SoloFlat(cube.GetOrigin() - placeAt).Length() < 24
			&& fabs(cube.GetOrigin().z - placeAt.z) < 48 && SoloCubeHeldBy(Solo.bot) != cube
		local ok = !SoloHolding(cube)
		if (!ok && evDrop) { ok = true; why = " (drop event)" }
		else if (!ok && onSpot) { ok = true; why = " (rests on the set-down spot)" }
		if (cube in e.dropped) delete e.dropped[cube]
		if (ok) SoloUse.held = null
		SoloLog("bot drop " + cube + " ok=" + ok + why + (cube != null && cube.IsValid() ? " hold err " + SoloHoldError(cube) : ""))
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
	if (SoloUse.held == cube && SoloHolding(cube)) { SoloHud(SoloBriefMsg("already_holding", "봇이 이미 들고 있음"), 1.0); return }
	local go = function() : (cube) {
		if (!cube.IsValid()) return
		SoloLog("pickup " + cube + " at " + SoloVecStr(cube.GetOrigin()) + " v " + SoloVecStr(cube.GetVelocity()) + " -> chase")
		SoloHud("봇: 큐브 집으러 감", 1.0)
		::SoloReplanBudget = 1
		SoloBot.ledgeTries <- 0
		SoloHookCubePickup(cube)
		SoloUse.chase = { cube = cube, until = Time() + SOLO_CHASE_SECS, tryT = 0.0, planT = 0.0, goal = null,
			searching = false, searchT = 0.0, fails = 0, failPos = null,
			name = cube.GetName(), cls = cube.GetClassname(), respawns = 0,
			lastC = cube.GetCenter(), lastT = Time(), vel = Vector(0, 0, 0), catching = false,
			tried = false, tryAt = 0.0, holdSince = 0.0 }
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
// Prefer flat walkable spots at the bot's level over lower ledges (mp_coop_start: a 44u ring hit a lower rim inside
// the pit while safe floor at the bot's own height sat at 60u).
// falling: the cube must still be above the spot's floor (24u: a falling cube level with it is already going past).
// A still ("hanging") cube may sit level with the bot's floor on something the floor data does not know: on
// mp_coop_bridge_catch it rests on bridge_laser_ledge (a cubes-only func_clip_vphysics) right beside the light bridge
// the bot landed on, centre 18u above the bridge - the 24u rule threw out every spot and the chase waited silently.
::SoloChaseCatchSpot <- function(cc, falling) {
	local above = falling ? 24.0 : 8.0
	local from = SoloBotFloor(), o = Solo.bot.GetOrigin()
	for (local pass = 0; pass < 2; pass++) {
		local best = null, bestD = 999999.0
		foreach (dist in [44.0, 60.0, 76.0, 92.0]) {
			for (local i = 0; i < 16; i++) {
				local a = i * 3.14159265 / 8.0, p = Vector(cc.x + cos(a) * dist, cc.y + sin(a) * dist, from.z)
				local f = SoloFindFloor(p.x, p.y, from.z + 48, from.z - 48)
				if (f == null || SoloInHazard(f)) continue
				if (pass == 0 && (fabs(f.z - from.z) > SOLO_STEP_UP + 2 || !SoloWalkable(from, f))) continue
				if (cc.z < f.z + above) continue   // the cube is already below this floor
				if (SoloInEntSolid(f + Vector(0, 0, SOLO_KNEE), SOLO_HALF)) continue
				// a clear line from the chest and the eyes to the column (glass, railings in between)
				if (SoloTrace(f + Vector(0, 0, 40), Vector(cc.x, cc.y, f.z + 40), SoloIgnore()).hit) continue
				if (SoloTrace(f + Vector(0, 0, 64), Vector(cc.x, cc.y, f.z + 64), SoloIgnore()).hit) continue
				local d = (f - o).Length()
				if (d < bestD) { bestD = d; best = f }
			}
			if (best != null) return best
		}
	}
	return null
}

::SoloUseChaseTick <- function(t) {
	local c = SoloUse.chase
	if (c == null || !Solo.ready) return
	if (!("vel" in c) || !("tried" in c)) { SoloChaseEnd(null, "old chase (script reload)"); return }
	local cube = c.cube
	if (cube == null || !cube.IsValid()) {
		local nc = SoloChaseReplacement(c)
		if (nc == null) { SoloChaseEnd("큐브가 사라짐", "cube gone"); return }
		c.respawns++
		c.cube = nc; cube = nc
		c.lastC = nc.GetCenter(); c.lastT = t; c.vel = Vector(0, 0, 0)
		c.until = t + SOLO_CHASE_SECS
		c.fails = 0; c.failPos = null; c.planT = 0.0
		c.tried = false; c.tryAt = 0.0; c.holdSince = 0.0
		SoloHookCubePickup(nc)
		SoloLog("chase: cube replaced by " + nc + " at " + SoloVecStr(nc.GetCenter()) + " - following it")
		SoloHud("봇: 새 큐브를 기다림", 1.0)
	}
	SoloChaseVel(c, cube, t)
	// Confirm a real grab ONLY after Use has been sent: SoloBotFace aims straight at the cube, so as a falling cube
	// passes within 72 +- 44 u of the eyes SoloHolding() turns true before Use ever runs. OnPhysGunPickup confirms the
	// grab immediately; sustained SoloHolding (not falling) is the fallback if an entity omits that output.
	local picked = false
	if (c.tried) {
		if (SoloBotPickedSince(cube, c.tryAt)) picked = true
		else if (SoloHolding(cube) && c.vel.z > -80.0) {
			if (c.holdSince == 0.0) c.holdSince = t
			if (t - c.holdSince > 0.25) picked = true
		} else c.holdSince = 0.0
	}
	if (picked) {
		SoloUse.held = cube
		SoloUse.lostSince = 0.0
		SoloChaseEnd("봇: 큐브 집음", "bot holds " + cube)
		return
	}
	if (SoloCubeHeldBy(Solo.human) == cube) { SoloChaseEnd("사람이 큐브를 들고 있음", "the human holds it"); return }
	if (t > c.until) { SoloChaseEnd(SoloBriefMsg("no_path", "봇이 큐브를 못 잡음 (시간 초과)"), "timeout"); return }

	// within reach (also in passing, mid-air): face it and grab it
	local eye = Solo.bot.EyePosition(), cc = cube.GetCenter(), d = (cc - eye).Length()
	if (d < 300) SoloBotFace(cc)
	if (t < c.tryT) return
	if (d < SOLO_CHASE_REACH) {
		local tr = SoloTrace(eye, cc, Solo.bot)
		if (!tr.hit || (tr.pos - cc).Length() < 32) {
			SoloHookCubePickup(cube)
			c.tried = true
			c.tryAt = t
			c.holdSince = 0.0
			c.tryT = t + ((c.catching || c.vel.Length() > 80.0) ? 0.15 : 0.25)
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
	// Falling, or hanging still above a floor it does not rest on (held in a dropper, on a prop, or resting on a closed
	// dropper door high above after a failed path): wait beside its column at the bot's level and grab it as it passes.
	local v = c.vel, land = null
	local f0 = SoloFindFloor(cc.x, cc.y, cc.z, cc.z - 2000)
	local falling = v.z < -120.0
	local highUnreachable = c.fails > 0 && cc.z > SoloBotFloor().z + 96.0
	local hanging = !falling && v.Length() < 40.0 && (f0 == null || cc.z - f0.z > 44.0 || highUnreachable)
	local was = c.catching
	c.catching = false
	if (falling || hanging) {
		land = SoloChaseCatchSpot(cc, falling)
		if (land != null) c.catching = true
		else if (hanging && !highUnreachable) {
			if (!("noSpotLogged" in c)) {
				c.noSpotLogged <- true
				SoloLog("chase: cube hangs still at " + SoloVecStr(cc) + " (floor under it " + (f0 == null ? "none" : SoloVecStr(f0))
					+ ") and no spot beside it at the bot's level - waiting for it to move")
			}
			c.planT = t + 0.3; return
		}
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
			if (c.fails > 20) SoloChaseEnd(SoloBriefMsg("no_path", "큐브가 너무 멀리 있음"), "rests out of reach above")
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
		if (c.fails >= 3) { SoloChaseEnd(SoloBriefMsg("no_path", "봇이 큐브까지 못 감"), "no way to the resting cube"); return }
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
// moment.
::SoloBotCountdownFire <- function(sig, secs) {
	sig = SoloSigOnPortal(sig)
	local ping = SoloSigPing(sig), go = Time() + secs
	local slot = SoloSigSlot(sig)
	SoloBotFace(ping.pos)
	SoloLog("countdown -> portal " + slot + " at " + SoloVecStr(ping.pos) + " in " + secs + " s")
	SoloHud("봇: 0에 포탈 " + (slot + 1) + " 발사", 1.5)
	SoloLater(secs - 0.15, function() : (slot, ping) { SoloBotFire(slot, ping) })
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
		if ((Solo.bot.EyePosition() - target).Length() > 110) { SoloHud(SoloBriefMsg("cant_reach_use", "봇이 레버/버튼까지 못 감"), 1.5); return }
		local fire = work()
		local left = go - Time()
		if (left < 0.25) left = 0.25   // late: as soon as it faces it (the lever stays down ~1 s)
		SoloLater(left, fire)
	}
	if (near) { arrive(); return }
	local spot = SoloSpotNear(Vector(o.x, o.y, o.z), [36.0, 48.0, 64.0])
	if (spot == null) { SoloHud(SoloBriefMsg("cant_reach_use", "봇: 레버/버튼 앞에 설 곳이 없음"), 1.5); return }
	SoloBotGoThenDo(spot, "cant_reach_use", "봇이 레버/버튼까지 못 감", arrive)
}

// The lever the ping is at (the ping menu's "pull the lever", mod/scripts/radialmenu_solo.txt): the knob itself, the lever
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
// (radialmenu_solo.txt "Entity.SoloLever") and the ping is "pull the lever" (lever_pull) with the lever icon. A little
// bigger than the knob, so the menu does not flicker off its thin handle (sent once, with the faith plates: bot.nut).
// The lever's model (the prop parented to the knob; the knob brush itself is not drawn) goes along too: aimed at, the
// menu outlines it like a button or a faith plate.
::SOLO_LEVER_MENU_MARGIN <- 8.0
::SoloLeverModel <- function(knob) {
	foreach (cls in ["prop_dynamic", "prop_dynamic_override"]) {
		local p = null
		while ((p = Entities.FindByClassname(p, cls)) != null) if (p.GetMoveParent() == knob) return p
	}
	return null
}
::SoloSendLeverTargets <- function() {
	foreach (c in SoloCountdownTargets()) {
		if (!c.lever) continue
		local e = c.ent, o = e.GetOrigin(), f = e.GetForwardVector(), l = e.GetLeftVector(), u = e.GetUpVector()
		local m = SOLO_LEVER_MENU_MARGIN, lo = e.GetBoundingMins(), hi = e.GetBoundingMaxs()
		local model = SoloLeverModel(e)
		SoloServerCmd(format("cmd1 solo_radial_lever %.3f %.3f %.3f %.5f %.5f %.5f %.5f %.5f %.5f %.5f %.5f %.5f %.2f %.2f %.2f %.2f %.2f %.2f %d",
			o.x, o.y, o.z, f.x, f.y, f.z, l.x, l.y, l.z, u.x, u.y, u.z, lo.x - m, lo.y - m, lo.z - m, hi.x + m, hi.y + m, hi.z + m,
			model != null ? SoloEntIndex(model) : 0))
	}
}
// walk up to the lever and pull it (Use, the bot as the activator)
::SoloBotPullLever <- function(knob) {
	local target = knob.GetCenter()
	SoloLog("pull lever " + knob)
	local pull = function() : (knob, target) {
		if (!knob.IsValid()) return
		if ((Solo.bot.EyePosition() - target).Length() > 110) { SoloHud(SoloBriefMsg("cant_reach_use", "봇이 레버까지 못 감"), 1.5); return }
		SoloBotFace(target)
		SoloLater(0.2, function() : (knob) { if (knob.IsValid()) { EntFireByHandle(knob, "Use", "", 0, Solo.bot, Solo.bot); SoloLog("bot pulled " + knob) } })
		SoloHud("봇: 레버 당김", 1.0)
	}
	if ((Solo.bot.EyePosition() - target).Length() < 80) { pull(); return }
	local o = knob.GetOrigin()
	local spot = SoloSpotNear(Vector(o.x, o.y, o.z), [36.0, 48.0, 64.0])
	if (spot == null) { SoloHud(SoloBriefMsg("cant_reach_use", "봇: 레버 앞에 설 곳이 없음"), 1.5); return }
	SoloHud("봇: 레버 당기러 감", 1.0)
	SoloBotGoThenDo(spot, "cant_reach_use", "봇이 레버까지 못 감", pull)
}
// In a room with levers (two pulled together; the stack itself is taught in mp_coop_race_2, mapfix): a four-step hint while the human is near a lever, following the action
// stack - N (on) -> countdown ping (a wait) -> look ping at a lever -> N (run). Over once a stack has
// run; a cleared stack starts it over.
::SoloLeverHint <- { levers = null, shown = "", done = false, next = 0.0, team = 0, wasDead = false, reshowAt = 0.0 }
::SOLO_LEVER_HINT_DIST <- 128.0
::SOLO_LEVER_HINTS <- {   // [caption ([Korean, English]), key binding]
	on = [["행동 쌓기", "Stack Actions"], "solo_stack"],
	cd = [["길게 누른 채 카운트다운으로 대기 추가", "Hold and select Countdown to add a wait"], "+mouse_menu"],
	lever = [["레버를 보고 당기기 지시 추가", "Ping the lever to pull it"], "+mouse_menu"],
	run = [["행동 실행", "Run Actions"], "solo_stack"]
}
::SoloLeverHintTick <- function(t) {
	local h = SoloLeverHint
	if (!Solo.ready || t < h.next) return
	h.next = t + 0.3
	if (Solo.human == null || !Solo.human.IsValid()) return
	if (Solo.human.GetHealth() <= 0) { h.wasDead = true; h.shown = ""; return }
	if (h.wasDead) { h.wasDead = false; h.reshowAt = t + 0.2 }
	local team = Solo.human.GetTeam()
	if (h.team != 0 && team != h.team) { h.shown = ""; h.reshowAt = t + 0.2 }
	h.team = team
	if (t < h.reshowAt) return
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
::SoloLasers <- { beams = [], pending = [], req = 0, lastT = -100.0, askT = -100.0, probeAnyT = -100.0, hasAny = false, logSig = "" }

::SoloLaserArgs <- function() {
	local args = "", e = null
	while ((e = Entities.FindByClassname(e, "env_portal_laser")) != null) args += " " + SoloEntIndex(e)
	return args
}

// Background laser scan for bot movement (jumping over beams and entering/exiting laser portals).
::SoloLaserScan <- function(force) {
	local s = SoloLasers, t = Time()
	local interval = (SoloBot.move != null) ? 0.25 : 1.0
	if (!force && t - s.askT < interval) return
	s.askT = t
	local args = SoloLaserArgs()
	if (args == "") { s.beams = []; s.lastT = t; s.hasAny = false; return }
	s.hasAny = true
	::SoloLaserRequest++
	s.req = ::SoloLaserRequest
	s.pending = []
	local request = s.req
	SoloServerCmd("cmd1 solo_laser_probe " + request + args)
	SoloLater(0.5, function() : (request) {
		if (SoloLasers.req == request) SoloLaserSampleDone(request)
	})
}

// Keep laser beam cache fresh on maps that have lasers so portal pings and path searches know about them immediately.
::SoloLaserTick <- function(t) {
	if (!Solo.ready) return
	local s = SoloLasers
	if (!s.hasAny) {
		if (t - s.probeAnyT < 2.0) return
		s.probeAnyT = t
		if (Entities.FindByClassname(null, "env_portal_laser") == null) return
		s.hasAny = true
	}
	SoloLaserScan(false)
}
Solo.tickFns.append(SoloLaserTick)

// Check if a laser beam enters portal `p` (crossing or ending near its opening).
// Returns the plane intersection point on `p`, or null.
::SoloLaserHitPortal <- function(beam, p) {
	if (p == null || !p.IsValid()) return null
	local pf = p.GetForwardVector(), po = p.GetOrigin()
	local den = SoloDot(beam.delta, pf)
	if (den >= -0.1) return null   // must travel into the front of the portal
	local end = beam.start + beam.delta
	local d0 = SoloDot(beam.start - po, pf), d1 = SoloDot(end - po, pf)
	if (d0 <= 4.0 || d1 > 24.0) return null   // must start in front and reach/cross the portal plane
	local tHit = d0 / (d0 - d1)
	local hit = beam.start + beam.delta * tHit
	local v = hit - po
	if (fabs(SoloDot(v, p.GetLeftVector())) > 42.0 || fabs(SoloDot(v, p.GetUpVector())) > 66.0) return null
	return hit
}

// Check if a laser beam leaves portal `p` (starting near its opening and travelling outward).
// Returns the plane intersection point on `p`, or null.
::SoloLaserLeavePortal <- function(beam, p) {
	if (p == null || !p.IsValid()) return null
	local pf = p.GetForwardVector(), po = p.GetOrigin()
	local den = SoloDot(beam.delta, pf)
	if (den <= 0.1) return null   // must travel out of the front of the portal
	local end = beam.start + beam.delta
	local d0 = SoloDot(beam.start - po, pf), d1 = SoloDot(end - po, pf)
	if (d0 < -24.0 || d0 > 24.0 || d1 <= d0 + 8.0) return null
	local tHit = -d0 / (d1 - d0)
	local hit = beam.start + beam.delta * tHit
	local v = hit - po
	if (fabs(SoloDot(v, p.GetLeftVector())) > 42.0 || fabs(SoloDot(v, p.GetUpVector())) > 66.0) return null
	return hit
}

// The beam parts carried out of portals for the background scan: the world trace stops at glass the laser goes
// through (mp_coop_separation_1: the beam out of the human's wall portal crossed the window and the bot's walk
// across the room, but the scan cut it at the window, so the bot never jumped and pushed against it until stuck).
// The engine's laser trace answers later, so each part's end is kept by its start and heading and used from the
// next scan on.
::SoloLaserEngineEnds <- {}
::SoloLaserEngineBusy <- false
::SoloLaserEngineExtend <- function(key, from, to) {
	if (::SoloShotEngine == false || ::SoloLaserEngineBusy || ::SoloShotReq != null) return
	::SoloLaserEngineBusy = true
	local req = { kind = "laser", cb = null, done = false }
	req.cb = function(ok, hit) : (req, key) {
		if (req.done) return
		req.done = true
		::SoloLaserEngineBusy = false
		if (!ok) return   // (tried again on a later scan)
		if (::SoloLaserEngineEnds.len() > 32) ::SoloLaserEngineEnds = {}
		::SoloLaserEngineEnds[key] <- hit
	}
	SoloShotAsk(req, Solo.bot.entindex(), from, to, SOLO_LASER_MASK)
	SoloSysLater(0.6, function() : (req) {
		if (req.done) return
		SoloShotDrop(req)
		req.cb(false, null)
	})
}

::SoloLaserExtendSync <- function(beams) {
	for (local i = 0; i < beams.len() && i < 8; i++) {
		local beam = beams[i], pq = SoloLaserPortalAt(beam)
		if (pq == null) continue
		local p = pq[0], q = pq[1], hitP = pq[2]
		local dir = SoloNorm(SoloLaserThrough(p, q, SoloNorm(beam.delta)))
		local from = q.GetOrigin() + SoloLaserThrough(p, q, hitP - p.GetOrigin()) + dir * 2.0
		local key = format("%.0f %.0f %.0f %.2f %.2f %.2f", from.x, from.y, from.z, dir.x, dir.y, dir.z)
		local hit = null
		if (key in ::SoloLaserEngineEnds) hit = ::SoloLaserEngineEnds[key]
		else {
			hit = SoloTrace(from, from + dir * 4096.0, Solo.bot).pos
			SoloLaserEngineExtend(key, from, from + dir * 4096.0)
		}
		if ((hit - from).Length() > 1.0)
			beams.append({ start = from, delta = hit - from, reflector = beam.reflector })
	}
}

// 2D horizontal distance from point `p` to the laser beam's segment
::SoloBeamDist2D <- function(beam, p) {
	local vx = beam.delta.x, vy = beam.delta.y, c = vx * vx + vy * vy
	local wx = p.x - beam.start.x, wy = p.y - beam.start.y
	if (c < 1.0) return sqrt(wx * wx + wy * wy)
	local t = (vx * wx + vy * wy) / c
	if (t < 0.0) t = 0.0; else if (t > 1.0) t = 1.0
	local dx = wx - vx * t, dy = wy - vy * t
	return sqrt(dx * dx + dy * dy)
}

// Check if an active laser beam enters or exits wall portal `portal`.
// Returns { beam, pt, dir, side, z, slope } where `dir` points outward along the beam (horizontal unit vector)
// and `side` is perpendicular to `dir` on the horizontal plane (left = +side, right = -side), or null.
::SoloPortalLaser <- function(portal) {
	if (portal == null || !portal.IsValid()) return null
	local pn = portal.GetForwardVector()
	if (fabs(pn.z) >= 0.5) return null
	local s = SoloLasers, t = Time()
	if (s.beams.len() == 0 || t - s.lastT > 3.0) return null
	local pnH = SoloNorm(SoloFlat(pn))
	local heldIdx = (SoloUse.held != null && SoloUse.held.IsValid()) ? SoloEntIndex(SoloUse.held) : -1
	foreach (beam in s.beams) {
		if (heldIdx != -1 && beam.reflector == heldIdx) continue
		local pt = SoloLaserHitPortal(beam, portal), outVec = null
		if (pt != null) outVec = beam.delta * -1
		else {
			pt = SoloLaserLeavePortal(beam, portal)
			if (pt != null) outVec = beam.delta
		}
		if (pt == null) continue
		local flat = SoloFlat(outVec), flatLen = flat.Length()
		if (flatLen < 1.0 || fabs(outVec.z) > flatLen * 1.5) continue
		local dirH = flat * (1.0 / flatLen)
		if (SoloDot(dirH, pnH) < 0.15) continue
		local side = Vector(-dirH.y, dirH.x, 0)
		return { beam = beam, pt = pt, dir = dirH, side = side, z = pt.z, slope = outVec.z / flatLen }
	}
	return null
}

// Synthesize the partner portal's laser info from `lb` on `src` when only one side was directly traced.
::SoloPortalLaserMirror <- function(src, dst, lb) {
	local out3 = SoloNorm(lb.dir + Vector(0, 0, lb.slope))
	// beam going out of src = beam going into dst, so outward from dst is the negation of SoloLaserThrough(src, dst, -out3)
	// i.e. SoloLaserThrough(src, dst, out3) reversed
	local dstOut = SoloLaserThrough(src, dst, out3 * -1)
	local flat = SoloFlat(dstOut), flatLen = flat.Length()
	if (flatLen < 0.1) return null
	local dirH = flat * (1.0 / flatLen)
	local pt = dst.GetOrigin() + SoloLaserThrough(src, dst, lb.pt - src.GetOrigin())
	local side = Vector(-dirH.y, dirH.x, 0)
	local fakeBeam = { start = pt, delta = dstOut * 256.0, reflector = -1 }
	return { beam = fakeBeam, pt = pt, dir = dirH, side = side, z = pt.z, slope = dstOut.z / flatLen }
}

// Compute diagonal straight-line jump plans (left-to-right and right-to-left) across a wall portal pair
// carrying a laser beam: start beside the beam near entry `p`, face the opposite side of the beam beyond
// exit `q`, run briefly and jump straight through with W (no mid-air steering needed).
::SoloPortalLaserPlans <- function(p) {
	local out = []
	if (p == null || !p.IsValid() || !(p in SoloPortal.info) || !SoloPortal.info[p].open) return out
	local k = SoloPortal.info[p], q = SoloPortalOfGroup(k.group, 1 - k.idx)
	if (q == null || !q.IsValid() || !SoloPortal.info[q].open) return out
	local pf = p.GetForwardVector(), qf = q.GetForwardVector()
	if (fabs(pf.z) >= 0.5 || fabs(qf.z) >= 0.5) return out

	local lbP = SoloPortalLaser(p), lbQ = SoloPortalLaser(q)
	if (lbP == null && lbQ == null) return out
	if (lbP == null) lbP = SoloPortalLaserMirror(q, p, lbQ)
	if (lbQ == null) lbQ = SoloPortalLaserMirror(p, q, lbP)
	if (lbP == null || lbQ == null) return out

	local po = p.GetOrigin(), qo = q.GetOrigin()
	local pl = p.GetLeftVector(), pnH = SoloNorm(SoloFlat(pf)), qnH = SoloNorm(SoloFlat(qf))
	local refPBase = po + pnH * 24.0, refQBase = qo + qnH * 24.0

	foreach (sgP in [1.0, -1.0]) {
		// 1) Find a safe take-off staging spot beside the laser near entry portal `p`
		local fP = null, relZP = 0.0
		foreach (fwdP in [42.0, 36.0, 48.0, 30.0]) {
			foreach (latP in [36.0, 30.0, 42.0, 26.0]) {
				local cP = lbP.pt + lbP.dir * fwdP + lbP.side * (sgP * latP)
				local f = SoloFindFloor(cP.x, cP.y, po.z + 16.0, po.z - SOLO_PORTAL_ENTRY_RISE)
				if (f == null || SoloInHazard(f)) continue
				if (SoloDot(SoloFlat(f - po), pnH) < 18.0) continue
				if (SoloBeamDist2D(lbP.beam, f) < 22.0) continue
				local rz = (lbP.z + lbP.slope * fwdP) - f.z
				if (rz < -4.0 || rz > 58.0) continue
				if (!SoloClearBetween(f, Vector(refPBase.x, refPBase.y, f.z), 0)) continue
				fP = f; relZP = rz; break
			}
			if (fP != null) break
		}
		if (fP == null) continue

		// 2) Opposite side of the laser beyond exit portal `q`: a straight line from fP to image(fQ) crosses the portal centre
		local mappedSide = SoloFlat(SoloLaserThrough(p, q, lbP.side * sgP))
		local sgQ = SoloDot(mappedSide * -1, lbQ.side) >= 0.0 ? 1.0 : -1.0

		local best = null
		foreach (fwdQ in [54.0, 46.0, 62.0, 38.0, 70.0]) {
			foreach (latQ in [38.0, 44.0, 32.0, 50.0, 26.0, 56.0]) {
				local cQ = lbQ.pt + lbQ.dir * fwdQ + lbQ.side * (sgQ * latQ)
				local fQ = SoloFindFloor(cQ.x, cQ.y, qo.z + 16.0, qo.z - SOLO_MAX_DROP)
				if (fQ == null || SoloInHazard(fQ)) continue
				if (SoloDot(SoloFlat(fQ - qo), qnH) < 18.0) continue
				if (SoloBeamDist2D(lbQ.beam, fQ) < 24.0) continue
				if (!SoloClearBetween(Vector(refQBase.x, refQBase.y, fQ.z), fQ, 0)) continue

				// Project fQ back through q -> p to get the virtual aim point behind p
				local img = po + SoloLaserThrough(q, p, fQ - qo)
				local dS = SoloDot(fP - po, pf), dI = SoloDot(img - po, pf)
				if (dS <= 1.0 || dI >= -1.0) continue
				local tCross = dS / (dS - dI)
				local crossP = fP + (img - fP) * tCross
				// The box hull (32u wide, in a 64u hole) has to stay inside the hole from the moment its front face
				// reaches the wall until its centre crosses: coming in at an angle (tan = lateral per unit depth), its
				// front face touches the wall 16 * tan sideways before the centre's crossing point, so the centre
				// should cross 8 * tan past the hole's middle in the direction it drifts (tests/laser_portal_xjump: a
				// line through the middle hit the rim and stopped dead 16u short of the wall)
				local jd = SoloNorm(SoloFlat(img - fP)), dLat = SoloDot(jd, pl), dIn = -SoloDot(jd, pf)
				if (dIn < 0.3) continue
				local tanA = fabs(dLat) / dIn, slack = 16.0 - 8.0 * tanA - 3.0
				if (slack < 2.0) continue   // too steep to fit
				local latS = SoloDot(crossP - po, pl) * (dLat >= 0.0 ? 1.0 : -1.0)
				local crossLat = fabs(latS - 8.0 * tanA)
				if (crossLat > slack) continue

				if (best != null && crossLat >= best.crossLat - 1.0) continue
				best = { fQ = fQ, img = img, crossLat = crossLat, relZQ = (lbQ.z + lbQ.slope * fwdQ) - fQ.z }
			}
		}
		if (best == null) continue
		local img = best.img
		local dirP = SoloNorm(SoloFlat(img - fP))
		local exitDir = SoloNorm(SoloFlat(SoloLaserThrough(p, q, dirP)))
		local maxRelZ = relZP > best.relZQ ? relZP : best.relZQ
		// run-up start: back along the jump line from the take-off spot, so the bot is at full speed when it
		// leaves the ground (from a standing start at fP it jumped at 65 u/s and fell short)
		local start = fP
		foreach (runup in [48.0, 36.0, 24.0]) {
			local cS = fP - dirP * runup
			local fS = SoloFindFloor(cS.x, cS.y, fP.z + 16.0, fP.z - 16.0)
			if (fS == null || SoloInHazard(fS) || fabs(fS.z - fP.z) > 8.0) continue
			if (SoloBeamDist2D(lbP.beam, fS) < 24.0) continue
			if (!SoloClearBetween(fS, fP, 0)) continue
			start = fS; break
		}
		out.append({
			portal = p, exitPortal = q, entry = start, takeoff = fP, exit = best.fQ, image = img,
			dir = dirP, exitDir = exitDir, beamP = lbP.beam, beamQ = lbQ.beam,
			relZ = maxRelZ, duck = maxRelZ > 26.0, crossLat = best.crossLat
		})
	}
	return out
}

// Along the straight jump line from `o` in `dir`: the stretch [sIn, sOut] where the body's hull touches the line of
// `beam` (the beam runs straight on through the portal in the entry portal's image space, so one line covers both
// sides). null when the line runs along the beam.
::SoloLaserLineSpan <- function(beam, o, dir) {
	local u = SoloNorm(SoloFlat(beam.delta))
	if (u.Length() < 0.5) return null
	local k = u.x * dir.y - u.y * dir.x
	if (fabs(k) < 0.08) return null
	local d0 = u.x * (o.y - beam.start.y) - u.y * (o.x - beam.start.x)
	local r = 16.0 * (fabs(u.x) + fabs(u.y)) + 3.0   // the box hull's reach across the beam line
	local a = (-r - d0) / k, b = (r - d0) / k
	return a < b ? { sIn = a, sOut = b } : { sIn = b, sOut = a }
}

// Pick the best diagonal jump plan for portal `p` given the bot's current position `fromPos` (prefers staying on the same side).
::SoloPortalLaserPickPlan <- function(p, fromPos) {
	local plans = SoloPortalLaserPlans(p)
	if (plans.len() == 0) return null
	if (plans.len() == 1 || fromPos == null) return plans[0]
	local a = plans[0], b = plans[1]
	return SoloFlat(a.entry - fromPos).Length() <= SoloFlat(b.entry - fromPos).Length() ? a : b
}

// Check if an active laser beam crosses the bot's upcoming walking segment and is jumpable.
// Returns { dist, relZ } for the nearest jumpable beam ahead, or null.
::SoloLaserAhead <- function(o, dir, dist, fwdSpd) {
	local s = SoloLasers, t = Time()
	if (s.beams.len() == 0 || t - s.lastT > 3.0) return null
	// Jump apex is ~0.36s after takeoff; trigger early enough that the body passes over the beam near the apex.
	local lead = fwdSpd * 0.36
	if (lead < 42.0) lead = 42.0
	if (lead > 68.0) lead = 68.0
	local segLen = dist < lead + 8.0 ? dist : lead + 8.0
	if (segLen < 8.0) return null

	local heldIdx = (SoloUse.held != null && SoloUse.held.IsValid()) ? SoloEntIndex(SoloUse.held) : -1
	local ux = dir.x * segLen, uy = dir.y * segLen
	local a = ux * ux + uy * uy
	local best = null

	foreach (beam in s.beams) {
		if (heldIdx != -1 && beam.reflector == heldIdx) continue
		local vx = beam.delta.x, vy = beam.delta.y
		local c = vx * vx + vy * vy
		if (c < 1.0) continue   // vertical beam: cannot jump over
		if (fabs(beam.delta.z) > sqrt(c) * 1.5) continue   // too steep to jump over

		local wx = o.x - beam.start.x, wy = o.y - beam.start.y
		local b = ux * vx + uy * vy
		local d = ux * wx + uy * wy
		local e = vx * wx + vy * wy
		local denom = a * c - b * b

		local sN = 0.0, sD = denom, tN = 0.0, tD = denom
		if (denom < 0.0001) {
			sN = 0.0; sD = 1.0; tN = e; tD = c
		} else {
			sN = b * e - c * d
			tN = a * e - b * d
			if (sN < 0.0) { sN = 0.0; tN = e; tD = c }
			else if (sN > sD) { sN = sD; tN = e + b; tD = c }
		}
		if (tN < 0.0) {
			tN = 0.0
			if (-d < 0.0) sN = 0.0
			else if (-d > a) sN = sD
			else { sN = -d; sD = a }
		} else if (tN > tD) {
			tN = tD
			if ((-d + b) < 0.0) sN = 0.0
			else if ((-d + b) > a) sN = sD
			else { sN = -d + b; sD = a }
		}
		local sc = fabs(sN) < 0.0001 ? 0.0 : sN / sD
		local tc = fabs(tN) < 0.0001 ? 0.0 : tN / tD

		local dpx = wx + ux * sc - vx * tc
		local dpy = wy + uy * sc - vy * tc
		if (dpx * dpx + dpy * dpy > 400.0) continue   // > 20u sideways clearance

		local fwdDist = sc * segLen
		// Skip if we are already past the beam and moving away from it
		if (fwdDist < 2.0) {
			local t0 = e / c
			if (t0 < 0.0) t0 = 0.0; else if (t0 > 1.0) t0 = 1.0
			local dx0 = wx - vx * t0, dy0 = wy - vy * t0
			local nx = wx + dir.x * 8.0, ny = wy + dir.y * 8.0
			local t1 = (vx * nx + vy * ny) / c
			if (t1 < 0.0) t1 = 0.0; else if (t1 > 1.0) t1 = 1.0
			local dx1 = nx - vx * t1, dy1 = ny - vy * t1
			if (dx1 * dx1 + dy1 * dy1 > dx0 * dx0 + dy0 * dy0 + 16.0) continue
		}

		local lz = beam.start.z + beam.delta.z * tc
		local relZ = lz - o.z
		if (relZ < -4.0 || relZ > 58.0) continue   // below feet or too high to jump over

		if (best == null || fwdDist < best.dist) best = { dist = fwdDist, relZ = relZ }
	}
	return best
}

::SoloLaserProbe <- function(job) {
	local args = SoloLaserArgs()
	job.beams = []
	::SoloLaserRequest++
	job.request = ::SoloLaserRequest
	local request = job.request
	if (args == "") { SoloLaserSampleDone(request); return }
	SoloServerCmd("cmd1 solo_laser_probe " + request + args)
	SoloLater(0.5, function() : (request) { SoloLaserSampleDone(request) })
}

::SoloLaserSample <- function(request, reflector, sx, sy, sz, ex, ey, ez) {
	local start = Vector(sx, sy, sz), end = Vector(ex, ey, ez), delta = end - start
	if (delta.Length() <= 1.0) return
	local job = SoloUse.laser
	if (job != null && job.request == request) {
		job.beams.append({ start = start, delta = delta, reflector = reflector })
		return
	}
	if (SoloLasers.req == request) {
		SoloLasers.pending.append({ start = start, delta = delta, reflector = reflector })
	}
}

// Most maps want the beam bent square (90 degrees) to its next cube or panel; the bot's free aim at the ping point
// came out a few degrees off (mp_coop_fan: 2-10 degrees, so the beam drifted far off at the end of the room).
// Unless the ping is on a receiver, relay, turret or portal, a bend within this many degrees of a square one
// (left, right or straight on, relative to the incoming beam) is snapped to it.
::SOLO_LASER_SNAP_DEG <- 30.0
::SOLO_LASER_SNAP_TOL <- 0.5   // (degrees: the bent beam's yaw is done within this)
::SoloYawWrap <- function(a) {
	while (a > 180.0) a -= 360.0
	while (a < -180.0) a += 360.0
	return a
}
// the snapped yaw for a bend from the incoming beam toward target, or null to aim freely
::SoloLaserSnapYaw <- function(job, beam, point) {
	if (("free" in job) && job.free) return null
	foreach (cls in ["prop_laser_catcher", "prop_laser_relay"]) {
		if (Entities.FindByClassnameWithin(null, cls, job.target, 48.0) != null) return null
	}
	local aim = SoloFlat(job.target - point)
	if (aim.Length() < 8.0) return null
	local want = SoloVecAng(aim)[1], flat = SoloFlat(beam.delta)
	// a beam from straight above or below has no heading of its own: square to the world axes
	local base = flat.Length() > 0.3 * beam.delta.Length() ? SoloVecAng(flat)[1] : 0.0
	local rel = SoloYawWrap(want - base), snap = floor((rel + 45.0) / 90.0) * 90.0
	if (fabs(snap) > 179.0 && flat.Length() > 0.3 * beam.delta.Length()) return null   // (straight back at the emitter)
	if (fabs(SoloYawWrap(rel - snap)) > SOLO_LASER_SNAP_DEG) return null
	return SoloYawWrap(base + snap)
}

// Square bend into a plain portal: the point on the incoming beam from which a beam on the snapped heading runs
// through the portal's centre (the heading is square to the beam, so sliding along the beam moves the bent beam
// sideways), or null when the heading runs along the beam (straight on: sliding does not move it).
::SoloLaserPortalLine <- function(job, beam) {
	local r = job.snapYaw / SOLO_DEG, D = Vector(cos(r), sin(r), 0), perp = Vector(-D.y, D.x, 0)
	local k = SoloDot(beam.delta, perp)
	if (fabs(k) < 0.3 * beam.delta.Length()) return null
	local s = SoloDot(job.target - beam.start, perp) / k
	if (s < 0.0) s = 0.0
	// past the beam's end: the beam stops at the held cube itself (mp_coop_fan: it ended at the cube, 68u short of
	// the portal's line, and the bot slid the cube back to that end again and again). The world on (TraceLine sees no
	// cubes) says how much further it really runs.
	local p = beam.start + beam.delta * s
	if (s > 1.0 && SoloTrace(beam.start + beam.delta, p, Solo.bot).hit) return null
	return p
}
// the bent beam passes the portal's centre closely enough (its rim is 32u to each side)
::SOLO_LASER_PORTAL_LINE_TOL <- 20.0
::SoloLaserPortalLineOk <- function(job, out) {
	if (!("portalAim" in job) || job.portalAim == null) return true
	local r = job.snapYaw / SOLO_DEG, perp = Vector(-sin(r), cos(r), 0)
	local off = SoloDot(SoloFlat(job.target - out.start), perp)
	if (fabs(off) <= SOLO_LASER_PORTAL_LINE_TOL) return true
	SoloLog(format("laser aim: the bent beam passes %.0fu beside the portal centre - slide the cube", off))
	return false
}

// After a turn or a slide, measure again as soon as the held cube is at its new place instead of after a fixed wait
// (0.8 s per step made a 6-8 step aim take 6-10 s, mp_coop_laser_crusher). On screen the cube sits in front of the
// eyes at once (the client draws it there), but on the server it still flies to the hold point: read 0.05 s after
// the view got there, a 66-degree turn found it 30u short mid-swing (the next step overshot the heading by 12
// degrees), and an 86-degree one found it 44u off the hold point, taken for dropped. Ready = the view at the asked
// angles (2 ticks: the eye tracker reads a tick late), the cube at the hold point and still for 3 ticks.
::SOLO_LASER_STILL_U <- 0.3
::SOLO_LASER_SETTLE_MAX <- 1.0
::SoloLaserSettleThen <- function(job, pitch, yaw, fn) {
	local cube = job.cube
	local st = { t0 = Time(), eyeOk = 0, still = 0, last = cube.IsValid() ? cube.GetCenter() : Vector(0, 0, 0), poll = null }
	st.poll = function() : (job, cube, pitch, yaw, fn, st) {
		if (SoloUse.laser != job) return
		if (!cube.IsValid()) { fn(); return }
		local el = Time() - st.t0, eye = SoloEyeAngles("bot"), c = cube.GetCenter(), moved = (c - st.last).Length()
		st.last = c
		st.eyeOk = (fabs(eye.x - pitch) < 1.5 && fabs(SoloYawWrap(eye.y - yaw)) < 1.5) ? st.eyeOk + 1 : 0
		st.still = (st.eyeOk >= 2 && moved < SOLO_LASER_STILL_U && SoloHolding(cube)) ? st.still + 1 : 0
		if (st.still >= 3 || el >= SOLO_LASER_SETTLE_MAX) {
			SoloLog(format("laser aim: cube in place after %.2fs%s", el, st.still >= 3 ? "" : " (timed out)"))
			fn()
			return
		}
		SoloLater(0.0, st.poll)
	}
	SoloLater(0.0, st.poll)
}
// setang the bot, then probe the beams once the cube is in place
::SoloLaserTurnThenProbe <- function(job, pitch, yaw) {
	SoloBotCmd(format("setang %.2f %.2f 0", pitch, yaw))
	SoloLaserSettleThen(job, pitch, yaw, function() : (job) { if (SoloUse.laser == job) SoloLaserProbe(job) })
}

// the walk to a laser reach spot keeps the aim's view: the move's own "look where we go" turns stay off
::SoloLaserHoldsView <- function() {
	local job = SoloUse.laser
	return job != null && ("view" in job) && job.view != null
}

// The walk to a reach spot: within SOLO_LASER_TURN_DIST of the spot, take the view over and turn it smoothly to the
// spot's pitch and yaw (eased, capped at SOLO_LASER_TURN_RATE), so the bot faces the way it walks until it is near the
// beam and is aimed by the time it stops.
::SOLO_LASER_TURN_DIST <- 110.0
::SOLO_LASER_TURN_RATE <- 360.0   // deg/s at most
::SoloLaserReachTurnTick <- function(t) {
	local job = SoloUse.laser
	if (job == null || !("reachSpot" in job) || job.reachSpot == null) return
	local bot = Solo.bot
	if (!Solo.ready || bot == null || !bot.IsValid()) return
	local sp = job.reachSpot
	if (job.view == null) {
		if (SoloFlat(bot.GetOrigin() - sp.floor).Length() > SOLO_LASER_TURN_DIST) return
		local e = SoloEyeAngles("bot")
		job.view = { pitch = e.x, yaw = e.y, lastT = t }
		SoloLog(format("laser aim: near the spot - turn to yaw %.1f, pitch %.1f", sp.yaw, sp.pitch))
	}
	local v = job.view, dt = t - v.lastT
	v.lastT = t
	if (dt <= 0.0 || dt > 0.1) dt = 0.015
	local dy = SoloYawDiff(v.yaw, sp.yaw), dp = sp.pitch - v.pitch
	local big = fabs(dy) > fabs(dp) ? fabs(dy) : fabs(dp)
	if (big < 0.3) return
	local k = SOLO_LOOK_EASE * dt
	local f = k > 1.0 ? 1.0 : k
	local cap = SOLO_LASER_TURN_RATE * dt
	if (big * f > cap) f = cap / big
	if (big * f < 0.5) f = big < 0.5 ? 1.0 : 0.5 / big
	v.yaw += dy * f
	v.pitch += dp * f
	SoloBotCmd(format("setang %.2f %.2f 0", v.pitch, v.yaw))
}
Solo.tickFns.append(SoloLaserReachTurnTick)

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
	foreach (p, k in SoloPortal.info) {
		if (!k.open || !p.IsValid()) continue
		local hit = SoloLaserHitPortal(beam, p)
		if (hit == null) continue
		local q = SoloPortalOfGroup(k.group, 1 - k.idx)
		if (q == null || !q.IsValid() || !SoloPortal.info[q].open) continue
		return [p, q, hit]
	}
	return null
}
// A look ping on a portal with no receiver beyond it (job.portalAim): a beam the held cube bends (or its run on out
// of other portals) enters that portal inside its opening (64 x 112, the beam's centre a few units in from the rim).
::SoloLaserIntoPortal <- function(job) {
	if (!("portalAim" in job) || job.portalAim == null || !job.portalAim.IsValid()) return false
	local p = job.portalAim
	if (!(p in SoloPortal.info) || !SoloPortal.info[p].open) return false
	foreach (beam in job.beams) {
		if (beam.reflector != job.index) continue
		local hit = SoloLaserHitPortal(beam, p)
		if (hit == null) continue
		local v = hit - p.GetOrigin()
		if (fabs(SoloDot(v, p.GetLeftVector())) > 28.0 || fabs(SoloDot(v, p.GetUpVector())) > 52.0) continue
		SoloLog("laser aim: the bent beam enters " + p + " at " + SoloVecStr(hit) + " - done")
		return true
	}
	return false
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

// the line a -> b crosses portal p's plane from its front inside the opening (64 x 112, a little margin for the beam)
::SoloLaserLineInRim <- function(p, a, b) {
	local po = p.GetOrigin(), n = p.GetForwardVector()
	local da = SoloDot(a - po, n), db = SoloDot(b - po, n)
	if (da <= 0.0 || db >= 0.0) return false
	local r = a + (b - a) * (da / (da - db)) - po
	return fabs(SoloDot(r, p.GetLeftVector())) <= 28.0 && fabs(SoloDot(r, p.GetUpVector())) <= 48.0
}

// Square bend into portal p: what the beam out of its partner q should land on. Another open portal that q faces
// (mp_coop_fan: the bot's wall portal sends the beam out across the room, through the glass, into the human's
// portal in the office on the far side - the ping on p means "on through there"). Returned as its centre's image
// behind p (the point the bend aims at: a square line to it enters p at the offset that comes out of q on that
// portal's centre), or null when there is none or the line would miss p's rim. No world trace: the far side is often
// behind glass, which the laser crosses.
::SoloLaserPortalFar <- function(p) {
	if (!(p in SoloPortal.info) || !SoloPortal.info[p].open) return null
	local k = SoloPortal.info[p], q = SoloPortalOfGroup(k.group, 1 - k.idx)
	if (q == null || !q.IsValid() || !(q in SoloPortal.info) || !SoloPortal.info[q].open) return null
	local qo = q.GetOrigin(), qf = q.GetForwardVector(), best = null, bestCos = 0.95
	foreach (e, ek in SoloPortal.info) {
		if (e == null || e == p || e == q || !e.IsValid() || !ek.open) continue
		local c = e.GetOrigin(), v = c - qo, d = v.Length()
		if (d < 64.0 || d > 4096.0) continue
		local cs = SoloDot(v, qf) / d
		if (cs <= bestCos || SoloDot(e.GetForwardVector(), v * -1.0) / d < 0.7) continue   // (q faces it, it faces q)
		best = e
		bestCos = cs
	}
	if (best == null) return null
	local image = p.GetOrigin() + SoloLaserThrough(q, p, best.GetOrigin() - qo)
	local r = image - p.GetOrigin()
	if (fabs(SoloDot(r, p.GetLeftVector())) > 28.0) {
		SoloLog("laser aim: " + best + " beyond " + q + " is out of line with " + p + "'s rim - aim at the portal's centre")
		return null
	}
	SoloLog("laser aim: " + p + " -> " + q + " faces " + best + " at " + SoloVecStr(best.GetOrigin()) + " - aim at its image " + SoloVecStr(image))
	return image
}

// An open portal a look ping lands on or near (on the wall around it, mp_coop_fan: the ping hit the wall 8u behind
// the portal's plane, 20u beside its centre, and the square bend sent the beam 62u past its edge): the human means
// "through the portal". Within SOLO_LASER_PORTAL_NEAR of its rim (64 x 112) and close to its plane; nearest wins.
::SOLO_LASER_PORTAL_NEAR <- 48.0
::SoloLaserPortalNear <- function(pos) {
	local best = null, bestD = 99999.0
	foreach (p, k in SoloPortal.info) {
		if (p == null || !p.IsValid() || !k.open) continue
		local r = pos - p.GetOrigin(), n = SoloDot(r, p.GetForwardVector())
		local l = fabs(SoloDot(r, p.GetLeftVector())), u = fabs(SoloDot(r, p.GetUpVector()))
		if (n < -24.0 || n > 48.0 || l > 32.0 + SOLO_LASER_PORTAL_NEAR || u > 56.0 + SOLO_LASER_PORTAL_NEAR) continue
		local d = r.Length()
		if (d < bestD) { bestD = d; best = p }
	}
	return best
}

::SoloLaserExtend <- function(job, i, done) {
	local request = job.request
	for (; i < job.beams.len() && i < 8; i++) {
		local beam = job.beams[i], pq = SoloLaserPortalAt(beam)
		if (pq == null) continue
		local p = pq[0], q = pq[1], hitP = pq[2]
		local dir = SoloNorm(SoloLaserThrough(p, q, SoloNorm(beam.delta)))
		local from = q.GetOrigin() + SoloLaserThrough(p, q, hitP - p.GetOrigin()) + dir * 2.0, to = from + dir * 4096.0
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
		SoloShotAsk(req, Solo.bot.entindex(), from, to, SOLO_LASER_MASK)
		SoloLater(0.6, function() : (req) {
			if (req.done) return
			SoloShotDrop(req)
			req.cb(false, null)
		})
		return
	}
	done()
}

// Spots on the beams where the bot can stand and hold the cube on a beam, sending it toward the ping: a look ping
// with the cube far from every beam walks there first (the cube used to have to be right at a beam already).
// Along each beam every 24u: the bend's heading there (square or straight at the target, as the aim will turn it),
// the stand point behind the cube on that heading at the hold reach for the beam's height, a floor there with room
// for the body clear of every beam, and the cube's spot in view. Nearest first.
// Returns [{ floor, point, yaw, pitch, from, to }].
::SOLO_LASER_REACH_STEP <- 24.0
::SOLO_LASER_REACH_MAX <- 2048.0
::SoloLaserReachSpots <- function(job) {
	local bo = Solo.bot.GetOrigin(), eyeH = Solo.bot.EyePosition().z - bo.z
	if (eyeH < 56.0 || eyeH > 72.0) eyeH = 64.0
	local own = job.index, cands = [], beams = []
	// a beam the held cube stops ends at the cube: past it the beam is not drawn at all, so every spot further along
	// was missing and the bot only ever tried spots back toward the emitter (mp_coop_fan: the way to the receiver was
	// a few steps on, beyond the cube). Carry such a beam on to where it would end without the cube.
	local held = job.cube.IsValid() ? job.cube.GetCenter() : null
	foreach (beam in job.beams) {
		if (beam.reflector == own) continue
		local end = beam.start + beam.delta, len = beam.delta.Length()
		if (held != null && len > 1.0 && (end - held).Length() < 40.0) {
			local u = beam.delta * (1.0 / len), far = SoloTrace(end + u * 40.0, end + u * 4096.0, Solo.bot).pos
			SoloLog("laser aim: the beam " + SoloVecStr(beam.start) + " ends at the cube - spots on to " + SoloVecStr(far))
			beams.append({ start = beam.start, delta = far - beam.start, reflector = beam.reflector })
		} else beams.append(beam)
	}
	foreach (beam in beams) {
		local len = beam.delta.Length()
		if (len < 48.0) continue
		local steep = fabs(beam.delta.z) > 0.7 * len
		for (local s = 32.0; s <= len - 16.0 && cands.len() < 1500; s += SOLO_LASER_REACH_STEP) {
			local P = beam.start + beam.delta * (s / len)
			// the cube sends the beam out level from its own height: on a level beam that is the beam's height, so a
			// receiver (exact aim) far above or below it is out of reach; on a steep one, the point at the target's height
			if (steep ? fabs(P.z + 12.0 - job.target.z) > 16.0 : (job.free && fabs(P.z + 12.0 - job.target.z) > job.slack + 12.0)) continue
			local yaw = SoloLaserSnapYaw(job, beam, P), snap = yaw != null
			if (!snap) {
				local aim = SoloFlat(job.target - P)
				if (aim.Length() < 32.0) continue
				yaw = SoloVecAng(aim)[1]
			}
			local r = yaw / SOLO_DEG, D = Vector(cos(r), sin(r), 0), rough = P - D * 60.0
			local d = SoloFlat(rough - bo).Length()
			if (d > SOLO_LASER_REACH_MAX) continue
			cands.append({ P = P, yaw = yaw, D = D, snap = snap, bdir = beam.delta, d = d + fabs(P.z - 40.0 - bo.z) })
		}
	}
	cands.sort(function(a, b) { return a.d < b.d ? -1 : (a.d > b.d ? 1 : 0) })
	local out = [], tried = 0
	foreach (cd in cands) {
		if (tried >= 120 || out.len() >= 8) break
		local P = cd.P, D = cd.D, near = false
		foreach (o in out) if (SoloFlat(o.point - P).Length() < 48.0) { near = true; break }
		if (near) continue
		tried++
		// the cube's centre sits 12u above the beam (as the aim holds it); its reach drops as the view tilts
		local want = P.z + 12.0
		local f0 = SoloFindFloor(P.x - D.x * 60.0, P.y - D.y * 60.0, P.z - 4.0, P.z - 112.0)
		if (f0 == null) continue
		local h = (want - (f0.z + eyeH)) / SOLO_HOLD_DIST
		if (h < -0.8 || h > 0.8 || want < f0.z + 18.0) continue
		local reach = SOLO_HOLD_DIST * sqrt(1.0 - h * h), st = P - D * reach
		local f = SoloFindFloor(st.x, st.y, P.z - 4.0, P.z - 112.0)
		if (f == null || fabs(f.z - f0.z) > 8.0 || SoloInHazard(f)) continue
		h = (want - (f.z + eyeH)) / SOLO_HOLD_DIST
		if (h < -0.8 || h > 0.8) continue
		if (SoloInEntSolid(f + Vector(0, 0, SOLO_KNEE), SOLO_HALF)) continue
		// the body stays out of every beam (it would cut the beam and burn)
		local body = f + Vector(0, 0, 36.0), hitBeam = false
		foreach (b in beams) {
			local cp = SoloLaserClosest(b, body)
			if (SoloFlat(cp - body).Length() < 22.0 && cp.z > f.z - 2.0 && cp.z < f.z + 76.0) { hitBeam = true; break }
		}
		if (hitBeam) continue
		local eye = f + Vector(0, 0, eyeH), cube = Vector(P.x, P.y, want)
		if (SoloTrace(eye, cube, SoloIgnore()).hit || SoloInEntSolid(cube, 0.0)) continue
		// the bent beam's way on, level from the cube's height: straight at the target, or along the square heading as
		// far as the target. Checked later with the engine's laser trace (SoloLaserReachFrom).
		// The aim settles the cube a little under that (the held cube sags: it ends 10u over the beam), and the bent
		// beam leaves from there. Check at that height: mp_coop_fan, at 12u over the beam the line cleared the top of a
		// low wall that the real bent beam ran into, and at 6u under even the lines past its end were blocked.
		local low = Vector(P.x, P.y, want - 2.0)
		local far = Vector(job.target.x, job.target.y, low.z)
		if (cd.snap) far = low + D * SoloFlat(job.target - P).Length()
		if (SoloLaserCrossesBlock(job, low + D * 20.0, far)) continue
		local pitch = -atan2(h, sqrt(1.0 - h * h)) * SOLO_DEG
		// the cube ends up to 10u off the planned point along the beam (mp_coop_fan: 9u short, and the bent beam that
		// cleared the low wall's end on paper clipped it): the line has to clear from 12u either way too
		local bu = SoloNorm(SoloFlat(cd.bdir)), checks = []
		foreach (sh in [0.0, -12.0, 12.0]) checks.append({ from = low + bu * sh + D * 20.0, to = far + bu * sh })
		out.append({ floor = f, point = P, yaw = cd.yaw, pitch = pitch, from = checks[0].from, to = checks[0].to, checks = checks })
	}
	return out
}

// A bent beam really stopped at a block (an obstacle the probe found, which a trace may not see: mp_coop_fan, the trace
// ran clear where the beam stopped at a low wall). Only the spot itself, 40u to each side and 64u up and down: the way
// on is often right beside it (mp_coop_fan: a few steps along the beam the bent beam passes the low wall's end to the
// receiver; a wide block threw those spots out too). True when the line from -> to runs into one.
::SoloLaserCrossesBlock <- function(job, from, to) {
	if (!("blocks" in job)) return false
	foreach (b in job.blocks) {
		local s0 = SoloDot(SoloFlat(from - b.pt), b.dir), s1 = SoloDot(SoloFlat(to - b.pt), b.dir)
		if (s0 >= -4.0 || s1 < -8.0) continue
		local x = from + (to - from) * (-s0 / (s1 - s0)), v = x - b.pt
		if (fabs(b.dir.x * v.y - b.dir.y * v.x) <= 40.0 && fabs(v.z) <= 64.0) return true
	}
	return false
}

// Where a bent beam checked from a reach spot counts as arriving: the pinged portal (its wall stops the trace at the
// opening; the target itself is an image behind it), else the target.
::SoloLaserReachGoal <- function(job) {
	local pe = ("portalEnt" in job) ? job.portalEnt : null
	return (pe != null && pe.IsValid()) ? pe.GetOrigin() : job.target
}

// The engine's laser trace (solid + moveable: through glass and gratings, stopped by walls, cubes, doors) from
// `from` to `to`; cb(hit point). Falls back to the world trace.
::SoloLaserTraceAsync <- function(from, to, cb) {
	if (::SoloShotEngine == false) { cb(SoloTrace(from, to, Solo.bot).pos); return }
	local req = { kind = "laser", cb = null, done = false }
	req.cb = function(ok, hit) : (req, from, to, cb) {
		if (req.done) return
		req.done = true
		cb(ok ? hit : SoloTrace(from, to, Solo.bot).pos)
	}
	SoloShotAsk(req, Solo.bot.entindex(), from, to, SOLO_LASER_MASK)
	SoloLater(0.6, function() : (req) {
		if (req.done) return
		SoloShotDrop(req)
		req.cb(false, null)
	})
}

// From spots[i] on: the first spot whose bent beam really gets to the target (a spot whose beam would stop at a wall
// on the way is no place to bend it from: mp_coop_fan, the bot walked to the near beam and bent it at the far
// receiver, and the beam stopped at a wall halfway), then walk there. A spot it cannot walk to goes on with the next.
::SoloLaserReachFrom <- function(job, spots, i) {
	if (SoloUse.laser != job) return
	if (i >= spots.len()) {
		job.reaching = false
		SoloLaserFinish(SoloBriefMsg("laser_no_redirect", "봇: 그쪽으로 레이저를 보낼 수 있는 자리가 없음"))
		return
	}
	job.reaching <- true
	if (i == 0) {
		local s = ""
		foreach (o in spots) s += " " + SoloVecStr(o.point)
		SoloLog("laser aim: reach spots on the beams (nearest first):" + s)
	}
	SoloLaserReachCheck(job, spots, i, 0)
}
// spots[i]'s check line k (and the rest after it): all clear -> walk there, one blocked -> the next spot
::SoloLaserReachCheck <- function(job, spots, i, k) {
	local sp = spots[i]
	if (k >= sp.checks.len()) { SoloLaserReach(job, spots, i); return }
	local ln = sp.checks[k], goal = SoloLaserReachGoal(job)
	SoloLaserTraceAsync(ln.from, ln.to, function(hit) : (job, spots, i, k, sp, ln, goal) {
		if (SoloUse.laser != job) return
		local len = (ln.to - ln.from).Length(), got = (hit - ln.from).Length()
		if (got < len - 24.0 && (hit - goal).Length() > 56.0) {
			SoloLog(format("laser aim: spot %s - the bent beam (line %d) would stop at %s, %.0fu short", SoloVecStr(sp.point), k, SoloVecStr(hit), len - got))
			SoloLaserReachFrom(job, spots, i + 1)
			return
		}
		SoloLaserReachCheck(job, spots, i, k + 1)
	})
}

// The beam near the cube cannot be reached from where the bot stands (no floor to slide to, too far to slide):
// start over from a reach spot instead, once per ping. True when the walk started.
::SOLO_LASER_REACH_TRIES <- 6
::SoloLaserTryReach <- function(job, here) {
	if (job.reached >= SOLO_LASER_REACH_TRIES) return false
	local all = SoloLaserReachSpots(job), spots = []
	// not the spot the cube is at now (that is what failed)
	foreach (sp in all) if (here == null || SoloFlat(sp.point - here).Length() >= 48.0) spots.append(sp)
	if (spots.len() == 0) return false
	SoloLog("laser aim: walk to another spot on a beam")
	job.reached++
	job.point = null
	job.snapYaw = null
	job.steep = false
	job.attempt = 0
	SoloLaserReachFrom(job, spots, 0)
	return true
}

// Walk to spots[i] holding the cube, turn to its heading and measure again (the usual aim takes over from there);
// a spot the bot cannot get to tries the next one.
::SoloLaserReach <- function(job, spots, i) {
	local sp = spots[i]
	SoloLog(format("laser aim: walk to %s to hold the cube on the beam at %s (yaw %.1f, pitch %.1f)",
		SoloVecStr(sp.floor), SoloVecStr(sp.point), sp.yaw, sp.pitch))
	SoloHud("봇: 레이저를 굴절시킬 자리로 이동", 1.2)
	job.reaching <- true
	// Walk there looking where it goes, and turn to the spot's view only on the last stretch (SoloLaserReachTurnTick):
	// holding the aim's view the whole way had the bot walk sideways or backwards across the room, which looked odd.
	// The turn is done by the time it arrives, so the measure can still start at once.
	job.view <- null
	job.reachSpot <- sp
	SoloBotGoToThen(sp.floor, null, function(ok) : (job, spots, i, sp) {
		if (SoloUse.laser != job) return
		job.reaching = false
		job.view = null
		job.reachSpot = null
		if (!ok && SoloFlat(Solo.bot.GetOrigin() - sp.floor).Length() > 32.0) {
			SoloLog("laser aim: could not reach " + SoloVecStr(sp.floor) + " - try the next spot")
			SoloLaserReachFrom(job, spots, i + 1)
			return
		}
		SoloLaserTurnThenProbe(job, sp.pitch, sp.yaw)
	})
}

::SoloLaserSampleDone <- function(request) {
	if (SoloLasers.req == request) {
		SoloLasers.req = 0
		local rawN = SoloLasers.pending.len()
		SoloLaserExtendSync(SoloLasers.pending)
		SoloLasers.beams = SoloLasers.pending
		SoloLasers.pending = []
		SoloLasers.lastT = Time()
		local sig = ""
		foreach (b in SoloLasers.beams) {
			local e = b.start + b.delta
			sig += format(" (%.0f,%.0f,%.0f->%.0f,%.0f,%.0f)", b.start.x, b.start.y, b.start.z, e.x, e.y, e.z)
		}
		if (!("logSig" in SoloLasers) || SoloLasers.logSig != sig) {
			SoloLasers.logSig <- sig
			SoloLog(format("lasers: %d raw -> %d total:%s", rawN, SoloLasers.beams.len(), sig))
		}
		return
	}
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
	// (the engine's pickup events first: the geometry alone took a cube still flying to the hold point for dropped)
	if (SoloUse.held != cube || (SoloCubeHeldBy(Solo.bot) != cube && !SoloHolding(cube))) { SoloLog("laser aim: the bot no longer holds " + cube); SoloUse.laser = null; return }
	local c = cube.GetCenter(), best = null, bestBeam = null, nearest = 128.0
	local goal = ("goal" in job) ? job.goal : job.target
	local reflected = false, out = null, outDist = 64.0
	foreach (beam in job.beams) {
		if (beam.reflector == job.index) {
			reflected = true
			if (job.snapYaw == null && (job.point != null || job.free) && (SoloLaserClosest(beam, goal) - goal).Length() < job.slack) {
				::SoloLaserBends++   // (map hints: mapfix/mp_coop_fan.nut)
				SoloLaserFinish("봇: 레이저를 그쪽으로 굴절")
				return
			}
			// the beam leaving the cube itself (not its continuation out of a portal): where it really goes
			local d = (beam.start - c).Length()
			if (d < outDist) { out = beam; outDist = d }
			continue
		}
		local p = SoloLaserClosest(beam, c)
		// a beam the cube itself stops ends at the cube's near face, short of its centre: the closest point is that end,
		// and moving the cube onto it pushed the end back again, so the bot backed away along the beam step by step
		// (mp_coop_fan: 159 -> 143 -> 125). The cube is already on that beam's line: take the line itself.
		if ((beam.start + beam.delta - c).Length() < 40.0) {
			local tl = SoloDot(c - beam.start, beam.delta) / SoloDot(beam.delta, beam.delta)
			if (tl > 1.0) p = beam.start + beam.delta * tl
		}
		local d = (p - c).Length()
		if (d >= nearest || (d > 1.0 && SoloTrace(c, p, Solo.bot).hit)) continue
		best = p
		bestBeam = beam
		nearest = d
	}
	// Into a plain portal: the beam entering the portal's opening is the whole point. mp_coop_fan: the bent beam went
	// in 7u off the centre and came out of the partner, but its heading was 0.9 degrees off square, the slide to fix
	// that had no room by a wall, and the bot said it could not send the laser.
	if (reflected && SoloLaserIntoPortal(job)) {
		::SoloLaserBends++
		SoloLaserFinish("봇: 레이저를 포탈로 보냄")
		return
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
					SoloLaserTurnThenProbe(job, SoloEyeAngles("bot").x, SoloVecAng(SoloFlat(near - eyePos))[1])
					return
				}
			}
			// no beam at hand: walk to a spot where the cube can sit on a beam and send it toward the ping
			if (job.reached < 1) {
				local spots = SoloLaserReachSpots(job)
				if (spots.len() > 0) { job.reached++; SoloLaserReachFrom(job, spots, 0); return }
				if (job.beams.len() > 0) {
					SoloLog("laser aim: no spot to hold the cube on any beam;" + parts)
					SoloLaserFinish(SoloBriefMsg("laser_no_redirect", "봇: 레이저를 굴절시킬 자리가 없음"))
					return
				}
			} else {
				SoloLog("laser aim: still no beam at the cube " + SoloVecStr(c) + " after walking to the spot;" + parts)
				SoloLaserFinish(SoloBriefMsg("laser_no_reach", "봇: 큐브에 레이저가 닿지 않음"))
				return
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
		// A receiver beyond the pinged portal: the cube's level beam toward its image must enter the portal's opening.
		// mp_coop_tripleaxis: the partner sat lower than the receiver, the image was 192u above the wall portal's
		// centre, and the bot held the cube up there on the ceiling beam and shot over the portal. Out of the rim: aim
		// through the portal itself (square bend at the portal's height), as for a portal with no receiver.
		if (("behindPortal" in job) && job.behindPortal != null && job.behindPortal.IsValid()) {
			local from = job.steep ? Vector(best.x, best.y, job.target.z) : best
			if (!SoloLaserLineInRim(job.behindPortal, from, job.target)) {
				local pe = job.behindPortal
				SoloLog("laser aim: a level beam from " + SoloVecStr(from) + " to the receiver's image misses " + pe + "'s rim - aim through the portal")
				local t2 = pe.GetOrigin() + pe.GetForwardVector() * 1.0
				local far = SoloLaserPortalFar(pe)
				if (far != null) t2 = far
				job.target = t2
				job.goal = t2
				job.sig.pos = t2
				job.free = false
				job.portalAim = pe
				job.behindPortal = null
			}
		}
		if (job.steep) {
			local t = (job.target.z - bestBeam.start.z) / bestBeam.delta.z
			t = t < 0.0 ? 0.0 : (t > 1.0 ? 1.0 : t)
			best = bestBeam.start + bestBeam.delta * t
		}
		job.point = best
		job.snapYaw <- SoloLaserSnapYaw(job, bestBeam, best)
		// square bend into a portal: hold the cube where the bent beam's line passes the portal's centre
		if (job.snapYaw != null && ("portalAim" in job) && job.portalAim != null && !job.steep) {
			local p2 = SoloLaserPortalLine(job, bestBeam)
			if (p2 != null && SoloFlat(p2 - best).Length() <= 160.0) {
				SoloLog("laser aim: square bend into " + job.portalAim + " - hold the cube at " + SoloVecStr(p2) + " on the beam")
				best = p2
				job.point = best
			}
		}
		SoloLog("laser aim: beam at " + SoloVecStr(best) + (job.steep ? " (steep: hold at the target's height)" : "") + " -> " + SoloVecStr(job.target)
			+ (job.snapYaw != null ? format(" (square bend: yaw %.1f)", job.snapYaw) : " (free aim)"))
	}
	// a square bend is done once the beam leaving the cube runs on the snapped heading
	if (job.snapYaw != null && out != null && fabs(SoloYawWrap(SoloVecAng(SoloFlat(out.delta))[1] - job.snapYaw)) < SOLO_LASER_SNAP_TOL
		&& (!job.steep || fabs(out.start.z - job.target.z) <= 3.0) && SoloLaserPortalLineOk(job, out)) {
		::SoloLaserBends++
		SoloLaserFinish("봇: 레이저를 그쪽으로 굴절")
		return
	}
	// Turning to the target swings the held cube around the bot: a big turn can carry it more than 128u off the beam
	// (mp_coop_laser_crusher: a 118-degree turn left the cube 137u from the floor beam, and the bot gave up). The beam
	// point is already known: while that beam is still there, slide the cube back to it instead.
	if (best == null && job.point != null) {
		foreach (beam in job.beams) {
			if (beam.reflector == job.index) continue
			if ((SoloLaserClosest(beam, job.point) - job.point).Length() > 16.0) continue
			best = job.point
			SoloLog("laser aim: the turn swung the cube " + SoloVecStr(c) + " off the beam - slide it back to " + SoloVecStr(best))
			break
		}
	}
	if (job.attempt >= (job.snapYaw != null ? 12 : 8) || best == null) {
		SoloLaserFinish(SoloBriefMsg("laser_no_reach", reflected ? "봇: 레이저가 핑 위치에 닿지 않음" : "봇: 큐브에 레이저가 닿지 않음"))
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
	if (aim.Length() < 8.0 || fwd.Length() < 0.1) { SoloLaserFinish(SoloBriefMsg("laser_no_redirect", "봇: 레이저 방향을 잡을 수 없음")); return }
	local eye = SoloEyeAngles("bot")
	local yawError = SoloYawWrap((job.snapYaw != null ? job.snapYaw : SoloVecAng(aim)[1]) - SoloVecAng(fwd)[1])
	// Close to the floor, intersect the bottom half of the cube instead of
	// driving the grip into the floor to align the two centres.
	local wantedZ = point.z + 12.0, nowZ = c.z
	if (job.steep) {
		wantedZ = job.target.z
		if (out != null) nowZ = out.start.z   // (the bent beam's own height, not the cube centre's)
	}
	// The held cube's height answers the view pitch as -SOLO_HOLD_DIST per unit of sin(pitch) only when it hangs free;
	// near the floor or a wall it moves far less (mp_coop_laser_crusher: 30 -> 13 degrees lifted it 3u, and steps of
	// 3 degrees each took 6 steps). From the second step at the same stand, use the response the last step measured.
	local sNow = sin(eye.x / SOLO_DEG), gain = -SOLO_HOLD_DIST, bo = Solo.bot.GetOrigin()
	if (("hLast" in job) && job.hLast != null && job.hLast.bent == (out != null) && SoloFlat(bo - job.hLast.bo).Length() < 2.0) {
		local ds = sNow - job.hLast.s
		if (fabs(ds) > 0.03) {
			gain = (nowZ - job.hLast.z) / ds
			if (gain > -0.35 * SOLO_HOLD_DIST) gain = -0.35 * SOLO_HOLD_DIST
			if (gain < -2.0 * SOLO_HOLD_DIST) gain = -2.0 * SOLO_HOLD_DIST
		}
	}
	job.hLast <- { s = sNow, z = nowZ, bent = out != null, bo = bo }
	local height = sNow + (wantedZ - nowZ) / gain
	height = height < -0.8 ? -0.8 : (height > 0.8 ? 0.8 : height)
	local pitch = atan2(height, sqrt(1.0 - height * height)) * SOLO_DEG
	if (job.steep && out == null) pitch = eye.x   // (see below: no height to match before the cube bends the beam)
	local angles = format("setang %.2f %.2f 0", pitch, eye.y + yawError)
	job.attempt++
	SoloLog("laser aim: step " + job.attempt + " cube " + SoloVecStr(c) + " eye " + SoloVecStr(eye)
		+ (out != null ? " bent " + SoloVecStr(out.start) + " dir " + SoloVecStr(SoloNorm(out.delta)) : "")
		+ (gain != -SOLO_HOLD_DIST ? format(" (height gain %.0f)", gain) : "") + " -> " + angles)
	local zTol = job.steep ? 3.0 : 6.0
	// A steep beam crosses every height: until the cube bends it there is no height to match yet (the cube's centre
	// off the beam says nothing about it), so only the heading counts; the slide puts the cube on the beam and the
	// bent beam's own height is matched from there
	local zOff = fabs(nowZ - wantedZ) > zTol && fabs(pitch - eye.x) > 1.0
	if (job.steep && out == null) zOff = false
	local yawOff = fabs(yawError) >= (job.snapYaw != null ? SOLO_LASER_SNAP_TOL : 1.0)
	// Where the cube will be once the view is turned: it sits at the hold point, so it swings around the eye by the
	// yaw change (and its reach across the floor goes with the pitch's cosine). A small heading fix is then made on
	// the way during the slide instead of on a step of its own.
	local eyeP = Solo.bot.EyePosition(), rel = SoloFlat(c - eyeP), ry = yawError / SOLO_DEG
	local reachK = cos(pitch / SOLO_DEG) / cos(eye.x / SOLO_DEG)
	local relR = Vector(rel.x * cos(ry) - rel.y * sin(ry), rel.x * sin(ry) + rel.y * cos(ry), 0) * reachK
	local shift = SoloFlat(point - eyeP) - relR
	local turnOnSlide = yawOff && !zOff && fabs(yawError) <= 10.0 && shift.Length() >= 5.0 && shift.Length() <= 160.0
	if (zOff || (yawOff && !turnOnSlide)) {
		SoloLaserTurnThenProbe(job, pitch, eye.y + yawError)
		return
	}
	if (turnOnSlide) SoloLog(format("laser aim: turn %.1f degrees on the slide", yawError))

	// aimed right but stopped short (a wall or panel between the cube and the target: mp_coop_fan, the bent beam ran
	// straight at the receiver and ended at a wall 330u on): sliding the cube cannot get past that, another spot can
	if (out != null && !yawOff) {
		local g = SoloLaserReachGoal(job), od = SoloFlat(out.delta), ol = od.Length()
		if (ol > 1.0) {
			local u = od * (1.0 / ol), gv = SoloFlat(g - out.start), along = SoloDot(gv, u)
			local off = fabs(u.x * gv.y - u.y * gv.x)
			if (along > 0.0 && off <= 32.0 && ol < along - 48.0) {
				local end = out.start + out.delta
				if (!("blocks" in job)) job.blocks <- []
				job.blocks.append({ pt = end, dir = u })
				SoloLog(format("laser aim: the bent beam heads at the target but stops at %s, %.0fu short - try another spot", SoloVecStr(end), along - ol))
				if (SoloLaserTryReach(job, c)) return
				SoloLaserFinish(SoloBriefMsg("laser_no_redirect", "봇: 레이저가 중간에 막힘 (굴절시킬 다른 자리 없음)"))
				return
			}
		}
	}
	local origin = Solo.bot.GetOrigin()
	if (shift.Length() < 5.0 || shift.Length() > 160.0) {
		if (!reflected && shift.Length() > 160.0 && SoloLaserTryReach(job, c)) return
		SoloLaserFinish(SoloBriefMsg("laser_no_reach", reflected ? "봇: 레이저가 핑 위치에 닿지 않음" : "봇: 큐브에 레이저가 닿지 않음"))
		return
	}
	local dest = origin + shift
	local floor = SoloFindFloor(dest.x, dest.y, origin.z + 16, origin.z - 16)
	if (floor == null || SoloInHazard(floor) || !SoloWalkableWide(origin, floor)) {
		// sliding the cube into a portal's line: the full slide can end close to a wall (mp_coop_fan: 99u along the
		// beam toward the wall the beam stops at - the wide 21u margin refused it). Take the body's own margin, and
		// if even that fails the shortest slide that still puts the bent beam inside the portal's rim.
		floor = null
		if (("portalAim" in job) && job.portalAim != null && job.snapYaw != null) {
			local sl = shift.Length(), dir = shift * (1.0 / sl), why = ""
			local r = job.snapYaw / SOLO_DEG, perp = Vector(-sin(r), cos(r), 0)
			local off0 = out != null ? fabs(SoloDot(SoloFlat(job.target - out.start), perp)) : sl
			for (local back = 0.0; back <= sl - 4.0; back += 4.0) {
				if (off0 - (sl - back) > SOLO_LASER_PORTAL_LINE_TOL && back > 0.0) break   // (no longer inside the rim)
				local q = origin + dir * (sl - back)
				local f = SoloFindFloor(q.x, q.y, origin.z + 16, origin.z - 16)
				if (f == null) { why = "no floor"; continue }
				if (SoloInHazard(f)) { why = "hazard"; continue }
				if (!SoloWalkableW(origin, f, 17.0)) {   // (the hull's real half-width 16: at 15 it walked to 4u short of the wall and stuck, mp_coop_fan)
					 why = "not walkable"; continue }
				floor = f
				if (back > 0.0) SoloLog(format("laser aim: slide shortened by %.0fu (%s at the full slide)", back, why))
				break
			}
			if (floor == null) SoloLog("laser aim: no room to slide the cube " + format("%.0fu", sl) + " toward the portal's line (" + why + ")")
		}
		if (floor == null) {
			if (!reflected && SoloLaserTryReach(job, c)) return
			SoloLaserFinish(SoloBriefMsg("laser_no_reach", "봇: 레이저에 큐브를 맞출 자리가 없음"))
			return
		}
	}
	local slidePitch = pitch, slideYaw = eye.y + yawError
	SoloBotCmd(format("setang %.2f %.2f 0", slidePitch, slideYaw))   // (held on the way: keepFacing)
	// (nearOk: stopped against a wall within 24u counts as there - no "path blocked" chat, no jump with the cube)
	SoloBotFollow([{ pos = floor, type = "walk", portal = null, arrive = 4.0, nearOk = 24.0 }], floor, function(ok) : (job, slidePitch, slideYaw, floor) {
		if (SoloUse.laser != job) return
		// stopped a few units short (pressed against a wall, mp_coop_fan: 4u): the beam may well be bent right from
		// here - measure again rather than give up
		if (!ok && SoloFlat(Solo.bot.GetOrigin() - floor).Length() > 24.0) { SoloLaserFinish(SoloBriefMsg("laser_no_reach", "봇: 레이저에 큐브를 맞출 수 없음")); return }
		SoloLaserTurnThenProbe(job, slidePitch, slideYaw)
	})
	job.move = SoloBot.move
	job.move.keepFacing <- true
}

// "Put down" ping: the human looks at the cube the bot carries -> drop it right there.
// Over (or right next to) a cube button it is set down on the button's centre.
::SoloBotPutDownHere <- function() {
	local cube = SoloUse.held
	if (cube == null || !cube.IsValid()) { cube = SoloCubeHeldBy(Solo.bot); SoloUse.held = cube }
	if (cube == null) { SoloHud(SoloBriefMsg("nothing_held", "봇이 들고 있는 큐브가 없음"), 1.2); return }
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
		if (!ok) { SoloHud(SoloBriefMsg("cant_place", "봇이 큐브를 못 놓음"), 1.5); return }
		SoloHud(placeAt ? "봇: 큐브를 버튼에 놓음" : "봇: 큐브 놓음", 1.0)
	}, placeAt)
}

// Put the held cube down at floor point `dest` (on a cube button: its centre)
::SoloBotPutDown <- function(dest) {
	if (SoloUse.held == null) { SoloHud(SoloBriefMsg("nothing_held", "봇이 들고 있는 큐브가 없음"), 1.2); return }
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
	if (spot == null) { SoloHud(SoloBriefMsg("cant_place", "큐브를 놓을 자리 옆에 설 곳이 없음"), 1.5); return }
	SoloLog("put down at " + SoloVecStr(dest) + " from " + SoloVecStr(spot) + (cubeBtn ? " (button " + cubeBtn + ")" : ""))
	SoloHud("봇: 큐브 놓으러 감", 1.0)
	SoloBotGoThenDo(spot, "no_path", "봇이 그곳까지 못 감", function() : (dest, cubeBtn) {
		SoloBotFace(dest + Vector(0, 0, 16))
		SoloLater(0.5, function() : (dest, cubeBtn) {
			local cube = SoloUse.held
			SoloBotDrop(function(ok) : (cube, dest, cubeBtn) {
				if (!ok) { SoloHud(SoloBriefMsg("cant_place", "봇이 큐브를 못 놓음"), 1.5); return }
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
	foreach (j in H.jobs) if (!j.given && j.cube.IsValid()) {
		j.given = true; jobs.append(j)
		// solo_handover sets m_bSilentDropAndPickup around PickupObject so OnPhysGunPickup is skipped while
		// OnPhysGunDrop still fires; record the new holder and ignore the in-flight drop output for 0.15 s.
		SoloHookCubePickup(j.cube)
		SoloSetCubeHolder(j.cube, j.to, Time() + 0.15)
	}
	H.jobs = []
	SoloLog("swap: plugin handed over " + jobs.len() + " cube(s)")
	SoloLater(0.3, function() : (jobs) {
		foreach (j in jobs) {
			if (!j.cube.IsValid()) continue
			local held = SoloHoldErrorOf(j.to, j.cube) < 44
			if (held && j.to == Solo.bot) SoloUse.held = j.cube
			if (!held) {
				if (j.cube in SoloPickEvents.holder && SoloPickEvents.holder[j.cube].who == j.to) delete SoloPickEvents.holder[j.cube]
				SoloLog("swap: " + j.cube + " is not in " + j.to + "'s hands after the hand-over (hold err " +
					SoloHoldErrorOf(j.to, j.cube) + ")")
			}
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
	// a ping on the top of an entity floor (a lobby platform is a func_door_rotating: mp_coop_lobby_3) is a floor
	// ping, never a door's face - the world trace goes on through it all the same
	if ("normal" in sig && sig.normal != null && sig.normal.z > 0.7) return null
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
		SoloUse.wait = { dest = b.dest, hit = b.hit, nextTry = Time(), door = door, tries = 0 }
		SoloHud(SoloBriefMsg("wait_door", "봇: 문 앞에서 대기 - 열리면 통과"), 1.5)
	}
	if (b.front != null && (Solo.bot.GetOrigin() - b.front).Length() > 48) {
		SoloBotGoToThen(b.front, [], function(ok) : (arm, b) {
			if (!ok && (Solo.bot.GetOrigin() - b.front).Length() > 120) { SoloHud(SoloBriefMsg("no_path", "봇이 문 앞까지 못 감"), 1.5); return }
			arm()
		})
	} else arm()
}

::SoloUseTickWait <- function(t) {
	local w = SoloUse.wait
	if (SoloBot.move != null || SoloPath.search != null || t < w.nextTry) return
	// (no time limit: waits until the door lets it through or the user gives another order)
	if ((Solo.bot.GetOrigin() - w.dest).Length() < 40) { SoloUse.wait = null; SoloHud("봇: 문 통과", 1.0); return }
	w.nextTry = t + 0.25
	if (w.door != null && w.door.IsValid() && (w.door in SoloDoors) && !SoloDoorPassable(w.door)) return   // still shut or still opening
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

// the due entries of a SoloLater / SoloSysLater queue, oldest first (one that throws does not stop the others)
::SoloLaterRun <- function(q, t) {
	if (q.len() == 0) return
	local due = []
	for (local i = q.len() - 1; i >= 0; i--)
		if (t >= q[i].t) { due.insert(0, q[i]); q.remove(i) }
	foreach (j in due) {
		try { j.fn() } catch (e) { SoloLog("later: a timer failed: " + e) }
	}
}

::SoloUseTick <- function(t) {
	if (!Solo.ready) return
	SoloLaterRun(::SoloSysLaterQ, t)
	SoloLaterRun(SoloUse.later, t)
	SoloCubesScanTick(t)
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
// menu, and that ping on screen, as that will be. (The floor button wedges' icons are fixed: radialmenu_solo.txt.) While stacking it is what the bot will hold once the
// stacked actions are done (SoloStackHandsAfter): the next ping goes after them.
::SoloBotHandsNow <- function() {
	local held = (SoloUse.held != null && SoloUse.held.IsValid() && SoloHolding(SoloUse.held)) ? SoloUse.held : SoloCubeHeldBy(Solo.bot)
	return held == null ? 0 : (SoloIsReflectCube(held) ? 2 : 1)
}
::SoloBotHandsSent <- -1
::SoloBotHandsTick <- function() {
	SoloStackHandsWatch()
	// stacking: the menu's icons for the hands after the stacked actions; the now key held: for the hands now (stack.nut)
	local h = (SoloStack.on && SoloStack.run == null && !SoloNowHeld()) ? SoloStackHandsAfter(SoloStack.items) : SoloBotHandsNow()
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
	// pressed in flight while the walk up to it was still waiting for the landing (mp_coop_fling_1: bouncing on gel,
	// the press came mid-air, then the landed walk found no way and said it could not reach the button): that walk
	// has nothing left to do
	if ("walk" in r && r.walk != null && SoloBotMoveIs(r.walk)) {
		SoloLog("button pressed on the way - the walk up to it is dropped")
		SoloPathCancel(); SoloBot.move = null; SoloBot.pending = null
		// steering off a floor portal's rise toward the button (report 50): back over the portal, so the loop the
		// human uses goes on instead of the bot landing beside it
		local s = SoloBotThrow
		if (::SoloBotFlung != 0.0 && s.portal && s.steerTo != null && s.org != null) {
			s.steerTo = null; s.returnTo = s.org
			SoloLog("pressed rising out of a floor portal - steering back over it at " + SoloVecStr(s.org))
		}
	}
}
// Is the move with this onDone still the bot's move (walking, waiting to land, or its path being searched)?
::SoloBotMoveIs <- function(onDone) {
	if (SoloBot.move != null && "onDone" in SoloBot.move && SoloBot.move.onDone == onDone) return true
	if (SoloBot.pending != null && SoloBot.pending.onDone == onDone) return true
	local s = SoloPath.search
	return s != null && "onDone" in s && s.onDone == onDone
}
::SoloReachTick <- function(t) {
	local r = SoloUse.reach
	if (r == null || !Solo.ready) return
	if (!r.btn.IsValid()) { SoloUse.reach = null; return }
	if (t <= r.until && SoloBotCanReach(r.btn)) { SoloBotReachPress(); return }
	if ("cantSay" in r && r.cantSay) {
		// the line held back by SoloBotCantReachButton: said once the bot stands (not a gel bounce's touch) or time is up
		if (!SoloOnGround(Solo.bot)) r.standT = null
		else if (r.standT == null) r.standT = t
		if (t > r.until || (r.standT != null && t - r.standT >= SOLO_CANT_REACH_STAND)) {
			r.cantSay = false
			SoloLog("armed press of " + r.btn + " still not done " + (t > r.until ? "(ran out)" : "after landing") + " - cant-reach line")
			SoloBrief("cant_reach_use")
		}
	}
	if (t > r.until) SoloUse.reach = null
}
Solo.tickFns.append(SoloReachTick)

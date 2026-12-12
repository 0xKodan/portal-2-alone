// Exit lift ("ending elevator") assist.
// Every standard chamber ends in two assembly-station tubes: trigger_playerteam "[prefix]blue-trigger_exit_lift"
// (Atlas) and "[prefix]orange-trigger_exit_lift" (P-body). The level ends once each player stands in their own.
// A move ping anywhere near those tubes sends the bot into the tube of ITS colour, so no swap is needed.

::SOLO_EXIT_NEAR <- 220.0    // ping within this horizontal distance of a tube counts as "at the exit"
::SOLO_EXIT_NEAR_Z <- 192.0

::SoloExitLiftBounds <- function(e, color, prefix) {
	local box = SoloEntWorldBox(e), mins = box.mins, maxs = box.maxs
	return { ent = e, color = color, prefix = prefix, center = (mins + maxs) * 0.5, mins = mins, maxs = maxs, floor = null }
}

// The tubes never move, so each one's box and floor are worked out once per map (the floor probe is costly on maps with
// many entity floors, and the badge tick, the exit-lift tick and every follow update near the exit all ask: in the hub
// those probes on top of a path search ran past the script time limit - SQQuerySuspend - and the bot stayed put).
// A killed trigger (the level ending) drops out of the list as before.
::SoloExitLiftCache <- null
::SoloExitLifts <- function() {
	if (::SoloExitLiftCache == null || ::SoloExitLiftCache.map != GetMapName()) {
		local all = SoloExitLiftsScan()
		if (!Solo.ready) return all
		::SoloExitLiftCache = { map = GetMapName(), lifts = all }
	}
	local out = []
	foreach (l in ::SoloExitLiftCache.lifts) if (l.ent.IsValid()) out.append(l)
	return out
}
::SoloExitLiftsScan <- function() {
	local out = [], e = null
	while ((e = Entities.FindByClassname(e, "trigger_playerteam")) != null) {
		local n = e.GetName(), suffix = "trigger_exit_lift"
		if (n.len() < suffix.len() || n.slice(n.len() - suffix.len()) != suffix) continue
		local head = n.slice(0, n.len() - suffix.len())   // e.g. "InstanceAuto8-blue-"
		local color = null, prefix = ""
		foreach (c in ["blue", "orange"]) {
			local tag = c + "-"
			if (head.len() >= tag.len() && head.slice(head.len() - tag.len()) == tag) { color = c; prefix = head.slice(0, head.len() - tag.len()) }
		}
		if (color == null) continue
		local l = SoloExitLiftBounds(e, color, prefix), c = l.center
		l.floor = SoloFindFloor(c.x, c.y, l.maxs.z, l.mins.z - 160)
		if (l.floor == null) l.floor = Vector(c.x, c.y, l.mins.z)
		out.append(l)
	}
	return out
}

::SoloPaintExitLifts <- function() {
	local out = []
	// (found by their entities, not the map's name: on the official maps only course 5's gel maps have them, and a
	// Workshop map may reuse the instance)
	// The old-style gel elevators have separate triggers to open the door and to register boarding.
	// The door-opening trigger is one-shot, so recover its position from the door if it has been removed.
	foreach (color in ["blue", "orange"]) {
		local close = Entities.FindByName(null, color + "_trigger_close")
		local door = Entities.FindByName(null, (color == "orange" ? "orange" : "") + "exit_lift_doorbottom_movelinear")
		if (close == null || door == null) continue
		local l = SoloExitLiftBounds(close, color, ""), c = l.center, z = l.mins.z + 16.0
		l.floor = Vector(c.x, c.y, z)   // floor_rot trapdoors close at this height
		local open = Entities.FindByName(null, color + "_trigger_door_open"), b = door.GetOrigin()
		local p = open != null ? open.GetOrigin() : b + SoloNorm(SoloFlat(b - c)) * 176.0
		l.entry <- SoloFindFloor(p.x, p.y, z + 32, z - 40)
		if (l.entry == null) l.entry = Vector(p.x, p.y, z)
		out.append(l)
	}
	return out
}

// The gel elevators' close triggers live until the level ends: coop_man_start_transition kills both at once the moment
// both players are in (as trigger_exit_lift elsewhere), then the trapdoors drop the bodies down separate shafts.
// Count them like the exit tubes (no paint map, or none left: 0).
::SoloPaintCloseTriggers <- function() {
	local n = 0
	foreach (color in ["blue", "orange"]) if (Entities.FindByName(null, color + "_trigger_close") != null) n++
	return n
}

::SoloPlayerColor <- function(p) { return p.GetTeam() == 3 ? "blue" : "orange" }

// The hub has two floor hatches. Stand on the matching iris until the map opens both.
::SoloHubHatchCache <- null   // (as SoloExitLiftCache: probed once, killed triggers drop out)
::SoloHubPaintHatches <- function() {
	if (GetMapName() != "mp_coop_lobby_3") return []
	if (::SoloHubHatchCache == null) {
		local all = SoloHubPaintHatchesScan()
		if (!Solo.ready || all.len() == 0) return all
		::SoloHubHatchCache = all
	}
	local out = []
	foreach (l in ::SoloHubHatchCache) if (l.ent.IsValid()) out.append(l)
	return out
}
::SoloHubPaintHatchesScan <- function() {
	local out = []
	local e = null
	while ((e = Entities.FindByName(e, "track5-team_fall")) != null) {
		local l = SoloExitLiftBounds(e, e.GetOrigin().x > 3408 ? "blue" : "orange", "track5-")
		local c = l.center, z = l.mins.z + 4.0
		l.floor = Vector(c.x, c.y, z)
		l.entry <- SoloFindFloor(c.x, c.y + 112, z + 32, z - 40)
		if (l.entry == null) l.entry = l.floor + Vector(0, 112, 0)
		out.append(l)
	}
	return out
}

::SoloInLift <- function(lift, p) {
	local o = p.GetOrigin(), g = 8.0
	if ("entry" in lift) {
		// Use the trigger's interior so the bot does not stop short against the rim.
		return SoloFlat(o - lift.floor).Length() < g && fabs(o.z - lift.floor.z) < 20
	}
	return o.x > lift.mins.x - g && o.x < lift.maxs.x + g && o.y > lift.mins.y - g && o.y < lift.maxs.y + g &&
		o.z > lift.mins.z - 24 && o.z < lift.maxs.z
}

// A ping that lands INSIDE a tube hits its glass, back wall, ceiling or a floor the down-trace can't see,
// so the floor point can end up far away in z. Accept any point in the tube's footprint column.
::SoloInLiftColumn <- function(lift, p) {
	local g = 64.0
	return p.x > lift.mins.x - g && p.x < lift.maxs.x + g && p.y > lift.mins.y - g && p.y < lift.maxs.y + g &&
		p.z > lift.floor.z - 640 && p.z < lift.maxs.z + 256
}

// The bot's tube if `dest` (floor point) or `raw` (where the ping hit) is near any exit tube, else null
::SoloExitLiftFor <- function(dest, raw) {
	local lifts = SoloExitLifts(), best = null, bestD = SOLO_EXIT_NEAR
	foreach (l in SoloPaintExitLifts()) lifts.append(l)
	foreach (l in SoloHubPaintHatches()) lifts.append(l)
	local pts = raw != null ? [raw, dest] : [dest]
	foreach (l in lifts) {
		foreach (p in pts) {
			if ("entry" in l) {
				local d = SoloFlat(p - l.floor).Length()
				if (d < 128 && d < bestD && fabs(p.z - l.floor.z) < 112) { bestD = d; best = l }
				continue
			}
			local d = SoloInLiftColumn(l, p) ? 0.0 : SoloFlat(p - l.floor).Length()
			if (d > 0 && fabs(p.z - l.floor.z) > SOLO_EXIT_NEAR_Z) continue
			if (d < bestD) { bestD = d; best = l }
		}
	}
	if (best == null) return null
	local want = SoloPlayerColor(Solo.bot)
	foreach (l in lifts) if (l.prefix == best.prefix && l.color == want) return l
	return null
}

// Floor points just outside the tube's opening, one per clear direction (fixed for the tube: kept on the lift table)
::SoloExitApproachCands <- function(lift) {
	if ("apprCands" in lift) return lift.apprCands
	local f = lift.floor, out = []
	for (local i = 0; i < 16; i++) {
		local a = i * 3.14159265 / 8.0, dir = Vector(cos(a), sin(a), 0)
		foreach (dist in [72.0, 96.0]) {
			local c = f + dir * dist
			local knee = Vector(0, 0, SOLO_KNEE)
			if (SoloTrace(f + knee, c + knee, SoloIgnore()).hit) continue
			if (SoloTrace(f + Vector(0, 0, 48), c + Vector(0, 0, 48), SoloIgnore()).hit) continue
			local g = SoloFindFloor(c.x, c.y, f.z + 24, f.z - 48)
			if (g == null) continue
			out.append(g)
			break
		}
	}
	lift.apprCands <- out
	return out
}

// Floor point just outside the tube's opening: the clear direction closest to the bot
::SoloExitApproach <- function(lift) {
	local from = Solo.bot.GetOrigin(), best = null, bestD = 999999.0
	foreach (g in SoloExitApproachCands(lift)) {
		local d = (g - from).Length()
		if (d < bestD) { bestD = d; best = g }
	}
	return best
}

// Move command that ends at the exit: walk to the opening, then straight into the tube
::SoloBotGoToLift <- function(lift) {
	SoloExitLift.target = lift
	if (SoloInLift(lift, Solo.bot)) {
		SoloBot.pending = null
		SoloExitLiftTick(Time())
		return
	}
	SoloLog("exit lift target " + lift.ent.GetName() + " floor " + SoloVecStr(lift.floor))
	if ("entry" in lift) {
		SoloBotGoToThen(lift.entry, [{ pos = lift.floor, type = "walk", portal = null, arrive = 6.0 }], function(ok) : (lift) {
			if (SoloExitLift.target != lift || !lift.ent.IsValid()) return
			SoloExitLift.target = null
			SoloHud(SoloInLift(lift, Solo.bot) ? "봇: 엔딩 리프트 탑승" : SoloBriefMsg("lift_no_path", "봇이 엔딩 리프트까지 못 감"), 1.5)
		})
		return
	}
	// the opening's probes cost a tick of their own the first time: the walk (a path search) starts on the next one
	// Only an order given meanwhile calls it off: the walk that was going when this one came in (a follow's walk after the
	// human - report 52: it ran on, so the lift was dropped, the walk ended short and the bot stood 250u from its tube while
	// the human waited in theirs) is replaced as any new order replaces it.
	if (!("apprCands" in lift)) {
		SoloExitApproachCands(lift)
		SoloExitLift.go = lift
		local was = { move = SoloBot.move, search = SoloPath.search, pending = SoloBot.pending }
		SoloLater(0.0, function() : (lift, was) {
			if (SoloExitLift.go != lift) return
			SoloExitLift.go = null
			if (!lift.ent.IsValid()) return
			if ((SoloBot.move != null && SoloBot.move != was.move) || (SoloPath.search != null && SoloPath.search != was.search) ||
				(SoloBot.pending != null && SoloBot.pending != was.pending)) return
			SoloBotGoToLift(lift)
		})
		return
	}
	local done = function(ok) : (lift) {
		if (!lift.ent.IsValid() || Solo.bot.GetMoveParent() != null) return   // the level is ending
		if (SoloInLift(lift, Solo.bot)) { SoloHud("봇: 엔딩 리프트 탑승", 1.5); return }
		SoloHud(SoloBriefMsg("lift_no_path", "봇이 엔딩 리프트까지 못 감"), 1.5)
	}
	local appr = SoloExitApproach(lift)
	if (appr == null) { SoloBotGoToThen(lift.floor, null, null); return }
	SoloBotGoToThen(appr, [{ pos = lift.floor, type = "walk", portal = null }], done)
	SoloHud("봇: 엔딩 리프트로 이동", 1.2)
}

// Once inside its tube the bot stops right there (walking on toward the exact centre made it press against the
// tube wall and jump) and turns to look through the glass at the partner's tube.
::SoloExitLift <- { target = null, lifts = null, liftsT = 0.0, go = null }
::SoloExitLiftTick <- function(t) {
	if (!Solo.ready) return
	// held by a tube / elevator / scripted sequence: nothing may push the bot
	if (Solo.bot.GetMoveParent() != null && SoloBot.move != null) {
		SoloLog("bot is parented (" + Solo.bot.GetMoveParent() + ") - cancel its move")
		SoloPathCancel(); SoloBot.move = null
		return
	}
	if (SoloExitLift.target == null && SoloBot.move != null && SoloBot.move.goal != null) {
		// any walk that ends in the bot's own tube (a ping the exit-lift check did not recognise, a re-plan ...)
		// gets the same treatment - remembered even after the walk ends short of it (the tube is too narrow for
		// the path search, so such a walk stops right at the opening)
		if (SoloExitLift.lifts == null || t > SoloExitLift.liftsT) { SoloExitLift.lifts = SoloExitLifts(); SoloExitLift.liftsT = t + 2.0 }
		local want = SoloPlayerColor(Solo.bot)
		foreach (l in SoloExitLift.lifts) if (l.color == want && l.ent.IsValid() && SoloInLiftColumn(l, SoloBot.move.goal)) { SoloExitLift.target = l; break }
	}
	local lift = SoloExitLift.target
	if (lift == null) return
	if (SoloBot.move == null && SoloPath.search == null && SoloBot.pending == null && SoloBot.doorWait == null &&
		SoloFlat(Solo.bot.GetOrigin() - lift.floor).Length() > 400) { SoloExitLift.target = null; return }
	if (!lift.ent.IsValid()) {   // the tube triggers are killed when the level ends: stop walking right away
		SoloExitLift.target = null
		if (SoloBot.move != null) { SoloLog("exit lift trigger gone (level ending) - stop the bot"); SoloPathCancel(); SoloBot.move = null }
		// a real trigger_exit_lift goes away just at the level end, and so do both gel elevator close triggers together
		// (the hub hatches' triggers are other entities, which the hub may remove earlier)
		if (!("entry" in lift)) SoloLevelEnd("exit lift trigger gone")
		else if (lift.prefix == "" && SoloPaintCloseTriggers() == 0) SoloLevelEnd("gel elevator triggers gone")
		return
	}
	if (!SoloInLift(lift, Solo.bot)) return   // never placed inside: it walks in or it doesn't
	// inside: stop at once - even in the air or already held by the tube (the end-of-level sequence starts the
	// moment both players are in, and a move still pushing the bot then made it rub and jump)
	SoloExitLift.target = null
	SoloPathCancel()
	SoloBot.move = null
	SoloBotBrake()
	// a follow that led the bot here is over: the human is in (or off to) their own tube, and following them on out of
	// this one walked it into the shut glass ("no way to the lift" as the level-end scene began: mp_coop_lobby_3)
	SoloFollowCancel("in its exit lift")
	local other = null
	local lifts = SoloExitLifts()
	if ("entry" in lift) lifts = lift.prefix == "track5-" ? SoloHubPaintHatches() : SoloPaintExitLifts()
	foreach (l in lifts) if (l.prefix == lift.prefix && l.color != lift.color) other = l
	local look = other != null ? other.floor + Vector(0, 0, 56) : Solo.human.EyePosition()
	SoloBotFace(look)
	SoloHud("봇: 엔딩 리프트 탑승", 1.5)
	SoloLog("bot inside exit lift " + lift.ent.GetName() + " - stop, face " + SoloVecStr(look))
}
Solo.tickFns.append(SoloExitLiftTick)

// Stepping into its tube makes the map shut the tube: trigger_exit_lift sets "[prefix]color-branch_door"
// (logic_coop_manager) state A, which plays the station's door-close animation and enables the solid
// "[prefix]color-brush_clip_doors" across the opening. As in the real game the doors open again once the body steps
// toward the glass and so out of the (narrow) trigger. The path search sees only the closed clip, so a move to
// anywhere outside the tube first walks straight at the glass; the moment the body is out of the trigger the map
// disables the clip (same tick), so the move starts right away while the bot keeps its speed - no stop at the glass.
::SOLO_EXIT_DOOR_OPEN_T <- 0.1   // after leaving the trigger: let the map's outputs (clip off) run first
::SOLO_EXIT_STEP_T <- 1.5        // longest walk toward the glass
::SoloExitLeaveDoneT <- 0.0
::SoloExitLeave <- null          // { dest, tail, onDone, lift, target, t0, outT } the move waiting for the doors
::SoloExitLiftLeave <- function(dest, tail, onDone) {
	if (!Solo.ready || Solo.bot.GetMoveParent() != null) return false
	local want = SoloPlayerColor(Solo.bot), lift = null
	foreach (l in SoloExitLifts()) if (l.color == want && l.ent.IsValid() && SoloInLift(l, Solo.bot)) lift = l
	if (lift == null || SoloInLiftColumn(lift, dest)) return false
	if (Time() - ::SoloExitLeaveDoneT < 0.5) return false   // stepped out already (or could not): search from here
	local clip = Entities.FindByName(null, lift.prefix + lift.color + "-brush_clip_doors")
	if (clip == null) return false
	// aim point: 3u short of the clip (its tube-side face is 2u from its origin) - the body is clear of the trigger before it
	local c = clip.GetOrigin(), dir = SoloNorm(SoloFlat(lift.center - c))
	local target = Vector(c.x + dir.x * 19.0, c.y + dir.y * 19.0, Solo.bot.GetOrigin().z)
	::SoloExitLeave = { dest = dest, tail = tail, onDone = onDone, lift = lift, target = target, t0 = Time(), outT = 0.0 }
	SoloLog("bot leaves exit tube " + lift.ent.GetName() + ": step to the glass " + SoloVecStr(target) + ", then go to " + SoloVecStr(dest))
	return true
}
::SoloExitLeaveTick <- function(t) {
	local s = ::SoloExitLeave
	if (s == null || !Solo.ready) return
	if (Solo.bot.GetMoveParent() != null || !s.lift.ent.IsValid()) { ::SoloExitLeave = null; return }   // the level is ending
	local o = Solo.bot.GetOrigin(), d = SoloFlat(s.target - o)
	if (s.outT == 0.0) {
		// out of the trigger = the body's box no longer overlaps it (the trigger fires its OnEndTouch then)
		local l = s.lift, h = 16.0
		local out = o.x + h <= l.mins.x || o.x - h >= l.maxs.x || o.y + h <= l.mins.y || o.y - h >= l.maxs.y
		if (!out && d.Length() > 3.0 && t - s.t0 < SOLO_EXIT_STEP_T) {
			local n = SoloNorm(d)
			SoloBotVel(Vector(n.x * SOLO_WALK_SPEED, n.y * SOLO_WALK_SPEED, 0))
			return
		}
		SoloLog("bot stepped out of " + l.ent.GetName() + (out ? "" : " (not clear of the trigger)") + " at " + SoloVecStr(o))
		s.outT = t
	}
	if (t - s.outT < SOLO_EXIT_DOOR_OPEN_T) {   // keep going at the glass meanwhile (the clip is off)
		local n = SoloNorm(SoloFlat(s.target - s.lift.center))
		SoloBotVel(Vector(n.x * SOLO_WALK_SPEED, n.y * SOLO_WALK_SPEED, 0))
		return
	}
	::SoloExitLeave = null
	::SoloExitLeaveDoneT = t
	SoloBotGoToThen(s.dest, s.tail, s.onDone)
}
Solo.tickFns.append(SoloExitLeaveTick)

::SoloMapPingFloor <- null
::SoloMovePingRawNormal <- null   // the surface normal at the raw ping point, for SoloBotCommandMove's door check
::SoloBotCommandMovePing <- function(ping, raw) {
	SoloFireClearResume()   // (a move order: no shot's walk/resume to keep)
	::SoloMovePingRawNormal = "rawNormal" in ping ? ping.rawNormal : ping.normal
	local dest = SoloPingFloorPoint(ping)
	local floor = SoloMapPingFloor != null ? SoloMapPingFloor(ping, dest) : null
	if (floor != null) {
		SoloLog("move ping " + SoloVecStr(raw) + " resolved to map floor " + SoloVecStr(floor))
		// The map confirmed a floor target. Do not infer a door from the nearby raw hit.
		SoloBotCommandMove(floor, null)
		return
	}
	SoloBotCommandMove(dest, raw)
}

// Entry point for a floor destination: exit-aware SoloBotCommandGoTo
::SoloBotCommandMove <- function(dest, raw) {
	SoloBotDuckRelease()   // a new order: stand up from a crouch-jump right away
	SoloFireClearResume()
	if (SoloBotMoveGate(dest, null)) return   // a floor on the way comes up later (radial.nut)
	::SoloReplanBudget = 1
	SoloBot.ledgeTries <- 0
	SoloBot.doorWait = null
	SoloExitLift.target = null
	SoloExitLift.go = null
	SoloFling.s = null
	SoloUseCancel()
	local lift = null
	SoloLog("move ping raw " + (raw ? SoloVecStr(raw) : "-") + " floor " + SoloVecStr(dest))
	local rawN = SoloMovePingRawNormal
	::SoloMovePingRawNormal = null   // (one ping's: never left for a later order)
	try { lift = SoloExitLiftFor(dest, raw) } catch (e) { SoloLog("exit lift lookup failed: " + e) }
	if (lift != null) { SoloBotGoToLift(lift); return }
	if (raw != null) {   // a ping on a closed door = the floor behind it (wait there until it opens)
		local b = null
		try { b = SoloBehindDoor({ pos = raw, normal = rawN }) } catch (e) { SoloLog("door check failed: " + e) }
		if (b != null) { SoloBotThroughDoor(b); return }
	}
	SoloBotGoTo(dest)
}

// Exit lift ("ending elevator") assist.
// Every standard chamber ends in two assembly-station tubes: trigger_playerteam "[prefix]blue-trigger_exit_lift"
// (Atlas) and "[prefix]orange-trigger_exit_lift" (P-body). The level ends once each player stands in their own.
// A move ping anywhere near those tubes sends the bot into the tube of ITS colour, so no swap is needed.

::SOLO_EXIT_NEAR <- 220.0    // ping within this horizontal distance of a tube counts as "at the exit"
::SOLO_EXIT_NEAR_Z <- 192.0
::SOLO_EXIT_SNAP <- 192.0    // if walking in fails but the bot is this close, place it inside

// [{ ent, color = "blue"|"orange", prefix, center, mins, maxs, floor }]
::SoloExitLifts <- function() {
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
		local o = e.GetOrigin(), mins = o + e.GetBoundingMins(), maxs = o + e.GetBoundingMaxs()
		local c = (mins + maxs) * 0.5
		local f = SoloFindFloor(c.x, c.y, maxs.z, mins.z - 160)
		if (f == null) f = Vector(c.x, c.y, mins.z)
		out.append({ ent = e, color = color, prefix = prefix, center = c, mins = mins, maxs = maxs, floor = f })
	}
	return out
}

::SoloPlayerColor <- function(p) { return p.GetTeam() == 3 ? "blue" : "orange" }

::SoloInLift <- function(lift, p) {
	local o = p.GetOrigin(), g = 8.0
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
	local pts = raw != null ? [raw, dest] : [dest]
	foreach (l in lifts) {
		foreach (p in pts) {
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

// Floor point just outside the tube's opening: the clear direction closest to the bot
::SoloExitApproach <- function(lift) {
	local f = lift.floor, from = Solo.bot.GetOrigin(), best = null, bestD = 999999.0
	for (local i = 0; i < 16; i++) {
		local a = i * 3.14159265 / 8.0, dir = Vector(cos(a), sin(a), 0)
		foreach (dist in [72.0, 96.0]) {
			local c = f + dir * dist
			local knee = Vector(0, 0, SOLO_KNEE)
			if (SoloTrace(f + knee, c + knee, SoloIgnore()).hit) continue
			if (SoloTrace(f + Vector(0, 0, 48), c + Vector(0, 0, 48), SoloIgnore()).hit) continue
			local g = SoloFindFloor(c.x, c.y, f.z + 24, f.z - 48)
			if (g == null) continue
			local d = (g - from).Length()
			if (d < bestD) { bestD = d; best = g }
			break
		}
	}
	return best
}

::SoloBotPlaceInLift <- function(lift) {
	// the end-of-level sequence already holds the bot (and kills the tube triggers): leave it alone
	if (!lift.ent.IsValid() || Solo.bot.GetMoveParent() != null) return
	Solo.bot.SetOrigin(lift.floor + Vector(0, 0, 2))
	Solo.bot.SetVelocity(Vector(0, 0, 0))
	SoloLog("bot placed in exit lift " + lift.ent.GetName())
}

// Move command that ends at the exit: walk to the opening, then straight into the tube
::SoloBotGoToLift <- function(lift) {
	if (SoloInLift(lift, Solo.bot)) { SoloHud("봇: 이미 엔딩 리프트에 있음", 1.2); return }
	SoloLog("exit lift target " + lift.ent.GetName() + " floor " + SoloVecStr(lift.floor))
	local done = function(ok) : (lift) {
		if (!lift.ent.IsValid() || Solo.bot.GetMoveParent() != null) return   // the level is ending
		if (SoloInLift(lift, Solo.bot)) { SoloHud("봇: 엔딩 리프트 탑승", 1.5); return }
		if ((Solo.bot.GetOrigin() - lift.floor).Length() < SOLO_EXIT_SNAP) {
			SoloBotPlaceInLift(lift)
			SoloHud("봇: 엔딩 리프트 탑승 (위치 보정)", 1.5)
			return
		}
		SoloHud("봇이 엔딩 리프트까지 못 감", 1.5)
	}
	SoloExitLift.target = lift
	local appr = SoloExitApproach(lift)
	if (appr == null) { SoloBotGoToThen(lift.floor, null, null); return }
	SoloBotGoToThen(appr, [{ pos = lift.floor, type = "walk", portal = null }], done)
	SoloHud("봇: 엔딩 리프트로 이동", 1.2)
}

// Once inside its tube the bot stops right there (walking on toward the exact centre made it press against the
// tube wall and jump) and turns to look through the glass at the partner's tube.
::SoloExitLift <- { target = null, lifts = null, liftsT = 0.0, slowT = 0.0 }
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
	if (lift == null) { SoloExitLift.slowT = 0.0; return }
	if (SoloFlat(Solo.bot.GetOrigin() - lift.floor).Length() > 400 && SoloBot.move == null) { SoloExitLift.target = null; return }
	if (!lift.ent.IsValid()) {   // the tube triggers are killed when the level ends: stop walking right away
		SoloExitLift.target = null
		if (SoloBot.move != null) { SoloLog("exit lift trigger gone (level ending) - stop the bot"); SoloPathCancel(); SoloBot.move = null }
		return
	}
	local o = Solo.bot.GetOrigin()
	if (!SoloInLift(lift, Solo.bot)) {
		// caught on the tube's frame right at its opening (walks into it and jumps over and over): put it inside
		local near = SoloFlat(o - lift.floor).Length() < 80 && fabs(o.z - lift.floor.z) < 40
		local slow = SoloFlat(Solo.bot.GetVelocity()).Length() < 60
		if (!near || !slow) { SoloExitLift.slowT = 0.0; return }
		if (SoloExitLift.slowT == 0.0) { SoloExitLift.slowT = t; return }
		if (t - SoloExitLift.slowT < 0.8) return
		SoloLog("bot caught at the opening of " + lift.ent.GetName() + " - placing it inside")
		SoloBotPlaceInLift(lift)
	}
	// inside: stop at once - even in the air or already held by the tube (the end-of-level sequence starts the
	// moment both players are in, and a move still pushing the bot then made it rub and jump)
	SoloExitLift.slowT = 0.0
	SoloExitLift.target = null
	SoloPathCancel()
	SoloBot.move = null
	local v = Solo.bot.GetVelocity()
	Solo.bot.SetVelocity(Vector(0, 0, v.z))
	local other = null
	foreach (l in SoloExitLifts()) if (l.prefix == lift.prefix && l.color != lift.color) other = l
	local look = other != null ? other.floor + Vector(0, 0, 56) : Solo.human.EyePosition()
	SoloBotFace(look)
	SoloHud("봇: 엔딩 리프트 탑승", 1.5)
	SoloLog("bot inside exit lift " + lift.ent.GetName() + " - stop, face " + SoloVecStr(look))
}
Solo.tickFns.append(SoloExitLiftTick)

::SoloMapPingFloor <- null
::SoloBotCommandMovePing <- function(ping, raw) {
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
	::SoloReplanBudget = 1
	SoloBot.ledgeTries <- 0
	SoloBot.doorWait = null
	SoloExitLift.target = null
	SoloFling.s = null
	SoloUseCancel()
	local lift = null
	SoloLog("move ping raw " + (raw ? SoloVecStr(raw) : "-") + " floor " + SoloVecStr(dest))
	try { lift = SoloExitLiftFor(dest, raw) } catch (e) { SoloLog("exit lift lookup failed: " + e) }
	if (lift != null) { SoloBotGoToLift(lift); return }
	if (raw != null) {   // a ping on a closed door = the floor behind it (wait there until it opens)
		local b = null
		try { b = SoloBehindDoor({ pos = raw }) } catch (e) { SoloLog("door check failed: " + e) }
		if (b != null) { SoloBotThroughDoor(b); return }
	}
	SoloBotGoTo(dest)
}

// Bot = slot-2 player entity, driven server-side:
//  - movement: native input every tick toward a target (drive.nut: the plugin writes the bot's usercmd)
//  - aim:      "cmd2 setang"
//  - portals:  weapon_portalgun FirePortal1/2 (real surface checks)
// Two independent channels: `move` (walking) and `act` (aim + fire), so the bot can shoot while walking.

::SoloBot <- {
	move = null      // { target, t0, lastCheckT, lastCheckPos, jumped, stuckChecks }
	act = null       // { kind="fire", idx, pos, normal, phase, t }
	pending = null   // deferred GoTo while the bot is parented
	doorWait = null  // { door, dest, until }: waiting at a closed door to re-plan once it opens
	lastFaceT = 0.0
	lookAfterMove = null   // look ping target queued while moving; faced once movement finishes
}

::SOLO_WALK_SPEED <- 175.0
::SOLO_ARRIVE_DIST <- 14.0
::SOLO_JUMP_SPEED <- SOLO_NATIVE_JUMP_SPEED   // what the engine's jump gives (drive.nut)
::SOLO_GRAVITY <- 600.0
::SOLO_PORTAL_HALF_H <- 54.0

// A head turn from anywhere else (an aim, a face-off before a jump) ends the walk's smooth turn (SoloLookTick sends its
// own): it must not turn the head back. A walk still going names its yaw again on its next tick.
::SoloBotCmd <- function(c) {
	if (c.find("setang") == 0) SoloLook.want = null
	SoloServerCmd("cmd2 " + c)
}

::SoloBotStop <- function() {
	SoloPathCancel()
	SoloFireClearResume()
	try { SoloUseCancel() } catch (e) {}
	SoloBot.pending = null
	::SoloBotTransit = null
	SoloBot.doorWait = null
	SoloBot.panelWait <- null
	SoloBot.lookAfterMove = null
	if ("SoloFling" in getroottable()) SoloFling.s = null
	if ("SoloExitLift" in getroottable()) SoloExitLift.target = null
	SoloBot.move = null
	SoloBot.act = null
	::SoloDieLeap = null
	::SoloHoleReq = null
	::SoloFireSpotReq = null
	SoloBotDuckRelease()
	SoloBotBrake()
}

::SoloBotFace <- function(pos) {
	local a = SoloVecAng(pos - Solo.bot.EyePosition())
	SoloBotCmd(format("setang %.2f %.2f 0", a[0], a[1]))
}

// Does a shot from the eye land on the target surface itself? The line is traced on past the target point
// (SOLO_SHOT_PAST) and must stop right there: near the point, in the target's plane, on a face turned the same way.
// A line only traced up to a point 1.5u off the face (mp_coop_laser_2: a spot 2u behind the plane of a wall's face) was
// "clear" while the real shot slid past the face onto the wall behind it; an angle limit put in for that also refused
// plain shots (mp_coop_infinifling_train: a ceiling 700u off, seen at 4 degrees, that the shot meets dead on).
::SOLO_SHOT_PAST <- 32.0
::SoloShotPast <- function(eye, target) { return target + SoloNorm(target - eye) * SOLO_SHOT_PAST }
// hitN null: not known (the script's own trace) - the point and the plane alone decide
::SoloShotLands <- function(hit, hitN, target, normal) {
	local d = hit - target
	if (d.Length() > 24) return false
	if (fabs(d.x * normal.x + d.y * normal.y + d.z * normal.z) > 4) return false
	return hitN == null || hitN.x * normal.x + hitN.y * normal.y + hitN.z * normal.z >= 0.9
}
// where a shot along `dir` from `eye` meets the target's surface plane: its distance from the target (999 = never meets it)
::SoloFireAimOff <- function(eye, dir, pos, normal) {
	local den = dir.x * normal.x + dir.y * normal.y + dir.z * normal.z
	if (den > -0.02) return 999.0
	local d = pos - eye, s = (d.x * normal.x + d.y * normal.y + d.z * normal.z) / den
	return (eye + dir * s - pos).Length()
}

// True while a move has the bot in the middle of a jump: off the ground (a leap, a drop, a jump - not riding a funnel or
// something that carries it), or the jump key just went in and it has not left the ground yet. A new plan now drops
// the move and with it the air steering onto the landing (report 73: a follow leg planned in the tick the leap over the
// goo jumped - the new move started 0.15 s later in mid-air without the run's speed, and the bot fell into the goo).
::SoloBotMidJump <- function() {
	local m = SoloBot.move, b = Solo.bot
	if (m == null || b == null || !b.IsValid()) return false
	if (b.GetMoveParent() != null || SoloFunnelInside(b) != null) return false
	if (!SoloOnGround(b)) return true
	local t = Time()
	if (("leapJumpT" in m) && m.leapJumpT != null && t - m.leapJumpT < 0.3) return true
	if (("jumpT" in m) && t - m.jumpT < 0.3) return true
	return false
}

// True while any bot movement (or movement wait/search) is in progress.
::SoloBotMoving <- function() {
	if (SoloBot.move != null || SoloPath.search != null || SoloBot.pending != null || SoloBot.doorWait != null) return true
	if (("panelWait" in SoloBot) && SoloBot.panelWait != null) return true
	if (("SoloFling" in getroottable()) && SoloFling.s != null) return true
	if (::SoloBotFlung != 0.0) return true
	if (SoloUse.wait != null || SoloUse.chase != null) return true
	return false
}

// Fire portal idx (0/1) at a ping. Returns immediately; result is reported via HUD.
::SoloBotFire <- function(idx, ping) {
	local bot = Solo.bot, gun = SoloGunOf(bot)
	if (gun == null) { SoloHud(SoloBriefMsg("no_gun", "봇이 포탈건을 가지고 있지 않음"), 1.5); return }
	// a newer shot order drops the walk an older one is still on (mp_coop_paint_crazy_box: the second ping landed from
	// where the bot stood, then the first one's walk went on, wandered off over the gel and gave up "hidden")
	// ...but an order for the other portal is not dropped: it is shot after this one, from wherever the bot is then
	// (mp_coop_catapult_wall_intro: the first portal's target hidden, the second pinged half a second later while
	// the bot walked to a spot for the first - the second was shot and the first never was)
	local old = null
	if (::SoloHoleReq != null && ::SoloHoleReq.ping != ping) { old = { idx = ::SoloHoleReq.idx, ping = ::SoloHoleReq.ping }; ::SoloHoleReq = null }
	if (::SoloFireSpotReq != null && ::SoloFireSpotReq.ping != ping) { old = { idx = ::SoloFireSpotReq.idx, ping = ::SoloFireSpotReq.ping }; ::SoloFireSpotReq = null }
	if (::SoloFireWalkPing != null && ::SoloFireWalkPing != ping) {
		old = { idx = ::SoloFireWalkIdx, ping = ::SoloFireWalkPing }
		::SoloFireWalkPing = null
		SoloLog("fire: a new shot order - dropping the walk to shoot the previous one from")
		SoloPathCancel()
		SoloBot.move = null
		SoloBot.pending = null
	}
	if (::SoloFireDeferred != null && ::SoloFireDeferred.idx == idx && ::SoloFireDeferred.ping != ping) ::SoloFireDeferred = null   // (a newer order for that portal)
	if (old != null && old.idx != idx && old.idx != null) {
		::SoloFireDeferred = old
		SoloLog("fire: the previous order (portal #" + old.idx + ") is shot after this one")
	}
	// line of sight from the bot's eye to the target point: the engine's own portal-shot trace when the plugin has it
	// (asked once per spot; the answer comes back a frame later in SoloShotTraceDone), else the script's estimate
	local eye = bot.EyePosition(), tpos = ping.pos
	// the human saw the target through a small opening: aim through that opening (SoloThroughAim)
	if ("through" in ping && ping.through.len() > 0) {
		local ta = SoloThroughAim(ping, eye)
		if (ta == null && "throughAim" in ping) ta = ping.throughAim
		if (ta != null) tpos = ta
	}
	local aimAt = tpos + ping.normal * 1.5, past = SoloShotPast(eye, tpos)
	if (::SoloShotEngine != false && !("engineChecked" in ping)) {
		local req = { idx = idx, ping = ping, aimAt = aimAt, target = tpos, eye = eye, t = Time() }
		SoloShotAsk(req, bot.entindex(), eye, past, 0)
		SoloLater(0.6, function() : (idx, ping, req) {
			if (!SoloShotPendingIs(req)) return
			SoloShotDrop(req)
			SoloLog("shot line: no answer from the plugin - estimating this shot")
			ping.engineChecked <- true
			SoloBotFire(idx, ping)
		})
		return
	}
	local hidden
	if ("engineClear" in ping) hidden = !ping.engineClear
	else {
		local tr = SoloShotTrace(eye, past, bot)
		hidden = !tr.hit || !SoloShotLands(tr.pos, null, tpos, ping.normal)
		if (hidden) SoloLog("fire: a shot at " + SoloVecStr(tpos) + " would not land there (" + (tr.hit ? "stops at " + SoloVecStr(tr.pos) : "meets nothing") + ")")
		else {
			local fz = SoloFizzOnShot(eye, aimAt, null)
			if (fz != null) { hidden = true; SoloLog("fire: the shot would fizzle in fizzler " + fz.GetModelName() + " on the way") }
		}
	}
	if (hidden) {
		// not from here: walk to a spot that sees it, then shoot (mp_coop_tbeam_drill: the floor in a pit under a funnel,
		// seen by the human, hidden from the bot by the pit's rim)
		local tries = "fireFromTries" in ping ? ping.fireFromTries : 0
		if (tries < 2) {
			ping.fireFromTries <- tries + 1
			SoloFireKeepMove(ping)
			if (::SoloShotEngine == true) { SoloFireSpotNative(idx, ping, aimAt, Solo.bot.GetOrigin()); return }
			local spot = SoloFireSpot(aimAt, null)
			if (spot != null) { SoloFireGo(idx, ping, spot, null); return }
		}
		SoloHud(SoloBriefMsg("not_visible", "봇 위치에서 그 지점이 안 보임"), 1.5)
		SoloFireResume(ping)
		return
	}
	if (tpos != ping.pos) SoloLog("fire: aiming through the opening at " + SoloVecStr(tpos) + " (" + format("%.0f", (tpos - ping.pos).Length()) + "u off the ping)")
	SoloBotFace(tpos)
	SoloBot.act = { kind = "fire", idx = idx, pos = tpos, normal = ping.normal, phase = "aim", t = Time() + 0.12, firedAt = 0.0, ping = ping }
}

// the plugin's answer to solo_shottrace: where a portal shot from the bot's eye would stop, and that surface
::SoloShotEngine <- null   // null untried, true answering, false not available
::SoloShotReq <- null      // a trace asked and not answered yet (any of SoloShotReqs), for "is one pending" checks
::SoloShotReqs <- {}       // shot id -> request: every engine trace asked and not answered yet
::SoloShotNextId <- 0
// Ask the plugin's engine trace (mask 0: the portal-shot mask). The answer names the request's id, so traces asked in
// the same frame (a bot shot, a move ping's floor, a laser part) each get their own answer.
::SoloShotAsk <- function(req, ent, from, to, mask) {
	::SoloShotNextId++
	req.shotId <- ::SoloShotNextId
	::SoloShotReqs[req.shotId] <- req
	::SoloShotReq = req
	SoloServerCmd(format("cmd1 solo_shottrace %d %.2f %.2f %.2f %.2f %.2f %.2f %d %d", ent, from.x, from.y, from.z,
		to.x, to.y, to.z, mask, req.shotId))
}
::SoloShotPendingIs <- function(req) {
	return "shotId" in req && req.shotId in ::SoloShotReqs
}
::SoloShotDrop <- function(req) {
	if ("shotId" in req && req.shotId in ::SoloShotReqs) delete ::SoloShotReqs[req.shotId]
	::SoloShotReq = null
	foreach (k, v in ::SoloShotReqs) { ::SoloShotReq = v; break }
}
::SoloHoleReq <- null
::SoloFireSpotReq <- null
::SoloFireSpotId <- 0
// the engine trace (from the eye to past the target) stopped on the target surface, and it takes portals
::SoloShotEngineClear <- function(frac, hit, hitN, target, normal, contents, flags) {
	if ((flags & 0x20) != 0 || (contents & 0x2) != 0) return false   // SURF_NOPORTAL, CONTENTS_WINDOW
	return frac < 0.999 && SoloShotLands(hit, hitN, target, normal)
}
::SoloShotTraceDone <- function(ok, frac, x, y, z, nx, ny, nz, contents, flags, surface, ...) {
	local r = ::SoloShotReq
	if (vargc > 0) {   // (the id SoloShotAsk sent; a request that timed out meanwhile is gone)
		if (!(vargv[0] in ::SoloShotReqs)) return
		r = ::SoloShotReqs[vargv[0]]
	}
	if (r == null) return
	SoloShotDrop(r)
	if ("kind" in r && r.kind == "spot") {   // a candidate spot to shoot from (SoloFireSpotEngine)
		r.cb(ok && SoloShotEngineClear(frac, Vector(x, y, z), Vector(nx, ny, nz), r.target, r.normal, contents, flags) && SoloFizzOnShot(r.eye, r.aimAt, null) == null)
		return
	}
	if ("kind" in r && r.kind == "laser") {   // a laser beam's part out of a portal (use.nut SoloLaserExtend)
		r.cb(ok != 0, Vector(x, y, z))
		return
	}
	if ("kind" in r && r.kind == "floor") {   // a move ping's nearest floor on the ray (radial.nut)
		SoloPingBodyFloorDone(r, ok, frac, Vector(x, y, z), nz, contents, surface)
		return
	}
	if (!ok) {
		::SoloShotEngine = false
		SoloLog("shot line: plugin trace failed - script estimate from now on")
		r.ping.engineChecked <- true
		SoloBotFire(r.idx, r.ping)
		return
	}
	if (::SoloShotEngine != true) SoloLog("shot line: using the engine's portal-shot trace")
	::SoloShotEngine = true
	local hit = Vector(x, y, z), clear = SoloShotEngineClear(frac, hit, Vector(nx, ny, nz), r.target, r.ping.normal, contents, flags)
	// a fizzler on the way (a trigger: the trace goes through it) - the shot would fizzle there; no opening helps
	local fz = clear ? SoloFizzOnShot(r.eye, r.aimAt, null) : null
	if (fz != null) {
		SoloLog("shot line: clear to " + SoloVecStr(r.aimAt) + " but fizzler " + fz.GetModelName() + " is on the way - the shot would fizzle")
		r.ping.engineChecked <- true
		r.ping.engineClear <- false
		SoloBotFire(r.idx, r.ping)
		return
	}
	// no-portal surface: SURF_NOPORTAL (0x20); glass: CONTENTS_WINDOW (0x2)
	// (stopped short of the target: something on the way; else it went past or onto another face there)
	local short = frac >= 0.999 ? false : (hit - r.eye).Length() < (r.target - r.eye).Length() - 24
	SoloLog(format("shot line: %s - hit %s (%.0fu off the target%s) normal %s surface %s flags 0x%X contents 0x%X%s%s", clear ? "lands" : "MISSES",
		SoloVecStr(hit), (hit - r.target).Length(), short ? ", short of it" : "", SoloVecStr(Vector(nx, ny, nz)), surface, flags, contents,
		(flags & 0x20) ? " no-portal" : "", (contents & 0x2) ? " glass" : ""))
	// blocked on the way: if the human's own line passes an opening in what blocked us, ask the plugin to find
	// that opening with MASK_SHOT_PORTAL (VScript TraceLine hits MONSTERCLIP across glass walls, hiding the hole)
	if (!clear && short && !("through" in r.ping)) {
		if (SoloThroughStart(r.idx, r.ping, hit, Vector(nx, ny, nz))) return
	}
	r.ping.engineChecked <- true
	r.ping.engineClear <- clear
	SoloBotFire(r.idx, r.ping)
}

// The line of a portal shot: like SoloTrace, but low thin things on the way - railings, fences - are shot through
// (mp_coop_tbeam_drill: the railing along the walkway, 30u up, "hid" a target in plain view). Something hit is taken
// for a railing when it is low - the line just 24u above the hit point crosses that spot freely (glass panels are
// taller) - and thin - 10u further along the line we are out of it again (the top edge of a wall or a step is low
// there too, but thick); the trace goes on from just past it (each pass at least 10u further, so a cap of 8 only
// guards against odd geometry).
::SoloShotTrace <- function(from, to, ignore) {
	local dir = SoloNorm(to - from), start = from
	for (local k = 0; k < 8; k++) {
		local tr = SoloTrace(start, to, ignore)
		if (!tr.hit || (tr.pos - to).Length() <= 32) return tr
		local h = tr.pos, up = Vector(0, 0, 24)
		local blocked = { frac = (h - from).Length() / (to - from).Length(), pos = h, hit = true }
		if (SoloTrace(h - dir * 6 + up, h + dir * 14 + up, ignore).hit) return blocked   // tall: a wall, glass
		local back = SoloTrace(h + dir * 10, h - dir * 2, ignore)
		if (back.hit && back.frac < 0.05) return blocked   // still inside it 10u on: thick (a wall's top, a step)
		start = h + dir * 10
	}
	return { frac = 1.0, pos = to, hit = false }
}

// A shot fired on the way goes on with the move; one that has to walk to another spot first (the target hidden from
// here) took the move over - remember the move it interrupted, and pick it up again once the shot(s) are done (or given up).
// Kept as bot-wide state rather than on a single ping so a second portal ping arriving during the shot's aim/verify/trace
// window does not drop the interrupted move.
::SoloFireResumeMove <- null
// where that move was going and whether the rest of it crosses a fizzler (it takes the bot's portals anyway then)
::SoloFireResumeGoal <- null
::SoloFireResumeFizz <- false
::SoloFireClearResume <- function() {
	::SoloFireWalkPing <- null
	::SoloFireResumeMove <- null
	::SoloFireResumeGoal <- null
	::SoloFireResumeFizz <- false
	::SoloFireDeferred <- null
}
// { idx, ping }: an order for the other portal put off by a newer shot order (SoloBotFire); shot once that one is done
::SoloFireDeferred <- null
::SoloFireWalkIdx <- null   // the portal slot SoloFireWalkPing's walk is for
::SoloFireShotBusy <- function() {
	if (SoloBot.act != null || ::SoloFireWalkPing != null || ::SoloHoleReq != null || ::SoloFireSpotReq != null) return true
	foreach (k, r in ::SoloShotReqs) if (!("kind" in r) || r.kind == "spot") return true
	return false
}
::SoloFireKeepMove <- function(ping) {
	if (::SoloFireResumeMove != null || ::SoloFireWalkPing != null) return   // (the first one only: later ones are the walk to the spot itself)
	local m = SoloBot.move, p = SoloBot.pending, s = SoloPath.search, fn = null
	if (m != null && "retry" in m) fn = m.retry
	else if (m != null && "goal" in m && m.onDone == null) { local g = m.goal; fn = function() : (g) { SoloBotGoTo(g) } }
	else if (p != null) fn = function() : (p) { SoloBotGoToThen(p.dest, p.tail, p.onDone) }
	else if (s != null && "retry" in s) fn = s.retry
	::SoloFireResumeMove = fn
	::SoloFireResumeGoal = null
	::SoloFireResumeFizz = false
	if (fn != null && m != null && "goal" in m && "path" in m && m.path.len() > m.k) {
		::SoloFireResumeGoal = m.goal
		::SoloFireResumeFizz = SoloFizzOnPath(SoloBotFloor(), m.path.slice(m.k)) != null
	}
	if (fn != null) SoloLog("fire: the walk to a spot to shoot from interrupts a move - it goes on after the shot" +
		(::SoloFireResumeFizz ? " (that move crosses a fizzler)" : ""))
}
::SoloFireResume <- function(ping) {
	if (::SoloFireDeferred != null && !SoloFireShotBusy()) {
		local d = ::SoloFireDeferred
		::SoloFireDeferred = null
		foreach (k in ["fireFromTries", "missRetry", "engineChecked", "engineClear", "fireUnreach", "fireUnreachAt"]) if (k in d.ping) delete d.ping[k]
		SoloLog("fire: now the put-off order for portal #" + d.idx)
		SoloBotFire(d.idx, d.ping)   // (its end comes back here: then the interrupted move goes on)
		return
	}
	if (::SoloFireResumeMove == null) return
	if (SoloFireShotBusy()) return   // another shot order is still in flight - keep the move until it finishes
	local fn = ::SoloFireResumeMove
	::SoloFireResumeMove = null
	::SoloFireResumeGoal = null
	::SoloFireResumeFizz = false
	if (SoloBot.move != null || SoloBot.pending != null || SoloPath.search != null) return   // a newer move took over meanwhile
	SoloLog("fire: shot done - going on with the interrupted move")
	::SoloReplanBudget = 1
	fn()
}

// A floor spot near the bot from which its eye sees `aimAt` (rings around the target, nearest to the bot wins)
// walk to `spot`, then shoot again (checked anew from there)
::SoloFireGo <- function(idx, ping, spot, onUnreachable) { SoloFireGoVia(idx, ping, spot, [], onUnreachable) }
// (tail: waypoints after `spot` - a last precise step over a ledge's edge, SoloFireLedgeSpots)
::SoloFireGoVia <- function(idx, ping, spot, tail, onUnreachable) {
	if ("engineChecked" in ping) delete ping.engineChecked
	if ("engineClear" in ping) delete ping.engineClear
	local dest = tail.len() > 0 ? tail[tail.len() - 1].pos : spot
	SoloLog("fire: walking to " + SoloVecStr(dest) + " to shoot from there")
	// a few steps aside need no word - the walk shows it; only a long walk or one to another level is said.
	// Said once the way there is found (SoloBotGoToThen's finish), not now: report 24, mp_coop_tbeam_end - it said it
	// would move and shoot, then found all three spots behind the light bridge out of reach and gave up, twice
	local from = SoloBotFloor()
	local say = SoloFlat(dest - from).Length() > SOLO_FIRE_RELOCATE_SAY_DIST || fabs(dest.z - from.z) > SOLO_FIRE_RELOCATE_SAY_RISE
	SoloHud("봇: 쏠 수 있는 자리로 이동", 1.2)
	::SoloReplanBudget = 1
	::SoloFireWalkPing = ping
	::SoloFireWalkIdx = idx
	::SoloFireWalkSay = say ? { ping = ping, dest = spot } : null
	// the bot has its other portal open: a way through a fizzler would take that one away - such a spot counts as out of reach
	::SoloFireWalkGuard = SoloBotKeepsPortal(idx) ? { ping = ping, dest = spot } : null
	SoloBotGoToThen(spot, tail, function(ok) : (idx, ping, onUnreachable) {
		if (::SoloFireWalkPing != ping) return   // (a newer shot order took over)
		::SoloFireWalkPing = null
		if (ok) SoloBotFire(idx, ping)
		else if (onUnreachable != null) onUnreachable()
		else { SoloHud(SoloBriefMsg("no_fire_spot", "봇이 쏠 자리까지 못 감"), 1.5); SoloFireResume(ping) }
	})
}
::SOLO_FIRE_RELOCATE_SAY_DIST <- 200.0  // a walk to a spot to shoot from is said only past this far (flat)...
::SOLO_FIRE_RELOCATE_SAY_RISE <- 64.0   // ...or this much up or down
::SoloFireWalkPing <- null   // the ping whose walk to a spot to shoot from is under way
::SoloFireWalkGuard <- null  // { ping, dest }: that walk must not cross a fizzler (SoloFireGoVia)
::SoloFireWalkSay <- null    // { ping, dest }: say fire_relocate once the way to that spot is found (SoloFireGoVia)
// a spot this close to one already found out of reach is taken to be in the same closed-off place and skipped without a
// search (report 24: the three nearest spots, all behind the light bridge within 130u of each other, used up every try)
::SOLO_FIRE_UNREACH_NEAR <- 160.0
::SoloFireNearUnreach <- function(ping, pos) {
	if (!("fireUnreachAt" in ping)) return false
	foreach (u in ping.fireUnreachAt) if (SoloFlat(pos - u).Length() < SOLO_FIRE_UNREACH_NEAR && fabs(pos.z - u.z) < 64) return true
	return false
}
::SoloFireMarkUnreach <- function(ping, pos) {
	ping.fireUnreach <- ("fireUnreach" in ping ? ping.fireUnreach : 0) + 1
	if (!("fireUnreachAt" in ping)) ping.fireUnreachAt <- []
	ping.fireUnreachAt.append(pos)
}
// floor spots around the target (rings out to 700u, own level +-200), nearest to the bot first - not checked for sight
::SoloFireSpots <- function(aimAt, awayFrom) {
	local from = SoloBotFloor(), out = [], cs = []
	foreach (r in [64.0, 128.0, 192.0, 256.0, 352.0, 448.0, 576.0, 700.0])
		for (local i = 0; i < 16; i++) { local a = i * PI / 8.0; cs.append(aimAt + Vector(cos(a) * r, sin(a) * r, 0)) }
	// near the bot too: the rings round the target are 200u+ apart far out, and a few steps forward (to a ledge's
	// edge) were missing - it walked 380u away instead (mp_coop_tbeam_catch_grind_1)
	foreach (r in [48.0, 96.0, 160.0, 240.0])
		for (local i = 0; i < 16; i++) { local a = i * PI / 8.0; cs.append(from + Vector(cos(a) * r, sin(a) * r, 0)) }
	local d = SoloFlat(aimAt - from), dl = d.Length()
	if (dl > 1) { d = d * (1.0 / dl); for (local s = 32.0; s < dl && s <= 700; s += 32.0) cs.append(from + d * s) }
	local hp = Solo.human.GetOrigin()
	foreach (c in cs) {
		local F = SoloFindFloor(c.x, c.y, from.z + 200, from.z - 200)
		// (the probe's top inside the solid over a low ceiling: from just over the bot's head instead, as the plugin does)
		if (F == null) F = SoloFindFloor(c.x, c.y, from.z + 64, from.z - 200)
		if (F == null || SoloInHazard(F)) continue
		if (awayFrom != null && SoloFlat(F - awayFrom).Length() < 64) continue
		if (SoloFlat(F - hp).Length() < 36 && fabs(F.z - hp.z) < 64) continue   // (the human stands there)
		if (SoloCubeBlocks(F)) continue   // (a cube lies there: the bot climbed it and twitched on top, mp_coop_fan)
		out.append({ pos = F, cost = (F - from).Length() + fabs(F.z - from.z) })
	}
	foreach (L in SoloFireLedgeSpots(aimAt, from)) {
		if (awayFrom != null && SoloFlat(L.pos - awayFrom).Length() < 64) continue
		if (SoloCubeBlocks(L.pos)) continue
		out.append(L)
	}
	out.sort(function(x, y) { return x.cost < y.cost ? -1 : (x.cost > y.cost ? 1 : 0) })   // (no <=> in this Squirrel)
	if (out.len() > 24) out.resize(24)
	return out
}
// A target far down below a ledge with no railing (mp_coop_paint_crazy_box: the floor 640u under the broken upper
// walkway, a few dozen units out from its edge): the line from the eye down to it clears the floor only from right at
// the edge - from 13u back it hit the walkway at the bot's own feet. The spots above came from a 32-48u grid whose
// points just short of the edge were never tried, and those just past it have no floor under the body's centre, so the
// bot gave up on a shot the human made from the edge. Find the edge itself: walk out from the target along 16
// directions at the bot's level to the first floor (well above the target), close in on where it starts, and stand
// with the body's centre SOLO_LEDGE_OVERHANG past it - the hull (16u to each side) still stands on the floor, as a
// player at an edge does. Walked to via the floor point at the edge, then one precise step out.
::SOLO_LEDGE_OVERHANG <- 8.0
::SoloFireLedgeSpots <- function(aimAt, from) {
	local out = []
	if (from.z < aimAt.z + 64) return out   // (not below us)
	local hp = Solo.human.GetOrigin()
	local floorAt = function(p) : (aimAt, from) {
		local F = SoloFindFloor(p.x, p.y, from.z + 200, from.z - 200)
		return (F != null && F.z > aimAt.z + 64) ? F : null
	}
	for (local i = 0; i < 16; i++) {
		local a = i * PI / 8.0, dir = Vector(cos(a), sin(a), 0)
		local miss = 0.0, hit = null, hs = 0.0
		for (local s = 16.0; s <= 320.0; s += 16.0) {
			local F = floorAt(aimAt + dir * s)
			if (F != null) { hit = F; hs = s; break }
			miss = s
		}
		if (hit == null || miss == 0.0) continue   // (no floor that way, or floor right over the target)
		for (local k = 0; k < 3; k++) {   // to 2u
			local mid = (miss + hs) * 0.5, F = floorAt(aimAt + dir * mid)
			if (F != null && fabs(F.z - hit.z) < 8) { hit = F; hs = mid } else miss = mid
		}
		if (SoloInHazard(hit)) continue
		local over = hit - dir * SOLO_LEDGE_OVERHANG
		if (SoloFlat(over - hp).Length() < 36 && fabs(over.z - hp.z) < 64) continue   // (the human stands there)
		if (SoloTrace(hit + Vector(0, 0, 36), over + Vector(0, 0, 36), SoloIgnore()).hit) continue
		out.append({ pos = over, walk = hit, cost = (hit - from).Length() + fabs(hit.z - from.z) })
	}
	SoloLog("fire: " + out.len() + " ledge edges over the target to shoot down from")
	return out
}
// Walk through pre-verified clear spots returned by the plugin (solo_firespots), filtering only live hazards/cubes.
::SoloFireTrySpots <- function(idx, ping, spots, i, aimAt) {
	local fz = SoloFizzActive(), eyeH = Solo.bot.EyePosition().z - Solo.bot.GetOrigin().z
	while (i < spots.len()) {
		local s = spots[i]
		if (SoloInHazard(s.pos) || SoloCubeBlocks(s.pos) || ("walk" in s && SoloInHazard(s.walk))) { i++; continue }
		// (an older plugin does not know the fizzlers: a shot from there would fizzle on the way)
		if (fz.len() > 0 && SoloFizzOnShot(s.pos + Vector(0, 0, eyeH), aimAt, fz) != null) { i++; continue }
		if (SoloFireNearUnreach(ping, s.pos)) { SoloLog("fire: " + SoloVecStr(s.pos) + " is next to a spot out of reach - skipped"); i++; continue }
		local unreach = function() : (idx, ping, spots, i, aimAt, s) {
			SoloFireMarkUnreach(ping, s.pos)
			if (ping.fireUnreach < SOLO_FIRE_UNREACH_MAX) { SoloFireTrySpots(idx, ping, spots, i + 1, aimAt); return }
			SoloLog("fire: " + ping.fireUnreach + " spots that see the target are out of reach - giving up")
			SoloHud(SoloBriefMsg("no_fire_spot", "봇이 쏠 자리까지 못 감"), 1.5)
			SoloFireResume(ping)
		}
		if ("walk" in s) SoloFireGoVia(idx, ping, s.walk, [{ pos = s.pos, type = "walk", portal = null, arrive = 3.0 }], unreach)
		else SoloFireGo(idx, ping, s.pos, unreach)
		return
	}
	SoloLog("fire: no clear spot found")
	SoloHud(SoloBriefMsg("no_fire_spot", "봇이 쏠 수 있는 자리를 못 찾음"), 1.5)
	SoloFireResume(ping)
}

// Single-frame native search for shooting spots (floor sampling, ledge edges, through-aim, and SOLO_MASK_SHOT_PORTAL
// sight checks all run in the plugin). Falls back to script spot generation + per-spot trace on timeout or mapFaces.
::SoloFireSpotScriptFallback <- function(idx, ping, aimAt, awayFrom) {
	if ("through" in ping && ping.through.len() > 0) {
		local tl = SoloFireSpotsThrough(ping, awayFrom)
		if (tl.len() > 0) { SoloFireSpotEngine(idx, ping, aimAt, tl, 0); return }
	}
	SoloFireSpotEngine(idx, ping, aimAt, SoloFireSpots(aimAt, awayFrom), 0)
}
::SoloFireSpotNative <- function(idx, ping, aimAt, awayFrom) {
	local id = ++::SoloFireSpotId
	local req = { id = id, idx = idx, ping = ping, aimAt = aimAt, awayFrom = awayFrom, t = Time() }
	::SoloFireSpotReq = req
	local from = SoloBotFloor(), eyeH = Solo.bot.EyePosition().z - Solo.bot.GetOrigin().z
	local hp = Solo.human.GetOrigin()
	local hasAway = awayFrom != null ? 1 : 0
	local aw = awayFrom != null ? awayFrom : Vector(0, 0, 0)
	SoloFizzSend(idx)
	if ("through" in ping && ping.through.len() > 0 && "throughN" in ping && "eye" in ping) {
		local he = ping.eye, p = ping.pos, pn = ping.normal, hl = ping.through[0], tn = ping.throughN
		SoloServerCmd(format("cmd1 solo_firespots %d 1 %d %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.3f %.3f %.3f %.1f %.1f %.1f %.3f %.3f %.3f %.1f %d %.1f %.1f %.1f",
			id, Solo.bot.entindex(), from.x, from.y, from.z, eyeH, hp.x, hp.y, hp.z,
			he.x, he.y, he.z, p.x, p.y, p.z, pn.x, pn.y, pn.z, hl.x, hl.y, hl.z, tn.x, tn.y, tn.z,
			SOLO_THROUGH_SLACK, hasAway, aw.x, aw.y, aw.z))
	} else {
		// (the surface normal last: the plugin checks that a shot from the spot lands on that surface)
		local pn = ping.normal
		SoloServerCmd(format("cmd1 solo_firespots %d 0 %d %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %.1f %d %.1f %.1f %.1f %.3f %.3f %.3f",
			id, Solo.bot.entindex(), from.x, from.y, from.z, eyeH, hp.x, hp.y, hp.z,
			aimAt.x, aimAt.y, aimAt.z, hasAway, aw.x, aw.y, aw.z, pn.x, pn.y, pn.z))
	}
	SoloLater(0.6, function() : (req) {
		if (::SoloFireSpotReq != req) return
		::SoloFireSpotReq = null
		SoloLog("fire: no firespots answer from plugin - falling back to script spot search")
		SoloFireSpotScriptFallback(req.idx, req.ping, req.aimAt, req.awayFrom)
	})
}
::SoloFireSpotsDone <- function(id, mode, checked, rawSpots) {
	local req = ::SoloFireSpotReq
	if (req == null || req.id != id) return
	::SoloFireSpotReq = null
	if (mode == 0 && "through" in req.ping) {
		req.ping.through = []
		if ("throughAim" in req.ping) delete req.ping.throughAim
	}
	local spots = []
	foreach (r in rawSpots) {
		if (r.len() >= 6) spots.append({ pos = Vector(r[0], r[1], r[2]), walk = Vector(r[3], r[4], r[5]) })
		else if (r.len() >= 3) spots.append({ pos = Vector(r[0], r[1], r[2]) })
	}
	SoloLog(format("fire: native found %d clear spot(s) (mode %d, %d checked)", spots.len(), mode, checked))
	if (spots.len() == 0 && ("SoloEntFloor" in getroottable()) && SoloEntFloor.mapFaces.len() > 0) {
		SoloFireSpotScriptFallback(req.idx, req.ping, req.aimAt, req.awayFrom)
		return
	}
	SoloFireTrySpots(req.idx, req.ping, spots, 0, req.aimAt)
}

// ask the engine about each spot in turn (one per answer); the first that sees the target wins
::SOLO_FIRE_UNREACH_MAX <- 3
::SoloFireSpotEngine <- function(idx, ping, aimAt, list, i) {
	if (i >= list.len()) { SoloLog("fire: no spot among " + list.len() + " sees the target"); SoloHud(SoloBriefMsg("no_fire_spot", "봇이 쏠 수 있는 자리를 못 찾음"), 1.5); SoloFireResume(ping); return }
	if (SoloFireNearUnreach(ping, list[i].pos)) { SoloLog("fire: " + SoloVecStr(list[i].pos) + " is next to a spot out of reach - skipped"); SoloFireSpotEngine(idx, ping, aimAt, list, i + 1); return }
	local e = list[i].pos + Vector(0, 0, Solo.bot.EyePosition().z - Solo.bot.GetOrigin().z)
	local aim = "aim" in list[i] ? list[i].aim : aimAt   // (spots from SoloFireSpotsThrough carry their own aim)
	local target = aim - ping.normal * 1.5, past = SoloShotPast(e, target)
	local spotReq = { kind = "spot", aimAt = aim, target = target, normal = ping.normal, eye = e, t = Time(), cb = function(clear) : (idx, ping, aimAt, list, i) {
		local next = function() : (idx, ping, aimAt, list, i) { SoloFireSpotEngine(idx, ping, aimAt, list, i + 1) }
		if (!clear) { next(); return }
		// a spot that sees the target but has no way to it: try the next, up to SOLO_FIRE_UNREACH_MAX of them
		// (mp_coop_fan: the bot behind the observation glass, the target in the chamber - all 18 spots that saw it were
		// across the glass or on the floor below, each a full path search plus a doors-open one, ~6s of the bot standing
		// there "computing" before it gave up)
		local unreach = function() : (ping, next, list, i) {
			SoloFireMarkUnreach(ping, list[i].pos)
			if (ping.fireUnreach < SOLO_FIRE_UNREACH_MAX) { next(); return }
			SoloLog("fire: " + ping.fireUnreach + " spots that see the target are out of reach - giving up")
			SoloHud(SoloBriefMsg("no_fire_spot", "봇이 쏠 자리까지 못 감"), 1.5)
			SoloFireResume(ping)
		}
		if ("walk" in list[i]) SoloFireGoVia(idx, ping, list[i].walk, [{ pos = list[i].pos, type = "walk", portal = null, arrive = 3.0 }], unreach)
		else SoloFireGo(idx, ping, list[i].pos, unreach)
	} }
	SoloShotAsk(spotReq, Solo.bot.entindex(), e, past, 0)
}

// ---- shooting through a small opening -------------------------------------------------------------------
// mp_coop_paint_crazy_box: the human sees the ceiling through a small octagonal hole in a glass wall and pings it. The
// bot's straight line to that very point hits the glass or the hole's rim from anywhere but the human's own spot, so
// only a ping placed exactly right ever worked. And the human mostly pings through the glass next to the hole, not
// through the hole itself (ping rays pass windows). A real shot through a hole just needs to go through the hole: find
// the hole itself in the wall between the human and the target - script traces stop at glass, so the open cells of a
// grid laid on the wall around where the human's line meets it are the hole - and from each spot aim along the line
// from the bot's eye through the hole's centre. The portal lands somewhat off the ping on the same surface, which is
// what the human meant anyway.
::SOLO_THROUGH_SLACK <- 256.0   // how far off the ping such a shot may land
::SOLO_HOLE_STEP <- 8.0
::SOLO_HOLE_CELLS <- 20         // grid half-size in cells (8u x 20 = 160u around the meeting point)
// Async plugin query for a portal-passable opening (SOLO_MASK_SHOT_PORTAL), including immediate through-aim and
// sight verification from the bot's current eye; falls back to script SoloThroughFind if the plugin does not answer.
::SoloThroughStart <- function(idx, ping, hit, n) {
	if (!("eye" in ping) || (ping.pos - ping.eye).Length() < 96) { ping.through <- []; return false }
	local e = ping.eye, p = ping.pos, be = Solo.bot.EyePosition(), pn = ping.normal
	local req = { idx = idx, ping = ping, hit = hit, n = n, t = Time() }
	::SoloHoleReq = req
	SoloFizzSend(idx)
	SoloServerCmd(format("cmd1 solo_holefind %d %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.3f %.3f %.3f %.2f %.2f %.2f %.3f %.3f %.3f %.1f",
		Solo.bot.entindex(), e.x, e.y, e.z, p.x, p.y, p.z, hit.x, hit.y, hit.z, n.x, n.y, n.z,
		be.x, be.y, be.z, pn.x, pn.y, pn.z, SOLO_THROUGH_SLACK))
	SoloLater(0.6, function() : (req) {
		if (::SoloHoleReq != req) return
		::SoloHoleReq = null
		SoloLog("fire: no holefind answer from plugin - falling back to script trace")
		if (SoloThroughFind(req.ping, req.hit, req.n) && SoloThroughAim(req.ping, Solo.bot.EyePosition()) != null) {
			SoloBotFire(req.idx, req.ping)
			return
		}
		req.ping.engineChecked <- true
		req.ping.engineClear <- false
		SoloBotFire(req.idx, req.ping)
	})
	return true
}
::SoloHoleFindDone <- function(found, bx, by, bz, nx, ny, nz, cells, cx, cy, cz, canShoot, ax, ay, az) {
	local req = ::SoloHoleReq
	if (req == null) return
	::SoloHoleReq = null
	local ping = req.ping
	ping.through <- []
	if (found != 0) {
		local best = Vector(bx, by, bz), N = Vector(nx, ny, nz), C = Vector(cx, cy, cz)
		SoloLog(format("fire: hole in the wall at %s (%d cells, %.0fu from where the human's line meets the wall) - %s",
			SoloVecStr(best), cells, (best - C).Length(), canShoot != 0 ? "shooting through it from here" : "finding a spot to shoot through it"))
		ping.through.append(best)
		ping.throughN <- N
		if (canShoot != 0) {
			ping.throughAim <- Vector(ax, ay, az)
			ping.engineChecked <- true
			ping.engineClear <- true
			SoloBotFire(req.idx, ping)
			return
		}
	} else {
		SoloLog(format("fire: no hole found in the wall at %s normal %s between the human and the target",
			SoloVecStr(Vector(cx, cy, cz)), SoloVecStr(Vector(nx, ny, nz))))
	}
	ping.engineChecked <- true
	ping.engineClear <- false
	SoloBotFire(req.idx, ping)
}

// ping.through = [hole centre], ping.throughN = the wall's normal toward the human; true when a hole was found
::SoloThroughFind <- function(ping, hit, n) {
	ping.through <- []
	if (!("eye" in ping)) return false
	local e = ping.eye, v = ping.pos - e, dist = v.Length()
	if (dist < 96) return false
	local d = v * (1.0 / dist), C = null, N = null
	// where the human's line meets the wall: the glass it went through (script traces stop there) ...
	local tr = SoloTrace(e, ping.pos, Solo.human), dn = SoloDot(n, d)
	if (tr.hit && (tr.pos - e).Length() > 24 && (tr.pos - e).Length() < dist - 32) {
		C = tr.pos
		// the wall's normal: the engine's, from the bot's blocked shot, when that hit the same wall (a normal estimated
		// from neighbour rays came out tilted - over 160u the grid left the wall and every cell looked open)
		if (n.Length() > 0.5 && fabs(dn) > 0.3 && fabs(SoloDot(n, hit - C)) < 16) N = n
		else N = SoloSurfaceNormal(e, d, C, Solo.human)
	} else {
		// ... or, when it really went through the hole, its crossing of the plane the bot was blocked on
		if (n.Length() > 0.5 && fabs(dn) > 0.3) { C = e + d * (SoloDot(n, hit - e) / dn); N = n }
		else { C = e + d * SoloDot(d, hit - e); N = SoloNorm(SoloFlat(d)) }
	}
	if (N == null || N.Length() < 0.5) return false
	if (SoloDot(N, e - C) < 0) N = N * -1   // (toward the human's side)
	// walls are mostly axis-aligned: snap a nearly axial normal onto the axis
	if (fabs(N.x) > 0.97) N = Vector(N.x > 0 ? 1 : -1, 0, 0)
	else if (fabs(N.y) > 0.97) N = Vector(0, N.y > 0 ? 1 : -1, 0)
	else if (fabs(N.z) > 0.97) N = Vector(0, 0, N.z > 0 ? 1 : -1)
	local a = SoloNorm(SoloCross(N, Vector(0, 0, 1)))
	if (a.Length() < 0.5) a = Vector(1, 0, 0)
	local b = SoloNorm(SoloCross(a, N)), K = SOLO_HOLE_CELLS, W = 2 * K + 1, st = SOLO_HOLE_STEP
	// open cells: a short trace straight through the wall there meets nothing
	local open = []
	for (local i = 0; i < W; i++) {
		local row = []
		for (local j = 0; j < W; j++) {
			local p = C + a * ((i - K) * st) + b * ((j - K) * st)
			row.append(!SoloTrace(p + N * 24, p - N * 24, Solo.bot).hit)
		}
		open.append(row)
	}
	// clusters of open cells; a hole is one that does not reach the grid's edge (that would be open space beside or
	// above the wall); the cluster nearest the meeting point wins
	local seen = [], best = null, bestD = 0.0, bestCells = 0
	for (local i = 0; i < W; i++) { local r = []; for (local j = 0; j < W; j++) r.append(false); seen.append(r) }
	for (local i = 0; i < W; i++) for (local j = 0; j < W; j++) {
		if (!open[i][j] || seen[i][j]) continue
		local stack = [[i, j]], cells = [], edge = false
		seen[i][j] = true
		while (stack.len() > 0) {
			local c = stack.pop()
			cells.append(c)
			if (c[0] == 0 || c[1] == 0 || c[0] == W - 1 || c[1] == W - 1) edge = true
			foreach (o in [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
				local x = c[0] + o[0], y = c[1] + o[1]
				if (x < 0 || y < 0 || x >= W || y >= W || seen[x][y] || !open[x][y]) continue
				seen[x][y] = true
				stack.append([x, y])
			}
		}
		if (edge || cells.len() < 6) continue   // (6 cells: not a seam between two panes)
		local si = 0.0, sj = 0.0, near = 999999.0
		foreach (c in cells) {
			si += c[0]; sj += c[1]
			local dd = (c[0] - K) * (c[0] - K) + (c[1] - K) * (c[1] - K)
			if (dd < near) near = dd
		}
		if (best == null || near < bestD) {
			bestD = near
			best = C + a * ((si / cells.len() - K) * st) + b * ((sj / cells.len() - K) * st)
			bestCells = cells.len()
		}
	}
	if (best == null) {
		// the grid as seen (every 2nd cell; '.' open, '#' blocked, top row = up) to tell why from a dump
		SoloLog("fire: no hole found in the wall at " + SoloVecStr(C) + " normal " + SoloVecStr(N) + " between the human and the target - grid:")
		for (local j = W - 1; j >= 0; j -= 2) {
			local s = ""
			for (local i = 0; i < W; i += 2) s += open[i][j] ? "." : "#"
			SoloLog("  " + s)
		}
		return false
	}
	SoloLog(format("fire: hole in the wall at %s (%d cells, %.0fu from where the human's line meets the wall) - aiming through it",
		SoloVecStr(best), bestCells, (best - C).Length()))
	ping.through.append(best)
	ping.throughN <- N
	return true
}
// From eye `eye`: the point on the ping's surface along the line through one of the opening points (nearest to the
// ping), or null when none lands within SOLO_THROUGH_SLACK of it
::SoloThroughAim <- function(ping, eye) {
	if (!("through" in ping)) return null
	local best = null, bd = SOLO_THROUGH_SLACK
	foreach (h in ping.through) {
		local a = SoloThroughAimVia(ping, eye, h)
		if (a == null) continue
		local dd = (a - ping.pos).Length()
		if (dd <= bd) { bd = dd; best = a }
	}
	return best
}
::SoloThroughAimVia <- function(ping, eye, h) {
	local w = h - eye, den = SoloDot(ping.normal, w)
	if (fabs(den) < 0.0001) return null
	local s = SoloDot(ping.normal, ping.pos - eye) / den
	if (s < 1.05) return null   // the surface must lie beyond the opening
	return eye + w * s
}
// Spots to shoot through the hole from: around the human, around the bot and in front of the hole, nearest to the
// bot and closest to the ping first; each with its own aim point
::SoloFireSpotsThrough <- function(ping, awayFrom) {
	local from = SoloBotFloor(), eyeH = Solo.bot.EyePosition().z - Solo.bot.GetOrigin().z
	// (a ping without the human's eye - SoloThroughFind left `through` empty for it - has no human-side spots)
	local hf = "eye" in ping ? SoloFindFloor(ping.eye.x, ping.eye.y, ping.eye.z, ping.eye.z - 200) : null
	local cs = [], out = []
	foreach (base in [hf, from]) {
		if (base == null) continue
		foreach (r in [24.0, 48.0, 72.0, 96.0, 128.0, 160.0])
			for (local i = 0; i < 12; i++) { local a = i * PI / 6.0; cs.append(base + Vector(cos(a) * r, sin(a) * r, 0)) }
	}
	// in front of the hole, on the human's side: lines through it from there come out near the middle of the target
	if ("throughN" in ping && ping.through.len() > 0) {
		local h = ping.through[0], f = SoloNorm(SoloFlat(ping.throughN))
		if (f.Length() > 0.5) {
			local s = Vector(-f.y, f.x, 0)
			for (local k = 32.0; k <= 480.0; k += 32.0)
				foreach (l in [0.0, 40.0, -40.0, 96.0, -96.0]) cs.append(h + f * k + s * l)
		}
	}
	foreach (c in cs) {
		local F = SoloFindFloor(c.x, c.y, from.z + 200, from.z - 200)
		if (F == null || SoloInHazard(F)) continue
		if ("throughN" in ping && ping.through.len() > 0 && SoloDot(F - ping.through[0], ping.throughN) < 16.0) continue   // (stay on the human's side of the wall)
		if (SoloFlat(F - Solo.human.GetOrigin()).Length() < 40) continue   // (the human stands there)
		if (awayFrom != null && SoloFlat(F - awayFrom).Length() < 12) continue
		if (SoloCubeBlocks(F)) continue
		local dup = false
		foreach (o in out) if (SoloFlat(o.pos - F).Length() < 16) { dup = true; break }
		if (dup) continue
		local a = SoloThroughAim(ping, F + Vector(0, 0, eyeH))
		if (a == null) continue
		out.append({ pos = F, aim = a + ping.normal * 1.5, cost = (F - from).Length() + fabs(F.z - from.z) + 2.0 * (a - ping.pos).Length() })
	}
	out.sort(function(x, y) { return x.cost < y.cost ? -1 : (x.cost > y.cost ? 1 : 0) })
	if (out.len() > 32) out.resize(32)
	SoloLog("fire: " + out.len() + " spots to shoot through the opening from")
	return out
}

::SoloFireSpot <- function(aimAt, awayFrom) {   // (awayFrom: null, or skip spots near it)
	local from = SoloBotFloor(), best = null, bd = 999999.0, fz = SoloFizzActive()
	local eyeH = Solo.bot.EyePosition().z - Solo.bot.GetOrigin().z
	foreach (r in [96.0, 160.0, 240.0, 320.0, 420.0, 540.0]) {
		for (local i = 0; i < 12; i++) {
			local a = i * PI / 6.0, c = aimAt + Vector(cos(a) * r, sin(a) * r, 0)
			local F = SoloFindFloor(c.x, c.y, from.z + 160, from.z - 160)
			if (F == null || SoloInHazard(F)) continue
			local cost = (F - from).Length()
			if (cost >= bd) continue
			if (awayFrom != null && SoloFlat(F - awayFrom).Length() < 96) continue   // (a shot from there just failed)
			local e = F + Vector(0, 0, eyeH), tr = SoloShotTrace(e, aimAt, Solo.bot)
			if (tr.frac < 0.99 && (tr.pos - aimAt).Length() > 32) continue
			if (fz.len() > 0 && SoloFizzOnShot(e, aimAt, fz) != null) continue   // (the shot fizzles on the way)
			bd = cost; best = F
		}
	}
	return best
}

// Crouch-jump: duck right away (the hull shrinks to 36u in the air), stand up again a little after
::SoloBotDuckJump <- function() {
	if (!SoloOnGround(Solo.bot)) return
	SoloLog("bot crouch-jump at " + SoloVecStr(Solo.bot.GetOrigin()))
	SoloBotDuckFor(0.9)
	SoloBotNativeJump(true)
}

::SoloBotJump <- function() {
	if (!SoloOnGround(Solo.bot)) return
	SoloBotNativeJump(false)
}

// ---- path-based movement -------------------------------------------------------------------
// SoloBot.move = { path = [{pos, type, portal}], k, goal, t0, wpT0, lastOrg, lastCheckT, lastCheckPos,
//                  jumped, stuckChecks, replans, onDone }

::SoloBotFollow <- function(path, goal, onDone) {
	local t = Time(), o = Solo.bot.GetOrigin()
	path = SoloGelPlaceRunUps(path, o)   // gel jumps: walk to the run-up spot first when the way comes in from the side
	// path[0] is the start cell; skip it if we're already there
	local k = (path.len() > 1 && SoloFlat(path[0].pos - o).Length() < SOLO_CELL) ? 1 : 0
	SoloBot.move = { path = path, k = k, goal = goal, t0 = t, wpT0 = t, lastOrg = o, lastCheckT = t, lastCheckPos = o,
		jumped = false, laserJumpT = -100.0, stuckChecks = 0, replans = 0, onDone = onDone, target = goal, useGel = SoloGelAvailable() }
	if ("SoloLaserScan" in getroottable()) SoloLaserScan(true)
}

// Floor point under the bot
::SoloBotFloor <- function() {
	local o = Solo.bot.GetOrigin()
	local f = SoloFindFloor(o.x, o.y, o.z + 8, o.z - 64)
	return f ? f : o
}

// Walk to `dest` (floor point), pathfinding if the straight line is not walkable.
// Map hook: function(from, dest) -> points to turn at ([] = straight) when walking there in straight lines is fine
// although SoloWalkableWide says no, else null
// (mp_coop_paint_longjump_intro: 24u slits between the panels and gratings a body just walks over - each search
// there cost ~0.25 s and planned a jump over every slit, on a run that has to beat the panels dropping).
::SoloMapStraight <- null
// Map hook: function(from, dest) -> null, { fail = hud text, why = log, chat = chat.nut key (optional, else no_path) } or { via = floor point, why = log }.
// A place only the map itself carries the bot to: `via` is where it hands the bot over (mp_coop_lobby_3: the exit
// tube of the Peer Review room takes it back to the hub); the move goes on from wherever the bot comes out
// (SoloBotTransitTick). `fail`: a place the bot cannot get to from here at all - given up without a search.
::SoloMapTransit <- null
::SoloBotTransit <- null   // { dest, tail, onDone, idleT } the move to go on with once the map has carried the bot
::SOLO_TRANSIT_IDLE <- 3.0   // standing idle this long without being carried: the hand-over did not happen
::SoloReplanBudget <- 1
::SoloBotGoTo <- function(dest) { SoloBotGoToThen(dest, null, null) }
// user-issued move: fresh re-plan budget
::SoloBotCommandGoTo <- function(dest) { SoloBotDuckRelease(); ::SoloReplanBudget = 1; SoloBot.ledgeTries <- 0; SoloFireClearResume(); SoloBotGoTo(dest) }

// `tail` = extra waypoints appended after reaching dest (e.g. a portal entry); onDone(ok) when finished
::SoloBotGoToThen <- function(dest, tail, onDone) {
	SoloPathCancel()
	SoloBot.move = null
	if (!SoloSettled() || ::SoloBotFlung != 0.0) {   // wait for the tube, elevator or catapult ride to finish
		SoloBot.pending = { dest = dest, tail = tail, onDone = onDone }
		SoloHud("봇: 착지하면 이동", 1.2)
		return
	}
	SoloBot.pending = null
	::SoloExitLeave = null   // a newer move replaces one waiting for the exit tube's doors
	// standing in its own exit tube: the map has shut the glass behind it - open it first, then this move (exitlift.nut)
	if (SoloExitLiftLeave(dest, tail, onDone)) return
	if (SoloMapTransit != null) {
		local tr = SoloMapTransit(Solo.bot.GetOrigin(), dest)
		// a transit under way: its own walk to the hand-over spot (also started again after a throw) goes on, any
		// other move replaces it; once the map has carried the bot that walk is over (SoloBotTransitTick goes on)
		if (::SoloBotTransit != null && (dest - ::SoloBotTransit.via).Length() > 16.0) ::SoloBotTransit = null
		else if (::SoloBotTransit != null && tr != null) {
			SoloLog("transit: the walk to " + SoloVecStr(dest) + " is over - the map carried the bot to " + SoloVecStr(Solo.bot.GetOrigin()))
			if (onDone != null) onDone(false)
			return
		}
		if (tr != null && "fail" in tr) {
			SoloLog("move to " + SoloVecStr(dest) + " given up: " + tr.why)
			SoloHud(tr.fail, 1.5)
			local said = ::SoloChatAnyT
			if (onDone != null) onDone(false)
			SoloBriefUnlessGoesOn("chat" in tr ? tr.chat : "no_path", said)
			return
		}
		if (tr != null) {
			SoloLog("move to " + SoloVecStr(dest) + ": " + tr.why + " - first to " + SoloVecStr(tr.via))
			::SoloBotTransit = { dest = dest, tail = tail, onDone = onDone, via = tr.via, idleT = 0.0 }
			SoloBotGoToThen(tr.via, null, null)
			return
		}
	}
	// a move with something to do at the end (pull a lever, press a button) across a floor that is not there yet:
	// the same wait as a plain move (radial.nut), then this whole move again
	if ((tail != null || onDone != null) && SoloBotMoveGate(dest, function() : (dest, tail, onDone) { SoloBotGoToThen(dest, tail, onDone) })) return
	local from = SoloBotFloor()
	try { SoloMarker(dest) } catch (e) {}
	// (tailBox[0]: the tail finish appends - a partial path the tail's own test takes swaps it, see below)
	local tailBox = [tail]
	local finish = function(path) : (tailBox, tail, dest, onDone, from) {
		local tl = tailBox[0]
		if (tl != null) foreach (w in tl) path.append(w)
		local g = ::SoloFireWalkGuard
		if (g != null && ::SoloFireWalkPing == g.ping && (g.dest - dest).Length() < 1.0) {
			local fz = SoloFizzOnPath(from, path)
			// the interrupted move crosses a fizzler anyway (mp_coop_fling_crushers: the bot walking through the fizzler
			// when the next portal was pinged, every spot on the far side turned down and the shot dropped): the other
			// portal goes either way - only the way back from the spot must not cross one, or the new portal goes too
			if (fz != null && ::SoloFireResumeFizz && ::SoloFireResumeGoal != null) {
				local back = SoloFizzOnPath(dest, [{ pos = ::SoloFireResumeGoal, type = "walk", portal = null }])
				if (back == null) {
					SoloLog("fire: the way to " + SoloVecStr(dest) + " runs through fizzler " + fz.GetModelName() + " - the interrupted move crosses one anyway; going")
					fz = null
				} else {
					SoloLog("fire: the way to " + SoloVecStr(dest) + " runs through fizzler " + fz.GetModelName() + " and the move on from there through " + back.GetModelName() + " - the new portal would fizzle; not that spot")
					if (onDone != null) onDone(false)
					return
				}
			}
			if (fz != null) {
				SoloLog("fire: the way to " + SoloVecStr(dest) + " runs through fizzler " + fz.GetModelName() + " - the bot's other portal would fizzle; not that spot")
				if (onDone != null) onDone(false)
				return
			}
		}
		local sy = ::SoloFireWalkSay
		if (sy != null && ::SoloFireWalkPing == sy.ping && (sy.dest - dest).Length() < 1.0) {
			::SoloFireWalkSay = null
			SoloBrief("fire_relocate")
		}
		SoloBotFollow(path, dest, onDone)
		// how to start this whole move over (re-plan after the bot got stuck, with the stuck spots marked)
		if (SoloBot.move != null) SoloBot.move.retry <- function() : (dest, tail, onDone) { SoloBotGoToThen(dest, tail, onDone) }
	}
	// riding an excursion funnel and the goal is a floor nearby, in plain sight, not above: straight off the beam toward
	// it (mp_coop_tbeam_end: hanging at the top of a beam with the floor right beside it, the path search found no way
	// out and the bot stayed up there)
	local inf = tail == null ? SoloFunnelInside(Solo.bot) : null
	// riding a vertical beam and the goal is in that same beam, back the way it flows (a rising beam, the floor right
	// under the bot): no way there while the beam is on - the walk down and the step off it both pushed against the
	// flow, and the bot thrashed under the ceiling portal until the ride's time ran out (report 56, a Workshop map)
	if (inf != null && fabs(inf.seg.f.z) > 0.7) {
		local dl = SoloFunnelLocate(inf.chain, dest + Vector(0, 0, 36))
		local back = dl == null ? 0.0 : (SoloFunnelIsRev(inf.chain[dl.i].ent) ? dl.along - inf.along : inf.along - dl.along)
		if (dl != null && dl.d < SOLO_FUNNEL_R && fabs(inf.chain[dl.i].f.z) > 0.7 && back > 24) {
			SoloLog(format("move to %s given up: in the beam the bot rides, %.0fu back against its flow", SoloVecStr(dest), back))
			SoloHud("봇: 유도 터널을 거슬러 갈 수 없음", 1.5)
			local said = ::SoloChatAnyT
			if (onDone != null) onDone(false)
			SoloBriefUnlessGoesOn("funnel_upstream", said)
			return
		}
	}
	if (inf != null) {
		local o = Solo.bot.GetOrigin(), c = o + Vector(0, 0, 36)
		if (SoloFlat(dest - o).Length() < 600 && dest.z <= o.z + 24 && !SoloTrace(c, dest + Vector(0, 0, 36), SoloIgnore()).hit) {
			SoloLog("riding a funnel: straight off it to " + SoloVecStr(dest))
			local w = { funnel = true, chain = inf.chain, a1 = inf.along, Q = dest }
			finish([{ pos = o, type = "walk", portal = null }, { pos = dest, type = "funnel", portal = w }])
			if (SoloBot.move != null) SoloBot.move.k = 1
			SoloHud("봇: 유도 터널에서 내림", 1.0)
			return
		}
	}
	local via = SoloWalkableWide(from, dest) ? [] :
		(((tail == null || tail.len() == 0) && SoloMapStraight != null) ? SoloMapStraight(from, dest) : null)
	if (via != null) {
		local path = [{ pos = from, type = "walk", portal = null }]
		foreach (w in via) path.append({ pos = w, type = "walk", portal = null })
		path.append({ pos = dest, type = "walk", portal = null })
		finish(path); SoloHud("봇: 이동", 0.8); return
	}
	SoloHud("봇: 경로 계산 중...", 1.0)
	// The tail's last step may say a partial path will do: `partialOk(last)` gives the step to take from the partial's end
	// instead, or null (funnel.nut SoloBotRideFunnelTry: the boarding spot under a beam was 27u past the last grid point,
	// at a wall hole the beam runs through; the bot got into the beam right from that last point - report 70/71, a
	// Workshop map: the search ended PARTIAL, then the script gel search and the doors-open search, ~7s each, ended the
	// same, and the bot got in only 18s after the ping, by the last-resort search)
	local tw = tail != null && tail.len() > 0 ? tail[tail.len() - 1] : null
	local pok = tw != null && "portal" in tw && typeof tw.portal == "table" && "partialOk" in tw.portal ? tw.portal.partialOk : null
	// the move ends by walking into a portal (SoloBotEnterPortal): not through that portal's own pair on the way
	local into = tw != null && tw.type == "portal" ? tw.portal : null
	::SoloPathEnterPortalNext = into
	SoloPathStart(from, dest, function(path, partial) : (finish, from, dest, tail, onDone, pok, tailBox, into) {
		if (path == null && pok != null && partial != null && partial.len() > 0) {
			local last = partial[partial.len() - 1].pos
			local w = pok(last)
			if (w != null) {
				SoloLog("partial path ends " + SoloFlat(last - dest).Length() + "u from the goal, where its last step can be taken - taken as found")
				local nt = []
				for (local i = 0; i < tail.len() - 1; i++) nt.append(tail[i])
				nt.append(w)
				tailBox[0] = nt
				path = partial
			}
		}
		// a "partial" path that ends right next to the goal is the path (mp_coop_fan: a launch spot at a ledge's edge,
		// 10u past the last grid point - the move was dropped as unreachable), provided no wall/glass/obstacle separates
		// `last` and `dest` (mp_coop_paint_crazy_box: a spot 12u behind a glass wall looked 29u away and was taken as found)
		if (path == null && partial != null && partial.len() > 0) {
			local last = partial[partial.len() - 1].pos
			if (SoloFlat(last - dest).Length() < 32 && fabs(last.z - dest.z) < 24) {
				local zBase = last.z > dest.z ? last.z : dest.z
				local p0k = Vector(last.x, last.y, zBase + SOLO_KNEE), p1k = Vector(dest.x, dest.y, zBase + SOLO_KNEE)
				local p0h = Vector(last.x, last.y, zBase + SOLO_HEAD), p1h = Vector(dest.x, dest.y, zBase + SOLO_HEAD)
				local clear = !SoloTrace(p0k, p1k, SoloIgnore()).hit && !SoloTrace(p0h, p1h, SoloIgnore()).hit &&
					!SoloSegmentBlocked(p0k, p1k) && !SoloSegmentBlocked(p0h, p1h) &&
					!SoloSegmentInEntSolid(p0k, p1k, 4.0) && !SoloSegmentInEntSolid(p0h, p1h, 4.0)
				if (clear) {
					SoloLog("partial path ends " + SoloFlat(last - dest).Length() + "u from the goal - taken as found")
					path = partial
					path.append({ pos = dest, type = "walk", portal = null })
				}
			}
		}
		if (path != null) { finish(path); SoloHud("봇: 이동 (" + path.len() + "개 지점)", 1.0) }
		else if (tail != null) {
			// a follow-up (e.g. entering a portal / an exit tube) only makes sense from the real destination - but a
			// closed door on the way is waited for, then the whole move is tried again
			local fail = function() : (onDone) {
				SoloHud("봇이 그곳까지 갈 경로를 못 찾음", 1.5)
				if (onDone != null) onDone(false)
			}
			if (onDone == SoloDoorFrontDone) { fail(); return }
			SoloBotPartialDoor(from, dest, partial, function() : (dest, tail, onDone) { SoloBotGoToThen(dest, tail, onDone) }, fail, into)
		} else {
			// The way ends at a closed door with the goal behind it: walk up and wait for it to open.
			SoloBotPartialDoor(from, dest, partial, function() : (dest) { SoloBotGoToThen(dest, null, null) }, function() : (partial, dest) {
				// a follow leg: no walk to the closest spot - a wider search, then the follow stops (follow.nut)
				if (SoloFollowNoPath(dest)) return
				local last = partial[partial.len() - 1].pos
				if ((last - Solo.bot.GetOrigin()).Length() < 40) { SoloHud(SoloBriefMsg("no_path", "봇: 길이 막혀 있음 (닫힌 문일 수 있음)"), 1.8); return }
				SoloHud("경로를 못 찾음 - 가장 가까운 곳까지 이동", 1.5)
				SoloBotFollow(partial, dest, null)
				// the chat line waits for the walk's end: said only if the bot did not come within reach of the ping
				// after all (SoloBotMoveDone)
				if (SoloBot.move != null) SoloBot.move.nearOnly <- true
			}, null)
		}
	}, null)
	if (SoloPath.search != null) {
		SoloPath.search.retry <- function() : (dest, tail, onDone) { SoloBotGoToThen(dest, tail, onDone) }
		SoloPath.search.onDone <- onDone   // (use.nut SoloBotMoveIs)
		if (pok != null) SoloPath.search.partialOk <- pok   // (path.nut SoloPathNativeEnd: no script gel search then)
	}
}

// Walk up to a closed door (the first floor outside its frame-sized box, on our side), wait there, and run
// `retry` once it opens. (the search stopped wherever was closest, e.g. below the door's stairs)
// The walk to the door's front could not get there either: that door is not the one in the way (mp_coop_doors: a ping
// in the booth behind the frosted window - the door next to it is reached from its far side, through another door
// first). `fail` then: the doors-open search when the door was only the one near where the search stopped, else the
// order's own no-way handling.
::SoloDoorFrontDone <- function(ok) {
	local w = SoloBot.doorWait
	if (ok || w == null || !("fail" in w) || w.fail == null) return
	SoloLog("no way to the front of " + w.door + " either - not waiting for it")
	SoloBot.doorWait = null
	w.fail()
}
::SoloDoorWaitSeen <- false
::SoloBotWaitAtDoor <- function(door, partial, last, dest, retry, fail) {
	SoloLog("partial path ends at closed door " + door + " - wait there, re-plan when it opens")
	::SoloDoorWaitSeen = true   // (the closed-door hint, mapfix/mp_coop_fling_crushers.nut)
	// (the "keep going once it opens" line is said by SoloBotDoorWaitTick once the bot stands at the door)
	SoloBot.doorWait = { door = door, dest = dest, retry = retry, fail = fail, said = false }
	// on OUR side of the door: along the door's own front/back axis, on the side where the search stopped
	local c = door.GetOrigin(), ax = SoloNorm(SoloFlat(door.GetForwardVector()))
	if (ax.Length() < 0.5) ax = SoloNorm(SoloFlat(c - last))
	if (SoloDot(SoloFlat(last - c), ax) > 0) ax = ax * -1   // ax now points from our side into the door
	local dir = ax
	local front = null
	SoloRefreshObstacles()
	for (local d = 48.0; d <= 240.0; d += 24.0) {
		local f = SoloFindFloor(c.x - dir.x * d, c.y - dir.y * d, c.z + 64, c.z - 96)
		if (f != null && !SoloInObstacle(f + Vector(0, 0, 20))) { front = f; break }
	}
	if (front != null) SoloBotGoToThen(front, [], SoloDoorFrontDone)   // (SoloDoorFrontDone: no door handling again)
	else if ((last - Solo.bot.GetOrigin()).Length() >= 40) SoloBotFollow(partial, last, null)
}

// A search ended PARTIAL: is a closed door what stops it? The door near where it stopped (a ping just past the door),
// else search again with every closed door taken as open and look for a closed door on that way. The partial search
// stops at the spot nearest the goal, which for a goal further past the door can be anywhere (mp_coop_fling_crushers:
// in front of a window 190u from the exit door) - the bot went there and stopped instead of waiting at the door.
// `retry` runs once the door opens, `fail` when no closed door is in the way. `into`: the portal the move ends by walking
// into, or null (path.nut SoloPathEnterPortalNext).
::SoloBotPartialDoor <- function(from, dest, partial, retry, fail, into) {
	local last = partial[partial.len() - 1].pos
	local door = SoloClosedDoorBetween(last, dest)
	if (door != null) {
		SoloBotWaitAtDoor(door, partial, last, dest, retry, function() : (from, dest, retry, fail, into) {
			SoloBotDoorsOpenSearch(from, dest, retry, fail, into)
		})
		return
	}
	SoloBotDoorsOpenSearch(from, dest, retry, fail, into)
}

// Search again with every closed door taken as open: the first closed door on that way is the one to wait at.
// A way found with no closed door on it needs none of them: the world opened up between the two searches (mp_coop_start,
// report 46: the human stepped on the button of the blue airlock - telescoping panels and a func_brush, no tracked door
// - while the first search ran; it ended PARTIAL in front of the airlock, the doors-open search 0.2s later walked
// through, and the bot went to the closest spot and stopped with "no way"). Search again normally, once per goal.
::SoloDoorsOpenRetried <- null   // { dest, t } of the last such search again
::SoloBotDoorsOpenSearch <- function(from, dest, retry, fail, into) {
	local any = false
	foreach (d, open in SoloDoors)
		if (!open && d.IsValid() && !(d.GetName() in SoloProximityDoors)) { any = true; break }
	if (!any) { fail(); return }
	SoloLog("partial path: search again with the closed doors open")
	SoloRefreshObstacles()   // (door boxes carry their door, for the doors-open search to leave out)
	::SoloPathDoorsOpenNext = true
	::SoloPathEnterPortalNext = into
	SoloPathStart(from, dest, function(path, part) : (dest, retry, fail) {
		local hit = path != null ? SoloDoorOnPath(path) : null
		if (hit == null && path != null) {
			local r = ::SoloDoorsOpenRetried
			if (r == null || (r.dest - dest).Length() > 1.0 || Time() - r.t > 5.0) {
				::SoloDoorsOpenRetried = { dest = dest, t = Time() }
				SoloLog("doors-open search: no closed door on the way - the way opened, search again")
				retry()
				return
			}
		}
		if (hit == null) { SoloLog("doors-open search: " + (path == null ? "no way either" : "no closed door on the way")); fail(); return }
		local before = path.slice(0, hit.i + 1)
		SoloLog("doors-open search: the way goes through closed door " + hit.door)
		SoloBotWaitAtDoor(hit.door, before, before[before.len() - 1].pos, dest, retry, fail)
	}, null)
	::SoloPathDoorsOpenNext = false   // (SoloPathStart took it; never left on for a later search)
}

// The first tracked closed door a path walks through: { door, i } with path[i] the waypoint before it
::SoloDoorOnPath <- function(path) {
	for (local i = 1; i < path.len(); i++) {
		local b = path[i]
		if (b.type != "walk" && b.type != "jump") continue   // (into a portal / funnel: no walking between)
		local a = path[i - 1].pos, ab = SoloFlat(b.pos - a), len2 = SoloDot(ab, ab)
		local zlo = (a.z < b.pos.z ? a.z : b.pos.z) - 40, zhi = (a.z > b.pos.z ? a.z : b.pos.z) + 200
		foreach (door, open in SoloDoors) {
			if (open || !door.IsValid() || door.GetName() in SoloProximityDoors) continue
			local c = door.GetClassname() == "prop_dynamic" ? door.GetOrigin() + door.GetUpVector() * 69.0 : door.GetCenter()
			if (c.z < zlo || c.z > zhi) continue
			// a chamber door's panels stand in its front plane: the walk must cross it, not just pass near (a goal 49u
			// in front of mp_coop_paint_conversion's shut exit door was taken as behind it and the bot waited there)
			local cls = door.GetClassname()
			if (cls == "prop_testchamber_door" || cls == "prop_dynamic") {
				local nf = SoloFlat(door.GetForwardVector())
				local sa = SoloDot(SoloFlat(a - c), nf), sb = SoloDot(SoloFlat(b.pos - c), nf)
				if (sa * sb > 0 && fabs(sa) > 8.0 && fabs(sb) > 8.0) continue
			}
			local k = len2 > 1.0 ? SoloDot(SoloFlat(c - a), ab) / len2 : 0.0
			if (k < 0.0) k = 0.0; else if (k > 1.0) k = 1.0
			if (SoloFlat(c - (a + ab * k)).Length() < 72.0) return { door = door, i = i - 1 }
		}
	}
	return null
}

// A tracked closed door near `from` that stands between it and `goal`
::SoloClosedDoorBetween <- function(from, goal) {
	// the search got about there (the goal may sit inside a closed door's frame-sized box): no door to wait for
	if (SoloFlat(goal - from).Length() < 96 && fabs(goal.z - from.z) < 48) return null
	SoloDoorsScan()
	local best = null, bestD = 160.0
	foreach (door, open in SoloDoors) {
		if (open || !door.IsValid() || door.GetName() in SoloProximityDoors) continue
		// (test_chamber_door.mdl's GetCenter is 41u off to one side: the middle of its doorway is origin + 69u up)
		local c = door.GetClassname() == "prop_dynamic" ? door.GetOrigin() + door.GetUpVector() * 69.0 : door.GetCenter()
		local d = SoloFlat(c - from).Length()
		if (d > bestD || fabs(c.z - from.z) > 200) continue
		if ((goal - c).Length() >= (goal - from).Length()) continue   // not on the way to the goal
		bestD = d; best = door
	}
	return best
}

::SoloBotDoorWaitTick <- function(t) {
	local w = SoloBot.doorWait
	if (w == null) return
	// no time limit: the wait lasts until the door opens or the user gives another order / stops the bot
	if (!w.door.IsValid()) { SoloBot.doorWait = null; return }
	if (SoloBot.move != null || SoloPath.search != null) return
	if (!SoloDoorPassable(w.door)) {
		// arrived in front of the still-closed door: say so now, not when the walk there started
		if ("said" in w && !w.said && SoloBot.pending == null) {
			w.said = true
			SoloHud(SoloBriefMsg("wait_door", "봇: 문 앞에서 대기 - 열리면 이동"), 1.5)
		}
		return
	}
	SoloBot.doorWait = null
	SoloLog("door fully open -> re-plan to " + SoloVecStr(w.dest))
	if ("retry" in w && w.retry != null) w.retry(); else SoloBotGoToThen(w.dest, null, null)
}
Solo.tickFns.append(SoloBotDoorWaitTick)

// Kept for direct, no-pathfinding moves (tests / internal)
::SoloBotMoveTo <- function(pos) {
	SoloBotFollow([{ pos = pos, type = "walk", portal = null }], pos, null)
	SoloLog("bot move -> " + SoloVecStr(pos))
}

// How far in front of a wall exit portal the bot ends an "enter portal" move (body half-width 16 + room)
::SOLO_PORTAL_WALK_OUT <- 72.0

// Just came out at o: the floor `dist` in front of the wall portal it came out of, or null (no wall exit nearby,
// no floor there, or something in the way - then it stops where it is, as before)
::SoloBotPortalWalkOut <- function(o, dist) {
	local exit = null, e = null, bestD = 100.0
	while ((e = Entities.FindByClassnameWithin(e, "prop_portal", o, 100)) != null) {
		local f = e.GetForwardVector()
		if (fabs(f.z) >= 0.5) continue
		local d = (e.GetOrigin() - o).Length()
		if (d < bestD && SoloDot(SoloFlat(o - e.GetOrigin()), f) > -4.0) { bestD = d; exit = e }
	}
	if (exit == null) return null
	local n = SoloNorm(SoloFlat(exit.GetForwardVector())), po = exit.GetOrigin()
	local c = po + n * dist
	local fl = SoloFindFloor(c.x, c.y, o.z + SOLO_STEP_UP + 4, o.z - 64)
	if (fl == null) return null
	// already past it (came out with speed): nothing to do
	if (SoloDot(SoloFlat(fl - o), n) < 8.0) return null
	if (!SoloClearBetween(o, fl, 0)) return null
	return fl
}

// Walk into a portal (entity). Path to the floor in front of it, then push through it.
::SoloBotEnterPortal <- function(portal, onPassed) {
	SoloFireClearResume()
	SoloFling.s = null
	// the entry floor is looked up before any path search, so read the entity floors fresh first: a light bridge
	// re-created through the portal just shot is a new entity, up to 3 s unseen (mp_coop_wall_block: the bridge out of
	// the new wall portal was the only floor in front of it, the order came at once and was refused as "no entry")
	SoloEntFloorFresh()
	local n = portal.GetForwardVector(), o = portal.GetOrigin()
	local entry = null
	local laserPlan = null
	if (fabs(n.z) < 0.5) {
		if ("SoloPortalLaserPickPlan" in getroottable()) {
			laserPlan = SoloPortalLaserPickPlan(portal, Solo.bot.GetOrigin())
			if (laserPlan != null) {
				entry = laserPlan.entry
				SoloLog(format("portal enter (laser X-jump): side %s -> exit %s (h %.0f)", SoloVecStr(entry), SoloVecStr(laserPlan.exit), laserPlan.relZ))
			}
		}
		if (entry == null)
			foreach (d in (n.z > 0.05 ? SOLO_LEAN_ENTRY_DISTS : [40.0])) {
				entry = SoloFindFloor(o.x + n.x * d, o.y + n.y * d, o.z + 8, o.z - 160)
				if (entry != null && SoloLeanWallInWay(o, n, entry)) entry = null
				if (entry != null) break
			}
		if (entry != null && o.z - entry.z > 174) entry = null   // bottom edge out of jumping reach
		if (entry == null) entry = SoloWallPortalSideEntry(o, n, 174.0)   // past a walkway's end: from the side
		if (entry == null) entry = SoloBotAtWallPortal(o, n, 174.0)   // already at its mouth (path.nut)
	}
	else if (n.z > 0.5 && SoloFloorPortalCovered(o)) {
		SoloLog("portal enter: something solid over the floor portal's mouth (a grate?)")
	}
	else if (n.z > 0.5) {
		// next to a floor portal, on the side the bot comes from: walking to a spot on the far side would cross the
		// portal and drop the bot in before it "entered" (it then wandered around on the other side)
		local toBot = SoloNorm(SoloFlat(Solo.bot.GetOrigin() - o))
		if (toBot.Length() < 0.5) toBot = Vector(1, 0, 0)
		local side = Vector(-toBot.y, toBot.x, 0)
		foreach (d in [toBot, SoloNorm(toBot + side), SoloNorm(toBot - side), side, side * -1]) {
			local c = o + d * 52
			entry = SoloFindFloor(c.x, c.y, o.z + 8, o.z - 64)
			if (entry != null && SoloClearBetween(entry, Vector(o.x, o.y, entry.z), 0)) break
			entry = null
		}
	}
	// coming out under a grate: the game does not let the body out there (report 58)
	if (entry != null && portal in SoloPortal.info) {
		local k = SoloPortal.info[portal], q = SoloPortalOfGroup(k.group, 1 - k.idx)
		if (q != null && q.IsValid() && q.GetForwardVector().z > 0.5 && SoloFloorPortalCovered(q.GetOrigin())) {
			SoloLog("portal enter: something solid over the mouth of the floor portal it comes out of, " + q + " (a grate?)")
			entry = null
		}
	}
	if (entry == null) {
		SoloHud(SoloBriefMsg("portal_no_entry", "봇이 들어갈 수 없는 포탈 (천장 등)"), 1.5)
		if (onPassed != null) onPassed(false)
		return
	}
	local pwp = { pos = o, type = "portal", portal = portal }
	if (laserPlan != null) pwp.laserPlan <- laserPlan
	else pwp.walkOut <- SOLO_PORTAL_WALK_OUT
	SoloBotGoToThen(entry, [pwp], function(ok) : (onPassed) {
		SoloHud(ok ? "봇: 포탈 통과" : SoloBriefMsg("portal_enter_fail", "봇: 포탈 진입 실패"), 1.2)
		if (onPassed != null) onPassed(ok)
	})
}

// Aerial faith plates: a trigger_catapult on a faith_plate model. Returns { pos = plate top centre } or null.
// The Puzzle Maker's floor plate (Workshop maps: instances/p2editor/faith_plate_floor) is its own model, its origin
// flush with the floor as the official one's; its wall plate is the official model.
::SOLO_FAITH_PLATE_MODELS <- ["models/props/faith_plate.mdl", "models/props_ingame/faith_plate_mapeditor.mdl"]
::SoloFaithPlates <- function() {
	local out = []
	foreach (m in SOLO_FAITH_PLATE_MODELS) {
		local e = null
		while ((e = Entities.FindByModel(e, m)) != null) out.append(e)
	}
	return out
}
::SoloFaithPlateNear <- function(p) {
	local best = null, bestD = 110.0
	foreach (e in SoloFaithPlates()) {
		local o = e.GetOrigin()
		if (fabs(o.z - p.z) > 72) continue
		local d = SoloFlat(o - p).Length()
		if (d < bestD) { bestD = d; best = e }
	}
	if (best == null) return null
	return { ent = best, pos = best.GetOrigin() }
}
// Walk to the floor beside the plate (the bot's side), then straight onto its centre - the catapult does the rest.
::SoloBotOntoFaithPlate <- function(plate) {
	SoloFireClearResume()
	local o = plate.pos
	local toBot = SoloNorm(SoloFlat(Solo.bot.GetOrigin() - o))
	if (toBot.Length() < 0.5) toBot = Vector(1, 0, 0)
	local side = Vector(-toBot.y, toBot.x, 0), entry = null
	SoloRefreshPlateZones()   // the walk to the side spot keeps out of every plate's trigger (path.nut)
	foreach (dist in [72.0, 88.0, 104.0, 120.0]) {
		foreach (d in [toBot, SoloNorm(toBot + side), SoloNorm(toBot - side), side, side * -1, toBot * -1]) {
			local c = o + d * dist
			local f = SoloFindFloor(c.x, c.y, o.z + 24, o.z - 24)
			if (f != null && !SoloInPlateZone(f) && SoloClearBetween(f, Vector(o.x, o.y, f.z), 0)) { entry = f; break }
		}
		if (entry != null) break
	}
	if (entry == null) { SoloHud(SoloBriefMsg("catapult_cant", "봇: 발사대 옆에 설 곳이 없음"), 1.5); return }
	SoloLog("move ping at faith plate " + plate.ent + " " + SoloVecStr(o) + " -> from " + SoloVecStr(entry))
	SoloHud("봇: 발사대 위로", 1.0)
	::SoloReplanBudget = 1; SoloBot.ledgeTries <- 0
	SoloBotGoToThen(entry, [{ pos = Vector(o.x, o.y, entry.z), type = "walk", portal = null, plate = true }], null)
}

// a failed move with a chat briefing (chat.nut). A walk that is one step of a bigger order (the walk to a shooting spot,
// a cube chase, a follow leg) is no failure yet: the order may go on - another spot, a new plan - and says its own line
// when it gives up. The walk's line is said only if the order stops here without a line of its own.
::SoloBotMoveFail <- function(key, msg) {
	local m = SoloBot.move
	local said = ::SoloChatAnyT
	SoloBotMoveDone(false, msg)
	if (m != null && m.onDone != null) SoloBriefUnlessGoesOn(key, said)
	else if (SoloFollow.on) SoloLog("chat: " + key + " kept quiet (the follow plans again)")
	else SoloBrief(key)
}
// Is the bot still on an order (a new walk, a path search, a wait, a chase, a shot ...)?
::SoloBotOrderGoesOn <- function() {
	return SoloBot.move != null || SoloBot.pending != null || SoloPath.search != null || SoloBot.doorWait != null ||
		SoloBot.act != null || SoloUse.chase != null || SoloFling.s != null || SoloFollow.on || ::SoloBotTransit != null
}
// After a step of an order failed and the order had its say (`said`: SoloChatAnyT before it): say `key` only if the
// order neither said a line of its own nor went on.
::SoloBriefUnlessGoesOn <- function(key, said) {
	if (::SoloChatAnyT != said) return
	if (SoloBotOrderGoesOn()) { SoloLog("chat: " + key + " kept quiet (the order goes on)"); return }
	SoloBrief(key)
}

// A move on a partial path (no full way found) that ends this close to the ping counts as there: no "could not find a
// way" chat line
::SOLO_NEAR_PING_RADIUS <- 72.0
::SOLO_NEAR_PING_DZ <- 48.0
::SoloBotMoveDone <- function(ok, msg) {
	local m = SoloBot.move
	SoloBot.move = null
	local v = Solo.bot.GetVelocity()
	// out of a portal, or thrown by a catapult and still in the air: keep the momentum (flings) - the bot comes to
	// rest where it lands
	local fast = SoloFlat(v).Length() > SOLO_WALK_SPEED * 1.5
	local flying = (!SoloOnGround(Solo.bot) && (::SoloBotFlung != 0.0 || v.z > 150)) || (fast && Time() - ::SoloBotThrowT < 5.0)
	if (!flying && (m == null || !("viaPortal" in m) || !m.viaPortal)) SoloBotBrake()
	if (msg != "") SoloHud(msg, 1.2)
	if (m != null && "nearOnly" in m && "goal" in m && m.goal != null) {
		local o = Solo.bot.GetOrigin(), d = SoloFlat(o - m.goal).Length()
		if (d > SOLO_NEAR_PING_RADIUS || fabs(o.z - m.goal.z) > SOLO_NEAR_PING_DZ) SoloBrief("no_path_near")
		else SoloLog("no full path, but the walk ended " + d + "u from the ping - no chat")
	}
	if (m != null && m.onDone != null) m.onDone(ok)
}

// Is the human's body right in front of the bot (on its way to `to`)?
::SoloHumanInTheWay <- function(o, to) {
	local h = Solo.human.GetOrigin(), d = SoloFlat(h - o)
	if (d.Length() > 56 || fabs(h.z - o.z) > 48) return false
	return SoloDot(SoloNorm(d), SoloNorm(SoloFlat(to - o))) > 0.3
}

// What is in front of a stuck bot (for the log)
::SoloStuckWhy <- function(o, to) {
	local ahead = o + SoloNorm(SoloFlat(to - o)) * 32 + Vector(0, 0, 32), out = ""
	local e = null
	while ((e = Entities.FindInSphere(e, ahead, 40)) != null) {
		local c = e.GetClassname()
		if (c.find("trigger") == 0 || c.find("info_") == 0 || c.find("logic") == 0 || e == Solo.bot) continue
		out += " | " + c + " " + e.GetName() + " " + SoloVecStr(e.GetOrigin())
	}
	return out
}

// Loose cubes on the floor near `pos` (not carried by anyone): the native path search skips them (solo_path_skip -
// they move), so a walk could run straight into one. Its centre must be within the body's height around `pos`.
::SOLO_CUBE_RADIUS <- 22.0   // half a cube's width, a little more (it may lie turned)
::SoloLooseCubes <- function(pos, r) {
	local out = [], held = ("SoloPickEvents" in getroottable()) ? SoloPickEvents.holder : {}
	foreach (cls in SOLO_CUBE_CLASSES) {
		local c = null
		while ((c = Entities.FindByClassnameWithin(c, cls, pos, r + 40)) != null) {
			if (c == SoloUse.held || ((c in held) && held[c] != null)) continue
			local cp = c.GetCenter()
			if (cp.z < pos.z - 8 || cp.z > pos.z + 72 || SoloFlat(cp - pos).Length() > r) continue
			out.append(c)
		}
	}
	return out
}
// a body standing at `pos` would overlap a loose cube
::SoloCubeBlocks <- function(pos) {
	foreach (c in SoloLooseCubes(pos, SOLO_HALF + SOLO_CUBE_RADIUS)) return true
	return false
}
// a loose cube right in front of the body (walking toward `to`)
::SoloCubeAhead <- function(o, to) {
	local f = SoloNorm(SoloFlat(to - o))
	foreach (c in SoloLooseCubes(o, 64.0)) {
		local p = SoloFlat(c.GetCenter() - o), a = SoloDot(p, f)
		if (a > 0 && a < SOLO_HALF + SOLO_CUBE_RADIUS + 12 && fabs(p.x * f.y - p.y * f.x) < SOLO_HALF + SOLO_CUBE_RADIUS) return c
	}
	return null
}
// the loose cube the bot stands on, or null
::SoloCubeUnder <- function(o) {
	foreach (c in SoloLooseCubes(o - Vector(0, 0, 40), SOLO_HALF + SOLO_CUBE_RADIUS + 4)) {
		local dz = o.z - c.GetCenter().z
		if (dz > 6 && dz < 36) return c
	}
	return null
}
// Steer the walking direction around loose cubes on the line to the waypoint `to`: pass a cube in front with the
// body clear of it, on the side the line already leans to. Never wider than the waypoint itself is from the cube
// (a waypoint right beside one is still walked up to).
::SoloCubeAvoid <- function(o, want, to) {
	local spd = want.Length()
	if (spd < 1.0) return want
	local f = want * (1.0 / spd), s = Vector(-f.y, f.x, 0)
	local reach = SoloFlat(to - o).Length() + 8
	local best = null, bestA = 9999.0
	foreach (c in SoloLooseCubes(o, 140.0)) {
		local cp = c.GetCenter(), p = SoloFlat(cp - o), a = SoloDot(p, f), l = SoloDot(p, s)
		if (a < -4 || a > reach) continue
		local C = SOLO_HALF + SOLO_CUBE_RADIUS + 8
		local g = SoloFlat(to - cp).Length()
		if (g < C) C = g
		if (fabs(l) >= C || a >= bestA) continue
		best = { a = a, l = l, C = C }; bestA = a
	}
	if (best == null) return want
	local sg = best.l >= 0 ? -1.0 : 1.0   // pass on the other side of it
	local aim = f * (best.a > 8 ? best.a : 8.0) + s * (best.l + sg * best.C)
	return SoloNorm(aim) * spd
}

// Local wall avoidance: side and forward-diagonal rays at knee height; a wall or corner closer than the body
// (16u) plus a small margin pushes the walking direction away from it so the bot slides past instead of scraping.
::SoloWallNudge <- function(o, want) {
	local spd = want.Length()
	if (spd < 1.0) return want
	local f = want * (1.0 / spd), s = Vector(-f.y, f.x, 0)
	local base = Vector(o.x, o.y, o.z + SOLO_KNEE)
	local push = Vector(0, 0, 0), ents = SoloEntSolidNear(base, 28.0)
	foreach (sg in [1.0, -1.0]) {
		local sd = s * sg
		local rays = [[sd, 21.0], [SoloNorm(sd + f), 28.0]]
		foreach (r in rays) {
			local tr = SoloTrace(base, base + r[0] * r[1], SoloIgnore())
			local frac = tr.hit ? tr.frac : 1.0
			// entity walls and world player clips (railings): the trace goes through them
			if (ents)
				for (local k = 1; k <= 4 && k * 0.25 < frac; k++)
					if (SoloInEntSolid(base + r[0] * (r[1] * k * 0.25), 0.0)) { frac = k * 0.25 - 0.125; break }
			if (frac >= 1.0) continue
			local gap = r[1] * frac
			push = push - sd * ((r[1] - gap) * 9.0)
		}
	}
	if (push.Length() < 0.5) return want
	if (push.Length() > spd * 0.6) push = SoloNorm(push) * (spd * 0.6)
	return SoloNorm(want + push) * spd
}

// Entering a wall portal with an active laser passing through it (diagonal X-jump):
// stand beside the laser near the portal, face the opposite side of the laser beyond the exit portal,
// take a brief straight run-up and jump + hold W straight through (no mid-air steering).
::SoloBotLaserPortalStep <- function(t, m, portal, o, v) {
	local bot = Solo.bot, po = portal.GetOrigin(), pnH = SoloNorm(SoloFlat(portal.GetForwardVector()))
	local plan = null
	if ("laserPortal" in m && m.laserPortal.portal == portal) {
		if (m.laserPortal.phase == "off") return false
		plan = m.laserPortal.plan
	}
	else {
		local lwp = ("path" in m && m.k < m.path.len()) ? m.path[m.k] : null
		if (lwp != null && "laserPlan" in lwp && lwp.portal == portal) plan = lwp.laserPlan
		else plan = SoloPortalLaserPickPlan(portal, o)
		if (plan == null) {
			// Head-height laser (58..72u): walk through crouched
			local lb = SoloPortalLaser(portal)
			if (lb != null) {
				local relZ = lb.z - o.z
				if (relZ > 58.0 && relZ <= 72.0) {
					local dir = SoloNorm(SoloFlat((po - pnH * 48.0) - o))
					SoloBotDriveWish(dir * SOLO_WALK_SPEED, SOLO_IN_DUCK)
					return true
				}
			}
			return false
		}
		m.laserPortal <- { portal = portal, plan = plan, phase = "align", runT = -100.0, jumpT = -100.0, tries = 0 }
		SoloLog(format("portal laser X-jump: entry %s -> img %s -> exit %s (h %.0f, lat %.1f)",
			SoloVecStr(plan.entry), SoloVecStr(plan.image), SoloVecStr(plan.exit), plan.relZ, plan.crossLat))
	}

	local lp = m.laserPortal
	local onGround = SoloOnGround(bot)

	if (lp.phase == "align") {
		local ds = SoloFlat(plan.entry - o), edist = ds.Length()
		if (!onGround) {
			if (edist > 12.0) SoloBotVel(Vector(SoloNorm(ds).x * SOLO_WALK_SPEED, SoloNorm(ds).y * SOLO_WALK_SPEED, v.z))
			else SoloBotVel(Vector(0, 0, v.z))
			return true
		}
		if (edist > 10.0) {
			local sdir = SoloNorm(ds), want = sdir * SOLO_WALK_SPEED
			local ahead = SoloLaserAhead(o, sdir, edist, SoloDot(SoloFlat(v), sdir))
			if (ahead != null && (!("laserJumpT" in m) || t - m.laserJumpT > 0.6)) {
				m.laserJumpT <- t
				if (ahead.relZ > 26.0) SoloBotDuckJump(); else SoloBotJump()
				SoloLog(format("portal laser align jump (dist %.0f, h %.0f)", ahead.dist, ahead.relZ))
				v = bot.GetVelocity()
			}
			SoloBotVel(Vector(want.x, want.y, v.z))
			return true
		}
		// At the take-off spot: face the opposite side of the exit laser and kill sideways momentum before running
		local a = SoloVecAng(plan.dir)
		SoloBotCmd(format("setang 0 %.2f 0", a[1]))
		local hv = SoloFlat(v), fwdSpd = SoloDot(hv, plan.dir)
		local latSpd = (hv - plan.dir * fwdSpd).Length()
		if (latSpd > 35.0 || fwdSpd < -15.0) {
			SoloBotVel(Vector(0, 0, v.z))
			return true
		}
		lp.phase = "run"; lp.runT = t; lp.jumpT = -100.0
	}

	// phase == "run": along the line entry -> image on the ground (sideways error corrected while running), jump
	// so the feet clear the beam just as the hull reaches it, then hold W straight through (no mid-air steering)
	local dir = plan.dir
	if (!onGround) {
		SoloBotDriveWish(dir * SOLO_DRIVE_KEY, plan.duck ? SOLO_IN_DUCK : 0)
		return true
	}
	if (lp.jumpT > 0.0 && t - lp.jumpT > 0.25) {
		// Landed without crossing the portal: take the plan for the side it is on now (going back over the beam
		// to the old start cost several more jumps) and try again
		lp.tries++
		if (lp.tries >= 4) {
			SoloLog("portal laser X-jump: gave up after " + lp.tries + " tries - walking in")
			lp.plan = null; lp.phase = "off"
			return false
		}
		local np = SoloPortalLaserPickPlan(portal, o)
		if (np != null) { lp.plan = np; plan = np }
		lp.phase = "align"; lp.jumpT = -100.0
		SoloLog("portal laser X-jump: landed short at " + SoloVecStr(o) + " - re-aligning at " + SoloVecStr(plan.entry))
		return true
	}
	local side = Vector(-dir.y, dir.x, 0)
	local latErr = SoloDot(SoloFlat(o - plan.entry), side)
	local hspd = SoloDot(SoloFlat(v), dir)
	local span = SoloLaserLineSpan(plan.beamP, o, dir)
	local gap = SoloDot(SoloFlat(o - po), pnH)
	// feet above the beam (+3) from t1 to t2 after take-off: h(t) = vz t - g t^2 / 2
	local clear = plan.relZ + 3.0, vz = SOLO_NATIVE_JUMP_SPEED, g = SOLO_GRAVITY
	local disc = vz * vz - 2.0 * g * (clear > 0.0 ? clear : 0.0)
	local t1 = disc > 0.0 ? (vz - sqrt(disc)) / g : vz / g
	local t2 = disc > 0.0 ? (vz + sqrt(disc)) / g : vz / g
	local go = false
	if (span == null) go = gap <= 24.0
	else go = span.sIn <= (hspd > 0.0 ? hspd : 0.0) * t1 + 2.0 || span.sOut <= 0.0
	if (!go && gap <= 18.0) go = true   // about to walk into the wall beside the portal
	if (lp.jumpT < 0.0 && go) {
		lp.jumpT = t
		SoloLog(format("portal laser X-jump takeoff: spd %.0f, sIn %.0f, sOut %.0f (air reach %.0f), lat %.1f, gap %.0f%s",
			hspd, span == null ? -1.0 : span.sIn, span == null ? -1.0 : span.sOut, hspd * (t2 - t1), latErr, gap,
			plan.duck ? " (crouch)" : ""))
		if (plan.duck) { SoloBotDuckFor(0.95) }
		SoloBotVel(Vector(dir.x * SOLO_WALK_SPEED, dir.y * SOLO_WALK_SPEED, SOLO_NATIVE_JUMP_SPEED))
		return true
	}
	// steer back onto the line while still on the ground
	local corr = -latErr * 6.0
	if (corr > 80.0) corr = 80.0; else if (corr < -80.0) corr = -80.0
	local want = SoloNorm(dir * SOLO_WALK_SPEED + side * corr) * SOLO_WALK_SPEED
	SoloBotVel(Vector(want.x, want.y, v.z))
	return true
}

// Coasting straight out of a laser portal after an X-jump: keep holding W along the straight exit direction
// (no mid-air steering) until landed clear on the opposite side of the exit beam.
::SoloBotLaserCoastTick <- function(t, m, o, v) {
	local bot = Solo.bot, lc = m.laserCoast
	m.lastOrg = o; m.lastCheckPos = o; m.lastCheckT = t; m.wpT0 = t; m.t0 = t
	local onGround = SoloOnGround(bot)
	local beamD = SoloBeamDist2D(lc.beam, o)
	if ((onGround && t - lc.t0 >= 0.12 && beamD >= 28.0) || t - lc.t0 > 1.5) {
		delete m.laserCoast
		SoloLog(format("portal laser X-jump: landed clear at %s (beamD %.0f)", SoloVecStr(o), beamD))
		if (lc.doneAfter || m.k >= m.path.len()) {
			SoloBotMoveDone(true, m.onDone == null ? "봇 도착" : "")
			return
		}
		return
	}
	if (!onGround || t - lc.t0 < 0.12) {
		SoloBotDriveWish(lc.dir * SOLO_DRIVE_KEY, lc.duck ? SOLO_IN_DUCK : 0)
		return
	}
	// Landed slightly close to the beam: step straight onto the safe exit point
	local dir = SoloNorm(SoloFlat(lc.to - o))
	SoloBotVel(Vector(dir.x * SOLO_WALK_SPEED, dir.y * SOLO_WALK_SPEED, v.z))
}

// Crouch-jump feet rise at the top (tests/drive_measure ~60u): the most a ledge raise can ask of the jump in
::SOLO_PORTAL_RAISE_MAX <- 58.0
// A wall portal whose partner (a wall exit) opens just below a ledge: the bot comes out with its feet as far above the
// exit's bottom edge as they were above the entry's, flying, and an airborne body does not step up - it hits the
// ledge's side and drops into whatever is under the exit (mp_coop_laser_crusher: exit 16u above its bottom edge, the
// lift platform's top 17u above the feet 32u out, goo below). How much higher above the entry's bottom edge the feet
// must be when the body crosses (0 = nothing to clear: a floor right at the mouth, no floor out front, or out of reach).
::SoloPortalExitRaise <- function(portal) {
	if (!(portal in SoloPortal.info)) return 0.0
	local k = SoloPortal.info[portal]
	local ex = SoloPortalOfGroup(k.group, 1 - k.idx)
	if (ex == null || !ex.IsValid() || !SoloPortalOpen(ex)) return 0.0
	local en = ex.GetForwardVector()
	// An exit tilted up (an angled launch panel, normal z ~0.5 in mp_coop_paint_speed_fling) throws the body
	// upward clear of what lies in front of it. A jump at the entry only turns into extra climb out of the
	// panel (30 -> 45 degrees there) and puts the arc into the ceiling.
	if (en.z > 0.2 || en.z <= -0.5) return 0.0
	local n = SoloNorm(SoloFlat(en)), eo = ex.GetOrigin(), bottom = eo.z - SOLO_PORTAL_HALF_H
	for (local s = 8.0; s <= 56.0; s += 8.0) {
		local c = eo + n * s
		local f = SoloFindFloor(c.x, c.y, bottom + 80.0, bottom - 64.0)
		if (f == null || SoloInHazard(f)) continue   // a gap (or goo) right out of the mouth: look further out
		if (f.z <= bottom + 2.0) return 0.0           // floor at the mouth: comes out onto it
		local raise = f.z - bottom + 4.0
		return raise <= SOLO_PORTAL_RAISE_MAX ? raise : 0.0
	}
	return 0.0
}

::SoloBotPortalStep <- function(t, m, portal, o, v, boostJump) {
	m.portalInVel <- v
	local bot = Solo.bot, po = portal.GetOrigin(), pn = portal.GetForwardVector()
	local wall = fabs(pn.z) < 0.5
	if (wall && ("SoloPortalLaserPickPlan" in getroottable())) {
		SoloLaserScan(false)
		if (SoloBotLaserPortalStep(t, m, portal, o, v)) return
	}
	local aim = wall ? po - pn * 48 : po   // walk past the plane of a wall portal
	local gap = wall ? SoloDot(SoloFlat(o - po), SoloNorm(SoloFlat(pn))) : 0.0
	// planned lane (SoloPathPortalLanes): keep to the line straight out from the portal at that offset, and get back
	// onto it quickly when off it (aim at a lane point halfway to the wall instead of 48u behind it)
	local lwp = ("path" in m && m.k < m.path.len()) ? m.path[m.k] : null
	if (wall && lwp != null && "lane" in lwp && lwp.portal == portal) {
		local n = SoloNorm(SoloFlat(pn)), side = Vector(-n.y, n.x, 0)
		local err = lwp.lane - SoloDot(SoloFlat(o - po), side)
		aim = po + side * lwp.lane - n * 48
		if (fabs(err) > 2.0 && gap > 24.0) aim = po + side * lwp.lane + n * (gap * 0.5)
	}
	local dir = SoloNorm(SoloFlat(aim - o))
	local speed = wall ? SoloPropulsionMoveSpeed(t, m, o, v, dir, gap, SOLO_WALK_SPEED, false) : SOLO_WALK_SPEED
	// a landing under the exit's panel (SoloBotUnderTick): walk in slowly - the speed out of the exit carries the body
	// away from the panel, and turning it back costs time the fall does not have
	if (wall && lwp != null && lwp.portal == portal && speed > 70.0 && gap < 48.0 && SoloBotUnderExit(portal, lwp.pos) != null)
		speed = 70.0
	local want = dir * speed
	// boosted run on the ground: make up for the friction tick the engine takes off the set velocity
	if (wall && speed > SOLO_WALK_SPEED + 40 && SoloOnGround(bot)) want = dir * SoloGroundSpeedSet(speed)
	// raised wall portal: its bottom edge (centre - SOLO_PORTAL_HALF_H) above a step -> jump in. The jump is
	// sized to clear the edge with margin and started early enough to reach that height at the wall.
	if (wall && SoloOnGround(bot) && (!("pjT" in m) || t - m.pjT > 0.8)) {
		// A wall leaning back (its portal faces a bit up): the bottom edge is lower and nearer than half the portal's
		// height straight down, and the wall comes further out the lower it is. The engine does not step up there - the
		// step ends on the wall's face below the edge, too steep to stand on - so even an edge under SOLO_STEP_UP stopped
		// the walk (report 84, mp_coop_fan: edge 15u up, the bot pushed at the foot of the wall until it gave up).
		local lean = pn.z > 0.05 ? pn.z / SoloFlat(pn).Length() : 0.0
		local need = po.z - SOLO_PORTAL_HALF_H * (lean > 0.0 ? SoloFlat(pn).Length() : 1.0) - o.z
		local footGap = gap - (po.z - o.z) * lean   // to the wall at the feet's height (upright: the portal's plane)
		local leanEdge = need > 0.0 && need * lean > 0.5
		// native: a crouch-jump (feet up ~60u at the top), started where the feet reach the edge at the wall
		// a ledge just above the exit's mouth: cross higher so the feet come out above the ledge's top
		if (!("pexRaise" in m) || m.pexRaise.portal != portal || t - m.pexRaise.t > 0.25)
			m.pexRaise <- { portal = portal, t = t, v = SoloPortalExitRaise(portal) }
		local raise = m.pexRaise.v
		if (need + raise > SOLO_PORTAL_RAISE_MAX) raise = 0.0   // out of the jump's reach: walk in as before
		if (need + raise > SOLO_STEP_UP || leanEdge) {
			local duck = need + raise > SOLO_DUCKJUMP_ABOVE
			local h = (raise > 0.0 ? need + raise : need + 6.0) - (duck ? 18.0 : 0.0), vz = SOLO_NATIVE_JUMP_SPEED
			local disc = vz * vz - 2.0 * SOLO_GRAVITY * (h > 0 ? h : 0.0)
			local tr = disc > 0 ? (vz - sqrt(disc)) / SOLO_GRAVITY : vz / SOLO_GRAVITY
			if (footGap < speed * tr * 0.9 + 16.0) {
				m.pjT <- t
				SoloLog(format("portal jump: edge %.0f above feet, native%s, gap %.0f", need, duck ? " crouch-jump" : " jump", footGap) +
					(lean > 0.0 ? format(", wall leans back %.2f", lean) : "") +
					(raise > 0.0 ? format(", +%.0f to clear a ledge at the exit", raise) : ""))
				if (duck) { SoloBotDuckFor(0.9) }
				SoloBotVel(Vector(want.x, want.y, vz))
				return
			}
		}
		else if (need > SOLO_STEP_UP) {
			local h = need + 14.0
			if (h > 120.0) h = 120.0
			local vz = sqrt(2.0 * SOLO_GRAVITY * h)
			local reach = speed * (vz / SOLO_GRAVITY) * 0.8 + 16.0   // flat distance covered rising
			if (gap < reach) {
				m.pjT <- t
				SoloLog(format("portal jump: edge %.0f above feet, vz %.0f, gap %.0f", need, vz, gap))
				bot.SetVelocity(Vector(want.x, want.y, vz))
				return
			}
		}
	}
	// raised floor portal (on a step/platform up to SOLO_JUMP_UP above our floor - the search links it straight from
	// the low floor, mp_coop_catapult_1): walking in only bumps the step, so jump onto the platform from its edge
	if (!wall && SoloOnGround(bot) && (!("pjT" in m) || t - m.pjT > 0.8)) {
		local need = po.z - o.z
		if (need > SOLO_STEP_UP) {
			// the platform's edge along the way in: the first spot with floor at the portal's height
			local flat = SoloFlat(po - o).Length(), edge = null
			for (local s = 8.0; s <= flat; s += 8.0) {
				local c = o + dir * s
				if (SoloFindFloor(c.x, c.y, po.z + 8, po.z - 8) != null) { edge = s; break }
			}
			if (edge == null) edge = flat
			local duck = need > SOLO_DUCKJUMP_ABOVE
			local h = need + 6.0 - (duck ? 18.0 : 0.0), vz = SOLO_NATIVE_JUMP_SPEED
			local disc = vz * vz - 2.0 * SOLO_GRAVITY * (h > 0 ? h : 0.0)
			local tr = disc > 0 ? (vz - sqrt(disc)) / SOLO_GRAVITY : vz / SOLO_GRAVITY
			if (edge - SOLO_HALF < speed * tr * 0.9 + 16.0) {
				m.pjT <- t
				SoloLog(format("portal jump: floor portal %.0f above feet, native%s, edge %.0f out", need, duck ? " crouch-jump" : " jump", edge))
				if (duck) { SoloBotDuckFor(0.9) }
				SoloBotVel(Vector(want.x, want.y, vz))
				return
			}
		}
	}
	SoloBotVel(Vector(want.x, want.y, v.z))
}

// The linked exit of wall portal `portal` when `land` (the portal waypoint's point) lies behind that exit's plane and
// well below it: a landing under the panel the exit is on (path.nut SoloWallExitUnderLanding), else null
::SoloBotUnderExit <- function(portal, land) {
	if (portal == null || !portal.IsValid() || !(portal in SoloPortal.info) || fabs(portal.GetForwardVector().z) > 0.5) return null
	local k = SoloPortal.info[portal], q = SoloPortalOfGroup(k.group, 1 - k.idx)
	if (q == null || !q.IsValid() || fabs(q.GetForwardVector().z) > 0.5) return null
	local qo = q.GetOrigin()
	if (SoloDot(SoloFlat(land - qo), SoloNorm(SoloFlat(q.GetForwardVector()))) > -4.0 || land.z > qo.z - 80.0) return null
	return q
}
// Out of that exit, falling: crouch (the head gets under the panel's edge sooner), press back toward the landing
// at once - the body slides down the panel's face until it is past the edge - and ease onto it when close.
::SoloBotUnderTick <- function(t, m, o, v) {
	local u = m.under, to = u.to
	m.lastOrg = o; m.lastCheckPos = o; m.lastCheckT = t; m.wpT0 = t; m.t0 = t
	if (v.z < -20.0 && !("fell" in u)) {
		u.fell <- t
		SoloBotDuckFor(1.5)   // (crouched only once off the mouth's floor: ducking there could be undone before landing)
	}
	if (("fell" in u) && SoloOnGround(Solo.bot) && t - u.t0 > 0.15) {
		delete m.under
		SoloLog(format("under: landed at %s, %.0fu from the planned spot", SoloVecStr(o), SoloFlat(to - o).Length()))
		if (fabs(o.z - to.z) > SOLO_JUMP_UP) { SoloBotMoveFail("blocked", "봇: 포탈에서 나와 목표 지점에 착지하지 못함"); return }
		if (m.k >= m.path.len()) { m.viaPortal <- true; SoloBotMoveDone(true, m.onDone == null ? "봇 도착" : "") }
		return
	}
	if (t - u.t0 > 3.0) { delete m.under; SoloBotMoveFail("blocked", "봇: 포탈에서 나와 목표 지점에 착지하지 못함"); return }
	// still in the exit's mouth, standing on the entry side's floor the portal carries over (report 28: pressed back
	// toward the landing from there, the bot walked straight back into the exit and came out at the entry): walk on
	// out, slowly, until the body is off it and falling
	if (!("fell" in u)) {
		SoloBotVel(Vector(u.n.x * 50.0, u.n.y * 50.0, v.z))
		return
	}
	local d = SoloFlat(to - o)
	if (d.Length() > 12.0) SoloBotDriveWish(SoloAirWish(SoloFlat(v), SoloNorm(d) * SOLO_WALK_SPEED), 0)
	else SoloBotAirSteer(to, 0)
}

// The linked exit of `portal` when it faces straight up (a floor portal), else null
::SoloBotUpExit <- function(portal) {
	if (portal == null || !portal.IsValid() || !(portal in SoloPortal.info)) return null
	local k = SoloPortal.info[portal], q = SoloPortalOfGroup(k.group, 1 - k.idx)
	if (q == null || !q.IsValid() || q.GetForwardVector().z < 0.9) return null
	return q
}
// Where to come down after popping out of up-facing exit q: the planned landing (the portal waypoint's point,
// SoloUpPortalLandings) - or, for a waypoint aimed at the entry itself (SoloBotEnterPortal), the side nearest the goal
::SoloBotHopTarget <- function(m, wp, q) {
	local qo = q.GetOrigin()
	if (SoloFlat(wp.pos - qo).Length() < 160 && fabs(wp.pos.z - qo.z) < SOLO_MAX_DROP) return wp.pos
	local next = m.k + 1 < m.path.len() ? m.path[m.k + 1].pos : m.goal
	local best = null, bestD = 0.0
	foreach (f in SoloUpPortalLandings(q)) {
		local d = (next - f).Length()
		if (best == null || d < bestD) { best = f; bestD = d }
	}
	return best != null ? best : qo + q.GetLeftVector() * 56.0
}
// In the air over an up-facing exit: make sure the pop is high enough to clear the rim, set the sideways speed that
// comes down on the landing, and go on along the path once standing there.
::SoloBotHopTick <- function(t, m, o, v) {
	local bot = Solo.bot, h = m.hop, to = h.to
	m.lastOrg = o; m.lastCheckPos = o; m.lastCheckT = t; m.wpT0 = t; m.t0 = t
	// (SoloOnGround also says yes at the top of the pop, where the vertical speed passes 0: only after coming down)
	if (v.z < -20.0) h.fell <- true
	local onGround = ("fell" in h) && SoloOnGround(bot)
	if (onGround && t - h.t0 > 0.15) {
		delete m.hop
		local off = SoloFlat(to - o).Length()
		SoloLog(format("hop: landed at %s, %.0fu from the planned spot", SoloVecStr(o), off))
		m.k++; m.jumped = false
		if (m.k >= m.path.len()) { m.viaPortal <- true; SoloBotMoveDone(true, m.onDone == null ? "봇 도착" : ""); return }
		return
	}
	if (t - h.t0 > 3.0) { delete m.hop; SoloBotMoveFail("blocked", "봇: 바닥 포탈에서 빠져나오지 못함"); return }
	// native: the engine throws the body straight up out of a floor-to-floor pair (300 u/s, no sideways speed) and the
	// air control steers it onto the landing (tests/hop_measure: within 1u at 52-72u out, standing or crouched)
	SoloBotAirSteer(to, 0)
}

// Coming down at sideways speed v with tl seconds left, aimed at landing point wp: is there floor at wp's height all
// the way to where the body would really come down (and a bit beyond), with nothing in between? Then overshooting
// wp is harmless.
::SoloLandingRoom <- function(o, v, tl, wp) {
	local fv = SoloFlat(v)
	if (fv.Length() < 1) return false
	local dir = SoloNorm(fv)
	local land = Vector(o.x + fv.x * tl, o.y + fv.y * tl, wp.z) + dir * SOLO_HALF
	local span = SoloFlat(land - wp).Length()
	local steps = (span / 16.0).tointeger() + 1
	for (local i = 0; i <= steps; i++) {
		local q = wp + (land - wp) * (i.tofloat() / steps)
		local f = SoloFindFloor(q.x, q.y, wp.z + SOLO_STEP_UP + 4, wp.z - SOLO_STEP_UP - 4)
		if (f == null || SoloInHazard(f)) return false
	}
	local a = wp + Vector(0, 0, SOLO_KNEE), b = land + Vector(0, 0, SOLO_KNEE)
	return !SoloTrace(a, b, SoloIgnore()).hit && !SoloSegmentInEntSolid(a, b, 0.0)
}

::SoloBotTickMove <- function(t) {
	local m = SoloBot.move, bot = Solo.bot
	// the bot died (goo, a turret, a course's end disassembly): a dead body standing still is no stuck walk - drop the
	// move quietly (it used to jump, plan again and say "the way is blocked" over the body - mp_coop_fan's end). A full
	// stop: a walk to a spot to shoot from, a reach for a cube and the like die with it (left alone, the fire walk kept
	// the follow waiting forever). A stack run handles the death itself (stack.nut SoloStackTick).
	if (bot.GetHealth() <= 0) {
		SoloLog("bot died mid-move - stopped")
		SoloBotStop()
		return
	}
	if ("portalRun" in m) { SoloPortalRunTick(t, m); return }
	if (bot.GetMoveParent() != null) { m.t0 = t; m.wpT0 = t; m.lastCheckT = t; m.lastOrg = bot.GetOrigin(); return }
	if (SoloBotRideFling(t, m)) return
	local o = bot.GetOrigin(), v = bot.GetVelocity()
	// out of a laser portal after an X-jump: the coast ends the move itself once landed clear of the beam (with the
	// portal as the last waypoint the move used to end mid-air here, still over the beam's line)
	if ("laserCoast" in m && (o - m.lastOrg).Length() <= 72) { SoloBotLaserCoastTick(t, m, o, v); return }
	if (m.k >= m.path.len()) { SoloBotMoveDone(true, m.onDone == null ? "봇 도착" : ""); return }
	local wp = m.path[m.k], last = m.k == m.path.len() - 1
	if (wp.type == "funnel") { SoloBotFunnelTick(t, m, wp); return }   // (funnel.nut; also handles its portal hops)

	// teleported (went through a portal) - also when it happened before we reached the portal waypoint (walking
	// onto a floor portal on the way): skip to after the next portal waypoint, or stop where we came out
	if ((o - m.lastOrg).Length() > 72) {   // (two portals side by side on one wall are ~95u apart)
		local j = m.k
		while (j < m.path.len() && m.path[j].type != "portal" && m.path[j].type != "portal_flight") j++
		local inVel = ("portalInVel" in m) ? " v in " + SoloVecStr(m.portalInVel) : ""
		SoloLog("bot teleported " + SoloVecStr(m.lastOrg) + " -> " + SoloVecStr(o) + (j < m.path.len() ? " (portal " + m.path[j].portal + ")" : " (unplanned)") +
			inVel + " v out " + SoloVecStr(v))
		if ("portalInVel" in m) delete m.portalInVel
		local prevLP = ("laserPortal" in m) ? m.laserPortal : null
		if ("laserPortal" in m) delete m.laserPortal
		if ("laserCoast" in m) delete m.laserCoast
		if ("laserExit" in m) delete m.laserExit
		if (j < m.path.len() && m.path[j].type == "portal_flight") {
			m.k = j
			m.portalFlightT <- t
			::SoloBotGroundT = 0.0
			return
		}
		// popped up out of a floor portal: steer onto the floor beside it (SoloBotHopTick)
		if ("hop" in m) {
			// fell back in (and came out of the other one): the pop did not carry it clear
			delete m.hop
			SoloBotMoveFail("blocked", "봇: 바닥 포탈에서 빠져나오지 못함"); return
		}
		local hopExit = j < m.path.len() && m.path[j].type == "portal" ? SoloBotUpExit(m.path[j].portal) : null
		if (hopExit != null) {
			if ("portalInVel" in m) delete m.portalInVel
			if ("speedRun" in m) delete m.speedRun
			m.k = j
			m.hop <- { t0 = t, qz = hopExit.GetOrigin().z, to = SoloBotHopTarget(m, m.path[j], hopExit) }
			SoloLog("hop: out of up-facing " + hopExit + " v " + SoloVecStr(v) + " -> landing " + SoloVecStr(m.hop.to))
			SoloBotHopTick(t, m, o, v)
			return
		}
		// out of a wall exit on a thin panel, the landing under it (path.nut SoloWallExitUnderLanding)
		local underQ = j < m.path.len() && m.path[j].type == "portal" ? SoloBotUnderExit(m.path[j].portal, m.path[j].pos) : null
		if (underQ != null && prevLP == null) {
			if ("speedRun" in m) delete m.speedRun
			m.k = j + 1
			m.under <- { t0 = t, to = m.path[j].pos, n = SoloNorm(SoloFlat(underQ.GetForwardVector())) }
			SoloLog("under: out of " + underQ + " v " + SoloVecStr(v) + " -> landing " + SoloVecStr(m.under.to))
			SoloBotUnderTick(t, m, o, v)
			return
		}
		// came out of a wall portal after an X-jump over a laser: coast straight along exitDir (no mid-air steering)
		if (prevLP != null && prevLP.plan != null) {
			local pl = prevLP.plan
			m.laserCoast <- { t0 = t, dir = pl.exitDir, duck = pl.duck, to = pl.exit, beam = pl.beamQ,
				doneAfter = (j >= m.path.len() || j + 1 >= m.path.len()) }
			if (j < m.path.len()) m.k = j + 1
			m.lastOrg = o; m.lastCheckPos = o; m.lastCheckT = t; m.wpT0 = t
			SoloLog("portal laser X-jump: through portal -> coasting along " + SoloVecStr(pl.exitDir))
			SoloBotLaserCoastTick(t, m, o, v)
			return
		}
		// came out falling (a floor portal under a ceiling portal = an infinite fall): drop straight down - the
		// walking speed it went in with would carry it a bit sideways on every pass until it fell out of the loop
		local nv = v
		local boosted = j < m.path.len() && ("speedRun" in m) && m.speedRun.speed > SOLO_WALK_SPEED + 40 &&
			(m.path[j].portal.IsValid() && fabs(m.path[j].portal.GetForwardVector().z) < 0.5)
		if (boosted) {
			SoloLog("propulsion: through portal with v " + SoloVecStr(nv))
			SoloPropulsionAfterPortal(m, t, nv)
		} else {
			if ("speedRun" in m) delete m.speedRun
			if (nv.z < -50) {
				// out of a portal facing down: hold over its axis (SoloBotHoldOver)
				local down = null, e = null
				while ((e = Entities.FindByClassnameWithin(e, "prop_portal", o, 90)) != null)
					if (e.GetForwardVector().z < -0.9) down = e
				if (down != null) SoloBotHoldOver(down.GetOrigin(), 1.5)
				else SoloBotVel(Vector(0, 0, nv.z))
			}
		}
		m.lastOrg = o; m.lastCheckPos = o; m.lastCheckT = t; m.wpT0 = t
		if (j >= m.path.len()) { m.viaPortal <- true; SoloBotMoveDone(m.onDone == null, m.onDone == null ? "봇: 포탈로 다른 곳에 나옴" : ""); return }
		m.k = j + 1
		// "enter portal" ping: stopping right as the body came out left it straddling the exit (half of it still in
		// the portal's mouth). Walk on a few steps out of a wall exit onto the floor in front of it.
		if (m.k >= m.path.len() && j < m.path.len() && ("walkOut" in m.path[j])) {
			local out = SoloBotPortalWalkOut(o, m.path[j].walkOut)
			if (out != null) {
				SoloLog("portal enter: walk out of exit -> " + SoloVecStr(out))
				m.path.append({ pos = out, type = "walk", portal = null })
				return
			}
		}
		if (m.k >= m.path.len()) { m.viaPortal <- true; SoloBotMoveDone(true, ""); return }
		return
	}

	if ("hop" in m) { SoloBotHopTick(t, m, o, v); return }
	if ("under" in m) { SoloBotUnderTick(t, m, o, v); return }
	if ("laserCoast" in m) { SoloBotLaserCoastTick(t, m, o, v); return }
	// portal waypoint: aim through the portal (the teleport check above advances past it)
	if (wp.type == "portal" || wp.type == "portal_flight") {
		m.lastOrg = o
		if (t - m.wpT0 > 6.0) {
			// standing right on a floor portal's face and still not through it: the portal is shut in the game though
			// tracked open (report 51) - mark it closed so the next order is not routed into it again
			local q = wp.portal
			if (q.IsValid() && (q in SoloPortal.info) && q.GetForwardVector().z > 0.7 && SoloFlat(o - q.GetOrigin()).Length() < 28.0
				&& fabs(o.z - q.GetOrigin().z) < 6.0 && SoloOnGround(Solo.bot)) {
				SoloPortal.info[q].open = false
				SoloLog("portal " + q + ": the bot stands on its face and is not taken through - taken for closed")
			}
			if (q.IsValid() && (q in SoloLinkedDoors)) SoloLinkedDoorFailed(q)
			SoloBotMoveFail("portal_enter_fail", "봇이 포탈에 못 들어감"); return
		}
		if (!wp.portal.IsValid() || ((wp.portal in SoloPortal.info) && !SoloPortalOpen(wp.portal)) ||
			((wp.portal in SoloLinkedDoors) && !SoloLinkedDoors[wp.portal].open)) {
			SoloBotMoveFail("portal_closed", "봇: 포탈이 닫힘"); return
		}
		SoloBotPortalStep(t, m, wp.portal, o, v, true)
		return
	}
	m.lastOrg = o
	if (wp.type == "gel") { SoloBotGelTick(t, m, wp, o, v); return }
	if (wp.type == "walljump") { SoloBotWallJumpTick(t, m, wp, o, v); return }
	if (wp.type == "propulsion") { SoloBotPropulsionTick(t, m, wp, o, v); return }
	if (wp.type == "longjump") { SoloBotLongjumpTick(t, m, wp, o, v); return }
	if (wp.type == "propfling") { SoloBotPropFlingWp(t, m, wp); return }   // (fling.nut)

	// drop waypoint: the floor below is just past the ledge edge, but the body (32u wide) still rests on the ledge
	// when its centre gets there. Walk on past it until we actually fall; done once we are down at its height.
	// leap / leapjump: the same, across a gap (the landing can be about as high as the take-off)
	local leap = wp.type == "leap" || wp.type == "leapjump"
	if (wp.type == "drop" || leap) {
		local onGround = SoloOnGround(bot)
		// A rising stair can fill the planned drop while the bot is walking to it (mp_coop_catapult_1).
		// Give the floor geometry time to update, then keep the original destination and arrival action.
		if (wp.type == "drop" && onGround && "retry" in m && ::SoloReplanBudget > 0 && SoloFlat(wp.pos - o).Length() < 64) {
			local floorZ = SoloEntFloorZ(wp.pos.x, wp.pos.y, o.z + SOLO_JUMP_UP + 4, wp.pos.z + 24, null)
			if (floorZ != null) {
				if (!("dropChangedAt" in m)) m.dropChangedAt <- t
				SoloBotVel(Vector(0, 0, v.z))
				if (t - m.dropChangedAt >= 0.5) {
					::SoloReplanBudget--
					SoloLog(format("drop floor rose from %.1f to %.1f - re-plan to %s", wp.pos.z, floorZ, SoloVecStr(m.goal)))
					m.retry()
				}
				return
			}
		}
		if ("dropChangedAt" in m) delete m.dropChangedAt
		// (a leap that landed - possibly on a moving platform at another height - counts once we are over the landing)
		local landed = leap && ("leapJumped" in m) && m.leapJumped && onGround && SoloFlat(wp.pos - o).Length() < 64
		// (or came down past it, on its floor: the jump was not braked onto the point - see below)
		local segPrev = m.k > 0 ? m.path[m.k - 1].pos : o
		local past = onGround && fabs(o.z - wp.pos.z) < 40 && SoloFlat(wp.pos - o).Length() < 160 &&
			SoloDot(SoloFlat(o - wp.pos), SoloNorm(SoloFlat(wp.pos - segPrev))) > 0
		// (or fell on past its floor and landed further down: the floor found below was not the one the body lands on -
		// mp_coop_paint_conversion's disassembler shaft: planned -1539, landed -1664, and it walked on the spot for 8 s)
		local deeper = wp.type == "drop" && onGround && o.z < wp.pos.z - 40 && SoloFlat(wp.pos - o).Length() < 160
		if (deeper) SoloLog("drop: landed " + (wp.pos.z - o.z) + "u below the planned floor at " + SoloVecStr(o))
		if (landed || past || deeper || (fabs(o.z - wp.pos.z) < 40 && onGround && (!leap || SoloFlat(wp.pos - o).Length() < 48))) {
			if ("leapJumped" in m) m.leapJumped = false
			if ("leapJumpT" in m) m.leapJumpT = null
			m.k++; m.wpT0 = t; m.jumped = false; m.lastCheckT = t; m.lastCheckPos = o
			if (m.k >= m.path.len()) { SoloBotMoveDone(true, m.onDone == null ? "봇 도착" : ""); return }
			return
		}
		if (t - m.wpT0 > 8.0) { SoloBotMoveFail("cant_drop_down", "봇이 뛰어내리지 못함"); return }
		if (!onGround) {   // falling: no stuck checks
			m.lastCheckT = t; m.lastCheckPos = o
			// a leap that would come down short of the landing: steer onto it for the whole flight, rising too.
			// The steering below only starts once falling past 8u above the landing - on a leap jump up onto a light
			// bridge 15u higher that left ~0.1 s of air control, and a jump taken just after a corner (little speed
			// along the leap) fell into the gap (mp_coop_catapult_2: jumped at -461 for the bridge at -358, fell short).
			// Air control keeps adding speed with the key turned off the motion (SoloAirWish), so it can catch up.
			if (leap && (v.z > 0 || o.z > wp.pos.z)) {
				local ld = SoloNorm(SoloFlat(wp.pos - segPrev))
				local aimL = ld.Length() > 0.5 ? wp.pos + ld * 8.0 : wp.pos
				local toL = SoloFlat(aimL - o), distL = toL.Length()
				local tlL = SoloFallTimeTo(o.z, v.z, wp.pos.z)
				local reachL = distL > 1.0 ? SoloDot(SoloFlat(v), toL * (1.0 / distL)) * tlL : 0.0
				if (distL > 8.0 && reachL < distL) {
					if (!("shortLogK" in m) || m.shortLogK != m.k) {
						m.shortLogK <- m.k
						SoloLog(format("leap: %.0fu short of %s - air steer onto it", distL - reachL, SoloVecStr(wp.pos)))
					}
					SoloBotAirSteer(aimL, 0)
					return
				}
			}
			// steer down onto the landing: walking off a high ledge at walk speed carries far past a narrow target
			// (mp_coop_catapult_2: a 232u drop onto a light bridge 72u out - 0.9 s of fall at 175 is 154u: over the bridge
			// and into the goo). Coming down, set the sideways speed that ends right at the waypoint.
			// Only where coming down further on would be bad: on a wide floor (a gap between two walkways, the landing
			// point just past the edge) slowing down to hit the point was a visible brake in mid-air that cost about
			// half a second per jump (mp_coop_paint_longjump_intro's panel run) - keep the speed there.
			if (v.z < 0 && o.z - wp.pos.z > 8) {
				local tl = SoloFallTime(v.z, o.z - wp.pos.z)
				if (tl > 0.08 && SoloFlat(wp.pos - o).Length() < SoloFlat(v).Length() * tl && SoloLandingRoom(o, v, tl, wp.pos)) {
					if (!("roomLogK" in m) || m.roomLogK != m.k) { m.roomLogK <- m.k; SoloLog("landing: floor beyond " + SoloVecStr(wp.pos) + " - no brake") }
				} else if (tl > 0.08) {
					local need = SoloFlat(wp.pos - o) * (1.0 / tl), cap = SoloFlat(v).Length()
					if (cap < SOLO_WALK_SPEED) cap = SOLO_WALK_SPEED
					if (need.Length() > cap) need = SoloNorm(need) * cap
					SoloBotVel(Vector(need.x, need.y, v.z))   // the engine's air control eases into it by itself
				}
			}
			return
		}
		local prev = m.k > 0 ? m.path[m.k - 1].pos : o
		local dir = SoloNorm(SoloFlat(wp.pos - prev))
		if (dir.Length() < 0.5) dir = SoloNorm(SoloFlat(wp.pos - o))
		local aim = wp.pos + dir * 32
		local want = SoloNorm(SoloFlat(aim - o)) * SOLO_WALK_SPEED
		// at (or past) the aim point and still standing: the ledge reaches further than the floor trace saw - a static
		// prop walkway the world trace does not hit (mp_coop_paint_crazy_box: the broken bts catwalk ran ~40u past the
		// planned drop). Heading for the point itself then flipped the direction every tick around it (a twitch on the
		// spot) until the stuck check gave up. Keep walking on along the drop direction, steering back onto its line.
		local along = SoloDot(SoloFlat(aim - o), dir)
		if (along < 16.0) {
			local side = SoloFlat(aim - o) - dir * along
			want = SoloNorm(dir * 64.0 + side) * SOLO_WALK_SPEED
		}
		// over the drop point but still standing (the box hangs on the ledge, e.g. after walking along its edge):
		// step out toward the open side - the way with no floor and nothing in the way, closest to the planned one
		if (wp.type == "drop" && SoloFlat(wp.pos - o).Length() < 14.0) {
			local best = null, bestDot = -2.0
			for (local a = 0; a < 360; a += 45) {
				local r = a * PI / 180.0, od = Vector(cos(r), sin(r), 0)
				local q = o + od * 28
				if (SoloFindFloor(q.x, q.y, o.z + 4, o.z - SOLO_STEP_UP - 4) != null) continue
				if (SoloTrace(o + Vector(0, 0, SOLO_KNEE), q + Vector(0, 0, SOLO_KNEE), SoloIgnore()).hit) continue
				local dt = od.Dot(dir)
				if (dt > bestDot) { bestDot = dt; best = od }
			}
			if (best != null) want = best * SOLO_WALK_SPEED
		}
		// leapjump: jump at the edge (no floor a body-half ahead)
		// (once per waypoint: on a rising platform there is "no floor ahead" all the way up - it jumped again and again)
		// Standing at the edge without speed (the leap starts right where the bot stopped - mp_coop_catapult_2's light
		// bridge, a 91u gap): a jump from a standstill drops into the gap. Back off along the leap for a run-up first.
		if (wp.type == "leapjump" && !(("leapJumped" in m) && m.leapJumped) && SoloOnGround(bot)) {
			local runUp = ("leapRunUpK" in m) && m.leapRunUpK == m.k
			if (!runUp && SoloDot(SoloFlat(v), dir) < 120 &&
				SoloFindFloor(o.x + dir.x * 18, o.y + dir.y * 18, o.z + 4, o.z - SOLO_STEP_UP - 4) == null) {
				m.leapRunUpK <- m.k
				m.leapRunUpT <- t
				m.leapRunUpFrom <- o
				SoloLog("leap: at the edge without speed - back off for a run-up " + SoloVecStr(o))
				runUp = true
			}
			if (runUp && ("leapRunUpFrom" in m) && m.leapRunUpFrom != null) {
				local back = o - dir * 20
				if (SoloFlat(o - m.leapRunUpFrom).Length() < 40 && t - m.leapRunUpT < 0.8 &&
					SoloFindFloor(back.x, back.y, o.z + 4, o.z - SOLO_STEP_UP - 4) != null) {
					SoloBotVel(Vector(-dir.x * SOLO_WALK_SPEED, -dir.y * SOLO_WALK_SPEED, v.z))
					m.lastCheckT = t; m.lastCheckPos = o
					return
				}
				m.leapRunUpFrom = null
			}
		}
		if (wp.type == "leapjump" && !(("leapJumped" in m) && m.leapJumped) && SoloOnGround(bot) &&
			SoloFindFloor(o.x + dir.x * 18, o.y + dir.y * 18, o.z + 4, o.z - SOLO_STEP_UP - 4) == null) {
			// a real jump input (keeps the running momentum, plays the jump) - setting the velocity outright
			// snapped the bot forward off the ground like a shove
			m.leapJumped <- true
			m.leapJumpT <- t
			SoloLog("leap: jump at the edge " + SoloVecStr(o))
			SoloBotCmd(format("setang 0 %.2f 0", SoloVecAng(SoloFlat(want))[1]))
			SoloBotCmd("+jump")
			SoloSysLater(0.1, function() { SoloBotCmd("-jump") })
			m.lastCheckT = t; m.lastCheckPos = o
			return
		}
		// the jump input did not take (still standing at the edge): push off directly
		if (wp.type == "leapjump" && ("leapJumpT" in m) && m.leapJumpT != null && t - m.leapJumpT > 0.25) {
			m.leapJumpT = null
			if (SoloFindFloor(o.x + dir.x * 18, o.y + dir.y * 18, o.z + 4, o.z - SOLO_STEP_UP - 4) == null) {
				SoloLog("leap: jump input missed - push off " + SoloVecStr(o))
				SoloBotNativeJump(false)
				m.jumpT <- t
				return
			}
		}
		SoloBotVel(Vector(want.x, want.y, v.z))
		// face the way we actually move (quicker on a leap: a jump taken looking off to the side reads as a shove)
		if (leap) {
			if (SoloBot.act == null && t - SoloBot.lastFaceT > 0.1) {
				SoloBot.lastFaceT = t
				SoloLook.want = null
				SoloBotCmd(format("setang 0 %.2f 0", SoloVecAng(SoloFlat(want))[1]))
			}
		}
		else if (SoloBot.act == null && !SoloLaserHoldsView()) SoloBotFaceYaw(SoloVecAng(dir)[1])
		// pushed for a while without falling: something (a clip) keeps us on the ledge
		if (t - m.lastCheckT > 1.5) {
			if ((SoloFlat(o - m.lastCheckPos)).Length() < 6.0) {
				SoloLog("bot can't get off the ledge at " + SoloVecStr(o) + " toward " + SoloVecStr(wp.pos) + SoloStuckWhy(o, wp.pos))
				// an invisible clip usually runs along a whole stretch of the edge: mark it wide and try elsewhere
				local sd = Vector(-dir.y, dir.x, 0)
				foreach (k in [0.0, 1.0, -1.0]) SoloMarkBlockedLedge(o + dir * 24 + sd * (56 * k))
				if (!("ledgeTries" in SoloBot)) SoloBot.ledgeTries <- 0
				if (SoloBot.ledgeTries < 3 && (m.onDone == null || "retry" in m)) {
					SoloBot.ledgeTries++
					if (m.onDone == null) SoloBotGoTo(m.goal); else m.retry()
				}
				else SoloBotMoveFail("cant_drop_down", "봇: 길이 막혀 있음 (닫힌 문일 수 있음)")
				return
			}
			m.lastCheckT = t; m.lastCheckPos = o
		}
		return
	}

	local d = SoloFlat(wp.pos - o), dist = d.Length()
	local precise = "arrive" in wp
	local arrive = precise ? wp.arrive : (last ? SOLO_ARRIVE_DIST : 18.0)
	// turning at a corner waypoint: only cut it short when the line from here to the next waypoint is clear for the
	// whole body; otherwise walk on to the waypoint itself (cutting early is what scraped the corner)
	if (!last && dist < arrive && dist > 5.0 && m.path[m.k + 1].type == "walk") {
		if (!("nearK" in m) || m.nearK != m.k) { m.nearK <- m.k; m.nearT <- t }
		local nx = m.path[m.k + 1].pos
		if (t - m.nearT < 0.6 && !SoloClearBetweenW(Vector(o.x, o.y, wp.pos.z), nx, 0, SOLO_HALF + 12)) arrive = 5.0
	}
	if (dist < arrive && fabs(wp.pos.z - o.z) < (precise ? 20 : 56)) {
		m.k++; m.wpT0 = t; m.jumped = false
		if (m.k >= m.path.len()) { SoloBotMoveDone(true, m.onDone == null ? "봇 도착" : ""); return }
		return
	}
	if (t - m.t0 > 45.0 || t - m.wpT0 > 8.0) { SoloBotMoveFail("blocked", "봇 이동 시간 초과"); return }

	// jump edges: jump when close to the step
	if (wp.type == "jump" && !m.jumped && dist < 44 && SoloOnGround(bot)) {
		m.jumped = true
		m.jumpT <- t   // (SoloBotMidJump: the key is in, the body leaves the ground next tick)
		// something low overhead (a light bridge: an entity floor 40-140u above us): jump crouched (36u hull)
		local low = SoloEntFloorZ(o.x, o.y, o.z + 140, o.z + 40, null) != null || SoloEntFloorZ(wp.pos.x, wp.pos.y, wp.pos.z + 120, wp.pos.z + 30, null) != null
		// a native jump lifts the feet ~43u (tests/drive_measure): only a step up close to that needs the legs pulled up (crouch-jump)
		if (low || wp.pos.z - o.z > SOLO_DUCKJUMP_ABOVE) SoloBotDuckJump(); else SoloBotJump()
		v = bot.GetVelocity()   // keep the jump: the steering below writes v.z back
	}

	// jump over active laser beams on the walking path before getting hit
	if (wp.type == "walk" && !("plate" in wp) && ("SoloLaserScan" in getroottable())) {
		SoloLaserScan(false)
		local ljt = ("laserJumpT" in m) ? m.laserJumpT : -100.0
		if (SoloOnGround(bot) && t - ljt > 0.6) {
			local dir0 = SoloNorm(d)
			local beam = SoloLaserAhead(o, dir0, dist, SoloDot(SoloFlat(v), dir0))
			if (beam != null) {
				m.laserJumpT <- t
				local low = SoloEntFloorZ(o.x, o.y, o.z + 140, o.z + 40, null) != null
				if (low || beam.relZ > 26.0) SoloBotDuckJump(); else SoloBotJump()
				SoloLog(format("bot jump over laser (dist %.0f, h %.0f)", beam.dist, beam.relZ))
				v = bot.GetVelocity()
			}
		}
	}

	// stepping onto a faith plate: once it throws the bot, let go (fallback if the catapult output did not arrive)
	// Not "off the ground" too: on the launch tick the body is still at floor height (SoloOnGround's trace hits), and
	// writing the walking velocity then threw away the plate's sideways speed - the bot flew off along its walking
	// direction instead of the arc (catapult_catch: into the goo). Ride it from here; landing ends the move.
	if (("plate" in wp) && v.z > 150 && !m.jumped) {
		if (::SoloBotFlung == 0.0) {
			::SoloBotFlung = t; ::SoloBotThrowT = t; ::SoloBotGroundT = 0.0
			SoloBotThrowStart(o)
			SoloLog("bot thrown by a faith plate at " + SoloVecStr(o) + " v " + SoloVecStr(v) + " (before the catapult output)")
		}
		m.lastOrg = o; m.lastCheckPos = o; m.lastCheckT = t; m.wpT0 = t; m.t0 = t
		return
	}
	if ("plate" in wp) dist = dist > 60 ? dist : 60.0   // no slowing down on the plate: walk on over it
	local speed = (last && dist < 48) ? SOLO_WALK_SPEED * (0.35 + 0.65 * dist / 48) : SOLO_WALK_SPEED
	local dir = SoloNorm(d)
	if (wp.type == "walk" && !("plate" in wp) && m.useGel) {
		local brake = true
		if (!last) {
			local next = m.path[m.k + 1]
			if (next.type == "walk") brake = SoloDot(dir, SoloNorm(SoloFlat(next.pos - wp.pos))) < 0.95
			else if (next.type == "portal" && next.portal.IsValid() && fabs(next.portal.GetForwardVector().z) < 0.5)
				brake = SoloDot(dir, next.portal.GetForwardVector()) > -0.95
		}
		speed = SoloPropulsionMoveSpeed(t, m, o, v, dir, dist, speed, brake)
	}
	local want = dir * speed
	// thrown up by something else (a fling trigger) this very tick: still "on the ground" by the trace, but the
	// walking velocity must not replace the throw's sideways speed
	if (SoloOnGround(bot) && !(v.z > 150 && !m.jumped)) {
		// up on a loose cube (a stuck-jump climbs one that blocks the way - and that is how it gets crossed) with the
		// waypoint down off it: walk on toward the waypoint at full speed, over the cube and down its other side. Only
		// when the waypoint lies right under our feet (it twitched and jumped on the spot, mp_coop_fan) step off the
		// side we are on instead.
		local under = SoloCubeUnder(o)
		if (under != null && wp.pos.z < o.z - 12) {
			local away = SoloNorm(SoloFlat(o - under.GetCenter()))
			local g = SoloNorm(d)
			want = (dist > SOLO_HALF + SOLO_CUBE_RADIUS || away.Length() < 0.5 ? g : away) * SOLO_WALK_SPEED
		}
		else want = SoloCubeAvoid(o, want, wp.pos)
		if (dist > 24) want = SoloWallNudge(o, want)
		SoloBotVel(Vector(want.x, want.y, v.z))
	}
	else {
		// limited air control: steer horizontal velocity toward target
		local h = SoloFlat(v), dv = want - h
		local maxStep = 12.0
		if (dv.Length() > maxStep) dv = SoloNorm(dv) * maxStep
		SoloBotVel(Vector(want.x, want.y, v.z))   // the engine's own air control
	}

	// look where we're going (cosmetic + so the bot's view isn't stale), unless aiming - turned smoothly by SoloLookTick.
	// Not right at the waypoint: the way to it swings around there and the head would wobble.
	local fd = SoloFlat(d)
	if (SoloBot.act == null && !("keepFacing" in m) && !SoloLaserHoldsView()) {
		if (fd.Length() > 12.0) SoloBotFaceYaw(SoloVecAng(fd)[1])
		else if (SoloLook.want != null && t - SoloLook.wantT < SOLO_LOOK_HOLD) SoloLook.wantT = t   // keep turning on
	}
	else SoloLook.want = null

	// stuck detection: every 0.5 s we must have progressed (not while in the air: falls move vertically)
	if (!SoloOnGround(bot)) { m.lastCheckT = t; m.lastCheckPos = o }
	else if (t - m.lastCheckT > 0.5) {
		local progressed = (SoloFlat(o - m.lastCheckPos)).Length()
		m.lastCheckT = t; m.lastCheckPos = o
		// right at the opening of the bot's exit tube: no jumping - the exit-lift tick puts it inside instead
		local atTube = ("SoloExitLift" in getroottable()) && SoloExitLift.target != null
			&& SoloFlat(o - SoloExitLift.target.floor).Length() < 100
		if (progressed < 6.0 && atTube) { /* wait for SoloExitLiftTick */ }
		else if (progressed < 6.0) {
			// the destination itself overlaps a loose cube and we are pressed against it: a body cannot stand there
			if (last && dist < 48 && fabs(wp.pos.z - o.z) < 40 && SoloCubeBlocks(wp.pos)
				&& (SoloCubeAhead(o, wp.pos) != null || SoloCubeUnder(o) != null)) {
				// the destination is right against the cube (a body cannot stand there): this is as close as it gets
				SoloLog("bot: a cube sits at the destination - stopping beside it at " + SoloVecStr(o))
				SoloBotMoveDone(true, m.onDone == null ? "봇 도착" : "")
				return
			}
			// a precise stop whose caller measures again from wherever the body ends up (the laser slide): pressed
			// against a wall this close to it is as far as it goes - not a blocked path (mp_coop_fan: 4u short, the
			// "path blocked" chat came and then the beam was bent right from there)
			if (last && ("nearOk" in wp) && dist <= wp.nearOk && fabs(wp.pos.z - o.z) < 24) {
				SoloLog(format("bot: stopped %.0fu short of the destination against something - close enough", dist))
				SoloBotMoveDone(true, m.onDone == null ? "봇 도착" : "")
				return
			}
			if (!m.jumped) { m.jumped = true; SoloBotJump(); SoloLog("bot stuck -> jump") }
			else if (wp.type == "jump" && !("duckTried" in m)) { m.duckTried <- true; SoloBotDuckJump() }
			else if (last && !precise && wp.type == "walk" && dist < 40 && fabs(wp.pos.z - o.z) < 24) {
				// pressed against an invisible clip/edge right next to the destination: that is "arrived"
				SoloBotMoveDone(true, m.onDone == null ? "봇 도착" : "")
				return
			}
			else if (SoloHumanInTheWay(o, wp.pos)) {
				// the human is standing in the way: not an obstacle to plan around - ask them to step aside and keep
				// trying (give up only after ~15 s)
				if (!("humanT" in m)) { m.humanT <- t; SoloBrief("player_blocking") }
				if (t - m.humanT > 15.0) { SoloBotMoveFail("blocked", "봇: 앞이 막혀서 포기"); return }
				SoloHud("봇이 지나가게 비켜 주세요", 1.0)
				m.jumped = true; m.stuckChecks = 0
			}
			else if (++m.stuckChecks >= 2) {
				SoloLog("bot stuck at " + SoloVecStr(o) + " heading to wp " + m.k + " " + SoloVecStr(wp.pos) + " (" + wp.type + ")" + SoloStuckWhy(o, wp.pos))
				// mark the whole width in front of us (a closed door is ~128u wide), not just one spot
				local fw = SoloNorm(SoloFlat(wp.pos - o)), side = Vector(-fw.y, fw.x, 0)
				// (carrying a cube: the cube itself is what usually catches - mark just the one spot)
				local wide = SoloUse.held == null ? [0.0, 1.0, -1.0] : [0.0]
				foreach (k in wide) SoloMarkBlocked(o + fw * 24 + side * (56 * k))
				if (::SoloReplanBudget > 0 && (m.onDone == null || "retry" in m)) {   // re-plan from where we are (limited)
					::SoloReplanBudget--
					if (m.onDone == null) SoloBotGoTo(m.goal); else m.retry()
				} else SoloBotMoveFail("blocked", "봇: 길이 막혀 있음 (닫힌 문일 수 있음)")
			}
		} else m.stuckChecks = 0
	}
}

::SoloBotTickAct <- function(t) {
	local a = SoloBot.act
	if (t < a.t) return
	if (a.phase == "aim") {
		local gun = SoloGunOf(Solo.bot)
		if (gun == null) { SoloBot.act = null; SoloHud(SoloBriefMsg("no_gun", "봇이 포탈건을 가지고 있지 않음"), 1.5); SoloLog("bot fire #" + a.idx + ": no gun any more - shot dropped"); return }
		// aimed a moment ago from where the eye was then: a bot on the move has walked on since (mp_coop_laser_2: a shot
		// fired walking landed 28u off the ping, 4.4 degrees off). Check where the shot would meet the surface now and
		// aim again - from where the eye will be when the new angle takes - until it lands on the spot (a few ticks at most)
		local eye = Solo.bot.EyePosition(), off = SoloFireAimOff(eye, SoloEyeDir("bot"), a.pos, a.normal)
		local reaims = "reaims" in a ? a.reaims : 0
		if (off > 6.0 && reaims < 5) {
			a.reaims <- reaims + 1
			local v = Solo.bot.GetVelocity(), ang = SoloVecAng(a.pos - (eye + v * 0.05))
			SoloBotCmd(format("setang %.3f %.3f 0", ang[0], ang[1]))
			SoloLog(format("bot fire #%d: aim %.0fu off the target - aiming again (speed %.0f)", a.idx, off, SoloFlat(v).Length()))
			a.t = t + 0.03
			return
		}
		SoloLog(format("bot fire #%d: eye=%s ang=%s target=%s", a.idx, SoloVecStr(Solo.bot.EyePosition()), SoloVecStr(SoloEyeAngles("bot")), SoloVecStr(a.pos)))
		SoloPortalExpect(Solo.bot, a.idx)
		a.eye <- Solo.bot.EyePosition()
		EntFireByHandle(gun, a.idx == 0 ? "FirePortal1" : "FirePortal2", "", 0, null, null)
		a.firedAt = t
		a.phase = "verify"; a.t = t + 0.5
	} else if (a.phase == "verify") {
		// success = this gun's portal #idx was (re)placed after the shot. Position may differ from the
		// crosshair because of the game's placement correction; only sanity-check the distance.
		local gun = SoloGunOf(Solo.bot)
		local p = SoloPortalOf(Solo.bot, a.idx)
		if (p == null) {
			// tracking missed it (e.g. a portal entity created by this very shot): claim an unknown open portal near the target
			local e = null
			while ((e = Entities.FindByClassnameWithin(e, "prop_portal", a.pos, 160)) != null) {
				if (e in SoloPortal.info || e.GetOrigin().Length() < 1) continue
				SoloPortal.info[e] <- { group = SoloLinkageOf(Solo.bot), idx = a.idx, open = true, placedAt = t, firer = Solo.bot }
				SoloLog("verify: claimed untracked portal " + e + " as group " + SoloLinkageOf(Solo.bot) + " #" + a.idx)
				p = e; break
			}
		}
		local ok = p != null && SoloPortal.info[p].open && SoloPortal.info[p].placedAt >= a.firedAt - 0.02
			&& (p.GetOrigin() - a.pos).Length() < 256
		// re-shooting onto the spot the portal already occupies produces no "moved" event
		if (!ok && p != null && SoloPortal.info[p].open && (p.GetOrigin() - a.pos).Length() < 48) ok = true
		local msg = "포탈 " + (a.idx + 1) + " 생성", failKey = null
		if (!ok) {
			// tell "something is in the way" (glass between rooms ...) apart from "this surface takes no portals"
			local eye = ("eye" in a) ? a.eye : Solo.bot.EyePosition()
			local tr = SoloTrace(eye, a.pos, Solo.bot)
			local blocked = tr.hit && (tr.pos - a.pos).Length() > 24
			msg = blocked ? "봇 위치에서 그곳이 막혀 있음 (유리·벽)" : "포탈을 놓을 수 없는 표면"
			failKey = blocked ? "not_visible" : "no_portal_surface"
		}
		SoloHud(msg, 1.5)
		SoloLog("bot fire #" + a.idx + " ok=" + ok + (p ? " portal@" + SoloVecStr(p.GetOrigin()) : ""))
		if (ok) ::SoloLastSlotFired = a.idx
		SoloBot.act = null
		// the line looked clear, but the shot did not open the portal at the target: the game's own shot says it is
		// hidden from here after all - walk to a spot elsewhere that sees it and shoot once more
		local near = ok && p != null && (p.GetOrigin() - a.pos).Length() < 64
		// the map's placement helper (info_placement_helper, radius up to 96) pulled the portal onto its own spot: any shot
		// near it opens there, the human's too (mp_coop_tbeam_end: a ping 68u from the helper at (81 -576 128)) - a hit
		if (!near && ok && p != null) {
			local h = null
			while ((h = Entities.FindByClassnameWithin(h, "info_placement_helper", a.pos, 96)) != null)
				if ((h.GetOrigin() - p.GetOrigin()).Length() < 4.0) { near = true; SoloLog("fire: placed on the map's helper at " + SoloVecStr(h.GetOrigin())); break }
		}
		// (once per order - also after a walk to a spot to shoot from: a miss from there went unnoticed and the next
		// order shot again from the same spot)
		if (!near && "ping" in a && !("missRetry" in a.ping)) {
			local idx = a.idx, ping = a.ping, aimAt = a.pos + a.normal * 1.5
			ping.missRetry <- true
			ping.fireFromTries <- ("fireFromTries" in ping ? ping.fireFromTries : 0) + 1
			SoloLog("fire: the shot missed the target - looking for another spot to shoot from")
			SoloHud("봇: 다른 자리에서 다시 쏘기", 1.2)
			SoloFireKeepMove(ping)
			if (::SoloShotEngine == true) SoloFireSpotNative(idx, ping, aimAt, Solo.bot.GetOrigin())
			else {
				local spot = SoloFireSpot(aimAt, Solo.bot.GetOrigin())
				if (spot != null) SoloFireGo(idx, ping, spot, null); else SoloFireResume(ping)
			}
		} else {
			if (failKey != null) SoloBrief(failKey)   // (not when shooting again from elsewhere: a long walk there says fire_relocate)
			SoloFireResume(null)
		}
	}
}

// Catapults (aerial faith plates and the maps' fling triggers): once one throws the bot, it rides the arc - no
// steering toward the move's goal in the air (that bent the trajectory), no "teleported" misreading of the fast
// flight. After landing the move goes on to its goal (re-planned from where it came down) unless it is already there.
::SoloCatapultsHooked <- false
::SoloBotFlung <- 0.0   // time of the last throw, while riding it
::SoloBotThrowT <- 0.0  // time of the last throw (kept)
::SoloBotGroundT <- 0.0 // riding: since when the bot is on the ground and slow
::SoloOnCatapulted <- function(who) {
	if (who != Solo.bot) return
	::SoloBotFlung = Time(); ::SoloBotThrowT = Time(); ::SoloBotGroundT = 0.0
	SoloBotThrowStart(Solo.bot.GetOrigin())
	SoloLog("bot thrown by a catapult at " + SoloVecStr(Solo.bot.GetOrigin()))
}
// The current throw: where it started, and whether it goes straight up (decided once a moment after the throw)
// portal = shot up out of a floor portal (SoloBotPortalThrowTick); returnTo = after a button pressed in flight, steer
// back over where it rose from (SoloBotThrowReturnTick); reachOrg = the spot a rise was already ridden from for a press
::SoloBotThrow <- { org = null, vertical = null, steerTo = null, portal = false, returnTo = null, reachOrg = null }
::SoloBotThrowStart <- function(o) {
	// thrown again from the same spot while already steering off it: keep the spot to steer to
	local same = SoloBotThrow.org != null && SoloFlat(o - SoloBotThrow.org).Length() < 24
	SoloBotThrow.org = o; SoloBotThrow.vertical = null; SoloBotThrow.portal = false; SoloBotThrow.returnTo = null
	if (!same) { SoloBotThrow.steerTo = null; SoloBotThrow.reachOrg = null }
}
// Does a straight rise from o0 (body at o, speed v) bring the eyes within reach of the button armed for a press in
// flight (SoloUse.reach)? Report 50, mp_coop_fling_1: shot up out of the human's floor portal 81u beside a pedestal
// button, the rise passed it within reach anyway - but the press waited as a walk, so the bot steered off the portal
// toward the button's spot, pressed on the way and came down beside the portal, out of the loop the human was using to
// carry it on to the second button.
::SoloThrowRiseReaches <- function(o0, o, v) {
	local r = SoloUse.reach
	if (r == null || !r.btn.IsValid() || Time() > r.until || v.z <= 0) return false
	local c = r.btn.GetCenter(), horiz = SoloFlat(c - o0).Length(), reach = SOLO_REACH - 8.0
	if (horiz >= reach) return false
	local eyeTop = o.z + v.z * v.z / (2.0 * SOLO_GRAVITY) + (Solo.bot.EyePosition().z - o.z)
	if (eyeTop < c.z - sqrt(reach * reach - horiz * horiz)) return false
	local tr = SoloTrace(Vector(o0.x, o0.y, c.z), c, Solo.bot)
	return !tr.hit || (tr.pos - c).Length() < 24
}
// Thrown straight up by a faith plate (mp_coop_bridge_catch): the arc comes back down onto the same plate, which
// throws it up again - it never "lands", so a move given meanwhile ("착지하면 이동") waited forever and the bot bounced
// on and on. With a move waiting, steer sideways in the air like a player would, onto the floor just off the plate on
// the goal's side (or the goal itself when that is that close); the waiting move starts from there once it lands.
// Only for a vertical throw: an arc aimed somewhere is ridden untouched (steering bent it off its landing).
::SOLO_PLATE_STEP_OFF <- 112.0
::SoloBotSteerOffThrow <- function(t, dest) {
	local s = SoloBotThrow, o0 = s.org
	if (o0 == null || SoloFunnelInside(Solo.bot) != null) return
	local bot = Solo.bot, o = bot.GetOrigin(), v = bot.GetVelocity()
	if (s.vertical == null) {
		if (t - ::SoloBotThrowT < 0.1) return
		s.vertical = SoloFlat(v).Length() < 60.0 && SoloFlat(o - o0).Length() < 32.0
		if (!s.vertical) return
	}
	if (!s.vertical) return
	if (s.steerTo == null) {
		// the rise itself passes the button to press: ride it straight (once from a spot - a miss steers off next time)
		if (s.reachOrg == null && SoloThrowRiseReaches(o0, o, v)) {
			s.vertical = false; s.reachOrg = o0
			SoloLog("vertical throw at " + SoloVecStr(o0) + ": the rise passes the button within reach - riding it straight")
			return
		}
		local d = SoloFlat(dest - o0), dist = d.Length()
		if (dist < 48.0) { s.vertical = false; return }   // the goal is the plate itself: ride on
		local dir = SoloNorm(d)
		foreach (r in [SOLO_PLATE_STEP_OFF, 96.0, 136.0, 80.0]) {
			if (dist <= r) { s.steerTo = Vector(dest.x, dest.y, dest.z); break }
			local p = o0 + dir * r, f = SoloFindFloor(p.x, p.y, o0.z + 32, o0.z - 48)
			if (f != null) { s.steerTo = f; break }
		}
		if (s.steerTo == null) {
			s.vertical = false
			SoloLog("vertical throw: no floor beside the plate at " + SoloVecStr(o0) + " toward " + SoloVecStr(dest) + " - riding on")
			return
		}
		SoloLog("vertical throw at " + SoloVecStr(o0) + " with a move waiting: steering off the plate to " + SoloVecStr(s.steerTo))
		SoloHud("봇: 발사대에서 비켜 내려옴", 1.2)
	}
	local d = SoloFlat(s.steerTo - o), dist = d.Length()
	local want = dist < 4.0 ? Vector(0, 0, 0) : SoloNorm(d) * (dist * 2.0 < SOLO_WALK_SPEED ? dist * 2.0 : SOLO_WALK_SPEED)
	local h = SoloFlat(v), dv = want - h, maxStep = 8.0
	if (dv.Length() > maxStep) dv = SoloNorm(dv) * maxStep
	SoloBotVel(Vector(want.x, want.y, v.z))
}
// A throw that comes down in goo or a deadly pit (report 29, mp_coop_catapult_wall_intro: the plate's arc through the
// human's wall portal came out of their ceiling portal and fell just short of their ledge, into the goo, twice): the
// arc is no longer ridden untouched - the bot steers in the air like a player would, onto the nearest safe floor it
// can still reach (the human's own ledge first). Only for an arc that would end in a hazard: a good arc stays as it is.
::SoloThrowRescue <- { checkT = 0.0, target = null, lastOrg = null, done = false }
::SOLO_RESCUE_AIR_ACCEL <- 760.0   // a little under the measured ~875 u/s^2 (the key is turned off the motion at times)
// Where the arc from (o, v) first meets something: { pos, hazard } (null: still flying after 3 s)
// Is there a hazard box over floor f, up to zTop? (the goo's hurt box floats above the goo's floor: the floor point
// itself is outside it.) 24u around: the arc is traced from the body's centre, which runs on under a ledge the body's
// side has already met (catapult_wall_bridge: the centre came down at x -575, the box ends at the ledge, -560)
::SoloHazardOver <- function(f, zTop) {
	foreach (h in SoloPath.hazards)
		if (f.x > h.mins.x - 24.0 && f.x < h.maxs.x + 24.0 && f.y > h.mins.y - 24.0 && f.y < h.maxs.y + 24.0 && h.maxs.z > f.z - 16.0 && h.mins.z < zTop)
			return true
	return SoloInHazard(f + Vector(0, 0, 4))
}
::SoloThrowArcEnd <- function(o, v) {
	local p = o, vel = Vector(v.x, v.y, v.z), dt = 0.05
	for (local i = 0; i < 60; i++) {
		local nv = Vector(vel.x, vel.y, vel.z - SOLO_GRAVITY * dt)
		local np = p + (vel + nv) * (0.5 * dt)
		local tr = SoloTrace(p, np, Solo.bot)
		if (tr.hit) {
			// a floor ends the arc there; a wall (a ledge's side met below its top) only stops the sideways motion -
			// the body slides down it, onto whatever is below (the goo under the door ledge, catapult_wall_bridge)
			local back = tr.pos - SoloNorm(np - p) * 2.0
			local f = SoloFindFloor(back.x, back.y, back.z + 2.0, back.z - 4096.0)
			if (f != null && back.z - f.z < 6.0) return { pos = f, hazard = SoloHazardOver(f, back.z) }
			return { pos = f != null ? f : tr.pos, hazard = f == null || SoloHazardOver(f, back.z) }
		}
		// a light bridge hanging down as a wall (TraceLine does not see it): the arc ends on it, not in the goo
		// below - the human put it there to stop the throw. Steering waits until the bot has hit it.
		if (SoloThrowHitsWallBridge(p, np)) return { pos = np, hazard = false }
		if (SoloInHazard(np)) return { pos = np, hazard = true }
		p = np; vel = nv
	}
	return null
}
// Does the segment a->b cross a (near) vertical light bridge? (64 wide, from its origin along its forward axis)
::SoloThrowHitsWallBridge <- function(a, b) {
	local e = null
	while ((e = Entities.FindByClassname(e, "projected_wall_entity")) != null) {
		local u = e.GetUpVector()
		if (fabs(u.z) > 0.65) continue   // walked on: SoloBridgeFace's floor
		local o = e.GetOrigin(), f = e.GetForwardVector(), l = e.GetLeftVector()
		local da = SoloDot(a - o, u), db = SoloDot(b - o, u)
		if ((da > 0) == (db > 0)) continue
		local p = a + (b - a) * (da / (da - db)), d = p - o
		local along = SoloDot(d, f)
		if (along < -16.0 || fabs(SoloDot(d, l)) > 48.0) continue   // (the body's half width past the edges)
		local mins = e.GetBoundingMins(), maxs = e.GetBoundingMaxs(), len = 0.0
		foreach (cx in [mins.x, maxs.x]) foreach (cy in [mins.y, maxs.y]) foreach (cz in [mins.z, maxs.z]) {
			local k = cx * f.x + cy * f.y + cz * f.z
			if (k > len) len = k
		}
		if (along <= len + 16.0) return true
	}
	return false
}
::SoloThrowRescueTick <- function(t) {
	local s = SoloThrowRescue, bot = Solo.bot
	if (::SoloBotFlung == 0.0 || bot.GetMoveParent() != null || SoloFunnelInside(bot) != null || SoloBotThrow.steerTo != null
		|| (SoloFling.s != null && (SoloFling.s.phase == "nrun" || SoloFling.s.phase == "air"))) {
		s.target = null; s.lastOrg = null; s.done = false; s.checkT = 0.0
		return
	}
	local o = bot.GetOrigin(), v = bot.GetVelocity()
	// through a portal on the way (a jump this big in one tick): the arc is another one now
	if (s.lastOrg != null && (o - s.lastOrg).Length() > 64.0) { s.target = null; s.done = false; s.checkT = 0.0 }
	s.lastOrg = o
	if (s.target != null) {
		if (o.z < s.target.z - 24.0) {   // came down past it after all: let go
			SoloLog("throw rescue: missed " + SoloVecStr(s.target) + " - bot at " + SoloVecStr(o))
			s.target = null; s.done = true
			return
		}
		// crouched in the air the feet come up ~18u (a player's crouch over a ledge's lip): the throw met the door
		// ledge's side 17u under its top (catapult_wall_bridge)
		SoloBotAirSteer(s.target, s.target.z > o.z - 64.0 ? SOLO_IN_DUCK : 0)
		return
	}
	if (s.done || t - ::SoloBotThrowT < 0.1 || t < s.checkT) return
	// the hazard boxes are listed by a script path search only: a plate ride (native search) came with none
	if (s.checkT == 0.0) SoloRefreshHazards()
	s.checkT = t + 0.05
	local end = SoloThrowArcEnd(o, v)
	if (end == null || !end.hazard) return
	s.done = true   // (once per arc: a portal on the way starts a new one)
	// safe floors: the human's spot first, then rings around where the arc comes down, at the landing heights found there
	local hv = SoloFlat(v), best = null, bestCost = 0.0, cands = []
	if (SoloOnGround(Solo.human)) cands.append({ p = Solo.human.GetOrigin(), bonus = 64.0 })
	local zTop = o.z + (v.z > 0 ? v.z * v.z / (2.0 * SOLO_GRAVITY) : 0.0)
	local c0 = end.pos
	foreach (r in [32.0, 64.0, 96.0, 128.0, 160.0, 192.0, 240.0, 288.0]) {
		for (local a = 0; a < 16; a++) {
			local ang = a * PI / 8.0
			local x = c0.x + cos(ang) * r, y = c0.y + sin(ang) * r
			local f = SoloFindFloor(x, y, zTop, c0.z - 64.0)
			if (f != null) cands.append({ p = f, bonus = 0.0 })
		}
	}
	local hum = Solo.human.GetOrigin()
	foreach (c in cands) {
		local f = c.p
		if (f.z > zTop - 8.0 || SoloHazardOver(f, f.z + 96.0)) continue
		local disc = v.z * v.z + 2.0 * SOLO_GRAVITY * (o.z - f.z)
		if (disc < 0) continue
		local tl = SoloFallTimeTo(o.z, v.z, f.z)
		local drift = SoloFlat(f - (o + hv * tl)).Length()   // how far the air control has to carry it off the arc
		if (drift > 0.5 * SOLO_RESCUE_AIR_ACCEL * tl * tl + 8.0) continue
		// near the human: that is where the throw was meant to go
		local cost = drift - c.bonus - (SoloFlat(f - hum).Length() < 128.0 && fabs(f.z - hum.z) < 48.0 ? 32.0 : 0.0)
		if (best == null || cost < bestCost) { best = f; bestCost = cost }
	}
	if (best == null) {
		SoloLog("throw rescue: the arc ends in a hazard at " + SoloVecStr(end.pos) + " and no safe floor is in reach")
		return
	}
	// a ledge's edge is a poor place to aim at: a little further in, toward the human standing on it (where the order
	// was given from), when the floor goes on there at the same height
	if (SoloOnGround(Solo.human) && fabs(best.z - hum.z) < 24.0) {
		local d = SoloFlat(hum - best), dl = d.Length()
		foreach (step in [40.0, 24.0, 12.0]) {
			if (dl < 1.0) break
			local q = best + SoloNorm(d) * (dl < step ? dl : step), f = SoloFindFloor(q.x, q.y, best.z + 24.0, best.z - 24.0)
			if (f != null && fabs(f.z - best.z) < 4.0 && !SoloInHazard(f + Vector(0, 0, 4))) { best = f; break }
		}
	}
	s.target = best
	SoloLog("throw rescue: the arc ends in a hazard at " + SoloVecStr(end.pos) + " - air steer onto " + SoloVecStr(best))
	SoloHud("봇: 공중에서 방향 틀기", 1.2)
	SoloBotAirSteer(best, best.z > o.z - 64.0 ? SOLO_IN_DUCK : 0)
}
::SoloHookCatapults <- function() {
	::SoloCatapultsHooked = true
	local e = null
	while ((e = Entities.FindByClassname(e, "trigger_catapult")) != null)
		EntFireByHandle(e, "AddOutput", "OnCatapulted !activator:RunScriptCode:SoloOnCatapulted(self):0:-1", 0, null, null)
	foreach (pl in SoloFaithPlates()) {
		local o = pl.GetOrigin(), f = pl.GetForwardVector(), l = pl.GetLeftVector(), u = pl.GetUpVector()
		// (+ its entity index: the ping menu outlines the plate like a button)
		SoloServerCmd(format("cmd1 solo_radial_catapult %.3f %.3f %.3f %.5f %.5f %.5f %.5f %.5f %.5f %.5f %.5f %.5f %d",
			o.x, o.y, o.z, f.x, f.y, f.z, l.x, l.y, l.z, u.x, u.y, u.z, SoloEntIndex(pl)))
	}
	SoloSendLeverTargets()   // (use.nut)
	// the goo / pit boxes and clip floors only once player 1's client is fully in (the plugin answers this with
	// SoloClientIn): sent while it was still loading, the server's catch-up ticks after a long first load fired the paced
	// commands all in one frame, over the client's reliable stream (4000 bytes - "loopback:send reliable stream
	// overflow"), and the client could send nothing more for the whole map (no player, no pings)
	::SoloHazardsSent <- false
	SoloServerCmd("cmd1 solo_client_in")
}
// (the plugin, at solo_client_in: player 1's client is in the game)
::SoloClientIn <- function() {
	if (("SoloHazardsSent" in getroottable()) && ::SoloHazardsSent) return
	::SoloHazardsSent <- true
	SoloSendHazardTargets()
}
// Goo and deadly pits for the plugin's ping menu (solo_radial_hazard): a ping that goes down into one of these boxes gets
// radialmenu_solo.txt "World.SoloHazard", whose wedge kills the bot (bot_die). The same trigger_hurt boxes the paths keep out
// of (path.nut SoloRefreshHazards), less the doors' own and the moving ones (crushers and the like: no goo, no pit)
// (paced, six commands a frame: a Puzzle Maker map has dozens of each, and all at once overflowed the engine's command
// buffer - "Cbuf_AddText: buffer overflow" - dropping these and whatever else was sent then, such as the HUD's solo_hud)
::SOLO_CMD_PACE <- 0.05
::SoloSendHazardTargets <- function() {
	local e = null, n = 0
	while ((e = Entities.FindByClassname(e, "trigger_hurt")) != null) {
		if (e.GetName().find("door") != null || e.GetMoveParent() != null) continue
		local box = SoloEntWorldBox(e)
		SoloServerCmdDelayed(format("cmd1 solo_radial_hazard %.2f %.2f %.2f %.2f %.2f %.2f", box.mins.x, box.mins.y, box.mins.z,
			box.maxs.x, box.maxs.y, box.maxs.z), SOLO_CMD_PACE * (n / 6))
		n++
	}
	// and the world player clips a body stands on (a Puzzle Maker grating over goo: a clip slab under a picture with no
	// collision - report 65): the ping ray goes through them, a body does not; the plugin's floor trace stops on them
	local c = 0
	foreach (f in SoloWorldClipFloorFaces()) {
		SoloServerCmdDelayed(format("cmd1 solo_radial_clipfloor %.1f %.1f %.1f %.1f %.1f", f.minx, f.miny, f.maxx, f.maxy, f.zmax),
			SOLO_CMD_PACE * ((n + c) / 6))
		c++
	}
	SoloLog("ping menu: " + n + " goo / pit boxes, " + c + " clip floors sent")
}
// The bot goes and dies (bot_die): not where the ping is, but at the nearest goo / deadly pit it can walk to - it walks
// to the brink and leaps in, and respawns as a co-op player does (its portals go with it). Never a plain "kill" on
// the spot: a bot bursting for no reason looks wrong.
// A brink: where a walk straight out from the bot runs off its floor over a hazard box (SoloPath.hazards) - the box's
// top open below the next step. The walkable floors may lie over a box too (mp_coop_catapult_catch: one goo box under
// the whole room, the floors above its top), so it is the floor's end that counts, not the box's side.
::SOLO_DIE_DIRS <- 24             // walks straight out from the bot
::SOLO_DIE_STEP <- 24.0           // a walk's step
::SOLO_DIE_RANGE <- 1200.0        // a walk's length
::SOLO_DIE_IN <- 40.0             // the leap's aim, this far past the floor's end
::SOLO_DIE_TRIES <- 3             // the nearest brinks tried one after another when there is no way to one
::SOLO_DIE_LEAP_SECS <- 4.0       // the leap gives up (the bot did not die) after this
::SoloDieLeap <- null             // { from, to, t0, jumped } the leap under way (SoloDieLeapTick)

// the hazard box whose top is open under (x, y) from zTop down (nothing solid between), or null
::SoloDieHazardBelow <- function(x, y, zTop) {
	foreach (h in SoloPath.hazards) {
		if (x < h.mins.x || x > h.maxs.x || y < h.mins.y || y > h.maxs.y || h.maxs.z > zTop) continue
		local tr = SoloTrace(Vector(x, y, zTop), Vector(x, y, h.maxs.z - 1), SoloIgnore())
		if (!tr.hit || tr.pos.z <= h.maxs.z + 1) return h
	}
	return null
}

::SoloDieBrinks <- function() {
	local start = SoloBotFloor(), list = []
	local n = (SOLO_DIE_RANGE / SOLO_DIE_STEP).tointeger()
	for (local i = 0; i < SOLO_DIE_DIRS; i++) {
		local ang = i * 2.0 * PI / SOLO_DIE_DIRS, dir = Vector(cos(ang), sin(ang), 0)
		local p = start
		for (local k = 0; k < n; k++) {
			local next = p + dir * SOLO_DIE_STEP
			if (SoloTrace(p + Vector(0, 0, 30), next + Vector(0, 0, 30), SoloIgnore()).hit) break   // a wall
			local f = SoloFindFloor(next.x, next.y, p.z + 24, p.z - 40)
			if (f != null && !SoloInHazard(f)) { p = f; continue }
			// the floor ends: open into a hazard below?
			local h = SoloDieHazardBelow(next.x, next.y, p.z + 8)
			if (h != null) {
				local to = p + dir * (SOLO_DIE_STEP + SOLO_DIE_IN)
				list.append({ spot = p, to = Vector(to.x, to.y, h.maxs.z), d = k * SOLO_DIE_STEP })
			}
			break
		}
	}
	return list
}

// Brinks around the pinged goo / pit: walks straight out from the ping over the hazard until a floor out of it comes
// up. The bot's own walks above only find a hazard in a straight line from where it stands - from another room (the
// way round through a door) none did (mp_coop_catapult_catch: the bot in the start room, the goo by the human). The
// way to such a brink is the path search's.
::SOLO_DIE_PING_RANGE <- 640.0    // a walk out from the ping, this far
::SOLO_DIE_PING_STEP <- 16.0
::SOLO_DIE_PING_UP <- 2000.0      // floors this far above the hazard's top at most (the hub's void: its hurt box ~1100u under the floor)
::SoloDieBrinksNear <- function(pos) {
	local list = [], box = null
	foreach (h in SoloPath.hazards)
		if (pos.x >= h.mins.x - 8 && pos.x <= h.maxs.x + 8 && pos.y >= h.mins.y - 8 && pos.y <= h.maxs.y + 8 &&
			pos.z >= h.mins.z - 64 && pos.z <= h.maxs.z + 64) { box = h; break }
	if (box == null) { SoloLog("bot_die: no hazard box at the ping " + SoloVecStr(pos)); return list }
	local top = box.maxs.z
	local px = pos.x < box.mins.x ? box.mins.x : (pos.x > box.maxs.x ? box.maxs.x : pos.x)
	local py = pos.y < box.mins.y ? box.mins.y : (pos.y > box.maxs.y ? box.maxs.y : pos.y)
	// the open column over the ping: floors are looked for below its ceiling
	local up = SoloTrace(Vector(px, py, top + 2), Vector(px, py, top + SOLO_DIE_PING_UP), SoloIgnore())
	local ceil = up.pos.z - 4
	local bot = Solo.bot.GetOrigin()
	local n = (SOLO_DIE_PING_RANGE / SOLO_DIE_PING_STEP).tointeger()
	local why = { none = 0, inHazard = 0, wall = 0, notOpen = 0 }, sample = ""
	for (local i = 0; i < SOLO_DIE_DIRS; i++) {
		local ang = i * 2.0 * PI / SOLO_DIE_DIRS, dir = Vector(cos(ang), sin(ang), 0)
		local found = false, sawHaz = false
		for (local k = 1; k <= n; k++) {
			local x = px + dir.x * k * SOLO_DIE_PING_STEP, y = py + dir.y * k * SOLO_DIE_PING_STEP
			local f = SoloFindFloor(x, y, ceil, top + 2)
			if (f == null) continue
			if (SoloInHazard(f)) { if (!sawHaz && sample.len() < 200) sample += " haz" + SoloVecStr(f); sawHaz = true; continue }
			found = true
			// a floor out of the hazard: open across to the ping at its height (not behind a wall)
			if (SoloTrace(f + Vector(0, 0, 30), Vector(px, py, f.z + 30), SoloIgnore()).hit) {
				why.wall++; if (sample.len() < 200) sample += " wall" + SoloVecStr(f); break
			}
			local to = f - dir * (SOLO_DIE_PING_STEP + SOLO_DIE_IN)
			if (SoloDieHazardBelow(to.x, to.y, f.z + 8) == null) {
				why.notOpen++; if (sample.len() < 200) sample += " shut" + SoloVecStr(f); break
			}
			// stand a little back from the very edge
			local spot = f + dir * 8
			local g = SoloFindFloor(spot.x, spot.y, f.z + 24, f.z - 24)
			if (g != null && !SoloInHazard(g)) spot = g
			else spot = f
			list.append({ spot = spot, to = Vector(to.x, to.y, top), d = SoloFlat(spot - bot).Length() })
			break
		}
		if (!found) { if (sawHaz) why.inHazard++; else why.none++ }
	}
	SoloLog(format("bot_die: ping walks from (%.0f %.0f) over box %s-%s, ceiling %.0f: %d brinks, %d no floor, %d only floors in the hazard, %d walled, %d not open below;%s",
		px, py, SoloVecStr(box.mins), SoloVecStr(box.maxs), ceil, list.len(), why.none, why.inHazard, why.wall, why.notOpen, sample))
	return list
}

::SoloBotDie <- function(ping) {
	SoloBotStop()
	// the hazard boxes are only listed by a path search (SoloPathStart) - before the bot's first move they were empty
	// and no goo / pit was ever found (mp_coop_catapult_catch, the hub right after loading)
	SoloRefreshHazards()
	local brinks = SoloDieBrinks()
	local nb = brinks.len()
	if (ping != null) brinks.extend(SoloDieBrinksNear(ping))
	brinks.sort(function(a, b) { return a.d < b.d ? -1 : (a.d > b.d ? 1 : 0) })
	SoloLog("bot_die: " + nb + " brinks from the bot, " + (brinks.len() - nb) + " by the ping")
	if (brinks.len() == 0) { SoloHud(SoloBriefMsg("die_no_spot", "봇: 근처에 뛰어들 곳이 없음"), 1.5); return }
	// near brinks are often next to each other: try spots a little apart
	local tries = []
	foreach (b in brinks) {
		local near = false
		foreach (t in tries) if ((t.spot - b.spot).Length() < 160) near = true
		if (!near) tries.append(b)
		if (tries.len() >= SOLO_DIE_TRIES) break
	}
	SoloHud("봇: 뛰어들 곳으로 감", 1.2)
	SoloBotDieTry(tries, 0)
}
::SoloBotDieTry <- function(tries, i) {
	if (i >= tries.len()) { SoloHud(SoloBriefMsg("die_no_path", "봇: 뛰어들 곳까지 가는 길이 없음"), 1.5); return }
	local b = tries[i]
	SoloLog("bot_die: to the brink at " + SoloVecStr(b.spot) + ", then into " + SoloVecStr(b.to))
	SoloBotGoToThen(b.spot, [], function(ok) : (tries, i, b) {
		if (!ok) { SoloLog("bot_die: no way to " + SoloVecStr(b.spot)); SoloBotDieTry(tries, i + 1); return }
		SoloBotFace(b.to)
		::SoloDieLeap = { from = b.spot, to = b.to, t0 = Time(), jumped = false }
	})
}
// the leap: run at the box, jump off the brink, steer into it
::SoloDieLeapTick <- function(t) {
	local L = ::SoloDieLeap
	if (L == null) return
	local bot = Solo.bot
	if (bot == null || !bot.IsValid() || bot.GetHealth() <= 0) { ::SoloDieLeap = null; return }
	if (SoloBot.move != null || SoloBot.act != null) { ::SoloDieLeap = null; return }   // another order
	if (t - L.t0 > SOLO_DIE_LEAP_SECS) {
		::SoloDieLeap = null
		SoloLog("bot_die: the leap at " + SoloVecStr(L.to) + " did not end in the hazard - bot at " + SoloVecStr(bot.GetOrigin()))
		SoloHud("봇: 뛰어들지 못함", 1.5)
		return
	}
	local o = bot.GetOrigin(), dir = SoloNorm(SoloFlat(L.to - o))
	if (!L.jumped && SoloOnGround(bot)) {
		// a short run first, then off the brink
		if (t - L.t0 > 0.2 || SoloFlat(o - L.from).Length() > 12) { L.jumped = true; SoloBotDriveJump(dir * SOLO_DRIVE_KEY); return }
		SoloBotDriveWish(dir * SOLO_DRIVE_KEY, 0)
		return
	}
	// in the air (or landed short on the way): keep pushing in
	SoloBotDriveWish(dir * SOLO_DRIVE_KEY, 0)
}
Solo.tickFns.append(SoloDieLeapTick)
// true while riding a throw: skip the move's steering this tick
::SoloBotRideFling <- function(t, m) {
	local portalFlight = m != null && ("portalFlightT" in m)
	local throwT = ::SoloBotFlung != 0.0 ? ::SoloBotFlung : (portalFlight ? m.portalFlightT : 0.0)
	if (throwT == 0.0) return false
	local bot = Solo.bot, o = bot.GetOrigin()
	// landed = on the ground AND slow, for a moment: a fling passing just over a ledge (fling_crushers' plates are
	// re-aimed in mid-air by a second catapult right above a platform) looked "on the ground" for a tick
	// (not rising or falling either: at the top of a high vertical throw the body hangs slow for a moment, and passing
	// a surface there made SoloOnGround say "standing" - mp_coop_bridge_catch planned a move from 680u up in the air)
	local down = SoloOnGround(bot) && SoloFlat(bot.GetVelocity()).Length() < SOLO_WALK_SPEED * 1.5 && fabs(bot.GetVelocity().z) < 60.0
	if (!down) ::SoloBotGroundT = 0.0
	else if (::SoloBotGroundT == 0.0) ::SoloBotGroundT = t
	// set down on a faith plate in a catapult chain (fling.nut SoloCatapultChainLanding): the plate throws it on
	local onPlate = false
	// (a faith plate ride on the way - path.nut SoloPathPlateEdges - can be such a chain too)
	local plateRide = m != null && m.k + 1 < m.path.len() && ("plate" in m.path[m.k]) && ("plateLand" in m.path[m.k + 1])
	if ((portalFlight || plateRide) && down && t - ::SoloBotGroundT < 1.5) {
		local cat = SoloCatapultAtBody(o)
		onPlate = cat != null && cat.on
	}
	if (t - throwT < 0.5 || !down || t - ::SoloBotGroundT < 0.2 || onPlate) {
		if (m != null) { m.lastOrg = o; m.lastCheckPos = o; m.lastCheckT = t; m.wpT0 = t; m.t0 = t }
		return true
	}
	// landed
	::SoloBotFlung = 0.0
	SoloBotThrow.steerTo = null; SoloBotThrow.returnTo = null
	if (m == null) return false
	local wp = m.path[m.k < m.path.len() ? m.k : m.path.len() - 1]
	if (wp.type == "portal_flight") {
		if (portalFlight) delete m.portalFlightT
		if (fabs(o.z - wp.pos.z) > SOLO_JUMP_UP || SoloFlat(o - wp.pos).Length() > 360) {
			SoloBotMoveFail("blocked", "봇: 발사대에서 목표 발판에 착지하지 못함")
			return true
		}
		SoloLog("portal flight landed at " + SoloVecStr(o) + " - going on to " + SoloVecStr(m.goal))
		if ("retry" in m) m.retry()
		else {
			m.k++
			m.lastOrg = o; m.lastCheckPos = o; m.lastCheckT = t; m.wpT0 = t
		}
		return true
	}
	// a faith plate ride on the way: landed where the plan said, go on from there (as a portal flight)
	if (plateRide) {
		local L = m.path[m.k + 1].pos
		if (fabs(o.z - L.z) > SOLO_JUMP_UP || SoloFlat(o - L).Length() > 240) {
			SoloLog("faith plate ride: came down at " + SoloVecStr(o) + ", planned " + SoloVecStr(L))
			if ("retry" in m) { m.retry(); return true }
			SoloBotMoveFail("blocked", "봇: 발사대에서 목표 발판에 착지하지 못함")
			return true
		}
		SoloLog("faith plate ride landed at " + SoloVecStr(o) + " - going on to " + SoloVecStr(m.goal))
		m.k++
		m.lastOrg = o; m.lastCheckPos = o; m.lastCheckT = t; m.wpT0 = t
		return true
	}
	if (("plate" in wp) || SoloFlat(m.goal - o).Length() < 48) {
		SoloBotMoveDone(true, "봇: 발사대로 날아감"); return true
	}
	SoloLog("bot landed after a throw at " + SoloVecStr(o) + " - going on to " + SoloVecStr(m.goal))
	if ("retry" in m) { m.retry(); return true }
	SoloBotMoveDone(true, ""); return true
}

// Repulsion gel keeps bouncing a body forever. Holding duck when it lands stops it (like a player holding Ctrl):
//  - an idle bot thrown up again right after falling (an engine bounce: no jump of ours, no catapult)
//  - a move coming down a ledge (drop / leap) onto gel: crouched on the way down when the landing is painted (asked
//    when the waypoint starts, SoloBotGelLandCheck), or at once if it bounces anyway - otherwise the gel kept throwing
//    it back up, it never "landed" and the move gave up ("봇이 뛰어내리지 못함")
//  - a gel jump whose landing shelf is painted too: the same, "파란 젤 점프 실패"
// Crouched until it has been standing still for a moment, then up again. (Not before a gel jump's take-off, nor on wall
// jumps and gel descents - those ride the bounces on purpose.)
::SoloBotGelDuck <- { on = false, prevVz = 0.0, prevOrg = null, restT = 0.0, t0 = 0.0, inMove = false }
::SOLO_GEL_DUCK_FALLS <- { drop = true, leap = true, leapjump = true }
::SoloBotGelDuckStart <- function(t, why) {
	local s = SoloBotGelDuck
	if (s.on) return
	s.on = true; s.restT = 0.0; s.t0 = t; s.inMove = SoloBot.move != null
	SoloBotCmd("+duck")
	SoloLog("gel: " + why + " at " + SoloVecStr(Solo.bot.GetOrigin()) + ", duck to stop the bounce")
}
::SoloBotGelDuckWp <- function() {
	local m = SoloBot.move
	if (m == null || !("path" in m) || m.k >= m.path.len()) return null
	return m.path[m.k]
}
// may the bot crouch (or stay crouched) on this waypoint? a gel jump only once it is in the air
::SoloBotGelDuckOk <- function(wp) {
	if (wp.type in SOLO_GEL_DUCK_FALLS || wp.type == "walk") return true
	local m = SoloBot.move
	// (not the bounce that launches a native gel jump: SoloBotGelTick's hop)
	return wp.type == "gel" && ("gelMove" in m) && m.gelMove.k == m.k && m.gelMove.launched != null &&
		!("bounceT" in m.gelMove && Time() - m.gelMove.bounceT < 0.4)
}
::SoloBotGelDuckTick <- function(t) {
	local s = SoloBotGelDuck, bot = Solo.bot, vz = bot.GetVelocity().z, prev = s.prevVz
	local o = bot.GetOrigin(), prevOrg = s.prevOrg
	s.prevVz = vz
	s.prevOrg = o
	SoloBotGelLandCheck(t, vz)
	if (s.on) {
		if (t - s.t0 > 4.0) { s.on = false; SoloBotCmd("-duck"); SoloLog("gel: still not at rest after 4 s, stop waiting"); return }
		// a new move given while crouched idle, or the move it ducked for moved on to a gel move: stand up for it
		local wp = SoloBotGelDuckWp()
		if ((!s.inMove && SoloBot.move != null) || bot.GetMoveParent() != null ||
			(wp != null && !SoloBotGelDuckOk(wp))) {
			s.on = false
			SoloBotCmd("-duck")
			return
		}
		if (fabs(vz) < 2.0 && SoloOnGround(bot)) {
			if (s.restT == 0.0) s.restT = t
			else if (t - s.restT > (s.inMove ? 0.3 : 0.5)) { s.on = false; SoloBotCmd("-duck"); SoloLog("gel: bot came to rest, stand up") }
		} else s.restT = 0.0
		return
	}
	if (::SoloBotFlung != 0.0 || bot.GetMoveParent() != null) return
	if (!(prev < -100.0 && vz > 300.0) || SoloFunnelInside(bot) != null) return
	// falling into a floor portal and out of another one turns the fall around too (mp_coop_fling_1: the fling up to
	// the buttons was taken for a gel bounce): no repulsion gel on the map, or a jump in place, is a portal's doing
	if (!SoloGelAvailable() || (prevOrg != null && (o - prevOrg).Length() > 64.0)) return
	if (SoloBot.move == null) SoloBotGelDuckStart(t, format("idle bot bounced (vz %.0f -> %.0f)", prev, vz))
	else {
		local wp = SoloBotGelDuckWp()
		if (wp != null && SoloBotGelDuckOk(wp))
			SoloBotGelDuckStart(t, format("bounced coming down to a %s waypoint (vz %.0f -> %.0f)", wp.type, prev, vz))
	}
}
// drop / leap, or a gel jump once in the air: ask once whether the landing is painted with repulsion gel
// (SoloGelLandingProbe); crouch coming down onto it
::SoloBotGelLandCheck <- function(t, vz) {
	if (SoloBotGelDuck.on) return
	local m = SoloBot.move, wp = SoloBotGelDuckWp()
	if (wp == null || !(wp.type in SOLO_GEL_DUCK_FALLS || wp.type == "gel") || !SoloBotGelDuckOk(wp)) return
	local check = SoloGelLandingProbe(m, t, wp.pos)
	if (vz < -50 && check.paint != null && (check.paint & 1) != 0)
		SoloBotGelDuckStart(t, "the " + wp.type + " landing " + SoloVecStr(wp.pos) + " has repulsion gel")
}

// Carried by the map (SoloMapTransit): once the bot is standing where the move no longer needs the map, go on with it.
::SoloBotTransitTick <- function(t) {
	local tr = ::SoloBotTransit
	if (tr == null) return
	if (SoloBotMoving() || !SoloSettled()) { tr.idleT = 0.0; return }
	local again = SoloMapTransit != null ? SoloMapTransit(Solo.bot.GetOrigin(), tr.dest) : null
	if (again == null || "fail" in again) {
		::SoloBotTransit = null
		SoloLog("transit: the bot came out at " + SoloVecStr(Solo.bot.GetOrigin()) + " - going on to " + SoloVecStr(tr.dest))
		SoloBotGoToThen(tr.dest, tr.tail, tr.onDone)
		return
	}
	if (tr.idleT == 0.0) { tr.idleT = t; return }
	if (t - tr.idleT < SOLO_TRANSIT_IDLE) return
	::SoloBotTransit = null
	SoloLog("transit: the bot stands at " + SoloVecStr(Solo.bot.GetOrigin()) + " and was not carried - move to " + SoloVecStr(tr.dest) + " dropped")
	SoloHud(SoloBriefMsg("blocked", "봇: 이동 통로에 들어가지 못함"), 1.5)
	if (tr.onDone != null) tr.onDone(false)
}

// Shot up out of a floor portal with no move on (report 44, mp_coop_fling_1: both of the human's portals on the floor,
// one under the bot - it fell in, came out of the other straight up, fell back into it, and so on). Nothing took that
// for a throw, so a move given meanwhile waited only for SoloSettled, whose SoloOnGround says "standing" at the top of
// each rise (vertical speed ~0): the search started 800u up in the air and found no way at all. Taken for a throw like
// a faith plate's: the move waits for a real landing, and a straight-up one steers off the portal (SoloBotSteerOffThrow).
::SoloBotPortalThrowLast <- null   // the bot's origin last tick
::SoloBotPortalThrowLogT <- -100.0
::SoloBotPortalThrowTick <- function(t) {
	local bot = Solo.bot, o = bot.GetOrigin(), last = ::SoloBotPortalThrowLast
	::SoloBotPortalThrowLast = o
	if (last == null || SoloBot.move != null || bot.GetMoveParent() != null) return
	if ((o - last).Length() < 64.0 || bot.GetVelocity().z < 150.0) return   // not a jump through a portal going up
	local exit = null
	foreach (p, k in SoloPortal.info)
		if (k.open && p.IsValid() && p.GetForwardVector().z > 0.7 && (p.GetOrigin() - o).Length() < 96.0) { exit = p; break }
	if (exit == null) return
	// already riding one: the loop goes on out of the other portal - the throw starts again there (the steering off
	// looks for the floor beside the portal it now rises from)
	if (::SoloBotFlung == 0.0) { ::SoloBotFlung = t; ::SoloBotGroundT = 0.0 }
	::SoloBotThrowT = t
	SoloBotThrowStart(o)
	SoloBotThrow.portal = true
	if (t - ::SoloBotPortalThrowLogT > 5.0) {
		::SoloBotPortalThrowLogT = t
		SoloLog("bot shot up out of floor portal " + exit + " at " + SoloVecStr(o) + " v " + SoloVecStr(bot.GetVelocity()) + " - riding it as a throw")
	}
}

// A button pressed in flight while steering off a floor portal's rise (SoloBotReachPress): steer back over the portal
// so the body falls into it again and the loop goes on - the human carries the bot on by moving the other portal
::SoloBotThrowReturnTick <- function() {
	local s = SoloBotThrow
	if (s.returnTo == null) return
	if (::SoloBotFlung == 0.0 || SoloBot.move != null || SoloBot.pending != null || SoloFunnelInside(Solo.bot) != null) {
		s.returnTo = null; return
	}
	SoloBotAirSteer(s.returnTo, 0)
}

::SoloBotTick <- function(t) {
	if (!Solo.ready) return
	if (!::SoloCatapultsHooked) SoloHookCatapults()
	SoloBotGelDuckTick(t)
	SoloBotPortalThrowTick(t)
	if (SoloBot.move == null) SoloBotRideFling(t, null)
	if (SoloBot.pending != null && ::SoloBotFlung != 0.0) SoloBotSteerOffThrow(t, SoloBot.pending.dest)
	SoloBotThrowReturnTick()
	SoloThrowRescueTick(t)
	if (SoloBot.pending != null && ::SoloBotFlung == 0.0 && SoloSettled()) {
		local p = SoloBot.pending
		SoloBot.pending = null
		SoloBotGoToThen(p.dest, p.tail, p.onDone)
	}
	SoloBotTransitTick(t)
	if (SoloBot.move != null) SoloBotTickMove(t)
	if (SoloBot.act != null) SoloBotTickAct(t)
	if (("lookAfterMove" in SoloBot) && SoloBot.lookAfterMove != null && !SoloBotMoving() &&
		SoloBot.act == null && ::SoloShotReq == null && ::SoloHoleReq == null && ::SoloFireSpotReq == null && SoloUse.laser == null &&
		!(SoloDrive.brakeUntil > t && SoloBotInFunnel())) {
		local target = SoloBot.lookAfterMove
		SoloBot.lookAfterMove = null
		SoloLog("look: facing deferred target " + SoloVecStr(target) + " after move")
		SoloBotFace(target)
	}
}
Solo.tickFns.append(SoloBotTick)

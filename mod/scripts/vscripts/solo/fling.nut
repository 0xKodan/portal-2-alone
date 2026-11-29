// "Fly into" a portal (radial portal_exit): for flings the bot must fall into a floor portal from high up without
// touching the floor first - the speed of the fall is what comes out of the other portal. Walking to the portal
// (portal_enter) drops down first and loses it.
//
// Plan: a launch spot on a higher floor from which a jump carries the bot along a clear parabola
// into the portal; walk there, launch with the computed horizontal speed, steer in the air toward the portal.

::SOLO_FLING_MAX_HSPEED <- 320.0   // horizontal launch speed we allow (walking is 175; a running jump-ish push)
::SoloFling <- { s = null }        // { portal, phase = "go"|"air", t0, last }

// Fall time from height h above the target with initial vertical speed vz (h > 0 means the target is below)
::SoloFallTime <- function(vz, h) {
	local disc = vz * vz + 2.0 * SOLO_GRAVITY * h
	if (disc < 0) return -1.0
	return (vz + sqrt(disc)) / SOLO_GRAVITY
}

// Is the parabola from `from` (feet) with initial velocity v clear until it reaches the target height?
::SoloFlingClear <- function(from, v, targetZ) {
	// the body is 32 wide and 72 tall: check its middle line plus both sides and the feet / head heights
	local hd = SoloNorm(Vector(v.x, v.y, 0))
	if (hd.Length() < 0.5) hd = Vector(1, 0, 0)
	local side = Vector(-hd.y, hd.x, 0) * 16.0
	local feet = Vector(0, 0, 2)
	local offs = [Vector(0, 0, 36), Vector(0, 0, 64), side + Vector(0, 0, 36), side * -1 + Vector(0, 0, 36),
		feet, feet - hd * 16.0, feet + side, feet - side]
	local flight = SoloFallTime(v.z, from.z - targetZ - 6.0)
	if (flight <= 0 || flight > 4.0) return false
	local prev = from, t = 0.0
	while (t < flight) {
		t += 0.05
		if (t > flight) t = flight
		local p = from + Vector(v.x * t, v.y * t, v.z * t - 0.5 * SOLO_GRAVITY * t * t)
		foreach (i, offset in offs) {
			local a = prev + offset, b = p + offset
			if (SoloTrace(a, b, Solo.bot).hit) return false
			if (i >= 4 && b.z < a.z && SoloEntFloorZ(b.x, b.y, a.z, b.z) != null) return false
		}
		prev = p
	}
	return true
}

// Launch velocity from floor point L into the portal centre P, or null (too far / blocked)
::SoloFlingVelocity <- function(L, P) {
	local d = SoloFlat(P - L), dist = d.Length(), h = L.z - P.z
	if (h < 40) return null
	local t = SoloFallTime(SOLO_JUMP_SPEED, h)
	if (dist / t > SOLO_FLING_MAX_HSPEED) return null
	local v = Vector(d.x / t, d.y / t, SOLO_JUMP_SPEED)
	return SoloFlingClear(L, v, P.z) ? v : null
}

// Refine a candidate toward the drop, leaving 8–16u between the launch point and the edge.
::SoloFlingLedge <- function(f, P) {
	local d = SoloFlat(P - f), dist = d.Length()
	local dir = SoloNorm(d), launch = f, prev = f
	for (local k = 8.0; k <= 72.0 && k <= dist; k += 8.0) {
		local c = f + dir * k
		local floor = SoloFindFloor(c.x, c.y, f.z + 24, f.z - 24)
		if (floor == null) return launch
		if (SoloInHazard(floor)) return null
		launch = prev
		prev = floor
	}
	return null
}
::SoloFlingLaunch <- function(portal) {
	local P = portal.GetOrigin(), from = SoloBotFloor()
	// Prefer the bot's own ledge over a similar spot across the pit.
	local ledge = SoloFlingLedge(from, P)
	if (ledge != null) {
		local v = SoloFlingVelocity(ledge, P)
		if (v != null) return { pos = ledge, v = v }
	}
	foreach (sameLevel in [true, false]) {
		local best = null, bestD = 999999.0
		foreach (r in [40.0, 56.0, 72.0, 88.0, 104.0, 120.0, 144.0, 176.0, 208.0, 240.0, 288.0, 336.0, 400.0]) {
			for (local i = 0; i < 24; i++) {
				local a = i * 3.14159265 / 12.0, c = P + Vector(cos(a) * r, sin(a) * r, 0)
				local f = sameLevel ? SoloFindFloor(c.x, c.y, from.z + 24, from.z - 24) : SoloFindFloor(c.x, c.y, from.z + 48, P.z + 40)
				if (f == null || SoloInHazard(f)) continue
				local spot = SoloFlingLedge(f, P)
				if (spot == null) continue
				local cost = (spot - from).Length() + fabs(spot.z - from.z) * 2.0
				if (cost >= bestD) continue
				local fv = SoloFlingVelocity(spot, P)
				if (fv == null) continue
				bestD = cost; best = { pos = spot, v = fv }
			}
		}
		if (best != null) return best
	}
	return null
}

// ---- Propulsion runway into a portal ------------------------------------------------------------------------------
// The bot stands on a painted runway that points at the portal (mp_coop_paint_red_racer: run the strip, up the ramp,
// across the pit into a floor portal far below). Too far for the plain fling, which only walks off a ledge. The run is
// native: look at the portal and hold +forward; speed paint launches the bot off the ramp on its own.
::SOLO_PROPFLING_BACK <- 512.0     // how far behind the bot the runway may start (more room to speed up)

// Geometry only: the runway line from behind the bot through the bot to the lip, with paint sample points.
::SoloPropFlingGeometry <- function(portal) {
	local P = portal.GetOrigin(), Pt = P - Vector(0, 0, 36)   // the body's centre (feet + 36) goes through the portal centre
	local from = SoloBotFloor()
	local toward = SoloFlat(Pt - from)
	if (toward.Length() < 256) return null
	local dir = SoloNorm(toward)
	// forward to the lip, keeping the floor points (the samples follow the ramp)
	local pts = [{ s = 0.0, pos = from }], last = from, s = 0.0
	for (; s < 2048; s += 24) {
		local f = SoloPropulsionFloor(from + dir * (s + 24), last.z)
		if (f == null) break
		if (fabs(f.z - last.z) > SOLO_STEP_UP || SoloInHazard(f) || !SoloClearBetween(last, f, f.z - last.z)) return null
		last = f
		pts.append({ s = s + 24, pos = f })
	}
	if (s >= 2048 || s < 48) return null
	// a wall ends the floor trace too: the body must be able to go on past the edge
	if (SoloTrace(last + Vector(0, 0, 40), last + dir * 40 + Vector(0, 0, 40), SoloIgnore()).hit) return null
	local lo = s, hi = s + 24.0
	for (local i = 0; i < 5; i++) {
		local mid = (lo + hi) * 0.5
		if (SoloPropulsionFloor(from + dir * mid, last.z) != null) lo = mid
		else hi = mid
	}
	local lipS = lo - 8.0
	local lip = SoloPropulsionFloor(from + dir * lipS, last.z)
	if (lip == null) return null
	local backPt = SoloPropulsionFloor(from + dir * (lipS - 32.0), lip.z)
	if (backPt == null) return null
	local slope = (lip.z - backPt.z) / 32.0
	if (slope < 0.16) slope = 0.0
	if (SoloDot(SoloFlat(Pt - lip), dir) < 64) return null
	// backward: room behind the bot
	local back = 0.0, lastB = from
	for (; back < SOLO_PROPFLING_BACK; back += 24) {
		local f = SoloPropulsionFloor(from - dir * (back + 24), lastB.z)
		if (f == null || fabs(f.z - lastB.z) > SOLO_STEP_UP || SoloInHazard(f) || !SoloClearBetween(lastB, f, f.z - lastB.z)) break
		lastB = f
		pts.insert(0, { s = -(back + 24), pos = f })
	}
	// paint samples: up to SOLO_GEL_BATCH, evenly over [-back, lipS]
	local length = lipS + back
	local n = ceil(length / 32.0).tointeger()
	if (n > SOLO_GEL_BATCH) n = SOLO_GEL_BATCH
	local step = length / n, samples = []
	for (local i = 0; i < n; i++) {
		local at = -back + (i + 0.5) * step, best = pts[0]
		foreach (q in pts) if (fabs(q.s - at) < fabs(best.s - at)) best = q
		local p = SoloPropulsionFloor(from + dir * at, best.pos.z)
		if (p == null) p = best.pos
		samples.append({ pos = p })
	}
	return { portal = portal, P = P, Pt = Pt, n = portal.GetForwardVector(), from = from, dir = dir, lip = lip,
		lipS = lipS, slope = slope, back = back, samples = samples, step = step }
}

// Speed paint the runway needs: a full run to sv_speed_paint_max (800) from walking speed at the stock 500 u/s² is ~610u.
::SOLO_PROPFLING_RUNUP <- 640.0
::SoloBotForwardHeld <- false

// "cmd2 +forward" sets the key but the client sends slot 2's move axes as 0, so the plugin writes the move of a held
// key (cl_forwardspeed 175) into the bot's usercmds on the server; the engine moves it from there like any player.
// The plugin lets go by itself after 10 s in case the release never comes.
::SoloBotHoldForward <- function(on) {
	if (on == ::SoloBotForwardHeld) return
	::SoloBotForwardHeld = on
	SoloServerCmd("cmd1 solo_botinput " + Solo.bot.entindex() + (on ? " 175 0 10" : " 0 0 0"))
}

// Is the bot on a painted runway that points at the portal? Probe the paint, then run it with the real +forward input:
// the engine's speed paint, ramp launch and portal funnelling decide the flight, exactly as for a player.
::SoloPropFlingTry <- function(portal) {
	if (!SoloGelAvailable() || !SoloSettled()) return false
	local g = SoloPropFlingGeometry(portal)
	if (g == null) return false
	SoloBotStop()
	local f = { portal = portal, phase = "probe", t0 = Time(), last = Solo.bot.GetOrigin(), g = g,
		probe = { id = 0, pending = [], sent = 0.0, paint = null } }
	SoloFling.s = f
	SoloGelSend(f.probe, Time(), g.samples)
	SoloLog("propulsion fling: runway " + SoloVecStr(g.from) + " -> lip " + SoloVecStr(g.lip) + " slope " + g.slope +
		" back " + g.back + " -> portal " + SoloVecStr(g.P))
	SoloHud("봇: 주황 젤 활주로 확인", 1.0)
	return true
}

::SoloPropFlingProbeDone <- function(id, mask) {
	local f = SoloFling.s
	if (f != null && "probe" in f && f.probe.id == id && f.probe.pending.len() > 0) { f.probe.paint = mask; f.probe.pending = [] }
}

// Paint known: start far enough back for a full run-up (when the runway allows), face the portal and hold +forward.
::SoloPropFlingStart <- function(f) {
	local g = f.g, mask = f.probe.paint, painted = 0, ahead = 0
	foreach (i, sample in g.samples) {
		if (-g.back + (i + 0.5) * g.step < 0) continue
		ahead++
		if ((mask & (2 << (i * 2))) != 0) painted++
	}
	// Hand-painted gel is blotchy and the probe only samples the centre line, so a thoroughly painted strip can still
	// read 5/11. The engine runs the strip either way; the paint only tells whether this is meant as a runway. No paint
	// at all, or a patchy strip while a plain fling from a ledge also works: take the plain fling.
	if (ahead == 0 || painted == 0 || (painted * 2 < ahead && SoloFlingLaunch(f.portal) != null)) {
		SoloLog("propulsion fling: runway not painted (" + painted + "/" + ahead + "), trying an ordinary fling")
		SoloFling.s = null
		SoloFlingOrdinary(f.portal)
		return
	}
	local need = SOLO_PROPFLING_RUNUP - g.lipS
	local s0 = need <= 0 ? 0.0 : -(need < g.back ? need : g.back)
	f.start <- s0 >= -1 ? g.from : SoloPropulsionFloor(g.from + g.dir * s0, g.from.z)
	if (f.start == null) f.start = g.from
	SoloLog("propulsion fling: painted " + painted + "/" + ahead + ", run from " + SoloVecStr(f.start) + " (" + (g.lipS - s0) + "u to the lip)")
	local begin = function() : (f) {
		if (SoloFling.s != f) return
		f.phase = "nrun"; f.t0 = Time(); f.last = Solo.bot.GetOrigin()
		f.air <- false; f.peak <- 0.0
		SoloPathCancel(); SoloBot.move = null; SoloBot.pending = null
		local v = Solo.bot.GetVelocity()
		Solo.bot.SetVelocity(Vector(0, 0, v.z))
		SoloPropFlingSteer(f)
		SoloBotHoldForward(true)
		f.held <- true
		SoloHud("봇: 주황 젤로 달려 포탈로 뛰어듦", 1.2)
	}
	if (SoloFlat(Solo.bot.GetOrigin() - f.start).Length() < 12) { begin(); return }
	f.phase = "go"
	SoloBotGoToThen(f.start, [{ pos = f.start, type = "walk", portal = null, arrive = 4.0 }], function(ok) : (f, begin) {
		if (SoloFling.s != f) return
		if (!ok) { SoloFling.s = null; SoloHud("봇이 활주로 출발점까지 못 감", 1.5); return }
		begin()
	})
	SoloHud("봇: 활주로 출발점으로 이동", 1.2)
}

// Mouse look only: yaw at the portal centre, level pitch. Movement itself is the held key.
::SoloPropFlingSteer <- function(f) {
	local d = SoloFlat(f.g.Pt - Solo.bot.GetOrigin())
	if (d.Length() < 32) return
	local yaw = SoloVecAng(d)[1]
	if ("yaw" in f && fabs(yaw - f.yaw) < 0.5) return
	f.yaw <- yaw
	SoloBotCmd(format("setang 0 %.2f 0", yaw))
}

::SoloPropFlingNativeTick <- function(f, t) {
	local bot = Solo.bot, o = bot.GetOrigin(), v = bot.GetVelocity()
	local done = function(msg) : (f) {
		SoloFling.s = null
		SoloBotHoldForward(false)
		if (msg != null) SoloHud(msg, 1.2)
	}
	if (bot.GetHealth() <= 0 || bot.GetMoveParent() != null) { done(null); return }
	if ((o - f.last).Length() > 72) {
		SoloLog("propulsion fling: through the portal " + SoloVecStr(f.last) + " -> " + SoloVecStr(o) + " v " + SoloVecStr(v) +
			" (speed " + v.Length() + ", top run speed " + f.peak + ")")
		done("봇: 포탈 통과")
		return
	}
	f.last = o
	local speed = SoloFlat(v).Length()
	if (!f.air && speed > f.peak) f.peak = speed
	if (t - f.t0 > 8.0 || !f.portal.IsValid() || !SoloPortalOpen(f.portal)) { done("봇: 포탈에 못 들어감"); return }
	local ground = SoloOnGround(bot)
	if (!f.air) {
		if (t - f.t0 > 1.0 && speed < 60) {
			SoloLog("propulsion fling: forward input did not move the bot (speed " + speed + ")")
			done("봇: 달리기 입력이 먹히지 않음"); return
		}
		local progress = SoloDot(SoloFlat(o - f.start), f.g.dir)
		local side = SoloFlat(f.start + f.g.dir * (progress > 0 ? progress : 0.0) - o)
		if (side.Length() > 48) { SoloLog("propulsion fling: left the runway at " + SoloVecStr(o)); done("봇: 주황 젤 활주로를 벗어남"); return }
		if (!ground && v.z > 20) {
			f.air = true; f.takeoff <- o
			SoloLog("propulsion fling: took off at " + SoloVecStr(o) + " v " + SoloVecStr(v))
		}
		SoloPropFlingSteer(f)
		return
	}
	// airborne: keep looking at the portal (air control) until the portal takes the bot or it lands short
	// SoloOnGround also says yes at the top of the arc (vertical speed ~0): the floor itself has to be under the feet
	if (v.z <= 0 && SoloGelGroundContact(o)) {
		SoloLog("propulsion fling: landed before the portal at " + SoloVecStr(o) + " v " + SoloVecStr(v))
		done("봇: 포탈에 못 들어감")
		return
	}
	SoloPropFlingSteer(f)
}

::SoloBotFlyIntoPortal <- function(portal) {
	if (SoloPortalRunPing(portal)) return
	local n = portal.GetForwardVector()
	if (n.z < 0.5) { SoloBotEnterPortal(portal); return }   // the wall approach uses any propulsion paint underfoot
	if (SoloPropFlingTry(portal)) return
	SoloFlingOrdinary(portal)
}

::SoloFlingOrdinary <- function(portal) {
	local L = SoloFlingLaunch(portal)
	if (L == null) { SoloFling.s = null; SoloHud("봇: 포탈로 뛰어들 자리를 못 찾음", 1.5); return }
	SoloLog("fling: launch " + SoloVecStr(L.pos) + " v " + SoloVecStr(L.v) + " -> portal " + SoloVecStr(portal.GetOrigin()))
	local f = { portal = portal, phase = "go", t0 = Time(), last = Solo.bot.GetOrigin(), launch = L }
	SoloFling.s = f
	if (SoloSettled() && (Solo.bot.GetOrigin() - L.pos).Length() < 4) { SoloFlingLaunchNow(); return }
	SoloBotGoToThen(L.pos, [{ pos = L.pos, type = "walk", portal = null, arrive = 4.0 }], function(ok) : (f) {
		if (SoloFling.s != f) return
		if (!ok) { SoloFling.s = null; SoloHud("봇이 뛰어들 자리까지 못 감", 1.5); return }
		SoloFlingLaunchNow()
	})
	SoloHud("봇: 포탈로 뛰어들 자리로 이동", 1.2)
}

::SoloFlingLaunchNow <- function() {
	local f = SoloFling.s
	local o = Solo.bot.GetOrigin(), from = SoloBotFloor()
	local v = f.portal.IsValid() && (from - f.launch.pos).Length() < 8 && fabs(o.z - from.z) < 6 ?
		SoloFlingVelocity(from, f.portal.GetOrigin()) : null
	if (v == null) { SoloFling.s = null; SoloHud("봇: 현재 위치에서 포탈로 뛸 수 없음", 1.5); return }
	f.phase = "air"; f.t0 = Time(); f.last = o; f.descending <- false; f.takeoff <- o
	SoloPathCancel(); SoloBot.move = null; SoloBot.pending = null
	SoloBotFace(f.portal.GetOrigin())
	Solo.bot.SetVelocity(v)
	SoloHud("봇: 포탈로 뛰어듦", 1.0)
	SoloLog("fling: jumped from " + SoloVecStr(o) + " v " + SoloVecStr(v))
}

::SoloFlingTick <- function(t) {
	local f = SoloFling.s
	// any cancel (stop, new order, swap) drops the fling: let go of the held key
	if (::SoloBotForwardHeld && !SoloLongjumpHolding() && (f == null || !("held" in f))) SoloBotHoldForward(false)
	if (f == null || !Solo.ready) return
	if (f.phase == "coast") {
		if (SoloBot.move != null || SoloPath.search != null || SoloBot.pending != null) { SoloFling.s = null; return }
		if (t - f.t0 > 4.0) { SoloFling.s = null; SoloHud("봇: 포탈에서 나온 뒤 착지하지 못함"); return }
		local o = Solo.bot.GetOrigin(), v = Solo.bot.GetVelocity()
		if (t - f.t0 < 0.18 || v.z > 0 || !SoloGelGroundContact(o)) return
		SoloFling.s = null
		if (o.z < f.goal.z - 64) SoloLog("propulsion: landed below the crusher lane; searching from the landing")
		SoloLog("propulsion: continuing to button from " + SoloVecStr(o))
		SoloBotCommandMove(f.goal, null)
		return
	}
	if (f.phase == "probe") {
		if (f.probe.paint == null) {
			if (t - f.probe.sent < 0.5) return
			SoloLog("propulsion fling: no paint reply, trying an ordinary fling")
			SoloFling.s = null; SoloFlingOrdinary(f.portal); return
		}
		SoloPropFlingStart(f)
		return
	}
	if (f.phase != "air" && f.phase != "nrun") return
	if (SoloBot.move != null || SoloPath.search != null || SoloBot.pending != null) { SoloFling.s = null; return }
	if (f.phase == "nrun") { SoloPropFlingNativeTick(f, t); return }
	local bot = Solo.bot, o = bot.GetOrigin(), v = bot.GetVelocity()
	if ((o - f.last).Length() > 72) {
		SoloFling.s = null
		SoloLog("fling: exited " + SoloVecStr(f.last) + " -> " + SoloVecStr(o) + " v " + SoloVecStr(v))
		SoloLog("fling: through the portal at speed " + v.Length())
		return
	}
	if (v.z < -10 || o.z < f.last.z - 1) f.descending = true
	f.last = o
	local landed = f.descending && fabs(v.z) < 2
	local stayedOnLedge = !f.descending && t - f.t0 > 0.12 && o.z < f.takeoff.z + 6 && fabs(v.z) < 2
	if (landed || stayedOnLedge || !f.portal.IsValid() || t - f.t0 > 4.0) {
		SoloFling.s = null
		bot.SetVelocity(Vector(0, 0, v.z))
		if (landed) SoloLog("fling: landed before portal at " + SoloVecStr(o) + " v " + SoloVecStr(v))
		if (stayedOnLedge) SoloLog("fling: did not lift off at " + SoloVecStr(o) + " v " + SoloVecStr(v))
		SoloHud("봇: 포탈에 못 들어감", 1.2)
		return
	}
	if (t - f.t0 < 0.05) return
	// air control: head for the portal centre so it lands inside
	local P = f.portal.GetOrigin()
	local tl = SoloFallTime(v.z, o.z - P.z)
	if (tl <= 0.05) return
	local d = SoloFlat(P - o) * (1.0 / tl)
	if (d.Length() > SOLO_FLING_MAX_HSPEED) d = SoloNorm(d) * SOLO_FLING_MAX_HSPEED
	bot.SetVelocity(Vector(d.x, d.y, v.z))
}
Solo.tickFns.append(SoloFlingTick)

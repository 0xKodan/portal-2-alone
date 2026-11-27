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

::SoloBotFlyIntoPortal <- function(portal) {
	if (SoloPortalRunPing(portal)) return
	local n = portal.GetForwardVector()
	if (n.z < 0.5) { SoloBotEnterPortal(portal); return }   // the wall approach uses any propulsion paint underfoot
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
	if (f.phase != "air") return
	if (SoloBot.move != null || SoloPath.search != null || SoloBot.pending != null) { SoloFling.s = null; return }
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

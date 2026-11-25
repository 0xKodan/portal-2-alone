// "Fly into" a portal (radial portal_exit): for flings the bot must fall into a floor portal from high up without
// touching the floor first - the speed of the fall is what comes out of the other portal. Walking to the portal
// (portal_enter) drops down first and loses it.
//
// Plan: a launch spot on a higher floor from which a jump (or a step off) carries the bot along a clear parabola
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
::SoloFlingClear <- function(from, v, targetZ, aim) {
	// the body is 32 wide and 72 tall: check its middle line plus both sides and the feet / head heights
	local hd = SoloNorm(Vector(v.x, v.y, 0))
	if (hd.Length() < 0.5) hd = Vector(1, 0, 0)
	local side = Vector(-hd.y, hd.x, 0) * 16.0
	local offs = [Vector(0, 0, 36), Vector(0, 0, 8), Vector(0, 0, 64), side + Vector(0, 0, 36), side * -1 + Vector(0, 0, 36)]
	local t = 0.0, dt = 0.05, prev = []
	foreach (o in offs) prev.append(from + o)
	while (t < 4.0) {
		t += dt
		local p = from + Vector(v.x * t, v.y * t, v.z * t - 0.5 * SOLO_GRAVITY * t * t)
		local stop = p.z <= targetZ + 8
		foreach (i, o in offs) {
			local end = stop ? Vector(aim.x, aim.y, targetZ + 8) + o : p + o
			if (SoloTrace(prev[i], end, Solo.bot).hit) return false
			prev[i] = end
		}
		if (stop) return true
	}
	return false
}

// Launch velocity from floor point L into the portal centre P, or null (too far / blocked)
::SoloFlingVelocity <- function(L, P) {
	local d = SoloFlat(P - L), dist = d.Length(), h = L.z - P.z
	if (h < 40) return null
	foreach (vz in [SOLO_JUMP_SPEED, 0.0]) {
		local t = SoloFallTime(vz, h)
		if (t <= 0) continue
		local hs = dist / t
		if (hs > SOLO_FLING_MAX_HSPEED) continue
		local dir = dist > 0.5 ? d * (1.0 / dist) : Vector(0, 0, 0)
		local v = Vector(dir.x * hs, dir.y * hs, vz)
		if (SoloFlingClear(L, v, P.z, P)) return v
	}
	return null
}

// Best launch spot: on a floor clearly above the portal, at the edge of the ledge (a long jump from further back came
// up short - the launch speed is not fully kept on the first frame - landed on the ledge and then just dropped in,
// without the fall speed; from the edge a short jump carries straight in). Already at an edge from which the jump
// works: right there (mp_coop_fan: the bot stood at the edge, and a spot "closer to the portal" on the far side of
// the pit was picked - a long walk around, and stuck). Else the edge spot nearest the bot - own level first.
// An edge: within 72u towards the portal the floor of that level ends.
::SoloFlingAtEdge <- function(f, P) {
	local d = SoloFlat(P - f)
	if (d.Length() < 1) return true
	d = SoloNorm(d)
	foreach (k in [24.0, 40.0, 56.0, 72.0]) {
		local c = f + d * k
		if (SoloFindFloor(c.x, c.y, f.z + 24, f.z - 24) == null) return true
	}
	return false
}
::SoloFlingLaunch <- function(portal) {
	local P = portal.GetOrigin(), from = SoloBotFloor()
	if (SoloFlingAtEdge(from, P)) { local v = SoloFlingVelocity(from, P); if (v != null) return { pos = from, v = v } }
	foreach (sameLevel in [true, false]) {
		local best = null, bestD = 999999.0
		foreach (r in [40.0, 56.0, 72.0, 88.0, 104.0, 120.0, 144.0, 176.0, 208.0, 240.0, 288.0, 336.0, 400.0]) {
			for (local i = 0; i < 24; i++) {
				local a = i * 3.14159265 / 12.0, c = P + Vector(cos(a) * r, sin(a) * r, 0)
				local f = sameLevel ? SoloFindFloor(c.x, c.y, from.z + 24, from.z - 24) : SoloFindFloor(c.x, c.y, from.z + 48, P.z + 40)
				if (f == null || SoloInHazard(f)) continue
				local cost = (f - from).Length() + fabs(f.z - from.z) * 2.0
				if (cost >= bestD || !SoloFlingAtEdge(f, P)) continue
				local fv = SoloFlingVelocity(f, P)
				if (fv == null) continue
				bestD = cost; best = { pos = f, v = fv }
			}
		}
		if (best != null) return best
	}
	local v = SoloFlingVelocity(from, P)
	return v != null ? { pos = from, v = v } : null
}

::SoloBotFlyIntoPortal <- function(portal) {
	local n = portal.GetForwardVector()
	if (n.z < 0.5) { SoloBotEnterPortal(portal); return }   // the wall approach uses any propulsion paint underfoot
	local L = SoloFlingLaunch(portal)
	if (L == null) { SoloHud("봇: 뛰어들 자리를 못 찾음 - 걸어서 들어감", 1.5); SoloBotEnterPortal(portal); return }
	SoloLog("fling: launch " + SoloVecStr(L.pos) + " v " + SoloVecStr(L.v) + " -> portal " + SoloVecStr(portal.GetOrigin()))
	SoloFling.s = { portal = portal, phase = "go", t0 = Time(), last = Solo.bot.GetOrigin(), launch = L }
	if ((Solo.bot.GetOrigin() - L.pos).Length() < 24) { SoloFlingLaunchNow(); return }
	SoloBotGoToThen(L.pos, [], function(ok) {
		local f = SoloFling.s
		if (f == null) return
		if ((Solo.bot.GetOrigin() - f.launch.pos).Length() > 48) { SoloFling.s = null; SoloHud("봇이 뛰어들 자리까지 못 감", 1.5); return }
		SoloFlingLaunchNow()
	})
	SoloHud("봇: 포탈로 뛰어들 자리로 이동", 1.2)
}

::SoloFlingLaunchNow <- function() {
	local f = SoloFling.s
	// re-aim from where the bot actually stands
	local v = SoloFlingVelocity(SoloBotFloor(), f.portal.GetOrigin())
	if (v == null) v = f.launch.v
	f.phase = "air"; f.t0 = Time(); f.last = Solo.bot.GetOrigin(); f.left <- false; f.v <- v
	SoloPathCancel(); SoloBot.move = null
	SoloBotFace(f.portal.GetOrigin())
	Solo.bot.SetVelocity(v)
	SoloHud("봇: 포탈로 뛰어듦", 1.0)
	SoloLog("fling: launched v " + SoloVecStr(v))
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
	local bot = Solo.bot, o = bot.GetOrigin()
	if ((o - f.last).Length() > 72) { SoloFling.s = null; SoloLog("fling: through the portal at speed " + bot.GetVelocity().Length()); return }
	f.last = o
	if (!f.portal.IsValid() || t - f.t0 > 4.0) { SoloFling.s = null; return }
	// (not SoloOnGround: its "vertical speed about 0" shortcut is also true at the top of the jump)
	local onGround = SoloTrace(o + Vector(0, 0, 2), o + Vector(0, 0, -6), bot).hit
	if (!onGround && t - f.t0 > 0.05) f.left = true
	if (onGround && f.left) {
		// right over the portal the probe touches the floor under its hole a moment before the teleport: not a landing
		if (SoloFlat(f.portal.GetOrigin() - o).Length() < 56 && t - f.t0 < 5.0) return
		SoloFling.s = null; SoloHud("봇: 포탈에 못 들어감", 1.2); return
	}
	if (!f.left) {
		// still on the ledge (a step-off launch): keep pushing at the launch speed until we drop off the edge
		if (t - f.t0 > 1.2) { SoloFling.s = null; SoloHud("봇: 포탈에 못 들어감", 1.2); return }
		local v0 = bot.GetVelocity()
		bot.SetVelocity(Vector(f.v.x, f.v.y, f.v.z > 0 && t - f.t0 < 0.05 ? f.v.z : v0.z))
		return
	}
	// air control: head for the portal centre so it lands inside
	local P = f.portal.GetOrigin(), v = bot.GetVelocity()
	local tl = SoloFallTime(v.z, o.z - P.z)
	if (tl <= 0.05) return
	local d = SoloFlat(P - o) * (1.0 / tl)
	if (d.Length() > SOLO_FLING_MAX_HSPEED) d = SoloNorm(d) * SOLO_FLING_MAX_HSPEED
	bot.SetVelocity(Vector(d.x, d.y, v.z))
}
Solo.tickFns.append(SoloFlingTick)

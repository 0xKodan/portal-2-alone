// Propulsion paint accelerates more strongly uphill. Slot 2 is driven by velocity, so apply the
// stock paint acceleration along the sampled runway and convert the takeoff speed along its slope.
::SOLO_PROPULSION_MAX <- 800.0
::SOLO_PROPULSION_ACCEL <- 500.0
::SOLO_PROPULSION_RAMP_ACCEL <- 1000.0
::SOLO_PROPULSION_BRAKE <- 1000.0

// A velocity set on a body standing on the ground loses one tick of ground friction (sv_friction 4 at 60 ticks:
// x(1 - 4/60)) before it moves - an 800 gel run went into a floor-level wall portal at ~747 (mp_coop_paint_rat_maze:
// the fling out came up short of the ledge). Set this much more so the speed that is really carried is the one meant.
::SOLO_GROUND_FRICTION_KEEP <- 1.0 - 4.0 / 60.0
::SoloGroundSpeedSet <- function(speed) {
	return speed > SOLO_WALK_SPEED ? speed / SOLO_GROUND_FRICTION_KEEP : speed
}

::SoloPropulsionFloor <- function(pos, z) {
	local tr = SoloTrace(Vector(pos.x, pos.y, z + 26), Vector(pos.x, pos.y, z - 26), SoloIgnore())
	local f = tr.hit && tr.frac > 0.001 ? tr.pos : null
	// a light bridge is an entity the world trace goes through, and painted it makes a runway too
	// (mp_coop_2paints_1bridge: the long jump up to the exit platform runs along one)
	local ez = SoloEntFloorZ(pos.x, pos.y, z + 26, f != null ? f.z + 0.5 : z - 26, "projected_wall_entity")
	return ez != null ? Vector(pos.x, pos.y, ez) : f
}

// Use the same live paint samples for straight walking segments and wall-portal approaches.
::SoloPropulsionMoveSpeed <- function(t, m, o, v, dir, distance, base, brake) {
	if (!m.useGel || dir.Length() < 0.5) return base
	local onGround = SoloOnGround(Solo.bot) && fabs(v.z) < 30
	local forward = SoloDot(SoloFlat(v), dir)
	if (!("speedRun" in m)) m.speedRun <- {
		id = 0, sent = t - 1.0, pending = [], samples = [], paint = 0, last = t, pos = o,
		speed = forward > base ? forward : base, carryUntil = forward > SOLO_WALK_SPEED + 40 ? t + 0.25 : 0.0
	}
	local r = m.speedRun
	local dt = t - r.last
	if (dt > 0.04) dt = 0.04
	local moved = SoloDot(SoloFlat(o - r.pos), dir)
	r.last = t; r.pos = o
	if (r.pending.len() > 0 && t - r.sent > 0.3) r.pending = []
	local painted = false, nearest = 32.0
	foreach (i, sample in r.samples) {
		local d = (sample.pos - o).Length()
		if (d >= nearest) continue
		nearest = d
		painted = (r.paint & (2 << (i * 2))) != 0
	}
	// Between live probes, use the runway survey that authorized this portal run.
	if (nearest == 32.0 && "portalRun" in m) {
		local p = m.portalRun.probe
		foreach (i, sample in p.samples) {
			local d = (sample.pos - o).Length()
			if (d >= nearest) continue
			nearest = d
			painted = (p.paint & (2 << (i * 2))) != 0
		}
	}
	if (onGround && distance > 20 && t - r.sent > 0.09 && r.pending.len() == 0) {
		local points = []
		foreach (ahead in [0.0, 24.0, 48.0, 72.0]) {
			if (ahead > distance - 4) break
			local f = SoloPropulsionFloor(o + dir * ahead, o.z)
			if (f == null || fabs(f.z - o.z) > SOLO_STEP_UP) break
			points.append({ pos = f })
		}
		if (points.len() > 0) SoloGelSend(r, t, points)
	}
	if (forward < r.speed * 0.65 && t >= r.carryUntil) r.speed = forward > base ? forward : base
	local speed = r.speed
	if (onGround && painted && moved > 0.5) speed += SOLO_PROPULSION_ACCEL * dt
	else if (onGround && t >= r.carryUntil) speed -= SOLO_PROPULSION_BRAKE * dt
	if (speed > SOLO_PROPULSION_MAX) speed = SOLO_PROPULSION_MAX
	if (brake) {
		local room = distance > 20 ? distance - 20 : 0.0
		local cap = sqrt(base * base + 2.0 * SOLO_PROPULSION_BRAKE * room)
		if (speed > cap) speed = cap
	}
	r.speed = speed > base ? speed : base
	return r.speed
}

::SoloPropulsionAfterPortal <- function(m, t, v) {
	if (!("speedRun" in m)) return
	delete m.speedRun
	if (SoloFlat(v).Length() <= SOLO_WALK_SPEED + 40) return
	local o = Solo.bot.GetOrigin()
	m.speedRun <- {
		id = 0, sent = t - 1.0, pending = [], samples = [], paint = 0, last = t, pos = o,
		speed = SoloFlat(v).Length(), carryUntil = t + 0.25
	}
}

::SoloPropulsionRunway <- function(s, cur, dir) {
	local from = cur.pos, last = from, distance = 0.0
	for (; distance < 576; distance += 24) {
		local f = SoloPropulsionFloor(from + dir * (distance + 24), last.z)
		if (f == null) break
		if (fabs(f.z - last.z) > SOLO_STEP_UP || SoloInHazard(f) ||
			!SoloClearBetween(last, f, f.z - last.z) || SoloPathCrossesFunnel(s, last, f, null)) return null
		last = f
	}
	if (distance < 72 || distance >= 576) return null

	// Refine the lip, then start the launch a few units back so the bot still has ground contact.
	local lo = distance, hi = distance + 24.0
	for (local i = 0; i < 5; i++) {
		local mid = (lo + hi) * 0.5
		if (SoloPropulsionFloor(from + dir * mid, last.z) != null) lo = mid
		else hi = mid
	}
	local length = lo - 8.0
	local lip = SoloPropulsionFloor(from + dir * length, last.z)
	if (lip == null) return null
	local back = SoloPropulsionFloor(from + dir * (length - 32.0), lip.z)
	if (back == null) return null
	local slope = (lip.z - back.z) / 32.0
	if (slope < 0.16) slope = 0.0

	// Sample the whole approach, including the incline. An isolated gel spot can't provide a runway.
	local samples = [], n = ceil(length / 32.0).tointeger()
	if (n > SOLO_GEL_BATCH) n = SOLO_GEL_BATCH
	local step = length / n, lastZ = from.z
	for (local i = 0; i < n; i++) {
		local p = SoloPropulsionFloor(from + dir * ((i + 0.5) * step), lastZ)
		if (p == null) return null
		samples.append({ pos = p })
		lastZ = p.z
	}
	return { node = cur, dir = dir, lip = lip, length = length, slope = slope, samples = samples, step = step }
}

// The speed (as energy, v^2) at each runway sample from the paint bits (2 << i*2 per sample): an unpainted one brakes.
::SoloPropulsionProfile <- function(z0, samples, step, mask) {
	local energy = SOLO_WALK_SPEED * SOLO_WALK_SPEED, profile = [energy]
	local lastZ = z0, paint = 0
	foreach (i, sample in samples) {
		local bit = 2 << (i * 2), painted = (mask & bit) != 0
		if (painted) paint = paint | bit
		local uphill = sample.pos.z - lastZ > step * 0.12
		local accel = painted ? (uphill ? SOLO_PROPULSION_RAMP_ACCEL : SOLO_PROPULSION_ACCEL) : -150.0
		energy += 2.0 * accel * step
		if (energy > SOLO_PROPULSION_MAX * SOLO_PROPULSION_MAX) energy = SOLO_PROPULSION_MAX * SOLO_PROPULSION_MAX
		if (energy < profile[0]) energy = profile[0]
		profile.append(energy)
		lastZ = sample.pos.z
	}
	return { profile = profile, paint = paint, energy = energy }
}

// A runway the native search found (path.nut SoloPathNativeEnd, waypoint type 10):
// [10, land xyz, takeoff xyz, dir xy, lip xyz, length, slope, horizontal, paint]. The samples are laid out again the
// way SoloPropulsionRunway lays them, so the bot's live paint check asks the same points the plugin did.
::SoloPropulsionNativeRun <- function(raw) {
	if (raw.len() < 16) return null
	local takeoff = Vector(raw[4], raw[5], raw[6]), dir = Vector(raw[7], raw[8], 0)
	local lip = Vector(raw[9], raw[10], raw[11]), length = raw[12].tofloat(), slope = raw[13].tofloat()
	local n = ceil(length / 32.0).tointeger()
	if (n > SOLO_GEL_BATCH) n = SOLO_GEL_BATCH
	if (n < 1) return null
	local step = length / n, lastZ = takeoff.z, samples = []
	for (local i = 0; i < n; i++) {
		local p = SoloPropulsionFloor(takeoff + dir * ((i + 0.5) * step), lastZ)
		if (p == null) { SoloLog("path native: propulsion runway sample " + i + " has no floor in the script"); return null }
		samples.append({ pos = p })
		lastZ = p.z
	}
	local pr = SoloPropulsionProfile(takeoff.z, samples, step, raw[15].tointeger())
	return { takeoff = takeoff, dir = dir, lip = lip, length = length, step = step, slope = slope,
		profile = pr.profile, horizontal = raw[14].tofloat(), samples = samples, paint = pr.paint }
}

::SoloPropulsionLandings <- function(s, r) {
	local pr = SoloPropulsionProfile(r.node.pos.z, r.samples, r.step, r.paint)
	local profile = pr.profile, paint = pr.paint, energy = pr.energy
	local speed = sqrt(energy)
	local horizontal = speed / sqrt(1.0 + r.slope * r.slope)
	local vz = r.slope > 0.0 ? horizontal * r.slope : SOLO_JUMP_SPEED
	if (horizontal < SOLO_WALK_SPEED * 1.5 || (r.slope > 0 && vz < 140)) return
	local above = r.lip.z + vz * vz / (2.0 * SOLO_GRAVITY)
	local below = r.lip.z - 180.0
	local far = horizontal * SoloFallTime(vz, r.lip.z - below)
	local alongGoal = SoloDot(SoloFlat(s.goal - r.lip), r.dir)
	local distances = [alongGoal]
	for (local d = floor(far / 32.0) * 32.0; d >= 160.0; d -= 32.0) distances.append(d)
	foreach (distance in distances) {
		if (distance < 144 || distance > far) continue
		local q = r.lip + r.dir * distance
		local f = SoloFindFloor(q.x, q.y, above, below)
		if (f == null || SoloKey(f) in s.closed ||
			(f - s.goal).Length() >= (r.node.pos - s.goal).Length() - SOLO_CELL) continue
		local flight = SoloFallTime(vz, r.lip.z - f.z)
		if (flight <= 0 || distance > horizontal * flight || distance < 0.78 * horizontal * flight) continue
		if (!SoloGelArcClear(s, r.lip, f, flight, 0.0, vz, null)) continue
		local run = { takeoff = r.node.pos, dir = r.dir, lip = r.lip, length = r.length, step = r.step,
			slope = r.slope, profile = profile, horizontal = horizontal, samples = r.samples, paint = paint }
		// Edge costs are in walking-distance units. The boost makes the flight much faster than walking.
		local speedCost = distance * SOLO_WALK_SPEED / horizontal
		SoloPathPush(s, r.node, f, r.length * 0.65 + speedCost + 60.0, "propulsion", null, run)
		return
	}
}

::SoloBotPropulsionTick <- function(t, m, wp, o, v) {
	local bot = Solo.bot, r = wp.gel
	if (t - m.wpT0 > 8.0) { SoloBotMoveFail("no_path", "봇: 주황 젤 롱점프 실패"); return }
	if (!("propulsion" in m) || m.propulsion.k != m.k) m.propulsion <- { k = m.k, started = null, launched = null }
	local g = m.propulsion
	if (g.started == null) {
		local d = SoloFlat(r.takeoff - o), distance = d.Length()
		if (distance > 5) {
			local speed = distance * 9.0
			local want = SoloNorm(d) * (speed < SOLO_WALK_SPEED ? speed : SOLO_WALK_SPEED)
			SoloBotVel(Vector(want.x, want.y, v.z))
			return
		}
		if (!SoloOnGround(bot) || fabs(o.z - r.takeoff.z) > 12) return
		SoloBotVel(Vector(0, 0, v.z))
		local check = SoloGelMovementProbe(m, t, r.samples)
		if (check.paint == null && t - check.sent <= 0.5) return
		if (check.paint == null || (check.paint & r.paint) != r.paint) {
			SoloBotMoveFail("no_path", "봇: 활주로의 주황 젤을 다시 확인해 주세요"); return
		}
		g.started = t
		SoloBotFace(wp.pos)
		SoloLog("propulsion: run " + SoloVecStr(o) + " -> " + SoloVecStr(r.lip) + " -> " + SoloVecStr(wp.pos))
	}

	if (g.launched == null) {
		local progress = SoloDot(SoloFlat(o - r.takeoff), r.dir)
		if (progress < 0) progress = 0.0
		local side = SoloFlat(r.takeoff + r.dir * progress - o)
		if (side.Length() > 32) { SoloBotMoveFail("no_path", "봇: 주황 젤 활주로를 벗어남"); return }
		if (progress >= r.length - 5.0) {
			// At speed the hull can already be above the centre's floor probe as it reaches the rim.
			if (fabs(o.z - r.lip.z) > 16 || (!SoloOnGround(bot) && (o.z < r.lip.z - 4 || v.z < -60))) {
				SoloLog("propulsion: missed lip at " + SoloVecStr(o) + " v " + SoloVecStr(v))
				SoloBotMoveFail("no_path", "봇: 주황 젤 도약점에 닿지 못함"); return
			}
			local vz = r.slope > 0.0 ? r.horizontal * r.slope : SOLO_JUMP_SPEED
			// native: a ramp throws the body by itself (keep the key on), a flat lip takes a real jump
			if (SOLO_NATIVE_MOVE) SoloBotVel(Vector(r.dir.x * r.horizontal, r.dir.y * r.horizontal, r.slope > 0.0 ? 0.0 : vz))
			else bot.SetVelocity(Vector(r.dir.x * r.horizontal, r.dir.y * r.horizontal, vz))
			g.launched = t
			SoloLog("propulsion: launch " + SoloVecStr(o) + " v " + SoloVecStr(bot.GetVelocity()))
			return
		}
		local segment = progress / r.step, i = segment.tointeger(), fraction = segment - i
		local energy = r.profile[i] + (r.profile[i + 1] - r.profile[i]) * fraction
		local speed = sqrt(energy) / sqrt(1.0 + r.slope * r.slope)
		local want = r.dir * speed + side * 3.0
		// native: forward along the runway - the speed paint itself makes the speed
		SoloBotVel(Vector(want.x, want.y, v.z))
		return
	}

	local d = SoloFlat(wp.pos - o), ahead = SoloDot(d, r.dir)
	if (t - g.launched > 0.25 && v.z <= 0 && SoloGelGroundContact(o)) {
		if (fabs(o.z - wp.pos.z) > 12 || (d.Length() > 55 && !SoloWalkableWide(o, wp.pos))) {
			SoloLog("propulsion: missed landing at " + SoloVecStr(o) + " v " + SoloVecStr(v))
			SoloBotMoveFail("no_path", "봇: 주황 젤 착지 지점에 닿지 못함"); return
		}
		SoloLog("propulsion: landed at " + SoloVecStr(o))
		SoloBotVel(Vector(0, 0, v.z))
		if (d.Length() > 55) {
			m.path[m.k] = { pos = wp.pos, type = "walk", portal = null }
			m.wpT0 = t; m.jumped = false; m.lastCheckT = t; m.lastCheckPos = o
			return
		}
		m.k++; m.wpT0 = t; m.jumped = false; m.lastCheckT = t; m.lastCheckPos = o
		return
	}
	local remaining = SoloFallTime(v.z, o.z - wp.pos.z)
	if (remaining < 0.03) {
		// The hull can be touching the landing while the floor probe is still just beyond the edge.
		if (fabs(o.z - wp.pos.z) <= 12 && ahead < 48) {
			local want = SoloNorm(d) * SOLO_WALK_SPEED
			SoloBotVel(Vector(want.x, want.y, v.z))
		}
		return
	}
	local speed = ahead / remaining
	local minSpeed = ahead > 96 || v.z > 0 ? r.horizontal * 0.76 : 0.0
	if (speed < minSpeed) speed = minSpeed
	if (speed > r.horizontal) speed = r.horizontal
	local side = (d - r.dir * ahead) * (1.0 / remaining)
	if (side.Length() > 75) side = SoloNorm(side) * 75.0
	local want = r.dir * speed + side
	SoloBotVel(Vector(want.x, want.y, v.z))   // (native: the air control, SoloAirWish)
}

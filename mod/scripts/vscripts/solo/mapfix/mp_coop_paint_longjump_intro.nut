// The upper catwalk is broken between its north end (y=-4096) and its south end cap (y=-4412). The fallen piece,
// railing and frames in the gap are static props TraceLine sees, so the planner climbed over them with jumps and
// drops: slow, often stuck on a ledge, and not the intended way across (a portal is). Keep the bot off the debris.
::SoloPathMapHazards = function(hazards) {
	hazards.append({ mins = Vector(296, -4396, 840), maxs = Vector(488, -4128, 1100) })
}

// The last room: three floor panels (rot_door_floor_1..3, x = 384, 0, -384) swing up one after another and drop again
// a few seconds later, with fixed gratings between them and the levers at the far end of panel 3. The run across has
// to be pinged ahead of the panels (or stacked before they come up): a ping at a panel that is still down went through
// its hole to the room floor 500u below, and the bot jumped down there. A ping ray that crosses a panel's raised
// surface and ends below it means that panel (the bot waits for it to come up: SoloMapMoveWait below).
::SOLO_LJ_PANEL_Z <- 897.0
// Over panel 3 a grating hangs along y = -1632 from z 922 up (x -512..-320): the panel's two lanes, one per lever
// (y -1544 / -1720). Nobody stands under it - a point there goes to the nearer lane.
::SoloLjLane <- function(p) {
	if (p.x > -512 && p.x < -300 && fabs(p.y + 1632) < 24) p = Vector(p.x, p.y < -1632 ? -1656.0 : -1608.0, p.z)
	return p
}
::SoloMapPingRay = function(eye, pos) {
	local d = pos - eye
	if (eye.x < -700 || eye.x > 900 || eye.y < -1950 || eye.y > -1250) return null
	if (d.z > -1.0 || eye.z < SOLO_LJ_PANEL_Z + 8 || pos.z > SOLO_LJ_PANEL_Z - 8) return null
	local t = (SOLO_LJ_PANEL_Z - eye.z) / d.z
	if (t <= 0.0 || t >= 1.0) return null
	local x = eye.x + d.x * t, y = eye.y + d.y * t
	if (y < -1776 || y > -1488) return null
	foreach (c in [384.0, 0.0, -384.0]) {
		if (fabs(x - c) > 120) continue
		local cx = x < c - 84 ? c - 84 : (x > c + 84 ? c + 84 : x)
		local cy = y < -1736 ? -1736.0 : (y > -1528 ? -1528.0 : y)
		return SoloLjLane(Vector(cx, cy, SOLO_LJ_PANEL_Z))
	}
	return null
}

// A move across (or onto) a panel that is down waits for it to come up, then goes at once (radial.nut,
// SoloBotMoveGate). The panels rise together and drop again one by one a few seconds later: the human times the run
// (or stacks it with waits), the bot only has to set off the moment the way is there.
::SOLO_LJ_PANELS <- [384.0, 0.0, -384.0]
::SoloLjInRoom <- function(p) { return p.x > -560 && p.x < 720 && p.y > -1800 && p.y < -1460 && p.z > 860 && p.z < 960 }
// Up = the door's roll is 0 (measured, tests/dbg_lj_panels.nut: -90 down, 0 up; read fresh every tick). The entity
// floors lag up to 0.25 s behind (entfloor.nut rebuilds on a timer): right after the panel came up they still showed it
// tilted, and a search then sent the bot onto the slope, where it caught on the edge. So the moment it is up, rebuild
// them before anything plans across it.
::SoloLjPanelUp <- function(c) {
	local n = c > 200 ? 1 : (c > -200 ? 2 : 3)
	local d = Entities.FindByName(null, "rot_door_floor_" + n)
	if (d == null || fabs(d.GetAngles().z) > 1.0) return false
	if (SoloEntFloorZ(c, -1632, 904.0, 888.0, "func_brush") == null) SoloEntFloorGeom()
	return true
}
::SoloMapMoveWait = function(from, dest) {
	if (!SoloLjInRoom(from) || !SoloLjInRoom(dest)) return null
	local lo = from.x < dest.x ? from.x : dest.x, hi = from.x < dest.x ? dest.x : from.x
	local down = []
	foreach (i, c in SOLO_LJ_PANELS) if (c + 104 > lo && c - 104 < hi && !SoloLjPanelUp(c)) down.append(i + 1)
	if (down.len() == 0) return null
	local s = "panel"
	foreach (n in down) s += " " + n
	return s + " down"
}

// The panels are never all up at once (1 up, 2 up, 1 down, 3 up, 2 down, 3 down): a move across several goes as far
// as it can now - the grating (or the start floor) right in front of the first panel that is down - and on from
// there the moment that one comes up (radial.nut, SoloBotMoveGate / SoloPanelWaitTick).
::SoloMapMoveStage = function(from, dest) {
	if (!SoloLjInRoom(from) || !SoloLjInRoom(dest)) return null
	local s = dest.x < from.x ? -1.0 : 1.0
	local order = s < 0 ? [384.0, 0.0, -384.0] : [-384.0, 0.0, 384.0]
	foreach (c in order) {
		if ((c - from.x) * s <= -104 || (c - dest.x) * s >= 104) continue   // behind the bot / beyond the goal
		if (fabs(from.x - c) <= 104 || SoloLjPanelUp(c)) continue           // standing on it / it is up
		// the floor on our side of it: a grating (x 128..256 / -256..-128) or the start floor (x > 512)
		local x = c - s * 192.0
		if (x > 480) x = 544.0
		if (x < -480) return null
		if ((x - from.x) * s <= 8) return null   // already there (or past)
		local y = from.y < -1720 ? -1720.0 : (from.y > -1520 ? -1520.0 : from.y)
		return SoloFindFloor(x, y, 913, 881)
	}
	return null
}

// Along the walkway (start floor, panels and gratings, all at 896-898 with 24u slits between them) a move goes in
// straight lines, no search: the body walks over the slits. Not with a panel down on the way, only with floor under
// each line but for slits, and not under the grating hanging over panel 3's middle (y -1632, x < -320): from one of
// panel 3's lanes to the other the way turns once (or twice) at x -296, in front of it. (The search made that a
// staircase of 24u corners the bot slowed down at, one after another - and took 0.17 s first.)
// Returns the points to turn at ([] = straight there), or null.
::SOLO_LJ_TURN_X <- -296.0
::SoloLjLine <- function(a, b) {
	local d = b - a
	if (fabs(d.y) > 0.5) {
		local f = (-1632.0 - a.y) / d.y
		if (f >= 0.0 && f <= 1.0 && a.x + d.x * f < -300) return false
	}
	local len = SoloFlat(d).Length(), steps = (len / 12.0).tointeger() + 1, miss = 0
	for (local i = 0; i <= steps; i++) {
		local q = a + d * (i.tofloat() / steps)
		// (the slits are 24u; sampled every ~12u their edges count too: three misses in a row there - 40 allows it)
		if (SoloFindFloor(q.x, q.y, 913, 881) == null) { if (++miss * (len / steps) > 40) return false }
		else miss = 0
	}
	return true
}
::SoloMapStraight = function(from, dest) {
	if (!SoloLjInRoom(from) || !SoloLjInRoom(dest) || fabs(from.z - 897) > 12 || fabs(dest.z - 897) > 12) return null
	if (from.y < -1745 || from.y > -1500 || dest.y < -1745 || dest.y > -1500) return null
	if (SoloMapMoveWait(from, dest) != null) return null
	local w0 = Vector(SOLO_LJ_TURN_X, from.y, 897), w1 = Vector(SOLO_LJ_TURN_X, dest.y, 897)
	foreach (via in [[], [w1], [w0], [w0, w1]]) {
		local pts = [from]
		foreach (w in via) pts.append(w)
		pts.append(dest)
		local ok = true
		for (local i = 0; ok && i + 1 < pts.len(); i++) ok = SoloLjLine(pts[i], pts[i + 1])
		if (!ok) continue
		SoloLog("walkway: straight to " + SoloVecStr(dest) + (via.len() > 0 ? " turning at x " + SOLO_LJ_TURN_X : ""))
		return via
	}
	return null
}

// A panel can drop again after the way across it was planned (or while the search ran): the bot then leapt into its
// hole. On the ground, with the next waypoint on a panel that is down: stop there, and go on once it is up again.
::SoloLjGuardTick <- function(t) {
	local m = SoloBot.move
	if (m == null || ("portalRun" in m) || m.k >= m.path.len()) return
	local bot = Solo.bot, o = bot.GetOrigin()
	if (!SoloLjInRoom(o) || !SoloOnGround(bot)) return
	local wp = m.path[m.k].pos
	if (wp.z < 860) return
	local lo = o.x < wp.x ? o.x : wp.x, hi = o.x < wp.x ? wp.x : o.x
	foreach (c in SOLO_LJ_PANELS) {
		// (a panel on the way to the waypoint - a straight walk's one waypoint can be beyond several - not the one
		// the bot stands on)
		if (c + 104 <= lo || c - 104 >= hi || fabs(o.x - c) <= 104 || SoloLjPanelUp(c)) continue
		local goal = m.goal
		SoloLog("panel at x " + c + " is down ahead of the bot at " + SoloVecStr(o) + " - wait in front of it, then on to " + SoloVecStr(goal))
		SoloPathCancel()
		SoloBot.move = null
		local v = bot.GetVelocity()
		bot.SetVelocity(Vector(0, 0, v.z))
		// (to the grating in front of it, if that is still ahead; then the same move again - a lever pull keeps its pull)
		SoloBotMoveGate(goal, ("retry" in m) ? m.retry : null)
		return
	}
}
Solo.tickFns.append(SoloLjGuardTick)

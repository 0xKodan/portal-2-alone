// Math / trace helpers

::SOLO_DEG <- 180.0 / PI

::SoloDot <- function(a, b) { return a.x * b.x + a.y * b.y + a.z * b.z }
::SoloCross <- function(a, b) { return Vector(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
::SoloNorm <- function(v) { local l = v.Length(); return l > 0.0001 ? v * (1.0 / l) : Vector(0, 0, 0) }
::SoloFlat <- function(v) { return Vector(v.x, v.y, 0) }
// Whether a handle kept from an earlier tick still names a live entity of class cls. IsValid() alone is not enough: an
// entity the game removes (UTIL_Remove) drops its script handle at once but stays in the entity list until the end of
// that frame, and finding it then (Entities.FindByClassname) gives it a new handle the game never clears. That handle
// stays valid after the entity is freed, and any call on it runs freed memory: the game crashed on GetForwardVector of a
// funnel segment (2026-12-14: the human's portal covered the bot's, the beam was rebuilt and the bot planned again in
// that same frame over the dying segment). A handle found in the list this tick is safe until the end of the tick.
::SoloEntAlive <- function(e, cls) {
	if (e == null || !e.IsValid()) return false
	local x = null
	while ((x = Entities.FindByClassname(x, cls)) != null) if (x == e) return true   // (== compares handles, no call)
	return false
}
// World-space AABB of an entity. GetBoundingMins/Maxs are in the entity's own (model) space: for a rotated brush
// (a yaw 180 fizzler: mp_coop_doors *37) origin + mins put the box mirrored to the other side of the origin.
::SoloEntWorldBox <- function(e) {
	local o = e.GetOrigin(), lo = e.GetBoundingMins(), hi = e.GetBoundingMaxs()
	local f = e.GetForwardVector(), u = e.GetUpVector(), l = SoloCross(u, f)   // model +X, +Z, +Y
	local mins = Vector(999999.0, 999999.0, 999999.0), maxs = Vector(-999999.0, -999999.0, -999999.0)
	foreach (x in [lo.x, hi.x]) foreach (y in [lo.y, hi.y]) foreach (z in [lo.z, hi.z]) {
		local p = o + f * x + l * y + u * z
		if (p.x < mins.x) mins.x = p.x; if (p.x > maxs.x) maxs.x = p.x
		if (p.y < mins.y) mins.y = p.y; if (p.y > maxs.y) maxs.y = p.y
		if (p.z < mins.z) mins.z = p.z; if (p.z > maxs.z) maxs.z = p.z
	}
	return { mins = mins, maxs = maxs }
}

// pitch/yaw (degrees) -> unit forward vector (Source convention: +pitch looks down)
::SoloAngVec <- function(pitch, yaw) {
	local p = pitch / SOLO_DEG, y = yaw / SOLO_DEG
	return Vector(cos(p) * cos(y), cos(p) * sin(y), -sin(p))
}
// direction -> [pitch, yaw]
::SoloVecAng <- function(d) {
	return [-atan2(d.z, sqrt(d.x * d.x + d.y * d.y)) * SOLO_DEG, atan2(d.y, d.x) * SOLO_DEG]
}

// Trace start->end ignoring `ignore`; returns { frac, pos, hit }
::SoloTrace <- function(start, end, ignore) {
	local frac = TraceLine(start, end, ignore)
	return { frac = frac, pos = start + (end - start) * frac, hit = frac < 1.0 }
}

// Estimate the surface normal at the point a ray (start, dir) hits, using two neighbour rays.
// Returns a unit normal facing back toward the ray origin (falls back to -dir).
::SoloSurfaceNormal <- function(start, dir, hitPos, ignore) {
	local up = fabs(dir.z) > 0.95 ? Vector(1, 0, 0) : Vector(0, 0, 1)
	local s1 = SoloNorm(SoloCross(dir, up)), s2 = SoloNorm(SoloCross(dir, s1))
	local dist = (hitPos - start).Length()
	local off = 3.0
	local a = SoloTrace(start + s1 * off, start + s1 * off + dir * (dist + 64), ignore)
	local b = SoloTrace(start + s2 * off, start + s2 * off + dir * (dist + 64), ignore)
	if (!a.hit || !b.hit) return dir * -1
	local n = SoloNorm(SoloCross(a.pos - hitPos, b.pos - hitPos))
	if (n.Length() < 0.5) return dir * -1
	if (SoloDot(n, dir) > 0) n = n * -1
	return n
}

// Standing on something? TraceLine only sees world brushes, so buttons, cubes, platforms and light
// bridges look like air to it; a (near) zero vertical speed means we are resting on *something*.
::SoloOnGround <- function(p) {
	if (fabs(p.GetVelocity().z) < 2.0) return true
	local o = p.GetOrigin()
	return SoloTrace(o + Vector(0, 0, 2), o + Vector(0, 0, -6), p).hit
}

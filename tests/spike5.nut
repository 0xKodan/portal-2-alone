// M0 spike 5: fire bot portals at known-portalable spots (info_placement_helper).
// Teleport P2 in front of helper, aim via cmd2 setang, FirePortal1. Then FirePortalDirection2 (vector), then portal_place.

::Spike <- { stage = 0, until = 0.0, t0 = 0.0, freeSince = 0.0, p1 = null, p2 = null, helpers = [], hi = 0, target = null, aimP = 0, aimY = 0 }

::SC <- function(c) { SoloLog("sc: " + c); SoloServerCmd(c) }
::LivePortals <- function() {
	local e = null, s = []
	while ((e = Entities.FindByClassname(e, "prop_portal")) != null)
		if (e.GetOrigin().Length() > 1) s.append(e)
	return s
}
::PortalsStr <- function() {
	local s = ""
	foreach (p in LivePortals()) s += " " + p + "@" + SoloVecStr(p.GetOrigin()) + " ang" + SoloVecStr(p.GetAngles())
	return s == "" ? " (none)" : s
}
::Gun <- function(p) {
	local g = null
	while ((g = Entities.FindByClassname(g, "weapon_portalgun")) != null)
		if (g.GetOwner() == p || g.GetMoveParent() == p) return g
	return null
}
::AimAngles <- function(from, to) {   // returns [pitch, yaw]
	local d = to - from
	local yaw = atan2(d.y, d.x) * 180.0 / PI
	local pitch = -atan2(d.z, sqrt(d.x * d.x + d.y * d.y)) * 180.0 / PI
	return [pitch, yaw]
}
::W <- function(t, s) { Spike.until = t + s; Spike.stage++ }

::SpikeStep <- function(t) {
	local S = Spike
	if (t < S.until) return
	if (S.t0 == 0.0) S.t0 = t
	switch (S.stage) {
	case 0:
		local ps = SoloPlayers()
		if (ps.len() >= 2 && ps[0].GetMoveParent() == null && ps[1].GetMoveParent() == null) {
			if (S.freeSince == 0.0) S.freeSince = t
			if (t - S.freeSince > 3.0) {
				S.p1 = ps[0]; S.p2 = ps[1]
				local h = null
				while ((h = Entities.FindByClassname(h, "info_placement_helper")) != null) {
					S.helpers.append(h)
					SoloLog("helper " + h + " name=" + h.GetName() + " org=" + SoloVecStr(h.GetOrigin()) + " ang=" + SoloVecStr(h.GetAngles()) + " fwd=" + SoloVecStr(h.GetForwardVector()) + " up=" + SoloVecStr(h.GetUpVector()))
				}
				SoloLog("portals at start:" + PortalsStr())
				W(t, 0.2)
			}
		} else { S.freeSince = 0.0; if (t - S.t0 > 120) { SoloTest(false, "players_free", "timeout"); S.stage = 99 } }
		break

	case 1: // place P2 in front of helper S.hi (try both normal guesses: fwd and up)
		if (S.hi >= S.helpers.len() * 2) { SoloTest(false, "bot_fireportal1_helper", "no helper worked"); S.stage = 20; break }
		local h = S.helpers[S.hi / 2]
		local n = (S.hi % 2 == 0) ? h.GetForwardVector() : h.GetUpVector()
		S.target = h.GetOrigin()
		local pos = S.target + n * 160
		pos.z = (n.z > 0.7) ? S.target.z + 8 : pos.z - 64      // floor helper: stand next to it
		if (n.z > 0.7) pos = S.target + Vector(150, 0, 8)
		S.p2.SetOrigin(pos); S.p2.SetVelocity(Vector(0, 0, 0))
		W(t, 0.4); break
	case 2:
		local a = AimAngles(S.p2.EyePosition(), S.target)
		S.aimP = a[0]; S.aimY = a[1]
		SC(format("cmd2 setang %.2f %.2f 0", a[0], a[1])); W(t, 0.3); break
	case 3: EntFireByHandle(Gun(S.p2), "FirePortal1", "", 0, null, null); W(t, 0.7); break
	case 4:
		local live = LivePortals()
		SoloLog("helper try " + S.hi + " p2 at " + SoloVecStr(S.p2.GetOrigin()) + " aim " + S.aimP + "," + S.aimY + " ->" + PortalsStr())
		if (live.len() > 0) {
			local d = (live[0].GetOrigin() - S.target).Length()
			SoloTest(d < 64, "bot_fireportal1_helper", "portal " + SoloVecStr(live[0].GetOrigin()) + " target " + SoloVecStr(S.target) + " dist " + d)
			SC("ss_force_primary_fullscreen 0"); W(t, 0.6)
		} else { S.hi++; S.stage = 1 }
		break
	case 5: SC("jpeg spike5_portal1 80"); W(t, 0.4); break

	// Vector semantics test for FirePortalDirection2: aim far off, give vector towards a point 70u beside the target
	case 6:
		SC("cmd2 setang 0 " + ((S.aimY + 180) % 360) + " 0"); W(t, 0.3); break
	case 7:
		local h = S.helpers[S.hi / 2]
		local side = h.GetLeftVector()
		local tgt2 = S.target + side * 90
		local d = tgt2 - S.p2.EyePosition(); d.Norm()
		SoloLog("FirePortalDirection2 vector " + SoloVecStr(d) + " toward " + SoloVecStr(tgt2))
		EntFireByHandle(Gun(S.p2), "FirePortalDirection2", format("%.4f %.4f %.4f", d.x, d.y, d.z), 0, null, null)
		W(t, 0.8); break
	case 8: SoloLog("after FPD2(vector):" + PortalsStr()); W(t, 0.2); break
	case 9:
		local h = S.helpers[S.hi / 2]
		local tgt2 = S.target - h.GetLeftVector() * 90
		local a = AimAngles(S.p2.EyePosition(), tgt2)
		SoloLog("FirePortalDirection2 angles " + a[0] + " " + a[1] + " toward " + SoloVecStr(tgt2))
		EntFireByHandle(Gun(S.p2), "FirePortalDirection2", format("%.3f %.3f 0", a[0], a[1]), 0, null, null)
		W(t, 0.8); break
	case 10: SoloLog("after FPD2(angles):" + PortalsStr()); SC("jpeg spike5_portal2 80"); W(t, 0.4); break

	// assist: portal_place <linkage> <portal#> x y z p y r  -- try linkage 1 and 2 at target +- up offset
	case 11:
		local h = S.helpers[S.hi / 2], a = h.GetAngles(), o = S.target + h.GetLeftVector() * 200
		SC(format("portal_place 1 0 %.1f %.1f %.1f %.1f %.1f %.1f", o.x, o.y, o.z, a.x, a.y, a.z)); W(t, 0.6); break
	case 12: SoloLog("after portal_place 1 0:" + PortalsStr()); W(t, 0.2); break
	case 13:
		local h = S.helpers[S.hi / 2], a = h.GetAngles(), o = S.target - h.GetLeftVector() * 200
		SC(format("portal_place 2 1 %.1f %.1f %.1f %.1f %.1f %.1f", o.x, o.y, o.z, a.x, a.y, a.z)); W(t, 0.6); break
	case 14: SoloLog("after portal_place 2 1:" + PortalsStr()); SC("jpeg spike5_place 80"); W(t, 0.4); break

	case 20: SC("ss_force_primary_fullscreen 0"); W(t, 0.5); break
	case 21: SC("quit"); S.stage = 100; break
	default:
		if (S.stage == 99) { SC("quit"); S.stage = 100 }
		else if (S.stage < 100) S.stage++
	}
}
Solo.tickFns.append(SpikeStep)
SoloLog("spike5 armed")

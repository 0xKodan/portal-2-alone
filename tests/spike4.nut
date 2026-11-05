// M0 spike 4: does the bot actually create portals? aim with cmd2 setang -> gun FirePortal1.
// Then test FirePortalDirection param semantics (vector vs angles).

::Spike <- { stage = 0, until = 0.0, t0 = 0.0, freeSince = 0.0, p1 = null, p2 = null, i = 0, hit = null, hitDir = null }

::SC <- function(c) { SoloServerCmd(c) }
::LivePortals <- function() {
	local e = null, s = []
	while ((e = Entities.FindByClassname(e, "prop_portal")) != null)
		if (e.GetOrigin().Length() > 1) s.append(e)
	return s
}
::PortalsStr <- function() {
	local s = ""
	foreach (p in LivePortals()) s += " " + p + "@" + SoloVecStr(p.GetOrigin()) + " ang" + SoloVecStr(p.GetAngles())
	return s
}
::Gun <- function(p) {
	local g = null
	while ((g = Entities.FindByClassname(g, "weapon_portalgun")) != null)
		if (g.GetOwner() == p || g.GetMoveParent() == p) return g
	return null
}
::AngVec <- function(pitch, yaw) {
	local p = pitch * PI / 180.0, y = yaw * PI / 180.0
	return Vector(cos(p) * cos(y), cos(p) * sin(y), -sin(p))
}
::W <- function(t, s) { Spike.until = t + s; Spike.stage++ }

::Dirs <- []
foreach (pitch in [0, 25, -25, 50, 80, -60]) for (local yaw = 0; yaw < 360; yaw += 30) Dirs.append([pitch, yaw])

::SpikeStep <- function(t) {
	local S = Spike
	if (t < S.until) return
	if (S.t0 == 0.0) S.t0 = t
	switch (S.stage) {
	case 0:
		local ps = SoloPlayers()
		if (ps.len() >= 2 && ps[0].GetMoveParent() == null && ps[1].GetMoveParent() == null) {
			if (S.freeSince == 0.0) S.freeSince = t
			if (t - S.freeSince > 3.0) { S.p1 = ps[0]; S.p2 = ps[1]; SoloLog("P2 gun=" + Gun(S.p2)); W(t, 0.2) }
		} else { S.freeSince = 0.0; if (t - S.t0 > 120) { SoloTest(false, "players_free", "timeout"); S.stage = 99 } }
		break
	case 1:
		if (S.i >= Dirs.len()) { SoloTest(false, "fireportal1_after_setang", "no portal in " + Dirs.len() + " dirs"); S.stage = 30; break }
		SC("cmd2 setang " + Dirs[S.i][0] + " " + Dirs[S.i][1] + " 0"); W(t, 0.25); break
	case 2: EntFireByHandle(Gun(S.p2), "FirePortal1", "", 0, null, null); W(t, 0.6); break
	case 3:
		local live = LivePortals()
		if (live.len() > 0) {
			local d = Dirs[S.i]
			S.hit = live[0].GetOrigin(); S.hitDir = AngVec(d[0], d[1])
			local eye = S.p2.EyePosition(), dir = S.hit - eye; dir.Norm()
			SoloTest(true, "fireportal1_after_setang", "aim " + d[0] + "," + d[1] + " portal" + PortalsStr() + " eye->portal " + SoloVecStr(dir) + " aimvec " + SoloVecStr(S.hitDir))
			SC("ss_force_primary_fullscreen 0"); W(t, 0.8)
		} else { S.i++; S.stage = 1 }
		break
	case 4: SC("jpeg spike4_portal1 80"); W(t, 0.5); break
	// FirePortalDirection2 with a VECTOR = same aim dir (should land next to/over portal 1 region)
	case 5:
		SC("cmd2 setang 0 " + ((Dirs[S.i][1] + 180) % 360) + " 0")   // look away so eye angles don't help
		W(t, 0.3); break
	case 6:
		local v = S.hitDir
		EntFireByHandle(Gun(S.p2), "FirePortalDirection2", format("%.3f %.3f %.3f", v.x, v.y, v.z), 0, null, null)
		W(t, 0.8); break
	case 7: SoloLog("after FirePortalDirection2(vector): " + PortalsStr()); W(t, 0.2); break
	case 8: // FirePortalDirection1 with ANGLES of aim
		local d = Dirs[S.i]
		EntFireByHandle(Gun(S.p2), "FirePortalDirection1", d[0] + " " + d[1] + " 0", 0, null, null)
		W(t, 0.8); break
	case 9: SoloLog("after FirePortalDirection1(angles " + Dirs[S.i][0] + " " + Dirs[S.i][1] + " 0): " + PortalsStr()); SC("jpeg spike4_portal2 80"); W(t, 0.5); break

	case 30: SC("ss_force_primary_fullscreen 0"); W(t, 0.5); break
	case 31: SC("quit"); S.stage = 100; break
	default:
		if (S.stage == 99) { SC("quit"); S.stage = 100 }
		else if (S.stage < 100) S.stage++
	}
}
Solo.tickFns.append(SpikeStep)
SoloLog("spike4 armed")

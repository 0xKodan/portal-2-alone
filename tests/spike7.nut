// M0 spike 7: "identity swap" character switch.
// Human always plays slot-1 entity (fullscreen, native input). Switch = swap position/view/team/model/portal linkage/name.

::Spike <- { stage = 0, until = 0.0, t0 = 0.0, freeSince = 0.0, p1 = null, p2 = null, helpers = [], portalP2 = null, portalP1 = null, snap = null }
::SC <- function(c) { SoloLog("sc: " + c); SoloServerCmd(c) }
::W <- function(t, s) { Spike.until = t + s; Spike.stage++ }
::LivePortals <- function() {
	local e = null, s = []
	while ((e = Entities.FindByClassname(e, "prop_portal")) != null) if (e.GetOrigin().Length() > 1) s.append(e)
	return s
}
::PortalsStr <- function() {
	local s = ""
	foreach (p in LivePortals()) s += " " + p + "@" + SoloVecStr(p.GetOrigin())
	return s == "" ? " (none)" : s
}
::Gun <- function(p) {
	local g = null
	while ((g = Entities.FindByClassname(g, "weapon_portalgun")) != null) if (g.GetOwner() == p || g.GetMoveParent() == p) return g
	return null
}
::AimAngles <- function(from, to) {
	local d = to - from
	return [-atan2(d.z, sqrt(d.x * d.x + d.y * d.y)) * 180.0 / PI, atan2(d.y, d.x) * 180.0 / PI]
}
::EyeEnt <- function(slot) {
	local tn = "solo_eye" + slot, e = Entities.FindByName(null, tn)
	if (e) return e
	e = Entities.CreateByClassname("info_target"); e.__KeyValueFromString("targetname", tn)
	local mm = Entities.CreateByClassname("logic_measure_movement")
	mm.__KeyValueFromString("targetname", "solo_mm" + slot)
	mm.__KeyValueFromString("MeasureType", "1")
	EntFireByHandle(mm, "SetMeasureReference", "solo_mm" + slot, 0, null, null)
	EntFireByHandle(mm, "SetTargetReference", "solo_mm" + slot, 0, null, null)
	EntFireByHandle(mm, "SetTarget", tn, 0, null, null)
	EntFireByHandle(mm, "SetMeasureTargetHandle", "", 0, null, null)
	return e
}
::Desc <- function(p) {
	return p + " name=" + p.GetName() + " team=" + p.GetTeam() + " model=" + p.GetModelName() + " org=" + SoloVecStr(p.GetOrigin())
}

// Swap everything between the two player entities
::IdentitySwap <- function(a, b) {
	local ea = Entities.FindByName(null, "solo_eye1").GetAngles(), eb = Entities.FindByName(null, "solo_eye2").GetAngles()
	local oa = a.GetOrigin(), ob = b.GetOrigin(), va = a.GetVelocity(), vb = b.GetVelocity()
	local ta = a.GetTeam(), tb = b.GetTeam(), ma = a.GetModelName(), mb = b.GetModelName(), na = a.GetName(), nb = b.GetName()
	SoloLog("swap: a eye " + SoloVecStr(ea) + " b eye " + SoloVecStr(eb))
	a.SetOrigin(ob); b.SetOrigin(oa); a.SetVelocity(vb); b.SetVelocity(va)
	SC(format("cmd1 setang %.2f %.2f 0", eb.x, eb.y)); SC(format("cmd2 setang %.2f %.2f 0", ea.x, ea.y))
	a.SetTeam(tb); b.SetTeam(ta)
	a.SetModel(mb); b.SetModel(ma)
	a.__KeyValueFromString("targetname", nb); b.__KeyValueFromString("targetname", na)
	// portal ownership: linkage ids follow team (blue=1, orange=2)
	SC("cmd1 change_portalgun_linkage_id " + (tb == 3 ? 1 : 2))
	SC("cmd2 change_portalgun_linkage_id " + (ta == 3 ? 1 : 2))
}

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
				while ((h = Entities.FindByClassname(h, "info_placement_helper")) != null) S.helpers.append(h)
				// eye measurement per player (measure target set by handle via name)
				S.p1.__KeyValueFromString("targetname", "blue"); S.p2.__KeyValueFromString("targetname", "red")
				foreach (slot in [1, 2]) {
					EyeEnt(slot)
					EntFireByHandle(Entities.FindByName(null, "solo_mm" + slot), "SetMeasureTarget", slot == 1 ? "blue" : "red", 0, null, null)
					EntFireByHandle(Entities.FindByName(null, "solo_mm" + slot), "Enable", "", 0, null, null)
				}
				SoloLog("before: P1 " + Desc(S.p1)); SoloLog("before: P2 " + Desc(S.p2))
				SoloLog("blueIdx=" + GetBluePlayerIndex() + " orangeIdx=" + GetOrangePlayerIndex())
				W(t, 0.3)
			}
		} else { S.freeSince = 0.0; if (t - S.t0 > 120) S.stage = 99 }
		break
	// both players put a portal on a helper each (P2 -> helper0, P1 -> helper1)
	case 1: S.p2.SetOrigin(S.helpers[0].GetOrigin() + Vector(0, -160, -64)); S.p1.SetOrigin(S.helpers[1].GetOrigin() + Vector(0, -160, -64)); W(t, 0.4); break
	case 2:
		local a2 = AimAngles(S.p2.EyePosition(), S.helpers[0].GetOrigin()), a1 = AimAngles(S.p1.EyePosition(), S.helpers[1].GetOrigin())
		SC(format("cmd2 setang %.2f %.2f 0", a2[0], a2[1])); SC(format("cmd1 setang %.2f %.2f 0", a1[0], a1[1])); W(t, 0.3); break
	case 3: EntFireByHandle(Gun(S.p2), "FirePortal1", "", 0, null, null); EntFireByHandle(Gun(S.p1), "FirePortal1", "", 0, null, null); W(t, 0.8); break
	case 4:
		SoloLog("portals:" + PortalsStr())
		foreach (p in LivePortals()) {
			if ((p.GetOrigin() - S.helpers[0].GetOrigin()).Length() < 64) S.portalP2 = p
			if ((p.GetOrigin() - S.helpers[1].GetOrigin()).Length() < 64) S.portalP1 = p
		}
		SoloLog("P2 portal=" + S.portalP2 + " P1 portal=" + S.portalP1)
		SC("ss_force_primary_fullscreen 0"); W(t, 0.8); break
	case 5: SC("jpeg spike7_before 70"); W(t, 0.5); break

	case 6: IdentitySwap(S.p1, S.p2); W(t, 1.0); break
	case 7:
		SoloLog("after: P1 " + Desc(S.p1)); SoloLog("after: P2 " + Desc(S.p2))
		SoloLog("blueIdx=" + GetBluePlayerIndex() + " orangeIdx=" + GetOrangePlayerIndex())
		SC("jpeg spike7_swapped_split 70"); W(t, 0.5); break
	case 8: SC("ss_force_primary_fullscreen 1"); W(t, 0.8); break
	case 9: SC("jpeg spike7_swapped_full 70"); W(t, 0.5); break
	// Human (P1 entity, now P-body identity) fires portal 1 at helper1 -> should MOVE the old P-body portal
	case 10:
		S.snap = S.portalP2 ? S.portalP2.GetOrigin() : null
		local a1 = AimAngles(S.p1.EyePosition(), S.helpers[0].GetOrigin() + Vector(-64, 0, 0))
		SC(format("cmd1 setang %.2f %.2f 0", a1[0], a1[1])); W(t, 0.3); break
	case 11: EntFireByHandle(Gun(S.p1), "FirePortal1", "", 0, null, null); W(t, 0.8); break
	case 12:
		SoloLog("after human fire:" + PortalsStr())
		local moved = S.portalP2 && S.snap && (S.portalP2.GetOrigin() - S.snap).Length() > 1
		SoloTest(moved, "swap_linkage_human_controls_pbody_portal", "old P-body portal " + S.portalP2 + " now " + (S.portalP2 ? SoloVecStr(S.portalP2.GetOrigin()) : "null"))
		SC("jpeg spike7_human_fire 70"); W(t, 0.5); break
	// swap back
	case 13: IdentitySwap(S.p1, S.p2); W(t, 1.0); break
	case 14:
		SoloLog("back: P1 " + Desc(S.p1)); SoloLog("back: P2 " + Desc(S.p2))
		SoloTest(S.p1.GetTeam() == 3 && S.p1.GetModelName().find("ballbot") != null, "swap_back", "")
		SC("jpeg spike7_back 70"); W(t, 0.5); break
	case 15: SC("ss_force_primary_fullscreen 0"); W(t, 0.5); break
	case 16: SC("quit"); S.stage = 100; break
	default:
		if (S.stage == 99) { SC("quit"); S.stage = 100 }
		else if (S.stage < 100) S.stage++
	}
}
Solo.tickFns.append(SpikeStep)
SoloLog("spike7 armed")

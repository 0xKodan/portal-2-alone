// M0 spike 8: identity swap + portal relocation so each colour stays where it was.
IncludeScript("solo/tests/spike7")   // reuse helpers (IdentitySwap etc.); replace its step fn
Solo.tickFns.clear()

::Spike <- { stage = 0, until = 0.0, t0 = 0.0, freeSince = 0.0, p1 = null, p2 = null, helpers = [], pA = null, pP = null, posA = null, angA = null, posP = null, angP = null }

::FindPortalNear <- function(pos) {
	foreach (p in LivePortals()) if ((p.GetOrigin() - pos).Length() < 64) return p
	return null
}

::Spike8Step <- function(t) {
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
				S.p1.__KeyValueFromString("targetname", "blue"); S.p2.__KeyValueFromString("targetname", "red")
				foreach (slot in [1, 2]) {
					EyeEnt(slot)
					EntFireByHandle(Entities.FindByName(null, "solo_mm" + slot), "SetMeasureTarget", slot == 1 ? "blue" : "red", 0, null, null)
					EntFireByHandle(Entities.FindByName(null, "solo_mm" + slot), "Enable", "", 0, null, null)
				}
				W(t, 0.3)
			}
		} else { S.freeSince = 0.0; if (t - S.t0 > 120) S.stage = 99 }
		break
	// stand on the floor (helpers at z=39; floor is z=0)
	case 1: S.p2.SetOrigin(Vector(S.helpers[0].GetOrigin().x, -705, 0)); S.p1.SetOrigin(Vector(S.helpers[1].GetOrigin().x, -705, 0)); W(t, 0.4); break
	case 2:
		local a2 = AimAngles(S.p2.EyePosition(), S.helpers[0].GetOrigin()), a1 = AimAngles(S.p1.EyePosition(), S.helpers[1].GetOrigin())
		SC(format("cmd2 setang %.2f %.2f 0", a2[0], a2[1])); SC(format("cmd1 setang %.2f %.2f 0", a1[0], a1[1])); W(t, 0.3); break
	case 3: EntFireByHandle(Gun(S.p2), "FirePortal1", "", 0, null, null); EntFireByHandle(Gun(S.p1), "FirePortal1", "", 0, null, null); W(t, 0.8); break
	case 4:
		S.pP = FindPortalNear(S.helpers[0].GetOrigin()); S.pA = FindPortalNear(S.helpers[1].GetOrigin())
		if (S.pP == S.pA) S.pA = null
		SoloLog("A0(atlas)=" + S.pA + " P0(pbody)=" + S.pP + " all:" + PortalsStr())
		if (!S.pA || !S.pP) { SoloTest(false, "spike8_setup", "missing portal"); S.stage = 30; break }
		S.posA = S.pA.GetOrigin(); S.angA = S.pA.GetAngles(); S.posP = S.pP.GetOrigin(); S.angP = S.pP.GetAngles()
		SC("ss_force_primary_fullscreen 0"); W(t, 0.8); break
	case 5: SC("jpeg spike9_before 70"); W(t, 0.4); break
	case 6: IdentitySwap(S.p1, S.p2); W(t, 0.6); break
	// after linkage swap: A0 is group 2 idx 0 (should go to P-body's spot), P0 is group 1 idx 0 (to Atlas' spot)
	case 7:   // variant: NewLocation input on both at once
		EntFireByHandle(S.pA, "NewLocation", format("%.2f %.2f %.2f %.2f %.2f %.2f", S.posP.x, S.posP.y, S.posP.z, S.angP.x, S.angP.y, S.angP.z), 0, null, null)
		EntFireByHandle(S.pP, "NewLocation", format("%.2f %.2f %.2f %.2f %.2f %.2f", S.posA.x, S.posA.y, S.posA.z, S.angA.x, S.angA.y, S.angA.z), 0, null, null)
		W(t, 0.5); break
	case 8:
		local ok = (S.pA.GetOrigin() - S.posP).Length() < 2 && (S.pP.GetOrigin() - S.posA).Length() < 2
		SoloLog("after NewLocation: A0@" + SoloVecStr(S.pA.GetOrigin()) + " P0@" + SoloVecStr(S.pP.GetOrigin()) + " ok=" + ok)
		if (!ok) {  // variant 2: never_fail + portal_place sequence
			SC("sv_portal_placement_never_fail 1")
			SC(format("portal_place 2 0 %.2f %.2f %.2f %.2f %.2f %.2f", S.posP.x, S.posP.y, S.posP.z, S.angP.x, S.angP.y, S.angP.z))
			SC(format("portal_place 1 0 %.2f %.2f %.2f %.2f %.2f %.2f", S.posA.x, S.posA.y, S.posA.z, S.angA.x, S.angA.y, S.angA.z))
			SC("sv_portal_placement_never_fail 0")
		}
		W(t, 0.8); break
	case 9:
		SoloLog("after relocation: A0 " + S.pA + "@" + SoloVecStr(S.pA.GetOrigin()) + " P0 " + S.pP + "@" + SoloVecStr(S.pP.GetOrigin()) + " all:" + PortalsStr())
		SoloTest((S.pA.GetOrigin() - S.posP).Length() < 2 && (S.pP.GetOrigin() - S.posA).Length() < 2, "portal_relocate_swap", "")
		SC("jpeg spike9_after_split 70"); W(t, 0.4); break
	case 10: SC("ss_force_primary_fullscreen 1"); W(t, 0.8); break
	case 11: SC("jpeg spike9_after_full 70"); W(t, 0.4); break
	case 30: SC("ss_force_primary_fullscreen 0"); W(t, 0.4); break
	case 31: SC("quit"); S.stage = 100; break
	default:
		if (S.stage == 99) { SC("quit"); S.stage = 100 }
		else if (S.stage < 100) S.stage++
	}
}
Solo.tickFns.append(Spike8Step)
SoloLog("spike9 armed")


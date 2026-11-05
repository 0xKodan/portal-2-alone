// M0 spike 3: isolate input routing + portal firing semantics.
// Each "trial" = run setup cmd, hold, run release cmd, log who moved.

::Spike <- { stage = 0, until = 0.0, t0 = 0.0, freeSince = 0.0, p1 = null, p2 = null, m1 = null, m2 = null,
	trial = 0, sweep = 0, mm2 = false }

::SC <- function(c) { SoloLog("servercmd: " + c); SoloServerCmd(c) }
::Moved <- function(a, b) { return SoloVecStr(b - a) }

// trials: [label, press, release]
::Trials <- [
	["plain +forward", "+forward", "-forward"],
	["cmd1 +forward", "cmd1 +forward", "cmd1 -forward"],
	["cmd2 +forward", "cmd2 +forward", "cmd2 -forward"],
	["in_forceuser 1 +forward", "in_forceuser 1; +forward", "-forward; in_forceuser 0"],
	["swap_ss_input then +forward", "swap_ss_input; +forward", "-forward; swap_ss_input"],
	["cmd2 +moveleft", "cmd2 +moveleft", "cmd2 -moveleft"],
]

::EyeOf <- function(slot) {   // logic_measure_movement eye angles for player 1/2
	local tn = "solo_eye" + slot
	local e = Entities.FindByName(null, tn)
	if (e == null) {
		e = Entities.CreateByClassname("info_target"); e.__KeyValueFromString("targetname", tn)
		local mm = Entities.CreateByClassname("logic_measure_movement")
		mm.__KeyValueFromString("targetname", "solo_mm" + slot)
		mm.__KeyValueFromString("MeasureType", "1")
		EntFireByHandle(mm, "SetMeasureReference", "solo_mm" + slot, 0, null, null)
		EntFireByHandle(mm, "SetTargetReference", "solo_mm" + slot, 0, null, null)
		EntFireByHandle(mm, "SetTarget", tn, 0, null, null)
		EntFireByHandle(mm, "SetMeasureTarget", "solo_p" + slot, 0, null, null)
		EntFireByHandle(mm, "Enable", "", 0, null, null)
		return null
	}
	return e
}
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
::W <- function(t, s) { Spike.until = t + s; Spike.stage++ }

// direction sweep for FirePortalDirection: param strings
::Sweep <- []
foreach (pitch in [0, 30, -30, 60]) foreach (yaw in [0, 45, 90, 135, 180, 225, 270, 315]) Sweep.append([pitch, yaw])

::SpikeStep <- function(t) {
	local S = Spike
	if (t < S.until) return
	if (S.t0 == 0.0) S.t0 = t

	switch (S.stage) {
	case 0:
		local ps = SoloPlayers()
		if (ps.len() >= 2 && ps[0].GetMoveParent() == null && ps[1].GetMoveParent() == null) {
			if (S.freeSince == 0.0) S.freeSince = t
			if (t - S.freeSince > 8.0) {
				S.p1 = ps[0]; S.p2 = ps[1]
				S.p1.__KeyValueFromString("targetname", "solo_p1")
				S.p2.__KeyValueFromString("targetname", "solo_p2")
				EyeOf(1); EyeOf(2)
				SoloTest(true, "players_free", "after " + (t - S.t0) + "s")
				W(t, 0.5)
			}
		} else { S.freeSince = 0.0; if (t - S.t0 > 120) { SoloTest(false, "players_free", "timeout"); S.stage = 99 } }
		break

	case 1: // input trials loop
		if (S.trial >= Trials.len()) { S.stage = 10; break }
		S.m1 = S.p1.GetOrigin(); S.m2 = S.p2.GetOrigin()
		SC(Trials[S.trial][1]); W(t, 0.8); break
	case 2:
		SC(Trials[S.trial][2])
		SoloLog("TRIAL '" + Trials[S.trial][0] + "': p1 " + Moved(S.m1, S.p1.GetOrigin()) + " p2 " + Moved(S.m2, S.p2.GetOrigin()))
		S.trial++; S.until = t + 0.6; S.stage = 1; break

	case 10: SC("cmd2 setang 10 90 0"); W(t, 0.4); break
	case 11:
		local e = EyeOf(2)
		SoloTest(e != null && fabs(e.GetAngles().y - 90) < 3 && fabs(e.GetAngles().x - 10) < 3, "cmd2_setang", "p2 eye ang=" + (e ? SoloVecStr(e.GetAngles()) : "null"))
		SC("cmd1 setang 10 200 0"); W(t, 0.4); break
	case 12:
		local e = EyeOf(1)
		SoloTest(e != null && fabs(e.GetAngles().y - (-160)) < 3, "cmd1_setang", "p1 eye ang=" + (e ? SoloVecStr(e.GetAngles()) : "null"))
		W(t, 0.2); break

	// ---- view swap: what is on screen? ----
	case 20: SC("ss_force_primary_fullscreen 1; swap_ss_input"); W(t, 1.0); break
	case 21: SC("jpeg spike3_swap_on 80"); W(t, 0.5); break
	case 22: SC("swap_ss_input"); W(t, 1.0); break
	case 23: SC("jpeg spike3_swap_off 80"); W(t, 0.5); break
	case 24: SC("in_forceuser 1"); W(t, 1.0); break
	case 25: SC("jpeg spike3_forceuser1 80"); W(t, 0.5); break
	case 26: SC("in_forceuser 0"); W(t, 0.5); break

	// ---- FirePortalDirection semantics sweep ----
	case 30:
		if (S.sweep >= Sweep.len()) { SoloLog("sweep exhausted"); S.stage = 40; break }
		local g = Gun(S.p2), d = Sweep[S.sweep]
		// angles-style param
		EntFireByHandle(g, "FirePortalDirection1", d[0] + " " + d[1] + " 0", 0, null, null)
		W(t, 0.6); break
	case 31:
		local live = LivePortals()
		if (live.len() > 0) {
			local d = Sweep[S.sweep], eye = S.p2.EyePosition(), po = live[0].GetOrigin()
			local dir = po - eye; dir.Norm()
			SoloLog("PORTAL after FirePortalDirection1 '" + d[0] + " " + d[1] + " 0': " + PortalsStr() + " eye->portal dir=" + SoloVecStr(dir))
			SC("jpeg spike3_firedir 80")
			S.until = t + 0.5; S.stage = 32
		} else { S.sweep++; S.until = t + 0.1; S.stage = 30 }
		break
	case 32: // second portal with same direction param (should land at same spot? => tells us param semantics) + 1 degree offset yaw
		local g = Gun(S.p2), d = Sweep[S.sweep]
		EntFireByHandle(g, "FirePortalDirection2", d[0] + " " + (d[1] + 15) + " 0", 0, null, null)
		W(t, 0.8); break
	case 33: SoloLog("PORTALS after FirePortalDirection2 yaw+15: " + PortalsStr()); SC("jpeg spike3_firedir2 80"); W(t, 0.5); break

	case 40:
		SoloLog("P2 final: org=" + SoloVecStr(S.p2.GetOrigin()) + " eye=" + SoloVecStr(S.p2.EyePosition()))
		SC("ss_force_primary_fullscreen 0; in_forceuser 0"); W(t, 1.0); break
	case 41: SC("quit"); S.stage = 100; break
	default:
		if (S.stage == 99) { SC("quit"); S.stage = 100 }
		else if (S.stage < 100) S.stage++
	}
}

Solo.tickFns.append(SpikeStep)
SoloLog("spike3 armed")

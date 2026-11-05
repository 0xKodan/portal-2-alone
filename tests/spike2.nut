// M0 spike 2: SendToConsole is blocked (FCVAR_SERVER_CAN_EXECUTE). Try:
//  A) point_servercommand as command channel (cmd2 ..., jpeg, ss_*)
//  B) server-native control: SetVelocity, weapon FirePortalDirection, ent_setang

::Spike <- { stage = 0, until = 0.0, t0 = 0.0, p1 = null, p2 = null, m1 = null, m2 = null, maxz = 0.0, freeSince = 0.0 }

::SC <- function(c) { SoloLog("servercmd: " + c); SoloServerCmd(c) }

::SpikeDesc <- function(p) {
	return p + " org=" + SoloVecStr(p.GetOrigin()) + " ang=" + SoloVecStr(p.GetAngles())
		+ " eye=" + SoloVecStr(p.EyePosition()) + " fwd=" + SoloVecStr(p.GetForwardVector()) + " vel=" + SoloVecStr(p.GetVelocity())
		+ " parent=" + p.GetMoveParent()
}
::SpikePortals <- function() {
	local e = null, s = ""
	while ((e = Entities.FindByClassname(e, "prop_portal")) != null) {
		local o = e.GetOrigin()
		if (o.Length() > 1) s += " " + e + "@" + SoloVecStr(o)
	}
	return s
}
::SpikeGun <- function(p) {
	local g = null
	while ((g = Entities.FindByClassname(g, "weapon_portalgun")) != null)
		if (g.GetOwner() == p || g.GetMoveParent() == p) return g
	return null
}
::Moved <- function(a, b) { return SoloVecStr(b - a) }
::W <- function(t, s) { Spike.until = t + s; Spike.stage++ }

::SpikeStep <- function(t) {
	local S = Spike
	if (S.stage == 13) {   // jump sampler
		local z = S.p2.GetOrigin().z
		if (z > S.maxz) S.maxz = z
		if (t >= S.until) { SoloTest(S.maxz - S.m2.z > 20, "cmd2_jump", "rise=" + (S.maxz - S.m2.z)); S.stage = 20 }
		return
	}
	if (S.stage == 63) {   // velocity-jump sampler
		local z = S.p2.GetOrigin().z
		if (z > S.maxz) S.maxz = z
		if (t >= S.until) { SoloTest(S.maxz - S.m2.z > 20, "native_velocity_jump", "rise=" + (S.maxz - S.m2.z)); S.stage = 70 }
		return
	}
	if (t < S.until) return
	if (S.t0 == 0.0) S.t0 = t

	switch (S.stage) {
	case 0: // wait for 2 players, unparented (intro over), for 2s
		local ps = SoloPlayers()
		if (ps.len() >= 2 && ps[0].GetMoveParent() == null && ps[1].GetMoveParent() == null) {
			if (S.freeSince == 0.0) S.freeSince = t
			if (t - S.freeSince > 2.0) {
				S.p1 = ps[0]; S.p2 = ps[1]
				SoloTest(true, "players_free", "after " + (t - S.t0) + "s")
				SoloLog("P1 " + SpikeDesc(S.p1)); SoloLog("P2 " + SpikeDesc(S.p2))
				S.p1.__KeyValueFromString("targetname", "solo_p1")
				S.p2.__KeyValueFromString("targetname", "solo_p2")
				SC("echo [SOLO] servercmd_echo_ok")
				W(t, 0.5)
			}
		} else {
			S.freeSince = 0.0
			if (ps.len() >= 2 && (t - S.t0) % 5 < 0.04) SoloLog("waiting: p1 parent=" + ps[0].GetMoveParent() + " p2 parent=" + ps[1].GetMoveParent())
			if (t - S.t0 > 120) { SoloTest(false, "players_free", "timeout"); S.stage = 99 }
		}
		break

	// ---- A) point_servercommand channel ----
	case 1: SC("ss_force_primary_fullscreen 0"); W(t, 1.0); break
	case 2: SC("jpeg spike2_split 80"); W(t, 0.5); break
	case 3: SC("ss_force_primary_fullscreen 1"); W(t, 1.0); break
	case 4: SC("jpeg spike2_full 80"); W(t, 0.5); break
	case 5: S.m1 = S.p1.GetOrigin(); S.m2 = S.p2.GetOrigin(); SC("cmd2 +forward"); W(t, 1.0); break
	case 6:
		SC("cmd2 -forward")
		SoloTest((S.p2.GetOrigin() - S.m2).Length() > 40, "sc_cmd2_forward", "p2 " + Moved(S.m2, S.p2.GetOrigin()) + " p1 " + Moved(S.m1, S.p1.GetOrigin()))
		SC("cmd2 setang 0 90 0"); W(t, 0.5); break
	case 7: SoloLog("P2 after cmd2 setang 0 90 0: " + SpikeDesc(S.p2)); S.m2 = S.p2.GetOrigin(); SC("cmd2 +forward"); W(t, 0.8); break
	case 8:
		SC("cmd2 -forward")
		local d = S.p2.GetOrigin() - S.m2
		SoloTest(d.y > 30 && fabs(d.x) < d.y * 0.4, "sc_cmd2_setang_steer", "delta " + SoloVecStr(d))
		W(t, 0.3); break
	case 9: SC("cmd2 setang 0 270 0"); W(t, 0.3); break
	case 10: SC("cmd2 +forward"); W(t, 0.8); break
	case 11: SC("cmd2 -forward"); W(t, 0.5); break
	case 12: S.m2 = S.p2.GetOrigin(); S.maxz = S.m2.z; SC("cmd2 +jump; wait 5; cmd2 -jump"); S.until = t + 0.8; S.stage = 13; break

	case 20: S.m1 = S.p1.GetOrigin(); S.m2 = S.p2.GetOrigin(); SC("in_forceuser 1; +forward"); W(t, 0.8); break
	case 21:
		SC("-forward; in_forceuser 0")
		SoloLog("in_forceuser 1 +forward: p1 " + Moved(S.m1, S.p1.GetOrigin()) + " p2 " + Moved(S.m2, S.p2.GetOrigin()))
		W(t, 0.5); break
	case 22: SC("swap_ss_input"); W(t, 0.5); break
	case 23: S.m1 = S.p1.GetOrigin(); S.m2 = S.p2.GetOrigin(); SC("+forward"); W(t, 0.8); break
	case 24:
		SC("-forward")
		SoloLog("swap_ss_input +forward: p1 " + Moved(S.m1, S.p1.GetOrigin()) + " p2 " + Moved(S.m2, S.p2.GetOrigin()))
		SC("jpeg spike2_swap_full 80"); W(t, 0.5); break
	case 25: SC("ss_force_primary_fullscreen 0"); W(t, 0.8); break
	case 26: SC("jpeg spike2_swap_split 80"); W(t, 0.5); break
	case 27: SC("swap_ss_input; ss_force_primary_fullscreen 1"); W(t, 0.5); break

	case 30: SC("cmd1 setang 20 45 0"); W(t, 0.5); break
	case 31:
		SoloLog("P1 after cmd1 setang 20 45 0: " + SpikeDesc(S.p1))
		local tgt = Entities.CreateByClassname("info_target"); tgt.__KeyValueFromString("targetname", "solo_eye")
		local mm = Entities.CreateByClassname("logic_measure_movement")
		mm.__KeyValueFromString("targetname", "solo_mm")
		mm.__KeyValueFromString("MeasureType", "1")
		EntFireByHandle(mm, "SetMeasureReference", "solo_mm", 0, null, null)
		EntFireByHandle(mm, "SetTargetReference", "solo_mm", 0, null, null)
		EntFireByHandle(mm, "SetTarget", "solo_eye", 0, null, null)
		EntFireByHandle(mm, "SetMeasureTarget", "solo_p1", 0, null, null)
		EntFireByHandle(mm, "Enable", "", 0, null, null)
		W(t, 0.5); break
	case 32:
		local e = Entities.FindByName(null, "solo_eye"), a = e.GetAngles()
		SoloTest(fabs(a.x - 20) < 2 && fabs(a.y - 45) < 2, "measure_eye_angles", "eye org=" + SoloVecStr(e.GetOrigin()) + " ang=" + SoloVecStr(a))
		SoloTest(fabs(S.p1.GetAngles().y - 45) < 2, "player_getangles_is_yaw", "p1 ang=" + SoloVecStr(S.p1.GetAngles()))
		W(t, 0.3); break

	case 40: SoloLog("portals before:" + SpikePortals()); SC("cmd2 setang 89 0 0"); W(t, 0.4); break
	case 41: SC("cmd2 +attack; wait 5; cmd2 -attack"); W(t, 0.8); break
	case 42: SC("cmd2 setang 0 0 0"); W(t, 0.4); break
	case 43: SC("cmd2 +attack2; wait 5; cmd2 -attack2"); W(t, 0.8); break
	case 44: SoloLog("portals after cmd2 attack:" + SpikePortals()); SC("jpeg spike2_portals 80"); W(t, 0.5); break

	// ---- B) server-native control ----
	case 50:
		local g = SpikeGun(S.p2)
		SoloLog("p2 gun=" + g + (g ? " name=" + g.GetName() : ""))
		if (g) {
			EntFireByHandle(g, "FirePortalDirection1", "90 0 0", 0, null, null)
			EntFireByHandle(g, "FirePortalDirection2", "0 180 0", 0.3, null, null)
		}
		W(t, 1.2); break
	case 51: SoloLog("portals after FirePortalDirection:" + SpikePortals()); SC("jpeg spike2_native_portals 80"); W(t, 0.5); break
	case 52: SC("ent_setang 2 0 135 0"); W(t, 0.4); break
	case 53: SoloLog("P2 after ent_setang: " + SpikeDesc(S.p2)); S.p2.SetAngles(0, 45, 0); W(t, 0.4); break
	case 54: SoloLog("P2 after SetAngles(0,45,0): " + SpikeDesc(S.p2)); S.m2 = S.p2.GetOrigin(); W(t, 0.1); break
	case 55: case 56: case 57: case 58: case 59:  // push with velocity for ~0.5s
		local v = S.p2.GetVelocity(); S.p2.SetVelocity(Vector(0, 200, v.z)); S.until = t + 0.1; S.stage++; break
	case 60:
		SoloTest((S.p2.GetOrigin() - S.m2).Length() > 40, "native_setvelocity_move", "delta " + Moved(S.m2, S.p2.GetOrigin()))
		W(t, 0.5); break
	case 61: S.m2 = S.p2.GetOrigin(); S.maxz = S.m2.z; S.p2.SetVelocity(Vector(0, 0, 300)); S.until = t + 0.8; S.stage = 63; break

	case 70:
		SoloLog("spike2 done")
		SC("ss_force_primary_fullscreen 0; in_forceuser 0")
		W(t, 1.0); break
	case 71: SC("quit"); S.stage = 100; break
	default:
		if (S.stage == 99) { SC("quit"); S.stage = 100 }
		else if (S.stage < 100) S.stage++
	}
}

Solo.tickFns.append(SpikeStep)
SoloLog("spike2 armed")

// M0 spike: splitscreen bot control feasibility. Runs as a timed stage machine, logs [SOLO-TEST], then quits.

::Spike <- {
	stage = 0
	until = 0.0      // next stage time
	t0 = 0.0
	p1 = null
	p2 = null
	mark1 = null
	mark2 = null
	maxz = 0.0
	portalsBefore = 0
}

::SpikeDesc <- function(p) {
	return p + " model=" + p.GetModelName() + " team=" + p.GetTeam() + " name=" + p.GetName()
		+ " org=" + SoloVecStr(p.GetOrigin()) + " ang=" + SoloVecStr(p.GetAngles())
		+ " eye=" + SoloVecStr(p.EyePosition()) + " fwd=" + SoloVecStr(p.GetForwardVector())
}

::SpikeCountPortals <- function() {
	local n = 0; local e = null
	while ((e = Entities.FindByClassname(e, "prop_portal")) != null) {
		n++
		SoloLog("  portal " + e + " name=" + e.GetName() + " org=" + SoloVecStr(e.GetOrigin()) + " ang=" + SoloVecStr(e.GetAngles()))
	}
	return n
}

::SpikeWait <- function(t, secs) { Spike.until = t + secs; Spike.stage++ }

::SpikeStep <- function(t) {
	local S = Spike
	// jump sampler (stage 13): track max z until deadline then report
	if (S.stage == 13) {
		local z = S.p2.GetOrigin().z
		if (z > S.maxz) S.maxz = z
		if (t >= S.until) {
			SoloTest(S.maxz - S.mark2.z > 20, "cmd2_jump", "rise=" + (S.maxz - S.mark2.z))
			S.stage = 20
		}
		return
	}
	if (t < S.until) return
	if (S.t0 == 0.0) S.t0 = t

	switch (S.stage) {
	case 0: // wait for 2 players
		local ps = SoloPlayers()
		if (ps.len() >= 2) {
			S.p1 = ps[0]; S.p2 = ps[1]
			SoloTest(true, "two_players", "count=" + ps.len() + " connected=" + GetNumPlayersConnected() + " splitscreen=" + IsLocalSplitScreen())
			SoloLog("P1 " + SpikeDesc(S.p1))
			SoloLog("P2 " + SpikeDesc(S.p2))
			SoloLog("blueIdx=" + GetBluePlayerIndex() + " orangeIdx=" + GetOrangePlayerIndex())
			S.p1.__KeyValueFromString("targetname", "solo_p1")
			S.p2.__KeyValueFromString("targetname", "solo_p2")
			SoloCmd("sv_cheats 1; script_help")
			SpikeWait(t, 4.0)
		} else if (t - S.t0 > 90) {
			SoloTest(false, "two_players", "count=" + ps.len()); S.stage = 99
		}
		break
	case 1: SoloCmd("ss_force_primary_fullscreen 0"); SpikeWait(t, 1.0); break
	case 2: SoloCmd("jpeg spike_split 80"); SpikeWait(t, 0.5); break
	case 3: SoloCmd("ss_force_primary_fullscreen 1"); SpikeWait(t, 1.0); break
	case 4: SoloCmd("jpeg spike_full 80"); SpikeWait(t, 0.5); break

	case 5: // cmd2 +forward without setang
		S.mark1 = S.p1.GetOrigin(); S.mark2 = S.p2.GetOrigin()
		SoloCmd("cmd2 +forward"); SpikeWait(t, 1.0); break
	case 6:
		SoloCmd("cmd2 -forward")
		local d2 = S.p2.GetOrigin() - S.mark2, d1 = S.p1.GetOrigin() - S.mark1
		SoloTest(d2.Length() > 40 && d1.Length() < 5, "cmd2_forward", "p2 moved " + SoloVecStr(d2) + " p1 moved " + SoloVecStr(d1))
		SoloCmd("cmd2 setang 0 90 0"); SpikeWait(t, 0.5); break
	case 7:
		SoloLog("after cmd2 setang 0 90 0: P2 " + SpikeDesc(S.p2))
		S.mark2 = S.p2.GetOrigin(); SoloCmd("cmd2 +forward"); SpikeWait(t, 0.8); break
	case 8:
		SoloCmd("cmd2 -forward")
		local d = S.p2.GetOrigin() - S.mark2
		SoloTest(d.y > 30 && fabs(d.x) < d.y * 0.4, "cmd2_setang_steer", "delta " + SoloVecStr(d))
		SoloCmd("cmd2 setang 0 270 0"); SpikeWait(t, 0.3); break
	case 9:
		S.mark2 = S.p2.GetOrigin(); SoloCmd("cmd2 +forward"); SpikeWait(t, 0.8); break
	case 10:
		SoloCmd("cmd2 -forward"); SpikeWait(t, 0.5); break

	case 11: // jump
		S.mark2 = S.p2.GetOrigin(); S.maxz = S.mark2.z
		SoloCmd("cmd2 +jump"); SpikeWait(t, 0.1); break
	case 12:
		SoloCmd("cmd2 -jump"); S.until = t + 0.6; S.stage = 13; break
	case 13: // sample z for a bit via repeated stage visits
		break

	case 20: // in_forceuser
		S.mark1 = S.p1.GetOrigin(); S.mark2 = S.p2.GetOrigin()
		SoloCmd("in_forceuser 1; +forward"); SpikeWait(t, 0.8); break
	case 21:
		SoloCmd("-forward; in_forceuser 0")
		SoloLog("in_forceuser: p1 moved " + SoloVecStr(S.p1.GetOrigin() - S.mark1) + " p2 moved " + SoloVecStr(S.p2.GetOrigin() - S.mark2))
		SpikeWait(t, 0.5); break
	case 22: // swap_ss_input
		SoloCmd("swap_ss_input"); SpikeWait(t, 0.5); break
	case 23:
		S.mark1 = S.p1.GetOrigin(); S.mark2 = S.p2.GetOrigin()
		SoloCmd("+forward"); SpikeWait(t, 0.8); break
	case 24:
		SoloCmd("-forward")
		SoloLog("after swap_ss_input +forward: p1 moved " + SoloVecStr(S.p1.GetOrigin() - S.mark1) + " p2 moved " + SoloVecStr(S.p2.GetOrigin() - S.mark2))
		SoloCmd("jpeg spike_swap_full 80"); SpikeWait(t, 0.5); break
	case 25:
		SoloCmd("ss_force_primary_fullscreen 0"); SpikeWait(t, 0.8); break
	case 26:
		SoloCmd("jpeg spike_swap_split 80"); SpikeWait(t, 0.5); break
	case 27:
		SoloCmd("swap_ss_input; ss_force_primary_fullscreen 1"); SpikeWait(t, 0.5); break

	case 30: // eye angles of P1 via setang + measure
		SoloCmd("setang 20 45 0"); SpikeWait(t, 0.5); break
	case 31:
		SoloLog("P1 after setang 20 45 0: " + SpikeDesc(S.p1))
		local tgt = Entities.CreateByClassname("info_target"); tgt.__KeyValueFromString("targetname", "solo_eye")
		local mm = Entities.CreateByClassname("logic_measure_movement")
		mm.__KeyValueFromString("targetname", "solo_mm")
		mm.__KeyValueFromString("MeasureType", "1")
		EntFireByHandle(mm, "SetMeasureReference", "solo_mm", 0, null, null)
		EntFireByHandle(mm, "SetTargetReference", "solo_mm", 0, null, null)
		EntFireByHandle(mm, "SetTarget", "solo_eye", 0, null, null)
		EntFireByHandle(mm, "SetMeasureTarget", "solo_p1", 0, null, null)
		EntFireByHandle(mm, "Enable", "", 0, null, null)
		SpikeWait(t, 0.5); break
	case 32:
		local e = Entities.FindByName(null, "solo_eye")
		local a = e.GetAngles()
		SoloTest(fabs(a.x - 20) < 2 && fabs(a.y - 45) < 2, "measure_eye_angles", "eye ent org=" + SoloVecStr(e.GetOrigin()) + " ang=" + SoloVecStr(a) + " fwd=" + SoloVecStr(e.GetForwardVector()))
		local fwd = e.GetForwardVector()
		local start = S.p1.EyePosition()
		local end = start + fwd * 4096
		local frac = TraceLine(start, end, S.p1)
		SoloLog("traceline frac=" + frac + " hit=" + SoloVecStr(start + fwd * (4096 * frac)))
		SoloTest(frac > 0 && frac < 1, "traceline", "frac=" + frac)
		SpikeWait(t, 0.3); break

	case 40: // P2 fires portals at the floor
		SoloLog("portals before:"); S.portalsBefore = SpikeCountPortals()
		SoloCmd("cmd2 setang 89 0 0"); SpikeWait(t, 0.4); break
	case 41: SoloCmd("cmd2 +attack"); SpikeWait(t, 0.1); break
	case 42: SoloCmd("cmd2 -attack"); SpikeWait(t, 0.8); break
	case 43:
		SoloCmd("cmd2 setang 0 0 0"); SpikeWait(t, 0.4); break
	case 44: SoloCmd("cmd2 +attack2"); SpikeWait(t, 0.1); break
	case 45: SoloCmd("cmd2 -attack2"); SpikeWait(t, 0.8); break
	case 46:
		SoloLog("portals after:"); local n = SpikeCountPortals()
		SoloLog("portal count before=" + S.portalsBefore + " after=" + n)
		SoloCmd("jpeg spike_portals 80")
		SpikeWait(t, 0.5); break

	case 50: // use
		SoloCmd("cmd2 +use"); SpikeWait(t, 0.1); break
	case 51: SoloCmd("cmd2 -use"); SpikeWait(t, 0.5); break

	case 60:
		SoloLog("spike done")
		SoloCmd("ss_force_primary_fullscreen 0; in_forceuser 0")
		SpikeWait(t, 1.0); break
	case 61:
		SoloCmd("quit"); SoloServerCmd("quit"); S.stage = 100; break

	default:
		if (S.stage == 99) { SoloServerCmd("quit"); S.stage = 100 }
		else if (S.stage < 100) S.stage++   // skip unused stage numbers
	}
}

Solo.tickFns.append(SpikeStep)
SoloLog("spike1 armed")

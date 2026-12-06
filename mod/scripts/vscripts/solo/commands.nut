// Public commands (bound to keys in cfg/solo_binds.cfg via `script SoloCmd_X()`).

::SoloRequireReady <- function() {
	if (!Solo.ready) { SoloHud("아직 준비 안 됨 (스폰 대기 중)", 1.2); return false }
	return true
}

::SoloPingOrComplain <- function() {
	local p = SoloPingResolve()
	if (p == null) SoloHud("조준점이 너무 멀다", 1.2)
	return p
}

::SoloCmd_Move <- function() {
	if (!SoloRequireReady()) return
	local p = SoloPingOrComplain(); if (p == null) return
	SoloBot.lookAfterMove = null
	SoloBotCommandMovePing(p, p.pos)
}

::SoloCmd_Portal1 <- function() {
	if (!SoloRequireReady()) return
	local p = SoloPingOrComplain(); if (p == null) return
	try { SoloMarker(p.pos) } catch (e) {}
	SoloBotFire(0, p)
}

::SoloCmd_Portal2 <- function() {
	if (!SoloRequireReady()) return
	local p = SoloPingOrComplain(); if (p == null) return
	try { SoloMarker(p.pos) } catch (e) {}
	SoloBotFire(1, p)
}

::SoloCmd_Stop <- function() {
	if (!SoloRequireReady()) return
	SoloBotStop()
	SoloUse.reach = null
	SoloStackStop()   // running: the run stops, the stack stays; not running: the stack is emptied
	SoloHud("봇: 정지", 0.8)
}

::SoloSwapBlock <- null   // reason text while swapping is not allowed (set by map fixes)
::SoloTauntBusyUntil <- 0.0   // a gesture is playing until then (gesture.nut)
::SoloSwapQueued <- false
::SoloCmd_Swap <- function() {
	if (!SoloRequireReady()) return
	if (::SoloSwapBlock != null) { SoloHud(::SoloSwapBlock, 2.5); return }   // a map section that needs this character
	// mid-air is fine (positions / velocities are exchanged, the plugin fixes portal colours without re-firing); only
	// while a body rides something (arrival tube, elevator, drop-in) would swapping places break the ride
	if (!SoloBodiesFree()) { SoloHud("튜브/엘리베이터 안에서는 스위치 불가", 1.2); return }
	// right after the map loads the bodies are free for a moment before the drop-in tubes take them (the "has stood
	// once" check never came true in the hub): just not in the first seconds
	if (!("SoloReadyT" in getroottable()) || Time() - ::SoloReadyT < 5.0) { SoloHud("잠시 후 스위치 가능", 1.2); return }
	// during a gesture the body is locked in the animation with a third-person camera: swap once it is over
	if (Time() < ::SoloTauntBusyUntil) {
		if (!::SoloSwapQueued) {
			::SoloSwapQueued = true
			SoloHud("제스처가 끝나면 스위치", 1.2)
			SoloLater(::SoloTauntBusyUntil - Time() + 0.1, function() { ::SoloSwapQueued = false; SoloCmd_Swap() })
		}
		return
	}
	SoloSwap()
	SoloSwapCounted()
}

::SoloCmd_Assist <- function() {
	Solo.assist = !Solo.assist
	SoloHud(Solo.assist ? "보조 모드 ON (포탈 어디든 배치)" : "보조 모드 OFF (정석)", 1.5)
}


// F8: dump the state, then have the plugin write the bug report file - portal2/solo_report.txt, only the mod's own log
// lines and script errors from the last map start (the console log itself also holds chat and the rest of the console).
// The end line carries an id so the plugin waits for this dump to reach the log, not an earlier one.
::SoloCmd_Report <- function() {
	// the client's copy of each open portal (team = the outline's colour) - the plugin logs it, before the end line
	local e = null
	while ((e = Entities.FindByClassname(e, "prop_portal")) != null)
		if (e.GetOrigin().Length() > 1) SoloServerCmd("cmd1 solo_clientportal " + SoloEntIndex(e))
	SoloLater(0.1, SoloReportFinish)
}
::SoloReportFinish <- function() {
	SoloReportState()
	local id = (Time() * 1000).tointeger()
	printl("[SOLO-REPORT] end " + id)
	SoloServerCmd("cmd1 solo_report_write " + id)
}

// the plugin's answer: found 0 = written without the end line (cut short), lines -1 = the file could not be written
::SoloReportWritten <- function(found, lines) {
	SoloLog("report: solo_report.txt " + (lines < 0 ? "NOT written" : lines + " lines" + (found ? "" : " (end line missing)")))
	SoloHud(lines < 0 ? "버그 리포트 파일을 쓰지 못함" : "버그 리포트를 portal2/solo_report.txt에 저장함", 1.5)
}

::SoloReportState <- function() {
	printl("[SOLO-REPORT] map=" + GetMapName() + " t=" + Time() + " ready=" + Solo.ready + " swapped=" + SoloSwapped + " assist=" + Solo.assist)
	if (!Solo.ready) return
	foreach (role in ["human", "bot"]) {
		local p = Solo[role]
		printl(format("[SOLO-REPORT] %s %s name=%s team=%d model=%s org=%s eye=%s vel=%s", role, p.tostring(), p.GetName(), p.GetTeam(), p.GetModelName(),
			SoloVecStr(p.GetOrigin()), SoloVecStr(SoloEyeAngles(role)), SoloVecStr(p.GetVelocity())))
	}
	printl("[SOLO-REPORT] bot move=" + (SoloBot.move ? SoloVecStr(SoloBot.move.target) : "none") + " act=" + (SoloBot.act ? SoloBot.act.phase : "none"))
	local search = SoloPath.search
	if (search != null) printl(format("[SOLO-REPORT] path search goal=%s expanded=%d elapsed=%.2fs",
		SoloVecStr(search.goal), search.expanded, Time() - search.t0))
	foreach (portal, k in SoloPortal.info)
		printl("[SOLO-REPORT] portal " + portal + " group=" + k.group + " #" + k.idx + " firer=" + k.firer + " team=" + portal.GetTeam() + " open=" + k.open + " at " + SoloVecStr(portal.GetOrigin()) + " normal " + SoloVecStr(portal.GetForwardVector()))
	local g = null
	while ((g = Entities.FindByClassname(g, "weapon_portalgun")) != null)
		printl("[SOLO-REPORT] gun " + g + " name=" + g.GetName() + " holder=" + SoloOwnerOfGun(g) + " team=" + g.GetTeam())
	// light bridges: the entity, the floor face built from it, and whether the floor search finds it along the beam
	local e = null
	while ((e = Entities.FindByClassname(e, "projected_wall_entity")) != null) {
		local fc = SoloBridgeFace(e)
		local line = "[SOLO-REPORT] bridge " + e + " org " + SoloVecStr(e.GetOrigin()) + " f " + SoloVecStr(e.GetForwardVector()) +
			" u " + SoloVecStr(e.GetUpVector()) + " box " + SoloVecStr(e.GetBoundingMins()) + " " + SoloVecStr(e.GetBoundingMaxs())
		if (fc == null) line += " -> NO FACE"
		else {
			line += " -> face len " + (fc.ex * 2) + " :"
			foreach (k in [0.1, 0.3, 0.5, 0.7, 0.9]) {
				local p = e.GetOrigin() + e.GetForwardVector() * (fc.ex * 2 * k)
				local f = SoloFindFloor(p.x, p.y, p.z + 40, p.z - 40)
				line += " " + (f == null ? "none" : format("%.0f", f.z - p.z))
			}
		}
		printl(line)
	}
	// excursion funnels (tractor beams): the emitter, the beam segments it projects (also through portals) and their
	// triggers - what the bot will need to treat them as a way to travel
	foreach (cls in ["prop_tractor_beam", "projected_tractorbeam_entity", "trigger_tractorbeam"]) {
		local t = null
		while ((t = Entities.FindByClassname(t, cls)) != null)
			printl("[SOLO-REPORT] funnel " + t + " name=" + t.GetName() + " org " + SoloVecStr(t.GetOrigin()) + " ang " + SoloVecStr(t.GetAngles()) +
				" f " + SoloVecStr(t.GetForwardVector()) + " box " + SoloVecStr(t.GetBoundingMins()) + " " + SoloVecStr(t.GetBoundingMaxs()) +
				" parent " + t.GetMoveParent() + " owner " + t.GetOwner())
	}
	local inFace = 0
	foreach (fc in SoloEntFloor.faces) if ("ent" in fc && fc.ent.IsValid() && fc.ent.GetClassname() == "projected_wall_entity") inFace++
	printl("[SOLO-REPORT] bridge faces in the floor list: " + inFace + " of " + SoloEntFloor.faces.len() + " entity floors")
}

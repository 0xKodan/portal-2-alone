// Hub (mp_coop_lobby_3) exploration: spawn settle, bot walks to the course-1 screen room, both players in the
// track1 exit tubes -> the level transition must happen and the mod must boot again on the next map.
::H <- { stage = 0, until = 0.0, t0 = 0.0, shot = 0 }
::HW <- function(t, s) { H.until = t + s; H.stage++ }
::HSpy <- function() {   // echo hub progression events into the console
	if ("spied" in H) return
	H.spied <- true
	local spy = [["counter_choose_course", "OnGetValue"], ["case_open_course", "OnCase01"], ["case_open_course", "OnDefault"],
		["coop_man_quick_open", "OnChangeToAllTrue"], ["coop_man_set_course", "OnChangeToAllTrue"], ["coop_man_enter_hub", "OnChangeToAllTrue"],
		["coop_man_elevator_start", "OnChangeToAllTrue"], ["relay_glados_teambuilding", "OnTrigger"], ["relay_reveal_teambuilding", "OnTrigger"],
		["ramp_up_relay", "OnTrigger"], ["return_ramp_up_relay", "OnTrigger"], ["relay_quick_teambuilding", "OnTrigger"], ["relay_enter_hub", "OnTrigger"]]
	SoloServerCmd("echo spy")   // creates solo_servercmd
	EntFire("ramp_up_relay", "AddOutput", "OnTrigger solo_servercmd:Command:script H.rampUp <- Time():0:-1")
	foreach (p in spy) EntFire(p[0], "AddOutput", p[1] + " solo_servercmd:Command:echo [SOLO] EVT " + p[0] + " " + p[1] + ":0:-1")
}
::HStep <- function(t) {
	HSpy()
	if (GetMapName().find("lobby") == null) {   // arrived on the map after the hub
		if (H.stage == 0 && Solo.ready) {
			SoloTest(true, "hub_transition_next_map", GetMapName())
			H.stage = 1
			SoloServerCmdDelayed("quit", 3.0)
		}
		return
	}
	if (H.stage < 100 && Time() > 320) {
		SoloTest(false, "hub_watchdog", "stage " + H.stage + " human " + (Solo.ready ? SoloVecStr(Solo.human.GetOrigin()) : "-") +
			" bot " + (Solo.ready ? SoloVecStr(Solo.bot.GetOrigin()) : "-") + " settled " + SoloSettled())
		SoloServerCmd("quit"); H.stage = 100; return
	}
	if (H.stage == 0 && Solo.ready && t > H.shot) {   // progress log while waiting to settle
		H.shot = t + 5.0
		SoloLog("hub wait: human " + SoloVecStr(Solo.human.GetOrigin()) + " bot " + SoloVecStr(Solo.bot.GetOrigin()) +
			" free " + SoloBodiesFree() + " settled " + SoloSettled())
	}
	if (!SoloSettled() || t < H.until) return
	switch (H.stage) {
	case 0:
		SoloTest(true, "hub_settled", "t " + t + " human " + SoloVecStr(Solo.human.GetOrigin()) + " bot " + SoloVecStr(Solo.bot.GetOrigin()))
		foreach (l in SoloExitLifts()) SoloLog("  lift " + l.ent.GetName() + " floor " + SoloVecStr(l.floor))
		SoloServerCmd("screenshot")
		// both players must pass trigger_set_course (arrival room) before GLaDOS opens course 1 and raises the stairs
		local tr = Entities.FindByName(null, "trigger_set_course")
		local c = tr.GetOrigin() + (tr.GetBoundingMins() + tr.GetBoundingMaxs()) * 0.5
		SoloLog("trigger_set_course " + SoloVecStr(tr.GetOrigin() + tr.GetBoundingMins()) + " .. " + SoloVecStr(tr.GetOrigin() + tr.GetBoundingMaxs()))
		local f = SoloFindFloor(c.x, c.y, c.z + 64, c.z - 128)
		H.setc <- f
		// the human drops down its arrival tube like a player walking off the ledge (through trigger_quick_spawn)
		local q = Entities.FindByName(null, "trigger_quick_spawn")
		SoloLog("trigger_quick_spawn " + SoloVecStr(q.GetOrigin() + q.GetBoundingMins()) + " .. " + SoloVecStr(q.GetOrigin() + q.GetBoundingMaxs()))
		local ho = Solo.human.GetOrigin()
		Solo.human.SetOrigin(Vector(ho.x, ho.y, q.GetOrigin().z + q.GetBoundingMaxs().z + 40)); Solo.human.SetVelocity(Vector(0, 0, 0))
		H.t0 = t
		SoloBotCommandMove(f + Vector(40, 0, 0), null)
		HW(t, 0.5); break
	case 1:   // bot -> course-1 screen room, once the robot stairs to it are up
		if (!("rampT" in H)) {
			if ((SoloPath.search != null || SoloBot.move != null) && t < H.t0 + 20) return
			SoloLog("bot at set-course trigger: " + SoloVecStr(Solo.bot.GetOrigin()))
			H.rampT <- t
			// the human walks into the hub hall: trigger_once there (4380 3584) raises the course-1 stairs
			local to = Entities.FindByClassnameNearest("trigger_once", Vector(4380, 3584, -364), 64)
			if (to != null) {
				local c = to.GetOrigin() + (to.GetBoundingMins() + to.GetBoundingMaxs()) * 0.5
				SoloLog("hall trigger " + SoloVecStr(to.GetOrigin() + to.GetBoundingMins()) + " .. " + SoloVecStr(to.GetOrigin() + to.GetBoundingMaxs()))
				H.hall <- SoloFindFloor(c.x, c.y, c.z, c.z - 400)
			}
			if (!("hall" in H) || H.hall == null) H.hall <- SoloFindFloor(4380, 3690, -450, -600)
			SoloLog("hall floor " + (H.hall ? SoloVecStr(H.hall) : "none"))
			H.hallT <- 0.0
		}
		// walk the human in and out of the hall trigger (it may only be enabled once GLaDOS is done talking)
		if (!("rampUp" in H) && H.hall != null && t > H.hallT) {
			H.hallT = t + 6.0
			local inside = (Solo.human.GetOrigin() - H.hall).Length() < 32
			Solo.human.SetOrigin(H.hall + (inside ? Vector(-300, 0, 4) : Vector(0, 0, 4))); Solo.human.SetVelocity(Vector(0, 0, 0))
		}
		local top = -9999.0, e = null, s = ""
		while ((e = Entities.FindByName(e, "robo_rampa_01_panel")) != null) {
			local z = e.GetOrigin().z + e.GetBoundingMaxs().z
			if (z > top) top = z
			s += " " + SoloVecStr(e.GetOrigin())
		}
		if (!("rampUp" in H) || t < H.rampUp + 15.0) { if (t > H.rampT + 150) { SoloTest(false, "hub_stairs_up", "no ramp_up_relay"); H.stage = 30 }; return }
		if (false) { if (t > H.shot) { H.shot = t + 5; SoloLog("waiting for stairs, top " + top) }; return }
		SoloLog("stairs top " + top + " panels" + s)
		local deep = SoloTrace(Vector(5120, 4190, -400), Vector(5120, 4190, -3000), SoloIgnore())
		SoloLog("gap deep trace " + (deep.hit ? SoloVecStr(deep.pos) : "nohit"))
		local ge = null
		while ((ge = Entities.FindInSphere(ge, Vector(5120, 4190, -512), 160)) != null) {
			if (ge.GetClassname() == "player" || ge.GetClassname().find("weapon") != null) continue
			if (ge.GetClassname() != "func_door_rotating") continue
			SoloLog("  gap ent ang " + SoloVecStr(ge.GetAngles()) + " " + ge.GetClassname() + " '" + ge.GetName() + "' " + SoloVecStr(ge.GetOrigin()) + " mins " + SoloVecStr(ge.GetBoundingMins()) + " maxs " + SoloVecStr(ge.GetBoundingMaxs()) + " model " + ge.GetModelName())
		}
		SoloRefreshObstacles()
		local dr = Entities.FindByName(null, "track1-prop_door_hall")
		SoloLog("door " + SoloVecStr(dr.GetOrigin()) + " ang " + SoloVecStr(dr.GetAngles()) + " mins " + SoloVecStr(dr.GetBoundingMins()) + " maxs " + SoloVecStr(dr.GetBoundingMaxs()) + " open " + SoloDoors[dr])
		local prev = null
		for (local y = 4080; y <= 4880; y += 24) {
			local f = SoloFindFloor(5120, y, -300, -560)
			local w = SoloTrace(Vector(5120, y, -300), Vector(5120, y, -560), SoloIgnore())
			local cl = (prev != null && f != null) ? SoloClearBetween(prev, f, f.z - prev.z > 0 ? f.z - prev.z + 4 : 0) : "-"
			SoloLog(format("probe y %d floor %s world %s clear %s obst %s", y, f ? SoloVecStr(f) : "none", w.hit ? format("%.1f frac %.3f", w.pos.z, w.frac) : "nohit", cl.tostring(), f ? SoloInObstacle(f + Vector(0, 0, 20)).tostring() : "-"))
			prev = f
		}
		local dest = SoloFindFloor(5120, 4850, -300, -500)
		SoloLog("track1 room floor " + (dest ? SoloVecStr(dest) : "none"))
		if (dest == null) { H.stage = 30; break }
		H.dest <- dest
		H.t0 = t
		SoloBotCommandMove(dest, null)
		HW(t, 0.5); break
	case 2:
		if ((SoloPath.search != null || SoloBot.move != null || SoloBot.doorWait != null) && t < H.t0 + 70) return
		local o = Solo.bot.GetOrigin()
		SoloTest((o - H.dest).Length() < 64, "hub_bot_to_track1_room", "bot " + SoloVecStr(o) + " in " + (t - H.t0) + " s")
		SoloServerCmd("screenshot")
		HW(t, 1.0); break
	case 3:   // both into their track1 tubes
		local lifts = SoloExitLifts(), n = 0
		foreach (l in lifts) {
			if (l.prefix != "track1-") continue
			foreach (p in [Solo.human, Solo.bot]) {
				if (SoloPlayerColor(p) != l.color) continue
				p.SetOrigin(l.floor + Vector(0, 0, 2)); p.SetVelocity(Vector(0, 0, 0)); n++
			}
		}
		SoloTest(n == 2, "hub_track1_tubes", "placed " + n)
		HW(t, 25.0); break
	case 4:
		SoloTest(false, "hub_transition_next_map", "still on " + GetMapName())
		H.stage = 30; break
	case 30: SoloServerCmd("quit"); H.stage = 100; break
	}
}
Solo.tickFns.append(HStep)

// The top catwalk's side rail is a solid static prop, invisible to VScript TraceLine.
// Leave the opening to the stairs at x=128 clear and let a bot already touching
// the rail at x=150.5 move back toward the center.
::SoloPathMapObstacles = function(boxes) {
	boxes.append({ o = Vector(0, 0, 0), f = Vector(1, 0, 0), l = Vector(0, 1, 0), u = Vector(0, 0, 1),
		mins = Vector(152, -784, 1024), maxs = Vector(184, -704, 1080) })
}

// From the lower floor, the straight line to the first upper shelf runs into its front wall.
// Prioritize the approach behind the ramp. The normal search still samples the paint and checks
// the run, the flight and the landing before adding a propulsion edge.
::SoloMapPathGuide = function(from, goal) {
	if (fabs(from.z - 896) > 32 || fabs(goal.z - 1024) > 32) return null
	if (goal.x < -32 || goal.x > 288 || goal.y < -640 || goal.y > -320) return null
	local runway = Vector(128, 900, 896)
	local lip = Vector(128, 452, 1022)
	local cost = (runway - lip).Length() * 0.65 + (goal - lip).Length() * SOLO_WALK_SPEED / SOLO_PROPULSION_MAX + 60.0
	return { pos = runway, cost = cost }
}

// The lower crusher lanes start above the floor under the angled panels. The normal walking
// portal edge lands on that lower floor; take the angled exit at speed and use the real landing.
::SoloMapFloorButtonMove <- function(button, goal) {
	local name = button.GetName()
	if (name != "button_1" && name != "button_2") return false
	if (Solo.bot.GetOrigin().x > -450) return false
	foreach (exit, info in SoloPortal.info) {
		if (!info.open || !exit.IsValid()) continue
		local p = exit.GetOrigin(), n = exit.GetForwardVector()
		if (p.x > -700 || fabs(p.y - goal.y) > 60 || n.x < 0.7 || n.z < 0.35 || n.z > 0.75) continue
		local entry = SoloPortalOfGroup(info.group, 1 - info.idx)
		if (entry == null || !entry.IsValid() || !SoloPortalOpen(entry) || fabs(entry.GetForwardVector().z) >= 0.5) continue
		SoloBotStop()
		SoloLog("propulsion: button route via " + entry + " -> " + exit)
		SoloBotEnterPortal(entry, function(ok) : (goal) {
			if (ok) SoloFling.s = { phase = "coast", t0 = Time(), goal = goal }
		})
		return true
	}
	return false
}

// The last crusher ends at x=256. Keep the landing speed along the lane
// until the bot's entire hull has cleared it, then resolve any turn normally.
::SoloMapStackLandingMove <- function(sig) {
	local bot = Solo.bot, from = bot.GetOrigin(), v = bot.GetVelocity()
	if (from.x < -336 || from.x >= 304 || fabs(from.z + 192) > 6 || v.x <= SOLO_WALK_SPEED) return false
	local lane = fabs(from.y + 352) < fabs(from.y - 608) ? -352.0 : 608.0
	if (fabs(from.y - lane) > 64 || fabs(v.y) > v.x * 0.45) return false

	local pos = sig.pos
	if (fabs(pos.x) > 65536 || fabs(pos.z) > 65536) {
		local target = sig.ent >= 0 ? SoloEntAnyByIndex(sig.ent) : null
		if (target == null) return false
		pos = target.GetCenter()
	}
	if (pos.x < 320 || ("funnelEnt" in sig && sig.funnelEnt != null)) return false

	local clear = Vector(320, from.y, -192), straight = Vector(384, from.y, -192)
	local direct = sig.ent < 0 && pos.x >= 340 && pos.x <= 384 &&
		fabs(pos.y - from.y) <= 3 && fabs(pos.z + 192) < 6 && SoloSigPing(sig).isFloor
	local finish = direct ? pos : straight
	local onClear = function(ok) : (sig) {
		if (ok) SoloRadialDo(sig)
	}
	SoloBotFollow([{ pos = clear, type = "walk", portal = null }, { pos = finish, type = "walk", portal = null }], finish, direct ? null : onClear)
	SoloLog("propulsion portal: running through crusher lane before resolving the destination")
	SoloBotTickMove(Time())
	return true
}

::SOLO_SPEED_FLING_HINTS <- {
	loop = [["포털을 보고 뛰어들기 지시로 계속 달리기", "Ping the portal with the fling icon to keep running"], "+mouse_menu"]
	fling = [["포털을 보고 뛰어들기 지시", "Ping the portal to fling"], "+mouse_menu"]
	stack = [["행동 쌓기", "Stack Actions"], "solo_stack"]
	move = [["착지 후 갈 곳에 이동 지시 추가", "Ping where to move after landing"], "+mouse_menu"]
	run = [["포털을 옮긴 뒤 행동 실행", "Move the portal, then run actions"], "solo_stack"]
}
// done: steps the player already followed. A failed run that starts the loop again
// must not walk the player through the same steps a second time.
::SoloSpeedFlingHints <- { next = 0.0, shown = "", team = 0, wasDead = false, reshowAt = 0.0, done = {} }

::SoloSpeedFlingHintTick <- function(t) {
	local h = SoloSpeedFlingHints
	if (!Solo.ready || t < h.next) return
	h.next = t + 0.2
	if (Solo.human == null || !Solo.human.IsValid()) return
	if (Solo.human.GetHealth() <= 0) { h.wasDead = true; h.shown = ""; return }
	if (h.wasDead) { h.wasDead = false; h.reshowAt = t + 0.2 }
	local team = Solo.human.GetTeam()
	if (h.team != 0 && team != h.team) { h.shown = ""; h.reshowAt = t + 0.2 }
	h.team = team
	if (t < h.reshowAt) return
	local want = "", m = SoloBot.move
	if (m != null && ("portalRun" in m)) {
		local r = m.portalRun
		if (r.phase != "probe") h.done[r.loop ? "loop" : "fling"] <- true
		if (r.loop && r.phase != "probe" && SoloStack.on) {
			h.done.stack <- true
			foreach (it in SoloStack.items) if (it.cmd == "move_here") h.done.move <- true
			if (SoloStack.run != null && ("move" in h.done)) h.done.run <- true
		}
		if (r.loop && r.phase != "probe" && SoloStack.run == null) {
			if (r.phase == "run" && !SoloStack.on) want = "stack"
			else if (SoloStack.on) {
				foreach (it in SoloStack.items) if (it.cmd == "move_here") want = "run"
				if (want == "" && r.phase == "run") want = "move"
			}
		}
	} else if (m == null && SoloPath.search == null && SoloStack.run == null && SoloSettled()) {
		local from = SoloBotFloor()
		foreach (entry, info in SoloPortal.info) {
			local r = SoloPortalRunRoute(entry, from)
			if (r == null || !SoloPortalRunProbe(r, t).painted) continue
			want = r.loop ? "loop" : "fling"
			if (r.loop) break
		}
	}
	if (SoloStack.run != null && h.shown == "run") h.done.run <- true
	if (want in h.done) want = ""
	if (want == h.shown) return
	if (h.shown != "") SoloHintEnd("solo_hint_speed_fling_" + h.shown)
	h.shown = want
	if (want != "") SoloHint("solo_hint_speed_fling_" + want, SOLO_SPEED_FLING_HINTS[want][0], SOLO_SPEED_FLING_HINTS[want][1])
}
Solo.tickFns.append(SoloSpeedFlingHintTick)

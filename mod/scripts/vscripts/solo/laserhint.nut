// The laser hint: a look ping while the bot carries a reflection cube turns the cube in the beam toward the pinged
// spot (SoloLaserSampleDone, use.nut). Nothing in the game teaches that, so on any map: a hint from the first time the
// bot holds a reflection cube (shown while it holds one), until the human makes a look ping (SoloLookPings, radial.nut)
// once after the hint first came up. Once ever: the first showing sets SOLO_HUB_SEEN_LASER in the progress file, kept
// by a new run (calibration, SoloProgressNewRun) and gone only with Reset Play Solo (the plugin removes the file). The
// map it first came up on still runs it to the end (until the look ping); later maps never show it.
::SoloLaserHint <- { shown = false, done = false, next = 0.0, team = 0, wasDead = false, reshowAt = 0.0,
	armed = false, pings = 0 }
::SOLO_LASER_HINT <- ["레이저를 보낼 곳을 보고 조준 지시", "Ping where to aim the laser"]
::SoloLaserHintTick <- function(t) {
	local h = SoloLaserHint
	if (!Solo.ready || t < h.next) return
	h.next = t + 0.3
	if (h.done) return
	// seen on an earlier map (or this map's load): never again
	if (!h.armed && (!SoloProgressUsable() || (SoloProgress.hubSeen & SOLO_HUB_SEEN_LASER) != 0)) return
	if (Solo.human == null || !Solo.human.IsValid()) return
	if (h.armed && SoloLookPings > h.pings) {
		h.done = true
		if (h.shown) { h.shown = false; SoloHintEnd("solo_hint_laser") }
		SoloLog("laser hint: the human made a look ping")
		return
	}
	if (Solo.human.GetHealth() <= 0) { h.wasDead = true; h.shown = false; return }
	if (h.wasDead) { h.wasDead = false; h.reshowAt = t + 0.2 }
	local team = Solo.human.GetTeam()
	if (h.team != 0 && team != h.team) { h.shown = false; h.reshowAt = t + 0.2 }
	h.team = team
	if (t < h.reshowAt) return
	local held = SoloUse.held
	local want = SoloIsReflectCube(held) && SoloHolding(held)
	if (want && !h.armed) {
		h.armed = true
		h.pings = SoloLookPings
		SoloProgress.hubSeen = SoloProgress.hubSeen | SOLO_HUB_SEEN_LASER
		SoloProgressSave()
		SoloLog("laser hint: the bot first holds a reflection cube - marked seen")
	}
	if (want == h.shown) return
	h.shown = want
	if (want) SoloHint("solo_hint_laser", SOLO_LASER_HINT, "+mouse_menu")
	else SoloHintEnd("solo_hint_laser")
}
Solo.tickFns.append(SoloLaserHintTick)

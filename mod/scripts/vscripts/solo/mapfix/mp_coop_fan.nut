// Course 2 finale (mp_coop_fan): with no swap, the bot holds the reflection cube on the emitter side while the human
// goes past the stopped fan. In the second room past the fan the beam has to be bent somewhere: a look ping while the
// bot carries the cube turns the cube in the beam toward the pinged spot (SoloLaserSampleDone, use.nut). Nothing in
// the game teaches that, so: a hint from the first time the bot holds a reflection cube (shown while it holds one),
// until the human makes a look ping (SoloLookPings, radial.nut) once after the hint first came up.
::SoloFanHint <- { shown = false, done = false, next = 0.0, team = 0, wasDead = false, reshowAt = 0.0,
	armed = false, pings = 0 }
::SOLO_FAN_HINT <- ["레이저를 보낼 곳을 보고 조준 지시", "Ping where to aim the laser"]
::SoloFanHintTick <- function(t) {
	local h = SoloFanHint
	if (!Solo.ready || t < h.next) return
	h.next = t + 0.3
	if (Solo.human == null || !Solo.human.IsValid()) return
	if (h.armed && !h.done && SoloLookPings > h.pings) { h.done = true; SoloLog("fan hint: the human made a look ping") }
	if (Solo.human.GetHealth() <= 0) { h.wasDead = true; h.shown = false; return }
	if (h.wasDead) { h.wasDead = false; h.reshowAt = t + 0.2 }
	local team = Solo.human.GetTeam()
	if (h.team != 0 && team != h.team) { h.shown = false; h.reshowAt = t + 0.2 }
	h.team = team
	if (t < h.reshowAt) return
	local held = SoloUse.held
	local want = !h.done && SoloIsReflectCube(held) && SoloHolding(held)
	if (want && !h.armed) { h.armed = true; h.pings = SoloLookPings; SoloLog("fan hint: the bot first holds a reflection cube") }
	if (want == h.shown) return
	h.shown = want
	if (want) SoloHint("solo_hint_fan_laser", SOLO_FAN_HINT, "+mouse_menu")
	else SoloHintEnd("solo_hint_fan_laser")
}
Solo.tickFns.append(SoloFanHintTick)

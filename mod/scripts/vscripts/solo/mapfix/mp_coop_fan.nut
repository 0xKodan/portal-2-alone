// Course 2 finale (mp_coop_fan): with no swap, the bot holds the reflection cube on the emitter side while the human
// goes past the stopped fan. In the second room past the fan the beam has to be bent somewhere: a look ping while the
// bot carries the cube turns the cube in the beam toward the pinged spot (SoloLaserSampleDone, use.nut). Nothing in
// the game teaches that, so: a hint while the human is in that room and the bot carries the cube, until the bot has
// bent a beam that way once while the hint was up.
::SoloFanHint <- { shown = false, done = false, next = 0.0, bends = 0, team = 0, wasDead = false, reshowAt = 0.0 }
::SOLO_FAN_HINT <- "레이저를 보낼 곳을 보고 조준 지시"
// the second room past the fan (min, max corners; the player's reports from its middle and four corners, 2026-11-29:
// x 274..616, y 664..1128, floor z -336 - some corners on top of the furniture)
::SOLO_FAN_ROOM <- [Vector(250, 640, -400), Vector(640, 1150, -200)]
::SoloFanHintTick <- function(t) {
	local h = SoloFanHint
	if (!Solo.ready || t < h.next) return
	h.next = t + 0.3
	if (Solo.human == null || !Solo.human.IsValid()) return
	if (h.shown && SoloLaserBends > h.bends) { h.done = true; SoloLog("fan hint: the bot bent the beam") }
	if (Solo.human.GetHealth() <= 0) { h.wasDead = true; h.shown = false; return }
	if (h.wasDead) { h.wasDead = false; h.reshowAt = t + 0.2 }
	local team = Solo.human.GetTeam()
	if (h.team != 0 && team != h.team) { h.shown = false; h.reshowAt = t + 0.2 }
	h.team = team
	if (t < h.reshowAt) return
	local o = Solo.human.GetOrigin(), lo = SOLO_FAN_ROOM[0], hi = SOLO_FAN_ROOM[1], held = SoloUse.held
	local inRoom = o.x > lo.x && o.x < hi.x && o.y > lo.y && o.y < hi.y && o.z > lo.z && o.z < hi.z
	local want = !h.done && inRoom && SoloIsReflectCube(held) && SoloHolding(held)
	if (want == h.shown) return
	h.shown = want
	h.bends = SoloLaserBends
	if (want) SoloHint("solo_hint_fan_laser", SOLO_FAN_HINT, "+mouse_menu")
	else SoloHintEnd("solo_hint_fan_laser")
}
Solo.tickFns.append(SoloFanHintTick)

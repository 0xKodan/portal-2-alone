// mp_coop_fling_crushers: the door with the window (transition_exit_doorway_2, opened by the timer button) - teaches
// that a move ping past a closed door makes the bot walk up to it, wait, and go through once it opens (bot.nut
// SoloBotWaitAtDoor; even the designer did not know). Shown while the door is shut and the human is near it, until
// the bot has waited at a door once.
::SOLO_DOOR_HINT <- ["문이 열리면 통과하도록 문 너머에 이동 지시", "Ping past the door to move through once it opens"]
::SoloDoorHint <- { door = null, shown = false, next = 0.0, team = 0, wasDead = false, reshowAt = 0.0 }
::SoloDoorHintTick <- function(t) {
	local h = SoloDoorHint
	if (!Solo.ready || t < h.next) return
	h.next = t + 0.3
	if (Solo.human == null || !Solo.human.IsValid()) return
	if (Solo.human.GetHealth() <= 0) { h.wasDead = true; h.shown = false; return }
	if (h.wasDead) { h.wasDead = false; h.reshowAt = t + 0.2 }
	local team = Solo.human.GetTeam()
	if (h.team != 0 && team != h.team) { h.shown = false; h.reshowAt = t + 0.2 }
	h.team = team
	if (t < h.reshowAt) return
	if (h.door == null || !h.door.IsValid()) h.door = Entities.FindByName(null, "transition_exit_doorway_2")
	if (h.door == null) return
	local open = h.door in SoloDoors && SoloDoors[h.door]
	local want = !::SoloDoorWaitSeen && !open && (h.door.GetOrigin() - Solo.human.GetOrigin()).Length() < 900
	if (want == h.shown) return
	h.shown = want
	if (want) SoloHint("solo_hint_door", SOLO_DOOR_HINT, "+mouse_menu")
	else SoloHintEnd("solo_hint_door")
}
Solo.tickFns.append(SoloDoorHintTick)

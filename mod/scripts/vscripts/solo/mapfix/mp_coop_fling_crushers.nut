// mp_coop_fling_crushers: the door with the window (transition_exit_doorway_2, opened by the timer button) - teaches
// that a move ping past a closed door makes the bot walk up to it, wait, and go through once it opens (bot.nut
// SoloBotWaitAtDoor; even the designer did not know). Shown while the door is shut and the human is near it, until
// the bot has waited at a door once.
::SoloDoorHint <- { door = null, shown = false, next = 0.0 }
::SoloDoorHintTick <- function(t) {
	local h = SoloDoorHint
	if (!Solo.ready || t < h.next) return
	h.next = t + 0.3
	if (h.door == null || !h.door.IsValid()) h.door = Entities.FindByName(null, "transition_exit_doorway_2")
	if (h.door == null) return
	local open = h.door in SoloDoors && SoloDoors[h.door]
	local want = !::SoloDoorWaitSeen && !open && (h.door.GetOrigin() - Solo.human.GetOrigin()).Length() < 900
	if (want == h.shown) return
	h.shown = want
	if (want) SoloHint("solo_hint_door", "닫힌 문 너머에 이동 핑: 문이 열리면 봇이 지나감", "+mouse_menu")
	else SoloHintEnd("solo_hint_door")
}
Solo.tickFns.append(SoloDoorHintTick)

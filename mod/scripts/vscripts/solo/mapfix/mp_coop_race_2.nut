// mp_coop_race_2 (course 1, map 2): the room with four timed buttons (race_buttons) - where the action stack is first
// taught. A three-step hint while the human is in the room: countdown ping (stacking on) -> button pings (stacked) ->
// N (run). Over once a stack has run; a cleared stack starts it over. (The lever room of mp_coop_teambts then teaches
// the countdown ping as a wait, use.nut.)
::SoloRaceHint <- { buttons = null, shown = "", done = false, next = 0.0 }
::SOLO_RACE_HINT_DIST <- 520.0
::SOLO_RACE_HINTS <- {   // [caption, key binding]
	on = ["카운트다운 핑: 행동 쌓기", "+mouse_menu"],
	add = ["버튼을 보고 버튼 누르기 핑: 행동 추가", "+mouse_menu"],
	run = ["쌓은 행동 실행 (핑으로 더 쌓을 수도 있어요)", "solo_stack"]
}
::SoloRaceHintTick <- function(t) {
	local h = SoloRaceHint
	if (!Solo.ready || t < h.next) return
	h.next = t + 0.3
	if (h.buttons == null) {
		h.buttons = []
		local e = null
		while ((e = Entities.FindByName(e, "race_buttons")) != null) h.buttons.append(e)
		SoloLog("race hint: " + h.buttons.len() + " buttons")
	}
	if (h.buttons.len() == 0) return
	if (SoloStack.run != null && SoloStack.run.items.len() > 0) h.done = true
	local want = ""
	if (!h.done) {
		local near = false
		foreach (e in h.buttons) if (e.IsValid() && (e.GetOrigin() - Solo.human.GetOrigin()).Length() < SOLO_RACE_HINT_DIST) near = true
		if (near) want = !SoloStack.on ? "on" : (SoloStack.items.len() == 0 ? "add" : "run")
	}
	if (want == h.shown) return
	if (h.shown != "") SoloHintEnd("solo_hint_race_" + h.shown)
	h.shown = want
	if (want != "") SoloHint("solo_hint_race_" + want, SOLO_RACE_HINTS[want][0], SOLO_RACE_HINTS[want][1])
}
Solo.tickFns.append(SoloRaceHintTick)

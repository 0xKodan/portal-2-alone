// mp_coop_race_2 (course 1, map 2): the room with four timed buttons (race_buttons) - where the action stack is first
// taught. A four-step hint while the human is in the room: N (stacking on) -> first button -> second button -> N (run).
// Over once a stack has run; a cleared stack starts it over. (The lever room of mp_coop_teambts then teaches
// the countdown ping as a wait, use.nut.)
::SoloRaceHint <- { buttons = null, shown = "", done = false, next = 0.0, team = 0, wasDead = false, reshowAt = 0.0 }
::SOLO_RACE_HINT_DIST <- 520.0
::SOLO_RACE_HINTS <- {   // [caption ([Korean, English]), key binding]
	on = [["행동 쌓기", "Stack Actions"], "solo_stack"],
	add = [["버튼을 보고 누르기 지시 추가", "Ping a button to add a press"], "+mouse_menu"],
	more = [["다른 버튼에 누르기 지시 추가", "Ping another button to add a press"], "+mouse_menu"],
	run = [["행동 실행", "Run Actions"], "solo_stack"]
}
// stacked button presses (any button; a button ping at a lever is a lever pull, not counted)
::SoloRaceButtonCount <- function(items) {
	local n = 0
	foreach (it in items) if (it.cmd.find("button") == 0 && !SoloSigPullsLever(it)) n++
	return n
}
::SoloRaceHintTick <- function(t) {
	local h = SoloRaceHint
	if (!Solo.ready || t < h.next) return
	h.next = t + 0.3
	if (Solo.human == null || !Solo.human.IsValid()) return
	if (Solo.human.GetHealth() <= 0) { h.wasDead = true; h.shown = ""; return }
	if (h.wasDead) { h.wasDead = false; h.reshowAt = t + 0.2 }
	local team = Solo.human.GetTeam()
	if (h.team != 0 && team != h.team) { h.shown = ""; h.reshowAt = t + 0.2 }
	h.team = team
	if (t < h.reshowAt) return
	if (h.buttons == null) {
		h.buttons = []
		local e = null
		while ((e = Entities.FindByName(e, "race_buttons")) != null) h.buttons.append(e)
		SoloLog("race hint: " + h.buttons.len() + " buttons")
	}
	if (h.buttons.len() == 0) return
	if (SoloStack.run != null && SoloRaceButtonCount(SoloStack.run.items) > 0) h.done = true
	local want = ""
	if (!h.done) {
		local near = false
		foreach (e in h.buttons) if (e.IsValid() && (e.GetOrigin() - Solo.human.GetOrigin()).Length() < SOLO_RACE_HINT_DIST) near = true
		if (near) {
			local n = SoloRaceButtonCount(SoloStack.items)   // only button presses move the hint on, not moves etc.
			want = !SoloStack.on ? "on" : (n == 0 ? "add" : (n == 1 ? "more" : "run"))
		}
	}
	if (want == h.shown) return
	if (h.shown != "") SoloHintEnd("solo_hint_race_" + h.shown)
	h.shown = want
	if (want != "") SoloHint("solo_hint_race_" + want, SOLO_RACE_HINTS[want][0], SOLO_RACE_HINTS[want][1])
}
Solo.tickFns.append(SoloRaceHintTick)

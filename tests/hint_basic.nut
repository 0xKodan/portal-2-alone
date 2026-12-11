// Hint engine (solo/hint.nut) on its own data: the first ask gives level 1, an ask within SOLO_HINT_REPEAT gets
// the same hint, a later ask gives level 2, a pressed button (fired condition) moves to the next step, past the last level the
// last hint comes again, all steps done gives the finish line. Screenshot of the bot's hint ping: hb_ping.
::HB_BTN <- { cls = "prop_floor_button", at = Vector(-10112, -960, 3) }
::HB <- { stage = 0, until = 0.0, btn = null }
::HBW <- function(t, s) { HB.until = t + s; HB.stage++ }
::HBLog <- function() { return "step " + SoloHint.step + " lastStep " + SoloHint.lastStep + " levels " + ("s1" in SoloHint.level ? SoloHint.level.s1 : 0) + "/" + ("s2" in SoloHint.level ? SoloHint.level.s2 : 0) }
::HBStep <- function(t) {
	if (!Solo.ready || t < HB.until) return
	if (HB.stage < 100 && Time() > 150) { SoloTest(false, "hint_watchdog", "stage " + HB.stage); SoloServerCmd("quit"); HB.stage = 100; return }
	switch (HB.stage) {
	case 0:
		if (!SoloSettled()) return
		::SOLO_HINT_DATA = { steps = [
			{ id = "s1", done = { fired = HB_BTN, output = "OnPressed" }, hints = [
				{ say = [["테스트 힌트 1", "test hint 1"]], ping = { at = HB_BTN, icon = "look" } },
				{ say = [["테스트 힌트 2", "test hint 2"], ["둘째 줄", "second line"]], ping = { at = HB_BTN, icon = "move_here" } } ] },
			{ id = "s2", done = { area = [Vector(-99999, -99999, 9000), Vector(-99990, -99990, 9001)], who = "both" }, hints = [
				{ say = [["테스트 힌트 3", "test hint 3"]], ping = { at = Vector(-9728, -256, 4) } } ] }
		] }
		HB.btn = Entities.FindByClassnameNearest(HB_BTN.cls, HB_BTN.at, 64)
		SoloTest(HB.btn != null, "hint_button_found", "")
		HBW(t, 1.0); break
	case 1:
		SoloCmd_Hint()
		SoloTest(SoloHint.lastStep == "s1" && SoloHint.level.s1 == 1, "hint_first_ask_level1", HBLog())
		HBW(t, 2.0); break
	case 2:
		SoloServerCmd("jpeg hb_ping 80")
		SoloCmd_Hint()   // 2 s later: within 5 s - the same hint
		SoloTest(SoloHint.level.s1 == 1, "hint_repeat_within_window", HBLog())
		HBW(t, 6.0); break
	case 3:
		SoloCmd_Hint()
		SoloTest(SoloHint.level.s1 == 2 && SoloHint.sayQ.len() >= 1, "hint_later_ask_level2", HBLog() + " queued " + SoloHint.sayQ.len())
		HBW(t, 6.0); break
	case 4:
		SoloCmd_Hint()   // past the last level: the last hint again, the 'no more' line joined to its first line
		SoloTest(SoloHint.level.s1 == 2 && SoloHint.lastHint.say[0][0] == "테스트 힌트 2" && SoloHint.sayQ.len() == 2, "hint_past_last_level", HBLog())
		EntFireByHandle(HB.btn, "PressIn", "", 0, null, null)
		HBW(t, 1.0); break
	case 5:
		SoloTest(SoloHint.step == 1, "hint_button_moves_step", HBLog())
		SoloCmd_Hint()
		SoloTest(SoloHint.lastStep == "s2", "hint_next_step_hint", HBLog())
		::SOLO_HINT_DATA.steps[1].done = { area = [Vector(-99999, -99999, -99999), Vector(99999, 99999, 99999)], who = "both" }
		HBW(t, 6.0); break
	case 6:
		SoloCmd_Hint()
		SoloTest(SoloHint.step == 2 && SoloHint.lastStep == "(finish)", "hint_finish", HBLog())
		::SOLO_HINT_DATA = null
		HBW(t, 6.0); break
	case 7:
		SoloCmd_Hint()
		SoloTest(SoloHint.sayQ.len() == 1, "hint_no_data_line", "")
		HBW(t, 2.5); break
	case 8: SoloServerCmd("quit"); HB.stage = 100; break
	}
}
Solo.tickFns.append(HBStep)

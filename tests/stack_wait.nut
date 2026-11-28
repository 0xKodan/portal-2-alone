// The wait's seconds (the ping menu's wheel, plugin -> ::SoloRadialWaitSecs): a 7 s and a 1 s wait stacked, their icons
// in the box, and the 1 s wait taking about 1 s when run. mp_coop_doors start room.
::SW <- { stage = 0, until = 0.0, t0 = 0.0 }
::SWW <- function(t, s) { SW.until = t + s; SW.stage++ }
::SWSig <- function(cmd, pos, secs) {
	::SoloRadialWaitSecs = secs
	SoloRadialDispatch({ cmd = cmd, ent = -1, value = 0.0, pos = pos, normal = Vector(0, 0, 1) })
}
::SWStep <- function(t) {
	if (SW.stage < 100 && Time() > 150) { SoloTest(false, "stack_wait_watchdog", "stage " + SW.stage); SoloServerCmd("quit"); SW.stage = 100; return }
	if ((SW.stage == 0 && !SoloSettled()) || t < SW.until || SW.stage >= 100) return
	local h = Solo.human.GetOrigin()
	switch (SW.stage) {
	case 0: SoloServerCmd("cmd1 god"); SoloServerCmd("stopvideos"); SoloServerCmd("ss_force_primary_fullscreen 1"); SWW(t, 1.0); break
	case 1: SoloCmd_Stack(); SWW(t, 1.0); break
	case 2:
		SWSig("countdown", h + Vector(100, 0, 0), 7)
		SWSig("countdown", h + Vector(100, 0, 0), 1)
		SWSig("countdown", h + Vector(100, 0, 0), 0)   // no wheel: 3 s
		local it = SoloStack.items
		SoloTest(it.len() == 3 && SoloWaitSecs(it[0]) == 7.0 && SoloWaitSecs(it[1]) == 1.0 && SoloWaitSecs(it[2]) == 3.0,
			"stack_wait_secs", it.len() + " " + (it.len() == 3 ? SoloWaitSecs(it[0]) + " " + SoloWaitSecs(it[1]) + " " + SoloWaitSecs(it[2]) : ""))
		SoloTest(SoloStackName(it[0]) == "7초 대기" && SoloStackIcon(it[1]) == 11, "stack_wait_name_icon", SoloStackName(it[0]) + " " + SoloStackIcon(it[1]))
		SWW(t, 0.6); break
	case 3: SoloServerCmd("jpeg stack_wait_box 90"); SWW(t, 0.3); break
	case 4:
		// only the 1 s wait: time it
		SoloStack.items = [SoloStack.items[1]]
		SW.t0 = Time(); SoloCmd_Stack(); SWW(t, 0.4); break
	case 5: SoloServerCmd("jpeg stack_wait_running 90"); SW.stage++; break
	case 6:
		if (SoloStack.run != null && Time() < SW.t0 + 6) return
		local took = Time() - SW.t0
		SoloTest(SoloStack.run == null && took < 2.6, "stack_wait_one_second", "took " + took)
		SoloServerCmdDelayed("quit", 0.6); SW.stage = 100; break
	}
}
Solo.tickFns.append(SWStep)

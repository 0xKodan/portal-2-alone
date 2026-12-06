// A wait pinged while stacking shows only its seconds (one countdown_3 icon, not 3..2..1..go), and a stacked n-second
// wait counts down with the bot's pings when it runs (countdown_5 .. countdown_1, countdown_go; 4..9 are the mod's
// icons). mp_coop_doors start room. The countdown ping is sent as the human's client command with the menu's time (0.30),
// so the server sends it back as the menu's would (AddLocator).
// A move stacked after the wait is pinged on the wait's zero instead of "go".
// Screenshots: stackwait_picked (a single 3), stackwait_picked_later (no 2 after it), stackwait_cd5, _cd4, _cd2,
// _go (zero: the move's ping, not "go").
::SW <- { stage = 0, until = 0.0, pos = null }
::SWW <- function(t, s) { SW.until = t + s; SW.stage++ }
::SWPing <- function(cmd, pos) {
	SoloServerCmd(format("cmd1 signify %s -1 %s %.2f %.2f %.2f 0.00 0.00 1.00", cmd, cmd == "countdown" ? "0.30" : "0.00", pos.x, pos.y, pos.z))
}
::SWStep <- function(t) {
	if (SW.stage < 100 && Time() > 150) { SoloTest(false, "stack_wait_watchdog", "stage " + SW.stage); SoloServerCmd("quit"); SW.stage = 100; return }
	if ((SW.stage == 0 && !SoloSettled()) || t < SW.until || SW.stage >= 100) return
	switch (SW.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("stopvideos"); SoloServerCmd("ss_force_primary_fullscreen 1")
		local h = Solo.human.GetOrigin()
		local f = SoloEyeAngles("human"), yaw = f.y * PI / 180.0
		SW.pos = h + Vector(cos(yaw) * 150, sin(yaw) * 150, 0)
		local tr = SoloTrace(SW.pos + Vector(0, 0, 32), SW.pos - Vector(0, 0, 64), Solo.human)
		if (tr.hit) SW.pos = tr.pos
		SoloServerCmd(format("cmd1 setang 22 %.1f 0", f.y))
		SWW(t, 1.0); break
	case 1: SoloCmd_Stack(); SWW(t, 1.0); break
	case 2: SWPing("countdown", SW.pos); SWW(t, 0.5); break
	case 3: SoloServerCmd("jpeg stackwait_picked 85"); SWW(t, 1.1); break
	case 4: SoloServerCmd("jpeg stackwait_picked_later 85"); SWPing("move_here", SW.pos + Vector(-40, 40, 0)); SWW(t, 3.0); break
	case 5:
		SoloTest(SoloStack.items.len() == 2 && SoloStack.items[0].cmd == "countdown", "stack_wait_stacked", "" + SoloStack.items.len())
		if (SoloStack.items.len() == 2) SoloStack.items[0].secs <- 5.0
		SoloStackShow(true)
		SoloCmd_Stack(); SWW(t, 0.5); break
	case 6: SoloServerCmd("jpeg stackwait_cd5 85"); SWW(t, 1.0); break
	case 7: SoloServerCmd("jpeg stackwait_cd4 85"); SWW(t, 2.0); break
	case 8: SoloServerCmd("jpeg stackwait_cd2 85"); SWW(t, 1.9); break
	case 9: SoloServerCmd("jpeg stackwait_go 85"); SWW(t, 2.0); break
	case 10:
		SoloTest(SoloStack.run == null && SoloStack.on && SoloStack.items.len() == 2, "stack_wait_done_kept", "" + SoloStack.items.len())
		SoloServerCmdDelayed("quit", 0.6); SW.stage = 100; break
	}
}
Solo.tickFns.append(SWStep)

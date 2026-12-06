// Stacked pings and the game's own ping: when the bot does a stacked action, its ping (marker + the partner's icon, in the
// bot's colour) is shown. The pings are sent as the human's client command (signify), as the menu sends them - but not
// through the menu, so the menu's own icon (hidden while stacking by the plugin) is not covered here.
// mp_coop_doors start room. Screenshots: stack_ping_normal (a plain ping: marker), stack_ping_stacking (marker),
// stack_ping_running / 2 / 3 (0.2 / 0.8 / 2 s after the run starts: the bot's ping with its icon).
::SP <- { stage = 0, until = 0.0, pos = null }
::SPW <- function(t, s) { SP.until = t + s; SP.stage++ }
::SPPing <- function(cmd, pos) {
	SoloServerCmd(format("cmd1 signify %s -1 0.00 %.2f %.2f %.2f 0.00 0.00 1.00", cmd, pos.x, pos.y, pos.z))
}
::SPStep <- function(t) {
	if (SP.stage < 100 && Time() > 150) { SoloTest(false, "stack_ping_watchdog", "stage " + SP.stage); SoloServerCmd("quit"); SP.stage = 100; return }
	if ((SP.stage == 0 && !SoloSettled()) || t < SP.until || SP.stage >= 100) return
	switch (SP.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("stopvideos"); SoloServerCmd("ss_force_primary_fullscreen 1")
		local h = Solo.human.GetOrigin()
		local f = SoloEyeAngles("human"), yaw = f.y * PI / 180.0
		SP.pos = h + Vector(cos(yaw) * 150, sin(yaw) * 150, 0)
		local tr = SoloTrace(SP.pos + Vector(0, 0, 32), SP.pos - Vector(0, 0, 64), Solo.human)
		if (tr.hit) SP.pos = tr.pos
		SoloServerCmd(format("cmd1 setang 22 %.1f 0", f.y))
		SPW(t, 1.0); break
	case 1: SPPing("look", SP.pos); SPW(t, 0.5); break
	case 2: SoloServerCmd("jpeg stack_ping_normal 85"); SPW(t, 4.0); break   // the marker fades
	case 3: SoloCmd_Stack(); SPW(t, 1.0); break
	case 4: SPPing("move_here", SP.pos); SPW(t, 0.5); break
	case 5:
		SoloTest(SoloStack.items.len() == 1 && ("raw" in SoloStack.items[0]), "stack_ping_stacked", "" + SoloStack.items.len())
		SoloServerCmd("jpeg stack_ping_stacking 85"); SPW(t, 4.0); break
	case 6: SoloCmd_Stack(); SPW(t, 0.2); break
	case 7: SoloServerCmd("jpeg stack_ping_running 85"); SPW(t, 0.6); break
	case 8: SoloServerCmd("jpeg stack_ping_running2 85"); SPW(t, 1.2); break
	case 9: SoloServerCmd("jpeg stack_ping_running3 85"); SPW(t, 5.0); break
	case 10:
		SoloTest(SoloStack.run == null && SoloStack.on && SoloStack.items.len() == 1, "stack_ping_done_kept", "" + SoloStack.items.len())
		SoloServerCmdDelayed("quit", 0.6); SP.stage = 100; break
	}
}
Solo.tickFns.append(SPStep)

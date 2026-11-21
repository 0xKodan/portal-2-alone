// Swap result screen (the game's Portal 1 challenge stats screen, fed by the plugin) in the exit room.
// Looks at the room first (screenshots), then puts a result screen in front of the human and takes pictures of it.
::SS <- { stage = 0, until = 0.0, room = null, out = null, mid = null }
::SSW <- function(t, s) { SS.until = t + s; SS.stage++ }
::SSAim <- function(pos) { local a = SoloVecAng(pos - Solo.human.EyePosition()); SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1])) }
::SSStep <- function(t) {
	// the bot is the camera and walks off to its exit tube by itself: hold it on the camera spot
	if ("cam" in SS && SS.cam != null && SS.stage < 100) { Solo.human.SetOrigin(SS.cam); Solo.human.SetVelocity(Vector(0, 0, 0)) }
	if (!SoloSettled() || t < SS.until || SS.stage >= 100) return
	if (Time() > 150) { SoloTest(false, "stats_watchdog", "stage " + SS.stage); SoloServerCmd("quit"); SS.stage = 100; return }
	switch (SS.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("ss_force_primary_fullscreen 1")
		local lifts = SoloExitLifts()
		if (lifts.len() < 2) { SoloTest(false, "stats_lifts", "" + lifts.len()); SoloServerCmd("quit"); SS.stage = 100; return }
		local a = SoloExitApproach(lifts[0]), b = SoloExitApproach(lifts[1])
		SS.mid = (a + b) * 0.5
		SS.out = SoloNorm(SoloFlat(SS.mid - (lifts[0].floor + lifts[1].floor) * 0.5))
		SS.room = SoloFindFloor(SS.mid.x + SS.out.x * 120, SS.mid.y + SS.out.y * 120, SS.mid.z + 32, SS.mid.z - 64)
		if (SS.room == null) SS.room = SS.mid
		foreach (l in lifts) SoloLog("SS lift " + l.color + " floor " + SoloVecStr(l.floor) + " mins " + SoloVecStr(l.mins) + " maxs " + SoloVecStr(l.maxs))
		SoloLog("SS room " + SoloVecStr(SS.room) + " out " + SoloVecStr(SS.out))
		Solo.human.SetOrigin(SS.room + Vector(0, 0, 2))
		// walls around the room
		foreach (d in [SS.out, SS.out * -1, Vector(-SS.out.y, SS.out.x, 0), Vector(SS.out.y, -SS.out.x, 0)]) {
			local from = SS.room + Vector(0, 0, 64), to = from + d * 1000
			local f = TraceLine(from, to, null)
			SoloLog("SS wall " + SoloVecStr(d) + " at " + (f * 1000) + " ceiling " + (TraceLine(from, from + Vector(0, 0, 1000), null) * 1000))
		}
		SSW(t, 1.0); break
	case 1: SSAim(SS.mid); SSW(t, 0.5); break
	case 2: SoloServerCmd("jpeg stats_room_tubes 80"); SSW(t, 0.5); break
	case 3: SSAim(SS.room + SS.out * 300 + Vector(0, 0, 60)); SSW(t, 0.5); break
	case 4: SoloServerCmd("jpeg stats_room_back 80"); SSW(t, 0.5); break
	case 5: SSAim(SS.room + Vector(-SS.out.y, SS.out.x, 0) * 300 + Vector(0, 0, 60)); SSW(t, 0.5); break
	case 6: SoloServerCmd("jpeg stats_room_left 80"); SSW(t, 0.5); break
	case 7: SSAim(SS.room + Vector(SS.out.y, -SS.out.x, 0) * 300 + Vector(0, 0, 60)); SSW(t, 0.5); break
	case 8: SoloServerCmd("jpeg stats_room_right 80"); SSW(t, 0.5); break
	case 9:   // a result screen in front of the human, looking at it
		SoloSwapCount = 1
		// the human is in the exit room: the screen goes up by itself (SoloStatsTick)
		SSW(t, 0.3); break
	case 10:
		SoloTest(SoloStatsState.shown, "stats_auto_shown", "room " + (SoloStatsState.room ? SoloVecStr(SoloStatsState.room.spot) : "-"))
		local sp = SoloStatsState.room.spot, near = sp + SS.out * 150
		SS.cam <- SoloFindFloor(near.x, near.y, near.z, near.z - 200) + Vector(0, 0, 2)
		SSAim(SoloStatsState.room ? SoloStatsState.room.spot : SS.room); SSW(t, 1.5); break
	case 11:
		local n = 0, e = null
		while ((e = Entities.FindByClassname(e, "vgui_screen")) != null) { n++; SoloLog("SS screen " + e.GetName() + " at " + SoloVecStr(e.GetOrigin()) + " owner " + e.GetOwner() + " parent " + e.GetMoveParent()) }
		SoloLog("SS view: human " + SoloVecStr(Solo.human.EyePosition()) + " fwd " + SoloVecStr(Solo.human.GetAngles()) + " bot " + SoloVecStr(Solo.bot.EyePosition()))
		SoloTest(::SoloStatsOK == true, "stats_plugin_ok", "SoloStatsOK " + ::SoloStatsOK)
		SoloServerCmd("jpeg stats_screen_1 85"); SSW(t, 4.0); break
	case 12: SoloServerCmd("jpeg stats_screen_2 85"); SSW(t, 6.0); break
	case 13: SoloServerCmd("jpeg stats_screen_3 85"); SSW(t, 0.5); break
	case 14:   // a swap while the sign is up (user report: the sign disappeared)
		SoloSwapCounted(); SoloSwap(); SSW(t, 3.0); break
	case 15:
		SS.cam <- SS.cam   // (the hold moves to the new human: same spot)
		SSAim(SoloStatsState.room.spot); SSW(t, 1.5); break
	case 16:
		local scr = ("SoloStatsScreen" in getroottable()) ? ::SoloStatsScreen : null
		SoloLog("SS after swap: screen " + scr + (scr ? " at " + SoloVecStr(scr.GetOrigin()) : ""))
		SoloServerCmd("jpeg stats_after_swap 85"); SoloServerCmdDelayed("quit", 0.6); SS.stage = 100; break
	}
}
Solo.tickFns.append(SSStep)

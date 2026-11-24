// mp_coop_tbeam_maze: the bot must walk up the stairs by the exit door (an animated staircase: robo_rampa panels, with
// an invisible func_movelinear "collision_stairs" ramp as their collision). User report: it stopped at the bottom.
// Raise them as the map does (the button proxy's relay: collision_stairs Open + the ramp relays), send the bot up,
// screenshots from the side, log what it stood on. Then reproduce the reported approach to the open exit door.
::MS <- { stage = 0, until = 0.0, from = Vector(-2186, -3192, -479), goal = Vector(-2373.1, -3154.1, -361.3) }
::MSW <- function(t, s) { MS.until = t + s; MS.stage++ }
::MSStep <- function(t) {
	if (MS.stage < 100 && Time() > 150) { SoloTest(false, "maze_stairs_watchdog", "stage " + MS.stage); SoloServerCmd("quit"); MS.stage = 100; return }
	if ((MS.stage == 0 && !SoloSettled()) || t < MS.until || MS.stage >= 100) return
	switch (MS.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("stopvideos")
		EntFire("button_2-proxy", "OnProxyRelay2", "", 0)
		EntFire("button_2-proxy", "OnProxyRelay6", "", 0)
		MSW(t, 4.0); break
	case 1:
		local cs = Entities.FindByName(null, "collision_stairs")
		SoloLog("MS collision_stairs at " + (cs ? SoloVecStr(cs.GetOrigin()) + " ang " + SoloVecStr(cs.GetAngles()) + " f " + SoloVecStr(cs.GetForwardVector()) : "?"))
		foreach (n in ["robo_rampa_01_panel"]) { local e = null; while ((e = Entities.FindByName(e, n)) != null) SoloLog("MS panel " + e + " at " + SoloVecStr(e.GetOrigin()) + " ang " + SoloVecStr(e.GetAngles())) }
		Solo.bot.SetOrigin(MS.from); Solo.bot.SetVelocity(Vector(0, 0, 0))
		Solo.human.SetOrigin(MS.from + Vector(160, 120, 0)); Solo.human.SetVelocity(Vector(0, 0, 0))
		local a = SoloVecAng(Vector(-2360, -3160, -440) - Solo.human.EyePosition())
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		MSW(t, 1.0); break
	case 2:
		// drop the bot at points up the stairs: where it lands is the real floor (entities included)
		if (!("dy" in MS)) MS.dy <- -2880.0
		else SoloLog("MS land y " + (MS.dy + 32) + ": z " + Solo.bot.GetOrigin().z + " (data " + SoloFindFloor(-2400, MS.dy + 32, -300, -560) + ")")
		if (MS.dy >= -3200) {
			Solo.bot.SetOrigin(Vector(-2400, MS.dy, -330)); Solo.bot.SetVelocity(Vector(0, 0, 0))
			MS.dy -= 32; MS.until = t + 0.7; return
		}
		Solo.bot.SetOrigin(MS.from); Solo.bot.SetVelocity(Vector(0, 0, 0))
		MS.until = t + 0.5; MS.stage = 20; return
	case 20:
		MS.stage = 2
		SoloBotCommandGoTo(MS.goal)   // (a ping from the test spot reads as "through the exit door")
		MSW(t, 2.5); break
	case 3: SoloServerCmd("jpeg maze_stairs_a 85"); SoloLog("MS bot " + SoloVecStr(Solo.bot.GetOrigin())); MSW(t, 3.0); break
	case 4: SoloServerCmd("jpeg maze_stairs_b 85"); SoloLog("MS bot " + SoloVecStr(Solo.bot.GetOrigin())); MSW(t, 4.0); break
	case 5:
		local d = (Solo.bot.GetOrigin() - MS.goal).Length()
		SoloTest(d < 64, "maze_stairs_bot_up", "bot " + SoloVecStr(Solo.bot.GetOrigin()) + " " + d + "u from the goal")
		SoloServerCmd("jpeg maze_stairs_c 85")
		EntFire("@exit_door", "Open")
		Solo.bot.SetOrigin(Vector(-2367, -3142.4, -363)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		MSW(t, 2.0); break
	case 6:
		foreach (lift in SoloExitLifts()) if (lift.color == SoloPlayerColor(Solo.bot)) { MS.lift <- lift; break }
		if ("lift" in MS) SoloBotGoToLift(MS.lift)
		MSW(t, 12.0); break
	case 7:
		SoloTest("lift" in MS && SoloInLift(MS.lift, Solo.bot), "maze_stairs_bot_through_exit", "bot " + SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmd("jpeg maze_stairs_exit 85")
		SoloServerCmdDelayed("quit", 0.5); MS.stage = 100; break
	}
}
Solo.tickFns.append(MSStep)

// Pathfinding on mp_coop_doors:
//  1) goal behind the closed exit door: planner must NOT path through the door (TraceLine can't see it);
//     the bot should go to the nearest reachable spot and stop.
//  2) radial portal_place dispatch smoke test.
::P <- { stage = 0, until = 0.0, goal = Vector(-10170, -650, 0) }
::PW <- function(t, s) { P.until = t + s; P.stage++ }
::PStep <- function(t) {
	if (!SoloSettled() || t < P.until) return
	if (P.stage < 100 && Time() > 170) { SoloTest(false, "path_watchdog", "timeout at stage " + P.stage); SoloServerCmd("quit"); P.stage = 100; return }
	switch (P.stage) {
	case 0:
		SoloRefreshObstacles()
		SoloLog("closed doors tracked: " + SoloPath.obstacles.len())
		SoloTest(SoloSegmentBlocked(Vector(-9760, -600, 40), Vector(-9760, -440, 40)), "door_obstacle_blocks_segment", "")
		P.start <- Solo.bot.GetOrigin()
		local g = P.goal
		SoloOnRadial(-1, format("signify move_here -1 0.00 %.2f %.2f %.2f 0.00 0.00 1.00", g.x, g.y, g.z))
		PW(t, 0.5); break
	case 1:
		if ((SoloPath.search != null || SoloBot.move != null) && t < P.until + 60) return
		local o = Solo.bot.GetOrigin()
		SoloTest(o.y < -560 && (o - P.start).Length() > 300 && SoloOnGround(Solo.bot), "path_stops_before_closed_door", "bot " + SoloVecStr(o) + " moved " + (o - P.start).Length())
		SoloServerCmd("ss_force_primary_fullscreen 0"); PW(t, 0.8); break
	case 2: SoloServerCmd("jpeg path1_end 70"); PW(t, 0.5); break
	case 3: SoloServerCmd("quit"); P.stage = 100; break
	}
}
Solo.tickFns.append(PStep)

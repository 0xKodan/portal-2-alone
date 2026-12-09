// Replay the reported walk and both firing angles on mp_coop_tbeam_end.
::TP <- { stage = 0, until = 0.0 }
::TPStep <- function(t) {
	if (TP.stage == 100) return
	if (Time() > 100) {
		SoloTest(false, "tbeam_end_pings_watchdog", "stage " + TP.stage)
		TP.stage = 100
		SoloServerCmd("quit")
		return
	}
	if (t < TP.until || (TP.stage == 0 && !SoloSettled())) return
	local target = Vector(1153.6, 1426.5, 894)
	switch (TP.stage) {
	case 0:
		SoloServerCmd("stopvideos")
		SoloServerCmd("portal_place 1 0 992 1920 -640 0 270 0")
		SoloServerCmd("portal_place 1 1 416 1280 192 0 90 0")
		SoloServerCmd("portal_place 2 0 1152 1408 894 90 0 0")
		SoloServerCmd("portal_place 2 1 -64 1312 512 0 90 0")
		Solo.human.SetOrigin(Vector(-287.4, 2048.7, 639))
		Solo.bot.SetOrigin(Vector(142.8, 1711.4, 448))
		TP.until = t + 2.0
		break
	case 1:
		SoloRefreshHazards()
		SoloTest(SoloInHazard(Vector(428.7, 1425.9, 256)), "tbeam_end_turret_ledge_hazard", "route past the shaft turret")
		SoloBotCommandMove(Vector(-272.1, 2119, 639), Vector(-272.1, 2175, 682.5))
		TP.until = t + 9.0
		break
	case 2:
		local org = Solo.bot.GetOrigin()
		SoloTest(org.z >= 400, "tbeam_end_move_stays_above_turret_ledge", SoloVecStr(org))
		SoloBotStop()
		SoloTestPortal(Solo.bot, 0, Vector(-272, 2176, 768), Vector(0, -1, 0))
		Solo.bot.SetOrigin(Vector(1117, 979.4, 640))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		TP.until = t + 0.6
		break
	case 3:
		SoloRadialDispatch({ cmd = "portal_place_wall", ent = -1, value = 0.0, pos = target, normal = Vector(0, 0, -1) })
		TP.until = t + 4.0
		break
	case 4:
		local p = SoloPortalOf(Solo.bot, 0)
		SoloTest(p != null && (p.GetOrigin() - target).Length() < 64 && (Solo.bot.GetOrigin() - Vector(1117, 979.4, 640)).Length() < 32,
			"tbeam_end_shot_from_reported_position", p == null ? "no portal" : SoloVecStr(p.GetOrigin()))
		SoloServerCmd("jpeg tbeam_end_fire_view 85")
		SoloTestPortal(Solo.bot, 0, Vector(-272, 2176, 768), Vector(0, -1, 0))
		Solo.bot.SetOrigin(Vector(1003.1, 1774.1, 640))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		TP.until = t + 0.5
		break
	case 5:
		// Lose one trace reply after the engine has already answered a shot.
		TP.savedTrace <- ::SoloShotTraceDone
		::SoloShotTraceDone = function(ok, frac, x, y, z, nx, ny, nz, contents, flags, surface, ...) {}
		SoloRadialDispatch({ cmd = "portal_place_wall", ent = -1, value = 0.0, pos = target, normal = Vector(0, 0, -1) })
		TP.until = t + 0.85
		break
	case 6:
		::SoloShotTraceDone = TP.savedTrace
		SoloTest(::SoloShotEngine == true, "tbeam_end_trace_recovers_after_timeout", "engine trace still enabled")
		SoloBotStop()
		SoloTestPortal(Solo.bot, 0, Vector(-272, 2176, 768), Vector(0, -1, 0))
		TP.until = t + 0.5
		break
	case 7:
		SoloRadialDispatch({ cmd = "portal_place_wall", ent = -1, value = 0.0, pos = target, normal = Vector(0, 0, -1) })
		TP.until = t + 2.0
		break
	case 8:
		local p = SoloPortalOf(Solo.bot, 0)
		SoloTest(p != null && (p.GetOrigin() - target).Length() < 64, "tbeam_end_shot_from_open_side", p == null ? "no portal" : SoloVecStr(p.GetOrigin()))
		SoloServerCmdDelayed("quit", 0.6)
		TP.stage = 100
		return
	}
	TP.stage++
}
Solo.tickFns.append(TPStep)

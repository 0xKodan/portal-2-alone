// Open the native menu on the underside of a redirected beam in mp_coop_tbeam_end.
// Check that walking reaches the floor beyond it and riding boards the redirected beam.
::FRM <- { stage = 0, until = 0.0, beamHit = null, botStart = Vector(776.8, 954.9, 640) }
::FRMStep <- function(t) {
	if (FRM.stage == 100) return
	if (Time() > 60) {
		SoloTest(false, "funnel_radial_menu_watchdog", "stage " + FRM.stage)
		SoloServerCmd("quit")
		FRM.stage = 100
		return
	}
	if (t < FRM.until || (FRM.stage == 0 && !SoloSettled())) return
	switch (FRM.stage) {
	case 0:
		SoloServerCmd("stopvideos")
		SoloServerCmd("portal_place 2 0 1152 1408 894 90 0 0")
		SoloServerCmd("portal_place 2 1 768 1024 768 0 270 0")
		Solo.human.SetOrigin(Vector(667.7, 778.1, 640))
		Solo.bot.SetOrigin(FRM.botStart)
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		break
	case 1:
		local a = SoloVecAng(Vector(757, 843.31, 727) - Solo.human.EyePosition())
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		break
	case 2:
		SoloServerCmd("cmd1 +mouse_menu")
		break
	case 3:
		SoloServerCmd("jpeg funnel_radial_menu 90")
		break
	case 4:
		SoloServerCmd("cmd1 -mouse_menu")
		break
	case 5:
		foreach (entry in SoloRadialLog) {
			if (entry.raw.find("signify look ") == 0) FRM.beamHit = entry.raw.slice(12)
		}
		SoloTest(FRM.beamHit != null, "funnel_menu_reports_surface", FRM.beamHit == null ? "no native menu ping" : FRM.beamHit)
		SoloCmd_Stack()
		// The native walking choice on this same ray hits the wall behind the beam.
		SoloOnRadial(-1, "signify funnel_walk -1 0.00 1003.01 1022.97 790.23 0.00 -1.00 0.00")
		SoloCmd_Stack()
		break
	case 9:
		local pos = Solo.bot.GetOrigin()
		local reached = (pos - Vector(1003, 967, 640)).Length() < 42 && SoloFunnelInside(Solo.bot) == null
		SoloTest(reached, "funnel_menu_walks_behind_beam", SoloVecStr(pos))
		Solo.bot.SetOrigin(FRM.botStart)
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		break
	case 11:
		if (FRM.beamHit == null) break
		SoloCmd_Stack()
		SoloOnRadial(-1, "signify funnel_ride" + FRM.beamHit)
		local item = SoloStack.items.len() == 1 ? SoloStack.items[0] : null
		SoloTest(item != null && "funnelEnt" in item && item.funnelEnt != null, "funnel_menu_queues_beam", "redirected beam")
		SoloCmd_Stack()
		break
	case 16:
		local inf = SoloFunnelInside(Solo.bot)
		local entered = inf != null && (inf.seg.s - Vector(768, 1024, 768)).Length() < 8
		SoloTest(entered, "funnel_menu_boards_beam", SoloVecStr(Solo.bot.GetOrigin()))
		SoloServerCmdDelayed("quit", 0.6)
		FRM.stage = 100
		return
	}
	FRM.stage++
	FRM.until = t + 0.8
}
Solo.tickFns.append(FRMStep)

// The ping menu (mod/scripts/radialmenu_solo.txt): screenshots of it opened at a portalable floor (portal 1 / portal 2
// wedges West / East) and at an open portal (portal wedges NorthWest / NorthEast). mp_coop_tbeam_polarity3.
::RM <- { stage = 0, until = 0.0, target = Vector(256, 255.7, -184), dispatch = SoloRadialDispatch }
::RMW <- function(t, s) { RM.until = t + s; RM.stage++ }
::RMAim <- function() {
	local a = SoloVecAng(RM.target - Solo.human.EyePosition())
	SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
}
::RMStep <- function(t) {
	if (RM.stage < 100 && Time() > 120) { SoloTest(false, "radial_menu_watchdog", "stage " + RM.stage); SoloServerCmd("quit"); RM.stage = 100; return }
	if ((RM.stage == 0 && !SoloSettled()) || t < RM.until || RM.stage >= 100) return
	switch (RM.stage) {
	case 0:
		SoloServerCmd("cmd1 god"); SoloServerCmd("cmd2 god"); SoloServerCmd("stopvideos"); SoloServerCmd("cl_fastradial 1")
		::SoloFullscreen = true; ::SoloFullscreenT = 0.0
		Solo.human.SetOrigin(Vector(352, 255.7, -191.9)); Solo.human.SetVelocity(Vector(0, 0, 0))
		Solo.bot.SetOrigin(Vector(349.2, 223.7, -191.0)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		// Menu screenshots must not dispatch whichever command happens to be under the desktop cursor.
		::SoloRadialDispatch = function(sig) {}
		RMW(t, 1.0); break
	case 1: RMAim(); RMW(t, 0.6); break
	case 2: SoloServerCmd("developer 2"); SoloServerCmd("cmd1 +mouse_menu"); RMW(t, 0.8); break
	case 3: SoloServerCmd("jpeg radial_menu_floor 90"); RMW(t, 0.4); break
	case 4: SoloServerCmd("cmd1 -mouse_menu"); SoloServerCmd("developer 0"); RMW(t, 1.0); break
	case 5:
		SoloServerCmd(format("portal_place %d 0 256 255.7 -183.5 -90 0 0", SoloLinkageOf(Solo.human)))
		SoloServerCmd(format("portal_place %d 1 992 0 -95.5 0 180 0", SoloLinkageOf(Solo.human)))
		RMW(t, 1.0); break
	case 6: RMAim(); RMW(t, 0.5); break
	case 7: SoloServerCmd("developer 2"); SoloServerCmd("cmd1 +mouse_menu"); RMW(t, 0.8); break
	case 8: SoloServerCmd("jpeg radial_menu_portal 90"); RMW(t, 0.4); break
	case 9: SoloServerCmd("cmd1 -mouse_menu"); SoloServerCmd("developer 0"); RMW(t, 1.0); break
	case 10:   // the portal 2 wedge on the open portal (the ping carries only the portal): the bot shoots portal 2 there
		::SoloRadialDispatch = RM.dispatch
		local pt = Entities.FindByClassnameWithin(null, "prop_portal", RM.target, 16)
		SoloLog("RM portal at the target: " + pt)
		if (pt != null) SoloRadialDispatch({ cmd = "portal_place_floor", ent = pt.entindex(), value = 0.0, pos = Vector(3.4e38, 3.4e38, 3.4e38), normal = Vector(3.4e38, 3.4e38, 3.4e38) })
		RMW(t, 3.0); break
	case 11:
		local ok = false
		foreach (p, k in SoloPortal.info) if (k.group == SoloLinkageOf(Solo.bot) && k.idx == 1 && k.open && (p.GetOrigin() - RM.target).Length() < 24) ok = true
		SoloTest(ok, "radial_menu_portal2_on_open_portal", "bot group " + SoloLinkageOf(Solo.bot))
		SoloServerCmd("quit"); RM.stage = 100; break
	}
}
Solo.tickFns.append(RMStep)

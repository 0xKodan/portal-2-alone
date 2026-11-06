// Radial "portal_enter": the bot must walk into the pinged portal and come out of its partner.
// mp_coop_laser_2: two facing walls with placement helpers at (672,-416,-528) and (64,-416,-528).
// Case A: signify carries the portal's entity index (what the game sends).
// Case B: entity index -1 -> fall back to the portal along the human's aim.
// Case C: real index but the position is FLT_MAX (ray through the portal ended in the void) - must not be dropped.
::E <- { stage = 0, until = 0.0, p0 = null, p1 = null, mode = "A" }
::EW <- function(t, s) { E.until = t + s; E.stage++ }
::EStep <- function(t) {
	if (!SoloSettled() || t < E.until) return
	if (E.stage < 100 && Time() > 170) { SoloTest(false, "enter_watchdog", "stage " + E.stage); SoloServerCmd("quit"); E.stage = 100; return }
	switch (E.stage) {
	case 0: // bot places portal 0 on the east wall
		Solo.bot.SetOrigin(Vector(532, -416, -576)); Solo.bot.SetVelocity(Vector(0, 0, 0)); EW(t, 0.4); break
	case 1: SoloRadialDispatch({ cmd = "portal_place_wall", ent = -1, value = 0.0, pos = Vector(672, -416, -528), normal = Vector(-1, 0, 0) }); EW(t, 1.0); break
	case 2: Solo.bot.SetOrigin(Vector(204, -416, -576)); Solo.bot.SetVelocity(Vector(0, 0, 0)); EW(t, 0.4); break
	case 3: SoloRadialDispatch({ cmd = "portal_place_wall", ent = -1, value = 0.0, pos = Vector(64, -416, -528), normal = Vector(1, 0, 0) }); EW(t, 1.0); break
	case 4:
		E.p0 = SoloPortalOf(Solo.bot, 0); E.p1 = SoloPortalOf(Solo.bot, 1)
		local ok = SoloPortalOpen(E.p0) && SoloPortalOpen(E.p1)
		SoloTest(ok, "enter_setup_pair", (E.p0 ? SoloVecStr(E.p0.GetOrigin()) : "none") + " / " + (E.p1 ? SoloVecStr(E.p1.GetOrigin()) : "none"))
		if (!ok) { E.stage = 30; break }
		// human stands in the middle and looks at portal 0; bot waits 200u in front of portal 0
		// known floor spots (from the slots test): in front of each helper
		Solo.human.SetOrigin(Vector(300, -416, -576)); Solo.bot.SetOrigin(Vector(532, -416, -576))
		Solo.bot.SetVelocity(Vector(0, 0, 0))
		EW(t, 0.5); break
	case 5:
		local a = SoloVecAng(E.p0.GetOrigin() - Solo.human.EyePosition())
		SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
		EW(t, 0.4); break
	case 6:
		local idx = E.mode == "B" ? -1 : SoloEntIndex(E.p0)
		// the real ping ray goes through portal 0 and hits something beyond portal 1: send such a point
		local beyond = E.p1.GetOrigin() + E.p1.GetForwardVector() * 300
		if (E.mode == "C")   // what the game really sends when the ray through the portal ends in the void
			SoloOnRadial(-1, format("signify portal_enter %d 0.00 340282346638528860000000000000000000000.00 340282346638528860000000000000000000000.00 340282346638528860000000000000000000000.00 340282346638528860000000000000000000000.00 340282346638528860000000000000000000000.00 340282346638528860000000000000000000000.00", idx))
		else SoloOnRadial(-1, format("signify portal_enter %d 0.00 %.2f %.2f %.2f 1.00 0.00 0.00", idx, beyond.x, beyond.y, beyond.z))
		E.start <- Solo.bot.GetOrigin()
		EW(t, 0.5); break
	case 7:
		if ((SoloPath.search != null || SoloBot.move != null) && t < E.until + 12) return
		local o = Solo.bot.GetOrigin(), d = (o - E.p1.GetOrigin()).Length()
		SoloTest(d < 200, "enter_case_" + E.mode + "_came_out_of_partner", "bot " + SoloVecStr(o) + " dist to exit portal " + d)
		if (E.mode == "A") { E.mode = "B"; E.stage = 4; E.until = t + 0.5; break }
		if (E.mode == "B") { E.mode = "C"; E.stage = 4; E.until = t + 0.5; break }
		E.stage = 30; break
	case 30: SoloServerCmd("quit"); E.stage = 100; break
	}
}
Solo.tickFns.append(EStep)

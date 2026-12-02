// mp_coop_start gun room, human swapped to P-body: a pedestal gun's portal burned in the lent team's colour (P-body's
// red portal with purple flames) - with the mod removed it does not. The orange pedestal gun opens portal 1, then
// portal 2 on the one wall panel there that takes it; checks the set, the teams, that the players' teams are back, and
// takes a screenshot in front of portal 2 (look at the flames: red only).
// Findings (2026-12-02): lending the GUN the other team -> purple flames; the portal's OnPlacedSuccessfully never fires
// for these shots; flipping the PLAYERS' teams for the shot -> red flames (the map fix now does that).
::FX <- { stage = 0, until = 0.0, cur = null, portal = null, shotT = 0.0 }
::FXW <- function(t, s) { FX.until = t + s; FX.stage++ }

// through the real ping handler (a normal ping fires the human colour's gun)
::FXShoot <- function(target, first) {
	SoloCalib.flip["orange"] <- !first
	SoloOnRadial(-1, format("signify look -1 0.00 %.2f %.2f %.2f 1.00 0.00 0.00", target.x, target.y, target.z))
}
::FXLook <- function(portal) {
	local n = portal.GetForwardVector(), c = portal.GetOrigin()
	local eye = c + n * 110
	local h = Solo.human
	h.SetOrigin(eye - (h.EyePosition() - h.GetOrigin())); h.SetVelocity(Vector(0, 0, 0))
	local a = SoloVecAng(c - eye)
	SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
}
::FXEnd <- function() { SoloServerCmd("volume 0.025"); SoloServerCmd("quit"); FX.stage = 100 }

::FXStep <- function(t) {
	if (!Solo.ready || t < FX.until) return
	if (FX.stage < 100 && Time() > 150) { SoloTest(false, "calib_gun_fx_watchdog", "stage " + FX.stage); FXEnd(); return }
	switch (FX.stage) {
	case 0:
		if (!SoloSettled() || !("SoloReadyT" in getroottable()) || Time() - ::SoloReadyT < 5.5) return
		SoloServerCmd("volume 0")
		SoloServerCmd("stopvideos")   // the calibration intro movie covers the screen (screenshots showed it)
		SoloCmd_Swap()
		FXW(t, 2.0); break
	case 1:
		SoloTest(Solo.human.GetTeam() == 2, "calib_gun_fx_swapped", "human team " + Solo.human.GetTeam())
		local f = SoloFindFloor(-10004, -4400, 80, -40)
		Solo.human.SetOrigin((f ? f : Vector(-10004, -4400, 0)) + Vector(0, 0, 4)); Solo.bot.SetOrigin((f ? f : Vector(-10004, -4400, 0)) + Vector(0, 40, 4))
		Solo.human.SetVelocity(Vector(0, 0, 0)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		FXW(t, 1.0); break
	case 2:
		if (!SoloCalib.gunRoom) { if (t > FX.until + 40) { SoloTest(false, "calib_gun_fx_room", ""); FX.stage = 30 }; return }
		FXW(t, 8.0); break
	case 3:   // portal 1 on the angled panel above the pedestal, so portal 2 opens linked as in play
		FXShoot(Vector(-10099.1, -3508.1, 305.0), true)
		FXW(t, 2.5); break
	case 4:
		local p1 = SoloPortalOf(Solo.human, 0)
		SoloTest(p1 != null && SoloPortalOpen(p1), "calib_gun_fx_portal1", p1 ? SoloVecStr(p1.GetOrigin()) : "none")
		FX.cur = Vector(-10104.0, -3876.3, 73.6); FX.shotT = t
		FXShoot(FX.cur, false)
		FXW(t, 2.5); break
	case 5:
		local p = SoloPortalOf(Solo.human, 1)
		local ok = p != null && SoloPortalOpen(p) && SoloPortal.info[p].placedAt >= FX.shotT && (p.GetOrigin() - FX.cur).Length() < 60
		SoloTest(ok, "calib_gun_fx_portal2_in_humans_set", p ? SoloVecStr(p.GetOrigin()) + " group " + SoloPortal.info[p].group : "none")
		SoloTest(Solo.human.GetTeam() == 2 && Solo.bot.GetTeam() == 3 && !::SoloTeamsFlipped, "calib_gun_fx_teams_back",
			"human " + Solo.human.GetTeam() + " bot " + Solo.bot.GetTeam() + " flipped " + ::SoloTeamsFlipped)
		if (!ok) { FX.stage = 30; return }
		FX.portal = p
		SoloTest(p.GetTeam() == 2, "calib_gun_fx_portal2_team", "team " + p.GetTeam())
		FXLook(p)
		FXW(t, 1.0); break
	case 6:
		SoloServerCmd("cmd1 solo_clientportal " + SoloEntIndex(FX.portal))
		SoloServerCmd("jpeg fx_portal2 90")
		FX.stage = 30; FX.until = t + 1.0; break
	case 30: FXEnd(); break
	}
}
Solo.tickFns.append(FXStep)

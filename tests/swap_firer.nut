// mp_coop_doors: the human (Atlas) fires a portal for real, then a character swap. The plugin must rewrite the portal's
// firer (solo_setfirer) so the colour follows the new owner without a re-fire. Screenshots before / after.
::SF <- { stage = 0, until = 0.0, spot = null, refired = 0 }
::SFW <- function(t, s) { SF.until = t + s; SF.stage++ }
if (!("SoloLogOrigSF" in getroottable())) ::SoloLogOrigSF <- SoloLog
::SoloLog <- function(m) { if (m.find("re-fired") == 0) SF.refired++; SoloLogOrigSF(m) }
::SFAim <- function(pos) { local a = SoloVecAng(pos - Solo.human.EyePosition()); SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1])) }
::SFStep <- function(t) {
	if ((SF.stage == 0 && !SoloSettled()) || t < SF.until || SF.stage >= 100) return
	if (Time() > 120) { SoloTest(false, "swap_firer_watchdog", "stage " + SF.stage); SoloServerCmd("quit"); SF.stage = 100; return }
	switch (SF.stage) {
	case 0:   // test start: the guns may not be upgraded yet
		SoloServerCmd("ss_force_primary_fullscreen 0")
		foreach (pl in [Solo.human, Solo.bot]) { local g = SoloGunOf(pl); if (g != null) { g.__KeyValueFromString("CanFirePortal1", "1"); g.__KeyValueFromString("CanFirePortal2", "1") } }
		SF.di <- 0
		SFW(t, 0.3); break
	case 1:   // in front of a portal placement helper (a portalable spot), then a real shot (+attack)
		local p = SoloPortalOf(Solo.human, 0)
		if (p != null && SoloPortal.info[p].open) { SF.stage = 2; break }
		local hs = []
		local h = null
		while ((h = Entities.FindByClassname(h, "info_placement_helper")) != null) hs.append(h)
		if (SF.di >= hs.len() || SF.di >= 8) { SF.stage = 2; break }
		h = hs[SF.di++]
		local n = h.GetForwardVector(), o = h.GetOrigin()
		local eye = o + n * 120 + Vector(0, 0, n.z > 0.7 ? 0 : 0)
		if (n.z > 0.7) eye = o + Vector(60, 0, 100)
		local f = SoloFindFloor(eye.x, eye.y, eye.z + 40, eye.z - 200)
		if (f == null) return
		Solo.human.SetOrigin(f); Solo.human.SetVelocity(Vector(0, 0, 0))
		SoloLog("SF helper " + SF.di + " at " + SoloVecStr(o) + " n " + SoloVecStr(n))
		SoloLater(0.2, function() : (o) { SFAim(o) })
		SoloLater(0.45, function() { SoloServerCmd("+attack") })
		SoloLater(0.55, function() { SoloServerCmd("-attack") })
		SF.until = t + 1.2; break
	case 2:
		local p = SoloPortalOf(Solo.human, 0)
		SoloTest(p != null && SoloPortal.info[p].open, "swap_firer_portal_placed", p ? SoloVecStr(p.GetOrigin()) : "none")
		if (p == null) { SoloServerCmd("quit"); SF.stage = 100; return }
		SF.spot = p.GetOrigin()
		SoloServerCmd("jpeg swap_firer_before 80"); SFW(t, 0.5); break
	case 3: SF.refired = 0; SoloSwap(); SFW(t, 1.5); break
	case 4:
		local p = SoloPortalOf(Solo.bot, 0)   // Atlas's set now belongs to the bot entity
		SoloTest(::SoloSetFirerOK == true, "swap_firer_plugin_ok", "SoloSetFirerOK " + ::SoloSetFirerOK)
		SoloTest(SF.refired == 0, "swap_firer_no_refire", "re-fired " + SF.refired)
		SoloTest(p != null && SoloPortal.info[p].open && SoloPortal.info[p].firer == Solo.bot && (p.GetOrigin() - SF.spot).Length() < 8,
			"swap_firer_owner", p ? "firer " + SoloPortal.info[p].firer + " at " + SoloVecStr(p.GetOrigin()) : "none")
		SFAim(SF.spot); SFW(t, 0.5); break
	case 5: SoloServerCmd("jpeg swap_firer_after 80"); SFW(t, 0.5); break
	case 6: SoloSwap(); SFW(t, 1.5); break
	case 7:
		SoloTest(SF.refired == 0, "swap_firer_back_no_refire", "re-fired " + SF.refired)
		SFAim(SF.spot); SFW(t, 0.5); break
	case 8: SoloServerCmd("jpeg swap_firer_back 80"); SoloServerCmdDelayed("quit", 0.6); SF.stage = 100; break
	}
}
Solo.tickFns.append(SFStep)

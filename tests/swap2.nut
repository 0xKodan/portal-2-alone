// Regression for "swap turns the human's blue portal orange":
// human fires a real shot (+attack) -> blue portal; bot has none. Swap. The blue portal must stay where it
// was and still be blue, i.e. now belong to the bot's gun (the bot plays Atlas after the swap).
::S <- { stage = 0, until = 0.0, helpers = [], spot = null, gunH = null, gunB = null }
::SW <- function(t, s) { S.until = t + s; S.stage++ }
::SAim <- function(pos) { local a = SoloVecAng(pos - Solo.human.EyePosition()); SoloServerCmd(format("cmd1 setang %.2f %.2f 0", a[0], a[1])) }
::SStep <- function(t) {
	if (!SoloSettled() || t < S.until) return
	if (S.stage < 100 && Time() > 150) { SoloTest(false, "swap2_watchdog", "stage " + S.stage); SoloServerCmd("quit"); S.stage = 100; return }
	switch (S.stage) {
	case 0:
		local h = null
		while ((h = Entities.FindByClassname(h, "info_placement_helper")) != null) S.helpers.append(h.GetOrigin())
		Solo.human.SetOrigin(Vector(-10241, -705, 0)); Solo.bot.SetOrigin(Vector(-10120, -705, 0))
		S.gunH = Solo.human; S.gunB = Solo.bot
		SW(t, 0.6); break
	case 1: SAim(S.helpers[1]); SW(t, 0.3); break
	case 2: SoloServerCmd("+attack"); SW(t, 0.1); break
	case 3: SoloServerCmd("-attack"); SW(t, 1.0); break
	case 4:
		local p = SoloPortalOf(S.gunH, 0)
		SoloTest(p != null && SoloPortal.info[p].open, "swap2_human_portal_tracked", p ? SoloVecStr(p.GetOrigin()) : "none")
		SoloTest(SoloUntrackedOpenPortals().len() == 0, "swap2_no_untracked", "")
		if (p == null) { S.stage = 20; break }
		S.spot = p.GetOrigin()
		SoloServerCmd("ss_force_primary_fullscreen 0"); SW(t, 0.6); break
	case 5: SoloServerCmd("jpeg swap2_before 70"); SW(t, 0.4); break
	case 6: SoloCmd_Swap(); SW(t, 1.2); break
	case 7:
		local pb = SoloPortalOf(S.gunB, 0), ph = SoloPortalOf(S.gunH, 0)
		local bOk = pb != null && SoloPortal.info[pb].open && (pb.GetOrigin() - S.spot).Length() < 48
		local hOk = ph == null || !SoloPortal.info[ph].open
		SoloTest(bOk && hOk, "swap2_blue_stays_blue", "bot#0 " + (pb ? SoloVecStr(pb.GetOrigin()) + " open=" + SoloPortal.info[pb].open : "none")
			+ " human#0 " + (ph ? SoloVecStr(ph.GetOrigin()) + " open=" + SoloPortal.info[ph].open : "none"))
		SoloTest(pb != null && SoloPortal.info[pb].firer == Solo.bot, "swap2_refired_by_new_owner", pb ? "firer " + SoloPortal.info[pb].firer : "none")
		SoloServerCmd("jpeg swap2_after 70"); SW(t, 0.4); break
	case 8: SoloCmd_Swap(); SW(t, 1.2); break
	case 9:
		local ph = SoloPortalOf(S.gunH, 0)
		SoloTest(ph != null && SoloPortal.info[ph].open && (ph.GetOrigin() - S.spot).Length() < 48, "swap2_back_human_owns_blue", ph ? SoloVecStr(ph.GetOrigin()) : "none")
		SoloServerCmd("jpeg swap2_back 70"); SW(t, 0.4); break
	case 20: SoloServerCmd("ss_force_primary_fullscreen 0"); SW(t, 0.3); break
	case 21: SoloServerCmd("quit"); S.stage = 100; break
	default: if (S.stage < 100) S.stage++
	}
}
Solo.tickFns.append(SStep)

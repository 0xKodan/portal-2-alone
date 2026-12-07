// M1 integration test on mp_coop_doors: move ping, portal ping (legit + assist), human shot tracking,
// swap and swap back. Simulates the human's aim with cmd1 setang, then sends the bot the same move / portal orders a ping
// gives.
// The two portalable panels here (info_placement_helper 0/1) are only ~64u apart, so one gun can hold
// only one portal on them at a time.

::T <- { stage = 0, until = 0.0, helpers = [], gunBot = null, gunHuman = null, spots = [] }
::TW <- function(t, s) { T.until = t + s; T.stage++ }
::TSC <- function(c) { SoloServerCmd(c) }
::TAimHuman <- function(pos) {
	local a = SoloVecAng(pos - Solo.human.EyePosition())
	TSC(format("cmd1 setang %.2f %.2f 0", a[0], a[1]))
}
::TMove <- function() {
	local p = SoloPingResolve(); if (p == null) return
	SoloBot.lookAfterMove = null
	SoloBotCommandMovePing(p, p.pos)
}
::TFire <- function(idx) {
	local p = SoloPingResolve(); if (p == null) return
	SoloBotFire(idx, p)
}
::TNear <- function(gun, idx, pos) {
	local p = SoloPortalOf(gun, idx)
	return p != null && SoloPortal.info[p].open && (p.GetOrigin() - pos).Length() < 48
}
::TPortalStr <- function(gun, idx) {
	local p = SoloPortalOf(gun, idx)
	return p == null ? "none" : p + "@" + SoloVecStr(p.GetOrigin()) + " open=" + SoloPortal.info[p].open
}

::TStep <- function(t) {
	if (!SoloSettled() || t < T.until) return
	if (T.stage < 100 && Time() > 150) { SoloLog("test watchdog: quitting"); TSC("quit"); T.stage = 100; return }
	try { TStepInner(t) } catch (e) { SoloTest(false, "m1_stage_" + T.stage, "exception: " + e); TSC("quit"); T.stage = 100 }
}
::TStepInner <- function(t) {
	switch (T.stage) {
	case 0:
		local h = null
		while ((h = Entities.FindByClassname(h, "info_placement_helper")) != null) T.helpers.append(h.GetOrigin())
		Solo.human.SetOrigin(Vector(-10241, -705, 0)); Solo.bot.SetOrigin(Vector(-10305, -705, 0))
		T.gunBot = Solo.bot; T.gunHuman = Solo.human
		TW(t, 0.6); break

	// move ping
	case 1: TAimHuman(Vector(-10170, -650, 0)); TW(t, 0.3); break
	case 2: TMove(); TW(t, 0.2); break
	case 3:
		if (SoloBot.move != null && t < T.until + 6) return
		local d = SoloFlat(Solo.bot.GetOrigin() - Vector(-10170, -650, 0)).Length()
		SoloTest(d < 24, "m1_move_ping", "dist " + d)
		TW(t, 0.3); break

	// legit portal #0 -> helper 0
	case 4: TAimHuman(T.helpers[0]); TW(t, 0.3); break
	case 5: TFire(0); TW(t, 1.0); break
	case 6: SoloTest(TNear(T.gunBot, 0, T.helpers[0]), "m1_portal_legit", TPortalStr(T.gunBot, 0)); TW(t, 0.2); break

	// assist portal #0 -> helper 1 (moves it; shot from the human's view)
	case 7: SoloCmd_Assist(); TAimHuman(T.helpers[1]); TW(t, 0.3); break
	case 8: TFire(0); TW(t, 1.2); break
	case 9:
		SoloTest(TNear(T.gunBot, 0, T.helpers[1]), "m1_portal_assist", TPortalStr(T.gunBot, 0))
		SoloTest((Solo.bot.GetOrigin() - Vector(-10183, -653, 0)).Length() < 24, "m1_assist_bot_returned", SoloVecStr(Solo.bot.GetOrigin()))
		SoloCmd_Assist(); TW(t, 0.2); break

	// legit portal #0 back to helper 0, then the HUMAN fires a real shot (+attack) at helper 1
	case 10: TAimHuman(T.helpers[0]); TW(t, 0.3); break
	case 11: TFire(0); TW(t, 1.0); break
	case 12: TAimHuman(T.helpers[1]); TW(t, 0.3); break
	case 13: TSC("+attack"); TW(t, 0.1); break
	case 14: TSC("-attack"); TW(t, 1.0); break
	case 15:
		SoloTest(TNear(T.gunBot, 0, T.helpers[0]), "m1_portal_legit_again", TPortalStr(T.gunBot, 0))
		SoloTest(TNear(T.gunHuman, 0, T.helpers[1]), "m1_human_shot_tracked", TPortalStr(T.gunHuman, 0))
		local pb = SoloPortalOf(T.gunBot, 0), ph = SoloPortalOf(T.gunHuman, 0)
		if (pb == null || ph == null) { SoloLog("missing portals - skipping swap tests"); T.stage = 30; break }
		T.spots = [pb.GetOrigin(), ph.GetOrigin()]   // [orange spot, blue spot]
		TSC("ss_force_primary_fullscreen 0"); TW(t, 0.8); break
	case 16: TSC("jpeg m1_before_swap 70"); TW(t, 0.4); break

	// swap: human becomes P-body; orange stays at spot 0 (now owned by the human's gun), blue at spot 1
	case 17: SoloCmd_Swap(); TW(t, 1.0); break
	case 18:
		local h = Solo.human
		SoloTest(h.GetTeam() == 2 && h.GetModelName().find("eggbot") != null, "m1_swap_identity", "team " + h.GetTeam())
		SoloTest(TNear(T.gunHuman, 0, T.spots[0]) && TNear(T.gunBot, 0, T.spots[1]), "m1_swap_portals",
			"human#0 " + TPortalStr(T.gunHuman, 0) + " bot#0 " + TPortalStr(T.gunBot, 0))
		TSC("jpeg m1_after_swap 70"); TW(t, 0.4); break
	case 19: SoloCmd_Swap(); TW(t, 1.0); break
	case 20:
		local h = Solo.human
		SoloTest(h.GetTeam() == 3 && h.GetModelName().find("ballbot") != null, "m1_swap_back_identity", "")
		SoloTest(TNear(T.gunBot, 0, T.spots[0]) && TNear(T.gunHuman, 0, T.spots[1]), "m1_swap_back_portals",
			"human#0 " + TPortalStr(T.gunHuman, 0) + " bot#0 " + TPortalStr(T.gunBot, 0))
		SoloCmd_Report()
		TSC("jpeg m1_after_swap_back 70"); TW(t, 0.4); break

	case 30: SoloCmd_Stop(); TSC("ss_force_primary_fullscreen 0"); TW(t, 0.5); break
	case 31: TSC("quit"); T.stage = 100; break
	default: if (T.stage < 100) T.stage++
	}
}
Solo.tickFns.append(TStep)
SoloLog("m1 test armed")

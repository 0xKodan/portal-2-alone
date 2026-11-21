// mp_coop_start gun pedestal room: portal-place ping -> the bot colour's pedestal gun fires there, normal ping ->
// the human colour's gun, and swapping is blocked meanwhile. Runs the real sequence: both players are put into the
// room (trigger_once at -10004 -4400 32), the pedestals come up 17 s later. The bot's gun is marked taken before the
// normal ping (the bot may pick its gun up first).
::G <- { stage = 0, until = 0.0, dirs = null, di = 0, cur = null, color = "", cmd = "", hit = {} }
::GW <- function(t, s) { G.until = t + s; G.stage++ }
::GSig <- function(cmd, pos) {
	SoloOnRadial(-1, format("signify %s -1 0.00 %.2f %.2f %.2f 1.00 0.00 0.00", cmd, pos.x, pos.y, pos.z))
}
::GPortalNear <- function(p) {
	local e = null
	while ((e = Entities.FindByClassname(e, "prop_portal")) != null) if ((e.GetOrigin() - p).Length() < 128) return e
	return null
}
::GDirs <- [Vector(0, 1, 0), Vector(0, -1, 0), Vector(1, 0, 0), Vector(-1, 0, 0), Vector(0.7, 0.7, 0), Vector(-0.7, 0.7, 0),
	Vector(0.7, -0.7, 0), Vector(-0.7, -0.7, 0), Vector(0, 0.7, 0.7), Vector(0, -0.7, 0.7)]
// next wall point for the gun of G.color, or null when out of directions
::GNext <- function() {
	local gun = Entities.FindByName(null, "portalgun_" + G.color)
	if (gun == null) return null
	local o = gun.GetOrigin()
	while (G.di < GDirs.len()) {
		local d = GDirs[G.di++]
		local tr = SoloTrace(o, o + d * 700, gun)
		if (tr.hit && (tr.pos - o).Length() > 96) return tr.pos
	}
	return null
}
::GStep <- function(t) {
	if (!Solo.ready || t < G.until) return
	if (G.stage < 100 && Time() > 150) { SoloTest(false, "calib_gun_watchdog", "stage " + G.stage); SoloServerCmd("quit"); G.stage = 100; return }
	switch (G.stage) {
	case 0:
		if (!SoloSettled()) return
		local f = SoloFindFloor(-10004, -4400, 80, -40)
		SoloLog("gun room entry floor " + (f ? SoloVecStr(f) : "none"))
		Solo.human.SetOrigin((f ? f : Vector(-10004, -4400, 0)) + Vector(0, 0, 4)); Solo.bot.SetOrigin((f ? f : Vector(-10004, -4400, 0)) + Vector(0, 40, 4))
		Solo.human.SetVelocity(Vector(0, 0, 0)); Solo.bot.SetVelocity(Vector(0, 0, 0))
		GW(t, 1.0); break
	case 1:
		if (!SoloCalib.gunRoom) { if (t > G.until + 30) { SoloTest(false, "calib_gun_room_starts", ""); G.stage = 30 }; return }
		SoloTest(true, "calib_gun_room_starts", "")
		local mine = SoloPlayerColor(Solo.human)
		G.color = mine == "blue" ? "orange" : "blue"; G.cmd = "portal_place_wall"; G.di = 0
		GW(t, 2.0); break
	case 2:   // fire at successive walls until a portal appears
		if (G.cur != null && GPortalNear(G.cur) != null) {
			G.hit[G.cmd] <- G.cur
			// portal pings must alternate the gun's two portals (user report: "only the same colour")
			if (G.cmd != "look" && !("p1" in G)) { G.p1 <- GPortalNear(G.cur); G.cur = null; break }
			if (G.cmd != "look") {
				local p2 = GPortalNear(G.cur)
				SoloTest(p2 != G.p1, "calib_gun_portal_pings_alternate", "first " + G.p1 + " second " + p2)
			}
			SoloTest(true, G.cmd == "look" ? "calib_gun_normal_ping_fires_own_gun" : "calib_gun_portal_ping_fires_bot_gun", G.color + " gun -> " + SoloVecStr(G.cur))
			if (G.cmd == "look") { G.stage = 3; break }
			// tutorial: a portal is open in the bot's room -> "portal enter" hint; the bot goes through one -> "walk" hint
			if (!("tut" in G)) {
				G.tut <- 1
				SoloTest(SoloCalib.shown == "enter_ping", "calib_gun_tut_enter", "shown '" + SoloCalib.shown + "' step " + SoloCalib.gunStep)
				Solo.bot.SetOrigin(Solo.bot.GetOrigin() + Vector(0, 200, 0))   // (as if through a portal)
				G.until = t + 1.0; break
			}
			SoloTest(SoloCalib.shown == "walk_ping", "calib_gun_tut_walk", "shown '" + SoloCalib.shown + "' step " + SoloCalib.gunStep)
			SoloCalibGunTaken(G.color)   // the bot takes its gun first: the human's gun must still fire on a normal ping
			G.color = SoloPlayerColor(Solo.human); G.cmd = "look"; G.di = 0; G.cur = null
			break
		}
		G.cur = GNext()
		if (G.cur == null) {
			SoloTest(false, G.cmd == "look" ? "calib_gun_normal_ping_fires_own_gun" : "calib_gun_portal_ping_fires_bot_gun", "no portal from the " + G.color + " gun")
			G.stage = 3; break
		}
		GSig(G.cmd, G.cur)
		G.until = t + 2.0; break
	case 3:
		SoloServerCmd("screenshot")
		SoloCmd_Swap()
		SoloTest(::SoloSwapBlock != null && !::SoloSwapped && SoloCalib.gunRoom, "calib_gun_swap_blocked", "hint " + SoloCalib.shown)
		G.stage = 30; break
	case 30: SoloServerCmd("quit"); G.stage = 100; break
	}
}
Solo.tickFns.append(GStep)

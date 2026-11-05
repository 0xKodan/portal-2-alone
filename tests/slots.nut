// Regression: radial "portal_place" must use the bot's slots 0, 1, then the older one (0), and every placed
// portal must be tracked. Uses three info_placement_helpers far apart (known portalable spots); the bot is
// moved in front of each one before the ping. Run on mp_coop_laser_2.
::L <- { stage = 0, until = 0.0, spots = [], k = 0, placed = [] }
::LW <- function(t, s) { L.until = t + s; L.stage++ }
::LStep <- function(t) {
	if (!SoloSettled() || t < L.until) return
	if (L.stage < 100 && Time() > 160) { SoloTest(false, "slots_watchdog", "placed " + L.placed.len()); SoloServerCmd("quit"); L.stage = 100; return }
	switch (L.stage) {
	case 0:
		local h = null
		while ((h = Entities.FindByClassname(h, "info_placement_helper")) != null) {
			local o = h.GetOrigin(), ok = true
			foreach (s in L.spots) if ((s.pos - o).Length() < 160) ok = false
			if (ok) L.spots.append({ pos = o, n = h.GetForwardVector() })
		}
		SoloLog("helper spots: " + L.spots.len())
		if (L.spots.len() < 2) { SoloTest(false, "slots_setup", "not enough helpers"); L.stage = 10; break }
		while (L.spots.len() < 5) L.spots.append(L.spots[0])
		L.stage = 1; break
	case 1:
		if (L.placed.len() >= 3 || L.k >= L.spots.len()) { L.stage = 10; break }
		local s = L.spots[L.k]
		// stand on the side of the helper that can see it (helper forward is not always the open side)
		local f = null
		foreach (sign in [1.0, -1.0]) {
			local stand = s.pos + s.n * (140 * sign)
			local c = SoloFindFloor(stand.x, stand.y, stand.z + 64, stand.z - 600)
			if (c == null) continue
			if (!SoloTrace(c + Vector(0, 0, 64), s.pos, Solo.bot).hit || (SoloTrace(c + Vector(0, 0, 64), s.pos, Solo.bot).pos - s.pos).Length() < 8) {
				f = c; s.n = s.n * sign; break
			}
		}
		if (f == null) { SoloLog("spot " + L.k + " not visible from either side - skipping"); L.k++; break }
		Solo.bot.SetOrigin(f); Solo.bot.SetVelocity(Vector(0, 0, 0))
		local stand = f
		SoloLog("spot " + L.k + " helper " + SoloVecStr(s.pos) + " n " + SoloVecStr(s.n) + " bot at " + SoloVecStr(stand))
		LW(t, 0.4); break
	case 2:
		local s = L.spots[L.k]
		L.expect <- SoloPickPortalSlot()
		SoloRadialDispatch({ cmd = "portal_place_wall", ent = -1, value = 0.0, pos = s.pos, normal = s.n })
		LW(t, 1.0); break
	case 3:
		local p = SoloPortalOf(Solo.bot, L.expect)
		local ok = SoloPortalOpen(p) && SoloPortal.info[p].placedAt > t - 1.5
		SoloLog("spot " + L.k + " slot " + L.expect + " ok=" + ok + (p ? " " + SoloVecStr(p.GetOrigin()) : ""))
		if (ok) L.placed.append(L.expect)
		L.k++; L.stage = 1; break
	case 10:
		local seq = ""; foreach (s in L.placed) seq += s
		SoloTest(seq == "010", "slots_alternate", "sequence " + seq)
		SoloTest(SoloUntrackedOpenPortals().len() == 0, "slots_all_tracked", "untracked " + SoloUntrackedOpenPortals().len())
		SoloServerCmd("quit"); L.stage = 100; break
	}
}
Solo.tickFns.append(LStep)

// Character switch by identity swap. The human keeps controlling the slot-1 entity; we swap position /
// view / velocity / team / model / name / portal-gun linkage between the two entities.
//
// Portals are NEVER moved: each portal entity has a fixed group, and swapping the guns' linkage already
// hands each group to the right player (human-as-P-body controls group 2, bot-as-Atlas group 1).
// Only the colour is wrong afterwards, because a portal shows the CURRENT team of the player who fired
// it (m_hFiredByPlayer) and both players just changed team. Fix: the player who now owns the group
// re-fires each open portal onto its own spot (moved in front of it for ~3 ticks). The human's screen
// is faded briefly so the camera jumps are not visible.

::SoloSwapped <- false
// colour fix by portal_place (true) or by re-firing each portal from in front of it (false). portal_place keeps the
// portal in its set but does not make the issuing player its firer: the colour (the firer's team) stayed wrong (user
// 2026-11-20: a P-body portal showed Atlas colours). So re-firing stays the default.
if (!("SoloSwapPlace" in getroottable())) ::SoloSwapPlace <- false
::SoloRefire <- { jobs = [], cur = null, until = 0.0 }

::SoloFade <- function(secs) {
	local e = Entities.FindByName(null, "solo_fade")
	if (e == null) {
		e = Entities.CreateByClassname("env_fade")
		e.__KeyValueFromString("targetname", "solo_fade")
		e.__KeyValueFromString("rendercolor", "0 0 0")
		e.__KeyValueFromString("renderamt", "255")
		e.__KeyValueFromString("spawnflags", "1")      // fade FROM black: starts black, clears over `duration`
	}
	e.__KeyValueFromString("duration", secs.tostring())
	e.__KeyValueFromString("holdtime", "0.15")
	EntFireByHandle(e, "Fade", "", 0, null, null)
}

::SoloSwap <- function() {
	if (SoloRefire.cur != null || SoloRefire.jobs.len() > 0) { SoloHud("스위치 처리 중...", 0.8); return }
	local a = Solo.human, b = Solo.bot
	local cubes = SoloSwapCubesBefore()
	SoloBotStop()
	::SoloFunnelHang.ordered = false   // (the bot takes the human's place: whatever beam holds it there, it was not ordered)
	local blind = SoloUntrackedOpenPortals()
	if (blind.len() > 0) SoloLog("swap WARNING: " + blind.len() + " untracked open portals - their colour will not be fixed")

	// --- bodies
	local ea = SoloEyeAngles("human"), eb = SoloEyeAngles("bot")
	local oa = a.GetOrigin(), ob = b.GetOrigin(), va = a.GetVelocity(), vb = b.GetVelocity()
	local ta = a.GetTeam(), tb = b.GetTeam(), ma = a.GetModelName(), mb = b.GetModelName(), na = a.GetName(), nb = b.GetName()
	a.SetOrigin(ob); b.SetOrigin(oa)
	a.SetVelocity(vb); b.SetVelocity(va)
	SoloServerCmd(format("cmd1 setang %.2f %.2f 0", eb.x, eb.y))
	SoloServerCmd(format("cmd2 setang %.2f %.2f 0", ea.x, ea.y))
	SoloLook.want = null   // the bot's smooth walk turn (drive.nut) would turn the new view away
	a.SetTeam(tb); b.SetTeam(ta)
	a.SetModel(mb); b.SetModel(ma)
	a.__KeyValueFromString("targetname", nb); b.__KeyValueFromString("targetname", na)

	// --- a portal gun belongs to the CHARACTER: when only one of them has picked one up yet (calibration), it must
	// move with that character to the other entity, or after the swap the gunless character ends up holding it
	SoloSwapGuns(a, b)
	// the gun keeps the team it got when picked up, and a shot stamps the portal with the GUN's team (the outline's
	// colour): move it with the player's
	foreach (pl in [a, b]) { local g = SoloGunOf(pl); if (g != null) g.SetTeam(pl.GetTeam()) }
	// ...which also re-stamps the portals that gun made (they now belong to the other character): set each back to
	// its owner's team, now and once the linkage changes have landed
	local mendTeams = function() { foreach (p, k in SoloPortal.info) if (p.IsValid()) SoloEnsureTeam(p) }
	SoloSysLater(0.0, mendTeams)
	SoloSysLater(0.6, mendTeams)

	// --- guns: each now controls the group of its new identity
	SoloGunGroup.clear()   // linkages go back to the colours below
	SoloServerCmd("cmd1 change_portalgun_linkage_id " + SoloLinkageOf(a))
	SoloServerCmd("cmd2 change_portalgun_linkage_id " + SoloLinkageOf(b))

	// --- colour fix jobs: human's re-fires first (hidden by the fade), then the bot's
	local human = [], bot = []
	// closed (fizzled) portals too get their firer handed over - with the plugin only, nothing to re-fire. Left with the
	// old firer, the next time the new owner shot that portal entity the game kept the old firer (it sets it only when
	// the entity is made): the human's new portals then belonged to the bot - fizzled when the BOT crossed a fizzler,
	// and drawn with the bot's colour in the outline seen through walls (mp_coop_tbeam_polarity3)
	if (::SoloSetFirerOK != false && !::SoloSwapPlace) {
		foreach (p, k in SoloPortal.info) {
			if (k.open || !p.IsValid()) continue
			local owner = SoloPlayerOfGroup(k.group), f = k.firer
			if (owner == null || f == owner || f == null || !f.IsValid() || (f != Solo.human && f != Solo.bot)) continue
			SoloSetFirerWait[SoloEntIndex(p)] <- { portal = p, idx = k.idx, shooter = owner, pos = p.GetOrigin(), normal = p.GetForwardVector(), closed = true }
			SoloServerCmd(format("cmd1 solo_setfirer %d %d %d", SoloEntIndex(p), SoloEntIndex(owner), SoloEntIndex(f)))
		}
	}
	foreach (p, k in SoloPortal.info) {
		if (!k.open || !p.IsValid()) continue
		local owner = SoloPlayerOfGroup(k.group)
		if (k.firer == owner) continue
		local job = { portal = p, idx = k.idx, shooter = owner, pos = p.GetOrigin(), normal = p.GetForwardVector() }
		if (owner == a) human.append(job); else bot.append(job)
	}
	SoloRefire.jobs = human
	foreach (j in bot) SoloRefire.jobs.append(j)
	// re-place them with portal_place, issued as the new owner (cmd1/cmd2) so it counts as that player's shot: no
	// camera jumps, no fade, and it names the portal's group itself (no waiting for the linkage change to land)
	if (::SoloSwapPlace) {
		foreach (j in SoloRefire.jobs) {
			local k = SoloPortal.info[j.portal], a = j.portal.GetAngles(), o = j.pos
			SoloServerCmd(format("%s portal_place %d %d %.2f %.2f %.2f %.3f %.3f %.3f", j.shooter == Solo.human ? "cmd1" : "cmd2",
				k.group, j.idx, o.x, o.y, o.z, a.x, a.y, a.z))
			k.firer = j.shooter
		}
		SoloLog("swap: re-placed " + SoloRefire.jobs.len() + " portal(s) with portal_place")
		SoloRefire.jobs = []
		human = []
	}
	// best: have the plugin rewrite each portal's firer (solo_setfirer) - the colour follows at once, nothing moves.
	// Portals whose firer is unknown, or when the plugin reports failure, fall back to the re-fire below.
	if (::SoloSetFirerOK != false && !::SoloSwapPlace) {
		local keep = []
		foreach (j in SoloRefire.jobs) {
			local k = SoloPortal.info[j.portal], f = k.firer
			if (f != null && f.IsValid() && (f == Solo.human || f == Solo.bot) && f != j.shooter) {
				SoloSetFirerWait[SoloEntIndex(j.portal)] <- j
				SoloServerCmd(format("cmd1 solo_setfirer %d %d %d", SoloEntIndex(j.portal), SoloEntIndex(j.shooter), SoloEntIndex(f)))
			} else keep.append(j)
		}
		SoloRefire.jobs = keep
		human = []
		foreach (j in keep) if (j.shooter == a) human.append(j)
	}
	// let the linkage commands land first: they travel server console -> cmd1/cmd2 -> client -> server, and 0.1 s was
	// too short - the re-fires then moved the OTHER character's portals (Atlas's pair vanished after a swap)
	SoloRefire.until = Time() + 0.4
	if (human.len() > 0) SoloFade(0.8)

	::SoloSwapped = !::SoloSwapped
	SoloEyesRetarget()
	SoloSwapCubesAfter(cubes, eb, ea)
	SoloHud(::SoloSwapped ? "P-body 조종 중" : "Atlas 조종 중", 1.2)
	SoloLog("swap -> human team " + a.GetTeam() + " model " + a.GetModelName() + ", colour re-fires: " + SoloRefire.jobs.len())
}

// plugin answer to solo_setfirer: ok -> the portal now belongs to its new owner; failed -> re-fire it after all
::SoloSetFirerOK <- null      // null untested, true worked, false failed (re-fire only from then on)
::SoloSetFirerWait <- {}
::SoloSetFirerDone <- function(idx, ok) {
	if (!(idx in SoloSetFirerWait)) return
	local j = SoloSetFirerWait[idx]
	delete SoloSetFirerWait[idx]
	if (ok) {
		::SoloSetFirerOK = true
		if (j.portal.IsValid() && j.portal in SoloPortal.info) SoloPortal.info[j.portal].firer = j.shooter
		SoloLog("swap: firer of " + j.portal + " set to " + j.shooter)
		return
	}
	if ("closed" in j) { SoloLog("swap: setting the firer of closed " + j.portal + " failed"); return }   // (nothing to re-fire)
	::SoloSetFirerOK = false
	SoloLog("swap: setting the firer of " + j.portal + " failed - re-firing it")
	SoloRefire.jobs.append(j)
	if (SoloRefire.until < Time() + 0.1) SoloRefire.until = Time() + 0.1
	if (j.shooter == Solo.human) SoloFade(0.8)
}

::SoloSwapGuns <- function(a, b) {
	local ga = SoloGunOf(a), gb = SoloGunOf(b)
	if ((ga == null) == (gb == null)) return
	local from = ga != null ? a : b, to = ga != null ? b : a
	local gun = ga != null ? ga : gb
	local slot = to == Solo.human ? "cmd1" : "cmd2"
	SoloLog("swap: portal gun moves with its character " + from + " -> " + to)
	gun.Destroy()
	SoloServerCmd(slot + " give weapon_portalgun")
	// a given gun may only fire the first portal: allow both (co-op guns are dual) once it exists
	SoloSysLater(0.2, function() : (to) {
		local g = SoloGunOf(to)
		if (g == null) { SoloLog("swap: gun give failed for " + to); return }
		g.__KeyValueFromString("CanFirePortal1", "1")
		g.__KeyValueFromString("CanFirePortal2", "1")
		// a given gun starts with its default linkage, not the one set during the swap: set it again
		SoloServerCmd((to == Solo.human ? "cmd1" : "cmd2") + " change_portalgun_linkage_id " + SoloLinkageOf(to))
		SoloLog("swap: gun given to " + to)
	})
}

::SoloRefireTick <- function(t) {
	local R = SoloRefire
	if (t < R.until) return
	if (R.cur == null) {
		if (R.jobs.len() == 0) return
		local j = R.jobs.remove(0)
		if (!j.portal.IsValid() || !SoloPortalOpen(j.portal)) return
		local s = j.shooter
		j.slot <- s == Solo.human ? "cmd1" : "cmd2"
		j.back <- { org = s.GetOrigin(), vel = s.GetVelocity(), ang = SoloEyeAngles(s == Solo.human ? "human" : "bot") }
		local eyeOff = s.EyePosition() - s.GetOrigin()
		local eye = j.pos + j.normal * 40
		s.SetOrigin(eye - eyeOff)
		s.SetVelocity(Vector(0, 0, 0))
		local ang = SoloVecAng(j.pos - eye)
		SoloServerCmd(format("%s setang %.3f %.3f 0", j.slot, ang[0], ang[1]))
		j.phase <- "aim"
		R.cur = j; R.until = t + 0.07
		return
	}
	local j = R.cur
	if (j.phase == "aim") {
		local gun = SoloGunOf(j.shooter)
		SoloPortalExpect(j.shooter, j.idx)
		if (gun != null) EntFireByHandle(gun, j.idx == 0 ? "FirePortal1" : "FirePortal2", "", 0, null, null)
		else SoloLog("swap: re-fire skipped - " + j.shooter + " has no gun")
		j.phase = "back"; R.until = t + 0.07
	} else {
		local s = j.shooter
		s.SetOrigin(j.back.org); s.SetVelocity(j.back.vel)
		SoloServerCmd(format("%s setang %.3f %.3f 0", j.slot, j.back.ang.x, j.back.ang.y))
		// a re-fire onto the very same spot may not change the transform (no "placed" event): record it here
		if (j.portal in SoloPortal.info) SoloPortal.info[j.portal].firer = s
		SoloLog("re-fired " + j.portal + " by " + s)
		R.cur = null; R.until = t + 0.03
	}
}
Solo.tickFns.append(SoloRefireTick)

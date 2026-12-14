// Follow ping: the ping menu's wait wedge outside stack mode (a wait means nothing there) is "follow" - the plugin sends
// it as that command and draws its own icon (solo_radial.cpp SignifyFunnelRadial, cmd_follow). The bot walks after the
// human until another order: any other ping (radial.nut SoloRadialDo) or the stop key (commands.nut SoloCmd_Stop).
// A look ping is not such an order: the bot turns to the spot (once it stands, when walking) and keeps following - only
// a look that aims a held reflection cube's laser ends it.
// A portal ping is not such an order either: the bot shoots (walking to a spot to shoot from, if it has to) and then goes on
// following - the follow plans nothing while a shot is under way (SoloFireShotBusy), then plans afresh.
// It also ends once the bot is in its exit lift (exitlift.nut): the human has their own tube; and when the level is
// over (badge.nut SoloBadgeDone), for an end that came another way.
// While it follows the same wedge is "stop following" (follow_stop, its icon crossed out: the plugin hears of the state
// from SoloFollowTick, solo_follow 1/0): the bot stops where it is.
// Each leg is an ordinary move order to the floor under the human (SoloBotCommandMove: doors, exit lifts and all),
// planned again as the human moves on; close enough, in plain sight, the bot stops short so it does not walk into them.
// The human in an excursion funnel: the bot gets into the same beam and rides along (SoloFollowRide).
// No way to the human: never the move order's walk to the closest spot - a wider search, planned again until there has
// been no way for SOLO_FOLLOW_GIVE_UP, then the follow ends (SoloFollowNoPath).
// The human halfway through a portal: nothing is planned until they come out (SoloFollowHumanInPortal).
::SOLO_FOLLOW_NEAR <- 96.0      // stop this close to the human (flat), in sight, on the same level
::SOLO_FOLLOW_REPLAN <- 120.0   // walking: plan again once the human is this far from the leg's goal
::SOLO_FOLLOW_IDLE <- 40.0      // standing (arrived or stopped short): again once the human moved this far
::SOLO_FOLLOW_GAP <- 1.0        // at least this long between two plans (each one is a path search)
::SOLO_FOLLOW_WIDE_NODES <- 9000   // no way found: one more search with this node limit (SoloPath.maxNodes 3000)
::SOLO_FOLLOW_BEAM_SLACK <- 40.0   // a human off any floor this far past a funnel's radius counts as riding it
::SOLO_FOLLOW_GIVE_UP <- 3.0    // no way to the human this long (from the first leg that found none): the follow ends

// airT: the last landing guess for a human in the air; air: the leg goes to such a guess; wide: the leg's wider search
// has run; waitLand: no way to the landing guess - nothing planned until the human is down; ride: the funnel segment
// the human rides that the bot set off for (SoloFollowRide); noWayT: when the first leg that found no way was planned
// (0: a way was found since); inPortal: the human was halfway through a portal at the last tick
::SoloFollow <- { on = false, goal = null, t = 0.0, airT = 0.0, air = false, wide = false, waitLand = false, ride = null,
	noWayT = 0.0, inPortal = false }

::SoloFollowStart <- function() {
	SoloBotStop()
	SoloUse.reach = null
	SoloFollow.on = true
	SoloFollow.goal = null
	SoloFollow.t = 0.0
	SoloFollow.ride = null
	SoloFollow.noWayT = 0.0
	SoloFollow.inPortal = false
	SoloLog("follow: on")
	SoloHud("봇: 따라가기", 1.0)
}
::SoloFollowCancel <- function(why) {
	if (!SoloFollow.on) return
	SoloFollow.on = false
	SoloFollow.goal = null
	SoloLog("follow: off (" + why + ")")
}

::SoloFollowPause <- function() {
	if (!SoloFollow.on) return
	SoloFollow.goal = null   // plan afresh once the shot is done
	SoloFollow.t = 0.0
	SoloLog("follow: waiting for a portal shot")
}

::SoloFollowStop <- function() {
	SoloFollowCancel("follow_stop ping")
	SoloBotStop()
	SoloUse.reach = null
	SoloHud("봇: 따라가기 그만", 1.0)
}

// A follow leg found no way to the human (bot.nut SoloBotGoToThen, after the closed-door check). Instead of walking to
// the closest spot: search once more with a bigger node limit; when that finds nothing either, plan again (the human
// may be about to come out somewhere the bot can get to) until there has been no way for SOLO_FOLLOW_GIVE_UP, then stop
// following and say so (mp_coop_lobby_3, report 38: planned to the human 25u down the floor portal, the one
// failed leg ended the follow - a second follow ping a moment later went straight through the portal after them).
// A leg to where a human in the air will land only waits for them to come down. True when handled.
::SoloFollowNoPath <- function(dest) {
	if (!SoloFollow.on || SoloFollow.goal == null || (dest - SoloFollow.goal).Length() > 1.0) return false
	if (SoloFollow.air) {
		SoloLog("follow: no way to where the human comes down - waiting for them to land")
		SoloFollow.goal = null
		SoloFollow.waitLand = true
		return true
	}
	// riding a beam that goes up past the human's floor: the bot is still below it, so there is no way off yet - the next
	// plan (SOLO_FOLLOW_GAP later) gets off once it is level (bot.nut SoloBotGoToThen). mp_coop_tbeam_end: the bot in
	// the vertical beam out of the floor portal, 70-95u below the ledge the human stood on - both searches ran while it
	// rose and the follow stopped with the bot hanging in the beam
	local inf = SoloFunnelInside(Solo.bot)
	if (inf != null && inf.seg.f.z > 0.7 && inf.seg.s.z + inf.seg.f.z * inf.seg.len > dest.z + 48 &&
		dest.z > Solo.bot.GetOrigin().z + 24) {
		SoloLog("follow: the beam carries the bot up to the human's floor - planning again once it is level")
		SoloFollow.goal = null
		SoloFollow.wide = false
		return true
	}
	if (!SoloFollow.wide) {
		SoloFollow.wide = true
		SoloLog("follow: no way to the human - searching wider (" + SOLO_FOLLOW_WIDE_NODES + " nodes)")
		::SoloPathMaxNodesNext = SOLO_FOLLOW_WIDE_NODES
		SoloBotGoToThen(dest, null, null)
		return true
	}
	local now = Time()
	if (SoloFollow.noWayT <= 0.0) SoloFollow.noWayT = SoloFollow.t > 0.0 ? SoloFollow.t : now
	if (now - SoloFollow.noWayT < SOLO_FOLLOW_GIVE_UP) {
		SoloLog("follow: no way to the human yet - planning again (" + format("%.1f", now - SoloFollow.noWayT) + "s of " + SOLO_FOLLOW_GIVE_UP + "s)")
		SoloFollow.goal = null
		SoloFollow.wide = false
		SoloFollow.t = now   // (SOLO_FOLLOW_GAP before the next plan)
		return true
	}
	SoloFollowCancel("no way to the human for " + format("%.1f", now - SoloFollow.noWayT) + "s")
	SoloBotStop()
	SoloUse.reach = null
	SoloBrief("follow_no_path")
	SoloHud("봇: 길이 없어 따라가기 멈춤", 1.5)
	return true
}

// The funnel the human rides: { chain, seg, along } or null. Held by the beam (SoloFunnelHolding), or - off any floor
// - just beside its axis: the follow used to wait for a rider to get off, and a human beside the beam was planned to
// as a point in the air with no way to it, so the follow ended (mp_coop_tbeam_end: jumped into the vertical beam out
// of the floor portal, 84u off its axis - the bot stopped, it came only for a funnel_ride ping).
::SoloFollowHumanFunnel <- function(h) {
	local inf = SoloFunnelInside(h)
	if (inf == null) inf = SoloFunnelHolding(h)
	if (inf != null) return inf
	local o = h.GetOrigin()
	if (SoloFindFloor(o.x, o.y, o.z + 8, o.z - 64) != null) return null
	local c = o + Vector(0, 0, 36)
	foreach (ch in SoloFunnelChains()) {
		local l = SoloFunnelLocate(ch, c)
		if (l == null) {
			// (SoloFunnelLocate stops at the radius: a looser look for a body at the beam's edge)
			foreach (i, sg in ch) {
				local a = SoloDot(c - sg.s, sg.f)
				if (a < -8 || a > sg.len + 8) continue
				if ((c - (sg.s + sg.f * a)).Length() < SOLO_FUNNEL_R + SOLO_FOLLOW_BEAM_SLACK) return { chain = ch, seg = sg, along = a }
			}
			continue
		}
		return { chain = ch, seg = ch[l.i], along = l.along }
	}
	return null
}

// The human rides a funnel: the bot gets into the same one (as a funnel_ride ping on that beam: radial.nut) - once per
// beam the human is in; already in that chain, it just rides along. Getting off is the ordinary follow once the human
// is out (bot.nut: a path that starts inside a funnel gets off where the goal is reachable).
::SoloFollowRide <- function(hf, t) {
	local b = Solo.bot
	local bi = SoloFunnelInside(b)
	if (bi == null) bi = SoloFunnelHolding(b)
	if (bi != null && bi.chain[0].ent == hf.chain[0].ent) { SoloFollow.ride = hf.seg.ent; SoloFollow.goal = null; return }
	// (set off for it already - also when that failed: until the human is out. Not when the script time limit killed
	// the tick mid-plan: nothing was ordered then, and the bot stood watching the human ride off - mp_coop_tbeam_end)
	if (SoloFollow.ride == hf.seg.ent && !SoloFollowRideCut) return
	if (t - SoloFollow.t < SOLO_FOLLOW_GAP || SoloPath.search != null) return
	SoloFollow.ride = hf.seg.ent
	SoloFollow.goal = null
	SoloFollow.t = t
	SoloLog(SoloFollowRideCut ? "follow: getting into the human's funnel again (the last plan was cut off)" : "follow: the human rides a funnel - getting into it too")
	::SoloFollowRideCut = true   // (cleared below: still set next tick if this one is cut off)
	::SoloPingFunnelSeg = hf.seg
	if (bi != null) SoloBotFunnelCross(bi, hf.chain, hf.seg)
	else SoloBotRideFunnel(hf.chain)
	::SoloFollowRideCut = false
}
::SoloFollowRideCut <- false

// The human is halfway through a portal: the body crosses an open portal's plane over its mouth. Planned to then, the
// goal was the human's origin down the floor portal's hole - no floor, no way, the follow ended (report 38). They come
// out a moment later; the plan after that goes after them (to where they land, when flung out). The portal or null.
::SoloFollowHumanInPortal <- function(h) {
	local o = h.GetOrigin(), c = o + Vector(0, 0, 36), e = null
	while ((e = Entities.FindByClassnameWithin(e, "prop_portal", c, 80)) != null) {
		local f = e.GetForwardVector(), po = e.GetOrigin()
		// the feet (a floor portal) or the middle (a wall or ceiling portal) past the plane, the rest still in front
		local p = f.z > 0.7 ? o : c
		local a = SoloDot(p - po, f)
		if (a > -1.0 || a < -48.0) continue
		local side = (p - po) - f * a
		if (side.Length() < 40.0) return e
	}
	return null
}

::SoloFollowSent <- -1   // the state the plugin has (the ping menu's icon)
::SoloFollowTick <- function(t) {
	if (!Solo.ready) return
	local on = SoloFollow.on ? 1 : 0
	if (on != ::SoloFollowSent) { ::SoloFollowSent = on; SoloServerCmd("cmd1 solo_follow " + on) }
	if (!SoloFollow.on) return
	// the level is over (both in their tubes: badge.nut): the end scene moves them, nothing to walk after
	if (::SoloBadgeDone || ::SoloLevelEnding) { SoloFollowCancel("level over"); return }
	local h = Solo.human, b = Solo.bot
	if (h == null || b == null || !h.IsValid() || !b.IsValid()) return
	// either one dead: nothing to walk after (or with) until the respawn - then plan afresh from there
	if (h.GetHealth() <= 0 || b.GetHealth() <= 0) { SoloFollow.goal = null; SoloFollow.t = 0.0; return }
	// a portal shot under way (aiming, or walking to a spot to shoot from): leave the bot to it
	if (SoloFireShotBusy()) { SoloFollow.goal = null; return }
	// mid-jump on the way (a leap over a gap, a drop, a jump up): no new leg until it is down - the new plan would end
	// the move and its steering onto the landing in mid-air (report 73: the follow planned again in the very tick the
	// leap onto the light bridge jumped, and the bot fell short into the goo). Then the ordinary checks below.
	if (SoloBotMidJump()) return
	local ho = h.GetOrigin(), bo = b.GetOrigin()
	local d = SoloFlat(ho - bo).Length(), dz = fabs(ho.z - bo.z)
	local near = d < SOLO_FOLLOW_NEAR && dz < 48 && !SoloTrace(b.EyePosition(), h.EyePosition(), SoloIgnore()).hit
	if (near) {
		// on its feet (not mid portal, funnel or jump): stop short of the human
		if (SoloBotMoving() && SoloOnGround(b) && b.GetMoveParent() == null && SoloFunnelInside(b) == null) {
			SoloPathCancel()
			SoloBot.move = null
			SoloBot.pending = null
			SoloBot.doorWait = null
			SoloBotBrake()
			SoloLog("follow: close to the human - stopped")
		}
		SoloFollow.goal = ho   // from here: walked off again past SOLO_FOLLOW_IDLE
		return
	}
	// riding something: wait until they get off somewhere
	if (h.GetMoveParent() != null) return
	// in a funnel: get into it too, as a partner would (SoloFollowRide)
	local hf = SoloFollowHumanFunnel(h)
	if (hf != null) { SoloFollowRide(hf, t); return }
	SoloFollow.ride = null
	::SoloFollowRideCut = false
	// walking a found way: the no-way clock starts over
	if (SoloBot.move != null) SoloFollow.noWayT = 0.0
	// halfway through a portal: wait until they are out (SoloFollowHumanInPortal)
	local hp = SoloFollowHumanInPortal(h)
	if (hp != null) {
		if (!SoloFollow.inPortal) SoloLog("follow: the human is going through " + hp + " - waiting until they come out")
		SoloFollow.inPortal = true
		return
	}
	SoloFollow.inPortal = false
	// A search to where the human was guessed to come down is still going, and they are down now: the guess may be far
	// off (air control, a landing the arc's traces missed), so look at where they really are and plan there if it is
	// not near the guess (that cancels the search). mp_coop_paint_longjump_intro, report 41: the long jump's arc was
	// guessed onto the pit floor 240u below the far platform, that search ran on for seconds with no way, and the
	// follow waited on it while the human stood on the platform.
	local landed = SoloFollow.air && SoloFollow.goal != null && SoloPath.search != null && SoloOnGround(h)
	if (SoloPath.search != null && !landed) return
	if (!landed && t - SoloFollow.t < SOLO_FOLLOW_GAP) return
	local f = null, air = !SoloOnGround(h)
	if (!air) SoloFollow.waitLand = false
	if (air) {
		if (SoloFollow.waitLand) return
		if (t - SoloFollow.airT < 0.25) return   // (an arc of traces per guess)
		SoloFollow.airT = t
		// in the air (thrown by a catapult, flung out of a portal, a jump): set off at once for where they will come
		// down, as a partner would, not after they land (mp_coop_lobby_3: through the floor portal, the catch and the
		// faith plate up to the course - the bot stood still until the human had landed up there)
		f = SoloAirborneLanding(ho, h.GetVelocity())
		if (f == null) return   // (not known: wait until they come down)
		if (SoloFollow.goal == null || (f - SoloFollow.goal).Length() >= SOLO_FOLLOW_REPLAN)
			SoloLog("follow: the human is in the air - coming down at " + SoloVecStr(f))
	} else {
		f = SoloFindFloor(ho.x, ho.y, ho.z + 8, ho.z - 64)
		if (f == null) f = ho
	}
	local g = SoloFollow.goal
	if (g != null) {
		local moved = (f - g).Length()
		if (moved < (SoloBotMoving() ? SOLO_FOLLOW_REPLAN : SOLO_FOLLOW_IDLE)) return
		if (landed) SoloLog("follow: the human came down at " + SoloVecStr(f) + ", " + format("%.0f", moved) + "u from the guess - planning there instead")
	}
	SoloFollow.goal = f
	SoloFollow.t = t
	SoloFollow.air = air
	SoloFollow.wide = false
	SoloLog("follow: to the human at " + SoloVecStr(f))
	SoloBotCommandMove(f, null)
}
Solo.tickFns.append(SoloFollowTick)

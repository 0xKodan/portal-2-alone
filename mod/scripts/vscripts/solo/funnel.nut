// Excursion funnels (유도 터널; the game's entities still use the development name "tractor beam").
//
// What the game gives (measured, mp_coop_tbeam_redirect): each beam segment is a trigger_tractorbeam whose origin is
// where it starts, forward vector the way it is projected, box in its own axes (x 0..length, y/z -55..55 - the radius).
// A beam through a portal goes on as another segment out of the partner portal. A player inside floats along it.
//
// The bot uses them three ways:
//  - a move ping whose ray passes through a funnel: get into it (walk / jump in) and ride it
//  - the path search: from a floor node near a funnel, get in and get out sideways further along onto a floor or
//    ledge (also past a portal: the chained segment) - an edge like a portal pair
//  - a path that starts inside a funnel: get out where the goal is reachable
// The flow is taken to go the way the beam is projected; a segment seen pushing the other way (a reversed beam) is
// remembered and left out of plans.

::SOLO_FUNNEL_R <- 55.0
// how far above the body's centre a beam's axis can be and still be jumped into: the beam catches the body once its top
// (centre + 36) reaches the beam's underside (axis - radius) - jumping adds SOLO_JUMP_UP. (Was missing the 36: a beam
// 93u over the centre, an easy jump, was "out of reach" - mp_coop_tbeam_end.)
::SOLO_FUNNEL_JUMP <- 36.0 + 44.0 + 55.0 - 16.0
// The same from repulsion gel: a jump on it bounces the body up at bounce_paint_min_speed (500), ~208u (report 63, a
// Workshop map: a level beam 284u over the centre of a body standing on gel - the player said one jump on the gel gets
// in; the bot only knew the plain jump and found no way into the beam). (The native search's FUNNEL_GEL_JUMP.)
::SOLO_FUNNEL_GEL_JUMP <- 36.0 + 500.0 * 500.0 / (2.0 * 600.0) + 55.0 - 8.0
::SOLO_FUNNEL_LEAP_SPEED <- 175.0   // a running jump keeps the walking 175
// how far below the body's centre a beam's axis can be and still be dropped into off a ledge: there is no fall damage
// and the beam catches a falling body at any speed (mp_coop_tbeam_catch_grind_1: left on a wall panel's lip 264u over
// the level beam, the old 220 kept the bot from stepping off into it)
::SOLO_FUNNEL_DROP <- 600.0
::SoloFunnelRev <- {}   // segment entity -> Time() when it was seen flowing backwards
// A reversed beam is left out of plans only for a while: maps flip a beam back and forth (mp_coop_tbeam_maze: the floor
// button the bot stood on reverses it, stepping off sets it going forward again - the mark from that one moment kept the
// whole chain out of every plan and every funnel ping for the rest of the map).
::SOLO_FUNNEL_REV_TTL <- 15.0
::SOLO_FUNNEL_REV_HOLD <- 0.6   // how long the body must keep moving against the flow (not just falling into the beam)
::SoloFunnelIsRev <- function(e) {
	if (!(e in SoloFunnelRev)) return false
	local r = SoloFunnelRev[e]
	return typeof r == "float" && Time() - r < SOLO_FUNNEL_REV_TTL
}
// a funnel the player points at is tried again, reversed mark or not
::SoloFunnelUnmark <- function(chain) {
	foreach (sg in chain) if (sg.ent in SoloFunnelRev) {
		delete SoloFunnelRev[sg.ent]
		SoloLog("funnel: " + sg.ent + " was marked as flowing backwards - pinged, trying it again")
	}
}

// How far along a segment a body gets before something stops it that the traces do not see (report 62: a 4u player
// clip capping the hole a vertical beam rises through - TraceLine passes clips, so the exits above it were planned and
// the bot hung under it, pushing toward one). Learned when a ride stalls (SoloBotFunnelTick), kept per segment by place:
// the beam entity is made anew whenever a portal on its way moves.
::SoloFunnelCaps <- {}
::SoloFunnelCapKey <- function(sg) {
	return format("%.0f %.0f %.0f %.2f %.2f %.2f", sg.s.x, sg.s.y, sg.s.z, sg.f.x, sg.f.y, sg.f.z)
}
::SoloFunnelSegCap <- function(sg) {
	local k = SoloFunnelCapKey(sg)
	return k in SoloFunnelCaps ? SoloFunnelCaps[k] : null
}
// the chain's along past which no body gets, or null
::SoloFunnelReach <- function(chain) {
	local base = 0.0
	foreach (sg in chain) {
		local c = SoloFunnelSegCap(sg)
		if (c != null) return base + c
		base += sg.len
	}
	return null
}
// the ride stalled at chain along `along`: no exit or change past it from now on. True when that is news.
::SoloFunnelCapNote <- function(chain, along) {
	local base = 0.0
	foreach (sg in chain) {
		if (along <= base + sg.len + 8) {
			local k = SoloFunnelCapKey(sg), a = along - base
			if (k in SoloFunnelCaps && SoloFunnelCaps[k] <= a + 8) return false
			SoloFunnelCaps[k] <- a
			SoloLog(format("funnel: %s holds a body back at %.0fu of its %.0f (%s) - no way out past it", sg.ent.tostring(), a, sg.len, SoloVecStr(sg.s + sg.f * a)))
			return true
		}
		base += sg.len
	}
	return false
}

::SoloFunnelSegs <- function() {
	local out = [], e = null
	while ((e = Entities.FindByClassname(e, "trigger_tractorbeam")) != null) {
		local len = e.GetBoundingMaxs().x
		if (len < 16) continue
		out.append({ ent = e, s = e.GetOrigin(), f = e.GetForwardVector(), len = len, rev = SoloFunnelIsRev(e) })
	}
	return out
}

// segments joined through portals, in flow order: [ [seg, seg ...] ]
::SoloFunnelChains <- function() { return SoloFunnelChainsEx(false) }
::SoloFunnelChainsEx <- function(keepRev) {
	local segs = SoloFunnelSegs(), next = {}, hasPrev = {}
	foreach (i, a in segs) {
		local e = a.s + a.f * a.len
		foreach (p, k in SoloPortal.info) {
			if (!k.open || !p.IsValid() || (p.GetOrigin() - e).Length() > 48) continue
			local q = SoloPortalOfGroup(k.group, 1 - k.idx)
			if (q == null || !SoloPortal.info[q].open) continue
			foreach (j, b in segs) if (j != i && (b.s - q.GetOrigin()).Length() < 48) { next[i] <- j; hasPrev[j] <- true }
		}
	}
	local chains = []
	foreach (i, a in segs) {
		if (i in hasPrev) continue
		local c = [], k = i, guard = 0
		while (guard++ < 8) {
			c.append(segs[k])
			if (!(k in next)) break
			k = next[k]
		}
		local rev = false
		foreach (sg in c) if (sg.rev) rev = true
		if (!rev || keepRev) chains.append(c)
	}
	return chains
}

// where p is in a chain: { seg index, along the chain, distance from the axis }, or null if not inside any segment
::SoloFunnelLocate <- function(chain, p) {
	local base = 0.0, best = null
	foreach (i, sg in chain) {
		local a = SoloDot(p - sg.s, sg.f)
		if (a >= -8 && a <= sg.len + 8) {
			local d = (p - (sg.s + sg.f * a)).Length()
			if (d < SOLO_FUNNEL_R + 4 && (best == null || d < best.d)) best = { i = i, along = base + a, d = d }
		}
		base += sg.len
	}
	return best
}
// the bot's body centre inside a funnel: { chain, along } or null
::SoloFunnelInside <- function(p) {
	local c = p.GetOrigin() + Vector(0, 0, 36)
	foreach (ch in SoloFunnelChains()) {
		local l = SoloFunnelLocate(ch, c)
		if (l != null && l.d < SOLO_FUNNEL_R) return { chain = ch, along = l.along, seg = ch[l.i] }
	}
	return null
}
// The beam's trigger (a 110u square around the axis) overlaps the body's hull: the beam still holds it and only the
// view + forward key moves it, even with the body centre past SOLO_FUNNEL_R (mp_coop_tbeam_redirect: centre 61u off a
// level beam's axis, "outside" by the centre test, so the bot pressed side keys the beam ignores and hung there).
// { chain, along, seg, d } or null.
::SoloFunnelHolding <- function(p) {
	local c = p.GetOrigin() + Vector(0, 0, 36), lim = SOLO_FUNNEL_R + 16.0
	foreach (ch in SoloFunnelChains()) {
		local base = 0.0
		foreach (sg in ch) {
			local a = SoloDot(c - sg.s, sg.f)
			if (a >= -8 && a <= sg.len + 8) {
				local r = c - (sg.s + sg.f * a), hold = false
				if (fabs(sg.f.z) > 0.7) hold = fabs(r.x) < lim && fabs(r.y) < lim
				else {
					local side = SoloNorm(Vector(-sg.f.y, sg.f.x, 0))
					hold = fabs(SoloDot(r, side)) < lim && fabs(r.z) < SOLO_FUNNEL_R + 36.0
				}
				if (hold) return { chain = ch, along = base + a, seg = sg, d = r.Length() }
			}
			base += sg.len
		}
	}
	return null
}
::SoloFunnelPoint <- function(chain, along) {
	local base = 0.0
	foreach (sg in chain) {
		if (along <= base + sg.len) return sg.s + sg.f * (along - base)
		base += sg.len
	}
	local sg = chain[chain.len() - 1]
	return sg.s + sg.f * sg.len
}

// ways out of a chain: sideways out of the beam at points along it, onto the floor below that spot. Past the first
// probe just outside the beam, further ones out (air control carries the body there once it leaves the beam) - kept
// only where they find a floor higher than the near one: a ledge a little away from the beam (mp_coop_tbeam_end: the
// human stood on a ledge 145u from a vertical beam's axis; the probe 79u out only saw the floor far below and the bot
// said it found no way up).
::SOLO_FUNNEL_EXIT_REACH <- [0.0, 40.0, 80.0]
::SoloFunnelExits <- function(chain) {
	local out = [], base = 0.0, seen = {}, tops = {}
	foreach (sg in chain) {
		local cap = SoloFunnelSegCap(sg)
		local vertical = fabs(sg.f.z) > 0.7
		local dirs = []
		if (vertical) dirs = SOLO_DIRS
		else {
			local side = SoloNorm(Vector(-sg.f.y, sg.f.x, 0))
			if (side.Length() > 0.5) dirs = [side, side * -1]
		}
		for (local a = 24.0; a <= sg.len - 8 && (cap == null || a <= cap); a += 40.0) {
			local P = sg.s + sg.f * a, sideFloor = false
			foreach (d in dirs) {
				local nearZ = null
				// a vertical beam holds the body within a square (its trigger, 110u, plus the hull's half width -
				// SoloFunnelHolding): a diagonal way out as far along each axis as a straight one (report 62: 79u out on the
				// diagonal is 56u along each axis, still held - the bot hung there in the air for good)
				local scale = vertical ? 1.0 / (fabs(d.x) > fabs(d.y) ? fabs(d.x) : fabs(d.y)) : 1.0
				foreach (ri, extra in SOLO_FUNNEL_EXIT_REACH) {
					local Q = P + d * ((SOLO_FUNNEL_R + 24 + extra) * scale) - Vector(0, 0, 36)   // (the body centre is on the axis: feet 36 lower)
					if (SoloTrace(P, Q + Vector(0, 0, 36), SoloIgnore()).hit) break   // a wall beside the beam
					local F = SoloFindFloor(Q.x, Q.y, Q.z - 2, Q.z - SOLO_MAX_DROP)   // (feet clear of the floor: moved sideways over it)
					if (F == null) continue
					sideFloor = true
					if (ri == 0) nearZ = F.z
					else if (nearZ != null && F.z < nearZ + 16) continue   // the same floor further out: nothing new
					if (SoloInHazard(F)) continue
					local key = SoloKey(F)
					if (key in seen) {
						// a rising beam: the highest way out onto that floor too - a fall onto repulsion gel throws the body
						// back up as high as it fell (the native search's FunnelGelLandings)
						if (sg.f.z > 0.7 && base + a > seen[key] + 40) tops[key] <- { along = base + a, Q = Q, F = F }
						continue
					}
					seen[key] <- base + a
					out.append({ along = base + a, Q = Q, F = F })
				}
			}
			// A level beam with no floor to either side (report 68: a beam down a 128u shaft, walls up past it on both
			// sides): straight down out of it, as a player looks down and holds W, onto the floor under it. The body centre
			// goes out under the beam's hold (SoloFunnelHolding: SOLO_FUNNEL_R + 36 under the axis) and falls from there.
			if (!vertical && !sideFloor) {
				local C = P - Vector(0, 0, SOLO_FUNNEL_R + 44)
				local F = SoloFindFloor(P.x, P.y, P.z - 38, C.z - 36 - SOLO_MAX_DROP)
				if (F != null && !SoloInHazard(F) && !SoloTrace(P, F + Vector(0, 0, 36), SoloIgnore()).hit) {
					local key = SoloKey(F)
					if (!(key in seen)) {
						seen[key] <- base + a
						local Q = Vector(F.x, F.y, (C.z - 36 < F.z ? F.z : C.z - 36))
						out.append({ along = base + a, Q = Q, F = F, down = true })
					}
				}
			}
		}
		if (cap != null) break   // (nothing past the cap: not the rest of this segment, nor the ones after it)
		base += sg.len
	}
	foreach (x in tops) out.append(x)
	return out
}

::SoloFunnelEdges <- function() {
	local out = []
	foreach (ch in SoloFunnelChains()) out.append({ chain = ch, exits = SoloFunnelExits(ch), xfers = [] })
	// changing funnels on the way (mp_coop_tbeam_polarity2): where a beam passes another one within reach, push across
	// into it and ride that one on - one change per edge. Per pair of segments, the closest pass per 120u of the way.
	foreach (X in out) {
		local baseX = 0.0, reach = SoloFunnelReach(X.chain)
		foreach (sx in X.chain) {
			for (local a = 24.0; a <= sx.len - 8 && (reach == null || baseX + a <= reach); a += 40.0) {
				local P = sx.s + sx.f * a
				foreach (Y in out) {
					local baseY = 0.0
					foreach (sy in Y.chain) {
						if (sy.ent != sx.ent) {
							local q = SoloDot(P - sy.s, sy.f)
							if (q >= 16 && q <= sy.len - 16) {
								local T = sy.s + sy.f * q, d = (T - P).Length()
								// (up to 140u of open air between the two beams: the push across is steered every tick, gravity included -
								// mp_coop_tbeam_polarity2: the vertical beam passes 192u from the horizontal one's axis)
								if (d < SOLO_FUNNEL_R * 2 + 140 && d > 8 && !SoloTrace(P, T, SoloIgnore()).hit) {
									local key = floor((baseX + a) / 120.0).tointeger(), dup = false
									foreach (o in X.xfers) if (o.key == key && o.seg == sy.ent) { dup = true; if (d < o.d) { o.from = baseX + a; o.to = T; o.toAlong = baseY + q; o.d = d } }
									if (!dup) X.xfers.append({ key = key, seg = sy.ent, segObj = sy, from = baseX + a, chain = Y.chain, exits = Y.exits, to = T, toAlong = baseY + q, d = d })
								}
							}
						}
						baseY += sy.len
					}
				}
			}
			baseX += sx.len
		}
	}
	return out
}

// can a body standing at floor point p get into the chain? -> the along where it gets in, or null
::SoloFunnelEntry <- function(chain, p) {
	local c = p + Vector(0, 0, 36), base = 0.0, best = null
	foreach (sg in chain) {
		local raw = SoloDot(c - sg.s, sg.f), a = raw
		if (a < 0) a = 0.0
		if (a > sg.len) a = sg.len
		local A = sg.s + sg.f * a, v = A - c, h = SoloFlat(v).Length()
		// walk in (the beam reaches the body) or jump up into it (it is overhead) - from beside the beam, not from behind
		// its start (that is the wall / portal it comes out of: mp_coop_tbeam_polarity2 picked a spot flush with that wall
		// and the bot scraped along it) or past its end
		local beside = raw >= 16 && raw <= sg.len - 16
		local ok = beside && (v.Length() < SOLO_FUNNEL_R + 12 || (h < SOLO_FUNNEL_R - 8 && v.z > 0 && v.z < SOLO_FUNNEL_JUMP))
		// or step off a ledge and fall into it (it runs below, beside the ledge, open air above it - mp_coop_tbeam_redirect:
		// a beam across the pit a little under the platform's edge)
		// walking / jumping in: nothing solid between the body and the beam (mp_coop_tbeam_polarity2: a spot behind the wall
		// the beam comes out of - close to its start point, through the wall - was picked first and the bot got stuck)
		if (ok) {
			local in8 = sg.s + sg.f * (a < 8 ? 8.0 : (a > sg.len - 8 ? sg.len - 8 : a))
			if (SoloTrace(c, in8, SoloIgnore()).hit) ok = false
		}
		// The next floor cell can be inside the beam, where ordinary walk edges stop.
		// From the last dry cell, check the short walk to an explicit boarding point.
		if (!ok && beside && h >= SOLO_FUNNEL_R - 8 && h < SOLO_FUNNEL_R - 8 + SOLO_CELL
			&& v.z >= -24 && v.z < SOLO_FUNNEL_JUMP) {
			local q = p + SoloNorm(SoloFlat(v)) * (h - (SOLO_FUNNEL_R - 9))
			local f = SoloFindFloor(q.x, q.y, p.z + SOLO_STEP_UP + 2, p.z - SOLO_STEP_UP - 2)
			if (f != null && !SoloInHazard(f) && SoloWalkable(p, f)) {
				local delta = A - (f + Vector(0, 0, 36))
				ok = delta.z >= -24 && delta.z < SOLO_FUNNEL_JUMP
					&& !SoloTrace(f + Vector(0, 0, 36), A, SoloIgnore()).hit
			}
		}
		// (not from behind its start: report 63's level beam out of a wall portal - a floor on top of that wall, 34u behind
		// the portal, was "a drop into it" and the first spot tried)
		if (!ok && raw > -8 && v.z < 0 && v.z > -SOLO_FUNNEL_DROP && h < SOLO_FUNNEL_R + 40 && SoloFindFloor(A.x, A.y, c.z - 30, A.z + SOLO_FUNNEL_R) == null) ok = true
		// or leap off a ledge across open air into it (level or lower, up to ~160u past its edge - mp_coop_tbeam_polarity:
		// the beam ran 200u out from the platform's edge and 64u under it; nothing else got the bot in)
		if (!ok && beside && v.z < 16 && v.z > -SOLO_FUNNEL_DROP && h >= SOLO_FUNNEL_R + 40 && h < SOLO_FUNNEL_R + 160
			&& SoloFindFloor(A.x, A.y, c.z - 30, A.z + SOLO_FUNNEL_R) == null) {
			local over = Vector(A.x, A.y, c.z + 24)
			if (!SoloTrace(c + Vector(0, 0, 24), over, SoloIgnore()).hit && !SoloTrace(over, A, SoloIgnore()).hit) ok = true
		}
		if (ok && (best == null || base + a < best)) best = base + a
		base += sg.len
	}
	return best
}

// path search hook (path.nut SoloPathExpand): from node cur, into a funnel and out further along
::SoloPathFunnels <- function(s, cur) {
	if (!("funnels" in s)) return
	foreach (fe in s.funnels) {
		local a0 = null
		if (cur.prev == null && "inFunnel" in s && s.inFunnel.chain[0].ent == fe.chain[0].ent) a0 = s.inFunnel.along   // (chains are rebuilt per call: compare by entity)
		else if (fe.exits.len() > 0 && SoloFlat(cur.pos - SoloFunnelPoint(fe.chain, 0)).Length() < 4000) a0 = SoloFunnelEntry(fe.chain, cur.pos)
		if (a0 == null) continue
		// riding it already: also ways out a little behind (the bot steps out toward them - SoloFunnelStep - against the
		// flow too; mp_coop_tbeam_end: hanging at the top of a beam, every exit ahead was walled in and it would not get
		// off toward the floor beside it)
		local inside = cur.prev == null && "inFunnel" in s && s.inFunnel.chain[0].ent == fe.chain[0].ent
		// the way over to the axis and from it out to the floor count too (report 60: a beam beside a light bridge was a
		// cheap hop across the bridge)
		local inCost = inside ? 0.0 : SoloFlat(cur.pos - SoloFunnelPoint(fe.chain, a0)).Length()
		foreach (x in fe.exits) {
			if (x.along < a0 + (inside ? -320 : 16)) continue
			local w = { funnel = true, chain = fe.chain, a1 = x.along, Q = x.Q }
			if ("down" in x) w.down <- true
			local ride = x.along - a0
			SoloPathPush(s, cur, x.F, (ride >= 0 ? ride * 0.8 : -ride * 2.0) + 40.0 + (x.Q.z - x.F.z) * 0.05
				+ inCost + SoloFlat(x.F - SoloFunnelPoint(fe.chain, x.along)).Length(), "funnel", w, null)
		}
		// a search for the way into a pinged funnel (s.funnelGoal): getting into this chain at or before that beam is the goal
		// itself - the flow carries the body into it
		local gb = null, ge = 0.0
		if ("funnelGoal" in s) {
			local b = 0.0
			foreach (sg in fe.chain) { if (sg.ent == s.funnelGoal) { gb = b; ge = b + sg.len }; b += sg.len }
			if (gb != null && a0 <= ge - 16 && !inside) {
				local gs = []
				foreach (sg in fe.chain) { gs.append(sg); if (sg.ent == s.funnelGoal) break }
				SoloPathPushFunnelGoal(s, cur, SoloFunnelPoint(fe.chain, a0), 40.0, { funnel = true, chain = gs, a1 = null, Q = cur.pos, fallback = true })
			}
		}
		// or change into another funnel on the way and get out of that one
		foreach (xf in fe.xfers) {
			if (xf.from < a0 + 16) continue
			// the pinged funnel itself: being in it is the goal - no floor to get out onto needed (mp_coop_tbeam_polarity2:
			// to reach the vertical beam the bot dropped out of the level one into the pit, found no floor beside it, stopped)
			if ("funnelGoal" in s && xf.seg == s.funnelGoal) {
				// (not when this chain gets in at or before the pinged beam itself: the flow takes it there - above)
				if (gb != null && a0 <= ge - 16) continue
				SoloPathPushFunnelGoal(s, cur, xf.to, (xf.from - a0) * 0.8 + xf.d + 80.0, { funnel = true, chain = fe.chain, a1 = xf.from, Q = xf.to,
					xfer = { funnel = true, chain = xf.chain, seg = xf.segObj, a1 = null, Q = xf.to, to = xf.to } })
				continue
			}
			foreach (x in xf.exits) {
				if (x.along < xf.toAlong + 16) continue
				local w = { funnel = true, chain = fe.chain, a1 = xf.from, Q = x.Q,
					xfer = { funnel = true, chain = xf.chain, seg = xf.segObj, a1 = x.along, Q = x.Q, to = xf.to } }
				SoloPathPush(s, cur, x.F, (xf.from - a0) * 0.8 + xf.d + (x.along - xf.toAlong) * 0.8 + 80.0 + inCost, "funnel", w, null)
			}
		}
	}
}

// Moving inside a funnel: it holds a body on its axis - a push (SetVelocity) did not move it sideways at all
// (mp_coop_tbeam_polarity2; the old "cmd2 +forward" never reached the bot either). So the old code moved the bot in
// small steps (SetOrigin, ~220u/s, stopped by walls) toward where it is going. Native movement: SoloFunnelNativeStep.
::SoloFunnelStep <- function(m, target) {
	SoloFunnelNativeStep(m, target)
}

// Native: inside a funnel the keys act as in the air (tests/funnel_measure): across the flow up to ~60 u/s, holding
// against it stops the body, nothing up or down. So move across toward the target; a target below a level beam's axis
// is reached by stepping out over the side nearest it (and falling), as a player looks down to the side and holds W.
::SoloFunnelNativeStep <- function(m, target) {
	local bot = Solo.bot, o = bot.GetOrigin(), c = o + Vector(0, 0, 36), d = target - c
	local inf = SoloFunnelHolding(bot), f = inf != null ? inf.seg.f : Vector(0, 0, 1)
	local lat = d - f * SoloDot(d, f), lh = SoloFlat(lat)
	// a way out planned straight down (SoloFunnelExits: walls on both sides of the beam - report 68): look down, hold W
	if (inf != null && d.z < -20.0 && fabs(f.z) < 0.5 && "fpW" in m && m.fpW != null && "down" in m.fpW) {
		SoloFunnelLookPush(Vector(0, 0, -1))
		return
	}
	if (inf != null && d.z < -20.0 && fabs(f.z) < 0.5) {
		// below a level beam, under the beam itself: out over a side - the one the target lies to of the axis - to a
		// place clear of the beam, then down. (Was: toward the target itself, and only once right over it a side by
		// where the target lay from the body - report 64, a Workshop map: the floor 34u off the axis, inside the beam's
		// radius; over it that side flipped with every few units and the bot shook left and right in the beam until
		// the way out timed out.)
		local axis = inf.seg.s + f * SoloDot(c - inf.seg.s, f)
		local ta = SoloFlat(target - axis); ta -= f * SoloDot(ta, f)
		if (ta.Length() < SOLO_FUNNEL_R + 8.0) {
			local side = null
			if (ta.Length() > 4.0) side = SoloNorm(ta)
			else {   // right under the axis: the side the body is on already, else either
				local ca = SoloFlat(c - axis); ca -= f * SoloDot(ca, f)
				side = ca.Length() > 4.0 ? SoloNorm(ca) : SoloNorm(Vector(-f.y, f.x, 0))
			}
			local goal = axis + side * (SOLO_FUNNEL_R + 24.0)
			lh = SoloFlat(goal - c); lh -= f * SoloDot(lh, f)
		}
	}
	local len = lh.Length()
	if (len < 3.0) return   // no key: the beam carries the body on
	local k = len * 8.0
	SoloBotDriveWish(lh * ((k < SOLO_DRIVE_KEY ? k : SOLO_DRIVE_KEY) / len), 0)
}

// Drop onto the deck under the beam's end, then walk across the deck out of the beam.
::SoloFunnelCatwalkExit <- function(sg, base, target) {
	if (fabs(sg.f.z) > 0.1) return null
	local p = target.exit
	local floor = SoloFindFloor(p.x, p.y, p.z + 6, p.z - 6)
	if (floor == null || SoloInHazard(floor)) return null
	local a = SoloDot(floor - sg.s, sg.f)
	// A portal shift can let the beam continue far beyond this deck. The exit is where
	// the deck is actually under the beam, even if the trigger extends past it.
	if (a < 24 || a > sg.len - 12) return null
	local axis = sg.s + sg.f * a
	local feet = axis - Vector(0, 0, 36)
	local deck = SoloFindFloor(target.centre.x, target.centre.y, feet.z + 4, feet.z - 75)
	if (deck == null || fabs(deck.z - floor.z) > 6 || SoloInHazard(deck) ||
		SoloFlat(deck - axis).Length() > SOLO_FUNNEL_R - 12 ||
		SoloTrace(Vector(deck.x, deck.y, feet.z), deck + Vector(0, 0, 2), SoloIgnore()).hit ||
		!SoloWalkable(deck, floor)) return null
	local side = SoloFlat(floor - axis).Length()
	if (side < SOLO_FUNNEL_R + 16 || side > 160) return null
	return { along = base + a, Q = deck, F = floor, deck = deck }
}

::SoloBotFunnelDeckTick <- function(t, m, wp, w, o, v, loc) {
	if (t - m.fpT > 5.0) { SoloBotMoveFail("blocked", "봇: 터널 끝 캣워크에 내려오지 못함"); return }
	local bot = Solo.bot, onDeck = fabs(o.z - w.deck.z) < 8 && SoloOnGround(bot)
	if (m.fp == "out") {
		if (onDeck && SoloFlat(w.deck - o).Length() < 24) {
			m.fp = "deckwalk"
			SoloLog("funnel: landed on end catwalk at " + SoloVecStr(o))
			return
		}
		local z = o.z < w.deck.z + 2 ? o.z : w.deck.z + 2
		// no way down through the beam onto the deck under it - out over the side toward the exit floor beside it
		// (same height as the deck), then the walk goes on from wherever it came down
		if (SoloOnGround(bot) && v.z > -1 && fabs(o.z - w.deck.z) < 8 && loc == null) {
			m.fp = "deckwalk"
			SoloLog("funnel: came down beside the end catwalk at " + SoloVecStr(o))
			return
		}
		SoloFunnelStep(m, Vector(wp.pos.x, wp.pos.y, z + 36))
		return
	}
	local d = SoloFlat(wp.pos - o)
	if (d.Length() < 16 && onDeck) {
		m.k++; m.wpT0 = t; m.jumped = false
		return
	}
	// The beam can still hold the body after the feet have reached the deck.
	if (loc != null) { SoloFunnelStep(m, Vector(wp.pos.x, wp.pos.y, o.z + 36)); return }
	local want = SoloNorm(d) * SOLO_WALK_SPEED
	SoloBotVel(Vector(want.x, want.y, v.z))
}

// Getting into the beam failed. A ride ordered by a funnel ping tries other ways in after this (fallback in its
// waypoint): only the last try tells the player in chat.
::SoloFunnelInFail <- function(w, msg) {
	if ("fallback" in w && w.fallback) {
		SoloLog("funnel: " + msg + " - trying another way in")
		SoloBotMoveDone(false, "")
		return
	}
	SoloBotMoveFail("funnel_no_path", msg)
}

// A plan keeps the chain as it was when planned. The beam can change under it: a polarity button turns it around and the
// game builds the segments again pointing the new way (each segment's forward is always the flow), a portal moved
// shortens or reroutes it. mp_coop_tbeam_maze: the bot planned standing on the button that reverses the funnel, stepped
// off it - the funnel flowed forward again - and rode on with the old reversed chain: "flows backwards", "stuck", out
// sideways toward the exit far below and stood on the floor above it. -> what changed, or null
::SoloFunnelChainStale <- function(chain) {
	foreach (sg in chain) {
		if (!SoloEntAlive(sg.ent, "trigger_tractorbeam")) return "a beam of the plan is gone"
		local f = sg.ent.GetForwardVector()
		if (SoloDot(f, sg.f) < 0.95) return sg.ent + " turned (" + SoloVecStr(sg.f) + " -> " + SoloVecStr(f) + ")"
		if ((sg.ent.GetOrigin() - sg.s).Length() > 16) return sg.ent + " moved (" + SoloVecStr(sg.s) + " -> " + SoloVecStr(sg.ent.GetOrigin()) + ")"
		if (fabs(sg.ent.GetBoundingMaxs().x - sg.len) > 32) return sg.ent + " changed length (" + sg.len + " -> " + sg.ent.GetBoundingMaxs().x + ")"
	}
	return null
}
// Plan the move again from here (limited by the re-plan budget like a stuck walk), else give it up.
::SoloBotFunnelReplan <- function(m, w, why) {
	SoloLog("funnel: " + why + " - planning again")
	if ("fallback" in w && w.fallback) { SoloFunnelInFail(w, "봇: 유도 터널이 바뀜"); return }
	if (::SoloReplanBudget > 0 && (m.onDone == null || "retry" in m)) {
		::SoloReplanBudget--
		if (m.onDone == null) SoloBotGoTo(m.goal); else m.retry()
		return
	}
	SoloBotMoveFail("funnel_stuck", "봇: 유도 터널이 바뀌어서 멈춤")
}

// ---- riding (bot.nut SoloBotTickMove hands "funnel" waypoints here). Phases: in (walk / jump into the beam), ride
// (let it carry us to the exit point), out (push sideways out of the beam), down (fall onto the exit floor).
// a1 null: ride to wherever it goes and stay in.
::SoloBotFunnelTick <- function(t, m, wp) {
	local bot = Solo.bot, o = bot.GetOrigin(), v = bot.GetVelocity(), c = o + Vector(0, 0, 36)
	m.lastOrg = o; m.lastCheckPos = o; m.lastCheckT = t
	if (!("fp" in m) || m.fpK != m.k) { m.fp <- "in"; m.fpK <- m.k; m.fpT <- t; m.fpJ <- 0.0; if ("fpA" in m) delete m.fpA; if ("fpLeap" in m) delete m.fpLeap; m.fpW <- wp.portal }
	local w = m.fpW   // the funnel being ridden (after a change: the second one)
	if (m.fp == "in" || m.fp == "ride" || m.fp == "cross" || m.fp == "out") {
		local stale = SoloFunnelChainStale(w.chain)
		if (stale == null && m.fp == "cross" && "xfer" in w) stale = SoloFunnelChainStale(w.xfer.chain)
		// A beam rebuilt this frame (a portal moved or closed) leaves its old segments in the entity list until the end of
		// the frame: a plan made now would take them in (see SoloEntAlive). Plan again on the next tick.
		if (stale != null && !("fpStaleT" in m)) { m.fpStaleT <- t; return }
		if (stale != null && m.fpStaleT == t) return
		if ("fpStaleT" in m) delete m.fpStaleT
		if (stale != null) { SoloBotFunnelReplan(m, w, "the beam changed since the plan: " + stale); return }
	}
	local loc = SoloFunnelLocate(w.chain, c)
	if (t - m.fpT > 25.0) { SoloBotMoveFail("funnel_stuck", "봇: 유도 터널에서 못 나옴"); return }
	if (m.fp == "in") {
		if ("descent" in w && !SoloBotGelDescentTick(t, m, w.descent, o, v)) return
		if (loc != null && loc.d < SOLO_FUNNEL_R - 6) {
			m.fp = "ride"; SoloLog("funnel: in at along " + loc.along)
			if (w.a1 == null) { SoloBotFinishFunnelRide(m, "봇: 유도 터널 탑승"); return }
			return
		}
		if (t - m.fpT > 8.0) { SoloFunnelInFail(w, "봇이 유도 터널에 못 들어감"); return }
		if ("leapSeg" in w) {
			// The beam can already slow the fall while the centre of the body is still outside its radius.
			if (m.fpJ != 0.0 && t - m.fpJ > 2.5) {
				SoloFunnelInFail(w, "봇이 유도 터널에 못 들어감")
				return
			}
			if (m.fpJ == 0.0 && SoloOnGround(bot)) {
				if (!SoloFunnelCanLeap(o, w.leapSeg)) {
					// The walk hands over once near the takeoff spot, so the body can stop short of or slide past the
					// spot the search checked: step onto it before giving up (mp_coop_tbeam_catch_grind_1).
					local d = SoloFlat(wp.pos - o)
					if (d.Length() > 6) {
						local speed = d.Length() * 6.0
						local want = SoloNorm(d) * (speed < SOLO_WALK_SPEED ? speed : SOLO_WALK_SPEED)
						SoloBotVel(Vector(want.x, want.y, v.z))
						return
					}
					SoloFunnelInFail(w, "봇이 유도 터널로 뛸 자리를 못 찾음")
					return
				}
				m.fpJ = t
				v.z = SOLO_JUMP_SPEED
				SoloLog("funnel: jumping into vertical beam from " + SoloVecStr(o))
			}
			if (m.fpJ != 0.0) {
				local d = SoloFlat(w.leapSeg.s - o), speed = d.Length() * 10.0
				local want = SoloNorm(d) * (speed < SOLO_FUNNEL_LEAP_SPEED ? speed : SOLO_FUNNEL_LEAP_SPEED)
				SoloBotVel(Vector(want.x, want.y, v.z))
			}
			return
		}
		// head for the nearest point of the beam we can get to - not one overhead out of jumping reach (mp_coop_tbeam_laser_1:
		// the chain's second segment ran 150u over the bot, which jumped at it again and again instead of stepping off
		// the ledge into the first one below); jump when the chosen point is overhead
		local best = null, bd = 999999.0, any = null, ad = 999999.0
		// (getting in with a jump on repulsion gel: the beam overhead is in reach that high - report 63)
		local reach = ("gelJump" in wp && wp.gelJump) || ("gelJump" in w && w.gelJump) ? SOLO_FUNNEL_GEL_JUMP : SOLO_FUNNEL_JUMP
		foreach (sg in w.chain) {
			// (not the very start / end of a segment: standing behind a beam that comes out of the wall under a ledge, its
			// start point is right at the ledge's edge - the bot walked up to it and stopped instead of stepping off into
			// the beam: mp_coop_tbeam_maze)
			local a = SoloDot(c - sg.s, sg.f), lo = sg.len > 96 ? 48.0 : sg.len * 0.5, hi = sg.len > 96 ? sg.len - 48 : sg.len * 0.5
			if (a < lo) a = lo
			if (a > hi) a = hi
			local A = sg.s + sg.f * a, d = (A - c).Length()
			if (d < ad) { ad = d; any = A }
			if (A.z - c.z > reach) continue
			if (d < bd) { bd = d; best = A }
		}
		if (best == null) best = any
		local dir = SoloNorm(SoloFlat(best - c)), fl = SoloFlat(best - c).Length(), grounded = SoloOnGround(bot)
		local want = dir * ((!grounded && "fpLeap" in m) ? 230.0 : SOLO_WALK_SPEED)
		if (fl < 8) want = Vector(0, 0, 0)
		local vz = v.z
		if (grounded && best.z - c.z > 24 && fl < SOLO_FUNNEL_R && t - m.fpJ > 0.8) {
			m.fpJ = t; vz = SOLO_JUMP_SPEED
		}
		// at a ledge's edge with the beam out across the gap (level or lower): leap at it
		else if (grounded && best.z - c.z < 24 && fl > SOLO_FUNNEL_R - 8 && t - m.fpJ > 0.8
			&& SoloFindFloor(o.x + dir.x * 32, o.y + dir.y * 32, o.z + 8, o.z - 48) == null) {
			m.fpJ = t; m.fpLeap <- true; vz = SOLO_JUMP_SPEED; want = dir * 230.0
			SoloLog("funnel: leaping off the edge at the beam " + fl + "u away")
		}
		SoloBotVel(Vector(want.x, want.y, vz))
		return
	}
	if (m.fp == "ride") {
		if (loc == null) {   // dropped out early (a portal hop puts us at the next segment's start - located again next tick)
			if (t - m.fpT > 1.0 && SoloOnGround(bot)) { SoloBotMoveFail("blocked", "봇이 유도 터널에서 떨어짐"); return }
			return
		}
		// pushed the other way for a while: a reversed beam. (Not at once: a body falling or leaping into a beam still
		// moves against its flow until the beam catches it - mp_coop_tbeam_maze, a leap into a rising beam.)
		local against = SoloDot(v, w.chain[loc.i].f)
		if (against < -40) {
			if (!("fpRevT" in m) || m.fpRevK != m.k) { m.fpRevT <- t; m.fpRevK <- m.k }
			else if (t - m.fpRevT > SOLO_FUNNEL_REV_HOLD && !SoloFunnelIsRev(w.chain[loc.i].ent)) {
				SoloFunnelRev[w.chain[loc.i].ent] <- Time()
				SoloLog(format("funnel: %s flows backwards (%.0fu/s against it) - left out of plans for %.0fs", w.chain[loc.i].ent.tostring(), -against, SOLO_FUNNEL_REV_TTL))
			}
		} else if ("fpRevT" in m) delete m.fpRevT
		if (loc.along >= w.a1 - 6 && "xfer" in w) { m.fp = "cross"; m.fpT <- t; SoloLog("funnel: changing funnels at along " + loc.along + " toward " + SoloVecStr(w.xfer.to)); return }
		if (loc.along >= w.a1 - 6) { m.fp = "out"; m.fpT <- t; m.fpQ <- w.Q; SoloLog("funnel: out at along " + loc.along + " toward " + SoloVecStr(w.Q)); return }
		if ("deck" in w) {
			// Near the catwalk, stay over the open lane. An off-centre beam can otherwise
			// press the bot against the broken walkway's railing before it reaches the deck.
			local remaining = w.a1 - loc.along
			local dir = SoloNorm(SoloFlat(w.chain[loc.i].f))
			local offset = SoloFlat(w.deck - o)
			offset -= dir * SoloDot(offset, dir)
			if (remaining < 204 && offset.Length() > 5) {
				local advance = remaining < 20 ? remaining : 20.0
				SoloFunnelStep(m, c + offset + dir * advance)
			}
			return
		}
		// not getting on (mp_coop_tbeam_redirect: the beam runs through a doorway with the body's head against the lintel,
		// and the bot hung there): get out now, toward the exit floor - it is usually right there below
		// (still carried along: the ride's own time goes on - a long ride to a change further on, SoloBotFunnelCross)
		if (!("fpA" in m) || loc.along > m.fpA + 4) { m.fpA <- loc.along; m.fpAT <- t; m.fpT = t }
		else if (t - m.fpAT > 0.8) {
			// rising, with the way out planned past where the body gets (report 62): no exit past here from now on, plan
			// again. (A level beam's rim is another matter: the body sinks under it and gets on - SoloFunnelOutReady.)
			if (w.chain[loc.i].f.z > 0.7 && w.a1 > loc.along + 24 && SoloFunnelCapNote(w.chain, loc.along)) {
				SoloBotFunnelReplan(m, w, "stuck at along " + loc.along + " short of the way out at " + w.a1)
				return
			}
			m.fp = "out"; m.fpT <- t; m.fpQ <- wp.pos
			SoloLog("funnel: stuck at along " + loc.along + " (head against something?) - out toward " + SoloVecStr(wp.pos))
		}
		return
	}
	if (m.fp == "cross") {   // push across into the other funnel; ride that one once inside it
		// (inside the target beam itself - the chain may include the beam we are leaving)
		local x = w.xfer, lx = SoloFunnelLocate("seg" in x ? [x.seg] : x.chain, c)
		if (lx != null && lx.d < SOLO_FUNNEL_R - 6) {
			m.fpW = x; m.fp = "ride"; if ("fpA" in m) delete m.fpA
			SoloLog("funnel: changed - riding on at along " + lx.along)
			// (no input of ours from here: the beam pulls the body onto its axis by itself. A hold onto the axis that
			// was here pressed W in a new direction every tick and the bot shook - mp_coop_tbeam_polarity2)
			if (x.a1 == null) SoloBotFinishFunnelRide(m, "봇: 유도 터널 갈아탐")
			return
		}
		// native: the beam keeps carrying the body along while it moves across (~130 u/s across, the flow ~90-100): ride on
		// until the other beam is level, less the flow distance the crossing takes, then go across (the old code stepped
		// there diagonally with SetOrigin, through the flow)
		if (loc != null && loc.d < SOLO_FUNNEL_R + 4) {
			local f = w.chain[loc.i].f, d = x.to - c, ahead = SoloDot(d, f), lat = SoloFlat(d - f * ahead).Length()
			if (fabs(f.z) < 0.5 && ahead > lat * 0.75 + 8.0) {
				if (!("fxWait" in m)) { m.fxWait <- t; SoloLog(format("funnel: riding on %.0fu before crossing %.0fu over", ahead, lat)) }
				if (t - m.fxWait > 20.0) { SoloBotMoveFail("funnel_stuck", "봇: 다른 유도 터널로 못 갈아탐"); return }
				m.fpT = t   // (the crossing's own time starts once it goes across)
				return
			}
		}
		if (t - m.fpT > 5.0) { SoloBotMoveFail("funnel_stuck", "봇: 다른 유도 터널로 못 갈아탐"); return }
		if (loc != null && loc.d < SOLO_FUNNEL_R + 4) SoloFunnelStep(m, x.to)   // still in the first one
		else {   // across the open air (air control), slowing down onto the other beam's axis
			local vd = SoloFlat(x.to - c) * 4.0
			if (vd.Length() > 230.0) vd = SoloNorm(vd) * 230.0
			SoloBotVel(vd)
		}
		return
	}
	if ("deck" in w && (m.fp == "out" || m.fp == "deckwalk")) { SoloBotFunnelDeckTick(t, m, wp, w, o, v, loc); return }
	if (m.fp == "out") {
		local T = ("fpQ" in m ? m.fpQ : w.Q), d = SoloFlat(T - o)
		// (before the centre test below: a body pinned off the axis is still held - mp_coop_tbeam_redirect, centre 61u
		// off it against a hole's rim, went straight on to "down" and out over the pit)
		if (!(SoloOnGround(bot) && fabs(o.z - T.z) < 24) && !SoloFunnelOutReady(t, m, c, T)) return
		if (loc == null || loc.d > SOLO_FUNNEL_R + 2) { m.fp = "down"; return }
		// standing on the floor below already (a beam just above the floor still "holds" a body standing there)
		if (SoloOnGround(bot) && v.z > -1 && fabs(o.z - T.z) < 24) { m.fp = "down"; return }
		if (t - m.fpT > 4.0) { SoloBotMoveFail("funnel_stuck", "봇: 유도 터널에서 못 나옴"); return }
		// out toward the exit: sideways, and down when the floor is below (mp_coop_tbeam_redirect: in a doorway the sides
		// were the door frame; the floor was 28u under the feet)
		SoloFunnelStep(m, T + Vector(0, 0, 36))
		return
	}
	// down: steer onto the exit floor, done once standing near it. (Standing = a floor right under the feet: SoloOnGround
	// also says yes to a body hanging still in the air - held against a ceiling at a beam's edge, mp_coop_tbeam_end: it
	// "walked" there and never came down. Hanging still off the ground: step down toward the floor.)
	// down onto repulsion gel for the rebound the plan goes on with (report 62): thrown back up, the gel waypoint flies on
	local nx = m.k + 1 < m.path.len() ? m.path[m.k + 1] : null
	if (nx != null && nx.type == "gel" && "gel" in nx && nx.gel != null && "rebound" in nx.gel && nx.gel.rebound &&
		v.z > 250 && SoloFlat(wp.pos - o).Length() < 64 && o.z - wp.pos.z < 120) {
		m.k++; m.wpT0 = t; m.jumped = false
		m.gelMove <- { k = m.k, launched = t, run = null, bounceT = t }
		SoloLog(format("gel: rebound off %s at vz %.0f toward %s", SoloVecStr(wp.pos), v.z, SoloVecStr(nx.pos)))
		return
	}
	local grounded = SoloFindFloor(o.x, o.y, o.z + 4, o.z - 8) != null
	if (!grounded && !SoloFunnelOutReady(t, m, c, wp.pos)) return
	if (!grounded && fabs(v.z) < 20) { SoloFunnelStep(m, wp.pos + Vector(0, 0, 36)); return }
	// standing on another floor right over / under the exit floor (out of the beam too early or too late): nothing below
	// takes it on from here - it stood still until the ride's 25 s ran out (mp_coop_tbeam_maze: 512u over the exit)
	if (grounded && fabs(o.z - wp.pos.z) >= 40 && SoloFlat(wp.pos - o).Length() < 64) {
		if (!("fdT" in m) || m.fdK != m.k) { m.fdT <- t; m.fdK <- m.k }
		else if (t - m.fdT > 0.8) { SoloBotFunnelReplan(m, m.fpW, format("came down %.0fu off the exit floor at %s", o.z - wp.pos.z, SoloVecStr(o))); return }
	}
	if (grounded && fabs(o.z - wp.pos.z) < 40 && SoloFlat(wp.pos - o).Length() < 64) {
		m.k++; m.wpT0 = t; m.jumped = false
		if (m.k >= m.path.len()) SoloBotMoveDone(true, m.onDone == null ? "봇 도착" : "")
		return
	}
	if (v.z < 0 && o.z - wp.pos.z > 8) {
		local tl = SoloFallTime(v.z, o.z - wp.pos.z)
		if (tl > 0.08) {
			SoloBotAirSteer(wp.pos, 0)
		}
	} else if (grounded) {
		local want = SoloNorm(SoloFlat(wp.pos - o)) * SOLO_WALK_SPEED
		SoloBotVel(Vector(want.x, want.y, v.z))
	}
}

// Native, before stepping out of a level beam toward T: out over the side only where there is a floor under it.
// mp_coop_tbeam_redirect: the bot hung with its head against the rim of a round hole the beam runs through, the exit
// floor on the far side of the wall - it stepped out sideways over the pit in front of the wall and fell to its death.
// So: while T is still ahead along the flow, ride on with no key (the beam centres the body); held up on the way
// (the rim), look down along the flow and hold W to sink the body a little under the axis - no lower than
// SOLO_FUNNEL_SINK, still well inside the beam - so it fits through; once T is abeam, out only over a floor.
::SOLO_FUNNEL_SINK <- 10.0
::SOLO_FUNNEL_OUT_LATE <- 192.0   // how far past the target a way out may still begin (no floor beside the beam before)
::SoloFunnelOutReady <- function(t, m, c, T) {
	if ("fpGo" in m && m.fpGoK == m.k) return true
	local hold = SoloFunnelHolding(Solo.bot)
	if (hold == null) return true   // not in a beam (any more): nothing to step out of
	local sg = hold.seg, f = sg.f
	if (fabs(f.z) > 0.5) { m.fpGo <- true; m.fpGoK <- m.k; return true }   // vertical beam: out sideways as before
	local d = T + Vector(0, 0, 36) - c, ahead = SoloDot(d, f), latv = SoloFlat(d - f * ahead), lat = latv.Length()
	if (ahead > lat * 0.75 + 8.0) {
		if (!("foT" in m) || m.foK != m.k) { m.foT <- t; m.foK <- m.k; m.foA <- hold.along; m.foAT <- t; SoloLog(format("funnel: riding on %.0fu before getting out %.0fu over (centre %.0fu off the axis)", ahead, lat, hold.d)) }
		if (t - m.foT > 20.0) { SoloBotMoveFail("funnel_stuck", "봇: 유도 터널에서 내릴 곳까지 못 감"); return false }
		m.fpT = t   // (the way out's own time starts once it goes out)
		if (hold.along > m.foA + 4) { m.foA = hold.along; m.foAT = t }
		// back onto the axis (a body pinned off it at a rim stays there), and once held up a little under it
		local axis = sg.s + f * SoloDot(c - sg.s, f), held = t - m.foAT
		if (held > 4.0) { SoloLog("funnel: held up at along " + hold.along + " - staying in the beam"); SoloBotMoveFail("funnel_stuck", "봇: 유도 터널 안에서 막힘"); return false }
		local sink = held > 0.5 ? SOLO_FUNNEL_SINK : 0.0
		if (held > 0.5 && !("foSink" in m)) { m.foSink <- true; SoloLog(format("funnel: held up at along %.0f at %s - sinking under the axis", hold.along, SoloVecStr(c))) }
		local off = axis - Vector(0, 0, sink) - c
		off -= f * SoloDot(off, f)
		if (off.Length() > 3.0) SoloFunnelLookPush(off + f * (off.Length() < 24.0 ? 24.0 : off.Length()))
		return false
	}
	// straight down out of it (SoloFunnelExits): the floor under the beam was found when the way was planned
	if ("fpW" in m && m.fpW != null && "down" in m.fpW) { m.fpGo <- true; m.fpGoK <- m.k; return true }
	local side = lat > 1.0 ? latv * (1.0 / lat) : SoloNorm(Vector(-f.y, f.x, 0))
	local P = c + side * (SOLO_FUNNEL_R + 24.0)
	// (as deep as SoloFunnelExits plans a way out: no fall damage - mp_coop_tbeam_polarity2 planned the drop into the pit
	// beside the beam and this check, 200u deep, then refused it)
	local fl = SoloFindFloor(P.x, P.y, c.z - 30.0, c.z - 36.0 - SOLO_MAX_DROP)
	if (fl == null || SoloInHazard(fl)) {
		// not yet: ride on while the floor may still come up beside the beam, as the change across waits for its place
		// (mp_coop_tbeam_polarity3: a pit runs beside the beam up to the button's floor - the way out began 200u before
		// the button, over the pit, and the move was given up; pinged again once past it, it got off fine). Given up
		// only once the target is well behind or the ride stops (the beam's end against a wall).
		if (!("fnT" in m) || m.fnK != m.k) {
			m.fnT <- t; m.fnK <- m.k; m.fnA <- hold.along; m.fnAT <- t
			SoloLog("funnel: no floor beside the beam at " + SoloVecStr(P) + " yet - riding on to one")
			SoloHud("봇: 내릴 바닥까지 타고 감", 1.2)
		}
		if (hold.along > m.fnA + 4) { m.fnA = hold.along; m.fnAT = t }
		if (ahead > -SOLO_FUNNEL_OUT_LATE && t - m.fnAT < 1.5 && t - m.fnT < 20.0) { m.fpT = t; return false }
		SoloLog(format("funnel: no floor beside the beam at %s (target %.0fu %s) - staying in it", SoloVecStr(P), fabs(ahead), ahead < 0 ? "behind" : "ahead"))
		SoloBotMoveFail("no_floor", "봇: 유도 터널 옆에 내릴 바닥이 없음")
		return false
	}
	m.fpGo <- true; m.fpGoK <- m.k
	return true
}
// Inside a beam: turn the real view along `dir` and hold forward (only the part across the flow moves the body).
// The head turns again ("cmd2 setang") only on a change of a few degrees.
::SoloFunnelLookPush <- function(dir) {
	local n = SoloNorm(dir), flat = sqrt(n.x * n.x + n.y * n.y)
	local yaw = atan2(n.y, n.x) * 180.0 / PI, pitch = -atan2(n.z, flat) * 180.0 / PI
	local d = SoloDrive, t = Time()
	if (!("lookPitch" in d)) d.lookPitch <- 0.0
	local dy = fabs(yaw - d.lookYaw); if (dy > 180.0) dy = 360.0 - dy
	if (dy > 3.0 || fabs(pitch - d.lookPitch) > 3.0 || t - d.lookT > 1.0) {
		d.lookYaw = yaw; d.lookPitch = pitch; d.lookT = t
		SoloBotCmd(format("setang %.1f %.1f 0", pitch, yaw))
	}
	SoloBotDrive(SOLO_DRIVE_KEY, 0.0, 0, 999.0, 0.0)
}

// Finish the approach without modifying the velocity supplied by the beam.
::SoloBotFinishFunnelRide <- function(move, message) {
	SoloBot.move = null
	::SoloFunnelHang.ordered = true   // (the player asked for this ride: a hang on it is worth a word, SoloFunnelHangTick)
	SoloHud(message, 1.2)
	if (move != null && move.onDone != null) move.onDone(true)
}

// Change into the pinged beam the way a partner takes "switch to that one over there": ride on to where the two beams
// pass closest (SoloFunnelEdges, as the path search changes funnels) and go across there - the ping needs no timing
// (mp_coop_tbeam_polarity2: the turn from the level beam into the vertical one is hard to see; a stacked pair of funnel
// pings, too). Past that spot: across from here if the other beam is in reach, else say why (a beam has no way back).
::SoloBotFunnelCross <- function(inf, chain, seg) {
	local c = Solo.bot.GetOrigin() + Vector(0, 0, 36)
	// Always a change across, never "ride on": a funnel ping while riding means "switch to that one", even when the
	// ridden chain reaches that beam later by itself. Riding on can lead somewhere the change avoids
	// (mp_coop_tbeam_polarity2, reversed: on through the portal, then down the vertical beam from its top).
	// The best place to change ahead on this beam:
	local pick = null, score = 0.0
	foreach (X in SoloFunnelEdges()) {
		if (X.chain[0].ent != inf.chain[0].ent) continue   // (chains are rebuilt per call: compare by entity)
		foreach (xf in X.xfers) {
			if (xf.seg != seg.ent || xf.from < inf.along + 16) continue
			local sc = xf.d + (xf.from - inf.along) * 0.05   // (the closest pass; a nearer one breaks a near tie)
			if (pick == null || sc < score) { pick = xf; score = sc }
		}
	}
	SoloPathCancel()
	if (pick != null) {
		SoloLog(format("funnel: change into the pinged funnel at along %.0f (now %.0f, %.0fu across) toward %s", pick.from, inf.along, pick.d, SoloVecStr(pick.to)))
		SoloHud(pick.from - inf.along > 120 ? "봇: 가까워지면 갈아탐" : "봇: 다른 유도 터널로 갈아탐", 1.2)
		local w = { funnel = true, chain = inf.chain, a1 = pick.from, Q = pick.to, xfer = { funnel = true, chain = chain, seg = seg, a1 = null, Q = pick.to, to = pick.to } }
		SoloBotFollow([{ pos = Solo.bot.GetOrigin(), type = "walk", portal = null }, { pos = pick.to, type = "funnel", portal = w }], pick.to, null)
		SoloBot.move.k = 1
		return
	}
	// passed it already: across from here, if the other beam is in reach (as SoloFunnelEdges judges a change)
	local q = SoloDot(c - seg.s, seg.f)
	if (q < 16) q = 16.0
	if (q > seg.len - 16) q = seg.len - 16
	local best = seg.s + seg.f * q, d = (best - c).Length()
	if (d >= SOLO_FUNNEL_R * 2 + 140 || SoloTrace(c, best, SoloIgnore()).hit) {
		SoloLog(format("funnel: no change into the pinged funnel - passed the place, %.0fu away now", d))
		SoloHud(SoloBriefMsg("funnel_passed", "봇: 갈아탈 곳을 이미 지나침"), 1.5)
		return
	}
	SoloLog("funnel: change into the pinged funnel toward " + SoloVecStr(best))
	SoloHud("봇: 다른 유도 터널로 갈아탐", 1.0)
	local w = { funnel = true, chain = inf.chain, a1 = inf.along, Q = best, xfer = { funnel = true, chain = chain, seg = seg, a1 = null, Q = best, to = best } }
	SoloBotFollow([{ pos = Solo.bot.GetOrigin(), type = "walk", portal = null }, { pos = best, type = "funnel", portal = w }], best, null)
	SoloBot.move.k = 1
}

// ---- a move ping through a funnel: get in and ride it. The ping ray passes the beam (it is not solid): the point on
// the ray closest to an axis, within the radius, before the ping point.
::SoloPingFunnel <- function(sig) {
	local eye = Solo.human.EyePosition(), v = sig.pos - eye, dist = v.Length()
	if (dist < 32) return null
	local dir = v * (1.0 / dist)
	foreach (ch in SoloFunnelChains()) foreach (sg in ch) {
		// the game's own ping stops on the funnel's surface (mp_coop_tbeam_redirect: the ping point was on the beam's
		// side, normal facing out of it): the ping point itself next to an axis
		local pa = SoloDot(sig.pos - sg.s, sg.f)
		// (its normal points out of the beam: a floor under a low beam is as close, but its normal points at the axis)
		local off = sig.pos - (sg.s + sg.f * pa)
		if (pa >= 0 && pa <= sg.len && off.Length() < SOLO_FUNNEL_R + 10 && (off.Length() < 1 || SoloDot(SoloNorm(sig.normal), SoloNorm(off)) > 0.3)) { ::SoloPingFunnelSeg = sg; return ch }
		// or the line of sight passed through the beam - not when the human is in that beam itself: the line then starts
		// inside it, and every ping counted as one on the funnel (mp_coop_tbeam_maze: pinged while riding it, the bot
		// went for the funnel instead of the floor)
		local ea = SoloDot(eye - sg.s, sg.f)
		if (ea >= -16 && ea <= sg.len + 16 && (eye - (sg.s + sg.f * ea)).Length() < SOLO_FUNNEL_R + 16) continue
		local w0 = eye - sg.s, b = SoloDot(dir, sg.f), d = SoloDot(dir, w0), e = SoloDot(sg.f, w0)
		local den = 1.0 - b * b
		if (den < 0.0001) continue
		local tr = (b * e - d) / den, ta = (e - b * d) / den
		if (tr < 0 || tr > dist - 16 || ta < 0 || ta > sg.len) continue
		local gap = ((eye + dir * tr) - (sg.s + sg.f * ta)).Length()
		if (gap < SOLO_FUNNEL_R - 10) { ::SoloPingFunnelSeg = sg; return ch }
	}
	return null
}
::SoloPingFunnelSeg <- null   // the segment SoloPingFunnel found (a chain's parts are separate beams through portals)

// The dedicated menu already has a native beam hit. Match its surface point to the active segment,
// even while the human rides the beam or the client flips the underside's normal.
::SoloDirectFunnelPing <- function(pos) {
	local chain = null, best = 12.0
	foreach (ch in SoloFunnelChainsEx(true)) foreach (sg in ch) {
		local along = SoloDot(pos - sg.s, sg.f)
		if (along < -4 || along > sg.len + 4) continue
		local off = pos - (sg.s + sg.f * along)
		local error = fabs(off.Length() - SOLO_FUNNEL_R)
		if (error >= best) continue
		best = error
		chain = ch
		::SoloPingFunnelSeg = sg
	}
	if (chain != null) SoloFunnelUnmark(chain)
	return chain
}

// A vertical beam can catch the bot below the takeoff ledge, so the landing point need not have a floor.
::SoloFunnelCanLeap <- function(p, sg) {
	local d = SoloFlat(sg.s - p), gap = d.Length() - (SOLO_FUNNEL_R - 10.0)
	if (gap <= 0 || gap > 290 || p.z + 36 > sg.s.z + sg.len + 100) return false
	local dir = SoloNorm(d), side = Vector(-dir.y, dir.x, 0) * SOLO_HALF
	local duration = gap / SOLO_FUNNEL_LEAP_SPEED, last = p
	local steps = ceil(gap / 24.0).tointeger()
	for (local i = 1; i <= steps; i++) {
		local t = duration * i / steps
		local q = p + dir * (t * SOLO_FUNNEL_LEAP_SPEED) + Vector(0, 0, SOLO_JUMP_SPEED * t - 0.5 * SOLO_GRAVITY * t * t)
		if (SoloInHazard(q)) return false
		foreach (z in [4.0, SOLO_KNEE, SOLO_HEAD]) {
			local lift = Vector(0, 0, z), a = last + lift, b = q + lift
			if (SoloSegmentBlocked(a, b) || SoloSegmentInEntSolid(a, b, 0.0)) return false
			foreach (off in [Vector(0, 0, 0), side, side * -1])
				if (SoloTrace(a + off, b + off, SoloIgnore()).hit) return false
		}
		last = q
	}
	return last.z + 36 >= sg.s.z + 8 && last.z + 36 <= sg.s.z + sg.len - 8
}

::SoloBotRideFunnel <- function(chain) {
	local sg = ::SoloPingFunnelSeg
	// getting in from a floor: only where the flow carries the body into the pinged beam - not a later part of the chain
	// past it (mp_coop_tbeam_polarity2: pinged the vertical beam, the fallback rode the level beam it feeds instead)
	local upto = chain
	if (sg != null) {
		local cut = []
		foreach (x in chain) { cut.append(x); if (x.ent == sg.ent) { upto = cut; break } }
	}
	if (sg != null && fabs(sg.f.z) > 0.99 && SoloSettled() && SoloFunnelInside(Solo.bot) == null) {
		local from = SoloBotFloor(), goal = Vector(sg.s.x, sg.s.y, from.z)
		SoloBot.move = null
		SoloBot.pending = null
		SoloBot.doorWait = null
		SoloHud("봇: 유도 터널 타러 감", 1.2)
		::SoloPathFunnelGoalNext = sg.ent   // (or ride another beam and change into this one: SoloPathFunnels)
		SoloPathStart(from, goal, function(path, partial) : (upto, goal, sg) {
			if (path == null) { SoloBotRideFunnelFromFloor(upto); return }
			SoloBotFollow(path, goal, function(ok) : (upto, sg) {
				if (ok) return
				// failed while riding another beam on the way: change into the pinged one from here, as a partner would
				local inf = SoloFunnelInside(Solo.bot)
				if (inf == null) SoloBotRideFunnelFromFloor(upto)
				else if (inf.seg.ent != sg.ent) SoloBotFunnelCross(inf, upto, sg)
			})
		}, function(p) : (chain, sg) {
			if (!SoloFunnelCanLeap(p, sg)) return null
			return { pos = p, type = "funnel", portal = { funnel = true, chain = chain, a1 = null, leapSeg = sg, fallback = true } }
		})
		return
	}
	SoloBotRideFunnelFromFloor(upto)
}

::SOLO_FUNNEL_BOARD_PROBES <- 160   // boarding spots: floor probes per order, under the script time limit
::SoloBotRideFunnelFromFloor <- function(chain) {
	// where to get in from: floor spots from which the beam can be reached, nearest to the bot first (height counts
	// double); tried in turn when the way to one is not found (mp_coop_tbeam_polarity: the nearest was up on something
	// the bot could not get onto, and it gave up)
	// The pinged beam comes first: a spot that gets in there wins over a nearer one on an earlier part of the chain
	// (mp_coop_tbeam_redirect: pinged the level beam out of the wall portal, which can be jumped into; the bot walked
	// to the vertical beam feeding it instead). The earlier parts are the fallback, ridden on into the pinged one.
	local ping = (chain.len() > 1 && ::SoloPingFunnelSeg != null && chain[chain.len() - 1].ent == ::SoloPingFunnelSeg.ent) ? [chain[chain.len() - 1]] : null
	local from = SoloBotFloor(), list = []
	// Probe points nearest to the bot first, and only so many: every point of a long chain in one call ran into the
	// script time limit (SQQuerySuspend) and killed the order (mp_coop_tbeam_end: the follow's ride into the level beam
	// out of the wall portal, fed by the vertical one - ~3300u of beam, ~870 floor probes; the bot stood and watched).
	// A floor found at a probe lies within 200u of it in height, so the flat distance bounds its cost from below; the
	// far spots are left to SoloBotRideFunnelSearch.
	local probes = [], offs = [Vector(0, 0, 0)]
	foreach (r in [48.0, 100.0, 160.0, 210.0]) foreach (d in SOLO_DIRS) offs.append(d * r)   // (far ones: leap in from a ledge)
	foreach (sg in chain) {
		for (local a = 0.0; a <= sg.len; a += 64.0) {
			local A = sg.s + sg.f * a
			// (under it, or on a ledge beside it - also one above it, to step off into it)
			foreach (off in offs) {
				local P = A + off
				local dz = fabs(A.z - from.z) - 200.0
				probes.append({ p = P, lb = SoloFlat(P - from).Length() + (dz > 0 ? dz * 2.0 : 0.0) })
			}
		}
	}
	probes.sort(function(x, y) { return x.lb < y.lb ? -1 : (x.lb > y.lb ? 1 : 0) })
	local evals = 0, hitN = 0
	foreach (pr in probes) {
		if (evals >= SOLO_FUNNEL_BOARD_PROBES || hitN >= 12 || (ping == null && list.len() >= 12)) {
			SoloLog("funnel ping: boarding search capped (" + evals + " of " + probes.len() + " probes, " + list.len() + " spots)")
			break
		}
		evals++
		local A = pr.p
		local F = SoloFindFloor(A.x, A.y, A.z + 200, A.z - 200)
		if (F == null || SoloInHazard(F) || SoloFunnelEntry(chain, F) == null) continue
		// room for the body (not flush against a wall)
		local roomy = true
		foreach (d in [Vector(18, 0, 0), Vector(-18, 0, 0), Vector(0, 18, 0), Vector(0, -18, 0)])
			if (SoloTrace(F + Vector(0, 0, 20), F + Vector(0, 0, 20) + d, SoloIgnore()).hit) roomy = false
		if (!roomy) continue
		local hit = ping != null && SoloFunnelEntry(ping, F) != null
		if (hit) hitN++
		list.append({ pos = F, hit = hit, cost = SoloFlat(F - from).Length() + fabs(F.z - from.z) * 2.0 })
	}
	list.sort(function(x, y) {
		if (x.hit != y.hit) return x.hit ? -1 : 1
		return x.cost < y.cost ? -1 : (x.cost > y.cost ? 1 : 0)
	})
	// Sampling under the beam can miss the bot's floor when another floor lies above it.
	if (SoloOnGround(Solo.bot) && !SoloInHazard(from)) {
		if (ping != null && SoloFunnelEntry(ping, from) != null) list.insert(0, { pos = from, hit = true, cost = 0.0 })
		else if (SoloFunnelEntry(chain, from) != null) {
			local at = 0
			while (at < list.len() && list[at].hit) at++
			list.insert(at, { pos = from, hit = false, cost = 0.0 })
		}
	}
	SoloHud("봇: 유도 터널 타러 감", 1.2)
	// and spots under the beam that only a jump on repulsion gel gets in from (report 63): asked of the paint first
	SoloFunnelGelSpots(chain, ping, from, function(gels) : (chain, ping, list) {
		foreach (x in gels) list.append(x)
		list.sort(function(x, y) {
			if (x.hit != y.hit) return x.hit ? -1 : 1
			return x.cost < y.cost ? -1 : (x.cost > y.cost ? 1 : 0)
		})
		SoloBotRideFunnelPick(chain, ping, list)
	})
}
::SoloBotRideFunnelPick <- function(chain, ping, list) {
	// (up to 5 spots on the pinged beam, then up to 5 more on the chain)
	local picks = [], hits = 0, rest = 0
	foreach (c in list) {
		if (c.hit ? hits >= 5 : rest >= 5) continue
		local far = true
		foreach (p in picks) if ((p.pos - c.pos).Length() < 96) far = false
		if (!far) continue
		picks.append({ pos = c.pos, chain = c.hit ? ping : chain, gel = "gel" in c })
		if (c.hit) hits++
		else rest++
	}
	if (hits > 0) SoloLog("funnel ping: " + hits + " spots get straight into the pinged beam")
	SoloBotRideFunnelTry(chain, picks, 0)
}

// Floor spots under a level beam, higher overhead than a plain jump reaches but in reach of a jump on repulsion gel
// (SOLO_FUNNEL_GEL_JUMP): the nearest few, their paint asked of the plugin in one batch; done(spots) gets the ones on
// repulsion gel (none when there is no gel on the map or no answer).
::SOLO_FUNNEL_GEL_PROBES <- 12   // (two bits each in the answer's mask)
::SoloFunnelGelProbe <- null
::SoloFunnelGelSpots <- function(chain, ping, from, done) {
	::SoloFunnelGelProbe = null
	if (!SoloGelAvailable()) { done([]); return }
	local cands = [], seen = {}
	foreach (sg in chain) {
		if (fabs(sg.f.z) > 0.7) continue   // (a vertical beam is not overhead)
		local hit = ping != null && sg.ent == ping[0].ent
		local side = SoloNorm(Vector(-sg.f.y, sg.f.x, 0))
		for (local a = 24.0; a <= sg.len - 24; a += 32.0) {
			local A = sg.s + sg.f * a
			foreach (k in [0.0, 24.0, -24.0]) {
				local P = A + side * k
				local F = SoloFindFloor(P.x, P.y, A.z - SOLO_FUNNEL_R, A.z - SOLO_FUNNEL_GEL_JUMP - 36)
				if (F == null) continue
				local rise = A.z - (F.z + 36)
				if (rise < SOLO_FUNNEL_JUMP || rise >= SOLO_FUNNEL_GEL_JUMP || SoloInHazard(F)) continue
				local key = SoloKey(F)
				if (key in seen) continue
				seen[key] <- true
				// straight up into it (the body's top, not only its centre) and room for the body
				if (SoloTrace(F + Vector(0, 0, 36), A, SoloIgnore()).hit || SoloTrace(F + Vector(0, 0, 72), A, SoloIgnore()).hit) continue
				local roomy = true
				foreach (d in [Vector(18, 0, 0), Vector(-18, 0, 0), Vector(0, 18, 0), Vector(0, -18, 0)])
					if (SoloTrace(F + Vector(0, 0, 20), F + Vector(0, 0, 20) + d, SoloIgnore()).hit) roomy = false
				if (!roomy) continue
				// (a little dearer than the same spot by a plain jump: the bounce can miss)
				cands.append({ pos = F, hit = hit, gel = true, cost = SoloFlat(F - from).Length() + fabs(F.z - from.z) * 2.0 + 60.0 })
			}
		}
	}
	if (cands.len() == 0) { done([]); return }
	cands.sort(function(x, y) {
		if (x.hit != y.hit) return x.hit ? -1 : 1
		return x.cost < y.cost ? -1 : (x.cost > y.cost ? 1 : 0)
	})
	if (cands.len() > SOLO_FUNNEL_GEL_PROBES) cands.resize(SOLO_FUNNEL_GEL_PROBES)
	local g = { id = 0, pending = [], sent = Time() }
	::SoloFunnelGelProbe = { g = g, cands = cands, done = done }
	SoloGelSend(g, Time(), cands)
	SoloLater(0.6, function() : (g) {
		local p = ::SoloFunnelGelProbe
		if (p == null || p.g != g) return
		::SoloFunnelGelProbe = null
		SoloLog("funnel ping: no answer about the paint under the beam - plain jumps only")
		p.done([])
	})
}
::SoloFunnelGelProbeDone <- function(id, mask) {
	local p = ::SoloFunnelGelProbe
	if (p == null || p.g.id != id) return
	::SoloFunnelGelProbe = null
	local out = []
	foreach (i, c in p.cands) if (((mask >> (i * 2)) & 1) != 0) out.append(c)
	SoloLog("funnel ping: " + out.len() + " of " + p.cands.len() + " spots under the beam have repulsion gel to jump in from")
	p.done(out)
}
::SoloBotRideFunnelTry <- function(chain, picks, i) {
	if (i >= picks.len()) { SoloBotRideFunnelSearch(chain); return }
	local best = picks[i].pos, ch = picks[i].chain, gel = picks[i].gel
	SoloLog("funnel ping: get in from " + SoloVecStr(best) + " (spot " + (i + 1) + " of " + picks.len() + (ch.len() < chain.len() ? ", pinged beam" : "") + (gel ? ", a jump on the gel" : "") + ")")
	::SoloReplanBudget = 1
	// a way that ends short of the spot will do where the beam can be got into right there (report 70/71: the spot at a
	// wall hole the beam runs through, 27u past the search's last point; the bot got in from that point once it was
	// tried, 18s later, by SoloBotRideFunnelSearch). Not for a spot on gel: that jump is only known from the spot itself.
	local pok = gel ? null : function(last) : (ch, best) {
		if ((last - best).Length() > 96 || SoloFunnelEntry(ch, last) == null) return null
		return { pos = last, type = "funnel", portal = { funnel = true, chain = ch, a1 = null, Q = last, fallback = true, gelJump = false } }
	}
	SoloBotGoToThen(best, [{ pos = best, type = "funnel", portal = { funnel = true, chain = ch, a1 = null, Q = best, fallback = true, gelJump = gel, partialOk = pok } }],
		function(ok) : (chain, picks, i) { if (!ok && SoloFunnelInside(Solo.bot) == null) SoloBotRideFunnelTry(chain, picks, i + 1) })
}

// The sampled spots can all land on a higher or disconnected floor. Look for a boarding
// waypoint on a floor the bot can actually reach, using the closest beam point as a guide.
::SoloBotRideFunnelSearch <- function(chain) {
	local from = SoloBotFloor(), guide = null, best = null
	foreach (sg in chain) {
		local a = SoloDot(from - sg.s, sg.f)
		local p = sg.s + sg.f * (a < 0 ? 0 : (a > sg.len ? sg.len : a))
		local d = (p - from).Length()
		if (best == null || d < best) { best = d; guide = p }
	}
	SoloBot.move = null
	SoloBot.pending = null
	SoloBot.doorWait = null
	SoloLog("funnel ping: searching reachable entry near " + SoloVecStr(guide))
	SoloPathStart(from, guide, function(path, partial) {
		if (path == null) { SoloHud(SoloBriefMsg("funnel_no_path", "봇: 유도 터널까지 갈 길을 못 찾음"), 1.5); return }
		SoloBotFollow(path, path[path.len() - 1].pos, null)
	}, function(p) : (chain) {
		if (SoloFunnelEntry(chain, p) == null) return null
		return { pos = p, type = "funnel", portal = { funnel = true, chain = chain, a1 = null, Q = p } }
	})
}

// (No getting off by itself while riding with nothing to do: hanging at the end of a beam - against a button, or
// while the player thinks - can be exactly what is wanted. Only a move order gets it out: SoloBotFunnelTick.)

// Hanging still, with nothing to do, against the portal a beam runs on through: the beam goes on, the body does not.
// (Report 59, a Workshop map: the bot stood on a light bridge in a beam's column, its new ceiling portal made the beam
// rise through it into a floor portal under a grate - the game puts no body out under a grate, the bot hung pressed
// under the ceiling portal, and the player waited for it to come through.) It stays (see above) and says why once.
// In chat only on a ride the player ordered (`ordered`: SoloBotFinishFunnelRide, until the bot is out of the beams or
// swapped); a body the beam just took along gets the HUD line and the log. (Report 74, a Workshop map: the player had
// the bot shoot the ceiling portal over the two of them - the reversed beam lifted both, as the player wanted, and
// while the bot hung at the top making a light bridge to step off on, the chat said "a grate over the exit portal,
// the funnel can't take me through", about a ride nobody had asked for.)
::SOLO_FUNNEL_HANG_SAY <- 1.5   // hanging this long first (a body passing through stops for a moment, too)
::SoloFunnelHang <- { t = 0.0, p = null, said = false, ordered = false }
::SoloFunnelHangTick <- function(t) {
	local h = ::SoloFunnelHang
	local bot = Solo.bot
	local p = null, q = null
	if (h.ordered && (bot == null || !bot.IsValid() || (!SoloBotOrderGoesOn() && SoloFunnelInside(bot) == null))) h.ordered = false
	if (Solo.ready && bot != null && bot.IsValid() && !SoloBotOrderGoesOn() && bot.GetVelocity().Length() < 20) {
		local inf = SoloFunnelInside(bot)
		if (inf != null) {
			local sg = inf.seg, c = bot.GetOrigin() + Vector(0, 0, 36)
			// the body's front reaches the segment's far end (a rising beam: its head at the ceiling portal)
			local left = sg.len - SoloDot(c - sg.s, sg.f), front = fabs(sg.f.z) > 0.7 ? 36.0 : 16.0
			if (left < front + 24) {
				local e = sg.s + sg.f * sg.len
				foreach (pp, k in SoloPortal.info) {
					if (!k.open || !pp.IsValid() || (pp.GetOrigin() - e).Length() > 48) continue
					local qq = SoloPortalOfGroup(k.group, 1 - k.idx)
					if (qq == null || !qq.IsValid() || !SoloPortal.info[qq].open) continue
					p = pp; q = qq; break
				}
			}
		}
	}
	if (p == null) { h.t = 0.0; h.p = null; h.said = false; return }
	if (h.p != p) { h.p = p; h.t = t; h.said = false; return }
	if (h.said || t - h.t < SOLO_FUNNEL_HANG_SAY) return
	h.said = true
	local qo = q.GetOrigin(), grate = q.GetForwardVector().z > 0.5 && SoloFloorPortalCovered(qo)
	SoloLog(format("funnel: hanging at portal %s, the beam goes on out of %s at %s but the body does not%s - staying%s", p.tostring(),
		q.tostring(), SoloVecStr(qo), grate ? " (something solid over that floor portal's mouth, a grate?)" : "",
		h.ordered ? "" : " (a ride nobody ordered: no chat)"))
	SoloHud("봇: 유도 터널이 포털을 못 지나감", 1.5)
	if (h.ordered) SoloBrief(grate ? "funnel_exit_grate" : "funnel_exit_blocked")
}
Solo.tickFns.append(SoloFunnelHangTick)

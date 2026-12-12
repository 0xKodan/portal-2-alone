// Portal tracking. Facts established in-game (tests/dbg_link.nut, dbg_color.nut):
//  - Every prop_portal entity belongs to a FIXED linkage group (1 = Atlas set, 2 = P-body set) and slot
//    (0 = primary, 1 = secondary). Its partner is the other slot of the same group.
//  - A portal gun controls the group given by its linkage id (change_portalgun_linkage_id changes which
//    group a gun moves; it never moves or regroups existing portal entities).
//  - A portal's colour comes from m_hFiredByPlayer: the CURRENT team of the player who last fired it.
//
// So we track:  portal -> { group, idx, open, placedAt, firer }
// and a player's portals are "group = SoloLinkageOf(player)".
//
// Attribution:
//  - our own shots (bot FirePortal input): SoloPortalExpect(player, idx) BEFORE firing -> pending.
//  - human shots: weapon_portalgun OnFiredPortal1/2 (real input only) arrive AFTER the portal moved; they
//    are matched to moves that already happened. A shot with no preceding move hit an invalid surface.
//    [AddOutput params must not contain commas - hence SoloOnGunFired0/1(self)]
//  - prop_portal OnFizzle -> open = false
// Portals are polled every tick; new entities are picked up within 0.1 s.
// NOTE: the game applies placement correction, so never verify a shot by crosshair distance alone.

::SoloPortal <- {
	info = {}       // portal -> { group, idx, open, placedAt, firer }
	pending = []    // { player, group, idx, t }  our own expected shots
	unmatched = []  // { portal, t }               moves waiting for a human shot event
	shots = []      // { shooter, group, idx, t }  human shot events waiting for a move (event order is not guaranteed)
	hooked = {}
	placedHooked = {}
	last = {}       // portal -> transform snapshot string
	lastScan = -100.0
}

// A gun's group is normally its player's colour (blue = 1, orange = 2), but the game sets it to the owner's entity index
// on pickup (see SoloGunOwnerCheck, which puts it back), and it may still drift. Scripts cannot read a gun's linkage id, so it is learned from the portal that
// actually moves after a shot (SoloGunGroupLearn). Our swap sets both linkages back to the colours and clears this.
::SoloGunGroup <- {}   // player -> learned group
::SoloLinkageOf <- function(player) {
	if (player in SoloGunGroup) return SoloGunGroup[player]
	return player.GetTeam() == 3 ? 1 : 2
}
::SoloGunGroupLearn <- function(player, group) {
	if (SoloLinkageOf(player) == group) return
	SoloGunGroup[player] <- group
	SoloLog("gun of " + player + " moves portal group " + group + " (map changed its linkage)")
}
::SoloPlayerOfGroup <- function(group) {
	if (SoloLinkageOf(Solo.human) == group) return Solo.human
	return Solo.bot
}

::SoloPortalsInit <- function() { SoloPortalsScan() }

// In multiplayer the game sets a gun's linkage to its OWNER'S ENTITY INDEX when the gun is picked up / given (server.dll,
// the writes of CWeaponPortalgun +0x604 next to "IsMultiplayer"): the human (entity 1) gets set 1, the bot (2) set 2,
// whatever colour they play. Right for the colours only while nobody has swapped. Calibration: the human, swapped to
// P-body, picked up the orange gun and got set 1 (Atlas's); after swapping back to Atlas the gun was "set" to 1 again
// and kept moving P-body's pair - the human's portal 2 came out red (F8 report 2026-12-01). So whenever a gun gets a
// new owner, put its linkage back to the owner's colour.
::SoloGunOwner <- {}   // gun -> the player it last had
::SoloGunOwnerCheck <- function(gun) {
	local o = SoloOwnerOfGun(gun)
	if (o == null || (o != Solo.human && o != Solo.bot)) return
	if (gun in SoloGunOwner && SoloGunOwner[gun] == o) return
	SoloGunOwner[gun] <- o
	if (o in SoloGunGroup) delete SoloGunGroup[o]
	SoloServerCmd((o == Solo.human ? "cmd1" : "cmd2") + " change_portalgun_linkage_id " + SoloLinkageOf(o))
	SoloLog("gun " + gun + " now held by " + o + ": linkage set to its colour, group " + SoloLinkageOf(o) + ", gun team " + gun.GetTeam() + " owner team " + o.GetTeam())
	// Each linkage change also stamps the open portals of that set with the gun's holder as firer: the pickup's own
	// linkage (the holder's entity index) and then ours. Calibration, human swapped to P-body (entity 1): picking up the
	// orange gun stamped Atlas's open portal 1 (set 1) with the human as firer - its team was mended but the client drew
	// it in its firer's colours, P-body's yellow (F8 report 2026-12-03). So once both commands are through, every open
	// portal's firer is made its set's owner again (its field now holds a player, so the plugin also learns the offset).
	SoloSysLater(0.2, function() {
		foreach (p, k in SoloPortal.info) if (k.open && p.IsValid()) SoloEnsureFirer(p)
	})
}
// A shot stamps the portal with the GUN's team (the outline's colour), and changing a gun's team re-stamps the portals
// it made. A gun keeps whatever team it had when picked up, so a held gun is kept on its holder's team.
// SoloTeamsFlipped: the two players' teams are swapped for a moment (a calibration pedestal gun's shot, mp_coop_start):
// owners read from the teams are wrong then, so neither guns nor portals are mended meanwhile.
::SoloTeamsFlipped <- false
::SoloGunTeamCheck <- function(gun, o) {
	if (::SoloTeamsFlipped || gun.GetTeam() == o.GetTeam()) return
	SoloLog("gun " + gun + " team " + gun.GetTeam() + " -> " + o.GetTeam() + " (holder " + o + ")")
	gun.SetTeam(o.GetTeam())
}

::SoloPortalsScan <- function() {
	local e = null
	while ((e = Entities.FindByClassname(e, "weapon_portalgun")) != null) {
		if (Solo.human != null && Solo.bot != null) {
			SoloGunOwnerCheck(e)
			local o = SoloOwnerOfGun(e)
			if (o == Solo.human || o == Solo.bot) SoloGunTeamCheck(e, o)
		}
		if (e in SoloPortal.hooked) continue
		SoloPortal.hooked[e] <- true
		EntFireByHandle(e, "AddOutput", "OnFiredPortal1 !self:RunScriptCode:SoloOnGunFired0(self):0:-1", 0, null, null)
		EntFireByHandle(e, "AddOutput", "OnFiredPortal2 !self:RunScriptCode:SoloOnGunFired1(self):0:-1", 0, null, null)
	}
	e = null
	while ((e = Entities.FindByClassname(e, "prop_portal")) != null) {
		if (!(e in SoloPortal.placedHooked)) {
			SoloPortal.placedHooked[e] <- true
			EntFireByHandle(e, "AddOutput", "OnPlacedSuccessfully !self:RunScriptCode:SoloOnPortalPlacedEvent(self):0:-1", 0, null, null)
		}
		if (e in SoloPortal.hooked) continue
		SoloPortal.hooked[e] <- true
		SoloPortal.last[e] <- SoloPortalKey(e)
		EntFireByHandle(e, "AddOutput", "OnFizzle !self:RunScriptCode:SoloOnPortalFizzled(self):0:-1", 0, null, null)
		if (e.GetOrigin().Length() > 1) SoloOnPortalPlaced(e)   // brand-new entity, already placed
	}
}

::SoloPortalKey <- function(p) {
	local o = p.GetOrigin(), a = p.GetAngles()
	return format("%.1f %.1f %.1f %.1f %.1f %.1f", o.x, o.y, o.z, a.x, a.y, a.z)
}

::SoloOwnerOfGun <- function(gun) {
	local o = gun.GetOwner()
	return o != null ? o : gun.GetMoveParent()
}

// Human shot event (real input only; arrives after the portal moved)
::SoloOnGunFired <- function(gun, idx) {
	local now = Time(), shooter = SoloOwnerOfGun(gun)
	if (shooter == null) return
	local group = SoloLinkageOf(shooter)
	// the event can come before this tick's poll has seen the move: look first, or the shooter's own portal looks
	// unmoved and the other player's portal placed just before is taken for it (calibration: the bot's portal 2 landed,
	// the human's portal 2 shot came in the same moment and "taught" that the human's gun moves Atlas's pair - Atlas's
	// portals were then the human's: outlined in P-body's colours and fizzled with the human)
	SoloPortalsPoll()
	// the known portal of this slot moved just now?
	local known = SoloPortalOf(shooter, idx)
	if (known != null && now - SoloPortal.info[known].placedAt < 0.6) { SoloPortal.info[known].firer = shooter; return }
	foreach (portal, k in SoloPortal.info) {
		if (k.idx != idx || k.group == group || now - k.placedAt >= 0.6) continue
		// placed by a shot of the other player's that we fired ourselves: not this shooter's
		if ("shotBy" in k && k.shotBy != shooter && now - k.shotAt < 0.6) continue
		SoloGunGroupLearn(shooter, k.group); k.firer = shooter; return
	}
	for (local i = SoloPortal.unmatched.len() - 1; i >= 0; i--) {
		local u = SoloPortal.unmatched[i]
		if (now - u.t > 0.6) continue
		SoloPortal.unmatched.remove(i)
		SoloPortal.info[u.portal] <- { group = group, idx = idx, open = true, placedAt = u.t, firer = shooter }
		SoloLog("portal " + u.portal + " = group " + group + " #" + idx + " (shot by " + shooter + ") at " + SoloVecStr(u.portal.GetOrigin()))
		return
	}
	// the move may still come (same frame / next tick): remember the shot very briefly
	SoloPortal.shots.append({ shooter = shooter, group = group, idx = idx, t = now })
}
::SoloOnGunFired0 <- function(gun) { SoloOnGunFired(gun, 0) }
::SoloOnGunFired1 <- function(gun) { SoloOnGunFired(gun, 1) }

// Our own shot about to happen
::SoloPortalExpect <- function(player, idx) {
	SoloPortal.pending.append({ player = player, group = SoloLinkageOf(player), idx = idx, t = Time() })
}

::SoloOnPortalPlaced <- function(portal) {
	local now = Time()
	SoloPortalOverlapClose(portal)
	if (portal in SoloPortal.info) {   // known entity: group/slot never change
		local k = SoloPortal.info[portal]
		k.open = true; k.placedAt = now
		for (local i = SoloPortal.pending.len() - 1; i >= 0; i--) {
			local p = SoloPortal.pending[i]
			if (p.idx != k.idx || now - p.t > 1.0) continue
			if (p.group != k.group) SoloGunGroupLearn(p.player, k.group)
			k.firer = p.player; k.shotBy <- p.player; k.shotAt <- now; SoloPortal.pending.remove(i)
		}
		SoloLog("portal " + portal + " = group " + k.group + " #" + k.idx + " at " + SoloVecStr(portal.GetOrigin()))
		SoloEnsureFirer(portal)
		return
	}
	local best = null, bi = -1
	foreach (i, p in SoloPortal.pending) {
		if (now - p.t > 2.0 || SoloPortalOfGroup(p.group, p.idx) != null) continue
		if (best == null || p.t >= best.t) { best = p; bi = i }
	}
	if (best != null) {
		SoloPortal.pending.remove(bi)
		SoloPortal.info[portal] <- { group = best.group, idx = best.idx, open = true, placedAt = now, firer = best.player, shotBy = best.player, shotAt = now }
		SoloLog("portal " + portal + " = group " + best.group + " #" + best.idx + " (our shot) at " + SoloVecStr(portal.GetOrigin()))
		SoloEnsureTeam(portal)
		return
	}
	// a human shot event that arrived just before this move?
	for (local i = SoloPortal.shots.len() - 1; i >= 0; i--) {
		local h = SoloPortal.shots[i]
		if (now - h.t > 0.3 || SoloPortalOfGroup(h.group, h.idx) != null) continue
		SoloPortal.shots.remove(i)
		SoloPortal.info[portal] <- { group = h.group, idx = h.idx, open = true, placedAt = now, firer = h.shooter }
		SoloLog("portal " + portal + " = group " + h.group + " #" + h.idx + " (shot by " + h.shooter + ", early event) at " + SoloVecStr(portal.GetOrigin()))
		SoloEnsureTeam(portal)
		return
	}
	SoloPortal.unmatched.append({ portal = portal, t = now })
}

// A portal entity shot again keeps the firer it was made with (the game sets it only then) - after a character swap
// that is the other player: the portal then fizzled with THAT player crossing a fizzler, and the outline seen through
// walls took that player's colour. Each time one is placed, its firer is made its group's owner (plugin; "0": whoever
// it is now - the script's record of it was what went wrong).
// The outline seen through walls takes its colour from the portal entity's own TEAM, which the shot copies from the
// GUN's team (not the player's): stamped with the other character's colour, it showed reversed (mp_coop_tbeam_polarity3).
// The swap now moves the guns' team too; this mends any portal that still came out with the wrong one.
::SoloEnsureTeam <- function(portal) {
	if (::SoloTeamsFlipped || !(portal in SoloPortal.info)) return
	local owner = SoloPlayerOfGroup(SoloPortal.info[portal].group)
	if (owner == null || !owner.IsValid() || portal.GetTeam() == owner.GetTeam()) return
	SoloLog("portal " + portal + " team " + portal.GetTeam() + " -> " + owner.GetTeam())
	portal.SetTeam(owner.GetTeam())
}
::SoloEnsureFirer <- function(portal) {
	SoloEnsureTeam(portal)
	if (::SoloTeamsFlipped || ::SoloSetFirerOK == false || !(portal in SoloPortal.info)) return
	local k = SoloPortal.info[portal], owner = SoloPlayerOfGroup(k.group)
	if (owner == null || !owner.IsValid()) return
	SoloServerCmd(format("cmd1 solo_setfirer %d %d 0", SoloEntIndex(portal), SoloEntIndex(owner)))
	k.firer = owner
	// The edge flames take their colour on the client from the firer's team when they are made - when the portal
	// opens, and again on the partner when its pair opens - so a portal opened with the other player as firer (a
	// calibration pedestal shot) burned in the other character's colour around its own (blue aura on P-body's yellow
	// portal). The plugin rebuilds the edge of this portal and of its partner once the client has the owner as firer.
	local partner = SoloPortalOfGroup(k.group, 1 - k.idx)
	foreach (p in [portal, partner])
		if (p != null && p.IsValid() && SoloPortal.info[p].open)
			SoloServerCmd(format("cmd1 solo_portaledge %d 2 %d", SoloEntIndex(p), SoloEntIndex(owner)))
}
// A portal opened over another open portal (report 51, mp_coop_fling_1: the bot's portal 2 shot onto the human's floor
// portal - both on the same placement helper spot): the game shuts the one underneath, with no OnFizzle. Kept "open"
// here, the path search went on routing through it and the bot stood on its dead face, jumping into it for 6 s each
// order. Mark every open portal the new one covers (same plane, rectangles overlapping) closed.
::SoloPortalOverlapClose <- function(portal) {
	if (!portal.IsValid()) return
	local o = portal.GetOrigin(), n = portal.GetForwardVector(), l = portal.GetLeftVector(), u = portal.GetUpVector()
	foreach (p, k in SoloPortal.info) {
		if (p == portal || !k.open || !p.IsValid()) continue
		if (SoloDot(p.GetForwardVector(), n) < 0.9) continue
		local d = p.GetOrigin() - o
		if (fabs(SoloDot(d, n)) > 8.0 || fabs(SoloDot(d, l)) >= 64.0 || fabs(SoloDot(d, u)) >= 112.0) continue
		k.open = false
		SoloLog("portal " + p + " (group " + k.group + " #" + k.idx + ") covered by " + portal + " at " + SoloVecStr(o) + " - closed")
	}
}
::SoloOnPortalFizzled <- function(portal) {
	if (portal in SoloPortal.info) SoloPortal.info[portal].open = false
}

::SoloPortalOfGroup <- function(group, idx) {
	foreach (portal, k in SoloPortal.info) if (k.group == group && k.idx == idx) return portal
	return null
}
// The portal in `player`'s current set (the group their gun controls)
::SoloPortalOf <- function(player, idx) { return SoloPortalOfGroup(SoloLinkageOf(player), idx) }
::SoloPortalOpen <- function(p) { return p != null && (p in SoloPortal.info) && SoloPortal.info[p].open }

::SoloGunOf <- function(player) {
	local g = null
	while ((g = Entities.FindByClassname(g, "weapon_portalgun")) != null)
		if (g.GetOwner() == player || g.GetMoveParent() == player) return g
	return null
}

::SoloUntrackedOpenPortals <- function() {
	local out = [], e = null
	while ((e = Entities.FindByClassname(e, "prop_portal")) != null)
		if (e.GetOrigin().Length() > 1 && !(e in SoloPortal.info)) out.append(e)
	return out
}

// Real placement confirmation from prop_portal's OnPlacedSuccessfully output: catches a fizzled portal reopened at
// the exact same origin/angles (where SoloPortalsPoll sees no transform change and left open=false).
::SoloOnPortalPlacedEvent <- function(portal) {
	if (portal == null || !portal.IsValid() || portal.GetOrigin().Length() <= 1) return
	local now = Time()
	SoloPortal.last[portal] <- SoloPortalKey(portal)
	if (portal in SoloPortal.info) {
		local k = SoloPortal.info[portal]
		if (k.open && now - k.placedAt < 0.05) return   // already handled by SoloPortalsPoll on this tick
	}
	foreach (u in SoloPortal.unmatched)
		if (u.portal == portal && now - u.t < 0.05) return
	SoloOnPortalPlaced(portal)
}

// portal entities that moved since the last look -> placed
::SoloPortalsPoll <- function() {
	foreach (portal, key in SoloPortal.last) {
		if (!portal.IsValid()) continue
		local k = SoloPortalKey(portal)
		if (k != key) {
			SoloPortal.last[portal] = k
			if (portal.GetOrigin().Length() > 1) SoloOnPortalPlaced(portal)
		}
	}
}
::SoloPortalsTick <- function(t) {
	if (t - SoloPortal.lastScan > 0.1) {
		SoloPortal.lastScan = t; SoloPortalsScan()
		// the team checked once at placement could still change afterwards (a bot portal outlined in the other colour,
		// calibration): keep every open portal on its owner's team
		if (Solo.human != null && Solo.bot != null)
			foreach (p, k in SoloPortal.info) if (k.open && p.IsValid()) SoloEnsureTeam(p)
	}
	SoloPortalsPoll()
	for (local i = SoloPortal.pending.len() - 1; i >= 0; i--)
		if (t - SoloPortal.pending[i].t > 2.0) SoloPortal.pending.remove(i)
	for (local i = SoloPortal.shots.len() - 1; i >= 0; i--)
		if (t - SoloPortal.shots[i].t > 0.3) SoloPortal.shots.remove(i)
	for (local i = SoloPortal.unmatched.len() - 1; i >= 0; i--)
		if (t - SoloPortal.unmatched[i].t > 1.0) { SoloLog("portal moved without a known shot: " + SoloPortal.unmatched[i].portal); SoloPortal.unmatched.remove(i) }
}
Solo.tickFns.append(SoloPortalsTick)

// ---------------------------------------------------------------- fizzler safety net
// Crossing a fizzler must clear the crossing player's portals. It sometimes did not happen for the bot (cause
// unknown - e.g. portals whose firer is the other entity after swaps), so the mod enforces it for fizzlers that
// are always on (tools/brushfloors.py: never toggled by the map, not starting disabled -> SoloStaticCleansers).
// Only thin fields count: big trigger_portal_cleanser volumes are scripted "no portals here" zones.
::SoloCleansers <- { list = null, inside = {}, thin = null, watch = {} }

::SoloCleanserList <- function() {
	local out = []
	if (!("SoloStaticCleansers" in getroottable())) return out
	local models = {}
	foreach (m in SoloStaticCleansers) models[m] <- true
	local e = null
	while ((e = Entities.FindByClassname(e, "trigger_portal_cleanser")) != null) {
		if (!(e.GetModelName() in models)) continue
		local box = SoloEntWorldBox(e), mins = box.mins, maxs = box.maxs
		local ext = maxs - mins
		if (ext.x > 48 && ext.y > 48 && ext.z > 48) continue
		out.append({ ent = e, mins = mins, maxs = maxs })
	}
	return out
}

// Any thin fizzler (also ones the map switches on and off: their touch only fires while on) clears the portals of the
// player passing through it. The engine does that itself, but prop_portal's OnFizzle output does not reach us, so the
// mod's record kept those portals "open" - and a character swap re-fired them (colour fix) right back into place.
// A touch is NOT a crossing, though: brushing the edge of the trigger box fires OnStartTouch while the engine leaves the
// portals alone. Marking them closed right there made the bot ignore the human's working pair (mp_coop_catapult_wall_intro:
// the human stood by the fizzler, the light bridge still ran through the blue portal, but every path came out PARTIAL).
// So a touch only puts that fizzler on the player's watch list; the same strict hull sweep as the always-on ones
// (SoloCleanserTick) decides the crossing, and then fizzles the portals itself so the record and the game agree.
::SoloCleanserThinList <- function() {
	local out = [], statics = {}, e = null
	if ("SoloStaticCleansers" in getroottable()) foreach (m in SoloStaticCleansers) statics[m] <- true
	while ((e = Entities.FindByClassname(e, "trigger_portal_cleanser")) != null) {
		if (e.GetModelName() in statics) continue   // always checked already
		local box = SoloEntWorldBox(e), ext = box.maxs - box.mins
		if (ext.x > 48 && ext.y > 48 && ext.z > 48) continue
		out.append({ ent = e, mins = box.mins, maxs = box.maxs })
	}
	return out
}
::SoloOnCleanserTouch <- function(who) {
	if (who == null || !who.IsValid() || (who != Solo.human && who != Solo.bot)) return
	if (SoloCleansers.thin == null) SoloCleansers.thin = SoloCleanserThinList()
	local c = who.GetCenter(), h = (who.GetBoundingMaxs() - who.GetBoundingMins()) * 0.5 + Vector(4, 4, 4)
	local list = (who in SoloCleansers.watch) ? SoloCleansers.watch[who] : []
	foreach (cl in SoloCleansers.thin) {
		if (!cl.ent.IsValid()) continue
		// (this Squirrel's arrays have no find())
		local seen = false
		foreach (w in list) if (w == cl) { seen = true; break }
		if (seen) continue
		if (c.x + h.x < cl.mins.x || c.x - h.x > cl.maxs.x || c.y + h.y < cl.mins.y || c.y - h.y > cl.maxs.y
			|| c.z + h.z < cl.mins.z || c.z - h.z > cl.maxs.z) continue
		list.append(cl)
		SoloLog("fizzler touched by " + who + " (" + cl.ent.GetModelName() + "): watching for a crossing")
	}
	SoloCleansers.watch[who] <- list
}
::SoloCleanserHookTouch <- function() {
	local e = null, n = 0
	while ((e = Entities.FindByClassname(e, "trigger_portal_cleanser")) != null) {
		local ext = e.GetBoundingMaxs() - e.GetBoundingMins()
		if (ext.x > 48 && ext.y > 48 && ext.z > 48) continue   // big "no portals here" volumes
		// (RunScriptCode has no 'activator' here: run it on the toucher itself, whose 'self' is the player)
		EntFireByHandle(e, "AddOutput", "OnStartTouch !activator:RunScriptCode:SoloOnCleanserTouch(self):0:-1", 0, null, null)
		n++
	}
	return n
}

// ---------------------------------------------------------------- which fizzlers are on (for the bot's portal shots)
// A portal shot does not get past a fizzler that is on, and walking through one takes the walker's portals away - and
// neither shows in a trace (triggers). The spot to shoot from (bot.nut) has to know which ones are on. A plain
// trigger_portal_cleanser has no output for being switched, but the engine calls Input<name> in an entity's script
// scope before it handles an input (server.dll AcceptInput: the "Input" / "activator" / "caller" strings), so the
// map's own Enable / Disable / Toggle are followed from the state it starts in (brushfloors.py: SoloStartOffCleansers).
::SoloFizz <- { list = null, readyScan = false }   // list: [{ ent, on }]
::SoloFizzHook <- function() {
	if (SoloFizz.list == null) SoloFizz.list = []
	local off = {}, e = null, n = 0
	if ("SoloStartOffCleansers" in getroottable()) foreach (m in SoloStartOffCleansers) off[m] <- true
	while ((e = Entities.FindByClassname(e, "trigger_portal_cleanser")) != null) {
		local seen = false
		foreach (f in SoloFizz.list) if (f.ent == e) { seen = true; break }
		if (seen) continue
		SoloFizz.list.append({ ent = e, on = !(e.GetModelName() in off) })
		e.ValidateScriptScope()
		local sc = e.GetScriptScope()
		// (the input's name comes as the map wrote it; the scope's own `self` is the fizzler)
		foreach (nm in ["Enable", "enable", "ENABLE"]) sc["Input" + nm] <- function() { SoloFizzSet(self, 1); return true }
		foreach (nm in ["Disable", "disable", "DISABLE"]) sc["Input" + nm] <- function() { SoloFizzSet(self, 0); return true }
		foreach (nm in ["Toggle", "toggle", "TOGGLE"]) sc["Input" + nm] <- function() { SoloFizzSet(self, -1); return true }
		n++
	}
	return n
}
::SoloFizzSet <- function(ent, how) {
	if (SoloFizz.list == null) return
	foreach (f in SoloFizz.list) {
		if (f.ent != ent) continue
		f.on = how < 0 ? !f.on : how == 1
		SoloLog("fizzler " + ent.GetModelName() + " switched " + (f.on ? "on" : "off"))
		return
	}
}
// the fizzlers on now: [{ ent, mins, maxs }] (boxes taken now - some move with their parent)
::SoloFizzActive <- function() {
	local out = []
	if (SoloFizz.list == null) SoloFizzHook()
	foreach (f in SoloFizz.list) {
		if (!f.on || !f.ent.IsValid()) continue
		local box = SoloEntWorldBox(f.ent)
		out.append({ ent = f.ent, mins = box.mins, maxs = box.maxs })
	}
	return out
}
// does segment a-b pass through the box grown by g on every side (negative: shrunk)?
::SoloSegHitsBox <- function(a, b, mins, maxs, g) {
	local lo = [mins.x - g, mins.y - g, mins.z - g], hi = [maxs.x + g, maxs.y + g, maxs.z + g]
	local p = [a.x, a.y, a.z], d = [b.x - a.x, b.y - a.y, b.z - a.z], t0 = 0.0, t1 = 1.0
	for (local i = 0; i < 3; i++) {
		if (fabs(d[i]) < 0.0001) {
			if (p[i] <= lo[i] || p[i] >= hi[i]) return false
			continue
		}
		local u = (lo[i] - p[i]) / d[i], v = (hi[i] - p[i]) / d[i]
		if (u > v) { local s = u; u = v; v = s }
		if (u > t0) t0 = u
		if (v < t1) t1 = v
		if (t0 > t1) return false
	}
	return true
}
// the fizzler (on) a portal shot from a to b would fizzle in, or null
::SoloFizzOnShot <- function(a, b, list) {   // (list: SoloFizzActive(), or null to take it now)
	if (list == null) list = SoloFizzActive()
	foreach (f in list) if (SoloSegHitsBox(a, b, f.mins, f.maxs, -0.5)) return f.ent
	return null
}
// the fizzler (on) the bot would walk through along `path` (waypoints from `from`), or null. Teleports (portals,
// funnels) are not walked; a long flight is not a straight line, so only short non-walk legs count.
::SoloFizzOnPath <- function(from, path) {
	local list = SoloFizzActive()
	if (list.len() == 0) return null
	local h = Vector(16, 16, 36), up = Vector(0, 0, 36), prev = from
	foreach (w in path) {
		local seg = (w.pos - prev).Length()
		if (w.portal == null && (w.type == "walk" || seg < 400)) {
			foreach (f in list) if (SoloHullSweepHits(prev + up, w.pos + up, h, f)) return f.ent
		}
		prev = w.pos
	}
	return null
}
// does the bot have a portal open other than slot idx (the one about to be shot again)? Crossing a fizzler would take it.
::SoloBotKeepsPortal <- function(idx) {
	local group = SoloLinkageOf(Solo.bot)
	foreach (p, k in SoloPortal.info) if (k.open && k.group == group && k.idx != idx && p.IsValid()) return true
	return false
}
// tell the plugin which fizzlers are on, before a spot search or a hole search (it checks the shot lines itself)
::SoloFizzSend <- function(idx) {
	SoloServerCmd("cmd1 solo_fizzlers clear " + (SoloBotKeepsPortal(idx) ? 1 : 0))
	foreach (f in SoloFizzActive())
		SoloServerCmd(format("cmd1 solo_fizzlers add %.1f %.1f %.1f %.1f %.1f %.1f", f.mins.x, f.mins.y, f.mins.z, f.maxs.x, f.maxs.y, f.maxs.z))
}
// (hooked once the map's data is in: entfloor.nut, after solo/maps/<map>.nut)

// Does the player's hull (half extents h) moving from centre a to centre b overlap the fizzler box? Swept so a fast
// crossing between two ticks still counts; strict (1u inside) so merely touching the box does not. A fixed margin
// around the box used to stand in for the hull: the floor-lying fizzlers of mp_coop_separation_1 (16 thick, top at the
// walking floor) then counted as crossed by anyone just standing on the floor above them, and their portals vanished.
::SoloHullSweepHits <- function(a, b, h, cl) {
	local lo = [cl.mins.x - h.x + 1, cl.mins.y - h.y + 1, cl.mins.z - h.z + 1]
	local hi = [cl.maxs.x + h.x - 1, cl.maxs.y + h.y - 1, cl.maxs.z + h.z - 1]
	local p = [a.x, a.y, a.z], d = [b.x - a.x, b.y - a.y, b.z - a.z]
	local t0 = 0.0, t1 = 1.0
	for (local i = 0; i < 3; i++) {
		if (fabs(d[i]) < 0.0001) {
			if (p[i] <= lo[i] || p[i] >= hi[i]) return false
			continue
		}
		local u = (lo[i] - p[i]) / d[i], v = (hi[i] - p[i]) / d[i]
		if (u > v) { local s = u; u = v; v = s }
		if (u > t0) t0 = u
		if (v < t1) t1 = v
		if (t0 > t1) return false
	}
	return true
}

::SoloCleanserTick <- function(t) {
	if (!Solo.ready) return
	if (SoloCleansers.list == null) {
		SoloCleansers.list = SoloCleanserList()
		SoloLog("fizzler safety net: " + SoloCleansers.list.len() + " always-on fizzlers, " + SoloCleanserHookTouch() + " fizzlers watched")
	}
	if (!SoloFizz.readyScan) {   // (fizzlers made after the map's script started)
		SoloFizz.readyScan = true
		local n = SoloFizzHook(), on = 0
		foreach (f in SoloFizz.list) if (f.on) on++
		SoloLog("fizzler state: " + SoloFizz.list.len() + " fizzlers (" + on + " on" + (n > 0 ? ", " + n + " found late" : "") + ")")
	}
	if (!("prev" in SoloCleansers)) SoloCleansers.prev <- {}
	foreach (p in [Solo.human, Solo.bot]) {
		local c = p.GetCenter(), hit = null
		local h = (p.GetBoundingMaxs() - p.GetBoundingMins()) * 0.5
		local a = (p in SoloCleansers.prev) ? SoloCleansers.prev[p] : c
		// a teleport (portal, swap, respawn) is not a walk through everything in between
		if ((c - a).Length() > 128) a = c
		SoloCleansers.prev[p] <- c
		foreach (cl in SoloCleansers.list) {
			if (SoloHullSweepHits(a, c, h, cl)) { hit = cl; break }
		}
		// fizzlers this player touched (map-switched ones): kept while the hull is still near the box
		if (p in SoloCleansers.watch) {
			local w = SoloCleansers.watch[p], m = h + Vector(8, 8, 8)
			for (local i = w.len() - 1; i >= 0; i--) {
				local cl = w[i]
				if (!cl.ent.IsValid() || c.x + m.x < cl.mins.x || c.x - m.x > cl.maxs.x || c.y + m.y < cl.mins.y
					|| c.y - m.y > cl.maxs.y || c.z + m.z < cl.mins.z || c.z - m.z > cl.maxs.z) { w.remove(i); continue }
				if (hit == null && SoloHullSweepHits(a, c, h, cl)) hit = cl
			}
			if (w.len() == 0) delete SoloCleansers.watch[p]
		}
		local was = p in SoloCleansers.inside
		if (hit != null && !was) {
			SoloCleansers.inside[p] <- true
			local group = SoloLinkageOf(p), n = 0
			foreach (portal, k in SoloPortal.info) {
				if (!k.open || k.group != group || !portal.IsValid()) continue
				EntFireByHandle(portal, "Fizzle", "", 0.05, null, null)
				k.open = false   // prop_portal's OnFizzle never arrives: a swap re-fired these "open" portals back
				n++
			}
			if (n > 0) SoloLog("fizzler crossed by " + p + " (group " + group + ", fizzler " + hit.ent.GetModelName() + "): fizzle " + n + " portal(s)")
		} else if (hit == null && was) delete SoloCleansers.inside[p]
	}
}
Solo.tickFns.append(SoloCleanserTick)

// ---------------------------------------------------------------- map-placed world portals (linked_portal_door)
// A Workshop map's exit can be a world portal pair instead of a corridor (report 66: the airlock door at the chamber
// opens linked_portal_door @exit_portal_chamber_side, which leads 4800u away to the exit lift's side). The bot's search
// knew only gun portals, found no way to the lift and said so. Pairs come from the door's own partner link; whether
// one is open is followed through its OnOpen/OnClose outputs (no getter) - open until told otherwise, since a door
// opened before the first scan sent its output to nobody. A bot that stands at one and is not taken through marks
// the pair shut for a while (SoloLinkedDoorFailed).
::SoloLinkedDoors <- {}   // linked_portal_door -> { partner, open, failT }
::SOLO_LINKED_FAIL_HOLD <- 15.0   // seconds a pair stays out of the search after the bot was not taken through it
::SoloLinkedDoorPartner <- function(e, all) {
	local q = null
	try { q = e.GetPartnerInstance() } catch (err) { q = null }
	if (q != null && q.IsValid() && q != e) return q
	local n = null
	try { n = e.GetPartnername() } catch (err) { n = null }
	if (n != null && n != "") {
		q = Entities.FindByName(null, n)
		if (q != null && q.IsValid() && q != e) return q
	}
	if (all.len() == 2) return all[0] == e ? all[1] : all[0]   // the usual single exit pair
	return null
}
::SoloLinkedDoorsScan <- function() {
	local all = [], e = null
	while ((e = Entities.FindByClassname(e, "linked_portal_door")) != null) all.append(e)
	foreach (d in all) {
		if (d in SoloLinkedDoors && SoloLinkedDoors[d].partner != null && SoloLinkedDoors[d].partner.IsValid()) continue
		local q = SoloLinkedDoorPartner(d, all)
		if (d in SoloLinkedDoors) { SoloLinkedDoors[d].partner = q; continue }
		SoloLinkedDoors[d] <- { partner = q, open = true, failT = -999.0 }
		SoloLog("world portal " + d + " at " + SoloVecStr(d.GetOrigin()) + " facing " + SoloVecStr(d.GetForwardVector()) +
			" -> " + (q != null ? q.tostring() : "no partner"))
		EntFireByHandle(d, "AddOutput", "OnOpen !self:RunScriptCode:SoloLinkedDoorState(self,true):0:-1", 0, null, null)
		EntFireByHandle(d, "AddOutput", "OnClose !self:RunScriptCode:SoloLinkedDoorState(self,false):0:-1", 0, null, null)
	}
}
// either side opening or closing opens or closes the pair
::SoloLinkedDoorState <- function(d, open) {
	if (!(d in SoloLinkedDoors)) return
	local k = SoloLinkedDoors[d]
	if (k.open != open) SoloLog("world portal " + d + (open ? " opened" : " closed"))
	k.open = open
	if (open) k.failT = -999.0
	if (k.partner != null && k.partner in SoloLinkedDoors) {
		SoloLinkedDoors[k.partner].open = open
		if (open) SoloLinkedDoors[k.partner].failT = -999.0
	}
}
::SoloLinkedDoorUsable <- function(d) {
	if (!(d in SoloLinkedDoors) || !d.IsValid()) return false
	local k = SoloLinkedDoors[d]
	return k.open && k.partner != null && k.partner.IsValid() && Time() - k.failT > SOLO_LINKED_FAIL_HOLD
}
::SoloLinkedDoorFailed <- function(d) {
	if (!(d in SoloLinkedDoors)) return
	SoloLinkedDoors[d].failT = Time()
	local q = SoloLinkedDoors[d].partner
	if (q != null && q in SoloLinkedDoors) SoloLinkedDoors[q].failT = Time()
	SoloLog("world portal " + d + ": the bot was not taken through - left out of the search for " + SOLO_LINKED_FAIL_HOLD + "s")
}
// open world portal pairs, both ways: { entrance -> exit }
::SoloLinkedPortalPairs <- function() {
	SoloLinkedDoorsScan()
	local out = {}
	foreach (d, k in SoloLinkedDoors)
		if (SoloLinkedDoorUsable(d) && SoloLinkedDoorUsable(k.partner)) out[d] <- k.partner
	return out
}

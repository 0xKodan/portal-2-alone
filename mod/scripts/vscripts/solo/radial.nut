// Native co-op ping / radial menu -> bot commands.
// The solo_radial server plugin forwards two client commands here (see plugin/solo_radial.cpp):
//   CoopPingTool ( a,b )                       - every ping; b = 2 portalable surface / 1 not. Ignored.
//   signify <cmd> <entindex> <f> <x y z> <nx ny nz>
//       cmd = the radial choice, same names as scripts/radialmenu_solo.txt:
//       look, move_here, portal_place_floor, portal_place_wall, portal_enter, portal_exit, countdown, follow,
//       box_pickup, box_putdown, button_press, button_tall_press, lever_pull ...

::SoloRadialLog <- []
::SoloRadialAuto <- 0   // the plugin: 1 when the next signify is a quick ping it turned into an action (setting quickping)

// The game runs "CoopPingTool(a, b)" on every ping and "CoopBotAnimation(...)" on gestures as server script; the
// official maps' scripts define them, a Workshop map has none and every ping printed "the index 'CoopPingTool' does
// not exist" (report 59). Only on a Workshop map and only when missing, so an official map's own versions stay.
if (GetMapName().find("workshop") == 0) {
	if (!("CoopPingTool" in getroottable())) ::CoopPingTool <- function(...) {}
	if (!("CoopBotAnimation" in getroottable())) ::CoopBotAnimation <- function(...) {}
}

::SoloOnRadial <- function(client, raw) {
	local now = Time()
	// a held ping key repeats the command every frame; drop identical commands within 0.3 s
	foreach (r in SoloRadialLog) if (r.raw == raw && now - r.t < 0.3) { r.t = now; return }
	SoloRadialLog.append({ client = client, raw = raw, t = now })
	if (SoloRadialLog.len() > 32) SoloRadialLog.remove(0)
	printl("[SOLO-RADIAL] client=" + client + " raw=" + raw + " t=" + now)

	local tok = split(raw, " ")
	if (tok.len() < 1 || tok[0] != "signify") return
	if (tok.len() < 10) { SoloLog("signify: unexpected format: " + raw); return }
	local sig = {
		cmd = tok[1], ent = tok[2].tointeger(), value = tok[3].tofloat(),
		pos = Vector(tok[4].tofloat(), tok[5].tofloat(), tok[6].tofloat()),
		normal = Vector(tok[7].tofloat(), tok[8].tofloat(), tok[9].tofloat()),
		raw = raw   // the command as the game got it (a stacked ping is shown with it when it is done: SoloStackPing)
	}
	// the quick ping (the menu's centre, "look") the plugin turned into the action its target asks for (setting
	// quickping = auto: SignifyFunnelRadial / AutoPingCommand)
	sig.auto <- ::SoloRadialAuto == 1
	::SoloRadialAuto = 0
	if (!SoloRequireReady()) return
	if (sig.auto) SoloLog("quick ping: " + sig.cmd + " (auto)")
	// an auto pickup on the cube the bot carries (or will carry once the stacked actions are done) = put it down
	if (sig.auto && sig.cmd == "box_pickup") {
		local cube = SoloSigEntity(sig, SOLO_CUBE_CLASSES, 96)
		local held = (SoloUse.held != null && SoloUse.held.IsValid() && SoloHolding(SoloUse.held)) ? SoloUse.held : SoloCubeHeldBy(Solo.bot)
		if (SoloStack.on && SoloStack.run == null && !SoloNowHeld()) {   // (as SoloStackHandsAfter)
			foreach (it in SoloStack.items) {
				if (it.cmd == "box_pickup") { local c = SoloSigEntity(it, SOLO_CUBE_CLASSES, 96); if (c != null) held = c }
				else if (it.cmd == "box_putdown" || (it.cmd == "button_press" && !SoloSigPullsLever(it))) held = null
			}
		}
		if (cube != null && held != null && cube == held) {
			sig.cmd = "box_putdown"
			local tok = split(sig.raw, " ")
			if (tok.len() > 1) { tok[1] = "box_putdown"; local s = ""; foreach (i, x in tok) s += (i > 0 ? " " : "") + x; sig.raw = s }
			SoloLog("quick ping on the cube the bot carries: put it down")
		}
	}
	sig = SoloSigPortalAim(sig)
	// pinged the void: no usable position. Portal pings are fine - they go by the portal's entity index, and their ray
	// (through the portal) often ends in the void.
	// Same for pings at an entity (cube, button ...): the entity index is what counts.
	if (sig.ent < 0 && (fabs(sig.pos.x) > 65536 || fabs(sig.pos.y) > 65536 || fabs(sig.pos.z) > 65536)) { SoloHud("가리킨 곳을 알 수 없음", 1.0); return }
	SoloRadialDispatch(sig)
}

// Ping record in the same shape SoloPingResolve() returns
::SoloSigPing <- function(sig) {
	local n = sig.normal.Length() > 0.5 ? SoloNorm(sig.normal) : Vector(0, 0, 1)
	local dir = SoloNorm(sig.pos - Solo.human.EyePosition())
	return { pos = sig.pos, normal = n, dir = dir, isFloor = n.z > 0.7, isWall = fabs(n.z) <= 0.7, eye = Solo.human.EyePosition() }
}

// Grating floors (mp_coop_wall_5): they stop bodies but not ping rays - the ping lands on whatever is far below.
// Our trace (like the player's body) does stop there: if, along the ping ray, it meets a floor (a surface facing up,
// someone can stand on) well before the ping point, that floor is the target. (A ray blocked by a standing surface is
// glass - left to SoloPingThroughHole.)
::SoloPingGrate <- function(ping) {
	local eye = Solo.human.EyePosition(), v = ping.pos - eye, dist = v.Length()
	if (dist < 64) return ping
	local dir = v * (1.0 / dist)
	local tr = SoloTrace(eye, ping.pos, Solo.human)
	if (!tr.hit || (tr.pos - eye).Length() > dist - 24) return ping
	local n = SoloSurfaceNormal(eye, dir, tr.pos, Solo.human)
	if (n.z < 0.7) return ping
	local f = SoloFindFloor(tr.pos.x, tr.pos.y, tr.pos.z + 8, tr.pos.z - 8)
	if (f == null) return ping
	SoloLog("move ping through a grating at " + SoloVecStr(f) + " (the ping went on to " + SoloVecStr(ping.pos) + ")")
	return { pos = f, normal = Vector(0, 0, 1), dir = dir, isFloor = true, isWall = false }
}

// The nearest floor a body meets along the human's ping ray. Ping rays pass catwalk gratings, solid catwalk models and
// hard light bridges; a body stops on them, so a move ping always goes onto the nearest one, even with a floor
// behind it. The engine's trace (solo_shottrace) sees all of them; without it, the script trace (gratings only).
// Portal pings do not come here: a portal shot still passes catwalks and bridges.
// cb(floor point or null) - null when the first thing on the ray is the ping point itself or not a floor.
// mask: solid, window, grate, moveable - not player clips (a clip over a pit is no floor: mp_coop_teambts) nor players
::SOLO_PING_BODY_MASK <- 0x1 | 0x2 | 0x8 | 0x4000
::SoloPingBodyFloorScript <- function(pos) {
	local p = { pos = pos }, g = SoloPingGrate(p)
	return g != p ? g.pos : null
}
::SoloPingBodyFloor <- function(pos, cb) {
	local eye = Solo.human.EyePosition()
	if ((pos - eye).Length() < 64) { cb(null); return }
	if (::SoloShotEngine == false) { cb(SoloPingBodyFloorScript(pos)); return }
	local req = { kind = "floor", aimAt = pos, t = Time(), cb = cb, done = false, dir = SoloNorm(pos - eye), pass = 0 }
	SoloPingBodyFloorAsk(req, eye)
	SoloLater(0.6, function() : (req, pos) {
		if (req.done) return
		req.done = true
		SoloShotDrop(req)
		SoloLog("move ping: no engine trace answer - script floor check")
		req.cb(SoloPingBodyFloorScript(pos))
	})
}
::SoloPingBodyFloorAsk <- function(req, from) {
	local pos = req.aimAt
	SoloShotAsk(req, Solo.human.entindex(), from, pos, SOLO_PING_BODY_MASK)
}
// (The human's move ping icon is put on the same floor by the plugin, as the ping menu draws it: OwnPing.)
// The signify text with another point and normal (a stacked ping is shown later from it: SoloStackPing)
::SoloPingRawAt <- function(raw, pos, normal) {
	local tok = split(raw, " ")
	if (tok.len() < 10) return raw
	tok[4] = format("%.2f", pos.x); tok[5] = format("%.2f", pos.y); tok[6] = format("%.2f", pos.z)
	tok[7] = format("%.3f", normal.x); tok[8] = format("%.3f", normal.y); tok[9] = format("%.3f", normal.z)
	local s = ""
	foreach (i, x in tok) s += (i > 0 ? " " : "") + x
	return s
}
// the engine's answer (SoloShotTraceDone)
::SoloPingBodyFloorDone <- function(r, ok, frac, hit, nz, contents, surface) {
	if (r.done) return
	r.done = true
	if (!ok) { r.cb(SoloPingBodyFloorScript(r.aimAt)); return }
	// a standing surface on the way that the ping ray went through (glass in front of a grating: mp_coop_start's goo
	// room behind its window) is no floor, and the ping went on past it: look on from just behind it (as OwnPing)
	if ("pass" in r && nz <= 0.7 && frac < 0.999 && (hit - r.aimAt).Length() > 24 && r.pass < 3) {
		r.pass++
		r.done = false
		SoloLog(format("move ping: the ray passes a standing surface at %s (surface %s) - looking on behind it", SoloVecStr(hit), surface))
		SoloPingBodyFloorAsk(r, hit + r.dir * 2.0)
		return
	}
	local f = null
	if (nz > 0.7 && frac < 0.999 && (hit - r.aimAt).Length() > 24) {
		f = SoloFindFloor(hit.x, hit.y, hit.z + 8, hit.z - 8)
		if (f == null || fabs(f.z - hit.z) > 4) f = hit
	}
	SoloLog(format("move ping: a body first meets %s at %s (contents 0x%X, surface %s)%s", f != null ? "a floor" : "the ping point / no floor",
		SoloVecStr(hit), contents, surface, f != null ? " - the ping went on to " + SoloVecStr(r.aimAt) : ""))
	r.cb(f)
}

// Map hook: function(eye, pos) -> floor point or null. A floor the ping ray passed through that is not there right now
// but will be when the bot gets there (mp_coop_paint_longjump_intro: the floor panels that swing up one after another).
// Judged from the human's line of sight, so a stacked ping is judged when it is stacked.
::SoloMapPingRay <- null
::SoloPingMapRay <- function(sig) {
	if (SoloMapPingRay == null || fabs(sig.pos.x) >= 65536) return null
	local f = SoloMapPingRay(Solo.human.EyePosition(), sig.pos)
	if (f != null) SoloLog("move ping: the map puts it on " + SoloVecStr(f) + " (the ping went on to " + SoloVecStr(sig.pos) + ")")
	return f
}
// Map hook: function(from, dest) -> what the move is waiting for (a string for the log) or null. Floors that come
// and go (mp_coop_paint_longjump_intro's swinging panels): a move across one that is down now is held - whatever
// the bot is doing goes on (a leap toward the panel before it) - and starts the moment the way is there, instead of
// a search that finds no way (it ran on for 12 s and the bot never left, though the panels came up meanwhile).
::SoloMapMoveWait <- null
// Map hook: function(from, dest) -> where to go meanwhile (the last floor before the first missing piece) or null.
// The panels come up one after another: the bot goes as far as it can and waits right in front of the next one.
::SoloMapMoveStage <- null
// `retry`: how to start the move again once the way is there (null: a plain move to dest)
::SoloBotMoveGate <- function(dest, retry) {
	SoloBot.panelWait <- null
	if (SoloMapMoveWait == null) return false
	local o = Solo.bot.GetOrigin()
	local why = SoloMapMoveWait(o, dest)
	if (why == null) return false
	SoloBot.panelWait = { pos = dest, retry = retry }
	local st = SoloMapMoveStage != null ? SoloMapMoveStage(o, dest) : null
	if (st != null && SoloFlat(st - o).Length() > 24) {
		SoloLog("move to " + SoloVecStr(dest) + ": " + why + " - meanwhile to " + SoloVecStr(st))
		SoloBot.panelWait.stage <- st
		SoloBotGoTo(st)
	} else SoloLog("move to " + SoloVecStr(dest) + " held: " + why + " - go when it is there")
	SoloHud(SoloBriefMsg("wait_platform", "봇: 발판이 올라오면 이동"), 1.5)
	return true
}
::SoloPanelWaitTick <- function(t) {
	if (!Solo.ready || !("panelWait" in SoloBot) || SoloBot.panelWait == null) return
	local w = SoloBot.panelWait, p = w.pos
	// (no time limit: waits until the way comes up or the user stops the bot / gives another order)
	local o = Solo.bot.GetOrigin()
	if (SoloMapMoveWait != null && SoloMapMoveWait(o, p) != null) {
		// the next piece came up but one further on is still missing: on to the floor in front of that one
		local st = SoloMapMoveStage != null ? SoloMapMoveStage(o, p) : null
		if (st != null && SoloFlat(st - o).Length() > 24 && (!("stage" in w) || SoloFlat(st - w.stage).Length() > 24)) {
			SoloLog("move to " + SoloVecStr(p) + ": further on meanwhile, to " + SoloVecStr(st))
			w.stage <- st
			SoloBotGoTo(st)
		}
		return
	}
	SoloBot.panelWait = null
	SoloLog("move to " + SoloVecStr(p) + ": the way is there - go")
	if (w.retry != null) w.retry()
	else SoloBotCommandMove(p, null)
}
Solo.tickFns.append(SoloPanelWaitTick)

// Walls here are full of small holes and gaps. A ping through one lands on something behind the wall, where the
// bot cannot go. Test a body-sized bundle of parallel rays around the ping ray: if most of them stop well before the
// ping point, the ping went through a hole - treat it as a ping on that wall instead.
::SoloPingThroughHole <- function(ping) {
	local eye = Solo.human.EyePosition(), v = ping.pos - eye, dist = v.Length()
	if (dist < 64) return ping
	local dir = v * (1.0 / dist)
	local side = SoloNorm(SoloCross(dir, Vector(0, 0, 1)))
	if (side.Length() < 0.5) side = Vector(1, 0, 0)
	local up = SoloCross(side, dir)
	// the centre ray itself must get through: if it is blocked too, the ping went through glass (ping rays pass
	// windows, our traces don't) - that is a real target, not a hole
	local ctr = SoloTrace(eye, eye + dir * (dist + 8), Solo.human)
	if (ctr.hit && (ctr.pos - eye).Length() < dist - 48) return ping
	local blocked = 0, nearest = dist
	foreach (o in [side * 16, side * -16, up * 16, up * -16]) {
		local a = eye + o
		local tr = SoloTrace(a, a + dir * (dist + 8), Solo.human)
		local hd = (tr.pos - a).Length()
		if (tr.hit && hd < dist - 48) { blocked++; if (hd < nearest) nearest = hd }
	}
	if (blocked < 3) return ping
	local wall = eye + dir * nearest
	local n = SoloNorm(SoloFlat(dir * -1))
	SoloLog("ping went through a hole: " + SoloVecStr(ping.pos) + " -> wall at " + SoloVecStr(wall))
	return { pos = wall, normal = n, dir = dir, isFloor = false, isWall = true }
}

// Entity by index. Portal 2 VScript has no EntIndexToHScript, so scan the class and compare the index
// (entindex() where available, else the "[N]" in the handle's string form).
::SoloEntIndex <- function(e) {
	try { return e.entindex() } catch (x) {}
	local s = e.tostring(), a = s.find("["), b = s.find("]")
	return (a != null && b != null && b > a) ? s.slice(a + 1, b).tointeger() : -1
}
::SoloEntByIndex <- function(idx, cls) {
	if (idx < 0) return null
	local e = null
	while ((e = Entities.FindByClassname(e, cls)) != null) if (SoloEntIndex(e) == idx) return e
	return null
}

// Any entity by its index
::SoloEntAnyByIndex <- function(idx) {
	if (idx < 0) return null
	local e = Entities.First()
	while (e != null) { if (SoloEntIndex(e) == idx) return e; e = Entities.Next(e) }
	return null
}

// Open portal closest to the human's line of sight (fallback when the ping carried no entity)
::SoloPortalAlongAim <- function() {
	local eye = Solo.human.EyePosition(), dir = SoloEyeDir("human")
	local best = null, bestD = 48.0
	foreach (p, k in SoloPortal.info) {
		if (!k.open || !p.IsValid()) continue
		local v = p.GetOrigin() - eye, along = SoloDot(v, dir)
		if (along <= 0) continue
		local off = (v - dir * along).Length()
		if (off < bestD) { bestD = off; best = p }
	}
	return best
}

// Which bot portal should a generic "place a portal here" ping use?
// An unused slot first; otherwise move the one placed longest ago.
::SoloLastSlotFired <- -1
// The ping menu's two portal wedges (mod/scripts/radialmenu_solo.txt): "portal_place_wall" = the bot's portal 1,
// "portal_place_floor" = portal 2 (the game's own command names, borrowed - wall / floor no longer matters)
::SoloSigSlot <- function(sig) {
	if (sig.cmd == "portal_place_wall") return 0
	if (sig.cmd == "portal_place_floor") return 1
	return SoloPickPortalSlot()
}
// A portal-place ping on an open portal carries the portal (entity index) and no point (FLT_MAX: the
// ping ray went through it). Where the human aimed is where their line of sight meets the portal's plane - the view
// stays put while the ping menu is open, so it is still the ping's ray. Worked out the moment the ping arrives (a
// stacked ping runs later, when the human looks elsewhere), so the new portal goes where the ping was, not exactly
// onto the old one. Off the portal (more than 64 from its centre) -> null, and SoloSigOnPortal keeps the old spot.
::SoloSigPortalAim <- function(sig) {
	if (sig.ent < 0 || fabs(sig.pos.x) < 65536) return sig
	if (sig.cmd != "portal_place_wall" && sig.cmd != "portal_place_floor") return sig
	local p = SoloEntByIndex(sig.ent, "prop_portal")
	if (p == null) return sig
	local n = p.GetForwardVector(), o = p.GetOrigin()
	local eye = Solo.human.EyePosition(), dir = SoloEyeDir("human")
	local den = SoloDot(dir, n)
	if (den > -0.05) return sig   // looking along it or at its back
	local t = SoloDot(o - eye, n) / den
	if (t <= 0) return sig
	local hit = eye + dir * t
	if ((hit - o).Length() > 64) { SoloLog("portal ping: aim misses " + p + " by " + (hit - o).Length() + " - its own spot"); return sig }
	local c = {}
	foreach (k, v in sig) c[k] <- v
	c.pos = hit; c.normal = n
	SoloLog("portal ping on " + p + ": aimed at " + SoloVecStr(hit) + " (" + format("%.0f", (hit - o).Length()) + " from its centre)")
	return c
}
// Where the human's line of sight meets portal p's plane (the portal's centre when it looks along it or at its back,
// or the point is off the portal)
::SoloPortalAimPoint <- function(p) {
	local n = p.GetForwardVector(), o = p.GetOrigin()
	local eye = Solo.human.EyePosition(), dir = SoloEyeDir("human")
	local den = SoloDot(dir, n)
	if (den > -0.05) return o
	local t = SoloDot(o - eye, n) / den
	if (t <= 0) return o
	local hit = eye + dir * t
	return (hit - o).Length() > 64 ? o : hit
}
// A move ping on a portal (the entity, no point): a light bridge / catwalk the ping ray crossed on its way to the
// portal is where a body stops - the ping ray passes it, a body does not (mp_coop_wall_5: standing on a bridge
// right above a floor portal, the ping went through the bridge onto the portal and the bot walked into the portal).
// The aim point on the portal goes to the same nearest-floor check as a point ping (SoloPingBodyFloor).
::SoloSigIsPortalMove <- function(sig) {
	if (sig.cmd != "move_here" || sig.ent < 0 || (fabs(sig.pos.x) < 65536 && fabs(sig.pos.z) < 65536)) return null
	return SoloEntByIndex(sig.ent, "prop_portal")
}
// A ping on an open portal carries the portal (entity index) and no point: shoot onto that portal's own spot
::SoloSigOnPortal <- function(sig) {
	if (sig.ent < 0 || (fabs(sig.pos.x) < 65536 && fabs(sig.pos.z) < 65536)) return sig
	local p = SoloEntByIndex(sig.ent, "prop_portal")
	if (p == null) return sig
	local c = {}
	foreach (k, v in sig) c[k] <- v
	c.pos = p.GetOrigin(); c.normal = p.GetForwardVector()
	return c
}
::SoloPickPortalSlot <- function() {
	local p0 = SoloPortalOf(Solo.bot, 0), p1 = SoloPortalOf(Solo.bot, 1)
	local o0 = p0 != null && SoloPortal.info[p0].open, o1 = p1 != null && SoloPortal.info[p1].open
	// nothing known at all: alternate, so a tracking miss can never pin us to one slot
	if (!o0 && !o1 && ::SoloLastSlotFired >= 0) return 1 - ::SoloLastSlotFired
	if (!o0) return 0
	if (!o1) return 1
	return SoloPortal.info[p0].placedAt <= SoloPortal.info[p1].placedAt ? 0 : 1
}

// The portal a quick ping on a portalable wall / ceiling shoots (setting quickping = auto): the plugin turns that ping
// into the wedge of this slot (solo_autoslot: 0 portal_place_wall, 1 portal_place_floor), so the menu's centre, the
// ping's icon and the shot all show the same colour. An unused slot first, else the one placed longest ago
// (SoloPickPortalSlot) - but the other one than a portal order just given (its shot may not have landed yet: two quick
// pings put both portals) and, while stacking, the other one than the last stacked portal.
::SoloSlotOrdered <- null   // { slot, t }: the last portal order (SoloRadialDo)
::SoloAutoPortalSlot <- function() {
	if (SoloStack.on && SoloStack.run == null && !SoloNowHeld()) {
		local last = -1
		foreach (it in SoloStack.items) if (it.cmd.find("portal_place") == 0) last = SoloSigSlot(it)
		if (last >= 0) return 1 - last
	}
	if (::SoloSlotOrdered != null && Time() - ::SoloSlotOrdered.t < 4.0) return 1 - ::SoloSlotOrdered.slot
	return SoloPickPortalSlot()
}
::SoloAutoSlotSent <- -1
::SoloAutoSlotTick <- function(t) {
	if (!Solo.ready) return
	local s = SoloAutoPortalSlot()
	if (s == ::SoloAutoSlotSent) return
	::SoloAutoSlotSent = s
	SoloServerCmd("cmd1 solo_autoslot " + s)
}
Solo.tickFns.append(SoloAutoSlotTick)

::SoloRadialOverride <- null   // map fixes: function(sig) -> true when it handled the ping
::SoloLookAt <- function(sig, target) {
	// (a lever is pulled only by its own ping, lever_pull - the plugin's "Entity.SoloLever" menu; a look near one just looks)
	if (SoloBotMoving()) {
		SoloBot.lookAfterMove = target
		SoloLog("look: queued " + SoloVecStr(target) + " for after move")
		return
	}
	SoloBot.lookAfterMove = null
	SoloBotFace(target)
}

::SoloLookPings <- 0   // look pings the human made (stacked ones included)
::SoloRadialDispatch <- function(sig) {
	// the game's own death marker (death_orange / death_blue, sent for a player who just died): not an order - it went
	// onto the action stack (shown as a look) each time the bot died
	if (sig.cmd.find("death_") == 0) { SoloLog("radial: " + sig.cmd + " (death marker) ignored"); return }
	if (sig.cmd == "look") ::SoloLookPings++   // hints count them (laserhint.nut)
	if (::SoloRadialOverride != null && ::SoloRadialOverride(sig)) return
	if (SoloStackIntercept(sig)) return   // the countdown ping's action stack (stack.nut)
	// a countdown ping is only a wait on the action stack: outside stack mode the plugin sends that wedge as "follow"
	// (follow.nut); a countdown here anyway (an old plugin) does nothing
	if (sig.cmd == "countdown") { ::SoloRadialWaitSecs = 0; SoloLog("countdown ping outside the stack: ignored"); return }
	if (sig.cmd == "follow") { ::SoloRadialWaitSecs = 0; SoloFollowStart(); return }
	if (sig.cmd == "follow_stop") { ::SoloRadialWaitSecs = 0; SoloFollowStop(); return }
	SoloRadialDo(sig)
}
::SoloRadialDo <- function(sig) {
	// any other order ends a follow (follow.nut) - but a portal shot: the follow waits for it, then goes on. A look is
	// no order either: the bot turns to the spot and keeps following, as a partner would (report 26, mp_coop_lobby_3:
	// a look ping at the floor ended the follow and the bot stayed down there while the human went on up through the
	// portals). Only a look that aims the laser with a held reflection cube is a task - that one ends it (below).
	if (sig.cmd.find("portal_place") == 0) SoloFollowPause(); else if (sig.cmd != "look") SoloFollowCancel(sig.cmd)
	local ping = SoloSigPing(sig)
	if (sig.cmd != "look") { SoloUseCancel(); SoloBot.panelWait <- null }
	if (sig.cmd != "look" && sig.cmd.find("portal") != 0) SoloUse.reach = null   // a button ping re-arms below
	if (sig.cmd != "look" && sig.cmd.find("portal_place") != 0) SoloBot.lookAfterMove = null
	if (sig.cmd != "look" && sig.cmd != "box_putdown" && sig.cmd.find("portal_place") != 0) SoloFireClearResume()
	if (sig.cmd == "lever_pull") {   // the lever's own ping menu (radialmenu_solo.txt "Entity.SoloLever", the plugin)
		local lever = SoloSigLever(sig)
		if (lever == null) { SoloHud("가리킨 레버를 찾지 못함", 1.2); return }
		SoloBotPullLever(lever)
		return
	}
	if (sig.cmd.find("button") == 0) {   // button_press, button_tall_press ...
		local btn = SoloSigEntity(sig, SOLO_PEDESTAL_CLASSES, 96)
		if (btn == null) btn = SoloSigEntity(sig, SOLO_FLOOR_BUTTON_CLASSES, 96)
		if (btn == null) { SoloHud("가리킨 버튼을 찾지 못함", 1.2); return }
		SoloBotPressButton(btn)
		return
	}
	switch (sig.cmd) {
	case "bot_die":   // goo or a deadly pit's ping menu (radialmenu_solo.txt "World.SoloHazard", the plugin)
		SoloBotDie(sig.pos)
		break
	case "catapult_ride":
		local target = SoloFaithPlateNear(sig.pos)
		if (target == null || (target.pos - sig.pos).Length() > 1) { SoloHud("가리킨 발사대를 찾지 못함", 1.2); break }
		if (target.ent.GetUpVector().z < 0.7) { SoloHud(SoloBriefMsg("catapult_cant", "봇: 걸어서 올라갈 수 없는 발사대"), 1.5); break }
		SoloBotOntoFaithPlate(target)
		break
	case "funnel_walk":
	case "funnel_ride":
	case "move_here":
		if (sig.cmd == "move_here" && SoloBot.move != null && ("portalRun" in SoloBot.move)) SoloBot.move = null
		// the ping ray went through an excursion funnel: get in and ride it (funnel.nut)
		// (a stacked ping was judged when it was stacked: funnelEnt - the beam, or null)
		local fch = null
		if ("funnelEnt" in sig) {
			if (sig.funnelEnt != null) foreach (ch in SoloFunnelChainsEx(true)) foreach (sg in ch) if (sg.ent == sig.funnelEnt) { fch = ch; ::SoloPingFunnelSeg = sg }
			if (fch != null) SoloFunnelUnmark(fch)
		} else if (sig.cmd == "funnel_ride") fch = SoloDirectFunnelPing(sig.pos)
		else if (sig.cmd == "move_here") fch = SoloPingFunnel(sig)
		if (fch != null) {
			SoloLog(sig.cmd + ": ride funnel")
			// already riding another one: change into the pinged one straight away (funnel.nut)
			// (another beam - also another part of the same chain, the beam on the far side of a portal: mp_coop_tbeam_polarity2)
			local inf = SoloFunnelInside(Solo.bot)
			if (sig.cmd == "funnel_ride" && inf != null && inf.seg.ent == ::SoloPingFunnelSeg.ent) {
				SoloPathCancel()
				SoloBot.pending = null
				SoloBot.doorWait = null
				SoloBotFinishFunnelRide(null, "봇: 이미 유도 터널에 탑승 중")
				break
			}
			if (inf != null && inf.seg.ent != ::SoloPingFunnelSeg.ent) { SoloBotFunnelCross(inf, fch, ::SoloPingFunnelSeg); break }
			SoloBotRideFunnel(fch)
			break
		}
		if (sig.cmd == "funnel_ride") { SoloHud("가리킨 유도 터널을 찾지 못함", 1.2); break }
		// "move here" on an entity (a lift platform, ...): the ping carries the entity, not a point - stand on top of it
		if (sig.ent >= 0 && (fabs(sig.pos.x) > 65536 || fabs(sig.pos.z) > 65536)) {
			local e = SoloEntAnyByIndex(sig.ent)
			if (e == null) { SoloHud("가리킨 곳을 알 수 없음", 1.0); break }
			// a light bridge / catwalk on the ray before the portal wins (SoloSigIsPortalMove; stacked: judged when stacked)
			if (sig.cmd == "move_here" && e.GetClassname() == "prop_portal") {
				if (!("bodyFloorChecked" in sig)) {
					local aim = SoloPortalAimPoint(e)
					SoloPingBodyFloor(aim, function(f) : (sig) {
						sig.bodyFloorChecked <- true
						sig.bodyFloor <- f
						SoloRadialDo(sig)
					})
					break
				}
				if ("bodyFloor" in sig && sig.bodyFloor != null) {
					SoloLog("move ping on " + e + ": a floor on the ray before it at " + SoloVecStr(sig.bodyFloor) + " - go there")
					local d = SoloNorm(sig.bodyFloor - Solo.human.EyePosition())
					SoloBotCommandMovePing({ pos = sig.bodyFloor, normal = Vector(0, 0, 1), dir = d, isFloor = true, isWall = false }, sig.bodyFloor)
					break
				}
			}
			// a portal an excursion funnel comes out of: "go there" = into that funnel (not "stand on top of the portal")
			if (sig.cmd == "move_here" && e.GetClassname() == "prop_portal") {
				local fch = null
				foreach (ch in SoloFunnelChains()) foreach (sg in ch) if ((sg.s - e.GetOrigin()).Length() < 24) { fch = ch; ::SoloPingFunnelSeg = sg }
				if (fch != null) { SoloLog("move ping on a portal a funnel comes out of -> ride it"); SoloBotRideFunnel(fch); break }
			}
			local c = e.GetCenter(), top = e.GetOrigin().z + e.GetBoundingMaxs().z
			local f = SoloFindFloor(c.x, c.y, top + 48, e.GetOrigin().z + e.GetBoundingMins().z - 48)
			if (f == null) f = Vector(c.x, c.y, top)
			if ("SoloMapFloorButtonMove" in getroottable() && SoloMapFloorButtonMove(e, f)) break
			SoloLog("move ping on " + e + " -> stand on it at " + SoloVecStr(f))
			SoloBotCommandMove(f, null)
			SoloHud("봇: 위에 올라가기", 1.0)
			break
		}
		if (fabs(sig.pos.x) > 65536 || fabs(sig.pos.z) > 65536) { SoloHud("가리킨 곳을 알 수 없음", 1.0); break }
		// "move here" on a floor button = stand on it (its centre)
		local fbtn = SoloSigEntity(sig, SOLO_FLOOR_BUTTON_CLASSES, 48)
		if (fbtn != null) {
			local o = fbtn.GetOrigin(), f = SoloFindFloor(o.x, o.y, o.z + 40, o.z - 40)
			SoloLog("move ping on floor button " + fbtn + " -> stand on its centre")
			if ("SoloMapFloorButtonMove" in getroottable() && SoloMapFloorButtonMove(fbtn, f ? f : o)) break
			SoloBotCommandMove(f ? f : o, null)
			SoloHud("봇: 버튼 위에 서기", 1.0)
			break
		}
		// "move here" next to an aerial faith plate is a plain move: the path keeps out of the plate's trigger
		// (path.nut SoloPath.plates). Riding the plate is the catapult_ride ping - turning a move ping beside a plate
		// into a ride threw the bot away (mp_coop_catapult_catch: a ping 107u from sky_catapult)
		local mapFloor = ("mapFloor" in sig) ? sig.mapFloor : (("funnelEnt" in sig) ? null : SoloPingMapRay(sig))
		if (mapFloor != null) { SoloBotCommandMove(mapFloor, null); break }
		// the nearest catwalk / light bridge on the ping ray wins over whatever is behind it (stacked: already judged
		// when stacked); asked once, then this ping is done again with the answer
		if (!("funnelEnt" in sig) && !("bodyFloorChecked" in sig)) {
			SoloPingBodyFloor(sig.pos, function(f) : (sig) {
				sig.bodyFloorChecked <- true
				sig.bodyFloor <- f
				SoloRadialDo(sig)
			})
			break
		}
		if ("bodyFloor" in sig && sig.bodyFloor != null) {
			SoloBotCommandMovePing({ pos = sig.bodyFloor, normal = Vector(0, 0, 1), rawNormal = ping.normal, dir = ping.dir, isFloor = true, isWall = false }, sig.pos)
			break
		}
		if (!("funnelEnt" in sig)) ping = SoloPingThroughHole(ping)
		SoloBotCommandMovePing(ping, sig.pos)
		break
	case "portal_place_floor":
	case "portal_place_wall":
		::SoloSlotOrdered = { slot = SoloSigSlot(sig), t = Time() }
		SoloBotFire(SoloSigSlot(sig), SoloSigPing(SoloSigOnPortal(sig)))
		break
	case "portal_enter":
	case "portal_exit":
		// The ping ray passes THROUGH the portal, so sig.pos lies beyond its partner; the pinged portal is
		// identified by the entity index in the signify command instead.
		local portal = SoloEntByIndex(sig.ent, "prop_portal")
		if (portal == null) portal = SoloPortalAlongAim()
		if (portal == null) { SoloHud("가리킨 포탈을 찾지 못함", 1.2); break }
		SoloLog(sig.cmd + " -> " + portal + " (signify ent " + sig.ent + ")")
		// portal_exit ("fly"): jump straight in from up high, keeping the fall speed (flings); portal_enter: walk in
		if (sig.cmd == "portal_exit") SoloBotFlyIntoPortal(portal); else SoloBotEnterPortal(portal, null)
		break
	case "box_pickup":
		local cube = SoloSigEntity(sig, SOLO_CUBE_CLASSES, 96)
		if (cube == null) { SoloHud("가리킨 큐브를 찾지 못함", 1.2); break }
		SoloBotPickup(cube)
		break
	case "box_putdown":
		SoloBotPutDownHere()   // the ping is made while looking at the cube the bot carries
		break
	case "look":
		local target = sig.pos
		// Entity-only pings use FLT_MAX coordinates. Also aim at the centre of a laser receiver.
		local e = sig.ent >= 0 ? SoloEntAnyByIndex(sig.ent) : null
		if (fabs(target.x) > 65536 || fabs(target.y) > 65536 || fabs(target.z) > 65536) {
			if (e == null) { SoloHud("가리킨 곳을 알 수 없음", 1.0); break }
			target = e.GetCenter()
		} else if (e != null && SoloIsClass(e, ["prop_laser_catcher", "prop_laser_relay"])) target = e.GetCenter()
		local old = SoloUse.laser
		if (old != null && ((old.move != null && old.move == SoloBot.move) || (("reaching" in old) && old.reaching))) SoloBotStop()
		SoloUse.laser = null
		SoloBot.lookAfterMove = null
		local held = SoloUse.held
		if (SoloIsReflectCube(held) && SoloHolding(held)) {
			SoloFollowCancel("look")
			SoloFireClearResume()
			// a ping next to an open portal (not on a receiver, relay or turret): send the beam through that portal
			if (e == null || !SoloIsClass(e, ["prop_laser_catcher", "prop_laser_relay", "npc_portal_turret_floor", "prop_portal"])) {
				local np = SoloLaserPortalNear(target)
				if (np != null) {
					SoloLog("laser aim: ping " + SoloVecStr(target) + " is next to " + np + " - aim through the portal")
					e = np
					target = np.GetOrigin() + np.GetForwardVector() * 1.0
				}
			}
			local look = clone sig
			look.pos = target
			// A ping on a portal means the receiver beyond its partner: aim at that receiver's image behind this portal
			// and count the beam as bent once it (followed through the pair) reaches the receiver itself.
			local goal = target
			local behind = (e != null && e.GetClassname() == "prop_portal") ? SoloLaserGoalBehind(e) : null
			if (behind != null) { target = behind[0]; goal = behind[1] }
			// A portal with no receiver beyond it still gets the square bend (the maps want 90 degrees): the bend's
			// heading stays square and the bot slides the cube along the incoming beam until the bent beam runs
			// through the portal's centre (SoloLaserPortalLine).
			local portalAim = null
			if (behind == null && e != null && e.GetClassname() == "prop_portal") {
				portalAim = e
				target = e.GetOrigin() + e.GetForwardVector() * 1.0
				// the portal its partner faces on the far side (the beam goes on into it): line up on that one
				local far = SoloLaserPortalFar(e)
				if (far != null) target = far
				goal = target
				look.pos = target
			}
			SoloUse.laser = { cube = held, index = SoloEntIndex(held), sig = look, target = target, goal = goal,
				point = null, beams = [], request = 0, attempt = 0, move = null, turned = false, steep = false, snapYaw = null,
				portalAim = portalAim, reached = 0, reaching = false,
				// the portal whose far-side receiver the beam aims at (checked against its rim once the hold point is known)
				behindPortal = behind != null ? e : null,
				portalEnt = (e != null && e.GetClassname() == "prop_portal") ? e : null,
				// a receiver, relay, turret or a receiver beyond a portal wants the beam exactly on it; anything else
				// (a plain portal too) gets a square bend
				free = behind != null || (e != null && SoloIsClass(e, ["prop_laser_catcher", "prop_laser_relay", "npc_portal_turret_floor"])),
				// a turret stops the beam at its shell, short of its centre
				slack = (e != null && SoloIsClass(e, ["npc_portal_turret_floor"])) ? 28.0 : 20.0 }
			SoloLaserProbe(SoloUse.laser)
			break
		}
		if (target != sig.pos) { sig = clone sig; sig.pos = target }
		SoloLookAt(sig, target)
		break
	default:
		SoloHud("아직 지원 안 하는 핑: " + sig.cmd, 1.2)
	}
}

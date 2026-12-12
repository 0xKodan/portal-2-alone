// Action stack ("record, then go"):
//  1. the stack key (N, solo_stack): stack mode on (the box in the lower left, also with nothing stacked yet)
//  2. every ping after it goes onto the stack instead of being done (a countdown ping too: a wait, see below);
//     with the now key (Shift) held a ping is done at once and the stack stays (SoloNowHeld)
//  3. the stack key again: the bot does the first action, then the next one each time the previous one is over
//     (walks, pickups, door waits ...); with nothing stacked it just leaves stack mode
// A countdown ping on the stack is a wait of SOLO_COUNTDOWN_SECS, or 1..9 s set with the mouse wheel in the ping menu
// (the plugin: SoloRadialWaitSecs, kept as the item's secs; shown as n..1): portal > countdown > button opens
// the portal and presses 3 s later. Followed by a button / lever ping the bot walks up during the wait and works it at
// zero; followed by a portal ping it fires at zero (so the human can act on zero at the same moment).
// When the run is over the stack stays if Options > Play Solo says to keep it (by default it is cleared: settings.nut): back in stack mode with the same actions (the stack key runs them again, pings
// add to them); N with Shift held runs it with the other end (keep <-> clear). The stop key (B) while it runs stops the run only (the bot stops, the stack stays, back in stack mode);
// stacking, a tap on B takes the last action off (none left: stack mode ends) and holding it empties the stack and
// leaves stack mode, the bot going on (commands.nut SoloStopDown). The bot dying stops the run the same way (unless the action
// was the stacked "die"). Outside stack mode a countdown ping does nothing
// (radial.nut): it is only a wait on the stack.

::SoloStack <- { on = false, items = [], run = null }   // run: { i, items, waitUntil, over, started, cdUntil }

::SOLO_STACK_NAMES <- {
	move_here = "이동", funnel_walk = "이동", funnel_ride = "터널 타기", portal_place_floor = "포털 2 쏘기", portal_place_wall = "포털 1 쏘기",
	portal_enter = "포털 들어가기", portal_exit = "포털로 뛰어들기", box_pickup = "큐브 집기",
	box_putdown = "큐브 내려놓기", look = "보기", catapult_ride = "발사대 타기", lever_pull = "레버 당기기",
	bot_die = "죽기"
}
::SOLO_STACK_NAMES_EN <- {
	move_here = "Move", funnel_walk = "Move", funnel_ride = "Ride funnel", portal_place_floor = "Shoot portal 2", portal_place_wall = "Shoot portal 1",
	portal_enter = "Enter portal", portal_exit = "Fling into portal", box_pickup = "Pick up cube",
	box_putdown = "Put down cube", look = "Look", catapult_ride = "Ride Faith Plate", lever_pull = "Pull lever",
	bot_die = "Die"
}
::SoloStackName <- function(sig) {
	if (SoloSigPullsLever(sig)) return SoloL("레버 당기기", "Pull lever")
	if (sig.cmd.find("button") == 0) return SoloL("버튼 누르기", "Press button")
	if (sig.cmd == "countdown") { local n = SoloWaitSecs(sig).tointeger(); return SoloL(n + "초 대기", "Wait " + n + "s") }
	local names = SoloL(SOLO_STACK_NAMES, SOLO_STACK_NAMES_EN)
	return sig.cmd in names ? names[sig.cmd] : sig.cmd
}
// a stacked wait's seconds (its own, from the wheel, or the countdown's)
::SoloWaitSecs <- function(it) { return ("secs" in it) ? it.secs : SOLO_COUNTDOWN_SECS }
::SoloRadialWaitSecs <- 0   // set by the plugin right before a countdown ping (1..9; 0: none)
// only the lever's own ping (lever_pull) pulls it (radial.nut); a look or button ping near a lever stays what it is
::SoloSigPullsLever <- function(sig) {
	return sig.cmd == "lever_pull" && SoloSigLever(sig) != null
}

// The "now" key (Shift by default, +solo_now: solo_binds.cfg) held in stack mode: a ping is done at once, not stacked;
// stack mode stays with its actions. (A running stack still takes no pings.) The now ping key (G by default,
// +solo_nowmenu) is the ping key and the now key in one: held, the ping menu opens with the now key down, and its ping is
// done at once (the plugin: g_nowMenu).
// The plugin judges the key per ping (it gets the key and the ping's signify in the order the human did them) and
// sets SoloRadialNow just before the ping; SoloNow.held is the key now (the ping menu's hand icons, use.nut).
::SoloNow <- { held = false }
::SoloRadialNow <- 0
::SoloNowKey <- function(down) { SoloNow.held = down != 0 }
::SoloNowHeld <- function() { return SoloNow.held }

// Called first by the radial dispatch: true when the stack took the ping
::SoloStackIntercept <- function(sig) {
	// the now key: past the stack (a wait is only a wait on the stack: still stacked)
	local now = ::SoloRadialNow == 1
	::SoloRadialNow = 0
	if (sig.cmd != "countdown" && now && SoloStack.on && SoloStack.run == null) {
		::SoloRadialWaitSecs = 0
		SoloLog("stack: " + sig.cmd + " done now (now key), " + SoloStack.items.len() + " action(s) kept")
		return false
	}
	if (SoloStack.run != null) {   // running: pings wait for the run to finish
		if (SoloStack.run.landing != null && sig.cmd == "move_here") {
			SoloStackHalt("정지")
			return false
		}
		SoloHud("행동 실행 중 - 끝난 뒤에 핑하세요 (B: 정지)", 1.5)
		return true
	}
	if (!SoloStack.on) return false
	if (SoloStack.items.len() >= SOLO_STACK_MAX) { SoloHud("행동은 " + SOLO_STACK_MAX + "개까지 쌓을 수 있어요", 1.5); return true }
	local copy = {}
	foreach (k, v in sig) copy[k] <- v
	if (sig.cmd == "countdown") {
		local w = ::SoloRadialWaitSecs
		copy.secs <- (w >= 1 && w <= 9) ? w.tofloat() : SOLO_COUNTDOWN_SECS
	}
	::SoloRadialWaitSecs = 0
	// a move ping through a grating: resolved now, from where the human looks (at run time the eye is elsewhere)
	local pm = SoloSigIsPortalMove(sig)
	if (pm != null) {
		// a move ping on a portal: a light bridge / catwalk on the ray before it wins - judged now, from where the human
		// looks (at run time the eye is elsewhere); none -> the portal itself, not judged again then
		copy.bodyFloorChecked <- true
		SoloPingBodyFloor(SoloPortalAimPoint(pm), function(f) : (copy) {
			if (f == null) return
			copy.pos = f; copy.normal = Vector(0, 0, 1); copy.ent = -1
			copy.funnelEnt <- null   // a plain point now: no checks again at run time
			if ("raw" in copy) copy.raw = SoloPingRawAt(copy.raw, f, copy.normal)
			SoloLog("stack: move ping on a portal put on the floor on the ray before it at " + SoloVecStr(f))
		})
	} else if (sig.cmd == "funnel_ride") {
		local fch = SoloDirectFunnelPing(sig.pos)
		copy.funnelEnt <- fch != null ? ::SoloPingFunnelSeg.ent : null
	} else if ((sig.cmd == "move_here" || sig.cmd == "funnel_walk") && fabs(sig.pos.x) < 65536) {
		// through a funnel? decided now, from where the human looks (at run time the human may be elsewhere - after a swap
		// the stored ping point seen from the new spot "went through" a funnel: the bot rode it instead of going to the
		// button)
		local fch = sig.cmd == "move_here" ? SoloPingFunnel(sig) : null
		copy.funnelEnt <- fch != null ? ::SoloPingFunnelSeg.ent : null
		local mf = fch == null && sig.cmd == "move_here" ? SoloPingMapRay(sig) : null
		if (mf != null) copy.mapFloor <- mf
		else if (fch == null) {   // grating / hole checks also depend on the original line of sight
			local h = SoloPingThroughHole(SoloSigPing(sig))
			if ((h.pos - sig.pos).Length() > 1) { copy.pos = h.pos; copy.normal = h.normal }
			// the nearest catwalk / light bridge on the ray wins (the engine answers a frame later)
			SoloPingBodyFloor(sig.pos, function(f) : (copy) {
				if (f == null) return
				copy.pos = f; copy.normal = Vector(0, 0, 1)
				// the bot's ping there when it does it (the human's icon: the plugin, OwnPing)
				if ("raw" in copy) copy.raw = SoloPingRawAt(copy.raw, f, copy.normal)
				SoloLog("stack: move ping put on the nearest floor on the ray at " + SoloVecStr(f))
			})
		}
	}
	copy.hands <- SoloStackHandsAfter(SoloStack.items)   // the bot's hands when it gets to this one (its icon)
	SoloStack.items.append(copy)
	SoloLog("stack: + " + sig.cmd + " at " + SoloVecStr(sig.pos) + " (" + SoloStack.items.len() + ")")
	SoloStackShow(true)
	return true
}

// the stack key: on -> run (nothing stacked: off)
::SoloCmd_Stack <- function() {
	if (!Solo.ready) return
	if (SoloStack.run != null) { SoloHud("행동 실행 중 (B: 정지)", 1.2); return }
	if (!SoloStack.on) {
		SoloStack.on = true; SoloStack.items = []
		SoloLog("stack: on")
		SoloStackShow(true)
		return
	}
	if (SoloStack.items.len() == 0) { SoloStackClear("행동 없음 - 쌓기 모드 끝"); return }
	SoloStackStart()
}

::SoloStackClear <- function(why) {
	local had = SoloStack.on || SoloStack.run != null
	SoloStack.on = false; SoloStack.items = []; SoloStack.run = null
	if (had) { SoloLog("stack: cleared (" + why + ")"); SoloHud("행동 쌓기: " + why, 1.2); SoloStackShow(true) }
}

// The run is over (done, or stopped): back in stack mode with the same actions, ready to run again
::SoloStackHalt <- function(why) {
	local r = SoloStack.run
	if (r == null) return
	SoloStack.run = null
	SoloStack.on = true; SoloStack.items = r.items
	SoloStackRehand(r.items)   // the bot's hands now: the icons as they will be on the next run
	SoloLog("stack: run over (" + why + ") - " + r.items.len() + " action(s) kept")
	if (why != "") SoloHud("행동 쌓기: " + why, 1.2)
	SoloStackShow(true)
}
// each action's "hands" (its icon) again from what the bot holds now
::SoloStackRehand <- function(items) {
	local before = []
	foreach (it in items) { it.hands <- SoloStackHandsAfter(before); before.append(it) }
}
// stacking and the bot's hands changed (a ping done now with the now key picked up or put down a cube): the stacked
// actions' icons again (use.nut SoloBotHandsTick)
::SoloStackHandsSeen <- -1
::SoloStackHandsWatch <- function() {
	local h = SoloBotHandsNow()
	if (h == ::SoloStackHandsSeen) return
	::SoloStackHandsSeen = h
	if (!SoloStack.on || SoloStack.run != null || SoloStack.items.len() == 0) return
	SoloStackRehand(SoloStack.items)
	SoloStackShow(true)
}
// B outside stacking: running -> stop the run (the stack stays) (stacking: SoloStackPop / SoloStackClear, commands.nut)
::SoloStackStop <- function() {
	if (SoloStack.run != null) SoloStackHalt("정지")
	else SoloStackClear("취소")
}
// a tap on B while stacking: the last action off the stack; with none left stack mode ends
::SoloStackPop <- function() {
	local items = SoloStack.items
	if (items.len() == 0) { SoloStackClear("행동 없음 - 쌓기 모드 끝"); return }
	local it = items.pop()
	SoloLog("stack: - " + it.cmd + " (" + items.len() + " left)")
	SoloStackShow(true)
}

::SoloStackStart <- function() {
	local items = SoloStack.items
	foreach (it in items) if ("pinged" in it) delete it.pinged   // a kept stack run again: each action pinged again
	local m = SoloBot.move, landing = m != null && ("portalRun" in m) ? m : null
	SoloStack.on = false
	// N with the now key (Shift) held: the end of the run the other way round from Options > Play Solo (keep / clear)
	local flip = SoloNowHeld()
	SoloStack.run = { i = 0, items = items, waitUntil = 0.0, over = false, started = false, cdUntil = 0.0, landing = landing,
		cdRaw = null, cdShown = 0, cdNext = null, cdMerged = false, flight = -1, flown = false, air = null, flip = flip }
	SoloLog("stack: run " + items.len() + " action(s)" + (flip ? " (now key: the end the other way round)" : ""))
	if (landing == null) SoloStackDo(false)
	else SoloLog("stack: waiting for propulsion landing")
	SoloStackShow(true)
}
// The game's own ping (marker, icon) for a stacked action, shown when the bot starts it: while stacking the ping menu
// shows no icon (the plugin; they are not being done yet); now the human sees what the bot does and when. Sent as the
// bot's ping (cmd2): the human's screen shows a partner's ping with its icon (its own pings' icons come from its menu).
// Once per action ("pinged": the action after a wait is shown on the wait's zero, not again when it starts).
::SoloStackPing <- function(it) {
	if (!("raw" in it) || it.raw.find("signify ") != 0 || ("pinged" in it)) return
	it.pinged <- true
	SoloServerCmd("cmd2 solo_pingshow " + it.raw)
}
// A stacked wait counts down where it was pinged, as the game's own countdown does: one bot ping a second, N .. 1 (countdown_N:
// the plugin has icons for 4..9 too). Sent with no time (0.00): each one shows right away. On zero the action that comes
// after the wait (cdNext) is pinged instead of "go" - "go" only when nothing (or another wait) comes after it. (One ping
// per player stays on screen, so that action's ping, shown any earlier, would be gone with the next number.)
::SoloStackCountdownPing <- function(raw, name) {
	local tok = split(raw, " ")
	if (tok.len() < 10) return
	tok[1] = name; tok[3] = "0.00"
	local s = ""
	foreach (i, x in tok) s += (i > 0 ? " " : "") + x
	SoloServerCmd("cmd2 solo_pingshow " + s)
}
::SoloStackCountdownPings <- function(t) {
	local r = SoloStack.run
	if (r == null || r.cdRaw == null) return
	local left = r.cdUntil - t
	if (left <= 0.05) {
		if (r.cdNext != null && ("raw" in r.cdNext) && r.cdNext.raw.find("signify ") == 0) SoloStackPing(r.cdNext)
		else SoloStackCountdownPing(r.cdRaw, "countdown_go")
		r.cdRaw = null; r.cdNext = null
		return
	}
	local n = ceil(left - 0.05).tointeger()
	if (n >= 1 && n <= 9 && n != r.cdShown) { r.cdShown = n; SoloStackCountdownPing(r.cdRaw, "countdown_" + n) }
}
// start action r.i
::SoloStackDo <- function(landed) {
	local r = SoloStack.run, it = r.items[r.i]
	SoloLog("stack: action " + (r.i + 1) + " " + it.cmd)
	if (it.cmd != "countdown") SoloStackPing(it)
	if (landed && it.cmd == "move_here" && ("SoloMapStackLandingMove" in getroottable()) && SoloMapStackLandingMove(it)) {
		SoloStackDispatched(0.5)
		return
	}
	if (it.cmd == "catapult_ride") { r.flight <- r.i; r.flown <- false; r.air <- null }
	if (it.cmd != "countdown") { SoloRadialDo(it); SoloStackDispatched(0.5); return }
	// the wait, and what comes right after it on zero
	local secs = SoloWaitSecs(it)
	r.cdUntil = Time() + secs
	r.cdRaw = ("raw" in it) && it.raw.find("signify ") == 0 ? it.raw : null
	r.cdShown = 0
	r.cdMerged <- false   // the next action is folded into the wait (r.i moved on): the HUD still shows the wait until zero
	local next = r.i + 1 < r.items.len() ? r.items[r.i + 1] : null
	r.cdNext = next != null && next.cmd != "countdown" ? next : null
	SoloStackCountdownPings(Time())
	if (next != null) {
		local nearButton = false
		foreach (c in SoloCountdownTargets()) if ((c.ent.GetCenter() - next.pos).Length() < 160) nearButton = true
		local lever = SoloSigPullsLever(next) ? SoloSigLever(next) : null
		if ((next.cmd.find("button") == 0 || lever != null) && nearButton) {
			::SoloCountdownForce = lever != null ? lever : SoloSigEntity(next, SOLO_PEDESTAL_CLASSES, 96)
			r.i++   // the press is part of the wait now (its ping: on zero, cdNext)
			r.cdMerged = true
			SoloBotCountdown(next, secs); SoloStackDispatched(0.6 + secs)
			return
		}
		if (next.cmd.find("portal_place") == 0) { r.i++; r.cdMerged = true; SoloBotCountdownFire(next, secs); SoloStackDispatched(0.5 + secs); return }
	}
	SoloStackDispatched(secs)
}
// the current action has been started: wait at least `minWait`, then for the bot to be idle
::SoloStackDispatched <- function(minWait) {
	local r = SoloStack.run
	r.started = true
	r.waitUntil = Time() + minWait
}

// nothing of the bot's is in progress (a walk, a path search, a door wait, an armed press, a timed job)
::SoloStackBotIdle <- function() {
	return SoloBot.move == null && SoloPath.search == null && SoloBot.doorWait == null &&
		SoloUse.wait == null && SoloUse.reach == null && SoloUse.chase == null &&
		SoloUse.later.len() == 0 && (!("panelWait" in SoloBot) || SoloBot.panelWait == null) &&
		::SoloDieLeap == null   // at the brink after a die ping, about to leap (the walk there is over)
}

::SoloStackTick <- function(t) {
	if (!Solo.ready) return
	SoloStopHoldTick()   // B held while stacking (commands.nut)
	local r = SoloStack.run
	SoloStackShow(false)
	if (r == null) return
	// the bot died (and respawns at the checkpoint): what is left of the run was planned from where it was - stop the
	// run (the stack stays). Not when the action is the stacked "die" itself: then the run waits for the respawn (the
	// bot dropped out of its tube and standing) and goes on.
	local bot = Solo.bot
	local dying = r.i < r.items.len() && r.items[r.i].cmd == "bot_die"
	if (bot != null && bot.IsValid() && bot.GetHealth() <= 0) {
		if (!dying) { SoloStackHalt("봇 사망 - 중단"); return }
		if (!("died" in r) || !r.died) SoloLog("stack: bot died (the stacked die) - waiting for the respawn")
		r.died <- true
		return
	}
	if (dying && ("died" in r) && r.died) {
		if (!SoloSettled()) return
		r.died = false
		SoloLog("stack: bot respawned - going on")
		r.over <- true   // the die action is over
	}
	if (r.landing != null) {
		if (r.landing.portalRun.phase == "landed") {
			r.landing = null
			SoloStackDo(true)
		} else if (SoloBot.move != r.landing) SoloStackHalt("정지")
		return
	}
	SoloStackCountdownPings(t)
	if (("air" in r) && SoloStackAirTick(t, r)) return
	if (t < r.waitUntil) return
	local m = SoloBot.move
	if (m != null && ("portalRun" in m)) return
	// no time limit: an action lasts until the bot is done (a long one is the human's to stop with B)
	if (!SoloStackBotIdle() && !(("over" in r) && r.over)) return
	r.over <- false
	r.i++
	if (r.i >= r.items.len()) {
		SoloLog("stack: done")
		// Options > Play Solo: a finished run empties the stack (the default, settings.nut); "keep" leaves the actions for another run
		// (Shift+N: the other way round, SoloStackStart)
		if ((SoloSettings.stackEnd == "clear") != (("flip" in r) && r.flip)) SoloStackClear("완료")
		else SoloStackHalt("")
		return
	}
	SoloStackDo(false)
}
Solo.tickFns.append(SoloStackTick)

// In the air after a faith plate ping (catapult_ride): the actions after it that are not moves start while the bot
// flies instead of after the landing - grab a cube flying by, press a pedestal button / pull a lever passed in flight,
// look somewhere, drop the cube (mp_coop_catapult_catch: the bot catches the cube mid-flight). Each one waits until its
// target comes within reach; one that is still not done at the landing is done the usual way from there (walk up to
// it). A move ping (or a wait, a portal shot, a floor button) after it waits for the landing as before.
::SOLO_STACK_AIR_CUBE_REACH <- 130.0   // (as SoloBotPickup's own check)
::SoloStackAirTick <- function(t, r) {
	local flying = r.flight >= 0 && ::SoloBotFlung != 0.0 && SoloBot.move != null
	if (flying) r.flown = true
	else if (r.flown) { r.flight = -1; r.flown = false }
	local a = r.air
	if (a != null) {
		if (!a.done) SoloStackAirStep(t, a)
		if (!a.done) {
			if (flying) return true
			r.air = null
			SoloLog("stack: landed before " + a.it.cmd + " was done in the air - doing it from the ground")
			SoloRadialDo(a.it); SoloStackDispatched(0.5)
			return true
		}
		r.air = null
		SoloLog("stack: " + a.it.cmd + " done in the air")
	}
	if (!flying || r.i < r.flight || r.i + 1 >= r.items.len()) return false
	if (r.i == r.flight && t - ::SoloBotFlung < 0.1) return false   // the throw's first tick
	a = SoloStackAirStart(r.items[r.i + 1])
	if (a == null) return false
	r.i++
	r.air = a
	SoloLog("stack: action " + (r.i + 1) + " " + a.it.cmd + " in the air (async)")
	SoloStackPing(a.it)
	SoloStackDispatched(0.0)
	SoloStackShow(true)
	if (!a.done) SoloStackAirStep(t, a)
	return true
}
// the job for a stacked action done in flight, or null when it waits for the landing
::SoloStackAirStart <- function(it) {
	local c = it.cmd, a = { it = it, kind = "", ent = null, done = false, tryT = 0.0, tried = false, tryAt = 0.0 }
	if (SoloSigPullsLever(it)) { a.kind = "lever"; a.ent = SoloSigLever(it) }
	else if (c == "box_pickup") {
		a.kind = "cube"; a.ent = SoloSigEntity(it, SOLO_CUBE_CLASSES, 96)
		if (a.ent != null) SoloHookCubePickup(a.ent)
	}
	else if (c.find("button") == 0) {
		a.kind = "button"; a.ent = SoloSigEntity(it, SOLO_PEDESTAL_CLASSES, 96)
		if (a.ent == null) return null   // a floor button: stood on after the landing
		SoloUse.reach = { btn = a.ent, until = Time() + 20.0 }   // pressed by SoloReachTick once within reach
	} else if (c == "look") {
		local target = it.pos
		if (fabs(target.x) > 65536 || fabs(target.y) > 65536 || fabs(target.z) > 65536) {
			local e = it.ent >= 0 ? SoloEntAnyByIndex(it.ent) : null
			if (e == null) return null
			target = e.GetCenter()
		}
		if (SoloIsReflectCube(SoloUse.held) && SoloHolding(SoloUse.held)) return null   // aiming a laser: on the ground
		SoloBotFace(target)
		a.done = true
	} else if (c == "box_putdown") {
		if (SoloUse.held != null && SoloUse.held.IsValid() && SoloHolding(SoloUse.held)) SoloBotDrop(null, null)
		a.done = true
	} else return null
	if (a.kind != "" && a.ent == null) return null
	return a
}
::SoloStackAirStep <- function(t, a) {
	if (a.ent != null && !a.ent.IsValid()) { a.done = true; return }
	if (a.kind == "button") { if (SoloUse.reach == null || SoloUse.reach.btn != a.ent) a.done = true; return }
	if (a.kind == "cube") {
		local tried = ("tried" in a) && a.tried
		local already = SoloUse.held == a.ent && SoloHolding(a.ent)
		local picked = already || (tried && (SoloBotPickedSince(a.ent, a.tryAt) || (t - a.tryAt > 0.15 && SoloHolding(a.ent))))
		if (picked) {
			SoloUse.held = a.ent; SoloUse.lostSince = 0.0; a.done = true
			SoloHud("봇: 큐브 집음", 1.0); SoloLog("bot holds " + a.ent + " (caught in the air)")
			return
		}
	}
	local eye = Solo.bot.EyePosition(), c = a.ent.GetCenter(), d = (c - eye).Length()
	if (d < 400) SoloBotFace(c)   // already looking its way as it comes near
	if (t < a.tryT) return
	local reach = a.kind == "cube" ? SOLO_STACK_AIR_CUBE_REACH : SOLO_REACH
	if (d > reach) return
	local tr = SoloTrace(eye, c, Solo.bot)
	if (tr.hit && (tr.pos - c).Length() > 32) return
	if (a.kind == "cube") {
		SoloHookCubePickup(a.ent)
		a.tried <- true
		a.tryAt <- t
	}
	a.tryT = t + (a.kind == "cube" ? 0.25 : 0.7)
	EntFireByHandle(a.ent, "Use", "", 0.05, Solo.bot, Solo.bot)
	SoloLog("stack: in the air: use " + a.ent + " at " + format("%.0f", d) + "u")
	if (a.kind == "lever") { a.done = true; SoloHud("봇: 레버 당김", 1.0) }
}

// ---- on screen: a box in the lower left on the game's HUD (the swap counter's element, tools/stackhud.py): the
// stacked actions as the game's own ping icons, the countdown, and the keys as icons. The plugin switches the
// pictures (solo_stackhud). Without the plugin: a text in the middle of the screen.
::SOLO_STACK_MAX <- 16   // icon places in the box: two rows of SOLO_STACK_ROW
::SOLO_STACK_ROW <- 8
// action i -> the box's icon place (tools/stackhud.py: 0..7 the upper row of the taller box, 8..15 the lower row):
// up to a row's worth the one-row box (the lower row), more: the taller box, filled from the top
::SoloStackSlot <- function(i, n) { return n > SOLO_STACK_ROW ? i : SOLO_STACK_ROW + i }
// What the bot holds after the given stacked actions, from what it holds now (use.nut SoloBotHandsNow: 0 nothing,
// 1 a cube, 2 a reflection cube): a pickup takes the pinged cube, a put-down or a floor button ping with a cube in hand
// leaves the hands empty
::SoloStackHandsAfter <- function(items) {
	local h = SoloBotHandsNow()
	foreach (it in items) {
		if (it.cmd == "box_pickup") {
			local cube = SoloSigEntity(it, SOLO_CUBE_CLASSES, 96)
			if (cube != null) h = SoloIsReflectCube(cube) ? 2 : 1
		} else if (it.cmd == "box_putdown") h = 0
		else if (it.cmd == "button_press" && !SoloSigPullsLever(it)) h = 0
	}
	return h
}
// ping -> icon number (tools/stackhud.py ICONS)
::SoloStackIcon <- function(sig) {
	local c = sig.cmd
	if (SoloSigPullsLever(sig)) return 9   // (the lever, tools/stackhud.py)
	if (c == "countdown") return 10 + SoloWaitSecs(sig).tointeger()   // 11..19: the n-second wait
	local hands = ("hands" in sig) ? sig.hands : SoloBotHandsNow()
	if (c == "button_press") return 21   // a floor button's press wedge: put a cube on it
	if (c == "move_here" && sig.ent >= 0 && SoloSigEntity(sig, SOLO_FLOOR_BUTTON_CLASSES, 0) != null) return 22   // stand on it
	if (c == "look" && hands == 2) return 23              // bend the laser with the reflection cube
	if (c.find("button") == 0) return 0
	local m = { move_here = 1, funnel_walk = 1, funnel_ride = 25, portal_place_floor = 2, portal_place_wall = 3, portal_enter = 4, portal_exit = 5,
		box_pickup = 6, box_putdown = 7, look = 8, countdown = 10, catapult_ride = 20, bot_die = 24 }
	return c in m ? m[c] : 8
}
::SoloStackHudOK <- null   // null untried, true plugin box, false text fallback
::SoloStackHudDone <- function(ok) {
	if (::SoloStackHudOK != (ok != 0)) SoloLog("stack hud: " + (ok != 0 ? "icon box" : "plugin box failed, text"))
	::SoloStackHudOK = ok != 0
}
::SoloStackSent <- ""
::SoloStackSentT <- 0.0
::SoloStackShownT <- 0.0
::SoloStackShow <- function(now) {
	if (!now && Time() < ::SoloStackShownT) return
	::SoloStackShownT = Time() + 0.25
	if (::SoloStackHudOK == false) { SoloStackShowText(); return }
	local r = SoloStack.run, on = SoloStack.on || r != null
	local parts = ["Sk*=0"]
	if (on) {
		local items = r != null ? r.items : SoloStack.items
		local u = items.len() > SOLO_STACK_ROW ? "SkU" : "Sk"   // the taller box for a second row
		parts.append(u + "Bg=1")
		if (r == null) {
			parts.append(u + "Title=1"); parts.append("SkHintCd=1"); parts.append("SkHintCdN=1"); parts.append("SkHintRun=1")
			parts.append("SkHintKey=1"); parts.append("SkHintKeyB=1"); parts.append("SkHintCancel=1")
			if (items.len() == 0) parts.append("SkEmpty=1")
		} else {
			parts.append(u + "TitleRun=1")
			parts.append("SkRunKey=1"); parts.append("SkRunKeyB=1"); parts.append("SkRunCancel=1")
		}
		// the action being done: while a wait with the next action folded into it counts down, still the wait
		local cur = r == null ? -1 : r.i
		if (r != null && ("cdMerged" in r) && r.cdMerged && r.cdUntil > Time()) cur = r.i - 1
		foreach (i, it in items) {
			if (i >= SOLO_STACK_MAX) break
			local k = SoloStackSlot(i, items.len())
			// the icon's colour (tools/stackhud.py): grey still to come, orange being done, blue done
			local state = r == null || i > cur ? "" : (i == cur ? "R" : "D")
			parts.append("Sk" + k + "_" + SoloStackIcon(it) + state + "=1")
		}
	}
	local cmd = (on ? "1 " : "0 ")
	foreach (i, p in parts) cmd += (i > 0 ? " " : "") + p
	// sent when it changes, and again now and then (the HUD is rebuilt on a map load / resolution change)
	if (cmd == ::SoloStackSent && Time() < ::SoloStackSentT + 2.0) return
	if (!on && ::SoloStackSent == "") return
	::SoloStackSent = on ? cmd : ""
	::SoloStackSentT = Time()
	SoloServerCmd("cmd1 solo_stackhud " + cmd)
}
::SoloStackText <- function(msg, hold, color) {
	local e = Entities.FindByName(null, "solo_stack_text")
	if (e == null) {
		e = Entities.CreateByClassname("game_text")
		e.__KeyValueFromString("targetname", "solo_stack_text")
		e.__KeyValueFromString("x", "0.02")
		e.__KeyValueFromString("y", "0.80")
		e.__KeyValueFromString("channel", "5")
		e.__KeyValueFromString("effect", "0")
		e.__KeyValueFromString("fadein", "0")
		e.__KeyValueFromString("fadeout", "0.2")
		e.__KeyValueFromString("spawnflags", "0")
	}
	e.__KeyValueFromString("color", color)
	e.__KeyValueFromString("message", msg)
	e.__KeyValueFromString("holdtime", hold.tostring())
	EntFireByHandle(e, "Display", "", 0, Solo.human, null)
}
// fallback without the plugin box: the same in text (lower left)
::SoloStackShowText <- function() {
	local r = SoloStack.run
	if (!SoloStack.on && r == null) return
	local lines = []
	if (r != null) {
		local left = r.cdUntil - Time()
		lines.append(format(SoloL("행동 실행 %d / %d", "Running %d / %d"), r.i + 1, r.items.len()) + (left > 0 ? format("  (%d)", ceil(left).tointeger()) : ""))
		foreach (i, it in r.items) lines.append((i == r.i ? "> " : "") + (i + 1) + ". " + SoloStackName(it))
	} else {
		lines.append(SoloL("행동 쌓기", "Stacking"))
		foreach (i, it in SoloStack.items) lines.append((i + 1) + ". " + SoloStackName(it))
		lines.append(SoloL("N: 실행   B: 실행 취소", "N: Run   B: Undo"))
	}
	local msg = ""
	foreach (i, l in lines) msg += (i > 0 ? "\n" : "") + l
	SoloStackText(msg, 0.4, r != null ? "255 220 120" : "120 220 255")
}

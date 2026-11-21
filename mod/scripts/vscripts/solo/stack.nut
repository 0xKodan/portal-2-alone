// Action stack (the countdown ping as a "record, then go" switch):
//  1. a countdown ping anywhere: stack mode on (shown in the middle of the screen, also with nothing stacked yet)
//  2. every ping after it goes onto the stack instead of being done
//  3. a countdown ping again: the game counts down; at zero the bot does the first action, then the next one each
//     time the previous one is over (walks, pickups, door waits ...)
// The stop key (B) empties the stack and leaves stack mode, also while it runs.
// First action at zero: a button ping walks up beforehand and presses at zero, a portal ping fires at zero (the old
// countdown behaviours); anything else starts at zero.

::SoloStack <- { on = false, items = [], run = null }   // run: { i, zero, waitUntil, deadline, started }
::SOLO_STACK_ITEM_SECS <- 40.0   // one action may take that long before the stack goes on without it

::SOLO_STACK_NAMES <- {
	move_here = "이동", portal_place_floor = "포탈 쏘기 (바닥)", portal_place_wall = "포탈 쏘기 (벽)",
	portal_enter = "포탈 들어가기", portal_exit = "포탈로 뛰어들기", box_pickup = "큐브 집기",
	box_putdown = "큐브 내려놓기", look = "보기"
}
::SoloStackName <- function(sig) {
	if (sig.cmd.find("button") == 0) return "버튼 누르기"
	return sig.cmd in SOLO_STACK_NAMES ? SOLO_STACK_NAMES[sig.cmd] : sig.cmd
}

// Called first by the radial dispatch: true when the stack took the ping
::SoloStackIntercept <- function(sig) {
	if (SoloStack.run != null) {   // running: a countdown ping cancels, anything else waits for the run to finish
		if (sig.cmd == "countdown") { SoloStackClear("실행 취소"); return true }
		SoloHud("행동 실행 중 - 끝난 뒤에 핑하세요 (B: 취소)", 1.5)
		return true
	}
	if (sig.cmd == "countdown") {
		if (!SoloStack.on) {
			SoloStack.on = true; SoloStack.items = []
			SoloLog("stack: on")
			SoloStackShow(true)
			return true
		}
		if (SoloStack.items.len() == 0) { SoloStackClear("행동 없음 - 쌓기 모드 끝"); return true }
		SoloStackStart()
		return true
	}
	if (!SoloStack.on) return false
	local copy = {}
	foreach (k, v in sig) copy[k] <- v
	SoloStack.items.append(copy)
	SoloLog("stack: + " + sig.cmd + " at " + SoloVecStr(sig.pos) + " (" + SoloStack.items.len() + ")")
	SoloStackShow(true)
	return true
}

::SoloStackClear <- function(why) {
	local had = SoloStack.on || SoloStack.run != null
	SoloStack.on = false; SoloStack.items = []; SoloStack.run = null
	if (had) { SoloLog("stack: cleared (" + why + ")"); SoloStackText("행동 쌓기: " + why, 1.5, "180 190 200") }
}

::SoloStackStart <- function() {
	local items = SoloStack.items
	SoloStack.on = false
	SoloStack.run = { i = 0, items = items, zero = Time() + SOLO_COUNTDOWN_SECS, waitUntil = 0.0, deadline = 0.0, started = false }
	SoloLog("stack: run " + items.len() + " action(s)")
	// the first action's lead-in (as the old countdown ping did on its own)
	local first = items[0]
	local nearButton = false
	foreach (c in SoloCountdownTargets()) if ((c.ent.GetCenter() - first.pos).Length() < 160) nearButton = true
	if (first.cmd.find("button") == 0 && nearButton) { SoloBotCountdown(first); SoloStackDispatched(0.6 + SOLO_COUNTDOWN_SECS) }
	else if (first.cmd.find("portal_place") == 0) { SoloBotCountdownFire(first); SoloStackDispatched(0.5 + SOLO_COUNTDOWN_SECS) }
	SoloStackShow(true)
}
// the current action has been started: wait at least `minWait`, then for the bot to be idle
::SoloStackDispatched <- function(minWait) {
	local r = SoloStack.run
	r.started = true
	r.waitUntil = Time() + minWait
	r.deadline = Time() + minWait + SOLO_STACK_ITEM_SECS
}

// nothing of the bot's is in progress (a walk, a path search, a door wait, an armed press, a timed job)
::SoloStackBotIdle <- function() {
	return SoloBot.move == null && SoloPath.search == null && SoloUse.wait == null && SoloUse.reach == null &&
		SoloUse.later.len() == 0
}

::SoloStackTick <- function(t) {
	if (!Solo.ready) return
	local r = SoloStack.run
	if (r == null) { if (SoloStack.on) SoloStackShow(false); return }
	SoloStackShow(false)
	if (!r.started) {   // the first action, if it had no lead-in: at zero
		if (t < r.zero) return
		SoloRadialDo(r.items[r.i])
		SoloStackDispatched(0.5)
		return
	}
	if (t < r.waitUntil) return
	if (!SoloStackBotIdle() && t < r.deadline) return
	if (t >= r.deadline) SoloLog("stack: action " + (r.i + 1) + " took too long - going on")
	r.i++
	if (r.i >= r.items.len()) { SoloStack.run = null; SoloLog("stack: done"); SoloStackText("행동 쌓기: 모두 실행함", 1.5, "120 230 140"); return }
	SoloLog("stack: action " + (r.i + 1) + " " + r.items[r.i].cmd)
	SoloRadialDo(r.items[r.i])
	SoloStackDispatched(0.5)
}
Solo.tickFns.append(SoloStackTick)

// ---- on screen: its own text channel in the middle, below the crosshair, shown even with the mod's HUD off (it is
// how the player knows the next pings are being stacked rather than done)
::SoloStackShownT <- 0.0
::SoloStackText <- function(msg, hold, color) {
	local e = Entities.FindByName(null, "solo_stack_text")
	if (e == null) {
		e = Entities.CreateByClassname("game_text")
		e.__KeyValueFromString("targetname", "solo_stack_text")
		e.__KeyValueFromString("x", "-1")
		e.__KeyValueFromString("y", "0.56")
		e.__KeyValueFromString("channel", "5")
		e.__KeyValueFromString("effect", "0")
		e.__KeyValueFromString("fadein", "0")
		e.__KeyValueFromString("fadeout", "0.2")
		e.__KeyValueFromString("spawnflags", "0")   // the human only (the bot's half is never seen)
	}
	e.__KeyValueFromString("color", color)
	e.__KeyValueFromString("message", msg)
	e.__KeyValueFromString("holdtime", hold.tostring())
	EntFireByHandle(e, "Display", "", 0, Solo.human, null)
}
::SoloStackShow <- function(now) {
	if (!now && Time() < ::SoloStackShownT) return
	::SoloStackShownT = Time() + 0.5
	local r = SoloStack.run, lines = []
	if (r != null) {
		local left = r.zero - Time()
		lines.append(left > 0 ? format("[ 행동 실행 - %d ]", ceil(left).tointeger()) : format("[ 행동 실행 중  %d / %d ]", r.i + 1, r.items.len()))
		foreach (i, it in r.items) lines.append((i == r.i && left <= 0 ? "> " : "") + (i + 1) + ". " + SoloStackName(it) + (i < r.i ? "  (완료)" : ""))
		lines.append("[카운트다운 핑 / B] 취소")
	} else {
		lines.append("[ 행동 쌓기 모드 ]")
		if (SoloStack.items.len() == 0) lines.append("(핑으로 행동을 추가하세요)")
		foreach (i, it in SoloStack.items) lines.append((i + 1) + ". " + SoloStackName(it))
		lines.append("[카운트다운 핑] 실행   [B] 취소")
	}
	local msg = ""
	foreach (i, l in lines) msg += (i > 0 ? "\n" : "") + l
	SoloStackText(msg, 0.7, r != null ? "255 220 120" : "120 220 255")
}

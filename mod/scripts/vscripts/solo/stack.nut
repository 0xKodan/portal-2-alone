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
	if (SoloSigPullsLever(sig)) return "레버 당기기"
	if (sig.cmd.find("button") == 0) return "버튼 누르기"
	return sig.cmd in SOLO_STACK_NAMES ? SOLO_STACK_NAMES[sig.cmd] : sig.cmd
}
// a button or look ping at a lever: the bot pulls it (radial.nut)
::SoloSigPullsLever <- function(sig) {
	return (sig.cmd.find("button") == 0 || sig.cmd == "look") && SoloSigLever(sig) != null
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
	if (SoloStack.items.len() >= SOLO_STACK_MAX) { SoloHud("행동은 " + SOLO_STACK_MAX + "개까지 쌓을 수 있어요", 1.5); return true }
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
	if (had) { SoloLog("stack: cleared (" + why + ")"); SoloHud("행동 쌓기: " + why, 1.2); SoloStackShow(true) }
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
	local lever = SoloSigPullsLever(first) ? SoloSigLever(first) : null
	if ((first.cmd.find("button") == 0 || lever != null) && nearButton) {
		::SoloCountdownForce = lever != null ? lever : SoloSigEntity(first, SOLO_PEDESTAL_CLASSES, 96)
		SoloBotCountdown(first); SoloStackDispatched(0.6 + SOLO_COUNTDOWN_SECS)
	}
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
	if (r == null) { SoloStackShow(false); return }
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
	if (r.i >= r.items.len()) { SoloStack.run = null; SoloLog("stack: done"); SoloStackShow(true); return }
	SoloLog("stack: action " + (r.i + 1) + " " + r.items[r.i].cmd)
	SoloRadialDo(r.items[r.i])
	SoloStackDispatched(0.5)
}
Solo.tickFns.append(SoloStackTick)

// ---- on screen: a box in the lower left on the game's HUD (the swap counter's element, tools/stackhud.py): the
// stacked actions as the game's own ping icons, the countdown, and the keys as icons. The plugin switches the
// pictures (solo_stackhud). Without the plugin: a text in the middle of the screen.
::SOLO_STACK_MAX <- 8   // icon slots in the box
// ping -> icon number (tools/stackhud.py ICONS)
::SoloStackIcon <- function(sig) {
	local c = sig.cmd
	if (SoloSigPullsLever(sig)) return 9   // (the lever, tools/stackhud.py)
	if (c.find("button") == 0) return 0
	local m = { move_here = 1, portal_place_floor = 2, portal_place_wall = 3, portal_enter = 4, portal_exit = 5,
		box_pickup = 6, box_putdown = 7, look = 8 }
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
		parts.append("SkBg=1")
		if (r == null) {
			parts.append("SkTitle=1"); parts.append("SkHintCd=1"); parts.append("SkHintRun=1")
			parts.append("SkHintKey=1"); parts.append("SkHintKeyB=1"); parts.append("SkHintCancel=1")
			if (items.len() == 0) parts.append("SkEmpty=1")
		} else {
			parts.append("SkTitleRun=1")
			parts.append("SkRunKey=1"); parts.append("SkRunKeyB=1"); parts.append("SkRunCancel=1")
			local left = r.zero - Time()
			if (left > 0) parts.append("SkCd" + (left > 2 ? 3 : (left > 1 ? 2 : 1)) + "=1")
		}
		foreach (i, it in items) {
			if (i >= SOLO_STACK_MAX) break
			parts.append("Sk" + i + "_" + SoloStackIcon(it) + "=1")
			if (r != null && r.zero <= Time()) {
				if (i == r.i) parts.append("Sk" + i + "_Cur=1")
				else if (i < r.i) parts.append("Sk" + i + "_Done=1")
			}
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
		local left = r.zero - Time()
		lines.append(left > 0 ? format("행동 실행 %d", ceil(left).tointeger()) : format("행동 실행 %d / %d", r.i + 1, r.items.len()))
		foreach (i, it in r.items) lines.append((i == r.i && left <= 0 ? "> " : "") + (i + 1) + ". " + SoloStackName(it))
	} else {
		lines.append("행동 쌓기")
		foreach (i, it in SoloStack.items) lines.append((i + 1) + ". " + SoloStackName(it))
		lines.append("카운트다운 핑: 실행   B: 취소")
	}
	local msg = ""
	foreach (i, l in lines) msg += (i > 0 ? "\n" : "") + l
	SoloStackText(msg, 0.4, r != null ? "255 220 120" : "120 220 255")
}

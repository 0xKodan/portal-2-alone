// Hints: asked with the hint key (J, solo_key hint -> SoloCmd_Hint). The bot answers as a partner thinking aloud: a line
// or two in the chat and its own ping on the thing that matters (shown as the partner's ping, solo_pingshow). Each
// ask, however quick, gets more specific, up to near the answer. Hints have nothing to do with the no-swap badge.
//
// The engine knows no map. Each supported map has its data in solo/hints/<map>.nut (::SOLO_HINT_DATA, a SOLO_ name so
// a reload takes edited data): an ordered list of steps, each with the condition that puts it behind the players and
// its hints from vague to specific. The current step is the one after the last step that is done.
//
// Data:
//   ::SOLO_HINT_DATA <- {
//     steps = [ { id = "door1", done = <cond>, keep = false (optional: not latched, checked anew), hints = [<hint>, ...] }, ... ]
//     finish = [<hint>, ...]   (optional: once every step is done; else a generic "to the exit" line)
//   }
//   <hint> = { say = [["한국어", "English"], ...], ping = <ping> or [<ping>, ...] (optional; a list is pinged one by one,
//              SOLO_HINT_PING_GAP apart), skip = <cond> (optional: passed over while it holds, so a player who already did
//              what it says gets the next one; the last hint is never passed over),
//              alts = [{ when = <cond>, say = ..., ping = ... }, ...] (optional: the first alt whose when holds gives its
//              say and ping in place of the hint's own, e.g. when the bot went ahead instead of the human) }
//   <ping> = { at = <ref> or Vector, off = Vector (optional, added to the point), icon = "look" (the radial command
//              whose icon shows: look, move_here, box_pickup, button_press, portal_place_floor ...), normal = Vector }
//   <ref>  = "targetname" or { cls = "prop_floor_button", at = Vector(...), r = 64 (optional) } (the nearest of that class
//            within r of the point; a big r finds a cube that was carried away)
//   <cond> = { fired = <ref>, output = "OnPressed", unfire = "OnUnPressed" (optional: the output that undoes it) }
//            { area = [Vector mins, Vector maxs], who = "any" | "both" | "human" | "bot" }
//            { all = [<cond>, ...] }  { any = [<cond>, ...] }  { not = <cond> }
//            { ever = <cond> } (true from the first time it holds)  { fn = function() { return true } }

::SOLO_HINT_LINE_GAP <- 2.2     // seconds between the lines of one hint
::SOLO_HINT_TICK <- 0.25
::SOLO_HINT_PING_GAP <- 0.7     // seconds between the pings of a ping list

// the maps with hint data (solo/hints/<map>.nut)
::SOLO_HINT_MAPS <- ["mp_coop_doors", "mp_coop_race_2", "mp_coop_laser_2", "mp_coop_rat_maze", "mp_coop_laser_crusher",
	"mp_coop_teambts"]
::SOLO_HINT_DATA <- null

::SOLO_HINT_LINES <- {
	none = ["여긴 저도 처음 와 봐서 뭘 해야 할지 잘 모르겠어요.", "I've never been here before either, so I'm not sure what to do."],
	finish = ["이제 출구로 가면 될 것 같아요.", "I think we just need to head for the exit now."],
	last = ["더 이상 드릴 힌트가 없어요.", "I don't have any more hints."],
	not_ready = ["잠깐만요, 아직 주변을 둘러보는 중이에요.", "Hold on, I'm still looking around."]
}

// state: per map (a map load makes it anew; a reload keeps it)
::SoloHint <- {
	refs = {},         // ref key -> entity (resolved once)
	keys = [],         // fired-condition keys by number (the outputs call SoloHintFired(<number>))
	keyNum = {},       // key -> number
	fired = {},        // key -> true / false
	hooked = {},       // key -> true once its outputs are added
	ever = {},         // ever-condition key -> true
	done = {},         // step id -> true (latched)
	step = -1,         // the current step (index; steps.len() = all done)
	level = {},        // step id -> the next hint level to give
	lastT = -100.0,    // when the last hint was given
	lastStep = null,   // the step id and hint of the last answer (for a repeat)
	lastHint = null,
	asks = 0,          // asks on this map (logged, in the F8 dump)
	next = 0.0,
	sayQ = [],         // lines still to say: { t, text }
	pingQ = []         // pings still to show: { t, ping }
}

::SoloHintRefKey <- function(ref) {
	if (typeof ref == "string") return ref
	if (typeof ref == "table" && "cls" in ref && "at" in ref) return ref.cls + "@" + format("%.0f,%.0f,%.0f", ref.at.x, ref.at.y, ref.at.z)
	return null
}
::SoloHintEnt <- function(ref) {
	local key = SoloHintRefKey(ref)
	if (key == null) return null
	if (key in SoloHint.refs && SoloHint.refs[key] != null && SoloHint.refs[key].IsValid()) return SoloHint.refs[key]
	local e = null
	if (typeof ref == "string") e = Entities.FindByName(null, ref)
	else e = Entities.FindByClassnameNearest(ref.cls, ref.at, "r" in ref ? ref.r : 64)
	if (e == null) SoloLog("hint: no entity for " + key)
	SoloHint.refs[key] <- e
	return e
}

// fired conditions: the outputs are added once per entity and output (also after a reload with new data)
::SoloHintFiredKey <- function(c) { return SoloHintRefKey(c.fired) + "|" + c.output }
::SoloHintHook <- function(c) {
	local key = SoloHintFiredKey(c)
	if (key in SoloHint.hooked) return
	local e = SoloHintEnt(c.fired)
	if (e == null) return
	SoloHint.hooked[key] <- true
	if (!(key in SoloHint.keyNum)) { SoloHint.keyNum[key] <- SoloHint.keys.len(); SoloHint.keys.append(key) }
	if (!(key in SoloHint.fired)) SoloHint.fired[key] <- false
	local n = SoloHint.keyNum[key]
	EntFireByHandle(e, "AddOutput", c.output + " !self:RunScriptCode:SoloHintFired(" + n + "):0:-1", 0, null, null)
	if ("unfire" in c) EntFireByHandle(e, "AddOutput", c.unfire + " !self:RunScriptCode:SoloHintUnfired(" + n + "):0:-1", 0, null, null)
	SoloLog("hint: watching " + key + ("unfire" in c ? " (undone by " + c.unfire + ")" : ""))
}
::SoloHintFired <- function(n) {
	if (n < 0 || n >= SoloHint.keys.len()) return
	local key = SoloHint.keys[n]
	if (!SoloHint.fired[key]) SoloLog("hint: " + key + " fired")
	SoloHint.fired[key] = true
}
::SoloHintUnfired <- function(n) {
	if (n < 0 || n >= SoloHint.keys.len()) return
	local key = SoloHint.keys[n]
	if (SoloHint.fired[key]) SoloLog("hint: " + key + " undone")
	SoloHint.fired[key] = false
}
// add the outputs of every fired condition in `c`
::SoloHintHookCond <- function(c) {
	if (c == null) return
	if ("fired" in c) SoloHintHook(c)
	foreach (k in ["all", "any"]) if (k in c) foreach (x in c[k]) SoloHintHookCond(x)
	foreach (k in ["not", "ever"]) if (k in c) SoloHintHookCond(c[k])
}

::SoloHintInBox <- function(p, box) {
	local o = p.GetOrigin()
	return o.x >= box[0].x && o.x <= box[1].x && o.y >= box[0].y && o.y <= box[1].y && o.z >= box[0].z && o.z <= box[1].z
}
::SoloHintCond <- function(c) {
	if (c == null) return false
	if ("fired" in c) { local k = SoloHintFiredKey(c); return k in SoloHint.fired && SoloHint.fired[k] }
	if ("area" in c) {
		local who = "who" in c ? c.who : "any"
		local h = SoloHintInBox(Solo.human, c.area), b = SoloHintInBox(Solo.bot, c.area)
		if (who == "both") return h && b
		if (who == "human") return h
		if (who == "bot") return b
		return h || b
	}
	if ("all" in c) { foreach (x in c.all) if (!SoloHintCond(x)) return false; return true }
	if ("any" in c) { foreach (x in c.any) if (SoloHintCond(x)) return true; return false }
	if ("not" in c) return !SoloHintCond(c.not)
	if ("ever" in c) {
		local k = SoloHintCondKey(c.ever)
		if (k in SoloHint.ever) return true
		if (!SoloHintCond(c.ever)) return false
		SoloHint.ever[k] <- true
		return true
	}
	if ("fn" in c) { try { return c.fn() } catch (e) { SoloLog("hint: condition fn error: " + e); return false } }
	return false
}
// a stable text for a condition (the ever latch is kept by it)
::SoloHintCondKey <- function(c) {
	if ("fired" in c) return "f:" + SoloHintFiredKey(c)
	if ("area" in c) return "a:" + SoloVecStr(c.area[0]) + SoloVecStr(c.area[1]) + ("who" in c ? c.who : "any")
	foreach (k in ["all", "any"]) if (k in c) { local s = k + "("; foreach (x in c[k]) s += SoloHintCondKey(x) + ","; return s + ")" }
	if ("not" in c) return "!" + SoloHintCondKey(c.not)
	if ("ever" in c) return "e:" + SoloHintCondKey(c.ever)
	return "fn"
}

// the current step: after the last one that is done (a done step stays done unless it says keep = false)
::SoloHintUpdate <- function() {
	local d = ::SOLO_HINT_DATA
	if (d == null) return
	local cur = 0
	foreach (i, s in d.steps) {
		local done = s.id in SoloHint.done
		if (!done || ("keep" in s && !s.keep)) {
			done = SoloHintCond(s.done)
			if (done && !(s.id in SoloHint.done) && !("keep" in s && !s.keep)) { SoloHint.done[s.id] <- true; SoloLog("hint: step " + s.id + " done") }
		}
		if (done) cur = i + 1
	}
	if (cur != SoloHint.step) {
		if (SoloHint.step >= 0) SoloLog("hint: now step " + (cur < d.steps.len() ? d.steps[cur].id : "(all done)"))
		SoloHint.step = cur
	}
}

::SoloHintTick <- function(t) {
	// lines still to say
	if (SoloHint.sayQ.len() > 0 && t >= SoloHint.sayQ[0].t) {
		local q = SoloHint.sayQ[0]
		SoloHint.sayQ.remove(0)
		::SoloChatAnyT = t   // the bot's briefings wait for the hint (chat.nut SOLO_CHAT_GAP)
		SoloSay(q.text)
	}
	if (SoloHint.pingQ.len() > 0 && t >= SoloHint.pingQ[0].t) {
		local p = SoloHint.pingQ[0].ping
		SoloHint.pingQ.remove(0)
		SoloHintPingOne(p, false)
	}
	if (::SOLO_HINT_DATA == null || !Solo.ready || t < SoloHint.next) return
	SoloHint.next = t + SOLO_HINT_TICK
	// hint conditions are checked every tick too, so their ever latches see what happens between asks
	foreach (s in ::SOLO_HINT_DATA.steps) {
		SoloHintHookCond(s.done)
		foreach (h in s.hints) {
			if ("skip" in h) { SoloHintHookCond(h.skip); SoloHintCond(h.skip) }
			if ("alts" in h) foreach (a in h.alts) { SoloHintHookCond(a.when); SoloHintCond(a.when) }
		}
	}
	SoloHintUpdate()
}
Solo.tickFns.append(SoloHintTick)

// The point and entity of a ping: { pos, normal, ent } or null
::SoloHintPingAt <- function(p) {
	local pos = null, ent = -1
	if (typeof p.at != "string" && typeof p.at != "table") pos = p.at   // a Vector
	else {
		local e = SoloHintEnt(p.at)
		if (e == null) return null
		pos = e.GetOrigin()
		ent = SoloEntIndex(e)
	}
	if ("off" in p) pos = pos + p.off
	return { pos = pos, normal = "normal" in p ? p.normal : Vector(0, 0, 1), ent = ent }
}
::SoloHintPing <- function(p) {
	SoloHint.pingQ = []
	if (p == null) return
	if (typeof p != "array") { SoloHintPingOne(p, true); return }
	local t = Time()
	foreach (i, x in p) {
		if (i == 0) SoloHintPingOne(x, true)
		else SoloHint.pingQ.append({ t = t + i * SOLO_HINT_PING_GAP, ping = x })
	}
}
::SoloHintPingOne <- function(p, face) {
	if (p == null) return
	local a = SoloHintPingAt(p)
	if (a == null) return
	local icon = "icon" in p ? p.icon : "look"
	SoloServerCmd(format("cmd2 solo_pingshow signify %s %d 0.00 %.2f %.2f %.2f %.3f %.3f %.3f", icon, a.ent,
		a.pos.x, a.pos.y, a.pos.z, a.normal.x, a.normal.y, a.normal.z))
	// a partner who is free looks at what it points out; one on an order keeps on with it
	if (face && !SoloBotOrderGoesOn()) SoloBotFace(a.pos)
}

// Lines in order, SOLO_HINT_LINE_GAP apart (a new answer drops lines of the last one not said yet)
::SoloHintSay <- function(lines) {
	SoloHint.sayQ = []
	local t = Time()
	foreach (i, l in lines) SoloHint.sayQ.append({ t = t + i * SOLO_HINT_LINE_GAP, text = SoloL(l[0], l[1]) })
}
// the say and ping of a hint: its own, or those of its first alt whose when holds
::SoloHintPick <- function(h) {
	if ("alts" in h) foreach (i, a in h.alts) if (SoloHintCond(a.when)) {
		SoloLog("hint: alt " + (i + 1) + " of the hint")
		return { say = "say" in a ? a.say : ("say" in h ? h.say : []), ping = "ping" in a ? a.ping : ("ping" in h ? h.ping : null) }
	}
	return h
}
::SoloHintGive <- function(h, extra) {
	h = SoloHintPick(h)
	local lines = []
	if ("say" in h) foreach (l in h.say) lines.append(l)
	// the extra line goes in front of the first line, as one message
	if (extra != null) {
		if (lines.len() > 0) lines[0] = [extra[0] + " " + lines[0][0], extra[1] + " " + lines[0][1]]
		else lines.append(extra)
	}
	SoloHintSay(lines)
	SoloHintPing("ping" in h ? h.ping : null)
}

::SoloCmd_Hint <- function() {
	local t = Time()
	SoloHint.asks++
	if (!Solo.ready) { SoloHintSay([SOLO_HINT_LINES.not_ready]); return }
	local d = ::SOLO_HINT_DATA
	if (d == null) { SoloLog("hint: no hint data for " + GetMapName()); SoloHintSay([SOLO_HINT_LINES.none]); return }
	SoloHintUpdate()
	local id = SoloHint.step < d.steps.len() ? d.steps[SoloHint.step].id : "(finish)"
	local hints = SoloHint.step < d.steps.len() ? d.steps[SoloHint.step].hints : ("finish" in d ? d.finish : null)
	if (hints == null || hints.len() == 0) {
		SoloLog("hint: step " + id + " - generic line")
		SoloHint.lastT = t; SoloHint.lastStep = id; SoloHint.lastHint = { say = [SOLO_HINT_LINES[id == "(finish)" ? "finish" : "none"]] }
		SoloHintGive(SoloHint.lastHint, null)
		return
	}
	local lv = id in SoloHint.level ? SoloHint.level[id] : 0
	local extra = null
	while (lv < hints.len() - 1 && "skip" in hints[lv] && SoloHintCond(hints[lv].skip)) {
		SoloLog("hint: step " + id + " level " + (lv + 1) + " passed over (already done)")
		lv++
	}
	if (lv >= hints.len()) { lv = hints.len() - 1; extra = SOLO_HINT_LINES.last }
	SoloHint.level[id] <- lv + 1
	SoloLog("hint: step " + id + " level " + (lv + 1) + "/" + hints.len() + " (ask " + SoloHint.asks + ")")
	SoloHint.lastT = t; SoloHint.lastStep = id; SoloHint.lastHint = hints[lv]
	SoloHintGive(hints[lv], extra)
}

// the F8 dump (commands.nut SoloReportState)
::SoloHintReport <- function() {
	local d = ::SOLO_HINT_DATA
	if (d == null) { printl("[SOLO-REPORT] hint: no data, asks=" + SoloHint.asks); return }
	local lv = ""
	foreach (k, v in SoloHint.level) lv += " " + k + "=" + v
	printl("[SOLO-REPORT] hint: step " + SoloHint.step + "/" + d.steps.len() + " asks=" + SoloHint.asks + " levels:" + lv)
}

foreach (m in SOLO_HINT_MAPS) if (GetMapName() == m) {
	try { IncludeScript("solo/hints/" + m) } catch (e) { SoloLog("hint data " + m + " failed: " + e) }
}

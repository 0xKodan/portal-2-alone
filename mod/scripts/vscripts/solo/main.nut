// Solo co-op mod - entry point (included from mapspawn.nut on mp_coop_* maps, server VM only)
//
// Model: the human always plays the slot-1 player entity (fullscreen, native input).
// The slot-2 player entity is the bot. "Switching character" swaps identities between the two
// entities (see swap.nut), so the human never changes entity.

::Solo <- {
	tickFns = []
	ready = false        // both players spawned and out of their drop-in tubes
	human = null         // slot-1 player entity
	bot = null           // slot-2 player entity
	assist = false       // portal assist mode (place anywhere, no line of sight)
	freeSince = 0.0
	firstSeen = 0.0
	seenParented = false
	lastTick = 0.0
}

::SoloLog <- function(msg) { printl("[SOLO] " + msg) }
::SoloTest <- function(ok, name, detail) {
	printl("[SOLO-TEST] " + (ok ? "PASS " : "FAIL ") + name + " :: " + detail)
}
::SoloVecStr <- function(v) { return format("(%.1f %.1f %.1f)", v.x, v.y, v.z) }

// Console command channel. SendToConsole is blocked in this build (FCVAR_SERVER_CAN_EXECUTE),
// point_servercommand works (incl. cmd1/cmd2 prefixes for per-player commands like setang).
::SoloServerCmdDelayed <- function(cmd, delay) {
	local e = Entities.FindByName(null, "solo_servercmd")
	if (e == null) {
		e = Entities.CreateByClassname("point_servercommand")
		e.__KeyValueFromString("targetname", "solo_servercmd")
	}
	EntFireByHandle(e, "Command", cmd, delay, null, null)
}
::SoloServerCmd <- function(cmd) { SoloServerCmdDelayed(cmd, 0) }

::SoloPlayers <- function() {
	local out = []
	local p = null
	while ((p = Entities.FindByClassname(p, "player")) != null) out.append(p)
	return out
}

::Solo_Tick <- function() {
	local t = Time()
	if (!Solo.ready) SoloCheckReady(t)
	SoloTrackFree(t)
	foreach (fn in Solo.tickFns) {
		try { fn(t) } catch (e) { SoloLog("tick error: " + e) }
	}
	Solo.lastTick = t
}

// Ready as soon as both players exist. While a body is parented (drop-in tube, elevator, scripted
// sequence) actions that move it are deferred - see SoloBodiesFree().
::SoloCheckReady <- function(t) {
	local ps = SoloPlayers()
	if (ps.len() < 2) return
	if (Solo.firstSeen == 0.0) { Solo.firstSeen = t; return }   // give the second player one tick to finish spawning
	Solo.human = ps[0]; Solo.bot = ps[1]
	Solo.ready = true
	SoloOnReady()
}

// Both bodies free right now (not parented to a tube, elevator, etc.)
::SoloBodiesFree <- function() {
	return Solo.ready && Solo.human.GetMoveParent() == null && Solo.bot.GetMoveParent() == null
}

// Both bodies free for 1.5 s in a row. At map start the players are free for a moment and only then get
// put into their drop-in tubes; moving/teleporting them in that window breaks the drop-in sequence.
// Anything that moves a body waits for this.
::SoloSettled <- function() {
	return SoloBodiesFree() && Solo.freeSince > 0.0 && Time() - Solo.freeSince > 1.5
}
::SoloTrackFree <- function(t) {
	if (!Solo.ready) return
	// free AND standing (falling down the drop-in tube is "free" but not settled)
	if (SoloBodiesFree() && SoloOnGround(Solo.human) && SoloOnGround(Solo.bot)) { if (Solo.freeSince == 0.0) Solo.freeSince = t }
	else Solo.freeSince = 0.0
}

::SoloOnReady <- function() {
	SoloLog("ready: human=" + Solo.human + " (" + Solo.human.GetName() + ") bot=" + Solo.bot + " (" + Solo.bot.GetName() + ")")
	SoloEyesInit()
	SoloPortalsInit()
	SoloHud("솔로 협동 준비 완료  [V]이동 [X/G]포탈 [B]정지 [H]스위치", 4.0)
}

::SoloStartTimer <- function(interval) {
	local tm = Entities.CreateByClassname("logic_timer")
	tm.__KeyValueFromString("targetname", "solo_timer")
	EntFireByHandle(tm, "AddOutput", "OnTimer !self:RunScriptCode:Solo_Tick():0:-1", 0, null, null)
	EntFireByHandle(tm, "RefireTime", interval.tostring(), 0, null, null)
	EntFireByHandle(tm, "Enable", "", 0.05, null, null)
	return tm
}

IncludeScript("solo/util")
IncludeScript("solo/hud")
IncludeScript("solo/eyes")
IncludeScript("solo/portals")
IncludeScript("solo/ping")
IncludeScript("solo/path")
IncludeScript("solo/entfloor")
IncludeScript("solo/bot")
IncludeScript("solo/exitlift")
IncludeScript("solo/use")
IncludeScript("solo/swap")
IncludeScript("solo/commands")
IncludeScript("solo/radial")

SoloLog("main.nut loaded on " + GetMapName())
SoloStartTimer(0.015)

if ("SOLO_TEST" in getroottable()) {
	SoloLog("test mode: " + SOLO_TEST)
	IncludeScript("solo/tests/" + SOLO_TEST)
}

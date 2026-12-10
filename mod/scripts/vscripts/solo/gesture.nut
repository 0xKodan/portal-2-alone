// Gestures. The solo_radial plugin forwards every "taunt <name>" client command as SoloOnTaunt(client, name).
// When the human makes a gesture of their own, the bot copies it once the human's is over (calibration asks both
// players to wave). Copying after, not along, leaves the human free while the bot is still gesturing: that is what
// the two achievements about a gesturing partner need (a portal under them, the bridge under them taken away).

// solo gestures the bot copies, and how long each plays at most (the longer of the two robots' scenes,
// scenes/player/*/taunt_*.vcd, plus a margin): the end when the scene entity cannot be found
::SOLO_MIRROR_TAUNTS <- { smallWave = 5.0, laugh = 3.3, robotDance = 5.4, trickfire = 6.6 }
// gestures for two: the human holds out, the bot walks up and takes part ("taunt_auto": answer the partner's gesture)
::SOLO_TEAM_TAUNTS <- ["highFive", "teamhug", "rps", "teamtease"]
::SOLO_TEAM_TAUNT_NEAR <- 90.0     // the bot answers from this close (flat distance)

// ---- owned gestures follow the mod's course progress ----
// The game stores owned gestures in Steam stats, which it refuses to write here (sv_cheats; with achievements on the
// plugin lets only achievements through, never these stats - plugin AchCheckHook): a gesture earned
// in a map is gone after the next map load. So on every map load the mod locks the wheel and hands back (silently:
// "mp_earn_taunt <name> 1") every gesture the progress has reached. The game's own grant inside the map (with its
// popup) still happens the first time. Neither the lock nor the grants reach the Steam stats (cheats are on), so the
// player's real account is never touched. Resetting the progress (finishing calibration) resets the gestures.
//   [gesture, map whose completion keeps it]   null = always
::SOLO_GESTURES <- [
	["smallWave", null],                        // calibration start
	["highFive", null],                         // hub
	["rps", "mp_coop_rat_maze"],
	["laugh", "mp_coop_teambts"],               // course 1 finished
	["robotDance", "mp_coop_catapult_1"],
	["teamtease", "mp_coop_fan"],               // course 2 finished
	["teamhug", "mp_coop_wall_5"],
	["trickfire", "mp_coop_tbeam_laser_1"]
]

::SoloGestureOwned <- function() {
	// calibration is the start of a fresh run (finishing it resets the progress): only the wave, whatever the progress
	if (GetMapName() == "mp_coop_start") return ["smallWave"]
	local out = []
	foreach (g in SOLO_GESTURES) {
		local bl = g[1] == null ? null : SoloBranchLevel(g[1])
		if (g[1] == null || (bl != null && SoloLevelDone(bl[0], bl[1]))) out.append(g[0])
	}
	return out
}

::SoloGestureSync <- function() {
	if (!SoloProgressUsable()) return
	local own = SoloGestureOwned()
	SoloServerCmd("mp_lock_all_taunts")
	foreach (i, n in own) SoloServerCmdDelayed("mp_earn_taunt " + n + " 1", 0.1 + 0.05 * i)
	local s = ""
	foreach (n in own) s += " " + n
	SoloLog("gestures:" + s)
}
SoloProgress.waiters.append(function() { SoloGestureSync() })
::SoloTaunt <- { selfUntil = 0.0, copy = 0 }

::SoloTauntBusy <- function(sec) {
	if (Time() + sec > ::SoloTauntBusyUntil) ::SoloTauntBusyUntil = Time() + sec
}

// the scene entity the game plays a player's gesture with (it goes away when the gesture is over)
::SoloTauntScene <- function(player) {
	local e = null
	while ((e = Entities.FindByClassname(e, "instanced_scripted_scene")) != null)
		if (e.GetOwner() == player) return e
	return null
}

::SoloOnTaunt <- function(client, name) {
	local now = Time()
	local dur = name in SOLO_MIRROR_TAUNTS ? SOLO_MIRROR_TAUNTS[name] : 4.5
	// either body is in a gesture animation for a while (a character swap waits for it, commands.nut)
	SoloTauntBusy(dur)
	if (now < SoloTaunt.selfUntil) return          // the bot's own taunt coming back through the plugin
	if (!Solo.ready) return
	local mirror = name in SOLO_MIRROR_TAUNTS
	local team = false
	foreach (n in SOLO_TEAM_TAUNTS) if (n == name) team = true
	SoloLog("taunt from client " + client + ": " + name + (mirror || team ? " -> bot answers" : ""))
	// the human's own key gives client -1 (the plugin's command client is unset for it), a test's "cmd1" 0, the
	// bot's "cmd2" 1
	local human = client <= 0
	if (team && human) { SoloTeamTauntAnswer(name); return }
	if (!mirror || !human) return
	SoloTaunt.copy++
	SoloTauntCopyWait(SoloTaunt.copy, name, now, dur, null)
}

// wait for the human's gesture to end, then copy it. The scene entity shows the real end (cut short by a death,
// too); without one, the gesture's longest length from its start.
::SoloTauntCopyWait <- function(id, name, start, dur, scene) {
	if (id != SoloTaunt.copy) return             // a newer gesture took over
	local now = Time()
	if (now - start > dur + 2.0) { SoloLog("taunt copy " + name + ": the human's gesture never ended"); return }
	if (scene == null && now - start < 1.0) scene = SoloTauntScene(Solo.human)
	local over = scene != null ? !scene.IsValid() : now - start >= dur
	if (!over) {
		SoloLater(0.1, function() : (id, name, start, dur, scene) { SoloTauntCopyWait(id, name, start, dur, scene) })
		return
	}
	SoloLog("taunt copy " + name + ": the human's gesture ended after " + format("%.1f", now - start)
		+ "s (" + (scene != null ? "scene" : "timed") + ")")
	if (SoloBot.move != null) { SoloLog("taunt copy " + name + ": the bot is busy walking"); return }
	// turn first, gesture a moment later: during a taunt the body's facing is locked, so a turn sent together
	// with it only happened once the gesture was over
	SoloBotFace(Solo.human.EyePosition())
	SoloLater(0.3, function() : (id, name, dur) {
		if (id != SoloTaunt.copy || SoloBot.move != null) return
		SoloTaunt.selfUntil = Time() + 2.0
		SoloBotCmd("taunt " + name)
		SoloTauntBusy(dur)
	})
}

// the human's gesture for two: walk up to them if needed, face them, answer
::SoloTeamTauntAnswer <- function(name) {
	if (SoloBot.move != null) return   // busy walking: don't interrupt a command
	local h = Solo.human.GetOrigin(), b = Solo.bot.GetOrigin()
	local answer = function() : (name) {
		SoloBotFace(Solo.human.EyePosition())
		SoloLater(0.3, function() : (name) {
			SoloTaunt.selfUntil = Time() + 2.0
			SoloBotCmd("taunt_auto")
			if (name == "teamhug") { try { SoloAchHug() } catch (e) { SoloLog("achievement error: " + e) } }
			if (Time() + 4.5 > ::SoloTauntBusyUntil) ::SoloTauntBusyUntil = Time() + 4.5
		})
	}
	local d = SoloFlat(b - h)
	if (d.Length() <= SOLO_TEAM_TAUNT_NEAR) { SoloTaunt.selfUntil = Time() + 3.0; SoloLater(0.3, answer); return }
	d.Norm()
	local dest = h + d * (SOLO_TEAM_TAUNT_NEAR - 30.0)
	SoloLog("team gesture " + name + ": the bot walks up first")
	SoloTaunt.selfUntil = Time() + 8.0
	SoloBotGoToThen(dest, null, function(ok) : (answer, name) {
		if (!ok) { SoloLog("team gesture " + name + ": could not get close"); return }
		answer()
	})
}

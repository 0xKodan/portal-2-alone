// Gestures. The solo_radial plugin forwards every "taunt <name>" client command as SoloOnTaunt(client, name).
// When the human waves, the bot waves back (calibration asks both players to wave; it is also just friendly).

::SOLO_MIRROR_TAUNTS <- ["smallWave"]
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
::SoloTaunt <- { selfUntil = 0.0 }

::SoloOnTaunt <- function(client, name) {
	local now = Time()
	// either body is in a gesture animation for a few seconds (a character swap waits for it, commands.nut)
	if (now + 4.5 > ::SoloTauntBusyUntil) ::SoloTauntBusyUntil = now + 4.5
	if (now < SoloTaunt.selfUntil) return          // the bot's own taunt coming back through the plugin
	if (!Solo.ready) return
	local mirror = false, team = false
	foreach (n in SOLO_MIRROR_TAUNTS) if (n == name) mirror = true
	foreach (n in SOLO_TEAM_TAUNTS) if (n == name) team = true
	SoloLog("taunt from client " + client + ": " + name + (mirror || team ? " -> bot answers" : ""))
	if (team && client == 0) { SoloTeamTauntAnswer(name); return }
	if (!mirror) return
	SoloTaunt.selfUntil = now + 3.0
	SoloLater(0.5, function() : (name) {
		if (SoloBot.move != null) return   // busy walking: don't interrupt a command
		// turn first, gesture a moment later: during a taunt the body's facing is locked, so a turn sent together
		// with it only happened once the wave was over
		SoloBotFace(Solo.human.EyePosition())
		SoloLater(0.3, function() : (name) {
			SoloTaunt.selfUntil = Time() + 2.0
			SoloBotCmd("taunt " + name)
			if (Time() + 4.5 > ::SoloTauntBusyUntil) ::SoloTauntBusyUntil = Time() + 4.5
		})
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

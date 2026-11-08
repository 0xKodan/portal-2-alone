// Gestures. The solo_radial plugin forwards every "taunt <name>" client command as SoloOnTaunt(client, name).
// When the human waves, the bot waves back (calibration asks both players to wave; it is also just friendly).

::SOLO_MIRROR_TAUNTS <- ["smallWave"]
::SoloTaunt <- { selfUntil = 0.0 }

::SoloOnTaunt <- function(client, name) {
	local now = Time()
	if (now < SoloTaunt.selfUntil) return          // the bot's own taunt coming back through the plugin
	if (!Solo.ready) return
	local mirror = false
	foreach (n in SOLO_MIRROR_TAUNTS) if (n == name) mirror = true
	SoloLog("taunt from client " + client + ": " + name + (mirror ? " -> bot answers" : ""))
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
		})
	})
}

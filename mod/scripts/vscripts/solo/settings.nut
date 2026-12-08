// The player's settings (Options > Play Solo). The plugin keeps them (portal2/SAVE/solo_settings.txt) and sends them at
// every map start and on each change made in the menu while a map runs: SoloSettingsLoaded("key=value key=value").
//   stackend  keep: a finished stack run leaves its actions for another run (stack.nut, SoloStackHalt)
//             clear (default): a finished stack run empties the stack and leaves stack mode (a stopped one still keeps them)
//   achievements  off (default) / on: achievement unlocks

::SoloSettings <- { stackEnd = "clear", achievements = false }

::SoloSettingsLoaded <- function(s) {
	foreach (kv in split(s, " ")) {
		local eq = kv.find("=")
		if (eq == null) continue
		local k = kv.slice(0, eq), v = kv.slice(eq + 1)
		if (k == "stackend") SoloSettings.stackEnd = v
		else if (k == "achievements") SoloSettings.achievements = v == "on"
	}
	SoloLog("settings: stackend=" + SoloSettings.stackEnd + " achievements=" + (SoloSettings.achievements ? "on" : "off"))
}
